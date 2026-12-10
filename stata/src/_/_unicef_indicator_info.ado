*******************************************************************************
* _unicef_indicator_info.ado
*! v 2.0.1  04Dec2026               by Joao Pedro Azevedo (UNICEF)
* Display detailed info about a specific UNICEF indicator using YAML metadata
*
* Unreleased: info() CARD LAYOUT v2 (internal/RDM_INTEGRATION_ROADMAP.md,
*         "info() card layout v2").  One gutter everywhere - labels at
*         column 2, every value and every narrative body at column 15, via
*         {p2colset 2 15 15 2}/{p2col} for the facts rows and {p 14 14 2}
*         for narrative bodies.  Bare {hline} rules (they span linesize, so
*         the box always matches its contents; {hline 70} did not).  The
*         facts block - Definition, Sector, Flags, Dataflow, Disaggreg.,
*         Related, Links - is COMPLETE before any narrative; the long-form
*         text moved into a separate "Indicator details" section whose
*         header carries one right-aligned, CLICKABLE "full text:
*         fullmetadata" link (per-section annotations shrank to a
*         right-aligned "(paragraph 1 of N)", shown only when N > 1).  An
*         indicator with no long-form record ends after the facts rule - no
*         empty section.  Long names WRAP into the gutter instead of
*         truncating (the identity name now comes from the registry copy the
*         card resolved, not the folded SDMX codelist line), with the SDG
*         target right-aligned on the header's first line.  Related codes
*         are deduped and separated by a literal middle dot.
* Unreleased: the card's RDM half now comes from the single assembler
*         _unicef_indicator_card (called with nosdmx, since this program
*         already parsed the SDMX codelist) instead of two local
*         __unicef_rdm_lookup calls - one source of truth for describe,
*         info(), search and the card export.
* v2.0.0: MERGED info() CARD (locked roadmap layout).  One card: header
*         "CODE - Name" with right-aligned SDG target, Definition once (RDM
*         full text else registry description), Sector/Type/Source line,
*         ASCII flags glyph line (incl. countdown2030/unicef_custodian when
*         true), Dataflow line, tiered long-form sections (rationale,
*         concepts, computation method, limitations; first paragraph by
*         default, all with the new fullmetadata option), Disaggregations
*         compressed to one line (full breakdown under verbose),
*         Related capped at 4 blue info() links + "+K more" describe link,
*         Links line with browse links, URN under verbose only, closing
*         Fetch usage line.  SMCL {p # # #} wrapping everywhere.
* v1.10.0: Show SDMX codes for each disaggregation dimension
* v1.9.1: Fixed "(with totals)" display when using dataflow schema subroutine
* v1.9.0: Refactored to use __unicef_get_indicator_filters subroutine
*         Added API query URL display to show what query would be used
* v1.8.0: Read disaggregations from dataflow schema when not in indicator metadata
* v1.7.0: ENHANCED - Uses enriched indicators metadata with disaggregations
* v1.6.0: MAJOR PERF FIX - Direct file reading with early termination
*         - Searches for specific indicator, stops when found
*         - No longer loads entire 5000+ key YAML into memory
*         - ~100x faster for single indicator lookups
* v1.5.0: Added supported disaggregations display from dataflow schema
* v1.4.0: MAJOR REWRITE - Direct dataset query instead of yaml get calls
*******************************************************************************

program define _unicef_indicator_info, rclass
    version 14.0
    
    syntax , Indicator(string) [VERBOSE METApath(string) BRIEF FULLmetadata]
    
    quietly {
    
        *-----------------------------------------------------------------------
        * Locate metadata directory (YAML files in src/_/ alongside this ado)
        *-----------------------------------------------------------------------
        
        if ("`metapath'" == "") {
            * Find the helper program location (src/_/)
            capture findfile _unicef_indicator_info.ado
            if (_rc == 0) {
                local ado_path "`r(fn)'"
                * Extract directory containing this ado file
                local ado_dir = subinstr("`ado_path'", "\", "/", .)
                local ado_dir = subinstr("`ado_dir'", "_unicef_indicator_info.ado", "", .)
                local metapath "`ado_dir'"
            }
            
            * Fallback to PLUS directory _/
            if ("`metapath'" == "") | (!fileexists("`metapath'_unicefdata_indicators_metadata.yaml")) {
                local metapath "`c(sysdir_plus)'_/"
            }
        }
        
        * Use the full SDMX codelist catalog (796 indicator entries; the
        * RDM-enriched registry the card store searches carries 738)
        local yaml_file "`metapath'_unicefdata_indicators_metadata.yaml"
        
        *-----------------------------------------------------------------------
        * Check YAML file exists
        *-----------------------------------------------------------------------
        
        capture confirm file "`yaml_file'"
        if (_rc != 0) {
            noi di as err "Indicators metadata not found at: `yaml_file'"
            noi di as text "Run {stata unicefdata_sync} to download metadata."
            exit 601
        }
        
        if ("`verbose'" != "") {
            noi di as text "Reading indicators from: " as result "`yaml_file'"
        }
        
        *-----------------------------------------------------------------------
        * FAST: Direct file search for specific indicator (no full YAML parse)
        * Searches for "  INDICATOR_CODE:" section, extracts fields, stops early
        *-----------------------------------------------------------------------
        
        * STATA MACRO ASSIGNMENT BEST PRACTICE
        * - Use: local varname value              (direct assignment)
        * - NOT:  local varname = value           (expression evaluation - slower!)
        * - Use = ONLY for expressions: local x = `y' + 1
        * WHY? The = operator causes Stata to parse RHS as math/functions,
        * leading to unexpected string behavior and slower execution.
        * Keep simple assignments as direct syntax for clarity and speed.
        
        local indicator_upper = upper("`indicator'")
        local found 0
        local ind_name ""
        local ind_category ""
        local ind_parent ""
        local ind_dataflow ""
        local ind_desc ""
        local ind_urn ""
        local retired_dataflow ""
        
        * =====================================================================
        * CALL YAML PARSER: Extract indicator metadata from YAML file
        * =====================================================================
        * The __unicef_parse_indicator_yaml program encapsulates all the
        * complex parsing logic: file handling, state machine, field extraction,
        * and disaggregation collection. It returns 8 locals via r() macros.
        
        __unicef_parse_indicator_yaml, yamlfile("`yaml_file'") ///
            indicator("`indicator_upper'") `verbose'
        
        * Capture returned values
        local ind_name `r(ind_name)'
        local ind_category `r(ind_category)'
        local ind_parent `r(ind_parent)'
        local ind_dataflow `r(ind_dataflow)'
        local ind_desc `r(ind_desc)'
        local ind_urn `r(ind_urn)'
        * Set only when UNICEF has withdrawn this indicator's dataflow; the
        * Mata card reads it via st_local() to annotate the Dataflow row.
        local retired_dataflow `r(retired_dataflow)'
        local disagg_raw `r(disagg_raw)'
        local disagg_totals `r(disagg_totals)'
        local found `r(found)'

        * The indicator's OWN disaggregation list, before the dataflow-schema
        * fallback below widens it.  This is what the card must filter on -
        * Python/R read exactly this field and treat "empty" as "every
        * dimension of the dataflow", so handing the card the widened list
        * would make the three languages disagree.
        local disagg_meta "`disagg_raw'"
        
        *-----------------------------------------------------------------------
        * If no disaggregations in indicator metadata, use subroutine to get from dataflow schema
        *-----------------------------------------------------------------------
        
        local primary_df ""
        if ("`ind_dataflow'" != "") {
            * Extract primary dataflow (first one before comma)
            local comma_pos = strpos("`ind_dataflow'", ",")
            if (`comma_pos' > 0) {
                local primary_df = strtrim(substr("`ind_dataflow'", 1, `comma_pos' - 1))
            }
            else {
                local primary_df = strtrim("`ind_dataflow'")
            }
        }
        
        if ("`disagg_raw'" == "" & "`primary_df'" != "") {
            if ("`verbose'" != "") {
                noi di as text "Using __unicef_get_indicator_filters for dataflow: `primary_df'"
            }
            
            * Call subroutine to get filter-eligible dimensions from dataflow schema
            capture __unicef_get_indicator_filters, dataflow(`primary_df') `verbose'
            if (_rc == 0) {
                local disagg_raw `r(filter_eligible_dimensions)'
                local disagg_raw = strtrim("`disagg_raw'")
                
                * UNICEF standard: all filter-eligible dimensions support totals (_T)
                * Set disagg_totals to match disagg_raw since schema doesn't track this
                local disagg_totals "`disagg_raw'"
                
                if ("`verbose'" != "") {
                    noi di as text "Extracted filter-eligible dimensions: `disagg_raw'"
                }
            }
            else {
                if ("`verbose'" != "") {
                    noi di as text "Could not read dataflow schema for: `primary_df'"
                }
            }
        }
        
        *-----------------------------------------------------------------------
        * Build API query URL for display
        *-----------------------------------------------------------------------
        
        local api_query_url ""
        if ("`primary_df'" != "") {
            * Build SDMX REST query URL
            * Format: https://sdmx.data.unicef.org/ws/public/sdmxapi/rest/data/UNICEF,DATAFLOW,1.0/FILTER
            * Default filter: all countries (.), indicator, default disagg values (_T)
            local api_query_url "https://sdmx.data.unicef.org/ws/public/sdmxapi/rest/data/UNICEF,`primary_df',1.0/..`indicator_upper'._T"
            
            * Note: This is a simplified example query - actual filters depend on dataflow structure
            if ("`verbose'" != "") {
                noi di as text "Built API query URL: `api_query_url'"
            }
        }
        
        *-----------------------------------------------------------------------
        * Process disaggregations
        *-----------------------------------------------------------------------
        
        local supported_dims ""
        local has_sex 0
        local has_age 0
        local has_wealth 0
        local has_residence 0
        local has_maternal_edu 0
        
        if ("`verbose'" != "") {
            * one leading space, like every other card line: the verbose
            * diagnostics share the card's gutter rather than sitting at an
            * indent of their own (the QA gutter scan covers this branch)
            noi di as text "Extracting disaggregations from enriched metadata"
            noi di as text " Raw disaggregations: `disagg_raw'"
            noi di as text " With totals: `disagg_totals'"
        }
        
        * Parse the disaggregations and map to display names
        if ("`disagg_raw'" != "") {
            * Clean up array format if needed: [DIM1,DIM2] -> DIM1, DIM2 -> DIM1 DIM2
            local disagg_raw = subinstr("`disagg_raw'", "[", "", .)
            local disagg_raw = subinstr("`disagg_raw'", "]", "", .)
            local disagg_raw = subinstr("`disagg_raw'", ",", " ", .)
            local disagg_raw = strtrim("`disagg_raw'")
            
            * Do the same for disagg_with_totals
            local disagg_totals = subinstr("`disagg_totals'", "[", "", .)
            local disagg_totals = subinstr("`disagg_totals'", "]", "", .)
            local disagg_totals = subinstr("`disagg_totals'", ",", " ", .)
            local disagg_totals = strtrim("`disagg_totals'")
            
            foreach d of local disagg_raw {
                if ("`d'" == "SEX") {
                    local has_sex 1
                }
                else if ("`d'" == "AGE") {
                    local has_age 1
                }
                else if ("`d'" == "WEALTH_QUINTILE") {
                    local has_wealth 1
                }
                else if ("`d'" == "RESIDENCE") {
                    local has_residence 1
                }
                else if ("`d'" == "MATERNAL_EDU_LVL" | "`d'" == "MOTHER_EDUCATION") {
                    local has_maternal_edu 1
                }
            }
            local supported_dims = "`disagg_raw'"
        }
    } // end quietly
    
    *---------------------------------------------------------------------------
    * Display results (unless brief option specified)
    *---------------------------------------------------------------------------
    
    if ("`brief'" == "") {

        *-------------------------------------------------------------------
        * RDM enrichment for the merged card - sourced from the ONE card
        * assembler (internal/RDM_INTEGRATION_ROADMAP.md, "one indicator
        * card, many renderers"): no YAML lookup logic is duplicated here.
        * nosdmx skips the assembler's own codelist parse because this
        * program already parsed it above (name, dataflows, urn, disaggs).
        * Values are silently empty when the indicator carries no RDM record
        * or the enriched YAMLs are unavailable.
        *-------------------------------------------------------------------
        foreach _f in rdm_id name definition sector domain subdomain           ///
                      indicator_type custodian data_sources is_sdg is_sowc     ///
                      is_covid is_emergency is_countdown2030                   ///
                      is_unicef_custodian sdg_target related_indicators {
            local m_`_f' ""
        }
        foreach _f in definition rationale concepts computation_method limitations {
            local det_`_f' ""
        }
        * disaggs()/dimflow() hand the assembler what THIS program already
        * parsed, so the card can build its real dims[] without re-reading the
        * codelist YAML: the Disaggreg. line and the verbose breakdown are then
        * the card's {dimension, codes, names} contract - the same codes
        * Python and R print - instead of a hardcoded human-label map that
        * invented values (ED_ANAR_L2 used to advertise "EDUCATION_LEVEL (L0_2
        * L1 L2 L3)", four codes that do not exist for it).
        local n_dims 0
        local card_found 0
        local card_has_sdmx 0
        local card_message ""
        capture _unicef_indicator_card, indicator("`indicator_upper'")         ///
            metapath("`metapath'") nosdmx nodownload                           ///
            disaggs("`disagg_meta'") dimflow("`primary_df'")
        if (_rc == 0) {
            local card_found    = r(found)
            local card_has_sdmx = r(has_sdmx)
        }
        if (_rc == 0 & r(found) == 1) {
            * The CARD's resolved code, exactly as the store spells it.  The
            * local above is upper-cased for the codelist scan, but the registry
            * has mixed-case keys (TRGT_2030_PV_CHLD_AllPOP_NATPOVL), so the
            * header, the Fetch line, the links and r(indicator) would otherwise
            * print a code string Python and R never produce.
            mata: st_local("indicator_upper", st_global("r(code)"))
            mata: _unicef_rdm_r2locals("rdm_id name sector domain subdomain indicator_type custodian data_sources is_sdg is_sowc is_covid is_emergency is_countdown2030 is_unicef_custodian sdg_target related", "m_")
            mata: _unicef_rdm_r2locals("definition rationale concepts computation_method limitations", "det_")
            local m_related_indicators : copy local m_related
            local n_dims = r(n_dims)
            mata: st_local("card_dims", st_global("r(dims)"))
            forvalues _i = 1/`n_dims' {
                mata: st_local("d_`_i'",        st_global("r(dim`_i')"))
                mata: st_local("d_`_i'_codes",  st_global("r(dim`_i'_codes)"))
                mata: st_local("d_`_i'_names",  st_global("r(dim`_i'_names)"))
                mata: st_local("d_`_i'_ncodes", st_global("r(dim`_i'_ncodes)"))
            }

            * Forward the card's ENTIRE r() set - the RDM narrative fields,
            * classification flags, provenance, dims - so info() exposes the
            * same machine-readable surface describe already does. MUST be the
            * LAST statement of this branch: return add MOVES the saved
            * results into the pending return vector and leaves r() EMPTY, so
            * running it any earlier starves the harvest above (measured:
            * r(n_dims) came back missing and forvalues 1/. threw r(198)).
            * The explicit return local statements at the end of this program
            * overwrite their duplicates, keeping the documented keys stable.
            return add
        }

        *-------------------------------------------------------------------
        * THE THREE-WAY RESOLVABILITY CONTRACT (roadmap pass 3d, item 1).
        * info() must NEVER dead-end on a code the package itself renders as a
        * clickable related indicator.  It used to error 111 whenever the SDMX
        * codelist did not carry the code, which is exactly the SP_* case:
        * those indicators are unpublished in RDM, so they have reference
        * metadata but no SDMX row, and clicking their link gave r(111).
        *   in the codelist/registry, no RDM record -> the SDMX card + a note
        *   in RDM only (has_sdmx == 0)             -> the RDM card + a note
        *   in neither                              -> error 111, as before
        *-------------------------------------------------------------------
        local has_sdmx = (`found' == 1 | `card_has_sdmx' == 1)

        * The plain-words note the card prints.  Worded HERE, not taken from
        * the card's r(message): under nosdmx the card never reads the codelist,
        * so a code the codelist carries but the registry does not comes back
        * found=0 with a "not found" message that would be wrong on this card.
        if (!`has_sdmx') {
            local card_message "No SDMX data available for this indicator - reference metadata only. Its RDM record is unpublished, so the indicator carries no SDMX dataflow and cannot be fetched."
        }
        else if ("`m_rdm_id'" == "") {
            local card_message "No RDM reference metadata for this indicator. RDM coverage is about 75% of the registry; the SDMX codelist fields above are all that is available."
        }

        if (!`found' & !`card_found') {
            noi di ""
            noi di as text "{hline}"
            noi di as text "Indicator Information: " as result "`indicator_upper'"
            noi di as text "{hline}"
            noi di ""
            noi di as err "  Indicator '`indicator_upper'' not found in metadata."
            noi di as text "  Use {stata unicefdata, search(`indicator_upper')} to search for similar indicators."
            noi di as text "  Or try {stata unicefdata, flows} to browse available dataflows."
            noi di ""
            exit 111
        }

        *-------------------------------------------------------------------
        * Disaggregations compressed to one line of "DIM (codes)" items -
        * straight from the card's r(dims), never a guess table.
        *-------------------------------------------------------------------
        local disagg_items "`card_dims'"

        *-------------------------------------------------------------------
        * Render the merged card (one identity, one definition - the locked
        * info() card layout v2; SMCL {p2col}/{p # # #} wrapping throughout).
        * The renderer needs the live linesize for the two right-aligned
        * items (header SDG target, "full text:" link), and c() is read here
        * rather than in Mata so the rule and the arithmetic can never drift.
        *-------------------------------------------------------------------
        local _fullmeta = ("`fullmetadata'" != "")
        local _verbose  = ("`verbose'" != "")
        local _linesize = c(linesize)
        noi mata: _unicef_info_card()

        *-------------------------------------------------------------------
        * Verbose only: the per-dimension breakdown (compressed to the one-line
        * Disaggreg. entry by default).  It is the CARD's dims[] - real
        * codelist values and their labels - and it sits on the SAME col-15
        * gutter as every other row of the card: the label is the dimension id
        * in column 2, its codes in column 15, and the labels (when they differ
        * from the codes) wrap under them.  Before this it used _col(4)/_col(6)
        * and a hardcoded value map, so the verbose tail was both off the
        * gutter and factually wrong.
        *-------------------------------------------------------------------
        if ("`verbose'" != "") {
            noi di ""
            noi di as text " {bf:Disaggregation details}"
            if (`n_dims' > 0) {
                forvalues _i = 1/`n_dims' {
                    local _dtot ""
                    if (strpos(" `disagg_totals' ", " `d_`_i'' ") > 0) local _dtot " (with totals)"
                    noi mata: _unicef_info_dimrow(st_local("d_`_i'"), st_local("d_`_i'_codes"), st_local("d_`_i'_ncodes"), st_local("_dtot"))
                    noi mata: _unicef_info_dimnames(st_local("d_`_i'_codes"), st_local("d_`_i'_names"))
                }
            }
            else {
                noi di as text "{p 14 14 2}(no disaggregation metadata for this indicator){p_end}"
            }
        }

        * Closing Fetch usage line.  The bare {hline} spans linesize like every
        * other rule on the card, and {p2colreset} here (the LAST line the card
        * prints on every path) restores the two-column setting the facts block
        * changed - the card never leaves it set for the next command.
        *
        * THE ONE-CLICK COMMAND FETCHES EVERY COUNTRY (roadmap, "Bug - clickable
        * Fetch/search links suggest a 2-country subset"): omitting countries()
        * is what the engine documents as "all countries", so the suggested
        * command must never hardcode a subset - a user who clicks this used to
        * get AFG and BGD instead of the database.  The country-filtered form
        * survives only as a labelled EXAMPLE in unicefdata.sthlp.
        *
        * WRAPPED like every other card row: this was the ONE card line printed
        * as a plain di, so at a narrow linesize (or with a long code) Stata
        * broke it with its own "> " continuation marker instead of wrapping on
        * the card.  {p 1 14 2} keeps "Fetch:" in column 2 and puts every
        * continuation on the card's single gutter at column 15, the same edge
        * the facts values and the narrative bodies use.  A LITERAL space (never
        * a {space N}) precedes the {stata} directive: {space N}{stata ...}
        * makes the link print as raw text (roadmap gotcha 2b).
        local _fetchcmd "unicefdata, indicator(`indicator_upper') clear"
        noi di as text "{hline}"
        if (`has_sdmx') {
            noi di as text `"{p 1 14 2}Fetch: {stata "`_fetchcmd'":`_fetchcmd'}{p_end}"'
        }
        else {
            * Reference-only: there is no dataflow to fetch from, so a Fetch
            * link would hand the reader a query that can only come back empty.
            local _descmd "unicefdata describe, indicator(`indicator_upper')"
            noi di as text `"{p 1 14 2}Reference only: {stata "`_descmd'":`_descmd'}{p_end}"'
        }
        noi di as text "{p2colreset}{hline}"
    }
    else {
        * Brief mode - just check if found (for error handling in caller)
        if (!`found') {
            exit 111
        }
    }
    
    *---------------------------------------------------------------------------
    * Return values
    *---------------------------------------------------------------------------
    
    * Extract primary (first) dataflow for API calls
    * Dataflow is comma-separated: "EDUCATION, GLOBAL_DATAFLOW"
    * Extract just the first one before the comma
    local comma_pos = strpos("`ind_dataflow'", ",")
    if (`comma_pos' > 0) {
        local primary_dataflow = strtrim(substr("`ind_dataflow'", 1, `comma_pos' - 1))
    }
    else {
        local primary_dataflow = "`ind_dataflow'"
    }
    
    * r(name) is the CARD's resolved name - the registry copy, a single
    * physical YAML line - not the SDMX codelist line the local parser read.
    * That line is folded across two physical lines for long names and the
    * line-oriented reader keeps only the first, so r(name) used to come back
    * TRUNCATED ("... attended") while the card printed the whole thing.  The
    * codelist copy stays the fallback (brief mode never builds a card).
    local name_out : copy local m_name
    local _len : length local name_out
    if (`_len' == 0) local name_out : copy local ind_name

    return local indicator "`indicator_upper'"
    return local name : copy local name_out
    return local category "`ind_category'"
    return local dataflow "`ind_dataflow'"
    return local primary_dataflow "`primary_dataflow'"
    return local description "`ind_desc'"
    return local urn "`ind_urn'"
    return local api_query_url "`api_query_url'"
    return local has_sex "`has_sex'"
    return local has_age "`has_age'"
    return local has_wealth "`has_wealth'"
    return local has_residence "`has_residence'"
    return local has_maternal_edu "`has_maternal_edu'"
    return local supported_dims "`supported_dims'"
    
end


*******************************************************************************
* Mata: quote-safe merged info() card renderer (locked roadmap layout).
* Mata functions in an ado-file are PRIVATE to the ado-file, so this file
* embeds its own copies (see the note in __unicef_rdm_lookup.ado; keep the
* implementations in sync with _unicef_rdm_describe.ado / unicefdata.ado).
*******************************************************************************

capture mata: mata drop _unicef_rdm_tax()
capture mata: mata drop _unicef_rdm_r2locals()
capture mata: mata drop _unicef_rdm_paras()
capture mata: mata drop _unicef_rdm_relcodes()
capture mata: mata drop _unicef_info_pad()
capture mata: mata drop _unicef_info_pipelist()
capture mata: mata drop _unicef_info_urnrow()
capture mata: mata drop _unicef_info_1l()
capture mata: mata drop _unicef_info_annotcol()
capture mata: mata drop _unicef_info_dimrow()
capture mata: mata drop _unicef_info_dimnames()
capture mata: mata drop _unicef_info_facts()
capture mata: mata drop _unicef_info_header()
capture mata: mata drop _unicef_info_field()
capture mata: mata drop _unicef_info_section()
capture mata: mata drop _unicef_info_card()

mata:

// Join sector > domain > subdomain, skipping empties and sector==domain
string scalar _unicef_rdm_tax(string scalar s, string scalar d, string scalar sub)
{
    string scalar t

    t = s
    if (d != "" & d != s) t = (t != "" ? t + " > " + d : d)
    if (sub != "")        t = (t != "" ? t + " > " + sub : sub)
    return(t)
}

// Copy r(<name>) return macros into caller locals <prefix><name> without any
// macro interpolation (quote-safe capture).  The source is the flat r() card
// returned by _unicef_indicator_card (the RDM YAML parser's r(f_<name>) form
// is read inside the card assembler, not here).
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

// Tokenize a related_indicators value ("CODE1; CODE2; ...") into codes,
// DEDUPED order-preservingly.  The shipped registry is deduped at sync time
// (rdm_client.normalize_rdm), but an older metadata vintage still carries
// RDM's repeats - the card must never print a code twice or overstate the
// count, whichever store it is reading.
string rowvector _unicef_rdm_relcodes(string scalar rel)
{
    string rowvector all, out
    real scalar      i

    all = tokens(subinstr(rel, ";", " "))
    out = J(1, 0, "")
    for (i = 1; i <= cols(all); i++) {
        if (cols(out) == 0)                 out = all[i]
        else if (!anyof(out, all[i]))       out = out, all[i]
    }
    return(out)
}

// N literal spaces (plain text: only safe OUTSIDE SMCL paragraph mode,
// which collapses runs of spaces - the card uses it for the two
// right-aligned plain-di items only)
string scalar _unicef_info_pad(real scalar n)
{
    if (n < 1) return("")
    return(sprintf("%" + strofreal(n) + "s", " "))
}

// Split a "a|b|c" scalar into its items, EMPTIES PRESERVED so two lists split
// this way stay positionally aligned.  Codes and labels both travel this way:
// a label may contain a semicolon and a code may contain spaces, so neither
// list can be split on whitespace.
string rowvector _unicef_info_pipelist(string scalar s)
{
    string rowvector out
    string scalar    rest
    real scalar      p

    out  = J(1, 0, "")
    rest = s
    while (1) {
        p = strpos(rest, "|")
        if (p > 0) {
            out  = (out, strtrim(substr(rest, 1, p - 1)))
            rest = substr(rest, p + 1, .)
        }
        else {
            out = (out, strtrim(rest))
            break
        }
    }
    return(out)
}

// Flatten a paragraph to one physical line ({p}/{p2col} do the wrapping)
string scalar _unicef_info_1l(string scalar s)
{
    return(subinstr(s, char(10), " "))
}

// 1-based column where a narrative section's "(paragraph 1 of N)" starts.
// Locked by the layout-v2 sample in internal/RDM_INTEGRATION_ROADMAP.md and by
// the example in unicefdata.sthlp; Python's _ANNOT_COL and R's CARD_ANNOT_COL
// carry the same column 0-based (31).
real scalar _unicef_info_annotcol() return(32)

// One verbose row per dimension, on the card's gutter: the dimension id is the
// {p2col} label (column 2) and its codes the value (column 15).  A dimension
// the store reports above the code cap prints its true size instead of a
// silent partial list.
void _unicef_info_dimrow(string scalar dim, string scalar codes,
                         string scalar ncodes, string scalar totals)
{
    string scalar val

    if (strtrim(dim) == "") return
    // r(dim<i>_codes) is "|"-joined (a code may contain spaces); the DISPLAY
    // form is the space-joined list Python and R print
    val = strtrim(subinstr(codes, "|", " "))
    if (val == "") {
        val = (strtrim(ncodes) != "" & strtrim(ncodes) != "0"
               ? "(" + strtrim(ncodes) + " values - too many to list)"
               : "(no codelist values in the shipped metadata)")
    }
    printf("{p2colset 2 15 15 2}{p2col:{txt}%s}{res}%s{txt}%s{p_end}\n",
           dim, val, totals)
}

// The verbose URN row.  A URN is a SINGLE unbreakable ~84-character token
// ("urn:sdmx:org.sdmx.infomodel.codelist.Code=UNICEF:CL_UNICEF_INDICATOR(1.0)
//  .CME_MRY0T4"), and SMCL can only break on spaces, so no paragraph construct
// can lay it out: as a {p2col} value at linesize 79 it did not fit the second
// column, so SMCL pushed it to its own line at a deeper indent and Stata then
// re-broke THAT with its own "> " marker - two lines off the card's one gutter.
//
// So this row is written OUTSIDE paragraph mode, as plain di output with the
// columns computed here: the label in column 2, the value in column 15, and the
// URN chopped into pieces that each end at or before linesize.  Continuations
// carry no label, so the left edge is the card's gutter on every line, at ANY
// linesize.  Literal blanks (never {space N}) do the padding, since paragraph
// mode - the thing that collapses runs of spaces - is not involved.
void _unicef_info_urnrow(string scalar urn0, real scalar ls)
{
    string scalar urn, piece, gut
    real scalar   w, n, pos, first

    urn = strtrim(urn0)
    if (urn == "") return

    // value occupies columns 15..ls; keep one column spare so a piece that
    // exactly fills the line cannot trip the terminal's own wrap
    w = ls - 15
    if (w < 20) w = 20
    gut   = _unicef_info_pad(14)
    n     = ustrlen(urn)
    pos   = 1
    first = 1
    while (pos <= n) {
        piece = usubstr(urn, pos, w)
        if (first) {
            printf("{txt} URN%s{res}%s\n", _unicef_info_pad(10), piece)
            first = 0
        }
        else {
            printf("{res}%s%s\n", gut, piece)
        }
        pos = pos + w
    }
}

// The human labels under a verbose dimension row, on the same gutter, printed
// only when at least one label differs from its code (the card's own rule for
// emitting names[]).  "code = label" pairs, middle-dot separated.
void _unicef_info_dimnames(string scalar codes, string scalar names)
{
    string rowvector cd, nm
    string scalar    out, mdot
    real scalar      i

    if (strtrim(names) == "") return
    // BOTH lists are "|"-joined: labels may carry semicolons and codes may
    // carry spaces, so neither can be split on whitespace without losing the
    // positional alignment the pairing below depends on
    cd = _unicef_info_pipelist(codes)
    nm = _unicef_info_pipelist(names)
    if (cols(nm) != cols(cd) | cols(cd) == 0) return

    mdot = uchar(183)
    out  = ""
    for (i = 1; i <= cols(cd); i++) {
        if (nm[i] == "" | nm[i] == cd[i]) continue
        out = out + (out != "" ? " " + mdot + " " : "") + cd[i] + " = " + nm[i]
    }
    if (out == "") return
    printf("{p 14 14 2}{txt}%s{p_end}\n", out)
}

// ---------------------------------------------------------------------------
// THE ONE GUTTER (layout v2).  Measured in Stata 17, NOT assumed:
//   {p2colset 2 15 15 2} + {p2col:{txt}Label}value{p_end}
//        -> label at column 2, value AND its wraps at column 15
//   {p 14 14 2}text{p_end}
//        -> text and its wraps at column 15   (an SMCL {p} indent of N
//           starts in column N+1, while {p2colset}'s second/third arguments
//           ARE the column - hence 14 here and 15 there for the same edge;
//           {p 15 15 2} lands one column to the RIGHT of the facts values)
// Everything on the card therefore shares one left edge at column 15.
// ---------------------------------------------------------------------------

// The facts block: one {p2col} row per (label, value) pair, {p2colset}
// emitted once as a prefix on the first row (a {p2colset} on a line of its
// own prints an empty line).  Extra paragraphs of a value continue at the
// same column-15 edge.  Rows with an empty value are skipped.
void _unicef_info_facts(string colvector labs, string colvector vals)
{
    string colvector paras
    string scalar    pre
    real scalar      i, j

    pre = "{p2colset 2 15 15 2}"
    for (i = 1; i <= rows(labs); i++) {
        if (strtrim(vals[i]) == "") continue
        paras = _unicef_rdm_paras(vals[i])
        if (rows(paras) == 0) continue
        printf("%s{p2col:{txt}%s}{res}%s{p_end}\n",
               pre, labs[i], _unicef_info_1l(paras[1]))
        pre = ""
        for (j = 2; j <= rows(paras); j++) {
            printf("{p 14 14 2}{res}%s{p_end}\n", _unicef_info_1l(paras[j]))
        }
    }
}

// Header row: " CODE <em dash> Name" with "SDG <target>" right-aligned so it
// ENDS in column linesize.  The right-aligned item forces exactly one break
// point on a long name (paragraph mode cannot right-align, and {col} is
// ignored inside {p}), so the name is split at the last word boundary that
// still fits and the REMAINDER is handed to {p 14 14 2}, which wraps it for
// free at the column-15 gutter.  Nothing is ever truncated.
void _unicef_info_header(string scalar code, string scalar name,
                         string scalar sdgtxt, real scalar ls)
{
    string scalar emd, prefix, head, tail, line1
    real scalar   sdgw, avail, cut, i

    emd    = uchar(8212)
    prefix = " " + code + (name != "" ? " " + emd + " " : "")
    sdgw   = ustrlen(sdgtxt)

    // No SDG target, or no room for one: the whole header just wraps
    avail = ls - sdgw - 2 - ustrlen(prefix)
    if (sdgtxt == "" | avail < 8) {
        if (sdgtxt != "") name = name + " (" + sdgtxt + ")"
        printf("{p 1 14 2}{txt}%s%s{p_end}\n", prefix, name)
        return
    }

    // Whole header fits beside the right-aligned target
    if (ustrlen(prefix) + ustrlen(name) + 2 <= ls - sdgw) {
        line1 = prefix + name
        printf("{txt}%s%s{res}%s\n", line1,
               _unicef_info_pad(ls - ustrlen(line1) - sdgw), sdgtxt)
        return
    }

    // Long name: break at the last space that fits, wrap the rest at col 15
    cut = 0
    for (i = 1; i <= avail + 1; i++) {
        if (usubstr(name, i, 1) == " ") cut = i
    }
    if (cut == 0) cut = avail + 1          // one unbreakable token
    head  = strtrim(usubstr(name, 1, cut - 1))
    tail  = strtrim(usubstr(name, cut, ustrlen(name) - cut + 1))
    line1 = prefix + head
    printf("{txt}%s%s{res}%s\n", line1,
           _unicef_info_pad(ls - ustrlen(line1) - sdgw), sdgtxt)
    if (tail != "") printf("{p 14 14 2}{txt}%s{p_end}\n", tail)
}

// Long-form card section (display tiering): bold label on its own line with
// "(paragraph 1 of N)" at a FIXED column when tiering actually hides
// something, body at the column-15 gutter.  fullmeta = 1 prints every
// paragraph and no annotation (the "full text" affordance lives once in the
// section header).
//
// The annotation column is fixed (1-based 32 = _unicef_info_annotcol()), not
// flush right: successive annotations then line up under each other, which is
// what the locked layout-v2 sample and the shipped help example show, and it
// is the same rule Python (_ANNOT_COL) and R (CARD_ANNOT_COL) apply.  It falls
// back to two spaces after the label when the label is long or the line is
// narrow, so the annotation can never push past linesize.
void _unicef_info_section(string scalar label, string scalar s,
                          real scalar fullmeta, real scalar ls)
{
    string colvector paras
    string scalar    ann
    real scalar      n, i, nshow, pad

    if (strtrim(s) == "") return
    paras = _unicef_rdm_paras(s)
    n = rows(paras)
    if (n == 0) return

    nshow = (fullmeta ? n : 1)
    ann   = (fullmeta == 0 & n > 1
             ? "(paragraph 1 of " + strofreal(n) + ")" : "")
    if (ann == "") {
        printf("{txt} {bf:%s}\n", label)
    }
    else {
        // the label occupies columns 2..(1 + len); the annotation must START
        // in column _unicef_info_annotcol(), so pad = col - 2 - len
        pad = _unicef_info_annotcol() - 2 - ustrlen(label)
        if (pad < 2)                                     pad = 2
        if (1 + ustrlen(label) + pad + ustrlen(ann) > ls) pad = 2
        printf("{txt} {bf:%s}%s%s\n", label, _unicef_info_pad(pad), ann)
    }
    for (i = 1; i <= nshow; i++) {
        printf("{p 14 14 2}{res}%s{p_end}\n", _unicef_info_1l(paras[i]))
        if (i < nshow) printf("\n")
    }
}

// ---------------------------------------------------------------------------
// The merged info() card (locked layout: one identity, one definition, RDM
// merged into the card - never appended as a second section).  Reads the
// caller's locals via st_local() only - quote-safe throughout:
//   indicator_upper, ind_name, ind_dataflow, ind_desc, ind_urn,
//   api_query_url, disagg_items ("DIM (codes)|DIM (codes)|..."),
//   m_* short RDM fields, det_* long-form fields, _fullmeta, _verbose
// ---------------------------------------------------------------------------
// ---------------------------------------------------------------------------
// One cell of the Flags row.  A TRUE flag is a link into the search that
// lists that category; a false-or-absent one stays plain text.
//
// ONLY A TRUE FLAG IS LINKED.  The store leaves most flags unset - is_sdg is
// absent on 513 of 738 indicators - and the card renders absent and false
// alike as "-".  Linking a "-" would offer navigation into a set the
// indicator is not in, and an unclickable-looking control that answers a
// question the data never asked is worse than plain text.
//
// The caller separates cells with the LITERAL middle dot, not {space 3}:
// {space N} immediately before {stata ...} prints the link as raw text (see
// _unicef_info_card).  " . " is the same three columns, so the card's line
// budget - regression-tested at linesize 79, 110 and 160 - is unchanged.
// ---------------------------------------------------------------------------
string scalar _unicef_flag_cell(string scalar label, string scalar name,
                                real scalar istrue, string scalar q)
{
    if (!istrue) return(label + " -")
    return("{stata " + q + "unicefdata search, flags(" + name + ")" + q +
           ":" + label + " x}")
}

void _unicef_info_card()
{
    string scalar    code, name, sdgtxt, def, tax, secline, ityp, srcv
    string scalar    flagline, q, mdot, rel, s, urn, api, items, ftxt
    string colvector labs, vals
    string rowvector codes
    real scalar      fullmeta, verb, ls, n, i, k, nshow, pad, hasdet

    q    = char(34)
    mdot = uchar(183)       // middle dot - a LITERAL character, so it is safe
                            // as a link separator (a {space N} directive
                            // immediately before {stata ...} inside {p2col}
                            // makes that link print as raw text)

    code     = st_local("indicator_upper")
    fullmeta = (st_local("_fullmeta") == "1")
    verb     = (st_local("_verbose")  == "1")
    ls       = strtoreal(st_local("_linesize"))
    if (ls == . | ls < 40) ls = 80

    // Identity name: the registry copy the card resolved, which is a single
    // physical YAML line.  The SDMX codelist store folds long names across
    // two physical lines and the line-oriented reader keeps only the first,
    // which is what truncated MNCH_ANC4 at "... attended".
    name = st_local("m_name")
    if (strtrim(name) == "") name = st_local("ind_name")

    // ---- header ---------------------------------------------------------
    printf("\n{txt}{hline}\n")
    sdgtxt = ""
    if (st_local("m_sdg_target") != "") sdgtxt = "SDG " + st_local("m_sdg_target")
    _unicef_info_header(code, name, sdgtxt, ls)
    printf("{txt}{hline}\n")

    // ---- facts block (COMPLETE before any narrative) --------------------
    labs = J(0, 1, "")
    vals = J(0, 1, "")

    // Definition once: RDM full text when available (details file first,
    // then the main-file copy), else the registry description
    def = st_local("det_definition")
    if (def == "") def = st_local("m_definition")
    if (def == "") {
        def = st_local("ind_desc")
        if (def == ".") def = ""
    }
    labs = labs \ "Definition"
    vals = vals \ def

    // Sector - Type - Source
    tax = _unicef_rdm_tax(st_local("m_sector"), st_local("m_domain"),
                          st_local("m_subdomain"))
    ityp = st_local("m_indicator_type")
    srcv = st_local("m_custodian")
    if (srcv == "") srcv = st_local("m_data_sources")
    secline = tax
    if (ityp != "") secline = secline + (secline != "" ? " " + mdot + " " : "") + "Type: " + ityp
    if (srcv != "") secline = secline + (secline != "" ? " " + mdot + " " : "") + "Source: " + srcv
    labs = labs \ "Sector"
    vals = vals \ secline

    // Flags glyph line (ASCII x / - so batch logs render cleanly);
    // countdown2030 / unicef_custodian appear when true.  {space 3} beside
    // PLAIN text is safe (and necessary - paragraph mode collapses runs of
    // spaces); it is only the {space N}{stata ...} adjacency that breaks.
    dfl = ""
    flagline = ""
    if (st_local("m_rdm_id") != "") {
        flagline =
            _unicef_flag_cell("SDG",       "sdg",
                              st_local("m_is_sdg")       == "true", q) + " " + mdot + " " +
            _unicef_flag_cell("SOWC",      "sowc",
                              st_local("m_is_sowc")      == "true", q) + " " + mdot + " " +
            _unicef_flag_cell("COVID",     "covid",
                              st_local("m_is_covid")     == "true", q) + " " + mdot + " " +
            _unicef_flag_cell("Emergency", "emergency",
                              st_local("m_is_emergency") == "true", q)
        if (st_local("m_is_countdown2030")    == "true")
            flagline = flagline + " " + mdot + " " +
                _unicef_flag_cell("Countdown2030", "countdown2030", 1, q)
        if (st_local("m_is_unicef_custodian") == "true")
            flagline = flagline + " " + mdot + " " +
                _unicef_flag_cell("Custodian", "unicef_custodian", 1, q)
    }
    labs = labs \ "Flags"
    vals = vals \ flagline

    // A retired dataflow is annotated in place rather than given its own row:
    // the card's line budget is regression-tested at linesize 79, 110 and 160,
    // and an extra label would shift that layout. Without this the card named a
    // withdrawn dataflow and offered a Fetch link beside it, so the only way to
    // discover the data was gone was to run the query and read the 404.
    dfl = st_local("ind_dataflow")
    if (st_local("retired_dataflow") != "") {
        // A retired indicator carries no dataflows list (decision #A1: tier-2
        // indicators stay dataflows-less, because listing one claims a
        // resolution that 404s). retired_dataflow is where the historical
        // association lives, so name it from there when the list is empty -
        // otherwise the row would read " (retired)" with nothing retired.
        if (dfl == "") dfl = st_local("retired_dataflow")
        dfl = dfl + " (retired - no longer published)"
    }
    labs = labs \ "Dataflow"
    vals = vals \ dfl

    // Disaggregations: one wrapped "DIM (codes)" line
    items = st_local("disagg_items")
    labs  = labs \ "Disaggreg."
    vals  = vals \ (items != "" ? subinstr(items, "|", " " + mdot + " ") : "")

    // Related (N): first 4 codes as blue info() links + "+K more" describe
    // link.  N and the list are the DEDUPED codes (see _unicef_rdm_relcodes).
    rel = st_local("m_related_indicators")
    s   = ""
    n   = 0
    if (rel != "") {
        codes = _unicef_rdm_relcodes(rel)
        n     = cols(codes)
        nshow = min((n, 4))
        for (i = 1; i <= nshow; i++) {
            s = s + (i > 1 ? " " + mdot + " " : "") +
                "{stata " + q + "unicefdata, info(" + codes[i] + ")" + q + ":" + codes[i] + "}"
        }
        k = n - nshow
        if (k > 0) {
            s = s + " " + mdot + " {stata " + q + "unicefdata describe, indicator(" + code + ")" + q +
                ":+" + strofreal(k) + " more}"
        }
    }
    labs = labs \ ("Related" + (n > 0 ? " (" + strofreal(n) + ")" : ""))
    vals = vals \ s

    // Links: describe - RDM record (browse) - API query (browse).  The API
    // query is a link, never a printed URL (it wrapped mid-token).
    s = "{stata " + q + "unicefdata describe, indicator(" + code + ")" + q +
        ":methodology & limitations}"
    if (st_local("m_rdm_id") != "") {
        s = s + " {txt}" + mdot + " {res}{browse " + q +
            "https://rdmapi.unicef.org/api/indicators/" + code + q + ":RDM record}"
    }
    api = st_local("api_query_url")
    if (api != "") {
        s = s + " {txt}" + mdot + " {res}{browse " + q + api + q + ":API query}"
    }
    labs = labs \ "Links"
    vals = vals \ s

    // Note: the card NEVER dead-ends and never lies about what it is showing.
    // When one of the two upstream halves is missing (no RDM record, or no
    // SDMX data at all) the card SAYS SO, on the card, in plain words
    // (roadmap pass 3d, item 1).
    labs = labs \ "Note"
    vals = vals \ st_local("card_message")

    _unicef_info_facts(labs, vals)

    // URN: verbose only (demoted - it caused the worst mid-word wraps), and
    // printed by its own renderer rather than as a facts row.  A URN is ONE
    // ~84-character token with no space in it, so {p2col} cannot wrap it: at
    // linesize 79 it ran 20 columns past the rule and the terminal broke it
    // wherever it liked, off the card's gutter.  _unicef_info_urnrow() splits
    // it itself, at the width the gutter leaves, so every continuation lands on
    // column 15 like every other value on the card.
    urn = ""
    if (verb) {
        urn = st_local("ind_urn")
        if (urn == ".") urn = ""
    }
    _unicef_info_urnrow(urn, ls)

    // ---- Indicator details ----------------------------------------------
    // A clean tail after the facts block.  661 of the 738 registry indicators
    // long-form record at all: for those the card simply ends after the facts
    // (the closing Fetch rule), with no empty section header.
    hasdet = (strtrim(st_local("det_rationale"))          != "" |
              strtrim(st_local("det_concepts"))           != "" |
              strtrim(st_local("det_computation_method")) != "" |
              strtrim(st_local("det_limitations"))        != "")
    if (hasdet) {
        printf("{p2colreset}{txt}{hline}\n")
        ftxt = "full text: fullmetadata"
        pad  = ls - 1 - ustrlen("Indicator details") - ustrlen(ftxt)
        if (fullmeta | pad < 2) {
            printf("{txt} {bf:Indicator details}\n")
        }
        else {
            printf("{txt} {bf:Indicator details}%s{txt}full text: " +
                   "{stata %sunicefdata, info(%s) fullmetadata%s:fullmetadata}\n",
                   _unicef_info_pad(pad), q, code, q)
        }
        printf("{txt}{hline}\n")
        _unicef_info_section("Why it matters",     st_local("det_rationale"),          fullmeta, ls)
        _unicef_info_section("Concepts",           st_local("det_concepts"),           fullmeta, ls)
        _unicef_info_section("Computation method", st_local("det_computation_method"), fullmeta, ls)
        _unicef_info_section("Limitations",        st_local("det_limitations"),        fullmeta, ls)
    }
}

end
*! v 1.7.0   17Jan2026               by Joao Pedro Azevedo (UNICEF)
* v1.7.0: ENHANCED - Uses enriched indicators metadata with disaggregations
*         - Disaggregations now read directly from indicator metadata
*         - Shows which disaggregations support totals (_T suffix)
*         - No longer depends on dataflow schema files
*         - More reliable and faster disaggregation lookup
* v1.6.0: MAJOR PERF FIX - Direct file reading with early termination
*         - Searches for specific indicator, stops when found
*         - No longer loads entire 5000+ key YAML into memory
*         - ~100x faster for single indicator lookups
* v1.5.0: Added supported disaggregations display from dataflow schema
* v1.4.0: MAJOR REWRITE - Direct dataset query instead of yaml get calls
*******************************************************************************
