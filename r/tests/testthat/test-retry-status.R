# A 404 is not retried; a 503 is (#240). Python raises on 400, 401, 403 and
# 404 at once and retries the rest; R's httr::RETRY retried every error, so a
# dataflow without the indicator cost `retry` requests and their pauses before
# the next dataflow was tried. httr's internal request_perform, which
# httr::RETRY calls for each attempt (httr 1.4), is replaced by a stub that
# counts the requests, and its backoff by one that does not wait: no network.

skip_without_httr_internals <- function() {
  ns <- asNamespace("httr")
  testthat::skip_if_not(
    exists("request_perform", ns) && exists("backoff_full_jitter", ns),
    "httr's request internals have changed"
  )
}

fake_response <- function(url, status) {
  structure(
    list(url = url, status_code = status, headers = list(),
         all_headers = list(), cookies = data.frame(), content = raw(0),
         date = Sys.time(), times = c(total = 0), request = NULL,
         handle = NULL),
    class = "response"
  )
}

count_requests <- function(status, fetch, retry) {
  n <- 0L
  testthat::local_mocked_bindings(
    request_perform = function(req, ...) {
      n <<- n + 1L
      fake_response(req$url, status)
    },
    backoff_full_jitter = function(...) invisible(NULL),
    .package = "httr"
  )
  try(fetch("https://example.invalid/data", retry = retry), silent = TRUE)
  n
}

test_that("a 404 is asked for once, whatever retry says", {
  skip_without_httr_internals()
  expect_equal(count_requests(404L, .fetch_sdmx, retry = 3L), 1L)
  expect_equal(count_requests(404L, fetch_sdmx_text, retry = 3L), 1L)
  expect_equal(count_requests(400L, .fetch_sdmx, retry = 3L), 1L)
})

test_that("a 404 still raises the sdmx_404 condition", {
  skip_without_httr_internals()
  testthat::local_mocked_bindings(
    request_perform = function(req, ...) fake_response(req$url, 404L),
    .package = "httr"
  )
  expect_error(fetch_sdmx_text("https://example.invalid/data", retry = 3L),
               class = "sdmx_404")
})

test_that("a 503 is retried", {
  skip_without_httr_internals()
  expect_equal(count_requests(503L, .fetch_sdmx, retry = 2L), 2L)
})
