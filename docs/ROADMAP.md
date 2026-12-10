# Roadmap

Planned improvements to unicefData in Python, R and Stata, by release.
Each change lands in all three languages unless the item says otherwise.

Updated 10 December 2026. To suggest a change, open an issue on
[unicef-drp/unicefData](https://github.com/unicef-drp/unicefData/issues).

<!-- Maintainers: each item carries its tracking issue in the development
     repository ("dev #N") in an HTML comment. Update this file when one opens or closes;
     the dev milestones v3.0.0, v3.1.0, v3.2.0 and v4.0.0 mirror its sections. -->

## 3.0.0: released 3 December 2026

The release that makes every empty result say why. Python 3.0.0 is on
PyPI; the R (CRAN) and Stata (SSC) updates follow. It also includes:

- **A failed request is reported as a failure.** Python raises
  `SDMXServerError` (or `SDMXUnavailableError` for a 503) instead of
  returning an empty table; Stata ends with the request's own error code
  instead of r(677) "not found". <!-- dev #207 -->
- **`circa` behaves the same in all three languages**: the nearest year
  for each series, whatever years were asked for. <!-- dev #208 -->
- **Python's `describe_indicator()` prints the indicator's record**, as R
  and Stata do. <!-- dev #210 -->

Still open from 3.0.0: the weekly metadata refresh does not yet pass on
the main branch. <!-- dev #199, #215 -->

## 3.1.0: fixes

Planned as 3.0.1 and numbered 3.1.0 because some of these fixes change
what an unchanged call returns. What the release contains is in
[CHANGELOG.md](../CHANGELOG.md).

- **Two new dataflows can be queried.** The December 2026 metadata lists
  `EDUCATION_FLS_SUBNATIONAL` and `MG_FLOW`, but requests to them fail in
  all three languages: the request assumes the indicator is the second
  dimension, and in these dataflows it is the third. The request will
  follow each dataflow's own dimension order. <!-- dev #226 -->
- **Stata: the total by default for every dimension.** For an indicator
  with a dimension the command has no option for, Python and R return the
  total and Stata returns every value (five rows instead of one for
  `ED_FLS_NUM_ITEMS`). Stata will return the total too. <!-- dev #227 -->
- **Stata: sync times in real UTC.** The metadata files Stata writes are
  stamped with local time marked as UTC. <!-- dev #228 -->
- **One copy of each metadata file.** The repository holds stale and
  duplicate copies, and test runs rewrite some of them. The three package
  folders become the only source. <!-- dev #229 -->
- **Stata: the country filter in the paged download.** It never applies,
  so the request fetches every country and the filtering happens later.
  Results are correct today. The fix either removes the dead code and
  makes the verbose URL show what is actually sent, or makes the filter
  work so one-country requests are smaller and faster. <!-- dev #209 -->
- **No test is skipped without notice before a metadata update.** Ten
  Python tests check, against the live API, that a request with no data in
  its first dataflow comes back empty by default and finds the data in the
  next dataflow with `cascade_on_empty=True`. They depend on each
  indicator's dataflow list, but nothing runs them today. And R's
  regression tests run only when their stored reference data has been
  unpacked first, which CI does and a local run does not. One documented
  local command will do both before any change to the shipped metadata,
  and a missing reference file will fail the R tests instead of skipping
  them. <!-- dev #223 -->
- **Stata's metadata sync: both ways tested, and the same result in all
  three languages.** Stata can build its metadata files with its own
  code or with the Python helper scripts. Several steps ignore that
  choice today, and no test compares the two. A test will run both and
  compare the files. A new check will build the metadata in Python, R
  and Stata and compare the content, not only the counts.
  <!-- dev #225 -->

## 3.2.0: additions that break nothing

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
