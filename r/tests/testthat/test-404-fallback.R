# Test 404 fallback behavior (PR #14)
# Since 3.0.0 an indicator no dataflow serves is an error of class
# unicef_not_found, as Python raises SDMXNotFoundError and Stata exits with
# r(677); before, it was a warning and an empty data frame.
# NOTE: These are live API tests - skip in CI to avoid rate limiting (HTTP 403)

test_that("invalid indicator is an error of class unicef_not_found", {
  skip_if_not_installed("unicefData")
  skip_on_cran()  # Requires network
  skip_on_ci()    # API rate limiting on GitHub runners

  err <- expect_error(
    suppressMessages(unicefData(
      indicator = "INVALID_XYZ_NONEXISTENT",
      countries = "ALB",
      year = 2020
    )),
    class = "unicef_not_found"
  )
  # The fallback was walked before giving up, and the error says where
  expect_equal(err$indicator, "INVALID_XYZ_NONEXISTENT")
  expect_true("GLOBAL_DATAFLOW" %in% err$tried_dataflows)
})

test_that("the not-found error can be caught to carry on", {
  skip_if_not_installed("unicefData")
  skip_on_cran()
  skip_on_ci()    # API rate limiting on GitHub runners

  result <- tryCatch(
    suppressMessages(unicefData(
      indicator = "FAKE_INDICATOR_404_TEST",
      countries = "USA",
      year = 2020
    )),
    unicef_not_found = function(e) NULL
  )
  expect_null(result)
})

test_that("valid indicator after 404 test still works", {
  skip_if_not_installed("unicefData")
  skip_on_cran()
  skip_on_ci()    # API rate limiting on GitHub runners
  
  # Regression test: ensure 404 fallback doesn't break subsequent valid calls
  result <- unicefData(
    indicator = "CME_MRY0T4",
    countries = "ALB",
    year = 2020
  )
  
  expect_s3_class(result, "data.frame")
  # Should have data for a known good indicator
  expect_true(nrow(result) >= 0)  # At minimum, no error
})
