*' # 07 Country aggregates
*'
*' Regional and other aggregates: their members, and a published aggregate set against its members.

run _setup.do

*' ## Example 1: members of an aggregate
*'
*' The member countries of UNICEF_WCA (West and Central Africa).

unicefdata aggregates, members(UNICEF_WCA) clear
local wca "`r(members)'"
display wordcount("`wca'") " members: `wca'"
keep iso3
save_csv 07_ex1_members

*' ## Example 2: the aggregates a country belongs to
*'
*' Every aggregate Nigeria (NGA) belongs to, across agencies.

unicefdata aggregates, country(NGA) clear
display _N " aggregates"
list code agency type label, clean noobs
save_csv 07_ex2_nga_aggregates

*' ## Example 3: list aggregates
*'
*' The UNICEF reporting regions (agency UNICEF, type UNICEF_REP_REG_GLOBAL).

unicefdata aggregates, list agency(UNICEF) type(UNICEF_REP_REG_GLOBAL) clear
display _N " aggregates"
list code label parent n_members, clean noobs
save_csv 07_ex3_list

*' ## Example 4: countries and an aggregate, with metadata
*'
*' Under-five mortality in 2023 for Antigua and Barbuda, Brazil, Djibouti and UNICEF_SSA, with the region, programme region, income group and SIDS flag.

unicefdata, indicator(CME_MRY0T4) countries(ATG BRA DJI UNICEF_SSA) year(2023) ///
    addmeta(region programme_region income_group sids) clear
display _N " rows"
list iso3 geo_type value region region_code, clean noobs
list iso3 programme_region income_group sids, clean noobs
save_csv 07_ex4_metadata

*' ## Example 5: published aggregate against its members
*'
*' Under-five mortality in 2023 for UNICEF_WCA and its members: the published value and the unweighted mean of the members.

unicefdata, indicator(CME_MRY0T4) countries(UNICEF_WCA `wca') year(2023) clear
display _N " rows"
quietly summarize value if iso3 == "UNICEF_WCA"
display "Published value for UNICEF_WCA:  " %5.1f r(mean)
quietly summarize value if iso3 != "UNICEF_WCA"
display "Unweighted mean of the members: " %5.1f r(mean) " (" r(N) " of " wordcount("`wca'") " members have a value)"
save_csv 07_ex5_wca

*' The published value is weighted by live births, so it differs from the unweighted mean.
