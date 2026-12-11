*******************************************************************************
* _unicef_rdm_preserve.ado
*! v 1.1.0  06Dec2026               by Joao Pedro Azevedo (UNICEF)
* Merge RDM enrichment from an existing _unicefdata_indicators.yaml into a
* freshly regenerated copy, so the Stata metadata sync can never clobber the
* RDM-enriched schema again (the incident fix: unicefdata_sync used to
* overwrite the enriched file with a plain codelist dump, silently dropping
* every rdm-schema key until the next Python sync).
*
* Called by unicefdata_sync after its indicators-YAML regeneration; factored
* out as a standalone program (explicit file arguments, no path discovery,
* no network) so QA can exercise the merge offline against fixtures.
*
* WHAT IS PRESERVED (per indicator block, from oldfile):
*   rdm_id rdm_code rdm_published definition numerator denominator
*   aggregation_* additional_details sector domain subdomain indicator_type
*   custodian co_custodians data_sources tags is_* sp_indicator
*   sdg_target (when RDM-filled, i.e. non-null in the old file)
*   related_indicators name_* (name_fr/name_es/name_ar - never plain name)
* plus the rdm_* keys of the old _metadata header (rdm_synced_at,
* rdm_source, rdm_matched, rdm_unmatched, rdm_sync_report).
*
* INPUT SHAPES: oldfile is the enriched MAP schema ("  CODE:" blocks with
* 4-space "key: value" scalars).  newfile may be either the MAP schema or
* the plain codelist LIST schema the Stata XML parser emits
* ("  - id: CODE" / "    name: '...'").  The OUTPUT is always the MAP
* schema (block per code, "code:" key first), i.e. the shape every RDM
* consumer (__unicef_rdm_lookup) expects.
*
* MERGE RULES (raw-line level - values are never unquoted/requoted, so the
* original YAML escaping travels verbatim; all I/O in Mata, quote-safe):
*   - a preserved key ABSENT from the new block is appended to the block
*   - a preserved key present in the new block with a null/empty value is
*     REPLACED by the old line (covers regenerated "sdg_target: null")
*   - a preserved key present with a real value in the new block wins
*   - indicators absent from the new file are NOT re-added (registry
*     authoritative); indicators new to the registry get no rdm keys
*   - description: when the new block's is null or absent and the old block
*     has a definition, the description takes the definition's value - the
*     RDM sync's fill-only-if-empty rule (Python rdm_client), so a rebuild
*     does not empty the descriptions the RDM sync filled (v1.1.0, dev #261)
*
* Returns: r(preserved) = # indicator blocks that received >= 1 rdm key,
*          r(indicators) = # indicator blocks written to outfile
*******************************************************************************

program define _unicef_rdm_preserve, rclass
    version 14.0

    syntax , OLDfile(string) NEWfile(string) OUTfile(string) [VERBOSE]

    capture confirm file "`newfile'"
    if (_rc != 0) {
        di as err "_unicef_rdm_preserve: newfile not found: `newfile'"
        exit 601
    }

    capture confirm file "`oldfile'"
    if (_rc != 0) {
        * Nothing to preserve: pass the new file through unchanged
        capture copy "`newfile'" "`outfile'", replace
        return scalar preserved = 0
        return scalar indicators = 0
        exit 0
    }

    local n_preserved 0
    local n_blocks 0
    mata: _unicef_rdm_preserve_merge(st_local("oldfile"), st_local("newfile"), st_local("outfile"))

    if ("`verbose'" != "") {
        di as text "  RDM enrichment preserved for " as result "`n_preserved'" ///
            as text " of " as result "`n_blocks'" as text " indicator blocks"
    }

    return scalar preserved = `n_preserved'
    return scalar indicators = `n_blocks'
end


*******************************************************************************
* Mata merge core (private to this ado-file)
*******************************************************************************

capture mata: mata drop _unicef_rdm_preserve_merge()
capture mata: mata drop _unicef_rdm_preserve_key()
capture mata: mata drop _unicef_rdm_preserve_null()
capture mata: mata drop _unicef_rdm_desc_lines()

mata:

// The description lines for a block whose description is null or absent:
// the old block's preserved "definition:" field, its value and continuation
// lines kept verbatim, under the key "description".  Empty when the old
// block has no definition.
string colvector _unicef_rdm_desc_lines(string colvector keeplines)
{
    string colvector out
    string scalar    trimmed
    real scalar      i, cpos, active

    out = J(0, 1, "")
    active = 0
    for (i = 1; i <= rows(keeplines); i++) {
        if (substr(keeplines[i], 1, 4) == "    " & substr(keeplines[i], 5, 1) != " ") {
            if (active) break
            trimmed = strtrim(keeplines[i])
            if (substr(trimmed, 1, 11) == "definition:") {
                cpos = strpos(keeplines[i], ":")
                out = out \ ("    description:" + substr(keeplines[i], cpos + 1, .))
                active = 1
            }
            continue
        }
        if (active) out = out \ keeplines[i]
    }
    return(out)
}

// Is this 4-space field key part of the preserved rdm schema?
real scalar _unicef_rdm_preserve_key(string scalar key)
{
    string rowvector exact
    real scalar      i

    exact = ("rdm_id", "rdm_code", "rdm_published", "definition", "numerator",
             "denominator", "additional_details", "sector", "domain",
             "subdomain", "indicator_type", "custodian", "co_custodians",
             "data_sources", "tags", "sp_indicator", "sdg_target",
             "related_indicators")
    for (i = 1; i <= cols(exact); i++) {
        if (key == exact[i]) return(1)
    }
    if (substr(key, 1, 12) == "aggregation_") return(1)
    if (substr(key, 1, 3)  == "is_")          return(1)
    if (substr(key, 1, 5)  == "name_")        return(1)
    return(0)
}

// Is a scalar value effectively null (never preserved / replaceable)?
real scalar _unicef_rdm_preserve_null(string scalar v)
{
    string scalar t

    t = strtrim(v)
    return(t == "" | t == "null" | t == "~" | t == "''" | t == char(34) + char(34))
}

void _unicef_rdm_preserve_merge(string scalar oldf, string scalar newf,
                                string scalar outf)
{
    real scalar   fh, oh, n, cpos, state, i, nkeep, npres, nblocks, injected
    real scalar   listmode, have_cur
    string scalar line, trimmed, key, val, code, cur_code
    string colvector keeplines, desclines
    string rowvector keepkeys
    transmorphic  A, H, it
    string scalar hdr_keys, cur_keys

    // -----------------------------------------------------------------
    // Pass 1: harvest preserved lines from the OLD file
    //   A[code] = raw preserved lines (colvector) for that block
    //   H       = old-header rdm_* lines (colvector)
    // -----------------------------------------------------------------
    A = asarray_create()
    H = J(0, 1, "")

    fh = _fopen(oldf, "r")
    if (fh < 0) _error(601, "cannot open " + oldf)

    state     = 0        // 0 = preamble, 1 = in _metadata, 2 = in indicators
    cur_code  = ""
    keeplines = J(0, 1, "")
    nkeep     = 0        // currently collecting a preserved field (1/0)

    while ((line = fget(fh)) != J(0, 0, "")) {
        n = strlen(line)
        if (n > 0 & substr(line, n, 1) == char(13)) line = substr(line, 1, n - 1)

        if (line == "_metadata:") {
            state = 1
            continue
        }
        if (line == "indicators:") {
            state = 2
            continue
        }
        if (state == 1) {
            // header field "  key: value" - keep rdm_* keys
            if (substr(line, 1, 2) == "  " & substr(line, 3, 4) == "rdm_") {
                H = H \ line
            }
            else if (strtrim(line) != "" & substr(line, 1, 1) != " ") {
                state = 0        // another top-level key ended the header
            }
            continue
        }
        if (state != 2) continue

        // ---- inside indicators: ----
        if (strtrim(line) != "" & substr(line, 1, 1) != " ") break   // next top key

        if (substr(line, 1, 2) == "  " & substr(line, 3, 1) != " " & substr(line, 3, 1) != "-") {
            // "  CODE:" block boundary - flush previous block
            if (cur_code != "" & rows(keeplines) > 0) {
                asarray(A, cur_code, keeplines)
            }
            trimmed = strtrim(line)
            cpos = strpos(trimmed, ":")
            cur_code  = (cpos > 1 ? strupper(substr(trimmed, 1, cpos - 1)) : "")
            keeplines = J(0, 1, "")
            nkeep     = 0
            continue
        }

        if (substr(line, 1, 4) == "    " & substr(line, 5, 1) != " ") {
            // field line "    key: value"
            trimmed = strtrim(line)
            cpos = strpos(trimmed, ":")
            nkeep = 0
            if (cpos > 1 & cur_code != "") {
                key = substr(trimmed, 1, cpos - 1)
                val = substr(trimmed, cpos + 1, .)
                if (_unicef_rdm_preserve_key(key) & !_unicef_rdm_preserve_null(val)) {
                    keeplines = keeplines \ line
                    nkeep = 1
                }
            }
            continue
        }

        // continuation line (6+ spaces): belongs to the last field
        if (nkeep == 1 & strtrim(line) != "") {
            keeplines = keeplines \ line
        }
    }
    if (cur_code != "" & rows(keeplines) > 0) {
        asarray(A, cur_code, keeplines)
    }
    fclose(fh)

    // -----------------------------------------------------------------
    // Pass 2: stream the NEW file to outfile, normalizing to the MAP
    // schema and injecting preserved lines per block
    // -----------------------------------------------------------------
    fh = _fopen(newf, "r")
    if (fh < 0) _error(601, "cannot open " + newf)
    unlink(outf)
    oh = _fopen(outf, "w")
    if (oh < 0) {
        fclose(fh)
        _error(603, "cannot write " + outf)
    }

    state    = 0
    hdr_keys = " "
    cur_code = ""
    cur_keys = " "
    have_cur = 0
    listmode = 0
    npres    = 0
    nblocks  = 0
    injected = 0

    while ((line = fget(fh)) != J(0, 0, "")) {
        n = strlen(line)
        if (n > 0 & substr(line, n, 1) == char(13)) line = substr(line, 1, n - 1)

        // ---------- header handling ----------
        // The regenerating writers spell the header BOTH ways: the RDM sync
        // emits "_metadata:", while unicefdata_xml2yaml.py (the Python path
        // taken whenever the codelist XML exceeds the chunk threshold) emits
        // "metadata:". Accept either, or the header block is mistaken for a
        // top-level list key below and rewritten to "indicators:".
        if (line == "_metadata:" | line == "metadata:") {
            state = 1
            fput(oh, line)
            continue
        }
        if (state == 1) {
            if (substr(line, 1, 2) == "  " & strtrim(line) != "") {
                trimmed = strtrim(line)
                cpos = strpos(trimmed, ":")
                if (cpos > 1) hdr_keys = hdr_keys + substr(trimmed, 1, cpos - 1) + " "
                fput(oh, line)
                continue
            }
            // header ended: inject old rdm_* header lines not already present
            for (i = 1; i <= rows(H); i++) {
                trimmed = strtrim(H[i])
                cpos = strpos(trimmed, ":")
                key  = (cpos > 1 ? substr(trimmed, 1, cpos - 1) : "")
                if (key != "" & strpos(hdr_keys, " " + key + " ") == 0) {
                    fput(oh, H[i])
                }
            }
            state = 0
            // fall through to normal handling of this line
        }

        // ---------- indicators section ----------
        if (state != 2) {
            if (regexm(line, "^[A-Za-z_][A-Za-z0-9_]*:[ ]*$") & strtrim(line) != "_metadata:" & strtrim(line) != "metadata:") {
                // top-level list key ("indicators:" or codelist name)
                state = 2
                fput(oh, "indicators:")
                continue
            }
            fput(oh, line)
            continue
        }

        // state == 2: entry lines
        if (strtrim(line) == "") continue

        if (substr(line, 1, 1) != " ") {
            // another top-level key: flush pending block, then copy through
            if (have_cur) {
                injected = _unicef_rdm_flushkeep(oh, A, cur_code, cur_keys)
                npres = npres + (injected > 0)
                have_cur = 0
            }
            state = 0
            fput(oh, line)
            continue
        }

        if (substr(line, 1, 4) == "  - ") {
            // LIST schema entry: "  - id: CODE" starts a new item
            trimmed = strtrim(substr(line, 5, .))
            cpos = strpos(trimmed, ":")
            key = (cpos > 1 ? substr(trimmed, 1, cpos - 1) : "")
            val = (cpos > 1 ? strtrim(substr(trimmed, cpos + 1, .)) : "")
            if (key == "id" & val != "") {
                if (have_cur) {
                    injected = _unicef_rdm_flushkeep(oh, A, cur_code, cur_keys)
                    npres = npres + (injected > 0)
                }
                cur_code = strupper(val)
                cur_keys = " code "
                have_cur = 1
                listmode = 1
                nblocks  = nblocks + 1
                fput(oh, "  " + val + ":")
                fput(oh, "    code: " + val)
            }
            continue
        }

        if (substr(line, 1, 2) == "  " & substr(line, 3, 1) != " ") {
            // MAP schema block boundary "  CODE:"
            if (have_cur) {
                injected = _unicef_rdm_flushkeep(oh, A, cur_code, cur_keys)
                npres = npres + (injected > 0)
            }
            trimmed = strtrim(line)
            cpos = strpos(trimmed, ":")
            cur_code = (cpos > 1 ? strupper(substr(trimmed, 1, cpos - 1)) : "")
            cur_keys = " "
            have_cur = (cur_code != "")
            listmode = 0
            nblocks  = nblocks + (cur_code != "")
            fput(oh, line)
            continue
        }

        if (substr(line, 1, 4) == "    " & substr(line, 5, 1) != " " & have_cur) {
            // field line inside the current block/item
            trimmed = strtrim(line)
            cpos = strpos(trimmed, ":")
            if (cpos > 1) {
                key = substr(trimmed, 1, cpos - 1)
                val = substr(trimmed, cpos + 1, .)
                cur_keys = cur_keys + key + " "
                // null description: the old block's definition (RDM rule)
                if (key == "description" & _unicef_rdm_preserve_null(val) & asarray_contains(A, cur_code)) {
                    desclines = _unicef_rdm_desc_lines(asarray(A, cur_code))
                    if (rows(desclines) > 0) {
                        for (i = 1; i <= rows(desclines); i++) fput(oh, desclines[i])
                        continue
                    }
                }
                // preserved key with a null value in the regenerated file:
                // substitute the RDM-filled old line when available
                if (_unicef_rdm_preserve_key(key) & _unicef_rdm_preserve_null(val)) {
                    if (asarray_contains(A, cur_code)) {
                        keeplines = asarray(A, cur_code)
                        for (i = 1; i <= rows(keeplines); i++) {
                            trimmed = strtrim(keeplines[i])
                            if (substr(trimmed, 1, strlen(key) + 1) == key + ":") {
                                line = keeplines[i]
                                break
                            }
                        }
                    }
                }
            }
            fput(oh, line)
            continue
        }

        // continuation or anything else: copy through
        fput(oh, line)
    }

    if (have_cur) {
        injected = _unicef_rdm_flushkeep(oh, A, cur_code, cur_keys)
        npres = npres + (injected > 0)
    }

    fclose(fh)
    fclose(oh)

    st_local("n_preserved", strofreal(npres))
    st_local("n_blocks",    strofreal(nblocks))
}

end

capture mata: mata drop _unicef_rdm_flushkeep()

mata:

// Append the preserved old lines for `code' whose key is not already in
// keys (a " key "-delimited list), then, when the block has no description,
// one taken from the definition.  Returns the number of injected lines.
real scalar _unicef_rdm_flushkeep(real scalar oh, transmorphic A,
                                  string scalar code, string scalar keys)
{
    string colvector keeplines, desclines
    string scalar    trimmed, key
    real scalar      i, cpos, cnt, active

    if (code == "") return(0)
    if (!asarray_contains(A, code)) return(0)

    keeplines = asarray(A, code)
    cnt = 0
    active = 0
    for (i = 1; i <= rows(keeplines); i++) {
        trimmed = strtrim(keeplines[i])
        if (substr(keeplines[i], 1, 4) == "    " & substr(keeplines[i], 5, 1) != " ") {
            cpos = strpos(trimmed, ":")
            key  = (cpos > 1 ? substr(trimmed, 1, cpos - 1) : "")
            active = (key != "" & strpos(keys, " " + key + " ") == 0)
        }
        if (active) {
            fput(oh, keeplines[i])
            cnt = cnt + 1
        }
    }
    if (strpos(keys, " description ") == 0) {
        desclines = _unicef_rdm_desc_lines(keeplines)
        for (i = 1; i <= rows(desclines); i++) fput(oh, desclines[i])
        cnt = cnt + rows(desclines)
    }
    return(cnt)
}

end
*! v 1.1.0  06Dec2026               by Joao Pedro Azevedo (UNICEF)
* A null or absent description takes the RDM definition (dev #261).
*! v 1.0.0  17Aug2026               by Joao Pedro Azevedo (UNICEF)
* Incident fix: RDM enrichment survives the Stata metadata sync.
