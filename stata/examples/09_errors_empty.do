*' # 09 Errors and empty results
*'
*' What a call returns when it cannot answer: an error for an indicator that no dataflow serves, otherwise an empty result whose status says why.

run _setup.do

* show_status: rows, status and message of the last call; the years with data
* under diagnose. It reads r() first, before any command can replace it.
capture program drop show_status
program define show_status
    local status  "`r(query_status)'"
    local message `"`r(message)'"'
    local years   "`r(available_years)'"
    local nearest = r(nearest_year)
    display _N " rows"
    display "status:  `status'"
    display `"message: `message'"'
    if ("`years'" != "") {
        numlist "`years'", sort
        local sorted "`r(numlist)'"
        local n : word count `sorted'
        display "years with data: `: word 1 of `sorted''-`: word `n' of `sorted'' (`n' years); nearest: `nearest'"
    }
end

*' ## Example 1: an indicator no dataflow serves
*'
*' An indicator code that no dataflow serves is an error, not an empty result. Stata stops with return code 677; the message lists the dataflows that were tried.

capture noisily unicefdata, indicator(CME_NOT_AN_INDICATOR) clear
display "return code: " _rc

*' ## Example 2: a country code that does not exist
*'
*' ZZZ is not in the country list, so the result is empty and its status is `country_unknown`.

unicefdata, indicator(CME_MRY0T4) countries(ZZZ) year(2020:2023) clear
show_status

*' ## Example 3: a country with no data for the indicator
*'
*' France is a known country, but household-survey stunting (NT_ANT_HAZ_NE2) has no data for it: status `country_not_found`.

unicefdata, indicator(NT_ANT_HAZ_NE2) countries(FRA) clear
show_status

*' ## Example 4: a year with no data
*'
*' Bangladesh has survey stunting for other years, but not for 2009: a gap between survey rounds. With `diagnose`, the result names the years with data and the nearest one.

unicefdata, indicator(NT_ANT_HAZ_NE2) countries(BGD) year(2009) diagnose clear
show_status

*' To take the nearest year instead, ask for `circa`: it returns, for each country, the observation closest to the year requested.

unicefdata, indicator(NT_ANT_HAZ_NE2) countries(BGD) year(2009) circa clear
display _N " rows"
list iso3 period value, clean noobs
save_csv 09_ex4_circa

*' ## Example 5: a year outside the data
*'
*' 2035 is after the last year with data for Bangladesh: status `year_beyond_range`.

unicefdata, indicator(CME_MRY0T4) countries(BGD) year(2035) diagnose clear
show_status

*' ## Example 6: a code the indicator does not serve
*'
*' Modelled stunting (NT_ANT_HAZ_NE2_MOD) is served as totals only, so asking for the poorest quintile (Q1) returns no rows: status `filtered_to_empty`. The note lists the values served.

unicefdata, indicator(NT_ANT_HAZ_NE2_MOD) countries(IND) year(2015:2024) wealth(Q1) clear
show_status

*' ## Example 7: check the rows, not only that the call ran
*'
*' A call that does not fail can still return no data. Test for an error first, then for zero rows, and report the status.

capture noisily unicefdata, indicator(CME_MRY0T4) countries(ZZZ) year(2020:2023) clear
if (_rc != 0) {
    display "the call failed: r(" _rc ")"
}
else if (_N == 0) {
    display "no data: `r(query_status)'"
}
else {
    display _N " rows"
}
