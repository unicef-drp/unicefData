# Changelog

All notable changes to the unicefdata Python library will be documented in this file.

## [3.2.0] - 2026-12-14

### Breaking changes

- **`subnational=True` is needed for the subnational dataflows**, as Stata's
  `subnational` option and R's `subnational = TRUE` (spec
  `resolver.subnational`). Without it, a subnational first dataflow
  (`dataflow=` or the one resolved) raises `InvalidRequestError` before any
  request; among several indicators that indicator is skipped with a
  `UserWarning`, and `InvalidRequestError` is raised when every one is
  skipped; the fallbacks leave them out, so a not-found error no longer
  lists them as tried. With it, a note says the download may be large. A
  dataflow is subnational when its id ends in `_SUBNAT`, `_SUB` or
  `_SUBNATIONAL`, or contains `_SUBNAT_` (`resolver.is_subnational`).
  ED_FLS_NUM_GAP_* and ED_FLS_READ_GAP_* (first dataflow
  EDUCATION_FLS_SUBNATIONAL) now need it. Tests in
  `tests/test_subnational.py`.

- **`dropna=False`, the default, is honoured** (spec `args.dropna`). The
  fetch (`fetch_indicator`, whose own default is `dropna=True`) dropped
  every row with no value or no period on every call, whatever
  `unicefData(dropna=...)` said. Now `unicefData()` keeps them unless
  `dropna=True`, which drops the rows with no value only, as in R and Stata.
  So by default:
  - a result can hold rows with a missing `value`, and rows whose period
    does not convert (`2015-Q1`), which `circa`, `latest` and `mrv` never
    take (#479);
  - a series whose every row lacks a value is returned, with status `ok`,
    where the result looked empty, the next dataflow was tried and the call
    ended in `SDMXNotFoundError`;
  - `mrv` counts the most recent periods with or without a value, as in R
    and Stata; with `dropna=True`, the most recent values. `latest` is still
    the most recent value.

  `raw=True` is unchanged: it already returned the rows as served.
  `fetch_indicator`'s own default is unchanged. Tests in
  `tests/test_dropna.py`.

- **`latest=True` with `mrv` is refused** (#479): `InvalidRequestError`
  before any request, as in R and Stata. `latest` is `mrv=1` on the rows
  with a value, and the two together were `mrv` then `latest` here and in
  R, `latest` then `mrv` in Stata. Use one of them. Tests in
  `tests/test_selection_rules.py`.

- **Other changes under "Changed" alter what an unchanged call returns:**
  the wide formats (shape changes, plan step W1 and #476); `latest`, `mrv`
  and `circa`, where `data_source` is not part of a series, a
  `data_source_priority` of 1 is preferred (values change) and
  `keep_duplicates` applies with `circa`; the new `data_source_priority`
  column; several indicators with one not served (the others' rows and
  status `partial`, where `SDMXNotFoundError` was raised); and the
  warnings returned in `attrs["warnings"]`.

### Changed

- **The shipped metadata is frozen from vintage 2026-12-14** (D7, #234).
  Compared with 2026-12-10 it adds the weekly refresh of 14 Dec 2026: the
  RDM record of SP_IOIMSS, and UNICEF_REGIONS_CLASSIFICATION recorded at
  version 1.0 with `listed_version` 2.0 (#492). No count changes.

- **A not-found error names the subnational dataflows it skipped** (#462),
  as R and Stata do: "Not tried without subnational=True: CME_SUBNATIONAL",
  after "Tried dataflows" in the `SDMXNotFoundError` message. They were
  named only in the log (INFO), where a default setup never shows them;
  they still are, on every call.
- **No "Filter key 'SEX' is not a valid dimension" warning on calls that
  set no sex** (#462). `fetch_indicator` checked the default sex (`_T`, a
  `_DefaultCode`) against each fallback dataflow's schema and warned when it
  had no SEX (CME_COUNTRY_PROFILES_DATA in example 09); R and Stata say
  nothing there. Only a sex the caller passes is checked now, through
  `unicefData()`. `get_sdmx()` is unchanged: its `sex="_T"` is a filter it
  always applies, and treating it as a default would change its raw
  output (250 rows to 398 for CME_MRY0T4 in BGD). Tests in
  `tests/test_sex_filter_warning.py` (since #463, `test_dimension_absent.py`).
- **A selection on a dimension the indicator lacks is returned as the
  `dimension_absent` warning** (#463): `attrs["warnings"]`, a list of dicts
  {code, message, hint}, set only when there is one. The `UserWarning`
  text is unchanged ("CME_MRY0T4 has no residence dimension; the selection
  U is ignored"); the hint names what the dataflow serves ("CME serves sex,
  wealth_quintile"). With `raw=True` it is now said and returned too; it
  was not. R returns the same in `attr(x, "warnings")`, Stata in
  `r(warning_codes)` and `r(warning_<k>_*)`.
- **Sex is no longer checked before the fetch** (#463). An explicit sex on
  a dataflow without SEX logged "Filter key 'SEX' is not a valid dimension
  in <dataflow>" and then got the `UserWarning` above: the same thing
  twice, in two wordings. Only the second remains, as in R and Stata.
  Tests in `tests/test_dimension_absent.py`, which replaces
  `tests/test_sex_filter_warning.py`.

- **Requested codes that are not served are returned as the
  `filter_not_served` warning** (#468): an entry {code, message, hint} in
  `attrs["warnings"]`, one per indicator and dimension, besides the
  UserWarning. The text now starts with the indicator (`CME_MRY0T4:
  wealth_quintile Q9 not in the data; values served: Q1 _T`) and uses the
  lower-case column with `raw`. With several indicators, the warnings of an
  indicator that a selection empties are kept when the others have rows (only
  frames with rows passed theirs on, the `dimension_absent` ones included).
  Once a selection has emptied the data, no later selection warns (it said a
  served code was not served), as R and Stata.
  Tests in `tests/test_filter_not_served.py`.

- **`circa` says when it returned another year: the `circa_year_used`
  warning** (#469). One entry {code, message, hint} per indicator in
  `attrs["warnings"]`, besides a `UserWarning`, when for some countries the
  period returned is not in the year requested (`floor(period)` is not the
  target): `NT_ANT_HAZ_NE2: circa used another year than requested for 1 of
  1 countries`, hint `BGD 2016 -> 2015.917` (at most 20 items, then `; and N
  more`). It said nothing. New helper `_circa_year_used()`, called by
  `_apply_circa()`; tests in `tests/test_circa_year_used.py`.

- **A dimension with no total that splits a country-year: the
  `no_total_served` warning** (#470). One entry {code, message, hint} per
  indicator and dimension in `attrs["warnings"]`, besides a `UserWarning`,
  when two returned rows differ only in a dimension with no `_T` that no
  option selects: `HVA_PREV_KNOW: data_source has no total; 1 country-year
  has 2 values`. It said nothing. Not with `raw`. New helper
  `_no_total_served()`; tests in `tests/test_no_total_served.py`.

- **`circa`, `latest` and `mrv`: `data_source` is not part of a series;
  ties are kept** (#473). `_series_key()` leaves `data_source` out: with it,
  where the dataflow makes it a dimension (HIV_AIDS, MNCH,
  FUNCTIONAL_DIFF), every survey round was its own series and `latest`
  returned all of them. `_apply_latest()`, `_apply_mrv()` and
  `_apply_circa()` keep every row of the periods they choose (it kept the
  first rows); `no_total_served` takes `data_source` also where it is an
  attribute, so a tie is always said. Tests in
  `tests/test_data_source_series.py`.

- **Selection warnings in dimension order** (#477). Without `raw`,
  `filter_not_served` and `dimension_absent` now come in dimension order
  (sex, age, wealth, residence, maternal_edu, education_level, disability,
  then any other dimension), as with `raw` and in R and Stata; every
  `filter_not_served` came first. New helper `_in_dimension_order()`. Tests
  in `tests/test_filter_not_served.py`.

- **Tests pin `raw` with a `_T` an indicator does not serve** (#478): its
  rows are kept, with several indicators too, and an age `_T` that is not
  served keeps every age. Python already did this; Stata now does.

- **`data_source_priority` is returned where the dataflow serves it**
  (#480): MNCH, NUTRITION and CAUSE_OF_DEATH, right after `data_source`, as
  text (`"1"` the custodian's preferred source of a year, `"0"` another
  survey in the same calendar year). It was left out of the light columns
  (`CRITICAL_COLUMNS`). Tests in `tests/test_data_source_priority.py`.

- **`latest`, `mrv` and `circa` prefer `data_source_priority` 1 in a
  calendar year** (#480). Values change where a dataflow marks a second
  survey of a year with 0 (NUTRITION): PAK NT_BF_CBF_12_15 latest is DHS
  2018-02 (69.6), not NNS 2018-09 (68.4). New helpers
  `_prefer_priority_source()` and `_source_priority_used()`; new warning
  code `source_priority_used`. Tests in `tests/test_source_priority.py`.

- **`source_priority_used` only where the preference changed the rows
  returned** (follow-up to #480): not where the preferred survey was the one
  chosen anyway (26 of 28 warnings in a live NUTRITION sweep). New helper
  `_priority_aside_chosen()`: the plain choice on every row. Values
  unchanged. Tests in `tests/test_source_priority.py`.

- **Warning texts aligned with R and Stata** (#479). `filter_not_served`
  names the requested codes in upper case (`wealth_quintile="q9"` says
  `Q9`), and the `circa_year_used` hint drops a repeated period after
  formatting, so two periods that round to the same three decimals are
  listed once. A test of `raw` that could never be true, before
  `no_total_served`, is removed. Values unchanged. Tests in
  `tests/test_filter_not_served.py` and `tests/test_circa_year_used.py`.

- **`keep_duplicates` applies with `circa`** (#479). **Values change** when
  the data hold exact duplicates: `circa` dropped them whatever
  `keep_duplicates` said; it now removes only the same row nearest two
  targets, and the duplicates step drops exact duplicates, or keeps them
  with `keep_duplicates=True`, as without `circa`. Two rules R and Stata
  now follow were already Python's and are pinned by tests: a row with no
  period is never taken by `latest`, `mrv` or `circa`, and a selection or
  default drops the rows with no value in the dimension. Tests in
  `tests/test_selection_rules.py`.

- **Shape changes: no wide format merges observations** (plan step W1;
  docs/ARCHITECTURE.md section 5.1). `_pivot_wide` was
  `pivot_table(aggfunc="first")`, which kept one of two rows for a cell
  without a word: with `sex="ALL"`, `format="wide"` returned the F value in
  each year and lost M and _T. Now:
  - every wide format carries `geo_type` right after `country`;
  - a disaggregation dimension with more than one value in the result stays
    an id column (`wide`, `wide_indicators`), so a call with the default
    selections keeps its columns and only the requests that used to merge
    rows gain one;
  - two rows for one cell that are not the same observation (they differ in
    `obs_status`, say) raise `InvalidRequestError` naming the cells, where
    one was kept; the same observation twice (`keep_duplicates=True`) fills
    its cell once, and a row with no value fills none;
  - `wide_indicators` with one indicator pivots to one indicator column; it
    returned the long table with a "designed for multiple indicators"
    warning (GET-F07);
  - an empty result keeps the format's id columns (GET-F05), and so does a
    result with no row left to place: every value missing, or no row with a
    period or a pivot code. That one had no columns at all.
- **`format="wide_dimensions"`**, the spec's name, pivots any dimension of
  the result (`disability_status`, `education_level`, ...), not only the
  five `wide_attributes` allowed; `wide_attributes` stays as a silent alias.
  The id columns are `iso3`, `country`, `geo_type`, `period`, `indicator`,
  the country columns and every other dimension present.
- **An unknown `format`, `wide_dimensions` with no `pivot`, and an attribute
  or a dimension the result lacks in `pivot` raise `InvalidRequestError`.**
  They printed a line and returned the long table. `data_source` is never a
  wide dimension (#476), in the three dataflows where SDMX makes it one too.
- **`utils.pivot_wide` raises `ValueError` on two values for one cell**,
  instead of keeping the first; duplicates count once.
- Tests in `tests/test_wide_shape.py`, including layer L1: the five outputs
  of `spec/fixtures/wide` from its `long.csv`.
- **Shape changes: two sources in one cell split the wide row by source**
  (#476). Where `no_total_served` warns on `data_source` (HIV_AIDS: an AIS
  and a DHS value for one country-year), the wide formats kept one of the
  two; with the rule above they would raise. Now the row group, one row of
  the layout, splits by source: `data_source` becomes an id column right
  after the dimensions, every row of that group carries its source and the
  other groups an empty one. Without such a cell there is no `data_source`
  column. In `wide` a country with a tie becomes one row per survey. The
  warning's hint adds "the wide layout keeps one row per source for these
  country-years". Two rows for one cell with no source on either are still
  an error. `spec/fixtures/wide` gains a `data_source` column and a tie
  (IND_C, Nepal 2016); `scripts/conformance.py` pairs observations by
  `data_source` where both have one. Tests in `tests/test_wide_shape.py` and
  `tests/test_conformance_compare.py`.

- **Several indicators, one served by no dataflow: the others' rows and
  status `partial`** (#467). It raised `SDMXNotFoundError`, and the others'
  rows were lost (R and Stata skipped it without a word). Now a
  `UserWarning` and a warning `indicator_not_served` in `attrs["warnings"]`
  name it, with the dataflows tried, and so does its entry in
  `attrs["failed_indicators"]`, with that status. When
  none has rows, `SDMXNotFoundError` names each one not served
  (`err.not_served`); when every one is served, 0 rows and the last one's
  status. One skipped for a subnational first dataflow has an entry and a
  warning `subnational_required`. `attrs["query_status"]` is set on
  every call, not only with `diagnose` (`ok`, `partial`, the statuses
  found, else `no_data`), and `attrs["failed_indicators"]` whenever one
  of several indicators has no rows; both are attached again after the
  processing (`wide`, `wide_indicators`, `raw`). Dataflows that answer with no rows give `no_data`, not
  `indicator_not_found` with a "Not Found (404)" message. Tests in
  `tests/test_indicator_not_served.py`.

## [3.1.0] - 2026-12-10

### Breaking changes

- **`raw=True` refuses a list of years, `circa`, `latest` and `mrv`** (dev
  #277, decision 5). They were skipped without a word (R applied them), so
  Python and R returned different rows. All three now raise before any
  request (`InvalidRequestError`), naming each option refused. A year or a
  range still applies. Tests in `tests/test_raw_refusals.py`.

- **`latest` and `mrv` keep each series** (dev #274, item 1), as `circa`
  does, in R and Stata too. A series is a country, an indicator and its
  values of every dimension present, the served dataflows' own included
  (`sub_domain`, ...). They grouped by country and indicator only:
  `latest=True` with `sex="ALL"` returned one sex, chosen by row order, and
  `mrv=2` two rows across the sexes, not two years for each. Such calls now
  return more rows; with one value per dimension nothing changes. New
  helpers `_series_key` and `_dataflow_dimensions`; tests in
  `tests/test_series_key.py`; shared conformance cases GET-Q13 to GET-Q15.

### Changed

- **`is_exhaustive` in the dataflow schemas holds only for a complete
  sample** (dev #305), as in R. `summarise_sample_csv()` gains
  `start_period`; a sample cut by rows or by period marks no list
  exhaustive. New `summarise_sample()` also returns the `sample:` block each
  synced schema now carries (`start_period`, `max_rows`, `rows_read`,
  `truncated`, `top_n`). `get_sample_data()` returns
  `{'sample': ..., 'columns': ...}`; it returned the columns alone.
- **Dataflow order: the spec's resolver, as in R and Stata.** An explicit
  `dataflow=` is now tried first (it went second, after the metadata's first
  dataflow); a code without `_` uses the whole code as its prefix (it used the
  first two characters); and with several indicators and no `dataflow=`, each
  indicator walks its own dataflows (the first indicator's was passed in for
  every indicator, so the others tried it second). New
  `unicefdata.resolver.resolve_dataflows()`; checked against
  `tests/fixtures/resolver_sequences.csv` (`tests/test_resolver.py`).
  - An explicit `dataflow=` is upper-cased before it is tried, as in R and
    Stata (`dataflow="cme"` asks for `CME`).

### Metadata

- **The shipped metadata is frozen from vintage 2026-12-10** (D7, #234).
  `unicefdata/metadata/current/` changes only at a release
  (`scripts/freeze_metadata.py`), and `_frozen.yaml` in it names the
  vintage. Compared with the first vintage (2026-12-06), it adds
  `dataflows` as a list for every indicator (#286), the 10 Dec 2026 weekly
  refresh and the 46 regenerated dataflow schemas (#305).
  - The RDM and CRM refreshes (`python -m unicefdata.rdm_client`,
    `crm_client`) no longer copy their stores into the package trees. Their
    mirror copies into root `metadata/current` only.
  - Outside a repository checkout, the CRM store goes to the user cache,
    not into the installed package.
  - `MetadataSync.sync_indicators()` takes `metadata_dir`, the folder whose
    indicator metadata the map is built from. The weekly refresh passes root.
  - In a source checkout, `python -m unicefdata.run_sync` writes root
    `metadata/current` and never the frozen tree:
    `schema_sync.sync_dataflow_schemas()` defaults to it, and
    `refresh_indicator_cache()` writes the registry cache there
    (`UNICEF_DATA_HOME_PY` / `UNICEF_DATA_HOME` still win). Installed, both
    write where they did.

- **Dataflows refreshed from the UNICEF API (2026-12-04): 46, was 70.** New:
  `CME_RISK_FACTORS`, `EDUCATION_FLS_NUMERACY`, `EDUCATION_FLS_SUBNATIONAL`,
  `EDUCATION_LG`, `MG_FLOW`, `UNICEF_REGIONS_CLASSIFICATION`, and the three
  `[DRAFT]` `HAZARD_*` flows (listed upstream, no data yet). Their indicators
  (for example `ED_FLS_NUM_ITEMS`, `ED_LG_READ_GRD_WTD`) now resolve without
  `dataflow=`. Removed: the 31 `CME_SUBNAT_<ISO3>` flows, `COVID` and
  `COVID_CASES`, delisted upstream (subnational child mortality stays in
  `CME_SUBNATIONAL`).
- **Indicator metadata: 821 indicators** (31 new in `CL_UNICEF_INDICATOR`, 6
  draft `HAZARD_*` codes dropped upstream); 62 dataflow lists updated.
  Indicators UNICEF no longer serves (for example `IM_POL3`, `IM_PCV3`,
  `GN_IDX`) are now tier 2; `IM_IPVC` and `IM_PCVC` are new.
- `PT_FGM` has a new dimension, `PROJ_SCENARIO` (defaults to `_T`).
- **Dataflow schemas re-synced (2026-12-05).** All 46 now have
  `primary_measure: OBS_VALUE` (42 had null) and 40 have a
  `primary_measure_summary` again; the sample values follow the rules
  shared with R, and the files match R's apart from `synced_at`.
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
  are not dataflows: each was requested, answered with a 404 and skipped. They
  are removed; the order is otherwise kept and nothing is added. The
  hard-coded sequences used when the file is missing lose them too. New
  `tests/test_fallback_sequences.py` checks that every name in the file, and
  every dataflow in the indicator metadata, has a schema, and that the four
  copies of the file are identical.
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
  tries up to two more. `tests/test_fallback_sequences.py` checks the copies
  against the script.

### Fixed

- **No `DtypeWarning` on large fetches; text columns stay text** (dev #350).
  The SDMX CSV was read with `pd.read_csv` and no `dtype`, so pandas guessed
  each column's type chunk by chunk. `COUNTRY_NOTES`, empty in most rows and
  text in a few, came back as floats and strings mixed, with a
  `DtypeWarning` on large responses (the CME fetches of example 09), and its
  type depended on the size of the response. New `read_sdmx_csv()` reads
  every column as text, then makes `OBS_VALUE` and the bounds numbers, and
  `TIME_PERIOD` a number when every value is one (annual, as before; a
  monthly `2020-06` stays as served in `raw`). Every other column is a
  string, as the spec says (docs/ARCHITECTURE.md, section 5): an attribute
  that looks like a number, such as `UNIT_MULTIPLIER`, is now `"0"`, not
  `0`. Used by the data call and by `get_sdmx()`. Tests in
  `tests/test_csv_dtypes.py`.

- **The data key puts the indicator where the dataflow's schema puts it**
  (#226). `_build_schema_aware_key` put it second, so `EDUCATION_FLS_SUBNATIONAL`
  and `MG_FLOW` (indicator third) answered 404. Each dimension before
  `INDICATOR` now gets an empty position; the key of a `REF_AREA.INDICATOR`
  dataflow is unchanged. `countries=` filters `REF_AREA_ORIG` where there is
  no `REF_AREA` (`MG_FLOW`), in the cleaned and the raw result; in the
  cleaned result `iso3` is that column. (Live, the filter missed it: it
  looked for `REF_AREA_ORIG` after the rename had made it `ref_area_orig`,
  so every country came back.) New
  `tests/test_key_dimension_order.py` checks every shipped schema.

- **`countries=` finds a country's regions in the subnational dataflows**
  (#226). A row is kept when its country column or its `REF_AREA_PARENT`
  holds a requested code (new `_in_countries`, in the cleaned and the raw
  result), so `ED_FLS_NUM_GAP_SEX` for BGD returns Bangladesh's regions, not
  0 rows. The cleaned result compares codes upper-cased, as the raw result,
  R and Stata do.

- **Rebuilding the indicator map emptied the descriptions the RDM sync had
  filled** (dev #261). The RDM sync gives a code with no description its RDM
  definition; `MetadataSync.sync_indicators()` took the empty description
  from the metadata and kept it, so the rebuild in dev #353 emptied 86 of
  them (restored by the RDM sync of 6 Dec 2026). When it carries the RDM
  fields over, an empty description now takes the RDM definition, as in R
  and Stata; a rebuild of the shipped map changes nothing but `synced_at`.
- **`MetadataSync.sync_indicators()` wrote every code under
  `GLOBAL_DATAFLOW` and dropped the RDM fields** (dev #261). It now writes
  each code's primary dataflow (`None` for tier-2 codes) and carries over the
  RDM fields of the existing map, or of the shipped one when the cache has
  none, by the same rules as R and Stata. The file is written one key per
  line, as the RDM sync writes it, so Stata can read it; the header's `rdm_*`
  keys stay within its first lines. If no indicator metadata is found, the
  map is left unchanged.
- **`unicefdata.config.get_indicator_codes()` raised `NameError` on every
  call** (dev #256). It read a source removed in January 2026. It now lists
  the codes in the shipped indicator metadata, and `dataflow=` keeps the codes
  whose metadata lists that dataflow. The `category`, `sdg_goal` and
  `use_shared_config` arguments are gone: the shipped metadata has no category
  or SDG fields. The function is not exported from `unicefdata`; R's
  `get_indicator_codes()` is separate code and is unchanged.
- **`residence="URBAN"`, `"RURAL"` and `"TOTAL"` returned 0 rows** (dev #239).
  The API's residence codes are `U`, `R` and `_T`; the words were passed on
  unchanged, so a call with them returned no rows and a warning that they
  were not in the data. They now mean the codes, in any case, and are mapped
  where the selections are read, so a list may mix words and codes. The same
  words are mapped in Python, R and Stata; selection cases R02 and R03 check
  them on real data.
- **`unicefData()` no longer writes a `metadata/` folder into the working
  directory** (dev #233). The automatic metadata sync defaulted to
  `./metadata/`, so a call from a project folder left a metadata tree there,
  and a call from the repository root could overwrite the shipped metadata.
  `MetadataSync()` and `sync_metadata()` now default to the per-user cache,
  `~/.unicef_data/python/metadata/` (the root the indicator registry already
  uses), or to `UNICEF_METADATA_HOME` when it is set. Nothing in the data call
  reads this cache, so results do not change. To write elsewhere, pass the
  folder: `sync_metadata("metadata")` from the repository root regenerates the
  root tree. `tests/test_cwd_sync.py` makes a mocked `unicefData()` call from an
  empty folder and checks that nothing is created there.
- **An empty result keeps its columns** (dev #237). A call that returned no
  rows gave a DataFrame with no columns, so `df["iso3"]` raised `KeyError` on
  a valid empty answer. The empty long result now has the core columns
  `iso3`, `country`, `period`, `geo_type`, `indicator`, `indicator_name`,
  `value`, `unit`, typed as in a non-empty result, and keeps its attrs
  (`query_status`, `message`). `simplify=True` keeps the same columns as on a
  non-empty result. The dataflow's dimension columns are not known without
  rows and are left out. `raw=True` and the wide formats are unchanged. R
  does the same.
- **Schema sample values now follow the same rules as R.** The sampled
  `values` in the dataflow schemas differed from R's in most files. Two
  causes were Python's: coded columns were read as numbers (`SERIES_YEAR`
  codes such as `20232024` became a range up to 20242025, `SDG_INDICATOR`
  codes a range 371-372), and ties in the top 10 kept first-seen order.
  Columns with a codelist are now always categorical, ties are broken by
  value, the row limit counts CSV records rather than lines, and lists sort
  by codepoint. The rules are in `summarise_sample_csv()`;
  `get_sample_data()` gains `categorical_cols`.
- **Dataflow schemas had `primary_measure: null` in 42 of 46 files.** The
  schema sync took the first `<str:PrimaryMeasure>` in the structure
  response, and observation-level attributes carry one too: a reference
  with no `id`, inside `AttributeRelationship`, ahead of the real one. The
  sync now reads the primary measure from `MeasureList` and falls back to
  `OBS_VALUE`. `dataflow_schema()` and `get_expected_columns()` also treat a
  null value as `OBS_VALUE`, so the files shipped today read correctly; the
  next schema sync rewrites them.
- **`list_indicators(dataflow=...)` returned no indicators.** It filtered on a
  `category` field that the indicator codelist from the API never carries.
  Each indicator is now resolved the way `unicefData()` resolves it
  (`fallback_dataflow_for_indicator`), so `list_indicators(dataflow="CME")`
  lists the CME indicators again. The match ignores case.
- **`list_dataflows()` returned an empty `name` for every dataflow.** The
  name was looked up in the SDMX structure namespace; it is in the common
  namespace, once per language. The English name is now returned, and the
  request sends the package's User-Agent.

### Tests

- **One pytest configuration** (dev #281). `python/pytest.ini` took
  precedence over `[tool.pytest.ini_options]` in `pyproject.toml`, so the
  `network` marker four test files use was unregistered. `pytest.ini` is
  removed; `pyproject.toml` now holds its options and registers `network`
  and `slow` (the unused `integration` is dropped). Its
  `ignore::DeprecationWarning` filter, never in effect, is dropped too, so
  deprecation warnings still show.
- **`test_hardcoded_removal_validation.py` runs and can fail** (dev #286). It
  printed results instead of asserting and was excluded from collection. It
  now asserts that the client loads every code of the shipped metadata (821,
  was a hard-coded 738), that the codes of the removed `COMMON_INDICATORS`
  table take their primary dataflow from the metadata, and that the removed
  `config` names stay removed. The check of `_get_fallback_dataflows`, which
  nothing in the package calls, is dropped.
- The docstrings of `primary_dataflow` and `fallback_dataflow_for_indicator`
  no longer cite a 738-indicator catalogue, an `ED_MAT_L1` override or eight
  load-bearing overrides; the override table is empty.

## [3.0.0] - 2026-12-03

### Breaking changes

An unchanged call can return different rows, or no exception where there was
one. What to change:

- **A selected code that is not served gives an empty frame**, marked
  `attrs["query_status"] = "filtered_to_empty"`; it returned every row. The
  warning lists the values served. Check `df.empty` or the status.
- **`_T` is the default for every dimension where it is served**, also those
  the indicator metadata did not list: CME_MRY0T4 returns residence `_T` only,
  not `_T`, `U` and `R`. For every value pass `"ALL"` to the option
  (`residence="ALL"`), or `raw=True` for a dimension without an option.
- **An age (or any selection) that matches nothing no longer raises
  `SDMXNotFoundError`** after walking every fallback dataflow; it returns the
  empty frame above. Code that caught the exception should test `df.empty`.
- **Defaults where `_T` is not served:** age takes the first of
  `Y0T4 Y0T14 Y0T17 Y15T49 ALLAGE` (the NUTRITION special case is gone);
  disability takes `PD` only when `_T` is not served (it took `PD` whenever
  the metadata gave it no total).
- **An unknown country no longer raises.** `countries=["ZZZ"]` for an
  indicator that is served walked every fallback dataflow and raised
  `SDMXNotFoundError: Indicator 'CME_MRY0T4' not found`. It now returns an
  empty frame marked `attrs["query_status"] = "country_not_found"`, with a
  `UserWarning`, as R and Stata do. An indicator that no dataflow serves
  still raises `SDMXNotFoundError`.
- **`raw=True` applies `countries` and your selections.** It ignored both:
  `countries=["BGD"]` returned every country (67,210 rows for CME_MRY0T4
  instead of 398) and `wealth="Q1"` every quintile. It still applies no
  default (every sex, every quintile), and `sex` counts only if you pass it.
  The same in R and Stata.
- **Exact duplicate rows are dropped, with a warning**; they raised
  `ValueError` unless `ignore_duplicates=True`. `keep_duplicates=True` keeps
  them. `ignore_duplicates` is accepted and no longer needed.
- **Output:** every download prints the indicator and its RDM metadata
  (`nometadata=True` shortens it, `rdm_metadata=False` drops the RDM part),
  and a note when a default left values out, issued as a
  `DefaultsAppliedWarning` (filter it with `warnings`). `quiet=True` prints
  nothing. The INFO log line "Disaggregated data available" is now a DEBUG
  message.
- **A `dataflow=` that does not exist raises `SDMXNotFoundError`**
  ("Not Found (404): Dataflow 'X' does not exist. List the dataflows with
  list_dataflows()."; `exc.dataflow`). It was ignored: the fallback
  dataflows ran and returned another dataflow's data. A dataflow with a
  shipped schema exists; for any other, one request to the dataflow
  endpoint, and only a 404 raises.
- **A malformed `year` or no indicator raises `InvalidRequestError`**, new
  and exported, a subclass of `ValueError` (so `except ValueError` still
  catches it): `year="20x0"` says the forms it takes (`2020`,
  `"2015:2023"`, `"2015,2018,2020"`); `indicator=None` says it must be
  given.
- **Codes not served are a `UserWarning`**, "wealth: Q9 not in the data -
  returning 0 rows; values served: Q1 Q2 ...", as R warns and Stata prints
  it; it was a `logger.warning`. Filter it with `warnings`. A warning made
  an error (`warnings.simplefilter("error")`) is raised to the caller; the
  client caught it as a failed response, logged "Error cleaning dataframe"
  and returned the unfiltered rows.
- **Years with no data: three statuses, three warnings**, the same words in
  R and Stata. A year beyond the data is now `year_beyond_range` (it was
  `year_not_found`), and `nearest_year` is the earlier year on a tie
  (`year="2016,2018"` against 2015, 2017, 2019: 2015, it was 2017):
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
  other years was marked `country_not_found`. Python now fetches again
  without the years and classifies; a year miss found this way still tries
  the fallback dataflows, as after a 404, and a retry that fails (server or
  connection error) raises `SDMXServerError` instead of reporting no data.
- **Several indicators: a warning for each one with no rows.** An
  indicator with no data in the years or for the countries was dropped from
  a result that had other indicators' rows without a word, and when none had
  rows only the last one's reason was given. Each now gets its
  `UserWarning` (the reasons are also in `attrs["missing_notes"]`), as R
  warns and Stata notes for each. Shared cases C15-C19.

- **A failed request raises instead of returning an empty frame.** After the
  retries, a 429 (rate limit) or a 5xx raises `SDMXServerError`
  (`SDMXUnavailableError` for 503), and a lost connection raises
  `SDMXServerError`. Before, `unicefData()` returned an empty frame with no
  `query_status`, which could not be told from a valid empty result. Code
  that tested `df.empty` for a failure should catch `SDMXError`. R raises
  an error and Stata ends with the failure's code, as before. #207.
- **`describe_indicator()` prints the record** (name, definition, sector,
  SDG target, custodian, sources, rationale, concepts, limitations,
  computation method), as R's `unicefDescribe()` and Stata's
  `unicefdata describe` do, and still returns the dict. The tip printed
  after a download points to it, and it printed nothing. `verbose=False`
  keeps it silent. #210.

### Added

- **`attrs['retrieved_at']`** on every `unicefData()` result: the UTC time the
  data came back (`2026-12-02T21:48:13Z`), tidy or raw, kept through the
  post-production steps, so a caller can cite when the values were extracted.
  R carries the same as `attr(x, "retrieved_at")`; Stata already stamps a
  dataset with `char _dta[unicefdata_timestamp]`, in the local clock.
- **The user is told when a default drops values.** A note names each
  dimension a default narrowed, the default kept, the other values served
  (sorted) and how to select them, the same note as R and Stata. It is a
  `DefaultsAppliedWarning` (a `UserWarning`), so it can be filtered:

  ```
  Note: CME_MRY0T4 - defaults applied; other values are available:
    sex: _T (default); also F M
    wealth: _T (default); also Q1 Q2 Q3 Q4 Q5
    Select them with the option, e.g. sex="F", or "ALL" for every value.
  ```

  It replaces a `logger.info` "Disaggregated data available" message, shown
  among many other INFO lines and listing only some dimensions.
- **`quiet=True`** prints nothing (the dataflow line, the metadata display,
  the defaults note); warnings about the request itself (a code not served,
  duplicates dropped, a country with no data) still reach the caller. R has
  `quiet = TRUE`; in Stata, prefix the command with `quietly`.
- **`keep_duplicates=True`** keeps exact duplicate rows, which are dropped by
  default.
- **`attrs["query_status"] = "country_not_found"`** on an empty frame when
  the indicator is served but not for the requested countries, with the same
  status in R (`attr(x, "query_status")`) and Stata (`r(query_status)`).
- **The indicator's metadata is displayed after a download, as in Stata and
  R.** A header (indicator, the dataflow that served the data, name,
  description, observations, `info()` for the full metadata), then the RDM
  reference metadata (definition, sector, SDG target, custodian, sources, and
  the first paragraph of why it matters, concepts, computation method and
  limitations), `describe_indicator()` and the RDM record's URL. New options:
  `nometadata=True` prints only the indicator, dataflow and observations;
  `fullmetadata=True` prints every paragraph; `rdm_metadata=False` also drops
  the RDM part. The frame carries `attrs["dataflows"]`, the dataflows that
  served it. Before, `attrs["rdm_metadata"]` held the record and nothing was
  shown. `tests/test_download_summary.py`.
- **Country codes are checked against the shipped country list**
  (`_unicefdata_countries.yaml`, the warehouse's CL_COUNTRY codelist) and
  region list (`_unicefdata_regions.yaml`, CL_WORLD_REGIONS). A code
  neither has is still requested - the warehouse adds codes between
  syncs - and a `UserWarning` names it. When none of the requested codes is
  known and nothing comes back, `attrs["query_status"]` is
  `"country_unknown"` instead of `"country_not_found"`. R and Stata do the
  same. `UNICEFSDMXClient.unknown_area_codes()` gives the check.

### Changed

- **One selection rule for every disaggregation**, the same in R and Stata.
  `sex`, `age`, `wealth`/`wealth_quintile`, `residence`, `maternal_edu`,
  `education_level` and `disability`/`disability_status` take one code,
  several (a list, or one string split on `+`, spaces or commas; any case) or
  `"ALL"`. Codes not served are dropped with a warning listing the values
  served; if none is served the result is empty (it returned every row); `"_T"`
  where there is no total keeps everything; a dimension the data lacks is
  ignored with a warning. Only `sex` and `age` took a list before:
  `wealth_quintile="Q1+Q5"` matched nothing and returned all quintiles.
- **The default is `_T` wherever it is served, the same in R and Stata.** A
  dimension the indicator metadata did not list in
  `disaggregations_with_totals` kept every value even when `_T` was served
  (CME_MRY0T4 returned residence `_T`, `U` and `R`). Where `_T` is not served,
  age takes the first of `Y0T4 Y0T14 Y0T17 Y15T49 ALLAGE` (this replaces the
  NUTRITION special case), disability `PD`, and any other dimension keeps
  every value. Disability fell back to `PD` only when the metadata gave it no
  total.

### Fixed

- **The `country_not_found` message pointed at `list_countries()`**, which
  does not exist; it now says "ISO3, or an aggregate code
  (list_aggregates())".
- **Dimensions with a total default to it, whatever their name.** Only sex,
  age, wealth, residence, maternal education, education level, ethnic group
  and disability were collapsed to `_T`; any other dimension the metadata
  lists with a total (`SCH_TYPE` and `HCF_TYPE` in the WASH dataflows, ...)
  was neither filtered nor kept, so `WASH_SCHOOLS` returned primary, secondary
  and all schools as three unlabelled rows per year. Where the values
  coincided that raised "Found N exact duplicate rows" (52 rows for
  `WS_SCH_W-I` in North America); elsewhere it gave several values for one
  year. Such dimensions now default to `_T`, and the default light column set
  keeps any dimension that still varies.
- **An automatic indicator-registry refresh no longer rewrites the installed
  package.** The bundled `unicef_indicators_metadata.yaml` is older than 30
  days soon after a release, so the first data call refreshed it from the API
  and wrote it back into `unicefdata/metadata/current/` (site-packages, or a
  source checkout). Automatic refreshes now write the per-user cache
  (`~/.unicef_data/python/metadata/current/`, or `UNICEF_DATA_HOME[_PY]`), and
  loading takes the newest copy; `refresh_indicator_cache()` / `run_sync.py`
  still update the bundled file.
- **An empty result from a selection is not "indicator not found".** It is
  marked `attrs["query_status"] = "filtered_to_empty"`, and the dataflow
  cascade returns it instead of walking every fallback dataflow to an
  `SDMXNotFoundError`. The same for a country with no data
  (`country_not_found`).
- **`raw=True` ignored `countries` and the selections**, returning every
  country; see Breaking changes.
- **`format="wide_attributes"` returned 0 rows** for any indicator without
  age, residence or maternal education (CME_MRY0T4): those all-missing
  columns sat in the pivot index and pandas dropped every row. Index columns
  with no value leave the index, and partly missing values are kept, in every
  wide format.
- **Years with no data in the first dataflow: the fallbacks are still
  tried.** After a 404 with years, the retry without them returned the first
  dataflow's empty result even when a later dataflow (GLOBAL_DATAFLOW) had
  the years. The empty result, marked `year_not_found`, now comes back only
  if no dataflow has them; R does the same. Test
  `test_default_404_with_year_tries_fallback_with_the_years`.

- **`circa` finds the nearest year when the year itself has no data.** The
  request asked the API for that year alone: it answered 404 and the result
  was 0 rows marked `year_not_found`, naming the nearest year without
  returning it (`year=2016, circa=True` for NT_ANT_HAZ_NE2 in BGD). Every
  year is now requested, as in Stata. The nearest year is chosen per series
  (country and dimension values: with `sex="ALL"`, F, M and _T each), not
  one row per country and indicator; a tie goes to the earlier year.
  `circa=True` with no year raises `InvalidRequestError`; it was ignored.
  Tests: `tests/test_circa.py` (offline), shared cases Y01-Y08.

- `tests/test_failed_requests.py` (9 tests, mocked HTTP): 429, 500, 502 and
  a lost connection raise `SDMXServerError`, 503 `SDMXUnavailableError`, a
  404 is still `SDMXNotFoundError`; `describe_indicator()` prints, and
  `verbose=False` does not. #207, #210.
- **Importing the package no longer configures logging.**
  `logging.basicConfig(level=logging.INFO)` ran at import in `unicefdata.py`
  and `sdmx_client.py`. It set up the caller's root logger and printed every
  progress line ("Requesting SDMX CSV: ...") to stderr, and `quiet=True`
  could not silence it. Warnings and errors still reach stderr;
  `logging.basicConfig(level=logging.INFO)` in the caller shows the progress
  lines again.
- **A selection on a dimension the indicator lacks is a `UserWarning`**
  ("CME_MRY0T4 has no residence dimension; the selection U is ignored"), as
  in R (`warning()`) and Stata (a note). It was a log line, so callers that
  filter or catch warnings never saw it. Test
  `test_dimension_the_data_lacks_is_ignored_with_a_warning`.
- `docs/QUERY_STATUS_CODES.md`: `partial` is set only with `diagnose=True`.

### Tests

- `tests/test_selection_parity.py` (38 tests): the shared selection rule, the
  defaults and `wide_attributes`; `test_first_class_dims` and
  `test_age_parameter` updated for fail-closed selections, the cascade and
  the `_T` default. `tests/test_selection_cases.py` runs the 50 live cases in
  `tests/fixtures/selection_cases.txt` that R and Stata run too, the
  error and edge paths included (statuses, errors, warnings, columns,
  `raw`); `python scripts/parity.py` runs them in the three languages.
- `tests/test_cli_alignment.py` (12 tests, mocked HTTP): an unknown indicator
  raises, an unknown country gives `country_not_found`, `raw=True` keeps the
  countries and the selections made, duplicates are dropped (or kept), the
  defaults note is a `DefaultsAppliedWarning` and `quiet=True` prints
  nothing. R: `test-cli-alignment.R`; Stata: QA DL-19 and DL-20.

## [2.11.0] - not released on its own (ships in 3.0.0)

### Added

- **`crm_client`** - sync-time pull of country-to-aggregate memberships from
  UNICEF DAPM's Country-and-Region-Metadata ETL into the shipped
  `_unicefdata_country_aggregates.yaml` (`python -m unicefdata.crm_client
  [--source auto|db|solr|csv] [--report]`, exported as
  `sync_country_aggregates()`). Sources: the ETL's weekly database artifact
  (needs a GitHub token) or its Solr index (read credentials from
  `CRM_SOLR_USER`/`CRM_SOLR_PASSWORD` or `~/.crmeta.env`, never stored in
  the package); `--report` prints how
  the store differs from the embedded tables. Roots are dropped, nesting is
  inferred into `parent`, blank-ISO3 rows are skipped, and the store is
  mirrored into the R, Stata and repo-root trees.
- **`aggregates` module** - offline query surface: `list_aggregates(agency=,
  agg_type=)`, `aggregate_members(code)`, `country_aggregates(iso3=, agency=,
  agg_type=, code=)`, plus the ISO3 -> label maps behind `add_metadata`.
- **New `add_metadata` keys**: `reporting_region`, `programme_region`,
  `wb_region`, `who_region`, `sids`, `ldc`, `lldc`. Every classification key
  also adds its `_code` companion column (`region_code`, `income_group_code`, ...).

### Changed

- **`add_metadata` country columns are data-driven.** `region` (UNICEF
  reporting region, top level), `income_group` (current World Bank
  classification) and `continent` come from the store, falling back to the
  embedded tables only for codes it lacks. The 12 Caribbean small states no
  longer map to `NaN`; Djibouti and Sudan move to Sub-Saharan Africa; 22
  countries change income group. Aggregate rows are `NA` in every country-level
  column.
- **`countries=` accepts aggregate codes** (`UNICEF_SSA`, `WB_LMI`,
  `AUREC_AMU`, ...) - the warehouse publishes regional values under those
  REF_AREAs and R/Stata already passed them through. Unknown codes still raise
  `SDMXBadRequestError`.
- **`geo_type` tags every served aggregate**: codes from the store are unioned
  with CL_WORLD_REGIONS and any non-3-letter REF_AREA counts as an aggregate
  (previously 22 of 69 aggregate rows on a 2023 CME pull were tagged 0).
- `clear_cache()` also resets the aggregates store; `test_package_completeness`
  requires the store in the wheel.

### Fixed

- **Aggregate codes with lower-case letters.** `countries=` upper-cased every
  code, so `UNSDG_OCEANIAexAUSNZL` and `UNSDG_SOUTHEASTERNASIAexAUSNZL` raised
  `SDMXBadRequestError` ("Invalid country code"). Codes are now matched
  case-insensitively and sent in the codelist's own spelling; a code in no
  shipped list is still upper-cased. Found on 2 Dec 2026 by fetching the MCP
  benchmark's 100 region and grouping questions through all three clients.

### Examples

- `examples/07_country_aggregates.py`: members, a country's memberships,
  the reporting regions with `parent`, label + `_code` columns, published
  regional value vs. unweighted country mean (matches R `08_country_aggregates.R`
  and Stata `example13`).

### Tests

- `tests/test_country_aggregates.py` (18 tests): store shape, cross-tree byte
  parity, hierarchy rules on a synthetic export, query surface, enrichment
  maps, client validation, loader edge cases;
  `test_client_keeps_the_codelist_spelling_of_mixed_case_codes`.

## [2.10.0] - 2026-09-02

### Added

- **Canonical disaggregation grammar.** `unicefData()` and `fetch_indicator()`
  accept `maternal_edu` (the MATERNAL_EDU_LVL dimension - previously not
  filterable first-class and distinct from `education_level`), plus `wealth`
  and `disability` as the canonical short spellings; `wealth_quintile` and
  `disability_status` remain as aliases. Passing an alias and its canonical
  kwarg with conflicting values raises `ValueError` instead of silently
  picking one. The grammar is pinned cross-language by
  `tests/fixtures/canonical_dims.yaml`.
- **`sync_rdm_metadata` is exported at package top level**, completing the
  documented Metadata Sync surface from Python.
- **Package-completeness gate.** `tests/test_package_completeness.py` asserts
  the built wheel ships all 13 metadata stores, the dataflow schemas, the sync
  history and a populated RDM registry; CI builds the wheel, installs it clean
  and runs the gate against the installed package (`wheel-gate`), so an
  incomplete artifact fails the build instead of shipping.

### Fixed

- **Zero-matched RDM enrichment no longer reads as success.**
  `sync_rdm_metadata` raises `RuntimeError` when strict and returns `None`
  under `fail_soft=True`; previously a run that matched nothing printed a
  success summary.
- **`run_sync` exits non-zero when a step fails** (including a failed or
  skipped RDM enrichment), so schedulers see the failure.

- **#93 — the dual-cache override table is retired.** `KNOWN_CORRECT_DATAFLOWS`
  held 22 indicator→dataflow overrides compensating for metadata that named a
  dataflow the data was not in. The issue proposed dropping them as redundant;
  measured against the live API, 14 were, 7 were load-bearing (the override's
  dataflow returned 1.5–2.2× more rows), and 1 was unresolvable either way.
  Dropping them wholesale would have silently narrowed seven education
  indicators.

  Fixed at the source instead: `EDUCATION_UIS_SDG` is now primary for the six
  `ED_*` math/reading codes where it measurably carries more data, so the
  overrides are redundant in fact. The table remains as an empty dict — the name
  and the lookup still work for downstream importers, and the escape hatch stays
  for the next disagreement.

  `PT_F_15-49_FGM_TND` returns 404 in `PT_FGM`, `GLOBAL_DATAFLOW` and `PT` alike,
  while its sibling returns 518 rows; it is tier 2 now and carries no dataflows,
  per decision #A1.

  `ED_ANAR_L02`'s resolution is deliberately unchanged. It measures 793 rows from
  `EDUCATION` against 536 from `EDUCATION_UIS_SDG` and its sibling sits on
  `EDUCATION`, but Stata resolves it to `EDUCATION_UIS_SDG` independently and the
  dims parity fixture binds all three languages to one answer. Switching a data
  source is not a refactor; flagged for its own change.

## [2.9.0] - 2026-08-17

### Changed

- **Keyword-only disaggregation arguments.** Everything after `sex` on
  `unicefData()` and after `sex_disaggregation` on `fetch_indicator()` is now
  keyword-only. The new `age` parameter sits between `sex` and the existing
  disaggregation kwargs, so a positional call could otherwise have bound
  e.g. `wealth_quintile="Q1"` to `age=` and returned the wrong data with no
  error. A `TypeError` is the better failure mode. Named arguments — the
  documented usage everywhere — are unaffected.

Indicator reference metadata is now part of the library. `get_indicator_card(code)`
assembles everything the package knows about one indicator — identity, definition,
numerator/denominator, method of computation, unit, sector and domain, SDG target,
custodian, data sources, tags, related indicators, the dataflows that serve it and
the dimensions you can disaggregate by — into a single dict, built entirely from
the shipped metadata, so it costs no network call. `info(code)` prints that card at
your terminal's width, `full=True` adds the long-form narrative, and
`card_export(card, path)` writes it to YAML or JSON (the extension picks the
format, `format=` overrides it) as a byte-reproducible document. Discovery
gained reference-metadata filters — `search_indicators(query=, sdg=, sector=,
custodian=, tag=, flags=, type=)`, composable — over the same 738-indicator card
store the R and Stata packages search, so the three languages return identical
cards, dimension lists and result sets.

### Added

- **`diagnose=True` now classifies a non-contiguous `year` list.** A miss on
  `year=[2016, 2018]` used to fall through with no diagnostics at all, because
  the year-list filter runs client-side, after the classifier that only ever saw
  a `start_year`/`end_year` range. The classification logic is factored into
  `_classify_year_miss()` and reused for both shapes, and under
  `diagnose=True` a year list is fetched unfiltered so the evidence survives:
  the empty frame carries `query_status` (`year_not_found` vs
  `year_beyond_range`), `available_years` (what the country actually has),
  `query_year` (the requested list) and a `nearest_year` chosen by smallest
  total distance to the requested years. R classifies the same case the same
  way. See `docs/QUERY_STATUS_CODES.md`.

- **`info()` never dead-ends (pass 3d).** A code known to *either* upstream
  source now renders a card that states which half is missing, instead of the
  package raising on a link it drew itself. Three-way contract: in the registry
  with no RDM record -> the SDMX card + "No RDM reference metadata for this
  indicator"; in RDM only (`identity.has_sdmx is False`) -> what RDM knows +
  "No SDMX data available … reference metadata only", and no fetch hint; in
  neither -> `found: False` and the search hint, as before. The shipped bug this
  fixes: `describe` rendered `SP_QLTY_MNHC` / `SP_POLIO_TRANS` as clickable
  related indicators and looking one up failed.
- **Reference-only metadata store.** The sync now also fetches RDM records for
  every code named in any `related_indicators` list but absent from the SDMX
  registry — 107 records, all unpublished in RDM and reachable only on the code
  route — and ships them as `_unicefdata_rdm_reference_only.yaml`, flagged
  `has_sdmx: false`. All 178 distinct related codes now resolve offline (0 dead
  links, down from 107). Search keeps the registry as its universe, so these
  codes are excluded from results by default.
- **`search_indicators(dataflow=)`** — filter on dataflow **membership** (an
  indicator belongs to several: `CME_MRY0T4` is in `CME` *and*
  `GLOBAL_DATAFLOW`), exact on the id and case-insensitive, AND-composing with
  every other filter. Distinct from `category=`, which is the one
  organisational label the package assigns a code.
- **`rdm_record(code, saving=)`** — export path A, the **raw** RDM record, live
  and verbatim. JSON is written byte-for-byte as the API served it; YAML is
  converted locally with single-line scalars so Stata's Mata reader can consume
  it. Distinct from `describe_indicator(code, save=)`, which is path B: the
  offline, normalised, vintage-stamped card. Both paths are documented side by
  side in the README.
- **SDG digit levels documented and tested** — `sdg="3"` (goal), `sdg="3.2"`
  (target), `sdg="3.2.1"` (indicator) and lettered targets (`"2.2.2a"`), with
  the target-boundary rule that keeps `sdg="1"` out of `16.2.1`.


- **`info(..., width=)` / `format_indicator_card(..., width=)`** — the card is
  rendered at the **terminal's own width** (`shutil.get_terminal_size`, clamped
  to 40...255, falling back to 78 when there is no terminal), exactly as the
  Stata card tracks `c(linesize)`; pass `width=` to fix it. Every rule and every
  wrapped line follows, and **no rendered line ever exceeds the width** — proven
  at 79 / 110 / 160 for the tiered and the `full=True` card.

- **`age=` on `unicefData()`** — a first-class age filter alongside `sex=` and
  the other disaggregation keywords. Accepts an SDMX AGE code (`'Y0T14'`,
  `'Y15T19'`), a list of codes, or the literal `'all'`, which skips the
  `_clean_dataframe` auto-collapse and returns every AGE row (the Stata
  `wide(age)` equivalent). When `pivot` includes `'age'` and no explicit `age`
  is given, the parameter is auto-promoted to `'all'` so the downstream pivot
  has multiple AGE rows to widen. Threaded through the fetch chain by a
  backwards-compatible `age_filter=` keyword on
  `UNICEFSDMXClient.fetch_indicator()` and `_clean_dataframe()`.
  Two caveats. `format='wide_attributes', pivot='age'` still materialises an
  empty frame for indicators whose other disaggregation dimensions
  (`wealth_quintile`, `residence`, `maternal_edu_lvl`) are NaN on every row,
  because `_apply_format`'s `pivot_table()` adds those dims to the index and
  drops the NaN-keyed rows — pre-existing and independent of this work. And an
  `age=` band present in no returned row empties the frame client-side, which
  the dataflow cascade currently reads as "wrong dataflow": it walks every
  fallback and raises `SDMXNotFoundError` naming the indicator, rather than
  reporting the unmatched age. Pass `fallback_dataflows=False` for the plain
  empty frame; distinguishing "filtered to empty" from "no data" is a follow-up.

### Fixed

- **Case-insensitive lookup missed every mixed-case code.** `_resolve_code()`
  tried the code, then its upper-cased form — which cannot resolve
  `TRGT_2030_PV_CHLD_AllPOP_NATPOVL`, the one mixed-case key in the shipped
  store, so `get_indicator_card("trgt_2030_pv_chld_allpop_natpovl")` reported
  `found=False` while the docstring promised a case-insensitive lookup.
  Resolution now goes through a memoized case-folded index (`_code_index()`,
  dropped by `clear_cache()`) over the shipped stores and returns the **stored**
  spelling, so every code Python hands back is the string R and Stata hand back.
  Asserted over the whole registry, not a sample.
- **A whitespace-only filter matched everything.** `search_indicators(sector="   ")`
  is truthy, normalised to an empty needle, and `"" in anything` is `True`, so
  the whole store came back (R agreed, Stata returned 552 — three languages,
  three answers). The locked rule now holds uniformly for `type`, `sdg`,
  `flags`, `sector`, `custodian`, `tag` and `dataflow`: a **supplied** filter
  that normalises to nothing matches **zero** rows, and only an absent value
  (`None`, `""`, `[]`, a list of empty strings) is "no filter". An empty element
  never disarms a list filter either — `flags=["", "sowc"]` filters on `sowc`
  (it returned the whole store in R). New helper
  `unicefdata.indicator_card.filter_supplied()` holds the shared rule.
- **Exporting an unknown code wrote a `found: false` document.** `card_export()`,
  `card_to_yaml()`, `card_to_json()` and `describe_indicator(code, save=)` now
  raise `KeyError` and write nothing, matching R (`stop()`) and Stata
  (`r(111)`): a `found: false` file is not a card, and downstream readers
  treated it as one. `get_indicator_card()` and `describe_indicator()` without
  `save=` still never raise.
- **The `Links` row no longer prints raw URLs.** A printed API query is 102
  characters and overran the card rule at every width (the defect layout v2
  removed from the Stata card). The row now carries the same labelled
  affordances the Stata card shows — `methodology & limitations · RDM record ·
  API query` — and `full=True` lists the URLs underneath, one per line on the
  card gutter, hard-wrapped so they cannot overrun.
- **The gutter is column 15, not 16.** Values and narrative bodies were padded
  by 15 (a 0-based indent applied to a 15-column constant), one column right of
  Stata's `{p2colset 2 15 15 2}`. All three languages now share one visual
  column, asserted in each suite.
- **`dims[]` is identical in Python, R and Stata.** One source — the shared
  `_unicefdata_dataflow_metadata.yaml`, now shipped in the Python and R metadata
  trees as well (it was Stata-only, so the three languages read two different
  stores and disagreed: `MNCH_ANC4.AGE` had 7 values here and 8 in Stata) — one
  filtering rule (routing dims dropped; restricted to the dimensions the
  indicator records, all of them when it records none), one order (dimension ids
  sorted) and one cap: a dimension carrying more than `CARD_MAX_CODES` (500)
  values is a data universe rather than a codelist (`MNCH.DATA_SOURCE` has
  2,878), so its `codes` are omitted in every language rather than truncated in
  one. A 27-indicator / 14-dataflow parity fixture
  (`stata/qa/fixtures/card_dims_parity.yaml`, regenerated by
  `python/scripts/build_dims_parity_fixture.py`) is asserted by the Python, R
  and Stata suites.
- **Five non-English labels** had leaked into the shipped Python
  `_unicefdata_codelists.yaml` (`RESIDENCE` U/R in Spanish, three
  `UNIT_MEASURE` labels in Arabic), so `codelist_value_label()` returned
  "Urbana" where R and Stata returned "Urban area" — and where the function's
  own documented example says "Urban area".


- **`get_indicator_card(code)` — one indicator card, many renderers**
  (new module `unicefdata/indicator_card.py`). Assembles everything the package
  knows about an indicator, offline, from the shipped YAMLs
  (`_unicefdata_indicators.yaml` + `_unicefdata_indicator_details.yaml` +
  `_unicefdata_indicators_metadata.yaml` + the per-dataflow schema store) into
  one dict with a fixed section/key set that the R and Stata implementations
  mirror field-for-field:
  `identity` (`code`, `name`, `category`, `dataflows`, `found`, `has_rdm`,
  `has_details`), `reference` (`definition`, `numerator`, `denominator`,
  `additional_details`, `aggregation_method`, `aggregation_population`),
  `long_form` (`rationale`, `concepts`, `computation_method`, `limitations`,
  `sdg_progress_methodology`, paragraphs preserved as `"\n\n"`), `taxonomy`
  (`sector`, `domain`, `subdomain`, `indicator_type`, `custodian`,
  `co_custodians`, `data_sources`, `tags` — the last three as lists),
  `classification` (`sdg_target`, `sp_indicator` + the six boolean flags),
  `related` (`{code, name}` pairs), `dims` (`{dimension, codes, names}`),
  `links` (`urn`, `api_query`, `rdm_record`) and `provenance` (`rdm_id`,
  `rdm_published`, `metadata_vintage`, `source`, `retrieved`, `citation`).
  Keys with no value are omitted; `code` and `found` are always present;
  unknown codes return `{'code', 'found': False, 'message'}` and the accessor
  never raises. Lookup is whitespace-tolerant and case-insensitive.
  (`internal/RDM_INTEGRATION_ROADMAP.md`, pass ③.)

- **`info(code, full=False, quiet=False)`** — prints the indicator card as text
  (78-column wrapping) and returns the card dict. Section order and labels
  mirror the Stata `unicefdata, info()` card, **layout v2**: header
  `CODE — Name` with the SDG target right-aligned (a name too long for the line
  wraps to a second line at the gutter instead of truncating), then the facts
  block — `Definition`, `Sector` (type and source on the same line), `Flags`,
  `Dataflow`, `Disaggreg.`, `Related (N)` (first four distinct codes then
  `+K more`) and `Links` — and only then an `Indicator details` section with
  `Why it matters`, `Concepts`, `Computation method` and `Limitations`.
  One gutter throughout: labels at column 2, values *and* narrative bodies at
  column 15. Long sections are tiered to their first paragraph and annotated
  `(paragraph 1 of N)` when `N > 1`; the option is named once in the section
  header (`full text: full=True`), never per section. The `Indicator details`
  block is omitted whole — header, rule and all — for the 661 of 738 indicators
  with no long-form record (only 77 registry codes carry any of the four
  narrative sections in the shipped details store). `full=True` prints every paragraph (and drops the
  annotations), `quiet=True` returns the card without printing.
  `format_indicator_card(card, full=...)` returns the same text as a string for
  callers that want to render it elsewhere.
  (`internal/RDM_INTEGRATION_ROADMAP.md`, pass ③b.)

- **Card export to YAML** — `describe_indicator(code, save="file.yaml")` and
  `card_to_yaml(card, path, generated_at=None)` write the full card as a
  standalone single-indicator YAML: a top-level `_metadata` provenance block
  (`generated_by` = `"unicefData python <version>"`, `content_type` =
  `"indicator_card"`, `code`, `metadata_vintage`, `rdm_record`, `api_query`,
  plus `generated_at` only when explicitly supplied — never auto-filled, so
  exports stay byte-reproducible) followed by the card sections. Long-form
  values keep real paragraphs (literal block scalars) and the file round-trips
  through `yaml.safe_load`.

- **Card-store search filters on `search_indicators()`** — free text now
  matches `code`, `name`, `definition`, `rationale`, `concepts`,
  `computation_method`, `limitations` and `tags` (restrict with `fields=`),
  and new filters `type=`, `sdg=` (prefix match on a target boundary:
  `sdg="3.2"` → `3.2.1` + `3.2.2`; `sdg="1"` is Goal 1 only, never `16.2.1`),
  `flags=` (list, OR within, `is_` prefix optional), `sector=`,
  `custodian=` and `tag=` AND-compose on top of the existing `query`/`category`.
  All matching is case-insensitive. The function still prints its table (the
  last column becomes `MATCH`, naming the field a free-text hit came from) and
  now **also returns a `DataFrame`** with `code`, `name`, `sector`,
  `indicator_type`, `sdg_target`, `match`; `quiet=True` suppresses printing.
  The **signature** is backward compatible — every existing argument keeps its
  meaning and the printed table keeps its shape — but the **result set is
  not**: the searched universe changed with it, see the BREAKING note under
  *Changed*. (Search spec, pass ③.)

- **RDM metadata enrichment in the sync pipeline** (`rdm_client.py`) — new
  step 3 of `run_sync.py` pulls indicator reference metadata from the UNICEF
  RDM API (https://rdmapi.unicef.org) and merges it into
  `_unicefdata_indicators.yaml`: definitions, numerator/denominator,
  aggregation method/population, sector/domain/subdomain (resolved to names),
  indicator type, custodians, data sources, tags, `is_sdg`/`is_sowc`/
  `is_covid`/`is_emergency` flags, and related indicators. Long-form texts
  (rationale, concepts, limitations, computation method, SDG progress
  methodology) go to a sibling `_unicefdata_indicator_details.yaml` loaded on
  demand. Joined on `helixCode` (then `code`); the SDMX codelist stays
  authoritative — RDM only fills empty fields (`description`) and adds new
  RDM-owned keys. Fail-soft: an RDM outage keeps previous values and never
  aborts the SDMX sync. Raw responses cached under `metadata/.rdm_cache/`
  (gitignored) so re-syncs are cheap; runs standalone via
  `python -m unicefdata.rdm_client`. See `docs/RDM_INTEGRATION_PLAN.md`
  (Phase 1) and `docs/RDM_API_REFERENCE.md`.

- **RDM enrichment surfaced in `unicefData()` via `add_metadata=`** — new
  options `definition`, `sector`, `domain`, `custodian`, `data_sources`, and
  `sdg` (boolean `is_sdg` column), resolved offline from the RDM-enriched
  indicator registry; `add_metadata="rdm"` (bare string or list entry) is a
  convenience group for the five string options. Indicators without an RDM
  record get `NaN` — never an error. (`docs/RDM_INTEGRATION_PLAN.md` Phase 2,
  Python surface.)

- **RDM reference metadata attached by default: `rdm_metadata: bool = True` on
  `unicefData()`** — every successful (non-empty) fetch now sets
  `df.attrs['rdm_metadata']`: a dict keyed by queried indicator code, each
  entry carrying whichever of `definition`, `sector`, `domain`, `custodian`,
  `data_sources`, `sdg_target`, and `is_sdg` the shipped RDM registry has for
  that code. Codes without an RDM record and absent fields are simply omitted
  — never an error; empty results skip the attrs. `rdm_metadata=False`
  disables. Metadata COLUMNS remain opt-in via `add_metadata` (unchanged).
  Caveat: pandas `attrs` are experimental and may not survive all DataFrame
  operations (e.g. `concat`/`merge`); `describe_indicator()` re-derives the
  record. (`docs/RDM_INTEGRATION_PLAN.md` decision #3 — display/attrs
  enrichment on by default across the three languages.)

- **`df.attrs['rdm_metadata']` extended with classifications and long-form
  texts** — each entry now also carries (when available) `sp_indicator`,
  `is_countdown2030`, and `is_unicef_custodian`, plus the long-form
  `rationale`, `concepts`, `computation_method`, and `limitations` sourced
  lazily from the details registry (`_unicefdata_indicator_details.yaml`).
  Long-form values keep their `"\n\n"` paragraph separators (see the
  paragraph-preservation entry under Changed).
  (`internal/RDM_INTEGRATION_ROADMAP.md`, pass 2.)

- **Shipped RDM vocabulary YAML (`_unicefdata_rdm_vocabulary.yaml`)** — the
  RDM enrichment step now also emits the machine-readable data dictionary of
  `docs/RDM_API_REFERENCE.md` §5: the 8-entry classification catalog keyed by
  enrichment key (`sdg_target`, `sp_indicator`, `is_sdg`, `is_sowc`,
  `is_covid`, `is_emergency`, `is_countdown2030`, `is_unicef_custodian`),
  observed indicator-type counts, the sector→domain→subdomain taxonomy,
  custodians, data sources, collection processes, year-assignment methods,
  tags resolved to indicator helix codes, and the observed SDG-target list —
  vintage-stamped, single-line scalars, mirrored to the Python/R/Stata
  metadata trees like its sibling YAMLs, and referenced from the sync report
  (`vocabulary_file`) and the `sync_rdm_metadata()` summary (`vocabulary`).
  Intended for search validation / "did you mean", card labels, and factsheet
  chips. (`internal/RDM_INTEGRATION_ROADMAP.md`, pass 2.)

- **`describe_indicator(code)`** — full indicator reference record, offline:
  the short registry record merged with the long-form RDM texts (full
  definition, rationale, concepts, limitations, computation method, SDG
  progress methodology) lazily loaded from
  `_unicefdata_indicator_details.yaml` and cached. Codes without an RDM
  record return a dict with a human-readable `message` key instead of
  raising. Caches reset by `clear_cache()` (new `rdm_enrichment` entry).

- **`fallback_dataflows: bool = True` kwarg on `unicefData()`** — opt out of the
  metadata + prefix-based fallback dataflow walk. With `fallback_dataflows=False`,
  only the explicit/resolved dataflow is tried (no 5-7 request cascade), giving
  high-throughput callers who already know the dataflow an escape hatch from the
  latency + log-noise the walk causes under burst load (#91). Default `True`
  preserves existing behavior.

### Changed

- **`describe_indicator()` now delegates to the indicator card** — the card is
  the single assembled source and `describe_indicator()` is a stable flat view
  over it (documented key-by-key on
  `unicefdata.indicator_card.card_to_describe`). Its return shape is unchanged:
  registry record + long-form details, `code` authoritative, `message` for
  unknown codes and codes without an RDM record. New optional `save=` /
  `generated_at=` arguments export the full card as YAML.

- **`search_indicators()` is offline-first** — it no longer refreshes a stale
  SDMX codelist cache from the network (which also rewrote the shipped
  `unicef_indicators_metadata.yaml` / `unicef_language_coverage.yaml` as a side
  effect). It reads the in-memory cache when loaded, else the on-disk cache
  directly, and only falls back to the fetching loader when no metadata is
  available at all.

- **BREAKING — `search_indicators()` searches the card store, not the SDMX
  codelist.** The searched universe shrank from the 792-code SDMX codelist
  cache to the 738-code RDM-enriched registry — the same file R and Stata
  search, so the three languages now return identical result sets. **Existing
  queries can return fewer rows, and some return none at all**: the 54 codes
  the codelist carries and the registry does not (the `HAZARD` / `CLIMATE_*`
  hazard-layer family, `ED_LG_*`, `PT_F_45-49_*` — everything outside
  `GLOBAL_DATAFLOW`) are no longer results. Concretely,
  `search_indicators("climate")` went from **43 rows to 0**, and the
  `CLIMATE_*` / `HAZARD` / `ED_LG_*` families are unreachable through search.
  This is deliberate: every one of those rows had `get_indicator_card(code)
  ['found'] is False`, so a hit could not be described, exported or rendered,
  and R and Stata never returned them. Those codes stay reachable through the
  SDMX codelist itself (`list_indicators()`, a direct fetch); promoting them to
  first-class indicators is a sync-pipeline change, not a search change. The
  codelist cache is still read, but only to enrich rows with `category` /
  `description`.

- **Paragraph boundaries preserved in the details YAML** (`rdm_client`) — the
  long-form fields of `_unicefdata_indicator_details.yaml` (definition,
  numerator, denominator, rationale, concepts, computation_method,
  limitations, sdg_progress_methodology) now keep paragraph breaks as the
  two-char `"\n\n"` separator instead of being flattened to one space run:
  CRLF/CR normalize to LF, runs of 2+ LFs become exactly `"\n\n"`, single
  LFs (soft wraps) become a space, tabs/NBSP become spaces, and space runs
  collapse — values contain no control characters other than the paragraph
  separators. Each key still occupies exactly one physical line (PyYAML
  double-quoted scalars escape the newlines), so line-oriented parsers are
  unaffected. The main `_unicefdata_indicators.yaml` stays fully flattened.
  Enables the first-paragraph display tier + `fullmetadata` across the three
  languages. (`internal/RDM_INTEGRATION_ROADMAP.md`, pass 2.)

- **Classification sync completed** (`rdm_client.normalize_rdm`) — all 8 RDM
  classifications now sync (`docs/RDM_API_REFERENCE.md` §5.1): new
  `sp_indicator` (string, from 'Strategic Plan Indicator', omitted when
  empty), `is_countdown2030` (from 'IsCountdown2030'), and
  `is_unicef_custodian` (from 'Is UNICEF reporting custodian') join the
  existing `sdg_target`, `is_sdg`, `is_sowc`, `is_covid`, `is_emergency`.

- **Deduplicated dataflow-404 warnings** (`schema_sync`) — a dataflow that 404s is
  warned once per process; subsequent repeats (the fallback walk re-hitting the
  same missing dataflows) are demoted to `debug`, cutting the cascade log noise
  (#91). Reset by `clear_cache()` / process restart.

### Fixed

- **Duplicate related indicator codes, at the source.**
  `rdm_client.normalize_rdm()` now de-duplicates `relatedIndicators`
  order-preservingly before joining them into `related_indicators`. The RDM
  API repeats entries for **14 of the 85** indicators that carry a related
  list — worst case `CME_MRM0`, 33 entries for 17 distinct codes; also
  `ED_NERA_L02` (14→12), `ED_ANAR_L02` (9→8), `MNCH_ANC4` (6→5),
  `PT_F_GE15_SX_V_PTNR_12MNTH`, `MNCH_PNEUCARE`, `MNCH_SAB`, `MNCH_ITN`,
  `MNCH_PNCNB`, `MNCH_ORSZINC`, `WS_PPL_H-B`, `WS_PPL_S-B`, `WS_PPL_W-B`,
  `WS_PPL_S-OD`. The shipped
  `_unicefdata_indicators.yaml` was regenerated offline from
  `metadata/.rdm_cache` and re-mirrored to `python/unicefdata/metadata/current/`,
  `stata/src/_/` and `r/inst/metadata/current/`, so counts and lists are
  honest in all three languages without any per-language display hack
- **Duplicate related indicator codes.** RDM records can repeat a code in
  `related_indicators` (`MNCH_ANC4` shipped six entries for five distinct
  indicators), which made the card's `Related (N)` tally and the `+K more`
  count wrong. `get_indicator_card()` now de-duplicates order-preservingly, so
  `card['related']` and the info card report distinct codes; the renderer
  repeats the guard so a hand-built card cannot show a dishonest tally. This is
  a defensive layer *on top of* the sync-step de-duplication, so the card is
  right on any installed registry vintage. Same fix in R.
  (`describe_indicator()`'s `related_indicators` stays a verbatim registry
  passthrough.)

- **`sdg=` now stops at a target boundary.** The prefix had no boundary, so
  `search_indicators(sdg="1")` also returned `16.2.1` / `16.9.1`. The character
  after the prefix must now be a `.` or the end of the target, so `sdg="1"` is
  Goal 1 and `sdg="3"` is all of Goal 3, as
  `docs/RDM_API_REFERENCE.md` §5.3 specifies. Same fix in R and Stata.
  Consequence to be aware of: a query for an exact target that has lettered
  children (`sdg="2.2.2"`) no longer matches `2.2.2a`/`2.2.2b` — query
  `sdg="2.2"` or the exact `sdg="2.2.2a"`.

- **Search no longer returns codes that have no card.** The universe was the
  SDMX codelist cache (792 codes), which carries 54 codes the registry does not
  (the `HAZARD` / `CLIMATE_*` hazard-layer family, `ED_LG_*`,
  `PT_F_45-49_*` — codes outside `GLOBAL_DATAFLOW`). `search_indicators("climate")`
  returned 43 such rows whose `get_indicator_card()` reported `found=False`,
  while R and Stata returned none. The searched universe is now the card store
  in all three languages, so `"climate"` and `"heatwave"` return 0 everywhere
  and `"exposure"` returns the same 5 card-backed codes. Those 54 codes remain
  reachable through the SDMX codelist itself; making them first-class
  indicators is a sync-pipeline change, not a search change.

- **`flags=` that names no known flag now matches nothing** (it already did in
  Python; the guarantee is now explicit and shared). The unrecognised names are
  reported in the printed table and on `result.attrs['flags_unknown']` — the
  mirror of Stata's `r(flags_unknown)` and R's `attr(x, "flags_unknown")`.
  New helpers `unicefdata.indicator_card.normalize_flags()` and
  `sdg_prefix_matches()` hold the shared rules.

- **`_clean_dataframe` silently dropped specific age bands.** For indicators
  whose AGE dimension carries only sub-ranges and no `_T` total, the collapse
  heuristic matched the first entry of its hardcoded `total_ages` list and
  discarded the rest. Concrete case: `HVA_EPI_INF_RT` (HIV new infection rate
  per 1,000 uninfected population) has AGE values `{Y0T14, Y15T19}`; `Y0T14`
  matched the list and `Y15T19` was dropped on every call. Callers can now
  pass `age='all'` to recover the full panel, or `age='Y15T19'` to pin to a
  band; an `age=` value present in no returned row logs a warning and yields
  an empty frame rather than a silently mis-collapsed one.

## [2.7.0] - 2026-05-30

Dimension-awareness and token-efficient API. Folds in the unreleased v2.6.0
(bug-fix) work; the 2.5.0/2.6.0 rungs were never published. See
`internal/improvement-plan-v2.6.0-dims-tokens.md`.

### Added

- **`dimensions_for(code) -> dict[str, list[str]]`** — one-call dimension
  awareness: the indicator's primary-dataflow disaggregation dimensions and
  their codelist values, routing dims (`REF_AREA`/`INDICATOR`/`TIME_PERIOD`)
  excluded, `{}` for tier-2 indicators (#96 / #B1).
- **First-class disaggregation kwargs on `unicefData()`** — `wealth_quintile`,
  `residence`, `education_level`, `disability_status` override the default
  collapse-to-total (mirroring `sex=`); applied only when the value is present
  in the returned data (#98 / #C4).
- **`codelist_value_label(dim, code, lang="en")`** — human-readable label for a
  codelist value (e.g. `("WEALTH_QUINTILE", "Q1") -> "Lowest"`); echoes the code
  on any miss; `lang` accepted but currently English-only (#99 / #D7).
- **`primary_dataflow(code) -> str | None`** — the indicator's actual primary
  dataflow from canonical metadata; `None` for tier-2 (#95 / #A2).
- **`list_indicators` filters** — `category` (alias for `dataflow`), `prefix`,
  `tier`, `has_dim` (#97 / #B5).
- **`SDMXNotFoundError` structured attributes** — `.code`, `.dataflow`,
  `.tried_fallbacks`, `.last_url` (message unchanged; back-compatible) (#100 / #D9).

### Changed

- **Dataflow resolution is metadata-first** — `fallback_dataflow_for_indicator`
  resolves from the canonical 738-indicator metadata before the API codelist
  cache (#93 / #A0). The 22 `KNOWN_CORRECT_DATAFLOWS` overrides are retained
  (8 are load-bearing); a follow-up will reorder those metadata entries.
- **`dataflows` field normalised to `list[str]`** at load time and in the
  generators, so single-dataflow indicators are never bare strings (#94 / #A1).
- `EDUCATION_LEVEL`/`DISABILITY_STATUS` now mapped to lowercase columns and
  kept under `metadata="light"` (previously a dead path).

### Deprecated

- **`get_dataflow_for_indicator`** — renamed to `fallback_dataflow_for_indicator`;
  the old name is a deprecated alias and emits a `DeprecationWarning` (#A2).

## [2.4.2] - 2026-04-20

### Fixed

- Added `Accept-Language: en` header to the shared `requests.Session` in
  `UNICEFSDMXClient.__init__()` — prevents occasional non-English indicator names
  returned by the UNICEF SDMX API when no locale is specified (fixes #45)
- Updated repository metadata sync tooling (`stata/src/py/build_dataflow_metadata.py`)
  to send `Accept-Language: en` and `User-Agent` headers via
  `urllib.request.Request` — ensures weekly metadata refresh jobs receive
  English descriptions consistently

## [2.4.1] - 2026-03-27

### Changed

- **`diagnose` parameter**: New opt-in `diagnose=True` parameter. Default behavior restored to server-side year filtering (faster). Query status codes only populated when `diagnose=True`.
- Version alignment patch: v2.4.0 was tagged before R/Stata were ready.

## [2.4.0] - 2026-03-25

### Added

- **Query status codes**: When `unicefData()` returns an empty DataFrame, `df.attrs` now contains structured metadata explaining why:
  - `query_status`: One of `ok`, `indicator_not_found`, `country_not_found`, `year_not_found`, `year_beyond_range`
  - `available_years`: List of years with data (when `year_not_found` or `year_beyond_range`)
  - `nearest_year`: Closest available year to the requested year
  - `available_countries`: Countries with data (when `country_not_found`)
  - `message`: Human-readable explanation
- **Cross-language spec**: `docs/QUERY_STATUS_CODES.md` defines the same codes for Python, R, and Stata

### Changed

- **Fetch without year filter**: Primary dataflow queries no longer pass `startPeriod`/`endPeriod` to the SDMX API. Year filtering is applied client-side. This avoids the SDMX API 404 quirk on survey-based dataflows (NUTRITION, MNCH, EDUCATION) where valid country+indicator combinations return 404 when a specific year has no data.
- **Smarter fallback logic**: Fallback dataflows are only tried on real 404s (dataflow doesn't exist), not on empty results (dataflow exists but data is sparse for this country/year). Previously, querying `MNCH_CSEC` for a year without data would try 4 non-existent fallback dataflows.

### Fixed

- **MNCH_CSEC, MNCH_BIRTH18**: Now return `year_not_found` with `available_years` instead of `SDMXNotFoundError` after exhausting fallbacks
- **NT_ANT_HAZ_NE2, NT_ANT_WAZ_NE2, NT_ANT_WHZ_NE2**: Same fix for nutrition indicators
- **ED_CR_L1**: Same fix for education indicators

## [2.3.2] - 2026-03-22

### Changed

- **Version aligned to repo release v2.3.2**: Minor bump from 2.2.x to 2.3.x per the Minimum Bump Rule (patches reserved for critical fixes only). Consolidates the v2.2.1 and v2.2.2 bug fixes into a proper minor release.

### Added

- **Version validation CI**: New `versioning-check.yml` workflow validates version bumps and cross-platform consistency on every PR. Backed by `scripts/check_versions.py` (trilingual) and `scripts/update_component_versions.py`.

## [2.2.2] - 2026-03-20

### Fixed

- **`UNICEFSDMXClient.fetch_indicator()` dataflow resolution**: When no `dataflow` is specified, the client now auto-detects the correct dataflow from indicators metadata then prefix-based fallback sequences, matching the behaviour of `unicefData()`. Previously it always defaulted to `GLOBAL_DATAFLOW` regardless of the indicator.

## [2.2.1] - 2026-03-20

### Fixed

- **Bundled metadata path**: `_load_fallback_sequences()` now correctly resolves `metadata/current/_dataflow_fallback_sequences.yaml` (was missing `current/` subdirectory)
- **Indicators metadata path**: `_load_indicators_metadata()` now searches the installed package location (`unicefdata/metadata/current/_unicefdata_indicators_metadata.yaml`) as first priority, eliminating startup warning
- **Codelists filename**: `MetadataManager._load_codelists()` now looks for `_unicefdata_codelists.yaml` (was `codelists.yaml`)
- **Category lookup**: `list_categories()` and `search_indicators(category=...)` now fall back to `_infer_category()` when the `category` field is absent from cached indicator data — fixes all categories showing as `UNKNOWN`

### Tested

- All startup warnings resolved with installed package
- `list_categories()` now returns 19 populated categories (792 indicators)
- `search_indicators(category="CME")` returns 39 indicators as expected

## [2.1.0] - 2026-02-08

### Added

- **Cross-language test suite**: 14 shared fixture tests validating structural consistency across Python, R, and Stata
- **YAML schema documentation**: Comprehensive format reference for all 7 YAML file types

### Changed

- **`clear_cache()`**: Verified 5-layer cache clearing with optional reload
- **30-day staleness threshold**: Aligned with R and Stata cache management
- **404 error context**: All not-found errors now include tried dataflows in error messages
- **Hardcoded paths**: Fully removed; all path resolution is dynamic

### Fixed

- **Version alignment**: `metadata.py` sub-module version now matches package version
- **User-Agent string**: Dynamically uses current package version

### Tested

- 44/44 unit tests passing, 1 skipped (requires API connection)
- Cross-language fixture tests: 14/14 passing

## [2.0.0] - 2026-02-07

### Changed

- **Package renamed**: `unicef-api` / `unicef_api` is now `unicefdata`
  - Install: `pip install unicefdata`
  - Import: `from unicefdata import unicefData`
  - Main module: `unicefdata.py` (was `core.py`), aligning with R (`unicefData.R`) and Stata (`unicefdata.ado`)
- **Packaging modernized**: `setup.py` + `MANIFEST.in` replaced by `pyproject.toml`
- **Metadata bundled**: YAML metadata files shipped inside the package (~700KB)
- **`unicef_sdmx`** merged into main `unicefdata` package
- **Python floor**: Raised to `>=3.9` (3.8 is EOL)
- **LICENSE**: Full MIT license text added

### Added

- **`clear_cache()`**: Clears all 5 cache layers with optional reload
- **`SDMXTimeoutError`**: Typed exception for timeouts; configurable via `UNICEFSDMXClient(timeout=120)`
- **Cross-language test suite**: 14 shared fixture tests validating structural consistency across Python, R, and Stata
- **PyPI publication**: Available at https://test.pypi.org/project/unicefdata/

### Fixed

- **Hardcoded paths**: Removed; 404 errors now include tried dataflows in error messages

### Tested

- 44/44 unit tests passing, 1 skipped (requires API connection)

## [1.5.2] - 2026-01-07

### Added

- **Dynamic User-Agent**: All HTTP requests now include descriptive UA string
  - Format: `unicefData-Python/<version> (Python/<py_ver>; <system>) (+https://github.com/unicef-drp/unicefData)`
  - Applied consistently across `sdmx_client.py` and `schema_sync.py`
- **Comprehensive test suite for PR #14**: 10 new integration tests
  - 4 tests for 404 fallback behavior (`test_404_fallback.py`)
  - 6 tests for `list_dataflows()` wrapper schema validation (`test_list_dataflows.py`)

### Fixed

- **404 fallback behavior**: Invalid indicators now return empty DataFrame instead of raising exceptions (consistent error handling)
- **list_dataflows() parameter**: Fixed documentation to use `max_retries` (not `retry` or `cache`)

### Changed

- **Test alignment**: Python and R test suites now have matching coverage for 404 fallback and wrapper validation
- **Version management**: Version string now dynamically read from `__init__.py` in User-Agent builder

## [1.5.0] - 2025-12-19

### Changed

- Bumped package version to 1.5.0 for the unified multi-language release.
- Separated metadata cache roots by language with the `UNICEF_DATA_HOME_PY` override to keep Python YAML files out of R/Stata caches.

### Fixed

- Documentation refreshed to reflect current discovery outputs and default `_T` disaggregation behavior.

## [0.1.0] - 2025-12-01

### Added

- Initial release of the Python library
- Core `UNICEFSDMXClient` class for fetching UNICEF indicators
- Support for 40+ SDG-related child welfare indicators
- Multiple dataflow support (GLOBAL_DATAFLOW, CME, NUTRITION, EDUCATION, etc.)
- Comprehensive error handling with custom exceptions
- Automatic retry logic with exponential backoff
- Data cleaning and standardization utilities
- Country code validation, year range validation
- Batch download support (`fetch_multiple_indicators`)
- SDG indicator discovery functions
- Complete documentation, examples, and unit tests

---

**Version Format**: [Major.Minor.Patch]

- **Major**: Breaking changes
- **Minor**: New features, backward compatible
- **Patch**: Bug fixes, backward compatible
