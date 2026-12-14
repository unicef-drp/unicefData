# unicefData (R Package) Changelog

## 3.2.0 (2026-12-14)

### Breaking changes

- **`subnational = TRUE` is needed for the subnational dataflows**, as
  Stata's `subnational` option and Python's `subnational=True` (spec
  `resolver.subnational`). Without it, a subnational first dataflow
  (`dataflow` or the one resolved) is an error of class
  `unicef_invalid_request` (also `unicef_subnational_required`) before any
  request; among several indicators that indicator is skipped with a
  warning, and the call is an `unicef_invalid_request` error when every one
  is skipped; the fallbacks leave them out, so `e$tried_dataflows` of a
  not-found error no longer lists them. With it, a message says the
  download may be large. A dataflow is subnational when its id ends in
  `_SUBNAT`, `_SUB` or `_SUBNATIONAL`, or contains `_SUBNAT_`.
  ED_FLS_NUM_GAP_* and ED_FLS_READ_GAP_* (first dataflow
  EDUCATION_FLS_SUBNATIONAL) now need it. Tests in
  `tests/testthat/test-subnational.R`.

- **`latest = TRUE` with `mrv` is refused** (#479): an error of class
  `unicef_invalid_request` before any request, as in Python and Stata.
  `latest` is `mrv = 1` on the rows with a value, and the two together
  were `mrv` then `latest` here and in Python, `latest` then `mrv` in
  Stata. Use one of them. Test SELR-05 in
  `tests/testthat/test-selection-rules.R`.

- **Other changes under "Changed" alter what an unchanged call returns:**
  the wide formats (shape changes, plan step W2 and #476); `indicator_name`
  filled by default; `latest`, `mrv` and `circa`, where `data_source` is
  not part of a series, a `data_source_priority` of 1 is preferred (values
  change) and rows are chosen as in Python and Stata; the new
  `data_source_priority` column; a selection or default that no longer
  keeps the rows with no value in its dimension; several indicators with
  one not served (the others' rows and status `partial`); and the
  warnings returned in `attr(x, "warnings")`.

### Changed

- **The shipped metadata is frozen from vintage 2026-12-14** (D7, #234).
  Compared with 2026-12-10 it adds the weekly refresh of 14 Dec 2026: the
  RDM record of SP_IOIMSS, and UNICEF_REGIONS_CLASSIFICATION recorded at
  version 1.0 with `listed_version` 2.0 (#492). No count changes.

- **The skipped subnational dataflows are named only when nothing is
  found** (#462), as in Python and Stata: the `unicef_not_found` message
  has "Not tried without subnational = TRUE: CME_SUBNATIONAL" after "Tried
  dataflows". Before, a message named them on every call for a CME
  indicator, data or not. Tests SUBNAT-FALLBACK and SUBNAT-QUIET in
  `tests/testthat/test-subnational.R`.

- **A selection on a dimension the indicator lacks is returned as the
  `dimension_absent` warning** (#463): `attr(x, "warnings")`, a data frame
  with columns `code`, `message` and `hint`, set only when there is one.
  The `warning()` text is unchanged ("CME_MRY0T4 has no residence
  dimension; the selection U is ignored"); the hint names what the
  dataflow serves ("CME serves sex, wealth_quintile"). Python returns the
  same in `attrs["warnings"]`, Stata in `r(warning_codes)` and
  `r(warning_<k>_*)`. New helper `.dimension_absent()`; tests in
  `tests/testthat/test-dimension-absent.R` (DIMABS-01 to DIMABS-06).

- **`indicator_name` is filled by default** (dev #241), from the shipped
  metadata (`_unicefdata_indicators.yaml`, no request), as Python does. The
  data request serves no label column, so it was empty unless
  `add_metadata = "indicator_name"` asked for it: in the gate run of
  10 Dec 2026 it was empty in all 62 conformance cases that return it, where
  Python filled every one. A code the shipped metadata does not name keeps
  its value. New helper `.fill_indicator_names()`, called by
  `clean_unicef_data()`; tests in `test-indicator-name.R`; conformance case
  GET-N05.

- **Requested codes that are not served are returned as the
  `filter_not_served` warning** (#468): a row (code, message, hint) in
  `attr(x, "warnings")`, one per indicator and dimension, besides the
  `warning()`. The text now starts with the indicator (`CME_MRY0T4:
  wealth_quintile Q9 not in the data; values served: Q1 _T`). New helper
  `.filter_not_served()`. Once a selection has emptied the data, no later
  selection warns (it said a served code was not served), as Python and
  Stata. Tests in `tests/testthat/test-filter-not-served.R`.

- **`circa` says when it returned another year: the `circa_year_used`
  warning** (#469). One row (code, message, hint) per indicator in
  `attr(x, "warnings")`, besides a `warning()`, when for some countries the
  period returned is not in the year requested (`floor(period)` is not the
  target): `NT_ANT_HAZ_NE2: circa used another year than requested for 1 of
  1 countries`, hint `BGD 2016 -> 2015.917` (at most 20 items, then `; and N
  more`). It said nothing. New helper `.circa_year_used()`, called by
  `apply_circa()`; tests in `tests/testthat/test-circa-year-used.R`.

- **A dimension with no total that splits a country-year: the
  `no_total_served` warning** (#470). One row (code, message, hint) per
  indicator and dimension in `attr(x, "warnings")`, besides a `warning()`,
  when two returned rows differ only in a dimension with no `_T` that no
  argument selects: `HVA_PREV_KNOW: data_source has no total; 1 country-year
  has 2 values`. It said nothing. Not with `raw`. New helper
  `.no_total_served()`; tests in `tests/testthat/test-no-total-served.R`.

- **`circa`, `latest` and `mrv`: `data_source` is not part of a series;
  ties are kept** (#473). `.series_key()` leaves `data_source` out: with it,
  where the dataflow makes it a dimension (HIV_AIDS, MNCH,
  FUNCTIONAL_DIFF), every survey round was its own series and `latest`
  returned all of them. `apply_latest()`, `apply_mrv()` and `apply_circa()`
  keep every row of the periods they choose (`slice_max(with_ties = FALSE)`,
  `slice_head()` and `slice(1)` kept one); `no_total_served` takes
  `data_source` also where it is an attribute, so a tie is always said.
  Tests in `tests/testthat/test-data-source-series.R`.

- **Selection warnings in dimension order** (#477). `filter_not_served`
  and `dimension_absent` now come in dimension order (sex, age, wealth,
  residence, maternal_edu, education_level, disability), as in Python and
  Stata, with or without `raw`; every `filter_not_served` came first. Tests
  FNS-11 and FNS-12 in `tests/testthat/test-filter-not-served.R`.

- **Tests pin `raw` with a `_T` an indicator does not serve** (#478):
  FNS-09/10. R already kept that indicator's rows and every age; Stata now
  does.

- **`data_source_priority` is returned where the dataflow serves it**
  (#480): MNCH, NUTRITION and CAUSE_OF_DEATH, right after `data_source`, as
  character (`"1"` the custodian's preferred source of a year, `"0"` another
  survey in the same calendar year). It was on the exclusion list and never
  renamed. Tests in `tests/testthat/test-data-source-priority.R`.

- **`latest`, `mrv` and `circa` prefer `data_source_priority` 1 in a
  calendar year** (#480). Values change where a dataflow marks a second
  survey of a year with 0 (NUTRITION): PAK NT_BF_CBF_12_15 latest is DHS
  2018-02 (69.6), not NNS 2018-09 (68.4). New helpers
  `.prefer_priority_source()` and `.source_priority_used()`; new warning
  code `source_priority_used`. Tests SPRI-01 to SPRI-07 in
  `tests/testthat/test-source-priority.R`.

- **`source_priority_used` only where the preference changed the rows
  returned** (follow-up to #480): not where the preferred survey was the one
  chosen anyway (26 of 28 warnings in a live NUTRITION sweep). New helper
  `.priority_aside_chosen()`: the plain choice on every row. Values
  unchanged. Test SPRI-09 in `tests/testthat/test-source-priority.R`.

- **Warning texts aligned with Python and Stata** (#479).
  `filter_not_served` names the requested codes in upper case
  (`wealth = "q9"` says `Q9`), and the `circa_year_used` hint drops a
  repeated period after formatting, so two periods that round to the same
  three decimals are listed once. Values unchanged. Tests FNS-13 in
  `tests/testthat/test-filter-not-served.R` and CYU-10 in
  `tests/testthat/test-circa-year-used.R`.

- **`dimension_absent` for an indicator whose rows have no value in the
  dimension** (#479). With several indicators from different dataflows,
  one without a dimension the other has, a selection on it said
  `filter_not_served` "returning 0 rows" for that indicator and kept its
  rows. `filter_unicef_data()` now takes such an empty column out for the
  selection and puts it back after, so it is `dimension_absent`, as in
  Python and Stata. Rows unchanged. Tests DIMABS-07 and DIMABS-08 in
  `tests/testthat/test-dimension-absent.R`.

- **Rows chosen as in Python and Stata** (#479). **Values change** in rare
  cases. `latest` never takes a row with no period (a TIME_PERIOD such as
  `2015-Q1` does not convert): a series whose every period is missing
  returned its rows, and now returns none, as `mrv` and `circa` already
  did. `circa` drops only the same row nearest two targets, not exact
  duplicates: `keep_duplicates = TRUE` keeps them, else the duplicates step
  drops them with its warning (circa dropped them whatever
  `keep_duplicates` said). In an indicator that has a dimension, a
  selection or a default (`filter_unicef_data()`) drops the rows with no
  value in it, as Python's `isin`; they were kept. The rows of an
  indicator with no value in the column (several indicators) are still
  kept: new helper `.lacks_dim()`. Tests SELR-01 to SELR-06 in
  `tests/testthat/test-selection-rules.R`.

- **Shape changes: no wide format merges observations** (plan step W2;
  docs/ARCHITECTURE.md section 5.1), as in Python. `apply_format()` called
  `tidyr::pivot_wider()` without `values_fn`: where two rows claimed one
  cell (`sex = "ALL"` in `format = "wide"`), the year columns became
  list-columns, with tidyr's "values are not uniquely identified" warning.
  Now:
  - every wide format carries `geo_type` right after `country`;
  - a disaggregation dimension with more than one value in the result stays
    an id column (`wide`, `wide_indicators`), so a call with the default
    selections keeps its columns plus `geo_type`, and only the requests that
    used to merge rows gain one;
  - two rows for one cell that are not the same observation (they differ in
    `obs_status`, say) are an error of class `unicef_invalid_request` naming
    the cells and the columns they differ in; the same observation twice
    (`keep_duplicates = TRUE`) fills its cell once, and a row with no value
    fills none; a row with no period (`wide`) or no code in a pivot
    dimension is left out, with a warning;
  - `wide_indicators` with one indicator pivots to one indicator column; it
    returned the long table with a "designed for multiple indicators"
    message (GET-F07);
  - an empty result keeps the format's id columns (GET-F05);
  - `format = "wide"` no longer prints its notes ("returns years as
    columns", "may produce complex output").
- **`format = "wide_dimensions"`**, the spec's name, pivots any dimension of
  the result (`disability_status`, `education_level`, ...), not only the
  five `wide_attributes` allowed. The id columns are `iso3`, `country`,
  `geo_type`, `period`, `indicator`, the country columns and every other
  dimension present. `wide_attributes` stays as a silent alias, and so do
  `wide_sex`, `wide_age`, `wide_wealth`, `wide_residence` and
  `wide_maternal_edu`: `wide_dimensions` with that dimension as the pivot,
  still with every value of it selected. They made `<indicator>_<code>`
  columns and dropped the other dimensions; they now make `value_<code>`
  columns, one row per indicator, as `wide_dimensions` does.
- **An unknown `format`, `wide_dimensions` with no `pivot`, and an attribute
  or a dimension the result lacks in `pivot` are errors of class
  `unicef_invalid_request`**, the first three before any request. An
  unknown format was a plain `match.arg()` error; `wide_attributes` with no
  pivot, or with a pivot the result lacked, printed a line and returned the
  long table, and an attribute in `pivot` was pivoted. `data_source` is
  never a wide dimension (#476), in the three dataflows where SDMX makes it
  one too.
- Tests in `tests/testthat/test-wide-shape.R`, the same cases as Python's
  `tests/test_wide_shape.py`.
- **Shape changes: two sources in one cell split the wide row by source**
  (#476), as in Python. Where `no_total_served` warns on `data_source`
  (HIV_AIDS: an AIS and a DHS value for one country-year), the rule above
  would be an error. Now the row group, one row of the layout, splits by
  source: `data_source` becomes an id column right after the dimensions,
  every row of that group carries its source and the other groups an empty
  one (`NA`). Without such a cell there is no `data_source` column. In
  `wide` a country with a tie becomes one row per survey. The warning's
  hint adds "the wide layout keeps one row per source for these
  country-years". Two rows for one cell with no source on either are still
  an error. Tests in `tests/testthat/test-wide-shape.R`, including layer
  L1: the five outputs of `spec/fixtures/wide` from its `long.csv`, with
  its `data_source` tie (IND_C, Nepal 2016), and the former format names
  on them.

- **Several indicators, one served by no dataflow: the others' rows and
  status `partial`** (#467). It was skipped with no warning, and when no
  indicator had rows the 0 rows of one that is served were returned instead
  of the error. Now a warning (class `unicef_indicator_not_served`) and a
  row `indicator_not_served` in `attr(x, "warnings")` name it, with the
  dataflows tried, and `attr(x, "failed_indicators")` gives it that status.
  It is judged after every dataflow asked for has run
  (`.combine_dataflow_runs()`). When none has rows, the `unicef_not_found`
  error names each one not served (`e$indicator`); when every one is
  served, 0 rows and the last one's status. One skipped for a subnational
  first dataflow has an entry and a warning `subnational_required`.
  `attr(x, "query_status")` is set on every call, not only with
  `diagnose` (`ok`, `partial`, the statuses found, else `"no_data"`), and
  `attr(x, "failed_indicators")` whenever one of several indicators has
  no rows; `"ok"` is no longer set on a result missing an
  indicator. Tests NS-01 to NS-12 in
  `tests/testthat/test-indicator-not-served.R`.

## 3.1.0 (2026-12-10)

### Breaking changes

- **`raw = TRUE` refuses a list of years, `circa`, `latest` and `mrv`** (dev
  #277, decision 5). R applied them after the selections, Python and Stata
  skipped them, so the three returned different rows. All three now stop
  with an error before any request (class `unicef_invalid_request`). A year
  or a range still applies. Tests in `tests/testthat/test-raw-refusals.R`.

- **`latest` and `mrv` keep each series** (dev #274, item 1), as `circa`
  does, in Python and Stata too. A series is a country, an indicator and its
  values of every dimension present, the served dataflows' own included
  (`sub_domain`, ...). They grouped by country and indicator only: with
  `sex = "ALL"`, `latest = TRUE` kept the rows of the latest year (a sex
  whose data stopped a year earlier was lost), and `mrv = 2` two rows
  across the sexes. `latest` now keeps one row per series, the first of two
  with the same latest period, as Python and Stata do. New helpers
  `.series_key()` and `.dataflow_dimensions()`; tests in
  `test-series-key.R`; shared conformance cases GET-Q13 to GET-Q15.

### Changed

- **`is_exhaustive` in the dataflow schemas holds only for a complete
  sample** (dev #305), as in Python. The internal `.summarise_sample_csv()`
  gains `start_period`; a sample cut by rows or by period marks no list
  exhaustive. The new internal `.summarise_sample()` also returns the
  `sample:` block each synced schema now carries (`start_period`,
  `max_rows`, `rows_read`, `truncated`, `top_n`). The internal
  `get_sample_data()` returns `list(sample = ..., columns = ...)`.
- **Dataflow order: the spec's resolver, as in Python and Stata.** Without
  `dataflow =`, the first dataflow tried is the indicator's own from the
  shipped metadata (it was the prefix sequence's first, read without the
  metadata), and the metadata's dataflows are followed by the prefix's
  sequence and `GLOBAL_DATAFLOW` (only the metadata's were tried for a code
  in the metadata). With `dataflow =` the rest of that list follows it.
  `detect_dataflow()` returns the first dataflow of the same list. New
  internal `.resolve_dataflows()`, checked against
  `tests/fixtures/resolver_sequences.csv` (`test-resolver.R`).
  - An explicit `dataflow =` is upper-cased before it is tried, as in
    Python and Stata (`dataflow = "cme"` asks for `CME`).
  - The internal `get_fallback_dataflows()`, which nothing called after
    this change, is removed, with its Rd page.

### Metadata

- **The shipped metadata is frozen from vintage 2026-12-10** (D7, #234).
  `inst/metadata/current/` changes only at a release
  (`scripts/freeze_metadata.py`), and `_frozen.yaml` in it names the
  vintage. It is now a byte copy of the files Python's generator writes
  (JP, 6 Dec 2026).
  - Compared with the first vintage (2026-12-06), 2026-12-10 adds
    `dataflows` as a list for every indicator (#286), the 10 Dec 2026 weekly
    refresh and the 46 regenerated dataflow schemas (#305).
  - At the first freeze, the dataflow list, the regions, the dataflow index,
    the indicator registry and the 46 schemas changed in style only: timestamps,
    `platform: python`, `null` for `~`, and `'1.0'` quoted. The content is the
    same, except two descriptions in the indicator registry: `DM_POP_URBN`
    and `DM_POP_U_GRT` were in Arabic and are now in Spanish, as in Python's
    file. Neither is in English yet.
  - The sync functions (`sync_dataflows()` and the others) now write to the
    user cache by default, even in a source checkout. They used to write into
    `inst/metadata/current/` there. Pass `output_dir` to write elsewhere. In a
    source checkout the package still reads `inst/metadata/current/` first,
    so a sync there no longer changes what that session reads.

- **Dataflows refreshed from the UNICEF API (2026-12-04): 46, was 70.** New:
  `CME_RISK_FACTORS`, `EDUCATION_FLS_NUMERACY`, `EDUCATION_FLS_SUBNATIONAL`,
  `EDUCATION_LG`, `MG_FLOW`, `UNICEF_REGIONS_CLASSIFICATION`, and the three
  `[DRAFT]` `HAZARD_*` flows (listed upstream, no data yet); the schema for
  `PT_CM_SUBNATIONAL`, missing from R, is added. Indicators in the new flows
  (for example `ED_FLS_NUM_ITEMS`, `ED_LG_READ_GRD_WTD`) now resolve without
  `dataflow =`. Removed: the 31 `CME_SUBNAT_<ISO3>` flows, `COVID` and
  `COVID_CASES`, delisted upstream.
- **Indicator metadata: 821 indicators** (31 new, 6 draft `HAZARD_*` codes
  dropped upstream); 62 dataflow lists updated. Indicators UNICEF no longer
  serves (for example `IM_POL3`, `IM_PCV3`, `GN_IDX`) are now tier 2.
- `PT_FGM` has a new dimension, `PROJ_SCENARIO` (defaults to `_T`).
- **Dataflow schemas re-synced (2026-12-05)** with the sampling rules shared
  with Python; the 46 files match Python's apart from `synced_at`.
- **The indicator registry shipped in `inst/` is refreshed: 821 codes, was
  733 (from 13 Jan 2026).** It now holds the same codes, names and parents as
  Python's copy.
- **The indicator map (`_unicefdata_indicators.yaml`) is rebuilt from the
  indicator metadata: 821 codes, was 738** (dev #261). The 83 new codes
  (35 with data, for example `ED_FLS_NUM_GAP_SEX`) are now found by search and have
  a card, but no RDM fields until the next RDM sync. The 552 RDM links are
  kept. Each entry's `dataflow` is now the indicator's primary dataflow, the
  first one the metadata lists, or `null` for the 321 tier-2 codes; it was
  `GLOBAL_DATAFLOW` for every code. No fetch reads this field.
- **RDM reference metadata re-synced (2026-12-06): 556 indicators linked,
  was 552** (dev #261). The sync now covers all 821 codes; the four newly
  linked are `IM_IPVC`, `IM_PCVC`, `PT_CHLD_MOTHER_IPV_12MNTH` and
  `PT_F_PS_V_PTNR_12MNTH`, and the other 79 of the 83 new codes have no RDM
  record. The 86 descriptions that the rebuild above left empty are filled
  from the RDM definition again. Upstream changes: `IM_POL3`, `IM_PCV3` and
  `IM_IPV2` are no longer published and 12 codes are newly published (11
  nutrition `TRGT_*` targets and `PT_F_PS-SX_V_PTNR_12MNTH`); 5 codes lost
  their tags; `PT_ADLT_PS_NEC` now counts mothers and primary caregivers, not
  adults. The long-form store holds 473 codes, was 469.
- **The fallback sequences (`_dataflow_fallback_sequences.yaml`, now 1.1.0)
  name only dataflows with a schema** (dev #349). 37 of the names in its 21
  sequences, such as `HEALTH`, `MORTALITY`, `UIS` and `CME_COUNTRY_ESTIMATES`,
  are not dataflows: each was requested, answered with a 404, retried (dev
  #240) and skipped. They are removed; the order is otherwise kept and nothing
  is added. The hard-coded sequences in `indicator_registry.R`, used when the
  file is missing, lose them too. The check is in Python's
  `tests/test_fallback_sequences.py`, which reads all four copies of the file.
- **The fallback sequences are generated from the API's evidence (1.2.0)**
  (dev #349). `spec/tools/make_fallback_sequences.py` writes the file's four
  copies from the series-key map (`_indicator_dataflow_map.yaml`), the
  schemas and the metadata, by six stated rules: the 1.1.0 sequences keep
  their order, each gains the dataflows that hold codes of its prefix (for
  example `CME_COUNTRY_PROFILES_DATA` in CME, `EDUCATION_LG` in ED, `WT` in
  WT), subnational dataflows are not added, and 13 prefixes get a sequence
  (`CCRI`, `ECON`, and the SDG prefixes such as `SH`, `SE`, `VC`); `ECO`
  and `COVID`, which no code has, are dropped. Codes outside the metadata
  that the API serves (#263) now reach a dataflow that holds them: 198 of
  231, was 0. No code that had a sequence gets a different first dataflow;
  for a code in the metadata whose own dataflows return nothing, the walk
  tries up to two more. Python's `tests/test_fallback_sequences.py` checks
  the copies against the script.

### Fixed

- **Several indicators: each keeps its own defaults** (dev #336,
  conformance GET-N02). `unicefData()` ran `filter_unicef_data()` once over
  the rows of all the indicators, so a default one indicator serves dropped
  the rows of another, with no warning: `NT_ANT_HAZ_NE2` (age `_T`) with
  `PT_CHLD_Y0T4_REG` (age `Y0T4` only) for ETH and NGA returned 18 rows, all
  `NT_ANT_HAZ_NE2`, where Python returns 20. Now each indicator's rows are
  filtered on their own, with its code and the dataflow that served it
  (`unicefData_raw()` records them in attribute `dataflow_by_indicator`),
  and then bound, as Python does. The defaults note is given per indicator.
  Live after the fix, the three languages return the same 20 rows. New
  tests MULTI-DEF-01 to MULTI-DEF-03 (`test-multi-indicator-defaults.R`, no
  network).

- **A 404 is not retried** (dev #240). `httr::RETRY()` retried every error,
  so a dataflow without the indicator was asked for `max_retries` times,
  with pauses, before the next dataflow was tried (`PT_F_20-24_MRD_U18_TND`:
  four requests to `PT` before `PT_CM`). 400, 401, 403 and 404 now stop at
  once, as in Python; 429, 5xx and timeouts are retried as before. New test
  `test-retry-status.R` (no network).

- **The data key puts the indicator where the dataflow's schema puts it**
  (#226). `.fetch_one_flow()` and `get_sdmx()` put it second, so
  `EDUCATION_FLS_SUBNATIONAL` and `MG_FLOW` (indicator third) answered 404.
  The new internal `.indicator_key_layout()` reads the shipped schema, and
  each dimension before `INDICATOR` gets an empty position; the key of a
  `REF_AREA.INDICATOR` dataflow is unchanged. `countries` filters
  `REF_AREA_ORIG` where there is no `REF_AREA` (`MG_FLOW`), and
  `clean_unicef_data()` makes it `iso3`; `raw = TRUE` gives it back as
  `REF_AREA_ORIG` (it stopped with "Column `REF_AREA` doesn't exist"). New
  `test-key-dimension-order.R` checks every shipped schema.

- **`countries` finds a country's regions in the subnational dataflows**
  (#226). A row is kept when its country column or its `REF_AREA_PARENT`
  holds a requested code (new internal `.in_countries()`), so
  `ED_FLS_NUM_GAP_SEX` for BGD returns Bangladesh's regions, not 0 rows.
  `ref_area_parent` is no longer dropped from the result.

- **A row with no country code is no longer repeated 43 times** (#226).
  `clean_unicef_data()` adds country names by a join on `iso3` with
  `countrycode::codelist`, and the join matched a missing `iso3` to the 43
  entities that have no ISO3 code. It now uses `na_matches = "never"`.

- **Rebuilding the indicator map emptied the descriptions the RDM sync had
  filled** (dev #261). The RDM sync gives a code with no description its RDM
  definition; `sync_indicators()` took the empty description from the
  metadata and kept it. When it carries the RDM fields over, an empty
  description now takes the RDM definition, as in Python and Stata.
- **`sync_indicators()` wrote `GLOBAL_DATAFLOW` for every code** (dev #261).
  It now writes each code's primary dataflow (`null` for tier-2 codes), as
  Python does, and lists the per-dataflow counts after the header's `rdm_*`
  keys. When `output_dir` has no map yet, the RDM fields come from the copy
  shipped with the package. R's file is valid YAML but wraps long values,
  which Stata's line reader does not accept; the shipped file is written by
  Python.
- **`sync_indicators()` and `sync_all_metadata()` no longer shrink the
  indicator map and drop its RDM fields** (dev #287). They rewrote
  `_unicefdata_indicators.yaml` with the 25 indicators in
  `config/common_indicators.yaml` and no `rdm_*` keys, so a sync in a source
  checkout replaced the shipped 738-code map, 552 of them linked to the RDM.
  They now build one entry per code in `_unicefdata_indicators_metadata.yaml`
  (821), as Python does, and carry over the RDM fields and the header's
  `rdm_*` keys of the existing file, following Stata's rules: a missing or
  empty field takes the old value, a real new value wins, and codes only in
  the old file are not added back. Logicals are written `true`/`false`. If no
  indicator metadata is found, an existing map is left unchanged.
- **The help examples for `sync_rdm()` and `sync_country_aggregates()` showed
  a developer's local checkout path** (dev #288). They now use
  `from = "path/to/unicefData/stata/src/_"`.
- **`residence = "URBAN"`, `"RURAL"` and `"TOTAL"` returned 0 rows** (dev #239).
  The API's residence codes are `U`, `R` and `_T`; the words were passed on
  unchanged, so a call with them returned no rows and a warning that they
  were not in the data. They now mean the codes, in any case, and are mapped
  where the selections are read, so a list may mix words and codes. The same
  words are mapped in Python, R and Stata; selection cases R02 and R03 check
  them on real data.
- **An empty result keeps its columns** (dev #237). A call that returned no
  rows gave a tibble with no columns, or with the API's raw names
  (`REF_AREA`, `TIME_PERIOD`, `OBS_VALUE`), so `dplyr` code stopped with
  "Unknown or uninitialised column: `iso3`". The empty long result now has
  the core columns `iso3`, `country`, `period`, `geo_type`, `indicator`,
  `indicator_name`, `value`, `unit`, and keeps its attributes
  (`query_status`, `message`). `simplify = TRUE` keeps the same columns as on
  a non-empty result. The dataflow's dimension columns are not known without
  rows and are left out. `raw = TRUE` and the wide formats are unchanged.
  Python does the same.
- **Schema sample values now follow the same rules as Python.** The sampled
  `values` in the dataflow schemas differed from Python's in most files.
  R's causes: `read.csv()` guessed column types, so the code `F` became 0
  (`OBS_CONF`), `TRUE`/`FALSE` became 0/1 and code lists mixed text and
  numbers; ties in the top 10 and sorting followed the locale; logicals
  were written `yes`/`no`; and numbers were written with 7 significant
  digits (1234567890.5 as 1.2345679e+09). Columns are now read as text,
  columns with a codelist are always categorical, ties are broken by value,
  lists sort by codepoint, and schema files are written with `true`/`false`
  and 15 digits. `get_sample_data()` gains `categorical_cols`.
- **Codes such as `3_7_1` and `2023_2024` were written unquoted** in the
  dataflow schemas, so YAML 1.1 readers (Python's among them) read them as
  the numbers 371 and 20232024. The schema writer now quotes strings that a
  YAML 1.1 reader would take as numbers.
- **The indicator registry never read the copy shipped with the package.**
  A new session fetched the codelist from the API on first use, and offline
  the registry was empty. It now reads the newer of the session cache and
  the shipped copy, as Python does: a fresh shipped copy is used without a
  request, and offline a stale one is used with a warning instead of an
  empty registry. `get_cache_info()` gains `loaded_from`.
- **Eight indicator names were stored in Spanish or Arabic** (for example
  `CME_ARR_U5MR`, `NT_VAS_TWODOSE`). The codelist parser took the first
  name in the response; it now takes the English one, and falls back to the
  first language present.
- **`list_indicators(dataflow = ...)` and `search_indicators(category = ...)`
  returned nothing.** Both filtered on a `category` field that the indicator
  codelist from the API never carries, and `search_indicators()` printed an
  empty category column. `list_indicators()` now resolves each indicator with
  `get_dataflow_for_indicator()`, the way `unicefData()` does;
  `search_indicators()` uses the prefix rule when there is no category, as
  Python does. Both matches ignore case.

## 3.0.0 (2026-12-03)

### Breaking changes

An unchanged call can return different rows or columns. What to change:

- **A selected code that is not served gives 0 rows**, with a warning listing
  the values served; it returned every row.
- **`_T` is the default for every dimension where it is served**, also those
  the indicator metadata did not list and those of the dataflow schema: for
  every value pass `"ALL"` to the option (`residence = "ALL"`), or
  `raw = TRUE` for a dimension without an option.
- **Several codes in one string are split**: `wealth = "Q1+Q5"` (or
  `"Q1 Q5"`, `"Q1, Q5"`) selects two quintiles; it matched nothing.
- **New columns** `education_level`, `disability_status` and `ethnic_group`
  (lower case) where the indicator has them; they were dropped. Code that
  selects columns by position needs checking.
- **An indicator no dataflow serves is an error** of class
  `unicef_not_found` (it was a warning and an empty tibble), as Python raises
  `SDMXNotFoundError` and Stata exits with r(677).
  `tryCatch(..., unicef_not_found = function(e) ...)` catches it;
  `e$indicator` and `e$tried_dataflows` say what was looked for.
  `unicefData_raw()` raises it too.
- **`raw = TRUE` applies only the selections you make, and no default.**
  `wealth = "Q1"` returned every quintile; `sex` applies only if you pass it.
  `countries` and the years apply, as before. The same in Python and Stata.
- **`raw = TRUE` returns the column names the API serves**: `REF_AREA`,
  `INDICATOR`, `TIME_PERIOD`, `OBS_VALUE` (they were renamed `iso3`,
  `indicator`, `period`, `value`), and no `country` column, which it added.
  The same columns, in the same order, as Python and Stata. Year lists,
  `mrv`, `latest` and `format` still apply. Found by `scripts/parity.py`.
- **Exact duplicate rows are dropped, with a warning.** They were kept
  (`ignore_duplicates` was documented but had no effect).
  `keep_duplicates = TRUE` keeps them.
- **Empty results say why:** `attr(x, "query_status")` is
  `"country_not_found"` (with a warning) when the indicator is served but not
  for the requested countries, and `"filtered_to_empty"` when a selection
  matched nothing, without `diagnose = TRUE` too, as in Python and Stata.
- **Defaults where `_T` is not served:** age takes the first of
  `Y0T4 Y0T14 Y0T17 Y15T49 ALLAGE`; disability takes `PD` only when `_T` is
  not served.
- **Messages:** every download prints the indicator and its RDM metadata,
  and a note when a default left values out, with `message()`:
  `quiet = TRUE` (or `suppressMessages()`) silences them,
  `nometadata = TRUE` shortens the display. "Note: Disaggregated data
  available" is gone.
- **Several indicators are fetched one by one**, each from its own dataflow
  and fallbacks, as in Python and Stata. One request with every code went to
  the first indicator's dataflow: `c("NT_ANT_HAZ_NE2", "CME_MRY0T4")` for
  FRA returned no rows and warned that neither had data for FRA, while CME
  has; in the other order the NT miss was dropped without a word. Each
  indicator with no rows now gets its warning, and the rows of an indicator
  without a dimension the other has (CME has no age) are kept: the default
  age `_T` dropped them. Shared cases C15-C19.

### Other changes

- **`fallback_dataflows = FALSE`** (new, on `unicefData()` and
  `unicefData_raw()`): only `dataflow` (or the one detected) is requested,
  and one that does not serve the indicator is a `unicef_not_found` error.
  The default, `TRUE`, tries the other dataflows as before. Python's
  `fallback_dataflows`, Stata's `nofallback`; parity cases C07 and C08.

- **Years with no data are not "not found".** The API answers 404 when the
  years match nothing, for an indicator it has. R now fetches that dataflow
  again without the years, as Python does, and returns 0 rows with
  `attr(x, "query_status")` `"year_not_found"` or `"year_beyond_range"`,
  `available_years`, `nearest_year` and a note (`unicefData("CME_MRY0T4",
  countries = "BRA", year = 2035)`: data covers 1931-2024). Without this,
  the `unicef_not_found` error above would have reported a served indicator
  as missing. Only an indicator no dataflow serves is `unicef_not_found`.
  A fallback dataflow that has the years is still tried; the empty result
  comes back only if none has them. Tests ALIGN-11 to ALIGN-13.
- **Years with no data: three statuses, three warnings**, the same words in
  Python and Stata, each a `warning()` (the year note was a `message()`):
  - a gap: "NT_ANT_HAZ_NE2: no data for BGD in 2009. There is data for BGD
    in 27 other years (1986-2022); the nearest is 2007." (`year_not_found`);
  - every year asked for is before the first or after the last year with
    data: "...no data for BGD in 2035, which is outside the years with data
    for BGD (1950-2024); the nearest is 2024." (`year_beyond_range`);
  - a valid country with no data in any year: "...no data for FRA in any
    year; other countries have data for this indicator."
    (`country_not_found`).
  With years, the API also answers with other countries' rows for those
  years; the country filter then left nothing, and a country with data in
  other years was marked `country_not_found`. R now fetches again without
  the years and classifies; a year miss found this way still tries the
  fallback dataflows (ALIGN-14), and a retry that fails with anything but a
  404 is an error, not "no data in any year" (ALIGN-15). `nearest_year` is the earlier year on a tie
  (`year = "2016,2018"` against 2015, 2017, 2019: 2015, it was 2017). The
  `diagnose` message for `country_not_found` uses the same words; the
  countries with data stay in `attr(x, "available_countries")`.
- **A `dataflow` that does not exist is an error** of class
  `unicef_not_found` (`e$dataflow`): "Not Found (404): Dataflow 'X' does not
  exist. List the dataflows with list_dataflows()." It was ignored: the
  fallback dataflows ran and returned another dataflow's data. A dataflow
  with a shipped schema exists; for any other, one request to the dataflow
  endpoint, and only a 404 is the error.
- **A malformed `year` or no indicator is an error of class
  `unicef_invalid_request`** (still an error; it had no class), raised
  before any request: `year = "20x0"` says the forms it takes. Catch it with
  `tryCatch(..., unicef_invalid_request = function(e) ...)`. The values
  served in the note on codes not served are sorted.
- **Country codes are checked against the shipped country list**
  (`_unicefdata_countries.yaml`, the warehouse's CL_COUNTRY codelist) and
  region list (`_unicefdata_regions.yaml`, CL_WORLD_REGIONS, which has a few
  aggregates CL_COUNTRY lacks: `WB_MI`, `UNDEV_*`). A code
  neither has is still requested and named in a warning; when none of
  the requested codes is known and nothing comes back,
  `attr(x, "query_status")` is `"country_unknown"`. As in Python and Stata.
  With `diagnose = TRUE`, an empty result for the countries now warns too.
- **Country codes match in any case.** `countries = "bgd"` returned 0 rows
  (`REF_AREA` was compared as typed); Python and Stata matched it. The same
  for the mixed-case aggregate codes (`UNSDG_OCEANIAexAUSNZL`).
- **The `country_not_found` message pointed at `list_countries()`**, which
  does not exist; it now says "ISO3, or an aggregate code
  (list_aggregates())".
- **`quiet = TRUE`** silences every message of the call (dataflow lines,
  metadata display, defaults note); warnings about the request itself (a
  code not served, duplicates dropped, a country with no data) are still
  given. Python has `quiet=True`; in Stata, prefix the command with
  `quietly`.
- **`keep_duplicates = TRUE`** keeps exact duplicate rows, which are dropped
  by default.
- **`filter_unicef_data(defaults = FALSE)`** applies only the selections
  given (what `raw = TRUE` uses), and marks a result the selections emptied
  with `attr(x, "query_status") = "filtered_to_empty"`.
- **Every dimension with a total defaults to it.** `filter_unicef_data()`
  collapsed only sex, age, wealth, residence, maternal education, education
  level, disability and ethnic group; any other dimension the metadata lists
  (`SCH_TYPE`, `HCF_TYPE` in the WASH dataflows) stayed upper case and was
  dropped by `metadata = "light"`, so `WASH_SCHOOLS` returned primary,
  secondary and all schools as three unlabelled rows per year (52 exact
  duplicates for `WS_SCH_W-I` in North America). Such a dimension now
  defaults to `_T` when the metadata gives it a total, and is kept, in lower
  case, when it still varies. Same rule as Python.
- **`attr(x, "retrieved_at")`** on every `unicefData()` result: the UTC time
  the data came back (`"2026-12-02T21:48:13Z"`), as Python's
  `attrs['retrieved_at']`; Stata stamps `char _dta[unicefdata_timestamp]`, in
  the local clock.
- **One selection rule for every disaggregation**, the same in Python and
  Stata. `sex`, `age`, `wealth`, `residence`, `maternal_edu`,
  `education_level` and `disability` take one code, several (a vector, or one
  string split on `+`, spaces or commas; any case) or `"ALL"`. Codes not
  served are dropped with a warning listing the values served; if none is
  served the result has 0 rows (it kept every row); `"_T"` where there is no
  total keeps everything; a dimension the data lacks is ignored with a
  warning. Only `sex` took a vector before: the others compared one value
  with `==`, so a vector errored and `"Q1+Q5"` matched nothing.
  `unicefData()` no longer errors on `sex = c("F", "M")` or `sex = NULL`, and
  `raw = TRUE` with another selection (`wealth = "Q1"`) now filters.
  `test-selection-parity.R`.
- `test-cli-alignment.R` (no network): the `unicef_not_found` error,
  `country_not_found` and `filtered_to_empty`, `raw = TRUE` with and without
  selections, duplicates dropped or kept, and `quiet = TRUE`; Python
  `test_cli_alignment.py` and Stata QA DL-19, DL-20 check the same.
  `test-404-fallback.R` expects the error. ALIGN-08 to 10: `country_unknown`,
  an unknown code among known ones, codes in any case.
- **The default is `_T` wherever it is served, the same in Python and Stata.**
  A dimension the indicator metadata did not list in
  `disaggregations_with_totals` kept every value even when `_T` was served;
  dimensions of the dataflow schema the metadata does not list were not
  defaulted at all. Where `_T` is not served, age takes the first of
  `Y0T4 Y0T14 Y0T17 Y15T49 ALLAGE` (this replaces the NUTRITION special case),
  disability `PD`, and any other dimension keeps every value.
- **The user is told when a default drops values.** The message names each
  dimension a default narrowed, the default kept, the other values served
  (sorted) and how to select them (`wealth = "Q1"`, or `raw = TRUE` for a
  dimension without an option), the same note as Python and Stata. It
  replaces "Note: Disaggregated data available", which listed every value
  served, unsorted, without saying which the defaults had dropped.
- **The indicator's metadata is displayed after a download, as in Stata and
  Python.** A header (indicator, the dataflow that served the data, name,
  description, observations, `unicefInfo()` for the full metadata), then the
  RDM reference metadata (definition, sector, SDG target, custodian, sources,
  and the first paragraph of why it matters, concepts, computation method and
  limitations), `unicefDescribe()` and the RDM record's URL, by `message()`.
  New arguments: `nometadata = TRUE` prints only the indicator, dataflow and
  observations; `fullmetadata = TRUE` prints every paragraph;
  `rdm_metadata = FALSE` also drops the RDM part. Before,
  `attr(df, "rdm_metadata")` held the record and nothing was shown. The
  selection now also reads the schema of the dataflow that served the data
  when the dataflow was auto-detected. `test-download-summary.R`.
- **`education_level`, `disability_status` and `ethnic_group` are kept in the
  output.** Left upper case, they were dropped as metadata attributes:
  `disability = "ALL"` returned `PD` and `PWD` rows with no column to tell
  them apart, and `education_level = "ISCED11_1"` returned rows that did not
  say so.
- `test-selection-cases.R` runs the 50 live cases in
  `tests/fixtures/selection_cases.txt` that Python and Stata run too:
  the selections and defaults, and the error and edge paths (statuses,
  errors, warnings, columns, `raw`). `python scripts/parity.py` runs
  them in the three languages and prints one table.
- The user agents of the metadata sync and the aggregates download send the
  package version; they said `unicefData/0.2.0` and `unicefData-R/1.0`.

- **`circa` finds the nearest year when the year itself has no data.** The
  request asked the API for that year alone: the result was 0 rows marked
  `year_not_found`, naming the nearest year without returning it. Every year
  is now requested, as in Python and Stata. `apply_circa()` chooses per
  series (country and dimension values: with `sex = "ALL"`, F, M and _T
  each), not one row per country and indicator; a tie goes to the earlier
  year; rows with no value are skipped (an all-NA series gave an NA row).
  `circa = TRUE` with no year is an error of class `unicef_invalid_request`;
  it was ignored. Tests: `test-circa.R` (offline), shared cases Y01-Y08.
- `get_sdmx()` documentation: `labels` defaults to `"id"` (codes only), as
  the code does; the help said `"both"`.

## 2.7.0 (not released on its own; ships in 3.0.0)

- **Country aggregates, offline.** `unicefListAggregates(agency, type)`,
  `unicefAggregateMembers(code)` and `unicefCountryAggregates(iso3, agency,
  type, code)` read the shipped `_unicefdata_country_aggregates.yaml` (UNICEF
  DAPM's Country-and-Region-Metadata ETL: UNICEF reporting and programme
  regions, World Bank income levels and regions, WHO, UNSD M49 and SIDS / LDC /
  LLDC lists, and more). The Python names `list_aggregates()`,
  `aggregate_members()`, `country_aggregates()` are exported as aliases.
- **`add_metadata` is data-driven.** `region` (UNICEF reporting region, top
  level), `income_group` (current World Bank classification) and `continent`
  now come from the store, with the embedded tables as fallback; new keys
  `reporting_region`, `programme_region`, `wb_region`, `who_region`, `sids`,
  `ldc`, `lldc`; every classification key also adds its `_code` companion
  (`region_code`, `income_group_code`, ...). The 12 Caribbean small states no longer resolve to `NA`;
  Djibouti and Sudan move to Sub-Saharan Africa per the SDMX hierarchy; 22
  countries change income group. Aggregate rows stay `NA`.
- **`sync_country_aggregates(from, output_dir)`** re-fetches the shipped
  store from a checkout or the raw GitHub tree, validates it before replacing
  the current copy, and resets the cache - the R twin of Python's
  `sync_country_aggregates()`. Example `examples/08_country_aggregates.R`.
- **`geo_type` covers every served aggregate**: the store's codes are unioned
  with CL_WORLD_REGIONS and any non-ISO3 REF_AREA is tagged 1.
- `clear_unicef_cache()` also resets the store; `test-package-completeness.R`
  requires it in the tarball; `test-country-aggregates.R` (AGG-01 to AGG-10).

## 2.6.0 (2026-09-02)

- **`sync_rdm(from, output_dir, verbose)`** refreshes the four RDM metadata
  stores from a URL or a local directory (misrouted paths fail fast with a
  clear message instead of a URL timeout), stops on a zero-fetch and warns on
  a partial one - the R half of the documented Metadata Sync surface.
- **Canonical disaggregation grammar.** `unicefData()` gains `education_level`
  and `disability` parameters (user values override the defaults), joining
  `wealth` and `maternal_edu`; the spellings are pinned cross-language by the
  shared `canonical_dims.yaml` fixture and `test-canonical-grammar.R`.
- **Tarball-completeness gate.** `test-package-completeness.R` runs inside
  `R CMD check`, so a built tarball missing metadata stores or shipping an
  RDM-empty registry fails the 5-platform check matrix instead of reaching
  users.

## 2.5.0 (2026-08-17)

Indicator reference metadata now ships with the package. `unicefCard(code)`
returns everything unicefData knows about one indicator as a nested list —
identity, definition, numerator and denominator, method of computation, unit,
sector and domain, SDG target, custodian, data sources, tags, related
indicators, the dataflows that serve it and the dimensions you can disaggregate
by — assembled offline from the shipped metadata, so it costs no network call.
`unicefInfo(code)` prints that card at your console width, `full = TRUE` adds
the long-form narrative (definition, limitations, interpretation), and
`unicefDescribe(code, file = "card.yaml")` writes it out as YAML or JSON (the
extension picks the format) in a byte-reproducible document you can diff.
`unicefSearch()` filters the 738-indicator card store on the same reference
fields — `text`, `sdg`, `sector`, `custodian`, `tag`, `flags`, `type`,
composable. R, Python and Stata read the same stores and apply the same rules,
so the same query returns the same card, the same dimension code lists and the
same result set in each.

### New Features

- **`unicefInfo()` never dead-ends (pass 3d).** A code known to *either*
  upstream source now renders a card that states which half is missing. Three-way
  contract: in the registry with no RDM record -> the SDMX card + "No RDM
  reference metadata for this indicator"; in RDM only
  (`card$identity$has_sdmx` is `FALSE`) -> what RDM knows + "No SDMX data
  available … reference metadata only", and no fetch hint; in neither ->
  `found = FALSE` and the search hint. `unicefDescribe()` no longer reports a
  reference-only code as "not found".
- **Reference-only metadata store** (`_unicefdata_rdm_reference_only.yaml`,
  107 records, flagged `has_sdmx: false`): the RDM records for codes that
  published indicators name as *related* but that have no SDMX data. All 178
  distinct related codes now resolve offline. `unicefSearch()` keeps the
  registry as its universe, so these codes stay out of results by default.
- **`unicefSearch(dataflow = )`** — filter on dataflow **membership**, exact on
  the id and case-insensitive, AND-composing with the other filters.
- **`unicefRdmRecord()`** — export path A, the raw RDM record, live and
  verbatim (JSON byte-for-byte as served; YAML converted locally with
  single-line scalars). Path B stays `unicefDescribe(code, file = )`.
- **SDG digit levels documented and tested** — `sdg = "3"` / `"3.2"` /
  `"3.2.1"` and lettered targets such as `"2.2.2a"`.


* **`unicefInfo(code, full =, width =)` and `print(card, width =)`**: the card
  is rendered at the **console's width** (`getOption("width")`, clamped to
  40...255) instead of a hardcoded 78, exactly as the Stata card tracks
  `c(linesize)`; pass `width =` to fix it. No rendered line ever exceeds the
  width — asserted at 79 / 110 / 160 for the tiered and the `full = TRUE` card.

### Bug Fixes

* **`diagnose = TRUE` misreported a non-contiguous `year` list as
  `year_beyond_range`.** For `year = "2016,2018"` the client-side filter first
  narrowed the fetched data to the `[2016, 2018]` envelope, so by the time the
  strict `period %in% year_list` filter emptied the result the only evidence
  left was whatever fell inside that envelope — `available_years` came back as
  the envelope's contents rather than the years the country actually has.
  The envelope filter is now skipped when a year list is in play (the strict
  filter is the real query anyway), matching the Python side, which passes
  `start_year`/`end_year` as `None` under `diagnose` + `year_list`. The list
  case now reports `year_not_found` with the full `available_years` and the
  `nearest_year` that minimises total distance to the requested years.
* **`unicefSearch(flags = c("", "sowc"))` returned all 738 rows instead of
  101.** The `has()` helper behind every filter tested `as.character(x)[1]`
  only, so an empty first element made the filter look absent and it was
  dropped — a silent no-op, the exact class of defect this release set out to
  remove. Supplied-ness is now decided on the **whole** vector, for every
  filter argument (`type`, `sdg`, `flags`, `sector`, `custodian`, `tag`,
  `dataflow`, `text`); Python and Stata were audited for the same shape.
* **A whitespace-only filter matched everything.** `sector = "   "` normalised
  to an empty needle and `grepl("", x)` is `TRUE`, so the whole store came
  back (Stata returned 552 rows for the same query — three languages, three
  answers). The locked rule now holds uniformly: a **supplied** filter that
  normalises to nothing matches **zero** rows; only an absent value (`NULL`,
  `""`, `character(0)`, a vector of empty strings) is "no filter".
* **Case-insensitive lookups missed every mixed-case code.** `.card_resolve_code()`
  tried the code, then its upper-cased form — which cannot resolve
  `TRGT_2030_PV_CHLD_AllPOP_NATPOVL`, the one mixed-case key in the shipped
  store. Resolution now goes through a case-folded index over all four stores
  and returns the **stored** spelling, so `unicefCard("trgt_2030_…")$code` is
  the registry's own string and the three languages agree on the result
  *strings*, not just the rows. Asserted over the whole store.
* **`unicefDescribe(code, file = )` on an unknown code silently did nothing.**
  It now stops and writes nothing, matching Python (`KeyError`) and Stata
  (`r(111)`): a `found: false` document is not a card. Without `file = `, an
  unknown code still messages and returns `NULL`.
* **The `Links` row no longer prints raw URLs.** A printed API query is 102
  characters and overran the card rule at every width. The row now carries the
  labelled affordances the Stata card shows — `methodology & limitations - RDM
  record - API query` — and `full = TRUE` lists the URLs underneath, on the card
  gutter, hard-wrapped so they cannot overrun.
* **The gutter is column 15, not 16**: values and narrative bodies were padded
  by 15 rather than 14, one column right of Stata's `{p2colset 2 15 15 2}`.
* **`dims[]` is identical in R, Python and Stata**: one source (the shared
  `_unicefdata_dataflow_metadata.yaml`, now shipped in `inst/metadata/current`
  as well — R and Python previously read a *sampled* per-dataflow store while
  Stata read the exhaustive one, so e.g. `MNCH_ANC4.AGE` had 7 values here and 8
  there), one filtering rule, one order (dimension ids sorted) and one cap
  (`CARD_MAX_CODES = 500`; `MNCH.DATA_SOURCE`'s 2,878 values are a data universe
  and its `codes` are omitted in every language). A 27-indicator /
  14-dataflow parity fixture is asserted by all three test suites.


* **`unicefCard(code)`**: new exported accessor assembling everything the
  package knows about one indicator into a single nested list — the
  *indicator card*. It is built offline from the shipped metadata (the
  RDM-enriched registry, the long-form details file, the canonical SDMX
  indicator metadata, the per-dataflow schemas and the dimension codelists)
  and its field names are identical to the Python `get_indicator_card()` and
  the Stata card, so the three languages are equality-testable. Sections:
  `identity` (code, name, category, dataflows, found, has_rdm, has_details),
  `reference` (definition, numerator, denominator, additional_details,
  aggregation_method, aggregation_population), `long_form` (rationale,
  concepts, computation_method, limitations, sdg_progress_methodology, with
  real `"\n\n"` paragraph separators), `taxonomy` (sector, domain, subdomain,
  indicator_type, custodian, co_custodians, data_sources, tags — the
  `"; "`-joined registry scalars become character vectors here),
  `classification` (sdg_target, sp_indicator and the six boolean flags),
  `related` (code/name pairs), `dims` (dimension, codes, names),
  `links` (urn, api_query, rdm_record) and `provenance` (rdm_id,
  rdm_published, metadata_vintage, source, retrieved, citation). Empty keys
  and empty sections are dropped; lookup strips whitespace and is
  case-insensitive; an unknown code returns
  `list(code = , found = FALSE, message = )` and never raises.
* **`unicefInfo(code, full = FALSE)`**: new exported function printing the
  indicator as a text card, with the section order and labels of the Stata
  `unicefdata, info()` card (**layout v2**): header (`CODE — Name` with the SDG
  target right-aligned — a name too long for the line wraps to a second line at
  the gutter instead of truncating), then the facts block — `Definition`,
  `Sector` (type and source on the same line), `Flags`, `Dataflow`,
  `Disaggreg.`, `Related (N)` (the first four distinct codes then `+K more`)
  and `Links` — and only then an `Indicator details` section with
  `Why it matters`, `Concepts`, `Computation method` and `Limitations`, closing
  with the fetch hint. One gutter throughout: labels at column 2, values *and*
  narrative bodies at column 15; wrapped at 78 columns. Long sections show
  their first paragraph, annotated `(paragraph 1 of N)` when `N > 1`; the
  option is named once in the section header (`full text: full = TRUE`), never
  per section. The `Indicator details` block is omitted whole — header, rule
  and all — for the 661 of 738 indicators with no long-form record. It returns the
  card invisibly with class `"unicefCard"`, so a stored card re-renders when
  printed at the console (`print.unicefCard()` is registered).
  (`internal/RDM_INTEGRATION_ROADMAP.md`, pass 3b.)
* **`unicefSearch(text, type=, sdg=, flags=, sector=, custodian=, tag=,
  fields=)`**: new exported search over the card store, offline. Free text
  matches `code`, `name`, `definition`, `rationale`, `concepts`,
  `computation_method`, `limitations` and `tags` (restrict with `fields=`);
  the card facets add `type`, `sdg` (prefix match on a target boundary, so
  `sdg = "3.2"` finds 3.2.1 and 3.2.2 and `sdg = "1"` never reaches 16.2.1),
  `flags` (OR within the vector, `is_` prefix optional),
  `sector`, `custodian` and `tag`. Filters AND-compose and all matching is
  case-insensitive. Returns a tibble of `code`, `name`, `sector`,
  `indicator_type`, `sdg_target` and `match` (a snippet naming the field the
  free text hit), carrying `attr(x, "flags_unknown")`. The searched universe
  is the card store — the same registry file Python and Stata search — so the
  three implementations return identical result sets for the same query.
* **`unicefDescribe(code, file =)`**: the describe record is now the flat view
  over `unicefCard()`, so describe, info and search all read the same
  assembled metadata; its return contract is unchanged. The new `file =`
  argument writes the **full** card — every section, long-form paragraphs and
  a `_metadata` provenance block (generated_by, content_type, code,
  metadata_vintage, rdm_record, api_query and an optional `generated_at`) — as
  a standalone single-indicator YAML with the same structure and keys as the
  Python `describe_indicator(code, save=)` export. Long-form paragraphs are
  emitted as literal block scalars and the file round-trips through
  `yaml::read_yaml()` and Python's `yaml.safe_load()`.
* **RDM reference-metadata attributes** (on by default, offline-first): every
  successful `unicefData()` fetch now attaches `attr(df, "rdm_metadata")` — a
  named list keyed by indicator code carrying the RDM (UNICEF Reference Data
  Management) enrichment fields `definition`, `sector`, `domain`, `custodian`,
  `data_sources`, `sdg_target`, `is_sdg`, `sp_indicator`, `is_countdown2030`,
  and `is_unicef_custodian`, plus the long-form texts `rationale`,
  `concepts`, `computation_method`, and `limitations` (lazily sourced from
  the shipped details file; paragraphs are separated by real `"\n\n"` blank
  lines) for each queried indicator that
  has RDM enrichment. Indicators without an RDM record simply do not appear in
  the list and absent fields are omitted per code — missing metadata never
  errors. The new `rdm_metadata = TRUE` parameter controls this; set
  `rdm_metadata = FALSE` to disable all RDM attributes. The field set matches
  the Python package's `df.attrs["rdm_metadata"]` contract.
* When a single indicator was queried, compact attributes
  `attr(df, "indicator_definition")` and `attr(df, "indicator_custodian")` are
  also attached by default (consistent with the `attr(df, "query_status")`
  convention); `rdm_metadata = FALSE` disables these too.
* **RDM metadata enrichment columns** (opt-in, offline-first): `add_metadata`
  in `unicefData()` now also accepts the RDM
  keywords `"definition"`, `"sector"`, `"domain"`, `"custodian"`,
  `"data_sources"`, `"unit"` (the indicator-registry unit of measure, `NA`
  when the registry has no unit — matching the Python package), `"sdg"` (adds
  the logical `is_sdg` flag), and the convenience group `"rdm"`
  (= definition, sector, domain, custodian, data_sources; excludes sdg and
  unit). Columns are joined
  from the shipped `_unicefdata_indicators.yaml` by indicator code; indicators
  without RDM enrichment get `NA` — missing metadata never errors. Enrichment
  columns remain opt-in and are unaffected by `rdm_metadata`.
* **`unicefDescribe(code)`**: new exported function printing and returning the
  full indicator record — short registry fields plus long-form RDM texts
  (full definition, rationale, concepts, limitations, computation method, SDG
  progress methodology). Long-form texts live in
  `_unicefdata_indicator_details.yaml`, which now ships inside the package
  (`inst/metadata/current/`, ~400 KB) so `unicefDescribe()` works fully
  offline. It is resolved through the same offline-first candidate chain as
  the indicator registry; only stale installs without the shipped file fall
  back to a one-time download from the unicefData repository, cached under
  `tools::R_user_dir("unicefData", "cache")`. Indicators without an RDM record
  are reported gracefully.
* Shipped metadata refreshed: `inst/metadata/current/_unicefdata_indicators.yaml`
  now carries the RDM enrichment fields (552 of 738 indicators matched), and
  `inst/metadata/current/_unicefdata_indicator_details.yaml` (long-form RDM
  texts) is bundled for the first time.
* `clear_unicef_cache()` now also resets the in-memory RDM metadata cache,
  including the caches the indicator card builds on the same stores (the
  captured YAML `_metadata` headers, the dataflow-schema and codelist caches,
  and the search index).
* `unicefDescribe()` now displays the newly synced RDM classifications —
  `sdg_target`, `sp_indicator` (Social Protection framework mapping) and the
  `is_countdown2030` / `is_unicef_custodian` flags on the Classifications
  line — and long-form texts print with their real paragraph breaks.

### Bug Fixes

* **Duplicate related indicator codes**: RDM records can repeat a code in
  `related_indicators` (`MNCH_ANC4` shipped six entries for five distinct
  indicators), which made the card's `Related (N)` tally and the `+K more`
  count wrong. `unicefCard()` now de-duplicates order-preservingly, so
  `card$related` and the info card report distinct codes; the renderer repeats
  the guard so a hand-built card cannot show a dishonest tally. This is a
  defensive layer *on top of* the sync-step de-duplication, so the card is
  right on any installed registry vintage. Same fix in Python.
  (`unicefDescribe()`'s `related_indicators` stays a verbatim registry
  passthrough.)
* **RDM loader hardening**: the offline-first metadata loaders no longer
  accept the first existing candidate YAML blindly. A candidate
  `_unicefdata_indicators.yaml` is accepted only if it actually carries RDM
  enrichment (cheap check: the file contains `rdm_id:`), and a candidate
  `_unicefdata_indicator_details.yaml` only if it self-identifies via
  `content_type: indicator_details`; otherwise the search continues down the
  chain to the shipped enriched copies. Previously a stale non-enriched
  `metadata/current` tree under the working directory (e.g. an old-schema
  sync output) silently shadowed the shipped files and broke
  `attr(df, "rdm_metadata")` and `unicefDescribe()`. The
  `UNICEF_DATA_HOME` / `UNICEF_DATA_HOME_R` environment override remains an
  explicit opt-in and wins unconditionally, without the marker check.
* A failed last-resort download of the details file is now remembered for
  the session (reset by `clear_unicef_cache()`), so offline stale installs
  no longer retry the network on every fetch.
* **`unicefSearch(sdg =)` stops at a target boundary**: the prefix had no
  boundary, so `sdg = "1"` also returned 16.2.1 / 16.9.1. The character after
  the prefix must now be a `.` or the end of the target, so `sdg = "1"` is
  Goal 1 and `sdg = "3"` is all of Goal 3 (`docs/RDM_API_REFERENCE.md` §5.3).
  Same fix in Python and Stata. Note that an exact query for a target with
  lettered children (`sdg = "2.2.2"`) no longer matches `2.2.2a`/`2.2.2b`.
* **`unicefSearch()` searches only the card store**: it used to union the card
  store with the canonical SDMX indicator metadata. The two ship identically
  today, so results are unchanged, but the union would have returned codes
  with no card as soon as the codelist grew — which is exactly how Python's
  search had drifted. A `flags` value naming no known flag now warns and
  returns `attr(x, "flags_unknown")` instead of silently returning nothing.

## 2.4.1 (2026-04-20)

### Bug Fixes

* Added `Accept-Language: en` header to all SDMX API requests via `httr::RETRY`
  in `fetch_sdmx_text()` — prevents occasional non-English indicator names
  returned by the UNICEF SDMX API when no locale is specified (fixes #45)

### Deprecations

* `page_size` parameter in `unicefData()` and `unicefData_raw()` is deprecated
  and now ignored. The UNICEF SDMX CSV endpoint always returns the full dataset
  regardless of pagination parameters. Passing `page_size` will emit a warning.
  Remove it from any existing code. (fixes #81)

## 2.4.0 (2026-03-26)

### New Features

* **`diagnose` parameter**: New `diagnose = TRUE` option for `unicefData()` that
  classifies empty results via tibble attributes:
  - `attr(df, "query_status")`: One of `ok`, `indicator_not_found`, `country_not_found`,
    `year_not_found`, `year_beyond_range`
  - `attr(df, "available_years")`: Years with data for this country+indicator
  - `attr(df, "nearest_year")`: Closest available year to the requested year
  - `attr(df, "message")`: Human-readable explanation
* When `diagnose = FALSE` (default), behavior is unchanged — year filters are
  sent to the API server-side for performance.

### Bug Fixes

* Added missing `verbose` parameter to `get_sdmx()` (was referenced but never
  declared; masked by `globalVariables()`)
* Bumped minimum R version from 3.5.0 to 4.0.0 (`tools::R_user_dir()` requires R >= 4.0)
* Fixed `.metadata_config` environment parent (now uses `emptyenv()` consistently)
* Removed redundant `%||%` redefinitions in `flows.R` (already imported from rlang)
* Excluded `R/README.md` from package build to avoid R CMD check NOTE
* Switched all `\donttest{}` examples to `\dontrun{}` for deterministic CI

## 2.3.0 (2026-02-19)

### CRAN Compliance

* Moved cache directory from `.unicef_cache/` to `tempdir()` for CRAN policy compliance
* All cached files now written to session-specific temporary directory
* Cache automatically cleaned up at R session end
* Updated DESCRIPTION file per CRAN reviewer feedback (Benjamin Altmann)
* Fixed LICENSE file format
* Added CRAN submission comments in `cran-comments.md`

### Testing

* All R CMD check tests passing (0 errors | 0 warnings | 2 notes)
* Tested on R-hub builder (Windows/Linux/macOS)
* 328+ automated tests across 11 test families

## 2.2.0 (2026-02-17)

### Testing Infrastructure

* Added 5 new testthat test files:
  - `test-transformations.R`
  - `test-deterministic.R`
  - `test-discovery.R`
  - `test-sync-pipeline.R`
  - `test-error-conditions.R`
* Added `helper-fixtures.R` with `testthat::test_path()` for R CMD check compatibility
* Deterministic fixture system with automated extraction via git hooks
* Full CI matrix: R (devel/release/oldrel × Ubuntu/macOS/Windows)

### Bug Fixes

* Fixed category resolution fallback in `list_categories()` - eliminates "UNKNOWN" entries
* Added input validation for `unicefData()` with helpful `search_indicators()` hint

### Documentation

* Added roxygen2 documentation for all exported functions
* Added vignettes for common workflows
* Replaced hardcoded paths with `system.file()` resolution for portability

## 2.1.0 (2026-02-07)

### Cache Management

* Added `clear_unicef_cache()` - clears 6 cache layers with optional reload
* All cache functions verified at 30-day staleness threshold
* Cache directory configurable via options

### Error Handling Improvements

* Fixed `apply_circa()` NA handling - no longer drops countries with all-NA values
* All 404 errors now include tried dataflows context
* Improved error messages with actionable suggestions

### Testing Infrastructure

* Added 3 new API response fixture CSVs (nutrition, sex disaggregation, multi-indicator)
* Created expected output fixtures for cross-language comparison
* Cross-language validation tests: R (13/13 passing)

## 2.0.0 (2026-01-31)

### Major Fixes

* Fixed critical path extraction bug in metadata sync
* All enrichment phases now working correctly
* Tier classification and disaggregation metadata properly loaded

### Documentation

* Roxygen2 regenerated for all functions
* Fixed `.yaml_scalar()` function documentation
* Updated all `man/*.Rd` files

### Testing & Quality Assurance

* Full test suite verified: R (26 tests passing)
* All R CMD check tests passing

### Breaking Changes

* Version bump to 2.0.0 reflects major reliability improvements

## 1.6.0 (2026-01-12)

### Enhancements

* Extended dataflow fallback logic for better indicator coverage
* Improved automatic dataflow detection
* Added support for new indicator prefixes

### Bug Fixes

* Fixed edge cases in indicator search
* Improved metadata caching reliability

## 1.5.0 (2025-12-15)

### New Features

* Added vintage parameter for historical data access
* Improved metadata synchronization
* Enhanced error messages for API failures

### Bug Fixes

* Fixed 404 handling for missing indicators
* Corrected URL construction for SDMX queries

## 1.4.0 (2025-11-20)

### New Features

* Added support for disaggregation filters (sex, age, residence)
* Improved data transformation pipeline
* Enhanced metadata validation

### Bug Fixes

* Fixed encoding issues in indicator labels
* Corrected time period parsing

## 1.3.0 (2025-10-10)

### New Features

* Initial R package release with core UNICEF SDMX API client
* Support for 700+ UNICEF indicators
* Metadata search and discovery functions
* Data download and transformation
* YAML-based configuration

### Documentation

* Comprehensive README with usage examples
* Vignettes for common workflows
* Full roxygen2 API documentation
