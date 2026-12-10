# =============================================================================
# test-pass3d.R - resolvability, dataflow() search, SDG digit levels, rdmrecord
#
# Mirrors python/tests/test_pass3d.py and stata/qa/test_pass3d.do
# (internal/RDM_INTEGRATION_ROADMAP.md, "Pass 3d"):
#
#   1. unicefInfo() must NEVER dead-end - the locked three-way contract. The
#      shipped bug: describe rendered SP_QLTY_MNHC / SP_POLIO_TRANS as
#      clickable related indicators and clicking one raised r(111), because
#      those codes are UNPUBLISHED in RDM and so reach neither the SDMX
#      codelist nor the sync's fetched set.
#   2. the reference-only store - every code named by any related_indicators
#      list now resolves offline.
#   3. the dataflow() search filter, AND-composing with the rest.
#   4. sdg() at 1, 2 and 3 digits, plus a lettered target.
#   5. unicefRdmRecord() (export path A) - the JSON -> YAML converter, offline.
#
# The counts asserted here are asserted with the SAME numbers in the Python and
# Stata suites; that agreement is the cross-language claim.
# =============================================================================

CODE_FULL <- "CME_MRY0T4"
CODE_NO_RDM <- "COD_DENGUE"
CODE_REFERENCE_ONLY <- "SP_QLTY_MNHC"
CODE_REFERENCE_ONLY_2 <- "SP_POLIO_TRANS"

skip_without_store <- function() {
  card <- tryCatch(unicefCard(CODE_FULL), error = function(e) NULL)
  if (is.null(card) || !isTRUE(card$found)) {
    skip("indicator card store not available in this working directory")
  }
}


# =============================================================================
# 1. The three-way resolvability contract
# =============================================================================

test_that("a registry code with no RDM record renders and says so", {
  skip_without_store()
  card <- unicefCard(CODE_NO_RDM)

  expect_true(isTRUE(card$found))
  expect_true(isTRUE(card$identity$has_sdmx))
  expect_false(isTRUE(card$identity$has_rdm))
  expect_match(card$message, "No RDM reference metadata")

  text <- .card_format(card, width = 100)
  expect_match(text, "No RDM reference metadata", fixed = TRUE)
  # It still offers the fetch: this indicator HAS data.
  expect_match(text, "Fetch: unicefData", fixed = TRUE)
})

test_that("a reference-only code renders what RDM knows instead of erroring", {
  skip_without_store()
  for (code in c(CODE_REFERENCE_ONLY, CODE_REFERENCE_ONLY_2)) {
    card <- unicefCard(code)

    expect_true(isTRUE(card$found), info = paste(code, "must resolve"))
    expect_false(isTRUE(card$identity$has_sdmx))
    expect_true(isTRUE(card$identity$has_rdm))
    expect_true(nzchar(card$identity$name %||% ""))
    expect_match(card$message, "No SDMX data available")

    # RDM knows things about it, and the card shows them ...
    expect_true(nzchar(card$taxonomy$sector %||% ""))
    expect_true(nzchar(card$links$rdm_record %||% ""))
    # ... but there is no dataflow to query, so no api_query is offered
    expect_null(card$links$api_query)
  }
})

test_that("a reference-only card offers no fetch hint", {
  skip_without_store()
  text <- .card_format(unicefCard(CODE_REFERENCE_ONLY), width = 100)
  expect_false(grepl("Fetch:", text, fixed = TRUE))
  expect_match(text, "Reference only:", fixed = TRUE)
  expect_match(text, "No SDMX data available", fixed = TRUE)
})

test_that("an unknown code still reports not found", {
  skip_without_store()
  card <- unicefCard("NO_SUCH_INDICATOR_XYZ")
  expect_false(isTRUE(card$found))
  expect_match(card$message, "not found")
  expect_match(card$message, "unicefSearch")
})

test_that("unicefDescribe no longer dead-ends on a reference-only code", {
  skip_without_store()
  record <- suppressMessages(
    unicefDescribe(CODE_REFERENCE_ONLY, verbose = FALSE)
  )
  expect_false(is.null(record))
  expect_identical(record$code, CODE_REFERENCE_ONLY)
})


# =============================================================================
# 2. Every related code resolves (the root fix)
# =============================================================================

test_that("every related code the registry names resolves offline", {
  skip_without_store()
  registry <- .card_registry()
  codes <- unique(unlist(lapply(registry, function(entry) {
    raw <- entry$related_indicators
    if (is.null(raw) || length(raw) == 0) return(character(0))
    trimws(strsplit(as.character(raw)[1], ";")[[1]])
  }), use.names = FALSE))
  codes <- codes[nzchar(codes)]

  expect_gt(length(codes), 100)
  unresolved <- codes[!vapply(
    codes, function(x) isTRUE(unicefCard(x)$found), logical(1)
  )]
  expect_identical(unname(unresolved), character(0))
})

test_that("reference-only codes are excluded from search by default", {
  skip_without_store()
  index <- .card_search_index()
  expect_false(CODE_REFERENCE_ONLY %in% names(index))
  expect_true(CODE_FULL %in% names(index))
  expect_false(CODE_REFERENCE_ONLY %in% unicefSearch(text = CODE_REFERENCE_ONLY)$code)
})


# =============================================================================
# 3. dataflow() search filter
# =============================================================================

test_that("dataflow() matches dataflow membership, case-insensitively", {
  skip_without_store()
  hits <- unicefSearch(dataflow = "CME")
  expect_equal(nrow(hits), 34)
  expect_true(CODE_FULL %in% hits$code)
  expect_equal(nrow(unicefSearch(dataflow = "cme")), 34)
})

test_that("dataflow() AND-composes with the other filters", {
  skip_without_store()
  both <- unicefSearch(dataflow = "CME", sdg = "3")
  expect_equal(nrow(both), 2)
  expect_true(all(both$code %in% unicefSearch(dataflow = "CME")$code))
  expect_true(all(both$code %in% unicefSearch(sdg = "3")$code))
})

test_that("dataflow() matches whole ids only and nothing when unknown", {
  skip_without_store()
  expect_equal(nrow(unicefSearch(dataflow = "NO_SUCH_DATAFLOW")), 0)
  # CME is a prefix of CME_DF_2021_WQ - a prefix must not match
  expect_equal(nrow(unicefSearch(dataflow = "CME_DF")), 0)
})

test_that("membership is a set: CME indicators are in GLOBAL_DATAFLOW too", {
  # Not every one: since the 2026-12-04 vintage UNICEF serves the three
  # CME_ARR_* (annual rate of reduction) indicators only from CME.
  skip_without_store()
  glob <- unicefSearch(dataflow = "GLOBAL_DATAFLOW")
  cme <- unicefSearch(dataflow = "CME")
  expect_gt(nrow(glob), nrow(cme))
  cme_only <- setdiff(cme$code, glob$code)
  expect_true("CME_MRY0T4" %in% glob$code)
  expect_true(all(cme_only %in% c("CME_ARR_10T19", "CME_ARR_SBR", "CME_ARR_U5MR")))
})


# =============================================================================
# 4. SDG digit levels
# =============================================================================

test_that("sdg() works at goal, target and indicator level, and they nest", {
  skip_without_store()
  goal <- unicefSearch(sdg = "3")
  target <- unicefSearch(sdg = "3.2")
  indicator <- unicefSearch(sdg = "3.2.1")

  expect_equal(nrow(goal), 9)
  expect_equal(nrow(target), 2)
  expect_equal(nrow(indicator), 1)

  expect_true(all(indicator$code %in% target$code))
  expect_true(all(target$code %in% goal$code))
  expect_true(CODE_FULL %in% indicator$code)
})

test_that("a lettered target matches at its own level only", {
  skip_without_store()
  expect_equal(nrow(unicefSearch(sdg = "2.2.2a")), 1)
  # its numeric sibling is a DIFFERENT target, not a prefix of it
  expect_equal(nrow(unicefSearch(sdg = "2.2.2")), 0)
})

test_that("a goal prefix never crosses a digit boundary", {
  skip_without_store()
  goal1 <- unicefSearch(sdg = "1")
  expect_true(all(goal1$sdg_target == "1" | startsWith(goal1$sdg_target, "1.")))
})


# =============================================================================
# 5. rdmrecord - export path A ("what RDM says")
# =============================================================================

pass3d_payload <- list(
  indicatorId = 584L,
  code = "SP_QLTY_MNHC",
  isPublished = FALSE,
  ratio = 1.5,
  empty_object = structure(list(), names = character(0)),
  empty_list = list(),
  text = "para one\n\npara two",
  quoted = 'he said "hi" \\ then left',
  attributes = list(
    list(attributeCode = "NAME", weight = 1L),
    list(attributeCode = "DEFINITION", weight = 2L)
  ),
  nested = list(a = list(b = list(1L, 2L, 3L)))
)

test_that("the JSON -> YAML converter emits single-line scalars only", {
  text <- .rdm_json_to_yaml(pass3d_payload)

  # No block scalars, no backslash-EOL folding: the Mata reader is line-oriented
  expect_false(grepl(": |", text, fixed = TRUE))
  expect_false(grepl(": >", text, fixed = TRUE))
  expect_false(any(endsWith(strsplit(text, "\n", fixed = TRUE)[[1]], "\\")))

  # the multi-paragraph text survives as an escape on ONE physical line
  lines <- strsplit(text, "\n", fixed = TRUE)[[1]]
  text_lines <- lines[startsWith(lines, "text:")]
  expect_length(text_lines, 1L)
  expect_match(text_lines[1], "\\\\n\\\\n")
})

test_that("the converted YAML round-trips to the same values", {
  loaded <- yaml::yaml.load(.rdm_json_to_yaml(pass3d_payload))

  expect_equal(loaded$indicatorId, 584L)
  expect_identical(loaded$code, "SP_QLTY_MNHC")
  expect_false(loaded$isPublished)
  expect_equal(loaded$ratio, 1.5)
  expect_identical(loaded$text, "para one\n\npara two")
  expect_identical(loaded$quoted, 'he said "hi" \\ then left')
  expect_length(loaded$attributes, 2L)
  expect_identical(loaded$attributes[[2]]$attributeCode, "DEFINITION")
  # yaml.load() simplifies a homogeneous sequence to an atomic vector, so the
  # assertion is on the VALUES, not on the container type it chose
  expect_equal(as.integer(unlist(loaded$nested$a$b)), c(1L, 2L, 3L))
})

test_that("empty containers render inline and numeric-looking strings stay strings", {
  text <- .rdm_json_to_yaml(pass3d_payload)
  expect_match(text, "empty_object: {}", fixed = TRUE)
  expect_match(text, "empty_list: []", fixed = TRUE)

  loaded <- yaml::yaml.load(
    .rdm_json_to_yaml(list(sector = "19", flag = "true", nothing = "null"))
  )
  expect_identical(loaded$sector, "19")
  expect_identical(loaded$flag, "true")
  expect_identical(loaded$nothing, "null")
})

test_that("the export format follows the extension and format= overrides it", {
  expect_identical(.rdm_record_format("x.json"), "json")
  expect_identical(.rdm_record_format("x.yaml"), "yaml")
  expect_identical(.rdm_record_format("x.yml"), "yaml")
  expect_identical(.rdm_record_format("x"), "json")
  expect_identical(.rdm_record_format("x.json", format = "yaml"), "yaml")
  expect_error(.rdm_record_format("x.json", format = "toml"), "unknown format")
})
