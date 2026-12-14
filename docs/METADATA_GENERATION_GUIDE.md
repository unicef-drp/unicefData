# Metadata Generation Guide

The three packages answer discovery questions (which indicators exist, which
dataflow holds them, which dimensions and codes they take, which countries
belong to which aggregates) from YAML files they ship. This guide says where
those files live, what each holds, and how to regenerate them. It describes
release 3.2.0 (14 December 2026; metadata vintage 2026-12-14).

Every file opens with a `_metadata` (or `metadata`) block that records when it
was synced, from which source, and how many records it holds. Read that block
rather than this guide for a file's current state.

## Where the metadata lives

| Tree | Used by |
|------|---------|
| `python/unicefdata/metadata/current/` | the Python package (shipped in the wheel) |
| `r/inst/metadata/current/` | the R package (installed as `metadata/current/`) |
| `stata/src/_/` | the Stata package, next to its ado-files and found on the adopath |
| `metadata/current/` (repository root) | the one tree that updates: every refresh writes it; not shipped |

The three package trees hold the same files, with three exceptions: Stata
names the schema folder and index `_dataflows/` and `_dataflow_index.yaml`
(Python and R: `dataflows/` and `dataflow_index.yaml`), Stata ships four extra
files, and only Python and R ship the indicator registry's cache.

This is decision D7 in [ARCHITECTURE.md](ARCHITECTURE.md): root
`metadata/current/` is the one live tree, and each package's tree is frozen
from one vintage of it at that package's release
(`scripts/freeze_metadata.py`, recorded in the tree's `_frozen.yaml`). Between
releases nothing writes the package trees; the gate step `frozen` checks it.

## The files

Counts are for the 3.2.0 package trees. The fields of each file are in
[YAML_SCHEMA.md](YAML_SCHEMA.md).

**Dataflows**

| File | Holds |
|------|-------|
| `_unicefdata_dataflows.yaml` | the 46 dataflows the packages query, with names and versions |
| `dataflows/<ID>.yaml` (Stata `_dataflows/`) | one schema per dataflow: dimensions, attributes and sample values (46) |
| `dataflow_index.yaml` (Stata `_dataflow_index.yaml`) | the index of those schemas |
| `_unicefdata_dataflow_metadata.yaml` | the dimension values each dataflow actually carries, read from its series keys |
| `_dataflow_fallback_sequences.yaml` | for each indicator prefix, the dataflows to try after the indicator's own; generated offline by `spec/tools/make_fallback_sequences.py` |

**Indicators**

| File | Holds |
|------|-------|
| `_unicefdata_indicators_metadata.yaml` | the 821 codes of the `CL_UNICEF_INDICATOR` codelist, each with its dataflows, tier and disaggregations |
| `_unicefdata_indicators.yaml` | the indicator map (821 codes, one per code of the metadata): primary dataflow, unit and dimensions, plus the RDM fields (definition, sector, SDG and other flags, related indicators) |
| `_unicefdata_indicator_details.yaml` | long-form RDM text (definition, numerator, denominator, ...), loaded on demand |
| `_unicefdata_rdm_vocabulary.yaml` | RDM classification vocabularies and the values observed in them (see [RDM_API_REFERENCE.md](RDM_API_REFERENCE.md), section 5) |
| `_unicefdata_rdm_reference_only.yaml` | RDM records for related indicators that have no SDMX data, so that links between indicators resolve |
| `unicef_indicators_metadata.yaml` (Python and R) | the indicator registry's own cache, written by `refresh_indicator_cache()` |

**Countries, regions and codes**

| File | Holds |
|------|-------|
| `_unicefdata_countries.yaml` | 458 codes from `CL_COUNTRY`, with names |
| `_unicefdata_regions.yaml` | 111 regional and other aggregate codes |
| `_unicefdata_codelists.yaml` | 5 codelists: age, wealth quintile, residence, unit of measure, observation status |
| `_unicefdata_country_aggregates.yaml` | country-to-aggregate memberships for 249 countries, from UNICEF DAPM's [Country-and-Region-Metadata](https://github.com/unicef-drp/Country-and-Region-Metadata-API) ETL; behind `add_metadata` / `addmeta`, `geo_type` and the `aggregates` functions |

**Stata only**

| File | Holds |
|------|-------|
| `_indicator_dataflow_map.yaml` | the indicator-to-dataflow lookup the Stata resolver reads |
| `_dataflow_indicators_list.txt` | the indicator codes found across all dataflows, one per line (776); an installation (`F`) entry in the package |
| `_retired_dataflows.yaml` | dataflows the API no longer serves (retired, unpublished or delisted), so the refresh does not treat their absence as a failed fetch |
| `_unicefdata_sync_history.yaml` | when each part was last synced, and the record counts |

**Root tree only**

| File | Holds |
|------|-------|
| `_unicefdata_rdm_sync_report.yaml` | the last RDM sync: matched and unmatched codes, published-state changes |
| `unicef_language_coverage.yaml` | how many indicator names and descriptions exist in each language |

## Regenerating

All commands call the live UNICEF APIs. Run them from the repository root
unless a step says otherwise.

### Python

Install the package from the checkout first (`pip install -e ./python`). Then:

```bash
# Dataflow schemas, indicator registry, then the RDM enrichment
python -m unicefdata.run_sync

# RDM enrichment alone: writes root metadata/current/
python -m unicefdata.rdm_client

# Country aggregates: writes root metadata/current/
python -m unicefdata.crm_client            # --source auto|db|solr|csv, --no-mirror
python -m unicefdata.crm_client --report   # also show how it differs from the embedded tables
```

In a checkout, `run_sync` writes the dataflow schemas (`dataflows/`,
`dataflow_index.yaml`) and the registry cache (`unicef_indicators_metadata.yaml`)
into root `metadata/current/`, never into the package's frozen tree;
`UNICEF_DATA_HOME_PY` or `UNICEF_DATA_HOME`, when set, still wins for the
registry cache. The packages take the result at their next freeze. Its exit
status is not a full check: it exits 1 only when the RDM step
fails. A failed registry refresh prints a `WARNING` and the run goes on, and
dataflows whose schema could not be fetched are reported in the output but do
not change the exit status. Read the output before committing a refresh.

The consolidated files (`_unicefdata_dataflows.yaml`,
`_unicefdata_countries.yaml`, ...) come from `unicefdata.metadata.sync_metadata()`.
To regenerate the root tree, run it from the repository root and name the
folder: `sync_metadata("metadata", force=True)`. Called with no folder it
writes to `UNICEF_METADATA_HOME` if that is set, otherwise to the per-user
cache `~/.unicef_data/python/metadata/`, never to the working directory
(dev #233; until then the default was `./metadata/`).

### R

R does not regenerate the shipped metadata. `r/inst/metadata/current/` is a
byte copy of a root vintage, written by `scripts/freeze_metadata.py` at R's
release, so R ships what Python's generator wrote to root (D7).

R's sync functions refresh the user cache from `tools::R_user_dir()`, even in a
checkout, and never write `inst/`. In a checkout the package still reads
`inst/`, so a sync there does not change what that session reads.

```r
sync_all_metadata()          # dataflows, codelists, countries, regions, indicators, schemas
refresh_indicator_cache()    # the indicator registry cache (a temporary session folder by default)

# RDM and country aggregates stores, copied from root after a Python refresh
sync_rdm(from = normalizePath("../metadata/current"))
sync_country_aggregates(from = normalizePath("../metadata/current"))
```

Do not point `UNICEF_DATA_HOME_R` at `inst/` to refresh it: that writes the
frozen tree, which the gate's `frozen` step then fails.

`sync_rdm()` and `sync_country_aggregates()` copy stores that the Python sync
has already built; they do not call RDM or the ETL themselves. Without `from`,
they download the stores published on the public repository's `main` branch.
That default is for an installed package picking up newer stores without
reinstalling.

### Stata

```stata
adopath ++ "stata/src/u"
adopath ++ "stata/src/_"

unicefdata_sync, all verbose          // or pick parts: dataflows codelists countries
                                      // regions indicators history rdm aggregates
unicefdata_refresh_all, verbose       // the full refresh in dependency order
```

Without `path()`, `unicefdata_sync` writes to the folder of the first
`_unicef_list_dataflows.ado` on the adopath, and `unicefdata_refresh_all`
to the installed `PLUS/_` or, with no installed copy, the checkout's
`stata/src/_`. With the lines above and no installed copy, both write the
frozen `stata/src/_`, which changes only at a freeze (the `frozen` gate
step then fails). Pass `path()`, a scratch folder, to refresh from a
checkout.

`unicefdata_sync` parses the dataflow list, codelists, countries and regions
in Stata by default; `forcepython` and `forcestata` choose a parser. For those
four files either parser only reads the XML, and one Stata writer builds the
file, so the two parsers write the same file apart from the sync stamps. The
dataflow index and schemas need Python: the Stata parser hit Stata's macro
length limit on the dataflow structures (r(920)), so without Python that step
fails and writes nothing. A step without the parser asked for stops the
command with r(198): the dataflow index and the indicator steps (metadata,
enrichment, fallback sequences) have no Stata parser, so `forcestata` needs
named targets, e.g. `unicefdata_sync, codelists countries regions forcestata`.
Every step that parses XML has a Python path, so `forcepython` runs with any
of those targets; with `rdm` or `aggregates`, which download a shipped store
and parse nothing, neither parser option is allowed (r(198)). The table is under
"Parsers" in `help unicefdata_sync`. `suffix("_stataonly")` writes a second set of files beside the shipped
ones, for comparing the two parsers. See `help unicefdata_sync`.

### Fallback sequences (offline)

`_dataflow_fallback_sequences.yaml` is not fetched: it is written from the
shipped files by stated rules (R1-R6, in [YAML_SCHEMA.md](YAML_SCHEMA.md) and
the script's docstring). Run it after `_indicator_dataflow_map.yaml`, the
dataflow schemas or the indicator metadata change:

```bash
python spec/tools/make_fallback_sequences.py           # writes root metadata/current (the packages take it at the next freeze)
python spec/tools/make_fallback_sequences.py --report  # what each rule did
python spec/tools/compute_expectations.py --check      # the resolver cases
```

The map is rebuilt from the API's series keys with
`python stata/src/py/build_indicator_dataflow_map.py -o metadata/current/_indicator_dataflow_map.yaml`
(live; without `-o` it writes to the current folder). Its sha256 is in
the sequences file's header, so after a new map
`python/tests/test_fallback_sequences.py` fails until the script is run again.

### The weekly refresh

The workflow `metadata-sync.yml` runs every Monday. It rebuilds
`_unicefdata_dataflow_metadata.yaml` and `_unicefdata_indicators_metadata.yaml`
in root `metadata/current/` (with `stata/src/py/build_dataflow_metadata.py` and
`enrich_indicators_metadata.py`). It then rebuilds the indicator map from the
refreshed metadata, keeping its RDM fields, and refreshes the RDM stores and
the country aggregates store, all in root `metadata/current/`. The rebuild,
the history entry and the guard below are `.github/scripts/refresh_trees.py`,
which can be run locally.

The refresh never writes the packages' trees (`python/unicefdata/metadata/current/`,
`r/inst/metadata/current/`, `stata/src/_/`). Each is frozen from one vintage of
root at its release, with `scripts/freeze_metadata.py`, and records it in its
`_frozen.yaml` (D7, #234); see `.github/RELEASE_GUIDE.md`.

The result is checked before anything is committed:
- against the integration branch: a fetch that would shrink a store, or drop
  dataflows that are not declared retired, stops the run;
- in root: every store must have LF line ends, the map must hold exactly the
  metadata's codes and count its RDM links in its header, and `rdm_synced_at`
  must stay within the map's first 40 lines;
- the packages' trees: each must still equal its frozen vintage
  (`scripts/freeze_metadata.py check`).

A dataflow the list gives at a version other than 1.0 is read at that
version. If its data query answers 404 there, the generator reads version 1.0,
the one the packages request, and records the dataflow at 1.0 with the list's
version as `listed_version`. The header lists these dataflows in
`version_fallback_dataflows`, and the pull request names them (#492). If 1.0
returns no data either, the dataflow fails as before.

If anything changed, it commits root `metadata/` to the `metadata-sync` branch
and opens a pull request to `develop`; the pull request says whether the RDM
and country-aggregates refreshes ran. A run started by hand is a dry run
unless `commit` is ticked.

## Checking a refresh

- Read the `_metadata` block of each file you regenerated: `synced_at` should
  be today and the counts close to the previous ones.
- Compare the package trees: the dataflow, indicator, country and region
  counts should agree across Python, R and Stata.
- Run the tests (see [CONTRIBUTING.md](../CONTRIBUTING.md)); the discovery
  tests read these files.
- `python spec/tools/make_fallback_sequences.py --check`: the fallback
  sequences match the refreshed map, schemas and metadata.

## API sources

| Endpoint | Data |
|----------|------|
| `/dataflow/UNICEF` | the dataflow list |
| `/codelist/UNICEF/CL_UNICEF_INDICATOR/1.0` | indicator codes |
| `/codelist/UNICEF/CL_COUNTRY/1.0` | country codes |
| `/codelist/UNICEF/CL_WORLD_REGIONS/1.0` | regional codes |
| `/dataflow/UNICEF/{ID}/{VERSION}?references=all` | one dataflow's schema |
| `/data/UNICEF,{ID},{VERSION}/all?detail=serieskeysonly` | the dimension values a dataflow carries |

Base URL: `https://sdmx.data.unicef.org/ws/public/sdmxapi/rest`

RDM metadata comes from `https://rdmapi.unicef.org` (see
[RDM_API_REFERENCE.md](RDM_API_REFERENCE.md)).
