# 10 What a result carries

The columns of a result, the record of where it came from, and the indicator reference metadata attached to it.

Rendered with unicefData 3.1.0, Python 3.11.9

[All examples](../README.md) · [unicefData README](../../../README.md) · This page in [R](../../../r/examples/output/10_result_contents.md) · **Python** · [Stata](../../../stata/examples/output/10_result_contents.md)

```python
import pandas as pd

import unicefdata
from _helpers import save_csv
from unicefdata import get_indicator_card, unicefData

pd.set_option("display.width", 120)
pd.set_option("display.max_columns", 30)
```

## Example 1: the columns

Under-five mortality (CME_MRY0T4) for Brazil, 2020 to 2023. Python returns every column, the empty ones included.

```python
df = unicefData(indicator="CME_MRY0T4", countries=["BRA"], year="2020:2023")
print(f"{len(df)} rows, {len(df.columns)} columns")
print(list(df.columns))
print(df.iloc[0].to_string())
save_csv(df, "10_ex1_columns")
```

```text
Auto-detected dataflow 'CME'


10_result_contents.py:22: DefaultsAppliedWarning: Note: CME_MRY0T4 - defaults applied; other values are available:
  sex: _T (default); also F M
  wealth: _T (default); also Q1 Q2 Q3 Q4 Q5
  Select them with the option, e.g. sex="F", or "ALL" for every value.
  df = unicefData(indicator="CME_MRY0T4", countries=["BRA"], year="2020:2023")
----------------------------------------------------------------------
 Indicator: CME_MRY0T4  |  Dataflow: CME
----------------------------------------------------------------------
 Name:         Under-five mortality rate
 Description:  Probability of dying between birth and exactly 5 years of age,
               expressed per 1,000 live births
 Observations: 4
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
4 rows, 21 columns
['iso3', 'country', 'period', 'geo_type', 'indicator', 'indicator_name', 'value', 'unit', 'unit_name', 'sex', 'age', 'wealth_quintile', 'residence', 'maternal_edu_lvl', 'lower_bound', 'upper_bound', 'obs_status', 'obs_status_name', 'data_source', 'ref_period', 'country_notes']
iso3                                      BRA
country                                Brazil
period                                 2020.0
geo_type                                    0
indicator                          CME_MRY0T4
indicator_name      Under-five mortality rate
value                               14.873612
unit                             D_PER_1000_B
unit_name                                None
sex                                        _T
age                                      None
wealth_quintile                            _T
residence                                None
maternal_edu_lvl                         None
lower_bound                         13.903759
upper_bound                         15.895706
obs_status                                  A
obs_status_name                          None
data_source                           UN_IGME
ref_period                                NaN
country_notes                             NaN
Saved 4 rows to validation/data/python/10_ex1_columns.csv
```

## Example 2: where the data came from

The result records when it was retrieved and from which dataflow; the package version comes from the package.

```python
print("retrieved_at:", df.attrs.get("retrieved_at"))
print("dataflow:    ", df.attrs.get("dataflow"))
print("version:     ", unicefdata.__version__)
```

```text
retrieved_at: 2026-12-12T18:59:18Z
dataflow:     CME
version:      3.1.0
```

## Example 3: the indicator's reference metadata

The reference record of each indicator, from UNICEF's Reference Data Manager (RDM), is attached to the result.

```python
rdm = df.attrs["rdm_metadata"]["CME_MRY0T4"]
print(sorted(rdm))
print("sector:", rdm.get("sector"))
print("domain:", rdm.get("domain"))
```

```text
['computation_method', 'concepts', 'custodian', 'data_sources', 'definition', 'domain', 'is_countdown2030', 'is_sdg', 'is_unicef_custodian', 'limitations', 'rationale', 'sdg_target', 'sector']
sector: Child mortality
domain: Child mortality
```

## Example 4: the metadata vintage

The vintage the indicator card reports, read without a request: when the shipped indicator registry was last synced with the RDM. The other shipped files carry dates of their own.

```python
card = get_indicator_card("CME_MRY0T4")
print("metadata vintage:", card["provenance"]["metadata_vintage"])
```

```text
metadata vintage: 2026-12-10T18:04:59.231038+00:00
```

## Example 5: a dimension the indicator does not have

CME_MRY0T4 has no residence dimension, so the selection is ignored, with a warning, and the rows are those of Example 1. Python keeps an empty `residence` column. The warning also comes back with the result, in `df.attrs["warnings"]`: its code, message and a hint naming what the dataflow serves.

```python
df = unicefData(indicator="CME_MRY0T4", countries=["BRA"], year="2020:2023", residence="U")
print(f"{len(df)} rows")
w = df.attrs["warnings"][0]
print("warning:", w["code"], "-", w["hint"])
print("residence values:", df["residence"].dropna().unique().tolist())
save_csv(df, "10_ex5_no_residence")
```

```text
Auto-detected dataflow 'CME'

<repo>\python\unicefdata\unicefdata.py:1272: UserWarning: CME_MRY0T4 has no residence dimension; the selection U is ignored
  df = client.fetch_indicator(

10_result_contents.py:64: DefaultsAppliedWarning: Note: CME_MRY0T4 - defaults applied; other values are available:
  sex: _T (default); also F M
  wealth: _T (default); also Q1 Q2 Q3 Q4 Q5
  Select them with the option, e.g. sex="F", or "ALL" for every value.
  df = unicefData(indicator="CME_MRY0T4", countries=["BRA"], year="2020:2023", residence="U")
----------------------------------------------------------------------
 Indicator: CME_MRY0T4  |  Dataflow: CME
----------------------------------------------------------------------
 Name:         Under-five mortality rate
 Description:  Probability of dying between birth and exactly 5 years of age,
               expressed per 1,000 live births
 Observations: 4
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
4 rows
warning: dimension_absent - CME serves sex, wealth_quintile
residence values: []
Saved 4 rows to validation/data/python/10_ex5_no_residence.csv
```

## Example 6: a shorter summary

`nometadata` prints the summary without the reference-metadata block; the record is still attached.

```python
df = unicefData(indicator="CME_MRY0T4", countries=["BRA"], year="2020:2023", nometadata=True)
print("record attached:", "CME_MRY0T4" in df.attrs.get("rdm_metadata", {}))
```

```text
Auto-detected dataflow 'CME'


10_result_contents.py:77: DefaultsAppliedWarning: Note: CME_MRY0T4 - defaults applied; other values are available:
  sex: _T (default); also F M
  wealth: _T (default); also Q1 Q2 Q3 Q4 Q5
  Select them with the option, e.g. sex="F", or "ALL" for every value.
  df = unicefData(indicator="CME_MRY0T4", countries=["BRA"], year="2020:2023", nometadata=True)
----------------------------------------------------------------------
Indicator: CME_MRY0T4 (Dataflow: CME)
Observations: 4
----------------------------------------------------------------------
  Use info("CME_MRY0T4") for detailed metadata
----------------------------------------------------------------------
record attached: True
```

## Example 7: no reference metadata

With `rdm_metadata=False`, neither the block nor the record.

```python
df = unicefData(indicator="CME_MRY0T4", countries=["BRA"], year="2020:2023", rdm_metadata=False)
print("record attached:", "CME_MRY0T4" in df.attrs.get("rdm_metadata", {}))
```

```text
Auto-detected dataflow 'CME'


10_result_contents.py:86: DefaultsAppliedWarning: Note: CME_MRY0T4 - defaults applied; other values are available:
  sex: _T (default); also F M
  wealth: _T (default); also Q1 Q2 Q3 Q4 Q5
  Select them with the option, e.g. sex="F", or "ALL" for every value.
  df = unicefData(indicator="CME_MRY0T4", countries=["BRA"], year="2020:2023", rdm_metadata=False)
----------------------------------------------------------------------
 Indicator: CME_MRY0T4  |  Dataflow: CME
----------------------------------------------------------------------
 Name:         Under-five mortality rate
 Description:  Probability of dying between birth and exactly 5 years of age,
               expressed per 1,000 live births
 Observations: 4
----------------------------------------------------------------------
 Tip: info("CME_MRY0T4") for full metadata, API query, and disaggregation codes
----------------------------------------------------------------------
record attached: False
```

---

[← 09 Errors and empty results](09_errors_empty.md) · [All examples](../README.md)
