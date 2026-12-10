# 04 Metadata options

Add region, income group and indicator name columns to the data.

Rendered with unicefData 3.0.0, R 4.6.1.

[All examples](../README.md) · [unicefData README](../../../README.md) · This page in **R** · [Python](../../../python/examples/output/04_metadata_options.md) · [Stata](../../../stata/examples/output/04_metadata_options.md)

```r
source("_setup.R")

countries <- c("ALB", "USA", "BRA", "IND", "NGA", "ETH", "CHN")
```

## Example 1: add the region

The latest under-five mortality value per country, with the UNICEF region.

```r
df <- unicefData(
  indicator = "CME_MRY0T4",
  countries = countries,
  year = "2015:2024",
  latest = TRUE,
  add_metadata = "region"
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
 Observations: 7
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
7 rows
```

```r
df[, c("iso3", "country", "period", "value", "region")]
```

```text
# A tibble: 7 × 5
  iso3  country       period  value region                     
  <chr> <chr>          <dbl>  <dbl> <chr>                      
1 NGA   Nigeria         2024 116.   Sub-Saharan Africa         
2 ALB   Albania         2024   9.23 Europe and Central Asia    
3 IND   India           2024  26.6  South Asia                 
4 ETH   Ethiopia        2024  44.5  Sub-Saharan Africa         
5 CHN   China           2024   5.72 East Asia and Pacific      
6 USA   United States   2024   6.47 North America              
7 BRA   Brazil          2024  14.2  Latin America and Caribbean
```

```r
save_csv(df, "04_ex1_region")
```

```text
Saved validation/data/r/04_ex1_region.csv (7 rows)
```

## Example 2: add the income group

The same, with the World Bank income group.

```r
df <- unicefData(
  indicator = "CME_MRY0T4",
  countries = countries,
  year = "2015:2024",
  latest = TRUE,
  add_metadata = "income_group"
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
 Observations: 7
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
7 rows
```

```r
df[, c("iso3", "country", "period", "value", "income_group")]
```

```text
# A tibble: 7 × 5
  iso3  country       period  value income_group       
  <chr> <chr>          <dbl>  <dbl> <chr>              
1 NGA   Nigeria         2024 116.   Lower middle income
2 ALB   Albania         2024   9.23 Upper middle income
3 IND   India           2024  26.6  Lower middle income
4 ETH   Ethiopia        2024  44.5  Low income         
5 CHN   China           2024   5.72 Upper middle income
6 USA   United States   2024   6.47 High income        
7 BRA   Brazil          2024  14.2  Upper middle income
```

```r
save_csv(df, "04_ex2_income")
```

```text
Saved validation/data/r/04_ex2_income.csv (7 rows)
```

## Example 3: add the indicator name

Under-five (CME_MRY0T4) and neonatal (CME_MRM0) mortality, with the name of each indicator.

```r
df <- unicefData(
  indicator = c("CME_MRY0T4", "CME_MRM0"),
  countries = countries,
  year = "2015:2024",
  latest = TRUE,
  add_metadata = "indicator_name"
)
```

```text
Auto-detected dataflow 'CME'
Fetching 'CME_MRY0T4' from 'CME'...
Auto-detected dataflow 'CME'
Fetching 'CME_MRM0' from 'CME'...
Note: this indicator - defaults applied; other values are available:
  sex: _T (default); also F M
  wealth: _T (default); also Q1 Q2 Q3 Q4 Q5
  Select them with the option, e.g. sex = "F", or "ALL" for every value.
Applied filters: sex: _T; wealth_quintile: _T (Default).
----------------------------------------------------------------------
Retrieved 2 indicators from dataflow CME
----------------------------------------------------------------------
 Observations: 14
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
```

```r
cat(nrow(df), "rows\n")
```

```text
14 rows
```

```r
df[, c("iso3", "indicator", "indicator_name", "period", "value")]
```

```text
# A tibble: 14 × 5
   iso3  indicator  indicator_name            period  value
   <chr> <chr>      <chr>                      <dbl>  <dbl>
 1 NGA   CME_MRY0T4 Under-five mortality rate   2024 116.  
 2 ALB   CME_MRY0T4 Under-five mortality rate   2024   9.23
 3 IND   CME_MRY0T4 Under-five mortality rate   2024  26.6 
 4 ETH   CME_MRY0T4 Under-five mortality rate   2024  44.5 
 5 CHN   CME_MRY0T4 Under-five mortality rate   2024   5.72
 6 USA   CME_MRY0T4 Under-five mortality rate   2024   6.47
 7 BRA   CME_MRY0T4 Under-five mortality rate   2024  14.2 
 8 ALB   CME_MRM0   Neonatal mortality rate     2024   6.74
 9 ETH   CME_MRM0   Neonatal mortality rate     2024  25.2 
10 IND   CME_MRM0   Neonatal mortality rate     2024  16.7 
11 CHN   CME_MRM0   Neonatal mortality rate     2024   2.59
12 USA   CME_MRM0   Neonatal mortality rate     2024   3.65
13 BRA   CME_MRM0   Neonatal mortality rate     2024   7.12
14 NGA   CME_MRM0   Neonatal mortality rate     2024  39.0 
```

```r
save_csv(df, "04_ex3_indicator_name")
```

```text
Saved validation/data/r/04_ex3_indicator_name.csv (14 rows)
```

## Example 4: several at once

The region, the income group and the indicator name together.

```r
df <- unicefData(
  indicator = "CME_MRY0T4",
  countries = countries,
  year = "2015:2024",
  latest = TRUE,
  add_metadata = c("region", "income_group", "indicator_name")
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
 Observations: 7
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
7 rows
```

```r
df[, c("iso3", "value", "region", "income_group", "indicator_name")]
```

```text
# A tibble: 7 × 5
  iso3   value region                      income_group        indicator_name   
  <chr>  <dbl> <chr>                       <chr>               <chr>            
1 NGA   116.   Sub-Saharan Africa          Lower middle income Under-five morta…
2 ALB     9.23 Europe and Central Asia     Upper middle income Under-five morta…
3 IND    26.6  South Asia                  Lower middle income Under-five morta…
4 ETH    44.5  Sub-Saharan Africa          Low income          Under-five morta…
5 CHN     5.72 East Asia and Pacific       Upper middle income Under-five morta…
6 USA     6.47 North America               High income         Under-five morta…
7 BRA    14.2  Latin America and Caribbean Upper middle income Under-five morta…
```

```r
save_csv(df, "04_ex4_multiple")
```

```text
Saved validation/data/r/04_ex4_multiple.csv (7 rows)
```

## Example 5: essential columns only

simplify keeps only the essential columns.

```r
df <- unicefData(
  indicator = "CME_MRY0T4",
  countries = countries,
  year = "2015:2024",
  simplify = TRUE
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
 Observations: 70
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
cat(nrow(df), "rows,", ncol(df), "columns\n")
```

```text
70 rows, 6 columns
```

```r
names(df)
```

```text
[1] "iso3"           "country"        "indicator"      "period"        
[5] "value"          "indicator_name"
```

```r
head(df)
```

```text
# A tibble: 6 × 6
  iso3  country indicator  period value indicator_name
  <chr> <chr>   <chr>       <dbl> <dbl> <chr>         
1 NGA   Nigeria CME_MRY0T4   2015  118. <NA>          
2 NGA   Nigeria CME_MRY0T4   2016  117. <NA>          
3 NGA   Nigeria CME_MRY0T4   2017  117. <NA>          
4 NGA   Nigeria CME_MRY0T4   2018  117. <NA>          
5 NGA   Nigeria CME_MRY0T4   2019  117. <NA>          
6 NGA   Nigeria CME_MRY0T4   2020  117. <NA>          
```

```r
save_csv(df, "04_ex5_simplify")
```

```text
Saved validation/data/r/04_ex5_simplify.csv (70 rows)
```

---

[← 03 Data formats](03_data_formats.md) · [All examples](../README.md) · [05 Disaggregation →](05_disaggregation.md)

