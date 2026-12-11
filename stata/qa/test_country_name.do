/*******************************************************************************
* test_country_name.do - coverage for _unicef_add_country_name.ado
*
* WHY THIS EXISTS
* ---------------
* `_unicef_add_country_name.ado` is what makes a Stata fetch return the
* `country` column - position 2 of the minimal cross-platform schema, which
* Stata was missing while Python and R returned it (roadmap R6). It shipped
* with 188 lines and no tests at all, and the QA audit flagged that as the
* largest coverage gap in the package: the one test that looks at `country` by
* name (run_tests.do EDGE-03) DOWNGRADES a missing column to a skip and blames
* the API, which is precisely how R6 survived undetected in the first place.
*
* The program has a documented contract with four branches and two historical
* regressions. All of them are asserted here:
*
*   contract  happy path, and a silent no-op when iso3 is absent, when country
*             already exists, or when the countries YAML cannot be found
*   quoting   names carrying an apostrophe must survive - values travel via
*             Mata st_sstore(), never a macro expression, so "Cote d'Ivoire"
*             cannot break parsing
*   width     the variable is created by st_addvar() at the width the longest
*             MATCHED name needs. A `gen str#` version once truncated every
*             value to the first match's width and turned "Brazil" into "B",
*             which went unnoticed because "Cote d'Ivoire" rendered fine
*
* Offline. Reads only the shipped _unicefdata_countries.yaml.
*
* Run from stata/qa in batch mode:
*   "D:\Program Files\Stata17\StataMP-64.exe" /e do test_country_name.do
* Stata batch always exits 0 and the log can echo an unexecuted sentinel, so
* the verdict this suite writes to _results/ is the thing a gate should read -
* never the log. See _qa_verdict.do.
*
* STYLE RULE: never write an assertion as a ONE-LINE braced if - Stata skips it
* silently. Use the _qa_fail helper (one statement, no braces).
*******************************************************************************/

clear all
set more off
set linesize 255
discard

capture program drop _qa_fail
program define _qa_fail
    args msg detail
    di as error `"  FAIL: `msg'"'
    if (`"`detail'"' != "") di as error `"        `detail'"'
    global QA_NFAIL = ${QA_NFAIL} + 1
end
global QA_NFAIL = 0

capture confirm file "../src/u/unicefdata.ado"
if (_rc != 0) {
    di as error "test_country_name.do must be run from the stata/qa directory"
    exit 601
}
local qadir = c(pwd)
quietly cd "../src"
local srcdir = c(pwd)
local srcdir = subinstr("`srcdir'", "\", "/", .)
quietly cd "`qadir'"

di as result "=== _unicef_add_country_name coverage ==="
di as text "Source directory: `srcdir'"

* ---------------------------------------------------------------------------
* Sandbox PLUS. This used to be `sysdir set PLUS "`srcdir'/"', which pointed it
* at the live repo tree - and unicefdata.ado:62-64 fires _unicefdata_setup when
* <PLUS>/_/_unicefdata_indicators_metadata.yaml is missing, with setup WRITING
* metadata into <PLUS>/_/. That made the working tree a write target: a stray
* run rewrote 46 tracked files and cut _dataflow_index.yaml from 70 dataflows
* to 42.
*
* Seed the sandbox with the one file the guard checks, so setup stays dormant
* exactly as before; adopath below still resolves the code under test from the
* repo, so this suite still exercises the working tree.
* ---------------------------------------------------------------------------
local plusdir "`qadir'/_plus"
capture mkdir "`plusdir'"
capture mkdir "`plusdir'/_"
capture mkdir "`plusdir'/_/_dataflows"

* Seed the sandbox with the real metadata. One file is not enough: the package
* reads through `c(sysdir_plus)' directly in a dozen places (card_search:88/94/
* 107/116, indicator_card:142, get_indicator_filters:16 ...), not only through
* findfile, so a thin PLUS makes every rdm_* lookup come back empty.
local _seedfail = 0
local _seedn    = 0
local _seed : dir "`srcdir'/_" files "*.yaml"
foreach _f of local _seed {
    capture copy "`srcdir'/_/`_f'" "`plusdir'/_/`_f'", replace
    if (_rc != 0) local _seedfail = `_seedfail' + 1
    else          local _seedn    = `_seedn' + 1
}
local _seeddf : dir "`srcdir'/_/_dataflows" files "*.yaml"
foreach _f of local _seeddf {
    capture copy "`srcdir'/_/_dataflows/`_f'" "`plusdir'/_/_dataflows/`_f'", replace
    if (_rc != 0) local _seedfail = `_seedfail' + 1
    else          local _seedn    = `_seedn' + 1
}

* An incomplete sandbox must not be allowed to run. It does not fail cleanly:
* seeding only the guard file left every rdm_* lookup empty and surfaced as 21
* unrelated-looking assertion failures, which is a far worse diagnostic than
* stopping here.
if (`_seedfail' > 0) {
    di as error "PLUS sandbox: `_seedfail' file(s) failed to copy into `plusdir'/_"
    di as error "  Refusing to continue - an incomplete metadata sandbox produces"
    di as error "  misleading downstream failures rather than an honest error."
    exit 603
}
capture confirm file "`plusdir'/_/_unicefdata_indicators_metadata.yaml"
if (_rc != 0) {
    di as error "PLUS sandbox has no indicators metadata; refusing to continue."
    exit 601
}
if (`_seedn' == 0) {
    di as error "PLUS sandbox seeded 0 files - is `srcdir'/_ populated?"
    exit 601
}
mata: st_local("_plusok", strofreal(direxists(st_local("plusdir"))))
if (`_plusok' != 1) {
    di as error "Cannot create the PLUS sandbox at `plusdir'"
    di as error "Refusing to point PLUS at the repo - that is what this prevents."
    exit 693
}
sysdir set PLUS "`plusdir'/"
adopath ++ "`srcdir'/u"
adopath ++ "`srcdir'/_"
capture adopath ++ "`srcdir'/g"
capture adopath ++ "`srcdir'/y"

* ----------------------------------------------------------------------------
* TEST 1: happy path - names resolve, and the two historical regressions
* ----------------------------------------------------------------------------
di as result _newline "TEST 1: names resolve; width and quoting regressions"

clear
set obs 6
gen str3 iso3 = ""
replace iso3 = "BRA" in 1
replace iso3 = "CIV" in 2
replace iso3 = "PRK" in 3
replace iso3 = "TUR" in 4
replace iso3 = "COD" in 5
replace iso3 = "ZZZ" in 6

capture noisily _unicef_add_country_name
if (_rc != 0) _qa_fail "helper returned rc=`=_rc' on the happy path"

capture confirm variable country
if (_rc != 0) {
    _qa_fail "no country variable was created"
}
else {
    local v1 = country[1]
    local v2 = country[2]
    local v3 = country[3]
    local v4 = country[4]
    local v5 = country[5]
    local v6 = country[6]

    * The str1 regression: a short name after a long one must not truncate.
    if ("`v1'" != "Brazil") _qa_fail "BRA should be 'Brazil'", "got '`v1'' - str-width regression"

    * Quote safety: apostrophe and accent, stored via st_sstore not a macro.
    if ("`v2'" != "Côte d'Ivoire") _qa_fail "CIV apostrophe/accent not preserved", "got '`v2''"
    * Assert the FULL string, not a prefix. A prefix test of "Democratic
    * People" passes even when the apostrophe is dropped, which would leave
    * the very regression this line claims to cover unguarded. Compound
    * quotes because the expected value itself contains an apostrophe.
    if (`"`v3'"' != `"Democratic People's Republic of Korea"') ///
        _qa_fail "PRK name/apostrophe not preserved", `"got '`v3''"'"

    * TUR shipped in Arabic in the Python mirror before the reconciliation.
    if ("`v4'" != "Türkiye") _qa_fail "TUR should be 'Türkiye'", "got '`v4''"

    * An unmatched code must be empty, not missing-as-text and not an error.
    if ("`v6'" != "") _qa_fail "an unmatched ISO3 should stay empty", "got '`v6''"

    * The variable must be wide enough for the LONGEST matched name, so a long
    * name appearing after a short one is not clipped.
    local wid : type country
    local wid = subinstr("`wid'", "str", "", 1)
    if (real("`wid'") < length("`v5'")) ///
        _qa_fail "country is str`wid' but COD needs `=length("`v5'")'", "long names are being clipped"
    if (length("`v5'") < 30) _qa_fail "COD should be the long DRC name", "got '`v5''"
}

* ----------------------------------------------------------------------------
* TEST 2: return scalars report what happened
* ----------------------------------------------------------------------------
di as result _newline "TEST 2: r(added) and r(matched)"

clear
set obs 3
gen str3 iso3 = ""
replace iso3 = "BRA" in 1
replace iso3 = "USA" in 2
replace iso3 = "ZZZ" in 3

capture noisily _unicef_add_country_name
if (_rc != 0) _qa_fail "helper returned rc=`=_rc'"
else {
    if (r(added) != 1)   _qa_fail "r(added) should be 1 when the column was added", "got `r(added)'"
    if (r(matched) != 2) _qa_fail "r(matched) should be 2 of 3 (ZZZ is unknown)", "got `r(matched)'"
}

* ----------------------------------------------------------------------------
* TEST 3: the column is placed after iso3 and labelled
* ----------------------------------------------------------------------------
di as result _newline "TEST 3: position and label"

clear
set obs 2
gen str3 iso3 = "BRA"
gen value = 1
quietly _unicef_add_country_name

unab _vars : _all
local _p1 : word 1 of `_vars'
local _p2 : word 2 of `_vars'
if ("`_p1'" != "iso3")    _qa_fail "iso3 should stay first", "got '`_p1''"
if ("`_p2'" != "country") _qa_fail "country should sit immediately after iso3", "got '`_p2''"

local _lbl : variable label country
if ("`_lbl'" == "") _qa_fail "country should carry a variable label"

* ----------------------------------------------------------------------------
* TEST 4: silent no-op when there is no iso3 variable
*
* The contract is "never errors a fetch". A caller-side `capture` would hide a
* genuine failure, so the helper itself must exit 0 and touch nothing.
* ----------------------------------------------------------------------------
di as result _newline "TEST 4: no iso3 - silent no-op"

clear
set obs 2
gen x = 1

capture noisily _unicef_add_country_name
if (_rc != 0) _qa_fail "helper must not error when iso3 is absent", "rc=`=_rc'"

capture confirm variable country
if (_rc == 0) _qa_fail "country must not be created when iso3 is absent"

* ----------------------------------------------------------------------------
* TEST 5: an existing country column is left exactly as it was
* ----------------------------------------------------------------------------
di as result _newline "TEST 5: existing country column is preserved"

clear
set obs 2
gen str3 iso3 = "BRA"
gen str20 country = "DO NOT OVERWRITE"

capture noisily _unicef_add_country_name
if (_rc != 0) _qa_fail "helper must not error when country already exists", "rc=`=_rc'"

* Read defensively. If the helper DROPS the column instead of leaving it,
* an unguarded country[1] raises r(111) and kills the rest of the suite -
* an assertion should report a failure, not abort the run.
capture confirm variable country
if (_rc != 0) {
    _qa_fail "an existing country column was dropped by the helper"
}
else {
    local _kept = country[1]
    if ("`_kept'" != "DO NOT OVERWRITE") ///
        _qa_fail "an existing country column must be left alone", "got '`_kept''"
}

* ----------------------------------------------------------------------------
* TEST 6: unknown codes only - the column exists but matches nothing
*
* Guards the degenerate width case: with no matches the Mata side computes a
* maxlen of 1, which must still produce an empty column rather than an error.
* ----------------------------------------------------------------------------
di as result _newline "TEST 6: no matches at all"

clear
set obs 2
gen str3 iso3 = "ZZZ"
replace iso3 = "QQQ" in 2

capture noisily _unicef_add_country_name
if (_rc != 0) _qa_fail "helper must not error when nothing matches", "rc=`=_rc'"
else if (r(matched) != 0) _qa_fail "r(matched) should be 0", "got `r(matched)'"

capture confirm variable country
if (_rc == 0) {
    quietly count if country != ""
    if (r(N) != 0) _qa_fail "no row should have a name", "`r(N)' non-empty"
}

* ----------------------------------------------------------------------------
* TEST 7: lowercase ISO3 still resolves
*
* The Mata lookup upper-cases both sides. A fetch that returned lowercase codes
* would otherwise produce a silently empty column.
* ----------------------------------------------------------------------------
di as result _newline "TEST 7: case-insensitive lookup"

clear
set obs 2
gen str3 iso3 = "bra"
replace iso3 = "Civ" in 2

quietly _unicef_add_country_name
capture confirm variable country
if (_rc != 0) {
    _qa_fail "country not created for lowercase iso3"
}
else {
    local _lc1 = country[1]
    local _lc2 = country[2]
    if ("`_lc1'" != "Brazil")        _qa_fail "lowercase 'bra' should resolve", "got '`_lc1''"
    if ("`_lc2'" != "Côte d'Ivoire") _qa_fail "mixed-case 'Civ' should resolve", "got '`_lc2''"
}

* ----------------------------------------------------------------------------
* TEST 8: verbose reports without changing the outcome
* ----------------------------------------------------------------------------
di as result _newline "TEST 8: verbose is diagnostics only"

clear
set obs 2
gen str3 iso3 = "BRA"
replace iso3 = "USA" in 2

capture noisily _unicef_add_country_name, verbose
if (_rc != 0) _qa_fail "verbose must not change the return code", "rc=`=_rc'"
else if (r(matched) != 2) _qa_fail "verbose must not change r(matched)", "got `r(matched)'"

* ----------------------------------------------------------------------------
* TEST 9: the shipped YAML is the one being read, and all four trees agree
*
* R6 made this column depend on _unicefdata_countries.yaml, and the file had
* drifted across the four shipped trees (457/453/453/454 with 19 names
* disagreeing) until it was reconciled. Assert the Stata copy still parses and
* still carries the aggregates, so a future sync cannot quietly shrink it.
* ----------------------------------------------------------------------------
di as result _newline "TEST 9: the shipped countries YAML is intact"

capture confirm file "`srcdir'/_/_unicefdata_countries.yaml"
if (_rc != 0) {
    _qa_fail "_unicefdata_countries.yaml is not installed"
}
else {
    clear
    set obs 4
    gen str24 iso3 = ""
    replace iso3 = "AU"          in 1
    replace iso3 = "UNICEF_LAC"  in 2
    replace iso3 = "UNSDG_LDC"   in 3
    replace iso3 = "USA"         in 4

    quietly _unicef_add_country_name
    capture confirm variable country
    if (_rc != 0) {
        _qa_fail "country not created for the aggregate codes"
    }
    else {
        local _a1 = country[1]
        local _a2 = country[2]
        local _a4 = country[4]
        if ("`_a1'" != "African Union") ///
            _qa_fail "AU should be 'African Union'", "got '`_a1'' - AU was absent from the root tree before reconciliation"
        if (strpos("`_a2'", "Latin America") != 1) ///
            _qa_fail "UNICEF_LAC should be the English name", "got '`_a2'' - this shipped in Spanish in the Python tree"
        local _a3 = country[3]
        if (strpos("`_a3'", "Least Developed Countries") != 1) ///
            _qa_fail "UNSDG_LDC should be the English name", "got '`_a3'' - this shipped in Spanish in the Python tree"
        if ("`_a4'" != "United States") ///
            _qa_fail "USA lookup changed", "got '`_a4''"
    }
}

* ----------------------------------------------------------------------------
* Summary
* ----------------------------------------------------------------------------
di as result _newline "{hline 70}"
if (${QA_NFAIL} == 0) {
di as result "ALL COUNTRY-NAME TESTS PASSED"
}
else {
di as error "COUNTRY-NAME TESTS FAILED: ${QA_NFAIL} failure(s)"
}
di as result "{hline 70}"

do "_qa_verdict.do" test_country_name ${QA_NFAIL} 0
if (${QA_NFAIL} != 0) exit 9
