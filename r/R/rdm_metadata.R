# =============================================================================
# rdm_metadata.R - RDM indicator reference-metadata enrichment
# =============================================================================
#
# PURPOSE:
#   Surface the UNICEF Reference Data Management (RDM, https://rdmapi.unicef.org)
#   indicator metadata that the sync pipeline bakes into
#   metadata/current/_unicefdata_indicators.yaml (short fields) and
#   metadata/current/_unicefdata_indicator_details.yaml (long-form texts).
#
#   Offline-first: the package never calls the RDM API at query time. Both
#   files ship inside the package (inst/metadata/current/). For stale installs
#   that predate the shipped details file, the long-form file is downloaded
#   once from the repository as a last resort and cached under
#   tools::R_user_dir("unicefData", "cache").
#
# STRUCTURE:
#   1. Configuration & Cache
#   2. YAML Loaders (offline-first)
#   3. Enrichment Columns (add_metadata = "rdm", "definition", ...)
#   4. unicefDescribe() - full indicator record
#
# See docs/RDM_INTEGRATION_PLAN.md and docs/RDM_API_REFERENCE.md.
# =============================================================================


# =============================================================================
# #### 1. Configuration & Cache ####
# =============================================================================

RDM_INDICATORS_FILENAME <- "_unicefdata_indicators.yaml"
RDM_DETAILS_FILENAME <- "_unicefdata_indicator_details.yaml"
RDM_DETAILS_URL <- "https://raw.githubusercontent.com/unicef-drp/unicefData/main/metadata/current/_unicefdata_indicator_details.yaml"

# Reference-only RDM records: indicators RDM knows but SDMX has no data for
# (unpublished in RDM, so absent from the GLOBAL_DATAFLOW codelist the registry
# is built from). Published indicators name them as related indicators, so
# without this store unicefInfo() dead-ended on a link the package itself
# rendered (roadmap pass 3d, item 1). Every entry carries has_sdmx: FALSE and
# fuses the short and long-form fields - these codes have neither a registry
# row nor a details-file sibling.
RDM_REFERENCE_ONLY_FILENAME <- "_unicefdata_rdm_reference_only.yaml"

# RDM enrichment vocabulary accepted by add_metadata (in addition to the
# country-level keywords handled by add_country_metadata()). "unit" surfaces
# the indicator-registry unit of measure (matching the Python package).
RDM_METADATA_KEYWORDS <- c(
  "definition", "sector", "domain", "custodian", "data_sources", "sdg", "unit"
)

# Convenience group expanded from add_metadata = "rdm" (parity with the
# Python RDM_METADATA_GROUP): deliberately excludes "sdg" and "unit".
RDM_METADATA_GROUP <- c(
  "definition", "sector", "domain", "custodian", "data_sources"
)

# Boolean classification flags shown by unicefDescribe(); the "sdg"
# add_metadata keyword adds only is_sdg (matching the Python package)
RDM_FLAG_COLUMNS <- c(
  "is_sdg", "is_sowc", "is_covid", "is_emergency",
  "is_countdown2030", "is_unicef_custodian"
)

# Fields surfaced per indicator in attr(df, "rdm_metadata") (contract shared
# with the Python df.attrs["rdm_metadata"], RDM_ATTRS_FIELDS); absent fields
# are omitted per code
RDM_ATTR_FIELDS <- c(
  "definition", "sector", "domain", "custodian", "data_sources",
  "sdg_target", "is_sdg",
  "sp_indicator", "is_countdown2030", "is_unicef_custodian",
  "rationale", "concepts", "computation_method", "limitations"
)

# The long-form subset of RDM_ATTR_FIELDS lives in the details sibling file
# (_unicefdata_indicator_details.yaml), not the main registry - sourced
# lazily from .load_rdm_details() on the first matched code (parity with the
# Python RDM_ATTRS_DETAIL_FIELDS). yaml::read_yaml() parses the double-quoted
# "\n\n" escapes in that file, so values carry real blank-line paragraph
# separators - no post-processing needed.
RDM_ATTR_DETAIL_FIELDS <- c(
  "rationale", "concepts", "computation_method", "limitations"
)

# Module-level cache (environment for mutable state)
.RDM_ENV <- new.env(parent = emptyenv())

#' Clear the in-memory RDM metadata cache
#'
#' Resets the cached RDM-enriched indicator registry and long-form details so
#' the next access reloads them from disk. Also drops the caches the indicator
#' card builds on the same stores: the captured YAML `_metadata` headers, the
#' dataflow-schema and codelist caches, and the search index. Used by
#' clear_unicef_cache() and by tests that repoint UNICEF_DATA_HOME at fixture
#' metadata.
#'
#' @return Invisibly returns NULL.
#' @keywords internal
.rdm_clear_cache <- function() {
  .RDM_ENV$indicators <- NULL
  .RDM_ENV$details <- NULL
  .RDM_ENV$details_unavailable <- NULL
  .RDM_ENV$reference_only <- NULL
  .RDM_ENV$reference_only_unavailable <- NULL
  .RDM_ENV$headers <- NULL
  .RDM_ENV$card_index <- NULL
  .RDM_ENV$card_codes <- NULL
  .RDM_ENV$card_flows <- NULL
  .RDM_ENV$card_dimstore <- NULL
  .RDM_ENV$card_codelists <- NULL
  invisible(NULL)
}


# =============================================================================
# #### 2. YAML Loaders (offline-first) ####
# =============================================================================

#' Candidate paths for an RDM metadata file (offline-first search order)
#'
#' Mirrors the lookup pattern used by .load_indicators_metadata_yaml() and
#' .find_metadata_dir(): environment override first, then development-tree
#' locations relative to the working directory, then the installed package.
#'
#' The returned vector is named: the environment-override candidate (if any)
#' carries the name "env"; every other candidate carries the name "chain".
#' Loaders use this to apply the RDM-enrichment marker check only to chain
#' candidates - an explicit UNICEF_DATA_HOME / UNICEF_DATA_HOME_R override is
#' always accepted unconditionally (deliberate opt-in, e.g. test fixtures).
#'
#' @param filename Metadata file name (e.g. "_unicefdata_indicators.yaml")
#' @return Named character vector of candidate file paths (may include "")
#' @keywords internal
.rdm_metadata_candidates <- function(filename) {
  # 1. Environment override for unified cross-language cache (explicit opt-in)
  env_home <- Sys.getenv(
    "UNICEF_DATA_HOME_R",
    Sys.getenv("UNICEF_DATA_HOME", "")
  )
  env_candidate <- if (nzchar(env_home)) {
    file.path(env_home, "metadata", "current", filename)
  } else {
    character(0)
  }

  chain <- c(
    # Development-tree locations (relative to working directory)
    file.path(getwd(), "inst", "metadata", "current", filename),
    file.path(getwd(), "metadata", "current", filename),
    file.path(getwd(), "..", "metadata", "current", filename),
    # Package bundled location (inst/ is stripped at install time)
    system.file("metadata", "current", filename, package = "unicefData", mustWork = FALSE)
  )

  candidates <- c(env_candidate, chain)
  names(candidates) <- c(
    if (length(env_candidate) > 0) "env",
    rep("chain", length(chain))
  )
  candidates
}

#' Cheap RDM-enrichment marker check on a metadata YAML file
#'
#' Returns TRUE when the file's raw text contains the fixed marker string.
#' Used to reject stale non-enriched copies (e.g. an old-schema
#' metadata/current tree in the working directory) that would otherwise
#' shadow the shipped RDM-enriched files - the loaders continue down the
#' candidate chain on a miss. Reads bytes only; never parses YAML and never
#' errors (unreadable file counts as no marker).
#'
#' @param path File path to check
#' @param marker Fixed substring that flags RDM enrichment (e.g. "rdm_id:")
#' @return Logical scalar
#' @keywords internal
.rdm_file_has_marker <- function(path, marker) {
  tryCatch({
    size <- file.size(path)
    if (is.na(size) || size <= 0) {
      return(FALSE)
    }
    txt <- readChar(path, nchars = size, useBytes = TRUE)
    grepl(marker, txt, fixed = TRUE, useBytes = TRUE)
  }, error = function(e) FALSE)
}

#' Load the indicators block from the first acceptable candidate file
#'
#' Shared engine for the two RDM loaders. Walks the named candidate vector
#' from .rdm_metadata_candidates() (plus any extra trailing candidates) and
#' returns the first candidate's `indicators` block that (a) exists, (b) for
#' non-"env" candidates carries the RDM-enrichment marker, and (c) parses
#' with a non-NULL `indicators` mapping. Continues down the chain on any
#' miss; returns NULL when no candidate qualifies.
#'
#' The accepted file's `_metadata` header is captured into .RDM_ENV$headers
#' under `header_key` in the same pass (no second file read); the indicator
#' card reads the metadata vintage from there via .rdm_metadata_header().
#'
#' @param candidates Named character vector ("env"/"chain") of file paths
#' @param marker Enrichment marker required of non-"env" candidates
#' @param header_key Name to file the parsed `_metadata` header under
#' @return Named list of indicator records, or NULL
#' @keywords internal
.rdm_load_first_enriched <- function(candidates, marker, header_key = NULL) {
  cand_names <- names(candidates)
  for (i in seq_along(candidates)) {
    candidate <- candidates[[i]]
    if (!nzchar(candidate) || !file.exists(candidate)) next
    is_env <- identical(cand_names[[i]], "env")
    if (!is_env && !.rdm_file_has_marker(candidate, marker)) next
    loaded <- tryCatch(yaml::read_yaml(candidate), error = function(e) NULL)
    if (!is.null(loaded$indicators)) {
      if (!is.null(header_key)) {
        if (is.null(.RDM_ENV$headers)) .RDM_ENV$headers <- list()
        header <- loaded[["_metadata"]]
        .RDM_ENV$headers[[header_key]] <- if (is.list(header)) header else list()
      }
      return(loaded$indicators)
    }
  }
  NULL
}

#' The `_metadata` header captured from a loaded RDM metadata file
#'
#' Served from the same lazy cache the loaders fill, so reading the metadata
#' vintage never re-reads the file. Triggers the load when needed.
#'
#' @param filename Metadata file name (e.g. "_unicefdata_indicators.yaml")
#' @return Named list (empty when no header is available)
#' @keywords internal
.rdm_metadata_header <- function(filename) {
  if (is.null(.RDM_ENV$headers) || is.null(.RDM_ENV$headers[[filename]])) {
    if (identical(filename, RDM_INDICATORS_FILENAME)) {
      .load_rdm_indicators()
    } else if (identical(filename, RDM_DETAILS_FILENAME)) {
      .load_rdm_details(verbose = FALSE)
    }
  }
  header <- .RDM_ENV$headers[[filename]]
  if (is.list(header)) header else list()
}

#' Load the RDM-enriched indicator registry from YAML
#'
#' Reads _unicefdata_indicators.yaml (the file enriched at sync time with RDM
#' fields such as definition, sector, custodian, classification flags) and
#' caches the indicators block in memory. A candidate file is accepted only
#' if it actually carries RDM enrichment (cheap check: the raw text contains
#' "rdm_id:"); stale non-enriched copies - e.g. an old-schema
#' metadata/current tree under the working directory - are skipped and the
#' search continues down the chain to the shipped enriched copy. The
#' UNICEF_DATA_HOME / UNICEF_DATA_HOME_R environment override is exempt from
#' the marker check and wins unconditionally (explicit opt-in). Never errors:
#' returns NULL when no acceptable copy is found.
#'
#' @return Named list of indicator records, or NULL if unavailable
#' @keywords internal
.load_rdm_indicators <- function() {
  if (!is.null(.RDM_ENV$indicators)) {
    return(.RDM_ENV$indicators)
  }

  indicators <- .rdm_load_first_enriched(
    .rdm_metadata_candidates(RDM_INDICATORS_FILENAME),
    marker = "rdm_id:",
    header_key = RDM_INDICATORS_FILENAME
  )
  if (!is.null(indicators)) {
    .RDM_ENV$indicators <- indicators
  }
  indicators
}

#' Load the long-form RDM indicator details from YAML
#'
#' Reads _unicefdata_indicator_details.yaml (full definitions, rationale,
#' limitations, computation method, ...). The file ships inside the package
#' (inst/metadata/current/) and is resolved through the same offline-first
#' candidate chain as the indicator registry (environment override, dev tree,
#' installed package). Candidates are accepted only if they self-identify as
#' the RDM details file (cheap check: the raw text contains
#' "content_type: indicator_details"); schema-alien or truncated copies that
#' would shadow the shipped file are skipped and the search continues down
#' the chain. The UNICEF_DATA_HOME / UNICEF_DATA_HOME_R environment override
#' is exempt from the marker check and wins unconditionally (explicit
#' opt-in). Only when no local copy exists (stale installs that predate the
#' shipped file) is it downloaded once from the repository as a last resort
#' and cached under tools::R_user_dir("unicefData", "cache"); a failed
#' download is remembered for the session (reset by .rdm_clear_cache()) so
#' offline installs do not retry the network on every fetch.
#'
#' @param verbose Logical; if TRUE, message about download activity.
#' @return Named list of long-form detail records, or NULL if unavailable
#' @keywords internal
.load_rdm_details <- function(verbose = FALSE) {
  if (!is.null(.RDM_ENV$details)) {
    return(.RDM_ENV$details)
  }
  if (isTRUE(.RDM_ENV$details_unavailable)) {
    return(NULL)
  }

  cache_file <- file.path(
    tools::R_user_dir("unicefData", "cache"),
    "metadata", "current", RDM_DETAILS_FILENAME
  )
  # Same candidate chain as the indicators loader (env override, dev tree,
  # shipped copy via system.file()); the user cache is only consulted after
  # those, and the network download below is the very last resort.
  candidates <- c(
    .rdm_metadata_candidates(RDM_DETAILS_FILENAME),
    chain = cache_file
  )

  details <- .rdm_load_first_enriched(
    candidates,
    marker = "content_type: indicator_details",
    header_key = RDM_DETAILS_FILENAME
  )
  if (!is.null(details)) {
    .RDM_ENV$details <- details
    return(details)
  }

  # Last-resort download (stale installs without the shipped file) into the
  # CRAN-compliant user cache
  details <- tryCatch({
    if (verbose) {
      message(sprintf("Downloading indicator details from %s ...", RDM_DETAILS_URL))
    }
    resp <- httr::GET(RDM_DETAILS_URL, .unicefData_ua, httr::timeout(60))
    httr::stop_for_status(resp)
    txt <- httr::content(resp, as = "text", encoding = "UTF-8")
    loaded <- yaml::yaml.load(txt)
    if (is.null(loaded$indicators)) {
      stop("downloaded file has no 'indicators' block")
    }
    dir.create(dirname(cache_file), recursive = TRUE, showWarnings = FALSE)
    writeLines(txt, cache_file, useBytes = TRUE)
    if (verbose) {
      message(sprintf("Cached indicator details: %s", cache_file))
    }
    loaded$indicators
  }, error = function(e) {
    if (verbose) {
      message(sprintf("Could not download indicator details (%s). Long-form fields unavailable offline.", conditionMessage(e)))
    }
    NULL
  })

  if (!is.null(details)) {
    .RDM_ENV$details <- details
  } else {
    # Negative cache: do not retry the download on every subsequent call in
    # this session (offline installs would otherwise pay the network timeout
    # per fetch). Reset by .rdm_clear_cache() / clear_unicef_cache().
    .RDM_ENV$details_unavailable <- TRUE
  }
  details
}

#' Load the reference-only RDM records from YAML
#'
#' Reads _unicefdata_rdm_reference_only.yaml through the same offline-first
#' candidate chain as the registry (environment override, dev tree, installed
#' package), accepting a candidate only if it self-identifies as this file
#' (cheap marker check: "content_type: rdm_reference_only"). Older metadata
#' vintages simply do not ship it, so a miss is normal and is remembered for
#' the session; \code{.rdm_clear_cache()} resets that.
#'
#' @return Named list of reference-only records (empty list when unavailable)
#' @keywords internal
.load_rdm_reference_only <- function() {
  if (!is.null(.RDM_ENV$reference_only)) {
    return(.RDM_ENV$reference_only)
  }
  if (isTRUE(.RDM_ENV$reference_only_unavailable)) {
    return(list())
  }

  records <- .rdm_load_first_enriched(
    .rdm_metadata_candidates(RDM_REFERENCE_ONLY_FILENAME),
    marker = "content_type: rdm_reference_only",
    header_key = RDM_REFERENCE_ONLY_FILENAME
  )
  if (is.null(records)) {
    .RDM_ENV$reference_only_unavailable <- TRUE
    return(list())
  }
  .RDM_ENV$reference_only <- records
  records
}

#' Get the enriched registry record for one indicator
#'
#' @param indicator_code Character. UNICEF indicator code (helix code)
#' @return Named list with the indicator record, or NULL if not found
#' @keywords internal
.get_rdm_record <- function(indicator_code) {
  indicators <- .load_rdm_indicators()
  if (is.null(indicators) || !indicator_code %in% names(indicators)) {
    return(NULL)
  }
  indicators[[indicator_code]]
}

#' Extract a scalar character field from an RDM record
#' @keywords internal
.rdm_chr <- function(record, key) {
  val <- record[[key]]
  if (is.null(val) || length(val) == 0) {
    return(NA_character_)
  }
  as.character(val)[1]
}

#' Extract a scalar logical field from an RDM record
#' @keywords internal
.rdm_lgl <- function(record, key) {
  val <- record[[key]]
  if (is.null(val) || length(val) == 0) {
    return(NA)
  }
  as.logical(val)[1]
}


# =============================================================================
# #### 3. Enrichment Columns ####
# =============================================================================

#' Expand the "rdm" convenience keyword in add_metadata
#'
#' Replaces "rdm" with the standard enrichment group RDM_METADATA_GROUP
#' (definition, sector, domain, custodian, data_sources - i.e. the RDM
#' vocabulary minus the "sdg" classification flag and the "unit" registry
#' field). Other keywords pass through unchanged.
#'
#' @param metadata_list Character vector passed to add_metadata
#' @return Character vector with "rdm" expanded
#' @keywords internal
.expand_rdm_metadata <- function(metadata_list) {
  if (is.null(metadata_list) || !"rdm" %in% metadata_list) {
    return(metadata_list)
  }
  expanded <- unlist(lapply(metadata_list, function(kw) {
    if (identical(kw, "rdm")) RDM_METADATA_GROUP else kw
  }))
  unique(expanded)
}

#' Add RDM indicator metadata columns
#'
#' Joins columns from the RDM-enriched indicator registry
#' (_unicefdata_indicators.yaml) by indicator code. Keywords: "definition",
#' "sector", "domain", "custodian", "data_sources", "unit" each add a
#' character column of the same name ("unit" surfaces the indicator-registry
#' unit of measure); "sdg" adds the logical is_sdg classification flag
#' (matching the Python package). Indicators without RDM enrichment get NA -
#' missing metadata never raises an error.
#'
#' @param df Data frame with an indicator column
#' @param metadata_list Character vector of requested metadata keywords
#' @return Data frame with requested RDM columns appended
#' @keywords internal
add_rdm_metadata <- function(df, metadata_list) {
  requested <- intersect(RDM_METADATA_KEYWORDS, metadata_list)
  if (length(requested) == 0 || !"indicator" %in% names(df)) {
    return(df)
  }

  tryCatch({
    codes <- unique(as.character(df$indicator))
    codes <- codes[!is.na(codes)]
    records <- lapply(codes, .get_rdm_record)
    names(records) <- codes
    row_codes <- as.character(df$indicator)

    for (kw in requested) {
      if (identical(kw, "sdg")) {
        by_code <- vapply(
          records,
          function(rec) if (is.null(rec)) NA else .rdm_lgl(rec, "is_sdg"),
          logical(1)
        )
        df[["is_sdg"]] <- unname(by_code[row_codes])
      } else {
        by_code <- vapply(
          records,
          function(rec) if (is.null(rec)) NA_character_ else .rdm_chr(rec, kw),
          character(1)
        )
        df[[kw]] <- unname(by_code[row_codes])
      }
    }

    df
  }, error = function(e) {
    warning(sprintf("RDM metadata enrichment skipped: %s", e$message))
    df
  })
}

#' Build the attr(df, "rdm_metadata") entry for one indicator code
#'
#' Returns a named list with the RDM_ATTR_FIELDS populated on the code's
#' registry record (absent fields omitted), or NULL when the code is unknown
#' or carries no populated contract field (i.e. no RDM enrichment) - the same
#' rule as the Python _build_rdm_attrs(), so both languages omit exactly the
#' same codes.
#'
#' The long-form RDM_ATTR_DETAIL_FIELDS (rationale, concepts,
#' computation_method, limitations) live in the details sibling file, not the
#' main registry: when absent from the registry record they are sourced
#' lazily from .load_rdm_details() - loaded on the first matched code and
#' memoized in .RDM_ENV thereafter. Their values keep the real blank-line
#' paragraph separators that yaml parsing restores from the file's
#' double-quoted escapes.
#'
#' @param code Character. UNICEF indicator code (helix code)
#' @return Named list of populated RDM fields, or NULL
#' @keywords internal
.rdm_attr_entry <- function(code) {
  record <- .get_rdm_record(code)
  if (is.null(record)) {
    return(NULL)
  }
  detail <- NULL # lazily resolved on the first missing detail field
  entry <- list()
  for (field in RDM_ATTR_FIELDS) {
    val <- record[[field]]
    if ((is.null(val) || length(val) == 0) &&
          field %in% RDM_ATTR_DETAIL_FIELDS) {
      if (is.null(detail)) {
        details <- .load_rdm_details(verbose = FALSE)
        detail <- if (!is.null(details) && code %in% names(details)) {
          details[[code]]
        } else {
          list()
        }
      }
      val <- detail[[field]]
    }
    if (is.null(val) || length(val) == 0 || is.na(val[1])) next
    entry[[field]] <- val[1]
  }
  if (length(entry) == 0) NULL else entry
}

#' Attach RDM reference-metadata attributes (on by default)
#'
#' Attaches attr(df, "rdm_metadata"): a named list keyed by indicator code
#' carrying the RDM enrichment fields in RDM_ATTR_FIELDS (definition, sector,
#' domain, custodian, data_sources, sdg_target, is_sdg, sp_indicator,
#' is_countdown2030, is_unicef_custodian, plus the long-form rationale,
#' concepts, computation_method, and limitations texts - lazily sourced from
#' the shipped details file, with real blank-line paragraph separators) for every
#' queried indicator that has RDM enrichment. Codes without an RDM record are omitted,
#' as are absent fields - missing metadata never errors. When exactly one
#' indicator was explicitly queried, the compact convenience attributes
#' attr(df, "indicator_definition") and attr(df, "indicator_custodian") are
#' also attached (consistent with the attr(df, "query_status") convention;
#' NA_character_ when the indicator has no RDM record). rdm_metadata = FALSE
#' disables all RDM attributes.
#'
#' @param df Data frame returned by unicefData()
#' @param indicator Character vector of explicitly queried indicator codes
#'   (NULL for bulk/dataflow fetches)
#' @param codes Indicator codes to key attr(df, "rdm_metadata") by; defaults
#'   to `indicator`, falling back to unique values of df$indicator when NULL
#' @param rdm_metadata Logical; FALSE returns df unchanged (opt-out)
#' @return df with attributes attached (unchanged otherwise)
#' @keywords internal
.attach_rdm_attrs <- function(df, indicator, codes = indicator,
                              rdm_metadata = TRUE) {
  if (!isTRUE(rdm_metadata)) {
    return(df)
  }

  tryCatch({
    if (is.null(codes) && "indicator" %in% names(df)) {
      codes <- df$indicator
    }
    codes <- unique(as.character(codes))
    codes <- codes[!is.na(codes) & nzchar(codes)]

    if (length(codes) > 0) {
      entries <- lapply(codes, .rdm_attr_entry)
      names(entries) <- codes
      entries <- Filter(Negate(is.null), entries)
      if (length(entries) > 0) {
        attr(df, "rdm_metadata") <- entries
      }
    }

    # Compact convenience attrs for explicit single-indicator queries
    if (!is.null(indicator) && length(indicator) == 1) {
      record <- .get_rdm_record(indicator)
      attr(df, "indicator_definition") <- if (!is.null(record)) .rdm_chr(record, "definition") else NA_character_
      attr(df, "indicator_custodian") <- if (!is.null(record)) .rdm_chr(record, "custodian") else NA_character_
    }

    df
  }, error = function(e) df)
}


# =============================================================================
# #### 4. unicefDescribe ####
# =============================================================================

#' @title Describe a UNICEF indicator (full RDM record)
#' @description
#' Prints and returns the full metadata record for one indicator: the short
#' registry fields (name, dataflow, RDM definition, sector, domain, custodian,
#' data sources, classification flags) plus the long-form RDM texts (full
#' definition, rationale, concepts, limitations, computation method, SDG
#' progress methodology) when available.
#'
#' Offline-first: both the short registry fields and the long-form texts in
#' \code{_unicefdata_indicator_details.yaml} come from metadata shipped with
#' the package, so no network access is needed. Only on stale installs without
#' the shipped details file is it downloaded once from the unicefData
#' repository and cached under
#' \code{tools::R_user_dir("unicefData", "cache")}. Indicators without an RDM
#' record (about 25\% of the registry) are reported gracefully with their SDMX
#' registry fields only.
#'
#' The record is the flat view over the indicator card
#' (\code{\link{unicefCard}}), so \code{unicefDescribe()},
#' \code{\link{unicefInfo}} and \code{\link{unicefSearch}} all read the same
#' assembled metadata. \code{file =} additionally writes the \emph{full} card -
#' every section, long-form paragraphs and a provenance block - as a standalone
#' single-indicator file, with the same structure and keys as the Python
#' \code{describe_indicator(code, save=)} export. The \strong{format follows the
#' extension}: \code{"CME_MRY0T4.yaml"} writes YAML, \code{"CME_MRY0T4.json"}
#' writes JSON, and \code{format =} overrides. Both encodings carry identical
#' keys and values, so they are interchangeable inputs downstream.
#'
#' @param code Character. UNICEF indicator code (e.g. "CME_MRY0T4").
#' @param verbose Logical; if TRUE (default), pretty-print the record.
#' @param file Character. Optional path for the standalone card export (YAML or
#'   JSON, chosen by the extension). Exporting an \strong{unknown} code is an
#'   error - the call stops and nothing is written, matching Python
#'   (\code{KeyError}) and Stata (\code{r(111)}): a \code{found: false}
#'   document is not a card.
#' @param generated_at Character. Optional ISO-8601 timestamp stamped into the
#'   export's \code{_metadata} block. Never auto-filled, so exports stay
#'   byte-reproducible.
#' @param format Character. "yaml" or "json", overriding what \code{file}'s
#'   extension implies. An unrecognised value is an error, never a silent
#'   fallback.
#' @return Invisibly returns a named list with the full record, or NULL if the
#'   indicator code is unknown (with \code{file =}, an unknown code is an
#'   error instead - see \code{file}).
#' @seealso \code{\link{unicefCard}}, \code{\link{unicefInfo}},
#'   \code{\link{unicefSearch}}
#' @examples
#' \dontrun{
#' unicefDescribe("CME_MRY0T4")
#'
#' info <- unicefDescribe("NT_ANT_HAZ_NE2_MOD", verbose = FALSE)
#' info$definition
#' info$custodian
#'
#' # Export the full indicator card as a standalone YAML file
#' unicefDescribe("CME_MRY0T4", verbose = FALSE, file = "CME_MRY0T4.yaml")
#'
#' # ... or as JSON - same keys and values, format taken from the extension
#' unicefDescribe("CME_MRY0T4", verbose = FALSE, file = "CME_MRY0T4.json")
#' }
#' @export
unicefDescribe <- function(code, verbose = TRUE, file = NULL,
                           generated_at = NULL, format = NULL) {
  if (!is.character(code) || length(code) != 1 || !nzchar(trimws(code))) {
    stop("code must be a single indicator code, e.g. unicefDescribe('CME_MRY0T4')")
  }
  code <- trimws(code)

  # One assembled card behind every renderer (pass 3 of the RDM roadmap):
  # unicefDescribe() is its flat view, unicefInfo() its text rendering.
  card <- unicefCard(code)
  # A code known to EITHER upstream source gets a record; only a code known to
  # neither is a miss (roadmap pass 3d, item 1). The old guard also required a
  # registry row, which made every reference-only code report "not found".
  if (!isTRUE(card$found)) {
    # An EXPORT of an unknown code is an error, not a silent no-op: Python's
    # card_export() raises KeyError and Stata exits 111, and a "found: false"
    # file is not a card. Without file =, the historical contract holds - a
    # message and an invisible NULL.
    if (!is.null(file)) {
      stop(sprintf(
        "Indicator '%s' not found in the metadata registry - nothing was written. Use unicefSearch() to find valid codes.",
        code
      ), call. = FALSE)
    }
    message(sprintf(
      "Indicator '%s' not found in the metadata registry. Use unicefSearch() to find valid codes.",
      code
    ))
    return(invisible(NULL))
  }
  code <- card$code

  has_rdm <- isTRUE(card$identity$has_rdm)
  has_sdmx <- !identical(card$identity$has_sdmx, FALSE)
  if (!has_sdmx) {
    message(sprintf(
      "No SDMX data available for '%s' - reference metadata only.", code
    ))
  } else if (!has_rdm) {
    message(sprintf(
      "No RDM reference metadata for '%s' - showing SDMX registry fields only.",
      code
    ))
  }

  # Flat view over the card: short registry record with the long-form details
  # merged over it (the full definition wins over the truncated short copy).
  full <- .card_to_describe(card)
  full$message <- NULL

  if (!is.null(file)) {
    # YAML or JSON, chosen by the extension (format = overrides): writing YAML
    # into a .json file is what this replaced.
    .card_export(card, file, generated_at = generated_at, format = format)
    if (verbose) {
      message(sprintf(
        "Wrote indicator card (%s): %s",
        .card_export_format(file, format), file
      ))
    }
  }

  if (verbose) {
    display_fields <- c(
      "name" = "Name", "dataflow" = "Dataflow",
      "rdm_id" = "RDM id", "rdm_code" = "RDM code",
      "definition" = "Definition", "numerator" = "Numerator",
      "denominator" = "Denominator",
      "aggregation_method" = "Aggregation method",
      "sector" = "Sector", "domain" = "Domain", "subdomain" = "Subdomain",
      "indicator_type" = "Type", "sdg_target" = "SDG target",
      "sp_indicator" = "SP indicator", "custodian" = "Custodian",
      "co_custodians" = "Co-custodians", "data_sources" = "Data sources",
      "tags" = "Tags", "related_indicators" = "Related indicators",
      "rationale" = "Rationale", "concepts" = "Concepts",
      "limitations" = "Limitations",
      "computation_method" = "Computation method",
      "sdg_progress_methodology" = "SDG progress methodology"
    )

    message("")
    message(strrep("=", 78))
    message(sprintf("  %s", code))
    message(strrep("=", 78))
    for (key in names(display_fields)) {
      val <- full[[key]]
      if (is.null(val) || length(val) == 0) next
      val <- as.character(val)[1]
      if (!nzchar(val)) next
      message(sprintf("  %-24s %s", paste0(display_fields[[key]], ":"), val))
    }
    flags <- vapply(RDM_FLAG_COLUMNS, function(f) isTRUE(full[[f]]), logical(1))
    if (any(flags)) {
      message(sprintf("  %-24s %s", "Classifications:",
                      paste(RDM_FLAG_COLUMNS[flags], collapse = ", ")))
    }
    message(strrep("=", 78))
    message("")
  }

  invisible(full)
}

# =============================================================================
# The summary printed after a download - the same as Stata's and Python's
# =============================================================================
# A header (indicator, dataflow, name, description, observations, where to find
# the full metadata), then for each indicator with an RDM record its reference
# metadata: definition, sector, SDG target, custodian, sources, the first
# paragraph of why it matters, concepts, computation method and limitations
# (every paragraph with fullmetadata = TRUE), and links to the full record.
# nometadata = TRUE prints a brief header and no RDM block; rdm_metadata =
# FALSE drops the RDM block only (Stata: nometadata, noRDMmeta, fullmetadata).

.SUMMARY_RULE <- strrep("-", 70)

.rdm_txt <- function(x) {
  if (is.null(x) || length(x) == 0 || is.na(x[1])) return("")
  x <- trimws(as.character(x[1]))
  if (x %in% c("None", "NA", "nan")) "" else x
}

.summary_wrap <- function(text, first, rest, width = 78L) {
  text <- gsub("[[:space:]]+", " ", trimws(text))
  # strwrap counts the prefix and keeps lines shorter than width
  out <- strwrap(text, width = width + 1L, initial = first, prefix = rest)
  if (length(out) == 0) first else out
}

.download_summary_lines <- function(result, indicators, dataflows, nometadata = FALSE,
                                    rdm_display = TRUE, fullmetadata = FALSE) {
  flow <- if (length(dataflows)) paste(dataflows, collapse = ", ") else "?"
  n_obs <- nrow(result)
  lines <- character(0)
  single <- length(indicators) == 1 && toupper(indicators[1]) != "ALL"
  if (single) {
    code <- indicators[1]
    rec <- .get_rdm_record(code)
    tip <- sprintf('unicefInfo("%s")', code)
    if (isTRUE(nometadata)) {
      lines <- c(lines, .SUMMARY_RULE, sprintf("Indicator: %s (Dataflow: %s)", code, flow),
                 sprintf("Observations: %d", n_obs), .SUMMARY_RULE,
                 sprintf("  Use %s for detailed metadata", tip), .SUMMARY_RULE)
    } else {
      name <- .rdm_txt(rec$name)
      if (!nzchar(name) && "indicator_name" %in% names(result) && n_obs > 0) {
        name <- .rdm_txt(result$indicator_name[1])
      }
      lines <- c(lines, .SUMMARY_RULE, sprintf(" Indicator: %s  |  Dataflow: %s", code, flow),
                 .SUMMARY_RULE, paste0(" Name:         ", name))
      desc <- .rdm_txt(rec$description)
      if (nzchar(desc)) lines <- c(lines, .summary_wrap(desc, " Description:  ", strrep(" ", 15)))
      lines <- c(lines, sprintf(" Observations: %d", n_obs), .SUMMARY_RULE,
                 sprintf(" Tip: %s for full metadata, API query, and disaggregation codes", tip),
                 .SUMMARY_RULE)
    }
  } else {
    what <- if (length(indicators) > 1) {
      sprintf("Retrieved %d indicators from dataflow %s", length(indicators), flow)
    } else {
      sprintf("Retrieved data from dataflow: %s", flow)
    }
    lines <- c(lines, .SUMMARY_RULE, what, .SUMMARY_RULE, sprintf(" Observations: %d", n_obs),
               .SUMMARY_RULE)
  }

  if (isTRUE(nometadata) || !isTRUE(rdm_display) || any(toupper(indicators) == "ALL")) {
    return(lines)
  }

  # The RDM block, for each queried indicator present in the data
  present <- indicators
  if ("indicator" %in% names(result)) {
    served <- toupper(unique(stats::na.omit(as.character(result$indicator))))
    present <- indicators[toupper(indicators) %in% served]
  }
  details <- NULL
  for (code in present) {
    rec <- .get_rdm_record(code)
    if (is.null(rec) || !nzchar(.rdm_txt(rec$rdm_id))) next  # no RDM record (about 25%)
    if (is.null(details)) {
      details <- tryCatch(.load_rdm_details(verbose = FALSE), error = function(e) NULL)
      if (is.null(details)) details <- list()
    }
    det <- if (code %in% names(details)) details[[code]] else list()
    lines <- c(lines, "", sprintf("  RDM Reference Metadata: %s", code))
    def <- gsub("[[:space:]]+", " ", .rdm_txt(rec$definition))
    if (nzchar(def)) {
      if (nchar(def) > 160) def <- paste0(substr(def, 1, 157), "...")
      lines <- c(lines, .summary_wrap(def, "    ", "      "))
    }
    tax <- unique(Filter(nzchar, c(.rdm_txt(rec$sector), .rdm_txt(rec$domain),
                                   .rdm_txt(rec$subdomain))))
    if (length(tax)) lines <- c(lines, paste0("    Sector:    ", paste(tax, collapse = " > ")))
    is_sdg <- tolower(.rdm_txt(rec$is_sdg))
    target <- .rdm_txt(rec$sdg_target)
    if (nzchar(is_sdg) || nzchar(target)) {
      sdg <- switch(is_sdg, "true" = "yes", "false" = "no", is_sdg)
      if (nzchar(target)) sdg <- paste0(if (nzchar(sdg)) paste0(sdg, "  ") else "",
                                        "(target ", target, ")")
      lines <- c(lines, paste0("    SDG:       ", sdg))
    }
    for (f in list(c("Custodian:", "custodian"), c("Sources:", "data_sources"))) {
      val <- .rdm_txt(rec[[f[2]]])
      if (nzchar(val)) lines <- c(lines, .summary_wrap(val, sprintf("    %-11s", f[1]), strrep(" ", 15)))
    }
    for (sec in list(c("Why it matters", "rationale"), c("Concepts", "concepts"),
                     c("Computation method", "computation_method"),
                     c("Limitations", "limitations"))) {
      text <- .rdm_txt(rec[[sec[2]]])
      if (!nzchar(text)) text <- .rdm_txt(det[[sec[2]]])
      if (!nzchar(text)) next
      paras <- trimws(unlist(strsplit(text, "\n[[:space:]]*\n")))
      paras <- paras[nzchar(paras)]
      if (!length(paras)) next
      shown <- if (isTRUE(fullmetadata)) paras else paras[1]
      note <- if (isTRUE(fullmetadata) || length(paras) == 1) "" else
        sprintf(" (paragraph 1 of %d - fullmetadata = TRUE for all)", length(paras))
      lines <- c(lines, paste0("    ", sec[1], note))
      for (i in seq_along(shown)) {
        if (i > 1) lines <- c(lines, "")
        lines <- c(lines, .summary_wrap(shown[i], "      ", "      "))
      }
    }
    lines <- c(lines, sprintf('    Tip: unicefDescribe("%s") for the full RDM record', code),
               sprintf("    RDM record: https://rdmapi.unicef.org/api/indicators/%s", code))
  }
  lines
}
