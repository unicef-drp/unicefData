# 00 Quick start

Fetch data with one call: one or several indicators, for the countries and years you choose.

Rendered with unicefData 3.1.0, Python 3.11.9

[All examples](../README.md) · [unicefData README](../../../README.md) · This page in [R](../../../r/examples/output/00_quick_start.md) · **Python** · [Stata](../../../stata/examples/output/00_quick_start.md)

```python
import pandas as pd

from _helpers import save_csv
from unicefdata import unicefData

pd.set_option("display.width", 120)
pd.set_option("display.max_columns", 10)
```

## Example 1: one indicator, three countries

Under-five mortality (CME_MRY0T4) for Albania, the United States and Brazil, 2015 to 2023.

```python
df = unicefData(
    indicator="CME_MRY0T4",
    countries=["ALB", "USA", "BRA"],
    year="2015:2023",
)
print(f"{len(df)} rows, {df['iso3'].nunique()} countries")
print(df[["iso3", "country", "indicator", "period", "value"]].head())
save_csv(df, "00_ex1_mortality")
```

```text
Auto-detected dataflow 'CME'


00_quick_start.py:21: DefaultsAppliedWarning: Note: CME_MRY0T4 - defaults applied; other values are available:
  sex: _T (default); also F M
  wealth: _T (default); also Q1 Q2 Q3 Q4 Q5
  Select them with the option, e.g. sex="F", or "ALL" for every value.
  df = unicefData(
----------------------------------------------------------------------
 Indicator: CME_MRY0T4  |  Dataflow: CME
----------------------------------------------------------------------
 Name:         Under-five mortality rate
 Description:  Probability of dying between birth and exactly 5 years of age,
               expressed per 1,000 live births
 Observations: 27
----------------------------------------------------------------------
 Tip: info("CME_MRY0T4") for full metadata, API query, and disaggregation codes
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
    Computation method (paragraph 1 of 5 - fullmetadata=True for all)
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
    Limitations (paragraph 1 of 2 - fullmetadata=True for all)
      The UN IGME estimates are derived based on national data. Countries
      often use a single source as their official estimates or apply methods
      different from the UN IGME methods to derive estimates. The differences
      between the UN IGME estimates and national official estimates are
      usually not large if empirical data has good quality.
    Tip: describe_indicator("CME_MRY0T4") for the full RDM record
    RDM record: https://rdmapi.unicef.org/api/indicators/CME_MRY0T4
27 rows, 3 countries
  iso3  country   indicator  period     value
0  ALB  Albania  CME_MRY0T4  2015.0  9.586263
1  ALB  Albania  CME_MRY0T4  2016.0  9.400753
2  ALB  Albania  CME_MRY0T4  2017.0  9.336307
3  ALB  Albania  CME_MRY0T4  2018.0  9.344314
4  ALB  Albania  CME_MRY0T4  2019.0  9.386670
Saved 27 rows to validation/data/python/00_ex1_mortality.csv
```

## Example 2: two indicators

Neonatal mortality (CME_MRM0) and under-five mortality (CME_MRY0T4) for the same countries, 2020 to 2023.

```python
df = unicefData(
    indicator=["CME_MRM0", "CME_MRY0T4"],
    countries=["ALB", "USA", "BRA"],
    year="2020:2023",
)
print(f"{len(df)} rows, {df['iso3'].nunique()} countries")
print(df[["iso3", "country", "indicator", "period", "value"]].head())
save_csv(df, "00_ex2_multiple")
```

```text
Auto-detected dataflow 'CME'


00_quick_start.py:36: DefaultsAppliedWarning: Note: CME_MRY0T4 - defaults applied; other values are available:
  sex: _T (default); also F M
  wealth: _T (default); also Q1 Q2 Q3 Q4 Q5
  Select them with the option, e.g. sex="F", or "ALL" for every value.
  df = unicefData(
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
    Custodian: Inter-Governmental Mortality Estimates
    Sources:   Census; CRVS; WFS; DHS; MICS; Other
    Why it matters
      Mortality rates among young children are a key output indicator for
      child health and well-being, and, more broadly, for social and economic
      development. This is a closely watched public health indicator because
      it reflects the access of children and communities to basic health
      interventions such as vaccination, medical treatment of infectious
      diseases and adequate nutrition.
    Computation method (paragraph 1 of 5 - fullmetadata=True for all)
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
    Limitations (paragraph 1 of 2 - fullmetadata=True for all)
      The UN IGME estimates are derived based on national data. Countries
      often use a single source as their official estimates or apply methods
      different from the UN IGME methods to derive estimates. The differences
      between the UN IGME estimates and national official estimates are
      usually not large if empirical data has good quality.
    Tip: describe_indicator("CME_MRM0") for the full RDM record
    RDM record: https://rdmapi.unicef.org/api/indicators/CME_MRM0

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
    Computation method (paragraph 1 of 5 - fullmetadata=True for all)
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
    Limitations (paragraph 1 of 2 - fullmetadata=True for all)
      The UN IGME estimates are derived based on national data. Countries
      often use a single source as their official estimates or apply methods
      different from the UN IGME methods to derive estimates. The differences
      between the UN IGME estimates and national official estimates are
      usually not large if empirical data has good quality.
    Tip: describe_indicator("CME_MRY0T4") for the full RDM record
    RDM record: https://rdmapi.unicef.org/api/indicators/CME_MRY0T4
24 rows, 3 countries
  iso3  country indicator  period     value
0  ALB  Albania  CME_MRM0  2020.0  7.185830
1  ALB  Albania  CME_MRM0  2021.0  7.125219
2  ALB  Albania  CME_MRM0  2022.0  6.998704
3  ALB  Albania  CME_MRM0  2023.0  6.868883
4  BRA   Brazil  CME_MRM0  2020.0  9.163120
Saved 24 rows to validation/data/python/00_ex2_multiple.csv
```

## Example 3: stunting

Stunting prevalence among children under five (NT_ANT_HAZ_NE2_MOD) for Afghanistan, India and Nigeria, 2015 to 2024.

```python
df = unicefData(
    indicator="NT_ANT_HAZ_NE2_MOD",
    countries=["AFG", "IND", "NGA"],
    year="2015:2024",
)
print(f"{len(df)} rows, {df['iso3'].nunique()} countries")
print(df[["iso3", "country", "indicator", "period", "value"]].head())
save_csv(df, "00_ex3_stunting")
```

```text
Auto-detected dataflow 'NUTRITION'


00_quick_start.py:51: DefaultsAppliedWarning: Note: NT_ANT_HAZ_NE2_MOD - defaults applied; other values are available:
  sex: _T (default); also F M
  Select them with the option, e.g. sex="F", or "ALL" for every value.
  df = unicefData(
----------------------------------------------------------------------
 Indicator: NT_ANT_HAZ_NE2_MOD  |  Dataflow: NUTRITION
----------------------------------------------------------------------
 Name:         Height-for-age <-2 SD (stunting), Modeled Estimates
 Description:  Percentage of under-fives falling below minus 2 standard
               deviations (moderate and severe) from the median height-for-age
               of the reference population
 Observations: 30
----------------------------------------------------------------------
 Tip: info("NT_ANT_HAZ_NE2_MOD") for full metadata, API query, and disaggregation codes
----------------------------------------------------------------------

  RDM Reference Metadata: NT_ANT_HAZ_NE2_MOD
    Percentage of under-fives falling below minus 2 standard deviations
      (moderate and severe) from the median height-for-age of the reference
      population
    Sector:    Nutrition > Anthropometry > Child Anthropometry
    SDG:       yes
    Tip: describe_indicator("NT_ANT_HAZ_NE2_MOD") for the full RDM record
    RDM record: https://rdmapi.unicef.org/api/indicators/NT_ANT_HAZ_NE2_MOD
30 rows, 3 countries
  iso3      country           indicator  period    value
0  AFG  Afghanistan  NT_ANT_HAZ_NE2_MOD  2015.0  42.1875
1  AFG  Afghanistan  NT_ANT_HAZ_NE2_MOD  2016.0  41.8701
2  AFG  Afghanistan  NT_ANT_HAZ_NE2_MOD  2017.0  41.5018
3  AFG  Afghanistan  NT_ANT_HAZ_NE2_MOD  2018.0  41.1542
4  AFG  Afghanistan  NT_ANT_HAZ_NE2_MOD  2019.0  40.8582
Saved 30 rows to validation/data/python/00_ex3_stunting.csv
```

## Example 4: immunisation

DTP3 immunisation coverage (IM_DTP3) for Nigeria, Kenya and South Africa, 2015 to 2023.

```python
df = unicefData(
    indicator="IM_DTP3",
    countries=["NGA", "KEN", "ZAF"],
    year="2015:2023",
)
print(f"{len(df)} rows, {df['iso3'].nunique()} countries")
print(df[["iso3", "country", "indicator", "period", "value"]].head())
save_csv(df, "00_ex4_immunization")
```

```text
Auto-detected dataflow 'IMMUNISATION'


----------------------------------------------------------------------
 Indicator: IM_DTP3  |  Dataflow: IMMUNISATION
----------------------------------------------------------------------
 Name:         Percentage of surviving infants who received the third dose of DTP-containing vaccine
 Description:  Percentage of surviving infants who received three doses of
               diphtheria, pertussis and tetanus vaccine
 Observations: 27
----------------------------------------------------------------------
 Tip: info("IM_DTP3") for full metadata, API query, and disaggregation codes
----------------------------------------------------------------------

  RDM Reference Metadata: IM_DTP3
    Percentage of surviving infants who received three doses of diphtheria,
      pertussis and tetanus vaccine
    Sector:    Immunization
    Tip: describe_indicator("IM_DTP3") for the full RDM record
    RDM record: https://rdmapi.unicef.org/api/indicators/IM_DTP3
27 rows, 3 countries
  iso3 country indicator  period  value
0  KEN   Kenya   IM_DTP3  2015.0     89
1  KEN   Kenya   IM_DTP3  2016.0     88
2  KEN   Kenya   IM_DTP3  2017.0     81
3  KEN   Kenya   IM_DTP3  2018.0     91
4  KEN   Kenya   IM_DTP3  2019.0     93
Saved 27 rows to validation/data/python/00_ex4_immunization.csv
```

## Example 5: every country

Under-five mortality for every country, 2020 to 2024: leave the countries out.

```python
df = unicefData(
    indicator="CME_MRY0T4",
    year="2020:2024",
)
print(f"{len(df)} rows, {df['iso3'].nunique()} countries")
print(df[["iso3", "country", "indicator", "period", "value"]].head())
save_csv(df, "00_ex5_all_countries")
```

```text
Auto-detected dataflow 'CME'


00_quick_start.py:81: DefaultsAppliedWarning: Note: CME_MRY0T4 - defaults applied; other values are available:
  sex: _T (default); also F M
  wealth: _T (default); also Q1 Q2 Q3 Q4 Q5
  Select them with the option, e.g. sex="F", or "ALL" for every value.
  df = unicefData(
----------------------------------------------------------------------
 Indicator: CME_MRY0T4  |  Dataflow: CME
----------------------------------------------------------------------
 Name:         Under-five mortality rate
 Description:  Probability of dying between birth and exactly 5 years of age,
               expressed per 1,000 live births
 Observations: 1345
----------------------------------------------------------------------
 Tip: info("CME_MRY0T4") for full metadata, API query, and disaggregation codes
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
    Computation method (paragraph 1 of 5 - fullmetadata=True for all)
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
    Limitations (paragraph 1 of 2 - fullmetadata=True for all)
      The UN IGME estimates are derived based on national data. Countries
      often use a single source as their official estimates or apply methods
      different from the UN IGME methods to derive estimates. The differences
      between the UN IGME estimates and national official estimates are
      usually not large if empirical data has good quality.
    Tip: describe_indicator("CME_MRY0T4") for the full RDM record
    RDM record: https://rdmapi.unicef.org/api/indicators/CME_MRY0T4
1345 rows, 269 countries
  iso3      country   indicator  period      value
0  AFG  Afghanistan  CME_MRY0T4  2020.0  60.692321
1  AFG  Afghanistan  CME_MRY0T4  2021.0  58.711673
2  AFG  Afghanistan  CME_MRY0T4  2022.0  56.770403
3  AFG  Afghanistan  CME_MRY0T4  2023.0  54.865098
4  AFG  Afghanistan  CME_MRY0T4  2024.0  53.032021
Saved 1345 rows to validation/data/python/00_ex5_all_countries.csv
```

---

[All examples](../README.md) · [01 Indicator discovery →](01_indicator_discovery.md)
