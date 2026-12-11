# 06 Dataflow fallback

Indicators whose data sit in a dataflow other than the one their prefix suggests are still found.

Rendered with unicefData 3.0.0, Stata 17 (MP)

[All examples](../README.md) · [unicefData README](../../../README.md) · This page in [R](../../../r/examples/output/06_fallback.md) · [Python](../../../python/examples/output/06_fallback.md) · **Stata**

```stata
local years "2015:2024"
```

## The five tests

Each test prints OK (rows), EMPTY (no rows) or FAIL (an error).

```stata
capture program drop check
program define check, rclass
    args rc
    if (`rc' != 0) {
        display "FAIL (error r(`rc'))"
        return scalar ok = 0
        return scalar failed = 1
    }
    else if (_N == 0) {
        display "EMPTY (no rows)"
        return scalar ok = 0
        return scalar failed = 0
    }
    else {
        display "OK (" _N " rows)"
        return scalar ok = 1
        return scalar failed = 0
    }
end

local returned 0
local failed 0
```

Test 1: CME_MRY0T4. Under-five mortality for Afghanistan, Albania and the United States.

```stata
capture noisily unicefdata, indicator(CME_MRY0T4) countries(AFG ALB USA) year(`years') clear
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
 Observations: 30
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
local rc = _rc
check `rc'
```

```text
OK (30 rows)
```

```stata
local returned = `returned' + r(ok)
local failed = `failed' + r(failed)
if (`rc' == 0) save_csv 06_test1_mortality
```

```text
Saved validation/data/stata/06_test1_mortality.csv (30 rows)
```

Test 2: NT_ANT_HAZ_NE2_MOD. Stunting for Afghanistan, Albania and the United States.

```stata
capture noisily unicefdata, indicator(NT_ANT_HAZ_NE2_MOD) countries(AFG ALB USA) year(`years') clear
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
local rc = _rc
check `rc'
```

```text
OK (30 rows)
```

```stata
local returned = `returned' + r(ok)
local failed = `failed' + r(failed)
if (`rc' == 0) save_csv 06_test2_stunting
```

```text
Saved validation/data/stata/06_test2_stunting.csv (30 rows)
```

Test 3: ED_CR_L1_UIS_MOD. Primary completion rate for Afghanistan, Albania and the United States.

```stata
capture noisily unicefdata, indicator(ED_CR_L1_UIS_MOD) countries(AFG ALB USA) year(`years') clear
```

```text
Auto-detected dataflow 'EDUCATION_UIS_SDG'
Fetching page 1...
Note: ED_CR_L1_UIS_MOD - defaults applied; other values are available:
  sex: _T (default); also F M
  Select them with the option, e.g. sex(F), or ALL for every value.

----------------------------------------------------------------------
 Indicator: ED_CR_L1_UIS_MOD  |  Dataflow: EDUCATION_UIS_SDG
----------------------------------------------------------------------
 Name:         Completion rate for children of primary school age (Modeled)
 Observations: 30
----------------------------------------------------------------------

Tip: Use unicefdata, info(ED_CR_L1_UIS_MOD) for full metadata, API query, and disaggregation codes
----------------------------------------------------------------------
```

```stata
local rc = _rc
check `rc'
```

```text
OK (30 rows)
```

```stata
local returned = `returned' + r(ok)
local failed = `failed' + r(failed)
if (`rc' == 0) save_csv 06_test3_education
```

```text
Saved validation/data/stata/06_test3_education.csv (30 rows)
```

Test 4: PT_F_20-24_MRD_U18_TND. Child marriage for Afghanistan and Albania.

```stata
capture noisily unicefdata, indicator(PT_F_20-24_MRD_U18_TND) countries(AFG ALB) year(`years') clear
```

```text
Auto-detected dataflow 'PT_CM'
Fetching page 1...

----------------------------------------------------------------------
 Indicator: PT_F_20-24_MRD_U18_TND  |  Dataflow: PT_CM
----------------------------------------------------------------------
 Name:         Percentage of women aged 20 to 24 years who were first married or in union
 Observations: 3
----------------------------------------------------------------------

Tip: Use unicefdata, info(PT_F_20-24_MRD_U18_TND) for full metadata, API query, and disaggregation codes
----------------------------------------------------------------------
```

```stata
local rc = _rc
check `rc'
```

```text
OK (3 rows)
```

```stata
local returned = `returned' + r(ok)
local failed = `failed' + r(failed)
if (`rc' == 0) save_csv 06_test4_child_marriage
```

```text
Saved validation/data/stata/06_test4_child_marriage.csv (3 rows)
```

Test 5: PT_F_PS-SX_V_PTNR_12MNTH. Intimate partner violence for Afghanistan and Albania.

```stata
capture noisily unicefdata, indicator(PT_F_PS-SX_V_PTNR_12MNTH) countries(AFG ALB) year(`years') clear
```

```text
Auto-detected dataflow 'PT'
Fetching page 1...
Note: PT_F_PS-SX_V_PTNR_12MNTH - defaults applied; other values are available:
  age: Y15T49 (default); also Y15T19 Y20T24 Y25T29 Y30T39 Y40T49
  wealth: _T (default); also Q1 Q2 Q3 Q4 Q5
  residence: _T (default); also R U
  Select them with the option, e.g. age(Y15T19), or ALL for every value.

----------------------------------------------------------------------
 Indicator: PT_F_PS-SX_V_PTNR_12MNTH  |  Dataflow: PT
----------------------------------------------------------------------
 Name:         Percentage of ever-partnered girls aged 15 to 19 years who have experienced
 Observations: 1
----------------------------------------------------------------------

Tip: Use unicefdata, info(PT_F_PS-SX_V_PTNR_12MNTH) for full metadata, API query, and disaggregation codes
----------------------------------------------------------------------

  RDM Reference Metadata: PT_F_PS-SX_V_PTNR_12MNTH
    This indicator measures the percentage of ever-partnered girls aged 15 to 19 years who have experienced physical
      and/or sexual violence by a current or forme...
    Sector:    Child protection and development > Child Protection > Domestic violence
    SDG:       no
    Why it matters (paragraph 1 of 2 — fullmetadata for all)
      Intimate partner violence is one of the most common forms of violence that women face globally. Given prevailing
      social norms that sanction male dominance over women, male violence towards their female intimate partners is
      often perceived as an ordinary/normal element of relationships in the context of marriage or other
      unions/relationships. Violence against women is an extreme manifestation of gender inequality and
      discrimination.
    Concepts (paragraph 1 of 2 — fullmetadata for all)
      The different forms of violence included in the indicator are defined as follows: 1. Physical violence consists
      of acts aimed at physically hurting the victim and include, but are not limited to acts like pushing, grabbing,
      twisting the arm, pulling hair, slapping, kicking, biting, hitting with a fist or object, trying to strangle or
      suffocate, burning or scalding on purpose, or threatening or attacking with some sort of weapon, gun or knife.
    Computation method
      Number of ever-partnered girls aged 15-19 years who who have experienced physical and/or sexual violence by a
      current or former intimate partner in the last 12 months (numerator) divided by number of ever-partnered girls
      aged 15-19 years (denominator) multipled by 100.
    Limitations
      The availability of comparable data remains a challenge in this area as many data collection efforts have relied
      on different survey methodologies, or used different definitions of partner or spousal violence and recall
      periods. Many survey measures and/or reports lack disaggregation by different forms of intimate partner
      violence. There are often differences in survey question formulations and/or denominators e.g. all women
      [various age ranges], or only ever-married/partnered or currently married/partnered women). There is also
      heterogeneity in age groups sampled and reported on. The quality of interviewer training also likely varies,
      although this is difficult to quantify. Willingness to discuss experiences of violence and understanding of
      relevant concepts may also differ according to how the survey is implemented and the social/cultural context,
      and this can affect reported prevalence levels.
    Tip: unicefdata describe, indicator(PT_F_PS-SX_V_PTNR_12MNTH) for the full RDM record
    RDM record: https://rdmapi.unicef.org/api/indicators/PT_F_PS-SX_V_PTNR_12MNTH
```

```stata
local rc = _rc
check `rc'
```

```text
OK (1 rows)
```

```stata
local returned = `returned' + r(ok)
local failed = `failed' + r(failed)
if (`rc' == 0) save_csv 06_test5_violence
```

```text
Saved validation/data/stata/06_test5_violence.csv (1 rows)
```

## Summary

```stata
display "`returned' of 5 returned data"
```

```text
5 of 5 returned data
```

```stata
* An error is a failure; an empty result is not. All five tests have
* printed, so the example now stops if any fetch failed.
if (`failed' > 0) {
    display as error "`failed' of 5 fetches failed"
    exit 459
}
```

---

[← 05 Disaggregation](05_disaggregation.md) · [All examples](../README.md) · [07 Country aggregates →](07_country_aggregates.md)
