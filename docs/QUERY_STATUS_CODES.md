# Query Status Codes

**Version:** 2.1 (unicefdata 3.2.0)
**Scope:** Cross-language specification for `unicefData()` / `unicefdata`, as implemented in Python, R and Stata in 3.2.0. Each status below says which languages set it; the tests that pin them are listed at the end.

---

## What a caller gets

When a call returns an empty result, the caller needs to know **why**: "the indicator does not exist", "it exists but not for this country", "not for this year", "not for this selection". MCP tools and automated pipelines must tell these apart rather than read an empty frame as "no data".

Three outcomes are possible:

1. **An error.** An indicator that no dataflow serves (every dataflow answers 404), or a `dataflow` that does not exist, stops the call in all three languages (with several indicators, only when none of them returns rows: the error then names each one no dataflow serves; #467): Python raises `SDMXNotFoundError`, R an error of class `unicef_not_found` (`e$indicator`, `e$tried_dataflows`, `e$dataflow`), Stata exits with r(677). A request that cannot be sent is refused first: a malformed `year` such as `"20x0"`, no indicator, an argument outside its allowed values, `wide_dimensions` with no `pivot` or an attribute in it, `latest` with `mrv`, `raw` with `circa`, `latest`, `mrv` or a list of years, or a subnational dataflow without `subnational`. So is, after the download, a wide format that would put two observations in one cell. The error is Python `InvalidRequestError` (a `ValueError`), R class `unicef_invalid_request`, Stata r(198). A failed request (not a 404: a server error, no connection) is an error too, with several indicators also when the others returned rows (#467).
2. **An empty result marked with a status**, on every call: `country_not_found` / `country_unknown` (the countries), `filtered_to_empty` (a selection), the year statuses when a year was requested, and `no_data` for any other empty result, whose cause only `diagnose` can tell. With `diagnose`, `indicator_not_found` where it applies.
3. **Data**, with status `ok`, or `partial` when some of several indicators returned none (`failed_indicators` gives each one's status), on every call (#467).

Where the status is stored:

| | Python | R | Stata |
|---|---|---|---|
| Status | `df.attrs["query_status"]` | `attr(df, "query_status")` | `r(query_status)`; `char _dta[unicefdata_query_status]` (not written for `ok`) |
| Explanation | `df.attrs["message"]` | `attr(df, "message")` | `r(message)` |
| Told how | `UserWarning` | `warning()` | a note in the output |

---

## Status codes

✓ = set by that language; "diagnose" = only with `diagnose`.

| Code | Meaning | Python | R | Stata |
|------|---------|:---:|:---:|:---:|
| `ok` | Rows found | ✓ | ✓ | ✓ |
| `country_not_found` | The indicator is served, but has no rows for the requested countries in any year, and at least one requested code is in the shipped country or region list. "NT_ANT_HAZ_NE2: no data for FRA in any year; other countries have data for this indicator." | ✓ | ✓ | ✓ |
| `country_unknown` | The same, and none of the requested codes is in the shipped country list (`_unicefdata_countries.yaml`, the warehouse's CL_COUNTRY codelist) or region list (`_unicefdata_regions.yaml`, CL_WORLD_REGIONS): the code is the likelier problem | ✓ | ✓ | ✓ |
| `filtered_to_empty` | The data exist, but no row matches the requested disaggregation values (`wealth="Q9"`); the warning lists the values served. Also with `raw` | ✓ | ✓ | ✓ |
| `year_not_found` | Data for the country in other years, but not in the requested ones: a gap between rounds. `available_years`, `nearest_year`. "NT_ANT_HAZ_NE2: no data for BGD in 2009. There is data for BGD in 27 other years (1986-2022); the nearest is 2007." | ✓ (with years) | ✓ (with years) | ✓ (with years) |
| `year_beyond_range` | Every requested year is before the first or after the last year with data for the requested countries. `available_years`, `nearest_year`. "CME_MRY0T4: no data for BGD in 2035, which is outside the years with data for BGD (1950-2024); the nearest is 2024." | ✓ (with years) | ✓ (with years) | ✓ (with years) |
| `indicator_not_found` | A dataflow answered but returned no rows for the indicator at all (not a 404, which is the error above) | diagnose | diagnose | diagnose |
| `partial` | Several indicators requested; some returned data, others did not. `failed_indicators` gives each one its own status: one of the above, or the two below (Python `attrs["failed_indicators"]`, R `attr(df, "failed_indicators")`, Stata `r(n_failed)`, `r(failed_<k>_indicator)`, `r(failed_<k>_status)`, `r(failed_<k>_message)`) | ✓ | ✓ | ✓ |
| `no_data` | An empty result whose cause only the `diagnose` probe could tell (with `diagnose`, `indicator_not_found` or another status instead) | ✓ | ✓ | ✓ |
| `indicator_not_served` | Several indicators: an entry of `failed_indicators` only, never the call's status. No dataflow tried serves that indicator; the others' rows are returned, and the warning `indicator_not_served` names it with the dataflows tried | ✓ | ✓ | ✓ |
| `subnational_required` | Several indicators: an entry of `failed_indicators` only. The indicator was skipped, as its first dataflow is subnational and `subnational` was not given; the warning `subnational_required` says to add it | ✓ | ✓ | ✓ |

An unknown code among known ones (`countries=["BGD", "ZZZ"]`) does not change the status (`ok` when the known codes have rows): the known codes' data come back, and a warning names `ZZZ`. Unknown codes are always requested, because the warehouse adds codes between syncs; matching is case-insensitive (`bgd` = `BGD`).

No language sets an `error` status: network and server failures are errors (exceptions, R conditions, Stata return codes), not statuses.

Years with no data, without `diagnose`: the years go to the API, which answers 404 when they match nothing, for an indicator it has. That is not the "not found" error. The API may also answer with other countries' rows for those years, which the country filter then empties. In both cases all three fetch again without the years and filter them locally (Stata reruns the command with `diagnose`), and the empty result is marked as the table says, with `available_years` and `nearest_year` (the earlier year on a tie) and a warning in the same words in all three. The available years are those of the requested countries; a code with no data in any year keeps `country_not_found` or `country_unknown`.Python and R go on to the fallback dataflows first and return the empty result only if none has the years. Only an indicator that no dataflow serves, with or without years, is the error.

---

## Options that change the outcome

The same request can end differently with these options, in all three languages. The last column names the shared live cases in `tests/fixtures/selection_cases.txt` that pin each one.

| Option | What changes | Cases |
|---|---|---|
| `circa`, with a year | A year with no data returns the nearest year's rows instead of an empty result marked `year_not_found` or `year_beyond_range`. Each series and each indicator gets its own nearest year; for a range, the nearest year to each end. Every row of the nearest period is kept (two sources both come back), and in a calendar year a row with `data_source_priority` 1 is taken over 0. The warning `circa_year_used` names each substitution. A country with no data in any year is still `country_not_found`. `circa` without a year is refused before any request (`InvalidRequestError`, `unicef_invalid_request`, r(198)) | Y01-Y08 |
| `raw` | A list of two or more years, `circa`, `latest` and `mrv` are refused before any request (`InvalidRequestError`, `unicef_invalid_request`, r(198)): `raw` returns the rows as served. A year or a range still applies. Before 3.1.0 R applied the four and Python and Stata skipped them without a word (#277) | C20-C24 |
| `diagnose` | Adds the probe: `indicator_not_found` (otherwise such a result is `no_data`) and `available_countries` | — |
| `fallback_dataflows=False` (Python), `fallback_dataflows = FALSE` (R), `nofallback` (Stata) | Only the dataflow asked for (or the first resolved) is tried: one that does not serve the indicator is the not-found error, not another dataflow's rows. A `dataflow` that does not exist is the same error with or without it | C08, C13 |
| Without `subnational=True` (Python), `subnational = TRUE` (R), `subnational` (Stata) | A subnational first dataflow (id ending `_SUBNAT`, `_SUB` or `_SUBNATIONAL`, or containing `_SUBNAT_`) is refused before any request (`InvalidRequestError`, `unicef_invalid_request`, r(198)); among several indicators that one is skipped with a warning (Stata: a note), and the call is refused when every one is skipped; the cascade leaves subnational dataflows out. Through 3.1.0 only Stata had the rule | K02, K03 |
| Several indicators | The indicators with data come back, status `partial`, and each one without is warned about and has its own entry in `failed_indicators`: one no dataflow serves is `indicator_not_served` (a warning with that code), one skipped for a subnational first dataflow `subnational_required`. When none has data: the not-found error if one or more is served by no dataflow, naming each one; otherwise an empty result with the last one's status. A failed request is an error whatever the others returned. On every call, in all three (#467; before, Python marked `partial` only under `diagnose`, R and Stata never) | C15-C17 (and conformance case GET-K05) |
| `latest`, `mrv` | Applied to the rows already returned, so they do not change the status. A series is a country, an indicator and every dimension present but `data_source`. `latest` keeps every row of each series' latest period with a value, `mrv` every row of its n most recent periods: two sources in one year are both kept, and `no_total_served` says so. In a calendar year, a row with `data_source_priority` 1 is taken over 0 (`source_priority_used`). Together they are refused before any request (`InvalidRequestError`, `unicef_invalid_request`, r(198); #479) | (conformance case GET-N11) |

---

## Additional metadata

| Field | Python | R | Stata | Present when |
|---|---|---|---|---|
| `query_status` | `attrs` | `attr` | `r()`, char | the table above |
| `message` | `attrs` | `attr` | `r(message)` | any status but `ok` |
| `available_countries` | `attrs` | `attr` | `r(available_countries)` | `country_not_found`, `country_unknown`, with `diagnose`: up to 20 codes that have data |
| `available_years` | `attrs` | `attr` | `r(available_years)` | `year_not_found`, `year_beyond_range` |
| `nearest_year` | `attrs` | `attr` | `r(nearest_year)` | `year_not_found`, `year_beyond_range` |
| `query_indicator`, `query_countries`, `query_year` | `attrs` | `attr` | `r(indicator)`, `r(countries)`, `r(start_year)` | Python: a year status (with or without `diagnose`), and an empty result under `diagnose`; `query_indicator` also on `no_data`. R: `query_year` on a year status, all three on an empty result under `diagnose`. Stata: every call |
| `failed_indicators` | `attrs` | `attr` | `r(n_failed)`, `r(failed_<k>_indicator)`, `r(failed_<k>_status)`, `r(failed_<k>_message)` | `partial`, or an empty result of several indicators |
| `warnings` | `attrs` (a list of `code`, `message`, `hint`) | `attr` (a data frame with those columns) | `r(n_warnings)`, `r(warning_codes)`, `r(warning_<k>_code)`, `_message`, `_hint`; `char _dta[unicefdata_warnings]` | a warning with a code: `filter_not_served`, `dimension_absent`, `circa_year_used`, `no_total_served`, `source_priority_used`, `indicator_not_served`, `subnational_required` |
| `retrieved_at` | `attrs` | `attr` | `char _dta[unicefdata_retrieved_at]` | every call; ISO 8601 in UTC (`2026-12-03T12:22:57Z`). Stata writes UTC when its Python integration is set up (`set python_exec`), otherwise local time without an offset |

---

## Classification logic

```
unicefData(indicator, countries, year[, diagnose]):

0. Every dataflow answers 404              -> error (SDMXNotFoundError,
                                              unicef_not_found, r(677))
   Several indicators: an indicator every dataflow answers 404 for is
   indicator_not_served in failed_indicators when another has rows
   (status partial); the error only when none has rows.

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
   -> no rows, no status above             -> no_data
```

Python's dataflow cascade stops at `filtered_to_empty` (another dataflow would not change the selection's answer). After `country_not_found` it tries the next dataflow (another may serve those countries) only without `diagnose`, and, when a year was asked for, only with `cascade_on_empty=True`; with `diagnose`, the probe classifies the first empty dataflow and stops. If none serves them, the `country_not_found` / `country_unknown` frame is the answer.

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
  "message": "MNCH_CSEC: no data for BRA in 2020, which is outside the years with data for BRA (2015-2019); the nearest is 2019."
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

## Changes in 3.2.0 (#467)

- `query_status` on every call in all three: `ok` and, with several indicators, `partial` without `diagnose`; `no_data` for an empty result with no other status. R no longer marks `ok` a result that is missing an indicator.
- Several indicators, one served by no dataflow: the others' rows, status `partial`, the warning `indicator_not_served` and an entry of that status in `failed_indicators` (R and Stata skipped it with no warning or status; Python raised the not-found error, and the others' rows were lost). The not-found error only when none has rows; it names each one not served (R returned the 0 rows of one served there, with no error).
- An indicator skipped for a subnational first dataflow has its own entry, `subnational_required`, and a warning with that code.
- **Behaviour change** (Stata): a failed request for one of several indicators is an error with its return code; Stata noted it and returned the others' rows, which an outage made look complete. Python and R already stopped.
- Python's `_fetch_indicator_with_fallback` returned `indicator_not_found`, with a "Not Found (404)" message, for dataflows that answered with no rows; now `no_data`.

## Tests

- Python: `tests/test_cli_alignment.py`, `tests/test_cascade_on_empty.py`, `tests/test_404_fallback.py`.
- R: `tests/testthat/test-cli-alignment.R` (ALIGN-01 to 15), `test-404-fallback.R`.
- Stata: QA DL-13, DL-19, DL-20, DL-21, DET-50.
- Several indicators (#467): Python `tests/test_indicator_not_served.py`, R `tests/testthat/test-indicator-not-served.R` (NS-01 to NS-12), Stata QA DET-50; conformance case GET-K05 (live).
- All three, live: cases C01 to C06 of `tests/fixtures/selection_cases.txt` (the core columns, codes in any case, `country_unknown` and its warning, `filtered_to_empty`, an indicator no dataflow serves, `raw`), run by Python `test_selection_cases.py`, R `test-selection-cases.R` and Stata QA DL-15. `python scripts/parity.py` runs them in the three and prints one table.
