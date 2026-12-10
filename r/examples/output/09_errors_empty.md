# 09 Errors and empty results

What a call returns when it cannot answer: an error for an indicator that no dataflow serves, otherwise an empty result whose status says why.

Rendered with unicefData 3.0.0, R 4.6.1.

[All examples](../README.md) · [unicefData README](../../../README.md) · This page in **R** · [Python](../../../python/examples/output/09_errors_empty.md) · [Stata](../../../stata/examples/output/09_errors_empty.md)

```r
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
```

## Example 1: an indicator no dataflow serves

An indicator code that no dataflow serves is an error, not an empty result. R signals a condition of class `unicef_not_found`; its `tried_dataflows` lists the dataflows that were tried.

```r
e <- tryCatch(
  unicefData(indicator = "CME_NOT_AN_INDICATOR"),
  unicef_not_found = function(e) e
)
```

```text
Auto-detected dataflow 'CME'
Fetching 'CME_NOT_AN_INDICATOR' from 'CME'...
Request failed [404]. Retrying in 1.2 seconds...
Request failed [404]. Retrying in 1.1 seconds...
Trying fallback dataflow 'CME_DF_2021_WQ'...
Fetching 'CME_NOT_AN_INDICATOR' from 'CME_DF_2021_WQ'...
Request failed [404]. Retrying in 1 seconds...
Request failed [404]. Retrying in 1 seconds...
Trying fallback dataflow 'CME_COUNTRY_ESTIMATES'...
Fetching 'CME_NOT_AN_INDICATOR' from 'CME_COUNTRY_ESTIMATES'...
Request failed [404]. Retrying in 1.9 seconds...
Request failed [404]. Retrying in 2.3 seconds...
Trying fallback dataflow 'CME_SUBNATIONAL'...
Fetching 'CME_NOT_AN_INDICATOR' from 'CME_SUBNATIONAL'...
Request failed [404]. Retrying in 1 seconds...
Request failed [404]. Retrying in 1 seconds...
Trying fallback dataflow 'CME_ESTIMATE_2021'...
Fetching 'CME_NOT_AN_INDICATOR' from 'CME_ESTIMATE_2021'...
Request failed [404]. Retrying in 1.5 seconds...
Request failed [404]. Retrying in 3.9 seconds...
Trying fallback dataflow 'MORTALITY'...
Fetching 'CME_NOT_AN_INDICATOR' from 'MORTALITY'...
Request failed [404]. Retrying in 1.4 seconds...
Request failed [404]. Retrying in 3 seconds...
Trying fallback dataflow 'GLOBAL_DATAFLOW'...
Fetching 'CME_NOT_AN_INDICATOR' from 'GLOBAL_DATAFLOW'...
Request failed [404]. Retrying in 1 seconds...
Request failed [404]. Retrying in 3.3 seconds...
```

```r
class(e)
```

```text
[1] "unicef_not_found" "error"            "condition"       
```

```r
cat(conditionMessage(e), "\n")
```

```text
Not Found (404): Indicator 'CME_NOT_AN_INDICATOR' not found in any dataflow.
  Tried dataflows: CME, CME_DF_2021_WQ, CME_COUNTRY_ESTIMATES, CME_SUBNATIONAL, CME_ESTIMATE_2021, MORTALITY, GLOBAL_DATAFLOW
  Browse available indicators at: https://data.unicef.org/ 
```

```r
cat("tried:", paste(e$tried_dataflows, collapse = ", "), "\n")
```

```text
tried: CME, CME_DF_2021_WQ, CME_COUNTRY_ESTIMATES, CME_SUBNATIONAL, CME_ESTIMATE_2021, MORTALITY, GLOBAL_DATAFLOW 
```

## Example 2: a country code that does not exist

ZZZ is not in the country list, so the result is empty and its status is `country_unknown`.

```r
df <- unicefData(indicator = "CME_MRY0T4", countries = "ZZZ", year = "2020:2023")
```

```text
Auto-detected dataflow 'CME'
Fetching 'CME_MRY0T4' from 'CME'...
Warning: CME_MRY0T4: no data for ZZZ, which is not in the country list shipped
with unicefData (CL_COUNTRY). Check the code: ISO3, or an aggregate code
(list_aggregates()).
```

```r
show_status(df)
```

```text
0 rows
status:  country_unknown 
message: CME_MRY0T4: no data for ZZZ, which is not in the country list shipped with unicefData (CL_COUNTRY). Check the code: ISO3, or an aggregate code (list_aggregates()). 
```

## Example 3: a country with no data for the indicator

France is a known country, but household-survey stunting (NT_ANT_HAZ_NE2) has no data for it: status `country_not_found`.

```r
df <- unicefData(indicator = "NT_ANT_HAZ_NE2", countries = "FRA")
```

```text
Auto-detected dataflow 'NUTRITION'
Fetching 'NT_ANT_HAZ_NE2' from 'NUTRITION'...
Warning: NT_ANT_HAZ_NE2: no data for FRA in any year; other countries have data
for this indicator.
```

```r
show_status(df)
```

```text
0 rows
status:  country_not_found 
message: NT_ANT_HAZ_NE2: no data for FRA in any year; other countries have data for this indicator. 
```

## Example 4: a year with no data

Bangladesh has survey stunting for other years, but not for 2009: a gap between survey rounds. With `diagnose`, the result names the years with data and the nearest one.

```r
df <- unicefData(indicator = "NT_ANT_HAZ_NE2", countries = "BGD", year = 2009, diagnose = TRUE)
```

```text
Auto-detected dataflow 'NUTRITION'
Fetching 'NT_ANT_HAZ_NE2' from 'NUTRITION'...
Warning: NT_ANT_HAZ_NE2: no data for BGD in 2009. There is data for BGD in 27
other years (1986-2022); the nearest is 2007.
```

```r
show_status(df)
```

```text
0 rows
status:  year_not_found 
message: NT_ANT_HAZ_NE2: no data for BGD in 2009. There is data for BGD in 27 other years (1986-2022); the nearest is 2007. 
years with data: 1986-2022 (27 years); nearest: 2007
```

To take the nearest year instead, ask for `circa`: it returns, for each country, the observation closest to the year requested.

```r
df <- unicefData(indicator = "NT_ANT_HAZ_NE2", countries = "BGD", year = 2009, circa = TRUE)
```

```text
Auto-detected dataflow 'NUTRITION'
Fetching 'NT_ANT_HAZ_NE2' from 'NUTRITION'...
Using metadata for NT_ANT_HAZ_NE2: dimensions with totals = AGE, HEAD_OF_HOUSE, MATERNAL_EDU_LVL, RESIDENCE, SEX, WEALTH_QUINTILE
Note: NT_ANT_HAZ_NE2 - defaults applied; other values are available:
  sex: _T (default); also F M
  age: _T (default); also M0T11 M0T23 M0T5 M12T17 M12T23 M18T23 M24T29 M24T35 M24T59 M30T35 M36T41 M36T47 M42T47 M48T53 M48T59 M54T59 M6T11
  wealth: _T (default); also B20 B40 B60 B80 Q1 Q2 Q3 Q4 Q5 R20 R40 R60 R80
  residence: _T (default); also R U
  maternal_edu: _T (default); also AGG_0_1 AGG_2_3 AGG_3S_H AGG_5T8 ISCED11A_01 ISCED11_1
  Select them with the option, e.g. sex = "F", or "ALL" for every value.
Applied filters: sex: _T; age: _T (Default); wealth_quintile: _T (Default); residence: _T (Default); maternal_edu_lvl: _T (Default); head_of_house: _T (Default).
----------------------------------------------------------------------
 Indicator: NT_ANT_HAZ_NE2  |  Dataflow: NUTRITION
----------------------------------------------------------------------
 Name:         Height-for-age <-2 SD (stunting)
 Description:  Percentage of under-fives falling below minus 2 standard
               deviations (moderate and severe) from the median height-for-age
               of the reference population
 Observations: 1
----------------------------------------------------------------------
 Tip: unicefInfo("NT_ANT_HAZ_NE2") for full metadata, API query, and disaggregation codes
----------------------------------------------------------------------

  RDM Reference Metadata: NT_ANT_HAZ_NE2
    Percentage of under-fives falling below minus 2 standard deviations
      (moderate and severe) from the median height-for-age of the reference
      population
    Sector:    Nutrition > Anthropometry > Child Anthropometry
    SDG:       yes  (target 2.2.1)
    Why it matters
      Child stunting refers to a child who is too short for his or her age and
      is the result of chronic or recurrent malnutrition. Stunting is a
      contributing risk factor to child mortality and is also a marker of
      inequalities in human development. Stunted children fail to reach their
      physical and cognitive potential. Child stunting is also one of the
      World Health Assembly 2025 global nutrition target indicators.
    Concepts
      NA.
    Computation method
      Survey estimates are based on standardized methodology using the WHO
      Child Growth Standards as described elsewhere (1). Global and regional
      estimates are based on methodology outlined in UNICEF-WHO-The World
      Bank: Joint child malnutrition estimates – Levels and trends (2,3)
    Limitations
      Survey estimates come with levels of uncertainty due to both sampling
      error and non-sampling error (e.g. measurement technical error,
      recording error etc.,). None of the two sources of errors have been
      fully taken into account for deriving estimates neither at country nor
      at regional and global levels.
    Tip: unicefDescribe("NT_ANT_HAZ_NE2") for the full RDM record
    RDM record: https://rdmapi.unicef.org/api/indicators/NT_ANT_HAZ_NE2
```

```r
cat(nrow(df), "rows\n")
```

```text
1 rows
```

```r
print(as.data.frame(df[, c("iso3", "period", "value")]), row.names = FALSE)
```

```text
 iso3 period   value
  BGD   2007 43.1892
```

```r
save_csv(df, "09_ex4_circa")
```

```text
Saved validation/data/r/09_ex4_circa.csv (1 rows)
```

## Example 5: a year outside the data

2035 is after the last year with data for Bangladesh: status `year_beyond_range`.

```r
df <- unicefData(indicator = "CME_MRY0T4", countries = "BGD", year = 2035, diagnose = TRUE)
```

```text
Auto-detected dataflow 'CME'
Fetching 'CME_MRY0T4' from 'CME'...
Warning: CME_MRY0T4: no data for BGD in 2035, which is outside the years with
data for BGD (1950-2024); the nearest is 2024.
```

```r
show_status(df)
```

```text
0 rows
status:  year_beyond_range 
message: CME_MRY0T4: no data for BGD in 2035, which is outside the years with data for BGD (1950-2024); the nearest is 2024. 
years with data: 1950-2024 (75 years); nearest: 2024
```

## Example 6: a code the indicator does not serve

Modelled stunting (NT_ANT_HAZ_NE2_MOD) is served as totals only, so asking for the poorest quintile (Q1) returns no rows: status `filtered_to_empty`. The warning lists the values served.

```r
df <- unicefData(indicator = "NT_ANT_HAZ_NE2_MOD", countries = "IND", year = "2015:2024", wealth = "Q1")
```

```text
Auto-detected dataflow 'NUTRITION'
Fetching 'NT_ANT_HAZ_NE2_MOD' from 'NUTRITION'...
Using metadata for NT_ANT_HAZ_NE2_MOD: dimensions with totals = AGE, HEAD_OF_HOUSE, MATERNAL_EDU_LVL, RESIDENCE, SEX, WEALTH_QUINTILE
Warning: wealth_quintile: Q1 not in the data - returning 0 rows; values served:
_T
Note: NT_ANT_HAZ_NE2_MOD - defaults applied; other values are available:
  sex: _T (default); also F M
  Select them with the option, e.g. sex = "F", or "ALL" for every value.
Applied filters: sex: _T.
```

```r
show_status(df)
```

```text
0 rows
status:  filtered_to_empty 
message: NT_ANT_HAZ_NE2_MOD: the data exists, but none of it matches the requested disaggregation values (the warning above lists the values served). 
```

## Example 7: check the rows, not only that the call ran

A call that does not fail can still return no data. Test for an error first, then for zero rows, and report the status.

```r
df <- tryCatch(
  unicefData(indicator = "CME_MRY0T4", countries = "ZZZ", year = "2020:2023"),
  error = function(e) e
)
```

```text
Auto-detected dataflow 'CME'
Fetching 'CME_MRY0T4' from 'CME'...
Warning: CME_MRY0T4: no data for ZZZ, which is not in the country list shipped
with unicefData (CL_COUNTRY). Check the code: ISO3, or an aggregate code
(list_aggregates()).
```

```r
if (inherits(df, "error")) {
  cat("the call failed:", conditionMessage(df), "\n")
} else if (nrow(df) == 0) {
  cat("no data:", attr(df, "query_status"), "\n")
} else {
  cat(nrow(df), "rows\n")
}
```

```text
no data: country_unknown 
```

---

[← 08 Figures](08_figures.md) · [All examples](../README.md) · [10 What a result carries →](10_result_contents.md)

