# 04 Metadata options

Add region, income group and indicator name columns to the data.

Rendered with unicefData 3.0.0, Stata 17 (MP)

[All examples](../README.md) · [unicefData README](../../../README.md) · This page in [R](../../../r/examples/output/04_metadata_options.md) · [Python](../../../python/examples/output/04_metadata_options.md) · **Stata**

```stata
local countries "ALB USA BRA IND NGA ETH CHN"
local years "2015:2024"
```

## Example 1: add the region

The latest under-five mortality value for each country, with its UNICEF region.

```stata
unicefdata, indicator(CME_MRY0T4) countries(`countries') year(`years') latest addmeta(region) clear
```

```text
Auto-detected dataflow 'CME'
Fetching page 1...
Note: CME_MRY0T4 - defaults applied; other values are available:
  sex: _T (default); also F M
  wealth: _T (default); also Q1 Q2 Q3 Q4 Q5
  Select them with the option, e.g. sex(F), or ALL for every value.

----------------------------------------------------------------------
 Indicator: CME_MRY0T4  |  Dataflow: CME
----------------------------------------------------------------------
 Name:         Under-five mortality rate
 Description:  Probability of dying between birth and exactly 5 years of age, expressed
 Observations: 7
----------------------------------------------------------------------

Tip: Use unicefdata, info(CME_MRY0T4) for full metadata, API query, and disaggregation codes
----------------------------------------------------------------------

  RDM Reference Metadata: CME_MRY0T4
    Probability of dying between birth and exactly 5 years of age, expressed per 1,000 live births
    Sector:    Child mortality
    SDG:       yes  (target 3.2.1)
    Why it matters
      Mortality rates among young children are a key output indicator for child health and well-being, and, more
      broadly, for social and economic development. This is a closely watched public health indicator because it
      reflects the access of children and communities to basic health interventions such as vaccination, medical
      treatment of infectious diseases and adequate nutrition.
    Concepts
      The under-five mortality rate as defined here is, strictly speaking, not a rate (i.e. the number of deaths
      divided by the number of population at risk during a certain period of time), but a probability of death derived
      from a life table and expressed as a rate per 1000 live births.
    Computation method (paragraph 1 of 5 — fullmetadata for all)
      The UN Inter-agency Group for Child Mortality Estimation (UN IGME) estimates are derived from national data from
      censuses, surveys or vital registration systems. The UN IGME does not use any covariates to derive its
      estimates. It only applies a curve fitting method to good-quality empirical data to derive trend estimates after
      data quality assessment. In most cases, the UN IGME estimates are close to the underlying data. The UN IGME aims
      to minimize the errors for each estimate, harmonize trends over time and produce up-to-date and properly
      assessed estimates. The UN IGME applies the Bayesian B-splines bias-reduction model to empirical data to derive
      trend estimates of under-five mortality for all countries. See references for details.
    Limitations (paragraph 1 of 2 — fullmetadata for all)
      The UN IGME estimates are derived based on national data. Countries often use a single source as their official
      estimates or apply methods different from the UN IGME methods to derive estimates. The differences between the
      UN IGME estimates and national official estimates are usually not large if empirical data has good quality.
    Tip: unicefdata describe, indicator(CME_MRY0T4) for the full RDM record
    RDM record: https://rdmapi.unicef.org/api/indicators/CME_MRY0T4
```

```stata
quietly levelsof iso3
display _N " rows, " r(r) " countries"
```

```text
7 rows, 7 countries
```

```stata
list iso3 country period value region, clean noobs
```

```text
    iso3         country   period       value                        region
     ALB         Albania     2024   9.2270803       Europe and Central Asia
     BRA          Brazil     2024   14.216972   Latin America and Caribbean
     CHN           China     2024    5.723935         East Asia and Pacific
     ETH        Ethiopia     2024   44.504464            Sub-Saharan Africa
     IND           India     2024     26.5799                    South Asia
     NGA         Nigeria     2024   115.64943            Sub-Saharan Africa
     USA   United States     2024   6.4724627                 North America
```

```stata
save_csv 04_ex1_region
```

```text
Saved validation/data/stata/04_ex1_region.csv (7 rows)
```

## Example 2: add the income group

The same data, with the World Bank income group.

```stata
unicefdata, indicator(CME_MRY0T4) countries(`countries') year(`years') latest addmeta(income_group) clear
```

```text
Auto-detected dataflow 'CME'
Fetching page 1...
Note: CME_MRY0T4 - defaults applied; other values are available:
  sex: _T (default); also F M
  wealth: _T (default); also Q1 Q2 Q3 Q4 Q5
  Select them with the option, e.g. sex(F), or ALL for every value.

----------------------------------------------------------------------
 Indicator: CME_MRY0T4  |  Dataflow: CME
----------------------------------------------------------------------
 Name:         Under-five mortality rate
 Description:  Probability of dying between birth and exactly 5 years of age, expressed
 Observations: 7
----------------------------------------------------------------------

Tip: Use unicefdata, info(CME_MRY0T4) for full metadata, API query, and disaggregation codes
----------------------------------------------------------------------

  RDM Reference Metadata: CME_MRY0T4
    Probability of dying between birth and exactly 5 years of age, expressed per 1,000 live births
    Sector:    Child mortality
    SDG:       yes  (target 3.2.1)
    Why it matters
      Mortality rates among young children are a key output indicator for child health and well-being, and, more
      broadly, for social and economic development. This is a closely watched public health indicator because it
      reflects the access of children and communities to basic health interventions such as vaccination, medical
      treatment of infectious diseases and adequate nutrition.
    Concepts
      The under-five mortality rate as defined here is, strictly speaking, not a rate (i.e. the number of deaths
      divided by the number of population at risk during a certain period of time), but a probability of death derived
      from a life table and expressed as a rate per 1000 live births.
    Computation method (paragraph 1 of 5 — fullmetadata for all)
      The UN Inter-agency Group for Child Mortality Estimation (UN IGME) estimates are derived from national data from
      censuses, surveys or vital registration systems. The UN IGME does not use any covariates to derive its
      estimates. It only applies a curve fitting method to good-quality empirical data to derive trend estimates after
      data quality assessment. In most cases, the UN IGME estimates are close to the underlying data. The UN IGME aims
      to minimize the errors for each estimate, harmonize trends over time and produce up-to-date and properly
      assessed estimates. The UN IGME applies the Bayesian B-splines bias-reduction model to empirical data to derive
      trend estimates of under-five mortality for all countries. See references for details.
    Limitations (paragraph 1 of 2 — fullmetadata for all)
      The UN IGME estimates are derived based on national data. Countries often use a single source as their official
      estimates or apply methods different from the UN IGME methods to derive estimates. The differences between the
      UN IGME estimates and national official estimates are usually not large if empirical data has good quality.
    Tip: unicefdata describe, indicator(CME_MRY0T4) for the full RDM record
    RDM record: https://rdmapi.unicef.org/api/indicators/CME_MRY0T4
```

```stata
quietly levelsof iso3
display _N " rows, " r(r) " countries"
```

```text
7 rows, 7 countries
```

```stata
list iso3 country period value income_group, clean noobs
```

```text
    iso3         country   period       value          income_group
     ALB         Albania     2024   9.2270803   Upper middle income
     BRA          Brazil     2024   14.216972   Upper middle income
     CHN           China     2024    5.723935   Upper middle income
     ETH        Ethiopia     2024   44.504464            Low income
     IND           India     2024     26.5799   Lower middle income
     NGA         Nigeria     2024   115.64943   Lower middle income
     USA   United States     2024   6.4724627           High income
```

```stata
save_csv 04_ex2_income
```

```text
Saved validation/data/stata/04_ex2_income.csv (7 rows)
```

## Example 3: add the indicator name

Under-five mortality (CME_MRY0T4) and neonatal mortality (CME_MRM0), with the name of each indicator.

```stata
unicefdata, indicator(CME_MRY0T4 CME_MRM0) countries(`countries') year(`years') latest ///
    addmeta(indicator_name) clear
```

```text
Note: CME_MRY0T4 CME_MRM0 - defaults applied; other values are available:
  sex: _T (default); also F M
  wealth: _T (default); also Q1 Q2 Q3 Q4 Q5
  Select them with the option, e.g. sex(F), or ALL for every value.

----------------------------------------------------------------------
Retrieved 2 indicators from dataflow CME
----------------------------------------------------------------------
 Observations: 14
----------------------------------------------------------------------

  RDM Reference Metadata: CME_MRY0T4
    Probability of dying between birth and exactly 5 years of age, expressed per 1,000 live births
    Sector:    Child mortality
    SDG:       yes  (target 3.2.1)
    Why it matters
      Mortality rates among young children are a key output indicator for child health and well-being, and, more
      broadly, for social and economic development. This is a closely watched public health indicator because it
      reflects the access of children and communities to basic health interventions such as vaccination, medical
      treatment of infectious diseases and adequate nutrition.
    Concepts
      The under-five mortality rate as defined here is, strictly speaking, not a rate (i.e. the number of deaths
      divided by the number of population at risk during a certain period of time), but a probability of death derived
      from a life table and expressed as a rate per 1000 live births.
    Computation method (paragraph 1 of 5 — fullmetadata for all)
      The UN Inter-agency Group for Child Mortality Estimation (UN IGME) estimates are derived from national data from
      censuses, surveys or vital registration systems. The UN IGME does not use any covariates to derive its
      estimates. It only applies a curve fitting method to good-quality empirical data to derive trend estimates after
      data quality assessment. In most cases, the UN IGME estimates are close to the underlying data. The UN IGME aims
      to minimize the errors for each estimate, harmonize trends over time and produce up-to-date and properly
      assessed estimates. The UN IGME applies the Bayesian B-splines bias-reduction model to empirical data to derive
      trend estimates of under-five mortality for all countries. See references for details.
    Limitations (paragraph 1 of 2 — fullmetadata for all)
      The UN IGME estimates are derived based on national data. Countries often use a single source as their official
      estimates or apply methods different from the UN IGME methods to derive estimates. The differences between the
      UN IGME estimates and national official estimates are usually not large if empirical data has good quality.
    Tip: unicefdata describe, indicator(CME_MRY0T4) for the full RDM record
    RDM record: https://rdmapi.unicef.org/api/indicators/CME_MRY0T4

  RDM Reference Metadata: CME_MRM0
    The neonatal mortality rate is the probability that a child born in a specific year or period will die during the
      first 28 completed days of life if subject ...
    Sector:    Child mortality
    SDG:       yes  (target 3.2.2)
    Why it matters
      Mortality rates among young children are a key output indicator for child health and well-being, and, more
      broadly, for social and economic development. This is a closely watched public health indicator because it
      reflects the access of children and communities to basic health interventions such as vaccination, medical
      treatment of infectious diseases and adequate nutrition.
    Computation method (paragraph 1 of 5 — fullmetadata for all)
      The UN Inter-agency Group for Child Mortality Estimation (UN IGME) estimates are derived from nationally
      representative data from censuses, surveys or vital registration systems. The UN IGME does not use any
      covariates to derive its estimates. It only applies a curve fitting method to good-quality empirical data to
      derive trend estimates after data quality assessment. In most cases, the UN IGME estimates are close to the
      underlying data. The UN IGME aims to minimize the errors for each estimate, harmonize trends over time and
      produce up-to-date and properly assessed estimates. The UN IGME produces neonatal mortality rate estimates with
      a Bayesian spline regression model which models the ratio of neonatal mortality rate / (under-five mortality
      rate - neonatal mortality rate). Estimates of NMR are obtained by recombining the estimates of the ratio with
      the UN IGME-estimated under-five mortality rate. See the references for details.
    Limitations (paragraph 1 of 2 — fullmetadata for all)
      The UN IGME estimates are derived based on national data. Countries often use a single source as their official
      estimates or apply methods different from the UN IGME methods to derive estimates. The differences between the
      UN IGME estimates and national official estimates are usually not large if empirical data has good quality.
    Tip: unicefdata describe, indicator(CME_MRM0) for the full RDM record
    RDM record: https://rdmapi.unicef.org/api/indicators/CME_MRM0
```

```stata
quietly levelsof iso3
display _N " rows, " r(r) " countries"
```

```text
14 rows, 7 countries
```

```stata
list iso3 indicator indicator_name period value, clean noobs
```

```text
    iso3    indicator              indicator_name   period       value
     ALB     CME_MRM0     Neonatal mortality rate     2024   6.7351942
     ALB   CME_MRY0T4   Under-five mortality rate     2024   9.2270803
     BRA     CME_MRM0     Neonatal mortality rate     2024   7.1249733
     BRA   CME_MRY0T4   Under-five mortality rate     2024   14.216972
     CHN     CME_MRM0     Neonatal mortality rate     2024   2.5942643
     CHN   CME_MRY0T4   Under-five mortality rate     2024   5.7239351
     ETH     CME_MRM0     Neonatal mortality rate     2024    25.23151
     ETH   CME_MRY0T4   Under-five mortality rate     2024   44.504463
     IND     CME_MRM0     Neonatal mortality rate     2024   16.659252
     IND   CME_MRY0T4   Under-five mortality rate     2024   26.579901
     NGA     CME_MRM0     Neonatal mortality rate     2024   39.045723
     NGA   CME_MRY0T4   Under-five mortality rate     2024   115.64944
     USA     CME_MRM0     Neonatal mortality rate     2024   3.6523848
     USA   CME_MRY0T4   Under-five mortality rate     2024   6.4724627
```

```stata
save_csv 04_ex3_indicator_name
```

```text
Saved validation/data/stata/04_ex3_indicator_name.csv (14 rows)
```

## Example 4: several at once

The region, the income group and the indicator name together.

```stata
unicefdata, indicator(CME_MRY0T4) countries(`countries') year(`years') latest ///
    addmeta(region income_group indicator_name) clear
```

```text
Auto-detected dataflow 'CME'
Fetching page 1...
Note: CME_MRY0T4 - defaults applied; other values are available:
  sex: _T (default); also F M
  wealth: _T (default); also Q1 Q2 Q3 Q4 Q5
  Select them with the option, e.g. sex(F), or ALL for every value.

----------------------------------------------------------------------
 Indicator: CME_MRY0T4  |  Dataflow: CME
----------------------------------------------------------------------
 Name:         Under-five mortality rate
 Description:  Probability of dying between birth and exactly 5 years of age, expressed
 Observations: 7
----------------------------------------------------------------------

Tip: Use unicefdata, info(CME_MRY0T4) for full metadata, API query, and disaggregation codes
----------------------------------------------------------------------

  RDM Reference Metadata: CME_MRY0T4
    Probability of dying between birth and exactly 5 years of age, expressed per 1,000 live births
    Sector:    Child mortality
    SDG:       yes  (target 3.2.1)
    Why it matters
      Mortality rates among young children are a key output indicator for child health and well-being, and, more
      broadly, for social and economic development. This is a closely watched public health indicator because it
      reflects the access of children and communities to basic health interventions such as vaccination, medical
      treatment of infectious diseases and adequate nutrition.
    Concepts
      The under-five mortality rate as defined here is, strictly speaking, not a rate (i.e. the number of deaths
      divided by the number of population at risk during a certain period of time), but a probability of death derived
      from a life table and expressed as a rate per 1000 live births.
    Computation method (paragraph 1 of 5 — fullmetadata for all)
      The UN Inter-agency Group for Child Mortality Estimation (UN IGME) estimates are derived from national data from
      censuses, surveys or vital registration systems. The UN IGME does not use any covariates to derive its
      estimates. It only applies a curve fitting method to good-quality empirical data to derive trend estimates after
      data quality assessment. In most cases, the UN IGME estimates are close to the underlying data. The UN IGME aims
      to minimize the errors for each estimate, harmonize trends over time and produce up-to-date and properly
      assessed estimates. The UN IGME applies the Bayesian B-splines bias-reduction model to empirical data to derive
      trend estimates of under-five mortality for all countries. See references for details.
    Limitations (paragraph 1 of 2 — fullmetadata for all)
      The UN IGME estimates are derived based on national data. Countries often use a single source as their official
      estimates or apply methods different from the UN IGME methods to derive estimates. The differences between the
      UN IGME estimates and national official estimates are usually not large if empirical data has good quality.
    Tip: unicefdata describe, indicator(CME_MRY0T4) for the full RDM record
    RDM record: https://rdmapi.unicef.org/api/indicators/CME_MRY0T4
```

```stata
quietly levelsof iso3
display _N " rows, " r(r) " countries"
```

```text
7 rows, 7 countries
```

```stata
list iso3 period value region income_group indicator_name, clean noobs
```

```text
    iso3   period       value                        region          income_group              indicator_name
     ALB     2024   9.2270803       Europe and Central Asia   Upper middle income   Under-five mortality rate
     BRA     2024   14.216972   Latin America and Caribbean   Upper middle income   Under-five mortality rate
     CHN     2024    5.723935         East Asia and Pacific   Upper middle income   Under-five mortality rate
     ETH     2024   44.504464            Sub-Saharan Africa            Low income   Under-five mortality rate
     IND     2024     26.5799                    South Asia   Lower middle income   Under-five mortality rate
     NGA     2024   115.64943            Sub-Saharan Africa   Lower middle income   Under-five mortality rate
     USA     2024   6.4724627                 North America           High income   Under-five mortality rate
```

```stata
save_csv 04_ex4_multiple
```

```text
Saved validation/data/stata/04_ex4_multiple.csv (7 rows)
```

## Example 5: essential columns only

Every year from 2015 to 2024, keeping only the essential columns.

```stata
unicefdata, indicator(CME_MRY0T4) countries(`countries') year(`years') simplify clear
```

```text
Auto-detected dataflow 'CME'
Fetching page 1...
Note: CME_MRY0T4 - defaults applied; other values are available:
  sex: _T (default); also F M
  wealth: _T (default); also Q1 Q2 Q3 Q4 Q5
  Select them with the option, e.g. sex(F), or ALL for every value.

----------------------------------------------------------------------
 Indicator: CME_MRY0T4  |  Dataflow: CME
----------------------------------------------------------------------
 Name:         Under-five mortality rate
 Description:  Probability of dying between birth and exactly 5 years of age, expressed
 Observations: 70
----------------------------------------------------------------------

Tip: Use unicefdata, info(CME_MRY0T4) for full metadata, API query, and disaggregation codes
----------------------------------------------------------------------

  RDM Reference Metadata: CME_MRY0T4
    Probability of dying between birth and exactly 5 years of age, expressed per 1,000 live births
    Sector:    Child mortality
    SDG:       yes  (target 3.2.1)
    Why it matters
      Mortality rates among young children are a key output indicator for child health and well-being, and, more
      broadly, for social and economic development. This is a closely watched public health indicator because it
      reflects the access of children and communities to basic health interventions such as vaccination, medical
      treatment of infectious diseases and adequate nutrition.
    Concepts
      The under-five mortality rate as defined here is, strictly speaking, not a rate (i.e. the number of deaths
      divided by the number of population at risk during a certain period of time), but a probability of death derived
      from a life table and expressed as a rate per 1000 live births.
    Computation method (paragraph 1 of 5 — fullmetadata for all)
      The UN Inter-agency Group for Child Mortality Estimation (UN IGME) estimates are derived from national data from
      censuses, surveys or vital registration systems. The UN IGME does not use any covariates to derive its
      estimates. It only applies a curve fitting method to good-quality empirical data to derive trend estimates after
      data quality assessment. In most cases, the UN IGME estimates are close to the underlying data. The UN IGME aims
      to minimize the errors for each estimate, harmonize trends over time and produce up-to-date and properly
      assessed estimates. The UN IGME applies the Bayesian B-splines bias-reduction model to empirical data to derive
      trend estimates of under-five mortality for all countries. See references for details.
    Limitations (paragraph 1 of 2 — fullmetadata for all)
      The UN IGME estimates are derived based on national data. Countries often use a single source as their official
      estimates or apply methods different from the UN IGME methods to derive estimates. The differences between the
      UN IGME estimates and national official estimates are usually not large if empirical data has good quality.
    Tip: unicefdata describe, indicator(CME_MRY0T4) for the full RDM record
    RDM record: https://rdmapi.unicef.org/api/indicators/CME_MRY0T4
```

```stata
quietly levelsof iso3
display _N " rows, " r(r) " countries"
```

```text
70 rows, 7 countries
```

```stata
describe, simple
```

```text
iso3         country      period       geo_type     indicator    value        lower_bound  upper_bound
```

```stata
list if _n <= 5, clean noobs
```

```text
    iso3   country   period   geo_type    indicator       value   lower_b~d   upper_b~d
     ALB   Albania     2015    country   CME_MRY0T4   9.5862629   9.2335222   9.9579279
     ALB   Albania     2016    country   CME_MRY0T4   9.4007527   9.0515377    9.777689
     ALB   Albania     2017    country   CME_MRY0T4    9.336307   8.9824548   9.7257992
     ALB   Albania     2018    country   CME_MRY0T4   9.3443141   8.9593664   9.7535833
     ALB   Albania     2019    country   CME_MRY0T4   9.3866696   8.9454768   9.8438989
```

```stata
save_csv 04_ex5_simplify
```

```text
Saved validation/data/stata/04_ex5_simplify.csv (70 rows)
```

---

[← 03 Data formats](03_data_formats.md) · [All examples](../README.md) · [05 Disaggregation →](05_disaggregation.md)
