# 05 Disaggregation

Break an indicator down by sex, wealth quintile, residence, education level and disability, one dimension or several at once, and see what the defaults leave out.

Rendered with unicefData 3.0.0, R 4.6.1.

[All examples](../README.md) · [unicefData README](../../../README.md) · This page in **R** · [Python](../../../python/examples/output/05_disaggregation.md) · [Stata](../../../stata/examples/output/05_disaggregation.md)

```r
source("_setup.R")
```

## Example 1: by sex

Under-five mortality (CME_MRY0T4) for boys and girls in Albania, the United States and Brazil, 2015 to 2024.

```r
df <- unicefData(
  indicator = "CME_MRY0T4",
  countries = c("ALB", "USA", "BRA"),
  year = "2015:2024",
  sex = c("M", "F")
)
```

```text
Auto-detected dataflow 'CME'
Fetching 'CME_MRY0T4' from 'CME'...
Using metadata for CME_MRY0T4: dimensions with totals = SEX, WEALTH_QUINTILE
Applied filters: sex: F+M; wealth_quintile: _T (Default).
----------------------------------------------------------------------
 Indicator: CME_MRY0T4  |  Dataflow: CME
----------------------------------------------------------------------
 Name:         Under-five mortality rate
 Description:  Probability of dying between birth and exactly 5 years of age,
               expressed per 1,000 live births
 Observations: 60
----------------------------------------------------------------------
 Tip: unicefInfo("CME_MRY0T4") for full metadata, API query, and disaggregation codes
----------------------------------------------------------------------

  RDM Reference Metadata: CME_MRY0T4
    Probability of dying between birth and exactly 5 years of age, expressed
      per 1,000 live births
    Sector:    Child mortality
    SDG:       yes  (target 3.2.1)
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
60 rows
```

```r
table(df$iso3, df$sex)
```

```text
     
       F  M
  ALB 10 10
  BRA 10 10
  USA 10 10
```

```r
save_csv(df, "05_ex1_by_sex")
```

```text
Saved validation/data/r/05_ex1_by_sex.csv (60 rows)
```

## Example 2: by wealth quintile

Stunting from household surveys (NT_ANT_HAZ_NE2) in the poorest (Q1) and richest (Q5) quintiles in India, Nigeria and Ethiopia, 2015 to 2024.

```r
df <- unicefData(
  indicator = "NT_ANT_HAZ_NE2",
  countries = c("IND", "NGA", "ETH"),
  year = "2015:2024",
  wealth = c("Q1", "Q5")
)
```

```text
Auto-detected dataflow 'NUTRITION'
Fetching 'NT_ANT_HAZ_NE2' from 'NUTRITION'...
Using metadata for NT_ANT_HAZ_NE2: dimensions with totals = AGE, HEAD_OF_HOUSE, MATERNAL_EDU_LVL, RESIDENCE, SEX, WEALTH_QUINTILE
Note: NT_ANT_HAZ_NE2 - defaults applied; other values are available:
  sex: _T (default); also F M
  age: _T (default); also M0T11 M0T23 M0T5 M12T17 M12T23 M18T23 M24T29 M24T35 M24T59 M30T35 M36T41 M36T47 M42T47 M48T53 M48T59 M54T59 M6T11
  residence: _T (default); also R U
  Select them with the option, e.g. sex = "F", or "ALL" for every value.
Applied filters: sex: _T; age: _T (Default); wealth_quintile: Q5+Q1; residence: _T (Default); maternal_edu_lvl: _T (Default); head_of_house: _T (Default).
----------------------------------------------------------------------
 Indicator: NT_ANT_HAZ_NE2  |  Dataflow: NUTRITION
----------------------------------------------------------------------
 Name:         Height-for-age <-2 SD (stunting)
 Description:  Percentage of under-fives falling below minus 2 standard
               deviations (moderate and severe) from the median height-for-age
               of the reference population
 Observations: 14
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
14 rows
```

```r
table(df$iso3, df$wealth_quintile)
```

```text
     
      Q1 Q5
  ETH  2  2
  IND  3  3
  NGA  2  2
```

```r
save_csv(df, "05_ex2_by_wealth")
```

```text
Saved validation/data/r/05_ex2_by_wealth.csv (14 rows)
```

## Example 3: by residence

Stunting from household surveys (NT_ANT_HAZ_NE2) in urban (U) and rural (R) areas of the same countries, 2015 to 2024.

```r
df <- unicefData(
  indicator = "NT_ANT_HAZ_NE2",
  countries = c("IND", "NGA", "ETH"),
  year = "2015:2024",
  residence = c("U", "R")
)
```

```text
Auto-detected dataflow 'NUTRITION'
Fetching 'NT_ANT_HAZ_NE2' from 'NUTRITION'...
Using metadata for NT_ANT_HAZ_NE2: dimensions with totals = AGE, HEAD_OF_HOUSE, MATERNAL_EDU_LVL, RESIDENCE, SEX, WEALTH_QUINTILE
Note: NT_ANT_HAZ_NE2 - defaults applied; other values are available:
  sex: _T (default); also F M
  age: _T (default); also M0T11 M0T23 M0T5 M12T17 M12T23 M18T23 M24T29 M24T35 M24T59 M30T35 M36T41 M36T47 M42T47 M48T53 M48T59 M54T59 M6T11
  wealth: _T (default); also B20 B40 B60 B80 Q1 Q2 Q3 Q4 Q5 R20 R40 R60 R80
  Select them with the option, e.g. sex = "F", or "ALL" for every value.
Applied filters: sex: _T; age: _T (Default); wealth_quintile: _T (Default); residence: U+R; maternal_edu_lvl: _T (Default); head_of_house: _T (Default).
----------------------------------------------------------------------
 Indicator: NT_ANT_HAZ_NE2  |  Dataflow: NUTRITION
----------------------------------------------------------------------
 Name:         Height-for-age <-2 SD (stunting)
 Description:  Percentage of under-fives falling below minus 2 standard
               deviations (moderate and severe) from the median height-for-age
               of the reference population
 Observations: 14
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
14 rows
```

```r
table(df$iso3, df$residence)
```

```text
     
      R U
  ETH 2 2
  IND 3 3
  NGA 2 2
```

```r
save_csv(df, "05_ex3_by_residence")
```

```text
Saved validation/data/r/05_ex3_by_residence.csv (14 rows)
```

## Example 4: two dimensions at once

Survey stunting by residence and wealth quintile together: urban and rural children in the poorest and richest quintiles, 2015 to 2024.

```r
df <- unicefData(
  indicator = "NT_ANT_HAZ_NE2",
  countries = c("IND", "NGA", "ETH"),
  year = "2015:2024",
  residence = c("U", "R"),
  wealth = c("Q1", "Q5")
)
```

```text
Auto-detected dataflow 'NUTRITION'
Fetching 'NT_ANT_HAZ_NE2' from 'NUTRITION'...
Using metadata for NT_ANT_HAZ_NE2: dimensions with totals = AGE, HEAD_OF_HOUSE, MATERNAL_EDU_LVL, RESIDENCE, SEX, WEALTH_QUINTILE
Note: NT_ANT_HAZ_NE2 - defaults applied; other values are available:
  sex: _T (default); also F M
  age: _T (default); also M0T11 M0T23 M0T5 M12T17 M12T23 M18T23 M24T29 M24T35 M24T59 M30T35 M36T41 M36T47 M42T47 M48T53 M48T59 M54T59 M6T11
  Select them with the option, e.g. sex = "F", or "ALL" for every value.
Applied filters: sex: _T; age: _T (Default); wealth_quintile: Q5+Q1; residence: R+U; maternal_edu_lvl: _T (Default); head_of_house: _T (Default).
----------------------------------------------------------------------
 Indicator: NT_ANT_HAZ_NE2  |  Dataflow: NUTRITION
----------------------------------------------------------------------
 Name:         Height-for-age <-2 SD (stunting)
 Description:  Percentage of under-fives falling below minus 2 standard
               deviations (moderate and severe) from the median height-for-age
               of the reference population
 Observations: 28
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
28 rows
```

```r
table(df$residence, df$wealth_quintile)
```

```text
   
    Q1 Q5
  R  7  7
  U  7  7
```

```r
save_csv(df, "05_ex4_residence_wealth")
```

```text
Saved validation/data/r/05_ex4_residence_wealth.csv (28 rows)
```

## Example 5: every value with ALL

`ALL` keeps every value of a dimension: under-five mortality in Brazil for both sexes and the total, 2015 to 2024.

```r
df <- unicefData(indicator = "CME_MRY0T4", countries = "BRA", year = "2015:2024", sex = "ALL")
```

```text
Auto-detected dataflow 'CME'
Fetching 'CME_MRY0T4' from 'CME'...
Using metadata for CME_MRY0T4: dimensions with totals = SEX, WEALTH_QUINTILE
Note: CME_MRY0T4 - defaults applied; other values are available:
  wealth: _T (default); also Q1 Q2 Q3 Q4 Q5
  Select them with the option, e.g. wealth = "Q1", or "ALL" for every value.
Applied filters: sex: ALL; wealth_quintile: _T (Default).
----------------------------------------------------------------------
 Indicator: CME_MRY0T4  |  Dataflow: CME
----------------------------------------------------------------------
 Name:         Under-five mortality rate
 Description:  Probability of dying between birth and exactly 5 years of age,
               expressed per 1,000 live births
 Observations: 30
----------------------------------------------------------------------
 Tip: unicefInfo("CME_MRY0T4") for full metadata, API query, and disaggregation codes
----------------------------------------------------------------------

  RDM Reference Metadata: CME_MRY0T4
    Probability of dying between birth and exactly 5 years of age, expressed
      per 1,000 live births
    Sector:    Child mortality
    SDG:       yes  (target 3.2.1)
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
30 rows
```

```r
table(df$sex)
```

```text

_T  F  M 
10 10 10 
```

```r
save_csv(df, "05_ex5_all_sex")
```

```text
Saved validation/data/r/05_ex5_all_sex.csv (30 rows)
```

## Example 6: what the defaults leave out

School attendance by functional difficulty (FD_ANAR) in Bangladesh, Cuba and Argentina, 2015 to 2024, with no selection. This indicator has no total for education level or disability, so the defaults keep every education level and take persons without disabilities (PD); the note names the values left out.

```r
df <- unicefData(indicator = "FD_ANAR", countries = c("BGD", "CUB", "ARG"), year = "2015:2024")
```

```text
Auto-detected dataflow 'FUNCTIONAL_DIFF'
Fetching 'FD_ANAR' from 'FUNCTIONAL_DIFF'...
Using metadata for FD_ANAR: dimensions with totals = EDUCATION_LEVEL, ETHNIC_GROUP, RESIDENCE, SEX, WEALTH_QUINTILE
Note: FD_ANAR - defaults applied; other values are available:
  disability: PD (default); also PWD
  Select them with the option, e.g. disability = "PWD", or "ALL" for every value.
Applied filters: sex: _T; wealth_quintile: _T (Default); residence: _T (Default); disability_status: PD (_T not served); ethnic_group: _T (Default).
----------------------------------------------------------------------
 Indicator: FD_ANAR  |  Dataflow: FUNCTIONAL_DIFF
----------------------------------------------------------------------
 Name:         Adjusted net attendance rate (Functional difficulties)
 Observations: 9
----------------------------------------------------------------------
 Tip: unicefInfo("FD_ANAR") for full metadata, API query, and disaggregation codes
----------------------------------------------------------------------
```

```r
cat(nrow(df), "rows\n")
```

```text
9 rows
```

```r
table(df$education_level, df$disability_status)
```

```text
           
            PD
  ISCED11_1  3
  ISCED11_2  3
  ISCED11_3  3
```

```r
save_csv(df, "05_ex6_defaults")
```

```text
Saved validation/data/r/05_ex6_defaults.csv (9 rows)
```

## Example 7: education level and disability

Attendance at primary level (ISCED11_1) for children without (PD) and with (PWD) functional difficulties.

```r
df <- unicefData(
  indicator = "FD_ANAR",
  countries = c("BGD", "CUB", "ARG"),
  year = "2015:2024",
  education_level = "ISCED11_1",
  disability = c("PD", "PWD")
)
```

```text
Auto-detected dataflow 'FUNCTIONAL_DIFF'
Fetching 'FD_ANAR' from 'FUNCTIONAL_DIFF'...
Using metadata for FD_ANAR: dimensions with totals = EDUCATION_LEVEL, ETHNIC_GROUP, RESIDENCE, SEX, WEALTH_QUINTILE
Applied filters: sex: _T; wealth_quintile: _T (Default); residence: _T (Default); education_level: ISCED11_1; disability_status: PD+PWD; ethnic_group: _T (Default).
----------------------------------------------------------------------
 Indicator: FD_ANAR  |  Dataflow: FUNCTIONAL_DIFF
----------------------------------------------------------------------
 Name:         Adjusted net attendance rate (Functional difficulties)
 Observations: 6
----------------------------------------------------------------------
 Tip: unicefInfo("FD_ANAR") for full metadata, API query, and disaggregation codes
----------------------------------------------------------------------
```

```r
cat(nrow(df), "rows\n")
```

```text
6 rows
```

```r
print(as.data.frame(df[, c("iso3", "period", "education_level", "disability_status", "value")]), row.names = FALSE)
```

```text
 iso3 period education_level disability_status value
  BGD   2019       ISCED11_1                PD  78.0
  ARG   2020       ISCED11_1                PD  98.4
  BGD   2019       ISCED11_1               PWD  86.9
  CUB   2019       ISCED11_1               PWD  99.1
  ARG   2020       ISCED11_1               PWD  98.2
  CUB   2019       ISCED11_1                PD  98.1
```

```r
save_csv(df, "05_ex7_disability")
```

```text
Saved validation/data/r/05_ex7_disability.csv (6 rows)
```

---

[← 04 Metadata options](04_metadata_options.md) · [All examples](../README.md) · [06 Dataflow fallback →](06_fallback.md)

