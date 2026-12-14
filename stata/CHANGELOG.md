# Changelog

All notable changes to this project will be documented in this file.

## [3.2.0] - 2026-12-14 (Stata)

### Breaking changes

These change what an unchanged command returns or installs; each is
described in full under "Changes".

- **`yaml` is no longer part of the package** (#455). On Stata 16+
  `search()` installs it from GitHub the first time it needs it; without
  yaml the metadata is read line by line.
- **`indicator_name` is filled by default** (dev #241).
- **The wide formats follow Python's and R's rules** (plan step W3, #476):
  `geo_type` after `country`; a dimension with more than one value stays
  an id column; two different observations for one cell are r(198); two
  sources in one cell split the row by `data_source`. `wide_attributes()`
  columns are now `value_<code>`. An unknown `wide*` option, two formats
  together, or `wide_attributes()` with no dimension are r(198) before any
  download (an unknown option was ignored, and `wide_attributes()` with no
  dimension returned the long observations).
- **`circa`, `latest` and `mrv()`** keep every row of the period they
  choose (`data_source` is not part of a series); prefer
  `data_source_priority` 1 in a calendar year (values change); never choose
  a row with no period; `circa` with `keepduplicates` keeps exact
  duplicates; `dropna` applies before `mrv()`; `latest` with `mrv()` is
  r(198).
- **`data_source_priority` is returned** where the dataflow serves it.
- **A selection or a default keeps only the codes it names** in an
  indicator that has the dimension; the observations with no value in it
  were kept.
- **`raw`: an explicit `_T` that an indicator does not serve keeps its
  observations** (#478).
- **Several indicators:** one served by no dataflow gives the others'
  observations and `r(query_status)` `partial`; a failed request (not a
  404) for one of them ends the command with its return code; when every
  one is skipped for a subnational dataflow, r(198) (it was r(601)).
- **Warnings are returned** in `r(n_warnings)`, `r(warning_codes)`,
  `r(warning_<k>_*)` and `char _dta[unicefdata_warnings]`, and several are
  new or reworded (`dimension_absent` is said after the fetch, as a note).

### Changes

- **`src/_` is built from metadata vintage 2026-12-14** (D7, #234).
  Compared with 2026-12-10 it adds the weekly refresh of 14 Dec 2026: the
  RDM record of SP_IOIMSS, and UNICEF_REGIONS_CLASSIFICATION recorded at
  version 1.0 with `listed_version` 2.0 (#492). No count changes.

- **`build_dataflow_metadata.py` reads a dataflow at version 1.0 when the
  version the dataflow list gives has no data** (#492). This is the script
  `unicefdata_refresh_all` and the weekly refresh run. UNICEF listed
  `UNICEF_REGIONS_CLASSIFICATION` only at version 2.0, whose data query
  answers 404, while version 1.0, the one `unicefdata` requests, still
  serves it, so the script recorded it as failed. After a clean 404 at a
  listed version other than 1.0 it now queries 1.0; when data comes back it
  records the dataflow at 1.0, under 1.0's own name (read from its
  definition), with the list's version as `listed_version`,
  and names it in `version_fallback_dataflows` in the header.
  `_retired_dataflows.yaml` says how to read its probes for such a dataflow.

- **`yaml` is a dependency, no longer part of the package** (#455). The
  package installed its own copy of yaml (13 files in `y/` and 4
  `_yaml_*.ado` helpers). The yaml package and wbopendata install the same
  files, so whichever was installed last replaced the others' copy:
  installing unicefdata 3.1.0 could move a user on yaml 3.0.2 back to the
  3.0.1 it bundled. The package now lists 83 files, not 100 (Stata's
  `net install` refuses more than 100). The one place that uses yaml is
  `search()` on Stata 16+, which loads the indicator metadata into a cached
  frame through `__unicef_parse_ind_yaml_v2`. That parser already checks for
  yaml 3.0.1+ and installs it when it is missing, without output (the
  cache load runs under `capture`); if the install fails, `search()` falls
  back to its line-by-line reader. `_unicefdata_check_yaml` 1.2.0 now
  installs yaml 3.0.2 (the pin) first. QA: `run_tests.do` provides yaml
  3.0.2 in its sandbox through the same check, from `UNICEFDATA_YAML_SRC` or
  a `yaml-dev` checkout next to the repository, and only then from GitHub;
  asking for 3.0.2 also replaces a 3.0.1 left in a reused sandbox by an
  older bundled install. ENV-03 fails if `src/y` holds files; ENV-06 checks
  that `src/y/yaml.ado` is gone and the pin is at least 3.0.1.

- **Removed `_set_default_dataflows`** (#455), an unused helper that set
  hard-coded fallback dataflow lists in globals (`$dataflow_CME` and so on).
  Its only caller was `_load_dataflow_cache`, retired to `_archive/` in
  2026, and nothing reads those globals. The package now lists 82 files.

- **`_dataflow_indicators_list.txt` is now installed** (#455). Both
  manifests listed it with `f`; Stata treats `f` on a `.txt` file as an
  ancillary file and `net install` skipped it without a message; only the
  first-run download in `_unicefdata_setup` put it in PLUS. It is now an `F`
  entry. ENV-03 now fails on any `f`
  entry whose extension is not `.ado`, `.sthlp` or `.py` (measured on Stata
  17 with a test package: `f` on `.txt` is skipped, `F` installs).

- **Eight helper files fewer: the package lists 74 files** (#455).
  - `unicefdata_xmltoyaml` 2.2.0 now contains its four helpers
    (`_xmltoyaml_get_schema`, `_xmltoyaml_parse`, `_xmltoyaml_parse_python`,
    `_xmltoyaml_parse_stata`), moved in verbatim; only it called them.
  - `unicefdata_sync` 2.11.0 now contains `_unicefdata_sync_aggregates` and
    the uncalled schema writer `_unicefdata_sync_df_schema`, moved in verbatim.
  - `_unicefdata_sync_ind_meta.ado` and `_unicefdata_update_sync_history.ado`
    are deleted. `unicefdata_sync.ado` already defined both, and a call from
    inside an ado-file runs that file's own subprogram (checked on Stata 17),
    so the separate files never ran; they were older or different copies.
  - These are internal helpers: `which` no longer finds them, and they can
    no longer be called directly. No documented command changes.

- **`indicator_name` is filled by default** (dev #241), from the shipped
  registry `_unicefdata_indicators.yaml`, the file and field Python and R
  read, with no request. The data request serves no label column, so the
  variable was missing unless `addmeta(indicator_name)` asked for it
  (conformance case GET-N05 failed). A code the registry does not name
  keeps its value; `addmeta(indicator_name)` still fills it from the
  indicator card. Not with `raw` (Python and R add no column there); the
  wide layouts do not carry it. New subprogram
  `_unicef_fill_indicator_names` in unicefdata.ado; new offline test
  DET-40.

- **Every indicator skipped for a subnational dataflow is r(198)**, as Python
  and R now raise (spec `resolver.subnational`; Python and R gained the
  `subnational` argument with Stata's rule). With several indicators whose
  first dataflow is subnational and no `subnational` option, each was
  skipped with a note and the call ended with r(601), "no dataflow tried has
  a schema", which was not the reason. New offline test DET-39. The help
  file states the patterns and the rule.

- **The "trying ... in turn" note names only the dataflows Stata will try**
  (#446). For a code not in the shipped metadata, the note listed the
  resolver's whole walk, subnational dataflows included, but without
  `subnational` the walk skips them (`_unicef_drop_subnat`): example 09
  announced `CME_SUBNATIONAL`, and its "Tried dataflows" line then lacked
  it. The note now lists the dataflows tried. (#446 also named those
  skipped on a second line; since #462 the not-found message names them.)
  Neither the fallbacks (with `verbose`) nor the rerun for a year with no
  data prints the note a second time. When the first dataflow is itself
  subnational, the note is left out: the walk it describes never runs. QA
  test DET-38 (offline).
- **The not-found message names the subnational dataflows the walk
  skipped** (#462), as Python and R do: "Not tried without the subnational
  option: CME_SUBNATIONAL" after "Tried dataflows", and in
  `r(fail_message)`. They were named in the "trying ... in turn" note,
  printed before the walk whether or not it then found data, and with
  `verbose`; the note no longer names them (verbose still does). With
  several indicators none of which is found, the "Could not fetch data for
  any of the specified indicators" error and its `r(fail_message)` name
  them too, over all the indicators. QA: DET-38 now checks that a call
  with data prints no such line; new offline test DET-41 checks the
  not-found message, after the message's first line, for one indicator and
  for two.
- **A selection on a dimension the indicator lacks is said after the
  fetch, in one line, and returned in `r()`** (#463), as in Python and R:
  "Note: CME_MRY0T4 has no residence dimension; the selection U is
  ignored", from the data, with `raw` too, once per indicator. It was said
  before the fetch, from the dataflow schema, as "The following
  disaggregation(s) are NOT supported by CME_MRY0T4" in error colour, over
  five lines. New: `r(n_warnings)`, `r(warning_codes)`,
  `r(warning_<k>_code)`, `r(warning_<k>_message)`, `r(warning_<k>_hint)`
  (k = 1 to 20; the hint names what the dataflow serves, "CME serves sex,
  wealth_quintile") and `char _dta[unicefdata_warnings]`, set only when
  there is a warning (the spec's other warning codes followed in #467 to
  #470 and #480).
  `verbose` still lists the disaggregations the dataflow supports. New
  subprogram `_unicef_dim_absent`; new offline QA test DET-42.
- **Several indicators: the retry walk skips the subnational dataflows
  without `subnational`** (#446), as the first dataflow and the fallbacks
  do. When no dataflow returned rows for an indicator, the walk that
  fetches it again without the years (to say which country or year has no
  data) went through every resolved dataflow, so a call such as
  `indicator(CME_XXX OTHER) year(2030)` could download `CME_SUBNATIONAL`
  without the option.

- **`search(), clear` keeps its results** (`_unicef_search_indicators`
  2.2.3). On Stata 16+ the search preserved the data in memory before loading
  its cached frame, and with `clear` never cancelled that, so the data from
  before came back when the program ended: the results and their
  characteristics were lost, with no error. Stata 15 and older, which read the
  metadata line by line, were not affected.

- **`char _dta[unicefdata_version]` is the package version** again: it said
  `3.0.0` on fetched data and `2.6.0` on search results under 3.1.0, and the
  `unicefdata.ado` header said `Version: 3.0.0 (2026-12-03)`. All say the package's version.
  `scripts/check_versions.py --check-consistency` now fails when the
  characteristic differs from the `.pkg` version, when an `.ado` header's
  `* Version:` line differs from its `*!` line, or when the `d Version:` line
  of `stata.toc` differs from its `v` line (#461 fixed that one by hand).
  Test: DET-43 (offline).

- **Requested codes that are not served are returned in r()** (#468), as
  the `filter_not_served` warning: `r(n_warnings)`, `r(warning_codes)`,
  `r(warning_<k>_code/_message/_hint)`, `char _dta[unicefdata_warnings]`. The
  note is the line of Python and R, once per indicator: `Note: CME_MRY0T4:
  wealth_quintile Q9 not in the data; values served: Q1 _T`. It named the
  option (`wealth: Q9 ...`), and with nothing left the variable, in error
  colour; the call succeeds, so it is now a note. With several indicators in
  `raw`, each indicator's own values decide: `wealth(Q1)` on two indicators,
  one serving Q2 and not Q1, dropped the second's rows without a word.
  `_unicef_select_dim` takes `label()` and `indicator()`. QA: DET-44.

- **`circa` says when it returned another year** (#469), as the
  `circa_year_used` warning: `r(n_warnings)`, `r(warning_codes)`,
  `r(warning_<k>_code/_message/_hint)`, `char _dta[unicefdata_warnings]`. One
  note per indicator when, for some countries, the period returned is not in
  the year requested: `Note: NT_ANT_HAZ_NE2: circa used another year than
  requested for 1 of 1 countries`, hint `BGD 2016 -> 2015.917` (at most 20
  items, then `; and N more`), as Python and R. It said "Applying circa
  matching" with `verbose` only. Works for one year, a list and a range (each
  end its own item). New subprogram `_unicef_circa_used`. QA: DET-45.

- **A dimension with no total that splits a country-year is said and
  returned in r()** (#470), as the `no_total_served` warning:
  `r(n_warnings)`, `r(warning_codes)`, `r(warning_<k>_code/_message/_hint)`,
  `char _dta[unicefdata_warnings]`. One note per indicator and dimension, as
  Python and R: `Note: HVA_PREV_KNOW: data_source has no total; 1
  country-year has 2 values`. It said nothing. Not with `raw` or `nofilter`.
  New subprogram `_unicef_no_total`. QA: DET-46.

- **`circa`, `latest` and `mrv` keep every row of the period they choose**
  (#473). `latest` kept one row per series by sort order (`keep if _n ==
  _N`), `mrv(n)` the first n rows, and `circa` one row and then dropped every
  row sharing the series and period: of two sources in one year, one was
  lost without a word (the note "the others are dropped here" came with
  `circa` only, and is gone). Now every row of the latest, the n most recent
  or the nearest period is kept, and `no_total_served` says so; it takes
  `data_source` also where it is an attribute. `data_source` stays out of
  the series key (`_unicef_circa_key` now skips it under both its names), as
  Python and R now do. QA: DET-47.

- **`raw` with several indicators: warnings per indicator** (#477). The
  `filter_not_served` and `dimension_absent` warnings in `r()` now come per
  indicator, in the order requested, each indicator's in dimension order,
  as without `raw` and in Python and R; they were ordered by dimension, then
  indicator (and alphabetically by indicator within a dimension).
  `_unicef_select_dim` hands back each note's indicator. QA: DET-44 cases
  `order`, `raworder`, `indord` and `rawindord`.

- **`raw`: an explicit `_T` that an indicator does not serve keeps its rows**
  (#478), as Python and R. `_unicef_select_dim` takes a `raw` option: no
  default code (an age `_T` that is not served keeps every age, not Y0T4),
  and with several indicators the `_T` is judged per indicator, so one that
  serves no `_T` keeps its rows (`wealth(_T) raw` on CME_MRY0T4 plus an
  indicator serving only quintiles returned 1 row, not 4). Test: QA DET-44
  `rawtot` and `rawage` (both fail on the old code).

- **`data_source_priority` is returned where the dataflow serves it**
  (#480): MNCH, NUTRITION and CAUSE_OF_DEATH, a string variable right after
  `data_source` (`"1"` the custodian's preferred source of a year, `"0"`
  another survey in the same calendar year). It was on the exclusion list.
  Not added as an empty variable by `metadata(full) nosparse`. Test: QA
  DET-48 (offline).

- **`latest`, `mrv()` and `circa` prefer `data_source_priority` 1 in a
  calendar year** (#480). Values change where a dataflow marks a second
  survey of a year with 0 (NUTRITION): PAK NT_BF_CBF_12_15 latest is DHS
  2018-02 (69.6), not NNS 2018-09 (68.4). New subprogram
  `_unicef_prefer_priority`; new warning code `source_priority_used` in
  `r()`, with a note. QA: DET-49.

- **`source_priority_used` only where the preference changed the rows
  returned** (follow-up to #480): not where the preferred survey was the one
  chosen anyway (26 of 28 warnings in a live NUTRITION sweep).
  `_unicef_prefer_priority, saving()` makes the plain choice on every row
  (new options `targets()`, `years()`, `latest`, `mrv()`, `dropna`) and saves
  only the rows set aside it would have returned. Values unchanged. QA:
  DET-49 (`plat`, `pmrv1`, `pcirca`, `pmrv3`, `pcirca17`).

- **QA only** (#479): DET-43 checks that `search()` ran on its frames cache
  on Stata 16+ (`char _dta[unicefdata_cache_method]` "frames"), the path of
  the bug it guards, so it can no longer pass without testing it. DET-44
  pins that codes typed in lower case are said in upper case, now also the
  rule in Python and R. No code change.

- **`dimension_absent` for an indicator whose rows have no value in the
  dimension** (#479). With several indicators from different dataflows,
  one without a dimension the other has, the variable is there for the
  other's rows. A selection on it said `filter_not_served` "returning 0
  rows" for that indicator and kept its rows; with `raw` it said nothing.
  Now it is `dimension_absent` in both, as in Python and R. Rows unchanged.
  QA: DET-42 (`empty`, `rawempty`).

- **`latest` with `mrv()` is refused** (#479): r(198) before any request,
  as in Python and R. `latest` is `mrv(1)` on the rows with a value, and
  the two together were `latest` then `mrv()` here, `mrv` then `latest` in
  Python and R. Use one of them. `dropna` now applies before `mrv()`, as in
  Python and R: `mrv(2) dropna` is the two most recent values, where it
  took the two most recent periods and then dropped those with no value.
  QA: DET-51 (`both`, `dna`).

- **Rows chosen as in Python and R** (#479). **Values change** in rare
  cases. A row with no period (a TIME_PERIOD such as `2015-Q1` does not
  convert) is never taken: `latest` returned it in place of the latest
  year whenever its series had one (missing sorts last), `mrv(n)` counted
  it among the n, and `circa` returned the rows of a series whose every
  period is missing; such a series now returns no row. `circa` drops only
  the same row nearest two targets (by row), not exact duplicates, so
  `keepduplicates` keeps them as without `circa`. In an indicator that
  has a dimension, a selection or a default drops the rows with no value
  in it (`_unicef_select_dim`), as Python's `isin`; they were kept. The
  rows of an indicator with no value in the variable are still kept,
  judged per indicator under `raw`. The plain choice behind
  `source_priority_used` follows the same steps. QA: DET-51, DET-52; DET-45
  `missing` now reads "1 of 1".

- **Several indicators, one served by no dataflow: the others'
  observations and `r(query_status)` `partial`** (#467). It was skipped,
  named only with `verbose`. Now a note and the warning
  `indicator_not_served` (`r(warning_codes)`, `r(warning_k_*)`) name it,
  with the dataflows tried; `r(n_failed)` and `r(failed_k_indicator)`,
  `r(failed_k_status)`, `r(failed_k_message)` give each indicator with no
  observations its own status, as Python's and R's `failed_indicators`.
  When none has observations, r(677) names each one not served ("Served by
  no dataflow: ..."); when every one is served, 0 observations and the last
  one's status. One skipped for a subnational first dataflow has an entry
  and a warning `subnational_required`. `r(query_status)` is set on every
  call (`ok` was set only with `diagnose`): `ok`, `partial`, the statuses
  found, else `no_data` (with `diagnose`, `indicator_not_found`).
  **Behaviour change:** a failed request (not a 404, such as r(631)) for
  one of several indicators ends the command with its return code, and
  nothing is returned (with `noerror`, `r(success)` 0 and the code in
  `r(successcode)`). The others' observations were returned with a note,
  which an outage made look complete. QA: DET-50; DL-21 expects `ok`.

- **The wide formats follow Python's and R's rules** (plan step W3;
  #476). **Shape change.** `wide`, `wide_indicators` and the new
  `wide_dimensions()` reshape the long rows in one helper,
  `_unicef_pivot_wide` (new file; the package lists 75 files):
  - every wide format carries `geo_type` right after `country`;
  - a disaggregation with more than one value in the result stays an id
    column, so no observations are merged: `reshape` failed (a note, and
    the long rows back), and `wide_indicators` narrowed each such
    dimension to its default, overriding an explicit `sex(ALL)`;
  - two rows for one cell that are not the same observation are r(198),
    naming the cells and the columns they differ in (the long format
    returns them); rows the same in every column the layout keeps fill
    their cell once; a row with no value fills none;
  - two sources in one cell split that row of the layout by source:
    `data_source` becomes an id column after the dimensions, empty in the
    other rows; the no-total note's hint adds "the wide layout keeps one
    row per source for these country-years";
  - `wide_indicators` with one indicator pivots (it was r(198)); a
    requested indicator with no rows has no column, as in Python and R
    (`r(failed_*)` and the `partial` status name it);
  - `wide` drops `indicator` when one indicator is requested;
  - an empty result keeps the format's id columns, also when every value
    is missing (that ended in r(111));
  - `wide_dimensions(dims)` pivots any dimension of the result, by option
    or column name; columns `value_<code>` for one dimension, the codes
    joined by `_` for several (`wide_attributes()` named them
    `<indicator>_<code>`). `wide_attributes()` is its silent alias; bare
    `wide_attributes` pivots every dimension with more than one value;
  - refused with r(198) before any download: two formats together,
    `wide_dimensions` or `wide_attributes()` with no dimension (the
    second returned the long rows), an attribute or `data_source` in it,
    and an unknown `wide*` option (the legacy `*` ignored it); a
    dimension the result lacks is refused after the download;
  - a monthly period is the column `yr2015_917` (the period with three
    decimals, the point an underscore: a Stata name cannot hold a dot;
    JP, 14 Dec 2026), a whole year stays `yr2015`; a code a Stata name
    cannot hold has its other characters made `_` (`strtoname()`), each
    column labelled with its code;
  - no note is printed ("wide returns years as columns", "Could not
    reshape ..."), but one: rows that cannot be placed in a column (no
    period, or no code in a pivot dimension) are left out, and a note says
    how many, as Python and R warn; reshape's own characteristics are not
    left on the data.
  `r(wide_dimensions)` returns the dimensions pivoted. QA: DET-53 (the
  spec's five L1 fixtures, `spec/fixtures/wide`), DET-54 (through
  `unicefdata`, `fromfile()`), DET-55 (the refusals); live tests ERR-02,
  EXT-04, DL-16 and TRANS-01 now expect the new shape.

## [3.1.0] - 2026-12-10 (Stata)

### Breaking changes

- **`raw` refuses a list of years, `circa`, `latest` and `mrv`** (#277,
  decision 5). They were skipped without a word under `raw` (R applied
  them), except a list of years under `diagnose`, which kept the listed
  years. All three now stop before any request: r(198), naming each option
  refused. A year or a range still applies. New offline test DET-32.

- **`unicefdata_sync` refuses a parser that a step does not have** (#225,
  decision D1). `forcestata` was ignored by the indicator steps: the
  enrichment still ran Python, and the fallback sequences were silently not
  written. `forcestata` and `forcepython` were also ignored by `rdm` and
  `aggregates`, which parse nothing. Such a call now stops with r(198)
  before anything is fetched or written, and says which step has no such
  parser. So `unicefdata_sync, forcestata` (all targets) no longer runs:
  name the targets, as in
  `unicefdata_sync, dataflows codelists countries regions forcestata`. The
  help's new "Parsers" section lists each step's parsers. New offline test
  DET-25. `unicefdata_sync` 2.4.0.

- **Codelists honour `forcepython`** (#225). The codelists step had only
  its inline Stata parser and ignored `forcepython`. Now either parser
  reads each codelist's XML into its code lines, and one writer builds
  `_unicefdata_codelists.yaml` from them, so the two parsers give the same
  file. `unicefdata_sync, forcepython` now runs every step with Python.
  The Stata parser now names a code as Python does: the English name, else
  the first Latin-script one, else the code. A code with no English name
  was left out, though `codes_per_list` counted it. On the live codelists
  (8 Dec 2026) the two parsers write the same file, unchanged from before.
  New offline test DET-26. `unicefdata_sync` 2.6.0.

- **The dataflow list, countries and regions: `forcestata` and
  `forcepython` write the same files** (#225). `forcepython` wrote another
  layout for these three files (a `metadata:` header and nested
  `code`/`name` entries, which the country-name reader cannot read), never
  read a dataflow's description, and doubled backslashes in single-quoted
  values. The Stata parser left out a code with no English name. Now each
  parser reads the XML into entry lines and one writer builds each file, as
  for the codelists. Names follow one rule: the English text, else the first
  Latin-script one, else the code. The Stata parser now decodes `&quot;`
  as Python does (it left it encoded). Values are single-quoted, so
  `name: Cause of death` is now `name: 'Cause of death'`; YAML readers see
  the same string. On the live API (9 Dec 2026) the two parsers write the
  same four files (dataflows 46, codelists 5, countries 461, regions 111);
  the Stata parser used to write 460 countries. A parse with no entries now
  fails (r(677)) and writes nothing: the dataflows step wrote an empty list
  with an invented count of 69.

- **`forcestata` with the `dataflows` target is refused** (#225, D1). The
  Stata path for the dataflow index stopped with r(920) on the dataflow
  structures after writing an index with no entries. It is removed: the
  index and schemas are built with Python, and without Python that step
  fails and writes nothing. So `unicefdata_sync, dataflows forcestata`
  stops with r(198) before anything is fetched; name
  `codelists countries regions` instead. New offline test DET-27.
  `unicefdata_sync` 2.7.0.

- **`latest` and `mrv()` keep each series** (#274, item 1), as `circa`
  does, and as Python and R now do. A series is a country, an indicator and
  its values of every dimension present. They grouped by five dimensions
  (sex, wealth, age, residence, maternal education), so `disability(ALL)
  latest` kept one row per country, whichever sorted last; education level,
  ethnic group and a dataflow's own dimensions (`sub_domain` under
  `nofilter`) were collapsed too. Such calls now return more rows. The key
  is `_unicef_circa_key`, which gains `ethnic_group` (as in Python and R),
  the served dataflow's dimensions (`extra()`), and exact variable names.
  New offline test DET-24; shared conformance cases GET-Q13 to GET-Q15.

- **Several indicators keep every digit of their values** (#334). With more
  than one indicator, `value`, `lower_bound` and `upper_bound` were read as
  floats, right to about seven digits: `51.05897903` where the API serves
  `51.058980091922`, and where one indicator, Python and R give the full
  double. The several-indicator import now reads every column as text and
  converts it once to double, as for one indicator (#238); the fallback
  fetches turn a value to text with 17 digits, not the default 10. Values
  for two or more indicators change in their last digits.

- **An explicit `_T` that is not served means the default** (#276, item 1).
  `disability(_T)` on an indicator with no disability total kept `PD` and
  `PWD`; Python and R keep `PD`, the default, as Stata does with no option.
  `age(_T)` likewise kept every age band where the others keep the first
  served of `Y0T4 Y0T14 Y0T17 Y15T49 ALLAGE`. Stata now follows Python and
  R: such a request returns fewer rows. A code other than `_T` that is not
  served still returns 0 rows. New shared selection cases D04 and A05; new
  offline test DET-23.

- **`simplify` applies to long results only** (#278, item 2), as in Python
  and R. After `wide`, `wide_indicators` or `wide_attributes()` it kept a
  fixed list of long columns (`iso3 country indicator period value ...`) and
  dropped the reshaped value columns (`yr2019`, `CME_MRY0T4`, ...), so the
  result had no data. It now leaves a wide result whole.

- **A dimension without its own option defaults to `_T` from the dataflow
  that served the data** (#227; JP, D2, 4 Dec 2026). `ED_FLS_NUM_ITEMS` for
  NGA returned its five `SUB_DOMAIN` rows where Python and R return the `_T`
  one. The dimensions other than sex, age, wealth, residence, maternal
  education, education level and disability were read from the schema of the
  first dataflow guessed from the indicator metadata, before the fetch; for a
  code that metadata does not link to its dataflow the guess was
  `GLOBAL_DATAFLOW`, which has none of them. They are now read from the
  schema of the dataflow that served the data, as in Python. A call whose
  data come from another dataflow than the first guess (`dataflow()` named by
  hand, or a fallback) can now return fewer rows: the `_T` row of each such
  dimension, with the note naming the other values. `raw` and `nofilter`
  are unchanged.

- **An empty result has the core columns, and `r(success)` is 1** (#335,
  #259; JP, D4, 7 Dec 2026). It had no variables, so code written for a
  result with rows (`keep`, `generate`, a merge on `iso3`) failed on it. It
  now has 0 observations and Python's and R's eight columns: `iso3 country
  period geo_type indicator indicator_name value unit`, with `period` and
  `value` double. With `simplify`, the six Stata's `simplify` keeps on a
  result with rows (Python and R keep `indicator_name` where Stata keeps
  `geo_type`). A new helper, `_unicef_empty_long` in `unicefdata.ado`, makes
  it at the early empty exits and, as R does, at the end of every empty long
  result: no row for the requested countries, a selection that matched
  nothing, an exact year list, `latest`/`mrv`/`dropna`, `attributes()`. Not
  in the wide formats, as in Python and R. With `raw`, no columns are added;
  `fromfile()` with a header-only file keeps the file's columns. Code that
  tested `c(k) == 0` for "no data" should test `_N == 0`.
  - `r(success)` is 1 for every answered request, with rows or none. It was
    unset for a result with rows, 1 on three empty exits, and 0 with
    `r(successcode)` 0 on two (a fetch with no rows; `fromfile()` with an
    empty file); those two now set `r(message)` instead of
    `r(fail_message)`. A failure is still 0 with its code.
  - An empty result from an early exit records the query in the `_dta`
    characteristics (indicator, dataflow, countries, years and
    `unicefdata_query_status`), as the help already said (#259); one that
    reaches the end gets the full set a result with rows carries.
  - With `diagnose`, a result that ends with 0 rows for another reason
    (`latest`, `dropna`) is still labelled `indicator_not_found`, now with
    `r(success)` 1. The label predates this change.
  - QA test DET-18.

### Changed

- **yaml v3.0.1 replaces the shipped yaml 3.0.0.** The 17 files in
  `src/y/` and `src/_/_yaml_*` are copied unchanged from the public
  `jpazvd/yaml`, tag v3.0.1 (commit eadaf766), which is what
  `net install` serves. They are identical to the v3.0.1 tag of
  `jpazvd/yaml-dev`. Six files change: yaml.ado, yaml_read.ado,
  _yaml_fastread.ado, _yaml_mataread.ado, yaml.sthlp and
  yaml_whatsnew.sthlp. yaml 3.0.1 reads a quoted value written over several
  lines whole, as PyYAML wraps long values in the metadata files. On the
  shipped indicator metadata (821 indicators) this fixes 25 values:
  - 8 names and 10 descriptions were cut at a continuation line holding
    `: ` (for example GN_SG_LGL_GENARCH ended at "gender equality- Area");
  - 3 names and 4 descriptions kept their quotes.

  No other value changes. The indicator cache's `_parser_version` goes to
  1.0.3, so a frame built in the same session with the old values is parsed
  again (`__unicef_parse_ind_yaml_v2` and `_unicef_load_indicators_cache`
  1.0.3). The version check stayed at `minversion(1.9.0)` here, because
  `_unicefdata_check_yaml` would have run `ssc install yaml, replace`, and
  SSC still serves yaml 1.9.2; #422 (under Fixed) raises it to 3.0.1.

- **yaml v3.0.0 replaces the shipped yaml 1.9.2** (`src/y/`, `src/_/_yaml_*`;
  `yaml_write` was 1.5.1). The 17 files are copied unchanged from the v3.0.0
  tag of `jpazvd/yaml-dev` (develop carried v2.1.0 first). unicefData
  reads its metadata with `yaml read ..., bulk collapse` (the indicator registry), which gives the
  same data as before, checked with `cf`, and never calls `fastread` or
  `yaml write`. What changes for a user who calls `yaml` directly: the
  default parser now reads lines with a backtick or `"'` (r(132) before),
  `''` inside single quotes is one quote, a quoted empty value is a string,
  and list items that are mappings (`- id: X`, as in every dataflow schema)
  are read as such. `fastread` now refuses those items, and flow
  collections, with r(198) instead of returning fewer rows; it still stops
  with r(132) on a backtick or `"'` (2.1.0). In 3.0.0 `fastread` is
  rewritten in Mata and returns the default parser's variables and rows
  (`key value level parent type`) instead of its own layout, so code that
  used its old `field` and `list` variables must change; it now reads those
  lines and list items. A `cache()` hit returns its rows (it returned none),
  and the cache is used only when the options that change the rows match.
  unicefData calls neither `fastread` nor `cache()`. The version check
  (`_unicefdata_check_yaml, minversion(1.9.0)`) accepts 3.0.0.

- **Dataflow order: the spec's resolver, as in Python and R.** For a code in
  the shipped metadata, the metadata's dataflows are now followed by the
  prefix's fallback sequence and `GLOBAL_DATAFLOW` (only the metadata's were
  tried); with `dataflow()`, the indicator's resolved dataflows follow it
  (only `GLOBAL_DATAFLOW` did, without reading the metadata). With several
  indicators, each walks its own list, without trying its first dataflow
  twice. New helper `_unicef_resolve_dataflows` (listed in both `.pkg`
  manifests), checked against `tests/fixtures/resolver_sequences.csv` by QA
  test DET-12. #338.
  - Without `subnational`, the walk skips the subnational dataflows
    (`*_SUBNAT`, `*_SUBNATIONAL`, ...) as fallbacks too, not only as the
    first dataflow: the longer walk would otherwise reach `CME_SUBNATIONAL`
    for every `CME_*` code that lists only `CME`. Python and R have no such
    restriction (JP, 7 Dec 2026).
  - An explicit `dataflow()` is upper-cased before it is tried, as in
    Python and R.
  - `_unicef_prefix_dataflows`, which nothing called after this change, is
    removed from `unicefdata.ado`.

### Metadata

- **`src/_` is built from metadata vintage 2026-12-10** (D7, #234). It
  changes only at a release (`scripts/freeze_metadata.py`), and
  `_/_frozen.yaml`, now in both `.pkg` manifests, names the vintage.
  - Compared with the first vintage (2026-12-06), 2026-12-10 adds
    `dataflows` as a list for every indicator (#286), the 10 Dec 2026 weekly
    refresh and the 46 regenerated dataflow schemas (#305).
  - At the first freeze, the 46 schemas, `_dataflow_index.yaml` and
    `_unicefdata_regions.yaml` differed from before only in timestamps, which
    are now the vintage's own.
  - `_unicefdata_dataflows.yaml` single-quotes every name and description,
    as `unicefdata_sync` writes them. The content is the same.
  - `_unicefdata_sync_history.yaml` records the vintage.
  - `stata/metadata/` is deleted: no code read or wrote it, and no manifest
    shipped it.

- **Dataflows refreshed from the UNICEF API (2026-12-04): 46, was 70.** New:
  `CME_RISK_FACTORS`, `EDUCATION_FLS_NUMERACY`, `EDUCATION_FLS_SUBNATIONAL`,
  `EDUCATION_LG`, `MG_FLOW`, `UNICEF_REGIONS_CLASSIFICATION`, and the three
  `[DRAFT]` `HAZARD_*` flows (listed upstream, no data yet). Indicators in
  the new flows (for example `ED_FLS_NUM_ITEMS`, `ED_LG_READ_GRD_WTD`) now
  resolve without `dataflow()`. Removed: the 31 `CME_SUBNAT_<ISO3>` flows,
  `COVID` and `COVID_CASES`, delisted upstream.
- `_unicefdata_setup` (v2.3.1) installs the 46 current schema files; it
  listed the 33 delisted flows and missed `EDUCATION_LG` and the new flows.
- **Indicator metadata: 821 indicators** (31 new, 6 draft `HAZARD_*` codes
  dropped upstream); 62 dataflow lists updated. Indicators UNICEF no longer
  serves (for example `IM_POL3`, `IM_PCV3`, `GN_IDX`) are now tier 2.
- `PT_FGM` has a new dimension, `PROJ_SCENARIO` (defaults to `_T`).
- **The indicator map (`_unicefdata_indicators.yaml`) is rebuilt from the
  indicator metadata: 821 codes, was 738** (dev #261). `search` now sees all
  821, including the `HAZARD_*` codes, and `info()` gives each of the 83 new
  codes a card (35 have data, for example `ED_FLS_NUM_GAP_SEX`); they have no
  RDM fields until the next RDM sync. The 552 RDM links are kept. Each
  entry's `dataflow` is now the primary dataflow, or `null` for tier-2 codes.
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
  are not dataflows: for each, `unicefdata` tried to install a schema that
  does not exist ("Some files failed to install") and skipped it; that failed
  install is the step behind dev #329. They are removed; the order is
  otherwise kept and nothing is added. The check is in Python's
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

### Changed

- **`unicefdata_sync` exits with an error when a step fails** (dev #223).
  It printed `[OK] Sync complete` and returned 0 whatever happened; failed
  steps were listed only with `verbose`. It now ends with
  `Sync finished with errors:`, naming each failed step and why, for example
  `DataflowIndex (r(601)): Python module requests is not installed`, and
  exits with the first failed step's return code, with or without `verbose`.
  Steps that succeeded keep their files. `unicefdata, sync()` and
  `unicefdata_refresh_all` pass the error on: `unicefdata_refresh_all` now
  stops at its step 1 when that sync fails. `unicefdata_sync` is now v2.3.0.
- A failed download fails its step with r(677): the dataflow list, a single
  codelist, or the indicator codelist. They printed "Failed to download..."
  and returned 0. The codelist step downloads all five codelists before it
  writes, so one failed download no longer overwrites
  `_unicefdata_codelists.yaml` with an empty list; it names the codelists it
  could not get.
- The Python helpers' output is read, not trusted (`shell` returns no exit
  code). A new helper, `_unicefdata_pyhelper_result`, echoes the output and
  fails the step with r(601) when the helper printed a traceback or an
  `Error:` line, never printed its success line, or wrote no output file.
  The dataflow-index step echoed lines with ``di "  `line'"``, which a
  traceback line holding quotes broke, and a stale `_dataflow_index.yaml` from an
  earlier run passed its check. The enrichment step always printed
  "Complete enrichment successful". The `src/_/` copy of the index step
  (v1.1.0) also used `dataflow_index.yaml`, not `_dataflow_index.yaml`.
- `Success: Synced 0 dataflow schemas` now fails the dataflow-index step:
  every schema download failed, and the index lists each dataflow with an
  error.
- When the enrichment fails, the indicator step puts back the
  `_unicefdata_indicators_metadata.yaml` it found. The unenriched file it
  left before was taken by the next sync as a fresh cache, so that sync
  reported success and served it for 30 days.
- `unicefdata_xmltoyaml_py` (v1.3.0) has the parser write a temporary file
  and copies it over the output only when the run succeeded (r(603)
  otherwise). Checking the output file alone let a file from an earlier run
  pass, so a missing Python never fell back to the Stata parser.
- A sync with a failed step no longer writes the sync history, whose date
  drives the 30-day staleness warning.

### Fixed

- **One quoting helper for the YAML the Stata code writes** (#225,
  DET-36, DET-37). The sync's writers held names in Stata macros, so a name
  with a double quote before `'` stopped the dataflows, codelists,
  countries or regions step with "too few quotes" (r(132)), on either
  parser. `unicefdata_xmltoyaml`'s Stata path wrote codes, the agency and
  the list name unquoted, so a code such as `007`, `true`, `null`,
  `2024-01-01` or `-5` read back in YAML as a number, boolean, null or
  date. Now one Mata helper, `_unicef_yaml_scalar()`, writes every value:
  names, descriptions, versions and stamps always single-quoted (`'`
  doubled), as before; ids, codes, the agency and urls quoted only when
  plain YAML would misread them. Its reader, `_unicef_yaml_unscalar()`,
  reads the Python parser's files. The parsers and writers for the
  dataflows, codelists, countries and regions moved to Mata, as the
  indicator list's had. Mata in an ado-file is private to it and the
  package manifest is full, so `_xmltoyaml_parse_lines.ado` carries a copy
  of the helpers; DET-36 fails if the two copies differ. DET-37 writes 24
  hard codes and names and reads them back with PyYAML. On the shipped
  fixtures every file is byte for byte as before, except that lines now
  end with LF on every platform (Stata wrote CRLF on Windows).
  `unicefdata_sync` 2.10.0, `_xmltoyaml_parse_lines` 1.4.0,
  `_xmltoyaml_parse_stata` 1.2.0.
- **One indicator list from both parsers** (#225, DET-35). The sync reads
  the indicator codelist with Python when its XML is over 500 KB, as it is
  today, and with Stata otherwise or when Python fails. The Stata parser
  wrote another `_unicefdata_indicators.yaml`: a list of `- id:` items with
  a name only, no description, urn or parent. Now either parser yields the
  entries and one writer builds the file, keyed by code, with the fields
  and order of Python's file, as the codelists, dataflows, countries and
  regions already are. On the 738-indicator fixture, `forcestata` and
  `forcepython` write the same file apart from `synced_at`. The header is
  now `_metadata:`, as in the other sync files (Python's file had
  `metadata:`); `_unicef_rdm_preserve` reads either. A codelist with no
  indicators fails the step and writes nothing. The texts carry double
  quotes, dollar signs, backslashes and backticks, which Stata macros cannot
  hold safely, so the Stata parser and the writer handle them in Mata; its
  output matches Python's line for line on the fixture.
  `unicefdata_xmltoyaml_py` also counted its items through a macro and
  stopped with "too few quotes" on a text that ends in a double quote; it
  counts in Mata now. `unicefdata_sync` 2.9.0, `unicefdata_xmltoyaml_py`
  1.3.1.
- **The indicator sync adds tiers in any folder, or fails** (#225, SYNC-02).
  The enrichment that adds each indicator's tier and disaggregations read
  two inputs from the output folder only: an indicator-to-dataflow map,
  which no sync step writes, and the dimension values per dataflow. Outside
  the installed folder it printed a note, wrote
  `_unicefdata_indicators_metadata.yaml` without tiers, and the sync
  reported success. Now:
  - its base is the file the step just wrote, which already holds each
    indicator's dataflows from the API, so the map is no longer needed
    (`enrich_stata_metadata_complete.py`: `--dataflow-map` is optional);
  - the dimension values come from the output folder, else the installed
    copy (no extra API calls), and the step prints which;
  - a missing script or input, or a base with no dataflows at all, fails
    the step and keeps the previous file;
  - `suffix()` now reaches this step.
  Live, 10 Dec 2026, into an empty folder: 821 indicators, 500 tier 1 and
  321 tier 2, as in the shipped file. `unicefdata_sync` 2.8.0.

- **The Stata XML parser names indicators as the Python parser does**
  (#225, F9; download plan D2). `unicefdata_xmltoyaml`'s Stata parser
  writes the indicator list whenever Python is missing or fails. On the
  738-code indicator codelist, 43 of its names differed from Python's, and
  the file was not valid UTF-8:
  - it took the first name in any language, so 8 indicators were named in
    Arabic or Spanish; it now takes the English name, else the first
    Latin-script one, else the code, as Python and the other sync steps do;
  - it cut names at 200 bytes: one English name, and one Arabic name
    inside a character, which left the file invalid UTF-8; names are no
    longer cut;
  - it left `&lt;` and `&amp;` encoded (33 names) and squeezed double
    spaces (1 name); entities are decoded and spaces kept;
  - it stripped every quotation mark from the XML before reading it; they
    are kept.
  Now the 738 names equal Python's. `_xmltoyaml_parse_lines` 1.3.0. New
  offline test DET-34.

- **`search()` with `showtier2` or `showtier3` returns the tier-2
  indicators** (#284, decision 6). Tier is assigned on whether an
  indicator has a dataflow, so every tier-2 indicator has none, and the
  search dropped indicators with no dataflow unless `showorphans` or
  `showall` was given. Both options returned the default rows while
  `r(tier_filter)` said tier 2 had been searched. They now also show
  indicators with no dataflow, and `r(show_orphans)` is 1. On `search(a)`:
  499 rows by default, 810 with `showtier2` or `showtier3` (it was 499),
  810 with `showall`. `showorphans` alone still returns the default rows,
  as the help says. `_unicef_search_indicators` 2.2.2. New offline test
  DET-33.

- **`unicefdata, flows` returns its results** (#259, item 2). The `flows`
  branch called `_unicef_list_dataflows` and exited without `return add`, so
  `r(n_dataflows)`, `r(dataflow_ids)`, `r(n_indicators)` and the other
  results the help documents were empty. It now passes them on, as the
  `dataflow()` schema view already did.

- **The hint for a call without `indicator()` downloads data** (#259, item
  4). Under "Data retrieval examples" it offered
  `unicefdata, dataflow(NUTRITION) clear`, which goes to the schema display.
  It now offers `unicefdata, indicator(all) dataflow(NUTRITION) clear`.

- **The help states the default rule in its key notes** (#259, item 3). One
  bullet still said every filter option defaults to `_T`. It now says what
  the defaults table and "Default behavior" say: `_T` where served; else age
  takes the first served of `Y0T4 Y0T14 Y0T17 Y15T49 ALLAGE`, disability
  `PD`, and other dimensions keep every value. New offline test DET-31
  (flows and the hint).

- **`education_level` and `disability_status` have variable labels**
  (#348). The data call labels its standard variables from one list, which
  left out the two dimensions added in 3.0.0, so they kept the raw column
  header (`EDUCATION_LEVEL`, `DISABILITY_STATUS`) as their label. They are
  now "Education level" and "Disability status". Not "Education level (ISCED
  2011)": the codes served include aggregates such as `AGG_3S_H` as well as
  ISCED levels. Python and R have no variable labels to match. New offline
  test DET-30.

- **No doubled commas in "Tried dataflows" or in the saved call** (#351).
  The list of dataflows tried is built joined by ", ", and the not-found and
  request-failed messages replaced every space with ", " again: "Tried
  dataflows: CME,, CME_DF_2021_WQ,, ...". They now show the list as
  `r(tried_dataflows)` returns it, which was already right.
  `_dta[unicefdata_syntax]` added a comma before the options, which already
  begin with the one typed: "unicefdata, , indicator(...)". It now holds the
  call as typed. New offline test DET-29 (a stub `get_sdmx` answering "not
  found" and "refused"). The recorded output of example 10
  (`stata/examples/output/10_result_contents.md`) still shows the old saved
  call until the examples are run again.

- **The default is the first value served, not the last** (#336).
  `_unicef_default_code` ended its search with a bare `exit` inside the
  loop, which Stata reads as `continue`, so it returned the last candidate
  served: age `Y0T4` where `_T` and `Y0T4` are both served, disability `PD`
  where `_T` and `PD` are. Python and R take `_T` there. This held for one
  indicator as well as several. It now leaves the loop at the first.

- **Several indicators: each keeps its own defaults** (#336, conformance
  GET-N02). Section 9 of `unicefdata.ado` chose the defaults over the rows
  of all the indicators together, so a default one indicator serves dropped
  the rows of another; the other dimensions' `_T` (school type and the
  like) dropped even the rows of an indicator without that dimension. With
  `NT_ANT_HAZ_NE2` and `PT_CHLD_Y0T4_REG` for ETH and NGA, Stata returned 2
  rows (`PT_CHLD_Y0T4_REG` only, through the bug above) where Python returns
  20. Now every selection and default is made for each indicator on its own
  rows, which are then appended in the order asked for, as Python and R do.
  Each indicator's other dimensions come from the dataflow that served it
  and its own metadata, and the defaults note is printed per indicator. One
  indicator runs as before. Live after the fix, the three languages return
  the same 20 rows. New offline test DET-28; the three GET-N02 entries leave
  `scripts/gate_expected.yaml`.

- **The yaml check never installs an older yaml, and the indicator parser
  needs yaml 3.0.1** (#422). When the `yaml.ado` Stata found was older than
  required, `_unicefdata_check_yaml` ran `ssc install yaml, replace` first
  and called any install a success, without checking the version it
  brought. SSC serves yaml 1.9.2, so with a minimum above that, a user on
  3.0.0 would have been moved to 1.9.2 with no error. Now the check reads
  each source's `yaml.ado` before installing, skips one older than the
  minimum, and checks again what Stata finds after an install. If nothing
  meets the minimum it stops with r(601) and names the `yaml.ado` it found,
  since a stale copy earlier on the adopath (for example in PERSONAL) is used
  before the one installed in PLUS. The sources are GitHub `jpazvd/yaml` at
  the tag unicefdata ships (v3.0.1), then GitHub main, then SSC.
  `__unicef_parse_ind_yaml_v2` (1.0.4) now asks for `minversion(3.0.1)`, so
  multi-line names and descriptions are read whole; `_parser_version` stays
  1.0.3, as the output is unchanged. The help no longer says
  `ssc install yaml`. New offline test ENV-06 (`test_check_yaml.do`, a core
  suite in `run_qa.py`). `_unicefdata_check_yaml` 1.1.0.

- **A failed Python parser is reported, not passed over** (#225). The
  indicator list goes to Python when its XML is over 500 KB; when Python
  failed, `unicefdata_xmltoyaml` said "Python not available, falling back
  to Stata parser" whatever the cause, and the sync's summary said nothing.
  It now says the Python parser failed, with its return code (the helper
  prints why), and returns it in `r(python_rc)`; `unicefdata_sync` lists
  such steps after its summary, verbose or not, and in `r(python_failed)`.
  The Stata parser still writes the file. SYNC-06 gains TEST 7.
  `unicefdata_xmltoyaml` 2.1.0, `unicefdata_sync` 2.5.0.

- **`labels()` reaches the paged request** (#274, item 2). `get_sdmx`
  fetches data through `__unicef_fetch_paged` (0.3.0), which always asked
  for `labels=id`; `labels()` took effect only for several indicators, or
  when paging failed. `get_sdmx` now passes it on. ERR-10 checks that
  `labels(both)` is in every data request, for one indicator and several.

- **The several-indicator request no longer asks for `startIndex` and
  `count`** (#274, item 4). The API ignores them and returns the whole
  result (checked 8 Dec 2026), so no row past `page_size()` was ever lost,
  but the request suggested otherwise.

- **No help or message says `wide` uses the API's csv-ts format** (#278,
  item 3). It fetches long data and reshapes in Stata. The error for two
  wide formats now reads "Choose one of wide, wide_indicators,
  wide_attributes."

- **`max_retries()` and `version()` reach every request** (#254). None of
  the `get_sdmx` calls passed them on: one indicator, the fallback dataflows
  and the several-indicator fallbacks ran with `get_sdmx`'s own 3 tries and
  version 1.0, so `max_retries(5)` was ignored without a word for the most
  common call. They now pass `retry()` and `version()`.
  `get_sdmx` gains a `version()` option (1.5.0): it read a `version` macro
  that no option set. `page_size()` has no effect: the API returns the whole
  result whatever `count` asks for (checked 8 Dec 2026); the help now says
  so, as R deprecates it. New offline test ERR-10, against a local server
  (`qa/scripts/http_status_server.py`): `max_retries(1)` makes 2 requests to
  the dataflow, `(2)` makes 3, `version(9.9)` reaches the URL. On develop it
  was 4, 4 and 1.0.

- **The several-indicator request no longer retries a 404** (#274, item 3),
  as `get_sdmx`, Python and R do: the same URL answers 404 again. It was
  tried `max_retries()` times with pauses of 1, 2, 4, ... seconds, and
  paused after its last try too; now a 404 goes straight to the fallbacks,
  and no try is followed by a pause it does not need. ERR-10: two indicators
  answered 404 make the same requests with `max_retries(3)` as with `(1)`
  (10 against 6 before).

- **Sync stamps no longer label local time as UTC** (#228). `synced_at` in
  the files the sync writes was Stata's local clock followed by a `Z`, which
  says UTC: on a CET machine a sync at 16:33 UTC was stamped `17:33:04Z`.
  Python and R write real UTC. A new helper, `_unicef_utc_now`, takes UTC
  from Python when Stata's Python integration is set up (`set python_exec`),
  as `retrieved_at` already did, and otherwise writes local time without the
  `Z`, as `retrieved_at` then does too. It replaces the nine copies of the
  old line in `unicefdata_sync`, `unicefdata_refresh_all`,
  `unicefdata_xmltoyaml` and `_unicefdata_sync_ind_meta` (the tenth was in
  the removed standalone `_unicefdata_sync_dataflow_index.ado`). QA test
  DET-22.

- **In a source checkout, `unicefdata` reads the checkout's metadata, not the
  installed copy** (#227). It found its metadata folder with `which`, which
  sets no `r(fn)`, so the path was always empty and the metadata came from
  PLUS, even with the checkout first on the adopath (on the QA laptop, a June
  2026 copy without `ED_FLS_NUM_ITEMS`). `_get_dataflow_direct` (v1.3.1),
  which makes the first guess at the dataflow, read PLUS first in the same
  way. Both now use `findfile`, which follows the adopath, as the resolver
  already did. An installed package reads PLUS as before.

- **First use installs this release's metadata, not the public repo's
  `main`** (D1, #329). `_unicefdata_setup` (v2.4.1) downloaded from
  `unicef-drp/unicefData` `main`, a moving branch that can hold another
  vintage than the package's frozen tree (on 7 Dec 2026 it held 2.4.2's,
  with 71 schemas against 46). It now downloads from the tag of the release
  that shipped the package (`release_tag`, set at each Stata release;
  `scripts/check_versions.py` fails if it is behind `stata.toc`). Until the
  tag is published, setup falls back to `main` and says so, so a first use
  still works; it fails at once, with error 631, when neither answers. On a
  full install it reads the source's `_frozen.yaml` and notes when the
  source's vintage is not the package's.
- **An upgrade replaces the previous release's metadata** (D1). `net install`
  replaces `_frozen.yaml` but not the files setup installed, so an upgraded
  package kept the old metadata. After a full install that wrote every file,
  setup records in `_unicefdata_installed.yaml` the vintage it installed
  and the package vintage it installed for; a setup that skipped or failed
  a file leaves the record alone. `_unicefdata_setup, status` returns
  `r(refresh_needed)`: 1 when neither is the package's vintage, or when
  there is no record, as after any install before this one. Once a session,
  `unicefdata` then replaces the metadata from this release. It does so
  once: the new record names this package, so a source of another vintage
  (`main` before the tag exists, or a deliberate `from()`) is not
  reinstalled every session. Only for metadata installed in PLUS; a source
  checkout on the adopath is left alone. If the update fails, the installed
  files are kept and the message says how to retry; an unreachable source
  fails at its first file and is retried next session. Note that this
  replaces metadata a user refreshed with `unicefdata_sync` before the
  upgrade.
- **A setup that cannot reach its source no longer deletes the installed
  files** (#329). Every copy was `copy ..., replace` straight onto the
  installed file. A refused connection deleted it (checked on Stata 17, 7
  Dec 2026; a missing local folder did not), so a data call that ran setup
  offline left the package without that file. Setup now downloads to a
  temporary file and replaces the installed file only with a complete,
  non-empty one that is not a web page (a captive portal's answer).
- **A data call runs setup only when the schema folder is missing**
  (#329). `__unicef_get_indicator_filters` (v0.7.0) ran
  `_unicefdata_setup, replace` whenever one dataflow's schema was missing,
  so a misspelt `dataflow()` reinstalled every metadata file mid-call. It
  now runs setup only when `GLOBAL_DATAFLOW`'s schema is missing too, with
  the new `schemasonly` option and without `replace`, so nothing installed
  is touched. An unknown dataflow returns 601 at once, with a message that
  it may not be one of the package's dataflows.
- New QA tests DET-15 (two seeded files survive a full setup from a refused
  connection, which deleted them before, and one from a missing folder; the
  vintage record; a setup that skips files leaves it alone; the refresh
  decision for a matching record, another vintage, and another vintage
  installed for this package) and DET-16 (an unknown dataflow returns 601
  without trying setup). The fallback to `main` is not covered offline:
  it was checked against GitHub (Stata's `copy` returns 601 on the tag's
  404, 8 Dec 2026).
- **`countries()` filters after the fetch, as in Python and R** (#209).
  `unicefdata` passed `countries()` to `get_sdmx`, which put the country in
  the key's first position for its single-page fallback, and left it out of
  its paged request. In a subnational dataflow the first position holds
  region codes, so the fallback found no rows for `countries(BGD)` (case
  K02), while the paged request fetched every country. `unicefdata` now
  asks for every country and keeps the requested ones afterwards
  (`_unicef_keep_countries`). It still downloads every country: a request
  filtered by the server is a cross-language decision for the spec (3.1).
- **`get_sdmx, countries()` sends the country in every request** (#209).
  `get_sdmx` (v1.4.0) puts the country where the dataflow's schema puts
  `REF_AREA`, or `ISO3_PARENT` in `HAZARD_*`, whose `REF_AREA` holds admin
  units (first when there is neither, as in `MG_FLOW`), in one key used by
  the paged request, the single-page fallback and the `verbose` display.
  Before, a direct call whose paged request succeeded returned every
  country. Commas, spaces and `+` all separate codes (`"BRA + MEX"` gave
  `BRA+++MEX`), and `countries(ALL)` means every country in any case.
  `__unicef_fetch_paged` (v0.2.0) takes that key (`key()`) and the agency;
  its country filter, which tested a `REF_AREA` variable its import never
  has, is removed. With `verbose` it shows each page's URL.
  `__unicef_get_indicator_filters` reads dimension names with digits: it
  read `ISO3_PARENT` as `ISO`. QA test DET-17, which also runs the
  fallbacks of a one- and a two-indicator call.
- **`get_sdmx, wide` returns its data again** (#389). The paged request
  asks for `format=csv`, the long layout, whatever `wide` asked for, and the
  year rename then read the first data row as the header and dropped it:
  `countries(USA)` gave `yr2020` and 0 rows (MULTI-02, live gate of 8 Dec
  2026). Before #383 the paged request fetched every country, so the test
  saw 798 garbled rows and passed. `get_sdmx` (v1.4.1) now pages `csv`
  only; `wide` sends its one `format=csv-ts` request. That request then
  failed with r(610), as did any single request that answered after the
  paged one failed: the loader read every success as the paged request's
  saved `.dta` and opened the CSV with `use`. It now does so only after a
  paged success. QA test DET-20; MULTI-02 passes live (1 row, 8 Dec 2026).
- **`get_sdmx`'s key has one position per dimension** (#387). `get_sdmx`
  (v1.4.2), called without `filter()`, added one `._T` per dimension after
  the indicator, counting `INDICATOR` and the dimensions before it twice:
  CME, with 4 dimensions, got `.CME_MRY0T4._T._T._T._T` (6 positions),
  `HAZARD_EXPOSURE` 10 positions for 7. `nofilter` padded the same way, and
  `indicator(all)` with `countries()` had two positions too many. Each key
  now has exactly as many positions as the dataflow's schema has
  dimensions. `unicefdata` is not affected: it passes its own key. QA test
  DET-19.

- **The data key puts the indicator where the dataflow's schema puts it**
  (#226). `_unicef_build_schema_key` (v2.2.0), `get_sdmx` and
  `__unicef_fetch_paged` (v0.1.2) put it second, so `EDUCATION_FLS_SUBNATIONAL`
  and `MG_FLOW` (indicator third) answered 404. Each dimension before
  `INDICATOR` now gets an empty position; the key of a `REF_AREA.INDICATOR`
  dataflow is unchanged. The country `get_sdmx` puts in front of the key now
  fills `REF_AREA_ORIG` in `MG_FLOW`, the country of origin. In `MG_FLOW`
  `iso3` is `ref_area_orig`, and `countries()` filters it in the raw and
  several-indicator paths too (new `_unicef_country_var`). The tidy rename
  checks exact names: `ref_area` abbreviated `ref_area_dest`, and the
  rename stopped with r(110).
  `EDUCATION_FLS_SUBNATIONAL` still needs the `subnational` option. New QA
  test DET-13.

- **`countries()` finds a country's regions in the subnational dataflows**
  (#226). `_unicef_keep_countries`, which every country filter uses, also
  keeps a row whose `ref_area_parent` is a requested code, so
  `ED_FLS_NUM_GAP_SEX` for BGD (with `subnational`) returns Bangladesh's
  regions, not 0 rows. `ref_area_parent` is no longer dropped from the
  result. QA DL-15 sends `subnational` with a request that names a
  subnational dataflow (selection case K02).

- **`get_sdmx, dataflow(UNICEF.CME)` finds the dataflow's schema** (#226).
  The schema was looked up under `UNICEF.CME`, agency and all, and never
  found, so the key's lead fell back to `.` (wrong for `MG_FLOW` and
  `EDUCATION_FLS_SUBNATIONAL`) and the miss ran the mid-call
  `_unicefdata_setup, replace` (#329). In QA that left later tests without
  schemas: in the gate's full run, MULTI-02 did, and DET-13 failed. DET-13
  now reinstalls its schemas from the checkout when any is missing.

- **A result of 100,000 rows or more no longer downloads for ever** (#226).
  The API ignores `startIndex` and `count`, so every page
  `__unicef_fetch_paged` asked for was the whole result, and a result of
  `pagesize` rows or more was fetched again and again (`MG_FLOW`, 184,336
  rows: 3.3 GB after 9 minutes). It now stops when a page has more rows than
  asked, or is the same as the first (`datasignature`).

- **`unicefdata, flows` counts all 500 tier-1 indicators in 29 dataflows; it
  showed 481 in 27** (dev #344). `_unicef_list_dataflows` (now v1.6.1) took
  any `word:` line of the indicators metadata for a new indicator, so the
  nested `disaggregations:` and `disaggregations_with_totals:` keys closed the
  real record; where `dataflows:` came after them, the indicator was counted
  with no dataflows. `EDUCATION_LG` and `MG_FLOW` were missing, and
  `NUTRITION`, `ECD`, `PT_CM` and `GENDER` were short. An indicator now
  starts only at two spaces of indentation, as in the card search.
- **`unicefdata search` with `limit()` shows the first codes, as Python and R
  do** (dev #345). `_unicef_card_search` (now v1.1.0) kept the first hits in
  registry order, so `custodian(UNAIDS) limit(5)` left out `HVA_EPI_DTH_ANN`
  and `HVA_EPI_INF_ANN`. Hits are now sorted by code before `limit()`, and
  `r(codes)` lists them in that order.
- **Regenerating the indicator map emptied the descriptions the RDM sync had
  filled** (dev #261). The RDM sync gives a code with no description its RDM
  definition; `_unicef_rdm_preserve` (now v1.1.0), which `unicefdata_sync`
  runs after regenerating the map, kept the regenerated empty description.
  A null or absent description now takes the definition from the previous
  map, as in Python and R; a real description still wins.
- **First-use setup no longer installs metadata from a developer checkout**
  (dev #257). `_unicefdata_setup` (v2.3.2) probed four hard-coded checkout
  paths before the published files, so on a machine where one existed it
  installed that checkout's files, from whatever branch it was on. It now
  uses `from()` when given and otherwise the published files.
  `r(source_type)` is `user` or `remote`; `local` no longer occurs. The
  `unicefdata_sync` help example for `aggregates from()` also showed a
  developer's path; it now reads `from("path/to/unicefData/stata/src")`.
- **`period` is a double** (dev #238). The numeric period was built with no
  storage type, so it was a float: near 2016 a float moves in steps of about
  0.000244, so 2015-12 came out as 2015.9166 and 2019-01 as 2019.0834, where
  Python and R give 2015.9166667 and 2019.0833333. It is now a double, in long
  and in the wide reshapes. `value` and the bounds were already doubles on
  develop. QA test DL-26 checks both.
- **`residence(URBAN RURAL)` and `residence(TOTAL)` returned 0 observations**
  (dev #239). The input check listed `URBAN` and `RURAL` as valid, and the
  syntax comment documented them, but nothing mapped them to `U` and `R`
  before the selection, so they matched nothing. They are now mapped where
  the selections are normalised, in any case, and `TOTAL` means `_T`.
  The help file listed the residence codes as `_U` and `_R`; it now gives
  `U`, `R` and `_T` and the words. Python and R map the same words;
  selection cases R02 and R03 check them on real data.
- **`unicefdata_sync` decodes XML entities in names.** The inline parser
  copied names and descriptions straight from the SDMX XML, so
  `_unicefdata_regions.yaml` carried `UNSDG_LAC: 'Latin America &amp; the
  Caribbean'` while the Python and R trees had `&`. `&amp;`, `&lt;`, `&gt;`
  and `&apos;` are now decoded for dataflow names and descriptions, code
  names and codelist names; the shipped regions file is corrected. The
  `forcepython` path was not affected. (`unicefdata_sync.ado` v2.2.2.)
  New offline QA suite `qa/test_sync_xml_entities.do`, in `run_qa.py`'s core
  set.
- **`unicefdata_sync, dataflows` writes valid YAML.** Dataflow names and
  descriptions were written unquoted, so a name with `": "` or a leading
  `[` (the API's `Foundational learning skills: subnational`,
  `[DRAFT] Hazard exposure`) made `_unicefdata_dataflows.yaml` unreadable to
  any YAML parser and failed the schema check. Both are now single-quoted,
  with `'` doubled, as the codelist writers already did. The codelist header's
  `codelist_name` was quoted but its `'` were not doubled; now they are.
  (`unicefdata_sync.ado` v2.2.1.)
- **`addmeta(indicator_name)` failed with r(130) "expression too long".** The
  branch that accepts indicator-level keys tested them with one `inlist()` of
  ten strings; Stata allows nine after a string first argument, so any
  `addmeta()` list containing an indicator-level key stopped the command.
  `addmeta(indicator_name)` also added nothing: it now fills `indicator_name`
  from the shipped indicator metadata, as Python and R do. New QA test
  META-06.

### Removed

- **A dataflow lookup that never ran** (`_unicef_detect_dataflow_yaml` in
  `unicefdata.ado`). For an indicator the first lookup
  (`_get_dataflow_direct`) does not find, a second one called `yaml read`
  with a syntax yaml has never had (`into()`, no `using`) and indexed the
  result like a Python dictionary. It sat inside `capture`, so it failed
  every time, with any yaml version, and the indicator fell through to
  `GLOBAL_DATAFLOW`, as it still does. No change in behaviour.

- **The standalone `src/_/_unicefdata_sync_dataflow_index.ado`** (plan 3.0.1
  PR 7, part of #225). `unicefdata_sync` never used it: it defines its own
  copy of the program, which is the one that runs. The standalone file was
  an older version that defaulted to the Stata parser where the sync's copy
  defaults to Python, and it did not unescape dataflow names. Removing it
  leaves one copy and frees a place in the package manifests, which Stata
  caps at 100 files (both now list 99). SYNC-06 drops its TEST 5, which
  tested the removed file; TEST 3 still tests the sync's copy.

### QA

- New live test SYNC-07: the two parsers give the same metadata (#225,
  PR 8 of the 3.0.1 plan). `unicefdata_sync, codelists countries regions`
  runs with `forcestata` into one folder under `qa/_synctmp/` and with
  `forcepython` into another; the dataflows list and the indicator list,
  whose targets refuse `forcestata` (D1), run step by step. The new
  `qa/compare_sync_paths.py` reads both folders with PyYAML and compares
  every field but the time stamps; every key and value must read back as a
  string. On 10 Dec 2026 it passed: 46 dataflows, 5 codelists, 461
  countries, 111 regions and 821 indicators the same. `_qa_reload_ado` is
  now defined before the SYNC tests, its first user.

- New offline test DET-22: `_unicef_utc_now` gives a UTC stamp with a `Z`
  within 60 s of Python's clock, or local time without one (`nopython`),
  and no shipped `.ado` adds a `Z` to a stamp (#228).

- New offline test DET-21: the five rows the API served for
  `ED_FLS_NUM_ITEMS`, NGA (8 Dec 2026) keep the `_T` row, from the metadata
  and, for a code the metadata lacks with `dataflow()` named, from the
  served dataflow's schema; with a source checkout ahead of an empty PLUS,
  the first guess reads the checkout's metadata (#227). Shared selection case O02 (spec case
  `GET-O02`) checks the same call live in all three languages.

- New core suite `test_sync_failure.do` (SYNC-06, offline). It checks the
  helper on canned output, the download failures, and the dataflow-index
  step and a whole `unicefdata_sync, dataflows` run against a `python` with
  no `requests` module (a `python.bat` in the working directory; Windows
  only). `run_qa.py` clears `NoDefaultCurrentDirectoryInExePath` when it
  starts Stata, because with it set cmd.exe ignores that `python.bat`.

## [3.0.0] - 2026-12-03 (Stata)

### Breaking changes

An unchanged command can return different observations or return codes.
What to change:

- **`_T` is the default for every dimension where it is served**, also
  those the indicator metadata did not list (ethnic_group, head_of_house,
  the WASH school and facility types). Where `_T` is not served, age takes
  the first of `Y0T4 Y0T14 Y0T17 Y15T49 ALLAGE`: NT_ANT_HAZ_NE2 for ETH gives
  7 observations, not 109. For every value use `ALL` (`age(ALL)`), or `raw`
  for a dimension without an option; `nofilter` applies no default.
- **Return codes:** an unknown country returns rc 0 and 0 observations (it
  was r(111)); an unknown indicator r(677) (it was r(111)). Scripts that test
  `_rc` after `capture unicefdata` need checking.
- **Years with no data return 0 observations, not r(677).** The API answers
  404 when the years match nothing, for an indicator it has, and the command
  reported the indicator as not found. It now runs once more with `diagnose`
  and returns `r(query_status)` `year_not_found` or `year_beyond_range`, with
  `r(available_years)` and `r(nearest_year)`, as Python and R do: for the
  requested countries only (a code with no data keeps `country_not_found` or
  `country_unknown`), with `raw` and `wide` too. The rerun writes no
  `tofile()`, and a bulk download (`dataflow()` alone) is not rerun. QA DL-22.
- **`nofallback` takes effect.** `fallback` and `nofallback` were declared
  as two options, and Stata read `nofallback` as `fallback` turned off: both
  stayed empty and the fallbacks always ran. They are one option now
  (`noFALLBACK`). With `nofallback` only the dataflow asked for is requested,
  for several indicators too: a dataflow that does not serve the indicator
  ends with r(677) (it returned the fallback's data), and so does one that
  does not exist (below; with `noerror`: `r(success)` 0, `r(successcode)`
  677). With
  several indicators, `dataflow()` is now requested for each, as for one (each
  indicator's own dataflow replaced it); without `nofallback` the fallbacks
  still find an indicator it does not serve. QA DL-23.
- **`year()` takes only 4-digit years** (`2020`, `2015:2023`,
  `2015,2018,2020`); anything else ends with r(198) before any request. It
  was sent on and refused by the download step with r(198).
- **`attributes()` that matches nothing leaves 0 observations** (it kept
  every row). It filters the rows the options selected, so comparing
  quintiles needs `wealth(ALL)`: `wealth(ALL) attributes(_T _Q1 _Q5)
  wide_attributes`.
- **A partly unserved list** (`wealth(Q1 Q9)`) keeps the served codes with a
  note; an explicit `_T` where there is no total keeps everything.
- **`nometadata` also drops the RDM display block** (the `rdm_*`
  characteristics are still set).
- **Defaults are applied after the download**: every value of a dimension
  you do not select is requested, so a download can be larger.
- **`raw` applies `countries()` and the selections you make, and no
  default.** It kept every country and then failed with r(110) (the check for
  `wealth` matched `wealth_quintile` by abbreviation); `raw wealth(Q1)` now
  keeps Q1, `raw` alone every value. The same in Python and R.
- **Exact duplicate observations are dropped**, with a note; `keepduplicates`
  keeps them (they were kept). Not under `raw`.
- **An empty result says why without `diagnose` too:** `r(query_status)` and
  `char _dta[unicefdata_query_status]` are `country_not_found` (the indicator
  is served, not for these countries, with a note) or `filtered_to_empty` (a
  selection matched nothing), as in Python and R.
- **`countries()` is applied before the selections**, so the notes on values
  served describe the requested countries only, and an unknown code is
  matched in any case (`bgd` = `BGD`).
- **A `dataflow()` that does not exist ends with r(677)**, "Not Found (404):
  Dataflow 'X' does not exist. List the dataflows with: unicefdata, flows",
  with or without `nofallback`. It was ignored: the fallback dataflows ran
  and returned another dataflow's data. A dataflow with a shipped schema
  exists; for any other, one request to the dataflow endpoint, and only a
  404 is the error. Not checked with `fromfile()`. QA DL-22, DL-23.
- **Years with no data: three statuses, three notes**, the same words as
  Python's and R's warnings:
  - a gap: "NT_ANT_HAZ_NE2: no data for BGD in 2009. There is data for BGD
    in 27 other years (1986-2022); the nearest is 2007." (`year_not_found`);
  - every year asked for is before the first or after the last year with
    data: "...no data for BGD in 2035, which is outside the years with data
    for BGD (1950-2024); the nearest is 2024." (`year_beyond_range`);
  - a valid country with no data in any year: "...no data for FRA in any
    year; other countries have data for this indicator."
    (`country_not_found`).
  With `year()`, the API also answers with other countries' observations
  for those years; `countries()` then left none, and a country with data in
  other years was marked `country_not_found`. The command now reruns with
  `diagnose` and classifies, as for a 404. `r(nearest_year)` is the earlier
  year on a tie, as in Python and R; a year list (`year(2016,2018)`) is
  classified as a list, not as the range between its ends. `year()` is
  checked before the `dataflow()` probe, so a malformed year sends no
  request (QA DL-23). The rerun's note
  was never shown, for a 404 too: the command runs inside `quietly`, and a
  `noisily` inside the rerun does not override its caller's `quietly`. The
  rerun is now called `noisily`, so the note appears, after the rerun's own
  "Fetching page" line. QA DL-15 (C09-C11) reads the notes.
- **Several indicators get the same answer for years with no data.** An
  indicator served, but not in the requested years (or with rows in them
  only for other countries), was skipped without a word, and when every
  indicator was, the command ended with r(677), "Could not fetch data". Each
  is now fetched again without the years, from the same dataflows in turn,
  and classified: its note says `year_not_found`, `year_beyond_range` or
  `country_not_found` in the shared words, and the other indicators' data
  are kept. When none has data in the years: 0 observations, rc 0 and the
  last indicator's `r(query_status)`, as Python returns. A fallback that
  returns rows only for other countries is a miss too: `get_sdmx` returns
  every country's rows in the years (the paged request has no country
  segment), so such an indicator counted as fetched and its rows were
  dropped later without a word. So is a fetch with rows in a year list's
  envelope but none in its years. The classification runs in every mode:
  without `year()` and with `diagnose` it says which country has no data
  (0 observations and `country_not_found` when no indicator has any, not
  r(677)). With `circa` the requests are no longer narrowed to the target
  year, so each indicator's nearest years are kept, as for one indicator.
  An indicator no dataflow serves, or whose request failed, has no reason:
  with no data from the others the command still ends with r(677), or with
  the failed request's code (r(631)), and a failed request is noted.
  `verbose` no longer says "Could not fetch ... (skipped)" for an indicator
  a fallback served. Python and R warn for each indicator too (shared
  cases C15-C19). QA DL-24.
- **Several indicators of different dimensions keep each other's rows.**
  `indicator(NT_ANT_HAZ_NE2 CME_MRY0T4) countries(BGD) year(2018)` returned
  only NT's row: CME has no age, and the default age `_T` dropped every row
  without one. A row with no value in a dimension (an indicator without it)
  is now kept by the selection. Shared case C19.
- **An indicator not found prints the R and Python text** (the dataflows
  tried, a browse link and a search link) instead of a checklist; with no
  indicator, "Either indicator() or dataflow() must be specified."

### Added

- **The user is told when a default drops values.** A note names each
  dimension a default narrowed, the default kept, the other values served and
  how to select them (`sex(F)`, `ALL`, or `raw` for a dimension without an
  option), the same note as Python and R. The old "Disaggregated data
  available" line covered five dimensions, came before the selection and
  marked a value "(Default)" whatever the selection kept. To know the other
  values, the request no longer carries the default `_T`: every value is
  requested, as in Python and R, and the default applied after the fetch.
  QA DL-17.
- **`nometadata` also drops the RDM block**, so the option means the same in
  all three clients: the indicator, dataflow and observations only (the
  `rdm_*` characteristics are still set). The RDM block ends with the RDM
  record's URL, as in Python and R, which now print the same display by
  default. QA DL-18.
- **`keepduplicates`** keeps exact duplicate observations. QA DL-20.
- **Country codes are checked against the shipped country list**
  (`_unicefdata_countries.yaml`, the warehouse's CL_COUNTRY codelist) and
  region list (`_unicefdata_regions.yaml`, CL_WORLD_REGIONS, which has
  `WB_MI` and the `UNDEV_*` codes). A code neither has is still requested and named in a note; when none of the
  requested codes is known and nothing comes back, `r(query_status)` is
  `country_unknown`. `r(message)` says why a result is empty, and with
  `diagnose`, `r(available_countries)` lists up to 20 codes that have data
  (the TODO for this probe in the diagnose block is closed). As in Python and
  R. QA DL-21.
- **`char _dta[unicefdata_retrieved_at]`**: when the data came back, ISO
  8601. In UTC (ending `Z`), as Python's and R's `retrieved_at`, when Stata's
  Python integration is set up (`set python_exec`); otherwise local time,
  without an offset. Python is not started unless the user has pointed Stata
  at it, because starting it fixes `python_exec` for the session.
  `_dta[unicefdata_timestamp]` is unchanged. QA DL-21.

### Changed

- **The default is `_T` wherever it is served, the same in R and Python.**
  NUTRITION indicators defaulted age to `Y0T4`, and when it was not served
  every age band was kept: stunting for `ETH` (`NT_ANT_HAZ_NE2`) returned 109
  rows, the `_T` rows plus 17 month bands, where R and Python return 7 (and a
  note claimed the `Y0T4` default on every NUTRITION call). Defaults are now
  read from the values served, not from `disaggregations_with_totals`: `_T`
  for every dimension, named or not (the schema's `head_of_house`,
  `ethnic_group`, school type, ...); where `_T` is not served, age takes the
  first of `Y0T4 Y0T14 Y0T17 Y15T49 ALLAGE`, disability `PD`, and any other
  dimension keeps every value. One helper, `_unicef_default_code`, used by the
  selection and by `wide_indicators`, whose own filter required age to equal
  `_T` and then kept an arbitrary row.
- **One selection rule for every disaggregation, the same in R and Python.**
  `sex()`, `age()`, `wealth()`, `residence()`, `maternal_edu()`,
  `education_level()` and `disability()` take one code, several (spaces, `+` or
  commas; any case) or `ALL`. Codes not served are dropped with a note listing
  the values served; if none is served the result has 0 observations; `_T`
  where there is no total, like any default, keeps everything. New: commas
  separate codes, a partly unserved list says so (`wealth(Q1 Q9)` dropped Q9
  without a word), and the automatic disability default no longer empties a
  result when `_T` is not served. The seven copies of the filter block are one
  program, `_unicef_select_dim` (inside `unicefdata.ado`, since the manifest is
  full), called `noisily`: under the command's `quietly`, its notes - including
  the old "values present" line - were never shown. QA DL-14.

### Fixed

- **`noerror` returns the failure instead of r(198).** The failure paths
  ended with a bare `return`, which is invalid syntax, so with `noerror` they
  exited with r(198) and `r(success)`/`r(successcode)` never reached the
  caller; an empty `fromfile()` and an empty result ended the same way. They
  end with `exit` now. QA DL-23.
- **Every dimension with a total defaults to it.** Only sex, age, wealth,
  residence, maternal education, education level and disability were collapsed
  to `_T`, so `WASH_SCHOOLS` returned primary, secondary and all schools as
  three rows per year (`WS_SCH_W-I` for `UNICEF_NA`: 78 rows, 52 surplus
  area-years). A dimension the metadata lists in `disaggregations_with_totals`
  now keeps `_T` when `_T` is served. Same rule as Python and R. QA DL-11.
- **An indicator missing from the shipped metadata downloads.** The live
  codelist runs ahead of the shipped metadata (`HVA_ADO_ART_CVG` on 2 Dec 2026),
  and for such an indicator `_unicef_indicator_info` exited 111 and the command
  ended with no message. It now tries the prefix's sequence from
  `_dataflow_fallback_sequences.yaml` (`HVA` -> `HIV_AIDS` ... `GLOBAL_DATAFLOW`),
  as Python and R do. With no metadata, `r(disagg_totals)` was read with `=`,
  which made it `"."`, so no dimension defaulted to `_T` (99 rows for `ZAF`, all
  sexes, against Python's 33); it is now copied as a macro. QA DL-12.
- **A query with no rows returns 0 observations instead of r(111).** The
  sparse step dropped every column of an empty result, and the next
  `varlist *` failed with "variable * not found". QA DL-13.
- **`wide_attributes` without a dimension pivots every disaggregation**, as
  the help's examples and the schema specification say. The option is
  `wide_attributes(string)`, so the bare form arrived empty and the reshape
  was skipped: the data came back long, with no message. The branch for it
  existed but could not be reached. QA EXT-04, which used the bare form and
  passed on `_N > 0`, now checks the columns of both forms.
- **The country notes pointed at `unicefdata, countries`**, which is not a
  subcommand; they now say "ISO3, or an aggregate code (unicefdata
  aggregates, list)".
- **`raw` no longer fails with r(110) or r(111).** `confirm variable` matches
  an abbreviation, so the rename block took `wealth_quintile` for `wealth` and
  `country_notes` for `country`; every such check now uses `, exact`. QA DL-19.
- **Breakdowns came back as totals on a new install** (`wealth(Q1 Q5)`
  returned `_T` rows, or none). The 70 dataflow schemas are not in the package
  manifest, which is at Stata's limit of 100 files, so `net install` never
  installs them; first-use setup ran only when the indicator metadata was
  missing, which `net install` does ship. Without a schema the key was guessed
  as `.IND._T._T._T._T._T`, pinning every dimension to the total. Now:
  - first use runs `_unicefdata_setup` when the indicator metadata or the
    `GLOBAL_DATAFLOW` / `CME` schemas cannot be found anywhere on the adopath
    (a source checkout counts as installed);
  - a dataflow whose schema is missing triggers setup once a session, and the
    lookup finds schemas where setup writes them (`PLUS/_/_dataflows`, not
    `PLUS/_dataflows`);
  - a dataflow with no schema is not given a guessed key: the command says
    how to install the schemas and tries the next dataflow; if none serves
    the indicator it ends with r(677), and with r(601) if no dataflow tried
    had a schema. In development it stopped with r(601) at the
    first such dataflow, before any fallback.
  QA DL-08 (wealth quintiles for `BGD`) passes again; `run_tests.do` installs
  the schemas from the checkout under test.
- **`wide` with `wide_indicators` or `wide_attributes` is refused before the
  download** (r(198)), not after fetching the whole dataflow.
- **`attributes()` follows the selection rule.** It compared the documented
  `_Q1` with the served `Q1` and matched nothing, and a filter matching
  nothing kept every row. Codes are now separated by spaces, `+` or commas, in
  any case, with the underscore optional; codes not served are named; if none
  is, 0 observations remain. The help examples add the `wealth(ALL)` or
  `sex(ALL)` that their pivots need. QA DL-16.
- **`unicefdata aggregates, ... clear` keeps the data in memory when the
  query fails.** `clear` ran before the code was checked, so a typo
  (`members(UNICEF_LACX) clear`) left an empty dataset and r(111). QA META-04.
- **`diagnose` classifies the years for the requested countries**, and with
  `raw` applies the years at all: it classified them over every country
  served (the request is not narrowed to the countries), and with `raw` it
  returned every year. QA DL-21, DL-22.
- **The fallback dataflows work without `year()` for several indicators**
  (`indicator(A B)`): they were sent `start_period(0)`, which the download
  step refused with r(198). They no longer get `wide` either, which returned
  the years as columns with nothing to filter or reshape; `unicefdata`
  reshapes the long data itself, as for the first dataflow.
- **When no dataflow tried has a schema, the command ends with r(601)**, not
  r(677): no request was sent, so the indicator was not "not found".
- **A 404 is not retried.** `get_sdmx` tried a page that answered 404 three
  more times and then reported "host not found" (r(631)); it stops at once
  with r(601), which the caller reads as no data, and the paged download
  imports the 404 page quietly. (The first version of this fix tested the
  paged download's code, but `import delimited` answers a 404 with r(603),
  so it never fired; the plain `copy` that follows answers it with r(601),
  and the stop is now there. #204.)

- **`circa` with a country that has no data returns 0 observations and rc 0**
  (`country_not_found`, as without `circa` and as in Python and R). The
  nearest-year matching ran on the empty dataset after the note and ended
  with r(2000). #208.
- **`circa`: a tie goes to the earlier year**, as `r(nearest_year)` and as
  Python and R. `bysort` ordered tied observations at random.

- **A failed request ends with its own code, not r(677) "not found".** With
  one indicator, every failed request (no connection, a 429, a 5xx) was
  taken as "try the next dataflow", and the command ended with "Indicator
  not found in any dataflow", r(677): a user who was rate-limited was told
  the indicator did not exist. It now ends with the failure's code and
  "Request failed for '...': the server or the connection refused it", as
  Python (`SDMXServerError`) and R (an error) do; with several indicators
  it already did (#204). #207.
- `get_sdmx`, the paged download and the several-indicator request read the
  base URL from `$UNICEFDATA_BASE_URL` when it is set, for QA only (ERR-09).
- **Several indicators without `dataflow()`: the dataflows are named.** The
  summary said "Retrieved 2 indicators from dataflow " with no name, and
  `r(dataflow)` and `_dta[unicefdata_dataflow]` were empty. They now list
  the dataflows that served the data ("CME, NUTRITION" in the summary), as
  Python and R do.
- **`labels()` with several indicators.** The first request always asked for
  `labels=id`, whatever the option said, and a wrong value was not refused.
  It is now sent as given and checked: `id`, `both` or `none`, else r(198).
- Help file: `r(obs_count)` is a macro, not a scalar; `r(nearest_year)` and
  `r(available_years)` are listed; `r(query_status)` lists the year codes.

### QA

- **Shared test cases.** QA DL-15 runs the 50 cases of
  `tests/fixtures/selection_cases.txt` that Python and R run too, the
  error and edge paths included: `r(query_status)`, r(677), the note
  that names an unknown code (read from a log), the variables, `raw`.
  `python scripts/parity.py` runs them in the three languages.
- QA expectations brought in line with intended behaviour: ERR-01 expects
  r(198) (the conflict check's code; the old r(111) came from a `;` in the
  indicator list), ERR-04 0 observations and no error for an unknown 3-letter
  country (as in Python and R; the old r(111) was the empty-result crash fixed
  above), ERR-08 r(677) for an unknown indicator (it is now looked up on the
  server, as the metadata lags new indicators).
- QA DL-15 reads several options per case (`circa;sex` with `2016;ALL`), the
  option `circa` (with `year()`), and `years=`, the whole years of `period`
  (Y01-Y08). CIRCA-04 accepts only rc 0 and 0 observations; it accepted
  r(2000).
- QA ERR-09 (offline): with requests sent to a port that refuses them, one
  indicator ends with the failure's code and "Request failed", not r(677);
  several indicators do not end with r(677) either. ERR-05 (an inverted year
  range, which the API answers with 400) expects an error other than r(677):
  it pinned r(677) "not found". #207.
- QA DL-25 (live): several indicators from two dataflows (CME, NUTRITION)
  set `r(dataflow)`, the char and the summary; `labels(names)` gives r(198);
  `labels(both)` fetches.
- `qa/check_pkg_manifests.py` fails when a manifest lists more than 100 files:
  Stata stops `net install` with "package file too long", r(640). Measured on
  Stata 17 on 3 Dec 2026: 100 entries install, 101 do not, whatever the byte
  size.

## [2.7.0] - not released on its own (ships in 3.0.0) (Stata)

### Added

- **`unicefdata aggregates`** - country <-> aggregate memberships, offline, from
  the shipped `_unicefdata_country_aggregates.yaml` (UNICEF DAPM's
  Country-and-Region-Metadata ETL). `members(CODE)` lists an aggregate's ISO3
  codes, `country(ISO3)` a country's aggregates, `list [agency() type()]` the
  aggregates themselves; each displays a table and sets `r()`, and `clear`
  replaces the data in memory with the same columns Python
  `country_aggregates()` / R `unicefCountryAggregates()` return. Engine:
  `_unicef_aggregates.ado`, one quote-safe Mata parser (values travel via
  `st_sstore()` / `st_local()`, display via Mata `printf`).
- **New `addmeta()` keys** on the same store: `reporting_region`,
  `programme_region` (EAPRO ... WCARO), `wb_region`, `who_region`, and the 0/1
  flags `sids`, `ldc`, `lldc` (missing on aggregate rows). Every classification
  key also creates its `_code` companion (`region_code`, `income_group_code`, ...).
- **`unicefdata, sync(aggregates)`** / `unicefdata_sync, aggregates [from()]` -
  re-fetches the shipped country-aggregates store into `PLUS/_/`, checks it
  (non-empty `aggregates:` / `countries:` blocks, every record complete, counts
  equal to the `_metadata` totals; else r(610)) before replacing the installed
  copy, and warns when it has fewer aggregates. Engine:
  `_unicefdata_sync_aggregates.ado`. Stata twin of R and Python
  `sync_country_aggregates()`. QA **SYNC-05** (sandboxed PLUS).
- QA: **META-04** (offline query surface) and **META-05** (`addmeta` is
  data-driven: Caribbean resolved, `programme_region` populated, aggregate rows
  empty, no `Unknown` for a country).

### Changed

- **Decision-7 helpers complete their data-driven turn.** `_unicef_add_region`
  (now `[, programme generate()]`), `_unicef_add_income_group` and
  `_unicef_add_continent` read the store first through
  `_unicef_aggregates, assign`; the embedded tables are fallback only. `region`
  stays the UNICEF reporting region at its top level and unmatched countries
  still read `Unknown`, but the 12 Caribbean small states now resolve to Latin
  America and Caribbean, Western Europe is no longer split out of Europe and
  Central Asia (matching R and Python), Djibouti and Sudan move to Sub-Saharan
  Africa per the SDMX hierarchy, and `income_group` is the current World Bank
  classification (22 reclassifications against the FY2023 table). Aggregate
  rows are left empty instead of `Unknown`.
- **`geo_type` tags every served aggregate**: the store's codes are unioned
  with CL_WORLD_REGIONS and any REF_AREA that is not a 3-letter ISO code is an
  aggregate (`WORLD`, `AUREC_*`, `SDGRC_*`, `UNICEF_ROSA` were tagged 0).
- `addmeta()` is parsed token by token (`addmeta(income)` still works);
  unknown keys are ignored, named under `verbose`.
- Both package manifests list `_unicef_aggregates.ado` and the store (`F`);
  `_unicefdata_setup` installs the store in its optional group.

### Fixed

- **`countries()` kept no rows for aggregate codes with lower-case letters.**
  The filter compared the served `iso3` with the upper-cased request, so
  `UNSDG_OCEANIAexAUSNZL` matched nothing and the command then failed with
  r(111). The comparison now upper-cases both sides; the rows keep the code as
  published, typed either way. QA test DL-10. Found on 2 Dec 2026 by fetching
  the MCP benchmark's 100 region and grouping questions through all three
  clients.
- **The weekly metadata refresh can pass again, and only for the right
  reasons.** Since 2026-08-18 every run stopped at the partial-fetch guard: 38
  of the 42 dataflows UNICEF lists answer the data query, and the four that do
  not - `HAZARD_EXPOSURE`, `HAZARD_INTENSITY`, `HAZARD_POPULATION` (all named
  `[DRAFT]` upstream) and `PT_CONFLICT` - are registered dataflows with nothing
  published, which the old `retired:` list could not truthfully hold.
  `_retired_dataflows.yaml` now has three enforced blocks (`retired:`,
  `unpublished:`, `delisted:`); the guard lives in
  `.github/scripts/partial_fetch_guard.sh` with a committed self-test, accepts a
  declared loss only when the same run recorded a clean HTTP 404 for it (the
  generator now writes `nodata_dataflows` / `draft_dataflows`, and 404s no
  longer count toward its consecutive-failure abort), asserts
  `successful + failed == discovered` so a generator that stopped early cannot
  pass, and refuses to remove any dataflow that is not declared. Push-triggered
  refresh runs are dry runs; only the Monday schedule or an explicit
  `commit=true` dispatch writes.
- **`PT_CHLD_CONFLICT` moved to tier 2 (`metadata_no_data`)** with
  `unpublished_dataflow: PT_CONFLICT` in all four metadata trees; its dataflow
  answered through the 2026-04-21 vintage and has returned 404 since
  2026-08-18. `tier_counts` are 479/317 in all four trees (three had said
  485/311 against a body of 480/316).
- Corrected the record: the 38-of-42 shortfall was never `COVID_CASES`, which
  had already left the dataflow list and is never queried.

## [2.6.0] - 2026-09-02 (Stata)

`circa` now answers the question it was asked. Two defects made it answer a
different one, and each hid the other.

It could never reach a nearby year. `year(2019)` narrows the request to 2019
alone, and that window was suppressed only for `diagnose` — so when 2019 held no
observation, `circa` had nothing to be *near*, and the option documented as
"find the closest available year" returned nothing at all. Measured before the
fix: `indicator(NT_ANT_HAZ_NE2) countries(BGD) year(2010) circa` came back empty;
it now returns the 2011 survey round.

It also discarded disaggregations. Both the nearest-year sort and the dedupe
that follows keyed on `iso3` × `indicator` × `period`, so a query asking for
`sex(M F _T)` came back with one sex — not fewer rows than requested, but a
different slice, silently. Measured: the same BGD query returned 3 rows without
`circa` and 1 with it. Fixing only the sort would have changed nothing, because
the dedupe immediately below reapplied the narrow key.

### Added

- **The sync surface is now whole across the trio (alignment plan R1/P2).**
  R gains `sync_rdm()` - the `sync(rdm)` twin it never had - fetching its
  four shipped RDM stores from a checkout or the canonical raw tree, erroring
  on zero-fetch and warning (with names) on a partial one. Python's
  `sync_rdm_metadata()` joined the public API and stopped reporting success
  for a zero-matched run; `run_sync` now exits 1 whenever the RDM step failed
  or was skipped, so CI can no longer read a half-done sync as green.

- **Canonical disaggregation grammar (alignment plan G1/G2).**
  `education_level()` and `disability()` are first-class filters
  (`disability_status()` accepted as the long-form alias, conflicting
  spellings refused with r(198)) - completing the cross-language canonical
  set: `sex age wealth residence maternal_edu education_level disability`,
  each pinned to its SDMX dimension. `education_level` (EDUCATION_LEVEL) is
  DISTINCT from `maternal_edu` (MATERNAL_EDU_LVL) - two dimensions, two
  options. User-specified values fail closed like every other dimension;
  the automatic PD/_T disability baseline applies only when the user did
  not ask for a value. Shipped in the same change: Python gains
  `maternal_edu` plus the `wealth`/`disability` short aliases, R gains
  `education_level`/`disability`, and `tests/fixtures/canonical_dims.yaml`
  pins every name and alias to its dimension across the three languages.

- **`sync(rdm)` target.** `unicefdata, sync(rdm)` (and `unicefdata_sync, rdm`)
  re-fetches the shipped RDM reference stores - registry, long-form details,
  vocabulary, reference-only records - into the installed `PLUS/_/` tree via
  the new `_unicefdata_setup, rdmonly` path. This is the honest refresh for a
  stale registry: the SDMX sync targets preserve rdm_* keys
  (`_unicef_rdm_preserve`) but cannot create them. Runs before the 30-day
  staleness gate, which governs SDMX regeneration, not reference stores.
  Zero stores fetched is an error (601) with r() forwarded from setup, and
  path()/suffix() are refused (198) rather than silently ignored - setup
  always writes to the installed tree.
- **`info()` returns the full indicator card.** The info renderer now forwards
  the card assembler's entire r() set - definition, rationale, concepts,
  computation method, limitations, sector/domain, custodian, tags, SDG target,
  classification flags, related indicators, dims, provenance and citation -
  matching the surface `describe` has returned since 2.5.0. One r() contract
  across both commands, aimed at programmatic and LLM/agent use; the rendered
  card is unchanged and the previously documented info() keys keep their
  values.

### Fixed

- **`circa` widens the fetch window.** The year filter is no longer sent when
  `circa` is in play, so the API can return the neighbouring years `circa`
  exists to find. `start_year`/`end_year` still carry the target for the
  matching step; only the request stops being narrowed. Measured cost: 0.6s.
- **`circa` preserves disaggregations.** The nearest-year key now carries
  whichever breakdown columns are present — sex, age, wealth, residence,
  maternal education, unit — so each series keeps its own nearest year. The
  sex-disaggregated query returns 3 rows; the two-country form returns 6.
- **Technical help described a network stack the package does not have.** It
  documented `curl` and `nocurl` options and a `"unicefdata/2.5.0 (Stata)"`
  User-Agent header. No header is sent and neither option does anything —
  fetches go through Stata's own `copy ..., public`. Because the syntax ends in
  a catch-all for legacy options, `nocurl` was absorbed silently rather than
  refused, which is how the claim survived. Verified by execution: both options
  return `rc=0` and change nothing. The section now documents the retry,
  paging-fallback and HTML-error-detection behaviour that does exist.
- **`net install` from `stata/` never shipped the metadata stores.** The root
  `unicefdata.pkg` listed every YAML with `f`, which Stata treats as an
  ancillary file: copied to the working directory by `net get`, ignored by
  `net install`. Only `stata/src/unicefdata.pkg` used `F`. An install from the
  repository root therefore left `PLUS/_/` to the first-run setup, which runs
  only while `_unicefdata_indicators_metadata.yaml` is absent - so a pre-RDM
  `_unicefdata_indicators.yaml` from an earlier install survived every upgrade,
  and `info()` / `describe` reported "No RDM metadata" for indicators whose
  record ships with the package, while the same command run from `src/` (where
  the ado reads the YAML beside it) rendered the full card. Verified on
  Stata 17: `F` installs to `PLUS/_/`, `f` does not. The root manifest is now
  generated from `src/unicefdata.pkg` and is identical to it up to the `src/`
  prefix.
- **An installed tree self-heals a pre-RDM registry.** Once per session, if
  `PLUS/_/_unicefdata_indicators.yaml` lacks the `rdm_synced_at` header the RDM
  sync stamps, the RDM stores are refreshed via `_unicefdata_setup, rdmonly
  replace` (best-effort: a failure degrades the RDM card, never the package -
  and the message names the fix; a "successful" refresh from a pre-RDM source
  is detected by re-scanning the header and called out by source).
  This is what fixes machines already stranded by the manifest bug without any
  user action. Setup's local-repo probe also learned the `F:` drive layout.
- **The sync dispatcher matches words, not substrings.** Any command line
  containing the letters "sync" used to be hijacked into the metadata sync
  (`search(sync)` never reached search), and `force` was read inside
  `forcepython`. The dispatcher now matches word boundaries, validates the
  target against the documented list, and rejects unknown targets with r(198)
  instead of passing them through to a syntax error. Whitespace and empty
  forms (`sync()`, `sync( all )`) route correctly instead of falling through
  to the data path (measured: `sync() dataflow(CME)` used to launch a silent
  full-dataflow bulk download); a bare `sync` (or `force`) inside an option
  VALUE no longer matches (values are blanked before the word scan); and
  `sync(enrichdataflows)`/`sync(fallbacksequences)` keep working as they did
  under the old pass-through.

- **`describe`'s related-indicators table no longer shifts names.** The card
  joins `related_names` with `"; "` positionally aligned to the code list, but
  an RDM name can itself contain `"; "` - `SP_VAC_VAR` carries two - so the
  split consumed the fragments as extra entries and every later row showed the
  PREVIOUS code's name (measured in `describe, indicator(CME_MRY0T4)`: +2
  shift from `SP_POLIO_TRANS` on, `CME_MRM0` labeled with the iCCM text).
  Embedded `";"` is now swapped for `","` at the join, keeping the round-trip
  aligned for any future name. A sweep of all three name stores found exactly
  one poisoned name and one corrupted table today; TEST 42 pins the alignment.
- **`unicefdata, describe(CODE)` works as sugar** for `unicefdata describe,
  indicator(CODE)` - live sessions reach for it by symmetry with `info(CODE)`
  and used to get the generic "specify indicator() or dataflow()" error. The
  generic help now lists the describe subcommand too.
- **The describe footer names remedies that exist.** "(long-form details
  unavailable offline - run unicefdata_sync or retry online)" pointed at the
  SDMX sync, which cannot fetch RDM long-form details; it now points at the
  online one-time download and `unicefdata, sync(rdm)`.

### QA

- **The cross-platform gate finally compares the real trees, and the RDM
  registry is part of it (alignment plan P4/S1).** The 2026-08-19 QA audit
  caught the CI step passing THE SAME directory for both `--python-dir` and
  `--r-dir` - what the summary labeled cross-platform never looked at the
  shipped trees. Fixed, with the real tree paths added to the workflow's PR
  triggers. New `validate_registry_parity()`: every shipped tree's
  `_unicefdata_indicators.yaml` must be the RDM-enriched vintage (>=400
  links, >=50% coverage, header/body agreement) and all trees must carry the
  IDENTICAL `rdm_synced_at` and link count - exact, no tolerance - so a
  refresh that lands in one tree alone cannot merge.

- **`qa/verify_install.do` - acceptance checks for the INSTALLED package.**
  The QA suites test the repo in a sandbox; this script tests whatever `which
  unicefdata` resolves on the machine it runs on. Nine sections: the
  installed-registry guarantee, the full-card r() contract, info()==describe
  value parity, related-names alignment, the describe(CODE) sugar, the
  three-way resolvability contract, sync dispatcher edges, and the footer
  remedies (sync(rdm) is an opt-in section since it writes to PLUS). Proven
  discriminating: all 13 checks pass against the fixed tree, and against a
  pre-fix install exactly the three fixed defects fail (the zipper reports
  "26 codes but 28 names") with everything else green.

- **ENV-03/ENV-04 exist now, and META-03 guards the install.** Both ENV tests
  had been advertised in the suite menu without being implemented (checklist
  4.1c). ENV-03 enforces manifest parity (root pkg = src pkg up to the `src/`
  prefix, every YAML store as an `F` entry, every ado/sthlp listed), ENV-04
  that every listed file exists - engine in `qa/check_pkg_manifests.py`, which
  reports missing tocs/dirs as findings instead of tracebacking into a
  misleading "python missing?" diagnosis. Each records under its own id on
  targeted runs. META-03 proves the sandbox `net install` DELIVERED the RDM
  registry by byte-identity to src (a checksum - stronger than re-validating
  the copy, since a mid-suite self-heal could have repaired the evidence, and
  free of the python dependency). Registry content is gated by a new
  `registry` type in `validate_yaml_schema.py` (RDM header present, >=400
  `rdm_id` links plus a 50%-coverage ratio so the floor cannot decay, and a
  header/body agreement check that coerces quoted counts instead of silently
  skipping them). `run_qa.py` runs both Python engines BEFORE probing for a
  Stata executable - a Stata-less machine still gets them - and their
  `pyvalidators` verdict is required by the gate, so a precheck failure fails
  the run; per-issue output is printed on failure rather than discarded.
- **`tier_counts` header matches the body again (480/316).** The Validate
  Metadata Schemas workflow had been red since 2026-08-30: the COVID_CASES
  legacy reclassification moved indicators tier 1 -> 2 but left the
  `_metadata.tier_counts` header at 485/311. The body is the intended truth;
  the header was the drift.
- **`fixtures.zip` is authoritative again.** `run_tests.do` unpacked the archive
  only when no loose CSV was already present, so a tree holding superseded
  fixtures kept them indefinitely. Consequence: `snap_vaccination_baseline.csv`
  stayed at the January capture (ETH=62, 5-column schema) while the archive held
  ETH=71 with `tol` and `captured` — the WUENIC revision the fixtures README
  documents at length. REGR-01 measured that documented revision as 14.3% drift
  against a fallback tolerance of 0.020 and failed on two branches: a real
  failure against a wrong baseline, which reads as a code regression. The
  archive is now unpacked every run.
- Full suite on Stata 17: **70 run, 70 passed, 0 failed, 0 skipped**, REGR-01
  green at max drift 1.98e-09.

## [2.5.0] - 2026-08-17 (Stata)

`unicefdata, info(CODE)` is now a full indicator card: one screen carrying
UNICEF's Reference Data Management record — definition, numerator and
denominator, method of computation, unit, sector and domain, SDG target,
custodian, data sources, tags, related indicators — beside the dataflows that
serve the indicator and the disaggregations you can actually request, all read
from metadata that ships with the package, so nothing costs a network call. The
card redraws itself to `c(linesize)` (regression tested at 79, 110 and 160),
puts every label, value and narrative body on one column-15 gutter, wraps long
indicator names instead of truncating them, and prints the real dimension codes
from the dataflow schema rather than a hardcoded guess; `verbose` breaks them
out per dimension and the `fullmetadata` link opens the long-form narrative.
Clicking the card's `Fetch:` link now downloads every country rather than the
two-country example it used to suggest. `unicefdata search` gained
reference-metadata filters — `text()`, `sdg()`, `sector()`, `custodian()`,
`tag()`, `type()`, `flags()`, composable, with `limit(0)` for no cap — and
`unicefdata describe, indicator(CODE) saving(card.yaml|card.json)` exports the
whole card, format chosen by the extension and byte-reproducible by default so
exports can be diffed. Stata, R and Python now read the same metadata stores and
apply the same rules, so the same query returns the same card, the same code
lists and the same search result set in each.

### Added

- **`info()` never dead-ends (pass 3d).** `unicefdata, info(CODE)` used to exit
  `r(111)` whenever the SDMX codelist did not carry the code — which is exactly
  the `SP_*` case the card itself rendered as clickable *related* indicators.
  Three-way contract now: in the codelist/registry with no RDM record -> the
  SDMX card + a plain note; in RDM only (`r(has_sdmx)` = 0) -> what RDM knows +
  "No SDMX data available … reference metadata only", with a `Reference only:`
  line in place of `Fetch:`; in neither -> `r(111)` with the search hint, as
  before.
- **Reference-only metadata store** `_/_unicefdata_rdm_reference_only.yaml`
  (107 records, `has_sdmx: false`) — the RDM records for codes named as related
  but carrying no SDMX data. All 178 distinct related codes now resolve
  offline; related-indicator names in `describe` resolve from it too.
  `unicefdata search` keeps the registry as its universe, so these codes stay
  out of results by default.
- **`unicefdata search, dataflow()`** — filter on dataflow **membership**
  (`dataflow(CME)` finds every indicator the CME dataflow carries), exact on the
  id, case-insensitive, AND-composing with `text()`, `sdg()`, `flags()`,
  `sector()`, `custodian()` and `tag()`.
- **`unicefdata rdmrecord, indicator(CODE) saving(f.json|f.yaml) [replace]`** —
  export path A, the raw RDM record. JSON is a plain `copy` of the API payload
  (verbatim); YAML is converted locally in Mata with single-line scalars, so the
  package's own line-oriented YAML readers can consume it. `from()` reads a
  payload already on disk instead of downloading. Path B remains
  `unicefdata describe, indicator(CODE) saving(...)`; the help file documents
  the A/B distinction.
- **SDG digit levels documented** — `sdg(3)` (goal), `sdg(3.2)` (target),
  `sdg(3.2.1)` (indicator) and lettered targets such as `sdg(2.2.2a)`.

### Fixed

- **A codelist code containing SPACES survived neither the card nor the
  export.** `r(dim<i>_codes)` was space-joined and both card writers split it
  with `tokens()`, so `HIV_AIDS.DATA_SOURCE` — which really carries
  `AIDS Indicator Survey 2003-04`, `Multiple Indicator Cluster Survey 2016-17`
  and 87 more multi-word values — exported five codes where the store has one
  (witness: `HVA_PREV_STIGMA`, 89 codes). Codes now travel `|`-joined from the
  schema scan through `r(dim<i>_codes)` to both the YAML and the JSON writer —
  the separator `r(dim<i>_names)` already used, and no SDMX code contains a
  pipe. Only the human `DIM (c1 c2 …)` display string stays space-joined, so
  the cross-language `dims[]` parity fixture is unaffected.
- **Search returned upper-cased codes.** The registry is not all upper-case
  (`TRGT_2030_PV_CHLD_AllPOP_NATPOVL`), so upper-casing the block key made
  `r(codes)` differ from Python's and R's result sets for that indicator, and
  the upper-cased code then missed the SDMX codelist store, whose match is
  case-sensitive. Matching still folds case; the code returned is now the one
  the store spells (`__unicef_rdm_lookup` reports the matched key in
  `r(key)`, and the card adopts it). Asserted over the **whole** store: the
  unfiltered search must return the registry's 738 keys, byte for byte.
- **A supplied filter that normalises to nothing matched the wrong rows.**
  `sector("   ")` returned 552 rows (every record with a non-empty sector),
  `type("  ")` the records with no type at all, `dataflow("  ")` everything —
  each of them a filter that silently dropped itself, the same class of bug as
  the `flags()` and `sdg(.)` fixes. The rule is now uniform for `sector()`,
  `custodian()`, `tag()`, `type()`, `dataflow()`, `sdg()` and `flags()` and
  identical in Python and R: a **supplied** filter that normalises to nothing
  matches **zero** rows; only an absent option is "no filter".
- **The `verbose` URN row broke the card at `linesize 79`.** A URN is one
  ~84-character unbreakable token, so no SMCL paragraph construct can lay it
  out: as a `{p2col}` value it did not fit the second column, SMCL pushed it to
  a line of its own at a deeper indent, and Stata then re-broke that with its
  own `> ` marker — two lines off the card's one gutter. The row is now written
  outside paragraph mode, split by the renderer at the gutter width, so every
  continuation starts in column 15 at any `linesize`. Regression tested on the
  captured render at 79.
- **Exporting an unknown code wrote a `found: false` document.** It now exits
  **111** and writes nothing — not even over an existing file — matching
  Python (`KeyError`) and R (`stop()`): a `found: false` file is not a card.
  A code that *is* in the registry but has no RDM record still exports.
- **`info()` prints the card's REAL disaggregations.** The `Disaggreg.` row was
  built from a hardcoded human-label map because `info()` calls the assembler
  with `nosdmx`, which leaves the card's own `dims[]` empty by construction — so
  it advertised codes that do not exist (`ED_ANAR_L2` showed
  `EDUCATION_LEVEL (L0_2 L1 L2 L3)`; the real codes are
  `GRAD23 ISCED11_02 ISCED11_1 ISCED11_2 ISCED11_3 _T`). The assembler gained
  `disaggs()` and `dimflow()`, so `info()` hands it what it already parsed and
  renders `r(dims)` verbatim; the guess table is gone, from the compact row and
  from the `verbose` breakdown alike.
- **`dims[]` no longer diverges from Python/R.** One source (the shared
  `_unicefdata_dataflow_metadata.yaml`, now shipped in the Python and R metadata
  trees too), one filtering rule (routing dims dropped; restricted to the
  dimensions the indicator records, all of them when it records none — the
  Python/R rule, which Stata did not follow), one order (dimension ids **sorted**
  rather than schema-order) and a `KNOWN_CORRECT_DATAFLOWS` override on the dims
  path, so an override indicator describes the dataflow that is really queried.
  The code cap rose from 200 to 500 and is now shared with Python and R, so a
  capped dimension is capped in all three (`MNCH.DATA_SOURCE`'s 2,878 values are
  reported as a count, never as a partial list). A 27-indicator / 14-dataflow
  parity fixture (`stata/qa/fixtures/card_dims_parity.yaml`) is asserted by the
  Stata, Python and R suites.
- **`unicefdata, info(CODE)` returns the full `r(name)`.** It returned the SDMX
  codelist line, which the line-oriented reader truncates when a long name is
  folded across two physical lines — so `r(name)` stopped at "... attended"
  while the card printed the whole 127-character name. It is now the card's
  resolved (registry) name, with the codelist copy as the fallback.
- **The `(paragraph 1 of N)` annotation is at a fixed column (32)** instead of
  flush right, so successive annotations line up under each other — the locked
  layout-v2 sample, the shipped help example and the Python/R renderers all use
  that column.
- **The `verbose` "Disaggregation details" tail is on the card's gutter.** It
  printed at `_col(4)`/`_col(6)` (leading runs of 3 and 5 spaces) off the single
  col-15 gutter; it is now a `{p2col}` row per dimension — the dimension id in
  column 2, its real codes in column 15 and their labels underneath. The QA
  gutter scan covers the verbose branch too.
- **The related-code dedupe is applied on every surface.** It existed only in
  `info()`; `_unicef_card_related` (so `r(related)` and `r(n_related)` are
  distinct counts) and `describe`'s `_unicef_rdm_related_named` /
  `_unicef_rdm_related_all` now apply the same order-preserving guard, so the
  surfaces cannot disagree about how many related indicators a code has.

### Added


- **One indicator card, many renderers** (RDM roadmap pass 3): new
  `_unicef_indicator_card` assembles everything the package knows about a
  single indicator — offline, from `_unicefdata_indicators.yaml`,
  `_unicefdata_indicator_details.yaml` and
  `_unicefdata_indicators_metadata.yaml` — and returns it as flat `r()`
  macros whose names map one-to-one onto the Python/R card keys:
  `r(code)`, `r(found)`, `r(has_rdm)`, `r(has_details)`, `r(name)`,
  `r(category)`, `r(dataflows)`, `r(definition)`, `r(numerator)`,
  `r(denominator)`, `r(additional_details)`, `r(aggregation_method)`,
  `r(aggregation_population)`, `r(rationale)`, `r(concepts)`,
  `r(computation_method)`, `r(limitations)`,
  `r(sdg_progress_methodology)`, `r(sector)`, `r(domain)`, `r(subdomain)`,
  `r(indicator_type)`, `r(custodian)`, `r(co_custodians)`,
  `r(data_sources)`, `r(tags)`, `r(sdg_target)`, `r(sp_indicator)`, the six
  `r(is_*)` flags, `r(related)` + `r(related_names)`, `r(dims)` /
  `r(dims_all)`, `r(urn)`, `r(api_query)`, `r(rdm_record)`, `r(rdm_id)`,
  `r(rdm_published)`, `r(metadata_vintage)`, `r(retrieved)`, `r(source)`
  and `r(citation)`. `describe`, the `info()` card, `search` and the card
  export are all rendered from this single assembler — no duplicated lookup
  logic. The assembler never errors: an unknown code returns
  `r(found)=0` with `r(message)`. `identity.category` ports Python's
  prefix→category inference (`_dataflow_fallback_sequences.yaml` first,
  then the embedded table), closing the last Stata-side card parity gap
- **`unicefdata search` subcommand** — the richer discovery surface over the
  card store, offline: `text()` (free text over code, name, definition,
  rationale, concepts, computation method, limitations and tags), `type()`
  (exact RBM type), `sdg()` (prefix match), `flags()` (OR-ed, with or
  without the `is_` prefix), `sector()`, `custodian()`, `tag()` and
  `limit()`. Filters AND-compose and matching is case-insensitive —
  identical semantics to Python `search_indicators()` and R
  `unicefSearch()`. Hits print as a table (code as a blue `info()` link,
  name, sector, matched-field snippet) and return in `r(codes)` with `r(n)`,
  `r(n_shown)`, `r(limit)` and the echoed filters. The older
  `unicefdata, search(keyword)` **option** is untouched
- **Indicator card export**: `unicefdata describe, indicator(CODE)
  saving(file.yaml) [replace] [stamp | generated_at(iso8601)]` writes the
  standalone single-indicator card with the same **section order and key
  names** as the Python/R exports — `_metadata` header (`generated_by`,
  `content_type`, `code`, `metadata_vintage`, `rdm_record`, `api_query`, and
  `generated_at` only when asked for), then `code`, `found` and the
  `identity`, `reference`, `long_form`, `taxonomy`, `classification`,
  `related`, `dims`, `links`, `provenance` sections. Absent values and empty
  sections are omitted. Written from Mata `fput()` (quote-safe). The **scalar
  style differs by design** — Stata emits double-quoted scalars with `\n`
  escapes, Python and R emit YAML literal block scalars (`|-`) — so the three
  files load to the same values under PyYAML, `yaml::read_yaml()` and
  `__unicef_rdm_lookup` (which reads both styles) and are interchangeable as
  *input*, but are not byte-identical to each other
- `__unicef_rdm_lookup` gained an optional `indent(#)` so the same parser
  reads a block at any indent level: the shipped files (default `indent(2)`),
  their top-level `_metadata:` header and the card export (`indent(0)`).
  Default behavior is unchanged
- **Display tiering + `fullmetadata`** (RDM roadmap pass 2):
  - The details YAML now preserves paragraph breaks (`\n\n` escapes inside
    double-quoted single-line scalars); `__unicef_rdm_lookup` unescapes `\n`
    to real newlines in Mata (JSON escape order: `\\` handled before `\n`),
    so values reach locals/chars/r() as multi-paragraph text
  - The default post-fetch RDM block and the `info()` card now include the
    four long-form sections (Why it matters, Concepts, Computation method,
    Limitations) showing the **first paragraph** by default with a
    `(paragraph 1 of N — fullmetadata for all)` annotation when more exist;
    new `fullmetadata` option prints all paragraphs; `describe` always
    prints all paragraphs with blank lines between them
- **`info()` card redesign** (locked roadmap layout): one merged card —
  header `CODE — Name` with right-aligned `SDG <target>`, Definition once
  (RDM full text else registry description), `Sector · Type: · Source:`
  line, ASCII flags glyph line (incl. `Countdown2030`/`Custodian` when
  true), Dataflow line, tiered long-form sections, Disaggregations
  compressed to one `DIM (codes)` line (full Values/Codes breakdown moved
  under `verbose`), `Related (N)` with the first 4 codes as blue
  `{stata unicefdata, info(CODE)}` links plus a `+K more` link to
  `describe`, Links line (describe · RDM record · API query as browse
  links), URN printed only under `verbose`, and a closing Fetch usage line.
  SMCL `{p # # #}` wrapping throughout — no manual wraps. Related codes are
  also linkified in `describe` and in the verbose post-fetch block
- **New RDM dataset characteristics** per queried enriched indicator:
  `_dta[rdm_sdg_target_<code>]`, `_dta[rdm_flags_<code>]` (space-separated
  TRUE flags among `sdg sowc covid emergency countdown2030
  unicef_custodian`; omitted when none true), and the full multi-paragraph
  long-form texts `_dta[rdm_rationale_<code>]`, `_dta[rdm_concepts_<code>]`,
  `_dta[rdm_method_<code>]`, `_dta[rdm_limitations_<code>]` (real newlines;
  `rdm_limitations_` caps its code suffix at 16 chars — first 10 + `_` +
  the same 5-digit hash tag). All writes via the quote-safe Mata
  `st_global()` helper; the existing 5 chars are unchanged
- **Country-mapping helpers extracted** (roadmap decision 7):
  `_unicef_add_region`, `_unicef_add_income_group`, `_unicef_add_continent`
  moved from `unicefdata.ado` section 13 to standalone ados under `src/_/`
  (both package manifests updated). `_unicef_add_region` reads the synced
  `_unicefdata_countries.yaml` `region_memberships:` block first (UNICEF
  reporting regions) and falls back to the embedded lists with identical
  behavior; income groups keep the embedded World Bank FY2023 table;
  continents keep the embedded table
- `_unicefdata_rdm_vocabulary.yaml` (classification catalog, indicator
  types, sector taxonomy, custodians, data sources, tags) added to the
  package manifests

### Changed

- **`info()` card layout v2** (RDM roadmap pass 3b) — one gutter, one width,
  facts before narrative:
  - **Every rule is a bare `{hline}`**, which spans `c(linesize)`. v1 drew
    `{hline 70}` while the text wrapped at `linesize`, so in any real window
    the box was visibly narrower than its own contents
  - **One gutter throughout**: labels in column 2, and *every* value and
    *every* narrative body in column 15, via `{p2colset 2 15 15 2}`/`{p2col}`
    for the facts rows and a flat `{p 14 14 2}` for narrative bodies. v1 had
    two competing alignments (a col-15 facts gutter plus a 5-space narrative
    indent) so nothing lined up
  - **The facts block is complete before any narrative**: `Disaggreg.`,
    `Related` and `Links` moved up out of the tail, and the long-form text
    now lives in its own **`Indicator details`** section
  - **`fullmetadata` is a clickable link** in that section header
    (`full text: fullmetadata`), shown once for the whole section instead of
    as unclickable prose repeated per section; the per-section annotation
    shrank to a right-aligned `(paragraph 1 of N)` and appears only when
    `N > 1`. Under `fullmetadata` both disappear
  - **An indicator with no long-form record ends after the facts rule** — no
    empty section header (661 of the 738 registry codes are in this state)
  - Related codes are separated by a literal middle dot rather than plain
    spaces (a run of spaces collapses to one in SMCL paragraph mode, so four
    codes read as one token)
- `unicefdata describe` shares the card's geometry: field rows on the same
  `{p2colset 2 15 15 2}` gutter, long-form paragraphs on a flat
  `{p 14 14 2}` indent, bold section labels, and bare `{hline}` rules
- The API query has been a `{browse}` link rather than a printed URL, and the
  URN is `verbose`-only, since v1; both are now covered by rendered-output
  regression tests

### Fixed

- **`info()` truncated long indicator names** (pass 3b): the card header took
  the identity name from the SDMX codelist store, where PyYAML folds a long
  name across two physical lines and the line-oriented reader keeps only the
  first — `MNCH_ANC4` displayed as "… attended" and lost "at least four times
  during pregnancy by any provider". The header now uses the registry copy the
  card assembler resolved (always one physical line) and **wraps** the name
  into the col-15 gutter, keeping the SDG target right-aligned on the first
  line. Nothing is truncated at any `linesize`
- **Duplicate related indicators** (pass 3b): the RDM API ships repeated
  entries in `relatedIndicators` — 14 of the 85 indicators that carry a
  related list, worst case `CME_MRM0` with 33 entries for 17 distinct codes;
  `MNCH_ANC4` listed `CME_MRM0` twice and so displayed `Related (6)` for five
  codes. Deduped order-preservingly at **sync time** in
  `rdm_client.normalize_rdm`, so the shipped
  `_unicefdata_indicators.yaml` is honest in all three languages at once;
  `_unicef_indicator_info` also dedupes at render time so an older metadata
  vintage still displays and counts correctly
- **`describe` indentation was ragged**: ` Code:` (1 space) sat one column
  left of `  Name:` (2 spaces), and wrapped narrative indented +2 relative to
  its own first line so paragraphs were not rectangular. Both are on the
  card's single gutter now
- **The `dims` contract was a hardcoded label map (pass 3b)**: the card built
  its disaggregation entries from an embedded human-label table
  (`SEX` → `M F`, `WEALTH_QUINTILE` → `Q1-Q5`, `AGE` → `age groups`), so
  `r(dims)` and the card export violated the cross-language
  `{dimension, codes, names}` contract and diverged from Python and R
  (Stata wrote `SEX [M, F]` and `WEALTH_QUINTILE ["Q1-Q5"]` with no names;
  Python/R write `SEX [F, M, _T]` and `WEALTH_QUINTILE [Q1 … Q5, _T]` plus
  names `[Lowest … Total]`). The card now reads the REAL codelist values from
  the same two shipped stores Python and R read —
  `_unicefdata_dataflow_metadata.yaml` (per-dataflow dimension values) and
  `_unicefdata_codelists.yaml` (`CL_<DIM>` labels) — excludes the routing
  dimensions `REF_AREA`/`INDICATOR`/`TIME_PERIOD` exactly as Python does, and
  emits `names` only when at least one label differs from its code. New
  returns carry the contract machine-readably: `r(n_dims)`, `r(dim<i>)`,
  `r(dim<i>_codes)` (space-separated), `r(dim<i>_ncodes)` and
  `r(dim<i>_names)` (`|`-joined). `r(dims)` / `r(dims_all)` keep their flat
  `DIM (codes)` shape but now carry the real codes; `r(dims_all)` lists routing
  dimensions as bare ids. The `info()` card's one-line `Disaggreg.` row is
  unchanged (a compact human rendering by design)
- **Over-long YAML lines were read short and silently corrupted (pass 3b)**:
  Mata's `fget()` caps a line at 32,768 characters and returns the remainder on
  the *next* call, so the six values lines in
  `_unicefdata_dataflow_metadata.yaml` that exceed that (the longest is
  `MNCH.DATA_SOURCE`, 48,177 characters / 2,878 codes) were both truncated
  mid-list — leaking the opening `['` into the first code — and then had their
  continuation pieces re-parsed as if they were new lines. The card's readers
  now assemble a whole logical line before parsing it. Dimensions carrying
  more than 200 codes are data universes rather than disaggregation codelists,
  so they are reported *without* `codes[]` (never a silent partial list) with
  the true count in `r(dim<i>_ncodes)`
- **Card exports were never byte-reproducible (pass 3b)**: the export stamped
  `_metadata.generated_at` from the wall clock on every run, so no two Stata
  exports of the same card were identical and none could be diffed against the
  Python/R exports (neither of which auto-fills it). The stamp is now
  **opt-in**: `unicefdata describe, … saving() stamp` writes a wall-clock
  timestamp and `generated_at(<ISO-8601>)` writes an explicit one; both are
  forwarded through `describe` to `_unicef_card_export`. Default output has no
  `generated_at` and repeat exports are byte-identical
- **`__unicef_rdm_lookup` silently corrupted Python/R exports (pass 3b)**: the
  reader treated every value as a single-line scalar, so a YAML literal block
  scalar (`key: |-`, which is how Python's `card_to_yaml()` and R's
  `.card_to_yaml()` write multi-paragraph long-form values) came back with the
  `|-` indicator glued to the front of the text, its paragraphs collapsed onto
  one line, and every key after the block swallowed (the blank line between
  paragraphs read as "end of block"). The parser now understands block
  scalars: literal `|` and folded `>`, all three chomping indicators
  (`-` strip, default clip, `+` keep), auto-detected body indentation, blank
  lines inside the block, and block values stored verbatim (never unquoted).
  A value that merely starts with `|` or `>` is still read as an ordinary
  scalar. Verified against a Python-written export: `computation_method` reads
  1,882 chars with real paragraph breaks — byte-identical to PyYAML
- **The package version was hardcoded in the export (pass 3b)**:
  `_metadata.generated_by` carried a literal `"2.4.1"` that a version bump
  would have left stale. It is now parsed once from the `*! v` header of
  `src/u/unicefdata.ado` — the single source of truth — with a `dev` fallback
  when the header cannot be read
- **QA assertions could report green without running (pass 3b)**: 105 assertion
  blocks in `stata/qa/test_rdm_describe.do` were written as multi-line
  `if (cond) { di as error … ; local ++n_fail }` blocks, a form that under
  `/e` batch can end the run with "program error: matching close brace not
  found" *after* reporting success. All were converted to one-line calls to a
  `_qa_fail` helper backed by a global counter (101 assertions plus the 4
  metadata-sweep counter blocks); the summary now tallies that global
- **`describe` return parity gap (pass 3)**: `unicefdata describe` now
  RETURNS everything it displays, not just the pass-2 subset — the long-form
  texts (`r(rationale)`, `r(concepts)`, `r(computation_method)`,
  `r(limitations)`, `r(sdg_progress_methodology)`, full multi-paragraph
  strings with real newlines), the classifications it previously only
  printed (`r(sp_indicator)`, `r(is_countdown2030)`,
  `r(is_unicef_custodian)`), the reference extras
  (`r(additional_details)`, `r(aggregation_method)`,
  `r(aggregation_population)`), plus `r(category)`, `r(dims)`, `r(urn)`,
  `r(api_query)`, `r(rdm_record)`, `r(related)`/`r(related_names)`,
  `r(metadata_vintage)`, `r(retrieved)`, `r(source)` and `r(citation)`.
  The pass-2 return names are unchanged, and the flat `r(definition)` keeps
  its no-fallback (RDM-only) semantics so it stays equal to Python's
  `describe_indicator()['definition']`
- `unicefdata, info(CODE)` now propagates the helper's return values
  (`return add`); the `info` r() set was already documented in
  `unicefdata.sthlp` but was being dropped by the subcommand router
- `describe`'s related-indicator list now shows each code with its name on a
  single-gutter line (codes stay blue `info()` links), and the disaggregation
  summary is printed from the card instead of being omitted
- **Partial-failure fix**: the RDM chars (12c) and display blocks (12d) now
  intersect the requested indicator list with the codes actually present in
  the fetched dataset — a failed or skipped indicator no longer gets chars
  or a display block. `fromfile()` requests listing several codes load the
  fixture once instead of dispatching per-indicator network fetches
- **Sync-clobber fix** (incident): `unicefdata_sync` no longer clobbers the
  RDM enrichment when regenerating `_unicefdata_indicators.yaml`. New
  standalone `_unicef_rdm_preserve.ado` re-merges the existing file's
  rdm-schema keys (rdm_id/rdm_code/rdm_published, definition,
  numerator/denominator, aggregation_*, additional_details, sector taxonomy,
  indicator_type, custodian/co_custodians, data_sources, tags, is_* flags,
  sp_indicator, RDM-filled sdg_target, related_indicators, name_*) into the
  regenerated blocks, normalizing the output to the enriched map schema
  (write via Mata, quote-safe); factored standalone so QA exercises the
  merge offline against fixtures

- **RDM reference metadata surface** (Phase 2 of `docs/RDM_INTEGRATION_PLAN.md`):
  - RDM enrichment is **on by default** after every successful fetch (default
    flipped from the opt-in `rdmmeta` draft before release — the `rdmmeta`
    option never shipped and is superseded by this default): for each queried
    indicator with RDM enrichment, `unicefdata` (a) displays a compact RDM
    block per explicitly listed indicator (definition first ~160 chars, sector,
    SDG target, custodian/sources when present, and a `unicefdata describe`
    tip; a fetch with `verbose` shows the fuller block with flags and related
    indicators instead) and (b) attaches RDM reference metadata as dataset
    characteristics — `_dta[rdm_definition_<code>]`, `_dta[rdm_sector_<code>]`,
    `_dta[rdm_domain_<code>]`, `_dta[rdm_custodian_<code>]`,
    `_dta[rdm_sources_<code>]`. New `nordmmeta` option suppresses both the
    display and the chars; `nochar` suppresses the chars only. Indicators
    without RDM enrichment are skipped silently — never an error. Bulk
    downloads (`indicator(all)`) skip the display but still set the chars for
    every fetched indicator with enrichment. Char names respect Stata's
    32-character limit (`-` mapped to `_`; codes longer than 17 chars shortened
    deterministically to first 11 chars + `_` + 5-digit Mata `hash1()` tag,
    collision-free across the registry)
  - New subcommand `unicefdata describe, indicator(CODE)`: formatted RDM metadata
    block (name, definition, sector/domain, custodian, data sources,
    SDG/SOWC/COVID/emergency flags, related indicators, and long-form sections)
    read offline from the enriched local YAML. Long-form texts come from
    `_unicefdata_indicator_details.yaml` (shipped; falls back to a one-time https
    download cached under `PLUS/_/`, same local-then-remote pattern as
    `_unicefdata_setup`). Graceful "No RDM metadata for CODE" path for the ~25%
    of registry indicators without an RDM record
  - New helpers: `__unicef_rdm_lookup.ado` (line parser for the pinned RDM
    enrichment YAML schema) and `_unicef_rdm_describe.ado` (describe display)
  - `_unicefdata_indicators.yaml` refreshed with RDM enrichment (552/738
    indicators matched, synced 2026-08-16); new sibling
    `_unicefdata_indicator_details.yaml` (469 indicators with long-form texts);
    both listed in the package manifests
  - Offline smoke test `qa/test_rdm_describe.do` (batch-run + log scrape)
- **`search, flags()` no longer drops the filter on an unknown name.** A
  `flags()` value that normalised to nothing (e.g. `flags(sowk)`) silently
  dropped the whole flag filter, so the query returned **all 738 records** and
  poisoned AND-composition — while Python and R returned 0 rows. A non-empty
  `flags()` that names no known flag now matches **nothing**, and the
  unrecognised names come back in the new `r(flags_unknown)` so the report
  survives `quietly` (the printed note is still there and now says the query
  matches nothing rather than that the names are ignored). A half-known list
  keeps its known half
- **`search, sdg()` stops at a target boundary.** The prefix had no boundary,
  so `sdg(1)` also matched `16.2.1` / `16.9.1`. The character after the prefix
  must now be a `.` or the end of the target, so `sdg(1)` is Goal 1 and
  `sdg(3)` is all of Goal 3, as `docs/RDM_API_REFERENCE.md` §5.3 specifies.
  Identical fix in Python and R. Note: an exact query for a target with
  lettered children (`sdg(2.2.2)`) no longer matches `2.2.2a`/`2.2.2b`
- **`search, limit(0)` means "no cap"** instead of being clamped to 1,
  matching Python's `limit=0`/`None`. `r(limit)` echoes 0 in that case, and
  `r(n_shown)` equals `r(n)`. The invalid-options message now spells out which
  options accept abbreviations (`cust`, `l`, `meta`, `ver`) and which must be
  written in full
- **`describe, saving()` behaves identically on both branches.** On the
  no-RDM branch the export ran under `capture noisily`, so a failed write
  exited 0 and never set `r(saving)`; both branches now propagate the export
  failure and return `r(saving)` when a file was written
- Search universe confirmed to be the **card store**
  (`_unicefdata_indicators.yaml`, 738 records) — the same file Python and R
  now search, so `search, text()` returns identical result sets in the three
  languages (`climate` 0, `heatwave` 0, `exposure` 5 everywhere; unfiltered
  738 everywhere). Codes that live only in the wider SDMX codelist (the
  `HAZARD` / `CLIMATE_*` hazard-layer family) have no card and are correctly
  unreachable from search

## [2.4.1] - 2026-04-20 (Stata)

### Fixed

- `build_dataflow_metadata.py` now sets `Accept-Language: en` via
  `urllib.request.Request` on all SDMX API calls — prevents non-English
  indicator names in Stata's YAML metadata generated by the weekly sync
  (fixes #45)
- Weekly metadata-sync GitHub Actions workflow stabilised: stash guard
  prevents the recurring `git checkout` conflict; issue-creation dedup
  prevents repeated failure tickets (fixes #65 #66 #68 #69 #75 #80)

## [2.4.0] - 2026-03-26 (Stata)

### Added

- **`diagnose` option**: New option for `unicefdata` that classifies empty results via `r()` return scalars:
  - `r(query_status)`: One of `ok`, `year_not_found`, `year_beyond_range`, `country_not_found`, `indicator_not_found`
  - `r(available_years)`: Space-separated list of years with data for this country+indicator
  - `r(nearest_year)`: Closest available year to the requested year
  - `r(message)`: Human-readable explanation
- When `diagnose` is set, year filters are applied client-side (avoids SDMX API 404 quirk on survey dataflows: NUTRITION, MNCH, EDUCATION)
- Cross-language parity with Python (`diagnose=True`) and R (`diagnose = TRUE`)

### Changed

- Without `diagnose`, behavior is unchanged — year filters are sent to the SDMX API server-side for performance

## [2.3.0] - 2026-02-18 (Stata)

### Added

- **Discovery caching**: Frame-based session caching for indicator search (Stata 16+). YAML metadata parsed once, subsequent `search()` calls near-instantaneous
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

## [2.2.1] - 2026-02-18 (Stata)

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
