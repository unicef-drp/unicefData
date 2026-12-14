# YAML File Schema Reference

> The fields of the metadata YAML files the unicefData packages ship (R, Python,
> Stata). Checked against the 3.0.0 package trees on 5 Dec 2026.

Which files exist, where each tree lives and how to regenerate them is in
[METADATA_GENERATION_GUIDE.md](METADATA_GENERATION_GUIDE.md). This page
gives the shape of each file. Paths below are file names; in the Stata tree
(`stata/src/_/`) the schema folder and index are `_dataflows/` and
`_dataflow_index.yaml`, in Python and R `dataflows/` and `dataflow_index.yaml`.

---

## File inventory

| File | Size | Records | Section |
|------|------|---------|---------|
| `_dataflow_fallback_sequences.yaml` | 8 KB | 32 prefix keys | [1](#1-_dataflow_fallback_sequencesyaml) |
| `_unicefdata_indicators_metadata.yaml` | 415 KB | 821 indicators | [2](#2-_unicefdata_indicators_metadatayaml) |
| `_unicefdata_indicators.yaml` | 559 KB | 821 indicators | [3](#3-the-rdm-stores) |
| `_unicefdata_indicator_details.yaml` | 396 KB | 469 indicators | [3](#3-the-rdm-stores) |
| `_unicefdata_rdm_reference_only.yaml` | 145 KB | 142 indicators | [3](#3-the-rdm-stores) |
| `_unicefdata_rdm_vocabulary.yaml` | 27 KB | 9 vocabularies | [3](#3-the-rdm-stores) |
| `_unicefdata_regions.yaml` | 5 KB | 111 regions | [4](#4-_unicefdata_regionsyaml-and-_unicefdata_countriesyaml) |
| `_unicefdata_countries.yaml` | 15 KB | 458 countries | [4](#4-_unicefdata_regionsyaml-and-_unicefdata_countriesyaml) |
| `_unicefdata_codelists.yaml` | 19 KB | 5 codelists | [5](#5-_unicefdata_codelistsyaml) |
| `_unicefdata_country_aggregates.yaml` | 117 KB | 155 aggregates, 249 countries | [6](#6-_unicefdata_country_aggregatesyaml) |
| `_unicefdata_dataflows.yaml` | 10 KB | 46 dataflows | [7](#7-dataflows) |
| `dataflow_index.yaml` | 5 KB | 46 dataflows | [7](#7-dataflows) |
| `dataflows/<ID>.yaml` | 1-14 KB each | 46 files | [7](#7-dataflows) |
| `_unicefdata_dataflow_metadata.yaml` | 352 KB | 42 dataflows | [8](#8-_unicefdata_dataflow_metadatayaml) |
| `unicef_indicators_metadata.yaml` (Python, R) | 255 KB | 821 indicators (R: 733) | [9](#9-unicef_indicators_metadatayaml-python-and-r) |
| `_indicator_dataflow_map.yaml` (Stata) | 64 KB | 731 indicators, 40 dataflows | [10](#10-stata-only-files) |
| `_retired_dataflows.yaml` (Stata) | 11 KB | 1 retired, 4 unpublished, 32 delisted | [10](#10-stata-only-files) |
| `_unicefdata_sync_history.yaml` (Stata) | 1 KB | one entry per sync | [10](#10-stata-only-files) |

---

## Headers

There is no single header format. Most files open with a `_metadata` block:

```yaml
_metadata:
  platform: string        # the language that wrote the file ("python", "Stata", "all")
  version: string         # header format version, e.g. "2.0.0"
  synced_at: string       # ISO 8601 timestamp of the sync
  source: string          # API endpoint or upstream source
  agency: "UNICEF"
  content_type: string    # e.g. "indicators", "countries", "dataflows"
  total_<things>: integer # record count
```

The exceptions:

- `_unicefdata_indicators_metadata.yaml`, `unicef_indicators_metadata.yaml`,
  `_dataflow_fallback_sequences.yaml` and `_indicator_dataflow_map.yaml` use
  `metadata:` (no underscore).
- `dataflow_index.yaml` and `_retired_dataflows.yaml` put their header keys at
  the top level (`metadata_version`, `synced_at`, ...).
- `dataflows/<ID>.yaml` has no header; its top-level keys are the dataflow's own.

The RDM stores add `rdm_*` keys to their header (`rdm_synced_at`,
`rdm_matched`, `rdm_unmatched`, ...).

---

## 1. `_dataflow_fallback_sequences.yaml`

**Purpose:** for each indicator-code prefix, the dataflows to try in order
after the indicator's own dataflows in the metadata.

**Generated, not edited (since 1.2.0):** `spec/tools/make_fallback_sequences.py`
writes all four copies from the shipped files: the series-key map
`_indicator_dataflow_map.yaml` (which dataflows hold each code), the dataflow
schemas and the indicator metadata. `--check` exits 1 when a copy differs,
`--report` prints what each rule did. To change a sequence, change the script's
rules or its `BASE`, and run it.

```yaml
metadata:
  version: "1.2.0"
  created: "2026-01-12"
  last_updated: "2026-12-06"
  generated_by: string       # the script
  evidence: string           # the map: date, code count, sha256
  schemas: string
  author: string
  description: string
  rules: string              # R1-R6, one line each
  changes: string

fallback_sequences:
  <PREFIX>:                  # CME, ED, PT, COD, WS, IM, ... and DEFAULT
    - <dataflow_1>           # tried first
    - <dataflow_2>
    - GLOBAL_DATAFLOW        # always last

dataflow_categories:         # groupings for diagnostics
  <CATEGORY>:                # MORTALITY, HEALTH, EDUCATION, WASH, ...
    - <dataflow>
```

Example:

```yaml
fallback_sequences:
  CME:
    - CME
    - CME_DF_2021_WQ
    - CME_SUBNATIONAL
    - CME_COUNTRY_PROFILES_DATA   # added from the map (R2): holds 41 CME codes
    - CME_RISK_FACTORS            # added from the map (R2): holds 2
    - GLOBAL_DATAFLOW
  SH:                             # new (R4): 34 SDG codes, held by CHILD_RELATED_SDG
    - CHILD_RELATED_SDG
    - GLOBAL_DATAFLOW
  DEFAULT:
    - GLOBAL_DATAFLOW
```

Conventions:

- Every sequence ends with `GLOBAL_DATAFLOW`.
- Every name is a dataflow with a schema in `dataflows/` (`_dataflows/` in
  Stata). Until 1.1.0 the file named 37 that are not, which the clients
  requested and skipped (#349). `python/tests/test_fallback_sequences.py`
  checks this, and that the four copies of the file are identical.
- The key is the code's prefix: the text before the first `_`, or the whole
  code when it has none. `DEFAULT` applies when no key matches. How the
  sequence joins the indicator's own dataflows: the spec's `resolver`
  ([ARCHITECTURE.md](ARCHITECTURE.md)).

The rules (the script's docstring gives the reason for each):

1. **R1** The hand-written sequences (1.1.0) keep their names and order, so
   no code that had a sequence gets a different first dataflow.
2. **R2** Each sequence gains, before `GLOBAL_DATAFLOW`, the dataflows that
   hold codes of its prefix in the map and are not listed yet, most codes
   first.
3. **R3** Subnational dataflows (id contains `SUBNAT`) are not added. No code
   needs one to be reached, and whether a national request that falls through
   to one returns subnational rows has not been checked live.
4. **R4** A prefix with no sequence gets one when the map holds codes with it
   that contain a `_`. A code with no `_` is its own prefix, so a sequence for
   it would be an entry for one code; the 33 such codes get none.
5. **R5** A sequence for a prefix no code has is dropped (`ECO`, whose codes
   are `ECON_*`, and `COVID`).
6. **R6** Only dataflows with a schema; `GLOBAL_DATAFLOW` last; `DEFAULT` is
   `GLOBAL_DATAFLOW` alone.

Who gains: for every code in the metadata, the metadata already lists exactly
the dataflows the map holds it in, and those are tried first. So the sequences
matter for codes outside the metadata: the API serves 231 such codes (#263),
and the codelist publishes new ones before the next sync. With 1.1.0 none of
the 231 had a dataflow that holds it in its list; with 1.2.0, 198 do (the 33
others have no `_`). For a code in the metadata whose own dataflows return
nothing, the walk now tries up to two more dataflows, which by the map do not
hold it.

---

## 2. `_unicefdata_indicators_metadata.yaml`

**Purpose:** the full `CL_UNICEF_INDICATOR` codelist, enriched with dataflows,
tier and disaggregations. Used for discovery (`search`, `info`, the indicator
lists), dataflow detection and disaggregation checks.

```yaml
metadata:
  platform: string
  version: "2.1.0"
  synced_at: string
  source: "UNICEF SDMX Codelist CL_UNICEF_INDICATOR"
  agency: "UNICEF"
  content_type: "indicators"
  url: string                       # the codelist URL
  last_updated: string
  description: string
  indicator_count: integer          # 821
  total_indicators: integer         # 821
  indicators_with_dataflows: integer
  orphan_indicators: integer        # no dataflow mapping
  dataflow_count: integer
  tier_counts:
    tier_1: integer
    tier_2: integer
    tier_3: integer
    tier_4: integer

indicators:
  <INDICATOR_CODE>:
    code: string                    # same as the key
    name: string
    description: string             # may be ""
    urn: string                     # SDMX URN
    parent: string                  # (optional) parent code
    dataflows: [string]             # (optional) dataflows that carry it,
                                    # a list even for one (see below)
    tier: integer                   # 1 or 2
    tier_reason: string             # see the table below
    disaggregations: [string]       # (optional) dimension IDs
    disaggregations_with_totals: [string]  # (optional) dimensions with a total
    retired_dataflow: string        # (optional) with retired_note
    unpublished_dataflow: string    # (optional) with unpublished_note
    no_data_note: string            # (optional)
```

Example:

```yaml
indicators:
  CME_MRY0T4:
    code: CME_MRY0T4
    name: Under-five mortality rate
    description: Probability of dying between birth and exactly 5 years of age, expressed per 1,000 live births
    urn: urn:sdmx:org.sdmx.infomodel.codelist.Code=UNICEF:CL_UNICEF_INDICATOR(1.0).CME_MRY0T4
    parent: CME
    dataflows:
    - CME
    - CME_RISK_FACTORS
    - GLOBAL_DATAFLOW
    tier: 1
    tier_reason: metadata_and_data
    disaggregations:
    - REF_AREA
    - SEX
    - WEALTH_QUINTILE
    disaggregations_with_totals:
    - SEX
    - WEALTH_QUINTILE
```

### Tier classification

| Tier | Meaning | `tier_reason` | Count |
|------|---------|---------------|-------|
| 1 | in the codelist and in a dataflow | `metadata_and_data` | 500 |
| 2 | in the codelist, in no dataflow | `metadata_only_no_data` | 315 |
| 2 | in the codelist; its dataflow was retired or is unpublished (`retired_dataflow` / `unpublished_dataflow`) | `metadata_no_data` | 6 |
| 3 | in a dataflow but not in the codelist | `data_only_no_metadata` | 0 |

`dataflows` is always a list in root `metadata/current` (#286): a test
(`python/tests/test_indicator_dataflows_list.py`) fails on a plain string, and
the generator writes a list even for one dataflow. Trees frozen before this
change hold a plain string for 109 of the 500 codes that have one (e.g.
`COD_ACUTE_HEPATITIS_A: dataflows: CAUSE_OF_DEATH`), so readers still accept
both forms.

Counts are from the shipped file (821 codes). Tier 3 is defined by the
generator (`stata/src/py/enrich_stata_metadata_complete.py`) and is empty with
the current codelist. `tier_4` appears in the header and is 0.

---

## 3. The RDM stores

Four files carry metadata from UNICEF's Reference Data Manager (RDM). The RDM
fields come only from the Python RDM sync; Stata's `sync(rdm)` and R's
`sync_rdm()` download the shipped copies.

> **R 3.0.0.** R's `sync_all_metadata()` / `sync_indicators()` rebuild
> `_unicefdata_indicators.yaml` from 25 configured indicators and overwrite it
> **without** the RDM fields; restore the file with `sync_rdm()`. From 3.0.1
> they rebuild it from `_unicefdata_indicators_metadata.yaml`, one entry per
> code as Python does, and carry over the RDM fields of the existing file, as
> Stata's sync does. Codes new to the map get no RDM fields until the next
> Python RDM sync.
>
> **`dataflow`.** Until 3.0.1 Python's and R's syncs wrote
> `dataflow: GLOBAL_DATAFLOW` for every code, and Python's dropped the RDM
> fields. From 3.0.1 both write the primary dataflow (`null` for tier-2
> codes) and keep the RDM fields. No fetch reads this field: the dataflow to
> query comes from the `dataflows` list of `_unicefdata_indicators_metadata.yaml`.

### `_unicefdata_indicators.yaml` (the indicator map)

One entry per code of `_unicefdata_indicators_metadata.yaml` (821), each with
its primary dataflow and, for the 556 codes matched in RDM, the RDM fields.
The header counts the codes per primary dataflow and records the RDM sync
(`rdm_synced_at`, `rdm_source`, `rdm_matched`, `rdm_unmatched`,
`rdm_reference_only`). The RDM sync of 6 Dec 2026 covered all 821 codes:
556 matched, 265 unmatched.

```yaml
_metadata:
  ...
  total_indicators: integer
  dataflows_covered: integer
  indicators_without_dataflow: integer   # tier-2 codes
  rdm_synced_at: string                  # and the other rdm_* keys
  indicators_per_dataflow:               # last: Stata looks for rdm_synced_at
    <DATAFLOW>: integer                  # in the first 40 lines
indicators:
  <INDICATOR_CODE>:
    code: string
    name: string
    dataflow: string                # the first dataflow the metadata lists;
                                    # null for tier-2 codes (no data)
    sdg_target: string              # may be null
    unit: string                    # may be null
    description: string
    dimensions: null
    source: string                  # e.g. "comprehensive_metadata"
    # RDM fields, present when matched:
    rdm_id: integer
    rdm_code: string                # RDM's own code, when it differs
    rdm_published: boolean
    definition: string
    numerator: string
    denominator: string
    sector: string
    domain: string
    subdomain: string
    indicator_type: string          # e.g. "Impact"
    is_sdg: boolean                 # also is_sowc, is_emergency, is_unicef_custodian,
                                    # is_countdown2030, is_covid
    related_indicators: string      # codes joined with "; "
    tags: string                    # joined with "; ", e.g. "deaths; mortality"
    custodian: string
    co_custodians: string           # joined with "; "
    data_sources: string            # joined with "; "
    aggregation_method: string      # also aggregation_population,
                                    # additional_details, sp_indicator (strings)
```

Not every RDM field is present for every matched code. The multi-valued fields
(`related_indicators`, `tags`, `co_custodians`, `data_sources`) are stored as
single strings joined with `"; "`; the indicator card splits them into lists.

### `_unicefdata_indicator_details.yaml`

Long-form RDM text, loaded on demand: `definition`, `numerator`, `denominator`,
`rationale`, `concepts`, `limitations`, `computation_method`,
`sdg_progress_methodology`, keyed by indicator code (469 codes). Paragraph
breaks are kept as `\n\n`.

### `_unicefdata_rdm_reference_only.yaml`

RDM records for 142 codes that have no SDMX data but are listed as related
indicators of a published code, so those links resolve. Same fields as the
indicator map, plus `name` and `has_sdmx: false`.

### `_unicefdata_rdm_vocabulary.yaml`

RDM's lookup vocabularies and the values observed in them: `classifications`,
`indicator_types`, `sectors` (sector → domain → subdomain), `custodians`,
`data_sources`, `collection_processes`, `year_assignment_methods`, `tags` (tag →
codes) and `sdg_targets`. See [RDM_API_REFERENCE.md](RDM_API_REFERENCE.md),
section 5.

---

## 4. `_unicefdata_regions.yaml` and `_unicefdata_countries.yaml`

Flat code → name maps under the `_metadata` header.

```yaml
regions:                     # 111 codes from CL_WORLD_REGIONS
  FAO_LIFDC: Low-Income Food-Deficit Countries
  UNDEV_002: Africa
  UNICEF_EAP: East Asia and Pacific
  WB_EAP: East Asia and Pacific
  WHO_AFRO: Africa

countries:                   # 458 codes from CL_COUNTRY
  ABW: Aruba
  AFG: Afghanistan
```

Region code prefixes:

| Prefix | Organization |
|--------|-------------|
| `FAO_` | Food and Agriculture Organization |
| `UNDEV_` | UN Development classifications |
| `UNICEF_` | UNICEF regions |
| `UNSDG_` | Sustainable Development Goals |
| `WB_` | World Bank |
| `WHO_` | World Health Organization |

The countries file is byte-identical in all package trees (its header says so
in `reconciled_note`).

---

## 5. `_unicefdata_codelists.yaml`

Five codelists: `CL_AGE` (446 codes), `CL_WEALTH_QUINTILE` (16),
`CL_RESIDENCE` (11), `CL_UNIT_MEASURE` (80), `CL_OBS_STATUS` (38). The header
gives the counts in `codes_per_list`.

```yaml
codelists:
  <CODELIST_ID>:
    id: string
    agency: "UNICEF"
    version: "latest"
    codes:
      <CODE>: <NAME>         # e.g. M0T11: Under 12 months old
```

---

## 6. `_unicefdata_country_aggregates.yaml`

Country-to-aggregate memberships from UNICEF's Country-and-Region-Metadata ETL.
Behind `add_metadata` / `addmeta`, `geo_type` and the `aggregates` functions.
The header records the upstream (`upstream`, `upstream_commit`,
`upstream_generated_at`), the counts, the agencies and the aggregate types.

```yaml
aggregates:                  # 155
  <AGGREGATE_CODE>:
    agency: string           # e.g. AU, UNICEF, WORLD_BANK
    type: string             # e.g. AU_AFRICA, WB_INCOME
    type_name: string
    name: string
    label: string            # the CL_WORLD_REGIONS name for UNICEF codes
    native_code: string
    parent: string           # "" for a top-level aggregate
    n_members: integer
    members: string          # ISO3 codes, space-separated and sorted

countries:                   # 249
  <ISO3>:
    name: string
    memberships: string      # aggregate codes, space-separated and sorted
```

---

## 7. Dataflows

### `_unicefdata_dataflows.yaml`

The 46 dataflows the packages query.

```yaml
dataflows:
  <DATAFLOW_ID>:
    id: string
    name: string
    agency: "UNICEF"
    version: string
    description: string      # often null
    dimensions: null
    indicators: null
    last_updated: string
```

### `dataflow_index.yaml` (Stata: `_dataflow_index.yaml`)

```yaml
metadata_version: "1.0"
synced_at: string
source: "SDMX API Data Structure Definitions"
agency: "UNICEF"
total_dataflows: 46
dataflows:
  - id: string
    name: string
    version: string
    dimensions_count: integer
    attributes_count: integer
```

### `dataflows/<ID>.yaml` (Stata: `_dataflows/<ID>.yaml`)

One data structure per dataflow: its dimensions and attributes with their
codelists. The structure is the same in all three languages: the same
dimensions, positions, attributes and codelists, in the same order.

The Python and R files also carry sample values and summaries, taken from a
data request. The Stata files carry the structure only, by design: nothing
in any language reads the sampled fields. The dimension values the indicator
card shows come from `_unicefdata_dataflow_metadata.yaml` (§8), the same file
in all three languages; Python and R fall back to the `values` here only when
that file is missing. Python and R draw the samples with the same rules
(`summarise_sample_csv` in `schema_sync`), so their files match apart from
`synced_at`.

`values` is a sample, not the list of codes served. The sync asks for data
from 2020 onwards and reads at most the first 10,000 rows; the `sample:`
block records both. `is_exhaustive` is true only when the sample was
complete (no row left unread, no period cut) and, for a column listed by
frequency, it had 10 or fewer values. Since every sync sets the 2020 cut, a
file written by this rule has no `is_exhaustive: true` (#305). Files synced
before the rule, the shipped ones included until the next regeneration, say
`true` for any sampled list.

```yaml
id: string                   # e.g. CME
name: string
version: string
agency: "UNICEF"
synced_at: string
dimensions:
  - id: string               # e.g. REF_AREA
    position: integer
    codelist: string         # e.g. CL_COUNTRY; absent for a few
    # Python and R only:
    values: [string]         # sample values
    is_exhaustive: boolean   # true only if the sample was complete (see above)
    total_values_count: integer
    values_min: number       # numeric dimensions, instead of values
    values_max: number
time_dimension: TIME_PERIOD
primary_measure: string      # OBS_VALUE
attributes:
  - id: string               # e.g. DATA_SOURCE
    codelist: string         # absent for about half
    # Python and R only: values, is_exhaustive, total_values_count, ...
# Python and R only, in most files:
time_dimension_summary:      # {type, min, max, total_count}
primary_measure_summary:     # {type, min, max, total_count}
sample:                      # how values were drawn (#305); absent in older files
  start_period: string       # the request's startPeriod, e.g. "2020"
  max_rows: integer          # rows read at most: 10000
  rows_read: integer         # data rows read
  truncated: boolean         # true when rows were left unread
  top_n: integer             # a column not listed in full keeps its 10 most frequent
```

---

## 8. `_unicefdata_dataflow_metadata.yaml`

The dimension values each dataflow actually carries, read from its series keys
(`serieskeysonly`). 42 of the 46 dataflows; the header lists the ones that
failed, returned no data or are drafts (`failed_dataflows`, `nodata_dataflows`,
`draft_dataflows`), the ones read at version 1.0 because the version the
dataflow list gives returned no data (`version_fallback_dataflows`, #492), and
`unique_indicators_in_dataflows`.

```yaml
dataflows:
  <DATAFLOW_ID>:
    name: string               # the name of `version` below, not of listed_version
    version: string            # the version whose data was read
    listed_version: string     # only when it differs: the list's version, whose data query answered 404
    indicator_count: integer
    series_count: integer
    dimensions:
      <DIMENSION_ID>:        # INDICATOR, REF_AREA, SEX, ...
        values: [string]
```

---

## 9. `unicef_indicators_metadata.yaml` (Python and R)

The indicator registry's own cache of the codelist, written by
`refresh_indicator_cache()`: one entry per code with `code`, `name`,
`description` and `urn`, under a `metadata:` header with `indicator_count` and
`last_updated`. The two copies are of different vintages: Python's has 821
codes (4 Dec 2026), R's 733 (13 Jan 2026).

---

## 10. Stata-only files

### `_indicator_dataflow_map.yaml`

The indicator → dataflow lookup the Stata resolver reads, built from series keys.

```yaml
metadata:
  version: "1.0"
  source: string
  last_updated: timestamp
  indicator_count: integer   # 731
  dataflow_count: integer    # 40

indicator_to_dataflow:
  <INDICATOR_CODE>: [string] # e.g. CCRI_AEDES: [CCRI]

dataflow_to_indicators:
  <DATAFLOW_ID>:
    count: integer
    indicators: [string]
```

### `_retired_dataflows.yaml`

Dataflows the API no longer serves, so a refresh does not treat their absence as
a failed fetch.

```yaml
metadata_version: "1.1"
updated: string
retired:                     # gone from the list and 404
  <DATAFLOW_ID>:
    name: string
    retired_observed: string
    confirmed: string
    evidence: string
    reason: string
unpublished:                 # listed, but the data query returns 404
  <DATAFLOW_ID>:
    name: string
    observed: string
    confirmed: string
    evidence: string
    disposition: string
delisted:                    # gone from the list
  <DATAFLOW_ID>:
    name: string
    delisted_observed: string
```

### `_unicefdata_sync_history.yaml`

```yaml
vintages:
  - vintage_date: string
    synced_at: string
    dataflows: integer       # also indicators, codelists, countries, regions
    dataflow_metadata_synced: boolean
    indicator_enrichment_synced: boolean
    errors: [string]
    warnings: [string]
    note: string
```

---

## File locations

| Context | Path |
|---------|------|
| Installed (Stata) | `c(sysdir_plus)/_/` |
| Installed (R) | `system.file("metadata/current", package = "unicefData")` |
| Installed (Python) | `unicefdata/metadata/current/` inside the installed package |
| Source | `stata/src/_/`, `r/inst/metadata/current/`, `python/unicefdata/metadata/current/` |

Regeneration commands are in [METADATA_GENERATION_GUIDE.md](METADATA_GENERATION_GUIDE.md).
