# Several indicators, one served by no dataflow (#467), and query_status on
# every call (spec query_status_rule, statuses.partial).
#
# The others' rows are returned, the missing one is named in a warning with
# code indicator_not_served and in attr "failed_indicators", and the call's
# status is "partial", with or without diagnose. When no indicator has rows
# and one or more is served by no dataflow, the call is the not-found error
# naming each of them; when every one is served, 0 rows with the last one's
# status. A failed request (not a 404) is an error, whatever the others
# returned. One skipped for a subnational first dataflow has an entry too
# (subnational_required).
#
# The same rules in Python (test_indicator_not_served.py) and Stata (QA
# DET-50); the live case GET-K05 holds the three to it on the API. Offline:
# .fetch_one_flow is mocked.

fn <- getFromNamespace("unicefData", "unicefData")

.ns_rows <- function(ind) {
  dplyr::tibble(REF_AREA = "BGD", INDICATOR = ind, SEX = "_T",
                TIME_PERIOD = c("2019", "2020"), OBS_VALUE = c("30", "29"))
}

# CME_MRY0T4 and CME_MRM0 served; CME_NOT_AN_INDICATOR* answered 404;
# NT_ANT_HAZ_NE2 served, not for the country; CME_MRY1T4 a server error.
# served_by: a dataflow -> the codes it serves (several-dataflow case)
.ns_mock <- function(served_by = NULL) {
  function(indicator, dataflow, ...) {
    if (!is.null(served_by)) {
      if (indicator %in% served_by[[dataflow]]) return(list(status = "ok", df = .ns_rows(indicator)))
      return(list(status = "not_found", df = NULL))
    }
    if (indicator %in% c("CME_MRY0T4", "CME_MRM0")) return(list(status = "ok", df = .ns_rows(indicator)))
    if (indicator == "NT_ANT_HAZ_NE2") {
      empty <- .ns_rows(indicator)[0, ]
      attr(empty, "query_status") <- "country_not_found"
      return(list(status = "ok", df = empty))
    }
    if (indicator == "CME_MRY1T4") stop("HTTP 503: the server failed the request")
    list(status = "not_found", df = NULL)
  }
}

.ns_get <- function(ind, ...) {
  said <- character(0)
  out <- withCallingHandlers(
    suppressMessages(fn(indicator = ind, countries = "BGD", rdm_metadata = FALSE,
                        nometadata = TRUE, ...)),
    warning = function(w) {
      said <<- c(said, conditionMessage(w))
      invokeRestart("muffleWarning")
    })
  list(out = out, said = said)
}

test_that("NS-01: one of two not served keeps the others' rows, partial, warned", {
  testthat::local_mocked_bindings(.fetch_one_flow = .ns_mock(), .package = "unicefData")
  for (diag in c(FALSE, TRUE)) {
    got <- .ns_get(c("CME_NOT_AN_INDICATOR", "CME_MRY0T4"), diagnose = diag)
    out <- got$out
    expect_equal(unique(out$indicator), "CME_MRY0T4")
    expect_equal(nrow(out), 2L)
    expect_identical(attr(out, "query_status"), "partial")
    failed <- attr(out, "failed_indicators")
    expect_identical(names(failed), "CME_NOT_AN_INDICATOR")
    entry <- failed[["CME_NOT_AN_INDICATOR"]]
    expect_identical(entry$query_status, "indicator_not_served")
    expect_match(entry$message, "^CME_NOT_AN_INDICATOR: served by no dataflow \\(tried: CME")
    expect_match(entry$message, "; the other indicators are returned$")
    w <- attr(out, "warnings")
    expect_identical(w$code[1], "indicator_not_served")
    expect_identical(w$message[1], entry$message)
    expect_match(w$hint[1], "CME_SUBNATIONAL", fixed = TRUE)  # not tried
    expect_equal(sum(got$said == entry$message), 1L)
    expect_identical(attr(out, "message"),
                     "no rows for CME_NOT_AN_INDICATOR (failed_indicators gives each one's status)")
  }
})

test_that("NS-02: every indicator not served is the error naming each", {
  testthat::local_mocked_bindings(.fetch_one_flow = .ns_mock(), .package = "unicefData")
  err <- expect_error(.ns_get(c("CME_NOT_AN_INDICATOR", "CME_NOT_AN_INDICATOR_2")),
                      class = "unicef_not_found")
  expect_match(conditionMessage(err),
               "^Not Found \\(404\\): no dataflow serves CME_NOT_AN_INDICATOR, CME_NOT_AN_INDICATOR_2\\.")
  expect_match(conditionMessage(err), "Tried dataflows:", fixed = TRUE)
  expect_identical(err$indicator, c("CME_NOT_AN_INDICATOR", "CME_NOT_AN_INDICATOR_2"))
})

test_that("NS-03: no rows, a country miss and one not served, is the error (DL-24 d)", {
  testthat::local_mocked_bindings(.fetch_one_flow = .ns_mock(), .package = "unicefData")
  said <- character(0)
  err <- expect_error(withCallingHandlers(
    suppressMessages(fn(indicator = c("NT_ANT_HAZ_NE2", "CME_NOT_AN_INDICATOR"),
                        countries = "BGD", rdm_metadata = FALSE, nometadata = TRUE)),
    warning = function(w) {
      said <<- c(said, conditionMessage(w))
      invokeRestart("muffleWarning")
    }), class = "unicef_not_found")
  expect_match(conditionMessage(err), "no dataflow serves CME_NOT_AN_INDICATOR.", fixed = TRUE)
  expect_identical(err$indicator, "CME_NOT_AN_INDICATOR")
  # the served one's reason was said, as in Python and Stata
  expect_true(any(grepl("NT_ANT_HAZ_NE2: no data for BGD in any year", said, fixed = TRUE)))
})

test_that("NS-04: no rows, every one served: 0 rows and the last one's status", {
  testthat::local_mocked_bindings(.fetch_one_flow = .ns_mock(), .package = "unicefData")
  out <- .ns_get(c("NT_ANT_HAZ_NE2", "NT_ANT_HAZ_NE2"))$out
  expect_equal(nrow(out), 0L)
  expect_identical(attr(out, "query_status"), "country_not_found")
})

test_that("NS-05: a country miss beside rows is partial, on every call", {
  testthat::local_mocked_bindings(.fetch_one_flow = .ns_mock(), .package = "unicefData")
  out <- .ns_get(c("NT_ANT_HAZ_NE2", "CME_MRY0T4"))$out
  expect_equal(unique(out$indicator), "CME_MRY0T4")
  expect_identical(attr(out, "query_status"), "partial")
  expect_identical(attr(out, "failed_indicators")[["NT_ANT_HAZ_NE2"]]$query_status,
                   "country_not_found")
  expect_false("indicator_not_served" %in% attr(out, "warnings")$code)
})

test_that("NS-06: a failed request is an error, whatever the others returned", {
  testthat::local_mocked_bindings(.fetch_one_flow = .ns_mock(), .package = "unicefData")
  expect_error(.ns_get(c("CME_MRY0T4", "CME_MRY1T4")), "HTTP 503")
})

test_that("NS-07: a subnational skip beside rows has its own entry", {
  testthat::local_mocked_bindings(.fetch_one_flow = .ns_mock(), .package = "unicefData")
  out <- .ns_get(c("ED_FLS_NUM_GAP_SEX", "CME_MRY0T4"))$out
  expect_equal(unique(out$indicator), "CME_MRY0T4")
  expect_identical(attr(out, "query_status"), "partial")
  entry <- attr(out, "failed_indicators")[["ED_FLS_NUM_GAP_SEX"]]
  expect_identical(entry$query_status, "subnational_required")
  expect_identical(entry$message, paste0("Skipping ED_FLS_NUM_GAP_SEX: subnational dataflow ",
                                         "EDUCATION_FLS_SUBNATIONAL requires subnational = TRUE"))
  w <- attr(out, "warnings")
  expect_identical(w$code[1], "subnational_required")
  expect_identical(w$hint[1], "add subnational = TRUE to fetch EDUCATION_FLS_SUBNATIONAL")
})

test_that("NS-08: ok on every call, without diagnose", {
  testthat::local_mocked_bindings(.fetch_one_flow = .ns_mock(), .package = "unicefData")
  for (ind in list("CME_MRY0T4", c("CME_MRY0T4", "CME_MRM0"))) {
    out <- .ns_get(ind)$out
    expect_gt(nrow(out), 0L)
    expect_identical(attr(out, "query_status"), "ok")
    expect_null(attr(out, "failed_indicators"))
    expect_null(attr(out, "message"))
  }
})

test_that("NS-09: partial survives the wide formats and raw", {
  testthat::local_mocked_bindings(.fetch_one_flow = .ns_mock(), .package = "unicefData")
  for (args in list(list(format = "wide"), list(format = "wide_indicators"), list(raw = TRUE))) {
    out <- do.call(.ns_get, c(list(c("CME_NOT_AN_INDICATOR", "CME_MRY0T4")), args))$out
    expect_identical(attr(out, "query_status"), "partial")
    expect_identical(names(attr(out, "failed_indicators")), "CME_NOT_AN_INDICATOR")
  }
})

test_that("NS-10: several dataflows judge 'not served' after every one", {
  served_by <- list(CME = "CME_MRY0T4", NUTRITION = "NT_ANT_HAZ_NE2")
  testthat::local_mocked_bindings(.fetch_one_flow = .ns_mock(served_by), .package = "unicefData")
  got <- .ns_get(c("CME_MRY0T4", "NT_ANT_HAZ_NE2"), dataflow = c("CME", "NUTRITION"),
                 fallback_dataflows = FALSE)
  expect_setequal(unique(got$out$indicator), c("CME_MRY0T4", "NT_ANT_HAZ_NE2"))
  expect_identical(attr(got$out, "query_status"), "ok")
  expect_false(any(grepl("served by no dataflow", got$said, fixed = TRUE)))

  got <- .ns_get(c("CME_MRY0T4", "NT_ANT_HAZ_NE2", "CME_NOT_AN_INDICATOR"),
                 dataflow = c("CME", "NUTRITION"), fallback_dataflows = FALSE)
  expect_identical(attr(got$out, "query_status"), "partial")
  expect_identical(names(attr(got$out, "failed_indicators")), "CME_NOT_AN_INDICATOR")
  expect_equal(sum(grepl("^CME_NOT_AN_INDICATOR: served by no dataflow \\(tried: CME, NUTRITION\\)",
                         got$said)), 1L)
})

test_that("NS-11: an empty answer with no other reason is no_data", {
  testthat::local_mocked_bindings(
    .fetch_one_flow = function(indicator, dataflow, ...) list(status = "ok", df = data.frame()),
    .package = "unicefData")
  out <- .ns_get("CME_MRY0T4", year = 2020)$out
  expect_equal(nrow(out), 0L)
  expect_identical(attr(out, "query_status"), "no_data")
  expect_identical(attr(out, "message"),
                   "CME_MRY0T4: the request returned no data; diagnose tells why")
})

test_that("NS-12: one indicator not served is still the error", {
  testthat::local_mocked_bindings(.fetch_one_flow = .ns_mock(), .package = "unicefData")
  err <- expect_error(.ns_get("CME_NOT_AN_INDICATOR"), class = "unicef_not_found")
  expect_match(conditionMessage(err), "not found in any dataflow", fixed = TRUE)
})
