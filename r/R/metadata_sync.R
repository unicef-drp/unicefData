# =============================================================================
# metadata_sync.R - Sync consolidated metadata from SDMX API
# =============================================================================
# Version: 1.6.0 (2026-01-12)
# Author: João Pedro Azevedo (UNICEF)
#
# This module syncs all metadata from the UNICEF SDMX API and saves to YAML files
# with standardized watermarks matching Python format.
#
# Generated files:
#   - _unicefdata_dataflows.yaml   - Dataflow definitions
#   - _unicefdata_codelists.yaml   - Dimension codelists
#   - _unicefdata_countries.yaml   - Country ISO3 codes
#   - _unicefdata_regions.yaml     - Regional aggregate codes
#   - _unicefdata_indicators.yaml  - Indicator → dataflow mappings
#
# Usage:
#   source("R/metadata_sync.R")
#   sync_all_metadata()
#
# =============================================================================

# Note: Dependencies (httr, xml2, yaml) declared in DESCRIPTION
# Use namespaced calls: httr::GET(), xml2::read_xml(), yaml::read_yaml()

# =============================================================================
# Configuration
# =============================================================================

SDMX_BASE_URL <- "https://sdmx.data.unicef.org/ws/public/sdmxapi/rest"
AGENCY <- "UNICEF"
METADATA_VERSION <- "2.0.0"

# File names (matching Python convention)
FILE_DATAFLOWS <- "_unicefdata_dataflows.yaml"
FILE_INDICATORS <- "_unicefdata_indicators.yaml"
FILE_CODELISTS <- "_unicefdata_codelists.yaml"
FILE_COUNTRIES <- "_unicefdata_countries.yaml"
FILE_REGIONS <- "_unicefdata_regions.yaml"
FILE_SYNC_HISTORY <- "_unicefdata_sync_history.yaml"

# SDMX namespaces
SDMX_NS <- c(
  message = "http://www.sdmx.org/resources/sdmxml/schemas/v2_1/message",
  str = "http://www.sdmx.org/resources/sdmxml/schemas/v2_1/structure",
  com = "http://www.sdmx.org/resources/sdmxml/schemas/v2_1/common"
)

# =============================================================================
# Helper Functions
# =============================================================================

#' Where the sync functions write by default: the per-user cache
#'
#' Never the package's own tree, not even in a source checkout: that tree is
#' frozen from a vintage of the repository's root `metadata/` at a release
#' (D7, #234; `scripts/freeze_metadata.py`), and only Python's generator
#' writes root. Pass `output_dir` to write elsewhere.
#' @return Path to the user cache's `metadata/current/`, created if needed.
#' @keywords internal
.get_metadata_dir <- function() {
  # CRAN-compliant user cache via tools::R_user_dir()
  base_dir <- tools::R_user_dir("unicefData", "cache")
  path <- file.path(base_dir, "metadata", "current")
  if (!dir.exists(path)) {
    dir.create(path, recursive = TRUE, showWarnings = FALSE)
  }
  path
}

#' Create watermarked metadata structure
#' @param content_type Type of content
#' @param source_url Source URL
#' @param content Content list
#' @param counts Count statistics
#' @param extra_metadata Additional metadata fields
#' @return List with _metadata watermark and content
#' @keywords internal
.create_watermarked <- function(content_type, source_url, content, counts, extra_metadata = NULL) {
  metadata <- list(
    `_metadata` = c(
      list(
        platform = "R",
        version = METADATA_VERSION,
        synced_at = format(Sys.time(), "%Y-%m-%dT%H:%M:%SZ", tz = "UTC"),
        source = source_url,
        agency = AGENCY,
        content_type = content_type
      ),
      counts,
      extra_metadata
    )
  )
  c(metadata, content)
}

#' Load shared indicators from config/common_indicators.yaml
#' 
#' This ensures consistency across Python, R, and Stata platforms.
#' 
#' @return List of indicators or NULL if not found
#' @keywords internal
.load_shared_indicators <- function() {
  # Try to find the shared config file
  candidates <- c(
    file.path(getwd(), "..", "config", "common_indicators.yaml"),       # If in R/
    file.path(getwd(), "config", "common_indicators.yaml"),              # If in project root
    file.path(dirname(getwd()), "config", "common_indicators.yaml")      # If in R subdirectory
  )
  
  for (path in candidates) {
    if (file.exists(path)) {
      tryCatch({
        config <- yaml::read_yaml(path)
        if (!is.null(config$COMMON_INDICATORS)) {
          return(config$COMMON_INDICATORS)
        }
      }, error = function(e) {
        message(sprintf("Warning: Could not read shared config: %s", e$message))
      })
    }
  }
  
  NULL
}

#' Get fallback indicators if shared config not available
#' @return List of common indicators
#' @keywords internal
.get_fallback_indicators <- function() {
  list(
    CME_MRM0 = list(code = "CME_MRM0", name = "Neonatal mortality rate", dataflow = "CME", sdg = "3.2.2", unit = "Deaths per 1,000 live births"),
    CME_MRY0T4 = list(code = "CME_MRY0T4", name = "Under-5 mortality rate", dataflow = "CME", sdg = "3.2.1", unit = "Deaths per 1,000 live births"),
    NT_ANT_HAZ_NE2_MOD = list(code = "NT_ANT_HAZ_NE2_MOD", name = "Stunting prevalence (moderate + severe)", dataflow = "NUTRITION", sdg = "2.2.1", unit = "Percentage"),
    NT_ANT_WHZ_NE2 = list(code = "NT_ANT_WHZ_NE2", name = "Wasting prevalence (moderate + severe)", dataflow = "NUTRITION", sdg = "2.2.2", unit = "Percentage"),
    NT_ANT_WHZ_PO2_MOD = list(code = "NT_ANT_WHZ_PO2_MOD", name = "Overweight prevalence (moderate + severe)", dataflow = "NUTRITION", sdg = "2.2.2", unit = "Percentage"),
    ED_ANAR_L02 = list(code = "ED_ANAR_L02", name = "Adjusted net attendance rate, lower secondary", dataflow = "EDUCATION_UIS_SDG", sdg = "4.1.1", unit = "Percentage"),
    ED_CR_L1_UIS_MOD = list(code = "ED_CR_L1_UIS_MOD", name = "Completion rate, primary education", dataflow = "EDUCATION_UIS_SDG", sdg = "4.1.2", unit = "Percentage"),
    ED_CR_L2_UIS_MOD = list(code = "ED_CR_L2_UIS_MOD", name = "Completion rate, lower secondary education", dataflow = "EDUCATION_UIS_SDG", sdg = "4.1.2", unit = "Percentage"),
    ED_MAT_L2 = list(code = "ED_MAT_L2", name = "Minimum proficiency in mathematics, lower secondary", dataflow = "EDUCATION_UIS_SDG", sdg = "4.1.1", unit = "Percentage"),
    ED_READ_L2 = list(code = "ED_READ_L2", name = "Minimum proficiency in reading, lower secondary", dataflow = "EDUCATION_UIS_SDG", sdg = "4.1.1", unit = "Percentage"),
    IM_DTP3 = list(code = "IM_DTP3", name = "DTP3 immunisation coverage", dataflow = "IMMUNISATION", sdg = "3.b.1", unit = "Percentage"),
    IM_MCV1 = list(code = "IM_MCV1", name = "Measles 1st dose coverage", dataflow = "IMMUNISATION", sdg = "3.b.1", unit = "Percentage"),
    HVA_EPI_INF_RT = list(code = "HVA_EPI_INF_RT", name = "HIV incidence rate", dataflow = "HIV_AIDS", sdg = "3.3.1", unit = "Per 1,000 uninfected population"),
    `WS_PPL_W-SM` = list(code = "WS_PPL_W-SM", name = "Population using safely managed drinking water services", dataflow = "WASH_HOUSEHOLDS", sdg = "6.1.1", unit = "Percentage"),
    `WS_PPL_S-SM` = list(code = "WS_PPL_S-SM", name = "Population using safely managed sanitation services", dataflow = "WASH_HOUSEHOLDS", sdg = "6.2.1", unit = "Percentage"),
    `WS_PPL_H-B` = list(code = "WS_PPL_H-B", name = "Population with basic handwashing facilities", dataflow = "WASH_HOUSEHOLDS", sdg = "6.2.1", unit = "Percentage"),
    MNCH_ABR = list(code = "MNCH_ABR", name = "Adolescent birth rate", dataflow = "MNCH", sdg = "3.7.2", unit = "Births per 1,000 women aged 15-19"),
    MNCH_MMR = list(code = "MNCH_MMR", name = "Maternal mortality ratio", dataflow = "MNCH", sdg = "3.1.1", unit = "Deaths per 100,000 live births"),
    MNCH_SAB = list(code = "MNCH_SAB", name = "Skilled attendant at birth", dataflow = "MNCH", sdg = "3.1.2", unit = "Percentage"),
    PT_CHLD_Y0T4_REG = list(code = "PT_CHLD_Y0T4_REG", name = "Birth registration (children under 5)", dataflow = "PT", sdg = "16.9.1", unit = "Percentage"),
    `PT_CHLD_1-14_PS-PSY-V_CGVR` = list(code = "PT_CHLD_1-14_PS-PSY-V_CGVR", name = "Children experiencing violent discipline", dataflow = "PT", sdg = "16.2.1", unit = "Percentage"),
    `PT_F_20-24_MRD_U18_TND` = list(code = "PT_F_20-24_MRD_U18_TND", name = "Child marriage (women married by 18)", dataflow = "PT_CM", sdg = "5.3.1", unit = "Percentage"),
    `PT_F_15-49_FGM` = list(code = "PT_F_15-49_FGM", name = "Female genital mutilation prevalence (15-49)", dataflow = "PT_FGM", sdg = "5.3.2", unit = "Percentage"),
    ECD_CHLD_LMPSL = list(code = "ECD_CHLD_LMPSL", name = "Children developmentally on track", dataflow = "ECD", sdg = "4.2.1", unit = "Percentage"),
    `PV_CHLD_DPRV-S-L1-HS` = list(code = "PV_CHLD_DPRV-S-L1-HS", name = "Children in severe deprivation (health and shelter)", dataflow = "CHLD_PVTY", sdg = "1.2.1", unit = "Percentage")
  )
}

#' Save YAML with proper formatting
#' @param filename Filename
#' @param data Data to save
#' @param output_dir Output directory
#' @param ... Passed to [yaml::as.yaml()] (e.g. `handlers`, `precision`)
#' @keywords internal
.save_yaml <- function(filename, data, output_dir, ...) {
  filepath <- file.path(output_dir, filename)
  yaml_content <- yaml::as.yaml(data, indent.mapping.sequence = TRUE, ...)
  # Standardize null representation: use 'null' instead of '~' (matching Python)
  yaml_content <- gsub(": ~$", ": null", yaml_content)
  yaml_content <- gsub(": ~\n", ": null\n", yaml_content)
  # Remove trailing newlines and use cat to avoid extra newline from writeLines
  yaml_content <- sub("\n+$", "", yaml_content)
  # Ensure UTF-8 encoding when writing (important for special characters from API)
  con <- file(filepath, "w", encoding = "UTF-8")
  on.exit(close(con))
  cat(yaml_content, "\n", file = con, sep = "")
  invisible(filepath)
}

#' Fetch with retries
#' @param url URL to fetch
#' @param max_retries Number of retries
#' @return Response content or NULL
#' @keywords internal
.fetch_with_retry <- function(url, max_retries = 3) {
  ua <- httr::user_agent("unicefData-R/1.0")
  
  for (attempt in seq_len(max_retries)) {
    tryCatch({
      response <- httr::GET(url, ua, httr::timeout(120))
      
      if (httr::status_code(response) == 404) {
        return(NULL)
      }
      
      httr::stop_for_status(response)
      return(httr::content(response, as = "text", encoding = "UTF-8"))
      
    }, error = function(e) {
      if (attempt < max_retries) {
        message(sprintf("  Attempt %d failed: %s. Retrying...", attempt, e$message))
        Sys.sleep(2^(attempt - 1))
      } else {
        warning(sprintf("Failed after %d attempts: %s", max_retries, e$message))
        return(NULL)
      }
    })
  }
  
  NULL
}

# =============================================================================
# Sync Functions
# =============================================================================

#' Sync dataflow definitions
#' @param verbose Print progress
#' @param output_dir Output directory
#' @return List of dataflows
#' @export
sync_dataflows <- function(verbose = TRUE, output_dir = NULL) {
  if (is.null(output_dir)) output_dir <- .get_metadata_dir()
  
  if (verbose) message("  Fetching dataflows...")
  
  url <- paste0(SDMX_BASE_URL, "/dataflow/", AGENCY, "?references=none&detail=full")
  xml_content <- .fetch_with_retry(url)
  
  if (is.null(xml_content)) {
    warning("Failed to fetch dataflows")
    return(list())
  }
  
  doc <- xml2::read_xml(xml_content)
  
  # Register namespaces
  ns <- xml2::xml_ns(doc)
  
  # Find all Dataflow elements
  df_nodes <- xml2::xml_find_all(doc, ".//str:Dataflow", ns)
  
  dataflows <- list()
  for (node in df_nodes) {
    df_id <- xml2::xml_attr(node, "id")
    agency <- xml2::xml_attr(node, "agencyID") %||% AGENCY
    version <- xml2::xml_attr(node, "version") %||% "1.0"
    
    name_node <- xml2::xml_find_first(node, ".//com:Name", ns)
    name <- if (!is.na(name_node)) xml2::xml_text(name_node) else df_id
    
    desc_node <- xml2::xml_find_first(node, ".//com:Description", ns)
    description <- if (!is.na(desc_node)) xml2::xml_text(desc_node) else NA
    
    dataflows[[df_id]] <- list(
      id = df_id,
      name = name,
      agency = agency,
      version = version,
      description = if (is.na(description)) NULL else description,
      dimensions = NULL,
      indicators = NULL,
      last_updated = format(Sys.time(), "%Y-%m-%dT%H:%M:%SZ", tz = "UTC")
    )
  }
  
  # Save with watermark
  data <- .create_watermarked(
    content_type = "dataflows",
    source_url = url,
    content = list(dataflows = dataflows),
    counts = list(total_dataflows = length(dataflows))
  )
  .save_yaml(FILE_DATAFLOWS, data, output_dir)
  
  if (verbose) message(sprintf("    Found %d dataflows", length(dataflows)))
  
  dataflows
}

#' Fetch a single codelist
#' @param codelist_id Codelist ID
#' @return List with codes and metadata
#' @keywords internal
.fetch_codelist <- function(codelist_id) {
  url <- paste0(SDMX_BASE_URL, "/codelist/", AGENCY, "/", codelist_id, "/latest")
  xml_content <- .fetch_with_retry(url)
  
  if (is.null(xml_content)) {
    return(NULL)
  }
  
  doc <- xml2::read_xml(xml_content)
  ns <- xml2::xml_ns(doc)
  
  # Get codelist name
  cl_name_node <- xml2::xml_find_first(doc, ".//str:Codelist/com:Name", ns)
  codelist_name <- if (!is.na(cl_name_node)) xml2::xml_text(cl_name_node) else codelist_id
  
  # Find all Code elements
  code_nodes <- xml2::xml_find_all(doc, ".//str:Code", ns)
  
  codes <- list()
  for (node in code_nodes) {
    code_id <- xml2::xml_attr(node, "id")
    name_node <- xml2::xml_find_first(node, ".//com:Name", ns)
    name <- if (!is.na(name_node)) xml2::xml_text(name_node) else code_id
    codes[[code_id]] <- name
  }
  
  list(
    id = codelist_id,
    name = codelist_name,
    agency = AGENCY,
    version = "latest",
    codes = codes,
    last_updated = format(Sys.time(), "%Y-%m-%dT%H:%M:%SZ", tz = "UTC")
  )
}

#' Sync codelists (excluding countries/regions)
#' @param codelist_ids Vector of codelist IDs
#' @param verbose Print progress
#' @param output_dir Output directory
#' @return List of codelists
#' @export
sync_codelists <- function(codelist_ids = NULL, verbose = TRUE, output_dir = NULL) {
  if (is.null(output_dir)) output_dir <- .get_metadata_dir()
  
  if (is.null(codelist_ids)) {
    codelist_ids <- c(
      "CL_AGE",
      "CL_WEALTH_QUINTILE",
      "CL_RESIDENCE",
      "CL_UNIT_MEASURE",
      "CL_OBS_STATUS"
    )
  }
  
  if (verbose) message("  Fetching codelists...")
  
  codelists <- list()
  codes_per_list <- list()
  
  for (cl_id in codelist_ids) {
    tryCatch({
      cl <- .fetch_codelist(cl_id)
      if (!is.null(cl)) {
        codelists[[cl_id]] <- cl
        codes_per_list[[cl_id]] <- length(cl$codes)
      }
    }, error = function(e) {
      if (verbose) message(sprintf("    Warning: Could not fetch %s: %s", cl_id, e$message))
    })
  }
  
  # Save with watermark
  data <- .create_watermarked(
    content_type = "codelists",
    source_url = paste0(SDMX_BASE_URL, "/codelist/", AGENCY),
    content = list(codelists = codelists),
    counts = list(
      total_codelists = length(codelists),
      codes_per_list = codes_per_list
    )
  )
  .save_yaml(FILE_CODELISTS, data, output_dir)
  

  if (verbose) message(sprintf("    Found %d codelists", length(codelists)))
  
  codelists
}

#' Sync country codes from CL_COUNTRY
#' @param verbose Print progress
#' @param output_dir Output directory
#' @return Named list of countries (code -> name)
#' @export
sync_countries <- function(verbose = TRUE, output_dir = NULL) {
  if (is.null(output_dir)) output_dir <- .get_metadata_dir()
  
  if (verbose) message("  Fetching country codes...")
  
  cl <- .fetch_codelist("CL_COUNTRY")
  
  countries <- list()
  codelist_name <- NULL
  if (!is.null(cl)) {
    countries <- cl$codes
    codelist_name <- cl$name
  }
  
  # Save with watermark
  data <- .create_watermarked(
    content_type = "countries",
    source_url = paste0(SDMX_BASE_URL, "/codelist/", AGENCY, "/CL_COUNTRY/latest"),
    content = list(countries = countries),
    counts = list(total_countries = length(countries)),
    extra_metadata = list(codelist_id = "CL_COUNTRY", codelist_name = codelist_name)
  )
  .save_yaml(FILE_COUNTRIES, data, output_dir)
  
  if (verbose) message(sprintf("    Found %d country codes", length(countries)))
  
  countries
}

#' Sync regional codes from CL_WORLD_REGIONS
#' @param verbose Print progress
#' @param output_dir Output directory
#' @return Named list of regions (code -> name)
#' @export
sync_regions <- function(verbose = TRUE, output_dir = NULL) {
  if (is.null(output_dir)) output_dir <- .get_metadata_dir()
  
  if (verbose) message("  Fetching regional codes...")
  
  cl <- .fetch_codelist("CL_WORLD_REGIONS")
  
  regions <- list()
  codelist_name <- NULL
  if (!is.null(cl)) {
    regions <- cl$codes
    codelist_name <- cl$name
  }
  
  # Save with watermark
  data <- .create_watermarked(
    content_type = "regions",
    source_url = paste0(SDMX_BASE_URL, "/codelist/", AGENCY, "/CL_WORLD_REGIONS/latest"),
    content = list(regions = regions),
    counts = list(total_regions = length(regions)),
    extra_metadata = list(codelist_id = "CL_WORLD_REGIONS", codelist_name = codelist_name)
  )
  .save_yaml(FILE_REGIONS, data, output_dir)
  
  if (verbose) message(sprintf("    Found %d regional codes", length(regions)))
  
  regions
}

# RDM-owned keys of _unicefdata_indicators.yaml. Only the Python RDM sync
# creates them; rebuilding the catalog must carry them over (#287). The same
# set as Python's _RDM_RECORD_KEYS (rdm_client.py) and Stata's
# _unicef_rdm_preserve.ado, which also keeps any aggregation_*, is_* and
# name_xx key, and sdg_target.
.RDM_PRESERVE_KEYS <- c(
  "rdm_id", "rdm_code", "rdm_published",
  "definition", "numerator", "denominator",
  "aggregation_method", "aggregation_population", "additional_details",
  "sector", "domain", "subdomain",
  "indicator_type", "custodian", "co_custodians",
  "data_sources", "tags",
  "is_sdg", "is_sowc", "is_covid", "is_emergency",
  "is_countdown2030", "is_unicef_custodian", "sp_indicator",
  "related_indicators", "name_fr", "name_es", "name_ar",
  "sdg_target"
)

#' Is this an RDM-owned key of the indicator catalog?
#' @param key Key name
#' @return Logical
#' @keywords internal
.is_rdm_key <- function(key) {
  key %in% .RDM_PRESERVE_KEYS ||
    grepl("^(aggregation_|is_)", key) ||
    grepl("^name_[a-z]{2}$", key)
}

#' Is a YAML value null or empty?
#' @param x Value
#' @return Logical
#' @keywords internal
.yaml_value_empty <- function(x) {
  is.null(x) || length(x) == 0 ||
    (length(x) == 1 && is.atomic(x) && (is.na(x) || identical(x, "")))
}

#' Is a text value null, missing or blank?
#'
#' The empty test of the RDM sync's fill-only-if-empty rule (Python
#' `rdm_client._is_empty`): `NULL`, `NA`, or a string of only whitespace.
#' @param x Value
#' @return Logical
#' @keywords internal
.text_empty <- function(x) {
  is.null(x) || length(x) == 0 ||
    (length(x) == 1 && is.atomic(x) && (is.na(x) || (is.character(x) && !nzchar(trimws(x)))))
}

#' Carry RDM enrichment from the existing catalog into a rebuilt one
#'
#' Follows Stata's `_unicef_rdm_preserve`: for each indicator in both, an RDM
#' key missing from the new entry is appended, an RDM key that is null or
#' empty in the new entry takes the old value, and a real new value wins.
#' Indicators that are only in the old file are not added back. Then, as the
#' RDM sync does, an empty `description` takes the entry's RDM `definition`.
#' The `rdm_*` keys of the old `_metadata` header are returned for the new
#' header.
#'
#' @param indicators Named list of rebuilt indicator entries
#' @param old_file Path of the existing `_unicefdata_indicators.yaml`
#' @return List with `indicators`, `header` (old `rdm_*` header keys) and
#'   `preserved` (number of indicators that received at least one key)
#' @keywords internal
.preserve_rdm_enrichment <- function(indicators, old_file) {
  none <- list(indicators = indicators, header = list(), preserved = 0L)
  if (!file.exists(old_file)) return(none)
  old <- tryCatch(yaml::read_yaml(old_file), error = function(e) NULL)
  if (!is.list(old) || !is.list(old[["indicators"]])) return(none)

  preserved <- 0L
  for (code in intersect(names(indicators), names(old[["indicators"]]))) {
    old_entry <- old[["indicators"]][[code]]
    if (!is.list(old_entry)) next
    entry <- indicators[[code]]
    carried <- FALSE
    for (key in names(old_entry)[vapply(names(old_entry), .is_rdm_key, logical(1))]) {
      if (key %in% names(entry) && !.yaml_value_empty(entry[[key]])) next
      if (key %in% names(entry) && .yaml_value_empty(old_entry[[key]])) next
      entry[key] <- list(old_entry[[key]])
      carried <- TRUE
    }
    # The RDM sync's fill-only-if-empty rule (Python rdm_client): an empty
    # description takes the RDM definition. Without it, a rebuild empties the
    # descriptions the RDM sync had filled.
    if (.text_empty(entry[["description"]]) && !.text_empty(entry[["definition"]])) {
      entry["description"] <- list(entry[["definition"]])
    }
    if (carried) preserved <- preserved + 1L
    indicators[[code]] <- entry
  }

  header <- old[["_metadata"]]
  header <- if (is.list(header)) header[grepl("^rdm_", names(header))] else list()
  list(indicators = indicators, header = header, preserved = preserved)
}

#' Primary dataflow of an indicator in the comprehensive metadata
#'
#' The first dataflow listed (`dataflows` puts specific dataflows first and
#' `GLOBAL_DATAFLOW` last; a single dataflow may be a plain string), else
#' `dataflow`. Tier-2 codes have none and get `NULL`. Same rule as Python's
#' `primary_dataflow()`.
#'
#' @param info Metadata entry of one indicator
#' @return Character scalar or NULL
#' @keywords internal
.primary_dataflow <- function(info) {
  dfs <- info[["dataflows"]]
  if (is.null(dfs)) dfs <- info[["dataflow"]]
  dfs <- as.character(unlist(dfs, use.names = FALSE))
  dfs <- trimws(dfs[!is.na(dfs)])
  dfs <- dfs[nzchar(dfs)]
  if (length(dfs) == 0) return(NULL)
  dfs[[1]]
}

#' Group catalog codes by their dataflow
#'
#' @param indicators Named list of catalog entries
#' @return Named list (dataflow -> list of codes), sorted by dataflow; codes
#'   without a dataflow are left out
#' @keywords internal
.indicators_by_dataflow <- function(indicators) {
  out <- list()
  for (code in names(indicators)) {
    df_id <- indicators[[code]][["dataflow"]]
    if (is.null(df_id) || length(df_id) != 1 || is.na(df_id) || !nzchar(df_id)) next
    out[[df_id]] <- c(out[[df_id]], code)
  }
  if (length(out) == 0) return(list())
  out <- out[sort(names(out), method = "radix")]
  lapply(out, as.list)
}

#' Sync the indicator catalog (_unicefdata_indicators.yaml)
#'
#' Builds one entry per indicator in the comprehensive indicator metadata
#' (`_unicefdata_indicators_metadata.yaml`), as Python's `sync_indicators()`
#' does, then carries over the RDM enrichment (`rdm_id`, `definition`,
#' `is_sdg`, ...) of the existing file, which only the Python RDM sync can
#' create. Until 3.0.1 the catalog was rebuilt from the 25 curated indicators
#' in `config/common_indicators.yaml` and the RDM keys were dropped.
#'
#' Each entry's `dataflow` is the indicator's primary dataflow, the first one
#' the metadata lists, or `null` for tier-2 indicators, which have no data.
#' Until 3.0.1 it was `GLOBAL_DATAFLOW` for every entry. When `output_dir`
#' has no catalog yet, the RDM fields are taken from the copy shipped with
#' the package.
#'
#' The metadata is read from `output_dir` first, then from the usual
#' locations. If none is found and a catalog already exists, it is left
#' unchanged; if there is no catalog either, the curated list is used.
#'
#' @param dataflows Unused; kept for compatibility
#' @param verbose Print progress
#' @param output_dir Output directory
#' @return List with indicators and indicators_by_dataflow
#' @export
sync_indicators <- function(dataflows = NULL, verbose = TRUE, output_dir = NULL) {
  if (is.null(output_dir)) output_dir <- .get_metadata_dir()
  out_file <- file.path(output_dir, FILE_INDICATORS)

  if (verbose) message("  Building indicator catalog from comprehensive metadata...")

  meta_file <- file.path(output_dir, "_unicefdata_indicators_metadata.yaml")
  meta <- NULL
  if (file.exists(meta_file)) {
    meta <- tryCatch(yaml::read_yaml(meta_file)[["indicators"]], error = function(e) NULL)
  }
  if (is.null(meta)) meta <- .load_indicators_metadata_yaml()

  indicators <- list()
  source_label <- "comprehensive_metadata"
  if (is.null(meta) || length(meta) == 0) {
    if (file.exists(out_file)) {
      warning("No comprehensive indicator metadata found; ",
              FILE_INDICATORS, " left unchanged.")
      existing <- yaml::read_yaml(out_file)[["indicators"]]
      return(list(indicators = existing,
                  indicators_by_dataflow = .indicators_by_dataflow(existing)))
    }
    warning("No comprehensive indicator metadata found; using the curated list.")
    meta <- .load_shared_indicators()
    if (is.null(meta) || length(meta) == 0) meta <- .get_fallback_indicators()
    source_label <- "config"
  }

  # Same fields and order as Python's IndicatorMetadata entries
  for (ind_code in names(meta)) {
    info <- meta[[ind_code]]
    indicators[[ind_code]] <- list(
      code = ind_code,
      name = info[["name"]] %||% ind_code,
      dataflow = .primary_dataflow(info),
      sdg_target = info[["sdg_target"]] %||% info[["sdg"]],
      unit = info[["unit"]],
      description = info[["description"]],
      dimensions = NULL,
      source = source_label
    )
  }

  # RDM fields come from the existing catalog, else from the shipped copy
  old_file <- out_file
  if (!file.exists(old_file)) {
    old_file <- system.file("metadata", "current", FILE_INDICATORS, package = "unicefData")
  }
  kept <- .preserve_rdm_enrichment(indicators, old_file)
  indicators <- kept$indicators

  indicators_by_dataflow <- .indicators_by_dataflow(indicators)
  n_without <- sum(vapply(indicators, function(x) is.null(x[["dataflow"]]), logical(1)))

  # indicators_per_dataflow goes last: Stata looks for rdm_synced_at in the
  # first 40 lines of the file, so the rdm_* keys must come before it.
  data <- .create_watermarked(
    content_type = "indicators",
    source_url = "unicefdata.config + SDMX API",
    content = list(indicators = indicators),
    counts = list(
      total_indicators = length(indicators),
      dataflows_covered = length(indicators_by_dataflow),
      indicators_without_dataflow = n_without
    ),
    extra_metadata = c(
      kept$header,
      list(indicators_per_dataflow = lapply(indicators_by_dataflow, length))
    )
  )
  .save_yaml(FILE_INDICATORS, data, output_dir,
             handlers = list(logical = yaml::verbatim_logical,
                             character = .quote_yaml11_number),
             precision = 15)

  if (verbose) message(sprintf(
    "    Cataloged %d indicators (RDM enrichment kept for %d)",
    length(indicators), kept$preserved))

  list(indicators = indicators, indicators_by_dataflow = indicators_by_dataflow)
}

# =============================================================================
# Main Sync Function
# =============================================================================

#' Sync all metadata from UNICEF SDMX API
#'
#' Downloads dataflows, codelists, countries, regions, indicator
#' definitions, and optionally dataflow schemas, saving them as YAML files 
#' with standardized watermarks.
#'
#' @param verbose Print progress messages
#' @param output_dir Output directory (default: R/metadata/current/)
#' @param include_schemas Sync dataflow schemas (default: TRUE). This generates
#'   dataflow_index.yaml and individual dataflow YAML files in dataflows/
#' @param include_sample_values Include sample values in schemas (default: TRUE)
#' @return List with sync summary
#' @export
#'
#' @examples
#' \dontrun{
#' # Sync all metadata including schemas
#' results <- sync_all_metadata()
#'
#' # Sync without schemas (faster)
#' results <- sync_all_metadata(include_schemas = FALSE)
#'
#' # Sync with custom output directory
#' results <- sync_all_metadata(output_dir = "./my_metadata/")
#' }
sync_all_metadata <- function(verbose = TRUE, output_dir = NULL, 
                               include_schemas = TRUE, include_sample_values = TRUE) {
  if (is.null(output_dir)) output_dir <- .get_metadata_dir()
  
  results <- list(
    synced_at = format(Sys.time(), "%Y-%m-%dT%H:%M:%SZ", tz = "UTC"),
    output_dir = output_dir,
    dataflows = 0,
    codelists = 0,
    countries = 0,
    regions = 0,
    indicators = 0,
    schemas = NULL,
    schemas_failed = NULL,
    files_created = character(),
    errors = character()
  )
  
  if (verbose) {
    message(strrep("=", 80))
    message("UNICEF Metadata Sync (R)")
    message(strrep("=", 80))
    message(sprintf("Output location: %s", output_dir))
    message(sprintf("Timestamp: %s", results$synced_at))
    message(strrep("-", 80))
  }
  
  # 1. Sync dataflows
  tryCatch({
    dataflows <- sync_dataflows(verbose = verbose, output_dir = output_dir)
    results$dataflows <- length(dataflows)
    results$files_created <- c(results$files_created, FILE_DATAFLOWS)
  }, error = function(e) {
    results$errors <<- c(results$errors, paste("Dataflows:", e$message))
    if (verbose) message(sprintf("    Error: %s", e$message))
  })

  # 2. Sync codelists
  tryCatch({
    codelists <- sync_codelists(verbose = verbose, output_dir = output_dir)
    results$codelists <- length(codelists)
    results$files_created <- c(results$files_created, FILE_CODELISTS)
  }, error = function(e) {
    results$errors <<- c(results$errors, paste("Codelists:", e$message))
    if (verbose) message(sprintf("    Error: %s", e$message))
  })

  # 3. Sync countries
  tryCatch({
    countries <- sync_countries(verbose = verbose, output_dir = output_dir)
    results$countries <- length(countries)
    results$files_created <- c(results$files_created, FILE_COUNTRIES)
  }, error = function(e) {
    results$errors <<- c(results$errors, paste("Countries:", e$message))
    if (verbose) message(sprintf("    Error: %s", e$message))
  })

  # 4. Sync regions
  tryCatch({
    regions <- sync_regions(verbose = verbose, output_dir = output_dir)
    results$regions <- length(regions)
    results$files_created <- c(results$files_created, FILE_REGIONS)
  }, error = function(e) {
    results$errors <<- c(results$errors, paste("Regions:", e$message))
    if (verbose) message(sprintf("    Error: %s", e$message))
  })

  # 5. Sync indicators
  tryCatch({
    ind_result <- sync_indicators(verbose = verbose, output_dir = output_dir)
    results$indicators <- length(ind_result$indicators)
    results$files_created <- c(results$files_created, FILE_INDICATORS)
  }, error = function(e) {
    results$errors <<- c(results$errors, paste("Indicators:", e$message))
    if (verbose) message(sprintf("    Error: %s", e$message))
  })

  # 6. Sync dataflow schemas (if requested)
  if (include_schemas) {
    tryCatch({
      # Source the schema_sync.R if not already loaded
      schema_sync_path <- file.path(dirname(sys.frame(1)$ofile %||% "."), "schema_sync.R")
      if (!file.exists(schema_sync_path)) {
        # Try relative to output_dir
        schema_sync_path <- file.path(dirname(output_dir), "..", "schema_sync.R")
      }
      if (!file.exists(schema_sync_path)) {
        # Try relative to working directory
        schema_sync_path <- file.path(getwd(), "schema_sync.R")
      }
      if (!file.exists(schema_sync_path)) {
        schema_sync_path <- file.path(getwd(), "R", "schema_sync.R")
      }

      if (file.exists(schema_sync_path)) {
        source(schema_sync_path, local = FALSE)
      }

      if (exists("sync_dataflow_schemas")) {
        if (verbose) message("  Syncing dataflow schemas...")
        schema_result <- sync_dataflow_schemas(
          output_dir = output_dir,
          verbose = verbose,
          include_sample_values = include_sample_values
        )
        results$schemas <- schema_result$success
        results$schemas_failed <- schema_result$failed
        results$files_created <- c(results$files_created, "dataflow_index.yaml", "dataflows/")
      } else {
        if (verbose) message("  Warning: sync_dataflow_schemas not available")
      }
    }, error = function(e) {
      results$errors <<- c(results$errors, paste("Schemas:", e$message))
      if (verbose) message(sprintf("    Error syncing schemas: %s", e$message))
    })
  }

  # Summary
  if (verbose) {
    message(strrep("-", 80))
    message("Sync Complete:")
    message(sprintf("  - %s - %d dataflows", FILE_DATAFLOWS, results$dataflows))
    message(sprintf("  - %s - %d codelists", FILE_CODELISTS, results$codelists))
    message(sprintf("  - %s - %d countries", FILE_COUNTRIES, results$countries))
    message(sprintf("  - %s - %d regions", FILE_REGIONS, results$regions))
    message(sprintf("  - %s - %d indicators", FILE_INDICATORS, results$indicators))
    if (!is.null(results$schemas)) {
      schema_msg <- sprintf("  - dataflow_index.yaml + dataflows/ - %d schemas", results$schemas)
      if (!is.null(results$schemas_failed) && results$schemas_failed > 0) {
        schema_msg <- paste0(schema_msg, sprintf(" (%d failed)", results$schemas_failed))
      }
      message(schema_msg)
    }
    if (length(results$errors) > 0) {
      message(sprintf("  Errors: %d", length(results$errors)))
      for (err in results$errors) {
        message(sprintf("    - %s", err))
      }
    }
    message(strrep("=", 80))
  }

  invisible(results)
}

# =============================================================================
# Null coalescing operator (if not already defined)
# =============================================================================
if (!exists("%||%")) {
  `%||%` <- function(x, y) if (is.null(x) || is.na(x)) y else x
}

# =============================================================================
# RDM reference-store refresh (alignment plan R1 - the sync(rdm) twin)
# =============================================================================

#' Re-fetch the shipped RDM reference stores
#'
#' [sync_indicators()] (and so [sync_all_metadata()]) carries the rdm_*
#' enrichment of the existing catalog over, but no R function can create it -
#' only the Python RDM sync stamps those keys. When the installed
#' registry is stale or pre-RDM, the honest refresh is to pull the shipped
#' stores again, exactly like Stata's `unicefdata, sync(rdm)`.
#'
#' Fetches the four RDM stores the R package ships (`_unicefdata_indicators`,
#' `_unicefdata_indicator_details`, `_unicefdata_rdm_vocabulary`,
#' `_unicefdata_rdm_reference_only`) into `output_dir`. Fetching them is this
#' function's ENTIRE job, so zero stores fetched is an error, and a partial
#' fetch warns with the failed names - never partial-silent.
#'
#' @param from Source: a local directory holding the stores (e.g. a checkout's
#'   `stata/src/_`), or a base URL. Default: the canonical raw GitHub tree.
#' @param output_dir Destination directory (default: the package metadata dir).
#' @param verbose Print progress (default TRUE).
#' @return (invisibly) list with `installed`, `failed`, `files`, `source`.
#' @export
#' @examples
#' \dontrun{
#' sync_rdm()
#' sync_rdm(from = "path/to/unicefData/stata/src/_")
#' }
sync_rdm <- function(from = NULL,
                     output_dir = NULL,
                     verbose = TRUE) {
  if (is.null(output_dir)) output_dir <- .get_metadata_dir()
  if (is.null(from)) {
    from <- "https://raw.githubusercontent.com/unicef-drp/unicefData/main/stata/src/_"
  }

  rdm_files <- c(
    "_unicefdata_indicators.yaml",
    "_unicefdata_indicator_details.yaml",
    "_unicefdata_rdm_vocabulary.yaml",
    "_unicefdata_rdm_reference_only.yaml"
  )

  # Classify the source explicitly (Copilot review on #180): remote iff it
  # looks like a URL, local iff the directory exists - a mistyped path must
  # fail fast with an actionable message, not crawl through four httr
  # timeouts and an opaque zero-fetch error.
  remote_source <- grepl("^https?://", from)
  local_source <- !remote_source && dir.exists(from)
  if (!remote_source && !local_source) {
    stop(sprintf(
      "sync_rdm: from = '%s' is neither an existing directory nor an http(s) URL",
      from
    ), call. = FALSE)
  }
  if (verbose) {
    message(sprintf("Refreshing RDM stores from %s source: %s",
                    if (local_source) "local" else "remote", from))
  }
  if (!dir.exists(output_dir)) {
    dir.create(output_dir, recursive = TRUE, showWarnings = FALSE)
  }

  installed <- character(0)
  failed <- character(0)
  for (f in rdm_files) {
    ok <- FALSE
    if (local_source) {
      src_path <- file.path(from, f)
      if (file.exists(src_path)) {
        ok <- file.copy(src_path, file.path(output_dir, f), overwrite = TRUE)
      }
    } else {
      url <- paste0(sub("/+$", "", from), "/", f)
      ok <- tryCatch({
        resp <- httr::GET(url, httr::user_agent("unicefData-R/1.0"),
                          httr::timeout(120))
        if (httr::status_code(resp) == 200) {
          body <- httr::content(resp, as = "raw")
          if (length(body) > 0) {
            writeBin(body, file.path(output_dir, f))
            TRUE
          } else FALSE
        } else FALSE
      }, error = function(e) FALSE)
    }
    if (ok) {
      installed <- c(installed, f)
      if (verbose) message(sprintf("  OK %s", f))
    } else {
      failed <- c(failed, f)
      if (verbose) message(sprintf("  FAILED %s", f))
    }
  }

  if (length(installed) == 0) {
    stop(sprintf(
      "sync_rdm: none of the %d RDM stores could be fetched from %s - check the connection, or pass from = <path-to>/stata/src/_",
      length(rdm_files), from
    ), call. = FALSE)
  }
  if (length(failed) > 0) {
    warning(sprintf("sync_rdm: %d store(s) not fetched: %s",
                    length(failed), paste(failed, collapse = ", ")),
            call. = FALSE)
  }
  if (verbose) {
    message(sprintf("RDM refresh complete: %d installed, %d failed -> %s",
                    length(installed), length(failed), output_dir))
  }
  invisible(list(installed = length(installed),
                 failed = length(failed),
                 files = installed,
                 source = from))
}

