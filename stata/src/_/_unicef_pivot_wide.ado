*******************************************************************************
* _unicef_pivot_wide.ado
*! v 1.0.0   14Dec2026               by Joao Pedro Azevedo (UNICEF)
* unicefdata's wide formats (plan step W3; #476), as Python's _pivot_wide and
* R's base-R pivot (plan steps W1, W2; docs/ARCHITECTURE.md section 5.1).
*******************************************************************************
*
* Turns the long result in memory, with the names unicefdata returns (iso3,
* country, geo_type, period, indicator, value, the dimensions, data_source,
* the attributes, the country columns), into a wide format of the spec
* (returns.modes):
*   wide             one column per year: yr2015; a monthly period yr2015_917
*                    (three decimals, the point an underscore: a Stata name
*                    holds no dot; Python names it with the period itself,
*                    R y and the period; JP, 14 Dec 2026)
*   wide_indicators  one column per indicator, also for one indicator
*   wide_dimensions  one column per pivot value: value_<code> for one pivot
*                    dimension, the codes joined by _ for several
* A column name is the text made a Stata name (strtoname: a character a name
* cannot hold becomes _, a leading digit gets one, 32 characters at most);
* its variable label is the text itself.
*
* The id columns: iso3, country, geo_type; then period (wide_indicators,
* wide_dimensions), indicator (wide_dimensions; wide when several), the
* country columns; then each disaggregation dimension with more than one
* value (wide, wide_indicators) or every dimension present and not pivoted
* (wide_dimensions); then data_source where two sources share a cell. An id
* column with no value is dropped. Rows sort by the id columns, missing
* first. No wide format merges observations:
*   - a row with no value fills no cell;
*   - rows the same in every column the layout keeps (the id columns, the
*     cell, the value) are one observation and fill their cell once;
*   - any other two rows for one cell: r(198), naming the cells (up to 5)
*     and the columns they differ in, the data left as they came;
*   - a row with no cell (no period in wide, no code in a pivot dimension)
*     cannot be placed: left out, with a note;
*   - two sources in one cell (#476): the row group, one row of the layout,
*     splits by source. data_source becomes an id column right after the
*     dimensions; every row of a group with such a cell carries its source,
*     the other groups an empty one. data_source is never a wide dimension.
* An empty result keeps the format's id columns (GET-F05).
*
* The dimensions are the served dataflow's (dims(), lower case), then the
* spec's dimensions group and the other series-key dimensions, never an
* attribute or a core column.
*
* Syntax:
*   _unicef_pivot_wide, format(wide|wide_indicators|wide_dimensions)
*       [pivot(dims) indicators(codes) dims(names) checkonly]
*   format(wide_attributes) is format(wide_dimensions). pivot() takes the
*   canonical names (wealth_quintile, maternal_edu_lvl, disability_status,
*   education_level) or unicefdata's option names (wealth, maternal_edu,
*   disability, education); "all" pivots every dimension with more than one
*   value (unicefdata's bare wide_attributes). indicators(): the codes
*   requested (wide adds indicator when several). A requested code with no
*   rows has no column, as in Python and R.
*   checkonly: only the checks that need no rows (unicefdata runs them before
*   any request).
* Returns: r(format), r(pivot), r(ids) (the id columns, in order), r(note)
*   (the note on rows left out, for a caller whose output is quiet).
* Errors: r(198), the spec's invalid_request: wide_dimensions with no pivot,
*   an attribute or a core column in pivot, a pivot dimension the result
*   lacks, two observations for one cell, two cells with one column name.
*******************************************************************************

program define _unicef_pivot_wide, rclass
    version 14
    syntax , FORMAT(string) [PIVOT(string) INDicators(string) DIMS(string) CHECKonly]

    local format = lower(strtrim(`"`format'"'))
    if ("`format'" == "wide_attributes") local format "wide_dimensions"
    if (!inlist("`format'", "wide", "wide_indicators", "wide_dimensions")) {
        noi di as error `"`format' is not a wide format: use wide, wide_indicators or wide_dimensions()."'
        exit 198
    }

    * The pivot dimensions, by their canonical names (spec args.pivot)
    local piv ""
    if ("`format'" == "wide_dimensions") {
        local _notdims "iso3 country period geo_type indicator indicator_name value unit unit_name unit_measure lower_bound upper_bound obs_status obs_status_name data_source data_source_priority ref_period country_notes time_detail current_age obs_conf obs_footnote series_footnote source_link coverage_time ref_area time_period"
        local _bad ""
        foreach p in `=lower(subinstr(`"`pivot'"', ",", " ", .))' {
            if ("`p'" == "wealth") local p "wealth_quintile"
            if inlist("`p'", "maternal_edu", "maternal", "matedu") local p "maternal_edu_lvl"
            if ("`p'" == "disability") local p "disability_status"
            if ("`p'" == "education") local p "education_level"
            if (`: list p in _notdims' | substr("`p'", -5, .) == "_name") {
                local _bad "`_bad' `p'"
                continue
            }
            if (!`: list p in piv') local piv "`piv' `p'"
        }
        local piv = strtrim("`piv'")
        local _bad = strtrim("`_bad'")
        if ("`_bad'" != "") {
            noi di as error "wide_dimensions(`_bad'): not a disaggregation dimension. wide_dimensions() pivots dimensions (sex, age, wealth, ...), not attributes or the observation's own columns."
            exit 198
        }
        if ("`piv'" == "") {
            noi di as error "wide_dimensions() needs the dimension(s) to turn into columns, e.g. wide_dimensions(sex) or wide_dimensions(sex wealth)."
            exit 198
        }
        if ("`piv'" != "all" & `: list posof "all" in piv') {
            noi di as error "wide_dimensions(`piv'): all pivots every dimension with more than one value; name no other."
            exit 198
        }
    }
    return local format "`format'"
    return local pivot "`piv'"
    if ("`checkonly'" != "") exit

    local ftext = cond("`format'" == "wide_dimensions", "wide_dimensions(`piv')", "`format'")

    * Several indicators: requested, or in the data
    local _iu : list uniq indicators
    local several = (`: word count `_iu'' > 1)
    capture confirm string variable indicator, exact
    if (_rc == 0 & !`several' & _N > 0) {
        _unicef_pw_nvals indicator
        if (`_pw_n' > 1) local several 1
    }

    if (_N == 0) {
        _unicef_pw_empty, format(`format') several(`several')
        return local ids "`_pw_ids'"
        exit
    }

    * The dimensions present: the served dataflow's, then the spec's group
    * and the other series-key dimensions (Python _WIDE_KNOWN_DIMS)
    local known "sex age wealth_quintile residence maternal_edu_lvl education_level disability_status head_of_house ethnic_group sch_type number_chld hcf_type ref_area_dest sub_domain n_correct survey_id reporting_lvl freq_coll"
    local notdims "iso3 country period geo_type indicator indicator_name value unit unit_name unit_measure lower_bound upper_bound obs_status obs_status_name data_source data_source_priority ref_period country_notes time_detail current_age obs_conf obs_footnote series_footnote source_link coverage_time ref_area time_period"
    local wdims ""
    foreach d in `=lower(`"`dims'"')' `known' {
        if (`: list d in wdims' | `: list d in notdims' | substr("`d'", -5, .) == "_name") continue
        capture confirm variable `d', exact
        if (_rc == 0) local wdims "`wdims' `d'"
    }
    local head ""
    foreach v in iso3 country geo_type {
        capture confirm variable `v', exact
        if (_rc == 0) local head "`head' `v'"
    }
    local meta ""
    foreach v in region region_code reporting_region reporting_region_code programme_region programme_region_code income_group income_group_code continent wb_region wb_region_code who_region who_region_code sids ldc lldc {
        capture confirm variable `v', exact
        if (_rc == 0) local meta "`meta' `v'"
    }
    * withval: dimensions with a value; split: with more than one (on every
    * row, as Python's _apply_format)
    local withval ""
    local split ""
    foreach d of local wdims {
        _unicef_pw_nvals `d'
        if (`_pw_n' > 0) local withval "`withval' `d'"
        if (`_pw_n' > 1) local split "`split' `d'"
    }

    preserve
    tempvar cell
    if ("`format'" == "wide") {
        capture confirm numeric variable period, exact
        if (_rc) {
            restore
            noi di as error "wide: the data have no numeric period."
            exit 198
        }
        local ids "`head' `meta'"
        capture confirm variable indicator, exact
        if (`several' & _rc == 0) local ids "`ids' indicator"
        local ids "`ids' `split'"
        local cname "period"
        quietly gen double `cell' = period
    }
    else if ("`format'" == "wide_indicators") {
        local ids "`head' period `meta' `split'"
        local cname "indicator"
        quietly gen `cell' = indicator
    }
    else {
        if ("`piv'" == "all") {
            local piv = strtrim("`split'")
            if ("`piv'" == "") {
                restore
                noi di as error "wide_attributes: no dimension of the result has more than one value; name the dimension(s) to pivot, e.g. wide_dimensions(sex)."
                exit 198
            }
            local ftext "wide_dimensions(`piv')"
        }
        local absent : list piv - withval
        if ("`absent'" != "") {
            local _have = subinstr(strtrim("`withval'"), " ", ", ", .)
            if ("`_have'" == "") local _have "none"
            local absent = subinstr(strtrim("`absent'"), " ", ", ", .)
            restore
            noi di as error "wide_dimensions(`piv'): `absent': not a dimension of the result (its dimensions: `_have')."
            exit 198
        }
        local rest : list withval - piv
        local ids "`head' period indicator `meta' `rest'"
        local cname "column"
        local _np : word count `piv'
        local _expr ""
        local _cond ""
        foreach p of local piv {
            capture confirm string variable `p', exact
            if (_rc == 0) local _pe `"`p'"'
            else local _pe `"cond(missing(`p'), "", strofreal(`p', "%18.0g"))"'
            if (`"`_expr'"' == "") {
                local _expr `"`_pe'"'
                local _cond `"`_pe' != """'
            }
            else {
                local _expr `"`_expr' + "_" + `_pe'"'
                local _cond `"`_cond' & `_pe' != """'
            }
        }
        if (`_np' == 1) local _expr `"("value_" + `_expr')"'
        quietly gen `cell' = `_expr' if `_cond'
    }

    * A row with no value fills no cell; a row with no cell is left out
    quietly drop if missing(value)
    capture confirm numeric variable `cell'
    if (_rc == 0) quietly count if missing(`cell')
    else quietly count if `cell' == ""
    if (r(N) > 0) {
        local _what = cond("`format'" == "wide", "period", cond("`format'" == "wide_indicators", "indicator", "code in a pivot dimension"))
        local _note "Note: `ftext': `r(N)' row(s) with no `_what' cannot be placed in a column and are left out; the long format returns them."
        noi di as text "`_note'"
        capture confirm numeric variable `cell'
        if (_rc == 0) quietly drop if missing(`cell')
        else quietly drop if `cell' == ""
    }
    if (_N == 0) {
        restore, not
        _unicef_pw_empty, format(`format') several(`several')
        return local ids "`_pw_ids'"
        return local note "`_note'"
        exit
    }

    * An id column with no value is dropped
    local _ids ""
    foreach v of local ids {
        if (`: list v in _ids') continue
        capture confirm variable `v', exact
        if (_rc) continue
        _unicef_pw_nvals `v'
        if (`_pw_n' > 0) local _ids "`_ids' `v'"
    }
    local ids = strtrim("`_ids'")

    * Two sources in one cell: the row group splits by source (#476 D2, D8)
    capture confirm string variable data_source, exact
    if (_rc == 0) {
        tempvar grp tag nsrc tie
        quietly duplicates drop `ids' `cell' value data_source, force
        quietly egen long `grp' = group(`ids'), missing
        quietly bysort `grp' `cell' data_source: gen byte `tag' = (_n == 1)
        quietly by `grp' `cell': egen long `nsrc' = total(`tag')
        quietly bysort `grp': egen byte `tie' = max(`nsrc' > 1)
        quietly count if `tie'
        if (r(N) > 0) {
            quietly replace data_source = "" if !`tie'
            local ids "`ids' data_source"
        }
        drop `grp' `tag' `nsrc' `tie'
    }

    * The same observation twice fills its cell once; two others are an error
    quietly duplicates drop `ids' `cell' value, force
    tempvar dup
    quietly duplicates tag `ids' `cell', gen(`dup')
    quietly count if `dup' > 0
    if (r(N) > 0) {
        local quiet "country geo_type `meta'"
        tempvar g obs t
        quietly keep if `dup' > 0
        sort `ids' `cell', stable
        quietly egen long `g' = group(`ids' `cell'), missing
        quietly summarize `g', meanonly
        local ng = r(max)
        quietly gen long `obs' = _n
        local cells ""
        forvalues k = 1/`=min(5, `ng')' {
            quietly summarize `obs' if `g' == `k', meanonly
            local i = r(min)
            local item ""
            foreach v of local ids {
                if (`: list v in quiet') continue
                capture confirm string variable `v', exact
                if (_rc == 0) local x = `v'[`i']
                else if (missing(`v'[`i'])) local x ""
                else if ("`v'" == "period") {
                    _unicef_pw_period `=`v'[`i']'
                    local x "`_pw_p'"
                }
                else local x = strofreal(`v'[`i'], "%18.0g")
                if (`"`x'"' == "") continue
                local item = cond(`"`item'"' == "", `"`v'=`x'"', `"`item', `v'=`x'"')
            }
            capture confirm numeric variable `cell'
            if (_rc == 0) {
                _unicef_pw_period `=`cell'[`i']'
                local x "`_pw_p'"
            }
            else local x = `cell'[`i']
            local item = cond(`"`item'"' == "", `"`cname'=`x'"', `"`item', `cname'=`x'"')
            local cells = cond(`"`cells'"' == "", `"`item'"', `"`cells'; `item'"')
        }
        * The columns the first clashing pair differ in
        quietly keep if `g' == 1
        local differ ""
        foreach v of varlist _all {
            if (inlist("`v'", "value", "`cell'", "`dup'", "`g'", "`obs'", "`t'")) continue
            capture drop `t'
            quietly bysort `v': gen byte `t' = (_n == 1)
            quietly count if `t'
            if (r(N) > 1) local differ = cond("`differ'" == "", "`v'", "`differ', `v'")
        }
        local msg `"`ftext' cannot hold these rows without merging two observations into one cell: `cells'"'
        if (`ng' > 5) local msg `"`msg'; and `=`ng' - 5' more"'
        if ("`differ'" != "") local msg `"`msg'. They differ in `differ'"'
        local msg `"`msg'. The long format returns them all."'
        restore
        noi di as error `"`msg'"'
        exit 198
    }

    * The column names: one per cell, unique
    tempvar name tagc ncell
    if ("`format'" == "wide") {
        quietly gen `name' = "yr" + cond(abs(`cell' - round(`cell')) < 1e-9, strtrim(string(round(`cell'), "%14.0f")), subinstr(strtrim(string(`cell', "%14.3f")), ".", "_", 1))
    }
    else quietly gen `name' = strtoname(`cell')
    quietly bysort `name' `cell': gen byte `tagc' = (_n == 1)
    quietly by `name': egen long `ncell' = total(`tagc')
    quietly count if `ncell' > 1
    if (r(N) > 0) {
        quietly levelsof `name' if `ncell' > 1, local(_dupn) clean
        restore
        noi di as error "`ftext': two cells would make the same column `: word 1 of `_dupn''; the long format returns them."
        exit 198
    }

    * One row per id combination, one column per cell
    tempvar j row obs jf
    quietly egen long `j' = group(`cell')
    quietly summarize `j', meanonly
    local K = r(max)
    sort `j', stable
    quietly gen long `obs' = _n
    quietly by `j': gen byte `jf' = (_n == 1)
    forvalues k = 1/`K' {
        quietly summarize `obs' if `j' == `k', meanonly
        local i = r(min)
        local nm`k' = `name'[`i']
        if (`: list nm`k' in ids') {
            restore
            noi di as error "`ftext': a cell would make the column `nm`k'', the name of an id column; the long format returns it."
            exit 198
        }
        capture confirm numeric variable `cell'
        if (_rc == 0) {
            _unicef_pw_period `=`cell'[`i']'
            local lb`k' "`_pw_p'"
        }
        else local lb`k' = `cell'[`i']
    }
    quietly egen long `row' = group(`ids'), missing
    keep `row' `ids' `j' value
    quietly reshape wide value, i(`row') j(`j')
    forvalues k = 1/`K' {
        rename value`k' __pw_v`k'
    }
    forvalues k = 1/`K' {
        rename __pw_v`k' `nm`k''
        label variable `nm`k'' `"`lb`k''"'
    }
    * No column for a requested indicator with no rows, as in Python and R:
    * failed_indicators and the partial status name it (#467)
    * reshape's own record (ReS_*, __Xij*, __JVarLab): these data were not
    * made by reshape wide, and reshape would read them
    local _chars : char _dta[]
    foreach _c of local _chars {
        if (substr("`_c'", 1, 4) == "ReS_" | substr("`_c'", 1, 5) == "__Xij" | "`_c'" == "__JVarLab") char _dta[`_c']
    }

    * Rows in id order, missing first (spec comparison)
    local sortv ""
    local mtemps ""
    foreach v of local ids {
        capture confirm numeric variable `v', exact
        if (_rc == 0) {
            tempvar m
            quietly gen byte `m' = !missing(`v')
            local sortv "`sortv' `m' `v'"
            local mtemps "`mtemps' `m'"
        }
        else local sortv "`sortv' `v'"
    }
    sort `sortv', stable
    drop `row' `mtemps'
    order `ids'
    restore, not
    return local ids "`ids'"
    return local note "`_note'"
end

* The number of distinct values of a variable, missing and "" not counted
program define _unicef_pw_nvals
    args v
    tempvar t
    capture confirm string variable `v', exact
    if (_rc == 0) quietly bysort `v': gen byte `t' = (_n == 1 & `v' != "")
    else quietly bysort `v': gen byte `t' = (_n == 1 & !missing(`v'))
    quietly count if `t'
    c_local _pw_n = r(N)
end

* A period as the messages write it: 2016, 2015.917 (Python _fmt_period)
program define _unicef_pw_period
    args p
    local x = strtrim(string(`p', "%14.3f"))
    while (substr("`x'", -1, 1) == "0") {
        local x = substr("`x'", 1, length("`x'") - 1)
    }
    if (substr("`x'", -1, 1) == ".") local x = substr("`x'", 1, length("`x'") - 1)
    c_local _pw_p "`x'"
end

* An empty result in a wide format: the format's id columns (GET-F05)
program define _unicef_pw_empty
    syntax , FORMAT(string) SEVERAL(integer)
    local ids "iso3 country geo_type"
    if ("`format'" != "wide") local ids "`ids' period"
    if ("`format'" == "wide_dimensions" | ("`format'" == "wide" & `several')) local ids "`ids' indicator"
    foreach v of local ids {
        capture confirm variable `v', exact
        if (_rc == 0) continue
        if ("`v'" == "period") quietly gen double period = .
        else if ("`v'" == "geo_type") quietly gen byte geo_type = .
        else quietly gen str1 `v' = ""
    }
    keep `ids'
    order `ids'
    c_local _pw_ids "`ids'"
end
