# unicefData - R Package

[![R >= 4.0](https://img.shields.io/badge/R-%E2%89%A5%204.0-blue)](https://www.r-project.org/)
[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](https://opensource.org/licenses/MIT)
[![Version](https://img.shields.io/badge/version-3.2.0-green)](https://github.com/unicef-drp/unicefData)
[![Tests](https://img.shields.io/badge/tests-470%2B-brightgreen)](tests/)

**R component of the trilingual unicefData library for downloading UNICEF SDG indicators via SDMX API**

This is the R implementation of the **unicefData** package. For other implementations, see the links below.

> **Other languages:** [Python](../python/README.md) | [Stata](../stata/README.md) | [Main README](../README.md)

---

## Installation

### From GitHub (Recommended)

```r
# Install remotes if needed
install.packages("remotes")

# Install unicefData
remotes::install_github(
  "unicef-drp/unicefData",
  subdir = "r",
  upgrade = "never"
)
```

### From Source

```r
# Clone the repo, then, from the repo's top folder
# (the package is in the r/ folder):
install.packages("r", repos = NULL, type = "source")
```

**Verify Installation:**

```r
library(unicefData)
?unicefData
```

---

## Quick Start

### Search for Indicators

```r
library(unicefData)

# Search by keyword
search_indicators("mortality")
search_indicators("stunting")

# Search the indicator card store: free text over name, definition and the
# long-form texts, plus card filters (all offline)
unicefSearch("life table")
unicefSearch(sdg = "3.2")
unicefSearch(type = "Impact", sector = "child mortality")

# List all dataflows
list_dataflows()

# List categories
list_categories()

# View dataflow schema
dataflow_schema("CME")
```

### Download Data

```r
# Fetch under-5 mortality (dataflow auto-detected)
df <- unicefData("CME_MRY0T4", countries = c("ALB", "USA", "BRA"), year = "2015:2023")
head(df)
```

### Get Indicator Info

```r
# The indicator card as a text card: the facts block (definition, sector,
# flags, dataflow, disaggregations, related codes, links) then the
# "Indicator details" narrative
unicefInfo("CME_MRY0T4")
unicefInfo("CME_MRY0T4", full = TRUE)   # every long-form paragraph

# The same card as data
card <- unicefCard("CME_MRY0T4")
card$identity$name
card$classification$sdg_target

# Check what disaggregations are supported
get_indicator_info("CME_MRY0T4")
```

---

## Post-Production Options

### Output Formats

```r
# Long format (default)
df <- unicefData("CME_MRY0T4")

# Wide format - years as columns
df <- unicefData("CME_MRY0T4", format = "wide")

# Wide indicators - indicators as columns
df <- unicefData(c("CME_MRY0T4", "CME_MRM0"), format = "wide_indicators")

# Wide dimensions - the values of a dimension as columns
# (value_F, value_M, value__T)
df <- unicefData("CME_MRY0T4", sex = "ALL", format = "wide_dimensions", pivot = "sex")
```

No wide format merges observations. Every wide format has `geo_type` right
after `country`, and a dimension with more than one value in the result stays
an id column. Two rows for one cell that are not the same observation are an
error of class `unicef_invalid_request` naming the cells (`format = "long"`
returns them); two sources in one cell split the row by `data_source`. A row
with no period (`wide`), or with no code in a pivot dimension, is left out
with a warning.

### Latest Value Per Series

```r
df <- unicefData("CME_MRY0T4", latest = TRUE)
```

The most recent value of each series: a country, an indicator and its
dimension values (`sex = "ALL"` keeps one row per sex), so the year may differ
by series. Two sources in the latest year are both kept, with the
`no_total_served` warning. `latest` and `mrv` cannot be combined: the two
together are an error of class `unicef_invalid_request`.

### Most Recent Values (MRV)

```r
df <- unicefData("CME_MRY0T4", mrv = 3)
```

The N most recent values of each series, every row of those years.

### Circa (Nearest Year)

For each series (a country and its sex, age, wealth, ... values) the observation nearest the year; every year is requested, a tie goes to the earlier year, and rows with no value are skipped. The same rule in Python, R and Stata: see [circa: the nearest year](../README.md#circa-the-nearest-year). When some countries get another year, the `circa_year_used` warning names them.

```r
df <- unicefData("NT_ANT_HAZ_NE2", year = 2015, circa = TRUE)
```

Where the dataflow serves `data_source_priority` (MNCH, NUTRITION,
CAUSE_OF_DEATH), `latest`, `mrv` and `circa` prefer the source marked `"1"`
over another survey of the same calendar year, with the
`source_priority_used` warning where that changed the rows returned.

### Disaggregation Filters

> **3.0.0 changes results.** A selected code that is not served is dropped
> with a warning, and if none is served the result has 0 rows (it gave every
> row); `_T` is the default for every dimension where it
> is served. An indicator no dataflow serves is an error of class
> `unicef_not_found`; `raw = TRUE` applies only the selections you make;
> exact duplicate rows are dropped with a warning (`keep_duplicates = TRUE`
> keeps them); `quiet = TRUE` silences the messages. Country codes are
> checked against the shipped country and region lists (`"country_unknown"`
> when none is known) and match in any case; `raw = TRUE` returns the column
> names the API serves (`REF_AREA`, `TIME_PERIOD`, `OBS_VALUE`), as Python
> and Stata do. See "Breaking changes" in [NEWS.md](NEWS.md);
> the columns and options of R, Python and Stata side by side are under
> "Output columns" in the [repository README](../README.md#output-columns).

`sex`, `age`, `wealth`, `residence`, `maternal_edu`, `education_level` and
`disability` follow one rule, the same in Python and Stata (v3.0.0): one code,
several (a vector, or one string split on `+`, spaces or commas; any case), or
`"ALL"` for every value, the total included.

```r
# By sex
df <- unicefData("NT_ANT_HAZ_NE2", sex = c("_T", "M", "F"))

# By wealth quintile: these three are the same request
df <- unicefData("CME_MRY0T4", countries = "BGD", wealth = c("Q1", "Q5"))
df <- unicefData("CME_MRY0T4", countries = "BGD", wealth = "Q1+Q5")
df <- unicefData("CME_MRY0T4", countries = "BGD", wealth = "q1, q5")

# Every quintile and the total
df <- unicefData("CME_MRY0T4", countries = "BGD", wealth = "ALL")

# Combined
df <- unicefData("NT_ANT_HAZ_NE2", sex = c("_T", "M", "F"), wealth = c("Q1", "Q5"))
```

- A dimension you do not select keeps its total `_T` wherever `_T` is served,
  whatever the indicator metadata says. Where it is not, age takes the first
  of `Y0T4 Y0T14 Y0T17 Y15T49 ALLAGE`, disability `PD`, and any other
  dimension keeps every value.
- Codes that are not served are dropped with a warning listing the values
  that are; if none is served the result has 0 rows. A selection on a
  dimension the indicator does not have is ignored, with a warning.
- Each warning with a code is also returned in `attr(df, "warnings")`, a data
  frame with columns `code`, `message` and `hint`, set only when there is one:
  `filter_not_served`, `dimension_absent`, `circa_year_used`,
  `no_total_served`, `source_priority_used`, `indicator_not_served` and
  `subnational_required`. Python returns the same in `attrs["warnings"]`,
  Stata in `r(warning_codes)` and `r(warning_k_*)`.
- When a default leaves out values the data serve, a message says which:

```
Note: CME_MRY0T4 - defaults applied; other values are available:
  sex: _T (default); also F M
  wealth: _T (default); also Q1 Q2 Q3 Q4 Q5
  Select them with the option, e.g. sex = "F", or "ALL" for every value.
```

The same cases are tested in all three languages:
`tests/fixtures/selection_cases.txt` at the repository root;
`python scripts/parity.py` runs them in the three and prints one table.

### Diagnose Empty Results (v2.4.0+)

When querying specific country+year combinations, the result may be empty.
Use `diagnose = TRUE` to find out why:

```r
# Year beyond available range
df <- unicefData("MNCH_CSEC", countries = "BRA", year = 2020, diagnose = TRUE)
# nrow(df) == 0
attr(df, "query_status")     # "year_beyond_range"
attr(df, "available_years")  # c(2015, 2016, 2017, 2018, 2019)
attr(df, "nearest_year")     # 2019
attr(df, "message")          # "Year 2020 is outside the available data range..."

# Gap in time series
df <- unicefData("NT_ANT_HAZ_NE2", countries = "BRA", year = 1990, diagnose = TRUE)
attr(df, "query_status")     # "year_not_found"
attr(df, "available_years")  # c(1989, 1996, 2007, ...)
attr(df, "nearest_year")     # 1989
```

Without `diagnose = TRUE`, `attr(df, "query_status")` is still set on every
call: `"ok"` with rows; `"partial"` when some of several indicators have rows
and others none, with `attr(df, "failed_indicators")`; a year, country or
selection status (`"country_not_found"`, `"country_unknown"`,
`"filtered_to_empty"`, ...) for 0 rows; else `"no_data"`. `diagnose = TRUE`
adds the year probe (`available_years`, `nearest_year`).

---

## Function Reference

### Main Functions

| Function | Description |
|----------|-------------|
| `unicefData()` | Download indicator data with filtering and formatting |
| `unicefData_raw()` | Raw SDMX data without post-processing |
| `get_sdmx()` | Low-level generic SDMX fetcher |

### Discovery Functions

| Function | Description |
|----------|-------------|
| `search_indicators()` | Search indicators by keyword |
| `unicefSearch()` | Search the indicator card store (free text + card filters) |
| `unicefCard()` | Assemble the full indicator card (offline) |
| `unicefInfo()` | Print the indicator card as a text card |
| `unicefDescribe()` | Full indicator record; `file =` exports the card as YAML or JSON (export path B) |
| `unicefRdmRecord()` | Download the **raw** RDM record, live and verbatim (export path A) |
| `list_dataflows()` | List all available dataflows |
| `list_categories()` | List indicator categories |
| `list_indicators()` | List indicators in a dataflow |
| `get_indicator_info()` | Show indicator metadata |
| `dataflow_schema()` | Show dataflow dimensions and attributes |
| `detect_dataflow()` | Auto-detect dataflow for an indicator |

### Country Aggregates (offline, v2.7.0)

| Function | Description |
|----------|-------------|
| `unicefListAggregates(agency, type)` | One row per aggregate in the shipped store (code, agency, type, name, label, parent, n_members); alias `list_aggregates()` |
| `unicefAggregateMembers(code)` | Member ISO3 codes of one aggregate, e.g. `"UNICEF_LAC"`; alias `aggregate_members()` |
| `unicefCountryAggregates(iso3, agency, type, code)` | Long membership table, one row per country x aggregate; alias `country_aggregates()` |
| `sync_country_aggregates(from, output_dir)` | Re-fetch the shipped store from a checkout or the raw GitHub tree (validated before it replaces the current copy); the R twin of Python's `sync_country_aggregates()` |

The store (`_unicefdata_country_aggregates.yaml`) is UNICEF DAPM's Country-and-Region-Metadata ETL: UNICEF reporting and programme regions, World Bank income levels and regions, WHO, UNSD M49 and SIDS / LDC / LLDC lists, UNFPA and African Union regions. It also drives `add_metadata` (each classification key yields the label and its `_code` companion) and `geo_type`, and regional aggregate codes are valid in `countries` (the warehouse publishes values for them).

### Metadata Functions

| Function | Description |
|----------|-------------|
| `sync_metadata()` | Sync all metadata from UNICEF API |
| `sync_all_metadata()` | Full metadata refresh |
| `clear_unicef_cache()` | Clear all 8 cache layers |
| `get_cache_info()` | Display cache status |
| `load_indicators()` | Load indicator metadata |
| `load_dataflows()` | Load dataflow metadata |
| `load_codelists()` | Load codelist metadata |

### Data Utilities

| Function | Description |
|----------|-------------|
| `clean_unicef_data()` | Clean and standardize column names |
| `filter_unicef_data()` | Apply disaggregation filters |
| `validate_data()` | Validate data against expected schema |
| `parse_year()` | Parse year range/list strings |

---

## Main Function Parameters

### `unicefData()`

| Parameter | Description |
|-----------|-------------|
| `indicator` | Indicator code(s), e.g., `"CME_MRY0T4"` or `c("CME_MRY0T4", "CME_MRM0")` |
| `dataflow` | SDMX dataflow (auto-detected if omitted) |
| `countries` | ISO3 codes, e.g., `c("ALB", "USA")`; `NULL` (default) for every country and aggregate; aggregate codes such as `"UNICEF_SSA"` are accepted too |
| `year` | Years: single `2020`, range `"2015:2023"`, or list `c(2015, 2018, 2020)` |
| `sex` | Sex: `"_T"` (total, default), `"F"`, `"M"`, several (`c("F", "M")`, `"F+M"`), or `"ALL"` |
| `wealth` | Wealth quintiles: `"Q1"` to `"Q5"`, `"_T"`, several, or `"ALL"` |
| `residence` | Urban/rural: `"U"`, `"R"`, `"_T"`, several, or `"ALL"` |
| `age` | Age groups: one, several, or `"ALL"` |
| `maternal_edu`, `education_level`, `disability` | Same rule; see [Disaggregation Filters](#disaggregation-filters) |
| `subnational` | `TRUE` allows the subnational dataflows (ids ending `_SUBNAT`, `_SUB` or `_SUBNATIONAL`, or containing `_SUBNAT_`); default `FALSE`, under which such a dataflow, named or resolved first, is an error of class `unicef_invalid_request` (among several indicators, that one is skipped with a warning) |
| `format` | `"long"` (default), `"wide"`, `"wide_indicators"`, `"wide_dimensions"` (with `pivot`); `"wide_attributes"` and `"wide_sex"`, `"wide_age"`, ... are aliases; see [Output Formats](#output-formats) |
| `pivot` | For `format = "wide_dimensions"`, the dimension(s) to turn into columns, e.g. `pivot = "sex"` |
| `latest` | Keep only the most recent value of each series (`TRUE`/`FALSE`); not with `mrv` |
| `mrv` | Keep the N most recent values of each series |
| `circa` | Find closest available year (`TRUE`/`FALSE`) |
| `add_metadata` | `indicator_name` is filled by default from the shipped metadata; `"indicator_category"` adds the category. Country-level columns from the shipped country-aggregates store (`NA` on aggregate rows), each classification key with its `_code` companion: `"region"` (UNICEF reporting region, top level; alias `"reporting_region"`), `"programme_region"`, `"income_group"`, `"continent"`, `"wb_region"`, `"who_region"`, `"sids"`, `"ldc"`, `"lldc"`; or RDM enrichment: `"rdm"`, `"definition"`, `"sector"`, `"domain"`, `"custodian"`, `"data_sources"`, `"sdg"`, `"unit"` |
| `rdm_metadata` | Attach RDM reference metadata as `attr(df, "rdm_metadata")` and show it after the download (`TRUE` by default; `FALSE` disables all RDM attributes and the RDM part of the display) |
| `nometadata` | `TRUE` shortens the display after a download to the indicator, dataflow and number of observations (default `FALSE`) |
| `fullmetadata` | `TRUE` shows every paragraph of the long RDM sections in that display, not only the first (default `FALSE`) |

---

## Indicator Reference Metadata (RDM)

Every successful fetch attaches indicator reference metadata from the UNICEF
RDM registry (definitions, sector/domain, custodians, data sources, SDG
mapping) as attributes by default — resolved offline from the metadata shipped
with the package.

Since v3.0.0 it is also shown after the download, as Stata shows it: the
indicator, the dataflow that served it, name, description and number of
observations, then the RDM block (definition, sector, SDG target, custodian,
sources, and the first paragraph of why it matters, concepts, computation
method and limitations), `unicefInfo()` / `unicefDescribe()` and the RDM
record's URL. It is printed with `message()`, so `suppressMessages()` silences
it; `nometadata = TRUE` keeps only the indicator, dataflow and observations,
and `fullmetadata = TRUE` prints every paragraph. The attributes:

```r
df <- unicefData(
  indicator = "CME_MRY0T4",
  countries = c("BRA", "USA")
)
attr(df, "rdm_metadata")           # named list keyed by indicator code:
                                   # definition, sector, domain, custodian,
                                   # data_sources, sdg_target, is_sdg,
                                   # sp_indicator, is_countdown2030,
                                   # is_unicef_custodian, plus long-form
                                   # rationale, concepts, computation_method,
                                   # limitations (real "\n\n" paragraph breaks)
attr(df, "indicator_definition")   # compact attrs for single-indicator queries
attr(df, "indicator_custodian")

# Opt out of the RDM attributes
df <- unicefData(indicator = "CME_MRY0T4", rdm_metadata = FALSE)

# Enrichment COLUMNS stay opt-in:
# add definition, sector, domain, custodian, data_sources columns
df <- unicefData(
  indicator = "CME_MRY0T4",
  countries = c("BRA", "USA"),
  add_metadata = "rdm"
)

# Full record incl. long-form texts (rationale, limitations, methodology)
unicefDescribe("CME_MRY0T4")
```

Single-field column keywords are also accepted (`"definition"`, `"sector"`,
`"domain"`, `"custodian"`, `"data_sources"`, `"sdg"`, `"unit"`). The long-form
details file ships with the package, so `unicefDescribe()` works fully
offline. Indicators without an RDM record (about a third of the registry) simply
do not appear in `attr(df, "rdm_metadata")` and get `NA` in the enrichment
columns — missing metadata never errors.

### The indicator card

`unicefCard()` is the single accessor behind every indicator surface — the
text card, the describe record, search and the YAML export — assembled
offline from the shipped metadata. Its field names are identical in the
Python (`get_indicator_card()`) and Stata implementations:

```r
card <- unicefCard("CME_MRY0T4")
names(card)                        # code, found, identity, reference,
                                   # long_form, taxonomy, classification,
                                   # related, dims, links, provenance
card$taxonomy$sector               # "Child mortality"
card$dims[[1]]$dimension           # "SEX"
card$provenance$citation           # custodian + name + vintage

# Print it
unicefInfo("CME_MRY0T4")
unicefInfo("CME_MRY0T4", full = TRUE)   # every long-form paragraph

# Export the whole card as a standalone single-indicator YAML file
unicefDescribe("CME_MRY0T4", verbose = FALSE, file = "CME_MRY0T4.yaml")

# Query the card store (offline; filters AND-compose, flags OR internally)
unicefSearch("life table")                       # hits the concepts text
unicefSearch(sdg = "3.2")                        # prefix, on a target boundary
unicefSearch(flags = c("sowc", "emergency"))     # OR within the vector
unicefSearch(tag = "mortality", type = "Impact") # AND across filters
unicefSearch(dataflow = "CME")                   # dataflow MEMBERSHIP
unicefSearch(dataflow = "CME", sdg = "3")        # AND-composed with the rest
```

`dataflow =` matches an indicator's **dataflow membership**, exactly on the
dataflow id and case-insensitively: `CME_MRY0T4` is carried by both `CME` and
`GLOBAL_DATAFLOW`, so either finds it. It is deliberately *not* the single
organisational *category* label the package assigns a code, and it matches
whole ids only — `dataflow = "CME"` never matches `CME_DF_2021_WQ`.

**`sdg =` addresses three digit levels with one argument** — goal, target and
indicator — because it is a prefix match that stops on a target boundary:

| Call | Level | Matches |
|---|---|---|
| `unicefSearch(sdg = "3")` | goal | every Goal-3 target |
| `unicefSearch(sdg = "3.2")` | target | `3.2.1` and `3.2.2` |
| `unicefSearch(sdg = "3.2.1")` | indicator | that one target |
| `unicefSearch(sdg = "2.2.2a")` | lettered target | its own level only — `sdg = "2.2.2"` is a *different* target and does not reach it |

The boundary rule is what keeps `sdg = "1"` inside Goal 1 instead of sweeping
up `16.2.1`.

`unicefInfo()` renders the same card Python's `info()` and Stata's
`unicefdata, info()` print — same section order, same labels, wrapped at 78
columns:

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
 Indicator details                                      full text: full = TRUE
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
 Fetch: unicefData(indicator = "CME_MRY0T4")
------------------------------------------------------------------------------
```

Layout notes (identical in R, Python and Stata):

- **one gutter** — labels at column 2, every value *and* every narrative body
  at column 15;
- **facts first** — `Disaggreg.`, `Related` and `Links` sit in the facts block,
  so the `Indicator details` tail is uninterrupted prose;
- **one width** — the card is drawn at `width` (default 78, clamped to
  40...255) and **no rendered line ever exceeds it**, which is why the `Links`
  row carries labels rather than URLs: a printed API query is 102 characters
  and used to punch straight through the rule. `full = TRUE` lists the URLs
  underneath, on the gutter;
- `Related (N)` counts **distinct** codes (RDM repeats some), shows the first
  four and tallies the rest as `+K more`;
- `full = TRUE` is named once, in the `Indicator details` header; the
  per-section annotation is just `(paragraph 1 of N)` and appears only when
  `N > 1`;
- an indicator with no long-form record (739 of the 821 registry codes — only
  82 carry any of the four narrative sections) simply ends after the facts
  rule — no empty `Indicator details` header.

`sdg =` is a prefix match that stops at a **target boundary** — the character
after the prefix must be a `.` or the end of the target, so `sdg = "3.2"` finds
3.2.1 and 3.2.2, `sdg = "3"` is all of Goal 3, and `sdg = "1"` never reaches
16.2.1. A `flags =` value that names no known flag warns, matches **nothing**,
and reports the names in `attr(x, "flags_unknown")`.

Two rules hold for **every** filter, in all three languages. First, a
**supplied** filter that normalises to nothing — `sector = "   "`,
`type = "  "`, `sdg = "."`, `flags = "nonsense"` — matches **zero** rows: a
filter is never silently dropped, and never degrades into "substring of the
empty string", which returned the whole store. Only an absent value (`NULL`,
`""`, `character(0)`, a vector of empty strings) is "no filter", and an empty
element never disarms a vector filter: `flags = c("", "sowc")` filters on
`sowc` (it used to return all 738 rows). Second, all matching is
case-insensitive but every code comes back in the store's **own spelling** —
the registry has mixed-case keys (`TRGT_2030_PV_CHLD_AllPOP_NATPOVL`), and
`unicefCard("trgt_2030_pv_chld_allpop_natpovl")$code` returns that spelling —
so the three languages agree on the result *strings*, not just on the rows.

**Cross-language parity — precisely.** `unicefSearch()` searches the shipped
card store (`_unicefdata_indicators.yaml`), the byte-identical file Python's
`search_indicators()` and Stata's `unicefdata search` search, with the same
filter semantics — so the **set of matching codes is identical** in the three
languages for the same query, and every hit has a card that resolves. What is
*not* identical: the return type and printing (a tibble and no printing here, a
DataFrame plus a printed table in Python, a SMCL table plus `r()` in Stata) and
the result *order* (here: code; Python: category then code; Stata:
registry-file order).

Unknown codes never raise: `unicefCard()` returns
`list(code = , found = FALSE, message = )` and `unicefInfo()` prints a short
not-found card. **Exporting** one does: `unicefDescribe(code, file = )` on an
unknown code stops and writes nothing — the same contract in the three
languages (Python raises `KeyError`, Stata exits 111), because a
`found: false` document is not a card.

### `unicefInfo()` never dead-ends

A code known to *either* upstream source renders a card, and the card states in
plain words which half is missing:

* **in the registry, no RDM record** (about a third of it, e.g. the `COD_*`
  cause-of-death series) — the SDMX card plus "No RDM reference metadata for
  this indicator";
* **in RDM only, no SDMX data** (`card$identity$has_sdmx` is `FALSE`; the
  `SP_*` Strategic-Plan codes, which are unpublished in RDM) — what RDM knows
  plus "No SDMX data available … reference metadata only", and **no fetch
  hint**, because there is nothing to fetch;
* **in neither** — `found = FALSE` and the search hint, as before.

The middle case is the root fix for a shipped bug: `unicefDescribe()` rendered
`SP_QLTY_MNHC` and `SP_POLIO_TRANS` as related indicators, and looking one up
failed, because those codes reach neither the SDMX codelist nor the RDM sync's
fetched set. They now ship in `_unicefdata_rdm_reference_only.yaml` flagged
`has_sdmx: false`. `unicefSearch()` keeps the registry as its universe, so
reference-only codes are **excluded from search results by default**.

### Two export paths — do not conflate them

"Export" covers two different artifacts. They answer different questions and
have different dependency profiles:

| | **A — what RDM says** | **B — what unicefData knows** |
|---|---|---|
| Call | `unicefRdmRecord(code, file = "rec.json")` | `unicefDescribe(code, file = "card.yaml")` |
| Content | the record RDM *serves*, verbatim — every attribute, all nested objects, unnormalised | the assembled **card**: normalised, identical field names in R/Python/Stata, paragraphs preserved, provenance block |
| Network | **required** (live) | none (offline, from the shipped store) |
| Use it for | audit and provenance: diff against upstream, hand the raw record to a partner | reproducible analysis: vintage-stamped, cross-language identical, the factsheet's input |
| Python | `rdm_record(code, saving="rec.json")` | `describe_indicator(code, save="card.yaml")` |
| Stata | `unicefdata rdmrecord, indicator(CODE) saving(f.json)` | `unicefdata describe, indicator(CODE) saving(f.yaml)` |

```r
record <- unicefRdmRecord("CME_MRY0T4")                    # returns the list
unicefRdmRecord("CME_MRY0T4", file = "CME_MRY0T4.json")    # verbatim JSON
unicefRdmRecord("CME_MRY0T4", file = "CME_MRY0T4.yaml")    # converted locally
```

JSON is written **byte-for-byte as the API served it** — nothing is
re-serialised, so the file is diffable against upstream. YAML is produced by
converting that JSON *locally* (the API has no YAML representation) with
**single-line scalars only**, so Stata's line-oriented Mata YAML reader can
consume the same output. `replace = TRUE` overwrites an existing file;
`format =` overrides what the extension implies. The code route also resolves
indicators that are **unpublished** in RDM, so reference-only codes work too.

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

## Library Structure

```
r/
├── R/                          # Source code
│   ├── unicefData.R            # Main function: unicefData()
│   ├── unicef_core.R           # Raw fetch, fallback, filtering
│   ├── get_sdmx.R              # Generic SDMX fetcher with memoisation
│   ├── get_unicef.R            # High-level wrapper
│   ├── flows.R                 # Dataflow schema loading
│   ├── indicator_registry.R    # Indicator lookup and caching
│   ├── indicator_card.R        # The indicator card: unicefCard(), unicefInfo(), unicefDescribe(), unicefSearch()
│   ├── rdm_metadata.R          # RDM reference-metadata enrichment
│   ├── rdm_record.R            # Raw RDM record download: unicefRdmRecord()
│   ├── aggregates.R            # Country aggregates (offline)
│   ├── metadata.R              # Metadata loading and versioning
│   ├── metadata_sync.R         # Sync pipeline
│   ├── schema_sync.R           # Schema synchronization
│   ├── schema_cache.R          # Schema caching
│   ├── config_loader.R         # Config path discovery
│   ├── codelist.R              # Codelist utilities
│   ├── data_utilities.R        # Safe CSV read/write
│   ├── utils.R                 # Country/year validation
│   ├── globals.R               # Package globals
│   └── zzz_aliases.R           # Function aliases
├── man/                        # Roxygen2 documentation
├── tests/                      # Test suite
│   ├── testthat/               # testthat tests (470+)
│   └── run_tests.R             # Test runner
├── vignettes/                  # Package vignettes
│   ├── unicefData-introduction.Rmd
│   └── unicefData-advanced.Rmd
├── inst/                       # Installed files
├── examples/                   # Usage examples (11 scripts, 00-10)
├── DESCRIPTION                 # Package metadata
├── NAMESPACE                   # Exported functions
└── NEWS.md                     # Changelog
```

---

## Metadata Synchronization

### Refresh Metadata

```r
# Full metadata sync
sync_all_metadata()

# Sync specific components
sync_dataflows()
sync_indicators()
sync_codelists()

# Check cache status
get_cache_info()
```

### Cache Management

```r
# Clear all caches (8 layers)
clear_unicef_cache()

# Clear specific caches
clear_config_cache()
clear_schema_cache()
```

---

## Quality Assurance

The R package includes a comprehensive test suite:

- **470+ tests** in 47 files
- **0 errors, 0 warnings** on R CMD check
- Tested on R-hub: Windows, Linux, macOS
- Test families include: unit tests, discovery, transformations, deterministic fixtures, sync pipeline, error conditions, cross-platform validation

### Run Tests

```r
# Full test suite
devtools::test()

# R CMD check
devtools::check()
```

See [tests/README.md](tests/README.md) for test documentation.

---

## Troubleshooting

### Package Not Found

```r
# Reinstall
remotes::install_github(
  "unicef-drp/unicefData",
  subdir = "r",
  upgrade = "never",
  force = TRUE
)

# Check
library(unicefData)
packageVersion("unicefData")
```

### Connection Errors

```r
# Test connectivity
httr::GET("https://sdmx.data.unicef.org/ws/public/sdmxapi/rest/dataflow/UNICEF/CME/latest")
```

### Indicator Not Found

```r
# Search for valid indicators
search_indicators("mortality")

# Check indicator info
get_indicator_info("YOUR_INDICATOR")
```

### Cache Issues

```r
# Clear all caches and reload
clear_unicef_cache()
```

---

## Dependencies

- **R:** >= 4.0.0
- **Required packages:** httr, readr, dplyr, tibble, xml2, memoise, countrycode, yaml, tools, jsonlite, magrittr, purrr, rlang, digest, tidyr
- **Suggested packages:** testthat (>= 3.0.0), knitr, rmarkdown, withr
- **Internet:** Required for API access

---

## Version History

### v3.2.0 (2026-12-14)

- Breaking: an unchanged call can return other rows, columns, values or warnings; see [NEWS.md](NEWS.md)
- `subnational = TRUE` is needed for the subnational dataflows, as in Python and Stata
- No wide format merges observations; `format = "wide_dimensions"` pivots any dimension; `wide_sex`, `wide_age`, `wide_wealth`, `wide_residence` and `wide_maternal_edu` make `value_<code>` columns (they made `<indicator>_<code>`); an unknown format is an error of class `unicef_invalid_request`
- `latest`, `mrv` and `circa` keep every row of the period they choose and prefer `data_source_priority` 1 in a calendar year; `latest` with `mrv` is refused
- In an indicator that has a dimension, a selection or a default no longer keeps the rows with no value in it
- `indicator_name` is filled by default; `data_source_priority` is returned where the dataflow serves it
- Several indicators, one served by no dataflow: the others' rows and status `partial`; when none has rows, the not-found error names each one not served (0 rows were returned)
- Warnings come with the result in `attr(x, "warnings")`

### v3.1.0 (2026-12-10)

- `latest` and `mrv` keep each series (a country, an indicator and its dimension values), as `circa` does, in Python and Stata too
- `raw = TRUE` refuses a list of years, `circa`, `latest` and `mrv`: an error before any request
- The dataflow order follows the spec's resolver, as in Python and Stata

### v3.0.0 (2026-12-03)

- One selection rule for every disaggregation, the same in Python and Stata: `_T` is the default wherever it is served, several codes in one string are split, `"ALL"` selects every value
- An indicator no dataflow serves is an error of class `unicef_not_found`
- `raw = TRUE` applies only the selections you make and returns the column names the API serves
- The RDM metadata is shown after each download (`nometadata`, `fullmetadata`)

### v2.7.0 (ships in 3.0.0)

- Country aggregates, offline: `unicefListAggregates()`, `unicefAggregateMembers()`, `unicefCountryAggregates()` and `sync_country_aggregates()`; `add_metadata` reads the shipped store

### v2.6.0 (2026-09-02)

- `sync_rdm()` refreshes the RDM metadata stores
- `education_level` and `disability` parameters

### v2.3.0 (2026-02-19)

- CRAN compliance: cache moved from `.unicef_cache/` to `tempdir()`
- DESCRIPTION updated per CRAN reviewer feedback
- 328+ automated tests, 0 errors / 0 warnings / 2 notes on R CMD check

### v2.2.0 (2026-02-17)

- 5 new testthat test files (transformations, deterministic, discovery, sync, errors)
- Deterministic fixture system with automated extraction
- Fixed category resolution fallback in `list_categories()`
- Input validation for `unicefData()` with helpful hints

### v2.1.0 (2026-02-07)

- `clear_unicef_cache()` — clears 6 cache layers with optional reload
- Fixed `apply_circa()` NA handling
- Cross-language validation tests (13/13 passing)

### v2.0.0 (2026-01-31)

- Fixed critical path extraction bug in metadata sync
- Roxygen2 documentation regenerated for all functions
- 26 tests passing, all R CMD check tests clean

See [NEWS.md](NEWS.md) for complete version history.

---

## Data Citation and Provenance

**Important Note on Data Vintages**

Official statistics are subject to revisions. UNICEF indicators are regularly updated based on new surveys, censuses, and improved modeling. Historical values may be revised retroactively.

**For reproducible research:**

1. **Document the indicator code** - e.g., `CME_MRY0T4`
2. **Record the download date** - e.g., "Data downloaded: 2026-02-19"
3. **Cite the data source** - Reference both the package and the UNICEF Data Warehouse
4. **Archive your dataset** - Save a copy of the exact data used

**Example citation:**

> Under-5 mortality data (indicator: CME_MRY0T4) accessed from UNICEF Data Warehouse via unicefData R package (v3.2.0) on 2026-12-14. Data available at: https://sdmx.data.unicef.org/

## Citation

If you use this package, please cite:

> Azevedo, Joao Pedro (2026). "unicefData: Unified access to UNICEF indicators across R, Python, and Stata." Mimeo, UNICEF Chief Statistician Office.

---

## Acknowledgments

This package was developed at the UNICEF Data and Analytics Section. The author gratefully acknowledges the collaboration of **Lucas Rodrigues**, **Yang Liu**, and **Karen Avanesian**, whose technical contributions and feedback were instrumental in the development of this package.

Special thanks to **Yves Jaques**, **Alberto Sibileau**, and **Daniele Olivotti** for designing and maintaining the UNICEF SDMX data warehouse infrastructure that makes this package possible.

Development was assisted by AI coding tools (GitHub Copilot, Claude). All code has been reviewed, tested, and validated by the package maintainers.

## Disclaimer

**This package is provided for research and analytical purposes.**

The `unicefData` package provides programmatic access to UNICEF's public data warehouse. While the author is affiliated with UNICEF, **this package is not an official UNICEF product and the statements in this documentation are the views of the author and do not necessarily reflect the policies or views of UNICEF**.

Data accessed through this package comes from the [UNICEF Data Warehouse](https://sdmx.data.unicef.org/). Users should verify critical data points against official UNICEF publications at [data.unicef.org](https://data.unicef.org/).

The designations employed and the presentation of material in this package do not imply the expression of any opinion whatsoever on the part of UNICEF concerning the legal status of any country, territory, city or area or of its authorities, or concerning the delimitation of its frontiers or boundaries.

---

## Author

**Joao Pedro Azevedo** ([@jpazvd](https://github.com/jpazvd))
Chief Statistician, UNICEF Data and Analytics Section
Email: jpazevedo@unicef.org
Website: [jpazvd.github.io](https://jpazvd.github.io/)

---

## License

MIT License - See [LICENSE](LICENSE)

## Support

- **GitHub Issues:** [github.com/unicef-drp/unicefData/issues](https://github.com/unicef-drp/unicefData/issues)
- **Help:** `?unicefData`
- **Vignettes:** `vignette("unicefData-introduction")`

## Contributing

See [CONTRIBUTING.md](../CONTRIBUTING.md) for detailed guidelines.
