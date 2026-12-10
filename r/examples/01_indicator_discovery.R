#' # 01 Indicator discovery
#'
#' Find dataflows and indicators, filter them by SDG target, sector, custodian or tag, and look up what an indicator measures.

source("_setup.R")

#' ## Example 1: the dataflows
#'
#' Every dataflow (a group of related indicators) in the warehouse.

flows <- list_dataflows()
cat(nrow(flows), "dataflows\n")
head(flows[, c("id", "name")], 10)

#' ## Example 2: search by keyword
#'
#' Indicators whose code, name or description contains "mortality"; the first five.

search_indicators("mortality", limit = 5)

#' ## Example 3: search within a dataflow
#'
#' Indicators in the NUTRITION dataflow that mention "stunting"; the first five.

head(unicefSearch("stunting", dataflow = "NUTRITION"), 5)

#' ## Example 4: the indicators of a dataflow
#'
#' Every indicator of the CME (child mortality estimates) dataflow.

cme <- list_indicators(dataflow = "CME")
cat(length(cme), "indicators in CME\n")
data.frame(
  code = names(cme),
  name = vapply(cme, function(x) if (is.null(x$name)) "" else x$name, character(1)),
  row.names = NULL
)

#' ## Example 5: one indicator
#'
#' What the package knows about CME_MRY0T4.

info <- get_indicator_info("CME_MRY0T4")
str(info)

#' ## Example 6: by SDG target
#'
#' Indicators for SDG target 4.1. The match is on whole levels of the target code: `"4.1"` finds 4.1.1 and its parts, and `"1"` would find Goal 1 but never 16.2.1.

unicefSearch(sdg = "4.1")

#' ## Example 7: two filters at once
#'
#' Filters combine: indicators in the Nutrition sector that are also under SDG target 2.2.

unicefSearch(sector = "Nutrition", sdg = "2.2")

#' ## Example 8: by custodian
#'
#' Indicators whose record names UNAIDS as custodian or co-custodian; the first five.

hits <- unicefSearch(custodian = "UNAIDS")
cat(nrow(hits), "indicators\n")
head(hits, 5)

#' ## Example 9: by tag
#'
#' Indicators tagged "handwashing".

unicefSearch(tag = "handwashing")

#' ## Example 10: the full record
#'
#' Example 5 is the short description; `unicefDescribe()` prints the full reference record for the indicator, offline, and returns it as a list.

record <- unicefDescribe("CME_MRY0T4")
cat(length(record), "fields\n")
