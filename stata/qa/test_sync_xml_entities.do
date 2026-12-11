/*******************************************************************************
* test_sync_xml_entities.do - unicefdata_sync decodes XML entities in names
*
* WHY THIS EXISTS
* ---------------
* unicefdata_sync's inline parser lifts names straight out of the SDMX XML
* with strpos/substr. Before v2.2.2 nothing decoded the entities, so the
* shipped _unicefdata_regions.yaml carried
*     UNSDG_LAC: 'Latin America &amp; the Caribbean'
* while the Python and R trees had "&". The forcepython path was never
* affected: it goes through an XML parser.
*
* Asserted here:
*   decoder   _unicef_xml_decode() (Mata; the ado helper
*             _unicefdata_xml_unescape until #225) decodes &lt; &gt; &apos; &#39; &quot;
*             &#34; &amp;, in one pass from the left (a literal "&amp;lt;" becomes
*             "&lt;"), keeps commas and empty text, and leaves r() alone
*             (callers loop on r(eof)). &quot; was left encoded until #225:
*             Python's parser decodes it, so the two parsers' files differed
*   writer    the inline codelist writer, on a crafted local XML file, writes
*             decoded code names and codelist_name, with a decoded &apos;
*             doubled for YAML like any other quote, and a decoded " kept
*   shipped   no value in the shipped regions file still carries an entity
*
* Offline. Writes only into qa/_synctmp/ (gitignored); never the package tree.
*
* Run from stata/qa in batch mode:
*   "D:\Program Files\Stata17\StataMP-64.exe" /e do test_sync_xml_entities.do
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

* _qa_eq <got> <want> <label>: one assertion, PASS line or a counted FAIL
capture program drop _qa_eq
program define _qa_eq
    args got want label
    if (`"`got'"' == `"`want'"') di as text `"  PASS: `label'"'
    else _qa_fail `"`label'"' `"got [`got'] want [`want']"'
end

capture confirm file "../src/u/unicefdata_sync.ado"
if (_rc != 0) {
    di as error "test_sync_xml_entities.do must be run from the stata/qa directory"
    exit 601
}
local qadir = c(pwd)
local qadir = subinstr("`qadir'", "\", "/", .)
local srcdir "`qadir'/../src"
local tmpdir "`qadir'/_synctmp"
capture mkdir "`tmpdir'"

di as result "=== unicefdata_sync: XML entities in names ==="

* define every program in the ado under test, subprograms included; the
* helpers it calls from src/_ (_unicef_utc_now) come from the checkout too
adopath ++ "`srcdir'/_"
run "`srcdir'/u/unicefdata_sync.ado"

* The decoder must exist before TEST 1-2 can call it. Until 3.1.0 it was the
* ado helper _unicefdata_xml_unescape; #225 (60e0912c) moved the parsers and
* writers to Mata, and the decoding with them: _unicef_xml_decode(). On code
* without it the first call would stop the do-file with r(3499) and no
* verdict; count it as one failure instead and still run the writer and
* shipped-file tests.
capture mata: _unicef_xml_decode("")
local has_helper = (_rc == 0)
if (!`has_helper') _qa_fail "_unicef_xml_decode() is not defined" "TEST 1-2 skipped"
if (`has_helper') {
    * ------------------------------------------------------------------------
    * TEST 1: the decoder
    * ------------------------------------------------------------------------
    di as result _n "TEST 1: _unicef_xml_decode()"
    mata: st_local("x", _unicef_xml_decode("Latin America &amp; the Caribbean"))
    _qa_eq `"`x'"' "Latin America & the Caribbean" "&amp; decoded"
    mata: st_local("x", _unicef_xml_decode("a &lt;b&gt; c"))
    _qa_eq `"`x'"' "a <b> c" "&lt; and &gt; decoded"
    mata: st_local("x", _unicef_xml_decode("O&apos;Brien and O&#39;Neil"))
    _qa_eq `"`x'"' "O'Brien and O'Neil" "&apos; and &#39; decoded"
    mata: st_local("x", _unicef_xml_decode("&amp;lt;literal&amp;gt;"))
    _qa_eq `"`x'"' "&lt;literal&gt;" "one pass: &amp;lt; gives &lt;"
    mata: st_local("x", _unicef_xml_decode("keep &quot;this&quot; and &#34;that&#34;"))
    _qa_eq `"`x'"' `"keep "this" and "that""' "&quot; and &#34; decoded (#225)"
    mata: st_local("x", _unicef_xml_decode("Plain name, with comma"))
    _qa_eq `"`x'"' "Plain name, with comma" "no entities, comma kept"
    mata: st_local("x", _unicef_xml_decode("&bogus; &#x41;"))
    _qa_eq `"`x'"' "&bogus; A" "unknown reference kept; hex reference decoded"
    mata: st_local("x", _unicef_xml_decode(""))
    _qa_eq `"`x'"' "" "empty text"

    * ------------------------------------------------------------------------
    * TEST 2: r() survives the call
    * ------------------------------------------------------------------------
    di as result _n "TEST 2: r() untouched"
    sysuse auto, clear
    quietly summarize price
    local n_before = r(N)
    mata: st_local("x", _unicef_xml_decode("Tom &amp; Jerry"))
    _qa_eq "`=r(N)'" "`n_before'" "r(N) survives the decoder"
}

* ----------------------------------------------------------------------------
* TEST 3: the inline codelist writer on crafted XML
* ----------------------------------------------------------------------------
di as result _n "TEST 3: inline codelist writer"
local xml "`tmpdir'/xmlent_cl.xml"
local out "`tmpdir'/xmlent_cl.yaml"
capture erase "`out'"
tempname fh
file open `fh' using "`xml'", write replace
file write `fh' `"<?xml version="1.0"?><mes:Structure><str:Codelists><str:Codelist id="CL_TEST" agencyID="UNICEF" version="1.0"><com:Name xml:lang="en">Test &amp; Codes</com:Name>"'
file write `fh' `"<str:Code id="LAC"><com:Name xml:lang="en">Latin America &amp; the Caribbean</com:Name></str:Code>"'
file write `fh' `"<str:Code id="OB"><com:Name xml:lang="en">O&apos;Brien &lt;x&gt;</com:Name></str:Code>"'
file write `fh' `"<str:Code id="PL"><com:Name xml:lang="en">Plain</com:Name></str:Code>"'
file write `fh' `"<str:Code id="QU"><com:Name xml:lang="en">The &quot;best&quot; start</com:Name></str:Code>"'
file write `fh' `"</str:Codelist></str:Codelists></mes:Structure>"' _n
file close `fh'

capture noisily _unicefdata_sync_cl_single, url("`xml'") outfile("`out'")  ///
    contenttype("regions") version("2.0.0") agency("UNICEF")               ///
    codelistid("CL_TEST") forcestata
local rc = _rc
local count "`r(count)'"
_qa_eq "`rc'" "0" "writer ran"
_qa_eq "`count'" "4" "four codes written"

local got_lac ""
local got_ob ""
local got_pl ""
local got_qu ""
local got_cln ""
capture confirm file "`out'"
if (_rc != 0) _qa_fail "writer produced no YAML" "`out'"
else {
    file open `fh' using "`out'", read
    file read `fh' line
    while !r(eof) {
        if strpos(`"`line'"', "  LAC: ") == 1 local got_lac `"`line'"'
        if strpos(`"`line'"', "  OB: ") == 1 local got_ob `"`line'"'
        if strpos(`"`line'"', "  PL: ") == 1 local got_pl `"`line'"'
        if strpos(`"`line'"', "  QU: ") == 1 local got_qu `"`line'"'
        if strpos(`"`line'"', "  codelist_name: ") == 1 local got_cln `"`line'"'
        file read `fh' line
    }
    file close `fh'
}
_qa_eq `"`got_lac'"' "  LAC: 'Latin America & the Caribbean'" "LAC decoded in YAML"
_qa_eq `"`got_ob'"' "  OB: 'O''Brien <x>'" "&apos; decoded, then doubled for YAML"
_qa_eq `"`got_pl'"' "  PL: 'Plain'" "plain name unchanged"
_qa_eq `"`got_qu'"' `"  QU: 'The "best" start'"' "&quot; decoded and written (#225)"
_qa_eq `"`got_cln'"' "  codelist_name: 'Test & Codes'" "codelist_name decoded"

* ----------------------------------------------------------------------------
* TEST 4: the shipped regions file carries no entity
* ----------------------------------------------------------------------------
di as result _n "TEST 4: shipped _unicefdata_regions.yaml"
local reg "`srcdir'/_/_unicefdata_regions.yaml"
local n_ent = 0
local got_unsdg_lac ""
capture confirm file "`reg'"
if (_rc != 0) _qa_fail "shipped regions file not found" "`reg'"
else {
    file open `fh' using "`reg'", read
    file read `fh' line
    while !r(eof) {
        if ustrregexm(`"`line'"', "&(amp|lt|gt|apos|quot|#[0-9]+);") {
            local n_ent = `n_ent' + 1
            di as error `"        entity: `line'"'
        }
        if strpos(`"`line'"', "  UNSDG_LAC: ") == 1 local got_unsdg_lac `"`line'"'
        file read `fh' line
    }
    file close `fh'
}
_qa_eq "`n_ent'" "0" "no XML entity left in the regions file"
_qa_eq `"`got_unsdg_lac'"' "  UNSDG_LAC: 'Latin America & the Caribbean'" "UNSDG_LAC reads with &"

capture erase "`xml'"
capture erase "`out'"

* ----------------------------------------------------------------------------
* Summary
* ----------------------------------------------------------------------------
di as result _newline "{hline 70}"
if (${QA_NFAIL} == 0) {
di as result "ALL XML-ENTITY TESTS PASSED"
}
else {
di as error "XML-ENTITY TESTS FAILED: ${QA_NFAIL} failure(s)"
}
di as result "{hline 70}"

do "_qa_verdict.do" test_sync_xml_entities ${QA_NFAIL} 0
if (${QA_NFAIL} != 0) exit 9
