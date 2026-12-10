# UNICEF RDM API Reference

**Reference Data Manager (RDM) API** — UNICEF's registry of indicator reference metadata:
definitions, numerator/denominator, methodology, sectors/domains, SDG classifications,
custodians, data sources, tags, and multilingual names for countries and regions.

This document is the companion reference for enriching `unicefData` query results
(see [RDM_INTEGRATION_PLAN.md](RDM_INTEGRATION_PLAN.md)). The RDM API is **not** the data
API — observations come from the SDMX API documented in
[UNICEF_Open_Data_API_Comprehensive_Guide.md](UNICEF_Open_Data_API_Comprehensive_Guide.md).
RDM is where the *meaning* of each indicator lives.

| | |
|---|---|
| Base URL | `https://rdmapi.unicef.org` |
| Swagger UI | <https://rdmapi.unicef.org/api/doc/index.html> |
| OpenAPI spec (machine-readable) | <https://rdmapi.unicef.org/swagger/v1/swagger.json> (Swagger 2.0) |
| API version | v2.0 |
| Contact | UNICEF, <data@unicef.org>, <https://data.unicef.org/> |
| Authentication | None required for **published** records. An API key (not publicly issued) additionally exposes unpublished indicators on the list endpoints. |
| Response format | JSON for `/api/*` endpoints; **SDMX-ML XML** for `/sdmx/codelists/*` endpoints |
| Verified against live API | 2026-08-16 |

---

## 1. Conventions and gotchas (verified live)

1. **Join key for unicefData:** `GET /api/indicators/{code}` accepts **either** the RDM
   short `code` or the SDMX/Helix `helixCode` — `ANC4` and `MNCH_ANC4` return the identical
   record (`indicatorId` 526). unicefData indicator codes are helix codes, so they resolve
   directly with no translation table.
2. **Numeric vs string route dispatch:** `/api/indicators/{id}` and `/api/indicators/{code}`
   are the same URL template; an all-digit segment is treated as the integer `indicatorId`
   (`/api/indicators/208` → `DM_POP_U18`), anything else as a code.
3. **Unknown code** → `404` with a `ProblemDetails` body.
4. **Unpublished indicators 404 on the numeric-ID route but resolve on the code route:**
   `GET /api/indicators/{id}` returns `404` for an unpublished indicator, while
   `GET /api/indicators/{code}` returns `200` with the full record for the same
   indicator. `rdm_client.fetch_rdm_indicators()` therefore falls back to the code
   route whenever the ID route fails.
5. **Codelist versions** (`/sdmx/codelists/*`): the `{version}` path segment allows at most
   one decimal digit; `1.03` → `406` `ProblemDetails`. Use `1.0`, `1.3`, ….
6. **`/sdmx/codelists/*` return SDMX-ML XML**, not JSON, despite living on the RDM host.
   Parse with an XML/SDMX parser (same tooling as the SDMX REST codelist endpoints).
7. **Date fields are locale-formatted strings** (`"1/9/2024 6:25:35 PM"`), frequently empty
   (`""`), and occasionally proper ISO — do not parse as ISO 8601 without a fallback.
8. **`sector` / `domain` / `subdomain` on `IndicatorItem` are numeric strings**
   (e.g. `"9"`, `"10"`), i.e. IDs into `/api/sectors`, `/api/sectors/domains`,
   `/api/sectors/subdomains` — resolve them against those lookups to get names.
9. **Payload sizes** (2026-08-16): `/api/indicators` ≈ 1.1 MB (1,070 records, 557 published);
   `/api/countries/current` ≈ 216 KB; `/api/regions/series` ≈ 350 KB; `/api/tags` ≈ 45 KB.
   No pagination anywhere — every list endpoint returns the full set in one response.
10. **Coverage vs unicefData registry** (2026-08-16): 552 of the 738 indicators in
    `metadata/current/_unicefdata_indicators.yaml` (75%) match an RDM record by
    helixCode/code. The unmatched remainder is dominated by `COD_*` cause-of-death series
    (borrowed WHO estimates) and a few `CME_*` sub-series. **Enrichment must be
    best-effort**, never a hard requirement.
11. No rate-limit headers were observed; be polite anyway (cache aggressively, sync-time
    bulk pulls rather than per-query calls).

---

## 2. Endpoint catalog

35 endpoints, all `GET` except the two `POST /api/howmany*`. None require authentication
for published content.

### 2.1 Indicators — the enrichment core

| Method | Path | Purpose |
|---|---|---|
| GET | `/api/indicators` | All indicators, names only (no attributes). Without an API key returns **published only**. |
| GET | `/api/indicators/{id}` | One indicator, **all attributes and related objects**, by integer `indicatorId`. |
| GET | `/api/indicators/{code}` | Same, by `code` **or** `helixCode` (verified equivalent). Also works for unpublished indicators. |
| GET | `/api/indicators/agency/{agencyCode}` | Indicator list filtered by owner agency (see `/api/sectors/agencies` for codes). |
| GET | `/api/indicators/spstatement/{statementCode}` | Indicator list by Strategic Plan statement helix code. |

**Responses:** list endpoints → `IndicatorItem[]` (shallow: `indicatorId`, `code`,
`helixCode`, `ownerAgency`, `sector`/`domain`/`subdomain` IDs, `isPublished`,
`language2Name`, edit audit fields). Single-record endpoints → full `IndicatorItem`
including `attributes[]`, `classifications[]`, `tags[]`, custodians, data sources, etc.
(§3.1). `404` + `ProblemDetails` if not found.

```bash
curl -s https://rdmapi.unicef.org/api/indicators/CME_MRY0T4
```

```jsonc
{
  "indicatorId": 138, "code": "MRY0T4", "helixCode": "CME_MRY0T4",
  "ownerAgency": { "id": 1, "organization": "United Nations Children's Fund" },
  "sector": "5", "domain": "6", "subdomain": "",
  "isPublished": true,
  "attributes": [
    { "attributeCode": "NAME",        "value": "Under-five mortality rate", "languageISO": "eng", ... },
    { "attributeCode": "DEFINITION",  "value": "Probability of dying between birth and exactly 5 years of age, expressed per 1,000 live births", ... },
    { "attributeCode": "SDG_METHOD",  "value": "The UN Inter-agency Group for Child Mortality Estimation (UN IGME) estimates are derived from...", ... },
    ...
  ],
  "classifications": [
    { "name": "Is SDG Progress indicator", "type": "boolean", "value": "true" },
    { "name": "Is Emergency Indicator",    "type": "boolean", "value": "false" }, ...
  ],
  "type": { "typeName": "Impact" },
  "relatedIndicators": [ { "indicatorId": 526, "code": "ANC4", "helixCode": "MNCH_ANC4", ... }, ... ]
}
```

### 2.2 Countries

| Method | Path | Purpose |
|---|---|---|
| GET | `/api/countries` | All existing **and former** countries. |
| GET | `/api/countries/current` | Current countries only. |
| GET | `/api/countries/organizations` | Organizations responsible for country names (UNICEF, UNSD, …). |

Response: `CountryItem[]` — `iso3`, `m49`, `cndcountryCode`, flags
(`isCurrent`, `isSOWC`, `isCountDown`, `isPublished`), region memberships
(`regions[].regionCndCode`, e.g. `UN_LATINAME`, `SDG_SIDS`), and multilingual names per
naming organization (`language2Name[]`).

### 2.3 Regions

| Method | Path | Purpose |
|---|---|---|
| GET | `/api/regions` | All regions. |
| GET | `/api/regions/byseries/{RegionSeriesId}` | Regions in one series. |
| GET | `/api/regions/series` | Region series, e.g. "UNICEF Reporting Regions", "World Bank Regions" (with custodians and member regions). |
| GET | `/api/regions/collections` | Region collections, e.g. "UNICEF Regions". |

Response: `RegionItem[]` — `cndregionalCode` (e.g. `UNICEF_GLOBAL`), `m49`, `level`,
parent region, member countries, multilingual names, owning collection/series.

### 2.4 Sectors / domains / subdomains (DAIU technical taxonomy)

| Method | Path | Purpose |
|---|---|---|
| GET | `/api/sectors` | All DAIU technical sectors (with nested domains). |
| GET | `/api/sectors/domains` | All domains. |
| GET | `/api/sectors/subdomains` | All subdomains. |
| GET | `/api/sectors/agencies` | Agencies contributing to RDM (UNICEF, UNSD, WB, …) — also the code source for `/api/indicators/agency/{agencyCode}`. |

These are the lookups that resolve the numeric `sector`/`domain`/`subdomain` strings on
`IndicatorItem` (gotcha #8).

### 2.5 Strategic Plan

| Method | Path | Purpose |
|---|---|---|
| GET | `/api/strategicplan` | All Strategic Plan goal areas. |
| GET | `/api/strategicplan/goalarea/{areaID}` | One goal area by integer ID. |
| GET | `/api/strategicplan/statements` | All SP statements. |
| GET | `/api/strategicplan/statement/{statementCode}` | One statement by helix code. |
| GET | `/api/strategicplan/statement/id/{statementID}` | One statement by integer ID. |
| GET | `/api/strategicplan/statements/area/{SPAreaCode}` | Statements of a goal area, by helix code (`GA_1`, `GA_2`, …). |

### 2.6 Small lookup tables

| Method | Path | Returns |
|---|---|---|
| GET | `/api/collectionprocesses` | Collection processes/mechanisms (`CollectionProcessItem[]`: name, code, `dataCollection`, `dataRelease`). |
| GET | `/api/custodians` | Indicator/region-series custodians (`CustodianItem[]`). |
| GET | `/api/datasources` | Indicator data sources (`DataSourceItem[]`). |
| GET | `/api/IndicatorClassifications` | Classification dimensions — "Is SDG Indicator", "Is SOWC", "IsCovid", … (`IndicatorClassificationItem[]`). |
| GET | `/api/tags` | Indicator tags with member indicator IDs (`TagItem[]`). |
| GET | `/api/languages` | Languages used for multilingual names (English, French, Spanish, Arabic). |
| GET | `/api/YearAssignmentMethods` | Year-assignment methods, e.g. "Start of Fieldwork" (`YearAssignmentMethodItem[]`). |

Note the mixed casing of `/api/IndicatorClassifications` and `/api/YearAssignmentMethods`
— routes appear to be case-insensitive in practice, but preserve the documented casing.

### 2.7 SDMX codelist bridge (`/sdmx/*` — returns SDMX-ML **XML**)

| Method | Path | Purpose |
|---|---|---|
| GET | `/sdmx/codelists/indicators/{Version}/{Agency}/{IndicatorCodelist}` | Published indicators codelist for an agency, e.g. `/sdmx/codelists/indicators/1.0/UNICEF/CL_UNICEF_INDICATOR`. Indicators *borrowed* by other agencies are excluded. |
| GET | `/sdmx/codelists/domains/{Version}/{Agency}/{Codelist}` | Agency/sector/domain/subdomain as an SDMX category scheme, e.g. `.../1.0/UNICEF/CS_UNICEF`. |
| GET | `/sdmx/codelists/countries/{version}` | Country codelist (published countries only). |
| GET | `/sdmx/codelists/regions/{version}` | Regions codelist. |

All four: `{version}` with more than one decimal digit → `406 ProblemDetails`.
These overlap with what unicefData already pulls from
`sdmx.data.unicef.org/ws/public/sdmxapi/rest/codelist/...`; RDM is the upstream source.

### 2.8 Natural-language query (`HowMany`)

| Method | Path | Purpose |
|---|---|---|
| POST | `/api/howmany?question=...` | Ask a question in English; returns detected location/indicator/year plus matching data points. |
| POST | `/api/howmany/mlt?question=...&locationCode=...&indicatorCode=...&indicatorID=...` | "More like this" follow-up. `indicatorID` is a Solr-wildcarded data-point ID. |

Parameters go in the **query string**; the body is empty. Response: `ApiIndResponse`
(§3.3). Verified example:

```bash
curl -s -X POST "https://rdmapi.unicef.org/api/howmany?question=What%20is%20the%20under-five%20mortality%20rate%20in%20Brazil%3F"
# -> locationDetected: "Brazil" (BRA), indicatorCodeDetected: "CME_ARR_U5MR",
#    indicators[0].sdmx_dataquery: "ag=UNICEF&df=CME&ver=1.0&dq=BRA.CME_ARR_U5MR..&startPeriod=2023"
```

Matching is fuzzy (the example resolved to the *annual rate of reduction* variant, not
`CME_MRY0T4` itself) — useful for discovery/search features, not for deterministic joins.
Each hit carries a ready-to-use `sdmx_dataquery` string for the data API.

---

## 3. Response schemas

Field lists from the OpenAPI spec (`definitions`), types abbreviated. Only the models a
client actually receives are listed; internal EF-navigation models (`Indicator`,
`Country`, `Region`, `User`, …) referenced inside `CountryOrganization` etc. are omitted.

### 3.1 `IndicatorItem` (required: `indicatorId`, `isPublished`)

| Field | Type | Notes |
|---|---|---|
| `indicatorId` | int | Stable integer ID. |
| `code` | string | RDM short code (e.g. `ANC4`). |
| `helixCode` | string | SDMX/Helix code (e.g. `MNCH_ANC4`) — **the unicefData join key**. |
| `ownerAgency` | `CountryOrganization` | Owner agency (`{id, organization, code}`). |
| `sector`, `domain`, `subdomain` | string | Numeric ID strings — resolve via `/api/sectors*` (gotcha #8). |
| `isPublished` | bool | Publication status. |
| `language2Name` | object | `{"English": "…", "French": "…", …}` display names. |
| `attributes` | `IndicatorAttribute[]` | The metadata payload — see vocabulary below. Single-record endpoints only. |
| `collectionMechanism` | `CollectionProcessItem` | e.g. CRAVE. |
| `strategicPlanArea` / `strategicPlanStatement` | items | SP linkage. |
| `classifications` | `IndicatorClassificationItem[]` | Boolean flags: "Is SDG Progress indicator", "Is SOWC", "IsCovid", "Is Emergency Indicator", "Is UNICEF reporting", … (`{name, type, value}`). |
| `custodian`, `coCustodians`, `dataCompilers`, `dataProviders` | `CustodianItem` / arrays | Governance roles. |
| `yam` | `YearAssignmentMethodItem` | Year-assignment method. |
| `tags` | `TagItem[]` | Free tags (`{tagName}`). |
| `relatedIndicators` | `RelatedIndicatorItem[]` | `{indicatorId, code, helixCode, language2Name}`. |
| `dataSources` | `DataSourceItem[]` | `{id, sourceName}`. |
| `agencies` | `CountryOrganization[]` | Agencies using the indicator. |
| `type` | `IndicatorTypeItem` | e.g. `{typeName: "Impact"}`. |
| `parent` | `RelatedIndicatorItem` | Parent indicator, if any. |
| `editedBy/Date`, `createdBy/Date`, `changePublishStatusBy/Date` | string | Audit trail (string dates — gotcha #7). |

### 3.2 `IndicatorAttribute` and the observed attribute vocabulary

`IndicatorAttribute`: `attributeId`, `attributeName`, `attributeCode`, `displayName`,
`value`, `version`, `languageId`/`language`/`languageISO`, `isMultilingual`, `weight`
(display order), `prevVersions[] {value, version, createdBy}`,
`files[]` (`IndicatorAttributeFile`: `path`, `fileName`, `title`, … — use `path` to
retrieve the file).

Attribute codes observed live (weight in parentheses):

| `attributeCode` | Meaning |
|---|---|
| `NAME` (1) | Indicator name (multilingual). |
| `DEFINITION` (3) | Indicator definition (multilingual). |
| `NUM_DEFINITION` (4) / `DEN_DEFINITION` (5) | Numerator / denominator definitions. |
| `ADD_DET` (6) | Additional details (e.g. "Expressed in thousands"). |
| `POP_AGGR` (7) | Population used for aggregation. |
| `METH_AGGR` (8) | Aggregation method. |
| `SUMMARY_RAT` (11) | Summary / rationale. |
| `SDG_CONCEPTS` (103) | SDG metadata: concepts. |
| `SDG_LIMIT` (104) | SDG metadata: limitations. |
| `SDG_METHOD` (105) | SDG metadata: computation method. |
| `SDG_PROGRESS` (122) | SDG progress methodology. |

The set varies by indicator (SDG blocks appear only on SDG-linked indicators). Treat the
vocabulary as open — key by `attributeCode`, keep unknown codes.

### 3.3 Other client-facing models

- **`CountryItem`** — `countryId`, `iso3`, `m49`, `cndcountryCode`, `isCurrent`, `isSOWC`,
  `isCountDown`, `isPublished`, `regions[]` (`CountryRegionsItem`: country/region IDs +
  `regionCndCode`), `language2Name[]` (`CountryNameItem`: value + naming `organization`),
  `sectorPriorities[]`.
- **`RegionItem`** — `regionId`, `m49`, `altName`, `status`, `level`, `description`,
  `cndregionalCode`, `organization`, `language2Name[]`, `countries[]`, `parentRegionID`,
  `parentCndregionalCode`, `collection`, `series`.
- **`RegionSeriesItem`** — `regionSeriesId`, `code`, `name`, `description`, `custodians[]`, `regions[]`.
- **`RegionCollectionItem`** — `regionCollectionId`, `code`, `name`, `regions[]`.
- **`SectorItem`** — `sectorId`, `name`, `shortName`, `helixName`, `domains[]`, `agencies[]`.
- **`DomainItem`** — `domainId`, `sectorId`, `sectorName`, `name`, `shortName`, `subdomains[]`.
- **`SubdomainItem`** — `subdomainId`, `sectorId`, `domainId`, names.
- **`CollectionProcessItem`** — `collectionProcessId`, `name`, `code`, `description`,
  `dataCollection`, `dataRelease`.
- **`CustodianItem`** — `id`, `name`, `code`. **`DataSourceItem`** — `id`, `sourceName`.
- **`IndicatorClassificationItem`** — `iclassId`, `name`, `type`, `value`, `code`.
- **`StrategicPlanAreaItem`** — `id`, `name`, `description`, `code` (`GA_1`, …).
  **`StrategicPlanStatementItem`** — `id`, `statement`, `code`, `spArea`.
- **`TagItem`** — `id`, `tagName`, `indicators[]` (member indicator IDs).
- **`YearAssignmentMethodItem`** — `yamId`, `name`, `code`.
- **`LanguageItem`** — `languageID`, `name`, `isO6392` (eng/fre/spa/ara).
- **`CountryOrganization`** — `id`, `organization`, `code` (agency lookup).
- **`ApiIndResponse`** (HowMany) — `message`, `errorCountry`, `errorIndicator`,
  `locationDetected`, `locationCode`, `indicatorDetected`, `indicatorCodeDetected`,
  `yearDetected`, `similarIndicators[]`, `numResults` (required), `spellcheckSuggestions[]`,
  `indicators[]` (`SearchIndicatorItem`), `indicatorsDetected[]`, `indicatorsNoData[]`.
- **`SearchIndicatorItem`** — `id`, `value`, `timeperiod`, `location`, `locationCode`,
  `attributes[]`, `dimensions[]`, `source`, `dataflow` (e.g. `UNICEF|CME`), `indicator`,
  `indicatorName`, **`sdmx_dataquery`** (ready-made data-API query), `score`.
- **`ProblemDetails`** (errors) — `type`, `title`, `status`, `detail`, `instance`, `extensions`.

---

## 4. Mapping RDM → unicefData enrichment fields

Current `metadata/current/_unicefdata_indicators.yaml` records carry
`code, name, dataflow, sdg_target, unit, description, dimensions, source` — with
`sdg_target`, `unit`, `description` largely null/empty. RDM fills them and adds more:

| unicefData field (existing → proposed) | RDM source |
|---|---|
| `name` (cross-check) | `attributes[NAME]` / `language2Name.English` |
| `description` (fill) | `attributes[DEFINITION]` |
| `sdg_target` (fill) | `classifications` — the **string-typed** `"SDG Indicator"` classification carries the actual SDG target (e.g. `"3.2.1"` for `CME_MRY0T4`); filled only when the registry field is empty/null. The boolean `"Is SDG Progress indicator"` classification feeds `is_sdg` separately. |
| **new** `numerator` / `denominator` | `attributes[NUM_DEFINITION / DEN_DEFINITION]` |
| **new** `aggregation_method`, `aggregation_population` | `attributes[METH_AGGR / POP_AGGR]` |
| **new** `rationale` | `attributes[SUMMARY_RAT]` |
| **new** `methodology`, `limitations`, `concepts` | `attributes[SDG_METHOD / SDG_LIMIT / SDG_CONCEPTS]` |
| **new** `sector`, `domain`, `subdomain` | `sector/domain/subdomain` IDs resolved via `/api/sectors*` |
| **new** classification flags `is_sdg`, `is_sowc`, `is_covid`, `is_emergency`, `is_countdown2030`, `is_unicef_custodian` + string `sp_indicator` | `classifications[]` (full catalog in §5.1) |
| **new** `custodian`, `data_sources` | `custodian.name`, `dataSources[].sourceName` |
| **new** `tags`, `related_indicators`, `indicator_type` | `tags[]`, `relatedIndicators[].helixCode`, `type.typeName` |
| **new** `names_i18n` (fr/es/ar) | `language2Name` + multilingual `attributes` |
| **new** `rdm_id`, `rdm_is_published` | `indicatorId`, `isPublished` (provenance) |

See [RDM_INTEGRATION_PLAN.md](RDM_INTEGRATION_PLAN.md) for how and where these land in the
sync pipeline and the three language packages.

---

## 5. Field vocabularies (data dictionary)

The RDM API carries these vocabularies as **bare labels — no definition text exists
anywhere in the API** (verified against `/api/IndicatorClassifications` and the full
cached record set, 2026-08-17). Definitions below are supplied by us, with their
provenance stated.

The machine-readable form of this dictionary ships with the packages as
`metadata/current/_unicefdata_rdm_vocabulary.yaml` (mirrored to the Python, R, and
Stata metadata trees like its sibling YAMLs): the classification catalog with
enrichment keys (§5.1), observed indicator-type counts (§5.2), observed SDG targets
(§5.3), the sector→domain→subdomain taxonomy (§5.4), plus custodians, data sources,
collection processes, year-assignment methods, and tags resolved to indicator helix
codes — emitted vintage-stamped by the metadata sync (`fetch_rdm_lookups()` +
the fetched record set). Intended consumers (not yet implemented): search validation,
card labels, factsheet chips, and regeneration of this section.

### 5.1 Classification catalog (`/api/IndicatorClassifications` — the complete set)

| Classification | Type | Meaning | Enrichment key |
|---|---|---|---|
| SDG Indicator | string | The indicator's SDG target number (e.g. `3.2.1`, incl. lettered targets `2.2.2a`, `1.b.1`) | `sdg_target` (fill-if-empty) |
| Is SDG Progress indicator | boolean | Used in UNICEF's SDG progress assessment | `is_sdg` |
| Is SOWC | boolean | Appears in the State of the World's Children statistical tables | `is_sowc` |
| IsCovid | boolean | COVID-19-relevant indicator | `is_covid` |
| Is Emergency Indicator | boolean | Used in emergency/humanitarian reporting | `is_emergency` |
| Strategic Plan Indicator | string | UNICEF Strategic Plan indicator reference | `sp_indicator` |
| IsCountdown2030 | boolean | Part of the Countdown to 2030 initiative set | `is_countdown2030` |
| Is UNICEF reporting custodian | boolean | UNICEF is the custodian agency reporting this indicator | `is_unicef_custodian` |

Values arrive as strings (`"true"`/`"false"` for booleans). The catalog is closed today
(8 entries) but treat it as open — sync unknown classifications by slugified name.

### 5.2 Indicator types (`type.typeName`)

Coverage: only 73 of 549 RDM records carry a type (Outcome 42, Impact 24, Output 4,
Other 3); untyped records simply omit `indicator_type`. The labels follow UNICEF
**results-based management (RBM) results-chain** convention — *these definitions are RBM
usage, not API text*:

| Type | RBM meaning | Example |
|---|---|---|
| Impact | Long-term change in the lives of children (goal level) | `CME_MRY0T4` under-five mortality |
| Outcome | Change in the determinants: coverage, behavior, institutional capacity | `MNCH_ANC4` antenatal care 4+ visits |
| Output | Direct deliverable of supported programmes | `SP_NUM_CEF` births in UNICEF-supported facilities |
| Other | Outside the results chain (contextual/demographic) | — |

### 5.3 SDG targets present in the synced registry (2026-08-17 vintage)

34 distinct targets across Goals 1, 2, 3, 4, 5, 6, 8, 16: `1.3.1`, `1.4.1`, `1.b.1`,
`2.1.2`, `2.2.1`, `2.2.2a`, `2.2.2b`, `2.2.4`, `3.1.1`, `3.1.2`, `3.2.1`, `3.2.2`,
`3.3.1`, `3.7.1`, `3.7.2`, `3.8.1`, `4.1.1`, `4.1.4`, `4.2.1`, `4.2.2`, `5.1.1`,
`5.2.1`, `5.2.2`, `5.3.1`, `5.3.2`, `5.6.1`, `5.b.1`, `6.1.1`, `6.2.1a`, `6.2.1b`,
`8.7.1`, `16.2.1`, `16.2.3`, `16.9.1`. Search treats `sdg()` as a prefix match
**on a target boundary** — the character after the prefix must be a `.` or the
end of the target (`sdg(3.2)` → `3.2.1` + `3.2.2`; `sdg(3)` → all of Goal 3;
`sdg(1)` → Goal 1 only, never `16.2.1`). One consequence of the boundary rule:
the two lettered targets `2.2.2a`/`2.2.2b` and `6.2.1a`/`6.2.1b` are reached by
`sdg(2.2)` / `sdg(6.2)` or by their exact strings, not by `sdg(2.2.2)` /
`sdg(6.2.1)`. Identical in Python, R and Stata.

### 5.4 Sector / domain taxonomy

`sector`/`domain`/`subdomain` names resolve from the DAIU technical taxonomy
(`/api/sectors`, `/api/sectors/domains`, `/api/sectors/subdomains` — see §2.4); the
enrichment stores resolved names, not IDs. Sectors observed in the synced registry
include Child mortality, Nutrition, HIV-AIDS, Maternal, child and newborn health,
Education, Child protection, WASH, Social protection, Immunization, ECD.

*Generated from the live OpenAPI spec and verified against the live API on 2026-08-16.
If endpoints drift, re-fetch `https://rdmapi.unicef.org/swagger/v1/swagger.json` and
re-run the verification probes listed in §1.*
