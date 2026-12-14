# circa: the nearest year, per series (offline). The same rule in Python
# (test_circa.py) and Stata (_unicef_circa_key); the live cases Y01-Y08 in
# tests/fixtures/selection_cases.txt hold the three clients to it on real data.

# These cases pick other years than the target on purpose; the
# circa_year_used warning that says so (#469) is tested in
# test-circa-year-used.R, so it is muffled here.
apply_circa <- function(...) suppressWarnings(unicefData:::apply_circa(...))

.circa_frame <- function(iso3, indicator, sex, period, value) {
  tibble::tibble(iso3 = iso3, indicator = indicator, sex = sex,
                 period = period, value = value)
}

test_that("each series keeps its own nearest year", {
  # sex = "ALL": F, M and _T each; it kept one row per country and indicator.
  df <- .circa_frame("BGD", "X", c("F", "F", "M", "_T", "_T"),
                     c(2014, 2019, 2017, 2015.9, 2019), c(1, 2, 3, 4, 5))
  out <- apply_circa(df, 2016)
  got <- stats::setNames(out$period, out$sex)
  expect_equal(got[order(names(got))], c(F = 2014, M = 2017, `_T` = 2015.9))
})

test_that("a tie goes to the earlier year, whatever the row order", {
  a <- .circa_frame("BGD", "X", "_T", c(2017, 2015), c(1, 2))
  b <- .circa_frame("BGD", "X", "_T", c(2015, 2017), c(2, 1))
  expect_equal(apply_circa(a, 2016)$period, 2015)
  expect_equal(apply_circa(b, 2016)$period, 2015)
})

test_that("rows with no value are not candidates", {
  df <- .circa_frame("BGD", "X", "_T", c(2016, 2013), c(NA, 7))
  expect_equal(apply_circa(df, 2016)$period, 2013)
  # A series with no value at all gives no row (it gave an NA row).
  expect_equal(nrow(apply_circa(.circa_frame("BGD", "X", "_T", 2016, NA_real_), 2016)), 0)
})

test_that("a range takes the nearest to each end, once", {
  df <- .circa_frame("BGD", "X", "_T", c(2011.5, 2019.25), c(1, 2))
  expect_equal(sort(apply_circa(df, c(2010, 2020))$period), c(2011.5, 2019.25))
  expect_equal(nrow(apply_circa(.circa_frame("BGD", "X", "_T", 2015, 1), c(2010, 2020))), 1)
})

test_that("a series with a missing dimension is kept", {
  df <- .circa_frame("BGD", c("X", "Y"), c(NA, "_T"), c(2015, 2016), c(1, 2))
  expect_equal(sort(apply_circa(df, 2016)$indicator), c("X", "Y"))
})

test_that("circa without a year is refused", {
  # As Python and Stata (r(198)); it was ignored and every year came back.
  expect_error(unicefData(indicator = "CME_MRY0T4", countries = "BGD", circa = TRUE),
               class = "unicef_invalid_request")
})
