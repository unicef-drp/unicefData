# =============================================================================
# aggregates.R - Country aggregates (offline, from the shipped store)
# =============================================================================
#
# `_unicefdata_country_aggregates.yaml` is produced at sync time by the Python
# `crm_client` from UNICEF DAPM's Country-and-Region-Metadata ETL and ships in
# inst/metadata/current/, so everything here works without a network call.
#
# Public surface (R names; the Python names are exported as aliases):
#   unicefCountryAggregates(iso3, agency, type, code)  -> long membership table
#   unicefAggregateMembers(code)                        -> member ISO3 codes
#   unicefListAggregates(agency, type)                  -> one row per aggregate
#
# Internal maps (ISO3 -> label) drive `add_metadata` in unicefData() and the
# `geo_type` tagging in unicef_core.R.
# =============================================================================

.AGGREGATES_ENV <- new.env(parent = emptyenv())
.FILE_COUNTRY_AGGREGATES <- "_unicefdata_country_aggregates.yaml"
.ENV_COUNTRY_AGGREGATES <- "UNICEFDATA_COUNTRY_AGGREGATES"

# aggregate_type_id values behind each enrichment column
.TYPE_REPORTING_REGION <- "UNICEF_REP_REG_GLOBAL"
.TYPE_PROGRAMME_REGION <- "UNICEF_PROG_REG_GLOBAL"
.TYPE_WB_INCOME <- "WB_INCOME"
.TYPE_WB_REGION <- "WB_REG_GLOBAL"
.TYPE_WHO_REGION <- "WHO_REG_GLOBAL"
.TYPE_UNSD <- "UNSDG_REGION_GLOBAL"

# UNSD M49 codes that keep the legacy six-continent labels: the ETL's
# continental hierarchy stops at "Americas", so North/South America are
# recomposed from the M49 sub-regions.
.CONTINENT_TOP <- c(UNSDG_AFRICA = "Africa", UNSDG_ASIA = "Asia",
                    UNSDG_EUROPE = "Europe", UNSDG_OCEANIA = "Oceania")
.CONTINENT_NORTH_AMERICA <- c("UNSDG_NORTHERNAMR", "UNSDG_CENTRALAMR", "UNSDG_CARIBBEAN")
.CONTINENT_SOUTH_AMERICA <- c("UNSDG_SOUTHAMR")

#' Country-level `add_metadata` columns, in output order
#'
#' Every classification key yields its label column and a `<key>_code`
#' companion holding the aggregate code (`region_code` = `UNICEF_SSA`,
#' `income_group_code` = `WB_LMI`, ...). `continent` is recomposed from several
#' M49 regions and has no single code; the flags are logical.
#' @keywords internal
.COUNTRY_META_COLS <- c("region", "region_code",
                        "reporting_region", "reporting_region_code",
                        "programme_region", "programme_region_code",
                        "income_group", "income_group_code",
                        "continent",
                        "wb_region", "wb_region_code",
                        "who_region", "who_region_code",
                        "sids", "ldc", "lldc")

# -----------------------------------------------------------------------------
# Loading
# -----------------------------------------------------------------------------

.country_aggregates_candidates <- function(path = NULL) {
  cands <- character(0)
  env <- Sys.getenv(.ENV_COUNTRY_AGGREGATES, unset = "")
  if (nzchar(env)) cands <- c(cands, env)
  if (!is.null(path) && nzchar(path)) cands <- c(cands, path)
  cands <- c(
    cands,
    # dev checkout: r/inst/metadata/current (cwd = r/) and the shared trees
    file.path(getwd(), "inst", "metadata", "current", .FILE_COUNTRY_AGGREGATES),
    file.path(getwd(), "metadata", "current", .FILE_COUNTRY_AGGREGATES),
    file.path(getwd(), "stata", "src", "_", .FILE_COUNTRY_AGGREGATES),
    # the other dev location .get_metadata_dir() writes to (cwd = r/tests, ...)
    file.path(getwd(), "..", "inst", "metadata", "current", .FILE_COUNTRY_AGGREGATES),
    # the user cache sync_country_aggregates() writes to for an installed
    # package (.get_metadata_dir()); ahead of the bundled copy so a refresh
    # actually takes effect - unless the bundled store is newer, which
    # .find_country_aggregates() checks by _metadata synced_at
    file.path(.user_metadata_cache_dir(), .FILE_COUNTRY_AGGREGATES),
    # installed package (inst/ is stripped at install time)
    system.file("metadata", "current", .FILE_COUNTRY_AGGREGATES,
                package = "unicefData", mustWork = FALSE)
  )
  cands[nzchar(cands)]
}

#' The per-user metadata cache (no side effects; .get_metadata_dir() creates it)
#' @keywords internal
.user_metadata_cache_dir <- function() {
  file.path(tools::R_user_dir("unicefData", "cache"), "metadata", "current")
}

#' Locate the shipped country-aggregates store
#' @return Path, or `NULL` when no copy can be found.
#' @keywords internal
.find_country_aggregates <- function(path = NULL) {
  cache <- file.path(.user_metadata_cache_dir(), .FILE_COUNTRY_AGGREGATES)
  bundled <- system.file("metadata", "current", .FILE_COUNTRY_AGGREGATES,
                         package = "unicefData", mustWork = FALSE)
  for (cand in .country_aggregates_candidates(path)) {
    if (!file.exists(cand)) next
    # The user cache outranks the bundled copy only while it is at least as
    # new: a cache left by an earlier sync_country_aggregates() must not hide
    # a newer store shipped with a later release.
    if (identical(cand, cache) && nzchar(bundled) && file.exists(bundled) &&
        .store_is_newer(bundled, than = cache)) {
      return(bundled)
    }
    return(cand)
  }
  NULL
}

#' The `_metadata` synced_at stamp of a store file, as POSIXct (NA if absent)
#'
#' Reads only the header lines, not the whole store.
#' @keywords internal
.store_synced_at <- function(path) {
  head <- tryCatch(readLines(path, n = 40L, warn = FALSE, encoding = "UTF-8"),
                   error = function(e) character(0))
  hit <- grep("^  synced_at:", head, value = TRUE)
  if (length(hit) == 0L) return(as.POSIXct(NA))
  v <- gsub("['\"]", "", trimws(sub("^  synced_at:", "", hit[1])))
  as.POSIXct(substr(v, 1L, 19L), format = "%Y-%m-%dT%H:%M:%S", tz = "UTC")
}

#' TRUE when store `path` carries a later synced_at than store `than`
#'
#' An unstamped `than` loses to a stamped `path`; an unstamped `path` never wins.
#' @keywords internal
.store_is_newer <- function(path, than) {
  a <- .store_synced_at(path)
  b <- .store_synced_at(than)
  if (is.na(a)) return(FALSE)
  if (is.na(b)) return(TRUE)
  a > b
}

#' Parsed country-aggregates store (cached)
#'
#' @param path Optional explicit path to a store file.
#' @param refresh Logical. Re-read even when cached.
#' @return A list with `_metadata`, `aggregates` and `countries`.
#' @keywords internal
.load_country_aggregates <- function(path = NULL, refresh = FALSE) {
  resolved <- if (!is.null(path)) path else .find_country_aggregates()
  if (is.null(resolved) || !file.exists(resolved)) {
    stop(sprintf(
      "[unicefData.aggregates] %s not found.\n  Searched:\n    %s\n  Fix: reinstall the package (the store ships with it), run the Python sync `python -m unicefdata.crm_client`, or point %s at a copy.",
      .FILE_COUNTRY_AGGREGATES,
      paste(.country_aggregates_candidates(path), collapse = "\n    "),
      .ENV_COUNTRY_AGGREGATES
    ), call. = FALSE)
  }
  resolved <- normalizePath(resolved, winslash = "/", mustWork = TRUE)
  cached <- .AGGREGATES_ENV$doc
  if (!refresh && !is.null(cached) && identical(.AGGREGATES_ENV$path, resolved)) {
    return(cached)
  }
  doc <- yaml::read_yaml(resolved)
  if (!is.list(doc$aggregates) || !is.list(doc$countries)) {
    stop(sprintf(
      "[unicefData.aggregates] %s is not a country-aggregates store (expected top-level 'aggregates:' and 'countries:' maps).\n  Fix: regenerate it with `python -m unicefdata.crm_client`.",
      resolved
    ), call. = FALSE)
  }
  .AGGREGATES_ENV$path <- resolved
  .AGGREGATES_ENV$doc <- doc
  doc
}

#' Forget the cached store (`clear_unicef_cache()` calls this)
#' @keywords internal
.clear_country_aggregates_cache <- function() {
  .AGGREGATES_ENV$path <- NULL
  .AGGREGATES_ENV$doc <- NULL
  invisible(NULL)
}

.safe_country_aggregates <- function() {
  tryCatch(.load_country_aggregates(), error = function(e) NULL)
}

.split_codes <- function(x) {
  if (is.null(x) || length(x) == 0) return(character(0))
  if (length(x) > 1) return(as.character(x[nzchar(x)]))
  x <- trimws(as.character(x))
  if (!nzchar(x)) return(character(0))
  strsplit(x, "[[:space:]]+")[[1]]
}

.chr <- function(x) if (is.null(x)) "" else as.character(x)

# -----------------------------------------------------------------------------
# Queries
# -----------------------------------------------------------------------------

#' All aggregate codes in the store (for `geo_type` and validation)
#' @return Character vector (empty when the store is unavailable).
#' @keywords internal
.aggregate_codes <- function() {
  doc <- .safe_country_aggregates()
  if (is.null(doc)) return(character(0))
  names(doc$aggregates)
}

#' List the aggregates in the country-aggregates store
#'
#' One row per aggregate (a UNICEF reporting or programme region, a World Bank
#' income level, a WHO region, an UNSD M49 region or list, ...), as published by
#' UNICEF DAPM's Country-and-Region-Metadata ETL and shipped with the package.
#' Works offline.
#'
#' @param agency Optional. Keep one source agency (e.g. `"UNICEF"`,
#'   `"WORLD_BANK"`, `"UNSD"`, `"WHO"`). Case-insensitive.
#' @param type Optional. Keep one aggregate type id (e.g.
#'   `"UNICEF_REP_REG_GLOBAL"`, `"WB_INCOME"`). Case-insensitive.
#' @return A tibble with columns `code`, `agency`, `type`, `type_name`, `name`,
#'   `label`, `parent` (inferred containing aggregate within the same type, or
#'   `""`), `n_members`.
#' @seealso [unicefAggregateMembers()], [unicefCountryAggregates()]
#' @family aggregates
#' @export
#' @examples
#' \dontrun{
#' unicefListAggregates(agency = "UNICEF", type = "UNICEF_REP_REG_GLOBAL")
#' }
unicefListAggregates <- function(agency = NULL, type = NULL) {
  doc <- .load_country_aggregates()
  rows <- lapply(names(doc$aggregates), function(code) {
    a <- doc$aggregates[[code]]
    if (!is.null(agency) && toupper(.chr(a$agency)) != toupper(agency)) return(NULL)
    if (!is.null(type) && toupper(.chr(a$type)) != toupper(type)) return(NULL)
    n <- a$n_members
    if (is.null(n)) n <- length(.split_codes(a$members))
    tibble::tibble(
      code = code, agency = .chr(a$agency), type = .chr(a$type),
      type_name = .chr(a$type_name), name = .chr(a$name), label = .chr(a$label),
      parent = .chr(a$parent), n_members = as.integer(n)
    )
  })
  rows <- rows[!vapply(rows, is.null, logical(1))]
  if (length(rows) == 0) {
    return(tibble::tibble(code = character(), agency = character(), type = character(),
                          type_name = character(), name = character(), label = character(),
                          parent = character(), n_members = integer()))
  }
  dplyr::bind_rows(rows)
}

#' Member countries of one aggregate
#'
#' @param code Aggregate code, e.g. `"UNICEF_LAC"`, `"WB_LMI"`, `"UNSDG_SIDS"`.
#'   Case-insensitive.
#' @return Sorted character vector of ISO3 codes.
#' @seealso [unicefListAggregates()] for every code;
#'   [unicefCountryAggregates()] for the inverse view.
#' @family aggregates
#' @export
#' @examples
#' \dontrun{
#' unicefAggregateMembers("UNICEF_LAC")
#' }
unicefAggregateMembers <- function(code) {
  doc <- .load_country_aggregates()
  key <- trimws(as.character(code))
  if (length(key) != 1) stop("[unicefData.aggregates] `code` must be a single string.", call. = FALSE)
  aggs <- names(doc$aggregates)
  if (!key %in% aggs) {
    hit <- aggs[toupper(aggs) == toupper(key)]
    if (length(hit) == 0) {
      near <- utils::head(sort(aggs[grepl(toupper(key), toupper(aggs), fixed = TRUE)]), 8)
      hint <- if (length(near) && nzchar(key)) sprintf(" Did you mean: %s?", paste(near, collapse = ", ")) else ""
      stop(sprintf(
        "[unicefData.aggregates] unknown aggregate code '%s'.%s\n  Fix: unicefListAggregates() shows every code; filter with agency = / type =.",
        key, hint
      ), call. = FALSE)
    }
    key <- hit[1]
  }
  .split_codes(doc$aggregates[[key]]$members)
}

#' Country-to-aggregate memberships
#'
#' Long table with one row per country x aggregate, from the shipped
#' country-aggregates store (Country-and-Region-Metadata ETL). All filters are
#' optional and combine with AND.
#'
#' @param iso3 Optional ISO3 code(s) to keep (case-insensitive).
#' @param agency Optional source agency or agencies (e.g. `"UNICEF"`;
#'   case-insensitive).
#' @param type Optional aggregate type id(s) (e.g. `"WB_INCOME"`;
#'   case-insensitive).
#' @param code Optional aggregate code(s) (e.g. `"UNICEF_SSA"`;
#'   case-insensitive).
#' @return A tibble with columns `iso3`, `country`, `agency`, `type`,
#'   `type_name`, `code`, `name`, `label`, `parent`.
#' @seealso [unicefAggregateMembers()], [unicefListAggregates()]
#' @family aggregates
#' @export
#' @examples
#' \dontrun{
#' unicefCountryAggregates("BRA")
#' unicefCountryAggregates(c("BRA", "KEN"), agency = "UNICEF")
#' unicefCountryAggregates(code = "UNICEF_SSA")
#' unicefCountryAggregates("KEN", code = c("UNICEF_SSA", "UNICEF_ESA"))
#' }
unicefCountryAggregates <- function(iso3 = NULL, agency = NULL, type = NULL, code = NULL) {
  doc <- .load_country_aggregates()
  # every filter is a set (vector semantics, %in%), never an if() on a vector
  .norm <- function(x) if (is.null(x)) NULL else toupper(trimws(as.character(x)))
  want <- .norm(iso3)
  want_agency <- .norm(agency)
  want_type <- .norm(type)
  want_code <- .norm(code)
  out <- list()
  for (country in names(doc$countries)) {
    if (!is.null(want) && !toupper(country) %in% want) next
    c_entry <- doc$countries[[country]]
    for (agg in .split_codes(c_entry$memberships)) {
      a <- doc$aggregates[[agg]]
      if (is.null(a)) next
      if (!is.null(want_agency) && !toupper(.chr(a$agency)) %in% want_agency) next
      if (!is.null(want_type) && !toupper(.chr(a$type)) %in% want_type) next
      if (!is.null(want_code) && !toupper(agg) %in% want_code) next
      out[[length(out) + 1L]] <- tibble::tibble(
        iso3 = country, country = .chr(c_entry$name), agency = .chr(a$agency),
        type = .chr(a$type), type_name = .chr(a$type_name), code = agg,
        name = .chr(a$name), label = .chr(a$label), parent = .chr(a$parent)
      )
    }
  }
  if (length(out) == 0) {
    return(tibble::tibble(iso3 = character(), country = character(), agency = character(),
                          type = character(), type_name = character(), code = character(),
                          name = character(), label = character(), parent = character()))
  }
  dplyr::bind_rows(out)
}

# -----------------------------------------------------------------------------
# Enrichment maps (named vectors ISO3 -> label); empty when the store is missing
# -----------------------------------------------------------------------------

#' ISO3 -> label for the aggregates of one type
#'
#' `top_level_only` keeps aggregates with no inferred parent, which makes the
#' map single-valued for nested taxonomies (UNICEF reporting regions nest
#' ESA/WCA under SSA and EECA/WE under ECA).
#' @keywords internal
.membership_map <- function(type, top_level_only = TRUE, type_name_contains = NULL,
                            codes = NULL, labels = NULL, value = c("label", "code")) {
  value <- match.arg(value)
  doc <- .safe_country_aggregates()
  if (is.null(doc)) return(character(0))
  out <- character(0)
  wanted <- if (is.null(codes)) NULL else toupper(codes)
  for (code in names(doc$aggregates)) {
    a <- doc$aggregates[[code]]
    if (toupper(.chr(a$type)) != toupper(type)) next
    if (!is.null(type_name_contains) &&
        !grepl(tolower(type_name_contains), tolower(.chr(a$type_name)), fixed = TRUE)) next
    if (!is.null(wanted) && !toupper(code) %in% wanted) next
    if (is.null(wanted) && top_level_only && nzchar(.chr(a$parent))) next
    if (value == "code") {
      label <- code
    } else {
      label <- if (!is.null(labels) && !is.null(labels[[code]])) labels[[code]] else .chr(a$label)
      if (!nzchar(label)) label <- .chr(a$name)
      if (!nzchar(label)) label <- code
    }
    members <- .split_codes(a$members)
    new <- setdiff(members, names(out))
    if (length(new)) out[new] <- label
  }
  out
}

.reporting_region_map <- function() .membership_map(.TYPE_REPORTING_REGION)
.programme_region_map <- function() .membership_map(.TYPE_PROGRAMME_REGION)
.income_group_map <- function() .membership_map(.TYPE_WB_INCOME)
.wb_region_map <- function() .membership_map(.TYPE_WB_REGION)
.who_region_map <- function() .membership_map(.TYPE_WHO_REGION)

# Code companions: the same single-valued maps with the aggregate code as value
.reporting_region_code_map <- function() .membership_map(.TYPE_REPORTING_REGION, value = "code")
.programme_region_code_map <- function() .membership_map(.TYPE_PROGRAMME_REGION, value = "code")
.income_group_code_map <- function() .membership_map(.TYPE_WB_INCOME, value = "code")
.wb_region_code_map <- function() .membership_map(.TYPE_WB_REGION, value = "code")
.who_region_code_map <- function() .membership_map(.TYPE_WHO_REGION, value = "code")

.continent_map <- function() {
  doc <- .safe_country_aggregates()
  if (is.null(doc)) return(character(0))
  out <- character(0)
  add <- function(code, label) {
    a <- doc$aggregates[[code]]
    if (is.null(a)) return(invisible(NULL))
    new <- setdiff(.split_codes(a$members), names(out))
    if (length(new)) out[new] <<- label
    invisible(NULL)
  }
  for (code in names(.CONTINENT_TOP)) add(code, .CONTINENT_TOP[[code]])
  for (code in sort(.CONTINENT_NORTH_AMERICA)) add(code, "North America")
  for (code in sort(.CONTINENT_SOUTH_AMERICA)) add(code, "South America")
  out
}

.flag_map <- function(type_name_contains) {
  m <- .membership_map(.TYPE_UNSD, top_level_only = FALSE, type_name_contains = type_name_contains)
  stats::setNames(rep(TRUE, length(m)), names(m))
}
.sids_map <- function() .flag_map("Small Island")
.ldc_map <- function() .flag_map("Least Developed")
.lldc_map <- function() .flag_map("Land Locked")

#' Build the ISO3 -> value maps for the requested country-level columns
#'
#' Data-driven first; the embedded tables (`get_country_regions()` etc.) only
#' fill codes the store lacks.
#' @keywords internal
.country_metadata_maps <- function(metadata_list) {
  with_fallback <- function(primary, fallback) {
    merged <- fallback
    if (length(primary)) merged[names(primary)] <- primary
    merged
  }
  maps <- list()
  if ("region" %in% metadata_list) {
    maps$region <- with_fallback(.reporting_region_map(), get_country_regions())
    maps$region_code <- .reporting_region_code_map()
  }
  if ("reporting_region" %in% metadata_list) {
    maps$reporting_region <- .reporting_region_map()
    maps$reporting_region_code <- .reporting_region_code_map()
  }
  if ("programme_region" %in% metadata_list) {
    maps$programme_region <- .programme_region_map()
    maps$programme_region_code <- .programme_region_code_map()
  }
  if ("income_group" %in% metadata_list) {
    maps$income_group <- with_fallback(.income_group_map(), get_income_groups())
    maps$income_group_code <- .income_group_code_map()
  }
  if ("continent" %in% metadata_list)
    maps$continent <- with_fallback(.continent_map(), get_continents())
  if ("wb_region" %in% metadata_list) {
    maps$wb_region <- .wb_region_map()
    maps$wb_region_code <- .wb_region_code_map()
  }
  if ("who_region" %in% metadata_list) {
    maps$who_region <- .who_region_map()
    maps$who_region_code <- .who_region_code_map()
  }
  if ("sids" %in% metadata_list) maps$sids <- .sids_map()
  if ("ldc" %in% metadata_list) maps$ldc <- .ldc_map()
  if ("lldc" %in% metadata_list) maps$lldc <- .lldc_map()
  maps
}

# -----------------------------------------------------------------------------
# Refresh (the R twin of Python's sync_country_aggregates())
# -----------------------------------------------------------------------------

#' Re-fetch the shipped country-aggregates store
#'
#' The store is *built* by the Python sync (`python -m unicefdata.crm_client`),
#' which pulls UNICEF DAPM's Country-and-Region-Metadata ETL. R does not rebuild
#' it; like [sync_rdm()], it re-fetches the store the package ships, from a
#' checkout or from the canonical raw GitHub tree, so an installed package can
#' pick up a newer vintage without reinstalling.
#'
#' The fetched file is parsed and checked (top-level `aggregates:` and
#' `countries:` maps, at least one aggregate, every record complete, and
#' counts equal to the totals declared in `_metadata`) *before* it replaces the
#' current copy, so a truncated download or an HTML error page never overwrites a good
#' store. The in-memory cache is cleared so the next call reads the new file.
#'
#' @param from Source: a local directory holding the store (e.g. a checkout's
#'   `stata/src/_`), a path to the file itself, or a base URL. Default: the
#'   canonical raw GitHub tree.
#' @param output_dir Destination directory (default: the package metadata dir).
#' @param verbose Print progress (default TRUE).
#' @return (invisibly) a list with `path`, `source`, `total_aggregates`,
#'   `total_countries`, `synced_at`, `previous_aggregates` (count in the
#'   replaced copy, `NA` if there was none or it was invalid), and `active`
#'   (`FALSE`, with a warning, when another copy takes precedence over the one
#'   written, e.g. `UNICEFDATA_COUNTRY_AGGREGATES`, or a newer bundled store,
#'   which then remains in use). Stops, leaving the current
#'   copy untouched, when the fetched file is invalid or cannot be written.
#' @seealso [sync_rdm()], [unicefListAggregates()]
#' @family aggregates
#' @export
#' @examples
#' \dontrun{
#' sync_country_aggregates()
#' sync_country_aggregates(from = "path/to/unicefData/stata/src/_")
#' }
sync_country_aggregates <- function(from = NULL, output_dir = NULL, verbose = TRUE) {
  if (is.null(output_dir)) output_dir <- .get_metadata_dir()
  if (is.null(from)) {
    from <- "https://raw.githubusercontent.com/unicef-drp/unicefData/main/stata/src/_"
  }
  f <- .FILE_COUNTRY_AGGREGATES

  remote_source <- grepl("^https?://", from)
  local_file <- !remote_source && file.exists(from) && !dir.exists(from)
  local_dir <- !remote_source && dir.exists(from)
  if (!remote_source && !local_file && !local_dir) {
    stop(sprintf(
      "sync_country_aggregates: from = '%s' is neither an existing file or directory nor an http(s) URL",
      from
    ), call. = FALSE)
  }
  if (verbose) {
    message(sprintf("Refreshing the country-aggregates store from %s source: %s",
                    if (remote_source) "remote" else "local", from))
  }
  if (!dir.exists(output_dir)) dir.create(output_dir, recursive = TRUE, showWarnings = FALSE)
  if (!dir.exists(output_dir)) {
    stop(sprintf("sync_country_aggregates: could not create the output directory %s",
                 output_dir), call. = FALSE)
  }

  # 1. Fetch into a temporary file
  tmp <- tempfile(fileext = ".yaml")
  on.exit(unlink(tmp), add = TRUE)
  if (remote_source) {
    url <- paste0(sub("/+$", "", from), "/", f)
    ok <- tryCatch({
      resp <- httr::GET(url, httr::user_agent(paste0("unicefData-R/", utils::packageVersion("unicefData"))), httr::timeout(120))
      if (httr::status_code(resp) == 200) {
        body <- httr::content(resp, as = "raw")
        if (length(body) > 0) { writeBin(body, tmp); TRUE } else FALSE
      } else FALSE
    }, error = function(e) FALSE)
    if (!ok) {
      stop(sprintf(
        "sync_country_aggregates: could not fetch %s - check the connection, or pass from = <path-to>/stata/src/_",
        url
      ), call. = FALSE)
    }
  } else {
    src <- if (local_file) from else file.path(from, f)
    if (!file.exists(src)) {
      stop(sprintf("sync_country_aggregates: %s not found", src), call. = FALSE)
    }
    if (!isTRUE(file.copy(src, tmp, overwrite = TRUE))) {
      stop(sprintf("sync_country_aggregates: could not read %s", src), call. = FALSE)
    }
  }

  # 2. Validate before replacing anything
  # Guard the root type first: an HTML error page parses as a character
  # scalar, and `$` on an atomic vector is an error, not NULL.
  doc <- tryCatch(yaml::read_yaml(tmp), error = function(e) NULL)
  if (!is.list(doc) || !is.list(doc$aggregates) || !is.list(doc$countries) ||
      length(doc$aggregates) == 0) {
    stop(sprintf(
      "sync_country_aggregates: the fetched file is not a country-aggregates store (expected non-empty 'aggregates:' and 'countries:' maps); the current copy in %s was left untouched",
      output_dir
    ), call. = FALSE)
  }
  # Completeness (same rule as Stata sync(aggregates)): a store cut off
  # mid-file still parses with both maps. Every record must carry its
  # members/memberships, and the counts must equal the declared totals.
  meta0 <- doc[["_metadata"]]
  declared <- function(k) {
    v <- if (is.list(meta0)) meta0[[k]] else NULL
    if (length(v) == 1L) suppressWarnings(as.integer(v)) else NA_integer_
  }
  n_codes <- function(x) length(.split_codes(if (is.null(x)) "" else as.character(x)))
  incomplete <-
    sum(!vapply(doc$aggregates, function(a) is.list(a) && !is.null(a$members), logical(1))) +
    sum(!vapply(doc$countries, function(c) is.list(c) && !is.null(c$memberships), logical(1)))
  d_agg <- declared("total_aggregates")
  d_ctry <- declared("total_countries")
  d_mem <- declared("total_memberships")
  why <- if (incomplete > 0) {
    sprintf("%d record(s) lack their members/memberships", incomplete)
  } else if (anyNA(c(d_agg, d_ctry, d_mem))) {
    "_metadata does not declare total_aggregates, total_countries and total_memberships"
  } else if (length(doc$aggregates) != d_agg || length(doc$countries) != d_ctry) {
    sprintf("parsed %d aggregates and %d countries; _metadata declares %d and %d",
            length(doc$aggregates), length(doc$countries), d_agg, d_ctry)
  } else {
    n_mem <- sum(vapply(doc$countries, function(c) n_codes(c$memberships), integer(1)))
    n_mbr <- sum(vapply(doc$aggregates, function(a) n_codes(a$members), integer(1)))
    if (n_mem != d_mem || n_mbr != d_mem) {
      sprintf("parsed %d country memberships and %d aggregate members; _metadata declares %d",
              n_mem, n_mbr, d_mem)
    } else NULL
  }
  if (!is.null(why)) {
    stop(sprintf(
      "sync_country_aggregates: the fetched store is incomplete (%s); the current copy in %s was left untouched",
      why, output_dir
    ), call. = FALSE)
  }

  # 3. Replace, and drop the cache
  dest <- file.path(output_dir, f)
  previous <- NA_integer_
  if (file.exists(dest)) {
    # an invalid current copy (any root type) leaves previous = NA and is
    # repaired by the valid incoming store
    old <- tryCatch(yaml::read_yaml(dest), error = function(e) NULL)
    if (is.list(old) && is.list(old$aggregates)) previous <- length(old$aggregates)
  }
  if (!isTRUE(file.copy(tmp, dest, overwrite = TRUE))) {
    stop(sprintf(
      "sync_country_aggregates: could not write %s (is the directory writable?); nothing was installed",
      dest
    ), call. = FALSE)
  }
  .clear_country_aggregates_cache()
  .METADATA_ENV$region_codes <- .load_region_codes_yaml()

  # Say so when another copy takes precedence over the one just written
  # (UNICEFDATA_COUNTRY_AGGREGATES, or a checkout tree under the working
  # directory): the refresh is installed but not what the package reads.
  active <- .find_country_aggregates()
  shadowed <- !is.null(active) &&
    normalizePath(active, winslash = "/", mustWork = FALSE) !=
      normalizePath(dest, winslash = "/", mustWork = FALSE)
  bundled <- system.file("metadata", "current", .FILE_COUNTRY_AGGREGATES,
                         package = "unicefData", mustWork = FALSE)
  .np <- function(x) normalizePath(x, winslash = "/", mustWork = FALSE)
  cache <- file.path(.user_metadata_cache_dir(), .FILE_COUNTRY_AGGREGATES)
  if (shadowed && nzchar(bundled) && .np(active) == .np(bundled) &&
      .np(dest) == .np(cache)) {
    # the store just written to the user cache is older than the one this
    # release ships, so the resolver keeps the bundled copy
    warning(sprintf(
      "sync_country_aggregates: wrote %s (synced %s), but the bundled store %s is newer (synced %s) and remains in use",
      dest, format(.store_synced_at(dest), "%Y-%m-%dT%H:%M:%SZ"),
      bundled, format(.store_synced_at(bundled), "%Y-%m-%dT%H:%M:%SZ")
    ), call. = FALSE)
  } else if (shadowed) {
    warning(sprintf(
      "sync_country_aggregates: wrote %s, but the package reads %s, which takes precedence (unset %s or change the working directory to use the refreshed store)",
      dest, active, .ENV_COUNTRY_AGGREGATES
    ), call. = FALSE)
  }

  meta <- doc[["_metadata"]]
  res <- list(
    path = dest,
    source = from,
    total_aggregates = length(doc$aggregates),
    total_countries = length(doc$countries),
    synced_at = if (is.null(meta$synced_at)) NA_character_ else as.character(meta$synced_at),
    previous_aggregates = previous,
    active = !shadowed
  )
  if (verbose) {
    message(sprintf("  OK %s - %d aggregates, %d countries (synced %s)%s",
                    f, res$total_aggregates, res$total_countries, res$synced_at,
                    if (!is.na(previous) && previous > res$total_aggregates)
                      sprintf(" - WARNING: fewer aggregates than before (%d)", previous) else ""))
  }
  invisible(res)
}

# -----------------------------------------------------------------------------
# Python-named aliases (cross-language parity: same call, same result)
# -----------------------------------------------------------------------------

#' @rdname unicefCountryAggregates
#' @export
country_aggregates <- unicefCountryAggregates

#' @rdname unicefAggregateMembers
#' @export
aggregate_members <- unicefAggregateMembers

#' @rdname unicefListAggregates
#' @export
list_aggregates <- unicefListAggregates
