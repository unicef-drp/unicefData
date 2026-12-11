* _setup.do - run first by every example (run _setup.do), from stata/examples.
*
* 1. Installs unicefdata from this repository into a sandbox PLUS folder,
*    stata/examples/_plus (gitignored), so the examples use the code in this
*    checkout and your own installed copy is never touched. sysdir is
*    session-scoped: only this Stata session is affected.
* 2. Defines save_csv <name>, which writes the data in memory to
*    validation/data/stata/<name>.csv for scripts/compare_examples.py.

version 14
set more off
set linesize 120

* Where are we? The examples run from stata/examples.
local here = subinstr("`c(pwd)'", "\", "/", .)
local n = length("`here'")
if (substr("`here'", `n' - 14, 15) != "/stata/examples") {
    display as error "Run the examples from stata/examples; the working directory is `here'"
    exit 601
}
local statadir = substr("`here'", 1, `n' - 9)
local repo     = substr("`here'", 1, `n' - 15)

* Install into the sandbox.
local plusdir "`here'/_plus"
capture mkdir "`plusdir'"
sysdir set PLUS "`plusdir'/"
capture net install unicefdata, from("`statadir'") replace
if (_rc == 602) {
    * r(602): a file of an earlier install is in the way. Uninstall, retry.
    capture ado uninstall unicefdata, from("`plusdir'")
    capture net install unicefdata, from("`statadir'") replace
}
if (_rc != 0) {
    local rc = _rc
    display as error "net install into `plusdir' failed (r(`rc')); delete that folder and run again"
    exit `rc'
}
discard

* The dataflow schemas are not in the package manifest: install them, and the
* rest of the metadata, from this same checkout.
capture _unicefdata_setup, replace quiet from("`statadir'/src")
if (_rc != 0) {
    local rc = _rc
    display as error "_unicefdata_setup into `plusdir' failed (r(`rc'))"
    exit `rc'
}
discard

* The command that runs must be the one just installed.
quietly findfile unicefdata.ado
local found = subinstr("`r(fn)'", "\", "/", .)
if (strpos("`found'", "`plusdir'/") != 1) {
    display as error "unicefdata resolves to `found', not to the sandbox `plusdir'"
    exit 601
}

* Output folders.
capture mkdir "`repo'/validation"
capture mkdir "`repo'/validation/data"
capture mkdir "`repo'/validation/data/stata"
capture mkdir "`here'/output"
capture mkdir "`here'/output/figures"
global UNICEFDATA_EXAMPLES_CSV "`repo'/validation/data/stata"

* save_csv <name>: the data in memory to validation/data/stata/<name>.csv
capture program drop save_csv
program define save_csv
    args name
    if ("`name'" == "") {
        display as error "save_csv needs a name"
        exit 198
    }
    quietly export delimited using "$UNICEFDATA_EXAMPLES_CSV/`name'.csv", replace
    display as text "Saved validation/data/stata/`name'.csv (" _N " rows)"
end
