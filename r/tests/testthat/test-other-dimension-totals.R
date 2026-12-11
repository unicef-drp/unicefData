# Dimensions outside the named list default to their total; retrieved_at (no network)
#
# WASH_SCHOOLS serves primary, secondary and all schools (SCH_TYPE) for the same
# indicator, area and year. filter_unicef_data() collapsed only a named list of
# dimensions to _T, and metadata = "light" then dropped the upper-case SCH_TYPE
# column, so unicefData("WS_SCH_W-I", "UNICEF_NA") returned 78 rows, three per
# year, 52 of them exact duplicates. Found by the 2 Dec 2026 MCP benchmark.

wash_reply <- function() {
  dplyr::tibble(
    REF_AREA = "UNICEF_NA", INDICATOR = "WS_SCH_W-I", SERVICE_TYPE = "WAT",
    SCH_TYPE = rep(c("PRI_SCH", "SEC_SCH", "_T"), 2), RESIDENCE = "_T",
    TIME_PERIOD = rep(c("2010", "2015"), each = 3),
    OBS_VALUE = c("100", "100", "100", "98.0", "99.5", "98.7")
  )
}

test_that("AGG-11: a dimension the metadata gives a total defaults to it (SCH_TYPE)", {
  out <- unicefData:::filter_unicef_data(wash_reply(), indicator_code = "WS_SCH_W-I",
                                         dataflow = "WASH_SCHOOLS", verbose = FALSE)
  expect_equal(nrow(out), 2L)
  expect_true(all(out$SCH_TYPE == "_T"))
  expect_setequal(out$OBS_VALUE, c("100", "98.7"))
})

test_that("AGG-12: an extra dimension that still varies is kept, in lower case", {
  df <- wash_reply()
  df$SCH_TYPE <- rep(c("PRI_SCH", "SEC_SCH", "OTH"), 2)   # no total to default to
  out <- unicefData:::filter_unicef_data(df, indicator_code = "WS_SCH_W-I",
                                         dataflow = "WASH_SCHOOLS", verbose = FALSE)
  expect_equal(nrow(out), 6L)
  expect_true("sch_type" %in% names(out))
  expect_false("SCH_TYPE" %in% names(out))
})

test_that("AGG-13: unicefData() attaches retrieved_at, the UTC time the data came back", {
  fn <- getFromNamespace("unicefData", "unicefData")
  stub_raw <- dplyr::tibble(REF_AREA = c("BRA", "BRA"), INDICATOR = "CME_MRY0T4",
                            SEX = "_T", TIME_PERIOD = c("2019", "2020"),
                            OBS_VALUE = c("13.1", "12.5"))
  testthat::local_mocked_bindings(unicefData_raw = function(...) stub_raw, .package = "unicefData")
  for (raw in c(FALSE, TRUE)) {
    df <- suppressMessages(suppressWarnings(fn(indicator = "CME_MRY0T4", raw = raw, rdm_metadata = FALSE)))
    expect_match(attr(df, "retrieved_at"), "^\\d{4}-\\d{2}-\\d{2}T\\d{2}:\\d{2}:\\d{2}Z$", info = paste("raw =", raw))
  }
})
