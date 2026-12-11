# 07 Country aggregates

Regional and other aggregates: their members, and a published aggregate set against its members.

Rendered with unicefData 3.0.0, Python 3.11.9

[All examples](../README.md) · [unicefData README](../../../README.md) · This page in [R](../../../r/examples/output/07_country_aggregates.md) · **Python** · [Stata](../../../stata/examples/output/07_country_aggregates.md)

```python
import pandas as pd

from _helpers import save_csv
from unicefdata import (
    aggregate_members,
    country_aggregates,
    list_aggregates,
    unicefData,
)

pd.set_option("display.width", 120)
pd.set_option("display.max_columns", 12)
pd.set_option("display.max_colwidth", 50)
```

## Example 1: members of an aggregate

The member countries of UNICEF_WCA (West and Central Africa).

```python
wca = aggregate_members("UNICEF_WCA")
print(f"{len(wca)} members: {' '.join(wca)}")
save_csv(pd.DataFrame({"iso3": wca}), "07_ex1_members")
```

```text
24 members: BEN BFA CAF CIV CMR COD COG CPV GAB GHA GIN GMB GNB GNQ LBR MLI MRT NER NGA SEN SLE STP TCD TGO
Saved 24 rows to validation/data/python/07_ex1_members.csv
```

## Example 2: the aggregates a country belongs to

Every aggregate Nigeria (NGA) belongs to, across agencies.

```python
nga = country_aggregates("NGA")
print(f"{len(nga)} aggregates")
print(nga[["code", "agency", "type", "label"]].to_string(index=False))
save_csv(nga, "07_ex2_nga_aggregates")
```

```text
25 aggregates
                  code               agency                      type                        label
     AU_WESTERN_AFRICA                   AU                 AU_AFRICA               Western Africa
       OECD_FRAGILEANY                 OECD           OECD_FRAGILEANY        OECD Fragile Contexts
             SDGRC_AUC                SDGRC sdgrc_regional_commission                          AUC
         SDGRC_ECA_ALL                SDGRC sdgrc_regional_commission           ECA: All countries
     SDGRC_ECA_CEN_SAD                SDGRC sdgrc_regional_commission                 ECA: CEN-SAD
      SDGRC_ECA_ECOWAS                SDGRC sdgrc_regional_commission                  ECA: ECOWAS
          SDGRC_ECA_OP                SDGRC sdgrc_regional_commission ECA: Oil producing economies
       SDGRC_ECA_SAHEL                SDGRC sdgrc_regional_commission                   ECA: Sahel
         SDGRC_ECA_SSA                SDGRC sdgrc_regional_commission      ECA: Sub-Saharan Africa
          SDGRC_ECA_WA                SDGRC sdgrc_regional_commission                       ECA_WA
             UNFPA_WCA                UNFPA      UNFPA_REP_REG_GLOBAL      West and Central Africa
  UNICEF_SP_HIGHBURDEN               UNICEF      UNICEF_SP_HIGHBURDEN        UNICEF SP High burden
UNICEF_SP_HUMANITARIAN               UNICEF    UNICEF_SP_HUMANITARIAN       UNICEF SP Humanitarian
            UNICEF_SSA               UNICEF     UNICEF_REP_REG_GLOBAL           Sub-Saharan Africa
            UNICEF_WCA               UNICEF     UNICEF_REP_REG_GLOBAL      West and Central Africa
          UNICEF_WCARO               UNICEF    UNICEF_PROG_REG_GLOBAL      West and Central Africa
          UNSDG_AFRICA                 UNSD       UNSDG_REGION_GLOBAL                       Africa
UNSDG_SUBSAHARANAFRICA                 UNSD       UNSDG_REGION_GLOBAL           Sub-Saharan Africa
      UNSDG_WESTERNAFR                 UNSD       UNSDG_REGION_GLOBAL               Western Africa
          VAS_PRIORITY            UNICEF_NT              VAS_PRIORITY                 VAS_PRIORITY
                WB_LMI           WORLD_BANK                 WB_INCOME          Lower middle income
                WB_SSA           WORLD_BANK             WB_REG_GLOBAL           Sub-Saharan Africa
              WHO_AFRO                  WHO            WHO_REG_GLOBAL                       Africa
           WMR_MALARIA WORLD_MALARIA_REPORT               WMR_MALARIA         World Malaria Report
          WORLD_UNICEF               UNICEF              WORLD_UNICEF                 World UNICEF
Saved 25 rows to validation/data/python/07_ex2_nga_aggregates.csv
```

## Example 3: list aggregates

The UNICEF reporting regions (agency UNICEF, type UNICEF_REP_REG_GLOBAL).

```python
regions = list_aggregates(agency="UNICEF", agg_type="UNICEF_REP_REG_GLOBAL")
print(f"{len(regions)} aggregates")
print(regions[["code", "label", "parent", "n_members"]].to_string(index=False))
save_csv(regions, "07_ex3_list")
```

```text
11 aggregates
       code                           label     parent  n_members
 UNICEF_EAP           East Asia and Pacific                    33
 UNICEF_ECA         Europe and Central Asia                    55
UNICEF_EECA Eastern Europe and Central Asia UNICEF_ECA         22
 UNICEF_ESA     Eastern and Southern Africa UNICEF_SSA         25
 UNICEF_LAC     Latin America and Caribbean                    37
UNICEF_MENA    Middle East and North Africa                    19
  UNICEF_NA                   North America                     2
  UNICEF_SA                      South Asia                     8
 UNICEF_SSA              Sub-Saharan Africa                    49
 UNICEF_WCA         West and Central Africa UNICEF_SSA         24
  UNICEF_WE                  Western Europe UNICEF_ECA         33
Saved 11 rows to validation/data/python/07_ex3_list.csv
```

## Example 4: countries and an aggregate, with metadata

Under-five mortality in 2023 for Antigua and Barbuda, Brazil, Djibouti and UNICEF_SSA, with the region, programme region, income group and SIDS flag.

```python
df = unicefData(
    indicator="CME_MRY0T4",
    countries=["ATG", "BRA", "DJI", "UNICEF_SSA"],
    year=2023,
    add_metadata=["region", "programme_region", "income_group", "sids"],
)
print(f"{len(df)} rows")
print(df[["iso3", "geo_type", "value", "region", "region_code",
          "programme_region", "income_group", "sids"]].to_string(index=False))
save_csv(df, "07_ex4_metadata")
```

```text
Auto-detected dataflow 'CME'


07_country_aggregates.py:59: DefaultsAppliedWarning: Note: CME_MRY0T4 - defaults applied; other values are available:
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
 Observations: 4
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
4 rows
      iso3  geo_type     value                      region region_code             programme_region        income_group  sids
       ATG         0  9.320599 Latin America and Caribbean  UNICEF_LAC  Latin America and Caribbean         High income  True
       BRA         0 14.424723 Latin America and Caribbean  UNICEF_LAC  Latin America and Caribbean Upper middle income False
       DJI         0 50.505784          Sub-Saharan Africa  UNICEF_SSA Middle East and North Africa Lower middle income False
UNICEF_SSA         1 73.166682                         NaN         NaN                          NaN                 NaN  <NA>
Saved 4 rows to validation/data/python/07_ex4_metadata.csv
```

## Example 5: published aggregate against its members

Under-five mortality in 2023 for UNICEF_WCA and its members: the published value and the unweighted mean of the members.

```python
df = unicefData(
    indicator="CME_MRY0T4",
    countries=["UNICEF_WCA"] + wca,
    year=2023,
)
published = df.loc[df["iso3"] == "UNICEF_WCA", "value"].iloc[0]
members = df[df["iso3"].isin(wca)]
print(f"{len(df)} rows")
print(f"Published value for UNICEF_WCA:   {published:.1f}")
print(f"Unweighted mean of the members:  {members['value'].mean():.1f} "
      f"({members['value'].notna().sum()} of {len(wca)} members have a value)")
save_csv(df, "07_ex5_wca")
```

```text
Auto-detected dataflow 'CME'


07_country_aggregates.py:76: DefaultsAppliedWarning: Note: CME_MRY0T4 - defaults applied; other values are available:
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
 Observations: 25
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
25 rows
Published value for UNICEF_WCA:   92.8
Unweighted mean of the members:  67.1 (24 of 24 members have a value)
Saved 25 rows to validation/data/python/07_ex5_wca.csv
```

The published value is weighted by live births, so it differs from the unweighted mean.

---

[← 06 Dataflow fallback](06_fallback.md) · [All examples](../README.md) · [08 Figures →](08_figures.md)
