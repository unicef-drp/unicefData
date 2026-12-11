# raw = TRUE refuses a list of years, circa, latest and mrv (#277, decision 5).
#
# raw returns the rows as served. R applied these four after the selections,
# while Python and Stata skipped them without a word, so one call returned
# different rows by language. All three now refuse the combination before
# any request (unicef_invalid_request; Python InvalidRequestError; Stata
# r(198)). A year or a range is a filter the API applies, and still works
# with raw. Shared live cases C20-C24 of tests/fixtures/selection_cases.txt.
#
# Python: test_raw_refusals.py; Stata: QA DET-32. No network: the download
# is mocked, and for a refusal it must not be reached.

fn <- getFromNamespace("unicefData", "unicefData")

raw_stub <- dplyr::tibble(
  REF_AREA    = "BGD",
  INDICATOR   = "CME_MRY0T4",
  SEX         = c("_T", "F", "M"),
  TIME_PERIOD = "2020",
  OBS_VALUE   = c("30", "28", "32")
)

no_request <- function(...) stop("no request expected: the call should be refused first")

raw_call <- function(..., download = no_request) {
  testthat::local_mocked_bindings(unicefData_raw = download, .package = "unicefData")
  suppressMessages(fn(indicator = "CME_MRY0T4", countries = "BGD", raw = TRUE,
                      rdm_metadata = FALSE, nometadata = TRUE, ...))
}

refused <- list(
  list(args = list(year = c(2015, 2020)), named = "a list of years"),
  list(args = list(year = "2015,2020"), named = "a list of years"),
  list(args = list(year = 2016, circa = TRUE), named = "circa"),
  list(args = list(latest = TRUE), named = "latest"),
  list(args = list(mrv = 2), named = "mrv")
)

for (r in refused) {
  local({
    r <- r
    test_that(paste("raw refuses", r$named, "before any request"), {
      err <- expect_error(do.call(raw_call, r$args), class = "unicef_invalid_request")
      expect_match(conditionMessage(err), r$named, fixed = TRUE)
    })
  })
}

test_that("raw names every refused option", {
  err <- expect_error(raw_call(year = "2015,2020", latest = TRUE, mrv = 3),
                      class = "unicef_invalid_request")
  for (named in c("a list of years", "latest", "mrv")) {
    expect_match(conditionMessage(err), named, fixed = TRUE)
  }
})

for (y in list(2020, "2015:2020", "2020,2020")) {
  local({
    y <- y
    test_that(paste("raw keeps a year or a range:", paste(y, collapse = " ")), {
      out <- raw_call(year = y, download = function(...) raw_stub)
      expect_equal(nrow(out), 3)
      expect_true("REF_AREA" %in% names(out))
    })
  })
}
