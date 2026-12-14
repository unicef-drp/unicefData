# 10 What a result carries

The columns of a result, the record of where it came from, and the indicator reference metadata attached to it.

Rendered with unicefData 3.1.0, Stata 17 (MP)

[All examples](../README.md) · [unicefData README](../../../README.md) · This page in [R](../../../r/examples/output/10_result_contents.md) · [Python](../../../python/examples/output/10_result_contents.md) · **Stata**

```stata
local call "indicator(CME_MRY0T4) countries(BRA) year(2020:2023)"
```

## Example 1: the columns

Under-five mortality (CME_MRY0T4) for Brazil, 2020 to 2023. Stata drops the columns that are empty for this result.

```stata
unicefdata, `call' clear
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
 Observations: 4
----------------------------------------------------------------------

Tip: Use unicefdata, info(CME_MRY0T4) for full metadata, API query, and disaggregation codes
----------------------------------------------------------------------

  RDM Reference Metadata: CME_MRY0T4
    Probability of dying between birth and exactly 5 years of age, expressed per 1,000 live births
    Sector:    Child mortality
    SDG:       yes  (target 3.2.1)
    Custodian: Inter-Governmental Mortality Estimates
    Sources:   Census; CRVS; Other; WFS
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
display _N " rows, " c(k) " variables"
```

```text
4 rows, 14 variables
```

```stata
describe, simple
```

```text
iso3          period        indicator     value         sex           lower_bound   obs_status
country       geo_type      indicator_~e  unit          wealth_qui~e  upper_bound   data_source
```

```stata
list in 1, noobs abbreviate(16)
```

```text
  +--------------------------------------------------------------------------------------------------------------+
  | iso3 | country | period | geo_type |  indicator |            indicator_name |     value |         unit | sex |
  |  BRA |  Brazil |   2020 |  country | CME_MRY0T4 | Under-five mortality rate | 14.873612 | D_PER_1000_B |  _T |
  |--------------------------------------------------------------------------------------------------------------|
  |    wealth_quintile     |    lower_bound     |     upper_bound     |     obs_status     |     data_source     |
  |                 _T     |      13.903759     |       15.895706     |              A     |         UN_IGME     |
  +--------------------------------------------------------------------------------------------------------------+
```

```stata
save_csv 10_ex1_columns
```

```text
Saved validation/data/stata/10_ex1_columns.csv (4 rows)
```

## Example 2: where the data came from

The result records the package version, when it was retrieved, the dataflow and the call itself, as characteristics of the dataset.

```stata
foreach c in version retrieved_at dataflow syntax {
    display "unicefdata_`c': `: char _dta[unicefdata_`c']'"
}
```

```text
unicefdata_version: 3.0.0
unicefdata_retrieved_at: 2026-12-12T19:00:22Z
unicefdata_dataflow: CME
unicefdata_syntax: unicefdata, indicator(CME_MRY0T4) countries(BRA) year(2020:2023) clear
```

## Example 3: the indicator's reference metadata

The reference record of each indicator, from UNICEF's Reference Data Manager (RDM), is attached to the dataset as characteristics.

```stata
local fields ""
foreach f in definition sector domain custodian sources sdg_target flags rationale concepts method limitations {
    if (`"`: char _dta[rdm_`f'_CME_MRY0T4]'"' != "") local fields "`fields' `f'"
}
display "fields:`fields'"
```

```text
fields: definition sector domain custodian sources sdg_target flags rationale concepts method limitations
```

```stata
display "sector: `: char _dta[rdm_sector_CME_MRY0T4]'"
```

```text
sector: Child mortality
```

```stata
display "domain: `: char _dta[rdm_domain_CME_MRY0T4]'"
```

```text
domain: Child mortality
```

## Example 4: the metadata vintage

The vintage the indicator card reports, read without a request: when the shipped indicator registry was last synced with the RDM. The other shipped files carry dates of their own.

```stata
quietly unicefdata describe, indicator(CME_MRY0T4) nodownload
display "metadata vintage: `r(metadata_vintage)'"
```

```text
metadata vintage: 2026-12-10T18:04:59.231038+00:00
```

## Example 5: a dimension the indicator does not have

CME_MRY0T4 has no residence dimension, so the selection is ignored, with a warning, and the rows are those of Example 1. Stata has no `residence` variable. The warning also comes back in r(): `r(warning_codes)`, and the code, message and a hint naming what the dataflow serves in `r(warning_1_code)`, `r(warning_1_message)` and `r(warning_1_hint)`.

```stata
unicefdata, `call' residence(U) clear
```

```text
Auto-detected dataflow 'CME'
Fetching page 1...
Note: CME_MRY0T4 has no residence dimension; the selection U is ignored
Note: CME_MRY0T4 - defaults applied; other values are available:
  sex: _T (default); also F M
  wealth: _T (default); also Q1 Q2 Q3 Q4 Q5
  Select them with the option, e.g. sex(F), or ALL for every value.

----------------------------------------------------------------------
 Indicator: CME_MRY0T4  |  Dataflow: CME
----------------------------------------------------------------------
 Name:         Under-five mortality rate
 Description:  Probability of dying between birth and exactly 5 years of age, expressed
 Observations: 4
----------------------------------------------------------------------

Tip: Use unicefdata, info(CME_MRY0T4) for full metadata, API query, and disaggregation codes
----------------------------------------------------------------------

  RDM Reference Metadata: CME_MRY0T4
    Probability of dying between birth and exactly 5 years of age, expressed per 1,000 live births
    Sector:    Child mortality
    SDG:       yes  (target 3.2.1)
    Custodian: Inter-Governmental Mortality Estimates
    Sources:   Census; CRVS; Other; WFS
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
display _N " rows"
```

```text
4 rows
```

```stata
display "warning: " r(warning_1_code) " - " r(warning_1_hint)
```

```text
warning: dimension_absent - CME serves sex, wealth_quintile
```

```stata
capture confirm variable residence
display cond(_rc, "no residence variable", "a residence variable")
```

```text
no residence variable
```

```stata
save_csv 10_ex5_no_residence
```

```text
Saved validation/data/stata/10_ex5_no_residence.csv (4 rows)
```

## Example 6: a shorter summary

`nometadata` prints the summary without the reference-metadata block; the record is still attached.

```stata
unicefdata, `call' nometadata clear
```

```text
Auto-detected dataflow 'CME'
Fetching page 1...
Note: CME_MRY0T4 - defaults applied; other values are available:
  sex: _T (default); also F M
  wealth: _T (default); also Q1 Q2 Q3 Q4 Q5
  Select them with the option, e.g. sex(F), or ALL for every value.

----------------------------------------------------------------------
Indicator: CME_MRY0T4 (Dataflow: CME)
Observations: 4
----------------------------------------------------------------------
  Use unicefdata, info(CME_MRY0T4) for detailed metadata
----------------------------------------------------------------------
```

```stata
display "record attached: " cond(`"`: char _dta[rdm_definition_CME_MRY0T4]'"' != "", "yes", "no")
```

```text
record attached: yes
```

## Example 7: no reference metadata

With `nordmmeta`, neither the block nor the record.

```stata
unicefdata, `call' nordmmeta clear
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
 Observations: 4
----------------------------------------------------------------------

Tip: Use unicefdata, info(CME_MRY0T4) for full metadata, API query, and disaggregation codes
----------------------------------------------------------------------
```

```stata
display "record attached: " cond(`"`: char _dta[rdm_definition_CME_MRY0T4]'"' != "", "yes", "no")
```

```text
record attached: no
```

---

[← 09 Errors and empty results](09_errors_empty.md) · [All examples](../README.md)
