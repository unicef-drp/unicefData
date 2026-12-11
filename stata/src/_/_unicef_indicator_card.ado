*******************************************************************************
* _unicef_indicator_card.ado
*! v 1.0.0  17Aug2026               by Joao Pedro Azevedo (UNICEF)
*
* THE indicator card for Stata - one accessor, many renderers
* (internal/RDM_INTEGRATION_ROADMAP.md, "Architecture: one indicator card,
*  many renderers"; Python reference: python/unicefdata/indicator_card.py
*  get_indicator_card(); R: unicefCard()).
*
* Assembles, OFFLINE, everything the package knows about one indicator from
* the shipped metadata YAMLs and returns it as a flat set of r() macros that
* map one-to-one onto the Python/R card keys:
*
*   _unicefdata_indicators.yaml           short RDM enrichment + registry
*   _unicefdata_indicator_details.yaml    long-form texts (paragraphs)
*   _unicefdata_indicators_metadata.yaml  SDMX codelist (urn, dataflows, dims)
*
*   card key (Python)            r() macro
*   ---------------------------  --------------------------------------------
*   code / found / message       r(code) r(found) r(message)
*   identity.*                   r(name) r(category) r(dataflows)
*                                r(has_rdm) r(has_details) r(has_sdmx)
*   reference.*                  r(definition) r(numerator) r(denominator)
*                                r(additional_details) r(aggregation_method)
*                                r(aggregation_population)
*   long_form.*                  r(rationale) r(concepts)
*                                r(computation_method) r(limitations)
*                                r(sdg_progress_methodology)
*   taxonomy.*                   r(sector) r(domain) r(subdomain)
*                                r(indicator_type) r(custodian)
*                                r(co_custodians) r(data_sources) r(tags)
*   classification.*             r(sdg_target) r(sp_indicator) r(is_sdg)
*                                r(is_sowc) r(is_covid) r(is_emergency)
*                                r(is_countdown2030) r(is_unicef_custodian)
*   related[]                    r(related) r(related_names) r(n_related)
*   dims[]                       r(dims) [r(dims_all) keeps routing dims]
*                                r(n_dims) r(dim<i>) r(dim<i>_codes)
*                                r(dim<i>_names)
*   links.*                      r(urn) r(api_query) r(rdm_record)
*   provenance.*                 r(rdm_id) r(rdm_published)
*                                r(metadata_vintage) r(retrieved) r(source)
*                                r(citation)
*
* CONVENTIONS
*   - Omit-if-empty: a field absent from the store comes back as an empty
*     macro; r(code) and r(found) are always set.  An unknown code returns
*     r(found)=0 plus r(message) and exits 0 - the assembler never errors.
*   - Lookup strips whitespace and folds case, but r(code) is the code
*     EXACTLY as the store spells it (the registry has mixed-case keys, e.g.
*     TRGT_2030_PV_CHLD_AllPOP_NATPOVL): Python's _resolve_code and R's
*     .card_resolve_code return the same spelling, so the three languages
*     agree on the code they hand back.
*   - Long-form values carry REAL newlines; paragraph = char(10)char(10).
*   - r(related) is a space-separated code list; r(related_names) is the
*     "; "-joined name list, positionally aligned with it (empty entry where
*     the name is not in the local stores).
*   - dims[] carry the CONTRACT {dimension, codes, names}: the real codelist
*     values for the indicator's dataflow, read from the same two shipped
*     stores Python and R read (_unicefdata_dataflow_metadata.yaml dimension
*     values, _unicefdata_codelists.yaml labels), never a hardcoded human
*     phrase.  ONE source, ONE filtering rule, ONE order in all three
*     languages (roadmap pass 3b, "dims parity"):
*       source     _unicefdata_dataflow_metadata.yaml, for the dataflow a
*                  KNOWN_CORRECT_DATAFLOWS override names, else the primary
*       filtering  routing dims dropped from r(dims); restricted to the
*                  dimensions the INDICATOR records, when it records any
*                  (an indicator with none gets every dimension of the
*                  dataflow - the Python/R rule)
*       order      dimension ids SORTED, so no store's own layout can make
*                  one language disagree with another
*     r(dims) / r(dims_all) are "|"-separated "DIM (c1 c2 ...)" items;
*     r(dims) drops the routing dimensions REF_AREA / INDICATOR /
*     TIME_PERIOD (Python parity) and r(dims_all) keeps them as bare ids.
*     The machine-readable form is r(n_dims) plus r(dim<i>), r(dim<i>_codes)
*     ("|"-joined - a codelist code may contain SPACES, e.g. HIV_AIDS
*     DATA_SOURCE "AIDS Indicator Survey 2003-04", so a space-joined scalar
*     could not be split back into the codes it was built from and the export
*     shredded one code into five; only the human "DIM (c1 c2 ...)" display
*     string is space-joined, and identically so in the three languages),
*     r(dim<i>_ncodes) (the TRUE number of codes the store
*     carries) and r(dim<i>_names) ("|"-joined, set only when at least one
*     label differs from its code - the export omits names then, exactly like
*     Python/R).  A dimension carrying more than _unicef_card_maxcodes() codes
*     is a data universe rather than a disaggregation codelist
*     (MNCH.DATA_SOURCE has 2,878); r(dim<i>_codes) is left EMPTY for those -
*     never a silent partial list - while r(dim<i>_ncodes) still reports the
*     count.  Python (CARD_MAX_CODES) and R apply the same cap.
*   - Quote-safety: raw YAML text NEVER reaches a macro expression.  Values
*     travel through Mata st_local()/st_global() and the ": copy local"
*     idiom, so embedded quotes, apostrophe-parenthesis openings and values
*     ending in a double quote cannot break parsing.
*
* Options
*   indicator(code)  the indicator to assemble (required)
*   metapath(path)   alternative metadata directory (mainly for testing)
*   nosdmx           skip the SDMX codelist parse (callers that already hold
*                    urn/dataflows/disaggregations - e.g. the info() card -
*                    pass this so the metadata YAML is read once, not twice)
*   disaggs(list)    the indicator's own disaggregation list, when the caller
*                    already parsed it (used with nosdmx); "" means "the
*                    indicator records none", which yields every dimension of
*                    the dataflow, exactly as Python/R do
*   dimflow(name)    the dataflow to read dimensions from, when the caller
*                    already resolved it (used with nosdmx).  A
*                    KNOWN_CORRECT_DATAFLOWS override still wins over it, so
*                    dims[] describe the dataflow that is really queried
*   nodetails        skip the long-form details file entirely
*   nodownload       never fetch the details file over https
*   verbose          progress notes
*******************************************************************************

program define _unicef_indicator_card, rclass
    version 14.0

    syntax , INDicator(string) [METApath(string) NOSDMX NODETails NODOWNload  ///
             VERBOSE DISAGGS(string) DIMFLOW(string)]

    quietly {

        * The lookup is case-INSENSITIVE, but the card reports the code exactly
        * as the store spells it.  Upper-casing the canonical code made Stata
        * disagree with Python (_resolve_code) and R (.card_resolve_code) for
        * every registry key that is not all upper-case - today
        * TRGT_2030_PV_CHLD_AllPOP_NATPOVL - and the upper-cased form then
        * missed the codelist store, whose match IS case-sensitive.  The
        * upper-cased form is only the starting point; the registry (then the
        * details file) hands back the stored spelling in r(key).
        local code = upper(strtrim("`indicator'"))

        *-----------------------------------------------------------------------
        * Locate the metadata directory (YAMLs live in src/_/ next to this ado)
        *-----------------------------------------------------------------------

        if ("`metapath'" == "") {
            capture findfile _unicef_indicator_card.ado
            if (_rc == 0) {
                local ado_dir = subinstr("`r(fn)'", "\", "/", .)
                local ado_dir = subinstr("`ado_dir'", "_unicef_indicator_card.ado", "", .)
                local metapath "`ado_dir'"
            }
            if ("`metapath'" == "") | (!fileexists("`metapath'_unicefdata_indicators.yaml")) {
                local metapath "`c(sysdir_plus)'_/"
            }
        }

        local ind_yaml "`metapath'_unicefdata_indicators.yaml"
        if (!fileexists("`ind_yaml'")) {
            local ind_yaml "`c(sysdir_plus)'_/_unicefdata_indicators.yaml"
            if (!fileexists("`ind_yaml'")) local ind_yaml ""
        }
        local meta_yaml "`metapath'_unicefdata_indicators_metadata.yaml"
        if (!fileexists("`meta_yaml'")) {
            local meta_yaml "`c(sysdir_plus)'_/_unicefdata_indicators_metadata.yaml"
            if (!fileexists("`meta_yaml'")) local meta_yaml ""
        }
        local flow_yaml "`metapath'_dataflow_fallback_sequences.yaml"
        if (!fileexists("`flow_yaml'")) {
            local flow_yaml "`c(sysdir_plus)'_/_dataflow_fallback_sequences.yaml"
            if (!fileexists("`flow_yaml'")) local flow_yaml ""
        }
        * Dimension codes (per dataflow) and their human labels - the same two
        * shipped stores Python reads for dims[]: the dataflow schema store
        * carries "dataflows: <DF>: dimensions: <DIM>: values: [...]" and the
        * codelist store carries "codelists: CL_<DIM>: codes: <CODE>: label"
        local dfmeta_yaml "`metapath'_unicefdata_dataflow_metadata.yaml"
        if (!fileexists("`dfmeta_yaml'")) {
            local dfmeta_yaml "`c(sysdir_plus)'_/_unicefdata_dataflow_metadata.yaml"
            if (!fileexists("`dfmeta_yaml'")) local dfmeta_yaml ""
        }
        local cl_yaml "`metapath'_unicefdata_codelists.yaml"
        if (!fileexists("`cl_yaml'")) {
            local cl_yaml "`c(sysdir_plus)'_/_unicefdata_codelists.yaml"
            if (!fileexists("`cl_yaml'")) local cl_yaml ""
        }
        * Reference-only records: indicators RDM knows but SDMX has NO data for
        * (unpublished in RDM, so absent from the codelist the registry is built
        * from).  Published indicators name them as related indicators, so
        * without this store info() dead-ended on a link the package itself
        * rendered (roadmap pass 3d, item 1).  Older metadata vintages do not
        * ship the file - a miss is normal and simply leaves the code unknown.
        local ref_yaml "`metapath'_unicefdata_rdm_reference_only.yaml"
        if (!fileexists("`ref_yaml'")) {
            local ref_yaml "`c(sysdir_plus)'_/_unicefdata_rdm_reference_only.yaml"
            if (!fileexists("`ref_yaml'")) local ref_yaml ""
        }

        *-----------------------------------------------------------------------
        * (1) Short enrichment fields from the RDM-enriched registry
        *-----------------------------------------------------------------------

        local _regfields "name description definition numerator denominator additional_details aggregation_method aggregation_population sector domain subdomain indicator_type custodian co_custodians data_sources tags sdg_target sp_indicator is_sdg is_sowc is_covid is_emergency is_countdown2030 is_unicef_custodian related_indicators rdm_id rdm_code rdm_published dataflow name_fr name_es name_ar"
        foreach f of local _regfields {
            local reg_`f' ""
        }
        local reg_found 0
        if ("`ind_yaml'" != "") {
            capture __unicef_rdm_lookup, yamlfile("`ind_yaml'") indicator("`code'")
            if (_rc == 0 & r(found) == 1) {
                local reg_found 1
                * canonical spelling, before r() is overwritten by the next call
                mata: _unicef_card_setkey()
                mata: _unicef_card_r2locals(st_local("_regfields"), "reg_")
            }
        }

        *-----------------------------------------------------------------------
        * (1b) Reference-only fallback: a code with no registry row may still
        *      have an RDM record with no SDMX data.  Its ONE entry fuses the
        *      short and long-form fields (no registry row, no details sibling),
        *      so it is read twice - into reg_* and into det_* - from a single
        *      lookup, and the rest of the assembly treats it like any other
        *      indicator.
        *-----------------------------------------------------------------------

        local ref_found 0
        local _reffields "definition numerator denominator rationale concepts limitations computation_method sdg_progress_methodology"
        foreach f of local _reffields {
            local refdet_`f' ""
        }
        if (`reg_found' == 0 & "`ref_yaml'" != "") {
            capture __unicef_rdm_lookup, yamlfile("`ref_yaml'") indicator("`code'")
            if (_rc == 0 & r(found) == 1) {
                local ref_found 1
                local reg_found 1
                mata: _unicef_card_setkey()
                mata: _unicef_card_r2locals(st_local("_regfields"), "reg_")
                mata: _unicef_card_r2locals(st_local("_reffields"), "refdet_")
            }
        }

        *-----------------------------------------------------------------------
        * (2) Metadata vintage from the registry file's own _metadata header
        *     (key precedence rdm_synced_at -> synced_at -> last_updated,
        *      matching the Python/R card)
        *-----------------------------------------------------------------------

        local metadata_vintage ""
        if ("`ind_yaml'" != "") {
            capture __unicef_rdm_lookup, yamlfile("`ind_yaml'") indicator(_metadata) indent(0)
            if (_rc == 0 & r(found) == 1) {
                mata: _unicef_card_r2locals("rdm_synced_at synced_at last_updated", "hdr_")
                foreach k in rdm_synced_at synced_at last_updated {
                    if ("`metadata_vintage'" == "") {
                        mata: st_local("metadata_vintage", strtrim(st_local("hdr_`k'")))
                    }
                }
            }
        }

        *-----------------------------------------------------------------------
        * (3) Long-form details: local file, then PLUS cache, then a one-time
        *     https download cached under PLUS/_/ (same pattern as describe)
        *-----------------------------------------------------------------------

        local has_details 0
        local details_file ""
        foreach f in definition numerator denominator rationale concepts limitations computation_method sdg_progress_methodology {
            local det_`f' ""
        }
        if ("`nodetails'" == "") {
            local dname "_unicefdata_indicator_details.yaml"
            if (fileexists("`metapath'`dname'")) {
                local details_file "`metapath'`dname'"
            }
            else if (fileexists("`c(sysdir_plus)'_/`dname'")) {
                local details_file "`c(sysdir_plus)'_/`dname'"
            }
            else if ("`nodownload'" == "") {
                local durl "https://raw.githubusercontent.com/unicef-drp/unicefData/main/stata/src/_/`dname'"
                local dcache "`c(sysdir_plus)'_/`dname'"
                capture mkdir "`c(sysdir_plus)'_"
                if ("`verbose'" != "") {
                    noi di as text "  card: downloading long-form details: " as result "`durl'"
                }
                capture copy "`durl'" "`dcache'", replace
                if (_rc == 0) local details_file "`dcache'"
            }

            * A reference-only code has no row in the details file: its
            * long-form text came out of the same fused entry as its short
            * fields, so it is copied in here instead of being looked up.
            if (`ref_found' == 1) {
                foreach f of local _reffields {
                    local det_`f' : copy local refdet_`f'
                    local _len : length local det_`f'
                    if (`_len' > 0) local has_details 1
                }
            }

            if (`ref_found' == 0 & "`details_file'" != "") {
                capture __unicef_rdm_lookup, yamlfile("`details_file'") indicator("`code'")
                if (_rc == 0 & r(found) == 1) {
                    local has_details 1
                    * the details file resolves the canonical spelling too, for
                    * the (theoretical) code it carries and the registry does not
                    if (`reg_found' == 0) mata: _unicef_card_setkey()
                    mata: _unicef_card_r2locals("definition numerator denominator rationale concepts limitations computation_method sdg_progress_methodology", "det_")
                }
            }
        }

        *-----------------------------------------------------------------------
        * (4) SDMX codelist metadata: name, description, urn, dataflows, dims
        *-----------------------------------------------------------------------

        local sdmx_found 0
        foreach f in ind_name ind_desc ind_urn ind_dataflow disagg_raw disagg_totals {
            local sdmx_`f' ""
        }
        if ("`nosdmx'" == "" & "`meta_yaml'" != "") {
            capture __unicef_parse_indicator_yaml, yamlfile("`meta_yaml'") indicator("`code'")
            if (_rc == 0) {
                local sdmx_found = r(found)
                mata: _unicef_card_rlocals("ind_name ind_desc ind_urn ind_dataflow disagg_raw disagg_totals", "sdmx_")
            }
        }

        *-----------------------------------------------------------------------
        * (5) Found?  registry OR details OR SDMX codelist (Python parity)
        *-----------------------------------------------------------------------

        local found = (`reg_found' == 1 | `has_details' == 1 | `sdmx_found' == 1)
        local has_rdm = ("`reg_rdm_id'" != "")

        * has_sdmx is 0 ONLY for the reference-only store.  Under nosdmx the
        * codelist half is not read here, so a caller that parsed it itself
        * (the info() card) ORs its own result with r(has_sdmx).
        local has_sdmx = (`ref_found' == 0 & (`reg_found' == 1 | `sdmx_found' == 1))

        * The locked three-way contract (roadmap pass 3d, item 1): a code known
        * to EITHER source gets a card and a message saying which half is
        * missing; only a code known to neither is an error.
        if (!`found') {
            local message "Indicator '`code'' not found in the unicefData registry. Use unicefdata search, text(<term>) to find valid indicator codes."
        }
        else if (!`has_sdmx') {
            local message "No SDMX data available for this indicator ('`code''). Reference metadata only: its RDM record is unpublished, so the indicator carries no SDMX dataflow and cannot be fetched."
        }
        else if (!`has_rdm') {
            local message "No RDM reference metadata for this indicator ('`code''). RDM coverage is about 75% of the registry (e.g. COD_* cause-of-death series have no RDM record); SDMX codelist fields are still available."
        }
        else {
            local message ""
        }
    } // end quietly (not-found path returns below)

    if (!`found') {
        return local code "`code'"
        return local message "`message'"
        return scalar has_details = 0
        return scalar has_rdm = 0
        return scalar has_sdmx = 0
        return scalar found = 0
        exit 0
    }

    quietly {

        *-----------------------------------------------------------------------
        * (6) Combine the three stores into the card fields
        *-----------------------------------------------------------------------

        * identity
        local name : copy local reg_name
        local _len : length local name
        if (`_len' == 0) local name : copy local sdmx_ind_name
        local description : copy local reg_description
        local _len : length local description
        if (`_len' == 0) local description : copy local sdmx_ind_desc
        * identity.dataflows comes from the SDMX codelist ONLY - a tier-2
        * indicator (metadata but no data, e.g. MG_RTCN_RGHTS) carries no
        * dataflows and must come back empty, exactly as the Python/R card
        * does; the registry's own single dataflow hint is exposed separately
        * as r(dataflow_registry) for renderers that want a fallback label.
        local dataflows : copy local sdmx_ind_dataflow
        local dataflow_registry : copy local reg_dataflow

        * primary dataflow = first listed (the SDMX sync sorts specific first)
        local primary_dataflow ""
        local _len : length local dataflows
        if (`_len' > 0) {
            local _cp = strpos("`dataflows'", ",")
            if (`_cp' > 0) local primary_dataflow = strtrim(substr("`dataflows'", 1, `_cp' - 1))
            else           local primary_dataflow = strtrim("`dataflows'")
        }

        * reference: long text wins over the truncated registry copy, then the
        * SDMX description (definition only), then the registry description
        foreach f in definition numerator denominator {
            local `f' : copy local det_`f'
            local _len : length local `f'
            if (`_len' == 0) local `f' : copy local reg_`f'
        }
        * definition_rdm is the RDM definition proper (details, else registry).
        * r(definition) adds the codelist/registry description fallback - that
        * is the CARD semantics (Python reference.definition); describe's flat
        * view keeps the no-fallback value so it stays equal to Python's
        * describe_indicator()['definition'].
        local definition_rdm : copy local definition
        local _len : length local definition
        if (`_len' == 0) local definition : copy local description
        foreach f in additional_details aggregation_method aggregation_population {
            local `f' : copy local reg_`f'
        }

        * long_form (details file only in the shipped schema; registry fallback
        * kept for forward compatibility with a merged file)
        foreach f in rationale concepts computation_method limitations sdg_progress_methodology {
            local `f' : copy local det_`f'
            local _len : length local `f'
            if (`_len' == 0) local `f' : copy local reg_`f'
        }

        * taxonomy + classification (registry only)
        foreach f in sector domain subdomain indicator_type custodian co_custodians data_sources tags sdg_target sp_indicator is_sdg is_sowc is_covid is_emergency is_countdown2030 is_unicef_custodian {
            local `f' : copy local reg_`f'
        }

        * defensive: strip stray CR from every long value (the parser already
        * turns \n escapes into real newlines)
        foreach f in definition definition_rdm numerator denominator            ///
                     additional_details aggregation_method                      ///
                     aggregation_population rationale concepts                  ///
                     computation_method limitations                             ///
                     sdg_progress_methodology description {
            local _len : length local `f'
            if (`_len' > 0) {
                mata: st_local("`f'", subinstr(st_local("`f'"), char(13), ""))
            }
        }

        *-----------------------------------------------------------------------
        * (7) related[] - codes plus names resolved from the local stores
        *-----------------------------------------------------------------------

        local related ""
        local related_names ""
        local n_related 0
        local _len : length local reg_related_indicators
        if (`_len' > 0) {
            mata: _unicef_card_related(st_local("reg_related_indicators"))
        }
        if (`n_related' > 0) {
            mata: _unicef_card_names(st_local("ind_yaml"), st_local("meta_yaml"), st_local("ref_yaml"), st_local("related"))
        }

        *-----------------------------------------------------------------------
        * (8) dims[] - "DIM (codes)" items; r(dims) drops the routing dims
        *-----------------------------------------------------------------------

        local dims ""
        local dims_all ""
        local n_dims 0

        * The dimension list is the indicator's OWN disaggregations: from the
        * codelist parse above, or handed in by a caller that already parsed
        * the same file (the info() card passes nosdmx, so it supplies
        * disaggs()).  An EMPTY list means the indicator records none, which
        * yields every dimension of the dataflow - the Python/R rule.
        local disagg : copy local sdmx_disagg_raw
        local _len : length local disagg
        if (`_len' == 0) local disagg "`disaggs'"
        if ("`disagg'" != "") {
            local disagg = subinstr("`disagg'", "[", "", .)
            local disagg = subinstr("`disagg'", "]", "", .)
            local disagg = subinstr("`disagg'", ",", " ", .)
            local disagg = strtrim("`disagg'")
        }

        * The dataflow whose dimensions apply: a KNOWN_CORRECT_DATAFLOWS
        * override wins over the primary, so dims[] describe the dataflow
        * unicefdata really queries (Python dimensions._dataflow_for_dimensions,
        * R .card_dims_dataflow).
        local dims_dataflow "`primary_dataflow'"
        if ("`dimflow'" != "") local dims_dataflow = strtrim("`dimflow'")
        mata: st_local("_ovflow", _unicef_card_dimflow(st_local("code")))
        if ("`_ovflow'" != "") local dims_dataflow "`_ovflow'"

        * nosdmx without an explicit dimflow() keeps the old contract: the
        * SDMX half is skipped whole, dims included.
        local _wantdims 1
        if ("`nosdmx'" != "" & "`dimflow'" == "") local _wantdims 0

        * The card contract is {dimension, codes, names} - the REAL codelist
        * values for the indicator's dataflow and their human labels, never a
        * hardcoded human phrase.  Codes come from the shared dimension store,
        * labels from the shipped codelist store; names are emitted only when
        * at least one label differs from its code, exactly as Python's
        * _dims_for()/codelist_value_label() does.  Routing dimensions
        * (REF_AREA / INDICATOR / TIME_PERIOD) are excluded from r(dims);
        * r(dims_all) keeps them, but as bare ids (their code lists are the
        * country/indicator universes - hundreds of entries, never a display).
        if (`_wantdims' & "`dims_dataflow'" != "") {
            mata: _unicef_card_dims(st_local("dfmeta_yaml"), st_local("cl_yaml"), st_local("dims_dataflow"), st_local("disagg"))
        }

        *-----------------------------------------------------------------------
        * (9) links + provenance
        *-----------------------------------------------------------------------

        local urn : copy local sdmx_ind_urn
        if ("`urn'" == ".") local urn ""

        * No SDMX row means no dataflow to query: an api_query here would be a
        * link to a 404.
        local api_query ""
        if (`has_sdmx' & "`primary_dataflow'" != "") {
            local api_query "https://sdmx.data.unicef.org/ws/public/sdmxapi/rest/data/UNICEF,`primary_dataflow',1.0/..`code'._T"
        }
        local rdm_record ""
        if (`has_rdm') local rdm_record "https://rdmapi.unicef.org/api/indicators/`code'"

        local rdm_id : copy local reg_rdm_id
        local rdm_code : copy local reg_rdm_code
        local rdm_published : copy local reg_rdm_published
        local retrieved = substr("`metadata_vintage'", 1, 10)
        local source "UNICEF RDM + SDMX"

        * citation: "<custodian | data sources | UNICEF>. <Name> (<CODE>).
        *            UNICEF RDM + SDMX, vintage <YYYY-MM-DD>."
        mata: _unicef_card_citation()

        *-----------------------------------------------------------------------
        * (10) category - the package's organizational notion, mirroring
        *      Python indicator_registry._infer_category(): the first dataflow
        *      listed for the code's prefix in _dataflow_fallback_sequences.yaml,
        *      else the prefix table below, else GLOBAL_DATAFLOW
        *-----------------------------------------------------------------------

        local _us = strpos("`code'", "_")
        if (`_us' > 1) local prefix = substr("`code'", 1, `_us' - 1)
        else           local prefix "`code'"

        local cat_yaml ""
        if ("`flow_yaml'" != "" & "`prefix'" != "") {
            mata: _unicef_card_prefixflow(st_local("flow_yaml"), st_local("prefix"))
        }
        local category "`cat_yaml'"
        if ("`category'" == "") {
            * KEEP IN SYNC with PREFIX_TO_CATEGORY in
            * python/unicefdata/indicator_registry.py and .infer_category in
            * r/R/indicator_registry.R
            if ("`prefix'" == "CME")       local category "CME"
            else if ("`prefix'" == "NT")   local category "NUTRITION"
            else if ("`prefix'" == "IM")   local category "IMMUNISATION"
            else if ("`prefix'" == "ED")   local category "EDUCATION"
            else if ("`prefix'" == "WS")   local category "WASH"
            else if ("`prefix'" == "HVA")  local category "HIV_AIDS"
            else if ("`prefix'" == "MNCH") local category "MNCH"
            else if ("`prefix'" == "PT")   local category "PT"
            else if ("`prefix'" == "ECD")  local category "ECD"
            else if ("`prefix'" == "DM")   local category "DM"
            else if ("`prefix'" == "ECON") local category "ECON"
            else if ("`prefix'" == "GN")   local category "GENDER"
            else if ("`prefix'" == "MG")   local category "MIGRATION"
            else if ("`prefix'" == "FD")   local category "FUNCTIONAL_DIFF"
            else if ("`prefix'" == "PP")   local category "POPULATION"
            else if ("`prefix'" == "EMPH") local category "EMPH"
            else if ("`prefix'" == "EDUN") local category "EDUCATION"
            else if ("`prefix'" == "SDG4") local category "EDUCATION_UIS_SDG"
            else if ("`prefix'" == "PV")   local category "CHLD_PVTY"
            else                           local category "GLOBAL_DATAFLOW"
        }

        if ("`verbose'" != "") {
            noi di as text "  card: `code' found=`found' rdm=`has_rdm' details=`has_details' related=`n_related'"
        }

    } // end quietly

    *---------------------------------------------------------------------------
    * Return the card (": copy local" copies contents verbatim - quote-safe)
    *---------------------------------------------------------------------------

    return local code "`code'"
    return local message : copy local message

    * identity
    return local name : copy local name
    return local category "`category'"
    return local dataflows : copy local dataflows
    return local dataflow_registry : copy local dataflow_registry
    return local primary_dataflow "`primary_dataflow'"
    return local description : copy local description

    * reference
    return local definition : copy local definition
    return local definition_rdm : copy local definition_rdm
    return local numerator : copy local numerator
    return local denominator : copy local denominator
    return local additional_details : copy local additional_details
    return local aggregation_method : copy local aggregation_method
    return local aggregation_population : copy local aggregation_population

    * long_form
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
    return local related "`related'"
    return local related_names : copy local related_names
    return local dims "`dims'"
    return local dims_all "`dims_all'"
    return local disagg_totals : copy local sdmx_disagg_totals

    * dims[] contract, one triple per non-routing dimension: r(dim<i>) is the
    * dimension id, r(dim<i>_codes) its space-separated codelist values, and
    * r(dim<i>_names) the "; "-joined labels - set ONLY when at least one
    * label differs from its code (Python/R parity: names is omitted then)
    return scalar n_dims = `n_dims'
    forvalues _i = 1/`n_dims' {
        return local dim`_i' "`dim`_i''"
        return local dim`_i'_codes "`dim`_i'_codes'"
        return local dim`_i'_ncodes "`dim`_i'_ncodes'"
        return local dim`_i'_names : copy local dim`_i'_names
    }

    * links
    return local urn : copy local urn
    return local api_query "`api_query'"
    return local rdm_record "`rdm_record'"

    * provenance
    return local rdm_id "`rdm_id'"
    return local rdm_code "`rdm_code'"
    return local rdm_published "`rdm_published'"
    return local metadata_vintage "`metadata_vintage'"
    return local retrieved "`retrieved'"
    return local source "`source'"
    return local citation : copy local citation

    * multilingual names (registry passthrough)
    return local name_fr : copy local reg_name_fr
    return local name_es : copy local reg_name_es
    return local name_ar : copy local reg_name_ar

    * provenance of the assembly itself
    return local details_file "`details_file'"
    return scalar n_related = `n_related'
    return scalar has_details = `has_details'
    return scalar has_rdm = `has_rdm'
    return scalar has_sdmx = `has_sdmx'
    return scalar found = 1

end


*******************************************************************************
* Mata: quote-safe capture, scanning and assembly helpers.
* Mata functions in an ado-file are PRIVATE to the ado-file, so this file
* carries its own copies (see the note in __unicef_rdm_lookup.ado; keep the
* implementations in sync with _unicef_rdm_describe.ado /
* _unicef_indicator_info.ado / _unicef_card_search.ado / unicefdata.ado).
*******************************************************************************

capture mata: mata drop _unicef_card_setkey()
capture mata: mata drop _unicef_card_r2locals()
capture mata: mata drop _unicef_card_rlocals()
capture mata: mata drop _unicef_card_unquote()
capture mata: mata drop _unicef_card_related()
capture mata: mata drop _unicef_card_scan_names()
capture mata: mata drop _unicef_card_names()
capture mata: mata drop _unicef_card_citation()
capture mata: mata drop _unicef_card_prefixflow()
capture mata: mata drop _unicef_card_dimflow()
capture mata: mata drop _unicef_card_semilist()
capture mata: mata drop _unicef_card_pipesplit()
capture mata: mata drop _unicef_card_pipejoin()
capture mata: mata drop _unicef_card_flowlist()
capture mata: mata drop _unicef_card_dfscan()
capture mata: mata drop _unicef_card_cllabels()
capture mata: mata drop _unicef_card_dims()

mata:

// Adopt the canonical stored spelling of the code: __unicef_rdm_lookup matches
// case-insensitively and returns the block key exactly as the file writes it.
// Quote-safe (never through a macro expression) and a no-op when the helper
// returned no key.
void _unicef_card_setkey()
{
    string scalar k

    k = strtrim(st_global("r(key)"))
    if (k != "") st_local("code", k)
}

// Copy r(f_<name>) return macros into caller locals <prefix><name>
void _unicef_card_r2locals(string scalar names, string scalar lprefix)
{
    string rowvector toks
    real scalar      i

    toks = tokens(names)
    for (i = 1; i <= cols(toks); i++) {
        st_local(lprefix + toks[i], st_global("r(f_" + toks[i] + ")"))
    }
}

// Copy r(<name>) return macros into caller locals <prefix><name>
void _unicef_card_rlocals(string scalar names, string scalar lprefix)
{
    string rowvector toks
    real scalar      i

    toks = tokens(names)
    for (i = 1; i <= cols(toks); i++) {
        st_local(lprefix + toks[i], st_global("r(" + toks[i] + ")"))
    }
}

// Strip surrounding YAML quotes, unescape, normalize null to empty
// (kept identical to __unicef_rdm_lookup.ado's _unicef_rdm_unquote)
string scalar _unicef_card_unquote(string scalar v0)
{
    real scalar   n
    string scalar q, dq, bs, ph, v

    v  = v0
    dq = char(34)
    bs = char(92)
    ph = char(1)

    n = strlen(v)
    if (n >= 2) {
        q = substr(v, 1, 1)
        if (q == dq & substr(v, n, 1) == dq) {
            v = substr(v, 2, n - 2)
            v = subinstr(v, bs + bs, ph)
            v = subinstr(v, bs + dq, dq)
            v = subinstr(v, bs + "n", char(10))
            v = subinstr(v, ph, bs)
        }
        else if (q == "'" & substr(v, n, 1) == "'") {
            v = substr(v, 2, n - 2)
            v = subinstr(v, "''", "'")
        }
    }
    if (v == "null" | v == "~") v = ""
    return(v)
}

// "A; B; C" -> caller locals related (space-joined) and n_related, DEDUPED
// order-preservingly.  The shipped registry is deduped at sync time
// (rdm_client.normalize_rdm), but an older metadata vintage still carries
// RDM's repeats (MNCH_ANC4 ships CME_MRM0 twice), and every surface that
// counts or lists related codes reads THIS - so the guard lives here rather
// than in one renderer (roadmap pass 3b; the same defensive dedupe as
// Python's _dedupe() and R's .card_dedupe()).
void _unicef_card_related(string scalar rel)
{
    string rowvector all, out
    real scalar      i

    all = tokens(subinstr(rel, ";", " "))
    out = J(1, 0, "")
    for (i = 1; i <= cols(all); i++) {
        if (cols(out) == 0)           out = all[i]
        else if (!anyof(out, all[i])) out = out, all[i]
    }
    st_local("related", invtokens(out))
    st_local("n_related", strofreal(cols(out)))
}

// Stream one YAML file collecting "name:" for every wanted code that is
// still unresolved (single pass; blocks at 2-space indent, fields at 4)
string rowvector _unicef_card_scan_names(string scalar fname,
                                         string rowvector want,
                                         string rowvector names0)
{
    real scalar   fh, cur, i, n, L
    string scalar line, trimmed, key
    string rowvector names

    names = names0
    if (fname == "") return(names)
    fh = _fopen(fname, "r")
    if (fh < 0) return(names)

    cur = 0
    while ((line = fget(fh)) != J(0, 0, "")) {
        L = strlen(line)
        if (L > 0 & substr(line, L, 1) == char(13)) line = substr(line, 1, L - 1)
        if (line == "") continue

        if (substr(line, 1, 1) != " ") {
            cur = 0
            continue
        }
        if (substr(line, 1, 2) == "  " & substr(line, 3, 1) != " ") {
            cur     = 0
            trimmed = strtrim(line)
            L       = strlen(trimmed)
            if (L > 1 & substr(trimmed, L, 1) == ":") {
                key = strupper(substr(trimmed, 1, L - 1))
                n   = cols(want)
                for (i = 1; i <= n; i++) {
                    if (names[i] == "" & strupper(want[i]) == key) {
                        cur = i
                        break
                    }
                }
            }
            continue
        }
        if (cur > 0 & substr(line, 1, 4) == "    " & substr(line, 5, 1) != " ") {
            trimmed = strtrim(line)
            if (substr(trimmed, 1, 5) == "name:") {
                names[cur] = _unicef_card_unquote(strtrim(substr(trimmed, 6, .)))
                cur = 0
            }
        }
    }
    fclose(fh)
    return(names)
}

// Resolve related-indicator names: registry first, then SDMX codelist.
// Sets the caller local related_names ("; "-joined, positionally aligned).
void _unicef_card_names(string scalar f1, string scalar f2, string scalar f3,
                        string scalar codeslist)
{
    string rowvector want, names
    string scalar    out
    real scalar      i, j, n

    want = tokens(codeslist)
    n    = cols(want)
    if (n == 0) {
        st_local("related_names", "")
        return
    }
    names = J(1, n, "")
    names = _unicef_card_scan_names(f1, want, names)
    names = _unicef_card_scan_names(f2, want, names)
    // reference-only codes (no registry row, no codelist entry) carry their
    // name here - without this pass every SP_* related entry printed nameless
    names = _unicef_card_scan_names(f3, want, names)

    // duplicate codes (RDM ships a few) reuse the first resolved name
    for (i = 1; i <= n; i++) {
        if (names[i] == "") {
            for (j = 1; j < i; j++) {
                if (strupper(want[j]) == strupper(want[i]) & names[j] != "") {
                    names[i] = names[j]
                    break
                }
            }
        }
    }

    // "; " is the positional delimiter of this list, but an RDM NAME can
    // itself contain "; " (SP_VAC_VAR carries two) - unsanitized, the split
    // side consumes the fragments as extra entries and every later row shows
    // the PREVIOUS code's name (measured: +2 shift in describe CME_MRY0T4).
    // Swap embedded ";" for "," so the join/split round-trip stays aligned.
    out = ""
    for (i = 1; i <= n; i++) {
        out = out + (i > 1 ? "; " : "") + subinstr(names[i], ";", ",", .)
    }
    st_local("related_names", out)
}

// KNOWN_CORRECT_DATAFLOWS: indicators whose SDMX codelist dataflow holds no
// data.  dims[] must describe the dataflow unicefdata REALLY queries, or the
// card offers dimension values the caller cannot use.  Returns "" when the
// code has no override.
// KEEP IN SYNC with KNOWN_CORRECT_DATAFLOWS in
// python/unicefdata/indicator_registry.py and CARD_KNOWN_CORRECT_DATAFLOWS in
// r/R/indicator_card.R.
string scalar _unicef_card_dimflow(string scalar code0)
{
    string rowvector codes, flows
    string scalar    code
    real scalar      i

    code  = strupper(strtrim(code0))
    codes = ("PT_F_20-24_MRD_U18_TND", "PT_F_20-24_MRD_U15",
             "PT_F_15-49_FGM", "PT_F_0-14_FGM", "PT_F_15-19_FGM_TND",
             "PT_F_15-49_FGM_TND", "PT_F_15-49_FGM_ELIM",
             "PT_M_15-49_FGM_ELIM",
             "ED_CR_L1_UIS_MOD", "ED_CR_L2_UIS_MOD", "ED_CR_L3_UIS_MOD",
             "ED_ROFST_L1_UIS_MOD", "ED_ROFST_L2_UIS_MOD",
             "ED_ROFST_L3_UIS_MOD", "ED_ANAR_L02", "ED_MAT_G23",
             "ED_MAT_L1", "ED_MAT_L2", "ED_READ_G23", "ED_READ_L1",
             "ED_READ_L2", "PV_CHLD_DPRV-S-L1-HS")
    flows = ("PT_CM", "PT_CM",
             "PT_FGM", "PT_FGM", "PT_FGM",
             "PT_FGM", "PT_FGM",
             "PT_FGM",
             "EDUCATION_UIS_SDG", "EDUCATION_UIS_SDG", "EDUCATION_UIS_SDG",
             "EDUCATION_UIS_SDG", "EDUCATION_UIS_SDG",
             "EDUCATION_UIS_SDG", "EDUCATION_UIS_SDG", "EDUCATION_UIS_SDG",
             "EDUCATION_UIS_SDG", "EDUCATION_UIS_SDG", "EDUCATION_UIS_SDG",
             "EDUCATION_UIS_SDG",
             "EDUCATION_UIS_SDG", "CHLD_PVTY")

    for (i = 1; i <= cols(codes); i++) {
        if (code == codes[i]) return(flows[i])
    }
    return("")
}

// ---------------------------------------------------------------------------
// dims[] - the {dimension, codes, names} contract
// ---------------------------------------------------------------------------

// Read ONE logical line, however long.  Mata's fget() caps a line at 32,768
// characters and returns the remainder on the following call(s), so a naive
// reader both truncates the value AND then mistakes the continuation pieces
// for new lines.  The shipped dataflow schema store has six such lines (the
// longest is MNCH.DATA_SOURCE at 48,177 characters / 2,878 codes), and the
// truncation used to leak the opening "['" into the first code.
// Declared string MATRIX, like fget() itself, so the 0 x 0 end-of-file
// sentinel can travel through it unchanged.
string matrix _unicef_card_getline(real scalar fh)
{
    real scalar   n
    string matrix piece, out

    piece = fget(fh)
    if (piece == J(0, 0, "")) return(J(0, 0, ""))
    out = piece
    while (strlen(piece) == 32768) {
        piece = fget(fh)
        if (piece == J(0, 0, "")) break
        out = out + piece
    }
    n = strlen(out)
    if (n > 0 & substr(out, n, 1) == char(13)) out = substr(out, 1, n - 1)
    return(out)
}

// ---------------------------------------------------------------------------
// CODE LISTS TRAVEL PIPE-SEPARATED.  Codelist codes are not always single
// tokens - HIV_AIDS.DATA_SOURCE carries "AIDS Indicator Survey 2003-04",
// FUNCTIONAL_DIFF.DATA_SOURCE carries "MICS 2017-18" - so a space-joined
// scalar cannot be split back into the codes it was built from.  Every
// internal hop (dfscan -> dims -> r(dim<i>_codes) -> the YAML/JSON writers)
// uses "|", which no SDMX code contains; only the human DISPLAY string
// ("DIM (c1 c2 ...)", identical in the three languages) is space-joined.
// ---------------------------------------------------------------------------

// "a|b|c" -> ("a", "b", "c"), trimmed, empties dropped
string rowvector _unicef_card_pipesplit(string scalar s)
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

// ("a", "b", "c") -> "a|b|c"
string scalar _unicef_card_pipejoin(string rowvector items)
{
    string scalar out
    real scalar   i

    out = ""
    for (i = 1; i <= cols(items); i++) {
        out = out + (i > 1 ? "|" : "") + items[i]
    }
    return(out)
}

// Split a YAML flow sequence "['A', 'B', 'C']" into its items
string rowvector _unicef_card_flowlist(string scalar s0)
{
    string rowvector out
    string scalar    s, item, rest
    real scalar      p, n

    out = J(1, 0, "")
    s   = strtrim(s0)
    n   = strlen(s)
    if (n >= 2 & substr(s, 1, 1) == "[" & substr(s, n, 1) == "]") {
        s = substr(s, 2, n - 2)
    }
    rest = s
    while (1) {
        p = strpos(rest, ",")
        if (p > 0) {
            item = strtrim(substr(rest, 1, p - 1))
            rest = substr(rest, p + 1, .)
        }
        else {
            item = strtrim(rest)
            rest = ""
        }
        item = _unicef_card_unquote(item)
        if (item != "") out = (out, item)
        if (p == 0) break
    }
    return(out)
}

// EVERY dimension of one dataflow, read from the shared dimension store
// (_unicefdata_dataflow_metadata.yaml - the same file Python and R now read,
// so dims[] is identical in the three languages):
//   dataflows:            <- col 0
//     <DF>:               <- col 2
//       dimensions:       <- col 4
//         <DIM>:          <- col 6
//           values: [...] <- col 8
// Returns a K x 3 matrix, one row per dimension the store declares, SORTED by
// dimension id: column 1 the id, column 2 the space-joined code list ("" when
// the store carries no values, or when the list is longer than
// _unicef_card_maxcodes()), column 3 the TRUE number of codes.
//
// CAP: a handful of "dimensions" in the store are data universes rather than
// disaggregation codelists - MNCH.DATA_SOURCE has 2,878 entries and
// CME_DF_2021_WQ.SERIES_NAME 2,366.  Enumerating those on a card (or in an
// export) is noise.  Rather than silently ship a partial list, the card omits
// codes[] above the cap and reports the true count in r(dim<i>_ncodes) -
// Python (CARD_MAX_CODES) and R apply the identical rule and cap, so a capped
// dimension is capped in all three.
real scalar _unicef_card_maxcodes() return(500)

string matrix _unicef_card_dfscan(string scalar fname, string scalar dflow)
{
    real scalar      fh, inflow, indims, L, n
    string scalar    line, trimmed, dfpat, cur
    string rowvector codes
    string matrix    out

    out = J(0, 3, "")
    if (fname == "" | dflow == "") return(out)
    fh = _fopen(fname, "r")
    if (fh < 0) return(out)

    dfpat  = "  " + strupper(strtrim(dflow)) + ":"
    inflow = 0
    indims = 0
    cur    = ""
    while ((line = _unicef_card_getline(fh)) != J(0, 0, "")) {
        trimmed = strtrim(line)
        if (trimmed == "") continue

        if (inflow == 0) {
            if (strupper(line) == dfpat) inflow = 1
            continue
        }
        // a new dataflow (col 2) or a new top-level key ends this dataflow
        if (substr(line, 1, 1) != " ")                                break
        if (substr(line, 1, 2) == "  " & substr(line, 3, 1) != " ")   break

        if (indims == 0) {
            if (trimmed == "dimensions:" & substr(line, 1, 4) == "    " &
                substr(line, 5, 1) != " ") indims = 1
            continue
        }
        // "      <DIM>:" - a dimension header
        if (substr(line, 1, 6) == "      " & substr(line, 7, 1) != " ") {
            cur = ""
            L   = strlen(trimmed)
            if (L > 1 & substr(trimmed, L, 1) == ":") {
                cur = strupper(substr(trimmed, 1, L - 1))
                out = out \ (cur, "", "0")
            }
            continue
        }
        // "        values: [...]"
        if (cur != "" & substr(trimmed, 1, 8) == "values: ") {
            codes            = _unicef_card_flowlist(substr(trimmed, 9, .))
            n                = cols(codes)
            out[rows(out), 3] = strofreal(n)
            if (n > 0 & n <= _unicef_card_maxcodes()) {
                // "|"-joined, never space-joined: a codelist code may contain
                // spaces (HIV_AIDS.DATA_SOURCE ships "AIDS Indicator Survey
                // 2003-04"), and invtokens()/tokens() round-tripped such a code
                // into five.  The separator travels all the way to the export.
                out[rows(out), 2] = _unicef_card_pipejoin(codes)
            }
            cur = ""
        }
    }
    fclose(fh)
    // ONE order in all three languages: sorted by dimension id, so no store's
    // own layout can make a language disagree.
    if (rows(out) > 1) out = sort(out, 1)
    return(out)
}

// Human labels for one dimension's codes, from the shipped codelist store
// (codelists: CL_<DIM>: codes: <CODE>: 'label').  A code the codelist does
// not carry echoes back unchanged - the graceful pass-through Python's
// codelist_value_label() documents.
string rowvector _unicef_card_cllabels(string scalar fname, string scalar dim,
                                       string rowvector codes)
{
    real scalar      fh, incl, incodes, i, L, cpos
    string scalar    line, trimmed, key, val, clpat
    string rowvector out

    out = codes
    if (fname == "" | dim == "" | cols(codes) == 0) return(out)
    fh = _fopen(fname, "r")
    if (fh < 0) return(out)

    clpat   = "  CL_" + strupper(strtrim(dim)) + ":"
    incl    = 0
    incodes = 0
    while ((line = _unicef_card_getline(fh)) != J(0, 0, "")) {
        trimmed = strtrim(line)
        if (trimmed == "") continue

        if (incl == 0) {
            if (strupper(line) == clpat) incl = 1
            continue
        }
        if (substr(line, 1, 1) != " ")                              break
        if (substr(line, 1, 2) == "  " & substr(line, 3, 1) != " ") break

        if (incodes == 0) {
            if (trimmed == "codes:" & substr(line, 1, 4) == "    " &
                substr(line, 5, 1) != " ") incodes = 1
            continue
        }
        if (substr(line, 1, 6) != "      " | substr(line, 7, 1) == " ") continue

        cpos = strpos(trimmed, ":")
        if (cpos < 2) continue
        key = strtrim(substr(trimmed, 1, cpos - 1))
        val = _unicef_card_unquote(strtrim(substr(trimmed, cpos + 1, .)))
        if (val == "") continue
        for (i = 1; i <= cols(codes); i++) {
            if (codes[i] == key) out[i] = val
        }
    }
    fclose(fh)
    return(out)
}

// Build the dims[] contract into the caller's frame, from the shared store:
//   dims        "|"-joined "DIM (c1 c2 ...)" items, routing dims dropped
//   dims_all    the same plus routing dims as BARE ids
//   n_dims      number of contract (non-routing) dimensions
//   dim<i> / dim<i>_codes / dim<i>_names   the per-dimension triple; names is
//               set only when at least one label differs from its code
// dimlist is the indicator's OWN disaggregation list; empty means "every
// dimension the dataflow declares".  Order is the store scan's sorted order.
void _unicef_card_dims(string scalar dfmeta, string scalar clfile,
                       string scalar dflow, string scalar dimlist)
{
    string rowvector want, codes, names
    string matrix    scan
    string scalar    d, item, dims, dims_all
    real scalar      i, j, k, differs, routing, wanted

    st_local("dims", "")
    st_local("dims_all", "")
    st_local("n_dims", "0")

    // ONE source: every dimension the shared store declares for this dataflow,
    // already sorted.  An indicator that records its own disaggregations keeps
    // only those; one that records none keeps them all (the Python/R rule).
    scan = _unicef_card_dfscan(dfmeta, dflow)
    if (rows(scan) == 0) return
    want = tokens(strupper(dimlist))

    dims     = ""
    dims_all = ""
    k        = 0
    for (i = 1; i <= rows(scan); i++) {
        d = scan[i, 1]
        if (cols(want) > 0) {
            wanted = anyof(want, d)
            if (!wanted) continue
        }
        routing = (d == "REF_AREA" | d == "INDICATOR" | d == "TIME_PERIOD")
        if (routing) {
            dims_all = dims_all + (dims_all != "" ? "|" : "") + d
            continue
        }
        codes = _unicef_card_pipesplit(scan[i, 2])
        item  = d
        if (cols(codes) > 0) item = d + " (" + invtokens(codes) + ")"
        dims     = dims     + (dims     != "" ? "|" : "") + item
        dims_all = dims_all + (dims_all != "" ? "|" : "") + item

        k = k + 1
        st_local("dim" + strofreal(k), d)
        // "|"-joined, NOT space-joined: a codelist code may contain spaces
        // (HIV_AIDS.DATA_SOURCE ships "AIDS Indicator Survey 2003-04"), and a
        // space-joined scalar read back with tokens() shredded such a code into
        // five.  This is the separator dim<i>_names has always used and the one
        // both card writers now split on.
        st_local("dim" + strofreal(k) + "_codes", _unicef_card_pipejoin(codes))
        st_local("dim" + strofreal(k) + "_ncodes", scan[i, 3])
        st_local("dim" + strofreal(k) + "_names", "")
        if (cols(codes) > 0) {
            names   = _unicef_card_cllabels(clfile, d, codes)
            differs = 0
            for (j = 1; j <= cols(codes); j++) {
                if (names[j] != codes[j]) differs = 1
            }
            if (differs) {
                // "|"-joined, not "; ": a few SDMX labels carry semicolons
                // ("Time series break; estimated value") but none carries a
                // pipe, so this separator is unambiguous
                item = ""
                for (j = 1; j <= cols(names); j++) {
                    item = item + (j > 1 ? "|" : "") + names[j]
                }
                st_local("dim" + strofreal(k) + "_names", item)
            }
        }
    }
    st_local("dims", dims)
    st_local("dims_all", dims_all)
    st_local("n_dims", strofreal(k))
}

// Normalize a "a; b" single-line scalar: trim items, drop empties, rejoin
string scalar _unicef_card_semilist(string scalar s)
{
    string scalar rest, item, out
    real scalar   p

    out  = ""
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
        if (item != "") out = out + (out != "" ? "; " : "") + item
        if (p == 0) break
    }
    return(out)
}

// One-line citation naming the custodian/source and the metadata vintage
void _unicef_card_citation()
{
    string scalar who, nm, code, vint, label, stamp

    who = strtrim(st_local("custodian"))
    if (who == "") who = _unicef_card_semilist(st_local("data_sources"))
    if (who == "") who = "UNICEF"

    nm    = strtrim(st_local("name"))
    code  = st_local("code")
    vint  = st_local("metadata_vintage")
    label = (nm != "" ? nm + " (" + code + ")" : code)
    stamp = (vint != "" ? ", vintage " + substr(vint, 1, 10) : "")

    st_local("citation", who + ". " + label + ". UNICEF RDM + SDMX" + stamp + ".")
}

// First dataflow listed for an indicator prefix in
// _dataflow_fallback_sequences.yaml (sets the caller local cat_yaml)
void _unicef_card_prefixflow(string scalar fname, string scalar prefix)
{
    real scalar   fh, inb, L
    string scalar line, trimmed, out

    out = ""
    st_local("cat_yaml", "")
    if (fname == "" | prefix == "") return
    fh = _fopen(fname, "r")
    if (fh < 0) return

    inb = 0
    while ((line = fget(fh)) != J(0, 0, "")) {
        L = strlen(line)
        if (L > 0 & substr(line, L, 1) == char(13)) line = substr(line, 1, L - 1)
        trimmed = strtrim(line)
        if (trimmed == "") continue
        if (substr(trimmed, 1, 1) == "#") continue

        if (inb == 0) {
            if (substr(line, 1, 2) == "  " & substr(line, 3, 1) != " ") {
                L = strlen(trimmed)
                if (L > 1 & substr(trimmed, L, 1) == ":") {
                    if (strupper(substr(trimmed, 1, L - 1)) == strupper(prefix)) inb = 1
                }
            }
            continue
        }
        if (substr(trimmed, 1, 2) == "- ") {
            out = _unicef_card_unquote(strtrim(substr(trimmed, 3, .)))
        }
        break
    }
    fclose(fh)
    st_local("cat_yaml", out)
}

end
*! v 1.0.0  17Aug2026               by Joao Pedro Azevedo (UNICEF)
* Pass 3 of the RDM integration roadmap: the single card accessor behind
* unicefdata describe, the info() card, unicefdata search and the card
* export (unicefdata describe, saving()).
