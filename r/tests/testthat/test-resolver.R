# The dataflows a data call tries, in the spec's order (spec `resolver`).
#
# tests/fixtures/resolver_sequences.csv (repository root) holds the spec's
# answer for 2,000-odd requests (spec/tools/make_resolver_fixture.py); Python
# (test_resolver.py) and Stata (QA test DET-12) check the same file, so the
# three languages walk the same dataflows. Offline.

.resolver_fixture <- function() {
  candidates <- c(
    testthat::test_path("..", "..", "..", "tests", "fixtures", "resolver_sequences.csv"),
    file.path(getwd(), "..", "tests", "fixtures", "resolver_sequences.csv")
  )
  hit <- candidates[file.exists(candidates)]
  if (length(hit) == 0) return(NULL)
  utils::read.csv(hit[1], colClasses = "character", na.strings = character(0))
}

test_that("RES-FIX: every request in the shared fixture resolves as the spec says", {
  fx <- .resolver_fixture()
  testthat::skip_if(is.null(fx), "fixture not found (outside the repository)")
  bad <- character(0)
  for (i in seq_len(nrow(fx))) {
    got <- .resolve_dataflows(fx$indicator[i],
                              dataflow = if (nzchar(fx$dataflow[i])) fx$dataflow[i] else NULL,
                              fallback = fx$fallback[i] == "1")
    want <- strsplit(fx$dataflows[i], " ", fixed = TRUE)[[1]]
    if (!identical(got, want)) {
      bad <- c(bad, sprintf("%s [%s, %s]: got %s; spec %s", fx$indicator[i], fx$dataflow[i],
                            fx$fallback[i], paste(got, collapse = " "), fx$dataflows[i]))
    }
  }
  expect(length(bad) == 0,
         sprintf("%d of %d rows differ, first: %s", length(bad), nrow(fx), paste(utils::head(bad, 3), collapse = " | ")))
})

test_that("RES-EX: an explicit dataflow goes first; codes are matched in upper case", {
  expect_equal(.resolve_dataflows("CME_MRY0T4")[1], "CME")
  expect_equal(.resolve_dataflows("CME_MRY0T4", dataflow = "NUTRITION")[1:2], c("NUTRITION", "CME"))
  expect_equal(.resolve_dataflows("cme_mry0t4", dataflow = "nutrition")[1], "NUTRITION")
  expect_equal(.resolve_dataflows("CME_MRY0T4", fallback = FALSE), "CME")
  expect_equal(detect_dataflow("CME_MRY0T4"), "CME")
})

test_that("RES-WALK: the data call walks the resolved dataflows, in order", {
  tried <- character(0)
  testthat::local_mocked_bindings(
    .fetch_one_flow = function(indicator, dataflow, ...) {
      tried <<- c(tried, dataflow)
      list(status = "not_found", df = NULL)
    },
    .package = "unicefData"
  )
  # Without subnational = TRUE the walk leaves out the subnational dataflows
  # (spec resolver.subnational; test-subnational.R); with it, the resolver's.
  no_subnat <- function(x) x[!.is_subnational(x)]
  expect_error(unicefData_raw(indicator = "NT_ANT_HAZ_NE2", verbose = FALSE))
  expect_equal(tried, no_subnat(.resolve_dataflows("NT_ANT_HAZ_NE2")))
  tried <- character(0)
  expect_error(unicefData_raw(indicator = "CME_MRY0T4", dataflow = "NUTRITION", verbose = FALSE))
  expect_equal(tried, no_subnat(.resolve_dataflows("CME_MRY0T4", dataflow = "NUTRITION")))
  tried <- character(0)
  expect_error(unicefData_raw(indicator = "CME_MRY0T4", dataflow = "NUTRITION", verbose = FALSE,
                              subnational = TRUE))
  expect_equal(tried, .resolve_dataflows("CME_MRY0T4", dataflow = "NUTRITION"))
})
