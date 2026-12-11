# 00 Quick start

Fetch data with one call: one or several indicators, for the countries and years you choose.

Rendered with unicefData 3.0.0, R 4.6.1.

[All examples](../README.md) · [unicefData README](../../../README.md) · This page in **R** · [Python](../../../python/examples/output/00_quick_start.md) · [Stata](../../../stata/examples/output/00_quick_start.md)

```r
source("_setup.R")
```

## Example 1: one indicator, three countries

Under-five mortality (CME_MRY0T4) for Albania, the United States and Brazil, 2015 to 2023.

```r
df <- unicefData(
  indicator = "CME_MRY0T4",
  countries = c("ALB", "USA", "BRA"),
  year = "2015:2023"
)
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
 Observations: 27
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
cat(nrow(df), "rows,", length(unique(df$iso3)), "countries\n")
```

```text
27 rows, 3 countries
```

```r
head(df[, c("iso3", "country", "indicator", "period", "value")])
```

```text
# A tibble: 6 × 5
  iso3  country indicator  period value
  <chr> <chr>   <chr>       <dbl> <dbl>
1 ALB   Albania CME_MRY0T4   2015  9.59
2 ALB   Albania CME_MRY0T4   2016  9.40
3 ALB   Albania CME_MRY0T4   2017  9.34
4 ALB   Albania CME_MRY0T4   2018  9.34
5 ALB   Albania CME_MRY0T4   2019  9.39
6 ALB   Albania CME_MRY0T4   2020  9.44
```

```r
save_csv(df, "00_ex1_mortality")
```

```text
Saved validation/data/r/00_ex1_mortality.csv (27 rows)
```

## Example 2: two indicators

Neonatal (CME_MRM0) and under-five (CME_MRY0T4) mortality for the same countries, 2020 to 2023.

```r
df <- unicefData(
  indicator = c("CME_MRM0", "CME_MRY0T4"),
  countries = c("ALB", "USA", "BRA"),
  year = "2020:2023"
)
```

```text
Auto-detected dataflow 'CME'
Fetching 'CME_MRM0' from 'CME'...
Auto-detected dataflow 'CME'
Fetching 'CME_MRY0T4' from 'CME'...
Note: this indicator - defaults applied; other values are available:
  sex: _T (default); also F M
  wealth: _T (default); also Q1 Q2 Q3 Q4 Q5
  Select them with the option, e.g. sex = "F", or "ALL" for every value.
Applied filters: sex: _T; wealth_quintile: _T (Default).
----------------------------------------------------------------------
Retrieved 2 indicators from dataflow CME
----------------------------------------------------------------------
 Observations: 24
----------------------------------------------------------------------

  RDM Reference Metadata: CME_MRM0
    The neonatal mortality rate is the probability that a child born in a
      specific year or period will die during the first 28 completed days of
      life if subject ...
    Sector:    Child mortality
    SDG:       yes  (target 3.2.2)
    Why it matters
      Mortality rates among young children are a key output indicator for
      child health and well-being, and, more broadly, for social and economic
      development. This is a closely watched public health indicator because
      it reflects the access of children and communities to basic health
      interventions such as vaccination, medical treatment of infectious
      diseases and adequate nutrition.
    Computation method (paragraph 1 of 5 - fullmetadata = TRUE for all)
      The UN Inter-agency Group for Child Mortality Estimation (UN IGME)
      estimates are derived from nationally representative data from censuses,
      surveys or vital registration systems. The UN IGME does not use any
      covariates to derive its estimates. It only applies a curve fitting
      method to good-quality empirical data to derive trend estimates after
      data quality assessment. In most cases, the UN IGME estimates are close
      to the underlying data. The UN IGME aims to minimize the errors for each
      estimate, harmonize trends over time and produce up-to-date and properly
      assessed estimates. The UN IGME produces neonatal mortality rate
      estimates with a Bayesian spline regression model which models the ratio
      of neonatal mortality rate / (under-five mortality rate - neonatal
      mortality rate). Estimates of NMR are obtained by recombining the
      estimates of the ratio with the UN IGME-estimated under-five mortality
      rate. See the references for details.
    Limitations (paragraph 1 of 2 - fullmetadata = TRUE for all)
      The UN IGME estimates are derived based on national data. Countries
      often use a single source as their official estimates or apply methods
      different from the UN IGME methods to derive estimates. The differences
      between the UN IGME estimates and national official estimates are
      usually not large if empirical data has good quality.
    Tip: unicefDescribe("CME_MRM0") for the full RDM record
    RDM record: https://rdmapi.unicef.org/api/indicators/CME_MRM0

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
cat(nrow(df), "rows,", length(unique(df$iso3)), "countries\n")
```

```text
24 rows, 3 countries
```

```r
head(df[, c("iso3", "country", "indicator", "period", "value")])
```

```text
# A tibble: 6 × 5
  iso3  country       indicator period value
  <chr> <chr>         <chr>      <dbl> <dbl>
1 ALB   Albania       CME_MRM0    2020  7.19
2 ALB   Albania       CME_MRM0    2021  7.13
3 ALB   Albania       CME_MRM0    2022  7.00
4 ALB   Albania       CME_MRM0    2023  6.87
5 USA   United States CME_MRM0    2020  3.64
6 USA   United States CME_MRM0    2021  3.52
```

```r
save_csv(df, "00_ex2_multiple")
```

```text
Saved validation/data/r/00_ex2_multiple.csv (24 rows)
```

## Example 3: stunting

Stunting among children under five (NT_ANT_HAZ_NE2_MOD) for Afghanistan, India and Nigeria, 2015 to 2024.

```r
df <- unicefData(
  indicator = "NT_ANT_HAZ_NE2_MOD",
  countries = c("AFG", "IND", "NGA"),
  year = "2015:2024"
)
```

```text
Auto-detected dataflow 'NUTRITION'
Fetching 'NT_ANT_HAZ_NE2_MOD' from 'NUTRITION'...
Using metadata for NT_ANT_HAZ_NE2_MOD: dimensions with totals = AGE, HEAD_OF_HOUSE, MATERNAL_EDU_LVL, RESIDENCE, SEX, WEALTH_QUINTILE
Note: NT_ANT_HAZ_NE2_MOD - defaults applied; other values are available:
  sex: _T (default); also F M
  Select them with the option, e.g. sex = "F", or "ALL" for every value.
Applied filters: sex: _T; wealth_quintile: _T (Default); residence: _T (Default); maternal_edu_lvl: _T (Default); head_of_house: _T (Default).
----------------------------------------------------------------------
 Indicator: NT_ANT_HAZ_NE2_MOD  |  Dataflow: NUTRITION
----------------------------------------------------------------------
 Name:         Height-for-age <-2 SD (stunting), Modeled Estimates
 Description:  Percentage of under-fives falling below minus 2 standard
               deviations (moderate and severe) from the median height-for-age
               of the reference population
 Observations: 30
----------------------------------------------------------------------
 Tip: unicefInfo("NT_ANT_HAZ_NE2_MOD") for full metadata, API query, and disaggregation codes
----------------------------------------------------------------------

  RDM Reference Metadata: NT_ANT_HAZ_NE2_MOD
    Percentage of under-fives falling below minus 2 standard deviations
      (moderate and severe) from the median height-for-age of the reference
      population
    Sector:    Nutrition > Anthropometry > Child Anthropometry
    SDG:       yes
    Tip: unicefDescribe("NT_ANT_HAZ_NE2_MOD") for the full RDM record
    RDM record: https://rdmapi.unicef.org/api/indicators/NT_ANT_HAZ_NE2_MOD
```

```r
cat(nrow(df), "rows,", length(unique(df$iso3)), "countries\n")
```

```text
30 rows, 3 countries
```

```r
head(df[, c("iso3", "country", "indicator", "period", "value")])
```

```text
# A tibble: 6 × 5
  iso3  country indicator          period value
  <chr> <chr>   <chr>               <dbl> <dbl>
1 NGA   Nigeria NT_ANT_HAZ_NE2_MOD   2015  35.8
2 NGA   Nigeria NT_ANT_HAZ_NE2_MOD   2016  35.4
3 NGA   Nigeria NT_ANT_HAZ_NE2_MOD   2017  34.9
4 NGA   Nigeria NT_ANT_HAZ_NE2_MOD   2018  34.4
5 NGA   Nigeria NT_ANT_HAZ_NE2_MOD   2019  33.9
6 NGA   Nigeria NT_ANT_HAZ_NE2_MOD   2020  33.5
```

```r
save_csv(df, "00_ex3_stunting")
```

```text
Saved validation/data/r/00_ex3_stunting.csv (30 rows)
```

## Example 4: immunisation

DTP3 coverage (IM_DTP3) for Nigeria, Kenya and South Africa, 2015 to 2023.

```r
df <- unicefData(
  indicator = "IM_DTP3",
  countries = c("NGA", "KEN", "ZAF"),
  year = "2015:2023"
)
```

```text
Auto-detected dataflow 'IMMUNISATION'
Fetching 'IM_DTP3' from 'IMMUNISATION'...
Using metadata for IM_DTP3: dimensions with totals = 
----------------------------------------------------------------------
 Indicator: IM_DTP3  |  Dataflow: IMMUNISATION
----------------------------------------------------------------------
 Name:         Percentage of surviving infants who received the third dose of DTP-containing vaccine
 Description:  Percentage of surviving infants who received three doses of
               diphtheria, pertussis and tetanus vaccine
 Observations: 27
----------------------------------------------------------------------
 Tip: unicefInfo("IM_DTP3") for full metadata, API query, and disaggregation codes
----------------------------------------------------------------------

  RDM Reference Metadata: IM_DTP3
    Percentage of surviving infants who received three doses of diphtheria,
      pertussis and tetanus vaccine
    Sector:    Immunization
    Tip: unicefDescribe("IM_DTP3") for the full RDM record
    RDM record: https://rdmapi.unicef.org/api/indicators/IM_DTP3
```

```r
cat(nrow(df), "rows,", length(unique(df$iso3)), "countries\n")
```

```text
27 rows, 3 countries
```

```r
head(df[, c("iso3", "country", "indicator", "period", "value")])
```

```text
# A tibble: 6 × 5
  iso3  country indicator period value
  <chr> <chr>   <chr>      <dbl> <dbl>
1 NGA   Nigeria IM_DTP3     2015    42
2 NGA   Nigeria IM_DTP3     2016    53
3 NGA   Nigeria IM_DTP3     2017    55
4 NGA   Nigeria IM_DTP3     2018    61
5 NGA   Nigeria IM_DTP3     2019    66
6 NGA   Nigeria IM_DTP3     2020    62
```

```r
save_csv(df, "00_ex4_immunization")
```

```text
Saved validation/data/r/00_ex4_immunization.csv (27 rows)
```

## Example 5: every country

Leave out the countries to get every country (and the published aggregates), here for 2020 to 2024.

```r
df <- unicefData(
  indicator = "CME_MRY0T4",
  year = "2020:2024"
)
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
 Observations: 1345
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
cat(nrow(df), "rows,", length(unique(df$iso3)), "countries\n")
```

```text
1345 rows, 269 countries
```

```r
head(df[, c("iso3", "country", "indicator", "period", "value")])
```

```text
# A tibble: 6 × 5
  iso3  country         indicator  period value
  <chr> <chr>           <chr>       <dbl> <dbl>
1 PHL   Philippines     CME_MRY0T4   2020  28.0
2 PHL   Philippines     CME_MRY0T4   2021  27.9
3 PHL   Philippines     CME_MRY0T4   2022  27.5
4 PHL   Philippines     CME_MRY0T4   2023  27.0
5 PHL   Philippines     CME_MRY0T4   2024  26.5
6 SLB   Solomon Islands CME_MRY0T4   2020  22.5
```

```r
save_csv(df, "00_ex5_all_countries")
```

```text
Saved validation/data/r/00_ex5_all_countries.csv (1345 rows)
```

---

[All examples](../README.md) · [01 Indicator discovery →](01_indicator_discovery.md)

