*******************************************************************************
* _qa_verdict.do
*! v 1.0.0  19Aug2026               by Joao Pedro Azevedo (UNICEF)
* Write a machine-readable QA verdict for one suite.
*
* Usage:
*     do "_qa_verdict.do" <suite> <nfail> [<nskip>]
*
* e.g. do "_qa_verdict.do" test_pass3d ${QA_NFAIL} 0
*
* WHY THIS EXISTS
* ---------------
* Scraping the log for a sentinel string does NOT work, and the failure is not
* theoretical - it was reproduced by forcing one assertion false in
* test_pass3d.do and running the suite:
*
*     r(<n>); error lines .................. 0
*     grep "ALL PASS-3D TESTS PASSED" ...... TRUE   <- reported PASS
*     truth, same log, line 802 ............ "PASS-3D TESTS FAILED: 1 failure(s)"
*
* Stata's `do` echoes source text, so the sentinel string reaches the log twice
* before it is ever printed: once from the header comment, and once from the
* command line of the `if` branch that did NOT execute. Echoed lines carry a
* "." or ">" prefix and real output starts at column 0, so an ANCHORED pattern
* ("^ALL .*PASSED") happens to survive - but nothing enforces that anchoring,
* and a reader cannot tell the two apart at a glance.
*
* The error scrape is no safer on its own. Stata batch mode always exits 0, and
* a failure path built on `di as error` sets no return code at all, so a suite
* can fail with zero r(<n>); lines in its log.
*
* A FILE cannot be echoed. Only execution writes one. That is the whole idea:
* the verdict below exists if and only if the summary block actually ran, and
* its contents are computed from the failure counter rather than printed from a
* literal. Read the file, never the log.
*
* Consumed by: check_qa_results.py (the gate)
*
* NOTE: this writes into qa/_results/, which is gitignored. It never touches the
* package tree - unlike run_tests.do's SYNC tests, which regenerate metadata in
* stata/src/_ and can silently revert a reconciliation.
*******************************************************************************

args _suite _nfail _nskip

if ("`_nskip'" == "") local _nskip 0
if ("`_suite'" == "") local _suite "unknown"
if ("`_nfail'" == "") local _nfail 999

capture mkdir "_results"

local _verdict = cond(`_nfail' == 0, "PASS", "FAIL")

tempname _vfh
capture file close `_vfh'
file open `_vfh' using "_results/`_suite'.result", write replace text
file write `_vfh' "suite=`_suite'" _n
file write `_vfh' "nfail=`_nfail'" _n
file write `_vfh' "nskip=`_nskip'" _n
file write `_vfh' "verdict=`_verdict'" _n
* The ids of the failed tests, when the suite keeps them (run_tests.do's
* global failed_tests), so a reader can tell WHICH tests failed from this
* file alone, not from a history written later (dev #223).
local _failed : subinstr global failed_tests " " "", all
if ("`_failed'" != "") file write `_vfh' "failed=`_failed'" _n

* Fixture staleness, set by REGR-01 when the baselines still match but UNICEF
* has published a revision since they were captured. Advisory only: it never
* changes `_verdict', and run_qa.py --release is what turns it into a gate.
local _adv = 0
capture local _adv = $qa_advisory_n
if ("`_adv'" == "" | "`_adv'" == ".") local _adv = 0
file write `_vfh' "advisory=`_adv'" _n
if (`_adv' > 0) file write `_vfh' "advisory_msg=$qa_advisory_msg" _n

file close `_vfh'

di as text "  QA verdict -> _results/`_suite'.result  (verdict=" as result "`_verdict'" ///
    as text ", nfail=" as result "`_nfail'" as text ", nskip=" as result "`_nskip'" as text ")"
