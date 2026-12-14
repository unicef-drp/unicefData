# Roadmap

Planned improvements to unicefData in Python, R and Stata, by release.
Each change lands in all three languages unless the item says otherwise.

Updated 14 December 2026. To suggest a change, open an issue on
[unicef-drp/unicefData](https://github.com/unicef-drp/unicefData/issues).

<!-- Maintainers: each item carries its tracking issue in the development
     repository ("dev #N") in an HTML comment. Update this file when one opens or closes;
     the dev milestones v3.0.0, v3.1.0, v3.3.0 and v4.0.0 mirror its sections
     (3.2.0 had no milestone; its issues are listed in CHANGELOG.md). -->

## 3.0.0: released 3 December 2026

The release that makes every empty result say why. It also includes:

- **A failed request is reported as a failure.** Python raises
  `SDMXServerError` (or `SDMXUnavailableError` for a 503) instead of
  returning an empty table; Stata ends with the request's own error code
  instead of r(677) "not found". <!-- dev #207 -->
- **`circa` behaves the same in all three languages**: the nearest year
  for each series, whatever years were asked for. <!-- dev #208 -->
- **Python's `describe_indicator()` prints the indicator's record**, as R
  and Stata do. <!-- dev #210 -->

## 3.1.0: released 10 December 2026

Planned as 3.0.1 and numbered 3.1.0 because some of these fixes change
what an unchanged call returns. What the release contains is in
[CHANGELOG.md](../CHANGELOG.md).

- **Two new dataflows can be queried.** Requests to
  `EDUCATION_FLS_SUBNATIONAL` and `MG_FLOW` failed in all three languages:
  the request assumed the indicator is the second dimension, and in these
  dataflows it is the third. The request now follows each dataflow's own
  dimension order. <!-- dev #226 -->
- **Stata: the total by default for every dimension.** For an indicator
  with a dimension the command has no option for, Stata returned every
  value where Python and R return the total (five rows instead of one for
  `ED_FLS_NUM_ITEMS`). It now returns the total too. <!-- dev #227 -->
- **Stata: sync times in real UTC.** The metadata files Stata writes were
  stamped with local time marked as UTC. <!-- dev #228 -->
- **One copy of each metadata file.** Stale and duplicate copies are gone;
  the refreshes write the root `metadata/current` tree, and the package
  trees change only at a freeze. <!-- dev #229 -->
- **Stata: `countries()` filters after the fetch,** as in Python and R; the
  paged download's country filter never applied. <!-- dev #209 -->
- **No test is skipped without notice.** The local gate runs the live
  cascade tests, unpacks R's regression fixtures and compares every skip
  with a list of expected ones; `unicefdata_sync` exits with an error when
  a step fails. <!-- dev #223 -->
- **Stata's metadata sync: one result from either parser.** Every step
  honours `forcestata` and `forcepython` or refuses them (r(198)), and both
  parsers yield the same indicator list. <!-- dev #225 -->

## 3.2.0: released 14 December 2026

A minor version, as 3.1.0 was: these changes alter what an unchanged call
returns. The additions planned as 3.2.0 move to 3.3.0. What the release
contains is in [CHANGELOG.md](../CHANGELOG.md):

- **Subnational dataflows need `subnational`** in Python and R, as in
  Stata; `ED_FLS_NUM_GAP_*` and `ED_FLS_READ_GAP_*` (first dataflow
  `EDUCATION_FLS_SUBNATIONAL`) now need it.
- **No wide format merges observations,** in all three languages; a new
  `wide_dimensions` format pivots any dimension.
- **Several indicators, some with no rows:** the others' rows and the
  status `partial`, with each missing one's status.
- **Warnings with a code** (`filter_not_served`, `circa_year_used`,
  `no_total_served`, `source_priority_used`, ...) kept with the result.
- **`latest`, `mrv` and `circa`** keep every row of the period they choose
  and prefer the custodian's preferred source of a year.

## 3.3.0: additions that break nothing

- **The same name for the aggregate type.** R's `type=` and Python's
  `agg_type=` will both be accepted in both languages, and R will take a
  vector, as Python does. <!-- dev #211 point 2 -->
- **Stata leaves missing metadata empty.** In the added metadata columns,
  Stata writes "Unknown" where Python and R leave the value empty; it will
  write an empty string. This changes values, so it may move to a major
  release. <!-- dev #211 point 3 -->
- **Which reason wins when a selection matches nothing.** A line in
  [QUERY_STATUS_CODES.md](QUERY_STATUS_CODES.md) saying that
  `filtered_to_empty` takes precedence over a year or country reason.
  <!-- dev #211 point 1 -->
- **A schema version in the metadata files.** Every metadata YAML carries
  `metadata_schema_version`, with a written deprecation policy and a
  function that returns it, so tools built on unicefData can check the
  format instead of guessing. <!-- dev #102 -->
- **A vintage stamp on every indicator.** Each indicator's metadata says
  which snapshot it came from, so a value can be checked as current
  without a second lookup. Builds on `list_vintages()` and
  `compare_vintages()`. <!-- dev #101 -->
- **A typed dataflow object.** `dataflow(id)` returns the dataflow's
  dimensions and attributes as typed fields instead of nested
  dictionaries. <!-- dev #103 -->

## 4.0.0: breaking changes

- **A typed result from `unicefData()`.** Today the query's status, the
  dataflow used and the retrieval time are attached to the table as
  attributes, which are lost when the table is merged, reshaped or saved.
  The typed result keeps them, and adds what is missing: the dimensions
  in the response and those available, whether the result was truncated,
  the vintage and the schema version. A switch keeps the plain table for one
  major cycle. Python first; R and Stata to follow in their own form.
  <!-- dev #198 -->
- **Metadata in Spanish, French and Arabic.** The UNICEF API serves names
  and descriptions in four languages; unicefData keeps only English. Each
  metadata file will be split by language (`_unicefdata_indicators.es.yaml`
  and so on), falling back to English field by field. The unsuffixed
  English files stay for one minor cycle. <!-- dev #119 -->

## Order

The schema version comes first: the vintage stamp and the typed dataflow
use it, and the typed result in 4.0.0 needs all three.
