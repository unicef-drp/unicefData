*! version 1.0.0  06dec2026
*! The dataflows a data call tries for an indicator, in order (spec `resolver`)
*
* One rule in Python (resolver.resolve_dataflows), R (.resolve_dataflows) and
* Stata, checked against the same fixture, tests/fixtures/resolver_sequences.csv
* (QA test DET-12), which spec/tools/make_resolver_fixture.py writes from the
* spec's own rule:
*
*   1. the indicator's dataflows in the shipped metadata
*      (_unicefdata_indicators_metadata.yaml), in listed order;
*   2. then the sequence for the code's prefix in
*      _dataflow_fallback_sequences.yaml, else its DEFAULT. The prefix is the
*      text before the first "_", or the whole code when it has none;
*   3. GLOBAL_DATAFLOW at the end when 1 and 2 do not list it (one the
*      metadata lists keeps its place). Duplicates dropped, the first kept;
*   4. an explicit dataflow() goes first, ahead of all of these;
*   5. with nofallback only one: the explicit one, else the first.
*
* Codes and dataflow ids are matched in upper case. Offline: reads the two
* shipped files only. Until 3.1.0 the data call tried only the metadata's
* dataflows for a code in the metadata (no prefix sequence, no
* GLOBAL_DATAFLOW), and with dataflow() only GLOBAL_DATAFLOW after it.
*
* Syntax:  _unicef_resolve_dataflows indicator [, dataflow(string) nofallback]
* Returns: s(dataflows)  space-separated, first to last
*          s(dataflow)   the first
*          s(source)     metadata (the code is in the shipped metadata) or prefix

program define _unicef_resolve_dataflows, sclass
    version 14
    syntax anything(name=indicator) [, DATAflow(string) noFALLback]
    sreturn clear
    local indicator = upper(strtrim(`"`indicator'"'))
    local dataflow  = upper(strtrim(`"`dataflow'"'))

    local metafile ""
    capture findfile _unicefdata_indicators_metadata.yaml
    if (_rc == 0) local metafile "`r(fn)'"
    local seqfile ""
    capture findfile _dataflow_fallback_sequences.yaml
    if (_rc == 0) local seqfile "`r(fn)'"

    mata: _unicef_rd_resolve("`indicator'", "`dataflow'", "`fallback'" != "nofallback", ///
        st_local("metafile"), st_local("seqfile"))
    local _rd_first : word 1 of `_rd_flows'
    sreturn local dataflows "`_rd_flows'"
    sreturn local dataflow  "`_rd_first'"
    sreturn local source    "`_rd_source'"
end

capture mata: mata drop _unicef_rd_resolve()
capture mata: mata drop _unicef_rd_lines()
capture mata: mata drop _unicef_rd_section()
capture mata: mata drop _unicef_rd_meta()
capture mata: mata drop _unicef_rd_seq()
capture mata: mata drop _unicef_rd_split()
capture mata: mata drop _unicef_rd_add()

version 14
mata:

// The file's lines, or an empty vector when it cannot be read.
string colvector _unicef_rd_lines(string scalar path)
{
    if (path == "" | !fileexists(path)) return(J(0, 1, ""))
    return(cat(path))
}

// The lines of one top-level section (`name:` to the next top-level key), so
// a key of the same name elsewhere in the file is not read: the sequences file
// also lists dataflow_categories, whose EDUCATION is not a prefix sequence.
string colvector _unicef_rd_section(string colvector L, string scalar name)
{
    real scalar i, s, n
    n = rows(L)
    s = 0
    for (i = 1; i <= n; i++) {
        if (s == 0) {
            if (strtrim(L[i]) == name + ":" & substr(L[i], 1, 1) != " ") s = i + 1
        }
        else if (substr(L[i], 1, 1) != " " & substr(L[i], 1, 1) != "#" & strtrim(L[i]) != "") {
            return(s < i ? L[|s \ i - 1|] : J(0, 1, ""))
        }
    }
    if (s == 0 | s > n) return(J(0, 1, ""))
    return(L[|s \ n|])
}

// One value: one id, or several separated by commas or semicolons (spec).
string rowvector _unicef_rd_split(string scalar s)
{
    string rowvector out, parts
    real scalar i
    s = subinstr(s, ";", ",")
    s = subinstr(s, char(34), "")
    s = subinstr(s, "'", "")
    parts = tokens(s, ",")
    out = J(1, 0, "")
    for (i = 1; i <= cols(parts); i++) {
        if (parts[i] != "," & strtrim(parts[i]) != "") out = out, strupper(strtrim(parts[i]))
    }
    return(out)
}

// Appends the ids of add to flows that flows does not hold yet.
string rowvector _unicef_rd_add(string rowvector flows, string rowvector add)
{
    real scalar i
    for (i = 1; i <= cols(add); i++) {
        if (add[i] != "" & !anyof(flows, add[i])) flows = flows, add[i]
    }
    return(flows)
}

// The indicator's dataflows in the metadata: the `dataflows:` value (one id
// inline, or a list below it). found is set to 1 when the code is listed.
string rowvector _unicef_rd_meta(string colvector L, string scalar code, real scalar found)
{
    real scalar i, j, n
    string scalar t, rest
    string rowvector out
    out = J(1, 0, "")
    found = 0
    n = rows(L)
    for (i = 1; i <= n; i++) {
        // an indicator's key: two spaces, the code, a colon
        if (substr(L[i], 1, 2) == "  " & substr(L[i], 3, 1) != " " & strupper(strtrim(L[i])) == code + ":") {
            found = 1
            for (j = i + 1; j <= n; j++) {
                // the next indicator (or a top-level key) ends this one
                if (substr(L[j], 1, 1) != " " & strtrim(L[j]) != "") break
                if (substr(L[j], 1, 2) == "  " & substr(L[j], 3, 1) != " " & strtrim(L[j]) != "") break
                t = strtrim(L[j])
                if (substr(t, 1, 10) == "dataflows:" | substr(t, 1, 9) == "dataflow:") {
                    rest = strtrim(substr(t, strpos(t, ":") + 1, .))
                    if (rest != "") return(_unicef_rd_add(out, _unicef_rd_split(rest)))
                    for (j = j + 1; j <= n; j++) {
                        t = strtrim(L[j])
                        if (substr(t, 1, 2) != "- ") break
                        out = _unicef_rd_add(out, _unicef_rd_split(substr(t, 3, .)))
                    }
                    return(out)
                }
            }
            return(out)
        }
    }
    return(out)
}

// The sequence for a prefix under fallback_sequences:, else DEFAULT's.
string rowvector _unicef_rd_seq(string colvector L, string scalar prefix)
{
    real scalar i, j, n, k
    string scalar t, want
    string rowvector out, wants
    n = rows(L)
    wants = (prefix, "DEFAULT")
    for (k = 1; k <= 2; k++) {
        want = wants[k]
        out = J(1, 0, "")
        for (i = 1; i <= n; i++) {
            t = strtrim(L[i])
            if (substr(L[i], 1, 2) == "  " & substr(L[i], 3, 1) != " " & strupper(t) == want + ":") {
                for (j = i + 1; j <= n; j++) {
                    t = strtrim(L[j])
                    if (t == "" | substr(t, 1, 1) == "#") continue
                    if (substr(t, 1, 2) != "- ") break
                    out = _unicef_rd_add(out, _unicef_rd_split(substr(t, 3, .)))
                }
                if (cols(out) > 0) return(out)
            }
        }
    }
    return(J(1, 0, ""))
}

void _unicef_rd_resolve(string scalar code, string scalar expl, real scalar fallback,
                        string scalar metafile, string scalar seqfile)
{
    string rowvector flows, rest
    string scalar prefix, s
    real scalar found, cut, i

    flows = _unicef_rd_meta(_unicef_rd_section(_unicef_rd_lines(metafile), "indicators"), code, found)          // 1. the metadata's
    cut = strpos(code, "_")
    prefix = (cut > 1 ? substr(code, 1, cut - 1) : code)
    flows = _unicef_rd_add(flows, _unicef_rd_seq(_unicef_rd_section(_unicef_rd_lines(seqfile), "fallback_sequences"), prefix))  // 2. the prefix's
    flows = _unicef_rd_add(flows, "GLOBAL_DATAFLOW")                       // 3. GLOBAL at the end
    if (expl != "") {                                                      // 4. explicit first
        rest = J(1, 0, "")
        for (i = 1; i <= cols(flows); i++) if (flows[i] != expl) rest = rest, flows[i]
        flows = expl, rest
    }
    if (!fallback) flows = flows[1]                                        // 5. one only
    s = ""
    for (i = 1; i <= cols(flows); i++) s = s + (i > 1 ? " " : "") + flows[i]
    st_local("_rd_flows", s)
    st_local("_rd_source", (found ? "metadata" : "prefix"))
}

end
