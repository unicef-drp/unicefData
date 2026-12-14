# 09 Errors and empty results

What a call returns when it cannot answer: an error for an indicator that no dataflow serves, otherwise an empty result whose status says why.

Rendered with unicefData 3.1.0, Stata 17 (MP)

[All examples](../README.md) · [unicefData README](../../../README.md) · This page in [R](../../../r/examples/output/09_errors_empty.md) · [Python](../../../python/examples/output/09_errors_empty.md) · **Stata**

```stata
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
```

## Example 1: an indicator no dataflow serves

An indicator code that no dataflow serves is an error, not an empty result. Stata stops with return code 677; the message lists the dataflows that were tried.

```stata
capture noisily unicefdata, indicator(CME_NOT_AN_INDICATOR) clear
```

```text
Note: CME_NOT_AN_INDICATOR is not in the shipped indicator metadata; trying CME CME_DF_2021_WQ CME_COUNTRY_PROFILES_DATA
>  CME_RISK_FACTORS GLOBAL_DATAFLOW in turn.
Auto-detected dataflow 'CME'
Fetching page 1...

    Not Found (404): Indicator 'CME_NOT_AN_INDICATOR' not found in any dataflow.
    Tried dataflows: CME, CME_DF_2021_WQ, CME_COUNTRY_PROFILES_DATA, CME_RISK_FACTORS, GLOBAL_DATAFLOW
    Not tried without the subnational option: CME_SUBNATIONAL
    Browse available indicators at: https://data.unicef.org/, or unicefdata, search(keyword)
```

```stata
display "return code: " _rc
```

```text
return code: 677
```

## Example 2: a country code that does not exist

ZZZ is not in the country list, so the result is empty and its status is `country_unknown`.

```stata
unicefdata, indicator(CME_MRY0T4) countries(ZZZ) year(2020:2023) clear
```

```text
Auto-detected dataflow 'CME'
Fetching page 1...
Note: CME_MRY0T4: no data for ZZZ, which is not in the country list shipped with unicefdata (CL_COUNTRY). Check the code
> : ISO3, or an aggregate code (unicefdata aggregates, list).

----------------------------------------------------------------------
 Indicator: CME_MRY0T4  |  Dataflow: CME
----------------------------------------------------------------------
 Name:         Under-five mortality rate
 Description:  Probability of dying between birth and exactly 5 years of age, expressed
 Observations: 0
----------------------------------------------------------------------

Tip: Use unicefdata, info(CME_MRY0T4) for full metadata, API query, and disaggregation codes
----------------------------------------------------------------------
```

```stata
show_status
```

```text
0 rows
status:  country_unknown
message: CME_MRY0T4: no data for ZZZ, which is not in the country list shipped with unicefdata (CL_COUNTRY). Check the c
> ode: ISO3, or an aggregate code (unicefdata aggregates, list).
```

## Example 3: a country with no data for the indicator

France is a known country, but household-survey stunting (NT_ANT_HAZ_NE2) has no data for it: status `country_not_found`.

```stata
unicefdata, indicator(NT_ANT_HAZ_NE2) countries(FRA) clear
```

```text
Auto-detected dataflow 'NUTRITION'
Fetching page 1...
Note: NT_ANT_HAZ_NE2: no data for FRA in any year; other countries have data for this indicator.

----------------------------------------------------------------------
 Indicator: NT_ANT_HAZ_NE2  |  Dataflow: NUTRITION
----------------------------------------------------------------------
 Name:         Height-for-age <-2 SD (stunting)
 Description:  Percentage of under-fives falling below minus 2 standard deviations
 Observations: 0
----------------------------------------------------------------------

Tip: Use unicefdata, info(NT_ANT_HAZ_NE2) for full metadata, API query, and disaggregation codes
----------------------------------------------------------------------
```

```stata
show_status
```

```text
0 rows
status:  country_not_found
message: NT_ANT_HAZ_NE2: no data for FRA in any year; other countries have data for this indicator.
```

## Example 4: a year with no data

Bangladesh has survey stunting for other years, but not for 2009: a gap between survey rounds. With `diagnose`, the result names the years with data and the nearest one.

```stata
unicefdata, indicator(NT_ANT_HAZ_NE2) countries(BGD) year(2009) diagnose clear
```

```text
Auto-detected dataflow 'NUTRITION'
Fetching page 1...

Note: NT_ANT_HAZ_NE2: no data for BGD in 2009. There is data for BGD in 27 other years (1986-2022); the nearest is 2007.
```

```stata
show_status
```

```text
0 rows
status:  year_not_found
message: NT_ANT_HAZ_NE2: no data for BGD in 2009. There is data for BGD in 27 other years (1986-2022); the nearest is 20
> 07.
years with data: 1986-2022 (27 years); nearest: 2007
```

To take the nearest year instead, ask for `circa`: it returns, for each country, the observation closest to the year requested.

```stata
unicefdata, indicator(NT_ANT_HAZ_NE2) countries(BGD) year(2009) circa clear
```

```text
Auto-detected dataflow 'NUTRITION'
Fetching page 1...
Note: NT_ANT_HAZ_NE2 - defaults applied; other values are available:
  sex: _T (default); also F M
  age: _T (default); also M0T11 M0T23 M0T5 M12T17 M12T23 M18T23 M24T29 M24T35 M24T59 M30T35 M36T41 M36T47 M42T47 M48T53
> M48T59 M54T59 M6T11
  wealth: _T (default); also B20 B40 B60 B80 Q1 Q2 Q3 Q4 Q5 R20 R40 R60 R80
  residence: _T (default); also R U
  maternal_edu: _T (default); also AGG_0_1 AGG_2_3 AGG_3S_H AGG_5T8 ISCED11A_01 ISCED11_1
  Select them with the option, e.g. sex(F), or ALL for every value.

----------------------------------------------------------------------
 Indicator: NT_ANT_HAZ_NE2  |  Dataflow: NUTRITION
----------------------------------------------------------------------
 Name:         Height-for-age <-2 SD (stunting)
 Description:  Percentage of under-fives falling below minus 2 standard deviations
 Observations: 1
----------------------------------------------------------------------

Tip: Use unicefdata, info(NT_ANT_HAZ_NE2) for full metadata, API query, and disaggregation codes
----------------------------------------------------------------------

  RDM Reference Metadata: NT_ANT_HAZ_NE2
    Percentage of under-fives falling below minus 2 standard deviations (moderate and severe) from the median
      height-for-age of the reference population
    Sector:    Nutrition > Anthropometry > Child Anthropometry
    SDG:       yes  (target 2.2.1)
    Why it matters
      Child stunting refers to a child who is too short for his or her age and is the result of chronic or recurrent
      malnutrition. Stunting is a contributing risk factor to child mortality and is also a marker of inequalities in
      human development. Stunted children fail to reach their physical and cognitive potential. Child stunting is also
      one of the World Health Assembly 2025 global nutrition target indicators.
    Concepts
      NA.
    Computation method
      Survey estimates are based on standardized methodology using the WHO Child Growth Standards as described
      elsewhere (1). Global and regional estimates are based on methodology outlined in UNICEF-WHO-The World Bank:
      Joint child malnutrition estimates – Levels and trends (2,3)
    Limitations
      Survey estimates come with levels of uncertainty due to both sampling error and non-sampling error (e.g.
      measurement technical error, recording error etc.,). None of the two sources of errors have been fully taken
      into account for deriving estimates neither at country nor at regional and global levels.
    Tip: unicefdata describe, indicator(NT_ANT_HAZ_NE2) for the full RDM record
    RDM record: https://rdmapi.unicef.org/api/indicators/NT_ANT_HAZ_NE2
```

```stata
display _N " rows"
```

```text
1 rows
```

```stata
list iso3 period value, clean noobs
```

```text
    iso3   period     value
     BGD     2007   43.1892
```

```stata
save_csv 09_ex4_circa
```

```text
Saved validation/data/stata/09_ex4_circa.csv (1 rows)
```

## Example 5: a year outside the data

2035 is after the last year with data for Bangladesh: status `year_beyond_range`.

```stata
unicefdata, indicator(CME_MRY0T4) countries(BGD) year(2035) diagnose clear
```

```text
Auto-detected dataflow 'CME'
Fetching page 1...

Note: CME_MRY0T4: no data for BGD in 2035, which is outside the years with data for BGD (1950-2024); the nearest is 2024
> .
```

```stata
show_status
```

```text
0 rows
status:  year_beyond_range
message: CME_MRY0T4: no data for BGD in 2035, which is outside the years with data for BGD (1950-2024); the nearest is 2
> 024.
years with data: 1950-2024 (75 years); nearest: 2024
```

## Example 6: a code the indicator does not serve

Modelled stunting (NT_ANT_HAZ_NE2_MOD) is served as totals only, so asking for the poorest quintile (Q1) returns no rows: status `filtered_to_empty`. The note lists the values served.

```stata
unicefdata, indicator(NT_ANT_HAZ_NE2_MOD) countries(IND) year(2015:2024) wealth(Q1) clear
```

```text
Auto-detected dataflow 'NUTRITION'
Fetching page 1...
  wealth: Q1 not in the data - returning 0 rows; values served: _T
Note: NT_ANT_HAZ_NE2_MOD - defaults applied; other values are available:
  sex: _T (default); also F M
  Select them with the option, e.g. sex(F), or ALL for every value.

----------------------------------------------------------------------
 Indicator: NT_ANT_HAZ_NE2_MOD  |  Dataflow: NUTRITION
----------------------------------------------------------------------
 Name:         Height-for-age <-2 SD (stunting), Modeled Estimates
 Description:  Percentage of under-fives falling below minus 2 standard deviations
 Observations: 0
----------------------------------------------------------------------

Tip: Use unicefdata, info(NT_ANT_HAZ_NE2_MOD) for full metadata, API query, and disaggregation codes
----------------------------------------------------------------------
```

```stata
show_status
```

```text
0 rows
status:  filtered_to_empty
message: NT_ANT_HAZ_NE2_MOD: the data exists, but none of it matches the requested disaggregation values (the note above
>  lists the values served).
```

## Example 7: check the rows, not only that the call ran

A call that does not fail can still return no data. Test for an error first, then for zero rows, and report the status.

```stata
capture noisily unicefdata, indicator(CME_MRY0T4) countries(ZZZ) year(2020:2023) clear
```

```text
Auto-detected dataflow 'CME'
Fetching page 1...
Note: CME_MRY0T4: no data for ZZZ, which is not in the country list shipped with unicefdata (CL_COUNTRY). Check the code
> : ISO3, or an aggregate code (unicefdata aggregates, list).

----------------------------------------------------------------------
 Indicator: CME_MRY0T4  |  Dataflow: CME
----------------------------------------------------------------------
 Name:         Under-five mortality rate
 Description:  Probability of dying between birth and exactly 5 years of age, expressed
 Observations: 0
----------------------------------------------------------------------

Tip: Use unicefdata, info(CME_MRY0T4) for full metadata, API query, and disaggregation codes
----------------------------------------------------------------------
```

```stata
if (_rc != 0) {
    display "the call failed: r(" _rc ")"
}
else if (_N == 0) {
    display "no data: `r(query_status)'"
```

```text
no data: country_unknown
```

```stata
}
else {
    display _N " rows"
}
```

---

[← 08 Figures](08_figures.md) · [All examples](../README.md) · [10 What a result carries →](10_result_contents.md)
