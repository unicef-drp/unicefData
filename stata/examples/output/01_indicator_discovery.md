# 01 Indicator discovery

Find dataflows and indicators, filter them by SDG target, sector, custodian or tag, and look up what an indicator measures.

Rendered with unicefData 3.0.0, Stata 17 (MP)

[All examples](../README.md) · [unicefData README](../../../README.md) · This page in [R](../../../r/examples/output/01_indicator_discovery.md) · [Python](../../../python/examples/output/01_indicator_discovery.md) · **Stata**

## Example 1: the dataflows

Every dataflow the warehouse serves.

```stata
unicefdata, flows detail
```

```text
------------------------------------------------------------------------------------------------------------------------
UNICEF Dataflows with Indicator Counts (first dataflow only)
------------------------------------------------------------------------------------------------------------------------

Tier filter: tier_1_only

 Dataflow                  Count     Pct

 CAUSE_OF_DEATH               83      17.3%
 NUTRITION                    37       7.7%
 MNCH                         36       7.5%
 CME                          34       7.1%
 WASH_HOUSEHOLDS              28       5.8%
 HIV_AIDS                     26       5.4%
 DM                           23       4.8%
 PT_CM                        20       4.2%
 EDUCATION_UIS_SDG            17       3.5%
 IMMUNISATION                 17       3.5%
 CHLD_PVTY                    16       3.3%
 PT                           15       3.1%
 WASH_HEALTHCARE_FACILITY     15       3.1%
 EDUCATION                    14       2.9%
 ECONOMIC                     12       2.5%
 FUNCTIONAL_DIFF              12       2.5%
 GENDER                       12       2.5%
 WASH_SCHOOLS                 12       2.5%
 SOC_PROTECTION                9       1.9%
 MG                            8       1.7%
 ECD                           6       1.2%
 PT_FGM                        6       1.2%
 WT                            6       1.2%
 EDUCATION_FLS_SUBNATIONAL     6       1.2%
 EDUCATION_FLS                 5       1.0%
 EDUCATION_FLS_NUMERACY        5       1.0%
 WASH_HOUSEHOLD_MH             1       0.2%

------------------------------------------------------------------------------------------------------------------------
Total: 481 indicators with dataflows, 27 unique dataflows
Note: Each indicator counted in FIRST dataflow only (use dups option to count in all)
------------------------------------------------------------------------------------------------------------------------
```

## Example 2: search by keyword

The first five indicators that mention "mortality".

```stata
unicefdata, search(mortality) limit(5)
```

```text
----------------------------------------------------------------------
Search Results for: mortality in dataflows
------------------------------------------------------------------------------------------------------------------------

 Indicator                 Dataflow            Name (click for metadata)

 CME_ARR_10T19             CME                 Annual Rate of Reduction in Mortality Rate Age 10-19
 CME_ARR_U5MR              CME                 Annual rate of reduction in under-five mortality rate
 CME_MRM0                  CME +2              Neonatal mortality rate
 CME_MRM1T11               CME +1              Mortality rate age 1-11 months
 CME_MRM1T59               CME +1              Mortality rate 1-59 months

  (Showing first 5 matches. Use limit() option for more.)

------------------------------------------------------------------------------------------------------------------------
Found: 18 indicator(s)
------------------------------------------------------------------------------------------------------------------------
Note: Search matches keyword in code, name, or dataflow.
  5 more match but are hidden by the tier filter: [show all tiers]
  Definitions and long-form text are NOT searched here: [search definitions too]
```

## Example 3: search within a dataflow

Indicators in the NUTRITION dataflow that mention "stunting"; the first five.

```stata
unicefdata, search(stunting) dataflow(NUTRITION) limit(5)
```

```text
----------------------------------------------------------------------
Search Results for: stunting in dataflow NUTRITION
------------------------------------------------------------------------------------------------------------------------

 Indicator                 Dataflow            Name (click for metadata)

 NT_ANT_HAZ_NE2            NUTRITION +1        Height-for-age <-2 SD (stunting)
 NT_ANT_HAZ_NE2_MOD        NUTRITION +1        Height-for-age <-2 SD (stunting), Modeled Estimates
 NT_ANT_HAZ_NE2_MOD_NUMTH  NUTRITION +1        Height-for-age <-2 SD (Stunting) Modeled Estimates, Numbers Affected
 TRGT_2030_NT_ANT_HAZ_NE2_MODNUTRITION +1      National target (Year 2030) for Stunting

------------------------------------------------------------------------------------------------------------------------
Found: 4 indicator(s)
------------------------------------------------------------------------------------------------------------------------
Note: Search matches keyword in code or name, filtered by dataflow.
  6 more match but are hidden by the tier filter: [show all tiers]
  Definitions and long-form text are NOT searched here: [search definitions too]
```

## Example 4: the indicators of a dataflow

Every indicator in the CME (child mortality estimates) dataflow.

```stata
unicefdata, indicators(CME)
```

```text
------------------------------------------------------------------------------------------------------------------------
Indicators in Dataflow: CME
------------------------------------------------------------------------------------------------------------------------

 Indicator                Name

 CME_ARR_10T19            Annual Rate of Reduction in Mortality Rate Age 10-19
 CME_ARR_SBR              Annual rate of reduction in stillbirth rate
 CME_ARR_U5MR             Annual rate of reduction in under-five mortality rate
 CME_MRM0                 Neonatal mortality rate
 CME_MRM1T11              Mortality rate age 1-11 months
 CME_MRM1T59              Mortality rate 1-59 months
 CME_MRY0                 Infant mortality rate
 CME_MRY0T4               Under-five mortality rate
 CME_MRY10T14             Mortality rate age 10-14
 CME_MRY10T19             Mortality rate age 10-19
 CME_MRY15T19             Mortality rate age 15-19
 CME_MRY15T24             Mortality rate age 15-24
 CME_MRY1T4               Child mortality rate (aged 1-4 years)
 CME_MRY20T24             Mortality rate age 20-24
 CME_MRY5T14              Mortality rate (children aged 5 to 14 years)
 CME_MRY5T24              Mortality rate age 5-24
 CME_MRY5T9               Mortality rate age 5-9
 CME_PND                  Neonatal deaths as a percentage of under-five deaths
 CME_SB                   Stillbirths
 CME_SBR                  Stillbirth rate
 CME_TMM0                 Neonatal deaths
 CME_TMM1T11              Deaths age 1-11 months
 CME_TMM1T59              Deaths age 1-59 months
 CME_TMY0                 Infant deaths
 CME_TMY0T4               Under-five deaths
 CME_TMY10T14             Deaths aged 10 to 14
 CME_TMY10T19             Deaths aged 10 to 19
 CME_TMY15T19             Deaths aged 15 to 19
 CME_TMY15T24             Deaths aged 15 to 24
 CME_TMY1T4               Child deaths (aged 1-4 years)
 CME_TMY20T24             Deaths aged 20 to 24
 CME_TMY5T14              Deaths (children aged 5-14)
 CME_TMY5T24              Deaths aged 5 to 24
 CME_TMY5T9               Deaths aged 5 to 9

------------------------------------------------------------------------------------------------------------------------
Total: 34 indicator(s) in CME
```

## Example 5: one indicator

The description of under-five mortality (CME_MRY0T4).

```stata
unicefdata, info(CME_MRY0T4)
```

```text
------------------------------------------------------------------------------------------------------------------------
 CME_MRY0T4 — Under-five mortality rate                                                                        SDG 3.2.1
------------------------------------------------------------------------------------------------------------------------
 Definition   Probability of dying between birth and exactly 5 years of age, expressed per 1,000 live births
 Sector       Child mortality · Type: Impact
 Flags        SDG x · SOWC - · COVID - · Emergency -
 Dataflow     CME, CME_RISK_FACTORS, GLOBAL_DATAFLOW
 Disaggreg.   SEX (F M _T) · WEALTH_QUINTILE (Q1 Q2 Q3 Q4 Q5 _T)
 Related (26) SP_NUM_CEF · MNCH_ANC4 · MNCH_SAB · MNCH_PNCNB · +22 more
 Links        methodology & limitations · RDM record · API query
------------------------------------------------------------------------------------------------------------------------
 Indicator details                                                                               full text: fullmetadata
------------------------------------------------------------------------------------------------------------------------
 Why it matters
              Mortality rates among young children are a key output indicator for child health and well-being, and,
              more broadly, for social and economic development. This is a closely watched public health indicator
              because it reflects the access of children and communities to basic health interventions such as
              vaccination, medical treatment of infectious diseases and adequate nutrition.
 Concepts
              The under-five mortality rate as defined here is, strictly speaking, not a rate (i.e. the number of
              deaths divided by the number of population at risk during a certain period of time), but a probability
              of death derived from a life table and expressed as a rate per 1000 live births.
 Computation method            (paragraph 1 of 5)
              The UN Inter-agency Group for Child Mortality Estimation (UN IGME) estimates are derived from national
              data from censuses, surveys or vital registration systems. The UN IGME does not use any covariates to
              derive its estimates. It only applies a curve fitting method to good-quality empirical data to derive
              trend estimates after data quality assessment. In most cases, the UN IGME estimates are close to the
              underlying data. The UN IGME aims to minimize the errors for each estimate, harmonize trends over time
              and produce up-to-date and properly assessed estimates. The UN IGME applies the Bayesian B-splines
              bias-reduction model to empirical data to derive trend estimates of under-five mortality for all
              countries. See references for details.
 Limitations                   (paragraph 1 of 2)
              The UN IGME estimates are derived based on national data. Countries often use a single source as their
              official estimates or apply methods different from the UN IGME methods to derive estimates. The
              differences between the UN IGME estimates and national official estimates are usually not large if
              empirical data has good quality.
------------------------------------------------------------------------------------------------------------------------
 Fetch: unicefdata, indicator(CME_MRY0T4) clear
------------------------------------------------------------------------------------------------------------------------
```

## Example 6: by SDG target

Indicators for SDG target 4.1. The match is on whole levels of the target code: `4.1` finds 4.1.1 and its parts, and `1` would find Goal 1 but never 16.2.1.

```stata
unicefdata search, sdg(4.1)
```

```text
------------------------------------------------------------------------------------------------------------------------
 Indicator search
 Filters: sdg(4.1)*   [remove last filter]
------------------------------------------------------------------------------------------------------------------------

  Indicator             Name                                                                    Sector
  ED_MAT_G23            Proportion of students in Grade 2 or 3 achieving at least a minimum...  Education
  ED_MAT_L1             Proportion of students at the end of primary achieving at least a m...  Education
  ED_MAT_L2             Proportion of students at the end of lower secondary achieving at l...  Education
  ED_READ_G23           Proportion of students in Grade 2 or 3 achieving at least a minimum...  Education
  ED_READ_L1            Proportion of students at the end of primary achieving at least a m...  Education
  ED_READ_L2            Proportion of students at the end of lower secondary achieving at l...  Education
  ED_ROFST_L02_ADM      Out-of-school rate for children one year younger than official entr...  Education
  ED_ROFST_L1_ADM       Out-of-school rate for children of primary school age (administrati...  Education
  ED_ROFST_L2_ADM       Out-of-school rate for adolescents of lower secondary school age (a...  Education
  ED_ROFST_L3_ADM       Out-of-school rate for youth of upper secondary school age (adminis...  Education
------------------------------------------------------------------------------------------------------------------------
 Found: 10 indicator(s)   shown: 10
 Filters: sdg(4.1)*   [remove last filter]
------------------------------------------------------------------------------------------------------------------------
```

## Example 7: two filters at once

Filters combine: indicators in the Nutrition sector that are also under SDG target 2.2.

```stata
unicefdata search, sector(Nutrition) sdg(2.2)
```

```text
------------------------------------------------------------------------------------------------------------------------
 Indicator search
 Filters: sdg(2.2)* sector   [remove last filter]  [clear all]
------------------------------------------------------------------------------------------------------------------------

  Indicator             Name                                                                    Sector
  NT_ANT_HAZ_NE2        Height-for-age <-2 SD (stunting)                                        Nutrition
  NT_ANT_WAZ_PO2        Weight-for-age (>+2 SD)                                                 Nutrition
  NT_ANT_WHZ_NE2        Weight-for-height <-2 SD (wasting)                                      Nutrition
  NT_ANT_WHZ_PO2        Weight-for-height >+2 SD (overweight)                                   Nutrition
  NT_CF_MDD             Minimum diet diversity (children aged 6 to 23 months)                   Nutrition
------------------------------------------------------------------------------------------------------------------------
 Found: 5 indicator(s)   shown: 5
 Filters: sdg(2.2)* sector   [remove last filter]  [clear all]
------------------------------------------------------------------------------------------------------------------------
```

## Example 8: by custodian

Indicators whose record names UNAIDS as custodian or co-custodian; the first five.

```stata
unicefdata search, custodian(UNAIDS) limit(5)
```

```text
------------------------------------------------------------------------------------------------------------------------
 Indicator search
 Filters: custodian   [remove last filter]
------------------------------------------------------------------------------------------------------------------------

  Indicator             Name                                                                    Sector
  HVA_EPI_DTH_ANN_0-19  Estimated number of annual AIDS-related deaths (children aged 0-19 ...  HIV-AIDS
  HVA_EPI_DTH_ANN_15-24 Estimated number of annual AIDS-related deaths (adolescents and you...  HIV-AIDS
  HVA_EPI_DTH_RT        Estimated rate of annual AIDS-related deaths (per 100,000 population)   HIV-AIDS
  HVA_EPI_INF_ANN_0-19  Estimated number of new HIV infections (children aged 0-19 years)       HIV-AIDS
  HVA_EPI_INF_ANN_15-24 Estimated number of new HIV infections (adolescents and young peopl...  HIV-AIDS

  (showing the first 5 of 27 matches)
------------------------------------------------------------------------------------------------------------------------
 Found: 27 indicator(s)   shown: 5
 Filters: custodian   [remove last filter]  [show all 27]
------------------------------------------------------------------------------------------------------------------------
```

## Example 9: by tag

Indicators tagged "handwashing".

```stata
unicefdata search, tag(handwashing)
```

```text
------------------------------------------------------------------------------------------------------------------------
 Indicator search
 Filters: tag   [remove last filter]
------------------------------------------------------------------------------------------------------------------------

  Indicator             Name                                                                    Sector
  WS_HCF_H-B            Proportion of health care facilities with basic hygiene services        WASH
  WS_HCF_H-L            Proportion of health care facilities with limited hygiene services      WASH
  WS_HCF_H-N            Proportion of health care facilities with no hygiene service            WASH
  WS_PPL_H-B            Proportion of population with a handwashing facility with soap and ...  WASH
  WS_PPL_H-L            Proportion of population with a limited handwashing facility            WASH
  WS_PPL_H-N            Proportion of population with no handwashing facility at home           WASH
  WS_SCH_H-B            Proportion of schools with basic hygiene services                       WASH
  WS_SCH_H-L            Proportion of schools with limited hygiene services                     WASH
  WS_SCH_H-N            Proportion of schools with no hygiene service                           WASH
------------------------------------------------------------------------------------------------------------------------
 Found: 9 indicator(s)   shown: 9
 Filters: tag   [remove last filter]
------------------------------------------------------------------------------------------------------------------------
```

## Example 10: the full record

Example 5 is the short description; `unicefdata describe` prints the full reference record for the indicator, offline, and leaves its fields in `r()`.

```stata
unicefdata describe, indicator(CME_MRY0T4)
```

```text
------------------------------------------------------------------------------------------------------------------------
RDM Indicator Metadata: CME_MRY0T4
------------------------------------------------------------------------------------------------------------------------

 Code         CME_MRY0T4
 Name         Under-five mortality rate
 Dataflow     CME, CME_RISK_FACTORS, GLOBAL_DATAFLOW
 Sector       Child mortality
 Type         Impact
 Classifications
              SDG: yes  SOWC: no  COVID: no  EMERGENCY: no  COUNTDOWN2030: no  UNICEF_CUSTODIAN: no
 SDG target   3.2.1

 Definition
              Probability of dying between birth and exactly 5 years of age, expressed per 1,000 live births

 Rationale
              Mortality rates among young children are a key output indicator for child health and well-being, and,
              more broadly, for social and economic development. This is a closely watched public health indicator
              because it reflects the access of children and communities to basic health interventions such as
              vaccination, medical treatment of infectious diseases and adequate nutrition.

 Concepts
              The under-five mortality rate as defined here is, strictly speaking, not a rate (i.e. the number of
              deaths divided by the number of population at risk during a certain period of time), but a probability
              of death derived from a life table and expressed as a rate per 1000 live births.

 Limitations
              The UN IGME estimates are derived based on national data. Countries often use a single source as their
              official estimates or apply methods different from the UN IGME methods to derive estimates. The
              differences between the UN IGME estimates and national official estimates are usually not large if
              empirical data has good quality.

              Many countries lack a single source of high-quality data covering the last several decades. Data from
              different sources require different calculation methods and may suffer from different errors, for
              example random errors in sample surveys or systematic errors due to misreporting. As a result, different
              surveys often yield widely different estimates of under-five mortality for a given time period and
              available data collected by countries are often inconsistent across sources. It is important to analyse,
              reconcile and evaluate all data sources simultaneously for each country. Each new survey or data point
              must be examined in the context of all other sources, including previous data. Data suffer from sampling
              or non-sampling errors (such as misreporting of age and survivor selection bias; underreporting of child
              deaths is also common). UN IGME assesses the quality of underlying data sources and adjusts data when
              necessary. Furthermore, the latest data produced by countries often are not current estimates but refer
              to an earlier reference period. Thus, the UN IGME also projects estimates to a common reference year. In
              order to reconcile these differences and take better account of the systematic biases associated with
              the various types of data inputs, the UN IGME has developed an estimation method to fit a smoothed trend
              curve to a set of observations and to extrapolate that trend to a defined time point. The UN IGME aims
              to minimize the errors for each estimate, harmonize trends over time and produce up-to-date and properly
              assessed estimates of child mortality. In the absence of error-free data, there will always be
              uncertainty around data and estimates. To allow for added comparability, the UN IGME generates such
              estimates with uncertainty bounds. Applying a consistent methodology also allows for comparisons between
              countries, despite the varied number and types of data sources. UN IGME applies a common methodology
              across countries and uses original empirical data from each country but does not report figures produced
              by individual countries using other methods, which would not be comparable to other country estimates.

 Computation method
              The UN Inter-agency Group for Child Mortality Estimation (UN IGME) estimates are derived from national
              data from censuses, surveys or vital registration systems. The UN IGME does not use any covariates to
              derive its estimates. It only applies a curve fitting method to good-quality empirical data to derive
              trend estimates after data quality assessment. In most cases, the UN IGME estimates are close to the
              underlying data. The UN IGME aims to minimize the errors for each estimate, harmonize trends over time
              and produce up-to-date and properly assessed estimates. The UN IGME applies the Bayesian B-splines
              bias-reduction model to empirical data to derive trend estimates of under-five mortality for all
              countries. See references for details.

              For the underlying data mentioned above, the most frequently used methods are as follows:

              Civil registration: The under-five mortality rate can be derived from a standard period abridged life
              table using the age-specific deaths and mid-year population counts from civil registration data to
              calculate death rates, which are then converted into age-specific probabilities of dying.

              Census and surveys: An indirect method is used based on a summary birth history, a series of questions
              asked of each woman of reproductive age as to how many children she has ever given birth to and how many
              are still alive. The Brass method and model life tables are then used to obtain an estimate of
              under-five and infant mortality rates. Censuses often include questions on household deaths in the last
              12 months, which can be used to calculate mortality estimates.

              Surveys: A direct method is used based on a full birth history, a series of detailed questions on each
              child a woman has given birth to during her lifetime. Neonatal, post-neonatal, infant, child and
              under-five mortality estimates can be derived from the full birth history module.

 SDG progress methodology
              The data presented in the country profiles for indicators 3.2.1 and 3.2.2 refer to estimates, not the
              latest year of available data.

              Under-five and neonatal mortality rate estimates produced by the United Nations Inter-agency Group for
              Child Mortality Estimation (UN IGME) were used to assess progress. Projections were based on the current
              mortality level in 2021 and the annual rate of reduction (ARR) in the mortality rate from 2010 to 2021.
              Crisis-free estimates were used for the projections.

              For countries with mortality rates above the SDG targets (25 under- five deaths and 12 neonatal deaths
              per 1,000 live births) in 2021, the ARR was used to project the 2030 mortality rates. For countries with
              a neonatal mortality rate above the SDG target of 12 deaths per 1,000 live births in 2021, the neonatal
              mortality rate in 2030 (based on the ARR) was calculated and constrained to not exceed the projected
              under-five mortality rate in 2030.

 Disaggregations
              REF_AREA; SEX (F M _T); WEALTH_QUINTILE (Q1 Q2 Q3 Q4 Q5 _T)

 Related indicators (26)
              SP_NUM_CEF            Number of live births delivered in health facilities through UNICEF-supported
                                    programmes
              MNCH_ANC4             Antenatal care 4+ visits - percentage of women (aged 15-49 years) attended at
                                    least four times during pregnancy by any provider
              MNCH_SAB              Skilled birth attendant - percentage of deliveries attended by skilled health
                                    personnel
              MNCH_PNCNB            Postnatal care for newborns - percentage of newborns who have a postnatal contact
                                    with a health provider within 2 days of delivery
              SP_HMIS_NB            Number of countries reporting that the national Health Management Information
                                    System (HMIS) includes an indicator for newborns benefiting from Kangaroo Mother
                                    Care
              SP_ELM_TET            Number of countries that are verified/validated as having eliminated maternal and
                                    neonatal tetanus
              SP_QLTY_MNHC          Number of countries implementing plans to strengthen quality of maternal and
                                    newborn primary health care
              SP_VAC_YFM            Percentage of children vaccinated against (a) yellow fever and (b) meningitis in
                                    high burden countries
              SP_VAC_VAR            Percentage of children who are vaccinated for: (a) first dose of
                                    measles-containing vaccine, (b-i) three doses of diphtheria, tetanus and pertussis
                                    (DTP)-containing/Penta vaccine, (b-ii) number of countries in which percentage of
                                    children vaccinated with DTP/Pent 3 containing vaccine is at least 80% in every
                                    district
              SP_POLIO_TRANS        Interruption of wild polio transmission
              SP_CNTR_YFM           Number of countries that have introduced (a) yellow fever and (b) meningitis
                                    vaccines in their national immunization schedule
              SP_AEFI_COM           Number of countries implementing activities to prepare for, prevent, manage or
                                    communicate adverse events following immunization (AEFI) or other vaccine-related
                                    events
              SP_EVM_SCORE          Number of countries with effective vaccine management (EVM) composite country
                                    score>80%
              SP_NATHLT_SRAT        Number of countries implementing a national health sector supply chain
                                    strategy/plan
              SP_POL_DIS            Percentage of polio priority countries that had less than 5 percent missed
                                    children at district level during the last polio vaccination campaign in at least
                                    half of all districts in the country(humanitarian)
              SP_MEAS_VAC           Percentage of UNICEF-targeted children in humanitarian situations vaccinated
                                    against measles (humanitarian)
              MNCH_ORSZINC          Diarrhoea treatment - percentage of children (under age 5) with diarrhoea who
                                    received ORS and zinc
              MNCH_PNEUCARE         Careseeking for ARI - percentage of children (under age 5) with acute respiratory
                                    infection symptoms whom advice or treatment was sought from a health facility or
                                    provider
              SP_PNEU_ANTIBIO       Number of children with suspected pneumonia receiving appropriate antibiotics
                                    through UNICEF-supported programmes
              MNCH_ITN              ITN use by children - percentage of children (under age 5) who slept under an
                                    insecticide-treated mosquito net the night prior to the survey
              SP_ORS_NOSTCK         Percentage of countries that maintain no stockouts lasting more than one month at
                                    national level for ORS
              SP_PCV_NAT            Number of countries that have introduced pneumococcal conjugate vaccine (PCV) in
                                    their national immunization schedule
              SP_CMNTY_HLTH         Number of countries that have institutionalized community health workers into the
                                    formal health system
              SP_HLTHWK_SKLENH      Number of community health workers that underwent skillset enhancement programmes
                                    to operationalize integrated community case management (iCCM) through
                                    UNICEF-supported programmes
              SP_ITN_USP            Number of people receiving ITNs as per international recommended standards through
                                    UNICEF-supported programmes (humanitarian)
              CME_MRM0              Neonatal mortality rate

------------------------------------------------------------------------------------------------------------------------
 RDM id       138 (published, RDM code MRY0T4)  Source: https://rdmapi.unicef.org
 Vintage      2026-08-19T00:38:45.025641+00:00
 Citation     UNICEF. Under-five mortality rate (CME_MRY0T4). UNICEF RDM + SDMX, vintage 2026-08-19.
 Tip: unicefdata, info(CME_MRY0T4) shows the one-card SDMX+RDM view; unicefdata, indicator(CME_MRY0T4) clear attaches
              these fields as dataset chars by default (opt out with nordmmeta)
------------------------------------------------------------------------------------------------------------------------
```

---

[← 00 Quick start](00_quick_start.md) · [All examples](../README.md) · [02 SDG indicators →](02_sdg_indicators.md)
