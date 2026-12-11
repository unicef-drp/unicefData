# 03 Data formats

The same data in long and wide layouts, only the latest or most recent values, and every value as the API serves it.

Rendered with unicefData 3.0.0, Python 3.11.9

[All examples](../README.md) · [unicefData README](../../../README.md) · This page in [R](../../../r/examples/output/03_data_formats.md) · **Python** · [Stata](../../../stata/examples/output/03_data_formats.md)

```python
import pandas as pd

from _helpers import save_csv
from unicefdata import unicefData

pd.set_option("display.width", 120)
pd.set_option("display.max_columns", 12)

countries = ["ALB", "USA", "BRA", "IND", "NGA"]
years = "2015:2024"
```

## Example 1: long (the default)

One row per country and year.

```python
df = unicefData(
    indicator="CME_MRY0T4",
    countries=countries,
    year=years,
    format="long",
)
print(f"{len(df)} rows, {df['iso3'].nunique()} countries")
print(df[["iso3", "country", "indicator", "period", "value"]].head())
save_csv(df, "03_ex1_long")
```

```text
Auto-detected dataflow 'CME'


03_data_formats.py:24: DefaultsAppliedWarning: Note: CME_MRY0T4 - defaults applied; other values are available:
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
 Observations: 50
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
50 rows, 5 countries
  iso3  country   indicator  period     value
0  ALB  Albania  CME_MRY0T4  2015.0  9.586263
1  ALB  Albania  CME_MRY0T4  2016.0  9.400753
2  ALB  Albania  CME_MRY0T4  2017.0  9.336307
3  ALB  Albania  CME_MRY0T4  2018.0  9.344314
4  ALB  Albania  CME_MRY0T4  2019.0  9.386670
Saved 50 rows to validation/data/python/03_ex1_long.csv
```

## Example 2: wide, years as columns

One row per country, one column per year.

```python
df = unicefData(
    indicator="CME_MRY0T4",
    countries=countries,
    year=years,
    format="wide",
)
print(f"{len(df)} rows, {len(df.columns)} columns")
print(df.columns.tolist())
print(df)
save_csv(df, "03_ex2_wide")
```

```text
Auto-detected dataflow 'CME'


Note: format='wide' returns years as columns (time-series format).
      Other options: 'wide_indicators' (indicators as columns),
                     'wide_attributes' with pivot= (disaggregation as columns)
03_data_formats.py:40: DefaultsAppliedWarning: Note: CME_MRY0T4 - defaults applied; other values are available:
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
 Observations: 5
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
5 rows, 12 columns
['iso3', 'country', 2015.0, 2016.0, 2017.0, 2018.0, 2019.0, 2020.0, 2021.0, 2022.0, 2023.0, 2024.0]
period iso3        country      2015.0      2016.0      2017.0      2018.0      2019.0      2020.0      2021.0  \
0       ALB        Albania    9.586263    9.400753    9.336307    9.344314    9.386670    9.435272    9.456832   
1       BRA         Brazil   15.963330   16.771457   15.426965   15.216563   15.030346   14.873612   14.723535   
2       IND          India   43.744443   41.302803   39.016313   36.869806   34.860836   32.977010   31.192011   
3       NGA        Nigeria  117.821437  117.354964  117.174891  117.187172  117.366630  117.422626  117.555870   
4       USA  United States    6.752855    6.674110    6.602319    6.539960    6.493938    6.469871    6.464968   

period      2022.0      2023.0      2024.0  
0         9.436385    9.357239    9.227080  
1        14.588250   14.424723   14.216972  
2        29.533277   27.993589   26.579900  
3       117.455259  116.816469  115.649434  
4         6.473319    6.482592    6.472463  
Saved 5 rows to validation/data/python/03_ex2_wide.csv
```

## Example 3: wide, indicators as columns

Under-five mortality (CME_MRY0T4) and neonatal mortality (CME_MRM0): one row per country and year, one column per indicator.

```python
df = unicefData(
    indicator=["CME_MRY0T4", "CME_MRM0"],
    countries=countries,
    year=years,
    format="wide_indicators",
)
print(f"{len(df)} rows, {len(df.columns)} columns")
print(df.columns.tolist())
print(df.head())
save_csv(df, "03_ex3_wide_indicators")
```

```text
Auto-detected dataflow 'CME'


03_data_formats.py:57: DefaultsAppliedWarning: Note: CME_MRY0T4 - defaults applied; other values are available:
  sex: _T (default); also F M
  wealth: _T (default); also Q1 Q2 Q3 Q4 Q5
  Select them with the option, e.g. sex="F", or "ALL" for every value.
  df = unicefData(
----------------------------------------------------------------------
Retrieved 2 indicators from dataflow CME
----------------------------------------------------------------------
 Observations: 50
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
50 rows, 5 columns
['iso3', 'country', 'period', 'CME_MRM0', 'CME_MRY0T4']
  iso3  country  period  CME_MRM0  CME_MRY0T4
0  ALB  Albania  2015.0  6.035162    9.586263
1  ALB  Albania  2016.0  6.339270    9.400753
2  ALB  Albania  2017.0  6.686183    9.336307
3  ALB  Albania  2018.0  6.960454    9.344314
4  ALB  Albania  2019.0  7.130599    9.386670
Saved 50 rows to validation/data/python/03_ex3_wide_indicators.csv
```

## Example 4: latest value per country

The most recent value for each country; the year can differ between countries.

```python
df = unicefData(
    indicator="CME_MRY0T4",
    countries=countries,
    year=years,
    latest=True,
)
print(f"{len(df)} rows, {df['iso3'].nunique()} countries")
print(df[["iso3", "country", "indicator", "period", "value"]])
save_csv(df, "03_ex4_latest")
```

```text
Auto-detected dataflow 'CME'


03_data_formats.py:74: DefaultsAppliedWarning: Note: CME_MRY0T4 - defaults applied; other values are available:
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
 Observations: 5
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
5 rows, 5 countries
  iso3        country   indicator  period       value
0  ALB        Albania  CME_MRY0T4  2024.0    9.227080
1  BRA         Brazil  CME_MRY0T4  2024.0   14.216972
2  IND          India  CME_MRY0T4  2024.0   26.579900
3  NGA        Nigeria  CME_MRY0T4  2024.0  115.649434
4  USA  United States  CME_MRY0T4  2024.0    6.472463
Saved 5 rows to validation/data/python/03_ex4_latest.csv
```

## Example 5: the three most recent values

The three most recent values for each country.

```python
df = unicefData(
    indicator="CME_MRY0T4",
    countries=countries,
    year=years,
    mrv=3,
)
print(f"{len(df)} rows, {df['iso3'].nunique()} countries")
print(df[["iso3", "country", "indicator", "period", "value"]])
save_csv(df, "03_ex5_mrv3")
```

```text
Auto-detected dataflow 'CME'


03_data_formats.py:90: DefaultsAppliedWarning: Note: CME_MRY0T4 - defaults applied; other values are available:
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
 Observations: 15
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
15 rows, 5 countries
   iso3        country   indicator  period       value
0   ALB        Albania  CME_MRY0T4  2024.0    9.227080
1   ALB        Albania  CME_MRY0T4  2023.0    9.357239
2   ALB        Albania  CME_MRY0T4  2022.0    9.436385
3   BRA         Brazil  CME_MRY0T4  2024.0   14.216972
4   BRA         Brazil  CME_MRY0T4  2023.0   14.424723
5   BRA         Brazil  CME_MRY0T4  2022.0   14.588250
6   IND          India  CME_MRY0T4  2024.0   26.579900
7   IND          India  CME_MRY0T4  2023.0   27.993589
8   IND          India  CME_MRY0T4  2022.0   29.533277
9   NGA        Nigeria  CME_MRY0T4  2024.0  115.649434
10  NGA        Nigeria  CME_MRY0T4  2023.0  116.816469
11  NGA        Nigeria  CME_MRY0T4  2022.0  117.455259
12  USA  United States  CME_MRY0T4  2024.0    6.472463
13  USA  United States  CME_MRY0T4  2023.0    6.482592
14  USA  United States  CME_MRY0T4  2022.0    6.473319
Saved 15 rows to validation/data/python/03_ex5_mrv3.csv
```

## Example 6: the data as served

`raw=True` returns the columns under the names the API serves (`REF_AREA`, `TIME_PERIOD`, `OBS_VALUE`, ...) and applies no default: every sex and every wealth quintile is kept, not only the totals of Example 1. The countries and years still apply.

```python
df = unicefData(
    indicator="CME_MRY0T4",
    countries=countries,
    year=years,
    raw=True,
)
print(f"{len(df)} rows, {len(df.columns)} columns")
print(df.columns.tolist())
print(df.groupby(["SEX", "WEALTH_QUINTILE"]).size().to_string())
save_csv(df, "03_ex6_raw")
```

```text
Auto-detected dataflow 'CME'


----------------------------------------------------------------------
 Indicator: CME_MRY0T4  |  Dataflow: CME
----------------------------------------------------------------------
 Name:         Under-five mortality rate
 Description:  Probability of dying between birth and exactly 5 years of age,
               expressed per 1,000 live births
 Observations: 350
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
350 rows, 13 columns
['REF_AREA', 'INDICATOR', 'SEX', 'WEALTH_QUINTILE', 'DATA_SOURCE', 'COUNTRY_NOTES', 'UNIT_MEASURE', 'TIME_PERIOD', 'OBS_VALUE', 'REF_PERIOD', 'LOWER_BOUND', 'UPPER_BOUND', 'OBS_STATUS']
SEX  WEALTH_QUINTILE
F    _T                 50
M    _T                 50
_T   Q1                 40
     Q2                 40
     Q3                 40
     Q4                 40
     Q5                 40
     _T                 50
Saved 350 rows to validation/data/python/03_ex6_raw.csv
```

## Example 7: every value, standard names

The same rows under the standard column names: pass `"ALL"` for each dimension. (Stata has a `nofilter` option for this; Python and R do not.)

```python
df = unicefData(
    indicator="CME_MRY0T4",
    countries=countries,
    year=years,
    sex="ALL",
    wealth="ALL",
)
print(f"{len(df)} rows, {len(df.columns)} columns")
print(df.groupby(["sex", "wealth_quintile"]).size().to_string())
save_csv(df, "03_ex7_every_value")
```

```text
Auto-detected dataflow 'CME'


----------------------------------------------------------------------
 Indicator: CME_MRY0T4  |  Dataflow: CME
----------------------------------------------------------------------
 Name:         Under-five mortality rate
 Description:  Probability of dying between birth and exactly 5 years of age,
               expressed per 1,000 live births
 Observations: 350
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
350 rows, 21 columns
sex  wealth_quintile
F    _T                 50
M    _T                 50
_T   Q1                 40
     Q2                 40
     Q3                 40
     Q4                 40
     Q5                 40
     _T                 50
Saved 350 rows to validation/data/python/03_ex7_every_value.csv
```

---

[← 02 SDG indicators](02_sdg_indicators.md) · [All examples](../README.md) · [04 Metadata options →](04_metadata_options.md)
