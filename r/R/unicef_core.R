# =============================================================================
# unicef_core.R - Core data fetching with intelligent fallback logic
# =============================================================================
#
# PURPOSE:
#   Low-level data fetching engine for UNICEF SDMX API. Handles HTTP requests,
#   dataflow detection, fallback logic, and data cleaning. Called by the
#   user-facing unicefData.R module.
#
# STRUCTURE:
#   1. Imports & Setup - Package dependencies and environment
#   2. YAML Loaders - Metadata, fallback sequences, region codes
#   3. HTTP Helpers - SDMX fetch with retry and 404 handling
#   4. Dataflow Detection - Auto-detect and fallback logic
#   5. Data Fetching - Raw API calls with pagination
#   6. Data Cleaning - Column standardization
#   7. Data Filtering - Disaggregation filtering
#   8. Schema Validation - Structure verification
#
# Version: 1.6.1 (2026-01-12) - Unified fallback architecture
# Author: João Pedro Azevedo (UNICEF)
# License: MIT
# =============================================================================


# =============================================================================
# #### 1. Imports & Setup ####
# =============================================================================

# Lazy-load fallback sequences at first use (not at module init) to respect working directory
.FALLBACK_ENV <- new.env(parent = emptyenv())

# Mutable metadata cache - avoids locked namespace bindings (no unlockBinding needed)
.METADATA_ENV <- new.env(parent = emptyenv())

#' @import dplyr
#' @importFrom magrittr %>%
#' @importFrom stats na.omit setNames
#' @importFrom utils capture.output head write.csv
NULL

# Guards for standalone sourcing only (skipped when loaded as a package)
if (!isNamespace(topenv(environment()))) {
  if (!requireNamespace("magrittr", quietly = TRUE)) stop("Package 'magrittr' required")
  if (!requireNamespace("dplyr", quietly = TRUE)) stop("Package 'dplyr' required")
  if (!requireNamespace("httr", quietly = TRUE)) stop("Package 'httr' required")
  if (!requireNamespace("readr", quietly = TRUE)) stop("Package 'readr' required")
  if (!requireNamespace("yaml", quietly = TRUE)) stop("Package 'yaml' required")
  `%>%` <- magrittr::`%>%`
}


#' Check if an error is an HTTP 404 response
#'
#' @param e An error condition object
#' @return TRUE if the error represents a 404 Not Found, FALSE otherwise
#' @keywords internal
.is_http_404 <- function(e) {
  if (inherits(e, "sdmx_404")) return(TRUE)
  if (inherits(e, "http_404")) return(TRUE)

  resp <- tryCatch(e$response, error = function(x) NULL)
  if (!is.null(resp) && inherits(resp, "response")) {
    return(httr::status_code(resp) == 404)
  }

  FALSE
}

# =============================================================================
# #### 2. YAML Loaders ####
# =============================================================================

#' Load comprehensive indicators metadata from canonical YAML file
#'
#' Enables direct dataflow lookup by indicator code instead of using prefix-based 
#' fallback sequences. Much faster (O(1) vs trying multiple dataflows).
#'
#' @return List with indicators metadata (indicator code -> dataflow mapping, etc.)
#' @keywords internal
.load_indicators_metadata_yaml <- function() {
  candidates <- c(
    # Workspace root (where user is editing) - inst/metadata/current/ in dev repo
    file.path(getwd(), 'inst', 'metadata', 'current', '_unicefdata_indicators_metadata.yaml'),
    # Stata src folder (canonical source in private -dev repo)
    file.path(getwd(), 'stata', 'src', '__unicefdata_indicators_metadata.yaml'),
    # Package bundled location (inst/ is stripped at install time)
    system.file('metadata', 'current', '_unicefdata_indicators_metadata.yaml', package = 'unicefData', mustWork = FALSE)
  )
  
  for (candidate in candidates) {
    if (file.exists(candidate)) {
      tryCatch({
        yaml_data <- yaml::read_yaml(candidate)
        if (!is.null(yaml_data$indicators)) {
          if (grepl('workspace|stata', candidate)) {
            message(sprintf("Loaded comprehensive indicators metadata from: %s", candidate))
          }
          return(yaml_data$indicators)
        }
      }, error = function(e) {
        warning(sprintf("Error loading YAML from %s: %s. Trying next location...", candidate, e$message))
      })
    }
  }
  
  # No metadata file found - will fall back to prefix-based logic
  message("No comprehensive indicators metadata found. Will use prefix-based fallback sequences.")
  return(NULL)
}

#' Load fallback dataflow sequences from canonical YAML (shared with Python/Stata)
#'
#' Reads _dataflow_fallback_sequences.yaml from the workspace root or package metadata.
#' This ensures all languages (Stata, Python, R) use identical dataflow resolution logic.
#'
#' @return List with fallback sequences by indicator prefix
#' @keywords internal
.load_fallback_sequences_yaml <- function() {
  # Priority 1: Check workspace root (where user has latest YAML)
  candidates <- c(
    # Workspace root (where user is editing) - inst/metadata/current/ in dev repo
    file.path(getwd(), 'inst', 'metadata', 'current', '_dataflow_fallback_sequences.yaml'),
    # Python metadata folder (cross-platform metadata source)
    file.path(getwd(), 'python', 'metadata', 'current', '_dataflow_fallback_sequences.yaml'),
    # Stata src folder (canonical source in private -dev repo)
    file.path(getwd(), 'stata', 'src', '_', '_dataflow_fallback_sequences.yaml'),
    # Package bundled location (inst/ is stripped at install time)
    system.file('metadata', 'current', '_dataflow_fallback_sequences.yaml', package = 'unicefData', mustWork = FALSE)
  )
  
  for (candidate in candidates) {
    if (file.exists(candidate)) {
      tryCatch({
        yaml_data <- yaml::read_yaml(candidate)
        if (!is.null(yaml_data$fallback_sequences)) {
          if (grepl('workspace|stata', candidate)) {
            message(sprintf("Loaded canonical dataflow fallback sequences from: %s", candidate))
          }
          return(yaml_data$fallback_sequences)
        }
      }, error = function(e) {
        warning(sprintf("Error loading YAML from %s: %s. Trying next location...", candidate, e$message))
      })
    }
  }
  
  # No YAML found - return NULL (will fall back to GLOBAL_DATAFLOW)
  warning("Could not load canonical _dataflow_fallback_sequences.yaml from workspace or package. Will use GLOBAL_DATAFLOW as fallback.")
  NULL
}

#' Get fallback dataflow sequences (lazy loading)
#'
#' Returns cached fallback sequences, loading from YAML on first access.
#' Used for dataflow discovery when indicator is not in primary dataflow.
#'
#' @return Named list of fallback sequences by prefix, or NULL if not available
#' @keywords internal
.get_fallback_sequences <- function() {
  if (!exists("sequences", envir = .FALLBACK_ENV, inherits = FALSE)) {
    assign("sequences", .load_fallback_sequences_yaml(), envir = .FALLBACK_ENV)
  }
  get("sequences", envir = .FALLBACK_ENV, inherits = FALSE)
}
# Load comprehensive indicators metadata at module initialization
.METADATA_ENV$indicators_yaml <- .load_indicators_metadata_yaml()

#' Cached indicators metadata, reloaded lazily after clear_unicef_cache()
#'
#' clear_unicef_cache(reload = FALSE) removes the binding; the next call
#' reloads from YAML, as the clear_unicef_cache() documentation promises.
#' A binding holding NULL (no YAML found) is a cached miss and is not retried.
#' @keywords internal
.get_indicators_metadata <- function() {
  if (!exists("indicators_yaml", envir = .METADATA_ENV, inherits = FALSE)) {
    assign("indicators_yaml", .load_indicators_metadata_yaml(), envir = .METADATA_ENV)
  }
  get("indicators_yaml", envir = .METADATA_ENV, inherits = FALSE)
}

#' Load aggregate/region ISO3 codes for geo_type classification
#'
#' Reads _unicefdata_regions.yaml to get codes for regions, income groups, and 
#' other aggregates. Returns a set of ISO3 codes for use in geo_type derivation.
#' This ensures parity with Stata and Python implementations.
#'
#' @return Character vector of ISO3 codes that are aggregates
#' @keywords internal
.load_region_codes_yaml <- function() {
  candidates <- c(
    # Workspace root (where user is editing) - inst/metadata/current/ in dev repo
    file.path(getwd(), 'inst', 'metadata', 'current', '_unicefdata_regions.yaml'),
    # Stata src folder (canonical source in private -dev repo)
    file.path(getwd(), 'stata', 'src', '_', '_unicefdata_regions.yaml'),
    # Package bundled location (inst/ is stripped at install time)
    system.file('metadata', 'current', '_unicefdata_regions.yaml', package = 'unicefData', mustWork = FALSE)
  )
  
  codes <- character(0)
  for (candidate in candidates) {
    if (file.exists(candidate)) {
      found <- tryCatch({
        yaml_data <- yaml::read_yaml(candidate)
        if (!is.null(yaml_data$regions) && is.list(yaml_data$regions)) {
          if (grepl('workspace|stata', candidate)) {
            message(sprintf("Loaded aggregate/region codes from: %s (%d codes)", candidate, length(yaml_data$regions)))
          }
          names(yaml_data$regions)
        } else {
          character(0)
        }
      }, error = function(e) {
        warning(sprintf("Error loading YAML from %s: %s. Trying next location...", candidate, e$message))
        character(0)
      })
      if (length(found)) {
        codes <- found
        break
      }
    }
  }

  if (length(codes) == 0) {
    warning(
      "Could not load _unicefdata_regions.yaml. geo_type will fall back to the ",
      "country-aggregates store and the code-shape rule. ",
      "Ensure metadata/current/_unicefdata_regions.yaml is available for parity with Stata/Python."
    )
  }

  # CL_WORLD_REGIONS misses whole families the warehouse serves (AU, SDGRC,
  # UNICEF_ROSA, ...). Union in the country-aggregates store (aggregates.R)
  # so the same codes are aggregates in R, Python and Stata.
  codes <- unique(c(codes, .aggregate_codes()))
  codes
}

# Load region codes at module initialization
.METADATA_ENV$region_codes <- .load_region_codes_yaml()

#' Cached aggregate/region codes, reloaded lazily after clear_unicef_cache()
#' @keywords internal
.get_region_codes <- function() {
  if (!exists("region_codes", envir = .METADATA_ENV, inherits = FALSE)) {
    assign("region_codes", .load_region_codes_yaml(), envir = .METADATA_ENV)
  }
  get("region_codes", envir = .METADATA_ENV, inherits = FALSE)
}


#' Clear All UNICEF Caches
#'
#' Resets all in-memory caches across the package: indicator metadata,
#' fallback sequences, region codes, schema cache, and config cache.
#' After clearing, the next API call will reload all metadata from
#' YAML files (or fetch fresh from the API if file cache is stale).
#'
#' @param reload Logical. If TRUE (default), immediately reload YAML-based
#'   caches (indicators metadata, fallback sequences, region codes).
#'   If FALSE, caches are cleared but not reloaded until next use.
#' @param verbose Logical. If TRUE, print what was cleared.
#'
#' @return Invisibly returns a named list of cleared cache names.
#' @export
#'
#' @examples
#' \dontrun{
#'   # Clear everything and reload
#'   clear_unicef_cache()
#'
#'   # Clear without reloading (lazy reload on next use)
#'   clear_unicef_cache(reload = FALSE)
#' }
clear_unicef_cache <- function(reload = TRUE, verbose = TRUE) {
  cleared <- character(0)

  # 1. Fallback sequences (unicef_core.R)
  if (exists("sequences", envir = .FALLBACK_ENV, inherits = FALSE)) {
    rm("sequences", envir = .FALLBACK_ENV)
  }
  cleared <- c(cleared, "fallback_sequences")

  # 2. Indicators metadata YAML (unicef_core.R). Remove the binding rather
  # than set it to NULL: .get_indicators_metadata() reloads a missing binding
  # on next use, while a NULL binding is a cached miss that never reloads.
  if (exists("indicators_yaml", envir = .METADATA_ENV, inherits = FALSE)) {
    rm("indicators_yaml", envir = .METADATA_ENV)
  }
  cleared <- c(cleared, "indicators_metadata")

  # 3. Region codes YAML (unicef_core.R); reloaded by .get_region_codes()
  if (exists("region_codes", envir = .METADATA_ENV, inherits = FALSE)) {
    rm("region_codes", envir = .METADATA_ENV)
  }
  cleared <- c(cleared, "region_codes")

  # 4. Indicator registry cache (indicator_registry.R)
  .indicator_cache$data <- NULL
  .indicator_cache$loaded <- FALSE
  .indicator_cache$fallback_sequences <- NULL
  .indicator_cache$fallback_loaded <- FALSE
  cleared <- c(cleared, "indicator_registry")

  # 5. Schema cache (schema_cache.R)
  rm(list = ls(envir = .schema_cache_env), envir = .schema_cache_env)
  cleared <- c(cleared, "schema_cache")

  # 6. Config cache (config_loader.R)
  .config_cache$config <- NULL
  cleared <- c(cleared, "config_cache")

  # 7. RDM enrichment cache (rdm_metadata.R)
  .rdm_clear_cache()
  cleared <- c(cleared, "rdm_metadata")

  # 8. Country-aggregates store (aggregates.R; reloaded lazily on next use)
  .clear_country_aggregates_cache()
  cleared <- c(cleared, "country_aggregates")

  # Reload YAML-based caches if requested
  if (reload) {
    .METADATA_ENV$indicators_yaml <- .load_indicators_metadata_yaml()
    .METADATA_ENV$region_codes <- .load_region_codes_yaml()
    # Fallback sequences reload lazily via .get_fallback_sequences()
  }
  # With reload = FALSE every cache above reloads lazily on next use:
  # .get_indicators_metadata(), .get_region_codes(), .get_fallback_sequences(),
  # the registry, schema, config, RDM and country-aggregates loaders.

  if (verbose) {
    msg <- sprintf("Cleared %d caches: %s", length(cleared), paste(cleared, collapse = ", "))
    if (reload) msg <- paste0(msg, " (YAML caches reloaded)")
    message(msg)
  }

  invisible(cleared)
}


# =============================================================================
# #### 3. HTTP Helpers ####
# =============================================================================

#' Fetch SDMX content as text
#'
#' @param url URL to fetch
#' @param ua User agent string
#' @param retry Number of retries
#' @return Content as text
#' @keywords internal
fetch_sdmx_text <- function(url, ua = .unicefData_ua, retry) {
  resp <- httr::RETRY("GET", url, ua,
                      httr::add_headers(`Accept-Language` = "en"),
                      times = retry, pause_base = 1,
                      terminate_on = .no_retry_status)
  status <- httr::status_code(resp)
  # 404 error
  if (identical(status, 404L)) {
    stop(
      structure(
        list(message = sprintf("Not Found (404): %s", url), url = url, status = status),
        class = c("sdmx_404", "error", "condition")
      )
    )
  }
  # for other errors we can keep the normal behaviour
  httr::stop_for_status(resp)
  httr::content(resp, as = "text", encoding = "UTF-8")
}

# =============================================================================
# #### 4. Dataflow Detection ####
# =============================================================================

#' @title Detect Dataflow from Indicator
#' @description Auto-detects the correct dataflow for a given indicator code.
#' @param indicator Indicator code (e.g. "CME_MRY0T4")
#' @return Character string of dataflow ID
#' @export
detect_dataflow <- function(indicator) {
  if (is.null(indicator)) return(NULL)
  # The first dataflow the data call tries (.resolve_dataflows, the spec's
  # resolver). Until 3.1.0 this was the prefix sequence's first, read without
  # the metadata, so it could differ from the indicator's own dataflow.
  .resolve_dataflows(indicator[1])[1]
}

#' The dataflows a data call tries for an indicator, in order
#'
#' The spec's resolver (`spec/unicefdata_api.yaml`, `resolver`), one rule in
#' Python (`resolver.resolve_dataflows`), R and Stata
#' (`_unicef_resolve_dataflows`), checked against the same fixture,
#' `tests/fixtures/resolver_sequences.csv`: the indicator's dataflows in the
#' shipped metadata, in listed order; then the sequence for the code's prefix
#' (the text before the first `_`, or the whole code), else `DEFAULT`; then
#' `GLOBAL_DATAFLOW` unless already listed. Duplicates are dropped, the first
#' place kept. An explicit `dataflow` goes first; with `fallback = FALSE` only
#' the first is tried. Codes and dataflow ids are matched in upper case.
#'
#' Until 3.1.0 R tried the prefix sequence's first dataflow, then the
#' metadata's dataflows only, with no prefix sequence or `GLOBAL_DATAFLOW` for a
#' code in the metadata.
#'
#' @param indicator_code Indicator code.
#' @param dataflow An explicit dataflow, or NULL.
#' @param fallback FALSE for one dataflow only.
#' @param metadata,sequences The shipped indicator metadata and fallback
#'   sequences (default: the ones the package loaded).
#' @return Character vector of dataflow ids, first to last.
#' @keywords internal
.resolve_dataflows <- function(indicator_code, dataflow = NULL, fallback = TRUE,
                               metadata = .get_indicators_metadata(),
                               sequences = .get_fallback_sequences()) {
  .clean <- function(x) {
    # one string, or several separated by commas or semicolons (spec)
    x <- unlist(strsplit(as.character(unlist(x)), "[,;]"))
    x <- toupper(trimws(x))
    x[!is.na(x) & nzchar(x)]
  }
  code <- toupper(trimws(as.character(indicator_code)[1]))
  tried <- character(0)
  meta <- NULL
  if (!is.null(metadata)) {
    if (code %in% names(metadata)) meta <- metadata[[code]]
    else if (indicator_code %in% names(metadata)) meta <- metadata[[indicator_code]]
  }
  if (is.list(meta)) {
    listed <- if (!is.null(meta$dataflows)) meta$dataflows else meta$dataflow
    tried <- unique(.clean(listed))
  }
  prefix <- toupper(strsplit(code, "_", fixed = TRUE)[[1]][1])
  seq <- NULL
  if (!is.null(sequences)) {
    seq <- if (prefix %in% names(sequences)) sequences[[prefix]] else sequences[["DEFAULT"]]
  }
  tried <- unique(c(tried, .clean(seq)))
  if (!"GLOBAL_DATAFLOW" %in% tried) tried <- c(tried, "GLOBAL_DATAFLOW")
  if (!is.null(dataflow) && length(dataflow) > 0 && nzchar(dataflow[1])) {
    explicit <- toupper(trimws(as.character(dataflow)[1]))
    tried <- c(explicit, setdiff(tried, explicit))
  }
  if (!isTRUE(fallback)) tried <- tried[1]
  tried
}

# =============================================================================
# #### 5. Data Fetching ####
# =============================================================================

#' Where INDICATOR sits in a dataflow's key (#226)
#'
#' Reads the shipped schema (`dataflows/<ID>.yaml`) and returns
#' `c(before = , after = )`, the number of dimensions before and after
#' INDICATOR in key order, or NULL when there is no schema or it has no
#' INDICATOR dimension (the caller then keeps its old key, the indicator
#' second). Most dataflows start REF_AREA.INDICATOR (before = 1); some put
#' other dimensions first: EDUCATION_FLS_SUBNATIONAL
#' (REF_AREA.REF_AREA_PARENT.INDICATOR), MG_FLOW
#' (REF_AREA_ORIG.REF_AREA_DEST.INDICATOR), HAZARD_*
#' (ISO3_PARENT.REF_AREA.INDICATOR).
#' @param dataflow Dataflow ID
#' @param metadata_dir Directory holding `dataflows/`; found if NULL
#' @return Named integer vector or NULL
#' @keywords internal
.indicator_key_layout <- function(dataflow, metadata_dir = NULL) {
  if (is.null(dataflow) || !nzchar(dataflow)) return(NULL)
  if (is.null(metadata_dir)) {
    metadata_dir <- tryCatch(.find_metadata_dir(), error = function(e) NULL)
  }
  if (is.null(metadata_dir)) return(NULL)
  path <- file.path(metadata_dir, "dataflows", paste0(toupper(dataflow), ".yaml"))
  if (!file.exists(path)) return(NULL)
  schema <- tryCatch(yaml::read_yaml(path), error = function(e) NULL)
  dims <- schema$dimensions
  if (is.null(dims) || length(dims) == 0) return(NULL)
  ids <- toupper(vapply(dims, function(d) as.character(d$id %||% ""), character(1)))
  pos <- vapply(dims, function(d) {
    p <- d$position
    if (is.numeric(p) && length(p) == 1) as.numeric(p) else NA_real_
  }, numeric(1))
  if (!anyNA(pos)) ids <- ids[order(pos)]
  i <- match("INDICATOR", ids)
  if (is.na(i)) return(NULL)
  c(before = i - 1L, after = length(ids) - i)
}

#' The column `countries` filters on (#226)
#'
#' REF_AREA, or REF_AREA_ORIG in a dataflow with no REF_AREA (MG_FLOW: the
#' country of origin). NULL when neither is there.
#' @param cols Column names
#' @keywords internal
.country_column <- function(cols) {
  for (name in c("REF_AREA", "REF_AREA_ORIG")) {
    if (name %in% cols) return(name)
  }
  NULL
}

#' The rows `countries` keeps (#226)
#'
#' Those whose country column (`.country_column()`) holds a requested code, or
#' whose REF_AREA_PARENT does. Six dataflows have REF_AREA_PARENT. In the
#' subnational ones (EDUCATION_FLS_SUBNATIONAL, CME_SUBNATIONAL,
#' PT_CM_SUBNATIONAL, WASH_HOUSEHOLD_SUBNAT) REF_AREA is the region and the
#' parent its country, so a country code found nothing. In FUNCTIONAL_DIFF
#' the parent repeats REF_AREA, except Pakistan's rows: four provincial MICS
#' surveys with parent PAK, which `countries = "PAK"` now finds (live, 6 Dec
#' 2026). JP, 6 Dec 2026: all six dataflows. Codes are compared upper-cased. As Python's `_in_countries` and Stata's
#' `_unicef_keep_countries`.
#' @param df Frame with the served column names
#' @param countries Requested codes
#' @return Logical vector, one per row
#' @keywords internal
.in_countries <- function(df, countries) {
  wanted <- toupper(trimws(as.character(countries)))
  keep <- rep(FALSE, nrow(df))
  for (col in c(.country_column(names(df)), "REF_AREA_PARENT")) {
    if (col %in% names(df)) {
      keep <- keep | (toupper(as.character(df[[col]])) %in% wanted)
    }
  }
  keep
}

#' Fetch data from a single dataflow with 404 detection
#'
#' Low-level helper that fetches indicator data from a specific dataflow.
#' Returns status "not_found" for 404 errors (allowing fallback to other dataflows)
#' or throws for other errors.
#'
#' @param indicator Character vector of indicator codes
#' @param dataflow Character string of dataflow ID
#' @param countries Character vector of ISO3 country codes (optional)
#' @param start_year_str Character string of start year (optional)
#' @param end_year_str Character string of end year (optional)
#' @param max_retries Integer number of retry attempts
#' @param version SDMX version string (default "1.0")
#' @param verbose Logical for progress messages
#' @param totals Logical for including totals
#' @param labels Label format ("id" or "name")
#' @return List with status ("ok" or "not_found") and df (data.frame or NULL)
#' @keywords internal
.fetch_one_flow <- function(
    indicator,
    dataflow,
    countries = NULL,
    start_year_str = NULL,
    end_year_str = NULL,
    max_retries = 3,
    version = "1.0",
    verbose = TRUE,
    totals = FALSE,
    labels = "id"
) {
  base <- "https://sdmx.data.unicef.org/ws/public/sdmxapi/rest"
  # The indicator goes where the schema puts INDICATOR (#226): one empty
  # position per dimension before it. For REF_AREA.INDICATOR dataflows that
  # is the key as before, .INDICATOR.
  layout <- .indicator_key_layout(dataflow)
  lead <- if (is.null(layout)) "." else strrep(".", layout[["before"]])
  indicator_str <- paste0(lead, paste(indicator, collapse = "+"), ".")
  # Override and expand dimensions for WS_HCF_* to expose service/hcf/residence breakdowns
  if (length(indicator) == 1 && grepl("^WS_HCF_", toupper(indicator[[1]]))) {
    dataflow <- "WASH_HEALTHCARE_FACILITY"
    code <- toupper(indicator[[1]])
    tail <- sub("^WS_HCF_", "", code)
    service_type <- ""
    if (grepl("^W-", tail)) {
      service_type <- "WAT"
    } else if (grepl("^S-", tail)) {
      service_type <- "SAN"
    } else if (grepl("^H-", tail)) {
      service_type <- "HYG"
    } else if (grepl("^WM-", tail)) {
      service_type <- "HCW"
    } else if (grepl("^C-", tail)) {
      service_type <- "CLEAN"
    }
    hcf_vals <- c("_T","NON_HOS","HOS","GOV","NON_GOV")
    res_vals <- c("_T","U","R")
    hcf_part <- paste(hcf_vals, collapse = "+")
    res_part <- paste(res_vals, collapse = "+")
    if (nzchar(service_type)) {
      indicator_str <- paste0(".", code, ".", service_type, ".", hcf_part, ".", res_part)
    } else {
      indicator_str <- paste0(".", code, "..", hcf_part, ".", res_part)
    }
  }
  # Explicit totals across known dimensions when requested
  if (totals && !grepl("^WS_HCF_", toupper(indicator[[1]]))) {
    # Attempt to load schema to determine dimension count
    if (!exists("load_dataflow_schema", mode = "function")) {
      script_dir <- dirname(sys.frame(1)$ofile %||% ".")
      schema_script <- file.path(script_dir, "schema_sync.R")
      if (file.exists(schema_script)) source(schema_script)
    }
    dim_suffix <- "._T"
    if (exists("load_dataflow_schema", mode = "function")) {
      schema <- tryCatch(load_dataflow_schema(dataflow), error = function(e) NULL)
      if (!is.null(schema) && !is.null(schema$dimensions)) {
        ids <- vapply(schema$dimensions, function(d) d$id, character(1))
        ids <- ids[!(ids %in% c("REF_AREA", "INDICATOR"))]
        if (length(ids) > 0) {
          dim_suffix <- paste0(".", paste(rep("_T", length(ids)), collapse = "."))
        }
      }
    }
    indicator_str <- paste0(indicator_str, sub("^\\.", "", dim_suffix))
  }
  rel_path <- sprintf("data/UNICEF,%s,%s/%s", dataflow, version, indicator_str)

  # Validate labels parameter
  if (!labels %in% c("id", "both", "none")) {
    stop(sprintf("labels must be 'id', 'both', or 'none', got '%s'", labels))
  }

  # Default: request codes only to prevent duplicate label columns (cross-platform consistency)
  # labels parameter can be "id", "both", or "none"
  # Value labels can be applied client-side if needed
  full_url <- paste0(base, "/", rel_path, "?format=csv&labels=", labels)
  if (!is.null(start_year_str)) full_url <- paste0(full_url, "&startPeriod=", start_year_str)
  if (!is.null(end_year_str))   full_url <- paste0(full_url, "&endPeriod=", end_year_str)

  # Shared dynamic User-Agent
  ua <- .unicefData_ua

  if (verbose) message(sprintf("Fetching '%s' from '%s'...",
      if (is.null(indicator)) "all" else paste(indicator, collapse = "+"),
      dataflow))

  # The UNICEF SDMX CSV endpoint does not reliably support startIndex/count
  # pagination — the server ignores those parameters and always returns the
  # full result set, causing an infinite loop if the row count equals the
  # page size.  Fetch everything in a single request instead.
  out <- tryCatch(
    {
      txt <- fetch_sdmx_text(full_url, ua = ua, retry = max_retries)
      readr::read_csv(I(txt), show_col_types = FALSE)
    },
    error = function(e) e
  )

  if (inherits(out, "error")) {
    if (.is_http_404(out)) {
      return(list(status = "not_found", df = NULL))
    }
    stop(out)
  }

  df_all <- out
  if (is.null(df_all) || nrow(df_all) == 0) {
    return(list(status = "ok", df = data.frame()))
  }

  # Filter countries (post-fetch). The indicator is served, but not for
  # these countries: said on the frame (query_status), as in Python and Stata.
  # REF_AREA (REF_AREA_ORIG in MG_FLOW), or the region's country,
  # REF_AREA_PARENT (#226): .in_countries()
  country_col <- .country_column(names(df_all))
  if (!is.null(countries) && nrow(df_all) > 0 && !is.null(country_col)) {
    # Case-insensitive, as in Python and Stata: "bgd" is BGD, and the
    # mixed-case aggregate codes (UNSDG_OCEANIAexAUSNZL) match however typed.
    df_all <- df_all[.in_countries(df_all, countries), , drop = FALSE]
    if (nrow(df_all) == 0) attr(df_all, "query_status") <- "country_not_found"
  }

  list(status = "ok", df = df_all)
}


#' Keep the requested years of a frame fetched without them
#'
#' Used after a year-filtered request answered 404 and the dataflow was
#' fetched again without the years. Keeps the rows whose TIME_PERIOD falls in
#' the range. When none does, the empty frame says why, as \code{diagnose}
#' does: \code{query_status} \code{"year_not_found"} or
#' \code{"year_beyond_range"}, with \code{available_years},
#' \code{nearest_year} and \code{message}.
#'
#' @param df Frame from \code{.fetch_one_flow()}.
#' @param start_year_str,end_year_str Requested years ("YYYY") or NULL.
#' @param countries Requested countries, for the message.
#' @param indicator Requested indicator, for the message.
#' @return The filtered frame. The note is not printed here: the caller
#'   prints \code{attr(, "message")} only if it returns the empty frame
#'   (a fallback dataflow may still serve the years).
#' @keywords internal
.keep_year_range <- function(df, start_year_str = NULL, end_year_str = NULL,
                             countries = NULL, indicator = NULL) {
  if (is.null(df) || nrow(df) == 0 || !"TIME_PERIOD" %in% names(df)) return(df)
  yrs <- suppressWarnings(as.integer(substr(as.character(df$TIME_PERIOD), 1, 4)))
  keep <- !is.na(yrs)
  if (!is.null(start_year_str)) keep <- keep & yrs >= as.integer(start_year_str)
  if (!is.null(end_year_str))   keep <- keep & yrs <= as.integer(end_year_str)
  out <- df[keep, , drop = FALSE]
  if (nrow(out) == 0) {
    status <- .classify_year_miss(
      avail_years = yrs,
      countries = countries,
      start_year = if (!is.null(start_year_str)) as.integer(start_year_str),
      end_year = if (!is.null(end_year_str)) as.integer(end_year_str),
      indicator = indicator
    )
    attr(out, "query_status") <- status$query_status
    attr(out, "query_year") <- status$query_year
    attr(out, "available_years") <- status$available_years
    attr(out, "nearest_year") <- status$nearest_year
    attr(out, "message") <- status$message
  }
  out
}


#' @title Fetch Raw UNICEF Data
#' @description Low-level fetcher for UNICEF SDMX API.
#' @param indicator Character vector of indicator codes.
#' @param dataflow Character string of dataflow ID.
#' @param countries Character vector of ISO3 codes.
#' @param start_year Numeric or character start year (YYYY).
#' @param end_year Numeric or character end year (YYYY).
#' @param max_retries Integer, number of retries for failed requests.
#' @param version Character string of SDMX version (e.g. "1.0").
#' @param verbose Logical, print progress messages.
#' @param totals Logical, include total aggregations.
#' @param labels Character, label format ("id" or "name").
#' @param fallback_dataflows Logical; if TRUE (default), a dataflow that does
#'   not serve the indicator is followed by the other dataflows that may; if
#'   FALSE, only \code{dataflow} (or the one detected) is requested.
#' @return A tibble of raw SDMX data, or an empty tibble if no data found.
#' @export
unicefData_raw <- function(
    indicator = NULL,
    dataflow = NULL,
    countries = NULL,
    start_year = NULL,
    end_year = NULL,
    max_retries = 3,
    version = NULL,
    verbose = TRUE,
    totals = FALSE,
    labels = "id",
    fallback_dataflows = TRUE
) {
  # Validate inputs
  if (is.null(dataflow) && is.null(indicator)) {
    .stop_invalid_request("Either 'indicator' or 'dataflow' must be specified.")
  }

  # Validate year
  validate_year <- function(x) {
    if (!is.null(x)) {
      x_chr <- as.character(x)
      if (!grepl("^\\d{4}$", x_chr)) .stop_invalid_request(sprintf(
        'year takes 4-digit years: 2020, "2015:2023" or "2015,2018,2020" (got: %s).', x_chr))
      return(x_chr)
    }
    NULL
  }
  start_year_str <- validate_year(start_year)
  end_year_str <- validate_year(end_year)

  # Several indicators: each fetched on its own, from its own dataflow and
  # fallbacks, as in Python and Stata. One request with every code went to
  # the first indicator's dataflow, so an indicator from another dataflow
  # came back empty: CME_MRY0T4 after NT_ANT_HAZ_NE2 for FRA, and the
  # warning said neither had data. Each one with no rows is warned about
  # (its year status inside the call, its country status here), and when
  # none has rows the last one's empty frame is returned, as in Python.
  # One not served by any dataflow is skipped; when none is served, the
  # error stands. (#204 parity cases C15-C18.)
  if (!is.null(indicator) && length(indicator) > 1) {
    unknown <- .unknown_area_codes(countries)
    all_unknown <- length(unknown) > 0 &&
      length(unknown) == length(unique(toupper(trimws(as.character(countries)))))
    frames <- list()
    flows_used <- character(0)
    # Each indicator's dataflow, for the selections, which are made per
    # indicator (#336).
    flow_by_ind <- character(0)
    last_empty <- NULL
    not_found <- NULL
    for (ind in indicator) {
      one <- tryCatch(
        unicefData_raw(
          indicator = ind, dataflow = dataflow, countries = countries,
          start_year = start_year, end_year = end_year,
          max_retries = max_retries, version = version, verbose = verbose,
          totals = totals, labels = labels,
          fallback_dataflows = fallback_dataflows
        ),
        unicef_not_found = function(e) { not_found <<- e; NULL }
      )
      if (is.null(one)) next
      if (nrow(one) > 0) {
        frames[[length(frames) + 1]] <- one
        flows_used <- c(flows_used, attr(one, "dataflow"))
        if (length(attr(one, "dataflow")) > 0) flow_by_ind[[ind]] <- attr(one, "dataflow")[1]
        next
      }
      if (identical(attr(one, "query_status"), "country_not_found") && !all_unknown) {
        msg <- .empty_country_message("country_not_found", ind, countries)
        attr(one, "message") <- msg
        warning(msg, call. = FALSE)
        attr(one, "warned") <- TRUE
      }
      last_empty <- one
    }
    if (length(frames) > 0) {
      # As character, then typed again as read_csv() would: a column parsed
      # as a number for one indicator and as text for another (TIME_PERIOD
      # "2020" and "2020-03") cannot be bound as it is.
      out <- dplyr::bind_rows(lapply(frames, function(f)
        dplyr::mutate(f, dplyr::across(dplyr::everything(), as.character))))
      out <- suppressMessages(readr::type_convert(out))
      attr(out, "dataflow") <- unique(flows_used)
      attr(out, "dataflow_by_indicator") <- flow_by_ind
      return(out)
    }
    if (!is.null(last_empty)) return(last_empty)
    if (!is.null(not_found)) stop(not_found)
    return(dplyr::tibble())
  }

  # Get version if needed
  ver <- version %||% "1.0" # Simplified version handling for raw fetch

  # The dataflows to try, in the spec's order (.resolve_dataflows; one rule
  # in Python, R and Stata): an explicit dataflow first, then the indicator's
  # dataflows from the metadata, its prefix's sequence and GLOBAL_DATAFLOW;
  # the first only with fallback_dataflows = FALSE (Python's
  # fallback_dataflows, Stata's nofallback).
  explicit <- dataflow
  flows <- dataflow
  if (!is.null(indicator)) {
    flows <- .resolve_dataflows(indicator[1], dataflow = explicit,
                                fallback = fallback_dataflows)
    dataflow <- flows[1]
  }
  if (is.null(explicit) && verbose) message(sprintf("Auto-detected dataflow '%s'", dataflow))

  last_not_found <- FALSE
  # A dataflow that has the indicator but no rows in the years: kept, and
  # returned only if no later dataflow serves those years.
  year_miss <- NULL
  for (flow in flows) {
    if (verbose && !identical(flow, dataflow)) {
      message(sprintf("Trying fallback dataflow '%s'...", flow))
    }

    res <- .fetch_one_flow(
      indicator = indicator,
      dataflow  = flow,
      countries = countries,
      start_year_str = start_year_str,
      end_year_str   = end_year_str,
      max_retries = max_retries,
      version = ver,
      verbose = verbose,
      totals = totals,
      labels = labels
    )

    # Rows came back in the years, but only for other countries: the
    # requested ones may have data in other years. Fetch again without the
    # years and say which (year_not_found / year_beyond_range), or that they
    # have none in any year (country_not_found). As in Python and Stata.
    # (4 Dec 2026: all three said "country_not_found" for NT_ANT_HAZ_NE2,
    # BGD, 2023, and BGD has data to 2022.)
    if (identical(res$status, "ok") && nrow(res$df) == 0 &&
        identical(attr(res$df, "query_status"), "country_not_found") &&
        (!is.null(start_year_str) || !is.null(end_year_str))) {
      # No tryCatch: .fetch_one_flow() returns a 404 as a status, and a
      # timeout or server error is not evidence of "no data in any year".
      # (#203 review.)
      again <- .fetch_one_flow(
        indicator = indicator,
        dataflow  = flow,
        countries = countries,
        start_year_str = NULL,
        end_year_str   = NULL,
        max_retries = max_retries,
        version = ver,
        verbose = FALSE,
        totals = totals,
        labels = labels
      )
      if (identical(again$status, "ok")) {
        kept <- .keep_year_range(again$df, start_year_str, end_year_str,
                                 countries = countries, indicator = indicator[1])
        if (nrow(kept) == 0 &&
            isTRUE(attr(kept, "query_status") %in% c("year_not_found", "year_beyond_range"))) {
          # Not in these years here: a fallback dataflow may have them, as
          # after a 404 below; warned about only if it is the answer.
          # (#203 review.)
          attr(kept, "dataflow") <- flow
          if (is.null(year_miss)) year_miss <- kept
          next
        }
        res$df <- kept
      }
    }

    if (identical(res$status, "ok")) {
      # The dataflow that served the data (after any fallback), for the
      # summary unicefData() prints.
      attr(res$df, "dataflow") <- flow
      return(res$df)
    }

    # The API also answers 404 when the years match nothing, for an
    # indicator it has. Before calling that "not found", fetch this
    # dataflow once more without the years and filter them here, as Python
    # does (_fetch_indicator_with_fallback). (3 Dec 2026, #197 review.)
    if (identical(res$status, "not_found") &&
        (!is.null(start_year_str) || !is.null(end_year_str))) {
      if (verbose) message(sprintf(
        "No data in '%s' with the year filter; retrying without it...", flow))
      res <- .fetch_one_flow(
        indicator = indicator,
        dataflow  = flow,
        countries = countries,
        start_year_str = NULL,
        end_year_str   = NULL,
        max_retries = max_retries,
        version = ver,
        verbose = FALSE,
        totals = totals,
        labels = labels
      )
      if (identical(res$status, "ok")) {
        res$df <- .keep_year_range(res$df, start_year_str, end_year_str,
                                   countries = countries, indicator = indicator[1])
        attr(res$df, "dataflow") <- flow
        if (nrow(res$df) > 0) return(res$df)
        # No rows in the years here: a fallback dataflow may have them.
        if (is.null(year_miss)) year_miss <- res$df
        next
      }
    }

    if (identical(res$status, "not_found")) {
      last_not_found <- TRUE
      next
    }
  }

  # Some dataflow has the indicator, none has it in the years.
  if (!is.null(year_miss)) {
    if (!is.null(attr(year_miss, "message"))) {
      # A warning, as in Python (Stata: a note).
      warning(attr(year_miss, "message"), call. = FALSE)
    }
    return(year_miss)
  }

  # Every candidate answered 404: the server does not have the indicator.
  # An error of class "unicef_not_found", as Python raises SDMXNotFoundError
  # and Stata exits with r(677). Before 3.0.0 this was a warning and an empty
  # tibble. tryCatch(..., unicef_not_found = function(e) ...) catches it;
  # e$indicator and e$tried_dataflows say what was looked for.
  if (last_not_found) {
    stop(structure(
      class = c("unicef_not_found", "error", "condition"),
      list(
        message = sprintf(
          "Not Found (404): Indicator '%s' not found in any dataflow.\n  Tried dataflows: %s\n  Browse available indicators at: https://data.unicef.org/",
          indicator[1], paste(flows, collapse = ", ")),
        call = NULL,
        indicator = indicator[1],
        tried_dataflows = flows
      )
    ))
  }

  # Otherwise: no pages but not 404 -> empty
  dplyr::tibble()
}


# =============================================================================
# #### 6. Data Cleaning ####
# =============================================================================

#' @title Clean and Standardize UNICEF Data
#' @description Renames columns and converts types.
#' @param df Data frame to clean.
#' @return A cleaned data frame with standardized column names and types.
#' @export
clean_unicef_data <- function(df) {
  if (nrow(df) == 0) return(df)

  # Rename map
  rename_map <- c(
    "indicator" = "INDICATOR", "indicator_name" = "Indicator",
    "iso3" = "REF_AREA", "country" = "Geographic area",
    "unit" = "UNIT_MEASURE", "unit_name" = "Unit of measure",
    "sex" = "SEX", "sex_name" = "Sex",
    "age" = "AGE", "wealth_quintile" = "WEALTH_QUINTILE",
    "wealth_quintile_name" = "Wealth Quintile", "residence" = "RESIDENCE",
    "maternal_edu_lvl" = "MATERNAL_EDU_LVL",
    # Selectable dimensions (education_level, disability arguments). Left
    # upper case they were dropped as metadata attributes, so
    # disability = "ALL" returned PD and PWD rows with no column to tell
    # them apart. Python keeps them under these names.
    "education_level" = "EDUCATION_LEVEL", "disability_status" = "DISABILITY_STATUS",
    "ethnic_group" = "ETHNIC_GROUP",
    "lower_bound" = "LOWER_BOUND",
    "upper_bound" = "UPPER_BOUND", "obs_status" = "OBS_STATUS",
    "obs_status_name" = "Observation Status", "data_source" = "DATA_SOURCE",
    "ref_period" = "REF_PERIOD", "country_notes" = "COUNTRY_NOTES"
  )

  # MG_FLOW has no REF_AREA: iso3 is the country of origin (REF_AREA_ORIG),
  # the column `countries` filters; REF_AREA_DEST stays as ref_area_dest
  # (#226). As in Python and Stata.
  if (identical(.country_column(names(df)), "REF_AREA_ORIG")) {
    rename_map[["iso3"]] <- "REF_AREA_ORIG"
  }

  existing_renames <- rename_map[rename_map %in% names(df)]
  df_clean <- df %>% dplyr::rename(!!!existing_renames)

  # Convert period
  convert_period <- function(val) {
    if (is.na(val)) return(NA_real_)
    val_str <- as.character(val)
    if (grepl("^\\d{4}-\\d{2}", val_str)) {
      parts <- strsplit(val_str, "-")[[1]]
      return(as.numeric(parts[1]) + as.numeric(parts[2])/12)
    }
    as.numeric(val_str)
  }

  if ("TIME_PERIOD" %in% names(df_clean)) {
    df_clean$period <- sapply(df_clean$TIME_PERIOD, convert_period)
    df_clean$value <- as.numeric(df_clean$OBS_VALUE)
    df_clean <- df_clean %>% dplyr::select(-TIME_PERIOD, -OBS_VALUE)
  }

  # Standard columns
  standard_cols <- c("indicator", "indicator_name", "iso3", "country", "geo_type", "period", "value",
                     "unit", "unit_name", "sex", "sex_name", "age",
                     "wealth_quintile", "wealth_quintile_name", "residence",
                     "maternal_edu_lvl", "lower_bound", "upper_bound",
                     "obs_status", "obs_status_name", "data_source",
                     "ref_period", "country_notes")

  for (col in standard_cols) {
    if (!col %in% names(df_clean)) df_clean[[col]] <- NA_character_
  }

  # Reorder
  extra_cols <- setdiff(names(df_clean), standard_cols)
  df_clean <- df_clean %>% dplyr::select(dplyr::all_of(standard_cols), dplyr::all_of(extra_cols))

  # Add country names if missing
  if (all(is.na(df_clean$country)) && "iso3" %in% names(df_clean)) {
    df_clean <- df_clean %>%
      dplyr::select(-country) %>%
      dplyr::left_join(
        countrycode::codelist %>% dplyr::select(iso3 = iso3c, country = country.name.en),
        # A missing iso3 matches nothing: by default NA matched the 43
        # codelist entities with no iso3c, so each such row came back 43
        # times (#226: MG_FLOW, BGD, 808 rows -> 34,744).
        by = "iso3", na_matches = "never"
      ) %>%
      dplyr::select(iso3, country, dplyr::everything())
  }

  # Add geo_type: 1 for aggregates (ISO3 in YAML regions list), 0 otherwise (numeric)
  if ("iso3" %in% names(df_clean)) {
    if (length(.get_region_codes()) == 0) {
      warning("geo_type classification: region codes not loaded; treating all as country (0).")
    }
    # Known aggregate (CL_WORLD_REGIONS or the country-aggregates store), or a
    # REF_AREA that is not a 3-letter ISO code (e.g. WORLD, AUREC_*) - SDMX
    # never uses such codes for countries.
    df_clean <- df_clean %>%
      dplyr::mutate(
        geo_type = dplyr::if_else(
          iso3 %in% .get_region_codes() | nchar(as.character(iso3)) != 3L, 1L, 0L
        )
      )
  }

  return(df_clean)
}
# =============================================================================
# #### 7. Data Filtering ####
# =============================================================================

# Disaggregation selection - one rule for every dimension, shared with
# Python (sdmx_client._select_codes) and Stata (_unicef_select_dim in unicefdata.ado):
#
#   NULL                              -> the dimension's default (the caller's job)
#   "Q1", c("Q1","Q5"), "Q1+Q5",
#   "Q1 Q5", "Q1,Q5"                  -> those codes, matched in any case
#   "ALL" (anywhere, any case)        -> every value served, the total included
#
# Requested codes that are not served are dropped with a warning naming the
# values that are; if none is served the result has 0 rows. "_T" alone where
# there is no total behaves like the default (keeps everything): the default
# never empties a result. Before 3 Dec 2026 only sex took a vector; wealth,
# residence, maternal_edu, education_level and disability compared one value
# with ==, and a value not served kept every row.
#
# With no selection, every dimension defaults to _T wherever _T is served,
# whatever the indicator metadata says. Where it is not served, age takes the
# first of .AGE_DEFAULTS, disability PD (persons without disabilities), and any
# other dimension keeps every value. The cases in
# tests/fixtures/selection_cases.txt hold R, Python and Stata to this.
.AGE_DEFAULTS <- c("_T", "Y0T4", "Y0T14", "Y0T17", "Y15T49", "ALLAGE")

# When a default drops other values the indicator serves, the user is told,
# with the values available - the same note, in the same order, in Python and
# Stata. Option names as the user types them; other dimensions have none.
.NOTE_OPTIONS <- c(SEX = "sex", AGE = "age", WEALTH_QUINTILE = "wealth",
                   RESIDENCE = "residence", MATERNAL_EDU_LVL = "maternal_edu",
                   EDUCATION_LEVEL = "education_level", DISABILITY_STATUS = "disability")

# notes: list of list(option, chosen, others). Returns the note's lines.
.format_default_note <- function(indicator, notes) {
  opts <- vapply(notes, `[[`, "", "option")
  rank <- match(opts, .NOTE_OPTIONS)
  rank[is.na(rank)] <- length(.NOTE_OPTIONS) + 1L
  notes <- notes[order(rank, opts, method = "radix")]
  opts <- vapply(notes, `[[`, "", "option")
  lines <- sprintf("Note: %s - defaults applied; other values are available:",
                   if (is.null(indicator)) "this indicator" else indicator)
  for (n in notes) {
    lines <- c(lines, sprintf("  %s: %s (default); also %s", n$option, n$chosen,
                              paste(n$others, collapse = " ")))
  }
  with_option <- notes[opts %in% .NOTE_OPTIONS]
  if (length(with_option)) {
    n <- with_option[[1]]
    lines <- c(lines, sprintf('  Select them with the option, e.g. %s = "%s", or "ALL" for every value.',
                              n$option, n$others[1]))
  }
  no_option <- opts[!opts %in% .NOTE_OPTIONS]
  if (length(no_option)) {
    lines <- c(lines, sprintf("  %s: no option; raw = TRUE returns every value.",
                              paste(no_option, collapse = ", ")))
  }
  lines
}

.parse_selection <- function(value) {
  if (is.null(value)) return(NULL)
  codes <- unlist(strsplit(trimws(as.character(unlist(value))), "[+,[:space:]]+"))
  codes <- unique(codes[!is.na(codes) & nzchar(codes)])
  if (length(codes) == 0) return(NULL)
  if (any(toupper(codes) == "ALL")) return("ALL")
  codes
}

# Words users type for a dimension's codes (#239). The API serves U, R and _T
# for residence; URBAN and RURAL were passed on unchanged and returned 0 rows
# in all three languages. Matched in any case. Python (_SELECTION_WORDS in
# sdmx_client.py) and Stata (unicefdata.ado, where it normalises the
# selections) map the same words.
.SELECTION_WORDS <- list(RESIDENCE = c(URBAN = "U", RURAL = "R", TOTAL = "_T"))

# Replace the words of .SELECTION_WORDS with the codes they name.
.words_to_codes <- function(col, codes) {
  words <- .SELECTION_WORDS[[toupper(col)]]
  if (is.null(words) || is.null(codes) || identical(codes, "ALL")) return(codes)
  hit <- toupper(codes) %in% names(words)
  codes[hit] <- unname(words[toupper(codes[hit])])
  unique(codes)
}

# Apply a selection to column `col` of `df`. Returns list(df, handled, note);
# handled is FALSE when the caller should apply the dimension's default.
.select_codes <- function(df, col, requested, label = tolower(col)) {
  codes <- .words_to_codes(col, .parse_selection(requested))
  if (is.null(codes)) return(list(df = df, handled = FALSE, note = NULL))
  if (identical(codes, "ALL")) {
    return(list(df = df, handled = TRUE, note = paste0(label, ": ALL")))
  }
  served <- unique(stats::na.omit(as.character(df[[col]])))
  keep <- served[toupper(served) %in% toupper(codes)]
  missing <- codes[!toupper(codes) %in% toupper(served)]
  if (length(keep) == 0 && all(toupper(codes) == "_T")) {
    return(list(df = df, handled = FALSE, note = NULL))
  }
  if (length(missing) > 0) {
    warning(sprintf("%s: %s not in the data%s; values served: %s", label,
                    paste(missing, collapse = "+"),
                    if (length(keep) == 0) " - returning 0 rows" else "",
                    if (length(served)) paste(sort(served, method = "radix"), collapse = " ") else "(none)"),
            call. = FALSE)
  }
  # A row with NA here is from an indicator without this dimension, bound to
  # one with it (several indicators): the selection is not about it, so it is
  # kept. NT_ANT_HAZ_NE2 with CME_MRY0T4 kept only NT's rows - CME has no age.
  # One indicator's data has every dimension filled. (Parity case C19.)
  df <- df[is.na(df[[col]]) | as.character(df[[col]]) %in% keep, , drop = FALSE]
  list(df = df, handled = TRUE,
       note = if (length(keep)) paste0(label, ": ", paste(keep, collapse = "+")) else NULL)
}

#' @title Filter UNICEF Data (Sex, Age, Wealth, etc.)
#' @description Filters data to specific disaggregations or defaults to totals.
#'   A dimension with no selection keeps its total _T wherever _T is served.
#' @param df Data frame to filter.
#' @param sex Sex selection (e.g. "F", c("F", "M"), "F+M", "ALL").
#' @param age Age selection; NULL keeps a total age group.
#' @param wealth Wealth quintile selection (e.g. "Q1", c("Q1", "Q5"), "Q1+Q5", "ALL").
#' @param residence Residence selection (e.g. "U", "U+R", "ALL").
#' @param maternal_edu Maternal education selection.
#' @param education_level Selection on the EDUCATION_LEVEL dimension (distinct from maternal_edu). Default NULL.
#' @param disability Selection on DISABILITY_STATUS ("_T", "PD", "PWD"). Default NULL (baseline).
#' @details Every selection follows one rule, the same in Python and Stata:
#'   one or several codes (a vector, or one string separated by "+", spaces
#'   or commas; any case) keep those values; "ALL" keeps every value served,
#'   the total included; NULL applies the default (the total). Requested
#'   codes that are not served are dropped with a warning; if none is
#'   served the result has 0 rows. "_T" alone where there is no total
#'   behaves like the default. A selection on a dimension the data does not
#'   have is ignored with a warning.
#'
#'   The default is the total \code{_T} of every dimension wherever it is
#'   served, whatever the indicator metadata says. Where it is not served,
#'   age takes the first of \code{_T}, \code{Y0T4}, \code{Y0T14},
#'   \code{Y0T17}, \code{Y15T49}, \code{ALLAGE} that is served, disability
#'   takes \code{PD} (persons without disabilities), and any other dimension
#'   keeps every value.
#'
#'   When a default drops other values the data serves, a message (if
#'   \code{verbose}) names each such dimension, the default kept, the other
#'   values and how to select them.
#' @param verbose Logical, print progress messages.
#' @param indicator_code Optional indicator code to enable metadata-driven filtering.
#'   Placed at end to preserve backward compatibility with existing positional calls.
#' @param dataflow Optional dataflow name; its schema names the dimensions
#'   that default to their total.
#' @param defaults Logical. If FALSE, apply only the selections given and no
#'   default: every value of a dimension with no selection is kept (what
#'   \code{unicefData(raw = TRUE)} does). Default TRUE.
#' @return A filtered data frame matching the specified disaggregation
#'   criteria. If the selections leave no rows, it has the attribute
#'   \code{query_status = "filtered_to_empty"}.
#' @export
filter_unicef_data <- function(df, sex = NULL, age = NULL, wealth = NULL, residence = NULL, maternal_edu = NULL, education_level = NULL, disability = NULL, verbose = TRUE, indicator_code = NULL, dataflow = NULL, defaults = TRUE) {
  if (nrow(df) == 0) return(df)
  rows_before_selection <- nrow(df)

  available_disaggregations <- c()
  applied_filters <- c()
  skipped_filters <- c()
  default_notes <- list()
  # Record a default that dropped other served values (see .format_default_note).
  note_default <- function(col, served, chosen) {
    others <- sort(setdiff(as.character(served), chosen), method = "radix")
    if (length(others)) {
      opt <- if (col %in% names(.NOTE_OPTIONS)) .NOTE_OPTIONS[[col]] else tolower(col)
      default_notes[[length(default_notes) + 1L]] <<- list(option = opt, chosen = chosen, others = others)
    }
  }

  # Get indicator metadata for smart filtering (disaggregations_with_totals)
  dims_with_totals <- c()
  all_dims <- c()
  if (!is.null(indicator_code) && !is.null(.get_indicators_metadata()) &&
      indicator_code %in% names(.get_indicators_metadata())) {
    meta <- .get_indicators_metadata()[[indicator_code]]
    all_dims <- unlist(meta$disaggregations)
    if (!is.null(meta$disaggregations_with_totals)) {
      dims_with_totals <- meta$disaggregations_with_totals
      if (verbose) {
        message(sprintf("Using metadata for %s: dimensions with totals = %s",
                        indicator_code, paste(dims_with_totals, collapse = ", ")))
      }
    }
  }

  # Every explicit selection follows one rule, shared with Python's
  # _select_codes and Stata's _unicef_select_dim - see .select_codes. sel()
  # applies it to the frame in this function and reports whether the caller's
  # selection took over from the dimension's default.
  sel <- function(col, requested) {
    r <- .select_codes(df, col, requested, tolower(col))
    df <<- r$df
    if (!is.null(r$note)) applied_filters <<- c(applied_filters, r$note)
    r$handled
  }
  # Default to the total wherever it is served, whatever the metadata says (a
  # stale disaggregations_with_totals must not change the answer); else keep
  # every value. Defaults keep only values that are served, so they never
  # empty a result. Same rule as Python's _clean_dataframe and Stata's
  # _unicef_select_dim.
  default_total <- function(col) {
    if (!defaults) return(invisible())
    vals <- unique(stats::na.omit(df[[col]]))
    if ("_T" %in% vals) {
      df <<- df[is.na(df[[col]]) | df[[col]] == "_T", , drop = FALSE]  # NA: see .select_codes
      applied_filters <<- c(applied_filters, paste0(tolower(col), ": _T (Default)"))
      note_default(col, vals, "_T")
    }
  }
  note_available <- function(col, label = tolower(col), baseline = "_T") {
    vals <- unique(stats::na.omit(df[[col]]))
    if (length(vals) > 1 || (length(vals) == 1 && !vals[1] %in% baseline)) {
      available_disaggregations <<- c(available_disaggregations,
                                      paste0(label, ": ", paste(vals, collapse = ", ")))
    }
  }

  # Sex: the caller passes the default "_T" itself; NULL or "ALL" keeps all.
  if ("SEX" %in% names(df)) {
    note_available("SEX")
    sex_values <- unique(stats::na.omit(df$SEX))
    sel("SEX", sex)
    if (defaults && identical(toupper(.parse_selection(sex)), "_T") && "_T" %in% sex_values) {
      note_default("SEX", sex_values, "_T")
    }
  }

  # Age: default _T; where it is not served, the first of the age groups
  # below (Y0T4 is the whole population of the NUTRITION under-5 indicators);
  # else every age is kept. The same list in Python and Stata.
  if ("AGE" %in% names(df)) {
    age_values <- unique(stats::na.omit(df$AGE))
    if (length(age_values) > 1) {
      available_disaggregations <- c(available_disaggregations,
                                     paste0("age: ", paste(age_values, collapse = ", ")))
    }
    if (!sel("AGE", age) && defaults && length(age_values) > 1) {
      age_totals <- intersect(.AGE_DEFAULTS, age_values)
      if (length(age_totals) > 0) {
        preferred_age <- age_totals[1]
        df <- df[is.na(df$AGE) | df$AGE == preferred_age, , drop = FALSE]  # NA: see .select_codes
        note_default("AGE", age_values, preferred_age)
        applied_filters <- c(applied_filters, paste0("age: ", preferred_age,
          if (preferred_age == "_T") " (Default)" else " (Default - _T not served)"))
      }
    }
  }

  # Wealth, residence, maternal education, education level: the caller's
  # selection, else the total (metadata-driven, as in Python).
  for (dim_sel in list(list("WEALTH_QUINTILE", wealth), list("RESIDENCE", residence),
                       list("MATERNAL_EDU_LVL", maternal_edu),
                       list("EDUCATION_LEVEL", education_level))) {
    col <- dim_sel[[1]]
    if (!(col %in% names(df))) next
    note_available(col)
    if (!sel(col, dim_sel[[2]])) default_total(col)
  }

  # Disability: the caller's selection, else _T where it is served, else PD
  # (persons without disabilities) as the baseline.
  if ("DISABILITY_STATUS" %in% names(df)) {
    note_available("DISABILITY_STATUS", "disability_status", c("_T", "PD"))
    if (!sel("DISABILITY_STATUS", disability) && defaults) {
      dis_values <- unique(stats::na.omit(df$DISABILITY_STATUS))
      if ("_T" %in% dis_values) {
        df <- df %>% dplyr::filter(is.na(.data$DISABILITY_STATUS) | .data$DISABILITY_STATUS == "_T")
        applied_filters <- c(applied_filters, "disability_status: _T (Default)")
        note_default("DISABILITY_STATUS", dis_values, "_T")
      } else if ("PD" %in% dis_values) {
        df <- df %>% dplyr::filter(is.na(.data$DISABILITY_STATUS) | .data$DISABILITY_STATUS == "PD")
        applied_filters <- c(applied_filters, "disability_status: PD (_T not served)")
        note_default("DISABILITY_STATUS", dis_values, "PD")
      }
    }
  }

  # A selection on a dimension this indicator does not have is ignored, as in
  # Stata and Python - but said, not dropped in silence.
  requested <- list(SEX = sex, AGE = age, WEALTH_QUINTILE = wealth, RESIDENCE = residence,
                    MATERNAL_EDU_LVL = maternal_edu, EDUCATION_LEVEL = education_level,
                    DISABILITY_STATUS = disability)
  for (col in names(requested)) {
    codes <- .words_to_codes(col, .parse_selection(requested[[col]]))
    if (!is.null(codes) && !identical(codes, "ALL") && !identical(toupper(codes), "_T") &&
        !(col %in% names(df))) {
      warning(sprintf("%s has no %s dimension; the selection %s is ignored",
                      if (is.null(indicator_code)) "this indicator" else indicator_code,
                      tolower(col), paste(codes, collapse = "+")), call. = FALSE)
    }
  }

  # Filter by ethnic group (use metadata to check if totals exist)
  if ("ETHNIC_GROUP" %in% names(df)) {
    eth_values <- unique(na.omit(df$ETHNIC_GROUP))
    if (length(eth_values) > 1 || (length(eth_values) == 1 && eth_values[1] != "_T")) {
      available_disaggregations <- c(available_disaggregations,
                                     paste0("ethnic_group: ", paste(eth_values, collapse = ", ")))
    }
    if (defaults && "_T" %in% eth_values) {
      df <- df %>% dplyr::filter(.data$ETHNIC_GROUP == "_T")
      applied_filters <- c(applied_filters, "ethnic_group: _T (Default)")
      note_default("ETHNIC_GROUP", eth_values, "_T")
    }
  }

  # Every other dimension - of the dataflow's schema, or listed in the
  # indicator metadata (SCH_TYPE and HCF_TYPE in the WASH dataflows, ...):
  # default to _T wherever it is served, and rename it to lower case when it
  # still varies, so metadata = "light" keeps it. Before, such a column stayed upper case, was neither filtered nor kept,
  # and WASH_SCHOOLS returned primary, secondary and all schools as three
  # unlabelled rows per year (52 exact duplicates for WS_SCH_W-I in North
  # America). Same rule as Python's _clean_dataframe.
  handled <- c("REF_AREA", "INDICATOR", "TIME_PERIOD", "SEX", "AGE", "WEALTH_QUINTILE",
               "RESIDENCE", "MATERNAL_EDU_LVL", "EDUCATION_LEVEL", "DISABILITY_STATUS",
               "ETHNIC_GROUP")
  schema_dims <- if (!is.null(dataflow) && nzchar(dataflow)) {
    tryCatch(suppressMessages(dataflow_schema(dataflow)$dimensions),
             error = function(e) character(0))
  } else character(0)
  for (dim in setdiff(intersect(union(all_dims, schema_dims), names(df)), handled)) {
    dim_values <- unique(na.omit(df[[dim]]))
    if (length(dim_values) > 1 || (length(dim_values) == 1 && dim_values[1] != "_T")) {
      available_disaggregations <- c(available_disaggregations,
                                     paste0(tolower(dim), ": ", paste(dim_values, collapse = ", ")))
    }
    if (defaults && "_T" %in% dim_values) {
      df <- df[!is.na(df[[dim]]) & df[[dim]] == "_T", , drop = FALSE]
      applied_filters <- c(applied_filters, paste0(tolower(dim), ": _T (Default)"))
      note_default(dim, dim_values, "_T")
    }
    # Not with defaults = FALSE (raw = TRUE): the columns keep the names served.
    if (defaults && length(unique(na.omit(df[[dim]]))) > 1 && !(tolower(dim) %in% names(df))) {
      names(df)[names(df) == dim] <- tolower(dim)
    }
  }

  # Tell the user when a default dropped values the indicator serves, and
  # which. Before, a "Disaggregated data available" line listed every value
  # served, unsorted, without saying which the defaults had dropped.
  if (verbose) {
    if (length(default_notes) > 0) {
      message(paste(.format_default_note(indicator_code, default_notes), collapse = "\n"))
    }
    if (length(applied_filters) > 0) {
      message(sprintf("Applied filters: %s.", paste(applied_filters, collapse = "; ")))
    }
    if (length(skipped_filters) > 0) {
      message(sprintf("Skipped filters: %s.", paste(skipped_filters, collapse = "; ")))
    }
  }

  # Defaults keep only values that are served, so an empty frame here means a
  # selection the caller made matched nothing (Python and Stata: the same
  # status).
  if (rows_before_selection > 0 && nrow(df) == 0) {
    attr(df, "query_status") <- "filtered_to_empty"
  }
  return(df)
}

# =============================================================================
# #### 8. Schema Validation ####
# =============================================================================

#' @title Validate Data Against Schema
#' @description Checks if the data matches the expected schema for the dataflow.
#' @param df Data frame to validate
#' @param dataflow_id Dataflow ID
#' @return Validated data frame (warnings issued if mismatch)
#' @export
validate_unicef_schema <- function(df, dataflow_id) {
  # Ensure schema_sync.R is loaded
  if (!exists("load_dataflow_schema", mode = "function")) {
    script_file <- sys.frame(1)$ofile
    script_dir <- if (is.null(script_file)) "." else dirname(script_file)
    schema_path <- file.path(script_dir, "schema_sync.R")
    if (file.exists(schema_path)) {
      source(schema_path, local = FALSE)
    }
  }

  if (!exists("load_dataflow_schema", mode = "function")) {
    warning("Could not load schema validation functions. Skipping validation.")
    return(df)
  }

  expected_cols <- get_expected_columns(dataflow_id)
  if (length(expected_cols) == 0) return(df)

  missing_cols <- setdiff(expected_cols, names(df))
  if (length(missing_cols) > 0) {
    warning(sprintf("Data for %s is missing expected columns: %s",
                    dataflow_id, paste(missing_cols, collapse = ", ")))
  }

  return(df)
}


# -----------------------------------------------------------------------------
# Country codes the shipped list does not know (3.0.0)
# -----------------------------------------------------------------------------

.COUNTRY_LIST_ENV <- new.env(parent = emptyenv())

#' Codes in the shipped country and region lists, upper case
#'
#' `_unicefdata_countries.yaml` (the warehouse's CL_COUNTRY codelist:
#' countries and aggregates) plus `_unicefdata_regions.yaml`
#' (CL_WORLD_REGIONS, which has a few aggregates CL_COUNTRY lacks: WB_MI,
#' UNDEV_*). Python's `unknown_area_codes()` and Stata's
#' `_unicef_keep_countries` read the same two. Read once per session, line by
#' line (each block is one `  CODE: name` per line). `character(0)` when the
#' country list cannot be found.
#' @keywords internal
.shipped_area_codes <- function() {
  if (!is.null(.COUNTRY_LIST_ENV$codes)) return(.COUNTRY_LIST_ENV$codes)
  read_block <- function(f, block) {
    cands <- c(
      file.path(getwd(), "inst", "metadata", "current", f),
      file.path(getwd(), "..", "inst", "metadata", "current", f),
      file.path(getwd(), "r", "inst", "metadata", "current", f),
      system.file("metadata", "current", f, package = "unicefData", mustWork = FALSE)
    )
    cands <- cands[nzchar(cands) & file.exists(cands)]
    if (length(cands) == 0) return(character(0))
    lines <- tryCatch(readLines(cands[1], warn = FALSE, encoding = "UTF-8"),
                      error = function(e) character(0))
    start <- match(block, lines)
    if (is.na(start)) return(character(0))
    body <- lines[(start + 1L):length(lines)]
    stop_at <- which(!grepl("^\\s", body) & nzchar(body))
    if (length(stop_at) > 0) body <- body[seq_len(stop_at[1] - 1L)]
    hit <- regmatches(body, regexpr("^  [A-Za-z0-9_]+:", body))
    toupper(trimws(sub(":$", "", hit)))
  }
  codes <- read_block("_unicefdata_countries.yaml", "countries:")
  if (length(codes) > 0)
    codes <- unique(c(codes, read_block("_unicefdata_regions.yaml", "regions:")))
  .COUNTRY_LIST_ENV$codes <- codes
  codes
}

#' The requested codes the shipped country list does not have
#'
#' Case-insensitive. Empty when the list cannot be read, so a missing file
#' never produces a false warning. As Python's
#' `UNICEFSDMXClient.unknown_area_codes()` and Stata's
#' `_unicef_keep_countries`.
#' @keywords internal
.unknown_area_codes <- function(countries) {
  if (is.null(countries) || length(countries) == 0) return(character(0))
  known <- .shipped_area_codes()
  if (length(known) == 0) return(character(0))
  codes <- unique(trimws(as.character(countries)))
  codes <- codes[nzchar(codes)]
  codes[!toupper(codes) %in% known]
}

#' What an empty result marked `country_not_found` / `country_unknown` means
#' @keywords internal
.empty_country_message <- function(status, indicator, countries) {
  where <- paste(countries, collapse = ", ")
  ind <- paste(indicator, collapse = ", ")
  if (identical(status, "country_unknown")) {
    sprintf("%s: no data for %s, which is not in the country list shipped with unicefData (CL_COUNTRY). Check the code: ISO3, or an aggregate code (list_aggregates()).",
            ind, where)
  } else {
    # A known code with no data in any year (an unknown code is
    # country_unknown). The same words in Python and Stata.
    sprintf("%s: no data for %s in any year; other countries have data for this indicator.",
            ind, where)
  }
}

#' Give raw output the column names the API serves
#'
#' `unicefData(raw = TRUE)` works on `iso3`, `indicator`, `period` and
#' `value` internally; this restores `REF_AREA`, `INDICATOR`, `TIME_PERIOD`
#' and `OBS_VALUE`, the names Python and Stata return. Columns a wide pivot
#' or `simplify` removed are skipped.
#' @param df The frame.
#' @param country The served name of the country column: REF_AREA, or
#'   REF_AREA_ORIG in MG_FLOW (#226).
#' @keywords internal
.raw_served_names <- function(df, country = "REF_AREA") {
  served <- c("iso3", "indicator", "period", "value")
  names(served) <- c(country, "INDICATOR", "TIME_PERIOD", "OBS_VALUE")
  served <- served[served %in% names(df) & !names(served) %in% names(df)]
  if (length(served) == 0) return(df)
  dplyr::rename(df, dplyr::all_of(served))
}
