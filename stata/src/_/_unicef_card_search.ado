*******************************************************************************
* _unicef_card_search.ado
*! v 1.1.0  06Dec2026               by Joao Pedro Azevedo (UNICEF)
*
* Card-store search - backs "unicefdata search, [text() type() sdg() flags()
* sector() custodian() tag()]" (internal/RDM_INTEGRATION_ROADMAP.md, pass 3
* Search spec).  Python parity: search_indicators(); R: unicefSearch().
*
* Semantics (identical in the three languages):
*   - all filters AND-compose
*   - flags() ORs internally  (sdg sowc covid emergency countdown2030
*                              unicef_custodian, with or without the is_ prefix).
*     A NON-EMPTY flags() that names no known flag matches NOTHING - the filter
*     is never silently dropped - and the unknown names come back in
*     r(flags_unknown) so the report survives "quietly".
*   - sdg() prefix-matches ON A TARGET BOUNDARY: the character after the prefix
*     must be "." or the end of the target, so sdg(3.2) -> 3.2.1 and 3.2.2,
*     sdg(3) -> every Goal-3 target, and sdg(1) never reaches 16.2.1.
*     A NON-EMPTY sdg() that normalises to nothing - sdg(.) - matches NOTHING,
*     for the same reason flags() does: a filter is never silently dropped.
*   - type() is an exact match on the RBM indicator type (Impact, Outcome,
*     Output, Other)
*   - sector() / custodian() / tag() are substring matches
*   - dataflow() is an exact (case-insensitive) match against the indicator's
*     dataflow MEMBERSHIP, read from _unicefdata_indicators_metadata.yaml -
*     CME_MRY0T4 belongs to CME *and* GLOBAL_DATAFLOW, so dataflow(CME) finds
*     it.  Deliberately NOT the organisational "category": that is one label
*     per code, membership is a set.  Same source and rule in Python
*     (_dataflows_of) and R (.card_dataflows_of).
*   - text() searches, in this precedence order, code, name, definition,
*     rationale, concepts, computation_method, limitations, tags
*   - a SUPPLIED filter that normalises to nothing matches ZERO rows.  This is
*     the sdg(.)/flags(nonsense) rule applied to every filter: sector("   "),
*     type("  "), tag(" ") and friends are honoured as filters that nothing
*     satisfies, never dropped and never degraded into "substring of the empty
*     string" (which returned every row carrying a non-empty value).  Only an
*     ABSENT option is "no filter".
*   - everything is case-insensitive, and r(codes) carries each code EXACTLY as
*     the registry spells it - not upper-cased.  The store has mixed-case keys
*     (TRGT_2030_PV_CHLD_AllPOP_NATPOVL); upper-casing them made this result
*     set differ from Python's and R's, which return the stored spelling.
*   - hits are sorted by code (byte order), then limit(#) caps the hits
*     shown/returned, so limit() keeps the first codes, not the first records
*     of the file (#345); limit(0) (or negative) means "no cap", matching
*     Python's limit=0/None
*
* The searched universe is the CARD STORE (_unicefdata_indicators.yaml), the
* same file Python and R search and byte-identical across the three trees, so
* every hit has a card that _unicef_indicator_card can build.
*
* Offline by construction: streams the two shipped YAMLs
* (_unicefdata_indicators.yaml and, when text() is given,
*  _unicefdata_indicator_details.yaml) in Mata - no network, no macro
* interpolation of file content (quote-safe).
*
* Returns r(codes) (matching codes, capped at limit()), r(n) (total matches),
* r(n_shown), r(flags_unknown), plus the echoed filters.
*******************************************************************************

program define _unicef_card_search, rclass
    version 14.0

    syntax [, TEXT(string) TYPE(string) SDG(string) FLAGS(string)             ///
              SECTOR(string) CUSTodian(string) TAG(string) DATAflow(string)   ///
              Limit(integer 20) METApath(string) NODETails VERBOSE ]

    quietly {

        * limit(0) - and any negative - means "show everything", the same
        * semantics as Python's limit=0/None.  Mata shows min(hits, limit),
        * and missing is greater than every real number, so "." is the
        * no-cap value.
        local nocap 0
        if (`limit' < 1) {
            local nocap 1
            local limit  .
        }

        *-----------------------------------------------------------------------
        * Locate the metadata directory (YAMLs live in src/_/ next to this ado)
        *-----------------------------------------------------------------------

        if ("`metapath'" == "") {
            capture findfile _unicef_card_search.ado
            if (_rc == 0) {
                local ado_dir = subinstr("`r(fn)'", "\", "/", .)
                local ado_dir = subinstr("`ado_dir'", "_unicef_card_search.ado", "", .)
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

        * SDMX codelist: only consulted to fill the handful of registry records
        * that ship an empty name (5 today), so the hit table is never blank
        local meta_yaml "`metapath'_unicefdata_indicators_metadata.yaml"
        if (!fileexists("`meta_yaml'")) {
            local meta_yaml "`c(sysdir_plus)'_/_unicefdata_indicators_metadata.yaml"
            if (!fileexists("`meta_yaml'")) local meta_yaml ""
        }

        * Long-form texts are only needed when free text was supplied
        local det_yaml ""
        if ("`text'" != "" & "`nodetails'" == "") {
            local dname "_unicefdata_indicator_details.yaml"
            if (fileexists("`metapath'`dname'"))                  local det_yaml "`metapath'`dname'"
            else if (fileexists("`c(sysdir_plus)'_/`dname'"))      local det_yaml "`c(sysdir_plus)'_/`dname'"
        }

        *-----------------------------------------------------------------------
        * Normalize flags(): accept sowc / is_sowc / SOWC / comma or space lists
        *-----------------------------------------------------------------------

        * flagnorm - recognised names (displayed, echoed in r(flags))
        * flagbad  - unrecognised names (r(flags_unknown))
        * flagsel  - what Mata filters on: when the user asked for flags but
        *            none of them is a known flag, a sentinel that matches no
        *            row, so the filter is honoured (0 hits) instead of being
        *            silently dropped (which used to return every record and
        *            poisoned AND-composition).
        local flagnorm ""
        local flagbad ""
        local flagsel ""
        if ("`flags'" != "") {
            local _fl = lower(subinstr(subinstr("`flags'", ",", " ", .), "-", "_", .))
            foreach x of local _fl {
                local _asked "`x'"
                if (substr("`x'", 1, 3) != "is_") local x "is_`x'"
                if (!inlist("`x'", "is_sdg", "is_sowc", "is_covid", "is_emergency", ///
                                   "is_countdown2030", "is_unicef_custodian")) {
                    local flagbad "`flagbad' `_asked'"
                }
                else {
                    local flagnorm "`flagnorm' `x'"
                }
            }
            local flagnorm = strtrim("`flagnorm'")
            local flagbad  = strtrim("`flagbad'")
            local flagsel  "`flagnorm'"
            if ("`flagsel'" == "") local flagsel "__no_such_flag__"
        }

        *-----------------------------------------------------------------------
        * Filter + collect (Mata: quote-safe, single streaming pass per file)
        *-----------------------------------------------------------------------

        local codes ""
        local nhits 0
        local nshown 0
        * The dataflow membership map is only read when dataflow() was asked
        * for (one extra streaming pass over the codelist metadata)
        local dfmap_yaml ""
        if (`"`dataflow'"' != "") local dfmap_yaml "`meta_yaml'"

        mata: _unicef_search_run(st_local("ind_yaml"), st_local("det_yaml"), st_local("dfmap_yaml"), st_local("text"), st_local("type"), st_local("sdg"), st_local("flagsel"), st_local("sector"), st_local("custodian"), st_local("tag"), st_local("dataflow"), `limit')

        if (`nshown' > 0 & "`meta_yaml'" != "") {
            mata: _unicef_search_fillnames(st_local("meta_yaml"), `nshown')
        }

    } // end quietly

    *---------------------------------------------------------------------------
    * Display (values printed from Mata - quote-safe)
    *---------------------------------------------------------------------------

    * Filter echo line, built from option names only (never from file content)
    local fecho ""
    if (`"`text'"' != "")      local fecho `"`fecho' text"'
    if ("`type'" != "")        local fecho "`fecho' type(`type')"
    if ("`sdg'" != "")         local fecho "`fecho' sdg(`sdg')*"
    if ("`flagnorm'" != "")    local fecho "`fecho' flags(`flagnorm')"
    if (`"`sector'"' != "")    local fecho `"`fecho' sector"'
    if (`"`custodian'"' != "") local fecho `"`fecho' custodian"'
    if (`"`tag'"' != "")       local fecho `"`fecho' tag"'
    if (`"`dataflow'"' != "")  local fecho `"`fecho' dataflow(`dataflow')"'
    local fecho = strtrim(`"`fecho'"')

    * REBUILDABLE SPECIFICATION, appended in the SAME ORDER the echo above
    * prints. That ordering is what lets [remove last filter] carry one generic
    * label: "the last filter" is the one the reader can see at the end of the
    * Filters line, so the button never has to name an axis to be unambiguous.
    *
    * `fspec' is the current command tail; `fprev' is the tail as it stood
    * BEFORE the last filter was appended - that is precisely the undo target,
    * so it costs one local rather than a second pass.
    *
    * Values round-trip here in compound quotes. The echo prints option NAMES
    * for the free-text axes on purpose (never file content); the links are the
    * one place the values must be reproduced, and a sector name carries
    * spaces.
    local fspec ""
    local fprev ""
    local nfilt 0
    if (`"`text'"' != "") {
        local fprev `"`fspec'"'
        local fspec `"`fspec' text(`"`text'"')"'
        local ++nfilt
    }
    if ("`type'" != "") {
        local fprev `"`fspec'"'
        local fspec `"`fspec' type(`type')"'
        local ++nfilt
    }
    if ("`sdg'" != "") {
        local fprev `"`fspec'"'
        local fspec `"`fspec' sdg(`sdg')"'
        local ++nfilt
    }
    if ("`flagnorm'" != "") {
        local fprev `"`fspec'"'
        local fspec `"`fspec' flags(`flagnorm')"'
        local ++nfilt
    }
    * The sector axis is held out separately as well: a Sector cell in the
    * table SWAPS this axis rather than appending to it, because naming
    * sector() twice is rc 198 on the click.
    local fnosec `"`fspec'"'
    if (`"`sector'"' != "") {
        local fprev `"`fspec'"'
        local fspec `"`fspec' sector(`"`sector'"')"'
        local ++nfilt
    }
    if (`"`custodian'"' != "") {
        local fprev `"`fspec'"'
        local fspec `"`fspec' custodian(`"`custodian'"')"'
        local ++nfilt
        local fnosec `"`fnosec' custodian(`"`custodian'"')"'
    }
    if (`"`tag'"' != "") {
        local fprev `"`fspec'"'
        local fspec `"`fspec' tag(`"`tag'"')"'
        local ++nfilt
        local fnosec `"`fnosec' tag(`"`tag'"')"'
    }
    if (`"`dataflow'"' != "") {
        local fprev `"`fspec'"'
        local fspec `"`fspec' dataflow(`dataflow')"'
        local ++nfilt
        local fnosec `"`fnosec' dataflow(`dataflow')"'
    }

    * The two controls. -clear- appears only when something would still be
    * left after the undo, or it would duplicate the button beside it.
    local undocmd ""
    local clearcmd ""
    if (`nfilt' > 0) {
        local undocmd "unicefdata search"
        if (strtrim(`"`fprev'"') != "") local undocmd `"unicefdata search, `=strtrim(`"`fprev'"')'"'
    }
    if (`nfilt' > 1) local clearcmd "unicefdata search"

    * THE CAP IS A CONTROL TOO. With a 20-row default most results are capped,
    * so "there is more" has to arrive with the means to get it - otherwise the
    * smaller default just makes the table a dead end sooner. Withheld when the
    * spec carries a colon, which would split {stata cmd:label}.
    local allcmd ""
    if (`nhits' > `nshown' & strpos(`"`fspec'"', ":") == 0) {
        local allcmd `"unicefdata search,`fspec' limit(0)"'
    }

    noi di ""
    noi di as text "{hline}"
    if (`"`text'"' != "") {
        noi mata: printf("{txt} Indicator search: {res}%s\n", st_local("text"))
    }
    else {
        noi di as text " Indicator search"
    }
    if ("`fecho'" != "") {
        noi mata: _unicef_search_filterline(st_local("fecho"), st_local("undocmd"), st_local("clearcmd"), "", 0)
    }
    noi di as text "{hline}"

    if ("`flagbad'" != "") {
        noi di as text " {bf:Note:} unknown flag(s) " as result "`flagbad'" ///
            as text " match nothing (known: sdg sowc covid emergency countdown2030 unicef_custodian)"
        noi di as text "        the names are also returned in {bf:r(flags_unknown)}"
    }

    if (`nhits' == 0) {
        noi di ""
        noi di as text "  No indicators matched."
        noi di ""
        noi di as text "  Tips:"
        noi di as text "  - broaden {bf:text()} or drop a filter (filters AND-compose)"
        noi di as text "  - {bf:sdg()} is a prefix: {bf:sdg(3)} matches every Goal-3 target"
        noi di as text "  - {bf:flags()} accepts sdg sowc covid emergency countdown2030 unicef_custodian"
        noi di as text "  - {bf:dataflow()} is a dataflow id, e.g. {bf:dataflow(CME)}"
        noi di as text "  - {stata unicefdata, flows} lists the dataflows"
    }
    else {
        noi mata: _unicef_search_print(`nshown', `nhits', `limit', st_local("fnosec"))
    }

    noi di as text "{hline}"
    noi di as text " Found: " as result `nhits' as text " indicator(s)" ///
        as text "   shown: " as result `nshown'

    * THE CONTROLS REPEAT AT THE FOOT OF THE TABLE. A full page is 50 rows, so
    * by the time the reader reaches the end the header has scrolled away - and
    * the end is exactly where they decide the filter was wrong. Controls have
    * to be where that decision is taken, not only where the table began. The
    * Filters echo comes with them: "which filters am I looking at" is the same
    * question, and answering it at the bottom saves the scroll back up.
    if ("`fecho'" != "" | "`allcmd'" != "") {
        noi mata: _unicef_search_filterline(st_local("fecho"), st_local("undocmd"), st_local("clearcmd"), st_local("allcmd"), `nhits')
    }
    noi di as text "{hline}"

    *---------------------------------------------------------------------------
    * Return values
    *---------------------------------------------------------------------------

    return local codes "`codes'"
    return local text : copy local text
    if ("`type'" != "")        return local type "`type'"
    if ("`sdg'" != "")         return local sdg "`sdg'"
    if ("`flagnorm'" != "")    return local flags "`flagnorm'"
    * always returned when flags() named something unknown, so the report
    * survives "quietly unicefdata search, ..."
    if ("`flagbad'" != "")     return local flags_unknown "`flagbad'"
    if (`"`sector'"' != "")    return local sector : copy local sector
    if (`"`custodian'"' != "") return local custodian : copy local custodian
    if (`"`tag'"' != "")       return local tag : copy local tag
    if (`"`dataflow'"' != "")  return local dataflow : copy local dataflow
    * r(limit) echoes what the user asked for: 0 = no cap (Python parity)
    if (`nocap') {
        return scalar limit = 0
    }
    else {
        return scalar limit = `limit'
    }
    return scalar n_shown = `nshown'
    return scalar n = `nhits'

end


*******************************************************************************
* Mata: streaming filter + quote-safe hit table.
* Mata functions in an ado-file are PRIVATE to the ado-file, so this file
* carries its own copies (see the note in __unicef_rdm_lookup.ado).
*******************************************************************************

capture mata: mata drop _unicef_search_unquote()
capture mata: mata drop _unicef_search_snip()
capture mata: mata drop _unicef_search_flat()
capture mata: mata drop _unicef_search_details()
capture mata: mata drop _unicef_search_dfmap()
capture mata: mata drop _unicef_search_test()
capture mata: mata drop _unicef_search_run()
capture mata: mata drop _unicef_search_fillnames()
capture mata: mata drop _unicef_search_print()
capture mata: mata drop _unicef_search_btn()
capture mata: mata drop _unicef_search_filterline()

mata:

// Strip surrounding YAML quotes, unescape, normalize null to empty
// (kept identical to __unicef_rdm_lookup.ado's _unicef_rdm_unquote)
string scalar _unicef_search_unquote(string scalar v0)
{
    real scalar   n
    string scalar q, dq, bs, ph, v

    v  = v0
    dq = char(34)
    bs = char(92)
    ph = char(1)

    n = strlen(v)
    if (n >= 2) {
        q = substr(v, 1, 1)
        if (q == dq & substr(v, n, 1) == dq) {
            v = substr(v, 2, n - 2)
            v = subinstr(v, bs + bs, ph)
            v = subinstr(v, bs + dq, dq)
            v = subinstr(v, bs + "n", char(10))
            v = subinstr(v, ph, bs)
        }
        else if (q == "'" & substr(v, n, 1) == "'") {
            v = substr(v, 2, n - 2)
            v = subinstr(v, "''", "'")
        }
    }
    if (v == "null" | v == "~") v = ""
    return(v)
}

// Collapse a multi-paragraph value to one line of single-spaced text
string scalar _unicef_search_flat(string scalar s)
{
    string scalar t

    t = subinstr(s, char(13), " ")
    t = subinstr(t, char(10), " ")
    t = subinstr(t, char(9), " ")
    return(stritrim(strtrim(t)))
}

// "field: ...matched fragment..." - the one-line why-it-matched note
string scalar _unicef_search_snip(string scalar field, string scalar text,
                                  string scalar needle)
{
    real scalar   pos, ctx, st, en, n
    string scalar flat, frag

    flat = _unicef_search_flat(text)
    n    = strlen(flat)
    pos  = strpos(strlower(flat), strlower(needle))
    ctx  = 30
    if (pos <= 0) return(field + ": " + substr(flat, 1, 2 * ctx))

    st = pos - ctx
    if (st < 1) st = 1
    en = pos + strlen(needle) + ctx - 1
    if (en > n) en = n
    frag = substr(flat, st, en - st + 1)
    if (st > 1) frag = "..." + frag
    if (en < n) frag = frag + "..."
    return(field + ": " + frag)
}

// Long-form texts keyed by code: definition, rationale, concepts,
// computation_method, limitations (only built when free text was supplied)
transmorphic _unicef_search_details(string scalar fname)
{
    transmorphic  map
    real scalar   fh, L, cpos, inmap
    string scalar line, trimmed, key, val, cur
    string rowvector D

    map = asarray_create("string", 1)
    if (fname == "") return(map)
    fh = _fopen(fname, "r")
    if (fh < 0) return(map)

    cur   = ""
    inmap = 0
    D     = J(1, 5, "")
    while ((line = fget(fh)) != J(0, 0, "")) {
        L = strlen(line)
        if (L > 0 & substr(line, L, 1) == char(13)) line = substr(line, 1, L - 1)
        if (line == "") continue

        if (substr(line, 1, 1) != " ") {
            // only blocks under the top-level "indicators:" mapping are
            // indicator records (the file's "_metadata:" header carries
            // nested keys that would otherwise look like indicator codes)
            if (cur != "") asarray(map, cur, D)
            inmap = (strtrim(line) == "indicators:")
            cur   = ""
            D     = J(1, 5, "")
            continue
        }
        if (!inmap) continue
        if (substr(line, 1, 2) == "  " & substr(line, 3, 1) != " ") {
            if (cur != "") asarray(map, cur, D)
            D       = J(1, 5, "")
            cur     = ""
            trimmed = strtrim(line)
            L       = strlen(trimmed)
            if (L > 1 & substr(trimmed, L, 1) == ":") {
                // the MAP is keyed upper-case so the two files can spell a code
                // differently; the registry scan looks it up with strupper().
                // Only the map key is folded - the code the search RETURNS is
                // the registry's own spelling (see _unicef_search_run).
                cur = strupper(substr(trimmed, 1, L - 1))
            }
            continue
        }
        if (cur == "") continue
        if (substr(line, 1, 4) != "    ") continue
        if (substr(line, 5, 1) == " ")    continue

        trimmed = strtrim(line)
        cpos    = strpos(trimmed, ":")
        if (cpos <= 1) continue
        key = substr(trimmed, 1, cpos - 1)
        val = _unicef_search_unquote(strtrim(substr(trimmed, cpos + 1, .)))
        if      (key == "definition")          D[1] = val
        else if (key == "rationale")           D[2] = val
        else if (key == "concepts")            D[3] = val
        else if (key == "computation_method")  D[4] = val
        else if (key == "limitations")         D[5] = val
    }
    if (cur != "") asarray(map, cur, D)
    fclose(fh)
    return(map)
}

// Indicator code -> its dataflow MEMBERSHIP, from the SDMX codelist metadata:
//   indicators:            <- col 0
//     <CODE>:              <- col 2
//       dataflows:         <- col 4, value empty
//       - CME              <- col 4, block-sequence items
//       - GLOBAL_DATAFLOW
//       tier: 1            <- col 4, ends the sequence
// Stored space-padded and upper-cased (" CME GLOBAL_DATAFLOW ") so membership
// is one strpos() on " NEEDLE " - no tokenising, and no partial-id false
// positive (dataflow(CME) must not match CME_DF_2021_WQ).
// Built only when dataflow() was supplied.
transmorphic _unicef_search_dfmap(string scalar fname)
{
    transmorphic  map
    real scalar   fh, L, inmap, inseq
    string scalar line, trimmed, cur, flows, item

    map = asarray_create("string", 1)
    if (fname == "") return(map)
    fh = _fopen(fname, "r")
    if (fh < 0) return(map)

    cur   = ""
    flows = ""
    inmap = 0
    inseq = 0
    while ((line = fget(fh)) != J(0, 0, "")) {
        L = strlen(line)
        if (L > 0 & substr(line, L, 1) == char(13)) line = substr(line, 1, L - 1)
        if (line == "") continue

        if (substr(line, 1, 1) != " ") {
            if (cur != "" & flows != "") asarray(map, cur, flows + " ")
            inmap = (strtrim(line) == "indicators:")
            cur   = ""
            flows = ""
            inseq = 0
            continue
        }
        if (!inmap) continue

        // "  CODE:" - a new indicator block
        if (substr(line, 1, 2) == "  " & substr(line, 3, 1) != " ") {
            if (cur != "" & flows != "") asarray(map, cur, flows + " ")
            cur     = ""
            flows   = ""
            inseq   = 0
            trimmed = strtrim(line)
            L       = strlen(trimmed)
            if (L > 1 & substr(trimmed, L, 1) == ":") {
                cur = strupper(substr(trimmed, 1, L - 1))
            }
            continue
        }
        if (cur == "") continue
        if (substr(line, 1, 4) != "    ") continue
        if (substr(line, 5, 1) == " ")    continue

        trimmed = strtrim(line)
        if (inseq) {
            if (substr(trimmed, 1, 2) == "- ") {
                item = strupper(strtrim(substr(trimmed, 3, .)))
                if (item != "") flows = flows + " " + item
                continue
            }
            inseq = 0
        }
        if (trimmed == "dataflows:") {
            inseq = 1
            continue
        }
        // Inline scalar form: "dataflows: CAUSE_OF_DEATH". The generator emits
        // BOTH shapes - 356 entries as a block sequence and 124 as a plain
        // scalar - and only the sequence was handled, so those 124 indicators
        // were invisible to dataflow() searches in Stata while Python and R
        // (which parse YAML properly) saw them.
        if (substr(trimmed, 1, 11) == "dataflows: ") {
            item = strtrim(substr(trimmed, 12, .))
            // tolerate a comma/semicolon separated scalar
            item = subinstr(subinstr(item, ",", " ", .), ";", " ", .)
            item = strupper(strtrim(item))
            if (item != "") flows = flows + " " + item
            inseq = 0
            continue
        }
    }
    if (cur != "" & flows != "") asarray(map, cur, flows + " ")
    fclose(fh)
    return(map)
}

// Apply the filters to one registry row.
// F =  1 name          2 definition   3 description  4 sector
//      5 indicator_type 6 sdg_target  7 custodian    8 co_custodians
//      9 tags          10 is_sdg     11 is_sowc     12 is_covid
//     13 is_emergency  14 is_countdown2030          15 is_unicef_custodian
// D =  1 definition     2 rationale   3 concepts     4 computation_method
//      5 limitations
// Returns "" when the row is filtered out, else "1" + optional snippet.
string scalar _unicef_search_test(string scalar code, string rowvector F,
                                  string rowvector D, string scalar qtext,
                                  string scalar itype, string scalar sdg,
                                  string scalar flags, string scalar sector,
                                  string scalar cust, string scalar tag,
                                  string scalar dflow, string scalar dflist)
{
    real scalar      i, j, ok, nf
    string scalar    needle, hay, def, item, rest
    string rowvector fnames, fvals, wanted, fkeys

    // THE UNIFORM RULE (same in Python's match_row and R's .card_match_row):
    // an ABSENT filter ("") filters nothing; a SUPPLIED filter that normalises
    // to nothing - type("  "), sector("   "), tag(" ") - matches NOTHING.  A
    // filter is never silently dropped, and never silently degrades into
    // "substring of the empty string", which used to return every row with a
    // non-empty value in that field (sector("   ") -> 552 rows here, 738 in
    // Python and R).  It was already the rule for sdg() and flags().
    if (itype != "") {
        if (strtrim(itype) == "") return("")
        if (strlower(strtrim(F[5])) != strlower(strtrim(itype))) return("")
    }
    if (sdg != "") {
        // prefix match ON A TARGET BOUNDARY: the character after the prefix
        // must be "." or the end of the target, so sdg(1) cannot reach 16.2.1
        needle = strlower(strtrim(sdg))
        while (strlen(needle) > 0 & substr(needle, strlen(needle), 1) == ".") {
            needle = substr(needle, 1, strlen(needle) - 1)
        }
        // A SUPPLIED sdg() that normalises to nothing - sdg(.), sdg(...),
        // sdg(  ) - matches NOTHING.  This used to fall through the "if" and
        // leave the row unfiltered, i.e. sdg(.) returned the whole store and
        // poisoned AND-composition: the same class of bug as the flags() fix
        // (roadmap pass 3b, finding 1).  Only an ABSENT sdg() is "no filter".
        if (needle == "") return("")
        hay = strlower(strtrim(F[6]))
        if (hay != needle) {
            if (substr(hay, 1, strlen(needle) + 1) != needle + ".") return("")
        }
    }
    if (sector != "") {
        needle = strlower(strtrim(sector))
        if (needle == "") return("")
        if (strpos(strlower(F[4]), needle) == 0) return("")
    }
    if (cust != "") {
        needle = strlower(strtrim(cust))
        if (needle == "") return("")
        hay = strlower(F[7] + " " + F[8])
        if (strpos(hay, needle) == 0) return("")
    }
    if (tag != "") {
        needle = strlower(strtrim(tag))
        if (needle == "") return("")
        ok     = 0
        rest   = F[9]
        while (1) {
            i = strpos(rest, ";")
            if (i > 0) {
                item = strtrim(substr(rest, 1, i - 1))
                rest = substr(rest, i + 1, .)
            }
            else {
                item = strtrim(rest)
                rest = ""
            }
            if (item != "" & strpos(strlower(item), needle) > 0) ok = 1
            if (i == 0) break
        }
        if (!ok) return("")
    }
    if (dflow != "") {
        // exact id match on a space-delimited membership list
        needle = strupper(strtrim(dflow))
        if (needle == "") return("")
        if (strpos(dflist, " " + needle + " ") == 0) return("")
    }
    if (flags != "") {
        fkeys  = ("is_sdg", "is_sowc", "is_covid", "is_emergency",
                  "is_countdown2030", "is_unicef_custodian")
        wanted = tokens(flags)
        ok     = 0
        for (i = 1; i <= cols(wanted); i++) {
            for (j = 1; j <= 6; j++) {
                if (wanted[i] == fkeys[j]) {
                    if (strlower(strtrim(F[9 + j])) == "true") ok = 1
                }
            }
        }
        if (!ok) return("")
    }

    if (qtext == "") return("1")

    def = D[1]
    if (def == "") def = F[2]
    if (def == "") def = F[3]

    fnames = ("code", "name", "definition", "rationale", "concepts",
              "computation_method", "limitations", "tags")
    fvals  = (code, F[1], def, D[2], D[3], D[4], D[5], F[9])
    needle = strlower(strtrim(qtext))
    nf     = cols(fnames)
    for (i = 1; i <= nf; i++) {
        if (fvals[i] != "") {
            if (strpos(strlower(fvals[i]), needle) > 0) {
                return("1" + _unicef_search_snip(fnames[i], fvals[i], qtext))
            }
        }
    }
    return("")
}

// Stream the registry, apply the filters, sort the hits by code, publish them.
// Sets: codes, nhits, nshown and _s_code<i> / _s_name<i> / _s_sector<i> /
//       _s_match<i> for the first limit hits in code order.
void _unicef_search_run(string scalar indfile, string scalar detfile,
                        string scalar dfmapfile,
                        string scalar qtext, string scalar itype,
                        string scalar sdg, string scalar flags,
                        string scalar sector, string scalar cust,
                        string scalar tag, string scalar dflow,
                        real scalar limit)
{
    transmorphic     detmap, dfmap
    real scalar      fh, L, cpos, nhits, nshown, inblock, inmap, i, k
    real colvector   p
    string scalar    line, trimmed, key, val, cur, res, allcodes, dfl
    string rowvector F, D, empty
    string colvector hc, hn, hs, hm

    detmap   = _unicef_search_details(qtext != "" ? detfile : "")
    dfmap    = _unicef_search_dfmap(dflow != "" ? dfmapfile : "")
    empty    = J(1, 5, "")
    nhits    = 0
    nshown   = 0
    allcodes = ""
    hc       = J(0, 1, "")
    hn       = J(0, 1, "")
    hs       = J(0, 1, "")
    hm       = J(0, 1, "")

    st_local("codes", "")
    st_local("nhits", "0")
    st_local("nshown", "0")

    fh = _fopen(indfile, "r")
    if (fh < 0) return

    cur     = ""
    inblock = 0
    inmap   = 0
    F       = J(1, 15, "")

    while ((line = fget(fh)) != J(0, 0, "")) {
        L = strlen(line)
        if (L > 0 & substr(line, L, 1) == char(13)) line = substr(line, 1, L - 1)
        if (line == "") continue

        // a non-indented line closes the indicators: mapping.  Only blocks
        // INSIDE it are indicator records - the file's "_metadata:" header
        // carries nested keys that would otherwise look like codes.
        if (substr(line, 1, 1) != " ") {
            if (inblock) {
                D   = (asarray_contains(detmap, strupper(cur))
                       ? asarray(detmap, strupper(cur)) : empty)
                dfl = (asarray_contains(dfmap, strupper(cur))
                       ? asarray(dfmap, strupper(cur)) : "")
                res = _unicef_search_test(cur, F, D, qtext, itype, sdg, flags,
                                          sector, cust, tag, dflow, dfl)
                if (res != "") {
                    hc = hc \ cur
                    hn = hn \ F[1]
                    hs = hs \ F[4]
                    hm = hm \ substr(res, 2, .)
                }
            }
            inmap   = (strtrim(line) == "indicators:")
            inblock = 0
            cur     = ""
            F       = J(1, 15, "")
            continue
        }
        if (!inmap) continue

        // "  CODE:" - a new indicator block
        if (substr(line, 1, 2) == "  " & substr(line, 3, 1) != " ") {
            if (inblock) {
                D   = (asarray_contains(detmap, strupper(cur))
                       ? asarray(detmap, strupper(cur)) : empty)
                dfl = (asarray_contains(dfmap, strupper(cur))
                       ? asarray(dfmap, strupper(cur)) : "")
                res = _unicef_search_test(cur, F, D, qtext, itype, sdg, flags,
                                          sector, cust, tag, dflow, dfl)
                if (res != "") {
                    hc = hc \ cur
                    hn = hn \ F[1]
                    hs = hs \ F[4]
                    hm = hm \ substr(res, 2, .)
                }
            }
            inblock = 0
            cur     = ""
            F       = J(1, 15, "")
            trimmed = strtrim(line)
            L       = strlen(trimmed)
            if (L > 1 & substr(trimmed, L, 1) == ":") {
                // the code is kept EXACTLY as the registry spells it.
                // Upper-casing it here made r(codes) diverge from Python's and
                // R's result sets for every key that is not all upper-case
                // (TRGT_2030_PV_CHLD_AllPOP_NATPOVL): matching is
                // case-insensitive, the returned code is the stored one.
                cur     = substr(trimmed, 1, L - 1)
                inblock = 1
            }
            continue
        }

        if (!inblock) continue
        if (substr(line, 1, 4) != "    ") continue
        if (substr(line, 5, 1) == " ")    continue

        trimmed = strtrim(line)
        cpos    = strpos(trimmed, ":")
        if (cpos <= 1) continue
        key = substr(trimmed, 1, cpos - 1)
        val = _unicef_search_unquote(strtrim(substr(trimmed, cpos + 1, .)))

        if      (key == "name")                F[1]  = val
        else if (key == "definition")          F[2]  = val
        else if (key == "description")         F[3]  = val
        else if (key == "sector")              F[4]  = val
        else if (key == "indicator_type")      F[5]  = val
        else if (key == "sdg_target")          F[6]  = val
        else if (key == "custodian")           F[7]  = val
        else if (key == "co_custodians")       F[8]  = val
        else if (key == "tags")                F[9]  = val
        else if (key == "is_sdg")              F[10] = val
        else if (key == "is_sowc")             F[11] = val
        else if (key == "is_covid")            F[12] = val
        else if (key == "is_emergency")        F[13] = val
        else if (key == "is_countdown2030")    F[14] = val
        else if (key == "is_unicef_custodian") F[15] = val
    }

    // final pending block
    if (inblock) {
        D   = (asarray_contains(detmap, strupper(cur))
               ? asarray(detmap, strupper(cur)) : empty)
        dfl = (asarray_contains(dfmap, strupper(cur))
               ? asarray(dfmap, strupper(cur)) : "")
        res = _unicef_search_test(cur, F, D, qtext, itype, sdg, flags,
                                  sector, cust, tag, dflow, dfl)
        if (res != "") {
            hc = hc \ cur
            hn = hn \ F[1]
            hs = hs \ F[4]
            hm = hm \ substr(res, 2, .)
        }
    }
    fclose(fh)

    // SORT BY CODE, THEN CAP (#345).  The hits used to be published in file
    // order as they were met, so limit() kept whichever came first in the
    // registry: custodian(UNAIDS) limit(5) skipped HVA_EPI_DTH_ANN and
    // HVA_EPI_INF_ANN, which Python and R show.  The spec sorts search
    // results by code (spec/unicefdata_api.yaml, unicef_indicators); codes
    // are unique keys, and order() compares them byte by byte.
    nhits = rows(hc)
    if (nhits > 0) {
        p      = order(hc, 1)
        nshown = (limit >= nhits ? nhits : limit)
        for (i = 1; i <= nshown; i++) {
            k        = p[i]
            allcodes = allcodes + (i > 1 ? " " : "") + hc[k]
            st_local("_s_code"   + strofreal(i), hc[k])
            st_local("_s_name"   + strofreal(i), hn[k])
            st_local("_s_sector" + strofreal(i), hs[k])
            st_local("_s_match"  + strofreal(i), hm[k])
        }
    }

    st_local("codes",  allcodes)
    st_local("nhits",  strofreal(nhits))
    st_local("nshown", strofreal(nshown))
}

// A few registry records ship name: '' - resolve those display names from the
// SDMX codelist (one streaming pass, only when something is actually missing)
void _unicef_search_fillnames(string scalar metafile, real scalar nshown)
{
    real scalar      i, n, fh, cur, L, nmiss
    string scalar    line, trimmed, key
    string rowvector want, names

    if (metafile == "" | nshown < 1) return

    want  = J(1, nshown, "")
    names = J(1, nshown, "")
    nmiss = 0
    for (i = 1; i <= nshown; i++) {
        if (st_local("_s_name" + strofreal(i)) == "") {
            want[i] = st_local("_s_code" + strofreal(i))
            nmiss   = nmiss + 1
        }
    }
    if (nmiss == 0) return

    fh = _fopen(metafile, "r")
    if (fh < 0) return
    cur = 0
    while ((line = fget(fh)) != J(0, 0, "")) {
        L = strlen(line)
        if (L > 0 & substr(line, L, 1) == char(13)) line = substr(line, 1, L - 1)
        if (line == "") continue
        if (substr(line, 1, 1) != " ") {
            cur = 0
            continue
        }
        if (substr(line, 1, 2) == "  " & substr(line, 3, 1) != " ") {
            cur     = 0
            trimmed = strtrim(line)
            L       = strlen(trimmed)
            if (L > 1 & substr(trimmed, L, 1) == ":") {
                key = strupper(substr(trimmed, 1, L - 1))
                n   = cols(want)
                for (i = 1; i <= n; i++) {
                    if (want[i] != "" & names[i] == "" & strupper(want[i]) == key) {
                        cur = i
                        break
                    }
                }
            }
            continue
        }
        if (cur > 0 & substr(line, 1, 4) == "    " & substr(line, 5, 1) != " ") {
            trimmed = strtrim(line)
            if (substr(trimmed, 1, 5) == "name:") {
                names[cur] = _unicef_search_unquote(strtrim(substr(trimmed, 6, .)))
                st_local("_s_name" + strofreal(cur), names[cur])
                cur = 0
            }
        }
    }
    fclose(fh)
}

// The hit table: code as a blue info() link, name, sector, snippet line.
// Column padding is computed on the CODE text (not on the SMCL directive),
// so the rendered table lines up.
// ---------------------------------------------------------------------------
// The Filters line, with its two controls.
//
// IN THE TABLE A VALUE ADDS A FILTER; HERE A BUTTON TAKES ONE OFF. They would
// look alike unlabelled, so each button says what it removes. Assembled in
// Mata because the commands carry user values (a sector name has spaces) and
// every other value on this screen is printed the same way - quote-safe.
// ---------------------------------------------------------------------------
// One control on the filter strip.
//
// THE UNQUOTED {stata cmd:label} FORM, ALWAYS. These commands carry
// compound-quoted values - text(`"stunting"') - and {stata "..."} ends at that
// inner double quote, which printed the whole control as raw SMCL the moment a
// text() or sector() filter was not the last one added. The Sector cell was
// fixed this way; these were not, and no test caught it because flags() has no
// quotes and a single filter leaves the undo command empty.
//
// A colon in the command would split the directive at the wrong place, so such
// a command is rendered as plain text - a control that reads right and runs
// something else is worse than no control.
string scalar _unicef_search_btn(string scalar cmd, string scalar label)
{
    if (strpos(cmd, ":")) return(label)
    return("{stata " + cmd + ":" + label + "}")
}

void _unicef_search_filterline(string scalar fecho, string scalar undocmd,
                               string scalar clearcmd, string scalar allcmd,
                               real scalar nhits)
{
    string scalar s

    // With no filters there is nothing to echo, but there can still be a cap
    // to lift - so the strip is built from whatever controls exist rather than
    // hung off the Filters label.
    s = (fecho != "" ? "{txt} Filters: {res}" + fecho : "{txt}")
    if (undocmd  != "")
        s = s + "{txt}   " + _unicef_search_btn(undocmd,  "[remove last filter]")
    if (clearcmd != "")
        s = s + "{txt}  "  + _unicef_search_btn(clearcmd, "[clear all]")
    if (allcmd != "")
        s = s + "{txt}  "  + _unicef_search_btn(allcmd,
                                "[show all " + strofreal(nhits) + "]")
    printf("%s\n", s)
}

void _unicef_search_print(real scalar nshown, real scalar nhits, real scalar limit,
                          string scalar fnosec)
{
    real scalar   i, ls, wcode, wsect, wname, pad
    string scalar q, code, nm, sec, secfull, mt, seccell, cmd

    q  = char(34)
    ls = c("linesize")
    if (ls < 60) ls = 60
    wcode = 22
    wsect = 22
    wname = ls - 4 - wcode - wsect
    if (wname < 20) {
        wname = 20
        wsect = 16
    }

    printf("\n")
    printf("{txt}  {ul:Indicator}%s{ul:Name}%s{ul:Sector}\n",
           sprintf("%" + strofreal(wcode - 9) + "s", " "),
           sprintf("%" + strofreal(wname - 4) + "s", " "))

    for (i = 1; i <= nshown; i++) {
        code    = st_local("_s_code"   + strofreal(i))
        nm      = st_local("_s_name"   + strofreal(i))
        secfull = st_local("_s_sector" + strofreal(i))
        mt      = st_local("_s_match"  + strofreal(i))

        // widths in CHARACTERS (names carry non-ASCII glyphs such as the
        // greater-or-equal sign, so byte lengths would skew the columns)
        if (ustrlen(nm) > wname - 2) nm = usubstr(nm, 1, wname - 5) + "..."
        sec = secfull
        if (ustrlen(sec) > wsect) sec = usubstr(sec, 1, wsect - 3) + "..."

        // THE SECTOR CELL SWAPS THE SECTOR AXIS, carrying every other filter
        // with it. The command uses the FULL sector, never the ellipsised
        // label: the display is cut to fit the column, and a click on a
        // truncated name would filter on a prefix matching more than the row
        // it was read from. An EMPTY sector is left unlinked - 186 of 738
        // indicators carry none, and a link with no visible text cannot be
        // clicked, it is just a gap that swallows the pointer.
        // QUOTING, twice over. The value needs COMPOUND quotes so Stata keeps
        // "Child protection and development" as one argument; the link then
        // has to use the UNQUOTED {stata cmd:label} form, because {stata "..."}
        // ends at the first inner double quote and the row printed as raw
        // SMCL. {stata } splits on the first colon, so a sector carrying one
        // would truncate the command - such a name is left unlinked rather
        // than linked to something that is not what the row says.
        seccell = sec
        if (secfull != "" & !strpos(secfull, ":")) {
            cmd = "unicefdata search," + fnosec + " sector(" +
                  char(96) + q + secfull + q + char(39) + ")"
            seccell = "{stata " + cmd + ":" + sec + "}"
        }

        // A CODE WIDER THAN ITS COLUMN TAKES ITS OWN LINE. Codes reach 27
        // characters (ECD_CHLD_24-59M_FHR-SPT-LNG) against a 22-column field.
        // Clamping the pad to one space pushed Name and Sector past linesize,
        // Stata broke the row with a "> " continuation, and the Name column
        // then began in a different place on exactly those rows - the columns
        // stopped being columns. The code is the identity AND the link target,
        // so it is never truncated; the rest of the row drops to the next line
        // at the Name column's fixed offset instead.
        pad = wcode - ustrlen(code)
        if (pad < 1) {
            printf("{txt}  {stata %sunicefdata, info(%s)%s:%s}\n", q, code, q, code)
            printf("{txt}%s{res}%s%s{txt}%s\n",
                   sprintf("%" + strofreal(2 + wcode) + "s", " "),
                   nm,
                   sprintf("%" + strofreal(max((1, wname - ustrlen(nm)))) + "s", " "),
                   seccell)
        }
        else {
            printf("{txt}  {stata %sunicefdata, info(%s)%s:%s}%s{res}%s%s{txt}%s\n",
                   q, code, q, code,
                   sprintf("%" + strofreal(pad) + "s", " "),
                   nm,
                   sprintf("%" + strofreal(max((1, wname - ustrlen(nm)))) + "s", " "),
                   seccell)
        }
        if (mt != "") {
            printf("{txt}      {it:%s}\n", mt)
        }
    }

    if (nhits > nshown) {
        // STATES THE FACT; THE CONTROL IS BELOW. [show all N] sits in the
        // footer strip with [remove last filter] and [clear all], so every
        // control is in one place rather than the same action being offered
        // twice, two lines apart.
        printf("\n{txt}  (showing the first %s of %s matches)\n",
               strofreal(nshown), strofreal(nhits))
    }
}

end
*! v 1.0.0  17Aug2026               by Joao Pedro Azevedo (UNICEF)
* Pass 3 of the RDM integration roadmap: the richer offline search surface
* over the indicator card store.
*! v 1.1.0  06Dec2026               by Joao Pedro Azevedo (UNICEF)
* Hits are sorted by code before limit() caps them (#345).
