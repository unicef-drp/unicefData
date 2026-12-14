{smcl}
{* *! version 3.2.0  14Dec2026}{...}
{vieweralsosee "[R] import delimited" "help import delimited"}{...}
{vieweralsosee "" "--"}{...}
{vieweralsosee "unicefdata_sync" "help unicefdata_sync"}{...}
{vieweralsosee "unicefdata_whatsnew" "help unicefdata_whatsnew"}{...}
{vieweralsosee "wbopendata" "help wbopendata"}{...}
{vieweralsosee "yaml" "help yaml"}{...}
{viewerjumpto "Syntax" "unicefdata##syntax"}{...}
{viewerjumpto "Options" "unicefdata##options"}{...}
{viewerjumpto "Examples" "unicefdata##examples"}{...}
{viewerjumpto "Stored results" "unicefdata##results"}{...}
{viewerjumpto "Metadata" "unicefdata##metadata"}{...}
{viewerjumpto "Author" "unicefdata##author"}{...}
{hline}
{cmd:help unicefdata}{right:{bf:version 3.2.0}}
{hline}

{title:Title}

{p2colset 5 20 22 2}{...}
{p2col :{cmd:unicefdata} {hline 2}}Download indicators from UNICEF Data Warehouse{p_end}
{p2colreset}{...}


{marker syntax}{...}
{title:Syntax}

{p 8 16 2}
{cmd:unicefdata}{cmd:,} {it:{help unicefdata##parameters:Parameters}} [{it:{help unicefdata##options:Options}}]

{p 8 16 2}
{cmd:unicefdata} {cmd:describe}{cmd:,} {opt ind:icator(code)} [{opt sav:ing(filename)} {opt format(yaml|json)} {opt replace} {opt st:amp} {opt gen:erated_at(string)} {opt ver:bose} {opt nodown:load} {opt meta:path(path)}]

{p 8 16 2}
{cmd:unicefdata} {cmd:search}{cmd:,} [{opt text(string)} {opt type(string)} {opt sdg(string)} {opt flags(string)} {opt sector(string)} {opt cust:odian(string)} {opt tag(string)} {opt data:flow(string)} {opt l:imit(#)} {opt meta:path(path)} {opt ver:bose}]

{p 8 16 2}
{cmd:unicefdata} {cmd:rdmrecord}{cmd:,} {opt ind:icator(code)} {opt sav:ing(filename)} [{opt format(json|yaml)} {opt replace} {opt from(source)} {opt ver:bose}]

{p 8 16 2}
{cmd:unicefdata} {cmd:aggregates}{cmd:,} [{opt list} | {opt count:ry(ISO3)} | {opt members(code)}] [{opt agency(string)} {opt type(string)} {opt clear} {opt meta:path(path)} {opt ver:bose}]

{synoptset 27 tabbed}{...}
{marker parameters}{...}
{synopthdr:Parameters}
{synoptline}
{synopt :{opt indicator(code)}}indicator code(s) to download (accepts multiples){p_end}
{p 20 20 6}{it:(or)}{p_end}
{synopt :{opt dataflow(code)}}dataflow ID to download all indicators{p_end}

{synoptset 27 tabbed}{...}
{synopthdr:Options}
{synoptline}
{synopt :{opt countries(codes)}}filter by ISO3 country codes{p_end}
{synopt :{opt year(range)}}time period (single year, range, or list){p_end}
{synopt :{opt long}} keep data in long format (default){p_end}
{synopt :{opt wide}} reshape with years as columns (yr2018, yr2019, etc.){p_end}
{synopt :{opt wide_indicators}} reshape with indicators as columns{p_end}
{synopt :{opt wide_dimensions(dims)}} reshape with the named dimension(s) as columns{p_end}
{synopt :{opt wide_attributes}} deprecated alias of {opt wide_dimensions()}; bare, pivots every dimension with more than one value{p_end}
{synopt :{opt latest}} keep only the most recent value per country-disaggregation{p_end}
{synopt :{opt circa}} find closest available year{p_end}
{synopt :{opt clear}} replace data in memory{p_end}
{synopt :{opt sex(value)}}filter by sex (_T, M, F, several, or ALL){p_end}
{synopt :{opt wealth(value)}}filter by wealth quintile (e.g. Q1, Q1 Q5, ALL){p_end}
{synopt :{opt residence(value)}}filter by residence (_T, U, R, or ALL; URBAN, RURAL and TOTAL also accepted){p_end}
{synopt :{opt addmeta(fields)}}add country metadata columns{p_end}
{synopt :{opt nordm:meta}} suppress the default RDM reference metadata display and {cmd:rdm_*} dataset characteristics{p_end}
{synopt :{opt full:metadata}} show all paragraphs of the long-form RDM sections (default: first paragraph){p_end}
{synopt :{opt simplify}} keep only essential columns{p_end}
{synopt :{opt nosparse}} keep all standard columns (default: drop empty){p_end}
{synopt :{opt dropna}} drop missing values{p_end}
{synopt :{opt subnational}} enable access to subnational dataflows{p_end}
{synopt :{opt verbose}} display progress messages{p_end}
{synopt :{opt diagnose}} classify empty results: set r(query_status), r(available_years), r(nearest_year), r(message){p_end}
{synopt :{opt keepdup:licates}} keep exact duplicate observations (dropped by default){p_end}
{synopt :{opt fromfile(filename)}}load from CSV file instead of API (CI/testing){p_end}
{synopt :{opt tofile(filename)}}save API response to CSV for test fixtures{p_end}
{synopt :{opt noerror}}suppress printed error messages (programmatic use){p_end}
{synopt :{opt clearcache}}drop all in-memory cached frames and exit{p_end}
{synoptline}

{synoptset 27 tabbed}{...}
{synopthdr:Metadata Sync}
{synoptline}
{synopt :{opt sync}}sync all metadata from UNICEF API{p_end}
{synopt :{opt sync(target)}}sync specific metadata: {it:all}, {it:dataflows}, {it:indicators}, {it:countries}, {it:codelists}, {it:regions}, {it:rdm}, {it:aggregates}{p_end}
{synopt :{opt force}}bypass 30-day cache freshness check{p_end}
{synopt :{opt forcepython}}use Python XML parser (see {help unicefdata_sync##paths:Parsers}){p_end}
{synopt :{opt forcestata}}use pure Stata XML parser; not with indicators (see {help unicefdata_sync##paths:Parsers}){p_end}
{synoptline}
{p 4 6 2}
{cmd:unicefdata} requires an internet connection. See {help unicefdata_whatsnew:What's New} for version history.{p_end}


{marker sections}{...}
{title:Sections}

{pstd}
{help unicefdata##syntax:Syntax} | 
{help unicefdata##defaults:Defaults} | 
{help unicefdata##options:Options} | 
{help unicefdata##examples:Examples} | 
{help unicefdata##results:Stored results} | 
{help unicefdata##metadata:Metadata} |
{help unicefdata##aggregates:Aggregates} |
{help unicefdata##consistency:Cross-Platform} | 
{help unicefdata##author:Author}
{p_end}


{marker defaults}{...}
{title:Default Behavior}
{p 40 20 2}(Go up to {it:{help unicefdata##sections:Sections Menu}}){p_end}

{pstd}
{bf:Summary of defaults when options are omitted:}
{p_end}

{p2colset 5 30 32 2}{...}
{p2col:{bf:Option}}{bf:Default Value}{p_end}
{p2line}
{p2col:{opt countries()}}All countries{p_end}
{p2col:{opt year()}}All available years{p_end}
{p2col:{opt sex()}}Total ({cmd:_T}) where served, else every value{p_end}
{p2col:{opt wealth()}}Total ({cmd:_T}) where served, else every value{p_end}
{p2col:{opt residence()}}Total ({cmd:_T}) where served, else every value{p_end}
{p2col:{opt age()}}{cmd:_T}, else the first served of {cmd:Y0T4 Y0T14 Y0T17 Y15T49 ALLAGE}, else every value{p_end}
{p2col:{opt maternal_edu()}}Total ({cmd:_T}) where served, else every value{p_end}
{p2col:{opt education_level()}}Total ({cmd:_T}) where served, else every value{p_end}
{p2col:{opt disability()}}{cmd:_T}, else {cmd:PD} (persons without disabilities), else every value{p_end}
{p2col:{it:Other dimensions}}Total ({cmd:_T}) where served, else every value (see {it:Default behavior} below){p_end}
{p2col:{it:Output format}}{cmd:long} (one row per observation){p_end}
{p2col:{it:Empty columns}}{cmd:sparse} (drop empty columns){p_end}
{p2col:{it:Missing values}}Keep missing values{p_end}
{p2col:{it:Variable names}}All lowercase{p_end}
{p2col:{it:Variable labels}}Descriptive labels on all variables{p_end}
{p2line}
{p2colreset}{...}

{pstd}
{bf:Key behavioral notes:}
{p_end}

{phang2}• {bf:Disaggregation defaults:} An omitted filter option keeps the total ({cmd:_T})
where the data serve one. Where they do not, age takes the first served of {cmd:Y0T4 Y0T14 Y0T17 Y15T49 ALLAGE},
disability takes {cmd:PD}, and other dimensions keep every value (see {it:Default behavior} below).
Use {cmd:ALL} to retrieve all available disaggregation values.{p_end}

{phang2}• {bf:Variable naming:} All variable names are lowercase (e.g., {cmd:indicator}, not 
{cmd:INDICATOR}). All variables have descriptive labels.{p_end}

{phang2}• {bf:Codes-only columns (default):} API requests use {cmd:labels=id} to return
code values and avoid duplicate human-readable label columns. Output columns are
codes by default; map to labels via metadata as needed. This matches the default
behavior in the R and Python implementations.{p_end}

{phang2}• {bf:Wide format:} When using {opt wide}, year columns are prefixed with {cmd:yr} 
(e.g., {cmd:yr2018}, {cmd:yr2019}); a monthly period is {cmd:yr2015_917}, the period
with three decimals and the point an underscore (a Stata name cannot hold a dot).
The id columns come first: iso3, country, geo_type, the country columns, indicator
when several are requested, each disaggregation with more than one value, and
data_source where two sources give one cell (see {help unicefdata##wide_rules:the wide formats}).{p_end}

{phang2}• {bf:Sparse mode:} By default, columns with no data are dropped. Use {opt nosparse} 
to keep all 22 standard columns for cross-platform consistency.{p_end}


{marker options}{...}
{title:Options}
{p 40 20 2}(Go up to {it:{help unicefdata##sections:Sections Menu}}){p_end}

{dlgtab:Main}

{phang}
{opt indicator(string)} specifies the indicator code(s) to download. 
Multiple indicators can be separated by spaces. Use {cmd:indicator(all)} to 
download {bf:all} indicators from a dataflow in {bf:bulk download mode}, which is 
significantly faster than fetching indicators individually. Example indicators include:
{p_end}
{phang2}{cmd:CME_MRY0T4} - Under-5 mortality rate{p_end}
{phang2}{cmd:CME_MRY0} - Infant mortality rate{p_end}
{phang2}{cmd:NT_ANT_HAZ_NE2} - Stunting prevalence{p_end}
{phang2}{cmd:IM_DTP3} - DTP3 immunization coverage{p_end}
{phang2}{cmd:WS_PPL_W-B} - Basic drinking water services{p_end}
{phang2}{cmd:all} - Download all indicators from specified dataflow (bulk mode){p_end}

{phang}
{opt dataflow(string)} specifies the dataflow ID. When specified without {cmd:indicator()}, 
automatically activates {bf:bulk download mode} and downloads all indicators from the dataflow. 
A warning message will be displayed. Use the {cmd:verbose} option to see progress. 
Common dataflows include:
{p_end}
{phang2}{cmd:CME} - Child mortality estimates{p_end}
{phang2}{cmd:NUTRITION} - Nutrition indicators{p_end}
{phang2}{cmd:IMMUNISATION} - Immunization coverage{p_end}
{phang2}{cmd:EDUCATION} - Education indicators{p_end}
{phang2}{cmd:WASH_HOUSEHOLDS} - Water, sanitation, and hygiene{p_end}
{phang2}{cmd:HIV_AIDS} - HIV/AIDS indicators{p_end}
{phang2}{cmd:MNCH} - Maternal, newborn, child health{p_end}
{phang2}{cmd:ECD} - Early childhood development{p_end}
{phang2}{cmd:PT} - Child protection{p_end}

{phang}
{opt countries(string)} filters data to specific countries using ISO3 codes.
Multiple codes can be space or comma separated (e.g., {cmd:countries(ALB USA BRA)}).

{phang}
{opt year(string)} specifies the year(s) to retrieve. Supports three formats:
{p_end}
{phang2}{bf:Single year:} {cmd:year(2020)} - fetch only 2020{p_end}
{phang2}{bf:Range:} {cmd:year(2015:2023)} - fetch years 2015 through 2023{p_end}
{phang2}{bf:List:} {cmd:year(2015,2018,2020)} - fetch non-contiguous years{p_end}
{pstd}
If omitted, all available years are retrieved.

{phang}
{opt circa} finds the closest available year for each country when the exact 
requested year is not available. This allows cross-country comparisons when 
data availability varies. Different countries may have different actual years 
in the result. Only applies when {opt year()} is specified. An observation
with no period is never taken. {opt keepduplicates} applies as without
{opt circa}: an observation nearest two years is returned once (#479).
{p_end}
{pstd}
Example: {cmd:year(2015), circa} might return 2014 data for Country A and
2016 data for Country B if 2015 is not available for either.

{pstd}
{bf:Constraint:} {cmd:circa} requires {cmd:year()} to be specified. Using {cmd:circa}
without {cmd:year()} raises {err:error 198}.

{dlgtab:Disaggregation Filters}

{phang}
{opt sex(string)} filters by sex. Values include:
{p_end}
{phang2}{cmd:_T} - Total (both sexes, default){p_end}
{phang2}{cmd:F} - Female{p_end}
{phang2}{cmd:M} - Male{p_end}
{phang2}{cmd:ALL} - Keep all disaggregations{p_end}

{phang}
{opt age(string)}, {opt wealth(string)}, {opt residence(string)},
{opt maternal_edu(string)}, {opt education_level(string)} and
{opt disability(string)} provide additional disaggregation filters.

{pstd}
{it:Selecting values:} every disaggregation option takes one code, several codes,
or {cmd:ALL}, by the same rule as the R and Python clients. Several codes may be
separated by spaces, {cmd:+} or commas, in any case: {cmd:wealth(Q1 Q5)},
{cmd:wealth(Q1+Q5)} and {cmd:wealth(q1, q5)} are the same request. {cmd:ALL}
keeps every value served, the total included.

{pstd}
{it:Default behavior:} If you omit a disaggregation option, {cmd:unicefdata} keeps
the total {cmd:_T} of that dimension wherever the data serve one - for every
dimension, including those without an option of their own (head_of_house,
ethnic_group, the school type of the WASH dataflows, ...), and whatever the
indicator metadata says. Where {cmd:_T} is not served, age takes the first served
of {cmd:Y0T4}, {cmd:Y0T14}, {cmd:Y0T17}, {cmd:Y15T49}, {cmd:ALLAGE}, disability
takes {cmd:PD} (persons without disabilities), and any other dimension keeps
every value. The R and Python clients follow the same rule; the shared test
cases are in {cmd:tests/fixtures/selection_cases.txt} of the source repository.

{pstd}
When a default leaves out other values the data serve, {cmd:unicefdata} says so:
a note names each such dimension, the default kept and the other values, and
how to select them, for example

{p 8 8 2}{txt}Note: CME_MRY0T4 - defaults applied; other values are available:{p_end}
{p 8 8 2}{txt}  sex: _T (default); also F M{p_end}
{p 8 8 2}{txt}  wealth: _T (default); also Q1 Q2 Q3 Q4 Q5{p_end}
{p 8 8 2}{txt}  Select them with the option, e.g. sex(F), or ALL for every value.{p_end}

{pstd}
A dimension without an option of its own is listed too; {opt raw} returns
every value of it.

{pstd}
{it:Values not served:} requested codes that the data does not carry are dropped,
with a note listing the values it does carry. If none of the requested codes is
served, {cmd:unicefdata} returns 0 observations with a message, not the unfiltered
data. Asking for {cmd:_T} where there is no total behaves like the default. An
option for a dimension the indicator does not have is ignored, with a warning.

{dlgtab:Discovery Commands (v1.3.0)}

{phang}
{opt flows} lists all available UNICEF SDMX dataflows. Use {opt detail} for 
extended information and {opt verbose} for metadata path. {opt dataflows} is 
an alias for {opt flows}.
{p_end}

{phang}
{opt dataflow(string)} {it:(v1.5.1)} displays the schema for a specific dataflow,
including its dimensions (REF_AREA, INDICATOR, SEX, etc.) and attributes
(DATA_SOURCE, OBS_STATUS, etc.). This helps understand the structure of
the data and which filter options are available.
{p_end}

{phang}
{opt search(string)} searches for indicators by keyword. Searches both
indicator codes and names (case-insensitive). Use {opt limit(#)} to control
maximum results.
{p_end}

{dlgtab:RDM Reference Metadata}

{pstd}
The UNICEF Reference Data Manager (RDM, {browse "https://rdmapi.unicef.org"}) is
the registry where the {it:meaning} of each indicator lives: definitions,
numerator/denominator, methodology, sector/domain taxonomy, SDG and SOWC
classifications, custodians, and data sources. During metadata sync these fields
are baked into the local {cmd:_unicefdata_indicators.yaml} (short fields) and
{cmd:_unicefdata_indicator_details.yaml} (long-form texts), so both features
below work offline. RDM coverage is best-effort (about 75% of registry
indicators); indicators without an RDM record are skipped gracefully.
{p_end}

{pstd}
{bf:info() and describe read the same data — they differ in depth, not in
source.} Both render one assembler, {cmd:_unicef_indicator_card}, which resolves
all three shipped YAMLs: {cmd:_unicefdata_indicators.yaml} (short RDM
enrichment), {cmd:_unicefdata_indicator_details.yaml} (long-form texts) and
{cmd:_unicefdata_indicators_metadata.yaml} (the SDMX codelist — urn, dataflows,
dimensions). That is why {cmd:info()} shows RDM prose and {cmd:describe} shows
SDMX dataflows and disaggregations: neither command is "the SDMX view" or "the
RDM view". Choose between them by what you need:
{p_end}
{phang2}{cmd:unicefdata, info(}{it:code}{cmd:)} — the {bf:one-screen card}:
facts first, the first paragraph of each long-form section, clickable links, and
a closing {cmd:Fetch:} line. For reading at the console mid-analysis.{p_end}
{phang2}{cmd:unicefdata describe, indicator(}{it:code}{cmd:)} — the {bf:full
record}: every paragraph, all eight classifications, the complete related list,
plus the export contract ({opt sav:ing()}, {opt format()}, {opt st:amp},
{opt gen:erated_at()}). For the reproducible artifact.{p_end}
{phang2}The only {it:source} distinction in the package is {bf:local vs live}:
{cmd:describe} is offline (path B, "what unicefData knows"), while
{cmd:rdmrecord} is live (path A, "what RDM says"). See {it:Two export paths —
do not conflate them} below.{p_end}

{phang}
{cmd:unicefdata describe, indicator(}{it:code}{cmd:)} prints a formatted
reference block for one indicator: name, definition, sector/domain, custodian,
data sources, classification flags (SDG, SOWC, COVID, emergency), dataflows and
disaggregations (from the SDMX codelist), related indicators, and — when
available — long-form sections (rationale, concepts,
limitations, computation method, SDG progress methodology). Long-form texts are
read from the local {cmd:_unicefdata_indicator_details.yaml}; if that file is
not shipped locally it is downloaded once over https and cached under
{cmd:PLUS/_/}.
{p_end}
{phang2}Example: {cmd:unicefdata describe, indicator(CME_MRY0T4)}{p_end}
{phang2}The {opt ind:icator()} option may be abbreviated ({cmd:ind()}).
{opt nodown:load} suppresses the one-time https download of the long-form
details file; {opt meta:path(path)} points at an alternative metadata
directory (mainly for testing).{p_end}
{phang2}{cmd:describe} returns everything it displays in {cmd:r()} — including
the long-form texts, the eight classifications, the disaggregation list, the
links and the provenance block. See {help unicefdata##results:Stored results}.{p_end}

{phang}
{bf:Indicator card export.} {opt sav:ing(filename)} writes the indicator's full
card to a standalone file (add {opt replace} to overwrite), as {bf:YAML or
JSON}: the format follows the {bf:file extension} — {cmd:card.json} writes
JSON, {cmd:card.yaml} (and any other suffix) writes YAML — and
{opt format(yaml|json)} overrides it. Both encodings carry {bf:identical keys
and values in the same order}, so they are interchangeable inputs downstream;
the chosen format comes back in {cmd:r(saving_format)}. JSON is the form the
factsheet data island and {cmd:jq} pipelines read natively; YAML stays the
human-editable form and matches the shipped metadata files. The file has
the same {bf:section order and key names} as the Python and R exports — a
{cmd:_metadata} provenance header ({cmd:generated_by}, {cmd:content_type},
{cmd:code}, {cmd:metadata_vintage}, {cmd:rdm_record}, {cmd:api_query}, and
{cmd:generated_at} only when you ask for it) followed by {cmd:code},
{cmd:found} and the card sections {cmd:identity}, {cmd:reference},
{cmd:long_form}, {cmd:taxonomy}, {cmd:classification}, {cmd:related},
{cmd:dims}, {cmd:links} and {cmd:provenance}. Absent values and empty sections
are omitted.
{p_end}
{phang2}{bf:An unknown code is an error, not a document.} Exporting a code the
registry does not carry exits {cmd:111} and writes {bf:nothing} — not even over
an existing file — the same contract in the three languages (Python's
{cmd:card_export()} raises {cmd:KeyError}, R's {cmd:unicefDescribe(file =)}
stops): a {cmd:found: false} file is not a card. A code that {it:is} known but
carries no RDM record still exports; that is a real card with fewer
sections.{p_end}
{phang2}The {bf:scalar style differs} across the three languages, so the files
are {bf:not} byte-identical to each other: Stata writes every string as a
double-quoted scalar with {cmd:\n} escapes, Python and R write multi-paragraph
long-form values as YAML literal block scalars ({cmd:|-}). All three load to
the same values under PyYAML, {cmd:yaml::read_yaml()} and
{cmd:__unicef_rdm_lookup} (which reads both styles), so they are
interchangeable as {it:input}, not as bytes.{p_end}
{phang2}{bf:Reproducible by default.} {cmd:generated_at} is never auto-filled
in any of the three languages, so two exports of the same indicator from the
same metadata vintage are byte-identical and can be diffed. {opt st:amp} adds a
wall-clock timestamp; {opt gen:erated_at(string)} sets an explicit ISO-8601 one.
The version in {cmd:generated_by} is parsed from the {cmd:*! v} header of
{cmd:unicefdata.ado}.{p_end}
{phang2}{bf:The dims contract.} Each {cmd:dims} entry is
{cmd:{c -(}dimension, codes[], names[]{c )-}} carrying the {it:real} codelist
values for the indicator's dataflow (from the shipped
{cmd:_unicefdata_dataflow_metadata.yaml} and {cmd:_unicefdata_codelists.yaml} —
the same stores Python and R read), never a hardcoded human label.
{cmd:names[]} appears only when at least one label differs from its code, and
the routing dimensions {cmd:REF_AREA}, {cmd:INDICATOR} and {cmd:TIME_PERIOD}
are excluded. For {cmd:CME_MRY0T4}: {cmd:SEX [F, M, _T]} and
{cmd:WEALTH_QUINTILE [Q1 ... Q5, _T]} with names
{cmd:[Lowest, Second, Middle, Fourth, Highest, Total]}. The same triple comes
back in {cmd:r(n_dims)}, {cmd:r(dim}{it:i}{cmd:)},
{cmd:r(dim}{it:i}{cmd:_codes)} and {cmd:r(dim}{it:i}{cmd:_names)}; the
{cmd:Disaggreg.} row of the {cmd:info()} card renders exactly these codes -
one source, one filtering rule and one (sorted) order in Stata, Python and R,
so {cmd:dims[]} cannot disagree between the three. A dimension carrying more
than 500 codes is a data universe rather than a codelist
({cmd:MNCH.DATA_SOURCE} has 2,878): its codes are omitted everywhere - never a
silent partial list - while {cmd:r(dim}{it:i}{cmd:_ncodes)} still reports the
true count.{p_end}
{phang2}Example: {cmd:unicefdata describe, indicator(CME_MRY0T4) saving(card.yaml) replace}{p_end}
{phang2}Example (JSON, from the extension): {cmd:unicefdata describe, indicator(CME_MRY0T4) saving(card.json) replace}{p_end}
{phang2}Example (explicit override): {cmd:unicefdata describe, indicator(CME_MRY0T4) saving(card.txt) format(json) replace}{p_end}
{phang2}Example: {cmd:unicefdata describe, indicator(CME_MRY0T4) saving(card.yaml) replace generated_at(2026-08-17T09:00:00)}{p_end}

{phang}
{bf:Two export paths — do not conflate them.} "Export" covers two different
artifacts, and they answer different questions:{p_end}
{phang2}{bf:A — what RDM says} ({cmd:unicefdata rdmrecord}). The record the
UNICEF Reference Data Manager {it:serves}, verbatim: every attribute, all
nested objects, unnormalised. {bf:Live} — it needs the network. This is the
audit/provenance artifact: diff it against upstream, or hand the raw record to
a partner.{p_end}
{phang2}{bf:B — what unicefData knows} ({cmd:unicefdata describe, saving()}).
The assembled indicator {it:card}: normalised, identical field names in Stata,
Python and R, paragraphs preserved, provenance block, vintage-stamped, and
{bf:offline}. This is the reproducible analysis artifact and the factsheet's
input.{p_end}

{bf:Raw RDM record.} {cmd:unicefdata rdmrecord, indicator(}{it:code}{cmd:)}
{cmd:saving(}{it:file}{cmd:)} downloads export path A:
{p_end}
{phang2}{opt sav:ing(filename)} destination (required). The encoding follows
the {bf:extension}: {cmd:.yaml}/{cmd:.yml} write YAML, anything else writes
JSON{p_end}
{phang2}{opt format(json|yaml)} overrides the extension; an unrecognised value
is an error, never a silent fallback{p_end}
{phang2}{opt replace} overwrite an existing file (the guard fires {it:before}
the download, so a refused write never costs a round trip){p_end}
{phang2}{opt from(source)} read the payload from this source instead of the RDM
URL — a local file (a record already downloaded, or one a proxy-blocked user
fetched by other means) or any URL {cmd:copy} accepts. No network when it is a
path{p_end}
{phang2}JSON is written {bf:byte-for-byte as the API served it} — nothing is
re-serialised, so the file is diffable against upstream. YAML is produced by
converting that JSON {bf:locally} (the API has no YAML representation), with
{bf:single-line scalars only}: a multi-line text becomes a double-quoted scalar
with {cmd:\n} escapes, never a block scalar, which is what this package's
line-oriented Mata YAML readers require.{p_end}
{phang2}The code route also resolves indicators that are {bf:unpublished} in
RDM, so reference-only codes such as {cmd:SP_QLTY_MNHC} can be exported too.{p_end}
{phang2}Returns {cmd:r(indicator)}, {cmd:r(url)}, {cmd:r(saving)},
{cmd:r(format)}, {cmd:r(rdm_id)} and {cmd:r(rdm_published)}.{p_end}
{phang2}Example: {cmd:unicefdata rdmrecord, indicator(CME_MRY0T4) saving(CME_MRY0T4.json) replace}{p_end}
{phang2}Example (YAML, from the extension): {cmd:unicefdata rdmrecord, indicator(CME_MRY0T4) saving(CME_MRY0T4.yaml) replace}{p_end}
{phang2}Python: {cmd:unicefdata.rdm_record(code, saving=...)}; R:
{cmd:unicefRdmRecord(code, file = ...)}.{p_end}

{bf:Card search.} {cmd:unicefdata search} queries the same card store offline
and prints a hit table (indicator code as a blue {cmd:info()} link, name, sector
and — when {opt text()} is given — the matched-field snippet):
{p_end}

{pstd}
{bf:Sector view.} {cmd:unicefdata, sectors} lists the level {bf:above} the
indicator — which sectors have indicators, and how many — with each sector name
a link into {cmd:unicefdata search, sector(}{it:name}{cmd:)}, so a count opens
the table it summarises. Rows are ordered by count, then alphabetically, so the
table does not reorder itself between runs. Returns {cmd:r(n_indicators)},
{cmd:r(n_sectors)}, {cmd:r(n_unsectored)} and {cmd:r(sectors)}.
{p_end}
{phang2}The {bf:(no sector)} row is the {bf:absence} of a sector, not one of
them, so it sorts last whatever its size — it is the second-largest row today.
It is deliberately {bf:not} linked: {opt sector()} is a substring match and a
supplied filter that normalises to nothing matches zero rows, so the package has
no spelling for "sector is empty". Those indicators remain reachable through
{opt text()}, {opt dataflow()} and the other filters.{p_end}

{pstd}
{bf:Navigating the table.} A {bf:Sector} cell is a link that {bf:swaps} the
{opt sector()} axis and carries every other filter with it, so filtering
narrows one step at a time. The {bf:Filters} line answers with two controls in
the other direction — {bf:[remove last filter]} drops the filter printed last
on that line, and {bf:[clear all]} returns to the unfiltered store (it appears
only when something would still be left after the undo). A sector that is
{bf:empty} is not linked: 186 of 738 indicators carry none, and a link with no
visible text cannot be clicked. An indicator code wider than its column takes
its own line so the Name column keeps a fixed position.
{p_end}
{phang2}The {bf:Filters} line and its controls are printed {bf:again below the
table}. A full page is 50 rows, so the header has scrolled away by the time you
reach the end — which is exactly where you decide the filter was wrong.{p_end}
{phang2}When {opt limit()} caps the result, that strip also carries
{bf:[show all} {it:N}{bf:]}, which keeps every filter and lifts only the cap.
The strip prints whenever there is a control to offer — including with {bf:no}
filters set, where the cap alone is reason enough — so a capped table is never
a dead end.{p_end}
{phang2}{opt text(string)} free text over code, name, definition, rationale,
concepts, computation method, limitations and tags{p_end}
{phang2}{opt type(string)} RBM indicator type: {cmd:Impact}, {cmd:Outcome},
{cmd:Output}, {cmd:Other} (exact, case-insensitive){p_end}
{phang2}{opt sdg(string)} SDG target {bf:prefix}, matched on a {bf:target
boundary}: the character after the prefix must be a {cmd:.} or the end of the
target. {cmd:sdg(3.2)} matches {cmd:3.2.1} and {cmd:3.2.2}; {cmd:sdg(3)}
matches every Goal-3 target; {cmd:sdg(1)} is Goal 1 and never reaches
{cmd:16.2.1}. A {opt sdg()} value that normalises to {bf:nothing} —
{cmd:sdg(.)} — matches {bf:nothing}, exactly like an unknown {opt flags()}
name: a supplied filter is never silently dropped{p_end}
{phang2}{opt flags(string)} one or more of {cmd:sdg sowc covid emergency
countdown2030 unicef_custodian} (with or without the {cmd:is_} prefix); flags
are OR-ed with each other. A {opt flags()} value that names {bf:no} known flag
matches {bf:nothing} — the filter is never dropped — and the unrecognised
names come back in {cmd:r(flags_unknown)} (so the report survives
{cmd:quietly}){p_end}
{phang2}{opt sector(string)}, {opt cust:odian(string)}, {opt tag(string)}
case-insensitive substring matches{p_end}
{phang2}{opt data:flow(string)} dataflow {bf:membership} — an exact,
case-insensitive match on a dataflow id, e.g. {cmd:dataflow(CME)} or
{cmd:dataflow(GLOBAL_DATAFLOW)}. An indicator belongs to {bf:every} dataflow
its SDMX codelist entry lists ({cmd:CME_MRY0T4} is in {cmd:CME} {it:and}
{cmd:GLOBAL_DATAFLOW}), so this is a set-membership test — deliberately not the
one organisational {it:category} label the package assigns a code. Whole ids
only: {cmd:dataflow(CME)} never matches {cmd:CME_DF_2021_WQ}. Same filter in
Python {cmd:search_indicators(dataflow=)} and R
{cmd:unicefSearch(dataflow=)}{p_end}
{phang2}{opt l:imit(#)} maximum hits shown and returned in {cmd:r(codes)}
(default {bf:20}; {cmd:limit(0)} means {bf:no cap}, the same as Python's
{cmd:limit=0}; {cmd:r(n)} always reports the total). The default is a
{bf:display} cap for a console table, not part of the cross-language contract:
Python's {cmd:search_indicators()} defaults to 50 because it returns a list to
a script, and R's {cmd:unicefSearch()} takes no {cmd:limit} at all. What
{bf:is} shared is the {cmd:limit(0)} = no-cap semantics. A capped result always
carries a {bf:[show all} {it:N}{bf:]} control, so the smaller default costs
nothing{p_end}
{phang2}Option abbreviations: only {opt cust:odian()}, {opt l:imit()},
{opt meta:path()} and {opt ver:bose} abbreviate — {opt text()}, {opt type()},
{opt sdg()}, {opt flags()}, {opt sector()} and {opt tag()} must be spelled in
full.{p_end}
{phang2}All filters {bf:AND-compose}, and all matching is case-insensitive.
A {bf:supplied} filter that normalises to {bf:nothing} matches {bf:zero} rows —
{cmd:sector("   ")}, {cmd:type("  ")}, {cmd:sdg(.)}, a {opt flags()} naming no
known flag: a filter is never silently dropped, and never degrades into
"substring of the empty string" (which returned every row carrying a non-empty
value in that field). Only an {it:absent} option is "no filter". The codes in
{cmd:r(codes)} carry the registry's {bf:own spelling} — the store has
mixed-case keys such as {cmd:TRGT_2030_PV_CHLD_AllPOP_NATPOVL} — so the three
languages agree on the result {it:strings}, not only on the rows.
{bf:Cross-language parity — what is identical:} the searched universe (the
shipped card store {cmd:_unicefdata_indicators.yaml}, byte-identical in the
three trees) and every filter semantic, so the {bf:set of matching codes} is
the same in Stata, Python {cmd:search_indicators()} and R
{cmd:unicefSearch()}. {bf:What is not:} presentation and returns — Stata
prints this SMCL table and sets {cmd:r()}, Python returns a DataFrame, R
returns a tibble — and result {it:order} (Stata and R: code; Python:
category then code). Stata sorts the matches by code before {opt limit()}
caps them, so {opt limit(#)} shows the first {it:#} codes.{p_end}
{phang2}{bf:SDG at three digit levels.} {opt sdg()} is a prefix, so the same
option addresses a goal, a target or a single indicator — and lettered targets
match at their own level:{p_end}
{phang2}  {cmd:sdg(3)}     goal level — every Goal-3 target{p_end}
{phang2}  {cmd:sdg(3.2)}   target level — {cmd:3.2.1} and {cmd:3.2.2}{p_end}
{phang2}  {cmd:sdg(3.2.1)} indicator level — that one target{p_end}
{phang2}  {cmd:sdg(2.2.2a)} a lettered target, at its own level ({cmd:sdg(2.2.2)}
is a {it:different} target and does not reach it){p_end}
{phang2}Example: {cmd:unicefdata search, text(stunting) flags(sowc)}{p_end}
{phang2}Example: {cmd:unicefdata search, type(Impact) sdg(3)}{p_end}
{phang2}Example: {cmd:unicefdata search, sdg(3.2)}{p_end}
{phang2}Example: {cmd:unicefdata search, sdg(3.2.1)}{p_end}
{phang2}Example: {cmd:unicefdata search, dataflow(CME)}{p_end}
{phang2}Example (AND-composed): {cmd:unicefdata search, dataflow(CME) sdg(3)}{p_end}
{phang2}The older {opt search(keyword)} {it:option} form is unchanged: it
searches indicator code, name and dataflow in the SDMX registry and supports
{opt dataflow()}, {opt byflow}, the tier switches and {opt clear}.{p_end}

{marker aggregates}{...}
{title:Country aggregates}
{p 40 20 2}(Go up to {it:{help unicefdata##sections:Sections Menu}}){p_end}

{pstd}
Which countries make up {cmd:UNICEF_LAC}? Which aggregates is Brazil part of?
{cmd:unicefdata aggregates} answers both {bf:offline}, from the shipped
{cmd:_unicefdata_country_aggregates.yaml} - a vintage-stamped extract of UNICEF
DAPM's Country-and-Region-Metadata ETL covering UNICEF reporting and programme
regions, World Bank income levels and regions, WHO regions, UNSD M49 regions and
the SIDS / LDC / LLDC lists, UNFPA and African Union regions, and more
(aggregates from 11 agencies in the 2026-10 vintage). The same store drives
{opt addmeta()} and the {cmd:geo_type} classification, and the same functions
exist in Python ({cmd:list_aggregates()}, {cmd:country_aggregates()},
{cmd:aggregate_members()}) and R ({cmd:unicefListAggregates()},
{cmd:unicefCountryAggregates()}, {cmd:unicefAggregateMembers()}).
{p_end}

{phang}
{cmd:unicefdata aggregates, list} [{opt agency(string)} {opt type(string)}]
lists the aggregates: code, agency, type, member count and display label.
Hierarchy roots carrying no information ({cmd:UNICEF_REPORTING_REGIONS},
{cmd:UNICEF_PROGRAMME_REGIONS}) are not listed; nested aggregates report their
containing aggregate in {cmd:parent} (e.g. {cmd:UNICEF_ESA} inside
{cmd:UNICEF_SSA}). Stores {cmd:r(n)} and {cmd:r(codes)}.{p_end}

{phang}
{cmd:unicefdata aggregates, members(}{it:code}{cmd:)} prints the member ISO3
codes of one aggregate and stores {cmd:r(n_members)}, {cmd:r(members)},
{cmd:r(code)}, {cmd:r(name)}, {cmd:r(label)}, {cmd:r(agency)}, {cmd:r(type)},
{cmd:r(type_name)} and {cmd:r(parent)}. Codes are case-insensitive; an unknown
code errors with r(111).{p_end}

{phang}
{cmd:unicefdata aggregates, country(}{it:ISO3}{cmd:)} [{opt agency(string)}
{opt type(string)}] prints every aggregate the country belongs to and stores
{cmd:r(n)}, {cmd:r(iso3)}, {cmd:r(country)} and {cmd:r(memberships)}.{p_end}

{phang}
{opt clear} replaces the data in memory with the result instead of displaying
it - {cmd:list}: one row per aggregate ({cmd:code agency type type_name name
label parent n_members}); {cmd:country()}: one row per membership ({cmd:iso3
country agency type type_name code name label parent}); {cmd:members()}: one
row per member ({cmd:iso3 country code label}). These are the columns the
Python and R functions return.{p_end}

{phang}
{opt metapath(path)} reads the store from a directory other than the
installed one; {opt verbose} prints the file used.{p_end}

{phang2}Example: {stata unicefdata aggregates, members(UNICEF_LAC)}{p_end}
{phang2}Example: {stata unicefdata aggregates, country(BRA)}{p_end}
{phang2}Example: {stata unicefdata aggregates, list agency(UNICEF) type(UNICEF_REP_REG_GLOBAL)}{p_end}
{phang2}Example (dataset): {stata unicefdata aggregates, country(BRA) clear}{p_end}
{phang2}Example (regional aggregate values are published by the warehouse; the
codes are valid in {opt countries()}): {stata unicefdata, indicator(CME_MRY0T4) countries(UNICEF_SSA UNICEF_WCA BRA) year(2023) clear}{p_end}

{pstd}
The store is refreshed by the weekly metadata sync (Python
{cmd:python -m unicefdata.crm_client}) and mirrored into the Stata, R and Python
trees byte-identically; its {cmd:_metadata} block records the source (the ETL's
weekly database artifact or its Solr index) and the upstream run it came from.
It tracks the ETL's classification {it:going forward}; it cannot answer
"which income group was Brazil in for FY2015". Vintage snapshots remain the
reproducibility mechanism.
{p_end}

{phang}
{bf:Default RDM enrichment.} After every successful fetch, RDM reference
metadata is attached {bf:by default} for each queried indicator that has RDM
enrichment: (a) an RDM block is displayed per explicitly listed indicator
(header, definition truncated to about 160 characters, sector taxonomy, SDG
target when present, custodian and data sources when present, the four
long-form sections — Why it matters, Concepts, Computation method,
Limitations — and a tip pointing at {cmd:unicefdata describe}), and (b)
dataset characteristics are set per indicator (following the same
{help char} mechanism as the default provenance chars):
{p_end}
{phang2}{cmd:_dta[rdm_definition_}{it:code}{cmd:]} - indicator definition{p_end}
{phang2}{cmd:_dta[rdm_sector_}{it:code}{cmd:]} - DAIU technical sector{p_end}
{phang2}{cmd:_dta[rdm_domain_}{it:code}{cmd:]} - DAIU domain within the sector{p_end}
{phang2}{cmd:_dta[rdm_custodian_}{it:code}{cmd:]} - custodian organization{p_end}
{phang2}{cmd:_dta[rdm_sources_}{it:code}{cmd:]} - data sources (semicolon-separated).
Note the naming: {cmd:rdm_sources_*} stores the {cmd:data_sources} field of the
enrichment schema (the shorter char name keeps long indicator codes within
Stata's 32-character char-name limit).{p_end}
{phang2}{cmd:_dta[rdm_sdg_target_}{it:code}{cmd:]} - SDG target (e.g. {cmd:3.2.1}) when RDM provides one{p_end}
{phang2}{cmd:_dta[rdm_flags_}{it:code}{cmd:]} - space-separated list of the
{bf:true} classification flags among {cmd:sdg sowc covid emergency
countdown2030 unicef_custodian}; the characteristic is omitted when none are
true{p_end}
{phang2}{cmd:_dta[rdm_rationale_}{it:code}{cmd:]},
{cmd:_dta[rdm_concepts_}{it:code}{cmd:]},
{cmd:_dta[rdm_method_}{it:code}{cmd:]},
{cmd:_dta[rdm_limitations_}{it:code}{cmd:]} - the full long-form texts
(rationale, concepts, computation method, limitations) with {bf:real newlines}
preserved; paragraphs are separated by blank lines. Set only when the
long-form details file is available locally.{p_end}
{pstd}
{bf:Display tiering.} The long-form sections show their {bf:first paragraph}
by default; when a section has more paragraphs the header is annotated
{cmd:(paragraph 1 of }{it:N}{cmd: — fullmetadata for all)} in the post-fetch
block, and with the shorter {cmd:(paragraph 1 of }{it:N}{cmd:)} at a fixed
column on the {cmd:info()} card, where {opt full:metadata} is a clickable link in the
{bf:Indicator details} header instead. The
{opt full:metadata} option prints all paragraphs (in the post-fetch block and
the {cmd:info()} card); {cmd:unicefdata describe} always prints all paragraphs
with blank lines between them. The full text is always stored in the
characteristics regardless of the display tier.
{p_end}
{pstd}
Indicators without RDM enrichment are skipped silently — never an error, and
a requested indicator that failed or was skipped (not present in the fetched
data) produces neither characteristics nor a display block.
Bulk downloads ({cmd:indicator(all)} or {cmd:dataflow()} without
{cmd:indicator()}) skip the display block to avoid flooding output but still
set the characteristics for every fetched indicator with enrichment.
Characteristic names are capped at Stata's 32-character limit: {cmd:-} in a
code is mapped to {cmd:_}, and codes longer than 17 characters are shortened
deterministically to their first 11 characters plus {cmd:_} plus a zero-padded
5-digit hash tag of the sanitized code (Mata {cmd:hash1()}; collision-free
across the registry). The {cmd:rdm_limitations_} prefix is one character
longer, so its suffix is capped at 16 characters (first 10 characters plus
{cmd:_} plus the same hash tag). Use {cmd:char list _dta[]} to see the exact
names.
{p_end}
{phang}
{opt nordmmeta} suppresses {bf:both} the RDM display block and the
{cmd:rdm_*} characteristics. {opt nochar} suppresses the characteristics only
(the display block still prints). {opt nometadata} suppresses the display
block only (the characteristics are still set).
{p_end}
{phang2}Example (default, RDM metadata on): {cmd:unicefdata, indicator(CME_MRY0T4) countries(BRA) clear}{p_end}
{phang2}All paragraphs: {cmd:unicefdata, indicator(CME_MRY0T4) countries(BRA) fullmetadata clear}{p_end}
{phang2}Inspect: {cmd:char list _dta[]}{p_end}
{phang2}Opt out: {cmd:unicefdata, indicator(CME_MRY0T4) countries(BRA) nordmmeta clear}{p_end}

{pstd}
{bf:The info() card.} {cmd:unicefdata, info(}{it:code}{cmd:)} prints {bf:one
merged card} (registry and RDM metadata in a single layout — one identity,
one definition):
{p_end}

{space 4}{hline 66}
{space 5}CME_MRY0T4 — Under-five mortality rate{space 15}SDG 3.2.1
{space 4}{hline 66}
{space 5}Definition   Probability of dying between birth and exactly 5
{space 18}years of age, expressed per 1,000 live births
{space 5}Sector       Child mortality · Type: Impact · Source: UN IGME
{space 5}Flags        SDG x   SOWC -   COVID -   Emergency -
{space 5}Dataflow     CME, GLOBAL_DATAFLOW
{space 5}Disaggreg.   SEX (F M _T) · WEALTH_QUINTILE (Q1 Q2 Q3 Q4 Q5 _T)
{space 5}Related (26) SP_NUM_CEF · MNCH_ANC4 · MNCH_SAB · MNCH_PNCNB · +22 more
{space 5}Links        methodology & limitations · RDM record · API query
{space 4}{hline 66}
{space 5}Indicator details{space 22}full text: fullmetadata
{space 4}{hline 66}
{space 5}Why it matters
{space 18}<rationale, first paragraph>
{space 5}Computation method{space 12}(paragraph 1 of 5)
{space 18}<first paragraph>
{space 4}{hline 66}
{space 5}Fetch: unicefdata, indicator(CME_MRY0T4) clear
{space 4}{hline 66}

{pstd}
{bf:One click fetches everything.} The card's {cmd:Fetch:} line — and every
indicator code in the {opt search} hit table — is a live link that runs
{cmd:unicefdata, indicator(}{it:CODE}{cmd:) clear}. Omitting {opt countries()}
is the documented "all countries" form, so clicking pulls the whole database
for that indicator; the link never hardcodes a country subset. To restrict the
pull, add the option yourself:
{p_end}
{phang2}All countries (what the link runs): {cmd:unicefdata, indicator(CME_MRY0T4) clear}{p_end}
{phang2}Example — to restrict: {cmd:unicefdata, indicator(CME_MRY0T4) countries(AFG BGD) clear}{p_end}

{pstd}
{bf:One gutter, one width.} Labels start in column 2 and {bf:every} value and
narrative body starts in column 15, so the card has a single left edge; the
rules are drawn with a bare {cmd:{c -(}hline{c )-}}, which spans
{cmd:c(linesize)}, so the box always matches the width its text wraps at (try
{cmd:set linesize 79} and {cmd:set linesize 160} — both render cleanly). The
{bf:quick facts are complete before the narrative}: Definition, Sector, Flags,
Dataflow, Disaggreg., Related and Links come first, and the long-form text
follows in its own {bf:Indicator details} section. An indicator with no
long-form record simply ends after the facts rule — no empty section.
{p_end}
{pstd}
The SDG target is right-aligned on the header line and a {bf:long name wraps}
into the gutter rather than being truncated; the Flags line uses
ASCII {cmd:x}/{cmd:-} glyphs and adds {cmd:Countdown2030 x} /
{cmd:Custodian x} when those flags are true; related codes are blue
{cmd:info()} links separated by {cmd:·}, {bf:deduped} (the RDM API repeats
some entries), with {cmd:+}{it:K}{cmd: more} linking to
{cmd:unicefdata describe} (which lists all of them); the Links line offers
the {cmd:describe} link plus {cmd:{it:browse}} links to the online RDM record
and the SDMX API query (no long URLs are printed). {opt full:metadata} is a
{bf:clickable link} in the Indicator details header, shown once for the whole
section; the per-section annotation shrinks to {cmd:(paragraph 1 of }{it:N}{cmd:)},
starts in {bf:column 32} - a fixed column, so successive annotations line up,
the same column the Python and R cards use - and appears only when
{it:N} > 1. The
{bf:URN} is printed
{bf:only under} {opt verbose} (it caused the worst mid-word wraps), and the
full per-dimension Values/Codes disaggregation breakdown also moved under
{opt verbose}. A fetch with {opt verbose} prints the fuller RDM block per
explicitly listed indicator (sector, type, SDG, classification flags, and
linkified related indicators) instead of the default compact block. All RDM
content is silently omitted for indicators without RDM enrichment, and all of
it is suppressed by {opt nordmmeta}.
{p_end}

{pstd}
{bf:Sync preservation:} the Stata metadata sync ({cmd:unicefdata_sync} /
{cmd:unicefdata, sync}) now {bf:preserves the RDM enrichment keys} when it
regenerates {cmd:_unicefdata_indicators.yaml}: the existing file's rdm-schema
keys are re-merged into the regenerated blocks (see
{cmd:_unicef_rdm_preserve}). The RDM fields themselves are still refreshed by
the Python metadata sync: {cmd:python -m unicefdata.run_sync}.
{p_end}

{dlgtab:Tier Filters (v1.8.x)}

{pstd}
{bf:info() never dead-ends.} A code known to {it:either} upstream source gets a
card, and the card says in plain words which half is missing:{p_end}
{phang2}• in the registry, {bf:no RDM record} (about 25% of the registry, e.g.
the {cmd:COD_*} cause-of-death series) — the SDMX card, plus "No RDM reference
metadata for this indicator"{p_end}
{phang2}• {bf:in RDM only}, no SDMX data (the {cmd:SP_*} Strategic-Plan codes,
unpublished in RDM) — what RDM knows, plus "No SDMX data available for this
indicator — reference metadata only", and {it:no} Fetch link, because there is
nothing to fetch{p_end}
{phang2}• in {bf:neither} — {cmd:r(111)} with the search hint, as before{p_end}
{phang2}The middle case is why every related-indicator link the card and
{cmd:describe} render now resolves: those codes reach neither the SDMX codelist
nor the RDM sync's fetched set, so clicking one used to give {cmd:r(111)}. They
ship in {cmd:_unicefdata_rdm_reference_only.yaml}, flagged {cmd:has_sdmx:
false}; {cmd:unicefdata search} keeps the registry as its universe, so they are
excluded from search results by default.{p_end}

{bf:Default behavior:} Discovery commands (such as {opt search} and {opt indicators})
only include {bf:Tier 1} indicators by default — those verified and downloadable.
Higher tiers require explicit opt-in.
{p_end}

{pstd}
{bf:Measured behaviour.} Tier is assigned solely on whether an indicator has a
dataflow mapping, so {bf:Tier 2 and "orphan" are the same set}. The search applies
a tier filter and a filter on indicators with no dataflow to that one fact, so
{opt showtier2}, {opt showtier3} and {opt showall} relax both. On {cmd:search(a)}
with the shipped metadata: default 499, {opt showtier2} 810, {opt showtier3} 810,
{opt showall} 810, {opt showorphans} 499.
{p_end}

{phang}
{opt showtier2} includes {bf:Tier 2} indicators (in the codelist, no dataflow
mapping). Before version 3.1.0 it returned the default set: the filter on
indicators with no dataflow removed exactly the rows the tier filter had just
admitted.
{p_end}

{phang}
{opt showtier3} also includes {bf:Tier 3} indicators (in a dataflow but NOT in the
codelist). {bf:No such indicator exists}: the metadata generator hardcodes
has_metadata=True before classifying, so the tier-3 branch is unreachable and the
shipped file carries 0 of them. A populated tier 3 shipped once (280 records,
January 2026) and was removed. So {opt showtier3} returns the same rows as
{opt showtier2}.
{p_end}

{phang}
{opt showall} includes every tier and orphan indicators.
{p_end}

{phang}
{opt showorphans} is intended to display orphan indicators (no current dataflow
mapping). Because those are exactly the Tier 2 set, the default tier filter removes
them again and this returns the default set. Use {opt showtier2} or {opt showall}.
{p_end}

{phang}
{opt showlegacy} is an alias for {opt showtier3}.
{p_end}

{pstd}
{it:Warnings:} When non-default tiers are shown, {cmd:unicefdata} emits a note
indicating the tier and subcategory (if available) to highlight provenance and risk.
{p_end}

{phang}
{opt indicators(string)} lists all indicators available in a specific dataflow.
For example, {cmd:unicefdata, indicators(CME)} shows all child mortality indicators.
{p_end}

{phang}
{opt info(string)} displays one merged metadata card for a specific indicator
(see {it:The info() card} under {it:RDM Reference Metadata} above for the
layout): a header with the right-aligned SDG target, a complete facts block
(definition, sector/type/source, classification flags, dataflow, a one-line
disaggregations summary, linkified related indicators, a Links line), and then
an {bf:Indicator details} section carrying the tiered long-form text.
This uses the dataflow schema files in {cmd:_dataflows/} to determine which
filter options are valid for each indicator.
{p_end}

{pstd}
The {opt info()} output includes:
{p_end}
{phang2}• Indicator code and name — the name {bf:wraps} into the gutter if it is long — plus the definition (RDM full text when available){p_end}
{phang2}• Sector taxonomy, indicator type, source, and dataflow mappings{p_end}
{phang2}• One-line disaggregations summary ({cmd:DIM (codes)} items){p_end}
{phang2}• Related indicators as clickable, deduped {cmd:info()} links{p_end}
{phang2}• Links line: {cmd:describe} · RDM record ({it:browse}) · API query ({it:browse}){p_end}
{phang2}• {bf:Indicator details}: Why it matters, Concepts, Computation method, Limitations — first paragraph by default, all of them via the clickable {opt fullmetadata} link in the section header. Omitted entirely for an indicator with no long-form record{p_end}
{phang2}• With {opt verbose}: the URN (demoted from the default card) and the full per-dimension Values/Codes disaggregation breakdown{p_end}
{phang2}• Everything on one gutter (labels column 2, values column 15) and every rule spanning {cmd:c(linesize)}, so the card renders cleanly at any window width{p_end}

{dlgtab:Output Options}

{pstd}
{bf:Output Format - Sparse vs Full Schema}
{p_end}

{phang}
By default, {cmd:unicefdata} drops columns that are entirely empty or missing (sparse mode). 
This reduces clutter and returns only columns with actual data. The number of columns 
varies by indicator based on available disaggregations.
{p_end}

{phang}
{opt nosparse} stops empty columns being dropped. This is useful for:
{p_end}
{phang2}• Cross-platform consistency: Ensures identical column structure across Python, R, Stata{p_end}
{phang2}• Appending datasets: All indicators have the same columns for {cmd:append}{p_end}
{phang2}• Programmatic access: Predictable column names without checking existence{p_end}

{pstd}
{bf:Which options give which columns.} The default is deliberately {it:light} -
only columns that actually carry data - which mirrors what the Python and R
packages return. {opt nosparse} and {opt metadata(full)} control different
things and are usually wanted together. Measured on
{cmd:unicefdata, indicator(CME_MRY0T4) countries(BRA) year(2020)}; exact counts
vary by indicator, because sparse mode drops whatever that indicator leaves
empty:
{p_end}

{p2colset 8 44 46 2}
{p2col :{cmd:(no options)}}14 columns - populated only (the default){p_end}
{p2col :{cmd:metadata(full)}}14 - adds label columns only where they have data{p_end}
{p2col :{cmd:nosparse}}16 - keeps standard columns that exist but are empty{p_end}
{p2col :{cmd:metadata(full) nosparse}}23 - the FULL rectangular schema{p_end}
{p2colreset}

{pstd}
So to get every standard column - including
{cmd:unit_name}, {cmd:age}, {cmd:residence}, {cmd:maternal_edu_lvl},
{cmd:obs_status_name}, {cmd:ref_period} and {cmd:country_notes} - present even
when empty, ask for both:
{p_end}

{phang2}{cmd:. unicefdata, indicator(CME_MRY0T4) countries(BRA) metadata(full) nosparse clear}{p_end}

{pstd}
{opt nosparse} on its own does {it:not} produce the full schema: it keeps empty
standard columns but does not add the label columns that {opt metadata(full)}
supplies.
{p_end}

{pstd}
Standard column schema (present in full with {opt metadata(full)} {opt nosparse}):
{p_end}

{phang2}{cmd:indicator}, {cmd:indicator_name}, {cmd:iso3}, {cmd:country}, {cmd:geo_type}, {cmd:period}, {cmd:value}, {cmd:unit}, {cmd:unit_name},{p_end}
{phang2}{cmd:sex}, {cmd:sex_name}, {cmd:age}, {cmd:wealth_quintile}, {cmd:wealth_quintile_name}, {cmd:residence},{p_end}
{phang2}{cmd:maternal_edu_lvl}, {cmd:lower_bound}, {cmd:upper_bound}, {cmd:obs_status}, {cmd:obs_status_name}, {cmd:data_source}, {cmd:ref_period}, {cmd:country_notes}{p_end}

{pstd}
{cmd:indicator_name} is filled by default from the shipped indicator metadata
({cmd:_unicefdata_indicators.yaml}, no request), as in Python and R. A code
that file does not name keeps its value. Not with {opt raw}; the wide layouts
do not carry it.
{p_end}

{pstd}
Use {opt simplify} to keep only essential columns ({cmd:iso3}, {cmd:country}, {cmd:indicator}, 
{cmd:period}, {cmd:value}, {cmd:lower_bound}, {cmd:upper_bound}).
{p_end}

{pstd}
{bf:Understanding Output Formats:}
{p_end}

{pstd}
{cmd:unicefdata} offers four output formats for different analytical needs. The default 
is {cmd:long}, which is the most flexible. The three wide formats ({cmd:wide},
{cmd:wide_indicators}, {cmd:wide_dimensions()}) reshape data for specific
cross-tabulation or pivot scenarios.
{p_end}

{dlgtab:Output Formats}

{marker consistency}{...}
{title:Cross-Platform}
{p 40 20 2}(Go up to {it:{help unicefdata##sections:Sections Menu}}){p_end}

{pstd}
{bf:Default parity across Stata, R, and Python:}
{p_end}

{phang2}• {bf:Codes-only schema:} All implementations default to returning codes-only
columns (no duplicate label-expansion columns). Stata uses {cmd:labels=id}
in API requests; R and Python align with the same default.
{p_end}

{phang2}• {bf:Lowercase naming:} Standardized lowercase variable names are used in all
clients (e.g., {cmd:indicator}, {cmd:period}, {cmd:value}). Indicator-specific
dimension code columns are preserved as codes.
{p_end}

{phang2}• {bf:Sparse vs. full schema:} For consistent column counts across platforms,
use Stata's default sparse mode or {opt nosparse} to keep the full standard schema.
R/Python defaults similarly avoid empty columns.
{p_end}

{pstd}
This cross-platform behavior improves reproducibility and validation consistency.
The number of columns varies by indicator based on available disaggregations:
{p_end}

{phang2}• CME_MRY0T4 (under-5 mortality): ~18-20 columns (no age/residence/maternal education data){p_end}
{phang2}• NT_ANT_HAZ_NE2 (stunting): ~23 columns (includes wealth quintile data){p_end}
{opt long} keeps data in long format (one observation per country-year-indicator).
This is the default format from the SDMX API and the most flexible for data analysis.
All disaggregation variables (sex, age, wealth, residence, matedu) are present as 
separate columns. Use this format when you need maximum flexibility.
{p_end}

{phang}
{opt wide} reshapes data to wide format with years as columns, using {cmd:yr} prefix.
The data are fetched in long format and reshaped by Stata, with the rules of the R and
Python packages (see {help unicefdata##wide_rules:the wide formats}).
Result structure:
{p_end}
{phang2}Rows: iso3 x country x geo_type, then indicator when several are requested, each
disaggregation with more than one value in the result, and data_source where two
sources give one cell{p_end}
{phang2}Columns: yr2018, yr2019, yr2020, yr2021, etc. (years with "yr" prefix); a monthly
period is yr2015_917 (2015 + 11/12, three decimals, the point an underscore){p_end}
{phang2}Use case: Time-series analysis, trend visualization{p_end}
{phang2}{bf:Note:} Cannot combine with {cmd:wide_indicators} or {cmd:wide_dimensions()}{p_end}

{phang}
{opt wide_dimensions(dims)} reshapes data so that the values of the named dimension(s)
become columns: any disaggregation dimension of the result (sex, age, wealth,
residence, maternal_edu, education_level, disability, ...), by its option name or
its column name. SDMX attributes (obs_status, unit_measure, ...) and data_source
cannot be pivoted.
{p_end}
{phang2}Result structure:{p_end}
{phang2}Rows: iso3 x country x geo_type x period x indicator, and every disaggregation
present that is not pivoted, so that no observations are merged{p_end}
{phang2}Columns: value_<code> for one dimension (value_F, value_M, value__T for sex); the
codes joined by _ for several (F_Q1, F_Q5, M_Q1, ... for sex and wealth){p_end}
{phang2}Use case: Compare disaggregations side-by-side, wealth gap analysis, gender parity analysis{p_end}
{phang2}Each column is labelled with its code(s); a character a Stata name cannot hold
becomes _ ({help strtoname()}).{p_end}

{phang}
{opt wide_attributes} is a deprecated alias: {cmd:wide_attributes(sex)} is
{cmd:wide_dimensions(sex)}, and bare {cmd:wide_attributes} pivots every dimension with
more than one value in the result (an error if there is none). Until 3.1.0 its
columns were named <indicator>_<code>.
{p_end}

{phang}
{opt wide_indicators} {it:(v1.3.0; enhanced v1.5.2)} reshapes data so that different indicators 
become separate columns. Use this for cross-indicator analysis.
{p_end}
{phang2}Result structure:{p_end}
{phang2}Rows: iso3 x country x geo_type x period, each disaggregation with more than one
value in the result, and data_source where two sources give one cell{p_end}
{phang2}Columns: CME_MRY0T4, IM_DTP3, NT_ANT_HAZ_NE2, etc. (indicators as columns), each
labelled with its code{p_end}
{phang2}With one indicator it pivots too: one column for it (until 3.1.0, error 198).{p_end}
{phang2}A requested indicator with no observations has an empty numeric column (v1.5.2),
so that a script naming it does not fail.{p_end}
{phang2}Use case: Compare multiple indicators side-by-side, correlation analysis, reliable batch processing{p_end}

{phang}
{opt attributes(string)} {it:(v1.5.1)} specifies which disaggregation attribute values 
to keep when using {cmd:wide_dimensions()} or {cmd:wide_indicators}. This allows flexible 
filtering of rows before reshaping. It is deprecated: the selection options ({opt sex()},
{opt wealth()}, ...) say which values are kept, in every format.
{p_end}

{pstd}
{bf:Key Facts About attributes():}
{p_end}
{phang2}• Works with: {cmd:wide_dimensions()} (or its alias {cmd:wide_attributes}) and {cmd:wide_indicators} (not with {cmd:long} or {cmd:wide}){p_end}
{phang2}• {bf:Constraint:} Using {cmd:attributes()} without {cmd:wide_dimensions()} or {cmd:wide_indicators} raises {err:error 198}.{p_end}
{phang2}• Syntax: codes separated by spaces, {cmd:+} or commas, in any case; the leading underscore is optional ({cmd:_Q1} = {cmd:Q1}){p_end}
{phang2}• Default ({cmd:attributes()} empty): no further filtering - the rows the selection options selected, the defaults applied to the dimensions not selected, as in {cmd:long}{p_end}
{phang2}• Special keyword: {cmd:ALL} - keep all attribute combinations{p_end}
{phang2}• Filtering applied: BEFORE reshape operations, not after{p_end}

{pstd}
{bf:Important Constraint:} {cmd:wide}, {cmd:wide_indicators} and {cmd:wide_dimensions()}
{bf:cannot} be used together: each is one layout. Attempting two results in ERROR 198,
before anything is downloaded.
{p_end}

{pstd}
{bf:Common Patterns:}

{phang2}{bf:Pattern 1:} Time-series analysis
{p_end}
{phang3}{cmd:wide} option x years as columns for trend visualization{p_end}

{phang2}{bf:Pattern 2:} Equity gap analysis (wealth, gender, geography)
{p_end}
{phang3}{cmd:wealth(_T Q1 Q5) wide_dimensions(wealth)} - compare richest vs poorest{p_end}
{phang3}{cmd:sex(ALL) wide_dimensions(sex)} - compare gender disparities{p_end}

{phang2}{bf:Pattern 3:} Cross-indicator comparison
{p_end}
{phang3}{cmd:wide_indicators} - multiple indicators as columns for one period{p_end}

{phang2}{bf:Pattern 4:} Full disaggregation matrix
{p_end}
{phang3}{cmd:sex(ALL) wealth(ALL) wide_indicators} - all sex/wealth combinations, each an id column{p_end}

{pstd}
{bf:Supported Attribute Codes:}

{phang2}{bf:Sex (_T, _M, _F):}
{p_end}
{phang3}{cmd:_T} = Total (both sexes){p_end}
{phang3}{cmd:_M} = Male{p_end}
{phang3}{cmd:_F} = Female{p_end}

{phang2}{bf:Wealth Quintiles (_T, _Q1, _Q2, _Q3, _Q4, _Q5):}
{p_end}
{phang3}{cmd:_T} = Total{p_end}
{phang3}{cmd:_Q1} = Poorest quintile{p_end}
{phang3}{cmd:_Q2} = Second quintile{p_end}
{phang3}{cmd:_Q3} = Middle quintile{p_end}
{phang3}{cmd:_Q4} = Fourth quintile{p_end}
{phang3}{cmd:_Q5} = Richest quintile{p_end}

{phang2}{bf:Residence (_T, U, R):}
{p_end}
{phang3}{cmd:_T} = Total (or {cmd:TOTAL}){p_end}
{phang3}{cmd:U} = Urban (or {cmd:URBAN}){p_end}
{phang3}{cmd:R} = Rural (or {cmd:RURAL}){p_end}

{phang2}{bf:Age (varies by indicator):}
{p_end}
{phang3}{cmd:_T} = Total{p_end}
{phang3}{cmd:_0} through {cmd:_18} = Age-specific codes (varies by indicator){p_end}

{phang2}{bf:Maternal Education (_T, _NoEd, _Prim, _Sec, _High):}
{p_end}
{phang3}{cmd:_T} = Total{p_end}
{phang3}{cmd:_NoEd} = No education{p_end}
{phang3}{cmd:_Prim} = Primary education{p_end}
{phang3}{cmd:_Sec} = Secondary education{p_end}
{phang3}{cmd:_High} = Higher education{p_end}

{phang2}{bf:Special Keyword:}
{p_end}
{phang3}{cmd:ALL} = Keep all attribute combinations (no filtering){p_end}

{pstd}
{bf:attributes() Examples:}

{phang2}{cmd:attributes(_T _M _F)} - Keep total, male, and female; drop other sex categories{p_end}
{phang2}{cmd:attributes(_Q1 _Q2 _Q3 _Q4 _Q5)} - Keep all quintiles; drop total{p_end}
{phang2}{cmd:attributes(_T _Q1 _Q2 _Q3 _Q4 _Q5)} - Keep total and all quintiles{p_end}
{phang2}{cmd:attributes(_U _R)} - Keep urban and rural only; drop total{p_end}
{phang2}{cmd:attributes(ALL)} - No filtering; keep all disaggregation combinations{p_end}

{pstd}
{bf:Important Notes:}

{phang2}1. {cmd:attributes()} filtering is applied {bf:before} reshape, not after.{p_end}
{phang2}2. Codes the data do not carry are named in a note, with the values that are served.{p_end}
{phang2}3. If no row matches, 0 observations remain, with a message - not the unfiltered data.{p_end}
{phang2}4. Case-insensitive: {cmd:attributes(_T)} = {cmd:attributes(_t)}.{p_end}
{phang2}5. For {cmd:wide_indicators}, default ({cmd:attributes()} empty) = the rows the selection options selected; an explicit {cmd:sex(ALL)} is kept (until 3.1.0 it was filtered to {cmd:_T}).{p_end}
{phang2}6. For {cmd:wide_dimensions()}, default ({cmd:attributes()} empty) = the rows the selection options selected.{p_end}
{phang2}7. {cmd:attributes()} filters the rows already selected: without {cmd:wealth()}, wealth is at its total, so {cmd:attributes(_Q1 _Q5)} needs {cmd:wealth(ALL)} (or {cmd:wealth(Q1 Q5)}) as well.{p_end}
{phang2}8. R and Python have no {cmd:attributes()}: the selection options do the same job there, and here.
{cmd:wealth(_T Q1 Q5)} keeps the same rows as {cmd:wealth(ALL) attributes(_T _Q1 _Q5)}; in Python
{cmd:wealth=["_T","Q1","Q5"]}, in R {cmd:wealth = c("_T","Q1","Q5")}, then pivot the result.{p_end}

{phang}
{opt addmeta(string)} {it:(v1.3.0)} adds metadata columns to the output.
Country-level columns are data-driven from the shipped country-aggregates
store ({cmd:_unicefdata_country_aggregates.yaml}, UNICEF DAPM's
Country-and-Region-Metadata ETL; see {help unicefdata##aggregates:Aggregates}),
so the same ISO3 gets the same label in Stata, R and Python. Aggregate rows
(non-ISO3 codes such as {cmd:UNICEF_SSA}) are left empty. Available keys:
{p_end}
{phang2}{cmd:region} - UNICEF reporting region at its top level: East Asia and
Pacific, Europe and Central Asia, Latin America and Caribbean, Middle East and
North Africa, North America, South Asia, Sub-Saharan Africa (alias
{cmd:reporting_region}). Unmatched countries read {cmd:Unknown}.{p_end}
{phang2}{cmd:programme_region} - UNICEF programme region / regional office
(EAPRO, ECARO, ESARO, LACRO, MENARO, ROSA, WCARO){p_end}
{phang2}{cmd:income_group} - World Bank income level, current classification
(High income, Upper middle income, Lower middle income, Low income){p_end}
{phang2}{cmd:continent} - six continents recomposed from the UNSD M49 regions
(Northern America + Central America + Caribbean = North America){p_end}
{phang2}{cmd:wb_region} - World Bank region; {cmd:who_region} - WHO region{p_end}
{phang2}{cmd:sids}, {cmd:ldc}, {cmd:lldc} - 0/1 flags for the UNSD lists of
Small Island Developing States, Least Developed Countries and Land Locked
Developing Countries (missing on aggregate rows){p_end}
{phang2}Every classification key also adds a companion {cmd:_code} column holding
the aggregate code behind the label: {cmd:region} brings {cmd:region_code}
({cmd:UNICEF_SSA}, {cmd:UNICEF_LAC}, ...), {cmd:programme_region} brings
{cmd:programme_region_code} ({cmd:UNICEF_ESARO}, ...), {cmd:income_group} brings
{cmd:income_group_code} ({cmd:WB_LMI}, ...), {cmd:wb_region} and {cmd:who_region}
bring {cmd:wb_region_code} and {cmd:who_region_code}. {cmd:continent} is recomposed
from several M49 regions and has no single code; the flags are 0/1 already.{p_end}
{phang2}Example: {cmd:addmeta(region income_group)}{p_end}
{phang2}Example: {cmd:addmeta(programme_region sids)}{p_end}
{phang2}When the store is unavailable, {cmd:region}, {cmd:income_group} and
{cmd:continent} fall back to the tables embedded in the package; the other
keys are then created empty.{p_end}

{phang}
{opt dropna} drops observations with missing values. Aligned with R/Python {cmd:dropna} parameter.
Applied before {opt mrv()}, as in Python and R: {cmd:mrv(2) dropna} returns the
two most recent values (#479).

{phang}
{opt simplify} keeps only essential columns: {cmd:iso3}, {cmd:country}, {cmd:indicator}, 
{cmd:period}, {cmd:value}, {cmd:lb}, {cmd:ub}. Aligned with R/Python {cmd:simplify} parameter.

{phang}
{opt latest} keeps only the most recent non-missing value of each series: a
country, an indicator and its values of every dimension present (sex, age,
wealth, residence, maternal education, education level, disability, ethnic
group, and the dataflow's own, such as {cmd:sub_domain}), the same series as
{opt circa}. So {cmd:sex(ALL) latest} returns the latest value for each sex, and
{cmd:disability(ALL) latest} for each disability group. The year may differ by
series. {cmd:data_source} is not part of a series: it says where a number
comes from. Two sources in the latest year are both kept, with the
{cmd:no_total_served} note: choose one after the download. An observation
with no period is never taken. Not with {opt mrv()}: the two together are
{err:error 198}, in all three languages (#479). Useful for
cross-sectional analysis. Python and R do the same.
{cmd:data_source_priority}, a string returned where the dataflow serves it
(MNCH, NUTRITION, CAUSE_OF_DEATH), is {cmd:"1"} for the custodian's preferred
source of a year and {cmd:"0"} for another survey in the same calendar year;
{opt latest}, {opt mrv()} and {opt circa} take the {cmd:"1"} of a year over a
{cmd:"0"}, with the {cmd:source_priority_used} note where the {cmd:"0"} would
otherwise have been returned (#480).

{phang}
{opt mrv(#)} keeps the N most recent values of each series, as for {opt latest}:
every observation of those years. An observation with no period is never
taken. Not with {opt latest} (#479).

{phang}
{opt raw} returns the data with the variables as served ({cmd:ref_area},
{cmd:time_period}, {cmd:sex}, {cmd:wealth_quintile}, ...), without renaming
or standardization, and applies no default: every value of a dimension you
do not select is kept. {opt countries()} and the selections you make
({opt sex()}, {opt age()}, {opt wealth()}, ...) still apply, as in Python and
R. An explicit {cmd:_T} that an indicator does not serve keeps every row of
that indicator: {cmd:age(_T) raw} with no age total keeps every age, and with
several indicators one that serves no {cmd:_T} keeps its rows whatever the
others serve (#478; before, the default age or PD was used, and a {cmd:_T}
served by one indicator dropped another's rows without a word). Before 3.0.0
{opt raw} ignored both (every country was returned) and then
failed with r(110). A year or a range ({opt year(2015:2020)}) applies; a
list of two or more years, {opt circa}, {opt latest} and {opt mrv()} do not
take {opt raw} and stop with r(198), in all three languages (#277; before
3.1.0 Stata and Python skipped them without a word, and R applied them).
{opt nofilter} also applies no default, but keeps the standard variable names.

{phang}
{opt keepduplicates} keeps exact duplicate observations (every variable
identical). By default they are dropped, with a note saying how many, as in
Python and R; before 3.0.0 Stata kept them. Not applied with {opt raw}.

{dlgtab:Technical}

{phang}
{bf:How data is fetched.} Requests go through Stata's own {helpb copy}
command with the {opt public} flag. The package does not shell out to
{cmd:curl} and does not set a custom User-Agent header, so SSL/TLS, proxy
detection and certificate validation are Stata's own and behave exactly as
they do for any other {helpb copy} over HTTPS.
{p_end}

{pstd}
{bf:Network handling:}
{p_end}
{phang2}• Transient failures are retried; see {opt max_retries(#)} below{p_end}
{phang2}• A paged CSV request falls back to a single unpaged request if
paging fails{p_end}
{phang2}• A response that arrives as an HTML error page is detected and
reported rather than parsed as if it were data{p_end}

{pstd}
Releases through v2.5.0 documented {cmd:curl} and {cmd:nocurl} options here,
and a {cmd:"unicefdata/}{it:version}{cmd: (Stata)"} User-Agent header. No such
header is sent, and neither option does anything. Note that they are not
refused either: the syntax ends in a catch-all for legacy options, so
{cmd:nocurl} is absorbed silently rather than reported as an error. The
description was corrected in v2.6.0 rather than renumbered.
{p_end}

{phang}
{opt max_retries(#)} specifies how many times each request is tried
(default: 3), with pauses of 1, 2, 4, ... seconds between tries. It applies to
every request: one indicator or several, the first dataflow and the fallbacks.
A 404 (the dataflow does not serve the indicator) is not retried. (Aligned
with R/Python syntax.)
{p_end}

{phang}
{opt page_size(#)} is accepted for compatibility and has no effect: the API
returns the whole result whatever page size is asked for (checked 8 Dec 2026).
R deprecates it for the same reason.
{p_end}

{phang}
{opt fallback} {it:(v1.3.0)} enables automatic fallback to alternative dataflows
when the primary dataflow returns no data or a 404 error. This is enabled by
default when specifying an indicator.
{p_end}

{phang}
{opt nofallback} {it:(v1.3.0)} disables the automatic dataflow fallback mechanism:
only the dataflow asked for (or detected) is requested, for one indicator or
several. If it does not serve the indicator the command ends with r(677), and
with r(601) if that dataflow has no schema; with {opt noerror} it returns
instead, with r(success) = 0 and the code in r(successcode). Before 3.0.0 the
option had no effect and the fallbacks always ran.
{p_end}

{phang}
{opt subnational} {it:(v1.8.0)} enables access to subnational dataflows such as
{cmd:WASH_HOUSEHOLD_SUBNAT}. By default, subnational dataflows are blocked because
they contain very large datasets that may take considerable time to download.
Use this option to explicitly enable access to these dataflows. A dataflow is
subnational when its id ends in {cmd:_SUBNAT}, {cmd:_SUB} or {cmd:_SUBNATIONAL},
or contains {cmd:_SUBNAT_}. Without the option, a subnational first dataflow is
an error (r(198)); among several indicators, that indicator is skipped with a
note, the warning {cmd:subnational_required} and its own
{cmd:r(failed_}{it:k}{cmd:_status)} {cmd:subnational_required} (#467), and
r(198) when every one is skipped; the fallbacks leave them out.
Python ({cmd:subnational=True}) and R ({cmd:subnational = TRUE}) follow the
same rule.
{p_end}

{phang2}Example: {cmd:unicefdata, indicator(WS_PPL_W-B) subnational clear}{p_end}

{phang}
{opt nometadata} shortens the display after a download to the indicator,
dataflow and number of observations. By default {cmd:unicefdata} also shows
the indicator's name and description and its RDM reference metadata
(definition, sector, SDG target, custodian, sources, the first paragraph of
why it matters, concepts, computation method and limitations), with links to
the full metadata: {cmd:unicefdata, info()}, {cmd:unicefdata describe} and the
RDM record's URL. The {cmd:rdm_*} characteristics are still set. R and Python
print the same, and take the same option ({cmd:nometadata = TRUE},
{cmd:nometadata=True}).
{p_end}

{phang}
{opt clear} allows the command to replace existing data in memory.
{p_end}

{phang}
{opt verbose} displays progress messages during data download.
{p_end}

{phang}
{opt diagnose} classifies empty results by fetching data without year filters
and applying year filtering locally. When the result is empty, the following
return values are set:{p_end}
{phang2}{cmd:r(query_status)} — one of {cmd:ok}, {cmd:year_not_found},
{cmd:year_beyond_range}, {cmd:indicator_not_found}, {cmd:country_not_found},
{cmd:country_unknown} or {cmd:filtered_to_empty}.{p_end}
{phang2}{cmd:r(available_years)} — space-separated list of years with data{p_end}
{phang2}{cmd:r(nearest_year)} — closest available year to the requested year{p_end}
{phang2}{cmd:r(available_countries)} — with {cmd:country_not_found} or
{cmd:country_unknown}: up to 20 codes that have data{p_end}
{phang2}{cmd:r(message)} — human-readable explanation{p_end}
{phang}An empty result has 0 observations and the core columns of a result with
rows, as in Python and R: {cmd:iso3}, {cmd:country}, {cmd:period}, {cmd:geo_type},
{cmd:indicator}, {cmd:indicator_name}, {cmd:value} and {cmd:unit}, with {cmd:period}
and {cmd:value} double ({opt simplify}: the six it keeps on a result with rows).
Not in the wide formats. With {opt raw}, none: raw returns the data as served.
{cmd:r(success)} is 1. Before 3.0.1 an empty
result had no variables. {p_end}

{phang}Without {opt diagnose}, year filters are sent to the SDMX API server-side
(faster, but no year diagnostics). {cmd:r(query_status)} is still set on
every call (#467): {cmd:ok} with rows, or {cmd:partial} when some of several
indicators have none; for an empty result, with {cmd:r(message)}, the reason
when it is known:
{cmd:country_not_found} (the indicator is served, but not for the requested
countries), {cmd:country_unknown} (the same, and none of the requested codes
is in the shipped country list, {cmd:_unicefdata_countries.yaml}, or region
list, {cmd:_unicefdata_regions.yaml}),
{cmd:filtered_to_empty} (a selection you made matched nothing) or a year
status; otherwise {cmd:no_data}. An indicator
that no dataflow serves exits with r(677); among several indicators, only when
none of them returns rows (the message names each one not served). Otherwise
the others' observations are returned, and that indicator is named in a note,
the warning {cmd:indicator_not_served} and its {cmd:r(failed_}{it:k}{cmd:_*)}
entry. A failed request (not a 404) for any of several indicators ends the
command with its return code and returns nothing: {bf:behaviour change} (#467),
the others' observations were returned with a note, which an outage made look
complete. Python and R do the same.{p_end}
{phang}Country codes are matched in any case ({cmd:bgd} = {cmd:BGD}). A code
the shipped list does not have is still requested, since the warehouse adds
codes between syncs, and a note names it. Python and R give the same statuses
and warnings.
See {browse "https://github.com/unicef-drp/unicefData/blob/main/docs/QUERY_STATUS_CODES.md":QUERY_STATUS_CODES.md} for the full specification.{p_end}

{dlgtab:Metadata Sync (v2.3.0)}

{phang}
{opt sync} synchronizes all local YAML metadata files from the UNICEF SDMX API.
This is equivalent to running {cmd:unicefdata_sync, all}.
Metadata files are stored alongside the package source in the {cmd:_/} directory
and are used for discovery, dataflow detection, and filter validation.
{p_end}

{phang}
{opt sync(target)} synchronizes a specific metadata type. Valid targets:
{p_end}
{phang2}{cmd:all} - all metadata types (default){p_end}
{phang2}{cmd:dataflows} - dataflow definitions (69-71 dataflows){p_end}
{phang2}{cmd:indicators} - indicator catalog (733 indicators){p_end}
{phang2}{cmd:countries} - country ISO3 codes (453 countries){p_end}
{phang2}{cmd:codelists} - dimension codelists (age, wealth, residence, etc.){p_end}
{phang2}{cmd:regions} - regional aggregate codes (111 regions){p_end}
{phang2}{cmd:rdm} - re-fetch the shipped RDM reference stores (registry,
long-form details, vocabulary, reference-only records) into the installed
{cmd:PLUS/_/} tree.  The fix when {cmd:info()}/{cmd:describe} report
{it:No RDM metadata} for every indicator: the SDMX sync targets above
preserve rdm_* keys but cannot create them.{p_end}
{phang2}{cmd:aggregates} {it:(v2.7.0)} - re-fetch the shipped country-aggregates
store ({cmd:_unicefdata_country_aggregates.yaml}) into the installed
{cmd:PLUS/_/} tree. The store is built by the Python sync from the
Country-and-Region-Metadata ETL; this pulls the copy the package ships, checks
it (non-empty {cmd:aggregates:} and {cmd:countries:} blocks, every record
complete, counts equal to the {cmd:_metadata} totals) before replacing
the installed one, and warns when it has fewer aggregates. Stores
{cmd:r(total_aggregates)}, {cmd:r(total_countries)},
{cmd:r(previous_aggregates)}, {cmd:r(synced_at)}, {cmd:r(source)} and
{cmd:r(target)}. To read from a checkout use
{cmd:unicefdata_sync, aggregates from(}{it:path-to}{cmd:/stata/src)}.{p_end}

{phang}
{opt force} bypasses the 30-day cache freshness check.  By default,
{cmd:sync} skips metadata that was updated within the last 30 days.
Use {opt force} to re-download regardless of cache age.
{p_end}

{phang}
{opt forcepython} forces use of the Python XML parser.  Python is faster
and handles large files without Stata macro length limits.  Requires
Python 3.6+ in PATH.
{p_end}

{phang}
{opt forcestata} forces use of the pure Stata XML parser.  No Python
dependency, but may truncate very large metadata files (e.g., the full
indicator catalog).
{p_end}

{pstd}
{bf:Note:} For advanced sync options ({opt enrichdataflows}, {opt fallbacksequences},
{opt path()}, {opt suffix()}, {opt history}), use the standalone
{helpb unicefdata_sync} command directly.
{p_end}

{dlgtab:Offline/CI Testing (v2.2.0)}

{phang}
{opt fromfile(filename)} loads data from a local CSV file instead of querying the
UNICEF SDMX API. This option skips all network requests and reads the specified
file using {cmd:import delimited}. Designed for CI/CD pipelines and deterministic
testing where network access is unavailable or undesirable.
{p_end}
{phang2}The file must be a CSV with the same column structure as the API response.
Use {opt tofile()} to generate fixture files from live API responses.{p_end}
{phang2}Example: {cmd:unicefdata, indicator(CME_MRY0T4) fromfile("test_data.csv") clear}{p_end}

{phang}
{opt tofile(filename)} saves the raw API response to a CSV file after download.
The data is still loaded into memory as usual. Use this to create test fixture
files for offline testing with {opt fromfile()}.
{p_end}
{phang2}Example: {cmd:unicefdata, indicator(CME_MRY0T4) tofile("fixtures/cme_mry0t4.csv") clear}{p_end}

{dlgtab:Programmatic Use}

{phang}
{opt noerror} suppresses all printed error messages and prevents non-zero exit
codes. When enabled, errors are captured in {cmd:r(success)}, {cmd:r(successcode)},
and {cmd:r(fail_message)} instead of being displayed. This allows callers to
handle errors programmatically without interrupting batch execution.
{p_end}
{phang2}Use case: Looping over multiple indicators where some may not exist:{p_end}
{phang2}{cmd:foreach ind in CME_MRY0T4 INVALID_IND IM_DTP3 {c -(}}{p_end}
{phang3}{cmd:capture noisily unicefdata, indicator(`ind') noerror clear}{p_end}
{phang3}{cmd:if r(success) == 1 save "`ind'.dta", replace}{p_end}
{phang2}{cmd:{c )-}}{p_end}

{dlgtab:Cache Management}

{phang}
{opt clearcache} drops all in-memory cached frames (indicator-to-dataflow mappings
and parsed YAML data) and exits. The next {cmd:unicefdata} call will re-parse
metadata from YAML files. Use this after updating metadata files via
{cmd:unicefdata_sync} or when troubleshooting stale data.
{p_end}
{phang2}Example: {cmd:unicefdata, clearcache}{p_end}


{marker examples}{...}
{title:Examples}
{p 40 20 2}(Go up to {it:{help unicefdata##sections:Sections Menu}}){p_end}

{pstd}
Nine worked examples, the same in R, Python and Stata (the same calls,
indicators, countries and years), are rendered with their code and output in
the package repository: {browse "https://github.com/unicef-drp/unicefData/tree/main/stata/examples":the Stata examples},
and {browse "https://github.com/unicef-drp/unicefData#examples":all three languages side by side}.{p_end}

{pstd}
{ul:Discovery Commands (v1.3.0)}

{pstd}
List available dataflows:{p_end}
{p 8 12}{stata "unicefdata, flows" :. unicefdata, flows}{p_end}

{pstd}
List dataflows with names:{p_end}
{p 8 12}{stata "unicefdata, flows detail" :. unicefdata, flows detail}{p_end}

{pstd}
Show dataflow schema (dimensions and attributes):{p_end}
{p 8 12}{stata "unicefdata, dataflow(EDUCATION)" :. unicefdata, dataflow(EDUCATION)}{p_end}

{pstd}
Show CME dataflow schema:{p_end}
{p 8 12}{stata "unicefdata, dataflow(CME)" :. unicefdata, dataflow(CME)}{p_end}

{pstd}
Search for mortality-related indicators:{p_end}
{p 8 12}{stata "unicefdata, search(mortality)" :. unicefdata, search(mortality)}{p_end}

{pstd}
Search within a specific dataflow:{p_end}
{p 8 12}{stata "unicefdata, search(rate) dataflow(CME)" :. unicefdata, search(rate) dataflow(CME)}{p_end}

{pstd}
List indicators in the CME (Child Mortality Estimates) dataflow:{p_end}
{p 8 12}{stata "unicefdata, indicators(CME)" :. unicefdata, indicators(CME)}{p_end}

{pstd}
Get detailed info about an indicator:{p_end}
{p 8 12}{stata "unicefdata, info(CME_MRY0T4)" :. unicefdata, info(CME_MRY0T4)}{p_end}

{pstd}
{ul:Country aggregates (v2.7.0, offline)}

{pstd}
Which countries make up a UNICEF reporting region:{p_end}
{p 8 12}{stata "unicefdata aggregates, members(UNICEF_LAC)" :. unicefdata aggregates, members(UNICEF_LAC)}{p_end}

{pstd}
Which aggregates a country belongs to (UNICEF, World Bank, WHO, UNSD, ...):{p_end}
{p 8 12}{stata "unicefdata aggregates, country(BRA)" :. unicefdata aggregates, country(BRA)}{p_end}

{pstd}
The UNICEF reporting regions, with their nesting ({cmd:parent}):{p_end}
{p 8 12}{stata "unicefdata aggregates, list agency(UNICEF) type(UNICEF_REP_REG_GLOBAL)" :. unicefdata aggregates, list agency(UNICEF) type(UNICEF_REP_REG_GLOBAL)}{p_end}

{pstd}
The same answers as a dataset in memory:{p_end}
{p 8 12}{stata "unicefdata aggregates, country(BRA) clear" :. unicefdata aggregates, country(BRA) clear}{p_end}

{pstd}
Regional aggregate {it:values} are published by the warehouse; the codes are valid in {opt countries()}:{p_end}
{p 8 12}{stata "unicefdata, indicator(CME_MRY0T4) countries(UNICEF_SSA UNICEF_WCA BRA) year(2023) clear" :. unicefdata, indicator(CME_MRY0T4) countries(UNICEF_SSA UNICEF_WCA BRA) year(2023) clear}{p_end}

{pstd}
Country-level metadata columns from the same store, each with its {cmd:_code} companion (aggregate rows stay empty):{p_end}
{p 8 12}{stata "unicefdata, indicator(CME_MRY0T4) year(2023) addmeta(region programme_region income_group continent sids) clear" :. unicefdata, indicator(CME_MRY0T4) year(2023) addmeta(region programme_region income_group continent sids) clear}{p_end}

{pstd}
{ul:Data Retrieval}

{pstd}
Download under-5 mortality rate for all countries:{p_end}
{p 8 12}{stata "unicefdata, indicator(CME_MRY0T4) clear" :. unicefdata, indicator(CME_MRY0T4) clear}{p_end}

{pstd}
Download for specific countries:{p_end}
{p 8 12}{stata "unicefdata, indicator(CME_MRY0T4) countries(ALB USA BRA) clear" :. unicefdata, indicator(CME_MRY0T4) countries(ALB USA BRA) clear}{p_end}

{pstd}
Download with year range:{p_end}
{p 8 12}{stata "unicefdata, indicator(CME_MRY0T4) year(2010:2023) clear" :. unicefdata, indicator(CME_MRY0T4) year(2010:2023) clear}{p_end}

{pstd}
Download specific years (non-contiguous):{p_end}
{p 8 12}{stata "unicefdata, indicator(CME_MRY0T4) year(2015,2018,2020) clear" :. unicefdata, indicator(CME_MRY0T4) year(2015,2018,2020) clear}{p_end}

{pstd}
Get latest value per country:{p_end}
{p 8 12}{stata "unicefdata, indicator(CME_MRY0T4) latest clear" :. unicefdata, indicator(CME_MRY0T4) latest clear}{p_end}

{pstd}
Get female-only data:{p_end}
{p 8 12}{stata "unicefdata, indicator(CME_MRY0T4) sex(F) clear" :. unicefdata, indicator(CME_MRY0T4) sex(F) clear}{p_end}

{pstd}
{ul:Bulk Download (All Indicators from Dataflow)}

{pstd}
{bf:Explicit syntax} - Use indicator(all) with dataflow():{p_end}
{p 8 12}{stata "unicefdata, indicator(all) dataflow(CME) clear verbose" :. unicefdata, indicator(all) dataflow(CME) clear verbose}{p_end}

{pstd}
{bf:Implicit syntax} - Specify dataflow() without indicator() (displays warning):{p_end}
{p 8 12}{stata "unicefdata, dataflow(CME) countries(ETH) clear verbose" :. unicefdata, dataflow(CME) countries(ETH) clear verbose}{p_end}

{pstd}
Bulk download with year filter:{p_end}
{p 8 12}{stata "unicefdata, indicator(all) dataflow(NUTRITION) year(2020) clear" :. unicefdata, indicator(all) dataflow(NUTRITION) year(2020) clear}{p_end}

{pstd}
Bulk download with dimension filters (sex=female):{p_end}
{p 8 12}{stata "unicefdata, indicator(all) dataflow(CME) sex(F) clear" :. unicefdata, indicator(all) dataflow(CME) sex(F) clear}{p_end}

{pstd}
{bf:Performance note:} Bulk download is 5-10x faster than fetching indicators individually. 
Use {cmd:verbose} option to monitor progress for large downloads.{p_end}

{pstd}
{ul:Additional Data Retrieval Options}

{pstd}
Get 5 most recent values per country:{p_end}
{p 8 12}{stata "unicefdata, indicator(CME_MRY0T4) mrv(5) clear" :. unicefdata, indicator(CME_MRY0T4) mrv(5) clear}{p_end}

{pstd}
Simplify output to essential columns:{p_end}
{p 8 12}{stata "unicefdata, indicator(CME_MRY0T4) simplify dropna clear" :. unicefdata, indicator(CME_MRY0T4) simplify dropna clear}{p_end}

{marker wide_rules}{...}
{pstd}
{ul:The wide formats: wide, wide_indicators, wide_dimensions()}

{pstd}
The three wide formats reshape the long rows with the rules of the R and Python
packages ({cmd:format = "wide"}, {cmd:"wide_indicators"}, {cmd:"wide_dimensions"}):
{p_end}

{phang}
{bf:1. wide} - one column per year (yr2018, yr2019, ...; a monthly period yr2015_917).
{p_end}
{phang}
{bf:2. wide_indicators} - one column per indicator, also for one indicator.
{p_end}
{phang}
{bf:3. wide_dimensions(dims)} - one column per value of the named dimension(s):
value_<code> for one dimension, the codes joined by _ for several.
{cmd:wide_attributes()} is its deprecated alias.
{p_end}

{pstd}
{bf:Rules common to the three:}
{p_end}
{phang2}• {bf:Id columns first:} iso3, country, geo_type, then period (not in {cmd:wide}),
indicator (in {cmd:wide} when several are requested; always in {cmd:wide_dimensions()}),
the country columns {opt addmeta()} added, each disaggregation with more than one value
in the result (in {cmd:wide_dimensions()} every one not pivoted), and data_source where
two sources give one cell. An id column with no value is dropped.{p_end}
{phang2}• {bf:No observations merged:} a row with no value fills no cell; rows the same in
every column the layout keeps are one observation and fill their cell once; two other
rows for one cell are {err:error 198}, naming the cells and the columns the rows differ
in. The long format returns them all.{p_end}
{phang2}• {bf:Two sources in one cell} (an AIS and a DHS value for one country-year, say):
the rows of that layout row are split by source, data_source an id column after the
dimensions, carrying the source in those rows and empty in the others. The note that
data_source has no total adds "the wide layout keeps one row per source for these
country-years". data_source is never pivoted.{p_end}
{phang2}• {bf:An empty result} keeps the format's id columns, with 0 observations, also
when every value is missing.{p_end}
{phang2}• {bf:Rows left out:} a row with no period ({cmd:wide}) or no code in a pivot
dimension cannot be placed in a column; it is left out, and a note says how many. The
long format returns it.{p_end}
{phang2}• {bf:Refused before any download, with error 198:} two formats together,
{cmd:wide_dimensions} or {cmd:wide_attributes()} with no dimension, an attribute or
data_source in it, and an
option that reads as a format and is none ({cmd:wide_sex}, say). A dimension the result
does not have is refused after the download, naming the dimensions it has.{p_end}
{phang2}• {bf:Names:} a Stata name cannot hold a dot, so a monthly period is
yr2015_917 (three decimals, the point an underscore); a whole year stays yr2015. An
indicator or pivot code a Stata name cannot hold has its other characters made _
({help strtoname()}); each column is labelled with its code(s). The R and Python
packages keep the period and the codes as they are.{p_end}

{pstd}
The {opt attributes()} option, deprecated, filters the rows before the reshape, with
{cmd:wide_dimensions()} or {cmd:wide_indicators}.

{pstd}
{ul:Supported Attribute Codes for attributes() Option:}

{phang}
{bf:Sex disaggregation:}
{p_end}
{phang2}{cmd:_T} - Total (both sexes){p_end}
{phang2}{cmd:_M} - Male{p_end}
{phang2}{cmd:_F} - Female{p_end}

{phang}
{bf:Wealth quintile:}
{p_end}
{phang2}{cmd:_T} - Total{p_end}
{phang2}{cmd:_Q1} - Poorest quintile{p_end}
{phang2}{cmd:_Q2} - Second quintile{p_end}
{phang2}{cmd:_Q3} - Middle quintile{p_end}
{phang2}{cmd:_Q4} - Fourth quintile{p_end}
{phang2}{cmd:_Q5} - Richest quintile{p_end}

{phang}
{bf:Residence:}
{p_end}
{phang2}{cmd:_T} - Total{p_end}
{phang2}{cmd:_U} - Urban{p_end}
{phang2}{cmd:_R} - Rural{p_end}

{phang}
{bf:Special keyword:}
{p_end}
{phang2}{cmd:ALL} - Keep all attribute combinations{p_end}

{pstd}
{ul:Reshape Examples - wide, wide_dimensions(), wide_indicators}

{pstd}
Quick single-command examples:{p_end}

{phang2}{bf:wide} - Years as columns:{p_end}
{p 8 12}{stata "unicefdata, indicator(CME_MRY0T4) countries(USA BRA) year(2018:2021) wide clear" :. unicefdata, indicator(CME_MRY0T4) countries(USA BRA) year(2018:2021) wide clear}{p_end}

{phang2}{bf:wide_dimensions()} - Disaggregations as columns (value_F, value_M, value__T):{p_end}
{p 8 12}{stata "unicefdata, indicator(CME_MRY0T4) countries(USA BRA) year(2020) sex(ALL) wide_dimensions(sex) clear" :. unicefdata, indicator(CME_MRY0T4) countries(USA BRA) year(2020) sex(ALL) wide_dimensions(sex) clear}{p_end}

{phang2}{bf:wide_indicators} - Indicators as columns:{p_end}
{p 8 12}{stata "unicefdata, indicator(CME_MRY0T4 IM_DTP3) countries(USA BRA CHN) year(2020) wide_indicators clear" :. unicefdata, indicator(CME_MRY0T4 IM_DTP3) countries(USA BRA CHN) year(2020) wide_indicators clear}{p_end}

{phang2}Two wealth quintiles as columns (requires NUTRITION dataflow):{p_end}
{p 8 12}{stata "unicefdata, indicator(NT_ANT_HAZ_NE2) dataflow(NUTRITION) countries(ETH KEN) wealth(Q1 Q5) wide_dimensions(wealth) clear" :. unicefdata, indicator(NT_ANT_HAZ_NE2) dataflow(NUTRITION) countries(ETH KEN) wealth(Q1 Q5) wide_dimensions(wealth) clear}{p_end}

{pstd}
{bf:Note:} {cmd:wide}, {cmd:wide_indicators} and {cmd:wide_dimensions()} cannot be used together.{p_end}

{pstd}
{ul:v1.3.0-v1.5.0 Features}

{pstd}
Add regional and income group metadata:{p_end}
{p 8 12}{stata "unicefdata, indicator(CME_MRY0T4) addmeta(region income_group) clear" :. unicefdata, indicator(CME_MRY0T4) addmeta(region income_group) clear}{p_end}

{pstd}
Circa matching (find closest year):{p_end}
{p 8 12}{stata "unicefdata, indicator(CME_MRY0T4) year(2020) circa clear" :. unicefdata, indicator(CME_MRY0T4) year(2020) circa clear}{p_end}

{pstd}
{ul:Nutrition Indicators}

{pstd}
Stunting prevalence:{p_end}
{p 8 12}{stata "unicefdata, indicator(NT_ANT_HAZ_NE2) clear" :. unicefdata, indicator(NT_ANT_HAZ_NE2) clear}{p_end}

{pstd}
Stunting by wealth quintile (Q1=poorest) - requires NUTRITION dataflow:{p_end}
{p 8 12}{stata "unicefdata, indicator(NT_ANT_HAZ_NE2) dataflow(NUTRITION) wealth(Q1) clear" :. unicefdata, indicator(NT_ANT_HAZ_NE2) dataflow(NUTRITION) wealth(Q1) clear}{p_end}

{pstd}
Stunting by residence (rural only) - requires NUTRITION dataflow:{p_end}
{p 8 12}{stata "unicefdata, indicator(NT_ANT_HAZ_NE2) dataflow(NUTRITION) residence(R) clear" :. unicefdata, indicator(NT_ANT_HAZ_NE2) dataflow(NUTRITION) residence(R) clear}{p_end}

{pstd}
{ul:Immunization Indicators}

{pstd}
DTP3 immunization coverage:{p_end}
{p 8 12}{stata "unicefdata, indicator(IM_DTP3) clear" :. unicefdata, indicator(IM_DTP3) clear}{p_end}

{pstd}
Measles immunization coverage:{p_end}
{p 8 12}{stata "unicefdata, indicator(IM_MCV1) clear" :. unicefdata, indicator(IM_MCV1) clear}{p_end}

{pstd}
{ul:WASH Indicators}

{pstd}
Basic drinking water services:{p_end}
{p 8 12}{stata "unicefdata, indicator(WS_PPL_W-B) clear" :. unicefdata, indicator(WS_PPL_W-B) clear}{p_end}

{pstd}
Basic sanitation services:{p_end}
{p 8 12}{stata "unicefdata, indicator(WS_PPL_S-B) clear" :. unicefdata, indicator(WS_PPL_S-B) clear}{p_end}

{pstd}
{ul:Education Indicators}

{pstd}
Out-of-school rate, primary:{p_end}
{p 8 12}{stata "unicefdata, indicator(ED_ROFST_L1) clear" :. unicefdata, indicator(ED_ROFST_L1) clear}{p_end}

{pstd}
Net attendance rate, primary:{p_end}
{p 8 12}{stata "unicefdata, indicator(ED_ANAR_L1) clear" :. unicefdata, indicator(ED_ANAR_L1) clear}{p_end}

{pstd}
{ul:Export Examples}

{pstd}
Download and export to Excel:{p_end}
{p 8 12}{stata "unicefdata, indicator(CME_MRY0T4) countries(ALB USA BRA) clear" :. unicefdata, indicator(CME_MRY0T4) countries(ALB USA BRA) clear}{p_end}
{p 8 12}{stata `"export excel using "mortality_data.xlsx", firstrow(variables) replace"' :. export excel using "mortality_data.xlsx", firstrow(variables) replace}{p_end}

{pstd}
Download and export to CSV:{p_end}
{p 8 12}{stata "unicefdata, indicator(CME_MRY0T4) countries(ALB USA BRA) clear" :. unicefdata, indicator(CME_MRY0T4) countries(ALB USA BRA) clear}{p_end}
{p 8 12}{stata `"export delimited using "mortality_data.csv", replace"' :. export delimited using "mortality_data.csv", replace}{p_end}

{pstd}
{ul:Advanced Examples}

{pstd}
Under-5 mortality trend analysis for South Asian countries:{p_end}
{cmd}
        . unicefdata, indicator(CME_MRY0T4) countries(AFG BGD BTN IND MDV NPL PAK LKA) clear
        . keep if sex == "_T"
        . graph twoway ///
            (connected value period if iso3 == "AFG", lcolor(red)) ///
            (connected value period if iso3 == "BGD", lcolor(blue)) ///
            (connected value period if iso3 == "IND", lcolor(green)) ///
            (connected value period if iso3 == "PAK", lcolor(orange)), ///
                legend(order(1 "Afghanistan" 2 "Bangladesh" 3 "India" 4 "Pakistan")) ///
                ytitle("Under-5 mortality rate") title("U5MR Trends in South Asia")
{txt}      ({stata "unicefdata_examples example01":click to run})

{pstd}
Stunting prevalence by wealth quintile:{p_end}
{cmd}
        . unicefdata, indicator(NT_ANT_HAZ_NE2) sex(ALL) latest clear
        . keep if inlist(wealth_quintile, "Q1", "Q2", "Q3", "Q4", "Q5")
        . gen wealth_num = real(substr(wealth_quintile, 2, 1))
        . collapse (mean) mean_stunting = value, by(wealth_quintile wealth_num)
        . graph bar mean_stunting, over(wealth_quintile) ///
            ytitle("Stunting prevalence (%)") ///
            title("Child Stunting by Wealth Quintile")
{txt}      ({stata "unicefdata_examples example02":click to run})

{pstd}
Multiple mortality indicators comparison for Latin America:{p_end}
{cmd}
        . unicefdata, indicator(CME_MRY0T4 CME_MRY0 CME_MRM0) ///
            countries(BRA MEX ARG COL PER CHL) year(2020:2023) clear
        . keep if sex == "_T"
        . bysort iso3 indicator (period): keep if _n == _N
        . keep iso3 country indicator value
        . reshape wide value, i(iso3 country) j(indicator) string
        . graph bar valueCME_MRY0T4 valueCME_MRY0 valueCME_MRM0, ///
            over(country, label(angle(45))) ///
            legend(order(1 "Under-5" 2 "Infant" 3 "Neonatal"))
{txt}      ({stata "unicefdata_examples example03":click to run})

{pstd}
Global immunization coverage trends:{p_end}
{cmd}
        . unicefdata, indicator(IM_DTP3 IM_MCV1) year(2000:2023) clear
        . * Note: IMMUNISATION dataflow does not have sex disaggregation
        . collapse (mean) coverage = value, by(period indicator)
        . reshape wide coverage, i(period) j(indicator) string
        . graph twoway ///
            (line coverageIM_DTP3 period, lcolor(blue)) ///
            (line coverageIM_MCV1 period, lcolor(red)), ///
                legend(order(1 "DTP3" 2 "MCV1")) ///
                title("Global Immunization Coverage Trends")
{txt}      ({stata "unicefdata_examples example04":click to run})

{pstd}
Regional comparison with metadata:{p_end}
{cmd}
        . unicefdata, indicator(CME_MRY0T4) addmeta(region income_group) latest clear
        . keep if geo_type == 0 & sex == "_T"  // geo_type 0 = country
        . collapse (mean) avg_u5mr = value, by(region)
        . gsort -avg_u5mr
        . graph hbar avg_u5mr, over(region, sort(1) descending) ///
            ytitle("Under-5 mortality rate") ///
            title("U5MR by UNICEF Region")
{txt}      ({stata "unicefdata_examples example05":click to run})

{pstd}
Export comprehensive data to Excel:{p_end}
{cmd}
        . unicefdata, indicator(CME_MRY0T4) countries(ALB USA BRA IND CHN NGA) ///
            year(2015:2023) addmeta(region income_group) clear
        . keep iso3 country region income_group period value lower_bound upper_bound
        . export excel using "unicef_mortality_data.xlsx", firstrow(variables) replace
{txt}      ({stata "unicefdata_examples example06":click to run})

{pstd}
WASH urban-rural gap analysis:{p_end}
{cmd}
        . unicefdata, indicator(WS_PPL_W-B) residence(ALL) latest clear
        . keep if inlist(residence, "U", "R")
        . replace residence = "Urban" if residence == "U"
        . replace residence = "Rural" if residence == "R"
        . bysort iso3 : egen n_res = nvals(residence)
        . keep if n_res == 2
        . reshape wide value, i(iso3 country) j(residence) string
        . gen gap = valueUrban - valueRural
        . gsort -gap
        . list iso3 country valueUrban valueRural gap in 1/10
{txt}      ({stata "unicefdata_examples example07":click to run})

{pstd}
Using {opt wide} option - Time series format:{p_end}
{cmd}
        . unicefdata, indicator(CME_MRY0T4) countries(USA BRA IND CHN) ///
            year(2015:2023) wide clear
        . list iso3 country yr2015 yr2020 yr2023, sep(0) noobs
        . gen change_2015_2023 = yr2023 - yr2015
        . gen pct_change = (change_2015_2023 / yr2015) * 100
{txt}      ({stata "unicefdata_examples example08":click to run})

{pstd}
Using {opt wide_indicators} - Multiple indicators as columns (v1.5.2):{p_end}
{cmd}
        . unicefdata, indicator(CME_MRY0T4 CME_MRY0 IM_DTP3 IM_MCV1) ///
            countries(AFG ETH PAK NGA) latest wide_indicators clear
        . describe CME_MRY0T4 CME_MRY0 IM_DTP3 IM_MCV1
        . list iso3 country CME_MRY0T4 CME_MRY0 IM_DTP3 IM_MCV1, sep(0) noobs
        . correlate CME_MRY0T4 IM_DTP3
{txt}      ({stata "unicefdata_examples example09":click to run})

{pstd}
Using {opt wide_dimensions()} - Disaggregations as columns:{p_end}
{cmd}
        . unicefdata, indicator(CME_MRY0T4) countries(IND PAK BGD) ///
            year(2020) sex(ALL) wide_dimensions(sex) clear
        . list iso3 country value__T value_M value_F, sep(0) noobs
        . gen mf_gap = value_M - value_F
{txt}      ({stata "unicefdata_examples example10":click to run})

{pstd}
Using {opt attributes()} filter - Targeted disaggregation (requires NUTRITION dataflow):{p_end}
{cmd}
        . unicefdata, indicator(NT_ANT_HAZ_NE2) dataflow(NUTRITION) countries(IND PAK BGD ETH) ///
            latest wealth(ALL) attributes(_T _Q1 _Q5) wide_dimensions(wealth) clear
        . list iso3 country value__T value_Q1 value_Q5, sep(0) noobs
        . gen wealth_gap = value_Q1 - value_Q5
{txt}      ({stata "unicefdata_examples example11":click to run})

{pstd}
{ul:RDM Reference Metadata}

{pstd}
Show the full RDM metadata block for an indicator (offline, from local YAML):{p_end}
{p 8 12}{stata "unicefdata describe, indicator(CME_MRY0T4)" :. unicefdata describe, indicator(CME_MRY0T4)}{p_end}

{pstd}
Fetch data — the compact RDM block is displayed and the {cmd:rdm_*} dataset
characteristics are attached by default:{p_end}
{cmd}
        . unicefdata, indicator(CME_MRY0T4) countries(BRA) clear
        . char list _dta[]
        . display "`_dta[rdm_definition_CME_MRY0T4]'"
{txt}
{pstd}
Opt out of the RDM display and characteristics with {opt nordmmeta}:{p_end}
{cmd}
        . unicefdata, indicator(CME_MRY0T4) countries(BRA) nordmmeta clear
{txt}
{pstd}
{ul:Metadata Sync}

{pstd}
Sync all metadata from UNICEF API:{p_end}
{p 8 12}{stata "unicefdata, sync verbose" :. unicefdata, sync verbose}{p_end}

{pstd}
Sync indicators only:{p_end}
{p 8 12}{stata "unicefdata, sync(indicators) verbose" :. unicefdata, sync(indicators) verbose}{p_end}

{pstd}
Force refresh all metadata (bypass 30-day cache):{p_end}
{p 8 12}{stata "unicefdata, sync force verbose" :. unicefdata, sync force verbose}{p_end}

{pstd}
Force refresh dataflows only:{p_end}
{p 8 12}{stata "unicefdata, sync(dataflows) force verbose" :. unicefdata, sync(dataflows) force verbose}{p_end}

{pstd}
For advanced options, use the standalone command ({helpb unicefdata_sync}):{p_end}
{p 8 12}{stata "unicefdata_sync, all enrichdataflows fallbacksequences verbose" :. unicefdata_sync, all enrichdataflows fallbacksequences verbose}{p_end}


{marker results}{...}
{title:Stored results}
{p 40 20 2}(Go up to {it:{help unicefdata##sections:Sections Menu}}){p_end}

{pstd}
{cmd:unicefdata} stores the following in {cmd:r()}:

{synoptset 25 tabbed}{...}
{p2col 5 25 29 2: Scalars}{p_end}
{synopt:{cmd:r(success)}}1 if the request was answered, with rows or with none (an empty result: {cmd:r(obs_count)} is 0); 0 on failure{p_end}
{synopt:{cmd:r(successcode)}}numeric error code (0 = success, 677 = not found, etc.){p_end}
{synopt:{cmd:r(nearest_year)}}with {cmd:year_not_found} or {cmd:year_beyond_range}: the year with data nearest a requested year (the earlier on a tie){p_end}

{p2col 5 25 29 2: Macros}{p_end}
{synopt:{cmd:r(obs_count)}}number of observations downloaded (a macro, not a scalar){p_end}
{synopt:{cmd:r(indicator)}}indicator code(s) requested{p_end}
{synopt:{cmd:r(dataflow)}}dataflow ID used; with several indicators and no {opt dataflow()}, the dataflows that served them{p_end}
{synopt:{cmd:r(countries)}}countries requested (if specified){p_end}
{synopt:{cmd:r(start_year)}}start year (if specified){p_end}
{synopt:{cmd:r(end_year)}}end year (if specified){p_end}
{synopt:{cmd:r(wide)}}wide format indicator{p_end}
{synopt:{cmd:r(wide_indicators)}}wide_indicators format indicator {it:(v1.3.0)}{p_end}
{synopt:{cmd:r(wide_dimensions)}}the dimension(s) {opt wide_dimensions()} pivoted, by their column names ({cmd:all} for bare {opt wide_attributes}){p_end}
{synopt:{cmd:r(addmeta)}}metadata columns added {it:(v1.3.0)}{p_end}
{synopt:{cmd:r(url)}}API URL used for download{p_end}
{synopt:{cmd:r(fail_message)}}error description when {cmd:r(success)}==0{p_end}
{synopt:{cmd:r(message)}}with an empty result from {opt fromfile()} or a fetch with no rows: why; with {cmd:partial}, the indicators with no rows{p_end}
{synopt:{cmd:r(tried_dataflows)}}comma-separated list of dataflows attempted (on 404){p_end}
{synopt:{cmd:r(query_status)}}set on every call (#467; it was set only with {opt diagnose} or for an empty result): {cmd:ok} with observations; {cmd:partial} when some of several indicators returned observations and others none; for an empty result, why: {cmd:country_not_found}, {cmd:country_unknown}, {cmd:filtered_to_empty}, {cmd:year_not_found}, {cmd:year_beyond_range}, or {cmd:no_data} when the reason is unknown (with {opt diagnose}, {cmd:indicator_not_found}); with several indicators and none returning observations, the last one's. Also stored as {cmd:char _dta[unicefdata_query_status]} when it is not {cmd:ok}{p_end}
{synopt:{cmd:r(message)}}that reason, in words (the note printed){p_end}
{synopt:{cmd:r(available_years)}}with {cmd:year_not_found} or {cmd:year_beyond_range}: the years with data for the requested countries{p_end}
{synopt:{cmd:r(available_countries)}}with {opt diagnose}, when the countries gave nothing: up to 20 codes that have data{p_end}
{synopt:{cmd:r(n_failed)}}several indicators, some with no observations: how many (#467){p_end}
{synopt:{cmd:r(failed_}{it:k}{cmd:_indicator)}, {cmd:r(failed_}{it:k}{cmd:_status)}, {cmd:r(failed_}{it:k}{cmd:_message)}}for {it:k} = 1 to 20: each such indicator, its own status (as {cmd:r(query_status)} for one indicator, {cmd:no_data}, or {cmd:indicator_not_served}, served by no dataflow tried, or {cmd:subnational_required}, skipped for a subnational first dataflow) and why; Python {cmd:attrs["failed_indicators"]}, R {cmd:attr(df, "failed_indicators")}{p_end}
{synopt:{cmd:r(n_warnings)}}the number of warnings with a code, when there is one: so far {cmd:dimension_absent}, a selection on a dimension the indicator does not have (ignored, with a note), and {cmd:filter_not_served}, requested codes that are not served (dropped, with a note; none kept: 0 observations and {cmd:r(query_status)} {cmd:filtered_to_empty}), and {cmd:circa_year_used}, {cmd:circa} returned another year than requested for some countries (one per indicator, with a note; the hint lists country, target and the periods returned, at most 20), and {cmd:no_total_served}, two observations share country, period, indicator and every other dimension and differ only in a dimension with no {cmd:_T} that no option selects ({cmd:data_source}, ...; one per indicator and dimension, with a note; the hint lists the values and country-years and says to filter after the download; not with {cmd:raw} or {cmd:nofilter}), and {cmd:source_priority_used}, {opt latest}, {opt mrv()} or {opt circa} took the source with {cmd:data_source_priority} {cmd:"1"} over another in the same calendar year ({cmd:"0"}; said where that year is chosen and the {cmd:"0"} would otherwise have been returned, one per indicator, with a note; the hint lists country, year, the sources set aside and the ones used, at most 20), and {cmd:indicator_not_served}, one of several indicators is served by no dataflow tried (the others' observations returned, with a note; the hint names the subnational dataflows not tried), and {cmd:subnational_required}, one of several indicators skipped for a subnational first dataflow (the hint says to add {opt subnational}) (#467){p_end}
{synopt:{cmd:r(warning_codes)}}their codes, space-separated. Also stored as {cmd:char _dta[unicefdata_warnings]}{p_end}
{synopt:{cmd:r(warning_}{it:k}{cmd:_code)}, {cmd:r(warning_}{it:k}{cmd:_message)}, {cmd:r(warning_}{it:k}{cmd:_hint)}}for {it:k} = 1 to 20: the code, the note printed, and a hint (for {cmd:dimension_absent}, what the dataflow serves: {cmd:CME serves sex, wealth_quintile}; for {cmd:filter_not_served}, the values served: {cmd:select from Q1 _T, or ALL for every value}); {cmd:r(warnings_truncated)} = 1 when there were more{p_end}

{p2col 5 25 29 2: Dataset characteristics (unless {opt nochar})}{p_end}
{synopt:{cmd:_dta[unicefdata_retrieved_at]}}when the data came back, ISO 8601: in UTC (ending {cmd:Z}), as Python's and R's {cmd:retrieved_at}, when Stata's Python integration is set up ({cmd:set python_exec}); otherwise local time, without an offset{p_end}
{synopt:{cmd:_dta[unicefdata_timestamp]}}the same moment in Stata's local date and time format (kept for existing do-files){p_end}
{synopt:{cmd:_dta[unicefdata_version]}, {cmd:_dta[unicefdata_syntax]}}the command's version and the exact call{p_end}

{p2col 5 25 29 2: Indicator Metadata (single indicator only)}{p_end}
{synopt:{cmd:r(indicator_name)}}full indicator name{p_end}
{synopt:{cmd:r(indicator_category)}}indicator category{p_end}
{synopt:{cmd:r(indicator_dataflow)}}dataflow containing this indicator{p_end}
{synopt:{cmd:r(indicator_description)}}indicator description{p_end}
{synopt:{cmd:r(indicator_urn)}}SDMX URN identifier{p_end}
{synopt:{cmd:r(has_sex)}}1 if sex disaggregation supported{p_end}
{synopt:{cmd:r(has_age)}}1 if age disaggregation supported{p_end}
{synopt:{cmd:r(has_wealth)}}1 if wealth quintile supported{p_end}
{synopt:{cmd:r(has_residence)}}1 if urban/rural supported{p_end}
{synopt:{cmd:r(has_maternal_edu)}}1 if maternal education supported{p_end}
{synopt :{opt education_level(str)}}filter by the EDUCATION_LEVEL dimension (distinct from maternal_edu){p_end}
{synopt :{opt disability(str)}}filter by DISABILITY_STATUS (_T, PD, PWD); {opt disability_status()} accepted as alias{p_end}
{synopt:{cmd:r(supported_dims)}}list of supported dimensions (e.g., "sex wealth"){p_end}
{synopt:{cmd:r(rdm_id)}, {cmd:r(rdm_code)}, {cmd:r(rdm_published)}}RDM provenance{p_end}
{synopt:{it:full card set}}{cmd:info()} forwards the indicator card's entire
stored-results set - the same keys documented for {cmd:describe} below
({cmd:r(definition)}, {cmd:r(rationale)}, {cmd:r(concepts)},
{cmd:r(computation_method)}, {cmd:r(limitations)}, {cmd:r(sector)},
{cmd:r(domain)}, {cmd:r(custodian)}, {cmd:r(tags)}, {cmd:r(sdg_target)},
{cmd:r(is_sdg)} and the other is_* flags, {cmd:r(related)}, {cmd:r(dims)},
{cmd:r(citation)}, ...) - so programs, pipelines and LLM agents can read the
full record without scraping the rendered card.  The card set is present when
the indicator resolves in the RDM registry; codelist-only indicators and
{opt brief} calls return the documented keys above only{p_end}

{pstd}
Discovery commands store additional results:

{p2col 5 25 29 2: flows}{p_end}
{synopt:{cmd:r(n_dataflows)}}number of dataflows found{p_end}
{synopt:{cmd:r(dataflow_ids)}}list of dataflow IDs{p_end}

{p2col 5 25 29 2: aggregates subcommand (v2.7.0)}{p_end}
{synopt:{cmd:r(n)}}{cmd:list}: aggregates listed; {cmd:country()}: memberships found{p_end}
{synopt:{cmd:r(codes)}}{cmd:list}: space-separated aggregate codes{p_end}
{synopt:{cmd:r(n_members)}}{cmd:members()}: number of member countries{p_end}
{synopt:{cmd:r(members)}}{cmd:members()}: space-separated member ISO3 codes{p_end}
{synopt:{cmd:r(code)}, {cmd:r(name)}, {cmd:r(label)}, {cmd:r(agency)}, {cmd:r(type)}, {cmd:r(type_name)}, {cmd:r(parent)}}{cmd:members()}: the aggregate's record{p_end}
{synopt:{cmd:r(iso3)}, {cmd:r(country)}, {cmd:r(memberships)}}{cmd:country()}: the country and its space-separated aggregate codes{p_end}
{synopt:{cmd:r(source)}}path of the country-aggregates store that answered{p_end}

{p2col 5 25 29 2: search() option}{p_end}
{synopt:{cmd:r(n_matches)}}number of matching indicators{p_end}
{synopt:{cmd:r(indicators)}}list of matching indicator codes{p_end}
{synopt:{cmd:r(keyword)}}search keyword used{p_end}

{p2col 5 25 29 2: indicators}{p_end}
{synopt:{cmd:r(n_indicators)}}number of indicators in dataflow{p_end}
{synopt:{cmd:r(indicators)}}list of indicator codes{p_end}
{synopt:{cmd:r(dataflow)}}dataflow queried{p_end}

{p2col 5 25 29 2: info}{p_end}
{synopt:{cmd:r(indicator)}}indicator code{p_end}
{synopt:{cmd:r(name)}}indicator name{p_end}
{synopt:{cmd:r(category)}}category (usually same as dataflow){p_end}
{synopt:{cmd:r(dataflow)}}dataflow ID for this indicator{p_end}
{synopt:{cmd:r(description)}}indicator description{p_end}
{synopt:{cmd:r(has_sex)}}1 if sex disaggregation supported{p_end}
{synopt:{cmd:r(has_age)}}1 if age disaggregation supported{p_end}
{synopt:{cmd:r(has_wealth)}}1 if wealth quintile supported{p_end}
{synopt:{cmd:r(has_residence)}}1 if urban/rural supported{p_end}
{synopt:{cmd:r(has_maternal_edu)}}1 if maternal education supported{p_end}
{synopt:{cmd:r(supported_dims)}}list of supported dimensions{p_end}

{p2col 5 25 29 2: describe}{p_end}
{synopt:{cmd:r(found_rdm)}}1 if the indicator has an RDM record, 0 otherwise{p_end}
{synopt:{cmd:r(has_details)}}1 if long-form details were available{p_end}
{synopt:{cmd:r(n_related)}}number of related indicator codes{p_end}
{synopt:{cmd:r(indicator)}}indicator code{p_end}
{synopt:{cmd:r(name)}, {cmd:r(category)}, {cmd:r(dataflows)}}identity{p_end}
{synopt:{cmd:r(definition)}}indicator definition (full text when available){p_end}
{synopt:{cmd:r(numerator)}, {cmd:r(denominator)}}reference formulas{p_end}
{synopt:{cmd:r(additional_details)}}extra reference notes{p_end}
{synopt:{cmd:r(aggregation_method)}, {cmd:r(aggregation_population)}}aggregation rules{p_end}
{synopt:{cmd:r(rationale)}, {cmd:r(concepts)}}long-form: why it matters, concepts{p_end}
{synopt:{cmd:r(computation_method)}, {cmd:r(limitations)}}long-form: method and caveats{p_end}
{synopt:{cmd:r(sdg_progress_methodology)}}long-form: SDG progress method{p_end}
{synopt:{cmd:r(sector)}, {cmd:r(domain)}, {cmd:r(subdomain)}}DAIU taxonomy{p_end}
{synopt:{cmd:r(indicator_type)}}RBM results-chain type{p_end}
{synopt:{cmd:r(custodian)}, {cmd:r(co_custodians)}}governance roles{p_end}
{synopt:{cmd:r(data_sources)}}data sources (semicolon-separated){p_end}
{synopt:{cmd:r(sdg_target)}, {cmd:r(sp_indicator)}}string classifications{p_end}
{synopt:{cmd:r(is_sdg)}, {cmd:r(is_sowc)}, {cmd:r(is_covid)}, {cmd:r(is_emergency)}, {cmd:r(is_countdown2030)}, {cmd:r(is_unicef_custodian)}}classification flags ({cmd:true}/{cmd:false}, empty when not classified){p_end}
{synopt:{cmd:r(tags)}, {cmd:r(related_indicators)}}tags and related helix codes{p_end}
{synopt:{cmd:r(related)}, {cmd:r(related_names)}}related codes (space-separated) and their names ({cmd:"; "}-joined, positionally aligned){p_end}
{synopt:{cmd:r(dims)}, {cmd:r(dims_all)}}disaggregations as {cmd:{it:DIM} ({it:codes})} items separated by {cmd:|}, with the REAL codelist values; {cmd:r(dims)} drops the routing dimensions {cmd:REF_AREA}/{cmd:INDICATOR}/{cmd:TIME_PERIOD} (Python/R parity), {cmd:r(dims_all)} keeps them as bare ids{p_end}
{synopt:{cmd:r(n_dims)}}number of non-routing disaggregation dimensions{p_end}
{synopt:{cmd:r(dim}{it:i}{cmd:)}, {cmd:r(dim}{it:i}{cmd:_codes)}, {cmd:r(dim}{it:i}{cmd:_names)}}the {cmd:{c -(}dimension, codes, names{c )-}} contract, one triple per non-routing dimension: the dimension id, its {cmd:|}-joined codelist values, and its {cmd:|}-joined labels (a codelist code may contain SPACES - {cmd:HIV_AIDS.DATA_SOURCE} carries "AIDS Indicator Survey 2003-04" - so neither list can be split on whitespace; only the human {cmd:DIM (c1 c2 ...)} display string is space-joined) — the last set ONLY when at least one label differs from its code (the export omits {cmd:names} then, exactly like Python and R){p_end}
{synopt:{cmd:r(dim}{it:i}{cmd:_ncodes)}}the TRUE number of codes the schema store carries for that dimension. A dimension with more than 500 codes is a data universe rather than a disaggregation codelist ({cmd:MNCH.DATA_SOURCE} has 2,878), so {cmd:r(dim}{it:i}{cmd:_codes)} is left empty for it — never a silent partial list — while this count is still reported{p_end}
{synopt:{cmd:r(urn)}, {cmd:r(api_query)}, {cmd:r(rdm_record)}}links{p_end}
{synopt:{cmd:r(rdm_id)}, {cmd:r(rdm_code)}, {cmd:r(rdm_published)}}RDM provenance{p_end}
{synopt:{cmd:r(metadata_vintage)}, {cmd:r(retrieved)}, {cmd:r(source)}}metadata vintage stamp{p_end}
{synopt:{cmd:r(citation)}}one-line citation naming custodian, indicator and vintage{p_end}
{synopt:{cmd:r(saving)}}card file written by {opt sav:ing()}{p_end}

{p2col 5 25 29 2: search subcommand}{p_end}
{synopt:{cmd:r(n)}}total number of matching indicators{p_end}
{synopt:{cmd:r(n_shown)}}number shown (and returned in {cmd:r(codes)}){p_end}
{synopt:{cmd:r(limit)}}the limit that was applied ({cmd:0} = no cap){p_end}
{synopt:{cmd:r(codes)}}matching indicator codes (space-separated){p_end}
{synopt:{cmd:r(text)}, {cmd:r(type)}, {cmd:r(sdg)}, {cmd:r(flags)}, {cmd:r(sector)}, {cmd:r(custodian)}, {cmd:r(tag)}}the filters that were applied ({cmd:r(flags)} is normalised to {cmd:is_*} names){p_end}
{synopt:{cmd:r(flags_unknown)}}names passed to {opt flags()} that match no known flag (set only when there were any; such a query matches nothing){p_end}


{marker metadata}{...}
{title:YAML Metadata}
{p 40 20 2}(Go up to {it:{help unicefdata##sections:Sections Menu}}){p_end}

{pstd}
{cmd:unicefdata} uses two types of YAML metadata for discovery and validation,
aligned with the R {cmd:get_unicef()} and Python {cmd:unicef_api} implementations.

{dlgtab:Indicator Metadata}

{pstd}
Indicator-level metadata provides information about each of the 733 indicators:
{p_end}

{phang2}{cmd:_unicefdata_indicators_metadata.yaml} - Full indicator catalog{p_end}
{phang3}Contains: code, name, description, URN, category, dataflow{p_end}
{phang3}Use case: {cmd:info(indicator)}, {cmd:search(keyword)}, dataflow auto-detection{p_end}

{phang2}{cmd:_unicefdata_indicators.yaml} - RDM-enriched indicator registry{p_end}
{phang3}Contains: definition, sector/domain, custodian, data sources, SDG/SOWC flags (from the UNICEF Reference Data Manager){p_end}
{phang3}Use case: {cmd:describe}, default RDM display block, {cmd:rdm_*} dataset characteristics{p_end}

{phang2}{cmd:_unicefdata_indicator_details.yaml} - Long-form RDM texts (on demand){p_end}
{phang3}Contains: full definitions, rationale, concepts, limitations, computation method, SDG progress methodology{p_end}
{phang3}Use case: {cmd:describe} long-form sections (downloaded once and cached under {cmd:PLUS/_/} if not shipped){p_end}

{dlgtab:Dataflow Metadata}

{pstd}
Dataflow-level metadata provides information about each of the 69 dataflows:
{p_end}

{phang2}{cmd:_unicefdata_dataflows.yaml} - Dataflow summary (name, agency, version){p_end}
{phang3}Use case: {cmd:flows} listing, dataflow descriptions{p_end}

{phang2}{cmd:_dataflows/*.yaml} - Per-dataflow schema files (69 files){p_end}
{phang3}Contains: dimensions (SEX, AGE, WEALTH_QUINTILE, RESIDENCE, etc.){p_end}
{phang3}Use case: {cmd:info(indicator)} disaggregation support, filter validation{p_end}

{dlgtab:Reference Metadata}

{pstd}
Reference metadata for valid codes and country/region lists:
{p_end}

{phang2}{cmd:_unicefdata_codelists.yaml} - Valid codes for sex, age, wealth, residence{p_end}
{phang2}{cmd:_unicefdata_countries.yaml} - 453 country ISO3 codes{p_end}
{phang2}{cmd:_unicefdata_regions.yaml} - 111 regional aggregate codes{p_end}
{phang2}{cmd:_unicefdata_country_aggregates.yaml} - country <-> aggregate memberships from the Country-and-Region-Metadata ETL (155 aggregates, 11 agencies); backs {cmd:addmeta()}, {cmd:geo_type} and {cmd:unicefdata aggregates} {it:(v2.7.0)}{p_end}

{pstd}
The {helpb yaml} command is used to parse these files. If {cmd:yaml} is not installed,
the command falls back to prefix-based dataflow detection.

{pstd}
To synchronize metadata from the UNICEF SDMX API:{p_end}
{phang2}{cmd:. unicefdata_sync, verbose}{p_end}

{pstd}
{cmd:yaml} is a separate package, not part of {cmd:unicefdata}. On Stata 16 or later,
{cmd:search()} uses {cmd:yaml} 3.0.1 or later to load the indicator metadata into a
cached frame. The first time it does, if Stata finds no {cmd:yaml.ado} or an older one,
{cmd:unicefdata} installs {cmd:yaml} 3.0.2 from GitHub, without output. If that fails,
{cmd:search()} reads the metadata line by line instead, which is slower and needs no
{cmd:yaml}; with {cmd:verbose} it says so. To install or update {cmd:yaml} yourself:{p_end}
{phang2}{cmd:. net install yaml, from("https://raw.githubusercontent.com/jpazvd/yaml/v3.0.2/src") replace force}{p_end}
{pstd}
SSC serves an older {cmd:yaml} (1.9.2), so do not use {cmd:ssc install yaml}.{p_end}


{marker consistency}{...}
{title:Cross-Platform Consistency}
{p 40 20 2}(Go up to {it:{help unicefdata##sections:Sections Menu}}){p_end}

{pstd}
All three platforms (Python, R, Stata) generate identical metadata files with:

{phang2}- Same record counts (69 dataflows, 453 countries, etc.){p_end}
{phang2}- Same field names and structures{p_end}
{phang2}- Standardized {cmd:_metadata} headers with platform, version, timestamp{p_end}
{phang2}- Shared indicator definitions from {cmd:config/common_indicators.yaml}{p_end}

{pstd}
Use the Python status script to verify consistency:{p_end}
{phang2}{cmd:python tests/generate_metadata_status.py --detailed}{p_end}


{marker author}{...}
{title:Author}
{p 40 20 2}(Go up to {it:{help unicefdata##sections:Sections Menu}}){p_end}

{pstd}
Joao Pedro Azevedo{break}
UNICEF{break}
jpazevedo@unicef.org{break}
{browse "https://jpazvd.github.io/"}

{pstd}
This command is part of the {cmd:unicefData} package, which provides 
R, Python, and Stata interfaces to the UNICEF Data Warehouse.

{pstd}
For more information, see {browse "https://github.com/unicef-drp/unicefData"}


{title:Also see}

{psee}
Online: {browse "https://data.unicef.org/":UNICEF Data Warehouse}, 
{browse "https://sdmx.data.unicef.org/":UNICEF SDMX API}

{psee}
Help: {helpb unicefdata_sync}, {helpb get_sdmx}, and {help unicefdata_examples}. Also see {helpb wbopendata} for a similar command for World Bank data.
{p_end}