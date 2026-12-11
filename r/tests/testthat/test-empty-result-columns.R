# An empty result keeps its columns (#237; no network)
#
# Before the fix an empty result had no columns, or the API's raw names
# (REF_AREA, TIME_PERIOD, OBS_VALUE), so dplyr code written for a non-empty
# result stopped with "Unknown or uninitialised column: `iso3`". The empty long
# result now carries the core columns of docs/ARCHITECTURE.md section 5.1 and
# keeps its attributes. Python does the same (python/tests/test_empty_result_columns.py).

core <- c("iso3", "country", "period", "geo_type", "indicator", "indicator_name",
          "value", "unit")

# BRA 2020, every sex x wealth cell, as the Python test's frame.
sex_by_wealth <- function() {
  cells <- expand.grid(SEX = c("_T", "F", "M"),
                       WEALTH_QUINTILE = c("_T", "Q1", "Q2", "Q3", "Q4", "Q5"),
                       stringsAsFactors = FALSE)
  dplyr::tibble(REF_AREA = "BRA", INDICATOR = "CME_MRY0T4", cells,
                TIME_PERIOD = "2020", OBS_VALUE = as.character(10 + seq_len(nrow(cells))),
                UNIT_MEASURE = "D_PER_1000")
}

get_cme <- function(reply, ...) {
  fn <- getFromNamespace("unicefData", "unicefData")
  testthat::local_mocked_bindings(unicefData_raw = function(...) reply,
                                  .package = "unicefData")
  suppressMessages(suppressWarnings(
    fn(indicator = "CME_MRY0T4", countries = "BRA", dataflow = "CME",
       rdm_metadata = FALSE, ...)))
}

test_that("C04: a selection that matches nothing returns the core columns", {
  df <- get_cme(sex_by_wealth(), wealth = "Q9")
  expect_equal(nrow(df), 0L)
  expect_identical(attr(df, "query_status"), "filtered_to_empty")
  expect_true(nzchar(attr(df, "message")))
  expect_identical(names(df), core)
})

test_that("an empty reply returns the core columns, typed", {
  empty_reply <- sex_by_wealth()[0, ]
  df <- get_cme(empty_reply)
  expect_equal(nrow(df), 0L)
  expect_identical(names(df), core)
  expect_type(df$period, "double")
  expect_type(df$value, "double")
  expect_type(df$iso3, "character")
  expect_false(any(c("REF_AREA", "TIME_PERIOD", "OBS_VALUE") %in% names(df)))
})

test_that("dplyr code for the normal case runs on the empty one", {
  df <- get_cme(sex_by_wealth(), wealth = "Q9")
  by_country <- dplyr::count(df, iso3)
  expect_equal(nrow(by_country), 0L)
  expect_equal(nrow(dplyr::filter(df, geo_type == 0, !is.na(value))), 0L)
})

test_that("the core columns come in the order a non-empty result has them", {
  full <- get_cme(sex_by_wealth())
  expect_gt(nrow(full), 0L)
  expect_identical(intersect(names(full), core), intersect(core, names(full)))
})

test_that("simplify keeps the same columns as on a non-empty result", {
  full <- get_cme(sex_by_wealth(), simplify = TRUE)
  empty <- get_cme(sex_by_wealth(), wealth = "Q9", simplify = TRUE)
  expect_equal(nrow(empty), 0L)
  expect_identical(names(empty), names(full))
})

test_that("raw = TRUE leaves an empty result as served", {
  df <- get_cme(sex_by_wealth(), wealth = "Q9", raw = TRUE)
  expect_equal(nrow(df), 0L)
  expect_false("iso3" %in% names(df))
})
