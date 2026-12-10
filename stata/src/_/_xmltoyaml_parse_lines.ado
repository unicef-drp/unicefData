*******************************************************************************
* _xmltoyaml_parse_lines
*! v 1.4.0   10Dec2026               by Joao Pedro Azevedo (UNICEF)
* The Stata parser and writer behind unicefdata_xmltoyaml (for small files)
* v1.4.0: writes the whole file, header and items, in Mata, every value
*         through one quoting helper (#225, PLAN_v3.0.1 §6). Text held in
*         Stata macros broke on a double quote before ' or a backtick, and
*         ids, the agency and the list name were written unquoted. The
*         helpers are a copy of those in unicefdata_sync.ado (Mata in an
*         ado-file is private to it); DET-36 checks the copies match.
*         Lines end with LF on every platform. Takes outfile() and the
*         header's options in place of an open file handle.
* v1.3.0: names follow the Python parser (#225, F9; download plan D2):
*         - the English name, else the first Latin-script one, else the
*           code. It took the first name in any language, so 8 of the 738
*           indicators were named in Arabic or Spanish
*         - no cut: names were cut at 200 bytes (one English name, and one
*           Arabic name inside a character, which left the file invalid
*           UTF-8)
*         - quotation marks kept (every " was stripped from each line read)
*           and XML entities decoded (&lt; &amp; were written as is, in 33
*           names); inner spaces kept, as Python keeps them
*         - one code path for an element on one line or on several (the
*           two copies had drifted into one)
*******************************************************************************

program define _xmltoyaml_parse_lines, rclass
    version 14.0

    syntax, OUTFILE(string) INPUTFILE(string) TYPE(string) ///
        IDATTR(string) OPENTAG(string) CLOSETAG(string) ///
        [NAMEELEMENT(string) DESCELEMENT(string) EXTRAATTRS(string) ///
         LISTNAME(string) AGENCY(string) VERSION(string) ///
         CONTENTTYPE(string) CODELISTID(string) CODELISTNAME(string) ///
         SYNCEDAT(string) SOURCE(string) APPEND]

    * _xmltoyaml_write_items (below) reads these locals
    mata: st_local("count", strofreal(_xmltoyaml_write_items()))
    return scalar count = `count'
end


*******************************************************************************
* Mata. The shared block is unicefdata_sync.ado's, with the prefix
* _xmltoyaml_ for _unicef_; keep the two identical (DET-36).
*******************************************************************************

capture mata: mata drop _xmltoyaml_xml_readall()
capture mata: mata drop _xmltoyaml_xml_decode()
capture mata: mata drop _xmltoyaml_xml_attr()
capture mata: mata drop _xmltoyaml_xml_elements()
capture mata: mata drop _xmltoyaml_xml_text()
capture mata: mata drop _xmltoyaml_yaml_needsq()
capture mata: mata drop _xmltoyaml_yaml_scalar()
capture mata: mata drop _xmltoyaml_yaml_unscalar()
capture mata: mata drop _xmltoyaml_write_items()

mata:

// ---- BEGIN shared YAML and XML helpers ----
// One writer helper and one reader helper for the YAML the Stata code writes
// by hand (PLAN_v3.0.1 §6, #225), and the XML reading they rely on.

// The whole file as one string.
string scalar _xmltoyaml_xml_readall(string scalar fn)
{
    real scalar   fh
    string scalar s, chunk

    fh = fopen(fn, "r")
    s  = ""
    while ((chunk = fread(fh, 1048576)) != J(0, 0, "")) s = s + chunk
    fclose(fh)
    return(s)
}

// XML character references to text, in one pass from the left (so "&amp;lt;"
// gives "&lt;", as an XML parser does). Unknown references stay as they are.
string scalar _xmltoyaml_xml_decode(string scalar s)
{
    real scalar   p, q, cp, k, d
    string scalar out, rest, ent, rep

    out  = ""
    rest = s
    while ((p = strpos(rest, "&")) > 0) {
        out  = out + substr(rest, 1, p - 1)
        rest = substr(rest, p, .)
        q    = strpos(rest, ";")
        rep  = ""
        if (q > 2 & q <= 12) {
            ent = substr(rest, 2, q - 2)
            if      (ent == "lt")   rep = "<"
            else if (ent == "gt")   rep = ">"
            else if (ent == "amp")  rep = "&"
            else if (ent == "quot") rep = char(34)
            else if (ent == "apos") rep = "'"
            else if (substr(ent, 1, 2) == "#x" | substr(ent, 1, 2) == "#X") {
                cp = 0
                for (k = 3; k <= strlen(ent); k++) {
                    d = strpos("0123456789abcdef", strlower(substr(ent, k, 1))) - 1
                    if (d < 0) {
                        cp = 0
                        break
                    }
                    cp = cp * 16 + d
                }
                if (cp > 0) rep = uchar(cp)
            }
            else if (substr(ent, 1, 1) == "#") {
                cp = strtoreal(substr(ent, 2, .))
                if (cp < . & cp > 0) rep = uchar(cp)
            }
        }
        if (rep != "") {
            out  = out + rep
            rest = substr(rest, q + 1, .)
        }
        else {
            out  = out + "&"
            rest = substr(rest, 2, .)
        }
    }
    return(out + rest)
}

// The value of attribute a in the start-tag text t ("" when absent).
string scalar _xmltoyaml_xml_attr(string scalar t, string scalar a)
{
    real scalar   p, q
    string scalar rest

    p = strpos(" " + t, " " + a + "=" + char(34))
    if (p == 0) return("")
    rest = substr(t, p + strlen(a) + 2, .)
    q    = strpos(rest, char(34))
    if (q == 0) return("")
    return(_xmltoyaml_xml_decode(substr(rest, 1, q - 1)))
}

// The elements <tag ...> in s: for each, its text from just after the tag
// name to its end tag (or to the next <tag, or the end): the attributes, ">"
// and the content. "<str:Code" does not match "<str:Codelist".
string colvector _xmltoyaml_xml_elements(string scalar s, string scalar tag)
{
    string colvector E
    string scalar    open, rest, nx, c
    real scalar      p, q, k

    open = "<" + tag
    E    = J(0, 1, "")
    rest = s
    p    = strpos(rest, open)
    while (p > 0) {
        rest = substr(rest, p + strlen(open), .)
        q    = strpos(rest, open)
        nx   = substr(rest, 1, 1)
        if (nx == " " | nx == ">" | nx == "/" | nx == char(9) | nx == char(10) | nx == char(13)) {
            c = (q > 0 ? substr(rest, 1, q - 1) : rest)
            k = strpos(c, "</" + tag + ">")
            if (k > 0) c = substr(c, 1, k - 1)
            E = E \ c
        }
        p = q
    }
    return(E)
}

// An element's text for its child <elem> by Python's rule (get_text_en in
// unicefdata_xml2yaml.py): the first non-empty English text, else the first
// non-empty Latin-script one, else "". Line ends as an XML parser reads
// them, references decoded, trimmed as Python's strip(), the known source
// typo corrected (_LABEL_CORRECTIONS).
string scalar _xmltoyaml_xml_text(string scalar s, string scalar elem)
{
    real scalar   p, q
    string scalar open, close, rest, attrs, nx, tx, found, latin

    open  = "<" + elem
    close = "</" + elem + ">"
    found = ""
    latin = ""
    rest  = s
    while ((p = strpos(rest, open)) > 0) {
        rest = substr(rest, p + strlen(open), .)
        nx   = substr(rest, 1, 1)
        if (nx != " " & nx != ">") continue
        q = strpos(rest, ">")
        if (q == 0) break
        attrs = substr(rest, 1, q - 1)
        rest  = substr(rest, q + 1, .)
        if (substr(attrs, -1, 1) == "/") continue
        q = strpos(rest, close)
        if (q == 0) break
        tx   = substr(rest, 1, q - 1)
        rest = substr(rest, q + strlen(close), .)
        tx = subinstr(subinstr(tx, char(13) + char(10), char(10)), char(13), char(10))
        tx = ustrtrim(_xmltoyaml_xml_decode(tx))
        if (tx == "") continue
        if (_xmltoyaml_xml_attr(attrs, "xml:lang") == "en") {
            found = tx
            break
        }
        if (latin == "" & !ustrregexm(tx, "[\x{0600}-\x{06FF}\x{0400}-\x{04FF}\x{4E00}-\x{9FFF}]")) {
            latin = tx
        }
    }
    if (found == "") found = latin
    if (found == "SDS Susceptiblity") found = "SDS Susceptibility"
    return(found)
}

// 1 when plain YAML would not read v back as the same string: empty; space
// at either end; a line end, tab or other control character; a first
// character YAML reserves; ": " or " #" inside, or ":" at the end; a null,
// boolean, number, date or other special word in YAML 1.1 or 1.2. Y and N
// stay plain, as PyYAML reads them.
real scalar _xmltoyaml_yaml_needsq(string scalar v)
{
    string scalar lv

    if (v == "") return(1)
    if (ustrtrim(v) != v) return(1)
    if (ustrregexm(v, "[\x{0}-\x{1F}\x{7F}]")) return(1)
    if (strpos("-?:,[]{}#&*!|>'%@" + char(34) + char(96), substr(v, 1, 1))) return(1)
    if (strpos(v, ": ") | strpos(v, " #") | substr(v, -1, 1) == ":") return(1)
    lv = strlower(v)
    if (anyof(("null", "~", "true", "false", "yes", "no", "on", "off", "=", "<<"), lv)) return(1)
    if (ustrregexm(v, "^[-+]?(\.[0-9]+|[0-9][0-9_]*(\.[0-9_]*)?)([eE][-+]?[0-9]+)?$")) return(1)
    if (ustrregexm(v, "^[-+]?0[xXoObB][0-9a-fA-F_]+$")) return(1)
    if (ustrregexm(v, "^[-+]?[0-9][0-9_]*(:[0-5]?[0-9])+(\.[0-9_]*)?$")) return(1)
    if (ustrregexm(lv, "^[-+]?\.(inf|nan)$")) return(1)
    if (ustrregexm(v, "^[0-9]{4}-[0-9]{1,2}-[0-9]{1,2}")) return(1)
    return(0)
}

// THE WRITER HELPER: v as a YAML scalar. A line end becomes a space and a
// carriage return is dropped, as escape_yaml_string does. always = 1 quotes
// it in any case (names, descriptions, versions, stamps: the fields the
// Python parser always quotes); always = 0 quotes it only when plain YAML
// would misread it (ids, codes, agency, urls). Quoting is single quotes
// with ' doubled, YAML's one escape there.
string scalar _xmltoyaml_yaml_scalar(string scalar v0, real scalar always)
{
    string scalar v

    v = subinstr(subinstr(v0, char(10), " "), char(13), "")
    if (always | _xmltoyaml_yaml_needsq(v)) return("'" + subinstr(v, "'", "''") + "'")
    return(v)
}

// THE READER HELPER: undoes _xmltoyaml_yaml_scalar, and reads what the Python
// parser writes. 'single' gives single with '' read as '; "double" gives
// double with \" \\ \n \t \/ read; anything else is returned trimmed, as
// written: a plain null is the text null (the Python parser writes codes
// unquoted, and the writer writes an empty value as '').
string scalar _xmltoyaml_yaml_unscalar(string scalar v0)
{
    real scalar   n, k
    string scalar v, out, c

    v = strtrim(v0)
    n = strlen(v)
    if (n >= 2 & substr(v, 1, 1) == "'" & substr(v, -1, 1) == "'") {
        return(subinstr(substr(v, 2, n - 2), "''", "'"))
    }
    if (n >= 2 & substr(v, 1, 1) == char(34) & substr(v, -1, 1) == char(34)) {
        v   = substr(v, 2, n - 2)
        out = ""
        for (k = 1; k <= strlen(v); k++) {
            c = substr(v, k, 1)
            if (c == char(92) & k < strlen(v)) {
                k++
                c = substr(v, k, 1)
                if      (c == "n") c = char(10)
                else if (c == "t") c = char(9)
            }
            out = out + c
        }
        return(out)
    }
    return(v)
}

// ---- END shared YAML and XML helpers ----

// ---- The public command's Stata path (this file only) ----

// The whole output file (or the items, appended): the _metadata: header,
// then "  - id:" items, each with its name when the type has one (the
// English name, else the first Latin-script one, else the id). Every value
// goes through _xmltoyaml_yaml_scalar. Lines end with LF. Reads its
// arguments from the caller's locals. Returns the number of items.
real scalar _xmltoyaml_write_items()
{
    string colvector E
    string scalar    tag, nel, e, head, id, nm, outfile
    real scalar      fh, i, n, q

    outfile = st_local("outfile")
    tag     = strtrim(subinstr(st_local("opentag"), "<", ""))
    nel     = st_local("nameelement")
    E       = _xmltoyaml_xml_elements(_xmltoyaml_xml_readall(st_local("inputfile")), tag)
    if (st_local("append") != "") fh = fopen(outfile, "a")
    else {
        if (fileexists(outfile)) unlink(outfile)
        fh = fopen(outfile, "w")
        fwrite(fh, "_metadata:" + char(10))
        fwrite(fh, "  platform: stata" + char(10))
        fwrite(fh, "  version: " + _xmltoyaml_yaml_scalar(st_local("version"), 1) + char(10))
        fwrite(fh, "  synced_at: " + _xmltoyaml_yaml_scalar(st_local("syncedat"), 1) + char(10))
        if (st_local("source") != "") {
            fwrite(fh, "  source: " + _xmltoyaml_yaml_scalar(st_local("source"), 1) + char(10))
        }
        fwrite(fh, "  agency: " + _xmltoyaml_yaml_scalar(st_local("agency"), 0) + char(10))
        fwrite(fh, "  content_type: " + _xmltoyaml_yaml_scalar(st_local("contenttype"), 0) + char(10))
        if (st_local("codelistid") != "") {
            fwrite(fh, "  codelist_id: " + _xmltoyaml_yaml_scalar(st_local("codelistid"), 0) + char(10))
        }
        if (st_local("codelistname") != "") {
            fwrite(fh, "  codelist_name: " + _xmltoyaml_yaml_scalar(st_local("codelistname"), 1) + char(10))
        }
        fwrite(fh, _xmltoyaml_yaml_scalar(st_local("listname"), 0) + ":" + char(10))
    }
    n = 0
    for (i = 1; i <= rows(E); i++) {
        e = E[i]
        q = strpos(e, ">")
        if (q == 0) continue
        head = substr(e, 1, q - 1)
        id   = _xmltoyaml_xml_attr(head, st_local("idattr"))
        if (id == "") continue
        fwrite(fh, "  - id: " + _xmltoyaml_yaml_scalar(id, 0) + char(10))
        if (nel != "") {
            nm = _xmltoyaml_xml_text(e, nel)
            if (nm == "") nm = id
            fwrite(fh, "    name: " + _xmltoyaml_yaml_scalar(nm, 1) + char(10))
        }
        n++
    }
    fclose(fh)
    return(n)
}

end
