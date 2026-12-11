/*******************************************************************************
* test_sync_failure.do - SYNC-06: unicefdata_sync reports a failed step
*
* WHY THIS EXISTS
* ---------------
* Before v2.3.0 a failed sync step was reported as success (dev #223):
*   - the dataflow-index step echoed the Python helper's output with
*     -di as text "  `line'"-. A traceback line such as
*         File "C:\...\stata_schema_sync.py", line 23, in <module>
*     broke that -di- ("invalid name"), and a stale _dataflow_index.yaml
*     from an earlier run passed the step's only check;
*   - the enrichment step trusted -shell-'s return code, which is always 0;
*   - a failed download printed "Failed to download..." and returned rc 0;
*   - the main program listed failed steps only under -verbose- and printed
*     "[OK] Sync complete" otherwise, then exited 0 either way.
*
* Asserted here (SYNC-06):
*   helper   _unicefdata_pyhelper_result on canned helper output: a missing
*            module, another exception, an "Error:" line, no success line, a
*            missing output file and no output at all are failures with a
*            reason; a clean run is not; quotes, backticks and dollar signs in
*            the output do not break the echo
*   download a failed download fails its step with r(677) (dataflows, one
*            codelist, the codelist set); the codelist set does not overwrite
*            the existing file
*   index    the dataflow-index step, with a "python" that has no requests
*            module (a python.bat stub in the working directory), fails with
*            r(601) and names the module, even with a stale index file present
*            (the step lives in unicefdata_sync.ado; the src/_ copy was removed
*            in 3.0.1)
*   fallback unicefdata_xmltoyaml on a file over 500 KB sends it to Python;
*            when Python fails, it says so with its return code, returns it in
*            r(python_rc), and the Stata parser writes the file (#225: it said
*            "Python not available" whatever the cause)
*   end2end  unicefdata_sync, dataflows - step 1 stubbed so no network is
*            needed - ends with "Sync finished with errors: DataflowIndex ...",
*            exits non-zero, and does not print "[OK] Sync complete";
*            verbose or not
*
* The index and end-to-end tests need cmd.exe (Windows); elsewhere they are
* skipped and counted as skips.
*
* Offline. Writes only into qa/_synctmp/ (gitignored); never the package tree.
*
* Run from stata/qa in batch mode:
*   "D:\Program Files\Stata17\StataMP-64.exe" /e do test_sync_failure.do
* Read the verdict in _results/, never the log. See _qa_verdict.do.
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
    if (`"`detail'"' != "") di as error `"        `macval(detail)'"'
    global QA_NFAIL = ${QA_NFAIL} + 1
end
global QA_NFAIL = 0
global QA_NSKIP = 0

* _qa_eq <got> <want> <label>: one assertion, PASS line or a counted FAIL
capture program drop _qa_eq
program define _qa_eq
    args got want label
    if (`"`macval(got)'"' == `"`macval(want)'"') di as text `"  PASS: `label'"'
    else _qa_fail `"`label'"' `"got [`macval(got)'] want [`macval(want)']"'
end

* _qa_has <file> <text> <label> [absent]: the file has (or lacks) a line
* containing text
capture program drop _qa_has
program define _qa_has
    args file text label absent
    local found 0
    tempname fh
    capture file open `fh' using `"`file'"', read text
    if (_rc != 0) {
        _qa_fail `"`label'"' `"cannot read `file'"'
        exit
    }
    file read `fh' line
    while (r(eof) == 0) {
        if (strpos(`"`macval(line)'"', `"`text'"') > 0) local found 1
        file read `fh' line
    }
    file close `fh'
    if ("`absent'" == "") {
        if (`found') di as text `"  PASS: `label'"'
        else _qa_fail `"`label'"' `"no line contains [`text']"'
    }
    else {
        if (!`found') di as text `"  PASS: `label'"'
        else _qa_fail `"`label'"' `"a line contains [`text']"'
    }
end

capture confirm file "../src/u/unicefdata_sync.ado"
if (_rc != 0) {
    di as error "test_sync_failure.do must be run from the stata/qa directory"
    exit 601
}
local qadir = c(pwd)
local qadir = subinstr("`qadir'", "\", "/", .)
local srcdir "`qadir'/../src"
local tmpdir "`qadir'/_synctmp/sync_failure"
capture mkdir "`qadir'/_synctmp"
capture mkdir "`tmpdir'"

di as result "=== SYNC-06: unicefdata_sync reports a failed step ==="

* The helper lives in src/_/; the sync's subprograms come from the ado itself.
* src/u/ too: unicefdata_xmltoyaml_py (TEST 6) must be the checkout's, not an
* installed copy.
adopath ++ "`srcdir'/_"
adopath ++ "`srcdir'/u"
run "`srcdir'/u/unicefdata_sync.ado"

capture findfile _unicefdata_pyhelper_result.ado
local has_helper = (_rc == 0)
if (!`has_helper') _qa_fail "_unicefdata_pyhelper_result.ado not found" "TEST 1 skipped"

* ----------------------------------------------------------------------------
* Canned helper output. Backticks and dollar signs are written with char() so
* this do-file does not expand them.
* ----------------------------------------------------------------------------
tempname fh

local f_tb "`tmpdir'/out_traceback.txt"
file open `fh' using "`f_tb'", write text replace
file write `fh' "Fetching dataflow list..." _n
file write `fh' "Traceback (most recent call last):" _n
file write `fh' `"  File "C:\fake\stata_schema_sync.py", line 23, in <module>"' _n
file write `fh' "    import requests  # " (char(96)) "quoted' " (char(36)) "HOME " `"""' _n
file write `fh' "ModuleNotFoundError: No module named 'requests'" _n
file close `fh'

local f_conn "`tmpdir'/out_connection.txt"
file open `fh' using "`f_conn'", write text replace
file write `fh' "Traceback (most recent call last):" _n
file write `fh' `"  File "C:\fake\stata_schema_sync.py", line 40, in fetch"' _n
file write `fh' "requests.exceptions.ConnectionError: HTTPSConnectionPool(host='sdmx.data.unicef.org')" _n
file close `fh'

local f_err "`tmpdir'/out_errorline.txt"
file open `fh' using "`f_err'", write text replace
file write `fh' "Fetching dataflow list..." _n
file write `fh' "Error: 500 Server Error" _n
file close `fh'

local f_none "`tmpdir'/out_nosuccess.txt"
file open `fh' using "`f_none'", write text replace
file write `fh' "Fetching dataflow list..." _n
file write `fh' "Found 0 dataflows" _n
file close `fh'

local f_ok "`tmpdir'/out_success.txt"
file open `fh' using "`f_ok'", write text replace
file write `fh' "Fetching dataflow list..." _n
file write `fh' "Success: Synced 7 dataflow schemas" _n
file close `fh'

local f_made "`tmpdir'/made.yaml"
file open `fh' using "`f_made'", write text replace
file write `fh' "x: 1" _n
file close `fh'

if (`has_helper') {
    * ------------------------------------------------------------------------
    * TEST 1: the helper on canned output
    * ------------------------------------------------------------------------
    di as result _n "TEST 1: _unicefdata_pyhelper_result"

    capture noisily _unicefdata_pyhelper_result, output("`f_tb'") success("Success: Synced")
    _qa_eq "`=_rc'" "0" "1a echo survives quotes, backticks and dollar signs"
    _qa_eq "`r(failed)'" "1" "1a missing module is a failure"
    _qa_eq `"`r(reason)'"' "Python module requests is not installed" "1a reason names the module"
    _qa_eq "`r(nlines)'" "5" "1a every line read"

    _unicefdata_pyhelper_result, output("`f_conn'") noecho
    _qa_eq "`r(failed)'" "1" "1b other exception is a failure"
    _qa_eq `"`r(reason)'"' "requests.exceptions.ConnectionError: HTTPSConnectionPool(host='sdmx.data.unicef.org')" "1b reason is the exception line"

    _unicefdata_pyhelper_result, output("`f_err'") noecho
    _qa_eq "`r(failed)'" "1" "1c an Error: line is a failure"
    _qa_eq `"`r(reason)'"' "Error: 500 Server Error" "1c reason is the Error: line"

    _unicefdata_pyhelper_result, output("`f_none'") success("Success: Synced") noecho
    _qa_eq "`r(failed)'" "1" "1d no success line is a failure"
    _qa_eq `"`r(reason)'"' `"the helper never printed "Success: Synced""' "1d reason names the missing line"

    _unicefdata_pyhelper_result, output("`f_ok'") success("Success: Synced") outfile("`f_made'") noecho
    _qa_eq "`r(failed)'" "0" "1e clean run passes"
    _qa_eq `"`r(match)'"' "Success: Synced 7 dataflow schemas" "1e success line returned"

    _unicefdata_pyhelper_result, output("`f_ok'") success("Success: Synced") outfile("`tmpdir'/never.yaml") noecho
    _qa_eq "`r(failed)'" "1" "1f missing output file is a failure"
    _qa_eq `"`r(reason)'"' "the helper wrote no `tmpdir'/never.yaml" "1f reason names the file"

    _unicefdata_pyhelper_result, output("`tmpdir'/no_such_output.txt")
    _qa_eq "`r(failed)'" "1" "1g no output at all is a failure"
    _qa_eq `"`r(reason)'"' "the helper left no output" "1g reason"
}

* ----------------------------------------------------------------------------
* TEST 2: failed downloads fail their step
* ----------------------------------------------------------------------------
di as result _n "TEST 2: failed downloads"

local sync_step_reason ""
capture noisily _unicefdata_sync_dataflows, url("`tmpdir'/no_such.xml") ///
    outfile("`tmpdir'/df.yaml") version("2.0.0") agency("UNICEF")
_qa_eq "`=_rc'" "677" "2a dataflows: r(677)"
_qa_eq `"`sync_step_reason'"' "could not download the dataflow list" "2a dataflows: reason"

local sync_step_reason ""
capture noisily _unicefdata_sync_cl_single, url("`tmpdir'/no_such.xml") ///
    outfile("`tmpdir'/cl.yaml") contenttype("regions") version("2.0.0") ///
    agency("UNICEF") codelistid("CL_TEST") forcestata
_qa_eq "`=_rc'" "677" "2b one codelist: r(677)"
_qa_eq `"`sync_step_reason'"' "could not download CL_TEST" "2b one codelist: reason"

local f_cls "`tmpdir'/codelists.yaml"
file open `fh' using "`f_cls'", write text replace
file write `fh' "keep: me" _n
file close `fh'
local sync_step_reason ""
capture noisily _unicefdata_sync_codelists, baseurl("`tmpdir'/no_such_api") ///
    outfile("`f_cls'") version("2.0.0") agency("UNICEF")
_qa_eq "`=_rc'" "677" "2c codelist set: r(677)"
_qa_eq `"`sync_step_reason'"' "could not download CL_AGE CL_WEALTH_QUINTILE CL_RESIDENCE CL_UNIT_MEASURE CL_OBS_STATUS" "2c codelist set: reason lists every failed codelist"
_qa_has "`f_cls'" "keep: me" "2c codelist set: existing file left alone"

* Stand-in for step 1 (the dataflow download) in TEST 4, replacing the real
* one TEST 2a used. Defined here, at the top level: a program cannot be
* defined inside a braced block.
capture program drop _unicefdata_sync_dataflows
program define _unicefdata_sync_dataflows, rclass
    syntax, *
    return scalar count = 3
end

* _sync06_bat <dir> <mode>: write <dir>/python.bat, the stand-in for Python.
* It answers --version; otherwise, by mode, it prints
*   requests  a traceback ending "No module named 'requests'"
*   dollar    a traceback ending "KeyError: '$ref'" (a macro reference)
*   zero      "Success: Synced 0 dataflow schemas" (every schema failed)
* %~1, not %1: the step passes the script name in quotes. goto, not a
* parenthesised block: a ")" in an echoed line would close the block.
capture program drop _sync06_bat
program define _sync06_bat
    args dir mode
    tempname fh
    file open `fh' using "`dir'/python.bat", write text replace
    file write `fh' "@echo off" _n
    file write `fh' `"if "%~1"=="--version" goto version"' _n
    if ("`mode'" == "zero") {
        file write `fh' "echo Fetching dataflow list..." _n
        file write `fh' "echo Success: Synced 0 dataflow schemas" _n
        file write `fh' "exit /b 0" _n
    }
    else {
        file write `fh' "echo Traceback (most recent call last):" _n
        file write `fh' `"echo   File "C:\fake\stata_schema_sync.py", line 23, in ^<module^>"' _n
        if ("`mode'" == "dollar") {
            file write `fh' "echo KeyError: '" (char(36)) "ref'" _n
        }
        else {
            file write `fh' "echo     import requests" _n
            file write `fh' "echo ModuleNotFoundError: No module named 'requests'" _n
        }
        file write `fh' "exit /b 1" _n
    }
    file write `fh' ":version" _n
    file write `fh' "echo Python 3.11.0 sync06-stub" _n
    file write `fh' "exit /b 0" _n
    file close `fh'
end

* ----------------------------------------------------------------------------
* TEST 3, 4 and 6 need cmd.exe: a python.bat in the working directory stands in for
* a Python without the requests module.
* ----------------------------------------------------------------------------
local stub_ok 0
local stub "`tmpdir'/stub"
if ("`c(os)'" != "Windows") {
    di as text _n "TEST 3, 4 and 6 skipped: they need cmd.exe (Windows)"
}
else {
    capture mkdir "`stub'"
    _sync06_bat "`stub'" requests
    * The steps look for their script in the working directory; python.bat
    * never runs it.
    foreach py in stata_schema_sync.py unicefdata_xml2yaml.py {
        file open `fh' using "`stub'/`py'", write text replace
        file write `fh' "# placeholder for test_sync_failure.do; python.bat ignores it" _n
        file close `fh'
    }

    * cmd.exe skips the working directory when NoDefaultCurrentDirectoryIn-
    * ExePath is set; the real Python would then run. Check the stub answers.
    quietly cd "`stub'"
    capture erase "`stub'/probe.txt"
    quietly shell python --version > "`stub'/probe.txt" 2>&1
    quietly cd "`qadir'"
    capture file open `fh' using "`stub'/probe.txt", read text
    if (_rc == 0) {
        file read `fh' line
        if (strpos(`"`macval(line)'"', "sync06-stub") > 0) local stub_ok 1
        file close `fh'
    }
    if (!`stub_ok') {
        di as text _n "TEST 3, 4, 6 and 7 skipped: cmd.exe did not pick up python.bat from the"
        di as text "working directory (is NoDefaultCurrentDirectoryInExePath set? run_qa.py"
        di as text "clears it)"
    }
}
if (!`stub_ok') global QA_NSKIP = ${QA_NSKIP} + 4
if (`stub_ok') {

    * ------------------------------------------------------------------------
    * TEST 3: the dataflow-index step
    * ------------------------------------------------------------------------
    di as result _n "TEST 3: dataflow-index step with a Python lacking requests"
    local idx "`tmpdir'/idx/"
    capture mkdir "`idx'"
    * a stale index from an earlier run must not count as success
    file open `fh' using "`idx'_dataflow_index.yaml", write text replace
    file write `fh' "stale: true" _n
    file close `fh'

    quietly cd "`stub'"
    local sync_step_reason ""
    capture noisily _unicefdata_sync_dataflow_index, outdir("`idx'") agency("UNICEF")
    local rc = _rc
    quietly cd "`qadir'"
    _qa_eq "`rc'" "601" "3a r(601) despite a stale index"
    _qa_eq `"`sync_step_reason'"' "Python module requests is not installed" "3a reason"

    * 3b: a reason holding a macro reference is shown as printed
    _sync06_bat "`stub'" dollar
    quietly cd "`stub'"
    local sync_step_reason ""
    capture noisily _unicefdata_sync_dataflow_index, outdir("`idx'") agency("UNICEF")
    local rc = _rc
    quietly cd "`qadir'"
    local want = "KeyError: '" + char(36) + "ref'"
    _qa_eq "`rc'" "601" "3b a KeyError: r(601)"
    _qa_eq `"`macval(sync_step_reason)'"' `"`macval(want)'"' "3b reason keeps its dollar sign"

    * 3c: "Synced 0" is a failure, even with an index file present
    _sync06_bat "`stub'" zero
    quietly cd "`stub'"
    local sync_step_reason ""
    capture noisily _unicefdata_sync_dataflow_index, outdir("`idx'") agency("UNICEF")
    local rc = _rc
    quietly cd "`qadir'"
    _qa_eq "`rc'" "601" "3c Synced 0: r(601)"
    _qa_eq `"`sync_step_reason'"' "the helper synced 0 dataflow schemas" "3c Synced 0: reason"

    _sync06_bat "`stub'" requests

    * ------------------------------------------------------------------------
    * TEST 4: end to end. Step 1 is stubbed (above) so the test stays
    * offline; step 6 (dataflow index) meets the Python without requests.
    * ------------------------------------------------------------------------
    di as result _n "TEST 4: unicefdata_sync, dataflows ends with the error"

    local e2e "`tmpdir'/e2e/"
    capture mkdir "`e2e'"
    local want "Sync finished with errors: DataflowIndex (r(601)): Python module requests is not installed"
    capture erase "`e2e'_unicefdata_sync_history.yaml"

    foreach mode in quiet verbose {
        local vopt = cond("`mode'" == "verbose", "verbose", "")
        local lg "`tmpdir'/e2e_`mode'.log"
        quietly cd "`stub'"
        log using "`lg'", text replace name(sync06)
        capture noisily unicefdata_sync, dataflows path("`e2e'") force `vopt'
        local rc = _rc
        local rdf "`r(dataflows)'"
        log close sync06
        quietly cd "`qadir'"
        _qa_eq "`rc'" "601" "4 `mode': non-zero return code (r(601))"
        _qa_has "`lg'" "`want'" "4 `mode': ends with Sync finished with errors"
        _qa_has "`lg'" "[OK] Sync complete" "4 `mode': no [OK] line" absent
        _qa_eq "`rdf'" "3" "4 `mode': r(dataflows) still stored"
        capture confirm file "`e2e'_unicefdata_sync_history.yaml"
        _qa_eq "`=_rc'" "601" "4 `mode': a failed sync writes no history entry"
    }

    * ------------------------------------------------------------------------
    * TEST 6: the Python XML parser wrapper keeps the existing file when the
    * parser fails; a file left by an earlier run does not pass for this one
    * ------------------------------------------------------------------------
    di as result _n "TEST 6: unicefdata_xmltoyaml_py with a Python lacking requests"
    local x_in  "`tmpdir'/x_in.xml"
    local x_out "`tmpdir'/x_out.yaml"
    file open `fh' using "`x_in'", write text replace
    file write `fh' "<placeholder/>" _n
    file close `fh'
    file open `fh' using "`x_out'", write text replace
    file write `fh' "keep: me" _n
    file close `fh'
    quietly cd "`stub'"
    capture noisily unicefdata_xmltoyaml_py, type(countries) xmlfile("`x_in'") ///
        outfile("`x_out'") agency("UNICEF") version("2.0.0")
    local rc = _rc
    quietly cd "`qadir'"
    _qa_eq "`rc'" "603" "6 parser failure: r(603) despite an existing file"
    _qa_has "`x_out'" "keep: me" "6 existing file left alone"

    * ------------------------------------------------------------------------
    * TEST 7: the size switch sends a file over 500 KB to Python; a Python
    * failure is reported before the Stata parser takes over (#225)
    * ------------------------------------------------------------------------
    di as result _n "TEST 7: unicefdata_xmltoyaml falls back to Stata and says why"
    local b_in  "`tmpdir'/big_in.xml"
    local b_out "`tmpdir'/big_out.yaml"
    local b_log "`tmpdir'/big.log"
    capture erase "`b_out'"
    local pad = 120 * "x"
    file open `fh' using "`b_in'", write text replace
    file write `fh' `"<?xml version="1.0"?><mes:Structure><str:Codelists><str:Codelist id="CL_COUNTRY" agencyID="UNICEF" version="1.0"><com:Name xml:lang="en">Countries</com:Name>"' _n
    forvalues i = 1/4000 {
        file write `fh' `"<str:Code id="C`i'"><com:Name xml:lang="en">Country `i' `pad'</com:Name></str:Code>"' _n
    }
    file write `fh' `"</str:Codelist></str:Codelists></mes:Structure>"' _n
    file close `fh'
    quietly checksum "`b_in'"
    local b_len = r(filelen)
    capture log close _t7
    quietly log using "`b_log'", replace text name(_t7)
    quietly cd "`stub'"
    capture noisily unicefdata_xmltoyaml, type(countries) xmlfile("`b_in'") ///
        outfile("`b_out'") agency("UNICEF") version("2.0.0") codelistid("CL_COUNTRY")
    local rc = _rc
    local b_parser "`r(parser)'"
    local b_pyrc "`r(python_rc)'"
    local b_count "`r(count)'"
    quietly cd "`qadir'"
    quietly log close _t7
    _qa_eq "`=(`b_len' > 500000)'" "1" "7 the file is over 500 KB (`b_len' bytes), so Python is tried"
    _qa_eq "`rc'" "0" "7 the Stata parser wrote the file"
    _qa_eq "`b_parser'" "stata" "7 r(parser) is stata"
    _qa_eq "`b_pyrc'" "603" "7 r(python_rc) is Python's return code"
    _qa_eq "`b_count'" "4000" "7 every code written"
    _qa_has "`b_log'" "Python XML parser failed (r(603))" "7 the failure is reported"
    _qa_has "`b_log'" "Python not available" "7 not called 'not available'" absent
}

* ----------------------------------------------------------------------------
* Summary
* ----------------------------------------------------------------------------
di as result _newline "{hline 70}"
if (${QA_NFAIL} == 0) {
di as result "ALL SYNC-06 TESTS PASSED (skipped: ${QA_NSKIP})"
}
else {
di as error "SYNC-06 TESTS FAILED: ${QA_NFAIL} failure(s)"
}
di as result "{hline 70}"

do "_qa_verdict.do" test_sync_failure ${QA_NFAIL} ${QA_NSKIP}
if (${QA_NFAIL} != 0) exit 9
