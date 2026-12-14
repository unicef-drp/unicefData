# unicefData

[![R-CMD-check](https://github.com/unicef-drp/unicefData/actions/workflows/check.yaml/badge.svg)](https://github.com/unicef-drp/unicefData/actions)
[![Python Tests](https://github.com/unicef-drp/unicefData/actions/workflows/python-tests.yaml/badge.svg)](https://github.com/unicef-drp/unicefData/actions)
[![Python 3.9+](https://img.shields.io/badge/python-3.9+-blue.svg)](https://www.python.org/downloads/)
[![PyPI version](https://badge.fury.io/py/unicefdata.svg)](https://pypi.org/project/unicefdata/)
[![Stata 14+](https://img.shields.io/badge/Stata-14+-1a5276.svg)](https://www.stata.com/)
[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](https://opensource.org/licenses/MIT)

**Trilingual R, Python, and Stata library for downloading UNICEF child welfare indicators via SDMX API**

The **unicefData** package provides lightweight, consistent interfaces to the [UNICEF SDMX Data Warehouse](https://sdmx.data.unicef.org/) in **R**, **Python**, and **Stata**. Fetch any indicator series by specifying its SDMX key, date range, and optional filters.

---

## Repository Structure

```
unicefData/
├── r/                  # R package (CRAN): R/, tests/testthat/, vignettes/, NEWS.md
├── python/             # Python package (PyPI): unicefdata/, tests/, CHANGELOG.md
├── stata/              # Stata package (SSC): src/, qa/ test suite, tests/, CHANGELOG.md
├── metadata/           # Live metadata tree shared by the three languages
├── tests/              # Shared fixtures and cross-language output tests
├── paper/              # The software paper (PDF)
├── docs/               # Documentation (start at docs/INDEX.md)
├── CHANGELOG.md        # Changelog for all three languages
├── CONTRIBUTING.md     # How to contribute and run the checks
└── README.md           # This file
```

The development repository also holds `scripts/` (the pre-merge gate, link
checks, parity) and `validation/`; they are not part of the public copy.

## Platform Documentation

| Platform | README | Changelog | Version |
|----------|--------|-----------|---------|
| **R** | [r/README.md](r/README.md) | [r/NEWS.md](r/NEWS.md) | 3.2.0 (GitHub); [CRAN](https://cran.r-project.org/package=unicefData) has 2.3.0 |
| **Python** | [python/README.md](python/README.md) | [python/CHANGELOG.md](python/CHANGELOG.md) | 3.2.0 ([PyPI](https://pypi.org/project/unicefdata/)) |
| **Stata** | [stata/README.md](stata/README.md) | [stata/CHANGELOG.md](stata/CHANGELOG.md) | 3.2.0 (GitHub); [SSC](https://ideas.repec.org/c/boc/bocode/s459598.html) has the February 2026 release |

## Repository Documentation

| Document | Purpose |
|----------|---------|
| [CHANGELOG.md](CHANGELOG.md) | Multi-language changelog overview |
| [CONTRIBUTING.md](CONTRIBUTING.md) | How to contribute (all languages) |
| [docs/](docs/INDEX.md) | Technical documentation index |
| [docs/ROADMAP.md](docs/ROADMAP.md) | Planned improvements, by release |

---

## Quick Start

All three platforms use **the same functions** with nearly identical parameters.

### Python

```python
from unicefdata import unicefData, search_indicators, list_categories

# Search for indicators
search_indicators("mortality")
list_categories()

# Fetch data (dataflow auto-detected)
df = unicefData(
    indicator="CME_MRY0T4",
    countries=["ALB", "USA", "BRA"],
    year="2015:2023"
)
```

### R

```r
library(unicefData)

# Search for indicators
search_indicators("mortality")
list_categories()

# Fetch data (dataflow auto-detected)
df <- unicefData(
  indicator = "CME_MRY0T4",
  countries = c("ALB", "USA", "BRA"),
  year = "2015:2023"
)
```

### Stata

```stata
* Search for indicators
unicefdata, search(mortality)
unicefdata, flows

* Fetch data (dataflow auto-detected)
unicefdata, indicator(CME_MRY0T4) countries(ALB USA BRA) year(2015:2023) clear
```

---

## Examples

The same eleven examples exist in R, Python and Stata: the same calls, with the same indicators, countries and years. Each one is rendered as a page showing every command, the output it produced and its figures, so you can read the syntax of each language side by side.

| # | Example | R | Python | Stata |
|---|---|---|---|---|
| 00 | Quick start | [page](r/examples/output/00_quick_start.md) | [page](python/examples/output/00_quick_start.md) | [page](stata/examples/output/00_quick_start.md) |
| 01 | Finding indicators | [page](r/examples/output/01_indicator_discovery.md) | [page](python/examples/output/01_indicator_discovery.md) | [page](stata/examples/output/01_indicator_discovery.md) |
| 02 | SDG indicators | [page](r/examples/output/02_sdg_indicators.md) | [page](python/examples/output/02_sdg_indicators.md) | [page](stata/examples/output/02_sdg_indicators.md) |
| 03 | Data formats (long, wide, latest, most recent values) | [page](r/examples/output/03_data_formats.md) | [page](python/examples/output/03_data_formats.md) | [page](stata/examples/output/03_data_formats.md) |
| 04 | Adding metadata (region, income group, indicator name) | [page](r/examples/output/04_metadata_options.md) | [page](python/examples/output/04_metadata_options.md) | [page](stata/examples/output/04_metadata_options.md) |
| 05 | Disaggregation (sex, wealth, residence) | [page](r/examples/output/05_disaggregation.md) | [page](python/examples/output/05_disaggregation.md) | [page](stata/examples/output/05_disaggregation.md) |
| 06 | Dataflow fallback | [page](r/examples/output/06_fallback.md) | [page](python/examples/output/06_fallback.md) | [page](stata/examples/output/06_fallback.md) |
| 07 | Country aggregates | [page](r/examples/output/07_country_aggregates.md) | [page](python/examples/output/07_country_aggregates.md) | [page](stata/examples/output/07_country_aggregates.md) |
| 08 | Figures | [page](r/examples/output/08_figures.md) | [page](python/examples/output/08_figures.md) | [page](stata/examples/output/08_figures.md) |
| 09 | Errors and empty results | [page](r/examples/output/09_errors_empty.md) | [page](python/examples/output/09_errors_empty.md) | [page](stata/examples/output/09_errors_empty.md) |
| 10 | What a result carries | [page](r/examples/output/10_result_contents.md) | [page](python/examples/output/10_result_contents.md) | [page](stata/examples/output/10_result_contents.md) |

The scripts are in [r/examples](r/examples/), [python/examples](python/examples/) and [stata/examples](stata/examples/), and each folder's README says how to render the pages again. Every step also saves the data behind it, and before the pages are updated a check confirms that the three languages returned the same rows and values. [docs/EXAMPLES.md](docs/EXAMPLES.md) defines the examples all three follow.

---

## Installation

### R

```r
remotes::install_github(
  "unicef-drp/unicefData",
  subdir = "r",
  upgrade = "never"
)
library(unicefData)
```

### Python

```bash
git clone https://github.com/unicef-drp/unicefData.git
cd unicefData/python
pip install -e .
```

### Stata

```stata
* Using github package (recommended)
net install github, from("https://haghish.github.io/github/")
github install unicef-drp/unicefData, package(stata)
```

See platform-specific READMEs for detailed installation options.

---

## Features

| Feature | R | Python | Stata |
|---------|:-:|:------:|:-----:|
| Unified API | `unicefData()` | `unicefData()` | `unicefdata` |
| Search indicators | `search_indicators()` | `search_indicators()` | `unicefdata, search()` |
| List categories | `list_categories()` | `list_categories()` | none; `unicefdata, flows` lists dataflows |
| Auto dataflow detection | ✅ | ✅ | ✅ |
| Filter by country, year, sex | ✅ | ✅ | ✅ |
| One selection rule for every disaggregation: one code, several, or `ALL`; `_T` by default | ✅ | ✅ | ✅ |
| Note naming the values a default left out | ✅ | ✅ | ✅ |
| Indicator and RDM metadata shown after a download (`nometadata`, `fullmetadata`) | ✅ | ✅ | ✅ |
| Wide/long formats | ✅ | ✅ | ✅ |
| Latest value per series | ✅ | ✅ | ✅ |
| MRV (most recent values) | ✅ | ✅ | ✅ |
| Circa (nearest year) | ✅ | ✅ | ✅ |
| Indicator card + RDM reference metadata | `unicefCard()` / `unicefDescribe()` | `info()` / `describe_indicator()` | `unicefdata, info()` / `unicefdata describe` |
| RDM-store refresh | `sync_rdm()` | CLI (`python -m unicefdata.run_sync`) | `unicefdata, sync(rdm)` |
| Add metadata (region, programme region, income, continent, WB/WHO region, SIDS/LDC/LLDC; labels + `_code` companions) | ✅ | ✅ | ✅ |
| Country aggregates, offline (memberships of UNICEF, WB, WHO, UNSD, ... aggregates) | `unicefCountryAggregates()` / `unicefAggregateMembers()` / `unicefListAggregates()` | `country_aggregates()` / `aggregate_members()` / `list_aggregates()` | `unicefdata aggregates` |
| 700+ indicators | ✅ | ✅ | ✅ |
| Automatic retries | ✅ | ✅ | ✅ |
| Cache management | `clear_unicef_cache()` | `clear_cache()` | `unicefdata, clearcache` |
| Timeout exceptions | ✅ | `SDMXTimeoutError` | ✅ |

---

## Core Parameters

| Parameter | Type | Description |
|-----------|------|-------------|
| `indicator` | string/vector | Indicator code(s), e.g., `"CME_MRY0T4"` |
| `countries` | vector | ISO3 codes, e.g., `["ALB", "USA"]`, or aggregate codes the warehouse publishes values for, e.g., `"UNICEF_SSA"`, `"WB_LMI"` |
| `year` | int/string | Single (`2020`), range (`"2015:2023"`), or list |
| `sex`, `age`, `wealth`, `residence`, `maternal_edu`, `education_level`, `disability` | string/vector | One code (`"F"`), several (`["Q1", "Q5"]`, `"Q1+Q5"`, `"Q1 Q5"`; any case), or `"ALL"`; omitted: the total `_T` (see below) |
| `format` | string | `"long"` (default), `"wide"`, `"wide_indicators"`, or `"wide_dimensions"` with `pivot` (Stata: `wide_dimensions(dims)`); `"wide_attributes"` is a deprecated alias. No wide format merges two observations into one cell (that is an error); two sources in one cell split the row by `data_source` |
| `latest` | boolean | Every row of each series' latest period (a series: a country, an indicator and its dimension values, `data_source` excepted); not with `mrv` |
| `mrv` | integer | Each series' N most recent periods |
| `circa` | boolean | Find closest available year |
| `nometadata` | boolean | Show only the indicator, dataflow and observations after a download |
| `fullmetadata` | boolean | Show every paragraph of the RDM sections after a download |

See platform READMEs for complete parameter documentation.

### Selections and defaults

Python, R and Stata (3.0.0) select disaggregations by one
rule, tested on the same live cases (`tests/fixtures/selection_cases.txt`):

- **A selection** keeps the codes asked for: one, several, or `ALL` for every
  value, the total included. Codes not served are dropped with a warning that
  lists the values served; if none is served the result is empty. A
  selection on a dimension the indicator does not have is ignored, with a
  warning.
- **No selection** keeps the total `_T` wherever it is served, for every
  dimension, whatever the indicator metadata says. Where `_T` is not served,
  age takes the first of `Y0T4 Y0T14 Y0T17 Y15T49 ALLAGE`, disability `PD`,
  and any other dimension keeps every value; when that leaves two rows for
  one country-year (two surveys, say), the warning `no_total_served` says so.
- **`latest`, `mrv` and `circa`** prefer, where the dataflow serves
  `data_source_priority` (MNCH, NUTRITION, CAUSE_OF_DEATH), the source marked
  `"1"` over another survey of the same calendar year, with the warning
  `source_priority_used` where that changed the rows returned.
- **When a default leaves values out**, a note says which and how to get them:

```
Note: CME_MRY0T4 - defaults applied; other values are available:
  sex: _T (default); also F M
  wealth: _T (default); also Q1 Q2 Q3 Q4 Q5
  Select them with the option, e.g. sex="F", or "ALL" for every value.
```

After a download all three show the indicator, the dataflow that served it,
its name, description and number of observations, then its RDM reference
metadata (definition, sector, SDG target, custodian, sources, and the first
paragraph of why it matters, concepts, computation method and limitations)
with links to the full record. `nometadata` shortens this to the indicator,
dataflow and observations; `fullmetadata` prints every paragraph.

### circa: the nearest year

`circa` returns, for each series, the observation nearest the year asked for.
It is for indicators measured by surveys, which have data only in some years.
The rule is the same in all three (3.0.0):

| | Python | R | Stata |
|---|---|---|---|
| Call | `year=2016, circa=True` | `year = 2016, circa = TRUE` | `year(2016) circa` |
| No year given | raises `InvalidRequestError` | error, class `unicef_invalid_request` | error r(198) |
| Which year each row is nearest | column `target_year` | column `target_year` | not kept |

- **A series is a country, an indicator and its dimension values,**
  `data_source` excepted. With `sex` set to ALL, F, M and _T each get their
  own nearest year. Two sources in the nearest year are both returned, with
  the warning `no_total_served`.
- **Every year is requested,** and the nearest is chosen among them. That is
  slower than an exact year. With a range (`2010:2020`), each end gets its
  nearest year; with a list, each year in it does. An observation nearest
  two of them appears once.
- **On a tie the earlier year wins,** as for `nearest_year`. Rows with no
  value are skipped.
- **The period is the survey's date,** not the year asked for: for stunting
  (NT_ANT_HAZ_NE2) in BGD, `2016` with circa returns 2015.917, a survey that
  ended in November 2015.
- **When the period returned is not in the year asked for,** the warning
  `circa_year_used` says so, with a hint such as `BGD 2016 -> 2015.917`. A
  country with no data in any year gives 0 rows and `country_not_found`, as
  without circa.

Before 3.0.0, `circa` worked only in Stata when the year itself had no data:
Python and R asked the API for that year alone and returned 0 rows marked
`year_not_found`. Python and R also kept one row per country and indicator,
whatever its sex or age, and Stata ended with r(2000) for a country with no
data. The shared cases Y01–Y08 in `tests/fixtures/selection_cases.txt` hold
the three to this rule.

### Errors, empty results and raw data

The three clients give the same answer here too (3.0.0):

| Case | Python | R | Stata |
|---|---|---|---|
| No dataflow serves the indicator | raises `SDMXNotFoundError` | error of class `unicef_not_found` | r(677) |
| Served, not for these countries | empty, `attrs["query_status"] = "country_not_found"`, warning | 0 rows, `attr(x, "query_status")`, warning | 0 obs, `r(query_status)`, note |
| A selection matches nothing | empty, `"filtered_to_empty"` | 0 rows, `"filtered_to_empty"` | 0 obs, `"filtered_to_empty"` |
| Several indicators, some with no rows | the others' rows, `"partial"`; `attrs["failed_indicators"]` gives each one's status and message | the same, `attr(x, "failed_indicators")` | the same, `r(n_failed)`, `r(failed_k_indicator)`, `r(failed_k_status)`, `r(failed_k_message)` |
| Rows, or no rows and no reason found | `"ok"`, or `"no_data"`; `query_status` is set on every call | the same | the same |
| Exact duplicate rows | dropped, warning; `keep_duplicates=True` keeps | dropped, warning; `keep_duplicates = TRUE` | dropped, note; `keepduplicates` |
| `raw` | served columns (`REF_AREA`, `TIME_PERIOD`, `OBS_VALUE`, ...); no default; countries, a year or a range, and your selections apply; a list of years, `circa`, `latest` and `mrv` are refused (an error) | the same | the same (lower case) |
| Silence the output | `quiet=True` | `quiet = TRUE` | `quietly unicefdata ...` |
| No requested code is in the shipped country or region list | empty, `"country_unknown"`, warning | the same | 0 obs, `"country_unknown"`, note |
| An unknown code among known ones | requested; a warning names it | the same | the same (a note) |
| Country codes in lower case (`bgd`) | matched | matched | matched |
| Why it is empty, in words | `attrs["message"]` | `attr(x, "message")` | `r(message)` |
| When the data came back | `attrs["retrieved_at"]` (UTC) | `attr(x, "retrieved_at")` (UTC) | `char _dta[unicefdata_retrieved_at]` (UTC with Python integration set up; else local) |

The lists are `_unicefdata_countries.yaml` (the warehouse's CL_COUNTRY
codelist, countries and aggregates) and `_unicefdata_regions.yaml`
(CL_WORLD_REGIONS, which adds a few aggregates such as `WB_MI`), shipped
with each client. Every status and where it is stored:
[docs/QUERY_STATUS_CODES.md](docs/QUERY_STATUS_CODES.md).

The shared cases cover these paths too. To run them in the three clients
and see one table, a case per row and a language per column:

```bash
python scripts/parity.py --rscript Rscript --stata /path/to/stata-mp
```

It calls the live API, takes a few minutes and exits with status 1 if a
case fails in any language (`--only python,r` skips Stata).

### What is printed, and where the metadata is kept

After a download all three print the same blocks, in this order: the
defaults note (when a default left values out), a summary (indicator,
dataflow, name, description, observations; with several indicators "Retrieved
N indicators from dataflow A, B" and the observations), then the RDM
reference metadata of each indicator.

| | Python | R | Stata |
|---|---|---|---|
| Summary and RDM block printed with | `print()` (stdout) | `message()` (stderr) | `display` |
| Short form: indicator, dataflow, observations | `nometadata=True` | `nometadata = TRUE` | `nometadata` |
| Every paragraph of the RDM sections | `fullmetadata=True` | `fullmetadata = TRUE` | `fullmetadata` |
| No RDM block, and no RDM record stored | `rdm_metadata=False` | `rdm_metadata = FALSE` | `nordmmeta` |
| Silence everything | `quiet=True` | `quiet = TRUE` or `suppressMessages()` | `quietly unicefdata ...` |
| More progress lines | `logging.basicConfig(level=logging.INFO)` | — | `verbose` |
| Label columns from the API | — (codes only) | `labels = "id"` (default), `"both"`, `"none"` | `labels(id)` (default), `both`, `none` |
| Tip printed for the indicator card | `info("CODE")` | `unicefInfo("CODE")` | `unicefdata, info(CODE)` (clickable) |
| Tip printed for the full RDM record | `describe_indicator("CODE")` (prints the record, returns a dict) | `unicefDescribe("CODE")` | `unicefdata describe, indicator(CODE)` |

What is kept with the data, for later use:

| Kept | Python `df.attrs[...]` | R `attr(df, ...)` | Stata |
|---|---|---|---|
| RDM record of each indicator (definition, sector, domain, custodian, sources, SDG target, flags, rationale, concepts, method, limitations) | `"rdm_metadata"` (a dict per code) | `"rdm_metadata"` (a list per code) | `char _dta[rdm_<field>_<code>]` (`char list _dta[]`) |
| Why the result is empty | `"query_status"`, `"message"` | `"query_status"`, `"message"` | `r(query_status)`, `r(message)`, `char _dta[unicefdata_query_status]` |
| Years with data, nearest year (year misses) | `"available_years"`, `"nearest_year"` | the same | `r(available_years)`, `r(nearest_year)` |
| Countries with data (`diagnose`) | `"available_countries"` | the same | `r(available_countries)` |
| Dataflow(s) that served the data | `"dataflow"` (one indicator), `"dataflows"` (a list, several) | `"dataflow"` (a vector, several) | `r(dataflow)`, `char _dta[unicefdata_dataflow]` |
| When the data came back (UTC) | `"retrieved_at"` | `"retrieved_at"` | `char _dta[unicefdata_retrieved_at]` |
| The call | with an empty result: `"query_indicator"`, `"query_countries"`, `"query_year"` | the same | `char _dta[unicefdata_syntax]`, `_dta[unicefdata_version]` |
| The defaults notes | `"defaults_note"` (one indicator), `"defaults_notes"` (a list, several) | not kept | not kept |
| Several indicators: why each one with no rows has none | `"failed_indicators"` | `"failed_indicators"` | `r(n_failed)`, `r(failed_k_*)` |
| Warnings with a code (code, message, hint) | `"warnings"` | `"warnings"` | `r(n_warnings)`, `r(warning_codes)`, `r(warning_k_*)`, `char _dta[unicefdata_warnings]` |
| Indicator name, description (one indicator) | the `indicator_name` column; the description in the summary | the `indicator_name` column; also `"indicator_definition"`, `"indicator_custodian"` (from the RDM record) | the `indicator_name` variable; `r(indicator_name)`, `r(indicator_description)`, `char value[name]` |

pandas does not promise to keep `attrs` through every operation: read them
right after the call. Stata's `r()` lasts until the next r-class command;
the chars are saved with the dataset (`nochar` writes none).

### How errors and warnings are raised and shown

An **error** stops the call; a **warning** (Stata: a note) comes with a
result, often an empty one, and says why. The words are the same in all
three.

| What happened | Python | R | Stata |
|---|---|---|---|
| No dataflow serves the indicator, or `dataflow()` does not exist | raises `SDMXNotFoundError` | error, class `unicef_not_found` | error r(677) |
| Malformed request (year `20x0`, no indicator; `latest` with `mrv`; an unknown format, `wide_dimensions` with no pivot; `raw` with a list of years, `circa`, `latest` or `mrv`) | raises `InvalidRequestError` | error, class `unicef_invalid_request` | error r(198) |
| A subnational dataflow (named, or the indicator's first) without `subnational` | raises `InvalidRequestError` | error, class `unicef_invalid_request` | error r(198) |
| Two different observations for one cell of a wide format | raises `InvalidRequestError`, naming the cells | error, class `unicef_invalid_request` | error r(198) |
| Server or connection failure (no connection, a 5xx, a 429 rate limit) | after the retries, raises `SDMXServerError` (`SDMXUnavailableError` for a 503); a timeout raises `SDMXTimeoutError` | error (from `httr`, class `http_<code>`) | error with the request's own code (r(631) for a refused connection) and "Request failed", not r(677) |
| No dataflow tried has a schema shipped with the package | — | — | error r(601) |
| No data in the years (`year_not_found`, `year_beyond_range`) | `UserWarning`, empty frame | `warning()`, 0 rows | note, 0 obs, rc 0 |
| Served, not for these countries (`country_not_found`, `country_unknown`) | `UserWarning`, empty frame | `warning()`, 0 rows | note, 0 obs, rc 0 |
| A code not in the shipped country list, among known ones | `UserWarning` | `warning()` | note |
| A selected code not served (`wealth="Q9"`) | `UserWarning`; none served: empty, `filtered_to_empty` | `warning()`; the same | note (in red when nothing is left); the same |
| A selection on a dimension the indicator lacks | `UserWarning` | `warning()` | note |
| A default left values out | `DefaultsAppliedWarning` | `message()` | note |
| Exact duplicate rows dropped | `UserWarning` | `warning()` | note |
| Several indicators, one with no rows | a `UserWarning` for it; the others' rows kept, `partial`; one served by no dataflow is `indicator_not_served`, one skipped for a subnational first dataflow `subnational_required` | a `warning()` for it; the same | a note for it; the same |
| Two rows for one country-year that differ only in a dimension with no total (`data_source`, ...) | `UserWarning` (`no_total_served`) | `warning()` | note |
| `circa` returned another year than asked | `UserWarning` (`circa_year_used`) | `warning()` | note |
| `latest`, `mrv` or `circa` took the preferred source of a year over another | `UserWarning` (`source_priority_used`) | `warning()` | note |

Each warning with a code (`filter_not_served`, `dimension_absent`,
`no_total_served`, `circa_year_used`, `source_priority_used`,
`indicator_not_served`, `subnational_required`) is also kept with the result:
Python `attrs["warnings"]` and R `attr(x, "warnings")` (code, message, hint),
Stata `r(warning_codes)` and `r(warning_k_*)`.

How they appear on the screen:

- **Python:** exceptions end the call with a traceback. Warnings go to
  stderr as `<file>:<line>: UserWarning: <message>`, by default once per
  message and place in a session (Python's warning filter;
  `warnings.simplefilter("always")` shows every one). Filter them by class:
  `DefaultsAppliedWarning` for the defaults note; `quiet=True` drops it.
- **R:** errors end the call (`tryCatch(..., unicef_not_found = function(e) ...)`
  catches one by class). Warnings are collected and printed after the call
  returns, under `Warning message(s):`, so they come after the summary;
  `withCallingHandlers()` or `suppressWarnings()` handle them. The summary
  and the defaults note are messages, which `suppressMessages()` silences.
- **Stata:** an error prints in red and sets the return code (`capture`
  keeps going, `_rc` holds it; `noerror` prints nothing and sets
  `r(success)` 0 and `r(successcode)`). Notes are plain text lines starting
  `Note:`, printed before the summary, and the reason is also in
  `r(query_status)` and `r(message)`.

### Output columns

The options have the same names in all three (`sex`, `age`, `wealth`,
`residence`, `maternal_edu`, `education_level`, `disability`; Python also
takes `wealth_quintile` and `disability_status`). The columns that come back (measured on NT_ANT_HAZ_NE2 and CME_MRY0T4 for
BGD with every value selected, 3 Dec 2026):

| Columns | Python | R | Stata |
|---|---|---|---|
| `iso3 country period geo_type indicator value unit sex age wealth_quintile residence maternal_edu_lvl lower_bound upper_bound obs_status data_source` | yes | yes | yes, those the data serve |
| `data_source_priority` (MNCH, NUTRITION, CAUSE_OF_DEATH), after `data_source` | yes | yes | yes |
| `indicator_name` (filled from the shipped metadata) | yes | yes | yes |
| `unit_name obs_status_name ref_period country_notes` | yes | yes | no |
| A dimension the indicator does not have (`age` for CME_MRY0T4) | a column of missing values | the same | no variable |
| Other dimensions and attributes served (`head_of_house`, `reporting_lvl`, `std_err`, `freq_coll`, ...) | not returned | not returned | kept |

With `raw`, all three keep the names the API serves (`REF_AREA`,
`WEALTH_QUINTILE`, ...; Stata in lower case). R and Python have no
`attributes()` option: the selection options do the same job
(`wealth = c("_T", "Q1", "Q5")` keeps the rows Stata's
`wealth(ALL) attributes(_T _Q1 _Q5)` keeps).

---

## Available Categories

| Category | Count | Description |
|----------|------:|-------------|
| NUTRITION | 112 | Stunting, wasting, etc. |
| CAUSE_OF_DEATH | 83 | Causes of death |
| CHILD_RELATED_SDG | 77 | SDG targets |
| EDUCATION_UIS_SDG | 75 | Education (UIS SDG indicators) |
| WASH_HOUSEHOLDS | 64 | Water & Sanitation |
| PT | 55 | Child Protection |
| GLOBAL_DATAFLOW | 52 | Codes whose prefix maps to no other category |
| CHLD_PVTY | 43 | Child Poverty |
| HIV_AIDS | 41 | HIV/AIDS |
| CME | 39 | Child Mortality |
| MNCH | 38 | Maternal & Child Health |
| IMMUNISATION | 20 | Immunization |

Use `list_categories()` for the complete list (821 indicators across 19 categories in the shipped metadata).

---

## Common Indicators

| Indicator | Dataflow | Description |
|-----------|----------|-------------|
| `CME_MRY0T4` | CME | Under-5 mortality rate |
| `CME_MRM0` | CME | Neonatal mortality rate |
| `NT_ANT_HAZ_NE2_MOD` | NUTRITION | Stunting prevalence |
| `IM_DTP3` | IMMUNISATION | DTP3 coverage |
| `IM_MCV1` | IMMUNISATION | Measles coverage |
| `WS_PPL_W-SM` | WASH_HOUSEHOLDS | Safely managed water |
| `PT_CHLD_Y0T4_REG` | PT | Birth registration |

---

## CRAN Submission (R)

The R package is in the `r/` directory. CRAN has 2.3.0; 3.x is not on CRAN
yet:

```r
# Navigate to the R package (from the repository root)
setwd("r")

# Final validation
devtools::check(args = "--as-cran")
# The last check recorded (for 3.0.0): 0 errors | 0 warnings | 1 note (see r/cran-comments.md)

# Test on win-builder (Windows, R-devel and R-release)
devtools::check_win_devel()
devtools::check_win_release()

# Build package
devtools::build()

# Submit to CRAN (interactive)
devtools::release()
```

See [r/cran-comments.md](r/cran-comments.md) for the notes prepared for the last submission (written for 3.0.0).

---

## Earlier releases (v1.5.2 to v2.3.0)

### v2.3.0 (2026-02-18) — Stata only

- Frame-based discovery caching: indicator search parsed once per session, subsequent `search()` calls near-instantaneous (Stata 16+)
- New `nocache` option and automatic cache invalidation on `unicefdata_sync`
- Archived vestigial wbopendata helper programs
- Bug fixes from v2.2.1 code review (4 high-priority fixes, 7 cleanup items)

### v2.2.0 (2026-02-15)

**Cross-Platform Testing Infrastructure**

- **328+ automated tests** across 11 test families (unit, integration, deterministic, sync-pipeline, discovery, error-conditions, transformations, cross-language, API-mock, regression, smoke)
- **Deterministic fixture system**: Single `tests/fixtures.zip` source with automated extraction via git hooks
- **Full CI matrix**: R (devel/release/oldrel × Ubuntu/macOS/Windows), Python 3.9-3.11, YAML validation
- **R testthat suite**: 5 new test files (transformations, deterministic, discovery, sync-pipeline, error-conditions)
- **Bug fixes**: Category resolution fallback in R, indicator validation in Python, retry logic improvements
- **Documentation**: Cross-platform testing framework paper, test audit, versioning policy

### v2.1.0 (2026-02-07)

**Cross-Language Quality & Testing**

- **Cache management APIs**: `clear_cache()` (Python), `clear_unicef_cache()` (R), `clearcache` (Stata)
- **Error handling improvements**: Configurable timeouts with `SDMXTimeoutError` (Python), fixed `apply_circa()` NA handling (R)
- **Portability**: Removed all hardcoded paths; R uses `system.file()`, Stata uses 3-tier resolution
- **Error context**: All 404 errors now show which dataflows were tried
- **Cross-language test suite**: 39 shared fixture tests (Python 14, R 13, Stata 12)
- **YAML schema documentation**: Comprehensive format reference for all 7 YAML file types

### v2.0.0 (2026-01-31)

**Major Quality Milestone**

- **SYNC-02 fix**: Resolved critical metadata enrichment bug
- **100% test coverage**: R (26), Python (28), Stata (38/38)
- **Cross-platform parity**: All platforms aligned

### v1.5.2 (2026-01-07)

- Fixed 404 fallback behavior
- Added dynamic User-Agent strings
- Added comprehensive test coverage

See [CHANGELOG.md](CHANGELOG.md) for the complete changelog, and each language's own: [r/NEWS.md](r/NEWS.md), [python/CHANGELOG.md](python/CHANGELOG.md), [stata/CHANGELOG.md](stata/CHANGELOG.md).

---

## Metadata Synchronization

The package automatically downloads and caches indicator metadata on first use. Cache refreshes every 30 days.

### Manual Refresh

**Stata:**
```stata
unicefdata_refresh_all, verbose
```

**Python:**
```python
from unicefdata.indicator_registry import refresh_indicator_cache
refresh_indicator_cache()
```

**R:**
```r
refresh_indicator_cache()
```

### Clear Cache

**Python:**
```python
from unicefdata import clear_cache
clear_cache()  # Clears all 8 in-memory caches, reloads YAML
```

**R:**
```r
clear_unicef_cache()  # Clears all 8 cache layers, reloads YAML
```

**Stata:**
```stata
unicefdata, clearcache
```

### Country Aggregates Store

The country-to-aggregate memberships behind `add_metadata` / `addmeta`,
`geo_type` and the `aggregates` functions ship as
`_unicefdata_country_aggregates.yaml` (UNICEF DAPM's
Country-and-Region-Metadata ETL). Refresh and mirror it into all three trees
from Python:

```bash
python -m unicefdata.crm_client            # auto source: ETL DB artifact (token) or Solr
python -m unicefdata.crm_client --report   # also show how it differs from the embedded tables
```

An installed package picks up a newer shipped store without reinstalling:
R `sync_country_aggregates()`, Python `sync_country_aggregates()`, Stata
`unicefdata, sync(aggregates)`.

### Regenerating the shipped metadata

Maintainers regenerate the metadata the packages ship with
`python -m unicefdata.run_sync`, R `sync_all_metadata()` and Stata
`unicefdata_sync`; a weekly workflow refreshes it and opens a pull request.
See [docs/METADATA_GENERATION_GUIDE.md](docs/METADATA_GENERATION_GUIDE.md)
for the files, the trees and the commands.

---

## Testing & Validation

Each language has its own suite: over 900 Python test functions
(`python/tests`), about 480 R `test_that()` blocks in 47 files
(`r/tests/testthat`), and about 140 Stata QA tests in 17 families
(`stata/qa/run_tests.do`: CIRCA, DATA, DET, DISC, DL, EDGE, ENV, ERR, EXT,
META, MULTI, PERF, REGR, SYNC, TIER, TRANS, XPLAT). Most run offline on
fixtures; some call the live API.

### Run Tests

**Python** (after `pip install -e ".[dev]"`):
```bash
cd python && pytest tests/ -v
```

**R** (from `r/`):
```r
testthat::test_dir("tests/testthat/")
```

**Stata** (from `stata/qa`, which `run_tests.do` requires):
```stata
cd stata/qa
do run_tests.do
```

See [CONTRIBUTING.md](CONTRIBUTING.md) for how to run the tests, including the
local gate that runs all three languages before a merge.

### Fixture Infrastructure

Shared test fixtures (API responses, expected outputs, metadata samples) are
committed under `tests/fixtures/`. The deterministic CSV fixtures live in one
archive, `stata/qa/fixtures/fixtures.zip`;
`scripts/prepare_r_test_fixtures.py` extracts the ones the R tests need.

### Cross-Platform Validation

```bash
cd validation
python run_validation.py --limit 10 --languages python r stata
```

The validation scripts and their documentation are in `validation/` (development repository).

---

## Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md) for full guidelines.

1. **Report bugs** — Open an [issue](https://github.com/unicef-drp/unicefData/issues)
2. **Request features** — Suggest new indicators or functionality
3. **Submit code** — Fork, create branch, open pull request

### Development Setup

```bash
git clone https://github.com/unicef-drp/unicefData.git
cd unicefData
git config core.hooksPath .githooks    # pre-commit check of r/ directory casing

# Python
cd python && pip install -e ".[dev]"

# R (in RStudio, from the repository root)
devtools::load_all("r")

# Stata
net install unicefdata, from("<path-to-checkout>/stata") replace
```

See [CONTRIBUTING.md](CONTRIBUTING.md) for setup and the checks to run across
all three platforms.

---

## Links

- **UNICEF Data Portal:** https://data.unicef.org/
- **SDMX API Docs:** https://data.unicef.org/sdmx-api-documentation/
- **GitHub:** https://github.com/unicef-drp/unicefData
- **Issues:** https://github.com/unicef-drp/unicefData/issues

---

## Acknowledgments

This trilingual package ecosystem was developed at the UNICEF Data and Analytics Section. The author gratefully acknowledges the collaboration of **Lucas Rodrigues**, **Yang Liu**, and **Karen Avanesian**, whose technical contributions and feedback were instrumental in the development of this comprehensive data access library.

Special thanks to **Yves Jaques**, **Alberto Sibileau**, and **Daniele Olivotti** for designing and maintaining the UNICEF SDMX data warehouse infrastructure that makes this package possible.

The author also acknowledges the **UNICEF database managers** and technical teams who ensure data quality, as well as the country office staff and National Statistical Offices whose data collection efforts make this work possible.

Development of this package was supported by UNICEF institutional funding for data infrastructure and statistical capacity building. The author also acknowledges UNICEF colleagues who provided testing and feedback during development, as well as the broader open-source communities across R, Python, and Stata.

---

## Disclaimer

**This package is provided for research and analytical purposes.**

The `unicefData` package provides programmatic access to UNICEF's public data warehouse. While the author is affiliated with UNICEF, **this package is not an official UNICEF product and the statements in this documentation are the views of the author and do not necessarily reflect the policies or views of UNICEF**.

Data accessed through this package comes from the [UNICEF Data Warehouse](https://sdmx.data.unicef.org/). Users should verify critical data points against official UNICEF publications at [data.unicef.org](https://data.unicef.org/).

This software is provided "as is", without warranty of any kind, express or implied, including but not limited to the warranties of merchantability, fitness for a particular purpose and noninfringement. In no event shall the authors or UNICEF be liable for any claim, damages or other liability arising from the use of this software.

The designations employed and the presentation of material in this package do not imply the expression of any opinion whatsoever on the part of UNICEF concerning the legal status of any country, territory, city or area or of its authorities, or concerning the delimitation of its frontiers or boundaries.

---

## Data Citation and Provenance

**Important Note on Data Vintages**

Official statistics are subject to revisions as new information becomes available and estimation methodologies improve. UNICEF indicators are regularly updated based on new surveys, censuses, and improved modeling techniques. Historical values may be revised retroactively to reflect better information or methodological improvements.

**For reproducible research and proper data attribution, users should:**

1. **Document the indicator code** - Specify the exact SDMX indicator code(s) used (e.g., `CME_MRY0T4`)
2. **Record the download date** - Note when data was accessed (e.g., "Data downloaded: 2026-02-09")
3. **Cite the data source** - Reference both the package and the UNICEF Data Warehouse
4. **Archive your dataset** - Save a copy of the exact data used in your analysis

**Example citations for data used in research:**

- **R**: `Under-5 mortality data (indicator: CME_MRY0T4) accessed from UNICEF Data Warehouse via unicefData R package (v3.2.0) on 2026-12-14. Data available at: https://sdmx.data.unicef.org/`
- **Python**: `Under-5 mortality data (indicator: CME_MRY0T4) accessed from UNICEF Data Warehouse via unicefData Python package (v3.2.0) on 2026-12-14. Data available at: https://sdmx.data.unicef.org/`
- **Stata**: `Under-5 mortality data (indicator: CME_MRY0T4) accessed from UNICEF Data Warehouse via unicefData Stata package (v3.2.0) on 2026-12-14. Data available at: https://sdmx.data.unicef.org/`

This practice ensures that others can verify your results and understand any differences that may arise from data updates. For official UNICEF statistics in publications, always cross-reference with the current version at [data.unicef.org](https://data.unicef.org/).

---

## Citation

If you use this package in published work, please cite:

> Azevedo, J.P. (2026). "unicefdata: Unified access to UNICEF indicators
> across R, Python, and Stata." *Working paper*.
> URL: https://github.com/unicef-drp/unicefData

```bibtex
@article{azevedo2026unicefdata,
  title     = {unicefdata: Unified access to {UNICEF} indicators across {R}, {Python}, and {Stata}},
  author    = {Azevedo, Joao Pedro},
  year      = {2026},
  note      = {Working paper},
  url       = {https://github.com/unicef-drp/unicefData}
}
```

---

## Development

Development assisted by AI coding tools (GitHub Copilot, Claude). All code reviewed and validated by maintainers.

---

## Author

**Joao Pedro Azevedo** ([@jpazvd](https://github.com/jpazvd))
Chief Statistician, UNICEF Data and Analytics Section

---

## License

MIT License — See [LICENSE](LICENSE)
