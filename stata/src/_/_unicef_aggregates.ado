*******************************************************************************
* _unicef_aggregates.ado
*! v 1.0.0  20Oct2026               by Joao Pedro Azevedo (UNICEF)
* Country aggregates from the shipped `_unicefdata_country_aggregates.yaml`
* (UNICEF DAPM's Country-and-Region-Metadata ETL, synced by the Python
* crm_client and mirrored into stata/src/_/). Offline; never touches the
* network.
*
* Two faces, one parser:
*
*   QUERY (the `unicefdata aggregates` subcommand)
*     _unicef_aggregates, list [agency() type()] [clear]
*     _unicef_aggregates, country(BRA) [agency() type()] [clear]
*     _unicef_aggregates, members(UNICEF_LAC) [clear]
*   Displays a table and sets r(); with `clear` the result replaces the data
*   in memory (same columns as Python country_aggregates() / list_aggregates()).
*
*   ASSIGN (the engine behind addmeta())
*     _unicef_aggregates, assign generate(newvar) type(AGG_TYPE_ID)
*         [toplevel typename(substring) codes(code list) ascode flag continent
*          unknown(text) varlabel(text)]
*   Adds `newvar' keyed on iso3: the display label of the member's aggregate
*   (toplevel = only aggregates without an inferred parent, which makes nested
*   taxonomies single-valued), the aggregate code itself (ascode - the `_code'
*   companion every classification key gets), a 0/1 flag, or the six-continent
*   label recomposed from UNSD M49 regions. Aggregate rows (non-ISO3 codes)
*   stay missing; `unknown()' fills unmatched countries (legacy "Unknown").
*
* Quote-safe: every value travels YAML -> Mata -> st_sstore()/st_local(),
* never through a macro expression; display goes through Mata printf.
*******************************************************************************

program define _unicef_aggregates, rclass
    version 14.0

    syntax [, LIST COUNTry(string) MEMBERS(string) AGENCY(string) TYPE(string)  ///
              CLEAR METApath(string) VERBOSE                                    ///
              ASSIGN GENerate(name) TOPlevel TYPEName(string) CODES(string)      ///
              FLAG CONTinent ASCODE UNKnown(string) VARLabel(string) ]

    * ------------------------------------------------------------------
    * Locate the store
    * ------------------------------------------------------------------
    local _yaml ""
    if ("`metapath'" != "") {
        local _cand = subinstr("`metapath'", "\", "/", .)
        if (substr("`_cand'", -1, 1) != "/") local _cand "`_cand'/"
        capture confirm file "`_cand'_unicefdata_country_aggregates.yaml"
        if (_rc == 0) local _yaml "`_cand'_unicefdata_country_aggregates.yaml"
    }
    if ("`_yaml'" == "") {
        capture findfile _unicefdata_country_aggregates.yaml
        if (_rc == 0) local _yaml "`r(fn)'"
    }
    if ("`_yaml'" == "") {
        foreach _cand in "`c(sysdir_plus)'_/_unicefdata_country_aggregates.yaml"      ///
                         "`c(pwd)'/metadata/current/_unicefdata_country_aggregates.yaml" ///
                         "`c(pwd)'/stata/src/_/_unicefdata_country_aggregates.yaml" {
            capture confirm file "`_cand'"
            if (_rc == 0) {
                local _yaml "`_cand'"
                continue, break
            }
        }
    }
    if ("`_yaml'" == "") {
        di as error "_unicefdata_country_aggregates.yaml not found"
        di as text  "  The store ships with the package (stata/src/_/). Reinstall unicefdata,"
        di as text  "  or regenerate it with the Python sync: python -m unicefdata.crm_client"
        exit 601
    }
    if ("`verbose'" != "") di as text "Reading country aggregates from: " as result "`_yaml'"

    * ------------------------------------------------------------------
    * ASSIGN mode: enrichment engine
    * ------------------------------------------------------------------
    if ("`assign'" != "") {
        if ("`generate'" == "") {
            di as error "assign requires generate(newvar)"
            exit 198
        }
        if ("`continent'" == "" & "`type'" == "") {
            di as error "assign requires type(AGG_TYPE_ID) or continent"
            exit 198
        }
        capture confirm variable iso3
        if (_rc != 0) {
            di as error "assign needs an iso3 variable in memory"
            exit 111
        }
        capture confirm variable `generate'
        if (_rc == 0) {
            di as error "variable `generate' already defined"
            exit 110
        }
        * ascode: write the aggregate code (UNICEF_SSA, WB_LMI, ...) instead of
        * the display label - the `_code' companion of every classification key
        local _mode = cond("`continent'" != "", "continent", ///
                      cond("`flag'" != "", "flag", cond("`ascode'" != "", "code", "label")))
        local _top  = cond("`toplevel'" != "", "1", "0")
        mata: _uagg_assign("`_yaml'", "`generate'", "`_mode'", "`type'",       ///
                           "`typename'", "`codes'", `_top', st_local("unknown"))
        if ("`varlabel'" != "") label variable `generate' `"`varlabel'"'
        return scalar matched   = `_uagg_matched'
        return scalar unmatched = `_uagg_unmatched'
        return local  generate  "`generate'"
        if ("`verbose'" != "") {
            di as text "  `generate': " as result "`_uagg_matched'" as text " matched, " ///
                as result "`_uagg_unmatched'" as text " unmatched"
        }
        exit
    }

    * ------------------------------------------------------------------
    * QUERY modes
    * ------------------------------------------------------------------
    local _nmodes = ("`list'" != "") + ("`country'" != "") + ("`members'" != "")
    if (`_nmodes' > 1) {
        di as error "specify only one of list, country(), members()"
        exit 198
    }
    if ("`country'" != "" & "`members'" == "") local _qmode "country"
    else if ("`members'" != "")                 local _qmode "members"
    else                                         local _qmode "list"
    if ("`_qmode'" == "members" & ("`agency'" != "" | "`type'" != "")) {
        di as error "agency()/type() do not apply to members()"
        exit 198
    }

    * clear: the data in memory survive a failed query. preserve first, so an
    * unknown code (Mata exits r(111) below) restores them when the program
    * ends in error; restore, not once the query has built its dataset.
    if ("`clear'" != "") {
        preserve
        clear
    }
    else if ("`_qmode'" != "" & c(N) > 0 & c(changed) == 1 & "`clear'" == "") {
        * query without clear never disturbs the data in memory: results go
        * to the screen and r() only (Mata builds the dataset only on clear)
    }

    local _key = cond("`_qmode'" == "country", "`country'", "`members'")
    local _doclear = ("`clear'" != "")
    mata: _uagg_query("`_yaml'", "`_qmode'", st_local("_key"), st_local("agency"), ///
                      st_local("type"), `_doclear')
    if (`_doclear') restore, not

    * r() from the locals Mata left behind
    if ("`_qmode'" == "list") {
        return scalar n     = `_uagg_n'
        return local  codes `"`_uagg_codes'"'
    }
    else if ("`_qmode'" == "members") {
        return scalar n_members = `_uagg_n'
        return local  code      "`_uagg_code'"
        return local  name      `"`_uagg_name'"'
        return local  label     `"`_uagg_label'"'
        return local  agency    "`_uagg_agency'"
        return local  type      "`_uagg_type'"
        return local  type_name `"`_uagg_type_name'"'
        return local  parent    "`_uagg_parent'"
        return local  members   `"`_uagg_members'"'
    }
    else {
        return scalar n           = `_uagg_n'
        return local  iso3        "`_uagg_iso3'"
        return local  country     `"`_uagg_country'"'
        return local  memberships `"`_uagg_memberships'"'
    }
    return local source "`_yaml'"
end


*******************************************************************************
* Mata
*******************************************************************************

capture mata: mata drop uagg()
capture mata: mata drop _uagg_parse()
capture mata: mata drop _uagg_unq()
capture mata: mata drop _uagg_putstr()
capture mata: mata drop _uagg_query()
capture mata: mata drop _uagg_assign()
capture mata: mata drop _uagg_wrap()
capture mata: mata drop _uagg_assign_add()

mata:

struct uagg {
    string colvector code, agency, type, type_name, name, label, native_code, parent, members
    real   colvector n_members
    string colvector iso3, cname, cmembers
    transmorphic     aidx, cidx
}

// strip YAML quotes ('...' / "...") and unescape the doubled single quote
string scalar _uagg_unq(string scalar val)
{
    string scalar q, dq
    q  = "'"
    dq = char(34)
    val = strtrim(val)
    if (strlen(val) >= 2) {
        if ((substr(val, 1, 1) == q  & substr(val, strlen(val), 1) == q) |
            (substr(val, 1, 1) == dq & substr(val, strlen(val), 1) == dq)) {
            val = substr(val, 2, strlen(val) - 2)
            val = subinstr(val, q + q, q)
            val = subinstr(val, "\" + dq, dq)
        }
    }
    return(val)
}

// Parse the two-level store once: aggregates:/countries: with 2-space keys
// and 4-space scalar fields, one key/value per line (crm_client writes it so).
struct uagg scalar _uagg_parse(string scalar fname)
{
    struct uagg scalar S
    real scalar   fh, n, section, cpos, i
    string scalar line, trimmed, key, val, field

    S.code = J(0, 1, "");        S.agency = J(0, 1, "");   S.type = J(0, 1, "")
    S.type_name = J(0, 1, "");   S.name = J(0, 1, "");     S.label = J(0, 1, "")
    S.native_code = J(0, 1, ""); S.parent = J(0, 1, "");   S.members = J(0, 1, "")
    S.n_members = J(0, 1, .)
    S.iso3 = J(0, 1, "");        S.cname = J(0, 1, "");    S.cmembers = J(0, 1, "")

    fh = _fopen(fname, "r")
    if (fh < 0) {
        errprintf("cannot open %s\n", fname)
        exit(601)
    }
    section = 0
    while ((line = fget(fh)) != J(0, 0, "")) {
        n = strlen(line)
        if (n > 0 & substr(line, n, 1) == char(13)) line = substr(line, 1, n - 1)
        if (strtrim(line) == "") continue
        if (substr(line, 1, 1) != " ") {
            trimmed = strtrim(line)
            if (trimmed == "aggregates:")     section = 1
            else if (trimmed == "countries:") section = 2
            else                              section = 0
            continue
        }
        if (section == 0) continue
        if (substr(line, 1, 2) == "  " & substr(line, 3, 1) != " ") {
            // new key
            trimmed = strtrim(line)
            cpos = strpos(trimmed, ":")
            if (cpos < 2) continue
            key = _uagg_unq(substr(trimmed, 1, cpos - 1))
            if (section == 1) {
                S.code = S.code \ key
                S.agency = S.agency \ ""; S.type = S.type \ ""; S.type_name = S.type_name \ ""
                S.name = S.name \ ""; S.label = S.label \ ""; S.native_code = S.native_code \ ""
                S.parent = S.parent \ ""; S.members = S.members \ ""; S.n_members = S.n_members \ .
            }
            else {
                S.iso3 = S.iso3 \ key
                S.cname = S.cname \ ""; S.cmembers = S.cmembers \ ""
            }
            continue
        }
        if (substr(line, 1, 4) == "    ") {
            trimmed = strtrim(line)
            cpos = strpos(trimmed, ":")
            if (cpos < 2) continue
            field = strtrim(substr(trimmed, 1, cpos - 1))
            val   = _uagg_unq(substr(trimmed, cpos + 1, .))
            if (section == 1 & rows(S.code) > 0) {
                i = rows(S.code)
                if (field == "agency")           S.agency[i] = val
                else if (field == "type")        S.type[i] = val
                else if (field == "type_name")   S.type_name[i] = val
                else if (field == "name")        S.name[i] = val
                else if (field == "label")       S.label[i] = val
                else if (field == "native_code") S.native_code[i] = val
                else if (field == "parent")      S.parent[i] = val
                else if (field == "members")     S.members[i] = val
                else if (field == "n_members")   S.n_members[i] = strtoreal(val)
            }
            else if (section == 2 & rows(S.iso3) > 0) {
                i = rows(S.iso3)
                if (field == "name")             S.cname[i] = val
                else if (field == "memberships") S.cmembers[i] = val
            }
        }
    }
    fclose(fh)

    // fill n_members where the writer left it out
    for (i = 1; i <= rows(S.code); i++) {
        if (S.n_members[i] == .) S.n_members[i] = cols(tokens(S.members[i]))
    }
    S.aidx = asarray_create("string", 1)
    for (i = 1; i <= rows(S.code); i++) asarray(S.aidx, strupper(S.code[i]), i)
    S.cidx = asarray_create("string", 1)
    for (i = 1; i <= rows(S.iso3); i++) asarray(S.cidx, strupper(S.iso3[i]), i)
    return(S)
}

// add a string variable at exactly the width its longest value needs
void _uagg_putstr(string scalar name, string colvector v)
{
    real scalar maxlen, i, idx
    maxlen = 1
    for (i = 1; i <= rows(v); i++) if (strlen(v[i]) > maxlen) maxlen = strlen(v[i])
    if (maxlen > 2045) maxlen = 2045
    idx = st_addvar("str" + strofreal(maxlen), name)
    st_sstore(., idx, v)
}

// print a space-separated list wrapped at ~`width' characters, indented
void _uagg_wrap(string scalar list, real scalar indent, real scalar width)
{
    string rowvector toks
    string scalar    lineout, pad
    real scalar      i
    toks = tokens(list)
    pad  = indent * " "
    lineout = ""
    for (i = 1; i <= cols(toks); i++) {
        if (strlen(lineout) + strlen(toks[i]) + 1 > width & lineout != "") {
            printf("%s{res}%s\n", pad, lineout)
            lineout = ""
        }
        lineout = lineout + (lineout == "" ? "" : " ") + toks[i]
    }
    if (lineout != "") printf("%s{res}%s\n", pad, lineout)
}

void _uagg_query(string scalar fname, string scalar mode, string scalar key,
                 string scalar agency, string scalar type, real scalar doclear)
{
    struct uagg scalar S
    real scalar   i, j, k, n, ci
    real colvector sel
    string rowvector toks
    string colvector o_iso3, o_country, o_agency, o_type, o_type_name, o_code, o_name, o_label, o_parent
    real colvector   o_n
    string scalar    ukey, codes, lbl

    S = _uagg_parse(fname)

    // ---------------------------------------------------------------- list
    if (mode == "list") {
        sel = J(0, 1, .)
        for (i = 1; i <= rows(S.code); i++) {
            if (agency != "" & strupper(S.agency[i]) != strupper(agency)) continue
            if (type != ""   & strupper(S.type[i])   != strupper(type))   continue
            sel = sel \ i
        }
        n = rows(sel)
        codes = ""
        for (k = 1; k <= n; k++) codes = codes + (k > 1 ? " " : "") + S.code[sel[k]]
        st_local("_uagg_n", strofreal(n))
        st_local("_uagg_codes", codes)
        if (n == 0) {
            printf("{txt}(no aggregates match agency=%s type=%s)\n", agency, type)
            return
        }
        if (!doclear) {
            printf("\n{txt}%-26s %-12s %-26s %5s  %s\n", "Code", "Agency", "Type", "N", "Label")
            printf("{txt}{hline 90}\n")
            for (k = 1; k <= n; k++) {
                i = sel[k]
                printf("{res}%-26s {txt}%-12s %-26s {res}%5.0f  {txt}%s\n",
                       abbrev(S.code[i], 26), abbrev(S.agency[i], 12), abbrev(S.type[i], 26),
                       S.n_members[i], S.label[i])
            }
            printf("{txt}{hline 90}\n")
            printf("{txt}%g aggregates. Members: {stata unicefdata aggregates, members(CODE)}; a country's memberships: {stata unicefdata aggregates, country(ISO3)}\n", n)
            return
        }
        o_code = J(n, 1, "");  o_agency = J(n, 1, ""); o_type = J(n, 1, "");  o_type_name = J(n, 1, "")
        o_name = J(n, 1, "");  o_label = J(n, 1, "");  o_parent = J(n, 1, "")
        o_n = J(n, 1, .)
        for (k = 1; k <= n; k++) {
            i = sel[k]
            o_code[k] = S.code[i]; o_agency[k] = S.agency[i]; o_type[k] = S.type[i]
            o_type_name[k] = S.type_name[i]; o_name[k] = S.name[i]; o_label[k] = S.label[i]
            o_parent[k] = S.parent[i]; o_n[k] = S.n_members[i]
        }
        st_addobs(n)
        _uagg_putstr("code", o_code);           _uagg_putstr("agency", o_agency)
        _uagg_putstr("type", o_type);           _uagg_putstr("type_name", o_type_name)
        _uagg_putstr("name", o_name);           _uagg_putstr("label", o_label)
        _uagg_putstr("parent", o_parent)
        st_store(., st_addvar("long", "n_members"), o_n)
        return
    }

    // ------------------------------------------------------------- members
    if (mode == "members") {
        ukey = strupper(strtrim(key))
        if (!asarray_contains(S.aidx, ukey)) {
            errprintf("unknown aggregate code '%s'\n", key)
            errprintf("  Fix: unicefdata aggregates, list [agency() type()] shows every code\n")
            exit(111)
        }
        i = asarray(S.aidx, ukey)
        toks = tokens(S.members[i])
        n = cols(toks)
        st_local("_uagg_n", strofreal(n))
        st_local("_uagg_code", S.code[i]);        st_local("_uagg_name", S.name[i])
        st_local("_uagg_label", S.label[i]);      st_local("_uagg_agency", S.agency[i])
        st_local("_uagg_type", S.type[i]);        st_local("_uagg_type_name", S.type_name[i])
        st_local("_uagg_parent", S.parent[i]);    st_local("_uagg_members", S.members[i])
        if (!doclear) {
            printf("\n{txt}%-12s {res}%s\n", "Code:", S.code[i])
            printf("{txt}%-12s {res}%s\n", "Name:", S.name[i])
            printf("{txt}%-12s {res}%s\n", "Label:", S.label[i])
            printf("{txt}%-12s {res}%s   {txt}%-6s {res}%s\n", "Agency:", S.agency[i], "Type:", S.type[i])
            if (S.parent[i] != "") printf("{txt}%-12s {res}%s\n", "Parent:", S.parent[i])
            printf("{txt}%-12s {res}%g\n", "Members:", n)
            _uagg_wrap(S.members[i], 4, 76)
            return
        }
        o_iso3 = J(n, 1, ""); o_country = J(n, 1, "")
        for (k = 1; k <= n; k++) {
            o_iso3[k] = toks[k]
            if (asarray_contains(S.cidx, strupper(toks[k]))) o_country[k] = S.cname[asarray(S.cidx, strupper(toks[k]))]
        }
        st_addobs(n)
        _uagg_putstr("iso3", o_iso3)
        _uagg_putstr("country", o_country)
        _uagg_putstr("code", J(n, 1, S.code[i]))
        _uagg_putstr("label", J(n, 1, S.label[i]))
        return
    }

    // ------------------------------------------------------------- country
    ukey = strupper(strtrim(key))
    if (!asarray_contains(S.cidx, ukey)) {
        errprintf("no memberships for '%s' in the country-aggregates store\n", key)
        errprintf("  Fix: pass an ISO3 country code (e.g. BRA); aggregates have members, not memberships\n")
        exit(111)
    }
    ci = asarray(S.cidx, ukey)
    toks = tokens(S.cmembers[ci])
    sel = J(0, 1, .)
    for (k = 1; k <= cols(toks); k++) {
        if (!asarray_contains(S.aidx, strupper(toks[k]))) continue
        i = asarray(S.aidx, strupper(toks[k]))
        if (agency != "" & strupper(S.agency[i]) != strupper(agency)) continue
        if (type != ""   & strupper(S.type[i])   != strupper(type))   continue
        sel = sel \ i
    }
    n = rows(sel)
    codes = ""
    for (k = 1; k <= n; k++) codes = codes + (k > 1 ? " " : "") + S.code[sel[k]]
    st_local("_uagg_n", strofreal(n))
    st_local("_uagg_iso3", S.iso3[ci])
    st_local("_uagg_country", S.cname[ci])
    st_local("_uagg_memberships", codes)
    if (!doclear) {
        printf("\n{txt}%s ({res}%s{txt}): %g memberships\n", S.cname[ci], S.iso3[ci], n)
        printf("{txt}%-26s %-12s %-26s  %s\n", "Code", "Agency", "Type", "Label")
        printf("{txt}{hline 90}\n")
        for (k = 1; k <= n; k++) {
            i = sel[k]
            printf("{res}%-26s {txt}%-12s %-26s  %s\n",
                   abbrev(S.code[i], 26), abbrev(S.agency[i], 12), abbrev(S.type[i], 26), S.label[i])
        }
        printf("{txt}{hline 90}\n")
        return
    }
    o_iso3 = J(n, 1, "");  o_country = J(n, 1, ""); o_agency = J(n, 1, "");  o_type = J(n, 1, "")
    o_type_name = J(n, 1, ""); o_code = J(n, 1, ""); o_name = J(n, 1, ""); o_label = J(n, 1, ""); o_parent = J(n, 1, "")
    for (k = 1; k <= n; k++) {
        i = sel[k]
        o_iso3[k] = S.iso3[ci]; o_country[k] = S.cname[ci]; o_agency[k] = S.agency[i]
        o_type[k] = S.type[i]; o_type_name[k] = S.type_name[i]; o_code[k] = S.code[i]
        o_name[k] = S.name[i]; o_label[k] = S.label[i]; o_parent[k] = S.parent[i]
    }
    st_addobs(n)
    _uagg_putstr("iso3", o_iso3);       _uagg_putstr("country", o_country)
    _uagg_putstr("agency", o_agency);   _uagg_putstr("type", o_type)
    _uagg_putstr("type_name", o_type_name); _uagg_putstr("code", o_code)
    _uagg_putstr("name", o_name);       _uagg_putstr("label", o_label)
    _uagg_putstr("parent", o_parent)
}

// Enrichment: iso3 -> label (or 0/1 flag) from the selected aggregates.
//   mode "label":     type() [+ toplevel | codes()] -> display label
//   mode "flag":      type() + typename() substring  -> 1/0, missing for aggregates
//   mode "continent": six-continent labels from UNSD M49 regions
void _uagg_assign(string scalar fname, string scalar newvar, string scalar mode,
                  string scalar type, string scalar tname, string scalar codes,
                  real scalar toplevel, string scalar unknown)
{
    struct uagg scalar S
    transmorphic     map
    real scalar      i, k, N, matched, unmatched, idx
    string rowvector toks, want
    string colvector iso, out
    real colvector   flag
    string scalar    lbl, c

    S = _uagg_parse(fname)
    map = asarray_create("string", 1)

    if (mode == "continent") {
        // top-level M49 continents, then the Americas split the legacy way
        _uagg_assign_add(S, map, "UNSDG_AFRICA",  "Africa")
        _uagg_assign_add(S, map, "UNSDG_ASIA",    "Asia")
        _uagg_assign_add(S, map, "UNSDG_EUROPE",  "Europe")
        _uagg_assign_add(S, map, "UNSDG_OCEANIA", "Oceania")
        _uagg_assign_add(S, map, "UNSDG_CARIBBEAN",   "North America")
        _uagg_assign_add(S, map, "UNSDG_CENTRALAMR",  "North America")
        _uagg_assign_add(S, map, "UNSDG_NORTHERNAMR", "North America")
        _uagg_assign_add(S, map, "UNSDG_SOUTHAMR",    "South America")
    }
    else {
        want = (codes != "" ? tokens(strupper(codes)) : J(1, 0, ""))
        for (i = 1; i <= rows(S.code); i++) {
            if (strupper(S.type[i]) != strupper(type)) continue
            if (tname != "" & strpos(strlower(S.type_name[i]), strlower(tname)) == 0) continue
            if (cols(want) > 0) {
                if (!anyof(want, strupper(S.code[i]))) continue
            }
            else if (toplevel & S.parent[i] != "") continue
            if (mode == "code") lbl = S.code[i]
            else lbl = (S.label[i] != "" ? S.label[i] : (S.name[i] != "" ? S.name[i] : S.code[i]))
            toks = tokens(S.members[i])
            for (k = 1; k <= cols(toks); k++) {
                if (!asarray_contains(map, toks[k])) asarray(map, toks[k], lbl)
            }
        }
    }

    iso = st_sdata(., "iso3")
    N   = rows(iso)
    matched = 0
    unmatched = 0
    if (mode == "flag") {
        flag = J(N, 1, .)
        for (i = 1; i <= N; i++) {
            c = strupper(strtrim(iso[i]))
            if (strlen(c) != 3) continue          // aggregate row: stays missing
            flag[i] = asarray_contains(map, c)
            if (flag[i]) matched++
            else unmatched++
        }
        idx = st_addvar("byte", newvar)
        st_store(., idx, flag)
    }
    else {
        out = J(N, 1, "")
        for (i = 1; i <= N; i++) {
            c = strupper(strtrim(iso[i]))
            if (strlen(c) != 3) continue          // aggregate row: stays empty
            if (asarray_contains(map, c)) {
                out[i] = asarray(map, c)
                matched++
            }
            else {
                out[i] = unknown
                unmatched++
            }
        }
        _uagg_putstr(newvar, out)
    }
    st_local("_uagg_matched", strofreal(matched))
    st_local("_uagg_unmatched", strofreal(unmatched))
}

void _uagg_assign_add(struct uagg scalar S, transmorphic map, string scalar code, string scalar lbl)
{
    real scalar      i, k
    string rowvector toks
    if (!asarray_contains(S.aidx, code)) return
    i = asarray(S.aidx, code)
    toks = tokens(S.members[i])
    for (k = 1; k <= cols(toks); k++) {
        if (!asarray_contains(map, toks[k])) asarray(map, toks[k], lbl)
    }
}

end
