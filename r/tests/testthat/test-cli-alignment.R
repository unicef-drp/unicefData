# 3.0.0: the same answer from R, Python and Stata on the error and edge paths.
#
# - An indicator no dataflow serves is an error of class unicef_not_found
#   (Python: SDMXNotFoundError; Stata: r(677)). It was a warning and an empty
#   tibble.
# - An indicator served, but not for the requested countries: 0 rows with
#   attr "query_status" = "country_not_found" and a warning; "country_unknown"
#   when none of the codes is in the shipped country list. An unknown code
#   among known ones is named in a warning and still requested. Codes match
#   in any case ("bgd").
# - A selection that matches nothing: "filtered_to_empty", also with raw.
# - raw = TRUE applies no default, but the countries and the caller's own
#   selections apply (a selection used to bring every default with it).
# - Exact duplicate rows are dropped with a warning; keep_duplicates = TRUE
#   keeps them (they were kept, and ignore_duplicates had no effect).
# - quiet = TRUE silences every message() of the call.
# - Years with no data: the API answers 404; R fetches again without the
#   years and returns 0 rows marked year_not_found / year_beyond_range, as
#   Python does. Only an indicator no dataflow serves is unicef_not_found.
#   A fallback dataflow that has the years is still tried; the empty frame
#   comes back only if none has them.
#
# Python: test_cli_alignment.py; Stata: QA DL-19 and DL-20. No network.

fn <- getFromNamespace("unicefData", "unicefData")

stub <- dplyr::tibble(
  REF_AREA        = c("BGD", "BGD", "BGD", "BGD", "BGD", "IND"),
  INDICATOR       = "CME_MRY0T4",
  SEX             = c("_T", "F", "M", "_T", "_T", "_T"),
  WEALTH_QUINTILE = c("_T", "_T", "_T", "Q1", "Q5", "_T"),
  TIME_PERIOD     = "2020",
  OBS_VALUE       = c("30", "28", "32", "40", "20", "31")
)

# unicefData_raw() as it behaves: countries filtered after the download, and
# country_not_found when none of them is served.
fake_raw <- function(data) {
  function(indicator = NULL, dataflow = NULL, countries = NULL, ...) {
    d <- data
    if (!is.null(countries)) {
      d <- d[d$REF_AREA %in% countries, , drop = FALSE]
      if (nrow(d) == 0) attr(d, "query_status") <- "country_not_found"
    }
    attr(d, "dataflow") <- "CME"
    d
  }
}

get <- function(..., countries = "BGD", data = stub) {
  testthat::local_mocked_bindings(unicefData_raw = fake_raw(data), .package = "unicefData")
  suppressMessages(fn(indicator = "CME_MRY0T4", countries = countries, rdm_metadata = FALSE,
                      nometadata = TRUE, ...))
}

test_that("ALIGN-01: an indicator no dataflow serves is an error of class unicef_not_found", {
  testthat::local_mocked_bindings(
    .fetch_one_flow = function(...) list(status = "not_found", df = NULL),
    .package = "unicefData"
  )
  err <- expect_error(
    suppressMessages(unicefData_raw(indicator = "XXXXX_INVALID", dataflow = "GLOBAL_DATAFLOW")),
    class = "unicef_not_found"
  )
  expect_equal(err$indicator, "XXXXX_INVALID")
  expect_true("GLOBAL_DATAFLOW" %in% err$tried_dataflows)
})

test_that("ALIGN-02: a country with no data gives 0 rows, country_not_found and a warning", {
  # TUV is in the shipped country list; the stub serves BGD and IND only.
  expect_warning(df <- get(countries = "TUV"), "no data for TUV in any year")
  expect_equal(nrow(df), 0L)
  expect_equal(attr(df, "query_status"), "country_not_found")
})

test_that("ALIGN-03: a selection that matches nothing is filtered_to_empty", {
  df <- suppressWarnings(get(wealth = "Q9"))
  expect_equal(nrow(df), 0L)
  expect_equal(attr(df, "query_status"), "filtered_to_empty")
})

test_that("ALIGN-04: raw keeps the countries and applies no default", {
  df <- get(raw = TRUE)
  expect_equal(nrow(df), 5L)
  # the served names, as in Python and Stata; no country column
  expect_true(all(c("REF_AREA", "INDICATOR", "TIME_PERIOD", "OBS_VALUE") %in% names(df)))
  expect_false(any(c("iso3", "period", "value", "country") %in% names(df)))
  expect_setequal(unique(df$REF_AREA), "BGD")
  expect_setequal(unique(df$SEX), c("_T", "F", "M"))
  expect_setequal(unique(df$WEALTH_QUINTILE), c("_T", "Q1", "Q5"))
})

test_that("ALIGN-05: raw applies the selections the caller made, sex = '_T' included", {
  expect_equal(get(raw = TRUE, wealth = "Q1")$WEALTH_QUINTILE, "Q1")
  df <- get(raw = TRUE, sex = "_T")
  expect_equal(nrow(df), 3L)
  expect_setequal(unique(df$SEX), "_T")
  df <- suppressWarnings(get(raw = TRUE, wealth = "Q9"))
  expect_equal(nrow(df), 0L)
  expect_equal(attr(df, "query_status"), "filtered_to_empty")
})

dup <- rbind(stub[1, ], stub)

test_that("ALIGN-06: exact duplicates are dropped with a warning; keep_duplicates keeps them", {
  expect_warning(df <- get(sex = "ALL", wealth = "ALL", data = dup), "Dropped 1 exact duplicate")
  expect_equal(nrow(df), 5L)
  expect_no_warning(df <- get(sex = "ALL", wealth = "ALL", data = dup, keep_duplicates = TRUE))
  expect_equal(nrow(df), 6L)
})

test_that("ALIGN-07: quiet = TRUE silences the messages, not the warnings", {
  testthat::local_mocked_bindings(unicefData_raw = fake_raw(dup), .package = "unicefData")
  msgs <- character(0)
  warns <- character(0)
  withCallingHandlers(
    fn(indicator = "CME_MRY0T4", countries = "BGD", rdm_metadata = FALSE, wealth = "ALL",
       quiet = TRUE),
    message = function(m) { msgs <<- c(msgs, conditionMessage(m)); invokeRestart("muffleMessage") },
    warning = function(w) { warns <<- c(warns, conditionMessage(w)); invokeRestart("muffleWarning") }
  )
  expect_length(msgs, 0L)
  expect_true(any(grepl("exact duplicate", warns)))
  # Without quiet the same call prints the defaults note.
  msgs <- character(0)
  suppressWarnings(withCallingHandlers(
    fn(indicator = "CME_MRY0T4", countries = "BGD", rdm_metadata = FALSE, wealth = "ALL"),
    message = function(m) { msgs <<- c(msgs, conditionMessage(m)); invokeRestart("muffleMessage") }
  ))
  expect_true(any(grepl("defaults applied", msgs)))
})

collect_warnings <- function(expr) {
  ws <- character(0)
  val <- withCallingHandlers(expr, warning = function(w) {
    ws <<- c(ws, conditionMessage(w)); invokeRestart("muffleWarning")
  })
  list(value = val, warnings = ws)
}

test_that("ALIGN-08: an unknown country code gives country_unknown and one warning", {
  r <- collect_warnings(get(countries = "ZZZ"))
  expect_equal(nrow(r$value), 0L)
  expect_equal(attr(r$value, "query_status"), "country_unknown")
  expect_equal(sum(grepl("not in the country list shipped with unicefData", r$warnings)), 1L)
})

test_that("ALIGN-09: an unknown code among known ones is named and still requested", {
  r <- collect_warnings(get(countries = c("BGD", "ZZZ")))
  expect_gt(nrow(r$value), 0L)
  expect_true(all(r$value$iso3 == "BGD"))
  expect_true(any(grepl("(CL_COUNTRY): ZZZ", r$warnings, fixed = TRUE)))
})

test_that("ALIGN-10: country codes match in any case, against the shipped list and the data", {
  unknown <- getFromNamespace(".unknown_area_codes", "unicefData")
  expect_equal(unknown(c("bgd", "UNSDG_OCEANIAEXAUSNZL", "zzz")), "zzz")
  # WB_MI and UNDEV_054 are only in the shipped region list (CL_WORLD_REGIONS)
  expect_length(unknown(c("WB_MI", "UNDEV_054")), 0L)
  csv <- paste0("REF_AREA,INDICATOR,SEX,TIME_PERIOD,OBS_VALUE\n",
                "BGD,CME_MRY0T4,_T,2020,30\nIND,CME_MRY0T4,_T,2020,31\n",
                "UNSDG_OCEANIAexAUSNZL,CME_MRY0T4,_T,2020,20\n")
  testthat::local_mocked_bindings(fetch_sdmx_text = function(...) csv, .package = "unicefData")
  one <- getFromNamespace(".fetch_one_flow", "unicefData")
  out <- one("CME_MRY0T4", "CME", countries = c("bgd", "unsdg_oceaniaexausnzl"), verbose = FALSE)
  expect_setequal(out$df$REF_AREA, c("BGD", "UNSDG_OCEANIAexAUSNZL"))
})

test_that("ALIGN-11: years with no data are not 'not found': R retries without them, as Python does", {
  # The API answers 404 when the years match nothing, for an indicator it
  # has. The mock does the same: 404 with a year filter, data without one.
  served <- dplyr::tibble(REF_AREA = "BGD", INDICATOR = "CME_MRY0T4",
                          TIME_PERIOD = c("2015", "2020"), OBS_VALUE = c("40", "30"))
  testthat::local_mocked_bindings(
    .fetch_one_flow = function(indicator, dataflow, countries = NULL,
                               start_year_str = NULL, end_year_str = NULL, ...) {
      if (!is.null(start_year_str) || !is.null(end_year_str))
        return(list(status = "not_found", df = NULL))
      list(status = "ok", df = served)
    },
    .package = "unicefData"
  )
  raw <- function(...) suppressMessages(unicefData_raw(indicator = "CME_MRY0T4",
                                                       dataflow = "CME", verbose = FALSE, ...))
  hit <- raw(start_year = 2020, end_year = 2020)
  expect_equal(hit$TIME_PERIOD, "2020")
  gap <- raw(start_year = 2017, end_year = 2017)
  expect_equal(nrow(gap), 0L)
  expect_equal(attr(gap, "query_status"), "year_not_found")
  beyond <- raw(start_year = 2035, end_year = 2035)
  expect_equal(nrow(beyond), 0L)
  expect_equal(attr(beyond, "query_status"), "year_beyond_range")
  expect_equal(attr(beyond, "nearest_year"), 2020L)
  expect_equal(attr(beyond, "available_years"), c(2015L, 2020L))
})

test_that("ALIGN-13: years missing in the first dataflow: a fallback that has them is still tried", {
  # The first dataflow has the indicator but only 2015; the fallback has
  # 2020. A request for 2020 returns the fallback's row, not an empty frame
  # from the first dataflow (Copilot, #201). The note is printed only when
  # the empty frame is what comes back.
  testthat::local_mocked_bindings(
    .resolve_dataflows = function(...) c("CME", "GLOBAL_DATAFLOW"),
    .fetch_one_flow = function(indicator, dataflow, countries = NULL,
                               start_year_str = NULL, end_year_str = NULL, ...) {
      yrs <- if (identical(dataflow, "CME")) "2015" else "2020"
      df <- dplyr::tibble(REF_AREA = "BGD", INDICATOR = "CME_MRY0T4",
                          TIME_PERIOD = yrs, OBS_VALUE = "1")
      want <- c(start_year_str, end_year_str)
      if (length(want) > 0 && !any(yrs %in% want))
        return(list(status = "not_found", df = NULL))
      list(status = "ok", df = df)
    },
    .package = "unicefData"
  )
  raw <- function(...) unicefData_raw(indicator = "CME_MRY0T4", dataflow = "CME",
                                      verbose = FALSE, ...)
  expect_no_message(hit <- raw(start_year = 2020, end_year = 2020))
  expect_equal(hit$TIME_PERIOD, "2020")
  expect_equal(attr(hit, "dataflow"), "GLOBAL_DATAFLOW")
  expect_warning(miss <- raw(start_year = 2035, end_year = 2035), "outside the years with data")
  expect_equal(nrow(miss), 0L)
  expect_equal(attr(miss, "query_status"), "year_beyond_range")
  expect_equal(attr(miss, "dataflow"), "CME")
})

test_that("ALIGN-14: rows in the years only for other countries: a fallback that has the years is still tried", {
  # The first dataflow answers the year with other countries' rows only;
  # without the years it has BGD in 2015. The fallback has BGD in 2020.
  # (#203 review: the year miss returned before the fallbacks.)
  testthat::local_mocked_bindings(
    .resolve_dataflows = function(...) c("CME", "GLOBAL_DATAFLOW"),
    .fetch_one_flow = function(indicator, dataflow, countries = NULL,
                               start_year_str = NULL, end_year_str = NULL, ...) {
      with_years <- length(c(start_year_str, end_year_str)) > 0
      if (identical(dataflow, "CME") && with_years) {
        df <- dplyr::tibble(REF_AREA = character(0), INDICATOR = character(0),
                            TIME_PERIOD = character(0), OBS_VALUE = character(0))
        attr(df, "query_status") <- "country_not_found"
        return(list(status = "ok", df = df))
      }
      yrs <- if (identical(dataflow, "CME")) "2015" else "2020"
      list(status = "ok", df = dplyr::tibble(REF_AREA = "BGD", INDICATOR = "CME_MRY0T4",
                                             TIME_PERIOD = yrs, OBS_VALUE = "1"))
    },
    .package = "unicefData"
  )
  hit <- unicefData_raw(indicator = "CME_MRY0T4", dataflow = "CME", countries = "BGD",
                        start_year = 2020, end_year = 2020, verbose = FALSE)
  expect_equal(hit$TIME_PERIOD, "2020")
  expect_equal(attr(hit, "dataflow"), "GLOBAL_DATAFLOW")
})

test_that("ALIGN-15: a failed retry without the years is an error, not 'no data in any year'", {
  testthat::local_mocked_bindings(
    .fetch_one_flow = function(indicator, dataflow, countries = NULL,
                               start_year_str = NULL, end_year_str = NULL, ...) {
      if (length(c(start_year_str, end_year_str)) == 0) stop("HTTP 500")
      df <- dplyr::tibble(REF_AREA = character(0), INDICATOR = character(0),
                          TIME_PERIOD = character(0), OBS_VALUE = character(0))
      attr(df, "query_status") <- "country_not_found"
      list(status = "ok", df = df)
    },
    .package = "unicefData"
  )
  expect_error(unicefData_raw(indicator = "CME_MRY0T4", dataflow = "CME", countries = "BGD",
                              start_year = 2020, end_year = 2020, verbose = FALSE),
               "HTTP 500")
})

test_that("ALIGN-12: with years, an indicator no dataflow serves is still unicef_not_found", {
  testthat::local_mocked_bindings(
    .fetch_one_flow = function(...) list(status = "not_found", df = NULL),
    .package = "unicefData"
  )
  expect_error(
    suppressMessages(unicefData_raw(indicator = "XXXXX_INVALID", dataflow = "GLOBAL_DATAFLOW",
                                    start_year = 2020, end_year = 2020, verbose = FALSE)),
    class = "unicef_not_found"
  )
})
