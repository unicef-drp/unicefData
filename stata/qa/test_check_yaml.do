/*******************************************************************************
* test_check_yaml.do - ENV-06: _unicefdata_check_yaml never installs an older
*                      yaml and fails when none meets the minimum (#422)
*
* WHY THIS EXISTS
* ---------------
* _unicefdata_check_yaml 1.0.0 ran -ssc install yaml, replace- first and called
* any install a success, without checking the version it brought. SSC serves
* yaml 1.9.2, so with minversion(3.0.1) a user on yaml 3.0.0 was moved to
* 1.9.2, with no error, and the indicator parse ran on it.
*
* Asserted here (ENV-06), each case with its own sandboxed PLUS and PERSONAL,
* and fake yaml packages in local folders as the sources (no network):
*   ok        yaml 3.0.1 already found: nothing installed, r(needed_install) 0
*   nodown    yaml 3.0.0 found, the only source has 1.9.2: r(601), and the
*             3.0.0 in PLUS is left as it was (the #422 failure)
*   next      the same, with a 3.0.1 source after the 1.9.2 one: installs
*             3.0.1 from the second source
*   missing   no yaml at all: installs 3.0.1
*   shadow    a stale yaml.ado 1.9.2 in PERSONAL, before PLUS on the adopath:
*             the install into PLUS does not help, so r(601), and the error
*             names the PERSONAL file
*   unread    a source that cannot be read: skipped, r(601), no crash
*   pin       unicefdata ships no yaml (#455): src/y is gone, the pin in
*             _unicefdata_check_yaml (the release it installs) is at least
*             the 3.0.1 the indicator parser asks for, and the parser asks
*             for 3.0.1
*
* Offline. Writes only into qa/_synctmp/ (gitignored); never the package tree.
*
* Run from stata/qa in batch mode:
*   "D:\Program Files\Stata17\StataMP-64.exe" /e do test_check_yaml.do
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

* _cy_fakepkg <dir> <version>: a yaml package in <dir> whose yaml.ado is
* stamped <version>, laid out as GitHub's src/ (yaml.pkg, y/yaml.ado)
capture program drop _cy_fakepkg
program define _cy_fakepkg
    args dir ver
    capture mkdir "`dir'"
    capture mkdir "`dir'/y"
    tempname fh
    file open `fh' using "`dir'/yaml.pkg", write text replace
    file write `fh' "v 3" _n
    file write `fh' "d fake yaml `ver' for test_check_yaml.do" _n
    file write `fh' "f y/yaml.ado" _n
    file close `fh'
    file open `fh' using "`dir'/stata.toc", write text replace
    file write `fh' "v 3" _n
    file write `fh' "p yaml fake yaml `ver'" _n
    file close `fh'
    _cy_fakeado "`dir'/y/yaml.ado" "`ver'"
end

* _cy_fakeado <file> <version>: a yaml.ado stamped <version>
capture program drop _cy_fakeado
program define _cy_fakeado
    args file ver
    tempname fh
    file open `fh' using "`file'", write text replace
    file write `fh' "*! v `ver'  fake yaml for test_check_yaml.do" _n
    file write `fh' "program define yaml" _n
    file write `fh' "end" _n
    file close `fh'
end

* _cy_sandbox <dir>: empty PLUS and PERSONAL under <dir>, and point Stata's
* PLUS, PERSONAL, SITE and OLDPLACE there, so no installed yaml is found
capture program drop _cy_sandbox
program define _cy_sandbox
    args dir
    capture mkdir "`dir'"
    foreach d in plus personal site old {
        capture mkdir "`dir'/`d'"
        capture mkdir "`dir'/`d'/y"
        capture erase "`dir'/`d'/y/yaml.ado"
        capture erase "`dir'/`d'/yaml.ado"
        capture erase "`dir'/`d'/stata.trk"
    }
    sysdir set PLUS "`dir'/plus/"
    sysdir set PERSONAL "`dir'/personal/"
    sysdir set SITE "`dir'/site/"
    sysdir set OLDPLACE "`dir'/old/"
end

* _cy_ver <file>: the version stamped in a yaml.ado, in r(version)
capture program drop _cy_ver
program define _cy_ver, rclass
    args file
    local v ""
    tempname fh
    capture file open `fh' using `"`file'"', read text
    if (_rc == 0) {
        * the first *! line with a version, as the check reads it
        file read `fh' line
        while (r(eof) == 0 & "`v'" == "") {
            if regexm(`"`line'"', "^\*!.*v[ ]*([0-9]+\.[0-9]+\.[0-9]+)") local v = regexs(1)
            file read `fh' line
        }
        file close `fh'
    }
    return local version "`v'"
end

capture confirm file "../src/_/_unicefdata_check_yaml.ado"
if (_rc != 0) {
    di as error "test_check_yaml.do must be run from the stata/qa directory"
    exit 601
}
local qadir = c(pwd)
local qadir = subinstr("`qadir'", "\", "/", .)
local srcdir "`qadir'/../src"
local tmpdir "`qadir'/_synctmp/check_yaml"
capture mkdir "`qadir'/_synctmp"
capture mkdir "`tmpdir'"

di as result "=== ENV-06: _unicefdata_check_yaml (#422) ==="

* The checkout's check, not an installed copy. Only src/_ goes on the
* adopath, as the rest of the package is not needed here.
adopath ++ "`srcdir'/_"
capture findfile _unicefdata_check_yaml.ado
local fn = subinstr(`"`r(fn)'"', "\", "/", .)
_qa_eq "`fn'" "`srcdir'/_/_unicefdata_check_yaml.ado" "0 the checkout's _unicefdata_check_yaml is used"

* Fake sources
local s192 "`tmpdir'/src_192"
local s300 "`tmpdir'/src_300"
local s301 "`tmpdir'/src_301"
_cy_fakepkg "`s192'" "1.9.2"
_cy_fakepkg "`s300'" "3.0.0"
_cy_fakepkg "`s301'" "3.0.1"

* ----------------------------------------------------------------------------
* ok: 3.0.1 already found
* ----------------------------------------------------------------------------
local sb "`tmpdir'/ok"
_cy_sandbox "`sb'"
quietly net install yaml, from("`s301'") replace force
capture noisily _unicefdata_check_yaml, minversion(3.0.1) sources("`s192'")
_qa_eq "`=_rc'" "0" "ok: rc 0"
_qa_eq "`r(version)'" "3.0.1" "ok: r(version) 3.0.1"
_qa_eq "`=r(needed_install)'" "0" "ok: nothing installed"

* ----------------------------------------------------------------------------
* nodown: 3.0.0 found, the only source has 1.9.2 (the #422 scenario)
* ----------------------------------------------------------------------------
local sb "`tmpdir'/nodown"
_cy_sandbox "`sb'"
quietly net install yaml, from("`s300'") replace force
capture noisily _unicefdata_check_yaml, minversion(3.0.1) sources("`s192'")
_qa_eq "`=_rc'" "601" "nodown: r(601), not success"
_cy_ver "`sb'/plus/y/yaml.ado"
_qa_eq "`r(version)'" "3.0.0" "nodown: yaml 3.0.0 in PLUS not replaced by 1.9.2"

* ----------------------------------------------------------------------------
* next: 1.9.2 skipped, 3.0.1 from the next source
* ----------------------------------------------------------------------------
local sb "`tmpdir'/next"
_cy_sandbox "`sb'"
quietly net install yaml, from("`s300'") replace force
capture noisily _unicefdata_check_yaml, minversion(3.0.1) sources("`s192'" "`s301'")
_qa_eq "`=_rc'" "0" "next: rc 0"
_qa_eq "`r(version)'" "3.0.1" "next: r(version) 3.0.1"
_qa_eq "`r(source)'" "`s301'" "next: r(source) is the 3.0.1 source"
_qa_eq "`=r(needed_install)'" "1" "next: r(needed_install) 1"
_cy_ver "`sb'/plus/y/yaml.ado"
_qa_eq "`r(version)'" "3.0.1" "next: PLUS now holds 3.0.1"

* ----------------------------------------------------------------------------
* missing: no yaml at all
* ----------------------------------------------------------------------------
local sb "`tmpdir'/missing"
_cy_sandbox "`sb'"
capture findfile yaml.ado
_qa_eq "`=_rc'" "601" "missing: no yaml.ado on the sandboxed adopath"
capture noisily _unicefdata_check_yaml, minversion(3.0.1) sources("`s301'")
_qa_eq "`=_rc'" "0" "missing: rc 0"
_qa_eq "`r(version)'" "3.0.1" "missing: r(version) 3.0.1"

* ----------------------------------------------------------------------------
* shadow: a stale yaml.ado in PERSONAL comes before PLUS
* ----------------------------------------------------------------------------
local sb "`tmpdir'/shadow"
_cy_sandbox "`sb'"
_cy_fakeado "`sb'/personal/yaml.ado" "1.9.2"
local lg "`tmpdir'/shadow.log"
capture log close _cy
quietly log using "`lg'", text replace name(_cy)
capture noisily _unicefdata_check_yaml, minversion(3.0.1) sources("`s301'")
local rc = _rc
quietly log close _cy
_qa_eq "`rc'" "601" "shadow: r(601)"
_qa_has "`lg'" "`sb'/personal/yaml.ado" "shadow: the error names the PERSONAL copy"
_qa_has "`lg'" "Remove or update that copy" "shadow: the error says what to do"

* ----------------------------------------------------------------------------
* unread: a source that cannot be read
* ----------------------------------------------------------------------------
local sb "`tmpdir'/unread"
_cy_sandbox "`sb'"
capture noisily _unicefdata_check_yaml, minversion(3.0.1) sources("`tmpdir'/no_such_source")
_qa_eq "`=_rc'" "601" "unread: r(601)"
capture findfile yaml.ado
_qa_eq "`=_rc'" "601" "unread: nothing installed"

* ----------------------------------------------------------------------------
* pin: unicefdata ships no yaml (#455), the release the check installs is at
* least the 3.0.1 the indicator parser asks for, and the parser asks for it
* ----------------------------------------------------------------------------
capture confirm file "`srcdir'/y/yaml.ado"
_qa_eq "`=_rc'" "601" "pin: src/y/yaml.ado is gone (yaml is a dependency, #455)"
local pin ""
tempname pfh
file open `pfh' using "`srcdir'/_/_unicefdata_check_yaml.ado", read text
file read `pfh' line
while (r(eof) == 0 & "`pin'" == "") {
    if regexm(`"`line'"', `"^[ ]*local pin "([0-9]+)\.([0-9]+)\.([0-9]+)""') {
        local pin = regexs(1) + "." + regexs(2) + "." + regexs(3)
        local pin_n = 1e6*real(regexs(1)) + 1e3*real(regexs(2)) + real(regexs(3))
    }
    file read `pfh' line
}
file close `pfh'
_qa_eq "`=("`pin'" != "")'" "1" "pin: the check has a pin (v`pin')"
_qa_eq "`=(0`pin_n' >= 3000001)'" "1" "pin: the pin v`pin' is at least 3.0.1"
_qa_has "`srcdir'/_/__unicef_parse_ind_yaml_v2.ado" "_unicefdata_check_yaml, minversion(3.0.1)" "pin: the indicator parser asks for yaml 3.0.1"

* The fake packages go: scripts/check_versions.py --check-consistency reads
* every .pkg and .toc under stata/, ignored folders included
foreach d in "`s192'" "`s300'" "`s301'" {
    capture erase "`d'/yaml.pkg"
    capture erase "`d'/stata.toc"
    capture erase "`d'/y/yaml.ado"
}

* ----------------------------------------------------------------------------
* Summary
* ----------------------------------------------------------------------------
di as result _newline "{hline 70}"
if (${QA_NFAIL} == 0) {
di as result "ALL ENV-06 TESTS PASSED (skipped: ${QA_NSKIP})"
}
else {
di as error "ENV-06 TESTS FAILED: ${QA_NFAIL} failure(s)"
}
di as result "{hline 70}"

do "_qa_verdict.do" test_check_yaml ${QA_NFAIL} ${QA_NSKIP}
if (${QA_NFAIL} != 0) exit 9
