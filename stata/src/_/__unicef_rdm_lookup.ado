*******************************************************************************
* __unicef_rdm_lookup.ado
*! v 1.2.0  17Aug2026               by Joao Pedro Azevedo (UNICEF)
* Scan an RDM-enriched unicefData YAML file for one indicator block and
* return every scalar field as r(f_<fieldname>)
*
* Works on both metadata files produced by the RDM sync pipeline
* (docs/RDM_INTEGRATION_PLAN.md):
*   _unicefdata_indicators.yaml         - short enrichment fields
*   _unicefdata_indicator_details.yaml  - long-form texts (on demand)
*
* Layout assumption (pinned enrichment schema):
*   indicators:
*     <CODE>:            <- 2-space indent
*       key: value       <- 4-space indent, single-line scalar values
*         continuation   <- 6+-space indent: defensive rejoin with one space
*                           (regeneration guarantees single-line scalars)
*
* Values may be plain, 'single-quoted' (with '' escapes), "double-quoted"
* (with \" and \\ escapes), or a BLOCK SCALAR (literal | / folded >, with the
* -, + and explicit-indent indicators); quotes are stripped and unescaped.
* YAML null is normalized to empty.
*
* Unreleased: BLOCK SCALARS.  Python's card_to_yaml() and R's .card_to_yaml()
* write multi-paragraph long-form values as literal block scalars ("key: |-"
* followed by an indented body), so the previous reader - which treated every
* value as a single-line scalar - silently CORRUPTED those files: the block
* indicator "|-" leaked into the value, paragraphs collapsed into one line,
* and the blank line between paragraphs was read as "end of block", swallowing
* every key that followed.  The reader now understands block scalars:
*   - style   | literal (newlines kept) and > folded (single breaks -> space,
*             blank line -> newline)
*   - chomping - strip (no trailing newline), default clip (exactly one),
*             + keep (all trailing newlines)
*   - body indentation is auto-detected from the first non-empty body line and
*             stripped; deeper lines keep their extra indentation
*   - blank lines inside a block no longer terminate the indicator block
* Block values are stored verbatim (never unquoted), so a body that begins or
* ends with a quote character keeps it.  An explicit indentation indicator
* ("|2") is accepted and parsed, but the body indent is still auto-detected;
* that only differs for a block whose first body line is intentionally blank
* or extra-indented, which no writer in this ecosystem produces.
*
* Unreleased: OPTIONAL indent().  The block key is assumed at 2-space indent and
* its fields at 4 (the enrichment schema).  indent(N) reads a block whose key
* sits at column N+1 and whose fields sit at N+2 - so the same helper reads
*   - the shipped registry / details files          (default indent(2))
*   - their top-level "_metadata:" header block     (indent(0))
*   - a standalone indicator-card export written by
*     "unicefdata describe, saving()"               (indent(0))
* Default behavior is byte-identical to v1.2.0.
*
* v1.2.0: JSON-STYLE \n UNESCAPE.  Double-quoted scalars may carry literal
* two-character \n escapes (the RDM sync writes paragraph breaks as \n\n
* inside single-line double-quoted scalars).  The unquote step now converts
* \n to a real newline char(10), handling \\ BEFORE \n (JSON escape order)
* so an escaped backslash followed by n stays a literal backslash-n.
* Values reach locals/chars with real newlines; paragraph = char(10)char(10).
*
* v1.1.0: PARSING CORE REWRITTEN IN MATA.  The previous implementation
* evaluated raw YAML text inside compound-quoted macro expressions, so any
* line containing the two-character sequence double-quote-then-apostrophe
* ("') broke the parser with r(132), and values starting with an apostrophe
* and containing a closing parenthesis crashed r(133).  Mata string handling
* is immune to macro-quoting: lines are read with fget(), split on the first
* colon, unquoted/unescaped in Mata, and handed to Stata via st_local().
* Values travel to r() with the quote-safe ": copy local" idiom - raw file
* content is never interpolated into a macro EXPRESSION.
*
* Pure function: no globals, no side effects except file I/O
* Early termination: stops reading once the indicator block ends
*******************************************************************************

program define __unicef_rdm_lookup, rclass
    version 14.0

    syntax , YAMLfile(string) INDicator(string) [INDENT(integer 2) VERBOSE]

    quietly {
        local indicator_upper = upper("`indicator'")

        if (`indent' < 0) {
            noi di as err "indent() must be 0 or more"
            exit 198
        }

        capture confirm file "`yamlfile'"
        if (_rc != 0) {
            noi di as err `"file `yamlfile' not found"'
            exit 601
        }

        * ------------------------------------------------------------------
        * Mata parsing core: sets locals found, nfields, fieldlist, and
        * f_<key> for every scalar field in the block (quote-safe: values
        * arrive via st_local(), never through macro interpolation)
        * ------------------------------------------------------------------
        mata: _unicef_rdm_parse("`yamlfile'", "`indicator_upper'", `indent')

        if ("`verbose'" != "") {
            noi di as text "  __unicef_rdm_lookup: " as result "`indicator_upper'" ///
                as text " found=" as result "`found'" as text " fields=" as result "`nfields'"
        }
    } // end quietly

    *---------------------------------------------------------------------------
    * Return values via r() macros.  ": copy local" copies contents verbatim
    * (no expansion), so values containing quotes/backticks/dollars are safe.
    *---------------------------------------------------------------------------

    foreach key of local fieldlist {
        return local f_`key' : copy local f_`key'
    }
    * The matched block key EXACTLY as the file spells it.  Matching folds
    * case (a few registry codes are mixed-case, e.g.
    * TRGT_2030_PV_CHLD_AllPOP_NATPOVL), so the caller cannot recover the
    * canonical spelling from its own needle - the card returns THIS as r(code)
    * so Stata reports the same code Python and R do.
    return local key "`blockkey'"
    return local fields "`fieldlist'"
    return scalar nfields = `nfields'
    return scalar found = `found'

end


*******************************************************************************
* Mata: quote-safe parsing core.
*
* NOTE ON VISIBILITY: Mata functions compiled inside an ado-file are PRIVATE
* to that ado-file - they are callable only while a program from this file is
* executing.  Consumers that need their own quote-safe Mata helpers
* (_unicef_rdm_describe, _unicef_indicator_info, unicefdata) therefore embed
* their own copies; keep the implementations in sync.
*******************************************************************************

capture mata: mata drop _unicef_rdm_parse()
capture mata: mata drop _unicef_rdm_unquote()
capture mata: mata drop _unicef_rdm_blockhdr()
capture mata: mata drop _unicef_rdm_blockjoin()

mata:

// ---------------------------------------------------------------------------
// Is this value a YAML block-scalar header?  Returns the normalized header
// ("|", "|-", "|+", ">", ">-", ">+" - explicit indent digits dropped) or ""
// when the value is an ordinary scalar.  A header is the indicator character
// followed only by chomping/indent indicators and an optional # comment, so
// a real value that merely starts with "|" (e.g. "|x| notation") is not
// mistaken for one.
// ---------------------------------------------------------------------------
string scalar _unicef_rdm_blockhdr(string scalar v0)
{
    real scalar   i, n
    string scalar v, c, style, chomp

    v = strtrim(v0)
    if (v == "") return("")
    style = substr(v, 1, 1)
    if (style != "|" & style != ">") return("")

    chomp = ""
    n     = strlen(v)
    for (i = 2; i <= n; i++) {
        c = substr(v, i, 1)
        if (c == " ")  break                       // rest must be a comment
        if (c == "#")  break
        if (c == "-" | c == "+") {
            if (chomp != "") return("")            // two chomping indicators
            chomp = c
            continue
        }
        if (c >= "0" & c <= "9") continue          // explicit indent indicator
        return("")                                 // anything else: not a header
    }
    // whatever follows a space must be a comment, else this is not a header
    if (i <= n & substr(v, i, 1) == " ") {
        v = strtrim(substr(v, i, .))
        if (v != "" & substr(v, 1, 1) != "#") return("")
    }
    return(style + chomp)
}

// ---------------------------------------------------------------------------
// Assemble a block scalar from its (already de-indented) body lines.
//   literal "|"  keep every line break
//   folded  ">"  a single break between non-empty lines folds to a space;
//                a blank line is a real newline
//   chomping     "-" strip all trailing newlines, "" (clip) keep exactly one,
//                "+" keep every trailing newline
// ---------------------------------------------------------------------------
string scalar _unicef_rdm_blockjoin(string colvector buf, string scalar hdr)
{
    real scalar   n, i, folded
    string scalar out, chomp

    folded = (substr(hdr, 1, 1) == ">")
    chomp  = (strpos(hdr, "-") > 0 ? "s" : (strpos(hdr, "+") > 0 ? "k" : "c"))

    n = rows(buf)
    if (chomp != "k") {
        while (n > 0 & buf[n] == "") n--
    }
    if (n <= 0) return("")

    out = ""
    for (i = 1; i <= n; i++) {
        if (i == 1)                       out = buf[i]
        else if (!folded)                 out = out + char(10) + buf[i]
        else if (buf[i] == "")            out = out + char(10)
        else if (buf[i - 1] == "")        out = out + buf[i]
        else                              out = out + " " + buf[i]
    }
    if (chomp != "s") out = out + char(10)
    return(out)
}

// ---------------------------------------------------------------------------
// Parse one indicator block out of an RDM-enriched YAML file.
// Sets in the caller's frame: found (0/1), nfields, fieldlist, f_<key>...
// ---------------------------------------------------------------------------
void _unicef_rdm_parse(string scalar fname, string scalar code, real scalar keyind)
{
    real scalar   fh, in_block, found, nfields, plen, cpos, n, fldind
    real scalar   bs_on, bs_ind, cur_isblock, ind, strip
    string scalar line, pat, trimmed, key, cur_key, cur_val, fields, v, fpad
    string scalar bs_hdr, hdr
    string colvector bs_buf

    st_local("blockkey", "")
    fh = _fopen(fname, "r")
    if (fh < 0) {
        st_local("found", "0")
        st_local("nfields", "0")
        st_local("fieldlist", "")
        _error(601, "file " + fname + " could not be opened")
    }

    // Block key at column keyind+1, its fields two spaces deeper.  The
    // shipped enrichment schema is keyind = 2 (fields at 4).
    fldind = keyind + 2
    fpad   = (fldind > 0 ? sprintf("%" + strofreal(fldind) + "s", " ") : "")
    pat    = (keyind > 0 ? sprintf("%" + strofreal(keyind) + "s", " ") : "") +
             strupper(code) + ":"
    plen   = strlen(pat)

    in_block    = 0
    found       = 0
    nfields     = 0
    cur_key     = ""
    cur_val     = ""
    cur_isblock = 0
    fields      = ""
    bs_on       = 0
    bs_ind      = 0
    bs_hdr      = ""
    bs_buf      = J(0, 1, "")

    while ((line = fget(fh)) != J(0, 0, "")) {
        // defensive: strip a trailing CR left by CRLF files
        n = strlen(line)
        if (n > 0 & substr(line, n, 1) == char(13)) {
            line = substr(line, 1, n - 1)
        }

        if (in_block == 0) {
            // Look for "  CODE:" at the start of the line
            // (case-insensitive: a few registry codes are mixed-case,
            //  e.g. TRGT_2030_PV_CHLD_AllPOP_NATPOVL)
            if (strupper(substr(line, 1, plen)) == pat) {
                in_block = 1
                found    = 1
                // the key EXACTLY as the file spells it, so callers can report
                // the canonical stored code rather than the folded needle
                st_local("blockkey", strtrim(substr(line, keyind + 1,
                                              plen - keyind - 1)))
            }
            continue
        }

        if (bs_on) {
            // Inside a block scalar: blank lines belong to the block (they are
            // the paragraph separators), and any line indented deeper than a
            // field line is body.  Anything else ends the block and is then
            // handled as an ordinary line by the code below.
            if (strtrim(line) == "") {
                bs_buf = bs_buf \ ""
                continue
            }
            ind = strlen(line) - strlen(strltrim(line))
            if (ind > fldind) {
                if (bs_ind == 0)  bs_ind = ind
                strip  = (ind >= bs_ind ? bs_ind : ind)
                bs_buf = bs_buf \ substr(line, strip + 1, .)
                continue
            }
            cur_val = _unicef_rdm_blockjoin(bs_buf, bs_hdr)
            bs_on   = 0
        }

        trimmed = strtrim(line)
        if (trimmed == "") break                       // blank line: block over
        if (substr(line, 1, fldind) != fpad) break     // next indicator/top key

        if (substr(line, fldind + 1, 1) == " ") {
            // Deeper than a field line: defensive single-continuation rejoin
            // (regeneration guarantees single-line scalars, so this rarely fires)
            if (cur_key != "") cur_val = cur_val + " " + trimmed
            continue
        }

        // Field line: "    key: value" - split on the FIRST colon
        cpos = strpos(trimmed, ":")
        if (cpos > 1) {
            key = substr(trimmed, 1, cpos - 1)
            // Only accept keys that are valid macro-name suffixes
            if (strlen(key) <= 29 & regexm(key, "^[a-zA-Z_][a-zA-Z0-9_]*$")) {
                if (cur_key != "") {
                    v = (cur_isblock ? cur_val : _unicef_rdm_unquote(strtrim(cur_val)))
                    st_local("f_" + cur_key, v)
                    fields = fields + " " + cur_key
                    nfields = nfields + 1
                }
                cur_key     = key
                cur_val     = strtrim(substr(trimmed, cpos + 1, .))
                cur_isblock = 0
                hdr         = _unicef_rdm_blockhdr(cur_val)
                if (hdr != "") {
                    // Block scalar: the value is the indented body that follows
                    cur_isblock = 1
                    cur_val     = ""
                    bs_on       = 1
                    bs_ind      = 0
                    bs_hdr      = hdr
                    bs_buf      = J(0, 1, "")
                }
            }
        }
    }
    fclose(fh)

    // A block scalar that ran to end-of-file
    if (bs_on) cur_val = _unicef_rdm_blockjoin(bs_buf, bs_hdr)

    // Finalize the last pending field
    if (cur_key != "") {
        v = (cur_isblock ? cur_val : _unicef_rdm_unquote(strtrim(cur_val)))
        st_local("f_" + cur_key, v)
        fields = fields + " " + cur_key
        nfields = nfields + 1
    }

    st_local("found", strofreal(found))
    st_local("nfields", strofreal(nfields))
    st_local("fieldlist", strtrim(fields))
}

// ---------------------------------------------------------------------------
// Strip surrounding YAML quotes, unescape, normalize null to empty
// ---------------------------------------------------------------------------
string scalar _unicef_rdm_unquote(string scalar v)
{
    real scalar   n
    string scalar q, dq, bs, ph

    dq = char(34)          // "
    bs = char(92)          // backslash
    ph = char(1)           // placeholder for order-safe unescaping

    n = strlen(v)
    if (n >= 2) {
        q = substr(v, 1, 1)
        if (q == dq & substr(v, n, 1) == dq) {
            v = substr(v, 2, n - 2)
            v = subinstr(v, bs + bs, ph)       // \\ -> placeholder (first: JSON escape order)
            v = subinstr(v, bs + dq, dq)       // \" -> "
            v = subinstr(v, bs + "n", char(10)) // \n -> real newline (paragraph = \n\n)
            v = subinstr(v, ph, bs)            // placeholder -> backslash
        }
        else if (q == "'" & substr(v, n, 1) == "'") {
            v = substr(v, 2, n - 2)
            v = subinstr(v, "''", "'")         // '' -> '
        }
    }
    if (v == "null" | v == "~") v = ""
    return(v)
}

end
*! v 1.2.0  17Aug2026               by Joao Pedro Azevedo (UNICEF)
* Companion parser for the RDM enrichment schema (Phase 2 of the RDM
* integration plan).  Used by unicefdata (default rdm_* chars + RDM display
* block, info() RDM block) and _unicef_rdm_describe (describe subcommand).
