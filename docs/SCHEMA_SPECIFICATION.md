# Output schema: what a unicefData query returns

The columns, formats and missing values of a `unicefData` result in Python, R
and Stata, as of release 3.0.0 (3 December 2026). Where the three languages
differ, this document says so.

An earlier draft of this document (January 2026) proposed a `schema=` option
with four column sets (minimal, standard, extended, full). It was not built:
no language has `schema=`, and `simplify` and `raw` remain the ways to change
the column set.

## Contents

1. [Conventions](#1-conventions)
2. [Default columns](#2-default-columns)
3. [Missing values](#3-missing-values)
4. [Fewer or raw columns: `simplify` and `raw`](#4-fewer-or-raw-columns-simplify-and-raw)
5. [Formats](#5-formats)
6. [Optional RDM enrichment columns](#6-optional-rdm-enrichment-columns-python-and-r-opt-in-via-add_metadata)
7. [Optional country-level columns](#7-optional-country-level-columns-opt-in-via-add_metadata--addmeta)
8. [Code reference](#8-code-reference)

## 1. Conventions

- **Names.** Lower case, words joined by underscores (`wealth_quintile`,
  `maternal_edu_lvl`). A column holding a description of a code column ends in
  `_name` (`indicator_name`, `unit_name`, `obs_status_name`).
- **Codes, not labels.** Dimension columns hold the SDMX codes (`sex = "F"`,
  `wealth_quintile = "Q1"`, `_T` for the total). The descriptions are in the
  codelists the packages ship (section 8).
- **Order.** In the long format, Python and R use the order of the table in
  section 2 (`iso3`, `country`, `period`, `geo_type`, `indicator`,
  `indicator_name`, `value`, ...). `country` is the second column in all three
  languages.
- **Same core columns across indicators (Python and R).** Python and R return
  the core columns of section 2 whatever the indicator: a dimension the
  indicator does not have comes back as a column of missing values, so results
  from several indicators append cleanly on those columns. The guarantee covers
  the core only: a few further columns appear when the data serve them (see
  section 2). Stata creates only the variables the data serve.

## 2. Default columns

The columns that come back by default, and how the languages differ, are in
the main README: [Output columns](../README.md#output-columns). In short:

| Column | Type | Description | Python | R | Stata |
|--------|------|-------------|:------:|:-:|:-----:|
| `iso3` | str | ISO 3166-1 alpha-3 code, or the code of a regional aggregate | yes | yes | yes |
| `country` | str | English name of the country or aggregate | yes | yes | yes |
| `period` | num | Time period as a decimal year (`2020`; `2020-06` becomes `2020.5`) | yes | yes | yes |
| `geo_type` | num | `0` for a country, `1` for a regional aggregate | yes | yes | yes |
| `indicator` | str | UNICEF indicator code | yes | yes | yes |
| `indicator_name` | str | Indicator name | yes | yes | no |
| `value` | num | Observation value | yes | yes | yes |
| `unit` | str | Unit-of-measure code | yes | yes | if served |
| `unit_name` | str | Unit description | yes | yes | no |
| `sex` | str | Sex code (`_T`, `M`, `F`) | yes | yes | if served |
| `age` | str | Age-group code | yes | yes | if served |
| `wealth_quintile` | str | Wealth quintile code (`_T`, `Q1` ... `Q5`) | yes | yes | if served |
| `residence` | str | Residence code (`_T`, `U`, `R`) | yes | yes | if served |
| `maternal_edu_lvl` | str | Mother's education level code | yes | yes | if served |
| `lower_bound` | num | Lower bound of the uncertainty interval | yes | yes | if served |
| `upper_bound` | num | Upper bound | yes | yes | if served |
| `obs_status` | str | Observation status code (`A`, `E`, ...) | yes | yes | if served |
| `obs_status_name` | str | Observation status description | yes | yes | no |
| `data_source` | str | Data source | yes | yes | if served |
| `ref_period` | str | Reference period, where it differs from `period` | yes | yes | if served |
| `country_notes` | str | Notes on the country's data | yes | yes | if served |

"If served" means Stata creates the variable only when the data contain that
dimension or attribute.

Beyond the core: Python and R also keep `education_level`,
`disability_status`, `time_detail` and `current_age` when the data serve them,
and drop the other dimensions and attributes. Stata keeps every other
dimension and attribute the data serve (`head_of_house`, `reporting_lvl`,
`std_err`, ...).

## 3. Missing values

| Platform | Numeric missing | String missing |
|----------|-----------------|----------------|
| Python | `NaN` (or `None`) | `None` or `""` |
| R | `NA` | `NA` or `""` |
| Stata | `.` | `""` |

A dimension the indicator does not have (for example `age` for `CME_MRY0T4`)
comes back as a column of missing values in Python and R; Stata creates no
variable for it. The optional columns below follow the same conventions.

## 4. Fewer or raw columns: `simplify` and `raw`

| Option | Python | R | Stata |
|--------|--------|---|-------|
| `simplify` | `iso3 country indicator period value indicator_name`, plus the country-level `add_metadata` columns (section 7) | the same | `iso3 country indicator period value lower_bound upper_bound geo_type`, plus the country-level `addmeta` columns |
| `raw` | the names the API serves (`REF_AREA`, `WEALTH_QUINTILE`, ...) | the same | the same, in lower case |

`simplify` drops the RDM columns (section 6) even when `add_metadata` asked
for them.

In all three languages `simplify` applies to the long format only; the wide
formats are returned as they are (in Stata since #278: it kept the fixed list
above and dropped the `yr*` and pivoted value columns).

## 5. Formats

| Format | Python, R | Stata | Rows | Columns |
|--------|-----------|-------|------|---------|
| long (default) | `format="long"` | (default) | one per observation | as in section 2 |
| wide | `format="wide"` | `wide` | one per country (and indicator, if several), each disaggregation with more than one value, and source where two sources give one cell | one per period |
| wide by indicator | `format="wide_indicators"` | `wide_indicators` | one per country and period, each disaggregation with more than one value, and source where two sources give one cell | one per indicator, also for one |
| wide by dimension | `format="wide_dimensions", pivot=...` | `wide_dimensions(...)` | one per country, period, indicator and the other disaggregations, and source where two sources give one cell | one per value of the pivoted dimension(s) |

How the new columns are named:

| Format | Python | R | Stata |
|--------|--------|---|-------|
| wide | the period values (`2019`, `2020`, ...) | `y2019`, `y2020`, ... | `yr2019`, `yr2020`, ...; a monthly period `yr2015_917` |
| wide by indicator | the indicator codes (`CME_MRY0T4`, `CME_MRM0`) | the same | the same |
| wide by dimension, one dimension (`sex`) | `value__T`, `value_M`, `value_F` | the same | the same |
| wide by dimension, two (`sex`, `wealth_quintile`) | `M_Q1`, `M__T`, ... | the same | the same |

The total code `_T` keeps its underscore, so its columns have two (`value__T`,
`M__T`). A Stata name cannot hold a dot, so a monthly period (2015 + 11/12) is
`yr2015_917` in Stata: three decimals, the point an underscore; a whole year
stays `yr2015`. A code with a character a Stata name cannot hold has it made
`_` (`strtoname()`), and each column is labelled with its code.

Notes:

- All three languages fetch the long data and reshape it on the client, with
  the same rules (`docs/ARCHITECTURE.md` section 5.1; plan steps W1, W2, W3).
- The id columns come first: `iso3`, `country`, `geo_type`, then `period`
  (not in `wide`), `indicator` (in `wide` when several are requested; always
  in wide by dimension), the country columns `add_metadata` added, each
  disaggregation with more than one value in the result, and `data_source`
  where two sources give one cell. An id column with no value is dropped.
- Only `value` is spread across the new columns; `lower_bound` and
  `upper_bound` are not carried into the wide formats.
- No wide format merges observations. Rows the same in every column the
  layout keeps fill their cell once and a row with no value fills none; two
  other rows for one cell are an error naming the cells (Python
  `InvalidRequestError`, R `unicef_invalid_request`, Stata r(198)); the long
  format returns them. Two sources in one cell (an AIS and a DHS value for
  one country-year) split that row by source, `data_source` an id column.
- Wide by dimension pivots any disaggregation of the result: Python and R by
  its column name (`pivot=`, one name or a list), Stata by its option or its
  column name (`wide_dimensions(sex wealth)`). SDMX attributes and
  `data_source` cannot be pivoted. `wide_attributes` is a deprecated alias
  in all three; in Stata, bare `wide_attributes` pivots every disaggregation
  with more than one value.
- One format at a time: in Stata, two of `wide`, `wide_indicators` and
  `wide_dimensions()` are refused before the download.
- R still accepts `format = "wide_sex"`, `"wide_age"`, `"wide_wealth"`,
  `"wide_residence"` and `"wide_maternal_edu"`; they are deprecated aliases
  of `wide_dimensions` with that pivot.

## 6. Optional RDM enrichment columns (Python and R, opt-in via `add_metadata`)

Indicator-level reference-metadata columns resolved offline from the RDM-enriched
indicator registry (`_unicefdata_indicators.yaml`; see
[RDM_API_REFERENCE.md](RDM_API_REFERENCE.md) and
[RDM_INTEGRATION_PLAN.md](RDM_INTEGRATION_PLAN.md)). They are **not** among the
default columns — the *columns* are added only when explicitly requested via `add_metadata`
(Python/R: `add_metadata=["definition", ...]` or the `"rdm"` convenience group).
The non-column enrichment is separate and **default-on**: Python/R attach the
`rdm_metadata` DataFrame attribute unless `rdm_metadata=False`/`FALSE` is passed, and
Stata shows the RDM display block and sets the `rdm_*` dataset characteristics unless
`noRDMmeta` is given (data shape unchanged either way). Indicators without an RDM
record (~25% of the registry) get platform-appropriate missing values, never an error.

**Stata does not create these columns.** Its `addmeta()` accepts the keys below
(`rdm`, `definition`, `sector`, ...) without error but adds no variables. In Stata
the same fields are in the `rdm_*` dataset characteristics (`char list _dta[]`) and
in `unicefdata describe, indicator(...)`.

| Column | Type | `add_metadata` option | Description | Example |
|--------|------|----------------------|-------------|---------|
| `definition` | str | `definition` (also in `rdm` group) | Indicator definition (≤ 300 chars) | "Probability of dying between birth and exactly 5 years of age, ..." |
| `sector` | str | `sector` (also in `rdm` group) | DAIU technical sector | "Child mortality" |
| `domain` | str | `domain` (also in `rdm` group) | DAIU technical domain | "Child mortality" |
| `custodian` | str | `custodian` (also in `rdm` group) | Custodian agency | "UN IGME" |
| `data_sources` | str | `data_sources` (also in `rdm` group) | Data sources (semicolon-joined) | "Censuses; Surveys; Vital registration" |
| `is_sdg` | bool | `sdg` | SDG-linked indicator flag | true |
| `unit` | str | `unit` | Indicator-registry unit of measure (missing when the registry has no unit; currently null for all indicators until the sync pipeline populates it) | "RATE" |

The `rdm` convenience group = `definition`, `sector`, `domain`, `custodian`,
`data_sources` — identical in Python and R.

## 7. Optional country-level columns (opt-in via `add_metadata` / `addmeta`)

Country-level classification columns resolved offline from the shipped
country-aggregates store (`_unicefdata_country_aggregates.yaml`, a
vintage-stamped extract of UNICEF DAPM's Country-and-Region-Metadata ETL; see
[METADATA_GENERATION_GUIDE.md](METADATA_GENERATION_GUIDE.md)). Not among the
default columns; added only when requested. Keyed on `iso3`; **aggregate rows
(`geo_type == 1`) receive platform-appropriate missing values** in every column
below. Each classification key yields **two columns**: the display label and a
`_code` companion holding the aggregate code (the same code `aggregate_members()`
takes and the warehouse uses as REF_AREA). `region`, `income_group` and
`continent` fall back to the embedded tables for codes the store lacks (the
`_code` companion is then missing); the other keys are missing without the store.

| Column(s) | Type | `add_metadata` / `addmeta` key | Description | Example |
|-----------|------|-------------------------------|-------------|---------|
| `region`, `region_code` | str | `region` (alias `reporting_region`) | UNICEF reporting region at its top level: East Asia and Pacific, Europe and Central Asia, Latin America and Caribbean, Middle East and North Africa, North America, South Asia, Sub-Saharan Africa | "Sub-Saharan Africa", `UNICEF_SSA` |
| `reporting_region`, `reporting_region_code` | str | `reporting_region` | Same classification under its explicit name | "Sub-Saharan Africa", `UNICEF_SSA` |
| `programme_region`, `programme_region_code` | str | `programme_region` | UNICEF programme region / regional office (EAPRO, ECARO, ESARO, LACRO, MENARO, ROSA, WCARO) | "Eastern and Southern Africa", `UNICEF_ESARO` |
| `income_group`, `income_group_code` | str | `income_group` | World Bank income level, current classification (High income, Upper middle income, Lower middle income, Low income) | "Lower middle income", `WB_LMI` |
| `continent` | str | `continent` | Six continents recomposed from UNSD M49 regions (Northern America + Central America + Caribbean = North America; South America alone); no single code | "Africa" |
| `wb_region`, `wb_region_code` | str | `wb_region` | World Bank region | "Sub-Saharan Africa", `WB_SSA` |
| `who_region`, `who_region_code` | str | `who_region` | WHO region | "Africa", `WHO_AFRO` |
| `sids` | bool (Stata: byte 0/1) | `sids` | UNSD Small Island Developing States list | false |
| `ldc` | bool (Stata: byte 0/1) | `ldc` | UNSD Least Developed Countries list | true |
| `lldc` | bool (Stata: byte 0/1) | `lldc` | UNSD Land Locked Developing Countries list | false |

Platform notes: Stata keeps the legacy `Unknown` for an unmatched **country** in
`region`, `income_group` and `continent` (R/Python: `NA`/`NaN`); aggregate rows are
empty in all three. Nested reporting regions (ESA/WCA inside SSA, EECA/WE inside
ECA) are collapsed to their top level so `region` is single-valued; the full
nesting is available through the `aggregates` query functions (`parent`).

## 8. Code reference

The common codes. The full codelists ship with the packages in
`_unicefdata_codelists.yaml` (see
[METADATA_GENERATION_GUIDE.md](METADATA_GENERATION_GUIDE.md)).

| Dimension | Codes |
|-----------|-------|
| `sex` | `_T` total, `M` male, `F` female |
| `wealth_quintile` | `_T` total, `Q1` lowest ... `Q5` highest; also `B20`, `B40`, ..., `R20` (bottom, middle and richest shares) |
| `residence` | `_T` total, `U` urban, `R` rural; a few dataflows use finer codes (`CITY`, `VILL`, ...) |
| `age` | `_T` total, and ranges such as `Y0T4` (0-4 years), `M0` (under one month), `M0T11` (0-11 months) |
| `obs_status` | `A` normal, `E` estimated, `B` time-series break, `F` forecast, `D` definition differs, and others |
