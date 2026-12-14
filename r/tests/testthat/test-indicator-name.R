# #241 (conformance case GET-N05): indicator_name is filled by default from
# the shipped metadata (_unicefdata_indicators.yaml), as in Python. The data
# request serves no label column, so R returned it empty unless
# add_metadata = "indicator_name" asked for it: empty in all 62 conformance
# cases that return the column in the gate run of 10 Dec 2026, where Python
# filled all 62. No network.

fn <- getFromNamespace("unicefData", "unicefData")
fill <- getFromNamespace(".fill_indicator_names", "unicefData")
clean <- getFromNamespace("clean_unicef_data", "unicefData")
shipped_name <- function(code) {
  getFromNamespace(".get_rdm_record", "unicefData")(code)$name
}

served <- list(
  CME_MRY0T4 = dplyr::tibble(
    REF_AREA = "BGD", INDICATOR = "CME_MRY0T4", SEX = "_T",
    TIME_PERIOD = c("2020", "2021"), OBS_VALUE = c("31", "29")
  ),
  NT_ANT_HAZ_NE2 = dplyr::tibble(
    REF_AREA = "BGD", INDICATOR = "NT_ANT_HAZ_NE2", SEX = "_T", AGE = "_T",
    TIME_PERIOD = "2019", OBS_VALUE = "28"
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

get <- function(...) {
  suppressMessages(suppressWarnings(
    fn(countries = "BGD", rdm_metadata = FALSE, nometadata = TRUE, ...)))
}

test_that("IND-NAME-01: filled by default (GET-N05: Under-five mortality rate)", {
  mock_fetch()
  out <- get(indicator = "CME_MRY0T4")
  expect_true("indicator_name" %in% names(out))
  expect_equal(unique(out$indicator_name), "Under-five mortality rate")
})

test_that("IND-NAME-02: each indicator gets its own name", {
  mock_fetch()
  out <- get(indicator = c("CME_MRY0T4", "NT_ANT_HAZ_NE2"))
  for (code in c("CME_MRY0T4", "NT_ANT_HAZ_NE2")) {
    want <- shipped_name(code)
    expect_true(is.character(want) && nzchar(want), info = code)
    expect_equal(unique(out$indicator_name[out$indicator == code]), want, info = code)
  }
})

test_that("IND-NAME-03: simplify = TRUE keeps the filled name", {
  mock_fetch()
  out <- get(indicator = "CME_MRY0T4", simplify = TRUE)
  expect_equal(unique(out$indicator_name), "Under-five mortality rate")
})

test_that("IND-NAME-04: add_metadata = 'indicator_name' still gives the name", {
  mock_fetch()
  out <- get(indicator = "CME_MRY0T4", add_metadata = "indicator_name")
  expect_false(any(is.na(out$indicator_name) | out$indicator_name == ""))
})

test_that("IND-NAME-05: clean_unicef_data fills it (no request)", {
  out <- suppressWarnings(clean(served$CME_MRY0T4))
  expect_equal(unique(out$indicator_name), "Under-five mortality rate")
})

test_that("IND-NAME-06: a code the shipped metadata does not name keeps its value", {
  got <- fill(c("CME_MRY0T4", "NOT_A_CODE_241", "NOT_A_CODE_241", NA),
              c(NA, "Served label", NA, NA))
  expect_equal(got, c("Under-five mortality rate", "Served label", NA, NA))
})
