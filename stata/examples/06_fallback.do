*' # 06 Dataflow fallback
*'
*' Indicators whose data sit in a dataflow other than the one their prefix suggests are still found.

run _setup.do

local years "2015:2024"

*' ## The five tests
*'
*' Each test prints OK (rows), EMPTY (no rows) or FAIL (an error).

capture program drop check
program define check, rclass
    args rc
    if (`rc' != 0) {
        display "FAIL (error r(`rc'))"
        return scalar ok = 0
        return scalar failed = 1
    }
    else if (_N == 0) {
        display "EMPTY (no rows)"
        return scalar ok = 0
        return scalar failed = 0
    }
    else {
        display "OK (" _N " rows)"
        return scalar ok = 1
        return scalar failed = 0
    }
end

local returned 0
local failed 0

*' Test 1: CME_MRY0T4. Under-five mortality for Afghanistan, Albania and the United States.

capture noisily unicefdata, indicator(CME_MRY0T4) countries(AFG ALB USA) year(`years') clear
local rc = _rc
check `rc'
local returned = `returned' + r(ok)
local failed = `failed' + r(failed)
if (`rc' == 0) save_csv 06_test1_mortality

*' Test 2: NT_ANT_HAZ_NE2_MOD. Stunting for Afghanistan, Albania and the United States.

capture noisily unicefdata, indicator(NT_ANT_HAZ_NE2_MOD) countries(AFG ALB USA) year(`years') clear
local rc = _rc
check `rc'
local returned = `returned' + r(ok)
local failed = `failed' + r(failed)
if (`rc' == 0) save_csv 06_test2_stunting

*' Test 3: ED_CR_L1_UIS_MOD. Primary completion rate for Afghanistan, Albania and the United States.

capture noisily unicefdata, indicator(ED_CR_L1_UIS_MOD) countries(AFG ALB USA) year(`years') clear
local rc = _rc
check `rc'
local returned = `returned' + r(ok)
local failed = `failed' + r(failed)
if (`rc' == 0) save_csv 06_test3_education

*' Test 4: PT_F_20-24_MRD_U18_TND. Child marriage for Afghanistan and Albania.

capture noisily unicefdata, indicator(PT_F_20-24_MRD_U18_TND) countries(AFG ALB) year(`years') clear
local rc = _rc
check `rc'
local returned = `returned' + r(ok)
local failed = `failed' + r(failed)
if (`rc' == 0) save_csv 06_test4_child_marriage

*' Test 5: PT_F_PS-SX_V_PTNR_12MNTH. Intimate partner violence for Afghanistan and Albania.

capture noisily unicefdata, indicator(PT_F_PS-SX_V_PTNR_12MNTH) countries(AFG ALB) year(`years') clear
local rc = _rc
check `rc'
local returned = `returned' + r(ok)
local failed = `failed' + r(failed)
if (`rc' == 0) save_csv 06_test5_violence

*' ## Summary

display "`returned' of 5 returned data"

* An error is a failure; an empty result is not. All five tests have
* printed, so the example now stops if any fetch failed.
if (`failed' > 0) {
    display as error "`failed' of 5 fetches failed"
    exit 459
}
