# 01 Indicator discovery

Find dataflows and indicators, filter them by SDG target, sector, custodian or tag, and look up what an indicator measures.

Rendered with unicefData 3.0.0, R 4.6.1.

[All examples](../README.md) · [unicefData README](../../../README.md) · This page in **R** · [Python](../../../python/examples/output/01_indicator_discovery.md) · [Stata](../../../stata/examples/output/01_indicator_discovery.md)

```r
source("_setup.R")
```

## Example 1: the dataflows

Every dataflow (a group of related indicators) in the warehouse.

```r
flows <- list_dataflows()
cat(nrow(flows), "dataflows\n")
```

```text
46 dataflows
```

```r
head(flows[, c("id", "name")], 10)
```

```text
# A tibble: 10 × 2
   id                        name                                         
   <chr>                     <chr>                                        
 1 CAUSE_OF_DEATH            Cause of death                               
 2 CCRI                      Children’s Climate and Environment Risk Index
 3 CHILD_RELATED_SDG         Child-related SDGs 2020                      
 4 CHLD_PVTY                 Child Poverty                                
 5 CME                       Child Mortality                              
 6 CME_CAUSE_OF_DEATH        CME Cause of death                           
 7 CME_COUNTRY_PROFILES_DATA CME Country profiles data                    
 8 CME_DF_2021_WQ            IGME Child Mortality Estimates wq            
 9 CME_RISK_FACTORS          CME Risk factors                             
10 CME_SUBNATIONAL           CME Subnational Data                         
```

## Example 2: search by keyword

Indicators whose code, name or description contains "mortality"; the first five.

```r
search_indicators("mortality", limit = 5)
```

```text
====================================================================================================
  UNICEF Indicators matching 'mortality'
====================================================================================================

  Found 25 indicator(s) (showing first 5)
----------------------------------------------------------------------------------------------------
  CODE                  CATEGORY           NAME                                 DESCRIPTION       
----------------------------------------------------------------------------------------------------
  TRGT_2030_CME_MRM0    CHILD_RELATED_SDG  National target (Year 2030) for N..  National target ..
  TRGT_2030_CME_MRY0T4  CHILD_RELATED_SDG  National target (Year 2030) for U..  National target ..
  TRGT_CME              CHILD_RELATED_SDG  Child mortality National Targets     
  TRGT_MNCH_MMR         CHILD_RELATED_SDG  National target (Year 2030) for M..  National target ..
  CME                   CME                Child mortality                      Child mortality
----------------------------------------------------------------------------------------------------

  Showing 5 of 25 results. Use limit = 0 to see all.

  Usage tips:
  - unicefData(indicator = 'CODE') to fetch data for an indicator
  - get_indicator_info('CODE') to see full metadata for an indicator
  - list_categories() to see all available categories
```

## Example 3: search within a dataflow

Indicators in the NUTRITION dataflow that mention "stunting"; the first five.

```r
head(unicefSearch("stunting", dataflow = "NUTRITION"), 5)
```

```text
# A tibble: 4 × 6
  code                         name       sector indicator_type sdg_target match
  <chr>                        <chr>      <chr>  <chr>          <chr>      <chr>
1 NT_ANT_HAZ_NE2               Height-fo… Nutri… "Impact"       "2.2.1"    name…
2 NT_ANT_HAZ_NE2_MOD           Height-fo… Nutri… "Impact"       ""         name…
3 NT_ANT_HAZ_NE2_MOD_NUMTH     Height-fo… Nutri… ""             ""         name…
4 TRGT_2030_NT_ANT_HAZ_NE2_MOD National … Nutri… ""             ""         name…
```

## Example 4: the indicators of a dataflow

Every indicator of the CME (child mortality estimates) dataflow.

```r
cme <- list_indicators(dataflow = "CME")
cat(length(cme), "indicators in CME\n")
```

```text
39 indicators in CME
```

```r
data.frame(
  code = names(cme),
  name = vapply(cme, function(x) if (is.null(x$name)) "" else x$name, character(1)),
  row.names = NULL
)
```

```text
                     code                                                  name
1                     CME                                       Child mortality
2           CME_ARR_10T19  Annual Rate of Reduction in Mortality Rate Age 10-19
3             CME_ARR_SBR           Annual rate of reduction in stillbirth rate
4            CME_ARR_U5MR Annual rate of reduction in under-five mortality rate
5         CME_COVID_CASES                                           Covid cases
6   CME_COVID_CASES_SHARE                                     Covid cases share
7        CME_COVID_DEATHS                                          Covid deaths
8  CME_COVID_DEATHS_SHARE                                    Covid deaths share
9                CME_MRM0                               Neonatal mortality rate
10            CME_MRM1T11                        Mortality rate age 1-11 months
11            CME_MRM1T59                            Mortality rate 1-59 months
12               CME_MRY0                                 Infant mortality rate
13             CME_MRY0T4                             Under-five mortality rate
14           CME_MRY10T14                              Mortality rate age 10-14
15           CME_MRY10T19                              Mortality rate age 10-19
16           CME_MRY15T19                              Mortality rate age 15-19
17           CME_MRY15T24                              Mortality rate age 15-24
18             CME_MRY1T4                 Child mortality rate (aged 1-4 years)
19           CME_MRY20T24                              Mortality rate age 20-24
20            CME_MRY5T14          Mortality rate (children aged 5 to 14 years)
21            CME_MRY5T24                               Mortality rate age 5-24
22             CME_MRY5T9                                Mortality rate age 5-9
23                CME_PND  Neonatal deaths as a percentage of under-five deaths
24                 CME_SB                                           Stillbirths
25                CME_SBR                                       Stillbirth rate
26               CME_TMM0                                       Neonatal deaths
27            CME_TMM1T11                                Deaths age 1-11 months
28            CME_TMM1T59                                Deaths age 1-59 months
29               CME_TMY0                                         Infant deaths
30             CME_TMY0T4                                     Under-five deaths
31           CME_TMY10T14                                  Deaths aged 10 to 14
32           CME_TMY10T19                                  Deaths aged 10 to 19
33           CME_TMY15T19                                  Deaths aged 15 to 19
34           CME_TMY15T24                                  Deaths aged 15 to 24
35             CME_TMY1T4                         Child deaths (aged 1-4 years)
36           CME_TMY20T24                                  Deaths aged 20 to 24
37            CME_TMY5T14                           Deaths (children aged 5-14)
38            CME_TMY5T24                                   Deaths aged 5 to 24
39             CME_TMY5T9                                    Deaths aged 5 to 9
```

## Example 5: one indicator

What the package knows about CME_MRY0T4.

```r
info <- get_indicator_info("CME_MRY0T4")
str(info)
```

```text
List of 5
 $ code       : chr "CME_MRY0T4"
 $ name       : chr "Under-five mortality rate"
 $ description: chr "Probability of dying between birth and exactly 5 years of age, expressed per 1,000 live births"
 $ urn        : chr "urn:sdmx:org.sdmx.infomodel.codelist.Code=UNICEF:CL_UNICEF_INDICATOR(1.0).CME_MRY0T4"
 $ parent     : chr "CME"
```

## Example 6: by SDG target

Indicators for SDG target 4.1. The match is on whole levels of the target code: `"4.1"` finds 4.1.1 and its parts, and `"1"` would find Goal 1 but never 16.2.1.

```r
unicefSearch(sdg = "4.1")
```

```text
# A tibble: 10 × 6
   code             name                  sector indicator_type sdg_target match
   <chr>            <chr>                 <chr>  <chr>          <chr>      <chr>
 1 ED_MAT_G23       Proportion of studen… Educa… ""             4.1.1      ""   
 2 ED_MAT_L1        Proportion of studen… Educa… ""             4.1.1      ""   
 3 ED_MAT_L2        Proportion of studen… Educa… ""             4.1.1      ""   
 4 ED_READ_G23      Proportion of studen… Educa… ""             4.1.1      ""   
 5 ED_READ_L1       Proportion of studen… Educa… ""             4.1.1      ""   
 6 ED_READ_L2       Proportion of studen… Educa… ""             4.1.1      ""   
 7 ED_ROFST_L02_ADM Out-of-school rate f… Educa… ""             4.1.4      ""   
 8 ED_ROFST_L1_ADM  Out-of-school rate f… Educa… ""             4.1.4      ""   
 9 ED_ROFST_L2_ADM  Out-of-school rate f… Educa… ""             4.1.4      ""   
10 ED_ROFST_L3_ADM  Out-of-school rate f… Educa… ""             4.1.4      ""   
```

## Example 7: two filters at once

Filters combine: indicators in the Nutrition sector that are also under SDG target 2.2.

```r
unicefSearch(sector = "Nutrition", sdg = "2.2")
```

```text
# A tibble: 5 × 6
  code           name                     sector indicator_type sdg_target match
  <chr>          <chr>                    <chr>  <chr>          <chr>      <chr>
1 NT_ANT_HAZ_NE2 Height-for-age <-2 SD (… Nutri… "Impact"       2.2.1      ""   
2 NT_ANT_WAZ_PO2 Weight-for-age (>+2 SD)  Nutri… ""             2.2.1      ""   
3 NT_ANT_WHZ_NE2 Weight-for-height <-2 S… Nutri… "Impact"       2.2.2a     ""   
4 NT_ANT_WHZ_PO2 Weight-for-height >+2 S… Nutri… "Impact"       2.2.2b     ""   
5 NT_CF_MDD      Minimum diet diversity … Nutri… "Outcome"      2.2.4      ""   
```

## Example 8: by custodian

Indicators whose record names UNAIDS as custodian or co-custodian; the first five.

```r
hits <- unicefSearch(custodian = "UNAIDS")
cat(nrow(hits), "indicators\n")
```

```text
27 indicators
```

```r
head(hits, 5)
```

```text
# A tibble: 5 × 6
  code                  name              sector indicator_type sdg_target match
  <chr>                 <chr>             <chr>  <chr>          <chr>      <chr>
1 HVA_EPI_DTH_ANN       Estimated number… HIV-A… ""             ""         ""   
2 HVA_EPI_DTH_ANN_0-19  Estimated number… HIV-A… ""             ""         ""   
3 HVA_EPI_DTH_ANN_15-24 Estimated number… HIV-A… ""             ""         ""   
4 HVA_EPI_DTH_RT        Estimated rate o… HIV-A… "Impact"       ""         ""   
5 HVA_EPI_INF_ANN       Estimated number… HIV-A… ""             ""         ""   
```

## Example 9: by tag

Indicators tagged "handwashing".

```r
unicefSearch(tag = "handwashing")
```

```text
# A tibble: 9 × 6
  code       name                         sector indicator_type sdg_target match
  <chr>      <chr>                        <chr>  <chr>          <chr>      <chr>
1 WS_HCF_H-B Proportion of health care f… WASH   ""             ""         ""   
2 WS_HCF_H-L Proportion of health care f… WASH   ""             ""         ""   
3 WS_HCF_H-N Proportion of health care f… WASH   ""             ""         ""   
4 WS_PPL_H-B Proportion of population wi… WASH   "Outcome"      "6.2.1b"   ""   
5 WS_PPL_H-L Proportion of population wi… WASH   ""             ""         ""   
6 WS_PPL_H-N Proportion of population wi… WASH   ""             ""         ""   
7 WS_SCH_H-B Proportion of schools with … WASH   ""             ""         ""   
8 WS_SCH_H-L Proportion of schools with … WASH   ""             ""         ""   
9 WS_SCH_H-N Proportion of schools with … WASH   ""             ""         ""   
```

## Example 10: the full record

Example 5 is the short description; `unicefDescribe()` prints the full reference record for the indicator, offline, and returns it as a list.

```r
record <- unicefDescribe("CME_MRY0T4")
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
```

```r
cat(length(record), "fields\n")
```

```text
27 fields
```

---

[← 00 Quick start](00_quick_start.md) · [All examples](../README.md) · [02 SDG indicators →](02_sdg_indicators.md)

