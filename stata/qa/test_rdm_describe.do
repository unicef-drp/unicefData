/*******************************************************************************
* test_rdm_describe.do - Offline smoke test for the RDM metadata surface
*
* Exercises (Phase 2 of docs/RDM_INTEGRATION_PLAN.md, Stata):
*   1. __unicef_rdm_lookup   - YAML block parser (matched / unmatched / missing)
*   2. unicefdata describe   - formatted RDM metadata block + graceful paths
*   3. default RDM enrichment - rdm_* chars + compact display block ON BY
*      DEFAULT after a fetch (offline fromfile() fixture, log-capture checks)
*   4. opt-outs              - nordmmeta suppresses chars AND display;
*      nochar suppresses chars only; bulk sets chars without display
*
* Fully offline: runs against the repo copies of
*   src/_/_unicefdata_indicators.yaml         (RDM-enriched)
*   src/_/_unicefdata_indicator_details.yaml  (long-form texts)
* PLUS is pointed at the repo src/ tree so no auto-setup download is triggered.
*
* Run from stata/qa in batch mode:
*   "D:\Program Files\Stata17\StataMP-64.exe" /e do test_rdm_describe.do
* Stata batch always exits 0 - scrape the log for "r(" error codes; the
* sentinel line "ALL RDM SMOKE TESTS PASSED" marks success.
*
* STYLE RULE (learned the hard way, roadmap pass 3b finding 5): NEVER wrap an
* assertion's display in a multi-line brace block -
*     if (cond) {
*         di as error "  FAIL: ..."
*         local ++n_fail
*     }
* Under /e batch such a block can report GREEN without ever executing (the
* run ends with "program error: matching close brace not found"), so the
* assertion silently stops asserting.  Every assertion here is a ONE-LINE
* call to the _qa_fail helper defined below; 105 blocks were converted (101
* _qa_fail assertions plus the 4 sweep counter/report blocks).
*******************************************************************************/

clear all
set more off
* Wide lines so multi-word log-scan needles never split across SMCL wraps
set linesize 255
discard

* ----------------------------------------------------------------------------
* Resolve the repo src directory (test must be run from stata/qa)
* ----------------------------------------------------------------------------
capture confirm file "../src/u/unicefdata.ado"
if (_rc != 0) {
    di as error "test_rdm_describe.do must be run from the stata/qa directory"
    exit 601
}
local qadir = c(pwd)
quietly cd "../src"
local srcdir = c(pwd)
local srcdir = subinstr("`srcdir'", "\", "/", .)
quietly cd "`qadir'"

di as result "=== RDM describe + default-enrichment smoke test ==="
di as text "Source directory: `srcdir'"

* Point PLUS at the repo src tree (letter-subdir layout: u/ _/ g/ y/) so the
* first-use auto-setup check passes offline and helpers resolve repo YAMLs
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
adopath ++ "`srcdir'/g"
adopath ++ "`srcdir'/y"

local ind_yaml "`srcdir'/_/_unicefdata_indicators.yaml"
local det_yaml "`srcdir'/_/_unicefdata_indicator_details.yaml"
local n_fail 0

* ----------------------------------------------------------------------------
* Assertion helper: prints the failure and counts it in a GLOBAL (the counter
* has to survive the program call).  Every assertion in this file is a
* ONE-LINE call to it - see the STYLE RULE in the header.
* ----------------------------------------------------------------------------
capture program drop _qa_fail
program define _qa_fail
    args msg detail
    di as error `"  FAIL: `msg'"'
    if (`"`detail'"' != "") di as error `"        `detail'"'
    global QA_NFAIL = ${QA_NFAIL} + 1
end
global QA_NFAIL = 0

* ----------------------------------------------------------------------------
* TEST 1: __unicef_rdm_lookup on an RDM-matched indicator
* ----------------------------------------------------------------------------
di as result _newline "TEST 1: lookup parser - matched indicator (CME_MRY0T4)"
capture noisily __unicef_rdm_lookup, yamlfile("`ind_yaml'") indicator(CME_MRY0T4)
if (_rc != 0) _qa_fail "parser returned rc=`=_rc'"
else {
    if (r(found) != 1) _qa_fail "CME_MRY0T4 not found in enriched YAML"
    if ("`r(f_rdm_id)'" != "138") _qa_fail "expected rdm_id 138, got '`r(f_rdm_id)''"
    if (`"`r(f_sector)'"' != "Child mortality") _qa_fail `"expected sector 'Child mortality', got '`r(f_sector)''"'
    if (`"`r(f_definition)'"' != "Probability of dying between birth and exactly 5 years of age, expressed per 1,000 live births") _qa_fail "definition mismatch (folded-line rejoin broken?)" `"got: `r(f_definition)'"'
    * related_indicators spans several folded YAML lines - must end with CME_MRM0
    local _rel `"`r(f_related_indicators)'"'
    local _rel_len = length(`"`_rel'"')
    if (substr(`"`_rel'"', `_rel_len' - 7, 8) != "CME_MRM0") _qa_fail "related_indicators truncated (folded-line rejoin broken?)" `"got: `_rel'"'
    di as text "  found=" r(found) " rdm_id=`r(f_rdm_id)' sector=`r(f_sector)'"
    di as text "  related_indicators length: `_rel_len' chars (rejoined across folded lines)"
}

* ----------------------------------------------------------------------------
* TEST 2: lookup parser - registry indicator without RDM record (COD_*)
* ----------------------------------------------------------------------------
di as result _newline "TEST 2: lookup parser - unmatched indicator (COD_BLADDER_CANCER)"
capture noisily __unicef_rdm_lookup, yamlfile("`ind_yaml'") indicator(COD_BLADDER_CANCER)
if (_rc != 0) _qa_fail "parser returned rc=`=_rc'"
else {
    if (r(found) != 1) _qa_fail "COD_BLADDER_CANCER should exist in the registry"
    if ("`r(f_rdm_id)'" != "") _qa_fail "COD_BLADDER_CANCER should have no rdm_id"
    di as text "  found=" r(found) " (no rdm_id, as expected)"
}

* ----------------------------------------------------------------------------
* TEST 3: lookup parser - nonexistent indicator
* ----------------------------------------------------------------------------
di as result _newline "TEST 3: lookup parser - nonexistent indicator"
capture __unicef_rdm_lookup, yamlfile("`ind_yaml'") indicator(ZZZ_NOT_A_CODE)
if (_rc != 0) _qa_fail "parser errored (rc=`=_rc') instead of found=0"
else if (r(found) != 0) _qa_fail "ZZZ_NOT_A_CODE should not be found"
else {
    di as text "  found=0, as expected"
}

* ----------------------------------------------------------------------------
* TEST 4: lookup parser - long-form details file
* ----------------------------------------------------------------------------
di as result _newline "TEST 4: lookup parser - details file (CME_MRY0T4 rationale)"
capture __unicef_rdm_lookup, yamlfile("`det_yaml'") indicator(CME_MRY0T4)
if (_rc != 0 | r(found) != 1) _qa_fail "CME_MRY0T4 not found in details YAML (rc=`=_rc')"
else if (`"`r(f_rationale)'"' == "") _qa_fail "rationale is empty in details YAML"
else {
    di as text "  rationale present (" length(`"`r(f_rationale)'"') " chars)"
}

* ----------------------------------------------------------------------------
* TEST 5: describe subcommand - matched indicator (offline, local details)
* ----------------------------------------------------------------------------
di as result _newline "TEST 5: unicefdata describe, indicator(CME_MRY0T4)"
capture noisily unicefdata describe, indicator(CME_MRY0T4)
if (_rc != 0) _qa_fail "describe returned rc=`=_rc'"
else {
    if (r(found_rdm) != 1) _qa_fail "r(found_rdm) should be 1"
    if ("`r(rdm_id)'" != "138") _qa_fail "expected r(rdm_id) 138, got '`r(rdm_id)''"
    if (r(has_details) != 1) _qa_fail "r(has_details) should be 1 (details file is local)"
    if (`"`r(name)'"' == "") _qa_fail "r(name) is empty"
}

* ----------------------------------------------------------------------------
* TEST 6: describe subcommand - graceful no-RDM path
* ----------------------------------------------------------------------------
di as result _newline "TEST 6: describe on indicator without RDM record"
capture noisily unicefdata describe, indicator(COD_BLADDER_CANCER)
if (_rc != 0) _qa_fail "no-RDM path should exit cleanly (rc=`=_rc')"
else if (r(found_rdm) != 0) _qa_fail "r(found_rdm) should be 0"

* ----------------------------------------------------------------------------
* TEST 7: describe subcommand - unknown indicator errors with 111
* ----------------------------------------------------------------------------
di as result _newline "TEST 7: describe on unknown indicator (expect r(111))"
capture unicefdata describe, indicator(ZZZ_NOT_A_CODE)
if (_rc != 111) _qa_fail "expected rc=111, got rc=`=_rc'"
else {
    di as text "  rc=111, as expected"
}

* ----------------------------------------------------------------------------
* Mata helper for TESTs 8-9c: scan a captured plain-text log for a needle
* (quote-safe: file content never passes through macro interpolation)
* ----------------------------------------------------------------------------
capture mata: mata drop _qa_log_has()
mata:
void _qa_log_has(string scalar fname, string scalar needle, string scalar lname)
{
    real scalar   fh, hit, n
    string scalar line

    fh = _fopen(fname, "r")
    if (fh < 0) {
        st_local(lname, "-1")                  // log file missing/unreadable
        return
    }
    hit = 0
    while ((line = fget(fh)) != J(0, 0, "")) {
        n = strlen(line)
        if (n > 0 & substr(line, n, 1) == char(13)) line = substr(line, 1, n - 1)
        if (strpos(line, needle) > 0) hit = 1
    }
    fclose(fh)
    st_local(lname, strofreal(hit))
}
end

* ----------------------------------------------------------------------------
* TEST 8: DEFAULT fetch sets rdm_* chars AND prints the compact RDM block
*         (offline fromfile() fixture; display captured via a named log)
* ----------------------------------------------------------------------------
di as result _newline "TEST 8: default fetch - rdm_* chars + compact RDM display block"
tempfile fixture
tempname fh
file open `fh' using "`fixture'", write text replace
file write `fh' "ref_area,indicator,time_period,obs_value,sex" _n
file write `fh' "BRA,CME_MRY0T4,2019,14.7,_T" _n
file write `fh' "BRA,CME_MRY0T4,2020,14.4,_T" _n
file close `fh'

tempfile dlog8
capture log close rdmdisp8
log using "`dlog8'.log", text name(rdmdisp8)
capture noisily unicefdata, indicator(CME_MRY0T4) fromfile("`fixture'") clear
local rc8 = _rc
capture log close rdmdisp8
if (`rc8' != 0) _qa_fail "default fetch returned rc=`rc8'"
else {
    local c_def : char _dta[rdm_definition_CME_MRY0T4]
    local c_sec : char _dta[rdm_sector_CME_MRY0T4]
    local c_dom : char _dta[rdm_domain_CME_MRY0T4]
    if (`"`c_def'"' == "") _qa_fail "_dta[rdm_definition_CME_MRY0T4] not set by default"
    if (`"`c_sec'"' != "Child mortality") _qa_fail `"_dta[rdm_sector_CME_MRY0T4] = '`c_sec'' (expected 'Child mortality')"'
    if (`"`c_dom'"' != "Child mortality") _qa_fail `"_dta[rdm_domain_CME_MRY0T4] = '`c_dom'' (expected 'Child mortality')"'
    mata: _qa_log_has(st_local("dlog8") + ".log", "RDM Reference Metadata", "has_block8")
    mata: _qa_log_has(st_local("dlog8") + ".log", "unicefdata describe, indicator(CME_MRY0T4)", "has_tip8")
    if ("`has_block8'" != "1") _qa_fail "default fetch did not print the RDM block (log scan=`has_block8')"
    if ("`has_tip8'" != "1") _qa_fail "compact RDM block is missing the describe tip (log scan=`has_tip8')"
    if (`"`c_def'"' != "" & "`has_block8'" == "1" & "`has_tip8'" == "1") {
        di as text "  rdm_definition char: " substr(`"`c_def'"', 1, 60) "..."
        di as text "  rdm_sector char:     `c_sec'"
        di as text "  compact RDM block + describe tip present in the log"
    }
}

* ----------------------------------------------------------------------------
* TEST 8b: default char-name truncation for a long hyphenated code
*          ECD_CHLD_24-59M_ADLT_SRC (24 chars) -> suffix ECD_CHLD_24_94011
*          (first 11 sanitized chars + "_" + 5-digit Mata hash1() tag)
* ----------------------------------------------------------------------------
di as result _newline "TEST 8b: default char truncation for ECD_CHLD_24-59M_ADLT_SRC"
tempfile fixture2
tempname fh2
file open `fh2' using "`fixture2'", write text replace
file write `fh2' "ref_area,indicator,time_period,obs_value,sex" _n
file write `fh2' "BRA,ECD_CHLD_24-59M_ADLT_SRC,2019,55.1,_T" _n
file close `fh2'

capture noisily unicefdata, indicator(ECD_CHLD_24-59M_ADLT_SRC) fromfile("`fixture2'") clear
if (_rc != 0) _qa_fail "default fetch returned rc=`=_rc'"
else {
    local c_def : char _dta[rdm_definition_ECD_CHLD_24_94011]
    if (`"`c_def'"' == "") _qa_fail "_dta[rdm_definition_ECD_CHLD_24_94011] not set (truncation scheme changed?)"
    else {
        di as text "  truncated char name OK: rdm_definition_ECD_CHLD_24_94011"
    }
}

* ----------------------------------------------------------------------------
* TEST 9: nochar alone suppresses the rdm_* chars but NOT the display block
* ----------------------------------------------------------------------------
di as result _newline "TEST 9: nochar - no rdm_* chars, display block still prints"
tempfile dlog9
capture log close rdmdisp9
log using "`dlog9'.log", text name(rdmdisp9)
capture noisily unicefdata, indicator(CME_MRY0T4) fromfile("`fixture'") nochar clear
local rc9 = _rc
capture log close rdmdisp9
if (`rc9' != 0) _qa_fail "fetch with nochar returned rc=`rc9'"
else {
    local c_def : char _dta[rdm_definition_CME_MRY0T4]
    if (`"`c_def'"' != "") _qa_fail "rdm chars written despite nochar"
    mata: _qa_log_has(st_local("dlog9") + ".log", "RDM Reference Metadata", "has_block9")
    if ("`has_block9'" != "1") _qa_fail "nochar must not suppress the RDM display block (log scan=`has_block9')"
    if (`"`c_def'"' == "" & "`has_block9'" == "1") {
        di as text "  no rdm chars + display block present, as expected"
    }
}

* ----------------------------------------------------------------------------
* TEST 9b: nordmmeta suppresses BOTH the rdm_* chars and the display block
* ----------------------------------------------------------------------------
di as result _newline "TEST 9b: nordmmeta - no rdm_* chars, no display block"
tempfile dlog9b
capture log close rdmdisp9b
log using "`dlog9b'.log", text name(rdmdisp9b)
capture noisily unicefdata, indicator(CME_MRY0T4) fromfile("`fixture'") nordmmeta clear
local rc9b = _rc
capture log close rdmdisp9b
if (`rc9b' != 0) _qa_fail "fetch with nordmmeta returned rc=`rc9b'"
else {
    local c_def : char _dta[rdm_definition_CME_MRY0T4]
    if (`"`c_def'"' != "") _qa_fail "rdm chars written despite nordmmeta"
    mata: _qa_log_has(st_local("dlog9b") + ".log", "RDM Reference Metadata", "has_block9b")
    if ("`has_block9b'" != "0") _qa_fail "RDM display block printed despite nordmmeta (log scan=`has_block9b')"
    if (`"`c_def'"' == "" & "`has_block9b'" == "0") {
        di as text "  no rdm chars + no display block, as expected"
    }
}

* ----------------------------------------------------------------------------
* TEST 9c: bulk path (indicator(all)) sets rdm_* chars via levelsof but
*          skips the display block
* ----------------------------------------------------------------------------
di as result _newline "TEST 9c: bulk fetch - chars set via levelsof, no display block"
tempfile dlog9c
capture log close rdmdisp9c
log using "`dlog9c'.log", text name(rdmdisp9c)
capture noisily unicefdata, dataflow(GLOBAL_DATAFLOW) indicator(all) fromfile("`fixture'") clear
local rc9c = _rc
capture log close rdmdisp9c
if (`rc9c' != 0) _qa_fail "bulk fetch returned rc=`rc9c'"
else {
    local c_sec : char _dta[rdm_sector_CME_MRY0T4]
    if (`"`c_sec'"' != "Child mortality") _qa_fail `"bulk path did not set _dta[rdm_sector_CME_MRY0T4] (got '`c_sec'')"'
    mata: _qa_log_has(st_local("dlog9c") + ".log", "RDM Reference Metadata", "has_block9c")
    if ("`has_block9c'" != "0") _qa_fail "bulk fetch printed the RDM display block (log scan=`has_block9c')"
    if (`"`c_sec'"' == "Child mortality" & "`has_block9c'" == "0") {
        di as text "  bulk chars set via levelsof + no display block, as expected"
    }
}

* ----------------------------------------------------------------------------
* TEST 10: describe on HVA_PREV_STIGMA - value starts with an apostrophe in
*          the YAML and contains closing parentheses (old parser: r(133));
*          the numbered-list definition must render clean, with no literal
*          YAML/compound-quote wrapper characters left in the value
* ----------------------------------------------------------------------------
di as result _newline "TEST 10: describe HVA_PREV_STIGMA (apostrophe + parenthesis value)"
capture noisily unicefdata describe, indicator(HVA_PREV_STIGMA)
if (_rc != 0) _qa_fail "describe returned rc=`=_rc'"
else {
    if (r(found_rdm) != 1) _qa_fail "r(found_rdm) should be 1"
    * Content checks done in Mata (quote-safe: no macro interpolation)
    mata: st_local("ok_text", strofreal(strpos(st_global("r(definition)"), "Would you buy fresh vegetables") > 0))
    mata: st_local("ok_wrap", strofreal(substr(st_global("r(definition)"), 1, 1) != "'" & strpos(st_global("r(definition)"), char(96) + char(34)) == 0))
    if ("`ok_text'" != "1") _qa_fail "numbered-list definition text missing/garbled"
    if ("`ok_wrap'" != "1") _qa_fail "definition carries literal quote-wrapper characters"
    if ("`ok_text'`ok_wrap'" == "11") {
        di as text "  definition renders clean (numbered list intact, no wrapper chars)"
    }
}

* ----------------------------------------------------------------------------
* TEST 11: details lookup for a code AFTER line 526 of the details file
*          (one of the 328 lookups that failed r(132) before the Mata core:
*          every block past the MG_* legal-instruments line was unreachable).
*          WT_ADLS_15-19_LAB_FRC_UNEMP is the last block of the file.
* ----------------------------------------------------------------------------
di as result _newline "TEST 11: details lookup past line 526 (WT_ADLS_15-19_LAB_FRC_UNEMP)"
capture __unicef_rdm_lookup, yamlfile("`det_yaml'") indicator(WT_ADLS_15-19_LAB_FRC_UNEMP)
if (_rc != 0) _qa_fail "parser returned rc=`=_rc' (quote sequence at line 526 still breaks the scan?)"
else if (r(found) != 1) _qa_fail "WT_ADLS_15-19_LAB_FRC_UNEMP not found in details YAML"
else {
    mata: st_local("_dlen", strofreal(strlen(st_global("r(f_definition)"))))
    if (`_dlen' <= 0) _qa_fail "long-form definition is empty"
    else {
        di as text "  long-form definition present (`_dlen' chars) from the last block of the file"
    }
}

* ----------------------------------------------------------------------------
* TEST 12: MG_RTCN_RGHTS - details definition legitimately ENDS with a double
*          quote (line 526, the "' sequence). The value must keep its closing
*          double quote and carry no trailing YAML quote wrapper.
* ----------------------------------------------------------------------------
di as result _newline "TEST 12: MG_RTCN_RGHTS definition ending in a double quote"
capture __unicef_rdm_lookup, yamlfile("`det_yaml'") indicator(MG_RTCN_RGHTS)
if (_rc != 0 | r(found) != 1) _qa_fail "MG_RTCN_RGHTS lookup failed (rc=`=_rc')"
else {
    mata: st_local("ok_end", strofreal(substr(st_global("r(f_definition)"), strlen(st_global("r(f_definition)")), 1) == char(34)))
    mata: st_local("ok_nowrap", strofreal(substr(st_global("r(f_definition)"), strlen(st_global("r(f_definition)")) - 1, 2) != char(34) + "'" & substr(st_global("r(f_definition)"), 1, 1) != "'"))
    if ("`ok_end'" != "1") _qa_fail "definition should end with a double quote (content mangled)"
    if ("`ok_nowrap'" != "1") _qa_fail "definition carries a literal YAML quote wrapper"
    if ("`ok_end'`ok_nowrap'" == "11") {
        di as text "  definition preserved verbatim, ends with the closing double quote"
    }
}
capture noisily unicefdata describe, indicator(MG_RTCN_RGHTS)
if (_rc != 0) _qa_fail "describe MG_RTCN_RGHTS returned rc=`=_rc'"

* ----------------------------------------------------------------------------
* TEST 13: describe with the ind() abbreviation (proper syntax parsing) and
*          forwarded nodownload option
* ----------------------------------------------------------------------------
di as result _newline "TEST 13: unicefdata describe, ind(CME_MRY0T4) nodownload"
capture unicefdata describe, ind(CME_MRY0T4) nodownload
if (_rc != 0) _qa_fail "abbreviated describe returned rc=`=_rc'"
else if (r(found_rdm) != 1) _qa_fail "r(found_rdm) should be 1 via ind() abbreviation"
else {
    di as text "  ind() abbreviation accepted, options forwarded"
}

* ----------------------------------------------------------------------------
* TEST 14: FULL SWEEP - every indicator code in BOTH YAML files must look up
*          with zero errors (the reviewer's 1,207-lookup sweep: 738 registry
*          codes + 469 details codes; 328 details lookups failed r(132)
*          before the Mata parsing core)
* ----------------------------------------------------------------------------
di as result _newline "TEST 14: full sweep - all codes in both YAML files"

capture mata: mata drop _qa_rdm_codes()
mata:
void _qa_rdm_codes(string scalar fname, string scalar lname)
{
    real scalar   fh, in_ind, n
    string scalar line, codes

    fh = _fopen(fname, "r")
    if (fh < 0) {
        st_local(lname, "")
        return
    }
    in_ind = 0
    codes  = ""
    while ((line = fget(fh)) != J(0, 0, "")) {
        n = strlen(line)
        if (n > 0 & substr(line, n, 1) == char(13)) line = substr(line, 1, n - 1)
        if (in_ind == 0) {
            if (line == "indicators:") in_ind = 1
            continue
        }
        if (regexm(line, "^  ([A-Za-z0-9_.-]+):$")) codes = codes + " " + regexs(1)
    }
    fclose(fh)
    st_local(lname, strtrim(codes))
}
end

timer clear 90
timer on 90

* --- Sweep 1: enriched indicators file (821 codes) ---
mata: _qa_rdm_codes(st_local("ind_yaml"), "sweep_ind_codes")
local n_ind_codes : word count `sweep_ind_codes'
local n_ind_err 0
local n_ind_nf 0
foreach c of local sweep_ind_codes {
    capture __unicef_rdm_lookup, yamlfile("`ind_yaml'") indicator(`c')
    local _src = _rc
    local _sfound = 0
    if (`_src' == 0) local _sfound = r(found)
    if (`_src' != 0) local ++n_ind_err
    if (`_src' != 0) di as error "    sweep error rc=`_src' on `c' (indicators file)"
    if (`_src' == 0 & `_sfound' != 1) local ++n_ind_nf
    if (`_src' == 0 & `_sfound' != 1) di as error "    sweep not-found on `c' (indicators file)"
}

* --- Sweep 2: long-form details file (469 codes) ---
mata: _qa_rdm_codes(st_local("det_yaml"), "sweep_det_codes")
local n_det_codes : word count `sweep_det_codes'
local n_det_err 0
local n_det_nf 0
foreach c of local sweep_det_codes {
    capture __unicef_rdm_lookup, yamlfile("`det_yaml'") indicator(`c')
    local _src = _rc
    local _sfound = 0
    if (`_src' == 0) local _sfound = r(found)
    if (`_src' != 0) local ++n_det_err
    if (`_src' != 0) di as error "    sweep error rc=`_src' on `c' (details file)"
    if (`_src' == 0 & `_sfound' != 1) local ++n_det_nf
    if (`_src' == 0 & `_sfound' != 1) di as error "    sweep not-found on `c' (details file)"
}

timer off 90
quietly timer list 90
local sweep_secs = r(t90)

local n_total = `n_ind_codes' + `n_det_codes'
di as text "  swept " as result "`n_ind_codes'" as text " indicators-file codes + " ///
    as result "`n_det_codes'" as text " details-file codes = " as result "`n_total'" ///
    as text " lookups in " as result %6.1f `sweep_secs' as text "s"
if (`n_ind_codes' < 700 | `n_det_codes' < 400) _qa_fail "sweep code extraction incomplete (`n_ind_codes'/`n_det_codes')"
if (`n_ind_err' + `n_det_err' > 0) _qa_fail "sweep hit `=`n_ind_err'+`n_det_err'' parser error(s)"
if (`n_ind_nf' + `n_det_nf' > 0) _qa_fail "sweep hit `=`n_ind_nf'+`n_det_nf'' not-found code(s)"
if (`n_ind_err' + `n_det_err' + `n_ind_nf' + `n_det_nf' == 0) {
    di as text "  zero errors, zero not-found - sweep clean"
}

* ----------------------------------------------------------------------------
* TEST 15: verbose fetch prints the FULLER RDM block (12d: Flags + Related,
*          not the compact default) and info() prints the RDM block after
*          Description - both must run cleanly offline
* ----------------------------------------------------------------------------
di as result _newline "TEST 15: verbose fetch fuller RDM block + info() RDM block"
tempfile dlog15
capture log close rdmdisp15
log using "`dlog15'.log", text name(rdmdisp15)
capture noisily unicefdata, indicator(CME_MRY0T4) fromfile("`fixture'") verbose clear
local rc15 = _rc
capture log close rdmdisp15
if (`rc15' != 0) _qa_fail "fetch with verbose returned rc=`rc15'"
else {
    mata: _qa_log_has(st_local("dlog15") + ".log", "RDM Reference Metadata", "has_block15")
    mata: _qa_log_has(st_local("dlog15") + ".log", "Flags:", "has_flags15")
    if ("`has_block15'" != "1") _qa_fail "verbose fetch did not print the RDM block (log scan=`has_block15')"
    if ("`has_flags15'" != "1") _qa_fail "verbose fetch lost the fuller block's Flags line (log scan=`has_flags15')"
    if ("`has_block15'`has_flags15'" == "11") {
        di as text "  verbose fuller RDM block (with Flags) present in the log"
    }
}
capture noisily unicefdata, info(CME_MRY0T4)
if (_rc != 0) _qa_fail "info(CME_MRY0T4) returned rc=`=_rc'"

* ----------------------------------------------------------------------------
* TEST 15b: the merged info() card - header SDG right-aligned, long-form
*           sections, Related links line, Links line; URN only under verbose
* ----------------------------------------------------------------------------
di as result _newline "TEST 15b: merged info() card layout"
tempfile dlog15b
capture log close rdmdisp15b
log using "`dlog15b'.log", text name(rdmdisp15b)
capture noisily unicefdata, info(CME_MRY0T4)
local rc15b = _rc
capture log close rdmdisp15b
if (`rc15b' != 0) _qa_fail "info() returned rc=`rc15b'"
else {
    mata: _qa_log_has(st_local("dlog15b") + ".log", "SDG 3.2.1", "has_sdg15b")
    mata: _qa_log_has(st_local("dlog15b") + ".log", "Why it matters", "has_why15b")
    mata: _qa_log_has(st_local("dlog15b") + ".log", "Related (", "has_rel15b")
    mata: _qa_log_has(st_local("dlog15b") + ".log", "Links", "has_lnk15b")
    mata: _qa_log_has(st_local("dlog15b") + ".log", "+22 more", "has_more15b")
    mata: _qa_log_has(st_local("dlog15b") + ".log", "urn:sdmx", "has_urn15b")
    if ("`has_sdg15b'" != "1") _qa_fail "card header lost the SDG target (log scan=`has_sdg15b')"
    if ("`has_why15b'" != "1") _qa_fail "card lost the Why it matters section (log scan=`has_why15b')"
    if ("`has_rel15b'" != "1" | "`has_more15b'" != "1") _qa_fail "card lost the Related (N) / +K more line (`has_rel15b'/`has_more15b')"
    if ("`has_lnk15b'" != "1") _qa_fail "card lost the Links line (log scan=`has_lnk15b')"
    if ("`has_urn15b'" != "0") _qa_fail "URN printed on the default card (verbose-only now)"
    if ("`has_sdg15b'`has_why15b'`has_rel15b'`has_lnk15b'`has_more15b'`has_urn15b'" == "111110") {
        di as text "  merged card: SDG header, sections, Related/Links, URN demoted - OK"
    }
}

* ----------------------------------------------------------------------------
* TEST 16: Mata \n unescape in double-quoted scalars (JSON escape order):
*          \n\n -> real paragraph break; \\n stays a literal backslash-n
* ----------------------------------------------------------------------------
di as result _newline "TEST 16: parser unescapes \n in double-quoted scalars"
tempfile para_yaml
tempname pfh
file open `pfh' using "`para_yaml'", write text replace
file write `pfh' "indicators:" _n
file write `pfh' "  QA_PARA_TEST:" _n
file write `pfh' "    rdm_id: 999" _n
file write `pfh' `"    definition: "Para one.\n\nPara two.""' _n
file write `pfh' `"    oddball: "keep a\\nb literal""' _n
file close `pfh'

capture __unicef_rdm_lookup, yamlfile("`para_yaml'") indicator(QA_PARA_TEST)
if (_rc != 0 | r(found) != 1) _qa_fail "QA_PARA_TEST lookup failed (rc=`=_rc')"
else {
    * definition: two-char \n escapes must have become real newlines
    mata: st_local("ok_nl",   strofreal(strpos(st_global("r(f_definition)"), char(10) + char(10)) > 0))
    mata: st_local("ok_lit",  strofreal(strpos(st_global("r(f_definition)"), "\n") == 0))
    * oddball: escaped backslash before n stays literal backslash-n
    mata: st_local("ok_bs",   strofreal(strpos(st_global("r(f_oddball)"), "a" + char(92) + "nb") > 0))
    mata: st_local("ok_nobn", strofreal(strpos(st_global("r(f_oddball)"), char(10)) == 0))
    if ("`ok_nl'" != "1") _qa_fail "\n\n was not converted to a real paragraph break"
    if ("`ok_lit'" != "1") _qa_fail "literal two-char \n escape text survives in the value"
    if ("`ok_bs'" != "1" | "`ok_nobn'" != "1") _qa_fail "\\n escape order broken (backslash-n mangled: `ok_bs'/`ok_nobn')"
    if ("`ok_nl'`ok_lit'`ok_bs'`ok_nobn'" == "1111") {
        di as text "  real newlines in, escape text out, \\n preserved - JSON escape order OK"
    }
}

* ----------------------------------------------------------------------------
* TEST 17: display tiering - default shows first paragraph with the
*          "(paragraph 1 of N ...)" annotation; fullmetadata shows all;
*          describe always shows all
* (CME_MRY0T4 limitations has 2 paragraphs; para 2 starts "Many countries
*  lack a single source")
* ----------------------------------------------------------------------------
di as result _newline "TEST 17: display tiers (default / fullmetadata / describe)"
local p2_needle "Many countries lack a single source"

tempfile dlog17a
capture log close rdmdisp17a
log using "`dlog17a'.log", text name(rdmdisp17a)
capture noisily unicefdata, indicator(CME_MRY0T4) fromfile("`fixture'") clear
local rc17a = _rc
capture log close rdmdisp17a
tempfile dlog17b
capture log close rdmdisp17b
log using "`dlog17b'.log", text name(rdmdisp17b)
capture noisily unicefdata, indicator(CME_MRY0T4) fromfile("`fixture'") fullmetadata clear
local rc17b = _rc
capture log close rdmdisp17b
tempfile dlog17c
capture log close rdmdisp17c
log using "`dlog17c'.log", text name(rdmdisp17c)
capture noisily unicefdata describe, indicator(CME_MRY0T4)
local rc17c = _rc
capture log close rdmdisp17c

if (`rc17a' != 0 | `rc17b' != 0 | `rc17c' != 0) _qa_fail "tier runs returned rc=`rc17a'/`rc17b'/`rc17c'"
else {
    mata: _qa_log_has(st_local("dlog17a") + ".log", "Why it matters", "has_why17")
    mata: _qa_log_has(st_local("dlog17a") + ".log", "paragraph 1 of", "has_ann17")
    mata: _qa_log_has(st_local("dlog17a") + ".log", st_local("p2_needle"), "has_p2_def")
    mata: _qa_log_has(st_local("dlog17b") + ".log", st_local("p2_needle"), "has_p2_full")
    mata: _qa_log_has(st_local("dlog17b") + ".log", "paragraph 1 of", "has_ann17b")
    mata: _qa_log_has(st_local("dlog17c") + ".log", st_local("p2_needle"), "has_p2_desc")
    if ("`has_why17'" != "1") _qa_fail "default block lost the Why it matters section"
    if ("`has_ann17'" != "1") _qa_fail "default block lost the (paragraph 1 of N) annotation"
    if ("`has_p2_def'" != "0") _qa_fail "default block printed paragraph 2 (tiering broken)"
    if ("`has_p2_full'" != "1") _qa_fail "fullmetadata did not print all paragraphs"
    if ("`has_ann17b'" != "0") _qa_fail "fullmetadata still carries the paragraph annotation"
    if ("`has_p2_desc'" != "1") _qa_fail "describe did not print all paragraphs"
    if ("`has_why17'`has_ann17'`has_p2_def'`has_p2_full'`has_ann17b'`has_p2_desc'" == "110101") {
        di as text "  tiering OK: default = para 1 + annotation, fullmetadata/describe = all"
    }
}

* ----------------------------------------------------------------------------
* TEST 18: PARTIAL FAILURE - fromfile fetch requesting two codes where the
*          fixture contains only one: the missing code must produce neither
*          chars nor a display block
* ----------------------------------------------------------------------------
di as result _newline "TEST 18: partial failure - missing code gets no chars, no block"
tempfile dlog18
capture log close rdmdisp18
log using "`dlog18'.log", text name(rdmdisp18)
capture noisily unicefdata, indicator(CME_MRY0T4 CME_MRM0) dataflow(GLOBAL_DATAFLOW) fromfile("`fixture'") clear
local rc18 = _rc
capture log close rdmdisp18
if (`rc18' != 0) _qa_fail "two-code fromfile fetch returned rc=`rc18'"
else {
    local c_ok  : char _dta[rdm_definition_CME_MRY0T4]
    local c_bad : char _dta[rdm_definition_CME_MRM0]
    mata: _qa_log_has(st_local("dlog18") + ".log", "Metadata: CME_MRY0T4", "has_blk_ok18")
    mata: _qa_log_has(st_local("dlog18") + ".log", "Metadata: CME_MRM0", "has_blk_bad18")
    if (`"`c_ok'"' == "") _qa_fail "present code CME_MRY0T4 lost its chars"
    if (`"`c_bad'"' != "") _qa_fail "missing code CME_MRM0 still got chars"
    if ("`has_blk_ok18'" != "1") _qa_fail "present code lost its display block (log scan=`has_blk_ok18')"
    if ("`has_blk_bad18'" != "0") _qa_fail "missing code got a display block (log scan=`has_blk_bad18')"
    if (`"`c_ok'"' != "" & `"`c_bad'"' == "" & "`has_blk_ok18'`has_blk_bad18'" == "10") {
        di as text "  present code: chars + block; missing code: neither - OK"
    }
}

* ----------------------------------------------------------------------------
* TEST 19: chars extension - rdm_sdg_target_, rdm_flags_, and the four
*          long-form chars with real newlines; 16-char suffix cap for
*          rdm_limitations_ on a >17-char code
* ----------------------------------------------------------------------------
di as result _newline "TEST 19: new rdm_* chars (sdg_target, flags, long-form)"
capture noisily unicefdata, indicator(CME_MRY0T4) fromfile("`fixture'") clear
if (_rc != 0) _qa_fail "fetch returned rc=`=_rc'"
else {
    local c_tgt : char _dta[rdm_sdg_target_CME_MRY0T4]
    local c_flg : char _dta[rdm_flags_CME_MRY0T4]
    local c_rat : char _dta[rdm_rationale_CME_MRY0T4]
    local c_mth : char _dta[rdm_method_CME_MRY0T4]
    local c_lim : char _dta[rdm_limitations_CME_MRY0T4]
    if ("`c_tgt'" != "3.2.1") _qa_fail `"rdm_sdg_target = '`c_tgt'' (expected 3.2.1)"'
    if ("`c_flg'" != "sdg") _qa_fail `"rdm_flags = '`c_flg'' (expected 'sdg')"'
    if (`"`c_rat'"' == "" | `"`c_mth'"' == "") _qa_fail "rdm_rationale/rdm_method chars missing"
    * limitations is multi-paragraph: the char must carry a REAL blank line
    mata: st_local("ok_limnl", strofreal(strpos(st_global("_dta[rdm_limitations_CME_MRY0T4]"), char(10) + char(10)) > 0))
    if ("`ok_limnl'" != "1") _qa_fail "rdm_limitations char lost its real paragraph break"
    if ("`c_tgt'" == "3.2.1" & "`c_flg'" == "sdg" & "`ok_limnl'" == "1") {
        di as text "  sdg_target/flags/long-form chars set, real newlines preserved"
    }
}

* 19b: >17-char code - rdm_limitations_ suffix capped at 16 chars
di as result "TEST 19b: rdm_limitations_ 16-char suffix cap (ECD_CHLD_LMPSL_PRXY)"
tempfile fixture19
tempname fh19
file open `fh19' using "`fixture19'", write text replace
file write `fh19' "ref_area,indicator,time_period,obs_value,sex" _n
file write `fh19' "BRA,ECD_CHLD_LMPSL_PRXY,2019,71.2,_T" _n
file close `fh19'
capture noisily unicefdata, indicator(ECD_CHLD_LMPSL_PRXY) fromfile("`fixture19'") clear
if (_rc != 0) _qa_fail "fetch returned rc=`=_rc'"
else {
    * Mirror the implementation's suffix rules (17-char cap general,
    * 16-char cap for the longer rdm_limitations_ prefix)
    local sfx = subinstr(upper("ECD_CHLD_LMPSL_PRXY"), "-", "_", .)
    mata: st_local("h19", strofreal(hash1(st_local("sfx"), 99999)))
    local h19 = string(real("`h19'"), "%05.0f")
    local sfx17 = substr("`sfx'", 1, 11) + "_`h19'"
    local sfx16 = substr("`sfx'", 1, 10) + "_`h19'"
    local c_def : char _dta[rdm_definition_`sfx17']
    local c_lim : char _dta[rdm_limitations_`sfx16']
    if (`"`c_def'"' == "") _qa_fail "rdm_definition_`sfx17' not set (17-char scheme changed?)"
    if (`"`c_lim'"' == "") _qa_fail "rdm_limitations_`sfx16' not set (16-char cap broken?)"
    if (`"`c_def'"' != "" & `"`c_lim'"' != "") {
        di as text "  rdm_definition_`sfx17' + rdm_limitations_`sfx16' both set"
    }
}

* ----------------------------------------------------------------------------
* TEST 20: SYNC PRESERVATION - _unicef_rdm_preserve re-merges rdm keys from
*          an enriched old file into a plain regenerated (list-schema) file,
*          normalizing the output to the map schema (offline fixture test;
*          the helper takes explicit paths - no discovery, no network)
* ----------------------------------------------------------------------------
di as result _newline "TEST 20: sync regeneration preserves RDM enrichment"
tempfile old20 new20 out20
tempname fh20
file open `fh20' using "`old20'", write text replace
file write `fh20' "_metadata:" _n
file write `fh20' "  platform: python" _n
file write `fh20' "  content_type: indicators" _n
file write `fh20' "  rdm_matched: 1" _n
file write `fh20' "  rdm_source: https://rdmapi.unicef.org" _n
file write `fh20' "indicators:" _n
file write `fh20' "  QA_SYNC_TEST:" _n
file write `fh20' "    code: QA_SYNC_TEST" _n
file write `fh20' "    name: 'Old name'" _n
file write `fh20' "    rdm_id: 424242" _n
file write `fh20' "    sdg_target: 3.2.1" _n
file write `fh20' "    sector: Child mortality" _n
file write `fh20' "    is_sdg: true" _n
file write `fh20' "    sp_indicator: SP-1" _n
file write `fh20' `"    definition: "P1.\n\nP2.""' _n
file write `fh20' "    related_indicators: CME_MRM0; CME_MRY0T4" _n
file write `fh20' "  QA_DROPPED_CODE:" _n
file write `fh20' "    code: QA_DROPPED_CODE" _n
file write `fh20' "    rdm_id: 555" _n
file close `fh20'
tempname fh20b
file open `fh20b' using "`new20'", write text replace
file write `fh20b' "_metadata:" _n
file write `fh20b' "  platform: stata" _n
file write `fh20b' "  content_type: indicators" _n
file write `fh20b' "indicators:" _n
file write `fh20b' "  - id: QA_SYNC_TEST" _n
file write `fh20b' "    name: 'New name'" _n
file write `fh20b' "  - id: QA_NEW_CODE" _n
file write `fh20b' "    name: 'Brand new'" _n
file close `fh20b'

capture noisily _unicef_rdm_preserve, oldfile("`old20'") newfile("`new20'") outfile("`out20'")
if (_rc != 0) _qa_fail "_unicef_rdm_preserve returned rc=`=_rc'"
else {
    local n_pres20 = r(preserved)
    * merged file must parse with the standard lookup (map schema)
    capture __unicef_rdm_lookup, yamlfile("`out20'") indicator(QA_SYNC_TEST)
    if (_rc != 0 | r(found) != 1) _qa_fail "merged file not readable by __unicef_rdm_lookup (rc=`=_rc')"
    else {
        if ("`r(f_rdm_id)'" != "424242") _qa_fail `"rdm_id lost in merge (got '`r(f_rdm_id)'')"'
        if ("`r(f_sdg_target)'" != "3.2.1") _qa_fail `"sdg_target lost in merge (got '`r(f_sdg_target)'')"'
        if ("`r(f_sp_indicator)'" != "SP-1") _qa_fail `"sp_indicator lost in merge (got '`r(f_sp_indicator)'')"'
        if (`"`r(f_name)'"' != "New name") _qa_fail `"regenerated name should win (got '`r(f_name)'')"'
        mata: st_local("ok_para20", strofreal(strpos(st_global("r(f_definition)"), char(10) + char(10)) > 0))
        if ("`ok_para20'" != "1") _qa_fail "preserved definition lost its \n\n paragraph escape"
    }
    * brand-new registry code: present, no rdm keys
    capture __unicef_rdm_lookup, yamlfile("`out20'") indicator(QA_NEW_CODE)
    if (_rc != 0 | r(found) != 1) _qa_fail "QA_NEW_CODE missing from merged file"
    else if ("`r(f_rdm_id)'" != "") _qa_fail "QA_NEW_CODE wrongly inherited rdm keys"
    * dropped code must NOT be re-added
    capture __unicef_rdm_lookup, yamlfile("`out20'") indicator(QA_DROPPED_CODE)
    if (_rc == 0 & r(found) == 1) _qa_fail "dropped code re-added by the merge"
    if (`n_pres20' != 1) _qa_fail "r(preserved) = `n_pres20' (expected 1)"
    di as text "  merge: rdm keys survive, new name wins, new/dropped codes handled (preserved=`n_pres20')"
}

* ----------------------------------------------------------------------------
* TEST 20b: a null or absent description takes the old block's definition,
*           the RDM sync's fill-only-if-empty rule (dev #261: a rebuild had
*           emptied the 86 descriptions the RDM sync filled); a real
*           description wins; with no definition nothing is added
* ----------------------------------------------------------------------------
di as result _newline "TEST 20b: sync regeneration refills empty descriptions from the definition"
tempfile old20b new20b out20b
tempname fh20c
file open `fh20c' using "`old20b'", write text replace
file write `fh20c' "_metadata:" _n
file write `fh20c' "  platform: python" _n
file write `fh20c' "indicators:" _n
file write `fh20c' "  QA_DESC_NULL:" _n
file write `fh20c' "    code: QA_DESC_NULL" _n
file write `fh20c' "    description: First part of a long definition" _n
file write `fh20c' "    rdm_id: 1" _n
file write `fh20c' "    definition: First part of a long" _n
file write `fh20c' "      definition that continues." _n
file write `fh20c' "  QA_DESC_ABSENT:" _n
file write `fh20c' "    code: QA_DESC_ABSENT" _n
file write `fh20c' "    rdm_id: 2" _n
file write `fh20c' "    definition: 'Def absent: quoted'" _n
file write `fh20c' "  QA_DESC_REAL:" _n
file write `fh20c' "    code: QA_DESC_REAL" _n
file write `fh20c' "    rdm_id: 3" _n
file write `fh20c' "    definition: Def real" _n
file write `fh20c' "  QA_DESC_NODEF:" _n
file write `fh20c' "    code: QA_DESC_NODEF" _n
file write `fh20c' "    rdm_id: 4" _n
file close `fh20c'
tempname fh20d
file open `fh20d' using "`new20b'", write text replace
file write `fh20d' "_metadata:" _n
file write `fh20d' "  platform: python" _n
file write `fh20d' "indicators:" _n
file write `fh20d' "  QA_DESC_NULL:" _n
file write `fh20d' "    code: QA_DESC_NULL" _n
file write `fh20d' "    unit: null" _n
file write `fh20d' "    description: ''" _n
file write `fh20d' "    source: comprehensive_metadata" _n
file write `fh20d' "  QA_DESC_ABSENT:" _n
file write `fh20d' "    code: QA_DESC_ABSENT" _n
file write `fh20d' "  QA_DESC_REAL:" _n
file write `fh20d' "    code: QA_DESC_REAL" _n
file write `fh20d' "    description: From the codelist" _n
file write `fh20d' "  QA_DESC_NODEF:" _n
file write `fh20d' "    code: QA_DESC_NODEF" _n
file write `fh20d' "    description: null" _n
file close `fh20d'

capture noisily _unicef_rdm_preserve, oldfile("`old20b'") newfile("`new20b'") outfile("`out20b'")
if (_rc != 0) _qa_fail "_unicef_rdm_preserve returned rc=`=_rc'"
else {
    capture __unicef_rdm_lookup, yamlfile("`out20b'") indicator(QA_DESC_NULL)
    if (_rc != 0 | r(found) != 1) _qa_fail "QA_DESC_NULL not readable in the merged file (rc=`=_rc')"
    else if (`"`r(f_description)'"' != "First part of a long definition that continues.") _qa_fail `"null description not refilled from the definition (got '`r(f_description)'')"'
    capture __unicef_rdm_lookup, yamlfile("`out20b'") indicator(QA_DESC_ABSENT)
    if (_rc != 0 | r(found) != 1) _qa_fail "QA_DESC_ABSENT not readable in the merged file (rc=`=_rc')"
    else if (`"`r(f_description)'"' != "Def absent: quoted") _qa_fail `"absent description not added from the definition (got '`r(f_description)'')"'
    capture __unicef_rdm_lookup, yamlfile("`out20b'") indicator(QA_DESC_REAL)
    if (_rc != 0 | r(found) != 1) _qa_fail "QA_DESC_REAL not readable in the merged file (rc=`=_rc')"
    else if (`"`r(f_description)'"' != "From the codelist") _qa_fail `"a real description should win (got '`r(f_description)'')"'
    capture __unicef_rdm_lookup, yamlfile("`out20b'") indicator(QA_DESC_NODEF)
    if (_rc != 0 | r(found) != 1) _qa_fail "QA_DESC_NODEF not readable in the merged file (rc=`=_rc')"
    else if (`"`r(f_description)'"' != "") _qa_fail `"with no definition the description should stay empty (got '`r(f_description)'')"'
    * the refilled line keeps its place and the block has one description
    tempname fh20e
    local _nd20 0
    local _d20 0
    local _src20 0
    local _ln20 0
    file open `fh20e' using "`out20b'", read text
    file read `fh20e' line
    while r(eof) == 0 {
        local ++_ln20
        if (substr(`"`macval(line)'"', 1, 16) == "    description:") {
            local ++_nd20
            if (`_nd20' == 1) local _d20 `_ln20'
        }
        if (`"`macval(line)'"' == "    source: comprehensive_metadata") local _src20 `_ln20'
        file read `fh20e' line
    }
    file close `fh20e'
    if (`_nd20' != 4) _qa_fail "expected 4 description lines in the merged file, got `_nd20'"
    if (`_d20' == 0 | `_src20' == 0 | `_d20' > `_src20') _qa_fail "refilled description of QA_DESC_NULL moved (line `_d20', source line `_src20')"
    di as text "  description: null -> definition (continuation kept), absent -> added, real wins, no definition -> empty"
}

* ----------------------------------------------------------------------------
* TEST 21: helper extraction smoke - standalone _unicef_add_region /
*          _unicef_add_income_group / _unicef_add_continent produce the
*          embedded-table mappings (fallback path: the shipped countries
*          YAML has no region_memberships block)
* ----------------------------------------------------------------------------
di as result _newline "TEST 21: standalone country-mapping helpers (fallback identical)"
clear
quietly {
    set obs 4
    gen iso3 = "AFG" in 1
    replace iso3 = "BRA" in 2
    replace iso3 = "CAN" in 3
    replace iso3 = "XYZ" in 4
}
capture noisily _unicef_add_region
capture noisily _unicef_add_income_group
capture noisily _unicef_add_continent
if (_rc != 0) _qa_fail "helper program errored (rc=`=_rc')"
else {
    local bad21 0
    capture assert region == "South Asia" in 1
    if (_rc != 0) local bad21 1
    capture assert region == "Latin America and Caribbean" in 2
    if (_rc != 0) local bad21 1
    capture assert region == "North America" in 3
    if (_rc != 0) local bad21 1
    capture assert region == "Unknown" in 4
    if (_rc != 0) local bad21 1
    capture assert income_group == "Low income" in 1
    if (_rc != 0) local bad21 1
    capture assert income_group == "Upper middle income" in 2
    if (_rc != 0) local bad21 1
    capture assert income_group == "High income" in 3
    if (_rc != 0) local bad21 1
    capture assert income_group == "Unknown" in 4
    if (_rc != 0) local bad21 1
    capture assert continent == "Asia" in 1
    if (_rc != 0) local bad21 1
    capture assert continent == "South America" in 2
    if (_rc != 0) local bad21 1
    capture assert continent == "North America" in 3
    if (_rc != 0) local bad21 1
    capture assert continent == "Unknown" in 4
    if (_rc != 0) local bad21 1
    if (`bad21' != 0) _qa_fail "extracted helper mappings differ from the embedded tables"
    else {
        di as text "  region/income_group/continent identical to the embedded tables"
    }
}

* ----------------------------------------------------------------------------
* Summary
* ----------------------------------------------------------------------------
di as result _newline "=== SUMMARY ==="
local n_fail = `n_fail' + ${QA_NFAIL}
if (`n_fail' == 0) di as result "ALL RDM SMOKE TESTS PASSED"
if (`n_fail' != 0) di as error "`n_fail' RDM SMOKE TEST FAILURE(S)"

* Machine-readable verdict - see _qa_verdict.do for why the log is not a gate.
do "_qa_verdict.do" test_rdm_describe `n_fail' 0
if (`n_fail' != 0) exit 9
