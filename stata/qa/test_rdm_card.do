/*******************************************************************************
* test_rdm_card.do - Offline smoke test for the indicator CARD surface (pass 3)
*
* Exercises (internal/RDM_INTEGRATION_ROADMAP.md, pass 3 "Card + search"):
*   1. _unicef_indicator_card  - full field set for an RDM-matched indicator
*   2. _unicef_indicator_card  - graceful degradation (registry-only code,
*                                unknown code, nosdmx path)
*   3. unicefdata describe     - now RETURNS the long-form and the new
*                                classification/provenance fields in r()
*   4. unicefdata search       - type() / sdg() / flags() / free text /
*                                AND-composition / limit()
*   5. describe ... saving()   - standalone card YAML that parses back
*                                through __unicef_rdm_lookup (indent(0))
*   6. pass-3b semantics       - an unknown flags() name matches NOTHING and
*                                comes back in r(flags_unknown); sdg() stops at
*                                a target boundary (sdg(1) never reaches 16.x);
*                                limit(0) means no cap; the searched universe is
*                                the card store; describe saving() behaves the
*                                same on the RDM and no-RDM branches
*   7. info() card layout v2   - the RENDERED card is captured to a plain-text
*                                log at linesize 79 / 110 / 160 and asserted on
*                                (TESTs 28-30): every rule spans linesize, no
*                                line overruns it, every line sits on the one
*                                gutter (leading spaces in {0, 1, 14}), the SDG
*                                target is right-aligned in the last column, a
*                                long name WRAPS instead of truncating, no SMCL
*                                directive leaks as literal text, Related is
*                                deduped, "Indicator details" appears only when
*                                there is long-form text, and the URN is
*                                verbose-only
*   8. pass-3d correctness     - a codelist code containing SPACES survives the
*                                card and both writers (TEST 37); every code
*                                comes back exactly as the store spells it,
*                                checked over the WHOLE store (TEST 38); a
*                                supplied filter that normalises to nothing
*                                matches zero rows, for every filter (TEST 39);
*                                exporting an unknown code exits 111 and writes
*                                nothing (TEST 40); the verbose URN row stays
*                                inside the card at linesize 79 (TEST 41)
*
* Fully offline: runs against the repo copies of
*   src/_/_unicefdata_indicators.yaml            (RDM-enriched registry)
*   src/_/_unicefdata_indicator_details.yaml     (long-form texts)
*   src/_/_unicefdata_indicators_metadata.yaml   (SDMX codelist)
* PLUS is pointed at the src/ tree so no auto-setup download is triggered.
* RUN THIS AGAINST A SANDBOX COPY of stata/ (never the repo tree directly) so
* a package auto-sync can never rewrite the shipped metadata.
*
* Run from stata/qa in batch mode:
*   "D:\Program Files\Stata17\StataMP-64.exe" /e do test_rdm_card.do
* Stata batch always exits 0 - scrape the log for "r(" error codes; the
* sentinel line "ALL RDM CARD TESTS PASSED" marks success.
*
* STYLE RULE (learned the hard way): NEVER write an assertion as
*     if (cond) { di as error "..." ; local ++n_fail }
* Stata silently SKIPS a one-line brace block - the assertion looks green
* because it never runs, and the do-file ends with r(198) "matching close
* brace not found".  Use the one-line _qa_fail helper below, or a proper
* multi-line block with the braces on their own lines.
*
* SAME RULE INSIDE THE MATA BLOCKS, for a DIFFERENT reason: a one-line
*     if (cond) { stmt }
* inside a "mata:" ... "end" block IN A DO-FILE is a compile error,
*     invalid expression
*     r(3000);
* even though it is legal Mata and compiles fine in an ado-file.  (Isolated
* in pass 3b: `if (1>0) r++` compiles, a multi-line braced block compiles,
* `if (1>0) { r++ }` does not.)  Always put Mata braces on their own lines.
*******************************************************************************/

clear all
set more off
* Wide lines so multi-word log-scan needles never split across SMCL wraps
set linesize 255
discard

* ----------------------------------------------------------------------------
* Assertion helper: prints the failure and counts it (global, so the counter
* survives the program call)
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
* Resolve the repo src directory (test must be run from stata/qa)
* ----------------------------------------------------------------------------
capture confirm file "../src/u/unicefdata.ado"
if (_rc != 0) {
    di as error "test_rdm_card.do must be run from the stata/qa directory"
    exit 601
}
local qadir = c(pwd)
quietly cd "../src"
local srcdir = c(pwd)
local srcdir = subinstr("`srcdir'", "\", "/", .)
quietly cd "`qadir'"

di as result "=== RDM indicator card + search smoke test ==="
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
adopath ++ "`srcdir'/g"
adopath ++ "`srcdir'/y"

* ----------------------------------------------------------------------------
* TEST 1: card assembler returns the full field set for CME_MRY0T4
* ----------------------------------------------------------------------------
di as result _newline "TEST 1: _unicef_indicator_card, indicator(CME_MRY0T4)"
capture noisily _unicef_indicator_card, indicator(CME_MRY0T4)
if (_rc != 0) _qa_fail "card assembler returned rc=`=_rc'"
else {
    if (r(found) != 1)       _qa_fail "r(found) should be 1"
    if (r(has_rdm) != 1)     _qa_fail "r(has_rdm) should be 1"
    if (r(has_details) != 1) _qa_fail "r(has_details) should be 1"
    if (r(n_related) != 26)  _qa_fail "r(n_related) should be 26, got `=r(n_related)'"

    * every card field named in the pass-3 contract must be present
    local _must "code name category dataflows definition rationale concepts computation_method limitations sdg_progress_methodology sector domain indicator_type sdg_target is_sdg is_sowc is_covid is_emergency is_countdown2030 is_unicef_custodian related related_names dims urn api_query rdm_record rdm_id rdm_published metadata_vintage retrieved source citation"
    local _missing ""
    foreach f of local _must {
        mata: st_local("_v", st_global("r(`f')"))
        local _l : length local _v
        if (`_l' == 0) local _missing "`_missing' `f'"
    }
    if ("`_missing'" != "") _qa_fail "empty card field(s):`_missing'"

    * spot-check the values that must match Python/R exactly
    if ("`r(code)'" != "CME_MRY0T4")                  _qa_fail "r(code) = '`r(code)''"
    if (`"`r(name)'"' != "Under-five mortality rate") _qa_fail "r(name) mismatch"
    if ("`r(category)'" != "CME")                     _qa_fail "r(category) = '`r(category)'' (expected CME)"
    if ("`r(sdg_target)'" != "3.2.1")                 _qa_fail "r(sdg_target) = '`r(sdg_target)''"
    if ("`r(is_sdg)'" != "true")                      _qa_fail "r(is_sdg) = '`r(is_sdg)''"
    if ("`r(is_sowc)'" != "false")                    _qa_fail "r(is_sowc) = '`r(is_sowc)''"
    if ("`r(indicator_type)'" != "Impact")            _qa_fail "r(indicator_type) = '`r(indicator_type)''"
    if ("`r(rdm_id)'" != "138")                       _qa_fail "r(rdm_id) = '`r(rdm_id)''"
    if ("`r(rdm_published)'" != "true")               _qa_fail "r(rdm_published) = '`r(rdm_published)''"
    if ("`r(source)'" != "UNICEF RDM + SDMX")         _qa_fail "r(source) = '`r(source)''"
    if ("`r(dataflows)'" != "CME, CME_RISK_FACTORS, GLOBAL_DATAFLOW")   _qa_fail "r(dataflows) = '`r(dataflows)''"

    local _api "https://sdmx.data.unicef.org/ws/public/sdmxapi/rest/data/UNICEF,CME,1.0/..CME_MRY0T4._T"
    if ("`r(api_query)'" != "`_api'")                 _qa_fail "r(api_query) = '`r(api_query)''"
    if ("`r(rdm_record)'" != "https://rdmapi.unicef.org/api/indicators/CME_MRY0T4") _qa_fail "r(rdm_record) = '`r(rdm_record)''"

    * dims carry the REAL codelist values (the {dimension, codes, names}
    * contract), not a hardcoded human phrase; dims drops the routing
    * dimensions (Python parity), dims_all keeps them as bare ids.
    * Reference values: Python get_indicator_card("CME_MRY0T4")["dims"] ==
    *   [{dimension: SEX, codes: [F, M, _T]},
    *    {dimension: WEALTH_QUINTILE, codes: [Q1..Q5, _T],
    *     names: [Lowest, Second, Middle, Fourth, Highest, Total]}]
    local _d1 "SEX (F M _T)"
    local _d2 "WEALTH_QUINTILE (Q1 Q2 Q3 Q4 Q5 _T)"
    if ("`r(dims)'" != "`_d1'|`_d2'")              _qa_fail "r(dims) = '`r(dims)''"
    if ("`r(dims_all)'" != "REF_AREA|`_d1'|`_d2'") _qa_fail "r(dims_all) = '`r(dims_all)''"
    if (r(n_dims) != 2)                            _qa_fail "r(n_dims) = `=r(n_dims)' (expected 2)"
    if ("`r(dim1)'" != "SEX")                      _qa_fail "r(dim1) = '`r(dim1)''"
    * codes travel "|"-joined (a codelist code may contain spaces)
    if ("`r(dim1_codes)'" != "F|M|_T")             _qa_fail "r(dim1_codes) = '`r(dim1_codes)''"
    * SEX has no CL_SEX codelist, so labels == codes and names is omitted
    if ("`r(dim1_names)'" != "")                   _qa_fail "r(dim1_names) = '`r(dim1_names)'' (should be empty)"
    if ("`r(dim2)'" != "WEALTH_QUINTILE")          _qa_fail "r(dim2) = '`r(dim2)''"
    if ("`r(dim2_codes)'" != "Q1|Q2|Q3|Q4|Q5|_T")  _qa_fail "r(dim2_codes) = '`r(dim2_codes)''"
    if ("`r(dim2_names)'" != "Lowest|Second|Middle|Fourth|Highest|Total") _qa_fail "r(dim2_names) = '`r(dim2_names)''"

    * retrieved is the first 10 chars of the vintage stamp
    local _v10 = substr("`r(metadata_vintage)'", 1, 10)
    if ("`r(retrieved)'" != "`_v10'") _qa_fail "r(retrieved) '`r(retrieved)'' != vintage[1:10] '`_v10''"

    * citation format: "<who>. <Name> (<CODE>). UNICEF RDM + SDMX, vintage <date>."
    * <who> is the custodian when RDM names one, else UNICEF (as in Python's
    * _citation). From the 2026-12-10 vintage RDM names CME_MRY0T4's:
    * Inter-Governmental Mortality Estimates; the test hard-coded UNICEF.
    local _cit `"`r(citation)'"'
    local _who `"`r(custodian)'"'
    if (`"`_who'"' == "") local _who "UNICEF"
    local _want_cit `"`_who'. Under-five mortality rate (CME_MRY0T4). UNICEF RDM + SDMX, vintage `_v10'."'
    if (`"`_cit'"' != `"`_want_cit'"') _qa_fail `"r(citation) = `_cit'"'

    * long-form values keep REAL paragraph breaks
    mata: st_local("_nl", strofreal(strpos(st_global("r(limitations)"), char(10) + char(10)) > 0))
    if ("`_nl'" != "1") _qa_fail "r(limitations) carries no real paragraph break"

    * related codes + positionally aligned names
    local _nrel : word count `r(related)'
    if (`_nrel' != 26) _qa_fail "r(related) has `_nrel' codes (expected 26)"
    if (strpos(`"`r(related_names)'"', "Neonatal mortality rate") == 0) _qa_fail "r(related_names) does not resolve CME_MRM0"

    di as text "  card OK: `r(name)' / `r(category)' / SDG `r(sdg_target)' / `r(n_related)' related"
}

* ----------------------------------------------------------------------------
* TEST 2: card degrades gracefully for a registry-only code (COD_DENGUE)
* ----------------------------------------------------------------------------
di as result _newline "TEST 2: card degrades for COD_DENGUE (no RDM record)"
capture noisily _unicef_indicator_card, indicator(cod_dengue)
if (_rc != 0) _qa_fail "card returned rc=`=_rc' (it must never error)"
else {
    if (r(found) != 1)       _qa_fail "COD_DENGUE should be found"
    if (r(has_rdm) != 0)     _qa_fail "COD_DENGUE has no RDM record"
    if (r(has_details) != 0) _qa_fail "COD_DENGUE has no long-form details"

    * lookup strips whitespace / is case-insensitive -> canonical stored code
    if ("`r(code)'" != "COD_DENGUE") _qa_fail "r(code) = '`r(code)'' (lower-case input not resolved)"
    if (`"`r(name)'"' != "Dengue")   _qa_fail "r(name) = '`r(name)''"

    * RDM-only fields empty, SDMX-side fields still populated
    foreach f in rdm_id rdm_record sector indicator_type rationale is_sdg {
        mata: st_local("_v", st_global("r(`f')"))
        local _l : length local _v
        if (`_l' > 0) _qa_fail "r(`f') should be empty for COD_DENGUE"
    }
    foreach f in urn api_query dims citation metadata_vintage category {
        mata: st_local("_v", st_global("r(`f')"))
        local _l : length local _v
        if (`_l' == 0) _qa_fail "r(`f') should still be populated for COD_DENGUE"
    }
    if (strpos(`"`r(message)'"', "No RDM reference metadata") == 0) _qa_fail "r(message) missing the no-RDM note"

    di as text "  degraded OK: `r(name)' / dims `r(dims)' / category `r(category)'"
}

* ----------------------------------------------------------------------------
* TEST 3: card never errors on an unknown code
* ----------------------------------------------------------------------------
di as result _newline "TEST 3: card on an unknown code"
capture noisily _unicef_indicator_card, indicator(ZZZ_NOT_A_CODE)
if (_rc != 0) _qa_fail "card errored (rc=`=_rc') instead of returning found=0"
else {
    if (r(found) != 0) _qa_fail "ZZZ_NOT_A_CODE should not be found"
    if (strpos(`"`r(message)'"', "not found") == 0) _qa_fail "r(message) missing the not-found note"
    di as text "  found=0 with a message, as expected"
}

* ----------------------------------------------------------------------------
* TEST 4: nosdmx skips the codelist parse but keeps the RDM half
* ----------------------------------------------------------------------------
di as result _newline "TEST 4: card, nosdmx (the info() card's calling convention)"
capture noisily _unicef_indicator_card, indicator(CME_MRY0T4) nosdmx
if (_rc != 0) _qa_fail "card returned rc=`=_rc'"
else {
    if (`"`r(name)'"' == "") _qa_fail "r(name) empty under nosdmx"
    if ("`r(sector)'" == "") _qa_fail "r(sector) empty under nosdmx"
    if ("`r(urn)'" != "")    _qa_fail "r(urn) should be empty under nosdmx"
    if ("`r(dims)'" != "")   _qa_fail "r(dims) should be empty under nosdmx"
    di as text "  nosdmx OK (RDM half present, SDMX half skipped)"
}

* ----------------------------------------------------------------------------
* TEST 5: describe now RETURNS the long-form and new classification fields
*         (the pass-2 parity gap: it used to display but not return them)
* ----------------------------------------------------------------------------
di as result _newline "TEST 5: unicefdata describe returns the long-form in r()"
capture noisily unicefdata describe, indicator(CME_MRY0T4)
if (_rc != 0) _qa_fail "describe returned rc=`=_rc'"
else {
    if (r(found_rdm) != 1)   _qa_fail "r(found_rdm) should be 1"
    if (r(has_details) != 1) _qa_fail "r(has_details) should be 1"

    local _newret "rationale concepts computation_method limitations sdg_progress_methodology dims urn api_query rdm_record citation metadata_vintage retrieved source category is_countdown2030 is_unicef_custodian related related_names"
    local _missing ""
    foreach f of local _newret {
        mata: st_local("_v", st_global("r(`f')"))
        local _l : length local _v
        if (`_l' == 0) local _missing "`_missing' `f'"
    }
    if ("`_missing'" != "") _qa_fail "describe does not return:`_missing'"

    * the returned long-form must be the FULL multi-paragraph text
    mata: st_local("_n", strofreal(strlen(st_global("r(limitations)"))))
    if (`_n' < 1000) _qa_fail "r(limitations) is `_n' chars (truncated?)"
    mata: st_local("_nl", strofreal(strpos(st_global("r(computation_method)"), char(10) + char(10)) > 0))
    if ("`_nl'" != "1") _qa_fail "r(computation_method) lost its paragraph breaks"

    * backward compatibility: the pass-2 return set must still be there
    if ("`r(rdm_id)'" != "138")               _qa_fail "r(rdm_id) = '`r(rdm_id)''"
    if (`"`r(sector)'"' != "Child mortality") _qa_fail "r(sector) changed"
    if ("`r(is_sdg)'" != "true")              _qa_fail "r(is_sdg) = '`r(is_sdg)''"
    if ("`r(sdg_target)'" != "3.2.1")         _qa_fail "r(sdg_target) = '`r(sdg_target)''"
    if (`"`r(definition)'"' != "Probability of dying between birth and exactly 5 years of age, expressed per 1,000 live births") _qa_fail "r(definition) changed"
    if (`"`r(related_indicators)'"' == "")    _qa_fail "r(related_indicators) empty"

    di as text "  describe returns the long-form (limitations `_n' chars) + classifications"
}

* ----------------------------------------------------------------------------
* TEST 6: describe still degrades gracefully without an RDM record
* ----------------------------------------------------------------------------
di as result _newline "TEST 6: describe on COD_DENGUE (graceful, rc 0)"
capture noisily unicefdata describe, indicator(COD_DENGUE)
if (_rc != 0) _qa_fail "describe returned rc=`=_rc' (expected 0)"
else {
    if (r(found_rdm) != 0) _qa_fail "r(found_rdm) should be 0"
    * cross-language contract: the flat describe view must NOT invent a
    * definition from the codelist description for a code with no RDM record
    foreach f in definition sector custodian data_sources sdg_target is_sdg {
        mata: st_local("_v", st_global("r(`f')"))
        local _l : length local _v
        if (`_l' > 0) _qa_fail "describe should not return r(`f') for COD_DENGUE"
    }
    di as text "  graceful path intact (name=`r(name)', no RDM fields returned)"
}

* ----------------------------------------------------------------------------
* TEST 7: describe on a code that is not in the registry at all -> rc 111
* ----------------------------------------------------------------------------
di as result _newline "TEST 7: describe on an unknown code -> rc 111"
capture unicefdata describe, indicator(ZZZ_NOT_A_CODE)
local _rc7 = _rc
if (`_rc7' != 111) _qa_fail "expected rc 111, got `_rc7'"
else {
    di as text "  rc=111 with a search hint, as expected"
}

* ----------------------------------------------------------------------------
* TEST 8: search by type(impact) - at least 20 hits, CME_MRY0T4 among them
* ----------------------------------------------------------------------------
di as result _newline "TEST 8: unicefdata search, type(impact)"
capture noisily unicefdata search, type(impact)
if (_rc != 0) _qa_fail "search returned rc=`=_rc'"
else {
    local _codes8 "`r(codes)'"
    local _n8 : word count `_codes8'
    if (r(n) < 20)  _qa_fail "type(impact) returned r(n)=`=r(n)' (expected >= 20)"
    if (`_n8' < 20) _qa_fail "r(codes) has `_n8' codes (expected >= 20)"
    local _hit8 0
    foreach c of local _codes8 {
        if ("`c'" == "CME_MRY0T4") local _hit8 1
    }
    if (`_hit8' != 1) _qa_fail "CME_MRY0T4 missing from the type(impact) results"
    di as text "  type(impact): `_n8' codes returned, CME_MRY0T4 present"
}

* ----------------------------------------------------------------------------
* TEST 9: search sdg(3.2) - exactly CME_MRY0T4 and CME_MRM0 (prefix match)
* ----------------------------------------------------------------------------
di as result _newline "TEST 9: unicefdata search, sdg(3.2)"
capture noisily unicefdata search, sdg(3.2)
if (_rc != 0) _qa_fail "search returned rc=`=_rc'"
else {
    local _codes9 "`r(codes)'"
    local _n9 : word count `_codes9'
    if (r(n) != 2)  _qa_fail "sdg(3.2) returned r(n)=`=r(n)' (expected 2)"
    if (`_n9' != 2) _qa_fail "sdg(3.2) returned `_n9' codes: `_codes9'"
    foreach c in CME_MRY0T4 CME_MRM0 {
        local _f9 0
        foreach g of local _codes9 {
            if ("`g'" == "`c'") local _f9 1
        }
        if (`_f9' != 1) _qa_fail "sdg(3.2) is missing `c'"
    }
    di as text "  sdg(3.2) -> `_codes9'"
}

* ----------------------------------------------------------------------------
* TEST 10: search flags(sowc) is non-empty (flags OR internally)
* ----------------------------------------------------------------------------
di as result _newline "TEST 10: unicefdata search, flags(sowc) limit(5)"
capture noisily unicefdata search, flags(sowc) limit(5)
if (_rc != 0) _qa_fail "search returned rc=`=_rc'"
else {
    if (r(n) < 1)         _qa_fail "flags(sowc) returned no matches"
    if (r(n_shown) != 5)  _qa_fail "limit(5) should show 5 hits, got `=r(n_shown)'"
    if ("`r(flags)'" != "is_sowc") _qa_fail "r(flags) = '`r(flags)'' (expected the normalised is_sowc)"
    local _n10 = r(n)
    di as text "  flags(sowc): r(n)=`_n10' (showing 5)"
}

* ----------------------------------------------------------------------------
* TEST 11: free-text search reaches the long-form texts
* ----------------------------------------------------------------------------
di as result _newline "TEST 11: unicefdata search, text(life table)"
capture noisily unicefdata search, text(life table)
if (_rc != 0) _qa_fail "search returned rc=`=_rc'"
else {
    local _codes11 "`r(codes)'"
    local _hit11 0
    foreach c of local _codes11 {
        if ("`c'" == "CME_MRY0T4") local _hit11 1
    }
    if (`_hit11' != 1) _qa_fail "'life table' did not find CME_MRY0T4 (long-form not searched?)"
    di as text "  free text 'life table' -> `_codes11'"
}

* ----------------------------------------------------------------------------
* TEST 12: filters AND-compose (the composed query is strictly narrower)
* ----------------------------------------------------------------------------
di as result _newline "TEST 12: unicefdata search, text(mortality) type(impact) sdg(3)"
capture noisily unicefdata search, text(mortality) type(impact) sdg(3)
local _rc12 = _rc
local _n12 = r(n)
capture noisily unicefdata search, text(mortality) limit(500)
local _n12b = r(n)
if (`_rc12' != 0) _qa_fail "search returned rc=`_rc12'"
else {
    if (`_n12' < 1)      _qa_fail "the composed query returned nothing"
    if (`_n12' >= `_n12b') _qa_fail "AND-composition did not narrow the set (`_n12' vs `_n12b')"
    di as text "  text(mortality)=`_n12b' narrowed to `_n12' by type()+sdg()"
}

* ----------------------------------------------------------------------------
* TEST 13: a query that matches nothing is not an error
* ----------------------------------------------------------------------------
di as result _newline "TEST 13: search with no matches"
capture noisily unicefdata search, text(zzzznotarealterm)
if (_rc != 0) _qa_fail "an empty result set must not error (rc=`=_rc')"
else {
    if (r(n) != 0) _qa_fail "r(n) should be 0"
    di as text "  empty result set handled gracefully"
}

* ----------------------------------------------------------------------------
* TEST 14: card export - saving() writes a YAML that parses back through the
*          existing lookup helper, long-form paragraphs intact
* ----------------------------------------------------------------------------
di as result _newline "TEST 14: describe, saving() writes a parseable card YAML"
tempfile cardstub
local cardfile "`cardstub'.yaml"
capture erase "`cardfile'"

* the reference values, straight from the assembler
capture noisily _unicef_indicator_card, indicator(CME_MRY0T4)
mata: st_local("_want_lim", st_global("r(limitations)"))
mata: st_local("_want_rat", st_global("r(rationale)"))
mata: st_local("_want_cit2", st_global("r(citation)"))

capture noisily unicefdata describe, indicator(CME_MRY0T4) saving("`cardfile'") replace
if (_rc != 0) _qa_fail "describe saving() returned rc=`=_rc'"
else {
    capture confirm file "`cardfile'"
    if (_rc != 0) _qa_fail "no card file was written"
    else {
        * (a) the provenance header
        capture __unicef_rdm_lookup, yamlfile("`cardfile'") indicator(_metadata) indent(0)
        if (_rc != 0 | r(found) != 1) _qa_fail "_metadata block did not parse (rc=`=_rc')"
        else {
            if ("`r(f_content_type)'" != "indicator_card") _qa_fail "_metadata.content_type = '`r(f_content_type)''"
            if ("`r(f_code)'" != "CME_MRY0T4")             _qa_fail "_metadata.code = '`r(f_code)''"
            local _hdr "generated_by metadata_vintage rdm_record api_query"
            foreach k of local _hdr {
                if ("`r(f_`k')'" == "") _qa_fail "_metadata.`k' missing from the export"
            }
            * generated_at is opt-in: never auto-stamped (see TEST 25)
            if ("`r(f_generated_at)'" != "") _qa_fail "_metadata.generated_at auto-stamped: '`r(f_generated_at)''"
            * generated_by carries the version parsed from unicefdata.ado's
            * "*! v" header - never a second hardcoded copy
            if (strpos("`r(f_generated_by)'", "unicefData stata ") != 1) _qa_fail "_metadata.generated_by = '`r(f_generated_by)''"
            if (strpos("`r(f_generated_by)'", "dev") > 0)                _qa_fail "_metadata.generated_by fell back to 'dev' (version header unreadable)"
        }

        * (b) long-form values round-trip with their paragraph breaks intact
        capture __unicef_rdm_lookup, yamlfile("`cardfile'") indicator(long_form) indent(0)
        if (_rc != 0 | r(found) != 1) _qa_fail "long_form section did not parse (rc=`=_rc')"
        else {
            mata: st_local("_eq1", strofreal(st_global("r(f_limitations)") == st_local("_want_lim")))
            mata: st_local("_eq2", strofreal(st_global("r(f_rationale)")   == st_local("_want_rat")))
            mata: st_local("_nl2", strofreal(strpos(st_global("r(f_limitations)"), char(10) + char(10)) > 0))
            if ("`_eq1'" != "1") _qa_fail "limitations did not round-trip through the export"
            if ("`_eq2'" != "1") _qa_fail "rationale did not round-trip through the export"
            if ("`_nl2'" != "1") _qa_fail "the exported limitations lost its paragraph breaks"
        }

        * (c) the remaining sections carry the expected keys
        capture __unicef_rdm_lookup, yamlfile("`cardfile'") indicator(identity) indent(0)
        if (_rc != 0 | r(found) != 1) _qa_fail "identity section missing"
        else {
            if ("`r(f_category)'" != "CME")   _qa_fail "identity.category = '`r(f_category)''"
            if ("`r(f_has_rdm)'" != "true")   _qa_fail "identity.has_rdm = '`r(f_has_rdm)''"
            if ("`r(f_found)'" != "true")     _qa_fail "identity.found = '`r(f_found)''"
        }

        capture __unicef_rdm_lookup, yamlfile("`cardfile'") indicator(reference) indent(0)
        if (_rc != 0 | r(found) != 1) _qa_fail "reference section missing"
        else if (`"`r(f_definition)'"' == "") _qa_fail "reference.definition missing"

        capture __unicef_rdm_lookup, yamlfile("`cardfile'") indicator(taxonomy) indent(0)
        if (_rc != 0 | r(found) != 1) _qa_fail "taxonomy section missing"
        else if (`"`r(f_sector)'"' != "Child mortality") _qa_fail "taxonomy.sector = '`r(f_sector)''"

        capture __unicef_rdm_lookup, yamlfile("`cardfile'") indicator(classification) indent(0)
        if (_rc != 0 | r(found) != 1) _qa_fail "classification section missing"
        else {
            if ("`r(f_is_sdg)'" != "true")     _qa_fail "classification.is_sdg = '`r(f_is_sdg)''"
            if ("`r(f_sdg_target)'" != "3.2.1") _qa_fail "classification.sdg_target = '`r(f_sdg_target)''"
        }

        capture __unicef_rdm_lookup, yamlfile("`cardfile'") indicator(links) indent(0)
        if (_rc != 0 | r(found) != 1) _qa_fail "links section missing"
        else {
            if ("`r(f_rdm_record)'" == "") _qa_fail "links.rdm_record missing"
            if ("`r(f_api_query)'" == "")  _qa_fail "links.api_query missing"
            if ("`r(f_urn)'" == "")        _qa_fail "links.urn missing"
        }

        capture __unicef_rdm_lookup, yamlfile("`cardfile'") indicator(provenance) indent(0)
        if (_rc != 0 | r(found) != 1) _qa_fail "provenance section missing"
        else {
            mata: st_local("_eq3", strofreal(st_global("r(f_citation)") == st_local("_want_cit2")))
            if ("`_eq3'" != "1")                       _qa_fail "the exported citation != the card citation"
            if ("`r(f_rdm_id)'" != "138")              _qa_fail "provenance.rdm_id = '`r(f_rdm_id)''"
            if ("`r(f_rdm_published)'" != "true")      _qa_fail "provenance.rdm_published = '`r(f_rdm_published)''"
            if ("`r(f_source)'" != "UNICEF RDM + SDMX") _qa_fail "provenance.source = '`r(f_source)''"
            if ("`r(f_retrieved)'" == "")              _qa_fail "provenance.retrieved missing"
        }

        * (d) the list sections were written
        local _hasrel 0
        local _hasdim 0
        tempname fh14
        file open `fh14' using "`cardfile'", read text
        file read `fh14' line14
        while (r(eof) == 0) {
            if (`"`macval(line14)'"' == "related:") local _hasrel 1
            if (`"`macval(line14)'"' == "dims:")    local _hasdim 1
            file read `fh14' line14
        }
        file close `fh14'
        if (`_hasrel' != 1) _qa_fail "related: list missing from the export"
        if (`_hasdim' != 1) _qa_fail "dims: list missing from the export"

        di as text "  export parses back: _metadata, identity, reference, long_form,"
        di as text "  taxonomy, classification, related, dims, links, provenance"
    }
}

* ----------------------------------------------------------------------------
* TEST 15: saving() refuses to clobber an existing file without replace
* ----------------------------------------------------------------------------
di as result _newline "TEST 15: saving() without replace on an existing file"
capture unicefdata describe, indicator(CME_MRY0T4) saving("`cardfile'")
local _rc15 = _rc
if (`_rc15' == 0) _qa_fail "saving() overwrote an existing file without replace"
else {
    di as text "  refused with rc=`_rc15', as expected"
}
capture erase "`cardfile'"

* ----------------------------------------------------------------------------
* TEST 16: the info() card still renders off the shared assembler
* ----------------------------------------------------------------------------
di as result _newline "TEST 16: unicefdata, info(CME_MRY0T4) after the refactor"
capture noisily unicefdata, info(CME_MRY0T4)
if (_rc != 0) _qa_fail "info() returned rc=`=_rc'"
else {
    if ("`r(indicator)'" != "CME_MRY0T4") _qa_fail "r(indicator) = '`r(indicator)''"
    if ("`r(supported_dims)'" == "")      _qa_fail "r(supported_dims) empty"
    * pass-4: info() forwards the card's full r() set (parity with describe)
    if ("`r(rdm_id)'" != "138")           _qa_fail "info r(rdm_id) = '`r(rdm_id)'' (expected 138 - card r() not forwarded?)"
    if ("`r(sector)'" == "")              _qa_fail "info r(sector) empty (card r() not forwarded)"
    if ("`r(citation)'" == "")            _qa_fail "info r(citation) empty (card r() not forwarded)"
    local _lim16 `"`r(limitations)'"'
    local _len16 : length local _lim16
    if (`_len16' < 200)                   _qa_fail "info r(limitations) is `_len16' chars (expected the long-form text)"
    di as text "  info() card intact (dims: `r(supported_dims)'; rdm_id `r(rdm_id)'; limitations `_len16' chars)"
}

* ----------------------------------------------------------------------------
* TEST 17: the legacy search() option still works (delegation unchanged)
* ----------------------------------------------------------------------------
di as result _newline "TEST 17: legacy unicefdata, search(mortality) still works"
capture noisily unicefdata, search(mortality) limit(5)
if (_rc != 0) _qa_fail "legacy search returned rc=`=_rc'"
else {
    if (r(n_matches) < 1) _qa_fail "legacy search found nothing"
    local _nm17 = r(n_matches)
    di as text "  legacy search: r(n_matches)=`_nm17'"
}

* ----------------------------------------------------------------------------
* TEST 18: an unfiltered search sees exactly the registry's indicator records
*          (regression: the file's "_metadata:" header carries nested keys
*           that look like "  CODE:" blocks and must not be counted)
* ----------------------------------------------------------------------------
di as result _newline "TEST 18: unfiltered search counts only real indicator records"
capture noisily unicefdata search, limit(1)
if (_rc != 0) _qa_fail "unfiltered search returned rc=`=_rc'"
else {
    local _n18 = r(n)
    if (`_n18' != 821) _qa_fail "unfiltered search sees `_n18' records (expected the registry's 821)"
    di as text "  unfiltered search: `_n18' indicator records"
}

* ----------------------------------------------------------------------------
* TEST 19: an unrecognised flags() name matches NOTHING
*          (regression: it used to DROP the whole flag filter, so flags(sowk)
*           returned all 738 rows and poisoned AND-composition)
* ----------------------------------------------------------------------------
di as result _newline "TEST 19: unicefdata search, flags(sowk) matches nothing"
capture noisily unicefdata search, flags(sowk) limit(0)
local _rc19  = _rc
local _n19   = r(n)
local _bad19 "`r(flags_unknown)'"
if (`_rc19' != 0)          _qa_fail "search returned rc=`_rc19'"
if (`_n19' != 0)           _qa_fail "flags(sowk) returned `_n19' rows (filter dropped)"
if ("`_bad19'" != "sowk")  _qa_fail "r(flags_unknown) = '`_bad19'' (expected sowk)"

* the report must survive a quiet call - that is what r(flags_unknown) is for
quietly unicefdata search, flags(sowk)
if ("`r(flags_unknown)'" != "sowk") _qa_fail "r(flags_unknown) lost under quietly"

* AND-composition must not be poisoned either
quietly unicefdata search, type(impact) flags(sowk) limit(0)
local _n19b = r(n)
if (`_n19b' != 0) _qa_fail "type(impact) flags(sowk) returned `_n19b' rows"

* a half-known list keeps the known half and still reports the unknown one
quietly unicefdata search, flags(sowc) limit(0)
local _n19c = r(n)
quietly unicefdata search, flags(sowc sowk) limit(0)
local _n19d = r(n)
if (`_n19d' != `_n19c')             _qa_fail "flags(sowc sowk) = `_n19d' (expected `_n19c')"
if ("`r(flags)'" != "is_sowc")      _qa_fail "r(flags) = '`r(flags)''"
if ("`r(flags_unknown)'" != "sowk") _qa_fail "r(flags_unknown) = '`r(flags_unknown)''"
di as text "  flags(sowk) -> 0 hits, r(flags_unknown)=sowk; sowc half kept (`_n19c')"

* ----------------------------------------------------------------------------
* TEST 20: sdg() prefix stops at a TARGET BOUNDARY
*          (regression: sdg(1) used to match 16.2.1 / 16.9.1)
* ----------------------------------------------------------------------------
di as result _newline "TEST 20: unicefdata search, sdg(1) does not reach Goal 16"
capture noisily unicefdata search, sdg(1) limit(0)
local _rc20 = _rc
local _c20 "`r(codes)'"
local _n20  = r(n)
if (`_rc20' != 0) _qa_fail "search returned rc=`_rc20'"
if (`_n20' < 1)   _qa_fail "sdg(1) matched nothing"
foreach c of local _c20 {
    quietly _unicef_indicator_card, indicator(`c') nosdmx
    local _t20 "`r(sdg_target)'"
    if (substr("`_t20'", 1, 2) != "1.") _qa_fail "sdg(1) returned `c' with target `_t20'"
}
quietly unicefdata search, sdg(16) limit(0)
local _c20b "`r(codes)'"
local _n20b = r(n)
if (`_n20b' < 1) _qa_fail "sdg(16) matched nothing"
local _ovl20 0
foreach c of local _c20 {
    foreach g of local _c20b {
        if ("`c'" == "`g'") local _ovl20 1
    }
}
if (`_ovl20' != 0) _qa_fail "sdg(1) and sdg(16) overlap - the boundary is not enforced"
di as text "  sdg(1)=`_n20' and sdg(16)=`_n20b' are disjoint"

* ----------------------------------------------------------------------------
* TEST 21: limit(0) means "no cap" (Python's limit=0/None semantics)
* ----------------------------------------------------------------------------
di as result _newline "TEST 21: limit(0) shows everything, limit(3) caps at 3"
capture noisily unicefdata search, limit(0)
local _rc21 = _rc
local _n21  = r(n)
local _s21  = r(n_shown)
local _l21  = r(limit)
if (`_rc21' != 0)   _qa_fail "search returned rc=`_rc21'"
if (`_s21' != `_n21') _qa_fail "limit(0) showed `_s21' of `_n21' (it clamped)"
if (`_l21' != 0)    _qa_fail "r(limit) = `_l21' (expected 0)"
local _w21 : word count `r(codes)'
if (`_w21' != `_n21') _qa_fail "r(codes) has `_w21' codes, r(n)=`_n21'"
quietly unicefdata search, limit(3)
if (r(n_shown) != 3) _qa_fail "limit(3) showed `=r(n_shown)'"
if (r(limit) != 3)   _qa_fail "r(limit) = `=r(limit)' (expected 3)"
di as text "  limit(0): `_s21' of `_n21' shown; limit(3): 3 shown"

* ----------------------------------------------------------------------------
* TEST 22: the searched universe is the CARD STORE - identical in the three
*          languages.  Since #261 the store holds every code of the metadata
*          (821), the HAZARD_* family included; each hit has a card, and a
*          code outside the metadata is in neither.  Python and R assert the
*          same counts (6 heatwave, 2 climate).
* ----------------------------------------------------------------------------
di as result _newline "TEST 22: search universe = card store (no cardless hits)"
capture noisily unicefdata search, text(climate) limit(0)
if (_rc != 0)  _qa_fail "text(climate) returned rc=`=_rc'"
local _cl22 = r(n)
if (`_cl22' != 2) _qa_fail "text(climate) returned `_cl22' rows (expected 2)"
quietly unicefdata search, text(heatwave) limit(0)
local _h22 = r(n)
if (`_h22' != 6) _qa_fail "text(heatwave) returned `_h22' rows (expected 6)"
quietly unicefdata search, text(exposure) limit(0)
local _c22 "`r(codes)'"
local _n22 = r(n)
* 28 since the RDM sync of 6 Dec 2026, which linked PT_CHLD_MOTHER_IPV_12MNTH
* (its limitations say "exposure"); 27 before.
if (`_n22' != 28) _qa_fail "text(exposure) returned `_n22' rows (expected the 28 card-store hits)"
foreach c of local _c22 {
    quietly _unicef_indicator_card, indicator(`c') nosdmx
    if (r(found) != 1) _qa_fail "search hit `c' has no card (found=`=r(found)')"
}
* a code outside the metadata really is absent from the store
quietly _unicef_indicator_card, indicator(CLIMATE_HAZARD_HEATWAVE_DURATION)
if (r(found) != 0) _qa_fail "CLIMATE_HAZARD_HEATWAVE_DURATION should have no card"
di as text "  climate=`_cl22' heatwave=`_h22' exposure=`_n22' (all with cards)"

* ----------------------------------------------------------------------------
* TEST 23: describe, saving() behaves the same on BOTH branches
*          (regression: the no-RDM branch used "capture noisily", so a failed
*           export exited 0 and never set r(saving))
* ----------------------------------------------------------------------------
di as result _newline "TEST 23: describe saving() on the no-RDM branch (COD_DENGUE)"
tempfile cardstub23
local cardfile23 "`cardstub23'.yaml"
capture erase "`cardfile23'"
capture noisily unicefdata describe, indicator(COD_DENGUE) saving("`cardfile23'") replace
local _rc23 = _rc
local _sv23 "`r(saving)'"
if (`_rc23' != 0)   _qa_fail "no-RDM describe saving() returned rc=`_rc23'"
if ("`_sv23'" == "") _qa_fail "the no-RDM branch did not return r(saving)"
capture confirm file "`cardfile23'"
if (_rc != 0) _qa_fail "the no-RDM branch wrote no card file"
* and a clobber without replace must FAIL here exactly as it does with RDM
capture unicefdata describe, indicator(COD_DENGUE) saving("`cardfile23'")
local _rc23b = _rc
if (`_rc23b' == 0) _qa_fail "the no-RDM branch swallowed the export failure"
capture erase "`cardfile23'"
di as text "  both branches: rc propagates (`_rc23b') and r(saving) is returned"

* ----------------------------------------------------------------------------
* TEST 24: the EXPORT carries the dims contract {dimension, codes, names}
*          - real codelist values, names only where labels differ from codes
*          (roadmap pass 3b, finding 1: the codes used to be a hardcoded
*           human-label map, so the Stata export diverged from Python/R)
* ----------------------------------------------------------------------------
di as result _newline "TEST 24: exported dims[] == the {dimension, codes, names} contract"
tempfile dimstub
local dimfile "`dimstub'.yaml"
capture erase "`dimfile'"
capture noisily _unicef_card_export, indicator(CME_MRY0T4) saving("`dimfile'") replace
if (_rc != 0) _qa_fail "card export returned rc=`=_rc'"

* Read the dims: block back verbatim, bounded by the two exact section keys
* that surround it in card order (related, dims, links, provenance).  Lines
* are accumulated by pure macro concatenation - never through a macro
* EXPRESSION - so quoted YAML values cannot break the scan.
local _dimblock ""
local _in24 0
tempname fh24
file open `fh24' using "`dimfile'", read text
file read `fh24' l24
while (r(eof) == 0) {
    if (`"`macval(l24)'"' == "links:")      local _in24 0
    if (`"`macval(l24)'"' == "provenance:") local _in24 0
    if (`_in24' == 1) local _dimblock `"`macval(_dimblock)'~`macval(l24)'"'
    if (`"`macval(l24)'"' == "dims:") local _in24 1
    file read `fh24' l24
}
file close `fh24'

* the exact sequence Python/R write for CME_MRY0T4 (Stata quotes its scalars)
local _want24 `"~- dimension: "SEX"~  codes:~  - "F"~  - "M"~  - "_T"~- dimension: "WEALTH_QUINTILE"~  codes:~  - "Q1"~  - "Q2"~  - "Q3"~  - "Q4"~  - "Q5"~  - "_T"~  names:~  - "Lowest"~  - "Second"~  - "Middle"~  - "Fourth"~  - "Highest"~  - "Total""'
if (`"`macval(_dimblock)'"' != `"`macval(_want24)'"') _qa_fail "exported dims[] shape mismatch" `"got:`macval(_dimblock)'"'
if (strpos(`"`macval(_dimblock)'"', "Q1-Q5") > 0)      _qa_fail "exported dims[] still carries the hardcoded 'Q1-Q5' label"
if (strpos(`"`macval(_dimblock)'"', "age groups") > 0) _qa_fail "exported dims[] still carries the hardcoded 'age groups' label"
di as text "  dims[] exported with real codes + names"

* A high-cardinality "dimension" is a data universe, not a codelist:
* MNCH.DATA_SOURCE carries 2,878 codes on a single 48,177-character YAML line.
* Two things must hold: the over-long line must be read WHOLE (Mata fget()
* caps a line at 32,768 chars and returns the rest on the next call, which
* used to leak the opening "['" into the first code), and the card must omit
* codes[] above the cap rather than ship a silent partial list.
capture noisily _unicef_indicator_card, indicator(MNCH_ANC4)
if (_rc != 0) _qa_fail "MNCH_ANC4 card returned rc=`=_rc'"
local _nd24 = r(n_dims)
local _ds24 ""
forvalues i = 1/`_nd24' {
    if ("`r(dim`i')'" == "DATA_SOURCE") local _ds24 `i'
}
if ("`_ds24'" == "") _qa_fail "MNCH_ANC4 lost its DATA_SOURCE dimension"
else {
    if ("`r(dim`_ds24'_codes)'" != "")   _qa_fail "DATA_SOURCE (2,878 codes) should be reported without codes[]"
    if ("`r(dim`_ds24'_ncodes)'" != "2878") _qa_fail "r(dim`_ds24'_ncodes) = '`r(dim`_ds24'_ncodes)'' (expected 2878 - over-long line read short?)"
    di as text "  high-cardinality dimension: codes omitted, true count `r(dim`_ds24'_ncodes)' reported"
}
* the codelist-sized dimensions of the same indicator are unaffected.  The
* dimensions come back SORTED (one order in all three languages), so SEX is
* located by id rather than by position.
local _sx24 ""
forvalues i = 1/`_nd24' {
    if ("`r(dim`i')'" == "SEX") local _sx24 `i'
}
if ("`_sx24'" == "") _qa_fail "MNCH_ANC4 lost its SEX dimension"
else if ("`r(dim`_sx24'_codes)'" != "F|M|_T") _qa_fail "MNCH_ANC4 SEX codes = '`r(dim`_sx24'_codes)''"
if ("`r(dim1)'" != "AGE") _qa_fail "MNCH_ANC4 r(dim1) = '`r(dim1)'' (dims are sorted: AGE is first)"

* ----------------------------------------------------------------------------
* TEST 25: exports are byte-reproducible - no auto wall-clock stamp - and the
*          stamp / generated_at() opt-ins work (roadmap pass 3b, finding 2)
* ----------------------------------------------------------------------------
di as result _newline "TEST 25: unstamped export is byte-identical on a repeat run"
tempfile rep1 rep2
local rf1 "`rep1'.yaml"
local rf2 "`rep2'.yaml"
capture noisily unicefdata describe, indicator(CME_MRY0T4) saving("`rf1'") replace
if (_rc != 0) _qa_fail "first export returned rc=`=_rc'"
capture noisily unicefdata describe, indicator(CME_MRY0T4) saving("`rf2'") replace
if (_rc != 0) _qa_fail "second export returned rc=`=_rc'"

local _same20 1
local _nl20 0
tempname fa20 fb20
file open `fa20' using "`rf1'", read text
file open `fb20' using "`rf2'", read text
file read `fa20' la20
file read `fb20' lb20
while (r(eof) == 0) {
    local ++_nl20
    if (`"`macval(la20)'"' != `"`macval(lb20)'"') local _same20 0
    file read `fa20' la20
    file read `fb20' lb20
}
file close `fa20'
file close `fb20'
if (`_same20' != 1) _qa_fail "two unstamped exports of the same card differ"
if (`_nl20' < 50)   _qa_fail "the export looks truncated (`_nl20' lines)"
di as text "  two exports agree line for line (`_nl20' lines)"

* stamp adds a wall-clock timestamp; generated_at() sets an explicit one
capture noisily unicefdata describe, indicator(CME_MRY0T4) saving("`rf1'") replace stamp
if (_rc != 0) _qa_fail "stamp export returned rc=`=_rc'"
capture __unicef_rdm_lookup, yamlfile("`rf1'") indicator(_metadata) indent(0)
if ("`r(f_generated_at)'" == "") _qa_fail "stamp did not write _metadata.generated_at"

capture noisily unicefdata describe, indicator(CME_MRY0T4) saving("`rf2'") replace generated_at(2026-01-01T00:00:00)
if (_rc != 0) _qa_fail "generated_at() export returned rc=`=_rc'"
capture __unicef_rdm_lookup, yamlfile("`rf2'") indicator(_metadata) indent(0)
if ("`r(f_generated_at)'" != "2026-01-01T00:00:00") _qa_fail "generated_at() = '`r(f_generated_at)''"
di as text "  stamp / generated_at() opt-ins verified"
capture erase "`rf1'"
capture erase "`rf2'"

* ----------------------------------------------------------------------------
* TEST 26: the lookup helper reads a PYTHON-WRITTEN card export
*          (roadmap pass 3b, finding 3: Python/R write long-form values as
*           YAML literal block scalars "|-", which the reader used to corrupt
*           silently - the indicator leaked into the value, paragraphs
*           collapsed, and every key after the block was swallowed)
*
* The fixture is REAL PyYAML output, kept verbatim.  Regenerate it after a
* metadata resync (the expected lengths below are PyYAML's own):
*   cd python && python -c "from unicefdata.indicator_card import \
*     get_indicator_card, card_to_yaml; \
*     card_to_yaml(get_indicator_card('CME_MRY0T4'), \
*     '../stata/qa/fixtures/python_card_CME_MRY0T4.yaml')"
* ----------------------------------------------------------------------------
di as result _newline "TEST 26: __unicef_rdm_lookup reads a Python-written export"
local pycard "`qadir'/fixtures/python_card_CME_MRY0T4.yaml"
capture confirm file "`pycard'"
if (_rc != 0) _qa_fail "fixture missing: `pycard'"
else {
    capture noisily __unicef_rdm_lookup, yamlfile("`pycard'") indicator(long_form) indent(0)
    if (_rc != 0 | r(found) != 1) _qa_fail "python long_form section did not parse (rc=`=_rc')"
    else {
        * every key after the first block scalar must survive
        local _want21 "rationale concepts computation_method limitations sdg_progress_methodology"
        if ("`r(fields)'" != "`_want21'") _qa_fail "python long_form fields = '`r(fields)''"
        * the block indicator must NOT leak into the value, and the paragraph
        * breaks must be real newlines; lengths are PyYAML's own
        mata: st_local("_cm21",  st_global("r(f_computation_method)"))
        mata: st_local("_lim21", st_global("r(f_limitations)"))
        mata: st_local("_len21", strofreal(strlen(st_local("_cm21"))))
        mata: st_local("_llen21", strofreal(strlen(st_local("_lim21"))))
        mata: st_local("_pipe21", strofreal(strpos(st_local("_cm21"), "|") > 0))
        mata: st_local("_para21", strofreal(strpos(st_local("_cm21"), char(10) + char(10)) > 0))
        mata: st_local("_head21", substr(st_local("_cm21"), 1, 30))
        if ("`_pipe21'" != "0")    _qa_fail "the block indicator leaked into the value"
        if ("`_para21'" != "1")    _qa_fail "block-scalar paragraphs collapsed into one line"
        if ("`_len21'" != "1882")  _qa_fail "computation_method is `_len21' chars (PyYAML reads 1882)"
        if ("`_llen21'" != "2488") _qa_fail "limitations is `_llen21' chars (PyYAML reads 2488)"
        if (substr("`_head21'", 1, 3) != "The") _qa_fail "computation_method starts with '`_head21''"
    }
    * the sections AFTER the block scalars must still be reachable
    capture __unicef_rdm_lookup, yamlfile("`pycard'") indicator(provenance) indent(0)
    if (r(found) != 1)                          _qa_fail "python provenance section not found"
    if ("`r(f_rdm_id)'" != "138")               _qa_fail "python provenance.rdm_id = '`r(f_rdm_id)''"
    if ("`r(f_source)'" != "UNICEF RDM + SDMX") _qa_fail "python provenance.source = '`r(f_source)''"
    capture __unicef_rdm_lookup, yamlfile("`pycard'") indicator(_metadata) indent(0)
    if (r(found) != 1)                            _qa_fail "python _metadata section not found"
    if ("`r(f_content_type)'" != "indicator_card") _qa_fail "python _metadata.content_type = '`r(f_content_type)''"
    di as text "  python export read: block scalars, paragraphs and trailing sections intact"
}

* ----------------------------------------------------------------------------
* TEST 27: block-scalar styles and chomping (| |- |+ > >-), plus the guard
*          that an ordinary value merely STARTING with | or > is not mistaken
*          for a block header
* ----------------------------------------------------------------------------
di as result _newline "TEST 27: block-scalar styles, chomping and false positives"
tempfile bsyaml
tempname fh22
file open `fh22' using "`bsyaml'", write text replace
file write `fh22' "QA_BLOCK:" _n
file write `fh22' "  literal: |-" _n
file write `fh22' "    one" _n
file write `fh22' "" _n
file write `fh22' "    two" _n
file write `fh22' "  clipped: |" _n
file write `fh22' "    alpha" _n
file write `fh22' "  kept: |+" _n
file write `fh22' "    beta" _n
file write `fh22' "" _n
file write `fh22' "  folded: >-" _n
file write `fh22' "    fold me" _n
file write `fh22' "    onto one line" _n
file write `fh22' "  plainpipe: '|x| is a norm'" _n
file write `fh22' "  after: last" _n
file close `fh22'

capture noisily __unicef_rdm_lookup, yamlfile("`bsyaml'") indicator(QA_BLOCK) indent(0)
if (_rc != 0 | r(found) != 1) _qa_fail "block-scalar fixture did not parse (rc=`=_rc')"
else {
    if ("`r(fields)'" != "literal clipped kept folded plainpipe after") _qa_fail "block fixture fields = '`r(fields)''"
    mata: st_local("_ok22a", strofreal(st_global("r(f_literal)")   == "one" + char(10) + char(10) + "two"))
    mata: st_local("_ok22b", strofreal(st_global("r(f_clipped)")   == "alpha" + char(10)))
    mata: st_local("_ok22c", strofreal(st_global("r(f_kept)")      == "beta" + char(10) + char(10)))
    mata: st_local("_ok22d", strofreal(st_global("r(f_folded)")    == "fold me onto one line"))
    mata: st_local("_ok22e", strofreal(st_global("r(f_plainpipe)") == "|x| is a norm"))
    if ("`_ok22a'" != "1") _qa_fail "literal |- chomping/paragraph wrong"
    if ("`_ok22b'" != "1") _qa_fail "clip | chomping wrong (expected one trailing newline)"
    if ("`_ok22c'" != "1") _qa_fail "keep |+ chomping wrong"
    if ("`_ok22d'" != "1") _qa_fail "folded >- did not fold onto one line"
    if ("`_ok22e'" != "1") _qa_fail "a plain value starting with | was read as a block header"
    if ("`r(f_after)'" != "last") _qa_fail "the key after the blocks was swallowed: '`r(f_after)''"
    di as text "  literal / clip / keep / folded chomping and the false-positive guard all correct"
}

* ============================================================================
* RENDERED-CARD TESTS (info() card layout v2, roadmap pass 3b)
*
* These do not inspect r() - they capture what the user actually SEES.  The
* card is rendered into a named plain-text log at a given linesize and the
* log is scanned in Mata (quote-safe: no rendered line ever passes through a
* macro expression).
*
* Scanning is windowed between two printed SENTINELS rather than between the
* first and last rule: Stata writes its own log-file header ("log:
* C:\...\long\path.log") between two full-width dashed rules, and that header
* would otherwise be counted as card content - including a path line that can
* be wider than linesize.  Command-echo lines (". ...") and the "r; t=" timer
* lines are dropped inside the window.
* ============================================================================
capture mata: mata drop _qa_card_scan()
mata:
// Scan one captured card render.  Sets caller locals <pfx>n, <pfx>max,
// <pfx>rule, <pfx>bad, <pfx>gut, <pfx>lit, <pfx>def, <pfx>urn, <pfx>det,
// <pfx>sdg, <pfx>hdr, <pfx>reln, <pfx>reldup:
//   n       lines inside the card window (-1 = log unreadable, 0 = no rules)
//   max     widest rendered line, in CHARACTERS (the em dash and the middle
//           dot are multibyte - byte length would over-count and pass a card
//           that actually overruns)
//   rule    rules exactly linesize wide      bad  rules of any other width
//   gut     lines OFF the one gutter (leading spaces not in {0, 1, 14})
//   lit     lines carrying an unrendered SMCL directive as literal text
//   def     rows labelled "Definition"       urn  rows labelled "URN"
//   det     "Indicator details" section headers
//   sdg     1 = sdgneedle is right-aligned flush with linesize on a header line
//   hdr     1 = the header block (rule 1 -> rule 2) ENDS with hdrneedle
//   reln    N parsed out of a "Related (N)" row (0 = no such row)
//   reldup  repeated codes on the Related row (0 = deduped)
//   ann     "(paragraph 1 of N)" annotations seen
//   annbad  annotations NOT starting in column 32 (1-based) - the column is
//           FIXED, not flush right, so successive annotations line up; it is
//           the same column Python (_ANNOT_COL) and R (CARD_ANNOT_COL) use
void _qa_card_scan(string scalar fname, real scalar ls, string scalar pfx,
                   string scalar sdgneedle, string scalar hdrneedle)
{
    real scalar      fh, n, i, j, first, last, second, w, lead, p
    real scalar      maxlen, nrule, nbad, ngut, nlit, ndef, nurn, ndet
    real scalar      sdgok, hdrok, reln, reldup, nann, nannbad
    string scalar    line, t, hdr, rel, tok
    string colvector L
    real colvector   R
    string rowvector lits, toks, seen

    lits = ("{stata", "{p2col", "{space", "{hline", "{p ", "{browse",
            "{bf:", "{col ", "{txt}", "{res}", "{p_end}")

    fh = _fopen(fname, "r")
    if (fh < 0) {
        st_local(pfx + "n", "-1")
        return
    }
    // Keep only the lines BETWEEN the sentinels, dropping command echo and
    // timer lines (the echo of the sentinel di itself starts with ". ").
    L = J(0, 1, "")
    R = J(0, 1, 0)
    p = 0
    while ((line = fget(fh)) != J(0, 0, "")) {
        n = strlen(line)
        if (n > 0 & substr(line, n, 1) == char(13)) line = substr(line, 1, n - 1)
        t = strtrim(line)
        if (substr(t, 1, 2) == ". " | substr(t, 1, 3) == "r; ") continue
        if (t == "QA_CARD_BEGIN") {
            p = 1
            continue
        }
        if (t == "QA_CARD_END") {
            p = 0
            continue
        }
        if (p == 0) continue
        L = L \ line
        R = R \ (strlen(t) >= 10 & subinstr(t, "-", "") == "" ? 1 : 0)
    }
    fclose(fh)

    if (rows(L) == 0) {
        st_local(pfx + "n", "0")
        return
    }
    first = second = 0
    for (i = 1; i <= rows(L); i++) {
        if (R[i] == 0) continue
        if (first  == 0)      first  = i
        else if (second == 0) second = i
    }

    maxlen = nrule = nbad = ngut = nlit = ndef = nurn = ndet = 0
    sdgok  = hdrok = reln = reldup = nann = nannbad = 0
    hdr    = rel = ""
    for (i = 1; i <= rows(L); i++) {
        line = L[i]
        t    = strtrim(line)
        if (t == "") continue

        w = ustrlen(line)
        if (R[i]) {
            if (w == ls) nrule++
            else         nbad++
            continue
        }
        if (w > maxlen) maxlen = w

        lead = ustrlen(line) - ustrlen(strltrim(line))
        if (lead != 0 & lead != 1 & lead != 14) ngut++

        for (j = 1; j <= cols(lits); j++) {
            if (strpos(line, lits[j]) > 0) {
                nlit++
                j = cols(lits)          // count each offending line once
            }
        }
        // "(paragraph 1 of N)" must start in column 32 on EVERY section, so
        // successive annotations line up (a fixed column, never flush right)
        p = strpos(line, "(paragraph 1 of ")
        if (p > 0) {
            nann++
            if (p != 32) nannbad++
        }
        if (substr(line, 1, 12) == " Definition ")        ndef++
        if (substr(line, 1,  5) == " URN ")               nurn++
        if (substr(line, 1, 18) == " Indicator details")  ndet++
        if (substr(line, 1,  9) == " Related "  |
            substr(line, 1,  9) == " Related(")           rel = line

        // header block = everything between the first and the second rule
        if (first > 0 & second > 0 & i > first & i < second) {
            hdr = hdr + (hdr != "" ? " " : "") + t
        }

        if (sdgneedle != "" & w == ls) {
            if (usubstr(line, ls - ustrlen(sdgneedle) + 1, ustrlen(sdgneedle)) == sdgneedle) sdgok = 1
        }
    }
    if (hdrneedle != "") {
        hdrok = (ustrlen(hdr) >= ustrlen(hdrneedle) &
                 usubstr(hdr, ustrlen(hdr) - ustrlen(hdrneedle) + 1,
                         ustrlen(hdrneedle)) == hdrneedle)
    }

    // "Related (N)" count and duplicate scan (codes are separated by a
    // literal middle dot; "+K more" is not a code)
    if (rel != "") {
        p = strpos(rel, "(")
        if (p > 0) reln = strtoreal(substr(rel, p + 1, strpos(rel, ")") - p - 1))
        toks = tokens(subinstr(subinstr(rel, uchar(183), " "), ")", ") "))
        seen = J(1, 0, "")
        for (j = 1; j <= cols(toks); j++) {
            tok = toks[j]
            if (tok == "Related" | tok == "more")   continue
            if (substr(tok, 1, 1) == "(")           continue
            if (substr(tok, 1, 1) == "+")           continue
            if (cols(seen) == 0) {
                seen = tok
                continue
            }
            if (anyof(seen, tok)) reldup++
            seen = (seen, tok)
        }
    }

    st_local(pfx + "n",      strofreal(rows(L)))
    st_local(pfx + "max",    strofreal(maxlen))
    st_local(pfx + "rule",   strofreal(nrule))
    st_local(pfx + "bad",    strofreal(nbad))
    st_local(pfx + "gut",    strofreal(ngut))
    st_local(pfx + "lit",    strofreal(nlit))
    st_local(pfx + "def",    strofreal(ndef))
    st_local(pfx + "urn",    strofreal(nurn))
    st_local(pfx + "det",    strofreal(ndet))
    st_local(pfx + "sdg",    strofreal(sdgok))
    st_local(pfx + "hdr",    strofreal(hdrok))
    st_local(pfx + "reln",   strofreal(reln))
    st_local(pfx + "reldup", strofreal(reldup))
    st_local(pfx + "ann",    strofreal(nann))
    st_local(pfx + "annbad", strofreal(nannbad))
}

// ---------------------------------------------------------------------------
// Helpers for the dims[] parity gate (TEST 31)
// ---------------------------------------------------------------------------

// Space-separated list of the parity fixture's indicator blocks (a block key
// is a column-0 "CODE:" line; the "_metadata" header is not an indicator).
void _qa_fixture_codes(string scalar fname)
{
    real scalar   fh, L
    string scalar line, key, out

    out = ""
    st_local("_pcodes", "")
    fh = _fopen(fname, "r")
    if (fh < 0) return
    while ((line = fget(fh)) != J(0, 0, "")) {
        L = strlen(line)
        if (L > 0 & substr(line, L, 1) == char(13)) line = substr(line, 1, L - 1)
        if (line == "")                  continue
        if (substr(line, 1, 1) == " ")   continue
        if (substr(line, 1, 1) == "#")   continue
        L = strlen(line)
        if (substr(line, L, 1) != ":")   continue
        key = substr(line, 1, L - 1)
        if (key == "_metadata")          continue
        out = out + (out != "" ? " " : "") + key
    }
    fclose(fh)
    st_local("_pcodes", out)
}

// Rebuild the fixture's two strings from the CARD's r() macros, quote-safely
// (no rendered metadata ever reaches a macro expression):
//   _got_dims    "DIM (c1 c2)|DIM2 (c3)"          == Stata's r(dims)
//   _got_names   "DIM (l1 ~ l2) ;; DIM2 (l3)"     only dims that carry names
void _qa_card_dimstrings()
{
    real scalar   n, i
    string scalar dims, names, d, cd, nm

    // r(n_dims) is a SCALAR, not a macro - st_global() would read it as ""
    n = st_numscalar("r(n_dims)")
    if (n == . | n < 0) n = 0
    dims  = ""
    names = ""
    for (i = 1; i <= n; i++) {
        d  = st_global("r(dim" + strofreal(i) + ")")
        // codes and names both arrive "|"-joined (a code may contain spaces,
        // a label may contain semicolons); the DISPLAY string the three
        // languages agree on is space-joined
        cd = subinstr(st_global("r(dim" + strofreal(i) + "_codes)"), "|", " ")
        nm = st_global("r(dim" + strofreal(i) + "_names)")
        dims = dims + (dims != "" ? "|" : "") +
               (cd != "" ? d + " (" + cd + ")" : d)
        if (nm != "") {
            names = names + (names != "" ? " ;; " : "") +
                    d + " (" + subinstr(nm, "|", " ~ ") + ")"
        }
    }
    st_local("_got_dims",  dims)
    st_local("_got_names", names)
    st_local("_got_ndims", strofreal(n))
}
end

* ----------------------------------------------------------------------------
* TEST 28: the RENDERED card tracks linesize at 79, 110 and 160
*          (v1 drew {hline 70} rules while the text wrapped at linesize, so
*           the box was visibly narrower than its own contents)
* ----------------------------------------------------------------------------
di as result _newline "TEST 28: rendered info() card geometry at linesize 79 / 110 / 160"
foreach _w in 79 110 160 {
    tempfile card28
    set linesize `_w'
    capture log close qacard28
    quietly log using "`card28'.log", text name(qacard28) replace
    di "QA_CARD_BEGIN"
    capture noisily unicefdata, info(CME_MRY0T4)
    di "QA_CARD_END"
    capture log close qacard28
    set linesize 255
    mata: _qa_card_scan(st_local("card28") + ".log", `_w', "c28", "SDG 3.2.1", "")
    if (`c28n' <= 0)      _qa_fail "linesize `_w': card render captured nothing (scan=`c28n')"
    if (`c28rule' < 6)    _qa_fail "linesize `_w': only `c28rule' full-width rules (expected 6: header, details, fetch)"
    if (`c28bad' != 0)    _qa_fail "linesize `_w': `c28bad' rule(s) do NOT span linesize"
    if (`c28max' > `_w')  _qa_fail "linesize `_w': widest rendered line is `c28max' chars"
    if (`c28gut' != 0)    _qa_fail "linesize `_w': `c28gut' line(s) off the one gutter (leading spaces not 0/1/14)"
    if (`c28lit' != 0)    _qa_fail "linesize `_w': `c28lit' line(s) show a literal SMCL directive"
    if (`c28def' != 1)    _qa_fail "linesize `_w': Definition appears `c28def' time(s), expected exactly 1"
    if (`c28sdg' != 1)    _qa_fail "linesize `_w': the SDG target is not right-aligned flush with linesize"
    if (`c28urn' != 0)    _qa_fail "linesize `_w': URN printed on the default card (verbose-only now)"
    if (`c28det' != 1)    _qa_fail "linesize `_w': Indicator details header appears `c28det' time(s)"
    if (`c28reldup' != 0) _qa_fail "linesize `_w': `c28reldup' duplicate code(s) on the Related row"
    di as text "  linesize `_w': `c28rule' rules, widest line `c28max', gutter clean, no literal SMCL"
}

* ----------------------------------------------------------------------------
* TEST 29: a long name WRAPS into the gutter instead of truncating, and the
*          Related row is deduped (RDM ships MNCH_ANC4 with CME_MRM0 twice;
*          rdm_client.normalize_rdm now dedupes order-preservingly at sync)
* ----------------------------------------------------------------------------
di as result _newline "TEST 29: long header name wraps; Related deduped (MNCH_ANC4)"
foreach _w in 79 110 160 {
    tempfile card29
    set linesize `_w'
    capture log close qacard29
    quietly log using "`card29'.log", text name(qacard29) replace
    di "QA_CARD_BEGIN"
    capture noisily unicefdata, info(MNCH_ANC4)
    di "QA_CARD_END"
    capture log close qacard29
    set linesize 255
    mata: _qa_card_scan(st_local("card29") + ".log", `_w', "c29", "", "by any provider")
    if (`c29n' <= 0)      _qa_fail "linesize `_w': MNCH_ANC4 render captured nothing"
    if (`c29hdr' != 1)    _qa_fail "linesize `_w': the header name is truncated (it must end '... by any provider')"
    if (`c29max' > `_w')  _qa_fail "linesize `_w': widest rendered line is `c29max' chars"
    if (`c29bad' != 0)    _qa_fail "linesize `_w': `c29bad' rule(s) do NOT span linesize"
    if (`c29gut' != 0)    _qa_fail "linesize `_w': `c29gut' line(s) off the one gutter"
    if (`c29lit' != 0)    _qa_fail "linesize `_w': `c29lit' line(s) show a literal SMCL directive"
    if (`c29reln' != 5)   _qa_fail "linesize `_w': Related (`c29reln') - the deduped list has 5 codes (RDM ships 6)"
    if (`c29reldup' != 0) _qa_fail "linesize `_w': `c29reldup' duplicate code(s) on the Related row"
    di as text "  linesize `_w': header wrapped intact, Related (`c29reln') deduped"
}

* ----------------------------------------------------------------------------
* TEST 30: "Indicator details" is a clean TAIL - present only when the
*          indicator has long-form text (283 registry codes have none, and
*          they must not get an empty section header) - and the URN is
*          verbose-only
* ----------------------------------------------------------------------------
di as result _newline "TEST 30: Indicator details only when long-form exists; URN verbose-only"
set linesize 110

tempfile card30a
capture log close qacard30a
quietly log using "`card30a'.log", text name(qacard30a) replace
di "QA_CARD_BEGIN"
capture noisily unicefdata, info(COD_DENGUE)
di "QA_CARD_END"
capture log close qacard30a
mata: _qa_card_scan(st_local("card30a") + ".log", 110, "c30a", "", "")
if (`c30an' <= 0)   _qa_fail "COD_DENGUE render captured nothing"
if (`c30adet' != 0) _qa_fail "COD_DENGUE has no long-form record but printed `c30adet' Indicator details header(s)"
if (`c30abad' != 0) _qa_fail "COD_DENGUE: `c30abad' rule(s) do NOT span linesize"
if (`c30agut' != 0) _qa_fail "COD_DENGUE: `c30agut' line(s) off the one gutter"
if (`c30alit' != 0) _qa_fail "COD_DENGUE: `c30alit' line(s) show a literal SMCL directive"

tempfile card30b
capture log close qacard30b
quietly log using "`card30b'.log", text name(qacard30b) replace
di "QA_CARD_BEGIN"
capture noisily unicefdata, info(CME_MRY0T4) verbose
di "QA_CARD_END"
capture log close qacard30b
mata: _qa_card_scan(st_local("card30b") + ".log", 110, "c30b", "", "")
if (`c30bn' <= 0)   _qa_fail "verbose render captured nothing"
if (`c30burn' != 1) _qa_fail "verbose card shows `c30burn' URN row(s), expected exactly 1"
if (`c30blit' != 0) _qa_fail "verbose card: `c30blit' line(s) show a literal SMCL directive"
* The verbose tail is part of the card: its "Disaggregation details" block must
* sit on the SAME col-15 gutter as everything else (it used to print at
* _col(4)/_col(6), i.e. leading runs of 3 and 5 spaces), and must not overrun.
if (`c30bgut' != 0) _qa_fail "verbose card: `c30bgut' line(s) off the one gutter (the verbose tail too)"
if (`c30bmax' > 110) _qa_fail "verbose card: widest rendered line is `c30bmax' chars"
if (`c30bbad' != 0) _qa_fail "verbose card: `c30bbad' rule(s) do NOT span linesize"

tempfile card30c
capture log close qacard30c
quietly log using "`card30c'.log", text name(qacard30c) replace
di "QA_CARD_BEGIN"
capture noisily unicefdata, info(CME_MRY0T4) fullmetadata
di "QA_CARD_END"
capture log close qacard30c
mata: _qa_card_scan(st_local("card30c") + ".log", 110, "c30c", "", "")
if (`c30cn' <= 0)   _qa_fail "fullmetadata render captured nothing"
if (`c30cdet' != 1) _qa_fail "fullmetadata card shows `c30cdet' Indicator details header(s), expected 1"
if (`c30cgut' != 0) _qa_fail "fullmetadata card: `c30cgut' line(s) off the one gutter"
if (`c30clit' != 0) _qa_fail "fullmetadata card: `c30clit' line(s) show a literal SMCL directive"
if (`c30curn' != 0) _qa_fail "fullmetadata card printed the URN (verbose-only)"
if (`c30cann' != 0) _qa_fail "fullmetadata card still annotates `c30cann' section(s) with (paragraph 1 of N)"
di as text "  details tail conditional, URN verbose-only, fullmetadata clean"

* ----------------------------------------------------------------------------
* TEST 34: the "(paragraph 1 of N)" annotation sits at a FIXED column (32),
*          not flush right, so successive annotations line up under each other
*          - the locked layout-v2 sample, the shipped help example, and the
*          Python/R renderers all use this column
* ----------------------------------------------------------------------------
di as result _newline "TEST 34: (paragraph 1 of N) is at the fixed column 32"
foreach _w in 79 110 160 {
    tempfile card31
    set linesize `_w'
    capture log close qacard31
    quietly log using "`card31'.log", text name(qacard31) replace
    di "QA_CARD_BEGIN"
    capture noisily unicefdata, info(CME_MRY0T4)
    di "QA_CARD_END"
    capture log close qacard31
    set linesize 255
    mata: _qa_card_scan(st_local("card31") + ".log", `_w', "c31", "", "")
    if (`c31ann' < 2)     _qa_fail "linesize `_w': only `c31ann' annotation(s) - CME_MRY0T4 has several tiered sections"
    if (`c31annbad' != 0) _qa_fail "linesize `_w': `c31annbad' annotation(s) not in column 32 (flush-right regression)"
    di as text "  linesize `_w': `c31ann' annotations, all in column 32"
}

set linesize 255

* ----------------------------------------------------------------------------
* TEST 35: 'unicefdata, info(CODE)' returns the CARD's resolved name
*          (regression: r(name) was the SDMX codelist line, which the
*           line-oriented reader truncates for folded long names, so r(name)
*           disagreed with the name the card printed)
* ----------------------------------------------------------------------------
di as result _newline "TEST 35: info() returns the full r(name)"
quietly _unicef_indicator_card, indicator(MNCH_ANC4) nosdmx
mata: st_local("_cardname", st_global("r(name)"))
capture noisily unicefdata, info(MNCH_ANC4)
if (_rc != 0) _qa_fail "info(MNCH_ANC4) returned rc=`=_rc'"
else {
    mata: st_local("_infoname", st_global("r(name)"))
    mata: st_local("_eq32", strofreal(st_local("_infoname") == st_local("_cardname")))
    mata: st_local("_len32", strofreal(strlen(st_local("_infoname"))))
    if ("`_eq32'" != "1") _qa_fail "info() r(name) != the card's r(name)"
    if (`_len32' < 100)   _qa_fail "info() r(name) is `_len32' chars - the folded codelist line truncates at ~90"
    mata: st_local("_tail32", strofreal(substr(st_local("_infoname"), strlen(st_local("_infoname")) - 14, .) == "by any provider"))
    if ("`_tail32'" != "1") _qa_fail "info() r(name) is truncated (it must end 'by any provider')"
    di as text "  r(name) is the card's full `_len32'-character name"
}

* ----------------------------------------------------------------------------
* TEST 36: dims[] PARITY over the whole fixture - the same expected strings
*          Python (python/tests/test_indicator_card.py) and R
*          (r/tests/testthat/test-indicator-card.R) assert against.  One
*          source, one filtering rule, one order in the three languages;
*          regenerate with python/scripts/build_dims_parity_fixture.py
* ----------------------------------------------------------------------------
di as result _newline "TEST 36: dims[] parity over the cross-language fixture"
local pfix "`qadir'/fixtures/card_dims_parity.yaml"
capture confirm file "`pfix'"
if (_rc != 0) _qa_fail "dims parity fixture missing: `pfix'"
else {
    mata: _qa_fixture_codes(st_local("pfix"))
    local _np : word count `_pcodes'
    if (`_np' < 25) _qa_fail "the parity fixture covers only `_np' indicators (expected >= 25)"

    local _pbad 0
    foreach c of local _pcodes {
        capture quietly _unicef_indicator_card, indicator("`c'")
        if (_rc != 0) _qa_fail "card returned rc=`=_rc' for `c'"
        else {
            mata: _qa_card_dimstrings()
            capture __unicef_rdm_lookup, yamlfile("`pfix'") indicator(`c') indent(0)
            if (_rc != 0 | r(found) != 1) _qa_fail "no fixture block for `c'"
            else {
                mata: st_local("_wd", st_global("r(f_dims)"))
                mata: st_local("_wn", st_global("r(f_names)"))
                local _wnd "`r(f_n_dims)'"
                mata: st_local("_eqd", strofreal(st_local("_got_dims")  == st_local("_wd")))
                mata: st_local("_eqn", strofreal(st_local("_got_names") == st_local("_wn")))
                if ("`_eqd'" != "1") {
                    local ++_pbad
                    mata: st_local("_lg", strofreal(strlen(st_local("_got_dims"))))
                    mata: st_local("_lw", strofreal(strlen(st_local("_wd"))))
                    _qa_fail "`c': dims[] differ from the fixture (got `_lg' chars, want `_lw')"
                }
                if ("`_eqn'" != "1") {
                    local ++_pbad
                    _qa_fail "`c': dims[] names differ from the fixture"
                }
                if ("`_got_ndims'" != "`_wnd'") _qa_fail "`c': n_dims `_got_ndims' != fixture `_wnd'"
            }
        }
    }
    if (`_pbad' == 0) di as text "  `_np' indicators: dims[] and names identical to the Python/R fixture"
}

set linesize 255

* ============================================================================
* LINK + EXPORT-FORMAT TESTS (roadmap: "Bug - clickable Fetch/search links
* suggest a 2-country subset", and the pass-3 card-export contract)
*
* These scan the SMCL log, not the plain-text one: a text log has already
* stripped the {stata ...} directives, so it can prove the card LOOKS right
* while the clickable COMMAND still hardcodes countries(AFG BGD).  What a
* click actually runs is only visible in SMCL.
* ============================================================================
capture mata: mata drop _qa_link_scan()
capture mata: mata drop _qa_json_scan()
capture mata: mata drop _qa_same_bytes()
mata:
// 1 when two files hold exactly the same bytes (0 when either is unreadable).
// The ".json is really YAML" regression is precisely byte-equality with the
// ".yaml" sibling, so this is the assertion that names the bug.
real scalar _qa_same_bytes(string scalar a, string scalar b)
{
    real scalar   fa, fb, same
    string scalar la, lb

    fa = _fopen(a, "r")
    if (fa < 0) return(0)
    fb = _fopen(b, "r")
    if (fb < 0) {
        fclose(fa)
        return(0)
    }
    same = 1
    while (1) {
        la = fget(fa)
        lb = fget(fb)
        if (la == J(0, 0, "") & lb == J(0, 0, "")) break
        if (la == J(0, 0, "") | lb == J(0, 0, "")) {
            same = 0
            break
        }
        if (la != lb) {
            same = 0
            break
        }
    }
    fclose(fa)
    fclose(fb)
    return(same)
}

// Scan a captured log.  Sets <pfx>n (lines counted, -1 = unreadable),
// <pfx>ctry (lines containing "countries("), <pfx>want (lines containing the
// needle) and <pfx>cont (lines Stata broke with its own "> " marker).
//
// windowed = 1 restricts the scan to the QA_CARD_BEGIN/END sentinels and drops
// command-echo (". ") and timer ("r; ") lines.  That is REQUIRED for the "> "
// check, because Stata uses "> " for TWO different things in a text log:
//   (a) continuing a long COMMAND ECHO - the echo of
//       "capture noisily unicefdata, info(PT_CHLD_1-14_PS-PSY-V_CGVR)" is 61
//       characters and splits at linesize 60.  Not card output.
//   (b) continuing a printed LINE the program did not wrap itself - which is
//       exactly the defect this test exists to catch.
// An echo continuation only ever follows an echo line, so the echo state is
// carried across lines and its "> " continuations are dropped with it.
void _qa_link_scan(string scalar fname, string scalar needle, string scalar pfx,
                   real scalar windowed)
{
    real scalar   fh, n, nctry, nwant, ncont, len, inwin, echo
    string scalar line, t

    n = nctry = nwant = ncont = 0
    inwin = (windowed ? 0 : 1)
    echo  = 0
    fh = _fopen(fname, "r")
    if (fh < 0) {
        st_local(pfx + "n", "-1")
        return
    }
    while ((line = fget(fh)) != J(0, 0, "")) {
        len = strlen(line)
        if (len > 0 & substr(line, len, 1) == char(13)) line = substr(line, 1, len - 1)
        t = strtrim(line)
        if (windowed) {
            if (t == "QA_CARD_BEGIN") {
                inwin = 1
                continue
            }
            if (t == "QA_CARD_END") {
                inwin = 0
                continue
            }
            if (inwin == 0) continue
            if (substr(t, 1, 2) == ". ") {
                echo = 1
                continue
            }
            if (substr(t, 1, 3) == "r; ") continue
            if (echo == 1 & substr(t, 1, 2) == "> ") continue
            echo = 0
        }
        n++
        if (strpos(line, "countries(") > 0) nctry++
        if (substr(t, 1, 2) == "> ")        ncont++
        if (needle != "") {
            if (strpos(line, needle) > 0) nwant++
        }
    }
    fclose(fh)
    st_local(pfx + "n",    strofreal(n))
    st_local(pfx + "ctry", strofreal(nctry))
    st_local(pfx + "want", strofreal(nwant))
    st_local(pfx + "cont", strofreal(ncont))
}

// Structural check on an exported JSON card.  Walks the file character by
// character, tracking string state and backslash escapes, so a brace inside a
// definition is never mistaken for structure.  Sets <pfx>n (lines, -1 =
// unreadable), <pfx>bad (structural faults: unbalanced depth, a comma before a
// closer, a first/last character that is not the document brace) and the
// content probes <pfx>sdg, <pfx>flag, <pfx>ctype, <pfx>para.
void _qa_json_scan(string scalar fname, string scalar pfx)
{
    real scalar   fh, n, depth, mind, bad, instr, esc, i, len, prevcomma
    string scalar line, t, ch, q, all
    real scalar   sdg, flag, ctype, para

    n = depth = mind = bad = instr = esc = prevcomma = 0
    sdg = flag = ctype = para = 0
    q   = char(34)
    all = ""

    fh = _fopen(fname, "r")
    if (fh < 0) {
        st_local(pfx + "n", "-1")
        return
    }
    while ((line = fget(fh)) != J(0, 0, "")) {
        len = strlen(line)
        if (len > 0 & substr(line, len, 1) == char(13)) line = substr(line, 1, len - 1)
        n++
        t = strtrim(line)
        if (n == 1) {
            if (t != "{") bad++
        }
        // a comma may never be the last thing before a closing brace/bracket
        if (prevcomma == 1) {
            if (substr(t, 1, 1) == "}" | substr(t, 1, 1) == "]") bad++
        }
        prevcomma = 0
        if (strlen(t) > 0) {
            if (substr(t, strlen(t), 1) == ",") prevcomma = 1
        }
        all = all + t
        len = strlen(line)
        for (i = 1; i <= len; i++) {
            ch = substr(line, i, 1)
            if (esc == 1) {
                esc = 0
                continue
            }
            if (instr == 1) {
                if (ch == char(92)) esc = 1
                else if (ch == q)   instr = 0
                continue
            }
            if (ch == q) {
                instr = 1
                continue
            }
            if (ch == "{" | ch == "[") depth++
            if (ch == "}" | ch == "]") depth--
            if (depth < mind) mind = depth
        }
    }
    fclose(fh)
    if (depth != 0) bad++
    if (mind  <  0) bad++
    if (instr == 1) bad++
    if (t != "}")   bad++

    // content probes - built with char(34) so no quote ever reaches a macro
    if (strpos(all, q + "sdg_target" + q + ": " + q + "3.2.1" + q) > 0)          sdg++
    if (strpos(all, q + "is_sdg" + q + ": true") > 0)                            flag++
    if (strpos(all, q + "content_type" + q + ": " + q + "indicator_card" + q) > 0) ctype++
    // paragraph breaks survive as the two-character escape \n\n inside a string
    if (strpos(all, char(92) + "n" + char(92) + "n") > 0)                        para++

    st_local(pfx + "n",     strofreal(n))
    st_local(pfx + "bad",   strofreal(bad))
    st_local(pfx + "sdg",   strofreal(sdg))
    st_local(pfx + "flag",  strofreal(flag))
    st_local(pfx + "ctype", strofreal(ctype))
    st_local(pfx + "para",  strofreal(para))
}
end

* ----------------------------------------------------------------------------
* TEST 31: no clickable action hardcodes countries().  The card's Fetch link
*          and every code link in the search hit table must run
*          "unicefdata, indicator(CODE) clear" - which fetches ALL countries -
*          not a 2-country subset (roadmap: "Bug - clickable Fetch/search
*          links suggest a 2-country subset").  Also: the Fetch line is now
*          {p}-wrapped like every other card row, so Stata never breaks it
*          with its own "> " continuation marker.
* ----------------------------------------------------------------------------
di as result _newline "TEST 31: clickable Fetch/search commands fetch ALL countries"

* (a) the card's Fetch link, captured as SMCL (a text log has already stripped
*     the directive, so it cannot see what the click would run)
tempfile card31
set linesize 110
capture log close qacard31
quietly log using "`card31'.smcl", smcl name(qacard31) replace
capture noisily unicefdata, info(CME_MRY0T4)
capture log close qacard31
mata: _qa_link_scan(st_local("card31") + ".smcl", "unicefdata, indicator(CME_MRY0T4) clear", "c31", 0)
if (`c31n' <= 0)     _qa_fail "TEST 31a: the SMCL card render captured nothing"
if (`c31ctry' != 0)  _qa_fail "TEST 31a: `c31ctry' card line(s) still carry countries( - a click fetches a subset"
if (`c31want' <= 0)  _qa_fail "TEST 31a: the Fetch link does not run 'unicefdata, indicator(CME_MRY0T4) clear'"

* (b) the search hit table's code links
tempfile srch31
capture log close qasrch31
quietly log using "`srch31'.smcl", smcl name(qasrch31) replace
capture noisily unicefdata, search(stunting) limit(5)
capture log close qasrch31
mata: _qa_link_scan(st_local("srch31") + ".smcl", "unicefdata, indicator(NT_ANT_HAZ_NE2) clear", "s31", 0)
if (`s31n' <= 0)     _qa_fail "TEST 31b: the SMCL search render captured nothing"
if (`s31ctry' != 0)  _qa_fail "TEST 31b: `s31ctry' search line(s) still carry countries( in a clickable action"
if (`s31want' <= 0)  _qa_fail "TEST 31b: the search hit link does not run 'unicefdata, indicator(CODE) clear'"

* (c) the byflow search table (a second, separately built link row)
tempfile flow31
capture log close qaflow31
quietly log using "`flow31'.smcl", smcl name(qaflow31) replace
capture noisily unicefdata, search(stunting) byflow limit(5)
capture log close qaflow31
mata: _qa_link_scan(st_local("flow31") + ".smcl", "", "f31", 0)
if (`f31n' <= 0)    _qa_fail "TEST 31c: the SMCL byflow render captured nothing"
if (`f31ctry' != 0) _qa_fail "TEST 31c: `f31ctry' byflow line(s) still carry countries( in a clickable action"

* (d) the Fetch line WRAPS on the card instead of using Stata's "> " marker.
*     A long code at a narrow linesize is the reproducing case.
tempfile card31d
set linesize 60
capture log close qacard31d
quietly log using "`card31d'.log", text name(qacard31d) replace
di "QA_CARD_BEGIN"
capture noisily unicefdata, info(PT_CHLD_1-14_PS-PSY-V_CGVR)
di "QA_CARD_END"
capture log close qacard31d
set linesize 255
mata: _qa_link_scan(st_local("card31d") + ".log", "Fetch:", "d31", 1)
mata: _qa_card_scan(st_local("card31d") + ".log", 60, "e31", "", "")
if (`d31n' <= 0)    _qa_fail "TEST 31d: the narrow card render captured nothing"
if (`d31cont' != 0) _qa_fail "TEST 31d: `d31cont' card line(s) broke with Stata's own continuation marker - the Fetch line is not paragraph-wrapped"
if (`d31want' <= 0) _qa_fail "TEST 31d: no Fetch line in the narrow render"
if (`e31max' > 60)  _qa_fail "TEST 31d: linesize 60: widest rendered line is `e31max' chars"
if (`e31gut' != 0)  _qa_fail "TEST 31d: linesize 60: `e31gut' line(s) off the one gutter (the wrapped Fetch must land at column 15)"
di as text "  card + flat + byflow search: 0 clickable actions carry countries(); Fetch wraps on the gutter"

* ----------------------------------------------------------------------------
* TEST 32: describe saving() writes YAML *or* JSON, chosen by the EXTENSION
*          and overridable with format().  Before this, every extension got
*          YAML: a ".json" file was byte-identical to its ".yaml" sibling and
*          failed to parse as JSON (pass-3 card-export contract).
* ----------------------------------------------------------------------------
di as result _newline "TEST 32: card export - YAML and JSON, format from the extension"

tempfile jy jj jo
capture erase "`jy'.yaml"
capture erase "`jj'.json"
capture erase "`jo'.txt"

capture noisily unicefdata describe, indicator(CME_MRY0T4) saving("`jy'.yaml") replace
if (_rc != 0) _qa_fail "TEST 32: yaml export returned rc=`=_rc'"
local _fmt_y "`r(saving_format)'"

capture noisily unicefdata describe, indicator(CME_MRY0T4) saving("`jj'.json") replace
if (_rc != 0) _qa_fail "TEST 32: json export returned rc=`=_rc'"
local _fmt_j "`r(saving_format)'"

capture noisily unicefdata describe, indicator(CME_MRY0T4) saving("`jo'.txt") format(json) replace
if (_rc != 0) _qa_fail "TEST 32: format(json) override returned rc=`=_rc'"
local _fmt_o "`r(saving_format)'"

if ("`_fmt_y'" != "yaml") _qa_fail "TEST 32: saving(.yaml) reported format '`_fmt_y''"
if ("`_fmt_j'" != "json") _qa_fail "TEST 32: saving(.json) reported format '`_fmt_j''"
if ("`_fmt_o'" != "json") _qa_fail "TEST 32: format(json) on a .txt path reported '`_fmt_o''"

* an unrecognised format() is an error, never a silent fall back to YAML
capture unicefdata describe, indicator(CME_MRY0T4) saving("`jo'.bad") format(xml) replace
if (_rc != 198) _qa_fail "TEST 32: format(xml) exited `=_rc', expected 198"

* the regression itself: the two files must NOT be the same bytes
mata: st_local("_jsame", strofreal(_qa_same_bytes(st_local("jy") + ".yaml", st_local("jj") + ".json")))
if ("`_jsame'" == "1") _qa_fail "TEST 32: the .json export is byte-identical to the .yaml one (still YAML)"

* the JSON is structurally sound and carries the card's values
mata: _qa_json_scan(st_local("jj") + ".json", "j32")
if (`j32n' <= 0)     _qa_fail "TEST 32: the json export is unreadable or empty"
if (`j32bad' != 0)   _qa_fail "TEST 32: `j32bad' structural fault(s) in the json export (depth/comma/document braces)"
if (`j32ctype' != 1) _qa_fail "TEST 32: json _metadata.content_type is not indicator_card"
if (`j32sdg' != 1)   _qa_fail "TEST 32: json classification.sdg_target is not 3.2.1"
if (`j32flag' != 1)  _qa_fail "TEST 32: json classification.is_sdg is not the bare literal true"
if (`j32para' != 1)  _qa_fail "TEST 32: json long-form paragraphs lost their \n\n breaks"

* the format() override writes the same document as the .json extension did
mata: st_local("_osame", strofreal(_qa_same_bytes(st_local("jj") + ".json", st_local("jo") + ".txt")))
if ("`_osame'" != "1") _qa_fail "TEST 32: format(json) produced a different document than saving(.json)"

* the no-RDM branch exports JSON too (saving() is branch-independent)
tempfile jnr
capture erase "`jnr'.json"
capture noisily unicefdata describe, indicator(COD_DENGUE) saving("`jnr'.json") replace
if (_rc != 0) _qa_fail "TEST 32: no-RDM json export returned rc=`=_rc'"
mata: _qa_json_scan(st_local("jnr") + ".json", "n32")
if (`n32n' <= 0)   _qa_fail "TEST 32: the no-RDM json export is unreadable or empty"
if (`n32bad' != 0) _qa_fail "TEST 32: `n32bad' structural fault(s) in the no-RDM json export"
di as text "  yaml/json chosen by extension, format() overrides, json well formed on both branches"

* ----------------------------------------------------------------------------
* TEST 33: a SUPPLIED sdg() that normalises to nothing matches ZERO rows.
*          sdg(.) used to normalise to an empty needle, fall through the
*          filter and return the WHOLE store - the same class of bug as an
*          unknown flags() name silently dropping its filter.
* ----------------------------------------------------------------------------
di as result _newline "TEST 33: sdg(.) matches nothing (a filter is never silently dropped)"

quietly _unicef_card_search, limit(0)
local _n_all = r(n)
if (`_n_all' <= 0) _qa_fail "TEST 33: the unfiltered search returned `_n_all' rows"

foreach _s in "." ".." "..." {
    quietly _unicef_card_search, sdg("`_s'") limit(0)
    if (r(n) != 0) _qa_fail "TEST 33: sdg(`_s') matched `=r(n)' rows, expected 0"
}

* a real prefix still works, and still stops on a target boundary
quietly _unicef_card_search, sdg(3.2) limit(0)
local _n32 = r(n)
if (`_n32' != 2) _qa_fail "TEST 33: sdg(3.2) matched `_n32' rows, expected 2"
if (`_n32' >= `_n_all') _qa_fail "TEST 33: sdg(3.2) did not narrow the store"

* AND-composition is not poisoned: sdg(.) with another filter is still empty
quietly _unicef_card_search, sdg(.) flags(sdg) limit(0)
if (r(n) != 0) _qa_fail "TEST 33: sdg(.) flags(sdg) matched `=r(n)' rows, expected 0"

* trailing dots on a REAL prefix are still stripped, not treated as empty
quietly _unicef_card_search, sdg("3.2.") limit(0)
if (r(n) != `_n32') _qa_fail "TEST 33: sdg(3.2.) matched `=r(n)' rows, expected `_n32'"
di as text "  sdg(.) -> 0 rows; sdg(3.2) -> `_n32'; trailing dots still stripped"

* ============================================================================
* Helpers for TESTs 37-41
* ============================================================================
capture mata: mata drop _qa_line_counts()
capture mata: mata drop _qa_pipe_items()
capture mata: mata drop _qa_keyparity()
mata:

// Count lines of <fname> whose TRIMMED text equals <exact> (caller local
// <pfx>eq) and whose trimmed text contains <needle> (caller local <pfx>has).
// -1 in both when the file cannot be read.
void _qa_line_counts(string scalar fname, string scalar exact,
                     string scalar needle, string scalar pfx)
{
    real scalar   fh, n, neq, nhas
    string scalar line, t

    fh = _fopen(fname, "r")
    if (fh < 0) {
        st_local(pfx + "eq",  "-1")
        st_local(pfx + "has", "-1")
        return
    }
    neq = nhas = 0
    while ((line = fget(fh)) != J(0, 0, "")) {
        n = strlen(line)
        if (n > 0 & substr(line, n, 1) == char(13)) line = substr(line, 1, n - 1)
        t = strtrim(line)
        if (exact  != "" & t == exact)              neq++
        if (needle != "" & strpos(t, needle) > 0)   nhas++
    }
    fclose(fh)
    st_local(pfx + "eq",  strofreal(neq))
    st_local(pfx + "has", strofreal(nhas))
}

// Split a "|"-joined scalar; sets <pfx>n (item count), <pfx>first (item 1) and
// <pfx>spc (1 when at least one item contains a space)
void _qa_pipe_items(string scalar s, string scalar pfx)
{
    string scalar rest, item, first
    real scalar   p, n, spc

    rest  = s
    n     = 0
    spc   = 0
    first = ""
    while (1) {
        p = strpos(rest, "|")
        if (p > 0) {
            item = strtrim(substr(rest, 1, p - 1))
            rest = substr(rest, p + 1, .)
        }
        else {
            item = strtrim(rest)
            rest = ""
        }
        if (item != "") {
            n++
            if (n == 1)               first = item
            if (strpos(item, " ") > 0) spc = 1
        }
        if (p == 0) break
    }
    st_local(pfx + "n",     strofreal(n))
    st_local(pfx + "first", first)
    st_local(pfx + "spc",   strofreal(spc))
}

// FULL-STORE key parity: compare the codes a search returned against every
// key the registry YAML carries, as WRITTEN (case-sensitively).  Sets
// <pfx>keys (store keys), <pfx>miss (store keys the search never returned),
// <pfx>extra (returned codes the store does not carry at all) and, the
// assertion this exists for, <pfx>case (returned codes that match a stored key
// only after upper-casing - the divergence from Python/R, whose result sets
// carry the key exactly as stored, e.g. TRGT_2030_PV_CHLD_AllPOP_NATPOVL).
void _qa_keyparity(string scalar fname, string scalar codes, string scalar pfx)
{
    transmorphic     exact, upmap, got
    real scalar      fh, L, nkeys, nmiss, nextra, ncase, i
    string scalar    line, trimmed, key, inmap
    string rowvector cd, keys

    st_local(pfx + "keys",  "0")
    st_local(pfx + "miss",  "-1")
    st_local(pfx + "extra", "-1")
    st_local(pfx + "case",  "-1")

    fh = _fopen(fname, "r")
    if (fh < 0) return

    exact = asarray_create("string", 1)
    upmap = asarray_create("string", 1)
    keys  = J(1, 0, "")
    inmap = "0"
    while ((line = fget(fh)) != J(0, 0, "")) {
        L = strlen(line)
        if (L > 0 & substr(line, L, 1) == char(13)) line = substr(line, 1, L - 1)
        if (line == "") continue
        if (substr(line, 1, 1) != " ") {
            inmap = (strtrim(line) == "indicators:" ? "1" : "0")
            continue
        }
        if (inmap != "1") continue
        if (substr(line, 1, 2) != "  " | substr(line, 3, 1) == " ") continue
        trimmed = strtrim(line)
        L       = strlen(trimmed)
        if (L < 2 | substr(trimmed, L, 1) != ":") continue
        key = substr(trimmed, 1, L - 1)
        asarray(exact, key, 1)
        asarray(upmap, strupper(key), key)
        keys = (keys, key)
    }
    fclose(fh)

    nkeys = cols(keys)
    cd    = tokens(codes)
    got   = asarray_create("string", 1)
    ncase = nextra = 0
    for (i = 1; i <= cols(cd); i++) {
        asarray(got, cd[i], 1)
        if (asarray_contains(exact, cd[i]))          continue
        if (asarray_contains(upmap, strupper(cd[i]))) ncase++
        else                                          nextra++
    }
    nmiss = 0
    for (i = 1; i <= nkeys; i++) {
        if (!asarray_contains(got, keys[i])) nmiss++
    }

    st_local(pfx + "keys",  strofreal(nkeys))
    st_local(pfx + "miss",  strofreal(nmiss))
    st_local(pfx + "extra", strofreal(nextra))
    st_local(pfx + "case",  strofreal(ncase))
}

end

* ----------------------------------------------------------------------------
* TEST 37: a codelist code containing SPACES survives the card and BOTH
*          writers.  HIV_AIDS.DATA_SOURCE ships "AIDS Indicator Survey
*          2003-04"; while dim<i>_codes was space-joined, the export split it
*          on whitespace and wrote FIVE codes where the store has one.
* ----------------------------------------------------------------------------
di as result _newline "TEST 37: multi-word codelist codes survive the export"

capture noisily _unicef_indicator_card, indicator(HVA_PREV_STIGMA)
if (_rc != 0) _qa_fail "TEST 37: card returned rc=`=_rc'"
else {
    local _nd37 = r(n_dims)
    local _ds37 ""
    forvalues i = 1/`_nd37' {
        if ("`r(dim`i')'" == "DATA_SOURCE") local _ds37 `i'
    }
    if ("`_ds37'" == "") _qa_fail "TEST 37: HVA_PREV_STIGMA lost its DATA_SOURCE dimension"
    else {
        mata: _qa_pipe_items(st_global("r(dim`_ds37'_codes)"), "_c37")
        if (`_c37n' != 89)   _qa_fail "TEST 37: DATA_SOURCE carries `_c37n' codes, expected 89 (shredded on spaces?)"
        if (`_c37spc' != 1)  _qa_fail "TEST 37: no DATA_SOURCE code contains a space - the multi-word codes were lost"
        if (`"`_c37first'"' != "AIDS Indicator Survey 2003-04") ///
            _qa_fail `"TEST 37: first DATA_SOURCE code = '`_c37first''"'
        if ("`r(dim`_ds37'_ncodes)'" != "89") _qa_fail "TEST 37: r(dim`_ds37'_ncodes) = '`r(dim`_ds37'_ncodes)''"
    }
}

tempfile mw37
local mwy "`mw37'.yaml"
local mwj "`mw37'.json"
capture erase "`mwy'"
capture erase "`mwj'"
capture noisily _unicef_card_export, indicator(HVA_PREV_STIGMA) saving("`mwy'") replace
if (_rc != 0) _qa_fail "TEST 37: yaml export returned rc=`=_rc'"
capture noisily _unicef_card_export, indicator(HVA_PREV_STIGMA) saving("`mwj'") replace
if (_rc != 0) _qa_fail "TEST 37: json export returned rc=`=_rc'"

* the whole code on ONE line, and none of its words on a line of its own.
* The needles carry double quotes, so they travel to Mata through a local and
* st_local() - never inside the mata: command line itself.
local _need37 `"- "AIDS Indicator Survey 2003-04""'
mata: _qa_line_counts(st_local("mwy"), st_local("_need37"), "", "_y37")
if (`_y37eq' != 1) _qa_fail "TEST 37: the yaml export carries the multi-word code `_y37eq' time(s), expected 1"
foreach _w in AIDS Indicator Survey 2003-04 {
    local _need37 `"- "`_w'""'
    mata: _qa_line_counts(st_local("mwy"), st_local("_need37"), "", "_w37")
    if (`_w37eq' != 0) _qa_fail "TEST 37: the yaml export split the code - '`_w'' is its own entry"
}
local _need37 `""AIDS Indicator Survey 2003-04","'
mata: _qa_line_counts(st_local("mwj"), st_local("_need37"), "", "_j37")
if (`_j37eq' != 1) _qa_fail "TEST 37: the json export carries the multi-word code `_j37eq' time(s), expected 1"
foreach _w in AIDS Indicator Survey {
    local _need37 `""`_w'","'
    mata: _qa_line_counts(st_local("mwj"), st_local("_need37"), "", "_v37")
    if (`_v37eq' != 0) _qa_fail "TEST 37: the json export split the code - '`_w'' is its own entry"
}
capture erase "`mwy'"
capture erase "`mwj'"
di as text "  DATA_SOURCE: 89 codes, spaces intact, one entry per code in YAML and JSON"

* ----------------------------------------------------------------------------
* TEST 38: the store is indexed CASE-INSENSITIVELY but every code comes back
*          exactly as stored.  Stata used to upper-case the canonical code, so
*          a search code set diverged from Python's and R's for any registry
*          key that is not all upper-case (TRGT_2030_PV_CHLD_AllPOP_NATPOVL).
*          The parity check runs over the WHOLE store, not a sample.
* ----------------------------------------------------------------------------
di as result _newline "TEST 38: codes come back exactly as stored (full-store parity)"

quietly _unicef_card_search, limit(0)
local _all38 "`r(codes)'"
local _n38 = r(n)
mata: _qa_keyparity("`srcdir'/_/_unicefdata_indicators.yaml", st_local("_all38"), "_p38")
if (`_p38keys' < 700) _qa_fail "TEST 38: only `_p38keys' registry keys scanned - the store scan is wrong"
if (`_n38' != `_p38keys') _qa_fail "TEST 38: search returned `_n38' rows for `_p38keys' store keys"
if (`_p38case' != 0)  _qa_fail "TEST 38: `_p38case' code(s) come back upper-cased instead of as stored"
if (`_p38extra' != 0) _qa_fail "TEST 38: `_p38extra' returned code(s) are not registry keys"
if (`_p38miss' != 0)  _qa_fail "TEST 38: `_p38miss' registry key(s) never came back from the search"

* the witness, resolved from any spelling and returned in the STORED spelling
local _mixed "TRGT_2030_PV_CHLD_AllPOP_NATPOVL"
foreach _probe in "TRGT_2030_PV_CHLD_AllPOP_NATPOVL" "trgt_2030_pv_chld_allpop_natpovl" "TRGT_2030_PV_CHLD_ALLPOP_NATPOVL" {
    capture quietly _unicef_indicator_card, indicator("`_probe'")
    if (_rc != 0)         _qa_fail "TEST 38: card on '`_probe'' returned rc=`=_rc'"
    else if (r(found) != 1) _qa_fail "TEST 38: card on '`_probe'' was not found"
    else if ("`r(code)'" != "`_mixed'") _qa_fail "TEST 38: card on '`_probe'' returned r(code) = '`r(code)''"
}
di as text "  `_p38keys' store keys, `_n38' search codes, 0 case divergences"

* ----------------------------------------------------------------------------
* TEST 39: a SUPPLIED filter that normalises to nothing matches ZERO rows -
*          the sdg(.) rule (TEST 33) applied UNIFORMLY to every filter, and to
*          the same effect in Python and R.  A filter is never silently
*          dropped: sector("   ") used to return every row with a non-empty
*          sector (552), Python and R returned all 738.
* ----------------------------------------------------------------------------
di as result _newline "TEST 39: whitespace-only filters match nothing (every filter)"

quietly _unicef_card_search, limit(1)
local _n_all39 = r(n)

quietly _unicef_card_search, sector("   ") limit(1)
if (r(n) != 0) _qa_fail "TEST 39: sector('   ') matched `=r(n)' rows, expected 0"
quietly _unicef_card_search, custodian("  ") limit(1)
if (r(n) != 0) _qa_fail "TEST 39: custodian('  ') matched `=r(n)' rows, expected 0"
quietly _unicef_card_search, tag(" ") limit(1)
if (r(n) != 0) _qa_fail "TEST 39: tag(' ') matched `=r(n)' rows, expected 0"
quietly _unicef_card_search, type("  ") limit(1)
if (r(n) != 0) _qa_fail "TEST 39: type('  ') matched `=r(n)' rows, expected 0"
quietly _unicef_card_search, flags("  ") limit(1)
if (r(n) != 0) _qa_fail "TEST 39: flags('  ') matched `=r(n)' rows, expected 0"
quietly _unicef_card_search, sdg("  ") limit(1)
if (r(n) != 0) _qa_fail "TEST 39: sdg('  ') matched `=r(n)' rows, expected 0"
quietly _unicef_card_search, dataflow("  ") limit(1)
if (r(n) != 0) _qa_fail "TEST 39: dataflow('  ') matched `=r(n)' rows, expected 0"

* AND-composition is not poisoned by one empty-normalising filter
quietly _unicef_card_search, sector("   ") flags(sdg) limit(1)
if (r(n) != 0) _qa_fail "TEST 39: sector('   ') flags(sdg) matched `=r(n)' rows, expected 0"

* and a real value still filters
quietly _unicef_card_search, sector("child mortality") limit(1)
local _nsec39 = r(n)
if (`_nsec39' <= 0)          _qa_fail "TEST 39: sector(child mortality) matched nothing"
if (`_nsec39' >= `_n_all39') _qa_fail "TEST 39: sector(child mortality) did not narrow the store"
di as text "  every whitespace-only filter -> 0 rows; sector(child mortality) -> `_nsec39'"

* ----------------------------------------------------------------------------
* TEST 40: exporting an UNKNOWN code is an error in all three languages - a
*          found:false document is not a card.  Stata exits 111 and writes
*          nothing (Python raises KeyError, R stops()).
* ----------------------------------------------------------------------------
di as result _newline "TEST 40: exporting an unknown code errors and writes no file"

tempfile un40
local unf "`un40'.yaml"
capture erase "`unf'"
capture _unicef_card_export, indicator(NOT_A_REAL_CODE) saving("`unf'") replace
if (_rc != 111) _qa_fail "TEST 40: unknown-code export exited `=_rc', expected 111"
capture confirm file "`unf'"
if (_rc == 0) _qa_fail "TEST 40: the unknown-code export wrote a file"

local unj "`un40'.json"
capture erase "`unj'"
capture _unicef_card_export, indicator(NOT_A_REAL_CODE) saving("`unj'") replace
if (_rc != 111) _qa_fail "TEST 40: unknown-code json export exited `=_rc', expected 111"
capture confirm file "`unj'"
if (_rc == 0) _qa_fail "TEST 40: the unknown-code json export wrote a file"

* the no-RDM branch is NOT an unknown code: it still exports
tempfile ok40
capture noisily _unicef_card_export, indicator(COD_DENGUE) saving("`ok40'.yaml") replace
if (_rc != 0) _qa_fail "TEST 40: the no-RDM export returned rc=`=_rc' (it must still write)"
capture confirm file "`ok40'.yaml"
if (_rc != 0) _qa_fail "TEST 40: the no-RDM export wrote no file"
di as text "  unknown code -> rc 111, no file; no-RDM code -> still exported"

* ----------------------------------------------------------------------------
* TEST 41: the verbose URN row never breaks the card.  A URN is one ~84-char
*          unbreakable token, so at linesize 79 it used to run past the rule
*          and the terminal re-broke it at column 1 - the one line off the
*          gutter.  It is now split by the renderer at the gutter width.
* ----------------------------------------------------------------------------
di as result _newline "TEST 41: the verbose URN stays inside the card at linesize 79"
tempfile card41
set linesize 79
capture log close qacard41
quietly log using "`card41'.log", text name(qacard41) replace
di "QA_CARD_BEGIN"
capture noisily unicefdata, info(CME_MRY0T4) verbose
di "QA_CARD_END"
capture log close qacard41
set linesize 255
mata: _qa_card_scan(st_local("card41") + ".log", 79, "c41", "", "")
if (`c41n' <= 0)   _qa_fail "TEST 41: verbose render at linesize 79 captured nothing"
if (`c41urn' != 1) _qa_fail "TEST 41: `c41urn' URN row(s) at linesize 79, expected exactly 1"
if (`c41max' > 79) _qa_fail "TEST 41: widest rendered line is `c41max' chars at linesize 79 (the URN overran)"
if (`c41gut' != 0) _qa_fail "TEST 41: `c41gut' line(s) off the one gutter at linesize 79"
if (`c41bad' != 0) _qa_fail "TEST 41: `c41bad' rule(s) do NOT span linesize 79"
di as text "  URN wrapped onto the gutter: widest line `c41max' of 79"

* ----------------------------------------------------------------------------
* TEST 42: related_names stays positionally aligned with related
*          (regression: SP_VAC_VAR's RDM name contains two "; " - unsanitized,
*           every describe row after it showed the PREVIOUS code's name)
* ----------------------------------------------------------------------------
di as result _newline "TEST 42: related-names alignment survives a ';'-bearing name"
capture noisily unicefdata describe, indicator(CME_MRY0T4)
if (_rc != 0) _qa_fail "TEST 42: describe returned rc=`=_rc'"
else {
    local _rel42 "`r(related)'"
    local _names42 `"`r(related_names)'"'
    local _nc42 : word count `_rel42'
    * NOTE mata tokens(s, pchars) returns the parse chars as tokens too -
    * ustrsplit() is the splitter that counts ENTRIES (learned in this test's
    * own first run: 26 names counted as 51).
    mata: st_local("_nn42", strofreal(cols(ustrsplit(st_local("_names42"), "; "))))
    if (`_nc42' != `_nn42')  _qa_fail "TEST 42: `_nc42' related codes but `_nn42' names (delimiter drift)"
    * CME_MRY0T4's related list ends with CME_MRM0 - the LAST name must be its
    * own, not the previous code's (the exact symptom of the zipper shift)
    mata: st_local("_last42", ustrsplit(st_local("_names42"), "; ")[cols(ustrsplit(st_local("_names42"), "; "))])
    local _lastcode42 : word `_nc42' of `_rel42'
    if ("`_lastcode42'" != "CME_MRM0")                   _qa_fail "TEST 42: last related code is `_lastcode42' (fixture drift - update this test)"
    if (strtrim("`_last42'") != "Neonatal mortality rate") _qa_fail "TEST 42: last related name is '`_last42'' (expected Neonatal mortality rate)"
    di as text "  `_nc42' codes / `_nn42' names aligned; CME_MRM0 -> `_last42'"
}

* ----------------------------------------------------------------------------
* TEST 43: option-form describe(CODE) sugar routes to the describe subcommand
* ----------------------------------------------------------------------------
di as result _newline "TEST 43: unicefdata, describe(CME_TMY1T4) works as sugar"
capture unicefdata, describe(CME_TMY1T4)
if (_rc != 0)                    _qa_fail "TEST 43: describe(CODE) returned rc=`=_rc'"
else {
    if ("`r(rdm_id)'" != "505")  _qa_fail "TEST 43: r(rdm_id) = '`r(rdm_id)'' (expected 505)"
}
* options the sugar cannot honor are refused, not silently dropped (a dropped
* saving() reads as an export that never happened)
capture unicefdata, describe(CME_TMY1T4) saving(should_not_exist.yaml)
if (_rc != 198)                  _qa_fail "TEST 43: describe(CODE) saving() rc=`=_rc' (expected 198 refusal)"
capture confirm file "should_not_exist.yaml"
if (_rc == 0) {
    _qa_fail "TEST 43: refused saving() still wrote a file"
    capture erase "should_not_exist.yaml"
}

* ----------------------------------------------------------------------------
* TEST 44: search sorts its hits by code, THEN applies limit() (#345)
*
* The hits were kept in registry order as they were met, so limit() showed
* the first records of the file, not the first codes: custodian(UNAIDS)
* limit(5) skipped HVA_EPI_DTH_ANN and HVA_EPI_INF_ANN, which come late in the
* file, while Python and R show them. The spec sorts search by code. The five
* codes below are what Python's search_indicators(custodian="UNAIDS",
* limit=5) and R's head(unicefSearch(custodian = "UNAIDS"), 5) return on the
* shipped metadata (6 Dec 2026); the same five are asserted in
* python/tests/test_indicator_card.py and r/tests/testthat/test-indicator-card.R.
* ----------------------------------------------------------------------------
di as result _newline "TEST 44: search sorts by code, then limit() caps"

local _t44fail = 0
quietly unicefdata search, custodian(UNAIDS) limit(0)
local _all44 "`r(codes)'"
local _n44 = r(n)
mata: _t44 = tokens(st_local("_all44"))
mata: st_local("_sorted44", strofreal(cols(_t44) > 1 ? (_t44 == sort(_t44', 1)') : 1))
mata: mata drop _t44
if (`_n44' < 6) _qa_fail "TEST 44: custodian(UNAIDS) found only `_n44' hits - cannot test limit(5)"
if (`_sorted44' != 1) _qa_fail "TEST 44: limit(0) codes are not in code order: `_all44'"
if (`_n44' < 6 | `_sorted44' != 1) local _t44fail = 1

quietly unicefdata search, custodian(UNAIDS) limit(5)
local _five44 "`r(codes)'"
if (r(n) != `_n44') _qa_fail "TEST 44: limit(5) changed r(n) from `_n44' to `=r(n)'"
if (r(n_shown) != 5) _qa_fail "TEST 44: limit(5) showed `=r(n_shown)' hits"
local _head44 ""
forvalues _i = 1/5 {
    local _w : word `_i' of `_all44'
    local _head44 "`_head44' `_w'"
}
local _head44 = strtrim("`_head44'")
if ("`_five44'" != "`_head44'") {
    _qa_fail "TEST 44: limit(5) is not the first five of limit(0)" "got: `_five44' | first five: `_head44'"
    local _t44fail = 1
}
local _want44 "HVA_EPI_DTH_ANN HVA_EPI_DTH_ANN_0-19 HVA_EPI_DTH_ANN_15-24 HVA_EPI_DTH_RT HVA_EPI_INF_ANN"
if ("`_five44'" != "`_want44'") {
    _qa_fail "TEST 44: custodian(UNAIDS) limit(5) differs from Python and R" "got: `_five44' | expected: `_want44'"
    local _t44fail = 1
}
if (`_t44fail' == 0) di as text "  `_n44' hits in code order; limit(5): `_five44'"

* ----------------------------------------------------------------------------
* Summary
* ----------------------------------------------------------------------------
di as result _newline "=== SUMMARY ==="
local n_fail = ${QA_NFAIL}
if (`n_fail' == 0) di as result "ALL RDM CARD TESTS PASSED"
if (`n_fail' != 0) di as error "`n_fail' RDM CARD TEST FAILURE(S)"

* Machine-readable verdict - see _qa_verdict.do for why the log is not a gate.
do "_qa_verdict.do" test_rdm_card `n_fail' 0
if (`n_fail' != 0) exit 9

