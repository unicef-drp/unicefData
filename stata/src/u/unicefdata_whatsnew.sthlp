{smcl}
{* *! version 3.2.0  14Dec2026}{...}
{vieweralsosee "unicefdata" "help unicefdata"}{...}
{vieweralsosee "unicefdata_sync" "help unicefdata_sync"}{...}
{vieweralsosee "unicefdata_examples" "help unicefdata_examples"}{...}
{viewerjumpto "v3.2.0" "unicefdata_whatsnew##v320"}{...}
{viewerjumpto "v3.1.0" "unicefdata_whatsnew##v310"}{...}
{viewerjumpto "v3.0.0" "unicefdata_whatsnew##v300"}{...}
{viewerjumpto "v2.7.0" "unicefdata_whatsnew##v270"}{...}
{viewerjumpto "v2.6.0" "unicefdata_whatsnew##v260"}{...}
{viewerjumpto "v2.5.0" "unicefdata_whatsnew##v250"}{...}
{viewerjumpto "v2.4.1" "unicefdata_whatsnew##v241"}{...}
{viewerjumpto "v2.4.0" "unicefdata_whatsnew##v240"}{...}
{viewerjumpto "v2.3.0" "unicefdata_whatsnew##v230"}{...}
{viewerjumpto "v2.2.1" "unicefdata_whatsnew##v221"}{...}
{viewerjumpto "v2.2.0" "unicefdata_whatsnew##v220"}{...}
{viewerjumpto "v2.1.0" "unicefdata_whatsnew##v210"}{...}
{viewerjumpto "v2.0.0" "unicefdata_whatsnew##v200"}{...}
{viewerjumpto "v1.10.0" "unicefdata_whatsnew##v1100"}{...}
{viewerjumpto "v1.6.0" "unicefdata_whatsnew##v160"}{...}
{viewerjumpto "v1.5.2" "unicefdata_whatsnew##v152"}{...}
{viewerjumpto "v1.5.1" "unicefdata_whatsnew##v151"}{...}
{viewerjumpto "v1.5.0" "unicefdata_whatsnew##v150"}{...}
{viewerjumpto "v1.4.0" "unicefdata_whatsnew##v140"}{...}
{viewerjumpto "v1.3.0" "unicefdata_whatsnew##v130"}{...}
{title:Title}

{p2colset 5 30 32 2}{...}
{p2col :{cmd:unicefdata} What's New {hline 2}}Version history and release notes{p_end}
{p2colreset}{...}

{pstd}
{it:Return to {help unicefdata:main help file}}
{p_end}


{marker v320}{...}
{title:What's New in v3.2.0 (14Dec2026)}

{pstd}
{bf:Several changes alter what an unchanged command returns or installs.}
R and Python also move to 3.2.0, each with its own changelog. The full
list is in the
{browse "https://github.com/unicef-drp/unicefData/blob/main/stata/CHANGELOG.md":changelog}.

{pstd}
{bf:yaml is a dependency, no longer part of the package.} On Stata 16+,
{cmd:search()} installs it from GitHub the first time it needs it; without
yaml the metadata is read line by line, which is slower. The package lists
75 files.

{pstd}
{bf:The wide formats follow R's and Python's rules.} {cmd:geo_type} comes
after {cmd:country}; a dimension with more than one value stays an id
variable; two different observations for one cell are r(198), naming the
cells; two sources in one cell split the row by {cmd:data_source}. The new
{cmd:wide_dimensions()} reshapes any dimension; {cmd:wide_attributes()} is
its alias, and its variables are now {cmd:value_}{it:code}. An unknown
{cmd:wide*} option is r(198) before any download; it was ignored.

{pstd}
{bf:{cmd:latest}, {cmd:mrv()} and {cmd:circa} keep every row of the period
they choose}: {cmd:data_source} is not part of a series. In a calendar year
with a survey the custodian marks {cmd:data_source_priority} 1, the others
are set aside (the warning {cmd:source_priority_used} says where this
changed the rows). A row with no period is never chosen, {cmd:circa} with
{cmd:keepduplicates} keeps exact duplicates, {cmd:dropna} applies before
{cmd:mrv()}, and {cmd:latest} with {cmd:mrv()} is r(198).

{pstd}
{bf:A selection or a default keeps only the codes it names} in an indicator
that has the dimension; the observations with no value in it were kept.
With {cmd:raw}, an explicit {cmd:_T} that an indicator does not serve keeps
its observations.

{pstd}
{bf:New variables.} {cmd:indicator_name} is filled by default, and
{cmd:data_source_priority} is returned where the dataflow serves it.

{pstd}
{bf:Several indicators, one served by no dataflow:} the others'
observations, {cmd:r(query_status)} {cmd:partial}, and the warning
{cmd:indicator_not_served}. A failed request (not a 404) for one of them
ends the command with its return code. When every one is skipped for a
subnational dataflow, the code is r(198); it was r(601).

{pstd}
{bf:Warnings are returned} in {cmd:r(n_warnings)}, {cmd:r(warning_codes)},
{cmd:r(warning_}{it:k}{cmd:_code)} (also {cmd:_message} and {cmd:_hint}) and
{cmd:char _dta[unicefdata_warnings]}: {cmd:dimension_absent},
{cmd:filter_not_served}, {cmd:circa_year_used}, {cmd:no_total_served},
{cmd:source_priority_used}, {cmd:indicator_not_served} and
{cmd:subnational_required}.

{pstd}
{bf:The shipped metadata is frozen from vintage 2026-12-14.}


{marker v310}{...}
{title:What's New in v3.1.0 (10Dec2026)}

{pstd}
{bf:Some fixes change what an unchanged command returns.} R and Python also
move to 3.1.0; each has its own changelog.

{pstd}
{bf:{cmd:raw} refuses a list of years, {cmd:circa}, {cmd:latest} and
{cmd:mrv()}}: r(198) before any request, naming each option refused. A
year or a range still applies.

{pstd}
{bf:{cmd:latest} and {cmd:mrv()} keep each series} (a country, an
indicator and its value of every dimension present), as {cmd:circa} does:
{cmd:disability(ALL) latest} returns the latest year for each value.

{pstd}
{bf:A dimension without its own option defaults to {cmd:_T}} from the
dataflow that served the data, and an explicit {cmd:_T} that is not served
means the default, as in R and Python.

{pstd}
{bf:An empty result has the core variables} ({cmd:iso3 country period
geo_type indicator indicator_name value unit}), and {cmd:r(success)} is 1.

{pstd}
{bf:Several indicators keep every digit of their values}, and
{cmd:simplify} applies to long results only.

{pstd}
{bf:{cmd:unicefdata_sync} refuses a parser that a step does not have}
(r(198)): name the targets, as in
{cmd:unicefdata_sync, codelists countries regions forcestata}.

{pstd}
{bf:First use installs this release's metadata} from the release's tag on
GitHub, an upgrade replaces the previous release's metadata, and a setup
that cannot reach its source no longer deletes the installed files.

{pstd}
{bf:The shipped metadata is frozen from vintage 2026-12-10.}


{marker v300}{...}
{title:What's New in v3.0.0 (03Dec2026)}

{pstd}
{bf:3.0.0 is a major version: an unchanged command can return different
observations or return codes.} {cmd:_T} is now the default for every dimension
where it is served; an unknown country returns rc 0 and 0 observations (was
r(111)) and an unknown indicator r(677) (was r(111)); {cmd:attributes()} that
matches nothing leaves 0 observations; {cmd:nometadata} also drops the RDM
block. Use {cmd:ALL} in an option for every value. R and Python move to 3.0.0
with the same rule. Details below and in the changelog.

{pstd}
{bf:One selection rule for every disaggregation, the same in R and Python.}
{cmd:sex()}, {cmd:age()}, {cmd:wealth()}, {cmd:residence()}, {cmd:maternal_edu()},
{cmd:education_level()} and {cmd:disability()} take one code, several (separated
by spaces, {cmd:+} or commas, in any case) or {cmd:ALL}: {cmd:wealth(Q1 Q5)},
{cmd:wealth(Q1+Q5)} and {cmd:wealth(q1, q5)} are the same request. Codes not served
are dropped with a note listing the values served; if none is served, 0
observations remain. The cases are shared with R and Python
({cmd:tests/fixtures/selection_cases.txt}, QA DL-15).

{pstd}
{bf:The default is {cmd:_T} wherever it is served.} A dimension you do not select
keeps its total, for every dimension (including head_of_house, ethnic_group and
the WASH school and facility types), whatever the indicator metadata says. Where
{cmd:_T} is not served, age takes the first of {cmd:Y0T4 Y0T14 Y0T17 Y15T49 ALLAGE}
and disability {cmd:PD}. The default is applied after the download, so every
value is requested; NT_ANT_HAZ_NE2 for ETH now gives 7 rows, as in R and Python,
not 109. Under {cmd:nofilter} no default is applied.

{pstd}
{bf:You are told when a default left values out}, and which:

{p 8 8 2}{txt}Note: CME_MRY0T4 - defaults applied; other values are available:{p_end}
{p 8 8 2}{txt}  sex: _T (default); also F M{p_end}
{p 8 8 2}{txt}  wealth: _T (default); also Q1 Q2 Q3 Q4 Q5{p_end}
{p 8 8 2}{txt}  Select them with the option, e.g. sex(F), or ALL for every value.{p_end}

{pstd}
{bf:{cmd:attributes()} follows the same rule.} The documented {cmd:_Q1} now matches
the served {cmd:Q1}, and a filter that matches nothing leaves 0 observations, not
the unfiltered data. It filters the rows already selected: use
{cmd:wealth(ALL) attributes(_T _Q1 _Q5) wide_attributes}.

{pstd}
{bf:{cmd:nometadata} gives the brief display}: the indicator, dataflow and
observations, without the RDM block (the {cmd:rdm_*} characteristics are still
set). The RDM block ends with a link to the RDM record. R and Python now print
the same display after a download.

{pstd}
{bf:Errors, empty results and {cmd:raw} give the same answer as R and Python.}
{cmd:raw} applies {cmd:countries()} and the selections you give, and no default
(it kept every country, then failed with r(110)). Exact duplicate observations
are dropped with a note; {cmd:keepduplicates} keeps them. Without {cmd:diagnose},
an empty result sets {cmd:r(query_status)} and {cmd:char _dta[unicefdata_query_status]}
to {cmd:country_not_found} (served, not for these countries) or
{cmd:filtered_to_empty} (a selection matched nothing). QA DL-19, DL-20.

{pstd}
{bf:Country codes are checked against the shipped list.} A code that is not in
{cmd:_unicefdata_countries.yaml} (the warehouse's CL_COUNTRY codelist) or
{cmd:_unicefdata_regions.yaml} (CL_WORLD_REGIONS: {cmd:WB_MI}, {cmd:UNDEV_*}) is still
requested and named in a note; if none of the codes is known and nothing comes
back, {cmd:r(query_status)} is {cmd:country_unknown}. {cmd:r(message)} says why
a result is empty, and with {cmd:diagnose} {cmd:r(available_countries)} lists up
to 20 codes that have data. {cmd:char _dta[unicefdata_retrieved_at]} records when
the data came back, in UTC as in R and Python when Stata's Python integration is
set up. {cmd:wide_attributes} without a dimension now pivots every disaggregation,
as documented; it was ignored. QA DL-21, EXT-04.

{pstd}
{bf:Fixes.} The dataflow schemas are installed on first use; without them a new
install returned totals for requested breakdowns (QA DL-08). {cmd:wide} with
{cmd:wide_indicators} or {cmd:wide_attributes} is refused before anything is
downloaded. A query with no rows returns 0 observations instead of r(111); an
indicator missing from the shipped metadata is looked for on the server.

{marker v270}{...}
{title:What's New in v2.7.0 (20Oct2026)}

{pstd}
{bf:Where a country sits now comes from one shipped store.} Its UNICEF reporting
and programme region, World Bank income level and region, WHO region, UNSD M49
region and SIDS / LDC / LLDC status are read from
{cmd:_unicefdata_country_aggregates.yaml}, a vintage-stamped extract of UNICEF
DAPM's Country-and-Region-Metadata ETL (155 aggregates from 11 agencies, 249
countries), pulled at sync time and mirrored into the Stata, R and Python trees.
Three hand-maintained tables that disagreed with each other are now fallbacks.

{pstd}
{bf:New subcommand: {cmd:unicefdata aggregates}.} {cmd:members(UNICEF_LAC)} lists an
aggregate's ISO3 codes, {cmd:country(BRA)} a country's aggregates,
{cmd:list [agency() type()]} the aggregates themselves; each displays a table and
sets {cmd:r()}, and {cmd:clear} replaces the data in memory with the columns the
Python and R functions return. Offline. See
{help unicefdata##aggregates:Country aggregates}.

{pstd}
{bf:{cmd:addmeta()} is data-driven, and grows.} {cmd:region} stays the UNICEF
reporting region at its top level and unmatched countries still read
{cmd:Unknown}, but the 12 Caribbean small states the embedded table dropped to
{cmd:Unknown} now resolve to Latin America and Caribbean, Western Europe is no
longer split out of Europe and Central Asia (matching R and Python), Djibouti
and Sudan move to Sub-Saharan Africa per the SDMX hierarchy, and
{cmd:income_group} is the current World Bank classification. New keys:
{cmd:reporting_region}, {cmd:programme_region}, {cmd:wb_region}, {cmd:who_region}
and the 0/1 flags {cmd:sids}, {cmd:ldc}, {cmd:lldc}. Every classification key
also adds its {cmd:_code} companion ({cmd:region_code} = {cmd:UNICEF_SSA}, ...).
Aggregate rows are left empty instead of {cmd:Unknown}.

{pstd}
{bf:{cmd:geo_type} tags every served aggregate.} CL_WORLD_REGIONS misses whole
families the warehouse serves (African Union regions and economic communities,
SDGRC, UNICEF_ROSA, WORLD); on a 2023 under-five mortality pull 22 of 69
aggregate rows were tagged as countries. The store's codes are unioned in and
any REF_AREA that is not a 3-letter ISO code is an aggregate.

{pstd}
{bf:{cmd:sync(aggregates)}} re-fetches the store into the installed tree,
checking it before it replaces the current copy.

{pstd}
QA: META-04 (offline query surface), META-05 (data-driven {cmd:addmeta}) and
SYNC-05 ({cmd:sync(aggregates)}).
Example: {cmd:unicefdata_examples example13}.


{marker v260}{...}
{title:What's New in v2.6.0 (28Aug2026)}

{pstd}
{bf:{cmd:circa} answers the question you asked.} Two defects made it answer a
different one.

{pstd}
It could not reach a nearby year at all. {cmd:year(2019)} narrows the request to
2019 alone, so when 2019 held no observation there was nothing for
{cmd:circa} to be {it:near} — the option documented as "find the closest
available year" returned an empty result instead of the closest year. The
request is no longer narrowed when {cmd:circa} is in play; the target year still
drives the matching, so {cmd:year(2010) circa} on a survey indicator now returns
the 2011 round rather than nothing.

{pstd}
It also discarded disaggregations. Picking the nearest year keyed on country and
indicator only, so a query asking for {cmd:sex(M F _T)} came back with one sex —
not fewer rows than requested, but a different slice, and silently. The key now
carries whichever breakdowns are present (sex, age, wealth, residence, maternal
education, unit), so every series keeps its own nearest year.

{pstd}
{bf:Corrected documentation:} the Technical section described a {cmd:curl}
option, a {cmd:nocurl} option and a {cmd:"unicefdata/2.5.0 (Stata)"} User-Agent
header. No such header is sent and neither option does anything — downloads go
through Stata's own {helpb copy} command. Because the syntax ends in a catch-all
for legacy options, {cmd:nocurl} was absorbed silently rather than refused,
which is why the claim survived so long. The section now describes what the
command actually does.

{pstd}
{bf:Test fixtures are authoritative again:} the QA suite unpacked its baseline
archive only when no loose copy was already present, so a working tree holding
superseded fixtures kept them indefinitely and the regression check compared
live data against numbers nobody could see. It now unpacks every run.


{marker v250}{...}
{title:What's New in v2.5.0 (17Aug2026)}

{pstd}
{bf:Indicator reference metadata, offline:} every indicator now carries the
UNICEF Reference Data Management (RDM) record alongside the SDMX codelist —
definition, numerator and denominator, method of computation, unit of measure,
sector and domain, SDG target, custodian agency, data sources, tags and related
indicators. It ships inside the package, so none of it costs a network call.
{p_end}

{pstd}
{bf:{cmd:unicefdata, info(}{it:CODE}{cmd:)} is a full indicator card:} one
screen that answers "what is this number, who computes it, how, and what can I
break it down by". The card redraws itself to your {cmd:c(linesize)}
(tested at 79, 110 and 160), keeps every label and value on one column-15
gutter, wraps long indicator names instead of truncating them, and prints the
real disaggregations read from the dataflow schema rather than a guess. Add
{cmd:verbose} for the per-dimension code lists, or click the card's
{cmd:fullmetadata} link for the long-form narrative (definition, limitations,
interpretation). Clicking the card's {cmd:Fetch:} link now downloads {it:all}
countries — it used to hand you a two-country example by mistake.
{p_end}

{pstd}
{bf:{cmd:unicefdata search} filters on the reference metadata:} narrow the
738-indicator catalogue with {cmd:text()}, {cmd:sdg()}, {cmd:sector()},
{cmd:custodian()}, {cmd:tag()}, {cmd:type()} and {cmd:flags()}, alone or
combined. {cmd:sdg(1)} matches SDG
targets under goal 1 only (it used to also match 16.2.1), an unrecognised
{cmd:flags()} name now matches nothing and is reported in
{cmd:r(flags_unknown)}, and {cmd:limit(0)} means "no cap". Hits print with a
clickable code that fetches the indicator.
{p_end}

{pstd}
{bf:Export a card to YAML or JSON:} run
{cmd:unicefdata describe, indicator(}{it:CODE}{cmd:) saving(card.yaml)} — or
{cmd:saving(card.json)} — writes the whole card to a file; the format follows
the extension, or force it with {cmd:format(yaml|json)}. Output is
byte-reproducible by default (the timestamp is opt-in via {cmd:stamp} /
{cmd:generated_at()}), so exports can be diffed. The same document is produced
by the R and Python packages, field for field.
{p_end}

{pstd}
{bf:One answer in all three languages:} Stata, R and Python now read the same
metadata stores and apply the same rules, so the same query returns the same
indicator card, the same disaggregation code lists and the same search result
set in each. A cross-language parity harness enforces it.
{p_end}

{marker v241}{...}
{title:What's New in v2.4.1 (20Apr2026)}

{pstd}
{bf:Bug fix — English indicator names enforced:} The UNICEF SDMX API returns
descriptions in the client's requested language. Without an explicit
{cmd:Accept-Language} header the server occasionally returned non-English
names (e.g. Spanish for some CME indicators). The Python metadata-sync script
({cmd:build_dataflow_metadata.py}) that generates Stata's YAML metadata now
sets {cmd:Accept-Language: en} on all SDMX requests, ensuring Stata users
consistently see English indicator descriptions (fixes issue #45).
{p_end}

{pstd}
{bf:CI — weekly metadata sync stabilised:} The GitHub Actions workflow that
refreshes YAML metadata weekly was failing every Monday with a git checkout
conflict. This is now resolved; automated metadata updates resume from the
next scheduled run (fixes issues #65 #66 #68 #69 #75 #80).
{p_end}

{marker v240}{...}
{title:What's New in v2.4.0 (26Mar2026)}

{pstd}
{bf:Query Status Codes ({cmd:diagnose} option):} New option that classifies empty results
so callers know {it:why} a query returned no data. When {cmd:diagnose} is specified,
year filters are applied client-side (avoids SDMX API 404 quirk on survey dataflows)
and the following return scalars are set:
{p_end}

{phang2}{cmd:r(query_status)} — one of {cmd:ok}, {cmd:year_not_found},
{cmd:year_beyond_range}, {cmd:country_not_found}, or {cmd:indicator_not_found}{p_end}
{phang2}{cmd:r(available_years)} — space-separated list of years with data{p_end}
{phang2}{cmd:r(nearest_year)} — closest available year to the requested year{p_end}
{phang2}{cmd:r(message)} — human-readable explanation{p_end}

{pstd}
{bf:Example:}
{p_end}

{phang2}{cmd:. unicefdata, indicator(MNCH_CSEC) countries(BRA) year(2020) diagnose clear}{p_end}
{phang2}{cmd:. return list}{p_end}
{phang2}{it:r(query_status) = "year_beyond_range"}{p_end}
{phang2}{it:r(available_years) = "2000 2001 ... 2019"}{p_end}
{phang2}{it:r(nearest_year) = 2019}{p_end}

{pstd}
{bf:Cross-language parity:} All three platforms (Python, R, Stata) now support
the {cmd:diagnose} parameter at v2.4.0 with the same 5 status codes.
See {cmd:docs/QUERY_STATUS_CODES.md} for the full specification.
{p_end}


{marker v230}{...}
{title:What's New in v2.3.0 (18Feb2026)}

{pstd}
{bf:Discovery Caching (Stata 16+):} Indicator search now uses frame-based session caching.
The YAML metadata is parsed once per session and stored in a Stata frame, making subsequent
{cmd:search()} calls near-instantaneous.
{p_end}

{pstd}
{bf:New infrastructure:}
{p_end}
{phang2}• {cmd:__unicef_parse_indicators_yaml}: Bulk YAML parser that reads the full indicators
metadata file into a one-row-per-indicator dataset{p_end}
{phang2}• {cmd:_unicef_load_indicators_cache}: Frame cache manager with parser-version-based
invalidation — automatically re-parses when the parser is updated{p_end}

{pstd}
{bf:Search improvements ({cmd:_unicef_search_indicators} v2.0.0):}
{p_end}
{phang2}• Stata 16+: dataset-based search on cached metadata (code, name, description, dataflows){p_end}
{phang2}• Stata 14–15: unchanged line-by-line YAML parsing (full backward compatibility){p_end}
{phang2}• New {cmd:nocache} option forces re-parsing of the YAML file{p_end}

{pstd}
{bf:Cache management:}
{p_end}
{phang2}• {cmd:unicefdata, clearcache} now also drops the {cmd:_unicef_indicators} frame{p_end}
{phang2}• {cmd:unicefdata_sync} automatically invalidates the cached frame after metadata refresh{p_end}

{pstd}
{bf:Code cleanup:}
{p_end}
{phang2}• Archived vestigial {cmd:_query_indicators.ado} and {cmd:_query_metadata.ado}
(inherited from wbopendata, zero live call sites){p_end}


{marker v221}{...}
{title:What's New in v2.2.1 (18Feb2026)}

{pstd}
{bf:Bug Fixes (Code Review):} Systematic review of v2.2.0 addressing 4 high-priority bugs
and 7 medium/low improvements.
{p_end}

{pstd}
{bf:Critical fixes:}
{p_end}
{phang2}• Multi-indicator fallback overwrite: primary HTTP import no longer clobbers valid fallback data{p_end}
{phang2}• Search tier-filter bypass: first match block now applies tier/orphan filtering{p_end}
{phang2}• {cmd:latest}/{cmd:mrv} filter: all required variables checked individually (not just last {cmd:_rc}){p_end}
{phang2}• Removed corrupt {cmd:_unicef_fetch_with_fallback.ado} (3-byte file, no callers){p_end}

{pstd}
{bf:Cleanup:}
{p_end}
{phang2}• Removed dead {cmd:_get_sdmx_fetch} and {cmd:_get_sdmx_parse_structure} programs (-74 lines){p_end}
{phang2}• Fixed São Tomé country match (broad strpos replaced with iso3 == "STP"){p_end}
{phang2}• Label loop count now computed dynamically instead of hardcoded{p_end}
{phang2}• Removed non-existent files from pkg manifests{p_end}


{marker v220}{...}
{title:What's New in v2.2.0 (10Feb2026)}

{pstd}
{bf:Major QA Expansion:} Test suite expanded to 63 tests across 16 families (100% pass rate).
{p_end}

{pstd}
{bf:Input Validation (3 new checks):}
{p_end}
{phang2}• {cmd:wide_indicators} with a single indicator now raises {err:error 198} (previously only warned){p_end}
{phang2}• {cmd:attributes()} without {cmd:wide_attributes} or {cmd:wide_indicators} now raises {err:error 198} (previously silently ignored){p_end}
{phang2}• {cmd:circa} without {cmd:year()} now raises {err:error 198} (previously silently ignored){p_end}

{pstd}
{bf:Compound Quoting Fix:}
{p_end}
{phang2}• All {cmd:strpos()} and {cmd:lower()} calls on the {cmd:`0'} macro now use compound quotes{p_end}
{phang2}• Fixes parsing errors when {cmd:fromfile()} paths contain special characters{p_end}

{pstd}
{bf:Dataset Metadata ({cmd:char}):}
{p_end}
{phang2}• Dataset-level {cmd:_dta[]} chars record version, timestamp, syntax, indicator, dataflow{p_end}
{phang2}• Variable-level chars on value and indicator columns{p_end}
{phang2}• New {cmd:nochar} option to suppress char metadata writes{p_end}

{pstd}
{bf:New Test Families:}
{p_end}
{phang2}• {cmd:DATA} — Data integrity tests (value types, numeric/string validation){p_end}
{phang2}• {cmd:MULTI} — Multi-indicator tests (wide_indicators and wide format){p_end}
{phang2}• {cmd:PERF} — Performance tests (runtime benchmarking){p_end}
{phang2}• {cmd:REGR} — Regression tests (baseline value comparisons){p_end}
{phang2}• {cmd:DET} expanded from 6 to 11 tests (multi-country, time series, vaccination fixtures){p_end}

{pstd}
{bf:Cross-Platform:}
{p_end}
{phang2}• XPLAT metadata paths corrected (Root/R/Stata instead of Python/R/Stata){p_end}
{phang2}• EXT-05: Replaced unavailable CCRI dataflow with ECD; accepts graceful API error{p_end}


{marker v210}{...}
{title:What's New in v2.1.0 (07Feb2026)}

{pstd}
{bf:Cache Management:} New {cmd:clearcache} subcommand drops cached frames and reloads metadata.
{p_end}

{pstd}
{bf:Path Resolution:}
{p_end}
{phang2}• 3-tier path resolution (PLUS -> findfile/adopath -> cwd) replaces hardcoded paths{p_end}
{phang2}• 404 errors now include tried dataflows in messages{p_end}

{pstd}
{bf:Cross-Language Test Suite:}
{p_end}
{phang2}• 39 shared fixture tests (Python 14, R 13, Stata 12) using shared CSV fixtures{p_end}
{phang2}• New {cmd:YAML_SCHEMA.md} documents all 7 YAML file types{p_end}

{pstd}
{bf:Bug Fixes:}
{p_end}
{phang2}• R {cmd:apply_circa()}: Countries with all-NA values no longer silently dropped{p_end}
{phang2}• R hardcoded paths replaced with {cmd:system.file()} resolution{p_end}
{phang2}• Stata hardcoded paths replaced with 3-tier resolution{p_end}


{marker v200}{...}
{title:What's New in v2.0.0 (24Jan2026)}

{pstd}
{bf:Major Quality Milestone:} All QA tests passing (38/38, 100% success rate)
{p_end}

{pstd}
{bf:SYNC-02 Enrichment Fix:}
{p_end}
{phang2}• Fixed critical path extraction bug in metadata enrichment pipeline{p_end}
{phang2}• Phase 2-3 enrichment now working: tier classification + disaggregations{p_end}
{phang2}• Previously: 37/38 tests passing (SYNC-02 failed with "enrichment incomplete"){p_end}
{phang2}• Now: 38/38 tests passing in 10m 17s{p_end}

{pstd}
{bf:Technical Details:}
{p_end}
{phang2}• Root cause: Incorrect directory path extraction from YAML file paths{p_end}
{phang2}• Solution: Implemented forvalues loop to find rightmost slash properly{p_end}
{phang2}• Impact: Metadata synchronization pipeline fully operational{p_end}

{pstd}
{bf:Enhanced Reliability:}
{p_end}
{phang2}• All enrichment phases complete successfully{p_end}
{phang2}• Improved YAML file path resolution{p_end}
{phang2}• Better error handling and diagnostics{p_end}


{marker v1100}{...}
{title:What's New in v1.10.0 (18Jan2026)}

{pstd}
{bf:Enhanced info() display:} The {opt info()} option now shows SDMX dimension codes
alongside human-readable values, enabling direct use in API queries.
{p_end}

{pstd}
{bf:New info() features:}
{p_end}
{phang2}• Shows both values and SDMX codes (e.g., "M, F, _T (total)" for SEX){p_end}
{phang2}• Displays clickable API Query URL for testing in browser{p_end}
{phang2}• Shows full URN for SDMX identification{p_end}
{phang2}• Excludes technical dimensions (UNIT_MEASURE) from disaggregations{p_end}

{pstd}
{bf:Streamlined post-fetch display:} After data retrieval, the indicator summary
is now concise with a clickable tip directing users to {cmd:info()} for full metadata.
{p_end}

{pstd}
{bf:SDMX dimension code reference:}
{p_end}
{phang2}{cmd:SEX}: M (Male), F (Female), _T (Total){p_end}
{phang2}{cmd:RESIDENCE}: U (Urban), R (Rural), _T (Total){p_end}
{phang2}{cmd:WEALTH_QUINTILE}: Q1, Q2, Q3, Q4, Q5, _T (Total){p_end}
{phang2}{cmd:AGE}: Y0T4, Y5T9, Y10T14, Y15T17, etc.{p_end}
{phang2}{cmd:EDUCATION_LEVEL}: L0_2, L1, L2, L3 (ISCED levels){p_end}

{pstd}
{bf:Example:} View full metadata with SDMX codes:
{p_end}
{phang2}{cmd:. unicefdata, info(ED_ANAR_L2)}{p_end}


{marker v160}{...}
{title:What's New in v1.6.0 (12Jan2026)}

{pstd}
{bf:Stata dataflow enhancements:} Extended support for COD, TRGT, SPP, and WT indicator prefixes
with automatic dataflow detection. Expanded PT subdataflows to include child marriage (PT_CM)
and female genital mutilation (PT_FGM) indicators.
{p_end}

{pstd}
{bf:New prefix-to-dataflow mappings:}
{p_end}
{phang2}{cmd:COD} - Maps to {cmd:CAUSE_OF_DEATH} dataflow (18+ health indicators){p_end}
{phang2}{cmd:TRGT} - Maps to {cmd:CHILD_RELATED_SDG} dataflow{p_end}
{phang2}{cmd:SPP} - Maps to {cmd:SOC_PROTECTION} dataflow{p_end}
{phang2}{cmd:WT} - Maps to {cmd:PT} dataflow (child labor indicators){p_end}

{pstd}
{bf:PT subdataflow support:}
{p_end}
{phang2}Extended PT fallback sequence: {cmd:PT} → {cmd:PT_CM} → {cmd:PT_FGM} → {cmd:CHILD_PROTECTION} → {cmd:GLOBAL_DATAFLOW}{p_end}
{phang2}Enables indicators like {cmd:PT_CM_EMPLOY_12M} (168 observations){p_end}

{pstd}
{bf:Bug fixes:}
{p_end}
{phang2}Fixed fallback import bug that prevented re-import skip logic{p_end}
{phang2}Properly initializes {cmd:fallback_used} flag throughout indicator fetch{p_end}

{pstd}
{bf:Testing:} Cross-platform validation confirms Stata parity with Python performance
on all tested indicators (seed-42: 19 new successes, 0 regressions).
{p_end}

{pstd}
{bf:Example:} Fetch child marriage employment indicator:
{p_end}
{phang2}{cmd:. unicefdata PT_CM_EMPLOY_12M, clear}{p_end}
{phang2}{cmd:. list if countryname == "Ghana" & year == 2020}{p_end}


{marker v152}{...}
{title:What's New in v1.5.2 (06Jan2026)}

{pstd}
{bf:wide_indicators enhancements:} The {opt wide_indicators} reshape now creates
empty numeric columns for every requested indicator even when filtered data have zero
observations. This prevents "variable not found" reshape failures and keeps downstream code
reliable. Output columns always include:
{p_end}
{phang2}{cmd:lb} - Lower confidence bound{p_end}
{phang2}{cmd:ub} - Upper confidence bound{p_end}
{phang2}{cmd:status} - Observation status code{p_end}
{phang2}{cmd:status_name} - Observation status{p_end}
{phang2}{cmd:source} - Data source{p_end}
{phang2}{cmd:refper} - Reference period{p_end}
{phang2}{cmd:notes} - Country notes{p_end}

{pstd}
{it:Note:} All variables have descriptive labels accessible via {cmd:describe} or {cmd:codebook}.
Variable names are aligned with the R {cmd:get_unicef()} and Python {cmd:unicef_api} packages.
{p_end}


{marker v151}{...}
{title:What's New in v1.5.1 (Dec2025)}

{pstd}
{bf:wide_attributes option:} New reshape option that creates columns with disaggregation 
suffixes (e.g., {cmd:CME_MRY0T4_T}, {cmd:CME_MRY0T4_M}, {cmd:CME_MRY0T4_F}).
{p_end}

{pstd}
{bf:attributes() filter:} New option to select specific attribute codes when using 
{opt wide_attributes}. Example: {cmd:attributes(_T _Q1 _Q5)} keeps only total, poorest, 
and richest quintiles.
{p_end}


{marker v150}{...}
{title:What's New in v1.5.0 (Nov2025)}

{pstd}
{bf:circa option:} Find the closest available year for each country when the exact 
requested year is not available. Enables cross-country comparisons when data 
availability varies.
{p_end}

{pstd}
{bf:latest option:} Automatically retrieve only the most recent observation for each 
country-indicator combination.
{p_end}


{marker v140}{...}
{title:What's New in v1.4.0 (Oct2025)}

{pstd}
{bf:YAML metadata:} Full integration with {helpb yaml} package for indicator discovery 
and validation. Metadata files synchronized with R and Python implementations.
{p_end}

{pstd}
{bf:Discovery commands enhanced:}
{p_end}
{phang2}{cmd:unicefdata, search(keyword)} - Search indicators by keyword{p_end}
{phang2}{cmd:unicefdata, info(indicator)} - Get indicator details and supported disaggregations{p_end}
{phang2}{cmd:unicefdata, flows} - List all available dataflows{p_end}


{marker v130}{...}
{title:What's New in v1.3.0 (Sep2025)}

{pstd}
{bf:wide_indicators option:} Reshape multiple indicators into separate columns for 
cross-indicator analysis.
{p_end}

{pstd}
{bf:addmeta() option:} Add country metadata columns (region, income_group, etc.) 
to downloaded data.
{p_end}

{pstd}
{bf:wide option:} Reshape years into columns (yr2015, yr2016, etc.) for time-series 
analysis.
{p_end}


{marker history}{...}
{title:Earlier Versions}

{pstd}
{bf:v1.0.0:} Initial internal  release with basic download functionality, country and year filtering, disaggregation options. (2024)
{p_end}

{title:Author}

{pstd}
Joao Pedro Azevedo, UNICEF{break}
jpazevedo@unicef.org{break}
{browse "https://jpazvd.github.io/"}

{pstd}
{it:Return to {help unicefdata:main help file}}
{p_end}
