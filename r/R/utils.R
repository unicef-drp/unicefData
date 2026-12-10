# R/utils.R

#' @keywords internal
#' @importFrom rlang %||%
`%||%` <- function(x, y) if (!is.null(x)) x else y

#' @keywords internal
.build_user_agent <- function() {
  pkg_ver <- tryCatch(as.character(utils::packageVersion("unicefData")), error = function(e) "dev")
  r_ver <- as.character(getRversion())
  os <- tryCatch(Sys.info()[["sysname"]], error = function(e) NA_character_)
  os_part <- if (!is.na(os)) paste0("; ", os) else ""
  paste0("unicefData-R/", pkg_ver, " (R/", r_ver, os_part, ") (+https://github.com/unicef-drp/unicefData)")
}

#' @keywords internal
.unicefData_ua <- httr::user_agent(.build_user_agent())

# Statuses that are not retried: the same request gets the same answer.
# Python raises on these at once (sdmx_client._handle_http_error); 429, 5xx
# and timeouts are retried (#240). A 404 was asked for `retry` times, with
# pauses, before R tried the next dataflow.
.no_retry_status <- c(400L, 401L, 403L, 404L)

#' @keywords internal
.fetch_sdmx <- function(url, ua = .unicefData_ua, retry = 3L) {
  resp <- httr::RETRY("GET", url, ua, times = retry, pause_base = 1,
                      terminate_on = .no_retry_status)
  httr::stop_for_status(resp, paste("Error fetching", url))
  httr::content(resp, as = "text", encoding = "UTF-8")
}
