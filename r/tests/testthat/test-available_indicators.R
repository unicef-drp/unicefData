# Test list_indicators function
# This tests the function that lists available indicators.
# list_indicators() returns a named list, one element per indicator code.
# It reads a file cache and, when there is none (a fresh session's tempdir),
# fetches CL_UNICEF_INDICATOR from the API, so these tests need the network.
# Until 3.0.1 both tests wrapped the call in tryCatch and checked nothing
# unless the result was a data frame, so they could never fail (dev #223).

test_that("list_indicators returns a named list of the indicators", {
  skip_on_cran()
  skip_if_offline()
  result <- list_indicators()
  expect_type(result, "list")
  expect_gt(length(result), 500)
  expect_false(is.null(names(result)))
  expect_true(all(c("CME_MRY0T4", "NT_ANT_HAZ_NE2", "IM_DTP3") %in% names(result)))
})

test_that("list_indicators entries carry a name and can be filtered", {
  skip_on_cran()
  skip_if_offline()
  result <- list_indicators()
  expect_type(result[["CME_MRY0T4"]]$name, "character")
  expect_true(nzchar(result[["CME_MRY0T4"]]$name))

  stunting <- list_indicators(name_contains = "stunting")
  expect_gt(length(stunting), 0)
  expect_true(all(grepl("stunting", tolower(vapply(stunting, function(x) x$name, "")), fixed = TRUE)))
})
