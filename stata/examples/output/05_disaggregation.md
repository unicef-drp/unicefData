# 05 Disaggregation

Break an indicator down by sex, wealth quintile, residence, education level and disability, one dimension or several at once, and see what the defaults leave out.

Rendered with unicefData 3.0.0, Stata 17 (MP)

[All examples](../README.md) · [unicefData README](../../../README.md) · This page in [R](../../../r/examples/output/05_disaggregation.md) · [Python](../../../python/examples/output/05_disaggregation.md) · **Stata**

```stata
local years "2015:2024"
```

## Example 1: by sex

Under-five mortality (CME_MRY0T4) for boys and girls in Albania, the United States and Brazil.

```stata
unicefdata, indicator(CME_MRY0T4) countries(ALB USA BRA) year(`years') sex(M F) clear
```

```text
Auto-detected dataflow 'CME'
Fetching page 1...

----------------------------------------------------------------------
 Indicator: CME_MRY0T4  |  Dataflow: CME
----------------------------------------------------------------------
 Name:         Under-five mortality rate
 Description:  Probability of dying between birth and exactly 5 years of age, expressed
 Observations: 60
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
display _N " rows"
```

```text
60 rows
```

```stata
tabulate iso3 sex
```

```text
                      |       Sex code
    ISO3 country code |         F          M |     Total
----------------------+----------------------+----------
                  ALB |        10         10 |        20
                  BRA |        10         10 |        20
                  USA |        10         10 |        20
----------------------+----------------------+----------
                Total |        30         30 |        60
```

```stata
list iso3 period sex value if _n <= 5, clean noobs
```

```text
    iso3   period   sex       value
     ALB     2015     M   10.173071
     ALB     2015     F   8.9625341
     ALB     2016     M   9.9970902
     ALB     2016     F   8.7773644
     ALB     2017     F   8.6881932
```

```stata
save_csv 05_ex1_by_sex
```

```text
Saved validation/data/stata/05_ex1_by_sex.csv (60 rows)
```

## Example 2: by wealth quintile

Stunting from household surveys (NT_ANT_HAZ_NE2) in the poorest (Q1) and richest (Q5) quintiles in India, Nigeria and Ethiopia.

```stata
unicefdata, indicator(NT_ANT_HAZ_NE2) countries(IND NGA ETH) year(`years') wealth(Q1 Q5) clear
```

```text
Auto-detected dataflow 'NUTRITION'
Fetching page 1...
Note: NT_ANT_HAZ_NE2 - defaults applied; other values are available:
  sex: _T (default); also F M
  age: _T (default); also M0T11 M0T23 M0T5 M12T17 M12T23 M18T23 M24T29 M24T35 M24T59 M30T35 M36T41 M36T47 M42T47 M48T53
> M48T59 M54T59 M6T11
  residence: _T (default); also R U
  Select them with the option, e.g. sex(F), or ALL for every value.

----------------------------------------------------------------------
 Indicator: NT_ANT_HAZ_NE2  |  Dataflow: NUTRITION
----------------------------------------------------------------------
 Name:         Height-for-age <-2 SD (stunting)
 Description:  Percentage of under-fives falling below minus 2 standard deviations
 Observations: 14
----------------------------------------------------------------------

Tip: Use unicefdata, info(NT_ANT_HAZ_NE2) for full metadata, API query, and disaggregation codes
----------------------------------------------------------------------

  RDM Reference Metadata: NT_ANT_HAZ_NE2
    Percentage of under-fives falling below minus 2 standard deviations (moderate and severe) from the median
      height-for-age of the reference population
    Sector:    Nutrition > Anthropometry > Child Anthropometry
    SDG:       yes  (target 2.2.1)
    Why it matters
      Child stunting refers to a child who is too short for his or her age and is the result of chronic or recurrent
      malnutrition. Stunting is a contributing risk factor to child mortality and is also a marker of inequalities in
      human development. Stunted children fail to reach their physical and cognitive potential. Child stunting is also
      one of the World Health Assembly 2025 global nutrition target indicators.
    Concepts
      NA.
    Computation method
      Survey estimates are based on standardized methodology using the WHO Child Growth Standards as described
      elsewhere (1). Global and regional estimates are based on methodology outlined in UNICEF-WHO-The World Bank:
      Joint child malnutrition estimates – Levels and trends (2,3)
    Limitations
      Survey estimates come with levels of uncertainty due to both sampling error and non-sampling error (e.g.
      measurement technical error, recording error etc.,). None of the two sources of errors have been fully taken
      into account for deriving estimates neither at country nor at regional and global levels.
    Tip: unicefdata describe, indicator(NT_ANT_HAZ_NE2) for the full RDM record
    RDM record: https://rdmapi.unicef.org/api/indicators/NT_ANT_HAZ_NE2
```

```stata
display _N " rows"
```

```text
14 rows
```

```stata
tabulate iso3 wealth_quintile
```

```text
      ISO3 |
   country | Wealth quintile code
      code |        Q1         Q5 |     Total
-----------+----------------------+----------
       ETH |         2          2 |         4
       IND |         3          3 |         6
       NGA |         2          2 |         4
-----------+----------------------+----------
     Total |         7          7 |        14
```

```stata
list iso3 period wealth_quintile value if _n <= 5, clean noobs
```

```text
    iso3   period   wealth~e     value
     ETH     2016         Q5    25.846
     ETH     2016         Q1   44.5319
     ETH     2019         Q5   22.6382
     ETH     2019         Q1   43.3096
     IND     2015         Q1   50.7373
```

```stata
save_csv 05_ex2_by_wealth
```

```text
Saved validation/data/stata/05_ex2_by_wealth.csv (14 rows)
```

## Example 3: by residence

Survey stunting in urban (U) and rural (R) areas of the same countries.

```stata
unicefdata, indicator(NT_ANT_HAZ_NE2) countries(IND NGA ETH) year(`years') residence(U R) clear
```

```text
Auto-detected dataflow 'NUTRITION'
Fetching page 1...
Note: NT_ANT_HAZ_NE2 - defaults applied; other values are available:
  sex: _T (default); also F M
  age: _T (default); also M0T11 M0T23 M0T5 M12T17 M12T23 M18T23 M24T29 M24T35 M24T59 M30T35 M36T41 M36T47 M42T47 M48T53
> M48T59 M54T59 M6T11
  wealth: _T (default); also B20 B40 B60 B80 Q1 Q2 Q3 Q4 Q5 R20 R40 R60 R80
  Select them with the option, e.g. sex(F), or ALL for every value.

----------------------------------------------------------------------
 Indicator: NT_ANT_HAZ_NE2  |  Dataflow: NUTRITION
----------------------------------------------------------------------
 Name:         Height-for-age <-2 SD (stunting)
 Description:  Percentage of under-fives falling below minus 2 standard deviations
 Observations: 14
----------------------------------------------------------------------

Tip: Use unicefdata, info(NT_ANT_HAZ_NE2) for full metadata, API query, and disaggregation codes
----------------------------------------------------------------------

  RDM Reference Metadata: NT_ANT_HAZ_NE2
    Percentage of under-fives falling below minus 2 standard deviations (moderate and severe) from the median
      height-for-age of the reference population
    Sector:    Nutrition > Anthropometry > Child Anthropometry
    SDG:       yes  (target 2.2.1)
    Why it matters
      Child stunting refers to a child who is too short for his or her age and is the result of chronic or recurrent
      malnutrition. Stunting is a contributing risk factor to child mortality and is also a marker of inequalities in
      human development. Stunted children fail to reach their physical and cognitive potential. Child stunting is also
      one of the World Health Assembly 2025 global nutrition target indicators.
    Concepts
      NA.
    Computation method
      Survey estimates are based on standardized methodology using the WHO Child Growth Standards as described
      elsewhere (1). Global and regional estimates are based on methodology outlined in UNICEF-WHO-The World Bank:
      Joint child malnutrition estimates – Levels and trends (2,3)
    Limitations
      Survey estimates come with levels of uncertainty due to both sampling error and non-sampling error (e.g.
      measurement technical error, recording error etc.,). None of the two sources of errors have been fully taken
      into account for deriving estimates neither at country nor at regional and global levels.
    Tip: unicefdata describe, indicator(NT_ANT_HAZ_NE2) for the full RDM record
    RDM record: https://rdmapi.unicef.org/api/indicators/NT_ANT_HAZ_NE2
```

```stata
display _N " rows"
```

```text
14 rows
```

```stata
tabulate iso3 residence
```

```text
      ISO3 |
   country |    Residence type
      code |         R          U |     Total
-----------+----------------------+----------
       ETH |         2          2 |         4
       IND |         3          3 |         6
       NGA |         2          2 |         4
-----------+----------------------+----------
     Total |         7          7 |        14
```

```stata
list iso3 period residence value if _n <= 5, clean noobs
```

```text
    iso3   period   reside~e     value
     ETH     2016          U   25.6293
     ETH     2016          R   39.8826
     ETH     2019          R   40.3659
     ETH     2019          U   26.2143
     IND     2015          R    40.674
```

```stata
save_csv 05_ex3_by_residence
```

```text
Saved validation/data/stata/05_ex3_by_residence.csv (14 rows)
```

## Example 4: two dimensions at once

Survey stunting by residence and wealth quintile together: urban and rural children in the poorest and richest quintiles.

```stata
unicefdata, indicator(NT_ANT_HAZ_NE2) countries(IND NGA ETH) year(`years') residence(U R) wealth(Q1 Q5) clear
```

```text
Auto-detected dataflow 'NUTRITION'
Fetching page 1...
Note: NT_ANT_HAZ_NE2 - defaults applied; other values are available:
  sex: _T (default); also F M
  age: _T (default); also M0T11 M0T23 M0T5 M12T17 M12T23 M18T23 M24T29 M24T35 M24T59 M30T35 M36T41 M36T47 M42T47 M48T53
> M48T59 M54T59 M6T11
  Select them with the option, e.g. sex(F), or ALL for every value.

----------------------------------------------------------------------
 Indicator: NT_ANT_HAZ_NE2  |  Dataflow: NUTRITION
----------------------------------------------------------------------
 Name:         Height-for-age <-2 SD (stunting)
 Description:  Percentage of under-fives falling below minus 2 standard deviations
 Observations: 28
----------------------------------------------------------------------

Tip: Use unicefdata, info(NT_ANT_HAZ_NE2) for full metadata, API query, and disaggregation codes
----------------------------------------------------------------------

  RDM Reference Metadata: NT_ANT_HAZ_NE2
    Percentage of under-fives falling below minus 2 standard deviations (moderate and severe) from the median
      height-for-age of the reference population
    Sector:    Nutrition > Anthropometry > Child Anthropometry
    SDG:       yes  (target 2.2.1)
    Why it matters
      Child stunting refers to a child who is too short for his or her age and is the result of chronic or recurrent
      malnutrition. Stunting is a contributing risk factor to child mortality and is also a marker of inequalities in
      human development. Stunted children fail to reach their physical and cognitive potential. Child stunting is also
      one of the World Health Assembly 2025 global nutrition target indicators.
    Concepts
      NA.
    Computation method
      Survey estimates are based on standardized methodology using the WHO Child Growth Standards as described
      elsewhere (1). Global and regional estimates are based on methodology outlined in UNICEF-WHO-The World Bank:
      Joint child malnutrition estimates – Levels and trends (2,3)
    Limitations
      Survey estimates come with levels of uncertainty due to both sampling error and non-sampling error (e.g.
      measurement technical error, recording error etc.,). None of the two sources of errors have been fully taken
      into account for deriving estimates neither at country nor at regional and global levels.
    Tip: unicefdata describe, indicator(NT_ANT_HAZ_NE2) for the full RDM record
    RDM record: https://rdmapi.unicef.org/api/indicators/NT_ANT_HAZ_NE2
```

```stata
display _N " rows"
```

```text
28 rows
```

```stata
tabulate residence wealth_quintile
```

```text
 Residence | Wealth quintile code
      type |        Q1         Q5 |     Total
-----------+----------------------+----------
         R |         7          7 |        14
         U |         7          7 |        14
-----------+----------------------+----------
     Total |        14         14 |        28
```

```stata
list iso3 period residence wealth_quintile value if _n <= 5, clean noobs
```

```text
    iso3   period   reside~e   wealth~e     value
     ETH     2016          U         Q1   63.5863
     ETH     2016          R         Q1   44.0111
     ETH     2016          U         Q5   21.6909
     ETH     2016          R         Q5   33.6197
     ETH     2019          U         Q5     22.12
```

```stata
save_csv 05_ex4_residence_wealth
```

```text
Saved validation/data/stata/05_ex4_residence_wealth.csv (28 rows)
```

## Example 5: every value with ALL

`ALL` keeps every value of a dimension: under-five mortality in Brazil for both sexes and the total.

```stata
unicefdata, indicator(CME_MRY0T4) countries(BRA) year(`years') sex(ALL) clear
```

```text
Auto-detected dataflow 'CME'
Fetching page 1...
Note: CME_MRY0T4 - defaults applied; other values are available:
  wealth: _T (default); also Q1 Q2 Q3 Q4 Q5
  Select them with the option, e.g. wealth(Q1), or ALL for every value.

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
display _N " rows"
```

```text
30 rows
```

```stata
tabulate sex
```

```text
   Sex code |      Freq.     Percent        Cum.
------------+-----------------------------------
          F |         10       33.33       33.33
          M |         10       33.33       66.67
         _T |         10       33.33      100.00
------------+-----------------------------------
      Total |         30      100.00
```

```stata
save_csv 05_ex5_all_sex
```

```text
Saved validation/data/stata/05_ex5_all_sex.csv (30 rows)
```

## Example 6: what the defaults leave out

School attendance by functional difficulty (FD_ANAR) in Bangladesh, Cuba and Argentina, with no selection. This indicator has no total for education level or disability, so the defaults keep every education level and take persons without disabilities (PD); the note names the values left out.

```stata
unicefdata, indicator(FD_ANAR) countries(BGD CUB ARG) year(`years') clear
```

```text
Auto-detected dataflow 'FUNCTIONAL_DIFF'
Fetching page 1...
Note: FD_ANAR - defaults applied; other values are available:
  disability: PD (default); also PWD
  Select them with the option, e.g. disability(PWD), or ALL for every value.

----------------------------------------------------------------------
 Indicator: FD_ANAR  |  Dataflow: FUNCTIONAL_DIFF
----------------------------------------------------------------------
 Name:         Adjusted net attendance rate (Functional difficulties)
 Observations: 9
----------------------------------------------------------------------

Tip: Use unicefdata, info(FD_ANAR) for full metadata, API query, and disaggregation codes
----------------------------------------------------------------------
```

```stata
display _N " rows"
```

```text
9 rows
```

```stata
tabulate education_level disability_status
```

```text
           | DISABILITY
EDUCATION_ |  _STATUS
     LEVEL |        PD |     Total
-----------+-----------+----------
 ISCED11_1 |         3 |         3
 ISCED11_2 |         3 |         3
 ISCED11_3 |         3 |         3
-----------+-----------+----------
     Total |         9 |         9
```

```stata
save_csv 05_ex6_defaults
```

```text
Saved validation/data/stata/05_ex6_defaults.csv (9 rows)
```

## Example 7: education level and disability

Attendance at primary level (ISCED11_1) for children without (PD) and with (PWD) functional difficulties.

```stata
unicefdata, indicator(FD_ANAR) countries(BGD CUB ARG) year(`years') education_level(ISCED11_1) disability(PD PWD) clear
```

```text
Auto-detected dataflow 'FUNCTIONAL_DIFF'
Fetching page 1...

----------------------------------------------------------------------
 Indicator: FD_ANAR  |  Dataflow: FUNCTIONAL_DIFF
----------------------------------------------------------------------
 Name:         Adjusted net attendance rate (Functional difficulties)
 Observations: 6
----------------------------------------------------------------------

Tip: Use unicefdata, info(FD_ANAR) for full metadata, API query, and disaggregation codes
----------------------------------------------------------------------
```

```stata
display _N " rows"
```

```text
6 rows
```

```stata
list iso3 period education_level disability_status value, clean noobs
```

```text
    iso3   period   educati~l   disabi~s   value
     ARG     2020   ISCED11_1         PD    98.4
     ARG     2020   ISCED11_1        PWD    98.2
     BGD     2019   ISCED11_1         PD      78
     BGD     2019   ISCED11_1        PWD    86.9
     CUB     2019   ISCED11_1         PD    98.1
     CUB     2019   ISCED11_1        PWD    99.1
```

```stata
save_csv 05_ex7_disability
```

```text
Saved validation/data/stata/05_ex7_disability.csv (6 rows)
```

---

[← 04 Metadata options](04_metadata_options.md) · [All examples](../README.md) · [06 Dataflow fallback →](06_fallback.md)
