# Query Status Codes

**Version:** 2.0 (unicefdata 3.0.0)
**Scope:** Cross-language specification for `unicefData()` / `unicefdata`, as implemented in Python, R and Stata 3.0.0. Each status below says which languages set it; the tests that pin them are listed at the end.

---

## What a caller gets

When a call returns an empty result, the caller needs to know **why**: "the indicator does not exist", "it exists but not for this country", "not for this year", "not for this selection". MCP tools and automated pipelines must tell these apart rather than read an empty frame as "no data".

Three outcomes are possible:

1. **An error.** An indicator that no dataflow serves (every dataflow answers 404), or a `dataflow` that does not exist, stops the call in all three languages: Python raises `SDMXNotFoundError`, R an error of class `unicef_not_found` (`e$indicator`, `e$tried_dataflows`, `e$dataflow`), Stata exits with r(677). A request that cannot be sent (a malformed `year` such as `"20x0"`, no indicator) is refused first: Python `InvalidRequestError` (a `ValueError`), R class `unicef_invalid_request`, Stata r(198).
2. **An empty result marked with a status.** Two statuses are set on every call, whenever they apply: `country_not_found` / `country_unknown` (the countries) and `filtered_to_empty` (a selection). The others need `diagnose`.
3. **Data**, with status `ok` under `diagnose`.

Where the status is stored:

| | Python | R | Stata |
|---|---|---|---|
| Status | `df.attrs["query_status"]` | `attr(df, "query_status")` | `r(query_status)`; `char _dta[unicefdata_query_status]` |
| Explanation | `df.attrs["message"]` | `attr(df, "message")` | `r(message)` |
| Told how | `UserWarning` | `warning()` | a note in the output |

---

## Status codes

✓ = set by that language; "diagnose" = only with `diagnose`.

| Code | Meaning | Python | R | Stata |
|------|---------|:---:|:---:|:---:|
| `ok` | Rows found | diagnose | diagnose | diagnose |
| `country_not_found` | The indicator is served, but has no rows for the requested countries in any year, and at least one requested code is in the shipped country or region list. "NT_ANT_HAZ_NE2: no data for FRA in any year; other countries have data for this indicator." | ✓ | ✓ | ✓ |
| `country_unknown` | The same, and none of the requested codes is in the shipped country list (`_unicefdata_countries.yaml`, the warehouse's CL_COUNTRY codelist) or region list (`_unicefdata_regions.yaml`, CL_WORLD_REGIONS): the code is the likelier problem | ✓ | ✓ | ✓ |
| `filtered_to_empty` | The data exist, but no row matches the requested disaggregation values (`wealth="Q9"`); the warning lists the values served. Also with `raw` | ✓ | ✓ | ✓ |
| `year_not_found` | Data for the country in other years, but not in the requested ones: a gap between rounds. `available_years`, `nearest_year`. "NT_ANT_HAZ_NE2: no data for BGD in 2009. There is data for BGD in 27 other years (1986-2022); the nearest is 2007." | ✓ (with years) | ✓ (with years) | ✓ (with years) |
| `year_beyond_range` | Every requested year is before the first or after the last year with data for the requested countries. `available_years`, `nearest_year`. "CME_MRY0T4: no data for BGD in 2035, which is outside the years with data for BGD (1950-2024); the nearest is 2024." | ✓ (with years) | ✓ (with years) | ✓ (with years) |
| `indicator_not_found` | A dataflow answered but returned no rows for the indicator at all (not a 404, which is the error above) | diagnose | diagnose | diagnose |
| `partial` | Several indicators requested; some returned data, others did not (`attrs["failed_indicators"]` says which) | diagnose | – | – |

An unknown code among known ones (`countries=["BGD", "ZZZ"]`) does not set a status: the known codes' data come back, and a warning names `ZZZ`. Unknown codes are always requested, because the warehouse adds codes between syncs; matching is case-insensitive (`bgd` = `BGD`).

No language sets an `error` status: network and server failures are errors (exceptions, R conditions, Stata return codes), not statuses.

Years with no data, without `diagnose`: the years go to the API, which answers 404 when they match nothing, for an indicator it has. That is not the "not found" error. The API may also answer with other countries' rows for those years, which the country filter then empties. In both cases all three fetch again without the years and filter them locally (Stata reruns the command with `diagnose`), and the empty result is marked as the table says, with `available_years` and `nearest_year` (the earlier year on a tie) and a warning in the same words in all three. The available years are those of the requested countries; a code with no data in any year keeps `country_not_found` or `country_unknown`.Python and R go on to the fallback dataflows first and return the empty result only if none has the years. Only an indicator that no dataflow serves, with or without years, is the error.

---

## Options that change the outcome

The same request can end differently with these options, in all three languages. The last column names the shared live cases in `tests/fixtures/selection_cases.txt` that pin each one.

| Option | What changes | Cases |
|---|---|---|
| `circa`, with a year | A year with no data returns the nearest year's rows instead of an empty result marked `year_not_found` or `year_beyond_range`. Each series and each indicator gets its own nearest year; for a range, the nearest year to each end. A country with no data in any year is still `country_not_found`. `circa` without a year is refused before any request (`InvalidRequestError`, `unicef_invalid_request`, r(198)) | Y01-Y08 |
| `raw` | A list of two or more years, `circa`, `latest` and `mrv` are refused before any request (`InvalidRequestError`, `unicef_invalid_request`, r(198)): `raw` returns the rows as served. A year or a range still applies. Before 3.1.0 R applied the four and Python and Stata skipped them without a word (#277) | C20-C24 |
| `diagnose` | Adds the statuses marked "diagnose" in the table above (`ok`, `indicator_not_found`, Python's `partial`) and `available_countries` | — |
| `fallback_dataflows=False` (Python), `fallback_dataflows = FALSE` (R), `nofallback` (Stata) | Only the dataflow asked for (or the first resolved) is tried: one that does not serve the indicator is the not-found error, not another dataflow's rows. A `dataflow` that does not exist is the same error with or without it | C08, C13 |
| Several indicators | The indicators with data come back, and each one without is warned about. When none has data, the result is empty with the last one's status. Python marks the first case `partial` under `diagnose` | C15-C17 |
| `latest`, `mrv` | Applied to the rows already returned, keeping the most recent of each series; they do not change the status of those rows | — |

---

## Additional metadata

| Field | Python | R | Stata | Present when |
|---|---|---|---|---|
| `query_status` | `attrs` | `attr` | `r()`, char | the table above |
| `message` | `attrs` | `attr` | `r(message)` | any status but `ok` |
| `available_countries` | `attrs` | `attr` | `r(available_countries)` | `country_not_found`, `country_unknown`, with `diagnose`: up to 20 codes that have data |
| `available_years` | `attrs` | `attr` | `r(available_years)` | `year_not_found`, `year_beyond_range` |
| `nearest_year` | `attrs` | `attr` | `r(nearest_year)` | `year_not_found`, `year_beyond_range` |
| `query_indicator`, `query_countries`, `query_year` | `attrs` | `attr` | `r(indicator)`, `r(countries)`, `r(start_year)` | Python and R: an empty result under `diagnose`; Stata: every call |
| `retrieved_at` | `attrs` | `attr` | `char _dta[unicefdata_retrieved_at]` | every call; ISO 8601 in UTC (`2026-12-03T12:22:57Z`). Stata writes UTC when its Python integration is set up (`set python_exec`), otherwise local time without an offset |

---

## Classification logic

```
unicefData(indicator, countries, year[, diagnose]):

0. Every dataflow answers 404              -> error (SDMXNotFoundError,
                                              unicef_not_found, r(677))

1. Fetch. Without diagnose the year filter goes to the server; with
   diagnose the data are fetched for every year and filtered here.

   -> no rows at all (diagnose)            -> indicator_not_found

2. Keep the requested countries (any case).
   -> no rows left
        none of the codes is in the shipped list -> country_unknown
        otherwise                                -> country_not_found
      with diagnose: available_countries = up to 20 codes with data

3. Apply the selections (sex, age, wealth, ...) and the defaults.
   -> no rows left                         -> filtered_to_empty

4. With a year (fetched again without it if steps 1-2 left no rows):
   filter the years for the requested countries.
   -> no rows, year outside the data range -> year_beyond_range
   -> no rows, year inside the range (gap) -> year_not_found
   -> rows                                 -> ok
```

Python's dataflow cascade stops at `filtered_to_empty` (another dataflow would not change the selection's answer) and keeps walking after `country_not_found` (another dataflow may serve those countries); if none does, the `country_not_found` / `country_unknown` frame is the answer.

---

## Examples

```python
# Python
df = unicefData("CME_MRY0T4", countries=["ZZZ"])
df.attrs["query_status"]   # "country_unknown"
df.attrs["message"]        # "CME_MRY0T4: no data for ZZZ, which is not in the country list ..."

df = unicefData("MNCH_CSEC", countries=["BRA"], year=2020, diagnose=True)
df.attrs["query_status"]   # "year_beyond_range"
df.attrs["available_years"], df.attrs["nearest_year"]
```

```r
# R
df <- unicefData("CME_MRY0T4", countries = "BGD", wealth = "Q9")
attr(df, "query_status")   # "filtered_to_empty"

df <- unicefData("MNCH_CSEC", countries = "BRA", year = 2020, diagnose = TRUE)
attr(df, "query_status")   # "year_beyond_range"
```

```stata
* Stata
unicefdata, indicator(CME_MRY0T4) countries(BGD) wealth(Q9) clear
display "`r(query_status)'"     // filtered_to_empty
display "`r(message)'"

unicefdata, indicator(MNCH_CSEC) countries(BRA) year(2020) diagnose clear
display "`r(query_status)'"     // year_beyond_range
display "`r(available_years)'"
```

---

## MCP integration

An MCP tool should pass `diagnose=True` and map the status to a structured answer:

```json
{
  "status": "year_beyond_range",
  "indicator": "MNCH_CSEC",
  "country": "BRA",
  "year": 2020,
  "available_years": [2015, 2016, 2017, 2018, 2019],
  "nearest_year": 2019,
  "message": "Year 2020 is outside the available data range for BRA. Data covers 2015-2019. Nearest: 2019."
}
```

so that the model can say "UNICEF has no C-section data for Brazil in 2020; the latest is 2019" instead of reading an empty result as a fact to fill in.

---

## Changes in 3.0.0

- `country_not_found` and `filtered_to_empty` are set without `diagnose` too, in all three languages, with a warning. Before, only Python set `filtered_to_empty` without `diagnose`, and Python raised `SDMXNotFoundError` for a country with no data.
- `country_unknown` is new: the requested codes are checked against the shipped country and region lists.
- Stata's `diagnose` sets `country_not_found` and `available_countries` (it reported `indicator_not_found`).
- R raises `unicef_not_found` for an indicator no dataflow serves (it warned and returned an empty tibble).
- Stata stamps `char _dta[unicefdata_retrieved_at]`, like Python's and R's `retrieved_at`.

## Tests

- Python: `tests/test_cli_alignment.py`, `tests/test_cascade_on_empty.py`, `tests/test_404_fallback.py`.
- R: `tests/testthat/test-cli-alignment.R` (ALIGN-01 to 10), `test-404-fallback.R`.
- Stata: QA DL-13, DL-19, DL-20, DL-21.
- All three, live: cases C01 to C06 of `tests/fixtures/selection_cases.txt` (the core columns, codes in any case, `country_unknown` and its warning, `filtered_to_empty`, an indicator no dataflow serves, `raw`), run by Python `test_selection_cases.py`, R `test-selection-cases.R` and Stata QA DL-15. `python scripts/parity.py` runs them in the three and prints one table.
