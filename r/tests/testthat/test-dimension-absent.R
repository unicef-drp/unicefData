# =============================================================================
# A selection on a dimension the data does not have (#463)
# =============================================================================
# Ignored, said with warning() ("<indicator> has no <dim> dimension; the
# selection <codes> is ignored", the same words as Python and Stata), and
# returned as the dimension_absent warning in attr(x, "warnings"): a data
# frame code, message, hint. ALL and _T are not selections that can be
# absent. The spec's selection_syntax.dimension_absent; conformance GET-X01.
# Python twin: python/tests/test_dimension_absent.py; Stata: QA DET-42.
# No network.
# =============================================================================

fu <- function(...) unicefData:::filter_unicef_data(..., verbose = FALSE)
fn <- getFromNamespace("unicefData", "unicefData")

# CME_MRY0T4 BGD 2020: CME serves SEX and WEALTH_QUINTILE, no RESIDENCE
cme <- dplyr::tibble(
  REF_AREA = "BGD", INDICATOR = "CME_MRY0T4",
  SEX = c("_T", "F"), WEALTH_QUINTILE = "_T",
  TIME_PERIOD = "2020", OBS_VALUE = c("29.1", "26.9")
)
TEXT <- "CME_MRY0T4 has no residence dimension; the selection U is ignored"

said <- function(expr) {
  w <- character(0)
  out <- withCallingHandlers(expr, warning = function(c) {
    w <<- c(w, conditionMessage(c)); invokeRestart("muffleWarning")
  })
  list(out = out, said = grep("dimension", w, value = TRUE))
}

test_that("DIMABS-01: an absent dimension is said and returned, the selection ignored", {
  r <- said(fu(cme, residence = "U", indicator_code = "CME_MRY0T4", dataflow = "CME"))
  expect_equal(r$said, TEXT)
  expect_equal(attr(r$out, "warnings"),
               data.frame(code = "dimension_absent", message = TEXT,
                          hint = "CME serves sex, wealth_quintile", stringsAsFactors = FALSE))
  expect_equal(nrow(r$out), 2L)  # residence ignored: no row dropped for it
})

test_that("DIMABS-02: words are said as codes", {
  r <- said(fu(cme, residence = "urban", indicator_code = "CME_MRY0T4", dataflow = "CME"))
  expect_equal(r$said, TEXT)
})

test_that("DIMABS-03: ALL and _T are not absent selections", {
  for (v in list("ALL", "_T", "_t", "total", NULL)) {
    r <- said(fu(cme, residence = v, indicator_code = "CME_MRY0T4", dataflow = "CME"))
    expect_length(r$said, 0L)
    expect_null(attr(r$out, "warnings"))
  }
})

test_that("DIMABS-04: the hint names what the dataflow serves, or nothing without a schema", {
  r <- said(fu(cme[, c("REF_AREA", "INDICATOR", "TIME_PERIOD", "OBS_VALUE")][1, ],
               sex = "F", indicator_code = "CME_MRY0T4", dataflow = "CME_COUNTRY_PROFILES_DATA"))
  expect_equal(r$said, "CME_MRY0T4 has no sex dimension; the selection F is ignored")
  expect_equal(attr(r$out, "warnings")$hint, "CME_COUNTRY_PROFILES_DATA has no disaggregation dimension")
  r <- said(fu(cme, residence = "U", indicator_code = "CME_MRY0T4", dataflow = "NOT_A_DATAFLOW"))
  expect_equal(attr(r$out, "warnings")$hint, "")
})

test_that("DIMABS-05: unicefData() returns the warning, with and without raw", {
  testthat::local_mocked_bindings(
    unicefData_raw = function(...) { d <- cme; attr(d, "dataflow") <- "CME"; d },
    .package = "unicefData")
  for (raw in c(FALSE, TRUE)) {
    r <- said(suppressMessages(fn(indicator = "CME_MRY0T4", countries = "BGD", residence = "U",
                                  raw = raw, rdm_metadata = FALSE, nometadata = TRUE)))
    expect_equal(r$said, TEXT)
    expect_equal(attr(r$out, "warnings")$code, "dimension_absent")
  }
})

test_that("DIMABS-06: no absent selection, no warnings attribute", {
  testthat::local_mocked_bindings(
    unicefData_raw = function(...) { d <- cme; attr(d, "dataflow") <- "CME"; d },
    .package = "unicefData")
  out <- suppressMessages(fn(indicator = "CME_MRY0T4", countries = "BGD", sex = "F",
                             rdm_metadata = FALSE, nometadata = TRUE))
  expect_null(attr(out, "warnings"))
})

test_that("DIMABS-07: a column with no value in the indicator's rows is an absent dimension", {
  # Its rows were bound to another indicator's, which has the dimension
  # (several indicators from different dataflows): dimension_absent, not
  # filter_not_served "returning 0 rows" while every row is kept; the empty
  # column stays, in its place. As Python and Stata (DET-42 "empty") (#479).
  bound <- dplyr::mutate(cme, RESIDENCE = NA_character_, .after = SEX)
  r <- said(fu(bound, residence = "U", indicator_code = "CME_MRY0T4", dataflow = "CME"))
  expect_equal(r$said, TEXT)
  expect_equal(attr(r$out, "warnings")$code, "dimension_absent")
  expect_equal(nrow(r$out), 2L)
  expect_equal(names(r$out), names(bound))
  expect_true(all(is.na(r$out$RESIDENCE)))
})

test_that("DIMABS-08: two indicators, one without the dimension, with and without raw", {
  # CME_MRY0T4 has no age; NT_ANT_HAZ_NE2 has Y0T4 and Y0T2. age = "Y0T4":
  # dimension_absent for CME_MRY0T4, its row kept; NT_ANT_HAZ_NE2 keeps Y0T4.
  # As Python and Stata (DET-42 "empty", "rawempty") (#479).
  two <- dplyr::bind_rows(
    dplyr::tibble(REF_AREA = "BGD", INDICATOR = "CME_MRY0T4", SEX = "_T",
                  TIME_PERIOD = "2020", OBS_VALUE = "29.1"),
    dplyr::tibble(REF_AREA = "BGD", INDICATOR = "NT_ANT_HAZ_NE2", SEX = "_T",
                  AGE = c("Y0T4", "Y0T2"), TIME_PERIOD = "2020", OBS_VALUE = c("30", "25")))
  testthat::local_mocked_bindings(
    unicefData_raw = function(...) {
      d <- two; attr(d, "dataflow") <- "CME"
      attr(d, "dataflow_by_indicator") <- list(CME_MRY0T4 = "CME", NT_ANT_HAZ_NE2 = "NUTRITION"); d
    },
    .package = "unicefData")
  for (raw in c(FALSE, TRUE)) {
    r <- said(suppressMessages(fn(indicator = c("CME_MRY0T4", "NT_ANT_HAZ_NE2"), countries = "BGD",
                                  age = "Y0T4", raw = raw, rdm_metadata = FALSE, nometadata = TRUE)))
    w <- attr(r$out, "warnings")
    expect_equal(w$code, "dimension_absent")
    expect_equal(w$message, "CME_MRY0T4 has no age dimension; the selection Y0T4 is ignored")
    expect_equal(nrow(r$out), 2L)
  }
})
