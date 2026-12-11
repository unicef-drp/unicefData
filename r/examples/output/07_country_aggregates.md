# 07 Country aggregates

Regional and other aggregates: their members, and a published aggregate set against its members.

Rendered with unicefData 3.0.0, R 4.6.1.

[All examples](../README.md) · [unicefData README](../../../README.md) · This page in **R** · [Python](../../../python/examples/output/07_country_aggregates.md) · [Stata](../../../stata/examples/output/07_country_aggregates.md)

```r
source("_setup.R")
```

## Example 1: members of an aggregate

The member countries of UNICEF_WCA (West and Central Africa). The membership tables ship with the package, so this needs no network call.

```r
wca <- unicefAggregateMembers("UNICEF_WCA")
cat(length(wca), "members\n")
```

```text
24 members
```

```r
wca
```

```text
 [1] "BEN" "BFA" "CAF" "CIV" "CMR" "COD" "COG" "CPV" "GAB" "GHA" "GIN" "GMB"
[13] "GNB" "GNQ" "LBR" "MLI" "MRT" "NER" "NGA" "SEN" "SLE" "STP" "TCD" "TGO"
```

```r
save_csv(data.frame(iso3 = wca), "07_ex1_members")
```

```text
Saved validation/data/r/07_ex1_members.csv (24 rows)
```

## Example 2: the aggregates a country belongs to

Every aggregate Nigeria belongs to, across agencies.

```r
nga <- unicefCountryAggregates("NGA")
cat(nrow(nga), "aggregates\n")
```

```text
25 aggregates
```

```r
as.data.frame(nga[, c("code", "agency", "type", "label")])
```

```text
                     code               agency                      type
1       AU_WESTERN_AFRICA                   AU                 AU_AFRICA
2         OECD_FRAGILEANY                 OECD           OECD_FRAGILEANY
3               SDGRC_AUC                SDGRC sdgrc_regional_commission
4           SDGRC_ECA_ALL                SDGRC sdgrc_regional_commission
5       SDGRC_ECA_CEN_SAD                SDGRC sdgrc_regional_commission
6        SDGRC_ECA_ECOWAS                SDGRC sdgrc_regional_commission
7            SDGRC_ECA_OP                SDGRC sdgrc_regional_commission
8         SDGRC_ECA_SAHEL                SDGRC sdgrc_regional_commission
9           SDGRC_ECA_SSA                SDGRC sdgrc_regional_commission
10           SDGRC_ECA_WA                SDGRC sdgrc_regional_commission
11              UNFPA_WCA                UNFPA      UNFPA_REP_REG_GLOBAL
12   UNICEF_SP_HIGHBURDEN               UNICEF      UNICEF_SP_HIGHBURDEN
13 UNICEF_SP_HUMANITARIAN               UNICEF    UNICEF_SP_HUMANITARIAN
14             UNICEF_SSA               UNICEF     UNICEF_REP_REG_GLOBAL
15             UNICEF_WCA               UNICEF     UNICEF_REP_REG_GLOBAL
16           UNICEF_WCARO               UNICEF    UNICEF_PROG_REG_GLOBAL
17           UNSDG_AFRICA                 UNSD       UNSDG_REGION_GLOBAL
18 UNSDG_SUBSAHARANAFRICA                 UNSD       UNSDG_REGION_GLOBAL
19       UNSDG_WESTERNAFR                 UNSD       UNSDG_REGION_GLOBAL
20           VAS_PRIORITY            UNICEF_NT              VAS_PRIORITY
21                 WB_LMI           WORLD_BANK                 WB_INCOME
22                 WB_SSA           WORLD_BANK             WB_REG_GLOBAL
23               WHO_AFRO                  WHO            WHO_REG_GLOBAL
24            WMR_MALARIA WORLD_MALARIA_REPORT               WMR_MALARIA
25           WORLD_UNICEF               UNICEF              WORLD_UNICEF
                          label
1                Western Africa
2         OECD Fragile Contexts
3                           AUC
4            ECA: All countries
5                  ECA: CEN-SAD
6                   ECA: ECOWAS
7  ECA: Oil producing economies
8                    ECA: Sahel
9       ECA: Sub-Saharan Africa
10                       ECA_WA
11      West and Central Africa
12        UNICEF SP High burden
13       UNICEF SP Humanitarian
14           Sub-Saharan Africa
15      West and Central Africa
16      West and Central Africa
17                       Africa
18           Sub-Saharan Africa
19               Western Africa
20                 VAS_PRIORITY
21          Lower middle income
22           Sub-Saharan Africa
23                       Africa
24         World Malaria Report
25                 World UNICEF
```

```r
save_csv(nga, "07_ex2_nga_aggregates")
```

```text
Saved validation/data/r/07_ex2_nga_aggregates.csv (25 rows)
```

## Example 3: list aggregates

The UNICEF reporting regions, with the region each one sits in and its number of members.

```r
regions <- unicefListAggregates(agency = "UNICEF", type = "UNICEF_REP_REG_GLOBAL")
cat(nrow(regions), "aggregates\n")
```

```text
11 aggregates
```

```r
as.data.frame(regions[, c("code", "label", "parent", "n_members")])
```

```text
          code                           label     parent n_members
1   UNICEF_EAP           East Asia and Pacific                   33
2   UNICEF_ECA         Europe and Central Asia                   55
3  UNICEF_EECA Eastern Europe and Central Asia UNICEF_ECA        22
4   UNICEF_ESA     Eastern and Southern Africa UNICEF_SSA        25
5   UNICEF_LAC     Latin America and Caribbean                   37
6  UNICEF_MENA    Middle East and North Africa                   19
7    UNICEF_NA                   North America                    2
8    UNICEF_SA                      South Asia                    8
9   UNICEF_SSA              Sub-Saharan Africa                   49
10  UNICEF_WCA         West and Central Africa UNICEF_SSA        24
11   UNICEF_WE                  Western Europe UNICEF_ECA        33
```

```r
save_csv(regions, "07_ex3_list")
```

```text
Saved validation/data/r/07_ex3_list.csv (11 rows)
```

## Example 4: countries and an aggregate, with metadata

Under-five mortality in 2023 for Antigua and Barbuda, Brazil, Djibouti and the UNICEF_SSA aggregate, with each country's region, programme region, income group and small-island flag. The region, programme region and income group each come with a `_code` column holding the aggregate code.

```r
df <- unicefData(
  indicator = "CME_MRY0T4",
  countries = c("ATG", "BRA", "DJI", "UNICEF_SSA"),
  year = 2023,
  add_metadata = c("region", "programme_region", "income_group", "sids")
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
 Observations: 4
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
cat(nrow(df), "rows\n")
```

```text
4 rows
```

```r
as.data.frame(df[, c("iso3", "geo_type", "value", "region", "region_code",
                     "programme_region_code", "income_group", "income_group_code", "sids")])
```

```text
        iso3 geo_type     value                      region region_code
1 UNICEF_SSA        1 73.166682                        <NA>        <NA>
2        DJI        0 50.505784          Sub-Saharan Africa  UNICEF_SSA
3        ATG        0  9.320599 Latin America and Caribbean  UNICEF_LAC
4        BRA        0 14.424723 Latin America and Caribbean  UNICEF_LAC
  programme_region_code        income_group income_group_code  sids
1                  <NA>                <NA>              <NA>    NA
2         UNICEF_MENARO Lower middle income            WB_LMI FALSE
3          UNICEF_LACRO         High income             WB_HI  TRUE
4          UNICEF_LACRO Upper middle income            WB_UMI FALSE
```

```r
save_csv(df, "07_ex4_metadata")
```

```text
Saved validation/data/r/07_ex4_metadata.csv (4 rows)
```

## Example 5: published aggregate against its members

Under-five mortality in 2023 for UNICEF_WCA and its member countries. The published aggregate is weighted by live births, so it differs from the unweighted mean of the members.

```r
df <- unicefData(
  indicator = "CME_MRY0T4",
  countries = c("UNICEF_WCA", wca),
  year = 2023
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
 Observations: 25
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
cat(nrow(df), "rows\n")
```

```text
25 rows
```

```r
published <- df$value[df$iso3 == "UNICEF_WCA"]
members <- df[df$iso3 %in% wca, ]
cat(sprintf("Published value for UNICEF_WCA:  %.1f\n", published))
```

```text
Published value for UNICEF_WCA:  92.8
```

```r
cat(sprintf("Unweighted mean of the members:  %.1f (%d of %d members have a value)\n",
            mean(members$value, na.rm = TRUE), sum(!is.na(members$value)), length(wca)))
```

```text
Unweighted mean of the members:  67.1 (24 of 24 members have a value)
```

```r
save_csv(df, "07_ex5_wca")
```

```text
Saved validation/data/r/07_ex5_wca.csv (25 rows)
```

---

[← 06 Dataflow fallback](06_fallback.md) · [All examples](../README.md) · [08 Figures →](08_figures.md)

