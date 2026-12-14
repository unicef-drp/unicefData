# 10 What a result carries

The columns of a result, the record of where it came from, and the indicator reference metadata attached to it.

Rendered with unicefData 3.1.0, R 4.6.1.

[All examples](../README.md) · [unicefData README](../../../README.md) · This page in **R** · [Python](../../../python/examples/output/10_result_contents.md) · [Stata](../../../stata/examples/output/10_result_contents.md)

```r
source("_setup.R")
```

## Example 1: the columns

Under-five mortality (CME_MRY0T4) for Brazil, 2020 to 2023. R returns every column, the empty ones included.

```r
df <- unicefData(indicator = "CME_MRY0T4", countries = "BRA", year = "2020:2023")
```

```text
Auto-detected dataflow 'CME'
Fetching 'CME_MRY0T4' from 'CME'...
Using metadata for CME_MRY0T4: dimensions with totals = SEX, WEALTH_QUINTILE
Note: CME_MRY0T4 - defaults applied; other values are available:
  sex: _T (default); also F M
  wealth: _T (default); also Q1 Q2 Q3 Q4 Q5
  Select them with the option, e.g. sex = "F", or "ALL" for every value.
Applied filters: sex: _T; wealth_quintile: _T (Default).
----------------------------------------------------------------------
 Indicator: CME_MRY0T4  |  Dataflow: CME
----------------------------------------------------------------------
 Name:         Under-five mortality rate
 Description:  Probability of dying between birth and exactly 5 years of age,
               expressed per 1,000 live births
 Observations: 4
----------------------------------------------------------------------
 Tip: unicefInfo("CME_MRY0T4") for full metadata, API query, and disaggregation codes
----------------------------------------------------------------------

  RDM Reference Metadata: CME_MRY0T4
    Probability of dying between birth and exactly 5 years of age, expressed
      per 1,000 live births
    Sector:    Child mortality
    SDG:       yes  (target 3.2.1)
    Custodian: Inter-Governmental Mortality Estimates
    Sources:   Census; CRVS; Other; WFS
    Why it matters
      Mortality rates among young children are a key output indicator for
      child health and well-being, and, more broadly, for social and economic
      development. This is a closely watched public health indicator because
      it reflects the access of children and communities to basic health
      interventions such as vaccination, medical treatment of infectious
      diseases and adequate nutrition.
    Concepts
      The under-five mortality rate as defined here is, strictly speaking, not
      a rate (i.e. the number of deaths divided by the number of population at
      risk during a certain period of time), but a probability of death
      derived from a life table and expressed as a rate per 1000 live births.
    Computation method (paragraph 1 of 5 - fullmetadata = TRUE for all)
      The UN Inter-agency Group for Child Mortality Estimation (UN IGME)
      estimates are derived from national data from censuses, surveys or vital
      registration systems. The UN IGME does not use any covariates to derive
      its estimates. It only applies a curve fitting method to good-quality
      empirical data to derive trend estimates after data quality assessment.
      In most cases, the UN IGME estimates are close to the underlying data.
      The UN IGME aims to minimize the errors for each estimate, harmonize
      trends over time and produce up-to-date and properly assessed estimates.
      The UN IGME applies the Bayesian B-splines bias-reduction model to
      empirical data to derive trend estimates of under-five mortality for all
      countries. See references for details.
    Limitations (paragraph 1 of 2 - fullmetadata = TRUE for all)
      The UN IGME estimates are derived based on national data. Countries
      often use a single source as their official estimates or apply methods
      different from the UN IGME methods to derive estimates. The differences
      between the UN IGME estimates and national official estimates are
      usually not large if empirical data has good quality.
    Tip: unicefDescribe("CME_MRY0T4") for the full RDM record
    RDM record: https://rdmapi.unicef.org/api/indicators/CME_MRY0T4
```

```r
cat(nrow(df), "rows,", ncol(df), "columns\n")
```

```text
4 rows, 21 columns
```

```r
names(df)
```

```text
 [1] "iso3"             "country"          "period"           "geo_type"        
 [5] "indicator"        "indicator_name"   "value"            "unit"            
 [9] "unit_name"        "sex"              "age"              "wealth_quintile" 
[13] "residence"        "maternal_edu_lvl" "lower_bound"      "upper_bound"     
[17] "obs_status"       "obs_status_name"  "data_source"      "ref_period"      
[21] "country_notes"   
```

```r
str(as.list(df[1, ]), give.attr = FALSE)
```

```text
List of 21
 $ iso3            : chr "BRA"
 $ country         : chr "Brazil"
 $ period          : num 2020
 $ geo_type        : int 0
 $ indicator       : chr "CME_MRY0T4"
 $ indicator_name  : chr "Under-five mortality rate"
 $ value           : num 14.9
 $ unit            : chr "D_PER_1000_B"
 $ unit_name       : chr NA
 $ sex             : chr "_T"
 $ age             : chr NA
 $ wealth_quintile : chr "_T"
 $ residence       : chr NA
 $ maternal_edu_lvl: chr NA
 $ lower_bound     : num 13.9
 $ upper_bound     : num 15.9
 $ obs_status      : chr "A"
 $ obs_status_name : chr NA
 $ data_source     : chr "UN_IGME"
 $ ref_period      : logi NA
 $ country_notes   : chr NA
```

```r
save_csv(df, "10_ex1_columns")
```

```text
Saved validation/data/r/10_ex1_columns.csv (4 rows)
```

## Example 2: where the data came from

The result records when it was retrieved; the package version comes from the package.

```r
cat("retrieved_at:", attr(df, "retrieved_at"), "\n")
```

```text
retrieved_at: 2026-12-12T18:59:28Z 
```

```r
cat("version:     ", getNamespaceVersion("unicefData"), "\n")
```

```text
version:      3.1.0 
```

## Example 3: the indicator's reference metadata

The reference record of each indicator, from UNICEF's Reference Data Manager (RDM), is attached to the result.

```r
rdm <- attr(df, "rdm_metadata")[["CME_MRY0T4"]]
sort(names(rdm))
```

```text
 [1] "computation_method"  "concepts"            "custodian"          
 [4] "data_sources"        "definition"          "domain"             
 [7] "is_countdown2030"    "is_sdg"              "is_unicef_custodian"
[10] "limitations"         "rationale"           "sdg_target"         
[13] "sector"             
```

```r
cat("sector:", rdm$sector, "\n")
```

```text
sector: Child mortality 
```

```r
cat("domain:", rdm$domain, "\n")
```

```text
domain: Child mortality 
```

## Example 4: the metadata vintage

The vintage the indicator card reports, read without a request: when the shipped indicator registry was last synced with the RDM. The other shipped files carry dates of their own.

```r
card <- unicefCard("CME_MRY0T4")
cat("metadata vintage:", card$provenance$metadata_vintage, "\n")
```

```text
metadata vintage: 2026-12-10T18:04:59.231038+00:00 
```

## Example 5: a dimension the indicator does not have

CME_MRY0T4 has no residence dimension, so the selection is ignored, with a warning, and the rows are those of Example 1. R keeps an empty `residence` column. The warning also comes back with the result, in `attr(df, "warnings")`: its code, message and a hint naming what the dataflow serves.

```r
df <- unicefData(indicator = "CME_MRY0T4", countries = "BRA", year = "2020:2023", residence = "U")
```

```text
Auto-detected dataflow 'CME'
Fetching 'CME_MRY0T4' from 'CME'...
Using metadata for CME_MRY0T4: dimensions with totals = SEX, WEALTH_QUINTILE
Warning: CME_MRY0T4 has no residence dimension; the selection U is ignored
Note: CME_MRY0T4 - defaults applied; other values are available:
  sex: _T (default); also F M
  wealth: _T (default); also Q1 Q2 Q3 Q4 Q5
  Select them with the option, e.g. sex = "F", or "ALL" for every value.
Applied filters: sex: _T; wealth_quintile: _T (Default).
----------------------------------------------------------------------
 Indicator: CME_MRY0T4  |  Dataflow: CME
----------------------------------------------------------------------
 Name:         Under-five mortality rate
 Description:  Probability of dying between birth and exactly 5 years of age,
               expressed per 1,000 live births
 Observations: 4
----------------------------------------------------------------------
 Tip: unicefInfo("CME_MRY0T4") for full metadata, API query, and disaggregation codes
----------------------------------------------------------------------

  RDM Reference Metadata: CME_MRY0T4
    Probability of dying between birth and exactly 5 years of age, expressed
      per 1,000 live births
    Sector:    Child mortality
    SDG:       yes  (target 3.2.1)
    Custodian: Inter-Governmental Mortality Estimates
    Sources:   Census; CRVS; Other; WFS
    Why it matters
      Mortality rates among young children are a key output indicator for
      child health and well-being, and, more broadly, for social and economic
      development. This is a closely watched public health indicator because
      it reflects the access of children and communities to basic health
      interventions such as vaccination, medical treatment of infectious
      diseases and adequate nutrition.
    Concepts
      The under-five mortality rate as defined here is, strictly speaking, not
      a rate (i.e. the number of deaths divided by the number of population at
      risk during a certain period of time), but a probability of death
      derived from a life table and expressed as a rate per 1000 live births.
    Computation method (paragraph 1 of 5 - fullmetadata = TRUE for all)
      The UN Inter-agency Group for Child Mortality Estimation (UN IGME)
      estimates are derived from national data from censuses, surveys or vital
      registration systems. The UN IGME does not use any covariates to derive
      its estimates. It only applies a curve fitting method to good-quality
      empirical data to derive trend estimates after data quality assessment.
      In most cases, the UN IGME estimates are close to the underlying data.
      The UN IGME aims to minimize the errors for each estimate, harmonize
      trends over time and produce up-to-date and properly assessed estimates.
      The UN IGME applies the Bayesian B-splines bias-reduction model to
      empirical data to derive trend estimates of under-five mortality for all
      countries. See references for details.
    Limitations (paragraph 1 of 2 - fullmetadata = TRUE for all)
      The UN IGME estimates are derived based on national data. Countries
      often use a single source as their official estimates or apply methods
      different from the UN IGME methods to derive estimates. The differences
      between the UN IGME estimates and national official estimates are
      usually not large if empirical data has good quality.
    Tip: unicefDescribe("CME_MRY0T4") for the full RDM record
    RDM record: https://rdmapi.unicef.org/api/indicators/CME_MRY0T4
```

```r
cat(nrow(df), "rows\n")
```

```text
4 rows
```

```r
w <- attr(df, "warnings")
cat("warning:", w$code[1], "-", w$hint[1], "\n")
```

```text
warning: dimension_absent - CME serves sex, wealth_quintile 
```

```r
cat("residence values:", unique(stats::na.omit(df$residence)), "\n")
```

```text
residence values:  
```

```r
save_csv(df, "10_ex5_no_residence")
```

```text
Saved validation/data/r/10_ex5_no_residence.csv (4 rows)
```

## Example 6: a shorter summary

`nometadata` prints the summary without the reference-metadata block; the record is still attached.

```r
df <- unicefData(indicator = "CME_MRY0T4", countries = "BRA", year = "2020:2023", nometadata = TRUE)
```

```text
Auto-detected dataflow 'CME'
Fetching 'CME_MRY0T4' from 'CME'...
Using metadata for CME_MRY0T4: dimensions with totals = SEX, WEALTH_QUINTILE
Note: CME_MRY0T4 - defaults applied; other values are available:
  sex: _T (default); also F M
  wealth: _T (default); also Q1 Q2 Q3 Q4 Q5
  Select them with the option, e.g. sex = "F", or "ALL" for every value.
Applied filters: sex: _T; wealth_quintile: _T (Default).
----------------------------------------------------------------------
Indicator: CME_MRY0T4 (Dataflow: CME)
Observations: 4
----------------------------------------------------------------------
  Use unicefInfo("CME_MRY0T4") for detailed metadata
----------------------------------------------------------------------
```

```r
cat("record attached:", "CME_MRY0T4" %in% names(attr(df, "rdm_metadata")), "\n")
```

```text
record attached: TRUE 
```

## Example 7: no reference metadata

With `rdm_metadata = FALSE`, neither the block nor the record.

```r
df <- unicefData(indicator = "CME_MRY0T4", countries = "BRA", year = "2020:2023", rdm_metadata = FALSE)
```

```text
Auto-detected dataflow 'CME'
Fetching 'CME_MRY0T4' from 'CME'...
Using metadata for CME_MRY0T4: dimensions with totals = SEX, WEALTH_QUINTILE
Note: CME_MRY0T4 - defaults applied; other values are available:
  sex: _T (default); also F M
  wealth: _T (default); also Q1 Q2 Q3 Q4 Q5
  Select them with the option, e.g. sex = "F", or "ALL" for every value.
Applied filters: sex: _T; wealth_quintile: _T (Default).
----------------------------------------------------------------------
 Indicator: CME_MRY0T4  |  Dataflow: CME
----------------------------------------------------------------------
 Name:         Under-five mortality rate
 Description:  Probability of dying between birth and exactly 5 years of age,
               expressed per 1,000 live births
 Observations: 4
----------------------------------------------------------------------
 Tip: unicefInfo("CME_MRY0T4") for full metadata, API query, and disaggregation codes
----------------------------------------------------------------------
```

```r
cat("record attached:", "CME_MRY0T4" %in% names(attr(df, "rdm_metadata")), "\n")
```

```text
record attached: FALSE 
```

---

[← 09 Errors and empty results](09_errors_empty.md) · [All examples](../README.md)

