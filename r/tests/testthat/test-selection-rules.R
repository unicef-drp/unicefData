# =============================================================================
# Rules for choosing rows, the same in R, Python and Stata (#479)
# =============================================================================
# F: a row with no period ("2015-Q1" does not convert) is never taken by
#    latest, mrv or circa; a series whose every period is missing returns no
#    row. R's latest returned it (slice_max sorts NA last).
# G: keep_duplicates applies with circa. circa returns a row nearest two
#    targets once; two rows alike in every column are exact duplicates, left
#    to the duplicates step (dropped with a warning, or kept with
#    keep_duplicates = TRUE). circa dropped them whatever keep_duplicates said.
# H: latest = TRUE with mrv is refused before any request
#    (unicef_invalid_request; Python InvalidRequestError; Stata r(198)).
# K: in an indicator that has a dimension, a selection or a default drops the
#    rows with no value in it, as Python's isin; the rows of an indicator with
#    no value in the column are kept. R kept every row with no value.
#
# Python: test_selection_rules.py; Stata: QA DET-51 (F, G, H) and DET-52 (K).
# No network.
# =============================================================================

fn <- getFromNamespace("unicefData", "unicefData")
al <- function(...) unicefData:::apply_latest(...)
am <- function(...) unicefData:::apply_mrv(...)
ac <- function(...) suppressWarnings(unicefData:::apply_circa(...))

served <- function(period, value, sex = "_T", area = "BGD") {
  dplyr::tibble(REF_AREA = area, INDICATOR = "CME_MRY0T4", SEX = sex,
                TIME_PERIOD = period, OBS_VALUE = value)
}

fake_raw <- function(data) {
  function(indicator = NULL, dataflow = NULL, countries = NULL, ...) {
    d <- data
    if (!is.null(countries)) d <- d[d$REF_AREA %in% countries, , drop = FALSE]
    attr(d, "dataflow") <- "CME"
    d
  }
}

no_request <- function(...) stop("no request expected: the call should be refused first")

call <- function(..., data) {
  testthat::local_mocked_bindings(unicefData_raw = fake_raw(data), .package = "unicefData")
  # "2015-Q1" does not convert: as.numeric() warns
  suppressWarnings(suppressMessages(
    fn(indicator = "CME_MRY0T4", countries = "BGD", rdm_metadata = FALSE,
       nometadata = TRUE, ...)))
}

frame <- function(period, value = seq_along(period)) {
  data.frame(iso3 = "BGD", indicator = "X", sex = "_T", period = period,
             value = value, stringsAsFactors = FALSE)
}

test_that("SELR-01: latest never takes a row with no period", {
  expect_equal(al(frame(c(2018, NA, 2020)))$period, 2020)
  # A series whose every period is missing returns no row (it returned both)
  expect_equal(nrow(al(frame(c(NA_real_, NA_real_)))), 0L)
  out <- call(latest = TRUE, data = served(c("2018", "2020", "2015-Q1"), c("1", "2", "3")))
  expect_equal(unname(out$period), 2020)
  expect_equal(out$value, 2)
  out <- call(latest = TRUE, data = served("2015-Q1", "3"))
  expect_equal(nrow(out), 0L)
})

test_that("SELR-02: mrv and circa never take a row with no period", {
  out <- am(frame(c(2018, NA, 2020)), 3)
  expect_equal(sort(out$period), c(2018, 2020))
  expect_equal(nrow(am(frame(c(NA_real_, NA_real_)), 3)), 0L)
  expect_equal(ac(frame(c(2014, NA)), 2016)$period, 2014)
  expect_equal(nrow(ac(frame(c(NA_real_, NA_real_)), 2016)), 0L)
  out <- call(mrv = 3, data = served(c("2018", "2020", "2015-Q1"), c("1", "2", "3")))
  expect_equal(sort(out$value), c(1, 2))
})

test_that("SELR-03: circa leaves exact duplicates to the duplicates step", {
  # Two rows alike in every column: both stay (circa dropped one)
  expect_equal(nrow(ac(frame(c(2015, 2015), c(5, 5)), 2016)), 2L)
  # One row nearest two targets is still one row
  out <- ac(frame(2015, 5), c(2014, 2016))
  expect_equal(nrow(out), 1L)
  expect_equal(out$period, 2015)
})

test_that("SELR-04: unicefData with circa honours keep_duplicates", {
  dup <- served(c("2015", "2015", "2019"), c("5", "5", "9"))
  out <- call(year = 2016, circa = TRUE, keep_duplicates = TRUE, data = dup)
  expect_equal(unname(out$period), c(2015, 2015))
  out <- call(year = 2016, circa = TRUE, data = dup)
  expect_equal(unname(out$period), 2015)
  testthat::local_mocked_bindings(unicefData_raw = fake_raw(dup), .package = "unicefData")
  said <- character(0)
  withCallingHandlers(
    suppressMessages(fn(indicator = "CME_MRY0T4", countries = "BGD", year = 2016,
                        circa = TRUE, rdm_metadata = FALSE, nometadata = TRUE)),
    warning = function(w) { said <<- c(said, conditionMessage(w)); invokeRestart("muffleWarning") })
  expect_true(any(grepl("Dropped 1 exact duplicate", said)))
})

test_that("SELR-05: latest with mrv is refused before any request", {
  testthat::local_mocked_bindings(unicefData_raw = no_request, .package = "unicefData")
  err <- expect_error(
    suppressMessages(fn(indicator = "CME_MRY0T4", countries = "BGD", latest = TRUE,
                        mrv = 2, rdm_metadata = FALSE, nometadata = TRUE)),
    class = "unicef_invalid_request")
  expect_match(conditionMessage(err), "latest = TRUE and mrv cannot be combined", fixed = TRUE)
  # Either alone, or mrv = 0 (no mrv), is fine
  d <- served(c("2018", "2020"), c("1", "2"))
  expect_equal(unname(call(latest = TRUE, data = d)$period), 2020)
  expect_equal(unname(sort(call(mrv = 2, data = d)$period)), c(2018, 2020))
  expect_equal(unname(call(latest = TRUE, mrv = 0, data = d)$period), 2020)
})

test_that("SELR-06: a selection or a default drops the rows with no value in the dimension", {
  d <- served("2020", c("29.1", "26.9", "30.0"), sex = c("_T", "F", NA))
  expect_equal(call(sex = "F", data = d)$value, 26.9)
  expect_equal(as.numeric(call(sex = "F", raw = TRUE, data = d)$OBS_VALUE), 26.9)
  # The default sex _T: the row with no sex goes too
  expect_equal(call(data = d)$value, 29.1)
  # filter_unicef_data on two indicators: the rows of one with no value in
  # the column are kept, as the selection is not about them
  two <- data.frame(INDICATOR = c("A", "A", "A", "B"), SEX = c("_T", "F", NA, NA),
                    AGE = c(NA, NA, NA, "_T"), value = 1:4, stringsAsFactors = FALSE)
  out <- suppressWarnings(filter_unicef_data(two, sex = "F", verbose = FALSE))
  expect_equal(out$value, c(2L, 4L))
  out <- suppressWarnings(filter_unicef_data(two, sex = "_T", verbose = FALSE))
  expect_equal(out$value, c(1L, 4L))
})
