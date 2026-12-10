*******************************************************************************
* _unicefdata_pyhelper_result
*! v 1.0.0   07Dec2026               by Joao Pedro Azevedo (UNICEF)
* Read the captured output of a Python helper that unicefdata_sync ran with
* -shell-, echo it, and say whether the helper failed and why (dev #223).
*
* -shell- gives Stata no exit code, so the output is the only evidence:
*   - a traceback ("Traceback (most recent call last)") is a failure. The
*     reason is its last exception line, and "No module named 'X'" becomes
*     "Python module X is not installed";
*   - a line starting "Error: " (how the helpers report an exception they
*     caught) is a failure;
*   - success() is text the helper prints only when it finished; if no line
*     carries it, the helper failed;
*   - outfile() is a file the helper must have written.
*
* Each line is echoed in compound quotes through macval(), so the quotes,
* backticks and dollar signs a traceback carries cannot break the display.
* They did: a traceback line `File "C:\..."' made -di- fail with "invalid
* name", which ended the step before its own check could report the error.
*
* Returns r(failed) (0/1), r(reason), r(match) (the line carrying success(),
* when found) and r(nlines).
*******************************************************************************

program define _unicefdata_pyhelper_result, rclass
    version 14.0
    syntax, OUTput(string) [SUCcess(string) OUTFILE(string) NOECHO]

    local nlines    0
    local traceback 0
    local module    ""
    local lastexc   ""
    local errline   ""
    local match     ""

    tempname fh
    capture file open `fh' using `"`output'"', read text
    if (_rc != 0) {
        return scalar failed = 1
        return local reason "the helper left no output"
        return local match ""
        return scalar nlines = 0
        exit
    }
    file read `fh' line
    while (r(eof) == 0) {
        local ++nlines
        if ("`noecho'" == "") di as text `"  `macval(line)'"'
        if (strpos(`"`macval(line)'"', "Traceback (most recent call last)") > 0) {
            local traceback 1
        }
        if (regexm(`"`macval(line)'"', "No module named '([^']+)'")) {
            local module = regexs(1)
        }
        if (regexm(`"`macval(line)'"', "^[A-Za-z_][A-Za-z0-9_.]*(Error|Exception): ")) {
            local lastexc `"`macval(line)'"'
        }
        if (regexm(`"`macval(line)'"', "^Error: ")) {
            local errline `"`macval(line)'"'
        }
        if (`"`success'"' != "" & `"`macval(match)'"' == "") {
            if (strpos(`"`macval(line)'"', `"`success'"') > 0) {
                local match `"`macval(line)'"'
            }
        }
        file read `fh' line
    }
    file close `fh'

    local failed 0
    local reason ""
    if (`traceback' | `"`macval(errline)'"' != "") {
        local failed 1
        if ("`module'" != "") {
            local reason "Python module `module' is not installed"
        }
        else if (`"`macval(lastexc)'"' != "") {
            local reason `"`macval(lastexc)'"'
        }
        else if (`"`macval(errline)'"' != "") {
            local reason `"`macval(errline)'"'
        }
        else {
            local reason "the helper printed a traceback"
        }
    }
    else if (`"`success'"' != "" & `"`macval(match)'"' == "") {
        local failed 1
        local reason `"the helper never printed "`success'""'
    }
    if (!`failed' & `"`outfile'"' != "") {
        capture confirm file `"`outfile'"'
        if (_rc != 0) {
            local failed 1
            local reason `"the helper wrote no `outfile'"'
        }
    }

    return scalar failed = `failed'
    return local reason `"`macval(reason)'"'
    return local match `"`macval(match)'"'
    return scalar nlines = `nlines'
end
