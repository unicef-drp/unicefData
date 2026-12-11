# 03 Data formats

The same data in long and wide layouts, only the latest or most recent values, and every value as the API serves it.

Rendered with unicefData 3.0.0, Stata 17 (MP)

[All examples](../README.md) · [unicefData README](../../../README.md) · This page in [R](../../../r/examples/output/03_data_formats.md) · [Python](../../../python/examples/output/03_data_formats.md) · **Stata**

```stata
local countries "ALB USA BRA IND NGA"
local years "2015:2024"
```

## Example 1: long (the default)

One row per country and year.

```stata
unicefdata, indicator(CME_MRY0T4) countries(`countries') year(`years') long clear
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
 Observations: 50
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
50 rows, 5 countries
```

```stata
list iso3 country indicator period value if _n <= 5, clean noobs
```

```text
    iso3   country    indicator   period       value
     ALB   Albania   CME_MRY0T4     2015   9.5862629
     ALB   Albania   CME_MRY0T4     2016   9.4007527
     ALB   Albania   CME_MRY0T4     2017    9.336307
     ALB   Albania   CME_MRY0T4     2018   9.3443141
     ALB   Albania   CME_MRY0T4     2019   9.3866696
```

```stata
save_csv 03_ex1_long
```

```text
Saved validation/data/stata/03_ex1_long.csv (50 rows)
```

## Example 2: wide, years as columns

One row per country, one column per year.

```stata
unicefdata, indicator(CME_MRY0T4) countries(`countries') year(`years') wide clear
```

```text
Auto-detected dataflow 'CME'
Fetching page 1...
Note: CME_MRY0T4 - defaults applied; other values are available:
  sex: _T (default); also F M
  wealth: _T (default); also Q1 Q2 Q3 Q4 Q5
  Select them with the option, e.g. sex(F), or ALL for every value.

Note: wide returns years as columns (time-series format).
      Other options: wide_indicators (indicators as columns),
                     wide_attributes(var) (disaggregation dimension as columns)
      Valid dimensions for wide_attributes(): sex, age, wealth, residence, maternal_edu


----------------------------------------------------------------------
 Indicator: CME_MRY0T4  |  Dataflow: CME
----------------------------------------------------------------------
 Name:         Under-five mortality rate
 Description:  Probability of dying between birth and exactly 5 years of age, expressed
 Observations: 5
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
display _N " rows, " c(k) " columns"
```

```text
5 rows, 16 columns
```

```stata
describe, simple
```

```text
iso3          geo_type      sex           yr2015        yr2017        yr2019        yr2021        yr2023
country       indicator     wealth_qui~e  yr2016        yr2018        yr2020        yr2022        yr2024
```

```stata
format yr* %6.2f
list iso3 yr*, clean noobs
```

```text
    iso3   yr2015   yr2016   yr2017   yr2018   yr2019   yr2020   yr2021   yr2022   yr2023   yr2024
     ALB     9.59     9.40     9.34     9.34     9.39     9.44     9.46     9.44     9.36     9.23
     BRA    15.96    16.77    15.43    15.22    15.03    14.87    14.72    14.59    14.42    14.22
     IND    43.74    41.30    39.02    36.87    34.86    32.98    31.19    29.53    27.99    26.58
     NGA   117.82   117.35   117.17   117.19   117.37   117.42   117.56   117.46   116.82   115.65
     USA     6.75     6.67     6.60     6.54     6.49     6.47     6.46     6.47     6.48     6.47
```

```stata
save_csv 03_ex2_wide
```

```text
Saved validation/data/stata/03_ex2_wide.csv (5 rows)
```

## Example 3: wide, indicators as columns

Under-five mortality (CME_MRY0T4) and neonatal mortality (CME_MRM0): one row per country and year, one column per indicator.

```stata
unicefdata, indicator(CME_MRY0T4 CME_MRM0) countries(`countries') year(`years') wide_indicators clear
```

```text
Note: CME_MRY0T4 CME_MRM0 - defaults applied; other values are available:
  sex: _T (default); also F M
  wealth: _T (default); also Q1 Q2 Q3 Q4 Q5
  Select them with the option, e.g. sex(F), or ALL for every value.

----------------------------------------------------------------------
Retrieved 2 indicators from dataflow CME
----------------------------------------------------------------------
 Observations: 50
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
display _N " rows, " c(k) " columns"
```

```text
50 rows, 5 columns
```

```stata
describe, simple
```

```text
iso3        country     period      CME_MRM0    CME_MRY0T4
```

```stata
list if _n <= 5, clean noobs
```

```text
    iso3   country   period    CME_MRM0   CME_MRY~4
     ALB   Albania     2015    6.035162   9.5862627
     ALB   Albania     2016   6.3392701    9.400753
     ALB   Albania     2017    6.686183   9.3363066
     ALB   Albania     2018    6.960454   9.3443146
     ALB   Albania     2019   7.1305995   9.3866692
```

```stata
save_csv 03_ex3_wide_indicators
```

```text
Saved validation/data/stata/03_ex3_wide_indicators.csv (50 rows)
```

## Example 4: latest value per country

The most recent value for each country; the year can differ between countries.

```stata
unicefdata, indicator(CME_MRY0T4) countries(`countries') year(`years') latest clear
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
 Observations: 5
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
5 rows, 5 countries
```

```stata
list iso3 country indicator period value, clean noobs
```

```text
    iso3         country    indicator   period       value
     ALB         Albania   CME_MRY0T4     2024   9.2270803
     BRA          Brazil   CME_MRY0T4     2024   14.216972
     IND           India   CME_MRY0T4     2024     26.5799
     NGA         Nigeria   CME_MRY0T4     2024   115.64943
     USA   United States   CME_MRY0T4     2024   6.4724627
```

```stata
save_csv 03_ex4_latest
```

```text
Saved validation/data/stata/03_ex4_latest.csv (5 rows)
```

## Example 5: the three most recent values

The three most recent values for each country.

```stata
unicefdata, indicator(CME_MRY0T4) countries(`countries') year(`years') mrv(3) clear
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
 Observations: 15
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
15 rows, 5 countries
```

```stata
list iso3 country indicator period value, clean noobs
```

```text
    iso3         country    indicator   period       value
     ALB         Albania   CME_MRY0T4     2022   9.4363852
     ALB         Albania   CME_MRY0T4     2023   9.3572391
     ALB         Albania   CME_MRY0T4     2024   9.2270803
     BRA          Brazil   CME_MRY0T4     2022    14.58825
     BRA          Brazil   CME_MRY0T4     2023   14.424723
     BRA          Brazil   CME_MRY0T4     2024   14.216972
     IND           India   CME_MRY0T4     2022   29.533277
     IND           India   CME_MRY0T4     2023   27.993589
     IND           India   CME_MRY0T4     2024     26.5799
     NGA         Nigeria   CME_MRY0T4     2022   117.45526
     NGA         Nigeria   CME_MRY0T4     2023   116.81647
     NGA         Nigeria   CME_MRY0T4     2024   115.64943
     USA   United States   CME_MRY0T4     2022   6.4733188
     USA   United States   CME_MRY0T4     2023   6.4825923
     USA   United States   CME_MRY0T4     2024   6.4724627
```

```stata
save_csv 03_ex5_mrv3
```

```text
Saved validation/data/stata/03_ex5_mrv3.csv (15 rows)
```

## Example 6: the data as served

`raw` keeps the variables as the API serves them (`ref_area`, `time_period`, `obs_value`, ..., in lower case) and applies no default: every sex and every wealth quintile is kept, not only the totals of Example 1. The countries and years still apply.

```stata
unicefdata, indicator(CME_MRY0T4) countries(`countries') year(`years') raw clear
```

```text
Auto-detected dataflow 'CME'
Fetching page 1...

----------------------------------------------------------------------
 Indicator: CME_MRY0T4  |  Dataflow: CME
----------------------------------------------------------------------
 Name:         Under-five mortality rate
 Description:  Probability of dying between birth and exactly 5 years of age, expressed
 Observations: 350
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
display _N " rows, " c(k) " columns"
```

```text
350 rows, 12 columns
```

```stata
describe, simple
```

```text
country_no~s  unit_measure  wealth_qui~e  upper_bound   data_source   time_period
indicator     sex           lower_bound   obs_status    ref_area      obs_value
```

```stata
tabulate sex wealth_quintile
```

```text
           |                          WEALTH_QUINTILE
       SEX |        Q1         Q2         Q3         Q4         Q5         _T |     Total
-----------+------------------------------------------------------------------+----------
         F |         0          0          0          0          0         50 |        50
         M |         0          0          0          0          0         50 |        50
        _T |        40         40         40         40         40         50 |       250
-----------+------------------------------------------------------------------+----------
     Total |        40         40         40         40         40        150 |       350
```

```stata
save_csv 03_ex6_raw
```

```text
Saved validation/data/stata/03_ex6_raw.csv (350 rows)
```

## Example 7: every value, standard names

`nofilter` returns the same rows under the standard variable names. (Python and R have no such option; there you pass `"ALL"` for each dimension.)

```stata
unicefdata, indicator(CME_MRY0T4) countries(`countries') year(`years') nofilter clear
```

```text
Auto-detected dataflow 'CME'
Fetching page 1...

----------------------------------------------------------------------
 Indicator: CME_MRY0T4  |  Dataflow: CME
----------------------------------------------------------------------
 Name:         Under-five mortality rate
 Description:  Probability of dying between birth and exactly 5 years of age, expressed
 Observations: 350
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
display _N " rows, " c(k) " columns"
```

```text
350 rows, 14 columns
```

```stata
tabulate sex wealth_quintile
```

```text
           |                       Wealth quintile code
  Sex code |        Q1         Q2         Q3         Q4         Q5         _T |     Total
-----------+------------------------------------------------------------------+----------
         F |         0          0          0          0          0         50 |        50
         M |         0          0          0          0          0         50 |        50
        _T |        40         40         40         40         40         50 |       250
-----------+------------------------------------------------------------------+----------
     Total |        40         40         40         40         40        150 |       350
```

```stata
save_csv 03_ex7_every_value
```

```text
Saved validation/data/stata/03_ex7_every_value.csv (350 rows)
```

---

[← 02 SDG indicators](02_sdg_indicators.md) · [All examples](../README.md) · [04 Metadata options →](04_metadata_options.md)
