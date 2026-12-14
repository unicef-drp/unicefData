# =============================================================================
# Requested codes that are not served (#468)
# =============================================================================
# Dropped, said with warning() ("<indicator>: <column> <codes> not in the
# data; values served: <values>", " - returning 0 rows" when none is kept; the
# same words as Python and Stata), and returned as the filter_not_served
# warning in attr(x, "warnings"): a data frame code, message, hint. ALL, a _T
# that is not served (the default applies) and the defaults are never codes
# not served. The spec's selection_syntax.not_served; conformance GET-W07 and
# GET-W08. Python twin: python/tests/test_filter_not_served.py; Stata: QA
# DET-44. No network.
# =============================================================================

fu <- function(...) unicefData:::filter_unicef_data(..., verbose = FALSE)
fn <- getFromNamespace("unicefData", "unicefData")

cme <- dplyr::tibble(
  REF_AREA = "BGD", INDICATOR = "CME_MRY0T4",
  SEX = c("_T", "_T", "F"), WEALTH_QUINTILE = c("_T", "Q1", "_T"),
  TIME_PERIOD = "2020", OBS_VALUE = c("29.1", "40.2", "26.9")
)
KEPT <- "CME_MRY0T4: wealth_quintile Q9 not in the data; values served: Q1 _T"
NONE <- "CME_MRY0T4: wealth_quintile Q9 not in the data - returning 0 rows; values served: Q1 _T"
HINT <- "select from Q1 _T, or ALL for every value"

said <- function(expr) {
  w <- character(0)
  out <- withCallingHandlers(expr, warning = function(c) {
    w <<- c(w, conditionMessage(c)); invokeRestart("muffleWarning")
  })
  list(out = out, said = grep("not in the data", w, value = TRUE))
}
row <- function(msg) data.frame(code = "filter_not_served", message = msg, hint = HINT,
                                stringsAsFactors = FALSE)

test_that("FNS-01: a code not served is dropped, said and returned", {
  r <- said(fu(cme, wealth = "Q1 Q9", indicator_code = "CME_MRY0T4", dataflow = "CME"))
  expect_equal(r$said, KEPT)
  expect_equal(attr(r$out, "warnings"), row(KEPT))
  expect_equal(unique(r$out$WEALTH_QUINTILE), "Q1")
  expect_null(attr(r$out, "query_status"))
})

test_that("FNS-02: none served is filtered_to_empty, with the warning", {
  r <- said(fu(cme, wealth = "Q9", indicator_code = "CME_MRY0T4", dataflow = "CME"))
  expect_equal(r$said, NONE)
  expect_equal(nrow(r$out), 0L)
  expect_equal(attr(r$out, "query_status"), "filtered_to_empty")
  expect_equal(attr(r$out, "warnings"), row(NONE))
})

test_that("FNS-03: several codes not served are one warning; an explicit sex too", {
  r <- said(fu(cme, wealth = "Q1+Q8+Q9", indicator_code = "CME_MRY0T4", dataflow = "CME"))
  expect_equal(r$said, "CME_MRY0T4: wealth_quintile Q8+Q9 not in the data; values served: Q1 _T")
  r <- said(fu(cme, sex = "M", indicator_code = "CME_MRY0T4", dataflow = "CME"))
  expect_equal(r$said, "CME_MRY0T4: sex M not in the data - returning 0 rows; values served: F _T")
  expect_equal(attr(r$out, "warnings")$hint, "select from F _T, or ALL for every value")
})

test_that("FNS-13: codes typed in lower case are said in upper case", {
  # As served and as Stata says them (DET-44 "lower"), and Python (#479).
  r <- said(fu(cme, wealth = "q1 q9", indicator_code = "CME_MRY0T4", dataflow = "CME"))
  expect_equal(r$said, KEPT)
  expect_equal(unique(r$out$WEALTH_QUINTILE), "Q1")
})

test_that("FNS-04: served codes, ALL, the default and a _T not served give no warning", {
  for (v in list("ALL", "all", "Q1", "_T", NULL)) {
    r <- said(fu(cme, wealth = v, indicator_code = "CME_MRY0T4", dataflow = "CME"))
    expect_length(r$said, 0L)
    expect_null(attr(r$out, "warnings"))
  }
  no_total <- cme
  no_total$WEALTH_QUINTILE <- c("Q2", "Q1", "Q2")
  r <- said(fu(no_total, wealth = "_T", indicator_code = "CME_MRY0T4", dataflow = "CME"))
  expect_length(r$said, 0L)
  expect_null(attr(r$out, "warnings"))
})

test_that("FNS-05: with dimension_absent, both, in order", {
  r <- said(fu(cme, wealth = "Q9", residence = "U", indicator_code = "CME_MRY0T4", dataflow = "CME"))
  expect_equal(r$said, NONE)
  expect_equal(attr(r$out, "warnings")$code, c("filter_not_served", "dimension_absent"))
})

test_that("FNS-11: age (absent) before wealth (not served): dimension order, with and without raw", {
  # As Python test_with_dimension_absent_in_dimension_order and Stata DET-44
  # "order" (#477)
  for (d in c(TRUE, FALSE)) {
    r <- said(fu(cme, age = "Y0T4", wealth = "Q9", indicator_code = "CME_MRY0T4",
                 dataflow = "CME", defaults = d))
    expect_equal(r$said, NONE)
    w <- attr(r$out, "warnings")
    expect_equal(w$code, c("dimension_absent", "filter_not_served"))
    expect_match(w$message[1], "age", ignore.case = TRUE)
  }
})

test_that("FNS-06: unicefData() returns the warning, with and without raw; and on 0 rows", {
  testthat::local_mocked_bindings(
    unicefData_raw = function(...) { d <- cme; attr(d, "dataflow") <- "CME"; d },
    .package = "unicefData")
  for (raw in c(FALSE, TRUE)) {
    r <- said(suppressMessages(fn(indicator = "CME_MRY0T4", countries = "BGD", wealth = "Q1 Q9",
                                  raw = raw, rdm_metadata = FALSE, nometadata = TRUE)))
    expect_equal(r$said, KEPT)
    expect_equal(attr(r$out, "warnings"), row(KEPT))
  }
  r <- said(suppressMessages(fn(indicator = "CME_MRY0T4", countries = "BGD", wealth = "Q9",
                                rdm_metadata = FALSE, nometadata = TRUE)))
  expect_equal(nrow(r$out), 0L)
  expect_equal(attr(r$out, "warnings")$code, "filter_not_served")
})

test_that("FNS-07: two indicators, one emptied by the selection: its warning is kept", {
  two <- dplyr::bind_rows(cme, dplyr::mutate(cme, INDICATOR = "CME_MRY0",
                                             WEALTH_QUINTILE = c("_T", "Q2", "_T")))
  testthat::local_mocked_bindings(
    unicefData_raw = function(...) {
      d <- two; attr(d, "dataflow") <- "CME"
      attr(d, "dataflow_by_indicator") <- list(CME_MRY0T4 = "CME", CME_MRY0 = "CME"); d
    },
    .package = "unicefData")
  r <- said(suppressMessages(fn(indicator = c("CME_MRY0T4", "CME_MRY0"), countries = "BGD",
                                wealth = "Q1", rdm_metadata = FALSE, nometadata = TRUE)))
  expect_equal(r$said, "CME_MRY0: wealth_quintile Q1 not in the data - returning 0 rows; values served: Q2 _T")
  expect_equal(unique(r$out$indicator), "CME_MRY0T4")
  expect_equal(attr(r$out, "warnings")$code, "filter_not_served")
})

test_that("FNS-12: two indicators: each one's warnings together, in the order requested", {
  # Dimension order within an indicator, the indicators as requested, with
  # and without raw; as Python test_two_indicators_each_ones_warnings_together_in_order
  # and Stata DET-44 "indord"/"rawindord" (#477). CME_MRY0 serves Q2, not Q1.
  two <- dplyr::bind_rows(cme, dplyr::mutate(cme, INDICATOR = "CME_MRY0",
                                             WEALTH_QUINTILE = c("_T", "Q2", "_T")))
  testthat::local_mocked_bindings(
    unicefData_raw = function(...) {
      d <- two; attr(d, "dataflow") <- "CME"
      attr(d, "dataflow_by_indicator") <- list(CME_MRY0T4 = "CME", CME_MRY0 = "CME"); d
    },
    .package = "unicefData")
  for (raw in c(FALSE, TRUE)) {
    r <- said(suppressMessages(fn(indicator = c("CME_MRY0T4", "CME_MRY0"), countries = "BGD",
                                  wealth = "Q1 Q2", age = "Y0T4", raw = raw,
                                  rdm_metadata = FALSE, nometadata = TRUE)))
    w <- attr(r$out, "warnings")
    # age (absent) before wealth (not served): the dimension order, not the
    # kind (review of #483)
    expect_equal(w$code, c("dimension_absent", "filter_not_served",
                           "dimension_absent", "filter_not_served"))
    expect_equal(sub("^([A-Z0-9_]+).*", "\\1", w$message), c("CME_MRY0T4", "CME_MRY0T4", "CME_MRY0", "CME_MRY0"))
  }
})

test_that("FNS-08: after an earlier selection empties the data, one warning", {
  # sex M is not served, so no rows are left when wealth is selected: Q1 is
  # served, and no second warning says it is not (review of #471; as Python
  # and Stata, which stops at _N == 0).
  r <- said(fu(cme, sex = "M", wealth = "Q1", indicator_code = "CME_MRY0T4", dataflow = "CME"))
  expect_equal(r$said, "CME_MRY0T4: sex M not in the data - returning 0 rows; values served: F _T")
  expect_equal(attr(r$out, "warnings")$code, "filter_not_served")
  expect_equal(nrow(r$out), 0L)
})

test_that("FNS-09: raw, a _T that an indicator does not serve keeps its rows", {
  # raw applies no default: an explicit _T that an indicator does not serve
  # keeps every row of that indicator, whatever another indicator serves, and
  # an age _T that is not served keeps every age (#478; Python twins, Stata
  # DET-44 "rawtot" and "rawage").
  two <- dplyr::bind_rows(cme, dplyr::mutate(cme, INDICATOR = "CME_MRY0",
                                             WEALTH_QUINTILE = c("Q2", "Q1", "Q3")))
  testthat::local_mocked_bindings(
    unicefData_raw = function(...) {
      d <- two; attr(d, "dataflow") <- "CME"
      attr(d, "dataflow_by_indicator") <- list(CME_MRY0T4 = "CME", CME_MRY0 = "CME"); d
    },
    .package = "unicefData")
  r <- said(suppressMessages(fn(indicator = c("CME_MRY0T4", "CME_MRY0"), countries = "BGD",
                                wealth = "_T", raw = TRUE, rdm_metadata = FALSE, nometadata = TRUE)))
  expect_length(r$said, 0L)
  got <- paste(r$out$INDICATOR, r$out$WEALTH_QUINTILE)
  expect_equal(sort(got, method = "radix"),
               c("CME_MRY0 Q1", "CME_MRY0 Q2", "CME_MRY0 Q3", "CME_MRY0T4 _T", "CME_MRY0T4 _T"))
})

test_that("FNS-10: raw, an age _T that is not served keeps every age", {
  ages <- dplyr::tibble(REF_AREA = "BGD", INDICATOR = "CME_MRY0T4", SEX = "_T",
                        AGE = c("Y0T4", "Y15T49"), TIME_PERIOD = "2020", OBS_VALUE = c("29.1", "12"))
  testthat::local_mocked_bindings(
    unicefData_raw = function(...) { d <- ages; attr(d, "dataflow") <- "CME"; d },
    .package = "unicefData")
  r <- said(suppressMessages(fn(indicator = "CME_MRY0T4", countries = "BGD", age = "_T",
                                raw = TRUE, rdm_metadata = FALSE, nometadata = TRUE)))
  expect_length(r$said, 0L)
  expect_equal(sort(r$out$AGE, method = "radix"), c("Y0T4", "Y15T49"))
})
