# unicefData - Python Package

[![PyPI version](https://badge.fury.io/py/unicefdata.svg)](https://pypi.org/project/unicefdata/)
[![Python Tests](https://github.com/unicef-drp/unicefData/actions/workflows/python-tests.yaml/badge.svg)](https://github.com/unicef-drp/unicefData/actions)
[![Python 3.9+](https://img.shields.io/badge/python-3.9+-blue.svg)](https://www.python.org/downloads/)
[![Downloads](https://static.pepy.tech/badge/unicefdata)](https://pepy.tech/project/unicefdata)
[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](https://opensource.org/licenses/MIT)

**Python component of the trilingual unicefData library for downloading UNICEF SDG indicators via SDMX API**

This is the Python implementation of the **unicefData** package. For other implementations, see the links below.

> **Other languages:** [R](https://github.com/unicef-drp/unicefData/blob/main/r/README.md) | [Stata](https://github.com/unicef-drp/unicefData/blob/main/stata/README.md) | [Main README](https://github.com/unicef-drp/unicefData/blob/main/README.md)

---

## Installation

```bash
pip install unicefdata
```

For development:

```bash
git clone https://github.com/unicef-drp/unicefData.git
cd unicefData/python
pip install -e ".[dev]"
```

### Verify Installation

```python
import unicefdata
print(unicefdata.__version__)
```

```
3.2.0
```

---

## What's New in 3.2.0

Several 3.2.0 changes alter results, so an unchanged call can return
different rows, columns or values. The full list is in
[CHANGELOG.md](https://github.com/unicef-drp/unicefData/blob/main/python/CHANGELOG.md).
R and Stata also move to 3.2.0; each language's changelog lists its own
changes.

- **`subnational=True` is needed for the subnational dataflows**, as in R
  and Stata. Without it, a call whose first dataflow is subnational raises
  `InvalidRequestError` before any request.
- **`dropna=False`, the default, is honoured.** A result can hold rows with
  no value or no period; `dropna=True` drops the rows with no value. So
  `mrv` counts the most recent periods with or without a value, as in R
  and Stata, and a series with no value at all is returned with status
  `ok`, where `SDMXNotFoundError` was raised.
- **No wide format merges observations.** `geo_type` follows `country`, a
  dimension with more than one value stays an id column, two different
  observations for one cell raise `InvalidRequestError`, and two sources in
  one cell split the row by `data_source`. `format="wide_dimensions"` with
  `pivot` pivots any dimension. An unknown `format`, or `wide_dimensions`
  with no `pivot`, raises `InvalidRequestError`; it printed a line and
  returned the long table.
- **`latest`, `mrv` and `circa` keep every row of the period they choose**
  and, in a calendar year, prefer the survey the custodian marks with
  `data_source_priority` 1; `latest=True` with `mrv` is refused.
- **Several indicators, one served by no dataflow:** the others' rows come
  back with status `partial`, where `SDMXNotFoundError` was raised.
- **Warnings come with the result** in `attrs["warnings"]`, each with a
  code, a message and a hint (`filter_not_served`, `circa_year_used`,
  `no_total_served`, `source_priority_used`, and others).
- **The shipped metadata is frozen from vintage 2026-12-14** and changes
  only at a release.

## What's New in 3.1.0

Some 3.1.0 fixes change results, so an unchanged call can return different
rows. The full list is in [CHANGELOG.md](https://github.com/unicef-drp/unicefData/blob/main/python/CHANGELOG.md).
R and Stata move to 3.1.0 with the same changes.

- **`raw=True` refuses a list of years, `circa`, `latest` and `mrv`.** It
  raises `InvalidRequestError` before any request, naming each option
  refused. A year or a range still applies.
- **`latest` and `mrv` keep each series**, as `circa` does: a country, an
  indicator and its value of every dimension present. `latest=True` with
  `sex="ALL"` now returns the latest year for each sex; it returned one sex.
- **An explicit `dataflow=` is tried first**, and with several indicators
  and no `dataflow=`, each indicator walks its own dataflows.
- **The shipped metadata is frozen from vintage 2026-12-10** and changes
  only at a release.

## What's New in 3.0.0

3.0.0 is a major version: an unchanged call can return different rows. A
selected code that is not served now gives an empty frame (it gave every row),
`_T` is the default for every dimension where it is served, and a selection
that matches nothing no longer raises `SDMXNotFoundError`. See "Breaking
changes" in [CHANGELOG.md](https://github.com/unicef-drp/unicefData/blob/main/python/CHANGELOG.md) for what to change. R and Stata move
to 3.0.0 with the same rule.

- **One selection rule for every disaggregation**, the same in R and Stata.
  `sex`, `age`, `wealth`/`wealth_quintile`, `residence`, `maternal_edu`,
  `education_level` and `disability` each take one code, several (a list, or
  one string split on `+`, spaces or commas; any case) or `"ALL"`:

  ```python
  unicefData("CME_MRY0T4", countries=["BGD"], wealth=["Q1", "Q5"])  # also "Q1+Q5", "q1, q5"
  unicefData("CME_MRY0T4", countries=["BGD"], wealth="ALL")         # Q1..Q5 and _T
  ```

  Codes not served are dropped with a warning listing the values served; if
  none is served the result is empty, marked
  `attrs["query_status"] = "filtered_to_empty"` (not "indicator not found").
- **The default is `_T` wherever it is served**, for every dimension,
  whatever the indicator metadata says. Where `_T` is not served, age takes
  the first of `Y0T4 Y0T14 Y0T17 Y15T49 ALLAGE`, disability `PD`, and any
  other dimension keeps every value.
- **You are told when a default left values out**, and which:

  ```
  Note: CME_MRY0T4 - defaults applied; other values are available:
    sex: _T (default); also F M
    wealth: _T (default); also Q1 Q2 Q3 Q4 Q5
    Select them with the option, e.g. sex="F", or "ALL" for every value.
  ```

- **The indicator's metadata is shown after a download**, as Stata shows it:
  the indicator, the dataflow that served it, name, description and number of
  observations, then the RDM reference metadata (definition, sector, SDG
  target, custodian, sources, and the first paragraph of why it matters,
  concepts, computation method and limitations) and links to the full record.
  `nometadata=True` keeps only the indicator, dataflow and observations;
  `fullmetadata=True` prints every paragraph; `rdm_metadata=False` drops the
  RDM part.
- **`format="wide_attributes"` works for indicators without age, residence
  or maternal education** (it returned 0 rows), and
  `attrs["retrieved_at"]` records when the data came back (UTC).
- **The error and edge paths match R and Stata.** An unknown country gives an
  empty frame marked `attrs["query_status"] = "country_not_found"`, with a
  warning (it raised "Indicator ... not found"); an indicator no dataflow
  serves still raises `SDMXNotFoundError`. `raw=True` applies `countries` and
  the selections you pass, and no default (it ignored both). Exact duplicate
  rows are dropped with a warning (`keep_duplicates=True` keeps them; they
  raised `ValueError`).
- **Country codes are checked against the shipped country and region
  lists.** An unknown code is requested anyway and named in a warning; if none is known
  and nothing comes back, `attrs["query_status"]` is `"country_unknown"`.
  Output columns and options in Python, R and Stata, side by side: "Output
  columns" in the [repository README](https://github.com/unicef-drp/unicefData/blob/main/README.md#output-columns).
- **The defaults note is a `DefaultsAppliedWarning`**, and `quiet=True`
  prints nothing:

  ```python
  import warnings
  from unicefdata import unicefData, DefaultsAppliedWarning

  df = unicefData("CME_MRY0T4", countries=["BGD"], quiet=True)   # silent
  warnings.simplefilter("ignore", DefaultsAppliedWarning)        # or just the note
  ```

## What's New in 2.11.0

- **Country aggregates, offline**: `list_aggregates(agency=, agg_type=)`,
  `aggregate_members("UNICEF_LAC")` and `country_aggregates("BRA")` read the
  shipped `_unicefdata_country_aggregates.yaml` (UNICEF DAPM's
  Country-and-Region-Metadata ETL: UNICEF reporting and programme regions,
  World Bank income levels and regions, WHO, UNSD M49 and SIDS / LDC / LLDC
  lists, 155 aggregates from 11 agencies). Same functions in R and Stata.
- **`add_metadata` is data-driven**: `region`, `income_group` and
  `continent` come from the store (embedded tables as fallback); new keys
  `reporting_region`, `programme_region`, `wb_region`, `who_region`, `sids`,
  `ldc`, `lldc`; every classification key also adds its `_code` companion
  (`region_code`, `income_group_code`, ...). The 12 Caribbean small states no
  longer map to `NaN`; Djibouti and Sudan move to Sub-Saharan Africa; 22
  income reclassifications.
- **`countries=` accepts aggregate codes** (`UNICEF_SSA`, `WB_LMI`, ...) and
  **`geo_type` tags every aggregate the warehouse serves**.
- **`sync_country_aggregates()`** / `python -m unicefdata.crm_client` refresh
  the store and mirror it into the R and Stata trees.

## What's New in 2.9.0

- **Indicator cards**: `get_indicator_card(code)` returns everything the package
  knows about one indicator — definition, numerator/denominator, method of
  computation, unit, sector and domain, SDG target, custodian, data sources,
  tags, related indicators, serving dataflows and the dimensions you can
  disaggregate by — assembled offline from the shipped metadata, so it costs no
  network call. `info(code)` prints it at your terminal's width; `full=True`
  adds the long-form narrative and the link URLs.
- **Card export**: `card_export(card, "card.yaml")` — or `card.json` — writes
  the card to a byte-reproducible document; the format follows the extension,
  `format=` overrides it. R and Stata emit the same document, field for field.
- **Reference-metadata search**: `search_indicators(query=, sdg=, sector=,
  custodian=, tag=, flags=, type=, dataflow=)`, composable, over the same
  738-indicator card store R and Stata search — so the three languages return
  identical cards, dimension code lists and result sets.
- **`info()` never dead-ends**: a code known to *either* upstream source now
  renders a card that states which half is missing, instead of raising. The
  unpublished `SP_*` indicators that published cards link to as *related* ship
  in a new `_unicefdata_rdm_reference_only.yaml`, so every link the package
  renders resolves offline.
- **`dataflow=` search filter**: `search_indicators(dataflow="CME")` filters on
  dataflow **membership** (an indicator belongs to several), AND-composing with
  every other filter.
- **Raw RDM record download**: `rdm_record(code, saving="rec.json")` — export
  path A, "what RDM says", live and verbatim. Distinct from
  `describe_indicator(code, save=...)`, which is path B, "what unicefData
  knows": the offline, normalised, vintage-stamped card.

## What's New in 2.4.2

- **Localization fix**: Added `Accept-Language: en` to all SDMX API requests —
  prevents occasional non-English indicator names returned by the UNICEF API
  when no locale is specified (fixes [#45](https://github.com/unicef-drp/unicefData/issues/45))

## What's New in 2.4.1

*The status is now set on every call, and `indicator_not_found` comes only with `diagnose`; an indicator no dataflow serves raises `SDMXNotFoundError`. The current list is in [Query Status Codes](https://github.com/unicef-drp/unicefData/blob/main/docs/QUERY_STATUS_CODES.md).*

- **`diagnose` parameter**: New opt-in `diagnose=True` for `unicefData()`. Default behavior restored to server-side year filtering (faster). Query status codes only populated when `diagnose=True`.
- Version alignment: v2.4.0 was tagged before R/Stata `diagnose` landed.

## What's New in 2.4.0

- **Query status codes**: Empty results now tell you *why* via `df.attrs["query_status"]`:
  - `year_not_found` — country has data, but not for the requested year (gap in time series)
  - `year_beyond_range` — requested year is before the earliest or after the latest data point
  - `country_not_found` — indicator exists but not for this country (includes `available_countries`)
  - `indicator_not_found` — indicator doesn't exist in any dataflow
- **Client-side year filtering**: Fixes 6 survey-based indicators (NUTRITION, MNCH, EDUCATION) that failed with year filters due to an SDMX API quirk
- **Smarter fallback logic**: No longer wastes API calls trying non-existent fallback dataflows when data simply doesn't exist for the requested country/year

```python
df = unicefData("MNCH_CSEC", countries=["BRA"], year=2020, diagnose=True)
# len(df) == 0
print(df.attrs["query_status"])     # "year_beyond_range"
print(df.attrs["available_years"])  # [2000, 2001, ..., 2019]
print(df.attrs["nearest_year"])     # 2019
```

## What's New in 2.2.2

- **`UNICEFSDMXClient` dataflow resolution fixed**: `fetch_indicator()` now auto-detects the correct dataflow from metadata instead of always defaulting to `GLOBAL_DATAFLOW`, consistent with `unicefData()`

## What's New in 2.2.1

- **Bundled metadata paths corrected**: Startup warnings about missing fallback sequences and indicators metadata are resolved
- **Codelists filename fixed**: `MetadataManager` now correctly loads `_unicefdata_codelists.yaml`
- **Category lookup fixed**: `list_categories()` and `search_indicators(category=...)` now return correct results instead of all `UNKNOWN`

See [CHANGELOG.md](https://github.com/unicef-drp/unicefData/blob/main/python/CHANGELOG.md) for complete details.

## What's New in 2.2.0

- **328+ automated tests** across 11 test families with deterministic fixtures
- **Full CI matrix**: Python 3.9–3.12 on Ubuntu / macOS / Windows
- **Bug fixes**: Sex filter for full-dataflow, None indicator handling, retry logic
- **Input validation**: Filters empty/whitespace indicators with helpful error messages

---

## Examples

Eleven worked examples (00 to 10), the same in R, Python and Stata (the same calls, indicators, countries and years), each rendered as a page with its code and output: [the Python examples](https://github.com/unicef-drp/unicefData/tree/main/python/examples) and [all three languages side by side](https://github.com/unicef-drp/unicefData#examples).

---

## Quick Start

### Search for Indicators

```python
from unicefdata import search_indicators, list_categories

# List all categories
list_categories()
```

```
==================================================
  Available Indicator Categories
==================================================

  CATEGORY                       COUNT
--------------------------------------------------
  NUTRITION                        112
  CAUSE_OF_DEATH                    83
  CHILD_RELATED_SDG                 77
  WASH_HOUSEHOLDS                   64
  EDUCATION_UIS_SDG                 62
  PT                                52
  GLOBAL_DATAFLOW                   50
  CHLD_PVTY                         43
  CME                               39
  HIV_AIDS                          38
  MNCH                              38
  DM                                31
  MG                                26
  IMMUNISATION                      18
  GENDER                            16
  ECON                              13
  FUNCTIONAL_DIFF                   12
  SOC_PROTECTION                    10
  ECD                                8
--------------------------------------------------
  TOTAL                            792

  Use search_indicators(category='CATEGORY_NAME') to see indicators
```

```python
# Search by keyword
search_indicators("mortality")
```

```
====================================================================================================
  UNICEF Indicators matching 'mortality'
====================================================================================================

  Found 24 indicator(s)
----------------------------------------------------------------------------------------------------
  CODE                  CATEGORY           NAME                                 DESCRIPTION
----------------------------------------------------------------------------------------------------
  CME_MRM0              CME                Neonatal mortality rate              Probability of d..
  CME_MRY0              CME                Infant mortality rate                Probability of d..
  CME_MRY0T4            CME                Under-five mortality rate            Probability of d..
  CME_MRY5T14           CME                Mortality rate (children aged 5 t..  Probability of d..
  MNCH_MMR              MNCH               Maternal mortality ratio (number ..  Maternal mortali..
  ...
----------------------------------------------------------------------------------------------------
  Usage tips:
  - unicefData(indicator='CODE') to fetch data for an indicator
  - search_indicators(category='CME') to browse by category
```

```python
# Search within a category
search_indicators(category="CME")
search_indicators("rate", category="CME")
```

---

### Download Data

```python
from unicefdata import unicefData

# Fetch under-5 mortality rate (dataflow auto-detected)
df = unicefData(
    indicator="CME_MRY0T4",
    countries=["ALB", "USA", "BRA"],
    year="2015:2023"   # range, single year, or list
)

print(df.shape)
print(df[["iso3", "country", "period", "indicator", "value"]].to_string(index=False))
```

```
(27, 21)

iso3       country  period  indicator      value
 ALB       Albania  2015.0 CME_MRY0T4   9.586263
 ALB       Albania  2016.0 CME_MRY0T4   9.400753
 ALB       Albania  2017.0 CME_MRY0T4   9.336307
 ALB       Albania  2018.0 CME_MRY0T4   9.344314
 ALB       Albania  2019.0 CME_MRY0T4   9.386670
 ALB       Albania  2020.0 CME_MRY0T4   9.435272
 ALB       Albania  2021.0 CME_MRY0T4   9.456832
 ALB       Albania  2022.0 CME_MRY0T4   9.436385
 ALB       Albania  2023.0 CME_MRY0T4   9.357239
 BRA        Brazil  2015.0 CME_MRY0T4  15.963330
 BRA        Brazil  2016.0 CME_MRY0T4  16.771457
 ...
 USA United States  2023.0 CME_MRY0T4   6.482592
```

```python
# Summary statistics
print(df["value"].describe().round(2))
```

```
count    27.00
mean     10.40
std       3.70
min       6.46
25%       6.64
50%       9.40
75%      14.66
max      16.77
Name: value, dtype: float64
```

```python
# Cross-country pivot table (countries × years)
print(df.groupby(["iso3", "period"])["value"].first().unstack().round(1))
```

```
period  2015.0  2016.0  2017.0  2018.0  2019.0  2020.0  2021.0  2022.0  2023.0
iso3
ALB        9.6     9.4     9.3     9.3     9.4     9.4     9.5     9.4     9.4
BRA       16.0    16.8    15.4    15.2    15.0    14.9    14.7    14.6    14.4
USA        6.8     6.7     6.6     6.5     6.5     6.5     6.5     6.5     6.5
```

---

### View Dataflow Schema

```python
from unicefdata import dataflow_schema, print_dataflow_schema

print_dataflow_schema(dataflow_schema("CME"))
```

```
----------------------------------------------------------------------
Dataflow Schema: CME
----------------------------------------------------------------------

Name: Child Mortality
Version: 1.0
Agency: UNICEF

Dimensions (4):
  REF_AREA
  INDICATOR
  SEX
  WEALTH_QUINTILE

Attributes (7):
  DATA_SOURCE
  COUNTRY_NOTES
  REF_PERIOD
  UNIT_MEASURE
  LOWER_BOUND
  UPPER_BOUND
  OBS_STATUS
----------------------------------------------------------------------
```

---

## Post-Production Options

### Output Formats

```python
# Long format (default) — one row per country × year
df = unicefData(indicator="CME_MRY0T4", countries=["ALB", "USA", "BRA"],
                year="2020:2022", format="long")
print(df[["iso3", "country", "period", "value"]].to_string(index=False))
```

```
iso3       country  period      value
 ALB       Albania  2020.0   9.435272
 ALB       Albania  2021.0   9.456832
 ALB       Albania  2022.0   9.436385
 BRA        Brazil  2020.0  14.873612
 BRA        Brazil  2021.0  14.723535
 BRA        Brazil  2022.0  14.588250
 USA United States  2020.0   6.469871
 USA United States  2021.0   6.464968
 USA United States  2022.0   6.473319
```

```python
# Wide format — years as columns
df = unicefData(indicator="CME_MRY0T4", countries=["ALB", "USA", "BRA"],
                year="2020:2022", format="wide")
print(df[["iso3", "country", 2020.0, 2021.0, 2022.0]].to_string(index=False))
```

```
iso3       country    2020.0    2021.0    2022.0
 ALB       Albania  9.435272  9.456832  9.436385
 BRA        Brazil 14.873612 14.723535 14.588250
 USA United States  6.469871  6.464968  6.473319
```

```python
# Wide indicators — indicators as columns
df = unicefData(
    indicator=["CME_MRY0T4", "CME_MRM0"],
    countries=["ALB", "USA", "BRA"],
    year="2020:2022",
    format="wide_indicators"
)
print(df[["iso3", "country", "period", "CME_MRY0T4", "CME_MRM0"]].to_string(index=False))
```

```
iso3       country  period  CME_MRY0T4  CME_MRM0
 ALB       Albania  2020.0    9.435272  7.185830
 ALB       Albania  2021.0    9.456832  7.125219
 ALB       Albania  2022.0    9.436385  6.998704
 BRA        Brazil  2020.0   14.873612  9.163120
 BRA        Brazil  2021.0   14.723535  8.893245
 BRA        Brazil  2022.0   14.588250  8.281859
 USA United States  2020.0    6.469871  3.642096
 USA United States  2021.0    6.464968  3.520667
 USA United States  2022.0    6.473319  3.477007
```

The rules every wide format follows:

- `geo_type` comes right after `country`.
- A dimension with more than one value in the result stays an id column, so no observations are merged into one cell.
- Where two sources share a cell, the row splits by source, and `data_source` becomes an id column after the dimensions.
- Any other two rows for one cell raise `InvalidRequestError`, naming the cells; `format="long"` returns them.
- An empty result keeps the format's id columns.

```python
# Wide dimensions — the codes of the pivot dimension(s) as columns
df = unicefData(indicator="CME_MRY0T4", countries=["ALB", "USA", "BRA"],
                year="2020:2022", sex="ALL",
                format="wide_dimensions", pivot="sex")
# Columns: iso3, country, geo_type, period, indicator, the other dimensions
# (here wealth_quintile), then value_F, value_M, value__T. With several pivot
# dimensions the column is their codes joined by "_". The former name
# format="wide_attributes" is an alias.
```

---

### Latest Value Per Country

```python
df = unicefData(
    indicator="CME_MRY0T4",
    countries=["ALB", "BRA", "DEU", "IND", "USA"],
    latest=True
)
print(df[["iso3", "country", "period", "value"]].to_string(index=False))
```

```
iso3       country  period      value
 ALB       Albania  2024.0   9.227080
 BRA        Brazil  2024.0  14.216972
 DEU       Germany  2024.0   3.711222
 IND         India  2024.0  26.579900
 USA United States  2024.0   6.472463
```

---

### Most Recent Values (MRV)

```python
df = unicefData(indicator="CME_MRY0T4", countries=["ALB", "USA", "BRA"], mrv=3)
print(df[["iso3", "country", "period", "value"]].sort_values(["iso3", "period"]).to_string(index=False))
```

```
iso3       country  period      value
 ALB       Albania  2022.0   9.436385
 ALB       Albania  2023.0   9.357239
 ALB       Albania  2024.0   9.227080
 BRA        Brazil  2022.0  14.588250
 BRA        Brazil  2023.0  14.424723
 BRA        Brazil  2024.0  14.216972
 USA United States  2022.0   6.473319
 USA United States  2023.0   6.482592
 USA United States  2024.0   6.472463
```

---

### Circa (Nearest Year)

For each series (a country and its sex, age, wealth, ... values) the observation nearest the year; every year is requested, a tie goes to the earlier year, and rows with no value are skipped. Every row of the nearest period is kept, so two sources in that year both come back, with the `no_total_served` warning; in a calendar year, a row with `data_source_priority` 1 is taken over 0 (`source_priority_used`). Where the period returned is not the year asked for, the `circa_year_used` warning names it. `circa` needs `year`. The same rule in Python, R and Stata: see [circa: the nearest year](https://github.com/unicef-drp/unicefData/blob/main/README.md#circa-the-nearest-year).

```python
# Returns the closest available observation to the target year
df = unicefData(
    indicator="CME_MRY0T4",
    countries=["ALB", "USA", "BRA"],
    year=2015,
    circa=True
)
print(df[["iso3", "country", "period", "value"]].to_string(index=False))
```

```
iso3       country  period     value
 ALB       Albania  2015.0  9.586263
 BRA        Brazil  2015.0 15.963330
 USA United States  2015.0  6.752855
```

---

### Add Metadata

```python
df = unicefData(
    indicator="CME_MRY0T4",
    countries=["ALB", "BRA", "IND", "NGA", "USA"],
    latest=True,
    add_metadata=["region", "income_group"]
)
print(df[["iso3", "country", "period", "value", "region", "income_group"]].to_string(index=False))
```

```
iso3       country  period      value                      region        income_group
 ALB       Albania  2024.0   9.227080     Europe and Central Asia Upper middle income
 BRA        Brazil  2024.0  14.216972 Latin America and Caribbean Upper middle income
 IND         India  2024.0  26.579900                  South Asia Lower middle income
 NGA       Nigeria  2024.0 115.649434          Sub-Saharan Africa Lower middle income
 USA United States  2024.0   6.472463               North America         High income
```

```python
# Frequency table by income group
print(df.groupby("income_group")["value"].agg(["count", "mean", "min", "max"]).round(2))
```

```
                    count    mean     min      max
income_group
High income             1    6.47    6.47     6.47
Lower middle income     2   71.11   26.58   115.65
Upper middle income     2   11.72    9.23    14.22
```

All country-level keys come offline from the shipped country-aggregates store
(see the next section) and are missing on aggregate rows. Every classification
key adds two columns, the label and its `_code` companion:

| Key | Columns | Source |
|-----|---------|--------|
| `region` (or `reporting_region`, which gives the same values as `reporting_region`, `reporting_region_code`) | `region`, `region_code` - UNICEF reporting region, top level (EAP, ECA, LAC, MENA, NA, SA, SSA) | UNICEF SDMX hierarchy via the ETL |
| `programme_region` | `programme_region`, `programme_region_code` - UNICEF regional office (EAPRO, ECARO, ESARO, LACRO, MENARO, ROSA, WCARO) | same |
| `income_group` | `income_group`, `income_group_code` - World Bank income level, current classification | World Bank via the ETL |
| `continent` | `continent` - six continents recomposed from UNSD M49 regions (no single code) | UNSD via the ETL |
| `wb_region`, `who_region` | label + `_code` - World Bank region, WHO region | same |
| `sids`, `ldc`, `lldc` | `True`/`False` UNSD list flags | UNSD via the ETL |

### Country Aggregates (offline)

```python
from unicefdata import list_aggregates, aggregate_members, country_aggregates

aggregate_members("UNICEF_LAC")           # ['AIA', 'ARG', 'ATG', ..., 'VGB']  (37)
country_aggregates("BRA")                 # one row per membership: UNICEF_LAC, UNICEF_LACRO, WB_UMI, WHO_AMRO, ...
list_aggregates(agency="UNICEF", agg_type="UNICEF_REP_REG_GLOBAL")
                                          # code, agency, type, type_name, name, label, parent, n_members
```

Hierarchy roots (`UNICEF_REPORTING_REGIONS`, `UNICEF_PROGRAMME_REGIONS`) are
dropped at sync time; nesting is exposed as `parent` (`UNICEF_ESA` inside
`UNICEF_SSA`). The warehouse publishes regional *values* under these codes, so
they are valid in `countries=`:

```python
df = unicefData(indicator="CME_MRY0T4", countries=["UNICEF_SSA", "UNICEF_WCA", "BRA"], year=2023)
df[["iso3", "geo_type", "value"]]         # the regional rows carry geo_type == 1
```

Refresh the store (and mirror it into the R and Stata trees) with
`python -m unicefdata.crm_client`; `--report` prints how it differs from the
embedded tables.

---

### Metadata Enrichment (RDM)

Indicator reference metadata from UNICEF's [Reference Data Manager](https://rdmapi.unicef.org)
ships with the package and is resolved offline — no extra API calls at query time.

**On by default:** every successful fetch attaches the RDM reference record for
each queried indicator as `df.attrs["rdm_metadata"]` — a dict keyed by
indicator code with (when available) `definition`, `sector`, `domain`,
`custodian`, `data_sources`, `sdg_target`, the classification flags/keys
`is_sdg`, `sp_indicator`, `is_countdown2030`, and `is_unicef_custodian`, plus
the long-form `rationale`, `concepts`, `computation_method`, and
`limitations` texts. The long-form values keep paragraph boundaries as `"\n\n"`
separators. Pass `rdm_metadata=False` to opt out:

```python
df = unicefData(indicator="CME_MRY0T4", countries=["BRA"], latest=True)
df.attrs["rdm_metadata"]["CME_MRY0T4"]["sector"]   # 'Child mortality'
df.attrs["rdm_metadata"]["CME_MRY0T4"]["limitations"].split("\n\n")[0]  # first paragraph

df = unicefData(indicator="CME_MRY0T4", countries=["BRA"], rdm_metadata=False)
"rdm_metadata" in df.attrs                          # False
```

Indicators without an RDM record simply do not appear in the dict, and an
empty result has no `rdm_metadata` (it still carries `query_status`,
`message`, `retrieved_at` and any warnings) — never an error. Note that pandas `attrs` are
experimental and may not survive every DataFrame operation (`concat`/`merge`
can drop them); `describe_indicator()` re-derives the record at any time.

**Metadata columns stay opt-in** via `add_metadata=`:

```python
df = unicefData(
    indicator="CME_MRY0T4",
    countries=["BRA"],
    latest=True,
    add_metadata="rdm",  # = ["definition", "sector", "domain", "custodian", "data_sources"]
)
print(df[["iso3", "period", "value", "sector", "definition"]].to_string(index=False))

# Individual options combine with the existing ones;
# "sdg" adds a boolean is_sdg column
df = unicefData(
    indicator="CME_MRY0T4",
    countries=["BRA"],
    latest=True,
    add_metadata=["region", "definition", "sdg"],
)

# Full record including long-form texts (rationale, limitations, computation method)
from unicefdata import describe_indicator
info = describe_indicator("CME_MRY0T4")   # prints the record, returns it as a dict
info = describe_indicator("CME_MRY0T4", verbose=False)   # the dict only
print(info["definition"])
print(info["rationale"])
```

Indicators without an RDM record (about a third of the registry, 265 of 821, e.g. `COD_*`
cause-of-death series) get `NaN` in the enrichment columns, and
`describe_indicator()` returns a dict with a `message` key instead of failing.

---

### Indicator Cards: `get_indicator_card()`, `info()`, search and export

Everything the package knows about an indicator is assembled **offline** into
one *card* — the same field set in Python, R and Stata, so a card built here
equals the card built there:

```python
from unicefdata import get_indicator_card

card = get_indicator_card("CME_MRY0T4")
card["identity"]["name"]                     # 'Under-five mortality rate'
card["classification"]["sdg_target"]         # '3.2.1'
card["long_form"]["limitations"].split("\n\n")[0]   # first paragraph
card["dims"][0]                              # {'dimension': 'SEX', 'codes': [...]}
card["provenance"]["citation"]               # one-line citation with the vintage
```

| Section | Keys |
|---------|------|
| *(top level)* | `code`, `found` (always); `message` when unknown or without an RDM record |
| `identity` | `code`, `name`, `category`, `dataflows` (list), `found`, `has_rdm`, `has_details`, `has_sdmx` |
| `reference` | `definition`, `numerator`, `denominator`, `additional_details`, `aggregation_method`, `aggregation_population` |
| `long_form` | `rationale`, `concepts`, `computation_method`, `limitations`, `sdg_progress_methodology` (paragraphs kept as `"\n\n"`) |
| `taxonomy` | `sector`, `domain`, `subdomain`, `indicator_type`, `custodian`, `co_custodians`, `data_sources`, `tags` (last three are lists) |
| `classification` | `sdg_target`, `sp_indicator`, `is_sdg`, `is_sowc`, `is_covid`, `is_emergency`, `is_countdown2030`, `is_unicef_custodian` |
| `related` | list of `{code, name}` |
| `dims` | list of `{dimension, codes, names}` |
| `links` | `urn`, `api_query`, `rdm_record` |
| `provenance` | `rdm_id`, `rdm_published`, `metadata_vintage`, `source`, `retrieved`, `citation` |

Keys with no value are omitted; unknown codes return
`{"code": ..., "found": False, "message": ...}` — the accessor never raises.
`describe_indicator()` is the flat view over the same card and keeps its
historical keys.

**`info()` prints the card** (the layout Stata's `unicefdata, info()` renders,
at the terminal's width, or 78 columns when there is none) and returns the card dict:

```python
from unicefdata import info

card = info("CME_MRY0T4")               # first paragraph of each long section
card = info("CME_MRY0T4", full=True)    # every paragraph (and the link URLs)
card = info("CME_MRY0T4", quiet=True)   # no printing, just the card
card = info("CME_MRY0T4", width=110)    # default: the terminal's own width
```

```
------------------------------------------------------------------------------
 CME_MRY0T4 — Under-five mortality rate                              SDG 3.2.1
------------------------------------------------------------------------------
 Definition   Probability of dying between birth and exactly 5 years of age,
              expressed per 1,000 live births
 Sector       Child mortality · Type: Impact
 Flags        SDG x   SOWC -   COVID -   Emergency -
 Dataflow     CME, GLOBAL_DATAFLOW
 Disaggreg.   SEX (F M _T) · WEALTH_QUINTILE (Q1 Q2 Q3 Q4 Q5 _T)
 Related (26) SP_NUM_CEF · MNCH_ANC4 · MNCH_SAB · MNCH_PNCNB · +22 more
 Links        methodology & limitations · RDM record · API query
------------------------------------------------------------------------------
 Indicator details                                        full text: full=True
------------------------------------------------------------------------------
 Why it matters
              Mortality rates among young children are a key output indicator
              for child health and well-being, and, more broadly, for ...
 Concepts
              The under-five mortality rate as defined here is, strictly
              speaking, not a rate (i.e. the number of deaths divided by ...
 Computation method            (paragraph 1 of 5)
              The UN Inter-agency Group for Child Mortality Estimation (UN
              IGME) estimates are derived from national data from ...
 Limitations                   (paragraph 1 of 2)
              The UN IGME estimates are derived based on national data.
              Countries often use a single source as their official ...
------------------------------------------------------------------------------
 Fetch: unicefData(indicator="CME_MRY0T4")
------------------------------------------------------------------------------
```

Layout notes (identical in Python, R and Stata):

* **one gutter** — labels at column 2, every value *and* every narrative body
  at column 15;
* **one width** — the card is drawn at the terminal's width (clamped to
  40...255), exactly as the Stata card tracks `c(linesize)`; pass `width=` to
  fix it. **No rendered line ever exceeds it**, which is why the `Links` row
  carries labels rather than URLs: a printed API query is 102 characters and
  used to punch straight through the rule. `full=True` lists the URLs
  underneath, on the gutter;
* **facts first** — `Disaggreg.`, `Related` and `Links` sit in the facts block,
  so the `Indicator details` tail is uninterrupted prose;
* `Related (N)` counts **distinct** codes (RDM repeats some), shows the first
  four and tallies the rest as `+K more`;
* `full=True` is named once, in the `Indicator details` header; the per-section
  annotation is just `(paragraph 1 of N)` and appears only when `N > 1`;
* an indicator with no long-form record (739 of the 821 registry codes — only
  82 carry any of the four narrative sections) simply ends after the facts
  rule — no empty `Indicator details` header.

**Search runs over the card store**, offline. `search_indicators()` still prints
its table and now also returns a DataFrame (`code`, `name`, `sector`,
`indicator_type`, `sdg_target`, `match`), where `match` names the field the free
text hit:

```python
from unicefdata import search_indicators

search_indicators("life table", quiet=True)     # matches CME_MRY0T4 via concepts
search_indicators(type="Impact", sdg="3.2")     # filters AND-compose
search_indicators(flags=["sowc", "emergency"])  # flags OR within the list
search_indicators(sector="child mortality", custodian="UNICEF", tag="mortality")
search_indicators("stunting", fields=["definition", "limitations"])
search_indicators(dataflow="CME")               # dataflow MEMBERSHIP
search_indicators(dataflow="CME", sdg="3")      # AND-composed with the rest
```

`dataflow=` matches an indicator's **dataflow membership**, exactly on the
dataflow id and case-insensitively: `CME_MRY0T4` is carried by both `CME` and
`GLOBAL_DATAFLOW`, so either finds it. It is deliberately *not* `category=`,
which is the single organisational label the package assigns a code. Whole ids
only — `dataflow="CME"` never matches `CME_DF_2021_WQ`.

**`sdg=` addresses three digit levels with one option** — goal, target and
indicator — because it is a prefix match that stops on a target boundary:

| Call | Level | Matches |
|---|---|---|
| `search_indicators(sdg="3")` | goal | every Goal-3 target |
| `search_indicators(sdg="3.2")` | target | `3.2.1` and `3.2.2` |
| `search_indicators(sdg="3.2.1")` | indicator | that one target |
| `search_indicators(sdg="2.2.2a")` | lettered target | its own level only — `sdg="2.2.2"` is a *different* target and does not reach it |

The boundary rule is what keeps `sdg="1"` inside Goal 1 instead of sweeping up
`16.2.1`. Pass `limit=0` for a complete count: `limit` defaults to 50 and
truncates the returned frame.

Free text searches `code`, `name`, `definition`, `rationale`, `concepts`,
`computation_method`, `limitations` and `tags` (restrict with `fields=`).
`sdg=` is a prefix match that stops at a **target boundary** — the character
after the prefix must be a `.` or the end of the target, so `sdg="3.2"` →
`3.2.1` + `3.2.2`, `sdg="3"` → all of Goal 3, and `sdg="1"` never reaches
`16.2.1`. `flags=` accepts names with or without the `is_` prefix; a `flags=`
value that names no known flag matches **nothing** and the unrecognised names
are printed and returned on `result.attrs['flags_unknown']`. `limit=0`
(or `None`) means no cap.

Two rules hold for **every** filter, in all three languages. First, a
**supplied** filter that normalises to nothing — `sector="   "`, `type="  "`,
`sdg="."`, `flags=["nonsense"]` — matches **zero** rows: a filter is never
silently dropped, and never degrades into "substring of the empty string",
which returned the whole store. Only an absent value (`None`, `""`, `[]`, a
list of empty strings) is "no filter", and an empty element never disarms a
list filter: `flags=["", "sowc"]` filters on `sowc`. Second, all matching is
case-insensitive but every code comes back in the store's **own spelling** —
the registry has mixed-case keys (`TRGT_2030_PV_CHLD_AllPOP_NATPOVL`), and
`get_indicator_card("trgt_2030_pv_chld_allpop_natpovl")['code']` returns that
spelling — so the three languages agree on the result *strings*, not just on
the rows.

**Cross-language parity — precisely.** The searched universe is the shipped
card store (`_unicefdata_indicators.yaml`), byte-identical in the Python, R and
Stata trees, and the filter semantics are the same in all three, so the **set
of matching codes is identical** for the same query in `search_indicators()`,
R `unicefSearch()` and Stata `unicefdata search`. Every hit therefore has a
card that resolves (`get_indicator_card(code)['found'] is True`); codes that
exist only in the wider SDMX codelist (the `HAZARD` / `CLIMATE_*` hazard-layer
family) are deliberately out of reach. What is *not* identical: the return
type and printing (DataFrame + printed table here, tibble in R, SMCL table +
`r()` in Stata) and the result *order* (here: category then code; R: code;
Stata: registry-file order).

**Export a card as a standalone YAML** — the full card, real paragraphs, with a
provenance header (`generated_by`, `content_type`, `code`, `metadata_vintage`,
`rdm_record`, `api_query`, and `generated_at` only when you pass one, so exports
stay reproducible):

```python
describe_indicator("CME_MRY0T4", save="CME_MRY0T4.yaml")

# or straight from a card
from unicefdata import card_to_yaml, get_indicator_card
card_to_yaml(get_indicator_card("CME_MRY0T4"), "CME_MRY0T4.yaml",
             generated_at="2026-08-17T00:00:00Z")
```

Exporting an **unknown** code raises `KeyError` and writes nothing — the same
contract in the three languages (R `stop()`s, Stata exits 111), because a
`found: false` document is not a card. `get_indicator_card()` and
`describe_indicator()` without `save=` still degrade gracefully and return a
`message` instead of raising.

#### Two export paths — do not conflate them

"Export" covers two different artifacts. They answer different questions and
have different dependency profiles:

| | **A — what RDM says** | **B — what unicefData knows** |
|---|---|---|
| Call | `rdm_record(code, saving="rec.json")` | `describe_indicator(code, save="card.yaml")` |
| Content | the record RDM *serves*, verbatim — every attribute, all nested objects, unnormalised | the assembled **card**: normalised, identical field names in Python/R/Stata, paragraphs preserved, provenance block |
| Network | **required** (live) | none (offline, from the shipped store) |
| Use it for | audit and provenance: diff against upstream, hand the raw record to a partner | reproducible analysis: vintage-stamped, cross-language identical, the factsheet's input |
| Stata | `unicefdata rdmrecord, indicator(CODE) saving(f.json)` | `unicefdata describe, indicator(CODE) saving(f.yaml)` |
| R | `unicefRdmRecord(code, file = "rec.json")` | `unicefDescribe(code, file = "card.yaml")` |

```python
from unicefdata import rdm_record

record = rdm_record("CME_MRY0T4")                       # returns the dict
rdm_record("CME_MRY0T4", saving="CME_MRY0T4.json")      # verbatim JSON
rdm_record("CME_MRY0T4", saving="CME_MRY0T4.yaml")      # converted locally
```

JSON is written **byte-for-byte as the API served it** — nothing is
re-serialised, so the file is diffable against upstream. YAML is produced by
converting that JSON *locally* (the API has no YAML representation) with
**single-line scalars only**, so Stata's line-oriented Mata YAML reader can
consume the same output. `replace=True` overwrites an existing file; `format=`
overrides what the extension implies. The code route also resolves indicators
that are **unpublished** in RDM, so reference-only codes work too.

#### `info()` never dead-ends

A code known to *either* upstream source renders a card, and the card states in
plain words which half is missing:

* **in the registry, no RDM record** (about a third of it, e.g. the `COD_*`
  cause-of-death series) — the SDMX card plus "No RDM reference metadata for
  this indicator";
* **in RDM only, no SDMX data** (`identity.has_sdmx is False`; the `SP_*`
  Strategic-Plan codes, which are unpublished in RDM) — what RDM knows plus "No
  SDMX data available … reference metadata only", and **no fetch hint**,
  because there is nothing to fetch;
* **in neither** — `found: False` and the search hint, as before.

The middle case is the root fix for a shipped bug: `describe` rendered
`SP_QLTY_MNHC` and `SP_POLIO_TRANS` as clickable related indicators, and
clicking one raised an error, because those codes reach neither the SDMX
codelist nor the RDM sync's fetched set. They now ship in
`_unicefdata_rdm_reference_only.yaml` flagged `has_sdmx: false`. Search keeps
the registry as its universe, so reference-only codes are **excluded from
search results by default**.

---

### Combining Options

```python
df = unicefData(
    indicator=["CME_MRY0T4", "CME_MRM0"],
    countries=["ALB", "BRA", "IND", "NGA", "USA"],
    format="wide_indicators",
    latest=True,
    add_metadata=["region", "income_group"],
    dropna=True
)
print(df[["iso3", "country", "CME_MRY0T4", "CME_MRM0", "region", "income_group"]].to_string(index=False))
```

```
iso3       country  CME_MRY0T4  CME_MRM0                      region        income_group
 ALB       Albania    9.227080  6.735194     Europe and Central Asia Upper middle income
 BRA        Brazil   14.216972  7.124973 Latin America and Caribbean Upper middle income
 IND         India   26.579900 16.659252                  South Asia Lower middle income
 NGA       Nigeria  115.649434 39.045723          Sub-Saharan Africa Lower middle income
 USA United States    6.472463  3.652385               North America         High income
```

---

## Visualizations

The following examples use [matplotlib](https://matplotlib.org/), which is not a required dependency but is commonly available. Install with `pip install matplotlib` if needed.

### Time-Series Line Chart

```python
import matplotlib.pyplot as plt
from unicefdata import unicefData

df = unicefData(
    indicator="CME_MRY0T4",
    countries=["ALB", "BRA", "DEU", "IND", "NGA", "USA"],
    year="2000:2024"
)

country_colors = {
    "ALB": "#4CAF50", "BRA": "#FF9800", "DEU": "#2196F3",
    "IND": "#9C27B0", "NGA": "#F44336", "USA": "#00BCD4"
}

fig, ax = plt.subplots(figsize=(10, 5))
for iso3, grp in df.groupby("iso3"):
    grp_sorted = grp.sort_values("period")
    ax.plot(grp_sorted["period"], grp_sorted["value"],
            marker="o", markersize=3,
            color=country_colors.get(iso3, "#999"),
            label=grp_sorted["country"].iloc[0])

ax.set_title("Under-5 Mortality Rate (CME_MRY0T4), 2000–2024", fontweight="bold")
ax.set_xlabel("Year")
ax.set_ylabel("Deaths per 1,000 live births")
ax.legend(loc="upper right", fontsize=9)
ax.grid(True, alpha=0.3)
plt.tight_layout()
plt.show()
```

![Time-series line chart: under-5 mortality rate 2000–2024](https://raw.githubusercontent.com/unicef-drp/unicefData/main/python/examples/fig01_timeseries.png)

### Cross-Country Bar Chart (Latest Values)

```python
import matplotlib.pyplot as plt
from matplotlib.patches import Patch
from unicefdata import unicefData

df = unicefData(
    indicator="CME_MRY0T4",
    countries=["ALB", "BRA", "CHN", "DEU", "ETH", "IND", "MEX", "NGA", "USA", "ZAF"],
    latest=True,
    add_metadata=["income_group"]
)
df_sorted = df.sort_values("value", ascending=True)

income_colors = {
    "High income":          "#2196F3",
    "Upper middle income":  "#4CAF50",
    "Lower middle income":  "#FF9800",
    "Low income":           "#F44336"
}

fig, ax = plt.subplots(figsize=(9, 5))
bars = ax.barh(
    df_sorted["country"],
    df_sorted["value"],
    color=[income_colors.get(ig, "#999") for ig in df_sorted["income_group"]]
)
ax.bar_label(bars, fmt="%.1f", padding=4, fontsize=9)
handles = [Patch(color=c, label=l) for l, c in income_colors.items()
           if l in df_sorted["income_group"].values]
ax.legend(handles=handles, title="Income group", fontsize=8)
ax.set_title("Under-5 Mortality Rate — Latest Available Year", fontweight="bold")
ax.set_xlabel("Deaths per 1,000 live births")
ax.grid(axis="x", alpha=0.3)
plt.tight_layout()
plt.show()
```

![Bar chart: under-5 mortality rate by country, coloured by income group](https://raw.githubusercontent.com/unicef-drp/unicefData/main/python/examples/fig02_barchart.png)

### Scatter Plot: Two Indicators by Country

```python
import numpy as np
import matplotlib.pyplot as plt
from unicefdata import unicefData

df = unicefData(
    indicator=["CME_MRY0T4", "CME_MRM0"],
    format="wide_indicators",
    latest=True,
    add_metadata=["income_group"],
    dropna=True
)

income_colors = {
    "High income":          "#2196F3",
    "Upper middle income":  "#4CAF50",
    "Lower middle income":  "#FF9800",
    "Low income":           "#F44336"
}

fig, ax = plt.subplots(figsize=(8, 6))
for ig, grp in df.groupby("income_group"):
    ax.scatter(grp["CME_MRM0"], grp["CME_MRY0T4"],
               color=income_colors.get(ig, "#999"), label=ig, alpha=0.7, s=50)

x, y = df["CME_MRM0"].values, df["CME_MRY0T4"].values
m, b = np.polyfit(x, y, 1)
xline = np.linspace(x.min(), x.max(), 100)
ax.plot(xline, m * xline + b, color="#333", linewidth=1.2, linestyle="--", alpha=0.6, label="Trend")

ax.set_xlabel("Neonatal Mortality Rate (CME_MRM0)")
ax.set_ylabel("Under-5 Mortality Rate (CME_MRY0T4)")
ax.set_title("Neonatal vs Under-5 Mortality — All Countries, Latest Values", fontweight="bold")
ax.legend(title="Income group", fontsize=8)
ax.grid(True, alpha=0.3)
plt.tight_layout()
plt.show()
```

![Scatter plot: neonatal vs under-5 mortality, all countries, coloured by income group](https://raw.githubusercontent.com/unicef-drp/unicefData/main/python/examples/fig03_scatter.png)

---

## Advanced: UNICEFSDMXClient

For lower-level access, use `UNICEFSDMXClient` directly.

```python
from unicefdata import UNICEFSDMXClient

client = UNICEFSDMXClient()

# Fetch a single indicator
df = client.fetch_indicator(
    "CME_MRY0T4",
    countries=["ALB", "USA"],
    start_year=2020,
    end_year=2023
)
print(df[["iso3", "country", "period", "indicator", "value"]].to_string(index=False))
```

```
iso3       country  period  indicator     value
 ALB       Albania  2020.0 CME_MRY0T4  9.435272
 ALB       Albania  2021.0 CME_MRY0T4  9.456832
 ALB       Albania  2022.0 CME_MRY0T4  9.436385
 ALB       Albania  2023.0 CME_MRY0T4  9.357239
 USA United States  2020.0 CME_MRY0T4  6.469871
 USA United States  2021.0 CME_MRY0T4  6.464968
 USA United States  2022.0 CME_MRY0T4  6.473319
 USA United States  2023.0 CME_MRY0T4  6.482592
```

```python
# Fetch multiple indicators combined into one DataFrame
df = client.fetch_multiple_indicators(
    ["CME_MRY0T4", "CME_MRM0"],
    countries=["ALB", "USA"],
    combine=True
)
print(f"Shape: {df.shape}")
print(df.groupby(["iso3", "indicator"])["value"].agg(["count", "mean"]).round(2))
```

```
Shape: (226, 21)

                        count    mean
iso3 indicator
ALB  CME_MRM0            72.0  12.89
     CME_MRY0T4          72.0  18.79
USA  CME_MRM0            41.0   5.48
     CME_MRY0T4          41.0   9.15
```

```python
# Configurable timeout
client = UNICEFSDMXClient(timeout=120)
```

---

## API Reference

### unicefData()

Main function for fetching UNICEF indicator data.

| Parameter | Type | Default | Description |
|-----------|------|---------|-------------|
| `indicator` | str/list | required | Indicator code(s) |
| `dataflow` | str | auto-detect | SDMX dataflow ID |
| `countries` | list | None (all) | ISO3 country codes |
| `year` | int/str/list | None (all) | Year(s) |
| `circa` | bool | False | The nearest year to each year asked for, per series; needs `year`. Each substitution is named in the `circa_year_used` warning |
| `sex` | str/list | `"_T"` | Sex: `"_T"`, `"F"`, `"M"`, several, or `"ALL"` |
| `age` | str/list | None | Age: one SDMX AGE code, several, or `"ALL"`; None: `_T`, else the first served of `Y0T4 Y0T14 Y0T17 Y15T49 ALLAGE`, else every age |
| `wealth` (alias `wealth_quintile`) | str/list | None | Wealth quintile: `"Q1"`–`"Q5"`, `"_T"`, several, or `"ALL"`; None: `_T` where served |
| `residence` | str/list | None | Residence: `"U"`, `"R"`, `"_T"` (or the words `"URBAN"`, `"RURAL"`, `"TOTAL"`), several, or `"ALL"`; None: `_T` where served |
| `maternal_edu` | str/list | None | Maternal education (MATERNAL_EDU_LVL); None: `_T` where served |
| `education_level` | str/list | None | Education level (EDUCATION_LEVEL, a separate dimension); None: `_T` where served |
| `disability` (alias `disability_status`) | str/list | None | Disability status: `"_T"`, `"PD"`, `"PWD"`, several, or `"ALL"`; None: `_T`, else `PD` |
| `totals` | bool | False | True asks the server for `_T` in every dimension (a smaller download); False downloads every value and applies the defaults afterwards |
| `raw` | bool | False | The columns as served (`REF_AREA`, `TIME_PERIOD`, ...) and no default; your selections still apply |
| `max_retries` | int | 3 | Retry attempts |
| `subnational` | bool | False | Allow the subnational dataflows (ids ending `_SUBNAT`, `_SUB` or `_SUBNATIONAL`, or containing `_SUBNAT_`); a note says the download may be large. Without it, a subnational first dataflow raises `InvalidRequestError`, and among several indicators that one is skipped with a warning (`subnational_required`) |
| `fallback_dataflows` | bool | True | Try the fallback dataflows when the first one does not serve the indicator; False tries only the dataflow named or resolved |
| `cascade_on_empty` | bool | False | With a year or country filter, keep trying the fallback dataflows when one answers with no rows |
| `diagnose` | bool | False | Download every year and classify an empty result in `df.attrs["query_status"]` (adds `indicator_not_found` and `available_countries`); slower |
| `keep_duplicates` | bool | False | Keep exact duplicate rows; by default they are dropped, with a warning saying how many |
| `quiet` | bool | False | Print nothing: no dataflow line, no metadata display, no defaults note. Warnings about the request itself are still issued |
| `nometadata` | bool | False | After the download, print only the indicator, dataflow and number of observations, not the RDM metadata |
| `fullmetadata` | bool | False | Print every paragraph of the RDM long-form sections, not only the first |

Where a default finds no `_T`, any dimension other than age and disability keeps every value; dimensions with no option of their own follow the same rule. The full rule, with the note printed when a default leaves values out, is under [What's New in 3.0.0](#whats-new-in-300).

#### Post-Production Parameters

| Parameter | Type | Default | Description |
|-----------|------|---------|-------------|
| `format` | str | `"long"` | `"long"`, `"wide"` (years as columns), `"wide_indicators"` (indicators as columns), `"wide_dimensions"` (the dimensions in `pivot` as columns; `"wide_attributes"` is an alias). No wide format merges observations: every one carries `geo_type`, and a dimension with more than one value stays an id column |
| `pivot` | str or list | None | For `"wide_dimensions"`: any dimension of the result (`"sex"`, `["sex", "wealth_quintile"]`) |
| `latest` | bool | False | Keep the latest value of each series (a country, an indicator and every dimension but `data_source`). Every row of that period is kept: two sources in one year both come back, with the `no_total_served` warning. In a calendar year, a row with `data_source_priority` 1 is taken over 0 (`source_priority_used`). Not with `mrv` or `raw` (`InvalidRequestError`) |
| `mrv` | int | None | Keep the N most recent periods of each series, every row of them, with the same source preference. Not with `latest` or `raw` |
| `add_metadata` | list or str | None | Metadata to add (`"rdm"` = RDM enrichment group) |
| `rdm_metadata` | bool | True | Attach RDM reference record as `df.attrs["rdm_metadata"]`; `False` disables |
| `dropna` | bool | False | Remove missing values |
| `simplify` | bool | False | Keep only essential columns |

### Other Functions

| Function | Description |
|----------|-------------|
| `search_indicators(query, category, limit, type, sdg, flags, sector, custodian, tag, dataflow, fields, quiet)` | Search the card store (offline); prints and returns a DataFrame |
| `get_indicator_card(code)` | Full indicator card (offline) — identity, reference, long-form, taxonomy, classification, related, dims, links, provenance |
| `info(code, full, quiet, width)` | Print the indicator card as text; returns the card |
| `describe_indicator(code, save, generated_at, format, verbose)` | Flat view over the card; `save=` writes the card as YAML |
| `card_to_yaml(card, path, generated_at)` | Write a card as a standalone single-indicator YAML |
| `rdm_record(code, saving, format, replace)` | Download the **raw** RDM record (export path A, live); JSON verbatim, YAML converted locally |
| `list_categories()` | List all categories |
| `list_dataflows()` | List available dataflows |
| `dataflow_schema(dataflow)` | Get dataflow schema |
| `clear_cache(reload, verbose)` | Clear the package's in-memory caches; returns their names |

---

## Time Period Handling

Monthly periods are converted to decimal years:

| Original | Decimal | Calculation |
|----------|---------|-------------|
| `2020` | `2020.0` | Integer year |
| `2020-01` | `2020.0833` | 2020 + 1/12 |
| `2020-06` | `2020.5000` | 2020 + 6/12 |

---

## Common Indicators

### Child Mortality (SDG 3.2)
- `CME_MRM0` - Neonatal mortality rate
- `CME_MRY0T4` - Under-5 mortality rate

### Nutrition (SDG 2.2)
- `NT_ANT_HAZ_NE2_MOD` - Stunting prevalence
- `NT_ANT_WHZ_NE2` - Wasting prevalence

### Immunization (SDG 3.b)
- `IM_DTP3` - DTP3 coverage
- `IM_MCV1` - Measles coverage

### WASH (SDG 6)
- `WS_PPL_W-SM` - Safely managed water
- `WS_PPL_S-SM` - Safely managed sanitation

### Child Protection
- `PT_CHLD_Y0T4_REG` - Birth registration
- `PT_F_20-24_MRD_U18_TND` - Child marriage

---

## Error Handling

```python
from unicefdata import (SDMXNotFoundError, SDMXBadRequestError, SDMXTimeoutError,
                        InvalidRequestError)

try:
    df = unicefData(indicator="INVALID_CODE")
except SDMXNotFoundError as e:
    print(f"Indicator not found: {e}")
except InvalidRequestError as e:
    # A ValueError, raised before any request: a malformed year, a bad format or
    # pivot, latest with mrv, raw with circa/latest/mrv or a list of years, a
    # subnational dataflow without subnational=True. After the download: two
    # observations for one cell of a wide format
    print(f"Request refused: {e}")
except SDMXBadRequestError as e:
    print(f"Invalid request: {e}")
except SDMXTimeoutError as e:
    print(f"Request timed out: {e}")
```

---

## Troubleshooting

### Connection Errors

A request that fails after the retries (no connection, a 429 rate limit, a
5xx) raises `SDMXServerError` (`SDMXUnavailableError` for 503); a timeout
raises `SDMXTimeoutError`. All are `SDMXError`. Before 3.0.0 a failure gave
an empty frame, which looked like "no data".

```python
from unicefdata.sdmx_client import SDMXError

try:
    df = unicefData(indicator="CME_MRY0T4", max_retries=5)  # more retries
except SDMXError as e:   # also SDMXNotFoundError: an indicator no dataflow serves
    print(e)
```

### Stale Cache

```python
from unicefdata import clear_cache
clear_cache()  # Clears the in-memory caches and returns their names
```

---

## Examples

See `examples/` folder:

- `00_quick_start.py` - Basic usage
- `01_indicator_discovery.py` - Finding indicators
- `02_sdg_indicators.py` - SDG queries
- `03_data_formats.py` - Output formats
- `04_metadata_options.py` - Metadata options (region, income group, indicator name)
- `05_disaggregation.py` - Disaggregation (sex, wealth, residence, education level, disability, defaults)
- `06_fallback.py` - Dataflow fallback
- `07_country_aggregates.py` - Country aggregates
- `08_figures.py` - Figures
- `09_errors_empty.py` - Errors and empty results
- `10_result_contents.py` - What a result carries (columns, provenance, reference metadata)

---

## Version History

See [CHANGELOG.md](https://github.com/unicef-drp/unicefData/blob/main/python/CHANGELOG.md) for complete changelog.

---

## Dependencies

- pandas
- requests
- pyyaml

Optional: `pip install "unicefdata[excel]"` for Excel export support.

---

## Acknowledgments

This package was developed at the UNICEF Data and Analytics Section. The author gratefully acknowledges the collaboration of **Lucas Rodrigues**, **Yang Liu**, and **Karen Avanesian**, whose technical contributions and feedback were instrumental in the development of this Python package.

Special thanks to **Yves Jaques**, **Alberto Sibileau**, and **Daniele Olivotti** for designing and maintaining the UNICEF SDMX data warehouse infrastructure that makes this package possible.

The author also acknowledges the **UNICEF database managers** and technical teams who ensure data quality, as well as the country office staff and National Statistical Offices whose data collection efforts make this work possible.

Development of this package was supported by UNICEF institutional funding for data infrastructure and statistical capacity building. The author also acknowledges UNICEF colleagues who provided testing and feedback during development, as well as the broader open-source Python community.

Development was assisted by AI coding tools (GitHub Copilot, Claude). All code has been reviewed, tested, and validated by the package maintainers.

## Disclaimer

**This package is provided for research and analytical purposes.**

The `unicefData` package provides programmatic access to UNICEF's public data warehouse. While the author is affiliated with UNICEF, **this package is not an official UNICEF product and the statements in this documentation are the views of the author and do not necessarily reflect the policies or views of UNICEF**.

Data accessed through this package comes from the [UNICEF Data Warehouse](https://sdmx.data.unicef.org/). Users should verify critical data points against official UNICEF publications at [data.unicef.org](https://data.unicef.org/).

This software is provided "as is", without warranty of any kind, express or implied, including but not limited to the warranties of merchantability, fitness for a particular purpose and noninfringement. In no event shall the authors or UNICEF be liable for any claim, damages or other liability arising from the use of this software.

The designations employed and the presentation of material in this package do not imply the expression of any opinion whatsoever on the part of UNICEF concerning the legal status of any country, territory, city or area or of its authorities, or concerning the delimitation of its frontiers or boundaries.

## Data Citation and Provenance

**Important Note on Data Vintages**

Official statistics are subject to revisions as new information becomes available and estimation methodologies improve. UNICEF indicators are regularly updated based on new surveys, censuses, and improved modeling techniques. Historical values may be revised retroactively to reflect better information or methodological improvements.

**For reproducible research and proper data attribution, users should:**

1. **Document the indicator code** - Specify the exact SDMX indicator code(s) used (e.g., `CME_MRY0T4`)
2. **Record the download date** - Note when data was accessed (e.g., "Data downloaded: 2026-03-20")
3. **Cite the data source** - Reference both the package and the UNICEF Data Warehouse
4. **Archive your dataset** - Save a copy of the exact data used in your analysis

**Example citation for data used in research:**

> Under-5 mortality data (indicator: CME_MRY0T4) accessed from UNICEF Data Warehouse via unicefData Python package (v3.2.0) on 2026-12-14. Data available at: https://sdmx.data.unicef.org/

This practice ensures that others can verify your results and understand any differences that may arise from data updates. For official UNICEF statistics in publications, always cross-reference with the current version at [data.unicef.org](https://data.unicef.org/).

## Citation

If you use this package, please cite:

> Azevedo, Joao Pedro (2026). "unicefdata: Unified access to UNICEF indicators across R, Python, and Stata." Mimeo, UNICEF Chief Statistician Office.

---

## Development

Development assisted by AI coding tools (GitHub Copilot, Claude). All code reviewed and validated by maintainers.

---

## Author

**Joao Pedro Azevedo** ([@jpazvd](https://github.com/jpazvd))
Chief Statistician, UNICEF Data and Analytics Section
Email: jpazevedo@unicef.org
Website: [jpazvd.github.io](https://jpazvd.github.io/)

---

## License

MIT License - See [LICENSE](https://github.com/unicef-drp/unicefData/blob/main/python/LICENSE)

## Contributing

See [CONTRIBUTING.md](https://github.com/unicef-drp/unicefData/blob/main/CONTRIBUTING.md) for detailed guidelines.
