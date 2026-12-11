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

  results <- list()

  for (target in target_years) {
    # Nearest first; on a tie the earlier year, as for nearest_year.
    closest <- df %>%
      dplyr::mutate(.dist = abs(period - target)) %>%
      dplyr::arrange(.dist, period) %>%
      dplyr::group_by(dplyr::across(dplyr::all_of(group_cols))) %>%
      dplyr::slice(1) %>%
      dplyr::ungroup() %>%
      dplyr::select(-.dist) %>%
      dplyr::mutate(target_year = target)

    results[[length(results) + 1]] <- closest
  }

  result <- dplyr::bind_rows(results)

  # Remove duplicates if same observation is closest to multiple targets
  result <- result %>%
    dplyr::distinct(dplyr::across(-target_year), .keep_all = TRUE)

  return(result)
}

# The columns that identify a series for circa, latest and mrv, besides iso3:
# the dimensions, as Stata's _unicef_circa_key and Python's _CIRCA_KEY. A list
# of what to keep, not of what to leave out: the attribute columns differ by
# dataflow and by observation.
.series_key_dims <- c("indicator", "sex", "age", "wealth_quintile", "residence",
                      "maternal_edu_lvl", "disability_status", "education_level",
                      "ethnic_group", "head_of_house", "reporting_lvl", "freq_coll",
                      "geo_type", "unit")

# iso3 and every dimension column of df: what one series shares. The same
# key for circa, latest and mrv, in R, Python and Stata (#274). extra adds
# the served dataflows' dimensions (.dataflow_dimensions).
.series_key <- function(df, extra = character(0)) {
  c("iso3", intersect(unique(c(.series_key_dims, extra)), names(df)))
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
#' @param cache Logical; if TRUE, memoises results.
#' @param detail "data" (default) or "structure" for metadata.
#' @param version Optional SDMX version; if NULL, auto-detected.
#' @param labels Label format for SDMX requests: "id" (codes only, default),
#'   "name" (labels only), or "both" (codes and labels).
#' @param metadata Metadata detail level: "light" (default) or "full".
#' @param format Output format: "long" (default), "wide" (years as columns),
#'   "wide_indicators" (indicators as columns), or wide by dimension:
#'   "wide_sex", "wide_age", "wide_wealth", "wide_residence", "wide_maternal_edu".
#' @param pivot Character vector of column(s) to pivot to wide format.
#'   Alternative to format parameter for custom pivoting.
#' @param latest Logical; if TRUE, keep only the most recent non-missing value
#'   of each series: a country, an indicator and its dimension values
#'   (\code{sex = "ALL"} keeps one row per sex). The year may differ by
#'   series. Useful for cross-sectional analysis.
#' @param circa Logical; if TRUE, for each specified year find the closest available
#'   data point. When exact years aren't available, returns observations with periods
#'   closest to the requested year(s). Different countries may have different actual
#'   years. Only applies when specific years are requested.
#' @param add_metadata Character vector of metadata to add. Country-level
#'   options come offline from the shipped country-aggregates store
#'   (Country-and-Region-Metadata ETL; `NA` on aggregate rows): "region"
#'   (UNICEF reporting region, top level; alias "reporting_region"),
#'   "programme_region" (UNICEF regional office), "income_group" (current World
#'   Bank income level), "continent" (six continents from UNSD M49),
#'   "wb_region", "who_region", and the logical flags "sids", "ldc", "lldc".
#'   Each classification key adds its label column and a `<key>_code`
#'   companion (`region_code` = "UNICEF_SSA", `income_group_code` = "WB_LMI").
#'   Indicator-level options: "indicator_name", "indicator_category". Also accepts RDM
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
#'   for \code{latest} (Most Recent Values).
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
#'   An indicator that no dataflow serves is an error of class
#'   \code{unicef_not_found} (Python: \code{SDMXNotFoundError}; Stata:
#'   r(677)). An indicator that is served, but not for the requested
#'   countries or disaggregation values, gives 0 rows with
#'   \code{attr(x, "query_status")} \code{"country_not_found"} or
#'   \code{"filtered_to_empty"}, and a warning; \code{"country_unknown"}
#'   when none of the requested codes is in the shipped country list (an
#'   unknown code among known ones is named in a warning and still
#'   requested). Country codes match in any case.
#'   Attribute \code{retrieved_at} holds the UTC time the data came back
#'   (ISO 8601, e.g. \code{"2026-12-02T21:48:13Z"}).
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
    cache         = FALSE,
    detail        = c("data", "structure"),
    version       = NULL,
    labels        = "id",
    metadata      = "light",
    # NEW: Post-production options
    format        = c("long", "wide", "wide_indicators", "wide_attributes", "wide_sex", "wide_age", "wide_wealth", "wide_residence", "wide_maternal_edu"),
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
  # Every year is asked for with circa, as in Python and Stata: it needs the
  # years around the target to find the nearest. Asked for 2016 alone, the
  # API answered 404 and the result was year_not_found, naming the nearest
  # year without returning it.
  fetch_start <- if (isTRUE(circa) || isTRUE(diagnose)) NULL else start_year
  fetch_end   <- if (isTRUE(circa) || isTRUE(diagnose)) NULL else end_year

  format <- match.arg(format)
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

  # Auto-adjust filters for wide formats
  if (format == "wide_sex") sex <- "ALL"
  if (format == "wide_age") age <- "ALL"
  if (format == "wide_wealth") wealth <- "ALL"
  if (format == "wide_residence") residence <- "ALL"
  if (format == "wide_maternal_edu") maternal_edu <- "ALL"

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
    result <- purrr::map_dfr(dataflow, function(df_id) {
      fetcher(
        indicator = indicator,
        dataflow = df_id,
        countries = countries,
        start_year = if (isTRUE(circa)) NULL else start_year,
        end_year = if (isTRUE(circa)) NULL else end_year,
        max_retries = max_retries,
        version = version,
        verbose = FALSE,
        fallback_dataflows = fallback_dataflows
      )
    })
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
      fallback_dataflows = fallback_dataflows
    )
  }
  # When the data came back, in UTC: attached as attr(x, "retrieved_at") so a
  # caller can cite it (Python: attrs['retrieved_at']; Stata stamps
  # char _dta[unicefdata_timestamp], in the local clock).
  retrieved_at <- format(Sys.time(), tz = "UTC", "%Y-%m-%dT%H:%M:%SZ")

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
        fallback_dataflows = fallback_dataflows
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
      if (!raw && format == "long") empty <- .empty_long_result(empty, simplify)
      return(empty)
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
          if (!raw && format == "long") empty <- .empty_long_result(empty, simplify)
          return(empty)
        }
      }
    }

    # Data returned successfully
    attr(result, "query_status") <- "ok"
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
      # The core columns, not none or the API's raw names (#237).
      if (!raw && format == "long") result <- .empty_long_result(result, simplify)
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
  ind_code <- if (!is.null(indicator) && length(indicator) == 1) indicator else NULL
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
  inds_served <- if ("INDICATOR" %in% names(result)) unique(stats::na.omit(result$INDICATOR)) else character(0)
  if (length(inds_served) > 1) {
    pieces <- lapply(inds_served, function(ind) {
      one <- result[!is.na(result$INDICATOR) & result$INDICATOR == ind, , drop = FALSE]
      flow <- if (!is.null(flow_by_ind) && ind %in% names(flow_by_ind)) flow_by_ind[[ind]] else NULL
      select_rows(one, ind, flow)
    })
    result <- dplyr::bind_rows(pieces)
  } else {
    result <- select_rows(result, ind_code, df_code)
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
      "data_source", "ref_period", "country_notes", "time_detail", "current_age"
    )

    # Exclusion list: label columns and metadata annotation columns (not critical)
    # These are lowercase but should still be excluded from metadata="light" mode
    exclude_cols <- c(
      "sex_name", "age_name", "wealth_quintile_name", "residence_name", "maternal_edu_lvl_name",
      "unit_multiplier", "series_footnote", "rank", "coverage_time", "source_link",
      "obs_conf", "obs_footnote", "time_period_method", "data_source_priority",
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
      "data_source", "ref_period", "country_notes", "time_detail", "current_age"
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

  # Filter to specific years if year_list provided (non-contiguous years)
  if (!is.null(year_list) && "period" %in% names(result)) {
    if (circa) {
      # Apply circa: find closest available year for each target
      result <- apply_circa(result, year_list, series_dims)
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

  # Format transformation
  if (format != "long" && "iso3" %in% names(result)) {
    result <- apply_format(result, format, pivot)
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
  if (!is.null(empty_status) && nrow(result) == 0) {
    attr(result, "query_status") <- empty_status
    attr(result, "message") <- sprintf(
      "%s: the data exists, but none of it matches the requested disaggregation values (the warning above lists the values served).",
      paste(indicator, collapse = ", "))
  }
  if (!raw && format == "long" && nrow(result) == 0) result <- .empty_long_result(result, simplify)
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
  key <- .series_key(df, extra)
  df %>%
    dplyr::arrange(dplyr::across(dplyr::all_of(key)), dplyr::desc(period)) %>%
    dplyr::group_by(dplyr::across(dplyr::all_of(key))) %>%
    dplyr::slice_head(n = n) %>%
    dplyr::ungroup()
}


#' Apply latest value filter
#'
#' Keeps the latest non-missing observation of each series, as for mrv
#' (#274): one row per series; on two rows with the latest period, the
#' first. It kept every row of the country and indicator's latest year, so
#' with sex = "ALL" a sex whose data stopped a year earlier was lost.
#' @keywords internal
apply_latest <- function(df, extra = character(0)) {
  if ("value" %in% names(df)) {
    df <- df %>% dplyr::filter(!is.na(value))
  }
  key <- .series_key(df, extra)
  df %>%
    dplyr::group_by(dplyr::across(dplyr::all_of(key))) %>%
    dplyr::slice_max(period, n = 1, with_ties = FALSE) %>%
    dplyr::ungroup()
}


#' Apply format transformation
#' @keywords internal
apply_format <- function(df, format, pivot = NULL) {
  if (format == "wide") {
    # Years as columns (time-series format) - aligned with Stata behavior
    message("Note: format='wide' returns years as columns (time-series format).")
    message("      Other options: 'wide_indicators' (indicators as columns),")
    message("                     'wide_attributes' with pivot= (disaggregation as columns)")

    # Countries as rows, years as columns
    n_indicators <- dplyr::n_distinct(df$indicator)
    if (n_indicators > 1) {
      message("Warning: 'wide' format with multiple indicators may produce complex output.")
      message("         Consider using 'wide_indicators' format instead.")
    }

    # Identify columns to keep as index
    id_cols <- c("iso3")
    if ("country" %in% names(df)) id_cols <- c(id_cols, "country")
    for (col in .COUNTRY_META_COLS) {
      if (col %in% names(df)) id_cols <- c(id_cols, col)
    }
    if (n_indicators > 1 && "indicator" %in% names(df)) {
      id_cols <- c(id_cols, "indicator")
    }

    df %>%
      tidyr::pivot_wider(
        id_cols = dplyr::all_of(id_cols),
        names_from = period,
        values_from = value,
        names_prefix = "y"
      )

  } else if (format == "wide_indicators") {
    # Years as rows, indicators as columns
    n_indicators <- dplyr::n_distinct(df$indicator)
    if (n_indicators == 1) {
      message("Warning: 'wide_indicators' format is designed for multiple indicators.")
      return(df)
    }

    # Identify columns to keep as index
    id_cols <- c("iso3", "period")
    if ("country" %in% names(df)) id_cols <- c(id_cols[1], "country", id_cols[2])
    for (col in .COUNTRY_META_COLS) {
      if (col %in% names(df)) id_cols <- c(id_cols, col)
    }

    df %>%
      tidyr::pivot_wider(
        id_cols = dplyr::all_of(id_cols),
        names_from = indicator,
        values_from = value
      )

  } else if (format == "wide_attributes") {
    # Disaggregation dimension becomes columns
    # Valid pivot dimensions: sex, age, wealth_quintile, residence, maternal_edu_lvl
    valid_pivots <- c("sex", "age", "wealth_quintile", "residence", "maternal_edu_lvl")

    if (is.null(pivot)) {
      message("Error: 'wide_attributes' requires pivot= parameter.")
      message(sprintf("       Valid options: %s", paste(valid_pivots, collapse = ", ")))
      return(df)
    }

    # Handle compound pivot (vector of dimensions)
    pivot_cols <- if (is.character(pivot)) pivot else as.character(pivot)

    # Validate pivot columns
    for (p in pivot_cols) {
      if (!p %in% valid_pivots) {
        message(sprintf("Warning: '%s' is not a standard disaggregation dimension.", p))
        message(sprintf("         Valid options: %s", paste(valid_pivots, collapse = ", ")))
      }
      if (!p %in% names(df)) {
        message(sprintf("Error: Column '%s' not found in data. Cannot pivot.", p))
        return(df)
      }
    }

    # Identify columns to keep as index
    id_cols <- c("iso3", "period")
    if ("country" %in% names(df)) id_cols <- c(id_cols[1], "country", id_cols[2])
    if ("indicator" %in% names(df)) id_cols <- c(id_cols, "indicator")
    for (col in .COUNTRY_META_COLS) {
      if (col %in% names(df)) id_cols <- c(id_cols, col)
    }
    # Add non-pivot disaggregation dimensions to index
    for (dim in valid_pivots) {
      if (dim %in% names(df) && !dim %in% pivot_cols) {
        id_cols <- c(id_cols, dim)
      }
    }

    df %>%
      tidyr::pivot_wider(
        id_cols = dplyr::all_of(id_cols),
        names_from = dplyr::all_of(pivot_cols),
        values_from = value,
        names_prefix = "value_"
      )

  } else if (format %in% c("wide_sex", "wide_age", "wide_wealth", "wide_residence", "wide_maternal_edu")) {
    # DEPRECATED: Use wide_attributes with pivot= instead
    message(sprintf("Note: format='%s' is deprecated. Use format='wide_attributes', pivot='...' instead.", format))

    # Map format to column name
    pivot_col <- switch(format,
      "wide_sex" = "sex",
      "wide_age" = "age",
      "wide_wealth" = "wealth_quintile",
      "wide_residence" = "residence",
      "wide_maternal_edu" = "maternal_edu_lvl"
    )

    if (!pivot_col %in% names(df)) {
      warning(sprintf("Column '%s' not found in data. Cannot pivot.", pivot_col))
      return(df)
    }

    # Identify columns to keep as index (same as wide_indicators)
    id_cols <- c("iso3", "period")
    if ("country" %in% names(df)) id_cols <- c(id_cols[1], "country", id_cols[2])
    for (col in .COUNTRY_META_COLS) {
      if (col %in% names(df)) id_cols <- c(id_cols, col)
    }

    df %>%
      tidyr::pivot_wider(
        id_cols = dplyr::all_of(id_cols),
        names_from = c("indicator", pivot_col),
        values_from = value,
        names_sep = "_"
      )

  } else {
    df
  }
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

