# Test RDM metadata enrichment (add_metadata = "rdm" vocabulary + unicefDescribe)
#
# Fully offline: uses the stub YAML fixtures in tests/fixtures/rdm/ via the
# UNICEF_DATA_HOME environment override honored by the RDM loaders.
# Run with the development package loaded, e.g.:
#   Rscript -e "pkgload::load_all('.'); testthat::test_dir('tests/testthat')"

# --- helpers -----------------------------------------------------------------

# Resolve a function from the loaded unicefData namespace (works both for the
# installed package and pkgload::load_all); skip if this build predates the
# RDM enrichment feature.
rdm_ns <- function(name) {
  ns <- tryCatch(asNamespace("unicefData"), error = function(e) NULL)
  if (!is.null(ns) && exists(name, envir = ns, inherits = FALSE)) {
    return(get(name, envir = ns))
  }
  if (exists(name, inherits = TRUE)) {
    return(get(name))
  }
  testthat::skip(sprintf(
    "'%s' not available - load the development package (pkgload::load_all('.'))", name
  ))
}

# Evaluate `code` with UNICEF_DATA_HOME pointing at the stub RDM fixture
# metadata, clearing the in-memory RDM cache on entry and exit.
with_rdm_fixture_home <- function(code) {
  fixture_home <- testthat::test_path("..", "fixtures", "rdm")
  if (!dir.exists(fixture_home)) {
    testthat::skip(paste("RDM fixture directory not found:", fixture_home))
  }
  fixture_home <- normalizePath(fixture_home)

  old_home <- Sys.getenv("UNICEF_DATA_HOME", unset = NA)
  old_home_r <- Sys.getenv("UNICEF_DATA_HOME_R", unset = NA)
  clear_cache <- rdm_ns(".rdm_clear_cache")

  Sys.setenv(UNICEF_DATA_HOME = fixture_home)
  Sys.unsetenv("UNICEF_DATA_HOME_R")
  clear_cache()
  on.exit({
    if (is.na(old_home)) Sys.unsetenv("UNICEF_DATA_HOME") else Sys.setenv(UNICEF_DATA_HOME = old_home)
    if (is.na(old_home_r)) Sys.unsetenv("UNICEF_DATA_HOME_R") else Sys.setenv(UNICEF_DATA_HOME_R = old_home_r)
    clear_cache()
  }, add = TRUE)

  force(code)
}

# A minimal query-result data frame covering matched and unmatched indicators
stub_result_df <- function(codes = c("STUB_RDM_FULL", "STUB_RDM_MIN", "STUB_NO_RDM")) {
  data.frame(
    iso3 = rep("BRA", length(codes)),
    indicator = codes,
    period = rep(2020, length(codes)),
    value = seq_along(codes),
    stringsAsFactors = FALSE
  )
}

# --- keyword expansion -------------------------------------------------------

test_that("'rdm' expands to the standard enrichment group (minus sdg)", {
  expand <- rdm_ns(".expand_rdm_metadata")

  expect_setequal(
    expand("rdm"),
    c("definition", "sector", "domain", "custodian", "data_sources")
  )
  # the group deliberately excludes the sdg flag and the unit registry field
  expect_false(any(c("sdg", "unit") %in% expand("rdm")))
  # other keywords pass through, no duplicates
  expect_setequal(
    expand(c("region", "rdm", "definition")),
    c("region", "definition", "sector", "domain", "custodian", "data_sources")
  )
  # untouched when 'rdm' absent
  expect_identical(expand(c("region", "income_group")), c("region", "income_group"))
  expect_null(expand(NULL))
})

# --- enrichment columns ------------------------------------------------------

test_that("add_rdm_metadata joins enrichment columns by indicator code", {
  add_rdm <- rdm_ns("add_rdm_metadata")

  with_rdm_fixture_home({
    df <- add_rdm(
      stub_result_df(),
      c("definition", "sector", "domain", "custodian", "data_sources")
    )

    expect_true(all(
      c("definition", "sector", "domain", "custodian", "data_sources") %in% names(df)
    ))

    full <- df[df$indicator == "STUB_RDM_FULL", ]
    expect_identical(full$definition, "Short stub definition (truncated for the registry file)...")
    expect_identical(full$sector, "Stub Sector")
    expect_identical(full$domain, "Stub Domain")
    expect_identical(full$custodian, "Stub Custodian Agency")
    expect_identical(full$data_sources, "Stub Source A; Stub Source B")

    # minimal record: only sector is present, everything else NA
    minimal <- df[df$indicator == "STUB_RDM_MIN", ]
    expect_identical(minimal$sector, "Stub Sector")
    expect_true(is.na(minimal$definition))
    expect_true(is.na(minimal$custodian))

    # no RDM record: all enrichment columns NA
    unmatched <- df[df$indicator == "STUB_NO_RDM", ]
    expect_true(is.na(unmatched$definition))
    expect_true(is.na(unmatched$sector))
    expect_true(is.na(unmatched$data_sources))
  })
})

test_that("'sdg' keyword adds the logical is_sdg flag column", {
  add_rdm <- rdm_ns("add_rdm_metadata")

  with_rdm_fixture_home({
    df <- add_rdm(stub_result_df(), "sdg")

    # only is_sdg is added (parity with the Python package)
    expect_true("is_sdg" %in% names(df))
    expect_false(any(c("is_sowc", "is_covid", "is_emergency") %in% names(df)))
    expect_type(df$is_sdg, "logical")

    expect_true(df[df$indicator == "STUB_RDM_FULL", ]$is_sdg)

    # record without RDM classifications -> NA flag
    expect_true(is.na(df[df$indicator == "STUB_NO_RDM", ]$is_sdg))
    expect_true(is.na(df[df$indicator == "STUB_RDM_MIN", ]$is_sdg))
  })
})

test_that("'unit' keyword adds the registry unit-of-measure column", {
  add_rdm <- rdm_ns("add_rdm_metadata")

  with_rdm_fixture_home({
    df <- add_rdm(stub_result_df(), "unit")

    expect_true("unit" %in% names(df))
    expect_type(df$unit, "character")
    expect_identical(
      df[df$indicator == "STUB_RDM_FULL", ]$unit,
      "Deaths per 1,000 live births"
    )

    # registry records without a unit -> NA, never an error
    expect_true(is.na(df[df$indicator == "STUB_RDM_MIN", ]$unit))
    expect_true(is.na(df[df$indicator == "STUB_NO_RDM", ]$unit))
  })
})

test_that("missing enrichment yields NA columns, never an error", {
  add_rdm <- rdm_ns("add_rdm_metadata")

  with_rdm_fixture_home({
    # indicator codes absent from the registry entirely
    df <- stub_result_df(codes = c("TOTALLY_UNKNOWN_A", "TOTALLY_UNKNOWN_B"))
    expect_no_error(df <- add_rdm(df, c("definition", "sector", "sdg")))
    expect_true(all(is.na(df$definition)))
    expect_true(all(is.na(df$sector)))
    expect_true(all(is.na(df$is_sdg)))
  })
})

test_that("add_rdm_metadata is a no-op without RDM keywords or indicator column", {
  add_rdm <- rdm_ns("add_rdm_metadata")

  with_rdm_fixture_home({
    df <- stub_result_df()
    expect_identical(add_rdm(df, c("region", "income_group")), df)

    no_ind <- df[, setdiff(names(df), "indicator")]
    expect_identical(add_rdm(no_ind, "definition"), no_ind)
  })
})

# --- RDM attributes (on by default) ------------------------------------------

test_that("rdm_metadata attrs attach by default with the contract fields", {
  attach_attrs <- rdm_ns(".attach_rdm_attrs")

  with_rdm_fixture_home({
    out <- attach_attrs(
      stub_result_df(),
      c("STUB_RDM_FULL", "STUB_RDM_MIN", "STUB_NO_RDM")
    )

    meta <- attr(out, "rdm_metadata")
    expect_type(meta, "list")
    # enriched codes only: the code without an RDM record is omitted
    expect_setequal(names(meta), c("STUB_RDM_FULL", "STUB_RDM_MIN"))

    full <- meta$STUB_RDM_FULL
    expect_identical(
      full$definition,
      "Short stub definition (truncated for the registry file)..."
    )
    expect_identical(full$sector, "Stub Sector")
    expect_identical(full$domain, "Stub Domain")
    expect_identical(full$custodian, "Stub Custodian Agency")
    expect_identical(full$data_sources, "Stub Source A; Stub Source B")
    expect_identical(full$sdg_target, "3.2.1")
    expect_true(full$is_sdg)
    # new classification fields (roadmap pass 2)
    expect_identical(full$sp_indicator, "3.2")
    expect_true(full$is_countdown2030)
    expect_true(full$is_unicef_custodian)
    # long-form fields sourced lazily from the details sibling file
    expect_identical(
      full$rationale,
      "Stub rationale explaining why the indicator matters."
    )
    expect_identical(full$concepts, "Stub concepts.")
    expect_identical(full$limitations, "Stub limitations.")
    # paragraphs arrive as REAL blank-line separators: yaml parses the
    # double-quoted "\n\n" escapes in the details file - no processing needed
    expect_identical(
      full$computation_method,
      "Stub computation method paragraph one.\n\nStub computation method paragraph two."
    )
    expect_true(grepl("\n\n", full$computation_method, fixed = TRUE))
    expect_false(grepl("\\n", full$computation_method, fixed = TRUE))
    # only the contract fields appear
    expect_true(all(names(full) %in% c(
      "definition", "sector", "domain", "custodian", "data_sources",
      "sdg_target", "is_sdg",
      "sp_indicator", "is_countdown2030", "is_unicef_custodian",
      "rationale", "concepts", "computation_method", "limitations"
    )))

    # minimal record: absent fields are omitted per code, not NA-filled
    # (STUB_RDM_MIN has no details entry, so no long-form fields either)
    expect_identical(meta$STUB_RDM_MIN, list(sector = "Stub Sector"))
  })
})

test_that("rdm_metadata = FALSE disables all RDM attributes", {
  attach_attrs <- rdm_ns(".attach_rdm_attrs")

  with_rdm_fixture_home({
    out <- attach_attrs(
      stub_result_df(codes = "STUB_RDM_FULL"), "STUB_RDM_FULL",
      rdm_metadata = FALSE
    )
    expect_null(attr(out, "rdm_metadata"))
    expect_null(attr(out, "indicator_definition"))
    expect_null(attr(out, "indicator_custodian"))
  })
})

test_that("unmatched codes are omitted from rdm_metadata, never an error", {
  attach_attrs <- rdm_ns(".attach_rdm_attrs")

  with_rdm_fixture_home({
    # no queried code has RDM enrichment -> no rdm_metadata attr at all
    codes <- c("STUB_NO_RDM", "TOTALLY_UNKNOWN_XYZ")
    expect_no_error(
      out <- attach_attrs(stub_result_df(codes = codes), codes)
    )
    expect_null(attr(out, "rdm_metadata"))

    # bulk fetches (indicator = NULL) key the attr off the data frame codes
    out_bulk <- attach_attrs(stub_result_df(), NULL)
    expect_setequal(
      names(attr(out_bulk, "rdm_metadata")),
      c("STUB_RDM_FULL", "STUB_RDM_MIN")
    )
    expect_null(attr(out_bulk, "indicator_definition"))

    # no codes anywhere -> untouched, never an error
    no_ind <- stub_result_df()[, c("iso3", "period", "value")]
    expect_identical(attach_attrs(no_ind, NULL), no_ind)
  })
})

# --- compact attributes ------------------------------------------------------

test_that("compact attrs are attached for single-indicator queries by default", {
  attach_attrs <- rdm_ns(".attach_rdm_attrs")

  with_rdm_fixture_home({
    df <- stub_result_df(codes = "STUB_RDM_FULL")

    out <- attach_attrs(df, "STUB_RDM_FULL")
    expect_identical(
      attr(out, "indicator_definition"),
      "Short stub definition (truncated for the registry file)..."
    )
    expect_identical(attr(out, "indicator_custodian"), "Stub Custodian Agency")

    # no RDM record -> NA compact attrs (still attached, never an error)
    out2 <- attach_attrs(stub_result_df(codes = "STUB_NO_RDM"), "STUB_NO_RDM")
    expect_true(is.na(attr(out2, "indicator_definition")))
    expect_true(is.na(attr(out2, "indicator_custodian")))

    # multiple indicators -> no compact attrs, but rdm_metadata still keyed
    out3 <- attach_attrs(stub_result_df(), c("STUB_RDM_FULL", "STUB_NO_RDM"))
    expect_null(attr(out3, "indicator_definition"))
    expect_identical(names(attr(out3, "rdm_metadata")), "STUB_RDM_FULL")
  })
})

# --- unicefData wiring -------------------------------------------------------

test_that("unicefData attaches rdm_metadata by default and FALSE opts out", {
  fn <- rdm_ns("unicefData")

  # the new parameter exists and defaults to TRUE
  expect_true("rdm_metadata" %in% names(formals(fn)))
  expect_true(isTRUE(formals(fn)$rdm_metadata))

  with_rdm_fixture_home({
    # mock the raw fetch so the full pipeline runs offline
    stub_raw <- dplyr::tibble(
      REF_AREA = c("BRA", "BRA"),
      INDICATOR = c("STUB_RDM_FULL", "STUB_RDM_FULL"),
      TIME_PERIOD = c("2019", "2020"),
      OBS_VALUE = c("13.1", "12.5")
    )
    testthat::local_mocked_bindings(
      unicefData_raw = function(...) stub_raw,
      .package = "unicefData"
    )

    df <- suppressMessages(fn(indicator = "STUB_RDM_FULL", raw = TRUE))
    meta <- attr(df, "rdm_metadata")
    expect_type(meta, "list")
    expect_identical(names(meta), "STUB_RDM_FULL")
    expect_identical(meta$STUB_RDM_FULL$custodian, "Stub Custodian Agency")
    expect_true(meta$STUB_RDM_FULL$is_sdg)
    expect_identical(
      attr(df, "indicator_definition"),
      "Short stub definition (truncated for the registry file)..."
    )

    # opt-out disables every RDM attribute
    df_off <- suppressMessages(
      fn(indicator = "STUB_RDM_FULL", raw = TRUE, rdm_metadata = FALSE)
    )
    expect_null(attr(df_off, "rdm_metadata"))
    expect_null(attr(df_off, "indicator_definition"))
    expect_null(attr(df_off, "indicator_custodian"))
  })
})

# --- unicefDescribe ----------------------------------------------------------

test_that("unicefDescribe returns the merged short + long-form record", {
  describe <- rdm_ns("unicefDescribe")

  with_rdm_fixture_home({
    info <- describe("STUB_RDM_FULL", verbose = FALSE)

    expect_type(info, "list")
    expect_identical(info$name, "Stub indicator with full RDM enrichment")
    expect_identical(info$rdm_id, 9001L)
    # long-form definition from the details file overrides the truncated one
    expect_identical(
      info$definition,
      "Full stub definition without truncation, carrying the complete long-form text."
    )
    expect_identical(info$rationale, "Stub rationale explaining why the indicator matters.")
    # paragraph-bearing long-form value arrives with real "\n\n" separators
    expect_identical(
      info$computation_method,
      "Stub computation method paragraph one.\n\nStub computation method paragraph two."
    )
    # short-file fields survive the merge
    expect_identical(info$custodian, "Stub Custodian Agency")
    expect_true(info$is_sdg)
  })
})

test_that("unicefDescribe handles missing RDM records and unknown codes gracefully", {
  describe <- rdm_ns("unicefDescribe")

  with_rdm_fixture_home({
    # indicator exists but has no RDM record -> message + registry fields only
    expect_message(
      info <- describe("STUB_NO_RDM", verbose = FALSE),
      "No RDM"
    )
    expect_identical(info$name, "Stub indicator without RDM record")
    expect_null(info$rdm_id)
    expect_null(info$definition)

    # unknown code -> message + NULL (no error)
    expect_message(
      missing_info <- describe("TOTALLY_UNKNOWN_XYZ", verbose = FALSE),
      "not found"
    )
    expect_null(missing_info)

    # invalid input -> informative error
    expect_error(describe(c("A", "B")), "single indicator code")
  })
})

# --- shipped long-form details file ------------------------------------------

test_that("the long-form details file ships with the package and loads offline", {
  load_details <- rdm_ns(".load_rdm_details")
  clear_cache <- rdm_ns(".rdm_clear_cache")

  # the details file must be bundled (offline-first design decision)
  shipped <- system.file(
    "metadata", "current", "_unicefdata_indicator_details.yaml",
    package = "unicefData"
  )
  expect_true(nzchar(shipped) && file.exists(shipped))

  # with no environment override the loader must resolve the shipped copy
  # through the candidate chain (no network, no user-cache dependency)
  old_home <- Sys.getenv("UNICEF_DATA_HOME", unset = NA)
  old_home_r <- Sys.getenv("UNICEF_DATA_HOME_R", unset = NA)
  Sys.unsetenv("UNICEF_DATA_HOME")
  Sys.unsetenv("UNICEF_DATA_HOME_R")
  clear_cache()
  on.exit({
    if (!is.na(old_home)) Sys.setenv(UNICEF_DATA_HOME = old_home)
    if (!is.na(old_home_r)) Sys.setenv(UNICEF_DATA_HOME_R = old_home_r)
    clear_cache()
  }, add = TRUE)

  details <- load_details(verbose = FALSE)
  expect_type(details, "list")
  expect_gt(length(details), 400)
  expect_true("CME_MRY0T4" %in% names(details))
  expect_match(details$CME_MRY0T4$definition, "Probability of dying")
})

# --- loader hardening: stale copies must not shadow the shipped files --------

# Evaluate `code` with the working directory moved to `dir`, no environment
# override, and the in-memory RDM cache cleared on entry and exit. Exercises
# the cwd-relative candidates of .rdm_metadata_candidates().
with_temp_cwd <- function(dir, code) {
  clear_cache <- rdm_ns(".rdm_clear_cache")
  old_wd <- getwd()
  old_home <- Sys.getenv("UNICEF_DATA_HOME", unset = NA)
  old_home_r <- Sys.getenv("UNICEF_DATA_HOME_R", unset = NA)
  Sys.unsetenv("UNICEF_DATA_HOME")
  Sys.unsetenv("UNICEF_DATA_HOME_R")
  setwd(dir)
  clear_cache()
  on.exit({
    setwd(old_wd)
    if (!is.na(old_home)) Sys.setenv(UNICEF_DATA_HOME = old_home)
    if (!is.na(old_home_r)) Sys.setenv(UNICEF_DATA_HOME_R = old_home_r)
    clear_cache()
  }, add = TRUE)
  force(code)
}

# Create <root>/metadata/current/<filename> carrying `text`; returns root
write_metadata_tree <- function(filename, text) {
  root <- tempfile("rdm-loader-")
  dir.create(file.path(root, "metadata", "current"), recursive = TRUE)
  writeLines(text, file.path(root, "metadata", "current", filename))
  root
}

test_that("a stale non-enriched cwd indicators file falls through to the shipped copy", {
  load_indicators <- rdm_ns(".load_rdm_indicators")

  # old-schema registry: has an indicators block but NO rdm enrichment
  # (no 'rdm_id:' anywhere) - exactly what the pre-RDM metadata auto-sync
  # writes; it must NOT shadow the shipped enriched copy
  stale_root <- write_metadata_tree(
    "_unicefdata_indicators.yaml",
    c(
      "_metadata:",
      "  content_type: indicators",
      "indicators:",
      "  STALE_ONLY_CODE:",
      "    code: STALE_ONLY_CODE",
      "    name: Stale non-enriched indicator"
    )
  )
  on.exit(unlink(stale_root, recursive = TRUE), add = TRUE)

  with_temp_cwd(stale_root, {
    indicators <- load_indicators()
    expect_type(indicators, "list")
    # the stale copy was rejected...
    expect_false("STALE_ONLY_CODE" %in% names(indicators))
    # ...and the shipped RDM-enriched registry was loaded instead
    expect_true("CME_MRY0T4" %in% names(indicators))
    expect_false(is.null(indicators$CME_MRY0T4$rdm_id))
  })
})

test_that("an RDM-enriched cwd indicators file still wins over the shipped copy", {
  load_indicators <- rdm_ns(".load_rdm_indicators")

  enriched_root <- write_metadata_tree(
    "_unicefdata_indicators.yaml",
    c(
      "indicators:",
      "  CWD_ENRICHED_STUB:",
      "    code: CWD_ENRICHED_STUB",
      "    rdm_id: 4242",
      "    definition: Enriched development-tree copy"
    )
  )
  on.exit(unlink(enriched_root, recursive = TRUE), add = TRUE)

  with_temp_cwd(enriched_root, {
    indicators <- load_indicators()
    expect_identical(names(indicators), "CWD_ENRICHED_STUB")
    expect_identical(indicators$CWD_ENRICHED_STUB$rdm_id, 4242L)
  })
})

test_that("a schema-alien cwd details file falls through to the shipped copy", {
  load_details <- rdm_ns(".load_rdm_details")

  # parses fine and has an indicators block, but does not self-identify as
  # the RDM details file (no 'content_type: indicator_details' header)
  stale_root <- write_metadata_tree(
    "_unicefdata_indicator_details.yaml",
    c(
      "indicators:",
      "  STALE_DETAIL_CODE:",
      "    definition: stale shadow copy"
    )
  )
  on.exit(unlink(stale_root, recursive = TRUE), add = TRUE)

  with_temp_cwd(stale_root, {
    details <- load_details(verbose = FALSE)
    expect_type(details, "list")
    expect_false("STALE_DETAIL_CODE" %in% names(details))
    expect_true("CME_MRY0T4" %in% names(details))
  })
})

test_that("a marked cwd details file still wins over the shipped copy", {
  load_details <- rdm_ns(".load_rdm_details")

  marked_root <- write_metadata_tree(
    "_unicefdata_indicator_details.yaml",
    c(
      "_metadata:",
      "  content_type: indicator_details",
      "indicators:",
      "  CWD_DETAIL_STUB:",
      "    definition: development-tree details copy"
    )
  )
  on.exit(unlink(marked_root, recursive = TRUE), add = TRUE)

  with_temp_cwd(marked_root, {
    details <- load_details(verbose = FALSE)
    expect_identical(names(details), "CWD_DETAIL_STUB")
  })
})

test_that("the UNICEF_DATA_HOME override wins unconditionally (no marker check)", {
  load_indicators <- rdm_ns(".load_rdm_indicators")
  clear_cache <- rdm_ns(".rdm_clear_cache")

  # a deliberately NON-enriched override copy: the env override is an
  # explicit opt-in (fixtures, unified cross-language cache) and is exempt
  # from the enrichment-marker acceptance check
  override_root <- write_metadata_tree(
    "_unicefdata_indicators.yaml",
    c(
      "indicators:",
      "  ENV_OVERRIDE_STUB:",
      "    code: ENV_OVERRIDE_STUB",
      "    name: Non-enriched override copy"
    )
  )
  old_home <- Sys.getenv("UNICEF_DATA_HOME", unset = NA)
  old_home_r <- Sys.getenv("UNICEF_DATA_HOME_R", unset = NA)
  Sys.setenv(UNICEF_DATA_HOME = override_root)
  Sys.unsetenv("UNICEF_DATA_HOME_R")
  clear_cache()
  on.exit({
    if (is.na(old_home)) Sys.unsetenv("UNICEF_DATA_HOME") else Sys.setenv(UNICEF_DATA_HOME = old_home)
    if (is.na(old_home_r)) Sys.unsetenv("UNICEF_DATA_HOME_R") else Sys.setenv(UNICEF_DATA_HOME_R = old_home_r)
    clear_cache()
    unlink(override_root, recursive = TRUE)
  }, add = TRUE)

  indicators <- load_indicators()
  expect_identical(names(indicators), "ENV_OVERRIDE_STUB")
})
