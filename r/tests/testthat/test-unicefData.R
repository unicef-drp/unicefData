# Test unicefData function
# This tests the main data retrieval function

test_that("unicefData returns data frame for valid indicator", {
  # Until 3.0.1 this passed ref_area =, an argument unicefData() does not
  # have, and swallowed the error, so it asserted nothing (dev #223).
  skip_on_cran()  # needs the network
  skip_if_offline()
  result <- unicefData(indicator = "CME_MRY0T4", countries = "AFG",
                       year = "2015:2020")
  expect_s3_class(result, "data.frame")
  expect_gt(nrow(result), 0)
  expect_true(all(c("iso3", "period", "value", "indicator") %in% names(result)))
  expect_true(all(result$iso3 == "AFG"))
  expect_true(all(result$period >= 2015 & result$period <= 2020))
})

test_that("unicefData refuses an indicator no dataflow serves", {
  # an error since 3.0.0 (shared case C05), not an empty result
  skip_on_cran()
  skip_if_offline()
  # the refusal itself, not any error (a network failure would also error)
  expect_error(unicefData(indicator = "NONEXISTENT_INDICATOR_XYZ", countries = "AFG"),
               class = "unicef_not_found")
})
