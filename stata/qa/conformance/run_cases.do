*! Stata runner for the spec's conformance cases (plan step A2, layer L2).
*
* scripts/conformance.py writes the calls (one per distinct request, already in
* Stata's spelling) and runs this file in batch mode; this file only makes the
* calls and writes what came back. All checking happens in
* scripts/conformance.py, so the three languages are judged by one
* implementation.
*
*   stata /e do run_cases.do CALLS.txt OUTDIR ROOT
*
* CALLS.txt: one call per line, "<id><TAB><options of unicefdata>". ROOT is
* the repository root: the package is installed from ROOT/stata into a sandbox
* PLUS folder under the working folder, as stata/qa/run_tests.do does, so the
* code under test is this checkout's and the user's ado folder is not written.
* For each call the runner writes into OUTDIR:
*
*   <id>.csv   the data as returned (variables in their order; doubles with 15
*              significant digits; values, not value labels)
*   <id>.json  the outcome: ok or error (with its kind: rc 677 not_found, 198
*              invalid_request), query_status, and every r() macro and scalar
*              (the envelope as far as Stata returns one today)
*   <id>.log   what the call printed (its notes are the warning texts)
*
* and, at the end, _done.json. Stata batch always exits 0, so these files are
* the only signal (see stata/qa/run_qa.py).

version 16
args calls outdir root
clear all
set more off
set linesize 255

local calls  = subinstr(`"`calls'"', "\", "/", .)
local outdir = subinstr(`"`outdir'"', "\", "/", .)
local root   = subinstr(`"`root'"', "\", "/", .)

* ---------------------------------------------------------------------------
* The sandbox (see run_tests.do): install this checkout, not the user's copy.
local plusdir = subinstr("`c(pwd)'", "\", "/", .) + "/_plus"
capture mkdir "`plusdir'"
mata: st_local("_plusok", strofreal(direxists(st_local("plusdir"))))
if (`_plusok' != 1) {
    di as error "cannot create the install sandbox at `plusdir'"
    exit 693
}
sysdir set PLUS "`plusdir'/"
capture noisily net install unicefdata, from("`root'/stata") replace
if (_rc) {
    di as error "net install failed into the sandbox (rc=`=_rc')"
    exit _rc
}
discard
capture noisily _unicefdata_setup, replace quiet from("`root'/stata/src")
if (_rc) {
    di as error "_unicefdata_setup failed into the sandbox (rc=`=_rc')"
    exit _rc
}
discard

* ---------------------------------------------------------------------------
mata:
string scalar cf_str(string scalar s)
{
    s = subinstr(s, char(92), char(92) + char(92))
    s = subinstr(s, char(34), char(92) + char(34))
    s = subinstr(s, char(9), " ")
    s = subinstr(s, char(13), " ")
    s = subinstr(s, char(10), " ")
    return(char(34) + s + char(34))
}

string scalar cf_num(real scalar x)
{
    if (missing(x)) return("null")
    return(strtrim(sprintf("%21.15g", x)))
}

// Writes <id>.json from the current r(); call it straight after unicefdata.
void cf_json(string scalar path, string scalar id, real scalar rc)
{
    real scalar fh, i
    string scalar kind, line, sep
    string rowvector mac, sca, vars

    if (rc == 0) kind = ""
    else if (rc == 677) kind = "not_found"
    else if (rc == 198) kind = "invalid_request"
    else kind = "other"

    mac = st_dir("r()", "macro", "*")'
    sca = st_dir("r()", "numscalar", "*")'
    vars = J(1, 0, "")
    if (rc == 0) for (i = 1; i <= st_nvar(); i++) vars = vars, st_varname(i)

    if (fileexists(path)) unlink(path)
    fh = fopen(path, "w")
    fput(fh, "{")
    fput(fh, `"  "call": "' + cf_str(id) + ",")
    fput(fh, `"  "language": "stata","')
    fput(fh, `"  "outcome": "' + (rc == 0 ? `""ok""' : `""error""') + ",")
    fput(fh, `"  "rc": "' + strofreal(rc) + ",")
    if (rc != 0) {
        fput(fh, `"  "error_kind": "' + cf_str(kind) + ",")
        fput(fh, `"  "error_class": "' + cf_str("r(" + strofreal(rc) + ")") + ",")
    }
    fput(fh, `"  "query_status": "' + (st_global("r(query_status)") == "" ? "null" : cf_str(st_global("r(query_status)"))) + ",")
    if (rc == 0) {
        fput(fh, `"  "n_rows": "' + strofreal(st_nobs()) + ",")
        line = `"  "columns": ["'
        sep = ""
        for (i = 1; i <= cols(vars); i++) {
            line = line + sep + cf_str(vars[i])
            sep = ", "
        }
        fput(fh, line + "],")
    }
    fput(fh, `"  "warnings_text": [],"')
    line = `"  "envelope": {"'
    sep = ""
    for (i = 1; i <= cols(mac); i++) {
        line = line + sep + cf_str(mac[i]) + ": " + cf_str(st_global("r(" + mac[i] + ")"))
        sep = ", "
    }
    for (i = 1; i <= cols(sca); i++) {
        line = line + sep + cf_str(sca[i]) + ": " + cf_num(st_numscalar("r(" + sca[i] + ")"))
        sep = ", "
    }
    fput(fh, line + "}")
    fput(fh, "}")
    fclose(fh)
}
end

* ---------------------------------------------------------------------------
tempname fh
file open `fh' using `"`calls'"', read text
local tab = char(9)
local n 0
local n_ok 0
local n_err 0
file read `fh' line
while (r(eof) == 0) {
    if (`"`macval(line)'"' != "") {
        local ++n
        local p = strpos(`"`macval(line)'"', "`tab'")
        local id = substr(`"`macval(line)'"', 1, `p' - 1)
        local opts = substr(`"`macval(line)'"', `p' + 1, .)
        clear
        capture log close cfcall
        quietly log using "`outdir'/`id'.log", text replace name(cfcall)
        capture noisily unicefdata, `opts' clear
        local rc = _rc
        mata: cf_json("`outdir'/`id'.json", "`id'", `rc')
        quietly log close cfcall
        if (`rc' == 0) {
            local ++n_ok
            * doubles with 15 significant digits; values, not labels
            foreach v of varlist _all {
                capture confirm numeric variable `v'
                if (_rc == 0) {
                    local t : type `v'
                    if inlist("`t'", "double", "float") format `v' %24.15g
                }
            }
            if (_N > 0) {
                quietly export delimited using "`outdir'/`id'.csv", nolabel datafmt replace
            }
            else {
                * export delimited needs observations: write the header only
                tempname hf
                file open `hf' using "`outdir'/`id'.csv", write text replace
                local hdr ""
                foreach v of varlist _all {
                    local hdr = cond("`hdr'" == "", "`v'", "`hdr',`v'")
                }
                file write `hf' "`hdr'" _n
                file close `hf'
            }
        }
        else local ++n_err
        di as text "[`n'] `id' rc=`rc'"
    }
    file read `fh' line
}
file close `fh'

tempname dh
file open `dh' using "`outdir'/_done.json", write text replace
file write `dh' `"{"language": "stata", "calls": `n', "counts": {"ok": `n_ok', "error": `n_err'}}"' _n
file close `dh'
exit, clear
