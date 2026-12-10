#' # 09 Errors and empty results
#'
#' What a call returns when it cannot answer: an error for an indicator that no dataflow serves, otherwise an empty result whose status says why.

source("_setup.R")

# Rows, status and message of a result; the years with data under diagnose.
show_status <- function(df) {
  cat(nrow(df), "rows\n")
  cat("status: ", attr(df, "query_status"), "\n")
  cat("message:", attr(df, "message"), "\n")
  years <- attr(df, "available_years")
  if (!is.null(years)) {
    cat(sprintf("years with data: %s-%s (%d years); nearest: %s\n",
                min(years), max(years), length(years), attr(df, "nearest_year")))
  }
}

#' ## Example 1: an indicator no dataflow serves
#'
#' An indicator code that no dataflow serves is an error, not an empty result. R signals a condition of class `unicef_not_found`; its `tried_dataflows` lists the dataflows that were tried.

e <- tryCatch(
  unicefData(indicator = "CME_NOT_AN_INDICATOR"),
  unicef_not_found = function(e) e
)
class(e)
cat(conditionMessage(e), "\n")
cat("tried:", paste(e$tried_dataflows, collapse = ", "), "\n")

#' ## Example 2: a country code that does not exist
#'
#' ZZZ is not in the country list, so the result is empty and its status is `country_unknown`.

df <- unicefData(indicator = "CME_MRY0T4", countries = "ZZZ", year = "2020:2023")
show_status(df)

#' ## Example 3: a country with no data for the indicator
#'
#' France is a known country, but household-survey stunting (NT_ANT_HAZ_NE2) has no data for it: status `country_not_found`.

df <- unicefData(indicator = "NT_ANT_HAZ_NE2", countries = "FRA")
show_status(df)

#' ## Example 4: a year with no data
#'
#' Bangladesh has survey stunting for other years, but not for 2009: a gap between survey rounds. With `diagnose`, the result names the years with data and the nearest one.

df <- unicefData(indicator = "NT_ANT_HAZ_NE2", countries = "BGD", year = 2009, diagnose = TRUE)
show_status(df)

#' To take the nearest year instead, ask for `circa`: it returns, for each country, the observation closest to the year requested.

df <- unicefData(indicator = "NT_ANT_HAZ_NE2", countries = "BGD", year = 2009, circa = TRUE)
cat(nrow(df), "rows\n")
print(as.data.frame(df[, c("iso3", "period", "value")]), row.names = FALSE)
save_csv(df, "09_ex4_circa")

#' ## Example 5: a year outside the data
#'
#' 2035 is after the last year with data for Bangladesh: status `year_beyond_range`.

df <- unicefData(indicator = "CME_MRY0T4", countries = "BGD", year = 2035, diagnose = TRUE)
show_status(df)

#' ## Example 6: a code the indicator does not serve
#'
#' Modelled stunting (NT_ANT_HAZ_NE2_MOD) is served as totals only, so asking for the poorest quintile (Q1) returns no rows: status `filtered_to_empty`. The warning lists the values served.

df <- unicefData(indicator = "NT_ANT_HAZ_NE2_MOD", countries = "IND", year = "2015:2024", wealth = "Q1")
show_status(df)

#' ## Example 7: check the rows, not only that the call ran
#'
#' A call that does not fail can still return no data. Test for an error first, then for zero rows, and report the status.

df <- tryCatch(
  unicefData(indicator = "CME_MRY0T4", countries = "ZZZ", year = "2020:2023"),
  error = function(e) e
)
if (inherits(df, "error")) {
  cat("the call failed:", conditionMessage(df), "\n")
} else if (nrow(df) == 0) {
  cat("no data:", attr(df, "query_status"), "\n")
} else {
  cat(nrow(df), "rows\n")
}
