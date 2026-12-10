/*******************************************************************************
* test_pass3d.do - pass 3d: resolvability, raw RDM download, dataflow() search
*
* Exercises (internal/RDM_INTEGRATION_ROADMAP.md, "Pass 3d"):
*   1. info() NEVER dead-ends - the locked three-way contract
*        in the registry, no RDM record      -> the SDMX card + a plain note
*        in RDM only (no SDMX data)          -> the RDM card + a plain note
*        in neither                          -> error 111, as before
*      SP_QLTY_MNHC / SP_POLIO_TRANS are the shipped bug: describe rendered
*      them as clickable related indicators and clicking gave r(111).
*   2. the reference-only store resolves EVERY related code the registry names
*   3. unicefdata rdmrecord - raw RDM record download (export path A):
*        the Mata JSON->YAML converter offline (single-line scalars, and the
*        output parses back through the package's own YAML reader), then a
*        network-guarded live download of both encodings
*   4. dataflow() search filter, AND-composing with the rest
*   5. sdg() at all three digit levels plus a lettered target
*   6. the flows listing counts every indicator of the metadata (TEST 11, #344)
*
* Offline except TEST 8-9, which are skipped when the network is unavailable.
* RUN THIS AGAINST A SANDBOX COPY of stata/ (never the repo tree directly) so a
* package auto-sync can never rewrite the shipped metadata.
*
* Run from stata/qa in batch mode:
*   "D:\Program Files\Stata17\StataMP-64.exe" /e do test_pass3d.do
* Stata batch always exits 0 - scrape the log for "r(" error codes; the
* sentinel line "ALL PASS-3D TESTS PASSED" marks success.
*
* STYLE RULE: never write an assertion as a ONE-LINE braced if - Stata skips
* it silently.  Use the _qa_fail helper (one statement, no braces) or put the
* braces on their own lines.  Same rule inside "mata:" blocks in a do-file.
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

*******************************************************************************
* Mata helpers for this test
*******************************************************************************

capture mata: mata drop _pass3d_related_codes()
capture mata: mata drop _pass3d_scan_yaml()
capture mata: mata drop _pass3d_flows_oracle()

mata:

// TEST 11's ground truth, read from the indicators metadata by INDENTATION
// alone: an indicator is a key at exactly two spaces, its fields are at four,
// its dataflows are the inline value or the "    - X" items under dataflows:.
// Publishes, over the indicators kept by the tier filter (tier1only = 1 keeps
// tier 1, 0 keeps all): or_n (indicators with dataflows), or_ndf (distinct
// FIRST dataflows), or_assign (dataflow memberships), or_ndfall (distinct
// dataflows over all memberships).
void _pass3d_flows_oracle(string scalar fname, real scalar tier1only)
{
    real scalar      fh, L, inmap, inlist, n, assign, i, eof
    string scalar    line, trimmed, tier, val, firsts, alls
    string rowvector dfs, toks

    fh = _fopen(fname, "r")
    if (fh < 0)
    {
        st_local("or_n", "-1")
        return
    }
    inmap  = 0
    inlist = 0
    tier   = ""
    dfs    = J(1, 0, "")
    n      = 0
    assign = 0
    firsts = " "
    alls   = " "
    // the read loop appends one "<eof>" line, which closes the last record the
    // way a new key does
    eof = 0
    while (!eof)
    {
        if ((line = fget(fh)) == J(0, 0, ""))
        {
            line = "<eof>"
            eof  = 1
        }
        L = strlen(line)
        if (L > 0 & substr(line, L, 1) == char(13))
        {
            line = substr(line, 1, L - 1)
        }
        trimmed = strtrim(line)
        if (eof | (inmap & substr(line, 1, 1) != " " & trimmed != "") | (inmap & substr(line, 1, 2) == "  " & substr(line, 3, 1) != " "))
        {
            // close the pending record
            if (cols(dfs) > 0 & (!tier1only | tier == "1"))
            {
                n      = n + 1
                assign = assign + cols(dfs)
                if (!strpos(firsts, " " + dfs[1] + " "))
                {
                    firsts = firsts + dfs[1] + " "
                }
                for (i = 1; i <= cols(dfs); i++)
                {
                    if (!strpos(alls, " " + dfs[i] + " "))
                    {
                        alls = alls + dfs[i] + " "
                    }
                }
            }
            tier   = ""
            dfs    = J(1, 0, "")
            inlist = 0
            if (eof)
            {
                continue
            }
            if (substr(line, 1, 1) != " ")
            {
                inmap = (trimmed == "indicators:")
            }
            continue
        }
        if (!inmap & substr(line, 1, 1) != " " & trimmed == "indicators:")
        {
            inmap = 1
            continue
        }
        if (!inmap)
        {
            continue
        }
        if (inlist & substr(line, 1, 6) == "    - ")
        {
            dfs = dfs, strtrim(substr(line, 7, .))
            continue
        }
        inlist = 0
        if (substr(line, 1, 4) != "    " | substr(line, 5, 1) == " ")
        {
            continue
        }
        if (substr(trimmed, 1, 5) == "tier:")
        {
            tier = strtrim(substr(trimmed, 6, .))
        }
        else if (trimmed == "dataflows:")
        {
            inlist = 1
        }
        else if (substr(trimmed, 1, 10) == "dataflows:")
        {
            val  = strtrim(substr(trimmed, 11, .))
            val  = subinstr(subinstr(subinstr(val, "[", ""), "]", ""), ",", " ")
            toks = tokens(val)
            dfs  = toks
        }
    }
    fclose(fh)
    st_local("or_n",      strofreal(n))
    st_local("or_ndf",    strofreal(cols(tokens(firsts))))
    st_local("or_assign", strofreal(assign))
    st_local("or_ndfall", strofreal(cols(tokens(alls))))
}

// Collect every distinct code named by a related_indicators: line in the
// registry, and publish them as caller locals rel_1 ... rel_N + n_related_all
void _pass3d_related_codes(string scalar fname)
{
    real scalar      fh, L, i, n
    string scalar    line, trimmed, val
    string rowvector all, toks

    all = J(1, 0, "")
    fh  = _fopen(fname, "r")
    if (fh < 0)
    {
        st_local("n_related_all", "0")
        return
    }
    while ((line = fget(fh)) != J(0, 0, ""))
    {
        L = strlen(line)
        if (L > 0 & substr(line, L, 1) == char(13))
        {
            line = substr(line, 1, L - 1)
        }
        trimmed = strtrim(line)
        if (substr(trimmed, 1, 20) != "related_indicators: ")
        {
            continue
        }
        val  = subinstr(substr(trimmed, 21, .), ";", " ")
        val  = subinstr(val, char(39), "")
        val  = subinstr(val, char(34), "")
        toks = tokens(val)
        for (i = 1; i <= cols(toks); i++)
        {
            if (cols(all) == 0)
            {
                all = toks[i]
            }
            else if (!anyof(all, toks[i]))
            {
                all = all, toks[i]
            }
        }
    }
    fclose(fh)
    n = cols(all)
    for (i = 1; i <= n; i++)
    {
        st_local("rel_" + strofreal(i), all[i])
    }
    st_local("n_related_all", strofreal(n))
}

// Scan a converted YAML file: line count, longest line, block-scalar count,
// the two top-level provenance scalars, and the single-line \n survival flag
void _pass3d_scan_yaml(string scalar fname)
{
    real scalar   fh, L, n, maxlen, blocks, hasnl, emap, eseq
    string scalar line, trimmed, id, pub, bs

    bs     = char(92)
    n      = 0
    maxlen = 0
    blocks = 0
    hasnl  = 0
    emap   = 0
    eseq   = 0
    id     = ""
    pub    = ""

    fh = _fopen(fname, "r")
    if (fh < 0)
    {
        st_local("y_nlines", "0")
        st_local("y_maxlen", "0")
        st_local("y_blocks", "0")
        st_local("y_id", "")
        st_local("y_pub", "")
        st_local("y_has_nl", "0")
        st_local("y_empty_map", "0")
        st_local("y_empty_seq", "0")
        return
    }
    while ((line = fget(fh)) != J(0, 0, ""))
    {
        L = strlen(line)
        if (L > 0 & substr(line, L, 1) == char(13))
        {
            line = substr(line, 1, L - 1)
            L    = L - 1
        }
        n = n + 1
        if (L > maxlen)
        {
            maxlen = L
        }
        trimmed = strtrim(line)
        if (strpos(trimmed, ": |") > 0 | strpos(trimmed, ": >") > 0)
        {
            blocks = blocks + 1
        }
        if (strpos(trimmed, "indicatorId: ") == 1)
        {
            id = strtrim(substr(trimmed, 14, .))
        }
        if (strpos(trimmed, "isPublished: ") == 1)
        {
            pub = strtrim(substr(trimmed, 14, .))
        }
        if (strpos(trimmed, bs + "n") > 0)
        {
            hasnl = 1
        }
        if (strpos(trimmed, ": {}") > 0)
        {
            emap = 1
        }
        if (strpos(trimmed, ": []") > 0)
        {
            eseq = 1
        }
    }
    fclose(fh)
    st_local("y_nlines", strofreal(n))
    st_local("y_maxlen", strofreal(maxlen))
    st_local("y_blocks", strofreal(blocks))
    st_local("y_id", id)
    st_local("y_pub", pub)
    st_local("y_has_nl", strofreal(hasnl))
    st_local("y_empty_map", strofreal(emap))
    st_local("y_empty_seq", strofreal(eseq))
}

end


capture confirm file "../src/u/unicefdata.ado"
if (_rc != 0) {
    di as error "test_pass3d.do must be run from the stata/qa directory"
    exit 601
}
local qadir = c(pwd)
quietly cd "../src"
local srcdir = c(pwd)
local srcdir = subinstr("`srcdir'", "\", "/", .)
quietly cd "`qadir'"

di as result "=== pass 3d: resolvability + rdmrecord + dataflow() ==="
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
* TEST 1: the reference-only store ships and carries the shipped-bug codes
* ----------------------------------------------------------------------------
di as result _newline "TEST 1: reference-only store ships SP_QLTY_MNHC / SP_POLIO_TRANS"
capture confirm file "`srcdir'/_/_unicefdata_rdm_reference_only.yaml"
if (_rc != 0) _qa_fail "_unicefdata_rdm_reference_only.yaml is not installed"
else {
    foreach c in SP_QLTY_MNHC SP_POLIO_TRANS {
        capture __unicef_rdm_lookup,                                          ///
            yamlfile("`srcdir'/_/_unicefdata_rdm_reference_only.yaml")         ///
            indicator(`c')
        if (_rc != 0) _qa_fail "lookup rc=`=_rc' for `c'"
        else if (r(found) != 1) _qa_fail "`c' missing from the reference-only store"
        else if ("`r(f_has_sdmx)'" != "false") _qa_fail "`c' has_sdmx should be false, got '`r(f_has_sdmx)''"
    }
}

* ----------------------------------------------------------------------------
* TEST 2: the card assembler resolves a reference-only code (has_sdmx == 0)
* ----------------------------------------------------------------------------
di as result _newline "TEST 2: _unicef_indicator_card, indicator(SP_QLTY_MNHC)"
capture noisily _unicef_indicator_card, indicator(SP_QLTY_MNHC) nodownload
if (_rc != 0) _qa_fail "card assembler returned rc=`=_rc'"
else {
    if (r(found) != 1)    _qa_fail "r(found) should be 1 for a reference-only code"
    if (r(has_rdm) != 1)  _qa_fail "r(has_rdm) should be 1 (RDM knows it)"
    if (r(has_sdmx) != 0) _qa_fail "r(has_sdmx) should be 0 (SDMX does not)"
    mata: st_local("_nm", st_global("r(name)"))
    if ("`_nm'" == "") _qa_fail "r(name) should come from the RDM record"
    mata: st_local("_aq", st_global("r(api_query)"))
    if ("`_aq'" != "") _qa_fail "r(api_query) must be empty - there is no dataflow to query"
    mata: st_local("_msg", st_global("r(message)"))
    if (strpos("`_msg'", "No SDMX data") == 0) _qa_fail "r(message) should say there is no SDMX data", "got: `_msg'"
}

* ----------------------------------------------------------------------------
* TEST 3: an SDMX code with no RDM record still renders, and says so
* ----------------------------------------------------------------------------
di as result _newline "TEST 3: _unicef_indicator_card, indicator(COD_DENGUE)"
capture noisily _unicef_indicator_card, indicator(COD_DENGUE) nodownload
if (_rc != 0) _qa_fail "card assembler returned rc=`=_rc'"
else {
    if (r(found) != 1)    _qa_fail "r(found) should be 1"
    if (r(has_rdm) != 0)  _qa_fail "COD_DENGUE has no RDM record"
    if (r(has_sdmx) != 1) _qa_fail "COD_DENGUE has SDMX data"
    mata: st_local("_msg", st_global("r(message)"))
    if (strpos("`_msg'", "No RDM reference metadata") == 0) _qa_fail "r(message) should say there is no RDM record", "got: `_msg'"
}

* ----------------------------------------------------------------------------
* TEST 4: info() renders BOTH degraded cases and errors ONLY on the third
* ----------------------------------------------------------------------------
di as result _newline "TEST 4: info() three-way contract"
capture noisily unicefdata, info(SP_QLTY_MNHC)
if (_rc != 0) _qa_fail "info(SP_QLTY_MNHC) must not error (was the shipped r(111) bug), rc=`=_rc'"

capture noisily unicefdata, info(SP_POLIO_TRANS)
if (_rc != 0) _qa_fail "info(SP_POLIO_TRANS) must not error, rc=`=_rc'"

capture noisily unicefdata, info(COD_DENGUE)
if (_rc != 0) _qa_fail "info(COD_DENGUE) must not error, rc=`=_rc'"

capture unicefdata, info(NO_SUCH_INDICATOR_XYZ)
if (_rc != 111) _qa_fail "an unknown code must still be r(111), got rc=`=_rc'"

* ----------------------------------------------------------------------------
* TEST 5: EVERY related code the registry names now resolves
* ----------------------------------------------------------------------------
di as result _newline "TEST 5: every related code resolves (no dead links)"
mata: _pass3d_related_codes("`srcdir'/_/_unicefdata_indicators.yaml")
di as text "  distinct related codes: `n_related_all'"
if (`n_related_all' < 100) _qa_fail "expected 100+ distinct related codes, got `n_related_all'"

local n_bad 0
local bad ""
forvalues i = 1/`n_related_all' {
    capture _unicef_indicator_card, indicator("`rel_`i''") nodownload nodetails
    if (_rc != 0 | r(found) != 1) {
        local ++n_bad
        local bad "`bad' `rel_`i''"
    }
}
if (`n_bad' > 0) _qa_fail "`n_bad' related code(s) do not resolve", "`bad'"

* ----------------------------------------------------------------------------
* TEST 6: dataflow() search filter, and AND-composition with sdg()
* ----------------------------------------------------------------------------
di as result _newline "TEST 6: search, dataflow()"
quietly unicefdata search, dataflow(CME) limit(0)
local n_cme = r(n)
di as text "  dataflow(CME): `n_cme'"
if (`n_cme' != 34) _qa_fail "dataflow(CME) should match 34 indicators (Python/R agree), got `n_cme'"

quietly unicefdata search, dataflow(cme) limit(0)
if (r(n) != `n_cme') _qa_fail "dataflow() must be case-insensitive"

quietly unicefdata search, dataflow(CME) sdg(3) limit(0)
if (r(n) != 2) _qa_fail "dataflow(CME) sdg(3) should AND-compose to 2, got `=r(n)'"

quietly unicefdata search, dataflow(NO_SUCH_DATAFLOW) limit(0)
if (r(n) != 0) _qa_fail "an unknown dataflow() must match nothing, got `=r(n)'"

* a partial id must not match: CME is a prefix of CME_DF_2021_WQ
quietly unicefdata search, dataflow(CME_DF) limit(0)
if (r(n) != 0) _qa_fail "dataflow() matches whole ids only, got `=r(n)' for CME_DF"

* ----------------------------------------------------------------------------
* TEST 7: sdg() at 1, 2 and 3 digits, plus a lettered target
* ----------------------------------------------------------------------------
di as result _newline "TEST 7: sdg() digit levels"
quietly unicefdata search, sdg(3) limit(0)
local n_g3 = r(n)
quietly unicefdata search, sdg(3.2) limit(0)
local n_t32 = r(n)
quietly unicefdata search, sdg(3.2.1) limit(0)
local n_i321 = r(n)
quietly unicefdata search, sdg(2.2.2a) limit(0)
local n_lettered = r(n)
di as text "  sdg(3)=`n_g3'  sdg(3.2)=`n_t32'  sdg(3.2.1)=`n_i321'  sdg(2.2.2a)=`n_lettered'"

if (`n_g3' != 9)       _qa_fail "sdg(3) should match 9 (Python/R agree), got `n_g3'"
if (`n_t32' != 2)      _qa_fail "sdg(3.2) should match 2, got `n_t32'"
if (`n_i321' != 1)     _qa_fail "sdg(3.2.1) should match 1, got `n_i321'"
if (`n_lettered' != 1) _qa_fail "sdg(2.2.2a) should match 1, got `n_lettered'"
if (`n_g3' < `n_t32')   _qa_fail "goal level must be a superset of target level"
if (`n_t32' < `n_i321') _qa_fail "target level must be a superset of indicator level"

* the lettered target must NOT be reachable from its own numeric sibling
quietly unicefdata search, sdg(2.2.2) limit(0)
if (r(n) != 0) _qa_fail "sdg(2.2.2) must not reach 2.2.2a (target boundary), got `=r(n)'"

* ----------------------------------------------------------------------------
* TEST 8: the JSON -> YAML converter, OFFLINE, on a handcrafted payload
* ----------------------------------------------------------------------------
di as result _newline "TEST 8: Mata JSON -> YAML converter (offline)"
tempfile jsonin yamlout
quietly {
    file open _jf using "`jsonin'", write text replace
    file write _jf `"{"indicatorId": 584, "code": "SP_QLTY_MNHC", "isPublished": false,"' _n
    file write _jf `" "empty": {}, "none": [], "text": "para one\nline\npara two","' _n
    file write _jf `" "attributes": [{"attributeCode": "NAME", "weight": 1},"' _n
    file write _jf `"                {"attributeCode": "DEFINITION", "weight": 2}]}"' _n
    file close _jf
}
* The converter lives in the Mata block of _unicef_rdm_record.ado and Mata
* functions in an ado are PRIVATE to that ado, so a do-file cannot call it
* directly.  from() drives it through the command instead, with a LOCAL source
* file - the same code path the live download takes, minus the network.
capture noisily unicefdata rdmrecord, indicator(SP_QLTY_MNHC)                 ///
    from("`jsonin'") saving("`yamlout'") replace format(yaml)
if (_rc != 0) _qa_fail "converter returned rc=`=_rc'"
else {
    capture confirm file "`yamlout'"
    if (_rc != 0) _qa_fail "converter wrote no file"
    else {
        mata: _pass3d_scan_yaml(st_local("yamlout"))
        di as text "  lines=`y_nlines' maxlen=`y_maxlen' blocks=`y_blocks'"
        if (`y_blocks' != 0) _qa_fail "the converter must never emit a block scalar"
        if (`y_nlines' < 8)  _qa_fail "expected 8+ YAML lines, got `y_nlines'"
        if ("`y_id'" != "584") _qa_fail "indicatorId should round-trip as 584, got '`y_id''"
        if ("`y_pub'" != "false") _qa_fail "isPublished should round-trip as false, got '`y_pub''"
        if (`y_has_nl' != 1) _qa_fail "the multi-line text must survive as a \\n escape on ONE line"
        if (`y_empty_map' != 1) _qa_fail "an empty object must render as {}"
        if (`y_empty_seq' != 1) _qa_fail "an empty array must render as []"
    }
}

* ----------------------------------------------------------------------------
* TEST 9: live rdmrecord download (SKIPPED when the network is unavailable)
* ----------------------------------------------------------------------------
di as result _newline "TEST 9: unicefdata rdmrecord (live)"
tempfile netprobe
capture copy "https://rdmapi.unicef.org/api/indicators/CME_MRY0T4" "`netprobe'", replace
if (_rc != 0) {
    di as text "  SKIP: RDM API unreachable (rc=`=_rc') - offline run"
}
else {
    tempfile recjson recyaml
    capture noisily unicefdata rdmrecord, indicator(CME_MRY0T4) saving("`recjson'") replace format(json)
    if (_rc != 0) _qa_fail "rdmrecord json returned rc=`=_rc'"
    else {
        if ("`r(format)'" != "json") _qa_fail "r(format) should be json, got '`r(format)''"
        if ("`r(rdm_id)'" != "138")  _qa_fail "r(rdm_id) should be 138, got '`r(rdm_id)''"
        capture confirm file "`recjson'"
        if (_rc != 0) _qa_fail "rdmrecord wrote no json file"
    }

    capture noisily unicefdata rdmrecord, indicator(CME_MRY0T4) saving("`recyaml'") replace format(yaml)
    if (_rc != 0) _qa_fail "rdmrecord yaml returned rc=`=_rc'"
    else {
        if ("`r(format)'" != "yaml") _qa_fail "r(format) should be yaml, got '`r(format)''"
        mata: _pass3d_scan_yaml(st_local("recyaml"))
        if (`y_blocks' != 0) _qa_fail "the live YAML must carry no block scalar"
        if ("`y_id'" != "138") _qa_fail "live YAML indicatorId should be 138, got '`y_id''"
    }

    * an UNPUBLISHED indicator resolves on the code route (reference doc 1.4)
    tempfile refjson
    capture noisily unicefdata rdmrecord, indicator(SP_QLTY_MNHC) saving("`refjson'") replace format(json)
    if (_rc != 0) _qa_fail "rdmrecord must resolve an unpublished code, rc=`=_rc'"
    else if ("`r(rdm_id)'" != "584") _qa_fail "SP_QLTY_MNHC r(rdm_id) should be 584, got '`r(rdm_id)''"

    * the replace guard fires before the download
    capture unicefdata rdmrecord, indicator(CME_MRY0T4) saving("`recjson'")
    if (_rc != 602) _qa_fail "writing over an existing file without replace should be r(602), got rc=`=_rc'"
}

* ----------------------------------------------------------------------------
* TEST 10: the Dataflow column pairs each row with ITS OWN dataflow
*
* Regression guard. `matches' gained one word per indicator while
* `match_dataflows' gained the whole dataflows field - MORE THAN ONE token for
* 356 of 796 indicators - and both were read with `word `i' of'. The lists
* desynchronised, so every row after the first multi-dataflow indicator showed
* another indicator's dataflow, rendered as a clickable link that navigated to
* the wrong place.
*
* The symptom was visible but easy to miss: search(mortality) produced a column
* that alternated CME / GLOBAL_DATAFLOW down the rows, even though every one of
* those indicators belongs to BOTH. This asserts the pairing directly, by
* scanning the rendered table rather than trusting r() values.
* ----------------------------------------------------------------------------
di as text _newline "TEST 10: search Dataflow column is row-aligned"

tempfile _dfLog
quietly log using "`_dfLog'", replace text name(_dflog)
noisily unicefdata, search(mortality) limit(25)
quietly log close _dflog

* Ground truth from the shipped registry: CME_ARR_U5MR and CME_MRM0 both carry
* CME and GLOBAL_DATAFLOW, so both must render CME as the primary. Before the
* fix one of them rendered a bare GLOBAL_DATAFLOW.
local _dfFail = 0
local _seen   = 0

tempname _fh
file open `_fh' using "`_dfLog'", read text
file read `_fh' line
while (r(eof) == 0) {
    foreach code in CME_ARR_U5MR CME_MRM0 CME_MRY0T4 {
        if (strpos(`"`macval(line)'"', "`code' ") > 0) {
            local _rest = strtrim(substr(`"`macval(line)'"', ///
                strpos(`"`macval(line)'"', "`code' ") + length("`code'"), .))
            * Assert the PREFIX rather than splitting into words: the cell is
            * "CME +1" and the rest of the line is the indicator name, so a word
            * split would need quoting rules that names with apostrophes break.
            local _seen = `_seen' + 1
            if (substr(`"`macval(_rest)'"', 1, 3) != "CME") {
                local _shown = substr(`"`macval(_rest)'"', 1, 24)
                _qa_fail "`code' Dataflow cell should start with CME, got '`_shown''"
                local _dfFail = 1
            }
        }
    }
    file read `_fh' line
}
file close `_fh'

if (`_seen' == 0) _qa_fail "TEST 10 found no rendered rows to check - the table format changed"
else if (`_dfFail' == 0) di as text "  Dataflow column row-aligned across `_seen' checked row(s)"

* ----------------------------------------------------------------------------
* TEST 11: flows counts every indicator with dataflows in the shipped file (#344)
*
* The listing parsed the YAML line by line and took any "word:" line for a new
* indicator, so the nested keys disaggregations: and disaggregations_with_totals:
* closed the real record. Where dataflows: came after them, the dataflows went
* to the fake record: on 6 Dec 2026 the default listing showed 481 tier-1
* indicators in 27 dataflows against 500 in 29 (EDUCATION_LG and MG_FLOW
* missing). The ground truth is read here by indentation alone
* (_pass3d_flows_oracle), from the same file the command read (r(yaml_file)).
* The helper is called directly; "unicefdata, flows" passes the same r() on
* since #259 (run_tests.do DET-31).
* ----------------------------------------------------------------------------
di as result _newline "TEST 11: flows counts match the indicators metadata"

local _t11fail = 0
quietly _unicef_list_dataflows, detail
local _t11file "`r(yaml_file)'"
local _t11n    = r(n_indicators)
local _t11ndf  = r(n_dataflows)
local _t11ids  "`r(dataflow_ids)'"
mata: _pass3d_flows_oracle(st_local("_t11file"), 1)
if (`or_n' < 1) _qa_fail "TEST 11 oracle read nothing from `_t11file'"
if (`_t11n' != `or_n') _qa_fail "flows: `_t11n' tier-1 indicators with dataflows, the file has `or_n'"
if (`_t11ndf' != `or_ndf') _qa_fail "flows: `_t11ndf' first dataflows, the file has `or_ndf'"
if (`_t11n' != `or_n' | `_t11ndf' != `or_ndf') local _t11fail = 1
* two of the dataflows the old parser lost entirely
foreach _df in EDUCATION_LG MG_FLOW {
    if (strpos(" `_t11ids' ", " `_df' ") == 0) {
        _qa_fail "flows: `_df' missing from r(dataflow_ids)"
        local _t11fail = 1
    }
}
if (`_t11fail' == 0) di as text "  default (tier 1): `_t11n' indicators in `_t11ndf' first dataflows, as in the file"

* showall: every tier; dups: every membership, not only the first dataflow
quietly _unicef_list_dataflows, detail showall
local _t11n  = r(n_indicators)
local _t11ndf = r(n_dataflows)
mata: _pass3d_flows_oracle(st_local("_t11file"), 0)
if (`_t11n' != `or_n') _qa_fail "flows showall: `_t11n' indicators with dataflows, the file has `or_n'"
if (`_t11ndf' != `or_ndf') _qa_fail "flows showall: `_t11ndf' first dataflows, the file has `or_ndf'"

quietly _unicef_list_dataflows, detail showall dups
local _t11ndf = r(n_dataflows)
local _t11sum = 0
foreach _c in `r(counts)' {
    local _t11sum = `_t11sum' + `_c'
}
if (`_t11ndf' != `or_ndfall') _qa_fail "flows dups: `_t11ndf' dataflows, the file has `or_ndfall'"
if (`_t11sum' != `or_assign') _qa_fail "flows dups: `_t11sum' memberships, the file has `or_assign'"
di as text "  showall: `or_n' indicators, `or_ndf' first dataflows; dups: `_t11sum' memberships in `_t11ndf' dataflows"

* ----------------------------------------------------------------------------
* Summary
* ----------------------------------------------------------------------------
di as result _newline "{hline 70}"
if (${QA_NFAIL} == 0) {
di as result "ALL PASS-3D TESTS PASSED"
}
else {
di as error "PASS-3D TESTS FAILED: ${QA_NFAIL} failure(s)"
}
di as result "{hline 70}"

* The verdict a gate should read. `di as error` above sets no return code, so
* before this block a failing run left ZERO r(<n>); lines in the log while the
* echoed sentinel still matched an unanchored grep - the suite reported PASS
* while failing. The file below is written only by execution, and `exit 9`
* matches what test_rdm_card.do and test_rdm_describe.do already did.
do "_qa_verdict.do" test_pass3d ${QA_NFAIL} 0
if (${QA_NFAIL} != 0) exit 9
