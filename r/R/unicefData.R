# =============================================================================
# unicefData.R - R interface to UNICEF SDMX Data API
# =============================================================================
#
# PURPOSE:
#   User-facing API for fetching UNICEF indicator data from the SDMX warehouse.
#   Provides high-level functions with post-processing options (filtering,
#   formatting, metadata enrichment) while delegating low-level fetching to
#   unicef_core.R.
#
# STRUCTURE:
#   1. Imports & Setup - Package dependencies and operators
#   2. Utilities - Year parsing, circa matching helpers
#   3. SDMX Fetchers - Low-level HTTP and flow listing
#   4. Main API - unicefData() entry point
#   5. Post-Processing - Metadata, MRV, latest, format transforms
#   6. Reference Data - Region/income/continent mappings
#   7. Convenience Wrappers - Python-compatible aliases
#
# Version: 2.0.0 (2026-01-31)
# Author: João Pedro Azevedo (UNICEF)
# License: MIT
# =============================================================================


# =============================================================================
# #### 1. Imports & Setup ####
# =============================================================================

# Load required packages for pipe operator
#' @import dplyr
#' @importFrom magrittr %>%
NULL

# Guards for standalone sourcing only (skipped when loaded as a package)
if (!isNamespace(topenv(environment()))) {
  if (!requireNamespace("magrittr", quietly = TRUE)) {
    stop("Package 'magrittr' is required but not available.")
  }
  if (!requireNamespace("dplyr", quietly = TRUE)) {
    stop("Package 'dplyr' is required but not available.")
  }
  if (!requireNamespace("purrr", quietly = TRUE)) {
    stop("Package 'purrr' is required but not available.")
  }
  if (!requireNamespace("httr", quietly = TRUE)) {
    stop("Package 'httr' is required but not available.")
  }
  `%>%` <- magrittr::`%>%`
  `%||%` <- function(x, y) if (is.null(x)) y else x
}


# =============================================================================
# #### 2. Utilities ####
# =============================================================================

#' Parse year parameter into start_year, end_year, and year_list
#'
#' Supports multiple formats for specifying years:
#' - NULL: All years (no filtering)
#' - Single integer: Just that year (e.g., 2020)
#' - String with colon: Range (e.g., "2015:2023")
#' - String with comma: List (e.g., "2015,2018,2020")
#' - Integer vector: Explicit list of years
#'
#' @param year Year specification in any supported format
#' @return List with start_year, end_year, and year_list components
#' @examples
#' parse_year(2020)
#' # $start_year: 2020, $end_year: 2020, $year_list: NULL
#'
#' parse_year("2015:2023")
#' # $start_year: 2015, $end_year: 2023, $year_list: NULL
#'
#' parse_year("2015,2018,2020")
#' # $start_year: 2015, $end_year: 2020, $year_list: c(2015, 2018, 2020)
#' @export
parse_year <- function(year) {
  if (is.null(year)) {
    return(list(start_year = NULL, end_year = NULL, year_list = NULL))
  }
  # 4-digit years only, as in Python and Stata: anything else is an error of
  # class "unicef_invalid_request" naming what was given (it was "Year must
  # be 4 digits", after a "NAs introduced by coercion" warning).
  given <- paste(year, collapse = ",")
  yr4 <- function(x) {
    txt <- trimws(as.character(x))
    if (length(txt) == 0 || any(!grepl("^[0-9]{4}$", txt))) {
      .stop_invalid_request(sprintf(
        'year takes 4-digit years: 2020, "2015:2023" or "2015,2018,2020" (got: %s).', given))
    }
    as.integer(txt)
  }
  if (is.numeric(year)) yr4(year)
  if (is.character(year)) {
    if (length(year) != 1) yr4(year)
    parts <- trimws(strsplit(year, "[:,]")[[1]])
    yr4(parts)
    if (grepl(":", year) && length(parts) != 2) yr4(year)
  }

  # Single integer
  if (is.numeric(year) && length(year) == 1) {
    return(list(start_year = as.integer(year), end_year = as.integer(year), year_list = NULL))
  }

  # Vector of integers (list of years)
  if (is.numeric(year) && length(year) > 1) {
    years <- as.integer(year)
    return(list(
      start_year = min(years),
      end_year = max(years),
      year_list = sort(years)
    ))
  }

  # String formats
  if (is.character(year)) {
    # Range format: "2015:2023"
    if (grepl(":", year)) {
      parts <- strsplit(year, ":")[[1]]
      if (length(parts) == 2) {
        start <- as.integer(trimws(parts[1]))
        end <- as.integer(trimws(parts[2]))
        return(list(start_year = start, end_year = end, year_list = NULL))
      }
    }

    # List format: "2015,2018,2020"
    if (grepl(",", year)) {
      years <- as.integer(trimws(strsplit(year, ",")[[1]]))
      return(list(
        start_year = min(years),
        end_year = max(years),
        year_list = sort(years)
      ))
    }

    # Single year as string: "2020"
    yr <- as.integer(year)
    return(list(start_year = yr, end_year = yr, year_list = NULL))
  }

  .stop_invalid_request(sprintf(
    'year takes 4-digit years: 2020, "2015:2023" or "2015,2018,2020" (got: %s).', given))
}

#' Signal a request unicefData() cannot send
#'
#' An error of class \code{unicef_invalid_request} (a malformed year, or
#' neither an indicator nor a dataflow), as Python raises
#' \code{InvalidRequestError} and Stata exits with r(198).
#' @keywords internal
.stop_invalid_request <- function(msg) {
  stop(structure(class = c("unicef_invalid_request", "error", "condition"),
                 list(message = msg, call = NULL)))
}

#' Stop when a dataflow does not exist
#'
#' An error of class \code{unicef_not_found} (\code{e$dataflow}) for a
#' dataflow the UNICEF warehouse does not have, as Python raises
#' \code{SDMXNotFoundError} and Stata exits with r(677). It used to be
#' ignored: the fallbacks ran and returned another dataflow's data. A
#' dataflow with a schema shipped with the package exists; for any other, one
#' request to the dataflow endpoint: 404 is the error, anything else (a
#' dataflow added since the schemas were synced, no network) lets the call go
#' on as before.
#' @keywords internal
.check_dataflow_exists <- function(dataflow) {
  if (is.null(dataflow)) return(invisible(NULL))
  dir <- tryCatch(.find_metadata_dir(), error = function(e) NULL)
  for (flow in unique(toupper(trimws(as.character(dataflow))))) {
    if (!nzchar(flow)) next
    if (!is.null(dir) && file.exists(file.path(dir, "dataflows", paste0(flow, ".yaml")))) next
    url <- sprintf("https://sdmx.data.unicef.org/ws/public/sdmxapi/rest/dataflow/UNICEF/%s/latest", flow)
    status <- tryCatch(httr::status_code(httr::GET(url, httr::timeout(30))),
                       error = function(e) NA_integer_)
    if (identical(as.integer(status), 404L)) {
      stop(structure(
        class = c("unicef_not_found", "error", "condition"),
        list(message = sprintf(
          "Not Found (404): Dataflow '%s' does not exist. List the dataflows with list_dataflows().",
          flow),
          call = NULL, dataflow = flow, indicator = NULL, tried_dataflows = flow)
      ))
    }
  }
  invisible(NULL)
}

#' Apply circa matching to find closest available years
#'
#' For each country, find observations closest to the target year(s).
#' Different countries may have different actual years in the result.
#'
#' @param df Data frame with iso3, period, value columns
#' @param target_years Vector of target years to match
#' @param extra Dimensions of the served dataflows (.dataflow_dimensions)
#' @return Data frame with observations closest to each target year
#' @keywords internal
apply_circa <- function(df, target_years, extra = character(0)) {
  if (!"period" %in% names(df) || !"iso3" %in% names(df)) {
    return(df)
  }

  # Rows with no value are not candidates, as in Python and Stata (an
  # all-NA series returned an NA row here).
  if ("value" %in% names(df)) {
    df <- df[!is.na(df$value), , drop = FALSE]
  }
  if (nrow(df) == 0) {
    return(df)
  }

  # A series is a country and its dimension values, so sex = "ALL" keeps the
  # nearest year for F, M and _T each (it kept one row per country and
  # indicator). See .series_key.
  group_cols <- .series_key(df, extra)
  # Each source row's id: a row nearest two targets is one row (#479)
  df$.circa_row <- seq_len(nrow(df))

  results <- list()

  for (target in target_years) {
    # Nearest first; on a tie the earlier year, as for nearest_year. Every
    # row of that period stays: two sources in the nearest year are both
    # returned, and no_total_served says so (#473).
    closest <- df %>%
      dplyr::mutate(.dist = abs(period - target)) %>%
      dplyr::arrange(.dist, period) %>%
      dplyr::group_by(dplyr::across(dplyr::all_of(group_cols))) %>%
      dplyr::filter(period == dplyr::first(period)) %>%
      dplyr::ungroup() %>%
      dplyr::select(-.dist) %>%
      dplyr::mutate(target_year = target)

    results[[length(results) + 1]] <- closest
  }

  result <- dplyr::bind_rows(results)
  # Read before the duplicates go: a row nearest two targets substitutes for
  # both (#469)
  circa_warnings <- .circa_year_used(result)

  # The same source row nearest two targets: once. Only that: two rows alike
  # in every column are exact duplicates, which the duplicates step drops or,
  # with keep_duplicates = TRUE, keeps, as without circa; circa dropped them
  # whatever keep_duplicates said (#479).
  result <- result %>%
    dplyr::distinct(.circa_row, .keep_all = TRUE) %>%
    dplyr::select(-.circa_row)

  if (!is.null(circa_warnings)) attr(result, "circa_warnings") <- circa_warnings
  return(result)
}

# A period as the hint writes it: 2016, 2015.917, 2014.5 (three decimals at
# most, trailing zeros dropped); the same in Python and Stata.
.fmt_period <- function(p) sub("\\.$", "", sub("0+$", "", sprintf("%.3f", p)))

# The circa_year_used warnings (spec warning_codes; #469): one per indicator
# whose circa rows include another year than the one requested (floor(period)
# != target, so 2016.5 for 2016 is the year asked for). The hint lists, per
# country and target, the periods returned ("BGD 2016 -> 2015.917/2014.5"), at
# most 20 items, then "and N more". Issued with warning() and returned as a
# data frame (code, message, hint). The same rule and words in Python
# (_circa_year_used) and Stata (_unicef_circa_used).
.circa_year_used <- function(picked, cap = 20L) {
  if (is.null(picked) || nrow(picked) == 0 || !"target_year" %in% names(picked)) return(NULL)
  inds <- if ("indicator" %in% names(picked)) {
    sort(unique(as.character(picked$indicator)), method = "radix")
  } else NA_character_
  out <- NULL
  for (ind in inds) {
    rows <- if (is.na(ind)) picked else picked[as.character(picked$indicator) == ind, , drop = FALSE]
    n_countries <- length(unique(rows$iso3))
    # A missing period (a TIME_PERIOD that did not convert) is not another
    # year: left out of the hint, as in Python and Stata; its country still
    # counts in the denominator.
    sub_rows <- rows[!is.na(rows$period) & floor(rows$period) != rows$target_year, , drop = FALSE]
    if (nrow(sub_rows) == 0) next
    keys <- unique(sub_rows[, c("iso3", "target_year")])
    keys <- keys[order(keys$iso3, keys$target_year, method = "radix"), , drop = FALSE]
    items <- vapply(seq_len(nrow(keys)), function(i) {
      g <- sub_rows[sub_rows$iso3 == keys$iso3[i] & sub_rows$target_year == keys$target_year[i], ]
      # De-duplicated after formatting, as Python and Stata: 2015.9166 and
      # 2015.9171 are both written 2015.917, once (#479).
      sprintf("%s %d -> %s", keys$iso3[i], as.integer(keys$target_year[i]),
              paste(unique(.fmt_period(sort(unique(g$period)))), collapse = "/"))
    }, "")
    hint <- paste(utils::head(items, cap), collapse = "; ")
    if (length(items) > cap) hint <- paste0(hint, "; and ", length(items) - cap, " more")
    message_text <- sprintf("%scirca used another year than requested for %d of %d countries",
                            if (is.na(ind)) "" else paste0(ind, ": "),
                            length(unique(sub_rows$iso3)), n_countries)
    warning(message_text, call. = FALSE)
    out <- rbind(out, data.frame(code = "circa_year_used", message = message_text,
                                 hint = hint, stringsAsFactors = FALSE))
  }
  out
}

# For circa, latest and mrv: in a series and calendar year where a row with
# data_source_priority 1 has a value, the rows with priority 0 are set aside
# before the choice (#480). NUTRITION marks with 0 a second survey in the
# same calendar year that the custodian does not prefer; each such year has
# exactly one 1. Without this, latest took the later month: PAK
# NT_BF_CBF_12_15 gave NNS 2018-09 (68.4, priority 0), not DHS 2018-02 (69.6,
# priority 1). A year with no 1 is left as it is; a row with no priority is
# never set aside. The series is .series_key's (data_source left out).
# Returns list(kept, aside). The same rule in Python (_prefer_priority_source)
# and Stata (_unicef_prefer_priority).
.prefer_priority_source <- function(df, extra = character(0)) {
  if (nrow(df) == 0 || !all(c("data_source_priority", "period", "iso3") %in% names(df))) {
    return(list(kept = df, aside = df[0, , drop = FALSE]))
  }
  pr <- suppressWarnings(as.numeric(as.character(df$data_source_priority)))
  yr <- floor(suppressWarnings(as.numeric(df$period)))
  has_value <- if ("value" %in% names(df)) !is.na(df$value) else rep(TRUE, nrow(df))
  key <- .series_key(df, extra)
  g <- do.call(paste, c(unname(lapply(df[key], as.character)), list(yr), sep = "\x1f"))
  has1 <- stats::ave(as.integer(!is.na(pr) & pr == 1 & has_value), g, FUN = max) == 1
  aside <- !is.na(pr) & pr == 0 & has1 & !is.na(yr)
  list(kept = df[!aside, , drop = FALSE], aside = df[aside, , drop = FALSE])
}

# The rows .prefer_priority_source set aside that the plain choice would have
# returned: the same steps as unicefData() (year list or circa, dropna, mrv,
# latest, in that order) on the rows kept and set aside together.
# source_priority_used is said only for these, so only where the preference
# changed the rows returned; where the preferred source was already the one
# chosen (it was the later survey of that year) nothing is said: in NUTRITION
# 26 of 28 warnings were of that kind. The same rule in Python
# (_priority_aside_chosen) and Stata (_unicef_prefer_priority).
.priority_aside_chosen <- function(kept, aside, extra = character(0), year_list = NULL,
                                   circa_targets = NULL, mrv = NULL, latest = FALSE,
                                   dropna = FALSE) {
  if (is.null(aside) || nrow(aside) == 0) return(aside)
  kept$.sp_id <- rep(0L, nrow(kept))
  marked <- aside
  marked$.sp_id <- seq_len(nrow(aside))
  rows <- rbind(kept, marked)
  # circa's own warnings were said on the rows kept
  suppressWarnings({
    if (!is.null(circa_targets) && "period" %in% names(rows)) {
      rows <- apply_circa(rows, circa_targets, extra)
    } else if (!is.null(year_list) && "period" %in% names(rows)) {
      rows <- rows[rows$period %in% year_list, , drop = FALSE]
    }
    if (isTRUE(dropna) && "value" %in% names(rows)) rows <- rows[!is.na(rows$value), , drop = FALSE]
    if (!is.null(mrv) && mrv > 0 && "iso3" %in% names(rows)) rows <- apply_mrv(rows, mrv, extra)
    if (isTRUE(latest) && "iso3" %in% names(rows)) rows <- apply_latest(rows, extra)
  })
  aside[seq_len(nrow(aside)) %in% rows$.sp_id, , drop = FALSE]
}

# The source_priority_used warnings (spec warning_codes; #480): for the rows
# .prefer_priority_source set aside that the plain choice would have returned
# (.priority_aside_chosen) whose series and calendar year are in the result
# (the year chosen), one per indicator, in code order: "<ind>: a
# source with data_source_priority 1 was used over another in the same year
# for <k> of <n> countries" (n: the countries returned). The hint lists, per
# country and year, the sources set aside and the ones used ("PAK 2018:
# Pakistan NNS 2018 -> Pakistan DHS 2017-18"; periods where there is no
# data_source), at most 20 items, then "and N more". Issued with warning()
# and returned as a data frame (code, message, hint). The same rule and words
# in Python (_source_priority_used) and Stata (_unicef_prefer_priority).
.source_priority_used <- function(aside, result, extra = character(0), cap = 20L) {
  if (is.null(aside) || nrow(aside) == 0 || is.null(result) || nrow(result) == 0 ||
      !all(c("period", "data_source_priority") %in% names(result))) return(NULL)
  key <- intersect(.series_key(aside, extra), names(result))
  gk <- function(d) do.call(paste, c(unname(lapply(d[key], as.character)),
                                     list(floor(suppressWarnings(as.numeric(d$period)))), sep = "\x1f"))
  rpr <- suppressWarnings(as.numeric(as.character(result$data_source_priority)))
  used <- result[!is.na(rpr) & rpr == 1, , drop = FALSE]
  hits <- aside[gk(aside) %in% gk(used), , drop = FALSE]
  if (nrow(hits) == 0) return(NULL)
  # The sources used are those of the same series and year, not of another
  # sex or age of that country (review of #484; as Stata)
  used <- used[gk(used) %in% gk(hits), , drop = FALSE]
  label <- function(rows) {
    vals <- if ("data_source" %in% names(rows)) {
      unique(stats::na.omit(as.character(rows$data_source)))
    } else unique(.fmt_period(stats::na.omit(as.numeric(rows$period))))
    paste(sort(vals, method = "radix"), collapse = "/")
  }
  inds <- if ("indicator" %in% names(hits)) {
    sort(unique(as.character(hits$indicator)), method = "radix")
  } else NA_character_
  out <- NULL
  for (ind in inds) {
    of_ind <- function(d) if (is.na(ind)) d else d[as.character(d$indicator) == ind, , drop = FALSE]
    sub_rows <- of_ind(hits)
    u <- of_ind(used)
    sub_yr <- floor(as.numeric(sub_rows$period))
    u_yr <- floor(as.numeric(u$period))
    keys <- unique(data.frame(iso3 = as.character(sub_rows$iso3), yr = sub_yr, stringsAsFactors = FALSE))
    keys <- keys[order(keys$iso3, keys$yr, method = "radix"), , drop = FALSE]
    items <- vapply(seq_len(nrow(keys)), function(i) {
      g <- sub_rows[sub_rows$iso3 == keys$iso3[i] & sub_yr == keys$yr[i], , drop = FALSE]
      k <- u[u$iso3 == keys$iso3[i] & u_yr == keys$yr[i], , drop = FALSE]
      sprintf("%s %d: %s -> %s", keys$iso3[i], as.integer(keys$yr[i]), label(g), label(k))
    }, "")
    hint <- paste(utils::head(items, cap), collapse = "; ")
    if (length(items) > cap) hint <- paste0(hint, "; and ", length(items) - cap, " more")
    message_text <- sprintf(
      "%sa source with data_source_priority 1 was used over another in the same year for %d of %d countries",
      if (is.na(ind)) "" else paste0(ind, ": "),
      length(unique(sub_rows$iso3)), length(unique(of_ind(result)$iso3)))
    warning(message_text, call. = FALSE)
    out <- rbind(out, data.frame(code = "source_priority_used", message = message_text,
                                 hint = hint, stringsAsFactors = FALSE))
  }
  out
}

# The dimensions a caller can select (an option in all three languages). One
# with no _T keeps every value by design (the keep_all default), so it is not
# a no_total_served candidate: sex F and M would warn on every such indicator.
.selectable_dims <- c("sex", "age", "wealth_quintile", "residence", "maternal_edu_lvl",
                      "disability_status", "education_level")

# items joined by ", ", at most cap of them, then "and N more".
.capped_list <- function(items, cap) {
  if (length(items) <= cap) return(paste(items, collapse = ", "))
  paste0(paste(items[seq_len(cap)], collapse = ", "), ", and ", length(items) - cap, " more")
}

# The no_total_served warnings (spec warning_codes; #470): one per indicator
# and dimension D when two returned rows share country, period, indicator and
# every other dimension and differ only in D, a dimension of the served
# dataflow that holds no _T and that no option selects (data_source,
# service_type, vaccine, ...); data_source also where it is an attribute (most
# dataflows), as two sources in one country-year always need a choice, after
# latest, mrv and circa too (#473). A D with one value per country-year (one
# survey a year, the usual case) raises nothing. Message "HVA_PREV_KNOW: data_source
# has no total; 1 country-year has 2 values"; the hint lists the values in the
# split rows and the country-years, at most 10 and 5 ("and N more"), and how to
# keep one. rows: the rows returned, after latest/mrv/circa, before a wide
# layout; dims: the served dataflows' dimensions (.dataflow_dimensions), none
# (no schema): only data_source; wide: a wide format was asked for, so for
# data_source the hint adds that the layout keeps one row per source there
# (#476 D3). Issued with warning() and returned as a data
# frame (code, message, hint). The same rule and words in Python
# (_no_total_served) and Stata (_unicef_no_total).
.no_total_served <- function(rows, dims, cy_cap = 5L, value_cap = 10L, wide = FALSE) {
  if (is.null(rows) || nrow(rows) == 0 ||
      !all(c("iso3", "period") %in% names(rows))) return(NULL)
  candidates <- dims[dims %in% names(rows) & !dims %in% c(.selectable_dims, "unit_measure")]
  # data_source, a dimension in three dataflows and an attribute in the rest:
  # two sources in one country-year always need a choice (#473)
  if (.not_a_series_dim %in% names(rows)) candidates <- union(candidates, .not_a_series_dim)
  if (length(candidates) == 0) return(NULL)
  key <- .series_key(rows, dims)
  if (.not_a_series_dim %in% names(rows)) key <- c(key, .not_a_series_dim)
  inds <- if ("indicator" %in% names(rows)) {
    sort(unique(as.character(rows$indicator)), method = "radix")
  } else NA_character_
  out <- NULL
  for (ind in inds) {
    sub_rows <- if (is.na(ind)) rows else rows[as.character(rows$indicator) == ind, , drop = FALSE]
    for (d in candidates) {
      v <- as.character(sub_rows[[d]])
      held <- sub_rows[!is.na(v) & nzchar(v), , drop = FALSE]
      vals <- as.character(held[[d]])
      if (length(unique(vals)) < 2 || any(vals == "_T")) next
      # Every other dimension and the period, as text, a missing value a key
      # like any other
      by <- c(setdiff(key, d), "period")
      gkey <- do.call(paste, c(lapply(by, function(col) {
        x <- as.character(held[[col]])
        x[is.na(x)] <- "\001"
        x
      }), sep = "\002"))
      n_values <- as.integer(stats::ave(seq_along(vals), gkey,
                                        FUN = function(i) length(unique(vals[i]))))
      hit <- n_values >= 2
      if (!any(hit)) next
      split_rows <- held[hit, , drop = FALSE]
      k_min <- min(n_values[hit])
      k_max <- max(n_values[hit])
      cy <- unique(data.frame(iso3 = as.character(split_rows$iso3),
                              period = as.numeric(split_rows$period),
                              stringsAsFactors = FALSE))
      cy <- cy[order(cy$iso3, cy$period, method = "radix"), , drop = FALSE]
      n_cy <- nrow(cy)
      k_txt <- if (k_min == k_max) as.character(k_max) else sprintf("%d to %d", k_min, k_max)
      message_text <- sprintf("%s%s has no total; %d country-year%s %s %s values",
                              if (is.na(ind)) "" else paste0(ind, ": "), d, n_cy,
                              if (n_cy == 1) "" else "s", if (n_cy == 1) "has" else "have",
                              k_txt)
      value_items <- sort(unique(as.character(split_rows[[d]])), method = "radix")
      hint <- sprintf("%s: %s (%s); keep one by filtering %s after the download", d,
                      .capped_list(value_items, value_cap),
                      .capped_list(paste(cy$iso3, .fmt_period(cy$period)), cy_cap), d)
      # In a wide format such a country-year is one row per source (#476 D3)
      if (isTRUE(wide) && d == .not_a_series_dim) {
        hint <- paste0(hint, "; the wide layout keeps one row per source for these country-years")
      }
      warning(message_text, call. = FALSE)
      out <- rbind(out, data.frame(code = "no_total_served", message = message_text,
                                   hint = hint, stringsAsFactors = FALSE))
    }
  }
  out
}

# The columns that identify a series for circa, latest and mrv, besides iso3:
# the dimensions, as Stata's _unicef_circa_key and Python's _CIRCA_KEY. A list
# of what to keep, not of what to leave out: the attribute columns differ by
# dataflow and by observation.
.series_key_dims <- c("indicator", "sex", "age", "wealth_quintile", "residence",
                      "maternal_edu_lvl", "disability_status", "education_level",
                      "ethnic_group", "head_of_house", "reporting_lvl", "freq_coll",
                      "geo_type", "unit")

# Where a number comes from, not what is measured: never part of a series
# (#473). Its values are survey rounds ("Demographic and Health Survey 2011",
# MNCH_SRC_2917), so with it in the key nearly every series had one
# observation and circa, latest and mrv returned every survey.
.not_a_series_dim <- "data_source"

# iso3 and every dimension column of df but data_source: what one series
# shares. The same key for circa, latest and mrv, in R, Python and Stata
# (#274, #473). extra adds the served dataflows' dimensions
# (.dataflow_dimensions).
.series_key <- function(df, extra = character(0)) {
  c("iso3", setdiff(intersect(unique(c(.series_key_dims, extra)), names(df)),
                    .not_a_series_dim))
}

# The dimensions of the dataflows that served the data, lower case:
# sub_domain, sch_type and the like, which .series_key_dims does not name.
# With nofilter, or any other value than _T, they tell one series from
# another (#274). Empty when no schema is shipped.
.dataflow_dimensions <- function(flows) {
  dims <- character(0)
  for (flow in unique(stats::na.omit(as.character(flows)))) {
    if (!nzchar(flow)) next
    d <- tryCatch(suppressMessages(dataflow_schema(flow)$dimensions),
                  error = function(e) character(0))
    dims <- union(dims, tolower(as.character(d)))
  }
  setdiff(dims, c("ref_area", "country", "indicator", "time_period"))
}

.classify_year_miss <- function(avail_years,
                                countries = NULL,
                                start_year = NULL,
                                end_year = NULL,
                                year_list = NULL,
                                indicator = NULL) {
  # Why a year-filtered result is empty, from the years the data has for the
  # requested countries (all countries when none was requested). The same
  # rule and words as Python (_classify_year_miss) and Stata
  # (_unicef_year_miss): year_beyond_range when every requested year is
  # before the first year with data or after the last, else year_not_found
  # (a gap). nearest_year: the year with data nearest a requested year (the
  # earlier on a tie).
  avail <- sort(unique(as.integer(avail_years)))
  avail <- avail[!is.na(avail)]
  where <- paste(countries, collapse = ", ")
  for_where <- if (nzchar(where)) paste0(" for ", where) else ""
  prefix <- if (!is.null(indicator) && nzchar(indicator[1])) paste0(indicator[1], ": ") else ""

  if (!is.null(year_list)) {
    targets <- sort(unique(as.integer(year_list)))
    targets <- targets[!is.na(targets)]
    year_desc <- paste(targets, collapse = ", ")
    query_year <- targets
    dist <- function(y) min(abs(y - targets))
    beyond <- length(avail) > 0 && all(targets < avail[1] | targets > avail[length(avail)])
  } else {
    lo <- as.integer(start_year %||% end_year)
    hi <- as.integer(end_year %||% start_year)
    year_desc <- if (lo == hi) as.character(lo) else sprintf("%d-%d", lo, hi)
    query_year <- if (lo == hi) lo else as.integer((lo + hi) %/% 2)
    dist <- function(y) max(lo - y, y - hi, 0L)
    beyond <- length(avail) > 0 && (hi < avail[1] || lo > avail[length(avail)])
  }

  nearest <- if (length(avail) > 0) {
    d <- vapply(avail, dist, numeric(1))
    avail[which(d == min(d))[1]]
  } else {
    NA_integer_
  }
  span <- if (length(avail) == 0) "" else if (avail[1] == avail[length(avail)]) {
    as.character(avail[1])
  } else {
    sprintf("%d-%d", avail[1], avail[length(avail)])
  }
  n <- length(avail)
  if (beyond) {
    status <- "year_beyond_range"
    message <- sprintf("%sno data%s in %s, which is outside the years with data%s (%s); the nearest is %s.",
                       prefix, for_where, year_desc, for_where, span, nearest)
  } else {
    status <- "year_not_found"
    message <- sprintf("%sno data%s in %s. There is data%s in %d other %s (%s); the nearest is %s.",
                       prefix, for_where, year_desc, for_where, n,
                       if (n == 1) "year" else "years", span, nearest)
  }
  list(
    query_status = status,
    query_year = query_year,
    available_years = avail,
    nearest_year = nearest,
    message = message
  )
}

# =============================================================================
# #### 3. SDMX Fetchers ####
# =============================================================================

# Source core functions (only needed when sourcing directly, not as a package)
# When loaded as a package, unicefData_raw is already available via namespace
if (!exists("unicefData_raw", mode = "function")) {
  # Only try to source if we're running as a standalone script (not as package)
  script_file <- sys.frame(1)$ofile
  if (!is.null(script_file)) {
    script_dir <- dirname(script_file)
    core_path <- file.path(script_dir, "unicef_core.R")
    if (file.exists(core_path)) {
      source(core_path, local = FALSE)
    }
  }
  # No warning needed - when loaded as package, unicef_core.R is loaded via NAMESPACE
}

# Note: HTTP fetching is handled by .fetch_sdmx() in utils.R
# Data fetching with 404 fallback is handled by fetch_sdmx_text() in unicef_core.R

#' @title List Available UNICEF SDMX Flows
#' @description
#' Download and cache the SDMX data-flow definitions from the UNICEF REST endpoint.
#' @param cache_dir Character path to cache directory.
#' @param retry Integer, number of retries.
#' @return A tibble with columns \code{id}, \code{agency}, and \code{version}
#' @export
list_unicef_flows <- memoise::memoise(
  function(cache_dir = tools::R_user_dir("unicefData","cache"), retry = 3) {
    url <- "https://sdmx.data.unicef.org/ws/public/sdmxapi/rest/dataflow/UNICEF?references=none&detail=full"
    xml_text <- .fetch_sdmx(url, retry = retry)
    doc <- xml2::read_xml(xml_text)
    # Use namespace-aware XPath
    ns <- xml2::xml_ns(doc)
    dfs <- xml2::xml_find_all(doc, ".//str:Dataflow", ns)
    tibble::tibble(
      id      = xml2::xml_attr(dfs, "id"),
      agency  = xml2::xml_attr(dfs, "agencyID"),
      version = xml2::xml_attr(dfs, "version"),
      name    = xml2::xml_text(xml2::xml_find_first(dfs, "./com:Name[@xml:lang='en']", ns))
    )
  }
)

#' @title List SDMX codelist for a given flow + dimension
#' @param flow character flow ID, e.g. "NUTRITION"
#' @param dimension character dimension ID within that flow, e.g. "INDICATOR"
#' @param cache_dir Character path to cache directory.
#' @param retry Integer, number of retries.
#' @return A tibble with columns \code{code} and \code{description}
#' @export
list_unicef_codelist <- memoise::memoise(
  function(flow, dimension, cache_dir = tools::R_user_dir("unicefData","cache"), retry = 3) {
    stopifnot(is.character(flow), is.character(dimension), length(flow) == 1, length(dimension) == 1)
    url <- sprintf(
      "https://sdmx.data.unicef.org/ws/public/sdmxapi/rest/structure/codelist/UNICEF.%s.%s?references=none&detail=full",
      flow, dimension
    )
    xml_text <- .fetch_sdmx(url, retry = retry)
    doc <- xml2::read_xml(xml_text)
    codes <- xml2::xml_find_all(doc, ".//Code")
    tibble::tibble(
      code        = xml2::xml_attr(codes, "value"),
      description = xml2::xml_text(xml2::xml_find_first(codes, "./Description"))
    )
  }
)

# =============================================================================
# #### 4. Main API ####
# =============================================================================

#' @title Fetch UNICEF SDMX data or structure
#' @description
#' Download UNICEF indicator data from the SDMX data warehouse.
#' Supports automatic paging, retrying on transient failure, memoisation, and tidy-up.
#'
#' This function uses unified parameter names consistent with the Python package.
#'
#' @section Time Period Handling:
#' The UNICEF SDMX API returns TIME_PERIOD values in various formats (annual "2020"
#' or monthly "2020-03"). This function automatically converts monthly periods to
#' decimal years for consistent time-series analysis:
#' \itemize{
#'   \item "2020" becomes 2020.0 (integer year)
#'   \item "2020-01" becomes 2020.0833 (2020 + 1/12, January)
#'   \item "2020-06" becomes 2020.5000 (2020 + 6/12, June)
#'   \item "2020-11" becomes 2020.9167 (2020 + 11/12, November)
#' }
#' Formula: decimal_year = year + month/12
#'
#' @param indicator Character vector of indicator codes (e.g., "CME_MRY0T4").
#' @param dataflow Character vector of dataflow IDs (e.g., "CME", "NUTRITION").
#' @param countries Character vector of ISO3 country codes (e.g., c("ALB", "USA")).
#'   If NULL (default), fetches all countries.
#' @param year Year specification. Supports multiple formats:
#'   \itemize{
#'     \item NULL: All available years (default)
#'     \item Single integer: Just that year (e.g., 2020)
#'     \item String with colon: Range (e.g., "2015:2023")
#'     \item String with comma: Non-contiguous years (e.g., "2015,2018,2020")
#'     \item Integer vector: Explicit list of years (e.g., c(2015, 2018, 2020))
#'   }
#' @param sex Sex disaggregation: "_T" (total, default), "F" (female), "M" (male),
#'   c("F", "M") or "F+M" (both), "ALL" or NULL (every value).
#'   Every disaggregation (sex, age, wealth, residence, maternal_edu,
#'   education_level, disability) takes one code, several (a vector, or one
#'   string separated by "+", spaces or commas; any case) or "ALL" (every
#'   value served, the total included). Codes that are not served are dropped
#'   with a warning; if none is served the result has 0 rows. The same rule
#'   applies in Python and Stata.
#'   With no selection, each dimension keeps its total "_T" wherever "_T" is
#'   served, whatever the indicator metadata says. Where "_T" is not served,
#'   age takes the first served of "Y0T4", "Y0T14", "Y0T17", "Y15T49",
#'   "ALLAGE"; disability takes "PD" (persons without disabilities); any other
#'   dimension keeps every value. Dimensions with no option of their own
#'   (head_of_house, ethnic_group, ...) follow the same rule. A default only
#'   keeps values that are served, so it never empties a result; when it leaves
#'   other values out, a note names them. A selection on a dimension the
#'   indicator does not have is ignored, with a warning. \code{raw = TRUE}
#'   applies no default.
#' @param totals Logical; if TRUE, the request asks the server for "_T" in every
#'   dimension of the dataflow (a smaller download). If FALSE (default), every
#'   value is downloaded and the defaults described under \code{sex} pick the
#'   total afterwards. As in Python.
#' @param age Filter by age group: one SDMX AGE code, several, or "ALL". Default is
#'   NULL: "_T", else the first served of "Y0T4", "Y0T14", "Y0T17",
#'   "Y15T49", "ALLAGE", else every age.
#' @param wealth Filter by wealth quintile (e.g. "Q1", c("Q1", "Q5"), "ALL").
#'   Default is NULL: "_T" where served, else every value.
#' @param residence Filter by residence (e.g. "U", "R", "U+R", "ALL"). The
#'   words "URBAN", "RURAL" and "TOTAL" (any case) mean U, R and _T. Default
#'   is NULL: "_T" where served, else every value.
#' @param maternal_edu Filter by maternal education (MATERNAL_EDU_LVL). Default is NULL: "_T"
#'   where served, else every value.
#' @param education_level Filter by the EDUCATION_LEVEL dimension - distinct
#'   from maternal_edu (MATERNAL_EDU_LVL): two SDMX dimensions, two parameters
#'   (canonical grammar, alignment plan G1). Default is NULL: "_T" where
#'   served, else every value (case E01).
#' @param disability Filter by disability status (DISABILITY_STATUS: "_T",
#'   "PD", "PWD"). Default is NULL: "_T" where served, else "PD" (persons
#'   without disabilities), else every value. Canonical short name shared with
#'   Python/Stata (G2).
#' @param tidy Logical; if TRUE (default), returns cleaned tibble with standardized column names.
#' @param include_label_columns Logical; if FALSE (default), drops human-readable label-expansion columns added by SDMX when labels=both; produces a codes-only schema consistent across R/Python/Stata.
#' @param country_names Logical; if TRUE (default), adds country name column.
#' @param max_retries Number of retry attempts on failure (default: 3).
#'   Previously called 'retry'. Both parameter names are supported.
#' @param fallback_dataflows Logical; if TRUE (default), a dataflow that does
#'   not serve the indicator is followed by the other dataflows that may. If
#'   FALSE, only \code{dataflow} (or the one detected) is requested, and one
#'   that does not serve the indicator is an error of class
#'   \code{unicef_not_found}. Python's \code{fallback_dataflows}, Stata's
#'   \code{nofallback}.
#' @param subnational Logical; if TRUE, allow the subnational dataflows (ids
#'   ending \code{_SUBNAT}, \code{_SUB} or \code{_SUBNATIONAL}, or containing
#'   \code{_SUBNAT_}, such as \code{EDUCATION_FLS_SUBNATIONAL} or
#'   \code{CME_SUBNATIONAL}); a message says the download may be large.
#'   Default FALSE: they are restricted for their size. A subnational dataflow
#'   named in \code{dataflow}, or resolved first for the indicator, is an error
#'   of class \code{unicef_invalid_request} (with several indicators, that
#'   indicator is skipped with a warning), and the fallbacks leave them out.
#'   Through 3.1.0 only Stata had it. Python's \code{subnational=True},
#'   Stata's \code{subnational}.
#' @param cache Logical; if TRUE, memoises results.
#' @param detail "data" (default) or "structure" for metadata.
#' @param version Optional SDMX version; if NULL, auto-detected.
#' @param labels Label format for SDMX requests: "id" (codes only, default),
#'   "name" (labels only), or "both" (codes and labels).
#' @param metadata Metadata detail level: "light" (default) or "full".
#' @param format Output format (spec returns.modes). No wide format merges
#'   observations: every wide format carries \code{geo_type} right after
#'   \code{country}, and a disaggregation dimension with more than one value
#'   in the result stays an id column (plan step W2).
#'   \itemize{
#'     \item \code{"long"} (default): one row per observation.
#'     \item \code{"wide"}: years as columns (\code{y2015}, \code{y2016}, ...).
#'       Id columns: iso3, country, geo_type, the country columns, indicator
#'       when several are requested, and each dimension with more than one
#'       value.
#'     \item \code{"wide_indicators"}: indicators as columns, also for one
#'       indicator. Id columns: iso3, country, geo_type, period, the country
#'       columns, and each dimension with more than one value.
#'     \item \code{"wide_dimensions"}: the dimensions in \code{pivot} as
#'       columns (\code{value_<code>}; the codes joined by \code{_} for
#'       several). Id columns: iso3, country, geo_type, period, indicator, the
#'       country columns, and every other dimension present.
#'   }
#'   Two rows for one cell that are not the same observation are an error of
#'   class \code{unicef_invalid_request} naming the cells; \code{format =
#'   "long"} returns them. Rows the same in every column the layout keeps fill
#'   their cell once; a row with no period (wide) or no code in a pivot
#'   dimension is left out with a warning. An unknown format is
#'   \code{unicef_invalid_request}, before any request. The former names are
#'   kept as aliases: \code{"wide_attributes"} is \code{"wide_dimensions"},
#'   and \code{"wide_sex"}, \code{"wide_age"}, \code{"wide_wealth"},
#'   \code{"wide_residence"} and \code{"wide_maternal_edu"} are
#'   \code{"wide_dimensions"} with that dimension as the pivot (and every
#'   value of it selected).
#' @param pivot For \code{format = "wide_dimensions"}, the dimension(s) to
#'   pivot: any dimension of the result, by its canonical name, e.g.
#'   \code{pivot = "sex"} or \code{pivot = c("sex", "wealth_quintile")}.
#'   \code{format = "wide_dimensions"} with no pivot, an attribute
#'   (\code{obs_status}, \code{unit}, \code{data_source}, ...) in it, or a
#'   dimension the result does not hold, is an error of class
#'   \code{unicef_invalid_request}.
#' @param latest Logical; if TRUE, keep only the most recent non-missing value
#'   of each series: a country, an indicator and its dimension values but
#'   \code{data_source} (\code{sex = "ALL"} keeps one row per sex). The year
#'   may differ by series. Two sources in the latest year are both kept, with
#'   the \code{no_total_served} warning: choose one after the download (#473).
#'   A row with no period is never taken. Not with \code{mrv}: the two
#'   together stop with an error of class \code{unicef_invalid_request}, in
#'   all three languages (#479). Useful for cross-sectional analysis.
#' @param circa Logical; if TRUE, for each specified year find the closest available
#'   data point. When exact years aren't available, returns observations with periods
#'   closest to the requested year(s). Different countries may have different actual
#'   years. Only applies when specific years are requested. A row with no
#'   period is never taken. \code{keep_duplicates} applies as without circa:
#'   a row nearest two years is returned once (#479).
#' @param add_metadata Character vector of metadata to add. Country-level
#'   options come offline from the shipped country-aggregates store
#'   (Country-and-Region-Metadata ETL; `NA` on aggregate rows): "region"
#'   (UNICEF reporting region, top level; alias "reporting_region"),
#'   "programme_region" (UNICEF regional office), "income_group" (current World
#'   Bank income level), "continent" (six continents from UNSD M49),
#'   "wb_region", "who_region", and the logical flags "sids", "ldc", "lldc".
#'   Each classification key adds its label column and a `<key>_code`
#'   companion (`region_code` = "UNICEF_SSA", `income_group_code` = "WB_LMI").
#'   Indicator-level options: "indicator_name" (filled by default from the shipped metadata), "indicator_category". Also accepts RDM
#'   (UNICEF Reference Data Management) enrichment keywords joined from the
#'   shipped indicator registry by indicator code: "definition", "sector",
#'   "domain", "custodian", "data_sources", "unit" (each adds a character
#'   column of the same name; "unit" is the indicator-registry unit of
#'   measure), "sdg" (adds the logical is_sdg flag), or the convenience
#'   group "rdm" (= definition, sector, domain, custodian, data_sources). Indicators without RDM
#'   enrichment get NA in these columns - missing metadata never errors.
#'   These enrichment COLUMNS remain opt-in; the RDM reference-metadata
#'   ATTRIBUTES are attached by default (see \code{rdm_metadata}).
#' @param rdm_metadata Logical; if TRUE (default), every successful fetch
#'   attaches \code{attr(df, "rdm_metadata")}: a named list keyed by indicator
#'   code carrying the RDM (UNICEF Reference Data Management) enrichment
#'   fields definition, sector, domain, custodian, data_sources, sdg_target,
#'   is_sdg, sp_indicator, is_countdown2030, and is_unicef_custodian, plus
#'   the long-form texts rationale, concepts, computation_method, and
#'   limitations (sourced lazily from the shipped details file; paragraphs
#'   are separated by real \code{"\n\n"} blank lines) for each queried
#'   indicator that has RDM enrichment. Indicators
#'   without an RDM record simply do not appear in the list, and absent fields
#'   are omitted per code - missing metadata never errors. When a single
#'   indicator was queried, the compact convenience attributes
#'   \code{attr(df, "indicator_definition")} and
#'   \code{attr(df, "indicator_custodian")} are also attached (consistent with
#'   the \code{attr(df, "query_status")} convention). Set to FALSE to disable
#'   all RDM attributes. The add_metadata enrichment columns are unaffected
#'   and stay opt-in.
#' @param nometadata Logical; if FALSE (default), print after the download what Stata
#'   prints: the indicator, dataflow, name, description and number of
#'   observations, then for each indicator with an RDM record its definition,
#'   sector, SDG target, custodian and sources, the first paragraph of why it
#'   matters, concepts, computation method and limitations, and where to find
#'   the full metadata (\code{unicefInfo()}, \code{unicefDescribe()} and the
#'   RDM record's URL). If TRUE, print only the indicator, dataflow and number
#'   of observations. Printed with \code{message()}, so
#'   \code{suppressMessages()} silences it. \code{rdm_metadata = FALSE} drops
#'   the RDM part only.
#' @param fullmetadata Logical; if TRUE, print every paragraph of the long-form RDM
#'   sections after the download, not only the first.
#' @param dropna Logical; if TRUE, remove rows with missing values.
#' @param simplify Logical; if TRUE, keep only essential columns.
#' @param mrv Integer; keep only the N most recent values of each series, as
#'   for \code{latest}, every row of those years (Most Recent Values). A row
#'   with no period is never taken. Not with \code{latest = TRUE} (#479).
#' @param raw Logical; if TRUE, return the data with the columns the API
#'   serves (\code{REF_AREA}, \code{INDICATOR}, \code{TIME_PERIOD},
#'   \code{OBS_VALUE}, \code{SEX}, ...), the names Python and Stata return,
#'   and no \code{country} column (before 3.0.0 R renamed the first four to
#'   \code{iso3}, \code{indicator}, \code{period}, \code{value} and added
#'   \code{country}), with no default applied: every value of a dimension you
#'   do not select is kept. \code{countries}, the years and the selections
#'   you pass (\code{sex}, \code{age}, \code{wealth}, ...) still apply, as
#'   in Python and Stata. Before 3.0.0 a selection with \code{raw = TRUE}
#'   also applied every default. A year or a range applies; a list of two or
#'   more years, \code{circa}, \code{latest} and \code{mrv} do not take
#'   \code{raw = TRUE} and stop with an error of class
#'   \code{unicef_invalid_request}, in all three languages (#277; R
#'   applied them before 3.1.0). Default is FALSE (clean, standardized output
#'   matching Python package).
#' @param keep_duplicates Logical; exact duplicate rows (all values identical)
#'   are dropped, with a warning saying how many, as in Python and Stata. If
#'   TRUE, they are kept. Not applied with \code{raw = TRUE}. Default FALSE.
#' @param ignore_duplicates No longer needed: duplicates are dropped by
#'   default (see \code{keep_duplicates}). Before 3.0.0 this argument was
#'   documented but had no effect, and duplicates were kept. Accepted and
#'   ignored.
#' @param quiet Logical; if TRUE, print nothing: no dataflow lines, no
#'   metadata display and no defaults note (all \code{message()}s of the
#'   call). Warnings about the request itself (a code not served, duplicates
#'   dropped, a country with no data) are still given. Python:
#'   \code{quiet=True}; Stata: prefix the command with \code{quietly}.
#'   Default FALSE.
#' @param diagnose Logical; if TRUE, fetch all data without year filter and classify
#'   empty results via attributes on the returned tibble. Enables \code{attr(df, "query_status")},
#'   \code{attr(df, "available_years")}, \code{attr(df, "nearest_year")}, and
#'   \code{attr(df, "message")}. Slower (downloads full dataset for year classification).
#'   If FALSE (default), passes year filter to API (faster, no diagnostics).
#'   MCP tools should set \code{diagnose = TRUE} for structured error reporting.
#'   See \code{docs/QUERY_STATUS_CODES.md} for the full specification of the
#'   \code{query_status} codes, including the non-contiguous \code{year} list case.
#' @param page_size Deprecated and ignored. The UNICEF SDMX CSV endpoint always
#'   returns the full dataset regardless of this value. Will emit a warning if supplied.
#' @return Tibble with indicator data, or xml_document if detail="structure".
#'   The 'period' column contains decimal years (see Time Period Handling section).
#'   \code{data_source_priority}, where the dataflow serves it (MNCH, NUTRITION,
#'   CAUSE_OF_DEATH), is \code{"1"} for the custodian's preferred source of a
#'   year and \code{"0"} for another survey in the same calendar year (#480);
#'   \code{latest}, \code{mrv} and \code{circa} take the \code{"1"} of a year over
#'   a \code{"0"} (\code{source_priority_used} says so).
#'   An indicator that no dataflow serves is an error of class
#'   \code{unicef_not_found} (Python: \code{SDMXNotFoundError}; Stata:
#'   r(677)); with several indicators, only when none has rows (the error
#'   names each one not served). An indicator that is served, but not for the requested
#'   countries or disaggregation values, gives 0 rows with
#'   \code{attr(x, "query_status")} \code{"country_not_found"} or
#'   \code{"filtered_to_empty"}, and a warning; \code{"country_unknown"}
#'   when none of the requested codes is in the shipped country list (an
#'   unknown code among known ones is named in a warning and still
#'   requested). Country codes match in any case.
#'   Attribute \code{retrieved_at} holds the UTC time the data came back
#'   (ISO 8601, e.g. \code{"2026-12-02T21:48:13Z"}).
#'   Attribute \code{warnings}, when there is one, is a data frame of the
#'   warnings with a code (columns \code{code}, \code{message}, \code{hint};
#'   Python: \code{attrs["warnings"]}; Stata: \code{r(warning_codes)} and
#'   \code{r(warning_k_*)}). So far \code{dimension_absent}: a selection on a
#'   dimension the indicator does not have, which is ignored with a warning;
#'   the hint names what the dataflow serves. And \code{filter_not_served}:
#'   requested codes that are not served, which are dropped with a warning
#'   (none kept: 0 rows, \code{filtered_to_empty}); the hint names the values
#'   served. And \code{circa_year_used}: \code{circa} returned another year
#'   than requested (\code{floor(period) != target}) for some countries, one
#'   row per indicator with a warning; the hint lists country, target and the
#'   periods returned, at most 20. And \code{no_total_served}: two rows share
#'   country, period, indicator and every other dimension and differ only in
#'   a dimension with no \code{_T} that no argument selects
#'   (\code{data_source}, ...), one row per indicator and dimension with a
#'   warning; the hint lists the values and country-years and says to filter
#'   after the download. Not with \code{raw}. And \code{source_priority_used}:
#'   \code{latest}, \code{mrv} or \code{circa} took the source with
#'   \code{data_source_priority} \code{"1"} over another in the same calendar year
#'   (\code{"0"}), said where that year is chosen and the \code{"0"} would
#'   otherwise have been returned, one row per indicator with a warning; the
#'   hint lists country, year, the sources set aside and the ones
#'   used, at most 20. And \code{indicator_not_served}: one of several
#'   indicators that no dataflow serves, while others have rows (they are
#'   returned); \code{subnational_required}: one of several skipped because
#'   its first dataflow is subnational (#467).
#'   Attribute \code{query_status} is set on every call: \code{"ok"} with
#'   rows; \code{"partial"} when some of several indicators have rows and
#'   others none, with attribute \code{failed_indicators} (a named list:
#'   each one's own \code{query_status}, \code{message}, ...); a year,
#'   country or selection status for 0 rows, else \code{"no_data"}. Until
#'   3.1.0 \code{"ok"} was set only with \code{diagnose}, and
#'   \code{"partial"} never (#467).
#'
#' @section Cross-Platform Consistency:
#' By default, unicefData returns a codes-only schema that matches the Python
#' and Stata implementations. Specifically:
#' - SDMX requests use codes (`labels=id`) or client-side filtering removes
#'   human-readable label-expansion columns.
#' - Output keeps standardized lowercase context columns (e.g., `iso3`,
#'   `indicator`, `period`, `value`) plus code columns for dimensions.
#' - Indicator-specific dimension code columns are preserved (often lowercase).
#' - Duplicate label columns are not included unless
#'   `include_label_columns = TRUE` is explicitly set.
#'
#' This ensures column/row counts align across R, Python, and Stata by default.
#'
#' @examples
#' \dontrun{
#' # Fetch under-5 mortality for year range
#' df <- unicefData(
#'   indicator = "CME_MRY0T4",
#'   countries = c("ALB", "USA", "BRA"),
#'   year = "2015:2023"
#' )
#'
#' # Single year
#' df <- unicefData(
#'   indicator = "CME_MRY0T4",
#'   countries = c("ALB", "USA"),
#'   year = 2020
#' )
#'
#' # Non-contiguous years
#' df <- unicefData(
#'   indicator = "CME_MRY0T4",
#'   year = "2015,2018,2020"
#' )
#'
#' # Circa mode - find closest available year
#' df <- unicefData(
#'   indicator = "CME_MRY0T4",
#'   year = 2015,
#'   circa = TRUE  # Returns closest to 2015 for each country
#' )
#'
#' # Get latest value per country (cross-sectional)
#' df <- unicefData(
#'   indicator = "CME_MRY0T4",
#'   latest = TRUE
#' )
#'
#' # Wide format with region metadata
#' df <- unicefData(
#'   indicator = "CME_MRY0T4",
#'   format = "wide",
#'   add_metadata = c("region", "income_group")
#' )
#'
#' # RDM reference metadata is attached as attributes by default
#' df <- unicefData(
#'   indicator = "CME_MRY0T4",
#'   countries = c("BRA", "USA")
#' )
#' attr(df, "rdm_metadata")           # named list keyed by indicator code:
#'                                    # definition ... is_unicef_custodian,
#'                                    # plus rationale, concepts,
#'                                    # computation_method, limitations
#' attr(df, "indicator_definition")   # compact single-indicator attrs
#' attr(df, "indicator_custodian")
#'
#' # RDM enrichment COLUMNS stay opt-in:
#' # definition, sector, domain, custodian, data_sources
#' df <- unicefData(
#'   indicator = "CME_MRY0T4",
#'   countries = c("BRA", "USA"),
#'   add_metadata = "rdm"
#' )
#'
#' # Opt out of the RDM attributes entirely
#' df <- unicefData(indicator = "CME_MRY0T4", rdm_metadata = FALSE)
#'
#' # Multiple indicators merged automatically
#' df <- unicefData(
#'   indicator = c("CME_MRY0T4", "NT_ANT_HAZ_NE2_MOD"),
#'   format = "wide_indicators",
#'   latest = TRUE
#' )
#' }
#' @export
unicefData <- function(
    # New unified parameter names
    indicator     = NULL,
    dataflow      = NULL,
    countries     = NULL,
    year          = NULL,
    sex           = "_T",
    totals        = FALSE,
    age           = NULL,
    wealth        = NULL,
    residence     = NULL,
    maternal_edu  = NULL,
    education_level = NULL,
    disability    = NULL,
    tidy          = TRUE,
    include_label_columns = FALSE,
    country_names = TRUE,
    max_retries   = 3,
    fallback_dataflows = TRUE,
    subnational   = FALSE,
    cache         = FALSE,
    detail        = c("data", "structure"),
    version       = NULL,
    labels        = "id",
    metadata      = "light",
    # NEW: Post-production options
    format        = c("long", "wide", "wide_indicators", "wide_dimensions", "wide_attributes", "wide_sex", "wide_age", "wide_wealth", "wide_residence", "wide_maternal_edu"),
    pivot         = NULL,
    latest        = FALSE,
    circa         = FALSE,
    add_metadata  = NULL,
    rdm_metadata  = TRUE,
    nometadata    = FALSE,
    fullmetadata  = FALSE,
    dropna        = FALSE,
    simplify      = FALSE,
    mrv           = NULL,
    raw           = FALSE,
    ignore_duplicates = FALSE,
    diagnose      = FALSE,
    page_size     = NULL,
    keep_duplicates = FALSE,
    quiet         = FALSE
) {
  if (isTRUE(quiet)) {
    # The same call, with every message() of it silenced; warnings still
    # reach the caller. match.call() keeps sex missing when it was not given,
    # which raw = TRUE relies on.
    call <- match.call()
    call$quiet <- FALSE
    return(suppressMessages(eval(call, parent.frame())))
  }
  # raw = TRUE applies only the selections the caller made; sex defaults to
  # "_T", so whether it was given is read here, before anything changes it.
  sex_given <- !missing(sex)
  if (!is.null(page_size)) {
    warning("page_size is deprecated and ignored: the UNICEF SDMX CSV endpoint always returns the full dataset. Remove this argument from your code.")
  }

  # Parse the year parameter
  year_spec <- parse_year(year)
  start_year <- year_spec$start_year
  end_year <- year_spec$end_year
  year_list <- year_spec$year_list
  if (isTRUE(circa) && is.null(start_year) && is.null(year_list)) {
    # As Python and Stata (r(198)): circa needs a year to be near. It was
    # ignored, and every year came back.
    .stop_invalid_request(paste0(
      "circa needs a year: year = 2015, circa = TRUE returns, for each ",
      "country, the observation nearest 2015."))
  }
  if (isTRUE(raw)) {
    # raw = TRUE returns the rows as served, so the steps that choose rows by
    # year do not apply. R applied them and Python and Stata skipped them, so
    # the same call returned different rows by language; all three refuse
    # them now (#277). A year or a range is a filter the API applies, and
    # stays.
    refused <- c(
      "a list of years" = !is.null(year_list) && length(unique(year_list)) > 1,
      "circa" = isTRUE(circa),
      "latest" = isTRUE(latest),
      "mrv" = !is.null(mrv)
    )
    if (any(refused)) {
      .stop_invalid_request(paste0(
        "raw = TRUE returns the rows as served, so it does not take ",
        paste(names(refused)[refused], collapse = ", "),
        ". Use a year or a range (year = \"2015:2020\") with raw = TRUE, ",
        "or drop raw = TRUE."))
    }
  }
  if (isTRUE(latest) && !is.null(mrv) && mrv > 0) {
    # latest is mrv = 1 on the rows with a value, so the two together have no
    # clear meaning; Python and R applied mrv then latest, Stata latest then
    # mrv. Refused in all three (#479).
    .stop_invalid_request(paste0(
      "latest = TRUE and mrv cannot be combined: latest is mrv = 1 on the ",
      "rows with a value (with dropna = TRUE). Use one of them."))
  }
  # Every year is asked for with circa, as in Python and Stata: it needs the
  # years around the target to find the nearest. Asked for 2016 alone, the
  # API answered 404 and the result was year_not_found, naming the nearest
  # year without returning it.
  fetch_start <- if (isTRUE(circa) || isTRUE(diagnose)) NULL else start_year
  fetch_end   <- if (isTRUE(circa) || isTRUE(diagnose)) NULL else end_year

  # format and pivot (spec unicefData args): an unknown format, or
  # wide_dimensions with no pivot or an attribute in it, is refused before any
  # request (unicef_invalid_request); whether each pivot dimension is in the
  # result is checked on the rows (apply_format). The former names are silent
  # aliases of wide_dimensions: wide_attributes, and wide_sex, wide_age,
  # wide_wealth, wide_residence, wide_maternal_edu with that pivot.
  format_given <- if (missing(format)) "long" else format
  format_checked <- .check_format(format_given, pivot)
  format <- format_checked$format
  pivot <- format_checked$pivot
  detail <- match.arg(detail)

  # Validate indicator input
  if (!is.null(indicator)) {
    indicator <- trimws(as.character(indicator))
    indicator <- indicator[nzchar(indicator)]
    if (length(indicator) == 0) {
      .stop_invalid_request(paste0("No valid indicator codes provided (all empty or whitespace). ",
                                   "Use search_indicators() to find valid codes."))
    }
  }

  # A dataflow the warehouse does not have is an error (Python and Stata too).
  .check_dataflow_exists(dataflow)

  # Validate metadata parameter
  if (!metadata %in% c("light", "full")) {
    stop(sprintf("metadata must be 'light' or 'full', got '%s'", metadata))
  }

  # Backward compatibility: include_label_columns overrides metadata if explicitly set
  # include_label_columns = TRUE -> metadata = "full"
  # include_label_columns = FALSE -> metadata = "light" (default)
  if (!missing(include_label_columns)) {
    warning("include_label_columns is deprecated. Use metadata='light' or metadata='full' instead.")
    metadata <- if (isTRUE(include_label_columns)) "full" else "light"
  }

  # The former per-dimension wide formats ask for every value of the
  # dimension they pivot, as before (wide_dimensions keeps the selections)
  if (identical(format_given, "wide_sex")) sex <- "ALL"
  if (identical(format_given, "wide_age")) age <- "ALL"
  if (identical(format_given, "wide_wealth")) wealth <- "ALL"
  if (identical(format_given, "wide_residence")) residence <- "ALL"
  if (identical(format_given, "wide_maternal_edu")) maternal_edu <- "ALL"

  # Handle structure request
  if (detail == "structure") {
    if (is.null(dataflow)) stop("Dataflow must be specified for structure request.")
    base <- "https://sdmx.data.unicef.org/ws/public/sdmxapi/rest"
    url <- sprintf("%s/structure/dataflow/UNICEF.%s?references=all&detail=full", base, dataflow[1])
    return(xml2::read_xml(.fetch_sdmx(url, retry = max_retries)))
  }

  # 1. Fetch Raw Data
  # Use memoise if cache=TRUE
  fetcher <- if (cache) memoise::memoise(unicefData_raw) else unicefData_raw

  # Handle multiple dataflows if provided, otherwise auto-detect inside unicefData_raw
  # But unicefData_raw takes single dataflow usually, or auto-detects from indicator.
  # If multiple dataflows provided, we need to loop.

  if (!is.null(dataflow) && length(dataflow) > 1) {
    # One run per dataflow. With several indicators, "served by no dataflow"
    # is judged after every run: each run holds back its
    # indicator_not_served warnings, or each would name the indicators the
    # other dataflows serve (#467). A run in which no indicator is served
    # ends in unicef_not_found, kept here; when every run does, it stands.
    runs <- lapply(dataflow, function(df_id) {
      tryCatch(
        withCallingHandlers(
          fetcher(
            indicator = indicator,
            dataflow = df_id,
            countries = countries,
            start_year = if (isTRUE(circa)) NULL else start_year,
            end_year = if (isTRUE(circa)) NULL else end_year,
            max_retries = max_retries,
            version = version,
            verbose = FALSE,
            fallback_dataflows = fallback_dataflows,
            subnational = subnational
          ),
          unicef_indicator_not_served = function(w) invokeRestart("muffleWarning")
        ),
        unicef_not_found = function(e) if (length(indicator) > 1) e else stop(e)
      )
    })
    result <- .combine_dataflow_runs(runs, indicator)
  } else {
    message("")
    # diagnose=TRUE or circa: fetch WITHOUT year filter (fetch_start and
    # fetch_end, set above); otherwise pass the years to the API (faster)
result <- fetcher(
      indicator = indicator,
      dataflow = if (!is.null(dataflow)) dataflow[1] else NULL,
      countries = countries,
      start_year = fetch_start,
      end_year = fetch_end,
      max_retries = max_retries,
      version = version,
      verbose = TRUE,
      totals = totals,
      labels = labels,
      fallback_dataflows = fallback_dataflows,
      subnational = subnational
    )
  }
  # When the data came back, in UTC: attached as attr(x, "retrieved_at") so a
  # caller can cite it (Python: attrs['retrieved_at']; Stata stamps
  # char _dta[unicefdata_timestamp], in the local clock).
  retrieved_at <- format(Sys.time(), tz = "UTC", "%Y-%m-%dT%H:%M:%SZ")
  # The status of the download (ok, or partial with failed_indicators when
  # some of several indicators have no rows) and the warnings of the
  # indicators with no rows (indicator_not_served, subnational_required),
  # set again on the result returned, on every call (#467): the selections
  # and reshapes below drop attributes. The memoised fetcher lives for this
  # call only, so its warnings are never replayed from a cache.
  fetch_status <- if (!is.null(result) && nrow(result) > 0) attr(result, "query_status") else NULL
  fetch_message <- attr(result, "message")
  fetch_failed <- attr(result, "failed_indicators")
  fetch_warnings <- attr(result, "warnings")
  if (!is.null(result)) attr(result, "warnings") <- NULL
  # Rows: "ok", or "partial" with failed_indicators. No rows: the status
  # found on the way (a year, country or selection status), else "no_data"
  # (spec query_status_rule). As in Python and Stata.
  set_status <- function(frame) {
    if (is.null(frame)) return(frame)
    attr(frame, "failed_indicators") <- NULL
    if (nrow(frame) > 0) {
      if (identical(fetch_status, "partial")) {
        attr(frame, "query_status") <- "partial"
        attr(frame, "message") <- fetch_message
        attr(frame, "failed_indicators") <- fetch_failed
      } else {
        attr(frame, "query_status") <- "ok"
        attr(frame, "message") <- NULL
      }
      return(frame)
    }
    if (is.null(attr(frame, "query_status")) ||
        attr(frame, "query_status") %in% c("ok", "partial")) {
      attr(frame, "query_status") <- "no_data"
      attr(frame, "message") <- .no_data_message(paste(indicator, collapse = ", "))
    }
    if (!is.null(fetch_failed) && length(indicator) > 1) attr(frame, "failed_indicators") <- fetch_failed
    frame
  }

  # Codes not in the shipped country list (CL_COUNTRY). They were requested
  # anyway - the warehouse adds codes between syncs - and a warning names
  # them when the call returns. When none of the requested codes is known
  # and nothing came back, the status is "country_unknown" rather than
  # "country_not_found" and that warning is the only one. As in Python and
  # Stata.
  unknown_codes <- .unknown_area_codes(countries)
  all_unknown <- length(unknown_codes) > 0 &&
    length(unknown_codes) == length(unique(toupper(trimws(as.character(countries)))))
  warn_unknown <- length(unknown_codes) > 0
  if (warn_unknown) {
    on.exit(if (warn_unknown) warning(sprintf(
      "Not in the country list shipped with unicefData (CL_COUNTRY): %s. Requested anyway; check the code (ISO3, or an aggregate code: list_aggregates()).",
      paste(unknown_codes, collapse = ", ")), call. = FALSE), add = TRUE)
  }
  fetched_flows <- attr(result, "dataflow")
  if (is.null(fetched_flows)) fetched_flows <- dataflow
  flow_by_ind <- attr(result, "dataflow_by_indicator")
  # Their dimensions, for the series key of circa, latest and mrv (#274)
  series_dims <- if (isTRUE(circa) || isTRUE(latest) || (!is.null(mrv) && mrv > 0)) {
    .dataflow_dimensions(fetched_flows)
  } else character(0)
  # The summary Stata prints after a download (.download_summary_lines);
  # message(), so suppressMessages() silences it; never breaks a fetch.
  print_summary <- function(frame) {
    if (is.null(frame) || nrow(frame) == 0) return(invisible())
    tryCatch(
      message(paste(.download_summary_lines(frame, indicator, fetched_flows,
                                            nometadata = nometadata,
                                            rdm_display = rdm_metadata,
                                            fullmetadata = fullmetadata),
                    collapse = "\n")),
      error = function(e) invisible()
    )
  }

  # --- Query status classification (diagnose=TRUE) ---
  if (isTRUE(diagnose)) {
    if (is.null(result) || nrow(result) == 0) {
      empty <- dplyr::tibble()
      attr(empty, "query_indicator") <- indicator[1]
      attr(empty, "query_countries") <- countries
      if (!is.null(start_year) || !is.null(end_year))
        attr(empty, "query_year") <- start_year %||% end_year

      # An indicator no dataflow serves is an error (unicef_not_found)
      # from the main fetch already; the probe only needs to say whether any
      # country has data.
      probe <- tryCatch(fetcher(
        indicator = indicator,
        dataflow = if (!is.null(dataflow)) dataflow[1] else NULL,
        countries = NULL,
        start_year = NULL,
        end_year = NULL,
        max_retries = max_retries,
        version = version,
        # page_size is NOT forwarded: it is a deprecated no-op on unicefData()
        # and unicefData_raw() has no such formal, so passing it here raised
        # "unused argument (page_size = ...)" on the diagnose + empty-result path.
        verbose = FALSE,
        totals = totals,
        labels = labels,
        fallback_dataflows = fallback_dataflows,
        subnational = subnational
      ), unicef_not_found = function(e) NULL)

      ref_col <- if ("REF_AREA" %in% names(probe)) {
        "REF_AREA"
      } else if ("iso3" %in% names(probe)) {
        "iso3"
      } else {
        NULL
      }

      if (!is.null(probe) && nrow(probe) > 0 && !is.null(ref_col)) {
        all_countries <- sort(unique(as.character(probe[[ref_col]])))
        sample_countries <- head(all_countries, 20)
        attr(empty, "query_status") <- "country_not_found"
        attr(empty, "available_countries") <- sample_countries
        # The words used without diagnose, and in Python and Stata; the
        # countries with data are in attr "available_countries".
        attr(empty, "message") <- .empty_country_message("country_not_found", indicator[1], countries)
        if (all_unknown) {
          attr(empty, "query_status") <- "country_unknown"
          attr(empty, "message") <- .empty_country_message("country_unknown", indicator, unknown_codes)
          warn_unknown <- FALSE
        }
        # With a warning, as without diagnose and as in Python.
        warning(attr(empty, "message"), call. = FALSE)
      } else {
        attr(empty, "query_status") <- "indicator_not_found"
        attr(empty, "message") <- sprintf(
          "Indicator '%s' returned no data.", indicator[1]
        )
      }
      attr(empty, "retrieved_at") <- retrieved_at
      # The core columns (long) or the id columns (wide; GET-F05)
      if (!raw) empty <- .empty_result(empty, format, simplify, indicator)
      return(set_status(empty))
    }

    # Data found — apply year filter client-side.
    # For a non-contiguous year list the [min, max] envelope is NOT the query:
    # the strict `period %in% year_list` filter below is the real one. Narrowing
    # here first would discard the very years the year-list diagnostics need to
    # report as available, so skip the envelope filter in that case (mirrors the
    # Python side, which passes start/end as None when diagnose + year_list).
    range_start <- if (!is.null(year_list)) NULL else start_year
    range_end   <- if (!is.null(year_list)) NULL else end_year
    if (!is.null(range_start) || !is.null(range_end)) {
      period_col <- if ("period" %in% names(result)) "period"
                    else if ("TIME_PERIOD" %in% names(result)) "TIME_PERIOD"
                    else NULL
      if (!is.null(period_col)) {
        result_pre <- result
        year_vals <- as.integer(substr(as.character(result[[period_col]]), 1, 4))
        keep <- rep(TRUE, nrow(result))
        if (!is.null(range_start)) keep <- keep & year_vals >= as.integer(range_start)
        if (!is.null(range_end))   keep <- keep & year_vals <= as.integer(range_end)
        result <- result[keep, , drop = FALSE]

        if (nrow(result) == 0) {
          status <- .classify_year_miss(
            avail_years = sort(unique(as.integer(substr(
              as.character(result_pre[[period_col]]), 1, 4
            )))),
            countries = countries,
            start_year = start_year,
            end_year = end_year,
            indicator = indicator[1]
          )
          empty <- dplyr::tibble()
          attr(empty, "query_status") <- status$query_status
          attr(empty, "query_indicator") <- indicator[1]
          attr(empty, "query_countries") <- countries
          attr(empty, "query_year") <- status$query_year
          attr(empty, "available_years") <- status$available_years
          attr(empty, "nearest_year") <- status$nearest_year
          attr(empty, "message") <- status$message
          # A warning, as in Python (Stata: a note).
          warning(attr(empty, "message"), call. = FALSE)
          attr(empty, "retrieved_at") <- retrieved_at
          if (!raw) empty <- .empty_result(empty, format, simplify, indicator)
          return(set_status(empty))
        }
      }
    }

    # Data returned successfully: ok, or partial when some of several
    # indicators have none (set on the result returned, set_status; it
    # said ok with an indicator missing, #467)
    attr(result, "query_status") <- fetch_status %||% "ok"
  }

  if (is.null(result) || nrow(result) == 0) {
    if (!is.null(result)) {
      attr(result, "retrieved_at") <- retrieved_at
      if (identical(attr(result, "query_status"), "country_not_found")) {
        status <- if (all_unknown) "country_unknown" else "country_not_found"
        msg <- .empty_country_message(status, indicator,
                                      if (all_unknown) unknown_codes else countries)
        attr(result, "query_status") <- status
        attr(result, "message") <- msg
        if (all_unknown) warn_unknown <- FALSE
        # Several indicators: each was warned about already, one by one.
        if (all_unknown || !isTRUE(attr(result, "warned"))) warning(msg, call. = FALSE)
      }
      # The core columns, not none or the API's raw names (#237); a wide
      # format's id columns (GET-F05).
      if (!raw) result <- .empty_result(result, format, simplify, indicator)
      result <- set_status(result)
      # The warnings of the indicators skipped among several (#467)
      if (!is.null(fetch_warnings) && nrow(fetch_warnings) > 0) attr(result, "warnings") <- fetch_warnings
    }
    return(result)
  }

  # 2. Filter Data (Sex, Age, Wealth, etc.)
  # Only apply if not raw, or if user explicitly asked for filters?
  # Original behavior: always filtered to totals unless specified.
  # We should apply filter_unicef_data unless raw=TRUE AND user didn't specify filters?
  # Actually, raw usually means "give me everything as is".
  # But if user specified sex="F", they expect filtering even in raw mode?
  # Let's apply filtering if not raw OR if specific filters are provided.

  # Check if filters are default. identical(), not ==: sex may be a vector
  # (c("F", "M")) or NULL, and `||` below errors on anything but one TRUE or
  # FALSE. The other selections count too - raw = TRUE with wealth = "Q1"
  # used to skip filtering altogether and return every quintile.
  # raw = TRUE: only the selections the caller made, no default (sex = "_T"
  # counts only if it was given); the same rule in Python and Stata. Before
  # 3.0.0 any selection with raw = TRUE also applied every default.
  inds_served <- if ("INDICATOR" %in% names(result)) unique(stats::na.omit(result$INDICATOR)) else character(0)
  # The indicator the rows are from: the one requested, or the one with rows
  # when several were requested and one served (for the warnings' text).
  ind_code <- if (!is.null(indicator) && length(indicator) == 1) {
    indicator
  } else if (length(inds_served) == 1) as.character(inds_served) else NULL
  df_code <- if (length(fetched_flows) == 1) fetched_flows else NULL
  rows_fetched <- nrow(result)
  select_rows <- function(df, ind_code, df_code) {
    filter_unicef_data(
      df, indicator_code = ind_code, dataflow = df_code,
      sex = if (raw && !sex_given) NULL else sex, age = age, wealth = wealth,
      residence = residence, maternal_edu = maternal_edu,
      education_level = education_level, disability = disability,
      defaults = !raw
    )
  }
  # Several indicators: the selections and defaults are made for each
  # indicator on its own rows, then the rows are bound, as in Python and
  # Stata (#336). Over the bound rows, a default served by one indicator
  # dropped another's: NT_ANT_HAZ_NE2 (age _T) with PT_CHLD_Y0T4_REG (age
  # Y0T4 only) kept no PT_CHLD_Y0T4_REG row, and said nothing.
  if (length(inds_served) > 1) {
    pieces <- lapply(inds_served, function(ind) {
      one <- result[!is.na(result$INDICATOR) & result$INDICATOR == ind, , drop = FALSE]
      flow <- if (!is.null(flow_by_ind) && ind %in% names(flow_by_ind)) flow_by_ind[[ind]] else NULL
      select_rows(one, ind, flow)
    })
    # Each indicator's warnings, read before bind_rows drops them (#463)
    found_warnings <- do.call(rbind, lapply(pieces, function(p) attr(p, "warnings")))
    result <- dplyr::bind_rows(pieces)
  } else {
    result <- select_rows(result, ind_code, df_code)
    found_warnings <- attr(result, "warnings")
  }
  # The indicators with no rows first (indicator_not_served,
  # subnational_required), as in Python and Stata (#467)
  if (!is.null(fetch_warnings) && nrow(fetch_warnings) > 0) {
    found_warnings <- rbind(fetch_warnings, found_warnings)
  }
  # A selection the caller made matched nothing: said on the result (as in
  # Python and Stata), which the steps below would not keep.
  empty_status <- if (rows_fetched > 0 && nrow(result) == 0) "filtered_to_empty" else NULL

  # Add spacing after logs for single dataflow (verbose mode)
  if (is.null(dataflow) || length(dataflow) <= 1) {
    message("")
  }

  # 3. Clean/Tidy Data
  if (tidy && !raw) {
    result <- clean_unicef_data(result)

    # Validate Schema
    if (!is.null(dataflow)) {
      # We might have multiple dataflows, just validate against the first one
      if (exists("validate_unicef_schema", mode = "function")) {
         result <- validate_unicef_schema(result, dataflow[1])
      }
    }
  } else if (raw) {
    # raw: the core columns get their working names for the steps below
    # (year lists, mrv, latest, format), and the served names back before
    # the data is returned (.raw_served_names). No country column is added:
    # raw returns what the API serves, as in Python and Stata. The country
    # column is REF_AREA, or REF_AREA_ORIG in MG_FLOW (#226).
     raw_country <- .country_column(names(result)) %||% "REF_AREA"
     result <- result %>%
        dplyr::rename(
          iso3      = dplyr::all_of(raw_country),
          indicator = INDICATOR,
          period    = TIME_PERIOD,
          value     = OBS_VALUE
        ) %>%
        dplyr::mutate(
          period = as.numeric(period), # Simple conversion
          value = as.numeric(value)
        )
  }

  # Apply column filtering based on metadata parameter
  if (!raw && tidy && !is.null(result) && nrow(result) > 0 && metadata == "light") {
    # Strategy: Keep ONLY essential standardized columns to match Python/Stata
    # This ensures cross-platform consistency in column count and names
    # Keep:
    # 1. Essential lowercase standardized columns (renamed by clean_unicef_data)
    # 2. ALL lowercase dimension columns (indicator-specific like vaccine, ecd_domain, sub_sector)
    # Remove:
    # - Columns with spaces in names (e.g., "Cause group", "Unit multiplier")
    # - Title Case words not in essential list (redundant label expansions)
    # - Uppercase metadata attributes (UNIT_MULTIPLIER, OBS_CONF, etc.) - for cross-platform consistency

    nm <- names(result)

    # Patterns for columns to REMOVE:
    has_space <- grepl(" ", nm, fixed = TRUE)  # Has space -> always a label, remove it

    # Essential standardized columns (lowercased by clean_unicef_data) - KEEP
    # Matches Python CRITICAL_COLUMNS for cross-platform consistency
    # NOTE: Does NOT include label columns (sex_name, wealth_quintile_name, etc.) - these are controlled by labels parameter
    essential_lowercase <- c(
      "iso3", "country", "indicator", "period", "value", "indicator_name",
      "geo_type", "unit", "unit_name", "sex", "age",
      "wealth_quintile", "residence", "maternal_edu_lvl",
      "lower_bound", "upper_bound", "obs_status", "obs_status_name",
      "data_source", "data_source_priority", "ref_period", "country_notes",
      "time_detail", "current_age"
    )

    # Exclusion list: label columns and metadata annotation columns (not critical)
    # These are lowercase but should still be excluded from metadata="light" mode
    exclude_cols <- c(
      "sex_name", "age_name", "wealth_quintile_name", "residence_name", "maternal_edu_lvl_name",
      "unit_multiplier", "series_footnote", "rank", "coverage_time", "source_link",
      "obs_conf", "obs_footnote", "time_period_method",
      "custodian", "wgtd_sampl_size", "cause_group", "ethnic_group_name",
      "disability_status_name", "education_level_name", "admin_level_name",
      # ref_area_parent is kept: in a subnational dataflow it is the
      # region's country, which countries filters (#226), as in Python.
      "sowc_flag_a", "sowc_flag_b", "sowc_flag_c"
    )

    # Patterns to KEEP:
    is_essential <- nm %in% essential_lowercase
    is_lowercase_dimension <- grepl("^[a-z][a-z0-9_]*$", nm)  # Lowercase = indicator-specific dimension code
    is_excluded <- nm %in% exclude_cols  # Explicitly excluded label/metadata columns

    # Column is a LABEL (remove) if: has space OR (is Title Case and not essential)
    # Title Case = starts with capital, has lowercase (like "Age", "Country", "Indicator")
    is_title_case <- grepl("^[A-Z][a-z]+$", nm)
    # Also remove all uppercase metadata attributes (UNIT_MULTIPLIER, OBS_CONF, etc.)
    is_uppercase_metadata <- grepl("^[A-Z][A-Z0-9_]*$", nm)
    is_label <- has_space | (is_title_case & !is_essential) | is_uppercase_metadata | is_excluded

    # Keep everything that's NOT a label (keep essentials and lowercase dimensions only)
    result <- result[, !is_label, drop = FALSE]

    # Reorder columns to match Python/Stata standard order for cross-platform consistency
    # Standard order: iso3, country, period, geo_type, indicator, indicator_name, value, ...
    # Matches Python CRITICAL_COLUMNS exactly (no label columns like sex_name, wealth_quintile_name)
    standard_order <- c(
      "iso3", "country", "period", "geo_type", "indicator", "indicator_name",
      "value", "unit", "unit_name", "sex", "age",
      "wealth_quintile", "residence", "maternal_edu_lvl",
      "lower_bound", "upper_bound", "obs_status", "obs_status_name",
      "data_source", "data_source_priority", "ref_period", "country_notes",
      "time_detail", "current_age"
    )

    # Get actual columns present in result
    present_standard <- standard_order[standard_order %in% names(result)]
    # Get any remaining columns not in standard order (indicator-specific dimensions)
    remaining <- setdiff(names(result), standard_order)
    # Reorder: standard columns first, then remaining
    result <- result[, c(present_standard, remaining), drop = FALSE]
  }

  # 4. Post-processing (Metadata, MRV, Latest, Format)

  result_pre_year_list <- if (isTRUE(diagnose) && !is.null(year_list) && !isTRUE(circa) &&
                              "period" %in% names(result)) {
    result
  } else {
    NULL
  }

  # circa, latest and mrv: in a calendar year, the source the data marks as
  # preferred (data_source_priority 1) over another (0); said below as
  # source_priority_used where that year is chosen and the plain choice would
  # have returned a row set aside (#480). raw does not take these options.
  priority_aside <- NULL
  if (isTRUE(circa) || isTRUE(latest) || (!is.null(mrv) && mrv > 0)) {
    pp <- .prefer_priority_source(result, series_dims)
    result <- pp$kept
    priority_aside <- pp$aside
    if (nrow(priority_aside) > 0) {
      sp_targets <- if (isTRUE(circa) && !is.null(year_list)) {
        year_list
      } else if (isTRUE(circa) && !is.null(year)) {
        if (start_year == end_year) c(start_year) else c(start_year, end_year)
      } else {
        NULL
      }
      priority_aside <- .priority_aside_chosen(result, priority_aside, series_dims,
                                               year_list = year_list,
                                               circa_targets = sp_targets, mrv = mrv,
                                               latest = isTRUE(latest), dropna = isTRUE(dropna))
    }
  }

  # Filter to specific years if year_list provided (non-contiguous years)
  if (!is.null(year_list) && "period" %in% names(result)) {
    if (circa) {
      # Apply circa: find closest available year for each target
      result <- apply_circa(result, year_list, series_dims)
      circa_w <- attr(result, "circa_warnings")
      if (!is.null(circa_w)) {
        found_warnings <- rbind(found_warnings, circa_w)
        attr(result, "circa_warnings") <- NULL
      }
    } else {
      # Strict filter to only requested years
      result <- result %>% dplyr::filter(period %in% year_list)
      if (isTRUE(diagnose) && nrow(result) == 0 && !is.null(result_pre_year_list) &&
          nrow(result_pre_year_list) > 0) {
        status <- .classify_year_miss(
          avail_years = sort(unique(as.integer(result_pre_year_list$period))),
          countries = countries,
          year_list = year_list,
          indicator = indicator[1]
        )
        attr(result, "query_status") <- status$query_status
        attr(result, "query_indicator") <- indicator[1]
        attr(result, "query_countries") <- countries
        attr(result, "query_year") <- status$query_year
        attr(result, "available_years") <- status$available_years
        attr(result, "nearest_year") <- status$nearest_year
        attr(result, "message") <- status$message
      }
    }
  } else if (circa && !is.null(year) && "period" %in% names(result)) {
    # Circa mode with single year or range
    target_years <- if (start_year == end_year) c(start_year) else c(start_year, end_year)
    result <- apply_circa(result, target_years, series_dims)
    circa_w <- attr(result, "circa_warnings")
    if (!is.null(circa_w)) {
      found_warnings <- rbind(found_warnings, circa_w)
      attr(result, "circa_warnings") <- NULL
    }
  }

  # Exact duplicates (every column identical): dropped, with a warning saying
  # how many - the same in Python and Stata; keep_duplicates = TRUE keeps
  # them. Before 3.0.0 R kept them (ignore_duplicates had no effect).
  if (!raw && !isTRUE(keep_duplicates) && !is.null(result) && nrow(result) > 0) {
    dup <- duplicated(result)
    if (any(dup)) {
      result <- result[!dup, , drop = FALSE]
      warning(sprintf("Dropped %d exact duplicate rows (all values identical); keep_duplicates = TRUE keeps them.",
                      sum(dup)), call. = FALSE)
    }
  }

  # Add metadata columns
  if (!is.null(add_metadata)) {
    # Expand the "rdm" convenience group (definition, sector, domain,
    # custodian, data_sources) before dispatching to the helpers
    add_metadata <- .expand_rdm_metadata(add_metadata)
    if ("iso3" %in% names(result)) {
      result <- add_country_metadata(result, add_metadata)
      result <- add_indicator_metadata(result, add_metadata)
    }
    # RDM enrichment columns (joined by indicator code; NA when unmatched)
    result <- add_rdm_metadata(result, add_metadata)
  }

  # Capture the indicator codes for the RDM attributes now: wide pivots below
  # (e.g. format = "wide_indicators") can drop the indicator column
  rdm_codes <- if (!is.null(indicator)) {
    unique(indicator)
  } else if ("indicator" %in% names(result)) {
    unique(as.character(result$indicator))
  } else {
    NULL
  }

  # Drop NA values
  if (dropna && "value" %in% names(result)) {
    result <- result %>% dplyr::filter(!is.na(value))
  }

  # Most Recent Values (MRV)
  if (!is.null(mrv) && mrv > 0 && "iso3" %in% names(result)) {
    result <- apply_mrv(result, mrv, series_dims)
  }

  # Latest value per country
  if (latest && "iso3" %in% names(result)) {
    result <- apply_latest(result, series_dims)
  }

  # The set-aside rows of the years chosen (#480), on the rows returned
  if (!is.null(priority_aside) && nrow(priority_aside) > 0) {
    spu <- .source_priority_used(priority_aside, result, series_dims)
    if (!is.null(spu)) found_warnings <- rbind(found_warnings, spu)
  }

  # A dimension with no total that splits a country-year (#470): on the rows
  # returned, before a wide layout. Not with raw: no defaults, the rows as
  # served.
  served_dims <- if (length(series_dims) > 0) series_dims else .dataflow_dimensions(fetched_flows)
  if (!raw) {
    nts <- .no_total_served(result, served_dims, wide = format %in% .WIDE_FORMATS)
    if (!is.null(nts)) found_warnings <- rbind(found_warnings, nts)
  }

  # Format transformation (plan step W2). The served dataflows' dimensions
  # say which columns are dimensions, and their order.
  if (format != "long" && "iso3" %in% names(result)) {
    result <- apply_format(result, format, pivot, dims = served_dims, indicators = indicator)
  }

  # Simplify columns
  if (simplify) {
    result <- simplify_columns(result, format)
  }

  # raw: the served names, as Python and Stata return them (3.0.0; before,
  # R returned iso3, indicator, period, value and added country).
  if (raw) {
    result <- .raw_served_names(result, country = raw_country)
  }

  # RDM reference-metadata attributes: attached by default on every successful
  # fetch (attr(df, "rdm_metadata") named list + compact single-indicator
  # attrs); rdm_metadata = FALSE disables all RDM attributes. Attached last so
  # the wide pivots above cannot strip them.
  result <- .attach_rdm_attrs(
    result, indicator,
    codes = rdm_codes, rdm_metadata = rdm_metadata
  )
  attr(result, "retrieved_at") <- retrieved_at
  # The warning codes (data frame code, message, hint; dimension_absent,
  # #463; filter_not_served, #468; circa_year_used, #469;
  # source_priority_used, #480; no_total_served, #470). Only when there is one: an empty frame would say that none
  # applies.
  if (!is.null(found_warnings) && nrow(found_warnings) > 0) {
    rownames(found_warnings) <- NULL
    attr(result, "warnings") <- found_warnings
  } else {
    attr(result, "warnings") <- NULL
  }
  if (!is.null(empty_status) && nrow(result) == 0) {
    attr(result, "query_status") <- empty_status
    attr(result, "message") <- sprintf(
      "%s: the data exists, but none of it matches the requested disaggregation values (the warning above lists the values served).",
      paste(indicator, collapse = ", "))
  }
  if (!raw && nrow(result) == 0) result <- .empty_result(result, format, simplify, indicator)
  # query_status on every call (#467)
  result <- set_status(result)
  print_summary(result)

  return(result)
}

# =============================================================================
# #### 5. Post-Processing Helpers ####
# =============================================================================

#' Add country-level metadata columns
#'
#' Data-driven from the shipped country-aggregates store (see
#' `aggregates.R`): `region` is the UNICEF reporting region at its top level
#' (EAP, ECA, LAC, MENA, NA, SA, SSA), `programme_region` the regional-office
#' classification, `income_group` the current World Bank income level,
#' `continent` the six-continent label recomposed from UNSD M49 regions, plus
#' `wb_region`, `who_region` and the logical `sids` / `ldc` / `lldc` flags.
#' `region`, `income_group` and `continent` fall back to the embedded tables
#' for codes the store lacks. Aggregate rows (non-ISO3 codes) stay `NA`.
#' @keywords internal
add_country_metadata <- function(df, metadata_list) {
  maps <- .country_metadata_maps(metadata_list)
  if (length(maps) == 0 || !"iso3" %in% names(df)) return(df)
  iso3 <- as.character(df$iso3)
  is_country <- !is.na(iso3) & nchar(iso3) == 3
  for (col in .COUNTRY_META_COLS) {
    if (is.null(maps[[col]])) next
    mapping <- maps[[col]]
    if (col %in% c("sids", "ldc", "lldc")) {
      values <- iso3 %in% names(mapping)
      values[!is_country] <- NA
      df[[col]] <- values
    } else {
      values <- unname(mapping[iso3])
      values[!is_country] <- NA_character_
      df[[col]] <- as.character(values)
    }
  }
  df
}


#' Add indicator-level metadata columns
#' @keywords internal
add_indicator_metadata <- function(df, metadata_list) {
  if (!"indicator" %in% names(df)) return(df)

  if ("indicator_name" %in% metadata_list || "indicator_category" %in% metadata_list) {
    unique_inds <- unique(df$indicator)

    for (ind in unique_inds) {
      info <- tryCatch(get_indicator_info(ind), error = function(e) NULL)
      if (!is.null(info)) {
        if ("indicator_name" %in% metadata_list) {
          df <- df %>% dplyr::mutate(
            indicator_name = dplyr::if_else(indicator == ind, info$name, indicator_name)
          )
        }
        if ("indicator_category" %in% metadata_list) {
          df <- df %>% dplyr::mutate(
            indicator_category = dplyr::if_else(indicator == ind, info$category, indicator_category)
          )
        }
      }
    }
  }

  df
}


#' Apply Most Recent Values filter
#'
#' Keeps the n most recent observations of each series: a country, an
#' indicator and its dimension values (.series_key), as for circa and latest,
#' in Python and Stata too (#274). It was the country and indicator, so
#' mrv = 2 with sex = "ALL" gave two rows across the sexes.
#' @keywords internal
apply_mrv <- function(df, n, extra = character(0)) {
  # Every row of the n most recent periods of each series: two sources in
  # one year are both returned, and no_total_served says so (#473); it kept
  # the first n rows.
  key <- .series_key(df, extra)
  df %>%
    dplyr::arrange(dplyr::across(dplyr::all_of(key)), dplyr::desc(period)) %>%
    dplyr::group_by(dplyr::across(dplyr::all_of(key))) %>%
    dplyr::filter(dplyr::dense_rank(dplyr::desc(period)) <= n) %>%
    dplyr::ungroup()
}


#' Apply latest value filter
#'
#' Keeps the latest non-missing observation of each series, as for mrv
#' (#274): every row of the series' latest period, so two sources in that
#' period are both returned, and no_total_served says so (#473). It kept
#' every row of the country and indicator's latest year, so with sex =
#' "ALL" a sex whose data stopped a year earlier was lost. A row with no
#' period is never taken (#479).
#' @keywords internal
apply_latest <- function(df, extra = character(0)) {
  if ("value" %in% names(df)) {
    df <- df %>% dplyr::filter(!is.na(value))
  }
  # A row with no period is never a candidate, as for mrv and circa and in
  # Python and Stata (#479): slice_max sorts NA last, so a series whose every
  # period was missing ("2015-Q1") returned its rows.
  if ("period" %in% names(df)) {
    df <- df %>% dplyr::filter(!is.na(period))
  }
  # Every row of the latest period: two sources in that year are both
  # returned, and no_total_served says so (#473); it kept one.
  key <- .series_key(df, extra)
  df %>%
    dplyr::group_by(dplyr::across(dplyr::all_of(key))) %>%
    dplyr::slice_max(period, n = 1, with_ties = TRUE) %>%
    dplyr::ungroup()
}


# =============================================================================
# The wide formats (plan step W2; spec returns.modes)
# =============================================================================

# The output formats (spec unicefData args.format), and the former names kept
# as silent aliases (decision 3's path): wide_attributes is wide_dimensions,
# and wide_sex, wide_age, wide_wealth, wide_residence and wide_maternal_edu are
# wide_dimensions with that dimension as the pivot (spec per_language r). The
# same formats in Python (_FORMATS, _FORMAT_ALIASES).
.WIDE_FORMATS <- c("wide", "wide_indicators", "wide_dimensions")
.FORMATS <- c("long", .WIDE_FORMATS)
.FORMAT_PIVOT_ALIASES <- c(wide_sex = "sex", wide_age = "age",
                           wide_wealth = "wealth_quintile",
                           wide_residence = "residence",
                           wide_maternal_edu = "maternal_edu_lvl")

# The disaggregation dimensions the spec's dimensions group names
# (column_groups.dimensions), in its order, and the others the series key
# names: the wide formats' dimension columns when no dataflow schema says which
# they are, after those a schema names. Python's _WIDE_KNOWN_DIMS.
.WIDE_KNOWN_DIMS <- c(
  "sex", "age", "wealth_quintile", "residence", "maternal_edu_lvl",
  "education_level", "disability_status", "head_of_house", "ethnic_group",
  "sch_type", "number_chld", "hcf_type", "ref_area_dest", "sub_domain",
  "n_correct", "survey_id", "reporting_lvl", "freq_coll"
)

# Columns that are never a dimension of a wide format: the observation's own
# columns, the unit, the bounds and the SDMX attributes (spec
# column_groups.attributes). Pivoting one is invalid_request (spec pivot).
# data_source is one of them (#476 D7). Python's _WIDE_NOT_DIMS.
.WIDE_NOT_DIMS <- c(
  "iso3", "country", "period", "geo_type", "indicator", "indicator_name",
  "value", "unit", "unit_name", "unit_measure", "lower_bound", "upper_bound",
  "obs_status", "obs_status_name", "data_source", "data_source_priority",
  "ref_period", "country_notes", "time_detail", "current_age", "obs_conf",
  "obs_footnote", "series_footnote", "source_link", "coverage_time"
)

# The id columns an empty wide result keeps (GET-F05), by format.
.WIDE_EMPTY_IDS <- list(
  wide = c("iso3", "country", "geo_type"),
  wide_indicators = c("iso3", "country", "geo_type", "period"),
  wide_dimensions = c("iso3", "country", "geo_type", "period", "indicator")
)

# pivot as canonical (lower-case) dimension names: a character vector, or one
# string with the names separated by commas or spaces.
.pivot_list <- function(pivot) {
  if (is.null(pivot)) return(character(0))
  nm <- unlist(strsplit(gsub(",", " ", as.character(pivot)), "[[:space:]]+"))
  nm <- tolower(trimws(nm))
  unique(nm[!is.na(nm) & nzchar(nm)])
}

# The canonical format and pivot, after the checks that need no rows. An
# unknown format, wide_dimensions with no pivot, and an attribute or a core
# column in pivot are errors of class unicef_invalid_request (spec
# args.format, pivot), raised before any request. Until 3.1.0 an unknown
# format was a plain match.arg() error, wide_attributes with no pivot printed
# a line and returned the long table, and an attribute in pivot was pivoted.
# The former names resolve here: wide_attributes to wide_dimensions, and
# wide_sex ... wide_maternal_edu to wide_dimensions with their dimension as the
# pivot (a pivot given with them is not used, as before). The same checks and
# words in Python (_check_format). Returns list(format, pivot).
.check_format <- function(format, pivot = NULL) {
  fmt <- if (is.character(format) && length(format) == 1 && !is.na(format)) format else NA_character_
  piv <- .pivot_list(pivot)
  if (!is.na(fmt) && fmt %in% names(.FORMAT_PIVOT_ALIASES)) {
    piv <- unname(.FORMAT_PIVOT_ALIASES[[fmt]])
    fmt <- "wide_dimensions"
  } else if (identical(fmt, "wide_attributes")) {
    fmt <- "wide_dimensions"
  }
  if (is.na(fmt) || !fmt %in% .FORMATS) {
    .stop_invalid_request(sprintf(paste0(
      "format='%s' is not a format: use one of %s (wide_attributes is an ",
      "alias of wide_dimensions)."),
      paste(as.character(format), collapse = ", "), paste(.FORMATS, collapse = ", ")))
  }
  if (fmt == "wide_dimensions") {
    if (length(piv) == 0) {
      .stop_invalid_request(paste0(
        "format='wide_dimensions' needs pivot=: the dimension(s) to turn into ",
        "columns, e.g. pivot = \"sex\" or pivot = c(\"sex\", \"wealth_quintile\")."))
    }
    bad <- piv[piv %in% .WIDE_NOT_DIMS | endsWith(piv, "_name")]
    if (length(bad) > 0) {
      .stop_invalid_request(sprintf(paste0(
        "pivot=%s: not a disaggregation dimension. wide_dimensions pivots ",
        "dimensions (sex, age, wealth_quintile, ...), not attributes or the ",
        "observation's own columns."), paste(bad, collapse = ", ")))
    }
  }
  list(format = fmt, pivot = if (fmt == "wide_dimensions") piv else character(0))
}

# The disaggregation dimension columns of df, in schema order: the served
# dataflows' dimensions first (schema_dims, from .dataflow_dimensions), then
# those of .WIDE_KNOWN_DIMS no schema named. Never an attribute or a core
# column (.WIDE_NOT_DIMS), so never data_source (#476 D7) or the unit.
.wide_dims <- function(df, schema_dims = character(0)) {
  cand <- unique(tolower(as.character(c(schema_dims, .WIDE_KNOWN_DIMS))))
  cand[cand %in% names(df) & !cand %in% .WIDE_NOT_DIMS & !endsWith(cand, "_name")]
}

# How many distinct values x holds (missing and "" not counted).
.n_values <- function(x) {
  x <- x[!is.na(x)]
  length(unique(x[as.character(x) != ""]))
}

# The attributes of `from` (query_status, message, retrieved_at, ...) on `to`.
.keep_attrs <- function(from, to) {
  if (is.null(from)) return(to)
  for (a in setdiff(names(attributes(from)), c("names", "row.names", "class", "groups"))) {
    attr(to, a) <- attr(from, a, exact = TRUE)
  }
  to
}

# An empty wide result: the format's id columns, geo_type right after country
# (GET-F05), and the attributes of x, as an empty long result keeps the core
# columns (.empty_long_result). Typed as a non-empty result types them.
.empty_wide_frame <- function(x, format, indicators = NULL) {
  cols <- .WIDE_EMPTY_IDS[[format]]
  if (format == "wide" && length(unique(indicators)) > 1) cols <- c(cols, "indicator")
  types <- list(iso3 = character(), country = character(), geo_type = numeric(),
                period = numeric(), indicator = character())
  .keep_attrs(x, tibble::as_tibble(types[cols]))
}

# An empty result in the format asked for: the core columns (long) or the id
# columns (a wide format).
.empty_result <- function(x, format, simplify = FALSE, indicators = NULL) {
  if (format == "long") .empty_long_result(x, simplify) else .empty_wide_frame(x, format, indicators)
}

# One integer per distinct combination of the columns `cols` of df: exact, a
# missing value a value like any other, numbered in sorted key order (missing
# last), as pandas' groupby(sort=True, dropna=False) numbers them.
.row_group <- function(df, cols) {
  if (length(cols) == 0) return(rep(1L, nrow(df)))
  key <- as.data.frame(lapply(cols, function(col) df[[col]]), stringsAsFactors = FALSE,
                       col.names = paste0("k", seq_along(cols)))
  dplyr::group_indices(dplyr::group_by(key, !!!rlang::syms(names(key))))
}

# One cell for an error message: "iso3=BGD, period=2015, sex=F".
.wide_cell_text <- function(key) {
  parts <- character(0)
  for (k in names(key)) {
    v <- key[[k]]
    if (is.na(v) || as.character(v) == "") next
    parts <- c(parts, paste0(k, "=", if (k == "period") .fmt_period(as.numeric(v)) else as.character(v)))
  }
  paste(parts, collapse = ", ")
}

# One row per id combination, one column per `cell` value; no merging.
#
# No wide format merges observations (plan step W; docs/ARCHITECTURE.md
# section 5.1). Until 3.1.0 this was tidyr::pivot_wider() without values_fn,
# which made list-columns, with the warning that values are not uniquely
# identified, wherever two rows claimed one cell (sex = "ALL" in wide: one
# cell held the F, M and _T values).
#
# - A row with no value fills no cell (an empty cell is a missing value).
# - Rows the same in every column the layout keeps (the id columns, the cell
#   and the value) are one observation, and fill their cell once.
# - Any other two rows for one cell are an unicef_invalid_request error naming
#   the cells (cell_name labels the value column: period, indicator, column)
#   and the columns they differ in; format = "long" returns them.
# - A row whose cell is missing (no period in wide, no code for a pivot
#   dimension) cannot be placed: left out, with a warning.
# - Two sources in one cell (#476 D2): the row group (one row of the layout,
#   its id columns) splits by source. data_source becomes an id column right
#   after the dimensions; every row of a group with such a cell carries its
#   own source, and the other groups an empty one (NA). Where no group has
#   one, there is no data_source column. Two rows for one cell with no
#   source on either are a collision like any other (D8).
# - An id column with no value at all is dropped (spec returns.modes.wide); a
#   partly missing one is kept, missing sorting first (spec comparison).
#
# names_prefix goes before each cell value in the column names ("y" for the
# years of wide). The same rule and words in Python (_pivot_wide).
.pivot_wide <- function(df, ids, cell, format, cell_name, names_prefix = "") {
  df <- as.data.frame(df, stringsAsFactors = FALSE)
  df$.cell <- cell
  if ("value" %in% names(df)) df <- df[!is.na(df$value), , drop = FALSE]
  unplaced <- is.na(df$.cell)
  if (any(unplaced)) {
    warning(sprintf(paste0(
      "format='%s': %d row(s) with no %s cannot be placed in a column and are ",
      "left out; format='long' returns them."), format, sum(unplaced),
      if (format == "wide") "period" else "code in a pivot dimension"), call. = FALSE)
    df <- df[!unplaced, , drop = FALSE]
  }
  ids <- ids[ids %in% names(df)]
  ids <- ids[vapply(ids, function(col) .n_values(df[[col]]) > 0, logical(1))]
  src_col <- .not_a_series_dim
  if (src_col %in% names(df)) {
    src <- as.character(df[[src_col]])
    src[!is.na(src) & !nzchar(src)] <- NA_character_
    df[[src_col]] <- src
    df <- df[!duplicated(.row_group(df, c(ids, ".cell", "value", src_col))), , drop = FALSE]
    group <- .row_group(df, ids)
    # Sources per cell, a missing source counting as one
    src_id <- match(df[[src_col]], unique(df[[src_col]]))
    n_src <- stats::ave(src_id, .row_group(df, c(ids, ".cell")),
                        FUN = function(v) length(unique(v)))
    tied <- unique(group[n_src > 1])
    if (length(tied) > 0) {
      df[[src_col]][!group %in% tied] <- NA_character_
      ids <- c(ids, src_col)
    }
  }
  df <- df[!duplicated(.row_group(df, c(ids, ".cell", "value"))), , drop = FALSE]
  key <- .row_group(df, c(ids, ".cell"))
  clash <- key %in% key[duplicated(key)]
  if (any(clash)) {
    rows <- df[clash, , drop = FALSE]
    rkey <- key[clash]
    groups <- sort(unique(rkey))
    shown <- groups[seq_len(min(5L, length(groups)))]
    quiet <- c(".cell", "country", "geo_type", .COUNTRY_META_COLS)
    named <- setdiff(ids, quiet)
    cells <- vapply(shown, function(g) {
      r <- rows[match(g, rkey), , drop = FALSE]
      kv <- stats::setNames(lapply(named, function(col) r[[col]][1]), named)
      kv[[cell_name]] <- r$.cell[1]
      .wide_cell_text(kv)
    }, character(1))
    more <- length(groups) - length(shown)
    first <- rows[rkey == groups[1], , drop = FALSE]
    differ <- names(first)[vapply(names(first), function(col) {
      !col %in% c("value", ".cell") && length(unique(first[[col]])) > 1
    }, logical(1))]
    .stop_invalid_request(paste0(
      "format='", format, "' cannot hold these rows without merging two ",
      "observations into one cell: ", paste(cells, collapse = "; "),
      if (more > 0) sprintf("; and %d more", more) else "",
      if (length(differ) > 0) paste0(". They differ in ", paste(differ, collapse = ", ")) else "",
      ". format='long' returns them all."))
  }
  row <- .row_group(df, ids)
  n_row <- if (length(row) > 0) max(row) else 0L
  out <- df[match(seq_len(n_row), row), ids, drop = FALSE]
  cells <- sort(unique(df$.cell), method = "radix")
  col_of <- match(df$.cell, cells)
  for (j in seq_along(cells)) {
    v <- df$value[rep(NA_integer_, n_row)]
    hit <- which(col_of == j)
    v[row[hit]] <- df$value[hit]
    out[[paste0(names_prefix, cells[j])]] <- v
  }
  if (n_row > 1 && length(ids) > 0) {
    o <- do.call(order, c(unname(as.list(out[ids])), list(na.last = FALSE, method = "radix")))
    out <- out[o, , drop = FALSE]
  }
  rownames(out) <- NULL
  tibble::as_tibble(out)
}

#' Apply a wide format to a long result
#'
#' The wide layouts of spec returns.modes; no wide format merges observations
#' (plan step W2). Every wide format carries geo_type right after country,
#' and a disaggregation dimension with more than one value in the result
#' stays an id column. Two rows for one cell that are not the same
#' observation are an error of class \code{unicef_invalid_request} naming the
#' cells. The same rule and words in Python (\code{_apply_format}).
#'
#' @param df The long result.
#' @param format "long", "wide", "wide_indicators" or "wide_dimensions" (or
#'   one of its former names: "wide_attributes", "wide_sex", "wide_age",
#'   "wide_wealth", "wide_residence", "wide_maternal_edu").
#' @param pivot For wide_dimensions, the dimension(s) to pivot.
#' @param dims The served dataflows' dimensions (.dataflow_dimensions): which
#'   columns are dimensions, and their order; without them the spec's
#'   dimensions group.
#' @param indicators The indicator codes requested.
#' @keywords internal
apply_format <- function(df, format, pivot = NULL, dims = character(0), indicators = NULL) {
  chk <- .check_format(format, pivot)
  format <- chk$format
  if (format == "long") return(df)
  if (is.null(df) || nrow(df) == 0) return(.empty_wide_frame(df, format, indicators))
  wdims <- .wide_dims(df, dims)
  held <- wdims[vapply(wdims, function(d) .n_values(df[[d]]) > 0, logical(1))]
  split <- wdims[vapply(wdims, function(d) .n_values(df[[d]]) > 1, logical(1))]
  head_cols <- intersect(c("iso3", "country", "geo_type"), names(df))
  meta <- intersect(.COUNTRY_META_COLS, names(df))
  several <- length(unique(indicators)) > 1 ||
    ("indicator" %in% names(df) && dplyr::n_distinct(df$indicator, na.rm = TRUE) > 1)
  prefix <- ""
  if (format == "wide") {
    ids <- c(head_cols, meta, if (several && "indicator" %in% names(df)) "indicator", split)
    cell <- df$period
    prefix <- "y"
  } else if (format == "wide_indicators") {
    # Also for one indicator: it always pivots (GET-F07)
    ids <- c(head_cols, "period", meta, split)
    cell <- as.character(df$indicator)
  } else {
    piv <- chk$pivot
    absent <- piv[!piv %in% held]
    if (length(absent) > 0) {
      .stop_invalid_request(sprintf(
        "pivot=%s: not a dimension of the result (its dimensions: %s).",
        paste(absent, collapse = ", "),
        if (length(held) > 0) paste(held, collapse = ", ") else "none"))
    }
    ids <- c(head_cols, "period", "indicator", meta, held[!held %in% piv])
    codes <- lapply(piv, function(p) {
      x <- as.character(df[[p]])
      x[!is.na(x) & !nzchar(x)] <- NA_character_
      x
    })
    cell <- if (length(piv) == 1) paste0("value_", codes[[1]]) else do.call(paste, c(codes, sep = "_"))
    cell[Reduce(`|`, lapply(codes, is.na))] <- NA_character_
  }
  out <- .pivot_wide(df, ids, cell, format,
                     switch(format, wide = "period", wide_indicators = "indicator", "column"),
                     names_prefix = prefix)
  if (nrow(out) == 0) return(.empty_wide_frame(df, format, indicators))
  .keep_attrs(df, out)
}


#' Simplify columns to essentials
#' @keywords internal
#' An empty long result with the core columns (#237)
#'
#' Before #237 an empty result had no columns, or the API's raw names
#' (`REF_AREA`, `TIME_PERIOD`, `OBS_VALUE`), so code written for a non-empty
#' result failed on a valid empty one. The core columns of
#' docs/ARCHITECTURE.md section 5.1, typed as a non-empty result types them
#' (`geo_type` is numeric in R, as `clean_unicef_data()` makes it); the
#' dataflow's dimension and attribute columns are not known without rows. The
#' attributes of `x` (`query_status`, `message`, `retrieved_at`, ...) are kept.
#' Python does the same.
#' @keywords internal
#' @noRd
.empty_long_result <- function(x, simplify = FALSE) {
  out <- dplyr::tibble(
    iso3 = character(), country = character(), period = numeric(),
    geo_type = numeric(), indicator = character(), indicator_name = character(),
    value = numeric(), unit = character()
  )
  if (isTRUE(simplify)) out <- simplify_columns(out, "long")
  if (!is.null(x)) {
    for (a in setdiff(names(attributes(x)), c("names", "row.names", "class"))) {
      attr(out, a) <- attr(x, a)
    }
  }
  out
}

simplify_columns <- function(df, format) {
  if (format == "long") {
    essential <- c("iso3", "country", "indicator", "period", "value")
    metadata_cols <- c(.COUNTRY_META_COLS, "indicator_name")
    available <- intersect(c(essential, metadata_cols), names(df))
    df %>% dplyr::select(dplyr::all_of(available))
  } else {
    df
  }
}


# =============================================================================
# #### 6. Reference Data ####
# =============================================================================

#' Get ISO3 to UNICEF region mapping
#' @keywords internal
get_country_regions <- function() {
  c(
    # East Asia and Pacific
    'AUS' = 'East Asia and Pacific', 'BRN' = 'East Asia and Pacific', 'KHM' = 'East Asia and Pacific',
    'CHN' = 'East Asia and Pacific', 'PRK' = 'East Asia and Pacific', 'FJI' = 'East Asia and Pacific',
    'IDN' = 'East Asia and Pacific', 'JPN' = 'East Asia and Pacific', 'KIR' = 'East Asia and Pacific',
    'LAO' = 'East Asia and Pacific', 'MYS' = 'East Asia and Pacific', 'MHL' = 'East Asia and Pacific',
    'FSM' = 'East Asia and Pacific', 'MNG' = 'East Asia and Pacific', 'MMR' = 'East Asia and Pacific',
    'NRU' = 'East Asia and Pacific', 'NZL' = 'East Asia and Pacific', 'PLW' = 'East Asia and Pacific',
    'PNG' = 'East Asia and Pacific', 'PHL' = 'East Asia and Pacific', 'WSM' = 'East Asia and Pacific',
    'SGP' = 'East Asia and Pacific', 'SLB' = 'East Asia and Pacific', 'KOR' = 'East Asia and Pacific',
    'THA' = 'East Asia and Pacific', 'TLS' = 'East Asia and Pacific', 'TON' = 'East Asia and Pacific',
    'TUV' = 'East Asia and Pacific', 'VUT' = 'East Asia and Pacific', 'VNM' = 'East Asia and Pacific',
    # Europe and Central Asia
    'ALB' = 'Europe and Central Asia', 'ARM' = 'Europe and Central Asia', 'AUT' = 'Europe and Central Asia',
    'AZE' = 'Europe and Central Asia', 'BLR' = 'Europe and Central Asia', 'BEL' = 'Europe and Central Asia',
    'BIH' = 'Europe and Central Asia', 'BGR' = 'Europe and Central Asia', 'HRV' = 'Europe and Central Asia',
    'CYP' = 'Europe and Central Asia', 'CZE' = 'Europe and Central Asia', 'DNK' = 'Europe and Central Asia',
    'EST' = 'Europe and Central Asia', 'FIN' = 'Europe and Central Asia', 'FRA' = 'Europe and Central Asia',
    'GEO' = 'Europe and Central Asia', 'DEU' = 'Europe and Central Asia', 'GRC' = 'Europe and Central Asia',
    'HUN' = 'Europe and Central Asia', 'ISL' = 'Europe and Central Asia', 'IRL' = 'Europe and Central Asia',
    'ITA' = 'Europe and Central Asia', 'KAZ' = 'Europe and Central Asia', 'KGZ' = 'Europe and Central Asia',
    'LVA' = 'Europe and Central Asia', 'LTU' = 'Europe and Central Asia', 'LUX' = 'Europe and Central Asia',
    'MKD' = 'Europe and Central Asia', 'MLT' = 'Europe and Central Asia', 'MDA' = 'Europe and Central Asia',
    'MNE' = 'Europe and Central Asia', 'NLD' = 'Europe and Central Asia', 'NOR' = 'Europe and Central Asia',
    'POL' = 'Europe and Central Asia', 'PRT' = 'Europe and Central Asia', 'ROU' = 'Europe and Central Asia',
    'RUS' = 'Europe and Central Asia', 'SRB' = 'Europe and Central Asia', 'SVK' = 'Europe and Central Asia',
    'SVN' = 'Europe and Central Asia', 'ESP' = 'Europe and Central Asia', 'SWE' = 'Europe and Central Asia',
    'CHE' = 'Europe and Central Asia', 'TJK' = 'Europe and Central Asia', 'TUR' = 'Europe and Central Asia',
    'TKM' = 'Europe and Central Asia', 'UKR' = 'Europe and Central Asia', 'GBR' = 'Europe and Central Asia',
    'UZB' = 'Europe and Central Asia',
    # Latin America and Caribbean
    'ATG' = 'Latin America and Caribbean', 'ARG' = 'Latin America and Caribbean', 'BHS' = 'Latin America and Caribbean',
    'BRB' = 'Latin America and Caribbean', 'BLZ' = 'Latin America and Caribbean', 'BOL' = 'Latin America and Caribbean',
    'BRA' = 'Latin America and Caribbean', 'CHL' = 'Latin America and Caribbean', 'COL' = 'Latin America and Caribbean',
    'CRI' = 'Latin America and Caribbean', 'CUB' = 'Latin America and Caribbean', 'DMA' = 'Latin America and Caribbean',
    'DOM' = 'Latin America and Caribbean', 'ECU' = 'Latin America and Caribbean', 'SLV' = 'Latin America and Caribbean',
    'GRD' = 'Latin America and Caribbean', 'GTM' = 'Latin America and Caribbean', 'GUY' = 'Latin America and Caribbean',
    'HTI' = 'Latin America and Caribbean', 'HND' = 'Latin America and Caribbean', 'JAM' = 'Latin America and Caribbean',
    'MEX' = 'Latin America and Caribbean', 'NIC' = 'Latin America and Caribbean', 'PAN' = 'Latin America and Caribbean',
    'PRY' = 'Latin America and Caribbean', 'PER' = 'Latin America and Caribbean', 'KNA' = 'Latin America and Caribbean',
    'LCA' = 'Latin America and Caribbean', 'VCT' = 'Latin America and Caribbean', 'SUR' = 'Latin America and Caribbean',
    'TTO' = 'Latin America and Caribbean', 'URY' = 'Latin America and Caribbean', 'VEN' = 'Latin America and Caribbean',
    # Middle East and North Africa
    'DZA' = 'Middle East and North Africa', 'BHR' = 'Middle East and North Africa', 'DJI' = 'Middle East and North Africa',
    'EGY' = 'Middle East and North Africa', 'IRN' = 'Middle East and North Africa', 'IRQ' = 'Middle East and North Africa',
    'ISR' = 'Middle East and North Africa', 'JOR' = 'Middle East and North Africa', 'KWT' = 'Middle East and North Africa',
    'LBN' = 'Middle East and North Africa', 'LBY' = 'Middle East and North Africa', 'MAR' = 'Middle East and North Africa',
    'OMN' = 'Middle East and North Africa', 'QAT' = 'Middle East and North Africa', 'SAU' = 'Middle East and North Africa',
    'SDN' = 'Middle East and North Africa', 'SYR' = 'Middle East and North Africa', 'TUN' = 'Middle East and North Africa',
    'ARE' = 'Middle East and North Africa', 'YEM' = 'Middle East and North Africa', 'PSE' = 'Middle East and North Africa',
    # North America
    'CAN' = 'North America', 'USA' = 'North America',
    # South Asia
    'AFG' = 'South Asia', 'BGD' = 'South Asia', 'BTN' = 'South Asia', 'IND' = 'South Asia',
    'MDV' = 'South Asia', 'NPL' = 'South Asia', 'PAK' = 'South Asia', 'LKA' = 'South Asia',
    # Sub-Saharan Africa
    'AGO' = 'Sub-Saharan Africa', 'BEN' = 'Sub-Saharan Africa', 'BWA' = 'Sub-Saharan Africa',
    'BFA' = 'Sub-Saharan Africa', 'BDI' = 'Sub-Saharan Africa', 'CPV' = 'Sub-Saharan Africa',
    'CMR' = 'Sub-Saharan Africa', 'CAF' = 'Sub-Saharan Africa', 'TCD' = 'Sub-Saharan Africa',
    'COM' = 'Sub-Saharan Africa', 'COG' = 'Sub-Saharan Africa', 'COD' = 'Sub-Saharan Africa',
    'CIV' = 'Sub-Saharan Africa', 'GNQ' = 'Sub-Saharan Africa', 'ERI' = 'Sub-Saharan Africa',
    'SWZ' = 'Sub-Saharan Africa', 'ETH' = 'Sub-Saharan Africa', 'GAB' = 'Sub-Saharan Africa',
    'GMB' = 'Sub-Saharan Africa', 'GHA' = 'Sub-Saharan Africa', 'GIN' = 'Sub-Saharan Africa',
    'GNB' = 'Sub-Saharan Africa', 'KEN' = 'Sub-Saharan Africa', 'LSO' = 'Sub-Saharan Africa',
    'LBR' = 'Sub-Saharan Africa', 'MDG' = 'Sub-Saharan Africa', 'MWI' = 'Sub-Saharan Africa',
    'MLI' = 'Sub-Saharan Africa', 'MRT' = 'Sub-Saharan Africa', 'MUS' = 'Sub-Saharan Africa',
    'MOZ' = 'Sub-Saharan Africa', 'NAM' = 'Sub-Saharan Africa', 'NER' = 'Sub-Saharan Africa',
    'NGA' = 'Sub-Saharan Africa', 'RWA' = 'Sub-Saharan Africa', 'STP' = 'Sub-Saharan Africa',
    'SEN' = 'Sub-Saharan Africa', 'SYC' = 'Sub-Saharan Africa', 'SLE' = 'Sub-Saharan Africa',
    'SOM' = 'Sub-Saharan Africa', 'ZAF' = 'Sub-Saharan Africa', 'SSD' = 'Sub-Saharan Africa',
    'TZA' = 'Sub-Saharan Africa', 'TGO' = 'Sub-Saharan Africa', 'UGA' = 'Sub-Saharan Africa',
    'ZMB' = 'Sub-Saharan Africa', 'ZWE' = 'Sub-Saharan Africa'
  )
}


#' Get ISO3 to World Bank income group mapping
#' @keywords internal
get_income_groups <- function() {
  c(
    # High income
    'AUS' = 'High income', 'AUT' = 'High income', 'BEL' = 'High income', 'CAN' = 'High income',
    'CHE' = 'High income', 'CHL' = 'High income', 'CZE' = 'High income', 'DEU' = 'High income',
    'DNK' = 'High income', 'ESP' = 'High income', 'EST' = 'High income', 'FIN' = 'High income',
    'FRA' = 'High income', 'GBR' = 'High income', 'GRC' = 'High income', 'HUN' = 'High income',
    'IRL' = 'High income', 'ISL' = 'High income', 'ISR' = 'High income', 'ITA' = 'High income',
    'JPN' = 'High income', 'KOR' = 'High income', 'LTU' = 'High income', 'LUX' = 'High income',
    'LVA' = 'High income', 'NLD' = 'High income', 'NOR' = 'High income', 'NZL' = 'High income',
    'POL' = 'High income', 'PRT' = 'High income', 'SAU' = 'High income', 'SGP' = 'High income',
    'SVK' = 'High income', 'SVN' = 'High income', 'SWE' = 'High income', 'USA' = 'High income',
    'URY' = 'High income', 'ARE' = 'High income', 'BHR' = 'High income', 'KWT' = 'High income',
    'OMN' = 'High income', 'QAT' = 'High income', 'HRV' = 'High income', 'CYP' = 'High income',
    'MLT' = 'High income', 'BRN' = 'High income', 'PAN' = 'High income', 'TTO' = 'High income',
    'BHS' = 'High income', 'BRB' = 'High income', 'ATG' = 'High income', 'KNA' = 'High income',
    'SYC' = 'High income', 'PLW' = 'High income', 'NRU' = 'High income',
    # Upper middle income
    'ARG' = 'Upper middle income', 'BGR' = 'Upper middle income', 'BRA' = 'Upper middle income',
    'CHN' = 'Upper middle income', 'COL' = 'Upper middle income', 'CRI' = 'Upper middle income',
    'DOM' = 'Upper middle income', 'ECU' = 'Upper middle income', 'GAB' = 'Upper middle income',
    'GNQ' = 'Upper middle income', 'GTM' = 'Upper middle income', 'IRN' = 'Upper middle income',
    'IRQ' = 'Upper middle income', 'JAM' = 'Upper middle income', 'JOR' = 'Upper middle income',
    'KAZ' = 'Upper middle income', 'LBN' = 'Upper middle income', 'LBY' = 'Upper middle income',
    'MEX' = 'Upper middle income', 'MKD' = 'Upper middle income', 'MNE' = 'Upper middle income',
    'MUS' = 'Upper middle income', 'MYS' = 'Upper middle income', 'NAM' = 'Upper middle income',
    'PER' = 'Upper middle income', 'ROU' = 'Upper middle income', 'RUS' = 'Upper middle income',
    'SRB' = 'Upper middle income', 'THA' = 'Upper middle income', 'TUR' = 'Upper middle income',
    'TKM' = 'Upper middle income', 'VEN' = 'Upper middle income', 'ZAF' = 'Upper middle income',
    'ALB' = 'Upper middle income', 'ARM' = 'Upper middle income', 'AZE' = 'Upper middle income',
    'BIH' = 'Upper middle income', 'BWA' = 'Upper middle income', 'CUB' = 'Upper middle income',
    'DMA' = 'Upper middle income', 'FJI' = 'Upper middle income', 'GEO' = 'Upper middle income',
    'GRD' = 'Upper middle income', 'GUY' = 'Upper middle income', 'LCA' = 'Upper middle income',
    'MDV' = 'Upper middle income', 'MHL' = 'Upper middle income', 'PRY' = 'Upper middle income',
    'SUR' = 'Upper middle income', 'TON' = 'Upper middle income', 'TUV' = 'Upper middle income',
    'VCT' = 'Upper middle income',
    # Lower middle income
    'AGO' = 'Lower middle income', 'BEN' = 'Lower middle income', 'BGD' = 'Lower middle income',
    'BLZ' = 'Lower middle income', 'BOL' = 'Lower middle income', 'BTN' = 'Lower middle income',
    'CIV' = 'Lower middle income', 'CMR' = 'Lower middle income', 'COG' = 'Lower middle income',
    'COM' = 'Lower middle income', 'CPV' = 'Lower middle income', 'DJI' = 'Lower middle income',
    'DZA' = 'Lower middle income', 'EGY' = 'Lower middle income', 'GHA' = 'Lower middle income',
    'HND' = 'Lower middle income', 'HTI' = 'Lower middle income', 'IDN' = 'Lower middle income',
    'IND' = 'Lower middle income', 'KEN' = 'Lower middle income', 'KGZ' = 'Lower middle income',
    'KHM' = 'Lower middle income', 'KIR' = 'Lower middle income', 'LAO' = 'Lower middle income',
    'LKA' = 'Lower middle income', 'LSO' = 'Lower middle income', 'MAR' = 'Lower middle income',
    'MDA' = 'Lower middle income', 'MMR' = 'Lower middle income', 'MNG' = 'Lower middle income',
    'MRT' = 'Lower middle income', 'NGA' = 'Lower middle income', 'NIC' = 'Lower middle income',
    'NPL' = 'Lower middle income', 'PAK' = 'Lower middle income', 'PHL' = 'Lower middle income',
    'PNG' = 'Lower middle income', 'PSE' = 'Lower middle income', 'SEN' = 'Lower middle income',
    'SLB' = 'Lower middle income', 'SLV' = 'Lower middle income', 'STP' = 'Lower middle income',
    'SWZ' = 'Lower middle income', 'TJK' = 'Lower middle income', 'TLS' = 'Lower middle income',
    'TUN' = 'Lower middle income', 'TZA' = 'Lower middle income', 'UKR' = 'Lower middle income',
    'UZB' = 'Lower middle income', 'VNM' = 'Lower middle income', 'VUT' = 'Lower middle income',
    'WSM' = 'Lower middle income', 'ZMB' = 'Lower middle income', 'ZWE' = 'Lower middle income',
    # Low income
    'AFG' = 'Low income', 'BDI' = 'Low income', 'BFA' = 'Low income', 'CAF' = 'Low income',
    'COD' = 'Low income', 'ERI' = 'Low income', 'ETH' = 'Low income', 'GMB' = 'Low income',
    'GIN' = 'Low income', 'GNB' = 'Low income', 'LBR' = 'Low income', 'MDG' = 'Low income',
    'MLI' = 'Low income', 'MOZ' = 'Low income', 'MWI' = 'Low income', 'NER' = 'Low income',
    'PRK' = 'Low income', 'RWA' = 'Low income', 'SDN' = 'Low income', 'SLE' = 'Low income',
    'SOM' = 'Low income', 'SSD' = 'Low income', 'SYR' = 'Low income', 'TCD' = 'Low income',
    'TGO' = 'Low income', 'UGA' = 'Low income', 'YEM' = 'Low income'
  )
}


#' Get ISO3 to continent mapping
#' @keywords internal
get_continents <- function() {
  c(
    # Africa
    'DZA' = 'Africa', 'AGO' = 'Africa', 'BEN' = 'Africa', 'BWA' = 'Africa', 'BFA' = 'Africa',
    'BDI' = 'Africa', 'CPV' = 'Africa', 'CMR' = 'Africa', 'CAF' = 'Africa', 'TCD' = 'Africa',
    'COM' = 'Africa', 'COG' = 'Africa', 'COD' = 'Africa', 'CIV' = 'Africa', 'DJI' = 'Africa',
    'EGY' = 'Africa', 'GNQ' = 'Africa', 'ERI' = 'Africa', 'SWZ' = 'Africa', 'ETH' = 'Africa',
    'GAB' = 'Africa', 'GMB' = 'Africa', 'GHA' = 'Africa', 'GIN' = 'Africa', 'GNB' = 'Africa',
    'KEN' = 'Africa', 'LSO' = 'Africa', 'LBR' = 'Africa', 'LBY' = 'Africa', 'MDG' = 'Africa',
    'MWI' = 'Africa', 'MLI' = 'Africa', 'MRT' = 'Africa', 'MUS' = 'Africa', 'MAR' = 'Africa',
    'MOZ' = 'Africa', 'NAM' = 'Africa', 'NER' = 'Africa', 'NGA' = 'Africa', 'RWA' = 'Africa',
    'STP' = 'Africa', 'SEN' = 'Africa', 'SYC' = 'Africa', 'SLE' = 'Africa', 'SOM' = 'Africa',
    'ZAF' = 'Africa', 'SSD' = 'Africa', 'SDN' = 'Africa', 'TZA' = 'Africa', 'TGO' = 'Africa',
    'TUN' = 'Africa', 'UGA' = 'Africa', 'ZMB' = 'Africa', 'ZWE' = 'Africa',
    # Asia
    'AFG' = 'Asia', 'ARM' = 'Asia', 'AZE' = 'Asia', 'BHR' = 'Asia', 'BGD' = 'Asia',
    'BTN' = 'Asia', 'BRN' = 'Asia', 'KHM' = 'Asia', 'CHN' = 'Asia', 'CYP' = 'Asia',
    'GEO' = 'Asia', 'IND' = 'Asia', 'IDN' = 'Asia', 'IRN' = 'Asia', 'IRQ' = 'Asia',
    'ISR' = 'Asia', 'JPN' = 'Asia', 'JOR' = 'Asia', 'KAZ' = 'Asia', 'KWT' = 'Asia',
    'KGZ' = 'Asia', 'LAO' = 'Asia', 'LBN' = 'Asia', 'MYS' = 'Asia', 'MDV' = 'Asia',
    'MNG' = 'Asia', 'MMR' = 'Asia', 'NPL' = 'Asia', 'PRK' = 'Asia', 'OMN' = 'Asia',
    'PAK' = 'Asia', 'PSE' = 'Asia', 'PHL' = 'Asia', 'QAT' = 'Asia', 'SAU' = 'Asia',
    'SGP' = 'Asia', 'KOR' = 'Asia', 'LKA' = 'Asia', 'SYR' = 'Asia', 'TJK' = 'Asia',
    'THA' = 'Asia', 'TLS' = 'Asia', 'TUR' = 'Asia', 'TKM' = 'Asia', 'ARE' = 'Asia',
    'UZB' = 'Asia', 'VNM' = 'Asia', 'YEM' = 'Asia',
    # Europe
    'ALB' = 'Europe', 'AUT' = 'Europe', 'BLR' = 'Europe', 'BEL' = 'Europe',
    'BIH' = 'Europe', 'BGR' = 'Europe', 'HRV' = 'Europe', 'CZE' = 'Europe', 'DNK' = 'Europe',
    'EST' = 'Europe', 'FIN' = 'Europe', 'FRA' = 'Europe', 'DEU' = 'Europe', 'GRC' = 'Europe',
    'HUN' = 'Europe', 'ISL' = 'Europe', 'IRL' = 'Europe', 'ITA' = 'Europe', 'LVA' = 'Europe',
    'LTU' = 'Europe', 'LUX' = 'Europe', 'MLT' = 'Europe', 'MDA' = 'Europe',
    'MNE' = 'Europe', 'NLD' = 'Europe', 'MKD' = 'Europe', 'NOR' = 'Europe',
    'POL' = 'Europe', 'PRT' = 'Europe', 'ROU' = 'Europe', 'RUS' = 'Europe',
    'SRB' = 'Europe', 'SVK' = 'Europe', 'SVN' = 'Europe', 'ESP' = 'Europe', 'SWE' = 'Europe',
    'CHE' = 'Europe', 'UKR' = 'Europe', 'GBR' = 'Europe',
    # North America
    'ATG' = 'North America', 'BHS' = 'North America', 'BRB' = 'North America', 'BLZ' = 'North America',
    'CAN' = 'North America', 'CRI' = 'North America', 'CUB' = 'North America', 'DMA' = 'North America',
    'DOM' = 'North America', 'SLV' = 'North America', 'GRD' = 'North America', 'GTM' = 'North America',
    'HTI' = 'North America', 'HND' = 'North America', 'JAM' = 'North America', 'MEX' = 'North America',
    'NIC' = 'North America', 'PAN' = 'North America', 'KNA' = 'North America', 'LCA' = 'North America',
    'VCT' = 'North America', 'TTO' = 'North America', 'USA' = 'North America',
    # South America
    'ARG' = 'South America', 'BOL' = 'South America', 'BRA' = 'South America', 'CHL' = 'South America',
    'COL' = 'South America', 'ECU' = 'South America', 'GUY' = 'South America', 'PRY' = 'South America',
    'PER' = 'South America', 'SUR' = 'South America', 'URY' = 'South America', 'VEN' = 'South America',
    # Oceania
    'AUS' = 'Oceania', 'FJI' = 'Oceania', 'KIR' = 'Oceania', 'MHL' = 'Oceania', 'FSM' = 'Oceania',
    'NRU' = 'Oceania', 'NZL' = 'Oceania', 'PLW' = 'Oceania', 'PNG' = 'Oceania', 'WSM' = 'Oceania',
    'SLB' = 'Oceania', 'TON' = 'Oceania', 'TUV' = 'Oceania', 'VUT' = 'Oceania'
  )
}

# =============================================================================
# #### 7. Convenience Wrappers ####
# =============================================================================

#' @title List available UNICEF SDMX dataflows
#' @description Convenience wrapper around \code{list_sdmx_flows()} for parity with Python.
#' @param agency Character agency ID (default "UNICEF").
#' @param retry Integer. Number of retries for transient HTTP failures.
#' @param cache_dir Directory for memoised cache.
#' @param max_retries Integer. Number of retry attempts (default: 3). Alternative name for 'retry' parameter.
#' @return A tibble with columns \code{id}, \code{agency}, \code{version}, \code{name}.
#' @export
list_dataflows <- function(
    agency = "UNICEF",
    retry = NULL,
    cache_dir = tools::R_user_dir("unicefdata", "cache"),
    max_retries = 3
) {
  # Backwards-compatible: if retry not provided, use max_retries
  if (is.null(retry)) {
    retry <- max_retries
  } else if (!missing(max_retries) && !identical(max_retries, 3)) {
    warning("Both 'retry' and 'max_retries' were supplied; using 'retry'.")
  }

  list_sdmx_flows(agency = agency, retry = retry, cache_dir = cache_dir)
}

