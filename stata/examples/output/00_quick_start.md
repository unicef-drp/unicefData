# 00 Quick start

Fetch data with one call: one or several indicators, for the countries and years you choose.

Rendered with unicefData 3.0.0, Stata 17 (MP)

[All examples](../README.md) · [unicefData README](../../../README.md) · This page in [R](../../../r/examples/output/00_quick_start.md) · [Python](../../../python/examples/output/00_quick_start.md) · **Stata**

## Example 1: one indicator, three countries

Under-five mortality (CME_MRY0T4) for Albania, the United States and Brazil, 2015 to 2023.

```stata
unicefdata, indicator(CME_MRY0T4) countries(ALB USA BRA) year(2015:2023) clear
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
 Observations: 27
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
27 rows, 3 countries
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
save_csv 00_ex1_mortality
```

```text
Saved validation/data/stata/00_ex1_mortality.csv (27 rows)
```

## Example 2: two indicators

Neonatal mortality (CME_MRM0) and under-five mortality (CME_MRY0T4) for the same countries, 2020 to 2023.

```stata
unicefdata, indicator(CME_MRM0 CME_MRY0T4) countries(ALB USA BRA) year(2020:2023) clear
```

```text
Note: CME_MRM0 CME_MRY0T4 - defaults applied; other values are available:
  sex: _T (default); also F M
  wealth: _T (default); also Q1 Q2 Q3 Q4 Q5
  Select them with the option, e.g. sex(F), or ALL for every value.

----------------------------------------------------------------------
Retrieved 2 indicators from dataflow CME
----------------------------------------------------------------------
 Observations: 24
----------------------------------------------------------------------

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
24 rows, 3 countries
```

```stata
list iso3 country indicator period value if _n <= 5, clean noobs
```

```text
    iso3   country    indicator   period       value
     ALB   Albania     CME_MRM0     2020   7.1858301
     ALB   Albania   CME_MRY0T4     2020   9.4352722
     ALB   Albania   CME_MRY0T4     2021   9.4568329
     ALB   Albania     CME_MRM0     2021   7.1252189
     ALB   Albania     CME_MRM0     2022    6.998704
```

```stata
save_csv 00_ex2_multiple
```

```text
Saved validation/data/stata/00_ex2_multiple.csv (24 rows)
```

## Example 3: stunting

Stunting prevalence among children under five (NT_ANT_HAZ_NE2_MOD) for Afghanistan, India and Nigeria, 2015 to 2024.

```stata
unicefdata, indicator(NT_ANT_HAZ_NE2_MOD) countries(AFG IND NGA) year(2015:2024) clear
```

```text
Auto-detected dataflow 'NUTRITION'
Fetching page 1...
Note: NT_ANT_HAZ_NE2_MOD - defaults applied; other values are available:
  sex: _T (default); also F M
  Select them with the option, e.g. sex(F), or ALL for every value.

----------------------------------------------------------------------
 Indicator: NT_ANT_HAZ_NE2_MOD  |  Dataflow: NUTRITION
----------------------------------------------------------------------
 Name:         Height-for-age <-2 SD (stunting), Modeled Estimates
 Description:  Percentage of under-fives falling below minus 2 standard deviations
 Observations: 30
----------------------------------------------------------------------

Tip: Use unicefdata, info(NT_ANT_HAZ_NE2_MOD) for full metadata, API query, and disaggregation codes
----------------------------------------------------------------------

  RDM Reference Metadata: NT_ANT_HAZ_NE2_MOD
    Percentage of under-fives falling below minus 2 standard deviations (moderate and severe) from the median
      height-for-age of the reference population
    Sector:    Nutrition > Anthropometry > Child Anthropometry
    SDG:       yes
    Tip: unicefdata describe, indicator(NT_ANT_HAZ_NE2_MOD) for the full RDM record
    RDM record: https://rdmapi.unicef.org/api/indicators/NT_ANT_HAZ_NE2_MOD
```

```stata
quietly levelsof iso3
display _N " rows, " r(r) " countries"
```

```text
30 rows, 3 countries
```

```stata
list iso3 country indicator period value if _n <= 5, clean noobs
```

```text
    iso3       country            indicator   period     value
     AFG   Afghanistan   NT_ANT_HAZ_NE2_MOD     2015   42.1875
     AFG   Afghanistan   NT_ANT_HAZ_NE2_MOD     2016   41.8701
     AFG   Afghanistan   NT_ANT_HAZ_NE2_MOD     2017   41.5018
     AFG   Afghanistan   NT_ANT_HAZ_NE2_MOD     2018   41.1542
     AFG   Afghanistan   NT_ANT_HAZ_NE2_MOD     2019   40.8582
```

```stata
save_csv 00_ex3_stunting
```

```text
Saved validation/data/stata/00_ex3_stunting.csv (30 rows)
```

## Example 4: immunisation

DTP3 immunisation coverage (IM_DTP3) for Nigeria, Kenya and South Africa, 2015 to 2023.

```stata
unicefdata, indicator(IM_DTP3) countries(NGA KEN ZAF) year(2015:2023) clear
```

```text
Auto-detected dataflow 'IMMUNISATION'
Fetching page 1...

----------------------------------------------------------------------
 Indicator: IM_DTP3  |  Dataflow: IMMUNISATION
----------------------------------------------------------------------
 Name:         Percentage of surviving infants who received the third dose of DTP-containing
 Description:  Percentage of surviving infants who received three doses of diphtheria,
 Observations: 27
----------------------------------------------------------------------

Tip: Use unicefdata, info(IM_DTP3) for full metadata, API query, and disaggregation codes
----------------------------------------------------------------------

  RDM Reference Metadata: IM_DTP3
    Percentage of surviving infants who received three doses of diphtheria, pertussis and tetanus vaccine
    Sector:    Immunization
    Tip: unicefdata describe, indicator(IM_DTP3) for the full RDM record
    RDM record: https://rdmapi.unicef.org/api/indicators/IM_DTP3
```

```stata
quietly levelsof iso3
display _N " rows, " r(r) " countries"
```

```text
27 rows, 3 countries
```

```stata
list iso3 country indicator period value if _n <= 5, clean noobs
```

```text
    iso3   country   indica~r   period   value
     KEN     Kenya    IM_DTP3     2015      89
     KEN     Kenya    IM_DTP3     2016      88
     KEN     Kenya    IM_DTP3     2017      81
     KEN     Kenya    IM_DTP3     2018      91
     KEN     Kenya    IM_DTP3     2019      93
```

```stata
save_csv 00_ex4_immunization
```

```text
Saved validation/data/stata/00_ex4_immunization.csv (27 rows)
```

## Example 5: every country

Under-five mortality for every country, 2020 to 2024: leave the countries out.

```stata
unicefdata, indicator(CME_MRY0T4) year(2020:2024) clear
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
 Observations: 1345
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
1345 rows, 269 countries
```

```stata
list iso3 country indicator period value if _n <= 5, clean noobs
```

```text
    iso3       country    indicator   period       value
     AFG   Afghanistan   CME_MRY0T4     2020   60.692321
     AFG   Afghanistan   CME_MRY0T4     2021   58.711673
     AFG   Afghanistan   CME_MRY0T4     2022   56.770403
     AFG   Afghanistan   CME_MRY0T4     2023   54.865098
     AFG   Afghanistan   CME_MRY0T4     2024   53.032021
```

```stata
save_csv 00_ex5_all_countries
```

```text
Saved validation/data/stata/00_ex5_all_countries.csv (1345 rows)
```

---

[All examples](../README.md) · [01 Indicator discovery →](01_indicator_discovery.md)
