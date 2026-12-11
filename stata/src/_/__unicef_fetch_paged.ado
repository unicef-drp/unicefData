*! v 0.3.0  08Dec2026               by Joao Pedro Azevedo (UNICEF)
program define __unicef_fetch_paged, rclass
    version 11
    /*
        Purpose: Fetch SDMX CSV from UNICEF API with automatic paging
        Inputs (options):
            key(str)         - The whole data key, used as given (get_sdmx's,
                               country included; #209)
            indicator(str)   - Or: indicator code, or dot-separated path segment (e.g., .CME_MRY0T4._T)
            dataflow(str)    - Dataflow ID (e.g., CME)
            agency(str)      - Agency (default UNICEF)
            version(str)     - SDMX version (default 1.0)
            startyear(str)   - Start period (YYYY)
            endyear(str)     - End period (YYYY)
            pagesize(int)    - Count per page (default 100000)
            labels(str)      - id, both or none (default id), as get_sdmx's
                               labels() (#274: it was always id here)
            verbose          - Print progress
        Output: In memory dataset with concatenated pages
    */
    syntax , DATAFLOW(str) [ KEY(str) INDICator(str) AGency(str) VERsion(str) STARTYear(str) ENDYear(str) PAGESIze(int 100000) LABels(str) VERBOSE ]
    if (`"`key'`indicator'"' == "") {
        di as error "__unicef_fetch_paged: key() or indicator() is required"
        exit 198
    }

    local base "https://sdmx.data.unicef.org/ws/public/sdmxapi/rest"
    * $UNICEFDATA_BASE_URL overrides it, for QA only, as in get_sdmx (ERR-09).
    if (`"$UNICEFDATA_BASE_URL"' != "") local base `"$UNICEFDATA_BASE_URL"'
    local ver = cond("`version'"=="", "1.0", "`version'")
    local agy = cond("`agency'"=="", "UNICEF", "`agency'")

    /* Build indicator path: if user passed raw segment starting with '.' keep it; else prepend and suffix dots */
    /* Special case: "all" means bulk download — pass through as-is (SDMX REST standard: /all) */
    local indicator_seg ""
    if (`"`key'"' != "") {
        local indicator_seg "`key'"
    }
    else if (lower("`indicator'") == "all") {
        local indicator_seg "all"
    }
    else if (substr("`indicator'",1,1) == ".") {
        local indicator_seg "`indicator'"
    }
    else {
        local indicator_upper = upper("`indicator'")
        * The code goes where the schema puts INDICATOR (#226): ".CODE." for
        * a REF_AREA.INDICATOR dataflow, "..CODE." where it is third
        * (EDUCATION_FLS_SUBNATIONAL, MG_FLOW, HAZARD_*). No schema: ".CODE."
        local seg_lead "."
        capture __unicef_get_indicator_filters, dataflow("`dataflow'")
        if (_rc == 0) {
            local ipos = r(indicator_position)
            capture confirm number `ipos'
            if (_rc == 0) {
                if (`ipos' >= 1) local seg_lead = "." * (`ipos' - 1)
            }
        }
        local indicator_seg "`seg_lead'`indicator_upper'."
    }

    /* Compose relative path and common query */
    local relpath "data/`agy',`dataflow',`ver'/`indicator_seg'"
    local lab = cond("`labels'" == "", "id", "`labels'")
    local baseurl "`base'/`relpath'?format=csv&labels=`lab'"
    if ("`startyear'" != "") local baseurl "`baseurl'&startPeriod=`startyear'"
    if ("`endyear'"   != "") local baseurl "`baseurl'&endPeriod=`endyear'"

    tempname fh
    tempfile pagefile allfile
    clear

    local page 0
    local total 0
    local stop 0

    while (`stop' == 0) {
        /* Build page URL */
        local startidx = `page' * `pagesize'
        local url "`baseurl'&startIndex=`startidx'&count=`pagesize'"
        if ("`verbose'" != "") noi di as text "Fetching page " as res `page'+1 " ..."
        if ("`verbose'" != "") noi di as text "  Page URL: `url'"

        /* Import directly from URL; capture empty pages. Quietly: a 404
           (r(601), "file not found") printed "could not open url" for a
           request the caller answers itself. The first page's code is
           returned (r(first_rc)), so get_sdmx does not retry a 404. */
        capture import delimited using "`url'", clear varnames(1) stringcols(_all) encoding("UTF-8")
        if (`page' == 0) local first_rc = _rc
        if (_rc) {
            /* If HTTP 404 or other error yields no data, stop */
            local stop 1
            continue
        }
        /* If zero observations, stop */
        quietly count
        local page_n = r(N)
        if (`page_n' == 0) {
            local stop 1
            continue
        }

        /* The API ignores startIndex and count (6 Dec 2026: count=10 for
           MG_FLOW, BGD, returned all 808 rows). Every page was the whole
           result, so a result of pagesize rows or more was fetched for ever
           (MG_FLOW: 184,336 rows; #226). A page with more rows than asked is
           the whole result (below). A page of exactly pagesize rows that is
           the same as the first is the server repeating itself: stop, and
           do not append it. */
        if (`page_n' == `pagesize') {
            quietly datasignature
            if (`page' == 0) local first_sig "`r(datasignature)'"
            else if ("`r(datasignature)'" == "`first_sig'") {
                local stop 1
                continue
            }
        }

        /* Append to accumulator */
        tempname cur
        tempfile curfile
        quietly save "`curfile'", replace
        if (`total' == 0) {
            quietly save "`allfile'", replace
        }
        else {
            use "`allfile'", clear
            append using "`curfile'"
            quietly save "`allfile'", replace
        }

        local total = `total' + `page_n'
        if (`page_n' != `pagesize') local stop 1
        local page = `page' + 1
    }

    /* Load accumulated data if any */
    capture confirm file "`allfile'"
    if (_rc==0) {
        use "`allfile'", clear
    }
    else {
        clear
    }

    /* A country filter here never applied: it tested REF_AREA, and the
       import lower-cases names (#209). The country is in the key instead. */

    return scalar N = _N
    return scalar first_rc = cond("`first_rc'" == "", 0, 0`first_rc')
end
