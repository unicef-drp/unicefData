# =============================================================================
# data_source_priority is returned when the dataflow serves it (#480)
# =============================================================================
# DATA_SOURCE_PRIORITY is an attribute of MNCH, NUTRITION and CAUSE_OF_DEATH;
# in NUTRITION a 0 marks a second survey in the same calendar year that the
# custodian does not prefer. It was dropped from the default output. Now it
# comes right after data_source, as text, as in Python
# (tests/test_data_source_priority.py) and Stata (QA DET-48); a dataflow that
# does not serve it gets no such column. No network.
# =============================================================================

fn <- getFromNamespace("unicefData", "unicefData")

run <- function(served, flow, indicator, country) {
  testthat::local_mocked_bindings(
    unicefData_raw = function(...) { d <- served; attr(d, "dataflow") <- flow; d },
    .package = "unicefData")
  suppressWarnings(suppressMessages(
    fn(indicator = indicator, countries = country, rdm_metadata = FALSE, nometadata = TRUE)))
}

test_that("DSPR-01: returned after data_source, as text", {
  served <- dplyr::tibble(
    REF_AREA = "PAK", INDICATOR = "NT_BF_CBF_12_15", SEX = "_T", AGE = "_T",
    WEALTH_QUINTILE = "_T", RESIDENCE = "_T", MATERNAL_EDU_LVL = "_T", HEAD_OF_HOUSE = "_T",
    TIME_PERIOD = c("2018-02", "2018-09", "2013-01"), OBS_VALUE = c("69.6", "68.4", "70.1"),
    UNIT_MEASURE = "PCNT", DATA_SOURCE = c("Pakistan DHS 2017-18", "Pakistan NNS 2018", "Pakistan DHS 2012-13"),
    DATA_SOURCE_PRIORITY = c("1", "0", "1"), OBS_STATUS = "A")
  out <- run(served, "NUTRITION", "NT_BF_CBF_12_15", "PAK")
  nm <- names(out)
  expect_equal(nm[match("data_source", nm) + 1L], "data_source_priority")
  expect_type(out$data_source_priority, "character")
  got <- out[order(out$period), ]
  expect_equal(unname(round(got$period, 3)), c(2013.083, 2018.167, 2018.75))
  expect_equal(got$data_source_priority, c("1", "1", "0"))
})

test_that("DSPR-02: absent when the dataflow does not serve it", {
  served <- dplyr::tibble(REF_AREA = "BGD", INDICATOR = "CME_MRY0T4", SEX = "_T",
                          TIME_PERIOD = "2020", OBS_VALUE = "29.1",
                          UNIT_MEASURE = "D_PER_1000_B", DATA_SOURCE = "UN IGME 2024")
  out <- run(served, "CME", "CME_MRY0T4", "BGD")
  expect_true("data_source" %in% names(out))
  expect_false("data_source_priority" %in% names(out))
})

test_that("DSPR-03: text also when read from the served CSV (one and two indicators)", {
  # Mocked at the HTTP text, so readr's type guessing runs: it read 1/0 as
  # numbers (review of #481). Python and Stata return text.
  csv <- paste0(
    "REF_AREA,INDICATOR,SEX,AGE,WEALTH_QUINTILE,RESIDENCE,MATERNAL_EDU_LVL,HEAD_OF_HOUSE,",
    "TIME_PERIOD,OBS_VALUE,UNIT_MEASURE,DATA_SOURCE,DATA_SOURCE_PRIORITY,OBS_STATUS\n",
    "PAK,NT_BF_CBF_12_15,_T,_T,_T,_T,_T,_T,2018-02,69.6,PCNT,Pakistan DHS 2017-18,1,A\n",
    "PAK,NT_BF_CBF_12_15,_T,_T,_T,_T,_T,_T,2018-09,68.4,PCNT,Pakistan NNS 2018,0,A\n",
    "PAK,NT_BF_EXBF,_T,_T,_T,_T,_T,_T,2018-02,47.5,PCNT,Pakistan DHS 2017-18,1,A\n")
  testthat::local_mocked_bindings(fetch_sdmx_text = function(...) csv, .package = "unicefData")
  for (ind in list("NT_BF_CBF_12_15", c("NT_BF_CBF_12_15", "NT_BF_EXBF"))) {
    out <- suppressWarnings(suppressMessages(
      fn(indicator = ind, countries = "PAK", rdm_metadata = FALSE, nometadata = TRUE)))
    expect_type(out$data_source_priority, "character")
    expect_setequal(unique(out$data_source_priority), c("1", "0"))
  }
})
