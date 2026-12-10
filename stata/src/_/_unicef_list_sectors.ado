*******************************************************************************
* _unicef_list_sectors.ado
*! v 1.0.0  04Sep2026               by Joao Pedro Azevedo (UNICEF)
*
* Sector view - backs "unicefdata, sectors".  The level ABOVE the indicator:
* which sectors have indicators, and how many, with each name a link into
* "unicefdata search, sector(...)" so the count opens the table it summarises.
*
* Reads the CARD STORE (_unicefdata_indicators.yaml) - the same file search,
* info() and describe read, and the only one carrying `sector'.  NOT
* _unicefdata_indicators_metadata.yaml, which is the SDMX codelist (urn,
* dataflows, dimensions) and has no sector at all; _unicef_load_indicators_cache
* loads that one, which is why it is not reused here.
*
* Offline by construction: one streaming pass in Mata, no network, no macro
* interpolation of file content (quote-safe), same as _unicef_card_search.
*
* THE UNSECTORED BUCKET IS SHOWN AND NOT LINKED.  186 of 738 indicators carry
* no sector; a browse level that silently omitted a quarter of the archive
* would misreport the thing it exists to summarise.  It cannot be linked
* either: sector() is a substring match and this package's rule is that a
* supplied filter normalising to nothing matches ZERO rows, so there is no
* spelling for "sector is empty".  Giving Stata a nosector option would make a
* filter that Python's search_indicators() and R's unicefSearch() do not have,
* and the filter layer is deliberately shared - so the row stays honest and
* unlinked until that filter exists in all three.
*
* Returns r(n_indicators), r(n_sectors), r(n_unsectored), r(sectors).
*******************************************************************************

program define _unicef_list_sectors, rclass
    version 14.0

    syntax [, METApath(string) ]

    quietly {

        *-----------------------------------------------------------------------
        * Locate the card store (same resolution order as _unicef_card_search)
        *-----------------------------------------------------------------------
        if ("`metapath'" == "") {
            capture findfile _unicef_list_sectors.ado
            if (_rc == 0) {
                local ado_dir = subinstr("`r(fn)'", "\", "/", .)
                local ado_dir = subinstr("`ado_dir'", "_unicef_list_sectors.ado", "", .)
                local metapath "`ado_dir'"
            }
            if ("`metapath'" == "") | (!fileexists("`metapath'_unicefdata_indicators.yaml")) {
                local metapath "`c(sysdir_plus)'_/"
            }
        }

        local ind_yaml "`metapath'_unicefdata_indicators.yaml"
        if (!fileexists("`ind_yaml'")) {
            local ind_yaml "`c(sysdir_plus)'_/_unicefdata_indicators.yaml"
        }
        capture confirm file "`ind_yaml'"
        if (_rc != 0) {
            noi di as err "Enriched indicators metadata not found at: `ind_yaml'"
            noi di as text "Run {stata unicefdata_sync} to download metadata."
            exit 601
        }

        local n_indicators 0
        local n_sectors    0
        local n_unsectored 0
        local sectors ""

        mata: _unicef_sectors_run(st_local("ind_yaml"))

    } // end quietly

    noi di ""
    noi di as text "{hline}"
    noi di as text " Indicator sectors"
    noi di as text "{hline}"
    noi mata: _unicef_sectors_print(`n_sectors')
    noi di as text "{hline}"
    noi di as text " Total: " as result `n_indicators' as text " indicators; " ///
        as result `n_sectors' as text " sectors; " ///
        as result `n_unsectored' as text " carry no sector"
    noi di as text "{hline}"

    return local sectors      `"`sectors'"'
    return scalar n_unsectored = `n_unsectored'
    return scalar n_sectors    = `n_sectors'
    return scalar n_indicators = `n_indicators'
end

capture mata: mata drop _unicef_sectors_quotelist()
capture mata: mata drop _unicef_sectors_unquote()
capture mata: mata drop _unicef_sectors_flush()
capture mata: mata drop _unicef_sectors_run()
capture mata: mata drop _unicef_sectors_print()

mata:

// Join names into a macro list that survives tokenisation: each element in
// double quotes, so a multi-word sector stays one element.
string scalar _unicef_sectors_quotelist(string colvector nm)
{
    real scalar   i, n
    string scalar q, s

    q = char(34)
    s = ""
    n = length(nm)
    for (i = 1; i <= n; i++) {
        s = s + (i > 1 ? " " : "") + q + nm[i] + q
    }
    return(s)
}

// Strip surrounding YAML quotes and normalise null to empty.  Deliberately
// NOT _unicef_search_unquote: that one lives in _unicef_card_search.ado, and
// "unicefdata, sectors" must work in a session where search has never run.
string scalar _unicef_sectors_unquote(string scalar v0)
{
    string scalar v
    real scalar   L

    v = strtrim(v0)
    if (v == "null" | v == "~") return("")
    L = strlen(v)
    if (L >= 2) {
        if ((substr(v, 1, 1) == char(34) & substr(v, L, 1) == char(34)) |
            (substr(v, 1, 1) == char(39) & substr(v, L, 1) == char(39)))
            v = substr(v, 2, L - 2)
    }
    return(strtrim(v))
}

// ---------------------------------------------------------------------------
// One streaming pass over the card store, tallying `sector'.
//
// Structure walked (identical to _unicef_search_run's): a non-indented line
// opens or closes the "indicators:" mapping, a 2-space key starts a new
// indicator, deeper lines are its fields.  Tallying one field needs none of
// the filtering machinery, so this stays a short function rather than a
// refactor of a regression-tested 160-line one.
// ---------------------------------------------------------------------------
void _unicef_sectors_run(string scalar indfile)
{
    real scalar      fh, L, nind, nunsec, inmap, i, n, p
    real colvector   ord
    string scalar    line, trimmed, cur, sec, key, val
    transmorphic     A
    string colvector keys, nm, sortkey
    real colvector   cnt

    A      = asarray_create("string", 1)
    nind   = 0
    nunsec = 0
    inmap  = 0
    cur    = ""
    sec    = ""

    fh = fopen(indfile, "r")
    while ((line = fget(fh)) != J(0, 0, "")) {
        L = strlen(line)
        if (L > 0 & substr(line, L, 1) == char(13)) line = substr(line, 1, L - 1)
        if (line == "") continue

        // a non-indented line opens or closes the indicators: mapping
        if (substr(line, 1, 1) != " ") {
            if (inmap & cur != "") _unicef_sectors_flush(A, sec, nind, nunsec)
            inmap = (strtrim(line) == "indicators:")
            cur   = ""
            sec   = ""
            continue
        }
        if (!inmap) continue

        // 2-space key, not deeper: a new indicator closes the previous one
        if (substr(line, 1, 2) == "  " & substr(line, 3, 1) != " ") {
            if (cur != "") _unicef_sectors_flush(A, sec, nind, nunsec)
            trimmed = strtrim(line)
            cur = subinstr(trimmed, ":", "", 1)
            sec = ""
            continue
        }

        if (cur == "") continue
        trimmed = strtrim(line)
        p = strpos(trimmed, ":")
        if (p == 0) continue
        key = strtrim(substr(trimmed, 1, p - 1))
        if (key != "sector") continue
        val = _unicef_sectors_unquote(strtrim(substr(trimmed, p + 1, .)))
        sec = val
    }
    if (inmap & cur != "") _unicef_sectors_flush(A, sec, nind, nunsec)
    fclose(fh)

    // ORDER IS DETERMINISTIC, count descending then name ascending.  Two
    // sectors tie today (Child poverty and Maternal, child and newborn health,
    // 42 each), so relying on the hash order of asarray - or on a sort being
    // stable - would let the table reorder itself between runs and break any
    // test that reads a row by position.
    keys = asarray_keys(A)
    n    = length(keys)
    nm      = J(n, 1, "")
    cnt     = J(n, 1, 0)
    sortkey = J(n, 1, "")
    for (i = 1; i <= n; i++) {
        nm[i]      = keys[i]
        cnt[i]     = asarray(A, keys[i])
        sortkey[i] = sprintf("%09.0f", 999999999 - cnt[i]) + "|" + nm[i]
    }
    if (n > 0) {
        ord = order(sortkey, 1)
        nm  = nm[ord]
        cnt = cnt[ord]
    }

    // hand the ordered table to Stata for printing
    for (i = 1; i <= n; i++) {
        st_local("_sec_name"  + strofreal(i), nm[i])
        st_local("_sec_count" + strofreal(i), strofreal(cnt[i]))
    }
    st_local("n_indicators", strofreal(nind))
    st_local("n_sectors",    strofreal(n))
    st_local("n_unsectored", strofreal(nunsec))
    // EACH SECTOR QUOTED. invtokens() joined them with spaces, and 11 of the
    // 15 names contain one - "Child protection and development" arrived as
    // four tokens, so the return value could not be walked. Quoting makes
    // -foreach s of local sectors- and -tokenize- give back the same 15
    // strings that were printed.
    st_local("sectors",      _unicef_sectors_quotelist(nm))
}

// Close one indicator: count it, and credit its sector (or the unsectored
// bucket).  Passed by reference so the caller's running totals advance.
void _unicef_sectors_flush(transmorphic A, string scalar sec,
                           real scalar nind, real scalar nunsec)
{
    nind = nind + 1
    if (sec == "") {
        nunsec = nunsec + 1
        return
    }
    asarray(A, sec, (asarray_contains(A, sec) ? asarray(A, sec) : 0) + 1)
}

// ---------------------------------------------------------------------------
// The table.  A sector NAME is the link, matching _unicef_list_dataflows
// (which links the dataflow id, not its count) - consistency inside this
// package beats consistency with any other one, and the name is the larger
// click target.
//
// The command carries the FULL sector, never the ellipsised label: a click on
// a truncated name would filter on a prefix matching more than the row it was
// read from.  Compound quotes keep a multi-word sector as one argument, and
// the link uses the UNQUOTED {stata cmd:label} form because {stata "..."} ends
// at the first inner double quote.
// ---------------------------------------------------------------------------
void _unicef_sectors_print(real scalar nsec)
{
    real scalar   i, wsec, cntv, nind
    string scalar q, nm, lbl, cell, cmd

    q    = char(34)
    wsec = 38
    nind = strtoreal(st_local("n_indicators"))

    // Headers sit over their own fields: Count is printed %7.0f and Pct as
    // %6.1f plus a per-cent sign, so both are 7 columns wide and the labels
    // are right-aligned into 7 as well ("Count" -> 2 pad, "Pct" -> 4).
    printf("{txt}  {ul:Sector}%s  {ul:Count}    {ul:Pct}\n",
           sprintf("%" + strofreal(wsec - 6) + "s", " "))

    for (i = 1; i <= nsec; i++) {
        nm   = st_local("_sec_name"  + strofreal(i))
        cntv = strtoreal(st_local("_sec_count" + strofreal(i)))
        lbl  = nm
        if (ustrlen(lbl) > wsec) lbl = usubstr(lbl, 1, wsec - 3) + "..."

        cell = lbl
        if (!strpos(nm, ":")) {
            cmd  = "unicefdata search, sector(" + char(96) + q + nm + q + char(39) + ")"
            cell = "{stata " + cmd + ":" + lbl + "}"
        }
        printf("{txt}  %s%s{res}%7.0f{txt}%6.1f%%\n",
               cell,
               sprintf("%" + strofreal(max((1, wsec - ustrlen(lbl)))) + "s", " "),
               cntv, 100 * cntv / nind)
    }

    // THE UNSECTORED BUCKET SORTS LAST, whatever its size - it is second
    // largest today - because it is not a sector, it is the absence of one.
    cntv = strtoreal(st_local("n_unsectored"))
    if (cntv > 0) {
        lbl = "(no sector)"
        printf("{txt}  %s%s{res}%7.0f{txt}%6.1f%%\n",
               lbl,
               sprintf("%" + strofreal(wsec - ustrlen(lbl)) + "s", " "),
               cntv, 100 * cntv / nind)
    }
}

end
