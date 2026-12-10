*******************************************************************************
* spike_d1.do - D1 spike: read three SDMX-ML fixtures in Mata, time it, and
* write the results for compare.py
*
*   do spike_d1.do <out_dir>
*
* Run from stata/qa/spikes/d1_mata_xml. For each fixture: slurp, parse and
* extract (timed separately), then write mata_<name>_{codes,texts,
* components}.tsv into <out_dir> and report the texts with invalid UTF-8.
* Five timed repetitions; the median is reported. Writes <out_dir>/
* spike_d1_result.txt.
*******************************************************************************
version 14.0
clear all
set more off
args out
if ("`out'" == "") local out "."
local out = subinstr("`out'", "\", "/", .)
local fx "../../../../tests/fixtures/xml_full"

do uxml_lib.do

tempname rf
file open `rf' using "`out'/spike_d1_result.txt", write text replace
file write `rf' "stata=`c(stata_version)' flavor=`c(flavor)' mp=`c(MP)' processors=`c(processors)'" _n

foreach pair in "CL_UNICEF_INDICATOR codelist_CL_UNICEF_INDICATOR" ///
                "CL_COUNTRY codelist_CL_COUNTRY" "CME_dsd dataflow_CME_dsd" {
    gettoken name file : pair
    local file = strtrim("`file'")
    local fn "`fx'/`file'.xml"
    mata: _t = J(5, 3, .)
    forvalues r = 1/5 {
        timer clear
        timer on 1
        mata: _s = uxml_slurp(st_local("fn"))
        timer off 1
        timer on 2
        mata: _x = uxml_parse(_s)
        timer off 2
        timer on 3
        mata: _C = J(0, 0, ""); _T = J(0, 0, ""); _K = J(0, 0, "")
        mata: uxml_codes(_x, _C, _T); uxml_components(_x, _K)
        timer off 3
        quietly timer list
        mata: _t[`r', .] = (st_numscalar("r(t1)"), st_numscalar("r(t2)"), st_numscalar("r(t3)"))
    }
    mata: _m = (sort(_t[., 1], 1)[3], sort(_t[., 2], 1)[3], sort(_t[., 3], 1)[3])
    mata: _bad = uxml_write(_C, _T, _K, st_local("out") + "/mata_" + st_local("name"))
    mata: st_local("line", sprintf("%s bytes=%g elements=%g codes=%g texts=%g components=%g invalid_utf8=%g read=%5.3f parse=%5.3f extract=%5.3f total=%5.3f", ///
        st_local("name"), strlen(_s), rows(_x.name), rows(_C), rows(_T), rows(_K), _bad, _m[1], _m[2], _m[3], sum(_m)))
    di as result "`line'"
    file write `rf' "`line'" _n
}
file close `rf'
exit, clear STATA
