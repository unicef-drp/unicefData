# Subnational dataflows are restricted by default (spec `resolver.subnational`).
#
# The same rule in Python (test_subnational.py) and Stata (QA DET-14, DET-39);
# the live cases GET-K02 and GET-K03 hold the three to it on the API. Offline:
# .fetch_one_flow is mocked, and a request that should not be sent fails.

.no_request <- function(indicator, dataflow, ...) {
  stop(sprintf("a request was sent: %s", dataflow))
}

.serves <- function(env) {
  function(indicator, dataflow, ...) {
    env$tried <- c(env$tried, dataflow)
    list(status = "ok",
         df = dplyr::tibble(INDICATOR = indicator[1], REF_AREA = "BGD",
                            TIME_PERIOD = "2020", OBS_VALUE = 1))
  }
}

.not_found <- function(env) {
  function(indicator, dataflow, ...) {
    env$tried <- c(env$tried, dataflow)
    list(status = "not_found", df = NULL)
  }
}

test_that("SUBNAT-PAT: the patterns match the spec's, in upper case", {
  expect_true(all(.is_subnational(c("EDUCATION_FLS_SUBNATIONAL", "CME_SUBNATIONAL",
                                     "cme_subnational", "WASH_HOUSEHOLD_SUBNAT",
                                     "CME_SUBNAT_BGD", "X_SUB"))))
  expect_false(any(.is_subnational(c("CME", "NUTRITION", "GLOBAL_DATAFLOW",
                                      "SUBNATIONAL", "", NA))))
  spec <- c(testthat::test_path("..", "..", "..", "spec", "unicefdata_api.yaml"),
            file.path(getwd(), "..", "spec", "unicefdata_api.yaml"))
  spec <- spec[file.exists(spec)]
  skip_if(length(spec) == 0, "spec not found from this directory")
  pats <- yaml::read_yaml(spec[1])$resolver$subnational$patterns
  expect_equal(unlist(pats), c("*_SUBNAT", "*_SUB", "*_SUBNATIONAL", "*_SUBNAT_*"))
})

test_that("SUBNAT-ERR: an explicit subnational dataflow is refused before any request", {
  testthat::local_mocked_bindings(.fetch_one_flow = .no_request, .package = "unicefData")
  err <- expect_error(
    unicefData_raw(indicator = "ED_FLS_NUM_GAP_SEX", dataflow = "education_fls_subnational",
                   verbose = FALSE),
    class = "unicef_invalid_request")
  expect_s3_class(err, "unicef_subnational_required")
  expect_match(conditionMessage(err), "EDUCATION_FLS_SUBNATIONAL", fixed = TRUE)
  expect_match(conditionMessage(err), "restricted by default", fixed = TRUE)
  expect_match(conditionMessage(err), "subnational = TRUE", fixed = TRUE)
})

test_that("SUBNAT-OK: with subnational = TRUE the dataflow is requested, with a message", {
  env <- new.env(); env$tried <- character(0)
  testthat::local_mocked_bindings(.fetch_one_flow = .serves(env), .package = "unicefData")
  expect_message(
    out <- unicefData_raw(indicator = "ED_FLS_NUM_GAP_SEX", dataflow = "EDUCATION_FLS_SUBNATIONAL",
                          verbose = TRUE, subnational = TRUE),
    "can be very large")
  expect_equal(env$tried, "EDUCATION_FLS_SUBNATIONAL")
  expect_equal(nrow(out), 1L)
})

test_that("SUBNAT-FALLBACK: fallbacks leave subnational dataflows out unless allowed", {
  env <- new.env(); env$tried <- character(0)
  testthat::local_mocked_bindings(.fetch_one_flow = .not_found(env), .package = "unicefData")
  err <- expect_error(unicefData_raw(indicator = "CME_MRY0T4", verbose = FALSE),
                      class = "unicef_not_found")
  all_flows <- .resolve_dataflows("CME_MRY0T4")
  expect_true("CME_SUBNATIONAL" %in% all_flows)
  expect_equal(env$tried, all_flows[!.is_subnational(all_flows)])
  expect_false("CME_SUBNATIONAL" %in% err$tried_dataflows)
  # ... but named as not tried, after the tried list, as in Python and Stata (#462)
  expect_match(conditionMessage(err), "Not tried without subnational = TRUE: CME_SUBNATIONAL",
               fixed = TRUE)

  env$tried <- character(0)
  err <- expect_error(unicefData_raw(indicator = "CME_MRY0T4", verbose = FALSE, subnational = TRUE),
                      class = "unicef_not_found")
  expect_equal(env$tried, all_flows)
  expect_no_match(conditionMessage(err), "Not tried", fixed = TRUE)
})

test_that("SUBNAT-QUIET: a call that finds data names no skipped dataflow (#462)", {
  # R named the skipped subnational dataflows on every call for a CME
  # indicator; now only the not-found error does, as in Python and Stata.
  env <- new.env(); env$tried <- character(0)
  testthat::local_mocked_bindings(.fetch_one_flow = .serves(env), .package = "unicefData")
  msgs <- character(0)
  out <- withCallingHandlers(
    unicefData_raw(indicator = "CME_MRY0T4", verbose = TRUE),
    message = function(m) {
      msgs <<- c(msgs, conditionMessage(m))
      invokeRestart("muffleMessage")
    })
  expect_equal(nrow(out), 1L)
  expect_true(length(msgs) > 0)  # verbose did print (the auto-detected dataflow)
  expect_false(any(grepl("Not tried", msgs, fixed = TRUE)))
})

test_that("SUBNAT-MULTI: among several indicators the subnational one is skipped with a warning", {
  expect_true(.is_subnational(.resolve_dataflows("ED_FLS_NUM_GAP_SEX")[1]))
  env <- new.env(); env$tried <- character(0)
  testthat::local_mocked_bindings(.fetch_one_flow = .serves(env), .package = "unicefData")
  expect_warning(
    out <- unicefData_raw(indicator = c("ED_FLS_NUM_GAP_SEX", "CME_MRY0T4"), verbose = FALSE),
    "Skipping ED_FLS_NUM_GAP_SEX: subnational dataflow EDUCATION_FLS_SUBNATIONAL requires subnational = TRUE",
    fixed = TRUE)
  expect_equal(unique(out$INDICATOR), "CME_MRY0T4")
  expect_false(any(.is_subnational(env$tried)))

  env$tried <- character(0)
  out <- unicefData_raw(indicator = c("ED_FLS_NUM_GAP_SEX", "CME_MRY0T4"), verbose = FALSE,
                        subnational = TRUE)
  expect_setequal(unique(out$INDICATOR), c("ED_FLS_NUM_GAP_SEX", "CME_MRY0T4"))
})

test_that("SUBNAT-ALL: every indicator skipped is an invalid request", {
  testthat::local_mocked_bindings(.fetch_one_flow = .no_request, .package = "unicefData")
  suppressWarnings(expect_error(
    unicefData_raw(indicator = c("ED_FLS_NUM_GAP_SEX", "ED_FLS_READ_GAP_SEX"), verbose = FALSE),
    "Every indicator requested uses a subnational dataflow first",
    class = "unicef_invalid_request"))
})

test_that("SUBNAT-ARG: unicefData() takes subnational and passes it down", {
  expect_true("subnational" %in% names(formals(unicefData)))
  expect_identical(formals(unicefData)$subnational, FALSE)
  expect_identical(formals(unicefData_raw)$subnational, FALSE)
  seen <- NULL
  testthat::local_mocked_bindings(
    unicefData_raw = function(...) { seen <<- list(...)$subnational; dplyr::tibble() },
    .package = "unicefData")
  for (value in c(FALSE, TRUE)) {
    try(suppressWarnings(suppressMessages(
      unicefData("CME_MRY0T4", countries = "BGD", subnational = value))), silent = TRUE)
    expect_identical(seen, value)
  }
})
