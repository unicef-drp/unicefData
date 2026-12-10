*******************************************************************************
* _yaml_fastread
*! v 3.0.1   09Dec2026               by Joao Pedro Azevedo (UNICEF)
* Fast-read parser (opt-in): the canonical parser, in Mata
*
* v3.0.1: a quoted value over several lines is read whole, as the
*   canonical parser reads it (#61).
* v3.0.0: rewritten as a Mata port of the canonical parser in yaml_read.
*   It returns the same variables (key value level parent type), the same
*   keys and the same rows, and it is many times faster. No line is
*   expanded as a Stata macro, so backticks and "' pairs are read (#51).
*   Lines longer than 32,768 characters are read whole.
* v2.1.0 and before: a separate layout (key field value list line).
*
* Output: the canonical layout, filled into the current (empty) dataset,
* whose variables yaml read has created:
*   key    (str)  - flattened key (parent_child), list items parent_N
*   value  (str)  - value
*   level  (int)  - nesting level (1 = root)
*   parent (str)  - parent key
*   type   (str)  - string numeric boolean null parent list_item list_map
*
* Options:
*   fields(list)    - as the canonical parser: keep keys that end in
*                     _field, or are field
*   listkeys(list)  - keep list items only under these lists (by the
*                     list's key, or its last part)
*   blockscalars    - capture | and > block scalars (as canonical)
*   rawkeys         - keep keys as written (as canonical)
*
* Returns r(n_keys) (rows parsed) and r(max_level).
*******************************************************************************

program define _yaml_fastread, rclass
    version 14.0

    syntax using/ [, FIELDS(string) LISTKEYS(string) BLOCKSCALARS RAWKEYS]

    mata: _yfr_parse(st_local("using"), ("`blockscalars'" != ""), ("`rawkeys'" != ""))
    local n_keys = `_yfr_nkeys'
    local max_level = `_yfr_maxl'

    * fields(): the canonical filter. listkeys(): list items are kept only
    * under these lists (other rows are left to fields()).
    local fields_list = lower(subinstr(`"`fields'"', ";", " ", .))
    local list_list = lower(subinstr(`"`listkeys'"', ";", " ", .))
    if (`"`fields_list'"' != "" | `"`list_list'"' != "") {
        quietly {
            gen byte _keep = (`"`fields_list'"' == "")
            foreach f of local fields_list {
                replace _keep = 1 if regexm(lower(key), "_`f'$") | lower(key) == "`f'"
            }
            if (`"`list_list'"' != "") {
                replace _keep = 0 if type == "list_item"
                foreach k of local list_list {
                    replace _keep = 1 if type == "list_item" & ///
                        (regexm(lower(parent), "_`k'$") | lower(parent) == "`k'")
                }
            }
            keep if _keep
            drop _keep
        }
    }

    return scalar n_keys = `n_keys'
    return scalar max_level = `max_level'
end

*-------------------------------------------------------------------------------
* Mata, compiled when this file loads. _yfr_parse() follows the canonical
* parser in yaml_read.ado step for step (indent levels, parent stack, list
* index, sequence-of-mappings state), so that both return the same rows.
* A change to one must be made to the other; QA REG-22 compares them.
* Lines are Mata strings and are never expanded into Stata macros.
*-------------------------------------------------------------------------------
version 14.0
capture mata: mata drop _yfr_parse()
capture mata: mata drop _yfr_emit()
capture mata: mata drop _yfr_isnum()
capture mata: mata drop _yfr_seq()
capture mata: mata drop _yfr_qend()
capture mata: mata drop _yfr_ind()
capture mata: mata drop _yfr_lines()
capture mata: mata drop _yfr_addl()
capture mata: mata drop _yfr_width()
capture mata: mata drop _yfr_dqend()
capture mata: mata drop _yfr_qopen()
capture mata: mata drop _yfr_qfold()

mata:

// the file's lines, without their line ends. Not cat(): it reads with
// fget(), which returns at most 32,768 characters at a time, so a longer
// line (a flow list of every country code, say) came back cut in pieces.
// fgetnl() has the same limit but keeps the newline, so a piece without
// one is the start of a longer line and is joined to what follows.
// Lines end where Stata's file read ends them (the canonical parser):
// at CRLF, at LF, and at a lone CR.
string colvector _yfr_lines(string scalar path)
{
    real scalar fh, m
    string scalar s, cur
    string colvector L

    fh = fopen(path, "r")
    L = J(1024, 1, "")
    m = 0
    cur = ""
    while ((s = fgetnl(fh)) != J(0, 0, "")) {
        cur = cur + s
        if (substr(cur, strlen(cur), 1) != char(10)) continue
        _yfr_addl(L, m, substr(cur, 1, strlen(cur) - 1))
        cur = ""
    }
    fclose(fh)
    if (cur != "") _yfr_addl(L, m, cur)
    return(m ? L[|1 \ m|] : J(0, 1, ""))
}

// append the lines of s, a line without its LF: a CR just before the LF is
// part of the line end; any other CR ends a line
void _yfr_addl(string colvector L, real scalar m, string scalar s)
{
    real scalar n, c

    n = strlen(s)
    if (n) {
        if (substr(s, n, 1) == char(13)) s = substr(s, 1, n - 1)
    }
    while ((c = strpos(s, char(13))) > 0) {
        if (m == rows(L)) L = L \ J(rows(L), 1, "")
        m++
        L[m] = substr(s, 1, c - 1)
        s = substr(s, c + 1, .)
    }
    if (m == rows(L)) L = L \ J(rows(L), 1, "")
    m++
    L[m] = s
}

// number of leading spaces (as _yaml_line)
real scalar _yfr_ind(string scalar s)
{
    real scalar i, n

    n = strlen(s)
    i = 1
    while (i <= n) {
        if (substr(s, i, 1) != " ") break
        i++
    }
    return(i - 1)
}

// position of the quote that closes the single-quoted scalar opening v
// (as _yaml_qend); 0 if it never closes
real scalar _yfr_qend(string scalar v)
{
    real scalar i, n

    n = strlen(v)
    i = 2
    while (i <= n) {
        if (substr(v, i, 1) == char(39)) {
            if (substr(v, i + 1, 1) == char(39)) {
                i = i + 2
                continue
            }
            return(i)
        }
        i++
    }
    return(0)
}

// position of the quote closing the double-quoted scalar that opens v (as
// _yaml_dqend); 0 if it never closes
real scalar _yfr_dqend(string scalar v)
{
    real scalar i, n
    string scalar c

    n = strlen(v)
    i = 2
    while (i <= n) {
        c = substr(v, i, 1)
        if (c == char(92)) {
            i = i + 2
            continue
        }
        if (c == char(34)) return(i)
        i++
    }
    return(0)
}

// 1 if v opens a quoted scalar that does not close on its line (as
// _yaml_qopen, #61)
real scalar _yfr_qopen(string scalar v)
{
    string scalar f

    f = substr(v, 1, 1)
    if (f == char(39)) return(_yfr_qend(v) == 0)
    if (f == char(34)) return(_yfr_dqend(v) == 0)
    return(0)
}

// the quoted scalar v that opens on line i (indented ind), run on over the
// next lines up to its closing quote and folded as YAML folds it (as the
// canonical parser, #61). Only if the quote closes before the end of the
// file and before a line no deeper than ind: v becomes the joined value, i
// the last line read, and the result is 1. Otherwise v and i are left as
// they were and the result is 0.
real scalar _yfr_qfold(string colvector L, real scalar i, string scalar v,
    real scalar ind)
{
    real scalar j, N, nb, k
    string scalar nt, w

    N = rows(L)
    nb = 0
    w = v
    for (j = i + 1; j <= N; j++) {
        nt = strtrim(L[j])
        if (nt == "") {
            nb++
            continue
        }
        if (_yfr_ind(L[j]) <= ind) return(0)
        if (nb == 0) w = w + " "
        for (k = 1; k <= nb; k++) w = w + char(10)
        w = w + nt
        nb = 0
        if (!_yfr_qopen(w)) {
            v = w
            i = j
            return(1)
        }
    }
    return(0)
}

// the list item opens a mapping (as _yaml_seq)
real scalar _yfr_seq(string scalar v)
{
    string scalar f, rest
    real scalar e

    f = substr(v, 1, 1)
    if (f == char(39)) {
        e = _yfr_qend(v)
        rest = (e ? substr(v, e + 1, .) : "")
        return(e > 0 & regexm(rest, "^[ ]*:([ ]|$)"))
    }
    return(f != char(34) & regexm(v, "^[^:#]+:([ ]|$)"))
}

// the canonical parser's number test: a value with no quote, backtick,
// dollar sign or backslash that confirm number accepts. confirm number
// also accepts a number too large for a double (1e400), which strtoreal()
// returns as missing.
real scalar _yfr_isnum(string scalar v)
{
    if (strpos(v, char(96)) | strpos(v, char(34)) | strpos(v, char(39)) |
        strpos(v, char(36)) | strpos(v, char(92))) return(0)
    if (v == "" | strpos(v, " ")) return(0)
    if (strtoreal(v) < .) return(1)
    return(regexm(v, "^[+-]?([0-9]+[.]?[0-9]*|[.][0-9]+)[eEdD][+-]?[0-9]+$"))
}

// key and parent are str244 when yaml read creates them; the canonical
// parser stores with replace, which widens a variable to a longer value
// (str2045, then strL). Do the same before storing.
void _yfr_width(string scalar vn, string colvector s)
{
    real scalar w
    string scalar ty

    w = max(strlen(s))
    ty = st_vartype(vn)
    if (ty == "strL" | w <= strtoreal(substr(ty, 4, .))) return
    stata("quietly recast " + (w > 2045 ? "strL" : "str" + strofreal(w)) + " " + vn)
}

// append a row (key, value, parent, type | level)
void _yfr_emit(string matrix S, real colvector Lv, real scalar n,
    string scalar k, string scalar v, real scalar lev,
    string scalar p, string scalar ty)
{
    if (n >= rows(S)) {
        S = S \ J(rows(S) + 16, 4, "")
        Lv = Lv \ J(rows(Lv) + 16, 1, .)
    }
    n++
    S[n, .] = (k, v, p, ty)
    Lv[n] = lev
}

void _yfr_parse(string scalar path, real scalar blk, real scalar raw)
{
    string colvector L, par, mik
    string matrix S
    real colvector Lv, indl, mix
    string scalar t, ps, lastk, key, val, fk, lk, ip, ty, tp, nt, bsty, bval, f, rest
    real scalar N, i, j, k, n, ind, cur, nl, lev, maxl, li, isl, lv, fl, e, c
    real scalar cpos, wq, q, n0, vn, joined, isblk, boolv, nullv, nind, qj

    L = _yfr_lines(path)
    N = rows(L)
    S = J(N + 16, 4, "")
    Lv = J(N + 16, 1, .)
    n = 0
    // a line can open at most two levels
    indl = J(2 * N + 4, 1, 0)
    mix = indl
    par = J(2 * N + 4, 1, "")
    mik = par

    cur = 0
    ps = ""
    nl = 1
    indl[1] = 0
    par[1] = ""
    li = 0
    lastk = ""
    maxl = 0
    key = ""
    val = ""

    for (i = 1; i <= N; i++) {
        t = strtrim(L[i])
        ind = _yfr_ind(L[i])
        if (t == "" | substr(t, 1, 1) == "#") continue
        isl = (substr(t, 1, 2) == "- ")

        // indent changes: the parent hierarchy
        if (ind > cur) {
            nl++
            indl[nl] = ind
            par[nl] = ps
        }
        else if (ind < cur) {
            fl = 1
            for (k = nl; k >= 1; k--) {
                if (indl[k] == ind) {
                    fl = k
                    break
                }
                else if (indl[k] < ind) {
                    fl = k
                    break
                }
            }
            for (k = fl + 1; k <= nl; k++) mik[k] = ""
            ps = par[fl]
            nl = fl
        }
        else {
            if (!isl) ps = par[nl]
        }
        cur = ind
        lev = nl
        if (lev > maxl) maxl = lev

        // a sequence-of-mappings item: a structural <list>_N row, and its
        // inline first pair read as a key line two columns deeper
        if (isl) {
            ip = strtrim(substr(t, 3, .))
            if (_yfr_seq(ip)) {
                lv = nl
                if (mik[lv] != "") {
                    lk = mik[lv]
                }
                else {
                    lk = lastk
                    if (ps != "" & strpos(lastk, ps) != 1) lk = ps + "_" + lastk
                    mik[lv] = lk
                    mix[lv] = 0
                }
                mix[lv] = mix[lv] + 1
                fk = lk + "_" + strofreal(mix[lv])
                _yfr_emit(S, Lv, n, fk, "", lev, lk, "list_map")
                nl++
                indl[nl] = ind + 2
                par[nl] = fk
                ps = fk
                cur = ind + 2
                ind = ind + 2
                lev = nl
                if (lev > maxl) maxl = lev
                t = ip
                isl = 0
            }
        }

        if (isl) {
            // a list item: <list>_N, type list_item
            val = strtrim(substr(t, 3, .))
            if (_yfr_qopen(val)) (void) _yfr_qfold(L, i, val, ind)
            n0 = strlen(val)
            f = substr(val, 1, 1)
            if (n0 >= 2 & f == substr(val, n0, 1) & (f == char(34) | f == char(39))) {
                val = substr(val, 2, n0 - 2)
                if (f == char(39)) val = subinstr(val, char(39) + char(39), char(39))
            }
            li++
            fk = lastk + "_" + strofreal(li)
            if (ps != "" & ps != lastk) {
                if (strpos(lastk, ps) != 1) fk = ps + "_" + lastk + "_" + strofreal(li)
            }
            tp = lastk
            if (ps != "" & strpos(lastk, ps) != 1) tp = ps + "_" + lastk
            _yfr_emit(S, Lv, n, fk, val, lev, tp, "list_item")
            continue
        }

        li = 0
        mik[nl] = ""

        // split the key line: after the closing quote of a single-quoted
        // key, else at the first colon
        cpos = 0
        if (substr(t, 1, 1) == char(39)) {
            e = _yfr_qend(t)
            if (e) {
                rest = substr(t, e + 1, .)
                c = strpos(rest, ":")
                if (c) {
                    if (strtrim(substr(rest, 1, c - 1)) == "") {
                        cpos = e + c
                        key = substr(t, 1, e)
                        val = strtrim(substr(rest, c + 1, .))
                    }
                }
            }
        }
        if (!cpos) {
            c = strpos(t, ":")
            cpos = c
            if (c) {
                key = strtrim(substr(t, 1, c - 1))
                val = strtrim(substr(t, c + 1, .))
            }
        }
        if (!cpos) continue

        // a quoted value that does not close on its line runs on over the
        // next lines up to the closing quote (#61); kept as written if it
        // never closes (_yfr_qfold)
        qj = 0
        if (_yfr_qopen(val)) qj = _yfr_qfold(L, i, val, ind)

        // strip one matching pair of outer quotes and classify (_yaml_q)
        n0 = strlen(val)
        f = substr(val, 1, 1)
        q = (n0 >= 2 & f == substr(val, n0, 1) & (f == char(34) | f == char(39)))
        if (q) {
            val = substr(val, 2, n0 - 2)
            if (f == char(39)) val = subinstr(val, char(39) + char(39), char(39))
        }
        wq = q
        isblk = (!q & (val == "|" | val == "|-" | val == ">" | val == ">-"))
        boolv = 2 * (val == "false" | val == "False" | val == "FALSE" | val == "no" | val == "No" | val == "NO") +
            (val == "true" | val == "True" | val == "TRUE" | val == "yes" | val == "Yes" | val == "YES")
        nullv = (val == "null" | val == "~")

        // block scalar: the lines indented deeper than the key
        if (blk & isblk) {
            bsty = val
            bval = ""
            for (j = i + 1; j <= N; j++) {
                nt = strtrim(L[j])
                nind = _yfr_ind(L[j])
                if (nt != "" & nind <= ind) break
                if (nt != "") {
                    if (bval == "") bval = nt
                    else bval = bval + ((bsty == "|" | bsty == "|-") ? char(10) : " ") + nt
                }
            }
            i = j - 1
            val = bval
        }

        // continuation lines of a plain scalar
        vn = strlen(val)
        joined = 0
        if (vn > 0 & !isblk & !qj) {
            for (j = i + 1; j <= N; j++) {
                nt = strtrim(L[j])
                nind = _yfr_ind(L[j])
                if (nind <= ind | nt == "" | substr(nt, 1, 1) == "#" |
                    substr(nt, 1, 2) == "- " | strpos(nt, ": ") > 0) break
                if (substr(nt, strlen(nt), 1) == ":") break
                val = val + " " + nt
                joined = 1
            }
            i = j - 1
        }
        if (joined) {
            // re-classify the joined value (no second strip)
            isblk = (val == "|" | val == "|-" | val == ">" | val == ">-")
            boolv = 2 * (val == "false" | val == "False" | val == "FALSE" | val == "no" | val == "No" | val == "NO") +
                (val == "true" | val == "True" | val == "TRUE" | val == "yes" | val == "Yes" | val == "YES")
            nullv = (val == "null" | val == "~")
            vn = strlen(val)
        }

        // the full key, folded unless rawkeys
        fk = key
        if (ps != "") fk = ps + "_" + key
        if (!raw) fk = subinstr(subinstr(subinstr(fk, " ", "_"), "-", "_"), ".", "_")
        tp = ps

        if (vn == 0 & !wq) {
            ty = "parent"
            lastk = fk
        }
        else {
            ty = ""
            if (wq) ty = "string"
            else if (_yfr_isnum(val)) ty = "numeric"
            if (ty == "" & boolv == 1) {
                ty = "boolean"
                val = "1"
            }
            else if (ty == "" & boolv == 2) {
                ty = "boolean"
                val = "0"
            }
            else if (ty == "" & nullv) {
                ty = "null"
                val = ""
            }
            else if (ty == "") {
                ty = "string"
            }
            lastk = fk
        }
        _yfr_emit(S, Lv, n, fk, val, lev, tp, ty)
        if (ty == "parent") ps = fk
    }

    st_local("_yfr_nkeys", strofreal(n))
    st_local("_yfr_maxl", strofreal(maxl))
    if (n == 0) return
    _yfr_width("key", S[|1, 1 \ n, 1|])
    _yfr_width("parent", S[|1, 3 \ n, 3|])
    st_addobs(n)
    st_sstore((1::n), st_varindex(("key", "value", "parent", "type")), S[|1, 1 \ n, 4|])
    st_store((1::n), st_varindex("level"), Lv[|1 \ n|])
}

end
