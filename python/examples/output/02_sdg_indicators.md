# 02 SDG indicators

Fetch indicators for five Sustainable Development Goals.

Rendered with unicefData 3.1.0, Python 3.11.9

[All examples](../README.md) · [unicefData README](../../../README.md) · This page in [R](../../../r/examples/output/02_sdg_indicators.md) · **Python** · [Stata](../../../stata/examples/output/02_sdg_indicators.md)

```python
import pandas as pd

from _helpers import save_csv
from unicefdata import unicefData

pd.set_option("display.width", 120)
pd.set_option("display.max_columns", 10)

countries = ["AFG", "BGD", "BRA", "ETH", "IND", "NGA", "PAK"]
years = "2015:2024"
```

## Example 1: child mortality (SDG 3.2)

Under-five mortality (CME_MRY0T4) and neonatal mortality (CME_MRM0).

```python
df = unicefData(
    indicator=["CME_MRY0T4", "CME_MRM0"],
    countries=countries,
    year=years,
)
print(f"{len(df)} rows, {df['iso3'].nunique()} countries")
print(df.groupby("indicator").size().to_string())
print(df[["iso3", "country", "indicator", "period", "value"]].head())
save_csv(df, "02_ex1_child_mortality")
```

```text
Auto-detected dataflow 'CME'


02_sdg_indicators.py:24: DefaultsAppliedWarning: Note: CME_MRY0T4 - defaults applied; other values are available:
  sex: _T (default); also F M
  wealth: _T (default); also Q1 Q2 Q3 Q4 Q5
  Select them with the option, e.g. sex="F", or "ALL" for every value.
  df = unicefData(
----------------------------------------------------------------------
Retrieved 2 indicators from dataflow CME
----------------------------------------------------------------------
 Observations: 140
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

  RDM Reference Metadata: CME_MRM0
    The neonatal mortality rate is the probability that a child born in a
      specific year or period will die during the first 28 completed days of
      life if subject ...
    Sector:    Child mortality
    SDG:       yes  (target 3.2.2)
    Custodian: Inter-Governmental Mortality Estimates
    Sources:   Census; CRVS; WFS; DHS; MICS; Other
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
140 rows, 7 countries
indicator
CME_MRM0      70
CME_MRY0T4    70
  iso3      country   indicator  period      value
0  AFG  Afghanistan  CME_MRY0T4  2015.0  71.898430
1  AFG  Afghanistan  CME_MRY0T4  2016.0  69.371884
2  AFG  Afghanistan  CME_MRY0T4  2017.0  67.070567
3  AFG  Afghanistan  CME_MRY0T4  2018.0  64.823201
4  AFG  Afghanistan  CME_MRY0T4  2019.0  62.715734
Saved 140 rows to validation/data/python/02_ex1_child_mortality.csv
```

## Example 2: nutrition (SDG 2.2)

Stunting (NT_ANT_HAZ_NE2_MOD), wasting (NT_ANT_WHZ_NE2) and overweight (NT_ANT_WHZ_PO2_MOD).

```python
df = unicefData(
    indicator=["NT_ANT_HAZ_NE2_MOD", "NT_ANT_WHZ_NE2", "NT_ANT_WHZ_PO2_MOD"],
    countries=countries,
    year=years,
)
print(f"{len(df)} rows, {df['iso3'].nunique()} countries")
print(df.groupby("indicator").size().to_string())
print(df[["iso3", "country", "indicator", "period", "value"]].head())
save_csv(df, "02_ex2_nutrition")
```

```text
Auto-detected dataflow 'NUTRITION'


02_sdg_indicators.py:40: DefaultsAppliedWarning: Note: NT_ANT_HAZ_NE2_MOD - defaults applied; other values are available:
  sex: _T (default); also F M
  Select them with the option, e.g. sex="F", or "ALL" for every value.
  df = unicefData(
02_sdg_indicators.py:40: DefaultsAppliedWarning: Note: NT_ANT_WHZ_NE2 - defaults applied; other values are available:
  sex: _T (default); also F M
  age: _T (default); also M0T11 M0T23 M0T5 M12T17 M12T23 M18T23 M24T29 M24T35 M24T59 M30T35 M36T41 M36T47 M42T47 M48T53 M48T59 M54T59 M6T11
  wealth: _T (default); also B20 B40 B60 B80 Q1 Q2 Q3 Q4 Q5 R20 R40 R60 R80
  residence: _T (default); also R U
  maternal_edu: _T (default); also AGG_0_1 AGG_2_3 AGG_3S_H AGG_5T8 ISCED11A_01 ISCED11_1
  Select them with the option, e.g. sex="F", or "ALL" for every value.
  df = unicefData(
02_sdg_indicators.py:40: DefaultsAppliedWarning: Note: NT_ANT_WHZ_PO2_MOD - defaults applied; other values are available:
  sex: _T (default); also F M
  Select them with the option, e.g. sex="F", or "ALL" for every value.
  df = unicefData(
----------------------------------------------------------------------
Retrieved 3 indicators from dataflow NUTRITION
----------------------------------------------------------------------
 Observations: 161
----------------------------------------------------------------------

  RDM Reference Metadata: NT_ANT_HAZ_NE2_MOD
    Percentage of under-fives falling below minus 2 standard deviations
      (moderate and severe) from the median height-for-age of the reference
      population
    Sector:    Nutrition > Anthropometry > Child Anthropometry
    SDG:       yes
    Tip: describe_indicator("NT_ANT_HAZ_NE2_MOD") for the full RDM record
    RDM record: https://rdmapi.unicef.org/api/indicators/NT_ANT_HAZ_NE2_MOD

  RDM Reference Metadata: NT_ANT_WHZ_NE2
    Prevalence of wasting (weight for height <-2 standard deviation from the
      median of the World Health Organization (WHO) Child Growth Standards)
      among children...
    Sector:    Nutrition > Anthropometry > Child Anthropometry
    SDG:       yes  (target 2.2.2a)
    Why it matters
      Wasting refers to being dangerously thin for one’s height. Wasting is
      the result of recent rapid weight loss or the failure to gain weight and
      wasted children have an increased risk of death, but treatment is
      possible. Child wasting is a World Health Assembly 2025 global nutrition
      target indicator.
    Concepts
      The official SDG indicator is wasting as assessed using weight for
      height. Wasting can however also be assessed with mid upper arm
      circumference (MUAC). Estimates of wasting based on MUAC are not
      considered for the joint dataset. In addition, while wasting constitutes
      the major form of moderate acute malnutrition (MAM), there are acutely
      malnourished children who may not be identified with weight-for-height
      or MUAC, namely those presenting bilateral pitting odema (characterized
      by swollen feet, face and limbs). However, in 2019, the JME updated its
      analysis methodology to exclude oedema data when assessing a child’s
      nutrition status. The reasoning for this decision is that malnutrition
      presenting as oedema is uncommon in many countries and, more
      importantly, can be easily misdiagnosed (1). A child’s weight, height
      and sex are thus exclusively used to assess if a child was wasted or
      overweight. All reanalyzed estimates have excluded oedema. However,
      oedema is still considered and footnoted for reported estimates, as
      there is no way to adjust these.
    Computation method
      Survey estimates are based on standardized methodology using the WHO
      Child Growth Standards as described elsewhere (Ref: Anthro software
      manual). Global and regional estimates are based on methodology outlined
      in UNICEF-WHO-The World Bank: Joint child malnutrition estimates –
      Levels and trends (UNICEF/WHO/WB 2012)
    Limitations
      Survey estimates come with levels of uncertainty due to both sampling
      error and non-sampling error (e.g. mesasurement technical error,
      recording error etc.,). None of the two sources of errros have been
      fully taken into account for deriving estimates neither at country nor
      at regional and global levels. Surveys are carried out in a specific
      period of the year, usually over a few months. However, this indicator
      can be affected by seasonality, factors related to food availability
      (e.g. pre-harvest periods), disease (e.g. rainy season and diarrhoea,
      malaria, etc.), and natural disasters and conflicts. Hence, country-year
      estimates may not necessarily be comparable over time. Consequently,
      only latest estimates are provided.
    Tip: describe_indicator("NT_ANT_WHZ_NE2") for the full RDM record
    RDM record: https://rdmapi.unicef.org/api/indicators/NT_ANT_WHZ_NE2

  RDM Reference Metadata: NT_ANT_WHZ_PO2_MOD
    Prevalence of overweight (weight for height >+2 standard deviation from
      the median of the World Health Organization (WHO) Child Growth
      Standards) among child...
    Sector:    Nutrition > Anthropometry > Child Anthropometry
    SDG:       yes
    Tip: describe_indicator("NT_ANT_WHZ_PO2_MOD") for the full RDM record
    RDM record: https://rdmapi.unicef.org/api/indicators/NT_ANT_WHZ_PO2_MOD
161 rows, 7 countries
indicator
NT_ANT_HAZ_NE2_MOD    70
NT_ANT_WHZ_NE2        21
NT_ANT_WHZ_PO2_MOD    70
  iso3      country           indicator  period    value
0  AFG  Afghanistan  NT_ANT_HAZ_NE2_MOD  2015.0  42.1875
1  AFG  Afghanistan  NT_ANT_HAZ_NE2_MOD  2016.0  41.8701
2  AFG  Afghanistan  NT_ANT_HAZ_NE2_MOD  2017.0  41.5018
3  AFG  Afghanistan  NT_ANT_HAZ_NE2_MOD  2018.0  41.1542
4  AFG  Afghanistan  NT_ANT_HAZ_NE2_MOD  2019.0  40.8582
Saved 161 rows to validation/data/python/02_ex2_nutrition.csv
```

## Example 3: education completion (SDG 4.1)

Completion rates for primary (ED_CR_L1_UIS_MOD), lower secondary (ED_CR_L2_UIS_MOD) and upper secondary (ED_CR_L3_UIS_MOD) education, from the EDUCATION_UIS_SDG dataflow.

```python
df = unicefData(
    indicator=["ED_CR_L1_UIS_MOD", "ED_CR_L2_UIS_MOD", "ED_CR_L3_UIS_MOD"],
    countries=countries,
    year=years,
    dataflow="EDUCATION_UIS_SDG",
)
print(f"{len(df)} rows, {df['iso3'].nunique()} countries")
print(df.groupby("indicator").size().to_string())
print(df[["iso3", "country", "indicator", "period", "value"]].head())
save_csv(df, "02_ex3_education")
```

```text


02_sdg_indicators.py:56: DefaultsAppliedWarning: Note: ED_CR_L1_UIS_MOD - defaults applied; other values are available:
  sex: _T (default); also F M
  Select them with the option, e.g. sex="F", or "ALL" for every value.
  df = unicefData(
02_sdg_indicators.py:56: DefaultsAppliedWarning: Note: ED_CR_L2_UIS_MOD - defaults applied; other values are available:
  sex: _T (default); also F M
  Select them with the option, e.g. sex="F", or "ALL" for every value.
  df = unicefData(
02_sdg_indicators.py:56: DefaultsAppliedWarning: Note: ED_CR_L3_UIS_MOD - defaults applied; other values are available:
  sex: _T (default); also F M
  Select them with the option, e.g. sex="F", or "ALL" for every value.
  df = unicefData(
----------------------------------------------------------------------
Retrieved 3 indicators from dataflow EDUCATION_UIS_SDG
----------------------------------------------------------------------
 Observations: 190
----------------------------------------------------------------------
190 rows, 7 countries
indicator
ED_CR_L1_UIS_MOD    70
ED_CR_L2_UIS_MOD    60
ED_CR_L3_UIS_MOD    60
  iso3      country         indicator  period      value
0  AFG  Afghanistan  ED_CR_L1_UIS_MOD  2015.0  47.639999
1  AFG  Afghanistan  ED_CR_L1_UIS_MOD  2016.0  48.340000
2  AFG  Afghanistan  ED_CR_L1_UIS_MOD  2017.0  48.840000
3  AFG  Afghanistan  ED_CR_L1_UIS_MOD  2018.0  49.360001
4  AFG  Afghanistan  ED_CR_L1_UIS_MOD  2019.0  49.880001
Saved 190 rows to validation/data/python/02_ex3_education.csv
```

## Example 4: child marriage (SDG 5.3)

Women aged 20 to 24 who were first married or in union before age 18 (PT_F_20-24_MRD_U18_TND).

```python
df = unicefData(
    indicator="PT_F_20-24_MRD_U18_TND",
    countries=countries,
    year=years,
)
print(f"{len(df)} rows, {df['iso3'].nunique()} countries")
print(df.groupby("indicator").size().to_string())
print(df[["iso3", "country", "indicator", "period", "value"]].head())
save_csv(df, "02_ex4_child_marriage")
```

```text
Auto-detected dataflow 'PT_CM'


----------------------------------------------------------------------
 Indicator: PT_F_20-24_MRD_U18_TND  |  Dataflow: PT_CM
----------------------------------------------------------------------
 Name:         Percentage of women aged 20 to 24 years who were first married or in union before age 18 (UNICEF analysis, trend)
 Observations: 10
----------------------------------------------------------------------
 Tip: info("PT_F_20-24_MRD_U18_TND") for full metadata, API query, and disaggregation codes
----------------------------------------------------------------------
10 rows, 6 countries
indicator
PT_F_20-24_MRD_U18_TND    10
  iso3      country               indicator  period  value
0  AFG  Afghanistan  PT_F_20-24_MRD_U18_TND  2018.0   33.5
1  AFG  Afghanistan  PT_F_20-24_MRD_U18_TND  2023.0   28.7
2  BGD   Bangladesh  PT_F_20-24_MRD_U18_TND  2015.0   57.4
3  BGD   Bangladesh  PT_F_20-24_MRD_U18_TND  2020.0   53.8
4  ETH     Ethiopia  PT_F_20-24_MRD_U18_TND  2016.0   40.3
Saved 10 rows to validation/data/python/02_ex4_child_marriage.csv
```

## Example 5: water and sanitation (SDG 6)

Safely managed drinking water (WS_PPL_W-SM) and safely managed sanitation (WS_PPL_S-SM).

```python
df = unicefData(
    indicator=["WS_PPL_W-SM", "WS_PPL_S-SM"],
    countries=countries,
    year=years,
)
print(f"{len(df)} rows, {df['iso3'].nunique()} countries")
print(df.groupby("indicator").size().to_string())
print(df[["iso3", "country", "indicator", "period", "value"]].head())
save_csv(df, "02_ex5_wash")
```

```text
Auto-detected dataflow 'WASH_HOUSEHOLDS'


02_sdg_indicators.py:89: DefaultsAppliedWarning: Note: WS_PPL_W-SM - defaults applied; other values are available:
  residence: _T (default); also R U
  Select them with the option, e.g. residence="R", or "ALL" for every value.
  df = unicefData(
02_sdg_indicators.py:89: DefaultsAppliedWarning: Note: WS_PPL_S-SM - defaults applied; other values are available:
  residence: _T (default); also R U
  Select them with the option, e.g. residence="R", or "ALL" for every value.
  df = unicefData(
----------------------------------------------------------------------
Retrieved 2 indicators from dataflow WASH_HOUSEHOLDS
----------------------------------------------------------------------
 Observations: 130
----------------------------------------------------------------------

  RDM Reference Metadata: WS_PPL_W-SM
    Proportion of the population using drinking water from an improved source
      that is accessible on premises, available when needed and free from
      contamination
    Sector:    WASH
    SDG:       yes  (target 6.1.1)
    Why it matters
      Safely managed drinking water means using an improved source that is
      accessible on premises, available when needed and free from faecal and
      priority chemical contamination. As such, the indicator combines
      information on both whether households have access to improved sources
      and the level of service they receive.
    Concepts (paragraph 1 of 6 - fullmetadata=True for all)
      Improved drinking water sources include the following: piped water into
      dwelling, yard or plot; public taps or standpipes; boreholes or
      tubewells; protected dug wells; protected springs; packaged water;
      delivered water and rainwater.
    Computation method
      Household surveys and censuses currently provide information on types of
      basic drinking water sources and also indicate if sources are on
      premises. These data sources often have information on the availability
      of water and increasingly on the quality of water at the household
      level, through direct testing of drinking water for faecal or chemical
      contamination. These data are combined with data on availability and
      compliance with drinking water quality standards (faecal and chemical)
      from administrative reporting or regulatory bodies. The WHO/UNICEF Joint
      Monitoring Programme for Water Supply, Sanitation and Hygiene (JMP)
      estimates drinking water service levels by fitting a regression line to
      all available national data points in each country. The JMP 2017 update
      methodology describes in more detail how data on the type of water
      source used and the level of service received are combined to compute
      the safely managed drinking water services indicator.
      (https://washdata.org/report/jmp-methodology-2017-update)
    Limitations
      Data on availability and safety of drinking water are increasingly
      available through a combination of household surveys and administrative
      sources including regulators, but definitions have yet to be
      standardized. Data on faecal and chemical contamination, drawn from
      household surveys and regulatory databases, will not cover all countries
      immediately. However, sufficient data were available to make estimates
      of safely managed drinking water services for 117 countries and four out
      of eight SDG regions in 2019.
    Tip: describe_indicator("WS_PPL_W-SM") for the full RDM record
    RDM record: https://rdmapi.unicef.org/api/indicators/WS_PPL_W-SM

  RDM Reference Metadata: WS_PPL_S-SM
    Proportion of population using an improved sanitation facility that is not
      shared with other households, from which excreta are safely disposed of
      in situ or...
    Sector:    WASH
    SDG:       yes  (target 6.2.1a)
    Concepts (paragraph 1 of 4 - fullmetadata=True for all)
      Improved sanitation facilities include the following: flush or pour
      flush toilets to sewer systems, septic tanks or pit latrines, ventilated
      improved pit latrines, pit latrines with a slab, and composting toilets.
    Computation method
      Method of computation: Household surveys and censuses provide data on
      use of types of basic sanitation facilities. The percentage of the
      population using safely managed sanitation services is calculated by
      combining data on the proportion of the population using different types
      of basic sanitation facilities with estimates of the proportion of
      faecal waste which is safely disposed in situ or treated off-site. The
      WHO/UNICEF Joint Monitoring Programme for Water Supply, Sanitation and
      Hygiene (JMP) estimates sanitation service levels by fitting a
      regression line to all available national data points in each country.
      The JMP 2017 update methodology describes in more detail how data on the
      type of sanitation facility used and the disposal and treatment of
      exreta are combined to compute the safely managed sanitation services
      indicator. (https://washdata.org/report/jmp-methodology-2017-update).
    Limitations
      Data on emtpying and disposal of waste from on-site facilities and the
      treatment of wastewater from sewer connections are increasingly
      available through a combination of household surveys and administrative
      sources including regulators, but definitions have yet to be fully
      standardized. Data on containment, disposal and treatment of faecal
      sludge and wastewater will not cover all countries immediately. However,
      sufficient data were available to make estimates of safely managed
      sanitation services for 96 countries and for six out of eight SDG
      regions in 2019.
    Tip: describe_indicator("WS_PPL_S-SM") for the full RDM record
    RDM record: https://rdmapi.unicef.org/api/indicators/WS_PPL_S-SM
130 rows, 7 countries
indicator
WS_PPL_S-SM    60
WS_PPL_W-SM    70
  iso3      country    indicator  period      value
0  AFG  Afghanistan  WS_PPL_W-SM  2015.0  23.391308
1  AFG  Afghanistan  WS_PPL_W-SM  2016.0  24.222923
2  AFG  Afghanistan  WS_PPL_W-SM  2017.0  25.055177
3  AFG  Afghanistan  WS_PPL_W-SM  2018.0  25.888213
4  AFG  Afghanistan  WS_PPL_W-SM  2019.0  26.721855
Saved 130 rows to validation/data/python/02_ex5_wash.csv
```

---

[← 01 Indicator discovery](01_indicator_discovery.md) · [All examples](../README.md) · [03 Data formats →](03_data_formats.md)
