*' # 01 Indicator discovery
*'
*' Find dataflows and indicators, filter them by SDG target, sector, custodian or tag, and look up what an indicator measures.

run _setup.do

*' ## Example 1: the dataflows
*'
*' Every dataflow the warehouse serves.

unicefdata, flows detail

*' ## Example 2: search by keyword
*'
*' The first five indicators that mention "mortality".

unicefdata, search(mortality) limit(5)

*' ## Example 3: search within a dataflow
*'
*' Indicators in the NUTRITION dataflow that mention "stunting"; the first five.

unicefdata, search(stunting) dataflow(NUTRITION) limit(5)

*' ## Example 4: the indicators of a dataflow
*'
*' Every indicator in the CME (child mortality estimates) dataflow.

unicefdata, indicators(CME)

*' ## Example 5: one indicator
*'
*' The description of under-five mortality (CME_MRY0T4).

unicefdata, info(CME_MRY0T4)

*' ## Example 6: by SDG target
*'
*' Indicators for SDG target 4.1. The match is on whole levels of the target code: `4.1` finds 4.1.1 and its parts, and `1` would find Goal 1 but never 16.2.1.

unicefdata search, sdg(4.1)

*' ## Example 7: two filters at once
*'
*' Filters combine: indicators in the Nutrition sector that are also under SDG target 2.2.

unicefdata search, sector(Nutrition) sdg(2.2)

*' ## Example 8: by custodian
*'
*' Indicators whose record names UNAIDS as custodian or co-custodian; the first five.

unicefdata search, custodian(UNAIDS) limit(5)

*' ## Example 9: by tag
*'
*' Indicators tagged "handwashing".

unicefdata search, tag(handwashing)

*' ## Example 10: the full record
*'
*' Example 5 is the short description; `unicefdata describe` prints the full reference record for the indicator, offline, and leaves its fields in `r()`.

unicefdata describe, indicator(CME_MRY0T4)
