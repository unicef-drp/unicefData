# #336 (conformance case GET-N02): with several indicators, the selections and
# defaults are made for each indicator on its own rows, as in Python and
# Stata. They were made over the bound rows, so a default one indicator
# serves dropped another's rows: NT_ANT_HAZ_NE2 (age _T served) with
# PT_CHLD_Y0T4_REG (age Y0T4 only, no _T) kept no PT_CHLD_Y0T4_REG row, with
# no warning. Live on 9 Dec 2026, for ETH and NGA: Python 20 rows (18 + 2),
# R 18 (NT_ANT_HAZ_NE2 only).
#
# Stata: QA DET-28. No network.

fn <- getFromNamespace("unicefData", "unicefData")

served <- list(
  NT_ANT_HAZ_NE2 = dplyr::tibble(
    REF_AREA = "ETH", INDICATOR = "NT_ANT_HAZ_NE2", SEX = "_T",
    AGE = c("_T", "M0T5", "M6T11", "_T"),
    TIME_PERIOD = c("2016", "2016", "2016", "2019"),
    OBS_VALUE = c("38", "20", "25", "37")
  ),
  PT_CHLD_Y0T4_REG = dplyr::tibble(
    REF_AREA = "ETH", INDICATOR = "PT_CHLD_Y0T4_REG", SEX = "_T",
    AGE = c("Y0T4", "M0T11"),
    TIME_PERIOD = "2019",
    OBS_VALUE = c("3", "2")
  )
)

mock_fetch <- function() {
  testthat::local_mocked_bindings(
    .fetch_one_flow = function(indicator, dataflow, ...) {
      list(status = "ok", df = served[[indicator]])
    },
    .package = "unicefData",
    .env = parent.frame()
  )
}

test_that("MULTI-DEF-01: two indicators keep their own age default (_T and Y0T4)", {
  mock_fetch()
  out <- suppressMessages(fn(indicator = c("NT_ANT_HAZ_NE2", "PT_CHLD_Y0T4_REG"),
                             countries = "ETH", rdm_metadata = FALSE, nometadata = TRUE))
  ind <- out[["indicator"]]
  age <- out[["age"]]
  expect_setequal(unique(ind), c("NT_ANT_HAZ_NE2", "PT_CHLD_Y0T4_REG"))
  expect_equal(sort(age[ind == "NT_ANT_HAZ_NE2"]), c("_T", "_T"))
  expect_equal(age[ind == "PT_CHLD_Y0T4_REG"], "Y0T4")
  expect_equal(nrow(out), 3L)
})

test_that("MULTI-DEF-02: the same rows as each indicator fetched alone", {
  mock_fetch()
  one <- function(code) suppressMessages(fn(indicator = code, countries = "ETH",
                                            rdm_metadata = FALSE, nometadata = TRUE))
  both <- suppressMessages(fn(indicator = c("NT_ANT_HAZ_NE2", "PT_CHLD_Y0T4_REG"),
                              countries = "ETH", rdm_metadata = FALSE, nometadata = TRUE))
  alone <- dplyr::bind_rows(one("NT_ANT_HAZ_NE2"), one("PT_CHLD_Y0T4_REG"))
  key <- function(d) sort(paste(d$indicator, d$age, d$period, d$value))
  expect_equal(key(both), key(alone))
})

test_that("MULTI-DEF-03: unicefData_raw records each indicator's dataflow", {
  mock_fetch()
  raw <- suppressMessages(unicefData_raw(indicator = c("NT_ANT_HAZ_NE2", "PT_CHLD_Y0T4_REG"),
                                         countries = "ETH", verbose = FALSE))
  flows <- attr(raw, "dataflow_by_indicator")
  expect_setequal(names(flows), c("NT_ANT_HAZ_NE2", "PT_CHLD_Y0T4_REG"))
  expect_true(all(nzchar(flows)))
})
