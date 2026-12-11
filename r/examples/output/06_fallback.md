# 06 Dataflow fallback

Indicators whose data sit in a dataflow other than the one their prefix suggests are still found.

Rendered with unicefData 3.0.0, R 4.6.1.

[All examples](../README.md) · [unicefData README](../../../README.md) · This page in **R** · [Python](../../../python/examples/output/06_fallback.md) · [Stata](../../../stata/examples/output/06_fallback.md)

```r
source("_setup.R")
```

## The five tests

Each indicator is fetched without naming its dataflow, for 2015 to 2024. Each test prints OK (rows), EMPTY (no rows) or FAIL (an error).

```r
n_failed <- 0
check <- function(test, df) {
  if (inherits(df, "error")) {
    cat(test, "FAIL:", conditionMessage(df), "\n")
    n_failed <<- n_failed + 1
    return(FALSE)
  }
  if (nrow(df) == 0) {
    cat(test, "EMPTY (no rows)\n")
    return(FALSE)
  }
  cat(test, " OK (", nrow(df), " rows)\n", sep = "")
  TRUE
}
returned <- logical(0)
```

Test 1: under-five mortality (CME_MRY0T4) for Afghanistan, Albania and the United States.

```r
df <- tryCatch(
  unicefData(indicator = "CME_MRY0T4", countries = c("AFG", "ALB", "USA"), year = "2015:2024"),
  error = function(e) e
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
 Observations: 30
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
returned["test1"] <- check("Test 1 CME_MRY0T4:", df)
```

```text
Test 1 CME_MRY0T4: OK (30 rows)
```

```r
if (is.data.frame(df)) save_csv(df, "06_test1_mortality")
```

```text
Saved validation/data/r/06_test1_mortality.csv (30 rows)
```

Test 2: stunting (NT_ANT_HAZ_NE2_MOD) for Afghanistan, Albania and the United States.

```r
df <- tryCatch(
  unicefData(indicator = "NT_ANT_HAZ_NE2_MOD", countries = c("AFG", "ALB", "USA"), year = "2015:2024"),
  error = function(e) e
)
```

```text
Auto-detected dataflow 'NUTRITION'
Fetching 'NT_ANT_HAZ_NE2_MOD' from 'NUTRITION'...
Using metadata for NT_ANT_HAZ_NE2_MOD: dimensions with totals = AGE, HEAD_OF_HOUSE, MATERNAL_EDU_LVL, RESIDENCE, SEX, WEALTH_QUINTILE
Note: NT_ANT_HAZ_NE2_MOD - defaults applied; other values are available:
  sex: _T (default); also F M
  Select them with the option, e.g. sex = "F", or "ALL" for every value.
Applied filters: sex: _T; wealth_quintile: _T (Default); residence: _T (Default); maternal_edu_lvl: _T (Default); head_of_house: _T (Default).
----------------------------------------------------------------------
 Indicator: NT_ANT_HAZ_NE2_MOD  |  Dataflow: NUTRITION
----------------------------------------------------------------------
 Name:         Height-for-age <-2 SD (stunting), Modeled Estimates
 Description:  Percentage of under-fives falling below minus 2 standard
               deviations (moderate and severe) from the median height-for-age
               of the reference population
 Observations: 30
----------------------------------------------------------------------
 Tip: unicefInfo("NT_ANT_HAZ_NE2_MOD") for full metadata, API query, and disaggregation codes
----------------------------------------------------------------------

  RDM Reference Metadata: NT_ANT_HAZ_NE2_MOD
    Percentage of under-fives falling below minus 2 standard deviations
      (moderate and severe) from the median height-for-age of the reference
      population
    Sector:    Nutrition > Anthropometry > Child Anthropometry
    SDG:       yes
    Tip: unicefDescribe("NT_ANT_HAZ_NE2_MOD") for the full RDM record
    RDM record: https://rdmapi.unicef.org/api/indicators/NT_ANT_HAZ_NE2_MOD
```

```r
returned["test2"] <- check("Test 2 NT_ANT_HAZ_NE2_MOD:", df)
```

```text
Test 2 NT_ANT_HAZ_NE2_MOD: OK (30 rows)
```

```r
if (is.data.frame(df)) save_csv(df, "06_test2_stunting")
```

```text
Saved validation/data/r/06_test2_stunting.csv (30 rows)
```

Test 3: primary completion rate (ED_CR_L1_UIS_MOD) for Afghanistan, Albania and the United States.

```r
df <- tryCatch(
  unicefData(indicator = "ED_CR_L1_UIS_MOD", countries = c("AFG", "ALB", "USA"), year = "2015:2024"),
  error = function(e) e
)
```

```text
Auto-detected dataflow 'EDUCATION_UIS_SDG'
Fetching 'ED_CR_L1_UIS_MOD' from 'EDUCATION_UIS_SDG'...
Using metadata for ED_CR_L1_UIS_MOD: dimensions with totals = RESIDENCE, SEX, WEALTH_QUINTILE
Note: ED_CR_L1_UIS_MOD - defaults applied; other values are available:
  sex: _T (default); also F M
  Select them with the option, e.g. sex = "F", or "ALL" for every value.
Applied filters: sex: _T; wealth_quintile: _T (Default); residence: _T (Default).
----------------------------------------------------------------------
 Indicator: ED_CR_L1_UIS_MOD  |  Dataflow: EDUCATION_UIS_SDG
----------------------------------------------------------------------
 Name:         Completion rate for children of primary school age (Modeled)
 Observations: 30
----------------------------------------------------------------------
 Tip: unicefInfo("ED_CR_L1_UIS_MOD") for full metadata, API query, and disaggregation codes
----------------------------------------------------------------------
```

```r
returned["test3"] <- check("Test 3 ED_CR_L1_UIS_MOD:", df)
```

```text
Test 3 ED_CR_L1_UIS_MOD: OK (30 rows)
```

```r
if (is.data.frame(df)) save_csv(df, "06_test3_education")
```

```text
Saved validation/data/r/06_test3_education.csv (30 rows)
```

Test 4: child marriage (PT_F_20-24_MRD_U18_TND) for Afghanistan and Albania.

```r
df <- tryCatch(
  unicefData(indicator = "PT_F_20-24_MRD_U18_TND", countries = c("AFG", "ALB"), year = "2015:2024"),
  error = function(e) e
)
```

```text
Auto-detected dataflow 'PT'
Fetching 'PT_F_20-24_MRD_U18_TND' from 'PT'...
Request failed [404]. Retrying in 1 seconds...
Request failed [404]. Retrying in 3.2 seconds...
No data in 'PT' with the year filter; retrying without it...
Request failed [404]. Retrying in 1.6 seconds...
Request failed [404]. Retrying in 3.2 seconds...
Trying fallback dataflow 'PT_CM'...
Fetching 'PT_F_20-24_MRD_U18_TND' from 'PT_CM'...
Using metadata for PT_F_20-24_MRD_U18_TND: dimensions with totals = AGE, CH_MARRIAGE_STATUS, EDUCATION_LEVEL, ETHNIC_GROUP, PROJ_SCENARIO, RELIGIOUS_GROUP, RESIDENCE, SCHOOL_ED_LEVEL, SEX, WEALTH_QUINTILE
Applied filters: sex: _T; wealth_quintile: _T (Default); residence: _T (Default); education_level: _T (Default); ethnic_group: _T (Default); ch_marriage_status: _T (Default); proj_scenario: _T (Default); religious_group: _T (Default); school_ed_level: _T (Default).
----------------------------------------------------------------------
 Indicator: PT_F_20-24_MRD_U18_TND  |  Dataflow: PT_CM
----------------------------------------------------------------------
 Name:         Percentage of women aged 20 to 24 years who were first married or in union before age 18 (UNICEF analysis, trend)
 Observations: 3
----------------------------------------------------------------------
 Tip: unicefInfo("PT_F_20-24_MRD_U18_TND") for full metadata, API query, and disaggregation codes
----------------------------------------------------------------------
```

```r
returned["test4"] <- check("Test 4 PT_F_20-24_MRD_U18_TND:", df)
```

```text
Test 4 PT_F_20-24_MRD_U18_TND: OK (3 rows)
```

```r
if (is.data.frame(df)) save_csv(df, "06_test4_child_marriage")
```

```text
Saved validation/data/r/06_test4_child_marriage.csv (3 rows)
```

Test 5: intimate partner violence (PT_F_PS-SX_V_PTNR_12MNTH) for Afghanistan and Albania.

```r
df <- tryCatch(
  unicefData(indicator = "PT_F_PS-SX_V_PTNR_12MNTH", countries = c("AFG", "ALB"), year = "2015:2024"),
  error = function(e) e
)
```

```text
Auto-detected dataflow 'PT'
Fetching 'PT_F_PS-SX_V_PTNR_12MNTH' from 'PT'...
Using metadata for PT_F_PS-SX_V_PTNR_12MNTH: dimensions with totals = AGE, EDUCATION_LEVEL, NUMBER_CHLD, RESIDENCE, SEX, WEALTH_QUINTILE
Note: PT_F_PS-SX_V_PTNR_12MNTH - defaults applied; other values are available:
  age: Y15T49 (default); also Y15T19 Y20T24 Y25T29 Y30T39 Y40T49
  wealth: _T (default); also Q1 Q2 Q3 Q4 Q5
  residence: _T (default); also R U
  Select them with the option, e.g. age = "Y15T19", or "ALL" for every value.
Applied filters: sex: _T; age: Y15T49 (Default - _T not served); wealth_quintile: _T (Default); residence: _T (Default); education_level: _T (Default); number_chld: _T (Default).
----------------------------------------------------------------------
 Indicator: PT_F_PS-SX_V_PTNR_12MNTH  |  Dataflow: PT
----------------------------------------------------------------------
 Name:         Percentage of ever-partnered girls aged 15 to 19 years who have experienced physical and/or sexual violence by a current or former intimate partner in the last 12 months
 Description:  This indicator measures the percentage of ever-partnered girls
               aged 15 to 19 years who have experienced physical and/or sexual
               violence by a current or former intimate partner in the last 12
               months. The forms of violence specified under this indicator
               are presented in under 'Concepts'. This in...
 Observations: 1
----------------------------------------------------------------------
 Tip: unicefInfo("PT_F_PS-SX_V_PTNR_12MNTH") for full metadata, API query, and disaggregation codes
----------------------------------------------------------------------

  RDM Reference Metadata: PT_F_PS-SX_V_PTNR_12MNTH
    This indicator measures the percentage of ever-partnered girls aged 15 to
      19 years who have experienced physical and/or sexual violence by a
      current or forme...
    Sector:    Child protection and development > Child Protection > Domestic violence
    SDG:       no
    Why it matters (paragraph 1 of 2 - fullmetadata = TRUE for all)
      Intimate partner violence is one of the most common forms of violence
      that women face globally. Given prevailing social norms that sanction
      male dominance over women, male violence towards their female intimate
      partners is often perceived as an ordinary/normal element of
      relationships in the context of marriage or other unions/relationships.
      Violence against women is an extreme manifestation of gender inequality
      and discrimination.
    Concepts (paragraph 1 of 2 - fullmetadata = TRUE for all)
      The different forms of violence included in the indicator are defined as
      follows: 1. Physical violence consists of acts aimed at physically
      hurting the victim and include, but are not limited to acts like
      pushing, grabbing, twisting the arm, pulling hair, slapping, kicking,
      biting, hitting with a fist or object, trying to strangle or suffocate,
      burning or scalding on purpose, or threatening or attacking with some
      sort of weapon, gun or knife.
    Computation method
      Number of ever-partnered girls aged 15-19 years who who have experienced
      physical and/or sexual violence by a current or former intimate partner
      in the last 12 months (numerator) divided by number of ever-partnered
      girls aged 15-19 years (denominator) multipled by 100.
    Limitations
      The availability of comparable data remains a challenge in this area as
      many data collection efforts have relied on different survey
      methodologies, or used different definitions of partner or spousal
      violence and recall periods. Many survey measures and/or reports lack
      disaggregation by different forms of intimate partner violence. There
      are often differences in survey question formulations and/or
      denominators e.g. all women [various age ranges], or only
      ever-married/partnered or currently married/partnered women). There is
      also heterogeneity in age groups sampled and reported on. The quality of
      interviewer training also likely varies, although this is difficult to
      quantify. Willingness to discuss experiences of violence and
      understanding of relevant concepts may also differ according to how the
      survey is implemented and the social/cultural context, and this can
      affect reported prevalence levels.
    Tip: unicefDescribe("PT_F_PS-SX_V_PTNR_12MNTH") for the full RDM record
    RDM record: https://rdmapi.unicef.org/api/indicators/PT_F_PS-SX_V_PTNR_12MNTH
```

```r
returned["test5"] <- check("Test 5 PT_F_PS-SX_V_PTNR_12MNTH:", df)
```

```text
Test 5 PT_F_PS-SX_V_PTNR_12MNTH: OK (1 rows)
```

```r
if (is.data.frame(df)) save_csv(df, "06_test5_violence")
```

```text
Saved validation/data/r/06_test5_violence.csv (1 rows)
```

## Summary

```r
cat(sum(returned), "of", length(returned), "returned data\n")
```

```text
5 of 5 returned data
```

```r
# An error is a failure; an empty result is not. All five tests have
# printed, so the example now stops if any fetch failed.
if (n_failed > 0) stop(n_failed, " of ", length(returned), " fetches failed", call. = FALSE)
```

---

[← 05 Disaggregation](05_disaggregation.md) · [All examples](../README.md) · [07 Country aggregates →](07_country_aggregates.md)

