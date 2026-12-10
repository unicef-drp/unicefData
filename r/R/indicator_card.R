# =============================================================================
# indicator_card.R - one indicator card, many renderers (R mirror)
# =============================================================================
#
# PURPOSE:
#   Assemble, offline, everything the package knows about one indicator into a
#   single nested list - the "card" - and render it as text (unicefInfo), as a
#   flat record (unicefDescribe), as a standalone YAML *or JSON* file (the
#   format follows the file extension), and as search rows (unicefSearch).
#
#     _unicefdata_indicators.yaml + _unicefdata_indicator_details.yaml +
#     _unicefdata_indicators_metadata.yaml + dataflows/<DF>.yaml + codelists
#                        | (sync pipeline, vintage-stamped, offline-first)
#                        v
#                  unicefCard(code)      <- one accessor per language
#        +-------------+----------+-----------+-----------+
#        v             v          v           v           v
#     unicefInfo   attrs/     unicefSearch  factsheet   docs site
#     (terminal)   describe   (filters)     (HTML)      (batch)
#
# CARD CONTRACT (internal/RDM_INTEGRATION_ROADMAP.md, pass 3). The Python
# reference implementation is python/unicefdata/indicator_card.py; the field
# and section names below are identical in all three languages:
#
#   (top level)      code, found (always); message when the code is unknown or
#                    carries no RDM record
#   identity         code, name, category, dataflows, found, has_rdm,
#                    has_details, has_sdmx
#   reference        definition, numerator, denominator, additional_details,
#                    aggregation_method, aggregation_population
#   long_form        rationale, concepts, computation_method, limitations,
#                    sdg_progress_methodology (paragraphs kept as "\n\n")
#   taxonomy         sector, domain, subdomain, indicator_type, custodian,
#                    co_custodians, data_sources, tags
#   classification   sdg_target, sp_indicator, is_sdg, is_sowc, is_covid,
#                    is_emergency, is_countdown2030, is_unicef_custodian
#   related          list of list(code, name) - distinct codes, order kept
#   dims             list of list(dimension, codes, names)
#   links            urn, api_query, rdm_record
#   provenance       rdm_id, rdm_published, metadata_vintage, source,
#                    retrieved, citation
#
# Keys whose value is absent or empty are omitted; sections that end up empty
# are omitted too. Unknown codes return list(code=, found=FALSE, message=) -
# the accessor never raises.
#
# STRUCTURE:
#   1. Constants (shared with the Python and Stata mirrors)
#   2. Store access (reuses the hardened RDM/metadata loaders)
#   3. Value helpers (omit-if-empty, list splitting, paragraphs)
#   4. Category, dataflow and dimension resolution
#   5. unicefCard() - card assembly
#   6. Flat view + card export (YAML and JSON)
#   7. Text renderer (unicefInfo / print.unicefCard)
#   8. Search over the card store (unicefSearch)
# =============================================================================


# =============================================================================
# #### 1. Constants ####
# =============================================================================

# Card sections, in card order (mirrors Python CARD_SECTIONS).
CARD_SECTIONS <- c(
  "identity", "reference", "long_form", "taxonomy", "classification",
  "related", "dims", "links", "provenance"
)

# RDM record permalink (one record per helix code).
CARD_RDM_RECORD_URL <- "https://rdmapi.unicef.org/api/indicators/%s"

# SDMX data query - the same shape the Stata and Python cards build.
CARD_SDMX_DATA_URL <- paste0(
  "https://sdmx.data.unicef.org/ws/public/sdmxapi/rest/data/",
  "UNICEF,%s,1.0/..%s._T"
)

# provenance$source - the two upstream systems the card is assembled from.
CARD_PROVENANCE_SOURCE <- "UNICEF RDM + SDMX"

# Boolean classification flags, in card order (docs/RDM_API_REFERENCE.md 5.1).
CARD_FLAG_FIELDS <- c(
  "is_sdg", "is_sowc", "is_covid", "is_emergency",
  "is_countdown2030", "is_unicef_custodian"
)

# Free-text search fields, in match-precedence order.
CARD_SEARCH_TEXT_FIELDS <- c(
  "code", "name", "definition", "rationale", "concepts",
  "computation_method", "limitations", "tags"
)

# Multi-value registry fields stored as "a; b; c" single-line scalars.
CARD_LIST_FIELDS <- c("co_custodians", "data_sources", "tags")

CARD_REFERENCE_FIELDS <- c(
  "definition", "numerator", "denominator", "additional_details",
  "aggregation_method", "aggregation_population"
)

CARD_LONG_FORM_FIELDS <- c(
  "rationale", "concepts", "computation_method", "limitations",
  "sdg_progress_methodology"
)

CARD_TAXONOMY_FIELDS <- c(
  "sector", "domain", "subdomain", "indicator_type", "custodian",
  "co_custodians", "data_sources", "tags"
)

CARD_CLASSIFICATION_FIELDS <- c(c("sdg_target", "sp_indicator"), CARD_FLAG_FIELDS)

# Dimensions that route the query rather than disaggregate the measure.
CARD_ROUTING_DIMS <- c("REF_AREA", "INDICATOR", "TIME_PERIOD")

# Text-card geometry (identical to the Python renderer) - info() card layout
# v2, roadmap pass 3b. One gutter throughout: labels start at column 2, every
# value and every narrative body starts at column 15 (1-based) - an indent of
# 14, the same left edge SMCL's {p2colset 2 15 15 2} gives the Stata card.
# Narrative labels keep their own line and carry the "(paragraph 1 of N)"
# annotation at a fixed column so the annotations line up under each other.
# Fallback width, used when the console width is unavailable.
CARD_WIDTH <- 78L
# Clamp for a requested/derived width - Stata's own `set linesize` range.
CARD_MIN_WIDTH <- 40L
CARD_MAX_WIDTH <- 255L
# Indent (0-based) of every value and narrative body = 1-based column 15.
CARD_GUTTER <- 14L
# Column (0-based) where a narrative section's "(paragraph 1 of N)" starts.
# Locked by the layout-v2 sample in internal/RDM_INTEGRATION_ROADMAP.md and by
# the shipped Stata help example - a FIXED column (not flush right), so
# successive annotations line up under each other in all three languages.
CARD_ANNOT_COL <- 31L
# dims[] cap, shared with Python (CARD_MAX_CODES) and Stata
# (_unicef_card_maxcodes()). Above it a dimension is a data universe, not a
# disaggregation codelist, and `codes` is omitted rather than truncated.
CARD_MAX_CODES <- 500L
# Header of the long-form tail; omitted whole when there is no long-form text.
CARD_DETAILS_HEADER <- "Indicator details"
# Related codes shown inline before the "+K more" tally.
CARD_RELATED_SHOWN <- 4L
# Separator between related codes - a bullet, mirroring the Stata card's
# {c 183} (single-space runs read as one token at a glance).
CARD_RELATED_SEP <- " \u00b7 "

CARD_MSG_UNKNOWN <- paste0(
  "Indicator '%s' not found in the unicefData registry. ",
  "Use unicefSearch() to find valid indicator codes."
)

CARD_MSG_NO_RDM <- paste0(
  "No RDM reference metadata for this indicator ('%s'). ",
  "RDM coverage is about 75%% of the registry (e.g. COD_* cause-of-death ",
  "series have no RDM record); SDMX codelist fields are still ",
  "included above."
)

# Reference-only codes: RDM knows them, SDMX has no data for them.
CARD_MSG_NO_SDMX <- paste0(
  "No SDMX data available for this indicator ('%s') - reference metadata ",
  "only. Its RDM record is unpublished, so the indicator carries no SDMX ",
  "dataflow and cannot be fetched; everything RDM knows about it is shown ",
  "above."
)

# KEEP IN SYNC with python/unicefdata/indicator_registry.py
# PREFIX_TO_CATEGORY. Deliberately a card-local copy of the *Python* table
# rather than a call to .infer_category(): the R registry helper carries extra
# prefixes (COD, TRGT, SPP, WT) and two pattern overrides, and it does not
# consult _dataflow_fallback_sequences.yaml first - so reusing it would make
# identity$category disagree with Python (e.g. ED_MAT_L1 -> "EDUCATION" here vs
# "EDUCATION_UIS_SDG" there) and break the cross-language card-equality test.
CARD_PREFIX_TO_CATEGORY <- list(
  CME = "CME",
  NT = "NUTRITION",
  IM = "IMMUNISATION",
  ED = "EDUCATION",
  WS = "WASH",
  HVA = "HIV_AIDS",
  MNCH = "MNCH",
  PT = "PT",
  ECD = "ECD",
  DM = "DM",
  ECON = "ECON",
  GN = "GENDER",
  MG = "MIGRATION",
  FD = "FUNCTIONAL_DIFF",
  PP = "POPULATION",
  EMPH = "EMPH",
  EDUN = "EDUCATION",
  SDG4 = "EDUCATION_UIS_SDG",
  PV = "CHLD_PVTY"
)

# KEEP IN SYNC with python/unicefdata/indicator_registry.py
# KNOWN_CORRECT_DATAFLOWS. Indicators whose SDMX codelist dataflow holds no
# data; the card uses this table (like Python's dimensions_for()) to report the
# dimensions of the dataflow that is really queried. It deliberately does NOT
# affect links$api_query, which mirrors the metadata primary dataflow.
CARD_KNOWN_CORRECT_DATAFLOWS <- list(
  "PT_F_20-24_MRD_U18_TND" = "PT_CM",
  "PT_F_20-24_MRD_U15" = "PT_CM",
  "PT_F_15-49_FGM" = "PT_FGM",
  "PT_F_0-14_FGM" = "PT_FGM",
  "PT_F_15-19_FGM_TND" = "PT_FGM",
  "PT_F_15-49_FGM_TND" = "PT_FGM",
  "PT_F_15-49_FGM_ELIM" = "PT_FGM",
  "PT_M_15-49_FGM_ELIM" = "PT_FGM",
  "ED_CR_L1_UIS_MOD" = "EDUCATION_UIS_SDG",
  "ED_CR_L2_UIS_MOD" = "EDUCATION_UIS_SDG",
  "ED_CR_L3_UIS_MOD" = "EDUCATION_UIS_SDG",
  "ED_ROFST_L1_UIS_MOD" = "EDUCATION_UIS_SDG",
  "ED_ROFST_L2_UIS_MOD" = "EDUCATION_UIS_SDG",
  "ED_ROFST_L3_UIS_MOD" = "EDUCATION_UIS_SDG",
  "ED_ANAR_L02" = "EDUCATION_UIS_SDG",
  "ED_MAT_G23" = "EDUCATION_UIS_SDG",
  "ED_MAT_L1" = "EDUCATION_UIS_SDG",
  "ED_MAT_L2" = "EDUCATION_UIS_SDG",
  "ED_READ_G23" = "EDUCATION_UIS_SDG",
  "ED_READ_L1" = "EDUCATION_UIS_SDG",
  "ED_READ_L2" = "EDUCATION_UIS_SDG",
  "PV_CHLD_DPRV-S-L1-HS" = "CHLD_PVTY"
)


# =============================================================================
# #### 2. Store access ####
# =============================================================================

#' RDM-enriched registry, cached by the hardened loader
#' @keywords internal
.card_registry <- function() {
  reg <- tryCatch(.load_rdm_indicators(), error = function(e) NULL)
  if (is.null(reg)) list() else reg
}

#' Long-form RDM details, cached by the hardened loader
#' @keywords internal
.card_details <- function() {
  det <- tryCatch(.load_rdm_details(verbose = FALSE), error = function(e) NULL)
  if (is.null(det)) list() else det
}

#' Canonical SDMX indicator metadata (urn, dataflows, disaggregations)
#' @keywords internal
.card_codelist_metadata <- function() {
  meta <- tryCatch(.get_indicators_metadata(), error = function(e) NULL)
  if (is.null(meta)) list() else meta
}

#' Reference-only RDM records (no SDMX data), cached by the hardened loader
#'
#' The third store the card reads, and the reason unicefInfo() no longer
#' dead-ends on a related link the package itself rendered.
#' @keywords internal
.card_reference_only <- function() {
  ref <- tryCatch(.load_rdm_reference_only(), error = function(e) NULL)
  if (is.null(ref)) list() else ref
}

#' Metadata vintage stamp from the registry YAML's `_metadata` header
#'
#' Key precedence rdm_synced_at -> synced_at -> last_updated, matching the
#' Python mirror (indicator_card._vintage()).
#'
#' @return Character scalar ("" when no header is available)
#' @keywords internal
.card_vintage <- function() {
  header <- tryCatch(
    .rdm_metadata_header(RDM_INDICATORS_FILENAME),
    error = function(e) NULL
  )
  if (is.null(header)) return("")
  for (key in c("rdm_synced_at", "synced_at", "last_updated")) {
    value <- header[[key]]
    if (is.null(value) || length(value) == 0) next
    if (is.list(value)) next
    value <- as.character(value)[1]
    if (!is.na(value) && nzchar(trimws(value))) return(trimws(value))
  }
  ""
}

#' Case-folded index of every stored code (`tolower(code)` -> stored code)
#'
#' The stores are NOT all upper-case (`TRGT_2030_PV_CHLD_AllPOP_NATPOVL`), so
#' "try it, then try it upper-cased" is not a case-insensitive lookup - it
#' misses every mixed-case key. This index folds case and yields the spelling
#' the store itself uses, which is the spelling the card, the export and every
#' search result carry, identically in Python (`_code_index`) and Stata
#' (`__unicef_rdm_lookup`'s `r(key)`). Memoized in .RDM_ENV, invalidated by
#' .rdm_clear_cache().
#'
#' @return Named character vector: names are the folded codes, values the
#'   stored spellings.
#' @keywords internal
.card_code_index <- function() {
  if (!is.null(.RDM_ENV$card_codes)) return(.RDM_ENV$card_codes)

  stored <- unique(c(
    names(.card_registry()),
    names(.card_codelist_metadata()),
    names(.card_details()),
    names(.card_reference_only())
  ))
  stored <- stored[!is.na(stored) & nzchar(stored)]
  index <- stored
  names(index) <- tolower(trimws(stored))
  index <- index[!duplicated(names(index))]

  .RDM_ENV$card_codes <- index
  index
}

#' Resolve a user-supplied code to the canonical stored code
#'
#' Strips whitespace and folds case; returns the code EXACTLY as the store
#' spells it, so `unicefCard("trgt_2030_pv_chld_allpop_natpovl")$code` is
#' `"TRGT_2030_PV_CHLD_AllPOP_NATPOVL"`. Unknown codes come back unchanged (no
#' code is ever invented).
#'
#' @param code Character. Indicator code as typed
#' @return Character. Canonical code (unchanged when unknown)
#' @keywords internal
.card_resolve_code <- function(code) {
  if (is.null(code) || length(code) == 0) return("")
  code <- trimws(as.character(code)[1])
  if (is.na(code) || !nzchar(code)) return("")
  known <- function(x) {
    x %in% names(.card_registry()) ||
      x %in% names(.card_codelist_metadata()) ||
      x %in% names(.card_details()) ||
      x %in% names(.card_reference_only())
  }
  if (known(code)) return(code)
  # `[` (not `[[`): the index is a named CHARACTER VECTOR, and `[[` on a name
  # it does not carry is an error, not NA
  hit <- unname(.card_code_index()[tolower(code)])
  if (length(hit) == 1L && !is.na(hit) && nzchar(hit)) return(hit)
  code
}

#' The store records for a resolved code
#'
#' A REFERENCE-ONLY code has no registry row and no details sibling: its one
#' fused entry stands in for both, so the rest of the card assembly reads it
#' exactly as it reads an SDMX-backed indicator.
#'
#' @return list(record, detail, meta), each a (possibly empty) named list
#' @keywords internal
.card_records <- function(code) {
  pick <- function(store) {
    value <- store[[code]]
    if (is.null(value) || !is.list(value)) list() else value
  }
  record <- pick(.card_registry())
  detail <- pick(.card_details())
  if (length(record) == 0L) {
    reference <- pick(.card_reference_only())
    if (length(reference) > 0L) {
      record <- reference
      if (length(detail) == 0L) detail <- reference
    }
  }
  list(
    record = record,
    detail = detail,
    meta = pick(.card_codelist_metadata())
  )
}

#' Does the code have an SDMX presence (registry row or codelist entry)?
#'
#' FALSE only for the reference-only store - the codes whose card must say
#' "reference metadata only" instead of offering a fetch.
#' @keywords internal
.card_has_sdmx <- function(code) {
  code %in% names(.card_registry()) || code %in% names(.card_codelist_metadata())
}

#' The dataflows an indicator belongs to, upper-cased
#'
#' ONE source in all three languages: the SDMX codelist metadata
#' (_unicefdata_indicators_metadata.yaml), whose `dataflows` list is the
#' indicator's real membership - CME_MRY0T4 is in CME *and* GLOBAL_DATAFLOW.
#'
#' Evidenced membership only: a code the codelist carries no `dataflows` for
#' reports no membership and is absent from every `dataflow()` search. There is
#' deliberately no fallback to the registry's `dataflow` field - it reads
#' GLOBAL_DATAFLOW for all 738 registry codes, so using it would assert a
#' constant for every code we have no dataflow data on rather than recover a
#' real membership (it inflated dataflow("GLOBAL_DATAFLOW") from the 358
#' evidenced codes to 616, and diverged from Stata, which never did it).
#'
#' Deliberately NOT `category`: the category is one organisational label per
#' code, membership is a set (roadmap pass 3d).
#' @keywords internal
.card_dataflows_of <- function(code, record = NULL, meta_store = NULL) {
  if (is.null(meta_store)) meta_store <- .card_codelist_metadata()
  meta <- meta_store[[code]]
  values <- if (is.list(meta)) meta$dataflows else NULL
  # NO fallback to the registry's `dataflow` field: it reads GLOBAL_DATAFLOW for
  # all 738 registry codes, so it carries no per-indicator information. Using it
  # asserted a constant for every code the codelist has no data on, inflating
  # dataflow("GLOBAL_DATAFLOW") from the 358 codes actually evidenced to 616 and
  # diverging from Stata, which never did it.
  if (length(values) == 0L) return(character(0))
  values <- as.character(unlist(values, use.names = FALSE))
  values <- unlist(strsplit(values, "[,;]"))
  values <- toupper(trimws(values))
  unique(values[nzchar(values)])
}

#' Candidate metadata/current directories, richest-in-dev first
#' @keywords internal
.card_metadata_dirs <- function() {
  env_home <- Sys.getenv("UNICEF_DATA_HOME_R", Sys.getenv("UNICEF_DATA_HOME", ""))
  dirs <- character(0)
  if (nzchar(env_home)) {
    dirs <- c(dirs, file.path(env_home, "metadata", "current"))
  }
  dirs <- c(
    dirs,
    file.path(getwd(), "inst", "metadata", "current"),
    system.file("metadata", "current", package = "unicefData", mustWork = FALSE),
    file.path(getwd(), "metadata", "current"),
    file.path(getwd(), "..", "metadata", "current"),
    file.path(getwd(), "..", "inst", "metadata", "current")
  )
  dirs <- dirs[nzchar(dirs)]
  dirs[dir.exists(dirs)]
}

#' The cross-language dimension store (`_unicefdata_dataflow_metadata.yaml`)
#'
#' The one file Python, R and Stata all ship, so `dims[]` on the indicator card
#' is identical in the three languages (roadmap pass 3b, "dims parity"). Shape:
#' `dataflows: <DF>: dimensions: <DIM>: values: [...]`. Memoized in .RDM_ENV;
#' returns an empty list when no metadata root carries it, which sends
#' `.card_dims_for()` to the per-dataflow fallback.
#'
#' @return Named list keyed by dataflow id (empty when unavailable)
#' @keywords internal
.card_dimension_store <- function() {
  if (!is.null(.RDM_ENV$card_dimstore)) {
    return(.RDM_ENV$card_dimstore)
  }
  store <- list()
  for (dir in .card_metadata_dirs()) {
    path <- file.path(dir, "_unicefdata_dataflow_metadata.yaml")
    if (!file.exists(path)) next
    # `series_count` runs past .Machine$integer.max in this store, which makes
    # yaml's default int handler warn once per dataflow; read those as doubles.
    doc <- tryCatch(
      suppressWarnings(yaml::read_yaml(
        path, handlers = list(int = function(x) as.numeric(x))
      )),
      error = function(e) NULL
    )
    if (is.null(doc)) next
    flows <- doc$dataflows
    if (!is.null(flows) && length(flows) > 0) {
      store <- flows
      break
    }
  }
  .RDM_ENV$card_dimstore <- store
  store
}

#' Load a raw dataflow schema YAML (`dataflows/<DF>.yaml`), memoized
#'
#' Returns the raw parsed document (not dataflow_schema()'s flattened view,
#' which drops the per-dimension `values` the card needs). Never errors.
#'
#' @param dataflow_id Character. Dataflow id, e.g. "CME"
#' @return Named list (empty when the schema is unavailable)
#' @keywords internal
.card_dataflow_yaml <- function(dataflow_id) {
  key <- paste0("flow:", toupper(dataflow_id))
  if (is.null(.RDM_ENV$card_flows)) .RDM_ENV$card_flows <- list()
  if (!is.null(.RDM_ENV$card_flows[[key]])) {
    return(.RDM_ENV$card_flows[[key]])
  }
  fname <- paste0(toupper(dataflow_id), ".yaml")
  flow <- list()
  for (dir in .card_metadata_dirs()) {
    path <- file.path(dir, "dataflows", fname)
    if (!file.exists(path)) next
    loaded <- tryCatch(yaml::read_yaml(path), error = function(e) NULL)
    if (!is.null(loaded) && length(loaded) > 0) {
      flow <- loaded
      break
    }
  }
  .RDM_ENV$card_flows[[key]] <- flow
  flow
}

#' Load the dimension codelists (`_unicefdata_codelists.yaml`), memoized
#'
#' Skips candidate copies whose `codelists` block is empty - some mirrors ship
#' the file with an empty block while a later candidate carries the labels.
#'
#' @return Named list of codelists (empty when unavailable)
#' @keywords internal
.card_codelists <- function() {
  if (!is.null(.RDM_ENV$card_codelists)) {
    return(.RDM_ENV$card_codelists)
  }
  codelists <- list()
  for (dir in .card_metadata_dirs()) {
    path <- file.path(dir, "_unicefdata_codelists.yaml")
    if (!file.exists(path)) next
    doc <- tryCatch(yaml::read_yaml(path), error = function(e) NULL)
    if (is.null(doc)) next
    found <- doc$codelists
    if (!is.null(found) && length(found) > 0) {
      codelists <- found
      break
    }
  }
  .RDM_ENV$card_codelists <- codelists
  codelists
}

#' Human-readable label for a codelist value (`CL_<DIM>` convention)
#'
#' Graceful pass-through: returns `code` unchanged when the dimension, the
#' codelist or the code is unknown (e.g. SEX has no codelist on the API).
#'
#' @param dim Character. Dimension id, e.g. "WEALTH_QUINTILE"
#' @param code Character. Codelist value, e.g. "Q1"
#' @return Character. The label, or `code`
#' @keywords internal
.card_codelist_label <- function(dim, code) {
  codelists <- .card_codelists()
  cl <- codelists[[paste0("CL_", toupper(dim))]]
  if (is.list(cl)) {
    label <- cl$codes[[code]]
    if (!is.null(label) && length(label) > 0) {
      label <- as.character(label)[1]
      if (!is.na(label) && nzchar(label)) return(label)
    }
  }
  code
}


# =============================================================================
# #### 3. Value helpers ####
# =============================================================================

#' Drop absent/empty values; strip strings (omit-if-empty semantics)
#'
#' Mirrors the Python `_clean()`: NULL/NA/""/empty containers become NULL,
#' while FALSE and 0 survive.
#'
#' @param value Any value read from the metadata stores
#' @return The cleaned value, or NULL
#' @keywords internal
.card_clean <- function(value) {
  if (is.null(value)) return(NULL)
  if (is.list(value)) {
    cleaned <- lapply(value, .card_clean)
    keep <- !vapply(cleaned, is.null, logical(1))
    cleaned <- cleaned[keep]
    if (length(cleaned) == 0) return(NULL)
    return(cleaned)
  }
  if (length(value) == 0) return(NULL)
  if (is.character(value)) {
    value <- trimws(value)
    value <- value[!is.na(value) & nzchar(value)]
    if (length(value) == 0) return(NULL)
    return(value)
  }
  value <- value[!is.na(value)]
  if (length(value) == 0) return(NULL)
  value
}

#' Split a "a; b" single-line scalar into a character vector
#'
#' Values that already arrive as sequences are kept as-is (only stripped) -
#' the same rule as the Python `_as_list()`.
#'
#' @param value Scalar or vector read from the registry
#' @return Character vector, or NULL
#' @keywords internal
.card_as_list <- function(value) {
  already_list <- is.list(value) || length(value) > 1
  value <- .card_clean(value)
  if (is.null(value)) return(NULL)
  value <- as.character(unlist(value, use.names = FALSE))
  if (!already_list) {
    value <- unlist(strsplit(value, ";", fixed = TRUE), use.names = FALSE)
  }
  value <- trimws(value)
  value <- value[!is.na(value) & nzchar(value)]
  if (length(value) == 0) NULL else value
}

#' Split a long-form value into paragraphs on the "\\n\\n" separators
#'
#' @param text Character scalar (long-form card value)
#' @return Character vector of paragraphs (empty when there is no text)
#' @keywords internal
.card_paragraphs <- function(text) {
  if (is.null(text) || length(text) == 0 || !is.character(text)) {
    return(character(0))
  }
  text <- text[[1]]
  if (is.na(text) || !nzchar(trimws(text))) return(character(0))
  text <- gsub("\r\n", "\n", text, fixed = TRUE)
  text <- gsub("\r", "\n", text, fixed = TRUE)
  parts <- trimws(strsplit(text, "\n\n", fixed = TRUE)[[1]])
  parts[nzchar(parts)]
}

#' Set a section key only when the value survives .card_clean()
#' @keywords internal
.card_put <- function(section, key, value) {
  value <- .card_clean(value)
  if (!is.null(value)) section[[key]] <- value
  section
}


# =============================================================================
# #### 4. Category, dataflow and dimension resolution ####
# =============================================================================

#' Infer the organizational CATEGORY from an indicator code prefix
#'
#' Port of the Python `_infer_category()`: the first dataflow listed for the
#' code's prefix in `_dataflow_fallback_sequences.yaml`, else the prefix table
#' CARD_PREFIX_TO_CATEGORY, else "GLOBAL_DATAFLOW". Offline by construction.
#'
#' @param code Character. Indicator code
#' @return Character. Category name
#' @keywords internal
.card_category <- function(code) {
  prefix <- strsplit(code, "_", fixed = TRUE)[[1]]
  prefix <- if (length(prefix) > 0) prefix[[1]] else ""

  sequences <- tryCatch(.get_fallback_sequences(), error = function(e) NULL)
  if (!is.null(sequences) && nzchar(prefix) && prefix %in% names(sequences)) {
    candidates <- unlist(sequences[[prefix]], use.names = FALSE)
    if (length(candidates) > 0) return(as.character(candidates)[1])
  }

  if (nzchar(prefix) && prefix %in% names(CARD_PREFIX_TO_CATEGORY)) {
    return(CARD_PREFIX_TO_CATEGORY[[prefix]])
  }

  "GLOBAL_DATAFLOW"
}

#' The indicator's primary (first-listed) dataflow, or NULL
#'
#' Reads the canonical indicator metadata and returns `dataflows[[1]]` - the
#' indicator's actual primary dataflow, without the 404-avoidance overrides
#' (port of the Python `primary_dataflow()`).
#'
#' @param code Character. Indicator code
#' @return Character scalar, or NULL for tier-2/unknown codes
#' @keywords internal
.card_primary_dataflow <- function(code) {
  meta <- .card_codelist_metadata()[[code]]
  if (!is.list(meta)) return(NULL)
  dfs <- meta$dataflows
  if (is.null(dfs)) dfs <- meta$dataflow
  dfs <- .card_clean(dfs)
  if (is.null(dfs)) return(NULL)
  as.character(unlist(dfs, use.names = FALSE))[1]
}

#' The dataflow whose dimensions actually apply to this indicator
#'
#' A KNOWN_CORRECT_DATAFLOWS override wins over the metadata primary, so the
#' card reports the dimensions of the dataflow unicefData() really queries.
#'
#' @keywords internal
.card_dims_dataflow <- function(code) {
  override <- CARD_KNOWN_CORRECT_DATAFLOWS[[code]]
  if (!is.null(override)) return(override)
  .card_primary_dataflow(code)
}

#' Disaggregation dimensions the indicator itself records (may be empty)
#' @keywords internal
.card_indicator_disaggregations <- function(code) {
  meta <- .card_codelist_metadata()[[code]]
  if (!is.list(meta)) return(character(0))
  disagg <- .card_clean(meta$disaggregations)
  if (is.null(disagg)) return(character(0))
  as.character(unlist(disagg, use.names = FALSE))
}

#' Disaggregations from the dataflow schema store, with codelist labels
#'
#' Excludes the routing dimensions (REF_AREA, INDICATOR, TIME_PERIOD) and,
#' when the indicator records its own disaggregations, drops dataflow dims it
#' does not carry. `names` is present only when a label differs from its code.
#'
#' @param code Character. Indicator code
#' @return Unnamed list of list(dimension, codes, names)
#' @keywords internal
.card_dims_for <- function(code) {
  dataflow <- .card_dims_dataflow(code)
  if (is.null(dataflow)) return(list())

  # One source: the shared dimension store; the per-dataflow schema YAML is the
  # fallback for a metadata tree that predates it.
  raw <- list()
  store <- .card_dimension_store()[[toupper(dataflow)]]
  if (is.list(store) && length(store$dimensions) > 0) {
    for (dim_id in names(store$dimensions)) {
      values <- store$dimensions[[dim_id]]$values
      raw[[dim_id]] <- if (is.null(values)) character(0) else
        as.character(unlist(values, use.names = FALSE))
    }
  } else {
    flow <- .card_dataflow_yaml(dataflow)
    if (length(flow) == 0) return(list())
    for (dim in flow$dimensions) {
      if (!is.list(dim)) next
      dim_id <- dim$id
      if (is.null(dim_id) || !is.character(dim_id) || !nzchar(dim_id)) next
      values <- .card_clean(dim$values)
      raw[[dim_id]] <- if (is.null(values)) character(0) else
        as.character(unlist(values, use.names = FALSE))
    }
  }

  indicator_dims <- .card_indicator_disaggregations(code)
  out <- list()
  for (dim_id in sort(names(raw))) {         # deterministic, cross-language order
    if (dim_id %in% CARD_ROUTING_DIMS) next
    if (length(indicator_dims) > 0 && !(dim_id %in% indicator_dims)) next

    entry <- list(dimension = dim_id)
    codes <- raw[[dim_id]]
    codes <- codes[!is.na(codes) & nzchar(codes)]
    # A dimension above the cap is a data universe, not a disaggregation
    # codelist (MNCH.DATA_SOURCE has 2,878 entries): omit codes[] rather than
    # ship a silent partial list - the rule Python and Stata apply too.
    if (length(codes) > 0 && length(codes) <= CARD_MAX_CODES) {
      entry$codes <- codes
      labels <- vapply(
        codes, function(value) .card_codelist_label(dim_id, value),
        character(1), USE.NAMES = FALSE
      )
      if (any(labels != codes)) entry$names <- labels
    }
    out[[length(out) + 1L]] <- entry
  }
  out
}

#' Order-preserving de-duplication of a code vector
#'
#' RDM records can repeat a code in `related_indicators` (MNCH_ANC4 shipped
#' CME_MRM0 twice - six entries for five indicators), which made the
#' `Related (N)` tally and the `+K more` count dishonest. The sync step
#' de-duplicates at source; this guard is the independent, defensive layer, so
#' the card is right regardless of what the shipped YAML holds (roadmap pass
#' 3b). Mirrors the Python `_dedupe()`.
#'
#' @param codes Character vector
#' @return Character vector, duplicates and empties dropped, order kept
#' @keywords internal
.card_dedupe <- function(codes) {
  codes <- as.character(codes)
  codes <- codes[!is.na(codes) & nzchar(codes)]
  unique(codes)
}

#' Related indicator codes with names resolved where known
#'
#' Codes are de-duplicated order-preservingly, so `length(card$related)` is the
#' number of distinct related indicators.
#'
#' @keywords internal
.card_related_for <- function(record) {
  codes <- .card_as_list(record$related_indicators)
  if (is.null(codes)) return(list())
  codes <- .card_dedupe(codes)
  if (length(codes) == 0L) return(list())
  registry <- .card_registry()
  meta <- .card_codelist_metadata()
  out <- list()
  for (rel in codes) {
    entry <- list(code = rel)
    name <- NULL
    if (is.list(registry[[rel]])) name <- registry[[rel]]$name
    if (is.null(.card_clean(name)) && is.list(meta[[rel]])) name <- meta[[rel]]$name
    name <- .card_clean(name)
    if (!is.null(name)) entry$name <- as.character(name)[1]
    out[[length(out) + 1L]] <- entry
  }
  out
}

#' One-line citation naming the custodian/source and the metadata vintage
#' @keywords internal
.card_citation <- function(code, name, taxonomy, vintage) {
  who <- taxonomy$custodian
  if (is.null(who) || !nzchar(who[1])) {
    sources <- taxonomy$data_sources
    who <- if (!is.null(sources)) paste(sources, collapse = "; ") else NULL
  }
  if (is.null(who) || !nzchar(who[1])) who <- "UNICEF"
  who <- as.character(who)[1]
  label <- if (nzchar(name)) sprintf("%s (%s)", name, code) else code
  stamp <- if (nzchar(vintage)) sprintf(", vintage %s", substr(vintage, 1, 10)) else ""
  sprintf("%s. %s. %s%s.", who, label, CARD_PROVENANCE_SOURCE, stamp)
}

#' SDMX data URL for the indicator's primary dataflow
#' @keywords internal
.card_api_query <- function(code) {
  dataflow <- .card_primary_dataflow(code)
  if (is.null(dataflow)) return(NULL)
  sprintf(CARD_SDMX_DATA_URL, dataflow, code)
}


# =============================================================================
# #### 5. unicefCard() ####
# =============================================================================

#' @title Assemble the full indicator card (offline)
#' @description
#' Returns everything the package knows about one indicator as a single nested
#' list, built offline from the metadata that ships with the package: the
#' RDM-enriched registry, the long-form details file, the canonical SDMX
#' indicator metadata, the per-dataflow schemas and the dimension codelists.
#'
#' The field and section names are identical in the Python
#' (\code{get_indicator_card()}) and Stata mirrors, so the card is the single
#' contract behind \code{\link{unicefInfo}}, \code{\link{unicefDescribe}},
#' \code{\link{unicefSearch}} and the YAML export.
#'
#' Sections: \code{identity} (code, name, category, dataflows, found, has_rdm,
#' has_details), \code{reference} (definition, numerator, denominator,
#' additional_details, aggregation_method, aggregation_population),
#' \code{long_form} (rationale, concepts, computation_method, limitations,
#' sdg_progress_methodology - paragraphs preserved as \code{"\\n\\n"}),
#' \code{taxonomy} (sector, domain, subdomain, indicator_type, custodian,
#' co_custodians, data_sources, tags), \code{classification} (sdg_target,
#' sp_indicator and the six boolean flags), \code{related} (code/name pairs,
#' de-duplicated order-preservingly),
#' \code{dims} (dimension, codes, names), \code{links} (urn, api_query,
#' rdm_record) and \code{provenance} (rdm_id, rdm_published, metadata_vintage,
#' source, retrieved, citation).
#'
#' Keys with absent or empty values are dropped, and sections that end up empty
#' are dropped too; \code{code} and \code{found} are always present. Lookup
#' strips whitespace and is case-insensitive. Never raises: an unknown code
#' returns \code{list(code = , found = FALSE, message = )}.
#'
#' @param code Character. UNICEF indicator (RDM helix) code, e.g. "CME_MRY0T4".
#' @return A named list - the indicator card (see Description).
#' @seealso \code{\link{unicefInfo}}, \code{\link{unicefDescribe}},
#'   \code{\link{unicefSearch}}
#' @examples
#' \dontrun{
#' card <- unicefCard("CME_MRY0T4")
#' card$identity$name
#' card$classification$sdg_target
#' unicefCard("NO_SUCH_CODE")$found
#' }
#' @export
unicefCard <- function(code) {
  code <- .card_resolve_code(code)
  stores <- .card_records(code)
  record <- stores$record
  detail <- stores$detail
  meta <- stores$meta

  found <- length(record) > 0 || length(detail) > 0 || length(meta) > 0
  if (!found) {
    return(list(
      code = code,
      found = FALSE,
      message = sprintf(CARD_MSG_UNKNOWN, code)
    ))
  }

  has_rdm <- !is.null(record$rdm_id)
  has_details <- length(detail) > 0
  has_sdmx <- .card_has_sdmx(code)

  card <- list(code = code, found = TRUE)

  # -- identity ---------------------------------------------------------------
  name <- .card_clean(record$name)
  if (is.null(name)) name <- .card_clean(meta$name)
  name <- if (is.null(name)) NULL else as.character(name)[1]

  dataflows <- meta$dataflows
  if (is.null(dataflows)) dataflows <- record$dataflows
  dataflows <- .card_clean(dataflows)
  if (!is.null(dataflows)) dataflows <- as.character(unlist(dataflows, use.names = FALSE))

  identity <- list(code = code)
  identity <- .card_put(identity, "name", name)
  identity <- .card_put(identity, "category", .card_category(code))
  identity <- .card_put(identity, "dataflows", dataflows)
  identity$found <- TRUE
  identity$has_rdm <- has_rdm
  identity$has_details <- has_details
  identity$has_sdmx <- has_sdmx
  card$identity <- identity

  # -- reference (long text wins over the short registry copy) ----------------
  reference <- list()
  for (field in CARD_REFERENCE_FIELDS) {
    value <- detail[[field]]
    if (is.null(.card_clean(value))) value <- record[[field]]
    if (identical(field, "definition") && is.null(.card_clean(value))) {
      value <- meta$description
      if (is.null(.card_clean(value))) value <- record$description
    }
    reference <- .card_put(reference, field, value)
  }
  if (length(reference) > 0) card$reference <- reference

  # -- long_form (paragraphs preserved as "\n\n") ----------------------------
  long_form <- list()
  for (field in CARD_LONG_FORM_FIELDS) {
    value <- detail[[field]]
    if (is.null(.card_clean(value))) value <- record[[field]]
    long_form <- .card_put(long_form, field, value)
  }
  if (length(long_form) > 0) card$long_form <- long_form

  # -- taxonomy ---------------------------------------------------------------
  taxonomy <- list()
  for (field in CARD_TAXONOMY_FIELDS) {
    value <- record[[field]]
    if (field %in% CARD_LIST_FIELDS) {
      taxonomy <- .card_put(taxonomy, field, .card_as_list(value))
    } else {
      taxonomy <- .card_put(taxonomy, field, value)
    }
  }
  if (length(taxonomy) > 0) card$taxonomy <- taxonomy

  # -- classification ---------------------------------------------------------
  classification <- list()
  for (field in CARD_CLASSIFICATION_FIELDS) {
    value <- record[[field]]
    if (field %in% CARD_FLAG_FIELDS) {
      if (!is.null(value) && length(value) > 0 && !is.na(value[1])) {
        classification[[field]] <- isTRUE(as.logical(value)[1])
      }
    } else {
      classification <- .card_put(classification, field, value)
    }
  }
  if (length(classification) > 0) card$classification <- classification

  # -- related / dims ---------------------------------------------------------
  related <- .card_related_for(record)
  if (length(related) > 0) card$related <- related
  dims <- .card_dims_for(code)
  if (length(dims) > 0) card$dims <- dims

  # -- links ------------------------------------------------------------------
  links <- list()
  links <- .card_put(links, "urn", meta$urn)
  # No SDMX row means no dataflow to query: an api_query here would be a link
  # to a 404. The RDM record link below is the only one that works.
  if (has_sdmx) links <- .card_put(links, "api_query", .card_api_query(code))
  if (has_rdm) links$rdm_record <- sprintf(CARD_RDM_RECORD_URL, code)
  if (length(links) > 0) card$links <- links

  # -- provenance -------------------------------------------------------------
  vintage <- .card_vintage()
  provenance <- list()
  rdm_id <- .card_clean(record$rdm_id)
  if (!is.null(rdm_id)) {
    rdm_id <- rdm_id[[1]]
    provenance$rdm_id <- if (is.numeric(rdm_id) && rdm_id == round(rdm_id)) {
      as.integer(rdm_id)
    } else {
      rdm_id
    }
  }
  if (!is.null(record$rdm_published) && length(record$rdm_published) > 0) {
    provenance$rdm_published <- isTRUE(as.logical(record$rdm_published)[1])
  }
  provenance <- .card_put(provenance, "metadata_vintage", vintage)
  provenance$source <- CARD_PROVENANCE_SOURCE
  if (nzchar(vintage)) provenance$retrieved <- substr(vintage, 1, 10)
  provenance$citation <- .card_citation(
    code, if (is.null(name)) "" else name, taxonomy, vintage
  )
  card$provenance <- provenance

  # The locked three-way contract (roadmap pass 3d, item 1): a code known to
  # EITHER source renders a card and says which half is missing; only a code
  # known to neither is an error, and that path returned above.
  if (!has_sdmx) {
    card$message <- sprintf(CARD_MSG_NO_SDMX, code)
  } else if (!has_rdm) {
    card$message <- sprintf(CARD_MSG_NO_RDM, code)
  }

  card
}


# =============================================================================
# #### 6. Flat view + YAML export ####
# =============================================================================

#' Flatten a card into unicefDescribe()'s historical return shape
#'
#' The flat view is the short registry record merged with the long-form details
#' record (long text overriding the truncated short copy) plus `code` and, for
#' codes without an RDM record, `message`. Multi-value fields keep their
#' original "a; b" scalars here - the card is the only place they become lists.
#'
#' @param card A card from \code{unicefCard()}
#' @return Named list (flat record), or a code/message pair for unknown codes
#' @keywords internal
.card_to_describe <- function(card) {
  code <- card$code %||% ""
  if (!isTRUE(card$found)) {
    return(list(
      code = code,
      message = card$message %||% sprintf(CARD_MSG_UNKNOWN, code)
    ))
  }
  stores <- .card_records(code)
  flat <- stores$record
  for (key in names(stores$detail)) {
    flat[[key]] <- stores$detail[[key]]
  }
  flat$code <- code
  if (!is.null(card$message)) flat$message <- card$message
  flat
}

#' Prepare a card for emission (sequences stay sequences)
#'
#' yaml::as.yaml() writes a length-1 character vector as a scalar, which would
#' silently turn a one-element list (e.g. a single tag) into a string and break
#' parity with the Python export. Wrapping the known list-valued fields in
#' as.list() forces a sequence at any length. The same wrapping keeps
#' jsonlite's `auto_unbox = TRUE` from collapsing a one-element `dataflows` to
#' a bare string, so both encodings need it.
#'
#' @keywords internal
.card_yaml_ready <- function(card) {
  seq_field <- function(x) if (is.null(x)) NULL else as.list(as.character(x))

  if (!is.null(card$identity$dataflows)) {
    card$identity$dataflows <- seq_field(card$identity$dataflows)
  }
  for (field in CARD_LIST_FIELDS) {
    if (!is.null(card$taxonomy[[field]])) {
      card$taxonomy[[field]] <- seq_field(card$taxonomy[[field]])
    }
  }
  if (!is.null(card$dims)) {
    card$dims <- lapply(card$dims, function(dim) {
      if (!is.null(dim$codes)) dim$codes <- seq_field(dim$codes)
      if (!is.null(dim$names)) dim$names <- seq_field(dim$names)
      dim
    })
  }
  card
}

#' Build the export document - the one payload both writers serialise
#'
#' Mirrors the Python \code{card_document()}: a top-level `_metadata` provenance
#' block (generated_by, content_type, code, metadata_vintage, rdm_record,
#' api_query and generated_at when supplied) followed by `code`, `found`, an
#' optional `message`, and the card sections in CARD_SECTIONS order.
#'
#' YAML and JSON are the *same* document in two encodings, so this is the single
#' place the exported key set is decided - assembling each format separately is
#' how the two drifted apart before.
#'
#' Exporting an UNKNOWN code is an error in all three languages: this function
#' stops(), Python's \code{card_document()} raises KeyError and Stata exits 111.
#' A \code{found: false} document is not a card - writing one handed downstream
#' readers an artifact that looked like one. A code that IS known but carries no
#' RDM record still exports: that is a real card with fewer sections.
#'
#' @param card A card from \code{unicefCard()}
#' @param generated_at Optional ISO-8601 timestamp for the provenance block.
#'   Never auto-filled, so exports stay byte-reproducible.
#' @return A named list, ready for yaml::as.yaml() or jsonlite::toJSON()
#' @keywords internal
.card_document <- function(card, generated_at = NULL) {
  if (!isTRUE(card$found)) {
    stop(
      card$message %||% sprintf(
        "indicator '%s' not found in the unicefData registry", card$code %||% ""
      ),
      call. = FALSE
    )
  }

  version <- tryCatch(
    as.character(utils::packageVersion("unicefData")),
    error = function(e) "dev"
  )

  links <- card$links %||% list()
  provenance <- card$provenance %||% list()

  header <- list(
    generated_by = sprintf("unicefData R %s", version),
    content_type = "indicator_card",
    code = card$code %||% ""
  )
  header <- .card_put(header, "metadata_vintage", provenance$metadata_vintage)
  header <- .card_put(header, "rdm_record", links$rdm_record)
  header <- .card_put(header, "api_query", links$api_query)
  header <- .card_put(header, "generated_at", generated_at)

  ready <- .card_yaml_ready(card)
  document <- list(`_metadata` = header)
  document$code <- card$code %||% ""
  document$found <- isTRUE(card$found)
  if (!is.null(card$message)) document$message <- card$message
  for (section in CARD_SECTIONS) {
    if (!is.null(ready[[section]])) document[[section]] <- ready[[section]]
  }
  document
}

#' Resolve the export encoding: explicit `format` wins, else the extension
#'
#' ".json" means JSON; ".yaml"/".yml" (and any other suffix) mean YAML, which
#' stays the default so an extension-less path keeps its historical behaviour.
#' Same rule in Python (\code{export_format_for()}) and Stata
#' (\code{_unicef_cardexp_fmt()}). An explicit format naming no encoding is an
#' error rather than a silent fallback - falling back silently is what let
#' \code{file = "card.json"} write YAML.
#'
#' @param file Character. Destination path
#' @param format Character or NULL. "yaml" or "json"
#' @return "yaml" or "json"
#' @keywords internal
.card_export_format <- function(file, format = NULL) {
  if (!is.null(format) && length(format) > 0 && nzchar(trimws(as.character(format)[1]))) {
    wanted <- sub("^\\.", "", tolower(trimws(as.character(format)[1])))
    if (wanted %in% c("yaml", "yml")) return("yaml")
    if (identical(wanted, "json")) return("json")
    stop(sprintf(
      "unknown export format '%s' (expected 'yaml' or 'json')",
      as.character(format)[1]
    ), call. = FALSE)
  }
  suffix <- tolower(tools::file_ext(file))
  if (identical(suffix, "json")) "json" else "yaml"
}

#' Write a card as a standalone single-indicator YAML file
#'
#' Mirrors the Python \code{card_to_yaml()}. Long-form paragraphs survive as
#' literal block scalars, and the file round-trips through yaml::read_yaml() /
#' Python's yaml.safe_load().
#'
#' Always writes YAML, whatever the file extension - use
#' \code{.card_export()} (or \code{unicefDescribe(file = )}) to pick the
#' encoding from the path.
#'
#' @param card A card from \code{unicefCard()}
#' @param file Character. Destination path (parent directories are created)
#' @param generated_at Optional ISO-8601 timestamp for the provenance block.
#'   Never auto-filled, so exports stay byte-reproducible.
#' @return The file path, invisibly
#' @keywords internal
.card_to_yaml <- function(card, file, generated_at = NULL) {
  document <- .card_document(card, generated_at = generated_at)

  dir.create(dirname(file), recursive = TRUE, showWarnings = FALSE)
  text <- yaml::as.yaml(
    document,
    handlers = list(logical = yaml::verbatim_logical)
  )
  writeLines(enc2utf8(text), file, useBytes = TRUE, sep = "")
  invisible(file)
}

#' Write a card as a standalone single-indicator JSON file
#'
#' The same document as \code{.card_to_yaml()} - same keys, same values, same
#' order - so the two files are interchangeable inputs downstream. JSON is the
#' form the factsheet template's data island and jq pipelines read natively;
#' long-form paragraphs travel as real "\\n\\n" inside JSON strings.
#'
#' Uses jsonlite, which is already an Imports dependency of this package (no new
#' dependency): \code{auto_unbox = TRUE} keeps scalars scalar while the
#' list-valued fields wrapped by \code{.card_yaml_ready()} stay arrays even at
#' length 1, and jsonlite writes UTF-8 directly rather than \\uXXXX escapes, so
#' accented names and the card's glyphs survive as themselves.
#'
#' @param card A card from \code{unicefCard()}
#' @param file Character. Destination path (parent directories are created)
#' @param generated_at Optional ISO-8601 timestamp for the provenance block.
#' @return The file path, invisibly
#' @keywords internal
.card_to_json <- function(card, file, generated_at = NULL) {
  document <- .card_document(card, generated_at = generated_at)

  dir.create(dirname(file), recursive = TRUE, showWarnings = FALSE)
  text <- jsonlite::toJSON(
    document,
    auto_unbox = TRUE,
    pretty = 2,
    null = "null",
    na = "null",
    digits = NA
  )
  writeLines(enc2utf8(as.character(text)), file, useBytes = TRUE)
  invisible(file)
}

#' Write a card as YAML *or* JSON, inferring the format from the file name
#'
#' The pass-3 export contract: "card.yaml" gets YAML, "card.json" gets JSON, and
#' \code{format = "json"}/\code{"yaml"} overrides the extension. Both encodings
#' carry identical keys and values.
#'
#' @param card A card from \code{unicefCard()}
#' @param file Character. Destination path (parent directories are created)
#' @param generated_at Optional ISO-8601 timestamp for the provenance block.
#' @param format Character or NULL. "yaml" or "json"; NULL infers from `file`.
#' @return The file path, invisibly
#' @keywords internal
.card_export <- function(card, file, generated_at = NULL, format = NULL) {
  if (identical(.card_export_format(file, format), "json")) {
    return(.card_to_json(card, file, generated_at = generated_at))
  }
  .card_to_yaml(card, file, generated_at = generated_at)
}


# =============================================================================
# #### 7. Text renderer ####
# =============================================================================

#' Wrap text like Python's textwrap (no long-word or hyphen breaking)
#'
#' Greedy fill over whitespace-preserving chunks: internal runs of spaces are
#' kept (the Flags line depends on them), leading/trailing whitespace on a line
#' is dropped, and a token longer than the line simply overflows.
#'
#' @param text Character scalar to wrap
#' @param width Integer. Total line width, indent included
#' @param initial_indent,subsequent_indent Character prefixes
#' @return Character vector of lines
#' @keywords internal
.card_wrap_text <- function(text, width = CARD_WIDTH,
                            initial_indent = "", subsequent_indent = "") {
  text <- gsub("[\t\n\v\f\r]", " ", text)
  if (!nzchar(text)) return(character(0))
  chunks <- regmatches(text, gregexpr("[ ]+|[^ ]+", text))[[1]]

  lines <- character(0)
  i <- 1L
  n <- length(chunks)
  while (i <= n) {
    indent <- if (length(lines) == 0L) initial_indent else subsequent_indent
    if (length(lines) > 0L && grepl("^ +$", chunks[[i]])) {
      i <- i + 1L
      if (i > n) break
    }
    room <- width - nchar(indent)
    current <- character(0)
    used <- 0L
    while (i <= n) {
      size <- nchar(chunks[[i]])
      if (used + size > room) break
      current <- c(current, chunks[[i]])
      used <- used + size
      i <- i + 1L
    }
    if (length(current) == 0L && i <= n) {
      current <- chunks[[i]]
      i <- i + 1L
    }
    if (length(current) > 0L && grepl("^ +$", current[[length(current)]])) {
      current <- current[-length(current)]
    }
    if (length(current) > 0L) {
      lines <- c(lines, paste0(indent, paste(current, collapse = "")))
    }
  }
  lines
}

#' Wrap a paragraph at a fixed indent
#' @keywords internal
.card_wrap <- function(text, indent, width = CARD_WIDTH) {
  pad <- strrep(" ", indent)
  lines <- .card_wrap_text(text, width, pad, pad)
  if (length(lines) == 0L) paste0(pad, text) else lines
}

#' Wrap an unbreakable token (a URL) so it can never overrun the card
#'
#' `.card_wrap_text()` lets an over-long token overflow - correct for prose, but
#' a 100-character API-query URL then punches straight through the rule. URLs
#' are the only card content that needs a hard break, so they get their own
#' wrapper (Python: `textwrap.wrap(..., break_long_words=True)`).
#'
#' @param text Character scalar
#' @param indent,width Integers
#' @return Character vector of lines, none wider than `width`
#' @keywords internal
.card_wrap_hard <- function(text, indent, width) {
  pad <- strrep(" ", indent)
  room <- max(width - indent, 8L)
  out <- character(0)
  rest <- as.character(text)[1]
  while (nchar(rest) > room) {
    out <- c(out, paste0(pad, substr(rest, 1L, room)))
    rest <- substr(rest, room + 1L, nchar(rest))
  }
  c(out, paste0(pad, rest))
}

#' Clamp a requested card width into the renderable range
#' @keywords internal
.card_clamp_width <- function(width) {
  value <- suppressWarnings(as.integer(width)[1])
  if (length(value) == 0L || is.na(value)) return(CARD_WIDTH)
  max(CARD_MIN_WIDTH, min(CARD_MAX_WIDTH, value))
}

#' The card width to use when the caller names none
#'
#' The console's own width (`getOption("width")`, which RStudio/Positron and a
#' terminal R keep current), clamped to CARD_MIN_WIDTH/CARD_MAX_WIDTH - the same
#' contract as Python's `terminal_width()` and the Stata card's `c(linesize)`.
#'
#' @return Integer
#' @keywords internal
.card_terminal_width <- function() {
  .card_clamp_width(getOption("width", CARD_WIDTH))
}

#' `width = NULL` means "ask the console"; anything else is clamped
#' @keywords internal
.card_resolve_width <- function(width = NULL) {
  if (is.null(width)) .card_terminal_width() else .card_clamp_width(width)
}

#' Two-column card field: label in the gutter, value wrapped at col 15
#' @keywords internal
.card_field_lines <- function(label, value, width = CARD_WIDTH) {
  paras <- if (is.character(value)) .card_paragraphs(value) else character(0)
  if (length(paras) == 0L) return(character(0))
  head <- formatC(paste0(" ", label), width = CARD_GUTTER, flag = "-")
  pad <- strrep(" ", CARD_GUTTER)
  first <- .card_wrap_text(paras[[1]], width, head, pad)
  if (length(first) == 0L) first <- paste0(head, paras[[1]])
  lines <- first
  if (length(paras) > 1L) {
    for (para in paras[-1]) {
      lines <- c(lines, .card_wrap(para, CARD_GUTTER, width))
    }
  }
  lines
}

#' One "Indicator details" section: label line, then body at the gutter
#'
#' Layout v2: the label owns its line (narrative labels are longer than the
#' gutter), the body starts at column 15 like every card value, and the
#' "(paragraph 1 of N)" annotation appears only when N > 1, at a fixed column
#' so the annotations align. The annotation names no option - the section
#' header carries the one `full = TRUE` hint.
#'
#' @keywords internal
.card_section_lines <- function(label, text, full, width = CARD_WIDTH) {
  paras <- .card_paragraphs(text)
  if (length(paras) == 0L) return(character(0))
  head <- sprintf(" %s", label)
  if (!isTRUE(full) && length(paras) > 1L) {
    annotation <- sprintf("(paragraph 1 of %d)", length(paras))
    head <- paste0(head, strrep(" ", max(CARD_ANNOT_COL - nchar(head), 2L)), annotation)
  }
  lines <- head
  shown <- if (isTRUE(full)) paras else paras[1]
  for (i in seq_along(shown)) {
    lines <- c(lines, .card_wrap(shown[[i]], CARD_GUTTER, width))
    if (i < length(shown)) lines <- c(lines, "")
  }
  lines
}

#' "Indicator details" banner with the right-aligned `full = TRUE` hint
#'
#' The hint is shown once for the whole tail (never repeated per section) and
#' disappears under full = TRUE, where there is nothing more to print.
#'
#' @keywords internal
.card_details_header_lines <- function(full, width = CARD_WIDTH) {
  head <- paste0(" ", CARD_DETAILS_HEADER)
  if (isTRUE(full)) return(head)
  tag <- "full text: full = TRUE"
  paste0(head, strrep(" ", max(width - nchar(head) - nchar(tag), 2L)), tag)
}

#' Header lines: "CODE - Name" with the SDG target right-aligned
#'
#' A name too long for one line wraps onto a second line at the card gutter
#' (column 15) instead of being truncated mid-phrase; the SDG target stays
#' right-aligned on the first line either way.
#'
#' @keywords internal
.card_header_lines <- function(card, width = CARD_WIDTH) {
  code <- card$code %||% ""
  name <- card$identity$name %||% ""
  text <- if (nzchar(name)) sprintf("%s \u2014 %s", code, name) else as.character(code)
  text <- trimws(gsub("[[:space:]]+", " ", text))
  sdg <- card$classification$sdg_target
  tag <- if (!is.null(sdg) && nzchar(sdg[1])) sprintf("SDG %s", sdg[1]) else ""

  room <- if (nzchar(tag)) width - nchar(tag) - 2L else width
  chunks <- .card_wrap_text(text, max(room - 1L, CARD_GUTTER), " ", "")
  if (length(chunks) == 0L) chunks <- paste0(" ", text)

  first <- chunks[[1]]
  remainder <- trimws(substring(text, nchar(trimws(first)) + 1L))
  if (nzchar(tag)) {
    first <- paste0(first, strrep(" ", max(width - nchar(first) - nchar(tag), 1L)), tag)
  }
  lines <- first
  if (nzchar(remainder)) lines <- c(lines, .card_wrap(remainder, CARD_GUTTER, width))
  lines
}

#' Flag line with ASCII glyphs (x / -), matching the shipped Stata card
#' @keywords internal
.card_flags_line <- function(classification) {
  glyph <- function(field) if (isTRUE(classification[[field]])) "x" else "-"
  line <- sprintf(
    "SDG %s   SOWC %s   COVID %s   Emergency %s",
    glyph("is_sdg"), glyph("is_sowc"), glyph("is_covid"), glyph("is_emergency")
  )
  if (isTRUE(classification$is_countdown2030)) line <- paste0(line, "   Countdown2030 x")
  if (isTRUE(classification$is_unicef_custodian)) line <- paste0(line, "   Custodian x")
  line
}

#' The `Links` row - labelled affordances, never a raw URL inline
#'
#' A printed URL is 100+ characters and blew straight through the card rule at
#' every width (the defect layout v2 removed from the Stata card, which prints
#' browse links instead). The row carries the same labels the Stata card shows -
#' `methodology & limitations - RDM record - API query` - and the URLs
#' themselves are listed under `full = TRUE`, one per line on the card gutter,
#' hard-wrapped so no rendered line can exceed the card width.
#'
#' @param links The card's `links` section
#' @param full Logical. List the URLs under the row
#' @param width Integer. Card width
#' @return Character vector of lines
#' @keywords internal
.card_link_lines <- function(links, full, width) {
  labels <- "methodology & limitations"
  urls <- character(0)
  if (!is.null(links$rdm_record)) {
    labels <- c(labels, "RDM record")
    urls <- c(urls, as.character(links$rdm_record)[1])
  }
  if (!is.null(links$api_query)) {
    labels <- c(labels, "API query")
    urls <- c(urls, as.character(links$api_query)[1])
  }
  lines <- .card_field_lines("Links", paste(labels, collapse = " \u00b7 "), width)
  if (isTRUE(full)) {
    for (url in urls) lines <- c(lines, .card_wrap_hard(url, CARD_GUTTER, width))
  }
  lines
}

#' Render a card as the plain-text info card
#'
#' Section order mirrors the Python and Stata info cards, layout v2 (roadmap
#' pass 3b) - the facts block is complete before the narrative:
#'
#' \preformatted{
#' ------------------------------------------------------------
#'  CME_MRY0T4 - Under-five mortality rate           SDG 3.2.1
#' ------------------------------------------------------------
#'  Definition    Probability of dying between birth and ...
#'  Sector        Child mortality - Type: Impact
#'  Flags         SDG x   SOWC -   COVID -   Emergency -
#'  Dataflow      CME, GLOBAL_DATAFLOW
#'  Disaggreg.    SEX (F M _T) - WEALTH_QUINTILE (Q1 ... _T)
#'  Related (26)  SP_NUM_CEF - MNCH_ANC4 - ... - +22 more
#'  Links         methodology & limitations - RDM record - API query
#' ------------------------------------------------------------
#'  Indicator details                 full text: full = TRUE
#' ------------------------------------------------------------
#'  Why it matters
#'                Mortality rates among young children ...
#'  Computation method            (paragraph 1 of 5)
#'                The UN Inter-agency Group ...
#' ------------------------------------------------------------
#'  Fetch: unicefData(indicator = "CME_MRY0T4")
#' ------------------------------------------------------------
#' }
#'
#' One gutter throughout: labels at column 2, values and narrative bodies at
#' column 15. The "Indicator details" block is omitted whole - header, rule and
#' all - for the 661 of 738 indicators with no long-form record.
#'
#' The \code{Fetch:} hint carries no \code{countries =} - that is the call which
#' pulls every country, matching the clickable Stata card.
#'
#' @param card A card from \code{unicefCard()}
#' @param full Logical. Print every paragraph of the long-form sections (and
#'   the link URLs)
#' @param width Integer or NULL. Card width; NULL asks the console
#'   (\code{getOption("width")}), clamped to 40...255. No rendered line ever
#'   exceeds it.
#' @return Character scalar (the whole card, newline separated)
#' @keywords internal
.card_format <- function(card, full = FALSE, width = NULL) {
  width <- .card_resolve_width(width)
  rule <- strrep("-", width)
  if (!isTRUE(card$found)) {
    return(paste(c(
      rule,
      sprintf(" %s \u2014 not found", card$code %||% ""),
      rule,
      .card_wrap(card$message %||% "", 1L, width),
      rule
    ), collapse = "\n"))
  }

  reference <- card$reference %||% list()
  taxonomy <- card$taxonomy %||% list()
  classification <- card$classification %||% list()
  long_form <- card$long_form %||% list()
  identity <- card$identity %||% list()
  links <- card$links %||% list()

  lines <- c(rule, .card_header_lines(card, width), rule)
  lines <- c(lines, .card_field_lines("Definition", reference$definition, width))

  # Sector - Type - Source
  parts <- as.character(c(taxonomy$sector, taxonomy$domain, taxonomy$subdomain))
  parts <- unique(parts[!is.na(parts) & nzchar(parts)])
  sector_line <- paste(parts, collapse = " > ")
  if (!is.null(taxonomy$indicator_type)) {
    sector_line <- paste0(
      sector_line, if (nzchar(sector_line)) " \u00b7 " else "",
      "Type: ", taxonomy$indicator_type[1]
    )
  }
  source <- taxonomy$custodian
  if (is.null(source) && !is.null(taxonomy$data_sources)) {
    source <- paste(taxonomy$data_sources, collapse = "; ")
  }
  if (!is.null(source)) {
    sector_line <- paste0(
      sector_line, if (nzchar(sector_line)) " \u00b7 " else "",
      "Source: ", source[1]
    )
  }
  lines <- c(lines, .card_field_lines("Sector", sector_line, width))

  if (isTRUE(identity$has_rdm)) {
    lines <- c(lines, .card_field_lines("Flags", .card_flags_line(classification), width))
  }

  if (!is.null(identity$dataflows)) {
    lines <- c(lines, .card_field_lines(
      "Dataflow", paste(identity$dataflows, collapse = ", "), width
    ))
  }

  dims <- card$dims %||% list()
  if (length(dims) > 0) {
    items <- vapply(dims, function(dim) {
      if (!is.null(dim$codes)) {
        sprintf("%s (%s)", dim$dimension, paste(dim$codes, collapse = " "))
      } else {
        dim$dimension
      }
    }, character(1))
    lines <- c(lines, .card_field_lines(
      "Disaggreg.", paste(items, collapse = " \u00b7 "), width
    ))
  }

  # Dedupe again at render time: a hand-built card never shows a dishonest tally.
  related <- .card_dedupe(vapply(
    card$related %||% list(), function(item) item$code %||% "", character(1)
  ))
  if (length(related) > 0) {
    shown <- related[seq_len(min(CARD_RELATED_SHOWN, length(related)))]
    text <- paste(shown, collapse = CARD_RELATED_SEP)
    extra <- length(related) - length(shown)
    if (extra > 0) {
      text <- paste0(text, CARD_RELATED_SEP, sprintf("+%d more", extra))
    }
    lines <- c(lines, .card_field_lines(
      sprintf("Related (%d)", length(related)), text, width
    ))
  }

  lines <- c(lines, .card_link_lines(links, full, width))

  # The card NEVER dead-ends and never lies about what it is showing: when one
  # of the two upstream halves is missing, say so ON the card rather than only
  # in the returned list (roadmap pass 3d, item 1).
  if (!is.null(card$message)) {
    lines <- c(lines, .card_field_lines("Note", card$message, width))
  }

  lines <- c(lines, rule)

  # -- Indicator details: the narrative tail, omitted whole when empty --------
  body <- c(
    .card_section_lines("Why it matters", long_form$rationale, full, width),
    .card_section_lines("Concepts", long_form$concepts, full, width),
    .card_section_lines("Computation method", long_form$computation_method, full, width),
    .card_section_lines("Limitations", long_form$limitations, full, width)
  )
  if (length(body) > 0) {
    lines <- c(lines, .card_details_header_lines(full, width), rule, body, rule)
  }

  # The suggested call fetches EVERY country: omitting `countries` is the
  # engine's documented "all countries" form, and a hint that hardcoded a
  # two-country subset handed anyone who copied it two countries instead of the
  # database (roadmap, "Bug - clickable Fetch/search links suggest a 2-country
  # subset"). The filtered form stays a labelled example in the docs.
  footer <- if (identical(identity$has_sdmx, FALSE)) {
    # Reference-only: no dataflow to fetch from, so a fetch hint would hand the
    # reader a query that can only come back empty.
    sprintf('Reference only: unicefDescribe("%s")', card$code %||% "")
  } else {
    sprintf('Fetch: unicefData(indicator = "%s")', card$code %||% "")
  }
  lines <- c(lines, .card_wrap(footer, 1L, width))
  paste(c(lines, rule), collapse = "\n")
}


#' @title Print the indicator card
#' @description
#' Prints the plain-text indicator card and returns the card invisibly. The
#' layout mirrors the Python \code{info()} and the Stata \code{info()} card
#' (layout v2) - the same section order and labels in all three languages:
#' \enumerate{
#'   \item header - \code{CODE - Name} with the SDG target right-aligned (a
#'     long name wraps to a second line at the gutter rather than truncating);
#'   \item \strong{facts}, complete before any narrative - \code{Definition},
#'     \code{Sector} (type and source on the same line), \code{Flags},
#'     \code{Dataflow}, \code{Disaggreg.}, \code{Related (N)} (distinct codes,
#'     the first four then \code{+K more}) and \code{Links} (labelled
#'     affordances - \code{methodology & limitations - RDM record - API query};
#'     the URLs themselves are listed at the gutter under \code{full = TRUE},
#'     never inline where they would overrun the rule);
#'   \item \code{Indicator details} - \code{Why it matters}, \code{Concepts},
#'     \code{Computation method}, \code{Limitations}. Only the first paragraph
#'     of each is printed, and a section with more carries
#'     \code{(paragraph 1 of N)}; the block header names the option once
#'     (\code{full text: full = TRUE}). The whole block is omitted for
#'     indicators with no long-form record;
#'   \item the closing \code{Fetch:} hint.
#' }
#' The card is rendered at the \strong{console's width}
#' (\code{getOption("width")}, clamped to 40...255), exactly as the Stata card
#' tracks \code{c(linesize)}; labels sit at column 2 and every value and
#' narrative body at column 15.
#'
#' The \code{Fetch:} hint carries \strong{no} \code{countries =}: that is the
#' call which pulls every country, matching the clickable Stata card. Add
#' \code{countries = c("AFG", "BGD")} yourself to restrict the pull.
#'
#' @param code Character. UNICEF indicator code, e.g. "CME_MRY0T4".
#' @param full Logical. If TRUE, print every paragraph of the long-form
#'   sections instead of only the first-paragraph tier (and drop the tiering
#'   annotations), plus the link URLs.
#' @param width Integer or NULL. Card width; NULL (default) uses the console
#'   width, clamped to 40...255.
#' @return Invisibly returns the card from \code{\link{unicefCard}}, with class
#'   \code{"unicefCard"} so it re-renders when printed at the console.
#' @seealso \code{\link{unicefCard}}, \code{\link{unicefDescribe}}
#' @examples
#' \dontrun{
#' unicefInfo("CME_MRY0T4")
#' unicefInfo("CME_MRY0T4", full = TRUE)
#' unicefInfo("CME_MRY0T4", width = 110)
#'
#' card <- unicefInfo("NT_ANT_HAZ_NE2_MOD")
#' card$classification$is_sdg
#' }
#' @export
unicefInfo <- function(code, full = FALSE, width = NULL) {
  card <- unicefCard(code)
  attr(card, "full") <- isTRUE(full)
  class(card) <- c("unicefCard", "list")
  cat(.card_format(card, full = full, width = width), "\n", sep = "")
  invisible(card)
}


#' @title Print method for indicator cards
#' @description Renders a \code{unicefCard} object as the plain-text card.
#' @param x A \code{unicefCard} object (from \code{\link{unicefInfo}}).
#' @param full Logical. Print every long-form paragraph. Defaults to the value
#'   used when the card was created.
#' @param width Integer or NULL. Card width; NULL (default) uses the console
#'   width, clamped to 40...255.
#' @param ... Ignored.
#' @return Invisibly returns \code{x}.
#' @export
print.unicefCard <- function(x, full = NULL, width = NULL, ...) {
  if (is.null(full)) full <- isTRUE(attr(x, "full"))
  cat(.card_format(x, full = full, width = width), "\n", sep = "")
  invisible(x)
}


# =============================================================================
# #### 8. Search over the card store ####
# =============================================================================

#' Lightweight per-code search rows built from the card store
#'
#' Each row carries the searchable free-text fields plus the filterable card
#' facets. Cached in .RDM_ENV and invalidated by .rdm_clear_cache(). Building
#' the index never reads a dataflow schema - it is the search-shaped projection
#' of the same store the card is assembled from.
#'
#' @param refresh Logical. Rebuild even when a cached index exists
#' @return Named list of search rows, keyed by indicator code
#' @keywords internal
.card_search_index <- function(refresh = FALSE) {
  if (!refresh && !is.null(.RDM_ENV$card_index)) {
    return(.RDM_ENV$card_index)
  }

  registry <- .card_registry()
  details <- .card_details()
  meta_store <- .card_codelist_metadata()
  scalar <- function(value) {
    value <- .card_clean(value)
    if (is.null(value)) "" else as.character(value)[1]
  }

  index <- list()
  for (code in names(registry)) {
    record <- registry[[code]]
    if (!is.list(record)) next
    detail <- details[[code]]
    if (!is.list(detail)) detail <- list()

    tags <- .card_as_list(record$tags)
    if (is.null(tags)) tags <- character(0)

    row <- list(
      code = code,
      dataflows = .card_dataflows_of(code, record, meta_store),
      name = scalar(record$name),
      sector = scalar(record$sector),
      indicator_type = scalar(record$indicator_type),
      sdg_target = scalar(record$sdg_target),
      custodian = scalar(record$custodian),
      co_custodians = scalar(record$co_custodians),
      tags = tags,
      flags = CARD_FLAG_FIELDS[vapply(
        CARD_FLAG_FIELDS, function(f) isTRUE(record[[f]]), logical(1)
      )]
    )

    definition <- detail$definition
    if (is.null(.card_clean(definition))) definition <- record$definition
    if (is.null(.card_clean(definition))) definition <- record$description

    text <- list(
      code = code,
      name = row$name,
      definition = scalar(definition)
    )
    for (field in c("rationale", "concepts", "computation_method", "limitations")) {
      value <- detail[[field]]
      if (is.null(.card_clean(value))) value <- record[[field]]
      text[[field]] <- scalar(value)
    }
    text$tags <- paste(tags, collapse = "; ")
    row$text <- text

    index[[code]] <- row
  }

  .RDM_ENV$card_index <- index
  index
}

#' "field: ...matched text..." - a one-line why-it-matched fragment
#' @keywords internal
.card_snippet <- function(field, text, needle, context = 30L) {
  flat <- gsub("\\s+", " ", trimws(text))
  pos <- regexpr(tolower(needle), tolower(flat), fixed = TRUE)[[1]]
  if (pos < 1L) {
    return(trimws(sprintf("%s: %s", field, substr(flat, 1L, context * 2L))))
  }
  start <- max(1L, pos - context)
  end <- min(nchar(flat), pos + nchar(needle) - 1L + context)
  fragment <- substr(flat, start, end)
  if (start > 1L) fragment <- paste0("...", fragment)
  if (end < nchar(flat)) fragment <- paste0(fragment, "...")
  sprintf("%s: %s", field, fragment)
}

#' Split a user `flags` value into recognised and unrecognised names
#'
#' Accepts one name or a vector, with or without the `is_` prefix and with `-`
#' in place of `_`. A non-empty `flags` whose known set is empty must match
#' NOTHING - the filter is never silently dropped (roadmap pass 3b, finding 1).
#' Mirrors Python `normalize_flags()` and the Stata normaliser.
#'
#' @param flags Character vector (or NULL)
#' @return list(known = character, unknown = character)
#' @keywords internal
.card_normalize_flags <- function(flags) {
  empty <- list(known = character(0), unknown = character(0))
  if (is.null(flags)) return(empty)
  raw <- as.character(unlist(flags, use.names = FALSE))
  raw <- raw[!is.na(raw)]
  raw <- raw[nzchar(trimws(raw))]
  if (length(raw) == 0L) return(empty)

  key <- tolower(trimws(raw))
  key <- gsub("-", "_", key, fixed = TRUE)
  key <- ifelse(startsWith(key, "is_"), key, paste0("is_", key))
  ok <- key %in% CARD_FLAG_FIELDS
  list(known = unique(key[ok]), unknown = trimws(raw[!ok]))
}

#' Was a search filter SUPPLIED at all?
#'
#' The locked rule, identical in Python (`filter_supplied()`) and Stata
#' (`_unicef_search_test`): a filter is *absent* when the caller passed NULL, a
#' zero-length vector, `""`, or a vector of nothing but empty strings - and
#' *supplied* the moment any character reaches it, whitespace included. A
#' supplied filter that then normalises to nothing matches ZERO rows.
#'
#' The whole vector is inspected. Reading only element 1 is what made
#' `unicefSearch(flags = c("", "sowc"))` drop its filter and return all 738
#' rows instead of 101.
#'
#' @param x The filter value as the user passed it
#' @return TRUE when the filter was supplied
#' @keywords internal
.card_filter_supplied <- function(x) {
  if (is.null(x) || length(x) == 0L) return(FALSE)
  raw <- as.character(unlist(x, use.names = FALSE))
  raw <- raw[!is.na(raw)]
  length(raw) > 0L && any(nzchar(raw))
}

#' Does an SDG target fall under a prefix, on a target boundary?
#'
#' `sdg = "3"` means all of Goal 3, so the character after the prefix must be a
#' "." or the end of the target: "1" matches 1.3.1 but never 16.2.1 (roadmap
#' pass 3b, finding 2; docs/RDM_API_REFERENCE.md 5.3). Same rule in Python and
#' Stata.
#'
#' A SUPPLIED prefix that normalises to nothing - `sdg = "."`, `"..."`, `"  "` -
#' matches NOTHING. It used to normalise to the empty needle and then match
#' everything, i.e. the filter silently dropped itself and `sdg = "."` returned
#' the whole store; the same class of bug as the `flags()` fix (roadmap pass 3b,
#' finding 1), and just as poisonous to AND-composition. Only a genuinely absent
#' prefix ("" / NULL) is "no filter at all".
#'
#' @keywords internal
.card_sdg_matches <- function(target, prefix) {
  raw <- as.character(prefix)[1]
  if (length(raw) == 0L || is.na(raw)) raw <- ""
  needle <- sub("\\.+$", "", tolower(trimws(raw)))
  if (!nzchar(needle)) return(!nzchar(raw))
  hay <- tolower(trimws(as.character(target)[1]))
  identical(hay, needle) || startsWith(hay, paste0(needle, "."))
}

#' Apply the card-store filters to one code
#'
#' Returns the row payload (code, name, sector, indicator_type, sdg_target,
#' match) when the code satisfies every supplied filter, else NULL. Filters
#' AND-compose, `flags` ORs internally (and a `flags` value naming no known
#' flag matches nothing), `sdg` prefix-matches on a target boundary (and, like
#' `flags`, matches nothing when a supplied value normalises away, e.g.
#' `sdg = "."`), and all matching is case-insensitive.
#'
#' @keywords internal
.card_match_row <- function(code, query = NULL, fields = NULL, indicator_type = NULL,
                            sdg = NULL, flags = NULL, sector = NULL,
                            custodian = NULL, tag = NULL, dataflow = NULL) {
  row <- .card_search_index()[[code]]

  card_filters <- list(indicator_type, sdg, sector, custodian, tag, flags, dataflow)
  if (is.null(row)) {
    if (any(vapply(card_filters, .card_filter_supplied, logical(1)))) {
      return(NULL)
    }
    row <- list(
      code = code, dataflows = character(0), name = "", sector = "",
      indicator_type = "", sdg_target = "",
      custodian = "", co_custodians = "", tags = character(0), flags = character(0),
      text = list(code = code, name = "")
    )
  }

  # WAS SOMETHING SUPPLIED, and what does it normalise to?  .card_filter_supplied
  # looks at the WHOLE vector: the old test read element 1 only, so
  # `flags = c("", "sowc")` dropped the filter and returned all 738 rows instead
  # of 101 - a silent no-op of exactly the class this branch removed elsewhere.
  # `needle()` then applies the second half of the locked rule: a SUPPLIED value
  # that normalises to nothing matches ZERO rows (`sector = "   "` returned the
  # whole store), so every filter behaves like sdg() and flags() already did,
  # and like Python's match_row() and Stata's _unicef_search_test().
  # Scalar filters read the FIRST element (a vector is not a valid value for
  # them); only `flags` is genuinely vector-valued and ORs over all of it.
  has <- function(x) .card_filter_supplied(x)
  needle <- function(x) tolower(trimws(as.character(x)[1]))

  if (has(indicator_type)) {
    want <- needle(indicator_type)
    if (!nzchar(want)) return(NULL)
    if (!identical(tolower(trimws(row$indicator_type)), want)) return(NULL)
  }
  if (has(sdg)) {
    if (!.card_sdg_matches(row$sdg_target, sdg)) return(NULL)
  }
  if (has(sector)) {
    want <- needle(sector)
    if (!nzchar(want)) return(NULL)
    if (!grepl(want, tolower(row$sector), fixed = TRUE)) return(NULL)
  }
  if (has(custodian)) {
    want <- needle(custodian)
    if (!nzchar(want)) return(NULL)
    haystack <- tolower(paste(row$custodian, row$co_custodians))
    if (!grepl(want, haystack, fixed = TRUE)) return(NULL)
  }
  if (has(tag)) {
    want <- needle(tag)
    if (!nzchar(want)) return(NULL)
    hits <- vapply(row$tags, function(t) grepl(want, tolower(t), fixed = TRUE),
                   logical(1), USE.NAMES = FALSE)
    if (!any(hits)) return(NULL)
  }
  if (has(flags)) {
    # unknown names never drop the filter: the query then matches nothing
    wanted <- .card_normalize_flags(flags)$known
    if (length(intersect(wanted, row$flags)) == 0L) return(NULL)
  }
  if (has(dataflow)) {
    want <- toupper(needle(dataflow))
    if (!nzchar(want)) return(NULL)
    if (!(want %in% (row$dataflows %||% character(0)))) return(NULL)
  }

  match <- ""
  if (has(query)) {
    needle <- tolower(trimws(as.character(query)[1]))
    search_fields <- if (!is.null(fields) && length(fields) > 0) {
      as.character(fields)
    } else {
      CARD_SEARCH_TEXT_FIELDS
    }
    hit <- FALSE
    for (field in search_fields) {
      key <- if (identical(field, "description")) "definition" else field
      value <- row$text[[key]]
      if (!is.null(value) && nzchar(value) &&
            grepl(needle, tolower(value), fixed = TRUE)) {
        match <- .card_snippet(key, value, needle)
        hit <- TRUE
        break
      }
    }
    if (!hit) return(NULL)
  }

  list(
    code = code,
    name = row$name,
    sector = row$sector,
    indicator_type = row$indicator_type,
    sdg_target = row$sdg_target,
    match = match
  )
}


#' @title Search UNICEF indicators over the card store (offline)
#' @description
#' Queries the indicator card store without touching the network. The searched
#' universe is the card store itself - the RDM-enriched registry that ships
#' byte-identically to Python and Stata - so every hit has a card that resolves
#' and the three languages return the same rows for the same query.
#'
#' Free text matches, case-insensitively, against the card's \code{code},
#' \code{name}, \code{definition}, \code{rationale}, \code{concepts},
#' \code{computation_method}, \code{limitations} and \code{tags}; restrict that
#' set with \code{fields}. The card facets add filters: \code{type},
#' \code{sdg} (prefix match on a target boundary, so \code{sdg = "3.2"} finds
#' 3.2.1 and 3.2.2, and \code{sdg = "1"} finds Goal 1 but never 16.2.1),
#' \code{flags} (OR within the vector), \code{sector}, \code{custodian},
#' \code{tag} and \code{dataflow}. Filters AND-compose.
#'
#' \code{sdg} works at all three digit levels: \code{sdg = "3"} is the whole of
#' Goal 3, \code{sdg = "3.2"} the target, \code{sdg = "3.2.1"} the single
#' indicator; lettered targets such as \code{"2.2.2a"} match at their own level.
#'
#' Same semantics as the Python \code{search_indicators()} card filters and the
#' Stata \code{search} subcommand (internal/RDM_INTEGRATION_ROADMAP.md, pass 3).
#'
#' @param text Character. Free-text search term (case-insensitive). NULL
#'   returns every row that satisfies the other filters.
#' @param type Character. Indicator type from the RBM results chain -
#'   "Impact", "Outcome", "Output", "Other" (case-insensitive, exact).
#' @param sdg Character. SDG target prefix, e.g. "3", "3.2", "3.2.1". The
#'   prefix must end on a target boundary (a "." or the end of the target).
#' @param flags Character vector of classification flags; a row matches if
#'   \emph{any} is true. Accepted with or without the \code{is_} prefix:
#'   sdg, sowc, covid, emergency, countdown2030, unicef_custodian. A
#'   \code{flags} value that names no known flag matches \strong{nothing} (the
#'   filter is never dropped); the unrecognised names are warned about and
#'   returned in \code{attr(x, "flags_unknown")}.
#' @param sector Character. Case-insensitive substring of the RDM sector name.
#' @param custodian Character. Case-insensitive substring of the custodian or
#'   co-custodians.
#' @param tag Character. Case-insensitive substring of any RDM tag.
#' @param dataflow Character. Dataflow \strong{membership}, e.g. "CME" or
#'   "GLOBAL_DATAFLOW" (case-insensitive, exact on the dataflow id). An
#'   indicator belongs to every dataflow its SDMX codelist entry lists, so this
#'   is a set membership test - unlike the one organisational category label.
#' @param fields Character vector restricting the free-text search to these
#'   card fields (e.g. \code{c("concepts")}).
#' @return A tibble with columns \code{code}, \code{name}, \code{sector},
#'   \code{indicator_type}, \code{sdg_target} and \code{match} (a snippet
#'   naming the field the free text hit; empty when no free text was given),
#'   sorted by code, carrying \code{attr(x, "flags_unknown")}.
#' @seealso \code{\link{unicefCard}}, \code{\link{unicefInfo}}
#' @examples
#' \dontrun{
#' unicefSearch("mortality")
#' unicefSearch(sdg = "3.2")
#' unicefSearch(type = "Impact", sector = "child mortality")
#' unicefSearch("life table", fields = "concepts")
#' unicefSearch(flags = c("sowc", "emergency"))
#' unicefSearch(dataflow = "CME")
#' unicefSearch(sdg = "3", dataflow = "CME")
#' }
#' @export
unicefSearch <- function(text = NULL, type = NULL, sdg = NULL, flags = NULL,
                         sector = NULL, custodian = NULL, tag = NULL,
                         dataflow = NULL, fields = NULL) {
  # The universe is the CARD STORE (pass-3 Search spec), never the wider SDMX
  # codelist: a code with no card could not be rendered by unicefInfo() and
  # would make R's result set diverge from Python's and Stata's. The codelist
  # only steps in when no card store ships at all.
  index <- .card_search_index()
  codes <- names(index)
  if (length(codes) == 0L) codes <- names(.card_codelist_metadata())
  codes <- sort(unique(codes))

  unknown_flags <- .card_normalize_flags(flags)$unknown
  if (length(unknown_flags) > 0L) {
    warning(
      "unicefSearch(): unknown flag(s) ", paste(unknown_flags, collapse = ", "),
      " match nothing (known: ",
      paste(sub("^is_", "", CARD_FLAG_FIELDS), collapse = ", "), ")",
      call. = FALSE
    )
  }

  rows <- lapply(codes, function(code) {
    .card_match_row(
      code, query = text, fields = fields, indicator_type = type, sdg = sdg,
      flags = flags, sector = sector, custodian = custodian, tag = tag,
      dataflow = dataflow
    )
  })
  rows <- rows[!vapply(rows, is.null, logical(1))]

  pull <- function(field) {
    if (length(rows) == 0L) character(0) else vapply(rows, function(r) r[[field]], character(1))
  }

  out <- tibble::tibble(
    code = pull("code"),
    name = pull("name"),
    sector = pull("sector"),
    indicator_type = pull("indicator_type"),
    sdg_target = pull("sdg_target"),
    match = pull("match")
  )
  attr(out, "flags_unknown") <- unknown_flags
  out
}
