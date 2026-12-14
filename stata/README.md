# unicefData - Stata Package

[![Stata 14+](https://img.shields.io/badge/Stata-14%2B-blue)](https://www.stata.com/)
[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](https://opensource.org/licenses/MIT)
[![Version](https://img.shields.io/badge/version-3.2.0-green)](https://github.com/unicef-drp/unicefData)
[![Tests](https://img.shields.io/badge/QA-7%20suites%20green-brightgreen)](qa/)

**Stata component of the trilingual unicefData library for downloading UNICEF SDG indicators via SDMX API**

This is the Stata implementation of the **unicefData** package. For other implementations, see the links below.

> **Other languages:** [R](../r/README.md) | [Python](../python/README.md) | [Main README](../README.md)

---

## Installation

### From GitHub (Recommended)

```stata
* First install github package (one-time)
net install github, from("https://haghish.github.io/github/")

* Install unicefData
github install unicef-drp/unicefData, package(stata)
```

### From URL

```stata
net install unicefdata, from("https://raw.githubusercontent.com/unicef-drp/unicefData/main/stata") replace
```

From a local checkout (development):

```stata
net install unicefdata, from("C:/path/to/unicefData/stata") replace
discard
```

> As of 2.6.0 the package manifests carry every YAML metadata store in `src/_/`
> as an installation (`F`) entry, so `net install ..., replace` refreshes the
> RDM registry and the other stores in `PLUS/_/` along with the code. Before
> that fix an upgrade silently kept whatever metadata vintage was already
> installed - the cause of "No RDM metadata" cards on up-to-date code. The
> dataflow schemas in `src/_/_dataflows/` are not in the manifest: the first
> run installs them when they are missing (a network setup).

### Manual Installation

1. Copy the ado/sthlp/helper files from `src/` into your ado path
   (the authoritative file list is the `f`/`F` entries in `src/unicefdata.pkg`)
2. Copy every `src/_/*.yaml` store, `src/_/_dataflow_indicators_list.txt` and
   the `src/_/_dataflows/` folder (the dataflow schemas) to `ado/plus/_/`.
   Without the schemas, the first run installs them over the network.
   `src/_/` is Stata's
   only metadata tree. It is built from one vintage of the repository's root
   `metadata/`, which `src/_/_frozen.yaml` names, and does not change between
   releases. Do not copy from the root `metadata/current/` instead: that is
   the live tree, in Python's format and names (`dataflow_index.yaml`, not
   `_dataflow_index.yaml`; schemas in `dataflows/`, not `_dataflows/`, and
   with their code values)
3. Install the yaml package, which is not part of unicefdata (see
   [Dependencies](#dependencies))

**Verify Installation:**

```stata
which unicefdata
help unicefdata
```

---

## Quick Start

### Search for Indicators

```stata
* Search by keyword
unicefdata, search(mortality)
unicefdata, search(stunting)

* List all dataflows
unicefdata, flows

* View dataflow schema
unicefdata, dataflow(CME)
```

### Download Data

```stata
* Fetch under-5 mortality (dataflow auto-detected)
unicefdata, indicator(CME_MRY0T4) countries(ALB USA BRA) year(2015:2023) clear

* View the data
list iso3 country indicator period value in 1/10
describe
```

### Get Indicator Info

```stata
* Check what disaggregations are supported
unicefdata, info(CME_MRY0T4)
```

---

## RDM Reference Metadata

Indicator reference metadata from UNICEF's [Reference Data Manager](https://rdmapi.unicef.org)
(definitions, numerator/denominator, sector taxonomy, custodians, SDG/SOWC
classifications) ships with the package and is resolved offline — no extra
API calls at query time. Coverage is best-effort (about two thirds of the registry);
indicators without an RDM record are handled gracefully.

### `describe` — full RDM record for one indicator

```stata
* Formatted RDM metadata block: definition, sector, custodian, data sources,
* flags, related indicators, plus long-form texts (rationale, limitations,
* computation method) when the details file is available
unicefdata describe, indicator(CME_MRY0T4)

* Options: ind() abbreviation, verbose, nodownload, metapath()
unicefdata describe, ind(CME_MRY0T4) verbose
```

`describe` **returns everything it displays** in `r()`: the reference fields
(`r(definition)`, `r(numerator)`, `r(denominator)`, `r(additional_details)`,
`r(aggregation_method)`, `r(aggregation_population)`), the long-form texts
(`r(rationale)`, `r(concepts)`, `r(computation_method)`, `r(limitations)`,
`r(sdg_progress_methodology)` — full multi-paragraph strings with real
newlines), the taxonomy (`r(sector)`, `r(domain)`, `r(subdomain)`,
`r(indicator_type)`, `r(custodian)`, `r(co_custodians)`, `r(data_sources)`,
`r(tags)`), all eight classifications (`r(sdg_target)`, `r(sp_indicator)`,
`r(is_sdg)`, `r(is_sowc)`, `r(is_covid)`, `r(is_emergency)`,
`r(is_countdown2030)`, `r(is_unicef_custodian)`), `r(related)` +
`r(related_names)`, `r(dims)`, the links (`r(urn)`, `r(api_query)`,
`r(rdm_record)`) and the provenance block (`r(rdm_id)`, `r(rdm_published)`,
`r(metadata_vintage)`, `r(retrieved)`, `r(source)`, `r(citation)`) — see
`help unicefdata`.

**`info()` returns the same set (v2.6.0):** the info renderer forwards the
card assembler's entire r() vector when the indicator resolves in the RDM
registry, so `unicefdata, info(CODE)` and `unicefdata describe,
indicator(CODE)` expose one machine-readable contract - aimed at programs,
pipelines and LLM agents that read `r()` instead of scraping the rendered
card. Codelist-only indicators and `brief` calls return the documented
legacy keys only.

### `describe … saving()` — export one indicator card as YAML

```stata
* Standalone single-indicator card, offline from the shipped metadata
unicefdata describe, indicator(CME_MRY0T4) saving(card.yaml) replace

* Reproducible by default; opt in to a provenance timestamp
unicefdata describe, indicator(CME_MRY0T4) saving(card.yaml) replace stamp
unicefdata describe, indicator(CME_MRY0T4) saving(card.yaml) replace ///
    generated_at(2026-08-17T09:00:00)
```

The file carries the same **section order and key names** as the Python
(`card_to_yaml()`) and R (`unicefDescribe(code, file =)`) exports: a `_metadata`
provenance header (`generated_by`, `content_type`, `code`, `metadata_vintage`,
`rdm_record`, `api_query`, and `generated_at` only when asked for) followed by
`code`, `found` and the card sections `identity`, `reference`, `long_form`,
`taxonomy`, `classification`, `related`, `dims`, `links`, `provenance`. Absent
values and empty sections are omitted.

The **scalar style differs by design** and the three files are *not*
byte-identical to each other: Stata writes every string as a double-quoted
scalar with `\n` escapes, while Python and R write multi-paragraph long-form
values as YAML literal block scalars (`|-`). All three load to the same values
under PyYAML, `yaml::read_yaml()` and `__unicef_rdm_lookup` — which reads both
styles — so the files are interchangeable as *input*, not as bytes.

`generated_at` is **never auto-filled**, in any of the three languages, so two
exports of the same indicator from the same metadata vintage are byte-identical
and can be diffed. `stamp` adds a wall-clock stamp; `generated_at(<ISO-8601>)`
sets an explicit, reproducible one. The version in `generated_by` is parsed from
the `*! v` header of `unicefdata.ado`, so it can never go stale.

**`dims` is a contract, not a label.** Each entry is
`{dimension, codes[], names[]}` carrying the *real* codelist values for the
indicator's dataflow — read from the shipped `_unicefdata_dataflow_metadata.yaml`
(dimension values) and `_unicefdata_codelists.yaml` (labels), the same stores
Python and R read. `names` is written only when at least one label differs from
its code, and the routing dimensions (`REF_AREA`, `INDICATOR`, `TIME_PERIOD`)
are excluded. For `CME_MRY0T4` that is
`SEX [F, M, _T]` and `WEALTH_QUINTILE [Q1 … Q5, _T]` with names
`[Lowest, Second, Middle, Fourth, Highest, Total]` — identical to Python and R.
The card returns the same triple in `r(n_dims)`, `r(dim<i>)`,
`r(dim<i>_codes)` and `r(dim<i>_names)`, plus `r(dim<i>_ncodes)` (the true
count); `r(dims)` / `r(dims_all)` are the flat `DIM (c1 c2 …)` display forms
(`dims_all` keeps the routing dimensions as bare ids). The one-line
`Disaggreg.` row on the `info()` card stays a compact human rendering.

`r(dim<i>_codes)` and `r(dim<i>_names)` are both **`|`-joined**, never
space-joined: a codelist code can contain spaces — `HIV_AIDS.DATA_SOURCE`
carries `AIDS Indicator Survey 2003-04` — so a whitespace split would turn one
code into five (it did, in the card export). Only the human `DIM (c1 c2 …)`
display string is space-joined, and identically so in the three languages.

A dimension carrying more than 500 codes is a data universe rather than a
disaggregation codelist (`MNCH.DATA_SOURCE` has 2,878 entries on a single
48 KB line). Those are reported **without** `codes[]` — never a silent partial
list — with `r(dim<i>_ncodes)` giving the count. Python (`CARD_MAX_CODES`) and
R apply the identical cap to the identical shared store
(`_unicefdata_dataflow_metadata.yaml`), so a capped dimension is capped in all
three and `codes[]` cannot differ between the languages — asserted on a
27-indicator parity fixture (`qa/fixtures/card_dims_parity.yaml`) by the
Python, R and Stata suites.

### `search` — query the card store offline

```stata
* Free text over name, definition and the long-form texts
unicefdata search, text(life table)

* Card facets (all filters AND-compose, flags OR internally)
unicefdata search, type(Impact) sdg(3)
unicefdata search, flags(sowc countdown2030) sector(child)
unicefdata search, tag(mortality) custodian(UNICEF) limit(20)
```

`sdg()` is a **prefix** match that stops at a target boundary — the character
after the prefix must be a `.` or the end of the target, so `sdg(3.2)` →
`3.2.1` and `3.2.2`, `sdg(3)` is all of Goal 3, and `sdg(1)` never reaches
`16.2.1`; `type()` is an
exact match on the RBM results-chain type (`Impact`, `Outcome`, `Output`,
`Other`); `sector()`, `custodian()` and `tag()` are case-insensitive substrings;
`flags()` accepts `sdg sowc covid emergency countdown2030 unicef_custodian`
with or without the `is_` prefix — a `flags()` value that names no known flag
matches **nothing** and the unrecognised names come back in
`r(flags_unknown)`. `limit(0)` means no cap. Hits print as a table — code (a
blue `info()` link), name, sector, and the matched-field snippet when `text()`
was given — and come back in `r(codes)` with `r(n)` (total) and `r(n_shown)`.

Two rules hold for **every** filter, in all three languages. First, a
**supplied** filter that normalises to nothing — `sector("   ")`, `type("  ")`,
`sdg(.)`, a `flags()` naming no known flag — matches **zero** rows: a filter is
never silently dropped, and never degrades into "substring of the empty
string", which returned every row with a non-empty value in that field. Only
an *absent* option is "no filter". Second, matching folds case but the codes
that come back carry the registry's **own spelling** — the store has mixed-case
keys (`TRGT_2030_PV_CHLD_AllPOP_NATPOVL`) — so the three languages agree on the
result *strings*, not just on the rows.

**What is identical across the three languages, and what is not.** The three
implementations search the *same* universe — the shipped card store
`_unicefdata_indicators.yaml`, byte-identical in the Python, R and Stata trees
— with the same filter semantics (AND-composition, `flags()` OR-ing, the
`sdg()` boundary rule, case-insensitive substring matching, the same free-text
field list and precedence), so **the set of matching codes is identical** for
the same query in Stata, Python `search_indicators()` and R `unicefSearch()`.
What is *not* identical is the presentation and the return surface: Stata
prints a SMCL table and returns `r(codes)`/`r(n)`/`r(n_shown)`/`r(limit)`/
`r(flags_unknown)`, Python returns a `DataFrame` (with
`attrs['flags_unknown']`) and prints a plain-text table, and R returns a
tibble (with `attr(x, "flags_unknown")`) and prints nothing. Result *ordering*
also differs: Stata returns registry (file) order, Python sorts by
category then code, R sorts by code.

The older `unicefdata, search(keyword)` **option** is unchanged (code / name /
dataflow search over the SDMX registry, with `dataflow()`, `byflow`, the tier
switches and `clear`).

### Default RDM enrichment — display block + dataset characteristics

After every successful fetch, RDM metadata is attached **by default** for
each queried indicator that has RDM enrichment: an RDM block is displayed
per explicitly listed indicator (definition truncated to ~160 chars, sector,
SDG target, custodian/sources when present, the four long-form sections —
Why it matters, Concepts, Computation method, Limitations — a
`unicefdata describe` tip and, since v3.0.0, a link to the RDM record), and
`rdm_*` dataset characteristics are set. Python and R print the same block
since 3.0.0:

```stata
unicefdata, indicator(CME_MRY0T4) countries(BRA) clear
char list _dta[]
* _dta[rdm_definition_CME_MRY0T4], _dta[rdm_sector_CME_MRY0T4],
* _dta[rdm_domain_CME_MRY0T4], _dta[rdm_custodian_CME_MRY0T4],
* _dta[rdm_sources_CME_MRY0T4]   (rdm_sources_* stores the data_sources field)
* _dta[rdm_sdg_target_CME_MRY0T4] (SDG target, e.g. 3.2.1)
* _dta[rdm_flags_CME_MRY0T4]      (space-separated TRUE flags among sdg sowc
*                                  covid emergency countdown2030
*                                  unicef_custodian; omitted when none true)
* _dta[rdm_rationale_*], _dta[rdm_concepts_*], _dta[rdm_method_*],
* _dta[rdm_limitations_*]         (full multi-paragraph texts, real newlines)
```

**Display tiering:** the long-form sections show their first paragraph by
default (the header is annotated `(paragraph 1 of N — fullmetadata for all)`
when more exist); the `fullmetadata` option prints all paragraphs, and
`unicefdata describe` always prints everything with blank lines between
paragraphs. The characteristics always store the full text.

Indicators without an RDM record are simply skipped — never an error — and
a requested indicator that failed or was skipped (absent from the fetched
data) produces neither characteristics nor a display block. Bulk
downloads (`indicator(all)` or `dataflow()` without `indicator()`) skip the
display block but still set the characteristics for every fetched indicator
with enrichment.

Opt-outs: `nordmmeta` suppresses **both** the display block and the `rdm_*`
characteristics; `nometadata` suppresses the display block only and shortens
the header to the indicator, dataflow and observations (v3.0.0; the
characteristics are still set); `nochar` suppresses the characteristics only
(the display still prints). Char names are capped at Stata's 32-character limit: `-` maps
to `_` and codes longer than 17 characters are shortened deterministically
(first 11 chars + `_` + 5-digit hash tag; the longer `rdm_limitations_`
prefix caps its suffix at 16 characters: first 10 chars + `_` + the same
hash tag).

```stata
unicefdata, indicator(CME_MRY0T4) countries(BRA) nordmmeta clear   // no RDM display, no rdm_* chars
```

### `info()` — one merged card

`unicefdata, info(CME_MRY0T4)` prints **one merged card** (registry + RDM in
a single layout, one identity and one definition):

```
────────────────────────────────────────────────────────────────────────────────
 CME_MRY0T4 — Under-five mortality rate                                SDG 3.2.1
────────────────────────────────────────────────────────────────────────────────
 Definition   Probability of dying between birth and exactly 5 years of age,
              expressed per 1,000 live births
 Sector       Child mortality · Type: Impact
 Flags        SDG x   SOWC -   COVID -   Emergency -
 Dataflow     CME, GLOBAL_DATAFLOW
 Disaggreg.   SEX (F M _T) · WEALTH_QUINTILE (Q1 Q2 Q3 Q4 Q5 _T)
 Related (26) SP_NUM_CEF · MNCH_ANC4 · MNCH_SAB · MNCH_PNCNB · +22 more
 Links        methodology & limitations · RDM record · API query
────────────────────────────────────────────────────────────────────────────────
 Indicator details                                       full text: fullmetadata
────────────────────────────────────────────────────────────────────────────────
 Why it matters
              Mortality rates among young children are a key output indicator
              for child health and well-being, and, more broadly, for ...
 Concepts
              The under-five mortality rate as defined here is, strictly
              speaking, not a rate (i.e. the number of deaths divided by ...
 Computation method            (paragraph 1 of 5)
              The UN Inter-agency Group for Child Mortality Estimation (UN
              IGME) estimates are derived from national data from censuses, ...
 Limitations                   (paragraph 1 of 2)
              The UN IGME estimates are derived based on national data.
              Countries often use a single source as their official ...
────────────────────────────────────────────────────────────────────────────────
 Fetch: unicefdata, indicator(CME_MRY0T4) clear
────────────────────────────────────────────────────────────────────────────────
```

**One gutter, one width.** Labels start in column 2 and every value *and*
every narrative body starts in column 15, so the card has a single left edge;
the rules are bare `{hline}`s, which span `c(linesize)`, so the box always
matches the width its text wraps at — `set linesize 79` and `set linesize 160`
both render cleanly (this is asserted on captured renders in
`qa/test_rdm_card.do`, TESTs 28–30).

**Facts first, narrative after.** The quick facts — Definition (RDM full text
when available, else the registry description), `Sector · Type: · Source:`, an
ASCII flags glyph line (`x`/`-`, plus `Countdown2030 x` / `Custodian x` when
true), Dataflow, the one-line `DIM (codes)` disaggregations summary,
`Related (N)` with the first 4 codes as blue `info()` links plus a `+K more`
link to `describe`, and the Links line (describe · RDM record · API query as
browse links) — are **complete** before any long-form text. The long-form text
follows in its own **Indicator details** section, whose header carries a single
clickable `fullmetadata` link; the per-section annotation is a right-aligned
`(paragraph 1 of N)`, shown only when `N > 1`. An indicator with no long-form
record simply ends after the facts rule — no empty section header.

A long header name **wraps** into the gutter instead of being truncated, and
the related list is **deduped** (the RDM API repeats entries for 14
indicators). The URN and the full per-dimension Values/Codes breakdown print
only under `verbose`. A data
fetch with `verbose` prints the fuller RDM block per explicitly listed
indicator (sector, type, SDG, classification flags, linkified related
indicators) instead of the default compact block. All RDM content is
silently omitted when the indicator has no RDM enrichment, and the
fetch-time blocks are suppressed by `nordmmeta`.

`unicefdata describe` uses the same gutter and the same bare `{hline}` rules,
so its field rows line up and its wrapped paragraphs are rectangular.

### One indicator card, many renderers

`describe`, the `info()` card, `search` and the card export all read the **same
assembler**, `_unicef_indicator_card` (`src/_/_unicef_indicator_card.ado`) — no
lookup logic is duplicated across the surfaces. It resolves one indicator from
`_unicefdata_indicators.yaml` (RDM enrichment), `_unicefdata_indicator_details.yaml`
(long-form texts) and `_unicefdata_indicators_metadata.yaml` (SDMX codelist:
URN, dataflows, disaggregations) and returns the card as flat `r()` macros whose
names map one-to-one onto the Python and R card keys. It never errors: an
unknown code comes back as `r(found)=0` plus `r(message)`.

```stata
_unicef_indicator_card, indicator(CME_MRY0T4)
display "`r(citation)'"
* UNICEF. Under-five mortality rate (CME_MRY0T4). UNICEF RDM + SDMX, vintage 2026-08-17.
```

### Metadata files

Two YAML files back the RDM surface (authoritative in `src/_/`; installed
into `PLUS/_/` by the package manifests):

| File | Contents | Used by |
|------|----------|---------|
| `_unicefdata_indicators.yaml` | Short enrichment fields per indicator (rdm_id, definition, sector/domain, custodian, data sources, tags, SDG/SOWC/COVID/emergency flags, related indicators, names in fr/es/ar) | `describe`, default RDM display + `rdm_*` chars, `info()`, `verbose` block |
| `_unicefdata_indicator_details.yaml` | Long-form texts (full definition, numerator, denominator, rationale, concepts, limitations, computation method, SDG progress methodology) | `describe` (downloaded once and cached under `PLUS/_/` if not shipped) |

> **Sync preservation:** the Stata metadata sync (`unicefdata_sync`) now
> preserves the RDM enrichment when it regenerates
> `_unicefdata_indicators.yaml`: the existing file's rdm-schema keys are
> re-merged into the regenerated blocks (`_unicef_rdm_preserve`, map-schema
> output). The RDM fields themselves are still refreshed by the Python
> metadata sync (`python -m unicefdata.run_sync`).

A third store backs the country aggregates (v2.7.0):

| File | Contents | Used by |
|------|----------|---------|
| `_unicefdata_country_aggregates.yaml` | Country <-> aggregate memberships from UNICEF DAPM's Country-and-Region-Metadata ETL: UNICEF reporting and programme regions, World Bank income levels and regions, WHO regions, UNSD M49 regions and SIDS / LDC / LLDC lists, UNFPA and African Union regions (155 aggregates, 11 agencies); nesting inferred into `parent` | `unicefdata aggregates`, `addmeta()`, `geo_type` |

It is produced by the Python sync (`python -m unicefdata.crm_client`) and
mirrored byte-identically into `src/_/`. An installed copy is refreshed with
`unicefdata, sync(aggregates)` (or `unicefdata_sync, aggregates from(<checkout>/stata/src)`).

### `sync(rdm)` — refresh the shipped RDM stores (v2.6.0)

The SDMX sync targets *preserve* rdm_* keys but cannot *create* them, so a
stale or pre-RDM installed registry needs the shipped stores re-fetched:

```stata
unicefdata, sync(rdm)          // or: unicefdata_sync, rdm
```

Re-installs the six RDM reference stores (registry, long-form details,
vocabulary, reference-only records, retired dataflows, country aggregates)
into `PLUS/_/`.
Fetching them is this target's entire job, so zero stores fetched is an
error (r 601) rather than a silent success; `path()`/`suffix()` are refused
(the target always writes to the installed tree).

**Self-heal (v2.6.0):** once per session, if the installed registry lacks
the `rdm_synced_at` header the RDM sync stamps, the package refreshes the
RDM stores automatically (the `rdmonly` path - core stores are left alone).
A failed or vintage-stale refresh says so and names the manual fix; it never
breaks the command that triggered it.

---

## Country Aggregates (v2.7.0)

Which countries make up `UNICEF_LAC`? Which aggregates is Brazil part of? Both
answer offline from the shipped store, and the same functions exist in Python
and R.

```stata
unicefdata aggregates, members(UNICEF_LAC)        // 37 ISO3 codes; r(members) r(label) r(parent) ...
unicefdata aggregates, country(BRA)               // UNICEF_LAC, UNICEF_LACRO, WB_UMI, WHO_AMRO, ...
unicefdata aggregates, list agency(UNICEF) type(UNICEF_REP_REG_GLOBAL)
unicefdata aggregates, country(BRA) clear         // the same as a dataset in memory
```

Hierarchy roots (`UNICEF_REPORTING_REGIONS`, `UNICEF_PROGRAMME_REGIONS`) are
not listed; nested aggregates report their containing aggregate in `parent`
(`UNICEF_ESA` inside `UNICEF_SSA`). The warehouse publishes regional *values*
under these codes, so they are valid in `countries()`:

```stata
unicefdata, indicator(CME_MRY0T4) countries(UNICEF_SSA UNICEF_WCA BRA) year(2023) clear
```

`addmeta()` reads the same store. `region` is the UNICEF reporting region at
its top level (East Asia and Pacific, Europe and Central Asia, Latin America
and Caribbean, Middle East and North Africa, North America, South Asia,
Sub-Saharan Africa), `programme_region` the regional office (EAPRO ... WCARO),
`income_group` the current World Bank classification, `continent` the six
continents recomposed from UNSD M49; `sids`, `ldc`, `lldc` are 0/1 flags.
Each classification key also creates its `_code` companion (`region_code` =
`UNICEF_SSA`, `income_group_code` = `WB_LMI`, ...). Aggregate rows are left
empty.

```stata
unicefdata, indicator(CME_MRY0T4) year(2023) addmeta(region programme_region income_group continent sids) clear
tab region_code region if geo_type == 0
```

## Post-Production Options

### Output Formats

```stata
* Long format (default)
unicefdata, indicator(CME_MRY0T4) clear

* Wide format - years as columns (yr2015, yr2016, ...)
unicefdata, indicator(CME_MRY0T4) wide clear

* Wide indicators - indicators as columns
unicefdata, indicator(CME_MRY0T4 NT_ANT_HAZ_NE2_MOD) wide_indicators clear

* Wide dimensions - the values of a dimension as columns
* (value_F, value_M, value__T)
unicefdata, indicator(CME_MRY0T4) sex(ALL) wide_dimensions(sex) clear
```

No wide format merges observations. Every wide format has `geo_type` right
after `country`, and a dimension with more than one value in the result stays
an id column. Two rows for one cell that are not the same observation are
r(198), naming the cells (the long format returns them); two sources in one
cell split the row by `data_source`. A row with no period (`wide`), or with no
code in a pivot dimension, is left out with a note. A monthly period becomes
`yr2015_917` (three decimals, the point an underscore). With `raw`, a wide
format returns the rows as served, not reshaped. Two formats together, or an
option that reads as a format and is none (`wide_sex`), are r(198) before any
download. `wide_attributes()` is the deprecated alias of `wide_dimensions()`.

### Latest Value Per Series

```stata
unicefdata, indicator(CME_MRY0T4) latest clear
```

The most recent value of each series: a country, an indicator and its
dimension values (`sex(ALL)` keeps one row per sex), so the year may differ by
series. Two sources in the latest year are both kept, with the
`no_total_served` note. `latest` with `mrv()` is r(198) before any request.

### Most Recent Values (MRV)

```stata
unicefdata, indicator(CME_MRY0T4) mrv(3) clear
```

The N most recent values of each series, every row of those years.

### Circa (Nearest Year)

For each series (a country and its sex, age, wealth, ... values) the observation nearest the year; every year is requested, a tie goes to the earlier year, and rows with no value are skipped. The same rule in Python, R and Stata: see [circa: the nearest year](../README.md#circa-the-nearest-year). When some countries get another year, the `circa_year_used` note names them.

```stata
unicefdata, indicator(NT_ANT_HAZ_NE2) year(2015) circa clear
```

Where the dataflow serves `data_source_priority` (MNCH, NUTRITION,
CAUSE_OF_DEATH), `latest`, `mrv()` and `circa` take the source marked `"1"`
over another survey of the same calendar year, with the `source_priority_used`
note where the other would otherwise have been returned.

### Disaggregation Filters

> **3.0.0 changes results.** `_T` is the default for every dimension where it
> is served, return codes for an unknown country or indicator change, and
> `attributes()` that matches nothing leaves 0 observations. `raw` applies
> `countries()` and your selections, and no default; exact duplicate
> observations are dropped with a note (`keepduplicates` keeps them). See
> "Breaking changes" in [CHANGELOG.md](CHANGELOG.md). The variables and
> options of Stata, R and Python side by side are under "Output columns" in
> the [repository README](../README.md#output-columns): the core names are
> the same, Stata keeps only the columns served (and every one of them), R
> and Python always return the same set.

Every disaggregation option (`sex()`, `age()`, `wealth()`, `residence()`,
`maternal_edu()`, `education_level()`, `disability()`) follows one rule, the
same in R and Python (v3.0.0): one code, several (separated by spaces, `+` or
commas; any case), or `ALL` for every value, the total included.

```stata
* By sex
unicefdata, indicator(NT_ANT_HAZ_NE2) sex(_T M F) clear

* By wealth quintile: these three are the same request
unicefdata, indicator(CME_MRY0T4) countries(BGD) wealth(Q1 Q5) clear
unicefdata, indicator(CME_MRY0T4) countries(BGD) wealth(Q1+Q5) clear
unicefdata, indicator(CME_MRY0T4) countries(BGD) wealth(q1, q5) clear

* Every quintile and the total
unicefdata, indicator(CME_MRY0T4) countries(BGD) wealth(ALL) clear

* Combined
unicefdata, indicator(NT_ANT_HAZ_NE2) sex(_T M F) wealth(Q1 Q5) clear
```

- A dimension you do not select keeps its total `_T` wherever `_T` is served,
  whatever the indicator metadata says; the default is applied after the
  download, so every value is requested. Where `_T` is not served, age takes
  the first of `Y0T4 Y0T14 Y0T17 Y15T49 ALLAGE`, disability `PD`, and any
  other dimension keeps every value. Under `nofilter` no default is applied.
- Codes that are not served are dropped with a note listing the values that
  are; if none is served the result has 0 observations.
- A selection on a dimension the indicator does not have is ignored, with a
  note ("CME_MRY0T4 has no residence dimension; the selection U is
  ignored"), judged for each indicator.
- Each note with a code is also returned: `r(n_warnings)`, `r(warning_codes)`
  and `r(warning_k_code)`, `r(warning_k_message)`, `r(warning_k_hint)` (k = 1
  to 20), and `char _dta[unicefdata_warnings]`. The codes:
  `filter_not_served`, `dimension_absent`, `circa_year_used`,
  `no_total_served`, `source_priority_used`, `indicator_not_served` and
  `subnational_required`; Python returns the same in `attrs["warnings"]`, R in
  `attr(df, "warnings")`.
- When a default leaves out values the data serve, a note says which:

```
Note: CME_MRY0T4 - defaults applied; other values are available:
  sex: _T (default); also F M
  wealth: _T (default); also Q1 Q2 Q3 Q4 Q5
  Select them with the option, e.g. sex(F), or ALL for every value.
```

- `attributes()` (deprecated; with `wide_dimensions()` or `wide_indicators`)
  takes codes the same way, with the leading underscore optional (`_Q1` =
  `Q1`), and filters the rows the options above selected: compare quintiles
  with `wealth(ALL) attributes(_T _Q1 _Q5) wide_dimensions(wealth)`.

The same cases are tested in all three languages (QA DL-15):
`tests/fixtures/selection_cases.txt` at the repository root;
`python scripts/parity.py` runs them in the three and prints one table.

### Diagnose Empty Results (v2.4.0+)

When querying specific country+year combinations, the result may be empty.
Use the `diagnose` option to find out why:

```stata
* Year beyond available range
unicefdata, indicator(MNCH_CSEC) countries(BRA) year(2020) diagnose clear
return list
* r(query_status)    = "year_beyond_range"
* r(available_years) = "2000 2001 2002 ... 2019"
* r(nearest_year)    = 2019
* r(message)         = "Year 2020 is outside the available data range..."

* Gap in time series
unicefdata, indicator(NT_ANT_HAZ_NE2) countries(BRA) year(1990) diagnose clear
return list
* r(query_status)    = "year_not_found"
* r(available_years) = "1989 1996 2007 ..."
* r(nearest_year)    = 1989
```

Without `diagnose`, `r(query_status)` is still set on every call, as in Python
and R: `ok` with observations; `partial` when some of several indicators
returned observations and others none (each of those in `r(n_failed)` and
`r(failed_k_indicator)`, `r(failed_k_status)`, `r(failed_k_message)`);
`country_not_found` when the indicator is served but not for the requested
countries, `filtered_to_empty` when a selection matched nothing, with
`r(message)`; else `no_data`. A code that is not in the
shipped country or region list is still requested and named in a note; when none of the
codes is known, the status is `country_unknown`. The same value is stored in
`char _dta[unicefdata_query_status]`, and `char _dta[unicefdata_retrieved_at]`
records when the data came back. An indicator no dataflow serves exits with
r(677). A request the server or the connection refuses exits with its own
code (r(631) for a refused connection) and "Request failed".

---

## Command Reference

### Syntax

```stata
unicefdata, indicator(code) [options]
```

### Main Options

| Option | Description |
|--------|-------------|
| `indicator(code)` | Indicator code(s), e.g., `CME_MRY0T4` |
| `dataflow(name)` | SDMX dataflow (auto-detected if omitted) |
| `countries(list)` | ISO3 or aggregate codes, e.g., `ALB USA BRA`; omit for every country |
| `year(range)` | Years: single `2020`, range `2015:2023`, or list |

### Disaggregation Options

| Option | Description |
|--------|-------------|
| `sex(list)` | Sex: `_T` (total, default), `F`, `M`, several, or `ALL` |
| `wealth(list)` | Wealth quintiles: `Q1` to `Q5`, `_T`, several, or `ALL` |
| `residence(list)` | Urban/rural: `U`, `R`, `_T`, several, or `ALL` |
| `age(list)` | Age groups: one, several, or `ALL` |
| `maternal_edu(list)`, `education_level(list)`, `disability(list)` | Same rule; see [Disaggregation Filters](#disaggregation-filters) |

### Post-Production Options

| Option | Description |
|--------|-------------|
| `wide` | Years as columns (`yr2015`; a monthly period is `yr2015_917`); long is the default |
| `wide_indicators` | Indicators as columns, also for one indicator |
| `wide_dimensions(dims)` | One column per value of the named dimension(s), `value_<code>`; `wide_attributes()` is a deprecated alias |
| `latest` | Keep only the most recent value of each series; not with `mrv()` |
| `mrv(n)` | Keep the N most recent values of each series |
| `circa` | Find closest available year |
| `addmeta(keys)` | `indicator_name` is filled by default from the shipped registry (not with `raw`); `addmeta(indicator_name)` fills it from the indicator card. Country-level columns from the shipped country-aggregates store: `region` (UNICEF reporting region, top level), `programme_region`, `income_group`, `continent`, `wb_region`, `who_region`, `sids`, `ldc`, `lldc`; each classification key also creates its `_code` companion (`region_code`, ...) |

### Discovery Options

| Option | Description |
|--------|-------------|
| `search(term)` | Search indicators by keyword (code / name / dataflow) |
| `flows` | List all dataflows |
| `sectors` | List the sectors that have indicators, with counts |
| `dataflow(name)` | Show dataflow schema |
| `info(code)` | Show indicator info |

### Subcommands

| Subcommand | Description |
|------------|-------------|
| `unicefdata describe, indicator(code)` | Full RDM record for one indicator; `saving(file.yaml) [replace]` exports the card |
| `unicefdata search, [text() type() sdg() flags() sector() custodian() tag() limit()]` | Query the indicator card store offline (filters AND-compose) |
| `unicefdata, sync(target)` | Refresh the metadata YAMLs; `sync(aggregates)` re-fetches the country-aggregates store (validated before it replaces the installed copy) |
| `unicefdata aggregates, list [agency() type()] \| country(ISO3) \| members(CODE) [clear]` | Country <-> aggregate memberships from the shipped store, offline (v2.7.0) |

### Other Options

| Option | Description |
|--------|-------------|
| `clear` | Replace data in memory |
| `clearcache` | Drop the cached frames and exit (they are rebuilt on next use) |
| `noerror` | Suppress printed error messages (programmatic use); the failure is in `r(success)` and `r(successcode)` |
| `subnational` | Allow the subnational dataflows (ids ending `_SUBNAT`, `_SUB` or `_SUBNATIONAL`, or containing `_SUBNAT_`); without it such a first dataflow is r(198), and among several indicators that one is skipped with the `subnational_required` note |
| `raw` | Served column names and codes; no default; `countries()`, years and the selections you give still apply |
| `keepduplicates` | Keep exact duplicate observations (dropped with a note by default) |
| `fromfile(path)` | Load data from CSV fixture instead of API |
| `tofile(path)` | Save API response to CSV for offline testing |
| `verbose` | Show detailed progress |
| `debug` | Show debug information |

---

## Tiered Discovery

Discovery commands include tier filters to control which indicators appear:

```stata
* Default: Tier 1 only (verified and downloadable)
unicefdata, search(stunting) limit(10)

* Include Tier 2 (officially defined, no dataflow)
unicefdata, search(stunting) limit(10) showtier2

* Include Tier 3 (none ship, so the same rows as showtier2)
unicefdata, search(stunting) limit(10) showtier3

* Include all tiers
unicefdata, search(stunting) limit(20) showall

* Orphan indicators are the Tier 2 set; on its own this
* returns the default rows, so use showtier2 or showall
unicefdata, search(stunting) showorphans
```

### Tier Classification

Measured from the shipped `_unicefdata_indicators_metadata.yaml`:

| Tier | `tier_reason` | Count | Meaning |
|------|---------------|------:|---------|
| **Tier 1** | `metadata_and_data` | 500 | in the codelist AND has a dataflow mapping |
| **Tier 2** | `metadata_only_no_data` / `metadata_no_data` | 321 (315 + 6) | in the codelist, no dataflow mapping (the 6 `metadata_no_data` had one that UNICEF retired or unpublished) |
| **Tier 3** | `data_only_no_metadata` | **0** | in a dataflow but NOT in the codelist |

Total 821. The earlier four-tier table here (480 / 0 / 0 / 258, with Tier 4 as
"orphans") described a scheme replaced on 2026-01-25 and has not matched the
data since.

**Tier 2 and "orphan" are the same set.** Tier is assigned purely on whether a
dataflow mapping exists (`stata/src/py/enrich_stata_metadata_complete.py:79-104`,
assignment at `:187-197`). All 321 tier-2 indicators carry **no `dataflows` key at
all** - the generator writes that key only when a mapping exists (`:167-175`), so
it is an absent field rather than an empty list - and every indicator lacking it is
tier 2. That matters for
the search flags — see the `showtier2` / `showtier3` / `showorphans` notes in
`unicefdata.sthlp`.

**Tier 3 is empty by construction, not by coincidence.** The generator hardcodes
`has_metadata = True` before classifying
(`stata/src/py/enrich_stata_metadata_complete.py:187-197`), so the tier-3 branch
(`not has_metadata and has_data`) is unreachable, and nothing scans dataflow
contents for codes missing from the codelist — the only way a tier-3 candidate
could be found. A populated tier 3 did ship once (280 records, commit
`bcaac546`, 2026-01-18) and has been 0 since `326081be`.

---

## Common Indicators

### Child Mortality (SDG 3.2)

- `CME_MRM0` - Neonatal mortality rate
- `CME_MRY0T4` - Under-5 mortality rate

### Nutrition (SDG 2.2)

- `NT_ANT_HAZ_NE2_MOD` - Stunting prevalence
- `NT_ANT_WHZ_NE2` - Wasting prevalence

### Immunization (SDG 3.b)

- `IM_DTP3` - DTP3 coverage
- `IM_MCV1` - Measles coverage

### WASH (SDG 6)

- `WS_PPL_W-SM` - Safely managed water
- `WS_PPL_S-SM` - Safely managed sanitation

### Child Protection

- `PT_CHLD_Y0T4_REG` - Birth registration
- `PT_F_20-24_MRD_U18_TND` - Child marriage

---

## Library Structure

```
stata/
├── src/                        # Source code
│   ├── u/                      # User commands (public)
│   │   ├── unicefdata.ado      # Main command
│   │   └── unicefdata.sthlp    # Help documentation
│   ├── _/                      # Helper programs (internal)
│   │   ├── _unicef_*.ado       # YAML processing, metadata
│   │   └── __unicef_*.ado      # Private utilities
│   └── py/                     # Python metadata generators
├── qa/                         # Quality assurance (run_tests.do and the live suites)
├── examples/                   # Usage examples
└── ssc/                        # SSC distribution package
```

---

## Metadata Synchronization

### Refresh Metadata

```stata
* Full metadata refresh (recommended)
unicefdata_refresh_all, verbose

* Sync all metadata (verbose prints the metadata age; a warning when it is over 30 days old)
unicefdata_sync, verbose

* Force manual sync
unicefdata_sync, force verbose
```

### Staleness Warning

If metadata is >30 days old, you'll see a warning:

```
⚠ WARNING: Metadata is 45 days old (last sync: 2025-11-15)
```

---

## Quality Assurance

The Stata package includes a comprehensive test suite:

- `run_tests.do`: about 140 test ids across 17 families, some of them live
- Test families: CIRCA, DATA, DET, DISC, DL, EDGE, ENV, ERR, EXT, META, MULTI, PERF, REGR, SYNC, TIER, TRANS, XPLAT
- Results come from a gate run (`scripts/gate.py`, its `stata` step)

### Run Tests

```stata
cd qa
do run_tests.do
```

See [qa/README.md](qa/README.md) for test documentation.

---

## Troubleshooting

### Command Not Found

```stata
* Reinstall
github install unicef-drp/unicefData, package(stata) replace

* Or check ado path
adopath
which unicefdata
```

### Connection Errors

```stata
* Check internet
!ping sdmx.data.unicef.org

* Increase timeout
set timeout1 30
```

### Indicator Not Found

```stata
* Search for valid indicators
unicefdata, search(mortality)

* Check indicator tier
unicefdata, info(YOUR_INDICATOR)
```

### Metadata Issues

```stata
* Force refresh
unicefdata_refresh_all, verbose
```

---

## Dependencies

- **Stata:** Version 14+
- **Internet:** Required for API access
- **yaml package (3.0.1 or later):** a separate package, not part of
  unicefdata. On Stata 16+, `search()` uses it to load the indicator
  metadata into a cached frame, and installs it from GitHub, without output,
  the first time it is missing. If that fails, `search()` reads the metadata
  line by line instead (slower; no yaml needed).
  To install it yourself:
  `net install yaml, from("https://raw.githubusercontent.com/jpazvd/yaml/v3.0.2/src") replace force`

Check dependencies:

```stata
which yaml
```

---

## Version History

### v3.2.0 (2026-12-14)

- Breaking: an unchanged command can return other observations, variables, values or warnings; see [CHANGELOG.md](CHANGELOG.md)
- `yaml` is a dependency, no longer part of the package; on Stata 16+ it is installed from GitHub the first time it is needed
- The wide formats follow Python's and R's rules; `wide_dimensions()` pivots any dimension; `wide_attributes()` variables are now `value_<code>`; an unknown `wide*` option is r(198)
- `latest`, `mrv()` and `circa` keep every row of the period they choose and prefer `data_source_priority` 1 in a calendar year; a row with no period is never chosen; `dropna` applies before `mrv()`; `latest` with `mrv()` is r(198)
- In an indicator that has a dimension, a selection or a default keeps only the codes it names: the observations with no value in it are dropped
- `raw`: an explicit `_T` that an indicator does not serve keeps its observations
- `indicator_name` is filled by default; `data_source_priority` is returned where the dataflow serves it
- Several indicators, one served by no dataflow: the others' observations and `r(query_status)` `partial`; when every one is skipped for a subnational dataflow, r(198) (it was r(601))
- Warnings are returned in `r(warning_codes)` and `char _dta[unicefdata_warnings]`

### v3.1.0 (2026-12-10)

- `latest` and `mrv()` keep each series (a country, an indicator and its dimension values), as `circa` does, in Python and R too
- `raw` refuses a list of years, `circa`, `latest` and `mrv()`: r(198) before any request
- The dataflow order follows the spec's resolver, as in Python and R

### v3.0.0 (2026-12-03)

- One selection rule for every disaggregation option, the same in R and Python: `_T` is the default wherever it is served, several codes in one option are split, `ALL` selects every value
- `raw` applies `countries()` and your selections, and no default; exact duplicate observations are dropped with a note (`keepduplicates` keeps them)

### v2.7.0 (ships in 3.0.0)

- Country aggregates, offline: `unicefdata aggregates`, `sync(aggregates)`; `addmeta()` reads the shipped store

### v2.6.0 (2026-09-02)

- The package manifests install every YAML metadata store (`F` entries); `sync(rdm)` and the RDM self-heal

### v2.3.0 (2026-02-18)

- Frame-based discovery caching: indicator search parsed once per session, subsequent `search()` calls near-instantaneous (Stata 16+)
- New `__unicef_parse_indicators_yaml` bulk YAML parser and `_unicef_load_indicators_cache` frame cache manager
- `nocache` option to force re-parsing of metadata
- `clearcache` now also drops the indicators frame cache
- `unicefdata_sync` automatically invalidates cached frame after metadata refresh
- Archived vestigial `_query_indicators.ado` and `_query_metadata.ado` (inherited from wbopendata)

### v2.2.1 (2026-02-18)

- Fixed multi-indicator fallback overwrite bug
- Fixed search tier-filter bypass in first match block
- Fixed `latest`/`mrv` filter checking all required variables individually
- Removed corrupt `_unicef_fetch_with_fallback.ado`
- Removed dead code in get_sdmx.ado (-74 lines)
- Fixed Sao Tome country name match
- Dynamic label loop count replaces hardcoded value

### v2.2.0 (2026-02-10)

- Input validation: `wide_indicators` (single indicator), `attributes()` (missing format), `circa` (missing year) now raise errors
- Compound quoting fix for `fromfile()` paths with special characters
- Dataset/variable char metadata for self-documenting .dta files
- QA suite expanded: 63 tests across 16 families (100% pass rate)
- New test families: DATA, MULTI, PERF, REGR; DET expanded from 6 to 11

### v2.1.0 (2026-02-07)

- Added `clearcache` subcommand — drops cached frames and reloads metadata
- 3-tier path resolution (PLUS -> findfile/adopath -> cwd) replaces hardcoded paths
- 404 errors now include tried dataflows in messages
- Cross-language fixture tests (12/12 passing)

### v2.0.4 (2026-02-01)

- Fixed false warning for valid disaggregation filters
- Updated examples documentation

### v2.0.0 (2026-01-31)

- Fixed SYNC-02 enrichment bug
- All 38/38 QA tests passing
- Cross-platform alignment

### v1.10.0 (2026-01-19)

- Regression snapshot testing
- Country name generation
- Enhanced UTF-8 support

See `help unicefdata_whatsnew` for complete version history.

---

## Acknowledgments

This package was developed at the UNICEF Data and Analytics Section. The author gratefully acknowledges the collaboration of **Lucas Rodrigues**, **Yang Liu**, and **Karen Avanesian**, whose technical contributions and feedback were instrumental in the development of this Stata package.

Special thanks to **Yves Jaques**, **Alberto Sibileau**, and **Daniele Olivotti** for designing and maintaining the UNICEF SDMX data warehouse infrastructure that makes this package possible.

The author also acknowledges the **UNICEF database managers** and technical teams who ensure data quality, as well as the country office staff and National Statistical Offices whose data collection efforts make this work possible.

Development of this package was supported by UNICEF institutional funding for data infrastructure and statistical capacity building. The author also acknowledges UNICEF colleagues who provided testing and feedback during development, as well as the broader open-source Stata community.

Development was assisted by AI coding tools (GitHub Copilot, Claude). All code has been reviewed, tested, and validated by the package maintainers.

## Disclaimer

**This package is provided for research and analytical purposes.**

The `unicefData` package provides programmatic access to UNICEF's public data warehouse. While the author is affiliated with UNICEF, **this package is not an official UNICEF product and the statements in this documentation are the views of the author and do not necessarily reflect the policies or views of UNICEF**.

Data accessed through this package comes from the [UNICEF Data Warehouse](https://sdmx.data.unicef.org/). Users should verify critical data points against official UNICEF publications at [data.unicef.org](https://data.unicef.org/).

This software is provided "as is", without warranty of any kind, express or implied, including but not limited to the warranties of merchantability, fitness for a particular purpose and noninfringement. In no event shall the authors or UNICEF be liable for any claim, damages or other liability arising from the use of this software.

The designations employed and the presentation of material in this package do not imply the expression of any opinion whatsoever on the part of UNICEF concerning the legal status of any country, territory, city or area or of its authorities, or concerning the delimitation of its frontiers or boundaries.

## Data Citation and Provenance

**Important Note on Data Vintages**

Official statistics are subject to revisions as new information becomes available and estimation methodologies improve. UNICEF indicators are regularly updated based on new surveys, censuses, and improved modeling techniques. Historical values may be revised retroactively to reflect better information or methodological improvements.

**For reproducible research and proper data attribution, users should:**

1. **Document the indicator code** - Specify the exact SDMX indicator code(s) used (e.g., `CME_MRY0T4`)
2. **Record the download date** - Note when data was accessed (e.g., "Data downloaded: 2026-02-09")
3. **Cite the data source** - Reference both the package and the UNICEF Data Warehouse
4. **Archive your dataset** - Save a copy of the exact data used in your analysis

**Example citation for data used in research:**

> Under-5 mortality data (indicator: CME_MRY0T4) accessed from UNICEF Data Warehouse via unicefData Stata package (v3.2.0) on 2026-12-14. Data available at: https://sdmx.data.unicef.org/

This practice ensures that others can verify your results and understand any differences that may arise from data updates. For official UNICEF statistics in publications, always cross-reference with the current version at [data.unicef.org](https://data.unicef.org/).

## Citation

If you use this package, please cite:

> Azevedo, Joao Pedro (2026). "unicefdata: Unified access to UNICEF indicators across R, Python, and Stata." Mimeo, UNICEF Chief Statistician Office.

---

## Development

Development assisted by AI coding tools (GitHub Copilot, Claude). All code reviewed and validated by maintainers.

---

## Author

**Joao Pedro Azevedo** ([@jpazvd](https://github.com/jpazvd))
Chief Statistician, UNICEF Data and Analytics Section
Email: jpazevedo@unicef.org
Website: [jpazvd.github.io](https://jpazvd.github.io/)

---

## License

MIT License - See [LICENSE](../python/LICENSE)

## Support

- **GitHub Issues:** [github.com/unicef-drp/unicefData/issues](https://github.com/unicef-drp/unicefData/issues)
- **Help:** `help unicefdata`
- **Test Suite:** [qa/README.md](qa/README.md)

## Contributing

See [CONTRIBUTING.md](../CONTRIBUTING.md) for detailed guidelines.
