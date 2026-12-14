# unicefData: one architecture for R, Python and Stata

**Status:** decided. The maintainer answered the ten choices and signed off this revision, its four open items settled, on 5 Dec 2026 (section 12). Spec v0 is in `spec/`, signed off by JP on 6 Dec 2026 after two walk-throughs (5 and 6 Dec), whose answers are applied there and in this document. Nothing here is built yet.
**Goal:** one design that is easy to reason about, easy for MCP servers and other programs to call, and that gives the same answer to the same question in all three languages.
**Context:** the project's release plan records two decisions this document depends on. D7: one live metadata tree in the repository; each language ships a copy frozen at its release. D8: this design.

This document says what that design is, why, and how to get there from the 3.0 code without breaking anyone's scripts. It builds on [QUERY_STATUS_CODES.md](QUERY_STATUS_CODES.md), which already defines one set of result statuses for all three languages.

---

## 1. Why a common design

Each language grew its own functions, and parity has been checked after the fact. Rendering the same nine examples in all three languages (5 Dec 2026, [EXAMPLES.md](EXAMPLES.md)) showed where that leads.

| Question | Python | R | Stata |
|---|---|---|---|
| Indicators matching "mortality", with the function each example called | 51 (`search_indicators`) | 24 (`search_indicators`) | 18 (`unicefdata, search()`) |
| The same search through each language's card-store search | 51 (`search_indicators`) | 51 (`unicefSearch`) | not run (`unicefdata search, text()`) |
| Indicators in the CME dataflow | 34 | 39 (also counts `CME` itself and four `CME_COVID_*` codes) | 34 |
| The list of dataflows | 46, from a live API call | 46, from a live API call | 27 (those with indicators that have data), from the shipped metadata |
| What `category` means | in `list_indicators`, the dataflow; in `search_indicators`, a group guessed from the code's prefix | the prefix group | a keyword match |
| Ways to describe one indicator | 4 (`get_indicator_info`, `info`, `describe_indicator`, `get_indicator_card`) | 4 (`get_indicator_info`, `unicefInfo`, `unicefDescribe`, `unicefCard`) | 1 (`info()`) |

Every language already has a search over the indicator card store. It reads eight fields: code, name, definition, rationale, concepts, computation method, limitations and tags. Python's `search_indicators` and R's `unicefSearch` return the same codes for the same query: seven queries were checked offline on 5 Dec 2026, all equal (mortality 51, water 57, education 64, poverty 44, birth 42, stunting 11, immunization 3). The counts in the first row differ because each example called a different function. R's `search_indicators` reads the SDMX indicator codelist (code, name, description) and needs the API. Stata's option form `unicefdata, search()` reads code and name and by default lists only indicators that have data. A user cannot tell from the names which search they are running.

The data calls agree: the 36 data files behind the examples are identical across the three languages. The differences are in **discovery**, in **how results are reported** (an empty result has no columns in Python and raw API column names in R; Stata stores numbers as single precision), and in **what each call prints**.

MCP servers feel this most. unicefstats-mcp, the MCP server built on the Python package, re-implements about 1,500 lines of lookups (indicator resolution, dimensions, country names) on top of the package's YAML files, and pins `unicefdata<3`. Each fix in the package has to be made again there, and an agent asking the same question through Stata or R would get a different answer.

## 2. Principles

1. **One specification, three implementations.** A language-neutral file defines each operation: its name, arguments, defaults, the columns it returns, its statuses and its messages. Each language implements it in its own idiom. Docs, MCP tool definitions and the cross-language tests come from, or are checked against, that file.
2. **One metadata vintage per comparison.** Every discovery answer comes from the metadata shipped with the package (frozen at release, D7). Discovery does not call the API unless asked to: refreshing is an explicit step, a live fallback for indicators newer than the vintage is opt-in (section 4), and every answer says which vintage, or `live`, it came from. The three languages can ship different vintages, since they release at different times, so the same question gets the same answer **for the same vintage**: conformance runs pin one vintage for all three.
3. **One resolver.** How an indicator maps to its dataflow, how selections are normalised (case, `URBAN` to `U`, `ALL`), and which defaults apply is written down once, with test cases, and implemented the same way three times. The indicator-to-dataflow rule is the spec's `resolver` section (section 5.3), pinned by the `RES-` cases.
4. **Return values are separate from printing.** Every operation returns data. What is printed for a person is a separate layer, quiet when a program calls.
5. **One result contract.** Every call returns a table (or one record) with fixed columns plus the same envelope, extending the existing status codes.
6. **Shared test cases decide.** A behaviour is right when the shared conformance cases pass in all three languages, not when one language's tests pass. Where the specification is silent, Python's behaviour decides (section 7).

## 3. Layers

The same five layers in each language:

| Layer | Job | Same across languages because |
|---|---|---|
| 1. Transport | HTTP to the SDMX API (and, for the opt-in fallback, the RDM API): paging, timeouts, User-Agent; retry only on 429, 5xx and timeouts, never on 404 | one retry rule in the spec |
| 2. Metadata store | read-only, versioned: dataflows, indicators (dataflow, tier, SDG target, sector, dimensions, coverage), codelists, countries, aggregates | each reads the vintage its release froze (D7); conformance runs pin one vintage for all three |
| 3. Resolver | indicator to dataflow; selection normalisation; defaults | one written algorithm and its test cases |
| 4. Operations | the public verbs (section 4) | one signature per verb in the spec |
| 5. Presentation | printing, summaries, cards, warnings shown to a person | never changes what is returned |

Today layers 3 to 5 are mixed: for example, `unicefData()` prints the reference-metadata block on every call, and the resolver differs between languages for codes missing from the metadata.

## 4. The public operations

Eight verbs and the data call. Each has one meaning everywhere and the same name in all three languages, with the prefix `unicef_` so that no name masks another package's function (R's `plan()` would mask `future::plan()`) or reads like an argument (`countries()` beside `countries=`).

| Verb | What it answers | Returns | Reads |
|---|---|---|---|
| `unicef_dataflows()` | Which dataflows exist? | table | shipped metadata |
| `unicef_indicators()` | Which indicators match? (search **and** list in one) | table | shipped metadata; with `fallback="live"` and no match, the SDMX codelist, then RDM |
| `unicef_indicator_card(code)` | What is this indicator? | one record (the card) | shipped metadata; with `fallback="live"` and an unknown code, the SDMX codelist, then RDM |
| `unicef_dimensions(dataflow or indicator)` | What can I select, and what is the default? | table | shipped metadata |
| `unicef_countries()` | Which code is this country or aggregate? | table | shipped metadata |
| `unicef_aggregates(code or country)` | Members of an aggregate, or the aggregates a country belongs to | table | shipped metadata |
| `unicef_coverage(indicator)` | Which years and how many countries have data **now**? | one record | **live API** |
| `unicef_plan(same arguments as the data call)` | What would the data call do? | one record | shipped metadata; no download |
| data call | The data | table (section 5) | live API |

The data call keeps its name: `unicefData()` in Python and R (with the alias `unicefdata()` in Python), `unicefdata, indicator()` in Stata.

**How each language spells them.** The names are the same; the arguments follow each language's habits.

| Verb | Python | R | Stata |
|---|---|---|---|
| `unicef_dataflows` | `unicef_dataflows()` | `unicef_dataflows()` | `unicef_dataflows` |
| `unicef_indicators` | `unicef_indicators(search="mortality", dataflow="CME")` | `unicef_indicators(search = "mortality", dataflow = "CME")` | `unicef_indicators, search(mortality) dataflow(CME)` |
| `unicef_indicator_card` | `unicef_indicator_card("CME_MRY0T4")` | `unicef_indicator_card("CME_MRY0T4")` | `unicef_indicator_card CME_MRY0T4` |
| `unicef_dimensions` | `unicef_dimensions(dataflow="CME")` | `unicef_dimensions(dataflow = "CME")` | `unicef_dimensions, dataflow(CME)` |
| `unicef_countries` | `unicef_countries(search="Brazil")` | `unicef_countries(search = "Brazil")` | `unicef_countries, search(Brazil)` |
| `unicef_aggregates` | `unicef_aggregates(country="BRA")` | `unicef_aggregates(country = "BRA")` | `unicef_aggregates, country(BRA)` |
| `unicef_coverage` | `unicef_coverage("CME_MRY0T4")` | `unicef_coverage("CME_MRY0T4")` | `unicef_coverage CME_MRY0T4` |
| `unicef_plan` | `unicef_plan("CME_MRY0T4", countries=["BRA"])` | `unicef_plan("CME_MRY0T4", countries = "BRA")` | `unicef_plan, indicator(CME_MRY0T4) countries(BRA)` |

In Stata each verb is its own command (`unicef_indicators.ado`), not a subcommand of `unicefdata`. The subcommands `unicefdata dataflows`, `unicefdata indicators`, `unicefdata search` and `unicefdata info` already exist with their own output and keep it until 4.0 (section 10).

**Name check.** No `unicef_*` name is exported today by the R package (`r/NAMESPACE`), defined in the Python package, or used by a Stata command in `stata/src/`. The R package's internal helpers starting `.unicef` are unaffected.

**Argument rules, the same in all three:**

- `dataflow` always means the SDMX dataflow, as membership in the SDMX codelist metadata, codes with `has_card` = false included: `CME_MRY0T4` belongs to `CME` and to `GLOBAL_DATAFLOW`, so both find it. There is no `category` argument on the new verbs.
- Codes are case-insensitive. Selections accept the API's codes (`U`, `R`, `_T`, `Q1`) and the documented words (`URBAN`, `RURAL`, `TOTAL`), mapped before the request. `ALL` means every value served.
- `search` reads the eight card fields listed in section 1; `fields` narrows it. Each match says which field it was found in. The pool is in section 6.4. Results are sorted by code (Python's `search_indicators` sorts by category, then code, today).
- `unicef_indicators` also filters by `tier`, `sdg`, `flags`, `indicator_type` (today's `type`), `sector`, `custodian` and `tag`. Each filter keeps Python's matching rule, written in the spec: `indicator_type` exact, `sector`, `custodian` and `tag` a substring (of one tag, for `tag`), all case-insensitive.
- Without `countries`, the data call returns countries and aggregates, and `geo_type` says which (section 5).
- `limit` and `offset` page every discovery table; the envelope reports the total. `limit` is null (every row) by default, except in `unicef_indicators`, where it is 50.
- **Live fallback, opt-in.** The warehouse and UNICEF's reference-data service (RDM) add indicators between releases, and the shipped metadata is frozen. With `fallback="live"` (Stata `fallback(live)`), `unicef_indicators` and `unicef_indicator_card` go live **only when the shipped metadata has no match**, and try two sources in order:
    1. **The SDMX indicator codelist** (`CL_UNICEF_INDICATOR`): code, name and description; the codelist carries no dataflow membership. A hit shows that the code exists in the warehouse's list, not that it has data: the list also holds codes with none (`CME` itself is in it, tier 2, `metadata_only_no_data`). The row's `dataflows` are what the resolver infers, and it carries the warning `unverified_availability`; `unicef_coverage(code)` or the data call settles whether data exist.
    2. **RDM** (`rdmapi.unicef.org`, public, no key). For an exact code, `GET /api/indicators/{code}` returns the full record, so the card fields are filled; it also resolves unpublished indicators. For free text, `POST /api/howmany?question=<text>` returns the indicators it detects, similar indicators and spellcheck suggestions. Its matching is fuzzy, so its hits are marked `match_field: rdm_search` (status `ok` when it returns any), and its spellcheck suggestions come as the warning `did_you_mean`, whose hint holds them. RDM has no search over its long texts; fetching every record (about 1,070) is not an option at query time.

    A row found only in RDM has no SDMX series: `dataflows` is empty and a warning `no_sdmx_series` says the data call will not find it. The envelope says `metadata_source: live` and lists the sources used. The default is off, so scripts stay reproducible and a typo never triggers a request; MCP servers may turn it on. The data call needs no such option: it already sends codes the metadata lacks to the API. Today RDM is read only at metadata sync (`rdm_client.py`); the fallback is its first use at query time.

## 5. The result contract

### 5.1 The data call's columns

This section and the sort order in section 5.4 describe the **default output**: long format, not `raw`. In that output the data call always returns its core columns, in this order and with these types, also when it returns no rows. The order is the one Python and R use today. The other output modes have their own schemas, written in the spec and pinned by their own conformance cases (below the table).

| # | Column | Type | Notes |
|---|---|---|---|
| 1 | `iso3` | string | the REF_AREA code as served |
| 2 | `country` | string | name from the shipped country list |
| 3 | `period` | double | `year + month / 12` for monthly periods through 3.x (section 5.4) |
| 4 | `geo_type` | integer | 0 = country, 1 = aggregate (Stata labels the values `country` and `aggregate`) |
| 5 | `indicator` | string | the code |
| 6 | `indicator_name` | string | filled from the shipped metadata by default |
| 7 | `value` | double | |
| 8 | `unit` | string | |
| then | `unit_name` | string | the unit's label, when returned |
| then | the five common dimensions | string | `sex`, `age`, `wealth_quintile`, `residence`, `maternal_edu_lvl`, in this order, each label (`sex_name`, ...) right after its code when present |
| then | the other dimensions of the dataflow | string | in schema order |
| then | `lower_bound`, `upper_bound` | double | converted to numbers, as Python does today (`sdmx_client.py`) |
| then | the attributes | string | `obs_status`, `obs_status_name`, `data_source`, `ref_period`, `country_notes`, then the others served |
| then | the country columns | string, boolean | with `add_metadata` (`region`, `region_code`, `income_group`, ..., Python's `_COUNTRY_META_COLS`) |

The order after `unit` is Python's `standard_order` (`unicefdata.py`, about line 2290). Columns a call does not return are skipped, so conformance checks the relative order of the columns present, whichever labels a call returns. R moves `time_detail` and `current_age` into the attributes (plan step D1).

**Other output modes.** Existing callers depend on them, so the core columns above do not apply to them. The spec gives each its own schema and sort, taking today's behaviour as the starting point, including what an empty result returns:

| Mode | Schema | Sort |
|---|---|---|
| `raw` | the column names as served (`REF_AREA`, `INDICATOR`, `TIME_PERIOD`, `OBS_VALUE`, `SEX`, ...; selection case C06), no defaults applied; compared case-insensitively, since Stata lower-cases variable names | `REF_AREA`, `INDICATOR`, `TIME_PERIOD` |
| `format="wide"` | id columns `iso3`, `country`, `geo_type`, the country columns present (`region`, `income_group`, ...: Python's `_COUNTRY_META_COLS`), `indicator` when several are requested, each disaggregation dimension with more than one value in the result, and `data_source` where two sources share a cell (below); then one column per year, named as each language names it (Python the period value, `2020`; R `y2020`; Stata `yr2020`), compared after stripping the prefix | the id columns |
| `format="wide_indicators"` | id columns `iso3`, `country`, `geo_type`, `period`, the country columns, each disaggregation dimension with more than one value in the result, and `data_source` where two sources share a cell (below); then one column per indicator, also when only one is requested | the id columns |
| `format="wide_dimensions"` | pivots the dimensions named in `pivot`: any dimension column of the result, not only the five `wide_attributes` allowed; SDMX attributes (`OBS_STATUS`, ...) cannot be pivoted (JP, 6 Dec 2026). Id columns `iso3`, `country`, `geo_type`, `period`, `indicator`, the country columns, every disaggregation dimension present that is not pivoted (with `pivot="sex"` and two wealth quintiles, `wealth_quintile` stays an id column and keeps them apart), and `data_source` where two sources share a cell (below); then one column per pivot value, `value_<code>` for one pivot dimension, the codes joined by `_` for several. `wide_attributes` and R's `wide_sex`, `wide_age`, `wide_wealth`, `wide_residence` and `wide_maternal_edu` become deprecated aliases, and Stata's `attributes()` is deprecated (the selection options already say which values are kept), on decision 3's path | the id columns |

In all three, an id column with no value at all is dropped (`_pivot_wide`). **No wide format merges observations** (decided at sign-off, section 12): a row with no value fills no cell; rows the same in every column the layout keeps (its id columns, the year or other value column, the value) are one observation and fill their cell once; any two other rows for one cell are `invalid_request`, naming the cells (#476; Python since plan step W1). **Two sources in one cell** (the `no_total_served` case on `data_source`: HIV_AIDS has an AIS and a DHS value for some country-years) split the row group, one row of the layout, by source: `data_source` becomes an id column right after the dimensions, every row of that group carries its source, and the other groups an empty one; with no such cell there is no `data_source` column. Nothing is lost or mislabelled, and in `wide` a country with a tie becomes one row per survey. In a wide format the warning's hint adds "the wide layout keeps one row per source for these country-years". `data_source` is never a wide dimension, also in the three dataflows where SDMX makes it one, as in the series key since #473 (#476; Python since plan step W1). Before 3.2.0 they did, each in its own way, when a request returned several values of a dimension (`sex="ALL"`, say) in `wide` or `wide_indicators`: Python kept the first value in each cell without a warning (`pivot_table(aggfunc="first")`; four sex-by-quintile rows became one, checked offline on 5 Dec 2026); R's `pivot_wider` warned and returned list-columns; Stata's `wide_indicators` filtered each dimension with several values to its default, overriding an explicit `sex(ALL)`, then dropped the remaining duplicates (`duplicates drop ..., force`). And `geo_type` was in none of them (in Stata only with `addmeta`). From 3.2.0 every wide format carries `geo_type` right after `country`, and a disaggregation dimension with more than one value in the result stays an id column, so a call with the default selections keeps its columns and only the requests that used to merge rows gain one. In Stata the narrowing `wide_indicators` did of its own is gone: as in long, the defaults apply only to the dimensions the caller did not select. Stata's three wide formats reshape the long rows on the client with these rules, as Python and R do (`_unicef_pivot_wide`, plan step W3): `wide` does not ask the API for its csv-ts format (as this section said before W3), and it keeps a dimension with several values apart as an id column, as the other two do. `wide_indicators` with one indicator always pivots to one indicator column; Python and R drop their "designed for multiple indicators" warning (plan steps W1, W2), and Stata no longer refuses it with r(198) (W3). A Stata name cannot hold a dot, so a monthly year column is `yr2015_917` in Stata: the period with three decimals, the point an underscore; a whole year stays `yr2015` (JP, 14 Dec 2026). A `wide_indicators` or `wide_dimensions` column is `strtoname()` of its code or codes in Stata, labelled with the code (`conventions.known_differences`).

**`geo_type` is the one country test.** A code is an aggregate when it is in the shipped region list (CL_WORLD_REGIONS) or the country-aggregates store, or when it is not three letters long. Otherwise it is a country. In the shipped codelist this gives 235 countries and 223 aggregates of 458 codes (5 Dec 2026). The 235 matches the number of countries in UNICEF's reference-data service (RDM), the list dataGeo plans to use. The rule and the two lists are part of the vintage, so the test is reproducible. Without `countries`, the data call returns both kinds; the envelope counts them (`n_countries`, `n_aggregates`) and the summary line says so. Packages built on unicefData, such as dataGeo, read `geo_type` rather than keep their own list.

### 5.2 The discovery tables' columns

| Verb | Columns (type) | Sort |
|---|---|---|
| `unicef_dataflows` | `id` (string), `name` (string), `agency` (string), `version` (string), `n_indicators` (integer), `n_indicators_with_data` (integer: tier 1) | `id` |
| `unicef_indicators` | `code` (string), `name` (string), `dataflow` (string: the first dataflow the resolver tries), `dataflows` (list of strings), `tier` (integer), `sdg_target` (string), `sector` (string), `indicator_type` (string), `has_card` (boolean), `match_field` (string), `match` (string: a snippet) | `code` |
| `unicef_dimensions` | `dimension` (string: the canonical lower-case name, the data call's column), `sdmx_id` (string: the SDMX dimension id), `position` (integer: place in the SDMX key, from the dataflow schema), `code` (string: a value of the dimension's codelist, not necessarily served), `label` (string), `default_rank` (integer: the code's place in the default rule, 1 for `_T`, then the age rule's order, or 2 for `PD` in disability; missing for codes outside the rule) | `position`, `code` |
| `unicef_countries` | `iso3` (string), `name` (string), `geo_type` (integer), `region` (string), `region_code` (string), `income_group` (string), `income_group_code` (string) | `iso3` |
| `unicef_aggregates` | `aggregate` (string), `aggregate_name` (string: the store's `name`), `agency` (string), `type` (string), `iso3` (string), `country` (string) | `aggregate`, `iso3` |

`unicef_dimensions` lists the dimensions of the dataflow's schema except `REF_AREA`, `INDICATOR` and `TIME_PERIOD`, one row per code of each dimension's codelist. The vintage ships 5 codelists; the schemas name 43 (plan step B5 ships them all). Until then a dimension whose codelist is not shipped (`sex`: no `CL_SEX`) has one row with `code` missing and the warning `codelist_not_shipped`, and a rule code outside its codelist has no row (`ALLAGE`, which the shipped `CL_AGE` lacks). `unicef_dimensions` names the dataflow it read in the envelope's `dataflows`, since dimensions differ between dataflows (JP, 6 Dec 2026). `unicef_countries`' search matches the code and the name, ignoring case and accents (`turkiye` finds `Türkiye`, `cote` finds `Côte d'Ivoire`; JP, 6 Dec 2026); its region and income columns are named as the data call's `add_metadata` columns. `unicef_aggregates` with no arguments lists every membership; with both an aggregate and a country, that one membership, or none (status `no_match`).

A list column is a Python list, an R list column, and a space-separated string in Stata. Missing values are `None` / `NA` / empty string or `.` in Stata.

### 5.3 The records

`unicef_indicator_card(code)` returns the card: `code`, `name`, `description`, `definition`, `rationale`, `concepts`, `computation_method`, `limitations`, `unit`, `dataflows`, `dataflow`, `dimensions` (each with its codes and its default rule, the codes in `default_rank` order), `sdg_target`, `sector`, `indicator_type`, `custodian`, `sources`, `tags` (a list), `tier`, `has_card`, and `coverage` (`first_year`, `last_year`, `n_countries`, `n_aggregates`, all as of the metadata vintage). From the card `get_indicator_card`, `unicefCard` and `_unicef_indicator_card` assemble today it also carries the fields people read (JP, 6 Dec 2026): `numerator`, `denominator`, `additional_details`, `aggregation_method`, `aggregation_population`, `sdg_progress_methodology`, `domain`, `subdomain`, `co_custodians`, `sp_indicator`, `flags` (named as `unicef_indicators`' `flags` argument), `related` (code and name) and `links` (`urn`, `api_query`, `rdm_record`). It prints as today's `info()` card, with a Coverage line, each dimension's default marked (`sex (F M _T*)`) and, for tier 2, a note that there is no data to download; every line comes from a returned field. Python returns a dict, R a named list; Stata returns scalars and macros in `r()` (one per field, `r(concepts)` and `r(tags)` included; lists space-separated, except `r(tags)`, separated by `; ` because a tag can hold spaces; `dimensions` as `r(dimensions)` with one `r(dim_<name>_codes)` and `r(dim_<name>_rule)` per dimension, the rule's codes in order; Stata names are at most 32 characters, which `dim_maternal_edu_lvl_rule` keeps within; a nested record's fields are flat, by their own names, `r(first_year)` or `r(urn)`; the new command uses the spec's names, `r(dataflow)` and `r(sources)`, while `_unicef_indicator_card` and `info` keep theirs, `r(primary_dataflow)` and `r(data_sources)`).

`unicef_coverage(indicator)` returns `indicator` (its first field; Stata `r(indicator)`), then the same `coverage` fields fetched live, then `retrieved_at`. Both count the same thing (JP, 6 Dec 2026): every observation of the indicator, in any disaggregation, in any dataflow the resolver lists for it; whole years; codes split by `geo_type`. So the card and the live answer differ only by data published since the vintage, and the SDMX availability endpoint can answer with one request per dataflow. The envelope's `dataflows` lists the dataflows with rows. The record's `retrieved_at` and the envelope's hold the same value; a conformance case checks it. Its envelope says `metadata_source: live`. For an indicator in the shipped list that no dataflow returns rows for (`CME`, for example: tier 2, `metadata_only_no_data`), it returns the record with `first_year` and `last_year` missing and both counts 0, and status `no_data`; a code in no shipped list is the not-found error (JP, 6 Dec 2026).

`unicef_plan(...)` takes the data call's arguments and downloads nothing. It returns `requests`, an ordered list with one entry per indicator, in the order the data call sends them (several indicators can need different dataflows and dimensions, as selection case C19 shows), plus `warnings` and `metadata_vintage` for the whole call. Each request has `indicator`, `dataflow`, `fallback_dataflows`, `key` (the SDMX key), `url`, `selections` (as normalised), `defaults_unresolved` and `warnings`. For a code absent from the shipped metadata the request is the one the data call would send (the resolver's inferred dataflow and fallbacks), with the warning `unverified_resolution`, since the data call sends such codes too.

**The resolver: indicator to dataflow.** The spec's `resolver` section writes the rule once, and the `RES-` cases check it through `unicef_plan`. The dataflows tried are, in order: an explicit `dataflow` argument; the indicator's dataflows in the shipped metadata, as listed; the sequence for the code's prefix in `_dataflow_fallback_sequences.yaml` (part of the vintage), or its `DEFAULT`; and `GLOBAL_DATAFLOW` at the end when none of these lists it. A `GLOBAL_DATAFLOW` the metadata lists keeps its place: `CME_MRY0T4` tries it third, ahead of the 2021 CME dataflows in its prefix sequence. Duplicates are dropped. The prefix is the text before the first `_`, or the whole code when it has none (R's rule). With `fallback_dataflows = false` (Stata `nofallback`) only one is tried: the explicit one, else the first resolved. `unicef_plan` reports the first as `dataflow` and the rest as `fallback_dataflows`. From 3.1.0 the three languages build the list with one function each (Python `resolver.resolve_dataflows`, R `.resolve_dataflows`, Stata `_unicef_resolve_dataflows`), and each is checked against the same fixture, `tests/fixtures/resolver_sequences.csv`: the rule applied to 2,012 requests by `spec/tools/make_resolver_fixture.py`. With several indicators, each walks its own list. Until then they differed: with no dataflow given they agreed on 54 of 823 codes, and on none with an explicit one. Python tried an explicit dataflow second, took the first two characters as the prefix of a code without `_`, and passed the first indicator's dataflow in for every other indicator. R tried the prefix sequence's first dataflow, then only the metadata's. Stata tried only the metadata's dataflows for a code in the metadata, and with an explicit `dataflow` only `GLOBAL_DATAFLOW` after it (JP, 6 Dec 2026).

**Defaults depend on the data.** Every selection default is chosen from the values the API serves, so a plan cannot know any of them in advance. For sex, wealth, residence and every other dimension with a total, the default is `_T` where it is served; otherwise every value is kept (`test_no_total_served_keeps_every_value` in `python/tests/test_selection_parity.py`: residence served as `U` and `R` only keeps both). The code reads the codes served, not the metadata, which can be stale. The age default is `_T` where served, otherwise the first of a fixed list (`Y0T4`, `Y0T14`, `Y0T17`, `Y15T49`, `ALLAGE`; selection case A03). Disability is `_T` where served, otherwise `PD`; where no education-level total is served, the value served is kept (cases D01, E01). The rules are applied one dimension at a time, in a fixed order: sex, age, wealth, residence, maternal education, education level, disability, then the other dimensions in schema order. Each step chooses from the rows the steps before it left, and a caller's selection takes its dimension's place (spec `default_rules.order`; JP, 6 Dec 2026). Today Python takes disability last, R and Python take `ethnic_group` before the other dimensions, and Stata takes the other dimensions in alphabetical order; plan steps C1, D1 and E2 bring them into line. A plan therefore lists each dimension the data call will default in `defaults_unresolved`, with its rule or candidate order, and never reports a default as applied. The data call resolves them and reports the values chosen in `defaults_applied`. Selections the caller gives explicitly are in the plan's `selections`. In an indicator that has a dimension, a selection or a default keeps only the codes it names, so a row with no value in that dimension goes; the rows of an indicator with no value in the column (it lacks the dimension, and the column is there for another indicator's rows) are kept. R and Stata kept every row with no value until #479 (spec `selection_syntax.no_value`).

**Where a record keeps its envelope.** A record carries the same envelope as a table. In Python a record is a `Record`, a subclass of `dict` with an `.attrs` dictionary, so `card["name"]` and `card.attrs["metadata_vintage"]` both work and the record still serialises as a dict. In R it is a named list carrying the envelope as attributes, as tables do. In Stata the envelope goes in `r()` beside the record's fields. The `CARD-`, `COV-` and `PLAN-` conformance cases check the envelope fields.

### 5.4 Numbers and order

Values and periods are doubles in all three languages (Stata stores them as `double`, #238). A monthly period is `year + month / 12` through 3.x, the rule all three use today (`2020-06` is 2020.5). Its quirk is documented: December becomes the next year's `.0` (`2019-12` is 2020.0), the same number as an annual 2020 value, so read the raw period when the month matters. In 4.0.0 the rule becomes `year + (month - 1) / 12` (`2019-12` is 2019.917), announced in the 3.x release notes. Rows of the data call are sorted by `iso3`, `indicator`, `period`, then the dimensions in schema order.

### 5.5 The envelope

Every call carries the same fields. The names that exist today are kept; new fields are added beside them.

| Field | Type | Set by | Exists today? |
|---|---|---|---|
| `query_status` | string | every verb; the data call on every call, without an extra request (section 5.6) | yes, data call ([QUERY_STATUS_CODES.md](QUERY_STATUS_CODES.md)); on every call in all three since #467 (before, `ok` and `partial` were set mostly only with `diagnose`) |
| `message` | string | any status but `ok` | yes |
| `available_years`, `nearest_year` | list of integers, integer | data call: `year_not_found`, `year_beyond_range` | yes |
| `available_countries` | list of strings | data call: `country_not_found`, `country_unknown` | yes |
| `query_indicator`, `query_countries`, `query_year` | string, list of strings, integer or list of integers | data call | yes, kept as they are: `query_year` is the year for one year, the midpoint integer for a range, and the list for explicit years (Python `_classify_year_miss`, R the same); Stata `r(indicator)`, `r(countries)`, `r(start_year)` |
| `retrieved_at` | string, ISO 8601 UTC | data call, `unicef_coverage` (the same value as its record's `retrieved_at`) | yes |
| `failed_indicators` | map indicator code to that indicator's own envelope (`query_status`, `message`, `available_years`, ...) | data call with several indicators, when some return no rows (status `partial`; with no rows at all, the last one's status), on every call. Each entry has the status found for that indicator, else `no_data`, or `indicator_not_served` (no dataflow serves it) or `subnational_required` (skipped for a subnational first dataflow), which are entry statuses only (#467) | Python, R and Stata on every call since #467 (before, Python only, with `diagnose=True`); kept as a mapping |
| `flags_unknown` | list of strings | `unicef_indicators` | yes (Python, R, Stata search) |
| `dataflows` | list of strings | data call: the dataflows that served the rows; `unicef_dimensions`: the dataflow whose schema it read; `unicef_coverage`: the dataflows with rows | Python `attrs`, Stata `r(dataflows)`; R new |
| `defaults_applied` | map indicator code to (map dimension to value): every dimension whose value the default rule chose for that indicator, under its canonical name (`wealth_quintile`, not the option `wealth`), including a total that was the only value served; values the caller chose are not defaults | data call (a plan lists `defaults_unresolved` instead, section 5.3) | new as a structured field; Python today keeps one note per indicator (`defaults_note`, gathered into `defaults_notes`), written only when a default dropped other values and under option names |
| `default_alternatives` | map indicator code to (map dimension to list): for each dimension in `defaults_applied`, the other values served, taken from the download the default was chosen from (no extra request); empty when no default left a value out. With `defaults_applied` it holds what the printed note says, so a program called with `quiet` still learns that `wealth_quintile` was narrowed to `_T` while `Q1`-`Q5` exist (JP, 6 Dec 2026) | data call | new; today only printed (R, Stata) or kept as note text (Python `defaults_notes`) |
| `warnings` | list of `{code, message, hint}` | every verb | new (printed only today) |
| `n_countries`, `n_aggregates` | integer | data call, `unicef_countries` | new |
| `metadata_vintage` | string, a date `YYYY-MM-DD` | every verb | new (D7) |
| `metadata_source` | string: `shipped`, `cache` or `live` | every verb | new |
| `total`, `limit`, `offset` | integer | discovery tables | new |
| `spec_version` | string | every verb | new |

**Where each language stores it.**

| | Python | R | Stata |
|---|---|---|---|
| Scalar and string fields | `x.attrs[field]` (a DataFrame, or a `Record` for the record verbs) | `attr(x, field)` | `r(field)` (numbers as scalars, strings as macros) |
| List fields | Python list | character or integer vector | space-separated macro `r(field)` |
| `warnings` | list of dicts | data frame with `code`, `message`, `hint` | `r(n_warnings)`; `r(warning_codes)`, every code, space-separated; `r(warning_<k>_code)`, `r(warning_<k>_message)`, `r(warning_<k>_hint)` for k = 1 to 20; `r(warnings_truncated)` = 1 when there were more |
| `defaults_applied` | dict of dicts, keyed by indicator code | named list of named character vectors, keyed by indicator code | `r(defaults_applied)`, one token per indicator and dimension: `indicator\|dim=value`, e.g. `NT_ANT_HAZ_NE2\|age=_T PT_CHLD_Y0T4_REG\|age=Y0T4` |
| `default_alternatives` | dict of dicts of lists, keyed by indicator code | named list of lists of character vectors, keyed by indicator code | `r(default_alternatives)`, one token per indicator and dimension: `indicator\|dim=v1,v2`, e.g. `CME_MRY0T4\|sex=F,M CME_MRY0T4\|wealth_quintile=Q1,Q2,Q3,Q4,Q5` |
| `failed_indicators` | dict of dicts | named list of lists | `r(n_failed)`; `r(failed_<k>_indicator)`, `r(failed_<k>_status)`, `r(failed_<k>_message)` for k = 1 to 20, as for `warnings` (indicator codes are too long to go into a macro name) |
| Fields kept with the data | (in `attrs`) | (in attributes) | `char _dta[unicefdata_<field>]` for `query_status`, `retrieved_at`, `metadata_vintage`, `metadata_source`, `dataflows`, `spec_version`, `defaults_applied` and `default_alternatives` (as their `r()` tokens), and `warnings` (the codes, as `r(warning_codes)`): what a default narrowed and what was warned about stays with the dataset after the next r-class command and a save (JP, 6 Dec 2026) |

Stata's limits shape this: one characteristic holds at most 67,784 bytes and a macro at most 15,480,200 characters in Stata/MP 17 (fewer in other editions). `r()` is overwritten by the next r-class command, so the fields that must travel with the data are also written to characteristics, as `query_status` and `retrieved_at` are today. A list longer than its cap (`available_countries`: 20 codes, as today) is cut, and the envelope says so.

### 5.6 Statuses and errors

The data call keeps its statuses and errors as [QUERY_STATUS_CODES.md](QUERY_STATUS_CODES.md) defines them: `ok`, `country_not_found`, `country_unknown`, `filtered_to_empty`, `year_not_found`, `year_beyond_range`, `indicator_not_found`, `partial`; and, as entries of `failed_indicators` only, never a call's status, `indicator_not_served` and `subnational_required` (#467). The errors keep their classes: Python `SDMXNotFoundError` and `InvalidRequestError`, R `unicef_not_found` and `unicef_invalid_request`, Stata r(677) and r(198).

`query_status` is set on every call, with no extra request: `ok` when rows are found; `partial` when several indicators were requested and some returned no rows (in all three languages since #467, with `failed_indicators`; until then Python set it only with `diagnose`, R and Stata not at all); the statuses found without `diagnose` today, as today (`country_not_found`, `country_unknown`, `filtered_to_empty`, `year_not_found`, `year_beyond_range`); and the new status `no_data` for any other empty result, whose cause only the `diagnose` probe could tell. With `diagnose` the call classifies as today (`indicator_not_found` and the rest). The spec writes this as `query_status_rule`.

Some options change which status a call ends with (spec `status_by_option`; JP, 6 Dec 2026):

| Option | Effect on the status | Cases |
|---|---|---|
| `circa` | a year with no data returns the nearest year's rows with status `ok`, never `year_not_found` or `year_beyond_range`; for a range, the nearest year to each end, every row of it (a series as for `latest`; #473); the warning `circa_year_used` names each substitution. A row with no period (`2015-Q1` does not convert) is never a candidate; a row nearest two targets comes back once, and exact duplicates are left to the duplicates step, so `keep_duplicates` applies as without `circa` (#479). A country with no data in any year is still `country_not_found`; `circa` without a year is `invalid_request` | `GET-Y01`-`Y03`, `Y05`, `Y07`, `Y08` |
| `diagnose` | adds the probe: `indicator_not_found` and `available_countries` only with it; without it such an empty result is `no_data` | none yet |
| `fallback_dataflows = false` (Stata `nofallback`) | a dataflow that does not serve the indicator, or does not exist, is the not-found error, not another dataflow's rows | `GET-C08`, `C13` |
| several indicators | `partial` when some return rows and others do not, with `failed_indicators` giving each one its own status (`indicator_not_served` and `subnational_required` also warnings); when none does, the not-found error naming each one no dataflow serves, if any, else 0 rows and the last one's status. A failed request (not a 404) is an error whatever the others returned (#467) | `GET-C15`-`C17`, `K05` |
| `raw` | the statuses as without it (Python sets none today; plan step C1); `filtered_to_empty` only from the caller's selections. A list of two or more years, `circa`, `latest` and `mrv` are `invalid_request` with `raw`, before any request; a year or a range applies (decision 5, #277) | `GET-C06`, `GET-C20`-`C24` |
| `latest`, `mrv` | applied after the download, keeping at least one row of every series with data: never change the status. A series is the country, indicator and every dimension but `data_source` (where a number comes from; its values are survey rounds, #473); every row of the chosen periods is kept, so two sources in one year both come back and `no_total_served` says so. Before the choice (and for `circa`), where a row with `data_source_priority` 1 has a value in a series and calendar year, the rows with 0 are set aside, and `source_priority_used` says so where that year is chosen and the plain choice would have returned a row set aside (#480). A row with no period is never a candidate, and `dropna` applies first. `latest` is `mrv` = 1 on the rows with a value, so the two together are `invalid_request`, before any request (#479) | `GET-N11` |

The verbs extend them as follows:

| Case | Verbs | Result |
|---|---|---|
| A search or filter that matches nothing | `unicef_indicators`, `unicef_countries`, `unicef_aggregates` | an empty table with its columns; status `no_match` (new; a status only, not a warning); `total` = 0; for indicators with the fallback off, a warning `newer_than_vintage` whose hint names the vintage and `fallback="live"` |
| An indicator in the shipped list with no data | `unicef_coverage` | the record with `first_year` and `last_year` missing and both counts 0; status `no_data` (not an error: no years and no countries is the answer) |
| An unknown flag | `unicef_indicators` | matches nothing (never dropped); `flags_unknown`, as today |
| A code absent from the shipped metadata | `unicef_plan` | not an error: the inferred request, status `ok`, warning `unverified_resolution` (the data call would send it) |
| A code in no shipped list (and, with `fallback="live"`, in neither the SDMX codelist nor RDM; for `unicef_coverage`, one no dataflow serves) | `unicef_indicator_card`, `unicef_dimensions`, `unicef_coverage` | the not-found error: Python `IndicatorNotFoundError`, a new subclass of `SDMXNotFoundError` (existing `except` clauses keep working); R class `unicef_not_found` with `e$indicator`; Stata r(677) |
| An argument that cannot be used | every verb | the invalid-request error: `InvalidRequestError`, `unicef_invalid_request`, r(198) |
| A failure of the API | `unicef_coverage`, the data call | an error, as today; never a status |

Warnings carry a code from a fixed list in the spec (for example `filter_not_served`, `dimension_absent`, `aggregates_included`, `month_quirk`, `newer_than_vintage`, `did_you_mean`, `unverified_availability`, `unverified_resolution`, `codelist_not_shipped`, `no_total_served`, `circa_year_used`, `source_priority_used`, `indicator_not_served`, `subnational_required`), so a program can act on them without reading the sentence. Two were added at sign-off (JP, 6 Dec 2026): `no_total_served`, when two rows of the result share country, year, indicator and every other dimension and differ only in a dimension that serves no total and that no rule narrowed (the dimensions of what is measured, such as `SERVICE_TYPE` or `VACCINE`, and of where a number comes from, such as `DATA_SOURCE`: Uganda's 2011 HIV knowledge figures come from both the DHS and the AIDS Indicator Survey). A dimension with several values that never splits a year raises nothing, so the usual one source per year stays quiet (refined the same day, after a live probe); and `circa_year_used`, naming the year `circa` returned in place of the one requested. On 13 Dec 2026 (JP, #473) `data_source` left the series key of `circa`, `latest` and `mrv`, rows tied on a period are all kept, and `no_total_served` takes `data_source` also where it is an attribute: two sources in one country-year always need a choice. `source_priority_used` (#480) says that `latest`, `mrv` or `circa` took the source with `data_source_priority` 1 over another in the same calendar year (in NUTRITION a 0 marks a second survey the custodian does not prefer), only where that changed the rows returned. With several indicators, `indicator_not_served` names one that no dataflow serves while the others' rows are returned, and `subnational_required` one skipped for a subnational first dataflow (#467). The defaults note is not a warning: `defaults_applied` and `default_alternatives` hold it.

## 6. The specification file

### 6.1 Where it lives

One YAML file, `spec/unicefdata_api.yaml`, at the root of the repository. It is the only copy anyone edits. The release script copies it into each package (`python/unicefdata/spec/`, `r/inst/spec/`, `stata/src/_/_unicefdata_api.yaml`), as it copies the frozen metadata, so an installed package carries the spec it implements and an MCP server reads it from there. Each verb returns `spec_version` in its envelope.

### 6.2 What it holds

```yaml
spec_version: "1.0"
conventions:
  period_monthly: "year + month / 12"      # until 4.0.0
  numeric_type: double
  geo_type: {values: {0: country, 1: aggregate},
             aggregate_if: [in_regions, in_country_aggregates, not_three_letters]}
  missing: {python: None, r: NA, stata: "."}
selections:
  residence:
    codes: [_T, U, R]
    words: {URBAN: U, RURAL: R, TOTAL: _T}
    default: _T
statuses: [ok, country_not_found, country_unknown, filtered_to_empty,
           year_not_found, year_beyond_range, indicator_not_found, partial, no_data,
           no_match]
warning_codes: [filter_not_served, dimension_absent, aggregates_included, month_quirk,
                newer_than_vintage, did_you_mean, no_sdmx_series,
                unverified_availability, unverified_resolution, codelist_not_shipped]
resolver:            # indicator to dataflow (section 5.3)
  reads: [_unicefdata_indicators_metadata.yaml, _dataflow_fallback_sequences.yaml]
  steps: {1: "the metadata's dataflows", 2: "the prefix's sequence, else DEFAULT",
          3: "GLOBAL_DATAFLOW at the end, unless listed", 4: "an explicit dataflow first",
          5: "fallback_dataflows = false: one dataflow"}
errors:
  not_found: {python: SDMXNotFoundError, r: unicef_not_found, stata: 677}
  invalid_request: {python: InvalidRequestError, r: unicef_invalid_request, stata: 198}
verbs:
  unicef_indicators:
    reads: shipped
    args:
      search:   {type: string}
      fields:   {type: list, of: string, enum: [code, name, definition, rationale,
                 concepts, computation_method, limitations, tags]}
      dataflow: {type: string}
      tier:     {type: integer, enum: [1, 2]}
      sdg:      {type: string}            # a target prefix on a target boundary
      flags:    {type: list, of: string}  # any of sdg, sowc, covid, ...
      indicator_type: {type: string}      # exact, case-insensitive
      sector:   {type: string}            # substring, case-insensitive
      custodian: {type: string}           # substring of custodian or co-custodians
      tag:      {type: string}            # substring of any one tag
      fallback: {type: string, enum: [none, live], default: none}
      limit:    {type: integer, default: 50}
      offset:   {type: integer, default: 0}
    returns:
      kind: table
      columns:
        - {name: code, type: string}
        - {name: name, type: string}
        - {name: dataflows, type: list}
        # ... as in section 5.2
      sort: [code]
    envelope: [query_status, total, limit, offset, metadata_vintage,
               metadata_source, flags_unknown, warnings, spec_version]
```

Each verb has an entry like this one. The spec also lists, for each language, the argument spelling where it differs (for example, a Stata option's minimum abbreviation).

### 6.3 The conformance cases

The cases live in `spec/conformance/`, one YAML file per verb. They extend today's `tests/fixtures/selection_cases.txt`, whose 54 data-call cases are converted; once the runners of plan step A2 pass in all three languages, that file, `scripts/parity.py` and the checker's row mapping are retired and the spec's cases are the only source (JP, 6 Dec 2026). A case:

```yaml
- id: IND-03
  verb: unicef_indicators
  args: {search: mortality}
  vintage: pinned              # the vintage the spec defines once; every language reads it
  live: false                  # true for the data call and unicef_coverage
  expect:
    status: ok
    columns: [code, name, dataflow, dataflows, tier, sdg_target, sector,
              indicator_type, has_card, match_field, match]
    total: 51
    keys: {column: code, sha256: "<hash of the sorted codes>"}
  why: the card-store search, eight fields, the same pool in all three
```

`expect` can hold `status`, `error` (`not_found` or `invalid_request`), `columns`, `total` or `rows`, `keys` (the listed codes, or a hash of them), `values` (a few cells with a tolerance; default 1e-9 relative), `envelope` (fields that must be present or equal) and `warnings` (codes). Each language's runner writes, per case, the canonical table as CSV (UTF-8, LF, columns in spec order, rows in spec sort order, doubles with 15 significant digits) and the envelope as JSON. One script compares the three with the expectations and with each other. It grows from `scripts/parity.py` and `scripts/compare_examples.py` and becomes one step of the local gate.

### 6.4 The search pool

The shipped metadata lists 821 indicator codes (500 with data, tier 1; 321 without, tier 2). Since dev #261 (6 Dec 2026) the card store holds an entry for every one of them. 552 entries carry RDM reference metadata (a non-empty `rdm_id`), 467 of them with reference text in the store; the other 269 hold a code, name and source, at most a dataflow and a description. On 5 Dec the store held 738 entries, and 83 codes had none.

`unicef_indicators` searches all 821 (decided at sign-off, section 12). `has_card` says whether a code's entry carries RDM reference metadata, a non-empty `rdm_id` (JP, 6 Dec 2026). 175 of the 269 codes with `has_card` = false have data (tier 1), so a pool of the RDM cards would hide indicators the data call can download. A code with `has_card` = false is searched on what its entry holds (code, name, a description), never matches the card filters, which read RDM fields, and `unicef_indicator_card` returns its codelist record (name, description, dataflows, dimensions) with the card fields empty. Before dev #261 today's searches left out the 83 codes with no entry; under this design every code is found, and `has_card` marks those without RDM text. `has_card` and `tier` are independent: `tier` says whether a code has data (tier 1 has dataflows in the metadata and is served by the API; tier 2 neither), `has_card` whether it has RDM text. Of the 821, 325 have both, 227 have a card and no data, 175 have data and no card, and 94 have neither; no field combines the two. `tier` is a filter, not a different pool: `tier=1` keeps the indicators with data, which is what Stata's option form lists by default today.

## 7. Conformance: how "the same results" is checked

- **Cases** (section 6.3): language-neutral calls with their expected results, data calls and discovery alike.
- **Runners.** Each language runs every case and writes the canonical table and envelope; one script compares them. Live cases run one language at a time (the API answers 429 to parallel runs).
- **Four layers** (JP, 6 Dec 2026; spec `conformance.layers`), so that the languages agree with each other and the options agree with each other, not only each call with its case:
  - **L1, offline, in each language's own tests:** a synthetic long table (`spec/fixtures/wide/long.csv`) and the table each wide format must make of it, built by `spec/tools/make_wide_fixtures.py`, which also checks that each output turns back into the long table. Each language pivots the input with its own code and compares; no network.
  - **L2, live:** each case against its `expect`.
  - **L3, live:** the three languages against each other, case by case: the table cell by cell, the record field by field, and from the envelope the status, warning codes, defaults, dataflows and counts.
  - **L4, live:** options against options. Relation keys say that two calls hold the same observations (`same_as`; `same_data_as`, after turning a wide table back into long), that one is a subset of another (`subset_of`: the defaults of the all-values call, `latest` and a year range of the call without them), or that one is the others together (`union_of`: several indicators, several countries). Twelve cases `GET-Q01` ... `GET-Q12` plus keys on existing cases; a runner sends each distinct request once per run.
  - Spellings only one language has, and the deprecated aliases (`wide_attributes`, R's `wide_sex` ..., Python's `wealth_quintile=`, `totals`), are checked by that language's own tests against the spec's spelling (`conformance.language_qa`).
  - Comparison: codes exact, doubles within 1e-9 relative, missing equal only to missing; the order of a wide format's value columns is not compared.
- **Python is the reference.** Python is the language with the broadest search under its main search function, and the one unicefstats-mcp is built on. Where the spec is silent, or a case's expected answer is in doubt, Python's behaviour decides and the spec is amended to say so. New behaviour lands in the spec and in Python first; R and Stata pass the same cases before the release that ships it.
- **Live fallback cases pin shape, not content.** RDM's fuzzy search can change its answer any day, so those cases check the columns, `metadata_source`, `match_field` and the warnings, and that an exact code RDM knows comes back with its card fields; they do not pin which indicators a free-text query returns.
- **Vintage pinned.** Discovery cases name the vintage; the runners read that vintage from root `metadata/vintages/`, not each language's shipped tree, so a case compares code, not metadata. Plan step B2 froze the first vintage there, `metadata/vintages/2026-12-06` (D7, #234; `scripts/freeze_metadata.py`), and each package's tree records the vintage it was made from in `_frozen.yaml`; before that, spec v0 pinned one tree for all three, `python/unicefdata/metadata/current` (JP, 5 Dec 2026).

## 8. Built for MCP servers and other programs

- **The spec is the tool schema.** Each verb's arguments and columns become an MCP tool's input and output schema. An MCP server becomes a thin layer over the Python package; its own lookups (unicefstats-mcp's indicator, dimension and country resolvers) are replaced by the verbs.
- **Plan before fetch.** An agent calls `unicef_plan` to see the dataflow, key, defaults and likely warnings without downloading anything, then makes the data call.
- **Small, predictable outputs.** Paging with a total, a `fields` choice, JSON-ready records, and nothing printed when a program calls.
- **Errors an agent can act on.** Typed errors and warnings with a code and a hint ("URBAN is not a residence code here; use U").
- **Reproducible answers.** Discovery reads a named metadata vintage, and every result says which; `unicef_coverage` and the opt-in `fallback="live"` are the only live discovery calls, and say so. An MCP server that wants new indicators found turns the fallback on.

How unicefstats-mcp's nine tools map:

| unicefstats-mcp tool | Verb |
|---|---|
| `search_indicators` | `unicef_indicators(search=...)` |
| `list_categories` | `unicef_dataflows()` |
| `list_countries` | `unicef_countries()` |
| `get_indicator_info`, `lookup_by_code` | `unicef_indicator_card(code)` |
| `get_temporal_coverage` | `unicef_coverage(indicator)` (live; the year guard on `get_data` uses it); `unicef_indicator_card(code)["coverage"]` for an offline answer |
| `get_data` | the data call |
| `get_api_reference`, `get_server_metadata` | the shipped spec file and the envelope's `spec_version` and `metadata_vintage` |

## 9. One core, two faces: people and programs

A structure built for MCP servers is good for people at the core and wrong for them at the surface, so the design keeps one core and gives it two faces.

**Where both gain.** Few operations with one meaning each, the same answer to the same question, empty results that say why, defaults that are stated, and a plan before a download. Today's inconsistencies (three meanings of `category`, searches with different pools under similar names) cost people as much as agents; people just notice later.

**Where they pull apart.**

| | A person wants | A program wants |
|---|---|---|
| Output | a readable summary, the indicator's description, Stata's clickable links | quiet, structured records |
| Volume | to see it all, then scroll | small pages with a total; only the fields asked for |
| Input | forgiving: "Brazil", `urban`, lower case, short commands | exact codes; an ambiguity reported, not guessed |
| Errors | a sentence that explains | a code and a hint it can act on |
| Exploring | browsing (dataflows, tiers, "show more") | searching with explicit filters |
| Syntax | each language's habits | one schema, the same in all three |

**How the design serves both.**

- **The core is strict.** Operations take exact arguments and return structured tables with the envelope; the conformance cases test this layer.
- **Forgiveness lives in the resolver, which both share.** "Brazil" becomes `BRA` and `urban` becomes `U` there; a program gets the same mapping, recorded in the envelope rather than done silently.
- **Friendliness lives in the presentation layer.** By default the data call prints one summary line: the indicator, rows, countries and aggregates, years, the dataflow and the defaults applied. When a default left other values out, the note naming them follows ("other values are available"), written from `defaults_applied` and `default_alternatives`, so the screen and the returned value cannot disagree; `quiet` hides the note, never the fields. `verbose` (default false; new in Python) prints everything beyond that line: the progress messages and the reference-metadata block. `quiet` prints nothing and overrides `verbose`; it is how programs call. `unicef_indicators` returns 50 rows by default, so its summary line says when that cut the table ("50 of 821 shown; `limit=None` for all"), from the envelope's `total` (JP, 6 Dec 2026). `rdm_metadata` says only whether RDM's reference metadata is attached to the result as an attribute; it prints nothing. (R's `metadata` argument already means the column level, "light" or "full", so there is no `metadata=True`.) Notes that mislead today are removed or reworded (#243). This layer never changes what is returned.
- **Two tests.** Conformance cases are the test for programs; the rendered example pages ([EXAMPLES.md](EXAMPLES.md)) are the test for people.

## 10. Keeping today's code working

Every name in use today keeps working, with its own arguments, defaults and return shape. `unicefData()` and `unicefdata, indicator()` do not change their arguments; their output changes only as sections 5 and 9 say (`indicator_name` filled, one summary line printed, and the wide formats' id columns of section 5.1: `geo_type` added, and a dimension with several values kept where its observations used to be merged).

The discovery functions (Python `search_indicators`, `list_indicators`, `list_dataflows`, `get_indicator_info`; R `unicefSearch`, `unicefInfo`, `search_indicators`, `list_indicators`, `list_dataflows`, `get_indicators_by_*`; Stata `unicefdata dataflows`/`flows`, `unicefdata indicators`, `unicefdata search`, `unicefdata, search()`, `unicefdata info`) become **compatibility wrappers**. Each keeps its signature, defaults and return shape, and takes its answer from the new core, so it agrees with the verb on content while keeping the form its callers expect. For example, Python's `list_indicators()` stays a dictionary keyed by code, and `list_dataflows()` keeps its `agency` and `version` columns (`python/tests/test_list_dataflows.py`). Each wrapper has a test that pins its old shape.

Where a wrapper's answer changes because the core changes (R's `search_indicators` searching the card fields and the whole pool; Stata's `unicefdata dataflows` listing every dataflow), the release notes say how.

**Versions.**

| Release | What changes |
|---|---|
| 3.0.1 | none of this (the patch release in progress) |
| 3.1.0 | spec 1.0; the eight verbs in all three languages; the envelope; wrappers silent; `indicator_name` filled; one summary line; coverage recorded at refresh; Stata doubles; wide formats carry `geo_type` and merge no observations |
| 3.2.0 | each wrapper prints a one-line note naming its verb |
| 4.0.0 (no earlier) | wrappers removed; monthly periods become `year + (month - 1) / 12` |

## 11. Getting there

| Step | What | Issues |
|---|---|---|
| 1. Spec v0 | `spec/unicefdata_api.yaml` with the verbs, the envelope, the conventions; conformance cases v0 (today's selection cases converted, plus discovery). Written and reviewed; no package code. | #236 |
| 2. Metadata | D7: one live tree, frozen package trees, discovery offline; Python's sync into the working directory fixed; the refresh records coverage per indicator; the release script copies the spec | #233, #234 |
| 3. Python | the verbs over today's functions; the full envelope; `unicef_plan`, `unicef_coverage`; quiet when called by a program; empty results keep their columns; selection words mapped | #237, #239, #241, #243 |
| 4. R | the verbs; one resolver with Python's (codes missing from the metadata); the wrappers; pass conformance | #236, #240 |
| 5. Stata | the `unicef_*` commands; doubles; the wrappers; pass conformance | #236, #238, #244 |
| 6. MCP | tool definitions generated from the spec; unicefstats-mcp moves to the verbs and drops its own resolvers | (unicefstats-mcp) |
| 7. dataGeo | reads `geo_type` and reports the aggregates it leaves off a map | (dataGeo) |

Each step is its own set of pull requests and passes the local gate. Steps 3 to 5 can overlap once the spec is signed off. The pull requests, files and acceptance cases are in the implementation plan (`internal/ARCHITECTURE_IMPLEMENTATION_PLAN.md`).

## 12. Decisions taken

The maintainer answered the ten choices on 5 Dec 2026.

| | Question | Decision |
|---|---|---|
| 1 | Verb names | `unicef_` prefix in all three: `unicef_dataflows`, `unicef_indicators`, `unicef_indicator_card`, `unicef_dimensions`, `unicef_countries`, `unicef_aggregates`, `unicef_plan`, and `unicef_coverage` (choice 9). The data call keeps its name. In Stata each verb is its own command, because the `unicefdata` subcommands of the same names exist and keep their shape. |
| 2 | Reference implementation | Python, the language with the broadest search under its main search function (R's `unicefSearch` returns the same results). |
| 3 | Today's names | compatibility wrappers: silent in 3.1.0, a note from 3.2.0, removal no earlier than 4.0.0 |
| 4 | Discovery source | shipped metadata; refresh is explicit and goes to the per-user cache (D7). Amended the same day: an opt-in `fallback="live"` on `unicef_indicators` and `unicef_indicator_card`, used only when the shipped metadata has no match, queries the SDMX indicator codelist and then RDM (exact code: the full record; free text: RDM's fuzzy search, marked as such); off by default. |
| 5 | Without `countries` | keep returning countries and aggregates; `geo_type` is the one country test, written in the spec; the envelope counts both. dataGeo reads `geo_type`. |
| 6 | `indicator_name` | filled by default |
| 7 | What the data call prints by default | one summary line; the reference-metadata block on request; nothing when quiet |
| 8 | Where the spec lives | `spec/` in this repository; the release script copies it into each package |
| 9 | Coverage for MCP | both: recorded at refresh and shown by `unicef_indicator_card` (offline, with its vintage), and a live verb `unicef_coverage` |
| 10 | Monthly periods | `year + month / 12` through 3.x, its December quirk documented; `year + (month - 1) / 12` from 4.0.0 |

### Settled at sign-off

The maintainer signed off this revision on 5 Dec 2026, settling the four items it had left open.

| | Question | Decision |
|---|---|---|
| 11 | Search pool (section 6.4) | all 821 codes; `has_card` = false marks the 269 whose entry has no RDM reference metadata (a non-empty `rdm_id`; JP, 6 Dec 2026), found on what their entry holds |
| 12 | `served` in `unicef_dimensions` | left out of spec 1.0. Nothing shipped records it reliably: the dataflow schemas' `values` come from a sample (data from 2020, the first 10,000 rows) yet are labelled `is_exhaustive` (#305). Revisited when plan step B3 tests the API's `availableconstraint`; if it is added then, it is a new column (spec 1.1). The same reasoning replaces `is_default` with `default_rank` (section 5.2): every default depends on the values served, so the table describes the rule, not its result |
| 13 | `stata/metadata/` | deleted in 3.0.1 PR 9 (D7, done 6 Dec 2026): no code read or wrote it and no manifest shipped it; git history keeps it |
| 14 | Wide formats (section 5.1) | fixed in 3.2.0, with a release note: `geo_type` right after `country` in every wide format; a disaggregation dimension with more than one value in the result stays an id column, so no observations are merged; in Stata the default filter applies only to dimensions the caller did not select |
