/*******************************************************************************
* verify_install.do - acceptance checks for the INSTALLED unicefdata package
*
* WHAT THIS IS
*   The QA suites (run_qa.py) test the REPO in a sandbox. This script tests
*   whatever `which unicefdata` resolves on THIS machine, exactly as a user
*   session sees it - run it after any install/upgrade to confirm the 2.6.0
*   metadata-integrity fixes are present and the info()/describe surfaces are
*   consistent with each other. It only READS; nothing is downloaded or
*   written unless you flip the sync(rdm) toggle below.
*
* USAGE
*   . do verify_install.do                    (from any directory)
*   Batch:  "...\StataMP-64.exe" /e do verify_install.do
*   Verdict: the last lines print "ALL INSTALL CHECKS PASSED" or the count of
*   failures; every check also prints its own ok/FAIL line.
*
* WHAT EACH SECTION PROVES
*   V1  the package + RDM-enriched registry are actually installed (the f/F
*       manifest fix: stores ride `net install`; heal leaves a healthy tree)
*   V2  info() forwards the FULL card r() (machine-readable contract)
*   V3  info() and describe return THE SAME values for the same code (the
*       consistency claim itself - no vintage constants involved)
*   V4  describe's related table stays positionally aligned even though an
*       RDM name contains "; " (the SP_VAC_VAR zipper fix)
*   V5  unicefdata, describe(CODE) works as sugar for the subcommand
*   V6  the three-way contract: full-RDM, thin-RDM, reference-only, unknown
*   V7  the sync dispatcher: bad target refused, word "sync" inside an
*       option value is NOT hijacked, path() through the sugar is refused
*   V8  the describe footer names remedies that exist (sync(rdm), online)
*   V9  [opt-in] sync(rdm) refreshes the five RDM stores (WRITES to PLUS)
*
* Vintage pins (CME_MRY0T4=138, CME_TMY1T4=505, CME_MRY20T24=763,
* SP_HMIS_NB=582) are RDM ids as of vintage 2026-08-19; if RDM renumbers,
* update the pins - a pin failure alone means fixture drift, not a broken fix.
*******************************************************************************/

clear all
version 14

* -------- toggle: section V9 writes to your installed PLUS/_/ tree ----------
local run_sync_rdm 0

* -------- tiny self-contained harness ---------------------------------------
global VNFAIL = 0
* NOTE the juxtaposition in di: `0' arrives WITH the caller's quotes, so
* embedding it inside another quoted string ("  ok: `0'") splices the quote
* characters into the command line and di chokes on the first bare word
* ("registry not found", r(111) - measured on this script's own first run).
capture program drop _vfail
program define _vfail
    di as error "  FAIL: " `0'
    global VNFAIL = ${VNFAIL} + 1
end
capture program drop _vok
program define _vok
    di as text "  ok: " `0'
end

di as result _newline "=== unicefdata install verification ==="
which unicefdata

* ============================================================================
* V1: the RDM-enriched registry is installed where the package reads it
* ============================================================================
di as result _newline "V1: installed registry carries the RDM enrichment"
local _plus : sysdir PLUS
capture confirm file "`_plus'_/_unicefdata_indicators.yaml"
if (_rc != 0) _vfail "V1: no _unicefdata_indicators.yaml under `_plus'_/ (manifest regression? run: net install unicefdata, ... replace)"
else {
    local _rdmhdr 0
    local _hn 0
    tempname _fh
    capture file open `_fh' using "`_plus'_/_unicefdata_indicators.yaml", read text
    if (_rc == 0) {
        file read `_fh' _line
        while (r(eof) == 0 & `_hn' < 40 & `_rdmhdr' == 0) {
            if (strpos(`"`macval(_line)'"', "rdm_synced_at:") > 0) local _rdmhdr 1
            local _hn = `_hn' + 1
            file read `_fh' _line
        }
        file close `_fh'
    }
    if (`_rdmhdr' == 1) _vok "registry present with rdm_synced_at header"
    else _vfail "V1: registry has no rdm_synced_at header (pre-RDM vintage - run: unicefdata, sync(rdm))"
}

* ============================================================================
* V2: info() forwards the full card r() set
* ============================================================================
di as result _newline "V2: info() returns the full machine-readable card"
local _pre2 = ${VNFAIL}
capture quietly unicefdata, info(CME_MRY0T4)
if (_rc != 0) _vfail "V2: info(CME_MRY0T4) returned rc=`=_rc'"
else {
    if ("`r(rdm_id)'" != "138")      _vfail "V2: r(rdm_id)='`r(rdm_id)'' (expected 138; vintage pin)"
    if ("`r(sdg_target)'" != "3.2.1") _vfail "V2: r(sdg_target)='`r(sdg_target)'' (expected 3.2.1)"
    if ("`r(sector)'" == "")          _vfail "V2: r(sector) empty - card r() not forwarded (pre-2.6.0 install?)"
    if ("`r(citation)'" == "")        _vfail "V2: r(citation) empty"
    local _lim `"`r(limitations)'"'
    local _ll : length local _lim
    if (`_ll' < 200)                  _vfail "V2: r(limitations) is `_ll' chars (expected long-form text)"
    if (${VNFAIL} == `_pre2') _vok "rdm_id/sdg_target/sector/citation/limitations all populated"
}

* ============================================================================
* V3: info() and describe agree - value-for-value, same code
* ============================================================================
di as result _newline "V3: info() == describe for the same indicator"
local _pre3 = ${VNFAIL}
capture quietly unicefdata describe, indicator(CME_MRY0T4)
if (_rc != 0) _vfail "V3: describe returned rc=`=_rc'"
else {
    local _d_id   "`r(rdm_id)'"
    local _d_sec  `"`r(sector)'"'
    local _d_cit  `"`r(citation)'"'
    local _d_def  `"`r(definition)'"'
    capture quietly unicefdata, info(CME_MRY0T4)
    if (_rc != 0) _vfail "V3: info returned rc=`=_rc'"
    else {
        if ("`r(rdm_id)'"    != "`_d_id'")   _vfail "V3: rdm_id differs (info '`r(rdm_id)'' vs describe '`_d_id'')"
        if (`"`r(sector)'"'   != `"`_d_sec'"')  _vfail "V3: sector differs between info and describe"
        if (`"`r(citation)'"' != `"`_d_cit'"')  _vfail "V3: citation differs between info and describe"
        if (`"`r(definition)'"' != `"`_d_def'"') _vfail "V3: definition differs between info and describe"
        if (${VNFAIL} == `_pre3') _vok "rdm_id/sector/citation/definition identical across both surfaces"
    }
}

* ============================================================================
* V4: related-names alignment survives a ";"-bearing RDM name (zipper fix)
* ============================================================================
di as result _newline "V4: related table aligned (SP_VAC_VAR zipper)"
capture quietly unicefdata describe, indicator(CME_MRY0T4)
if (_rc != 0) _vfail "V4: describe returned rc=`=_rc'"
else {
    local _rel "`r(related)'"
    local _names `"`r(related_names)'"'
    local _nc : word count `_rel'
    mata: st_local("_nn", strofreal(cols(ustrsplit(st_local("_names"), "; "))))
    if (`_nc' != `_nn') _vfail "V4: `_nc' related codes but `_nn' names - the zipper shift is BACK (or pre-fix install)"
    else {
        local _lastcode : word `_nc' of `_rel'
        mata: st_local("_lastname", ustrsplit(st_local("_names"), "; ")[cols(ustrsplit(st_local("_names"), "; "))])
        if ("`_lastcode'" == "CME_MRM0" & strtrim(`"`_lastname'"') != "Neonatal mortality rate") ///
            _vfail "V4: last pair `_lastcode' -> '`_lastname'' (expected Neonatal mortality rate)"
        else _vok "`_nc' codes / `_nn' names; `_lastcode' -> `_lastname'"
    }
}

* ============================================================================
* V5: option-form describe(CODE) sugar
* ============================================================================
di as result _newline "V5: unicefdata, describe(CODE) routes to the subcommand"
capture quietly unicefdata, describe(CME_TMY1T4)
if (_rc != 0) _vfail "V5: describe(CODE) rc=`=_rc' (pre-2.6.0 install rejects the option form)"
else {
    local _s_id "`r(rdm_id)'"
    capture quietly unicefdata describe, indicator(CME_TMY1T4)
    if ("`_s_id'" != "`r(rdm_id)'" | "`_s_id'" != "505") ///
         _vfail "V5: sugar rdm_id '`_s_id'' vs subcommand '`r(rdm_id)'' (expected 505; vintage pin)"
    else _vok "sugar and subcommand agree (rdm_id `_s_id')"
    capture quietly unicefdata, describe(CME_TMY1T4) saving(should_not_exist.yaml)
    if (_rc != 198) _vfail "V5: describe(CODE) saving() rc=`=_rc' (expected 198 - unsupported options must refuse, not silently drop)"
    else            _vok "unsupported options through the sugar are refused (198)"
}

* ============================================================================
* V6: the three-way resolvability contract
* ============================================================================
di as result _newline "V6: full-RDM / thin-RDM / reference-only / unknown"
capture quietly unicefdata, info(CME_MRY20T24)
if (_rc != 0)                       _vfail "V6a: thin-RDM info rc=`=_rc'"
else if ("`r(rdm_id)'" != "763")    _vfail "V6a: thin-RDM r(rdm_id)='`r(rdm_id)'' (expected 763; vintage pin)"
else                                _vok "thin-RDM (CME_MRY20T24) resolves, rdm_id 763"

capture quietly unicefdata describe, indicator(SP_HMIS_NB)
if (_rc != 0)                       _vfail "V6b: reference-only describe rc=`=_rc'"
else if ("`r(rdm_id)'" != "582")    _vfail "V6b: reference-only r(rdm_id)='`r(rdm_id)'' (expected 582; vintage pin)"
else                                _vok "reference-only (SP_HMIS_NB) resolves via describe, rdm_id 582"

capture quietly unicefdata, info(SP_HMIS_NB)
if (_rc != 0)                       _vfail "V6c: reference-only info rc=`=_rc' (info must not dead-end on it)"
else                                _vok "reference-only renders through info() too"

capture quietly unicefdata describe, indicator(ZZ_NOT_A_CODE)
if (_rc != 111)                     _vfail "V6d: unknown code rc=`=_rc' (expected 111)"
else                                _vok "unknown code errors 111"

* ============================================================================
* V7: sync dispatcher edges
* ============================================================================
di as result _newline "V7: sync dispatcher word-boundary + validation"
capture quietly unicefdata, sync(bogus)
if (_rc != 198)                     _vfail "V7a: sync(bogus) rc=`=_rc' (expected 198)"
else                                _vok "sync(bogus) refused with 198"

capture quietly unicefdata, search(data sync status) limit(2)
if (_rc != 0)                       _vfail "V7b: search with ' sync ' in the text rc=`=_rc' (hijacked?)"
else                                _vok "' sync ' inside a search value stays a search"

capture quietly unicefdata, sync() path(x)
if (_rc != 198)                     _vfail "V7c: sync() path(x) rc=`=_rc' (expected 198 refusal, not a silent sync/bulk download)"
else                                _vok "sync() recognized; path() through the sugar refused"

* ============================================================================
* V8: the describe footer names remedies that exist
* ============================================================================
di as result _newline "V8: footer tip for missing long-form details"
tempfile _tiplog
capture log close _vtip
quietly log using "`_tiplog'.log", text name(_vtip) replace
capture noisily unicefdata describe, indicator(CME_MRY20T24)
capture log close _vtip
local _tip_ok 0
local _tip_old 0
tempname _tf
capture file open `_tf' using "`_tiplog'.log", read text
if (_rc == 0) {
    file read `_tf' _tl
    while (r(eof) == 0) {
        if (strpos(`"`macval(_tl)'"', "sync(rdm)") > 0)                local _tip_ok 1
        if (strpos(`"`macval(_tl)'"', "run unicefdata_sync or retry") > 0) local _tip_old 1
        file read `_tf' _tl
    }
    file close `_tf'
}
if (`_tip_old' == 1)      _vfail "V8: footer still recommends unicefdata_sync (cannot fetch RDM details; pre-fix install)"
else if (`_tip_ok' == 1)  _vok "footer points at sync(rdm) / online retry"
else                      _vok "no missing-details footer printed (details file covers this code here)"

* ============================================================================
* V9 [opt-in, WRITES to PLUS]: sync(rdm) refreshes the five RDM stores
* ============================================================================
if (`run_sync_rdm' == 1) {
    di as result _newline "V9: sync(rdm) (writes to `_plus'_/)"
    capture noisily unicefdata, sync(rdm)
    if (_rc != 0) _vfail "V9: sync(rdm) rc=`=_rc'"
    else          _vok "sync(rdm) completed"
}
else di as text _newline "V9: skipped (set run_sync_rdm=1 at the top to test sync(rdm) - it writes to PLUS)"

* ============================================================================
* V10: canonical disaggregation grammar parses (2.6.0 G1/G2)
* ============================================================================
di as result _newline "V10: education_level()/disability() options and aliases"
capture unicefdata, indicator(CME_MRY0T4) education_level(_T) disability(_T) fromfile(__vi_no_such_file__.csv) clear
if (_rc == 198) _vfail "V10: education_level()/disability() rejected as syntax (pre-grammar install)"
else            _vok "education_level()/disability() parse (rc=`=_rc' from the missing fixture, as expected)"
capture unicefdata, indicator(CME_MRY0T4) wealth(Q1) wealth_quintile(Q2) fromfile(__vi_no_such_file__.csv) clear
if (_rc != 198) _vfail "V10: conflicting wealth()/wealth_quintile() rc=`=_rc' (expected 198)"
else            _vok "conflicting alias spellings refused (198)"

* ============================================================================
* Verdict
* ============================================================================
di as result _newline "=== VERDICT ==="
if (${VNFAIL} == 0) di as result "ALL INSTALL CHECKS PASSED"
else                di as error  "${VNFAIL} check(s) FAILED - see FAIL lines above"
