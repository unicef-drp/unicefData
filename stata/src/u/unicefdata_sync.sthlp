{smcl}
{* *! version 1.12.0  10Dec2026}{...}
{vieweralsosee "[R] unicefdata" "help unicefdata"}{...}
{vieweralsosee "[R] yaml" "help yaml"}{...}
{viewerjumpto "Syntax" "unicefdata_sync##syntax"}{...}
{viewerjumpto "Description" "unicefdata_sync##description"}{...}
{viewerjumpto "Options" "unicefdata_sync##options"}{...}
{viewerjumpto "Examples" "unicefdata_sync##examples"}{...}
{viewerjumpto "Limitations" "unicefdata_sync##limitations"}{...}
{viewerjumpto "Stored results" "unicefdata_sync##results"}{...}
{viewerjumpto "Author" "unicefdata_sync##author"}{...}
{title:Title}

{p2colset 5 26 28 2}{...}
{p2col :{cmd:unicefdata_sync} {hline 2}}Sync UNICEF metadata from SDMX API{p_end}
{p2colreset}{...}


{marker syntax}{...}
{title:Syntax}

{p 8 17 2}
{cmdab:unicefdata_sync}
[{cmd:,} {it:options}]

{synoptset 20 tabbed}{...}
{synopthdr}
{synoptline}
{syntab:What to sync}
{synopt:{opt all}}sync all metadata types (default){p_end}
{synopt:{opt dataflows}}sync dataflows only{p_end}
{synopt:{opt codelists}}sync codelists only{p_end}
{synopt:{opt countries}}sync country codes only{p_end}
{synopt:{opt regions}}sync regional codes only{p_end}
{synopt:{opt indicators}}sync indicators only{p_end}
{synopt:{opt history}}display sync history{p_end}
{synopt:{opt aggregates}}re-fetch the shipped country-aggregates store into PLUS/_/ (v2.7.0){p_end}
{synopt:{opt from(source)}}with {opt aggregates}: a checkout's stata/src, its _/ folder, the file, or a base URL{p_end}
{syntab:Options}
{synopt:{opt path(string)}}directory for metadata files{p_end}
{synopt:{opt suffix(string)}}suffix for output filenames (e.g., "_stataonly"){p_end}
{synopt:{opt verbose}}display detailed progress{p_end}
{synopt:{opt force}}force sync even if cache is fresh{p_end}
{synopt:{opt forcepython}}use the Python parser (see {help unicefdata_sync##paths:Parsers}){p_end}
{synopt:{opt forcestata}}use the Stata parser; refused with {opt indicators} or {opt dataflows} (see {help unicefdata_sync##paths:Parsers}){p_end}
{synopt:{opt enrichdataflows}}add dataflow mappings to indicator metadata{p_end}
{synopt:{opt fallbacksequences}}also generate fallback sequences file{p_end}
{synoptline}


{marker description}{...}
{title:Description}

{pstd}
{cmd:unicefdata_sync} synchronizes metadata from the UNICEF SDMX Data Warehouse 
API to local YAML files. This includes dataflow definitions, codelists, 
country codes, regional aggregates, and indicator mappings.

{pstd}
All generated YAML files follow the standardized {cmd:_unicefdata_<name>.yaml} 
naming convention and include watermark headers matching the R and Python 
implementations. Files are saved to {cmd:src/_/} alongside the helper ado files.

{pstd}
{bf:Prerequisites:} Some features require Python 3.6+ with specific packages:
{p_end}
{phang2}• {opt forcepython}: Requires {cmd:lxml} package{p_end}
{phang2}• {opt enrichdataflows}: Requires {cmd:requests} package{p_end}
{phang2}Install via: {cmd:pip install lxml requests}{p_end}

{pstd}
{bf:Note:} For complete metadata extraction, especially for large XML files
like dataflow schemas, consider using the Python-assisted version or the
Python library directly. See {help unicefdata_sync##limitations:Limitations} below.


{marker files}{...}
{title:Generated Files}

{pstd}
The following files are created in the {cmd:src/_/} directory:

{p2colset 8 40 42 2}{...}
{p2col:{cmd:_unicefdata_dataflows.yaml}}SDMX dataflow definitions (69 dataflows){p_end}
{p2col:{cmd:_unicefdata_codelists.yaml}}Valid dimension codes (sex, age, wealth, etc.){p_end}
{p2col:{cmd:_unicefdata_countries.yaml}}Country ISO3 codes from CL_COUNTRY (453 codes){p_end}
{p2col:{cmd:_unicefdata_regions.yaml}}Regional aggregates from CL_WORLD_REGIONS (111 codes){p_end}
{p2col:{cmd:_unicefdata_indicators.yaml}}Indicator catalog (733 indicators){p_end}
{p2col:{cmd:_unicefdata_sync_history.yaml}}Sync timestamps and version history{p_end}
{p2col:{cmd:_dataflows/*.yaml}}Dataflow schemas with dimension info (69 files){p_end}
{p2colreset}{...}


{marker watermark}{...}
{title:Watermark Format}

{pstd}
Each YAML file includes a {cmd:_metadata} block with:

        {cmd:_metadata:}
          {cmd:platform: stata}
          {cmd:version: '2.0.0'}
          {cmd:synced_at: '2025-12-05T10:00:00Z'}
          {cmd:source: <API URL>}
          {cmd:agency: UNICEF}
          {cmd:content_type: <type>}
          {cmd:<counts>}


{marker options}{...}
{title:Options}

{dlgtab:What to sync}

{phang}
{opt all} syncs all metadata types. This is the default behavior if no specific 
type is selected.

{phang}
{opt dataflows} syncs only the dataflows metadata from the API.

{phang}
{opt codelists} syncs only the codelists metadata (excluding CL_COUNTRY and 
CL_WORLD_REGIONS which are handled separately).

{phang}
{opt countries} syncs only the country codes from CL_COUNTRY.

{phang}
{opt regions} syncs only the regional aggregate codes from CL_WORLD_REGIONS.

{phang}
{opt indicators} syncs only the indicator catalog metadata.

{phang}
{opt history} displays the sync history without performing any sync operation.

{phang}
{opt aggregates} re-fetches {cmd:_unicefdata_country_aggregates.yaml}, the
country-aggregates store behind {cmd:unicefdata aggregates}, {cmd:addmeta()} and
{cmd:geo_type}, into the installed {cmd:PLUS/_/} tree. The store is built by the
Python sync ({cmd:python -m unicefdata.crm_client}) from UNICEF DAPM's
Country-and-Region-Metadata ETL; Stata pulls the shipped copy. The fetched file
is checked before it replaces the installed one (every record complete, counts
equal to the totals declared in {cmd:_metadata}; otherwise r(610)), so a failed
or truncated download never overwrites a good store. {opt from()} points at a source other than the
canonical raw GitHub tree. {opt path()} and {opt suffix()} are refused.
Stata twin of R {cmd:sync_country_aggregates()} and Python
{cmd:sync_country_aggregates()}.

{phang2}Example: {cmd:unicefdata_sync, aggregates}{p_end}
{phang2}Example: {cmd:unicefdata_sync, aggregates from("path/to/unicefData/stata/src") verbose}{p_end}
{phang2}Example: {cmd:unicefdata, sync(aggregates)}{p_end}

{dlgtab:Options}

{phang}
{opt path(string)} specifies the directory where metadata files should be saved.
If not specified, the command auto-detects the package installation directory.

{phang}
{opt suffix(string)} appends a suffix to all output filenames before the .yaml 
extension. This is useful for generating separate metadata files using different 
parsers. For example, {opt suffix("_stataonly")} creates files like 
{cmd:_unicefdata_dataflows_stataonly.yaml}.

{phang}
{opt verbose} displays detailed progress messages including file names and counts.

{phang}
{opt force} forces a sync operation even if the cached metadata is still fresh
(less than 30 days old).

{phang}
{opt forcepython} forces use of the Python-based XML parser. Requires Python 3.6+
with the {cmd:lxml} package installed. Every step has a Python path; see
{help unicefdata_sync##paths:Parsers}.

{phang}
{opt forcestata} forces use of the pure Stata parser. No external dependencies 
required but may be slower for large files. The indicator metadata,
its enrichment, the fallback sequences and the dataflow index and schemas
have no Stata path, so {opt forcestata} with {opt indicators} or
{opt dataflows} (or with {opt all}, the default) stops with r(198); see
{help unicefdata_sync##paths:Parsers}.

{phang}
{opt enrichdataflows} queries the API for all 70 dataflows and adds a {cmd:dataflows}
field to each indicator in {cmd:_unicefdata_indicators_metadata.yaml}. This shows
which dataflow(s) contain each indicator. Requires Python with the {cmd:requests}
package installed. Takes approximately 1-2 minutes to complete. It is always on
with {opt indicators}. The step then adds each indicator's tier and
disaggregations. The disaggregations come from the dimension values per dataflow
in {cmd:_unicefdata_dataflow_metadata.yaml}: the copy in {opt path()} if there is
one, else the installed copy; the step prints which. {cmd:unicefdata_refresh_all}
rebuilds that file from the API. If the enrichment cannot run, the step fails
and the previous file is kept; it used to leave a file without tiers and report
success.

{phang}
{opt fallbacksequences} also generates {cmd:_dataflow_fallback_sequences.yaml} which
maps indicator prefixes to dataflow sequences. Only works with {opt enrichdataflows}.
This file is used by {cmd:unicefdata} for automatic dataflow detection.


{marker examples}{...}
{title:Examples}

{pstd}Basic sync with minimal output{p_end}
{p 8 12}{stata "unicefdata_sync" :. unicefdata_sync}{p_end}

{pstd}Sync with detailed progress{p_end}
{p 8 12}{stata "unicefdata_sync, verbose" :. unicefdata_sync, verbose}{p_end}

{pstd}Sync all metadata types{p_end}
{p 8 12}{stata "unicefdata_sync, all" :. unicefdata_sync, all}{p_end}

{pstd}Sync indicators only{p_end}
{p 8 12}{stata "unicefdata_sync, indicators" :. unicefdata_sync, indicators}{p_end}

{pstd}Sync indicators with dataflow enrichment (~1-2 min){p_end}
{p 8 12}{stata "unicefdata_sync, indicators force enrichdataflows" :. unicefdata_sync, indicators force enrichdataflows}{p_end}

{pstd}Sync indicators with enrichment and fallback sequences{p_end}
{p 8 12}{stata "unicefdata_sync, indicators force enrichdataflows fallbacksequences" :. unicefdata_sync, indicators force enrichdataflows fallbacksequences}{p_end}

{pstd}Sync dataflows only{p_end}
{p 8 12}{stata "unicefdata_sync, dataflows" :. unicefdata_sync, dataflows}{p_end}

{pstd}Sync countries only{p_end}
{p 8 12}{stata "unicefdata_sync, countries" :. unicefdata_sync, countries}{p_end}

{pstd}View sync history{p_end}
{p 8 12}{stata "unicefdata_sync, history" :. unicefdata_sync, history}{p_end}

{pstd}Force sync even if cache is fresh{p_end}
{p 8 12}{stata "unicefdata_sync, force verbose" :. unicefdata_sync, force verbose}{p_end}

{pstd}Sync to specific directory{p_end}
{phang2}{cmd:. unicefdata_sync, path("./metadata") verbose}{p_end}

{pstd}Generate Stata-only metadata with suffix{p_end}
{phang2}{cmd:. unicefdata_sync, suffix("_stataonly") verbose}{p_end}


{marker paths}{...}
{title:Parsers}

{pstd}
Each step uses the parser below. {opt forcestata} or {opt forcepython} on a
step without that parser stops the command with r(198) before anything is
fetched or written; it used to be ignored. Native Stata versions of the
Python-only steps are planned; until they exist, the refusals stand.

{p2colset 5 33 35 2}{...}
{p2col:{it:Step (target)}}{it:default; forcestata; forcepython}{p_end}
{p2line}
{p2col:Dataflows list ({opt dataflows})}Stata; {bf:refused}; Python{p_end}
{p2col:Dataflow index and schemas ({opt dataflows})}Python; {bf:refused}; Python{p_end}
{p2col:Codelists ({opt codelists})}Stata; Stata; Python{p_end}
{p2col:Countries, regions}Stata; Stata; Python{p_end}
{p2col:Indicator list ({opt indicators})}by file size; {bf:refused}; Python{p_end}
{p2col:Indicator metadata ({opt indicators})}Python; {bf:refused}; Python{p_end}
{p2col:Enrichment ({opt indicators})}Python; {bf:refused}; Python{p_end}
{p2col:Fallback sequences ({opt indicators})}Python; {bf:refused}; Python{p_end}
{p2col:{opt rdm}, {opt aggregates}}a download, no parser; {bf:refused}; {bf:refused}{p_end}
{p2line}
{p2colreset}{...}

{pstd}
So {cmd:unicefdata_sync, forcestata} does not run: name the targets
instead, as in {cmd:unicefdata_sync, codelists countries regions forcestata}.
{cmd:unicefdata_sync, forcepython} runs every step with Python. For the
dataflows list, the codelists, the countries, the regions and the indicator
list, either parser only reads the XML, and one writer builds the file, so
the two give the same file. The indicator list is read by Python when its
XML is over 500 KB, as it is today, and by Stata otherwise; if Python fails,
the sync says so and Stata reads it instead. Without Python, the dataflow index and schemas are not built and
nothing is written for them; the step reports why.


{marker limitations}{...}
{title:Known Limitations}

{pstd}
{bf:⚠️  Stata Macro Length Limits (Error 920)}

{pstd}
Stata has internal limits on macro string length that can cause issues when 
parsing large XML files from the UNICEF SDMX API. This affects:

{p2colset 8 40 42 2}{...}
{p2col:{cmd:_dataflow_index.yaml}}May have an empty or incomplete dataflows list{p_end}
{p2col:{cmd:_dataflows/*.yaml}}Individual schema files may not be generated{p_end}
{p2colreset}{...}

{pstd}
These limitations occur because:

{phang2}1. Large XML responses exceed Stata's local macro limit (~32,768 characters){p_end}
{phang2}2. The pure Stata XML parser must accumulate content in macros{p_end}
{phang2}3. Some UNICEF dataflow schemas contain extensive metadata{p_end}

{pstd}
{bf:Recommended Solutions:}

{pstd}
{ul:Option 1: Use Python-assisted extraction (recommended)}

{phang2}The standard {cmd:unicefdata_sync} command (without suffix) uses Python 
for large XML files when available. This provides complete metadata extraction:{p_end}

{phang3}{cmd:. unicefdata_sync, verbose}{p_end}

{pstd}
{ul:Option 2: Use the Python library directly}

{phang2}For complete control and guaranteed full extraction:{p_end}

{phang3}{cmd:python:}{p_end}
{phang3}{cmd:from unicef_api.schema_sync import sync_all}{p_end}
{phang3}{cmd:sync_all()}{p_end}
{phang3}{cmd:end}{p_end}

{pstd}
{ul:Option 3: Use the R package}

{phang2}The R implementation handles large XML files without macro limitations:{p_end}

{phang3}In R: {cmd:unicefData::sync_all_metadata()}{p_end}

{pstd}
{bf:Metadata Consistency}

{pstd}
The unicefData package is designed to generate consistent metadata across Python, 
R, and Stata. All files should have matching record counts and metadata headers. 
If you notice discrepancies, regenerate using the Python or R implementations 
as the reference.


{marker results}{...}
{title:Stored results}

{pstd}
{cmd:unicefdata_sync} stores the following in {cmd:r()}:

{synoptset 20 tabbed}{...}
{p2col 5 20 24 2: Scalars}{p_end}
{synopt:{cmd:r(dataflows)}}number of dataflows synced{p_end}
{synopt:{cmd:r(indicators)}}number of indicators synced{p_end}
{synopt:{cmd:r(codelists)}}number of codelists synced{p_end}
{synopt:{cmd:r(countries)}}number of country codes synced{p_end}
{synopt:{cmd:r(regions)}}number of regional codes synced{p_end}

{p2col 5 20 24 2: Macros}{p_end}
{synopt:{cmd:r(vintage_date)}}date of this sync (YYYY-MM-DD){p_end}
{synopt:{cmd:r(python_failed)}}steps whose Python parser failed, so that the Stata parser wrote the file, with Python's return code, e.g. {cmd:Indicators(r(603))}; empty if none{p_end}
{synopt:{cmd:r(synced_at)}}ISO 8601 timestamp of sync{p_end}
{synopt:{cmd:r(path)}}path to metadata directory{p_end}

{pstd}
If a step fails, {cmd:unicefdata_sync} ends with {err:Sync finished with errors:},
naming each failed step and why, with or without {opt verbose}, and exits with
the first failed step's return code: for example r(677) when the dataflow list
or a codelist could not be downloaded, or r(601) when a Python helper failed (it
printed a traceback, never reported success, or wrote no file). Steps that
succeeded keep their files, and the counts above are still stored. A sync with
a failed step is not recorded in the sync history, so the 30-day staleness
warning still counts from the last sync that succeeded.


{marker author}{...}
{title:Author}

{pstd}
Joao Pedro Azevedo, UNICEF{break}
jpazevedo@unicef.org{break}
{browse "https://jpazvd.github.io/"}

{pstd}
Part of the {cmd:unicefData} package for accessing UNICEF Data Warehouse.


{marker seealso}{...}
{title:Also see}

{psee}
Online: {browse "https://data.unicef.org/":UNICEF Data Warehouse}, 
{browse "https://sdmx.data.unicef.org/":UNICEF SDMX API}

{psee}
Help: {helpb unicefdata}, {helpb yaml}, {helpb wbopendata} (similar command for World Bank data)
{p_end}
