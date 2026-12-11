# 01 Indicator discovery

Find dataflows and indicators, filter them by SDG target, sector, custodian or tag, and look up what an indicator measures.

Rendered with unicefData 3.0.0, Python 3.11.9

[All examples](../README.md) · [unicefData README](../../../README.md) · This page in [R](../../../r/examples/output/01_indicator_discovery.md) · **Python** · [Stata](../../../stata/examples/output/01_indicator_discovery.md)

```python
import pandas as pd

import _helpers  # noqa: F401  (this repository's package; no CSVs in this example)
from unicefdata import (
    describe_indicator,
    get_indicator_info,
    list_dataflows,
    list_indicators,
    search_indicators,
)

pd.set_option("display.width", 120)
pd.set_option("display.max_columns", 10)
pd.set_option("display.max_colwidth", 60)
```

## Example 1: the dataflows

Every dataflow the warehouse serves.

```python
flows = list_dataflows()
print(f"{len(flows)} dataflows")
print(flows.to_string(index=False))
```

```text
46 dataflows
                           id agency version                                             name
               CAUSE_OF_DEATH UNICEF     1.0                                   Cause of death
                         CCRI UNICEF     1.0    Children’s Climate and Environment Risk Index
            CHILD_RELATED_SDG UNICEF     1.0                          Child-related SDGs 2020
                    CHLD_PVTY UNICEF     1.0                                    Child Poverty
                          CME UNICEF     1.0                                  Child Mortality
           CME_CAUSE_OF_DEATH UNICEF     1.0                               CME Cause of death
    CME_COUNTRY_PROFILES_DATA UNICEF     1.0                        CME Country profiles data
               CME_DF_2021_WQ UNICEF     1.0                IGME Child Mortality Estimates wq
             CME_RISK_FACTORS UNICEF     1.0                                 CME Risk factors
              CME_SUBNATIONAL UNICEF     1.0                             CME Subnational Data
                           DM UNICEF     1.0                                       Demography
               DM_PROJECTIONS UNICEF     1.0                            Projection Demography
                          ECD UNICEF     1.0                      Early Childhood Development
                     ECONOMIC UNICEF     1.0                                         Economic
                    EDUCATION UNICEF     1.0     EDU - Access and Completion (HH Survey Data)
                EDUCATION_FLS UNICEF     1.0                        EDU - Learning and Skills
       EDUCATION_FLS_NUMERACY UNICEF     1.0 Foundational learning skills: unpacking numeracy
    EDUCATION_FLS_SUBNATIONAL UNICEF     1.0        Foundational learning skills: subnational
                 EDUCATION_LG UNICEF     1.0         Education - Learning Gradient (MICS FLS)
            EDUCATION_UIS_SDG UNICEF     1.0              EDU - SDG Indicators (UIS Database)
              FUNCTIONAL_DIFF UNICEF     1.0                          Functional difficulties
                       GENDER UNICEF     1.0                                           Gender
              GLOBAL_DATAFLOW UNICEF     1.0                          Cross-sector indicators
              HAZARD_EXPOSURE UNICEF     1.0                          [DRAFT] Hazard exposure
             HAZARD_INTENSITY UNICEF     1.0                         [DRAFT] Hazard Intensity
            HAZARD_POPULATION UNICEF     1.0                        [DRAFT] Hazard Population
                     HIV_AIDS UNICEF     1.0                                         HIV AIDS
                 IMMUNISATION UNICEF     1.0                                     Immunisation
                           MG UNICEF     1.0                                        Migration
                      MG_FLOW UNICEF     1.0                                   Migration Flow
                         MNCH UNICEF     1.0               Maternal, child and newborn health
                    NUTRITION UNICEF     1.0                                        Nutrition
                           PT UNICEF     1.0                                 Child Protection
                        PT_CM UNICEF     1.0                                   Child Marriage
            PT_CM_SUBNATIONAL UNICEF     1.0                     Child Marriage - Subnational
                  PT_CONFLICT UNICEF     1.0                     Children Exposed to Conflict
                       PT_FGM UNICEF     1.0                             Child Protection FGM
          SDG_PROG_ASSESSMENT UNICEF     1.1                          SDG Progress assessment
               SOC_PROTECTION UNICEF     1.0                                Social protection
UNICEF_REGIONS_CLASSIFICATION UNICEF     1.0                    UNICEF Regions classification
     WASH_HEALTHCARE_FACILITY UNICEF     1.0                         WASH Healthcare Facility
              WASH_HOUSEHOLDS UNICEF     1.0                                  WASH Households
            WASH_HOUSEHOLD_MH UNICEF     1.0                  WASH Household Menstrual Health
        WASH_HOUSEHOLD_SUBNAT UNICEF     1.0                       WASH Household subnational
                 WASH_SCHOOLS UNICEF     1.0                                     WASH Schools
                           WT UNICEF     1.0                               Transition to Work
```

## Example 2: search by keyword

The first five indicators that mention "mortality".

```python
search_indicators("mortality", limit=5)
```

```text

====================================================================================================
  UNICEF Indicators matching 'mortality'
====================================================================================================

  Found 51 indicator(s) (showing first 5)
----------------------------------------------------------------------------------------------------
  CODE                  CATEGORY           NAME                                 MATCH             
----------------------------------------------------------------------------------------------------
  TRGT_2030_CME_MRM0    CHILD_RELATED_SDG  National target (Year 2030) for N..  name: ...rget (Y..
  TRGT_2030_CME_MRY0T4  CHILD_RELATED_SDG  National target (Year 2030) for U..  name: ...et (Yea..
  TRGT_CME              CHILD_RELATED_SDG  Child mortality National Targets     name: Child mort..
  TRGT_MNCH_MMR         CHILD_RELATED_SDG  National target (Year 2030) for M..  name: ...rget (Y..
  CME                   CME                Child mortality                      name: Child mort..
----------------------------------------------------------------------------------------------------

  Showing 5 of 51 results. Use limit=0 to see all.

  Usage tips:
  - unicefData(indicator='CODE') to fetch data for an indicator
  - info('CODE') to print the full indicator card
  - list_categories() to see all available categories
```

## Example 3: search within a dataflow

Indicators in the NUTRITION dataflow that mention "stunting"; the first five.

```python
search_indicators("stunting", dataflow="NUTRITION", limit=5)
```

```text

====================================================================================================
  UNICEF Indicators matching 'stunting'
  Filters: dataflow=NUTRITION
====================================================================================================

  Found 4 indicator(s)
----------------------------------------------------------------------------------------------------
  CODE                          CATEGORY           NAME                                 MATCH     
----------------------------------------------------------------------------------------------------
  TRGT_2030_NT_ANT_HAZ_NE2_MOD  CHILD_RELATED_SDG  National target (Year 2030) for S..  name: ....
  NT_ANT_HAZ_NE2                NUTRITION          Height-for-age <-2 SD (stunting)     name: He..
  NT_ANT_HAZ_NE2_MOD            NUTRITION          Height-for-age <-2 SD (stunting),..  name: He..
  NT_ANT_HAZ_NE2_MOD_NUMTH      NUTRITION          Height-for-age <-2 SD (Stunting) ..  name: He..
----------------------------------------------------------------------------------------------------

  Usage tips:
  - unicefData(indicator='CODE') to fetch data for an indicator
  - info('CODE') to print the full indicator card
  - list_categories() to see all available categories
```

## Example 4: the indicators of a dataflow

Every indicator in the CME (child mortality estimates) dataflow.

```python
cme = list_indicators(dataflow="CME")
print(f"{len(cme)} indicators")
for code, meta in cme.items():
    print(f"{code:16} {meta.get('name', '')}")
```

```text
34 indicators
CME_ARR_10T19    Annual Rate of Reduction in Mortality Rate Age 10-19
CME_ARR_SBR      Annual rate of reduction in stillbirth rate
CME_ARR_U5MR     Annual rate of reduction in under-five mortality rate
CME_MRM0         Neonatal mortality rate
CME_MRM1T11      Mortality rate age 1-11 months
CME_MRM1T59      Mortality rate 1-59 months
CME_MRY0         Infant mortality rate
CME_MRY0T4       Under-five mortality rate
CME_MRY10T14     Mortality rate age 10-14
CME_MRY10T19     Mortality rate age 10-19
CME_MRY15T19     Mortality rate age 15-19
CME_MRY15T24     Mortality rate age 15-24
CME_MRY1T4       Child mortality rate (aged 1-4 years)
CME_MRY20T24     Mortality rate age 20-24
CME_MRY5T14      Mortality rate (children aged 5 to 14 years)
CME_MRY5T24      Mortality rate age 5-24
CME_MRY5T9       Mortality rate age 5-9
CME_PND          Neonatal deaths as a percentage of under-five deaths
CME_SB           Stillbirths
CME_SBR          Stillbirth rate
CME_TMM0         Neonatal deaths
CME_TMM1T11      Deaths age 1-11 months
CME_TMM1T59      Deaths age 1-59 months
CME_TMY0         Infant deaths
CME_TMY0T4       Under-five deaths
CME_TMY10T14     Deaths aged 10 to 14
CME_TMY10T19     Deaths aged 10 to 19
CME_TMY15T19     Deaths aged 15 to 19
CME_TMY15T24     Deaths aged 15 to 24
CME_TMY1T4       Child deaths (aged 1-4 years)
CME_TMY20T24     Deaths aged 20 to 24
CME_TMY5T14      Deaths (children aged 5-14)
CME_TMY5T24      Deaths aged 5 to 24
CME_TMY5T9       Deaths aged 5 to 9
```

## Example 5: one indicator

What the package knows about CME_MRY0T4.

```python
info = get_indicator_info("CME_MRY0T4")
for key, value in info.items():
    print(f"{key}: {value}")
```

```text
code: CME_MRY0T4
name: Under-five mortality rate
description: Probability of dying between birth and exactly 5 years of age, expressed per 1,000 live births
urn: urn:sdmx:org.sdmx.infomodel.codelist.Code=UNICEF:CL_UNICEF_INDICATOR(1.0).CME_MRY0T4
parent: CME
```

## Example 6: by SDG target

Indicators for SDG target 4.1. The match is on whole levels of the target code: `"4.1"` finds 4.1.1 and its parts, and `"1"` would find Goal 1 but never 16.2.1.

```python
search_indicators(sdg="4.1")
```

```text

====================================================================================================
  UNICEF Indicators matching the card filters
  Filters: sdg=4.1*
====================================================================================================

  Found 10 indicator(s)
----------------------------------------------------------------------------------------------------
  CODE              CATEGORY           NAME                                 DESCRIPTION           
----------------------------------------------------------------------------------------------------
  ED_MAT_G23        EDUCATION_UIS_SDG  Proportion of students in Grade 2..  
  ED_MAT_L1         EDUCATION_UIS_SDG  Proportion of students at the end..  
  ED_MAT_L2         EDUCATION_UIS_SDG  Proportion of students at the end..  
  ED_READ_G23       EDUCATION_UIS_SDG  Proportion of students in Grade 2..  
  ED_READ_L1        EDUCATION_UIS_SDG  Proportion of students at the end..  
  ED_READ_L2        EDUCATION_UIS_SDG  Proportion of students at the end..  
  ED_ROFST_L02_ADM  EDUCATION_UIS_SDG  Out-of-school rate for children o..  Proportion of childr..
  ED_ROFST_L1_ADM   EDUCATION_UIS_SDG  Out-of-school rate for children o..  Proportion of childr..
  ED_ROFST_L2_ADM   EDUCATION_UIS_SDG  Out-of-school rate for adolescent..  Proportion of childr..
  ED_ROFST_L3_ADM   EDUCATION_UIS_SDG  Out-of-school rate for youth of u..  Proportion of childr..
----------------------------------------------------------------------------------------------------

  Usage tips:
  - unicefData(indicator='CODE') to fetch data for an indicator
  - info('CODE') to print the full indicator card
  - list_categories() to see all available categories
```

## Example 7: two filters at once

Filters combine: indicators in the Nutrition sector that are also under SDG target 2.2.

```python
search_indicators(sector="Nutrition", sdg="2.2")
```

```text

====================================================================================================
  UNICEF Indicators matching the card filters
  Filters: sdg=2.2*, sector=Nutrition
====================================================================================================

  Found 5 indicator(s)
----------------------------------------------------------------------------------------------------
  CODE             CATEGORY    NAME                                 DESCRIPTION                   
----------------------------------------------------------------------------------------------------
  NT_ANT_HAZ_NE2   NUTRITION   Height-for-age <-2 SD (stunting)     Percentage of under-fives fa..
  NT_ANT_WAZ_PO2   NUTRITION   Weight-for-age (>+2 SD)              Weight-for-age (>+2 SD)
  NT_ANT_WHZ_NE2   NUTRITION   Weight-for-height <-2 SD (wasting)   Percentage of children under..
  NT_ANT_WHZ_PO2   NUTRITION   Weight-for-height >+2 SD (overwei..  Percentage of children under..
  NT_CF_MDD        NUTRITION   Minimum diet diversity (children ..  Percentage of children 6-23 ..
----------------------------------------------------------------------------------------------------

  Usage tips:
  - unicefData(indicator='CODE') to fetch data for an indicator
  - info('CODE') to print the full indicator card
  - list_categories() to see all available categories
```

## Example 8: by custodian

Indicators whose record names UNAIDS as custodian or co-custodian; the first five.

```python
search_indicators(custodian="UNAIDS", limit=5)
```

```text

====================================================================================================
  UNICEF Indicators matching the card filters
  Filters: custodian=UNAIDS
====================================================================================================

  Found 27 indicator(s) (showing first 5)
----------------------------------------------------------------------------------------------------
  CODE                   CATEGORY    NAME                                 DESCRIPTION             
----------------------------------------------------------------------------------------------------
  HVA_EPI_DTH_ANN        HIV_AIDS    Estimated number of annual AIDS-r..  
  HVA_EPI_DTH_ANN_0-19   HIV_AIDS    Estimated number of annual AIDS-r..  Estimated number of an..
  HVA_EPI_DTH_ANN_15-24  HIV_AIDS    Estimated number of annual AIDS-r..  Estimated number of an..
  HVA_EPI_DTH_RT         HIV_AIDS    Estimated rate of annual AIDS-rel..  Number of AIDS-related..
  HVA_EPI_INF_ANN        HIV_AIDS    Estimated number of new HIV infec..  
----------------------------------------------------------------------------------------------------

  Showing 5 of 27 results. Use limit=0 to see all.

  Usage tips:
  - unicefData(indicator='CODE') to fetch data for an indicator
  - info('CODE') to print the full indicator card
  - list_categories() to see all available categories
```

## Example 9: by tag

Indicators tagged "handwashing".

```python
search_indicators(tag="handwashing")
```

```text

====================================================================================================
  UNICEF Indicators matching the card filters
  Filters: tag=handwashing
====================================================================================================

  Found 9 indicator(s)
----------------------------------------------------------------------------------------------------
  CODE             CATEGORY         NAME                                 DESCRIPTION              
----------------------------------------------------------------------------------------------------
  WS_HCF_H-B       WASH_HOUSEHOLDS  Proportion of health care facilit..  Percentage of health ca..
  WS_HCF_H-L       WASH_HOUSEHOLDS  Proportion of health care facilit..  Proportion of health ca..
  WS_HCF_H-N       WASH_HOUSEHOLDS  Proportion of health care facilit..  Proportion of health ca..
  WS_PPL_H-B       WASH_HOUSEHOLDS  Proportion of population with a h..  Percentage of the popul..
  WS_PPL_H-L       WASH_HOUSEHOLDS  Proportion of population with a l..  Proportion of the popul..
  WS_PPL_H-N       WASH_HOUSEHOLDS  Proportion of population with no ..  Proportion of the popul..
  WS_SCH_H-B       WASH_HOUSEHOLDS  Proportion of schools with basic ..  Percentage of schools w..
  WS_SCH_H-L       WASH_HOUSEHOLDS  Proportion of schools with limite..  Proportion of schools w..
  WS_SCH_H-N       WASH_HOUSEHOLDS  Proportion of schools with no hyg..  Proportion of schools w..
----------------------------------------------------------------------------------------------------

  Usage tips:
  - unicefData(indicator='CODE') to fetch data for an indicator
  - info('CODE') to print the full indicator card
  - list_categories() to see all available categories
```

## Example 10: the full record

Example 5 is the short description; `describe_indicator()` prints the full reference record for the indicator, offline, and returns it as a dictionary.

```python
record = describe_indicator("CME_MRY0T4")
print(f"{len(record)} fields")
```

```text

==============================================================================
  CME_MRY0T4
==============================================================================
  Name:                    Under-five mortality rate
  Dataflow:                GLOBAL_DATAFLOW
  RDM id:                  138
  RDM code:                MRY0T4
  Definition:              Probability of dying between birth and exactly 5 years of age, expressed per 1,000 live births
  Sector:                  Child mortality
  Domain:                  Child mortality
  Type:                    Impact
  SDG target:              3.2.1
  Related indicators:      SP_NUM_CEF; MNCH_ANC4; MNCH_SAB; MNCH_PNCNB; SP_HMIS_NB; SP_ELM_TET; SP_QLTY_MNHC; SP_VAC_YFM; SP_VAC_VAR; SP_POLIO_TRANS; SP_CNTR_YFM; SP_AEFI_COM; SP_EVM_SCORE; SP_NATHLT_SRAT; SP_POL_DIS; SP_MEAS_VAC; MNCH_ORSZINC; MNCH_PNEUCARE; SP_PNEU_ANTIBIO; MNCH_ITN; SP_ORS_NOSTCK; SP_PCV_NAT; SP_CMNTY_HLTH; SP_HLTHWK_SKLENH; SP_ITN_USP; CME_MRM0
  Rationale:               Mortality rates among young children are a key output indicator for child health and well-being, and, more broadly, for social and economic development. This is a closely watched public health indicator because it reflects the access of children and communities to basic health interventions such as vaccination, medical treatment of infectious diseases and adequate nutrition.
  Concepts:                The under-five mortality rate as defined here is, strictly speaking, not a rate (i.e. the number of deaths divided by the number of population at risk during a certain period of time), but a probability of death derived from a life table and expressed as a rate per 1000 live births.
  Limitations:             The UN IGME estimates are derived based on national data. Countries often use a single source as their official estimates or apply methods different from the UN IGME methods to derive estimates. The differences between the UN IGME estimates and national official estimates are usually not large if empirical data has good quality.

Many countries lack a single source of high-quality data covering the last several decades. Data from different sources require different calculation methods and may suffer from different errors, for example random errors in sample surveys or systematic errors due to misreporting. As a result, different surveys often yield widely different estimates of under-five mortality for a given time period and available data collected by countries are often inconsistent across sources. It is important to analyse, reconcile and evaluate all data sources simultaneously for each country. Each new survey or data point must be examined in the context of all other sources, including previous data. Data suffer from sampling or non-sampling errors (such as misreporting of age and survivor selection bias; underreporting of child deaths is also common). UN IGME assesses the quality of underlying data sources and adjusts data when necessary. Furthermore, the latest data produced by countries often are not current estimates but refer to an earlier reference period. Thus, the UN IGME also projects estimates to a common reference year. In order to reconcile these differences and take better account of the systematic biases associated with the various types of data inputs, the UN IGME has developed an estimation method to fit a smoothed trend curve to a set of observations and to extrapolate that trend to a defined time point. The UN IGME aims to minimize the errors for each estimate, harmonize trends over time and produce up-to-date and properly assessed estimates of child mortality. In the absence of error-free data, there will always be uncertainty around data and estimates. To allow for added comparability, the UN IGME generates such estimates with uncertainty bounds. Applying a consistent methodology also allows for comparisons between countries, despite the varied number and types of data sources. UN IGME applies a common methodology across countries and uses original empirical data from each country but does not report figures produced by individual countries using other methods, which would not be comparable to other country estimates.
  Computation method:      The UN Inter-agency Group for Child Mortality Estimation (UN IGME) estimates are derived from national data from censuses, surveys or vital registration systems. The UN IGME does not use any covariates to derive its estimates. It only applies a curve fitting method to good-quality empirical data to derive trend estimates after data quality assessment. In most cases, the UN IGME estimates are close to the underlying data. The UN IGME aims to minimize the errors for each estimate, harmonize trends over time and produce up-to-date and properly assessed estimates. The UN IGME applies the Bayesian B-splines bias-reduction model to empirical data to derive trend estimates of under-five mortality for all countries. See references for details.

For the underlying data mentioned above, the most frequently used methods are as follows:

Civil registration: The under-five mortality rate can be derived from a standard period abridged life table using the age-specific deaths and mid-year population counts from civil registration data to calculate death rates, which are then converted into age-specific probabilities of dying.

Census and surveys: An indirect method is used based on a summary birth history, a series of questions asked of each woman of reproductive age as to how many children she has ever given birth to and how many are still alive. The Brass method and model life tables are then used to obtain an estimate of under-five and infant mortality rates. Censuses often include questions on household deaths in the last 12 months, which can be used to calculate mortality estimates.

Surveys: A direct method is used based on a full birth history, a series of detailed questions on each child a woman has given birth to during her lifetime. Neonatal, post-neonatal, infant, child and under-five mortality estimates can be derived from the full birth history module.
  SDG progress methodology: The data presented in the country profiles for indicators 3.2.1 and 3.2.2 refer to estimates, not the latest year of available data.

Under-five and neonatal mortality rate estimates produced by the United Nations Inter-agency Group for Child Mortality Estimation (UN IGME) were used to assess progress. Projections were based on the current mortality level in 2021 and the annual rate of reduction (ARR) in the mortality rate from 2010 to 2021. Crisis-free estimates were used for the projections.

For countries with mortality rates above the SDG targets (25 under- five deaths and 12 neonatal deaths per 1,000 live births) in 2021, the ARR was used to project the 2030 mortality rates. For countries with a neonatal mortality rate above the SDG target of 12 deaths per 1,000 live births in 2021, the neonatal mortality rate in 2030 (based on the ARR) was calculated and constrained to not exceed the projected under-five mortality rate in 2030.
  Classifications:         is_sdg
==============================================================================

27 fields
```

---

[← 00 Quick start](00_quick_start.md) · [All examples](../README.md) · [02 SDG indicators →](02_sdg_indicators.md)
