*******************************************************************************
* uxml_lib.do - D1 spike: an SDMX-ML reader in Mata
*
* Defines Mata functions; run it once per session (do uxml_lib.do).
*
*   uxml_slurp(file)        the whole file as one Mata string (no macro limit)
*   uxml_parse(s)           elements in document order: name, attributes,
*                           the text after the opening tag, parent element
*   uxml_attr(attrs, a)     one attribute's value, entities decoded
*   uxml_codes(x, ...)      every str:Code of every str:Codelist: codelist,
*                           code, URN, parent, and each name and description
*                           with its xml:lang
*   uxml_components(x, ...) every dimension, time dimension, attribute and
*                           primary measure declared in a DSD (under
*                           DimensionList, AttributeList, MeasureList):
*                           kind, id, position, concept and codelist
*   uxml_text_en(...)       Python's rule (unicefdata_xml2yaml.get_text_en):
*                           the first non-empty English text, else the first
*                           non-empty Latin-script one, else the fallback
*
* Limits of the spike, stated: a '>' inside an attribute value, CDATA and
* single-quoted attribute values are not handled (none occurs in the
* fixtures or, as far as known, in the UNICEF warehouse's SDMX-ML).
*******************************************************************************

mata:
mata set matastrict on

struct uxml {
    string colvector name, attrs, text
    real colvector   parent
}

string scalar uxml_slurp(string scalar fn)
{
    real scalar   fh
    string scalar s
    string matrix chunk

    fh = fopen(fn, "r")
    s = ""
    while ((chunk = fread(fh, 1048576)) != J(0, 0, "")) s = s + chunk
    fclose(fh)
    return(s)
}

string scalar uxml_unescape(string scalar s)
{
    string scalar r

    if (!strpos(s, "&")) return(s)
    r = subinstr(s, "&lt;", "<")
    r = subinstr(r, "&gt;", ">")
    r = subinstr(r, "&apos;", "'")
    r = subinstr(r, "&#39;", "'")
    r = subinstr(r, "&quot;", char(34))
    r = subinstr(r, "&#34;", char(34))
    r = subinstr(r, "&#10;", char(10))
    r = subinstr(r, "&#13;", char(13))
    r = subinstr(r, "&#9;", char(9))
    r = subinstr(r, "&amp;", "&")
    return(r)
}

struct uxml scalar uxml_parse(string scalar s)
{
    struct uxml scalar x
    transmorphic       t
    string rowvector   parts
    real colvector     stack
    real scalar        i, n, k, gt, sp, depth, self
    string scalar      p, tag, c

    t = tokeninit("", "<", "", 0, 0)
    tokenset(t, s)
    parts = tokengetall(t)
    n = cols(parts)
    x.name = J(n, 1, "")
    x.attrs = J(n, 1, "")
    x.text = J(n, 1, "")
    x.parent = J(n, 1, 0)
    stack = J(n, 1, 0)
    depth = 0
    k = 0
    for (i = 2; i <= n; i++) {
        if (parts[i - 1] != "<") continue
        p = parts[i]
        if (p == "<") continue
        gt = strpos(p, ">")
        if (gt == 0) continue
        tag = substr(p, 1, gt - 1)
        c = substr(tag, 1, 1)
        if (c == "?" | c == "!") continue
        if (c == "/") {
            if (depth > 0) depth--
            continue
        }
        self = (substr(tag, strlen(tag), 1) == "/")
        if (self) tag = substr(tag, 1, strlen(tag) - 1)
        tag = subinstr(subinstr(subinstr(tag, char(9), " "), char(10), " "), char(13), " ")
        sp = strpos(tag, " ")
        k++
        if (sp) {
            x.name[k] = substr(tag, 1, sp - 1)
            x.attrs[k] = strtrim(substr(tag, sp + 1, .))
        }
        else x.name[k] = tag
        x.text[k] = substr(p, gt + 1, .)
        x.parent[k] = (depth > 0 ? stack[depth] : 0)
        if (!self) {
            depth++
            stack[depth] = k
        }
    }
    x.name = x.name[|1 \ max((k, 1))|]
    x.attrs = x.attrs[|1 \ max((k, 1))|]
    x.text = x.text[|1 \ max((k, 1))|]
    x.parent = x.parent[|1 \ max((k, 1))|]
    if (k == 0) {
        x.name = J(0, 1, "")
        x.attrs = J(0, 1, "")
        x.text = J(0, 1, "")
        x.parent = J(0, 1, .)
    }
    return(x)
}

string scalar uxml_attr(string scalar attrs, string scalar a)
{
    real scalar   p, q
    string scalar r

    p = strpos(" " + attrs, " " + a + "=" + char(34))
    if (!p) return("")
    r = substr(attrs, p + strlen(a) + 2, .)
    q = strpos(r, char(34))
    if (!q) return("")
    return(uxml_unescape(substr(r, 1, q - 1)))
}

real scalar uxml_nonlatin(string scalar s)
{
    return(ustrregexm(s, "[؀-ۿЀ-ӿ一-鿿]"))
}

// The label corrections of unicefdata_xml2yaml._LABEL_CORRECTIONS (exact
// match). In production this table is generated from the Python one.
string scalar uxml_correct(string scalar s)
{
    if (s == "SDS Susceptiblity") return("SDS Susceptibility")
    return(s)
}

// texts, langs: one entity's names (or descriptions), document order
string scalar uxml_text_en(string colvector texts, string colvector langs,
                           string scalar fallback)
{
    real scalar   i
    string scalar latin, tx

    latin = ""
    for (i = 1; i <= rows(texts); i++) {
        tx = texts[i]
        if (tx == "") continue
        if (langs[i] == "en") return(uxml_correct(tx))
        if (latin == "" & !uxml_nonlatin(tx)) latin = tx
    }
    if (latin != "") return(uxml_correct(latin))
    return(uxml_correct(fallback))
}

// Codes: C is ncodes x 4 (codelist, code, urn, parent); T is ntexts x 4
// (row of C, kind name|description, lang, text), document order.
void uxml_codes(struct uxml scalar x, string matrix C, string matrix T)
{
    real scalar    n, i, nc, nt, p, pp
    real colvector code_of

    n = rows(x.name)
    code_of = J(n, 1, 0)
    C = J(n, 4, "")
    T = J(n, 4, "")
    nc = 0
    nt = 0
    for (i = 1; i <= n; i++) {
        if (x.name[i] == "str:Code") {
            nc++
            code_of[i] = nc
            p = x.parent[i]
            C[nc, 1] = (p > 0 ? uxml_attr(x.attrs[p], "id") : "")
            C[nc, 2] = uxml_attr(x.attrs[i], "id")
            C[nc, 3] = uxml_attr(x.attrs[i], "urn")
            continue
        }
        p = x.parent[i]
        if (p == 0) continue
        if ((x.name[i] == "com:Name" | x.name[i] == "com:Description") & code_of[p] > 0) {
            nt++
            T[nt, 1] = strofreal(code_of[p])
            T[nt, 2] = (x.name[i] == "com:Name" ? "name" : "description")
            T[nt, 3] = uxml_attr(x.attrs[i], "xml:lang")
            T[nt, 4] = ustrtrim(uxml_unescape(x.text[i]))
            continue
        }
        if (x.name[i] == "Ref" & x.name[p] == "str:Parent") {
            pp = x.parent[p]
            if (pp > 0) {
                if (code_of[pp] > 0) C[code_of[pp], 4] = uxml_attr(x.attrs[i], "id")
            }
        }
    }
    C = (nc ? C[|1, 1 \ nc, 4|] : J(0, 4, ""))
    T = (nt ? T[|1, 1 \ nt, 4|] : J(0, 4, ""))
}

// Components: K is ncomp x 5 (kind, id, position, concept, codelist)
void uxml_components(struct uxml scalar x, string matrix K)
{
    real scalar    n, i, k, p, a, steps
    real colvector comp_of
    string scalar  nm

    n = rows(x.name)
    comp_of = J(n, 1, 0)
    K = J(n, 5, "")
    k = 0
    for (i = 1; i <= n; i++) {
        nm = x.name[i]
        if ((nm == "str:Dimension" | nm == "str:TimeDimension" | nm == "str:MeasureDimension" |
            nm == "str:Attribute" | nm == "str:PrimaryMeasure") & x.parent[i] > 0) {
            // a declaration, not a reference inside an AttributeRelationship
            p = x.parent[i]
            if (x.name[p] != "str:DimensionList" & x.name[p] != "str:AttributeList" &
                x.name[p] != "str:MeasureList") continue
            k++
            comp_of[i] = k
            K[k, 1] = substr(nm, 5, .)
            K[k, 2] = uxml_attr(x.attrs[i], "id")
            K[k, 3] = uxml_attr(x.attrs[i], "position")
            continue
        }
        if (nm != "Ref") continue
        p = x.parent[i]
        if (p == 0) continue
        // the component this reference sits in: walk up at most four levels
        a = x.parent[p]
        steps = 0
        while (a > 0 & steps < 4) {
            if (comp_of[a] > 0) break
            a = x.parent[a]
            steps++
        }
        if (a == 0) continue
        if (comp_of[a] == 0) continue
        if (x.name[p] == "str:ConceptIdentity") K[comp_of[a], 4] = uxml_attr(x.attrs[i], "id")
        else if (x.name[p] == "str:Enumeration") K[comp_of[a], 5] = uxml_attr(x.attrs[i], "id")
    }
    K = (k ? K[|1, 1 \ k, 5|] : J(0, 5, ""))
}

// One field for a tab-separated line: \ t n r escaped as in the reference
string scalar uxml_tsv(string scalar s)
{
    string scalar r
    r = subinstr(s, "\", "\\")
    r = subinstr(r, char(9), "\t")
    r = subinstr(r, char(10), "\n")
    r = subinstr(r, char(13), "\r")
    return(r)
}

// Write the spike's outputs: codes (with the English rule applied), all
// texts, components; and return the number of texts with invalid UTF-8.
real scalar uxml_write(string matrix C, string matrix T, string matrix K,
                       string scalar stem)
{
    real scalar      fh, i, j, bad, lo, hi
    real colvector   row
    string colvector tx, lg, dtx, dlg
    string scalar    name_en, desc_en

    bad = 0
    row = strtoreal(T[., 1])
    // codes: codelist code urn parent name_en desc_en
    if (fileexists(stem + "_codes.tsv")) unlink(stem + "_codes.tsv")
    fh = fopen(stem + "_codes.tsv", "w")
    lo = 1
    for (i = 1; i <= rows(C); i++) {
        // T is in document order, so a code's texts are one run of rows
        hi = lo - 1
        while (hi + 1 <= rows(T)) {
            if (row[hi + 1] != i) break
            hi++
        }
        tx = J(0, 1, ""); lg = J(0, 1, ""); dtx = J(0, 1, ""); dlg = J(0, 1, "")
        for (j = lo; j <= hi; j++) {
            if (T[j, 2] == "name") {
                tx = tx \ T[j, 4]
                lg = lg \ T[j, 3]
            }
            else {
                dtx = dtx \ T[j, 4]
                dlg = dlg \ T[j, 3]
            }
        }
        lo = hi + 1
        name_en = uxml_text_en(tx, lg, C[i, 2])
        desc_en = uxml_text_en(dtx, dlg, "")
        fput(fh, uxml_tsv(C[i, 1]) + char(9) + uxml_tsv(C[i, 2]) + char(9) +
            uxml_tsv(C[i, 3]) + char(9) + uxml_tsv(C[i, 4]) + char(9) +
            uxml_tsv(name_en) + char(9) + uxml_tsv(desc_en))
    }
    fclose(fh)
    // texts: codelist code kind lang text
    if (fileexists(stem + "_texts.tsv")) unlink(stem + "_texts.tsv")
    fh = fopen(stem + "_texts.tsv", "w")
    for (j = 1; j <= rows(T); j++) {
        if (ustrinvalidcnt(T[j, 4]) > 0) bad++
        fput(fh, uxml_tsv(C[row[j], 1]) + char(9) + uxml_tsv(C[row[j], 2]) + char(9) +
            T[j, 2] + char(9) + uxml_tsv(T[j, 3]) + char(9) + uxml_tsv(T[j, 4]))
    }
    fclose(fh)
    // components: kind id position concept codelist
    if (fileexists(stem + "_components.tsv")) unlink(stem + "_components.tsv")
    fh = fopen(stem + "_components.tsv", "w")
    for (i = 1; i <= rows(K); i++) {
        fput(fh, K[i, 1] + char(9) + uxml_tsv(K[i, 2]) + char(9) + K[i, 3] +
            char(9) + uxml_tsv(K[i, 4]) + char(9) + uxml_tsv(K[i, 5]))
    }
    fclose(fh)
    return(bad)
}

end
