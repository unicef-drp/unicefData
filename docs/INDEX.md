# Documentation Index

Technical documentation for the **unicefData** package (version 3.2.0 in all
three languages, released 14 Dec 2026). See the [main README](../README.md) for
installation and quick start.

## Repository Structure

The repository is organized as a multi-language project:

```
unicefData/
├── r/              # R package (CRAN)
│   ├── R/          # Source code
│   ├── NEWS.md     # R-specific changelog
│   └── ...
├── python/         # Python package (PyPI)
│   ├── CHANGELOG.md # Python-specific changelog
│   └── ...
├── stata/          # Stata package (SSC)
│   ├── CHANGELOG.md # Stata-specific changelog
│   └── ...
├── docs/           # This directory - shared technical docs
├── tests/          # Shared fixtures and cross-language tests
├── metadata/       # Shared YAML/CSV metadata
└── README.md       # Repository overview (start here)
```

**Language-Specific READMEs:**
- [r/README.md](../r/README.md) — R package installation & usage
- [python/README.md](../python/README.md) — Python package installation & usage
- [stata/README.md](../stata/README.md) — Stata package installation & usage

**Changelogs:**
- [CHANGELOG.md](../CHANGELOG.md) — Multi-language overview
- [r/NEWS.md](../r/NEWS.md) — R package changes (CRAN submissions)
- [python/CHANGELOG.md](../python/CHANGELOG.md) — Python package changes
- [stata/CHANGELOG.md](../stata/CHANGELOG.md) — Stata package changes

**Roadmap:** [ROADMAP.md](ROADMAP.md) — planned improvements, by release.

---

## Using the packages

| Document | Description |
|----------|-------------|
| [EXAMPLES.md](EXAMPLES.md) | The shared examples: the same eleven tasks in R, Python and Stata, with rendered output |
| [SCHEMA_SPECIFICATION.md](SCHEMA_SPECIFICATION.md) | The columns a query returns, the formats, missing values, and the optional `add_metadata` columns |
| [QUERY_STATUS_CODES.md](QUERY_STATUS_CODES.md) | The result statuses all three languages report (`ok`, `country_not_found`, ...) |

## Architecture & Design

| Document | Description |
|----------|-------------|
| [ARCHITECTURE.md](ARCHITECTURE.md) | The cross-language design and how to get there from the 3.0 code |

## Metadata

| Document | Description |
|----------|-------------|
| [METADATA_GENERATION_GUIDE.md](METADATA_GENERATION_GUIDE.md) | How metadata is generated and synchronized |
| [YAML_SCHEMA.md](YAML_SCHEMA.md) | The fields of each metadata YAML file the packages ship |

## API Reference

| Document | Description |
|----------|-------------|
| [UNICEF_Open_Data_API_Comprehensive_Guide.md](UNICEF_Open_Data_API_Comprehensive_Guide.md) | Comprehensive guide to the UNICEF SDMX API |
| [RDM_API_REFERENCE.md](RDM_API_REFERENCE.md) | UNICEF RDM (Reference Data Manager) API — endpoints, schemas, verified behaviors |
| [RDM_INTEGRATION_PLAN.md](RDM_INTEGRATION_PLAN.md) | How unicefData enriches query results with RDM indicator metadata (design record) |

## Related UNICEF data infrastructure

External services and toolkits `unicefData` reads from or aligns with:

| Resource | Role |
|----------|------|
| [UNICEF SDMX API](https://sdmx.data.unicef.org/ws/public/sdmxapi/rest) | The observation data behind every query (see the guide above) |
| [UNICEF RDM API](https://rdmapi.unicef.org/api/doc/index.html) | Reference Data Manager — indicator definitions, methodology, classifications ([reference](RDM_API_REFERENCE.md)) |
| [Country-and-Region-Metadata-API](https://github.com/unicef-drp/Country-and-Region-Metadata-API) | DAPM ETL publishing country→aggregate memberships (UNICEF/UNSD/WB/WHO regions, income levels, SIDS/LDC lists) to a queryable Solr index |
| [cso-toolkit](https://github.com/unicef-drp/cso-toolkit) · [handbook](https://unicef-drp.github.io/cso-toolkit/handbook/) | UNICEF Chief Statistician Office toolkit — one IO + API contract across R, Python, and Stata, with provenance sidecars, producer/reviewer modes, and a vendoring model. Shares unicefData's cross-language design goals; the reference point for aligning our API clients and provenance stamping. |

## Contributing and CI

| Document | Description |
|----------|-------------|
| [CI_POLICY_PUBLIC.md](CI_POLICY_PUBLIC.md) | Which checks run on pull requests and which run by hand |

See also [CONTRIBUTING.md](../CONTRIBUTING.md) for setup and the pre-merge checks.

## Governance

| Document | Description |
|----------|-------------|
| [governance_overview.md](governance_overview.md) | Data governance framework and decision-making |
