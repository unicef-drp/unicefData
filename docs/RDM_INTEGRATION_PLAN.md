# RDM Metadata Integration Plan

**Goal:** enrich the results of every `unicefData` query — Python, R, and Stata — with
indicator reference metadata from the UNICEF RDM API
([RDM_API_REFERENCE.md](RDM_API_REFERENCE.md)): definitions, numerator/denominator,
methodology, sector/domain, SDG and SOWC classifications, custodians, data sources, and
multilingual names.

**Status (December 2026): design record.** Phases 0–2 are implemented in all three
packages. The indicator card, search filters, the RDM vocabulary store and card export
followed in Python 2.9.0, R 2.5.0 and Stata 2.5.0 (17 August 2026); see
[Phase 4](#phase-4--the-indicator-card-and-beyond). Phase 3 and the factsheets have not
started. The phase and decision numbers are kept because the code cites them.

---

## Design principles

1. **Sync-time enrichment, not query-time.** RDM data changes slowly (it is a curated
   registry); queries run constantly. Pull RDM once during the existing metadata sync,
   bake the result into the versioned YAML vintages under `metadata/`, and let all three
   packages read it offline. This keeps Stata (no JSON parser), R, and Python behavior
   identical, adds zero latency and zero new runtime dependency to queries, and preserves
   reproducibility via the vintage system.
2. **Join on `helixCode`.** Verified: unicefData indicator codes *are* RDM helix codes,
   and `/api/indicators/{code}` accepts them directly (`ANC4` ≡ `MNCH_ANC4`, id 526).
3. **Best-effort, never blocking.** Only 552/738 registry indicators (75%) had RDM
   records at the August 2026 sync — `COD_*` (borrowed WHO cause-of-death series) and some `CME_*`
   sub-series do not. Missing enrichment must degrade to the current behavior, and an RDM
   outage must not fail a metadata sync (keep previous vintage values, warn).
4. **One fetcher, one schema.** RDM is fetched in one place (Python sync pipeline) and
   normalized into one YAML schema consumed by all three packages — same pattern as the
   existing cross-language metadata files.

---

## Architecture: one indicator card, many renderers

Every indicator-metadata surface reads **one** assembler — `_unicef_indicator_card`
(Stata), `get_indicator_card()` (Python), `unicefCard()` (R) — which resolves
all three shipped YAMLs:

| YAML | Provides | Origin |
| --- | --- | --- |
| `_unicefdata_indicators.yaml` | short enrichment + registry fields | RDM |
| `_unicefdata_indicator_details.yaml` | long-form texts (paragraphs) | RDM |
| `_unicefdata_indicators_metadata.yaml` | urn, dataflows, dimensions | SDMX codelist |

**`info()` and `describe` are two renderers over that one card, not two data sources.**
This is worth stating explicitly because the natural guess — that `info()` is the SDMX
view and `describe` is the RDM view — is wrong, and the code gives no hint otherwise:

- `info()` prints RDM long-form prose ("Why it matters" *is* the RDM `rationale` field).
- `describe` prints SDMX facts (`Dataflow`, `Disaggregations`).

They differ in **depth and contract**, not in source:

- **`info()`** — the one-screen card: facts first, first paragraph of each long-form
  section, clickable links, closing `Fetch:` line. Console reading.
- **`describe`** — the full record: every paragraph, all eight classifications, the
  complete related list, plus the export contract (`saving()`, `format()`, `stamp`,
  `generated_at()`). The reproducible artifact.

Implementation note: Stata's `info()` calls the assembler with `nosdmx` because it is the
discovery command and has already parsed the SDMX codelist itself. That is an
optimisation — it does not narrow what the card contains.

The genuine source split is **local vs live**, and it sits between `describe` and
`rdmrecord`, not between `describe` and `info()`:

- **Path A — what RDM says** (`unicefdata rdmrecord`): the live upstream record, verbatim
  and unnormalised. Needs the network. The audit/provenance artifact.
- **Path B — what unicefData knows** (`unicefdata describe, saving()`): the assembled
  card — normalised, identical field names across Stata/Python/R, vintage-stamped, and
  offline. The reproducible analysis artifact.

---

## Phase 0 — Reference groundwork — done

- [x] `docs/RDM_API_REFERENCE.md` — full endpoint catalog, schemas, verified behaviors.
- [x] Live verification: auth-free access, helixCode join, coverage stats, payload sizes,
      error semantics (404/406), XML vs JSON split.
- [x] This plan.

## Phase 1 — Sync pipeline: fetch + normalize RDM (Python, `run_sync.py`) — done

New module `python/unicefdata/rdm_client.py`:

- [x] `fetch_rdm_indicators()` — one call to `GET /api/indicators` (~1.1 MB, no pagination)
  for the id/code/helix/published index, then `GET /api/indicators/{id}` for each matched
  indicator to obtain full attributes (code-route fallback for unpublished indicators —
  see [RDM_API_REFERENCE.md](RDM_API_REFERENCE.md) gotcha #4). ~550 detail calls;
  throttle (e.g. 4–8 concurrent, small delay), retry with backoff, and cache raw JSON
  under `metadata/.rdm_cache/` so re-syncs are cheap.
- [x] `fetch_rdm_lookups()` — sectors, domains, subdomains, custodians, data sources,
  collection processes, year-assignment methods, classifications, tags (all small).
- [x] `normalize_rdm(indicator_json, lookups)` — flatten to the enrichment schema in
  [RDM_API_REFERENCE.md §4](RDM_API_REFERENCE.md#4-mapping-rdm--unicefdata-enrichment-fields):
  resolve numeric sector/domain/subdomain IDs to names, key attributes by
  `attributeCode`, collapse classifications to boolean flags
  (`is_sdg`, `is_sowc`, `is_covid`, `is_emergency`, …), extract the SDG target from the
  string-typed `SDG Indicator` classification, collect the multilingual names.

Wire into `run_sync.py` as step 3 (after schema sync and indicator registry):

- [x] Merge normalized RDM fields into `_unicefdata_indicators.yaml` records, **filling**
  `description`/`sdg_target` only when currently empty (SDMX codelist stays the
  authority for `name`), and **adding** the new keys plus provenance
  (`rdm_id`, `rdm_synced_at`).
- [x] Emit a sync report: matched / unmatched counts, newly matched / newly published /
  newly unpublished transitions, and the full unmatched code list — persisted to
  `metadata/current/_unicefdata_rdm_sync_report.yaml` (referenced from the
  `_metadata` header) so coverage drift is visible per vintage.
- [x] Failure mode: on RDM error, carry forward the previous vintage's RDM fields
  untouched — never abort the SDMX part of the sync.

**Size note:** full-text attributes (methodology, limitations) are paragraphs. To keep
`_unicefdata_indicators.yaml` lean for the packages that ship it, put short fields
(definition, numerator, denominator, sector, flags, custodian, sources ≤ ~300 chars each)
in the main file, and the long-form texts in a sibling
`_unicefdata_indicator_details.yaml` loaded on demand.

**Tests:** — [x] fixture JSON for one rich indicator (`CME_MRY0T4`), one minimal
(`DM_POP_U18`), one unmatched (`COD_*`); unit tests for `normalize_rdm` and the
merge-only-if-empty rule; a mocked-outage test asserting the sync completes.

## Phase 2 — Surface enrichment in the three packages — done

All three read the same YAML — no package calls RDM at query time.

**Python** (`unicefdata.py`):
- [x] Extend `add_metadata=` vocabulary: `definition`, `sector`, `domain`, `custodian`,
  `data_sources`, `sdg` (flags), `unit` — implemented in `_add_indicator_metadata()` as
  plain registry lookups (same pattern as `indicator_name` today).
- [x] Convenience group: `add_metadata="rdm"` → the standard enrichment set.
- [x] New `describe_indicator(code)` helper returning the full record incl. long-form
  texts from `_unicefdata_indicator_details.yaml`.

**R** (`r/R/unicefData.R`):
- [x] Mirror the `add_metadata` vocabulary as extra columns.
- [x] Attach compact per-query metadata as tibble attributes (consistent with the
  existing `attr(df, "query_status")` convention): `attr(df, "indicator_definition")`,
  `attr(df, "indicator_custodian")`, ….
- [x] `unicefDescribe(code)` for the long-form record.

**Stata** (`stata/src/u/unicefdata.ado`):
- [x] Extend the existing `char` mechanism (respecting `nochar`): dataset chars
  `_dta[rdm_definition]`, `_dta[rdm_sector]`, `_dta[rdm_custodian]`, … per indicator.
- [x] Variable labels already carry names; add a `metadata` display block after fetch
  when `verbose` is on.
- [x] New subcommand `unicefdata describe, indicator(CME_MRY0T4)` printing the full RDM
  record from the shipped YAML (reuse the existing YAML line-parser).

**Docs:**
- [x] Add the new columns to the column reference
  ([SCHEMA_SPECIFICATION.md](SCHEMA_SPECIFICATION.md)); cross-reference from
  `UNICEF_Open_Data_API_Comprehensive_Guide.md`.
- [x] Update the three READMEs + `unicefdata.sthlp`.

**Tests:**
- [x] Cross-language check — same indicator, identical fields across Python, R and
  Stata. Done as the card parity test
  (`validation/scripts/core_validation/test_rdm_card_parity.py`), which compares the
  whole indicator card rather than three strings.

## Phase 3 — Optional live extras (nice-to-have) — not started

- `live` option on the describe helpers (`describe_indicator(code, live=True)` /
  `unicefDescribe(code, live = TRUE)`) hitting `GET /api/indicators/{code}` directly for
  users who want the freshest record between vintages. Python/R only; Stata stays
  YAML-only.
- Discovery search backed by `POST /api/howmany` (returns ready-made `sdmx_dataquery`
  strings) — fuzzy, so expose as suggestions, never auto-execute.
- Multilingual output option (`language="fr"`) using `names_i18n`.

---

## Decisions (confirmed)

| # | Question | Decision |
|---|---|---|
| 1 | Where do long-form texts live? | Sibling `_unicefdata_indicator_details.yaml`, on-demand (keeps main YAML ~unchanged in size for Stata/R distribution). |
| 2 | Does RDM `name` override SDMX codelist `name` when both exist? | No — SDMX codelist remains authoritative; store RDM name only in `names_i18n`. |
| 3 | Default enrichment on or off? | **Revised (2026-08): on by default for display/attrs; columns stay opt-in.** Stata displays the compact RDM block and sets `rdm_*` dataset chars by default (`nordmmeta` opts out; `nochar` suppresses chars only); Python/R attach `rdm_metadata` attrs by default (`rdm_metadata=False`/`FALSE` opts out). `add_metadata` DataFrame **columns** remain opt-in. Data shape is unchanged; indicators without RDM records are skipped gracefully. |
| 4 | Ship enrichment inside the R/Python package data or fetch-on-first-use? | Ship, same as current metadata — offline-first is a core unicefData property. |

## Risks

- **RDM schema drift** — v2.0 spec has no changelog; pin the swagger URL in the sync and
  fail-soft on unknown fields (keep-by-`attributeCode` covers new attributes).
- **Locale date strings and empty dates** in RDM payloads — never parse; store as-is or drop.
- **Coverage gaps** (25%) — surfaced per-vintage in the sync report, not hidden.
- **Load on RDM** — ~550 detail GETs per sync, throttled + cached; syncs are occasional
  (metadata refresh cadence), not per-user.

---

## Phase 4 — the indicator card and beyond

Done (Python 2.9.0, R 2.5.0, Stata 2.5.0):

- [x] One card accessor per language — `get_indicator_card()` (Python), `unicefCard()`
  (R), `_unicef_indicator_card` (Stata) — with the same sections and keys, and the
  `info()` card layout built on it (see the architecture section above).
- [x] RDM shown by default (decision 3), with `nordmmeta` / `rdm_metadata=False` to opt
  out.
- [x] The shipped RDM vocabulary store, `_unicefdata_rdm_vocabulary.yaml`: classification
  catalog, sector/domain/subdomain taxonomy, custodians, data sources, tags and observed
  SDG targets, used for search validation and card labels.
- [x] Offline search filters (`sdg`, `sector`, `tag`, ...).
- [x] Card export in YAML and JSON (`describe ..., saving()`, `describe_indicator(code,
  save=)`, `unicefDescribe(code, file=)`), with identical keys in both formats.
- [x] Cross-language card parity test.

Not started:

- [ ] HTML factsheets from the card, and a batch-built docs site.
- [ ] Discovery backed by RDM's `POST /api/howmany` (also listed under Phase 3).
