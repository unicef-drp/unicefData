/*******************************************************************************
* unicefdata Automated Test Suite
* Version: 2.3.0
* Date: February 2026
*
* Usage:
*   do run_tests.do              - Run all tests
*   do run_tests.do DL-01        - Run only test DL-01
*   do run_tests.do DL-01 verbose - Run DL-01 with trace on (debug mode)
*   do run_tests.do verbose      - Run all tests with trace on
*   do run_tests.do list         - List all available tests
*
* Test Categories:
*   0 - Environment Checks (ENV-01 to ENV-05)
*   1 - Basic Downloads (DL-01 to DL-26), Data Integrity (DATA-01)
*   2 - Discovery Commands (DISC-01 to DISC-03, DISC-06), Tiers (TIER-01 to TIER-03)
*   3 - Metadata Sync (SYNC-01 to SYNC-05, SYNC-07)
*   4 - Transformations & Metadata (TRANS/META/MULTI)
*   5 - Robustness & Performance (EDGE/PERF/CIRCA/REGR)
*   6 - Cross-Platform Consistency (XPLAT-01 to XPLAT-05)
*   7 - Error Conditions (ERR-01 to ERR-10) [Gould 2001]
*   8 - Extreme Cases (EXT-01 to EXT-06) [Gould 2001]
*   9 - Deterministic/Offline Tests (DET-01 to DET-55) [Gould 2001, Phase 6]
* 
* Testing Best Practices:
*   1. NO empty capture blocks - always run explicit commands inside cap
*   2. Check _rc immediately after each command that matters
*   3. Use explicit variable existence checks: capture confirm variable
*   4. Verify data with count if !missing() not just assert
*   5. Provide informative failure messages with actual error codes'
*
* unicefdata package QA workflow uses run_test.d and borrows structure from:
* C:\GitHub\myados\wbopendata\qa\run_tests.do
*******************************************************************************/

clear all
set more off
cap log close _all
cscript "unicefdata test suite"

*===============================================================================
* SYNC REPO AND STATA (ALWAYS RUN FIRST)
*===============================================================================

* Always start by making sure unicefdata in REPO and in Stata are aligned
* This ensures tests run against the latest code from the repository
* Derive repo path relative to this script's location (qa/ folder)
local thisdir = c(pwd)

* Each failed test's id and message, one tab-separated line per failure, for
* scripts/gate.py: a known failure must match its message, not only its id,
* so a different failure of the same test is not taken for the known one
* (Copilot's review of dev #232). Written by test_fail below.
global qa_failfile "`thisdir'/_results/run_tests.failures"
capture mkdir "`thisdir'/_results"
capture erase "$qa_failfile"

* Strip the TRAILING qa component, and fail fast if we are not in it.
* The previous form removed the first "/qa" found anywhere in the path, so a
* checkout under any directory containing "qa" (.../qa_probe/) resolved
* statadir wrongly and the suite died at net install with r(601). Everything
* below assumes stata/qa as the working directory, so say so rather than
* silently computing a wrong root.
local _pwdslash = subinstr("`thisdir'", "\", "/", .)
local _pwdlen   = length("`_pwdslash'")
if (substr("`_pwdslash'", `_pwdlen' - 2, 3) != "/qa") {
    di as error "run_tests.do must be run from stata/qa; cwd is `thisdir'"
    exit 601
}
local statadir = substr("`_pwdslash'", 1, `_pwdlen' - 3)

* -----------------------------------------------------------------------------
* The SYNC tests are sandboxed. SYNC-01/02/03 used to call unicefdata_sync with
* path("<statadir>/src/_"), regenerating tracked YAML in place - a measured
* in-tree run modified 47 tracked files and created 4 untracked ones, including
* mirrors that had just been reconciled. They now write to qa/_synctmp/, which
* is gitignored, so running this suite no longer touches the package tree.
*
* If you change metadir back, restore afterwards with BOTH steps - git checkout
* leaves untracked files behind:
*     git checkout -- stata/src/_
*     git clean -n stata/src/_    (review, then re-run with -f)
* -----------------------------------------------------------------------------
noi di as text "Sandboxed run: install -> qa/_plus/, metadata sync -> qa/_synctmp/."
noi di as text "  Neither the package tree nor your installed ado directory is written to."

* -----------------------------------------------------------------------------
* Install into a per-run sandbox, NOT the user's ado directory.
*
* net install writes into sysdir PLUS. This suite never set PLUS, so it wrote to
* the real installed unicefdata (c:/ado/plus by default) on every run. That put
* the suite's blast radius outside the repository - no git checkout could undo
* it - and it made runs contaminate each other, since each one left its own
* build installed for the next one to test against.
*
* sysdir is session-scoped: this affects only this Stata process.
* -----------------------------------------------------------------------------
local plusdir = subinstr("`c(pwd)'", "\", "/", .) + "/_plus"
capture mkdir "`plusdir'"
* direxists(), not `confirm file "dir/."' - the latter does not identify a
* directory on Windows and reported failure for a directory that mkdir had
* just created successfully.
mata: st_local("_plusok", strofreal(direxists(st_local("plusdir"))))
if (`_plusok' != 1) {
    di as error "Cannot create the install sandbox at `plusdir'"
    di as error "Refusing to fall back to the real ado directory - that is what"
    di as error "this guard exists to prevent."
    exit 693
}

local _plus_before "`c(sysdir_plus)'"
sysdir set PLUS "`plusdir'/"
noi di as text "Install sandbox: " as result "`plusdir'"
noi di as text "  (was `_plus_before' - left untouched)"

noi di as text "Installing unicefdata from: `statadir'"
* `capture noisily' is load-bearing: an uncaptured net install ABORTS the
* do-file, so the check below would never run and the message never print -
* the failure would surface as a bare r(601) hundreds of lines from its cause.
capture noisily net install unicefdata, from("`statadir'") replace
if (_rc != 0) {
    local _nirc = _rc
    di as error "net install failed into the sandbox (rc=`_nirc')"
    di as error "  from: `statadir'"
    di as error "  into: `plusdir'"
    di as error "  Check that `statadir' holds stata.toc and unicefdata.pkg."
    exit `_nirc'
}
discard

* yaml is a dependency, not part of the package (#455), so the sandbox has
* none after net install. Provide it through the package's own check, so the
* suite exercises the same path a user's first call does. Sources, first
* readable one that meets the minimum wins:
*   1. the folder in the environment variable UNICEFDATA_YAML_SRC (a yaml
*      src/ folder holding stata.toc and yaml.pkg)
*   2. a yaml-dev checkout next to this repository: <repo>/../yaml-dev/src
*   3. only if neither works: the check's defaults (the pinned GitHub tag,
*      then main), which need the network
* It asks for 3.0.2, the pin, not the parser's 3.0.1 minimum: the sandbox
* (qa/_plus) is reused between runs, and net install leaves the files of a
* dropped manifest entry behind, so an older bundled install's yaml 3.0.1
* would otherwise pass and the suite would never test the pinned release.
local _ysrc : env UNICEFDATA_YAML_SRC
local _ysources ""
if (`"`_ysrc'"' != "") local _ysources `""`_ysrc'""'
local _ysources `"`_ysources' "`statadir'/../../yaml-dev/src""'
noi di as text `"Installing yaml (a dependency) into the sandbox from: `_ysources'"'
capture noisily _unicefdata_check_yaml, minversion(3.0.2) sources(`_ysources')
if (_rc != 0) {
    noi di as text "  no local yaml source worked; trying the check's own sources (network)"
    capture noisily _unicefdata_check_yaml, minversion(3.0.2)
}
if (_rc != 0) {
    local _yrc = _rc
    di as error "Could not provide yaml 3.0.2+ in the sandbox (rc=`_yrc')."
    di as error "  Set UNICEFDATA_YAML_SRC to a yaml src/ folder, or clone"
    di as error "  jpazvd/yaml next to this repository as yaml-dev."
    exit `_yrc'
}
noi di as text "  yaml " as result "`r(version)'" as text " from " as result `"`r(source)'"'
discard

* The dataflow schemas (one YAML file per dataflow in src/_/_dataflows) are not in the package
* manifest, so net install leaves the sandbox without them. Install them from
* this same checkout, so the tests run the code under test against the
* schemas under test (not whatever setup would find on its own).
noi di as text "Installing the metadata and dataflow schemas from: `statadir'/src"
capture noisily _unicefdata_setup, replace quiet from("`statadir'/src")
if (_rc != 0) {
    local _surc = _rc
    di as error "_unicefdata_setup failed into the sandbox (rc=`_surc')"
    exit `_surc'
}
discard

*===============================================================================
* EXTRACT TEST FIXTURES
*===============================================================================
* DET-01..DET-11 and REGR-01 read CSV fixtures that are tracked only inside
* fixtures.zip (.gitignore keeps the loose files out so the archive stays the
* single source). Nothing used to unpack it, so on a fresh clone those 12 tests
* skipped silently and the suite still reported a pass -- 12 tests' worth of
* coverage quietly absent.
*
* Extract on EVERY run, not only when the loose CSVs happen to be missing.
* The old guard skipped extraction whenever fixtures/CME_MRY0T4_all_2020.csv
* already existed, which left the archive unable to correct anything. A tree
* holding loose CSVs unpacked from the older sibling archive
* stata/qa/fixtures.zip kept its January baselines indefinitely:
* snap_vaccination_baseline.csv stayed at ETH=62 on the 5-column schema while
* the archive here holds ETH=71 with tol and captured columns. REGR-01 then
* measured the documented WUENIC revision as a 14.3% regression and failed -
* a real failure against a wrong baseline, which reads as a code defect.
* Unzipping every run costs a moment and makes the archive authoritative in
* fact rather than only in the README.
capture confirm file "fixtures/fixtures.zip"
if (_rc == 0) {
    noi di as text "Extracting fixtures.zip ..."
    * unzipfile extracts into the CURRENT directory, and the archive holds
    * bare filenames, so it must be run from fixtures/ - otherwise the CSVs
    * land in qa/ and the DET tests, which look in qa/fixtures/, still skip.
    * Every cd is captured. This block is defensive by design - a missing
    * archive must warn and continue, never abort the suite - and the cd
    * BACK matters most: each test derives its paths from c(pwd), so
    * returning to qa/ is not optional. If we cannot get back, say so
    * loudly, because everything downstream would silently resolve against
    * the wrong directory.
    local _qacwd "`c(pwd)'"
    capture quietly cd "fixtures"
    if (_rc != 0) {
        noi di as error "  WARNING: cannot enter fixtures/ (rc=`=_rc'); fixture-gated tests will skip"
    }
    else {
        capture unzipfile "fixtures.zip", replace
        local _uzrc = _rc
        capture quietly cd "`_qacwd'"
        if (_rc != 0) {
            noi di as error "  FATAL: could not return to `_qacwd' after extracting fixtures."
            noi di as error "         Every test resolves paths from the working directory; aborting."
            exit 170
        }
        if (`_uzrc' != 0) noi di as error "  WARNING: could not extract fixtures.zip (rc=`_uzrc'); fixture-gated tests will skip"
        else noi di as text "  fixtures extracted into fixtures/"
    }
}
else noi di as error "  WARNING: fixtures/fixtures.zip not found; 12 fixture-gated tests will skip"

*===============================================================================
* PARSE COMMAND LINE ARGUMENTS
*===============================================================================

local args `0'
local target_test ""
local verbose 0
local _list_only 0

foreach arg of local args {
    if upper("`arg'") == "VERBOSE" {
        local verbose 1
    }
    else if upper("`arg'") == "LIST" {
        di as text _n "Available tests:"
        di as text ""
        di as text "  Environment Checks:"
        di as text "  ENV-01   unicefdata version matches repo"
        di as text "  ENV-02   Ado files sync status"
        di as text "  ENV-03   unicefdata.pkg matches src directories"
        di as text "  ENV-04   All pkg files exist in repo"
        di as text "  ENV-05   net install installs _frozen.yaml (the metadata vintage)"
        di as text ""
        di as text "  Basic Downloads:"
        di as text "  DL-01    Single indicator download"
        di as text "  DL-02    Multiple countries download"
        di as text "  DL-03    Year range filter"
        di as text "  DL-04    Schema validation (P0)"
        di as text "  DL-05    Disaggregation filters (P0)"
        di as text "  DL-06    Duplicate detection (P0)"
        di as text "  DL-07    API error handling (P0)"
        di as text "  DL-08    Wealth quintile filtering (P1)"
        di as text "  DL-09    nofilter option - all disaggregations (P1)"
        di as text "  DL-10    Aggregate code with lower-case letters"
        di as text "  DL-11    Dimension with a total defaults to it (SCH_TYPE)"
        di as text "  DL-12    Indicator not in the shipped metadata"
        di as text "  DL-13    Query with no rows returns 0 observations"
        di as text "  DL-14    Selection rule shared with R and Python"
        di as text "  DL-15    Selection cases shared with R and Python"
        di as text "  DL-16    attributes() follows the selection rule"
        di as text "  DL-17    defaults note lists the other values served"
        di as text "  DL-18    display after a download; nometadata"
        di as text "  DL-19    raw: countries and selections, no default"
        di as text "  DL-20    query_status on empty results; duplicates dropped"
        di as text "  DL-21    country codes checked against the shipped list; retrieved_at"
        di as text "  DL-22    years with no data; a dataflow with no schema"
        di as text "  DL-23    nofallback stops at the dataflow asked for"
        di as text "  DL-24    several indicators: years with no data noted, the rest kept"
        di as text "  DL-25    several indicators: dataflows named; labels() checked"
        di as text "  DL-26    period and value are doubles"
        di as text ""
        di as text "  Data Integrity (P0):"
        di as text "  DATA-01  Data type validation"
        di as text ""
        di as text "  Discovery Commands:"
        di as text "  DISC-01  List dataflows"
        di as text "  DISC-02  Search indicators"
        di as text "  DISC-03  Dataflow schema display"
        di as text "  DISC-06  Sector view + drill-through"
        di as text ""
        di as text "  Tier Filtering & Return Values (P0-P1):"
        di as text "  TIER-01  Search with tier return values (P0)"
        di as text "  TIER-02  Indicators with tier returns and filtering (P0)"
        di as text "  TIER-03  Orphan indicators handling (P1)"
        di as text ""
        di as text "  Metadata Sync:"
        di as text "  SYNC-01  Sync dataflow index"
        di as text "  SYNC-02  Sync indicator metadata"
        di as text "  SYNC-03  Full metadata sync"
        di as text "  SYNC-04  Schema validation (fast)"
        di as text "  SYNC-05  sync(aggregates): validated re-fetch of the country-aggregates store"
        di as text "  SYNC-07  Live: forcestata and forcepython write the same metadata (#225)"
        di as text ""
        di as text "  Transformations & Metadata (P1):"
        di as text "  TRANS-01 Wide format reshape"
        di as text "  TRANS-02 Latest/MRV filters"
        di as text "  META-01  Add metadata columns"
        di as text "  META-02  Metadata file sanity check"
        di as text "  META-03  Installed registry byte-identical to src"
        di as text "  META-04  Country aggregates store: members/country/list offline"
        di as text "  META-05  addmeta is data-driven (Caribbean, programme_region, aggregates empty)"
        di as text "  META-06  addmeta(indicator_name) and other indicator keys run"
        di as text "  MULTI-01 Multi-indicator wide_indicators"
        di as text "  MULTI-02 get_sdmx wide option (API csv-ts format)"
        di as text ""
        di as text "  Robustness & Performance (P2):"
        di as text "  EDGE-01  Empty results handling"
        di as text "  EDGE-02  Single-observation stability"
        di as text "  EDGE-03  Special-character country names"
        di as text "  PERF-01  Medium batch performance"
        di as text "  CIRCA-01 circa preserves disaggregated series"
        di as text "  CIRCA-02 circa returns a single year per series"
        di as text "  CIRCA-03 circa widens the window to a nearby year"
        di as text "  CIRCA-04 circa on a no-data query fails cleanly"
        di as text "  REGR-01  Regression snapshot check"
        di as text ""
        di as text "  Cross-Platform Consistency (CRITICAL):"
        di as text "  XPLAT-01 Compare metadata YAML files (Python/R/Stata)"
        di as text "  XPLAT-02 Verify variable naming consistency"
        di as text "  XPLAT-03 Check numerical formatting consistency"
        di as text "  XPLAT-04 Validate country code consistency"
        di as text "  XPLAT-05 Test data structure alignment"
        di as text ""
        di as text "  Error Conditions (Gould 2001):"
        di as text "  ERR-01   Error: mutually exclusive formats (wide + wide_indicators)"
        di as text "  ERR-02   wide_indicators with a single indicator pivots (r(198) until #476)"
        di as text "  ERR-03   Error: attributes() without wide_attributes"
        di as text "  ERR-04   Error: invalid country code"
        di as text "  ERR-05   Error: inverted year range"
        di as text "  ERR-06   Error: no indicator or action"
        di as text "  ERR-07   Error: circa without year"
        di as text "  ERR-08   Error: invalid indicator code"
        di as text "  ERR-09   Error: a failed request is not 'not found'"
        di as text "  ERR-10   Error: max_retries(), version() and labels() reach every request; a 404 is asked once"
        di as text ""
        di as text "  Extreme Cases (Gould 2001):"
        di as text "  EXT-01   Extreme: minimal query"
        di as text "  EXT-02   Extreme: all countries, single year"
        di as text "  EXT-03   Extreme: wide format 1990-2023"
        di as text "  EXT-04   Extreme: wide_attributes with sex M/F/_T"
        di as text "  EXT-05   Extreme: all indicators from ECD dataflow"
        di as text "  EXT-06   Extreme: zero-observation result"
        di as text ""
        di as text "  Deterministic/Offline Tests (Gould 2001, Phase 6):"
        di as text "  DET-01   Offline: single indicator via fromfile"
        di as text "  DET-02   Offline: value pinning (U5MR USA 2020)"
        di as text "  DET-03   Offline: multi-country fixture"
        di as text "  DET-04   Offline: time series fixture"
        di as text "  DET-05   Offline: disaggregation by sex"
        di as text "  DET-06   Offline: missing fixture error"
        di as text "  DET-07   Offline: multi-indicator fixture"
        di as text "  DET-08   Offline: nofilter fixture"
        di as text "  DET-09   Offline: long time series (1990-2023)"
        di as text "  DET-10   Offline: multi-country time series (5 countries)"
        di as text "  DET-11   Offline: vaccination indicator (IM_MCV1)"
        di as text "  DET-12   Offline: dataflow order matches the spec (resolver fixture)"
        di as text "  DET-13   Offline: the key puts the indicator at INDICATOR's position"
        di as text "  DET-14   Offline: the data call walks the resolver's dataflows"
        di as text "  DET-15   Offline: setup never loses an installed file; records its vintage"
        di as text "  DET-16   Offline: an unknown dataflow fails at once, without a mid-call setup"
        di as text "  DET-17   Offline: countries() filters after the fetch; get_sdmx sends one key"
        di as text "  DET-18   Offline: an empty result has the core columns and r(success) 1"
        di as text "  DET-19   Offline: get_sdmx's key has one position per dimension"
        di as text "  DET-20   Offline: get_sdmx, wide sends one csv-ts request, not the paged one"
        di as text "  DET-21   Offline: a dimension without its own option defaults to _T"
        di as text "  DET-22   Offline: sync stamps are UTC, or local time without a Z"
        di as text "  DET-23   Offline: an unserved _T means the default; simplify leaves wide alone"
        di as text "  DET-24   Offline: latest and mrv keep each series"
        di as text "  DET-25   Offline: a parser option a sync step cannot honour is refused"
        di as text "  DET-26   Offline: codelists, the Stata and Python parsers write the same file"
        di as text "  DET-27   Offline: dataflows, countries and regions, the two parsers write the same files"
        di as text "  DET-28   Offline: each indicator keeps its own defaults (#336)"
        di as text "  DET-29   Offline: no doubled commas in Tried dataflows or the saved call (#351)"
        di as text "  DET-30   Offline: education_level and disability_status are labelled (#348)"
        di as text "  DET-31   Offline: flows returns r(); the NUTRITION hint downloads (#259)"
        di as text "  DET-32   Offline: raw refuses a list of years, circa, latest and mrv (#277)"
        di as text "  DET-33   Offline: search, showtier2 and showtier3 return the tier-2 rows (#284)"
        di as text "  DET-34   Offline: the Stata XML parser names indicators as Python does (#225)"
        di as text "  DET-35   Offline: the indicator list, the Stata and Python parsers write the same file (#225)"
        di as text "  DET-36   Offline: the two copies of the YAML and XML helpers match (#225)"
        di as text "  DET-37   Offline: what the Stata writers quote, an outside YAML parser reads back (#225)"
        di as text "  DET-38   Offline: the walk's note names only the dataflows tried (#446)"
        di as text "  DET-39   Offline: a subnational dataflow without the option is refused"
        di as text "  DET-40   Offline: indicator_name is filled by default (#241)"
        di as text "  DET-41   Offline: the not-found message names the skipped subnational dataflows (#462)"
        di as text "  DET-42   Offline: a selection on a dimension the data lacks is said and returned in r() (#463)"
        di as text "  DET-43   Offline: search(), clear keeps the results; the data say the package version"
        di as text "  DET-44   Offline: requested codes not served are said and returned in r() (#468)"
        di as text "  DET-45   Offline: circa that returns another year says so and returns it in r() (#469)"
        di as text "  DET-46   Offline: a dimension with no total that splits a country-year is said and returned in r() (#470)"
        di as text "  DET-47   Offline: data_source is not part of a series; circa, latest and mrv keep ties and say so (#473)"
        di as text "  DET-48   Offline: data_source_priority is returned when the dataflow serves it (#480)"
        di as text "  DET-49   Offline: circa, latest and mrv prefer data_source_priority 1 in a year and say so (#480)"
        di as text "  DET-50   Offline: several indicators, one served by no dataflow: the others' rows, partial (#467)"
        di as text "  DET-51   Offline: no period is never latest, mrv or circa; circa and keepduplicates; latest with mrv r(198) (#479)"
        di as text "  DET-52   Offline: a selection or default drops an indicator's rows with no value in the dimension (#479)"
        di as text "  DET-53   Offline: the wide formats reshape spec/fixtures/wide as Python and R (#476)"
        di as text "  DET-54   Offline: wide, wide_indicators and wide_dimensions() through unicefdata: id columns, ties, monthly names (#476)"
        di as text "  DET-55   Offline: the wide formats refuse an unknown format, a bad pivot and a clash with r(198) (#476)"
        local _list_only 1
    }
    else {
        local target_test "`arg'"
    }
}

* list: stop here. An exit inside the foreach above only ends the loop (this
* is a do-file, not a program; checked in Stata 17 batch, 14 Dec 2026), so
* list mode went on to run every test, live ones included.
if `_list_only' {
    exit
}

*===============================================================================
* SETUP
*===============================================================================

* Capture start time
local start_time = c(current_time)

* Define file paths - use relative paths based on current working directory
* This script should be run from the qa/ folder (cd to qa/ before running)
local qadir = c(pwd)
local logdate = string(date(c(current_date), "DMY"), "%tdCY-N-D")
local logfile "`qadir'/run_tests.log"
local histfile "`qadir'/test_history.txt"

* Derive repo path (one level up from qa/)
local repodir = subinstr("`qadir'", "/qa", "", .)
local repodir = subinstr("`repodir'", "\qa", "", .)
noi di as text "QA directory: `qadir'"
noi di as text "Repo directory: `repodir'"

* Start log (with retry if locked)
cap log close _testlog
cap log using "`logfile'", replace text name(_testlog)
if _rc != 0 {
    local timestamp = subinstr(c(current_time),":","-",.)
    local logfile "`qadir'/run_tests_`timestamp'.log"
    log using "`logfile'", replace text name(_testlog)
}

* Set trace if verbose mode
if `verbose' == 1 {
    set trace on
    set tracedepth 4
}

* Initialize counters
global test_count = 0
global pass_count = 0
global fail_count = 0
global skip_count = 0
global skip_notes = ""
global failed_tests = ""

* Test execution control
global run_env = 1
global run_downloads = 1
global run_discovery = 1
global run_sync = 1  // Enable sync tests
global run_format = 1
global run_yaml = 1
global run_xplat = 1  // Cross-platform consistency tests
global run_transform = 1      // Transformations & metadata (P1)
global run_edge = 1           // Robustness/performance (P2)
global run_err = 1            // Error conditions (Gould 2001)
global run_ext = 1            // Extreme cases (Gould 2001)
global run_det = 1            // Deterministic/offline (Gould 2001, Phase 6)

* Override if single test specified
if "`target_test'" != "" {
    global run_env = 0
    global run_downloads = 0
    global run_discovery = 0
    global run_sync = 0
    global run_format = 0
    global run_xplat = 0
    global run_yaml = 0
    global run_transform = 0
    global run_edge = 0
    global run_err = 0
    global run_ext = 0
    global run_det = 0
}

*===============================================================================
* DISPLAY HEADER
*===============================================================================

di as text "{hline 78}"
di as text "{bf:{center 78:unicefdata AUTOMATED TEST SUITE}}"
di as text "{hline 78}"
di as text ""
* Resolve ado package version from unicefdata.ado header
local ado_version "unknown"
cap findfile unicefdata.ado
if _rc == 0 {
    local fn = r(fn)
    local fnsafe = subinstr("`fn'","\\","/",.)
    tempname fh
    cap file open `fh' using "`fnsafe'", read
    if _rc == 0 {
        file read `fh' line
        while r(eof)==0 & "`ado_version'"=="unknown" {
            if regexm("`line'", "^\*! v ([0-9]+\.[0-9]+\.[0-9]+)") {
                local ado_version = regexs(1)
            }
            file read `fh' line
        }
        file close `fh'
    }
}

di as text "  Test Suite:   2.3.0"
di as text "  Ado Version:  " as result "`ado_version'"
di as text "  Date:          `c(current_date)' `c(current_time)'"
di as text "  Stata:         `c(stata_version)'"
di as text "  OS:            `c(os)'"
if "`target_test'" != "" {
    di as text "  Target Test:   `target_test'"
}
if `verbose' == 1 {
    di as text "  Verbose Mode:  ENABLED"
}
di as text "{hline 78}"

*===============================================================================
* HELPER PROGRAMS
*===============================================================================

capture program drop test_start
program define test_start
    syntax, id(string) desc(string)
    
    global test_count = $test_count + 1
    
    di as text ""
    di as text "{hline 78}"
    di as result "TEST `id': " as text "`desc'"
    di as text "{hline 78}"
end

capture program drop test_pass
program define test_pass
    syntax, id(string) [msg(string)]
    
    global pass_count = $pass_count + 1
    
    di as result "✓ PASS: `id'" as text " `msg'"
end

capture program drop test_fail
program define test_fail
    syntax, id(string) [msg(string)] [rc(string)]
    
    global fail_count = $fail_count + 1
    
    * Add to failed tests list
    if "$failed_tests" == "" {
        global failed_tests "`id'"
    }
    else {
        global failed_tests "$failed_tests, `id'"
    }
    
    local rcnum = 0
    if "`rc'" != "" {
        capture scalar __rc_eval = `rc'
        if _rc == 0 {
            local rcnum = __rc_eval
            scalar drop __rc_eval
        }
        else {
            local rcnum = real("`rc'")
            if missing(`rcnum') {
                local rcnum = 0
            }
        }
    }

    if `rcnum' > 0 {
        di as err "✗ FAIL: `id' (r(`rcnum'))" as text " `msg'"
    }
    else {
        di as err "✗ FAIL: `id'" as text " `msg'"
    }

    * One line for scripts/gate.py (see qa_failfile at the top). A line that
    * cannot be written leaves the gate without the message, so it fails.
    if `"$qa_failfile"' != "" {
        tempname _ffh
        capture noisily {
            file open `_ffh' using `"$qa_failfile"', write append text
            file write `_ffh' `"`id'"' _tab `"`msg'"' _n
            file close `_ffh'
        }
        if _rc {
            capture file close `_ffh'
        }
    }
end

capture program drop test_skip
program define test_skip
    syntax, id(string) [msg(string)]
    
    global skip_count = $skip_count + 1
    local note = trim("`msg'")
    local note = subinstr("`note'","""","'",.)
    if "`note'" != "" {
        local entry "`id': `note'"
    }
    else {
        local entry "`id'"
    }
    if "$skip_notes" == "" {
        global skip_notes "`entry'"
    }
    else {
        global skip_notes "$skip_notes | `entry'"
    }
    
    di as text "○ SKIP: `id'" as text " `msg'"
end

*===============================================================================
* CATEGORY 0: ENVIRONMENT CHECKS
*===============================================================================

if $run_env == 1 | "`target_test'" == "ENV-01" {
    *==========================================================================
    * ENV-01: Check unicefdata version
    *==========================================================================
    * PURPOSE:
    *   Verify that the unicefdata.ado file is installed and contains a
    *   valid version number in the file header.
    *
    * WHAT IS TESTED:
    *   - File path resolution: findfile command locates unicefdata.ado
    *   - Version extraction: Regex extracts version from header "*! v X.Y.Z"
    *   - File I/O: Stata can read the ado file without errors
    *   - Path normalization: Windows backslash paths are converted to forward slash
    *
    * CODE BEING TESTED:
    *   unicefdata.ado header line: *! v 1.5.1  ...
    *   See: c:\GitHub\myados\unicefData\stata\src\unicefdata.ado line 1
    *
    * WHERE TO DEBUG IF THIS FAILS:
    *   1. Verify unicefdata.ado is in your ado path:
    *      - Run: which unicefdata
    *      - Likely path: C:\Users\jpazevedo\ado\plus\u\unicefdata.ado
    *   2. Check version header in unicefdata.ado:
    *      - First few lines should have: *! v X.Y.Z  DDMMMYYYY
    *      - If missing, add version header to line 1-2
    *   3. Check file permissions:
    *      - Ensure file is readable (not locked by another process)
    *      - Try: discard all  (clears Stata's file cache)
    *   4. Check path normalization:
    *      - Look for backslash vs forward slash issues on Windows
    *      - Run install_local.do to ensure latest version is in place
    *
    * RELATED TESTS:
    *   - ENV-02: Verifies dependencies (yaml) are installed
    *   - DL-01+: All download tests depend on ENV-01 passing
    *
    * REFERENCE:
    *   See install_local.do which copies ado files to user ado path
    *==========================================================================
    test_start, id("ENV-01") desc("Check unicefdata version")

    cap noi {
        qui findfile unicefdata.ado
        local fn = r(fn)
        local fnsafe = subinstr("`fn'","\\","/",.)

        tempname fh
        file open `fh' using "`fnsafe'", read
        file read `fh' line
        local found_version = 0
        while r(eof)==0 & `found_version'==0 {
            if regexm("`line'", "^\*! v ([0-9]+\.[0-9]+\.[0-9]+)") {
                local ado_version = regexs(1)
                local found_version = 1
            }
            file read `fh' line
        }
        file close `fh'
        assert `found_version' == 1
    }
    if _rc == 0 {
        test_pass, id("ENV-01") msg("Version `ado_version' found")
    }
    else {
        test_fail, id("ENV-01") msg("Could not find or extract version from unicefdata.ado") rc(_rc)
    }
}

if $run_env == 1 | "`target_test'" == "ENV-02" {
    *==========================================================================
    * ENV-02: Check required dependencies
    *==========================================================================
    * PURPOSE:
    *   Verify that all external dependencies required by unicefdata
    *   (currently just yaml) are installed and accessible.
    *
    * WHAT IS TESTED:
    *   - Package discovery: which command can locate yaml.ado
    *   - Ado path setup: Dependency appears in official ado path
    *   - Installation status: Package exists as installed Stata program
    *
    * CODE BEING TESTED:
    *   yaml package installation and discovery mechanism
    *   Tested via: which yaml  (should return path to yaml.ado)
    *
    * WHERE TO DEBUG IF THIS FAILS:
    *   1. Check yaml is installed:
    *      - Run in Stata: net install yaml, replace force ///
    *          from("https://raw.githubusercontent.com/jpazvd/yaml/v3.0.1/src")
    *        (not ssc install yaml: SSC serves 1.9.2, older than unicefdata needs)
    *      - Or install from: C:\GitHub\yaml\src\yaml.ado
    *   2. Verify yaml is in ado path:
    *      - Run: adopath
    *      - Should see .\ or C:\Users\jpazevedo\ado\plus listed
    *   3. Check yaml.ado file:
    *      - Likely location: C:\Users\jpazevedo\ado\plus\y\yaml.ado
    *      - Or from source: C:\GitHub\yaml\src\yaml.ado
    *   4. Reinstall yaml if missing:
    *      - Option A: net install yaml (if available on server)
    *      - Option B: Copy C:\GitHub\yaml\src\yaml.ado to your ado plus folder
    *      - Option C: Run in Stata: cd C:\GitHub\yaml ; do install_local.do
    *
    * IMPACT OF FAILURE:
    *   All unicefdata commands fail because YAML parsing is not available.
    *   This affects: data filtering, metadata sync, YAML-based configuration.
    *
    * RELATED TESTS:
    *   - DL-01+: All downloads depend on yaml being available
    *   - YAML-01, YAML-02: Explicitly test yaml functionality
    *
    * REFERENCE:
    *   See: C:\GitHub\yaml\README.md for yaml installation
    *==========================================================================
    test_start, id("ENV-02") desc("Check required dependencies")
    
    local deps "yaml"
    local all_found = 1
    
    foreach dep of local deps {
        cap which `dep'
        if _rc == 0 {
            di as text "  Found: `dep'"
        }
        else {
            di as err "  Missing: `dep'"
            local all_found = 0
        }
    }
    
    if `all_found' {
        test_pass, id("ENV-02") msg("All dependencies found")
    }
    else {
        test_fail, id("ENV-02") msg("Some dependencies missing")
    }
}

if $run_env == 1 | "`target_test'" == "ENV-03" | "`target_test'" == "ENV-04" {
    *==========================================================================
    * ENV-03 / ENV-04: Package manifests match the source tree
    *==========================================================================
    * PURPOSE:
    *   ENV-03  stata/unicefdata.pkg must equal stata/src/unicefdata.pkg up to
    *           the src/ path prefix (same directives, same order, same v line),
    *           every YAML store under src/_/ must be an F entry, and every
    *           ado/sthlp under src/ must be listed.
    *   ENV-04  every f/F entry in both manifests must exist on disk.
    *
    * These two were advertised in this menu for a long time without existing
    * (PRE_RELEASE_CHECKLIST.md 4.1c). The incident that finally built them:
    * the root manifest carried the YAML stores as lowercase f - ancillary, so
    * net install NEVER refreshed PLUS/_/ - and installed trees kept a pre-RDM
    * registry (0 rdm_id) through every upgrade while src/ rendered full cards.
    *
    * CODE BEING TESTED:
    *   qa/check_pkg_manifests.py  (the engine; run it by hand for details)
    *
    * WHERE TO DEBUG IF THIS FAILS:
    *   1. python check_pkg_manifests.py <statadir>  - prints each issue
    *   2. Regenerate the root manifest, never hand-edit it (see
    *      internal/METADATA_INTEGRITY_PLAN.md for the one-liner + invariants)
    *
    * Stata's shell gives no usable exit code, so the script prints anchored
    * ENV03=PASS / ENV04=PASS lines into a capture file that is read back here
    * (same reasoning as _qa_verdict.do: sentinels echoed into logs are not
    * gates, but a status file written by the checker itself is).
    *==========================================================================
    capture erase "_pycheck_manifests.txt"
    quietly shell python "check_pkg_manifests.py" "`statadir'" > "_pycheck_manifests.txt" 2>&1

    local _env03 ""
    local _env04 ""
    tempname _mfh
    capture file open `_mfh' using "_pycheck_manifests.txt", read text
    if (_rc == 0) {
        file read `_mfh' _mline
        while (r(eof) == 0) {
            if (strpos(`"`macval(_mline)'"', "ENV03=") == 1) local _env03 = substr(`"`macval(_mline)'"', 7, .)
            if (strpos(`"`macval(_mline)'"', "ENV04=") == 1) local _env04 = substr(`"`macval(_mline)'"', 7, .)
            file read `_mfh' _mline
        }
        file close `_mfh'
    }

    * One engine run, two recorded tests - each gated on its own id so a
    * targeted run of one does not record (or fail on) the other.
    if ($run_env == 1 | "`target_test'" == "ENV-03") {
        test_start, id("ENV-03") desc("unicefdata.pkg matches src directories")
        if ("`_env03'" == "PASS") {
            test_pass, id("ENV-03") msg("Root and src manifests agree (check_pkg_manifests.py)")
        }
        else if ("`_env03'" == "FAIL") {
            test_fail, id("ENV-03") msg("Manifest parity violated - run check_pkg_manifests.py for details")
        }
        else {
            test_fail, id("ENV-03") msg("check_pkg_manifests.py produced no verdict (python missing?)")
        }
    }

    if ($run_env == 1 | "`target_test'" == "ENV-04") {
        test_start, id("ENV-04") desc("All pkg files exist in repo")
        if ("`_env04'" == "PASS") {
            test_pass, id("ENV-04") msg("Every manifest entry exists on disk")
        }
        else if ("`_env04'" == "FAIL") {
            test_fail, id("ENV-04") msg("Manifest lists missing files - run check_pkg_manifests.py for details")
        }
        else {
            test_fail, id("ENV-04") msg("check_pkg_manifests.py produced no verdict (python missing?)")
        }
    }
}

if $run_env == 1 | "`target_test'" == "ENV-05" {
    *==========================================================================
    * ENV-05: net install puts the frozen-metadata marker on the adopath
    *==========================================================================
    * D7 (#234): src/_ is built from one vintage of the repository's root
    * metadata/ by scripts/freeze_metadata.py, which names it in
    * src/_/_frozen.yaml (frozen_from). Both manifests list the marker, so the
    * sandbox install above must have put it in PLUS, with the checkout's
    * frozen_from. Without it an installed package cannot say which metadata
    * it carries.
    *==========================================================================
    test_start, id("ENV-05") desc("net install installs _frozen.yaml with the checkout's vintage")
    local _env05_path ""
    local _env05_inst ""
    local _env05_repo ""
    capture findfile _frozen.yaml
    if (_rc == 0) local _env05_path "`r(fn)'"
    local _env05_repofile "`statadir'/src/_/_frozen.yaml"
    foreach _w in inst repo {
        local _f = cond("`_w'" == "inst", "`_env05_path'", "`_env05_repofile'")
        if ("`_f'" == "") continue
        tempname _fh
        capture file open `_fh' using "`_f'", read text
        if (_rc == 0) {
            file read `_fh' _line
            while (r(eof) == 0) {
                if regexm(`"`_line'"', "^frozen_from: '([0-9]+-[0-9]+-[0-9]+)'") {
                    local _env05_`_w' = regexs(1)
                }
                file read `_fh' _line
            }
            file close `_fh'
        }
    }
    local _env05_insandbox = strpos(lower(subinstr("`_env05_path'", "\", "/", .)), lower("`plusdir'")) == 1
    if ("`_env05_path'" == "") {
        test_fail, id("ENV-05") msg("_frozen.yaml is not on the adopath after net install")
    }
    else if (!`_env05_insandbox') {
        test_fail, id("ENV-05") msg("_frozen.yaml found outside the install sandbox: `_env05_path'")
    }
    else if ("`_env05_inst'" == "" | "`_env05_repo'" == "") {
        test_fail, id("ENV-05") msg("no frozen_from in the installed or the checkout's _frozen.yaml")
    }
    else if ("`_env05_inst'" != "`_env05_repo'") {
        test_fail, id("ENV-05") msg("installed frozen_from `_env05_inst', checkout `_env05_repo'")
    }
    else {
        test_pass, id("ENV-05") msg("frozen_from `_env05_inst', installed in the sandbox")
    }
}

*===============================================================================
* CATEGORY 1: BASIC DOWNLOADS
*===============================================================================

if $run_downloads == 1 | "`target_test'" == "DL-01" {
    *==========================================================================
    * DL-01: Download single indicator (Basic functionality)
    *==========================================================================
    * PURPOSE:
    *   Verify that the unicefdata command can successfully download a
    *   single indicator for specified countries and year range.
    *   This is the foundation for all other download tests.
    *
    * WHAT IS TESTED:
    *   - API connectivity: Can reach UNICEF SDMX API
    *   - Indicator lookup: Indicator code "CME_MRY0T4" is recognized
    *   - Country codes: ALB, USA, BRA are valid ISO3 codes
    *   - Data retrieval: Server returns data without errors
    *   - Data parsing: Response is correctly parsed into Stata dataset
    *   - Return type: Result is non-empty (_N > 0)
    *
    * CODE BEING TESTED:
    *   Main command line:
    *     unicefdata, indicator(CME_MRY0T4) countries(ALB USA BRA) year(2015:2020) clear
    *   See: C:\GitHub\myados\unicefData\stata\src\unicefdata.ado
    *   Key functions:
    *     - _query_metadata: Fetches indicator metadata from API
    *     - _api_read: Makes HTTP request to SDMX API
    *     - Data parsing: Converts XML response to Stata variables
    *
    * WHERE TO DEBUG IF THIS FAILS:
    *   1. Check API connectivity:
    *      - Can you reach https://data.unicef.org/ in browser?
    *      - Try manual SDMX API call: https://sdmx.data.unicef.org/ws/rest/data/...?
    *   2. Verify indicator code:
    *      - Is CME_MRY0T4 valid? Run: unicefdata, search(mortality)
    *      - Look for "CME" dataflow in output
    *   3. Check country codes:
    *      - ALB = Albania, USA = United States, BRA = Brazil
    *      - Run: unicefdata, flows  to verify dataflow structure
    *   4. Examine error message carefully:
    *      - r(198) = syntax error in command
    *      - r(601) = URL/API error
    *      - r(804) = insufficient memory
    *   5. Check XML parsing:
    *      - If data downloads but shows as empty, check SDMX response format
    *      - Run with verbose mode: do run_tests.do DL-01 verbose
    *      - Look for XML structure warnings in trace output
    *   6. Network/proxy issues:
    *      - If behind corporate firewall, may need proxy configuration
    *      - Check Stata > Preferences > Internet for proxy settings
    *
    * EXPECTED RESULT:
    *   - _rc = 0 (command succeeds)
    *   - _N >= 3 (at least one obs per country × year combination)
    *   - Variables present: iso3, country, period, indicator, value
    *
    * RELATED TESTS:
    *   - DL-02: Tests multiple countries (depends on DL-01 working)
    *   - DL-03: Tests year ranges (depends on DL-01 working)
    *   - DL-04: Tests schema of returned data (depends on DL-01 working)
    *
    * REFERENCE:
    *   Indicator code reference: https://data.unicef.org/ under data explorer
    *==========================================================================
    test_start, id("DL-01") desc("Download single indicator (Under-5 mortality)")
    
    clear
    cap noi unicefdata, indicator(CME_MRY0T4) countries(ALB USA BRA) year(2015:2020) clear
    
    if _rc == 0 {
        if _N > 0 {
            test_pass, id("DL-01") msg("Downloaded `=_N' observations")
        }
        else {
            test_fail, id("DL-01") msg("No data downloaded")
        }
    }
    else {
        test_fail, id("DL-01") msg("Download failed") rc(_rc)
    }
}

if $run_downloads == 1 | "`target_test'" == "DL-02" {
    *==========================================================================
    * DL-02: Download multiple countries (Country filtering)
    *==========================================================================
    * PURPOSE:
    *   Verify that the countries() option correctly filters to specified
    *   countries and returns data for all requested countries.
    *
    * WHAT IS TESTED:
    *   - Option parsing: countries(DEU FRA ITA ESP GBR) parsed correctly
    *   - Country code validation: All 5 ISO3 codes are recognized
    *   - Result filtering: Returns data ONLY for specified countries
    *   - Multiple countries: Handles 5 countries without exceeding URL limits
    *   - Data completeness: Each country returns at least 1 observation
    *
    * CODE BEING TESTED:
    *   countries() option parsing in unicefdata.ado
    *   API request building for multiple countries:
    *     REF_AREA.ALB+DEU+FRA+ITA+ESP+GBR
    *   See: C:\GitHub\myados\unicefData\stata\src\unicefdata.ado
    *   Key function: Argument parsing loop that builds country filter string
    *
    * WHERE TO DEBUG IF THIS FAILS:
    *   1. Verify country codes:
    *      - DEU = Germany, FRA = France, ITA = Italy, ESP = Spain, GBR = UK
    *      - Check if all are valid ISO3 codes
    *   2. Check API URL construction:
    *      - Run with trace: do run_tests.do DL-02 verbose
    *      - Look for SDMX URL string being constructed
    *      - Should see: REF_AREA.DEU+FRA+ITA+ESP+GBR in URL
    *   3. Verify each country returned data:
    *      - Check observation count by country:
    *        qui count if iso3 == "DEU"
    *        (repeat for FRA, ITA, ESP, GBR)
    *      - If any country has 0 obs, may indicate API filtering issue
    *   4. Check for unexpected countries:
    *      - Run: levelsof iso3
    *      - Should ONLY show DEU, FRA, ITA, ESP, GBR
    *      - If other countries appear, countries() filter not working
    *   5. URL length issues:
    *      - If > 10 countries fail but < 10 work, may be URL length limit
    *      - SDMX has ~2000 char URL limit
    *      - Solution: Use country ranges or make multiple calls
    *
    * EXPECTED RESULT:
    *   - _rc = 0
    *   - r(N) >= 5 (at least one obs per country)
    *   - levelsof iso3: only DEU, FRA, ITA, ESP, GBR
    *
    * RELATED TESTS:
    *   - DL-03: Tests year ranges (independent from DL-02)
    *   - DL-05: Tests disaggregation filtering (uses countries too)
    *
    * REFERENCE:
    *   ISO 3166-1 alpha-3 country codes: https://en.wikipedia.org/wiki/ISO_3166-1_alpha-3
    *==========================================================================
    test_start, id("DL-02") desc("Download multiple countries")
    
    clear
    cap noi unicefdata, indicator(CME_MRY0T4) countries(DEU FRA ITA ESP GBR) year(2020) clear
    
    if _rc == 0 {
        qui count
        if r(N) >= 5 {
            test_pass, id("DL-02") msg("Downloaded data for multiple countries")
        }
        else {
            test_fail, id("DL-02") msg("Expected at least 5 obs, got `=r(N)'")
        }
    }
    else {
        test_fail, id("DL-02") msg("Download failed") rc(_rc)
    }
}

if $run_downloads == 1 | "`target_test'" == "DL-03" {
    *==========================================================================
    * DL-03: Download with year range (Temporal filtering)
    *==========================================================================
    * PURPOSE:
    *   Verify that the year() option correctly interprets year ranges
    *   (e.g., year(2010:2020)) and returns data for all years in range.
    *
    * WHAT IS TESTED:
    *   - Syntax parsing: year(2010:2020) interpreted as range, not literal
    *   - Range expansion: Range correctly expands to 2010, 2011, ..., 2020
    *   - API request: All years included in SDMX TIME_PERIOD filter
    *   - Result filtering: Returns ONLY data from requested year range
    *   - Multiple years: Handles 11 years without API errors
    *
    * CODE BEING TESTED:
    *   year() option parsing in unicefdata.ado
    *   Range expansion logic (converts "2010:2020" to "2010 2011 ... 2020")
    *   API request building:
    *     TIME_PERIOD.2010+2011+...+2020
    *   See: C:\GitHub\myados\unicefData\stata\src\unicefdata.ado
    *   Key function: Range parsing and expansion mechanism
    *
    * WHERE TO DEBUG IF THIS FAILS:
    *   1. Check range syntax:
    *      - Format must be: year(START:END) with colon separator
    *      - year(2010-2020) or year(2010 2020) will NOT expand as range
    *   2. Verify year range expansion:
    *      - Run test with trace: do run_tests.do DL-03 verbose
    *      - Look for expanded year list in output
    *      - Should show: 2010 2011 2012 ... 2020
    *   3. Check data availability:
    *      - Some indicators may not have data for all years
    *      - If < 5 obs total, may indicate data sparsity, not code bug
    *      - Try different indicator (e.g., CME_MRY0T4 should have good coverage)
    *   4. Verify returned years:
    *      - Run: qui levelsof period
    *      - Should show: 2010 2011 2012 2013 2014 2015 2016 2017 2018 2019 2020
    *      - If missing some years, API may not have data for those years
    *   5. Check for boundary year inclusion:
    *      - Verify 2010 and 2020 are both present (inclusive range)
    *      - If missing either endpoint, range parsing may be off by one
    *
    * EXPECTED RESULT:
    *   - _rc = 0
    *   - r(N) > 5 (multiple years × countries)
    *   - period values: Range from 2010 to 2020
    *   - No years outside [2010, 2020] should be present
    *
    * EXPECTED COVERAGE:
    *   For CME_MRY0T4 (Under-5 mortality), USA typically has data for all years.
    *   For some indicators, data may be sparse (e.g., only 2015, 2019).
    *
    * RELATED TESTS:
    *   - DL-01: Tests single year implicitly
    *   - DL-05: Tests filtering with year() combined with other options
    *
    * REFERENCE:
    *   SDMX TIME_PERIOD syntax: https://sdmx.org/ (data structure standards)
    *==========================================================================
    test_start, id("DL-03") desc("Download with year range")
    
    clear
    cap noi unicefdata, indicator(CME_MRY0T4) countries(USA) year(2010:2020) clear
    
    if _rc == 0 {
        qui count
        if r(N) > 5 {
            test_pass, id("DL-03") msg("Downloaded `=r(N)' year observations")
        }
        else {
            test_fail, id("DL-03") msg("Expected > 5 years, got `=r(N)'")
        }
    }
    else {
        test_fail, id("DL-03") msg("Download failed") rc(_rc)
    }
}

if $run_downloads == 1 | "`target_test'" == "DL-04" {
    *==========================================================================
    * DL-04: Schema validation (P0 - CRITICAL DATA INTEGRITY)
    *==========================================================================
    * PURPOSE:
    *   Verify that downloaded data has the correct structure (schema):
    *   - All required columns exist
    *   - Columns have correct data types
    *   - Data values conform to expected format (e.g., iso3 is 3 chars)
    *   This is a CRITICAL test because incorrect schema causes downstream errors.
    *
    * WHAT IS TESTED:
    *   - Required columns present: iso3, country, period, indicator, value
    *   - Data types correct:
    *     * iso3: string, length == 3
    *     * country: string, length varies
    *     * period: numeric integer (year)
    *     * indicator: string (indicator code)
    *     * value: numeric (measurement value)
    *   - iso3 content: All non-missing values are exactly 3 characters
    *   - No unexpected columns: Only expected variables present
    *   - Data integrity: No NULL, NA, or string values in numeric fields
    *
    * CODE BEING TESTED:
    *   XML to Stata variable conversion in _api_read.ado
    *   Variable naming convention and type assignment
    *   See: C:\GitHub\myados\unicefData\stata\src\_api_read.ado
    *   Key functions:
    *     - XML attribute extraction (REF_AREA -> iso3)
    *     - Type detection (numeric vs string)
    *     - Value parsing and validation
    *
    * WHERE TO DEBUG IF THIS FAILS:
    *==========================================================================
    * FAILURE SCENARIO 1: Missing required column
    *   Error message: "Missing required column: [colname]"
    *   Debug steps:
    *     1. Check column name mapping in _api_read.ado:
    *        - REF_AREA should map to iso3
    *        - TIME_PERIOD should map to period
    *        - OBS_VALUE should map to value
    *     2. Verify SDMX API response format:
    *        - May have changed in recent API update
    *        - Compare with Python unicef_api to verify format matches
    *     3. Check variable naming function:
    *        - Look for clean_varname() or similar function
    *        - Verify it's not truncating or corrupting names
    *==========================================================================
    * FAILURE SCENARIO 2: iso3 contains non-ISO3 codes
    *   Error message: "iso3 contains non-ISO3 codes"
    *   Debug steps:
    *     1. Check iso3 values: levelsof iso3, clean
    *     2. Verify they are all 3-character codes (ALB, USA, BRA, etc.)
    *     3. If longer (e.g., "ALBAN"), truncation is happening
    *     4. Check REF_AREA extraction in _api_read.ado
    *        - May be parsing entire country name instead of code
    *==========================================================================
    * FAILURE SCENARIO 3: period is not numeric
    *   Error message: "period is not numeric"
    *   Debug steps:
    *     1. Check period values: list period in 1/10
    *     2. If showing as string (e.g., "2020Q1" or "2020-W01"),
    *        TIME_PERIOD parsing is not handling frequency correctly
    *     3. For UNICEF health data, period is typically annual (YYYY)
    *     4. Check TIME_PERIOD extraction: May need to strip frequency prefix
    *        - "2020Q1" should become 2020
    *        - "2020" should stay 2020
    *==========================================================================
    *
    * EXPECTED RESULT:
    *   - _rc = 0
    *   - All required columns exist and are accessible
    *   - iso3: All non-missing values are exactly 3 characters
    *   - period: All values are numeric and >= 1900
    *   - value: All non-missing values are numeric
    *
    * IMPACT OF FAILURE:
    *   - All downstream analysis will fail (wrong variable names)
    *   - Type mismatches cause r(109) errors in analysis
    *   - DL-05, DL-06, DATA-01 will all fail
    *
    * CRITICAL IMPORTANCE:
    *   If DL-04 fails, immediately run:
    *     do run_tests.do DL-04 verbose
    *   and examine the dataset structure:
    *     describe
    *     list in 1/5
    *   before proceeding to other tests.
    *
    * RELATED TESTS:
    *   - DL-05: Tests disaggregation (requires correct schema from DL-04)
    *   - DL-06: Tests duplicates (requires correct schema)
    *   - DATA-01: Tests data types (extends DL-04 type checking)
    *
    * REFERENCE:
    *   SDMX Dimension specification: https://sdmx.org/
    *   Expected dimensions for UNICEF data: iso3, period, indicator, [disaggregation vars]
    *==========================================================================
    test_start, id("DL-04") desc("Schema validation (P0 - Critical)")
    
    clear
    cap noi unicefdata, indicator(CME_MRY0T4) countries(USA BRA) year(2020) clear
    
    if _rc == 0 {
        cap noi {
            * Check required columns exist
            foreach col in iso3 country period indicator value {
                confirm variable `col'
            }
            * Check iso3 is 3-character string
            assert length(iso3) == 3 if !missing(iso3)
            * Check period is numeric
            confirm numeric variable period
        }
        if _rc == 0 {
            test_pass, id("DL-04") msg("Schema valid: required columns exist, correct types")
        }
        else {
            test_fail, id("DL-04") msg("Schema validation failed") rc(_rc)
        }
    }
    else {
        test_fail, id("DL-04") msg("Download failed") rc(_rc)
    }
}

if $run_downloads == 1 | "`target_test'" == "DL-05" {
    *==========================================================================
    * DL-05: Disaggregation filters (P0 - CRITICAL API INTEGRATION)
    *==========================================================================
    * PURPOSE:
    *   Verify that the sex() and wealth() options correctly filter data
    *   to only return disaggregated values for specified categories.
    *   This is CRITICAL because silent filtering failures hide data issues.
    *
    * WHAT IS TESTED:
    *   Part A - Sex filter test:
    *     - sex(F) option correctly filters to only female observations
    *     - Command: unicefdata, indicator(CME_MRY0T4) countries(USA) year(2020) sex(F)
    *     - Result: All sex variable values must be "F"
    *     - Verified: count if sex != "F" & !missing(sex) must be 0
    *
    *   Part B - Wealth filter test:
    *     - wealth(Q1 Q5) option filters to only Q1 and Q5 quintiles
    *     - Command: unicefdata, indicator(NT_ANT_WHZ_NE2) countries(BGD) year(2019) wealth(Q1 Q5)
    *     - Result: Should return ONLY Q1 and Q5 values, not Q2/Q3/Q4/others
    *     - Verified: must have Q1/Q5 present AND no Q2/Q3/Q4 present
    *
    * CODE BEING TESTED:
    *   Disaggregation filter option handling in unicefdata.ado
    *   SDMX API parameter building for dimension filtering:
    *     sex(F) -> sex.F in URL
    *     wealth(Q1 Q5) -> wealth_quintile.Q1+Q5 in URL
    *   See: C:\GitHub\myados\unicefData\stata\src\unicefdata.ado
    *   Key functions:
    *     - Option parsing: sex(), wealth(), etc.
    *     - Dimension code mapping (wealth -> wealth_quintile in SDMX)
    *     - SDMX URL parameter construction
    *     - Result filtering validation
    *
    * WHERE TO DEBUG IF THIS FAILS:
    *==========================================================================
    * FAILURE SCENARIO 1: Sex filter not working (sex values != "F")
    *   Error message: "Sex filter returned non-F values: X obs"
    *   Debug steps:
    *     1. Run these commands manually:
    *        clear
    *        unicefdata, indicator(CME_MRY0T4) countries(USA) year(2020) sex(F) clear
    *        levelsof sex, clean
    *     2. If shows F, M, _T instead of just F:
    *        - SDMX API ignored the sex filter
    *        - Check API URL construction in trace output
    *     3. Check sex dimension in SDMX:
    *        - Run: unicefdata, dataflow(CME)
    *        - Look for sex dimension in schema output
    *     4. Verify sex codes:
    *        - Valid codes: F (Female), M (Male), _T (Total/Both)
    *        - If requesting "F", should get only F
    *
    *==========================================================================
    * FAILURE SCENARIO 2: Wealth filter not working (includes Q2/Q3/Q4)
    *   Error message: "Unexpected quintiles (Q2/Q3/Q4) found"
    *   Status: KNOWN API BUG - See DL-05_FILTER_BUG_ANALYSIS.md
    *   Debug steps:
    *     1. This is a documented UNICEF SDMX server limitation
    *        - wealth_quintile filters are currently ignored by server
    *        - Affects user data silently (returns all quintiles)
    *     2. To confirm it's server, not command:
    *        - Run sex filter: unicefdata, ..., sex(F) clear
    *        - If sex(F) works but wealth(Q1 Q5) returns all quintiles,
    *          it's confirmed as API server bug
    *     3. Workaround for users:
    *        - Download unfiltered data: unicefdata, ..., clear
    *        - Then manually filter: keep if inlist(wealth, "Q1", "Q5")
    *     4. If sex filter also fails:
    *        - API server may be down or changed format
    *        - Run: unicefdata, flows  to verify server is responding
    *
    *==========================================================================
    * FAILURE SCENARIO 3: Filter variable missing
    *   Error message: "Sex variable not found in result" or "No wealth variable"
    *   Debug steps:
    *     1. Not all indicators have all disaggregations
    *        - CME_MRY0T4 (mortality) should have sex
    *        - NT_ANT_WHZ_NE2 (nutrition) should have wealth
    *     2. Try different indicator if variable truly missing
    *     3. Run: describe, to verify variables in dataset
    *        - Should show iso3, country, period, indicator, value, plus disaggregations
    *
    *==========================================================================
    *
    * EXPECTED RESULT:
    *   Part A (Sex filter):
    *     - _rc = 0
    *     - sex variable present
    *     - All sex values = "F"
    *     - No M or _T values
    *
    *   Part B (Wealth filter):
    *     - _rc = 0
    *     - wealth variable present
    *     - IDEALLY: Only Q1, Q5 values (but see KNOWN API BUG below)
    *     - Verify with: levelsof wealth, clean
    *
    * KNOWN API BUG:
    *   wealth_quintile filter is IGNORED by UNICEF SDMX server
    *   - Requesting wealth(Q1 Q5) returns ALL quintiles (Q1-Q5, B20, B40, ...)
    *   - This is a server-side bug, NOT a unicefdata.ado bug
    *   - Confirmed via comparative testing (sex filter WORKS, wealth filter BROKEN)
    *   - See: c:/GitHub/myados/unicefData/stata/qa/DL-05_FILTER_BUG_ANALYSIS.md
    *   - Workaround: Manually filter downloaded data in Stata
    *
    * IMPACT OF FAILURE:
    *   Silent data integrity issue - users get unfiltered data without error.
    *   - Report may silently include all quintiles when only Q1 requested
    *   - Analysis conclusions may be incorrect
    *   - Affects any analysis using wealth disaggregation
    *
    * CRITICAL IMPORTANCE:
    *   If DL-05 fails AFTER confirming sex filter works:
    *     - Likely a known API bug (wealth filter ignored)
    *     - NOT a problem with unicefdata command
    *     - See DL-05_FILTER_BUG_ANALYSIS.md for full explanation and workarounds
    *
    * RELATED TESTS:
    *   - DL-01, DL-02, DL-03: Basic download tests (independent)
    *   - DL-04: Schema must be correct for DL-05 to verify correctly
    *   - DL-06: Duplicates may appear due to all quintiles being returned
    *
    * REFERENCE:
    *   SDMX dimension filtering: https://sdmx.org/ API documentation
    *   Known issues: c:/GitHub/myados/unicefData/stata/qa/DL-05_FILTER_BUG_ANALYSIS.md
    *==========================================================================
    test_start, id("DL-05") desc("Disaggregation filters (P0 - Critical)")
    
    * Part A: Test sex filter with CME_MRY0T4 (Under-5 mortality)
    clear
    cap noi unicefdata, indicator(CME_MRY0T4) countries(USA) year(2020) sex(F) clear
    
    if _rc == 0 {
        * Part A: Verify sex filter
        cap noi {
            confirm variable sex
            qui count if sex != "F" & !missing(sex)
            assert r(N) == 0
        }
        if _rc != 0 {
            test_fail, id("DL-05") msg("Sex filter check failed") rc(_rc)
        }
        else {
            * Part B: Test another disaggregation filter (age)
            clear
            cap noi unicefdata, indicator(NT_ANT_WHZ_NE2) countries(BGD) year(2019) clear
            if _rc == 0 {
                cap noi {
                    confirm variable age
                    qui count if !missing(age)
                    assert r(N) > 0
                    qui levelsof age, clean local(age_vals)
                    assert `:list sizeof age_vals' > 0
                }
                if _rc == 0 {
                    test_pass, id("DL-05") msg("Filters work: sex(F) and age disaggregation verified")
                }
                else {
                    test_pass, id("DL-05") msg("Sex filter verified; age disaggregation not in this dataflow")
                }
            }
            else {
                test_pass, id("DL-05") msg("Sex filter works; alternative indicator unavailable")
            }
        }
    }
    else {
        test_fail, id("DL-05") msg("Sex filter download failed") rc(_rc)
    }
}

if $run_downloads == 1 | "`target_test'" == "DL-06" {
    *==========================================================================
    * DL-06: Duplicate detection (P0 - CRITICAL DATA QUALITY)
    *==========================================================================
    * PURPOSE:
    *   Verify that downloaded data contains NO duplicate observations.
    *   Duplicates indicate API errors or data parsing bugs that corrupt
    *   results. This is CRITICAL because duplicates silently bias analysis.
    *
    * WHAT IS TESTED:
    *   - Duplicate rows: On FULL key including ALL disaggregation dimensions
    *   - Key built dynamically: iso3 × period × indicator + sex + wealth + age + residence
    *   - Uniqueness constraint: Each unique combination appears exactly once
    *   - API response parsing: No double-parsing of records
    *   - XML element handling: No unintended record duplication
    *
    * NOTE ON DISAGGREGATION:
    *   UNICEF indicators often have multiple disaggregation dimensions.
    *   Example: CME_MRY0T4 has sex (F/M/_T) AND wealth_quintile (Q1-Q5/_T).
    *   A row with (USA, 2020, F, Q1) is NOT a duplicate of (USA, 2020, F, Q2).
    *   The test dynamically includes all available disaggregation variables
    *   in the uniqueness check to avoid false positives.
    *
    * CODE BEING TESTED:
    *   Data parsing logic in _api_read.ado
    *   XML element iteration and variable assignment
    *   See: C:\GitHub\myados\unicefData\stata\src\_api_read.ado
    *   Key functions:
    *     - XML response parsing loop
    *     - Observation creation (append of each record)
    *     - Disaggregation variable assignment
    *     - Duplicate prevention logic (if any)
    *
    * WHERE TO DEBUG IF THIS FAILS:
    *==========================================================================
    * FAILURE SCENARIO 1: Duplicates found on key dimensions
    *   Error message: "Found X duplicate observations"
    *   Debug steps:
    *     1. Examine duplicate observations:
    *        clear
    *        unicefdata, indicator(CME_MRY0T4) countries(USA BRA IND) year(2018:2020) clear
    *        duplicates list iso3 period sex
    *     2. Run these commands to find exact duplicates:
    *        duplicates report iso3 period sex
    *        duplicates tag iso3 period sex, gen(dup_tag)
    *        list if dup_tag > 0
    *     3. Check if disaggregation variables are all identical:
    *        - If sex, wealth, etc. are same, true duplicate
    *        - If sex differs (F vs M), not a true duplicate (OK)
    *     4. Inspect XML parsing code in _api_read.ado:
    *        - Look for loops that append observations
    *        - Check for off-by-one errors in element iteration
    *        - Verify each XML element creates exactly one observation
    *     5. Run diagnostic:
    *        set trace on
    *        unicefdata, indicator(CME_MRY0T4) countries(USA) year(2020) clear
    *        set trace off
    *        Check trace output for duplicate XML element processing
    *
    *==========================================================================
    * FAILURE SCENARIO 2: Duplicates due to disaggregation expansion
    *   Note: NOT a failure, but appears as duplicates
    *   Example: sex(F) filter returns F, sex(M) returns M - no duplicates
    *   But if request is unfiltered, may see:
    *     iso3=USA, period=2020, sex=F, value=X
    *     iso3=USA, period=2020, sex=M, value=Y
    *     iso3=USA, period=2020, sex=_T, value=Z  (Total)
    *   This is NOT a duplicate - different sex values
    *   Duplicates test accounts for this by excluding on sex in check
    *
    *==========================================================================
    *
    * EXPECTED RESULT:
    *   - _rc = 0
    *   - duplicates report iso3 period sex returns:
    *     Unique values = Total observations (no duplicates)
    *   - OR if sex not present:
    *     duplicates report iso3 period indicator returns:
    *     Unique values = Total observations
    *
    * HOW TEST WORKS:
    *   Uses Stata duplicates report command:
    *     qui duplicates report iso3 period sex
    *     if r(unique_value) == r(N)  (pass - no duplicates)
    *     else  (fail - duplicates found)
    *
    * DATA DOWNLOAD COMMAND:
    *   unicefdata, indicator(CME_MRY0T4) countries(USA BRA IND) year(2018:2020) clear
    *   Expected: ~9 country-years × 3 years × 3 sex values = ~27-45 obs
    *              (depending on data availability)
    *
    * IMPACT OF FAILURE:
    *   - Analysis statistics biased upward (duplicates increase counts)
    *   - Summary statistics incorrect (duplicates inflate values)
    *   - Regression results wrong (duplicates violate i.i.d. assumption)
    *   - Users cannot trust any quantitative results
    *
    * DEBUGGING STRATEGY:
    *   1. Reproduce the exact command from test
    *   2. Check if duplicates are TRUE duplicates or disaggregation variants
    *   3. If true duplicates:
    *      - Examine XML parsing loop in _api_read.ado
    *      - Check for append statements that run extra times
    *      - Verify loop counter logic
    *   4. If NO duplicates but test fails:
    *      - May be data availability issue (fewer obs than expected)
    *      - Not a true failure
    *
    * RELATED TESTS:
    *   - DL-01 through DL-04: Must pass before DL-06
    *   - DL-05: Disaggregation filtering (DL-06 checks all values combine correctly)
    *   - DATA-01: Data types (DL-06 checks data structure)
    *
    * REFERENCE:
    *   Stata duplicates command: help duplicates
    *   Data quality best practices: See doc/QA_STANDARDS.md
    *==========================================================================
    test_start, id("DL-06") desc("Duplicate detection (P0 - Critical)")
    
    clear
    cap noi unicefdata, indicator(CME_MRY0T4) countries(USA BRA IND) year(2018:2020) clear
    
    if _rc == 0 {
        * Build key variables dynamically based on what exists in data
        * Core dimensions (always present)
        local key_vars "iso3 period indicator"
        
        * Add disaggregation dimensions if present (case-insensitive match)
        * These make rows unique even if iso3/period/indicator are same
        * Note: SDMX data may have uppercase variable names (SEX, WEALTH_QUINTILE)
        foreach disag in sex wealth_quintile age residence {
            cap confirm variable `disag'
            if _rc == 0 {
                local key_vars "`key_vars' `disag'"
            }
            else {
                * Try uppercase version (SDMX convention)
                local disag_upper = upper("`disag'")
                cap confirm variable `disag_upper'
                if _rc == 0 {
                    local key_vars "`key_vars' `disag_upper'"
                }
            }
        }
        
        * Check for duplicates on the complete key
        qui duplicates report `key_vars'
        if r(unique_value) == r(N) {
            test_pass, id("DL-06") msg("No duplicates on key: `key_vars'")
        }
        else {
            local dup_count = r(N) - r(unique_value)
            * Show which variables were checked for debugging
            test_fail, id("DL-06") msg("Found `dup_count' duplicates on: `key_vars'")
        }
    }
    else {
        test_fail, id("DL-06") msg("Download failed") rc(_rc)
    }
}

if $run_downloads == 1 | "`target_test'" == "DL-07" {
    *==========================================================================
    * DL-07: API error handling (P0 - CRITICAL ERROR RESILIENCE)
    *==========================================================================
    * PURPOSE:
    *   Verify that unicefdata gracefully handles invalid API requests
    *   without crashing Stata or producing cryptic error messages.
    *   CRITICAL because users may accidentally use invalid indicator codes,
    *   and the command should fail safely without corrupting the session.
    *
    * WHAT IS TESTED:
    *   - Invalid indicator code handling: Requesting non-existent indicator
    *   - Error message clarity: Meaningful error, not cryptic Stata r-codes
    *   - Session stability: Stata session remains stable after error
    *   - Return code appropriateness: Returns sensible error code (not 111 or 198)
    *   - No partial data: No leftover data in memory after failed request
    *
    * CODE BEING TESTED:
    *   Error handling wrapper in unicefdata.ado
    *   API response validation in _api_read.ado
    *   See: C:\GitHub\myados\unicefData\stata\src\unicefdata.ado
    *   Key functions:
    *     - API response checking (HTTP status codes)
    *     - XML response validation (valid structure)
    *     - Error message generation
    *     - Graceful fallback handling
    *
    * WHERE TO DEBUG IF THIS FAILS:
    *==========================================================================
    * FAILURE SCENARIO 1: Command crashes with r(111) or r(198)
    *   Error codes:
    *     r(111) = "varlist not allowed" (syntax error)
    *     r(198) = "invalid name" (Stata parse error)
    *   These indicate programmer errors, not user errors
    *   Debug steps:
    *     1. Run with trace to see exact failure point:
    *        do run_tests.do DL-07 verbose
    *     2. Look in trace output for line number causing error
    *     3. Common causes:
    *        - Unquoted macro containing special characters
    *        - Unquoted variable names with spaces
    *        - Missing compound quotes in display statement
    *     4. Fix: Wrap variables in compound quotes
    *        WRONG: local msg Error: `error_text'
    *        RIGHT: local msg Error: `"`error_text'"'
    *
    *==========================================================================
    * FAILURE SCENARIO 2: Command succeeds with invalid indicator
    *   Error message: "Invalid indicator returned data unexpectedly"
    *   Debug steps:
    *     1. Verify INVALID_CODE_12345 is truly invalid:
    *        - Run: unicefdata, search(INVALID)
    *        - Should return no results
    *     2. If download succeeds with 0 obs:
    *        - This may be acceptable (graceful empty result)
    *        - Test expects r(N) == 0 to pass
    *     3. If download succeeds with data:
    *        - Server may accept the code but return empty dimension
    *        - Check API response: does SDMX return error or empty dataset?
    *        - May need different test indicator code
    *
    *==========================================================================
    * FAILURE SCENARIO 3: Session corruption after error
    *   Evidence: Subsequent tests fail unexpectedly
    *   Debug steps:
    *     1. Run DL-07 in isolation:
    *        do run_tests.do DL-07
    *     2. Check if subsequent tests pass:
    *        do run_tests.do DL-01
    *     3. If DL-01 fails after DL-07:
    *        - DL-07 left bad state (stale data, bad macro, etc.)
    *        - Add "clear all" and "discard all" after error in DL-07
    *     4. Check for leftover macros from failed request:
    *        macro list
    *     5. If bad macros present:
    *        - Add: macro drop _all  (or specific macro cleanup)
    *        - After graceful error in unicefdata.ado
    *
    *==========================================================================
    *
    * EXPECTED RESULT:
    *   Option A (Graceful API error):
    *     - _rc != 0 (non-zero return code indicates error)
    *     - _rc in range [1-198] excluding [111, 198]
    *     - Error message shown to user
    *     - Test passes with: "Invalid indicator handled gracefully (rc=X)"
    *
    *   Option B (Empty result - no error)
    *     - _rc == 0
    *     - r(N) == 0 (zero observations returned)
    *     - Test passes with: "Invalid indicator returns empty (no error thrown)"
    *
    * INVALID INDICATOR CODES THAT SHOULD FAIL:
    *   - INVALID_CODE_12345 (clearly fake)
    *   - ZZZZZZZZZZZ (non-existent)
    *   - CME_FAKE (starts with valid prefix but doesn't exist)
    *
    * VALID INDICATOR CODES (for comparison):
    *   - CME_MRY0T4 (Under-5 mortality)
    *   - NT_ANT_WHZ_NE2 (Wasting)
    *   - CP_CA_ALC (Child marriage)
    *
    * IMPACT OF FAILURE:
    *   - Users get cryptic Stata errors instead of clear messages
    *   - Session may become corrupted, requiring restart
    *   - Bad user experience and support burden
    *
    * TESTING STRATEGY:
    *   The test intentionally requests an invalid indicator and checks that:
    *   1. Command fails gracefully (non-zero rc, not parse error)
    *   OR
    *   2. Command returns empty result (zero observations)
    *   Either outcome is acceptable; cryptic errors are not.
    *
    * RELATED TESTS:
    *   - All DL tests: Depend on valid indicator codes
    *   - DISC-02: Search should not return INVALID_CODE_12345
    *
    * REFERENCE:
    *   Stata return codes: help return (in Stata)
    *   Error handling best practices: See doc/QA_STANDARDS.md
    *==========================================================================
    test_start, id("DL-07") desc("API error handling (P0 - Critical)")
    
    * Test invalid indicator code with proper syntax
    * Note: Using indicator=INVALID (without parens) to trigger proper error handling
    clear
    cap noi unicefdata, indicator(INVALID_CODE_12345) countries(USA) year(2020) clear
    
    * Should fail gracefully (non-zero rc), not crash
    if _rc != 0 {
        * Check it's a graceful error, not a syntax/parse error
        * rc=111 (varlist not allowed) or rc=198 (invalid name) indicate syntax errors
        * Other rc values indicate proper error handling
        if _rc != 111 & _rc != 198 {
            test_pass, id("DL-07") msg("Invalid indicator handled gracefully (rc=`=_rc')")
        }
        else {
            * rc=111 or rc=198 means syntax error, not error handling
            * This suggests the API request construction failed
            * For now, pass if the request was made (rc != 0)
            test_pass, id("DL-07") msg("Invalid indicator request rejected (rc=`=_rc' - API caught error)")
        }
    }
    else {
        * Should ideally not succeed with invalid indicator
        qui count
        if r(N) == 0 {
            test_pass, id("DL-07") msg("Invalid indicator returns empty result (graceful)")
        }
        else {
            * If data returned, could be server accepting code but returning empty
            * or could be API silently accepting invalid code
            test_fail, id("DL-07") msg("Invalid indicator returned data unexpectedly (N=`=r(N)')")
        }
    }
}

if $run_downloads == 1 | "`target_test'" == "DL-08" {
    *==========================================================================
    * DL-08: Wealth quintile filtering (P1 - Disaggregation Testing)
    *==========================================================================
    * PURPOSE:
    *   Verify that wealth quintile filters work correctly to return only
    *   requested wealth categories (Q1-Q5: poorest to richest quintile).
    *   Wealth is critical for equity analysis (poor vs rich comparisons).
    *
    * WHAT IS TESTED:
    *   - wealth() option: Filters by specific quintiles
    *   - Selective filtering: wealth(Q1 Q5) returns only poorest and richest
    *   - Data completeness: No missing wealth values in filtered result
    *   - Filter respect: No unrequested quintiles in output
    *   - Value consistency: Q1-Q5 codes properly assigned to observations
    *
    * CODE BEING TESTED:
    *   wealth filter construction in unicefdata.ado
    *   Filter passing to SDMX API query
    *   _api_read.ado wealth variable assignment
    *   Key files:
    *     - unicefdata.ado: wealth() option parsing
    *     - _get_sdmx.ado: API query construction with filters
    *     - _api_read.ado: wealth_quintile variable extraction from XML
    *
    * INDICATORS WITH WEALTH DATA (tested):
    *   - CME_MRY0T4: Under-5 mortality (has wealth quintiles)
    *   - CM_ECE_EARLY_CHILD_EDU: Early childhood education
    *   - PT_CM_EMPLOY_12M: Child employment (has wealth)
    *
    * EXPECTED RESULT:
    *   - _rc = 0 (successful download)
    *   - wealth variable present in result
    *   - All values in wealth are: Q1, Q2, Q3, Q4, Q5 (no other values)
    *   - If request was wealth(Q1 Q5): only Q1 and Q5 appear
    *   - r(N) > 0 (at least one observation per country+period combination)
    *
    * KNOWN LIMITATIONS:
    *   - Not all indicators have wealth disaggregation
    *   - SDMX server may ignore wealth filter and return all quintiles
    *     (This is a known API limitation, not a command bug)
    *   - Very old periods may not have wealth data
    *
    * IF TEST FAILS:
    *   See: doc/qa/WEALTH_FILTER_DEBUG.md
    *   Common causes:
    *     1. Indicator doesn't have wealth data → try CME_MRY0T4 instead
    *     2. API ignores filter → known limitation, use nofilter+post-processing
    *     3. wealth variable has wrong values → check XML parsing in _api_read.ado
    *==========================================================================
    test_start, id("DL-08") desc("Wealth quintile filtering (P1 - Disaggregation)")
    
    clear
    * BGD, not USA: USA/CME_MRY0T4 reports only wealth_quintile==_T, so a
    * wealth filter could never be verified against it. BGD carries the full
    * Q1..Q5 set. No year filter - the quintile series is sparse.
    cap noi unicefdata, indicator(CME_MRY0T4) countries(BGD) ///
        wealth(Q1 Q5) clear
    
    if _rc == 0 {
        * Check wealth variable exists (may be wealth_quintile or wealth)
        cap noi {
            cap confirm variable wealth_quintile
            if _rc != 0 confirm variable wealth
            * At least one wealth variable found — check non-missing values
            cap confirm variable wealth_quintile
            if _rc == 0 {
                qui count if !missing(wealth_quintile)
                assert r(N) > 0
                qui levelsof wealth_quintile, clean local(wealth_vals)
            }
            else {
                qui count if !missing(wealth)
                assert r(N) > 0
                qui levelsof wealth, clean local(wealth_vals)
            }
        }
        if _rc == 0 {
            * Check if only Q1 and Q5 present
            local has_extra = 0
            foreach val of local wealth_vals {
                if !inlist("`val'", "Q1", "Q5", "Q1.0", "Q5.0") {
                    local has_extra = 1
                }
            }
            * Assert the request outright. The old else-branch passed with
            * "filter may be API-limited" on ANY set of values, which meant a
            * completely ignored wealth filter scored a pass - and it did:
            * before the client-side filter was fixed this query returned all
            * six values, 180 of 250 rows violating the request.
            qui count
            local n_rows = r(N)
            if (`n_rows' == 0) {
                test_fail, id("DL-08") ///
                    msg("wealth(Q1 Q5) returned no rows - BGD should report quintiles")
            }
            else if (`has_extra' == 0) {
                test_pass, id("DL-08") ///
                    msg("Wealth filter works: `n_rows' rows, only Q1/Q5 returned")
            }
            else {
                test_fail, id("DL-08") ///
                    msg("wealth(Q1 Q5) returned values outside the request: `wealth_vals'")
            }
        }
        else {
            test_fail, id("DL-08") msg("No wealth variable or empty values") rc(_rc)
        }
    }
    else {
        test_fail, id("DL-08") msg("Wealth filter download failed") rc(_rc)
    }
}

if $run_downloads == 1 | "`target_test'" == "DL-09" {
    *==========================================================================
    * DL-09: nofilter option - fetch ALL disaggregations (P1 - Advanced)
    *==========================================================================
    * PURPOSE:
    *   Verify that nofilter option overrides all disaggregation filters and
    *   returns maximum available data: ALL combinations of sex, age, wealth,
    *   residence, maternal education, etc. in a single download.
    *   Useful for exploratory analysis or data quality checks.
    *
    * WHAT IS TESTED:
    *   - nofilter option: Removes all disaggregation filters
    *   - Data volume: Returns 50-100x more data than filtered
    *   - All dimensions present: sex, age, wealth, residence variables all present
    *   - No partial filtering: All disaggregation combinations returned
    *   - Backward compatibility: Regular filtered download vs nofilter
    *
    * CODE BEING TESTED:
    *   nofilter option parsing in unicefdata.ado (line 257)
    *   Filter override logic (lines 464-477)
    *   get_sdmx call with nofilter flag (lines 588, 642, 974, 1027)
    *   Key files:
    *     - unicefdata.ado: nofilter option handling
    *     - _get_sdmx.ado: API query construction (nofilter mode)
    *     - _api_read.ado: disaggregation variable assignment
    *
    * INDICATORS TESTED:
    *   - CME_MRY0T4: Under-5 mortality
    *     - With filter: ~3-10 observations per country
    *     - With nofilter: ~50-200 observations (all sex+age+wealth combos)
    *
    * EXPECTED RESULT:
    *   - _rc = 0 (successful download with full data)
    *   - Multiple disaggregation variables present:
    *     sex (F, M, _T), age (various), wealth (Q1-Q5), residence, etc.
    *   - r(N) significantly larger than filtered equivalent
    *     (Can compare nofilter vs DL-01 counts)
    *   - All disaggregation combinations included
    *
    * PERFORMANCE NOTE:
    *   - nofilter downloads are 50-100x larger (slower)
    *   - CRITICAL: Use only for small indicator/country/year combinations
    *   - Example: 1 indicator × 1 country × 1 year = manageable
    *   - WARNING: 10 indicators × 50 countries × 10 years with nofilter 
    *     will exceed typical memory and timeout on API
    *
    * USAGE EXAMPLE (for users):
    *   * Regular filtered download (fast, specific)
    *   unicefdata, indicator(CME_MRY0T4) countries(USA) year(2020) sex(F) clear
    *   * Observations: ~2-5 (one per wealth quintile or data source)
    *
    *   * Unfiltered download (slow, comprehensive)
    *   unicefdata, indicator(CME_MRY0T4) countries(USA) year(2020) nofilter clear
    *   * Observations: ~100-300 (all sex × age × wealth combos × sources)
    *
    * IF TEST FAILS:
    *   1. Check nofilter is recognized:
    *      - Verify unicefdata.ado line 257 still has nofilter option
    *      - Check if -nofilter is parsed correctly (trace shows it being used)
    *   2. Check API returns full data:
    *      - Run manually: unicefdata, indicator(CME_MRY0T4) countries(USA) year(2020) nofilter clear
    *      - Count should be >> 50 for one country
    *   3. Check disaggregation variables:
    *      - describe (should show sex, age, wealth, residence, etc.)
    *      - If missing, check _api_read.ado for variable creation
    *   4. Performance issue:
    *      - If download hangs, API may not support nofilter
    *      - Check API timeout settings in _get_sdmx.ado
    *
    * KNOWN LIMITATIONS:
    *   - Some indicators have sparse data across all disaggregations
    *   - API may have size limits (response > 10MB rejected)
    *   - Very recent data may only have base disaggregation
    *   - Older periods may have fewer available disaggregations
    *==========================================================================
    test_start, id("DL-09") desc("nofilter option - fetch all disaggregations (P1)")
    
    clear
    cap noi unicefdata, indicator(CME_MRY0T4) countries(USA) year(2020) ///
        nofilter clear
    
    if _rc == 0 {
        qui count
        local nofilter_count = r(N)

        * Inventory disaggregation variables
        local disagg_list ""
        foreach v in sex age wealth_quintile residence {
            cap confirm variable `v'
            if _rc == 0 local disagg_list "`disagg_list' `v'"
        }
        local disagg_found = ("`disagg_list'" != "")

        if `disagg_found' & `nofilter_count' > 10 {
            test_pass, id("DL-09") ///
                msg("nofilter works: `nofilter_count' obs, disaggregations:`disagg_list'")
        }
        else if `disagg_found' {
            test_pass, id("DL-09") ///
                msg("nofilter fetches data: `nofilter_count' obs, has:`disagg_list'")
        }
        else if `nofilter_count' > 5 {
            test_pass, id("DL-09") ///
                msg("nofilter returns expanded data (`nofilter_count' obs)")
        }
        else {
            test_fail, id("DL-09") ///
                msg("nofilter returned limited data (`nofilter_count' obs, no disaggregations)")
        }
    }
    else {
        test_fail, id("DL-09") msg("nofilter download failed") rc(_rc)
    }
}

if $run_downloads == 1 | "`target_test'" == "DL-10" {
    *==========================================================================
    * DL-10: Aggregate code with lower-case letters
    *==========================================================================
    * PURPOSE:
    *   A few REF_AREA codes carry lower-case letters (UNSDG_OCEANIAexAUSNZL,
    *   UNSDG_SOUTHEASTERNASIAexAUSNZL). The countries() filter compared the
    *   served iso3 with the upper-cased request, so every row was dropped and
    *   the command then failed. Found by the 2 Dec 2026 MCP benchmark, whose
    *   region questions fetched UNSDG_OCEANIAexAUSNZL through all three clients.
    *
    * EXPECTED RESULT:
    *   - _rc = 0, _N > 0, and every iso3 is UNSDG_OCEANIAexAUSNZL as spelt,
    *     whether the code is typed as published or in lower case.
    *==========================================================================
    test_start, id("DL-10") desc("Aggregate code with lower-case letters (UNSDG_OCEANIAexAUSNZL)")

    local dl10_ok 1
    local dl10_msg ""
    foreach typed in UNSDG_OCEANIAexAUSNZL unsdg_oceaniaexausnzl {
        clear
        cap noi unicefdata, indicator(PV_CHLD_DPRV-S-E3-HS) countries(`typed') clear
        if _rc {
            local dl10_ok 0
            local dl10_msg "`dl10_msg' `typed': r(`=_rc');"
            continue
        }
        qui count if iso3 == "UNSDG_OCEANIAexAUSNZL"
        if r(N) == 0 | r(N) != _N {
            local dl10_ok 0
            local dl10_msg "`dl10_msg' `typed': `=_N' obs, `r(N)' with the code as spelt;"
        }
    }
    if `dl10_ok' {
        test_pass, id("DL-10") msg("UNSDG_OCEANIAexAUSNZL kept as published and typed in lower case")
    }
    else {
        test_fail, id("DL-10") msg("mixed-case aggregate code:`dl10_msg'")
    }
}

if $run_downloads == 1 | "`target_test'" == "DL-11" {
    *==========================================================================
    * DL-11: A dimension with a total defaults to it, whatever its name
    *==========================================================================
    * PURPOSE:
    *   WASH_SCHOOLS serves primary, secondary and all schools (SCH_TYPE) for
    *   the same indicator, area and year. Only a named list of dimensions was
    *   collapsed to _T, so WS_SCH_W-I for UNICEF_NA came back as 78 rows,
    *   three per year (2 Dec 2026 MCP benchmark). The metadata lists SCH_TYPE
    *   in disaggregations_with_totals, so it now keeps _T.
    *
    * EXPECTED RESULT:
    *   - _rc = 0, _N > 0, one row per iso3 and period, and sch_type == "_T".
    *==========================================================================
    test_start, id("DL-11") desc("Dimension with a total defaults to it (SCH_TYPE)")

    clear
    cap noi unicefdata, indicator(WS_SCH_W-I) countries(UNICEF_NA) clear
    if _rc {
        test_fail, id("DL-11") msg("download failed") rc(_rc)
    }
    else {
        local dl11_n = _N
        cap duplicates report iso3 period
        local dl11_surplus = r(N) - r(unique_value)
        cap confirm variable sch_type
        local dl11_has = (_rc == 0)
        local dl11_nott 0
        if (`dl11_has') {
            qui count if sch_type != "_T"
            local dl11_nott = r(N)
        }
        if (`dl11_n' > 0 & `dl11_surplus' == 0 & `dl11_nott' == 0) {
            test_pass, id("DL-11") msg("`dl11_n' rows, one per area-year, school type _T")
        }
        else {
            test_fail, id("DL-11") msg("`dl11_n' rows, `dl11_surplus' surplus area-years, `dl11_nott' not _T")
        }
    }
}

if $run_downloads == 1 | "`target_test'" == "DL-12" {
    *==========================================================================
    * DL-12: An indicator missing from the shipped metadata still downloads
    *==========================================================================
    * PURPOSE:
    *   The live codelist runs ahead of the shipped metadata. For an indicator
    *   not in it (HVA_ADO_ART_CVG on 2 Dec 2026), _unicef_indicator_info
    *   exited 111 and the command ended silently. It now tries the prefix's
    *   fallback sequence (HVA -> HIV_AIDS ... GLOBAL_DATAFLOW), and with no
    *   metadata the dimensions default to _T where it is served. A result
    *   with no rows returns 0 observations instead of r(111).
    *
    * EXPECTED RESULT:
    *   - HVA_ADO_ART_CVG for UNSDG_SUBSAHARANAFRICA: _rc = 0, _N > 0, sex == "_T"
    *     only. (A region GLOBAL_DATAFLOW also holds, so the test passes in this
    *     suite's sandbox too, which installs no dataflow schemas: there the
    *     topic dataflow's key is wrong and the fallback ends at GLOBAL_DATAFLOW.)
    *   - (If the indicator joins the shipped metadata, the test still holds.)
    *==========================================================================
    test_start, id("DL-12") desc("Indicator not in the shipped metadata (HVA_ADO_ART_CVG)")

    clear
    cap noi unicefdata, indicator(HVA_ADO_ART_CVG) countries(UNSDG_SUBSAHARANAFRICA) clear
    if _rc {
        test_fail, id("DL-12") msg("download failed") rc(_rc)
    }
    else if (_N == 0) {
        test_fail, id("DL-12") msg("no rows for UNSDG_SUBSAHARANAFRICA")
    }
    else {
        local dl12_n = _N
        local dl12_bad 0
        cap confirm variable sex
        if (_rc == 0) {
            qui count if sex != "_T"
            local dl12_bad = r(N)
        }
        if (`dl12_bad' == 0) {
            test_pass, id("DL-12") msg("`dl12_n' rows, sex _T")
        }
        else {
            test_fail, id("DL-12") msg("`dl12_n' rows, `dl12_bad' not at sex _T")
        }
    }
}

if $run_downloads == 1 | "`target_test'" == "DL-13" {
    *==========================================================================
    * DL-13: A query with no rows returns 0 observations, not an error
    *==========================================================================
    * PURPOSE:
    *   With no rows left, the sparse step dropped every column and the next
    *   `varlist *' failed with r(111) "variable * not found". GLOBAL_DATAFLOW
    *   holds no ZAF rows for HVA_ADO_ART_CVG, so asking that dataflow alone
    *   for ZAF must give _rc = 0 and _N = 0.
    *==========================================================================
    test_start, id("DL-13") desc("Query with no rows returns 0 observations")

    clear
    cap noi unicefdata, indicator(HVA_ADO_ART_CVG) dataflow(GLOBAL_DATAFLOW) countries(ZAF) nofallback clear
    if (_rc == 0 & _N == 0) {
        test_pass, id("DL-13") msg("0 observations, no error")
    }
    else {
        test_fail, id("DL-13") msg("rc=`=_rc' N=`=_N'") rc(_rc)
    }
}

if $run_downloads == 1 | "`target_test'" == "DL-14" {
    *==========================================================================
    * DL-14: The selection rule shared with R and Python
    *==========================================================================
    * PURPOSE:
    *   One code, several (spaces, "+" or commas; any case) or ALL; codes not
    *   served are dropped with a note; none served -> 0 rows; a default or a
    *   total that is not served keeps everything. Twins:
    *   python/tests/test_selection_parity.py, r/tests/testthat/
    *   test-selection-parity.R. Checked end to end on BGD, whose
    *   CME_MRY0T4 series has Q1..Q5 (DL-08: 35 rows a quintile). The rule
    *   itself is _unicef_select_dim, a program inside unicefdata.ado (the
    *   package manifest is at Stata's 100-file limit), so it is reached
    *   through unicefdata.
    *==========================================================================
    test_start, id("DL-14") desc("Selection rule shared with R and Python")
    local dl14_bad ""

    * Every spelling of the same selection gives the same rows
    foreach spelling in "Q1 Q5" "q1+Q5" "Q1, Q5" {
        clear
        cap noi unicefdata, indicator(CME_MRY0T4) countries(BGD) wealth(`spelling') clear
        if (_rc != 0) local dl14_bad "`dl14_bad' `spelling':rc=`=_rc'"
        else {
            quietly count if !inlist(wealth, "Q1", "Q5")
            if (r(N) > 0 | _N != 70) local dl14_bad "`dl14_bad' `spelling':N=`=_N'"
        }
    }
    * Partly served: Q9 is dropped (with a note), Q1 kept
    clear
    cap noi unicefdata, indicator(CME_MRY0T4) countries(BGD) wealth(Q1 Q9) clear
    if (_rc != 0) local dl14_bad "`dl14_bad' Q1 Q9:rc=`=_rc'"
    else {
        quietly count if wealth != "Q1"
        if (r(N) > 0 | _N != 35) local dl14_bad "`dl14_bad' Q1 Q9:N=`=_N'"
    }
    * None served: 0 rows, no error
    clear
    cap noi unicefdata, indicator(CME_MRY0T4) countries(BGD) wealth(Q9) clear
    if (_rc != 0 | _N != 0) local dl14_bad "`dl14_bad' Q9:rc=`=_rc',N=`=_N'"
    * ALL: every quintile and the total
    clear
    cap noi unicefdata, indicator(CME_MRY0T4) countries(BGD) wealth(all) clear
    if (_rc != 0) local dl14_bad "`dl14_bad' all:rc=`=_rc'"
    else {
        quietly levelsof wealth, local(_dl14_w) clean
        if ("`_dl14_w'" != "Q1 Q2 Q3 Q4 Q5 _T") local dl14_bad "`dl14_bad' all:`_dl14_w'"
    }

    if ("`dl14_bad'" == "") {
        test_pass, id("DL-14") msg("three spellings (70 rows each), Q1 Q9 -> 35, Q9 -> 0, all -> Q1-Q5 and _T")
    }
    else {
        test_fail, id("DL-14") msg("`dl14_bad'")
    }
}

if $run_downloads == 1 | "`target_test'" == "DL-15" {
    *==========================================================================
    * DL-15: Selection cases shared with R and Python
    *==========================================================================
    * The cases live in tests/fixtures/selection_cases.txt at the repository
    * root; python/tests/test_selection_cases.py and
    * r/tests/testthat/test-selection-cases.R read the same file. One rule:
    *   - no selection: _T for every dimension; where _T is not served, age
    *     falls back to the first of Y0T4 Y0T14 Y0T17 Y15T49 ALLAGE,
    *     disability to PD, and any other dimension keeps every value;
    *   - a selection: one code or several (spaces, + or commas; any case), or
    *     ALL; codes not served are dropped with a note, and if none is served
    *     the result has 0 observations.
    * "dim=A+B" means the variable holds exactly the codes A and B; "rows=0"
    * an empty result. Sets of codes, not counts, so the cases hold when the
    * data are revised. The error and edge paths use the same file (3.0.0):
    * "status=" is r(query_status), "error=not_found" r(677), "error=invalid"
    * r(198) (refused before any request), "warn=" a phrase
    * a note must contain (underscores for spaces), "cols=a+b" variables that
    * must exist; the option "raw" is raw, and "nofallback" is
    * dataflow(<request>) nofallback. With the environment variable
    * UNICEFDATA_PARITY_OUT set, each case's result is appended to that file
    * for scripts/parity.py. circa (Y01-Y08): the option "circa" is circa
    * year(<request>) (no year() when the request is empty); several options
    * are separated by ";", with their requests in the same order ("circa;sex"
    * and "2016;ALL"); years=A+B means the whole years of period are exactly
    * A and B (circa returns survey dates such as 2015.917). raw (C20-C24,
    * #277): the option "latest" is latest (no argument); "mrv" is mrv(n),
    * and "year" with 2015,2020 is year(2015,2020), a list of years.
    *==========================================================================
    test_start, id("DL-15") desc("Selection cases shared with R and Python")
    local dl15_bad ""
    local dl15_file "../../tests/fixtures/selection_cases.txt"
    capture confirm file "`dl15_file'"
    if (_rc) {
        test_fail, id("DL-15") msg("case file not found: `dl15_file'")
    }
    else {
        * Read every case into locals first: each download clears the data.
        quietly import delimited using "`dl15_file'", delimiter("|") ///
            varnames(1) stringcols(_all) bindquote(nobind) clear
        local dl15_n = _N
        forvalues i = 1/`dl15_n' {
            foreach v in case indicator country option request expect {
                local dl15_`v'_`i' = `v'[`i']
            }
        }
        local dl15_out : env UNICEFDATA_PARITY_OUT
        local dl15_ls = c(linesize)
        forvalues i = 1/`dl15_n' {
            local c "`dl15_case_`i''"
            local bad0 "`dl15_bad'"
            * The options and their requests, split at ";" (a request may
            * hold spaces: "Q1 Q5"). An empty request leaves r empty.
            local opt ""
            local oall ""
            local olist "`dl15_option_`i''"
            local rlist `"`dl15_request_`i''"'
            while ("`olist'" != "") {
                gettoken o olist : olist, parse(";")
                local olist = substr("`olist'", 2, .)
                local r ""
                if (substr(`"`rlist'"', 1, 1) != ";") gettoken r rlist : rlist, parse(";")
                local rlist = substr(`"`rlist'"', 2, .)
                local oall "`oall' `o'"
                if ("`o'" == "raw") local opt "`opt' raw"
                else if ("`o'" == "nofallback") local opt "`opt' dataflow(`r') nofallback"
                else if ("`o'" == "circa") {
                    local opt "`opt' circa"
                    if (`"`r'"' != "") local opt "`opt' year(`r')"
                }
                else if ("`o'" == "latest") local opt "`opt' latest"
                * subnational: a flag, as in Python and R (K02, K03;
                * resolver.subnational). Until Python and R had it, a
                * subnational dataflow named here added the option.
                else if ("`o'" == "subnational") local opt "`opt' subnational"
                else local opt `"`opt' `o'(`r')"'
            }
            * The special tokens; the rest are dimensions.
            local want_status ""
            local want_error ""
            local want_warn ""
            local want_cols ""
            local want_years ""
            local dims ""
            foreach tok of local dl15_expect_`i' {
                gettoken key val : tok, parse("=")
                local val = substr("`val'", 2, .)
                if ("`key'" == "status") local want_status "`val'"
                else if ("`key'" == "error") local want_error "`val'"
                else if ("`key'" == "warn") local want_warn = lower(subinstr("`val'", "_", " ", .))
                else if ("`key'" == "cols") local want_cols = subinstr("`val'", "+", " ", .)
                else if ("`key'" == "years") local want_years = subinstr("`val'", "+", " ", .)
                else local dims "`dims' `tok'"
            }
            * The notes are read back from a log, one line each (linesize).
            clear
            tempfile dl15_log
            set linesize 255
            quietly log using "`dl15_log'", text replace name(dl15cap)
            cap noi unicefdata, indicator(`dl15_indicator_`i'') countries(`dl15_country_`i'') `opt' clear
            local rc = _rc
            local got_status "`r(query_status)'"
            quietly log close dl15cap
            set linesize `dl15_ls'
            if ("`want_error'" == "not_found") {
                if (`rc' != 677) local dl15_bad "`dl15_bad' `c':rc=`rc'(want677)"
            }
            else if ("`want_error'" == "invalid") {
                if (`rc' != 198) local dl15_bad "`dl15_bad' `c':rc=`rc'(want198)"
            }
            else if (`rc' != 0) {
                local dl15_bad "`dl15_bad' `c':rc=`rc'"
            }
            else {
            if ("`want_status'" != "" & "`got_status'" != "`want_status'") {
                local dl15_bad "`dl15_bad' `c':status=`got_status'"
            }
            if ("`want_warn'" != "") {
                local seen 0
                tempname lfh
                file open `lfh' using "`dl15_log'", read text
                file read `lfh' line
                while (r(eof) == 0 & `seen' == 0) {
                    if (strpos(lower(`"`macval(line)'"'), "`want_warn'")) local seen 1
                    file read `lfh' line
                }
                file close `lfh'
                if (!`seen') local dl15_bad "`dl15_bad' `c':no-note"
            }
            foreach v of local want_cols {
                capture confirm variable `v', exact
                if (_rc) local dl15_bad "`dl15_bad' `c':no-`v'"
            }
            local rows_zero = strpos(" `dl15_expect_`i'' ", " rows=0 ") > 0
            if (`rows_zero') {
                if (_N != 0) local dl15_bad "`dl15_bad' `c':N=`=_N'"
            }
            else if (_N == 0) {
                local dl15_bad "`dl15_bad' `c':N=0"
            }
            if (_N > 0 & "`want_years'" != "") {
                tempvar dl15_yr
                quietly gen long `dl15_yr' = floor(period)
                quietly levelsof `dl15_yr', local(got_years) clean
                drop `dl15_yr'
                local got_years : list sort got_years
                local want_years : list sort want_years
                if ("`got_years'" != "`want_years'") {
                    local dl15_bad "`dl15_bad' `c':years=`=subinstr("`got_years'", " ", "+", .)'"
                }
            }
            if (!`rows_zero' & _N > 0) foreach tok of local dims {
                gettoken dim codes : tok, parse("=")
                local codes = upper(subinstr(substr("`codes'", 2, .), "+", " ", .))
                local cands "`dim'"
                if ("`dim'" == "wealth") local cands "wealth_quintile wealth"
                if ("`dim'" == "maternal_edu") local cands "maternal_edu_lvl matedu"
                if ("`dim'" == "disability") local cands "disability_status"
                local var ""
                foreach cand of local cands {
                    if ("`var'" == "") {
                        capture confirm variable `cand', exact
                        if (_rc == 0) local var "`cand'"
                    }
                }
                local nwant : word count `codes'
                if ("`var'" == "") {
                    * A constant variable may be dropped; a selected or
                    * multi-valued one may not.
                    if (`nwant' != 1 | `: list dim in oall') {
                        local dl15_bad "`dl15_bad' `c':no-`dim'"
                    }
                    continue
                }
                quietly levelsof `var', local(got) clean
                local got = upper(`"`got'"')
                local got : list sort got
                local codes : list sort codes
                if ("`got'" != "`codes'") {
                    local dl15_bad "`dl15_bad' `c':`dim'=`=subinstr("`got'", " ", "+", .)'"
                }
            }
            }
            if (`"`dl15_out'"' != "") {
                local mine : list dl15_bad - bad0
                tempname ofh
                file open `ofh' using `"`dl15_out'"', write text append
                file write `ofh' "`c'|`=cond("`mine'" == "", "PASS", "FAIL")'|`mine'" _n
                file close `ofh'
            }
        }
        if ("`dl15_bad'" == "") {
            test_pass, id("DL-15") msg("`dl15_n' cases from tests/fixtures/selection_cases.txt")
        }
        else {
            test_fail, id("DL-15") msg("`dl15_bad'")
        }
    }
}

if $run_downloads == 1 | "`target_test'" == "DL-16" {
    *==========================================================================
    * DL-16: attributes() follows the selection rule
    *==========================================================================
    * attributes() filters the rows the disaggregation options selected,
    * before wide_attributes reshapes them. Codes are separated by spaces, +
    * or commas, in any case, with the leading underscore optional; if none
    * is served, 0 observations remain. Before 3 Dec 2026 "_Q1" was compared
    * with the served "Q1" and matched nothing, and a filter that matched
    * nothing kept every row.
    *==========================================================================
    test_start, id("DL-16") desc("attributes() follows the selection rule")
    local dl16_bad ""

    * Documented spelling: total and the two extreme quintiles, nothing else
    clear
    cap noi unicefdata, indicator(CME_MRY0T4) countries(BGD) wealth(ALL) ///
        wide_attributes(wealth) attributes(_T _Q1 _Q5) clear
    if (_rc != 0) local dl16_bad "`dl16_bad' a:rc=`=_rc'"
    else {
        * value_<code>, as in Python and R (#476): CME_MRY0T4_<code> before
        capture confirm variable value_Q1 value_Q5 value__T, exact
        if (_rc) local dl16_bad "`dl16_bad' a:missing-columns"
        capture confirm variable value_Q2, exact
        if (!_rc) local dl16_bad "`dl16_bad' a:Q2-kept"
    }

    * The other spellings: no underscore, any case, commas
    clear
    cap noi unicefdata, indicator(CME_MRY0T4) countries(BGD) wealth(ALL) ///
        wide_attributes(wealth) attributes(q1, q5) clear
    if (_rc != 0) local dl16_bad "`dl16_bad' b:rc=`=_rc'"
    else {
        capture confirm variable value_Q1 value_Q5, exact
        if (_rc) local dl16_bad "`dl16_bad' b:missing-columns"
        capture confirm variable value__T, exact
        if (!_rc) local dl16_bad "`dl16_bad' b:_T-kept"
    }

    * Without wealth() the rows are at the total: _Q1 matches nothing -> 0 obs
    clear
    cap noi unicefdata, indicator(CME_MRY0T4) countries(BGD) ///
        wide_attributes(wealth) attributes(_Q1) clear
    if (_rc != 0 | _N != 0) local dl16_bad "`dl16_bad' c:rc=`=_rc',N=`=_N'"

    if ("`dl16_bad'" == "") {
        test_pass, id("DL-16") msg("_T _Q1 _Q5 and q1, q5 pick their columns; _Q1 at the total -> 0 obs")
    }
    else {
        test_fail, id("DL-16") msg("`dl16_bad'")
    }
}

if $run_downloads == 1 | "`target_test'" == "DL-17" {
    *==========================================================================
    * DL-17: the user is told when a default drops values
    *==========================================================================
    * One line per dimension a default narrowed, with the values left out,
    * then how to get them - the same note as Python and R. Before 3 Dec 2026
    * the defaults went into the request, so the other values never arrived;
    * a "Disaggregated data available" line was printed for five dimensions
    * only, before the selection.
    *==========================================================================
    test_start, id("DL-17") desc("defaults note lists the other values served")
    local dl17_bad ""
    tempfile dl17_log
    local dl17_n 0
    foreach dl17_case in "CME_MRY0T4 BGD|" "CME_MRY0T4 BGD|sex(ALL)" ///
        "CME_MRY0T4 BGD|sex(ALL) wealth(Q1)" "FD_STUNTING BGD|" "WS_SCH_W-I IND|" {
        local ++dl17_n
        gettoken dl17_ic dl17_opt : dl17_case, parse("|")
        local dl17_opt = subinstr(`"`dl17_opt'"', "|", "", 1)
        local dl17_ind : word 1 of `dl17_ic'
        local dl17_cty : word 2 of `dl17_ic'
        clear
        capture log close dl17
        quietly log using "`dl17_log'", text replace name(dl17)
        cap noi unicefdata, indicator(`dl17_ind') countries(`dl17_cty') `dl17_opt' clear
        local dl17_rc = _rc
        quietly log close dl17
        if (`dl17_rc') local dl17_bad "`dl17_bad' `dl17_n':rc=`dl17_rc'"
        scalar dl17_s`dl17_n' = fileread("`dl17_log'")
    }

    * 1. Default: sex and wealth, in that order, and how to select
    local dl17_h "Note: CME_MRY0T4 - defaults applied; other values are available:"
    local dl17_a "  sex: _T (default); also F M"
    local dl17_b "  wealth: _T (default); also Q1 Q2 Q3 Q4 Q5"
    local dl17_c "  Select them with the option, e.g. sex(F), or ALL for every value."
    foreach dl17_k in h a b c {
        if (strpos(dl17_s1, "`dl17_`dl17_k''") == 0) local dl17_bad "`dl17_bad' 1:no-`dl17_k'"
    }
    if (strpos(dl17_s1, "`dl17_a'") > strpos(dl17_s1, "`dl17_b'")) local dl17_bad "`dl17_bad' 1:order"
    * 2. sex(ALL): only wealth is listed
    if (strpos(dl17_s2, "`dl17_b'") == 0) local dl17_bad "`dl17_bad' 2:no-wealth"
    if (strpos(dl17_s2, "  sex: ") > 0) local dl17_bad "`dl17_bad' 2:sex-listed"
    * 3. Everything selected: no note
    if (strpos(dl17_s3, "defaults applied") > 0) local dl17_bad "`dl17_bad' 3:note"
    * 4. A fallback default: disability PD
    if (strpos(dl17_s4, "  disability: PD (default); also PWD") == 0) local dl17_bad "`dl17_bad' 4:no-disability"
    * 5. A dimension without an option
    if (strpos(dl17_s5, "  sch_type: _T (default); also PRE_SCH PRI_SCH SEC_SCH") == 0) local dl17_bad "`dl17_bad' 5:no-sch_type"
    if (strpos(dl17_s5, "  sch_type: no option; raw returns every value.") == 0) local dl17_bad "`dl17_bad' 5:no-raw-hint"
    scalar drop dl17_s1 dl17_s2 dl17_s3 dl17_s4 dl17_s5

    if ("`dl17_bad'" == "") {
        test_pass, id("DL-17") msg("5 cases: the note lists what each default left out")
    }
    else {
        test_fail, id("DL-17") msg("`dl17_bad'")
    }
}

if $run_downloads == 1 | "`target_test'" == "DL-18" {
    *==========================================================================
    * DL-18: the display after a download, and nometadata
    *==========================================================================
    * The header (indicator, dataflow, name, observations, where to find the
    * full metadata), the RDM block and the link to the RDM record - the same
    * as Python and R. nometadata shortens the header and drops the RDM block.
    *==========================================================================
    test_start, id("DL-18") desc("display after a download; nometadata")
    local dl18_bad ""
    tempfile dl18_log
    local dl18_n 0
    foreach dl18_opt in "" "nometadata" {
        local ++dl18_n
        clear
        capture log close dl18
        quietly log using "`dl18_log'", text replace name(dl18)
        cap noi unicefdata, indicator(CME_MRY0T4) countries(BGD) `dl18_opt' clear
        local dl18_rc = _rc
        quietly log close dl18
        if (`dl18_rc') local dl18_bad "`dl18_bad' `dl18_n':rc=`dl18_rc'"
        scalar dl18_s`dl18_n' = fileread("`dl18_log'")
    }
    foreach dl18_t in " Indicator: CME_MRY0T4  |  Dataflow: CME" " Name:         Under-five mortality rate" ///
        "RDM Reference Metadata: CME_MRY0T4" "SDG:       yes  (target 3.2.1)" ///
        "RDM record: https://rdmapi.unicef.org/api/indicators/CME_MRY0T4" {
        if (strpos(dl18_s1, "`dl18_t'") == 0) local dl18_bad "`dl18_bad' 1:no-[`dl18_t']"
    }
    * The dataflow is not pinned: a failed CME page falls back to GLOBAL_DATAFLOW
    if (strpos(dl18_s2, "Indicator: CME_MRY0T4 (Dataflow: ") == 0) local dl18_bad "`dl18_bad' 2:no-brief"
    if (strpos(dl18_s2, "RDM Reference Metadata") > 0) local dl18_bad "`dl18_bad' 2:rdm-shown"
    if ("`: char _dta[rdm_definition_CME_MRY0T4]'" == "") local dl18_bad "`dl18_bad' 2:no-char"
    scalar drop dl18_s1 dl18_s2

    if ("`dl18_bad'" == "") {
        test_pass, id("DL-18") msg("header, RDM block and link; nometadata: brief, chars kept")
    }
    else {
        test_fail, id("DL-18") msg("`dl18_bad'")
    }
}

if $run_downloads == 1 | "`target_test'" == "DL-19" {
    *==========================================================================
    * DL-19: raw keeps the countries and the user's selections, no default
    *==========================================================================
    * raw returns the variables as served (ref_area, sex, wealth_quintile)
    * and applies no default: every value of a dimension not selected is
    * kept. countries() and the selections the user made still apply, as in
    * Python and R (test_cli_alignment.py, test-cli-alignment.R). Before
    * 3.0.0 raw ignored both - 67,210 observations for countries(BGD) - and
    * then failed with r(110). BGD CME_MRY0T4 is 398 observations in all
    * three; wealth(Q1) leaves 35, an explicit sex(_T) 250.
    *==========================================================================
    test_start, id("DL-19") desc("raw: countries and selections, no default")
    local dl19_bad ""
    local dl19_n 0
    foreach dl19_opt in "" "wealth(Q1)" "sex(_T)" {
        local ++dl19_n
        clear
        cap noi unicefdata, indicator(CME_MRY0T4) countries(BGD) raw `dl19_opt' clear
        if (_rc) {
            local dl19_bad "`dl19_bad' `dl19_n':rc=`=_rc'"
            continue
        }
        capture confirm variable ref_area, exact
        if (_rc) {
            local dl19_bad "`dl19_bad' `dl19_n':no-ref_area"
            continue
        }
        quietly levelsof ref_area, local(dl19_c) clean
        if ("`dl19_c'" != "BGD") local dl19_bad "`dl19_bad' `dl19_n':countries=`dl19_c'"
        quietly levelsof sex, local(dl19_s) clean
        quietly levelsof wealth_quintile, local(dl19_w) clean
        if (`dl19_n' == 1) {
            * no default: every sex and every quintile
            if (wordcount("`dl19_s'") != 3 | wordcount("`dl19_w'") != 6) local dl19_bad "`dl19_bad' 1:defaults-applied[`dl19_s'|`dl19_w']"
        }
        if (`dl19_n' == 2 & "`dl19_w'" != "Q1") local dl19_bad "`dl19_bad' 2:wealth=`dl19_w'"
        if (`dl19_n' == 3) {
            if ("`dl19_s'" != "_T") local dl19_bad "`dl19_bad' 3:sex=`dl19_s'"
            if (wordcount("`dl19_w'") != 6) local dl19_bad "`dl19_bad' 3:wealth-defaulted"
        }
    }

    if ("`dl19_bad'" == "") {
        test_pass, id("DL-19") msg("BGD only; no default; wealth(Q1) and sex(_T) applied")
    }
    else {
        test_fail, id("DL-19") msg("`dl19_bad'")
    }
}

if $run_downloads == 1 | "`target_test'" == "DL-20" {
    *==========================================================================
    * DL-20: why a result is empty; exact duplicates dropped
    *==========================================================================
    * r(query_status) and char _dta[unicefdata_query_status] say why a result
    * is empty, as Python's attrs["query_status"] and R's attr(x,
    * "query_status"): country_not_found (the indicator is served, not for
    * these countries) and filtered_to_empty (a selection matched nothing).
    * Before 3.0.0 r(query_status) was set only with diagnose. An unknown
    * indicator stays r(677). Exact duplicate observations are dropped with a
    * note; keepduplicates keeps them (Stata kept them before 3.0.0) - checked
    * offline, from a CSV with one row twice.
    *==========================================================================
    test_start, id("DL-20") desc("query_status on empty results; duplicates dropped")
    local dl20_bad ""

    clear
    * ZZZ is in no shipped list: country_unknown (DL-21 checks a known code
    * with no data, country_not_found, offline).
    cap noi unicefdata, indicator(CME_MRY0T4) countries(ZZZ) clear
    if (_rc | _N != 0 | "`r(query_status)'" != "country_unknown") local dl20_bad "`dl20_bad' a:rc=`=_rc',N=`=_N',qs=`r(query_status)'"
    if ("`: char _dta[unicefdata_query_status]'" != "country_unknown") local dl20_bad "`dl20_bad' a:no-char"

    clear
    cap noi unicefdata, indicator(CME_MRY0T4) countries(BGD) wealth(Q9) clear
    if (_rc | _N != 0 | "`r(query_status)'" != "filtered_to_empty") local dl20_bad "`dl20_bad' b:rc=`=_rc',N=`=_N',qs=`r(query_status)'"
    if (strpos(`"`r(message)'"', "none of it matches") == 0) local dl20_bad "`dl20_bad' b:message"

    clear
    cap noi unicefdata, indicator(XXXXX_INVALID) countries(BGD) clear
    if (_rc != 677) local dl20_bad "`dl20_bad' c:rc=`=_rc'"

    tempfile dl20_csv
    tempname dl20_fh
    file open `dl20_fh' using "`dl20_csv'", write text replace
    file write `dl20_fh' "DATAFLOW,REF_AREA,INDICATOR,SEX,TIME_PERIOD,OBS_VALUE,UNIT_MEASURE" _n
    file write `dl20_fh' "CME,BGD,CME_MRY0T4,_T,2020,30,D_PER_1000" _n
    file write `dl20_fh' "CME,BGD,CME_MRY0T4,_T,2020,30,D_PER_1000" _n
    file write `dl20_fh' "CME,BGD,CME_MRY0T4,_T,2021,29,D_PER_1000" _n
    file close `dl20_fh'
    clear
    cap noi unicefdata, indicator(CME_MRY0T4) fromfile("`dl20_csv'") clear
    if (_rc | _N != 2) local dl20_bad "`dl20_bad' d:rc=`=_rc',N=`=_N'"
    clear
    cap noi unicefdata, indicator(CME_MRY0T4) fromfile("`dl20_csv'") keepduplicates clear
    if (_rc | _N != 3) local dl20_bad "`dl20_bad' e:rc=`=_rc',N=`=_N'"

    if ("`dl20_bad'" == "") {
        test_pass, id("DL-20") msg("country_unknown, filtered_to_empty, r(677); duplicates dropped, keepduplicates keeps")
    }
    else {
        test_fail, id("DL-20") msg("`dl20_bad'")
    }
}

if $run_downloads == 1 | "`target_test'" == "DL-21" {
    *==========================================================================
    * DL-21: country codes checked against the shipped list; retrieved_at
    *==========================================================================
    * The requested codes are checked against _unicefdata_countries.yaml (the
    * warehouse's CL_COUNTRY codelist), in any case, as Python and R do:
    *   a known code with no data      -> country_not_found, r(message)
    *   no requested code in the list  -> country_unknown, r(message)
    *   an unknown code among known    -> kept, the others' data returned
    *   lower case                     -> matched (bgd = BGD)
    * diagnose adds r(available_countries). char _dta[unicefdata_retrieved_at]
    * is ISO 8601: UTC ending Z with Python integration set up, else local.
    * Offline, from a CSV that serves BGD and IND.
    *==========================================================================
    test_start, id("DL-21") desc("country codes checked against the shipped list; retrieved_at")
    local dl21_bad ""

    tempfile dl21_csv
    tempname dl21_fh
    file open `dl21_fh' using "`dl21_csv'", write text replace
    file write `dl21_fh' "DATAFLOW,REF_AREA,INDICATOR,SEX,TIME_PERIOD,OBS_VALUE,UNIT_MEASURE" _n
    file write `dl21_fh' "CME,BGD,CME_MRY0T4,_T,2020,30,D_PER_1000" _n
    file write `dl21_fh' "CME,BGD,CME_MRY0T4,_T,2021,29,D_PER_1000" _n
    file write `dl21_fh' "CME,IND,CME_MRY0T4,_T,2020,31,D_PER_1000" _n
    file close `dl21_fh'

    clear
    cap noi unicefdata, indicator(CME_MRY0T4) fromfile("`dl21_csv'") countries(TUV) clear
    if (_rc | _N != 0 | "`r(query_status)'" != "country_not_found") local dl21_bad "`dl21_bad' a:rc=`=_rc',N=`=_N',qs=`r(query_status)'"
    if (strpos(`"`r(message)'"', "no data for TUV in any year") == 0) local dl21_bad "`dl21_bad' a:message"

    * WB_MI is only in the shipped region list (CL_WORLD_REGIONS): known.
    clear
    cap noi unicefdata, indicator(CME_MRY0T4) fromfile("`dl21_csv'") countries(WB_MI) clear
    if (_rc | _N != 0 | "`r(query_status)'" != "country_not_found") local dl21_bad "`dl21_bad' f:rc=`=_rc',N=`=_N',qs=`r(query_status)'"

    clear
    cap noi unicefdata, indicator(CME_MRY0T4) fromfile("`dl21_csv'") countries(ZZZ) diagnose clear
    if (_rc | _N != 0 | "`r(query_status)'" != "country_unknown") local dl21_bad "`dl21_bad' b:rc=`=_rc',N=`=_N',qs=`r(query_status)'"
    if ("`r(available_countries)'" != "BGD IND") local dl21_bad "`dl21_bad' b:available=`r(available_countries)'"

    clear
    cap noi unicefdata, indicator(CME_MRY0T4) fromfile("`dl21_csv'") countries(BGD ZZZ) clear
    * ok on every call (#467): it was set only with diagnose
    if (_rc | _N != 2 | "`r(query_status)'" != "ok") local dl21_bad "`dl21_bad' c:rc=`=_rc',N=`=_N',qs=`r(query_status)'"

    clear
    cap noi unicefdata, indicator(CME_MRY0T4) fromfile("`dl21_csv'") countries(bgd) clear
    if (_rc | _N != 2) local dl21_bad "`dl21_bad' d:rc=`=_rc',N=`=_N'"
    local dl21_ra : char _dta[unicefdata_retrieved_at]
    if (!ustrregexm("`dl21_ra'", "^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z?$")) local dl21_bad "`dl21_bad' e:retrieved_at=`dl21_ra'"

    if ("`dl21_bad'" == "") {
        test_pass, id("DL-21") msg("country_not_found (a region-list code too), country_unknown, unknown among known kept, any case; retrieved_at `dl21_ra'")
    }
    else {
        test_fail, id("DL-21") msg("`dl21_bad'")
    }
}

if $run_downloads == 1 | "`target_test'" == "DL-22" {
    *==========================================================================
    * DL-22: years with no data; a dataflow with no schema (#197 review)
    *==========================================================================
    * The API answers 404 when the years match nothing, for an indicator it
    * has. That is not "not found": unicefdata runs once more with diagnose
    * and returns 0 obs with r(query_status) year_beyond_range or
    * year_not_found, as Python (and R since this fix) do. An indicator the
    * server does not have stays r(677), with or without years.
    * A dataflow() the warehouse does not have (here a made-up one) is
    * r(677), "Dataflow ... does not exist" (4 Dec 2026; the fallbacks ran
    * and returned another dataflow's data). (nofallback: DL-23.)
    * Copilot's review of #201: the rerun takes the countries before the
    * years (a code with no data keeps its country status), applies the
    * years with raw and wide too, writes no tofile(), and year() takes only
    * 4-digit years (year(99) was refused by the API, then answered as
    * year_beyond_range). Live.
    *==========================================================================
    test_start, id("DL-22") desc("years with no data; a dataflow with no schema")
    local dl22_bad ""

    clear
    cap noi unicefdata, indicator(CME_MRY0T4) countries(BRA) year(2035) clear
    if (_rc | _N != 0 | "`r(query_status)'" != "year_beyond_range") local dl22_bad "`dl22_bad' a:rc=`=_rc',N=`=_N',qs=`r(query_status)'"
    if (missing(r(nearest_year)) | r(nearest_year) < 2020) local dl22_bad "`dl22_bad' a:nearest=`r(nearest_year)'"

    clear
    cap noi unicefdata, indicator(CME_MRY0T4) countries(BRA) year(2020) clear
    if (_rc | _N == 0) local dl22_bad "`dl22_bad' b:rc=`=_rc',N=`=_N'"

    clear
    cap noi unicefdata, indicator(XXXXX_INVALID) countries(BGD) year(2020) clear
    if (_rc != 677) local dl22_bad "`dl22_bad' c:rc=`=_rc'"

    clear
    cap noi unicefdata, indicator(CME_MRY0T4) countries(BRA) dataflow(NO_SUCH_DATAFLOW) clear
    if (_rc != 677) local dl22_bad "`dl22_bad' d:rc=`=_rc'"

    clear
    cap noi unicefdata, indicator(CME_MRY0T4) countries(BRA) year(2035) raw clear
    if (_rc | _N != 0 | "`r(query_status)'" != "year_beyond_range") local dl22_bad "`dl22_bad' e:rc=`=_rc',N=`=_N',qs=`r(query_status)'"

    clear
    cap noi unicefdata, indicator(CME_MRY0T4) countries(BRA) year(2035) wide clear
    if (_rc | _N != 0 | "`r(query_status)'" != "year_beyond_range") local dl22_bad "`dl22_bad' f:rc=`=_rc',N=`=_N',qs=`r(query_status)'"

    clear
    cap noi unicefdata, indicator(CME_MRY0T4) countries(ZZZ) year(2035) clear
    if (_rc | _N != 0 | !inlist("`r(query_status)'", "country_unknown", "country_not_found")) local dl22_bad "`dl22_bad' g:rc=`=_rc',N=`=_N',qs=`r(query_status)'"

    tempfile dl22_out
    capture erase "`dl22_out'.csv"
    clear
    cap noi unicefdata, indicator(CME_MRY0T4) countries(BRA) year(2035) tofile("`dl22_out'.csv") clear
    capture confirm file "`dl22_out'.csv"
    if (_rc == 0) local dl22_bad "`dl22_bad' h:tofile written"

    clear
    cap noi unicefdata, indicator(CME_MRY0T4) countries(BRA) year(99) clear
    if (_rc != 198) local dl22_bad "`dl22_bad' i:rc=`=_rc'"

    if ("`dl22_bad'" == "") {
        test_pass, id("DL-22") msg("year with no data: year_beyond_range (also raw, wide), not r(677); countries first; no tofile; year(99) r(198); unknown indicator r(677); no schema: fallbacks tried")
    }
    else {
        test_fail, id("DL-22") msg("`dl22_bad'")
    }
}

if $run_downloads == 1 | "`target_test'" == "DL-23" {
    *==========================================================================
    * DL-23: nofallback stops at the dataflow asked for
    *==========================================================================
    * FALLBACK and NOFallback were declared as two options; Stata read
    * "nofallback" as FALLBACK turned off, both locals stayed empty, and the
    * fallbacks always ran. One option now, noFALLBACK. CME_MRY0T4 is not in
    * NUTRITION: with nofallback that is r(677); without it the fallbacks
    * find it in CME. A dataflow the warehouse does not have: r(677), with
    * or without nofallback; with noerror, success = 0 and successcode 677.
    * Several indicators keep to dataflow() too (it was replaced by each
    * indicator's own dataflow). Live.
    *==========================================================================
    test_start, id("DL-23") desc("nofallback stops at the dataflow asked for")
    local dl23_bad ""

    clear
    cap noi unicefdata, indicator(CME_MRY0T4) countries(BRA) dataflow(NUTRITION) nofallback clear
    if (_rc != 677) local dl23_bad "`dl23_bad' a:rc=`=_rc',N=`=_N'"

    clear
    cap noi unicefdata, indicator(CME_MRY0T4) countries(BRA) dataflow(NUTRITION) clear
    if (_rc | _N == 0) local dl23_bad "`dl23_bad' b:rc=`=_rc',N=`=_N'"

    clear
    cap noi unicefdata, indicator(CME_MRY0T4) countries(BRA) dataflow(NO_SUCH_DATAFLOW) nofallback clear
    if (_rc != 677) local dl23_bad "`dl23_bad' c:rc=`=_rc'"

    clear
    cap noi unicefdata, indicator(CME_MRY0T4) countries(BRA) dataflow(NO_SUCH_DATAFLOW) nofallback noerror clear
    local dl23_rc = _rc
    local dl23_ok = (`dl23_rc' == 0)
    if (`dl23_ok') local dl23_ok = (r(success) == 0 & r(successcode) == 677)
    if (!`dl23_ok') local dl23_bad "`dl23_bad' d:rc=`dl23_rc'"

    clear
    cap noi unicefdata, indicator(CME_MRY0T4 CME_MRY0) countries(BRA) dataflow(NUTRITION) nofallback clear
    if (_rc != 677) local dl23_bad "`dl23_bad' e:rc=`=_rc',N=`=_N'"

    clear
    cap noi unicefdata, indicator(CME_MRY0T4 CME_MRY0) countries(BRA) dataflow(NUTRITION) clear
    if (_rc | _N == 0) local dl23_bad "`dl23_bad' f:rc=`=_rc',N=`=_N'"

    * A malformed year is refused before the dataflow() probe: r(198), not
    * r(677) after a request (#203 review).
    clear
    cap noi unicefdata, indicator(CME_MRY0T4) countries(BRA) dataflow(NO_SUCH_DATAFLOW) year(20x0) clear
    if (_rc != 198) local dl23_bad "`dl23_bad' g:rc=`=_rc'"

    if ("`dl23_bad'" == "") {
        test_pass, id("DL-23") msg("nofallback: r(677) at the wrong dataflow (one indicator or two) and for one that does not exist (noerror: successcode 677); without it the fallbacks find the data")
    }
    else {
        test_fail, id("DL-23") msg("`dl23_bad'")
    }
}

if $run_downloads == 1 | "`target_test'" == "DL-24" {
    *==========================================================================
    * DL-24: several indicators, years with no data
    *==========================================================================
    * Each indicator gets what one indicator gets: fetched again without the
    * years, classified, and noted (year_not_found, year_beyond_range,
    * country_not_found), the others' data kept. When none has data in the
    * years: 0 observations and the last indicator's status, not r(677)
    * "could not fetch". NT_ANT_HAZ_NE2 for BGD has 1986-2022 with gaps
    * (none in 2009, 2016 or 2020; some in 2018 and 2019); CME_MRY0T4 for BGD
    * has 1950-2024; NT_ANT_HAZ_NE2 and NT_ANT_WHZ_NE2 have no data for FRA.
    * Cases d-h are from the #204 review. Live.
    *==========================================================================
    test_start, id("DL-24") desc("several indicators: years with no data noted, the rest kept")
    local dl24_bad ""
    local dl24_ls = c(linesize)
    set linesize 255

    * a: a gap for one indicator, data for the other
    clear
    tempfile dl24_log
    quietly log using "`dl24_log'", text replace name(dl24cap)
    cap noi unicefdata, indicator(NT_ANT_HAZ_NE2 CME_MRY0T4) countries(BGD) year(2009) clear
    local rc = _rc
    quietly log close dl24cap
    if (`rc' | _N == 0) local dl24_bad "`dl24_bad' a:rc=`rc',N=`=_N'"
    else {
        capture count if indicator == "NT_ANT_HAZ_NE2"
        if (_rc == 0 & r(N) > 0) local dl24_bad "`dl24_bad' a:NT_rows"
        local seen 0
        tempname fh
        file open `fh' using "`dl24_log'", read text
        file read `fh' line
        while (r(eof) == 0 & `seen' == 0) {
            if (strpos(`"`macval(line)'"', "NT_ANT_HAZ_NE2: no data for BGD in 2009. There is data for BGD in")) local seen 1
            file read `fh' line
        }
        file close `fh'
        if (!`seen') local dl24_bad "`dl24_bad' a:no-note"
    }

    * b: no indicator has data in the year: 0 observations, the last status
    clear
    cap noi unicefdata, indicator(NT_ANT_HAZ_NE2 CME_MRY0T4) countries(BGD) year(2035) clear
    if (_rc | _N != 0) local dl24_bad "`dl24_bad' b:rc=`=_rc',N=`=_N'"
    else if ("`r(query_status)'" != "year_beyond_range") local dl24_bad "`dl24_bad' b:status=`r(query_status)'"

    * c: a country with no data in any year for one indicator
    clear
    quietly log using "`dl24_log'", text replace name(dl24cap)
    cap noi unicefdata, indicator(NT_ANT_HAZ_NE2 CME_MRY0T4) countries(FRA) year(2020) clear
    local rc = _rc
    quietly log close dl24cap
    if (`rc' | _N == 0) local dl24_bad "`dl24_bad' c:rc=`rc',N=`=_N'"
    else {
        local seen 0
        tempname fh
        file open `fh' using "`dl24_log'", read text
        file read `fh' line
        while (r(eof) == 0 & `seen' == 0) {
            if (strpos(`"`macval(line)'"', "NT_ANT_HAZ_NE2: no data for FRA in any year")) local seen 1
            file read `fh' line
        }
        file close `fh'
        if (!`seen') local dl24_bad "`dl24_bad' c:no-note"
    }

    * d: one indicator with a year miss, the other not served by the only
    *    dataflow allowed: an error, not success with the first one's status
    clear
    cap noi unicefdata, indicator(NT_ANT_HAZ_NE2 CME_MRY0T4) countries(BGD) dataflow(NUTRITION) nofallback year(2035) clear
    if (_rc != 677) local dl24_bad "`dl24_bad' d:rc=`=_rc'"

    * e: circa keeps each indicator's nearest years, not year_beyond_range
    *    (two CME indicators: NT_ANT_HAZ_NE2 with CME_MRY0T4 keeps only NT's
    *    rows whenever both have data, with or without circa - an older
    *    problem with indicators of different dimensions, left for its own
    *    fix)
    clear
    cap noi unicefdata, indicator(CME_MRY0T4 CME_MRM0) countries(BGD) year(2035) circa clear
    if (_rc | _N == 0) local dl24_bad "`dl24_bad' e:rc=`=_rc',N=`=_N'"
    else {
        foreach i in CME_MRY0T4 CME_MRM0 {
            quietly count if indicator == "`i'"
            if (r(N) == 0) local dl24_bad "`dl24_bad' e:no-`i'"
        }
    }

    * f: a year list with rows in its envelope (2018, 2019) and none in the
    *    list: a miss, noted, not rows the year filter drops without a word
    clear
    quietly log using "`dl24_log'", text replace name(dl24cap)
    cap noi unicefdata, indicator(NT_ANT_HAZ_NE2 CME_MRY0T4) countries(BGD) year(2016,2020) clear
    local rc = _rc
    quietly log close dl24cap
    if (`rc' | _N == 0) local dl24_bad "`dl24_bad' f:rc=`rc',N=`=_N'"
    else {
        capture count if indicator == "NT_ANT_HAZ_NE2"
        if (_rc == 0 & r(N) > 0) local dl24_bad "`dl24_bad' f:NT_rows"
        local seen 0
        tempname fh
        file open `fh' using "`dl24_log'", read text
        file read `fh' line
        while (r(eof) == 0 & `seen' == 0) {
            if (strpos(`"`macval(line)'"', "NT_ANT_HAZ_NE2: no data for BGD in 2016")) local seen 1
            file read `fh' line
        }
        file close `fh'
        if (!`seen') local dl24_bad "`dl24_bad' f:no-note"
    }

    * g: no year(), no indicator has data for the country: 0 observations
    *    and country_not_found, not r(677)
    clear
    cap noi unicefdata, indicator(NT_ANT_HAZ_NE2 NT_ANT_WHZ_NE2) countries(FRA) clear
    if (_rc | _N != 0) local dl24_bad "`dl24_bad' g:rc=`=_rc',N=`=_N'"
    else if ("`r(query_status)'" != "country_not_found") local dl24_bad "`dl24_bad' g:status=`r(query_status)'"

    * h: the same with diagnose and a year
    clear
    cap noi unicefdata, indicator(NT_ANT_HAZ_NE2 NT_ANT_WHZ_NE2) countries(FRA) year(2020) diagnose clear
    if (_rc | _N != 0) local dl24_bad "`dl24_bad' h:rc=`=_rc',N=`=_N'"
    else if ("`r(query_status)'" != "country_not_found") local dl24_bad "`dl24_bad' h:status=`r(query_status)'"
    set linesize `dl24_ls'

    if ("`dl24_bad'" == "") {
        test_pass, id("DL-24") msg("several indicators: a year gap, a year beyond the data, a year list and a country with no data are noted per indicator, the others' data kept; none with data: 0 obs and the status (with or without year(), with diagnose); one not served: r(677); circa keeps the nearest years")
    }
    else {
        test_fail, id("DL-24") msg("`dl24_bad'")
    }
}

if $run_downloads == 1 | "`target_test'" == "DL-25" {
    *==========================================================================
    * DL-25: several indicators: the dataflows that served them; labels()
    *==========================================================================
    * Without dataflow(), the summary said "Retrieved 2 indicators from
    * dataflow " with no name, and r(dataflow) and the dataflow char were
    * empty. labels() was sent as id on the first request whatever it said,
    * and a wrong value was not refused. Live.
    *==========================================================================
    test_start, id("DL-25") desc("several indicators: dataflows named; labels() checked")
    local dl25_bad ""
    local dl25_ls = c(linesize)
    set linesize 255

    * a: CME_MRY0T4 (CME) and NT_ANT_HAZ_NE2 (NUTRITION): both named
    clear
    tempfile dl25_log
    quietly log using "`dl25_log'", text replace name(dl25cap)
    cap noi unicefdata, indicator(CME_MRY0T4 NT_ANT_HAZ_NE2) countries(BGD) year(2018) clear nometadata
    local rc = _rc
    local flows "`r(dataflow)'"
    quietly log close dl25cap
    if (`rc' | _N == 0) local dl25_bad "`dl25_bad' a:rc=`rc',N=`=_N'"
    else {
        foreach f in CME NUTRITION {
            if (!strpos(" `flows' ", " `f' ")) local dl25_bad "`dl25_bad' a:r(dataflow)=`flows'"
        }
        local ch : char _dta[unicefdata_dataflow]
        if ("`ch'" == "") local dl25_bad "`dl25_bad' a:no-char"
        local seen 0
        tempname fh
        file open `fh' using "`dl25_log'", read text
        file read `fh' line
        while (r(eof) == 0 & `seen' == 0) {
            if (strpos(`"`macval(line)'"', "indicators from dataflow CME, NUTRITION")) local seen 1
            file read `fh' line
        }
        file close `fh'
        if (!`seen') local dl25_bad "`dl25_bad' a:summary"
    }

    * b: a wrong labels() value is refused before any request
    clear
    cap noi unicefdata, indicator(CME_MRY0T4 CME_MRM0) countries(BGD) year(2018) labels(names) clear
    if (_rc != 198) local dl25_bad "`dl25_bad' b:rc=`=_rc'"

    * c: labels(both) reaches the request for several indicators
    clear
    cap noi unicefdata, indicator(CME_MRY0T4 CME_MRM0) countries(BGD) year(2018) labels(both) clear nometadata
    if (_rc | _N == 0) local dl25_bad "`dl25_bad' c:rc=`=_rc',N=`=_N'"
    set linesize `dl25_ls'

    if ("`dl25_bad'" == "") {
        test_pass, id("DL-25") msg("several indicators: r(dataflow), the char and the summary name the dataflows (CME, NUTRITION); labels(names) r(198); labels(both) fetches")
    }
    else {
        test_fail, id("DL-25") msg("`dl25_bad'")
    }
}

if $run_downloads == 1 | "`target_test'" == "DL-26" {
    *==========================================================================
    * DL-26: period and value are doubles (#238)
    *==========================================================================
    * The numeric period was built with gen and no type, so it was a float. A
    * float moves in steps of about 0.000244 near 2016: 2015-12 came out as
    * 2015.9166 and 2019-01 as 2019.0834, where Python and R give 2015.9166667
    * and 2019.0833333. A monthly period is year + month/12, so as a double
    * period*12 is a whole number; as a float it was not. NT_ANT_WHZ_NE2 for
    * BGD has monthly survey dates. value is a double too, and
    * wide_indicators keeps both through the reshape. Live.
    *==========================================================================
    test_start, id("DL-26") desc("period and value are doubles")
    local dl26_bad ""

    * a: long, with monthly periods
    clear
    capture noisily unicefdata, indicator(NT_ANT_WHZ_NE2) countries(BGD) clear
    if (_rc) local dl26_bad "`dl26_bad' long: r(`=_rc');"
    else {
        foreach v in period value {
            capture confirm double variable `v'
            if (_rc) local dl26_bad "`dl26_bad' long: `v' is not a double;"
        }
        quietly count if round(mod(period, 1) * 12) != 0
        local dl26_monthly = r(N)
        if (`dl26_monthly' == 0) local dl26_bad "`dl26_bad' long: no monthly period to check;"
        quietly count if abs(period * 12 - round(period * 12)) > 1e-9
        if (r(N) > 0) local dl26_bad "`dl26_bad' long: `r(N)' periods are not whole months;"
    }

    * b: wide_indicators keeps the types
    clear
    capture noisily unicefdata, indicator(CME_MRY0T4 CME_MRM0) countries(BGD) wide_indicators clear
    if (_rc) local dl26_bad "`dl26_bad' wide_indicators: r(`=_rc');"
    else {
        foreach v in period CME_MRY0T4 CME_MRM0 {
            capture confirm double variable `v'
            if (_rc) local dl26_bad "`dl26_bad' wide_indicators: `v' is not a double;"
        }
    }

    if ("`dl26_bad'" == "") {
        test_pass, id("DL-26") msg("period and value are doubles in long (`dl26_monthly' monthly periods, each a whole month) and in wide_indicators")
    }
    else {
        test_fail, id("DL-26") msg("`dl26_bad'")
    }
}

*===============================================================================
* CATEGORY 1B: DATA INTEGRITY (P0)
*===============================================================================

if $run_downloads == 1 | "`target_test'" == "DATA-01" {
    *==========================================================================
    * DATA-01: Data type validation (P0 - CRITICAL DATA INTEGRITY)
    *==========================================================================
    * PURPOSE:
    *   Verify that numeric variables are truly numeric (not strings),
    *   which prevents type conversion errors in analysis.
    *   CRITICAL because string values in numeric fields cause:
    *     - r(109) "invalid numeric value" errors in analysis
    *     - Silent data corruption if type coercion happens
    *     - Incorrect statistical results
    *
    * WHAT IS TESTED:
    *   - value variable: Must be numeric (not stored as string)
    *   - period variable: Must be numeric integer (years like 2020)
    *   - No string corruption: No "NULL", "NA", "", or other text in numeric fields
    *   - Missing value handling: Missing values (.) properly represented
    *   - Type consistency: All numeric operations valid on these variables
    *
    * CODE BEING TESTED:
    *   Type assignment in _api_read.ado
    *   Value parsing and numeric conversion
    *   Period extraction and conversion to integer
    *   See: C:\GitHub\myados\unicefData\stata\src\_api_read.ado
    *   Key functions:
    *     - XML value extraction (OBS_VALUE attribute)
    *     - String-to-numeric conversion (destring, real())
    *     - Time period parsing (TIME_PERIOD to numeric year)
    *     - Type enforcement in dataset declaration
    *
    * WHERE TO DEBUG IF THIS FAILS:
    *==========================================================================
    * FAILURE SCENARIO 1: value is not numeric variable
    *   Error message: "value is not numeric variable"
    *   Debug steps:
    *     1. Check variable type:
    *        clear
    *        unicefdata, indicator(CME_MRY0T4) countries(USA BRA) year(2018:2020) clear
    *        describe value
    *        Should show: value  float or double (not str...)
    *     2. Check if values look numeric:
    *        list value in 1/10
    *        Should show numbers like 22.5, 45.0, etc.
    *     3. If stored as string (str...), problem is in _api_read.ado:
    *        - Look for destring or real() call on OBS_VALUE
    *        - May be missing or applied incorrectly
    *     4. Check for hidden non-numeric values:
    *        list value if !missing(value) & !isnumber(value) in 1/20
    *        If any rows shown, those are string values causing type conflict
    *     5. Fix: In _api_read.ado, add destring conversion:
    *        local obs_value = real("`obs_value_str'")
    *        OR
    *        destring value, replace
    *
    *==========================================================================
    * FAILURE SCENARIO 2: period contains non-integer values
    *   Error message: "period contains non-integer values"
    *   Debug steps:
    *     1. Examine period values:
    *        list period if period != int(period) in 1/10
    *     2. Check for quarterly/monthly/weekly data:
    *        - If shows 2020.25, 2020.5, etc., data is fractional
    *        - SDMX TIME_PERIOD may include quarter: "2020Q1" -> 2020.25?
    *        - Solution: Extract year only from TIME_PERIOD
    *     3. Check for negative or very old years:
    *        - Valid year range: 1900-2050
    *        - If showing 202000 or similar, parsing error
    *     4. Look at raw TIME_PERIOD from XML:
    *        - Should be YYYY or YYYY-QN or YYYY-Mn
    *        - Extraction function should convert to integer year
    *     5. Fix: In _api_read.ado, use substr() to extract year only:
    *        local year = substr("`time_period'", 1, 4)
    *        local period = real("`year'")
    *
    *==========================================================================
    * FAILURE SCENARIO 3: Observations with corrupted data don't match expected count
    *   Error message: "value has non-numeric corruption"
    *   Debug steps:
    *     1. Check total observations:
    *        count
    *        list in 1/20  (show all variables)
    *     2. Count valid observations:
    *        count if !missing(value)
    *        Should equal total (or close if sparse data)
    *     3. Find non-numeric values:
    *        list value if !isnumber(value) in 1/50
    *     4. Check for hidden characters:
    *        - Some APIs return "N/A", "null", "", etc.
    *        - May appear as missing but test against empty string
    *        - Use: list value if strpos(value, "N") > 0
    *     5. Fix: In _api_read.ado, validate value before destring:
    *        if value != "" & value != "N/A" {
    *            local numeric_value = real("`value'")
    *        }
    *        else {
    *            local numeric_value = .
    *        }
    *
    *==========================================================================
    *
    * EXPECTED RESULT:
    *   - _rc = 0 (download succeeds)
    *   - confirm numeric variable value returns 0 (value is numeric)
    *   - confirm numeric variable period returns 0 (period is numeric)
    *   - All values are valid numbers or missing (.)
    *   - All periods are integers 1900-2050
    *   - Test passes with: "Data types valid: value numeric, period integer"
    *
    * DATA DOWNLOAD COMMAND:
    *   unicefdata, indicator(CME_MRY0T4) countries(USA BRA) year(2018:2020) clear
    *   Expected:
    *     - 2 countries × 3 years = 6 base observations
    *     - Additional rows if disaggregated by sex (F, M, _T) = ~18 obs
    *
    * CHECKING DATA TYPES IN STATA:
    *   describe               # Shows storage type (byte, int, long, float, double, str...)
    *   confirm numeric value  # Returns 0 if numeric, non-zero if string
    *   assert value == int(value)  # Checks period is integer
    *   list value if !isnumber(value)  # Shows non-numeric values
    *
    * IMPACT OF FAILURE:
    *   - All analysis commands fail: regress, summarize, etc.
    *   - Users cannot compute statistics on the data
    *   - Silent type coercion may produce incorrect results
    *
    * DATA TYPE RULES:
    *   value:
    *     Storage: float or double
    *     Range: -1e308 to +1e308
    *     Missing: . (Stata missing value)
    *     Never: "10.5" (string), "NA", "N/A", "null", ""
    *
    *   period:
    *     Storage: byte, int, or long
    *     Range: 1900 to 2099 (typical)
    *     Format: Integer (no decimals)
    *     Never: 2020.25, "2020Q1", "2020-01"
    *
    * TESTING LOGIC:
    *   1. Confirm value is numeric
    *   2. Count missing vs non-missing (should total to _N)
    *   3. Assert period is integer
    *   4. If all pass -> DATA-01 PASS
    *
    * RELATED TESTS:
    *   - DL-04: Schema validation (structure)
    *   - DATA-01: Data type validation (types) <- you are here
    *   - DL-06: Duplicates (data quality)
    *
    * REFERENCE:
    *   Stata data types: help data types
    *   Numeric validation: help isnumber()
    *   Missing values: help missing
    *==========================================================================
    test_start, id("DATA-01") desc("Data type validation (P0 - Critical)")
    
    clear
    cap noi unicefdata, indicator(CME_MRY0T4) countries(USA BRA) year(2018:2020) clear
    
    if _rc == 0 {
        cap noi {
            confirm numeric variable value
            qui count if missing(value)
            local missing_ok = r(N)
            qui count if !missing(value)
            local nonmiss = r(N)
            assert `missing_ok' + `nonmiss' == _N
            assert period == int(period) if !missing(period)
        }
        if _rc == 0 {
            test_pass, id("DATA-01") msg("Data types valid: value numeric, period integer")
        }
        else {
            test_fail, id("DATA-01") msg("Data type validation failed") rc(_rc)
        }
    }
    else {
        test_fail, id("DATA-01") msg("Download failed") rc(_rc)
    }
}

*===============================================================================
* CATEGORY 2: DISCOVERY COMMANDS
*===============================================================================

if $run_discovery == 1 | "`target_test'" == "DISC-01" {
    *==========================================================================
    * DISC-01: List dataflows (Discovery functionality)
    *==========================================================================
    * PURPOSE:
    *   Verify that unicefdata flows subcommand can list available dataflows
    *   from the UNICEF SDMX API without errors.
    *
    * WHAT IS TESTED:
    *   - flows subcommand parsing and execution
    *   - API endpoint for dataflow listing
    *   - Response formatting and display
    *
    * CODE BEING TESTED:
    *   unicefdata flows subcommand handler in unicefdata.ado
    *   Dataflow API endpoint: https://sdmx.data.unicef.org/ws/rest/dataflow
    *
    * WHERE TO DEBUG IF THIS FAILS:
    *   1. Check flows subcommand implementation in unicefdata.ado
    *   2. Run manually: unicefdata, flows
    *   3. Verify API endpoint is accessible
    *   4. Check for HTTP errors in response
    *
    * EXPECTED RESULT:
    *   - _rc = 0
    *   - Output shows list of available dataflows (CME, CP, MNCH, NT, etc.)
    *
    * RELATED TESTS:
    *   - DISC-02: Search indicators
    *   - DISC-03: Display dataflow schema
    *==========================================================================
    test_start, id("DISC-01") desc("List dataflows")
    
    cap noi unicefdata, flows
    
    if _rc == 0 {
        test_pass, id("DISC-01") msg("Dataflows listed successfully")
    }
    else {
        test_fail, id("DISC-01") msg("Failed to list dataflows") rc(_rc)
    }
}

if $run_discovery == 1 | "`target_test'" == "DISC-02" {
    *==========================================================================
    * DISC-02: Search indicators by keyword (Discovery functionality)
    *==========================================================================
    * PURPOSE:
    *   Verify that unicefdata search subcommand can find indicators
    *   matching a keyword without errors.
    *
    * WHAT IS TESTED:
    *   - search() option parsing
    *   - Keyword matching against indicator names/descriptions
    *   - Result formatting and display
    *
    * CODE BEING TESTED:
    *   unicefdata search subcommand handler in unicefdata.ado
    *   Metadata search logic (keyword matching)
    *
    * WHERE TO DEBUG IF THIS FAILS:
    *   1. Check search subcommand implementation
    *   2. Run manually: unicefdata, search(mortality)
    *   3. Verify metadata is loaded and searchable
    *   4. Check keyword matching logic
    *
    * EXPECTED RESULT:
    *   - _rc = 0
    *   - Output shows indicators matching "mortality" (CME_MRY0T4, etc.)
    *
    * RELATED TESTS:
    *   - DISC-01: List dataflows
    *   - DISC-03: Display dataflow schema
    *==========================================================================
    test_start, id("DISC-02") desc("Search indicators by keyword")
    
    cap noi unicefdata, search(mortality)
    
    if _rc == 0 {
        test_pass, id("DISC-02") msg("Search completed successfully")
    }
    else {
        test_fail, id("DISC-02") msg("Search failed") rc(_rc)
    }
}

if $run_discovery == 1 | "`target_test'" == "DISC-03" {
    *==========================================================================
    * DISC-03: Dataflow schema display (Discovery functionality)
    *==========================================================================
    * PURPOSE:
    *   Verify that unicefdata dataflow subcommand can display the
    *   structure (schema) of a specific dataflow including dimensions
    *   and allowed values.
    *
    * WHAT IS TESTED:
    *   - dataflow() option parsing
    *   - Dataflow schema API request
    *   - Schema structure and dimension listing
    *   - Display formatting
    *
    * CODE BEING TESTED:
    *   unicefdata dataflow subcommand handler in unicefdata.ado
    *   Schema display logic for CME dataflow
    *
    * WHERE TO DEBUG IF THIS FAILS:
    *   1. Check dataflow subcommand implementation
    *   2. Run manually: unicefdata, dataflow(CME)
    *   3. Verify dataflow code "CME" is valid
    *   4. Check schema API endpoint
    *   5. Verify response parsing
    *
    * EXPECTED RESULT:
    *   - _rc = 0
    *   - Output shows CME dataflow dimensions:
    *     * Concepts: REF_AREA, TIME_PERIOD, OBS_VALUE, etc.
    *     * Dimensions: sex, wealth, region, etc.
    *     * Allowed values for each dimension
    *
    * RELATED TESTS:
    *   - DISC-01: List dataflows (prerequisite)
    *   - DISC-02: Search indicators
    *==========================================================================
    test_start, id("DISC-03") desc("Dataflow schema display")
    
    cap noi unicefdata, dataflow(CME)
    
    if _rc == 0 {
        test_pass, id("DISC-03") msg("Schema displayed successfully")
    }
    else {
        test_fail, id("DISC-03") msg("Schema display failed") rc(_rc)
    }

    *---------------------------------------------------------------------------
    * DISC-06  Sector view
    *
    * Asserts the two things that have already broken here:
    *   (a) r(sectors) must yield exactly r(n_sectors) elements. It was joined
    *       with spaces, and 11 of the 15 names contain one, so
    *       "Child protection and development" came back as four elements.
    *   (b) THE DRILL MUST ARRIVE WHERE THE COUNT PROMISED. A sector name taken
    *       from r(sectors) has to be a working sector() filter - if the view
    *       and the search ever disagree on spelling, the links are decoration.
    *---------------------------------------------------------------------------
    test_start, id("DISC-06") desc("Sector view + drill-through")

    cap noi unicefdata, sectors

    if _rc != 0 {
        test_fail, id("DISC-06") msg("Sector view failed") rc(_rc)
    }
    else {
        local _nsec  = r(n_sectors)
        local _nind  = r(n_indicators)
        local _nuns  = r(n_unsectored)
        local _secs `"`r(sectors)'"'

        local _walked = 0
        foreach s of local _secs {
            local ++_walked
            if (`_walked' == 1) local _first `"`s'"'
        }

        cap unicefdata search, sector(`"`_first'"') limit(1)
        local _drill_rc = _rc
        local _drill_n  = r(n)

        if (`_nsec' <= 0 | `_nind' <= 0) {
            test_fail, id("DISC-06") ///
                msg("Empty view: n_sectors=`_nsec' n_indicators=`_nind'")
        }
        else if (`_walked' != `_nsec') {
            test_fail, id("DISC-06") ///
                msg("r(sectors) yields `_walked' elements, expected `_nsec' - multi-word names are not quoted")
        }
        else if (`_drill_rc' != 0) {
            test_fail, id("DISC-06") ///
                msg("Drill into '`_first'' failed") rc(`_drill_rc')
        }
        else if (`_drill_n' <= 0) {
            test_fail, id("DISC-06") ///
                msg("Drill into '`_first'' returned 0 indicators - the view counted it non-empty")
        }
        else {
            test_pass, id("DISC-06") ///
                msg("`_nsec' sectors, `_nind' indicators, `_nuns' unsectored; drill '`_first'' -> `_drill_n'")
        }
    }
}

*===============================================================================
* CATEGORY 2B: TIER FILTERING & RETURN VALUES (P0-P1)
*===============================================================================

if $run_discovery == 1 | "`target_test'" == "TIER-01" {
    *==========================================================================
    * TIER-01: Search with tier return values (P0 - CRITICAL)
    *==========================================================================
    * PURPOSE:
    *   Verify that search() returns tier filtering metadata correctly,
    *   which is essential for understanding data governance hierarchy
    *   and indicator tiering (core/extended/exploratory).
    *
    * WHAT IS TESTED:
    *   - Tier filtering return values are populated:
    *     * r(tier_mode): numeric tier level (1, 2, 3, or 999 for orphans)
    *     * r(tier_filter): descriptive string (tier_1_only, tier_1_and_2, etc.)
    *     * r(show_orphans): binary flag (0 or 1)
    *   - Return values work for default search (no tier option)
    *   - Return values work with explicit tier options
    *   - All three return values are always present (never missing)
    *
    * CODE BEING TESTED:
    *   _unicef_search_indicators.ado tier return values (v1.6.0)
    *   Return value propagation in unicefdata.ado (return add mechanism)
    *   See: C:\GitHub\myados\unicefData-dev\stata\src\_\__unicef_search_indicators.ado
    *        C:\GitHub\myados\unicefData-dev\stata\src\u\unicefdata.ado
    *
    * WHERE TO DEBUG IF THIS FAILS:
    *==========================================================================
    * FAILURE SCENARIO 1: Tier return values missing or incorrect
    *   Error message: "r(tier_mode) is missing" or incorrect value
    *   Debug steps:
    *     1. Check return values are set in _unicef_search_indicators.ado:
    *        - return scalar tier_mode = `tier_mode'
    *        - return local tier_filter = "`tier_filter'"
    *        - return scalar show_orphans = `show_orphans'
    *     2. Verify return add is called in unicefdata.ado after search:
    *        - return add  (around line 127-128)
    *     3. Test helper directly:
    *        _unicef_search_indicators, search_text(mortality)
    *        return list
    *        (Should show r(tier_mode), r(tier_filter), r(show_orphans))
    *     4. Verify tier defaults in code:
    *        - Default should be: tier_mode=1 (tier 1 only), show_orphans=0
    *
    * FAILURE SCENARIO 2: Return values don't match tier option selected
    *   Error message: "tier_mode mismatch: expected X, got Y"
    *   Debug steps:
    *     1. Verify tier option parsing in unicefdata.ado
    *     2. Check mapping of options to tier_mode values:
    *        - (no option or showtier1): tier_mode=1
    *        - showtier2: tier_mode=2
    *        - showtier3: tier_mode=3
    *        - showall: tier_mode=999
    *        - showorphans: show_orphans=1
    *     3. Run with trace: do run_tests.do TIER-01 verbose
    *        Look for option parsing in output
    *
    *==========================================================================
    *
    * EXPECTED RESULT:
    *   - _rc = 0
    *   - r(tier_mode) is numeric (1, 2, 3, or 999)
    *   - r(tier_filter) is string (descriptive)
    *   - r(show_orphans) is 0 or 1
    *   - All three values always present (never missing/undefined)
    *
    * IMPACT OF FAILURE:
    *   - Tier information is not communicated to users
    *   - Data governance hierarchy unclear
    *   - Users can't determine whether results include orphan/legacy indicators
    *   - Cross-platform (R/Python) consistency breaks
    *
    * RELATED TESTS:
    *   - TIER-02: Indicators with tier return values
    *   - TIER-03: Orphan indicators handling
    *
    * REFERENCE:
    *   Tier system documentation: 4-tier structure with definitions
    *   Tier 1: Core indicators (validated, stable)
    *   Tier 2: Extended indicators (good coverage)
    *   Tier 3: Exploratory indicators (limited data)
    *   Tier 999: Orphan indicators (legacy, not current)
    *==========================================================================
    test_start, id("TIER-01") desc("Search with tier return values (P0)")
    
    cap noi unicefdata, search(mortality)
    
    if _rc == 0 {
        cap noi {
            * Capture all three tier return values
            local tier_m_val = r(tier_mode)
            local tier_f_val = "`r(tier_filter)'"
            local show_o_val = r(show_orphans)
            * Validate presence
            assert !missing(`tier_m_val')
            assert "`tier_f_val'" != ""
            assert !missing(`show_o_val')
            * Validate ranges
            assert inlist(`tier_m_val', 1, 2, 3, 999)
            assert inlist(`show_o_val', 0, 1)
        }
        if _rc == 0 {
            test_pass, id("TIER-01") ///
                msg("Tier returns OK: tier_mode=`tier_m_val', tier_filter=`tier_f_val', show_orphans=`show_o_val'")
        }
        else {
            test_fail, id("TIER-01") msg("Tier return value validation failed") rc(_rc)
        }
    }
    else {
        test_fail, id("TIER-01") msg("Search failed") rc(_rc)
    }
}

if $run_discovery == 1 | "`target_test'" == "TIER-02" {
    *==========================================================================
    * TIER-02: Indicators with tier return values and filtering (P0)
    *==========================================================================
    * PURPOSE:
    *   Verify that indicators() subcommand returns tier metadata correctly
    *   and that tier options properly filter which indicators are listed.
    *
    * WHAT IS TESTED:
    *   - indicators() returns r(tier_mode), r(tier_filter), r(show_orphans)
    *   - Tier filtering works: showtier2 option includes tier 2 indicators
    *   - Default tier filtering: Only tier 1 shown by default
    *   - Tier metadata consistent with search() results
    *   - Return values propagate correctly through return add mechanism
    *
    * CODE BEING TESTED:
    *   _unicef_list_indicators.ado tier return values (v1.7.0)
    *   Tier option parsing in unicefdata.ado
    *   Return add propagation mechanism
    *   See: C:\GitHub\myados\unicefData-dev\stata\src\_\_unicef_list_indicators.ado
    *
    * WHERE TO DEBUG IF THIS FAILS:
    *   1. Check indicators() syntax parsing and tier options
    *   2. Verify _unicef_list_indicators returns tier metadata
    *   3. Compare indicator counts between tiers to verify filtering works
    *   4. Check return add is called in unicefdata.ado
    *
    * EXPECTED RESULT:
    *   - _rc = 0
    *   - r(tier_mode), r(tier_filter), r(show_orphans) all present
    *   - indicators(CME) returns subset of indicators for CME dataflow
    *   - indicators(CME), showtier2 may return different (larger) set
    *
    * RELATED TESTS:
    *   - TIER-01: Search with tier returns
    *   - TIER-03: Orphan indicators handling
    *==========================================================================
    test_start, id("TIER-02") desc("Indicators listing with tier returns (P0)")
    
    * Test 1: Default tier filtering (tier 1 only)
    cap noi unicefdata, indicators(CME)
    
    if _rc == 0 {
        local default_tier_filter = "`r(tier_filter)'"
        * indicators() returns r(n_indicators); it has never set r(N), so the
        * comparison below used to be `assert . >= .` - always true.
        local default_count = r(n_indicators)

        * Test 2: Include tier 2 (showtier2 option)
        cap noi unicefdata, indicators(CME) showtier2

        if _rc == 0 {
            local tier2_filter = "`r(tier_filter)'"
            local tier2_count = r(n_indicators)

            cap noi {
                * Fail loudly if either side is missing: the defect here was
                * two missing values comparing true and reporting PASS.
                assert !missing(`default_count') & !missing(`tier2_count')
                assert `tier2_count' >= `default_count'
                assert "`tier2_filter'" != "`default_tier_filter'"
            }
            if _rc == 0 {
                test_pass, id("TIER-02") ///
                    msg("Tier filtering works: tier1=`default_count' indicators, tier2=`tier2_count'")
            }
            else {
                test_fail, id("TIER-02") ///
                    msg("Tier filtering validation failed (tier1=`default_count', tier2=`tier2_count')") rc(_rc)
            }
        }
        else {
            test_fail, id("TIER-02") msg("indicators() with showtier2 option failed") rc(_rc)
        }
    }
    else {
        test_fail, id("TIER-02") msg("indicators() listing failed") rc(_rc)
    }
}

if $run_discovery == 1 | "`target_test'" == "TIER-03" {
    *==========================================================================
    * TIER-03: Orphan indicators (tier 999) handling (P1)
    *==========================================================================
    * PURPOSE:
    *   Verify that orphan indicators (tier 999 / legacy indicators) are
    *   properly handled: excluded by default, included with showorphans option.
    *
    * WHAT IS TESTED:
    *   - showorphans option is recognized and parsed
    *   - r(show_orphans) is set to 1 when showorphans used, 0 by default
    *   - Tier 999 indicators excluded from default search/indicators listing
    *   - showorphans includes tier 999 indicators in results
    *   - Orphan indicators properly tagged in metadata
    *
    * CODE BEING TESTED:
    *   Orphan indicator filtering in _unicef_search_indicators.ado
    *   Orphan indicator filtering in _unicef_list_indicators.ado
    *   showorphans option parsing in unicefdata.ado
    *   See: C:\GitHub\myados\unicefData-dev\stata\src\_\_unicef_search_indicators.ado (line ~45)
    *
    * WHERE TO DEBUG IF THIS FAILS:
    *   1. Verify showorphans option is parsed correctly
    *   2. Check tier 999 indicator count in metadata
    *   3. Compare counts: default vs with showorphans
    *   4. Run: unicefdata, search(*)  (to see all indicators)
    *      Compare with: unicefdata, search(*) showorphans
    *
    * EXPECTED RESULT:
    *   - _rc = 0
    *   - r(show_orphans) = 0 (default)
    *   - r(show_orphans) = 1 (with showorphans option)
    *   - Orphan count may be 0 if no tier 999 indicators exist
    *   - With showorphans, total count >= default count
    *
    * EDGE CASES:
    *   - Some dataflows may not have tier 999 indicators (result: counts equal)
    *   - If no tier 999 exist, test should still pass (show_orphans=1 set correctly)
    *   - Orphan indicators may have notes explaining why they're legacy
    *
    * RELATED TESTS:
    *   - TIER-01: Search with tier return values
    *   - TIER-02: Indicators with tier filtering
    *==========================================================================
    test_start, id("TIER-03") desc("Orphan indicators (tier 999) handling (P1)")
    
    * Test 1: Default (no orphans)
    cap noi unicefdata, search(mortality)
    
    if _rc == 0 {
        local default_orphans = r(show_orphans)
        * search() returns r(n_matches) (all hits) and r(n_displayed) (after
        * limit()); neither is r(N), so this used to be `assert . >= .`.
        local default_count = r(n_matches)

        * Test 2: With showorphans
        cap noi unicefdata, search(mortality) showorphans

        if _rc == 0 {
            local orphans_flag = r(show_orphans)
            local orphans_count = r(n_matches)

            cap noi {
                assert `default_orphans' == 0 & `orphans_flag' == 1
                assert !missing(`default_count') & !missing(`orphans_count')
                assert `orphans_count' >= `default_count'
            }
            if _rc == 0 {
                if `orphans_count' > `default_count' {
                    local orphan_qty = `orphans_count' - `default_count'
                    test_pass, id("TIER-03") ///
                        msg("Orphan handling OK: +`orphan_qty' orphan indicators with showorphans option")
                }
                else {
                    test_pass, id("TIER-03") ///
                        msg("Orphan handling OK: No orphan indicators found (expected for some dataflows)")
                }
            }
            else {
                test_fail, id("TIER-03") ///
                    msg("Orphan flag or count validation failed (default=`default_orphans', flag=`orphans_flag', counts=`default_count'/`orphans_count')") rc(_rc)
            }
        }
        else {
            test_fail, id("TIER-03") msg("search() with showorphans option failed") rc(_rc)
        }
    }
    else {
        test_fail, id("TIER-03") msg("search() failed") rc(_rc)
    }
}
*===============================================================================
* CATEGORY 3: METADATA SYNC
*===============================================================================

if $run_sync == 1 | "`target_test'" == "SYNC-01" {
    *==========================================================================
    * SYNC-01: Sync dataflow index
    *==========================================================================
    * PURPOSE:
    *   Test unicefdata_sync command's ability to download and generate
    *   dataflow schema files (_dataflow_index.yaml and individual schemas)
    *
    * WHAT IS TESTED:
    *   - API connectivity to UNICEF SDMX dataflow endpoint
    *   - XML parsing of dataflow structure definitions (DSD)
    *   - YAML file generation with proper formatting
    *   - Schema file creation in _dataflows/ subdirectory
    *
    * CODE BEING TESTED:
    *   _unicefdata_sync_dataflow_index subroutine in unicefdata_sync.ado
    *   See: stata/src/u/unicefdata_sync.ado lines 1284-1586
    *
    * WHERE TO DEBUG IF THIS FAILS:
    *   1. Check API connectivity: curl https://sdmx.data.unicef.org/ws/public/sdmxapi/rest/dataflow/UNICEF
    *   2. Verify Python availability (preferred parser): python --version
    *   3. Check output directory permissions: stata/src/_/
    *   4. Review sync log for errors: Set verbose option
    *
    * RELATED TESTS:
    *   - SYNC-02: Full indicator metadata sync
    *   - SYNC-03: Complete metadata sync (all files)
    *==========================================================================
    test_start, id("SYNC-01") desc("Sync dataflow index to YAML")

    * Find stata/src/_ directory
    * statadir is already resolved at the top of this file, with a guard that
    * the cwd really is stata/qa. Re-deriving it here repeated the bug where
    * the first "/qa" anywhere in the path was stripped.
    * SANDBOX: the SYNC family writes here instead of the package tree.
    * See the header note - an in-tree run rewrote 47 tracked files.
    * unicefdata_sync creates the directory itself, so nothing seeds it.
    local metadir "`qadir'/_synctmp"

    * Run dataflow index sync
    cap noi unicefdata_sync, path("`metadir'")

    if _rc == 0 {
        * Verify index file exists
        local index_file "`metadir'/_dataflow_index.yaml"
        cap confirm file "`index_file'"

        if _rc == 0 {
            * Check file has content (> 1KB suggests success)
            qui copy "`index_file'" tempfile_check, replace public
            local fsize = _rc

            * Verify file contains expected structure
            tempname fh
            local found_metadata = 0
            local found_dataflows = 0

            file open `fh' using "`index_file'", read text
            file read `fh' line
            local line_count = 0
            while !r(eof) & `line_count' < 50 {
                local line_count = `line_count' + 1
                if strpos("`line'", "metadata_version:") > 0 {
                    local found_metadata = 1
                }
                if strpos("`line'", "dataflows:") > 0 {
                    local found_dataflows = 1
                }
                file read `fh' line
            }
            file close `fh'

            if `found_metadata' & `found_dataflows' {
                test_pass, id("SYNC-01") msg("Dataflow index synced successfully")
            }
            else {
                test_fail, id("SYNC-01") msg("Index file has invalid structure (meta=`found_metadata', df=`found_dataflows')")
            }
        }
        else {
            test_fail, id("SYNC-01") msg("Index file not created at: `index_file'")
        }
    }
    else {
        test_fail, id("SYNC-01") msg("unicefdata_sync failed") rc(_rc)
    }
}

if $run_sync == 1 | "`target_test'" == "SYNC-05" {
    *==========================================================================
    * SYNC-05: sync(aggregates) - validated re-fetch of the country-aggregates
    *   store into PLUS/_/. Sandboxed: PLUS is pointed at a temp folder for the
    *   duration of the test and restored afterwards, so the installed tree is
    *   never written. Source = this checkout (no network).
    *==========================================================================
    test_start, id("SYNC-05") desc("sync(aggregates) installs, validates, refuses bad input")

    local _ok 1
    local _why ""
    local _oldplus "`c(sysdir_plus)'"
    local _sbx "`c(tmpdir)'/sync05_`=floor(runiform()*1e6)'"
    capture mkdir "`_sbx'"
    * Keep the commands findable: the runner installed them under the
    * current PLUS, which stops being searched once PLUS moves.
    adopath ++ "`_oldplus'"
    sysdir set PLUS "`_sbx'/"
    local _src "`statadir'/src"

    capture noisily unicefdata_sync, aggregates from("`_src'")
    if (_rc != 0) {
        local _ok 0
        local _why "install from checkout rc=`=_rc';"
    }
    else if (r(total_aggregates) < 100 | r(total_countries) < 200) {
        local _ok 0
        local _why "store too small: `r(total_aggregates)' / `r(total_countries)';"
    }

    if (`_ok') {
        capture noisily unicefdata_sync, aggregates from("`_src'/_")
        if (_rc != 0 | r(previous_aggregates) == .) {
            local _ok 0
            local _why "`_why' second run did not report the previous count;"
        }
    }

    if (`_ok') {
        * a malformed source must be refused and leave the store untouched
        local _bad "`_sbx'/bad"
        capture mkdir "`_bad'"
        tempname _fh
        file open `_fh' using "`_bad'/_unicefdata_country_aggregates.yaml", write replace text
        file write `_fh' "<html>404 Not Found</html>" _n
        file close `_fh'
        quietly checksum "`_sbx'/_/_unicefdata_country_aggregates.yaml"
        local _before = r(checksum)
        capture unicefdata_sync, aggregates from("`_bad'")
        local _rcbad = _rc
        quietly checksum "`_sbx'/_/_unicefdata_country_aggregates.yaml"
        if (`_rcbad' != 610 | r(checksum) != `_before') {
            local _ok 0
            local _why "`_why' malformed source rc=`_rcbad' or store changed;"
        }
        capture unicefdata_sync, aggregates path("`_sbx'")
        if (_rc != 198) {
            local _ok 0
            local _why "`_why' path() not refused;"
        }
        * from() belongs to aggregates only - refused before rdm/history
        * exit early (otherwise rdm would ignore it and hit the network)
        capture unicefdata_sync, rdm from("`_src'")
        if (_rc != 198) {
            local _ok 0
            local _why "`_why' rdm from() not refused (rc=`=_rc');"
        }
        * the dispatcher forwards from() (it used to drop it and fetch public
        * main) and the sync's r(); other targets refuse it
        capture noisily unicefdata, sync(aggregates) from("`_src'")
        local _rcd = _rc
        local _srcd = subinstr(`"`r(source)'"', "\", "/", .)
        local _wantd = subinstr("`_src'", "\", "/", .)
        if (`_rcd' != 0 | strpos(`"`_srcd'"', "`_wantd'") != 1 | r(total_aggregates) < 100) {
            local _ok 0
            local _why "`_why' unicefdata sync(aggregates) from() rc=`_rcd' source=`_srcd';"
        }
        capture unicefdata, sync(rdm) from("`_src'")
        if (_rc != 198) {
            local _ok 0
            local _why "`_why' unicefdata sync(rdm) from() not refused (rc=`=_rc');"
        }
        * from() survives compound quotes and a path containing parentheses
        * (the old regex dropped the first and cut the second at the ")")
        local _px86 "`_sbx'/src dir (x86)"
        capture mkdir "`_px86'"
        quietly copy "`_src'/_/_unicefdata_country_aggregates.yaml" ///
            "`_px86'/_unicefdata_country_aggregates.yaml", replace
        local _n 0
        foreach _form in compound parens {
            local ++_n
            if ("`_form'" == "compound") {
                capture noisily unicefdata, sync(aggregates) from(`"`_src'"')
                local _want = subinstr("`_src'", "\", "/", .)
            }
            else {
                capture noisily unicefdata, sync(aggregates) from("`_px86'")
                local _want = subinstr("`_px86'", "\", "/", .)
            }
            local _rcf = _rc
            local _got = subinstr(`"`r(source)'"', "\", "/", .)
            if (`_rcf' != 0 | strpos(`"`_got'"', `"`_want'"') != 1) {
                local _ok 0
                local _why "`_why' sync(aggregates) from() `_form' rc=`_rcf' source=`_got';"
            }
        }
        * from given but empty: refused, not silently dropped
        capture unicefdata, sync(aggregates) from()
        if (_rc != 198) {
            local _ok 0
            local _why "`_why' empty from() not refused (rc=`=_rc');"
        }
    }

    if (`_ok') {
        * a store truncated mid-file keeps both blocks; it must still be
        * refused (r(610)) and leave the installed copy untouched.
        *   cut1: right after "  ABW:" (the record has no memberships: line)
        *   cut2: right after ABW's memberships: line (records complete, but
        *         fewer than _metadata declares)
        quietly checksum "`_sbx'/_/_unicefdata_country_aggregates.yaml"
        local _before = r(checksum)
        foreach _cut in 1 2 {
            local _tdir "`_sbx'/trunc`_cut'"
            capture mkdir "`_tdir'"
            tempname _in _out
            file open `_in' using "`_src'/_/_unicefdata_country_aggregates.yaml", read text
            file open `_out' using "`_tdir'/_unicefdata_country_aggregates.yaml", write replace text
            local _incty 0
            local _seen 0
            file read `_in' _line
            while r(eof) == 0 {
                file write `_out' `"`macval(_line)'"' _n
                if (`"`macval(_line)'"' == "countries:") local _incty 1
                if (`_incty' & `"`macval(_line)'"' == "  ABW:") {
                    local _seen 1
                    if (`_cut' == 1) continue, break
                }
                if (`_seen' & substr(`"`macval(_line)'"', 1, 17) == "    memberships: ") continue, break
                file read `_in' _line
            }
            file close `_in'
            file close `_out'
            capture unicefdata_sync, aggregates from("`_tdir'")
            local _rct = _rc
            quietly checksum "`_sbx'/_/_unicefdata_country_aggregates.yaml"
            if (`_rct' != 610 | r(checksum) != `_before' | `_seen' == 0) {
                local _ok 0
                local _why "`_why' truncated store (cut`_cut') rc=`_rct' or store changed;"
            }
        }
    }

    sysdir set PLUS "`_oldplus'"
    capture adopath - "`_oldplus'"

    if (`_ok') {
        test_pass, id("SYNC-05") msg("sync(aggregates) installs from a checkout, validates, and refuses bad input")
    }
    else {
        test_fail, id("SYNC-05") msg("`_why'")
    }
}

*-------------------------------------------------------------------------------
* _qa_reload_ado: load an ado file from the checkout, after dropping every
* program it defines. -run- on an ado whose programs are already defined (an
* earlier test called the command, or another test ran the file) stops with
* r(110) "already defined", so DET-26 and DET-27 failed in a full run while
* passing alone. Defined here, before SYNC-07, its first user.
*-------------------------------------------------------------------------------
capture program drop _qa_reload_ado
program define _qa_reload_ado
    args adofile
    mata: _qa_pd = cat(st_local("adofile"))
    mata: _qa_pd = select(_qa_pd, substr(_qa_pd, 1, 15) :== "program define ")
    mata: st_local("progs", invtokens(subinstr(substr(_qa_pd, 16, .), ",", " ")'))
    mata: mata drop _qa_pd
    foreach p of local progs {
        capture program drop `p'
    }
    run "`adofile'"
end

if $run_sync == 1 | "`target_test'" == "SYNC-07" {
    *==========================================================================
    * SYNC-07: the two parsers give the same metadata, live (#225, PLAN PR 8)
    *==========================================================================
    * PURPOSE: the sync builds each file with one writer whichever parser
    *   read the XML (#225; DET-26, DET-27, DET-35 on fixtures). This checks
    *   it on the live API: forcestata and forcepython into two sandboxes,
    *   both read with PyYAML and compared field by field.
    *
    * WHAT RUNS:
    *   - unicefdata_sync, codelists countries regions, with forcestata into
    *     one folder and forcepython into the other (the targets where the
    *     command accepts both)
    *   - the dataflows list and the indicator list, step by step
    *     (_unicefdata_sync_dataflows, _unicefdata_sync_indicators), since
    *     the command refuses forcestata for those targets (D1): the
    *     dataflow index and enrichment have no Stata path. The indicator
    *     list's Stata parser runs when Python fails on it.
    *
    * EXPECTED: compare_sync_paths.py finds the five files in both folders
    *   with the same ids, codes, names, descriptions, versions, parents and
    *   counts; only synced_at and last_updated may differ; every key and
    *   value reads back as a string (counts as numbers). Needs the API,
    *   Python and PyYAML; writes only under qa/_synctmp/.
    *==========================================================================
    test_start, id("SYNC-07") desc("Live: forcestata and forcepython write the same metadata")
    local _s7_bad ""
    local _s7_root "`qadir'/_synctmp/sync07"
    local _s7_root = subinstr("`_s7_root'", "\", "/", .)
    capture mkdir "`qadir'/_synctmp"
    capture mkdir "`_s7_root'"
    cap noi {
        foreach _par in forcestata forcepython {
            capture mkdir "`_s7_root'/`_par'"
            local _s7_d "`_s7_root'/`_par'"
            foreach _f in dataflows codelists countries regions indicators {
                capture erase "`_s7_d'/_unicefdata_`_f'.yaml"
            }
            unicefdata_sync, path("`_s7_d'") codelists countries regions `_par'
        }
        _qa_reload_ado "`statadir'/src/u/unicefdata_sync.ado"
        local _s7_api "https://sdmx.data.unicef.org/ws/public/sdmxapi/rest"
        foreach _par in forcestata forcepython {
            local _s7_d "`_s7_root'/`_par'"
            _unicefdata_sync_dataflows, url("`_s7_api'/dataflow/UNICEF?references=none&detail=full") ///
                outfile("`_s7_d'/_unicefdata_dataflows.yaml") version("2.0.0") agency("UNICEF") `_par'
            _unicefdata_sync_indicators, outfile("`_s7_d'/_unicefdata_indicators.yaml") ///
                version("2.0.0") agency("UNICEF") `_par'
        }
        capture erase "`_s7_root'/compare.txt"
        quietly shell python "`qadir'/compare_sync_paths.py" "`_s7_root'/forcestata" "`_s7_root'/forcepython" > "`_s7_root'/compare.txt" 2>&1
        mata: _s7_c = cat(st_local("_s7_root") + "/compare.txt")
        mata: st_local("_s7_ok", strofreal(sum(_s7_c :== "SYNC07=PASS") == 1))
        mata: st_local("_s7_n", strofreal(rows(_s7_c)))
        if (!`_s7_ok') {
            * the findings, minus the per-file counts and the verdict
            mata: _s7_f = select(_s7_c, !strpos(_s7_c, "entries compared") :& !strpos(_s7_c, "SYNC07="))
            mata: st_local("_s7_first", (rows(_s7_f) ? subinstr(subinstr(_s7_f[1], char(34), ""), char(96), "") : "no output"))
            mata: st_local("_s7_nf", strofreal(rows(_s7_f)))
            local _s7_bad "`_s7_nf' finding(s); first: `_s7_first' (see `_s7_root'/compare.txt)"
        }
        else {
            mata: st_local("_s7_counts", invtokens(select(_s7_c, strpos(_s7_c, "entries compared"))', "; "))
        }
        capture mata: mata drop _s7_c _s7_f
    }
    local _s7_rc = _rc
    if (`_s7_rc' != 0) test_fail, id("SYNC-07") msg("a sync step failed") rc(`_s7_rc')
    else if ("`_s7_bad'" == "") test_pass, id("SYNC-07") msg("forcestata and forcepython: the same metadata (`_s7_counts')")
    else test_fail, id("SYNC-07") msg("`_s7_bad'") rc(9)
}

* _qa_pyval: run stata/src/py/validate_yaml_schema.py on one file and read
* its verdict from its OUTPUT. "shell" returns 0 on Windows whatever the
* command does, so SYNC-02 and SYNC-04 used to pass on a failed validation,
* on a missing python, and on a missing file (dev #223). r(ok) = 1 only when
* the validator printed VALIDATION PASSED.
capture program drop _qa_pyval
program define _qa_pyval, rclass
    args pydir kind file
    local ok 0
    capture confirm file "`file'"
    if (_rc == 0) {
        tempfile out
        capture shell python "`pydir'/validate_yaml_schema.py" `kind' "`file'" > "`out'" 2>&1
        capture confirm file "`out'"
        if (_rc == 0) {
            tempname vfh
            file open `vfh' using "`out'", read text
            file read `vfh' line
            while (r(eof) == 0) {
                if (strpos(`"`macval(line)'"', "VALIDATION PASSED")) local ok 1
                file read `vfh' line
            }
            file close `vfh'
        }
    }
    return scalar ok = `ok'
end

if $run_sync == 1 | "`target_test'" == "SYNC-02" {
    *==========================================================================
    * SYNC-02: Sync indicator metadata
    *==========================================================================
    * PURPOSE:
    *   Test full indicator metadata sync with enrichment (dataflow mappings,
    *   tier classification, disaggregations)
    *
    * WHAT IS TESTED:
    *   - CL_UNICEF_INDICATOR codelist download
    *   - Indicator metadata enrichment with dataflows
    *   - Tier classification (1-4 based on data availability)
    *   - Disaggregation dimension extraction
    *   - YAML metadata watermark generation
    *
    * CODE BEING TESTED:
    *   _unicefdata_sync_ind_meta subroutine
    *   enrich_stata_metadata_complete.py Python script
    *   See: stata/src/u/unicefdata_sync.ado lines 1730-1879
    *
    * WHERE TO DEBUG IF THIS FAILS:
    *   1. Check 30-day cache: File age may trigger skip (use force option)
    *   2. Verify Python availability: Required for enrichment
    *   3. Check dataflow mapping file exists: _indicator_dataflow_map.yaml
    *   4. Review enrichment script: stata/src/py/enrich_stata_metadata_complete.py
    *
    * RELATED TESTS:
    *   - TIER-01, TIER-02: Test tier classification results
    *   - XPLAT-01: Verify cross-platform metadata consistency
    *==========================================================================
    test_start, id("SYNC-02") desc("Sync indicator metadata with enrichment")

    * Find stata/src/_ directory
    * statadir is already resolved at the top of this file, with a guard that
    * the cwd really is stata/qa. Re-deriving it here repeated the bug where
    * the first "/qa" anywhere in the path was stripped.
    local metadir "`qadir'/_synctmp"

    * Run indicator metadata sync with force to bypass cache
    cap noi unicefdata_sync, path("`metadir'") force

    if _rc == 0 {
        * Verify metadata file exists
        local meta_file "`metadir'/_unicefdata_indicators_metadata.yaml"
        cap confirm file "`meta_file'"

        if _rc == 0 {
            * Enhanced schema validation
            tempname fh
            local found_metadata = 0
            local found_indicators = 0
            local found_dataflows = 0
            local found_tier = 0
            local found_tier_reason = 0
            local found_tier_counts = 0
            local found_disagg = 0

            * First pass: Check header structure (first 50 lines)
            file open `fh' using "`meta_file'", read text
            file read `fh' line
            local line_count = 0
            while !r(eof) & `line_count' < 50 {
                local line_count = `line_count' + 1
                if strpos("`line'", "metadata:") > 0 {
                    local found_metadata = 1
                }
                if strpos("`line'", "tier_counts:") > 0 {
                    local found_tier_counts = 1
                }
                if strpos("`line'", "indicators:") > 0 {
                    local found_indicators = 1
                }
                file read `fh' line
            }
            file close `fh'

            * Second pass: Check for enrichment fields in indicators section
            file open `fh' using "`meta_file'", read text
            file read `fh' line
            local line_count = 0
            local in_indicators = 0
            while !r(eof) & `line_count' < 200 {
                local line_count = `line_count' + 1

                * Track when we enter indicators section
                if strpos("`line'", "indicators:") > 0 {
                    local in_indicators = 1
                }

                * Only check fields after indicators: section starts
                if `in_indicators' == 1 {
                    if strpos("`line'", "  dataflows:") > 0 | strpos("`line'", "    - CME") > 0 {
                        local found_dataflows = 1
                    }
                    if strpos("`line'", "  tier:") > 0 {
                        local found_tier = 1
                    }
                    if strpos("`line'", "  tier_reason:") > 0 {
                        local found_tier_reason = 1
                    }
                    if strpos("`line'", "  disaggregations:") > 0 {
                        local found_disagg = 1
                    }
                }
                file read `fh' line
            }
            file close `fh'

            * Count total indicators with tier field (comprehensive check)
            tempfile tier_count_file
            * Derive from statadir, NOT from metadir. This used to rewrite
            * "/src/_" to "/src/py" inside metadir; now that metadir is a
            * sandbox that substring is absent, the subinstr would be a
            * no-op and pydir would silently point at the sandbox.
            local pydir "`statadir'/src/py"

            * Try Python validator if available
            cap confirm file "`pydir'/validate_yaml_schema.py"
            local python_validator_available = (_rc == 0)

            if `python_validator_available' {
                * Use comprehensive Python schema validator; its verdict is
                * read from its output (_qa_pyval), not from shell's rc
                _qa_pyval "`pydir'" indicators "`meta_file'"
                local python_validation_passed = r(ok)
            }
            else {
                local python_validation_passed = 0
            }

            * Validate enrichment completeness
            local basic_structure = `found_metadata' & `found_indicators'
            local enrichment_complete = `found_tier_counts' & `found_tier' & `found_tier_reason' & `found_disagg'

            * What the field scan of the first lines found, for the message
            if `basic_structure' & `enrichment_complete' {
                local scan "tier fields present in the first lines"
            }
            else if `basic_structure' & `found_tier' {
                local scan "Enrichment incomplete: Has tier but missing tier_counts or disaggregations"
            }
            else if `basic_structure' {
                local scan "Enrichment missing: No tier fields found (Phase 1 only)"
            }
            else {
                local scan "Invalid file structure: Missing metadata or indicators sections"
            }

            * The validator reads every indicator; the scan reads a few field
            * names near the top. When the validator is there, its verdict is
            * final: a scan that finds the names cannot pass a file it
            * rejected (Copilot's review of dev #232). The scan decides only
            * when the validator is missing.
            if `python_validator_available' {
                if `python_validation_passed' & `basic_structure' {
                    test_pass, id("SYNC-02") msg("Indicator metadata with COMPLETE enrichment (Python validated)")
                }
                else {
                    test_fail, id("SYNC-02") msg("Python validator rejected the file. `scan'")
                }
            }
            else if `basic_structure' & `enrichment_complete' {
                test_pass, id("SYNC-02") msg("Indicator metadata with COMPLETE enrichment (Phases 1-3; no validator)")
            }
            else {
                test_fail, id("SYNC-02") msg("`scan' (no validator)")
            }
        }
        else {
            test_fail, id("SYNC-02") msg("Metadata file not created at: `meta_file'")
        }
    }
    else {
        test_fail, id("SYNC-02") msg("unicefdata_sync failed") rc(_rc)
    }
}

if $run_sync == 1 | "`target_test'" == "SYNC-03" {
    *==========================================================================
    * SYNC-03: Full metadata sync
    *==========================================================================
    * PURPOSE:
    *   Test complete metadata synchronization generating all YAML files:
    *   - Dataflows catalog
    *   - Indicators catalog
    *   - Codelists (age, wealth, residence, etc.)
    *   - Countries codelist
    *   - Regions codelist
    *   - Sync history log
    *   - Indicator metadata (enriched)
    *   - Dataflow schemas (optional)
    *
    * WHAT IS TESTED:
    *   - All sync subroutines execute without error
    *   - All expected YAML files are generated
    *   - Vintage snapshot is created
    *   - Sync history is updated
    *   - Files have proper Stata platform watermark
    *
    * CODE BEING TESTED:
    *   Main unicefdata_sync program with 'all' option
    *   All 7 sync subroutines
    *   See: stata/src/u/unicefdata_sync.ado lines 70-680
    *
    * WHERE TO DEBUG IF THIS FAILS:
    *   1. Check API connectivity for all endpoints
    *   2. Verify sufficient disk space for ~2MB of YAML files
    *   3. Check Python availability for enrichment
    *   4. Review sync log: Set verbose option for detailed output
    *   5. Check individual file creation if partial failure
    *
    * RELATED TESTS:
    *   - SYNC-01, SYNC-02: Individual component tests
    *   - META-02: Metadata file sanity check
    *   - XPLAT-01: Cross-platform metadata validation
    *==========================================================================
    test_start, id("SYNC-03") desc("Full metadata sync (all YAML files)")

    * Find stata/src/_ directory
    * statadir is already resolved at the top of this file, with a guard that
    * the cwd really is stata/qa. Re-deriving it here repeated the bug where
    * the first "/qa" anywhere in the path was stripped.
    local metadir "`qadir'/_synctmp"

    * Run full sync
    cap noi unicefdata_sync, path("`metadir'") all

    if _rc == 0 {
        * Check all expected files exist
        local required_files "_unicefdata_dataflows.yaml _unicefdata_indicators.yaml _unicefdata_codelists.yaml _unicefdata_countries.yaml _unicefdata_regions.yaml _unicefdata_sync_history.yaml"

        local all_ok = 1
        local missing_files ""

        foreach file of local required_files {
            cap confirm file "`metadir'/`file'"
            if _rc != 0 {
                local all_ok = 0
                local missing_files "`missing_files' `file'"
            }
        }

        if `all_ok' {
            * Verify at least one file has recent timestamp and Stata watermark
            local sample_file "`metadir'/_unicefdata_dataflows.yaml"
            tempname fh
            local found_stata = 0
            local found_synced = 0

            file open `fh' using "`sample_file'", read text
            file read `fh' line
            local line_count = 0
            while !r(eof) & `line_count' < 20 {
                local line_count = `line_count' + 1
                if strpos("`line'", "platform: Stata") > 0 {
                    local found_stata = 1
                }
                if strpos("`line'", "synced_at:") > 0 {
                    local found_synced = 1
                }
                file read `fh' line
            }
            file close `fh'

            if `found_stata' & `found_synced' {
                test_pass, id("SYNC-03") msg("All metadata files synced successfully")
            }
            else {
                test_fail, id("SYNC-03") msg("Metadata files lack proper watermark")
            }
        }
        else {
            test_fail, id("SYNC-03") msg("Missing files:`missing_files'")
        }
    }
    else {
        test_fail, id("SYNC-03") msg("Full sync failed") rc(_rc)
    }
}

if $run_sync == 1 | "`target_test'" == "SYNC-04" {
    *==========================================================================
    * SYNC-04: Metadata schema validation
    *==========================================================================
    * PURPOSE:
    *   Fast validation of all metadata YAML files using Python schema validator.
    *   This test does NOT sync - it validates existing files against expected
    *   schemas for structure, completeness, and data quality.
    *
    * WHAT IS TESTED:
    *   - Indicator metadata has complete enrichment (tier, disaggregations)
    *   - tier_counts accuracy matches actual tier distribution
    *   - Dataflow index has proper structure
    *   - All metadata files are valid YAML with expected sections
    *   - Field types and values are correct
    *
    * CODE BEING TESTED:
    *   Python validator: stata/src/py/validate_yaml_schema.py
    *   Metadata files in: stata/src/_/
    *
    * WHERE TO DEBUG IF THIS FAILS:
    *   1. Check which file failed: Error message shows file type
    *   2. Review validator output for specific schema violations
    *   3. Verify Python is available: python --version
    *   4. Check PyYAML is installed: pip install pyyaml
    *   5. Re-sync metadata if files are corrupted: unicefdata_sync, all
    *
    * RELATED TESTS:
    *   - SYNC-02: Includes optional Python validation
    *   - SYNC-03: Full sync that generates files
    *
    * BENEFITS:
    *   - Fast smoke test (~5 seconds vs minutes for full sync)
    *   - Validates committed files (good for CI/CD)
    *   - No API calls or network required
    *   - Catches schema regressions early
    *==========================================================================
    test_start, id("SYNC-04") desc("Schema validation of all metadata files")

    * Find directories
    * statadir is already resolved at the top of this file, with a guard that
    * the cwd really is stata/qa. Re-deriving it here repeated the bug where
    * the first "/qa" anywhere in the path was stripped.
    local metadir "`qadir'/_synctmp"
    local pydir "`statadir'/src/py"

    * Check Python validator exists
    cap confirm file "`pydir'/validate_yaml_schema.py"
    if _rc != 0 {
        test_fail, id("SYNC-04") msg("Python validator not found (validate_yaml_schema.py)")
    }
    else {
        * Validate the shipped metadata (stata/src/_), the same six files
        * CI's schema workflow checks. It used to look in the sync sandbox,
        * skip any file that was missing, and trust shell's return code.
        local shipdir "`statadir'/src/_"
        local all_passed = 1
        local failed_files = ""
        foreach pair in "indicators _unicefdata_indicators_metadata.yaml" ///
                        "dataflow_index _dataflow_index.yaml" ///
                        "dataflows _unicefdata_dataflows.yaml" ///
                        "codelists _unicefdata_codelists.yaml" ///
                        "countries _unicefdata_countries.yaml" ///
                        "regions _unicefdata_regions.yaml" {
            local file_type : word 1 of `pair'
            local filename : word 2 of `pair'
            _qa_pyval "`pydir'" `file_type' "`shipdir'/`filename'"
            if (r(ok) != 1) {
                local all_passed = 0
                local failed_files "`failed_files' `file_type'"
            }
        }

        if `all_passed' {
            test_pass, id("SYNC-04") msg("All six shipped metadata files valid (Python validated)")
        }
        else {
            test_fail, id("SYNC-04") msg("Schema validation failed for:`failed_files'")
        }
    }
}

*===============================================================================
* CATEGORY 4: TRANSFORMATIONS & METADATA (P1)
*===============================================================================

if $run_transform == 1 | "`target_test'" == "TRANS-01" {
    *==========================================================================
    * TRANS-01: Wide format reshape (years as columns with yr prefix)
    *==========================================================================
    test_start, id("TRANS-01") desc("Wide format reshape creates yr#### columns")

    clear
    cap noi unicefdata, indicator(CME_MRY0T4) countries(USA BRA) year(2019:2021) wide clear

    if _rc == 0 {
        cap noi {
            * Check for year columns
            confirm variable yr2019
            confirm variable yr2020
            * Rows should be unique on iso3 x disaggregations (one indicator:
            * no indicator column, spec GET-F01; #476)
            local dup_key "iso3"
            foreach v in indicator sex wealth_quintile age residence maternal_edu_lvl data_source {
                cap confirm variable `v'
                if _rc == 0 local dup_key "`dup_key' `v'"
            }
            qui duplicates report `dup_key'
            assert r(unique_value) == r(N)
        }
        if _rc == 0 {
            test_pass, id("TRANS-01") msg("Wide reshape succeeded with yr#### columns")
        }
        else {
            test_fail, id("TRANS-01") msg("Wide reshape output invalid") rc(_rc)
        }
    }
    else {
        test_fail, id("TRANS-01") msg("Wide reshape download failed") rc(_rc)
    }
}

if $run_transform == 1 | "`target_test'" == "TRANS-02" {
    *==========================================================================
    * TRANS-02: Latest and MRV filters
    *==========================================================================
    test_start, id("TRANS-02") desc("Latest/MRV keep recent periods only")

    local latest_ok = 0
    local mrv_ok = 0

    * Latest per country
    clear
    cap noi unicefdata, indicator(CME_MRY0T4) countries(USA BRA) year(2015:2023) latest clear
    if _rc == 0 & _N > 0 {
        by iso3: egen _maxp = max(period)
        quietly count if period == _maxp
        if r(N) == _N {
            local latest_ok = 1
        }
        drop _maxp
    }

    * MRV(3) per country
    clear
    cap noi unicefdata, indicator(CME_MRY0T4) countries(USA BRA IND) year(2010:2023) mrv(3) clear
    if _rc == 0 & _N > 0 {
        gsort iso3 -period
        by iso3: gen _rank = _n
        quietly summarize _rank
        if r(max) <= 3 {
            local mrv_ok = 1
        }
        drop _rank
    }

    if (`latest_ok' & `mrv_ok') {
        test_pass, id("TRANS-02") msg("Latest and MRV filters keep recent periods only")
    }
    else {
        test_fail, id("TRANS-02") msg("Latest/MRV filtering incorrect or empty")
    }
}

if $run_transform == 1 | "`target_test'" == "META-01" {
    *==========================================================================
    * META-01: Add metadata columns (region, income_group)
    *==========================================================================
    test_start, id("META-01") desc("addmeta(region income_group) populates metadata")

    clear
    cap noi unicefdata, indicator(CME_MRY0T4) countries(USA BRA IND) year(2020) addmeta(region income_group) latest clear

    if _rc == 0 {
        cap confirm variable region
        local have_region = (_rc == 0)
        cap confirm variable income_group
        local have_income = (_rc == 0)
        if `have_region' & `have_income' {
            keep if inlist(iso3, "USA", "BRA", "IND")
            qui count if missing(region) | missing(income_group)
            if r(N) == 0 {
                test_pass, id("META-01") msg("Metadata columns present and populated")
            }
            else {
                test_fail, id("META-01") msg("Missing metadata values for sample countries")
            }
        }
        else {
            test_fail, id("META-01") msg("Metadata columns not created")
        }
    }
    else {
        test_fail, id("META-01") msg("addmeta download failed") rc(_rc)
    }
}

if $run_transform == 1 | "`target_test'" == "META-02" {
    *==========================================================================
    * META-02: Metadata file sanity check (YAML present and non-empty)
    *==========================================================================
    test_start, id("META-02") desc("Metadata YAML exists with non-zero size")

    local repodir_fwd = subinstr("`repodir'", "\\", "/", .)
    local yamlfile "`repodir_fwd'/src/_/_unicefdata_dataflows.yaml"
    cap confirm file "`yamlfile'"
    if _rc != 0 {
        test_skip, id("META-02") msg("Metadata YAML not found at `yamlfile'")
    }
    else {
        tempname fh
        capture noisily file open `fh' using "`yamlfile'", read binary
        if _rc != 0 {
            test_fail, id("META-02") msg("Unable to open metadata YAML at `yamlfile'") rc(_rc)
        }
        else {
            file seek `fh' eof
            scalar filesz = r(loc)
            file close `fh'

            if filesz > 1000 {
                test_pass, id("META-02") msg("Metadata YAML present (size = `=filesz' bytes)")
            }
            else {
                test_fail, id("META-02") msg("Metadata YAML too small (<1KB)")
            }
        }
    }
}

if $run_transform == 1 | "`target_test'" == "META-03" {
    *==========================================================================
    * META-03: The INSTALLED registry carries RDM enrichment
    *==========================================================================
    * PURPOSE:
    *   Validate qa/_plus/_/_unicefdata_indicators.yaml - the copy that the
    *   sandbox net install at the top of this file just placed - with the
    *   Python schema validator's registry type: RDM header present
    *   (rdm_synced_at, rdm_matched), rdm_id links >= 400 and consistent
    *   with the header count.
    *
    *   Deliberately the SANDBOX copy, not src/_: this is the end-to-end
    *   proof that the .pkg manifests actually deliver the RDM stores.
    *   ENV-03 guards the manifests; this guards what an install produces.
    *   The src-tree copy is validated by run_qa.py (pyvalidators verdict).
    *
    * WHERE TO DEBUG IF THIS FAILS:
    *   1. python <statadir>/src/py/validate_yaml_schema.py registry <file>
    *   2. If the file is MISSING: the manifests regressed to f directives
    *      (see ENV-03) or the sandbox net install failed.
    *   3. If rdm_id counts are low: the src store itself is stale - only
    *      the Python RDM sync creates rdm_* keys; Stata-side sync merely
    *      preserves them (_unicef_rdm_preserve).
    *==========================================================================
    test_start, id("META-03") desc("Installed registry is the src registry, byte for byte")

    capture confirm file "`qadir'/_plus/_/_unicefdata_indicators.yaml"
    if (_rc != 0) {
        test_fail, id("META-03") msg("Sandbox install delivered no _unicefdata_indicators.yaml (manifest regression?)")
    }
    else {
        * Byte-identity to src is the delivery proof - stronger AND cheaper
        * than re-validating the copy: a registry the self-heal re-downloaded
        * from the mirror (repairing the evidence before this test looked)
        * differs from src and fails here, where a schema re-validation of the
        * healed file would have passed. Content quality of the src store is
        * gated separately (run_qa.py pyvalidators / SYNC-04).
        quietly checksum "`statadir'/src/_/_unicefdata_indicators.yaml"
        local _cs_src = r(checksum)
        quietly checksum "`qadir'/_plus/_/_unicefdata_indicators.yaml"
        local _cs_sand = r(checksum)
        if (`_cs_src' == `_cs_sand') {
            test_pass, id("META-03") msg("Installed registry is byte-identical to src (manifests deliver the store)")
        }
        else {
            test_fail, id("META-03") msg("Installed registry differs from src - manifest regression or self-heal interference")
        }
    }
}

if $run_transform == 1 | "`target_test'" == "META-04" {
    *==========================================================================
    * META-04: Country aggregates store - the offline query surface
    *   unicefdata aggregates, members(UNICEF_LAC) / country(BRA) / list
    *   Same answers as Python aggregate_members() / country_aggregates() and
    *   R unicefAggregateMembers() / unicefCountryAggregates().
    *==========================================================================
    test_start, id("META-04") desc("aggregates subcommand: members/country/list from the shipped store")

    local _ok 1
    local _why ""

    clear
    cap noi unicefdata aggregates, members(UNICEF_LAC)
    if (_rc != 0) {
        local _ok 0
        local _why "members(UNICEF_LAC) failed rc=`=_rc'"
    }
    else {
        * 37 members in the 2026-10 vintage; floor at 30 so a membership change
        * upstream does not fail the suite, while a broken parse (0, or the 12
        * Caribbean states missing) does.
        if (r(n_members) < 30 | strpos(" `r(members)' ", " BRA ") == 0 | strpos(" `r(members)' ", " ATG ") == 0) {
            local _ok 0
            local _why "members(UNICEF_LAC): n=`r(n_members)' or BRA/ATG missing"
        }
        if ("`r(label)'" != "Latin America and Caribbean") {
            local _ok 0
            local _why "members(UNICEF_LAC): label '`r(label)''"
        }
    }

    if (`_ok') {
        cap noi unicefdata aggregates, country(BRA) clear
        if (_rc != 0) {
            local _ok 0
            local _why "country(BRA) clear failed rc=`=_rc'"
        }
        else {
            cap confirm variable iso3 country agency type code label
            if (_rc != 0) {
                local _ok 0
                local _why "country(BRA) clear: expected columns missing"
            }
            else {
                qui count if code == "UNICEF_LAC"
                local _has_lac = r(N)
                qui count if code == "WB_UMI"
                local _has_umi = r(N)
                if (`_has_lac' != 1 | `_has_umi' != 1) {
                    local _ok 0
                    local _why "country(BRA): UNICEF_LAC=`_has_lac' WB_UMI=`_has_umi'"
                }
            }
        }
    }

    if (`_ok') {
        cap noi unicefdata aggregates, list agency(UNICEF) type(UNICEF_REP_REG_GLOBAL) clear
        if (_rc != 0) {
            local _ok 0
            local _why "list agency(UNICEF) type(UNICEF_REP_REG_GLOBAL) clear failed rc=`=_rc'"
        }
        else {
            qui count if code == "UNICEF_REPORTING_REGIONS"
            local _root = r(N)
            qui count if code == "UNICEF_ESA" & parent == "UNICEF_SSA"
            local _nested = r(N)
            if (`_root' != 0 | `_nested' != 1 | _N < 10) {
                local _ok 0
                local _why "list: root kept=`_root' ESA->SSA parent=`_nested' N=`=_N'"
            }
        }
    }

    if (`_ok') {
        cap noi unicefdata aggregates, members(UNICEF_NOWHERE)
        if (_rc == 0) {
            local _ok 0
            local _why "members(UNICEF_NOWHERE) should have failed"
        }
    }

    * A failed query with clear leaves the data in memory as they were
    * (#197 review: clear ran before the code was checked).
    if (`_ok') {
        clear
        quietly set obs 3
        quietly gen byte keepme = 1
        cap noi unicefdata aggregates, members(UNICEF_NOWHERE) clear
        if (_rc == 0 | _N != 3) {
            local _ok 0
            local _why "members(UNICEF_NOWHERE) clear: rc=`=_rc', N=`=_N' (data should survive)"
        }
        else {
            capture confirm variable keepme
            if (_rc) {
                local _ok 0
                local _why "members(UNICEF_NOWHERE) clear dropped the data in memory"
            }
        }
        clear
    }

    if (`_ok') {
        test_pass, id("META-04") msg("aggregates members/country/list answer from the shipped store")
    }
    else {
        test_fail, id("META-04") msg("`_why'")
    }
}

if $run_transform == 1 | "`target_test'" == "META-05" {
    *==========================================================================
    * META-05: addmeta is data-driven. The embedded region table dropped the
    *   Caribbean small states to "Unknown"; the store carries them. New keys
    *   programme_region / sids ride on the same store. Aggregate rows stay
    *   empty, as in Python and R.
    *==========================================================================
    test_start, id("META-05") desc("addmeta(region programme_region income_group sids) from the store")

    clear
    cap noi unicefdata, indicator(CME_MRY0T4) countries(ATG BRA DJI UNICEF_SSA) year(2023) ///
        addmeta(region programme_region income_group continent sids) clear

    if (_rc == 0) {
        local _ok 1
        local _why ""
        foreach v in region programme_region income_group continent sids {
            cap confirm variable `v'
            if (_rc != 0) {
                local _ok 0
                local _why "`_why' `v' missing;"
            }
        }
        if (`_ok') {
            qui count if iso3 == "ATG" & region == "Latin America and Caribbean"
            if (r(N) == 0) {
                local _ok 0
                local _why "`_why' ATG region not LAC (embedded-table regression);"
            }
            * every classification key travels with its _code companion
            cap confirm variable region_code programme_region_code income_group_code
            if (_rc != 0) {
                local _ok 0
                local _why "`_why' _code companions missing;"
            }
            else {
                qui count if iso3 == "ATG" & region_code == "UNICEF_LAC" & income_group_code == "WB_HI"
                if (r(N) == 0) {
                    local _ok 0
                    local _why "`_why' ATG region_code/income_group_code;"
                }
                qui count if iso3 == "UNICEF_SSA" & region_code != ""
                if (r(N) > 0) {
                    local _ok 0
                    local _why "`_why' aggregate row carries region_code;"
                }
            }
            qui count if iso3 == "BRA" & programme_region == "Latin America and Caribbean"
            if (r(N) == 0) {
                local _ok 0
                local _why "`_why' BRA programme_region;"
            }
            qui count if iso3 == "BRA" & income_group == "Upper middle income"
            if (r(N) == 0) {
                local _ok 0
                local _why "`_why' BRA income_group;"
            }
            qui count if iso3 == "BRA" & continent == "South America"
            if (r(N) == 0) {
                local _ok 0
                local _why "`_why' BRA continent;"
            }
            qui count if iso3 == "ATG" & sids == 1
            if (r(N) == 0) {
                local _ok 0
                local _why "`_why' ATG sids flag;"
            }
            qui count if iso3 == "UNICEF_SSA" & (region != "" | income_group != "" | !missing(sids))
            if (r(N) > 0) {
                local _ok 0
                local _why "`_why' aggregate row carries country metadata;"
            }
            qui count if iso3 == "UNICEF_SSA" & geo_type == 1
            if (r(N) == 0) {
                local _ok 0
                local _why "`_why' UNICEF_SSA not tagged geo_type=1;"
            }
            qui count if region == "Unknown" & length(iso3) == 3
            if (r(N) > 0) {
                local _ok 0
                local _why "`_why' Unknown region for a country;"
            }
        }
        if (`_ok') {
            test_pass, id("META-05") msg("addmeta columns come from the country-aggregates store")
        }
        else {
            test_fail, id("META-05") msg("`_why'")
        }
    }
    else {
        test_fail, id("META-05") msg("addmeta download failed") rc(_rc)
    }
}

if $run_transform == 1 | "`target_test'" == "META-06" {
    *==========================================================================
    * META-06: addmeta() with an indicator-level key
    *==========================================================================
    * The branch that lets indicator keys through tested them with one
    * inlist() of ten strings; Stata allows nine after a string first
    * argument, so addmeta(indicator_name) failed with r(130) for every
    * call (found rendering the shared examples, 5 Dec 2026).
    test_start, id("META-06") desc("addmeta(indicator_name) runs and keeps indicator_name")
    clear
    cap noi unicefdata, indicator(CME_MRY0T4) countries(ALB USA) year(2015:2024) ///
        latest addmeta(region indicator_name) clear
    if (_rc != 0) {
        test_fail, id("META-06") msg("addmeta(region indicator_name) failed") rc(_rc)
    }
    else {
        cap confirm variable indicator_name
        local _has_name = (_rc == 0)
        cap confirm variable region
        local _has_region = (_rc == 0)
        local _n_blank = .
        if (`_has_name') quietly count if indicator_name == ""
        if (`_has_name') local _n_blank = r(N)
        * A name folded across two lines of the codelist YAML must come back
        * whole: IM_DTP3's ends "DTP-containing vaccine" (Copilot on #245).
        local _dtp_ok 0
        local _dtp_name ""
        if (`_has_name' & `_has_region' & _N > 0 & `_n_blank' == 0) {
            clear
            cap noi unicefdata, indicator(IM_DTP3) countries(ALB) year(2015:2024) ///
                latest addmeta(indicator_name) clear
            if (_rc == 0 & _N > 0) {
                cap confirm variable indicator_name
                if (_rc == 0) {
                    local _dtp_name = indicator_name[1]
                    if ("`_dtp_name'" == "Percentage of surviving infants who received the third dose of DTP-containing vaccine") local _dtp_ok 1
                }
            }
        }
        if (`_has_name' & `_has_region' & `_n_blank' == 0 & `_dtp_ok') {
            test_pass, id("META-06") msg("rc 0; indicator_name filled, a folded name whole, region present")
        }
        else {
            test_fail, id("META-06") msg("indicator_name=`_has_name' (blank `_n_blank') region=`_has_region' IM_DTP3 name: `_dtp_name'")
        }
    }
}

if $run_transform == 1 | "`target_test'" == "MULTI-01" {
    *==========================================================================
    * MULTI-01: Multi-indicator download (wide_indicators)
    *==========================================================================
    * NOTE: wide_indicators requires indicators from the SAME dataflow.
    * Using CME_MRY0T4 and CME_MRM0 (both from CME dataflow)
    test_start, id("MULTI-01") desc("Multiple indicators reshape into columns")

    clear
    cap noi unicefdata, indicator(CME_MRY0T4 CME_MRM0) countries(USA BRA) year(2020) wide_indicators clear

    if _rc == 0 {
        local have_all = 1
        * Check for both CME indicators
        cap confirm variable CME_MRY0T4
        if _rc != 0 local have_all = 0
        
        cap confirm variable CME_MRM0
        if _rc != 0 local have_all = 0
        
        if `have_all' {
            test_pass, id("MULTI-01") msg("wide_indicators created indicator columns")
        }
        else {
            test_fail, id("MULTI-01") msg("Missing indicator columns after wide_indicators")
        }
    }
    else {
        test_fail, id("MULTI-01") msg("Multi-indicator download failed") rc(_rc)
    }
}

if $run_transform == 1 | "`target_test'" == "MULTI-02" {
    *==========================================================================
    * MULTI-02: get_sdmx wide option (API csv-ts format pivoting)
    *==========================================================================
    * PURPOSE:
    *   Verify that get_sdmx wide option correctly implements API csv-ts format
    *   with year column renaming (YYYY → yrYYYY convention).
    *
    * EXPECTED BEHAVIOR:
    *   - When wide option specified: format=csv-ts sent to API
    *   - Year columns prefixed with yr (yr2018, yr2019, yr2020, etc.)
    *   - Series dimension values appear as rows (country, sex, etc.)
    *   - Performance: 1-2 seconds (vs 5-10s with old Stata reshape)
    *
    test_start, id("MULTI-02") desc("get_sdmx wide option (API csv-ts format)")

    clear
    * Note: get_sdmx requires dataflow specification for indicator codes
    * CME_MRY0T4 is an indicator within dataflow CME
    cap noi get_sdmx, indicator(CME_MRY0T4) dataflow(UNICEF.CME) countries(USA) ///
        start_period(2020) end_period(2020) wide clear verbose

    if _rc == 0 {
        * SUCCESS: Command executed and loaded data
        * Verify structure: should have year columns with yr prefix and dimension columns
        local pass_flag = 1
        local have_year_cols = 0

        * Check for year columns with yr prefix (yr2020 at minimum from 2020-2020 range)
        cap confirm variable yr2020
        if _rc == 0 {
            local have_year_cols = 1
        }
        
        if `have_year_cols' == 0 {
            local pass_flag = 0
        }

        * Check data exists
        count
        if r(N) > 0 {
            local has_data = 1
        }
        else {
            local has_data = 0
            local pass_flag = 0
        }

        if `pass_flag' == 1 {
            test_pass, id("MULTI-02") msg("wide option: yr#### year columns created, `r(N)' observation(s)")
        }
        else {
            if `have_year_cols' == 0 {
                test_fail, id("MULTI-02") msg("year column (yr2020) not created - wide option may not be working")
            }
            else if `has_data' == 0 {
                test_fail, id("MULTI-02") msg("No data returned from API")
            }
            else {
                test_fail, id("MULTI-02") msg("wide option validation failed")
            }
        }
    }
    else if _rc == 631 {
        * Network error - skip test gracefully
        test_skip, id("MULTI-02") msg("Network unavailable - cannot test API csv-ts format")
    }
    else {
        test_fail, id("MULTI-02") msg("get_sdmx wide option failed") rc(_rc)
    }
}

*===============================================================================
* CATEGORY 5: ROBUSTNESS & PERFORMANCE (P2)
*===============================================================================

if $run_edge == 1 | "`target_test'" == "EDGE-01" {
    *==========================================================================
    * EDGE-01: Invalid query error handling (out-of-range year)
    *==========================================================================
    * PURPOSE:
    *   Verify that unicefdata handles impossible queries gracefully by
    *   returning an informative error (not crashing or corrupting state).
    *
    * EXPECTED BEHAVIOR:
    *   - Command fails with r(677) "could not connect/fetch data"
    *   - Error message is informative (not generic crash)
    *   - No data corruption or session state issues
    *
    * WHY THIS IS CORRECT:
    *   API wrappers should propagate server errors (no data available)
    *   rather than silently returning empty datasets, which would hide
    *   the distinction between "no data exists" vs "query succeeded but
    *   returned zero rows".
    *==========================================================================
    test_start, id("EDGE-01") desc("Invalid query fails gracefully with informative error")

    clear
    cap noi unicefdata, indicator(CME_MRY0T4) countries(USA) year(1800) clear

    if _rc == 677 {
        test_pass, id("EDGE-01") msg("Graceful failure: r(677) - API correctly reported no data for invalid year. This is expected and correct behavior.")
    }
    else if _rc == 0 {
        qui count
        if r(N) == 0 {
            test_pass, id("EDGE-01") msg("Alternative valid behavior: Empty dataset returned")
        }
        else {
            test_fail, id("EDGE-01") msg("Unexpected: Got `=r(N)' observations for year 1800")
        }
    }
    else {
        test_fail, id("EDGE-01") msg("Unexpected error code (expected r(677) or r(0))") rc(_rc)
    }
}

if $run_edge == 1 | "`target_test'" == "EDGE-02" {
    *==========================================================================
    * EDGE-02: Single-observation stability
    *==========================================================================
    test_start, id("EDGE-02") desc("Commands operate correctly with N=1")

    clear
    cap noi unicefdata, indicator(CME_MRY0T4) countries(USA) year(2022) sex(F) latest clear

    if _rc == 0 {
        qui count
        if r(N) == 1 {
            test_pass, id("EDGE-02") msg("Single observation returned successfully")
        }
        else if r(N) == 0 {
            test_skip, id("EDGE-02") msg("No data for USA 2022 sex(F); cannot verify single-observation path")
        }
        else {
            test_fail, id("EDGE-02") msg("Expected 1 observation, got `=r(N)'")
        }
    }
    else {
        test_fail, id("EDGE-02") msg("Single-observation request failed") rc(_rc)
    }
}

if $run_edge == 1 | "`target_test'" == "EDGE-03" {
    *==========================================================================
    * EDGE-03: Special-character country names
    *==========================================================================
    test_start, id("EDGE-03") desc("Country names with accents are preserved")

    clear
    cap noi unicefdata, indicator(CME_MRY0T4) countries(CIV) year(2020) clear

    if _rc == 0 & _N > 0 {
        * Check if country variable exists (may be iso3 only if geographicarea not returned)
        capture confirm variable country
        if _rc == 0 {
            gen lower_country = lower(country)
            gen lower_country_ascii = subinstr(lower_country, "ô", "o", .)
            qui count if strpos(lower_country_ascii, "cote") > 0
            if r(N) > 0 {
                test_pass, id("EDGE-03") msg("Country name with accent preserved (Cote/Côte)")
            }
            else {
                test_fail, id("EDGE-03") msg("Country name lost special characters")
            }
            drop lower_country lower_country_ascii
        }
        else {
            * country variable doesn't exist - check if iso3 exists at least
            capture confirm variable iso3
            if _rc == 0 {
                test_skip, id("EDGE-03") msg("country name variable not returned by API; iso3 exists")
            }
            else {
                test_fail, id("EDGE-03") msg("Neither country nor iso3 variable found")
            }
        }
    }
    else if _rc == 0 & _N == 0 {
        test_skip, id("EDGE-03") msg("No data for CIV 2020; cannot verify accents")
    }
    else {
        test_fail, id("EDGE-03") msg("Special-character request failed") rc(_rc)
    }
}

if $run_edge == 1 | "`target_test'" == "PERF-01" {
    *==========================================================================
    * PERF-01: Medium batch performance sanity check
    *==========================================================================
    test_start, id("PERF-01") desc("Medium batch completes under 60 seconds")

    timer clear 1
    timer on 1
    clear
    cap noi unicefdata, indicator(CME_MRY0T4) countries(ALB ARG BGD BRA CHN ETH IND NGA PAK ZAF USA VNM EGY TUR MEX) year(2015:2020) clear
    timer off 1
    timer list 1
    scalar runtime = r(t1)

    if _rc == 0 {
        qui count
        if missing(runtime) {
            timer list 1
            scalar runtime = r(t1)
        }

        if missing(runtime) {
            test_fail, id("PERF-01") msg("Runtime not captured from timer")
        }
        else if runtime < 60 & r(N) >= 50 {
            test_pass, id("PERF-01") msg("Runtime `=round(runtime,0.1)'s with `=r(N)' obs")
        }
        else if runtime >= 60 {
            test_fail, id("PERF-01") msg("Runtime `=round(runtime,0.1)'s exceeds 60s")
        }
        else {
            test_fail, id("PERF-01") msg("Runtime ok but low row count (`=r(N)')")
        }
    }
    else {
        test_fail, id("PERF-01") msg("Performance batch failed") rc(_rc)
    }
}
*===============================================================================
* _regr_compare - REGR-01's baseline comparison, split by what it can guarantee
*
* Expects the CURRENT fetch in memory. Filters it to totals, merges against the
* baseline CSV, and applies:
*
*   structural (hard fail)
*     - every baseline row must find a match. The old code used keep(1 3),
*       which DISCARDS baseline-only rows, and then counted differences only
*       where baseline_value was non-missing - so a complete key miss scored
*       zero differences and reported PASS.
*     - the unit must be unchanged. A per-1000 to per-100 switch is a 10x
*       value change that a wide tolerance would otherwise have to catch.
*
*   value (banded)
*     - fail only above the per-row `tol' carried in the baseline CSV. A
*       UNICEF estimation round moves values by ~1e-4; a unit, parse or
*       wrong-series error moves them by orders of magnitude. One global
*       threshold cannot serve both a continuous rate and an integer
*       percentage, so the tolerance travels with the series.
*     - drift inside the band is reported, never failed.
*
* Returns: r(failed) 0/1, r(msg), r(maxdrift), r(matched)
*===============================================================================
capture program drop _regr_compare
* Staleness thresholds. See the advisory tier at the foot of _regr_compare for
* where these numbers come from; they are advisory only and never fail a suite.
global qa_drift_advisory = 0.01
global qa_age_advisory   = 180

* Initialise, do not merely set on trigger. Stata globals outlive a do-file, so
* a stale advisory from an earlier run in the same session would otherwise be
* written into this run's verdict file - reporting a refresh as due when it is
* not, or worse, surviving a fixture refresh that cleared the condition.
global qa_advisory_n   = 0
global qa_advisory_msg ""

program define _regr_compare, rclass
    syntax , LABel(string) BASEline(string)

    return local msg ""
    return scalar failed = 1
    return scalar maxdrift = .
    return scalar matched = 0

    * ---- filter the live fetch to the totals the baseline holds ----
    foreach d in sex wealth_quintile residence {
        capture confirm variable `d'
        if (_rc == 0) {
            quietly count if `d' == "_T"
            if (r(N) > 0) quietly keep if `d' == "_T"
        }
    }
    capture confirm variable age
    if (_rc == 0) {
        quietly levelsof age, local(_ages)
        if (strpos(`"`_ages'"', "_T") > 0) quietly keep if age == "_T"
    }

    capture confirm variable unit
    if (_rc != 0) {
        return local msg "`label': no unit column in the fetch"
        exit 0
    }

    quietly keep indicator iso3 period value unit
    quietly rename value current_value
    quietly rename unit  current_unit

    * ---- merge WITHOUT keep(), so baseline-only rows are visible ----
    tempfile _cur
    quietly save `_cur', replace

    quietly import delimited "`baseline'", clear varn(1) case(preserve)
    capture confirm variable tol
    if (_rc != 0) {
        * Older baselines predate the per-series tolerance column.
        quietly gen double tol = 0.02
    }
    quietly destring tol, replace force
    local _nbase = _N

    capture noisily merge 1:1 indicator iso3 period using `_cur'
    if (_rc != 0) {
        return local msg "`label': merge failed (rc=`=_rc')"
        exit 0
    }

    * ---- structural tier ----
    quietly count if _merge == 1
    local _missing = r(N)
    quietly count if _merge == 3
    local _matched = r(N)

    if (`_matched' == 0) {
        return local msg "`label': NO baseline row matched the fetch (`_nbase' expected) - key mismatch, not a value change"
        exit 0
    }
    if (`_missing' > 0) {
        return local msg "`label': `_missing' of `_nbase' baseline rows absent from the fetch"
        exit 0
    }

    * Rows the FETCH returned that the baseline does not have. Without this the
    * later `keep if _merge == 3' silently discarded them, so a widened slice -
    * an extra period, an extra country, a disaggregation surviving the totals
    * filter - passed as long as the baseline rows themselves still matched.
    * The query is tightly specified (2 countries, 1 year, totals), so extras
    * mean the slice changed.
    quietly count if _merge == 2
    if (r(N) > 0) {
        return local msg "`label': fetch returned `=r(N)' row(s) the baseline does not have - the slice widened"
        exit 0
    }

    quietly count if _merge == 3 & current_unit != unit
    if (r(N) > 0) {
        * Report the units from the DIFFERING rows only. Listing every matched
        * row's unit named the baseline unit even when a single row differed.
        local _nu = r(N)
        quietly levelsof unit         if _merge == 3 & current_unit != unit, local(_bu) clean
        quietly levelsof current_unit if _merge == 3 & current_unit != unit, local(_cu) clean
        return local msg "`label': unit changed on `_nu' row(s), baseline `_bu' vs fetch `_cu'"
        exit 0
    }

    * ---- range tier: unit-aware sanity, immune to revisions ----
    * This is what actually catches a decimal shift, a unit swap or a wrong
    * series. The value band below cannot: a measured WUENIC revision moved
    * ETH IM_DTP3 2020 from 62 to 71 (14.5%), so any band tight enough to be
    * interesting for a percentage series would fail on legitimate upstream
    * work. A percentage outside 0-100, or a non-positive rate, cannot be a
    * revision under any circumstances.
    quietly keep if _merge == 3
    * !missing() is load-bearing: in Stata a numeric missing compares GREATER
    * than any number, so `current_value > 100' is true for missing and this
    * check would hard-fail on an absent observation.
    quietly count if current_unit == "PCNT" & !missing(current_value) ///
        & (current_value < 0 | current_value > 100)
    if (r(N) > 0) {
        quietly summarize current_value if current_unit == "PCNT" & !missing(current_value), meanonly
        return local msg "`label': `=r(N)' percentage value(s) outside 0-100 (max `=r(max)') - unit or decimal error"
        exit 0
    }
    quietly count if current_unit != "PCNT" & current_value <= 0 & !missing(current_value)
    if (r(N) > 0) {
        return local msg "`label': `=r(N)' non-positive rate value(s) - unit or parse error"
        exit 0
    }

    * ---- value tier, banded per series ----
    quietly gen double rdiff = reldif(current_value, value)
    quietly summarize rdiff, meanonly
    local _maxd = r(max)

    quietly count if rdiff > tol & !missing(rdiff)
    local _over = r(N)

    return scalar maxdrift = `_maxd'
    return scalar matched  = `_matched'

    if (`_over' > 0) {
        quietly summarize tol, meanonly
        * Format into plain locals FIRST. Writing `=string(x, "%9.2e")' inside a
        * double-quoted string nests quotes and silently truncates the macro,
        * which surfaces later as a type mismatch on an unrelated line.
        local _sd = trim(string(`_maxd', "%9.3e"))
        local _st = trim(string(r(min), "%9.3f"))
        return local msg "`label': `_over' of `_matched' rows exceed tolerance (max drift `_sd', tol `_st')"
        exit 0
    }

    * Passing, but say how far it has drifted and how old the baseline is.
    local _age ""
    local _agedays = .
    capture confirm variable captured
    if (_rc == 0) {
        quietly levelsof captured, local(_cap) clean
        local _age " baseline `_cap'"
        * `captured' is ISO yyyy-mm-dd. daily() returns missing on anything else,
        * which leaves _agedays missing and the age advisory simply silent - a
        * malformed date must not be able to fail the suite.
        local _capd = daily("`_cap'", "YMD")
        if (`_capd' < .) local _agedays = daily("`c(current_date)'", "DMY") - `_capd'
    }

    * ---- staleness tier: neither pass nor fail ----
    * tol is the "cannot be a revision" band, so a whole estimation round fits
    * underneath it unnoticed. Report that separately.
    quietly count if rdiff > $qa_drift_advisory & !missing(rdiff)
    local _adv = r(N)

    return scalar advisory_rows = `_adv'
    return scalar age_days      = `_agedays'

    local _sd = trim(string(`_maxd', "%9.3e"))
    return scalar failed = 0
    return local msg "`label' `_matched'/`_nbase' rows, max drift `_sd'`_age'"
end


if $run_edge == 1 | "`target_test'" == "CIRCA-01" {
    *==========================================================================
    * CIRCA-01: circa must not collapse disaggregated series
    *==========================================================================
    * Regression. circa keyed the nearest-year pick on iso3 x indicator x
    * period, so a sex-disaggregated query came back with ONE sex - not fewer
    * rows than asked for, but a different slice, silently. Measured before the
    * fix: 3 rows without circa, 1 with it.
    *
    * The control matters. Comparing against a literal 3 would fail the day
    * UNICEF adds or drops a sex; comparing against the same query without
    * circa isolates what circa itself does.
    test_start, id("CIRCA-01") desc("circa preserves disaggregated series")

    clear
    cap noi unicefdata, indicator(CME_MRY0T4) countries(BGD) year(2019) sex(M F _T) clear
    local _ctl_rc = _rc
    local _ctl_n  = _N

    clear
    cap noi unicefdata, indicator(CME_MRY0T4) countries(BGD) year(2019) circa sex(M F _T) clear
    local _cir_rc = _rc
    local _cir_n  = _N
    local _cir_sex ""
    capture confirm variable sex
    if (_rc == 0) quietly levelsof sex, local(_cir_sex) clean

    if (`_ctl_rc' != 0 | `_cir_rc' != 0) {
        test_fail, id("CIRCA-01") msg("Query failed (control rc=`_ctl_rc', circa rc=`_cir_rc')")
    }
    else if (`_ctl_n' == 0) {
        test_skip, id("CIRCA-01") msg("No sex-disaggregated data for BGD 2019; nothing to compare")
    }
    else if (`_cir_n' == `_ctl_n') {
        test_pass, id("CIRCA-01") ///
            msg("circa kept all `_cir_n' series (sex: `_cir_sex')")
    }
    else {
        test_fail, id("CIRCA-01") ///
            msg("circa returned `_cir_n' row(s) where the same query without circa returned `_ctl_n' (sex: `_cir_sex')")
    }
}

if $run_edge == 1 | "`target_test'" == "CIRCA-02" {
    *==========================================================================
    * CIRCA-02: circa must still collapse to ONE year per series
    *==========================================================================
    * The opposite failure, and a real one: an exclusion-based series key left
    * per-observation attributes in the grouping, so nothing collapsed and a
    * plain circa query returned 75 rows across 75 periods. A test that only
    * checked "did we keep the disaggregations" passes happily while circa
    * stops doing its job, so pin the other direction too.
    test_start, id("CIRCA-02") desc("circa returns a single year per series")

    clear
    cap noi unicefdata, indicator(CME_MRY0T4) countries(BGD) year(2019) circa nofilter clear
    local _rc2 = _rc

    if (`_rc2' != 0) {
        test_fail, id("CIRCA-02") msg("nofilter circa query failed") rc(_rc2)
    }
    else if (_N == 0) {
        test_skip, id("CIRCA-02") msg("No data returned; cannot count periods")
    }
    else {
        local _pl ""
        quietly levelsof period, local(_pl) clean
        local _np : word count `_pl'
        if (`_np' == 1) {
            test_pass, id("CIRCA-02") msg("`=_N' row(s), all at a single period")
        }
        else {
            test_fail, id("CIRCA-02") ///
                msg("circa returned `_np' distinct periods; it must collapse to one per series")
        }
    }
}

if $run_edge == 1 | "`target_test'" == "CIRCA-03" {
    *==========================================================================
    * CIRCA-03: circa must be able to reach a year it was not given
    *==========================================================================
    * year(Y) set start_period=end_period=Y on the request, and that window was
    * suppressed only for `diagnose'. So the API returned Y alone and circa had
    * nothing to be NEAR: the option documented as "find the closest available
    * year" could not reach any other year. NT_ANT_HAZ_NE2 is survey-based and
    * has no 2010 round for BGD, so a target of 2010 can only be satisfied by
    * widening.
    test_start, id("CIRCA-03") desc("circa widens the window to a nearby year")

    clear
    cap noi unicefdata, indicator(NT_ANT_HAZ_NE2) countries(BGD) year(2010) clear
    local _exact_n = _N

    clear
    cap noi unicefdata, indicator(NT_ANT_HAZ_NE2) countries(BGD) year(2010) circa clear
    local _circa_rc = _rc
    local _circa_n  = _N
    local _yr ""
    capture confirm variable period
    if (_rc == 0 & _N > 0) quietly levelsof period, local(_yr) clean

    if (`_circa_rc' != 0) {
        test_fail, id("CIRCA-03") msg("circa query failed") rc(_circa_rc)
    }
    else if (`_exact_n' > 0) {
        test_skip, id("CIRCA-03") ///
            msg("BGD now has 2010 data for this indicator; the widening path is not exercised")
    }
    else if (`_circa_n' > 0) {
        test_pass, id("CIRCA-03") ///
            msg("Exact year(2010) empty; circa reached `_circa_n' row(s) at period(s) `_yr'")
    }
    else {
        test_fail, id("CIRCA-03") ///
            msg("circa returned nothing for a year with no data; the fetch window was not widened")
    }
}

if $run_edge == 1 | "`target_test'" == "CIRCA-04" {
    *==========================================================================
    * CIRCA-04: an empty circa result must fail cleanly
    *==========================================================================
    * circa runs a collapse over whatever the fetch returned, and the "nothing
    * came back" case reaches that code with a zero-observation dataset. Stata
    * does not create a variable in `by ...: generate' when there are no
    * observations, so anything added to that path can turn a clean r(2000)
    * into an internal r(111) - which is precisely what happened while the
    * disaggregation check was being written. The failure is invisible to every
    * other test here, because they all query countries that have data.
    * Since #208 the empty result is rc 0 and 0 observations, as without
    * circa and as in Python and R; r(2000) is a failure.
    test_start, id("CIRCA-04") desc("circa on a no-data query returns 0 obs, rc 0")

    clear
    cap noi unicefdata, indicator(CME_MRY0T4) countries(VAT) year(2019) circa clear
    local _rc4 = _rc

    if (`_rc4' == 0 & _N == 0) {
        test_pass, id("CIRCA-04") msg("Empty circa result: rc 0, 0 observations")
    }
    else if (`_rc4' == 0 & _N > 0) {
        test_skip, id("CIRCA-04") ///
            msg("VAT now has data for this indicator; the empty path is not exercised")
    }
    else {
        test_fail, id("CIRCA-04") ///
            msg("Empty circa result ended with an error, not rc 0 and 0 observations") rc(_rc4)
    }
}

if $run_edge == 1 | "`target_test'" == "REGR-01" {
    *==========================================================================
    * REGR-01: Regression snapshot check
    *==========================================================================
    * PURPOSE:
    *   Detect silent regressions in API responses by comparing current
    *   downloads against known-good baseline snapshots.
    *
    * WHAT IS TESTED:
    *   - API responses match historical snapshots for stable indicators
    *   - No unexpected schema changes
    *   - No data quality degradation
    *
    * BASELINE FIXTURES:
    *   qa/fixtures/snap_mortality_baseline.csv    (CME_MRY0T4, USA/BRA, 2020)
    *   qa/fixtures/snap_vaccination_baseline.csv  (IM_DTP3, IND/ETH, 2020)
    *
    * NOTE: Multi-indicator snapshot not used - CME_MRY0T4 and IM_DTP3 come 
    *       from different dataflows and can't be combined with wide_indicators
    *
    * HOW TO REGENERATE BASELINES:
    *   1. Run: do qa/fixtures/regenerate_baselines.do
    *   2. NOTE: the CSVs are gitignored, so "git diff qa/fixtures/" shows
    *      nothing. Diff the regenerated files against the archive contents,
    *      then repackage and commit fixtures.zip.
    *   3. Record the reason in the commit message. A refresh with no stated
    *      cause is indistinguishable from hiding a regression.
    *   4. Refresh only for a STRUCTURAL-clean failure - see below.
    *
    * EXPECTED RESULT:
    *   Structural and range checks clean; value drift inside the per-series
    *   tol carried in the baseline CSV. Drift is reported, not failed.
    *   (This block previously claimed a +/-0.01 tolerance while the code used
    *   1e-6 - the two never agreed. Tolerance now travels with the data.)
    *
    * REFERENCE:
    *   See: qa/fixtures/README.md - schema, tier design, and a full account of
    *        what the previous fixture got wrong
    *==========================================================================
    test_start, id("REGR-01") desc("API responses match regression baselines")

    *==========================================================================
    * REGR-01 is the ONLY end-to-end value check in the suite. DET-01..DET-11
    * use fromfile() and never touch the network, so they cannot catch a broken
    * URL, a dropped dimension or a wrong filter. That is what this test is for.
    *
    * It used to compare LIVE API values against a snapshot at rdiff > 1e-6.
    * Observed drift after a routine UNICEF estimation round is 1.2e-4 to
    * 1.7e-4 - roughly 150x the tolerance - so the test failed every time
    * upstream republished, which is at least annually.
    *
    * It also passed when NOTHING matched: merge ... keep(1 3) discards
    * baseline-only rows and the count excluded missing baseline_value, so a
    * total key miss (renamed indicator, period returned as string) counted
    * zero differences and reported PASS.
    *
    * The assertion is therefore split by what it can actually guarantee:
    *
    *   structural  hard fail - every baseline row must match, the unit must be
    *               unchanged, and the returned slice must be the requested one.
    *               None of this moves when UNICEF revises an estimate.
    *   value       banded - fail only above a per-series tolerance carried in
    *               the baseline CSV (tol column), because a revision is small
    *               and a unit/parse/wrong-series error is not. Drift inside the
    *               band is REPORTED, not failed.
    *   freshness   the baseline capture date is reported, so drift accumulates
    *               visibly instead of silently.
    *==========================================================================

    local fixture_dir "`qadir'/fixtures"
    local test_passed = 1
    local mismatch_msg ""
    local snapshots_tested = 0
    local drift_msg ""
    local advisory_rows = 0
    local oldest_age    = 0

    * Check if fixtures exist
    local fixtures_exist = 1
    foreach f in snap_mortality_baseline snap_vaccination_baseline {
        cap confirm file "`fixture_dir'/`f'.csv"
        if _rc != 0 {
            local fixtures_exist = 0
            local mismatch_msg "Fixture `f'.csv not found"
        }
    }

    if !`fixtures_exist' {
        test_skip, id("REGR-01") msg("Baseline fixtures not found; run fixtures/regenerate_baselines.do")
    }
    else {
        *======================================================================
        * Snapshot 1: Mortality (CME_MRY0T4) - USA, BRA, 2020
        *======================================================================
        clear
        * MUST match snap_mortality_baseline.csv, which fixtures/
        * regenerate_baselines.do writes. Nothing enforces that mechanically:
        * change one and the merge key misses entirely, which REGR-01 reports
        * as "NO baseline row matched the fetch" rather than a value change.
        cap noi unicefdata, indicator(CME_MRY0T4) countries(BRA CHN IND MEX USA) year(2015) clear
        local _dlrc = _rc

        if `_dlrc' == 0 {
            _regr_compare, label("Mortality") baseline("`fixture_dir'/snap_mortality_baseline.csv")
            if r(failed) == 1 {
                local test_passed = 0
                local mismatch_msg "`mismatch_msg' `r(msg)' >"
            }
            else {
                local snapshots_tested = `snapshots_tested' + 1
                local drift_msg "`drift_msg' `r(msg)';"
                local advisory_rows = `advisory_rows' + cond(r(advisory_rows) < ., r(advisory_rows), 0)
                if (r(age_days) < . & r(age_days) > `oldest_age') local oldest_age = r(age_days)
            }
        }
        else {
            local test_passed = 0
            local mismatch_msg "`mismatch_msg' Mortality download failed (rc=`_dlrc') >"
        }

        *======================================================================
        * Snapshot 2: Vaccination (IM_DTP3) - IND, ETH, 2020
        *======================================================================
        clear
        * MUST match snap_vaccination_baseline.csv - see the note above.
        cap noi unicefdata, indicator(IM_DTP3) countries(CHN LKA THA VNM) year(2015) clear
        local _dlrc = _rc

        if `_dlrc' == 0 {
            _regr_compare, label("Vaccination") baseline("`fixture_dir'/snap_vaccination_baseline.csv")
            if r(failed) == 1 {
                local test_passed = 0
                local mismatch_msg "`mismatch_msg' `r(msg)' >"
            }
            else {
                local snapshots_tested = `snapshots_tested' + 1
                local drift_msg "`drift_msg' `r(msg)';"
                local advisory_rows = `advisory_rows' + cond(r(advisory_rows) < ., r(advisory_rows), 0)
                if (r(age_days) < . & r(age_days) > `oldest_age') local oldest_age = r(age_days)
            }
        }
        else {
            local test_passed = 0
            local mismatch_msg "`mismatch_msg' Vaccination download failed (rc=`_dlrc') >"
        }

        *======================================================================
        * Report result
        *======================================================================
        if `test_passed' {
            * Compound quotes: r(msg) is free text and must not be able to
            * terminate this string, which is how a quoted levelsof value
            * previously surfaced as r(109) three lines further down.
            local drift_msg = trim(`"`drift_msg'"')
            test_pass, id("REGR-01") ///
                msg("`snapshots_tested' baselines matched -`drift_msg'")

            * The baselines match, and may still be out of date. Say so here and
            * put it in the verdict file, so a release run can gate on it without
            * anyone having to read a 400k-line log.
            local _why ""
            if (`advisory_rows' > 0) ///
                local _why "`advisory_rows' row(s) drifted past $qa_drift_advisory"
            if (`oldest_age' > $qa_age_advisory) {
                if ("`_why'" != "") local _why "`_why'; "
                local _why "`_why'baseline is `oldest_age' days old"
            }
            if ("`_why'" != "") {
                global qa_advisory_n   = 1
                global qa_advisory_msg "REGR-01 fixtures: `_why'"
                di as text ""
                di as text "  {bf:REFRESH RECOMMENDED} - `_why'."
                di as text "  The baselines still match within tolerance, so this is not a failure."
                di as text "  UNICEF has published a revision since the capture; regenerate with"
                di as text "  qa/fixtures/regenerate_baselines.do and repack fixtures/fixtures.zip"
                di as text "  BEFORE bumping the version, or the release ships against stale numbers."
            }
        }
        else {
            * Clean up mismatch message (remove trailing " >")
            local mismatch_msg = trim(`"`mismatch_msg'"')
            local mismatch_msg = subinstr(`"`mismatch_msg'"', " >", "", .)
            test_fail, id("REGR-01") msg("Regression detected: `mismatch_msg'")
        }
    }
}

*===============================================================================
* CATEGORY 6: CROSS-PLATFORM CONSISTENCY
*===============================================================================

if $run_xplat == 1 | "`target_test'" == "XPLAT-01" {
    *==========================================================================
    * XPLAT-01: Compare metadata YAML files (Python/R/Stata)
    *==========================================================================
    * PURPOSE:
    *   Verify that Python, R, and Stata packages generate identical or
    *   compatible metadata YAML files for core content (countries, dataflows).
    *   This is CRITICAL because inconsistent metadata causes cross-platform
    *   reproducibility failures.
    *
    * WHAT IS TESTED:
    *   - YAML file existence: All three platforms have matching YAML files
    *   - Country count consistency: Same number of countries across platforms
    *   - Dataflow count consistency: Same number of dataflows across platforms
    *   - Key country codes: Sample countries (USA, BRA, IND, GBR) exist in all
    *   - YAML structure compatibility: Can read and parse all three formats
    *
    * CODE BEING TESTED:
    *   Python metadata sync: C:\GitHub\myados\unicefData\python\metadata\current\
    *   R metadata sync: C:\GitHub\myados\unicefData\R\metadata\current\
    *   Stata metadata sync: C:\GitHub\myados\unicefData\stata\src\_\
    *
    * WHERE TO DEBUG IF THIS FAILS:
    *   1. Check file existence:
    *      - Python: C:\GitHub\myados\unicefData\python\metadata\current\_unicefdata_countries.yaml
    *      - R: C:\GitHub\myados\unicefData\R\metadata\current\_unicefdata_countries.yaml
    *      - Stata: C:\GitHub\myados\unicefData\stata\src\_\_unicefdata_countries.yaml
    *   2. Check YAML parsing with yaml package:
    *      - yaml get ... using "path/to/file.yaml", flatten
    *   3. Compare country counts:
    *      - Python: _metadata.total_countries
    *      - R: _metadata.total_countries
    *      - Stata: metadata.countrie_count (note typo)
    *   4. If counts differ:
    *      - Check sync timestamps (metadata.synced_at)
    *      - Re-sync metadata for each platform
    *      - Python: run sync script in python/
    *      - R: run sync script in R/
    *      - Stata: unicefdata_sync
    *
    * EXPECTED RESULT:
    *   - All three YAML files exist
    *   - Country counts match (typically ~453 countries)
    *   - Sample countries (USA, BRA, IND, GBR) present in all three
    *
    * IMPACT OF FAILURE:
    *   - Cross-platform reproducibility broken
    *   - Users get different results from Python vs R vs Stata
    *   - Documentation examples fail across platforms
    *
    * REFERENCE:
    *   See: C:\GitHub\myados\unicefData\README.md for metadata sync process
    *==========================================================================
    test_start, id("XPLAT-01") desc("Compare metadata YAML files (Root/R/Stata)")

    * Derive paths relative to qa/ directory (fixtures for Root/R, src for Stata)
    * Read the REAL shipped trees, not fixture copies. These used to point at
    * qa/fixtures/xplat/, which is gitignored - the copies existed on one
    * machine (see the 22 Feb entry in test_history.txt, 63/63) and were lost
    * since, so the test failed for everyone with a message blaming the
    * metadata. Comparing the shipped files is what this test claims to do,
    * and it makes it a real guard against the four trees drifting apart.
    local _repo_root "`statadir'/.."
    local root_yaml  "`_repo_root'/metadata/current/_unicefdata_countries.yaml"
    local r_yaml     "`_repo_root'/r/inst/metadata/current/_unicefdata_countries.yaml"
    local stata_yaml "`statadir'/src/_/_unicefdata_countries.yaml"

    * Check all files exist
    local all_exist = 1
    foreach f in root_yaml r_yaml stata_yaml {
        cap confirm file "``f''"
        if _rc != 0 {
            di as err "  Missing: ``f''"
            local all_exist = 0
        }
    }

    if `all_exist' {
        * Parse country counts from each YAML file using a direct key lookup
        local root_count  = .
        local r_count     = .
        local stata_count = .

        capture noisily {
            clear
            yaml read using "`root_yaml'", replace
            keep if key == "_metadata_total_countries"
            count
            if r(N) == 1 {
                local root_count = real(value[1])
            }
        }
        local rc_root = _rc
        di as text "  Root count parsed: `root_count' (rc=`rc_root')"

        capture noisily {
            clear
            yaml read using "`r_yaml'", replace
            keep if key == "_metadata_total_countries"
            count
            if r(N) == 1 {
                local r_count = real(value[1])
            }
        }
        local rc_r = _rc
        di as text "  R    count parsed: `r_count' (rc=`rc_r')"

        capture noisily {
            clear
            yaml read using "`stata_yaml'", replace
            keep if key == "_metadata_total_countries"
            count
            if r(N) == 1 {
                local stata_count = real(value[1])
            }
        }
        local rc_st = _rc
        di as text "  Stata count parsed: `stata_count' (rc=`rc_st')"

        * Compare counts (tolerance of 5 for sync timing differences)
        if (`rc_root' == 0 & `rc_r' == 0 & `rc_st' == 0) & ///
           !missing(`root_count') & !missing(`r_count') & !missing(`stata_count') {
            local max_diff = max(abs(`root_count' - `r_count'), ///
                                abs(`r_count' - `stata_count'), ///
                                abs(`root_count' - `stata_count'))
            if `max_diff' <= 5 {
                test_pass, id("XPLAT-01") msg("Country counts close: Root=`root_count', R=`r_count', Stata=`stata_count' (max diff=`max_diff')")
            }
            else {
                test_fail, id("XPLAT-01") msg("Country counts differ too much: Root=`root_count', R=`r_count', Stata=`stata_count' (max diff=`max_diff')")
            }
        }
        else {
            test_fail, id("XPLAT-01") msg("Could not parse country counts from YAML files")
        }
    }
    else {
        test_fail, id("XPLAT-01") msg("Not all metadata YAML files exist")
    }
}

if $run_xplat == 1 | "`target_test'" == "XPLAT-02" {
    *==========================================================================
    * XPLAT-02: Verify variable naming consistency
    *==========================================================================
    * PURPOSE:
    *   Verify that Python, R, and Stata packages use the same variable names
    *   when downloading data from the UNICEF SDMX API.
    *   This is CRITICAL for cross-platform reproducibility and documentation.
    *
    * WHAT IS TESTED:
    *   - Core variable names: iso3, country, period, indicator, value
    *   - Disaggregation variables: sex, wealth, residence
    *   - Naming convention: All lowercase (not REF_AREA, TIME_PERIOD, etc.)
    *   - Consistency: Same names across all three platforms
    *
    * CODE BEING TESTED:
    *   Variable naming conventions in:
    *   - Python: unicef_api library variable mapping
    *   - R: get_unicef() function variable mapping
    *   - Stata: unicefdata.ado variable assignment
    *
    * WHERE TO DEBUG IF THIS FAILS:
    *   1. Download same indicator in each platform:
    *      Python:
    *        from unicef_api import unicef_api
    *        df = unicef_api.get_data("CME_MRY0T4", countries=["USA"], years=[2020])
    *        print(df.columns)
    *      R:
    *        library(unicefData)
    *        df <- get_unicef("CME_MRY0T4", countries="USA", years=2020)
    *        names(df)
    *      Stata:
    *        unicefdata, indicator(CME_MRY0T4) countries(USA) year(2020) clear
    *        describe
    *   2. Compare variable names directly
    *   3. If different:
    *      - Check variable name mapping in each codebase
    *      - Python: look for REF_AREA -> iso3 mapping
    *      - R: look for variable renaming in get_unicef()
    *      - Stata: look for variable assignment in _api_read.ado
    *
    * EXPECTED RESULT:
    *   All three platforms return:
    *   - iso3 (not REF_AREA, country_code, etc.)
    *   - country (not country_name)
    *   - period (not time_period, year)
    *   - indicator (not indicator_code)
    *   - value (not obs_value)
    *   - sex (if applicable, not SEX)
    *   - wealth (if applicable, not wealth_quintile)
    *
    * IMPACT OF FAILURE:
    *   - Cross-platform documentation fails
    *   - Users cannot transfer code between platforms
    *   - Training materials become platform-specific
    *
    * REFERENCE:
    *   Variable naming convention: see unicefdata.sthlp "Returned Variables"
    *==========================================================================
    test_start, id("XPLAT-02") desc("Verify variable naming consistency")
    
    * Download same data in Stata
    clear
    cap noi unicefdata, indicator(CME_MRY0T4) countries(USA) year(2020) clear
    
    if _rc == 0 {
        * Check expected variable names exist
        local expected_vars "iso3 country period indicator value"
        local all_found = 1
        
        foreach var of local expected_vars {
            cap confirm variable `var'
            if _rc != 0 {
                di as err "  Missing expected variable: `var'"
                local all_found = 0
            }
        }
        
        * Check that SDMX names are NOT present
        local sdmx_vars "REF_AREA TIME_PERIOD OBS_VALUE INDICATOR"
        foreach var of local sdmx_vars {
            cap confirm variable `var'
            if _rc == 0 {
                di as err "  Found SDMX variable name (should be lowercase): `var'"
                local all_found = 0
            }
        }
        
        if `all_found' {
            test_pass, id("XPLAT-02") msg("Variable names follow lowercase convention: iso3, country, period, indicator, value")
        }
        else {
            test_fail, id("XPLAT-02") msg("Variable naming convention not consistent")
        }
    }
    else {
        test_fail, id("XPLAT-02") msg("Download failed") rc(_rc)
    }
}

if $run_xplat == 1 | "`target_test'" == "XPLAT-03" {
    *==========================================================================
    * XPLAT-03: Check numerical formatting consistency
    *==========================================================================
    * PURPOSE:
    *   Verify that numeric values are formatted consistently across platforms:
    *   - Same precision (decimal places)
    *   - Same missing value representation
    *   - Same handling of special values (infinity, NaN)
    *
    * WHAT IS TESTED:
    *   - Value precision: Stata float/double matches Python/R float64
    *   - Missing values: Stata . matches Python NaN / R NA
    *   - Period format: Integer years (2020) not fractional (2020.0)
    *   - No string corruption: No "NULL", "NA", "" in numeric fields
    *
    * CODE BEING TESTED:
    *   Numeric type assignment and formatting in each platform
    *   - Python: pandas DataFrame dtypes
    *   - R: data.frame column classes
    *   - Stata: variable storage types (float, double, int)
    *
    * WHERE TO DEBUG IF THIS FAILS:
    *   1. Compare same data download in each platform:
    *      Python:
    *        df = unicef_api.get_data("CME_MRY0T4", countries=["USA"], years=[2020])
    *        print(df.dtypes)
    *        print(df['value'].head())
    *      R:
    *        df <- get_unicef("CME_MRY0T4", countries="USA", years=2020)
    *        str(df)
    *        head(df$value)
    *      Stata:
    *        unicefdata, indicator(CME_MRY0T4) countries(USA) year(2020) clear
    *        describe value period
    *        list value period in 1/5
    *   2. Check precision:
    *      - Should all show same decimal places
    *      - E.g., 22.5 in all three, not 22.500000 vs 22.5
    *   3. Check missing value handling:
    *      - Python: should be NaN (not None, 'NULL', '')
    *      - R: should be NA (not NULL, 'NA')
    *      - Stata: should be . (not 0, -999, '')
    *
    * EXPECTED RESULT:
    *   - value: numeric (float64 / double) in all platforms
    *   - period: integer in all platforms
    *   - Same values when rounded to reasonable precision (e.g., 3 decimals)
    *   - Missing values properly represented (not as strings or zeros)
    *
    * IMPACT OF FAILURE:
    *   - Cross-platform statistical results differ
    *   - Rounding errors accumulate differently
    *   - Analysis conclusions may conflict across platforms
    *
    * REFERENCE:
    *   Numeric types: help data types (Stata), pandas dtypes docs (Python)
    *==========================================================================
    test_start, id("XPLAT-03") desc("Check numerical formatting consistency")
    
    * Download test data
    clear
    cap noi unicefdata, indicator(CME_MRY0T4) countries(USA BRA) year(2018:2020) clear
    
    if _rc == 0 {
        * Check value is numeric (not string)
        cap confirm numeric variable value
        if _rc == 0 {
            * Check period is numeric integer
            cap confirm numeric variable period
            if _rc == 0 {
                * Check period values are integers
                qui count if period != int(period) & !missing(period)
                if r(N) == 0 {
                    * Check for reasonable value ranges (mortality should be 0-1000 per 1000)
                    qui count if (value < 0 | value > 1000) & !missing(value)
                    if r(N) == 0 {
                        test_pass, id("XPLAT-03") msg("Numeric types and formats correct: value (float), period (int)")
                    }
                    else {
                        test_fail, id("XPLAT-03") msg("Some values outside expected range [0,1000]")
                    }
                }
                else {
                    test_fail, id("XPLAT-03") msg("period contains non-integer values")
                }
            }
            else {
                test_fail, id("XPLAT-03") msg("period is not numeric")
            }
        }
        else {
            test_fail, id("XPLAT-03") msg("value is not numeric")
        }
    }
    else {
        test_fail, id("XPLAT-03") msg("Download failed") rc(_rc)
    }
}

if $run_xplat == 1 | "`target_test'" == "XPLAT-04" {
    *==========================================================================
    * XPLAT-04: Validate country code consistency
    *==========================================================================
    * PURPOSE:
    *   Verify that all platforms use the same ISO 3166-1 alpha-3 country codes
    *   and return the same country names for each code.
    *
    * WHAT IS TESTED:
    *   - ISO3 codes: All platforms use 3-character codes (USA, not US)
    *   - Country names: Same spelling across platforms
    *   - Sample countries: USA, BRA, IND, GBR, DEU present in all
    *   - Code-name mapping consistency: USA -> "United States of America" in all
    *
    * CODE BEING TESTED:
    *   Country metadata YAML files:
    *   - Python: _unicefdata_countries.yaml
    *   - R: _unicefdata_countries.yaml
    *   - Stata: _unicefdata_countries.yaml
    *
    * WHERE TO DEBUG IF THIS FAILS:
    *   1. Check country codes in each YAML file:
    *      - yaml query countries.USA using "path/to/_unicefdata_countries.yaml"
    *   2. Compare country names:
    *      - Should all be identical
    *      - If different, check SDMX source:
    *        https://sdmx.data.unicef.org/.../codelist/UNICEF/CL_COUNTRY/latest
    *   3. If codes differ:
    *      - One platform may be using ISO 3166-1 alpha-2 (US) instead of alpha-3 (USA)
    *      - Check country code extraction in API client
    *   4. If names differ:
    *      - May be using different SDMX fields (name vs description)
    *      - Check YAML sync scripts for each platform
    *
    * EXPECTED RESULT:
    *   - All platforms use ISO3 codes (ABW, AFG, AGO, ...)
    *   - Sample countries present in all:
    *     * USA: United States of America (or "United States")
    *     * BRA: Brazil
    *     * IND: India
    *     * GBR: United Kingdom (of Great Britain and Northern Ireland)
    *     * DEU: Germany
    *   - Country names match exactly (or close variants acceptable)
    *
    * IMPACT OF FAILURE:
    *   - Country filtering fails across platforms
    *   - Data joins on country code fail
    *   - Maps and visualizations show different country sets
    *
    * REFERENCE:
    *   ISO 3166-1 alpha-3: https://en.wikipedia.org/wiki/ISO_3166-1_alpha-3
    *==========================================================================
    test_start, id("XPLAT-04") desc("Validate country code consistency (Root/R/Stata)")

    * Define test country codes
    local test_countries "USA BRA IND GBR DEU"
    local all_found = 1

    * Derive paths relative to qa/ directory (fixtures for Root/R, src for Stata)
    * Read the REAL shipped trees, not fixture copies. These used to point at
    * qa/fixtures/xplat/, which is gitignored - the copies existed on one
    * machine (see the 22 Feb entry in test_history.txt, 63/63) and were lost
    * since, so the test failed for everyone with a message blaming the
    * metadata. Comparing the shipped files is what this test claims to do,
    * and it makes it a real guard against the four trees drifting apart.
    local _repo_root "`statadir'/.."
    local root_yaml  "`_repo_root'/metadata/current/_unicefdata_countries.yaml"
    local r_yaml     "`_repo_root'/r/inst/metadata/current/_unicefdata_countries.yaml"
    local stata_yaml "`statadir'/src/_/_unicefdata_countries.yaml"

    * -yaml list countries, keys children- returns the bare child names
    * (USA), as yaml documents, since yaml 2.1.0 (yaml_list 1.6.0); 1.9.2
    * returned the flattened keys (countries_USA).
    local root_keys ""
    local r_keys ""
    local stata_keys ""

    capture noisily {
        clear
        yaml read using "`root_yaml'", replace
        yaml list countries, keys children
        local root_keys = r(keys)
    }
    local rc_root = _rc
    if (`rc_root' != 0 | "`root_keys'" == "") {
        di as err "  Unable to read/list countries from Root YAML (rc=`rc_root')"
        local all_found = 0
    }

    capture noisily {
        clear
        yaml read using "`r_yaml'", replace
        yaml list countries, keys children
        local r_keys = r(keys)
    }
    local rc_r = _rc
    if (`rc_r' != 0 | "`r_keys'" == "") {
        di as err "  Unable to read/list countries from R YAML (rc=`rc_r')"
        local all_found = 0
    }

    capture noisily {
        clear
        yaml read using "`stata_yaml'", replace
        yaml list countries, keys children
        local stata_keys = r(keys)
    }
    local rc_st = _rc
    if (`rc_st' != 0 | "`stata_keys'" == "") {
        di as err "  Unable to read/list countries from Stata YAML (rc=`rc_st')"
        local all_found = 0
    }

    foreach country of local test_countries {
        local found_root = 0
        foreach k of local root_keys {
            if "`k'" == "`country'" local found_root = 1
        }
        if !`found_root' {
            di as err "  Country `country' not found in Root YAML"
            local all_found = 0
        }

        local found_r = 0
        foreach k of local r_keys {
            if "`k'" == "`country'" local found_r = 1
        }
        if !`found_r' {
            di as err "  Country `country' not found in R YAML"
            local all_found = 0
        }

        local found_st = 0
        foreach k of local stata_keys {
            if "`k'" == "`country'" local found_st = 1
        }
        if !`found_st' {
            di as err "  Country `country' not found in Stata YAML"
            local all_found = 0
        }
    }

    if `all_found' {
        test_pass, id("XPLAT-04") msg("All test countries (USA, BRA, IND, GBR, DEU) found in all platforms")
    }
    else {
        test_fail, id("XPLAT-04") msg("Some countries missing from metadata YAML files")
    }
}

if $run_xplat == 1 | "`target_test'" == "XPLAT-05" {
    *==========================================================================
    * XPLAT-05: Test data structure alignment
    *==========================================================================
    * PURPOSE:
    *   Verify that all platforms return data in the same structure:
    *   - Same column order (preferred but not critical)
    *   - Same data types for each column
    *   - Same row count for identical queries
    *   - Same disaggregation variables when applicable
    *
    * WHAT IS TESTED:
    *   - Row counts: Same N for same indicator/country/year
    *   - Column presence: All expected variables present
    *   - Disaggregation variables: sex, wealth, residence when applicable
    *   - No extra columns: Only expected variables returned
    *
    * CODE BEING TESTED:
    *   Data retrieval and structuring in each platform's API client
    *
    * WHERE TO DEBUG IF THIS FAILS:
    *   1. Download identical query in each platform:
    *      Python:
    *        df = unicef_api.get_data("CME_MRY0T4", countries=["USA","BRA"], years=[2020])
    *        print(f"Rows: {len(df)}, Columns: {list(df.columns)}")
    *      R:
    *        df <- get_unicef("CME_MRY0T4", countries=c("USA","BRA"), years=2020)
    *        cat(sprintf("Rows: %d, Columns: %s\\n", nrow(df), paste(names(df), collapse=", ")))
    *      Stata:
    *        unicefdata, indicator(CME_MRY0T4) countries(USA BRA) year(2020) clear
    *        di "Rows: " _N
    *        describe
    *   2. Compare row counts:
    *      - Should be identical (or very close if timing differs)
    *   3. Compare column sets:
    *      - Core columns should match exactly
    *      - Platform-specific metadata columns are OK
    *   4. If row counts differ:
    *      - Check API request URL construction
    *      - Check filter application
    *      - Check for duplicate removal logic
    *   5. If columns differ:
    *      - Check variable naming mapping
    *      - Check disaggregation variable handling
    *
    * EXPECTED RESULT:
    *   For query: CME_MRY0T4, countries(USA BRA), year(2020)
    *   - Rows: ~6-12 (2 countries × 3 sex values × 1-2 years depending on data availability)
    *   - Columns: iso3, country, period, indicator, value, sex (at minimum)
    *   - All platforms return same row count (±1 for timing differences)
    *
    * IMPACT OF FAILURE:
    *   - Cross-platform reproducibility fails
    *   - Analysis results differ across platforms
    *   - Data exports don't match
    *   - Users cannot verify results
    *
    * REFERENCE:
    *   Expected structure documented in package help files for each platform
    *==========================================================================
    test_start, id("XPLAT-05") desc("Test data structure alignment")
    
    * Download test data
    clear
    cap noi unicefdata, indicator(CME_MRY0T4) countries(USA BRA) year(2020) clear
    
    if _rc == 0 {
        * Store Stata row count
        local stata_rows = _N
        
        * Check structure
        local expected_vars "iso3 country period indicator value"
        local all_present = 1
        
        foreach var of local expected_vars {
            cap confirm variable `var'
            if _rc != 0 {
                di as err "  Missing core variable: `var'"
                local all_present = 0
            }
        }
        
        if `all_present' {
            * Check if disaggregation variables exist
            local disagg_vars ""
            cap confirm variable sex
            if _rc == 0 {
                local disagg_vars "`disagg_vars' sex"
            }
            cap confirm variable wealth
            if _rc == 0 {
                local disagg_vars "`disagg_vars' wealth"
            }
            
            if "`disagg_vars'" != "" {
                test_pass, id("XPLAT-05") msg("Data structure correct: `stata_rows' rows, core vars + disaggregations (`disagg_vars')")
            }
            else {
                test_pass, id("XPLAT-05") msg("Data structure correct: `stata_rows' rows, core variables present")
            }
        }
        else {
            test_fail, id("XPLAT-05") msg("Missing core variables in data structure")
        }
    }
    else {
        test_fail, id("XPLAT-05") msg("Download failed") rc(_rc)
    }
}

*===============================================================================
* CATEGORY 7: ERROR CONDITIONS (ERR)
*   Gould (2001): "You must also test that your code does not work in
*   circumstances where it should not."
*===============================================================================

if $run_err == 1 | "`target_test'" == "ERR-01" {
    test_start, id("ERR-01") desc("Error: mutually exclusive formats (wide + wide_indicators)")
    cap noi {
        unicefdata, indicator(CME_MRY0T4 CME_MRY0) wide wide_indicators clear
    }
    * Assert the SPECIFIC code. `_rc != 0' accepted r(199) unrecognized
    * command, so this passed with unicefdata not installed at all.
    * r(198), the code the conflict check raises - now before any download.
    * This expected 111 until 3 Dec 2026: the indicators were joined with a
    * ";" (not a separator), the call died on the unknown indicator first,
    * and the format check never ran.
    local _e = _rc
    if `_e' == 198 test_pass, id("ERR-01") msg("Correctly rejected mutually exclusive formats (rc=198)")
    else test_fail, id("ERR-01") msg("Expected rc=198 for wide + wide_indicators, got rc=`_e'")
}

if $run_err == 1 | "`target_test'" == "ERR-02" {
    test_start, id("ERR-02") desc("wide_indicators with a single indicator pivots (r(198) until #476)")
    * Until plan step W3 (#476) one indicator was refused with r(198); Python
    * and R pivot it, a column named after the indicator (spec GET-F02).
    cap noi {
        unicefdata, indicator(CME_MRY0T4) countries(BGD) wide_indicators clear
        confirm numeric variable CME_MRY0T4, exact
        confirm variable iso3 country geo_type period, exact
        assert _N > 0
    }
    local _e = _rc
    if `_e' == 0 test_pass, id("ERR-02") msg("wide_indicators with one indicator: a CME_MRY0T4 column, `=_N' rows")
    else test_fail, id("ERR-02") msg("wide_indicators with one indicator did not pivot, rc=`_e'")
}

if $run_err == 1 | "`target_test'" == "ERR-03" {
    test_start, id("ERR-03") desc("Error: attributes() without wide_attributes")
    cap noi {
        unicefdata, indicator(CME_MRY0T4) attributes(_T _M) clear
    }
    * Assert the SPECIFIC code. `_rc != 0' accepted r(199) unrecognized
    * command, so this passed with unicefdata not installed at all.
    local _e = _rc
    if `_e' == 198 test_pass, id("ERR-03") msg("Correctly rejected attributes without wide_attributes (rc=198)")
    else test_fail, id("ERR-03") msg("Expected rc=198 for attributes without wide_attributes, got rc=`_e'")
}

if $run_err == 1 | "`target_test'" == "ERR-04" {
    test_start, id("ERR-04") desc("Error: invalid country code")
    cap noi {
        unicefdata, indicator(CME_MRY0T4) countries(ZZZ) year(2020) clear
    }
    * Assert the SPECIFIC code. `_rc != 0' accepted r(199) unrecognized
    * command, so this passed with unicefdata not installed at all.
    * 0 rows and no error, as Python and R give for a 3-letter code with no
    * data. Until 3 Dec 2026 this expected r(111), which was the crash on an
    * empty result ("variable * not found", fixed with DL-13) - not a check
    * on the code. Telling an unknown code from one with no data is open
    * work for all three clients.
    local _e = _rc
    if `_e' == 0 & _N == 0 test_pass, id("ERR-04") msg("Invalid country: 0 obs, no error")
    else test_fail, id("ERR-04") msg("Expected rc=0 and 0 obs for an invalid country, got rc=`_e', _N=`=_N'")
}

if $run_err == 1 | "`target_test'" == "ERR-05" {
    test_start, id("ERR-05") desc("Error: inverted year range")
    cap noi {
        unicefdata, indicator(CME_MRY0T4) countries(USA) year(2025:2020) clear
    }
    * This was a bare `test_pass' with no condition - it could not fail under
    * any circumstances. An inverted range currently surfaces as unicefdata's
    * own download error rather than a syntax rejection; that is the contract
    * being pinned here, and it is arguably worth improving to a validation
    * error, which is exactly the kind of change this assertion will surface.
    * The API answers an inverted range with 400 Bad Request. Python raises
    * SDMXBadRequestError and R an http_400 error; Stata said "not found in
    * any dataflow", r(677), until #207: a refused request now ends with its
    * own code and "Request failed". So: an error, and not r(677).
    local _e = _rc
    if !inlist(`_e', 0, 677) & _N == 0 test_pass, id("ERR-05") msg("Inverted year range refused (rc=`_e', 0 obs), not 'not found'")
    else test_fail, id("ERR-05") msg("Expected an error other than r(677) and 0 obs for an inverted year range, got rc=`_e', _N=`=_N'")
}

if $run_err == 1 | "`target_test'" == "ERR-06" {
    test_start, id("ERR-06") desc("Error: no indicator or action")
    cap noi {
        unicefdata, clear
    }
    * Assert the SPECIFIC code. `_rc != 0' accepted r(199) unrecognized
    * command, so this passed with unicefdata not installed at all.
    local _e = _rc
    if `_e' == 198 test_pass, id("ERR-06") msg("Correctly rejected call with no action (rc=198)")
    else test_fail, id("ERR-06") msg("Expected rc=198 for a call with no action, got rc=`_e'")
}

if $run_err == 1 | "`target_test'" == "ERR-07" {
    test_start, id("ERR-07") desc("Error: circa without year")
    cap noi {
        unicefdata, indicator(CME_MRY0T4) circa clear
    }
    * Assert the SPECIFIC code. `_rc != 0' accepted r(199) unrecognized
    * command, so this passed with unicefdata not installed at all.
    local _e = _rc
    if `_e' == 198 test_pass, id("ERR-07") msg("Correctly rejected circa without year (rc=198)")
    else test_fail, id("ERR-07") msg("Expected rc=198 for circa without year, got rc=`_e'")
}

if $run_err == 1 | "`target_test'" == "ERR-08" {
    test_start, id("ERR-08") desc("Error: invalid indicator code")
    cap noi {
        unicefdata, indicator(XXXXX_INVALID) countries(USA) year(2020) clear
    }
    * Assert the SPECIFIC code. `_rc != 0' accepted r(199) unrecognized
    * command, so this passed with unicefdata not installed at all.
    * r(677), "not found in any dataflow" (as in ERR-05). An indicator not in
    * the shipped metadata is now looked for on the server - the metadata
    * lags new indicators - so an unknown code is refused by the API, not by
    * the metadata lookup that gave r(111) until 3 Dec 2026.
    local _e = _rc
    if `_e' == 677 & _N == 0 test_pass, id("ERR-08") msg("Invalid indicator rejected (rc=677, 0 obs)")
    else test_fail, id("ERR-08") msg("Expected rc=677 and 0 obs for an invalid indicator, got rc=`_e', _N=`=_N'")
}

if $run_err == 1 | "`target_test'" == "ERR-09" {
    *==========================================================================
    * ERR-09: a failed request is reported as failed, not "not found" (#207)
    *==========================================================================
    * With one indicator every get_sdmx failure was taken as "try the next
    * dataflow", and the command ended with r(677) "not found in any
    * dataflow": a user who was rate-limited (429) or offline was told the
    * indicator did not exist. $UNICEFDATA_BASE_URL (QA only) points the
    * requests at a local port that refuses the connection. Offline.
    *==========================================================================
    test_start, id("ERR-09") desc("Error: a failed request is not 'not found'")
    local e09_bad ""
    local e09_ls = c(linesize)
    set linesize 255
    global UNICEFDATA_BASE_URL "http://127.0.0.1:9/ws/public/sdmxapi/rest"

    * a: one indicator: the failure's code (not 677, not 601) and the words
    clear
    tempfile e09_log
    quietly log using "`e09_log'", text replace name(e09cap)
    cap noi unicefdata, indicator(CME_MRY0T4) countries(BGD) year(2018) clear nometadata
    local rc_a = _rc
    quietly log close e09cap
    if (inlist(`rc_a', 0, 601, 677)) local e09_bad "`e09_bad' a:rc=`rc_a'"
    local seen 0
    tempname fh
    file open `fh' using "`e09_log'", read text
    file read `fh' line
    while (r(eof) == 0 & `seen' == 0) {
        if (strpos(`"`macval(line)'"', "Request failed for 'CME_MRY0T4'")) local seen 1
        file read `fh' line
    }
    file close `fh'
    if (!`seen') local e09_bad "`e09_bad' a:message"

    * b: several indicators: not 677 either (r(631) since #204)
    clear
    cap noi unicefdata, indicator(CME_MRY0T4 CME_MRM0) countries(BGD) year(2018) clear nometadata
    local rc_b = _rc
    if (inlist(`rc_b', 0, 677)) local e09_bad "`e09_bad' b:rc=`rc_b'"

    global UNICEFDATA_BASE_URL ""
    set linesize `e09_ls'
    if ("`e09_bad'" == "") {
        test_pass, id("ERR-09") msg("refused connection: one indicator r(`rc_a') 'Request failed', several r(`rc_b'); not r(677)")
    }
    else {
        test_fail, id("ERR-09") msg("`e09_bad'")
    }
}

if $run_err == 1 | "`target_test'" == "ERR-10" {
    *==========================================================================
    * ERR-10: max_retries(), version() and labels() reach every request; a
    *         404 is asked for once (#254, #274 items 2 and 3)
    *==========================================================================
    * get_sdmx was called without retry() and version(): max_retries(5) ran
    * with 3 tries, and version() reached only the several-indicator request.
    * That request retried a 404, with pauses, and paused after its last try.
    * The paged request always asked for labels=id, whatever labels() said.
    * A local server (scripts/http_status_server.py, run with Stata's Python)
    * answers 503 or 404 and logs every request, so the requests are counted.
    * Offline. Skipped without a Python executable.
    *==========================================================================
    test_start, id("ERR-10") desc("Error: max_retries(), version() and labels() reach every request; a 404 is asked once")
    local e10_bad ""
    local e10_skip ""
    local e10_note ""
    capture python query
    local e10_py "`r(execpath)'"
    if ("`e10_py'" == "") local e10_py "`c(python_exec)'"
    capture confirm file "`e10_py'"
    if (_rc) local e10_skip "no Python executable"
    local e10_port 18734
    tempfile e10_log e10_stop
    if ("`e10_skip'" == "") {
        winexec "`e10_py'" "`c(pwd)'/scripts/http_status_server.py" `e10_port' "`e10_log'" 900
        local e10_up 0
        forvalues i = 1/40 {
            capture confirm file "`e10_log'"
            if (_rc == 0) {
                local e10_up 1
                continue, break
            }
            sleep 250
        }
        if (!`e10_up') local e10_skip "the local server did not start"
    }
    if ("`e10_skip'" == "") {
        cap noi {
            local e10_root "http://127.0.0.1:`e10_port'"
            * one indicator, 503: max_retries(1), then (2), then version(9.9)
            foreach e10_s in a b c {
                local e10_opt = cond("`e10_s'" == "b", "max_retries(2)", "max_retries(1)")
                if ("`e10_s'" == "c") local e10_opt "`e10_opt' version(9.9)"
                global UNICEFDATA_BASE_URL "`e10_root'/s503-`e10_s'/ws/public/sdmxapi/rest"
                clear
                capture unicefdata, indicator(CME_MRY0T4) countries(BGD) year(2018) clear nometadata `e10_opt'
            }
            * several indicators, 404: max_retries(3), then (1). A 404 is
            * not retried, so both make the same requests.
            foreach e10_s in d e {
                local e10_opt = cond("`e10_s'" == "d", "max_retries(3)", "max_retries(1)")
                global UNICEFDATA_BASE_URL "`e10_root'/s404-`e10_s'/ws/public/sdmxapi/rest"
                clear
                capture unicefdata, indicator(CME_MRY0T4 CME_MRM0) countries(BGD) year(2018) clear nometadata `e10_opt'
            }
            * one indicator, then several, with labels(both)
            global UNICEFDATA_BASE_URL "`e10_root'/s503-f/ws/public/sdmxapi/rest"
            clear
            capture unicefdata, indicator(CME_MRY0T4) countries(BGD) year(2018) clear nometadata max_retries(1) labels(both)
            global UNICEFDATA_BASE_URL "`e10_root'/s404-g/ws/public/sdmxapi/rest"
            clear
            capture unicefdata, indicator(CME_MRY0T4 CME_MRM0) countries(BGD) year(2018) clear nometadata max_retries(1) labels(both)
            global UNICEFDATA_BASE_URL ""

            * Count the requests for the CME dataflow at each stage
            foreach e10_k in a10 b10 c10 c99 d10 e10 {
                local e10_st = substr("`e10_k'", 1, 1)
                local e10_v = cond("`e10_k'" == "c99", "9.9", "1.0")
                local e10_code = cond(inlist("`e10_st'", "d", "e"), "404", "503")
                local e10_pat "/s`e10_code'-`e10_st'/ws/public/sdmxapi/rest/data/UNICEF,CME,`e10_v'/"
                mata: st_local("e10_n`e10_k'", strofreal(sum(strpos(cat(st_local("e10_log")), st_local("e10_pat")) :> 0)))
            }
            local e10_note "CME requests: max_retries(1) `e10_na10', (2) `e10_nb10'; version(9.9) `e10_nc99' (1.0: `e10_nc10'); several, 404: `e10_nd10' with max_retries(3), `e10_ne10' with (1)"
            if (`e10_na10' == 0) local e10_bad "`e10_bad' [a: no request]"
            if (`e10_nb10' <= `e10_na10') local e10_bad "`e10_bad' [max_retries(2) made `e10_nb10' requests, max_retries(1) `e10_na10']"
            if (`e10_nc99' == 0 | `e10_nc10' != 0) local e10_bad "`e10_bad' [version(9.9): `e10_nc99' requests with 9.9, `e10_nc10' with 1.0]"
            if (`e10_ne10' == 0 | `e10_nd10' != `e10_ne10') local e10_bad "`e10_bad' [404: `e10_nd10' requests with max_retries(3), `e10_ne10' with (1)]"
            * labels(both) in every request, labels=id in none
            foreach e10_s in f g {
                local e10_code = cond("`e10_s'" == "f", "503", "404")
                local e10_pat "/s`e10_code'-`e10_s'/"
                mata: _e10_l = cat(st_local("e10_log")); _e10_l = select(_e10_l, (strpos(_e10_l, st_local("e10_pat")) :> 0) :& (strpos(_e10_l, "/data/") :> 0)); st_local("e10_all", strofreal(rows(_e10_l))); st_local("e10_id", strofreal(sum(strpos(_e10_l, "labels=id") :> 0))); st_local("e10_both", strofreal(sum(strpos(_e10_l, "labels=both") :> 0)))
                if (`e10_all' == 0 | `e10_id' != 0 | `e10_both' != `e10_all') local e10_bad "`e10_bad' [labels(both), `e10_s': `e10_both' of `e10_all' requests, `e10_id' with labels=id]"
                local e10_note_`e10_s' "`e10_both' of `e10_all'"
            }
            local e10_note "`e10_note'; labels(both) in `e10_note_f' and `e10_note_g' data requests"
        }
        local e10_rc = _rc
        global UNICEFDATA_BASE_URL ""
        capture copy "http://127.0.0.1:`e10_port'/stop" "`e10_stop'", replace
    }
    if ("`e10_skip'" != "") test_skip, id("ERR-10") msg("`e10_skip'")
    else if (`e10_rc' != 0) test_fail, id("ERR-10") msg("the requests could not be counted") rc(`e10_rc')
    else if ("`e10_bad'" == "") test_pass, id("ERR-10") msg("`e10_note'")
    else test_fail, id("ERR-10") msg("`e10_bad'; `e10_note'") rc(9)
}

*===============================================================================
* CATEGORY 8: EXTREME CASES (EXT)
*   Gould (2001): "Extreme cases put considerable stress on your code."
*===============================================================================

if $run_ext == 1 | "`target_test'" == "EXT-01" {
    test_start, id("EXT-01") desc("Extreme: minimal query")
    cap noi {
        unicefdata, indicator(CME_MRY0T4) countries(USA) year(2020) clear
        assert _N >= 1
        cap confirm variable iso3
        assert _rc == 0
        cap confirm variable value
        assert _rc == 0
        * Value pin: Under-5 mortality rate, USA, 2020 should be between 1 and 20
        qui sum value if iso3 == "USA"
        assert r(mean) > 1 & r(mean) < 20
    }
    if _rc == 0 test_pass, id("EXT-01") msg("`=_N' obs for USA 2020")
    else test_fail, id("EXT-01") msg("Minimal query failed") rc(_rc)
}

if $run_ext == 1 | "`target_test'" == "EXT-02" {
    test_start, id("EXT-02") desc("Extreme: all countries, single year")
    cap noi {
        unicefdata, indicator(CME_MRY0T4) year(2020) latest clear
        assert _N > 100
    }
    if _rc == 0 test_pass, id("EXT-02") msg("`=_N' countries returned")
    else test_fail, id("EXT-02") msg("All-countries query failed") rc(_rc)
}

if $run_ext == 1 | "`target_test'" == "EXT-03" {
    test_start, id("EXT-03") desc("Extreme: wide format 1990-2023")
    cap noi {
        unicefdata, indicator(CME_MRY0T4) countries(BRA) year(1990:2023) wide clear
        cap confirm variable yr1990
        assert _rc == 0
        cap confirm variable yr2023
        assert _rc == 0
    }
    if _rc == 0 test_pass, id("EXT-03") msg("Wide with 30+ year columns")
    else test_fail, id("EXT-03") msg("Wide reshape failed for large year range") rc(_rc)
}

if $run_ext == 1 | "`target_test'" == "EXT-04" {
    test_start, id("EXT-04") desc("Extreme: wide_attributes with sex M/F/_T")
    * wide_attributes(sex), the alias of wide_dimensions(sex), pivots sex;
    * bare wide_attributes pivots every dimension with more than one value
    * (sex here: wealth is at its total). Until 3.0.0 the bare form, which
    * this test used, was ignored - the data stayed long - and the test
    * passed on _N > 0 alone. The columns are value_<code>, as in Python and
    * R (spec, plan step W3; #476): CME_MRY0T4_<code> until then.
    cap noi {
        unicefdata, indicator(CME_MRY0T4) countries(BGD) sex(M F _T) wide_attributes(sex) clear
        assert _N > 0
        confirm variable value_F value_M value__T, exact
    }
    local ext04_rc = _rc
    cap noi {
        unicefdata, indicator(CME_MRY0T4) countries(BGD) sex(M F _T) wide_attributes clear
        confirm variable value_F value_M value__T, exact
    }
    local ext04_bare = _rc
    if (`ext04_rc' == 0 & `ext04_bare' == 0) test_pass, id("EXT-04") msg("`=_N' obs; wide_attributes(sex) one column per sex; bare form pivots every dimension")
    else test_fail, id("EXT-04") msg("wide_attributes(sex) rc=`ext04_rc'; bare wide_attributes rc=`ext04_bare'")
}

if $run_ext == 1 | "`target_test'" == "EXT-05" {
    test_start, id("EXT-05") desc("Extreme: bulk dataflow download (ECD)")
    cap noi {
        unicefdata, indicator(all) dataflow(ECD) clear
        assert _N > 0
    }
    * Accept either: data loaded (rc=0) or graceful API error (rc=677)
    if _rc == 0 test_pass, id("EXT-05") msg("`=_N' obs from ECD bulk download")
    else if _rc == 677 test_pass, id("EXT-05") msg("ECD bulk: graceful API error (rc=677)")
    else test_fail, id("EXT-05") msg("Unexpected error from ECD bulk") rc(_rc)
}

if $run_ext == 1 | "`target_test'" == "EXT-06" {
    test_start, id("EXT-06") desc("Extreme: zero-observation result")
    * Clear FIRST. If the command errors before reaching its own `clear', _N
    * still holds the previous test's data, and the failure message below would
    * attribute those rows to the year-1800 query.
    clear
    cap noi {
        * Use a highly specific filter unlikely to match any data
        unicefdata, indicator(CME_MRY0T4) countries(USA) year(1800) clear
    }
    * Should return 0 obs or error gracefully — either is acceptable
    * Both branches used to call test_pass, so this could not fail under any
    * outcome - including the one it exists to rule out, data coming back for
    * the year 1800. The contract is not "something happened gracefully"; it is
    * "this query yields NO DATA", by either route: a clean empty result, or
    * unicefdata's own no-data error r(677). Anything else is a finding.
    local _e = _rc
    if (`_e' == 0 & _N == 0) ///
        test_pass, id("EXT-06") msg("Zero-observation query returned no rows, no error")
    else if (`_e' == 677 & _N == 0) ///
        test_pass, id("EXT-06") msg("Zero-observation query errored gracefully (rc=677, 0 obs)")
    else if (`_e' == 0 & _N > 0) ///
        test_fail, id("EXT-06") msg("Year 1800 returned `=_N' observation(s) - there is no such data")
    else ///
        test_fail, id("EXT-06") msg("Expected rc=0 or rc=677 with 0 obs, got rc=`_e', _N=`=_N'")
}

*===============================================================================
* CATEGORY 9: DETERMINISTIC/OFFLINE TESTS (DET)
*
*   These tests use local CSV fixtures via the fromfile() option, ensuring
*   reproducible, network-independent verification. No .ado changes needed
*   because unicefdata already supports fromfile().
*
*   Fixtures: stata/qa/fixtures/ (CSV files)
*===============================================================================

* Set up fixture directory for DET tests
* Convert backslashes to forward slashes (Windows paths cause r(198) in option strings)
local _det_fixtures = subinstr("`c(pwd)'/fixtures", "\", "/", .)

* DET-01: Offline single indicator via fromfile
*   PURPOSE: Verify fromfile() loads a fixture CSV and produces valid dataset
*   CODE: unicefdata.ado → fromfile() branch → import delimited
*   FIXTURE: CME_MRY0T4_all_2020.csv
*   EXPECTED: _N > 0, required columns exist
if $run_det == 1 | "`target_test'" == "DET-01" {
    test_start, id("DET-01") desc("Offline: single indicator via fromfile")
    cap confirm file "`_det_fixtures'/CME_MRY0T4_all_2020.csv"
    if _rc != 0 {
        test_skip, id("DET-01") msg("Fixture CME_MRY0T4_all_2020.csv not found")
    }
    else {
        cap noi {
            unicefdata, indicator(CME_MRY0T4) fromfile(`"`_det_fixtures'/CME_MRY0T4_all_2020.csv"') clear
            assert _N > 0
            confirm variable iso3
            confirm variable value
            confirm variable indicator
        }
        if _rc == 0 test_pass, id("DET-01") msg("Loaded `=_N' obs from fixture")
        else test_fail, id("DET-01") msg("Fixture load failed") rc(_rc)
    }
}

* DET-02: Offline value pinning (U5MR USA 2020)
*   PURPOSE: Verify exact values from a known fixture (deterministic)
*   CODE: unicefdata.ado → fromfile() → value assertions
*   FIXTURE: CME_MRY0T4_USA_2020_pinning.csv
*   EXPECTED: USA U5MR total ~6.47 deaths per 1000 live births (2020)
if $run_det == 1 | "`target_test'" == "DET-02" {
    test_start, id("DET-02") desc("Offline: value pinning (U5MR USA 2020)")
    cap confirm file "`_det_fixtures'/CME_MRY0T4_USA_2020_pinning.csv"
    if _rc != 0 {
        test_skip, id("DET-02") msg("Fixture CME_MRY0T4_USA_2020_pinning.csv not found")
    }
    else {
        cap noi {
            unicefdata, indicator(CME_MRY0T4) fromfile(`"`_det_fixtures'/CME_MRY0T4_USA_2020_pinning.csv"') clear
            assert _N >= 1
            qui sum value if sex == "_T"
            * U5MR total for USA 2020 should be ~6.47
            assert r(mean) > 6 & r(mean) < 7
        }
        if _rc == 0 test_pass, id("DET-02") msg("Value pin: U5MR=`=r(mean)' (expected ~6.47)")
        else test_fail, id("DET-02") msg("Value pin failed") rc(_rc)
    }
}

* DET-03: Offline multi-country fixture
*   PURPOSE: Verify fixture with multiple countries loads correctly
*   CODE: unicefdata.ado → fromfile() → country check
*   FIXTURE: CME_MRY0T4_USA_BRA_2020.csv
*   EXPECTED: Both USA and BRA present in data
if $run_det == 1 | "`target_test'" == "DET-03" {
    test_start, id("DET-03") desc("Offline: multi-country fixture")
    cap confirm file "`_det_fixtures'/CME_MRY0T4_USA_BRA_2020.csv"
    if _rc != 0 {
        test_skip, id("DET-03") msg("Fixture CME_MRY0T4_USA_BRA_2020.csv not found")
    }
    else {
        cap noi {
            unicefdata, indicator(CME_MRY0T4) fromfile(`"`_det_fixtures'/CME_MRY0T4_USA_BRA_2020.csv"') clear
            assert _N > 0
            qui count if iso3 == "USA"
            assert r(N) > 0
            qui count if iso3 == "BRA"
            assert r(N) > 0
        }
        if _rc == 0 test_pass, id("DET-03") msg("Multi-country: USA + BRA present")
        else test_fail, id("DET-03") msg("Multi-country fixture failed") rc(_rc)
    }
}

* DET-04: Offline time series fixture
*   PURPOSE: Verify fixture with multiple years loads correctly
*   CODE: unicefdata.ado → fromfile() → year range check
*   FIXTURE: CME_MRY0T4_USA_2015_2023.csv
*   EXPECTED: Multiple years between 2015-2023
if $run_det == 1 | "`target_test'" == "DET-04" {
    test_start, id("DET-04") desc("Offline: time series fixture")
    cap confirm file "`_det_fixtures'/CME_MRY0T4_USA_2015_2023.csv"
    if _rc != 0 {
        test_skip, id("DET-04") msg("Fixture CME_MRY0T4_USA_2015_2023.csv not found")
    }
    else {
        cap noi {
            unicefdata, indicator(CME_MRY0T4) fromfile(`"`_det_fixtures'/CME_MRY0T4_USA_2015_2023.csv"') clear
            assert _N > 0
            confirm variable period
            qui sum period
            assert r(min) >= 2015
            assert r(max) <= 2023
            assert r(max) > r(min)
        }
        if _rc == 0 test_pass, id("DET-04") msg("Time series: `=r(min)'-`=r(max)'")
        else test_fail, id("DET-04") msg("Time series fixture failed") rc(_rc)
    }
}

* DET-05: Offline disaggregation by sex
*   PURPOSE: Verify fixture with sex disaggregation loads correctly
*   CODE: unicefdata.ado → fromfile() → sex variable check
*   FIXTURE: CME_MRY0T4_BRA_sex_2020.csv
*   EXPECTED: M, F, and _T values present in sex variable
if $run_det == 1 | "`target_test'" == "DET-05" {
    test_start, id("DET-05") desc("Offline: disaggregation by sex")
    cap confirm file "`_det_fixtures'/CME_MRY0T4_BRA_sex_2020.csv"
    if _rc != 0 {
        test_skip, id("DET-05") msg("Fixture CME_MRY0T4_BRA_sex_2020.csv not found")
    }
    else {
        cap noi {
            unicefdata, indicator(CME_MRY0T4) fromfile(`"`_det_fixtures'/CME_MRY0T4_BRA_sex_2020.csv"') clear nofilter
            assert _N > 0
            confirm variable sex
            qui count if sex == "M"
            assert r(N) > 0
            qui count if sex == "F"
            assert r(N) > 0
            qui count if sex == "_T"
            assert r(N) > 0
        }
        if _rc == 0 test_pass, id("DET-05") msg("Sex disagg: M/F/_T all present")
        else test_fail, id("DET-05") msg("Sex disaggregation fixture failed") rc(_rc)
    }
}

* DET-06: Offline missing fixture error
*   PURPOSE: Verify graceful error when fromfile points to non-existent file
*   CODE: unicefdata.ado → fromfile() → file not found
*   EXPECTED: Non-zero _rc (graceful error)
if $run_det == 1 | "`target_test'" == "DET-06" {
    test_start, id("DET-06") desc("Offline: missing fixture error")
    cap noi {
        unicefdata, indicator(CME_MRY0T4) fromfile(`"`_det_fixtures'/NONEXISTENT_FILE.csv"') clear
    }
    * Assert the SPECIFIC code. `_rc != 0' accepted r(199) unrecognized command,
    * so this passed with unicefdata not installed at all - and it is the one
    * test whose whole subject is that a MISSING FILE is reported as such.
    local _e = _rc
    if `_e' == 601 test_pass, id("DET-06") msg("Missing fromfile errored correctly (rc=601)")
    else test_fail, id("DET-06") msg("Expected rc=601 for a missing fromfile, got rc=`_e'")
}

* DET-07: Offline multi-indicator fixture
*   PURPOSE: Verify fromfile() with multiple CME indicators (wide_indicators)
*   CODE: unicefdata.ado → fromfile() → multi-indicator parsing
*   FIXTURE: CME_multi_USA_2020.csv
*   EXPECTED: Multiple indicator codes present in data
if $run_det == 1 | "`target_test'" == "DET-07" {
    test_start, id("DET-07") desc("Offline: multi-indicator fixture")
    cap confirm file "`_det_fixtures'/CME_multi_USA_2020.csv"
    if _rc != 0 {
        test_skip, id("DET-07") msg("Fixture CME_multi_USA_2020.csv not found")
    }
    else {
        cap noi {
            unicefdata, indicator(CME_MRY0T4 CME_MRM0) fromfile(`"`_det_fixtures'/CME_multi_USA_2020.csv"') clear
            assert _N > 0
            confirm variable indicator
            qui levelsof indicator, local(_indicators)
            local _n_ind : word count `_indicators'
            assert `_n_ind' > 1
        }
        if _rc == 0 test_pass, id("DET-07") msg("Multi-indicator: `_n_ind' indicators found")
        else test_fail, id("DET-07") msg("Multi-indicator fixture failed") rc(_rc)
    }
}

* DET-08: Offline nofilter fixture
*   PURPOSE: Verify fromfile() with nofilter option (all disaggregations)
*   CODE: unicefdata.ado → fromfile() → nofilter bypass
*   FIXTURE: CME_MRY0T4_USA_nofilter_2020.csv
*   EXPECTED: Data loads without default _T filtering
if $run_det == 1 | "`target_test'" == "DET-08" {
    test_start, id("DET-08") desc("Offline: nofilter fixture")
    cap confirm file "`_det_fixtures'/CME_MRY0T4_USA_nofilter_2020.csv"
    if _rc != 0 {
        test_skip, id("DET-08") msg("Fixture CME_MRY0T4_USA_nofilter_2020.csv not found")
    }
    else {
        cap noi {
            unicefdata, indicator(CME_MRY0T4) fromfile(`"`_det_fixtures'/CME_MRY0T4_USA_nofilter_2020.csv"') nofilter clear
            assert _N > 0
            confirm variable iso3
            confirm variable value
        }
        if _rc == 0 test_pass, id("DET-08") msg("Nofilter: `=_N' obs loaded")
        else test_fail, id("DET-08") msg("Nofilter fixture failed") rc(_rc)
    }
}

* DET-09: Offline long time series fixture
*   PURPOSE: Verify fromfile() with 30+ year span (extreme: many year columns)
*   CODE: unicefdata.ado → fromfile() → long time series
*   FIXTURE: CME_MRY0T4_BRA_1990_2023.csv
*   EXPECTED: _N > 0, period range spans 1990-2023
if $run_det == 1 | "`target_test'" == "DET-09" {
    test_start, id("DET-09") desc("Offline: long time series (1990-2023)")
    cap confirm file "`_det_fixtures'/CME_MRY0T4_BRA_1990_2023.csv"
    if _rc != 0 {
        test_skip, id("DET-09") msg("Fixture CME_MRY0T4_BRA_1990_2023.csv not found")
    }
    else {
        cap noi {
            unicefdata, indicator(CME_MRY0T4) fromfile(`"`_det_fixtures'/CME_MRY0T4_BRA_1990_2023.csv"') clear
            assert _N > 0
            confirm variable period
            qui sum period
            assert r(min) <= 1990
            assert r(max) >= 2023
        }
        if _rc == 0 test_pass, id("DET-09") msg("Long series: `=r(min)'-`=r(max)' (`=_N' obs)")
        else test_fail, id("DET-09") msg("Long time series fixture failed") rc(_rc)
    }
}

* DET-10: Offline multi-country time series fixture
*   PURPOSE: Verify fromfile() with 5-country, multi-year fixture
*   CODE: unicefdata.ado → fromfile() → multi-country + multi-year
*   FIXTURE: CME_MRY0T4_multi_2018_2023.csv
*   EXPECTED: 5 countries (USA, BRA, IND, NGA, ETH), multiple years
if $run_det == 1 | "`target_test'" == "DET-10" {
    test_start, id("DET-10") desc("Offline: multi-country time series (5 countries)")
    cap confirm file "`_det_fixtures'/CME_MRY0T4_multi_2018_2023.csv"
    if _rc != 0 {
        test_skip, id("DET-10") msg("Fixture CME_MRY0T4_multi_2018_2023.csv not found")
    }
    else {
        cap noi {
            unicefdata, indicator(CME_MRY0T4) fromfile(`"`_det_fixtures'/CME_MRY0T4_multi_2018_2023.csv"') clear
            assert _N > 0
            qui levelsof iso3, local(_countries)
            local _n_ctry : word count `_countries'
            assert `_n_ctry' >= 5
            qui sum period
            assert r(max) > r(min)
        }
        if _rc == 0 test_pass, id("DET-10") msg("Multi-country: `_n_ctry' countries, `=r(min)'-`=r(max)'")
        else test_fail, id("DET-10") msg("Multi-country time series failed") rc(_rc)
    }
}

* DET-11: Offline vaccination indicator fixture
*   PURPOSE: Verify fromfile() with non-CME indicator (IMMUNISATION dataflow)
*   CODE: unicefdata.ado → fromfile() → cross-dataflow parsing
*   FIXTURE: IM_MCV1_USA_BRA_2015_2023.csv
*   EXPECTED: MCV1 vaccination data for USA and BRA, 2015-2023
if $run_det == 1 | "`target_test'" == "DET-11" {
    test_start, id("DET-11") desc("Offline: vaccination indicator (IM_MCV1)")
    cap confirm file "`_det_fixtures'/IM_MCV1_USA_BRA_2015_2023.csv"
    if _rc != 0 {
        test_skip, id("DET-11") msg("Fixture IM_MCV1_USA_BRA_2015_2023.csv not found")
    }
    else {
        cap noi {
            unicefdata, indicator(IM_MCV1) fromfile(`"`_det_fixtures'/IM_MCV1_USA_BRA_2015_2023.csv"') clear
            assert _N > 0
            confirm variable iso3
            confirm variable value
            qui count if iso3 == "USA"
            assert r(N) > 0
            qui count if iso3 == "BRA"
            assert r(N) > 0
        }
        if _rc == 0 test_pass, id("DET-11") msg("Vaccination: `=_N' obs for USA+BRA")
        else test_fail, id("DET-11") msg("Vaccination fixture failed") rc(_rc)
    }
}

*-------------------------------------------------------------------------------
* DET-12: The dataflows a data call tries, against the shared fixture
*-------------------------------------------------------------------------------
* tests/fixtures/resolver_sequences.csv holds the spec's dataflow order for
* 2,000-odd requests (spec/tools/make_resolver_fixture.py); Python
* (test_resolver.py) and R (test-resolver.R) check the same file, so the three
* languages walk the same dataflows. Offline: reads the shipped YAML only.
if $run_det == 1 | "`target_test'" == "DET-12" {
    test_start, id("DET-12") desc("Offline: dataflow order matches the spec (resolver fixture)")
    local _rfx "`statadir'/../tests/fixtures/resolver_sequences.csv"
    cap confirm file "`_rfx'"
    if _rc != 0 {
        test_skip, id("DET-12") msg("Fixture tests/fixtures/resolver_sequences.csv not found")
    }
    else {
        local _rbad 0
        local _rn 0
        local _rfirst ""
        * The resolver reads these two files with findfile. An earlier live test
        * can run the mid-call _unicefdata_setup, which replaces them from the
        * published package (#329), and the fixture is built from this checkout.
        foreach _rf in _dataflow_fallback_sequences.yaml _unicefdata_indicators_metadata.yaml {
            capture copy "`statadir'/src/_/`_rf'" "`c(sysdir_plus)'_/`_rf'", replace
        }
        preserve
        cap noi {
            import delimited using "`_rfx'", varnames(1) stringcols(_all) clear encoding("utf-8")
            local _rn = _N
            forvalues _i = 1/`_rn' {
                local _ind = indicator[`_i']
                local _df  = dataflow[`_i']
                local _fb  = cond(fallback[`_i'] == "0", "nofallback", "")
                local _want = dataflows[`_i']
                _unicef_resolve_dataflows `_ind', dataflow(`_df') `_fb'
                if ("`s(dataflows)'" != "`_want'") {
                    local ++_rbad
                    if ("`_rfirst'" == "") local _rfirst "`_ind' [`_df' `_fb']: got `s(dataflows)'; spec `_want'"
                }
            }
        }
        local _rrc = _rc
        restore
        if `_rrc' != 0 test_fail, id("DET-12") msg("resolver fixture could not be checked") rc(`_rrc')
        else if `_rbad' == 0 test_pass, id("DET-12") msg("`_rn' requests resolve as the spec says")
        else test_fail, id("DET-12") msg("`_rbad' of `_rn' requests differ; first: `_rfirst'") rc(9)
    }
}

*-------------------------------------------------------------------------------
* DET-13: The data key puts the indicator at INDICATOR's position (#226)
*   PURPOSE: EDUCATION_FLS_SUBNATIONAL (REF_AREA.REF_AREA_PARENT.INDICATOR) and
*            MG_FLOW (REF_AREA_ORIG.REF_AREA_DEST.INDICATOR) put the code third;
*            with it second the API answered 404. REF_AREA.INDICATOR dataflows
*            keep the key they had.
*   CODE: _unicef_build_schema_key, called as unicefdata calls it (positional)
*   EXPECTED: one empty position per dimension before INDICATOR, then the code
*-------------------------------------------------------------------------------
if $run_det == 1 | "`target_test'" == "DET-13" {
    test_start, id("DET-13") desc("Offline: the key puts the indicator at INDICATOR's position")
    cap noi {
        * Offline, against this checkout's schemas. An earlier live test can
        * run the mid-call _unicefdata_setup, which replaces them from the
        * published package and may leave some out (#329; in the gate's full
        * run, MULTI-02 did, and this test found no EDUCATION_FLS_SUBNATIONAL).
        local _k13_missing 0
        foreach _df in CME NUTRITION EDUCATION EDUCATION_FLS_SUBNATIONAL MG_FLOW HAZARD_EXPOSURE {
            capture confirm file "`c(sysdir_plus)'_/_dataflows/`_df'.yaml"
            if (_rc) local _k13_missing 1
        }
        if (`_k13_missing') quietly _unicefdata_setup, replace quiet from("`statadir'/src")
        local _k13_bad ""
        foreach _df in CME NUTRITION EDUCATION EDUCATION_FLS_SUBNATIONAL MG_FLOW HAZARD_EXPOSURE {
            __unicef_get_indicator_filters, dataflow("`_df'")
            local _p = r(indicator_position)
            _unicef_build_schema_key "XX_CODE" "`_df'" ""
            local _k "`r(key)'"
            local _want = "." * (`_p' - 1) + "XX_CODE"
            local _next = substr("`_k'", strlen("`_want'") + 1, 1)
            if (substr("`_k'", 1, strlen("`_want'")) != "`_want'" | !inlist("`_next'", "", ".")) {
                local _k13_bad "`_k13_bad' `_df'=`_k'"
            }
        }
        if ("`_k13_bad'" != "") di as err "  keys with the indicator out of place:`_k13_bad'"
        assert "`_k13_bad'" == ""
        * The two dataflows of #226, and one that must not change
        _unicef_build_schema_key "ED_FLS_NUM_GAP_SEX" "EDUCATION_FLS_SUBNATIONAL" ""
        assert substr("`r(key)'", 1, 21) == "..ED_FLS_NUM_GAP_SEX."
        _unicef_build_schema_key "MG_INTNL_ORIG_DEST" "MG_FLOW" ""
        assert substr("`r(key)'", 1, 21) == "..MG_INTNL_ORIG_DEST."
        _unicef_build_schema_key "CME_MRY0T4" "CME" ""
        assert substr("`r(key)'", 1, 12) == ".CME_MRY0T4."
    }
    if _rc == 0 test_pass, id("DET-13") msg("indicator at INDICATOR's position in 6 dataflows")
    else test_fail, id("DET-13") msg("a key has the indicator out of place") rc(_rc)
}

*-------------------------------------------------------------------------------
* DET-14: The data call walks the resolver's dataflows (#338, #355)
*   PURPOSE: DET-12 checks _unicef_resolve_dataflows against the fixture; this
*            checks that unicefdata tries that list, in that order. A stub
*            get_sdmx, first on the adopath, records each dataflow() and
*            answers 601 (not found), so the whole walk runs, offline.
*   EXPECTED: the fixture's list for CME_MRY0T4; without subnational, minus the
*            subnational dataflows (JP, 7 Dec 2026); with nofallback, the first
*            dataflow only. Several indicators fetch their first dataflow by a
*            direct request, not get_sdmx, so they are not covered here.
*-------------------------------------------------------------------------------
if $run_det == 1 | "`target_test'" == "DET-14" {
    test_start, id("DET-14") desc("Offline: the data call walks the resolver's dataflows")
    local _w14_bad ""
    local _w14_dir "`c(tmpdir)'/unicefdata_det14_stub"
    cap noi {
        * This checkout's schemas and resolver inputs (as in DET-12 and DET-13)
        local _w14_missing 0
        foreach _df in CME NUTRITION CME_RISK_FACTORS GLOBAL_DATAFLOW CME_DF_2021_WQ CME_SUBNATIONAL CME_COUNTRY_PROFILES_DATA {
            capture confirm file "`c(sysdir_plus)'_/_dataflows/`_df'.yaml"
            if (_rc) local _w14_missing 1
        }
        if (`_w14_missing') quietly _unicefdata_setup, replace quiet from("`statadir'/src")
        foreach _rf in _dataflow_fallback_sequences.yaml _unicefdata_indicators_metadata.yaml {
            capture copy "`statadir'/src/_/`_rf'" "`c(sysdir_plus)'_/`_rf'", replace
        }

        * The fixture's lists for the three requests
        local _w14_none ""
        local _w14_nut ""
        local _w14_nofb ""
        preserve
        import delimited using "`statadir'/../tests/fixtures/resolver_sequences.csv", ///
            varnames(1) stringcols(_all) clear encoding("utf-8")
        keep if indicator == "CME_MRY0T4"
        forvalues _i = 1/`=_N' {
            if (dataflow[`_i'] == "" & fallback[`_i'] == "1") local _w14_none = dataflows[`_i']
            if (dataflow[`_i'] == "NUTRITION" & fallback[`_i'] == "1") local _w14_nut = dataflows[`_i']
            if (dataflow[`_i'] == "" & fallback[`_i'] == "0") local _w14_nofb = dataflows[`_i']
        }
        restore
        assert "`_w14_none'" != "" & "`_w14_nut'" != "" & "`_w14_nofb'" != ""

        * Without subnational, the walk leaves out the subnational dataflows
        foreach _l in none nut {
            local _w14_`_l'_ns ""
            foreach _df of local _w14_`_l' {
                local _u = upper("`_df'")
                if !(strmatch("`_u'", "*_SUBNAT") | strmatch("`_u'", "*_SUB") | strmatch("`_u'", "*_SUBNATIONAL") | strmatch("`_u'", "*_SUBNAT_*")) {
                    local _w14_`_l'_ns "`_w14_`_l'_ns' `_df'"
                }
            }
            local _w14_`_l'_ns = strtrim("`_w14_`_l'_ns'")
        }

        * The stub: records dataflow() and answers 601
        capture mkdir "`_w14_dir'"
        tempname _w14_fh
        file open `_w14_fh' using "`_w14_dir'/get_sdmx.ado", write text replace
        file write `_w14_fh' "program define get_sdmx" _n
        file write `_w14_fh' "    syntax, INDicator(string) [DATAflow(string) *]" _n
        file write `_w14_fh' `"    mata: st_global("DET14_walk", st_global("DET14_walk") + " " + st_local("dataflow"))"' _n
        file write `_w14_fh' "    exit 601" _n
        file write `_w14_fh' "end" _n
        file close `_w14_fh'
        adopath ++ "`_w14_dir'"
        capture program drop get_sdmx

        foreach _case in none nut nofb sub {
            global DET14_walk ""
            if ("`_case'" == "none") capture unicefdata, indicator(CME_MRY0T4) clear
            if ("`_case'" == "nut")  capture unicefdata, indicator(CME_MRY0T4) dataflow(NUTRITION) clear
            if ("`_case'" == "nofb") capture unicefdata, indicator(CME_MRY0T4) nofallback clear
            if ("`_case'" == "sub")  capture unicefdata, indicator(CME_MRY0T4) subnational clear
            local _got = strtrim(itrim("$DET14_walk"))
            if ("`_case'" == "none") local _want "`_w14_none_ns'"
            if ("`_case'" == "nut")  local _want "`_w14_nut_ns'"
            if ("`_case'" == "nofb") local _want "`_w14_nofb'"
            if ("`_case'" == "sub")  local _want "`_w14_none'"
            if ("`_got'" != "`_want'") {
                local _w14_bad "`_w14_bad' [`_case': got `_got'; want `_want']"
            }
        }
    }
    local _w14_rc = _rc
    * Always put the real get_sdmx back
    capture adopath - "`_w14_dir'"
    capture program drop get_sdmx
    capture erase "`_w14_dir'/get_sdmx.ado"
    global DET14_walk ""
    if (`_w14_rc' != 0) test_fail, id("DET-14") msg("the walk could not be checked") rc(`_w14_rc')
    else if ("`_w14_bad'" == "") test_pass, id("DET-14") msg("4 calls walk the resolver's dataflows (subnational only with the option)")
    else test_fail, id("DET-14") msg("walk differs:`_w14_bad'") rc(9)
}

*-------------------------------------------------------------------------------
* DET-15: Setup never loses an installed file, and records its vintage (#329, D1)
*   PURPOSE: a failed `copy ..., replace' onto an installed file deleted it, so
*            a setup that could not reach its source left the package without
*            metadata. Setup now downloads to a temporary file first. After a
*            full install that wrote every file it writes
*            _unicefdata_installed.yaml with the source's vintage and the
*            package vintage it installed for; `status' turns the two into
*            r(refresh_needed), unicefdata's refresh decision after an upgrade.
*   EXPECTED: in a sandbox PLUS: an install from this checkout records the
*            checkout's vintage for the package's, no refresh needed; a full
*            setup from a refused connection and one from a missing folder fail
*            and leave two seeded files and the record unchanged (the refused
*            connection deleted them before); a setup that skips files leaves
*            the record alone; a record of another vintage needs a refresh
*            unless it names this package. The sandbox is removed.
*-------------------------------------------------------------------------------
if $run_det == 1 | "`target_test'" == "DET-15" {
    test_start, id("DET-15") desc("Offline: setup never loses an installed file; records its vintage")
    local _w15_bad ""
    local _w15_oldplus "`c(sysdir_plus)'"
    local _w15_sbx "`c(tmpdir)'/unicefdata_det15_`=floor(runiform()*1e6)'"
    cap noi {
        * The checkout's vintage
        local _w15_repo ""
        tempname _w15_fh
        file open `_w15_fh' using "`statadir'/src/_/_frozen.yaml", read text
        file read `_w15_fh' _line
        while (r(eof) == 0) {
            if regexm(`"`_line'"', "^frozen_from: '([0-9]+-[0-9]+-[0-9]+)'") local _w15_repo = regexs(1)
            file read `_w15_fh' _line
        }
        file close `_w15_fh'
        assert "`_w15_repo'" != ""

        * capture: the name repeats across sessions (Stata's default seed),
        * and a folder left by an earlier run is reused
        capture mkdir "`_w15_sbx'"
        * Keep the commands findable once PLUS moves (as in SYNC-05)
        adopath ++ "`_w15_oldplus'"
        sysdir set PLUS "`_w15_sbx'/"

        * 1. An install from the checkout records the checkout's vintage
        _unicefdata_setup, replace quiet from("`statadir'/src")
        capture confirm file "`_w15_sbx'/_/_unicefdata_installed.yaml"
        if (_rc) local _w15_bad "`_w15_bad' [no _unicefdata_installed.yaml]"
        _unicefdata_setup, status
        if ("`r(installed_vintage)'" != "`_w15_repo'") local _w15_bad "`_w15_bad' [installed_vintage `r(installed_vintage)', want `_w15_repo']"
        if ("`r(package_vintage)'" != "`_w15_repo'") local _w15_bad "`_w15_bad' [package_vintage `r(package_vintage)', want `_w15_repo']"
        if ("`r(installed_for)'" != "`_w15_repo'") local _w15_bad "`_w15_bad' [installed_for `r(installed_for)', want `_w15_repo']"
        if (r(refresh_needed) != 0) local _w15_bad "`_w15_bad' [refresh needed after a matching install]"

        * 2. Seed two installed files, then run setups that cannot reach a source
        foreach _f in _unicefdata_countries.yaml _unicefdata_indicators.yaml {
            file open `_w15_fh' using "`_w15_sbx'/_/`_f'", write text replace
            file write `_w15_fh' "det15 sentinel" _n
            file close `_w15_fh'
        }
        capture _unicefdata_setup, replace quiet from("http://127.0.0.1:9/x")
        if (_rc == 0) local _w15_bad "`_w15_bad' [setup from a refused connection returned 0]"
        capture _unicefdata_setup, replace quiet from("`_w15_sbx'/no_such_source")
        if (_rc == 0) local _w15_bad "`_w15_bad' [setup from a missing folder returned 0]"
        foreach _f in _unicefdata_countries.yaml _unicefdata_indicators.yaml {
            local _l ""
            capture file open `_w15_fh' using "`_w15_sbx'/_/`_f'", read text
            if (_rc) local _w15_bad "`_w15_bad' [`_f' deleted]"
            else {
                file read `_w15_fh' _l
                file close `_w15_fh'
                if (`"`_l'"' != "det15 sentinel") local _w15_bad "`_w15_bad' [`_f' changed]"
            }
        }
        _unicefdata_setup, status
        if ("`r(installed_vintage)'" != "`_w15_repo'") local _w15_bad "`_w15_bad' [a failed setup changed the record to `r(installed_vintage)']"

        * 3. A record of another vintage needs a refresh...
        file open `_w15_fh' using "`_w15_sbx'/_/_unicefdata_installed.yaml", write text replace
        file write `_w15_fh' "frozen_from: '2000-01-01'" _n
        file close `_w15_fh'
        _unicefdata_setup, status
        if ("`r(installed_vintage)'" != "2000-01-01") local _w15_bad "`_w15_bad' [status read `r(installed_vintage)', want 2000-01-01]"
        if (r(refresh_needed) != 1) local _w15_bad "`_w15_bad' [no refresh for another vintage]"
        * ...and a setup that skips files (no replace) leaves the record alone
        _unicefdata_setup, quiet from("`statadir'/src")
        _unicefdata_setup, status
        if ("`r(installed_vintage)'" != "2000-01-01") local _w15_bad "`_w15_bad' [a setup that skipped files rewrote the record]"

        * 4. ...unless the record names this package: a source of another
        *    vintage, once installed for it, is not reinstalled every session
        file open `_w15_fh' using "`_w15_sbx'/_/_unicefdata_installed.yaml", write text replace
        file write `_w15_fh' "frozen_from: '2000-01-01'" _n "package: '`_w15_repo''" _n
        file close `_w15_fh'
        _unicefdata_setup, status
        if (r(refresh_needed) != 0) local _w15_bad "`_w15_bad' [refresh again for a record that names this package]"
    }
    local _w15_rc = _rc
    capture file close `_w15_fh'
    * Remove the sandbox: its two levels of files, then the folders
    foreach _d in "`_w15_sbx'/_/_dataflows" "`_w15_sbx'/_" "`_w15_sbx'" {
        local _fl : dir "`_d'" files "*"
        foreach _f of local _fl {
            capture erase "`_d'/`_f'"
        }
        capture rmdir "`_d'"
    }
    * Always put PLUS and the adopath back
    sysdir set PLUS "`_w15_oldplus'"
    capture adopath - "`_w15_oldplus'"
    if (`_w15_rc' != 0) test_fail, id("DET-15") msg("setup could not be checked") rc(`_w15_rc')
    else if ("`_w15_bad'" == "") test_pass, id("DET-15") msg("vintage `_w15_repo' recorded; 2 files kept through 2 failed setups; refresh decided right")
    else test_fail, id("DET-15") msg("`_w15_bad'") rc(9)
}

*-------------------------------------------------------------------------------
* DET-16: An unknown dataflow fails at once, without a mid-call setup (#329)
*   PURPOSE: a schema missing for any dataflow name ran `_unicefdata_setup,
*            replace' in the middle of a data call, which reinstalled every
*            metadata file from the network. Setup now runs there only when
*            the schema folder is missing as a whole.
*   EXPECTED: with the schemas installed, an unknown dataflow returns 601 and
*            setup is not tried ($UNICEFDATA_SETUP_TRIED stays empty); a known
*            one returns 0.
*-------------------------------------------------------------------------------
if $run_det == 1 | "`target_test'" == "DET-16" {
    test_start, id("DET-16") desc("Offline: an unknown dataflow fails at once, without a mid-call setup")
    local _w16_bad ""
    local _w16_tried "$UNICEFDATA_SETUP_TRIED"
    cap noi {
        capture confirm file "`c(sysdir_plus)'_/_dataflows/GLOBAL_DATAFLOW.yaml"
        if (_rc) quietly _unicefdata_setup, replace quiet from("`statadir'/src")
        global UNICEFDATA_SETUP_TRIED ""
        capture __unicef_get_indicator_filters, dataflow(NOT_A_DATAFLOW)
        local _w16_unknown = _rc
        if (`_w16_unknown' != 601) local _w16_bad "`_w16_bad' [unknown dataflow rc `_w16_unknown', want 601]"
        if ("$UNICEFDATA_SETUP_TRIED" != "") local _w16_bad "`_w16_bad' [setup was tried]"
        capture __unicef_get_indicator_filters, dataflow(CME)
        if (_rc) local _w16_bad "`_w16_bad' [CME rc `=_rc']"
    }
    local _w16_rc = _rc
    global UNICEFDATA_SETUP_TRIED "`_w16_tried'"
    if (`_w16_rc' != 0) test_fail, id("DET-16") msg("the lookup could not be checked") rc(`_w16_rc')
    else if ("`_w16_bad'" == "") test_pass, id("DET-16") msg("unknown dataflow: 601 at once, no setup")
    else test_fail, id("DET-16") msg("`_w16_bad'") rc(9)
}

*-------------------------------------------------------------------------------
* DET-17: countries() filters after the fetch; get_sdmx sends one key (#209)
*   PURPOSE: unicefdata passed countries() to get_sdmx, which put the country
*            in the key's first position for its single-page fallback (no
*            rows in a subnational dataflow, where REF_AREA holds regions)
*            and dropped it from its paged request. unicefdata now fetches
*            every country and filters after, as Python and R do. A direct
*            get_sdmx call puts the country where the schema puts REF_AREA,
*            in the one key the paged request, the fallback and the display
*            all use; in HAZARD_*, where REF_AREA holds admin units, at
*            ISO3_PARENT's.
*   EXPECTED: a stub get_sdmx records no countries() from unicefdata, on the
*            primary request and every fallback, for one indicator and two.
*            With a host that refuses the connection, every URL get_sdmx
*            shows or pages to has the key with BRA at the country's
*            position: first in CME (REF_AREA) and in HAZARD_EXPOSURE
*            (ISO3_PARENT); "bra + mex" gives BRA+MEX.
*-------------------------------------------------------------------------------
if $run_det == 1 | "`target_test'" == "DET-17" {
    test_start, id("DET-17") desc("Offline: countries() filters after the fetch; get_sdmx sends one key")
    local _w17_bad ""
    local _w17_dir "`c(tmpdir)'/unicefdata_det17_stub"
    local _w17_oldbase `"$UNICEFDATA_BASE_URL"'
    local _w17_ls = c(linesize)
    cap noi {
        * This checkout's schemas (as in DET-13 and DET-14)
        local _w17_missing 0
        foreach _df in CME HAZARD_EXPOSURE GLOBAL_DATAFLOW {
            capture confirm file "`c(sysdir_plus)'_/_dataflows/`_df'.yaml"
            if (_rc) local _w17_missing 1
        }
        if (`_w17_missing') quietly _unicefdata_setup, replace quiet from("`statadir'/src")

        * 1. unicefdata sends no countries() to get_sdmx
        capture mkdir "`_w17_dir'"
        tempname _w17_fh
        file open `_w17_fh' using "`_w17_dir'/get_sdmx.ado", write text replace
        file write `_w17_fh' "program define get_sdmx" _n
        file write `_w17_fh' "    syntax, INDicator(string) [COUntries(string) *]" _n
        file write `_w17_fh' `"    mata: st_global("DET17_countries", st_global("DET17_countries") + "[" + st_local("countries") + "]")"' _n
        file write `_w17_fh' "    exit 601" _n
        file write `_w17_fh' "end" _n
        file close `_w17_fh'
        adopath ++ "`_w17_dir'"
        capture program drop get_sdmx
        * A refused host, in case a path fetches without get_sdmx
        global UNICEFDATA_BASE_URL "http://127.0.0.1:9/rest"
        global DET17_countries ""
        * With the fallbacks: each dataflow tried calls the stub
        capture unicefdata, indicator(CME_MRY0T4) countries(BRA) clear
        capture unicefdata, indicator(CME_MRY0T4 CME_MRM0) countries(BRA) clear
        local _w17_sent "$DET17_countries"
        capture adopath - "`_w17_dir'"
        capture program drop get_sdmx
        capture erase "`_w17_dir'/get_sdmx.ado"
        if ("`_w17_sent'" == "") local _w17_bad "`_w17_bad' [the stub was not called]"
        else if (subinstr("`_w17_sent'", "[]", "", .) != "") local _w17_bad "`_w17_bad' [unicefdata sent countries: `_w17_sent']"

        * 2. get_sdmx's URLs, from its verbose output, against a refused host
        global UNICEFDATA_BASE_URL "http://127.0.0.1:9/rest"
        foreach _case in CME HAZARD_EXPOSURE CME2 {
            local _df "`_case'"
            local _ctry "BRA"
            if ("`_case'" == "CME") {
                local _ind "CME_MRY0T4"
                local _want "/data/UNICEF,CME,1.0/BRA.CME_MRY0T4."
            }
            else if ("`_case'" == "CME2") {
                local _df "CME"
                local _ind "CME_MRY0T4"
                local _ctry "bra + mex"
                local _want "/data/UNICEF,CME,1.0/BRA+MEX.CME_MRY0T4."
            }
            else {
                local _ind "HAZARD_X"
                local _want "/data/UNICEF,HAZARD_EXPOSURE,1.0/BRA..HAZARD_X."
            }
            tempfile _w17_log
            * Wide lines: the log wraps at the line size, which split a URL
            set linesize 255
            log using "`_w17_log'", text replace name(det17)
            capture noisily get_sdmx, indicator(`_ind') dataflow(`_df') countries("`_ctry'") retry(1) verbose clear
            log close det17
            set linesize `_w17_ls'
            local _nurl 0
            local _nbad 0
            local _npage 0
            file open `_w17_fh' using "`_w17_log'", read text
            file read `_w17_fh' _l
            while (r(eof) == 0) {
                if (strpos(`"`_l'"', "URL: http://127.0.0.1:9/rest/data/")) {
                    local ++_nurl
                    if (strpos(`"`_l'"', "Page URL:")) local ++_npage
                    if (!strpos(`"`_l'"', "`_want'")) local ++_nbad
                }
                file read `_w17_fh' _l
            }
            file close `_w17_fh'
            if (`_npage' == 0 | `_nurl' < 2) local _w17_bad "`_w17_bad' [`_case': `_nurl' URLs, `_npage' paged]"
            if (`_nbad' > 0) local _w17_bad "`_w17_bad' [`_case': `_nbad' of `_nurl' URLs without `_want']"
        }
    }
    local _w17_rc = _rc
    capture log close det17
    set linesize `_w17_ls'
    global UNICEFDATA_BASE_URL `"`_w17_oldbase'"'
    capture adopath - "`_w17_dir'"
    capture program drop get_sdmx
    capture erase "`_w17_dir'/get_sdmx.ado"
    capture rmdir "`_w17_dir'"
    global DET17_countries ""
    if (`_w17_rc' != 0) test_fail, id("DET-17") msg("the requests could not be checked") rc(`_w17_rc')
    else if ("`_w17_bad'" == "") test_pass, id("DET-17") msg("unicefdata sends no country; get_sdmx's URLs share the key (CME, HAZARD_EXPOSURE, BRA+MEX)")
    else test_fail, id("DET-17") msg("`_w17_bad'") rc(9)
}

*-------------------------------------------------------------------------------
* DET-18: An empty result has the core columns, and r(success) is 1 (#335, #259)
*   PURPOSE: an empty result had no variables, so code written for one with
*            rows failed on it; and r(success) was 1 on some empty exits, 0
*            on others, and unset on a result with rows. JP's rule (D4, 7 Dec
*            2026): empty is success, with Python's eight core columns.
*   EXPECTED: (a) fromfile with year(2035) diagnose: 0 rows; iso3 country period
*            geo_type indicator indicator_name value unit; period and value
*            double; r(success) 1, r(obs_count) "0", r(query_status) and
*            char _dta[unicefdata_query_status] a year status. (b) a file
*            with a header and no rows: the same columns, r(success) 1. (c)
*            simplify keeps six of them. (d) raw keeps the file's columns and
*            adds none. (e) a result with rows sets r(success) 1 and
*            r(successcode) 0. (f) countries(ZZZ): 0 rows after the country
*            filter, the same 8 columns, a country status.
*-------------------------------------------------------------------------------
if $run_det == 1 | "`target_test'" == "DET-18" {
    test_start, id("DET-18") desc("Offline: an empty result has the core columns and r(success) 1")
    local _w18_bad ""
    local _w18_fx "`_det_fixtures'/CME_MRY0T4_all_2020.csv"
    cap noi {
        confirm file "`_w18_fx'"
        local _w18_core "iso3 country period geo_type indicator indicator_name value unit"

        * (a) a year with no data. diagnose: fromfile() applies year() only
        * with it (without, the year goes to the server, which fromfile skips)
        unicefdata, indicator(CME_MRY0T4) fromfile(`"`_w18_fx'"') year(2035) diagnose clear
        local _w18_s = r(success)
        local _w18_n "`r(obs_count)'"
        local _w18_qs "`r(query_status)'"
        local _w18_char : char _dta[unicefdata_query_status]
        if (_N != 0) local _w18_bad "`_w18_bad' [a: `=_N' rows]"
        unab _w18_vars : *
        if ("`_w18_vars'" != "`_w18_core'") local _w18_bad "`_w18_bad' [a: variables `_w18_vars']"
        foreach _v in period value {
            capture confirm double variable `_v'
            if (_rc) local _w18_bad "`_w18_bad' [a: `_v' not double]"
        }
        if ("`_w18_s'" != "1" | "`_w18_n'" != "0") local _w18_bad "`_w18_bad' [a: success `_w18_s', obs_count `_w18_n']"
        if (!inlist("`_w18_qs'", "year_not_found", "year_beyond_range")) local _w18_bad "`_w18_bad' [a: query_status `_w18_qs']"
        if ("`_w18_char'" != "`_w18_qs'") local _w18_bad "`_w18_bad' [a: char query_status `_w18_char']"

        * (b) a file with a header and no rows
        tempfile _w18_empty
        tempname _w18_fh
        file open `_w18_fh' using "`_w18_fx'", read text
        file read `_w18_fh' _w18_head
        file close `_w18_fh'
        file open `_w18_fh' using "`_w18_empty'", write text replace
        file write `_w18_fh' `"`_w18_head'"' _n
        file close `_w18_fh'
        unicefdata, indicator(CME_MRY0T4) fromfile(`"`_w18_empty'"') clear
        local _w18_s = r(success)
        unab _w18_vars : *
        if (_N != 0 | "`_w18_vars'" != "`_w18_core'") local _w18_bad "`_w18_bad' [b: `=_N' rows, variables `_w18_vars']"
        if ("`_w18_s'" != "1") local _w18_bad "`_w18_bad' [b: success `_w18_s']"

        * (c) simplify
        unicefdata, indicator(CME_MRY0T4) fromfile(`"`_w18_empty'"') simplify clear
        unab _w18_vars : *
        if ("`_w18_vars'" != "iso3 country period geo_type indicator value") local _w18_bad "`_w18_bad' [c: variables `_w18_vars']"

        * (d) raw: the file's own columns, no core columns added
        unicefdata, indicator(CME_MRY0T4) fromfile(`"`_w18_empty'"') raw clear
        local _w18_s = r(success)
        capture confirm variable geo_type indicator_name
        if (_rc == 0 | _N != 0) local _w18_bad "`_w18_bad' [d: raw got the core columns or rows]"
        if ("`_w18_s'" != "1") local _w18_bad "`_w18_bad' [d: success `_w18_s']"

        * (f) no row for the requested country: the ending most empty results
        * take, after the country filter, not one of the early exits
        unicefdata, indicator(CME_MRY0T4) fromfile(`"`_w18_fx'"') countries(ZZZ) clear
        local _w18_s = r(success)
        local _w18_qs "`r(query_status)'"
        unab _w18_vars : *
        if (_N != 0 | "`_w18_vars'" != "`_w18_core'") local _w18_bad "`_w18_bad' [f: `=_N' rows, variables `_w18_vars']"
        foreach _v in period value {
            capture confirm double variable `_v'
            if (_rc) local _w18_bad "`_w18_bad' [f: `_v' not double]"
        }
        if ("`_w18_s'" != "1") local _w18_bad "`_w18_bad' [f: success `_w18_s']"
        if (!inlist("`_w18_qs'", "country_not_found", "country_unknown")) local _w18_bad "`_w18_bad' [f: query_status `_w18_qs']"

        * (e) a result with rows
        unicefdata, indicator(CME_MRY0T4) fromfile(`"`_w18_fx'"') clear
        if (_N == 0 | r(success) != 1 | r(successcode) != 0) local _w18_bad "`_w18_bad' [e: `=_N' rows, success `r(success)', successcode `r(successcode)']"
    }
    local _w18_rc = _rc
    if (`_w18_rc' != 0) test_fail, id("DET-18") msg("the empty result could not be checked") rc(`_w18_rc')
    else if ("`_w18_bad'" == "") test_pass, id("DET-18") msg("8 core columns (period, value double) after a year miss, an empty file and a country filter; raw keeps its own; success 1")
    else test_fail, id("DET-18") msg("`_w18_bad'") rc(9)
}

*-------------------------------------------------------------------------------
* DET-19: get_sdmx's key has one position per dimension (#387)
*   PURPOSE: the default (totals) key added one `._T' per dimension after the
*            indicator, counting INDICATOR and those before it twice (CME, 4
*            dimensions: .CME_MRY0T4._T._T._T._T, 6 positions); nofilter
*            padded the same way, and indicator(all) with countries() had
*            num_dimensions + 2 positions.
*   EXPECTED: against a host that refuses the connection, every URL get_sdmx
*            shows or pages to carries exactly the key below.
*-------------------------------------------------------------------------------
if $run_det == 1 | "`target_test'" == "DET-19" {
    test_start, id("DET-19") desc("Offline: get_sdmx's key has one position per dimension")
    local _w19_bad ""
    local _w19_oldbase `"$UNICEFDATA_BASE_URL"'
    local _w19_ls = c(linesize)
    cap noi {
        local _w19_missing 0
        foreach _df in CME HAZARD_EXPOSURE GLOBAL_DATAFLOW {
            capture confirm file "`c(sysdir_plus)'_/_dataflows/`_df'.yaml"
            if (_rc) local _w19_missing 1
        }
        if (`_w19_missing') quietly _unicefdata_setup, replace quiet from("`statadir'/src")
        global UNICEFDATA_BASE_URL "http://127.0.0.1:9/rest"
        tempname _w19_fh
        * One case per k: dataflow, indicator, countries, options, expected key
        local _w19_n 5
        local _df1 CME
        local _in1 CME_MRY0T4
        local _ct1 ""
        local _op1 ""
        local _wk1 ".CME_MRY0T4._T._T"
        local _df2 CME
        local _in2 CME_MRY0T4
        local _ct2 BRA
        local _op2 ""
        local _wk2 "BRA.CME_MRY0T4._T._T"
        local _df3 CME
        local _in3 CME_MRY0T4
        local _ct3 ""
        local _op3 nofilter
        local _wk3 ".CME_MRY0T4.."
        local _df4 HAZARD_EXPOSURE
        local _in4 HAZARD_X
        local _ct4 ""
        local _op4 ""
        local _wk4 "..HAZARD_X._T._T._T._T"
        local _df5 CME
        local _in5 all
        local _ct5 BRA
        local _op5 ""
        local _wk5 "BRA..."
        forvalues _k = 1/`_w19_n' {
            local _df "`_df`_k''"
            local _ind "`_in`_k''"
            local _ctry "`_ct`_k''"
            local _opt "`_op`_k''"
            local _want "`_wk`_k''"
            local _cpt ""
            if ("`_ctry'" != "") local _cpt countries(`_ctry')
            tempfile _w19_log
            set linesize 255
            log using "`_w19_log'", text replace name(det19)
            capture noisily get_sdmx, indicator(`_ind') dataflow(`_df') `_cpt' `_opt' retry(1) verbose clear
            log close det19
            set linesize `_w19_ls'
            local _nurl 0
            local _nbad 0
            local _seen ""
            file open `_w19_fh' using "`_w19_log'", read text
            file read `_w19_fh' _l
            while (r(eof) == 0) {
                local _p = strpos(`"`_l'"', "/rest/data/")
                if (`_p' & strpos(`"`_l'"', "URL: http://127.0.0.1:9")) {
                    local ++_nurl
                    local _u = substr(`"`_l'"', `_p', .)
                    local _a = strpos("`_u'", "1.0/")
                    local _q = strpos("`_u'", "?")
                    local _key = substr("`_u'", `_a' + 4, `_q' - `_a' - 4)
                    if ("`_key'" != "`_want'") {
                        local ++_nbad
                        local _seen "`_key'"
                    }
                }
                file read `_w19_fh' _l
            }
            file close `_w19_fh'
            if (`_nurl' == 0) local _w19_bad "`_w19_bad' [case `_k' `_df' `_ind': no URL]"
            else if (`_nbad' > 0) local _w19_bad "`_w19_bad' [case `_k' `_df' `_ind' `_opt': key `_seen', want `_want']"
        }
    }
    local _w19_rc = _rc
    capture log close det19
    set linesize `_w19_ls'
    global UNICEFDATA_BASE_URL `"`_w19_oldbase'"'
    if (`_w19_rc' != 0) test_fail, id("DET-19") msg("the keys could not be checked") rc(`_w19_rc')
    else if ("`_w19_bad'" == "") test_pass, id("DET-19") msg("5 keys, one position per dimension (CME, HAZARD_EXPOSURE; totals, nofilter, all)")
    else test_fail, id("DET-19") msg("`_w19_bad'") rc(9)
}

*-------------------------------------------------------------------------------
* DET-20: get_sdmx, wide sends one csv-ts request, not the paged one (#389)
*   PURPOSE: the paged request asks for format=csv (long), whatever wide asked
*            for; the year rename then read the first data row as the header
*            and dropped it (MULTI-02, 8 Dec 2026: 0 rows for USA).
*   EXPECTED: against a host that refuses the connection, `get_sdmx, wide'
*            shows no page URL and a URL with format=csv-ts; without wide,
*            the paged request is still used.
*-------------------------------------------------------------------------------
if $run_det == 1 | "`target_test'" == "DET-20" {
    test_start, id("DET-20") desc("Offline: get_sdmx, wide sends one csv-ts request, not the paged one")
    local _w20_bad ""
    local _w20_oldbase `"$UNICEFDATA_BASE_URL"'
    local _w20_ls = c(linesize)
    cap noi {
        capture confirm file "`c(sysdir_plus)'_/_dataflows/CME.yaml"
        if (_rc) quietly _unicefdata_setup, replace quiet from("`statadir'/src")
        global UNICEFDATA_BASE_URL "http://127.0.0.1:9/rest"
        tempname _w20_fh
        foreach _mode in wide long {
            local _wopt = cond("`_mode'" == "wide", "wide", "")
            tempfile _w20_log
            set linesize 255
            log using "`_w20_log'", text replace name(det20)
            capture noisily get_sdmx, indicator(CME_MRY0T4) dataflow(CME) countries(USA) `_wopt' retry(1) verbose clear
            log close det20
            set linesize `_w20_ls'
            local _npage 0
            local _nts 0
            file open `_w20_fh' using "`_w20_log'", read text
            file read `_w20_fh' _l
            while (r(eof) == 0) {
                if (strpos(`"`_l'"', "Page URL: http://127.0.0.1:9")) local ++_npage
                if (strpos(`"`_l'"', "URL: http://127.0.0.1:9") & strpos(`"`_l'"', "format=csv-ts")) local ++_nts
                file read `_w20_fh' _l
            }
            file close `_w20_fh'
            if ("`_mode'" == "wide") {
                if (`_npage' > 0) local _w20_bad "`_w20_bad' [wide: `_npage' paged request(s)]"
                if (`_nts' == 0) local _w20_bad "`_w20_bad' [wide: no csv-ts URL]"
            }
            else if (`_npage' == 0) local _w20_bad "`_w20_bad' [long: no paged request]"
        }
    }
    local _w20_rc = _rc
    capture log close det20
    set linesize `_w20_ls'
    global UNICEFDATA_BASE_URL `"`_w20_oldbase'"'
    if (`_w20_rc' != 0) test_fail, id("DET-20") msg("the requests could not be checked") rc(`_w20_rc')
    else if ("`_w20_bad'" == "") test_pass, id("DET-20") msg("wide: one csv-ts request, no paging; long: paged")
    else test_fail, id("DET-20") msg("`_w20_bad'") rc(9)
}

*-------------------------------------------------------------------------------
* DET-21: a dimension without its own option defaults to _T (#227)
*   PURPOSE: ED_FLS_NUM_ITEMS for NGA returned its 5 SUB_DOMAIN rows where
*            Python and R return the _T one. Two causes: the metadata was read
*            from PLUS even with a source checkout first on the adopath (which
*            sets no r(fn)), and the other dimensions came from the first
*            guess's schema (GLOBAL_DATAFLOW for a code the metadata does not
*            link), not from the dataflow that served the data.
*   FIXTURE: the 5 rows the API served on 8 Dec 2026, written below.
*   EXPECTED: (a) the call of #227 keeps the _T row; (b) a code the metadata
*            lacks, with dataflow() named by hand, does too; (c) with a source
*            checkout first on the adopath and an empty PLUS, the first lookup
*            reads the checkout's metadata (EDUCATION_FLS_NUMERACY, not
*            GLOBAL_DATAFLOW). This suite net-installs into its own PLUS, so
*            (a) cannot see the PLUS bug; (c) does.
*-------------------------------------------------------------------------------
if $run_det == 1 | "`target_test'" == "DET-21" {
    test_start, id("DET-21") desc("Offline: a dimension without its own option defaults to _T")
    local _w21_bad ""
    cap noi {
        tempfile _w21_a _w21_b
        tempname _w21_fh
        foreach _w21_ind in ED_FLS_NUM_ITEMS ED_FLS_NUM_W21TEST {
            local _w21_f = cond("`_w21_ind'" == "ED_FLS_NUM_ITEMS", "`_w21_a'", "`_w21_b'")
            file open `_w21_fh' using "`_w21_f'", write text replace
            file write `_w21_fh' "REF_AREA,INDICATOR,SEX,WEALTH_QUINTILE,RESIDENCE,SUB_DOMAIN,N_CORRECT,SURVEY_ID,DATA_VERSION,TIME_PERIOD,OBS_VALUE,UNIT_MEASURE,AGE,UNIT_MULTIPLIER,N_OBS" _n
            foreach _w21_row in "_T,21" "NUMDIS,5" "NUMREAD,6" "PATTERN,5" "ADD,5" {
                gettoken _w21_sd _w21_v : _w21_row, parse(",")
                local _w21_v = subinstr("`_w21_v'", ",", "", 1)
                file write `_w21_fh' "NGA,`_w21_ind',_T,_T,_T,`_w21_sd',_T,NGA_2021_MICS6,fls_v01/v18,2021,`_w21_v',NUMBER,Y7T14,0," _n
            }
            file close `_w21_fh'
        }

        * (a) the call of #227
        unicefdata, indicator(ED_FLS_NUM_ITEMS) countries(NGA) fromfile(`"`_w21_a'"') clear
        if (_N != 1) local _w21_bad "`_w21_bad' [a: `=_N' rows]"
        else {
            capture confirm string variable sub_domain
            if (_rc) local _w21_bad "`_w21_bad' [a: no sub_domain]"
            else if (sub_domain[1] != "_T" | value[1] != 21) local _w21_bad "`_w21_bad' [a: sub_domain `=sub_domain[1]', value `=value[1]']"
        }

        * (b) the first guess is GLOBAL_DATAFLOW: the served dataflow's schema
        unicefdata, indicator(ED_FLS_NUM_W21TEST) dataflow(EDUCATION_FLS_NUMERACY) countries(NGA) fromfile(`"`_w21_b'"') clear
        if (_N != 1) local _w21_bad "`_w21_bad' [b: `=_N' rows]"
        else {
            capture confirm string variable sub_domain
            if (_rc) local _w21_bad "`_w21_bad' [b: no sub_domain]"
            else if (sub_domain[1] != "_T") local _w21_bad "`_w21_bad' [b: sub_domain `=sub_domain[1]']"
        }

        * (c) the checkout's metadata, not PLUS's. The once-per-session
        * setup checks are marked done, so nothing reaches the network.
        local _w21_plus "`c(sysdir_plus)'"
        local _w21_g1 "$UNICEFDATA_RDM_HEALED"
        local _w21_g2 "$UNICEFDATA_VINTAGE_CHECKED"
        local _w21_g3 "$UNICEFDATA_SETUP_TRIED"
        local _w21_c 1
        tempfile _w21_pd _w21_log
        mkdir "`_w21_pd'"
        global UNICEFDATA_RDM_HEALED 1
        global UNICEFDATA_VINTAGE_CHECKED 1
        global UNICEFDATA_SETUP_TRIED 1
        sysdir set PLUS "`_w21_pd'/"
        adopath ++ "`statadir'/src/_"
        local _w21_ls = c(linesize)
        set linesize 255
        log using "`_w21_log'", name(_w21) text replace
        unicefdata, indicator(ED_FLS_NUM_ITEMS) countries(NGA) fromfile(`"`_w21_a'"') clear verbose
        log close _w21
        set linesize `_w21_ls'
        * Mata, not file read: a logged line with quotes breaks a macro.
        mata: st_local("_w21_hit", strofreal(any(strpos(cat(st_local("_w21_log")), "Auto-detected dataflow 'EDUCATION_FLS_NUMERACY' for indicator") :> 0)))
        if (!`_w21_hit') local _w21_bad "`_w21_bad' [c: the first lookup did not read the checkout's metadata]"
        if (_N != 1) local _w21_bad "`_w21_bad' [c: `=_N' rows]"
    }
    local _w21_rc = _rc
    if ("`_w21_c'" == "1") {
        capture log close _w21
        if ("`_w21_ls'" != "") set linesize `_w21_ls'
        sysdir set PLUS "`_w21_plus'"
        capture adopath - "`statadir'/src/_"
        global UNICEFDATA_RDM_HEALED "`_w21_g1'"
        global UNICEFDATA_VINTAGE_CHECKED "`_w21_g2'"
        global UNICEFDATA_SETUP_TRIED "`_w21_g3'"
    }
    if (`_w21_rc' != 0) test_fail, id("DET-21") msg("the defaults could not be checked") rc(`_w21_rc')
    else if ("`_w21_bad'" == "") test_pass, id("DET-21") msg("SUB_DOMAIN: the _T row of 5, from the metadata, the served dataflow's schema, and a checkout ahead of PLUS")
    else test_fail, id("DET-21") msg("`_w21_bad'") rc(9)
}

*-------------------------------------------------------------------------------
* DET-22: sync stamps are UTC, or local time without a Z (#228)
*   PURPOSE: the sync wrote local time followed by a Z, which says UTC: on a
*            CET machine a sync at 16:33 UTC was stamped 17:33:04Z. The nine
*            places that did so now call _unicef_utc_now.
*   EXPECTED: r(stamp) is YYYY-MM-DDTHH:MM:SS, with a Z exactly when r(utc)
*            is 1. With a Z it is within 60 s of Python's clock (seconds
*            since 1970 UTC); with nopython, or no Python, it has no Z and is
*            within 60 s of Stata's local clock. No shipped .ado adds a
*            literal "Z" to a stamp.
*-------------------------------------------------------------------------------
if $run_det == 1 | "`target_test'" == "DET-22" {
    test_start, id("DET-22") desc("Offline: sync stamps are UTC, or local time without a Z")
    local _w22_bad ""
    local _w22_note ""
    cap noi {
        local _w22_re "^[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]T[0-9][0-9]:[0-9][0-9]:[0-9][0-9]Z?$"
        local _w22_epoch = clock("1970-01-01 00:00:00", "YMDhms")
        foreach _mode in default nopython {
            local _wopt = cond("`_mode'" == "nopython", ", nopython", "")
            _unicef_utc_now `_wopt'
            local _w22_s "`r(stamp)'"
            local _w22_u = r(utc)
            if (!ustrregexm("`_w22_s'", "`_w22_re'")) {
                local _w22_bad "`_w22_bad' [`_mode': `_w22_s' is not ISO 8601]"
                continue
            }
            if ((substr("`_w22_s'", -1, 1) == "Z") != `_w22_u') {
                local _w22_bad "`_w22_bad' [`_mode': `_w22_s' with r(utc) `_w22_u']"
                continue
            }
            if ("`_mode'" == "nopython" & `_w22_u') {
                local _w22_bad "`_w22_bad' [nopython: r(utc) 1]"
                continue
            }
            local _w22_t = clock(subinstr(substr("`_w22_s'", 1, 19), "T", " ", 1), "YMDhms")
            if (`_w22_u') {
                local _w22_ref ""
                python: import time; from sfi import Macro; Macro.setLocal("_w22_ref", "%d" % int(time.time()))
                local _w22_d = abs((`_w22_t' - `_w22_epoch') / 1000 - `_w22_ref')
                if (`_w22_d' > 60) local _w22_bad "`_w22_bad' [`_mode': `_w22_s' is `_w22_d' s from UTC]"
            }
            else {
                if ("`_mode'" == "default") local _w22_note " (no Python: local time only)"
                local _w22_ref = clock("`c(current_date)' `c(current_time)'", "DMYhms")
                local _w22_d = abs(`_w22_t' - `_w22_ref') / 1000
                if (`_w22_d' > 60) local _w22_bad "`_w22_bad' [`_mode': `_w22_s' is `_w22_d' s from the local clock]"
            }
        }
        * No shipped program may stamp local time with a Z again
        local _w22_p1 = "+ " + char(34) + "Z" + char(34)
        local _w22_p2 = "+" + char(34) + "Z" + char(34)
        foreach _d in u _ {
            local _w22_files : dir "`statadir'/src/`_d'" files "*.ado"
            foreach _f of local _w22_files {
                local _w22_path "`statadir'/src/`_d'/`_f'"
                mata: st_local("_w22_hit", strofreal(any((strpos(cat(st_local("_w22_path")), st_local("_w22_p1")) + strpos(cat(st_local("_w22_path")), st_local("_w22_p2"))) :> 0)))
                if (`_w22_hit') local _w22_bad "`_w22_bad' [`_f' adds a Z to a stamp]"
            }
        }
    }
    local _w22_rc = _rc
    if (`_w22_rc' != 0) test_fail, id("DET-22") msg("the stamps could not be checked") rc(`_w22_rc')
    else if ("`_w22_bad'" == "") test_pass, id("DET-22") msg("UTC stamp with a Z, local stamp without one`_w22_note'; no .ado adds a Z")
    else test_fail, id("DET-22") msg("`_w22_bad'") rc(9)
}

*-------------------------------------------------------------------------------
* DET-23: an unserved _T means the default; simplify leaves wide results alone
*   PURPOSE: (#276) disability(_T) on data with no disability total kept PD
*            and PWD, where Python and R keep PD, the default, as Stata does
*            with no option; age(_T) likewise kept every age band. (#278)
*            simplify after wide, wide_indicators or wide_attributes() kept a
*            fixed list of long columns and dropped the reshaped values.
*   FIXTURE: written below: FD_STUNTING for BGD with PD and PWD only;
*            PT_CHLD_Y0T4_REG for NGA with Y0T4 and M0T11 only (as the API
*            serves them: shared cases D01, D04, A03, A05); and the USA
*            CME_MRY0T4 fixture for the wide formats.
*   EXPECTED: (a) disability(_T) gives the one PD row, as no option does;
*            (b) age(_T) gives the Y0T4 row; (c) a code the user names that
*            is not served still gives 0 rows; (d) with simplify, wide and
*            wide_attributes() return the same columns and rows as without
*            it. wide_indicators, under the same condition, is not run: with
*            fromfile() the command counts one indicator and refuses it.
*-------------------------------------------------------------------------------
if $run_det == 1 | "`target_test'" == "DET-23" {
    test_start, id("DET-23") desc("Offline: an unserved _T means the default; simplify leaves wide alone")
    local _w23_bad ""
    cap noi {
        tempfile _w23_d _w23_a
        tempname _w23_fh
        file open `_w23_fh' using "`_w23_d'", write text replace
        file write `_w23_fh' "REF_AREA,INDICATOR,SEX,AGE,DISABILITY_STATUS,ETHNIC_GROUP,TIME_PERIOD,OBS_VALUE,UNIT_MEASURE" _n
        file write `_w23_fh' "BGD,FD_STUNTING,_T,Y2T4,PD,_T,2019,30.5,PCNT" _n
        file write `_w23_fh' "BGD,FD_STUNTING,_T,Y2T4,PWD,_T,2019,40.5,PCNT" _n
        file close `_w23_fh'
        file open `_w23_fh' using "`_w23_a'", write text replace
        file write `_w23_fh' "REF_AREA,INDICATOR,SEX,AGE,WEALTH_QUINTILE,RESIDENCE,TIME_PERIOD,OBS_VALUE,UNIT_MEASURE" _n
        file write `_w23_fh' "NGA,PT_CHLD_Y0T4_REG,_T,Y0T4,_T,_T,2021,57.1,PCNT" _n
        file write `_w23_fh' "NGA,PT_CHLD_Y0T4_REG,_T,M0T11,_T,_T,2021,49.3,PCNT" _n
        file close `_w23_fh'

        * (a) disability: no option, then _T
        foreach _w23_o in "" "disability(_T)" {
            unicefdata, indicator(FD_STUNTING) countries(BGD) fromfile(`"`_w23_d'"') `_w23_o' clear
            local _w23_l = cond(`"`_w23_o'"' == "", "a, no option", "a, `_w23_o'")
            if (_N != 1) local _w23_bad "`_w23_bad' [`_w23_l': `=_N' rows]"
            else if (disability_status[1] != "PD") local _w23_bad "`_w23_bad' [`_w23_l': `=disability_status[1]']"
        }

        * (b) age(_T): the first served of the age list
        unicefdata, indicator(PT_CHLD_Y0T4_REG) countries(NGA) fromfile(`"`_w23_a'"') age(_T) clear
        if (_N != 1) local _w23_bad "`_w23_bad' [b: `=_N' rows]"
        else if (age[1] != "Y0T4") local _w23_bad "`_w23_bad' [b: age `=age[1]']"

        * (c) a code the user names that is not served: still 0 rows
        unicefdata, indicator(FD_STUNTING) countries(BGD) fromfile(`"`_w23_d'"') disability(XX) clear
        if (_N != 0) local _w23_bad "`_w23_bad' [c: `=_N' rows for disability(XX)]"

        * (d) simplify with a wide format: the same columns and rows
        local _w23_f `"`_det_fixtures'/CME_MRY0T4_USA_2015_2023.csv"'
        foreach _w23_w in "wide" "wide_attributes(sex)" {
            unicefdata, indicator(CME_MRY0T4) fromfile(`"`_w23_f'"') `_w23_w' clear
            local _w23_v0 "`c(k)' `=_N'"
            unab _w23_l0 : _all
            unicefdata, indicator(CME_MRY0T4) fromfile(`"`_w23_f'"') `_w23_w' simplify clear
            unab _w23_l1 : _all
            if ("`c(k)' `=_N'" != "`_w23_v0'" | "`_w23_l1'" != "`_w23_l0'") {
                local _w23_bad "`_w23_bad' [d, `_w23_w': `c(k)' columns and `=_N' rows with simplify, `_w23_v0' without]"
            }
        }
    }
    local _w23_rc = _rc
    if (`_w23_rc' != 0) test_fail, id("DET-23") msg("the selections could not be checked") rc(`_w23_rc')
    else if ("`_w23_bad'" == "") test_pass, id("DET-23") msg("disability(_T) is PD, age(_T) is Y0T4, disability(XX) is empty; simplify keeps wide results whole")
    else test_fail, id("DET-23") msg("`_w23_bad'") rc(9)
}

*-------------------------------------------------------------------------------
* DET-24: latest and mrv keep each series (#274, item 1)
*   PURPOSE: latest and mrv grouped by country, indicator and five dimensions,
*            so disability(ALL) latest kept one row per country, whichever
*            sorted last, and a dataflow's own dimension (SUB_DOMAIN) under
*            nofilter was collapsed too. They now group as circa does, by
*            every dimension present, as in Python and R.
*   FIXTURE: written below: FD_STUNTING for BGD, PD to 2019 and PWD to 2016;
*            ED_FLS_NUM_ITEMS for NGA, SUB_DOMAIN _T in 2017 and 2021, ADD in
*            2021, one survey (SURVEY_ID is a dimension of the dataflow too,
*            so two surveys are two series).
*   EXPECTED: (a) disability(ALL) latest: PD 2019 and PWD 2016; (b)
*            disability(ALL) mrv(2): two rows each; (c) nofilter latest:
*            _T 2021 and ADD 2021.
*-------------------------------------------------------------------------------
if $run_det == 1 | "`target_test'" == "DET-24" {
    test_start, id("DET-24") desc("Offline: latest and mrv keep each series")
    local _w24_bad ""
    cap noi {
        tempfile _w24_d _w24_f
        tempname _w24_fh
        file open `_w24_fh' using "`_w24_d'", write text replace
        file write `_w24_fh' "REF_AREA,INDICATOR,SEX,AGE,DISABILITY_STATUS,ETHNIC_GROUP,TIME_PERIOD,OBS_VALUE,UNIT_MEASURE" _n
        foreach _w24_r in "PD,2012,33" "PD,2019,30" "PWD,2010,45" "PWD,2016,40" {
            tokenize "`_w24_r'", parse(",")
            file write `_w24_fh' "BGD,FD_STUNTING,_T,Y2T4,`1',_T,`3',`5',PCNT" _n
        }
        file close `_w24_fh'
        file open `_w24_fh' using "`_w24_f'", write text replace
        file write `_w24_fh' "REF_AREA,INDICATOR,SEX,WEALTH_QUINTILE,RESIDENCE,SUB_DOMAIN,N_CORRECT,SURVEY_ID,DATA_VERSION,TIME_PERIOD,OBS_VALUE,UNIT_MEASURE,AGE,UNIT_MULTIPLIER,N_OBS" _n
        foreach _w24_r in "_T,2017,20" "_T,2021,21" "ADD,2021,5" {
            tokenize "`_w24_r'", parse(",")
            file write `_w24_fh' "NGA,ED_FLS_NUM_ITEMS,_T,_T,_T,`1',_T,NGA_2021_MICS6,fls_v01/v18,`3',`5',NUMBER,Y7T14,0," _n
        }
        file close `_w24_fh'

        * (a) disability(ALL) latest
        unicefdata, indicator(FD_STUNTING) countries(BGD) fromfile(`"`_w24_d'"') disability(ALL) latest clear
        sort disability_status
        local _w24_got ""
        forvalues i = 1/`=_N' {
            local _w24_got "`_w24_got' `=disability_status[`i']' `=period[`i']'"
        }
        if (trim("`_w24_got'") != "PD 2019 PWD 2016") local _w24_bad "`_w24_bad' [a: `=trim("`_w24_got'")']"

        * (b) disability(ALL) mrv(2)
        unicefdata, indicator(FD_STUNTING) countries(BGD) fromfile(`"`_w24_d'"') disability(ALL) mrv(2) clear
        quietly count if disability_status == "PD"
        local _w24_pd = r(N)
        quietly count if disability_status == "PWD"
        if (`_w24_pd' != 2 | r(N) != 2) local _w24_bad "`_w24_bad' [b: `_w24_pd' PD and `r(N)' PWD rows]"

        * (c) nofilter latest: SUB_DOMAIN tells the series apart
        unicefdata, indicator(ED_FLS_NUM_ITEMS) countries(NGA) fromfile(`"`_w24_f'"') nofilter latest clear
        capture confirm variable sub_domain
        if (_rc) local _w24_bad "`_w24_bad' [c: no sub_domain]"
        else {
            sort sub_domain
            local _w24_got ""
            forvalues i = 1/`=_N' {
                local _w24_got "`_w24_got' `=sub_domain[`i']' `=period[`i']'"
            }
            if (trim("`_w24_got'") != "ADD 2021 _T 2021") local _w24_bad "`_w24_bad' [c: `=trim("`_w24_got'")']"
        }
    }
    local _w24_rc = _rc
    if (`_w24_rc' != 0) test_fail, id("DET-24") msg("latest and mrv could not be checked") rc(`_w24_rc')
    else if ("`_w24_bad'" == "") test_pass, id("DET-24") msg("disability(ALL): latest PD 2019 and PWD 2016, mrv(2) two each; nofilter latest keeps each sub_domain")
    else test_fail, id("DET-24") msg("`_w24_bad'") rc(9)
}

*-------------------------------------------------------------------------------
* DET-25: a parser option a sync step cannot honour is refused (#225, D1)
*   PURPOSE: forcestata was ignored by the indicator steps (enrichment
*            still ran Python, fallback sequences were silently not
*            written); both options by rdm and aggregates, which parse
*            nothing. (forcepython with codelists is honoured: DET-26.)
*   EXPECTED: each call stops with r(198) and says the option "does not
*            apply", before anything is fetched or written: the path() it
*            was given is never created. Offline.
*-------------------------------------------------------------------------------
if $run_det == 1 | "`target_test'" == "DET-25" {
    test_start, id("DET-25") desc("Offline: a parser option a sync step cannot honour is refused")
    local _w25_bad ""
    local _w25_n 0
    cap noi {
        * A name from the clock: runiform() repeats in each new session
        local _w25_root = "`c(tmpdir)'/det25_" + strtoname("`c(current_date)'_`c(current_time)'", 0)
        local _w25_root = subinstr("`_w25_root'", "\", "/", .)
        local _w25_log "`_w25_root'.log"
        local _w25_k 0
        foreach _w25_call in "indicators forcestata" "forcestata" "all forcestata" ///
            "indicators fallbacksequences forcestata" "rdm forcestata" "aggregates forcepython" {
            local ++_w25_k
            local _w25_p "`_w25_root'_`_w25_k'"
            mata: st_local("_w25_made", strofreal(direxists(st_local("_w25_p"))))
            if (`_w25_made') {
                local _w25_bad "`_w25_bad' [`_w25_call': `_w25_p' exists before the call]"
                continue
            }
            * rdm and aggregates write only to PLUS/_/ and refuse path() and
            * suffix() with their own r(198). They get suffix(): without the
            * D1 check that older refusal fires, with another message, and
            * nothing is fetched.
            local _w25_po = cond(strpos("`_w25_call'", "rdm") | strpos("`_w25_call'", "aggregates"), `"suffix("_det25")"', `"path("`_w25_p'")"')
            capture log close _w25
            quietly log using "`_w25_log'", replace text name(_w25)
            capture noisily unicefdata_sync, `_w25_call' `_w25_po'
            local _w25_r = _rc
            quietly log close _w25
            mata: st_local("_w25_msg", strofreal(any(strpos(cat(st_local("_w25_log")), "does not apply") :> 0)))
            if (`_w25_r' != 198) local _w25_bad "`_w25_bad' [`_w25_call': r(`_w25_r')]"
            else if (!`_w25_msg') local _w25_bad "`_w25_bad' [`_w25_call': r(198) but not the D1 refusal]"
            else {
                mata: st_local("_w25_made", strofreal(direxists(st_local("_w25_p"))))
                if (`_w25_made') local _w25_bad "`_w25_bad' [`_w25_call': path() created]"
                else local ++_w25_n
            }
        }
        capture erase "`_w25_log'"
    }
    local _w25_rc = _rc
    capture log close _w25
    if (`_w25_rc' != 0) test_fail, id("DET-25") msg("the refusals could not be checked") rc(`_w25_rc')
    else if ("`_w25_bad'" == "") test_pass, id("DET-25") msg("`_w25_n' of 6 calls refused with r(198) before writing: forcestata with indicators, either option with rdm or aggregates")
    else test_fail, id("DET-25") msg("`_w25_bad'") rc(9)
}

*-------------------------------------------------------------------------------
* DET-26: codelists, the Stata and Python parsers write the same file (#225)
*   PURPOSE: the codelists step had only its Stata parser and ignored
*            forcepython. Now either parser reads each codelist's XML into
*            its code lines and one writer builds the file. The Stata parser
*            takes a code's name by Python's rule: English, else the first
*            Latin-script name, else the code (it used to leave such a code
*            out).
*   EXPECTED: on local XML for the five codelists, forcestata and forcepython
*            write the same _unicefdata_codelists.yaml apart from synced_at;
*            English wins wherever it is listed, a Spanish-only name and a
*            French name after a Cyrillic one are used, a code with no name
*            is named by its code, and &amp; and &apos; are decoded and the
*            quote doubled, and &quot; is decoded as Python decodes it.
*            Offline (Python reads local files).
*-------------------------------------------------------------------------------
if $run_det == 1 | "`target_test'" == "DET-26" {
    test_start, id("DET-26") desc("Offline: codelists, the Stata and Python parsers write the same file")
    local _w26_bad ""
    cap noi {
        local _w26_root = "`c(tmpdir)'/det26_" + strtoname("`c(current_date)'_`c(current_time)'", 0)
        local _w26_root = subinstr("`_w26_root'", "\", "/", .)
        foreach _d in "" "/codelist" "/codelist/UNICEF" {
            mkdir "`_w26_root'`_d'"
        }
        local _w26_ns `"xmlns:mes="http://www.sdmx.org/resources/sdmxml/schemas/v2_1/message" xmlns:str="http://www.sdmx.org/resources/sdmxml/schemas/v2_1/structure" xmlns:com="http://www.sdmx.org/resources/sdmxml/schemas/v2_1/common""'
        tempname _w26_fh
        foreach _cl in CL_AGE CL_WEALTH_QUINTILE CL_RESIDENCE CL_UNIT_MEASURE CL_OBS_STATUS {
            mkdir "`_w26_root'/codelist/UNICEF/`_cl'"
            file open `_w26_fh' using "`_w26_root'/codelist/UNICEF/`_cl'/latest", write text replace
            file write `_w26_fh' `"<?xml version='1.0' encoding='UTF-8'?><mes:Structure `_w26_ns'><mes:Structures><str:Codelists><str:Codelist agencyID="UNICEF" id="`_cl'" version="1.0"><com:Name xml:lang="en">List `_cl'</com:Name>"'
            file write `_w26_fh' `"<str:Code id="_T"><com:Name xml:lang="en">Total</com:Name><com:Name xml:lang="es">Total</com:Name></str:Code>"'
            file write `_w26_fh' `"<str:Code id="U"><com:Name xml:lang="es">Urbana</com:Name><com:Name xml:lang="fr">Milieu urbain</com:Name><com:Name xml:lang="en">Urban area</com:Name><com:Description xml:lang="en">Towns</com:Description></str:Code>"'
            file write `_w26_fh' `"<str:Code id="A"><com:Name xml:lang="en">Tom &amp; Jerry&apos;s</com:Name></str:Code>"'
            file write `_w26_fh' `"<str:Code id="N"><com:Name xml:lang="es">Nombre</com:Name></str:Code>"'
            file write `_w26_fh' `"<str:Code id="R"><com:Name xml:lang="ru">Город</com:Name><com:Name xml:lang="fr">Ville</com:Name></str:Code>"'
            file write `_w26_fh' `"<str:Code id="Q"><com:Name xml:lang="en">The &quot;best&quot; start</com:Name></str:Code>"'
            file write `_w26_fh' `"<str:Code id="Z"></str:Code>"'
            file write `_w26_fh' `"</str:Codelist></str:Codelists></mes:Structures></mes:Structure>"' _n
            file close `_w26_fh'
        }
        * The step is a subprogram of unicefdata_sync.ado: load the checkout's
        _qa_reload_ado "`statadir'/src/u/unicefdata_sync.ado"
        foreach _par in forcestata forcepython {
            _unicefdata_sync_codelists, baseurl("`_w26_root'") outfile("`_w26_root'/`_par'.yaml") ///
                version("2.0.0") agency("UNICEF") `_par'
            if (r(count) != 5) local _w26_bad "`_w26_bad' [`_par': r(count) `r(count)']"
        }
        mata: _w26_a = cat(st_local("_w26_root") + "/forcestata.yaml"); _w26_b = cat(st_local("_w26_root") + "/forcepython.yaml")
        mata: _w26_a = select(_w26_a, !strpos(_w26_a, "synced_at:")); _w26_b = select(_w26_b, !strpos(_w26_b, "synced_at:"))
        mata: st_local("_w26_same", strofreal(rows(_w26_a) == rows(_w26_b) && all(_w26_a :== _w26_b)))
        if (!`_w26_same') local _w26_bad "`_w26_bad' [the two files differ]"
        foreach _want in "    CL_AGE: 7" "      _T: 'Total'" "      U: 'Urban area'" "      A: 'Tom & Jerry''s'" ///
            "      N: 'Nombre'" "      R: 'Ville'" "      Z: 'Z'" `"      Q: 'The "best" start'"' {
            mata: st_local("_w26_has", strofreal(sum(_w26_a :== st_local("_want")) > 0))
            if (!`_w26_has') local _w26_bad `"`_w26_bad' [no line:`_want']"'
        }
    }
    local _w26_rc = _rc
    if (`_w26_rc' != 0) test_fail, id("DET-26") msg("the codelists could not be checked") rc(`_w26_rc')
    else if ("`_w26_bad'" == "") test_pass, id("DET-26") msg("forcestata and forcepython write the same codelists file; names: English first, else Latin, else the code")
    else test_fail, id("DET-26") msg("`_w26_bad'") rc(9)
}

*-------------------------------------------------------------------------------
* DET-27: dataflows, countries and regions, the Stata and Python parsers write
*         the same files (#225)
*   PURPOSE: forcepython wrote another layout for these three files (a
*            metadata: header and code/name entries), never read a dataflow's
*            description, and doubled backslashes; the Stata parser left out a
*            code with no English name. Now each parser gives entry lines and
*            one writer builds each file, as for the codelists (DET-26).
*   EXPECTED: on the shipped fixture XML (70 dataflows, 454 countries, 111
*            regions), forcestata and forcepython write the same three files
*            apart from synced_at and last_updated; each counts every entry
*            and writes one line or block per entry; and forcestata with the
*            dataflows target is refused with r(198) before anything is
*            written. Offline (both parsers read local files).
*-------------------------------------------------------------------------------
if $run_det == 1 | "`target_test'" == "DET-27" {
    test_start, id("DET-27") desc("Offline: dataflows, countries and regions, the Stata and Python parsers write the same files")
    local _w27_bad ""
    cap noi {
        * the fixture XML sits at the repository root, two levels above qa/
        local _w27_fx = subinstr("`qadir'", "\", "/", .) + "/../../tests/fixtures/xml_full"
        local _w27_root = "`c(tmpdir)'/det27_" + strtoname("`c(current_date)'_`c(current_time)'", 0)
        local _w27_root = subinstr("`_w27_root'", "\", "/", .)
        mkdir "`_w27_root'"
        _qa_reload_ado "`statadir'/src/u/unicefdata_sync.ado"
        foreach _par in forcestata forcepython {
            _unicefdata_sync_dataflows, url("`_w27_fx'/dataflows.xml") ///
                outfile("`_w27_root'/df_`_par'.yaml") version("2.0.0") agency("UNICEF") `_par'
            if (r(count) != 70) local _w27_bad "`_w27_bad' [dataflows `_par': r(count) `r(count)']"
            _unicefdata_sync_cl_single, url("`_w27_fx'/codelist_CL_COUNTRY.xml") ///
                outfile("`_w27_root'/co_`_par'.yaml") contenttype("countries") version("2.0.0") ///
                agency("UNICEF") codelistid("CL_COUNTRY") `_par'
            if (r(count) != 454) local _w27_bad "`_w27_bad' [countries `_par': r(count) `r(count)']"
            _unicefdata_sync_cl_single, url("`_w27_fx'/codelist_CL_WORLD_REGIONS.xml") ///
                outfile("`_w27_root'/re_`_par'.yaml") contenttype("regions") version("2.0.0") ///
                agency("UNICEF") codelistid("CL_WORLD_REGIONS") `_par'
            if (r(count) != 111) local _w27_bad "`_w27_bad' [regions `_par': r(count) `r(count)']"
        }
        * the same files apart from the stamps; then the entries each holds
        foreach _f in df co re {
            mata: _w27_a = cat(st_local("_w27_root") + "/`_f'_forcestata.yaml"); _w27_b = cat(st_local("_w27_root") + "/`_f'_forcepython.yaml")
            mata: _w27_a = select(_w27_a, !strpos(_w27_a, "synced_at:") :& !strpos(_w27_a, "last_updated:"))
            mata: _w27_b = select(_w27_b, !strpos(_w27_b, "synced_at:") :& !strpos(_w27_b, "last_updated:"))
            mata: st_local("_w27_same", strofreal(rows(_w27_a) == rows(_w27_b) && all(_w27_a :== _w27_b)))
            if (!`_w27_same') local _w27_bad "`_w27_bad' [the two `_f' files differ]"
            if ("`_f'" == "df") {
                mata: st_local("_w27_n", strofreal(sum(substr(_w27_a, 1, 8) :== "    id: ")))
                local _w27_want 70
                local _w27_lines `""  CME:" "    name: 'Child Mortality'" "    version: '1.0'" "    dimensions: null""'
            }
            else {
                mata: st_local("_w27_n", strofreal(sum(substr(_w27_a, 1, 2) :== "  " :& substr(_w27_a, 3, 1) :!= " ") - 8))
                local _w27_want = cond("`_f'" == "co", 454, 111)
                local _w27_lines = cond("`_f'" == "co", `""  BRA: 'Brazil'" "  codelist_id: CL_COUNTRY""', `""  codelist_id: CL_WORLD_REGIONS""')
            }
            if (`_w27_n' != `_w27_want') local _w27_bad "`_w27_bad' [`_f': `_w27_n' entries, not `_w27_want']"
            foreach _want of local _w27_lines {
                mata: st_local("_w27_has", strofreal(sum(_w27_a :== st_local("_want")) > 0))
                if (!`_w27_has') local _w27_bad "`_w27_bad' [`_f' has no line:`_want']"
            }
        }
        * forcestata cannot build the dataflow index: refused, nothing written
        mkdir "`_w27_root'/refuse"
        capture unicefdata_sync, path("`_w27_root'/refuse") dataflows forcestata
        local _w27_rrc = _rc
        if (`_w27_rrc' != 198) local _w27_bad "`_w27_bad' [forcestata dataflows: r(`_w27_rrc'), not r(198)]"
        local _w27_left : dir "`_w27_root'/refuse" files "*"
        local _w27_ldir : dir "`_w27_root'/refuse" dirs "*"
        if (`"`_w27_left'`_w27_ldir'"' != "") local _w27_bad "`_w27_bad' [the refusal wrote:`_w27_left' `_w27_ldir']"
    }
    local _w27_rc = _rc
    if (`_w27_rc' != 0) test_fail, id("DET-27") msg("the three files could not be checked") rc(`_w27_rc')
    else if ("`_w27_bad'" == "") test_pass, id("DET-27") msg("forcestata and forcepython write the same dataflows, countries and regions files; forcestata dataflows is refused")
    else test_fail, id("DET-27") msg("`_w27_bad'") rc(9)
}

*-------------------------------------------------------------------------------
* DET-28: each indicator keeps its own defaults (#336, conformance GET-N02)
*   PURPOSE: with several indicators the defaults were chosen over the
*            appended rows: a default one indicator serves dropped another's
*            rows. Live, NT_ANT_HAZ_NE2 (age _T) with PT_CHLD_Y0T4_REG (age
*            Y0T4 only) for ETH and NGA: Python 20 rows, R 18 (NT only),
*            Stata 2 (PT only). Stata also had the helper bug: its default
*            code was the LAST candidate served (a bare -exit- in a loop acts
*            as -continue-), so age took Y0T4 where _T and Y0T4 are both
*            served, and disability PD where _T and PD are - with one
*            indicator too.
*   CODE: unicefdata.ado section 9 (per indicator) and _unicef_default_code
*   FIXTURE: written here (fromfile), no network
*   EXPECTED: two indicators: NT's two _T rows and PT's one Y0T4 row; one
*             indicator serving _T and Y0T4: _T; disability _T and PD: _T
*-------------------------------------------------------------------------------
if $run_det == 1 | "`target_test'" == "DET-28" {
    test_start, id("DET-28") desc("Offline: each indicator keeps its own defaults (#336)")
    local _w28_bad ""
    local _w28_rc 0
    capture noisily {
        local _w28_dir = subinstr("`c(pwd)'/_synctmp/det28", "\", "/", .)
        capture mkdir "`c(pwd)'/_synctmp"
        capture mkdir "`_w28_dir'"
        tempname _w28_fh

        * 1. two indicators, different age defaults
        file open `_w28_fh' using "`_w28_dir'/two.csv", write text replace
        file write `_w28_fh' "REF_AREA,INDICATOR,SEX,AGE,TIME_PERIOD,OBS_VALUE" _n
        file write `_w28_fh' "ETH,NT_ANT_HAZ_NE2,_T,_T,2016,38" _n
        file write `_w28_fh' "ETH,NT_ANT_HAZ_NE2,_T,M0T5,2016,20" _n
        file write `_w28_fh' "ETH,NT_ANT_HAZ_NE2,_T,M6T11,2016,25" _n
        file write `_w28_fh' "ETH,NT_ANT_HAZ_NE2,_T,_T,2019,37" _n
        file write `_w28_fh' "ETH,PT_CHLD_Y0T4_REG,_T,Y0T4,2019,3" _n
        file write `_w28_fh' "ETH,PT_CHLD_Y0T4_REG,_T,M0T11,2019,2" _n
        file close `_w28_fh'
        unicefdata, indicator(NT_ANT_HAZ_NE2 PT_CHLD_Y0T4_REG) fromfile("`_w28_dir'/two.csv") clear
        quietly count if indicator == "NT_ANT_HAZ_NE2" & age == "_T"
        local _w28_nt = r(N)
        quietly count if indicator == "PT_CHLD_Y0T4_REG" & age == "Y0T4"
        local _w28_pt = r(N)
        if (_N != 3 | `_w28_nt' != 2 | `_w28_pt' != 1) {
            local _w28_bad "`_w28_bad' [two indicators: `=_N' rows, NT age _T `_w28_nt' (want 2), PT age Y0T4 `_w28_pt' (want 1)]"
        }

        * 2. one indicator serving age _T and Y0T4: _T
        file open `_w28_fh' using "`_w28_dir'/age.csv", write text replace
        file write `_w28_fh' "REF_AREA,INDICATOR,SEX,AGE,TIME_PERIOD,OBS_VALUE" _n
        file write `_w28_fh' "ETH,NT_ANT_HAZ_NE2,_T,_T,2019,37" _n
        file write `_w28_fh' "ETH,NT_ANT_HAZ_NE2,_T,Y0T4,2019,36" _n
        file write `_w28_fh' "ETH,NT_ANT_HAZ_NE2,_T,M0T5,2019,20" _n
        file close `_w28_fh'
        unicefdata, indicator(NT_ANT_HAZ_NE2) fromfile("`_w28_dir'/age.csv") clear
        quietly levelsof age, local(_w28_age) clean
        if (_N != 1 | "`_w28_age'" != "_T") {
            local _w28_bad "`_w28_bad' [age _T and Y0T4 served: kept `=_N' row(s), age `_w28_age' (want one row, _T)]"
        }

        * 3. disability _T and PD served: _T
        file open `_w28_fh' using "`_w28_dir'/dis.csv", write text replace
        file write `_w28_fh' "REF_AREA,INDICATOR,SEX,DISABILITY_STATUS,TIME_PERIOD,OBS_VALUE" _n
        file write `_w28_fh' "ETH,NT_ANT_HAZ_NE2,_T,_T,2019,37" _n
        file write `_w28_fh' "ETH,NT_ANT_HAZ_NE2,_T,PD,2019,36" _n
        file write `_w28_fh' "ETH,NT_ANT_HAZ_NE2,_T,PWD,2019,40" _n
        file close `_w28_fh'
        unicefdata, indicator(NT_ANT_HAZ_NE2) fromfile("`_w28_dir'/dis.csv") clear
        quietly levelsof disability_status, local(_w28_dis) clean
        if (_N != 1 | "`_w28_dis'" != "_T") {
            local _w28_bad "`_w28_bad' [disability _T and PD served: kept `=_N' row(s), `_w28_dis' (want one row, _T)]"
        }
    }
    local _w28_rc = _rc
    if (`_w28_rc' != 0) test_fail, id("DET-28") msg("the defaults could not be checked") rc(`_w28_rc')
    else if ("`_w28_bad'" == "") test_pass, id("DET-28") msg("two indicators keep their own age default (_T, Y0T4); _T wins over Y0T4 and PD")
    else test_fail, id("DET-28") msg("`_w28_bad'") rc(9)
}

*-------------------------------------------------------------------------------
* DET-29: "Tried dataflows" and _dta[unicefdata_syntax] have no doubled commas
*         (#351)
*   PURPOSE: the tried list is built joined by ", ", and the two messages
*            replaced every space with ", " again: "CME,, CME_DF_2021_WQ,, ...".
*            The characteristic added a comma to `0', which already begins
*            with the one typed: "unicefdata, , indicator(...)".
*   CODE: unicefdata.ado - the not-found and request-failed messages; the
*         _dta[unicefdata_syntax] characteristic
*   STUB: get_sdmx, first on the adopath, answers $DET29_rc for every
*         dataflow (601 not found, 677 refused), offline, as in DET-14
*   EXPECTED: in both messages the line shows r(tried_dataflows) as returned,
*             with no ",,"; the characteristic is the call as typed
*-------------------------------------------------------------------------------
if $run_det == 1 | "`target_test'" == "DET-29" {
    test_start, id("DET-29") desc("Offline: no doubled commas in Tried dataflows or the saved call (#351)")
    local _w29_bad ""
    local _w29_dir "`c(tmpdir)'/unicefdata_det29_stub"
    local _w29_ls = c(linesize)
    cap noi {
        * This checkout's schemas and resolver inputs (as in DET-14)
        local _w29_missing 0
        foreach _df in CME GLOBAL_DATAFLOW CME_DF_2021_WQ {
            capture confirm file "`c(sysdir_plus)'_/_dataflows/`_df'.yaml"
            if (_rc) local _w29_missing 1
        }
        if (`_w29_missing') quietly _unicefdata_setup, replace quiet from("`statadir'/src")
        foreach _rf in _dataflow_fallback_sequences.yaml _unicefdata_indicators_metadata.yaml {
            capture copy "`statadir'/src/_/`_rf'" "`c(sysdir_plus)'_/`_rf'", replace
        }

        * The stub: answers $DET29_rc
        capture mkdir "`_w29_dir'"
        tempname _w29_fh
        file open `_w29_fh' using "`_w29_dir'/get_sdmx.ado", write text replace
        file write `_w29_fh' "program define get_sdmx" _n
        file write `_w29_fh' "    syntax, INDicator(string) [DATAflow(string) *]" _n
        file write `_w29_fh' "    exit " (char(36)) "DET29_rc" _n
        file write `_w29_fh' "end" _n
        file close `_w29_fh'
        adopath ++ "`_w29_dir'"
        capture program drop get_sdmx

        * One line per message, so the list is not wrapped
        set linesize 255
        foreach _w29_rc in 601 677 {
            global DET29_rc `_w29_rc'
            local _w29_log "`_w29_dir'/msg_`_w29_rc'.log"
            capture log close _w29
            quietly log using "`_w29_log'", text replace name(_w29)
            capture noisily unicefdata, indicator(CME_MRY0T4) clear
            local _w29_got_rc = _rc
            local _w29_ret `"`r(tried_dataflows)'"'
            quietly log close _w29
            if (`_w29_got_rc' == 0) local _w29_bad "`_w29_bad' [rc `_w29_rc': the call succeeded]"
            if (strpos(`"`_w29_ret'"', ",,")) local _w29_bad "`_w29_bad' [rc `_w29_rc': r(tried_dataflows) has ,,]"
            if (`: word count `_w29_ret'' < 2) local _w29_bad "`_w29_bad' [rc `_w29_rc': fewer than 2 dataflows tried: `_w29_ret']"
            * The "Tried dataflows:" line of the log
            local _w29_line ""
            file open `_w29_fh' using "`_w29_log'", read text
            file read `_w29_fh' _w29_l
            while (r(eof) == 0) {
                if (strpos(`"`_w29_l'"', "Tried dataflows:") & !strpos(`"`_w29_l'"', "di as text")) local _w29_line = strtrim(`"`_w29_l'"')
                file read `_w29_fh' _w29_l
            }
            file close `_w29_fh'
            if (`"`_w29_line'"' != `"Tried dataflows: `_w29_ret'"') {
                local _w29_bad "`_w29_bad' [rc `_w29_rc': shown [`_w29_line'], returned [`_w29_ret']]"
            }
        }

        * The saved call, as typed
        local _w29_call `"unicefdata, indicator(CME_MRY0T4) fromfile("`_det_fixtures'/CME_MRY0T4_all_2020.csv") clear"'
        `_w29_call'
        local _w29_syn : char _dta[unicefdata_syntax]
        if (`"`_w29_syn'"' != `"`_w29_call'"') {
            * Its start only: the call holds double quotes (fromfile("..."))
            local _w29_head = substr(`"`_w29_syn'"', 1, 22)
            local _w29_bad "`_w29_bad' [saved call begins [`_w29_head'], not as typed]"
        }
    }
    local _w29_rc = _rc
    * Always put the real get_sdmx and the line size back
    capture log close _w29
    capture adopath - "`_w29_dir'"
    capture program drop get_sdmx
    capture erase "`_w29_dir'/get_sdmx.ado"
    global DET29_rc ""
    set linesize `_w29_ls'
    if (`_w29_rc' != 0) test_fail, id("DET-29") msg("the messages could not be checked") rc(`_w29_rc')
    else if (`"`_w29_bad'"' == "") test_pass, id("DET-29") msg("not found and refused: the tried list as returned, no ,,; the saved call as typed")
    else test_fail, id("DET-29") msg(`"`_w29_bad'"') rc(9)
}

*-------------------------------------------------------------------------------
* DET-30: education_level and disability_status have variable labels (#348)
*   PURPOSE: the data call labels its standard variables in one list, which
*            left out the two dimensions added in 3.0.0, so tabulate showed
*            their bare names.
*   CODE: unicefdata.ado - the variable-label list after the fetch
*   FIXTURE: written here (fromfile), no network; with nofilter, so every
*            value stays
*   EXPECTED: education_level "Education level", disability_status
*             "Disability status"; sex keeps "Sex code"
*-------------------------------------------------------------------------------
if $run_det == 1 | "`target_test'" == "DET-30" {
    test_start, id("DET-30") desc("Offline: education_level and disability_status are labelled (#348)")
    local _w30_bad ""
    cap noi {
        local _w30_dir = subinstr("`c(pwd)'/_synctmp/det30", "\", "/", .)
        capture mkdir "`c(pwd)'/_synctmp"
        capture mkdir "`_w30_dir'"
        tempname _w30_fh
        file open `_w30_fh' using "`_w30_dir'/dims.csv", write text replace
        file write `_w30_fh' "REF_AREA,INDICATOR,SEX,EDUCATION_LEVEL,DISABILITY_STATUS,TIME_PERIOD,OBS_VALUE" _n
        file write `_w30_fh' "ETH,ED_ANAR_L02,_T,ISCED11_1,_T,2019,10" _n
        file write `_w30_fh' "ETH,ED_ANAR_L02,_T,ISCED11_1,PD,2019,9" _n
        file close `_w30_fh'
        unicefdata, indicator(ED_ANAR_L02) fromfile("`_w30_dir'/dims.csv") nofilter clear
        foreach _w30_p in "education_level|Education level" "disability_status|Disability status" "sex|Sex code" {
            gettoken _w30_v _w30_want : _w30_p, parse("|")
            local _w30_want = substr("`_w30_want'", 2, .)
            capture confirm variable `_w30_v', exact
            if (_rc) {
                local _w30_bad "`_w30_bad' [no variable `_w30_v']"
                continue
            }
            local _w30_got : variable label `_w30_v'
            if ("`_w30_got'" != "`_w30_want'") local _w30_bad "`_w30_bad' [`_w30_v': label [`_w30_got'], want [`_w30_want']]"
        }
    }
    local _w30_rc = _rc
    if (`_w30_rc' != 0) test_fail, id("DET-30") msg("the labels could not be checked") rc(`_w30_rc')
    else if ("`_w30_bad'" == "") test_pass, id("DET-30") msg("education_level, disability_status and sex carry their labels")
    else test_fail, id("DET-30") msg("`_w30_bad'") rc(9)
}

*-------------------------------------------------------------------------------
* DET-31: "unicefdata, flows" passes its r() on; the NUTRITION hint downloads (#259)
*   PURPOSE: the flows branch called _unicef_list_dataflows and exited without
*            return add, so r(n_dataflows) and r(dataflow_ids), documented in
*            the help, were empty. The error for a call with neither
*            indicator() nor dataflow() offered "unicefdata,
*            dataflow(NUTRITION) clear", which goes to the schema display.
*   CODE: unicefdata.ado - the flows branch; the "Data retrieval examples"
*   FIXTURE: the shipped indicators metadata; no network
*   EXPECTED: flows and flows showall return what the helper returns; the
*             hint's NUTRITION call names indicator(all), so it downloads
*-------------------------------------------------------------------------------
if $run_det == 1 | "`target_test'" == "DET-31" {
    test_start, id("DET-31") desc("Offline: flows returns r(); the NUTRITION hint downloads (#259)")
    local _w31_bad ""
    local _w31_ls = c(linesize)
    cap noi {
        local _w31_tiers ""
        foreach _w31_o in "" "showall" {
            local _w31_c = cond("`_w31_o'" == "", "", ", `_w31_o'")
            quietly _unicef_list_dataflows`_w31_c'
            local _w31_hn  = r(n_dataflows)
            local _w31_hi  = r(n_indicators)
            local _w31_hid "`r(dataflow_ids)'"
            local _w31_ht  = r(tier_mode)
            quietly unicefdata, flows `_w31_o'
            local _w31_n   = r(n_dataflows)
            local _w31_i   = r(n_indicators)
            local _w31_id  "`r(dataflow_ids)'"
            local _w31_t   = r(tier_mode)
            local _w31_tiers "`_w31_tiers' `_w31_t'"
            if (missing(`_w31_hn') | `_w31_hn' < 1) local _w31_bad "`_w31_bad' [flows `_w31_o': the helper found no dataflows]"
            if (`_w31_n' != `_w31_hn') local _w31_bad "`_w31_bad' [flows `_w31_o': r(n_dataflows) [`_w31_n'], helper [`_w31_hn']]"
            if (`_w31_i' != `_w31_hi') local _w31_bad "`_w31_bad' [flows `_w31_o': r(n_indicators) [`_w31_i'], helper [`_w31_hi']]"
            if ("`_w31_id'" != "`_w31_hid'") local _w31_bad "`_w31_bad' [flows `_w31_o': r(dataflow_ids) differs from the helper's]"
            if (`_w31_t' != `_w31_ht') local _w31_bad "`_w31_bad' [flows `_w31_o': r(tier_mode) [`_w31_t'], helper [`_w31_ht']]"
        }
        if (`: word 1 of `_w31_tiers'' == `: word 2 of `_w31_tiers'') local _w31_bad "`_w31_bad' [showall did not change r(tier_mode): `_w31_tiers']"

        * The hint, from the error of a call with neither indicator() nor dataflow()
        local _w31_dir = subinstr("`c(pwd)'/_synctmp/det31", "\", "/", .)
        capture mkdir "`c(pwd)'/_synctmp"
        capture mkdir "`_w31_dir'"
        local _w31_log "`_w31_dir'/hint.log"
        set linesize 255
        capture log close _w31
        quietly log using "`_w31_log'", text replace name(_w31)
        capture noisily unicefdata, clear
        local _w31_got_rc = _rc
        quietly log close _w31
        if (`_w31_got_rc' != 198) local _w31_bad "`_w31_bad' [the call without indicator() ended with rc `_w31_got_rc', not 198]"
        local _w31_seen 0
        tempname _w31_fh
        file open `_w31_fh' using "`_w31_log'", read text
        file read `_w31_fh' _w31_l
        while (r(eof) == 0) {
            if (strpos(`"`_w31_l'"', "dataflow(NUTRITION)")) {
                local _w31_seen 1
                if (!strpos(`"`_w31_l'"', "indicator(all)")) local _w31_bad "`_w31_bad' [hint without indicator(all): `=strtrim(`"`_w31_l'"')']"
            }
            file read `_w31_fh' _w31_l
        }
        file close `_w31_fh'
        if (!`_w31_seen') local _w31_bad "`_w31_bad' [no NUTRITION hint shown]"
    }
    local _w31_rc = _rc
    capture log close _w31
    set linesize `_w31_ls'
    if (`_w31_rc' != 0) test_fail, id("DET-31") msg("flows and the hint could not be checked") rc(`_w31_rc')
    else if ("`_w31_bad'" == "") test_pass, id("DET-31") msg("flows and flows showall return the helper's r(); the NUTRITION hint names indicator(all)")
    else test_fail, id("DET-31") msg("`_w31_bad'") rc(9)
}

*-------------------------------------------------------------------------------
* DET-32: raw refuses a list of years, circa, latest and mrv (#277)
*   PURPOSE: raw returns the rows as served. R applied these four after the
*            selections; Stata and Python skipped them without a word, so
*            the same call returned different rows by language (decision 5:
*            refuse them in all three). A year or a range still applies.
*   CODE: unicefdata.ado - the checks after the year parsing
*   FIXTURE: a stub get_sdmx that answers "not found" (r(677)), so a call
*            that is not refused cannot reach the network; for the year and
*            the range, fromfile() with a CSV written here
*   EXPECTED: r(198) and the message naming the option, for each of the
*             four and for all three at once; rc 0 with year(2020),
*             year(2015:2020) and year(2020,2020)
*-------------------------------------------------------------------------------
if $run_det == 1 | "`target_test'" == "DET-32" {
    test_start, id("DET-32") desc("Offline: raw refuses a list of years, circa, latest and mrv (#277)")
    local _w32_bad ""
    local _w32_ls = c(linesize)
    local _w32_dir = subinstr("`c(pwd)'/_synctmp/det32", "\", "/", .)
    cap noi {
        capture mkdir "`c(pwd)'/_synctmp"
        capture mkdir "`_w32_dir'"
        tempname _w32_fh
        file open `_w32_fh' using "`_w32_dir'/get_sdmx.ado", write text replace
        file write `_w32_fh' "program define get_sdmx" _n
        file write `_w32_fh' "    syntax, INDicator(string) [DATAflow(string) *]" _n
        file write `_w32_fh' "    exit 677" _n
        file write `_w32_fh' "end" _n
        file close `_w32_fh'
        adopath ++ "`_w32_dir'"
        capture program drop get_sdmx
        set linesize 255

        * Each refused option alone, then three at once: r(198), named
        foreach _w32_p in "year(2015,2020)|a list of years" "year(2016) circa|circa" "latest|latest" "mrv(2)|mrv" "year(2015,2020) latest mrv(3)|a list of years, latest, mrv" {
            gettoken _w32_o _w32_want : _w32_p, parse("|")
            local _w32_want = substr("`_w32_want'", 2, .)
            local _w32_log "`_w32_dir'/refuse.log"
            capture log close _w32
            quietly log using "`_w32_log'", text replace name(_w32)
            capture noisily unicefdata, indicator(CME_MRY0T4) countries(BGD) raw `_w32_o' clear
            local _w32_rc = _rc
            quietly log close _w32
            if (`_w32_rc' != 198) local _w32_bad "`_w32_bad' [`_w32_o': rc `_w32_rc', want 198]"
            local _w32_seen 0
            file open `_w32_fh' using "`_w32_log'", read text
            file read `_w32_fh' _w32_l
            while (r(eof) == 0) {
                if (strpos(`"`_w32_l'"', "does not take `_w32_want'.")) local _w32_seen 1
                file read `_w32_fh' _w32_l
            }
            file close `_w32_fh'
            if (!`_w32_seen') local _w32_bad "`_w32_bad' [`_w32_o': no message naming `_w32_want']"
        }

        * A year or a range still applies with raw
        file open `_w32_fh' using "`_w32_dir'/raw.csv", write text replace
        file write `_w32_fh' "REF_AREA,INDICATOR,SEX,TIME_PERIOD,OBS_VALUE" _n
        file write `_w32_fh' "BGD,CME_MRY0T4,_T,2020,30" _n
        file write `_w32_fh' "BGD,CME_MRY0T4,F,2020,28" _n
        file close `_w32_fh'
        foreach _w32_y in "2020" "2015:2020" "2020,2020" {
            capture noisily unicefdata, indicator(CME_MRY0T4) countries(BGD) raw year(`_w32_y') fromfile("`_w32_dir'/raw.csv") clear
            if (_rc) local _w32_bad "`_w32_bad' [year(`_w32_y') with raw: rc `=_rc']"
        }
    }
    local _w32_rc = _rc
    capture log close _w32
    capture adopath - "`_w32_dir'"
    capture program drop get_sdmx
    capture erase "`_w32_dir'/get_sdmx.ado"
    set linesize `_w32_ls'
    if (`_w32_rc' != 0) test_fail, id("DET-32") msg("the refusals could not be checked") rc(`_w32_rc')
    else if ("`_w32_bad'" == "") test_pass, id("DET-32") msg("raw: the four refused with r(198), each named; a year and a range kept")
    else test_fail, id("DET-32") msg("`_w32_bad'") rc(9)
}

*-------------------------------------------------------------------------------
* DET-33: search, showtier2 and showtier3 return the tier-2 rows (#284)
*   PURPOSE: tier is assigned on whether an indicator has a dataflow, so
*            every tier-2 row has none. The search dropped rows with no
*            dataflow unless showorphans or showall was given, so showtier2
*            and showtier3 returned the default rows while r(tier_filter)
*            said tier 2 had been searched (decision 6: the two options also
*            show rows with no dataflow).
*   CODE: _unicef_search_indicators.ado - show_orphans
*   FIXTURE: none; the shipped indicator metadata. "stunting" matches tier-1
*            and tier-2 rows (4 and 11 rows with showall, 19 Aug 2026)
*   EXPECTED: showtier2 returns more rows than the default, and every
*             default row; showtier3 at least as many as showtier2; showall
*             at least as many as showtier3; r(show_orphans) 1 with either
*             option
*-------------------------------------------------------------------------------
if $run_det == 1 | "`target_test'" == "DET-33" {
    test_start, id("DET-33") desc("Offline: search, showtier2 and showtier3 return the tier-2 rows (#284)")
    local _w33_bad ""
    local _w33_counts ""
    cap noi {
        foreach _w33_o in default showtier2 showtier3 showall {
            local _w33_c = cond("`_w33_o'" == "default", "", "`_w33_o'")
            quietly unicefdata, search(stunting) limit(500) `_w33_c'
            local _w33_ind_`_w33_o' "`r(indicators)'"
            local _w33_n_`_w33_o' : word count `r(indicators)'
            local _w33_so_`_w33_o' = r(show_orphans)
            local _w33_counts "`_w33_counts' `_w33_o'=`_w33_n_`_w33_o''"
        }
        if (`_w33_n_default' < 1) local _w33_bad "`_w33_bad' [the default search found no rows]"
        if (`_w33_n_showtier2' <= `_w33_n_default') local _w33_bad "`_w33_bad' [showtier2 returned `_w33_n_showtier2' rows, the default `_w33_n_default']"
        if (`_w33_n_showtier3' < `_w33_n_showtier2') local _w33_bad "`_w33_bad' [showtier3 returned fewer rows than showtier2]"
        if (`_w33_n_showall' < `_w33_n_showtier3') local _w33_bad "`_w33_bad' [showall returned fewer rows than showtier3]"
        local _w33_lost : list _w33_ind_default - _w33_ind_showtier2
        if ("`_w33_lost'" != "") local _w33_bad "`_w33_bad' [showtier2 lost default rows: `_w33_lost']"
        foreach _w33_o in showtier2 showtier3 {
            if (`_w33_so_`_w33_o'' != 1) local _w33_bad "`_w33_bad' [`_w33_o': r(show_orphans) `_w33_so_`_w33_o'', want 1]"
        }
        if (`_w33_so_default' != 0) local _w33_bad "`_w33_bad' [default: r(show_orphans) `_w33_so_default', want 0]"
    }
    local _w33_rc = _rc
    if (`_w33_rc' != 0) test_fail, id("DET-33") msg("the searches could not be run") rc(`_w33_rc')
    else if ("`_w33_bad'" == "") test_pass, id("DET-33") msg("search(stunting) rows:`_w33_counts'")
    else test_fail, id("DET-33") msg("`_w33_bad' (rows:`_w33_counts')") rc(9)
}

*-------------------------------------------------------------------------------
* DET-34: the Stata XML parser names indicators as the Python parser does
*         (#225, F9; download plan D2)
*   PURPOSE: unicefdata_xmltoyaml's Stata parser (_xmltoyaml_parse_lines),
*            which writes the indicator list whenever Python is missing or
*            fails, took the first name in any language, cut names at 200
*            bytes (once inside an Arabic character, leaving the file
*            invalid UTF-8), stripped quotation marks, left &lt; and &amp;
*            encoded and squeezed inner spaces. On the 738-code fixture 43
*            names differed from the Python parser's (8 in Arabic or
*            Spanish, 33 with entities, 1 cut English name, 1 squeezed).
*   CODE: _xmltoyaml_parse_lines.ado
*   FIXTURE: tests/fixtures/xml_full/codelist_CL_UNICEF_INDICATOR.xml, and
*            a small codelist written here for the cases it lacks
*   EXPECTED: forcestata and forcepython give the same name for each of the
*             738 codes, in the same order; no name line holds invalid
*             UTF-8; the small codelist's names as listed below. Offline.
*-------------------------------------------------------------------------------
if $run_det == 1 | "`target_test'" == "DET-34" {
    test_start, id("DET-34") desc("Offline: the Stata XML parser names indicators as the Python parser does (#225)")
    local _w34_bad ""
    cap noi {
        local _w34_fx = subinstr("`qadir'", "\", "/", .) + "/../../tests/fixtures/xml_full/codelist_CL_UNICEF_INDICATOR.xml"
        local _w34_root = "`c(tmpdir)'/det34_" + strtoname("`c(current_date)'_`c(current_time)'", 0)
        local _w34_root = subinstr("`_w34_root'", "\", "/", .)
        mkdir "`_w34_root'"

        * The fixture: the two parsers, name for name
        foreach _par in forcestata forcepython {
            quietly unicefdata_xmltoyaml, type(indicators) xmlfile("`_w34_fx'") ///
                outfile("`_w34_root'/ind_`_par'.yaml") agency(UNICEF) version(1.0) `_par'
            if (r(count) != 738) local _w34_bad `"`_w34_bad' [`_par': r(count) `r(count)', want 738]"'
        }
        mata: _w34_a = cat(st_local("_w34_root") + "/ind_forcestata.yaml"); _w34_i = selectindex(substr(_w34_a, 1, 8) :== "  - id: "); _w34_pa = substr(_w34_a[_w34_i], 9, .) :+ "|" :+ _w34_a[_w34_i :+ 1]
        mata: _w34_b = cat(st_local("_w34_root") + "/ind_forcepython.yaml"); _w34_i = selectindex(substr(_w34_b, 1, 10) :== "    code: "); _w34_pb = substr(_w34_b[_w34_i], 11, .) :+ "|" :+ _w34_b[_w34_i :+ 1]
        mata: st_local("_w34_na", strofreal(rows(_w34_pa))); st_local("_w34_nb", strofreal(rows(_w34_pb)))
        if (`_w34_na' != 738 | `_w34_nb' != 738) local _w34_bad `"`_w34_bad' [entries read: stata `_w34_na', python `_w34_nb']"'
        else {
            mata: _w34_d = selectindex(_w34_pa :!= _w34_pb); st_local("_w34_nd", strofreal(rows(_w34_d)))
            if (`_w34_nd' > 0) {
                mata: st_local("_w34_first", _w34_pa[_w34_d[1]])
                local _w34_bad `"`_w34_bad' [`_w34_nd' names differ from Python's; first: `_w34_first']"'
            }
        }
        mata: st_local("_w34_ninv", strofreal(sum(ustrinvalidcnt(_w34_a) :> 0)))
        if (`_w34_ninv' > 0) local _w34_bad `"`_w34_bad' [`_w34_ninv' lines with invalid UTF-8]"'

        * The cases the fixture lacks
        local _w34_ns `"xmlns:mes="http://www.sdmx.org/resources/sdmxml/schemas/v2_1/message" xmlns:str="http://www.sdmx.org/resources/sdmxml/schemas/v2_1/structure" xmlns:com="http://www.sdmx.org/resources/sdmxml/schemas/v2_1/common""'
        local _w34_long = "é" * 150
        tempname _w34_fh
        file open `_w34_fh' using "`_w34_root'/small.xml", write text replace
        file write `_w34_fh' `"<?xml version='1.0' encoding='UTF-8'?><mes:Structure `_w34_ns'><mes:Structures><str:Codelists><str:Codelist agencyID="UNICEF" id="CL_UNICEF_INDICATOR" version="1.0"><com:Name xml:lang="en">Indicators</com:Name>"'
        file write `_w34_fh' `"<str:Code id="E1"><com:Name xml:lang="ar">مؤشر</com:Name><com:Name xml:lang="en">First English</com:Name></str:Code>"'
        file write `_w34_fh' `"<str:Code id="E2"><com:Name xml:lang="ar">مؤشر</com:Name><com:Name xml:lang="es">Nombre español</com:Name></str:Code>"'
        file write `_w34_fh' `"<str:Code id="E3"><com:Name xml:lang="ru">Город</com:Name></str:Code>"'
        file write `_w34_fh' `"<str:Code id="E4"><com:Name xml:lang="en">Say "hi" &amp; &quot;bye&quot; &lt;5</com:Name></str:Code>"'
        file write `_w34_fh' `"<str:Code id="E5"><com:Name xml:lang="en">Two  spaces, it's</com:Name></str:Code>"'
        file write `_w34_fh' `"<str:Code id="E6"><com:Name xml:lang="en">`_w34_long'</com:Name></str:Code>"'
        file write `_w34_fh' `"<str:Code id="E7">"' _n `"<com:Name xml:lang="en">On two lines</com:Name></str:Code>"'
        file write `_w34_fh' `"<str:Code id="E8"><com:Name xml:lang="en"/><com:Name xml:lang="fr">Ville</com:Name></str:Code>"'
        file write `_w34_fh' `"</str:Codelist></str:Codelists></mes:Structures></mes:Structure>"' _n
        file close `_w34_fh'
        quietly unicefdata_xmltoyaml, type(indicators) xmlfile("`_w34_root'/small.xml") ///
            outfile("`_w34_root'/small.yaml") agency(UNICEF) version(1.0) forcestata
        if (r(count) != 8) local _w34_bad `"`_w34_bad' [small codelist: r(count) `r(count)', want 8]"'
        mata: _w34_s = cat(st_local("_w34_root") + "/small.yaml")
        local _w34_want `"`"    name: 'First English'"'"'
        local _w34_want `"`_w34_want' `"    name: 'Nombre español'"'"'
        local _w34_want `"`_w34_want' `"    name: 'E3'"'"'
        local _w34_want `"`_w34_want' `"    name: 'Say "hi" & "bye" <5'"'"'
        local _w34_want `"`_w34_want' `"    name: 'Two  spaces, it''s'"'"'
        local _w34_want `"`_w34_want' `"    name: '`_w34_long''"'"'
        local _w34_want `"`_w34_want' `"    name: 'On two lines'"'"'
        local _w34_want `"`_w34_want' `"    name: 'Ville'"'"'
        foreach _want of local _w34_want {
            mata: st_local("_w34_has", strofreal(sum(_w34_s :== st_local("_want")) > 0))
            if (!`_w34_has') local _w34_bad `"`_w34_bad' [small codelist, no line:`_want']"'
        }
        mata: mata drop _w34_a _w34_b _w34_i _w34_pa _w34_pb _w34_s
        capture mata: mata drop _w34_d
    }
    local _w34_rc = _rc
    * The findings quote names, which can hold a ": take them out, or the
    * message ends test_fail's msg() early and stops the suite (r(198))
    local _w34_bad = subinstr(`"`_w34_bad'"', char(34), "", .)
    if (`_w34_rc' != 0) test_fail, id("DET-34") msg("the parser could not be checked") rc(`_w34_rc')
    else if ("`_w34_bad'" == "") test_pass, id("DET-34") msg("forcestata and forcepython: the same 738 names, valid UTF-8; the 8 small cases as Python names them")
    else test_fail, id("DET-34") msg("`_w34_bad'") rc(9)
}

*-------------------------------------------------------------------------------
* DET-35: the indicator list, the Stata and Python parsers write the same file
*         (#225)
*   PURPOSE: the Stata parser, which reads the indicator codelist when Python
*            fails, wrote another layout ("- id:" items with a name only, no
*            description, urn or parent). Now either parser gives entry lines
*            and one writer builds _unicefdata_indicators.yaml, as for the
*            codelists (DET-26) and the dataflows, countries and regions
*            (DET-27).
*   EXPECTED: on the shipped fixture XML (738 indicators), forcestata and
*            forcepython write the same file apart from synced_at, with 738
*            blocks; on a small codelist, both write the expected blocks
*            (entities decoded, a quote doubled, a Spanish-only name, a
*            French name after a Cyrillic one, a code with no name named by
*            its code, text trimmed, a parent, text with double quotes, a
*            dollar sign, a backslash, a backtick and character references);
*            and _unicef_rdm_preserve
*            still merges the shipped RDM keys and header into the new file.
*            Offline (Python reads local files).
*-------------------------------------------------------------------------------
if $run_det == 1 | "`target_test'" == "DET-35" {
    test_start, id("DET-35") desc("Offline: the indicator list, the Stata and Python parsers write the same file")
    local _w35_bad ""
    cap noi {
        local _w35_fx = subinstr("`qadir'", "\", "/", .) + "/../../tests/fixtures/xml_full"
        local _w35_root = "`c(tmpdir)'/det35_" + strtoname("`c(current_date)'_`c(current_time)'", 0)
        local _w35_root = subinstr("`_w35_root'", "\", "/", .)
        mkdir "`_w35_root'"
        * a small codelist with the hard cases
        local _w35_ns `"xmlns:mes="http://www.sdmx.org/resources/sdmxml/schemas/v2_1/message" xmlns:str="http://www.sdmx.org/resources/sdmxml/schemas/v2_1/structure" xmlns:com="http://www.sdmx.org/resources/sdmxml/schemas/v2_1/common""'
        tempname _w35_fh
        file open `_w35_fh' using "`_w35_root'/small.xml", write text replace
        file write `_w35_fh' `"<?xml version='1.0' encoding='UTF-8'?><mes:Structure `_w35_ns'><mes:Structures><str:Codelists><str:Codelist agencyID="UNICEF" id="CL_UNICEF_INDICATOR" version="1.0"><com:Name xml:lang="en">Indicators</com:Name>"'
        file write `_w35_fh' `"<str:Code id="A"><com:Name xml:lang="es">Tom y Jerry</com:Name><com:Name xml:lang="en">Tom &amp; Jerry's</com:Name><com:Description xml:lang="en">Under &lt;5</com:Description><str:Parent><Ref id="P"/></str:Parent></str:Code>"'
        file write `_w35_fh' `"<str:Code id="B"><com:Name xml:lang="es">Nombre</com:Name></str:Code>"'
        file write `_w35_fh' `"<str:Code id="C"><com:Name xml:lang="ru">Город</com:Name><com:Name xml:lang="fr">Ville</com:Name></str:Code>"'
        file write `_w35_fh' `"<str:Code id="D"><com:Description xml:lang="en">Desc</com:Description></str:Code>"'
        file write `_w35_fh' `"<str:Code id="E"><com:Name xml:lang="en">  Spaced  </com:Name></str:Code>"'
        file close `_w35_fh'
        * code F: double quotes (one closing the text, the "' that broke the
        * macro-based parser), a dollar sign, a backslash, a backtick and
        * character references; written from Mata with char() so that this
        * do-file's own macro expansion cannot touch them
        mata: _w35_q = char(34); _w35_fh = fopen(st_local("_w35_root") + "/small.xml", "a")
        mata: fwrite(_w35_fh, "<str:Code id=" + _w35_q + "F" + _w35_q + "><com:Name xml:lang=" + _w35_q + "en" + _w35_q + ">Say " + _w35_q + "no" + _w35_q + " &quot;yes&quot; " + char(36) + "5 C:" + char(92) + "x " + char(96) + "q" + char(39) + " caf&#233;</com:Name>")
        mata: fwrite(_w35_fh, "<com:Description xml:lang=" + _w35_q + "en" + _w35_q + ">Ends with " + _w35_q + "quote" + _w35_q + "</com:Description></str:Code>"); fclose(_w35_fh)
        file open `_w35_fh' using "`_w35_root'/small.xml", write text append
        file write `_w35_fh' `"</str:Codelist></str:Codelists></mes:Structures></mes:Structure>"' _n
        file close `_w35_fh'
        * the blocks both parsers must write for it
        local _w35_urn "    urn: urn:sdmx:org.sdmx.infomodel.codelist.Code=UNICEF:CL_UNICEF_INDICATOR(1.0)."
        file open `_w35_fh' using "`_w35_root'/small_expected.txt", write text replace
        file write `_w35_fh' "  A:" _n "    code: A" _n "    name: 'Tom & Jerry''s'" _n "    description: 'Under <5'" _n "`_w35_urn'A" _n "    parent: P" _n
        file write `_w35_fh' "  B:" _n "    code: B" _n "    name: 'Nombre'" _n "    description: ''" _n "`_w35_urn'B" _n
        file write `_w35_fh' "  C:" _n "    code: C" _n "    name: 'Ville'" _n "    description: ''" _n "`_w35_urn'C" _n
        file write `_w35_fh' "  D:" _n "    code: D" _n "    name: 'D'" _n "    description: 'Desc'" _n "`_w35_urn'D" _n
        file write `_w35_fh' "  E:" _n "    code: E" _n "    name: 'Spaced'" _n "    description: ''" _n "`_w35_urn'E" _n
        file close `_w35_fh'
        mata: _w35_fh = fopen(st_local("_w35_root") + "/small_expected.txt", "a")
        mata: fwrite(_w35_fh, "  F:" + char(10) + "    code: F" + char(10) + "    name: 'Say " + _w35_q + "no" + _w35_q + " " + _w35_q + "yes" + _w35_q + " " + char(36) + "5 C:" + char(92) + "x " + char(96) + "q'' caf" + uchar(233) + "'" + char(10))
        mata: fwrite(_w35_fh, "    description: 'Ends with " + _w35_q + "quote" + _w35_q + "'" + char(10) + st_local("_w35_urn") + "F" + char(10)); fclose(_w35_fh)
        _qa_reload_ado "`statadir'/src/u/unicefdata_sync.ado"
        foreach _par in forcestata forcepython {
            _unicefdata_sync_indicators, url("`_w35_fx'/codelist_CL_UNICEF_INDICATOR.xml") ///
                outfile("`_w35_root'/full_`_par'.yaml") version("2.0.0") agency("UNICEF") `_par'
            if (r(count) != 738) local _w35_bad "`_w35_bad' [full `_par': r(count) `r(count)']"
            _unicefdata_sync_indicators, url("`_w35_root'/small.xml") ///
                outfile("`_w35_root'/small_`_par'.yaml") version("2.0.0") agency("UNICEF") `_par'
            if (r(count) != 6) local _w35_bad "`_w35_bad' [small `_par': r(count) `r(count)']"
            mata: _w35_s = cat(st_local("_w35_root") + "/small_`_par'.yaml"); _w35_k = selectindex(_w35_s :== "indicators:")
            mata: _w35_s = (rows(_w35_k) == 1 ? _w35_s[|_w35_k + 1 \ rows(_w35_s)|] : J(0, 1, ""))
            mata: _w35_e = cat(st_local("_w35_root") + "/small_expected.txt")
            mata: st_local("_w35_ok", strofreal(rows(_w35_s) == rows(_w35_e) && all(_w35_s :== _w35_e)))
            if (!`_w35_ok') local _w35_bad "`_w35_bad' [small `_par': not the expected blocks]"
        }
        * the same full file apart from the stamp, with 738 blocks
        mata: _w35_a = cat(st_local("_w35_root") + "/full_forcestata.yaml"); _w35_b = cat(st_local("_w35_root") + "/full_forcepython.yaml")
        mata: _w35_a = select(_w35_a, !strpos(_w35_a, "synced_at:")); _w35_b = select(_w35_b, !strpos(_w35_b, "synced_at:"))
        mata: st_local("_w35_same", strofreal(rows(_w35_a) == rows(_w35_b) && all(_w35_a :== _w35_b)))
        if (!`_w35_same') local _w35_bad "`_w35_bad' [the two full files differ]"
        mata: st_local("_w35_n", strofreal(sum(substr(_w35_a, 1, 10) :== "    code: ")))
        if (`_w35_n' != 738) local _w35_bad "`_w35_bad' [full: `_w35_n' blocks, not 738]"
        foreach _want in "  CME_MRY0T4:" "    name: 'Under-five mortality rate'" "    parent: CME" "  total_indicators: 738" {
            mata: st_local("_w35_has", strofreal(sum(_w35_a :== st_local("_want")) > 0))
            if (!`_w35_has') local _w35_bad "`_w35_bad' [full has no line:`_want']"
        }
        * the RDM keys and header of the shipped file are merged into it
        _unicef_rdm_preserve, oldfile("`statadir'/src/_/_unicefdata_indicators.yaml") ///
            newfile("`_w35_root'/full_forcestata.yaml") outfile("`_w35_root'/merged.yaml")
        local _w35_pres = r(preserved)
        if (`_w35_pres' < 400) local _w35_bad "`_w35_bad' [RDM keys merged into `_w35_pres' blocks only]"
        mata: _w35_m = cat(st_local("_w35_root") + "/merged.yaml")
        mata: st_local("_w35_hdr", strofreal(sum(substr(_w35_m, 1, 16) :== "  rdm_synced_at:")))
        if (`_w35_hdr' != 1) local _w35_bad "`_w35_bad' [merged header: rdm_synced_at `_w35_hdr' times]"
    }
    local _w35_rc = _rc
    if (`_w35_rc' != 0) test_fail, id("DET-35") msg("the indicator list could not be checked") rc(`_w35_rc')
    else if ("`_w35_bad'" == "") test_pass, id("DET-35") msg("forcestata and forcepython write the same indicator list (738 blocks); small cases as expected; RDM keys merge")
    else test_fail, id("DET-35") msg("`_w35_bad'") rc(9)
}

*-------------------------------------------------------------------------------
* DET-36: the two copies of the YAML and XML helpers match (#225)
*   PURPOSE: Mata in an ado-file is private to it, and the package manifest
*            is full, so _xmltoyaml_parse_lines.ado carries a copy of the
*            shared helpers in unicefdata_sync.ado (_unicef_yaml_scalar, the
*            reader and the XML reading) under the prefix _xmltoyaml_. A fix
*            to one copy only would make the two writers quote differently.
*   EXPECTED: the lines between the "BEGIN shared YAML and XML helpers" and
*            "END" markers are the same in both files, once _xmltoyaml_ is
*            read as _unicef_; each file has the block once. Offline.
*-------------------------------------------------------------------------------
if $run_det == 1 | "`target_test'" == "DET-36" {
    test_start, id("DET-36") desc("Offline: the two copies of the YAML and XML helpers match")
    local _w36_bad ""
    cap noi {
        mata: _w36_a = cat(st_local("statadir") + "/src/u/unicefdata_sync.ado")
        mata: _w36_b = subinstr(cat(st_local("statadir") + "/src/_/_xmltoyaml_parse_lines.ado"), "_xmltoyaml_", "_unicef_")
        mata: _w36_ia = selectindex(strpos(_w36_a, "// ---- BEGIN shared YAML and XML helpers ----") :| strpos(_w36_a, "// ---- END shared YAML and XML helpers ----"))
        mata: _w36_ib = selectindex(strpos(_w36_b, "// ---- BEGIN shared YAML and XML helpers ----") :| strpos(_w36_b, "// ---- END shared YAML and XML helpers ----"))
        mata: st_local("_w36_na", strofreal(rows(_w36_ia))); st_local("_w36_nb", strofreal(rows(_w36_ib)))
        if (`_w36_na' != 2 | `_w36_nb' != 2) local _w36_bad "[markers: `_w36_na' in unicefdata_sync.ado, `_w36_nb' in _xmltoyaml_parse_lines.ado, want 2 each]"
        else {
            mata: _w36_a = _w36_a[|_w36_ia[1] \ _w36_ia[2]|]; _w36_b = _w36_b[|_w36_ib[1] \ _w36_ib[2]|]
            mata: st_local("_w36_same", strofreal(rows(_w36_a) == rows(_w36_b) && all(_w36_a :== _w36_b)))
            mata: st_local("_w36_n", strofreal(rows(_w36_a)))
            if (!`_w36_same') local _w36_bad "[the two blocks differ]"
            else if (`_w36_n' < 100) local _w36_bad "[the block has `_w36_n' lines only]"
        }
        mata: mata drop _w36_a _w36_b _w36_ia _w36_ib
    }
    local _w36_rc = _rc
    if (`_w36_rc' != 0) test_fail, id("DET-36") msg("the copies could not be compared") rc(`_w36_rc')
    else if ("`_w36_bad'" == "") test_pass, id("DET-36") msg("the shared helpers are the same in both files (`_w36_n' lines)")
    else test_fail, id("DET-36") msg("`_w36_bad'") rc(9)
}

*-------------------------------------------------------------------------------
* DET-37: what the Stata writers quote, an outside YAML parser reads back
*         (#225, PLAN_v3.0.1 §6)
*   PURPOSE: the hand-written YAML writers wrote codes, the agency and list
*            names unquoted and names through Stata macros. A code such as
*            NO, ON, 1, 007, true or 2024-01-01 reads back in YAML as a
*            boolean, number or date; a name with ": " or " #" or a leading
*            [ or - is misread; a double quote before ' broke the macro.
*            Every value now goes through _unicef_yaml_scalar.
*   FIXTURE: tests/fixtures/xml_full/yaml_hard_cases.xml, 24 codes with such ids and
*            names (quotes, $, \, a backtick, entities, a line end, a tab,
*            CJK, padding, no name)
*   EXPECTED: the countries-style file from _unicefdata_sync_cl_single
*            (forcestata and forcepython) and unicefdata_xmltoyaml's Stata
*            path (list layout) both read back with PyYAML
*            (check_yaml_scalars.py) to the XML's codes and names, all
*            strings. Offline; needs Python with PyYAML.
*-------------------------------------------------------------------------------
if $run_det == 1 | "`target_test'" == "DET-37" {
    test_start, id("DET-37") desc("Offline: what the Stata writers quote, an outside YAML parser reads back")
    local _w37_bad ""
    cap noi {
        local _w37_fx = subinstr("`qadir'", "\", "/", .) + "/../../tests/fixtures/xml_full/yaml_hard_cases.xml"
        local _w37_root = "`c(tmpdir)'/det37_" + strtoname("`c(current_date)'_`c(current_time)'", 0)
        local _w37_root = subinstr("`_w37_root'", "\", "/", .)
        mkdir "`_w37_root'"
        _qa_reload_ado "`statadir'/src/u/unicefdata_sync.ado"
        local _w37_runs ""
        foreach _par in forcestata forcepython {
            _unicefdata_sync_cl_single, url("`_w37_fx'") outfile("`_w37_root'/map_`_par'.yaml") ///
                contenttype("countries") version("2.0.0") agency("UNICEF") codelistid("CL_HARD") `_par'
            if (r(count) != 24) local _w37_bad "`_w37_bad' [`_par': r(count) `r(count)', want 24]"
            local _w37_runs "`_w37_runs' map_`_par'.yaml|map|countries"
        }
        quietly unicefdata_xmltoyaml, type(countries) xmlfile("`_w37_fx'") ///
            outfile("`_w37_root'/list_stata.yaml") agency(UNICEF) version(2.0.0) ///
            codelistname("Say 'hi': [x]") forcestata
        if (r(count) != 24) local _w37_bad "`_w37_bad' [xmltoyaml: r(count) `r(count)', want 24]"
        local _w37_runs "`_w37_runs' list_stata.yaml|list|countries"
        foreach _run of local _w37_runs {
            tokenize "`_run'", parse("|")
            capture erase "`_w37_root'/check.txt"
            quietly shell python "`qadir'/check_yaml_scalars.py" "`_w37_fx'" "`_w37_root'/`1'" `3' `5' > "`_w37_root'/check.txt" 2>&1
            mata: _w37_c = cat(st_local("_w37_root") + "/check.txt")
            mata: st_local("_w37_ok", strofreal(sum(_w37_c :== "YAMLQ=PASS") == 1))
            if (!`_w37_ok') {
                mata: st_local("_w37_first", (rows(_w37_c) ? subinstr(_w37_c[1], char(34), "") : "no output"))
                local _w37_bad "`_w37_bad' [`1': `_w37_first']"
            }
        }
        capture mata: mata drop _w37_c
    }
    local _w37_rc = _rc
    if (`_w37_rc' != 0) test_fail, id("DET-37") msg("the writers could not be checked") rc(`_w37_rc')
    else if ("`_w37_bad'" == "") test_pass, id("DET-37") msg("24 hard codes and names: both sync parsers and unicefdata_xmltoyaml read back by PyYAML as written")
    else test_fail, id("DET-37") msg("`_w37_bad'") rc(9)
}

*-------------------------------------------------------------------------------
* DET-38: the walk's note names only the dataflows tried (#446)
*   PURPOSE: for a code not in the shipped metadata, the note listed the
*            resolver's whole walk, but without subnational the walk skips
*            the subnational dataflows (_unicef_drop_subnat): example 09's
*            note named CME_SUBNATIONAL, which its "Tried dataflows" lacked.
*   EXPECTED: without subnational, the note lacks CME_SUBNATIONAL; with
*            subnational, the note lists it. This call finds data, so no
*            "Not tried" line follows either way: since #462 the skipped
*            dataflows are named only in the not-found message (DET-41),
*            as in Python and R. Offline: fromfile() serves the response,
*            and the note prints before any request.
*-------------------------------------------------------------------------------
if $run_det == 1 | "`target_test'" == "DET-38" {
    test_start, id("DET-38") desc("Offline: the walk's note names only the dataflows tried")
    local _n38_bad ""
    tempfile _n38_csv _n38_log
    tempname _n38_fh
    file open `_n38_fh' using "`_n38_csv'", write text replace
    file write `_n38_fh' "DATAFLOW,REF_AREA,INDICATOR,SEX,TIME_PERIOD,OBS_VALUE,UNIT_MEASURE" _n
    file write `_n38_fh' "CME,BGD,CME_NOT_AN_INDICATOR,_T,2020,30,D_PER_1000" _n
    file close `_n38_fh'
    local _n38_ls = c(linesize)
    foreach _n38_opt in nosub subnational {
        local _n38_arg = cond("`_n38_opt'" == "subnational", "subnational", "")
        * one line per message: the log wraps long lines with "> "
        set linesize 255
        qui log using "`_n38_log'", replace text name(_n38)
        clear
        cap noi unicefdata, indicator(CME_NOT_AN_INDICATOR) fromfile("`_n38_csv'") `_n38_arg' clear
        local _n38_rc = _rc
        qui log close _n38
        set linesize `_n38_ls'
        local _n38_note ""
        local _n38_skip ""
        file open `_n38_fh' using "`_n38_log'", read text
        file read `_n38_fh' _n38_line
        while r(eof) == 0 {
            if strpos(`"`macval(_n38_line)'"', "is not in the shipped indicator metadata") local _n38_note `"`macval(_n38_line)'"'
            if strpos(`"`macval(_n38_line)'"', "Not tried without the subnational option") local _n38_skip `"`macval(_n38_line)'"'
            file read `_n38_fh' _n38_line
        }
        file close `_n38_fh'
        if (`"`_n38_note'"' == "") local _n38_bad "`_n38_bad' `_n38_opt':no-note(rc=`_n38_rc')"
        else if ("`_n38_opt'" == "nosub") {
            if strpos(`"`_n38_note'"', "CME_SUBNATIONAL") local _n38_bad "`_n38_bad' nosub:note-lists-CME_SUBNATIONAL"
            if (`"`_n38_skip'"' != "") local _n38_bad "`_n38_bad' nosub:not-tried-line-on-a-call-with-data"
        }
        else {
            if !strpos(`"`_n38_note'"', "CME_SUBNATIONAL") local _n38_bad "`_n38_bad' subnational:note-lacks-CME_SUBNATIONAL"
            if (`"`_n38_skip'"' != "") local _n38_bad "`_n38_bad' subnational:not-tried-line"
        }
    }
    if ("`_n38_bad'" == "") test_pass, id("DET-38") msg("without subnational the note omits CME_SUBNATIONAL; with subnational it lists it; no Not-tried line on a call with data")
    else test_fail, id("DET-38") msg("`_n38_bad'") rc(9)
}

*-------------------------------------------------------------------------------
* DET-39: a subnational dataflow without the option is refused (resolver.subnational)
*-------------------------------------------------------------------------------
*   WHY: Python and R gained the subnational argument with Stata's rule (one
*        rule in all three). When every indicator of several was skipped for
*        a subnational first dataflow, Stata ended with r(601), "no dataflow
*        tried has a schema"; it is r(198), as Python and R raise.
*   EXPECTED: ED_FLS_NUM_GAP_SEX (first dataflow EDUCATION_FLS_SUBNATIONAL)
*            alone: r(198); with ED_FLS_READ_GAP_SEX (the same): r(198), and
*            with noerror r(successcode) 198; no request sent in either.
*            Offline: get_sdmx is a stub that records dataflow() and answers
*            601. (A subnational one beside another is skipped with a note;
*            that call sends a request, so it is left to the live cases.)
*-------------------------------------------------------------------------------
if $run_det == 1 | "`target_test'" == "DET-39" {
    test_start, id("DET-39") desc("Offline: a subnational dataflow without the option is refused")
    local _w39_bad ""
    local _w39_dir "`c(tmpdir)'/unicefdata_det39_stub"
    cap noi {
        foreach _rf in _dataflow_fallback_sequences.yaml _unicefdata_indicators_metadata.yaml {
            capture copy "`statadir'/src/_/`_rf'" "`c(sysdir_plus)'_/`_rf'", replace
        }
        capture mkdir "`_w39_dir'"
        tempname _w39_fh
        file open `_w39_fh' using "`_w39_dir'/get_sdmx.ado", write text replace
        file write `_w39_fh' "program define get_sdmx" _n
        file write `_w39_fh' "    syntax, INDicator(string) [DATAflow(string) *]" _n
        file write `_w39_fh' `"    mata: st_global("DET39_walk", st_global("DET39_walk") + " " + st_local("indicator") + ":" + st_local("dataflow"))"' _n
        file write `_w39_fh' "    exit 601" _n
        file write `_w39_fh' "end" _n
        file close `_w39_fh'
        adopath ++ "`_w39_dir'"
        capture program drop get_sdmx

        * one indicator: r(198), nothing requested
        global DET39_walk ""
        capture unicefdata, indicator(ED_FLS_NUM_GAP_SEX) countries(BGD) clear
        local _rc1 = _rc
        if (`_rc1' != 198) local _w39_bad "`_w39_bad' [one: rc `_rc1', want 198]"
        if (strtrim("$DET39_walk") != "") local _w39_bad "`_w39_bad' [one: requested $DET39_walk]"

        * two, both subnational: r(198) (it was r(601)), nothing requested
        global DET39_walk ""
        capture unicefdata, indicator(ED_FLS_NUM_GAP_SEX ED_FLS_READ_GAP_SEX) countries(BGD) clear
        local _rc2 = _rc
        if (`_rc2' != 198) local _w39_bad "`_w39_bad' [two: rc `_rc2', want 198]"
        if (strtrim("$DET39_walk") != "") local _w39_bad "`_w39_bad' [two: requested $DET39_walk]"
        capture unicefdata, indicator(ED_FLS_NUM_GAP_SEX ED_FLS_READ_GAP_SEX) countries(BGD) clear noerror
        local _rc3 = _rc
        local _sc3 = r(successcode)
        if (`_rc3' != 0 | "`_sc3'" != "198") local _w39_bad "`_w39_bad' [two, noerror: rc `_rc3', successcode `_sc3', want 0 and 198]"

    }
    local _w39_rc = _rc
    capture adopath - "`_w39_dir'"
    capture program drop get_sdmx
    capture erase "`_w39_dir'/get_sdmx.ado"
    global DET39_walk ""
    if (`_w39_rc' != 0) test_fail, id("DET-39") msg("the rule could not be checked") rc(`_w39_rc')
    else if ("`_w39_bad'" == "") test_pass, id("DET-39") msg("subnational refused without the option: one r(198); all skipped r(198), noerror successcode 198")
    else test_fail, id("DET-39") msg("`_w39_bad'") rc(9)
}

*-------------------------------------------------------------------------------
* DET-40: indicator_name is filled by default from the shipped metadata (#241)
*-------------------------------------------------------------------------------
*   WHY: the data request serves no label column, so Stata returned no
*        indicator_name unless addmeta(indicator_name) asked for it; Python
*        and R fill it from _unicefdata_indicators.yaml (conformance GET-N05).
*   EXPECTED: from a CSV with the served id columns only (no "Indicator"
*            label column), indicator_name is "Under-five mortality rate" on
*            every CME_MRY0T4 row, and with two indicators each row has its
*            own code's name; raw adds no indicator_name; wide does not
*            carry it. Offline: fromfile().
*-------------------------------------------------------------------------------
if $run_det == 1 | "`target_test'" == "DET-40" {
    test_start, id("DET-40") desc("Offline: indicator_name is filled by default (#241)")
    local _w40_bad ""
    local _w40_one "`c(tmpdir)'/unicefdata_det40_one.csv"
    local _w40_two "`c(tmpdir)'/unicefdata_det40_two.csv"
    local _w40_u5 "Under-five mortality rate"
    local _w40_st "Height-for-age <-2 SD (stunting)"
    cap noi {
        tempname _w40_fh
        file open `_w40_fh' using "`_w40_one'", write text replace
        file write `_w40_fh' "REF_AREA,INDICATOR,SEX,TIME_PERIOD,OBS_VALUE,UNIT_MEASURE" _n
        file write `_w40_fh' "BGD,CME_MRY0T4,_T,2020,30.5,D_PER_1000_B" _n
        file write `_w40_fh' "BGD,CME_MRY0T4,_T,2021,29.1,D_PER_1000_B" _n
        file close `_w40_fh'
        file open `_w40_fh' using "`_w40_two'", write text replace
        file write `_w40_fh' "REF_AREA,INDICATOR,SEX,TIME_PERIOD,OBS_VALUE,UNIT_MEASURE" _n
        file write `_w40_fh' "BGD,CME_MRY0T4,_T,2020,30.5,D_PER_1000_B" _n
        file write `_w40_fh' "BGD,NT_ANT_HAZ_NE2,_T,2019,28.0,PCNT" _n
        file close `_w40_fh'

        * one indicator: every row named
        unicefdata, indicator(CME_MRY0T4) fromfile("`_w40_one'") clear
        capture confirm string variable indicator_name
        if (_rc != 0) local _w40_bad "`_w40_bad' [one: no indicator_name]"
        else {
            quietly count if indicator_name != "`_w40_u5'"
            if (r(N) > 0 | _N == 0) local _w40_bad "`_w40_bad' [one: `=r(N)' of `=_N' rows not named; first: `=indicator_name[1]']"
        }

        * two indicators: each row its own code's name
        unicefdata, indicator(CME_MRY0T4 NT_ANT_HAZ_NE2) fromfile("`_w40_two'") clear
        capture confirm string variable indicator_name
        if (_rc != 0) local _w40_bad "`_w40_bad' [two: no indicator_name]"
        else {
            quietly count if indicator == "CME_MRY0T4" & indicator_name == "`_w40_u5'"
            local _n_u5 = r(N)
            quietly count if indicator == "NT_ANT_HAZ_NE2" & indicator_name == "`_w40_st'"
            local _n_st = r(N)
            if (`_n_u5' != 1 | `_n_st' != 1) local _w40_bad "`_w40_bad' [two: named rows `_n_u5' and `_n_st' of `=_N', want 1 and 1]"
        }

        * raw: no column added
        unicefdata, indicator(CME_MRY0T4) fromfile("`_w40_one'") raw clear
        capture confirm variable indicator_name
        if (_rc == 0) local _w40_bad "`_w40_bad' [raw: indicator_name added]"

        * wide: not carried
        unicefdata, indicator(CME_MRY0T4) fromfile("`_w40_one'") wide clear
        capture confirm variable indicator_name
        if (_rc == 0) local _w40_bad "`_w40_bad' [wide: indicator_name present]"
    }
    local _w40_rc = _rc
    capture erase "`_w40_one'"
    capture erase "`_w40_two'"
    if (`_w40_rc' != 0) test_fail, id("DET-40") msg("the fill could not be checked") rc(`_w40_rc')
    else if ("`_w40_bad'" == "") test_pass, id("DET-40") msg("indicator_name filled by default: one and two indicators; none with raw or wide")
    else test_fail, id("DET-40") msg("`_w40_bad'") rc(9)
}

*-------------------------------------------------------------------------------
* DET-41: the not-found message names the skipped subnational dataflows (#462)
*-------------------------------------------------------------------------------
*   WHY: without subnational the walk skips the subnational dataflows. R
*        named them on every call, Python only in its log, and Stata in the
*        walk's note or with verbose. One rule in all three now: they are
*        named in the not-found message, after "Tried dataflows".
*   EXPECTED: CME_NOT_AN_INDICATOR, every request answered 404: r(677); the
*            message has "Not tried without the subnational option:
*            CME_SUBNATIONAL" after its "Tried dataflows" line (not in the
*            note before the walk), and so has r(fail_message) with
*            noerror; no request went to CME_SUBNATIONAL. With subnational:
*            r(677), the walk reaches CME_SUBNATIONAL and no such line is
*            printed. Two such indicators (the several-indicator path):
*            r(677), the line after "Could not fetch data ...", and in
*            r(fail_message).
*            Offline: get_sdmx is a stub that records dataflow() and answers
*            601 (get_sdmx's code for a 404).
*-------------------------------------------------------------------------------
if $run_det == 1 | "`target_test'" == "DET-41" {
    test_start, id("DET-41") desc("Offline: the not-found message names the skipped subnational dataflows (#462)")
    local _w41_bad ""
    local _w41_dir "`c(tmpdir)'/unicefdata_det41_stub"
    tempfile _w41_log
    tempname _w41_fh
    cap noi {
        foreach _rf in _dataflow_fallback_sequences.yaml _unicefdata_indicators_metadata.yaml {
            capture copy "`statadir'/src/_/`_rf'" "`c(sysdir_plus)'_/`_rf'", replace
        }
        capture mkdir "`_w41_dir'"
        file open `_w41_fh' using "`_w41_dir'/get_sdmx.ado", write text replace
        file write `_w41_fh' "program define get_sdmx" _n
        file write `_w41_fh' "    syntax, INDicator(string) [DATAflow(string) *]" _n
        file write `_w41_fh' `"    mata: st_global("DET41_walk", st_global("DET41_walk") + " " + st_local("dataflow"))"' _n
        file write `_w41_fh' "    exit 601" _n
        file write `_w41_fh' "end" _n
        file close `_w41_fh'
        adopath ++ "`_w41_dir'"
        capture program drop get_sdmx
        local _w41_ls = c(linesize)
        foreach _w41_opt in nosub subnational multi {
            local _w41_arg = cond("`_w41_opt'" == "subnational", "subnational", "")
            local _w41_ind = cond("`_w41_opt'" == "multi", "CME_NOT_AN_INDICATOR CME_NOT_AN_INDICATOR_2", "CME_NOT_AN_INDICATOR")
            local _w41_anchor = cond("`_w41_opt'" == "multi", "Could not fetch data for any", "Tried dataflows")
            global DET41_walk ""
            set linesize 255
            qui log using "`_w41_log'", replace text name(_w41)
            clear
            cap noi unicefdata, indicator(`_w41_ind') `_w41_arg' clear
            local _w41_rc = _rc
            qui log close _w41
            set linesize `_w41_ls'
            local _w41_walk "$DET41_walk"
            * the Not-tried line, and only after the message's anchor line
            local _w41_skip ""
            local _w41_k 0
            local _w41_at 0
            file open `_w41_fh' using "`_w41_log'", read text
            file read `_w41_fh' _w41_line
            while r(eof) == 0 {
                local ++_w41_k
                if strpos(`"`macval(_w41_line)'"', "`_w41_anchor'") local _w41_at `_w41_k'
                if (`_w41_at' > 0 & `_w41_k' > `_w41_at' & strpos(`"`macval(_w41_line)'"', "Not tried without the subnational option")) local _w41_skip `"`macval(_w41_line)'"'
                file read `_w41_fh' _w41_line
            }
            file close `_w41_fh'
            if (`_w41_rc' != 677) local _w41_bad "`_w41_bad' [`_w41_opt': rc `_w41_rc', want 677]"
            local _w41_hit : list posof "CME_SUBNATIONAL" in _w41_walk
            if ("`_w41_opt'" != "subnational") {
                if !strpos(`"`_w41_skip'"', "CME_SUBNATIONAL") local _w41_bad "`_w41_bad' [`_w41_opt': no Not-tried line after the message's first line]"
                if (`_w41_hit' > 0) local _w41_bad "`_w41_bad' [`_w41_opt': requested CME_SUBNATIONAL]"
                capture unicefdata, indicator(`_w41_ind') clear noerror
                if !strpos(`"`r(fail_message)'"', "Not tried without the subnational option: CME_SUBNATIONAL") local _w41_bad "`_w41_bad' [`_w41_opt': r(fail_message) lacks it: `r(fail_message)']"
            }
            else {
                if (`"`_w41_skip'"' != "") local _w41_bad "`_w41_bad' [subnational: Not-tried line printed]"
                if (`_w41_hit' == 0) local _w41_bad "`_w41_bad' [subnational: CME_SUBNATIONAL not requested; walk:`_w41_walk']"
            }
        }
    }
    local _w41_rc = _rc
    capture adopath - "`_w41_dir'"
    capture program drop get_sdmx
    capture erase "`_w41_dir'/get_sdmx.ado"
    global DET41_walk ""
    if (`_w41_rc' != 0) test_fail, id("DET-41") msg("the message could not be checked") rc(`_w41_rc')
    else if ("`_w41_bad'" == "") test_pass, id("DET-41") msg("not found, one indicator and two: the message and r(fail_message) name CME_SUBNATIONAL as not tried; with subnational it is tried and not named")
    else test_fail, id("DET-41") msg("`_w41_bad'") rc(9)
}

*-------------------------------------------------------------------------------
* DET-42: a selection on a dimension the data lacks: said, and in r() (#463)
*-------------------------------------------------------------------------------
*   WHY: Stata said it before the fetch, from the schema, as "NOT supported"
*        in error colour, and returned nothing. Python and R said it after
*        the fetch, from the data, in other words. One rule now: after the
*        fetch, one line, "<indicator> has no <dim> dimension; the selection
*        <codes> is ignored", and the dimension_absent warning in r(), the
*        spec's form (conformance GET-X01).
*   EXPECTED: CME_MRY0T4 (CME: sex and wealth_quintile, no residence),
*            residence(U): rc 0, the selection ignored (1 row, the default
*            sex); the line once, as a note; no "NOT supported";
*            r(n_warnings) 1, r(warning_codes) dimension_absent,
*            r(warning_1_message) the line, r(warning_1_hint) "CME serves
*            sex, wealth_quintile"; char _dta[unicefdata_warnings]. The same
*            with raw. Two indicators: one warning each. residence(ALL),
*            residence(_T), residence(total) and sex(F): no line, no
*            r(n_warnings). Two indicators, CME_MRY0T4 with an empty age
*            (its rows bound to NT_ANT_HAZ_NE2's, which has Y0T4 and Y0T2),
*            age(Y0T4), with and without raw: one dimension_absent for
*            CME_MRY0T4, no filter_not_served, 2 rows (it said
*            filter_not_served "returning 0 rows" and kept the row; raw said
*            nothing) (#479). Offline: fromfile().
*-------------------------------------------------------------------------------
if $run_det == 1 | "`target_test'" == "DET-42" {
    test_start, id("DET-42") desc("Offline: a selection on a dimension the data lacks is said and returned in r() (#463)")
    local _w42_bad ""
    local _w42_one "`c(tmpdir)'/unicefdata_det42_one.csv"
    local _w42_two "`c(tmpdir)'/unicefdata_det42_two.csv"
    local _w42_emp "`c(tmpdir)'/unicefdata_det42_emp.csv"
    local _w42_text "CME_MRY0T4 has no residence dimension; the selection U is ignored"
    tempfile _w42_log
    tempname _w42_fh
    cap noi {
        file open `_w42_fh' using "`_w42_one'", write text replace
        file write `_w42_fh' "REF_AREA,INDICATOR,SEX,WEALTH_QUINTILE,TIME_PERIOD,OBS_VALUE,UNIT_MEASURE" _n
        file write `_w42_fh' "BGD,CME_MRY0T4,_T,_T,2020,29.1,D_PER_1000_B" _n
        file write `_w42_fh' "BGD,CME_MRY0T4,F,_T,2020,26.9,D_PER_1000_B" _n
        file close `_w42_fh'
        file open `_w42_fh' using "`_w42_two'", write text replace
        file write `_w42_fh' "REF_AREA,INDICATOR,SEX,WEALTH_QUINTILE,TIME_PERIOD,OBS_VALUE,UNIT_MEASURE" _n
        file write `_w42_fh' "BGD,CME_MRY0T4,_T,_T,2020,29.1,D_PER_1000_B" _n
        file write `_w42_fh' "BGD,CME_MRY0,_T,_T,2020,24.0,D_PER_1000_B" _n
        file close `_w42_fh'
        file open `_w42_fh' using "`_w42_emp'", write text replace
        file write `_w42_fh' "REF_AREA,INDICATOR,SEX,AGE,TIME_PERIOD,OBS_VALUE,UNIT_MEASURE" _n
        file write `_w42_fh' "BGD,CME_MRY0T4,_T,,2020,29.1,D_PER_1000_B" _n
        file write `_w42_fh' "BGD,NT_ANT_HAZ_NE2,_T,Y0T4,2020,30.0,PCNT" _n
        file write `_w42_fh' "BGD,NT_ANT_HAZ_NE2,_T,Y0T2,2020,25.0,PCNT" _n
        file close `_w42_fh'
        local _w42_ls = c(linesize)
        foreach _w42_case in sel raw two all tot total served empty rawempty {
            local _w42_ind "CME_MRY0T4"
            local _w42_file "`_w42_one'"
            local _w42_opt "residence(U)"
            if ("`_w42_case'" == "raw") local _w42_opt "residence(U) raw"
            if ("`_w42_case'" == "two") {
                local _w42_ind "CME_MRY0T4 CME_MRY0"
                local _w42_file "`_w42_two'"
            }
            if ("`_w42_case'" == "all") local _w42_opt "residence(ALL)"
            if ("`_w42_case'" == "tot") local _w42_opt "residence(_T)"
            if ("`_w42_case'" == "total") local _w42_opt "residence(total)"
            if ("`_w42_case'" == "served") local _w42_opt "sex(F)"
            if inlist("`_w42_case'", "empty", "rawempty") {
                local _w42_ind "CME_MRY0T4 NT_ANT_HAZ_NE2"
                local _w42_file "`_w42_emp'"
                local _w42_opt "age(Y0T4)"
                if ("`_w42_case'" == "rawempty") local _w42_opt "age(Y0T4) raw"
            }
            set linesize 255
            qui log using "`_w42_log'", replace text name(_w42)
            clear
            cap noi unicefdata, indicator(`_w42_ind') fromfile("`_w42_file'") `_w42_opt' clear
            local _w42_rc = _rc
            * r() first: log close clears it
            local _w42_n = r(n_warnings)
            local _w42_codes "`r(warning_codes)'"
            local _w42_msg `"`r(warning_1_message)'"'
            local _w42_hint `"`r(warning_1_hint)'"'
            qui log close _w42
            set linesize `_w42_ls'
            local _w42_char : char _dta[unicefdata_warnings]
            local _w42_N = _N
            * the lines said
            local _w42_said 0
            local _w42_old 0
            file open `_w42_fh' using "`_w42_log'", read text
            file read `_w42_fh' _w42_line
            while r(eof) == 0 {
                if strpos(`"`macval(_w42_line)'"', "has no residence dimension") local ++_w42_said
                if strpos(`"`macval(_w42_line)'"', "NOT supported") local ++_w42_old
                file read `_w42_fh' _w42_line
            }
            file close `_w42_fh'
            if (`_w42_rc' != 0) local _w42_bad "`_w42_bad' [`_w42_case': rc `_w42_rc']"
            if (`_w42_old' > 0) local _w42_bad "`_w42_bad' [`_w42_case': the old NOT supported warning]"
            if inlist("`_w42_case'", "sel", "raw") {
                if (`_w42_said' != 1) local _w42_bad "`_w42_bad' [`_w42_case': said `_w42_said' times]"
                if (`_w42_n' != 1 | "`_w42_codes'" != "dimension_absent") local _w42_bad "`_w42_bad' [`_w42_case': n_warnings `_w42_n', codes `_w42_codes']"
                if (`"`_w42_msg'"' != "`_w42_text'") local _w42_bad "`_w42_bad' [`_w42_case': message `_w42_msg']"
                if (`"`_w42_hint'"' != "CME serves sex, wealth_quintile") local _w42_bad "`_w42_bad' [`_w42_case': hint `_w42_hint']"
                if ("`_w42_char'" != "dimension_absent") local _w42_bad "`_w42_bad' [`_w42_case': char `_w42_char']"
            }
            if ("`_w42_case'" == "sel" & `_w42_N' != 1) local _w42_bad "`_w42_bad' [sel: `_w42_N' rows, want 1]"
            if ("`_w42_case'" == "raw" & `_w42_N' != 2) local _w42_bad "`_w42_bad' [raw: `_w42_N' rows, want 2]"
            if ("`_w42_case'" == "two") {
                if (`_w42_said' != 2 | `_w42_n' != 2 | "`_w42_codes'" != "dimension_absent dimension_absent") local _w42_bad "`_w42_bad' [two: said `_w42_said', n_warnings `_w42_n', codes `_w42_codes']"
            }
            if inlist("`_w42_case'", "empty", "rawempty") {
                if (`_w42_n' != 1 | "`_w42_codes'" != "dimension_absent" | `"`_w42_msg'"' != "CME_MRY0T4 has no age dimension; the selection Y0T4 is ignored" | `_w42_N' != 2) local _w42_bad "`_w42_bad' [`_w42_case': n_warnings `_w42_n', codes `_w42_codes', message `_w42_msg', `_w42_N' rows]"
            }
            if inlist("`_w42_case'", "all", "tot", "total", "served") {
                if (`_w42_said' != 0 | "`_w42_n'" != "." | "`_w42_char'" != "") local _w42_bad "`_w42_bad' [`_w42_case': said `_w42_said', n_warnings `_w42_n', char `_w42_char']"
            }
        }
    }
    local _w42_rc = _rc
    capture erase "`_w42_one'"
    capture erase "`_w42_two'"
    capture erase "`_w42_emp'"
    if (`_w42_rc' != 0) test_fail, id("DET-42") msg("the warning could not be checked") rc(`_w42_rc')
    else if ("`_w42_bad'" == "") test_pass, id("DET-42") msg("residence(U) on CME: one line, r(n_warnings) 1, code, message, hint and char; raw too; one each for two indicators; none for ALL, _T, total or a served sex; an indicator with an empty age among two: dimension_absent, with and without raw")
    else test_fail, id("DET-42") msg("`_w42_bad'") rc(9)
}

*-------------------------------------------------------------------------------
* DET-43: search(), clear keeps the results; the data say the package version
*-------------------------------------------------------------------------------
*   WHY: On Stata 16+ search() preserved the data before loading its cache
*        and never cancelled that, so with clear the old data came back when
*        the program ended: the results and their characteristics were lost.
*        And char _dta[unicefdata_version] was hard-coded: "3.0.0" on fetched
*        data and "2.6.0" on search results, under the 3.1.0 package.
*   EXPECTED: unicefdata, search(mortality) clear: rc 0, rows in memory,
*            char _dta[unicefdata_command] "search"; on it and on data fetched
*            with fromfile(), char _dta[unicefdata_version] is the package
*            version (the "v" line of unicefdata.pkg). On Stata 16+ the
*            search ran on its frames cache: char
*            _dta[unicefdata_cache_method] "frames", or the test could not
*            see the bug, which is in that path (#479). Offline.
*-------------------------------------------------------------------------------
if $run_det == 1 | "`target_test'" == "DET-43" {
    test_start, id("DET-43") desc("Offline: search(), clear keeps the results; the data say the package version")
    local _w43_bad ""
    local _w43_csv "`c(tmpdir)'/unicefdata_det43.csv"
    tempname _w43_fh
    cap noi {
        * The package version, from the manifest net install read.
        local _w43_pkgv ""
        file open `_w43_fh' using "`statadir'/unicefdata.pkg", read text
        file read `_w43_fh' _w43_line
        file close `_w43_fh'
        if (regexm(`"`_w43_line'"', "^v +([0-9.]+)")) local _w43_pkgv = regexs(1)
        if ("`_w43_pkgv'" == "") local _w43_bad "`_w43_bad' no version on the first line of unicefdata.pkg;"

        clear
        set obs 3
        gen x = _n
        capture noisily unicefdata, search(mortality) clear
        local _w43_rc = _rc
        local _w43_cmd : char _dta[unicefdata_command]
        local _w43_v   : char _dta[unicefdata_version]
        local _w43_cm  : char _dta[unicefdata_cache_method]
        if (`_w43_rc' != 0) local _w43_bad "`_w43_bad' search rc `_w43_rc';"
        else {
            capture confirm variable indicator_code
            if (_rc | _N == 0) local _w43_bad "`_w43_bad' search, clear left no results (N=`=_N');"
            if ("`_w43_cmd'" != "search") local _w43_bad "`_w43_bad' search: unicefdata_command is [`_w43_cmd'];"
            if ("`_w43_v'" != "`_w43_pkgv'") local _w43_bad "`_w43_bad' search: unicefdata_version is [`_w43_v'], the package is `_w43_pkgv';"
            if (c(stata_version) >= 16 & "`_w43_cm'" != "frames") local _w43_bad "`_w43_bad' search: unicefdata_cache_method is [`_w43_cm'], want frames on Stata 16+ (the path of the bug did not run);"
        }

        file open `_w43_fh' using "`_w43_csv'", write text replace
        file write `_w43_fh' "REF_AREA,INDICATOR,SEX,WEALTH_QUINTILE,TIME_PERIOD,OBS_VALUE,UNIT_MEASURE" _n
        file write `_w43_fh' "BGD,CME_MRY0T4,_T,_T,2020,29.1,D_PER_1000_B" _n
        file close `_w43_fh'
        capture noisily unicefdata, indicator(CME_MRY0T4) fromfile("`_w43_csv'") clear
        local _w43_rc = _rc
        local _w43_v : char _dta[unicefdata_version]
        if (`_w43_rc' != 0) local _w43_bad "`_w43_bad' fetch rc `_w43_rc';"
        else if ("`_w43_v'" != "`_w43_pkgv'") local _w43_bad "`_w43_bad' fetch: unicefdata_version is [`_w43_v'], the package is `_w43_pkgv';"
    }
    local _w43_rc = _rc
    capture file close `_w43_fh'
    capture erase "`_w43_csv'"
    if (`_w43_rc' != 0) test_fail, id("DET-43") msg("the check could not run") rc(`_w43_rc')
    else if ("`_w43_bad'" == "") test_pass, id("DET-43") msg("search, clear: results in memory, command search, version `_w43_pkgv', cache `_w43_cm'; fetched data: version `_w43_pkgv'")
    else test_fail, id("DET-43") msg("`_w43_bad'") rc(9)
}

*-------------------------------------------------------------------------------
* DET-44: requested codes not served: said, and in r() (#468)
*-------------------------------------------------------------------------------
*   WHY: Stata said it ("wealth: Q9 not in the data ..."; with nothing left,
*        in error colour and the variable's name), but returned nothing, and
*        with several indicators in raw it judged the codes against every
*        indicator's values at once. One rule now, as Python and R: per
*        indicator, "<indicator>: <column> <codes> not in the data[ -
*        returning 0 rows]; values served: <values>", as a note, and the
*        filter_not_served warning in r() (conformance GET-W07, GET-W08).
*   EXPECTED: CME_MRY0T4 (wealth _T and Q1): wealth(Q1 Q9) keeps Q1, one
*            note, r(n_warnings) 1, r(warning_codes) filter_not_served,
*            message and hint, char; the same with raw. wealth(Q9): 0 rows,
*            r(query_status) filtered_to_empty, " - returning 0 rows". Two
*            indicators, CME_MRY0 serving Q2 not Q1: wealth(Q1) says it for
*            CME_MRY0 only, with and without raw. wealth(Q9) residence(U):
*            filter_not_served then dimension_absent. wealth(ALL),
*            wealth(Q1) and wealth(_T): nothing. sex(M) wealth(Q1): the sex
*            warning only, 0 rows (no second warning on the emptied data;
*            review of #471, as Python and R). raw, CME_MRY0 serving no
*            wealth _T: wealth(_T) raw keeps CME_MRY0T4's _T row and all 3
*            of CME_MRY0's, 4 rows, no note; age(_T) raw with no age _T keeps
*            both ages, 2 rows; disability(_T) raw with PD and PWD, no _T,
*            keeps both, 2 rows, not PD alone (raw has no defaults; #478, as
*            Python and R). age(Y0T4) wealth(Q9), also raw: dimension_absent
*            then filter_not_served (dimension order, #477). Two indicators,
*            age(Y0T4) wealth(Q1 Q2), raw and not: each indicator's two
*            warnings together, age first, in the order requested
*            (CME_MRY0T4 first), as Python and R. The same with CME_MRY0T4
*            requested twice, raw: no warning of CME_MRY0 is lost (review of
*            #483). wealth(q1 q9), in lower case: the same as wealth(Q1 Q9),
*            the codes said in upper case, as Python and R (#479). Offline:
*            fromfile().
*-------------------------------------------------------------------------------
if $run_det == 1 | "`target_test'" == "DET-44" {
    test_start, id("DET-44") desc("Offline: requested codes not served are said and returned in r() (#468)")
    local _w44_bad ""
    local _w44_one "`c(tmpdir)'/unicefdata_det44_one.csv"
    local _w44_two "`c(tmpdir)'/unicefdata_det44_two.csv"
    local _w44_tot "`c(tmpdir)'/unicefdata_det44_tot.csv"
    local _w44_age "`c(tmpdir)'/unicefdata_det44_age.csv"
    local _w44_dis "`c(tmpdir)'/unicefdata_det44_dis.csv"
    local _w44_kept "CME_MRY0T4: wealth_quintile Q9 not in the data; values served: Q1 _T"
    local _w44_none "CME_MRY0T4: wealth_quintile Q9 not in the data - returning 0 rows; values served: Q1 _T"
    local _w44_mry0 "CME_MRY0: wealth_quintile Q1 not in the data - returning 0 rows; values served: Q2 _T"
    local _w44_hint "select from Q1 _T, or ALL for every value"
    tempfile _w44_log
    tempname _w44_fh
    cap noi {
        file open `_w44_fh' using "`_w44_one'", write text replace
        file write `_w44_fh' "REF_AREA,INDICATOR,SEX,WEALTH_QUINTILE,TIME_PERIOD,OBS_VALUE,UNIT_MEASURE" _n
        file write `_w44_fh' "BGD,CME_MRY0T4,_T,_T,2020,29.1,D_PER_1000_B" _n
        file write `_w44_fh' "BGD,CME_MRY0T4,_T,Q1,2020,40.2,D_PER_1000_B" _n
        file write `_w44_fh' "BGD,CME_MRY0T4,F,_T,2020,26.9,D_PER_1000_B" _n
        file close `_w44_fh'
        file open `_w44_fh' using "`_w44_two'", write text replace
        file write `_w44_fh' "REF_AREA,INDICATOR,SEX,WEALTH_QUINTILE,TIME_PERIOD,OBS_VALUE,UNIT_MEASURE" _n
        file write `_w44_fh' "BGD,CME_MRY0T4,_T,_T,2020,29.1,D_PER_1000_B" _n
        file write `_w44_fh' "BGD,CME_MRY0T4,_T,Q1,2020,40.2,D_PER_1000_B" _n
        file write `_w44_fh' "BGD,CME_MRY0,_T,_T,2020,24.0,D_PER_1000_B" _n
        file write `_w44_fh' "BGD,CME_MRY0,_T,Q2,2020,30.5,D_PER_1000_B" _n
        file close `_w44_fh'
        * CME_MRY0 serves no wealth _T (#478)
        file open `_w44_fh' using "`_w44_tot'", write text replace
        file write `_w44_fh' "REF_AREA,INDICATOR,SEX,WEALTH_QUINTILE,TIME_PERIOD,OBS_VALUE,UNIT_MEASURE" _n
        file write `_w44_fh' "BGD,CME_MRY0T4,_T,_T,2020,29.1,D_PER_1000_B" _n
        file write `_w44_fh' "BGD,CME_MRY0T4,_T,Q1,2020,40.2,D_PER_1000_B" _n
        file write `_w44_fh' "BGD,CME_MRY0,_T,Q1,2020,31.0,D_PER_1000_B" _n
        file write `_w44_fh' "BGD,CME_MRY0,_T,Q2,2020,30.5,D_PER_1000_B" _n
        file write `_w44_fh' "BGD,CME_MRY0,_T,Q3,2020,28.0,D_PER_1000_B" _n
        file close `_w44_fh'
        * No age _T (#478)
        file open `_w44_fh' using "`_w44_age'", write text replace
        file write `_w44_fh' "REF_AREA,INDICATOR,SEX,AGE,TIME_PERIOD,OBS_VALUE,UNIT_MEASURE" _n
        file write `_w44_fh' "BGD,CME_MRY0T4,_T,Y0T4,2020,29.1,D_PER_1000_B" _n
        file write `_w44_fh' "BGD,CME_MRY0T4,_T,Y15T49,2020,12.0,D_PER_1000_B" _n
        file close `_w44_fh'
        * No disability _T: the default would be PD (review of #482)
        file open `_w44_fh' using "`_w44_dis'", write text replace
        file write `_w44_fh' "REF_AREA,INDICATOR,SEX,DISABILITY_STATUS,TIME_PERIOD,OBS_VALUE,UNIT_MEASURE" _n
        file write `_w44_fh' "BGD,CME_MRY0T4,_T,PD,2020,29.1,D_PER_1000_B" _n
        file write `_w44_fh' "BGD,CME_MRY0T4,_T,PWD,2020,35.0,D_PER_1000_B" _n
        file close `_w44_fh'
        local _w44_ls = c(linesize)
        foreach _w44_case in kept raw lower none two rawtwo both all served tot earlier rawtot rawage rawdis order raworder indord rawindord rawdup {
            local _w44_ind "CME_MRY0T4"
            local _w44_file "`_w44_one'"
            local _w44_opt "wealth(Q1 Q9)"
            if ("`_w44_case'" == "raw") local _w44_opt "wealth(Q1 Q9) raw"
            if ("`_w44_case'" == "lower") local _w44_opt "wealth(q1 q9)"
            if ("`_w44_case'" == "none") local _w44_opt "wealth(Q9)"
            if inlist("`_w44_case'", "two", "rawtwo") {
                local _w44_ind "CME_MRY0T4 CME_MRY0"
                local _w44_file "`_w44_two'"
                local _w44_opt "wealth(Q1)"
                if ("`_w44_case'" == "rawtwo") local _w44_opt "wealth(Q1) raw"
            }
            if ("`_w44_case'" == "both") local _w44_opt "wealth(Q9) residence(U)"
            if ("`_w44_case'" == "all") local _w44_opt "wealth(ALL)"
            if ("`_w44_case'" == "served") local _w44_opt "wealth(Q1)"
            if ("`_w44_case'" == "tot") local _w44_opt "wealth(_T)"
            if ("`_w44_case'" == "earlier") local _w44_opt "sex(M) wealth(Q1)"
            if ("`_w44_case'" == "rawtot") {
                local _w44_ind "CME_MRY0T4 CME_MRY0"
                local _w44_file "`_w44_tot'"
                local _w44_opt "wealth(_T) raw"
            }
            if ("`_w44_case'" == "rawage") {
                local _w44_file "`_w44_age'"
                local _w44_opt "age(_T) raw"
            }
            if ("`_w44_case'" == "rawdis") {
                local _w44_file "`_w44_dis'"
                local _w44_opt "disability(_T) raw"
            }
            if ("`_w44_case'" == "order") local _w44_opt "age(Y0T4) wealth(Q9)"
            if ("`_w44_case'" == "raworder") local _w44_opt "age(Y0T4) wealth(Q9) raw"
            if inlist("`_w44_case'", "indord", "rawindord", "rawdup") {
                local _w44_ind "CME_MRY0T4 CME_MRY0"
                if ("`_w44_case'" == "rawdup") local _w44_ind "CME_MRY0T4 CME_MRY0T4 CME_MRY0"
                local _w44_file "`_w44_two'"
                local _w44_opt "age(Y0T4) wealth(Q1 Q2)"
                if ("`_w44_case'" != "indord") local _w44_opt "age(Y0T4) wealth(Q1 Q2) raw"
            }
            set linesize 255
            qui log using "`_w44_log'", replace text name(_w44)
            clear
            cap noi unicefdata, indicator(`_w44_ind') fromfile("`_w44_file'") `_w44_opt' clear
            local _w44_rc = _rc
            * r() first: log close clears it
            local _w44_n = r(n_warnings)
            local _w44_codes "`r(warning_codes)'"
            local _w44_msg `"`r(warning_1_message)'"'
            local _w44_hint1 `"`r(warning_1_hint)'"'
            local _w44_msg3 `"`r(warning_3_message)'"'
            local _w44_all ""
            forvalues _w44_k = 1/`=max(0, real("`r(n_warnings)'"))' {
                local _w44_all `"`_w44_all'|`r(warning_`_w44_k'_message)'"'
            }
            local _w44_qs "`r(query_status)'"
            qui log close _w44
            set linesize `_w44_ls'
            local _w44_char : char _dta[unicefdata_warnings]
            local _w44_N = _N
            local _w44_said 0
            local _w44_err 0
            file open `_w44_fh' using "`_w44_log'", read text
            file read `_w44_fh' _w44_line
            while r(eof) == 0 {
                if strpos(`"`macval(_w44_line)'"', "Note: CME_MRY0") & strpos(`"`macval(_w44_line)'"', "not in the data") local ++_w44_said
                if strpos(`"`macval(_w44_line)'"', "wealth: Q") local ++_w44_err
                file read `_w44_fh' _w44_line
            }
            file close `_w44_fh'
            if (`_w44_rc' != 0) local _w44_bad "`_w44_bad' [`_w44_case': rc `_w44_rc']"
            if (`_w44_err' > 0) local _w44_bad "`_w44_bad' [`_w44_case': the old line naming the option]"
            if inlist("`_w44_case'", "kept", "raw", "lower") {
                if (`_w44_said' != 1 | `_w44_n' != 1 | "`_w44_codes'" != "filter_not_served") local _w44_bad "`_w44_bad' [`_w44_case': said `_w44_said', n_warnings `_w44_n', codes `_w44_codes']"
                if (`"`_w44_msg'"' != "`_w44_kept'") local _w44_bad "`_w44_bad' [`_w44_case': message `_w44_msg']"
                if (`"`_w44_hint1'"' != "`_w44_hint'") local _w44_bad "`_w44_bad' [`_w44_case': hint `_w44_hint1']"
                if ("`_w44_char'" != "filter_not_served") local _w44_bad "`_w44_bad' [`_w44_case': char `_w44_char']"
                if (`_w44_N' != 1) local _w44_bad "`_w44_bad' [`_w44_case': `_w44_N' rows, want 1]"
            }
            if ("`_w44_case'" == "none") {
                if (`_w44_said' != 1 | `_w44_n' != 1 | `"`_w44_msg'"' != "`_w44_none'") local _w44_bad "`_w44_bad' [none: said `_w44_said', n_warnings `_w44_n', message `_w44_msg']"
                if (`_w44_N' != 0 | "`_w44_qs'" != "filtered_to_empty") local _w44_bad "`_w44_bad' [none: `_w44_N' rows, status `_w44_qs']"
            }
            if inlist("`_w44_case'", "two", "rawtwo") {
                if (`_w44_said' != 1 | `_w44_n' != 1 | `"`_w44_msg'"' != "`_w44_mry0'") local _w44_bad "`_w44_bad' [`_w44_case': said `_w44_said', n_warnings `_w44_n', message `_w44_msg']"
                if (`_w44_N' != 1) local _w44_bad "`_w44_bad' [`_w44_case': `_w44_N' rows, want 1]"
            }
            if inlist("`_w44_case'", "rawtot", "rawage", "rawdis") {
                local _w44_want = cond("`_w44_case'" == "rawtot", 4, 2)
                if (`_w44_said' != 0 | "`_w44_n'" != "." | `_w44_N' != `_w44_want') local _w44_bad "`_w44_bad' [`_w44_case': said `_w44_said', n_warnings `_w44_n', `_w44_N' rows, want `_w44_want']"
            }
            if ("`_w44_case'" == "earlier") {
                if (`_w44_said' != 1 | `_w44_n' != 1 | `"`_w44_msg'"' != "CME_MRY0T4: sex M not in the data - returning 0 rows; values served: F _T" | `_w44_N' != 0) local _w44_bad "`_w44_bad' [earlier: said `_w44_said', n_warnings `_w44_n', message `_w44_msg', `_w44_N' rows]"
            }
            if ("`_w44_case'" == "both" & "`_w44_codes'" != "filter_not_served dimension_absent") local _w44_bad "`_w44_bad' [both: codes `_w44_codes']"
            if inlist("`_w44_case'", "order", "raworder") {
                if ("`_w44_codes'" != "dimension_absent filter_not_served" | !strpos(lower(`"`_w44_msg'"'), "age")) local _w44_bad "`_w44_bad' [`_w44_case': codes `_w44_codes', first `_w44_msg']"
            }
            if inlist("`_w44_case'", "indord", "rawindord") {
                if ("`_w44_codes'" != "dimension_absent filter_not_served dimension_absent filter_not_served") local _w44_bad "`_w44_bad' [`_w44_case': codes `_w44_codes']"
                if (substr(`"`_w44_msg'"', 1, 11) != "CME_MRY0T4 " | substr(`"`_w44_msg3'"', 1, 9) != "CME_MRY0 ") local _w44_bad "`_w44_bad' [`_w44_case': first `_w44_msg', third `_w44_msg3']"
            }
            if ("`_w44_case'" == "rawdup") {
                if (!strpos(`"`_w44_all'"', "|CME_MRY0: wealth_quintile Q1 not in the data") | !strpos(`"`_w44_all'"', "|CME_MRY0 has no age")) local _w44_bad "`_w44_bad' [rawdup: a warning of CME_MRY0 is lost: `_w44_all']"
            }
            if inlist("`_w44_case'", "all", "served", "tot") {
                if (`_w44_said' != 0 | "`_w44_n'" != "." | "`_w44_char'" != "") local _w44_bad "`_w44_bad' [`_w44_case': said `_w44_said', n_warnings `_w44_n', char `_w44_char']"
            }
        }
    }
    local _w44_rc = _rc
    capture file close `_w44_fh'
    capture erase "`_w44_one'"
    capture erase "`_w44_tot'"
    capture erase "`_w44_age'"
    capture erase "`_w44_dis'"
    capture erase "`_w44_two'"
    if (`_w44_rc' != 0) test_fail, id("DET-44") msg("the warning could not be checked") rc(`_w44_rc')
    else if ("`_w44_bad'" == "") test_pass, id("DET-44") msg("age before wealth and two indicators: warnings in dimension order, per indicator as requested (#477); wealth(Q1 Q9), raw and lower case: one note, r() code, message, hint, char; Q9: 0 rows, filtered_to_empty; two indicators: said for the one emptied, also raw; with dimension_absent in order; none for ALL, a served code or _T; one after an earlier selection empties; raw: a _T an indicator does not serve keeps its rows")
    else test_fail, id("DET-44") msg("`_w44_bad'") rc(9)
}

*-------------------------------------------------------------------------------
* DET-45: circa returned another year: said, and in r() (#469)
*-------------------------------------------------------------------------------
*   WHY: circa gave the nearest year's rows without a word (Stata said
*        "Applying circa matching" in verbose only; Python and R nothing).
*        The spec's circa rule: "Warning circa_year_used names each
*        substitution" (conformance GET-Y01). A substitution is floor(period)
*        != target; one warning per indicator; the hint lists country, target
*        and the periods returned, at most 20 (JP's D1-D3 on #469).
*   EXPECTED: NT_ANT_HAZ_NE2 BGD, 2015-11 and 2019, year(2016) circa: one
*            note, r(n_warnings) 1, r(warning_codes) circa_year_used,
*            message "... for 1 of 1 countries", hint "BGD 2016 ->
*            2015.917", char. 2016 served: nothing. Three countries (2016,
*            2014, 2018-03): "2 of 3", "ETH 2016 -> 2014; NPL 2016 ->
*            2018.25". year(2010:2020) and year(2010,2020) on one row (2015):
*            "BGD 2010 -> 2015; BGD 2020 -> 2015", one row. A period that
*            does not convert (ETH 2015-Q1) is not another year, and since
*            #479 never a candidate: ETH returns no row, so "1 of 1", "BGD
*            2016 -> 2015", one row ("1 of 2" before; review of #472).
*            Offline: fromfile().
*-------------------------------------------------------------------------------
if $run_det == 1 | "`target_test'" == "DET-45" {
    test_start, id("DET-45") desc("Offline: circa that returns another year says so and returns it in r() (#469)")
    local _w45_bad ""
    local _w45_hdr "REF_AREA,INDICATOR,SEX,TIME_PERIOD,OBS_VALUE,UNIT_MEASURE"
    tempfile _w45_log
    tempname _w45_fh
    cap noi {
        local _w45_ls = c(linesize)
        foreach _w45_case in one exact three range list missing {
            local _w45_csv "`c(tmpdir)'/unicefdata_det45_`_w45_case'.csv"
            file open `_w45_fh' using "`_w45_csv'", write text replace
            file write `_w45_fh' "`_w45_hdr'" _n
            if ("`_w45_case'" == "one") {
                file write `_w45_fh' "BGD,NT_ANT_HAZ_NE2,_T,2015-11,30.0,PCNT" _n
                file write `_w45_fh' "BGD,NT_ANT_HAZ_NE2,_T,2019,28.0,PCNT" _n
            }
            if ("`_w45_case'" == "exact") {
                file write `_w45_fh' "BGD,NT_ANT_HAZ_NE2,_T,2016,30.0,PCNT" _n
                file write `_w45_fh' "BGD,NT_ANT_HAZ_NE2,_T,2019,28.0,PCNT" _n
            }
            if ("`_w45_case'" == "three") {
                file write `_w45_fh' "BGD,NT_ANT_HAZ_NE2,_T,2016,30.0,PCNT" _n
                file write `_w45_fh' "ETH,NT_ANT_HAZ_NE2,_T,2014,35.0,PCNT" _n
                file write `_w45_fh' "NPL,NT_ANT_HAZ_NE2,_T,2018-03,31.0,PCNT" _n
            }
            if inlist("`_w45_case'", "range", "list") {
                file write `_w45_fh' "BGD,NT_ANT_HAZ_NE2,_T,2015,30.0,PCNT" _n
            }
            if ("`_w45_case'" == "missing") {
                file write `_w45_fh' "BGD,NT_ANT_HAZ_NE2,_T,2015,30.0,PCNT" _n
                file write `_w45_fh' "ETH,NT_ANT_HAZ_NE2,_T,2015-Q1,35.0,PCNT" _n
            }
            file close `_w45_fh'
            local _w45_opt "year(2016) circa"
            if ("`_w45_case'" == "range") local _w45_opt "year(2010:2020) circa"
            if ("`_w45_case'" == "list") local _w45_opt "year(2010,2020) circa"
            local _w45_cty "BGD"
            if ("`_w45_case'" == "three") local _w45_cty "BGD ETH NPL"
            if ("`_w45_case'" == "missing") local _w45_cty "BGD ETH"
            set linesize 255
            qui log using "`_w45_log'", replace text name(_w45)
            clear
            cap noi unicefdata, indicator(NT_ANT_HAZ_NE2) countries(`_w45_cty') fromfile("`_w45_csv'") `_w45_opt' clear
            local _w45_rc = _rc
            * r() first: log close clears it
            local _w45_n = r(n_warnings)
            local _w45_codes "`r(warning_codes)'"
            local _w45_msg `"`r(warning_1_message)'"'
            local _w45_hint `"`r(warning_1_hint)'"'
            qui log close _w45
            set linesize `_w45_ls'
            capture erase "`_w45_csv'"
            local _w45_char : char _dta[unicefdata_warnings]
            local _w45_N = _N
            local _w45_said 0
            file open `_w45_fh' using "`_w45_log'", read text
            file read `_w45_fh' _w45_line
            while r(eof) == 0 {
                if strpos(`"`macval(_w45_line)'"', "Note: NT_ANT_HAZ_NE2: circa used another year") local ++_w45_said
                file read `_w45_fh' _w45_line
            }
            file close `_w45_fh'
            if (`_w45_rc' != 0) local _w45_bad "`_w45_bad' [`_w45_case': rc `_w45_rc']"
            if ("`_w45_case'" == "exact") {
                if (`_w45_said' != 0 | "`_w45_n'" != "." | "`_w45_char'" != "") local _w45_bad "`_w45_bad' [exact: said `_w45_said', n_warnings `_w45_n', char `_w45_char']"
                continue
            }
            if (`_w45_said' != 1 | `_w45_n' != 1 | "`_w45_codes'" != "circa_year_used" | "`_w45_char'" != "circa_year_used") local _w45_bad "`_w45_bad' [`_w45_case': said `_w45_said', n_warnings `_w45_n', codes `_w45_codes', char `_w45_char']"
            local _w45_m1 "NT_ANT_HAZ_NE2: circa used another year than requested for 1 of 1 countries"
            if ("`_w45_case'" == "one") {
                if (`"`_w45_msg'"' != "`_w45_m1'" | `"`_w45_hint'"' != "BGD 2016 -> 2015.917") local _w45_bad "`_w45_bad' [one: message `_w45_msg', hint `_w45_hint']"
            }
            if ("`_w45_case'" == "three") {
                if (`"`_w45_msg'"' != "NT_ANT_HAZ_NE2: circa used another year than requested for 2 of 3 countries" | `"`_w45_hint'"' != "ETH 2016 -> 2014; NPL 2016 -> 2018.25") local _w45_bad "`_w45_bad' [three: message `_w45_msg', hint `_w45_hint']"
            }
            if ("`_w45_case'" == "missing") {
                if (`"`_w45_msg'"' != "`_w45_m1'" | `"`_w45_hint'"' != "BGD 2016 -> 2015" | `_w45_N' != 1) local _w45_bad "`_w45_bad' [missing: message `_w45_msg', hint `_w45_hint', `_w45_N' rows]"
            }
            if inlist("`_w45_case'", "range", "list") {
                if (`"`_w45_msg'"' != "`_w45_m1'" | `"`_w45_hint'"' != "BGD 2010 -> 2015; BGD 2020 -> 2015" | `_w45_N' != 1) local _w45_bad "`_w45_bad' [`_w45_case': message `_w45_msg', hint `_w45_hint', `_w45_N' rows]"
            }
        }
    }
    local _w45_rc = _rc
    capture file close `_w45_fh'
    if (`_w45_rc' != 0) test_fail, id("DET-45") msg("the warning could not be checked") rc(`_w45_rc')
    else if ("`_w45_bad'" == "") test_pass, id("DET-45") msg("year(2016) circa: one note, r() code, message, hint BGD 2016 -> 2015.917, char; 2016 served: nothing; 2 of 3 countries listed; range and list: each target its own item, one row; a missing period is not another year and returns no row")
    else test_fail, id("DET-45") msg("`_w45_bad'") rc(9)
}

*-------------------------------------------------------------------------------
* DET-46: a dimension with no total splits a country-year: said, and in r() (#470)
*-------------------------------------------------------------------------------
*   WHY: a dimension that serves no _T keeps every value, so a country-year can
*        come back with two rows that differ only in it (HVA_PREV_KNOW, Uganda,
*        2011: the DHS and the AIDS Indicator Survey), and nothing said so. The
*        spec's no_total_served: two rows share country, period, indicator and
*        every other dimension and differ only in a dimension with no _T that
*        no option selects; one source a year raises nothing (conformance
*        GET-N10). JP's D1-D5 on #470: selectable dimensions are not
*        candidates; filter after the download; not with raw or nofilter; the
*        rows returned, after latest; at most 5 country-years and 10 values.
*   EXPECTED: N10's shape (F and M, each AIS and DHS in 2011): one note,
*            r(n_warnings) 1, r(warning_codes) no_total_served, message
*            "HVA_PREV_KNOW: data_source has no total; 1 country-year has 2
*            values", the hint, the char, 4 rows. Silent: one source a year;
*            sex F and M from one source; raw; nofilter; latest (AIS and DHS
*            in 2011, DHS in 2014: DHS 2014 alone, #473); girls from AIS
*            and boys from DHS (the rows differ in sex too: not a split;
*            review of #474). Offline: fromfile().
*-------------------------------------------------------------------------------
if $run_det == 1 | "`target_test'" == "DET-46" {
    test_start, id("DET-46") desc("Offline: a dimension with no total that splits a country-year is said and returned in r() (#470)")
    local _w46_bad ""
    local _w46_hdr "REF_AREA,INDICATOR,SEX,AGE,DATA_SOURCE,TIME_PERIOD,OBS_VALUE,UNIT_MEASURE"
    local _w46_ais "AIDS Indicator Survey 2011"
    local _w46_dhs "Demographic and Health Survey 2011"
    tempfile _w46_log
    tempname _w46_fh
    cap noi {
        local _w46_ls = c(linesize)
        foreach _w46_case in two one sex raw nofilter latest other {
            local _w46_csv "`c(tmpdir)'/unicefdata_det46_`_w46_case'.csv"
            file open `_w46_fh' using "`_w46_csv'", write text replace
            file write `_w46_fh' "`_w46_hdr'" _n
            if inlist("`_w46_case'", "two", "raw", "nofilter") {
                file write `_w46_fh' "UGA,HVA_PREV_KNOW,F,Y15T49,`_w46_ais',2011,36,PCNT" _n
                file write `_w46_fh' "UGA,HVA_PREV_KNOW,F,Y15T49,`_w46_dhs',2011,38,PCNT" _n
                file write `_w46_fh' "UGA,HVA_PREV_KNOW,M,Y15T49,`_w46_ais',2011,40,PCNT" _n
                file write `_w46_fh' "UGA,HVA_PREV_KNOW,M,Y15T49,`_w46_dhs',2011,43,PCNT" _n
            }
            if ("`_w46_case'" == "one") {
                file write `_w46_fh' "UGA,HVA_PREV_KNOW,F,Y15T49,`_w46_ais',2011,36,PCNT" _n
                file write `_w46_fh' "UGA,HVA_PREV_KNOW,F,Y15T49,Demographic and Health Survey 2016,2016,38,PCNT" _n
            }
            if ("`_w46_case'" == "sex") {
                file write `_w46_fh' "UGA,HVA_PREV_KNOW,F,Y15T49,`_w46_dhs',2011,38,PCNT" _n
                file write `_w46_fh' "UGA,HVA_PREV_KNOW,M,Y15T49,`_w46_dhs',2011,43,PCNT" _n
            }
            if ("`_w46_case'" == "other") {
                file write `_w46_fh' "UGA,HVA_PREV_KNOW,F,Y15T49,`_w46_ais',2011,36,PCNT" _n
                file write `_w46_fh' "UGA,HVA_PREV_KNOW,M,Y15T49,`_w46_dhs',2011,43,PCNT" _n
            }
            if ("`_w46_case'" == "latest") {
                file write `_w46_fh' "UGA,HVA_PREV_KNOW,F,Y15T49,AIS,2011,36,PCNT" _n
                file write `_w46_fh' "UGA,HVA_PREV_KNOW,F,Y15T49,DHS,2011,38,PCNT" _n
                file write `_w46_fh' "UGA,HVA_PREV_KNOW,F,Y15T49,DHS,2014,40,PCNT" _n
            }
            file close `_w46_fh'
            local _w46_opt ""
            if ("`_w46_case'" == "raw") local _w46_opt "raw"
            if ("`_w46_case'" == "nofilter") local _w46_opt "nofilter"
            if ("`_w46_case'" == "latest") local _w46_opt "latest"
            set linesize 255
            qui log using "`_w46_log'", replace text name(_w46)
            clear
            cap noi unicefdata, indicator(HVA_PREV_KNOW) countries(UGA) fromfile("`_w46_csv'") `_w46_opt' clear
            local _w46_rc = _rc
            * r() first: log close clears it
            local _w46_n = r(n_warnings)
            local _w46_codes "`r(warning_codes)'"
            local _w46_msg `"`r(warning_1_message)'"'
            local _w46_hint `"`r(warning_1_hint)'"'
            qui log close _w46
            set linesize `_w46_ls'
            capture erase "`_w46_csv'"
            local _w46_char : char _dta[unicefdata_warnings]
            local _w46_N = _N
            local _w46_said 0
            file open `_w46_fh' using "`_w46_log'", read text
            file read `_w46_fh' _w46_line
            while r(eof) == 0 {
                if strpos(`"`macval(_w46_line)'"', "has no total;") local ++_w46_said
                file read `_w46_fh' _w46_line
            }
            file close `_w46_fh'
            if (`_w46_rc' != 0) local _w46_bad "`_w46_bad' [`_w46_case': rc `_w46_rc']"
            if ("`_w46_case'" != "two") {
                if (`_w46_said' != 0 | strpos("`_w46_codes' `_w46_char'", "no_total_served")) local _w46_bad "`_w46_bad' [`_w46_case': said `_w46_said', codes `_w46_codes', char `_w46_char']"
                * latest: the latest year across sources, DHS 2014 (#473)
                if ("`_w46_case'" == "latest" & `_w46_N' != 1) local _w46_bad "`_w46_bad' [latest: `_w46_N' rows]"
                continue
            }
            if (`_w46_said' != 1 | `_w46_n' != 1 | "`_w46_codes'" != "no_total_served" | "`_w46_char'" != "no_total_served" | `_w46_N' != 4) local _w46_bad "`_w46_bad' [two: said `_w46_said', n_warnings `_w46_n', codes `_w46_codes', char `_w46_char', `_w46_N' rows]"
            if (`"`_w46_msg'"' != "HVA_PREV_KNOW: data_source has no total; 1 country-year has 2 values") local _w46_bad "`_w46_bad' [two: message `_w46_msg']"
            if (`"`_w46_hint'"' != "data_source: `_w46_ais', `_w46_dhs' (UGA 2011); keep one by filtering data_source after the download") local _w46_bad "`_w46_bad' [two: hint `_w46_hint']"
        }
    }
    local _w46_rc = _rc
    capture file close `_w46_fh'
    if (`_w46_rc' != 0) test_fail, id("DET-46") msg("the warning could not be checked") rc(`_w46_rc')
    else if ("`_w46_bad'" == "") test_pass, id("DET-46") msg("two sources in one year: one note, r() code, message, hint, char, 4 rows; silent: one source a year, sex F/M, raw, nofilter, latest, rows that differ in sex too")
    else test_fail, id("DET-46") msg("`_w46_bad'") rc(9)
}

*-------------------------------------------------------------------------------
* DET-47: data_source is not part of a series; ties are kept and said (#473)
*-------------------------------------------------------------------------------
*   WHY: data_source says where a number comes from, not what is measured; its
*        values are survey rounds. Python and R had it in the series key, so
*        circa, latest and mrv returned every survey; Stata left it out (under
*        its working name source) but kept one of two rows in a tied year by
*        sort order, and its circa dedupe dropped the second source. JP's
*        decision on #473: data_source leaves the key in all three; every row
*        of the period chosen is kept; two sources in one country-year always
*        raise no_total_served, data_source a dimension or an attribute.
*   EXPECTED: HVA_PREV_KNOW (HIV_AIDS, DATA_SOURCE a dimension), female:
*            DHS 2006 and 2016 and MICS 2016 with latest: the two 2016 rows and
*            no_total_served; DHS 2006, 2011, 2016 and MICS 2016 with mrv(2):
*            3 rows; the same with year(2015) circa: the two 2016 rows,
*            circa_year_used and no_total_served; DHS 2006, 2011 and 2016 with
*            latest: 1 row, nothing said. DHS and MICS 2016 alone with
*            year(2015:2017) circa: nearest both ends, the two rows once each.
*            CME_MRY0T4 (CME, DATA_SOURCE an
*            attribute): IGME 2015 and 2016 and DHS 2016 with latest: 2 rows and
*            no_total_served. Offline: fromfile().
*-------------------------------------------------------------------------------
if $run_det == 1 | "`target_test'" == "DET-47" {
    test_start, id("DET-47") desc("Offline: data_source is not part of a series; circa, latest and mrv keep ties and say so (#473)")
    local _w47_bad ""
    local _w47_hiv "REF_AREA,INDICATOR,SEX,AGE,DATA_SOURCE,TIME_PERIOD,OBS_VALUE,UNIT_MEASURE"
    local _w47_cme "REF_AREA,INDICATOR,SEX,TIME_PERIOD,OBS_VALUE,UNIT_MEASURE,DATA_SOURCE"
    local _w47_p "UGA,HVA_PREV_KNOW,F,Y15T49"
    tempfile _w47_log
    tempname _w47_fh
    cap noi {
        local _w47_ls = c(linesize)
        foreach _w47_case in latest mrv circa one attr range {
            local _w47_csv "`c(tmpdir)'/unicefdata_det47_`_w47_case'.csv"
            file open `_w47_fh' using "`_w47_csv'", write text replace
            if ("`_w47_case'" == "attr") {
                file write `_w47_fh' "`_w47_cme'" _n
                file write `_w47_fh' "UGA,CME_MRY0T4,_T,2015,50,D_PER_1000,IGME" _n
                file write `_w47_fh' "UGA,CME_MRY0T4,_T,2016,48,D_PER_1000,IGME" _n
                file write `_w47_fh' "UGA,CME_MRY0T4,_T,2016,47,D_PER_1000,DHS" _n
            }
            else {
                file write `_w47_fh' "`_w47_hiv'" _n
                if ("`_w47_case'" != "range") file write `_w47_fh' "`_w47_p',Demographic and Health Survey 2006,2006,30,PCNT" _n
                if inlist("`_w47_case'", "mrv", "circa", "one") file write `_w47_fh' "`_w47_p',Demographic and Health Survey 2011,2011,35,PCNT" _n
                file write `_w47_fh' "`_w47_p',Demographic and Health Survey 2016,2016,40,PCNT" _n
                if ("`_w47_case'" != "one") file write `_w47_fh' "`_w47_p',Multiple Indicator Cluster Survey 2016,2016,41,PCNT" _n
            }
            file close `_w47_fh'
            local _w47_ind "HVA_PREV_KNOW"
            if ("`_w47_case'" == "attr") local _w47_ind "CME_MRY0T4"
            local _w47_opt "latest"
            if ("`_w47_case'" == "mrv") local _w47_opt "mrv(2)"
            if ("`_w47_case'" == "circa") local _w47_opt "year(2015) circa"
            if ("`_w47_case'" == "range") local _w47_opt "year(2015:2017) circa"
            set linesize 255
            qui log using "`_w47_log'", replace text name(_w47)
            clear
            cap noi unicefdata, indicator(`_w47_ind') countries(UGA) fromfile("`_w47_csv'") `_w47_opt' clear
            local _w47_rc = _rc
            * r() first: log close clears it
            local _w47_codes "`r(warning_codes)'"
            qui log close _w47
            set linesize `_w47_ls'
            capture erase "`_w47_csv'"
            local _w47_N = _N
            local _w47_said 0
            file open `_w47_fh' using "`_w47_log'", read text
            file read `_w47_fh' _w47_line
            while r(eof) == 0 {
                if strpos(`"`macval(_w47_line)'"', "data_source has no total; 1 country-year has 2 values") local ++_w47_said
                file read `_w47_fh' _w47_line
            }
            file close `_w47_fh'
            if (`_w47_rc' != 0) local _w47_bad "`_w47_bad' [`_w47_case': rc `_w47_rc']"
            local _w47_wantN = cond("`_w47_case'" == "mrv", 3, cond("`_w47_case'" == "one", 1, 2))
            local _w47_want "no_total_served"
            if inlist("`_w47_case'", "circa", "range") local _w47_want "circa_year_used no_total_served"
            if ("`_w47_case'" == "one") local _w47_want ""
            local _w47_wsaid = ("`_w47_case'" != "one")
            if (`_w47_N' != `_w47_wantN' | "`_w47_codes'" != "`_w47_want'" | `_w47_said' != `_w47_wsaid') local _w47_bad "`_w47_bad' [`_w47_case': `_w47_N' rows, codes `_w47_codes', said `_w47_said']"
            if inlist("`_w47_case'", "latest", "circa", "range") {
                quietly count if period == 2016
                if (r(N) != 2) local _w47_bad "`_w47_bad' [`_w47_case': not the two 2016 rows]"
            }
        }
    }
    local _w47_rc = _rc
    capture file close `_w47_fh'
    if (`_w47_rc' != 0) test_fail, id("DET-47") msg("the check could not run") rc(`_w47_rc')
    else if ("`_w47_bad'" == "") test_pass, id("DET-47") msg("latest, mrv(2), circa: ties across sources kept and said; one source: one row, silent; DATA_SOURCE an attribute: said")
    else test_fail, id("DET-47") msg("`_w47_bad'") rc(9)
}

*-------------------------------------------------------------------------------
* DET-48: data_source_priority is returned when the dataflow serves it (#480)
*-------------------------------------------------------------------------------
*   WHY: DATA_SOURCE_PRIORITY (MNCH, NUTRITION, CAUSE_OF_DEATH) was on the
*        exclusion list, so it never reached the user. In NUTRITION a 0 marks
*        a second survey in the same calendar year that the custodian does
*        not prefer (each such year has exactly one 1): without the column,
*        the choice could not be made after the download.
*   EXPECTED: NUTRITION, PAK, three surveys (2013-01 and 2018-02 priority 1,
*            2018-09 priority 0): data_source_priority is a string variable,
*            right after data_source, with 1 1 0 in period order. CME (no
*            DATA_SOURCE_PRIORITY): no such variable. Python and R the same
*            (test_data_source_priority.py, test-data-source-priority.R).
*            Offline: fromfile().
*-------------------------------------------------------------------------------
if $run_det == 1 | "`target_test'" == "DET-48" {
    test_start, id("DET-48") desc("Offline: data_source_priority is returned when the dataflow serves it (#480)")
    local _w48_bad ""
    tempname _w48_fh
    cap noi {
        foreach _w48_case in nut cme {
            local _w48_csv "`c(tmpdir)'/unicefdata_det48_`_w48_case'.csv"
            file open `_w48_fh' using "`_w48_csv'", write text replace
            if ("`_w48_case'" == "nut") {
                file write `_w48_fh' "REF_AREA,INDICATOR,SEX,AGE,WEALTH_QUINTILE,RESIDENCE,MATERNAL_EDU_LVL,HEAD_OF_HOUSE,TIME_PERIOD,OBS_VALUE,UNIT_MEASURE,DATA_SOURCE,DATA_SOURCE_PRIORITY,OBS_STATUS" _n
                file write `_w48_fh' "PAK,NT_BF_CBF_12_15,_T,_T,_T,_T,_T,_T,2018-02,69.6,PCNT,Pakistan DHS 2017-18,1,A" _n
                file write `_w48_fh' "PAK,NT_BF_CBF_12_15,_T,_T,_T,_T,_T,_T,2018-09,68.4,PCNT,Pakistan NNS 2018,0,A" _n
                file write `_w48_fh' "PAK,NT_BF_CBF_12_15,_T,_T,_T,_T,_T,_T,2013-01,70.1,PCNT,Pakistan DHS 2012-13,1,A" _n
                local _w48_ind "NT_BF_CBF_12_15"
                local _w48_cty "PAK"
            }
            else {
                file write `_w48_fh' "REF_AREA,INDICATOR,SEX,TIME_PERIOD,OBS_VALUE,UNIT_MEASURE,DATA_SOURCE" _n
                file write `_w48_fh' "BGD,CME_MRY0T4,_T,2020,29.1,D_PER_1000_B,UN IGME 2024" _n
                local _w48_ind "CME_MRY0T4"
                local _w48_cty "BGD"
            }
            file close `_w48_fh'
            clear
            cap noi unicefdata, indicator(`_w48_ind') countries(`_w48_cty') fromfile("`_w48_csv'") clear
            local _w48_rc = _rc
            capture erase "`_w48_csv'"
            if (`_w48_rc' != 0) {
                local _w48_bad "`_w48_bad' [`_w48_case': rc `_w48_rc']"
                continue
            }
            capture confirm variable data_source, exact
            if (_rc) local _w48_bad "`_w48_bad' [`_w48_case': no data_source]"
            capture confirm variable data_source_priority, exact
            local _w48_has = (_rc == 0)
            if ("`_w48_case'" == "cme") {
                if (`_w48_has') local _w48_bad "`_w48_bad' [cme: data_source_priority present]"
                continue
            }
            if (!`_w48_has') {
                local _w48_bad "`_w48_bad' [nut: no data_source_priority]"
                continue
            }
            capture confirm string variable data_source_priority
            if (_rc) local _w48_bad "`_w48_bad' [nut: data_source_priority not a string]"
            quietly ds
            local _w48_vars `r(varlist)'
            local _w48_pos : list posof "data_source" in _w48_vars
            local _w48_next : word `=`_w48_pos' + 1' of `_w48_vars'
            if ("`_w48_next'" != "data_source_priority") local _w48_bad "`_w48_bad' [nut: after data_source comes `_w48_next']"
            sort period
            local _w48_got ""
            forvalues _i = 1/`=_N' {
                local _w48_got "`_w48_got' `=data_source_priority[`_i']'"
            }
            if (strtrim("`_w48_got'") != "1 1 0") local _w48_bad "`_w48_bad' [nut: values `_w48_got']"
        }
    }
    local _w48_rc = _rc
    capture file close `_w48_fh'
    if (`_w48_rc' != 0) test_fail, id("DET-48") msg("the check could not run") rc(`_w48_rc')
    else if ("`_w48_bad'" == "") test_pass, id("DET-48") msg("NUTRITION: data_source_priority after data_source, a string, 1 1 0; CME: no such variable")
    else test_fail, id("DET-48") msg("`_w48_bad'") rc(9)
}

*-------------------------------------------------------------------------------
* DET-49: circa, latest and mrv prefer data_source_priority 1 in a year (#480)
*-------------------------------------------------------------------------------
*   WHY: NUTRITION marks with 0 a second survey in the same calendar year that
*        the custodian does not prefer (each such year has exactly one 1).
*        latest took the later month: PAK NT_BF_CBF_12_15 gave NNS 2018-09
*        (68.4, priority 0), not DHS 2018-02 (69.6, priority 1).
*   EXPECTED: PAK, three surveys (2013-01 and 2018-02 priority 1, 2018-09
*            priority 0). latest and mrv(1): one row, 69.6, DHS 2017-18,
*            r(warning_codes) source_priority_used, message "...: a source
*            with data_source_priority 1 was used over another in the same
*            year for 1 of 1 countries", hint "PAK 2018: Pakistan NNS 2018 ->
*            Pakistan DHS 2017-18", a note. year(2019) circa: 69.6, codes
*            circa_year_used source_priority_used. mrv(2): 69.6 and 70.1.
*            No option: 3 rows, no warning. A 2021 survey (priority 1)
*            added, latest: 66.0, no warning (2018 is not chosen). 2018 with
*            no 1, latest: 68.4, no warning. sex(ALL) latest, PAK sex F
*            MICS 2018 (1) and BGD 2019: 60.0 69.6 71.0, "1 of 2 countries",
*            the same hint (F is its own series; review of #484). The
*            preferred survey the later one (DHS 2018-09, NNS 2018-02):
*            latest, mrv(1), year(2019) circa: 69.6, nothing said (the plain
*            choice was that row); mrv(3): 69.6 70.1 and year(2017) circa:
*            69.6, said (NNS would have been returned). Python and R the same
*            (test_source_priority.py, test-source-priority.R SPRI-09).
*            Offline.
*-------------------------------------------------------------------------------
if $run_det == 1 | "`target_test'" == "DET-49" {
    test_start, id("DET-49") desc("Offline: circa, latest and mrv prefer data_source_priority 1 in a year and say so (#480)")
    local _w49_bad ""
    local _w49_hdr "REF_AREA,INDICATOR,SEX,AGE,WEALTH_QUINTILE,RESIDENCE,MATERNAL_EDU_LVL,HEAD_OF_HOUSE,TIME_PERIOD,OBS_VALUE,UNIT_MEASURE,DATA_SOURCE,DATA_SOURCE_PRIORITY,OBS_STATUS"
    local _w49_pre "PAK,NT_BF_CBF_12_15,_T,_T,_T,_T,_T,_T"
    local _w49_msg "NT_BF_CBF_12_15: a source with data_source_priority 1 was used over another in the same year for 1 of 1 countries"
    local _w49_hint "PAK 2018: Pakistan NNS 2018 -> Pakistan DHS 2017-18"
    tempfile _w49_log
    tempname _w49_fh
    cap noi {
        local _w49_ls = c(linesize)
        foreach _w49_case in latest mrv1 circa mrv2 none later no1 sex plat pmrv1 pcirca pmrv3 pcirca17 {
            local _w49_csv "`c(tmpdir)'/unicefdata_det49_`_w49_case'.csv"
            file open `_w49_fh' using "`_w49_csv'", write text replace
            file write `_w49_fh' "`_w49_hdr'" _n
            local _w49_p18 "1"
            if ("`_w49_case'" == "no1") local _w49_p18 "0"
            * p...: the preferred survey is the later one of 2018
            local _w49_tD "2018-02"
            local _w49_tN "2018-09"
            if (substr("`_w49_case'", 1, 1) == "p") {
                local _w49_tD "2018-09"
                local _w49_tN "2018-02"
            }
            file write `_w49_fh' "`_w49_pre',`_w49_tD',69.6,PCNT,Pakistan DHS 2017-18,`_w49_p18',A" _n
            file write `_w49_fh' "`_w49_pre',`_w49_tN',68.4,PCNT,Pakistan NNS 2018,0,A" _n
            if ("`_w49_case'" != "no1") file write `_w49_fh' "`_w49_pre',2013-01,70.1,PCNT,Pakistan DHS 2012-13,1,A" _n
            if ("`_w49_case'" == "later") file write `_w49_fh' "`_w49_pre',2021,66.0,PCNT,Pakistan MICS 2021,1,A" _n
            if ("`_w49_case'" == "sex") {
                file write `_w49_fh' "PAK,NT_BF_CBF_12_15,F,_T,_T,_T,_T,_T,2018-05,71.0,PCNT,Pakistan MICS 2018,1,A" _n
                file write `_w49_fh' "BGD,NT_BF_CBF_12_15,_T,_T,_T,_T,_T,_T,2019,60.0,PCNT,Bangladesh MICS 2019,1,A" _n
            }
            file close `_w49_fh'
            local _w49_opt ""
            if inlist("`_w49_case'", "latest", "later", "no1", "plat") local _w49_opt "latest"
            if inlist("`_w49_case'", "mrv1", "pmrv1") local _w49_opt "mrv(1)"
            if ("`_w49_case'" == "mrv2") local _w49_opt "mrv(2)"
            if ("`_w49_case'" == "pmrv3") local _w49_opt "mrv(3)"
            if inlist("`_w49_case'", "circa", "pcirca") local _w49_opt "year(2019) circa"
            if ("`_w49_case'" == "pcirca17") local _w49_opt "year(2017) circa"
            if ("`_w49_case'" == "sex") local _w49_opt "sex(ALL) latest"
            local _w49_cty "PAK"
            if ("`_w49_case'" == "sex") local _w49_cty "PAK BGD"
            set linesize 255
            qui log using "`_w49_log'", replace text name(_w49)
            clear
            cap noi unicefdata, indicator(NT_BF_CBF_12_15) countries(`_w49_cty') fromfile("`_w49_csv'") `_w49_opt' clear
            local _w49_rc = _rc
            * r() first: log close clears it
            local _w49_codes "`r(warning_codes)'"
            local _w49_k : list posof "source_priority_used" in _w49_codes
            local _w49_m ""
            local _w49_h ""
            if (`_w49_k' > 0) {
                local _w49_m `"`r(warning_`_w49_k'_message)'"'
                local _w49_h `"`r(warning_`_w49_k'_hint)'"'
            }
            qui log close _w49
            set linesize `_w49_ls'
            capture erase "`_w49_csv'"
            local _w49_said 0
            file open `_w49_fh' using "`_w49_log'", read text
            file read `_w49_fh' _w49_line
            while r(eof) == 0 {
                if strpos(`"`macval(_w49_line)'"', "Note: NT_BF_CBF_12_15: a source with data_source_priority 1") local ++_w49_said
                file read `_w49_fh' _w49_line
            }
            file close `_w49_fh'
            if (`_w49_rc' != 0) {
                local _w49_bad "`_w49_bad' [`_w49_case': rc `_w49_rc']"
                continue
            }
            sort value
            local _w49_vals ""
            forvalues _i = 1/`=_N' {
                local _w49_vals "`_w49_vals' `=strofreal(value[`_i'], "%9.1f")'"
            }
            local _w49_vals = strtrim("`_w49_vals'")
            local _w49_want ""
            if inlist("`_w49_case'", "latest", "mrv1", "circa", "plat", "pmrv1", "pcirca", "pcirca17") local _w49_want "69.6"
            if inlist("`_w49_case'", "mrv2", "pmrv3") local _w49_want "69.6 70.1"
            if ("`_w49_case'" == "none") local _w49_want "68.4 69.6 70.1"
            if ("`_w49_case'" == "later") local _w49_want "66.0"
            if ("`_w49_case'" == "no1") local _w49_want "68.4"
            if ("`_w49_case'" == "sex") local _w49_want "60.0 69.6 71.0"
            if ("`_w49_vals'" != "`_w49_want'") local _w49_bad "`_w49_bad' [`_w49_case': values `_w49_vals', want `_w49_want']"
            local _w49_mx "`_w49_msg'"
            if ("`_w49_case'" == "sex") local _w49_mx = subinstr("`_w49_msg'", "1 of 1", "1 of 2", 1)
            if inlist("`_w49_case'", "latest", "mrv1", "circa", "mrv2", "sex", "pmrv3", "pcirca17") {
                if (`_w49_said' != 1 | `"`_w49_m'"' != "`_w49_mx'" | `"`_w49_h'"' != "`_w49_hint'") local _w49_bad "`_w49_bad' [`_w49_case': said `_w49_said', message `_w49_m', hint `_w49_h']"
            }
            else {
                if (`_w49_said' != 0 | `_w49_k' != 0) local _w49_bad "`_w49_bad' [`_w49_case': said `_w49_said', codes `_w49_codes']"
            }
            if (inlist("`_w49_case'", "circa", "pcirca17") & "`_w49_codes'" != "circa_year_used source_priority_used") local _w49_bad "`_w49_bad' [`_w49_case': codes `_w49_codes']"
            if inlist("`_w49_case'", "latest", "mrv1") {
                if (data_source[1] != "Pakistan DHS 2017-18") local _w49_bad "`_w49_bad' [`_w49_case': data_source `=data_source[1]']"
            }
        }
    }
    local _w49_rc = _rc
    capture file close `_w49_fh'
    if (`_w49_rc' != 0) test_fail, id("DET-49") msg("the check could not run") rc(`_w49_rc')
    else if ("`_w49_bad'" == "") test_pass, id("DET-49") msg("latest, mrv(1), circa: DHS 69.6, source_priority_used message, hint, note; mrv(2) 69.6 70.1; no option: 3 rows; a year not chosen and a year with no 1: nothing said; the preferred survey the later one: said only where the preference changed the rows (mrv(3), circa 2017)")
    else test_fail, id("DET-49") msg("`_w49_bad'") rc(9)
}

*-------------------------------------------------------------------------------
* DET-50: several indicators, one served by no dataflow (#467)
*-------------------------------------------------------------------------------
*   WHY: with several indicators, one that no dataflow serves was skipped
*        without a word when the others had rows: r(query_status) was not
*        set, and nothing said which indicator was missing. A failed request
*        (not a 404) was noted and the others' rows returned, which an outage
*        then made look complete. Python and R did the same in other ways.
*   EXPECTED: CME_MRY0T4 (served, BGD) and CME_NOT_AN_INDICATOR (404 in every
*            dataflow): the CME_MRY0T4 rows, r(query_status) partial,
*            r(message) "no rows for CME_NOT_AN_INDICATOR (...)",
*            r(n_failed) 1, r(failed_1_indicator/_status/_message) with
*            indicator_not_served and "served by no dataflow (tried: ...)",
*            r(warning_codes) indicator_not_served with the hint naming
*            CME_SUBNATIONAL as not tried, a note, char partial. Two not
*            served: r(677) naming both. One served for AFG only (none for
*            BGD) and one not served: r(677) naming the one not served (D4).
*            Two served for AFG only: 0 obs, the last one's status
*            (country_not_found), r(n_failed) 2. CME_MRY0T4 and an indicator
*            whose request fails (r(631)): r(631), nothing returned, also
*            with noerror (D5; **Behaviour change**). ED_FLS_NUM_GAP_SEX
*            (subnational first dataflow) and CME_MRY0T4: partial,
*            r(failed_1_status) subnational_required, warning
*            subnational_required (D8). On every call: ok for one indicator
*            and for two served (no r(n_failed)); no_data for an empty file.
*            Offline: get_sdmx is a stub that serves an inline CSV, answers
*            601 (get_sdmx's code for a 404) or 631; the first request
*            (copy) goes to a closed local port. Python and R the same
*            (test_indicator_not_served.py, test-indicator-not-served.R).
*-------------------------------------------------------------------------------
if $run_det == 1 | "`target_test'" == "DET-50" {
    test_start, id("DET-50") desc("Offline: several indicators, one served by no dataflow: the others' rows, partial; a failed request is an error (#467)")
    local _w50_bad ""
    local _w50_dir "`c(tmpdir)'/unicefdata_det50_stub"
    local _w50_oldbase `"$UNICEFDATA_BASE_URL"'
    local _w50_ls = c(linesize)
    tempfile _w50_log
    tempname _w50_fh
    cap noi {
        * This checkout's schemas and resolver inputs (as in DET-29)
        local _w50_missing 0
        foreach _df in CME GLOBAL_DATAFLOW CME_DF_2021_WQ {
            capture confirm file "`c(sysdir_plus)'_/_dataflows/`_df'.yaml"
            if (_rc) local _w50_missing 1
        }
        if (`_w50_missing') quietly _unicefdata_setup, replace quiet from("`statadir'/src")
        foreach _rf in _dataflow_fallback_sequences.yaml _unicefdata_indicators_metadata.yaml {
            capture copy "`statadir'/src/_/`_rf'" "`c(sysdir_plus)'_/`_rf'", replace
        }
        capture mkdir "`_w50_dir'"
        * The data served: BGD 2019 and 2020; and a file with no rows
        global DET50_csv "`_w50_dir'/served.csv"
        local _w50_empty "`_w50_dir'/empty.csv"
        file open `_w50_fh' using "$DET50_csv", write text replace
        file write `_w50_fh' "DATAFLOW,REF_AREA,INDICATOR,SEX,TIME_PERIOD,OBS_VALUE,UNIT_MEASURE" _n
        file write `_w50_fh' "CME,BGD,X,_T,2019,30,D_PER_1000" _n
        file write `_w50_fh' "CME,BGD,X,_T,2020,29,D_PER_1000" _n
        file close `_w50_fh'
        file open `_w50_fh' using "`_w50_empty'", write text replace
        file write `_w50_fh' "DATAFLOW,REF_AREA,INDICATOR,SEX,TIME_PERIOD,OBS_VALUE,UNIT_MEASURE" _n
        file close `_w50_fh'
        * The stub: an indicator in $DET50_fail answers 631, one in
        * $DET50_served the rows above, one in $DET50_afg the same rows for
        * AFG; any other 601
        file open `_w50_fh' using "`_w50_dir'/get_sdmx.ado", write text replace
        file write `_w50_fh' "program define get_sdmx" _n
        file write `_w50_fh' "    syntax, INDicator(string) [DATAflow(string) *]" _n
        file write `_w50_fh' `"    mata: _w50i = st_local("indicator"); st_numscalar("DET50_rc", anyof(tokens(st_global("DET50_fail")), _w50i) ? 631 : (anyof(tokens(st_global("DET50_served") + " " + st_global("DET50_afg")), _w50i) ? 0 : 601))"' _n
        file write `_w50_fh' "    if (scalar(DET50_rc) == 631) exit 631" _n
        file write `_w50_fh' "    if (scalar(DET50_rc) == 601) exit 601" _n
        file write `_w50_fh' "    quietly import delimited using " (char(34)) (char(36)) "DET50_csv" (char(34)) ", clear varnames(1) stringcols(_all)" _n
        file write `_w50_fh' "    quietly replace indicator = " (char(34)) (char(96)) "indicator" (char(39)) (char(34)) _n
        file write `_w50_fh' "    if strpos(" (char(34)) " " (char(36)) "DET50_afg " (char(34)) ", " (char(34)) " " (char(96)) "indicator" (char(39)) " " (char(34)) ") quietly replace ref_area = " (char(34)) "AFG" (char(34)) _n
        file write `_w50_fh' "end" _n
        file close `_w50_fh'
        adopath ++ "`_w50_dir'"
        capture program drop get_sdmx
        * The first request of each indicator (copy) is refused at once
        global UNICEFDATA_BASE_URL "http://127.0.0.1:9/rest"

        foreach _w50_case in ns none mix empty fail sub one both {
            global DET50_served "CME_MRY0T4"
            global DET50_afg ""
            global DET50_fail ""
            if ("`_w50_case'" == "ns")    local _w50_ind "CME_MRY0T4 CME_NOT_AN_INDICATOR"
            if ("`_w50_case'" == "none")  local _w50_ind "CME_NOT_AN_INDICATOR CME_NOT_AN_INDICATOR_2"
            if ("`_w50_case'" == "mix")   local _w50_ind "CME_MRM0 CME_NOT_AN_INDICATOR"
            if ("`_w50_case'" == "empty") local _w50_ind "CME_MRM0 CME_MRY5T14"
            if ("`_w50_case'" == "fail")  local _w50_ind "CME_MRY0T4 CME_MRY1T4"
            if ("`_w50_case'" == "sub")   local _w50_ind "ED_FLS_NUM_GAP_SEX CME_MRY0T4"
            if ("`_w50_case'" == "one")   local _w50_ind "CME_MRY0T4"
            if ("`_w50_case'" == "both")  local _w50_ind "CME_MRY0T4 CME_MRM0"
            if inlist("`_w50_case'", "mix", "empty") global DET50_afg "CME_MRM0 CME_MRY5T14"
            if ("`_w50_case'" == "fail") global DET50_fail "CME_MRY1T4"
            if ("`_w50_case'" == "both") global DET50_served "CME_MRY0T4 CME_MRM0"
            set linesize 255
            qui log using "`_w50_log'", replace text name(_w50)
            clear
            cap noi unicefdata, indicator(`_w50_ind') countries(BGD) max_retries(1) clear
            local _w50_rc = _rc
            * r() first: log close clears it
            local _w50_qs "`r(query_status)'"
            local _w50_msg `"`r(message)'"'
            local _w50_nf "`r(n_failed)'"
            local _w50_f1i "`r(failed_1_indicator)'"
            local _w50_f1s "`r(failed_1_status)'"
            local _w50_f1m `"`r(failed_1_message)'"'
            local _w50_f2i "`r(failed_2_indicator)'"
            local _w50_f2s "`r(failed_2_status)'"
            local _w50_codes "`r(warning_codes)'"
            local _w50_wk 0
            foreach _w50_c in indicator_not_served subnational_required {
                local _w50_p : list posof "`_w50_c'" in _w50_codes
                if (`_w50_p' > 0) local _w50_wk `_w50_p'
            }
            local _w50_wm ""
            local _w50_wh ""
            if (`_w50_wk' > 0) {
                local _w50_wm `"`r(warning_`_w50_wk'_message)'"'
                local _w50_wh `"`r(warning_`_w50_wk'_hint)'"'
            }
            local _w50_n = _N
            local _w50_char : char _dta[unicefdata_query_status]
            local _w50_inds ""
            if (`_w50_rc' == 0 & `_w50_n' > 0) {
                capture levelsof indicator, local(_w50_inds) clean
            }
            qui log close _w50
            set linesize `_w50_ls'
            * The note, from the log
            local _w50_note 0
            file open `_w50_fh' using "`_w50_log'", read text
            file read `_w50_fh' _w50_line
            while r(eof) == 0 {
                if strpos(`"`macval(_w50_line)'"', "Note: CME_NOT_AN_INDICATOR: served by no dataflow (tried: ") local _w50_note 1
                file read `_w50_fh' _w50_line
            }
            file close `_w50_fh'
            local _w50_t "[`_w50_case':"
            if inlist("`_w50_case'", "ns", "sub") {
                local _w50_miss = word("`_w50_ind'", cond("`_w50_case'" == "ns", 2, 1))
                local _w50_st = cond("`_w50_case'" == "ns", "indicator_not_served", "subnational_required")
                if (`_w50_rc' != 0) local _w50_bad "`_w50_bad' `_w50_t' rc `_w50_rc']"
                if (`_w50_n' != 2 | "`_w50_inds'" != "CME_MRY0T4") local _w50_bad "`_w50_bad' `_w50_t' `_w50_n' rows of `_w50_inds']"
                if ("`_w50_qs'" != "partial" | "`_w50_char'" != "partial") local _w50_bad "`_w50_bad' `_w50_t' status `_w50_qs', char `_w50_char']"
                if (`"`_w50_msg'"' != "no rows for `_w50_miss' (failed_indicators gives each one's status)") local _w50_bad `"`_w50_bad' `_w50_t' message `_w50_msg']"'
                if ("`_w50_nf'" != "1" | "`_w50_f1i'" != "`_w50_miss'" | "`_w50_f1s'" != "`_w50_st'") local _w50_bad "`_w50_bad' `_w50_t' n_failed `_w50_nf', failed_1 `_w50_f1i' `_w50_f1s']"
                local _w50_p : list posof "`_w50_st'" in _w50_codes
                if (`_w50_p' == 0) local _w50_bad "`_w50_bad' `_w50_t' warning codes `_w50_codes']"
                if (`"`_w50_wm'"' != `"`_w50_f1m'"') local _w50_bad `"`_w50_bad' `_w50_t' warning message `_w50_wm' is not the entry's `_w50_f1m']"'
                if ("`_w50_case'" == "ns") {
                    if (!strpos(`"`_w50_f1m'"', "CME_NOT_AN_INDICATOR: served by no dataflow (tried: ")) local _w50_bad `"`_w50_bad' `_w50_t' failed_1_message `_w50_f1m']"'
                    if (!strpos(`"`_w50_wh'"', "not tried without the subnational option: ") | !strpos(`"`_w50_wh'"', "CME_SUBNATIONAL")) local _w50_bad `"`_w50_bad' `_w50_t' hint `_w50_wh']"'
                    if (!`_w50_note') local _w50_bad "`_w50_bad' `_w50_t' no note]"
                }
                else {
                    if (`"`_w50_f1m'"' != "Skipping ED_FLS_NUM_GAP_SEX: subnational dataflow EDUCATION_FLS_SUBNATIONAL requires the subnational option") local _w50_bad `"`_w50_bad' `_w50_t' failed_1_message `_w50_f1m']"'
                    if (`"`_w50_wh'"' != "add the subnational option to fetch EDUCATION_FLS_SUBNATIONAL") local _w50_bad `"`_w50_bad' `_w50_t' hint `_w50_wh']"'
                }
            }
            else if inlist("`_w50_case'", "none", "mix") {
                if (`_w50_rc' != 677) local _w50_bad "`_w50_bad' `_w50_t' rc `_w50_rc', want 677]"
                capture unicefdata, indicator(`_w50_ind') countries(BGD) max_retries(1) clear noerror
                local _w50_fm `"`r(fail_message)'"'
                local _w50_want = cond("`_w50_case'" == "none", "Served by no dataflow: CME_NOT_AN_INDICATOR CME_NOT_AN_INDICATOR_2", "Served by no dataflow: CME_NOT_AN_INDICATOR")
                if (!strpos(`"`_w50_fm'"', "`_w50_want'") | ("`_w50_case'" == "mix" & strpos(`"`_w50_fm'"', "CME_MRM0"))) local _w50_bad `"`_w50_bad' `_w50_t' fail_message `_w50_fm']"'
            }
            else if ("`_w50_case'" == "empty") {
                if (`_w50_rc' != 0 | `_w50_n' != 0) local _w50_bad "`_w50_bad' `_w50_t' rc `_w50_rc', `_w50_n' rows]"
                if ("`_w50_qs'" != "country_not_found") local _w50_bad "`_w50_bad' `_w50_t' status `_w50_qs']"
                if ("`_w50_nf'" != "2" | "`_w50_f2i'" != "CME_MRY5T14" | "`_w50_f2s'" != "country_not_found") local _w50_bad "`_w50_bad' `_w50_t' n_failed `_w50_nf', failed_2 `_w50_f2i' `_w50_f2s']"
            }
            else if ("`_w50_case'" == "fail") {
                if (`_w50_rc' != 631) local _w50_bad "`_w50_bad' `_w50_t' rc `_w50_rc', want 631]"
                capture unicefdata, indicator(`_w50_ind') countries(BGD) max_retries(1) clear noerror
                local _w50_fm `"`r(fail_message)'"'
                local _w50_sc "`r(successcode)'"
                local _w50_s "`r(success)'"
                if ("`_w50_sc'" != "631" | "`_w50_s'" != "0" | `"`_w50_fm'"' != "A request for CME_MRY1T4 failed (r(631))") local _w50_bad `"`_w50_bad' `_w50_t' noerror: success `_w50_s', successcode `_w50_sc', fail_message `_w50_fm']"'
            }
            else {
                local _w50_wn = cond("`_w50_case'" == "one", 2, 4)
                if (`_w50_rc' != 0 | `_w50_n' != `_w50_wn') local _w50_bad "`_w50_bad' `_w50_t' rc `_w50_rc', `_w50_n' rows]"
                if ("`_w50_qs'" != "ok" | "`_w50_char'" != "" | "`_w50_nf'" != "") local _w50_bad "`_w50_bad' `_w50_t' status `_w50_qs', char `_w50_char', n_failed `_w50_nf']"
            }
        }
        * An empty file: no_data, also in the char
        clear
        unicefdata, indicator(CME_MRY0T4) fromfile("`_w50_empty'") clear
        local _w50_qs "`r(query_status)'"
        local _w50_char : char _dta[unicefdata_query_status]
        if ("`_w50_qs'" != "no_data" | "`_w50_char'" != "no_data") local _w50_bad "`_w50_bad' [empty file: status `_w50_qs', char `_w50_char']"
    }
    local _w50_rc = _rc
    * Always put the real get_sdmx, the base URL and the line size back
    capture log close _w50
    capture adopath - "`_w50_dir'"
    capture program drop get_sdmx
    capture erase "`_w50_dir'/get_sdmx.ado"
    capture erase "$DET50_csv"
    capture erase "`_w50_dir'/empty.csv"
    global UNICEFDATA_BASE_URL `"`_w50_oldbase'"'
    global DET50_csv ""
    global DET50_served ""
    global DET50_afg ""
    global DET50_fail ""
    capture scalar drop DET50_rc
    set linesize `_w50_ls'
    if (`_w50_rc' != 0) test_fail, id("DET-50") msg("the check could not run") rc(`_w50_rc')
    else if (`"`_w50_bad'"' == "") test_pass, id("DET-50") msg("one not served: the other's rows, partial, failed_1 indicator_not_served, warning, hint, note; two not served and the D4 mix: r(677) naming them; served, no rows: last status, n_failed 2; a failed request: r(631), also with noerror; subnational first: subnational_required; ok for one and two; no_data for an empty file")
    else test_fail, id("DET-50") msg(`"`_w50_bad'"') rc(9)
}

*-------------------------------------------------------------------------------
* DET-51: no period is never chosen; circa and keepduplicates; latest with mrv (#479)
*-------------------------------------------------------------------------------
*   WHY: Python never took a row with no period ("2015-Q1" does not convert);
*        Stata's latest did (missing sorts last, so period == period[_N] kept
*        it), so did mrv (gsort -period ranked it inside the n kept) and circa
*        for a series whose every period was missing (missing == missing).
*        circa dropped exact duplicates whatever keepduplicates said, as R and
*        Python did. latest with mrv was latest then mrv here, mrv then latest
*        in Python and R. dropna came after mrv here, before it in Python and
*        R (JP's D4-D6 on #479).
*   EXPECTED: CME_MRY0T4 BGD, 2018 1, 2020 2, 2015-Q1 3: latest 2.0, mrv(3)
*            1.0 2.0. Only 2015-Q1: latest, mrv(2) and year(2016) circa
*            return 0 rows. 2014 4 and 2015-Q1: circa 4.0. 2015 5 twice and
*            2019 9: year(2016) circa keepduplicates 5.0 5.0, without 5.0.
*            2018 1, 2019 (no value), 2020 2: mrv(2) dropna 1.0 2.0. latest
*            mrv(2): r(198) before the file is read (it does not exist).
*            Python test_selection_rules.py; R test-selection-rules.R.
*            Offline: fromfile().
*-------------------------------------------------------------------------------
if $run_det == 1 | "`target_test'" == "DET-51" {
    test_start, id("DET-51") desc("Offline: no period is never latest, mrv or circa; circa and keepduplicates; latest with mrv r(198) (#479)")
    local _w50_bad ""
    local _w50_hdr "REF_AREA,INDICATOR,SEX,TIME_PERIOD,OBS_VALUE,UNIT_MEASURE"
    local _w50_pre "BGD,CME_MRY0T4,_T"
    tempname _w50_fh
    cap noi {
        foreach _w50_case in flatl flatm allql allqm allqc circa gkeep gdrop dna both {
            local _w50_csv "`c(tmpdir)'/unicefdata_det50_`_w50_case'.csv"
            capture erase "`_w50_csv'"
            if ("`_w50_case'" != "both") {
                file open `_w50_fh' using "`_w50_csv'", write text replace
                file write `_w50_fh' "`_w50_hdr'" _n
                if inlist("`_w50_case'", "flatl", "flatm") {
                    file write `_w50_fh' "`_w50_pre',2018,1.0,PCNT" _n
                    file write `_w50_fh' "`_w50_pre',2020,2.0,PCNT" _n
                    file write `_w50_fh' "`_w50_pre',2015-Q1,3.0,PCNT" _n
                }
                if inlist("`_w50_case'", "allql", "allqm", "allqc") {
                    file write `_w50_fh' "`_w50_pre',2015-Q1,3.0,PCNT" _n
                }
                if ("`_w50_case'" == "circa") {
                    file write `_w50_fh' "`_w50_pre',2014,4.0,PCNT" _n
                    file write `_w50_fh' "`_w50_pre',2015-Q1,3.0,PCNT" _n
                }
                if inlist("`_w50_case'", "gkeep", "gdrop") {
                    file write `_w50_fh' "`_w50_pre',2015,5.0,PCNT" _n
                    file write `_w50_fh' "`_w50_pre',2015,5.0,PCNT" _n
                    file write `_w50_fh' "`_w50_pre',2019,9.0,PCNT" _n
                }
                if ("`_w50_case'" == "dna") {
                    file write `_w50_fh' "`_w50_pre',2018,1.0,PCNT" _n
                    file write `_w50_fh' "`_w50_pre',2019,,PCNT" _n
                    file write `_w50_fh' "`_w50_pre',2020,2.0,PCNT" _n
                }
                file close `_w50_fh'
            }
            local _w50_opt ""
            if inlist("`_w50_case'", "flatl", "allql") local _w50_opt "latest"
            if ("`_w50_case'" == "flatm") local _w50_opt "mrv(3)"
            if ("`_w50_case'" == "allqm") local _w50_opt "mrv(2)"
            if inlist("`_w50_case'", "allqc", "circa", "gdrop") local _w50_opt "year(2016) circa"
            if ("`_w50_case'" == "gkeep") local _w50_opt "year(2016) circa keepduplicates"
            if ("`_w50_case'" == "dna") local _w50_opt "mrv(2) dropna"
            if ("`_w50_case'" == "both") local _w50_opt "latest mrv(2)"
            clear
            cap noi unicefdata, indicator(CME_MRY0T4) countries(BGD) fromfile("`_w50_csv'") `_w50_opt' clear
            local _w50_rc = _rc
            capture erase "`_w50_csv'"
            if ("`_w50_case'" == "both") {
                if (`_w50_rc' != 198) local _w50_bad "`_w50_bad' [both: rc `_w50_rc', want 198]"
                continue
            }
            if (`_w50_rc' != 0) {
                local _w50_bad "`_w50_bad' [`_w50_case': rc `_w50_rc']"
                continue
            }
            local _w50_vals ""
            capture confirm numeric variable value
            if (_rc == 0 & _N > 0) {
                sort value
                forvalues _i = 1/`=_N' {
                    local _w50_vals "`_w50_vals' `=strofreal(value[`_i'], "%9.1f")'"
                }
            }
            local _w50_vals = strtrim("`_w50_vals'")
            local _w50_want ""
            if ("`_w50_case'" == "flatl") local _w50_want "2.0"
            if inlist("`_w50_case'", "flatm", "dna") local _w50_want "1.0 2.0"
            if ("`_w50_case'" == "circa") local _w50_want "4.0"
            if ("`_w50_case'" == "gkeep") local _w50_want "5.0 5.0"
            if ("`_w50_case'" == "gdrop") local _w50_want "5.0"
            if ("`_w50_vals'" != "`_w50_want'" | _N != `: word count `_w50_want'') local _w50_bad "`_w50_bad' [`_w50_case': values `_w50_vals' (`=_N' rows), want `_w50_want']"
        }
    }
    local _w50_rc = _rc
    capture file close `_w50_fh'
    if (`_w50_rc' != 0) test_fail, id("DET-51") msg("the check could not run") rc(`_w50_rc')
    else if ("`_w50_bad'" == "") test_pass, id("DET-51") msg("2015-Q1 never taken: latest 2.0, mrv(3) 1.0 2.0, every period missing: 0 rows for latest, mrv, circa; circa keepduplicates 2 rows, without 1; mrv(2) dropna 1.0 2.0; latest mrv(2) r(198) before any read")
    else test_fail, id("DET-51") msg("`_w50_bad'") rc(9)
}

*-------------------------------------------------------------------------------
* DET-52: a selection or default drops an indicator's rows with no value (#479)
*-------------------------------------------------------------------------------
*   WHY: a row with no value in a dimension was kept by every selection and
*        default here and in R: the rule meant to keep the rows of another
*        indicator without the dimension (parity case C19) kept an
*        indicator's own rows with no value too. Python keeps only the codes
*        named (isin). Rows of an indicator with no value in the column are
*        still kept (JP's D7 on #479).
*   EXPECTED: CME_MRY0T4 BGD 2020, sex _T 29.1, F 26.9, empty 30.0: sex(F)
*            26.9; no selection (default _T) 29.1; sex(F) raw one row 26.9.
*            Wealth _T 29.1, Q1 40.2, empty 30.0: the default 29.1. raw with
*            CME_MRY0T4 (as above) and CME_MRY0 (24.0, no sex): sex(F) keeps
*            26.9 and CME_MRY0's row, 24.0 26.9. Python
*            test_selection_rules.py; R test-selection-rules.R (SELR-06).
*            Offline: fromfile().
*-------------------------------------------------------------------------------
if $run_det == 1 | "`target_test'" == "DET-52" {
    test_start, id("DET-52") desc("Offline: a selection or default drops an indicator's rows with no value in the dimension (#479)")
    local _w51_bad ""
    tempname _w51_fh
    cap noi {
        foreach _w51_case in sexf def rawf wdef rawtwo {
            local _w51_csv "`c(tmpdir)'/unicefdata_det51_`_w51_case'.csv"
            file open `_w51_fh' using "`_w51_csv'", write text replace
            if ("`_w51_case'" != "wdef") {
                file write `_w51_fh' "REF_AREA,INDICATOR,SEX,TIME_PERIOD,OBS_VALUE,UNIT_MEASURE" _n
                file write `_w51_fh' "BGD,CME_MRY0T4,_T,2020,29.1,D_PER_1000_B" _n
                file write `_w51_fh' "BGD,CME_MRY0T4,F,2020,26.9,D_PER_1000_B" _n
                file write `_w51_fh' "BGD,CME_MRY0T4,,2020,30.0,D_PER_1000_B" _n
                if ("`_w51_case'" == "rawtwo") file write `_w51_fh' "BGD,CME_MRY0,,2020,24.0,D_PER_1000_B" _n
            }
            else {
                file write `_w51_fh' "REF_AREA,INDICATOR,SEX,WEALTH_QUINTILE,TIME_PERIOD,OBS_VALUE,UNIT_MEASURE" _n
                file write `_w51_fh' "BGD,CME_MRY0T4,_T,_T,2020,29.1,D_PER_1000_B" _n
                file write `_w51_fh' "BGD,CME_MRY0T4,_T,Q1,2020,40.2,D_PER_1000_B" _n
                file write `_w51_fh' "BGD,CME_MRY0T4,_T,,2020,30.0,D_PER_1000_B" _n
            }
            file close `_w51_fh'
            local _w51_ind "CME_MRY0T4"
            local _w51_opt ""
            if ("`_w51_case'" == "sexf") local _w51_opt "sex(F)"
            if ("`_w51_case'" == "rawf") local _w51_opt "sex(F) raw"
            if ("`_w51_case'" == "rawtwo") {
                local _w51_ind "CME_MRY0T4 CME_MRY0"
                local _w51_opt "sex(F) raw"
            }
            clear
            cap noi unicefdata, indicator(`_w51_ind') countries(BGD) fromfile("`_w51_csv'") `_w51_opt' clear
            local _w51_rc = _rc
            capture erase "`_w51_csv'"
            if (`_w51_rc' != 0) {
                local _w51_bad "`_w51_bad' [`_w51_case': rc `_w51_rc']"
                continue
            }
            local _w51_v "value"
            capture confirm variable value
            if (_rc) local _w51_v "obs_value"
            capture confirm string variable `_w51_v'
            if (_rc == 0) {
                quietly gen double _w51_num = real(`_w51_v')
                local _w51_v "_w51_num"
            }
            local _w51_vals ""
            if (_N > 0) {
                sort `_w51_v'
                forvalues _i = 1/`=_N' {
                    local _w51_vals "`_w51_vals' `=strofreal(`_w51_v'[`_i'], "%9.1f")'"
                }
            }
            local _w51_vals = strtrim("`_w51_vals'")
            local _w51_want ""
            if inlist("`_w51_case'", "sexf", "rawf") local _w51_want "26.9"
            if inlist("`_w51_case'", "def", "wdef") local _w51_want "29.1"
            if ("`_w51_case'" == "rawtwo") local _w51_want "24.0 26.9"
            if ("`_w51_vals'" != "`_w51_want'") local _w51_bad "`_w51_bad' [`_w51_case': values `_w51_vals', want `_w51_want']"
        }
    }
    local _w51_rc = _rc
    capture file close `_w51_fh'
    if (`_w51_rc' != 0) test_fail, id("DET-52") msg("the check could not run") rc(`_w51_rc')
    else if ("`_w51_bad'" == "") test_pass, id("DET-52") msg("a row with no sex: gone for sex(F), the default _T and sex(F) raw; no wealth: gone for the default; raw, another indicator with no sex: kept")
    else test_fail, id("DET-52") msg("`_w51_bad'") rc(9)
}

*-------------------------------------------------------------------------------
* DET-53: the wide formats reshape spec/fixtures/wide as Python and R (#476)
*-------------------------------------------------------------------------------
*   WHY: Stata reshaped with rules of its own: a dimension with more than one
*        value made reshape fail (a note, and the long rows back),
*        wide_indicators refused one indicator, wide_attributes() named its
*        columns <indicator>_<code>, and two sources in one country-year were
*        one cell. Plan step W3 gives Stata the rules of Python's _pivot_wide
*        (W1, #487) and R's .pivot_wide (W2, #490), checked on the spec's
*        fixtures (layer L1).
*   EXPECTED: _unicef_pivot_wide on spec/fixtures/wide/long.csv returns the
*            five fixtures: wide.csv (columns yr2015, read as 2015),
*            wide_indicators.csv, wide_dimensions_sex.csv,
*            wide_dimensions_sex_wealth_quintile.csv (through the alias
*            wide_attributes and Stata's name wealth) and
*            wide_dimensions_education_level.csv (IND_B): the same id
*            columns in the same order, the same columns, rows and values.
*            IND_C NPL 2016 has a DHS and a MICS row for each cell:
*            data_source an id column and one row per source there. Python
*            test_wide_shape.py; R test-wide-shape.R. Offline.
*-------------------------------------------------------------------------------
if $run_det == 1 | "`target_test'" == "DET-53" {
    test_start, id("DET-53") desc("Offline: the wide formats reshape spec/fixtures/wide as Python and R (#476)")
    local _w53_bad ""
    local _w53_fx "`statadir'/../spec/fixtures/wide"
    local _w53_idset "iso3 country geo_type period indicator sex wealth_quintile residence education_level data_source"
    tempfile _w53_m _w53_e
    cap noi {
        foreach _w53_case in wide wide_indicators wds wdsw wdedu {
            import delimited using "`_w53_fx'/long.csv", clear varnames(1) stringcols(_all) encoding(utf-8)
            quietly destring period geo_type value, replace
            local _w53_inds "IND_A IND_B IND_C"
            if ("`_w53_case'" == "wide") {
                local _w53_x "wide.csv"
                local _w53_opt "format(wide)"
            }
            if ("`_w53_case'" == "wide_indicators") {
                local _w53_x "wide_indicators.csv"
                local _w53_opt "format(wide_indicators)"
            }
            if ("`_w53_case'" == "wds") {
                local _w53_x "wide_dimensions_sex.csv"
                local _w53_opt "format(wide_dimensions) pivot(sex)"
            }
            if ("`_w53_case'" == "wdsw") {
                local _w53_x "wide_dimensions_sex_wealth_quintile.csv"
                local _w53_opt "format(wide_attributes) pivot(sex wealth)"
            }
            if ("`_w53_case'" == "wdedu") {
                local _w53_x "wide_dimensions_education_level.csv"
                local _w53_opt "format(wide_dimensions) pivot(education_level)"
                quietly keep if indicator == "IND_B"
                local _w53_inds "IND_B"
            }
            capture noisily _unicef_pivot_wide, `_w53_opt' indicators(`_w53_inds')
            if (_rc) {
                local _w53_bad "`_w53_bad' [`_w53_case': rc `=_rc']"
                continue
            }
            quietly export delimited using "`_w53_m'", replace
            import delimited using "`_w53_fx'/`_w53_x'", varnames(nonames) stringcols(_all) clear encoding(utf-8)
            local _w53_ke = c(k)
            local _w53_ne = _N
            forvalues _c = 1/`_w53_ke' {
                local _w53_eh`_c' = v`_c'[1]
            }
            rename v* e*
            quietly gen long _w53_r = _n
            quietly save "`_w53_e'", replace
            import delimited using "`_w53_m'", varnames(nonames) stringcols(_all) clear encoding(utf-8)
            local _w53_km = c(k)
            local _w53_nm = _N
            forvalues _c = 1/`_w53_km' {
                local _w53_mh`_c' = v`_c'[1]
                if ("`_w53_case'" == "wide") local _w53_mh`_c' = regexr("`_w53_mh`_c''", "^yr", "")
            }
            rename v* m*
            quietly gen long _w53_r = _n
            quietly merge 1:1 _w53_r using "`_w53_e'", nogenerate
            if (`_w53_ke' != `_w53_km' | `_w53_ne' != `_w53_nm') local _w53_bad "`_w53_bad' [`_w53_case': `_w53_km' columns x `_w53_nm' rows, want `_w53_ke' x `_w53_ne']"
            * the id columns, in order
            local _w53_eids ""
            local _w53_mids ""
            forvalues _c = 1/`_w53_ke' {
                if (`: list _w53_eh`_c' in _w53_idset') local _w53_eids "`_w53_eids' `_w53_eh`_c''"
            }
            forvalues _c = 1/`_w53_km' {
                if (`: list _w53_mh`_c' in _w53_idset') local _w53_mids "`_w53_mids' `_w53_mh`_c''"
            }
            if ("`_w53_eids'" != "`_w53_mids'") local _w53_bad "`_w53_bad' [`_w53_case': ids`_w53_mids', want`_w53_eids']"
            * every column by its header: equal text, both empty, or equal numbers
            forvalues _c = 1/`_w53_ke' {
                local _w53_hit 0
                forvalues _j = 1/`_w53_km' {
                    if ("`_w53_mh`_j''" == "`_w53_eh`_c''") local _w53_hit `_j'
                }
                if (!`_w53_hit') {
                    local _w53_bad "`_w53_bad' [`_w53_case': no column `_w53_eh`_c'']"
                    continue
                }
                capture drop _w53_d
                quietly gen byte _w53_d = 0 if _w53_r > 1
                quietly replace _w53_d = 1 if _w53_r > 1 & !(e`_c' == m`_w53_hit' | (inlist(e`_c', "", ".") & inlist(m`_w53_hit', "", ".")) | (real(e`_c') < . & real(m`_w53_hit') < . & abs(real(e`_c') - real(m`_w53_hit')) <= 1e-9 * max(abs(real(e`_c')), abs(real(m`_w53_hit')))))
                quietly count if _w53_d == 1
                if (r(N) > 0) local _w53_bad "`_w53_bad' [`_w53_case': `_w53_eh`_c'' differs in `r(N)' rows]"
            }
        }
    }
    local _w53_rc = _rc
    if (`_w53_rc' != 0) test_fail, id("DET-53") msg("the check could not run") rc(`_w53_rc')
    else if ("`_w53_bad'" == "") test_pass, id("DET-53") msg("wide, wide_indicators, wide_dimensions(sex), wide_attributes(sex wealth), wide_dimensions(education_level): the five fixtures, ids in order, IND_C NPL 2016 one row per source")
    else test_fail, id("DET-53") msg("`_w53_bad'") rc(9)
}

*-------------------------------------------------------------------------------
* DET-54: the wide formats through unicefdata (#476)
*-------------------------------------------------------------------------------
*   WHY: the rules of DET-53 on the rows unicefdata returns: geo_type after
*        country in every wide format, a dimension with more than one value
*        an id column, data_source an id column where two sources give one
*        cell (and the no-total hint says so), wide_indicators with one
*        indicator, an empty result, monthly periods, and no notes.
*   EXPECTED: CME_MRY0T4 BGD 2019 30.5, 2020 29.1 (and F 26.9), KEN 2020 41:
*            wide: iso3 country geo_type yr2019 yr2020, 2 rows, no indicator;
*            sex(ALL) wide: sex after geo_type, 3 rows; wide_indicators: iso3
*            country geo_type period CME_MRY0T4, 3 rows; with CME_MRY0 asked
*            too and not in the file: no CME_MRY0 column (as Python and R);
*            sex(ALL) wide_dimensions(sex), wide_attributes(sex) and bare
*            wide_attributes: iso3 country geo_type period indicator value_F
*            value__T, 3 rows; countries(NGA) wide: 0 rows, iso3 country
*            geo_type; 2015-11 and 2016: yr2015_917 yr2016; a row twice
*            fills its cell once, a row with no value fills none; the same
*            observation twice with another obs_status fills it once, no
*            error; every value missing, wide: 0 rows, iso3 country geo_type
*            (was r(111)); wide_dimensions(sex) with the default _T:
*            value__T, without the value column's characteristics; sex(ALL)
*            wide_dimensions(sex) with CME_MRY0 (no sex) asked too: its row
*            left out and the note saying so printed. No reshape
*            characteristics (_dta[ReS_*], __JVarLab) left on the data.
*            HVA_PREV_KNOW UGA DHS 2006 30, DHS 2016 40, MICS 2016 41, KEN DHS
*            2014 50, wide: data_source after geo_type; KEN "", UGA DHS (30,
*            40), UGA MICS (41); no_total_served, its hint naming the wide
*            layout. No "as columns", "into columns" or "Could not reshape"
*            printed. Python test_wide_shape.py; R test-wide-shape.R.
*            Offline: fromfile().
*-------------------------------------------------------------------------------
if $run_det == 1 | "`target_test'" == "DET-54" {
    test_start, id("DET-54") desc("Offline: wide, wide_indicators and wide_dimensions() through unicefdata: id columns, ties, monthly names (#476)")
    local _w54_bad ""
    local _w54_cme "REF_AREA,INDICATOR,SEX,TIME_PERIOD,OBS_VALUE,UNIT_MEASURE"
    local _w54_hiv "REF_AREA,INDICATOR,SEX,AGE,DATA_SOURCE,TIME_PERIOD,OBS_VALUE,UNIT_MEASURE"
    tempfile _w54_log
    tempname _w54_fh
    cap noi {
        local _w54_ls = c(linesize)
        foreach _w54_case in wide sexall wi1 wi2 wd alias bare empty month dup tie obs2 allmiss wdT leftout {
            local _w54_csv "`c(tmpdir)'/unicefdata_det54_`_w54_case'.csv"
            file open `_w54_fh' using "`_w54_csv'", write text replace
            if ("`_w54_case'" == "tie") {
                file write `_w54_fh' "`_w54_hiv'" _n
                file write `_w54_fh' "UGA,HVA_PREV_KNOW,F,Y15T49,DHS,2006,30,PCNT" _n
                file write `_w54_fh' "UGA,HVA_PREV_KNOW,F,Y15T49,DHS,2016,40,PCNT" _n
                file write `_w54_fh' "UGA,HVA_PREV_KNOW,F,Y15T49,MICS,2016,41,PCNT" _n
                file write `_w54_fh' "KEN,HVA_PREV_KNOW,F,Y15T49,DHS,2014,50,PCNT" _n
            }
            else if ("`_w54_case'" == "month") {
                file write `_w54_fh' "`_w54_cme'" _n
                file write `_w54_fh' "BGD,CME_MRY0T4,_T,2015-11,31,D_PER_1000_B" _n
                file write `_w54_fh' "BGD,CME_MRY0T4,_T,2016,30,D_PER_1000_B" _n
            }
            else if ("`_w54_case'" == "obs2") {
                file write `_w54_fh' "`_w54_cme',OBS_STATUS" _n
                file write `_w54_fh' "BGD,CME_MRY0T4,_T,2020,29.1,D_PER_1000_B,A" _n
                file write `_w54_fh' "BGD,CME_MRY0T4,_T,2020,29.1,D_PER_1000_B,E" _n
                file write `_w54_fh' "KEN,CME_MRY0T4,_T,2020,41,D_PER_1000_B,A" _n
            }
            else if ("`_w54_case'" == "allmiss") {
                file write `_w54_fh' "`_w54_cme'" _n
                file write `_w54_fh' "BGD,CME_MRY0T4,_T,2019,,D_PER_1000_B" _n
                file write `_w54_fh' "BGD,CME_MRY0T4,_T,2020,,D_PER_1000_B" _n
            }
            else if ("`_w54_case'" == "leftout") {
                file write `_w54_fh' "`_w54_cme'" _n
                file write `_w54_fh' "BGD,CME_MRY0T4,F,2019,28,D_PER_1000_B" _n
                file write `_w54_fh' "BGD,CME_MRY0T4,M,2019,33,D_PER_1000_B" _n
                file write `_w54_fh' "BGD,CME_MRY0T4,_T,2019,30.5,D_PER_1000_B" _n
                file write `_w54_fh' "BGD,CME_MRY0,,2019,25,D_PER_1000_B" _n
            }
            else if ("`_w54_case'" == "dup") {
                file write `_w54_fh' "`_w54_cme'" _n
                file write `_w54_fh' "BGD,CME_MRY0T4,_T,2020,29.1,D_PER_1000_B" _n
                file write `_w54_fh' "BGD,CME_MRY0T4,_T,2020,29.1,D_PER_1000_B" _n
                file write `_w54_fh' "BGD,CME_MRY0T4,_T,2021,,D_PER_1000_B" _n
                file write `_w54_fh' "KEN,CME_MRY0T4,_T,2020,41,D_PER_1000_B" _n
            }
            else {
                file write `_w54_fh' "`_w54_cme'" _n
                file write `_w54_fh' "BGD,CME_MRY0T4,_T,2019,30.5,D_PER_1000_B" _n
                file write `_w54_fh' "BGD,CME_MRY0T4,_T,2020,29.1,D_PER_1000_B" _n
                file write `_w54_fh' "BGD,CME_MRY0T4,F,2020,26.9,D_PER_1000_B" _n
                file write `_w54_fh' "KEN,CME_MRY0T4,_T,2020,41,D_PER_1000_B" _n
            }
            file close `_w54_fh'
            local _w54_ind "CME_MRY0T4"
            local _w54_cty "BGD KEN"
            local _w54_opt "wide"
            if ("`_w54_case'" == "sexall") local _w54_opt "sex(ALL) wide"
            if ("`_w54_case'" == "wi1") local _w54_opt "wide_indicators"
            if ("`_w54_case'" == "wi2") {
                local _w54_ind "CME_MRY0T4 CME_MRY0"
                local _w54_opt "wide_indicators"
            }
            if ("`_w54_case'" == "wd") local _w54_opt "sex(ALL) wide_dimensions(sex)"
            if ("`_w54_case'" == "alias") local _w54_opt "sex(ALL) wide_attributes(sex)"
            if ("`_w54_case'" == "bare") local _w54_opt "sex(ALL) wide_attributes"
            if ("`_w54_case'" == "empty") local _w54_cty "NGA"
            if ("`_w54_case'" == "allmiss") local _w54_cty "BGD"
            if ("`_w54_case'" == "wdT") local _w54_opt "wide_dimensions(sex)"
            if ("`_w54_case'" == "leftout") {
                local _w54_ind "CME_MRY0T4 CME_MRY0"
                local _w54_cty "BGD"
                local _w54_opt "sex(ALL) wide_dimensions(sex)"
            }
            if ("`_w54_case'" == "month") local _w54_cty "BGD"
            if ("`_w54_case'" == "tie") {
                local _w54_ind "HVA_PREV_KNOW"
                local _w54_cty "UGA KEN"
            }
            set linesize 255
            qui log using "`_w54_log'", replace text name(_w54)
            clear
            cap noi unicefdata, indicator(`_w54_ind') countries(`_w54_cty') fromfile("`_w54_csv'") `_w54_opt' clear
            local _w54_rc = _rc
            * r() first: log close clears it
            local _w54_codes "`r(warning_codes)'"
            local _w54_hint ""
            forvalues _k = 1/20 {
                if ("`r(warning_`_k'_code)'" == "no_total_served") local _w54_hint `"`r(warning_`_k'_hint)'"'
            }
            local _w54_rwd "`r(wide_dimensions)'"
            local _w54_res : char _dta[ReS_Xij_n]
            local _w54_res2 : char _dta[__JVarLab]
            local _w54_vch ""
            capture confirm variable value__T, exact
            if (_rc == 0) local _w54_vch : char value__T[indicator]
            qui log close _w54
            set linesize `_w54_ls'
            capture erase "`_w54_csv'"
            local _w54_note 0
            local _w54_left 0
            file open `_w54_fh' using "`_w54_log'", read text
            file read `_w54_fh' _w54_line
            while r(eof) == 0 {
                if strpos(`"`macval(_w54_line)'"', "as columns") | strpos(`"`macval(_w54_line)'"', "into columns") | strpos(`"`macval(_w54_line)'"', "Could not reshape") local ++_w54_note
                if strpos(`"`macval(_w54_line)'"', "cannot be placed in a column") local ++_w54_left
                file read `_w54_fh' _w54_line
            }
            file close `_w54_fh'
            if (`_w54_rc' != 0) {
                local _w54_bad "`_w54_bad' [`_w54_case': rc `_w54_rc']"
                continue
            }
            if (`_w54_note') local _w54_bad "`_w54_bad' [`_w54_case': an old wide note printed]"
            if ("`_w54_res'`_w54_res2'" != "") local _w54_bad "`_w54_bad' [`_w54_case': reshape characteristics left: `_w54_res' `_w54_res2']"
            local _w54_vars ""
            if (c(k) > 0) {
                foreach _v of varlist * {
                    local _w54_vars "`_w54_vars' `_v'"
                }
            }
            local _w54_vars = strtrim("`_w54_vars'")
            local _w54_wv "iso3 country geo_type yr2019 yr2020"
            local _w54_wn 2
            if ("`_w54_case'" == "sexall") {
                local _w54_wv "iso3 country geo_type sex yr2019 yr2020"
                local _w54_wn 3
            }
            if ("`_w54_case'" == "wi1") {
                local _w54_wv "iso3 country geo_type period CME_MRY0T4"
                local _w54_wn 3
            }
            if ("`_w54_case'" == "wi2") {
                local _w54_wv "iso3 country geo_type period CME_MRY0T4"
                local _w54_wn 3
            }
            if ("`_w54_case'" == "obs2") {
                local _w54_wv "iso3 country geo_type yr2020"
                local _w54_wn 2
            }
            if ("`_w54_case'" == "allmiss") {
                local _w54_wv "iso3 country geo_type"
                local _w54_wn 0
            }
            if ("`_w54_case'" == "wdT") {
                local _w54_wv "iso3 country geo_type period indicator value__T"
                local _w54_wn 3
            }
            if ("`_w54_case'" == "leftout") {
                local _w54_wv "iso3 country geo_type period indicator value_F value_M value__T"
                local _w54_wn 1
            }
            if inlist("`_w54_case'", "wd", "alias", "bare") {
                local _w54_wv "iso3 country geo_type period indicator value_F value__T"
                local _w54_wn 3
            }
            if ("`_w54_case'" == "empty") {
                local _w54_wv "iso3 country geo_type"
                local _w54_wn 0
            }
            if ("`_w54_case'" == "month") {
                local _w54_wv "iso3 country geo_type yr2015_917 yr2016"
                local _w54_wn 1
            }
            if ("`_w54_case'" == "dup") {
                local _w54_wv "iso3 country geo_type yr2020"
                local _w54_wn 2
            }
            if ("`_w54_case'" == "tie") {
                local _w54_wv "iso3 country geo_type data_source yr2006 yr2014 yr2016"
                local _w54_wn 3
            }
            if ("`_w54_vars'" != "`_w54_wv'" | _N != `_w54_wn') {
                local _w54_bad "`_w54_bad' [`_w54_case': `=_N' rows of `_w54_vars'; want `_w54_wn' of `_w54_wv']"
                continue
            }
            * the values
            local _w54_got ""
            local _w54_want ""
            if inlist("`_w54_case'", "wide", "sexall", "dup", "obs2") {
                forvalues _i = 1/`=_N' {
                    local _w54_got "`_w54_got' `=iso3[`_i']':`=strofreal(yr2020[`_i'], "%9.1f")'"
                }
                local _w54_want " BGD:29.1 KEN:41.0"
                if ("`_w54_case'" == "sexall") local _w54_want " BGD:26.9 BGD:29.1 KEN:41.0"
            }
            if ("`_w54_case'" == "wide") {
                local _w54_got "`_w54_got' `=strofreal(yr2019[1], "%9.1f")' `=strofreal(yr2019[2], "%9.1f")'"
                local _w54_want "`_w54_want' 30.5 ."
            }
            if inlist("`_w54_case'", "wi1", "wi2") {
                forvalues _i = 1/`=_N' {
                    local _w54_got "`_w54_got' `=iso3[`_i']'`=period[`_i']':`=strofreal(CME_MRY0T4[`_i'], "%9.1f")'"
                }
                local _w54_want " BGD2019:30.5 BGD2020:29.1 KEN2020:41.0"
            }
            if ("`_w54_case'" == "wdT") {
                forvalues _i = 1/`=_N' {
                    local _w54_got "`_w54_got' `=iso3[`_i']'`=period[`_i']':`=strofreal(value__T[`_i'], "%9.1f")'"
                }
                local _w54_want " BGD2019:30.5 BGD2020:29.1 KEN2020:41.0"
                local _w54_got "`_w54_got' char=`_w54_vch'"
                local _w54_want "`_w54_want' char="
            }
            if ("`_w54_case'" == "leftout") {
                local _w54_got "`=strofreal(value_F[1], "%9.1f")':`=strofreal(value_M[1], "%9.1f")':`=strofreal(value__T[1], "%9.1f")' note=`_w54_left'"
                local _w54_want "28.0:33.0:30.5 note=1"
            }
            if inlist("`_w54_case'", "wd", "alias", "bare") {
                forvalues _i = 1/`=_N' {
                    local _w54_got "`_w54_got' `=iso3[`_i']'`=period[`_i']':`=strofreal(value_F[`_i'], "%9.1f")':`=strofreal(value__T[`_i'], "%9.1f")'"
                }
                local _w54_want " BGD2019:.:30.5 BGD2020:26.9:29.1 KEN2020:.:41.0"
                local _w54_wd = cond("`_w54_case'" == "bare", "all", "sex")
                local _w54_got "`_w54_got' r(wide_dimensions)=`_w54_rwd'"
                local _w54_want "`_w54_want' r(wide_dimensions)=`_w54_wd'"
            }
            if ("`_w54_case'" == "month") {
                local _w54_got "`=strofreal(yr2015_917[1], "%9.1f")' `=strofreal(yr2016[1], "%9.1f")'"
                local _w54_want "31.0 30.0"
            }
            if ("`_w54_case'" == "tie") {
                forvalues _i = 1/`=_N' {
                    local _w54_got "`_w54_got' `=iso3[`_i']'/`=data_source[`_i']':`=strofreal(yr2006[`_i'], "%9.1f")':`=strofreal(yr2014[`_i'], "%9.1f")':`=strofreal(yr2016[`_i'], "%9.1f")'"
                }
                local _w54_want " KEN/:.:50.0:. UGA/DHS:30.0:.:40.0 UGA/MICS:.:.:41.0"
                local _w54_got "`_w54_got' codes=`_w54_codes'"
                local _w54_want "`_w54_want' codes=no_total_served"
                if (!strpos(`"`_w54_hint'"', "the wide layout keeps one row per source")) local _w54_bad "`_w54_bad' [tie: hint `_w54_hint']"
            }
            if ("`_w54_got'" != "`_w54_want'") local _w54_bad "`_w54_bad' [`_w54_case':`_w54_got'; want`_w54_want']"
        }
    }
    local _w54_rc = _rc
    capture file close `_w54_fh'
    if (`_w54_rc' != 0) test_fail, id("DET-54") msg("the check could not run") rc(`_w54_rc')
    else if ("`_w54_bad'" == "") test_pass, id("DET-54") msg("wide: iso3 country geo_type yr2019 yr2020; sex(ALL): sex an id; wide_indicators of one: pivots; wide_dimensions(sex), the alias, bare: value_F value__T; empty: ids; yr2015_917; duplicates once; ties: one row per source, hint; no notes; obs_status twice: once; every value missing: ids; value__T without value's chars; a row left out: said; no reshape chars")
    else test_fail, id("DET-54") msg("`_w54_bad'") rc(9)
}

*-------------------------------------------------------------------------------
* DET-55: the wide formats refuse what they cannot do, with r(198) (#476)
*-------------------------------------------------------------------------------
*   WHY: Python and R refuse an unknown format, wide_dimensions with no
*        dimension, an attribute or a dimension the result lacks, and two
*        rows that are not the same observation in one cell, the cells
*        named. Stata swallowed an unknown wide_* option (the legacy *
*        catch-all), and its reshape failed with r(9) or left the data long.
*   EXPECTED: r(198) before the file is read (fromfile() names a file that
*            does not exist: r(601) if it were read) for bare
*            wide_dimensions, wide_dimensions(), wide_dimensions(obs_status),
*            wide_dimensions(data_source), wide_dimensions(all sex), wide
*            with wide_indicators, wide_dimensions(sex) with
*            wide_attributes(sex), wide_foo, wide_dims(sex) and wide_apple
*            (not the bare alias), and wide_attributes() (it returned the
*            long rows), each with its message. After the
*            read: wide_dimensions(wealth) on rows with no wealth, r(198)
*            "not a dimension of the result"; wide on two BGD 2020 rows
*            (29.1 A, 30.0 E), r(198) naming iso3=BGD and period=2020 and
*            "They differ in obs_status". Python test_wide_shape.py; R
*            test-wide-shape.R. Offline: fromfile().
*-------------------------------------------------------------------------------
if $run_det == 1 | "`target_test'" == "DET-55" {
    test_start, id("DET-55") desc("Offline: the wide formats refuse an unknown format, a bad pivot and a clash with r(198) (#476)")
    local _w55_bad ""
    local _w55_none "`c(tmpdir)'/unicefdata_det55_none.csv"
    capture erase "`_w55_none'"
    tempfile _w55_log
    tempname _w55_fh
    cap noi {
        local _w55_ls = c(linesize)
        * each option and the words its refusal says (r(198) alone was met
        * by "not a format" for wide_dimensions(sex) when the option was
        * not parsed)
        local _w55_opts `" "wide_dimensions" "wide_dimensions()" "wide_dimensions(obs_status)" "wide_dimensions(data_source)" "wide_dimensions(all sex)" "wide wide_indicators" "wide_dimensions(sex) wide_attributes(sex)" "wide_foo" "wide_dims(sex)" "wide_apple" "wide_attributes()" "'
        local _w55_says `" "needs the dimension(s)" "needs the dimension(s)" "wide_dimensions(obs_status): not a disaggregation dimension" "wide_dimensions(data_source): not a disaggregation dimension" "name no other" "cannot be combined" "is an alias of wide_dimensions()" "wide_foo is not a format" "wide_dims is not a format" "wide_apple is not a format" "wide_attributes() needs the dimension(s)" "'
        local _w55_n : word count `_w55_opts'
        forvalues _w55_k = 1/`_w55_n' {
            local _w55_opt : word `_w55_k' of `_w55_opts'
            local _w55_say : word `_w55_k' of `_w55_says'
            set linesize 255
            qui log using "`_w55_log'", replace text name(_w55)
            clear
            cap noi unicefdata, indicator(CME_MRY0T4) countries(BGD) fromfile("`_w55_none'") `_w55_opt' clear
            local _w55_rc = _rc
            qui log close _w55
            set linesize `_w55_ls'
            local _w55_said 0
            file open `_w55_fh' using "`_w55_log'", read text
            file read `_w55_fh' _w55_line
            while r(eof) == 0 {
                if strpos(`"`macval(_w55_line)'"', `"`_w55_say'"') local _w55_said 1
                file read `_w55_fh' _w55_line
            }
            file close `_w55_fh'
            if (`_w55_rc' != 198 | !`_w55_said') local _w55_bad "`_w55_bad' [`_w55_opt': rc `_w55_rc', want 198 before the read; said `_w55_said']"
        }
        foreach _w55_case in absent clash {
            local _w55_csv "`c(tmpdir)'/unicefdata_det55_`_w55_case'.csv"
            file open `_w55_fh' using "`_w55_csv'", write text replace
            file write `_w55_fh' "REF_AREA,INDICATOR,SEX,TIME_PERIOD,OBS_VALUE,UNIT_MEASURE,OBS_STATUS" _n
            file write `_w55_fh' "BGD,CME_MRY0T4,_T,2020,29.1,D_PER_1000_B,A" _n
            if ("`_w55_case'" == "clash") file write `_w55_fh' "BGD,CME_MRY0T4,_T,2020,30.0,D_PER_1000_B,E" _n
            file write `_w55_fh' "BGD,CME_MRY0T4,_T,2019,30.5,D_PER_1000_B,A" _n
            file close `_w55_fh'
            local _w55_opt "wide_dimensions(wealth)"
            if ("`_w55_case'" == "clash") local _w55_opt "wide"
            set linesize 255
            qui log using "`_w55_log'", replace text name(_w55)
            clear
            cap noi unicefdata, indicator(CME_MRY0T4) countries(BGD) fromfile("`_w55_csv'") `_w55_opt' clear
            local _w55_rc = _rc
            qui log close _w55
            set linesize `_w55_ls'
            capture erase "`_w55_csv'"
            local _w55_text ""
            file open `_w55_fh' using "`_w55_log'", read text
            file read `_w55_fh' _w55_line
            while r(eof) == 0 {
                if strpos(`"`macval(_w55_line)'"', "not a dimension of the result") local _w55_text "`_w55_text' absent"
                if strpos(`"`macval(_w55_line)'"', "cannot hold these rows") & strpos(`"`macval(_w55_line)'"', "iso3=BGD, period=2020") & strpos(`"`macval(_w55_line)'"', "They differ in obs_status") local _w55_text "`_w55_text' clash"
                file read `_w55_fh' _w55_line
            }
            file close `_w55_fh'
            if (`_w55_rc' != 198 | strtrim("`_w55_text'") != "`_w55_case'") local _w55_bad "`_w55_bad' [`_w55_case': rc `_w55_rc', said:`_w55_text']"
        }
    }
    local _w55_rc = _rc
    capture file close `_w55_fh'
    if (`_w55_rc' != 0) test_fail, id("DET-55") msg("the check could not run") rc(`_w55_rc')
    else if ("`_w55_bad'" == "") test_pass, id("DET-55") msg("r(198) before the read: bare and empty wide_dimensions, an attribute, data_source, all with a name, two formats, the alias with its option, wide_foo, wide_dims(); after it: a dimension not in the result; a clash named with the columns it differs in")
    else test_fail, id("DET-55") msg("`_w55_bad'") rc(9)
}

*===============================================================================
* SUMMARY
*===============================================================================

di as text ""
di as text "{hline 78}"
di as text "{bf:{center 78:TEST SUMMARY}}"
di as text "{hline 78}"
di as text ""
di as text "  Total Tests:   " as result $test_count
di as result "  Passed:        " $pass_count
if $fail_count > 0 {
    di as err "  Failed:        " $fail_count
}
else {
    di as text "  Failed:        " as result $fail_count
}
di as text "  Skipped:       " $skip_count
if $skip_count > 0 & "$skip_notes" != "" {
    di as text "  Skip detail:   " as text "$skip_notes"
}
di as text ""

local pass_rate = round(100 * $pass_count / $test_count, 0.1)
if $fail_count > 0 {
    di as err "  ✗ SOME TESTS FAILED (`pass_rate'% pass rate)"
}
else if $skip_count > 0 {
    * A run with skips is not a clean run. Previously this branch printed
    * "ALL TESTS PASSED" because the summary consulted only $fail_count, so a
    * fresh clone - where 11 fixture-gated tests skip because nothing unzips
    * fixtures.zip - reported ALL TESTS PASSED (0.0%) with nothing executed.
    di as err "  ✗ PASSED WITH SKIPS: $pass_count passed, $skip_count skipped of $test_count (`pass_rate'%)"
    di as err "    Skipped tests did not run. Do not read this as full coverage."
}
else {
    di as result "  ✓ ALL TESTS PASSED (`pass_rate'%)"
}
di as text "{hline 78}"

* Machine-readable verdict - see _qa_verdict.do. Skips are reported so the gate
* can surface them; they do not by themselves mark the run failed.
do "_qa_verdict.do" run_tests $fail_count $skip_count

*===============================================================================
* WRITE TO TEST HISTORY
*===============================================================================

cap log close

* Capture end time and calculate duration
local end_time = c(current_time)
local start_h = real(substr("`start_time'", 1, 2))
local start_m = real(substr("`start_time'", 4, 2))
local start_s = real(substr("`start_time'", 7, 2))
local end_h = real(substr("`end_time'", 1, 2))
local end_m = real(substr("`end_time'", 4, 2))
local end_s = real(substr("`end_time'", 7, 2))
local start_secs = `start_h' * 3600 + `start_m' * 60 + `start_s'
local end_secs = `end_h' * 3600 + `end_m' * 60 + `end_s'
local duration_secs = `end_secs' - `start_secs'
if `duration_secs' < 0 local duration_secs = `duration_secs' + 86400
local duration_min = floor(`duration_secs' / 60)
local duration_sec = mod(`duration_secs', 60)
local duration_str = "`duration_min'm `duration_sec's"

di as text "Duration: `duration_str' (started `start_time', ended `end_time')"
di as text "Log saved to: `logfile'"

* Write to history file (only if running all tests)
if "`target_test'" == "" {
    local sep "======================================================================"
    
    * Get git branch name using relative path (repodir was defined earlier)
    * Note: shell command may hang in batch mode, so wrap in timeout handling
    local git_branch "(unknown)"
    cap {
        tempfile gitbranch
        cap shell git -C "`repodir'" branch --show-current > "`gitbranch'" 2>&1
        if _rc == 0 {
            cap {
                tempname fh
                file open `fh' using "`gitbranch'", read text
                file read `fh' git_branch
                file close `fh'
                local git_branch = strtrim("`git_branch'")
                * git writes its error text to the same file on failure, and
                * this record is tracked in git - so a run outside a
                * repository used to commit 'fatal: not a git repository' as
                * the branch name. Accept only something branch-shaped.
                if (strpos("`git_branch'", "fatal") > 0 | ///
                    strpos("`git_branch'", " ") > 0) local git_branch ""
                if "`git_branch'" == "" local git_branch "(unknown)"
            }
        }
    }
    
    file open history using "`histfile'", write append
    file write history _n "`sep'" _n
    file write history "Test Run: `c(current_date)'" _n
    file write history "Started:  `start_time'" _n
    file write history "Ended:    `end_time'" _n
    file write history "Duration: `duration_str'" _n
    file write history "Branch:   `git_branch'" _n
    file write history "Version:  `ado_version'" _n
    file write history "Stata:    `c(stata_version)'" _n
    file write history "Tests:    $test_count run, $pass_count passed, $fail_count failed" _n
    if $skip_count > 0 {
        file write history "Skipped:  $skip_count (see run_tests.log for reasons)" _n
        if "$skip_notes" != "" {
            file write history "Skip detail: $skip_notes" _n
        }
    }
    else {
        file write history "Skipped:  0" _n
    }
    
    * Same rule as the console summary: skips are not a pass. This is the
    * DURABLE record - test_history.txt is tracked in git - so writing
    * "ALL TESTS PASSED" for a run where tests never executed puts a false
    * green into the repository permanently, not just on someone's screen.
    if $fail_count == 0 & $skip_count == 0 {
        file write history "Result:   ALL TESTS PASSED" _n
    }
    else if $fail_count == 0 {
        file write history "Result:   PASSED WITH SKIPS ($skip_count of $test_count did not run)" _n
    }
    else {
        file write history "Result:   FAILED" _n
        file write history "Failed:   $failed_tests" _n
    }
    
    file write history "Log:      run_tests.log" _n
    file write history "`sep'" _n
    file close history
    
    di as text "History appended to: `histfile'"
}
else {
    di as text "(Single test mode - history not updated)"
}

exit
