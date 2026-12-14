# =============================================================================
# circa returned another year (#469)
# =============================================================================
# Said with warning() ("<indicator>: circa used another year than requested
# for <n> of <m> countries") and returned as the circa_year_used warning in
# attr(x, "warnings"); the hint lists the substitutions per country and target
# ("BGD 2016 -> 2015.917/2014.5"), at most 20, then "and N more". A
# substitution is floor(period) != target. One entry per indicator. The
# spec's status_by_option.circa; conformance GET-Y01. Python twin:
# python/tests/test_circa_year_used.py; Stata: QA DET-45. No network.
# =============================================================================

ac <- function(...) unicefData:::apply_circa(...)
fn <- getFromNamespace("unicefData", "unicefData")

frame <- function(iso3, indicator, sex, period, value = 1) {
  data.frame(iso3 = iso3, indicator = indicator, sex = sex, period = period,
             value = value, stringsAsFactors = FALSE)
}
run <- function(df, targets) {
  w <- character(0)
  out <- withCallingHandlers(ac(df, targets), warning = function(c) {
    w <<- c(w, conditionMessage(c)); invokeRestart("muffleWarning")
  })
  list(out = out, said = grep("circa used", w, value = TRUE), w = attr(out, "circa_warnings"))
}

test_that("CYU-01: a substitution is said and returned", {
  r <- run(frame("BGD", "NT_ANT_HAZ_NE2", "_T", c(2015.917, 2019)), 2016)
  expect_equal(r$out$period, 2015.917)
  text <- "NT_ANT_HAZ_NE2: circa used another year than requested for 1 of 1 countries"
  expect_equal(r$said, text)
  expect_equal(r$w, data.frame(code = "circa_year_used", message = text,
                               hint = "BGD 2016 -> 2015.917", stringsAsFactors = FALSE))
})

test_that("CYU-02: the year asked for is not a substitution", {
  r <- run(frame(c("BGD", "ETH"), "X", "_T", c(2016, 2016.5)), 2016)
  expect_equal(nrow(r$out), 2L)
  expect_length(r$said, 0L)
  expect_null(r$w)
})

test_that("CYU-03: only the countries substituted are listed", {
  r <- run(frame(c("BGD", "ETH", "NPL"), "X", "_T", c(2016, 2014, 2018.25)), 2016)
  expect_equal(r$said, "X: circa used another year than requested for 2 of 3 countries")
  expect_equal(r$w$hint, "ETH 2016 -> 2014; NPL 2016 -> 2018.25")
})

test_that("CYU-04: several series of one country are one item", {
  r <- run(frame("BGD", "X", c("F", "M", "_T"), c(2015.917, 2014.5, 2015.917)), 2016)
  expect_equal(r$w$hint, "BGD 2016 -> 2014.5/2015.917")
  expect_match(r$w$message, "for 1 of 1 countries$")
})

test_that("CYU-05: each target of a range is its own item", {
  r <- run(frame("BGD", "X", "_T", 2015), c(2010, 2020))
  expect_equal(nrow(r$out), 1L)
  expect_equal(r$w$hint, "BGD 2010 -> 2015; BGD 2020 -> 2015")
})

test_that("CYU-06: one entry per indicator, in code order", {
  r <- run(frame("BGD", c("A", "B", "C"), "_T", c(2014, 2016, 2017)), 2016)
  expect_equal(sub(":.*", "", r$w$message), c("A", "C"))
  expect_length(r$said, 2L)
})

test_that("CYU-07: the hint lists at most 20", {
  isos <- sprintf("C%02d", 0:24)
  r <- run(frame(isos, "X", "_T", 2014), 2016)
  items <- strsplit(r$w$hint, "; ", fixed = TRUE)[[1]]
  expect_length(items, 21L)
  expect_equal(items[c(1, 20, 21)], c("C00 2016 -> 2014", "C19 2016 -> 2014", "and 5 more"))
  expect_match(r$w$message, "for 25 of 25 countries$")
})

test_that("CYU-08: unicefData() returns the warning", {
  served <- dplyr::tibble(REF_AREA = "BGD", INDICATOR = "NT_ANT_HAZ_NE2", SEX = "_T",
                          TIME_PERIOD = c("2015-11", "2019"), OBS_VALUE = c("30", "28"))
  testthat::local_mocked_bindings(
    unicefData_raw = function(...) { d <- served; attr(d, "dataflow") <- "NUTRITION"; d },
    .package = "unicefData")
  w <- character(0)
  out <- withCallingHandlers(
    suppressMessages(fn(indicator = "NT_ANT_HAZ_NE2", countries = "BGD", year = 2016,
                        circa = TRUE, rdm_metadata = FALSE, nometadata = TRUE)),
    warning = function(c) { w <<- c(w, conditionMessage(c)); invokeRestart("muffleWarning") })
  expect_equal(grep("circa used", w, value = TRUE),
               "NT_ANT_HAZ_NE2: circa used another year than requested for 1 of 1 countries")
  expect_equal(attr(out, "warnings")$code, "circa_year_used")
  expect_equal(attr(out, "warnings")$hint, "BGD 2016 -> 2015.917")
})

test_that("CYU-09: a missing period is not another year", {
  # A TIME_PERIOD that did not convert leaves period missing (review of #472):
  # not in the hint; its country still counts in the denominator, as in
  # Python and Stata. circa itself never returns such a row since #479
  # (SELR-02; Stata DET-45 "missing" reads "1 of 1").
  picked <- data.frame(iso3 = c("BGD", "ETH"), indicator = "X", sex = "_T",
                       period = c(2015, NA), value = 1, target_year = 2016,
                       stringsAsFactors = FALSE)
  w <- suppressWarnings(unicefData:::.circa_year_used(picked))
  expect_equal(w, data.frame(code = "circa_year_used",
                             message = "X: circa used another year than requested for 1 of 2 countries",
                             hint = "BGD 2016 -> 2015", stringsAsFactors = FALSE))
  r <- run(frame("ETH", "X", "_T", NA_real_), 2016)
  expect_length(r$said, 0L)
  expect_null(r$w)
})

test_that("CYU-10: two periods written alike are listed once", {
  # 2015.9166 and 2015.9171 differ, but the hint writes both 2015.917: it is
  # listed once, as Python and Stata do (#479). Stata's _unicef_circa_used
  # de-duplicates after formatting; no Stata test, as Stata reads a period as
  # year + month/12, which never writes alike.
  r <- run(frame("BGD", "X", c("F", "M"), c(2015.9166, 2015.9171)), 2016)
  expect_equal(r$w$hint, "BGD 2016 -> 2015.917")
})
