# unicefData Multi-Language Changelog

**Overall changelog for the unicefData trilingual project (R, Python, Stata).**

See language-specific detailed changelogs:
- **R Package**: [r/NEWS.md](r/NEWS.md) — R-specific changes, CRAN submissions
- **Python Package**: [python/CHANGELOG.md](python/CHANGELOG.md) — Python API updates
- **Stata Package**: [stata/CHANGELOG.md](stata/CHANGELOG.md) — Stata programming changes

---

## [3.2.0] - 2026-12-14 (Python / R / Stata)

A minor version, as 3.1.0 was: several changes alter what an unchanged call
returns, and since 3.1.0 such changes take at least the next minor version
(the maintainer's rule of 8 Dec 2026). Python, R and Stata all move from
3.1.0. The shipped metadata is frozen from vintage 2026-12-14. The
additions the roadmap planned as 3.2.0 move to 3.3.0.

### Breaking changes

An unchanged call can return other rows, columns, values, warnings or
errors. Each change is described in full in its entry under "Changes".

- **Python and R:** a subnational dataflow needs `subnational=True` /
  `subnational = TRUE`, as in Stata; without it the call is an invalid
  request.
- **Python:** `dropna=False`, the default, keeps the rows with no value or
  no period. So `mrv` counts the most recent periods with or without a
  value, as in R and Stata, and a series with no value at all is returned
  with status `ok`, where the call ended in `SDMXNotFoundError`.
- **Wide formats, all three:** no format merges observations. `geo_type`
  follows `country`; a dimension with more than one value stays an id
  column; two different observations for one cell are an error; two
  sources in one cell split the row by `data_source`. Stata's
  `wide_attributes()` columns, and those of R's `wide_sex`, `wide_age`,
  `wide_wealth`, `wide_residence` and `wide_maternal_edu`, are now
  `value_<code>` (R's were `<indicator>_<code>`). An unknown format, or a
  pivot with nothing to pivot, is an invalid request before any download;
  Python and Stata could return the long table instead.
- **R and Stata:** `indicator_name` is filled by default.
- **`latest`, `mrv` and `circa`, all three:** `data_source` is not part of
  a series, and every row of the chosen period is kept; in a calendar year
  with a `data_source_priority` 1 row, the rows with 0 are set aside
  (values change: PAK `NT_BF_CBF_12_15`); a row with no period is never
  chosen; `circa` with `keep_duplicates` keeps exact duplicates; `latest`
  with `mrv` is refused. Stata applies `dropna` before `mrv()`.
- **All three:** `data_source_priority` is a new column where the dataflow
  serves it.
- **R and Stata:** in an indicator that has a dimension, a selection or a
  default no longer keeps the rows with no value in it.
- **Stata `raw`:** an explicit `_T` that an indicator does not serve keeps
  its rows.
- **Several indicators, one served by no dataflow:** the others' rows come
  back with status `partial` (Python raised the not-found error). When none
  has rows, R raises the not-found error naming each one not served (it
  returned 0 rows). In Stata, a failed request (not a 404) for one of
  several indicators ends the command with its return code, and when every
  one is skipped for a subnational dataflow the code is r(198) (it was
  r(601)).
- **Warnings returned with the result**, and printed: new codes
  `circa_year_used`, `no_total_served`, `source_priority_used`,
  `indicator_not_served` and `subnational_required`; `dimension_absent`
  and `filter_not_served` are returned too, in new words.
- **Stata:** `yaml` is no longer part of the package; on Stata 16+ it is
  installed from GitHub the first time it is needed.

### Changes

- **The weekly metadata refresh reads a dataflow at version 1.0 when the
  version the dataflow list gives has no data** (#492). On 14 Dec 2026 the
  API listed `UNICEF_REGIONS_CLASSIFICATION` only at version 2.0, whose data
  query answers 404, while version 1.0 (the version the three packages
  request) still serves it. `build_dataflow_metadata.py` recorded a failure
  and the partial-fetch guard blocked the refresh. Now, after a clean 404 at
  a listed version other than 1.0, it queries 1.0 and, if data comes back,
  records the dataflow at 1.0, under 1.0's own name, with `listed_version`
  (the list's version; 2.0 is "UNICEF Regions classification 2027"). The
  header lists these in `version_fallback_dataflows`, and the guard names
  them in its log and in the refresh pull request. If 1.0 returns no data
  either, the listed version's 404 stands and the guard blocks as before.

- **Python: `dropna=False`, the default, is honoured.** Rows with no value
  or no period were dropped at the fetch on every call, whatever `dropna`
  said. Now they are kept unless `dropna=True`, which drops the rows with no
  value only, as in R and Stata. **Shape change:** a default result can hold
  rows with a missing `value`; see [python/CHANGELOG.md](python/CHANGELOG.md).

- **Python: no wide format merges observations** (plan step W1). Every wide
  format carries `geo_type` right after `country`; a dimension with more
  than one value in the result stays an id column; two rows for one cell
  that are not the same observation raise `InvalidRequestError` naming the
  cells, where `pivot_table(aggfunc="first")` kept one without a word.
  `format="wide_dimensions"` with `pivot` pivots any dimension;
  `wide_attributes` is its alias; an unknown format, or an attribute in
  `pivot`, is refused before any request. **Shape change:** see
  [python/CHANGELOG.md](python/CHANGELOG.md).

- **Python: two sources in one cell split the wide row by source** (#476):
  `data_source` becomes an id column right after the dimensions, with the
  real source on every row of a row group with a tie (one row of the
  layout: a country in `wide`, a country-year in `wide_indicators`) and
  empty elsewhere, and no column where there is no tie. In a wide format the
  `no_total_served` hint adds "the wide layout keeps one row per source
  for these country-years". Two rows for one cell with no source on either
  are an error. The wide fixtures (`spec/fixtures/wide`) gain a
  `data_source` column and one tie.

- **R: no wide format merges observations** (plan step W2), the rule
  Python's wide formats follow (W1). Every wide format carries `geo_type`
  right after `country`; a dimension with more than one value in the result
  stays an id column; two rows for one cell that are not the same
  observation are an error of class `unicef_invalid_request` naming the
  cells, where `tidyr::pivot_wider()` made list-columns with a warning.
  `format = "wide_dimensions"` with `pivot` pivots any dimension;
  `wide_attributes`, and `wide_sex`, `wide_age`, `wide_wealth`,
  `wide_residence`, `wide_maternal_edu`, are its aliases (with that pivot);
  an unknown format is refused before any request. **Shape change:** see
  [r/NEWS.md](r/NEWS.md).

- **R: two sources in one cell split the wide row by source** (#476), as in
  Python: `data_source` becomes an id column right after the dimensions,
  with the real source on every row of a row group with a tie (one row of
  the layout: a country in `wide`, a country-year in `wide_indicators`)
  and `NA` elsewhere, and no column where there is no tie. In a wide format the
  `no_total_served` hint adds "the wide layout keeps one row per source for
  these country-years". Two rows for one cell with no source on either stay
  an error. R now passes layer L1 (`spec/fixtures/wide`).

- **Stata: `yaml` is a dependency, no longer part of the package** (#455).
  The Stata package stops installing its own copy of yaml (17 files), which
  could replace a newer yaml installed on its own (3.1.0 bundled 3.0.1).
  On Stata 16+, `search()` installs yaml from GitHub the first time it needs
  it; without yaml it reads the metadata line by line (slower). The package
  goes from 100 files to 83. Python and R are
  unaffected.

- **Stata: removed the unused helper `_set_default_dataflows`** (#455). No
  code called it; the package now lists 82 files.

- **Stata: `net install` now installs `_dataflow_indicators_list.txt`**
  (#455). It was listed with `f`, which `net install` skips for a `.txt`
  file; it is now `F`, and the manifest check rejects that mistake.

- **Stata: the package lists 74 files, not 82** (#455). Eight internal
  helpers that only `unicefdata_xmltoyaml` or `unicefdata_sync` called are
  now subprograms of those files, or were already duplicated there. No
  command changes.

- **Subnational dataflows are restricted by default in Python and R, as in
  Stata** (JP, 10 Dec 2026). Stata has had the `subnational` option since
  1.8.0; Python and R had no such rule, so the same call could download a
  subnational dataflow in Python and R and be refused in Stata. Python
  `unicefData(..., subnational=True)` and R
  `unicefData(..., subnational = TRUE)` now allow them; without the
  argument, a subnational first dataflow (explicit or resolved) is an
  invalid request (Python `InvalidRequestError`, R `unicef_invalid_request`,
  Stata r(198)), raised before any request; among several indicators that
  indicator is skipped with a warning (Stata: a note), and the call is an
  invalid request when every one is skipped (Stata ended with r(601)
  there); the fallbacks leave them out, so they are no longer tried or
  named in a not-found error's list of dataflows. A dataflow is subnational
  when its id ends in `_SUBNAT`, `_SUB` or `_SUBNATIONAL`, or contains
  `_SUBNAT_` (spec `resolver.subnational`). **Breaking for Python and R:**
  ED_FLS_NUM_GAP_* and ED_FLS_READ_GAP_* (six indicators whose first
  dataflow is EDUCATION_FLS_SUBNATIONAL) and any call naming a subnational
  dataflow now need the argument. Live cases GET-K02 (with it) and GET-K03
  (without it); offline tests `python/tests/test_subnational.py`,
  `r/tests/testthat/test-subnational.R`, Stata QA DET-39.

- **R fills `indicator_name` by default** (dev #241), from the shipped
  metadata, as Python does. It was empty unless
  `add_metadata = "indicator_name"` asked for it.

- **Stata fills `indicator_name` by default** (dev #241), from the same
  shipped file and field as Python and R. It returned no `indicator_name`
  unless `addmeta(indicator_name)` asked for it. Not with `raw`; the wide
  layouts do not carry it, as in Python and R. New offline test DET-40.

- **Stata: the note before the fallback walk names only the dataflows
  tried** (#446). Without `subnational` the walk leaves out the subnational
  dataflows, but its note listed them; it now lists the dataflows tried.
  Python and R print no such note. (#446 also named the others on a second
  line; since #462 the not-found message names them, in all three.)

- **The subnational dataflows a walk skips are named the same way in
  Python, R and Stata** (#462). Without `subnational`, R named them on every
  call for a CME indicator, data or not ("Not tried for 'CME_MRY0T4'
  without subnational = TRUE: CME_SUBNATIONAL"), Python only in its log, and
  Stata in the walk's note or with `verbose`. Now the not-found error names
  them, after "Tried dataflows" ("Not tried without subnational=True" /
  "subnational = TRUE" / "the subnational option": CME_SUBNATIONAL), in
  Python's `SDMXNotFoundError` message, R's `unicef_not_found` message and
  Stata's r(677) message and `r(fail_message)`, for one indicator or
  several (Stata's several-indicator "Could not fetch data" error names
  them too); a call that finds data says nothing about them (Python still
  logs them at INFO, Stata with `verbose`). Offline tests:
  `python/tests/test_subnational.py`, `r/tests/testthat/test-subnational.R`
  (SUBNAT-FALLBACK, SUBNAT-QUIET), Stata QA DET-38 and the new DET-41; new
  live conformance case GET-K04 checks the line in all three
  (`warning_text` now also applies to an error's message).

- **Python no longer warns "Filter key 'SEX' is not a valid dimension" on
  `unicefData()` calls that set no sex** (#462). The default sex (`_T`) was checked against
  each fallback dataflow's schema, so example 09 warned about
  CME_COUNTRY_PROFILES_DATA, which has no SEX, though the call asked for
  nothing; R and Stata say nothing there. Only a sex the caller passes is
  checked now. (`get_sdmx()` still applies its own `sex="_T"`
  filter, no longer checked before the fetch since #463; marking it as a default would change its raw output.) Test: `python/tests/test_sex_filter_warning.py` (since #463, `test_dimension_absent.py`). A
  selection on a dimension the indicator lacks is still warned in all
  three (in text); returning it as the `dimension_absent` warning code, and
  dropping Python's remaining pre-fetch check of an explicit sex, is #463.

- **A selection on a dimension the indicator lacks: one rule, one text, and
  the `dimension_absent` warning code, in Python, R and Stata** (#463).
  CME_MRY0T4 has no residence dimension, so `residence="U"` is ignored, as
  before. All three now say so in the same words, "CME_MRY0T4 has no
  residence dimension; the selection U is ignored" (Python a `UserWarning`,
  R `warning()`, Stata a one-line note), after the fetch and from the data,
  with `raw` too. Stata said it before the fetch, from the schema, in other
  words and in error colour ("The following disaggregation(s) are NOT
  supported", five lines); Python said nothing with `raw=True`. `ALL` and
  `_T` are never warned. The warning is also returned with the result, in
  the spec's form: Python `attrs["warnings"]`, a list of dicts {code,
  message, hint}; R `attr(x, "warnings")`, a data frame; Stata
  `r(n_warnings)`, `r(warning_codes)`, `r(warning_<k>_code/_message/_hint)`
  and `char _dta[unicefdata_warnings]`. The hint names what the dataflow
  serves ("CME serves sex, wealth_quintile"). The field is set only when
  there is a warning: an empty field would say that none applies. The
  spec's other codes followed: `indicator_not_served` and
  `subnational_required` (#467), `filter_not_served` (#468),
  `circa_year_used` (#469), `no_total_served` (#470) and
  `source_priority_used` (#480). Python no longer checks an
  explicit sex before the fetch ("Filter key 'SEX' is not a valid
  dimension in <dataflow>"), which said a missing SEX twice, in two
  wordings. Conformance: the checker reads the codes from each language's
  form, for the `warnings` check and the cross-language comparison, so
  GET-X01's `warnings` check can pass; PLAN-07 needs `unicef_plan`, which
  no language has yet. Tests: `python/tests/test_dimension_absent.py`
  (replaces `test_sex_filter_warning.py`), `test_conformance_compare.py`,
  `r/tests/testthat/test-dimension-absent.R`, Stata QA DET-42. Example 10
  prints the returned warning in all three.

- **Stata: `search(), clear` keeps its results, and the data name the right
  version.** On Stata 16+ `unicefdata, search(...) clear` printed the matches
  but left the data that were in memory before: the program preserved them
  before loading its cache and never cancelled that. The results now stay.
  `char _dta[unicefdata_version]` said `3.0.0` on fetched data and `2.6.0` on
  search results under the 3.1.0 package; both now say the package's
  version, and
  `scripts/check_versions.py --check-consistency` (CI and the gate) fails when
  that characteristic, the `* Version:` line of an `.ado` header or the
  `d Version:` line of `stata.toc` disagrees with its version. Test: DET-43.

- **Requested codes that are not served: the `filter_not_served` warning
  code, in Python, R and Stata** (#468). All three already said it in text;
  now the line is the same and the code is returned (Python
  `attrs["warnings"]`, R `attr(x, "warnings")`, Stata `r(n_warnings)`,
  `r(warning_codes)`, `r(warning_<k>_*)` and `char _dta[unicefdata_warnings]`).
  One entry per indicator and dimension: `CME_MRY0T4: wealth_quintile Q9 not
  in the data; values served: Q1 _T` (` - returning 0 rows` when none is kept,
  with status `filtered_to_empty`); hint `select from Q1 _T, or ALL for every
  value`. The line now names the indicator. Stata names the output column
  (`wealth_quintile`, it said `wealth`), prints the 0-row case as a note, not
  in error colour, and with several indicators in `raw` judges each
  indicator's own values (it judged all of them together, so a code served by
  one indicator emptied another without a word). Python keeps the warning
  of an indicator that a selection empties when others have rows (it was
  lost; R kept it). Once a selection has emptied the data, no later
  selection warns: Python and R judged the next one against no rows and
  said a served code was not served; Stata already stopped there.
  Conformance GET-W07, GET-W08. Tests:
  `python/tests/test_filter_not_served.py`,
  `r/tests/testthat/test-filter-not-served.R`, Stata QA DET-44.

- **`circa` says when it returned another year: the `circa_year_used`
  warning code, in Python, R and Stata** (#469). `circa` gave the nearest
  year's rows without a word (Stata said "Applying circa matching" with
  `verbose` only). Now one warning per indicator when, for some countries,
  the period returned is not in the year requested (`floor(period)` is not
  the target): `NT_ANT_HAZ_NE2: circa used another year than requested for
  1 of 1 countries`, hint `BGD 2016 -> 2015.917` (country, target, the
  periods returned; `; ` between countries, at most 20 then `; and N more`).
  A range checks each end: `year(2010:2020)` on a country with 2015 only
  gives `BGD 2010 -> 2015; BGD 2020 -> 2015`. A period inside the target year
  (2016.5, from 2016-06) is not a substitution. Returned as Python
  `attrs["warnings"]`, R `attr(x, "warnings")`, Stata `r(n_warnings)`,
  `r(warning_codes)`, `r(warning_<k>_*)` and `char _dta[unicefdata_warnings]`;
  printed as a `UserWarning`, a `warning()` and a note. Conformance GET-Y01.
  Tests: `python/tests/test_circa_year_used.py`,
  `r/tests/testthat/test-circa-year-used.R`, Stata QA DET-45.

- **A dimension with no total that splits a country-year: the
  `no_total_served` warning code, in Python, R and Stata** (#470). A
  dimension that serves no `_T` keeps every value, so a country-year could
  come back as two rows that differ only in it, and nothing said so: Uganda
  2011 `HVA_PREV_KNOW` has a DHS and an AIDS Indicator Survey figure. Now one
  warning per indicator and dimension: `HVA_PREV_KNOW: data_source has no
  total; 1 country-year has 2 values`, hint `data_source: AIDS Indicator
  Survey 2011, Demographic and Health Survey 2011 (UGA 2011); keep one by
  filtering data_source after the download` (at most 10 values and 5
  country-years, then `and N more`). The candidates are the served
  dataflow's dimensions without `_T`, less those an option selects (sex,
  age, wealth, residence, maternal education, disability, education level:
  sex F and M would otherwise warn on every such indicator). A dimension with
  several values that never splits a country-year (one survey a year, the
  usual case) raises nothing. Judged on the rows returned, after `latest`,
  `mrv` and `circa`, before a wide layout; not with `raw` (nor Stata
  `nofilter`), nor, without a shipped schema, on a dimension other than
  `data_source` (#473). Returned as Python
  `attrs["warnings"]`, R `attr(x, "warnings")`, Stata `r(n_warnings)`,
  `r(warning_codes)`, `r(warning_<k>_*)` and `char _dta[unicefdata_warnings]`.
  Conformance GET-N10. Tests: `python/tests/test_no_total_served.py`,
  `r/tests/testthat/test-no-total-served.R`, Stata QA DET-46.

- **`circa`, `latest` and `mrv`: `data_source` is not part of a series, and
  rows tied on a period are all kept and said, in Python, R and Stata**
  (#473; JP's decision, 13 Dec 2026). `data_source` says where a number
  comes from, not what is measured, and its values are survey rounds
  ("Demographic and Health Survey 2011", `MNCH_SRC_2917`). Python and R had
  it in the series key wherever the dataflow makes it a dimension (HIV_AIDS,
  MNCH, FUNCTIONAL_DIFF), so nearly every series had one observation and
  `latest`, `mrv` and `circa` returned every survey: four rows of Uganda (DHS
  2006, 2011, 2016, MICS 2016) all came back as "the latest". Stata left it
  out but kept one of two rows in a tied year by sort order, and its `circa`
  dropped every row sharing the series and period. Now, in all three:
  `data_source` leaves the key; `latest` keeps every row of each series'
  latest period, `mrv(n)` every row of its n most recent periods, `circa`
  every row of the nearest period (the earlier year still wins a distance
  tie), never one by row order; `circa`'s dedupe drops only the same
  observation found for two targets. The example now returns DHS 2016 and
  MICS 2016, with `no_total_served`. That warning now also takes
  `data_source` where it is an attribute (the other dataflows, CME among
  them) and without a schema: two sources in one country-year always need a
  choice to get one value per country. Rows that differ only by
  `data_source` were already kept without these options; a tied year after
  them could lose one before. Stata's "row(s) share a country, series and
  period ... the others are dropped here" note is gone (nothing is dropped).
  Spec `status_by_option.circa`, `latest_mrv` and `warning_codes.
  no_total_served` amended; `docs/ARCHITECTURE.md` likewise. Tests:
  `python/tests/test_data_source_series.py`,
  `r/tests/testthat/test-data-source-series.R`, Stata QA DET-47; the
  `latest` cases of `no_total_served` (#470) now expect DHS 2014 alone.

- **Selection warnings in one order in every language** (#477). When one
  call gives both `filter_not_served` and `dimension_absent`, they now come
  per indicator, in the order the indicators were requested, and each
  indicator's in dimension order (sex, age, wealth, residence,
  maternal_edu, education_level, disability, then any other dimension), with
  or without `raw`. Before, Python without `raw` and R put every
  `filter_not_served` first, and Stata with `raw` and several indicators
  ordered by dimension, then indicator. Values do not change; only the order
  of `attrs["warnings"]`, `attr(x, "warnings")` and `r(warning_*)`. Spec
  `selection_syntax.warning_order` added. Tests: age before wealth and two
  indicators, in `python/tests/test_filter_not_served.py`,
  `r/tests/testthat/test-filter-not-served.R` (FNS-11, FNS-12) and Stata QA
  DET-44.

- **Stata `raw`: an explicit `_T` that an indicator does not serve keeps its
  rows** (#478), as Python and R. With several indicators, `wealth(_T) raw`
  kept only the rows with wealth `_T`, so an indicator that serves no wealth
  total lost every row without a word (CME_MRY0T4 with an indicator serving
  only quintiles: 1 row instead of 4). And `age(_T) raw` with no age total
  used the default age (Y0T4), though `raw` applies no default; now every age
  is kept. Tests: Stata QA DET-44 (`rawtot`, `rawage`); Python
  `test_filter_not_served.py` and R FNS-09/10 pin the same results.

- **`data_source_priority` is returned where the dataflow serves it, in
  Python, R and Stata** (#480). MNCH, NUTRITION and CAUSE_OF_DEATH carry a
  `DATA_SOURCE_PRIORITY` attribute; all three languages dropped it. In
  NUTRITION a `0` marks a second survey in the same calendar year that the
  custodian does not prefer, and each such year has exactly one `1`
  (Pakistan 2018: the DHS 2017-18 is `1`, the National Nutrition Survey is
  `0`). The column now comes right after `data_source`, as text, so the
  choice can be made after the download; a dataflow that does not serve it
  gets no such column (not even with Stata `metadata(full) nosparse`). In
  MNCH and CAUSE_OF_DEATH it is `1` on every row. `latest` still takes the
  later month whatever its priority. Tests:
  `python/tests/test_data_source_priority.py`,
  `r/tests/testthat/test-data-source-priority.R`, Stata QA DET-48.

- **`latest`, `mrv` and `circa` prefer the source with
  `data_source_priority` 1 in a calendar year, in Python, R and Stata**
  (#480). **Values change.** NUTRITION marks with 0 a second survey in the
  same calendar year that the custodian does not prefer; `latest` took the
  later month, so PAK NT_BF_CBF_12_15 gave NNS 2018-09 (68.4, priority 0)
  instead of DHS 2018-02 (69.6, priority 1). Now, in a series and calendar
  year where a row with priority 1 has a value, the rows with 0 are set
  aside before the choice. A year with no 1, rows with no priority and
  calls without these options are unchanged. The new warning
  `source_priority_used` says so where that year is chosen, with the
  sources set aside and used per country and year. Spec
  `status_by_option.latest_mrv` and `circa`, `warning_codes` amended;
  `docs/ARCHITECTURE.md` likewise. Tests:
  `python/tests/test_source_priority.py`,
  `r/tests/testthat/test-source-priority.R` (SPRI-01 to 07), Stata QA DET-49.

- **`source_priority_used` only where the preference changed the rows
  returned, in Python, R and Stata** (follow-up to #480). It was also said
  where the preferred survey was the one `latest`, `mrv` or `circa` took
  anyway (the later of that year): a live sweep of the 42 NUTRITION
  indicators (`latest`, default filters, all countries) gave 28 warnings,
  26 of them with no value changed; only PAK 2018 NT_BF_CBF_12_15 and
  NT_BF_CBF_20_23 moved. Now the plain choice (the same steps on every row)
  is made too, and the warning names only the rows set aside that it would
  have returned: still said for `mrv(3)` or a `circa` target nearer the
  earlier survey. Values unchanged. Spec `status_by_option.latest_mrv`,
  `warning_codes.source_priority_used` and `docs/ARCHITECTURE.md` amended.
  Tests: `python/tests/test_source_priority.py`, R SPRI-09, Stata QA DET-49
  (`plat`, `pmrv1`, `pcirca`, `pmrv3`, `pcirca17`).

- **Warning texts and tests aligned across Python, R and Stata** (#479,
  first part). Values unchanged.
  - `filter_not_served` names the requested codes in upper case in Python
    and R, as Stata does and as they are served: `wealth = "q9"` says `Q9`.
  - The `circa_year_used` hint drops a repeated period after formatting in
    Python and R, as Stata does: two periods that round to the same three
    decimals are listed once.
  - Python: a test of `raw` that could never be true, before
    `no_total_served`, is removed (`raw` returns before any
    post-processing); `test_unicefData_raw_is_silent` stays as a contract
    test.
  - Stata QA DET-43 checks that `search()` ran on its frames cache on Stata
    16+, the path of the bug it guards.
  - Spec `conventions`: warnings name codes in upper case, and two
    differences that API data cannot reach are recorded and left as they
    are (a numeric dimension printed `1.0` or `1`; an empty string and a
    missing value in a key column).
  Tests: `python/tests/test_filter_not_served.py`,
  `python/tests/test_circa_year_used.py`, R FNS-13 and CYU-10, Stata QA
  DET-44 (`lower`) and DET-43.

- **`dimension_absent` for each indicator, in R and Stata** (#479, second
  part). Several indicators from different dataflows, one without a
  dimension the other has (CME_MRY0T4 without age, NT_ANT_HAZ_NE2 with
  it): its rows have no value in the column the other brings. R and Stata
  without raw said `filter_not_served` "returning 0 rows; values served:
  (none)" for it and kept its rows; Stata with raw said nothing. Now it is
  `dimension_absent`, as in Python, which fetches each indicator alone and
  never sees the empty column. Rows unchanged. Spec
  `selection_syntax.dimension_absent` amended. Tests: R DIMABS-07 and
  DIMABS-08, Stata QA DET-42 (`empty`, `rawempty`), and a Python pin in
  `python/tests/test_dimension_absent.py`.

- **Rules for choosing rows aligned across Python, R and Stata** (#479,
  third part; JP's D4-D7). **Values change** in rare cases:
  - *A row with no period is never chosen.* A TIME_PERIOD that does not
    convert (a quarter, `2015-Q1`) leaves the period missing. Python never
    took such a row with `latest`, `mrv` or `circa`. Stata's `latest`
    returned it in place of the latest year whenever its series had one (a
    missing period sorts last), `mrv(n)` counted it among the n, and Stata's
    `circa` and R's `latest` returned the rows of a series whose every
    period is missing. Now none does; such a series returns no row.
  - *`keep_duplicates` applies with `circa`.* `circa` returns a row nearest
    two targets once, but it also dropped exact duplicates whatever
    `keep_duplicates` said, in all three. Now it removes only the same
    source row, and exact duplicates are left to the duplicates step: kept
    with `keep_duplicates` (Stata `keepduplicates`), else dropped with the
    usual warning or note.
  - *`latest` with `mrv` is refused.* `latest` is `mrv` = 1 on the rows with
    a value; Python and R applied `mrv` then `latest`, Stata `latest` then
    `mrv()`. Now `InvalidRequestError`, `unicef_invalid_request`, r(198),
    before any request. Stata applies `dropna` before `mrv()`, as Python
    and R: `mrv(2) dropna` is the two most recent values, where it could
    return one.
  - *A row with no value in a dimension.* In an indicator that has the
    dimension, a selection or a default keeps only the codes it names, as
    Python's `isin`; R and Stata also kept the rows with no value (a rule
    meant for another indicator's rows, parity case C19). The rows of an
    indicator with no value in the column are still kept.
  Spec `selection_syntax.no_value`, `status_by_option.circa` and
  `latest_mrv`, and `errors.invalid_request` amended; new conformance case
  GET-N11; `docs/ARCHITECTURE.md` likewise. Tests:
  `python/tests/test_selection_rules.py`,
  `r/tests/testthat/test-selection-rules.R` (SELR-01 to 06), Stata QA DET-51
  and DET-52; DET-45 `missing` now reads "1 of 1" (ETH's row with no period
  is no longer returned).

- **Several indicators, one served by no dataflow: the others' rows and
  status `partial`, in Python, R and Stata** (#467). R and Stata skipped
  such an indicator with no warning or status, so the result looked
  complete; Python raised the not-found error and the others' rows were
  lost. Now the others' rows come back, each missing indicator is named
  in a warning `indicator_not_served` (the message gives the dataflows tried, the hint
  the subnational dataflows not tried) and in `failed_indicators` with that
  status, and the call's status is `partial`. When none has rows, the
  not-found error names each one not served (R returned the 0 rows of one
  that is served); when every one is served, 0 rows and the last one's
  status. One skipped for a subnational first dataflow has its own entry
  and warning, `subnational_required`. `query_status` is set on
  every call, not only with `diagnose` (`ok`, `partial`, the statuses
  found, and `no_data` for any other empty result), and
  `failed_indicators` whenever one of several indicators has no rows. **Behaviour change** (Stata): a failed request (not a 404) for
  one of several indicators ends the command with its return code; the
  others' rows were returned with a note, which an outage made look
  complete. Python and R already stopped. Spec `warning_codes`, `statuses`,
  `errors`, `status_by_option.several_indicators` and conformance case
  GET-K05; `docs/ARCHITECTURE.md` and `docs/QUERY_STATUS_CODES.md` amended.
  Tests: `python/tests/test_indicator_not_served.py`,
  `r/tests/testthat/test-indicator-not-served.R` (NS-01 to NS-12), Stata QA
  DET-50 (and DL-21, now `ok`).

- **Stata: no wide format merges observations** (plan step W3; #476), the
  rule Python's and R's wide formats follow (W1, W2). `wide`,
  `wide_indicators` and the new `wide_dimensions()` reshape on the client
  in one helper, `_unicef_pivot_wide` (a new file; the package lists 75
  files): `geo_type` right after `country`; a
  dimension with more than one value in the result stays an id column; two
  rows for one cell that are not the same observation are r(198) naming
  the cells; two sources in one cell split the row by source, `data_source`
  an id column, and the no-total hint names the wide layout;
  `wide_indicators` with one indicator pivots; an empty result keeps its id
  columns. `wide_attributes()` is the alias of `wide_dimensions()`, its
  columns now `value_<code>`; unknown `wide*` options are refused. Stata
  names a monthly year column `yr2015_917` (three decimals, the point an
  underscore; JP, 14 Dec 2026) and a code column by `strtoname()`, both
  `conventions.known_differences`; `scripts/conformance.py` reads them back
  and spells `wide_dimensions()` for Stata. Stata now passes layer L1
  (`spec/fixtures/wide`). **Shape change:** see
  [stata/CHANGELOG.md](stata/CHANGELOG.md).

## [3.1.0] - 2026-12-10 (Python / R / Stata)

3.1.0, not 3.0.1 (JP, 8 Dec 2026): several fixes change what an unchanged
call returns, and the release guide makes any change in results at least a
minor version. Python, R and Stata all move from 3.0.0. The shipped metadata
is frozen from vintage 2026-12-10.

- **`raw` refuses a list of years, `circa`, `latest` and `mrv`, in all three**
  (dev #277, decision 5). `raw` returns the rows as served. R applied these
  four after the selections, while Python and Stata skipped them without a
  word, so the same call returned different rows by language: with
  `year = c(2015, 2020)` R returned 2015 and 2020, Python and Stata every
  year from 2015 to 2020. The combination is now refused before any request
  (Python `InvalidRequestError`, R `unicef_invalid_request`, Stata r(198)),
  and the message names each option refused. A year or a range still
  applies with `raw`. **R scripts that use `raw = TRUE` with one of these
  stop with an error.** Shared live cases C20 to C24 of
  `tests/fixtures/selection_cases.txt` (spec `GET-C20` to `GET-C24`);
  offline tests `python/tests/test_raw_refusals.py`,
  `r/tests/testthat/test-raw-refusals.R` and Stata QA DET-32.

- **Several indicators keep each indicator's own defaults, in R and Stata**
  (dev #336, conformance GET-N02). The defaults were chosen over the rows of
  all indicators together, so a default one indicator serves dropped the
  rows of another, with no warning. Live, `NT_ANT_HAZ_NE2` (age `_T`) with
  `PT_CHLD_Y0T4_REG` (age `Y0T4` only) for ETH and NGA: Python 20 rows, R 18
  (`NT_ANT_HAZ_NE2` only), Stata 2 (`PT_CHLD_Y0T4_REG` only). R and Stata
  now make every selection per indicator, as Python does; all three return
  the same 20 rows. Stata also chose the last default served, not the first:
  age `Y0T4` where `_T` and `Y0T4` are both served, disability `PD` where
  `_T` and `PD` are, with one indicator too. See
  [stata/CHANGELOG.md](stata/CHANGELOG.md) and [r/NEWS.md](r/NEWS.md).
- **Breaking: `latest` and `mrv` keep each series, in all three** (dev #274,
  item 1). A series is a country, an indicator and its values of every
  dimension present, as for `circa`. Python and R grouped by country and
  indicator (`latest` with `sex = "ALL"` returned one sex, or lost one), and
  Stata by five dimensions (`disability(ALL) latest` kept one row per
  country). Such calls now return more rows. New shared conformance cases
  GET-Q13 to GET-Q15. See the language changelogs.
- **Retries: a 404 is asked for once, and Stata's `max_retries()` reaches
  every request** (dev #240, #254, #274). R retried a 404 (`httr::RETRY`) and
  Stata's several-indicator request did too, with pauses; both now stop at a
  404, as Python does. Stata's `max_retries()` and `version()` were not passed
  to `get_sdmx`, so most calls ran with 3 tries and version 1.0. Stata's
  `page_size()` has no effect (the API ignores `count`), as in R. See
  [stata/CHANGELOG.md](stata/CHANGELOG.md) and [r/NEWS.md](r/NEWS.md).
- **Breaking, Stata: three results now match Python and R** (dev #334,
  #276, #278). Several indicators keep every digit of their values (they
  were floats); an explicit `_T` that is not served means the default
  (`disability(_T)` gives `PD`, `age(_T)` the first served of the age list),
  where every value was kept; `simplify` leaves a wide result whole, where it
  dropped the value columns. New shared selection cases D04 and A05. See
  [stata/CHANGELOG.md](stata/CHANGELOG.md).
- **Stata's sync stamps are UTC, or local time without a `Z`** (dev #228).
  They were local time with a `Z`, off by the UTC offset. See
  [stata/CHANGELOG.md](stata/CHANGELOG.md).
- **Stata defaults every dimension to `_T` as Python and R do** (dev #227):
  `ED_FLS_NUM_ITEMS` for NGA returns one row, not five. Stata now reads the
  dimensions from the dataflow that served the data, and in a source
  checkout reads the checkout's metadata instead of the installed copy. New
  shared selection case O02. See [stata/CHANGELOG.md](stata/CHANGELOG.md).
- **Stata ships yaml v3.0.0** (was 1.9.2). unicefData's own reads give the
  same data; see [stata/CHANGELOG.md](stata/CHANGELOG.md) for what changes
  for direct `yaml` users.
- **Dataflow schemas no longer call a sample exhaustive** (dev #305), in
  Python and R. The sync reads data from 2020 onwards, at most 10,000 rows,
  yet marked every sampled list of `INDICATOR`, `SEX` and the like
  `is_exhaustive: true`. It is now true only for a complete sample, so the
  2020 cut makes it false everywhere. Each schema gains a `sample:` block
  with the start period, the rows read and whether rows were left unread.
  The shipped schemas change at the next regeneration. Nothing reads
  `is_exhaustive`; the data call reads the codes actually served.
- **Metadata refreshed from the UNICEF API (2026-12-04)** in all three
  languages, to one sync date: 46 dataflows (6 new with data, 3 draft; 33
  delisted removed), 821 indicators, `PT_FGM` gains `PROJ_SCENARIO`. See the
  language changelogs.
- **The indicator map is rebuilt with the same 821 codes** (dev #261), so
  search and the indicator card reach every code in all three languages; the
  552 RDM links are kept. Its `dataflow` field is now the primary dataflow.
- **RDM reference metadata re-synced (2026-12-06)** (dev #261): 556 of the
  821 codes linked, was 552, and the 86 descriptions the rebuild left empty
  are filled again. See the language changelogs.
- **Each package's metadata is frozen from one vintage; only root
  `metadata/` updates** (D7, #234; JP, 5-6 Dec 2026). The trees the packages
  ship (`python/unicefdata/metadata/current/`, `r/inst/metadata/current/`,
  `stata/src/_/`) now change only when a release freezes them, with the new
  `scripts/freeze_metadata.py`. A freeze copies root `metadata/current` into
  `metadata/vintages/<date>/` and makes each tree from it. Python's and R's
  trees are byte copies; Stata's is built in the form Stata reads. Each tree
  records its vintage and every file's SHA-256 in `_frozen.yaml`, and the
  local gate's new `frozen` step checks it. The first vintage is
  `2026-12-06`; the spec's conformance cases read it. 3.1.0 ships vintage
  `2026-12-10`. The weekly refresh now
  writes root only, which supersedes the four-tree copy described below. The
  RDM and CRM refreshes stop mirroring into the packages, and R's sync writes
  to the user cache even in a source checkout. `stata/metadata/` is deleted:
  nothing read or wrote it, and the #229 failure was in it.
  - In a source checkout, Python's `run_sync` now writes its dataflow schemas
    and indicator registry cache into root `metadata/current` too, not into
    the frozen Python tree (review of #374).
  - `freeze_metadata.py freeze <date>` with a date whose vintage exists uses
    that vintage as it is, even after root has moved on (it was refused), so a
    second language can be frozen from a release's vintage later. A vintage
    folder the freeze did not write (`MetadataSync`'s, with `summary.yaml`) is
    refused.

- **The weekly metadata refresh updates all four metadata trees and rebuilds
  the indicator map** (dev #261). It wrote the SDMX files into Stata's tree and
  committed the RDM stores from `metadata/current/` only, so a merged refresh
  left Python's, R's and the repository's copies behind, and it never rebuilt
  the map, which is how 83 codes went missing from search and the card. It now
  copies both into every tree, rebuilds the map from the refreshed metadata,
  and stops before committing if the trees differ or the map does not hold
  the metadata's codes (`.github/scripts/refresh_trees.py`). The sync history
  records the indicator count (it said 0), and the pull request says whether
  the RDM and country-aggregates refreshes ran.
- **The repository's root dataflow list matches the packages' 46 dataflows**
  (dev #272). `metadata/current/_unicefdata_dataflows.yaml` was still the
  March list of 71 (with the 31 `CME_SUBNAT_*` and the two COVID dataflows,
  without the 8 added on 2026-12-04); it is now Python's 2026-12-04 copy. The
  root tree is not shipped. A new test checks that the dataflow list, regions,
  countries and codelists, which each language writes in its own format,
  hold the same records in all four trees.
- **The fallback sequences name only real dataflows** (dev #349).
  `_dataflow_fallback_sequences.yaml` (1.1.0, four identical copies) named 37
  dataflows with no schema, such as `HEALTH`, `MORTALITY` and `UIS`, which each
  language requested and skipped; 756 of the 821 codes walked at least one.
  They are removed, the order is otherwise kept, and nothing is added. A new
  test checks every name against the shipped schemas.
- **The fallback sequences are generated, by stated rules, from the map of
  which dataflows hold each code** (1.2.0, dev #349;
  `spec/tools/make_fallback_sequences.py`). Codes outside the metadata that
  the API serves now reach a dataflow that holds them (198 of 231, was 0);
  no code that had a sequence gets a different first dataflow.
- **Two dataflows can be queried: the key puts the indicator where the
  dataflow's schema puts it** (#226). Python, R and Stata built every data
  key as `.{INDICATOR}...`, with the indicator second. In
  `EDUCATION_FLS_SUBNATIONAL` (`ED_FLS_*_GAP_*`) and `MG_FLOW`
  (`MG_INTNL_ORIG_DEST`) it is third, so every request got a 404; the
  `HAZARD_*` dataflows have the same layout. The key now has one empty
  position per dimension before `INDICATOR`. Dataflows that start
  `REF_AREA.INDICATOR` (39 of the 46) keep the key they had. `MG_FLOW` has no
  `REF_AREA`: `countries=` filters `REF_AREA_ORIG`, the country of origin,
  and in the tidy result `iso3` is that column (`ref_area_dest` is kept).
  Checked live on 6 Dec 2026: `MG_INTNL_ORIG_DEST` for BGD gives the same
  808 rows (101 destinations) and the same columns in all three.
- **`countries=` finds a country's regions in the subnational dataflows**
  (#226; JP, 6 Dec 2026). A row is kept when its `REF_AREA` or its
  `REF_AREA_PARENT` is a requested code, in Python, R and Stata. In
  `EDUCATION_FLS_SUBNATIONAL`, `CME_SUBNATIONAL`, `PT_CM_SUBNATIONAL` and
  `WASH_HOUSEHOLD_SUBNAT`, `REF_AREA` is the region and `REF_AREA_PARENT` its
  country, so a country code found nothing: `ED_FLS_NUM_GAP_SEX` for BGD gave
  0 rows (`country_not_found`), and now gives Bangladesh's 73 regions. In the
  national `FUNCTIONAL_DIFF` the parent repeats `REF_AREA`, except
  Pakistan's rows: four provincial MICS surveys (`PKMICS2020901428`, ...)
  with parent PAK, so `countries="PAK"` now returns those 132 rows instead of
  none (live, 6 Dec 2026; JP: the rule holds in all six). `PT_CONFLICT` serves
  no data. `iso3` stays the region's code, and R and Stata no longer drop
  `ref_area_parent` from the result. New selection case K02.

- **R: a row with no country code is no longer repeated 43 times** (#226).
  The country names come from a join on `iso3` with `countrycode::codelist`,
  which matched a missing `iso3` to the 43 entities that have no ISO3 code.
  Found live: `MG_FLOW` rows had no `iso3`, and BGD's 808 rows came back as
  34,744.
- **Stata: a result of 100,000 rows or more no longer downloads for ever**
  (#226). The API ignores `startIndex` and `count` (6 Dec 2026: `count=10`
  returned all 808 rows), so every page `__unicef_fetch_paged` asked for was
  the whole result, and it kept asking. Found live with `MG_FLOW` (184,336
  rows), which every country-filtered request downloads in full (#209).
- **Stata: first use installs this release's metadata, not the public
  repo's `main`, and setup never deletes an installed file** (D1, #329).
  Setup downloads from the release's tag; after an upgrade, the metadata
  of the previous release is replaced; a failed download leaves the
  installed file as it was; a misspelt `dataflow()` no longer reinstalls
  everything mid-call. Until the tag exists on the public repository,
  setup falls back to `main` and says so; pinning needs the public sync
  (#248, #258). See
  [stata/CHANGELOG.md](stata/CHANGELOG.md).
- **`dataflows` is always a list in root metadata** (#286). 109 codes, the
  `COD_*` among them, stored one dataflow as a plain string. Stata's
  line-by-line search parser (before Stata 16, or when the cache fails)
  cannot read it and hides those codes as orphans. Root
  `metadata/current/_unicefdata_indicators_metadata.yaml` now holds a list for
  each; `enrich_stata_metadata_complete.py` writes a list even for one
  dataflow; and a Python test fails on a plain string in root. The package
  trees change at the next freeze. The R enricher,
  `r/scripts/enrich_indicators_metadata.R`, which nothing calls, writes a
  list for one dataflow too (#386).
- **The weekly refresh waits out a 429 instead of aborting** (#199). The
  dataflow query in `stata/src/py/build_dataflow_metadata.py` now retries
  HTTP 429 (too many requests), waiting as long as `Retry-After` says (at
  most 60 s) or backing off as for a dropped connection, up to 3 attempts.
  A dataflow still refused with 429 no longer counts toward the abort after
  5 consecutive failures: on `main` on 4 Dec, ten 429s stopped the run with 6
  dataflows never queried. It is still reported as failed, so the
  partial-fetch guard still blocks the sync. A run waits on 429s for at
  most 120 s in all; once that is spent it stops and writes the dataflows it
  has, with the failed ones listed, so a server that keeps refusing cannot
  run the step into its 15-minute limit before the file is written. Other
  HTTP errors are not retried, as before.
- **Stata: `countries()` filters after the fetch, as in Python and R**
  (#209). The country is no longer sent to `get_sdmx`, whose requests
  disagreed (its fallback put the country where the subnational dataflows
  hold regions; its paged request left it out). A direct `get_sdmx,
  countries()` call now sends the country, at `REF_AREA`'s position
  (`ISO3_PARENT`'s in `HAZARD_*`), in
  every request. See [stata/CHANGELOG.md](stata/CHANGELOG.md).
- **Stata: an empty result has the core columns, and `r(success)` is 1, as
  in Python and R** (#335, #259; breaking). It had no variables. See
  [stata/CHANGELOG.md](stata/CHANGELOG.md).
- **The dataflows a data call tries, and their order, are now the same in
  Python, R and Stata** (the spec's resolver): an explicit `dataflow` first,
  then the indicator's dataflows in the shipped metadata, its prefix's
  fallback sequence, and `GLOBAL_DATAFLOW`. Each language checks the same
  fixture, `tests/fixtures/resolver_sequences.csv` (2,012 requests). Before
  this, with no dataflow given, the three agreed on 54 of 823 codes, and on
  none with an explicit one. Where more than one dataflow has an indicator,
  a call can now be served by a different one than before. #338.

---

## [3.0.0] - 2026-12-03 (Python / R / Stata)

All three platforms move to 3.0.0 together: Python from 2.10.0, R and Stata
from 2.6.0, the last released versions (2.11.0 / 2.7.0 / 2.7.0 below were
never released on their own).

### Breaking changes

3.0.0 is a major version because an unchanged call can return different
results in all three clients:

- a selected code that is not served gives an empty result (Python and R
  returned every row);
- `_T` is the default for every dimension where it is served, whatever the
  indicator metadata says, and the age and disability fallbacks are the same
  in all three (Stata's NT_ANT_HAZ_NE2 for ETH: 7 rows, not 109);
- Python returns an empty frame marked `filtered_to_empty` where it raised
  `SDMXNotFoundError`; R adds the `education_level`, `disability_status` and
  `ethnic_group` columns; Stata's return codes for an unknown country (rc 0,
  0 observations) and indicator (r(677)) change, `attributes()` that
  matches nothing leaves 0 observations, and Stata's `nofallback` takes
  effect (it was ignored: the fallbacks always ran), as R's new
  `fallback_dataflows = FALSE` and Python's `fallback_dataflows=False` do;
- every download prints the indicator and its metadata, and a note when a
  default left values out (a `DefaultsAppliedWarning` in Python; `quiet`
  silences it in Python and R);
- the error and edge paths give the same answer in all three:
  - an indicator no dataflow serves is an error (R: a `unicef_not_found`
    error, not a warning and an empty tibble);
  - an indicator served but not for the requested countries gives an empty
    result marked `country_not_found` (Python raised "Indicator ... not
    found");
  - `raw` applies the countries and the selections you make, and no default
    (Python and Stata returned every country; Stata's `raw` then failed with
    r(110)), and returns the column names the API serves in all three (R
    renamed `REF_AREA`, `INDICATOR`, `TIME_PERIOD`, `OBS_VALUE` to `iso3`,
    `indicator`, `period`, `value` and added `country`);
  - exact duplicate rows are dropped with a warning, or kept with
    `keep_duplicates` / `keepduplicates` (Python raised `ValueError`; R and
    Stata kept them);
  - an empty result says why without `diagnose` too: `country_not_found` or
    `filtered_to_empty`, in Python's `attrs`, R's attributes and Stata's
    `r(query_status)`;
  - country codes are checked against the shipped country and region lists
    (CL_COUNTRY and CL_WORLD_REGIONS): an unknown code is still requested
    and named in a warning, and when none is known the status is
    `country_unknown`; codes match in any case (R compared them as typed);
  - years with no data give an empty result marked `year_not_found` or
    `year_beyond_range`, with the available years, in all three. The API
    answers 404 for them; R returned an empty tibble with a warning, and
    Stata exited with r(677), "not found". The available years are the
    requested countries'; Python and R go on to the fallback dataflows
    before returning the empty result. With several indicators each is
    classified on its own, in all three: an indicator with no rows gets its
    own warning (Stata: note), the others' rows are kept, and when none has
    rows the result is empty with the last one's status. Stata skipped such
    an indicator without a word (r(677) when every one was); Python and R
    gave the reason only when none had rows, and for one indicator only.
    Shared cases C15-C19. Three cases, three warnings, the
    same words in all three (an empty result, not an error):
    - a gap: "NT_ANT_HAZ_NE2: no data for BGD in 2009. There is data for BGD
      in 27 other years (1986-2022); the nearest is 2007." (`year_not_found`);
    - every year asked for is before the first or after the last year with
      data: "...no data for BGD in 2035, which is outside the years with data
      for BGD (1950-2024); the nearest is 2024." (`year_beyond_range`);
    - a valid country with no data in any year: "...no data for FRA in any
      year; other countries have data for this indicator."
      (`country_not_found`).
    With years, the API also answers with other countries' rows for those
    years; the country filter then left nothing, and a country that has
    data in other years was marked `country_not_found`. All three now fetch
    again without the years and classify. Python marked a year beyond the
    data `year_not_found`; `nearest_year` is the earlier year on a tie in
    all three;
  - a `dataflow()` that does not exist is an error: Python
    `SDMXNotFoundError`, R `unicef_not_found` (`e$dataflow`), Stata r(677),
    "Dataflow 'X' does not exist". It was ignored: the fallback dataflows
    ran and returned another dataflow's data. A dataflow with a shipped
    schema exists; for any other, one request to the dataflow endpoint, and
    only a 404 is the error;
  - a malformed `year` (`"20x0"`) or no indicator is refused before any
    request: Python `InvalidRequestError` (a `ValueError`), R an error of
    class `unicef_invalid_request`, Stata r(198);
  - Python's note on codes not served (`wealth="Q9"`: "not in the data;
    values served: ...") is a `UserWarning`, as R warns and Stata prints it
    in red; it was a log line. Python logs a handled 404 at DEBUG level (it
    logged "does not exist" as an ERROR before trying the next dataflow),
    and Stata does not retry a 404 three times and then report "host not
    found".

For every value of a dimension, pass `ALL` to its option, or `raw` for a
dimension without one. Each platform's changelog says what to change.

### Changes

Fixes found by putting the MCP benchmark's 100 region and grouping questions
through the three clients (2 Dec 2026), and the selection rule, defaults note
and metadata display that followed (3 Dec 2026):

- **Every dimension with a total defaults to it**, in all three. A dimension
  outside the named list (`SCH_TYPE`, `HCF_TYPE` in the WASH dataflows) was
  neither collapsed to `_T` nor, in Python and R, kept as a column, so
  `WASH_SCHOOLS` gave primary, secondary and all schools as unlabelled rows:
  an "exact duplicate rows" error in Python, silent duplicates in R and Stata.
- **The time the data came back**: Python `attrs['retrieved_at']` and R
  `attr(x, "retrieved_at")`, in UTC; Stata already stamps
  `char _dta[unicefdata_timestamp]`.
- **Python no longer rewrites its own install folder** when the bundled
  indicator registry is stale; the refresh goes to the per-user cache.
- **Stata**: an indicator missing from the shipped metadata downloads
  through its prefix's fallback dataflows; a query with no rows returns 0
  observations instead of r(111); datasets carry the package version
  (they said 2.6.0).
- **One selection rule for every disaggregation**, the same in all three
  (3 Dec 2026): one code, several (a list or vector, or one string split on
  `+`, spaces or commas; any case) or `ALL`; codes not served dropped with a
  warning; none served -> 0 rows; an unserved default or `_T` keeps
  everything; a dimension the data lacks is ignored with a warning. Before,
  Python and R took several codes only for sex: `wealth_quintile="Q1+Q5"`
  returned every quintile, an R vector errored, and an unserved code kept
  every row. Python no longer reports such an empty result as "indicator not
  found" after walking the dataflow cascade. Tests: Python
  `test_selection_parity.py`, R `test-selection-parity.R`, Stata DL-14.
- **One default, `_T` wherever it is served**, whatever the indicator
  metadata says, for every dimension, named or not (head_of_house,
  ethnic_group, school type, ...). Where `_T` is not served: age takes the
  first of `Y0T4 Y0T14 Y0T17 Y15T49 ALLAGE`, disability `PD`, and any other
  dimension keeps every value. Stata kept every age band of NT_ANT_HAZ_NE2
  for ETH (109 rows; Python and R 7); R dropped the education_level and
  disability columns; Python's wide_attributes returned 0 rows for
  CME_MRY0T4; Stata's attributes() matched `_Q1` against `Q1` and kept every
  row when nothing matched.
- **Shared live test cases**: `tests/fixtures/selection_cases.txt`, 31
  cases: every option, every spelling, the defaults and their fallbacks,
  and the error and edge paths (the core columns, codes in any case,
  `country_unknown` and its warning, `filtered_to_empty`, an indicator no
  dataflow serves, `raw`, a dataflow that does not serve the indicator with
  and without the fallbacks). Run by Python `test_selection_cases.py`, R
  `test-selection-cases.R` and Stata QA DL-15.
- **One local parity command**: `python scripts/parity.py` runs the shared
  cases in the three clients and prints one table, a case per row and a
  language per column, then what failed; exit status 1 on any failure. It
  calls the live API and runs locally, not in GitHub Actions. Its first run
  found the R `raw` names above.
- **The user is told when a default drops values**, the same note in all
  three: one line per dimension a default narrowed, with the default kept
  and the other values served, then how to select them (or `raw` for a
  dimension without an option). Python logged a partial list at INFO level,
  R printed every value served unsorted, Stata printed five dimensions
  before the selection - and never had the other values, because it put the
  default `_T` into the request; it now requests every value, as Python and
  R do, and applies the default after. Tests: Python and R parity tests,
  Stata QA DL-17.
- **Python and R display the indicator's metadata after a download, as
  Stata does**: a header (indicator, the dataflow that served the data,
  name, description, observations, where to find the full metadata), then
  the RDM reference metadata (definition, sector, SDG target, custodian,
  sources, and the first paragraph of why it matters, concepts,
  computation method and limitations) and links to the full record
  (`info()` / `unicefInfo()`, `describe_indicator()` / `unicefDescribe()`,
  and the RDM record's URL, which Stata now prints too). `nometadata`
  shortens it to the indicator, dataflow and observations in all three
  (in Stata it now drops the RDM block too); `fullmetadata` prints every
  paragraph. Before, Python and R attached the RDM record to the data
  without showing it. Tests: Python `test_download_summary.py`, R
  `test-download-summary.R`, Stata QA DL-18.
- **Stata installs the dataflow schemas on first use** and stops with a
  message rather than guessing a key without one, which returned totals for
  requested breakdowns on any new install.

- **`circa` follows one rule in all three.** For each series (a country and
  its dimension values) the observation nearest the year; every year is
  requested; a tie goes to the earlier year; rows with no value are skipped;
  no year is an error. Python and R asked for the year alone and returned 0
  rows (`year_not_found`) when it had no data, and kept one row per country
  and indicator; Stata ended with r(2000) for a country with no data (#208).
  Shared cases Y01-Y08; the README has a circa section.

- **A failed request is an error in all three, and says so.** Python
  returned an empty frame (no status) after a 429, a 5xx or a lost
  connection; it now raises `SDMXServerError`. Stata, with one indicator,
  said "not found in any dataflow" (r(677)); it now ends with the failure's
  code and "Request failed". R already raised an error. #207.
- **Python's `describe_indicator()` prints the record**, as R and Stata do;
  the tip after a download points to it. #210.
- **What is printed, and how errors and warnings appear, the same way in all
  three.** Python no longer configures logging at import (progress lines
  went to stderr, and `quiet=True` could not stop them); its "has no X
  dimension" message is a `UserWarning`, as in R and Stata. Stata names the
  dataflows of several indicators (the summary, `r(dataflow)` and the char
  were blank) and sends and checks `labels()` for them. The README has
  three-language tables: what is printed, where the metadata is kept, and
  how errors and warnings are raised and shown.

## [2.11.0 / 2.7.0 / 2.7.0] - not released on its own (ships in 3.0.0)

Where a country sits - its UNICEF reporting and programme region, World Bank
income level and region, WHO region, UNSD M49 region, SIDS / LDC / LLDC status -
now comes from one shipped store in all three languages instead of three
hand-maintained tables that disagreed with each other. The store,
`_unicefdata_country_aggregates.yaml`, is a vintage-stamped extract of UNICEF
DAPM's Country-and-Region-Metadata ETL (155 aggregates from 11 agencies, 249
countries, 3,852 memberships in the 2026-10-17 run), pulled at sync time by the
new Python `crm_client` and mirrored byte-identically into the Python, R and
Stata trees. Nothing at runtime touches the network.

What changes for a user of `add_metadata` / `addmeta`:

- **The Caribbean is back.** The embedded region table silently dropped Anguilla,
  Antigua and Barbuda, the Bahamas, Barbados, Dominica, Grenada, Saint Kitts and
  Nevis, Saint Lucia, Montserrat, the Turks and Caicos Islands, Saint Vincent
  and the Grenadines and the British Virgin Islands to "Unknown"/`NA`; all 12
  are Latin America and Caribbean. Thirteen countries gain a region, 53
  territories gain a continent, 23 gain an income group.
- **`region` is the UNICEF reporting region at its top level** (EAP, ECA, LAC,
  MENA, NA, SA, SSA), as before - but now from the SDMX hierarchy. Two
  countries move: Djibouti and Sudan are Sub-Saharan Africa (under ESA), not
  Middle East and North Africa. Stata no longer splits Western Europe out of
  Europe and Central Asia, matching R and Python.
- **`income_group` is the current World Bank classification**, not the frozen
  FY2023 table: 22 reclassifications (Bulgaria, Costa Rica, Guyana, Romania and
  Russia to High income; Indonesia, the Philippines and Viet Nam to Upper middle
  income; and so on). Taiwan has no World Bank row and keeps the embedded value.
- **New keys**: `reporting_region`, `programme_region` (EAPRO, ECARO, ESARO,
  LACRO, MENARO, ROSA, WCARO), `wb_region`, `who_region`, and the boolean
  `sids`, `ldc`, `lldc`. **Every classification key also adds its `_code`
  companion** (`region_code` = `UNICEF_SSA`, `income_group_code` = `WB_LMI`,
  ...), so labels and codes travel together. Aggregate rows are left missing in every country-level
  column. `region`, `income_group` and `continent` still fall back to the
  embedded tables when the store is unavailable.

New query surface, offline, the same answers in all three languages:

| Purpose | Python | R | Stata |
|---|---|---|---|
| Aggregates in the store | `list_aggregates(agency=, agg_type=)` | `unicefListAggregates()` | `unicefdata aggregates, list [clear]` |
| Members of one aggregate | `aggregate_members("UNICEF_LAC")` | `unicefAggregateMembers()` | `unicefdata aggregates, members(UNICEF_LAC) [clear]` |
| A country's memberships | `country_aggregates("BRA")` | `unicefCountryAggregates()` | `unicefdata aggregates, country(BRA) [clear]` |

R also exports the Python names as aliases. Hierarchy roots
(`UNICEF_REPORTING_REGIONS`, `UNICEF_PROGRAMME_REGIONS`) are dropped at sync
time; nesting is inferred and exposed as `parent` (ESA and WCA inside SSA,
EECA and WE inside ECA), which is what keeps `region` single-valued.

Two fetch-time fixes ride on the same store:

- **`geo_type` now tags every aggregate the warehouse serves.** CL_WORLD_REGIONS
  misses whole families (African Union regions and economic communities, SDGRC,
  `UNICEF_ROSA`, `WORLD`); on a 2023 under-five mortality pull 22 of 69
  aggregate rows were tagged as countries. The store's codes are unioned in and
  any REF_AREA that is not a 3-letter ISO code is an aggregate.
- **Python accepts aggregate codes in `countries=`** (`UNICEF_SSA`, `WB_LMI`,
  `AUREC_AMU`, ...), as R and Stata always did; the warehouse publishes
  regional values under those REF_AREAs. Codes with lower-case letters
  (`UNSDG_OCEANIAexAUSNZL`) work in all three: Python upper-cased them, and
  Stata's `countries()` filter compared them upper-cased with the served code.

Sync: `python -m unicefdata.crm_client [--source auto|db|solr|csv]`
(exported as `sync_country_aggregates()`); the weekly metadata refresh runs it
and refuses a refresh that shrinks the store. The ETL records change going
forward only, so the store cannot answer "as of year X" - vintage snapshots
remain the reproducibility mechanism (`internal/RDM_INTEGRATION_ROADMAP.md`,
program branch CRM).

Tests: Python `test_country_aggregates.py` (18, incl. a cross-tree byte-parity
gate and a synthetic-export builder test); R `test-country-aggregates.R` (AGG-01
to AGG-10); Stata META-04 (offline query surface) and META-05 (data-driven
`addmeta`, aggregates left empty), DL-10 (an aggregate code with lower-case
letters). The package-completeness gates in Python and R now require the store.

---

## [2.10.0 / 2.6.0 / 2.6.0] - 2026-09-02 (Python / R / Stata)

The trust release: what you install is now provably what the repo built, in all
three languages. It began with a packaging defect - the Stata `.pkg` marked its
metadata as ancillary (lowercase `f`), so `net install` delivered code without
the YAML stores and an installed copy answered "No RDM metadata" while the repo
copy printed a full card. The fix is one letter; the release is the machinery
that keeps the whole class of defect from coming back: QA gates that install
the package into a sandbox and diff every distributed file against source
(Stata ENV-03/ENV-04/META-03), a wheel gate and a tarball gate that fail CI
when a built Python or R artifact ships incomplete, cross-tree registry parity
(vintage and rdm-link counts must be exactly equal in the Stata, Python and R
trees), and a self-heal: a Stata install that predates the fix detects its own
stale registry once per session and repairs it.

On top of that foundation: the full RDM card now returns as `r()` macros from
`unicefdata, info(CODE)` (26+ fields, LLM-ready), `describe(CODE)` sugar,
a complete tri-language sync surface (`sync(rdm)` / `sync_rdm_metadata()` /
`sync_rdm()`, all honest about zero-fetch), and one canonical disaggregation
grammar - `sex age residence wealth maternal_edu education_level disability` -
accepted in all three languages with old spellings kept as aliases and
conflicting spellings rejected. `maternal_edu` and `education_level` are
distinct SDMX dimensions and are never conflated.

Versions: Python 2.10.0 · R 2.6.0 · Stata 2.6.0. Full Stata suite: 70 run,
70 passed. See the language changelogs for detail.

---

## [2.9.0 / 2.5.0 / 2.6.0] - 2026-08-28 (Python / R / Stata)

Stata-only release. `circa` now answers the question it was asked: it can reach
a neighbouring year at all (the year filter was narrowing the request to the one
year `circa` was meant to look away from), and it keeps disaggregations instead
of collapsing a `sex(M F _T)` query down to a single sex. The Technical help no
longer describes a `curl` network stack the package does not use. On the QA
side, `fixtures.zip` is authoritative again — it was only ever unpacked when no
loose copy existed, so a stale baseline made the regression check fail against
superseded numbers. Full Stata suite: 70 run, 70 passed, 0 failed, 0 skipped.

See [stata/CHANGELOG.md](stata/CHANGELOG.md) for the detail.

---

## [2.9.0 / 2.5.0 / 2.5.0] - 2026-08-17 (Python / R / Stata)

Every indicator now comes with the reference metadata that explains it. The
package ships UNICEF's Reference Data Management (RDM) record — definition,
numerator and denominator, method of computation, unit, sector and domain, SDG
target, custodian, data sources, tags and related indicators — next to the SDMX
codelist it already carried, so `unicefdata, info(CODE)` (Stata), `unicefInfo()`
(R) and `info()` (Python) print one *indicator card* that answers "what is this
number, who computes it, how, and what can I break it down by" without a network
call. `full` adds the long-form narrative (definition, limitations,
interpretation); `verbose` lists the real dimension codes read from the dataflow
schema instead of a guess. Search gained reference-metadata filters —
`text`, `sdg`, `sector`, `custodian`, `tag`, `flags`, `type`, composable — and
any card can be written to a file (Stata `describe, saving()`, R
`unicefDescribe(file =)`, Python `card_export()`) as YAML or JSON, chosen by the
file extension and byte-reproducible so exports can be diffed. The three languages
read the same stores and apply the same rules, so the same query returns the
same card, the same disaggregation lists and the same search result set in each,
enforced by a cross-language parity harness.

### Added

- **RDM metadata enrichment (Python sync pipeline)** — the metadata sync now
  enriches `metadata/current/_unicefdata_indicators.yaml` with indicator
  reference metadata from the UNICEF RDM API (definitions, numerator/
  denominator, aggregation method, sector/domain, SDG/SOWC/Covid/Emergency
  flags, custodians, data sources, tags, related indicators), and writes
  long-form texts to a new sibling
  `metadata/current/_unicefdata_indicator_details.yaml`. One fetcher, one
  schema: fetched once at sync time by `python/unicefdata/rdm_client.py`
  (step 3 of `run_sync.py`, fail-soft) and consumed offline by all three
  language packages in later phases. 552 of 738 registry indicators matched
  as of 2026-08-16. See `docs/RDM_INTEGRATION_PLAN.md` (Phase 1).

### Fixed

- **Duplicate related indicators in the shipped metadata (RDM roadmap pass 3b)**
  — the RDM API repeats entries in `relatedIndicators` for **14 of the 85**
  indicators that have a related list (worst case `CME_MRM0`: 33 entries, 17
  distinct codes; `MNCH_ANC4` listed `CME_MRM0` twice and so reported
  `Related (6)` for five codes). Fixed at the source, in
  `rdm_client.normalize_rdm()`, which now de-duplicates order-preservingly;
  `_unicefdata_indicators.yaml` was regenerated offline from
  `metadata/.rdm_cache` and re-mirrored to the Python, Stata and R trees, so
  every language's card counts and lists the same distinct codes. The three
  card renderers keep a defensive de-dupe of their own, so an older installed
  metadata vintage still displays honestly

- **Stata `info()` card layout v2 (RDM roadmap pass 3b)** — the card and
  `describe` were drawing `{hline 70}` rules around text that wrapped at
  `c(linesize)`, mixing two competing alignments (a col-15 facts gutter and a
  5-space narrative indent), splitting the quick facts around the narrative,
  mentioning `fullmetadata` as unclickable prose, and **truncating** long
  header names (`MNCH_ANC4` lost "at least four times during pregnancy by any
  provider" — the SDMX codelist store folds long names over two physical lines
  and the line-oriented reader kept only the first). The card now uses bare
  `{hline}` rules, one gutter for every label/value/body, a complete facts
  block followed by a separate `Indicator details` section with a clickable
  `fullmetadata` link, and a header name that wraps instead of truncating.
  `describe` shares the same geometry. Rendered output is now regression
  tested at `linesize` 79, 110 and 160. See `stata/CHANGELOG.md` for detail

- **Cross-language card interchange (Stata side, RDM roadmap pass 3b)** — three
  defects that made the Stata indicator card diverge from Python and R:
  the `dims` entries were built from a hardcoded human-label map instead of the
  real codelist values, so `{dimension, codes, names}` did not match
  (`SEX [M, F]` vs `SEX [F, M, _T]`); the card export auto-stamped
  `generated_at` from the wall clock, so Stata exports were never
  byte-reproducible and could not be diffed against Python's or R's (neither of
  which auto-fills it — the stamp is now opt-in via `stamp` /
  `generated_at()`); and the Stata YAML reader could not read the Python/R
  exports at all, silently corrupting YAML literal block scalars (`|-`) by
  gluing the block indicator to the value, collapsing paragraphs and swallowing
  every key that followed. All three are fixed in `stata/`; the reader now
  parses literal and folded block scalars with full chomping support and is
  verified byte-for-byte against PyYAML on a Python-written export. See
  `stata/CHANGELOG.md` for detail.

- **Cross-language search semantics (all three languages, RDM roadmap pass 3b)**
  — three defects that made the same query answer differently per language:
  1. **Search queried three different universes.** Python searched the SDMX
     codelist cache (792 codes), R the card store unioned with the canonical
     indicator metadata, Stata the card store (738). `search("climate")`
     returned 43 rows in Python — rows whose own indicator card reported
     `found=False` — and 0 in R and Stata. All three now search the **card
     store** (`_unicefdata_indicators.yaml`, byte-identical in the three
     trees), as the pass-③ Search spec requires, so every hit has a card that
     resolves and the result sets are identical: `climate` 0/0/0,
     `heatwave` 0/0/0, `exposure` 5/5/5, unfiltered 738/738/738. The 54
     codelist-only codes (the `HAZARD` / `CLIMATE_*` hazard-layer family,
     `ED_LG_*`, `PT_F_45-49_*` — all outside `GLOBAL_DATAFLOW`) stay reachable
     through the SDMX codelist; promoting them to registry indicators is a
     sync-pipeline change.
  2. **`sdg()` had no target boundary**, so `sdg(1)` also matched `16.2.1` and
     `16.9.1`. The character after the prefix must now be a `.` or the end of
     the target, in all three languages (`docs/RDM_API_REFERENCE.md` §5.3).
  3. **Stata dropped the whole `flags()` filter on an unrecognised name**
     (`flags(sowk)` returned all 738 records and poisoned AND-composition,
     while Python and R returned none). A non-empty `flags()` naming no known
     flag now matches nothing in all three, and the unrecognised names are
     reported: `r(flags_unknown)` (Stata), `result.attrs['flags_unknown']`
     (Python), `attr(x, "flags_unknown")` + a warning (R).

  Also: Stata `search, limit(0)` now means "no cap" instead of clamping to 1
  (Python's `limit=0`/`None` semantics), and `describe, saving()` propagates an
  export failure and returns `r(saving)` on the no-RDM branch exactly as on the
  RDM branch. The README/help parity claims were tightened to say what is
  identical (universe, filter semantics, matching code set) and what is not
  (return type, printing, result order).

- **Cross-language card and search correctness (RDM roadmap pass 3d)** — five
  defects that survived the pass-3b sweep, each of them a silent wrong answer:
  1. **A codelist code containing spaces was shredded by the Stata export.**
     `r(dim<i>_codes)` was space-joined and both card writers split it on
     whitespace, so `HIV_AIDS.DATA_SOURCE` — which really carries
     `AIDS Indicator Survey 2003-04` — exported five codes where the store has
     one. Codes now travel `|`-joined end to end (assembler, YAML writer, JSON
     writer), the separator the sibling `names` list already used; only the
     human `DIM (c1 c2 …)` display string stays space-joined, identically in
     the three languages.
  2. **Stata upper-cased the canonical code**, so search result *sets* diverged
     from Python's and R's for every registry key that is not all upper-case
     (`TRGT_2030_PV_CHLD_AllPOP_NATPOVL`), and the upper-cased form then missed
     the case-sensitive SDMX codelist store. All three now fold case when
     matching and return the code **exactly as the store spells it** — Python
     and R gained a real case-folded index (their "try it upper-cased" fallback
     never resolved a mixed-case key either). Asserted over the whole store,
     not a sample, in the three suites.
  3. **`unicefSearch(flags = c("", "sowc"))` returned all 738 rows** instead of
     101: R's `has()` helper tested element 1 only, so an empty first element
     dropped the filter — the silent no-op class this program exists to remove.
     Fixed for every filter argument; Python and Stata were audited for the
     same shape.
  4. **A whitespace-only filter value self-dropped and disagreed per language**
     (`sector` of three spaces: 738 rows in Python and R, 552 in Stata). The
     locked rule now holds uniformly, for `sector`, `custodian`, `tag`, `type`,
     `dataflow`, `sdg` and `flags`, in all three languages: a **supplied**
     filter that normalises to nothing matches **zero** rows; only an absent
     option is "no filter".
  5. **Exporting an unknown code diverged**: Python wrote a `found: false`
     document while Stata exited 111 and R quietly did nothing. It is now an
     **error in all three** — Python raises `KeyError`, R stops, Stata exits
     111 — and nothing is written, because a `found: false` file is not a card.
     A code that *is* known but has no RDM record still exports.

  Also: the Stata `info()` card's verbose `URN` row no longer breaks the card.
  A URN is one ~84-character unbreakable token, which no SMCL paragraph
  construct can lay out, so at `linesize 79` it ran past the rule and the
  terminal re-broke it off the gutter; the row is now split by the renderer at
  the gutter width and every continuation lands on column 15. Regression tested
  on the captured render at `linesize` 79.

## [2.8.1] - 2026-06-04 (Python)

### Changed

- **`SDMXForbiddenError`** — promoted from `pass`-only to a structured
  exception that propagates the 403 response envelope. Mirrors the existing
  `SDMXNotFoundError` enrichment pattern. New keyword-only attributes:
  - `response_text`: first 500 chars of the 403 body
  - `response_headers`: dict copy of response headers (CF-Ray, Server,
    Retry-After, X-Request-Id — the fields that disambiguate gateway 403s
    from upstream 403s)
  - `status_code`: `403` when raised by `_handle_http_error`; defaults to `None` on direct construction (back-compat). Kept for symmetry with downstream envelope dicts.
  - `last_url`: the URL of the request that was rejected

  The positional `message` argument is preserved, so `str(err)` and
  `err.args[0]` are byte-for-byte identical to v2.8.0. Existing
  `except SDMXForbiddenError:` clauses (`test_fallback_fix.py`,
  `test_download.py`) keep working without modification.

  **Why**: forensic-propagation patch motivated by the 2026-06-02/03 UNICEF
  SDMX 60-70% 403 burst (transient WAF/rate-limit episode that recovered
  within 24-72h). When that recurs, the wrapper currently has no way to
  distinguish a Cloudflare edge 403 from a genuine SDMX entitlement 403 —
  the previous one-line exception discarded the very headers that
  disambiguate the two cases. This patch is defensive instrumentation only;
  it does not change retry semantics or call paths.

- **`SDMXForbiddenError`** is now re-exported from `unicefdata` top-level
  and listed in `__all__` (it was previously only reachable via
  `unicefdata.sdmx_client`). Brings parity with `SDMXNotFoundError`.

### Tests

- `python/tests/test_sdmx_forbidden_error_envelope.py` — mock-tier tests
  covering default-construction back-compat, kwarg propagation, headers
  defensive copy, end-to-end raise from `_handle_http_error`, and the
  back-compat assertion that `except SDMXForbiddenError:` clauses keep
  catching the new instance.

## [2.8.0] - 2026-06-02 (Python)

### Added

- **`unicefData(..., cascade_on_empty: bool = False)`** — opt-in to walk the
  dataflow fallback cascade even when the current attempt returned an empty
  result (200 OK, no rows) with a `year` or `countries` filter set. Default
  `False` preserves the v2.4.x latency-protection design from #91. Set `True`
  for the ~48% of the registry (356/738 indicators) where the same code lives
  in multiple dataflows with different (country, year) coverage profiles.
  Closes the deferred gap acknowledged in #91's resolution.

  **Why**: the v9 paper's Arm B (RQ10) re-run on v1.2.4 of the
  unicefstats-mcp wrapper (a 1,484-cell paired subset against the published
  canonical) surfaced 180 queries (12.1%) where v1.2.4's deterministic topic-
  specific routing missed data that v0.8.0's silent `GLOBAL_DATAFLOW` fallback
  had found. 84% of those 180 queries were on multi-dataflow indicators where
  the topic-specific dataflow had the indicator but no (country, year) slice,
  while `GLOBAL_DATAFLOW` did.

  Example: `CME_TMY15T19 ALB 2003` — `[CME, GLOBAL_DATAFLOW]` in metadata.
  CME alone returns empty (no Albania 2003 in the topic-specific dataflow).
  `cascade_on_empty=True` walks to `GLOBAL_DATAFLOW` and finds the data.

### Documentation

- `unicefData(start_year=, end_year=)` docstring now warns that year filters
  disable the fallback cascade by default for empty results and points to the
  `cascade_on_empty` escape hatch. The previous omission was the
  documentation bug that led to the v1.2.4 wrapper regression.

### Tests

- `python/tests/test_cascade_on_empty.py` — 17 mock-tier tests covering
  default short-circuit, cascade walking, back-compat default, no-year-filter
  unconditional cascade, all-empty exhaustion, and `fallback_dataflows=False`
  precedence + 11 fixture-metadata checks.
- `python/tests/test_cascade_on_empty_integration.py` — 10 live-SDMX tests
  (5 fixture × 2 directions), network-gated via `RUN_LIVE_TESTS=1`.

### Notes

- Skipped intermediate code-version slots `2.5.0`, `2.6.0`, `2.7.0` are
  preserved in git history but not tagged / not on PyPI; v2.8.0 is the next
  PyPI release after v2.4.2 per the maintainer's GitHub-multi-tag /
  PyPI-latest-only release pattern.

## [2.4.2 / 2.4.1 / 2.4.1] - 2026-04-20 (Python / R / Stata)

### Fixed

- **All platforms** — `Accept-Language: en` added to all SDMX API requests;
  prevents non-English indicator names returned by the UNICEF SDMX API when
  no locale is specified (fixes #45)
  - Python: `UNICEFSDMXClient` session headers (`sdmx_client.py`)
  - R: `httr::RETRY` call in `fetch_sdmx_text()` (`unicef_core.R`)
  - Stata: `urllib.request.Request` in `build_dataflow_metadata.py`
- **CI** — weekly metadata-sync workflow stabilised: stash guard prevents
  recurring `git checkout` conflict; issue-creation dedup prevents repeated
  failure tickets (fixes #65 #66 #68 #69 #75 #80)

## [2.4.1] - 2026-03-27

### Patch release

- Python version bump 2.4.0 → 2.4.1 (v2.4.0 tag was already published to PyPI before R/Stata were ready)
- CITATION.cff updated to 2.4.1
- No code changes — this is a version alignment patch

## [2.4.0] - 2026-03-26

### Cross-Language: `diagnose` Parameter

All three platforms now support a `diagnose` option that classifies empty results:

- **Python**: `unicefData(..., diagnose=True)` → `df.attrs["query_status"]`
- **R**: `unicefData(..., diagnose = TRUE)` → `attr(df, "query_status")`
- **Stata**: `unicefdata, ... diagnose` → `r(query_status)`

Status codes: `ok`, `indicator_not_found`, `country_not_found`, `year_not_found`, `year_beyond_range`.
Each includes `available_years`, `nearest_year`, and a human-readable `message`.

When `diagnose` is off (default), behavior is unchanged — year filters sent server-side for performance.

### Python v2.4.0

- **Query status codes**: `unicefData()` now classifies empty results via `df.attrs["query_status"]`.
- **Client-side year filtering**: Avoids SDMX API 404 quirk on survey-based dataflows (NUTRITION, MNCH, EDUCATION). Fixes 6 of 11 benchmark indicators that failed with year filters.
- **Smarter fallback logic**: Fallback dataflows only tried on real 404s, not on empty results from valid dataflows.
- **Cross-language spec**: `docs/QUERY_STATUS_CODES.md` defines status codes for Python, R, and Stata.

### R v2.4.0

- **`diagnose` parameter**: Added to `unicefData()` with tibble attribute output.
- **Bug fixes**: Missing `verbose` param, R dep floor 4.0, env parent fix, `%||%` cleanup, `\dontrun{}` examples.

### Stata v2.4.0

- **`diagnose` option**: Added to `unicefdata` with `r()` return scalar output.
- **Client-side year filtering**: Same fix as Python — avoids SDMX 404 on survey dataflows.

### Platform Versions

| Platform | Version |
|----------|---------|
| R | **2.4.0** |
| Python | **2.4.0** |
| Stata | **2.4.0** |

## [2.3.2] - 2026-03-22

### Repository Release v2.3.2

- **Python bumped to v2.3.2**: Minor version alignment per Minimum Bump Rule. Consolidates v2.2.1/v2.2.2 bug fixes into a proper minor release.
- **CITATION.cff updated** to v2.3.2
- **Version validation CI added**: `versioning-check.yml` runs `check_versions.py --check-consistency` on every PR, enforcing version bumps and cross-platform consistency.
- **`__COMPONENT_VERSIONS.yaml` regenerated** with current versions across all platforms.

Current platform versions: R 2.3.0 | Python 2.3.2 | Stata 2.3.1

---

## [python-2.2.2] - 2026-03-20

### Python (v2.2.2) - Bug Fix Release

- **`UNICEFSDMXClient.fetch_indicator()` dataflow resolution**: Auto-detects correct dataflow from metadata/prefix sequences instead of always using `GLOBAL_DATAFLOW`
- See [python/CHANGELOG.md](python/CHANGELOG.md) for full details

## [python-2.2.1] - 2026-03-20

### Python (v2.2.1) - Bug Fix Release

- **Bundled metadata paths corrected**: Resolved startup warnings for missing fallback sequences and indicators metadata files
- **Codelists filename fixed**: `MetadataManager` now correctly loads `_unicefdata_codelists.yaml`
- **Category lookup fixed**: `list_categories()` and `search_indicators(category=...)` now return correct results instead of all `UNKNOWN`
- See [python/CHANGELOG.md](python/CHANGELOG.md) for full details

---

## [2.3.0] - 2026-02-19

### Multi-Language Updates

- **Repository Reorganized**: Clean separation of language-specific packages
  - `r/` — R package (CRAN-ready)
  - `python/` — Python package (PyPI)
  - `stata/` — Stata package (SSC)
  - `paper/` — Academic documentation
- **R CRAN Compliance**: Cache directory moved to `tempdir()` (Benjamin Altmann review)
- **Paper Enhanced**: Added reproducibility and AI motivation section
- **All CI/CD**: Tests passing across platforms (R, Python, Stata)

### R (v2.3.0) - CRAN Ready

- ✅ Cache directory compliance (CRAN Policy 1.1.3.1)
- ✅ All reviewer feedback addressed (Uwe Ligges, Benjamin Altmann)
- ✅ 0 errors | 0 warnings | 2 notes
- See [r/NEWS.md](r/NEWS.md) for details

### Python (v2.1.0)

- Cross-language test suite verified (14/14 tests)
- Cache management at 30-day staleness threshold
- See [python/CHANGELOG.md](python/CHANGELOG.md) for details

### Stata (v2.3.0)

- Discovery Caching: Frame-based session caching (Stata 16+). YAML metadata parsed once, subsequent `search()` calls near-instantaneous
- **`__unicef_parse_indicators_yaml`**: Bulk YAML parser reads full indicators metadata into one-row-per-indicator dataset
- **`_unicef_load_indicators_cache`**: Frame cache manager with parser-version-based invalidation
- **`nocache` option**: Forces re-parsing of the YAML metadata file
- **`clear` option for search**: Clears data in memory before displaying search results
- **EDUCATION_LG dataflow**: New dataflow definition added

### Changed

- `clearcache` now also drops the `_unicef_indicators` frame cache
- `unicefdata_sync` automatically invalidates cached frame after metadata refresh
- `_unicef_search_indicators` v2.0.0: dataset-based search on cached metadata (Stata 16+); unchanged line-by-line parsing for Stata 14-15

### Removed

- Archived vestigial `_query_indicators.ado` and `_query_metadata.ado` (inherited from wbopendata, zero live callers) to `_archive/vestigial_wbopendata/`

### Tested

- Stata: 63/63 tests passing (100%) across 16 families

## [stata-2.2.1] - 2026-02-18

### Fixed

- **Multi-indicator fallback overwrite**: Primary HTTP import no longer clobbers valid fallback data (added `ind_success_via_fallback` guard)
- **Search tier-filter bypass**: First match block in `_unicef_search_indicators` now applies tier/orphan filtering (was missing, allowing unfiltered indicators to leak)
- **`latest`/`mrv` filter**: All required variables (`iso3`, `period`, `value`) checked individually instead of only last `_rc`
- **São Tomé country match**: Broad `strpos` replaced with `iso3 == "STP"`
- **Label loop count**: Dynamically computed word count replaces hardcoded value (44)

### Removed

- Corrupt `_unicef_fetch_with_fallback.ado` (3-byte file, no callers) and references from all pkg manifests
- Dead `_get_sdmx_fetch` and `_get_sdmx_parse_structure` programs from get_sdmx.ado (-74 lines)
- Non-existent file references from pkg manifests (`_dataflow_indicators_list.txt`, `_unicefdata_countries.dta`)

### Changed

- `version` declaration updated from 11 to 14 (matching Requires: Stata 14.0+)

### Tested

- Stata: 63/63 tests passing (100%) across 16 families

## [2.2.0] - 2026-02-17 (Stata)

### Added

- **Input validation**: `wide_indicators` with single indicator now raises error 198 (previously warning)
- **Input validation**: `attributes()` without `wide_attributes`/`wide_indicators` now raises error 198 (previously silently ignored)
- **Input validation**: `circa` without `year()` now raises error 198 (previously silently ignored)
- **Dataset metadata**: `_dta[]` char records version, timestamp, syntax, indicator, dataflow
- **Variable metadata**: Variable-level chars on value and indicator columns
- **`nochar` option**: Suppress char metadata writes
- **4 new test families**: DATA (1), MULTI (2), PERF (1), REGR (1)
- **5 new DET tests**: multi-country, time series, vaccination, nofilter, long series fixtures

### Fixed

- **Compound quoting**: All `strpos()` and `lower()` calls on `0` macro use compound quotes for `fromfile()` paths
- **Block comment bug**: `/*.csv` in comment parsed as block comment, swallowing DET test section
- **Windows backslash paths**: `c(pwd)` causing escape char errors in DET fixtures
- **XPLAT-01/04**: Cross-platform metadata paths corrected (Root/R/Stata instead of Python/R/Stata)
- **EXT-05**: Replaced unavailable CCRI dataflow with ECD; accepts graceful API error

### Tested

- Stata: 63/63 tests passing (100%) across 16 families

## [2.1.0] - 2026-02-07 (All Platforms)

### Added

- **Cache management APIs**: `clear_unicef_cache()` (R, 6 layers), `clear_cache()` (Python, 5 layers), `clearcache` subcommand (Stata, drops cached frames)
- **Python `SDMXTimeoutError`**: Typed exception for timeouts; configurable via `UNICEFSDMXClient(timeout=120)`
- **Cross-language test suite**: 39 shared fixture tests (Python 14, R 13, Stata 12) using shared CSV fixtures
- **YAML_SCHEMA.md**: Documents all 7 YAML file types used across the package

### Fixed

- **R `apply_circa()`**: Countries with all-NA values no longer silently dropped
- **R hardcoded paths**: Replaced with `system.file()` resolution in `indicator_registry.R`
- **Stata hardcoded paths**: 3-tier resolution (PLUS -> findfile/adopath -> cwd)
- **404 error context**: All 3 languages now include tried dataflows in error messages

### Changed

- Python timeout: raises `SDMXTimeoutError` instead of returning empty DataFrame
- Staleness threshold verified at 30 days across all 3 languages

### Tested

- Python: 32/32 tests passing
- R: 26/26 tests passing
- Stata: 7/7 QA + 12/12 cross-language tests passing

## [2.0.4] - 2026-02-01 (Stata)

### Fixed
- **False warning bug**: Resolved issue where valid disaggregation filters showed "NOT supported" warnings
  - Fixed metadata_path reset logic (line 707 of unicefdata.ado)
  - Changed from unconditional reset to conditional fallback
  - Preserves metadata_path when available, only resets if missing
  - Eliminates false warnings while maintaining error detection for truly unsupported filters
  - Validated: 32/32 cross-platform indicators with 100% consistency

### Changed
- **Examples documentation**: Refreshed unicefdata_examples.ado to match v2.0.4 API
  - Updated syntax documentation clarity
  - Improved disaggregation handling examples
  - Aligned with latest metadata system

### Updated (Cross-Platform)
- **Python**: sdmx_client.py aligned with fixed Stata behavior
- **R**: unicefData.R and unicef_core.R wrappers consistent with corrected logic

### Tested
- Python: 28/28 tests passing, 1 optional skipped
- R: 8/8 tests passing
- Stata: 32/32 cross-platform validation (100%)

## [2.0.0] - 2026-01-31 (All Platforms)

### Changed
- **Version alignment**: All platforms (R, Python, Stata) now at version 2.0.0
- **Documentation regenerated**: Roxygen2 man/*.Rd files updated with new internal helper docs
- **Workspace cleanup**: Consolidated internal/_archive/ folder, removed 326+ duplicate/stale files

### Fixed
- **R metadata.R**: Fixed incomplete `.yaml_scalar()` function that was breaking roxygen2 documentation generation

### Added
- New man/*.Rd files for internal helper functions:
  - `dot-create_vintage.Rd`, `dot-fetch_one_flow.Rd`, `dot-fetch_xml.Rd`
  - `dot-get_fallback_sequences.Rd`, `dot-is_http_404.Rd`
  - `dot-load_yaml.Rd`, `dot-load_yaml_from_path.Rd`, `dot-update_sync_history.Rd`
  - `get_fallback_dataflows.Rd`

## [1.10.0] - 2026-01-18 (Stata)

### Added
- **NEW**: `fromfile(filename)` option for offline/CI testing - loads data from CSV instead of calling API
- **NEW**: `tofile(filename)` option to save raw API response to CSV for creating test fixtures
- Enables deterministic, fast CI testing without network dependency
- Supports GitHub Actions and other CI workflows with pre-generated fixture files

### Example Usage
```stata
* Create test fixture (one-time, with network)
unicefdata, indicator(CME_MRY0T4) countries(AFG) tofile("fixtures/cme_afg.csv") clear

* Run tests using fixture (fast, no network)
unicefdata, indicator(CME_MRY0T4) fromfile("fixtures/cme_afg.csv") clear
```

## [1.9.3] - 2026-01-18 (Stata)

### Fixed
- **Critical bugfix**: `nofilter` option now correctly suppresses filter_option, allowing fetch of ALL disaggregations (sex M/F/_T, wealth Q1-Q5/_T)

## [1.9.2] - 2026-01-18 (Stata)

### Fixed
- **Critical bugfix**: `filter_option` now properly defined and passed to `get_sdmx` (was undefined, causing API-level filtering to fail silently)
- **Critical bugfix**: `countries()` option now passed to `get_sdmx` for API-level country filtering (previously only filtered post-download)
- **Critical bugfix**: Multi-value filters (e.g., `sex(M F)`) now converted to SDMX OR syntax (`M+F`) for correct API queries

### Changed
- Filter system now works at API level: queries like `countries(AFG BGD) sex(M F)` reduce downloads from 33,000+ to ~280 observations
- Default behavior returns totals only (`_T`); use `nofilter` to fetch all disaggregations

## [1.9.0] - 2026-01-17 (Stata)

### Added
- Tiered discovery options in `unicefdata` (Stata): default Tier 1; opt-in `showtier2`, `showtier3`, `showall`, `showorphans`
- Warning messages for non-default tiers indicating provenance and risk
- Examples do-file `doc/examples/run_tier_examples.do`
- Tier preservation check script `validation/scripts/check_tier_preservation.py`

### Changed
- Help docs updated with "Tier Filters" section; version banner set to 1.9.0
- Ado header bumped to 1.9.0 with NEW notes

### Notes
- Sync workflow should preserve tier metadata fields. Use `run_sync_enriched.do` to enrich and verify preservation.

## [1.8.0] - 2026-01-16 (Stata)
- Subnational access option and dataflow guards

## [1.5.2] - 2026-01-06 (All)
- Various improvements and tests across R/Python/Stata
