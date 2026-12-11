*******************************************************************************
* _unicef_rdm_describe.ado
*! v 1.2.0  17Aug2026               by Joao Pedro Azevedo (UNICEF)
* Display the RDM reference metadata block for one indicator
* (backs the "unicefdata describe, indicator(CODE)" subcommand)
*
* Sources (offline-first, see docs/RDM_INTEGRATION_PLAN.md): describe no
* longer reads the YAMLs itself - every field comes from the single card
* assembler _unicef_indicator_card (internal/RDM_INTEGRATION_ROADMAP.md,
* "Architecture: one indicator card, many renderers"), which resolves
*   _unicefdata_indicators.yaml         - short enrichment fields (shipped)
*   _unicefdata_indicator_details.yaml  - long-form texts, loaded on demand:
*       local package dir first, then PLUS/_/, then a one-time https download
*       cached under PLUS/_/ (same local-then-remote pattern as
*       _unicefdata_setup)
*   _unicefdata_indicators_metadata.yaml - SDMX urn, dataflows, disaggregations
*
* Graceful paths:
*   - indicator not in the registry            -> error 111 with search hint
*   - indicator in registry, no RDM record     -> "No RDM metadata" note, rc 0
*   - details file unavailable (offline)       -> short fields only, rc 0
*
* saving() is branch-independent: on BOTH the RDM and the no-RDM path an export
* failure propagates (rc != 0) and r(saving) is set only when a file was
* written.  It used to be "capture noisily" on the no-RDM branch, which exited
* 0 with no r(saving) after a failed write (roadmap pass 3b, finding 5).
*
* saving() writes YAML *or* JSON: the format follows the file EXTENSION
* (".json" -> JSON, everything else -> YAML) and format(yaml|json) overrides
* it.  Both encodings carry identical keys and values; the chosen one comes
* back in r(saving_format).
*
* The export carries NO generated_at timestamp by default, so repeat exports
* of the same indicator from the same metadata vintage are byte-identical and
* diffable against the Python/R exports.  stamp adds a wall-clock stamp;
* generated_at("<ISO-8601>") sets an explicit one.  Both are forwarded to
* _unicef_card_export (roadmap pass 3b, finding 2).
*
* Unreleased: ONE GUTTER (info() card layout v2).  describe now shares the
* card's geometry: every field row is a {p2colset 2 15 15 2}/{p2col} pair
* (label column 2, value and its wraps column 15), which removes the ragged
* " Code:" (1 space) vs "  Name:" (2 spaces) split; every long-form paragraph
* uses a FLAT {p 14 14 2} indent, so wrapped narrative is rectangular instead
* of stepping two columns right of its own first line; section labels are
* bold at column 2; and every rule is a bare {hline}, which spans linesize
* the way the wrapped text already did ({hline 70} did not).
*
* Unreleased: SINGLE CARD SOURCE + FULL r() RETURNS + saving().  Field lookup
* moved to _unicef_indicator_card (no duplicated parsing); describe now
* RETURNS the long-form texts (rationale, concepts, computation_method,
* limitations, sdg_progress_methodology) and the classification/provenance
* fields it previously only displayed (sp_indicator, is_countdown2030,
* is_unicef_custodian, aggregation_*, additional_details, urn, api_query,
* rdm_record, category, dims, related, citation, metadata_vintage);
* saving(file.yaml|file.json) [replace] writes the standalone indicator card.
*
* v1.1.0: QUOTE-SAFE CAPTURE AND DISPLAY.  Field values are copied from r()
* into locals via Mata st_local()/st_global() (never interpolated into macro
* expressions), long values are printed from Mata printf(), and return values
* travel through the ": copy local" idiom.  Arbitrary content - embedded
* quotes, apostrophe-parenthesis openings, values ending in a double quote -
* can no longer break parsing or display.
*******************************************************************************

program define _unicef_rdm_describe, rclass
    version 14.0

    syntax , INDicator(string) [VERBOSE METApath(string) NODOWNload           ///
             SAVing(string) REPLACE STamp GENerated_at(string)                ///
             FORMAT(string)]

    quietly {

        local indicator_upper = upper(strtrim("`indicator'"))

        *-----------------------------------------------------------------------
        * One assembler call: every displayed and returned field comes from
        * the card (no duplicated YAML lookup logic lives here)
        *-----------------------------------------------------------------------

        capture _unicef_indicator_card, indicator("`indicator_upper'")         ///
            metapath(`"`metapath'"') `nodownload' `verbose'
        if (_rc != 0) {
            local _crc = _rc
            noi di as err "Indicator card could not be assembled (rc=`_crc')."
            noi di as text "Run {stata unicefdata_sync} to (re)install the metadata files."
            exit `_crc'
        }

        if (r(found) != 1) {
            noi di ""
            noi di as err "  Indicator '`indicator_upper'' not found in metadata."
            noi di as text "  Use {stata unicefdata search, text(`indicator_upper')} to search for similar indicators."
            noi di ""
            exit 111
        }

        local has_details = r(has_details)
        local has_rdm     = r(has_rdm)
        local n_related   = r(n_related)

        * Quote-safe capture of every card field (values never enter a macro
        * expression - they travel through Mata st_global()/st_local())
        local _cardfields "name category dataflows dataflow_registry description definition definition_rdm numerator denominator additional_details aggregation_method aggregation_population rationale concepts computation_method limitations sdg_progress_methodology sector domain subdomain indicator_type custodian co_custodians data_sources tags sdg_target sp_indicator is_sdg is_sowc is_covid is_emergency is_countdown2030 is_unicef_custodian related related_names dims dims_all urn api_query rdm_record rdm_id rdm_code rdm_published metadata_vintage retrieved source citation message details_file name_fr name_es name_ar"
        mata: _unicef_rdm_r2locals(st_local("_cardfields"), "")

        * The historical return name for the related codes is the registry
        * field name; the card exposes the same list as r(related)
        local related_indicators : copy local related

        * Display label for the dataflow line: the SDMX codelist list when the
        * indicator has one, else the registry's single-dataflow hint (tier-2
        * indicators carry no codelist dataflows - the card leaves r(dataflows)
        * empty there for Python/R parity)
        local dataflow_label : copy local dataflows
        local _len : length local dataflow_label
        if (`_len' == 0) local dataflow_label : copy local dataflow_registry

        * describe's flat view is the registry-record view: the definition is
        * the RDM one, WITHOUT the card's codelist-description fallback, so
        * r(definition) stays equal to Python describe_indicator()['definition']
        local definition : copy local definition_rdm

        *-----------------------------------------------------------------------
        * Graceful path: indicator exists but carries no RDM record
        *-----------------------------------------------------------------------

        if (`has_rdm' == 0) {
            noi di ""
            noi di as text "{hline}"
            noi di as text "No RDM metadata for " as result "`indicator_upper'"
            noi di as text "{hline}"
            noi mata: _unicef_rdm_field("Name", st_local("name"))
            noi di as text "{p 1 1 2}This indicator is in the unicefData registry but has no record in the UNICEF Reference Data Manager (RDM). RDM coverage is best-effort (about 75% of registry indicators).{p_end}"
            noi di as text "{p 1 1 2}Use {stata unicefdata, info(`indicator_upper')} for SDMX metadata and disaggregations.{p_end}"
            noi di as text "{p2colreset}{hline}"

            * saving() behaves IDENTICALLY on both branches: an export failure
            * propagates (it is not swallowed) and r(saving) is set only when a
            * file was actually written
            local _savefmt ""
            if (`"`saving'"' != "") {
                _unicef_card_export, indicator("`indicator_upper'")              ///
                    saving(`"`saving'"') `replace' metapath(`"`metapath'"')      ///
                    `nodownload' `verbose' `stamp'                               ///
                    generated_at(`"`generated_at'"') format(`"`format'"')
                local _savefmt "`r(format)'"
                noi di as text "  card written to " as result `"`saving'"'       ///
                    as text " (`_savefmt')"
            }

            return local indicator "`indicator_upper'"
            return local name : copy local name
            return local category "`category'"
            return local urn : copy local urn
            return local api_query "`api_query'"
            return local dims "`dims'"
            return local metadata_vintage "`metadata_vintage'"
            if (`"`saving'"' != "") {
                return local saving `"`saving'"'
                return local saving_format "`_savefmt'"
            }
            return scalar has_details = `has_details'
            return scalar found_rdm = 0
            exit 0
        }

    } // end quietly

    *---------------------------------------------------------------------------
    * Display the metadata block (values printed from Mata: quote-safe)
    *---------------------------------------------------------------------------

    noi di ""
    noi di as text "{hline}"
    noi di as text "RDM Indicator Metadata: " as result "`indicator_upper'"
    noi di as text "{hline}"
    noi di ""
    noi mata: _unicef_rdm_field("Code", st_local("indicator_upper"))
    noi mata: _unicef_rdm_field("Name", st_local("name"))
    noi mata: _unicef_rdm_field("Dataflow", st_local("dataflow_label"))

    * Sector taxonomy: sector > domain > subdomain
    mata: st_local("taxonomy", _unicef_rdm_tax(st_local("sector"), st_local("domain"), st_local("subdomain")))
    noi mata: _unicef_rdm_field("Sector", st_local("taxonomy"))
    noi mata: _unicef_rdm_field("Type", st_local("indicator_type"))
    noi mata: _unicef_rdm_field("Custodian", st_local("custodian"))
    noi mata: _unicef_rdm_field("Co-custodians", st_local("co_custodians"))
    noi mata: _unicef_rdm_field("Data sources", st_local("data_sources"))
    noi mata: _unicef_rdm_field("Tags", st_local("tags"))

    * Classification flags (shown only when RDM provides them).  {space 2}
    * rather than two literal spaces: SMCL paragraph mode collapses runs of
    * spaces, and {space N} beside PLAIN text is safe (it is the
    * {space N}{stata ...} adjacency that breaks a link).
    local flagline ""
    foreach f in sdg sowc covid emergency countdown2030 unicef_custodian {
        if ("`is_`f''" != "") {
            local flagval = cond("`is_`f''" == "true", "yes", "no")
            local flagname = upper("`f'")
            if ("`flagline'" == "") local flagline "`flagname': `flagval'"
            else                    local flagline "`flagline'{space 2}`flagname': `flagval'"
        }
    }
    noi mata: _unicef_rdm_field("Classifications", st_local("flagline"))
    noi mata: _unicef_rdm_field("SDG target", st_local("sdg_target"))
    noi mata: _unicef_rdm_field("SP indicator", st_local("sp_indicator"))

    * Multilingual names (when present)
    noi mata: _unicef_rdm_field("Name (fr)", st_local("name_fr"))
    noi mata: _unicef_rdm_field("Name (es)", st_local("name_es"))
    noi mata: _unicef_rdm_field("Name (ar)", st_local("name_ar"))

    * Long-form sections
    local lbl_definition "Definition"
    local lbl_numerator "Numerator"
    local lbl_denominator "Denominator"
    local lbl_aggregation_method "Aggregation method"
    local lbl_aggregation_population "Aggregation population"
    local lbl_additional_details "Additional details"
    foreach f in definition numerator denominator aggregation_method aggregation_population additional_details {
        local _len : length local `f'
        if (`_len' > 0) {
            noi di ""
            noi di as text " {bf:`lbl_`f''}"
            noi mata: _unicef_rdm_para(st_local("`f'"))
        }
    }

    local lbl_rationale "Rationale"
    local lbl_concepts "Concepts"
    local lbl_limitations "Limitations"
    local lbl_computation_method "Computation method"
    local lbl_sdg_progress_methodology "SDG progress methodology"
    foreach f in rationale concepts limitations computation_method sdg_progress_methodology {
        local _len : length local `f'
        if (`_len' > 0) {
            noi di ""
            noi di as text " {bf:`lbl_`f''}"
            noi mata: _unicef_rdm_para(st_local("`f'"))
        }
    }

    * Disaggregations (one compact line, from the card)
    local _len : length local dims_all
    if (`_len' > 0) {
        noi di ""
        noi di as text " {bf:Disaggregations}"
        noi mata: _unicef_rdm_para(subinstr(st_local("dims_all"), "|", "; "))
    }

    * Related indicators: all codes as blue info() links, with their names
    local _len : length local related_indicators
    if (`_len' > 0) {
        noi di ""
        noi di as text " {bf:Related indicators (`n_related')}"
        noi mata: _unicef_rdm_related_named(st_local("related_indicators"), st_local("related_names"))
    }

    * Provenance footer
    noi di ""
    noi di as text "{hline}"
    local pubtxt = cond("`rdm_published'" == "true", "published", "unpublished")
    local codetxt ""
    if ("`rdm_code'" != "" & "`rdm_code'" != "`indicator_upper'") {
        local codetxt ", RDM code `rdm_code'"
    }
    local _rdmline "`rdm_id' (`pubtxt'`codetxt'){space 2}Source: https://rdmapi.unicef.org"
    noi mata: _unicef_rdm_field("RDM id", st_local("_rdmline"))
    noi mata: _unicef_rdm_field("Vintage", st_local("metadata_vintage"))
    noi mata: _unicef_rdm_field("Citation", st_local("citation"))
    if (`has_details' == 0) {
        noi di as text "{p 1 14 2}(long-form details unavailable offline - retry online for the one-time download, or refresh the shipped stores: {stata unicefdata, sync(rdm)}){p_end}"
    }
    noi di as text "{p 1 14 2}{bf:Tip:} {stata unicefdata, info(`indicator_upper')} shows the one-card SDMX+RDM view; {stata unicefdata, indicator(`indicator_upper') clear} attaches these fields as dataset chars by default (opt out with {bf:nordmmeta}){p_end}"
    noi di as text "{p2colreset}{hline}"

    *---------------------------------------------------------------------------
    * Optional card export
    *---------------------------------------------------------------------------

    local _savefmt ""
    if (`"`saving'"' != "") {
        _unicef_card_export, indicator("`indicator_upper'") saving(`"`saving'"') ///
            `replace' metapath(`"`metapath'"') `nodownload' `verbose' `stamp'    ///
            generated_at(`"`generated_at'"') format(`"`format'"')
        local _savefmt "`r(format)'"
        noi di as text "  card written to " as result `"`saving'"'               ///
            as text " (`_savefmt')"
    }

    *---------------------------------------------------------------------------
    * Return values (": copy local" copies contents verbatim - quote-safe)
    *---------------------------------------------------------------------------

    return local indicator "`indicator_upper'"
    return scalar found_rdm = 1
    return scalar has_details = `has_details'
    return scalar n_related = `n_related'

    * identity
    return local name : copy local name
    return local category "`category'"
    return local dataflows : copy local dataflows
    return local dataflow_registry : copy local dataflow_registry

    * reference
    return local definition : copy local definition
    return local numerator : copy local numerator
    return local denominator : copy local denominator
    return local additional_details : copy local additional_details
    return local aggregation_method : copy local aggregation_method
    return local aggregation_population : copy local aggregation_population

    * long_form (pass-3 parity gap closed: displayed AND returned)
    return local rationale : copy local rationale
    return local concepts : copy local concepts
    return local computation_method : copy local computation_method
    return local limitations : copy local limitations
    return local sdg_progress_methodology : copy local sdg_progress_methodology

    * taxonomy
    return local sector : copy local sector
    return local domain : copy local domain
    return local subdomain : copy local subdomain
    return local indicator_type : copy local indicator_type
    return local custodian : copy local custodian
    return local co_custodians : copy local co_custodians
    return local data_sources : copy local data_sources
    return local tags : copy local tags

    * classification
    return local sdg_target : copy local sdg_target
    return local sp_indicator : copy local sp_indicator
    return local is_sdg "`is_sdg'"
    return local is_sowc "`is_sowc'"
    return local is_covid "`is_covid'"
    return local is_emergency "`is_emergency'"
    return local is_countdown2030 "`is_countdown2030'"
    return local is_unicef_custodian "`is_unicef_custodian'"

    * related / dims
    return local related_indicators : copy local related_indicators
    return local related : copy local related
    return local related_names : copy local related_names
    return local dims "`dims'"
    return local dims_all "`dims_all'"

    * links + provenance
    return local urn : copy local urn
    return local api_query "`api_query'"
    return local rdm_record "`rdm_record'"
    return local rdm_id "`rdm_id'"
    return local rdm_code "`rdm_code'"
    return local rdm_published "`rdm_published'"
    return local metadata_vintage "`metadata_vintage'"
    return local retrieved "`retrieved'"
    return local source "`source'"
    return local citation : copy local citation

    * multilingual names
    return local name_fr : copy local name_fr
    return local name_es : copy local name_es
    return local name_ar : copy local name_ar

    if ("`details_file'" != "" & `has_details' == 1) {
        return local details_file "`details_file'"
    }
    if (`"`saving'"' != "") {
        return local saving `"`saving'"'
        return local saving_format "`_savefmt'"
    }

end


*******************************************************************************
* Mata: quote-safe capture and display helpers.
* Mata functions in an ado-file are PRIVATE to the ado-file, so this file
* embeds its own copies (see the note in __unicef_rdm_lookup.ado; keep the
* implementations in sync with _unicef_indicator_info.ado / unicefdata.ado).
*******************************************************************************

capture mata: mata drop _unicef_rdm_r2locals()
capture mata: mata drop _unicef_rdm_paras()
capture mata: mata drop _unicef_rdm_para()
capture mata: mata drop _unicef_rdm_dedupe()
capture mata: mata drop _unicef_rdm_related_all()
capture mata: mata drop _unicef_rdm_related_named()
capture mata: mata drop _unicef_rdm_field()
capture mata: mata drop _unicef_rdm_tax()

mata:

// Order-preserving de-duplication of a code list.  The registry is deduped at
// sync time (rdm_client.normalize_rdm), but an older metadata vintage still
// carries RDM's repeats (MNCH_ANC4 ships CME_MRM0 twice), so every surface
// that lists related codes applies the same guard - the card assembler
// (_unicef_card_related), the info() card (_unicef_rdm_relcodes) and describe.
string rowvector _unicef_rdm_dedupe(string rowvector all)
{
    string rowvector out
    real scalar      i

    out = J(1, 0, "")
    for (i = 1; i <= cols(all); i++) {
        if (cols(out) == 0)           out = all[i]
        else if (!anyof(out, all[i])) out = out, all[i]
    }
    return(out)
}

// Copy r(<name>) return macros into caller locals <prefix><name>
// without any macro interpolation (quote-safe capture).
// NOTE: the card assembler returns flat r(<field>) names, so this reads
// r(<name>) - the RDM YAML parser's r(f_<name>) form is read by the card.
void _unicef_rdm_r2locals(string scalar names, string scalar lprefix)
{
    string rowvector toks
    real scalar      i

    toks = tokens(names)
    for (i = 1; i <= cols(toks); i++) {
        st_local(lprefix + toks[i], st_global("r(" + toks[i] + ")"))
    }
}

// Split a long-form text into paragraphs on blank-line separators
string colvector _unicef_rdm_paras(string scalar s)
{
    string colvector out
    string scalar    rest, sep, para
    real scalar      p

    out  = J(0, 1, "")
    sep  = char(10) + char(10)
    rest = strtrim(s)
    while ((p = strpos(rest, sep)) > 0) {
        para = strtrim(substr(rest, 1, p - 1))
        if (para != "") out = out \ para
        rest = substr(rest, p + 2, .)
        while (substr(rest, 1, 1) == char(10)) rest = substr(rest, 2, .)
    }
    rest = strtrim(rest)
    if (rest != "") out = out \ rest
    return(out)
}

// Display helpers: values printed via printf("%s") so arbitrary content
// (quotes, backticks, parentheses) can never break macro parsing.
// describe ALWAYS prints all paragraphs, blank lines between them
// (display tiering applies to the fetch block and info() card only).
//
// LAYOUT (info() card layout v2, same gutter as the card): the paragraph
// indent is FLAT - first line and continuations both start in column 15, so
// a wrapped paragraph is rectangular.  It used to be {p 4 6 2}, which pushed
// every continuation two columns right of its own first line.
void _unicef_rdm_para(string scalar s)
{
    string colvector paras
    real scalar      i

    if (s == "") return
    paras = _unicef_rdm_paras(s)
    for (i = 1; i <= rows(paras); i++) {
        printf("{p 14 14 2}{res}%s{p_end}\n", subinstr(paras[i], char(10), " "))
        if (i < rows(paras)) printf("\n")
    }
}

// All related codes as blue info() links, one wrapped paragraph on the
// col-15 gutter.  A literal middle dot separates the links: paragraph mode
// collapses the runs of plain spaces this used to rely on, and the {space N}
// fix is the one construct that breaks a following {stata} directive.
void _unicef_rdm_related_all(string scalar rel)
{
    string rowvector codes
    string scalar    q, s, mdot
    real scalar      i

    codes = _unicef_rdm_dedupe(tokens(subinstr(rel, ";", " ")))
    if (cols(codes) == 0) return
    q    = char(34)
    mdot = uchar(183)
    s    = ""
    for (i = 1; i <= cols(codes); i++) {
        s = s + (i > 1 ? " " + mdot + " " : "") +
            "{stata " + q + "unicefdata, info(" + codes[i] + ")" + q + ":" + codes[i] + "}"
    }
    printf("{p 14 14 2}%s{p_end}\n", s)
}

// Related codes with their names: one line per code, the code a blue
// info() link at col 4 and the name (when the local stores know it)
// wrapped at col 26.  names is "; "-joined and positionally aligned with
// the code list, so it is indexed rather than tokenised.
void _unicef_rdm_related_named(string scalar rel, string scalar names)
{
    string rowvector codes, seen
    string scalar    q, nm, rest, item
    real scalar      i, p, pad

    codes = tokens(subinstr(rel, ";", " "))
    if (cols(codes) == 0) return
    q    = char(34)
    rest = names
    seen = J(1, 0, "")
    for (i = 1; i <= cols(codes); i++) {
        // names is positionally aligned with the RAW code list, so the name is
        // consumed for every entry - including a repeat - and only the PRINTING
        // is skipped.  (The store is deduped at sync time; this is the same
        // defensive guard the card and the info() card carry, so no surface can
        // list a code twice while another lists it once.)
        p = strpos(rest, ";")
        if (p > 0) {
            item = strtrim(substr(rest, 1, p - 1))
            rest = substr(rest, p + 1, .)
        }
        else {
            item = strtrim(rest)
            rest = ""
        }
        if (cols(seen) > 0 & anyof(seen, codes[i])) continue
        seen = (seen, codes[i])
        nm   = item
        // pad on the CODE text (SMCL directives are zero-width when rendered,
        // and paragraph mode collapses runs of plain spaces - hence {space N}).
        // {space N} AFTER a directive's closing brace, followed by plain text,
        // is one of the verified-safe forms of that construct.
        if (nm == "") {
            printf("{p 14 36 2}{stata %sunicefdata, info(%s)%s:%s}{p_end}\n",
                   q, codes[i], q, codes[i])
            continue
        }
        pad = 22 - strlen(codes[i])
        if (pad < 2) pad = 2
        printf("{p 14 36 2}{stata %sunicefdata, info(%s)%s:%s}{space %s}{txt}%s{p_end}\n",
               q, codes[i], q, codes[i], strofreal(pad), nm)
    }
}

// One field row on the card's gutter: label in column 2, value (and its
// wraps) in column 15 - the same {p2colset 2 15 15 2} construct the info()
// card uses, so " Code:" / "  Name:" can no longer disagree by a column.
// {p2colset} is re-issued on every row because the caller emits rows from
// separate "mata:" invocations; being inline with the {p2col} it never costs
// a blank line.
void _unicef_rdm_field(string scalar label, string scalar s)
{
    if (strtrim(s) == "") return
    printf("{p2colset 2 15 15 2}{p2col:{txt}%s}{res}%s{p_end}\n",
           label, subinstr(s, char(10), " "))
}

// Join sector > domain > subdomain, skipping empties and sector==domain
string scalar _unicef_rdm_tax(string scalar s, string scalar d, string scalar sub)
{
    string scalar t

    t = s
    if (d != "" & d != s) t = (t != "" ? t + " > " + d : d)
    if (sub != "")        t = (t != "" ? t + " > " + sub : sub)
    return(t)
}

end
*! v 1.2.0  17Aug2026               by Joao Pedro Azevedo (UNICEF)
* Phase 2 of the RDM integration plan (docs/RDM_INTEGRATION_PLAN.md):
* Stata surface for RDM reference metadata.  Pass 3 rewires it onto the
* single card assembler and returns everything it displays.
