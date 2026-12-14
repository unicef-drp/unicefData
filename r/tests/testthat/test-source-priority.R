# =============================================================================
# circa, latest and mrv prefer the source with data_source_priority 1 (#480)
# =============================================================================
# NUTRITION marks with 0 a second survey in the same calendar year that the
# custodian does not prefer; each such year has exactly one 1. latest took the
# later month: PAK NT_BF_CBF_12_15 gave NNS 2018-09 (68.4, priority 0), not
# DHS 2018-02 (69.6, priority 1). Now, with circa, latest or mrv, in a series
# and calendar year where a priority 1 row has a value, the priority 0 rows
# are set aside before the choice, and source_priority_used names them where
# that year is chosen. Without these options every row is returned; a year
# with no 1 is left alone. Python twin: tests/test_source_priority.py; Stata:
# QA DET-49. No network.
# =============================================================================

fn <- getFromNamespace("unicefData", "unicefData")

nut <- function(time, value, source, priority) dplyr::tibble(
  REF_AREA = "PAK", INDICATOR = "NT_BF_CBF_12_15", SEX = "_T", AGE = "_T",
  WEALTH_QUINTILE = "_T", RESIDENCE = "_T", MATERNAL_EDU_LVL = "_T", HEAD_OF_HOUSE = "_T",
  TIME_PERIOD = time, OBS_VALUE = value, UNIT_MEASURE = "PCNT", DATA_SOURCE = source,
  DATA_SOURCE_PRIORITY = priority, OBS_STATUS = "A")
PAK <- nut(c("2018-02", "2018-09", "2013-01"), c("69.6", "68.4", "70.1"),
           c("Pakistan DHS 2017-18", "Pakistan NNS 2018", "Pakistan DHS 2012-13"), c("1", "0", "1"))
MSG <- paste0("NT_BF_CBF_12_15: a source with data_source_priority 1 was used over another ",
              "in the same year for 1 of 1 countries")
HINT <- "PAK 2018: Pakistan NNS 2018 -> Pakistan DHS 2017-18"

run <- function(served, ..., countries = "PAK") {
  testthat::local_mocked_bindings(
    unicefData_raw = function(...) { d <- served; attr(d, "dataflow") <- "NUTRITION"; d },
    .package = "unicefData")
  said <- character(0)
  out <- withCallingHandlers(
    suppressMessages(fn(indicator = "NT_BF_CBF_12_15", countries = countries, ...,
                        rdm_metadata = FALSE, nometadata = TRUE)),
    warning = function(c) {
      said <<- c(said, conditionMessage(c)); invokeRestart("muffleWarning")
    })
  list(out = out, said = grep("data_source_priority 1", said, value = TRUE),
       w = attr(out, "warnings"))
}

test_that("SPRI-01: latest and mrv take the preferred source", {
  for (opt in list(list(latest = TRUE), list(mrv = 1))) {
    r <- do.call(run, c(list(PAK), opt))
    expect_equal(r$out$value, 69.6)
    expect_equal(r$out$data_source, "Pakistan DHS 2017-18")
    expect_equal(r$said, MSG)
    w <- r$w[r$w$code == "source_priority_used", , drop = FALSE]
    rownames(w) <- NULL
    expect_equal(w, data.frame(code = "source_priority_used", message = MSG, hint = HINT,
                               stringsAsFactors = FALSE))
  }
})

test_that("SPRI-02: circa takes the preferred source", {
  # 2019: NNS 2018-09 is nearer than DHS 2018-02; the year is 2018 either way
  r <- run(PAK, year = 2019, circa = TRUE)
  expect_equal(r$out$value, 69.6)
  expect_equal(r$said, MSG)
  expect_equal(r$w$code, c("circa_year_used", "source_priority_used"))
})

test_that("SPRI-03: mrv = 2 keeps both years, the preferred one in 2018", {
  r <- run(PAK, mrv = 2)
  expect_equal(sort(r$out$value), c(69.6, 70.1))
  expect_equal(r$said, MSG)
})

test_that("SPRI-04: without these options every row", {
  r <- run(PAK)
  expect_equal(sort(r$out$value), c(68.4, 69.6, 70.1))
  expect_length(r$said, 0)
  expect_false("source_priority_used" %in% r$w$code)
})

test_that("SPRI-05: a year not chosen is not said", {
  served <- dplyr::bind_rows(PAK, nut("2021", "66.0", "Pakistan MICS 2021", "1"))
  r <- run(served, latest = TRUE)
  expect_equal(r$out$value, 66.0)
  expect_length(r$said, 0)
})

test_that("SPRI-06: a year with no priority 1 is left alone", {
  r <- run(nut(c("2018-02", "2018-09"), c("69.6", "68.4"),
               c("Pakistan DHS 2017-18", "Pakistan NNS 2018"), c("0", "0")), latest = TRUE)
  expect_equal(r$out$value, 68.4)
  expect_length(r$said, 0)
})

test_that("SPRI-07: a preferred row with no value does not set the other aside", {
  r <- run(nut(c("2018-02", "2018-09"), c("", "68.4"),
               c("Pakistan DHS 2017-18", "Pakistan NNS 2018"), c("1", "0")), latest = TRUE)
  expect_equal(r$out$value, 68.4)
  expect_length(r$said, 0)
})

test_that("SPRI-08: a disaggregated series and two countries", {
  # sex F in PAK 2018 is its own series: its MICS row is not "used over" NNS,
  # so the hint names DHS alone; BGD has one survey: 1 of 2 countries (review
  # of #484; as Python and Stata DET-49 "sex")
  f <- nut("2018-05", "71.0", "Pakistan MICS 2018", "1")
  f$SEX <- "F"
  bgd <- nut("2019", "60.0", "Bangladesh MICS 2019", "1")
  bgd$REF_AREA <- "BGD"
  r <- run(dplyr::bind_rows(PAK, f, bgd), latest = TRUE, sex = "ALL", countries = c("PAK", "BGD"))
  expect_equal(sort(r$out$value), c(60.0, 69.6, 71.0))
  msg <- sub("1 of 1", "1 of 2", MSG, fixed = TRUE)
  expect_equal(r$said, msg)
  w <- r$w[r$w$code == "source_priority_used", , drop = FALSE]
  rownames(w) <- NULL
  expect_equal(w, data.frame(code = "source_priority_used", message = msg, hint = HINT,
                             stringsAsFactors = FALSE))
})

# The preferred survey is the later one of 2018: the plain choice took it too
LATER <- nut(c("2018-09", "2018-02", "2013-01"), c("69.6", "68.4", "70.1"),
             c("Pakistan DHS 2017-18", "Pakistan NNS 2018", "Pakistan DHS 2012-13"), c("1", "0", "1"))

test_that("SPRI-09: said only where the preference changed the rows returned", {
  # Not said where the plain choice was the preferred row: in NUTRITION 26 of
  # 28 warnings were of this kind. Said where an earlier survey set aside
  # would have been returned: mrv = 3 as well, circa 2017 as the nearer (as
  # Python and Stata DET-49 "plat" ... "pcirca17")
  for (opt in list(list(latest = TRUE), list(mrv = 1), list(year = 2019, circa = TRUE))) {
    r <- do.call(run, c(list(LATER), opt))
    expect_equal(r$out$value, 69.6)
    expect_equal(r$said, character(0))
    expect_false("source_priority_used" %in% r$w$code)
  }
  for (opt in list(list(mrv = 3), list(year = 2017, circa = TRUE))) {
    r <- do.call(run, c(list(LATER), opt))
    expect_false(68.4 %in% r$out$value)
    expect_true(69.6 %in% r$out$value)
    expect_equal(r$said, MSG)
    w <- r$w[r$w$code == "source_priority_used", , drop = FALSE]
    rownames(w) <- NULL
    expect_equal(w, data.frame(code = "source_priority_used", message = MSG, hint = HINT,
                               stringsAsFactors = FALSE))
  }
})
