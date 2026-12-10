*******************************************************************************
* _unicef_card_export.ado
*! v 1.0.0  17Aug2026               by Joao Pedro Azevedo (UNICEF)
*
* Standalone single-indicator card export - backs
*   unicefdata describe, indicator(CODE) saving(file.yaml|file.json)
*                        [replace format(yaml|json)]
* (internal/RDM_INTEGRATION_ROADMAP.md, pass 3 "indicator card export - YAML
*  *and* JSON, format inferred from the extension, overridable"; Python
*  parity: indicator_card.card_export(); R: unicefDescribe(code, file =)).
*
* TWO ENCODINGS, ONE DOCUMENT.  saving("card.json") writes real JSON and
* saving("card.yaml") writes YAML; format() overrides the extension.  The two
* files carry the SAME keys and the SAME values in the SAME order - only the
* encoding differs - so they are interchangeable inputs downstream.  Before
* this, every extension got YAML and a ".json" file was byte-identical to its
* ".yaml" sibling (and failed json.loads).
*
* Section order and key names are identical to the Python/R export; the
* SCALAR STYLE differs by design (see WRITING RULES below): Python and R emit
* long-form paragraphs as YAML literal block scalars, Stata emits them as
* double-quoted scalars with \n escapes.  Both load to the same values under
* PyYAML / yaml::read_yaml / __unicef_rdm_lookup, so the files are
* interchangeable as INPUT; they are not byte-identical across languages.
* The JSON exports of all three languages parse to the same object apart from
* _metadata.generated_by.
*
* UNKNOWN CODE = ERROR, in all three languages.  An indicator the registry
* does not carry exits 111 and writes NOTHING (not even over an existing
* file); Python's card_export() raises KeyError and R's .card_export() stops.
* A "found: false" document is not a card - it handed downstream readers an
* artifact that looked like one.  A code that IS in the registry but has no
* RDM record still exports: that is a real card with fewer sections.
*
*   _metadata:                  generated_by, content_type, code,
*                               metadata_vintage, rdm_record, api_query,
*                               generated_at (opt-in only)
*   code: / found: / message:
*   identity:                   code, name, category, dataflows[], found,
*                               has_rdm, has_details, has_sdmx
*   reference:                  definition, numerator, denominator,
*                               additional_details, aggregation_method,
*                               aggregation_population
*   long_form:                  rationale, concepts, computation_method,
*                               limitations, sdg_progress_methodology
*   taxonomy:                   sector, domain, subdomain, indicator_type,
*                               custodian, co_custodians[], data_sources[],
*                               tags[]
*   classification:             sdg_target, sp_indicator, is_sdg, is_sowc,
*                               is_covid, is_emergency, is_countdown2030,
*                               is_unicef_custodian
*   related:                    [{code, name}]
*   dims:                       [{dimension, codes[], names[]}]
*   links:                      urn, api_query, rdm_record
*   provenance:                 rdm_id, rdm_published, metadata_vintage,
*                               source, retrieved, citation
*
* Omit-if-empty throughout: absent values are dropped and a section that ends
* up empty is not written at all.
*
* WRITING RULES (round-trip safe)
*   - every string scalar is emitted DOUBLE-QUOTED with JSON-style escapes
*     (backslash, then double quote, then newline -> \n) exactly like the
*     shipped _unicefdata_indicator_details.yaml, so multi-paragraph
*     long-form values survive a round trip through both PyYAML and
*     __unicef_rdm_lookup (read a section back with indent(0))
*   - booleans (found / has_* / is_* / rdm_published) and the integer rdm_id
*     are emitted bare so they load as YAML bool/int (and as JSON true/false
*     and number)
*   - JSON additionally escapes every remaining C0 control byte as \u00XX and
*     writes UTF-8 through untouched (no \uXXXX escaping of accented names),
*     matching Python's ensure_ascii=False and jsonlite's default
*   - the file is written from Mata with fput(): raw metadata text never
*     touches a Stata macro expression
*
* THE TWO WRITERS MUST STAY IN LOCKSTEP.  _unicef_cardexp_write() (YAML) and
* _unicef_cardexp_jdoc() (JSON) walk the same sections in the same order with
* the same emit-if-non-empty guards, and they sit next to each other for that
* reason: a field added to one and forgotten in the other is exactly the drift
* this feature exists to remove.  stata/qa/test_rdm_card.do exports both and
* asserts the key/value sets match.
*
* REPRODUCIBILITY
*   generated_at is never auto-filled.  Two exports of the same indicator from
*   the same metadata vintage are byte-identical, so they can be diffed
*   against each other and against the Python/R exports (neither of which
*   auto-fills it either).  Opt in with stamp (wall clock, UTC-naive local
*   time) or generated_at("<ISO-8601>") (explicit and reproducible).  The
*   package version in _metadata.generated_by is parsed from the "*! v" header
*   of src/u/unicefdata.ado - one source, never a second copy to bump.
*
* dims: the card supplies the real {dimension, codes, names} contract via
* r(n_dims) / r(dim<i>) / r(dim<i>_codes) / r(dim<i>_names), so codes[] are
* the actual codelist values for the indicator's dataflow and names[] are
* written only when at least one label differs from its code (Python/R
* parity: names is omitted otherwise).  BOTH lists arrive "|"-joined and are
* split on "|" - never on whitespace: a codelist code may contain spaces
* (HIV_AIDS.DATA_SOURCE ships "AIDS Indicator Survey 2003-04"), and a
* tokens() split turned that one code into five in the exported file.
*******************************************************************************

program define _unicef_card_export, rclass
    version 14.0

    syntax , INDicator(string) SAVING(string)                                 ///
             [REPLACE METApath(string) NODOWNload STamp GENerated_at(string)  ///
              NOSTamp VERBOSE FORMAT(string)]

    quietly {

        * Package version stamped into _metadata.generated_by - parsed ONCE
        * from the single source of truth, the "*! v X.Y.Z" header of
        * src/u/unicefdata.ado, so a version bump can never leave this stale.
        local pkgver ""
        capture findfile unicefdata.ado
        local _adofn `"`r(fn)'"'
        if (_rc == 0 & `"`_adofn'"' != "") {
            mata: _unicef_cardexp_pkgver(st_local("_adofn"))
        }
        if ("`pkgver'" == "") local pkgver "dev"

        local fname `"`saving'"'
        if (`"`fname'"' == "") {
            noi di as err "saving() requires a file name"
            exit 198
        }

        capture confirm file `"`fname'"'
        if (_rc == 0 & "`replace'" == "") {
            noi di as err `"file `fname' already exists (use replace)"'
            exit 602
        }

        *-----------------------------------------------------------------------
        * Encoding: explicit format() wins, else the file EXTENSION decides.
        * ".json" writes JSON; ".yaml"/".yml" (and any other suffix) write YAML,
        * which stays the default so an extension-less path keeps its historical
        * behaviour.  Identical rule in Python (export_format_for) and R
        * (.card_export_format).  An unrecognised format() is an error, never a
        * silent fallback: falling back silently is exactly how saving("x.json")
        * came to write YAML.
        *-----------------------------------------------------------------------

        local _fmt ""
        if (`"`format'"' != "") {
            local _fmt = lower(strtrim(`"`format'"'))
            if (substr("`_fmt'", 1, 1) == ".") local _fmt = substr("`_fmt'", 2, .)
            if ("`_fmt'" == "yml") local _fmt "yaml"
            if ("`_fmt'" != "yaml" & "`_fmt'" != "json") {
                noi di as err `"unknown export format '`format'' (expected yaml or json)"'
                exit 198
            }
        }
        else {
            * last "." in the FILE NAME only - a dot in a directory name
            * ("C:/my.dir/card") must not be read as an extension
            local _fmt "yaml"
            local _dot = strrpos(`"`fname'"', ".")
            if (`_dot' > 0) {
                local _ext = lower(substr(`"`fname'"', `_dot' + 1, .))
                if (strpos("`_ext'", "/") == 0 & strpos("`_ext'", "\") == 0) {
                    if ("`_ext'" == "json") local _fmt "json"
                }
            }
        }

        *-----------------------------------------------------------------------
        * Assemble the card (single source of truth for every field)
        *-----------------------------------------------------------------------

        _unicef_indicator_card, indicator("`indicator'") metapath(`"`metapath'"') ///
            `nodownload' `verbose'

        local code "`r(code)'"
        local found = r(found)
        local has_rdm = r(has_rdm)
        local has_details = r(has_details)
        local has_sdmx = r(has_sdmx)

        *-----------------------------------------------------------------------
        * An UNKNOWN code is an error, not a document (aligned across the three
        * languages: Python's card_export() raises KeyError, R's .card_export()
        * stop()s, Stata exits 111 - the same code "unicefdata describe" already
        * exits on an unknown indicator).  A "found: false" file is not a card:
        * it silently produced an artifact a downstream reader would treat as
        * one.  A code that is IN the registry but has no RDM record still
        * exports - that is a real card with fewer sections.
        *-----------------------------------------------------------------------
        if (`found' != 1) {
            mata: _unicef_cardexp_rlocals("message", "")
            noi mata: _unicef_cardexp_notfound(st_local("code"), st_local("message"))
            exit 111
        }

        local _cardfields "message name category dataflows definition numerator denominator additional_details aggregation_method aggregation_population rationale concepts computation_method limitations sdg_progress_methodology sector domain subdomain indicator_type custodian co_custodians data_sources tags sdg_target sp_indicator is_sdg is_sowc is_covid is_emergency is_countdown2030 is_unicef_custodian related related_names dims urn api_query rdm_record rdm_id rdm_published metadata_vintage retrieved source citation"
        mata: _unicef_cardexp_rlocals(st_local("_cardfields"), "")

        * dims[] travel as the {dimension, codes, names} contract, not as the
        * flat r(dims) display string: r(n_dims) + r(dim<i>[_codes|_names])
        local n_dims = r(n_dims)
        if ("`n_dims'" == "" | "`n_dims'" == ".") local n_dims 0
        forvalues _i = 1/`n_dims' {
            mata: _unicef_cardexp_rlocals("dim`_i' dim`_i'_codes dim`_i'_names", "")
        }

        *-----------------------------------------------------------------------
        * Provenance header
        *
        * generated_at is NOT auto-filled: a wall-clock stamp makes every
        * export byte-different from the last one, so Stata output could never
        * be diffed against Python's or R's (neither auto-fills it either) nor
        * checked for reproducibility.  Opt in with stamp (wall clock) or
        * generated_at("<ISO-8601>") (explicit, reproducible).
        *-----------------------------------------------------------------------

        local generated_by "unicefData stata `pkgver'"
        local content_type "indicator_card"
        if (`"`generated_at'"' == "" & "`stamp'" != "") {
            local _now = clock("`c(current_date)' `c(current_time)'", "DMYhms")
            local generated_at : display %tcCCYY-NN-DD!THH:MM:SS `_now'
            local generated_at = strtrim("`generated_at'")
        }
        if (`"`generated_at'"' != "" & "`nostamp'" != "") {
            noi di as err "nostamp cannot be combined with stamp/generated_at()"
            exit 198
        }

        *-----------------------------------------------------------------------
        * Write (Mata fput throughout - quote-safe)
        *-----------------------------------------------------------------------

        capture erase `"`fname'"'
        if ("`_fmt'" == "json") {
            mata: _unicef_cardexp_jwrite(st_local("fname"))
        }
        else {
            mata: _unicef_cardexp_write(st_local("fname"))
        }

        if ("`verbose'" != "") {
            noi di as text "  card export (`_fmt'): " as result `"`fname'"'
        }

    } // end quietly

    return local file `"`fname'"'
    return local format "`_fmt'"
    return local code "`code'"
    return scalar found = `found'

end


*******************************************************************************
* Mata: quote-safe YAML and JSON writers.
* Mata functions in an ado-file are PRIVATE to the ado-file, so this file
* carries its own copies (see the note in __unicef_rdm_lookup.ado).
*******************************************************************************

capture mata: mata drop _unicef_cardexp_rlocals()
capture mata: mata drop _unicef_cardexp_notfound()
capture mata: mata drop _unicef_cardexp_q()
capture mata: mata drop _unicef_cardexp_kv()
capture mata: mata drop _unicef_cardexp_bare()
capture mata: mata drop _unicef_cardexp_items()
capture mata: mata drop _unicef_cardexp_pipelist()
capture mata: mata drop _unicef_cardexp_nth()
capture mata: mata drop _unicef_cardexp_list()
capture mata: mata drop _unicef_cardexp_any()
* _unicef_cardexp_codes() is gone (it guessed codes out of a human label);
* kept in the drop list so an older compiled copy cannot linger in memory
capture mata: mata drop _unicef_cardexp_codes()
capture mata: mata drop _unicef_cardexp_pkgver()
capture mata: mata drop _unicef_cardexp_write()
* JSON writer (same document, other encoding)
capture mata: mata drop _unicef_cardexp_pad()
capture mata: mata drop _unicef_cardexp_hex2()
capture mata: mata drop _unicef_cardexp_jesc()
capture mata: mata drop _unicef_cardexp_jstr()
capture mata: mata drop _unicef_cardexp_jbool()
capture mata: mata drop _unicef_cardexp_jnum()
capture mata: mata drop _unicef_cardexp_jrow()
capture mata: mata drop _unicef_cardexp_jkv()
capture mata: mata drop _unicef_cardexp_jbare()
capture mata: mata drop _unicef_cardexp_jlist()
capture mata: mata drop _unicef_cardexp_jstrarr()
capture mata: mata drop _unicef_cardexp_jdoc()
capture mata: mata drop _unicef_cardexp_jwrite()

mata:

// Copy r(<name>) return macros into caller locals <prefix><name>
void _unicef_cardexp_rlocals(string scalar names, string scalar lprefix)
{
    string rowvector toks
    real scalar      i

    toks = tokens(names)
    for (i = 1; i <= cols(toks); i++) {
        st_local(lprefix + toks[i], st_global("r(" + toks[i] + ")"))
    }
}

// The unknown-code error text (quote-safe: the card's own message never
// travels through a macro expression)
void _unicef_cardexp_notfound(string scalar code, string scalar msg)
{
    if (strtrim(msg) != "") printf("{err}%s\n", msg)
    else printf("{err}indicator '%s' not found in the unicefData registry\n", code)
    printf("{txt}  nothing was written - use {bf:unicefdata search, text(<term>)} " +
           "to find valid indicator codes\n")
}

// A double-quoted YAML scalar with JSON-style escapes (\\ then \" then \n)
string scalar _unicef_cardexp_q(string scalar s)
{
    string scalar v, dq, bs

    dq = char(34)
    bs = char(92)
    v  = s
    v  = subinstr(v, bs, bs + bs)
    v  = subinstr(v, dq, bs + dq)
    v  = subinstr(v, char(13), "")
    v  = subinstr(v, char(10), bs + "n")
    v  = subinstr(v, char(9), bs + "t")
    return(dq + v + dq)
}

// "<pad>key: "value"" - written only when the value is non-empty
void _unicef_cardexp_kv(real scalar fh, string scalar pad, string scalar key,
                        string scalar val)
{
    if (strtrim(val) == "") return
    fput(fh, pad + key + ": " + _unicef_cardexp_q(val))
}

// "<pad>key: value" with the value written bare (bool / int)
void _unicef_cardexp_bare(real scalar fh, string scalar pad, string scalar key,
                          string scalar val)
{
    if (strtrim(val) == "") return
    fput(fh, pad + key + ": " + strtrim(val))
}

// Split a "a; b; c" scalar into its items (trimmed, empties dropped)
string rowvector _unicef_cardexp_items(string scalar s)
{
    string rowvector out
    string scalar    rest, item
    real scalar      p

    out  = J(1, 0, "")
    rest = s
    while (1) {
        p = strpos(rest, ";")
        if (p > 0) {
            item = strtrim(substr(rest, 1, p - 1))
            rest = substr(rest, p + 1, .)
        }
        else {
            item = strtrim(rest)
            rest = ""
        }
        if (item != "") out = (out, item)
        if (p == 0) break
    }
    return(out)
}

// Split a "a|b|c" scalar into its items (trimmed, empties dropped).  Used for
// dimension CODES and LABELS alike: a label may legitimately contain a
// semicolon ("Time series break; estimated value") and a CODE may contain
// spaces ("AIDS Indicator Survey 2003-04"), but neither ever contains a pipe.
string rowvector _unicef_cardexp_pipelist(string scalar s)
{
    string rowvector out
    string scalar    rest, item
    real scalar      p

    out  = J(1, 0, "")
    rest = s
    while (1) {
        p = strpos(rest, "|")
        if (p > 0) {
            item = strtrim(substr(rest, 1, p - 1))
            rest = substr(rest, p + 1, .)
        }
        else {
            item = strtrim(rest)
            rest = ""
        }
        if (item != "") out = (out, item)
        if (p == 0) break
    }
    return(out)
}

// The n-th ";"-separated element of a list scalar, EMPTIES PRESERVED
// (related_names is positionally aligned with the related code list, so a
//  code whose name is unknown must keep its empty slot)
string scalar _unicef_cardexp_nth(string scalar s, real scalar n)
{
    real scalar   i, p
    string scalar rest, item

    rest = s
    for (i = 1; i <= n; i++) {
        p = strpos(rest, ";")
        if (p > 0) {
            item = strtrim(substr(rest, 1, p - 1))
            rest = substr(rest, p + 1, .)
        }
        else {
            item = strtrim(rest)
            rest = ""
        }
        if (i == n) return(item)
    }
    return("")
}

// "<pad>key:" followed by one "- "item"" per element of a "a; b" scalar
void _unicef_cardexp_list(real scalar fh, string scalar pad, string scalar key,
                          string scalar val)
{
    string rowvector items
    real scalar      i

    items = _unicef_cardexp_items(val)
    if (cols(items) == 0) return
    fput(fh, pad + key + ":")
    for (i = 1; i <= cols(items); i++) {
        fput(fh, pad + "- " + _unicef_cardexp_q(items[i]))
    }
}

// 1 when at least one of the named caller locals is non-empty
real scalar _unicef_cardexp_any(string scalar names)
{
    string rowvector toks
    real scalar      i

    toks = tokens(names)
    for (i = 1; i <= cols(toks); i++) {
        if (strtrim(st_local(toks[i])) != "") return(1)
    }
    return(0)
}

// Package version from the "*! v X.Y.Z" header of an ado-file (the single
// source of truth for _metadata.generated_by).  Sets the caller local pkgver,
// empty when the header cannot be read.
void _unicef_cardexp_pkgver(string scalar fname)
{
    real scalar      fh, i
    string scalar    line, tok
    string rowvector toks

    st_local("pkgver", "")
    if (fname == "") return
    fh = _fopen(fname, "r")
    if (fh < 0) return

    while ((line = fget(fh)) != J(0, 0, "")) {
        line = strtrim(line)
        if (substr(line, 1, 2) != "*!") continue
        toks = tokens(subinstr(line, "*!", " "))
        for (i = 1; i <= cols(toks); i++) {
            tok = toks[i]
            if (substr(tok, 1, 1) == "v" & strlen(tok) > 1) tok = substr(tok, 2, .)
            if (regexm(tok, "^[0-9]+\.[0-9]+")) {
                st_local("pkgver", tok)
                break
            }
        }
        break
    }
    fclose(fh)
}

// The whole document, in card order
void _unicef_cardexp_write(string scalar path)
{
    real scalar      fh, i, j, ndims
    string scalar    pad, dim, nm
    string rowvector codes, names, rel, dflows

    fh = _fopen(path, "w")
    if (fh < 0) {
        _error(603, "could not open " + path + " for writing")
    }
    pad = "  "

    // ---- _metadata -------------------------------------------------------
    fput(fh, "_metadata:")
    _unicef_cardexp_kv(fh, pad, "generated_by",     st_local("generated_by"))
    _unicef_cardexp_kv(fh, pad, "content_type",     st_local("content_type"))
    _unicef_cardexp_kv(fh, pad, "code",             st_local("code"))
    _unicef_cardexp_kv(fh, pad, "metadata_vintage", st_local("metadata_vintage"))
    _unicef_cardexp_kv(fh, pad, "rdm_record",       st_local("rdm_record"))
    _unicef_cardexp_kv(fh, pad, "api_query",        st_local("api_query"))
    _unicef_cardexp_kv(fh, pad, "generated_at",     st_local("generated_at"))

    // ---- top level -------------------------------------------------------
    _unicef_cardexp_kv(fh, "", "code", st_local("code"))
    fput(fh, "found: " + (st_local("found") == "1" ? "true" : "false"))
    _unicef_cardexp_kv(fh, "", "message", st_local("message"))
    if (st_local("found") != "1") {
        fclose(fh)
        return
    }

    // ---- identity --------------------------------------------------------
    fput(fh, "identity:")
    _unicef_cardexp_kv(fh, pad, "code",     st_local("code"))
    _unicef_cardexp_kv(fh, pad, "name",     st_local("name"))
    _unicef_cardexp_kv(fh, pad, "category", st_local("category"))
    dflows = tokens(subinstr(st_local("dataflows"), ",", " "))
    if (cols(dflows) > 0) {
        fput(fh, pad + "dataflows:")
        for (i = 1; i <= cols(dflows); i++) {
            fput(fh, pad + "- " + _unicef_cardexp_q(dflows[i]))
        }
    }
    fput(fh, pad + "found: true")
    fput(fh, pad + "has_rdm: "     + (st_local("has_rdm")     == "1" ? "true" : "false"))
    fput(fh, pad + "has_details: " + (st_local("has_details") == "1" ? "true" : "false"))
    fput(fh, pad + "has_sdmx: "    + (st_local("has_sdmx")    == "1" ? "true" : "false"))

    // ---- reference -------------------------------------------------------
    if (_unicef_cardexp_any("definition numerator denominator additional_details aggregation_method aggregation_population")) {
        fput(fh, "reference:")
        _unicef_cardexp_kv(fh, pad, "definition",             st_local("definition"))
        _unicef_cardexp_kv(fh, pad, "numerator",              st_local("numerator"))
        _unicef_cardexp_kv(fh, pad, "denominator",            st_local("denominator"))
        _unicef_cardexp_kv(fh, pad, "additional_details",     st_local("additional_details"))
        _unicef_cardexp_kv(fh, pad, "aggregation_method",     st_local("aggregation_method"))
        _unicef_cardexp_kv(fh, pad, "aggregation_population", st_local("aggregation_population"))
    }

    // ---- long_form -------------------------------------------------------
    if (_unicef_cardexp_any("rationale concepts computation_method limitations sdg_progress_methodology")) {
        fput(fh, "long_form:")
        _unicef_cardexp_kv(fh, pad, "rationale",                st_local("rationale"))
        _unicef_cardexp_kv(fh, pad, "concepts",                 st_local("concepts"))
        _unicef_cardexp_kv(fh, pad, "computation_method",       st_local("computation_method"))
        _unicef_cardexp_kv(fh, pad, "limitations",              st_local("limitations"))
        _unicef_cardexp_kv(fh, pad, "sdg_progress_methodology", st_local("sdg_progress_methodology"))
    }

    // ---- taxonomy --------------------------------------------------------
    if (_unicef_cardexp_any("sector domain subdomain indicator_type custodian co_custodians data_sources tags")) {
        fput(fh, "taxonomy:")
        _unicef_cardexp_kv(fh, pad, "sector",         st_local("sector"))
        _unicef_cardexp_kv(fh, pad, "domain",         st_local("domain"))
        _unicef_cardexp_kv(fh, pad, "subdomain",      st_local("subdomain"))
        _unicef_cardexp_kv(fh, pad, "indicator_type", st_local("indicator_type"))
        _unicef_cardexp_kv(fh, pad, "custodian",      st_local("custodian"))
        _unicef_cardexp_list(fh, pad, "co_custodians", st_local("co_custodians"))
        _unicef_cardexp_list(fh, pad, "data_sources",  st_local("data_sources"))
        _unicef_cardexp_list(fh, pad, "tags",          st_local("tags"))
    }

    // ---- classification --------------------------------------------------
    if (_unicef_cardexp_any("sdg_target sp_indicator is_sdg is_sowc is_covid is_emergency is_countdown2030 is_unicef_custodian")) {
        fput(fh, "classification:")
        _unicef_cardexp_kv(fh, pad, "sdg_target",   st_local("sdg_target"))
        _unicef_cardexp_kv(fh, pad, "sp_indicator", st_local("sp_indicator"))
        _unicef_cardexp_bare(fh, pad, "is_sdg",              st_local("is_sdg"))
        _unicef_cardexp_bare(fh, pad, "is_sowc",             st_local("is_sowc"))
        _unicef_cardexp_bare(fh, pad, "is_covid",            st_local("is_covid"))
        _unicef_cardexp_bare(fh, pad, "is_emergency",        st_local("is_emergency"))
        _unicef_cardexp_bare(fh, pad, "is_countdown2030",    st_local("is_countdown2030"))
        _unicef_cardexp_bare(fh, pad, "is_unicef_custodian", st_local("is_unicef_custodian"))
    }

    // ---- related ---------------------------------------------------------
    rel = tokens(st_local("related"))
    if (cols(rel) > 0) {
        fput(fh, "related:")
        for (i = 1; i <= cols(rel); i++) {
            fput(fh, "- code: " + _unicef_cardexp_q(rel[i]))
            // related_names is "; "-joined and positionally aligned; empty
            // slots must be preserved, so index it rather than tokenise it
            nm = _unicef_cardexp_nth(st_local("related_names"), i)
            if (strtrim(nm) != "") {
                fput(fh, "  name: " + _unicef_cardexp_q(nm))
            }
        }
    }

    // ---- dims ------------------------------------------------------------
    // The {dimension, codes, names} contract, straight from the card's
    // per-dimension returns - names only when the labels differ from the
    // codes, exactly as Python/R write it.
    ndims = strtoreal(st_local("n_dims"))
    if (ndims == . | ndims < 0) ndims = 0
    if (ndims > 0) {
        fput(fh, "dims:")
        for (i = 1; i <= ndims; i++) {
            dim = strtrim(st_local("dim" + strofreal(i)))
            if (dim == "") continue
            fput(fh, "- dimension: " + _unicef_cardexp_q(dim))
            // dim<i>_codes is "|"-joined: a codelist code may contain spaces
            // ("AIDS Indicator Survey 2003-04"), which tokens() shredded
            codes = _unicef_cardexp_pipelist(st_local("dim" + strofreal(i) + "_codes"))
            if (cols(codes) > 0) {
                fput(fh, "  codes:")
                for (j = 1; j <= cols(codes); j++) {
                    fput(fh, "  - " + _unicef_cardexp_q(codes[j]))
                }
            }
            // dim<i>_names is "|"-joined (labels may contain semicolons)
            names = _unicef_cardexp_pipelist(st_local("dim" + strofreal(i) + "_names"))
            if (cols(names) > 0) {
                fput(fh, "  names:")
                for (j = 1; j <= cols(names); j++) {
                    fput(fh, "  - " + _unicef_cardexp_q(names[j]))
                }
            }
        }
    }

    // ---- links -----------------------------------------------------------
    if (_unicef_cardexp_any("urn api_query rdm_record")) {
        fput(fh, "links:")
        _unicef_cardexp_kv(fh, pad, "urn",        st_local("urn"))
        _unicef_cardexp_kv(fh, pad, "api_query",  st_local("api_query"))
        _unicef_cardexp_kv(fh, pad, "rdm_record", st_local("rdm_record"))
    }

    // ---- provenance ------------------------------------------------------
    if (_unicef_cardexp_any("rdm_id rdm_published metadata_vintage source retrieved citation")) {
        fput(fh, "provenance:")
        _unicef_cardexp_bare(fh, pad, "rdm_id",        st_local("rdm_id"))
        _unicef_cardexp_bare(fh, pad, "rdm_published", st_local("rdm_published"))
        _unicef_cardexp_kv(fh, pad, "metadata_vintage", st_local("metadata_vintage"))
        _unicef_cardexp_kv(fh, pad, "source",           st_local("source"))
        _unicef_cardexp_kv(fh, pad, "retrieved",        st_local("retrieved"))
        _unicef_cardexp_kv(fh, pad, "citation",         st_local("citation"))
    }

    fclose(fh)
}


// ===========================================================================
// JSON writer - the SAME document as _unicef_cardexp_write(), other encoding
//
// Built as a buffer of encoded rows rather than written straight out, because
// JSON needs a comma between siblings and that is only knowable from the NEXT
// line.  Each row is "<depth>\1<opener>\1<text>":
//   depth  = nesting level; the line is indented 2*depth spaces
//   opener = 1 for a line ending in "{" or "[" (an opener NEVER takes a comma)
//   text   = the line without its trailing comma
// _unicef_cardexp_jwrite() then adds "," to a row whenever the FOLLOWING row
// sits at the same depth or deeper (a parent's closer sits one level up, so it
// is exactly the sibling test).  Helpers return row vectors and the document
// builder concatenates them - no shared mutable state, no reliance on
// argument aliasing.
// ===========================================================================

// n blanks (the JSON indent)
string scalar _unicef_cardexp_pad(real scalar n)
{
    if (n < 1) return("")
    return(sprintf("%" + strofreal(n) + "s", " "))
}

// Two uppercase hex digits ("0F"), for \u00XX control-byte escapes
string scalar _unicef_cardexp_hex2(real scalar n)
{
    string scalar d
    d = "0123456789ABCDEF"
    return(substr(d, floor(n / 16) + 1, 1) + substr(d, mod(n, 16) + 1, 1))
}

// JSON string CONTENT (no surrounding quotes): escape backslash and double
// quote first, then the named control escapes, then any remaining C0 byte as
// \u00XX.  Bytes >= 0x80 pass through untouched, so UTF-8 text stays UTF-8
// (Python's ensure_ascii=False / jsonlite's default).
string scalar _unicef_cardexp_jesc(string scalar s)
{
    string scalar v, dq, bs
    real scalar   i

    dq = char(34)
    bs = char(92)
    v  = s
    v  = subinstr(v, bs, bs + bs)
    v  = subinstr(v, dq, bs + dq)
    v  = subinstr(v, char(8),  bs + "b")
    v  = subinstr(v, char(9),  bs + "t")
    v  = subinstr(v, char(10), bs + "n")
    v  = subinstr(v, char(12), bs + "f")
    v  = subinstr(v, char(13), bs + "r")
    for (i = 1; i <= 31; i++) {
        if (i == 8 | i == 9 | i == 10 | i == 12 | i == 13) continue
        if (strpos(v, char(i)) > 0) {
            v = subinstr(v, char(i), bs + "u00" + _unicef_cardexp_hex2(i))
        }
    }
    return(v)
}

// A quoted JSON string
string scalar _unicef_cardexp_jstr(string scalar s)
{
    return(char(34) + _unicef_cardexp_jesc(s) + char(34))
}

// A registry boolean as a JSON literal.  The shipped YAMLs write true/false,
// but anything unexpected is quoted rather than emitted as invalid JSON.
string scalar _unicef_cardexp_jbool(string scalar s)
{
    string scalar v
    v = strlower(strtrim(s))
    if (v == "true"  | v == "1" | v == "yes") return("true")
    if (v == "false" | v == "0" | v == "no")  return("false")
    return(_unicef_cardexp_jstr(strtrim(s)))
}

// A registry integer as a JSON number (quoted when it is not one)
string scalar _unicef_cardexp_jnum(string scalar s)
{
    string scalar v
    v = strtrim(s)
    if (regexm(v, "^-?[0-9]+(\.[0-9]+)?$")) return(v)
    return(_unicef_cardexp_jstr(v))
}

// One encoded buffer row
string colvector _unicef_cardexp_jrow(real scalar depth, real scalar opener,
                                      string scalar text)
{
    return(strofreal(depth) + char(1) + strofreal(opener) + char(1) + text)
}

// "key": "value" - emitted only when the value is non-empty (the YAML writer's
// _unicef_cardexp_kv guard, so both encodings omit the same keys)
string colvector _unicef_cardexp_jkv(real scalar depth, string scalar key,
                                     string scalar val)
{
    if (strtrim(val) == "") return(J(0, 1, ""))
    return(_unicef_cardexp_jrow(depth, 0,
           _unicef_cardexp_jstr(key) + ": " + _unicef_cardexp_jstr(val)))
}

// "key": <literal> for a bool or a number (mirrors _unicef_cardexp_bare)
string colvector _unicef_cardexp_jbare(real scalar depth, string scalar key,
                                       string scalar val, real scalar isbool)
{
    if (strtrim(val) == "") return(J(0, 1, ""))
    return(_unicef_cardexp_jrow(depth, 0,
           _unicef_cardexp_jstr(key) + ": " +
           (isbool ? _unicef_cardexp_jbool(val) : _unicef_cardexp_jnum(val))))
}

// "key": [ "a", "b" ] from an already-split item vector; nothing when empty
string colvector _unicef_cardexp_jstrarr(real scalar depth, string scalar key,
                                         string rowvector items)
{
    string colvector out
    real scalar      i

    if (cols(items) == 0) return(J(0, 1, ""))
    out = _unicef_cardexp_jrow(depth, 1, _unicef_cardexp_jstr(key) + ": [")
    for (i = 1; i <= cols(items); i++) {
        out = out \ _unicef_cardexp_jrow(depth + 1, 0, _unicef_cardexp_jstr(items[i]))
    }
    return(out \ _unicef_cardexp_jrow(depth, 0, "]"))
}

// "key": [ ... ] from a "a; b; c" scalar (mirrors _unicef_cardexp_list)
string colvector _unicef_cardexp_jlist(real scalar depth, string scalar key,
                                       string scalar val)
{
    return(_unicef_cardexp_jstrarr(depth, key, _unicef_cardexp_items(val)))
}

// The whole document as buffer rows, in card order.  KEEP IN LOCKSTEP WITH
// _unicef_cardexp_write(): same sections, same order, same emit-if-non-empty
// guards.
string colvector _unicef_cardexp_jdoc()
{
    string colvector out
    real scalar      i, j, ndims
    string scalar    dim, nm
    string rowvector codes, names, rel, dflows

    out = _unicef_cardexp_jrow(0, 1, "{")

    // ---- _metadata -------------------------------------------------------
    out = out \ _unicef_cardexp_jrow(1, 1, _unicef_cardexp_jstr("_metadata") + ": {")
    out = out \ _unicef_cardexp_jkv(2, "generated_by",     st_local("generated_by"))
    out = out \ _unicef_cardexp_jkv(2, "content_type",     st_local("content_type"))
    out = out \ _unicef_cardexp_jkv(2, "code",             st_local("code"))
    out = out \ _unicef_cardexp_jkv(2, "metadata_vintage", st_local("metadata_vintage"))
    out = out \ _unicef_cardexp_jkv(2, "rdm_record",       st_local("rdm_record"))
    out = out \ _unicef_cardexp_jkv(2, "api_query",        st_local("api_query"))
    out = out \ _unicef_cardexp_jkv(2, "generated_at",     st_local("generated_at"))
    out = out \ _unicef_cardexp_jrow(1, 0, "}")

    // ---- top level -------------------------------------------------------
    out = out \ _unicef_cardexp_jkv(1, "code", st_local("code"))
    out = out \ _unicef_cardexp_jrow(1, 0, _unicef_cardexp_jstr("found") + ": " +
                                     (st_local("found") == "1" ? "true" : "false"))
    out = out \ _unicef_cardexp_jkv(1, "message", st_local("message"))
    if (st_local("found") != "1") {
        return(out \ _unicef_cardexp_jrow(0, 0, "}"))
    }

    // ---- identity --------------------------------------------------------
    out = out \ _unicef_cardexp_jrow(1, 1, _unicef_cardexp_jstr("identity") + ": {")
    out = out \ _unicef_cardexp_jkv(2, "code",     st_local("code"))
    out = out \ _unicef_cardexp_jkv(2, "name",     st_local("name"))
    out = out \ _unicef_cardexp_jkv(2, "category", st_local("category"))
    dflows = tokens(subinstr(st_local("dataflows"), ",", " "))
    out = out \ _unicef_cardexp_jstrarr(2, "dataflows", dflows)
    out = out \ _unicef_cardexp_jrow(2, 0, _unicef_cardexp_jstr("found") + ": true")
    out = out \ _unicef_cardexp_jrow(2, 0, _unicef_cardexp_jstr("has_rdm") + ": " +
                                     (st_local("has_rdm") == "1" ? "true" : "false"))
    out = out \ _unicef_cardexp_jrow(2, 0, _unicef_cardexp_jstr("has_details") + ": " +
                                     (st_local("has_details") == "1" ? "true" : "false"))
    out = out \ _unicef_cardexp_jrow(2, 0, _unicef_cardexp_jstr("has_sdmx") + ": " +
                                     (st_local("has_sdmx") == "1" ? "true" : "false"))
    out = out \ _unicef_cardexp_jrow(1, 0, "}")

    // ---- reference -------------------------------------------------------
    if (_unicef_cardexp_any("definition numerator denominator additional_details aggregation_method aggregation_population")) {
        out = out \ _unicef_cardexp_jrow(1, 1, _unicef_cardexp_jstr("reference") + ": {")
        out = out \ _unicef_cardexp_jkv(2, "definition",             st_local("definition"))
        out = out \ _unicef_cardexp_jkv(2, "numerator",              st_local("numerator"))
        out = out \ _unicef_cardexp_jkv(2, "denominator",            st_local("denominator"))
        out = out \ _unicef_cardexp_jkv(2, "additional_details",     st_local("additional_details"))
        out = out \ _unicef_cardexp_jkv(2, "aggregation_method",     st_local("aggregation_method"))
        out = out \ _unicef_cardexp_jkv(2, "aggregation_population", st_local("aggregation_population"))
        out = out \ _unicef_cardexp_jrow(1, 0, "}")
    }

    // ---- long_form -------------------------------------------------------
    if (_unicef_cardexp_any("rationale concepts computation_method limitations sdg_progress_methodology")) {
        out = out \ _unicef_cardexp_jrow(1, 1, _unicef_cardexp_jstr("long_form") + ": {")
        out = out \ _unicef_cardexp_jkv(2, "rationale",                st_local("rationale"))
        out = out \ _unicef_cardexp_jkv(2, "concepts",                 st_local("concepts"))
        out = out \ _unicef_cardexp_jkv(2, "computation_method",       st_local("computation_method"))
        out = out \ _unicef_cardexp_jkv(2, "limitations",              st_local("limitations"))
        out = out \ _unicef_cardexp_jkv(2, "sdg_progress_methodology", st_local("sdg_progress_methodology"))
        out = out \ _unicef_cardexp_jrow(1, 0, "}")
    }

    // ---- taxonomy --------------------------------------------------------
    if (_unicef_cardexp_any("sector domain subdomain indicator_type custodian co_custodians data_sources tags")) {
        out = out \ _unicef_cardexp_jrow(1, 1, _unicef_cardexp_jstr("taxonomy") + ": {")
        out = out \ _unicef_cardexp_jkv(2, "sector",         st_local("sector"))
        out = out \ _unicef_cardexp_jkv(2, "domain",         st_local("domain"))
        out = out \ _unicef_cardexp_jkv(2, "subdomain",      st_local("subdomain"))
        out = out \ _unicef_cardexp_jkv(2, "indicator_type", st_local("indicator_type"))
        out = out \ _unicef_cardexp_jkv(2, "custodian",      st_local("custodian"))
        out = out \ _unicef_cardexp_jlist(2, "co_custodians", st_local("co_custodians"))
        out = out \ _unicef_cardexp_jlist(2, "data_sources",  st_local("data_sources"))
        out = out \ _unicef_cardexp_jlist(2, "tags",          st_local("tags"))
        out = out \ _unicef_cardexp_jrow(1, 0, "}")
    }

    // ---- classification --------------------------------------------------
    if (_unicef_cardexp_any("sdg_target sp_indicator is_sdg is_sowc is_covid is_emergency is_countdown2030 is_unicef_custodian")) {
        out = out \ _unicef_cardexp_jrow(1, 1, _unicef_cardexp_jstr("classification") + ": {")
        out = out \ _unicef_cardexp_jkv(2, "sdg_target",   st_local("sdg_target"))
        out = out \ _unicef_cardexp_jkv(2, "sp_indicator", st_local("sp_indicator"))
        out = out \ _unicef_cardexp_jbare(2, "is_sdg",              st_local("is_sdg"), 1)
        out = out \ _unicef_cardexp_jbare(2, "is_sowc",             st_local("is_sowc"), 1)
        out = out \ _unicef_cardexp_jbare(2, "is_covid",            st_local("is_covid"), 1)
        out = out \ _unicef_cardexp_jbare(2, "is_emergency",        st_local("is_emergency"), 1)
        out = out \ _unicef_cardexp_jbare(2, "is_countdown2030",    st_local("is_countdown2030"), 1)
        out = out \ _unicef_cardexp_jbare(2, "is_unicef_custodian", st_local("is_unicef_custodian"), 1)
        out = out \ _unicef_cardexp_jrow(1, 0, "}")
    }

    // ---- related ---------------------------------------------------------
    rel = tokens(st_local("related"))
    if (cols(rel) > 0) {
        out = out \ _unicef_cardexp_jrow(1, 1, _unicef_cardexp_jstr("related") + ": [")
        for (i = 1; i <= cols(rel); i++) {
            out = out \ _unicef_cardexp_jrow(2, 1, "{")
            out = out \ _unicef_cardexp_jkv(3, "code", rel[i])
            // related_names is "; "-joined and positionally aligned; an empty
            // slot must stay empty, so index it rather than tokenise it
            nm = _unicef_cardexp_nth(st_local("related_names"), i)
            out = out \ _unicef_cardexp_jkv(3, "name", nm)
            out = out \ _unicef_cardexp_jrow(2, 0, "}")
        }
        out = out \ _unicef_cardexp_jrow(1, 0, "]")
    }

    // ---- dims ------------------------------------------------------------
    ndims = strtoreal(st_local("n_dims"))
    if (ndims == . | ndims < 0) ndims = 0
    if (ndims > 0) {
        out = out \ _unicef_cardexp_jrow(1, 1, _unicef_cardexp_jstr("dims") + ": [")
        for (i = 1; i <= ndims; i++) {
            dim = strtrim(st_local("dim" + strofreal(i)))
            if (dim == "") continue
            out = out \ _unicef_cardexp_jrow(2, 1, "{")
            out = out \ _unicef_cardexp_jkv(3, "dimension", dim)
            // "|"-joined for the same reason the YAML writer splits on "|":
            // a codelist code may contain spaces
            codes = _unicef_cardexp_pipelist(st_local("dim" + strofreal(i) + "_codes"))
            out = out \ _unicef_cardexp_jstrarr(3, "codes", codes)
            // dim<i>_names is "|"-joined (labels may contain semicolons)
            names = _unicef_cardexp_pipelist(st_local("dim" + strofreal(i) + "_names"))
            out = out \ _unicef_cardexp_jstrarr(3, "names", names)
            out = out \ _unicef_cardexp_jrow(2, 0, "}")
        }
        out = out \ _unicef_cardexp_jrow(1, 0, "]")
    }

    // ---- links -----------------------------------------------------------
    if (_unicef_cardexp_any("urn api_query rdm_record")) {
        out = out \ _unicef_cardexp_jrow(1, 1, _unicef_cardexp_jstr("links") + ": {")
        out = out \ _unicef_cardexp_jkv(2, "urn",        st_local("urn"))
        out = out \ _unicef_cardexp_jkv(2, "api_query",  st_local("api_query"))
        out = out \ _unicef_cardexp_jkv(2, "rdm_record", st_local("rdm_record"))
        out = out \ _unicef_cardexp_jrow(1, 0, "}")
    }

    // ---- provenance ------------------------------------------------------
    if (_unicef_cardexp_any("rdm_id rdm_published metadata_vintage source retrieved citation")) {
        out = out \ _unicef_cardexp_jrow(1, 1, _unicef_cardexp_jstr("provenance") + ": {")
        out = out \ _unicef_cardexp_jbare(2, "rdm_id",        st_local("rdm_id"), 0)
        out = out \ _unicef_cardexp_jbare(2, "rdm_published", st_local("rdm_published"), 1)
        out = out \ _unicef_cardexp_jkv(2, "metadata_vintage", st_local("metadata_vintage"))
        out = out \ _unicef_cardexp_jkv(2, "source",           st_local("source"))
        out = out \ _unicef_cardexp_jkv(2, "retrieved",        st_local("retrieved"))
        out = out \ _unicef_cardexp_jkv(2, "citation",         st_local("citation"))
        out = out \ _unicef_cardexp_jrow(1, 0, "}")
    }

    return(out \ _unicef_cardexp_jrow(0, 0, "}"))
}

// Render the buffer: 2-space indent per level, and a comma on any row whose
// SUCCESSOR is a sibling or deeper (openers never take one).
void _unicef_cardexp_jwrite(string scalar path)
{
    string colvector rows, text
    real colvector   depth, opener
    real scalar      fh, i, n, p, comma
    string scalar    r, rest, sep

    sep  = char(1)
    rows = _unicef_cardexp_jdoc()
    n    = rows(rows)

    depth  = J(n, 1, 0)
    opener = J(n, 1, 0)
    text   = J(n, 1, "")
    for (i = 1; i <= n; i++) {
        r        = rows[i]
        p        = strpos(r, sep)
        depth[i] = strtoreal(substr(r, 1, p - 1))
        rest     = substr(r, p + 1, .)
        p        = strpos(rest, sep)
        opener[i] = strtoreal(substr(rest, 1, p - 1))
        text[i]   = substr(rest, p + 1, .)
    }

    fh = _fopen(path, "w")
    if (fh < 0) {
        _error(603, "could not open " + path + " for writing")
    }
    for (i = 1; i <= n; i++) {
        comma = 0
        if (i < n & opener[i] == 0) {
            if (depth[i + 1] >= depth[i]) comma = 1
        }
        fput(fh, _unicef_cardexp_pad(2 * depth[i]) + text[i] + (comma ? "," : ""))
    }
    fclose(fh)
}

end
*! v 1.1.0  17Aug2026               by Joao Pedro Azevedo (UNICEF)
* v1.1.0: JSON export alongside YAML - the format follows the saving()
*         extension and format(yaml|json) overrides it.  Both encodings carry
*         identical keys and values (pass-3 card-export contract).
* v1.0.0: Pass 3 of the RDM integration roadmap: standalone indicator-card
*         YAML export, offline from the card store.
