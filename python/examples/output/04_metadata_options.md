# 04 Metadata options

Add region, income group and indicator name columns to the data.

Rendered with unicefData 3.0.0, Python 3.11.9

[All examples](../README.md) · [unicefData README](../../../README.md) · This page in [R](../../../r/examples/output/04_metadata_options.md) · **Python** · [Stata](../../../stata/examples/output/04_metadata_options.md)

```python
import pandas as pd

from _helpers import save_csv
from unicefdata import unicefData

pd.set_option("display.width", 120)
pd.set_option("display.max_columns", 12)

countries = ["ALB", "USA", "BRA", "IND", "NGA", "ETH", "CHN"]
years = "2015:2024"
```

## Example 1: add the region

The latest under-five mortality value for each country, with its UNICEF region.

```python
df = unicefData(
    indicator="CME_MRY0T4",
    countries=countries,
    year=years,
    latest=True,
    add_metadata=["region"],
)
print(f"{len(df)} rows, {df['iso3'].nunique()} countries")
print(df[["iso3", "country", "period", "value", "region"]])
save_csv(df, "04_ex1_region")
```

```text
Auto-detected dataflow 'CME'


04_metadata_options.py:24: DefaultsAppliedWarning: Note: CME_MRY0T4 - defaults applied; other values are available:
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
 Observations: 7
----------------------------------------------------------------------
 Tip: info("CME_MRY0T4") for full metadata, API query, and disaggregation codes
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
7 rows, 7 countries
  iso3        country  period       value                       region
0  ALB        Albania  2024.0    9.227080      Europe and Central Asia
1  BRA         Brazil  2024.0   14.216972  Latin America and Caribbean
2  CHN          China  2024.0    5.723935        East Asia and Pacific
3  ETH       Ethiopia  2024.0   44.504464           Sub-Saharan Africa
4  IND          India  2024.0   26.579900                   South Asia
5  NGA        Nigeria  2024.0  115.649434           Sub-Saharan Africa
6  USA  United States  2024.0    6.472463                North America
Saved 7 rows to validation/data/python/04_ex1_region.csv
```

## Example 2: add the income group

The same data, with the World Bank income group.

```python
df = unicefData(
    indicator="CME_MRY0T4",
    countries=countries,
    year=years,
    latest=True,
    add_metadata=["income_group"],
)
print(f"{len(df)} rows, {df['iso3'].nunique()} countries")
print(df[["iso3", "country", "period", "value", "income_group"]])
save_csv(df, "04_ex2_income")
```

```text
Auto-detected dataflow 'CME'


04_metadata_options.py:41: DefaultsAppliedWarning: Note: CME_MRY0T4 - defaults applied; other values are available:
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
 Observations: 7
----------------------------------------------------------------------
 Tip: info("CME_MRY0T4") for full metadata, API query, and disaggregation codes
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
7 rows, 7 countries
  iso3        country  period       value         income_group
0  ALB        Albania  2024.0    9.227080  Upper middle income
1  BRA         Brazil  2024.0   14.216972  Upper middle income
2  CHN          China  2024.0    5.723935  Upper middle income
3  ETH       Ethiopia  2024.0   44.504464           Low income
4  IND          India  2024.0   26.579900  Lower middle income
5  NGA        Nigeria  2024.0  115.649434  Lower middle income
6  USA  United States  2024.0    6.472463          High income
Saved 7 rows to validation/data/python/04_ex2_income.csv
```

## Example 3: add the indicator name

Under-five mortality (CME_MRY0T4) and neonatal mortality (CME_MRM0), with the name of each indicator.

```python
df = unicefData(
    indicator=["CME_MRY0T4", "CME_MRM0"],
    countries=countries,
    year=years,
    latest=True,
    add_metadata=["indicator_name"],
)
print(f"{len(df)} rows, {df['iso3'].nunique()} countries")
print(df[["iso3", "indicator", "indicator_name", "period", "value"]])
save_csv(df, "04_ex3_indicator_name")
```

```text
Auto-detected dataflow 'CME'


04_metadata_options.py:58: DefaultsAppliedWarning: Note: CME_MRY0T4 - defaults applied; other values are available:
  sex: _T (default); also F M
  wealth: _T (default); also Q1 Q2 Q3 Q4 Q5
  Select them with the option, e.g. sex="F", or "ALL" for every value.
  df = unicefData(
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
14 rows, 7 countries
   iso3   indicator             indicator_name  period       value
0   ALB    CME_MRM0    Neonatal mortality rate  2024.0    6.735194
1   ALB  CME_MRY0T4  Under-five mortality rate  2024.0    9.227080
2   BRA    CME_MRM0    Neonatal mortality rate  2024.0    7.124973
3   BRA  CME_MRY0T4  Under-five mortality rate  2024.0   14.216972
4   CHN    CME_MRM0    Neonatal mortality rate  2024.0    2.594264
5   CHN  CME_MRY0T4  Under-five mortality rate  2024.0    5.723935
6   ETH    CME_MRM0    Neonatal mortality rate  2024.0   25.231511
7   ETH  CME_MRY0T4  Under-five mortality rate  2024.0   44.504464
8   IND    CME_MRM0    Neonatal mortality rate  2024.0   16.659252
9   IND  CME_MRY0T4  Under-five mortality rate  2024.0   26.579900
10  NGA    CME_MRM0    Neonatal mortality rate  2024.0   39.045723
11  NGA  CME_MRY0T4  Under-five mortality rate  2024.0  115.649434
12  USA    CME_MRM0    Neonatal mortality rate  2024.0    3.652385
13  USA  CME_MRY0T4  Under-five mortality rate  2024.0    6.472463
Saved 14 rows to validation/data/python/04_ex3_indicator_name.csv
```

## Example 4: several at once

The region, the income group and the indicator name together.

```python
df = unicefData(
    indicator="CME_MRY0T4",
    countries=countries,
    year=years,
    latest=True,
    add_metadata=["region", "income_group", "indicator_name"],
)
print(f"{len(df)} rows, {df['iso3'].nunique()} countries")
print(df[["iso3", "period", "value", "region", "income_group", "indicator_name"]])
save_csv(df, "04_ex4_multiple")
```

```text
Auto-detected dataflow 'CME'


04_metadata_options.py:75: DefaultsAppliedWarning: Note: CME_MRY0T4 - defaults applied; other values are available:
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
 Observations: 7
----------------------------------------------------------------------
 Tip: info("CME_MRY0T4") for full metadata, API query, and disaggregation codes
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
7 rows, 7 countries
  iso3  period       value                       region         income_group             indicator_name
0  ALB  2024.0    9.227080      Europe and Central Asia  Upper middle income  Under-five mortality rate
1  BRA  2024.0   14.216972  Latin America and Caribbean  Upper middle income  Under-five mortality rate
2  CHN  2024.0    5.723935        East Asia and Pacific  Upper middle income  Under-five mortality rate
3  ETH  2024.0   44.504464           Sub-Saharan Africa           Low income  Under-five mortality rate
4  IND  2024.0   26.579900                   South Asia  Lower middle income  Under-five mortality rate
5  NGA  2024.0  115.649434           Sub-Saharan Africa  Lower middle income  Under-five mortality rate
6  USA  2024.0    6.472463                North America          High income  Under-five mortality rate
Saved 7 rows to validation/data/python/04_ex4_multiple.csv
```

## Example 5: essential columns only

Every year from 2015 to 2024, keeping only the essential columns.

```python
df = unicefData(
    indicator="CME_MRY0T4",
    countries=countries,
    year=years,
    simplify=True,
)
print(f"{len(df)} rows, {df['iso3'].nunique()} countries")
print(df.columns.tolist())
print(df.head())
save_csv(df, "04_ex5_simplify")
```

```text
Auto-detected dataflow 'CME'


04_metadata_options.py:92: DefaultsAppliedWarning: Note: CME_MRY0T4 - defaults applied; other values are available:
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
 Observations: 70
----------------------------------------------------------------------
 Tip: info("CME_MRY0T4") for full metadata, API query, and disaggregation codes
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
70 rows, 7 countries
['iso3', 'country', 'period', 'indicator', 'indicator_name', 'value']
  iso3  country  period   indicator             indicator_name     value
0  ALB  Albania  2015.0  CME_MRY0T4  Under-five mortality rate  9.586263
1  ALB  Albania  2016.0  CME_MRY0T4  Under-five mortality rate  9.400753
2  ALB  Albania  2017.0  CME_MRY0T4  Under-five mortality rate  9.336307
3  ALB  Albania  2018.0  CME_MRY0T4  Under-five mortality rate  9.344314
4  ALB  Albania  2019.0  CME_MRY0T4  Under-five mortality rate  9.386670
Saved 70 rows to validation/data/python/04_ex5_simplify.csv
```

---

[← 03 Data formats](03_data_formats.md) · [All examples](../README.md) · [05 Disaggregation →](05_disaggregation.md)
