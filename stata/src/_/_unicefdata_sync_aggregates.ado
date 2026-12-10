*******************************************************************************
* _unicefdata_sync_aggregates.ado
*! v 1.0.0  23Oct2026               by Joao Pedro Azevedo (UNICEF)
* Re-fetch the shipped country-aggregates store into the installed PLUS/_/
* tree - the engine behind `unicefdata, sync(aggregates)' and
* `unicefdata_sync, aggregates'.
*
* The store is BUILT by the Python sync (python -m unicefdata.crm_client) from
* UNICEF DAPM's Country-and-Region-Metadata ETL; Stata does not rebuild it. Like
* sync(rdm), this target pulls the store the package ships, so an installed copy
* can pick up a newer vintage without reinstalling. Stata twin of R
* sync_country_aggregates() and Python sync_country_aggregates().
*
* Syntax:
*     _unicefdata_sync_aggregates [, from(source) verbose]
*
* from() accepts a checkout's stata/src directory, its _/ subdirectory, the
* YAML file itself, or an http(s) base URL. Default: the canonical raw GitHub
* tree. The fetched file is CHECKED before it replaces the installed copy
* (top-level aggregates: and countries: blocks, at least one aggregate, every
* record complete, and counts equal to the totals declared in _metadata), so a
* truncated download or an HTML error page never overwrites a good store
* (r(610)).
*
* Stored results:
*     r(total_aggregates)     aggregates in the new store
*     r(total_countries)      countries in the new store
*     r(previous_aggregates)  aggregates in the replaced copy (. if none)
*     r(target)               installed path written
*     r(source)               file the store was read from
*     r(synced_at)            the store's _metadata synced_at stamp
*******************************************************************************

program define _unicefdata_sync_aggregates, rclass
    version 14.0

    syntax [, FROM(string) VERBOSE]

    local fname "_unicefdata_country_aggregates.yaml"
    if (`"`from'"' == "") {
        local from "https://raw.githubusercontent.com/unicef-drp/unicefData/main/stata/src"
    }

    * ------------------------------------------------------------------
    * Resolve the source file
    * ------------------------------------------------------------------
    local remote = regexm(`"`from'"', "^https?://")
    local src ""
    if (`remote') {
        local base = regexr(`"`from'"', "/+$", "")
        * accept both .../stata/src and .../stata/src/_
        if (regexm("`base'", "/_$")) local src "`base'/`fname'"
        else                         local src "`base'/_/`fname'"
    }
    else {
        local f = subinstr(`"`from'"', "\", "/", .)
        local f = regexr("`f'", "/+$", "")
        if (regexm("`f'", "\.yaml$")) {
            local src "`f'"
        }
        else {
            capture confirm file "`f'/_/`fname'"
            if (_rc == 0) local src "`f'/_/`fname'"
            else {
                capture confirm file "`f'/`fname'"
                if (_rc == 0) local src "`f'/`fname'"
            }
        }
        if ("`src'" == "") {
            di as error `"sync(aggregates): no `fname' under `from'"'
            di as text  "  Pass a checkout's stata/src directory, its _/ subdirectory, or the file itself."
            exit 601
        }
        capture confirm file "`src'"
        if (_rc != 0) {
            di as error "sync(aggregates): `src' not found"
            exit 601
        }
    }
    if ("`verbose'" != "") di as text "Fetching country-aggregates store from: " as result "`src'"

    * ------------------------------------------------------------------
    * Fetch into a temporary file
    * ------------------------------------------------------------------
    tempfile tmp
    capture quietly copy "`src'" "`tmp'", replace
    if (_rc != 0) {
        di as error "sync(aggregates): could not fetch `src' (rc=`=_rc')"
        di as text  "  Check the connection, or point at a checkout: unicefdata_sync, aggregates from(<path-to>/stata/src)"
        exit 601
    }

    * ------------------------------------------------------------------
    * Validate before replacing anything
    * ------------------------------------------------------------------
    _uagg_sync_count "`tmp'"
    local n_agg  = r(n_aggregates)
    local n_ctry = r(n_countries)
    local n_bad  = r(n_incomplete)
    local n_mem  = r(n_memberships)
    local n_mbr  = r(n_members)
    local d_agg  = r(declared_aggregates)
    local d_ctry = r(declared_countries)
    local d_mem  = r(declared_memberships)
    local stamp  "`r(synced_at)'"
    if (`n_agg' == 0 | `n_ctry' == 0) {
        di as error "sync(aggregates): the fetched file is not a country-aggregates store"
        di as text  "  (expected non-empty aggregates: and countries: blocks; got `n_agg' aggregates, `n_ctry' countries)"
        di as text  "  The installed copy was left untouched."
        exit 610
    }
    * Completeness: a store cut off mid-file still has both blocks. Every
    * record must carry its members:/memberships: line, and the parsed counts
    * must equal the totals the builder declares in _metadata.
    local why ""
    if (`n_bad' > 0) {
        local why "`n_bad' record(s) lack their members: or memberships: line"
    }
    else if (`d_agg' == . | `d_ctry' == . | `d_mem' == .) {
        local why "_metadata does not declare total_aggregates, total_countries and total_memberships"
    }
    else if (`n_agg' != `d_agg' | `n_ctry' != `d_ctry') {
        local why "parsed `n_agg' aggregates and `n_ctry' countries; _metadata declares `d_agg' and `d_ctry'"
    }
    else if (`n_mem' != `d_mem' | `n_mbr' != `d_mem') {
        local why "parsed `n_mem' country memberships and `n_mbr' aggregate members; _metadata declares `d_mem'"
    }
    if ("`why'" != "") {
        di as error "sync(aggregates): the fetched store is incomplete"
        di as text  "  (`why')"
        di as text  "  The installed copy was left untouched."
        exit 610
    }

    * ------------------------------------------------------------------
    * Replace the installed copy
    * ------------------------------------------------------------------
    local plusdir : sysdir PLUS
    local targetdir "`plusdir'_"
    capture mkdir "`targetdir'"
    local target "`targetdir'/`fname'"

    local previous = .
    capture confirm file "`target'"
    if (_rc == 0) {
        _uagg_sync_count "`target'"
        local previous = r(n_aggregates)
    }

    * quietly: on a first install copy prints "(file ... not found)", which
    * reads like a failure
    quietly copy "`tmp'" "`target'", replace

    di as text "sync(aggregates): " as result "`n_agg'" as text " aggregates, " ///
        as result "`n_ctry'" as text " countries (synced `stamp') -> `target'"
    if (`previous' != . & `previous' > `n_agg') {
        di as text "  WARNING: fewer aggregates than the replaced copy (`previous')"
    }

    return scalar total_aggregates    = `n_agg'
    return scalar total_countries     = `n_ctry'
    return scalar previous_aggregates = `previous'
    return local  target    "`target'"
    return local  source    "`src'"
    return local  synced_at "`stamp'"
end


*******************************************************************************
* Count the 2-space keys under aggregates: and countries:, check that every
* record carries its members:/memberships: line, count the codes on those
* lines, and read synced_at and the declared totals from _metadata. Mata, so
* values never pass through a macro expression.
*******************************************************************************

program define _uagg_sync_count, rclass
    version 14.0
    args fname
    mata: _uagg_sync_count_m(st_local("fname"))
    return scalar n_aggregates         = `_n_agg'
    return scalar n_countries          = `_n_ctry'
    return scalar n_incomplete         = `_n_bad'
    return scalar n_memberships        = `_n_mem'
    return scalar n_members            = `_n_mbr'
    return scalar declared_aggregates  = `_d_agg'
    return scalar declared_countries   = `_d_ctry'
    return scalar declared_memberships = `_d_mem'
    return local  synced_at            "`_stamp'"
end

capture mata: mata drop _uagg_sync_count_m()
capture mata: mata drop _uagg_sync_ncodes()

mata:

// Number of space-separated codes in a members:/memberships: value
real scalar _uagg_sync_ncodes(string scalar v)
{
    v = strtrim(v)
    if (v == "" | v == "''" | v == char(34) + char(34)) return(0)
    return(cols(tokens(v)))
}

void _uagg_sync_count_m(string scalar fname)
{
    real scalar   fh, n, section, nagg, nctry, nbad, nmem, nmbr
    real scalar   dagg, dctry, dmem, open, has
    string scalar line, t, stamp, want

    nagg = 0
    nctry = 0
    nbad = 0
    nmem = 0
    nmbr = 0
    dagg = .
    dctry = .
    dmem = .
    open = 0
    has = 0
    stamp = ""
    section = 0
    st_local("_n_agg", "0")
    st_local("_n_ctry", "0")
    st_local("_n_bad", "0")
    st_local("_n_mem", "0")
    st_local("_n_mbr", "0")
    st_local("_d_agg", ".")
    st_local("_d_ctry", ".")
    st_local("_d_mem", ".")
    st_local("_stamp", "")

    fh = _fopen(fname, "r")
    if (fh < 0) return

    while ((line = fget(fh)) != J(0, 0, "")) {
        n = strlen(line)
        if (n > 0 & substr(line, n, 1) == char(13)) line = substr(line, 1, n - 1)
        if (strtrim(line) == "") continue
        if (substr(line, 1, 1) != " ") {
            // a new top-level block closes the open record
            if (open & !has) nbad++
            open = 0
            t = strtrim(line)
            if (t == "_metadata:")       section = 3
            else if (t == "aggregates:") section = 1
            else if (t == "countries:")  section = 2
            else                         section = 0
            continue
        }
        t = strtrim(line)
        if (substr(line, 1, 2) == "  " & substr(line, 3, 1) != " ") {
            if ((section == 1 | section == 2) & strpos(t, ":") > 1) {
                if (open & !has) nbad++
                open = 1
                has = 0
                if (section == 1) nagg++
                else              nctry++
            }
            else if (section == 3) {
                if (substr(t, 1, 10) == "synced_at:") {
                    stamp = strtrim(substr(t, 11, .))
                    stamp = subinstr(stamp, "'", "")
                    stamp = subinstr(stamp, char(34), "")
                }
                else if (substr(t, 1, 17) == "total_aggregates:")  dagg  = strtoreal(strtrim(substr(t, 18, .)))
                else if (substr(t, 1, 16) == "total_countries:")   dctry = strtoreal(strtrim(substr(t, 17, .)))
                else if (substr(t, 1, 18) == "total_memberships:") dmem  = strtoreal(strtrim(substr(t, 19, .)))
            }
        }
        else if (open & substr(line, 1, 4) == "    " & substr(line, 5, 1) != " ") {
            want = (section == 1 ? "members:" : "memberships:")
            if (substr(t, 1, strlen(want)) == want) {
                has = 1
                if (section == 1) nmbr = nmbr + _uagg_sync_ncodes(substr(t, strlen(want) + 1, .))
                else              nmem = nmem + _uagg_sync_ncodes(substr(t, strlen(want) + 1, .))
            }
        }
    }
    fclose(fh)
    if (open & !has) nbad++

    st_local("_n_agg", strofreal(nagg))
    st_local("_n_ctry", strofreal(nctry))
    st_local("_n_bad", strofreal(nbad))
    st_local("_n_mem", strofreal(nmem))
    st_local("_n_mbr", strofreal(nmbr))
    st_local("_d_agg", strofreal(dagg))
    st_local("_d_ctry", strofreal(dctry))
    st_local("_d_mem", strofreal(dmem))
    st_local("_stamp", stamp)
}

end
