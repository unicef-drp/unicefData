*******************************************************************************
* _unicef_rdm_record.ado
*! v 1.0.0  17Aug2026               by Joao Pedro Azevedo (UNICEF)
*
* RAW RDM record download - EXPORT PATH A ("what RDM says")
* (backs "unicefdata rdmrecord, indicator(CODE) saving(f.json|f.yaml)")
*
* The roadmap locks TWO export paths and warns not to conflate them
* (internal/RDM_INTEGRATION_ROADMAP.md, "Two distinct export paths"):
*
*   A  the record RDM SERVES, verbatim - every attribute, all nested objects,
*      unnormalised.  LIVE (needs the network).  The audit/provenance
*      artifact: diff it against upstream, hand the raw record to a partner.
*        unicefdata rdmrecord, indicator(CODE) saving(f.json|f.yaml) [replace]
*   B  the ASSEMBLED indicator card - normalised, cross-language identical,
*      vintage-stamped, OFFLINE.  The reproducible analysis artifact and the
*      factsheet's input.
*        unicefdata describe, indicator(CODE) saving(f.yaml|f.json)
*
* JSON is a plain "copy" of https://rdmapi.unicef.org/api/indicators/<CODE> -
* the API already serves JSON, so nothing is transformed and the file is
* byte-identical to what a reviewer would get from curl.  Downloading over
* https is a proven capability in this package (unicefdata_xmltoyaml.ado,
* get_sdmx.ado, the describe details-file fallback), so this adds no new
* dependency.
*
* YAML is produced by converting that JSON LOCALLY in Mata - the API has no
* YAML representation.  The converter emits SINGLE-LINE SCALARS only (a
* multi-line text becomes a double-quoted scalar with \n escapes, never a
* block scalar), which is exactly what the existing Mata YAML readers in this
* package require.  Python (rdm_record.json_to_yaml) and R (.rdm_json_to_yaml)
* implement the same converter shape, so the three languages emit the same
* YAML for the same payload.
*
* The code route also resolves indicators that are UNPUBLISHED in RDM
* (docs/RDM_API_REFERENCE.md section 1 gotcha 4), so reference-only codes such
* as SP_QLTY_MNHC can be exported too.
*
* Options
*   indicator(code)   the indicator to download (required)
*   from(source)      read the raw payload from THIS source instead of the RDM
*                     URL - a local file (a record already downloaded, or one a
*                     proxy-blocked user fetched by other means) or any URL
*                     Stata's "copy" accepts.  No network when it is a path,
*                     which is also how the JSON->YAML converter is exercised
*                     offline in QA (the ado's Mata block is private to the
*                     ado, so a do-file cannot call the converter directly)
*   saving(file)      destination (required); the format follows the
*                     EXTENSION - ".yaml"/".yml" -> YAML, anything else JSON
*   format(json|yaml) override the extension; an unknown value is an error,
*                     never a silent fallback
*   replace           overwrite an existing file
*   verbose           print the URL and the byte count
*
* Returns r(indicator) r(url) r(saving) r(format) r(rdm_id) r(rdm_published)
*******************************************************************************

program define _unicef_rdm_record, rclass
    version 14.0

    syntax , INDicator(string) [SAVing(string) REPLACE FORMAT(string)         ///
             FROM(string) VERBOSE]

    quietly {

        local code = upper(strtrim("`indicator'"))
        if ("`code'" == "") {
            noi di as err "indicator() must name an indicator code"
            exit 198
        }

        local sfile = strtrim(`"`saving'"')
        if (`"`sfile'"' == "") {
            noi di as err "saving() is required: rdmrecord writes the raw RDM record to a file"
            noi di as text "  Example: {stata unicefdata rdmrecord, indicator(`code') saving(`code'.json) replace}"
            exit 198
        }

        *-----------------------------------------------------------------------
        * Format: explicit format() wins, else the file extension.  Same rule
        * as the card export (_unicef_cardexp_fmt) and its Python/R mirrors -
        * except that the DEFAULT here is json, because the API serves json.
        *-----------------------------------------------------------------------

        local fmt ""
        if (`"`format'"' != "") {
            local fmt = lower(strtrim(`"`format'"'))
            if ("`fmt'" == "yml")  local fmt "yaml"
            if ("`fmt'" == ".json") local fmt "json"
            if ("`fmt'" == ".yaml") local fmt "yaml"
            if ("`fmt'" != "yaml" & "`fmt'" != "json") {
                noi di as err `"unknown format(`format') - expected json or yaml"'
                exit 198
            }
        }
        else {
            local _dot = strrpos(`"`sfile'"', ".")
            local ext ""
            if (`_dot' > 0) local ext = lower(substr(`"`sfile'"', `_dot' + 1, .))
            if ("`ext'" == "yaml" | "`ext'" == "yml") local fmt "yaml"
            else                                      local fmt "json"
        }

        *-----------------------------------------------------------------------
        * replace guard, applied BEFORE the download so a refused write never
        * costs a round trip
        *-----------------------------------------------------------------------

        if (fileexists(`"`sfile'"') & "`replace'" == "") {
            noi di as err `"file `sfile' already exists"'
            noi di as text "  Add {bf:replace} to overwrite it."
            exit 602
        }

        *-----------------------------------------------------------------------
        * Download the raw record (https copy - a proven capability here)
        *-----------------------------------------------------------------------

        local url "https://rdmapi.unicef.org/api/indicators/`code'"
        if (`"`from'"' != "") local url `"`from'"'
        if ("`verbose'" != "") {
            noi di as text "  rdmrecord: reading " as result `"`url'"'
        }

        tempfile raw
        capture copy "`url'" "`raw'", replace
        if (_rc != 0) {
            local _crc = _rc
            noi di as err "Could not read the RDM record for '`code'' (rc=`_crc')."
            noi di as text `"  Source: `url'"'
            noi di as text "  Check the code with {stata unicefdata search, text(`code')}, or your network/proxy."
            exit `_crc'
        }

        *-----------------------------------------------------------------------
        * Write the requested encoding
        *-----------------------------------------------------------------------

        if ("`fmt'" == "json") {
            * Verbatim: the bytes RDM served, so the file is diffable against
            * upstream without a re-serialisation step in between.
            capture copy "`raw'" `"`sfile'"', replace
            if (_rc != 0) {
                local _crc = _rc
                noi di as err `"could not write `sfile' (rc=`_crc')"'
                exit `_crc'
            }
        }
        else {
            mata: _unicef_rdmrec_convert(st_local("raw"), st_local("sfile"))
            if (!fileexists(`"`sfile'"')) {
                noi di as err `"could not write `sfile'"'
                exit 603
            }
        }

        * Two top-level provenance scalars, read straight off the raw payload
        mata: st_local("rdm_id",   _unicef_rdmrec_top(st_local("raw"), "indicatorId"))
        mata: st_local("rdm_pub",  _unicef_rdmrec_top(st_local("raw"), "isPublished"))

    } // end quietly

    noi di as text "  RDM record (`fmt') written to " as result `"`sfile'"'
    if ("`verbose'" != "") {
        noi di as text "  source: `url'"
        noi di as text "  This is export path A (what RDM says).  For the offline, normalised"
        noi di as text "  indicator card (path B) use {stata unicefdata describe, indicator(`code') saving(`code'.yaml)}."
    }

    return local indicator "`code'"
    return local url "`url'"
    return local saving `"`sfile'"'
    return local format "`fmt'"
    return local rdm_id "`rdm_id'"
    return local rdm_published "`rdm_pub'"

end


*******************************************************************************
* Mata: JSON -> YAML with SINGLE-LINE SCALARS.
* Mata functions in an ado-file are PRIVATE to the ado-file, so this file
* carries its own helpers (see the note in __unicef_rdm_lookup.ado).
*******************************************************************************

capture mata: mata drop _unicef_rdmrec_slurp()
capture mata: mata drop _unicef_rdmrec_tokens()
capture mata: mata drop _unicef_rdmrec_at()
capture mata: mata drop _unicef_rdmrec_pad()
capture mata: mata drop _unicef_rdmrec_unq()
capture mata: mata drop _unicef_rdmrec_scalarof()
capture mata: mata drop _unicef_rdmrec_emit()
capture mata: mata drop _unicef_rdmrec_convert()
capture mata: mata drop _unicef_rdmrec_top()

mata:

// Read a whole file into one string.  fget() caps a physical line at 32,768
// characters and returns the remainder on the following call(s), so pieces are
// rejoined with NOTHING between them; complete logical lines are joined with a
// space, which is safe because a real line break in JSON only ever sits
// between tokens, where whitespace is insignificant.
string scalar _unicef_rdmrec_slurp(string scalar fname)
{
    real scalar   fh
    string matrix piece
    string scalar out, line

    out = ""
    if (fname == "") return(out)
    fh = _fopen(fname, "r")
    if (fh < 0) return(out)

    while (1) {
        piece = fget(fh)
        if (piece == J(0, 0, "")) break
        line = piece
        while (strlen(piece) == 32768) {
            piece = fget(fh)
            if (piece == J(0, 0, "")) break
            line = line + piece
        }
        out = out + (out != "" ? " " : "") + line
        if (piece == J(0, 0, "")) break
    }
    fclose(fh)
    return(out)
}

// Split JSON text into tokens: the six structural characters and one token per
// scalar.  String tokens keep their surrounding quotes and their escapes
// verbatim, so they can be re-emitted as YAML double-quoted scalars unchanged
// (the two grammars share \\ \" \n \r \t \b \f and \uXXXX).
string colvector _unicef_rdmrec_tokens(string scalar s)
{
    string colvector T
    real scalar      i, n, j
    string scalar    ch, dq, bs

    dq = char(34)
    bs = char(92)
    T  = J(0, 1, "")
    n  = strlen(s)
    i  = 1
    while (i <= n) {
        ch = substr(s, i, 1)
        if (ch == " " | ch == char(9) | ch == char(10) | ch == char(13)) {
            i++
            continue
        }
        if (ch == "{" | ch == "}" | ch == "[" | ch == "]" | ch == ":" | ch == ",") {
            T = T \ ch
            i++
            continue
        }
        if (ch == dq) {
            j = i + 1
            while (j <= n) {
                if (substr(s, j, 1) == bs) {
                    j = j + 2
                    continue
                }
                if (substr(s, j, 1) == dq) break
                j++
            }
            T = T \ substr(s, i, j - i + 1)
            i = j + 1
            continue
        }
        // number / true / false / null: runs to the next delimiter
        j = i
        while (j <= n) {
            ch = substr(s, j, 1)
            if (ch == "," | ch == "}" | ch == "]" | ch == ":" | ch == " " |
                ch == char(9) | ch == char(10) | ch == char(13)) break
            j++
        }
        T = T \ strtrim(substr(s, i, j - i))
        i = j
    }
    return(T)
}

// T[k] with an out-of-range guard, so a truncated payload degrades instead of
// aborting mid-conversion
string scalar _unicef_rdmrec_at(string colvector T, real scalar k)
{
    if (k < 1 | k > rows(T)) return("")
    return(T[k])
}

string scalar _unicef_rdmrec_pad(real scalar n)
{
    if (n < 1) return("")
    return(sprintf("%" + strofreal(n) + "s", " "))
}

// A mapping key: the quotes come off, the text is used as a plain YAML key
// (every RDM key is a bare identifier)
string scalar _unicef_rdmrec_unq(string scalar tok)
{
    real scalar   n
    string scalar dq

    dq = char(34)
    n  = strlen(tok)
    if (n >= 2 & substr(tok, 1, 1) == dq & substr(tok, n, 1) == dq) {
        return(substr(tok, 2, n - 2))
    }
    return(tok)
}

// One YAML scalar on one physical line.  A JSON string token is already a
// valid YAML double-quoted scalar except for "\/", which JSON allows and YAML
// does not; true / false / null and numbers pass through; anything else is
// quoted defensively.
string scalar _unicef_rdmrec_scalarof(string scalar tok)
{
    string scalar dq, bs, t

    dq = char(34)
    bs = char(92)
    t  = tok
    if (t == "") return(dq + dq)
    if (substr(t, 1, 1) == dq) {
        return(subinstr(t, bs + "/", "/"))
    }
    if (t == "true" | t == "false" | t == "null") return(t)
    if (strtoreal(t) != .) return(t)
    return(dq + subinstr(subinstr(t, bs, bs + bs), dq, bs + dq) + dq)
}

// Emit the value starting at T[k] as YAML lines appended to `out`, indented by
// `indent`.  Mata passes arguments by address, so the recursive calls advance
// the caller's k and grow the caller's out.
void _unicef_rdmrec_emit(string colvector T, real scalar k, real scalar indent,
                         string colvector out)
{
    string scalar pad, key, open, nxt
    real scalar   r0

    pad  = _unicef_rdmrec_pad(indent)
    open = _unicef_rdmrec_at(T, k)

    if (open == "{") {
        k++
        if (_unicef_rdmrec_at(T, k) == "}") {
            k++
            out = out \ (pad + "{}")
            return
        }
        while (1) {
            key = _unicef_rdmrec_unq(_unicef_rdmrec_at(T, k))
            k++
            if (_unicef_rdmrec_at(T, k) == ":") k++
            nxt = _unicef_rdmrec_at(T, k)
            if (nxt == "{" | nxt == "[") {
                if (_unicef_rdmrec_at(T, k + 1) == "}" |
                    _unicef_rdmrec_at(T, k + 1) == "]") {
                    out = out \ (pad + key + ": " + (nxt == "{" ? "{}" : "[]"))
                    k = k + 2
                }
                else {
                    out = out \ (pad + key + ":")
                    _unicef_rdmrec_emit(T, k, indent + 2, out)
                }
            }
            else {
                out = out \ (pad + key + ": " + _unicef_rdmrec_scalarof(nxt))
                k++
            }
            if (_unicef_rdmrec_at(T, k) == ",") {
                k++
                continue
            }
            if (_unicef_rdmrec_at(T, k) == "}") k++
            break
        }
        return
    }

    if (open == "[") {
        k++
        if (_unicef_rdmrec_at(T, k) == "]") {
            k++
            out = out \ (pad + "[]")
            return
        }
        while (1) {
            nxt = _unicef_rdmrec_at(T, k)
            if (nxt == "{" | nxt == "[") {
                if (_unicef_rdmrec_at(T, k + 1) == "}" |
                    _unicef_rdmrec_at(T, k + 1) == "]") {
                    out = out \ (pad + "- " + (nxt == "{" ? "{}" : "[]"))
                    k = k + 2
                }
                else {
                    r0 = rows(out)
                    _unicef_rdmrec_emit(T, k, indent + 2, out)
                    // "- " takes the place of the first two indent spaces
                    out[r0 + 1] = pad + "- " +
                                  substr(out[r0 + 1], indent + 3, .)
                }
            }
            else {
                out = out \ (pad + "- " + _unicef_rdmrec_scalarof(nxt))
                k++
            }
            if (_unicef_rdmrec_at(T, k) == ",") {
                k++
                continue
            }
            if (_unicef_rdmrec_at(T, k) == "]") k++
            break
        }
        return
    }

    out = out \ (pad + _unicef_rdmrec_scalarof(open))
    k++
}

// Convert a JSON file to a single-line-scalar YAML file
void _unicef_rdmrec_convert(string scalar infile, string scalar outfile)
{
    string colvector T, out
    string scalar    s
    real scalar      k, fh, i

    s = _unicef_rdmrec_slurp(infile)
    T = _unicef_rdmrec_tokens(s)
    if (rows(T) == 0) return

    out = J(0, 1, "")
    k   = 1
    _unicef_rdmrec_emit(T, k, 0, out)
    if (rows(out) == 0) return

    fh = _fopen(outfile, "w")
    if (fh < 0) return
    for (i = 1; i <= rows(out); i++) fput(fh, out[i])
    fclose(fh)
}

// One TOP-LEVEL scalar off a raw JSON file ("" when absent).  Used for the
// r(rdm_id) / r(rdm_published) provenance returns, so nothing has to re-read
// the file that was just written.
string scalar _unicef_rdmrec_top(string scalar fname, string scalar key)
{
    string colvector T
    string scalar    s, want, nxt
    real scalar      k, depth

    s = _unicef_rdmrec_slurp(fname)
    T = _unicef_rdmrec_tokens(s)
    if (rows(T) == 0) return("")

    want  = char(34) + key + char(34)
    depth = 0
    for (k = 1; k <= rows(T); k++) {
        if (T[k] == "{" | T[k] == "[") {
            depth = depth + 1
            continue
        }
        if (T[k] == "}" | T[k] == "]") {
            depth = depth - 1
            continue
        }
        if (depth == 1 & T[k] == want) {
            if (_unicef_rdmrec_at(T, k + 1) != ":") return("")
            nxt = _unicef_rdmrec_at(T, k + 2)
            if (nxt == "{" | nxt == "[") return("")
            return(_unicef_rdmrec_unq(nxt))
        }
    }
    return("")
}

end
*! v 1.0.0  17Aug2026               by Joao Pedro Azevedo (UNICEF)
* Pass 3d of the RDM integration roadmap: export path A, the raw RDM record.
