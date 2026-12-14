*! v 3.2.0  14Dec2026               by Joao Pedro Azevedo (UNICEF)
* =============================================================================
* unicefdata.ado - Stata interface to UNICEF SDMX Data API
* =============================================================================
*
* PURPOSE:
*   User-facing command for fetching UNICEF indicator data from the SDMX warehouse.
*   Provides discovery (search, list dataflows/indicators), data retrieval with
*   filtering, and multiple output formats. Aligned with R and Python implementations.
*
* STRUCTURE:
*   1. Auto-setup - Check/install YAML metadata files
*   2. Subcommand Routing - flows, search, indicators, info, sync, describe, rdmrecord, aggregates
*   3. Main Syntax Definition - Parse command options
*   4. Option Normalization - Handle aliases and defaults
*   5. Year Parameter Parsing - Range/list/circa handling
*   6. Multi-Indicator Dispatch - Loop over multiple indicators
*   7. Single Indicator Fetch - API call with fallback logic
*   8. Data Cleaning & Labels - Column names, types, labels
*   9. Disaggregation Filtering - sex, age, wealth, residence, maternal_edu
*  10. Latest & MRV Filters - Most recent value selection
*  11. Wide Format Transform - Pivot by year, indicator, or attribute
*  12. Output & Return Values - Display results and set r()
*  13. Helper Programs - _linewrap, etc.
*
* Version: 3.2.0 (2026-12-14)
* Author: João Pedro Azevedo (UNICEF)
* License: MIT
* =============================================================================
*
* CHANGELOG:
* Unreleased 16Aug2026 - FEATURE: RDM reference metadata is ON BY DEFAULT after
*                        every successful fetch: rdm_* dataset chars (definition,
*                        sector, custodian, data sources) per queried indicator
*                        (bulk included) plus a compact per-indicator display
*                        block for explicitly listed indicators. noRDMmeta
*                        suppresses both; nochar suppresses the chars only
*                      - FEATURE: describe subcommand prints the RDM metadata block
*                        for one indicator from the enriched local YAML
*                        (unicefdata describe, indicator(CME_MRY0T4))
* v 2.0.4   01Feb2026  - FEATURE: NUTRITION dataflow now defaults age to Y0T4 (0-4 years) instead of _T
*                        because the AGE dimension in NUTRITION has no _T total
*                      - FEATURE: Added wealth_quintile() as alias for wealth() option
*                      - WARNING message displayed when Y0T4 default is used
*                      - ALIGNMENT: Same fix applied to R and Python implementations
* v 2.0.3   01Feb2026  - BUGFIX: latest and mrv options now include disaggregation dimensions in grouping
*                        so that sex(ALL)/wealth(ALL)/residence(ALL) work correctly with latest/mrv
*                      - BUGFIX: Use SHORT variable names (wealth, matedu) in latest/mrv filters
*                        as they exist at that point (renamed to long names later)
* v 2.0.2   01Feb2026  - Deprecate _unicefdata_indicators.yaml; use _unicefdata_indicators_metadata.yaml exclusively
* v 2.0.1   30Jan2026  - Patch: Fixed false warning about unsupported disaggregations
*                        (metadata_path was being reset at line 707, breaking dimension check)
*
cap program drop unicefdata
program define unicefdata, rclass
version 14

    * =========================================================================
    * #### 1. Auto-setup ####
    * =========================================================================
    * Check that the metadata AND the dataflow schemas are there; install if not.
    * The schemas (one YAML file per dataflow in _/_dataflows) are not in the package manifest
    * (Stata's pkg line limit), and net install does ship the indicators
    * metadata, so a check on that file alone never ran setup on a new install:
    * every query then went out with a guessed key and requested breakdowns
    * came back as totals. Found by QA DL-08, 3 Dec 2026. findfile looks in
    * PLUS and along the adopath, so a source checkout counts as installed.
    local plusdir : sysdir PLUS
    local _ud_missing 0
    foreach _ud_file in _unicefdata_indicators_metadata.yaml _dataflows/GLOBAL_DATAFLOW.yaml _dataflows/CME.yaml {
        cap findfile "`_ud_file'"
        if _rc != 0 local _ud_missing 1
    }
    if `_ud_missing' {
        * Metadata files not found - run setup
        di as text ""
        di as text "{hline 70}"
        di as text "{bf:First-time setup}: metadata or dataflow schema files not found."
        di as text "Installing the required YAML files..."
        di as text "{hline 70}"

        * From this release's tag (D1). With replace: the files it records
        * as this vintage must all be this vintage, not an earlier install's.
        cap noi _unicefdata_setup, replace quiet
        if _rc != 0 {
            di as error ""
            di as error "Metadata setup failed. Check network connection and try again."
            di as error "Or install the files from a copy of the package source:"
            di as error `"  _unicefdata_setup, replace from("<path-to>/stata/src")"'
            error 601
        }

        * A full setup just ran, RDM group included (best-effort). A heal
        * attempt seconds later cannot do better - skip it this session.
        global UNICEFDATA_RDM_HEALED 1
        global UNICEFDATA_VINTAGE_CHECKED 1
    }

    * After an upgrade (once per session). net install replaces the package's
    * _frozen.yaml but not the metadata setup installed, so an upgraded
    * package kept the previous release's metadata. Setup records in
    * _unicefdata_installed.yaml the vintage it installed and the package
    * vintage it installed for; when neither is the package's vintage (or the
    * record is absent, as for an install before 3.0.1), the metadata is
    * replaced from this release, once: the new record names this package, so
    * a source of another vintage is not reinstalled every session. Only for
    * metadata installed in PLUS: a source checkout on the adopath is left
    * alone. A failed refresh keeps the installed files and says so; an
    * unreachable source fails at its first file and is retried next session.
    if ("$UNICEFDATA_VINTAGE_CHECKED" == "") {
        global UNICEFDATA_VINTAGE_CHECKED 1
        cap findfile _unicefdata_indicators_metadata.yaml
        local _ud_rc = _rc
        local _ud_meta_fn = subinstr("`r(fn)'", "\", "/", .)
        local _ud_plus = subinstr("`plusdir'", "\", "/", .)
        if (`_ud_rc' == 0 & strpos(lower("`_ud_meta_fn'"), lower("`_ud_plus'")) == 1) {
            capture _unicefdata_setup, status
            if (_rc == 0 & "`r(refresh_needed)'" == "1") {
                local _ud_pkgv "`r(package_vintage)'"
                local _ud_instv = cond("`r(installed_vintage)'" == "", "an earlier release", "vintage `r(installed_vintage)'")
                di as text "unicefdata: the installed metadata is from `_ud_instv'; this package carries vintage `_ud_pkgv'. Updating it..."
                cap noi _unicefdata_setup, replace quiet
                if (_rc != 0) {
                    di as text "  (update failed - the installed metadata is kept; to retry:"
                    di as text "   _unicefdata_setup, replace)"
                }
                global UNICEFDATA_RDM_HEALED 1
            }
        }
    }

    * Self-heal a pre-RDM registry (once per session). The guard above only
    * fires while the metadata store is ABSENT, so an installed tree that
    * predates the RDM enrichment kept a registry with zero rdm_id links
    * through every upgrade - the manifests used to ship the stores as
    * ancillary f entries and net install never replaced them - and info()/
    * describe reported "No RDM metadata" for every indicator. The RDM-synced
    * registry carries rdm_synced_at in its _metadata header (first lines of
    * the file); a copy without it is a stale vintage worth replacing. The
    * refresh is best-effort: a failure degrades the RDM card, not the package.
    if ("$UNICEFDATA_RDM_HEALED" == "") {
        local _rdm_ok 0
        local _hn 0
        tempname _hfh
        capture file open `_hfh' using "`plusdir'_/_unicefdata_indicators.yaml", read text
        if (_rc == 0) {
            file read `_hfh' _hline
            while (r(eof) == 0 & `_hn' < 40 & `_rdm_ok' == 0) {
                if (strpos(`"`macval(_hline)'"', "rdm_synced_at:") > 0) local _rdm_ok 1
                local _hn = `_hn' + 1
                file read `_hfh' _hline
            }
            file close `_hfh'
        }
        if (`_rdm_ok' == 0) {
            * rdmonly, not the full setup: the guard above just proved the
            * core stores are present and healthy, so replacing all ~86 files
            * (clobbering user-synced metadata and the sync history) to cure a
            * 5-file deficiency was the wrong tool - the rdmfiles group is
            * exactly what is missing.
            di as text "unicefdata: the installed registry predates the RDM enrichment - refreshing the RDM stores..."
            capture _unicefdata_setup, rdmonly replace quiet
            local _heal_ok 0
            local _heal_src ""
            if (_rc == 0) {
                if (r(rdm_installed) != . & r(rdm_installed) > 0) local _heal_ok 1
                local _heal_src "`r(source)'"
            }
            if (`_heal_ok') {
                * Trust nothing: a pre-RDM SOURCE (a stale checkout on a
                * probed path, or an old mirror) copies "successfully" and
                * leaves the registry exactly as headerless as before.
                * Re-scan so the session reports the truth instead of
                * silently looping every session while claiming healed.
                local _rdm_ok2 0
                local _hn2 0
                tempname _hfh2
                capture file open `_hfh2' using "`plusdir'_/_unicefdata_indicators.yaml", read text
                if (_rc == 0) {
                    file read `_hfh2' _hline2
                    while (r(eof) == 0 & `_hn2' < 40 & `_rdm_ok2' == 0) {
                        if (strpos(`"`macval(_hline2)'"', "rdm_synced_at:") > 0) local _rdm_ok2 1
                        local _hn2 = `_hn2' + 1
                        file read `_hfh2' _hline2
                    }
                    file close `_hfh2'
                }
                if (`_rdm_ok2' == 0) {
                    di as text `"  (the refresh source (`_heal_src') is itself a pre-RDM vintage -"'
                    di as text `"   fetch from a current one: _unicefdata_setup, rdmonly replace from("<path-to>/stata/src"))"'
                }
            }
            else {
                di as text "  (refresh unavailable - info()/describe will show no RDM records;"
                di as text "   once online run: unicefdata, sync(rdm) - this check stays quiet for the rest of the session)"
            }
        }
        global UNICEFDATA_RDM_HEALED 1
    }
    * =========================================================================

    * =========================================================================
    * #### 2. Subcommand Routing ####
    * =========================================================================
    * Route to specialized handlers: flows, search, indicators, info, sync

    * Check for DESCRIBE subcommand (RDM reference metadata for one indicator)
    * Syntax: unicefdata describe, indicator(CODE)
    *             [saving(file.yaml|file.json) format(yaml|json) replace
    *              stamp generated_at(iso8601) verbose nodownload metapath()]
    * The export format follows the saving() extension (".json" -> JSON,
    * anything else -> YAML); format() overrides it.  Both encodings carry
    * identical keys and values.
    local _subcmd : word 1 of `0'
    local _subcmd = subinstr("`_subcmd'", ",", "", .)
    if (lower("`_subcmd'") == "describe") {
        * Strip the leading "describe" word, then parse the remainder with a
        * proper syntax statement (accepts abbreviations such as ind() and
        * forwards saving/nodownload/metapath to the helper)
        gettoken _descword 0 : 0, parse(" ,")
        capture syntax , INDicator(string) [SAVing(string) REPLACE VERbose     ///
                         NODOWNload METApath(string) STamp GENerated_at(string) ///
                         FORMAT(string)]
        if (_rc != 0) {
            di as error "describe requires the indicator() option"
            di as text "  Syntax: unicefdata describe, indicator(CODE) [saving(file.yaml|file.json) format(yaml|json) replace stamp generated_at(iso8601) verbose nodownload metapath()]"
            di as text "  Example: {stata unicefdata describe, indicator(CME_MRY0T4)}"
            error 198
        }

        _unicef_rdm_describe, indicator("`indicator'") `verbose' `nodownload'  ///
            metapath(`"`metapath'"') saving(`"`saving'"') `replace' `stamp'    ///
            generated_at(`"`generated_at'"') format(`"`format'"')

        * Preserve return values from helper
        return add
        exit
    }

    * Option-form sugar: unicefdata, describe(CODE) [verbose nodownload]
    * mirrors info(CODE) - live sessions reach for it by symmetry and used to
    * get the generic "specify indicator() or dataflow()" error. The
    * subcommand form above remains the full-featured path (saving() etc.).
    if (ustrregexm(`"`0'"', "(^|[\s,])describe\(\s*([A-Za-z0-9_.-]+)\s*\)")) {
        local _desc_code = ustrregexs(2)
        local _0scan_d = ustrregexra(`"`0'"', "\([^)]*\)", "()")

        * Options the sugar cannot honor must refuse loudly - a silently
        * dropped saving() reads as an export that never happened (Copilot
        * review on #173). The subcommand form supports them all.
        if (ustrregexm(`"`0'"', "(^|[\s,])(saving|format|metapath|generated_at)\(") | ///
            ustrregexm(`"`_0scan_d'"', "(^|[\s,])(stamp|replace)([\s,]|$)")) {
            di as error "describe(CODE) supports only verbose and nodownload"
            di as error `"  for saving()/format()/stamp/generated_at()/metapath()/replace use: unicefdata describe, indicator(`_desc_code') ..."'
            error 198
        }

        local _desc_opts ""
        foreach _opt in verbose nodownload {
            if (ustrregexm(`"`_0scan_d'"', "(^|[\s,])`_opt'([\s,]|$)")) local _desc_opts "`_desc_opts' `_opt'"
        }
        _unicef_rdm_describe, indicator("`_desc_code'") `_desc_opts'

        * Preserve return values from helper
        return add
        exit
    }

    * Check for RDMRECORD subcommand (RAW RDM record download - export path A)
    * Syntax: unicefdata rdmrecord, indicator(CODE) saving(f.json|f.yaml)
    *             [replace format(json|yaml)]
    * This is "what RDM says": the live upstream record, verbatim.  Distinct
    * from "unicefdata describe, saving()" (path B, "what unicefData knows"):
    * the offline, normalised, vintage-stamped indicator card.  See
    * internal/RDM_INTEGRATION_ROADMAP.md, "Two distinct export paths".
    if (lower("`_subcmd'") == "rdmrecord" | lower("`_subcmd'") == "rdmjson") {
        gettoken _rdmword 0 : 0, parse(" ,")
        capture syntax , INDicator(string) [SAVing(string) REPLACE             ///
                         FORMAT(string) FROM(string) VERbose]
        if (_rc != 0) {
            di as error "rdmrecord requires the indicator() option"
            di as text "  Syntax: unicefdata rdmrecord, indicator(CODE) [saving(file.json|file.yaml) format(json|yaml) replace verbose]"
            di as text "  Example: {stata unicefdata rdmrecord, indicator(CME_MRY0T4) saving(CME_MRY0T4.json) replace}"
            error 198
        }

        _unicef_rdm_record, indicator("`indicator'") saving(`"`saving'"')      ///
            `replace' format(`"`format'"') from(`"`from'"') `verbose'

        * Preserve return values from helper
        return add
        exit
    }

    * Check for SEARCH subcommand over the indicator card store
    * Syntax: unicefdata search, [text() type() sdg() flags() sector()
    *                             custodian() tag() limit() metapath()]
    * (the older option form "unicefdata, search(keyword)" still routes to the
    *  code/name/dataflow search further below - this is the richer surface)
    if (lower("`_subcmd'") == "search") {
        gettoken _searchword 0 : 0, parse(" ,")
        capture syntax [, TEXT(string) TYPE(string) SDG(string) FLAGS(string)  ///
                          SECTOR(string) CUSTodian(string) TAG(string)         ///
                          DATAflow(string)                                     ///
                          Limit(integer 20) METApath(string) VERbose]
        * KEEP THIS IN STEP WITH _unicef_card_search.ado's own default. The
        * front door always forwards limit(), so the helper's default is never
        * reached through "unicefdata search" - it was 20 there and 50 here,
        * and the 50 silently won.
        if (_rc != 0) {
            di as error "invalid search options"
            di as text "  Syntax: unicefdata search, [text(string) type(string) sdg(string) flags(string) sector(string) custodian(string) tag(string) dataflow(string) limit(#) metapath(string) verbose]"
            di as text "  Accepted spellings (capitals mark the shortest abbreviation that works;"
            di as text "  the rest must be spelled in full):"
            di as text "    text() type() sdg() flags() sector() tag()"
            di as text "    {bf:cust}odian()  {bf:data}flow()  {bf:l}imit(#)  {bf:meta}path()  {bf:ver}bose"
            di as text "  limit(0) means no cap (same as Python limit=0)"
            di as text "  Example: {stata unicefdata search, text(stunting) flags(sowc)}"
            di as text "  Example: {stata unicefdata search, dataflow(CME) sdg(3)}"
            error 198
        }

        _unicef_card_search, text(`"`text'"') type(`"`type'"') sdg(`"`sdg'"')  ///
            flags(`"`flags'"') sector(`"`sector'"')                            ///
            custodian(`"`custodian'"') tag(`"`tag'"')                          ///
            dataflow(`"`dataflow'"') limit(`limit')                            ///
            metapath(`"`metapath'"') `verbose'

        * Preserve return values from helper
        return add
        exit
    }

    * Check for SECTORS view (the level above the indicator: which sectors
    * have indicators, and how many).  Routed here, beside flows, because the
    * help documents it as an option-form view like flows and indicators() -
    * a view that is not routed is unreachable by the spelling the help gives.
    *
    * MATCHED OUTSIDE PARENTHESES ONLY. A bare strpos would also fire on a
    * value that happens to contain the word - info(X_SECTORS), text(sectors) -
    * and this check runs before info() is routed, so it would swallow them.
    * Blanking parenthesised content first is the same guard the describe(CODE)
    * sugar uses above.
    local _0scan_s = ustrregexra(`"`0'"', "\([^)]*\)", "()")
    if (ustrregexm(`"`_0scan_s'"', "(^|[\s,])sectors([\s,]|$)")) {
        local _sec_meta ""
        if (ustrregexm(`"`0'"', "metapath\(\s*([^)]*)\s*\)")) {
            local _sec_meta = ustrregexs(1)
        }
        _unicef_list_sectors, metapath(`"`_sec_meta'"')
        return add
        exit
    }

    * Check for FLOWS/DATAFLOWS subcommand (list available dataflows with counts)
    * Accept both "flows" and "dataflows" for user convenience
    if (strpos(`"`0'"', "flows") > 0 | strpos(`"`0'"', "dataflows") > 0) {
        * Don't match "dataflow(" which is the filter option
        if (strpos(`"`0'"', "dataflow(") == 0) {
            local has_detail = (strpos(`"`0'"', "detail") > 0)
            local has_verbose = (strpos(`"`0'"', "verbose") > 0)
            local has_dups = (strpos(`"`0'"', "dups") > 0)
            local has_showtier2 = (strpos(lower(`"`0'"'), "showtier2") > 0)
            local has_showtier3 = (strpos(lower(`"`0'"'), "showtier3") > 0)
            local has_showall = (strpos(lower(`"`0'"'), "showall") > 0)
            local has_showlegacy = (strpos(lower(`"`0'"'), "showlegacy") > 0)
            local opts ""
            if (`has_detail') local opts "`opts' detail"
            if (`has_verbose') local opts "`opts' verbose"
            if (`has_dups') local opts "`opts' dups"
            if (`has_showtier2') local opts "`opts' showtier2"
            if (`has_showtier3' | `has_showlegacy') local opts "`opts' showtier3"
            if (`has_showall') local opts "`opts' showall"
            local opts = strtrim("`opts'")
            if ("`opts'" != "") {
                _unicef_list_dataflows, `opts'
            }
            else {
                _unicef_list_dataflows
            }
            * Pass on r(n_dataflows), r(dataflow_ids), ... (#259)
            return add
            exit
        }
    }
    
    * Check for SEARCH subcommand
    if (strpos(`"`0'"', "search(") > 0) {
        * Extract search keyword
        local search_start = strpos(`"`0'"', "search(") + 7
        local search_end = strpos(substr("`0'", `search_start', .), ")") + `search_start' - 2
        local search_keyword = substr("`0'", `search_start', `search_end' - `search_start' + 1)
        
        * Extract other options
        local remaining = subinstr("`0'", "search(`search_keyword')", "", 1)
        local remaining = subinstr("`remaining'", ",", "", 1)
        
        * Check for limit option
        local limit_val = 20
        if (strpos("`remaining'", "limit(") > 0) {
            local limit_start = strpos("`remaining'", "limit(") + 6
            local limit_end = strpos(substr("`remaining'", `limit_start', .), ")") + `limit_start' - 2
            local limit_val = substr("`remaining'", `limit_start', `limit_end' - `limit_start' + 1)
        }
        
        * Check for dataflow filter option
        local dataflow_filter = ""
        if (strpos("`remaining'", "dataflow(") > 0) {
            local df_start = strpos("`remaining'", "dataflow(") + 9
            local df_end = strpos(substr("`remaining'", `df_start', .), ")") + `df_start' - 2
            local dataflow_filter = substr("`remaining'", `df_start', `df_end' - `df_start' + 1)
        }
        
        * Check for category option (search by category instead of dataflow)
        local has_category = (strpos("`remaining'", "category") > 0)
        
        * Check for tier filter options
        local has_showtier2 = (strpos(lower("`remaining'"), "showtier2") > 0)
        local has_showtier3 = (strpos(lower("`remaining'"), "showtier3") > 0)
        local has_showall = (strpos(lower("`remaining'"), "showall") > 0)
        local has_showorphans = (strpos(lower("`remaining'"), "showorphan") > 0)
        local has_showlegacy = (strpos(lower("`remaining'"), "showlegacy") > 0)
        local has_byflow = (strpos(lower("`remaining'"), "byflow") > 0)
        local has_nocache = (strpos(lower("`remaining'"), "nocache") > 0)
        local has_clear = (strpos(lower("`remaining'"), "clear") > 0)

        * Build options string
        local search_opts = ""
        if ("`dataflow_filter'" != "") {
            local search_opts "`search_opts' dataflow(`dataflow_filter')"
        }
        if (`has_category') {
            local search_opts "`search_opts' category"
        }
        if (`has_showtier2') {
            local search_opts "`search_opts' showtier2"
        }
        if (`has_showtier3' | `has_showlegacy') {
            local search_opts "`search_opts' showtier3"
        }
        if (`has_showall') {
            local search_opts "`search_opts' showall"
        }
        if (`has_showorphans') {
            local search_opts "`search_opts' showorphans"
        }
        if (`has_byflow') {
            local search_opts "`search_opts' byflow"
        }
        if (`has_nocache') {
            local search_opts "`search_opts' nocache"
        }
        if (`has_clear') {
            local search_opts "`search_opts' clear"
        }
        local search_opts = strtrim("`search_opts'")
        
        if ("`search_opts'" != "") {
            _unicef_search_indicators, keyword("`search_keyword'") limit(`limit_val') `search_opts'
        }
        else {
            _unicef_search_indicators, keyword("`search_keyword'") limit(`limit_val')
        }
        
        * Preserve return values from helper
        return add
        exit
    }
    
    * Check for INDICATORS subcommand (list indicators in a dataflow)
    if (strpos(`"`0'"', "indicators(") > 0) {
        * Extract dataflow
        local ind_start = strpos(`"`0'"', "indicators(") + 11
        local ind_end = strpos(substr("`0'", `ind_start', .), ")") + `ind_start' - 2
        local ind_dataflow = substr("`0'", `ind_start', `ind_end' - `ind_start' + 1)
        
        * Check for verbose option
        local has_verbose = (strpos(`"`0'"', "verbose") > 0)
        
        * Check for tier filter options
        local has_showtier2 = (strpos(lower(`"`0'"'), "showtier2") > 0)
        local has_showtier3 = (strpos(lower(`"`0'"'), "showtier3") > 0)
        local has_showall = (strpos(lower(`"`0'"'), "showall") > 0)
        local has_showorphans = (strpos(lower(`"`0'"'), "showorphan") > 0)
        local has_showlegacy = (strpos(lower(`"`0'"'), "showlegacy") > 0)
        
        * Build options string
        local ind_opts = ""
        if (`has_verbose') local ind_opts "`ind_opts' verbose"
        if (`has_showtier2') local ind_opts "`ind_opts' showtier2"
        if (`has_showtier3' | `has_showlegacy') local ind_opts "`ind_opts' showtier3"
        if (`has_showall') local ind_opts "`ind_opts' showall"
        if (`has_showorphans') local ind_opts "`ind_opts' showorphans"
        local ind_opts = strtrim("`ind_opts'")
        
        if ("`ind_opts'" == "") {
            _unicef_list_indicators, dataflow("`ind_dataflow'")
        }
        else {
            _unicef_list_indicators, dataflow("`ind_dataflow'") `ind_opts'
        }
        
        * Preserve return values from helper
        return add
        exit
    }
    
    * Check for INFO subcommand (get indicator details)
    if (strpos(`"`0'"', "info(") > 0) {
        * Extract indicator code
        local info_start = strpos(`"`0'"', "info(") + 5
        local info_end = strpos(substr("`0'", `info_start', .), ")") + `info_start' - 2
        local info_indicator = substr("`0'", `info_start', `info_end' - `info_start' + 1)
        
        * Check if verbose option was specified
        local verbose_opt ""
        if (strpos(lower(`"`0'"'), "verbose") > 0) {
            local verbose_opt "verbose"
        }

        * Check if fullmetadata option was specified (min abbreviation fullm)
        local fullmeta_opt ""
        if (strpos(lower(`"`0'"'), "fullm") > 0) {
            local fullmeta_opt "fullmetadata"
        }

        _unicef_indicator_info, indicator("`info_indicator'") `verbose_opt' `fullmeta_opt'

        * Preserve return values from helper (the info r() set is documented in
        * unicefdata.sthlp "Stored results" but was previously dropped here)
        return add
        exit
    }
    
    * Check for DATAFLOW INFO subcommand (get dataflow schema details)
    * Accept both "dataflow(X)" and "dataflows(X)" syntax
    local has_df_param = (strpos(`"`0'"', ", dataflow(") > 0 | strpos(`"`0'"', ", dataflows(") > 0)
    if (`has_df_param' & strpos(`"`0'"', "indicator") == 0 & strpos(`"`0'"', "search") == 0) {
        * Extract dataflow code - this is for "unicefdata, dataflow(X)" without indicator()
        * Handle both dataflow( and dataflows( syntax
        local df_start = strpos(`"`0'"', "dataflow(") + 9
        if (strpos(`"`0'"', "dataflows(") > 0) {
            local df_start = strpos(`"`0'"', "dataflows(") + 10
        }
        local df_end = strpos(substr("`0'", `df_start', .), ")") + `df_start' - 2
        local df_code = substr("`0'", `df_start', `df_end' - `df_start' + 1)
        
        * Check if this looks like a discovery command (no countries, no indicator)
        * If countries are present, it's a data retrieval command, not discovery
        if (strpos(`"`0'"', "countr") == 0) {
            * Check if verbose option was specified
            local verbose_opt ""
            if (strpos(lower(`"`0'"'), "verbose") > 0) {
                local verbose_opt "verbose"
            }
            
            _unicef_dataflow_info, dataflow("`df_code'") `verbose_opt'
            
            * Pass through return values
            return add
            exit
        }
    }
    
    * Check for CLEARCACHE subcommand (drop in-memory cached frames)
    if (strpos(lower(`"`0'"'), "clearcache") > 0) {
        local cleared 0

        * 1. Drop indicator-to-dataflow metadata frame (from _get_dataflow_direct.ado)
        capture frame drop _unicef_meta_cache
        if _rc == 0 {
            local ++cleared
            noi di as text "  Cleared: _unicef_meta_cache (indicator-to-dataflow mappings)"
        }

        * 2. Drop discovery indicators cache frame
        capture frame drop _unicef_indicators
        if _rc == 0 {
            local ++cleared
            noi di as text "  Cleared: _unicef_indicators (discovery search cache)"
        }

        * 3. Drop any yaml_* frames (from yaml.ado)
        capture quietly frames dir
        local all_frames `r(frames)'
        foreach fr of local all_frames {
            if (substr("`fr'", 1, 5) == "yaml_") {
                capture frame drop `fr'
                if _rc == 0 {
                    local ++cleared
                    noi di as text "  Cleared: `fr'"
                }
            }
        }

        * 4. Summary
        if (`cleared' > 0) {
            noi di as result "  Cleared `cleared' cached frame(s)"
        }
        else {
            noi di as text "  No cached frames found (cache was already empty)"
        }
        exit
    }

    * Check for SYNC subcommand (route to unicefdata_sync).
    * Two-surface matching. The sync(target) FORM is matched on the raw line,
    * where the parenthesis must be adjacent (spaces and an empty target are
    * tolerated: sync(), sync( all )). The BARE word is matched on a copy of
    * the line with parenthesized option VALUES blanked out - the old strpos()
    * scan hijacked any line containing the letters "sync" (search(sync)), a
    * raw word-boundary scan still hijacked values like note(please sync
    * later), and both read "force" inside "forcepython".
    local _0scan = ustrregexra(`"`0'"', "\([^)]*\)", "()")
    local _sync_form = ustrregexm(`"`0'"', "(^|[\s,])sync\(\s*([a-zA-Z]*)\s*\)")
    local _sync_tgt ""
    if (`_sync_form') local _sync_tgt = strtrim(ustrregexs(2))
    local _sync_bare = ustrregexm(`"`_0scan'"', "(^|[\s,])sync(\(\))?([\s,]|$)")
    if (`_sync_form' | `_sync_bare') {
        local sync_target "`_sync_tgt'"
        if ("`sync_target'" == "") local sync_target "all"

        * enrichdataflows/fallbacksequences ride along: they are modifier
        * options of unicefdata_sync, but the old pass-through dispatcher
        * accepted them as targets and scripts exist that rely on that.
        local _valid_targets "all dataflows codelists countries regions indicators history rdm aggregates enrichdataflows fallbacksequences"
        if (strpos(" `_valid_targets' ", " `sync_target' ") == 0) {
            di as error "sync(`sync_target') is not a valid target"
            di as error "  valid targets: `_valid_targets'"
            error 198
        }

        * path()/suffix() are honored only by the standalone command; refuse
        * loudly rather than silently syncing into the wrong directory.
        if (ustrregexm(`"`0'"', "(^|[\s,])(path|suffix)\(")) {
            di as error "path()/suffix() are not supported through unicefdata, sync() - call unicefdata_sync directly"
            error 198
        }

        local sync_opts ""
        foreach _opt in verbose force forcepython forcestata {
            if (ustrregexm(`"`_0scan'"', "(^|[\s,])`_opt'([\s,]|$)")) local sync_opts "`sync_opts' `_opt'"
        }

        * from() (sync(aggregates) only) is forwarded, never dropped: before
        * this, sync(aggregates) from(<checkout>) silently fetched public main.
        * Any other target refuses it, as unicefdata_sync itself does.
        * Detected on the blanked copy, extracted with -syntax- (not a
        * regex), so compound quotes and paths with parentheses survive.
        if (ustrregexm(`"`_0scan'"', "(^|[\s,])from\(")) {
            if ("`sync_target'" != "aggregates") {
                di as error "from() applies only to sync(aggregates)"
                error 198
            }
            capture _unicefdata_sync_from `0'
            local _sync_from `"`r(from)'"'
            if (_rc | `"`_sync_from'"' == "") {
                di as error "sync(aggregates): from() was given but no source could be read from it"
                di as error `"  e.g. unicefdata, sync(aggregates) from("C:/path/to/stata/src")"'
                error 198
            }
            local sync_opts `"`sync_opts' from(`"`_sync_from'"')"'
        }

        * Route to unicefdata_sync, forwarding its r() (e.g. sync(aggregates)'s
        * r(total_aggregates)) as the other subcommand dispatchers do;
        * unicefdata is r-class, so without return add they are dropped.
        unicefdata_sync, `sync_target' `sync_opts'
        return add
        exit
    }

    * Check for AGGREGATES subcommand (country <-> aggregate memberships from
    * the shipped Country-and-Region-Metadata store; offline)
    * Syntax: unicefdata aggregates, list [agency() type()] [clear]
    *         unicefdata aggregates, country(ISO3) [agency() type()] [clear]
    *         unicefdata aggregates, members(CODE) [clear]
    * Mirrors Python list_aggregates() / country_aggregates() /
    * aggregate_members() and R unicefListAggregates() / unicefCountryAggregates()
    * / unicefAggregateMembers(). `clear' replaces the data in memory with the
    * same columns those return; without it the result is displayed and r() set.
    if (lower("`_subcmd'") == "aggregates" | lower("`_subcmd'") == "aggregate") {
        gettoken _aggword 0 : 0, parse(" ,")
        capture syntax [, LIST COUNTry(string) MEMBERS(string) AGENCY(string)  ///
                          TYPE(string) CLEAR METApath(string) VERbose]
        if (_rc != 0) {
            di as error "invalid aggregates options"
            di as text "  Syntax: unicefdata aggregates, list [agency(string) type(string)] [clear]"
            di as text "          unicefdata aggregates, country(ISO3) [agency(string) type(string)] [clear]"
            di as text "          unicefdata aggregates, members(CODE) [clear]"
            di as text "  Example: {stata unicefdata aggregates, members(UNICEF_LAC)}"
            di as text "  Example: {stata unicefdata aggregates, country(BRA)}"
            di as text "  Example: {stata unicefdata aggregates, list agency(UNICEF)}"
            error 198
        }
        if ("`list'" == "" & "`country'" == "" & "`members'" == "") local list "list"

        _unicef_aggregates, `list' country(`"`country'"') members(`"`members'"') ///
            agency(`"`agency'"') type(`"`type'"') `clear' metapath(`"`metapath'"') `verbose'

        * Preserve return values from helper
        return add
        exit
    }

    * =========================================================================
    * #### 3. Main Syntax Definition ####
    * =========================================================================
    * Parse command options for data retrieval

    * The options as typed: a request with years that finds nothing is run
    * once more with diagnose (see "Years with no data" below).
    local _cmdline `"`0'"'

    syntax                                          ///
                 [,                                 ///
                        SEARCH(string)              /// Search indicators by keyword (discovery)
                        INDICATOR(string)           /// Indicator code(s)
                        DATAFLOW(string)            /// SDMX dataflow ID
                        COUNTries(string)           /// ISO3 country codes
                        YEAR(string)                /// Year(s): single, range (2015:2023), or list (2015,2018,2020)
                        CIRCA                       /// Find closest available year
                        FILTERvector(string)        /// Pre-constructed SDMX filter key (alternative to individual filters)
                        SEX(string)                 /// Sex: _T, F, M, ALL
                        AGE(string)                 /// Age group filter
                        WEALTH(string)              /// Wealth quintile filter
                        /// NOTE: wealth_quintile() is NOT declared here. Stata cannot bind
                        /// an all-caps option name containing an underscore, so
                        /// WEALTH_QUINTILE(string) silently bound nothing while the `*'
                        /// catch-all below swallowed the user's value. It is parsed out
                        /// of `options' by hand instead - see "Handle option aliases".
                        RESIDENCE(string)           /// Residence: _T, U, R (URBAN, RURAL, TOTAL accepted)
                        MATERNAL_edu(string)        /// Maternal education filter
                        EDUCATION_level(string)     /// Education-level filter (EDUCATION_LEVEL dimension - distinct from maternal_edu)
                        DISABILITY(string)          /// Disability-status filter (DISABILITY_STATUS: _T, PD, PWD)
                        LONG                        /// Long format (default)
                        WIDE                        /// Wide format - years as columns (Stata reshape, #278)
                        WIDE_indicators             /// Wide format with indicators as columns
                        WIDE_dimensions(string)     /// Wide format pivoting the named dimension(s) of the result (#476)
                        WIDE_attributes(string)     /// Deprecated alias of wide_dimensions()
                        ATTRIBUTES(string)          /// Attributes to keep for wide_indicators (_T _M _F _Q1 etc., or ALL)
                        LATEST                      /// Most recent value only
                        MRV(integer 0)              /// N most recent values
                        DROPNA                      /// Drop missing values
                        SIMPLIFY                    /// Essential columns only
                        noSPARSE                    /// Keep all standard columns (default: sparse)
                        RAW                         /// Raw SDMX output
                        ADDmeta(string)             /// Add metadata columns (region, income_group)
                        VERSION(string)             /// SDMX version
                        LABELS(string)              /// Column labels: id (default), both, none
                        METAdata(string)            /// Column selection: light (critical columns, default), full (all columns)
                        PAGE_size(integer 100000)   /// Rows per request
                        MAX_retries(integer 3)      /// Retry attempts
                        CLEAR                       /// Replace data in memory
                        VERBOSE                     /// Show progress
                        VALIDATE                    /// Validate inputs against codelists
                        noFALLBACK                  /// fallback (default): try alternative dataflows on 404; nofallback: do not
                        NOFILTER                    /// Fetch ALL disaggregations (50-100x more data)
                        NOMETAdata                  /// Show brief summary instead of full metadata
                        NOERROR                     /// Undocumented: suppress printed error messages
                        SUBNATIONAL                 /// Enable access to subnational dataflows
                        DEBUG                       /// Enable maximum debugging output
                        TRACE                       /// Enable Stata trace on network calls
                        FROMFILE(string)            /// Load from CSV file (skip API) for CI testing
                        TOFILE(string)              /// Save API response to CSV for test fixtures
                        SHOWTIER2                   /// Include Tier 2 indicators (officially defined, no data)
                        SHOWTIER3                   /// Include Tier 3 indicators (legacy/undocumented)
                        SHOWALL                     /// Include all tiers (1-3)
                        SHOWORphans                 /// Include orphan indicators (not mapped to dataflows)
                        SHOWLEGacy                  /// Alias for showtier3
                        noCHAR                      /// Suppress char metadata on dataset/variables
                        noRDMmeta                   /// Suppress default RDM metadata display + rdm_* dataset chars
                        FULLmetadata                /// Show ALL paragraphs of the long-form RDM sections (default: first paragraph)
                        DIAGNOSE                    /// Classify empty results: fetch without year filter, set r(query_status)
                        KEEPDUPlicates              /// Keep exact duplicate observations (dropped by default)
                        YEARRETRY                   /// Internal: the rerun for years with no data (writes no tofile())
                        *                           /// Legacy options
                 ]

    quietly {

        * =====================================================================
        * #### 4. Option Normalization ####
        * =====================================================================
        * Validate inputs, handle aliases, set defaults

                 * Allow caller to suppress printed error messages (undocumented)
                 local noerror_flag 0
                 if ("`noerror'" != "") local noerror_flag 1

        * RDM reference metadata is ON by default; the noRDMmeta option
        * (syntax no-option: local rdmmeta holds "nordmmeta" when given)
        * suppresses both the compact display block (12d) and the rdm_*
        * dataset chars (12c).  nochar suppresses the chars only.
        local nordmmeta "`rdmmeta'"
        *-----------------------------------------------------------------------
        * Validate filter options: cannot specify both filtervector() AND individual filters
        *-----------------------------------------------------------------------
        if ("`filtervector'" != "") {
            if ("`sex'" != "" | "`age'" != "" | "`wealth'" != "" | "`residence'" != "" | "`maternal_edu'" != "") {
                if (`noerror_flag' == 0) {
                    noi di as error "Cannot specify both {bf:filtervector()} and individual filters (sex, age, wealth, residence, maternal_edu)"
                    noi di as text ""
                    noi di as text "{bf:Choose one approach:}"
                    noi di as text "  {bf:Option 1:} Use individual filters (default, flexible for common cases)"
                    noi di as text "    {stata unicefdata, indicator(CME_MRY0T4) sex(M) age(ALL) clear}"
                    noi di as text ""
                    noi di as text "  {bf:Option 2:} Use pre-constructed SDMX filter key (advanced, for custom dataflows)"
                    noi di as text "    {stata unicefdata, indicator(CME_MRY0T4) filtervector(\".INDICATOR..M\") clear}"
                    noi di as text ""
                }
                error 198
            }
        }
        *-----------------------------------------------------------------------
        * Conflicting output formats: refuse before downloading anything. The
        * same checks in section 11 ran only after the fetch, so `wide
        * wide_indicators' downloaded a whole dataflow (67,210 rows for CME)
        * before saying the options cannot be combined. Only here since plan
        * step W3: section 11 keeps the attributes() check alone.
        *-----------------------------------------------------------------------
        * wide_attributes without a dimension pivots every dimension with more
        * than one value (the help's examples write it so). The option is
        * wide_attributes(string): the bare form reaches the legacy options
        * (*), not wide_attributes, and the data came back long, with no
        * word. Read it from the command line: a word wide_a ...
        * wide_attributes with no "(" after it.
        local _wbare "(^|[ ,])wide_a(t(t(r(i(b(u(t(e(s)?)?)?)?)?)?)?)?)?(?![a-z0-9_]|\s*\()"
        if ("`wide_attributes'" == "" & ustrregexm(lower(`"`0'"'), "`_wbare'")) {
            local wide_attributes "all"
        }
        * The wide formats (plan step W3; #476). _wfmt: the one asked for
        * (wide, wide_indicators, wide_dimensions); _wpivot: the dimensions
        * wide_dimensions() pivots, by their canonical names. wide_attributes()
        * is its deprecated alias; bare wide_attributes pivots every dimension
        * with more than one value (its documented use: sex(ALL)
        * wide_attributes). wide_dimensions with no dimension cannot pivot.
        * All refused here, before any request, as Python and R refuse them.
        if ("`wide_dimensions'" == "" & ustrregexm(lower(`"`0'"'), "(^|[ ,])wide_d[a-z]*\s*(\(\s*\))?(\s|,|$)")) {
            noi di as error "wide_dimensions() needs the dimension(s) to turn into columns, e.g. wide_dimensions(sex) or wide_dimensions(sex wealth)."
            error 198
        }
        * wide_attributes() with nothing in it: the option is empty, as when
        * it is not given, and the data came back long with no word
        if ("`wide_attributes'" == "" & ustrregexm(lower(`"`0'"'), "(^|[ ,])wide_a[a-z]*\s*\(\s*\)")) {
            noi di as error "wide_attributes() needs the dimension(s) to turn into columns, e.g. wide_attributes(sex); bare wide_attributes pivots every dimension with more than one value."
            error 198
        }
        if ("`wide_dimensions'" != "" & "`wide_attributes'" != "") {
            noi di as error "wide_attributes() is an alias of wide_dimensions(): give one of them."
            error 198
        }
        if ("`wide_attributes'" != "") local wide_dimensions "`wide_attributes'"
        local _wfmt ""
        local _wn 0
        foreach _wo in wide wide_indicators wide_dimensions {
            if ("``_wo''" != "") {
                local ++_wn
                local _wfmt "`_wo'"
            }
        }
        if (`_wn' > 1) {
            noi di as error "Error: wide, wide_indicators and wide_dimensions() cannot be combined."
            noi di as error "Choose one of wide, wide_indicators, wide_dimensions()."
            error 198
        }
        * An option that reads as a format and is none (wide_sex, wide_dims(),
        * ...): Python and R refuse an unknown format; here it fell into the
        * legacy options (*) and was ignored. The formats and the alias are
        * options of their own, so what reaches `options' is none of them,
        * but for the bare wide_attributes, read above.
        local _wopts = ustrregexra(lower(`"`options'"'), "`_wbare'", " ")
        if (ustrregexm(`"`_wopts'"', "(^|[ ,])(wide[a-z0-9_]*)")) {
            local _wbad = ustrregexs(2)
            noi di as error "`_wbad' is not a format: use wide, wide_indicators or wide_dimensions()."
            error 198
        }
        local _wpivot ""
        if ("`_wfmt'" == "wide_dimensions") {
            _unicef_pivot_wide, format(wide_dimensions) pivot(`wide_dimensions') checkonly
            local _wpivot "`r(pivot)'"
        }
        *-----------------------------------------------------------------------
        * Validate inputs
        *-----------------------------------------------------------------------
        * Preserve the requested indicator list for later formatting steps
        local indicator_requested `indicator'
        
        * Check for bulk download request (indicator(all) OR dataflow without indicator)
        local bulk_download = 0
        
        * Case 1: Explicit indicator(all)
        if (lower("`indicator'") == "all") {
            local bulk_download = 1
            if ("`dataflow'" == "") {
                if (`noerror_flag' == 0) {
                    noi di as err "indicator(all) requires dataflow() to be specified."
                    noi di as text ""
                    noi di as text "{bf:Bulk download examples:}"
                    noi di as text "  {stata unicefdata, dataflow(CME) indicator(all) clear}                  " as text "- Download all CME indicators"
                    noi di as text "  {stata unicefdata, dataflow(NUTRITION) indicator(all) countries(ETH) clear} " as text "- All nutrition data for Ethiopia"
                    noi di as text "  {stata unicefdata, dataflow(EDUCATION) indicator(all) sex(M) clear}      " as text "- All education data for males"
                    noi di as text ""
                    noi di as text "{bf:Performance tip:} Bulk downloads are faster when fetching multiple indicators from same dataflow."
                }
                return scalar success = 0
                return scalar successcode = 198
                error 198
            }
            if ("`verbose'" != "") {
                noi di as text "{bf:Bulk download mode:} Fetching all indicators from dataflow `dataflow'"
            }
        }
        
        * Case 2: Dataflow specified without indicator (implicit bulk download)
        else if ("`indicator'" == "" & "`dataflow'" != "") {
            local bulk_download = 1
            local indicator "all"
            * Warn user about bulk download
            if (`noerror_flag' == 0) {
                noi di as text "{bf:Note:} No indicator specified - bulk download mode activated."
                noi di as text "         Fetching {bf:all} indicators from dataflow `dataflow'."
                noi di as text "         This may take longer than a single indicator request."
                if ("`verbose'" == "") {
                    noi di as text "         Use {bf:verbose} option to see download progress."
                }
                noi di as text ""
            }
        }
        
        * Only 4-digit years: 2020, 2015:2023 or 2015,2018,2020. Anything
        * else (year(99), year(2010 2020)) was sent on and refused by
        * get_sdmx with r(198), which the rerun for years with no data below
        * would have answered as year_beyond_range. (#201 review.) Checked
        * before the dataflow() probe below, so a malformed year sends no
        * request. (#203 review.)
        if ("`year'" != "") {
            local _ychk = subinstr("`year'", " ", "", .)
            if (!ustrregexm("`_ychk'", "^[0-9]{4}(:[0-9]{4}|(,[0-9]{4})*)$")) {
                if (`noerror_flag' == 0) {
                    noi di as err "year() takes 4-digit years: 2020, 2015:2023 or 2015,2018,2020 (got: `year')."
                }
                return scalar success = 0
                return scalar successcode = 198
                exit 198
            }
        }

        * A dataflow() the warehouse does not have is an error, r(677), as
        * in Python (SDMXNotFoundError) and R (unicef_not_found). It was
        * ignored: the fallbacks ran and returned another dataflow's data.
        if ("`dataflow'" != "" & "`fromfile'" == "") {
            foreach _dfx of local dataflow {
                _unicef_dataflow_exists `=upper("`_dfx'")'
                if (r(exists) == 0) {
                    if (`noerror_flag' == 0) {
                        noi di as err "Not Found (404): Dataflow '`_dfx'' does not exist. List the dataflows with: unicefdata, flows"
                    }
                    return scalar success = 0
                    return scalar successcode = 677
                    return local fail_message "Not Found (404): Dataflow '`_dfx'' does not exist"
                    if (`noerror_flag' == 0) exit 677
                    exit
                }
            }
        }

        if ("`indicator'" == "" ) & ("`dataflow'" == "") {
            if (`noerror_flag' == 0) {
                noi di as err "Either indicator() or dataflow() must be specified."
                noi di as text ""
                noi di as text "{bf:Discovery commands:}"
                noi di as text "  {stata unicefdata, flows}                     " as text "- List available dataflows"
                noi di as text "  {stata unicefdata, search(mortality)}         " as text "- Search indicators by keyword"
                noi di as text "  {stata unicefdata, search(edu) dataflow(EDUCATION)} " as text "- Search within a dataflow"
                noi di as text "  {stata unicefdata, indicators(CME)}           " as text "- List indicators in a dataflow"
                noi di as text "  {stata unicefdata, info(CME_MRY0T4)}          " as text "- Get indicator details"
                noi di as text "  {stata unicefdata describe, indicator(CME_MRY0T4)} " as text "- Full RDM reference record"
                noi di as text ""
                noi di as text "{bf:Data retrieval examples:}"
                noi di as text "  {stata unicefdata, indicator(CME_MRY0T4) clear}"
                noi di as text "  {stata unicefdata, indicator(CME_MRY0T4) countries(BRA) clear}"
                noi di as text "  {stata unicefdata, indicator(all) dataflow(NUTRITION) clear}"
                noi di as text ""
                noi di as text "{bf:Help:}"
                noi di as text "  {stata help unicefdata}                       " as text "- Full documentation"
            }
            return scalar success = 0
            return scalar successcode = 198
            return local fail_message "Missing indicator() or dataflow()"
            if (`noerror_flag' == 0) exit 198
            exit
        }
        
        if ("`clear'" == "") {
            if (_N > 0) {
                if (`noerror_flag' == 0) noi di as err "You must start with an empty dataset; or enable the clear option."
                return scalar success = 0
                return scalar successcode = 4
                return local fail_message "Existing dataset in memory; use clear option"
                if (`noerror_flag' == 0) exit 4
                exit
            }
        }
        
        *-----------------------------------------------------------------------
        * Auto-detect dataflow from indicator (needed for schema-aware filters)
        *-----------------------------------------------------------------------
        
        * First try to find metadata location
        local metadata_path ""
        
        * Check if metadata helper is available. findfile, not which: which
        * sets no r(fn), so the path was always empty and the metadata came
        * from PLUS even when a source checkout was first on the adopath
        * (#227: a June 2026 PLUS copy without ED_FLS_NUM_ITEMS).
        capture findfile _unicef_list_dataflows.ado
        if (_rc == 0) {
            local ado_path "`r(fn)'"
            * Extract directory containing the helper ado file
            local ado_dir = subinstr("`ado_path'", "\", "/", .)
            local ado_dir = subinstr("`ado_dir'", "_unicef_list_dataflows.ado", "", .)
            local metadata_path "`ado_dir'"
        }
        
        * Fallback to PLUS directory _/
        if ("`metadata_path'" == "") | (!fileexists("`metadata_path'_unicefdata_indicators_metadata.yaml")) {
            local metadata_path "`c(sysdir_plus)'_/"
        }
        
        * Detect the primary dataflow for this indicator
        _unicef_detect_dataflow_yaml "`indicator'" "`metadata_path'"
        local primary_dataflow "`s(dataflow)'"

        if ("`verbose'" != "") {
            noi di as text "Auto-detected dataflow '" as result "`primary_dataflow'" as text "' for indicator `indicator'"
        }

        *-----------------------------------------------------------------------
        * Get disaggregations_with_totals from metadata (for smart filtering)
        *-----------------------------------------------------------------------
        * This tells us which dimensions have _T totals and which don't
        * Dimensions NOT in this list (e.g., DISABILITY_STATUS) need special handling
        local disagg_totals ""
        capture {
            _unicef_get_disagg_totals, indicator("`indicator'") metadatapath("`metadata_path'") `verbose'
            * A macro copy, not `= r()': with no metadata r(disagg_totals) is unset,
            * and `=' turned it into ".", read as "no dimension has a total".
            local disagg_totals "`r(disagg_totals)'"
        }
        if ("`verbose'" != "" & "`disagg_totals'" != "") {
            noi di as text "  disaggregations_with_totals: " as result "`disagg_totals'"
        }

        *-----------------------------------------------------------------------
        * Handle option aliases (user-friendly alternative names)
        *-----------------------------------------------------------------------
        * Recover wealth_quintile() from the `*' catch-all. It cannot be declared
        * as an option (see the syntax block), so Stata puts it in `options'
        * verbatim. Without this the alias parsed cleanly and did nothing: a
        * measured `wealth_quintile(Q1)' returned 75 rows of _T, the unfiltered
        * default, with rc=0 and no message.
        * Compound quotes throughout: `options' is raw user text and may contain
        * double quotes - wealth_quintile("Q1 Q5"), or any other legacy option -
        * which would break a plain "`local'" reference at parse time.
        local wealth_quintile ""
        if (strpos(lower(`"`options'"'), "wealth_quintile(") > 0) {
            local _wq_lo = lower(`"`options'"')
            local _wq_at = strpos(`"`_wq_lo'"', "wealth_quintile(")
            local _wq_tail = substr(`"`options'"', `_wq_at' + 16, .)
            local _wq_end = strpos(`"`_wq_tail'"', ")")
            if (`_wq_end' < 2) {
                * Fail fast rather than strip a malformed span out of `options'.
                noi di as error "wealth_quintile() is missing its closing parenthesis"
                exit 198
            }
            local wealth_quintile = strtrim(substr(`"`_wq_tail'"', 1, `_wq_end' - 1))
            * Strip surrounding quotes if the user wrote wealth_quintile("Q1 Q5").
            if (substr(`"`wealth_quintile'"', 1, 1) == `"""') {
                local wealth_quintile = substr(`"`wealth_quintile'"', 2, length(`"`wealth_quintile'"') - 2)
            }
            * Drop it from `options' so it is not forwarded to a subcommand that
            * would reject it.
            local _wq_len = `_wq_end' + 16
            local _wq_head = substr(`"`options'"', 1, `_wq_at' - 1)
            local _wq_rest = substr(`"`options'"', `_wq_at' + `_wq_len', .)
            local options = strtrim(`"`_wq_head' `_wq_rest'"')
        }

        * wealth_quintile() is an alias for wealth() - merge if user used long form
        if ("`wealth_quintile'" != "" & "`wealth'" == "") {
            local wealth "`wealth_quintile'"
        }
        else if ("`wealth_quintile'" != "" & "`wealth'" != "") {
            noi di as error "Cannot specify both wealth() and wealth_quintile() options"
            exit 198
        }

        * disability_status() is the long-form alias of disability() (canonical
        * grammar G2). Same catch-all recovery as wealth_quintile(): an
        * ALL-CAPS-through-the-underscore declaration binds nothing.
        local disability_status ""
        if (strpos(lower(`"`options'"'), "disability_status(") > 0) {
            local _ds_lo = lower(`"`options'"')
            local _ds_at = strpos(`"`_ds_lo'"', "disability_status(")
            local _ds_tail = substr(`"`options'"', `_ds_at' + 18, .)
            local _ds_end = strpos(`"`_ds_tail'"', ")")
            if (`_ds_end' < 2) {
                noi di as error "disability_status() is missing its closing parenthesis"
                exit 198
            }
            local disability_status = strtrim(substr(`"`_ds_tail'"', 1, `_ds_end' - 1))
            if (substr(`"`disability_status'"', 1, 1) == `"""') {
                local disability_status = substr(`"`disability_status'"', 2, length(`"`disability_status'"') - 2)
            }
            local _ds_len = `_ds_end' + 18
            local _ds_head = substr(`"`options'"', 1, `_ds_at' - 1)
            local _ds_rest = substr(`"`options'"', `_ds_at' + `_ds_len', .)
            local options = strtrim(`"`_ds_head' `_ds_rest'"')
        }
        if ("`disability_status'" != "" & "`disability'" == "") {
            local disability "`disability_status'"
        }
        else if ("`disability_status'" != "" & "`disability'" != "") {
            noi di as error "Cannot specify both disability() and disability_status() options"
            exit 198
        }

        * Track whether user explicitly provided each filter (before normalization)
        local user_spec_sex = ("`sex'" != "")
        local user_spec_age = ("`age'" != "")
        local user_spec_wealth = ("`wealth'" != "")
        local user_spec_residence = ("`residence'" != "")
        local user_spec_matedu = ("`maternal_edu'" != "")
        local user_spec_edulvl = ("`education_level'" != "")
        local user_spec_disability = ("`disability'" != "")
        * Warning codes for r() (_dw_<k>_code/_msg/_hint; dimension_absent,
        * #463; filter_not_served, #468; circa_year_used, #469;
        * no_total_served, #470), returned with the data at the end
        local _dw_n 0
        * Several indicators: each one with no rows, as _mf_<k>_ind/_status/
        * _msg/_hint (its own status: a year or country miss, no_data,
        * indicator_not_served or subnational_required), for r(n_failed) and
        * r(failed_<k>_*), and r(query_status) partial when others have rows
        * (spec envelope_storage.failed_indicators; #467)
        local multi_nf 0

        *-----------------------------------------------------------------------
        * Normalize filter values early (ALL -> empty, _T/T -> _T, etc.)
        *-----------------------------------------------------------------------
        * This ensures consistent filter handling throughout

        foreach filt in sex age wealth residence maternal_edu education_level disability {
            local filt_val = "``filt''"
            if ("`filt_val'" != "") {
                * One code or several, separated by spaces, "+" or commas (the
                * spellings R and Python accept); ALL anywhere means every value.
                local filt_val = trim(itrim(subinstr(subinstr("`filt_val'", ",", " ", .), "+", " ", .)))
                local `filt' "`filt_val'"
                local filt_lower = lower("`filt_val'")
                if (strpos(" `filt_lower' ", " all ") > 0) {
                    local `filt' ""
                }
                else if ("`filt_lower'" == "_t" | "`filt_lower'" == "t") {
                    local `filt' "_T"
                }
                else {
                    * Convert spaces to plus for multiple values, and upper-case.
                    * SDMX codes are uppercase. TODAY this value is consumed only
                    * by the client-side filter, which upper-cases both sides
                    * anyway - the schema key never sees it, because every
                    * _unicef_build_schema_key call site still omits the comma
                    * before its options (see :860 and the four others), so no
                    * server-side filtering happens at all.
                    *
                    * Normalising here regardless, for one reason: when that is
                    * repaired the value goes into the URL verbatim, and a
                    * lowercase sex(f) would match nothing at the server. Doing it
                    * once, at the single point where the value is normalised,
                    * means the URL and the local comparison cannot disagree.
                    local `filt' = upper(subinstr("``filt''", " ", "+", .))
                }
            }
        }

        * Words users type for residence codes (#239). The API serves U, R and
        * _T; URBAN and RURAL were passed on unchanged and returned 0 rows in
        * all three languages. Python (_SELECTION_WORDS in sdmx_client.py) and
        * R (.SELECTION_WORDS in unicef_core.R) map the same words. The value is
        * upper case and "+"-separated here; ALL has already become empty.
        if ("`residence'" != "") {
            local _res_codes ""
            foreach _c in `=subinstr("`residence'", "+", " ", .)' {
                if ("`_c'" == "URBAN") local _c "U"
                else if ("`_c'" == "RURAL") local _c "R"
                else if ("`_c'" == "TOTAL") local _c "_T"
                local _res_codes : list _res_codes | _c
            }
            local residence = subinstr("`_res_codes'", " ", "+", .)
        }

        *-----------------------------------------------------------------------
        * Schema-aware filter construction (Stage 1 of 3)
        *-----------------------------------------------------------------------
        * THREE-STAGE DEPENDENCY:
        *   Stage 1: Query schema → get filter_dim_names (available dimensions)
        *   Stage 2: Apply default totals → uses filter_dim_names to check existence
        *   Stage 3: Build filter_option → uses normalized filter values from Stage 2
        *
        * Query dataflow schema to extract actual dimensions
        * Skip: REF_AREA, INDICATOR, TIME_PERIOD (handled separately)
        * Include: SEX, AGE, WEALTH_QUINTILE, RESIDENCE, MATERNAL_EDU_LVL, etc.

        local filter_vector ""
        local filter_dimensions_detected = 0
        local filter_dim_names ""
        capture {
            __unicef_get_indicator_filters, dataflow("`primary_dataflow'") verbose
            if _rc == 0 {
                local filter_dimensions_detected = r(filter_dimensions)
                local filter_dim_names = lower(r(filter_eligible_dimensions))
            }
        }

        *-----------------------------------------------------------------------
        * Determine nofilter state early (needed for default totals logic)
        *-----------------------------------------------------------------------
        local nofilter_option ""
        if ("`nofilter'" != "") {
            local nofilter_option "nofilter"
        }

        *-----------------------------------------------------------------------
        * Defaults are applied after the fetch, not in the request
        *-----------------------------------------------------------------------
        * A dimension the user did not select is requested whole, and the
        * selection after the fetch (#### 9) keeps its default: _T where it is
        * served, else age Y0T4 ..., disability PD - see _unicef_default_code.
        * Python and R request the same. Before 3 Dec 2026 the default _T went
        * into the request for every dimension the metadata listed in
        * disaggregations_with_totals, so the values a default left out never
        * arrived and the user could not be told which were available.

        if ("`verbose'" != "") {
            noi di as text "  Normalized filters: sex='" as result "`sex'" as text "', age='" as result "`age'" as text "', wealth='" as result "`wealth'" as text "'"
        }

        *-----------------------------------------------------------------------
        * Build reusable options for get_sdmx
        *-----------------------------------------------------------------------
        * nofilter: pass through directly
        * filter_option: prefer user-supplied filtervector(); otherwise, build a
        * schema-aware filtervector using normalized filters and detected dataflow
        * NOTE: Default totals have already been applied above, so filter values
        *       like sex="_T" are now set correctly.
        *-----------------------------------------------------------------------

        local filter_option ""
        if ("`nofilter_option'" == "") {
            if ("`filtervector'" != "") {
                local filter_option `"filtervector("`filtervector'")"'
            }
            else {
                * Use explicit dataflow if provided; otherwise fall back to detected
                local schema_dataflow "`dataflow'"
                if ("`schema_dataflow'" == "") {
                    local schema_dataflow "`primary_dataflow'"
                }
                if ("`schema_dataflow'" != "") {
                    local schema_opts ""
                    if (`bulk_download' == 1) local schema_opts "`schema_opts' bulk"
                    * No schema for this dataflow (r(601)): leave the option
                    * empty. The fetch below builds its own key per dataflow
                    * and moves on to the fallbacks when it has none.
                    capture noisily _unicef_build_schema_key "`indicator'" "`schema_dataflow'" "`metadata_path'" ///
                        sex("`sex'") age("`age'") wealth("`wealth'") residence("`residence'") matedu("`maternal_edu'") ///
                        `schema_opts' `verbose'
                    if (_rc == 0) {
                        local schema_key = r(key)
                        local filter_option `"filtervector("`schema_key'")"'
                    }
                }
            }
        }

        * countries() is not sent to get_sdmx: the request asks for every
        * country and the rows are filtered after the fetch
        * (_unicef_keep_countries, _unicef_multi_rows), as in Python and R
        * (#209). get_sdmx put the country in the key's first position, which
        * in the subnational dataflows holds region codes: its fallback request
        * found no rows for countries(BGD) (selection case K02), while its
        * paged request dropped the country and fetched them all.

        * Labels option: default to "id" for cross-platform consistency.
        * Checked here: with several indicators the first request is built
        * below, not by get_sdmx, which checks it for one.
        local labels_option ""
        if ("`labels'" != "") {
            local labels = lower("`labels'")
            if (!inlist("`labels'", "id", "both", "none")) {
                noi di as err "labels() must be id, both or none."
                exit 198
            }
            local labels_option "labels(`labels')"
        }

        *-----------------------------------------------------------------------
        * Note: The SDMX key with proper filter construction is now built in
        * _unicef_build_schema_key, which receives the normalized filter values.
        * Filter values are already normalized at this point:
        *   - ALL → empty string (fetch all from API)
        *   - _T/T → _T (fetch totals only)
        *   - space-separated codes → plus-separated ("M+F")
        *-----------------------------------------------------------------------
        
        if ("`verbose'" != "") {
            noi di as text "  Filter option for get_sdmx: " as result `"`filter_option'"'
            noi di as text "  Nofilter option: " as result "`nofilter_option'"
        }
        
        if ("`version'" == "") {
            local version "1.0"
        }
        
        local base_url "https://sdmx.data.unicef.org/ws/public/sdmxapi/rest"
        * $UNICEFDATA_BASE_URL overrides it, for QA only, as in get_sdmx and
        * __unicef_fetch_paged (ERR-09): the several-indicator request is
        * built here.
        if (`"$UNICEFDATA_BASE_URL"' != "") local base_url `"$UNICEFDATA_BASE_URL"'

        * =====================================================================
        * #### 5. Year Parameter Parsing ####
        * =====================================================================
        * Supports: single (2020), range (2015:2023), list (2015,2018,2020)
        

        local start_year = 0
        local end_year = 0
        local year_list ""
        local has_year_list = 0
        
        if ("`year'" != "") {
            * Check for range format: 2015:2023
            if (strpos("`year'", ":") > 0) {
                local colon_pos = strpos("`year'", ":")
                local start_year = real(substr("`year'", 1, `colon_pos' - 1))
                local end_year = real(substr("`year'", `colon_pos' + 1, .))
                if ("`verbose'" != "") {
                    noi di as text "Year range: " as result "`start_year' to `end_year'"
                }
            }
            * Check for list format: 2015,2018,2020
            else if (strpos("`year'", ",") > 0) {
                local year_list = subinstr("`year'", ",", " ", .)
                local has_year_list = 1
                * Get min and max for API query
                local min_year = 9999
                local max_year = 0
                foreach yr of local year_list {
                    if (`yr' < `min_year') local min_year = `yr'
                    if (`yr' > `max_year') local max_year = `yr'
                }
                local start_year = `min_year'
                local end_year = `max_year'
                if ("`verbose'" != "") {
                    noi di as text "Year list: " as result "`year_list'"
                    noi di as text "Query range: " as result "`start_year' to `end_year'"
                }
            }
            * Single year
            else {
                local start_year = real("`year'")
                local end_year = `start_year'
                if ("`verbose'" != "") {
                    noi di as text "Single year: " as result "`start_year'"
                }
            }
        }
        
        * Validate: circa requires year()
        if ("`circa'" != "" & "`year'" == "") {
            noi di ""
            noi di as error "Error: circa requires year() to be specified."
            noi di as text "  The circa option finds the closest available year to your target."
            noi di as text "  You must specify a target year for circa to work."
            noi di as text ""
            noi di as text "  Example: unicefdata, indicator(CME_MRY0T4) countries(USA) year(2015) circa clear"
            noi di ""
            error 198
        }
        * Validate: raw returns the rows as served, so the steps that choose
        * rows by year do not apply. They were skipped without a word here and
        * in Python (R applied them), so the same call returned different rows
        * by language; all three refuse them now (#277). A year or a range is
        * a filter the API applies, and stays.
        if ("`raw'" != "") {
            local _raw_refused ""
            if (`has_year_list' == 1) {
                local _raw_years : list uniq year_list
                if (`: word count `_raw_years'' > 1) local _raw_refused "a list of years"
            }
            foreach _raw_o in circa latest {
                if ("``_raw_o''" != "") local _raw_refused = cond("`_raw_refused'" == "", "`_raw_o'", "`_raw_refused', `_raw_o'")
            }
            if (`mrv' > 0) local _raw_refused = cond("`_raw_refused'" == "", "mrv", "`_raw_refused', mrv")
            if ("`_raw_refused'" != "") {
                noi di as error "raw returns the rows as served, so it does not take `_raw_refused'."
                noi di as text "  Use a year or a range with raw, as in year(2015:2020), or drop raw."
                error 198
            }
        }
        * latest is mrv(1) on the rows with a value, so the two together have
        * no clear meaning: Stata applied latest then mrv, Python and R mrv
        * then latest. Refused in all three, before any request (#479).
        if ("`latest'" != "" & `mrv' > 0) {
            noi di as error "latest and mrv() cannot be combined: latest is mrv(1) on the rows with a value (with dropna). Use one of them."
            error 198
        }

        *-----------------------------------------------------------------------
        * Locate metadata directory (YAML files in src/_/ alongside helper ado)
        * NOTE: metadata_path should already be set from lines 429-443
        * Do NOT reset it here - that was causing dimension check bugs
        *-----------------------------------------------------------------------
        
        * Fallback: if metadata_path wasn't set earlier, try to find it now
        if ("`metadata_path'" == "") | (!fileexists("`metadata_path'_unicefdata_indicators_metadata.yaml")) {
            capture findfile _unicef_list_dataflows.ado
            if (_rc == 0) {
                local ado_path "`r(fn)'"
                local ado_dir = subinstr("`ado_path'", "\", "/", .)
                local ado_dir = subinstr("`ado_dir'", "_unicef_list_dataflows.ado", "", .)
                local metadata_path "`ado_dir'"
            }
            * Ultimate fallback to PLUS directory _/
            if ("`metadata_path'" == "") | (!fileexists("`metadata_path'_unicefdata_indicators_metadata.yaml")) {
                local metadata_path "`c(sysdir_plus)'_/"
            }
        }

        * =====================================================================
        * #### 6. Multi-Indicator Dispatch ####
        * =====================================================================
        * Handle multiple indicators by fetching each separately and appending

        * Check for multiple indicators (space-separated)
        local n_indicators : word count `indicator'

        * Skip multi-indicator processing if bulk download
        if (`bulk_download' == 1) {
            local n_indicators = 1
        }

        * fromfile(): the fixture is loaded ONCE for the whole request - skip
        * the per-indicator network dispatch (offline/CI path; codes missing
        * from the fixture are handled downstream by the RDM sections, which
        * only act on codes actually present in the fetched dataset)
        if ("`fromfile'" != "") {
            local n_indicators = 1
        }

        if (`n_indicators' > 1) {
            * Multiple indicators: fetch each separately and append
            * (This matches Python/R behavior where each indicator is fetched individually)
            
            if ("`verbose'" != "") {
                noi di as text "Multiple indicators detected (`n_indicators'). Fetching each separately..."
            }
            
            tempfile combined_data
            local first_indicator = 1
            * Whether any request was sent: none when every dataflow tried
            * lacked a schema (r(601) below, not r(677)).
            local any_ind_request 0
            * Indicators skipped for a subnational first dataflow without
            * the subnational option (all of them: r(198) below).
            local multi_subnat_skip ""
            * Subnational dataflows the fallback walks left out, over all
            * the indicators: named if nothing is found (#462)
            local multi_notried ""
            * The last indicator's reason for no rows (years or countries).
            local multi_status ""
            local multi_msg ""
            local multi_avail ""
            local multi_nearest ""
            * The indicators skipped with no reason found (not served by any
            * dataflow tried): the 0-observation answer below stands only
            * when there is none (#204 review). A failed request (not a 404)
            * stops the command with its own code, whatever the others
            * returned (#467): multi_err, and the indicator, multi_err_ind.
            local multi_unclassified ""
            local multi_err 0
            local multi_err_ind ""
            * The dataflows that served the data, for the summary, r(dataflow)
            * and the dataflow char when dataflow() is not given: they were
            * blank ("Retrieved 2 indicators from dataflow ").
            local multi_flows ""
            * Each indicator's dataflow, as indicator=dataflow, for the
            * selections, which are made per indicator (#336)
            local multi_ind_flows ""
            local _mr_list = cond(`has_year_list' == 1, "list(`year_list')", "")

            foreach ind of local indicator {
                if ("`verbose'" != "") {
                    noi di as text "  Fetching indicator: " as result "`ind'"
                }

                * The dataflow asked for, as for a single indicator; detect
                * one only when dataflow() is not given. (Until 3.0.0 the
                * detected dataflow replaced it, so dataflow() did nothing
                * here and nofallback could not keep to it. #202 review.)
                * Each indicator walks its own dataflows, in the spec's
                * order (_unicef_resolve_dataflows, as for a single
                * indicator): dataflow() first, then the metadata's, the
                * prefix's sequence and GLOBAL_DATAFLOW. Until 3.1.0 the
                * fallbacks were the metadata's dataflows only.
                local _ind_explicit = upper(strtrim("`dataflow'"))
                _unicef_resolve_dataflows `ind', dataflow(`_ind_explicit') `fallback'
                local ind_dataflow "`s(dataflow)'"
                local ind_all_dataflows "`s(dataflows)'"

                * Get disaggregations_with_totals for this indicator
                local ind_disagg_totals ""
                capture {
                    _unicef_get_disagg_totals, indicator("`ind'") metadatapath("`metadata_path'")
                    local ind_disagg_totals "`r(disagg_totals)'"
                }
                * Update disagg_totals for post-fetch filtering
                local disagg_totals "`ind_disagg_totals'"
                
                * Check for subnational dataflows and warn/block accordingly
                * Patterns: *_SUBNAT, *_SUB, *_SUBNATIONAL, *_SUBNAT_* (country-specific)
                local is_subnat = 0
                if (strmatch(upper("`ind_dataflow'"), "*_SUBNAT") | strmatch(upper("`ind_dataflow'"), "*_SUB") | strmatch(upper("`ind_dataflow'"), "*_SUBNATIONAL") | strmatch(upper("`ind_dataflow'"), "*_SUBNAT_*")) {
                    local is_subnat = 1
                }
                
                if (`is_subnat' == 1) {
                    if ("`subnational'" == "") {
                        * Block: skip this indicator
                        noi di as text "  {bf:⚠} Skipping `ind': subnational dataflow `ind_dataflow' requires {bf:subnational} option"
                        local multi_subnat_skip "`multi_subnat_skip' `ind'"
                        * Its own entry and warning, subnational_required, as
                        * in Python and R (#467)
                        local ++multi_nf
                        local _mf_`multi_nf'_ind "`ind'"
                        local _mf_`multi_nf'_status "subnational_required"
                        local _mf_`multi_nf'_msg "Skipping `ind': subnational dataflow `ind_dataflow' requires the subnational option"
                        local _mf_`multi_nf'_hint "add the subnational option to fetch `ind_dataflow'"
                        continue
                    }
                    else {
                        * Warn: proceeding with subnational data
                        noi di as text "  {bf:⚠} `ind' uses subnational dataflow `ind_dataflow' (large dataset)"
                    }
                }
                
                * Build URL key using schema-aware dimension construction with user filters
                * Extract dataflow schema and build key with explicit dimension filters
                * Pass normalized filter values (empty string for ALL, _T for total, etc.)
                * No schema for this dataflow (r(601)): skip the primary
                * request (no attempts below) and go to the fallbacks.
                local ind_key ""
                capture noisily _unicef_build_schema_key "`ind'" "`ind_dataflow'" "`metadata_path'" ///
                    sex("`sex'") age("`age'") wealth("`wealth'") residence("`residence'") matedu("`maternal_edu'") ///
                    `nofilter' `verbose'
                local ind_key_rc = _rc
                if (`ind_key_rc' == 0) local ind_key = r(key)
                local ind_tries = cond(`ind_key_rc' == 0, `max_retries', 0)
                if (`ind_key_rc' == 0) local any_ind_request 1
                local ind_rel_path "data/UNICEF,`ind_dataflow',`version'/`ind_key'"
                
                * labels(): as for one indicator (it was always id here).
                local ind_query "format=csv&labels=`=cond("`labels'" != "", "`labels'", "id")'"
                * diagnose: skip server-side year filter (fetch all, filter client-side)
                * circa: skip it too, as for one indicator - it wants the
                * nearest years, which the filter would drop. (#204 review.)
                if ("`diagnose'" == "" & "`circa'" == "") {
                    if (`start_year' > 0) {
                        local ind_query "`ind_query'&startPeriod=`start_year'"
                    }
                    if (`end_year' > 0) {
                        local ind_query "`ind_query'&endPeriod=`end_year'"
                    }
                }
                * No startIndex or count: the API ignores them and returns
                * the whole result (checked 8 Dec 2026; #254, #274 item 4).
                
                local ind_url "`base_url'/`ind_rel_path'?`ind_query'"
                
                * Try to fetch this indicator
                tempfile ind_tempdata
                local ind_success 0
                local ind_success_via_fallback 0
                local last_rc 0
                local ind_n_tries 0
                * A 404 (copy: r(601), "file not found") is not retried: the
                * same URL answers 404 again, as get_sdmx and R and Python
                * know (#274, item 3). No pause after the last attempt.
                forvalues attempt = 1/`ind_tries' {
                    capture copy "`ind_url'" "`ind_tempdata'", replace public
                    local last_rc = _rc
                    local ind_n_tries = `attempt'
                    if (_rc == 0) {
                        local ind_success 1
                        continue, break
                    }
                    if (`last_rc' == 601) {
                        if ("`verbose'" != "") noi di as text "  Not Found (404): `ind_url'"
                        continue, break
                    }
                    if (`attempt' < `ind_tries') {
                        local sleep_ms = 1000 * 2^(`attempt' - 1)
                        if ("`verbose'" != "") {
                            noi di as text "  Network attempt `attempt'/`ind_tries' failed (r=`last_rc'), retrying in " `sleep_ms'/1000 "s..."
                        }
                        sleep `sleep_ms'
                    }
                }

                * Report final network failure with details
                if (`ind_success' == 0 & `ind_key_rc' == 0 & `last_rc' != 601 & "`verbose'" != "") {
                    noi di as error "  ✗ Network error after `ind_n_tries' attempts (r=`last_rc')"
                    if (`last_rc' == 677) {
                        noi di as text "    Error 677 = 'could not connect to server'"
                        noi di as text "    Possible causes: Firewall, SSL/TLS, proxy, or network timeout"
                        noi di as text "    Run: do test_stata_network.do for diagnostics"
                    }
                    noi di as text "    URL: `ind_url'"
                }
                
                * Rows, but none for the requested countries (this request has
                * no country segment) or in the requested years (a year list
                * is requested as its envelope, and diagnose requests every
                * year): a miss, so the fallbacks and the classification
                * below run, as for one indicator. The rows kept are filtered
                * downstream as before. (4 Dec 2026; #204 review.)
                if (`ind_success' == 1) {
                    preserve
                    capture import delimited using "`ind_tempdata'", clear varnames(1) encoding("utf-8")
                    if (_rc == 0) {
                        _unicef_multi_rows, countries(`countries') start(`start_year') end(`end_year') `_mr_list' `circa'
                        if (_N == 0) local ind_success 0
                    }
                    restore
                }

                * Try fallback if primary failed - use direct get_sdmx loop
                * (not with nofallback, as for a single indicator)
                if (`ind_success' == 0 & "`fallback'" != "nofallback") {
                    * The rest of this indicator's resolved dataflows
                    local ind_fallback_dataflows : list ind_all_dataflows - ind_dataflow
                    * Without subnational, a fallback never reaches a subnational
                    * dataflow, as the first dataflow never does (above).
                    if ("`subnational'" == "") {
                        _unicef_drop_subnat `ind_fallback_dataflows'
                        local ind_fallback_dataflows "`s(kept)'"
                        local _ind_dropped "`s(dropped)'"
                        local multi_notried : list multi_notried | _ind_dropped
                        if ("`verbose'" != "" & "`s(dropped)'" != "") {
                            noi di as text "  Not tried for `ind' without the subnational option: `s(dropped)'"
                        }
                    }

                    * Try each dataflow directly with get_sdmx
                    local fallback_attempt 0
                    foreach ind_fallback_df of local ind_fallback_dataflows {
                        local fallback_attempt = `fallback_attempt' + 1
                        
                        if ("`verbose'" != "") {
                            noi di as text "  Fallback attempt `fallback_attempt' for `ind': trying dataflow `ind_fallback_df'..."
                        }
                        
                        * Build dataflow-specific filtervector for this indicator (unless user supplied one)
                        local ind_filter_option ""
                        if ("`nofilter_option'" == "") {
                            if ("`filtervector'" != "") {
                                local ind_filter_option `"filtervector("`filtervector'")"'
                            }
                            else {
                                * No schema for this fallback dataflow: skip it
                                * rather than end the command (its key is unknown).
                                capture noisily _unicef_build_schema_key "`ind'" "`ind_fallback_df'" "`metadata_path'" ///
                                    sex("`sex'") age("`age'") wealth("`wealth'") residence("`residence'") matedu("`maternal_edu'") ///
                                    `verbose'
                                if _rc continue
                                local ind_schema_key = r(key)
                                local ind_filter_option `"filtervector("`ind_schema_key'")"'
                            }
                        }

                        * Call get_sdmx directly (filter is now built into the schema key)
                        * diagnose: skip year filter in fallback path too.
                        * No year(): no period options. start_period("0")
                        * was sent and get_sdmx refused it (r(198)), so a
                        * fallback could never serve a request without
                        * years. Not wide either: unicefdata reshapes the
                        * long data itself, as for the primary request.
                        local _ind_year_opts ""
                        if ("`diagnose'" == "" & "`circa'" == "") {
                            if (`start_year' > 0) local _ind_year_opts "`_ind_year_opts' start_period(`start_year')"
                            if (`end_year' > 0) local _ind_year_opts "`_ind_year_opts' end_period(`end_year')"
                        }
                        local any_ind_request 1
                        capture noisily get_sdmx, ///
                            indicator("`ind'") ///
                            dataflow("`ind_fallback_df'") ///
                            retry(`max_retries') version("`version'") ///
                            `ind_filter_option' ///
                            `_ind_year_opts' ///
                            `nofilter_option' ///
                            `labels_option' ///
                            `verbose' ///
                            `debug' ///
                            `trace' ///
                            `clear'
                        
                        * get_sdmx returns every country's rows in the years
                        * (the paged request has no country segment, and its
                        * country filter looks for REF_AREA, which the import
                        * names ref_area): none for the requested countries or
                        * years is a miss, as for the first request above, not
                        * data that the filters later drop without a word.
                        * (4 Dec 2026; #204 review.)
                        local _fb_rc = _rc
                        if (`_fb_rc' == 0) _unicef_multi_rows, countries(`countries') start(`start_year') end(`end_year') `_mr_list' `circa'
                        if (`_fb_rc' == 0 & _N > 0) {
                            local ind_success = 1
                            local ind_success_via_fallback = 1
                            local multi_flows "`multi_flows' `ind_fallback_df'"
                            local multi_ind_flows "`multi_ind_flows' `ind'=`ind_fallback_df'"
                            if ("`verbose'" != "") {
                                noi di as text "✓ Successfully fetched `ind' from fallback dataflow: " as result "`ind_fallback_df'"
                            }
                            
                            * Data is now in memory from get_sdmx
                            * Convert types for safe appending
                            capture confirm variable time_period
                            if (_rc == 0) {
                                capture confirm string variable time_period
                                if (_rc != 0) {
                                    tostring time_period, replace force
                                }
                            }
                            * %17.0g: the default format kept 10 digits
                            * (51.05898009 for 51.058980091922); 17 give the
                            * double back exactly (#334).
                            capture confirm variable obs_value
                            if (_rc == 0) {
                                capture confirm string variable obs_value
                                if (_rc != 0) {
                                    tostring obs_value, replace force format(%17.0g)
                                }
                            }
                            
                            if (`first_indicator' == 1) {
                                save "`combined_data'", replace
                                local first_indicator = 0
                            }
                            else {
                                append using "`combined_data'", force
                                save "`combined_data'", replace
                            }
                            continue, break
                        }
                        else {
                            if ("`verbose'" != "") {
                                noi di as text "  Fallback dataflow `ind_fallback_df' failed or returned no data for `ind'"
                            }
                        }
                    }
                }
                
                * No rows from any dataflow tried: fetch this indicator again
                * without the years, from the same dataflows in turn, keep the
                * requested countries and years here, and say why when nothing
                * is left - as the rerun with diagnose does for one indicator.
                * The indicator was skipped without a word, and when every
                * indicator was, the command ended with r(677), "could not
                * fetch". A miss in one dataflow does not stop the walk: a
                * later one may have the data. In every mode: without year()
                * or with diagnose it says which country has no data; with
                * circa the years are left to the nearest-year matching. A
                * failed request (not a 404) leaves the indicator without a
                * reason: that dataflow might have had the data. Python and R
                * give each indicator its own reason too, in failed_indicators,
                * unless none has rows and one is not served: then the
                * not-found error names those (#467). (4 Dec 2026; #204 review.)
                if (`ind_success' == 0) {
                    * the dataflows walked (one with nofallback)
                    local _ry_flows "`ind_all_dataflows'"
                    * Without subnational, this walk skips the subnational
                    * dataflows too, as the first dataflow and the fallbacks
                    * do: it walked them, so a year with no data could fetch
                    * CME_SUBNATIONAL and the like without the option.
                    local _ry_dropped ""
                    if ("`subnational'" == "") {
                        _unicef_drop_subnat `_ry_flows'
                        local _ry_flows "`s(kept)'"
                        local _ry_dropped "`s(dropped)'"
                    }
                    local _ry_status ""
                    local _ry_msg ""
                    local _ry_avail ""
                    local _ry_nearest ""
                    local _ry_err 0
                    local _ry_years = (`start_year' > 0 | `end_year' > 0) & "`circa'" == ""
                    foreach _ry_df of local _ry_flows {
                        local _ry_filter ""
                        if ("`nofilter_option'" == "") {
                            if ("`filtervector'" != "") {
                                local _ry_filter `"filtervector("`filtervector'")"'
                            }
                            else {
                                capture _unicef_build_schema_key "`ind'" "`_ry_df'" "`metadata_path'" ///
                                    sex("`sex'") age("`age'") wealth("`wealth'") residence("`residence'") matedu("`maternal_edu'")
                                if _rc continue
                                local _ry_key = r(key)
                                local _ry_filter `"filtervector("`_ry_key'")"'
                            }
                        }
                        local any_ind_request 1
                        capture get_sdmx, indicator("`ind'") dataflow("`_ry_df'") retry(`max_retries') version("`version'") ///
                            `_ry_filter' `nofilter_option' `labels_option' clear
                        local _ry_rc = _rc
                        * 404 (r(601)): not in this dataflow. Anything else
                        * (r(631), no connection): unknown, so remembered.
                        if (`_ry_rc' != 0 & `_ry_rc' != 601 & `_ry_err' == 0) local _ry_err = `_ry_rc'
                        if (`_ry_rc' | _N == 0) continue
                        * ref_area, or ref_area_orig in MG_FLOW (#226)
                        _unicef_country_var
                        local _ry_cvar "`r(var)'"
                        if ("`_ry_cvar'" != "" & "`countries'" != "") {
                            _unicef_keep_countries `_ry_cvar', countries(`countries') indicator(`ind') nonote
                            if ("`r(status)'" != "") {
                                * Served, not for these countries: a later
                                * dataflow may serve them.
                                if ("`_ry_status'" == "") {
                                    local _ry_status "`r(status)'"
                                    local _ry_msg `"`r(message)'"'
                                }
                                continue
                            }
                        }
                        if (`_ry_years') {
                            capture confirm variable time_period
                            if (_rc) continue
                            _unicef_year_miss time_period, start(`start_year') end(`end_year') `_mr_list' indicator(`ind') countries(`countries')
                        }
                        if (_N > 0) {
                            * The years are here after all (the API answered
                            * the year filter with 404, or the fallbacks had
                            * no schema key): keep them.
                            local ind_success 1
                            local ind_success_via_fallback 1
                            local multi_flows "`multi_flows' `_ry_df'"
                            local multi_ind_flows "`multi_ind_flows' `ind'=`_ry_df'"
                            capture confirm variable time_period
                            if (_rc == 0) {
                                capture confirm string variable time_period
                                if (_rc != 0) tostring time_period, replace force
                            }
                            capture confirm variable obs_value
                            if (_rc == 0) {
                                capture confirm string variable obs_value
                                if (_rc != 0) tostring obs_value, replace force format(%17.0g)
                            }
                            if (`first_indicator' == 1) {
                                save "`combined_data'", replace
                                local first_indicator = 0
                            }
                            else {
                                append using "`combined_data'", force
                                save "`combined_data'", replace
                            }
                            continue, break
                        }
                        * The first year miss is the answer (a country with no
                        * data in one dataflow but data in another is a year
                        * miss, not country_not_found).
                        if (`_ry_years' & "`r(query_status)'" != "" & !inlist("`_ry_status'", "year_not_found", "year_beyond_range")) {
                            local _ry_status "`r(query_status)'"
                            local _ry_msg `"`r(message)'"'
                            local _ry_avail "`r(available_years)'"
                            local _ry_nearest = r(nearest_year)
                        }
                    }
                    if (`ind_success' == 0 & `_ry_err' != 0) {
                        * A failed request (not a 404): the command stops
                        * with its code, after this loop, whatever the others
                        * returned, as Python and R stop (spec
                        * errors.api_failure: never a status). It noted the
                        * failure and returned the others' rows, which an
                        * outage then made look complete (#467).
                        local multi_err = `_ry_err'
                        local multi_err_ind "`ind'"
                        continue, break
                    }
                    else if (`ind_success' == 0 & "`_ry_status'" != "") {
                        if (`noerror_flag' == 0) noi di as text "Note: `_ry_msg'"
                        local multi_status "`_ry_status'"
                        local multi_msg `"`_ry_msg'"'
                        local multi_avail "`_ry_avail'"
                        local multi_nearest "`_ry_nearest'"
                        local ++multi_nf
                        local _mf_`multi_nf'_ind "`ind'"
                        local _mf_`multi_nf'_status "`_ry_status'"
                        local _mf_`multi_nf'_msg `"`_ry_msg'"'
                        local _mf_`multi_nf'_hint ""
                    }
                    else if (`ind_success' == 0) {
                        * Not served by any dataflow tried: named after the
                        * loop, in a note and the warning indicator_not_served,
                        * when the others have rows; in the not-found error
                        * when none has (#467). It was named only with verbose.
                        local multi_unclassified "`multi_unclassified' `ind'"
                        local _mf_tried = subinstr(strtrim(itrim("`_ry_flows'")), " ", ", ", .)
                        local ++multi_nf
                        local _mf_`multi_nf'_ind "`ind'"
                        local _mf_`multi_nf'_status "indicator_not_served"
                        local _mf_`multi_nf'_msg "`ind': served by no dataflow (tried: `_mf_tried'); the other indicators are returned"
                        local _mf_`multi_nf'_hint ""
                        local _ry_dropped = strtrim("`_ry_dropped'")
                        if ("`_ry_dropped'" != "") local _mf_`multi_nf'_hint "not tried without the subnational option: `=subinstr("`_ry_dropped'", " ", ", ", .)'"
                    }
                }

                if (`ind_success' == 1 & `ind_success_via_fallback' == 0) {
                    local multi_flows "`multi_flows' `ind_dataflow'"
                    local multi_ind_flows "`multi_ind_flows' `ind'=`ind_dataflow'"
                    * Import from primary HTTP fetch tempfile(skip if fallback already saved data)
                    preserve
                    * Every column as text (#334): read as numbers, obs_value and
                    * the bounds were floats, and -tostring- below kept a float's
                    * digits (51.05897903 for 51.058980091922). As text they are
                    * converted once, to doubles, as for one indicator (#238).
                    import delimited using "`ind_tempdata'", clear varnames(1) encoding("utf-8") stringcols(_all)
                    
                    if (_N > 0) {
                        * Convert time_period to string to avoid type mismatch when appending
                        capture confirm variable time_period
                        if (_rc == 0) {
                            capture confirm string variable time_period
                            if (_rc != 0) {
                                tostring time_period, replace force
                            }
                        }
                        
                        * Convert obs_value to string initially for safe appending
                        capture confirm variable obs_value
                        if (_rc == 0) {
                            capture confirm string variable obs_value
                            if (_rc != 0) {
                                tostring obs_value, replace force format(%17.0g)
                            }
                        }
                        
                        if (`first_indicator' == 1) {
                            save "`combined_data'", replace
                            local first_indicator = 0
                        }
                        else {
                            append using "`combined_data'", force
                            save "`combined_data'", replace
                        }
                    }
                    restore
                }
                else if (`ind_success' == 0) {
                    * (Not after a fallback served it: this printed "Could
                    * not fetch ... (skipped)" for data that was kept.)
                    if ("`verbose'" != "") {
                        noi di as text "  Warning: Could not fetch `ind'" as error " (skipped)"
                    }
                }
            }
            
            * A failed request (not a 404): an error with its own code (r(631),
            * no connection), whatever the others returned, as in Python and
            * R. **Behaviour change** (#467): the others' rows were returned
            * with a note.
            if (`multi_err' != 0) {
                if (`noerror_flag' == 0) {
                    noi di as err "A request for `multi_err_ind' failed (r(`multi_err')): nothing is returned, as the data would be incomplete."
                    noi di as err "This is not a 'not found'; check the connection and try again."
                }
                return scalar success = 0
                return scalar successcode = `multi_err'
                return local fail_message "A request for `multi_err_ind' failed (r(`multi_err'))"
                if (`noerror_flag' == 0) exit `multi_err'
                exit
            }
            * The warnings of the indicators with no rows that carry a code
            * (indicator_not_served, subnational_required), first, in
            * indicator order, as in Python and R; a note for each one not
            * served when the others have rows (#467)
            forvalues _mf_k = 1/`multi_nf' {
                if inlist("`_mf_`_mf_k'_status'", "indicator_not_served", "subnational_required") {
                    local ++_dw_n
                    local _dw_`_dw_n'_code "`_mf_`_mf_k'_status'"
                    local _dw_`_dw_n'_msg `"`_mf_`_mf_k'_msg'"'
                    local _dw_`_dw_n'_hint `"`_mf_`_mf_k'_hint'"'
                    if ("`_mf_`_mf_k'_status'" == "indicator_not_served" & `first_indicator' == 0 & `noerror_flag' == 0) {
                        noi di as text "Note: `_mf_`_mf_k'_msg'"
                    }
                }
            }

            * Load combined data
            if (`first_indicator' == 0) {
                use "`combined_data'", clear
                if ("`dataflow'" == "") {
                    local multi_flows : list uniq multi_flows
                    local dataflow = trim("`multi_flows'")
                }
            }
            else if ("`multi_status'" != "" & "`multi_unclassified'" == "") {
                * Every indicator is served, none in the years or for these
                * countries: 0 observations and the last one's status (each
                * was noted above), as Python returns the last indicator's
                * status. It ended with r(677). Not when one is not served or
                * its request failed: that is an error, as below. (4 Dec 2026;
                * #204 review.) The core columns with no rows (#335); in a
                * wide format, its id columns (GET-F05; plan step W3).
                _unicef_empty_long, `raw' `simplify' `char' status("`multi_status'") indicator("`indicator'") dataflow("`dataflow'") countries("`countries'") start("`start_year'") end("`end_year'")
                if ("`_wfmt'" != "" & "`raw'" == "") _unicef_pivot_wide, format(`_wfmt') pivot(`_wpivot') indicators(`indicator_requested')
                return local query_status "`multi_status'"
                return local message `"`multi_msg'"'
                if ("`multi_avail'" != "") return local available_years "`multi_avail'"
                if ("`multi_nearest'" != "" & "`multi_nearest'" != ".") return scalar nearest_year = `multi_nearest'
                * Each indicator's own status, and the warnings with a code
                * (#467), as in the ending with rows
                return scalar n_failed = `multi_nf'
                forvalues _mf_k = 1/`=min(`multi_nf', 20)' {
                    return local failed_`_mf_k'_indicator "`_mf_`_mf_k'_ind'"
                    return local failed_`_mf_k'_status "`_mf_`_mf_k'_status'"
                    return local failed_`_mf_k'_message `"`_mf_`_mf_k'_msg'"'
                }
                if (`_dw_n' > 0) {
                    local _dw_codes ""
                    forvalues _dw_k = 1/`_dw_n' {
                        local _dw_codes "`_dw_codes' `_dw_`_dw_k'_code'"
                        if (`_dw_k' <= 20) {
                            return local warning_`_dw_k'_code "`_dw_`_dw_k'_code'"
                            return local warning_`_dw_k'_message `"`_dw_`_dw_k'_msg'"'
                            return local warning_`_dw_k'_hint `"`_dw_`_dw_k'_hint'"'
                        }
                    }
                    return scalar n_warnings = `_dw_n'
                    return local warning_codes = strtrim("`_dw_codes'")
                }
                return local indicator "`indicator'"
                return local dataflow "`dataflow'"
                return local countries "`countries'"
                return scalar success = 1
                return scalar successcode = 0
                return local obs_count = "0"
                exit
            }
            else if (`: word count `multi_subnat_skip'' == `n_indicators') {
                * Every indicator was skipped for a subnational first
                * dataflow: none was requested. An invalid request, as in
                * Python and R (resolver.subnational); it was r(601), "no
                * dataflow tried has a schema".
                local multi_subnat_skip = strtrim("`multi_subnat_skip'")
                if (`noerror_flag' == 0) {
                    noi di as err ""
                    noi di as err "{p 4 4 2}Every indicator requested uses a subnational dataflow first (`multi_subnat_skip').{p_end}"
                    noi di as err "{p 4 4 2}Subnational dataflows are restricted by default due to large data volumes. To access them, add the {bf:subnational} option.{p_end}"
                }
                return scalar success = 0
                return scalar successcode = 198
                return local fail_message "Subnational dataflow requires subnational option"
                if (`noerror_flag' == 0) exit 198
                exit
            }
            else if (`any_ind_request' == 0) {
                * Every dataflow tried lacked a schema: no request was sent,
                * so "not found" would be wrong. _unicef_build_schema_key
                * has said how to install the schemas.
                if (`noerror_flag' == 0) noi di as err "No request was sent: no dataflow tried for these indicators has a schema shipped with unicefdata."
                return scalar success = 0
                return scalar successcode = 601
                return local fail_message "No dataflow tried has a schema; no request was sent"
                if (`noerror_flag' == 0) exit 601
                exit
            }
            else {
                * No rows, and one or more served by no dataflow: r(677),
                * naming each of them, as Python and R name them in the
                * not-found error (#467). (A failed request ended above.)
                local _multi_rc = cond(`multi_err' != 0, `multi_err', 677)
                local multi_unclassified = strtrim(itrim("`multi_unclassified'"))
                local _multi_fm ""
                if ("`multi_unclassified'" != "") local _multi_fm ". Served by no dataflow: `multi_unclassified'"
                * Not found: name the subnational dataflows left out, as for
                * one indicator and as Python and R do (#462)
                if (`_multi_rc' == 677 & "`multi_notried'" != "") local _multi_fm "`_multi_fm'. Not tried without the subnational option: `multi_notried'"
                if (`noerror_flag' == 0) {
                    noi di as err "Could not fetch data for any of the specified indicators."
                    if ("`multi_unclassified'" != "") noi di as text "{p 4 4 2}Served by no dataflow: `multi_unclassified'{p_end}"
                    if ("`multi_notried'" != "") noi di as text "{p 4 4 2}Not tried without the subnational option: `multi_notried'{p_end}"
                }
                return scalar success = 0
                return scalar successcode = `_multi_rc'
                return local fail_message "Could not fetch data for any of the specified indicators`_multi_fm'"
                if (`noerror_flag' == 0) exit `_multi_rc'
                exit
            }
            
            * Skip the single-indicator fetch logic below
            local skip_single_fetch 1
        }

        * =====================================================================
        * #### 7. Single Indicator Fetch ####
        * =====================================================================
        * Fetch data for a single indicator with dataflow detection and fallback

        else {
            * Single indicator - use normal flow
            local skip_single_fetch 0
            
            if ("`indicator'" != "") {
                * The dataflows to try, in the spec's order
                * (_unicef_resolve_dataflows; one rule in Python, R and Stata,
                * checked against tests/fixtures/resolver_sequences.csv): an
                * explicit dataflow() first, then the indicator's dataflows in
                * the shipped metadata, its prefix's sequence, and
                * GLOBAL_DATAFLOW. Until 3.1.0 a code in the metadata tried
                * only the metadata's dataflows, and with dataflow() only
                * GLOBAL_DATAFLOW after it. (First code when a fromfile()
                * request lists several.)
                local _detect_ind : word 1 of `indicator'
                local _explicit_df = upper(strtrim("`dataflow'"))
                _unicef_resolve_dataflows `_detect_ind', dataflow(`_explicit_df') `fallback'
                local all_dataflows "`s(dataflows)'"
                local _rd_source "`s(source)'"
                if ("`_explicit_df'" != "") local dataflow "`_explicit_df'"
                else {
                    local dataflow "`s(dataflow)'"
                    * The name, for verbose output; an indicator missing from
                    * the shipped metadata (the live codelist runs ahead of it:
                    * HVA_ADO_ART_CVG on 2 Dec 2026) has none.
                    local indicator_name ""
                    capture _unicef_indicator_info, indicator("`_detect_ind'") brief
                    if (_rc == 0) local indicator_name "`r(name)'"
                    if ("`_rd_source'" != "metadata") {
                        * Name only the dataflows the walk will try: without
                        * subnational, the first dataflow's check and the
                        * fallbacks (_unicef_drop_subnat) skip the subnational
                        * ones, so the note must not list them (it named
                        * CME_SUBNATIONAL, which the tried list then lacked).
                        * The s() results above are already in locals.
                        local _note_dfs "`all_dataflows'"
                        local _note_skip ""
                        if ("`subnational'" == "") {
                            _unicef_drop_subnat `all_dataflows'
                            local _note_dfs "`s(kept)'"
                            local _note_skip "`s(dropped)'"
                        }
                        * A subnational first dataflow without the option
                        * stops below with r(198), which says why; the walk
                        * the note would describe never runs.
                        local _note_stop 0
                        if ("`dataflow'" != "" & "`_note_skip'" != "") {
                            local _note_stop : list dataflow in _note_skip
                        }
                        * The rerun for a year with no data (diagnose
                        * yearretry) runs this section again; the outer call
                        * has already printed the note.
                        if (`_note_stop' == 0 & "`yearretry'" == "") {
                            noi di as text "Note: " as result "`_detect_ind'" as text " is not in the shipped indicator metadata; trying " as result "`_note_dfs'" as text " in turn."
                            * The subnational dataflows it skips are named in
                            * the not-found message, as in Python and R, and
                            * with verbose (#462); not here, on a call that
                            * may well find the data.
                        }
                        else local _note_skip ""
                    }
                    * Always show auto-detected dataflow (matches R/Python behavior)
                    noi di as text "Auto-detected dataflow '" as result "`dataflow'" as text "'"
                    if ("`verbose'" != "" & "`indicator_name'" != "") {
                        noi di as text "Indicator: " as result "`indicator_name'"
                    }
                }
            }
            
            *-------------------------------------------------------------------
            * Check for subnational dataflows and warn/block accordingly
            *-------------------------------------------------------------------
            
            if ("`dataflow'" != "") {
                * Check if this is a subnational dataflow
                * Patterns: *_SUBNAT, *_SUB, *_SUBNATIONAL, *_SUBNAT_* (country-specific)
                local is_subnat = 0
                if (strmatch(upper("`dataflow'"), "*_SUBNAT") | strmatch(upper("`dataflow'"), "*_SUB") | strmatch(upper("`dataflow'"), "*_SUBNATIONAL") | strmatch(upper("`dataflow'"), "*_SUBNAT_*")) {
                    local is_subnat = 1
                }
                
                if (`is_subnat' == 1) {
                    if ("`subnational'" == "") {
                        * Block: subnational option not specified
                        if (`noerror_flag' == 0) {
                            noi di as err ""
                            noi di as err "{p 4 4 2}Dataflow '{bf:`dataflow'}' contains subnational data.{p_end}"
                            noi di as err "{p 4 4 2}Subnational dataflows are restricted by default due to large data volumes.{p_end}"
                            noi di as text ""
                            noi di as text "{p 4 4 2}To access this dataflow, add the {bf:subnational} option:{p_end}"
                            noi di as text ""
                            noi di as text `"  {stata unicefdata, indicator(`indicator') subnational clear}"'
                            noi di as text ""
                        }
                        return scalar success = 0
                        return scalar successcode = 198
                        return local fail_message "Subnational dataflow requires subnational option"
                        if (`noerror_flag' == 0) exit 198
                        exit
                    }
                    else {
                        * Warn: subnational option specified, proceed with warning
                        noi di as text ""
                        noi di as result "{bf:⚠ Subnational data warning:}"
                        noi di as text "{p 4 4 2}Dataflow '{bf:`dataflow'}' contains subnational data.{p_end}"
                        noi di as text "{p 4 4 2}These datasets can be very large and may take considerable time to download.{p_end}"
                        noi di as text ""
                    }
                }
            }
            
            *-------------------------------------------------------------------
            * Check supported disaggregations (fast - reads dataflow schema directly)
            *-------------------------------------------------------------------
            
            * Get dimensions from dataflow schema (lightweight - doesn't parse indicator YAML)
            local has_sex = 0
            local has_age = 0
            local has_wealth = 0
            local has_residence = 0
            local has_maternal_edu = 0
            local has_education_level = 0
            local has_disability = 0
            
            if ("`dataflow'" != "") {
                local schema_file "`metadata_path'_dataflows/`dataflow'.yaml"
                capture confirm file "`schema_file'"
                if (_rc == 0) {
                    * Read dataflow schema and extract dimensions (fast - small file)
                    * Use simple string matching for robustness
                    tempname fh
                    local in_dimensions = 0
                    file open `fh' using "`schema_file'", read text
                    file read `fh' line
                    while r(eof) == 0 {
                        local trimmed_line = strtrim(`"`line'"')
                        if ("`trimmed_line'" == "dimensions:") {
                            local in_dimensions = 1
                        }
                        else if (`in_dimensions' == 1) {
                            * Check if we've left dimensions section (next top-level key)
                            local first_char = substr(`"`line'"', 1, 1)
                            if ("`first_char'" != " " & "`first_char'" != "-" & "`first_char'" != "" & regexm(`"`line'"', "^[a-z_]+:")) {
                                local in_dimensions = 0
                            }
                            else {
                                * Simple string matching for dimension IDs (more robust than regex)
                                if (strpos("`trimmed_line'", "id: SEX") > 0) local has_sex = 1
                                if (strpos("`trimmed_line'", "id: AGE") > 0) local has_age = 1
                                if (strpos("`trimmed_line'", "id: WEALTH_QUINTILE") > 0) local has_wealth = 1
                                if (strpos("`trimmed_line'", "id: RESIDENCE") > 0) local has_residence = 1
                                if (strpos("`trimmed_line'", "id: MATERNAL_EDU_LVL") > 0 | strpos("`trimmed_line'", "id: MOTHER_EDUCATION") > 0) local has_maternal_edu = 1
                                if (strpos("`trimmed_line'", "id: EDUCATION_LEVEL") > 0) local has_education_level = 1
                                if (strpos("`trimmed_line'", "id: DISABILITY_STATUS") > 0) local has_disability = 1
                            }
                        }
                        file read `fh' line
                    }
                    file close `fh'
                }
            }
            
            * A selection on a dimension the dataflow lacks is said after the
            * fetch, from the data (_unicef_dim_absent, in section 9), with the
            * dimension_absent warning in r(), as in Python and R (#463). It was
            * said here, before the fetch, from the schema, in other words and
            * in error colour.

            * Show brief info about what IS supported (in verbose mode)
            if ("`verbose'" != "") {
                noi di as text "Supported disaggregations: " _continue
                if (`has_sex' == 1) noi di as result "sex " _continue
                if (`has_age' == 1) noi di as result "age " _continue
                if (`has_wealth' == 1) noi di as result "wealth " _continue
                if (`has_residence' == 1) noi di as result "residence " _continue
                if (`has_maternal_edu' == 1) noi di as result "maternal_edu " _continue
                if (`has_education_level' == 1) noi di as result "education_level " _continue
                if (`has_disability' == 1) noi di as result "disability " _continue
                noi di ""
            }
        }
        
        *-----------------------------------------------------------------------
        * Validate disaggregation filters against codelists (if requested)
        *-----------------------------------------------------------------------
        
        if ("`validate'" != "") {
            _unicef_validate_filters "`sex'" "`age'" "`wealth'" "`residence'" "`maternal_edu'" "`metadata_path'"
        }
        
        *-----------------------------------------------------------------------
        * Build the API query URL (single indicator only)
        *-----------------------------------------------------------------------
        
        if (`skip_single_fetch' == 0) {
        
        *-----------------------------------------------------------------------
        * FROMFILE: Load from CSV file instead of API (for CI/offline testing)
        *-----------------------------------------------------------------------
        
        if ("`fromfile'" != "") {
            * Validate file exists
            capture confirm file "`fromfile'"
            if (_rc != 0) {
                noi di as err "fromfile() error: File not found: `fromfile'"
                return scalar success = 0
                return scalar successcode = 601
                return local fail_message "File not found: `fromfile'"
                exit 601
            }
            
            noi di as text "Loading from file: " as result "`fromfile'" as text " (skipping API)"
            clear
            capture import delimited "`fromfile'", clear varnames(1) stringcols(_all) encoding("utf-8")
            if _rc != 0 {
                * Fallback: Try without encoding (for older Stata versions or non-UTF-8 files)
                capture import delimited "`fromfile'", clear varnames(1) stringcols(_all)
            }
            
            if (_N == 0) {
                * An empty result is a result: success 1, as in Python and
                * R, with the core columns (#335, #259; JP, D4, 7 Dec 2026).
                * With raw, the file's own columns stay, as served.
                noi di as text "No data in file."
                if ("`raw'" == "") _unicef_empty_long, `raw' `simplify' `char' status("no_data") indicator("`indicator'") dataflow("`dataflow'") countries("`countries'") start("`start_year'") end("`end_year'")
                if ("`_wfmt'" != "" & "`raw'" == "") _unicef_pivot_wide, format(`_wfmt') pivot(`_wpivot') indicators(`indicator_requested')
                return local indicator "`indicator'"
                return local dataflow "`dataflow'"
                return local countries "`countries'"
                return scalar success = 1
                return scalar successcode = 0
                return local obs_count = "0"
                * The status on every call (#467)
                return local query_status "no_data"
                return local message "No data in file"
                exit
            }
            
            local obs_count = _N
            noi di as text "Loaded " as result `obs_count' as text " observations from file."
            
            * Skip all API fetch logic - data is already in memory
            local success 1
        }
        else {
        
        *-----------------------------------------------------------------------
        * Primary fetch using get_sdmx (with filter vector)
        *-----------------------------------------------------------------------
        
        set checksum off
        
        * Determine if we should use fallback
        * One option, noFALLBACK: `fallback' holds "nofallback" when it is
        * given. Until 3.0.0 FALLBACK and NOFallback were declared apart, and
        * Stata took "nofallback" as FALLBACK turned off: both locals stayed
        * empty, so nofallback never took effect and fallbacks always ran.
        local use_fallback = ("`fallback'" != "nofallback" & "`indicator'" != "")
        local fallback_used 0  // Track if fallback successfully provided data
        
        * Show fetching message (matches R/Python behavior)
        noi di as text "Fetching page 1..."
        
        * Clear dataset before fetching (get_sdmx doesn't have clear option)
        clear
        
        * Try primary dataflow with get_sdmx (includes filter vector in URL)
        local success 0
        local full_url ""
        local tried_dataflows ""  // Track all dataflows tried for error message
        
        * Build get_sdmx call with conditional year parameters
        * diagnose: skip the year filter so an empty result can be classified.
        * circa:    skip it too. year(2019) would otherwise set
        *           start_period=end_period=2019 and the API would return 2019
        *           alone - leaving circa nothing to be NEAR. The option is
        *           documented as "find the closest available year", and it
        *           could not reach any other year at all.
        *           start_year/end_year still hold the TARGET for the matching
        *           code below; only the request stops being narrowed.
        local year_opts ""
        if ("`diagnose'" == "" & "`circa'" == "") {
            if (`start_year' > 0) local year_opts "`year_opts' start_period(`start_year')"
            if (`end_year' > 0) local year_opts "`year_opts' end_period(`end_year')"
        }

        * Ensure we always have a dataflow for primary fetch
        local dataflow_for_fetch "`dataflow'"
        if ("`dataflow_for_fetch'" == "") local dataflow_for_fetch "`primary_dataflow'"
        * Track primary dataflow as first attempt
        local tried_dataflows "`dataflow_for_fetch'"

        * Recompute filter option for the primary dataflow if needed
        local filter_option_primary "`filter_option'"
        local schema_key_primary ""
        local primary_key_rc 0
        if ("`nofilter_option'" == "" & "`filtervector'" == "") {
            if ("`dataflow_for_fetch'" != "") {
                * When using a specific indicator with a filtered dataflow,
                * only filter disaggregation dimensions (sex, age, wealth, etc)
                * NOT the indicator dimension - it's already in the URL
                * No schema for this dataflow (r(601)): skip the primary
                * request and go to the fallbacks; with nofallback, no
                * request is sent and the any_request == 0 block below
                * returns r(601) (or, with noerror, success = 0).
                capture noisily _unicef_build_schema_key "`indicator'" "`dataflow_for_fetch'" "`metadata_path'" ///
                    sex("`sex'") age("`age'") wealth("`wealth'") residence("`residence'") matedu("`maternal_edu'") ///
                    filterdisagg ///
                    `verbose'
                local primary_key_rc = _rc
                if (`primary_key_rc' == 0) {
                    local schema_key_primary = r(key)
                    local filter_option_primary filtervector("`schema_key_primary'")
                }
            }
        }
        
        * Construct URL for documentation (what will be executed)
        if ("`dataflow_for_fetch'" != "") {
            local version_str = cond("`version'" == "", "1.0", "`version'")
            local key_str = cond("`schema_key_primary'" != "", "`schema_key_primary'", "...")
            local full_url "`base_url'/data/UNICEF,`dataflow_for_fetch',`version_str'/`key_str'?..."
        }
        
        * Do NOT pass wide option to get_sdmx - unicefdata will do its own reshape
        * This avoids issues with csv-ts format creating wrong column names
        local primary_rc 601
        local any_request 0
        * The first failed request (a code other than r(601), "no data"): no
        * connection, a 429, a 5xx. If no dataflow serves the data the
        * command ends with it, not r(677) "not found". #207.
        local fail_rc 0
        if (`primary_key_rc' == 0) {
            local any_request 1
            capture noisily get_sdmx, ///
                indicator("`indicator'") ///
                dataflow("`dataflow_for_fetch'") ///
                retry(`max_retries') version("`version'") ///
                `filter_option_primary' ///
                `year_opts' ///
                `nofilter_option' ///
                `labels_option' ///
                `clear' ///
                `verbose' ///
                `debug' ///
                `trace'
            local primary_rc = _rc
            if (!inlist(`primary_rc', 0, 601)) local fail_rc = `primary_rc'
        }

        if (`primary_rc' == 0 & _N > 0) {
            local success 1
            local dataflow "`dataflow_for_fetch'"
            if ("`verbose'" != "") {
                noi di as text "✓ Successfully fetched from primary dataflow: " as result "`dataflow_for_fetch'"
            }
        }
        else {
            if ("`verbose'" != "") {
                noi di as text "Primary dataflow `dataflow' failed or returned no data"
            }
        }
        
        * If primary download failed and fallback is enabled, try alternatives
        if (`success' == 0 & `use_fallback' == 1 & "`indicator'" != "") {
            if ("`verbose'" != "") {
                noi di as text "Primary dataflow failed, trying alternatives..."
            }
            
            * Use all detected dataflows, skip the primary (already tried above)
            local fallback_dataflows "`all_dataflows'"
            * Normalize delimiters so foreach gets clean tokens
            local fallback_dataflows : subinstr local fallback_dataflows "," " " , all
            
            * If no dataflows detected, add defaults
            * Without subnational, a fallback never reaches a subnational
            * dataflow, as the first dataflow never does (above).
            if ("`subnational'" == "") {
                _unicef_drop_subnat `fallback_dataflows'
                local fallback_dataflows "`s(kept)'"
                * Named in the not-found message below if nothing is found
                local _subnat_skipped "`s(dropped)'"
                if ("`verbose'" != "" & "`s(dropped)'" != "") {
                    noi di as text "  Not tried without the subnational option: `s(dropped)'"
                }
            }
            if ("`fallback_dataflows'" == "") {
                local fallback_dataflows "GLOBAL_DATAFLOW"
            }
            
            * Try each dataflow directly with get_sdmx
            local fallback_attempt 0
            local fallback_year_opts "`year_opts'"
            foreach fallback_df of local fallback_dataflows {
                * Skip the primary dataflow (already tried)
                if ("`fallback_df'" == "`dataflow_for_fetch'") continue

                local fallback_attempt = `fallback_attempt' + 1
                * Track this dataflow in tried list
                local tried_dataflows "`tried_dataflows', `fallback_df'"

                if ("`verbose'" != "") {
                    noi di as text "  Fallback attempt `fallback_attempt': trying dataflow `fallback_df'..."
                }
                
                * Build filter option for the fallback dataflow (unless user supplied one)
                local filter_option_fb ""
                if ("`nofilter_option'" == "") {
                    if ("`filtervector'" != "") {
                        local filter_option_fb filtervector("`filtervector'")
                    }
                    else {
                        * No schema for this fallback dataflow: skip it
                        * rather than end the command (its key is unknown).
                        capture noisily _unicef_build_schema_key "`indicator'" "`fallback_df'" "`metadata_path'" ///
                            sex("`sex'") age("`age'") wealth("`wealth'") residence("`residence'") matedu("`maternal_edu'") ///
                            `verbose'
                        if _rc continue
                        local schema_key_fb = r(key)
                        local filter_option_fb filtervector("`schema_key_fb'")
                    }
                }

                * Call get_sdmx directly with filter vector. Not wide:
                * unicefdata reshapes the long data itself, as for the
                * primary request (csv-ts has no period to filter or reshape).
                local any_request 1
                capture noisily get_sdmx, ///
                    indicator("`indicator'") ///
                    dataflow("`fallback_df'") ///
                    retry(`max_retries') version("`version'") ///
                    `filter_option_fb' ///
                    `fallback_year_opts' ///
                    `nofilter_option' ///
                    `labels_option' ///
                    `verbose' ///
                    `clear' ///
                    `debug' ///
                    `trace'
                local _fb_rc = _rc
                if (!inlist(`_fb_rc', 0, 601) & `fail_rc' == 0) local fail_rc = `_fb_rc'

                if (`_fb_rc' == 0 & _N > 0) {
                    local success 1
                    local dataflow "`fallback_df'"
                    local fallback_used 1
                    if ("`verbose'" != "") {
                        noi di as text "✓ Successfully fetched from fallback dataflow: " as result "`fallback_df'"
                    }
                    continue, break
                }
                else {
                    if ("`verbose'" != "") {
                        noi di as text "  Fallback dataflow `fallback_df' failed or returned no data"
                    }
                }
            }
        }
        
        * Years with no data. The API answers 404 when the years match
        * nothing, for an indicator it has; that is not "not found". Run once
        * more with diagnose: it fetches without the years, filters them
        * here, and returns year_not_found / year_beyond_range with the
        * available years, as Python does. An indicator the server does not
        * have still ends below, from that run. (3 Dec 2026, #197 review.)
        *
        * Not when no request was sent (every dataflow lacked a schema:
        * r(601) below), and not for a bulk download (the rerun would fetch
        * the whole dataflow for every year). The rerun writes no tofile():
        * it would export every year. (#201 review.)
        if (`success' == 0 & `any_request' == 0) {
            if (`noerror_flag' == 0) {
                noi di as err "{p 4 4 2}No request was sent for '`indicator'': no dataflow tried (`tried_dataflows') has a schema shipped with unicefdata.{p_end}"
            }
            return scalar success = 0
            return scalar successcode = 601
            return local fail_message "No dataflow tried has a schema; no request was sent. Tried: `tried_dataflows'"
            return local tried_dataflows "`tried_dataflows'"
            if (`noerror_flag' == 0) exit 601
            exit
        }
        * A request failed and no dataflow served the data: say so, with
        * its code. It ended with r(677) "not found in any dataflow", which
        * told a user who was rate-limited that the indicator did not exist.
        * Before the year retry, which a refused request does not help.
        * As Python (SDMXServerError) and R (an error). #207.
        if (`success' == 0 & `fail_rc' != 0) {
            if (`noerror_flag' == 0) {
                noi di ""
                noi di as err "{p 4 4 2}Request failed for '`indicator'' (r(`fail_rc')): the server or the connection refused it. This is not a 'not found'; try again later.{p_end}"
                noi di as text "{p 4 4 2}Tried dataflows: `tried_dataflows'{p_end}"
            }
            return scalar success = 0
            return scalar successcode = `fail_rc'
            return local fail_message "Request failed (r(`fail_rc')) for '`indicator''. Tried: `tried_dataflows'"
            return local tried_dataflows "`tried_dataflows'"
            if (`noerror_flag' == 0) exit `fail_rc'
            exit
        }
        if (`success' == 0 & "`year_opts'" != "" & `bulk_download' == 0) {
            if ("`verbose'" != "") {
                noi di as text "No data with the year filter; retrying without it (diagnose)..."
            }
            * noisily: the command runs inside quietly {}, and a noisily inside
            * the rerun does not override that, so its note was never shown.
            noisily unicefdata `_cmdline' diagnose yearretry
            return add
            exit
        }

        if (`success' == 0) {
            if (`noerror_flag' == 0) {
                * The words of Python's SDMXNotFoundError and R's
                * unicef_not_found. It ended with a checklist about the
                * internet connection, firewall and timeout, for a code the
                * server answered 404 to.
                noi di ""
                noi di as err "{p 4 4 2}Not Found (404): Indicator '`indicator'' not found in any dataflow.{p_end}"
                noi di as text "{p 4 4 2}Tried dataflows: `tried_dataflows'{p_end}"
                * As Python's and R's message (#462)
                if ("`_subnat_skipped'" != "") {
                    noi di as text "{p 4 4 2}Not tried without the subnational option: `_subnat_skipped'{p_end}"
                }
                noi di as text `"{p 4 4 2}Browse available indicators at: {browse "https://data.unicef.org/"}, or {stata unicefdata, search(keyword)}{p_end}"'
            }
            * Return structured failure info for callers that capture this program
            return scalar success = 0
            return scalar successcode = 677
            local _fm_skip ""
            if ("`_subnat_skipped'" != "") local _fm_skip ". Not tried without the subnational option: `_subnat_skipped'"
            return local fail_message "Not Found (404): Indicator '`indicator'' not found. Tried: `tried_dataflows'`_fm_skip'"
            return local tried_dataflows "`tried_dataflows'"
            if (`noerror_flag' == 0) exit 677
            exit
        }
        
        *-----------------------------------------------------------------------
        * TOFILE: Save raw API response to CSV for test fixtures
        *-----------------------------------------------------------------------
        
        if ("`tofile'" != "" & "`yearretry'" != "") {
            * The rerun for years with no data fetched every year: exporting
            * that would overwrite the file with rows outside the request.
            noi di as text "Note: tofile() not written: no data in the requested years."
        }
        else if ("`tofile'" != "") {
            noi di as text "Saving to file: " as result "`tofile'"
            export delimited "`tofile'", replace encoding("utf-8")
            noi di as text "Saved " as result _N as text " observations to " as result "`tofile'"
        }
        
        *-----------------------------------------------------------------------
        * Note: Data is already in memory from get_sdmx (which uses insheet)
        * The previous import delimited block using `tempdata' was removed
        * because get_sdmx loads data directly into memory.
        *-----------------------------------------------------------------------
        
        } // end else (API fetch path)
        
        } // end skip_single_fetch

        * When the data came back, as ISO 8601 - in UTC (ending Z) as Python's
        * attrs["retrieved_at"] and R's attr(x, "retrieved_at"), when Stata's
        * Python integration is set up (set python_exec); otherwise local
        * time, without an offset. Python is only used when the user has
        * pointed Stata at it: starting it fixes python_exec for the session.
        local _retrieved_at ""
        if (`"`c(python_exec)'"' != "") {
            capture python: from datetime import datetime, timezone; from sfi import Macro; Macro.setLocal("_retrieved_at", datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"))
            if (_rc) local _retrieved_at ""
        }
        if ("`_retrieved_at'" == "") {
            local _retrieved_at : di %tcCCYY-NN-DD!THH:MM:SS clock("`c(current_date)' `c(current_time)'", "DMYhms")
        }
        
        local obs_count = _N
        if ("`verbose'" != "") {
            noi di as text "Downloaded " as result `obs_count' as text " observations."
        }
        
        if (`obs_count' == 0) {
            * An empty result is a result: success 1, as in Python and R,
            * with the core columns (#335, #259; JP, D4, 7 Dec 2026). It
            * returned success 0 and successcode 0 here, and success 1 on the
            * other empty exits.
            noi di as text "No data found for the specified query."
            * no_data, or with diagnose indicator_not_found: the status is
            * set on every call (spec query_status_rule; #467)
            local _nd_status "`query_status'"
            if inlist("`_nd_status'", "", "ok", "partial") local _nd_status = cond("`diagnose'" != "", "indicator_not_found", "no_data")
            _unicef_empty_long, `raw' `simplify' `char' status("`_nd_status'") indicator("`indicator'") dataflow("`dataflow'") countries("`countries'") start("`start_year'") end("`end_year'")
            if ("`_wfmt'" != "" & "`raw'" == "") _unicef_pivot_wide, format(`_wfmt') pivot(`_wpivot') indicators(`indicator_requested')
            return local indicator "`indicator'"
            return local dataflow "`dataflow'"
            return local countries "`countries'"
            return scalar success = 1
            return scalar successcode = 0
            return local obs_count = "0"
            return local query_status "`_nd_status'"
            if ("`_nd_status'" == "no_data") return local message "`indicator': the request returned no data; diagnose tells why"
            else return local message "No data found for the specified query"
            exit
        }
        
        * =====================================================================
        * #### 8. Data Cleaning & Labels ####
        * =====================================================================
        * Rename, standardize, and label variables (aligned with R/Python)

        if ("`raw'" == "") {

            * =================================================================
            * OPTIMIZED: Batch rename, label, and destring operations
            * v1.3.2: Reduced from ~50 individual commands to batch operations
            * =================================================================
            
            quietly {
                * --- Batch rename: lowercase API columns to standard names ---
                * Check and rename in single pass (avoids 30+ separate rename calls)
                local renames ""
                local renames "`renames' INDICATOR:indicator"
                local renames "`renames' ref_area:iso3 REF_AREA:iso3"
                local renames "`renames' time_period:period TIME_PERIOD:period"
                local renames "`renames' obs_value:value OBS_VALUE:value"
                local renames "`renames' unit_measure:unit UNIT_MEASURE:unit"
                local renames "`renames' wealth_quintile:wealth WEALTH_QUINTILE:wealth"
                local renames "`renames' lower_bound:lb LOWER_BOUND:lb"
                local renames "`renames' upper_bound:ub UPPER_BOUND:ub"
                local renames "`renames' obs_status:status OBS_STATUS:status"
                local renames "`renames' data_source:source DATA_SOURCE:source"
                local renames "`renames' ref_period:refper REF_PERIOD:refper"
                local renames "`renames' country_notes:notes COUNTRY_NOTES:notes"
                local renames "`renames' maternal_edu_lvl:matedu MATERNAL_EDU_LVL:matedu"

                * MG_FLOW has no ref_area: iso3 is the country of origin
                * (ref_area_orig), the variable countries() filters;
                * ref_area_dest is kept (#226). As in Python and R.
                _unicef_country_var
                if ("`r(var)'" == "ref_area_orig") rename ref_area_orig iso3
                
                foreach pair of local renames {
                    gettoken oldname newname : pair, parse(":")
                    local newname = subinstr("`newname'", ":", "", 1)
                    * exact: ref_area abbreviated ref_area_dest once
                    * ref_area_orig was iso3 (MG_FLOW), and the rename
                    * stopped with r(110), iso3 already defined (#226).
                    capture confirm variable `oldname', exact
                    if (_rc == 0) {
                        rename `oldname' `newname'
                    }
                }
                
                * Handle special cases: API duplicate column naming creates v4, v6
                capture confirm variable v4
                if (_rc == 0) rename v4 indicator_name
                capture confirm variable unitofmeasure
                if (_rc == 0) rename unitofmeasure unit_name
                capture confirm variable v6
                if (_rc == 0) rename v6 sex_name
                capture confirm variable wealthquintile
                if (_rc == 0) rename wealthquintile wealth_name
                capture confirm variable observationstatus
                if (_rc == 0) rename observationstatus status_name
                
                * Handle case-sensitive columns (sex, age, residence)
                foreach v in sex age residence {
                    local V = upper("`v'")
                    capture confirm variable `V'
                    if (_rc == 0) rename `V' `v'
                }
            }
            
            * --- Batch label variables (single quietly block) ---
            quietly {
                * Define labels in compact format: varname "label"
                local varlabels `""iso3" "ISO3 country code""'
                local varlabels `"`varlabels' "country" "Country name""'
                local varlabels `"`varlabels' "indicator" "Indicator code""'
                local varlabels `"`varlabels' "indicator_name" "Indicator name""'
                local varlabels `"`varlabels' "period" "Time period (year)""'
                local varlabels `"`varlabels' "value" "Observation value""'
                local varlabels `"`varlabels' "unit" "Unit of measure code""'
                local varlabels `"`varlabels' "unit_name" "Unit of measure""'
                local varlabels `"`varlabels' "sex" "Sex code""'
                local varlabels `"`varlabels' "sex_name" "Sex""'
                local varlabels `"`varlabels' "age" "Age group""'
                local varlabels `"`varlabels' "wealth" "Wealth quintile code""'
                local varlabels `"`varlabels' "wealth_name" "Wealth quintile""'
                local varlabels `"`varlabels' "residence" "Residence type""'
                local varlabels `"`varlabels' "matedu" "Maternal education level""'
                * The two dimensions added in 3.0.0 had no label (#348). Not
                * "(ISCED 2011)": the codes served include aggregates
                * (AGG_3S_H) as well as ISCED levels.
                local varlabels `"`varlabels' "education_level" "Education level""'
                local varlabels `"`varlabels' "disability_status" "Disability status""'
                local varlabels `"`varlabels' "lb" "Lower confidence bound""'
                local varlabels `"`varlabels' "ub" "Upper confidence bound""'
                local varlabels `"`varlabels' "status" "Observation status code""'
                local varlabels `"`varlabels' "status_name" "Observation status""'
                local varlabels `"`varlabels' "source" "Data source""'
                local varlabels `"`varlabels' "refper" "Reference period""'
                local varlabels `"`varlabels' "notes" "Country notes""'
                
                * Apply labels only if variable exists
                local _nlabwords : word count `varlabels'
                local i = 1
                while (`i' <= `_nlabwords') {
                    local varname : word `i' of `varlabels'
                    local ++i
                    local varlbl : word `i' of `varlabels'
                    local ++i
                    capture confirm variable `varname'
                    if (_rc == 0) {
                        label variable `varname' `"`varlbl'"'
                    }
                }
            }
            
            * --- Add country names (ISO3 -> name) from the shipped YAML ---
            *
            * This used to merge `_unicefdata_countries.dta`, a binary the
            * package has never shipped: the `confirm file` guard failed in
            * silence, so `country` - position 2 of the MINIMAL cross-platform
            * schema, returned by Python and R on every fetch and documented
            * throughout this help - never appeared in Stata (roadmap R6). The
            * same phantom path was also the broken manifest entry that made
            * `net install` abort r(601).
            *
            * The lookup now reads `_unicefdata_countries.yaml`, which IS
            * shipped and is refreshed by the metadata sync, so there is one
            * source of truth and no binary to keep in step.
            quietly {
                capture _unicef_add_country_name
            }
            
            * --- Optimized period conversion (handle YYYY-MM format) ---
            capture {
                * Check if period contains "-" (YYYY-MM format)
                gen _has_month = strpos(period, "-") > 0
                gen _year = real(substr(period, 1, 4))
                gen _month = real(substr(period, 6, 2)) if _has_month == 1
                replace _month = 0 if _has_month == 0
                * A double (#238). With no type it was a float, which moves in
                * steps of about 0.000244 near 2016: 2015-12 came out as
                * 2015.9166 and 2019-01 as 2019.0834, where Python and R give
                * 2015.9166667 and 2019.0833333, and Stata code testing a
                * monthly period for equality could miss. wide_indicators and
                * wide_attributes keep the type through the reshape.
                gen double period_num = _year + _month/12
                drop period _has_month _year _month
                rename period_num period
                label variable period "Time period (year)"
            }
            
            * --- OPTIMIZED: Single destring call for multiple variables ---
            * v1.3.2: Replaced 4 separate destring calls with one
            capture {
                * Build list of string variables that need conversion
                local to_destring ""
                foreach v in period value lb ub {
                    capture confirm string variable `v'
                    if (_rc == 0) local to_destring "`to_destring' `v'"
                }
                if ("`to_destring'" != "") {
                    destring `to_destring', replace force
                }
            }
            
            * =================================================================
            * #### 8b. Diagnose: Client-Side Year Filter & Classification ####
            * =================================================================
            * When diagnose is set, data was fetched without year filter.
            * Apply year filter client-side and classify empty results.

            if ("`diagnose'" != "") {
                * --- Classify empty fetch (no year filter was applied) ---
                if (_N == 0) {
                    * Fetch returned nothing — classify as indicator or country not found
                    * Probe without country filter to distinguish
                    local query_status "indicator_not_found"
                    local query_msg "Indicator '`indicator'' returned no data from any dataflow."

                    * TODO: probe without country filter to detect country_not_found
                    * (requires a second fetch; deferred to avoid latency)

                    return local query_status "`query_status'"
                    return local message "`query_msg'"
                    return local indicator "`indicator'"
                    return local dataflow "`dataflow'"
                    return local countries "`countries'"
                    return scalar success = 1
                    return scalar successcode = 0
                    return local obs_count = "0"
                    if (`noerror_flag' == 0) {
                        noi di as text ""
                        noi di as text "Note: `query_msg'"
                    }
                    _unicef_empty_long, `raw' `simplify' `char' status("`query_status'") indicator("`indicator'") dataflow("`dataflow'") countries("`countries'") start("`start_year'") end("`end_year'")
                    if ("`_wfmt'" != "" & "`raw'" == "") _unicef_pivot_wide, format(`_wfmt') pivot(`_wpivot') indicators(`indicator_requested')
                    exit
                }

                * --- The requested countries first ---
                * The fetch is not narrowed to them (the paged request has
                * no country segment): classified over every country, a
                * request for 2035 for a country last served in 2015 was
                * told the nearest year was another country's 2020. When no
                * row is for them, the country status stands. (#201 review.)
                noisily _unicef_keep_countries iso3, countries(`countries') indicator(`indicator')
                if ("`r(status)'" != "") local query_status "`r(status)'"
                local _cty_message `"`r(message)'"'
                local _cty_available "`r(available)'"
                local _cty_done 1

                * --- Client-side year filter ---
                capture confirm variable period
                if (_rc == 0 & _N > 0 & (`start_year' > 0 | `end_year' > 0)) {
                    local _yl = cond(`has_year_list' == 1 & "`circa'" == "", "list(`year_list')", "")
                    _unicef_year_miss period, start(`start_year') end(`end_year') `_yl' indicator(`indicator') countries(`countries')
                    if ("`r(query_status)'" != "") {
                        * Data exists for indicator+country but not for requested year(s)
                        local query_msg `"`r(message)'"'
                        local _ym_status "`r(query_status)'"
                        return add
                        return local indicator "`indicator'"
                        return local dataflow "`dataflow'"
                        return local countries "`countries'"
                        return scalar success = 1
                        return scalar successcode = 0
                        return local obs_count = "0"

                        if (`noerror_flag' == 0) {
                            noi di as text ""
                            noi di as text "Note: `query_msg'"
                        }

                        _unicef_empty_long, `raw' `simplify' `char' status("`_ym_status'") indicator("`indicator'") dataflow("`dataflow'") countries("`countries'") start("`start_year'") end("`end_year'")
                        if ("`_wfmt'" != "" & "`raw'" == "") _unicef_pivot_wide, format(`_wfmt') pivot(`_wpivot') indicators(`indicator_requested')
                        exit
                    }
                }

                * If we get here with data, set ok status
                if (_N > 0) {
                    local query_status "ok"
                }
            }

            * =================================================================
            * #### 9. Disaggregation Filtering ####
            * =================================================================
            * Filter by sex, age, wealth, residence, maternal_edu

            * One rule for every dimension, shared with Python and R - see
            * _unicef_select_dim and _unicef_default_code at the end of this
            * file, and the cases in tests/fixtures/selection_cases.txt (QA
            * DL-15). A selection the user made: those codes, or ALL. No
            * selection: _T wherever it is served, whatever the metadata says;
            * where it is not, age takes the first served of _T Y0T4 Y0T14
            * Y0T17 Y15T49 ALLAGE, disability PD, and any other dimension
            * keeps every value. A dimension this indicator does not have was
            * already reported as unsupported before the fetch.
            *
            * Before 3 Dec 2026 the default was the value set before the fetch
            * from disaggregations_with_totals, with a NUTRITION special case
            * (age Y0T4): NT_ANT_HAZ_NE2 for ETH serves _T and month bands but
            * no Y0T4, and kept every band - 109 rows where Python and R
            * return 7.
            *
            * Where a default leaves out other values the data serve, the user
            * is told which (_dn_* below; the same note as Python and R).

            * The countries first, as in Python and R: the selections and the
            * note then see only the requested countries' values, and a
            * country that has no data is told apart from a selection that
            * matches nothing (r(query_status) country_not_found vs
            * filtered_to_empty). Before 3.0.0 the countries were filtered
            * after the selections, over every country's data. (With
            * diagnose they were filtered above, before the years.)
            if ("`_cty_done'" == "") {
                * The year filter was sent and rows came back only for other
                * countries: the requested ones may have data in other years.
                * Rerun without it (diagnose yearretry), which says which
                * (year_not_found / year_beyond_range) or that they have none
                * in any year (country_not_found), as Python and R do.
                * (4 Dec 2026: all three said "country_not_found" for
                * NT_ANT_HAZ_NE2, BGD, 2023, and BGD has data to 2022.)
                local _cty_retry = ("`year_opts'" != "" & "`yearretry'" == "" & "`diagnose'" == "" & "`bulk_download'" == "0")
                local _cty_nonote = cond(`_cty_retry', "nonote", "")
                noisily _unicef_keep_countries iso3, countries(`countries') indicator(`indicator') `_cty_nonote'
                if ("`r(status)'" == "country_not_found" & `_cty_retry') {
                    clear
                    * noisily: the command runs inside quietly {}, and a noisily inside
                    * the rerun does not override that, so its note was never shown.
                    noisily unicefdata `_cmdline' diagnose yearretry
                    return add
                    exit
                }
                if ("`r(status)'" != "" & `_cty_retry') noi di as text "Note: `r(message)'"
                if ("`r(status)'" != "") local query_status "`r(status)'"
                local _cty_message `"`r(message)'"'
                local _cty_available "`r(available)'"
            }
            local _sel_n0 = _N
            * Several indicators: every selection and default below is made
            * for each indicator on its own rows, and the rows are appended
            * again, as in Python and R (#336). Over the appended rows, a
            * default one indicator serves dropped the rows of another that
            * does not serve it: NT_ANT_HAZ_NE2 (age _T) with
            * PT_CHLD_Y0T4_REG (age Y0T4 only, no _T). Each indicator's
            * other dimensions come from the dataflow that served it and
            * its own metadata. One indicator: one pass, as before.
            local _sel_inds ""
            capture confirm string variable indicator, exact
            if (_rc == 0) {
                quietly levelsof indicator, local(_sel_served) clean
                * In the order asked for
                foreach _sel_w of local indicator {
                    local _sel_w = upper("`_sel_w'")
                    if (`: list _sel_w in _sel_served') local _sel_inds "`_sel_inds' `_sel_w'"
                }
                local _sel_rest : list _sel_served - _sel_inds
                local _sel_inds "`_sel_inds' `_sel_rest'"
            }
            local _sel_k : word count `_sel_inds'
            if (`_sel_k' > 1) {
                tempfile _sel_in _sel_out _sel_cur
                quietly save "`_sel_in'"
            }
            else local _sel_inds "_one_"
            local _sel_first 1
            local _series_all ""
            foreach _sel_ind of local _sel_inds {
                local _sel_label "`indicator'"
                local _sel_flow "`dataflow'"
                local _sel_totals "`disagg_totals'"
                if (`_sel_k' > 1) {
                    use "`_sel_in'", clear
                    quietly keep if indicator == "`_sel_ind'"
                    local _sel_label "`_sel_ind'"
                    * The dataflow that served it (indicator=dataflow pairs
                    * from the fetch loop), and its own totals
                    local _sel_flow ""
                    foreach _sel_p of local multi_ind_flows {
                        local _sel_eq = strpos("`_sel_p'", "=")
                        if (upper(substr("`_sel_p'", 1, `_sel_eq' - 1)) == "`_sel_ind'") local _sel_flow = substr("`_sel_p'", `_sel_eq' + 1, .)
                    }
                    local _sel_totals ""
                    capture {
                        _unicef_get_disagg_totals, indicator("`_sel_ind'") metadatapath("`metadata_path'")
                        local _sel_totals "`r(disagg_totals)'"
                    }
                }
                local _dn_n 0
                local _dn_opt ""
                local _dn_noopt ""
                foreach _sd in sex age wealth residence maternal_edu education_level disability {
                    local _sd_var "`_sd'"
                    local _sd_us `user_spec_`_sd''
                    if ("`_sd'" == "maternal_edu") {
                        local _sd_var "matedu"
                        local _sd_us `user_spec_matedu'
                    }
                    if ("`_sd'" == "education_level") local _sd_us `user_spec_edulvl'
                    if ("`_sd'" == "disability") local _sd_var "disability_status"
                    * A variable with no value in this indicator's rows is a
                    * dimension it does not have: the variable is there for
                    * another indicator's rows (several indicators from
                    * different dataflows). As when it is missing, and as in
                    * Python and R; it said filter_not_served "returning 0
                    * rows" and kept every row (#479).
                    capture confirm variable `_sd_var'
                    local _sd_none = (_rc != 0)
                    if (!`_sd_none' & _N > 0) {
                        quietly count if !missing(`_sd_var')
                        local _sd_none = (r(N) == 0)
                    }
                    if (`_sd_none') {
                        * A selection on a dimension this indicator does not
                        * have: ignored, said, and kept for r() (#463)
                        if (`_sd_us') {
                            local _da_dim "`_sd'"
                            if ("`_sd'" == "wealth") local _da_dim "wealth_quintile"
                            if ("`_sd'" == "maternal_edu") local _da_dim "maternal_edu_lvl"
                            if ("`_sd'" == "disability") local _da_dim "disability_status"
                            noisily _unicef_dim_absent, dim(`_da_dim') values("``_sd''") indicator("`_sel_label'") dataflow("`_sel_flow'") metadatapath("`metadata_path'")
                            if ("`r(absent)'" == "1") {
                                local ++_dw_n
                                local _dw_`_dw_n'_code "dimension_absent"
                                local _dw_`_dw_n'_msg `"`r(message)'"'
                                local _dw_`_dw_n'_hint `"`r(hint)'"'
                            }
                        }
                        continue
                    }
                    * noisily: this section runs under -quietly-, and a program
                    * called there cannot show "as text" output with noi di
                    * (only "as error" gets through) - which is why the old
                    * blocks' "values present" line was never seen.
                    if (`_sd_us') {
                        * Codes not served: said and kept for r() (#468); the
                        * label is the output column, as in Python and R
                        local _fns_lab "`_sd_var'"
                        if ("`_sd'" == "wealth") local _fns_lab "wealth_quintile"
                        if ("`_sd'" == "maternal_edu") local _fns_lab "maternal_edu_lvl"
                        local _fns_n 0
                        noisily _unicef_select_dim `_sd_var', values("``_sd''") name(`_sd') label(`_fns_lab') indicator("`_sel_label'") userspec `verbose'
                        forvalues _fns_j = 1/`_fns_n' {
                            local ++_dw_n
                            local _dw_`_dw_n'_code "filter_not_served"
                            local _dw_`_dw_n'_msg `"`_fns_`_fns_j'_msg'"'
                            local _dw_`_dw_n'_hint `"`_fns_`_fns_j'_hint'"'
                        }
                    }
                    else if ("`nofilter_option'" == "") {
                        * nofilter: no defaults - every value served is kept (only
                        * the user's own selections apply), as before 3 Dec 2026
                        _unicef_default_code `_sd_var', name(`_sd')
                        local _sd_def "`r(code)'"
                        if ("`_sd_def'" != "") {
                            quietly levelsof `_sd_var', local(_sd_lv) clean
                            local _sd_oth : list _sd_lv - _sd_def
                            noisily _unicef_select_dim `_sd_var', values("`_sd_def'") name(`_sd') `verbose'
                            if ("`_sd'" == "age") local age "`_sd_def'"
                            if ("`_sd_oth'" != "") {
                                local ++_dn_n
                                local _dn_`_dn_n' "`_sd': `_sd_def' (default); also `_sd_oth'"
                                if ("`_dn_opt'" == "") local _dn_opt "`_sd'(`: word 1 of `_sd_oth'')"
                            }
                        }
                        else if ("`verbose'" != "") {
                            noi di as text "  `_sd': no _T served; keeping every value"
                        }
                    }
                }

                *-------------------------------------------------------------------
                * Every other dimension (SCH_TYPE, HCF_TYPE, HEAD_OF_HOUSE, ...)
                *-------------------------------------------------------------------
                * The dataflow's schema names them (filter_dim_names), the
                * indicator metadata may add more. Same rule as Python and R: _T
                * wherever it is served. Before, only dimensions the metadata
                * listed in disaggregations_with_totals were collapsed, and
                * ethnic_group never was.
                *
                * The schema read is that of the dataflow that served the data,
                * as in Python. filter_dim_names is the first guess's, made before
                * the fetch from the indicator metadata: with an indicator the
                * metadata does not link to its dataflow (an older installed
                * copy, or dataflow() named by hand) that was GLOBAL_DATAFLOW, so
                * SUB_DOMAIN was never defaulted and ED_FLS_NUM_ITEMS for NGA kept
                * 5 rows where Python and R keep 1 (#227).
                local _od_dims "`filter_dim_names'"
                if (`: word count `_sel_flow'' == 1 & "`_sel_flow'" != "`primary_dataflow'") {
                    capture __unicef_get_indicator_filters, dataflow("`_sel_flow'")
                    if (_rc == 0) local _od_dims = lower("`r(filter_eligible_dimensions)'")
                }
                local _od_list = lower("`_od_dims' `_sel_totals'")
                * The series key of circa, latest and mrv takes these too, with
                * nofilter as well (#274): they tell one series from another.
                local _series_od "`_od_list'"
                local _series_all "`_series_all' `_od_list'"
                * nofilter: no defaults here either
                if ("`nofilter_option'" != "") local _od_list ""
                local _od_list : list uniq _od_list
                * Sorted, so the note lists them in the same order as Python and R.
                local _od_list : list sort _od_list
                local _od_t "_T"
                foreach _dv of local _od_list {
                    if inlist("`_dv'", "sex", "age", "wealth_quintile", "residence", "maternal_edu_lvl", "education_level", "disability_status") {
                        continue
                    }
                    if inlist("`_dv'", "ref_area", "indicator", "time_period", "unit_measure") {
                        continue
                    }
                    capture confirm string variable `_dv', exact
                    if (_rc == 0) {
                        quietly count if `_dv' == "_T"
                        if (r(N) > 0) {
                            quietly levelsof `_dv', local(_od_lv) clean
                            local _od_oth : list _od_lv - _od_t
                            keep if `_dv' == "_T"
                            if ("`verbose'" != "") {
                                noi di as text "  `_dv': filtered to _T"
                            }
                            if ("`_od_oth'" != "") {
                                local ++_dn_n
                                local _dn_`_dn_n' "`_dv': _T (default); also `_od_oth'"
                                local _dn_noopt = cond("`_dn_noopt'" == "", "`_dv'", "`_dn_noopt', `_dv'")
                            }
                        }
                    }
                }

                * The note: one line per dimension a default narrowed, then how
                * to get the rest.Before, a "Disaggregated data available" line
                * was printed before the selection, for five dimensions only,
                * and marked "(Default)" whatever the selection kept.
                if (`_dn_n' > 0) {
                    noi di as text "Note: `_sel_label' - defaults applied; other values are available:"
                    forvalues _dn_i = 1/`_dn_n' {
                        noi di as text "  `_dn_`_dn_i''"
                    }
                    if ("`_dn_opt'" != "") {
                        noi di as text "  Select them with the option, e.g. `_dn_opt', or ALL for every value."
                    }
                    if ("`_dn_noopt'" != "") {
                        noi di as text "  `_dn_noopt': no option; raw returns every value."
                    }
                }
                if (`_sel_k' > 1) {
                    if (`_sel_first') quietly save "`_sel_out'"
                    else {
                        quietly save "`_sel_cur'", replace
                        use "`_sel_out'", clear
                        append using "`_sel_cur'"
                        quietly save "`_sel_out'", replace
                    }
                    local _sel_first 0
                }
            }
            if (`_sel_k' > 1) {
                use "`_sel_out'", clear
                local _series_od : list uniq _series_all
            }

            * Defaults keep only values that are served, so 0 observations
            * here means a selection the user made matched nothing.
            if (_N == 0 & `_sel_n0' > 0) local query_status "filtered_to_empty"

        }
        
        *-----------------------------------------------------------------------
        * raw: the countries and the user's own selections, no default
        *-----------------------------------------------------------------------
        * The variables keep the names served (ref_area, sex, wealth_quintile,
        * ...). Same rule as Python and R. Before 3.0.0 raw ignored both (the
        * country filter looked for iso3), and then failed with r(110).

        if ("`raw'" != "") {
            * As above: rows only for other countries in the years asked for
            * means a rerun without them.
            local _cty_retry = ("`year_opts'" != "" & "`yearretry'" == "" & "`diagnose'" == "" & "`bulk_download'" == "0")
            local _cty_nonote = cond(`_cty_retry', "nonote", "")
            * ref_area, or ref_area_orig in MG_FLOW (#226)
            _unicef_country_var
            noisily _unicef_keep_countries `r(var)', countries(`countries') indicator(`indicator') `_cty_nonote'
            if ("`r(status)'" == "country_not_found" & `_cty_retry') {
                clear
                * noisily: the command runs inside quietly {}, and a noisily inside
                * the rerun does not override that, so its note was never shown.
                noisily unicefdata `_cmdline' diagnose yearretry
                return add
                exit
            }
            if ("`r(status)'" != "" & `_cty_retry') noi di as text "Note: `r(message)'"
            if ("`r(status)'" != "") local query_status "`r(status)'"
            local _cty_message `"`r(message)'"'
            local _cty_available "`r(available)'"
            * With diagnose the fetch had no year filter: apply it here, on
            * time_period as served. Without this, raw diagnose (and the
            * rerun for years with no data) returned every year. (#201.)
            capture confirm variable time_period
            if (_rc == 0 & _N > 0 & "`diagnose'" != "" & (`start_year' > 0 | `end_year' > 0)) {
                local _yl = cond(`has_year_list' == 1 & "`circa'" == "", "list(`year_list')", "")
                _unicef_year_miss time_period, start(`start_year') end(`end_year') `_yl' indicator(`indicator') countries(`countries')
                if ("`r(query_status)'" != "") {
                    local query_msg `"`r(message)'"'
                    return add
                    return local indicator "`indicator'"
                    return local dataflow "`dataflow'"
                    return local countries "`countries'"
                    return scalar success = 1
                    return scalar successcode = 0
                    return local obs_count = "0"
                    if (`noerror_flag' == 0) {
                        noi di as text ""
                        noi di as text "Note: `query_msg'"
                    }
                    clear
                    exit
                }
            }
            local _sel_n0 = _N
            * Where this section's warnings start: they are put in indicator
            * order below (#477)
            local _dwr0 = `_dw_n'
            foreach _sd in sex age wealth residence maternal_edu education_level disability {
                local _rv "`_sd'"
                local _sd_us `user_spec_`_sd''
                if ("`_sd'" == "wealth") local _rv "wealth_quintile"
                if ("`_sd'" == "maternal_edu") {
                    local _rv "maternal_edu_lvl"
                    local _sd_us `user_spec_matedu'
                }
                if ("`_sd'" == "education_level") local _sd_us `user_spec_edulvl'
                if ("`_sd'" == "disability") local _rv "disability_status"
                if (!`_sd_us') continue
                * The indicators without this dimension: ignored, said for
                * each, and kept for r(), as without raw and as in Python and
                * R (#463). Every one when the variable is not in the data;
                * else each whose rows have no value in it: the variable is
                * there for another indicator's rows (several indicators from
                * different dataflows), and nothing was said (#479).
                local _da_inds ""
                capture confirm variable `_rv', exact
                if (_rc) local _da_inds "`indicator'"
                else {
                    local _da_req : list uniq indicator
                    capture confirm string variable indicator, exact
                    local _da_byind = (_rc == 0)
                    foreach _da_ind of local _da_req {
                        local _da_ind = upper("`_da_ind'")
                        if (`_da_byind') quietly count if indicator == "`_da_ind'"
                        else quietly count
                        local _da_rows = r(N)
                        if (`_da_byind') quietly count if indicator == "`_da_ind'" & !missing(`_rv')
                        else quietly count if !missing(`_rv')
                        if (`_da_rows' > 0 & r(N) == 0) local _da_inds "`_da_inds' `_da_ind'"
                    }
                }
                foreach _da_ind of local _da_inds {
                    local _da_ind = upper("`_da_ind'")
                    local _da_flow "`dataflow'"
                    foreach _da_p of local multi_ind_flows {
                        local _da_eq = strpos("`_da_p'", "=")
                        if (upper(substr("`_da_p'", 1, `_da_eq' - 1)) == "`_da_ind'") local _da_flow = substr("`_da_p'", `_da_eq' + 1, .)
                    }
                    noisily _unicef_dim_absent, dim(`_rv') values("``_sd''") indicator("`_da_ind'") dataflow("`_da_flow'") metadatapath("`metadata_path'")
                    if ("`r(absent)'" == "1") {
                        local ++_dw_n
                        local _dw_`_dw_n'_code "dimension_absent"
                        local _dw_`_dw_n'_msg `"`r(message)'"'
                        local _dw_`_dw_n'_hint `"`r(hint)'"'
                        local _dw_`_dw_n'_ind "`_da_ind'"
                    }
                }
                * Nothing to select: no string variable, or no value in it
                capture confirm string variable `_rv', exact
                if (_rc) continue
                quietly count if !missing(`_rv')
                if (r(N) == 0) continue
                * Codes not served: said per indicator and kept for r() (#468)
                local _fns_n 0
                noisily _unicef_select_dim `_rv', values("``_sd''") name(`_sd') label(`_rv') indicator("`=upper("`indicator'")'") userspec raw `verbose'
                forvalues _fns_j = 1/`_fns_n' {
                    local ++_dw_n
                    local _dw_`_dw_n'_code "filter_not_served"
                    local _dw_`_dw_n'_msg `"`_fns_`_fns_j'_msg'"'
                    local _dw_`_dw_n'_hint `"`_fns_`_fns_j'_hint'"'
                    local _dw_`_dw_n'_ind "`_fns_`_fns_j'_ind'"
                }
            }
            * Several indicators: the warnings above are in dimension order,
            * then indicator. Put them in indicator order (as requested), each
            * indicator's in dimension order, as without raw and as Python and
            * R, which select each indicator on its own (#477).
            if (`: word count `indicator'' > 1 & `_dw_n' > `_dwr0' + 1) {
                local _dwr_ord ""
                * Each indicator once: one requested twice would list its
                * slots twice and push another's out (review of #483)
                local _dwr_inds = upper("`indicator'")
                local _dwr_inds : list uniq _dwr_inds
                foreach _dwr_i of local _dwr_inds {
                    forvalues _dwr_s = `=`_dwr0' + 1'/`_dw_n' {
                        if (upper("`_dw_`_dwr_s'_ind'") == upper("`_dwr_i'")) local _dwr_ord "`_dwr_ord' `_dwr_s'"
                    }
                }
                forvalues _dwr_s = `=`_dwr0' + 1'/`_dw_n' {
                    if (!`: list _dwr_s in _dwr_ord') local _dwr_ord "`_dwr_ord' `_dwr_s'"
                }
                local _dwr_k 0
                foreach _dwr_s of local _dwr_ord {
                    local ++_dwr_k
                    local _dwr_`_dwr_k'_code "`_dw_`_dwr_s'_code'"
                    local _dwr_`_dwr_k'_msg `"`_dw_`_dwr_s'_msg'"'
                    local _dwr_`_dwr_k'_hint `"`_dw_`_dwr_s'_hint'"'
                }
                forvalues _dwr_k = 1/`=`_dw_n' - `_dwr0'' {
                    local _dwr_s = `_dwr0' + `_dwr_k'
                    local _dw_`_dwr_s'_code "`_dwr_`_dwr_k'_code'"
                    local _dw_`_dwr_s'_msg `"`_dwr_`_dwr_k'_msg'"'
                    local _dw_`_dwr_s'_hint `"`_dwr_`_dwr_k'_hint'"'
                }
            }
            if (_N == 0 & `_sel_n0' > 0) local query_status "filtered_to_empty"
        }

        *-----------------------------------------------------------------------
        * circa, latest and mrv: the preferred source in a calendar year (#480)
        *-----------------------------------------------------------------------
        * In a calendar year, the source the data marks as preferred
        * (data_source_priority 1) over another (0); said after latest and
        * mrv as source_priority_used where that year is chosen and the plain
        * choice would have returned a row set aside. raw does not take these
        * options. As in Python and R, before the exact duplicates are
        * dropped (review of #484).
        local _sp_aside 0
        if (("`circa'" != "" | "`latest'" != "" | `mrv' > 0) & _N > 0) {
            * The plain choice, as below: circa's targets or the year list
            local _sp_t ""
            local _sp_y ""
            if ("`circa'" != "" & `has_year_list' == 1) local _sp_t "`year_list'"
            else if ("`circa'" != "" & `start_year' > 0) {
                local _sp_t "`start_year'"
                if (`end_year' != `start_year') local _sp_t "`start_year' `end_year'"
            }
            else if (`has_year_list' == 1) local _sp_y "`year_list'"
            tempfile _sp_file
            _unicef_prefer_priority, extra(`_series_od') saving("`_sp_file'") ///
                targets(`_sp_t') years(`_sp_y') `latest' mrv(`mrv') `dropna'
        }

        *-----------------------------------------------------------------------
        * Exact duplicates: dropped, with a note (keepduplicates keeps them)
        *-----------------------------------------------------------------------
        * Every variable identical. The same in Python and R. Before 3.0.0
        * Stata kept them, Python raised an error and R kept them.

        if ("`raw'" == "" & "`keepduplicates'" == "" & _N > 0) {
            local _dup_n0 = _N
            * capture: a strL variable can refuse it; nothing is dropped then
            capture duplicates drop
            if (_N < `_dup_n0') {
                noi di as text "(" as result `_dup_n0' - _N as text " exact duplicate observations dropped; keepduplicates keeps them)"
            }
        }

        *-----------------------------------------------------------------------
        * Apply year list filter (non-contiguous years)
        *-----------------------------------------------------------------------
        
        if (`has_year_list' == 1) {
            capture confirm variable period
            if (_rc == 0) {
                * Not on 0 observations (a country with no data): the
                * matching ended with r(2000) after the country note, where
                * Python and R return 0 rows and country_not_found. #208.
                if ("`circa'" != "" & _N > 0) {
                    * Circa mode: find closest year for each country
                    * For each target year, find closest available period per country(-indicator)
                    
                    if ("`verbose'" != "") {
                        noi di as text "Applying circa matching for years: " as result "`year_list'"
                    }
                    
                    * Each source row's id: a row nearest two targets is one row (#479)
                    gen long _circa_rid = _n
                    tempfile orig_data
                    save "`orig_data'", replace
                    
                    * Drop missing values before finding closest
                    capture confirm variable value
                    if (_rc == 0) {
                        drop if missing(value)
                    }
                    
                    tempfile closest_results
                    local first_target = 1
                    
                    foreach target of local year_list {
                        use "`orig_data'", clear
                        capture confirm variable value
                        if (_rc == 0) {
                            drop if missing(value)
                        }
                        * A row with no period is never a candidate, as in
                        * Python and R: a series whose every period was missing
                        * kept its rows (missing == missing) (#479)
                        drop if missing(period)
                        
                        * Calculate distance from target
                        gen double _dist = abs(period - `target')
                        
                        * Sets `_circa_by' to the full series key; see
                        * _unicef_circa_key at the foot of this file for why it is
                        * built from a list of dimensions rather than by exclusion.
                        _unicef_circa_key, extra(`_series_od')
                        * (_dist period): on a tie the earlier year, as in Python and R;
                        * every row of that period stays (two sources: #473)
                        bysort iso3 `_circa_by' (_dist period): keep if _dist == _dist[1] & period == period[1]
                        
                        gen _target_year = `target'
                        drop _dist
                        
                        if (`first_target' == 1) {
                            save "`closest_results'", replace
                            local first_target = 0
                        }
                        else {
                            append using "`closest_results'"
                            save "`closest_results'", replace
                        }
                    }
                    
                    * Remove duplicates (same obs closest to multiple targets)
                    use "`closest_results'", clear
                    * circa_year_used: said, and kept for r(), before the duplicates go (a
                    * row nearest two targets substitutes for both) (#469)
                    local _cu_n 0
                    noisily _unicef_circa_used
                    forvalues _cu_j = 1/`_cu_n' {
                        local ++_dw_n
                        local _dw_`_dw_n'_code "circa_year_used"
                        local _dw_`_dw_n'_msg `"`_cu_`_cu_j'_msg'"'
                        local _dw_`_dw_n'_hint `"`_cu_`_cu_j'_hint'"'
                    }
                    * The same source row nearest two targets: once. Only that: two
                    * rows alike in every column are exact duplicates, which the
                    * duplicates step above dropped or, with keepduplicates, kept,
                    * as without circa; circa dropped them whatever keepduplicates
                    * said (#479). It dropped every row sharing the series and
                    * period before, a second source among them (#473).
                    bysort _circa_rid: keep if _n == 1
                    drop _circa_rid _target_year
                }
                else if ("`circa'" == "") {
                    * Strict filter: keep only exact matches
                    gen _keep_year = 0
                    foreach yr of local year_list {
                        replace _keep_year = 1 if period == `yr'
                    }
                    keep if _keep_year == 1
                    drop _keep_year
                    
                    if ("`verbose'" != "") {
                        noi di as text "Filtered to years: " as result "`year_list'"
                    }
                }
            }
        }
        else if ("`circa'" != "" & `start_year' > 0 & _N > 0) {
            * Circa mode with single year or range (find closest to endpoints).
            * Not on 0 observations: see the year-list block above (#208).
            capture confirm variable period
            if (_rc == 0) {
                if (`start_year' == `end_year') {
                    * Single year circa
                    local target_years "`start_year'"
                }
                else {
                    * Range circa - use start and end as targets
                    local target_years "`start_year' `end_year'"
                }
                
                if ("`verbose'" != "") {
                    noi di as text "Applying circa matching for: " as result "`target_years'"
                }
                
                * Each source row's id: a row nearest two targets is one row (#479)
                gen long _circa_rid = _n
                tempfile orig_data
                save "`orig_data'", replace
                
                capture confirm variable value
                if (_rc == 0) {
                    drop if missing(value)
                }
                
                tempfile closest_results
                local first_target = 1
                
                foreach target of local target_years {
                    use "`orig_data'", clear
                    capture confirm variable value
                    if (_rc == 0) {
                        drop if missing(value)
                    }
                    * A row with no period is never a candidate (#479): see above
                    drop if missing(period)
                    
                    gen double _dist = abs(period - `target')
                    
                    * Sets `_circa_by' to the full series key; see
                    * _unicef_circa_key at the foot of this file for why it is
                    * built from a list of dimensions rather than by exclusion.
                    _unicef_circa_key, extra(`_series_od')
                    * (_dist period): on a tie the earlier year, as in Python and R;
                    * every row of that period stays (two sources: #473)
                    bysort iso3 `_circa_by' (_dist period): keep if _dist == _dist[1] & period == period[1]
                    
                    gen _target_year = `target'
                    drop _dist
                    
                    if (`first_target' == 1) {
                        save "`closest_results'", replace
                        local first_target = 0
                    }
                    else {
                        append using "`closest_results'"
                        save "`closest_results'", replace
                    }
                }
                
                use "`closest_results'", clear
                * circa_year_used: said, and kept for r(), before the duplicates go (a
                * row nearest two targets substitutes for both) (#469)
                local _cu_n 0
                noisily _unicef_circa_used
                forvalues _cu_j = 1/`_cu_n' {
                    local ++_dw_n
                    local _dw_`_dw_n'_code "circa_year_used"
                    local _dw_`_dw_n'_msg `"`_cu_`_cu_j'_msg'"'
                    local _dw_`_dw_n'_hint `"`_cu_`_cu_j'_hint'"'
                }
                * The same source row nearest two targets: once; exact duplicates
                * are the duplicates step's, as above (#479)
                bysort _circa_rid: keep if _n == 1
                drop _circa_rid _target_year
            }
        }
        
        * =====================================================================
        * #### 10. Latest & MRV Filters ####
        * =====================================================================
        * Most recent value selection (dropna, then latest or mrv)

        *-----------------------------------------------------------------------
        * dropna first, as in Python and R: mrv(2) dropna is the two most
        * recent values, where it took the two most recent periods and then
        * dropped those with no value (#479)
        *-----------------------------------------------------------------------
        if ("`dropna'" != "") {
            capture confirm variable value
            if (_rc == 0) {
                drop if missing(value)
            }
        }

        if ("`latest'" != "") {
            local _latest_ok 1
            capture confirm variable iso3
            if (_rc != 0) local _latest_ok 0
            capture confirm variable period
            if (_rc != 0) local _latest_ok 0
            capture confirm variable value
            if (_rc != 0) local _latest_ok 0
            if (`_latest_ok' == 1) {
                * Keep only non-missing values. A row with no period is never
                * a candidate, as in Python and R: it sorted last, so latest
                * returned it ("2015-Q1") (#479)
                drop if missing(value)
                drop if missing(period)

                * One row per series: the country, the indicator and every
                * dimension present, as for circa and in Python and R (#274).
                * It grouped by five dimensions, so disability(ALL) latest
                * kept one row per country, whichever sorted last.
                _unicef_circa_key, extra(`_series_od') nonote
                local group_vars "iso3 `_circa_by'"

                * Every row of the latest period of each series: two sources
                * in that year are both kept, and _unicef_no_total says so; it
                * kept one by sort order (#473)
                bysort `group_vars' (period): keep if period == period[_N]
            }
        }
        
        *-----------------------------------------------------------------------
        * Apply MRV (Most Recent Values) filter
        * FIXED in v2.0.3: Include disaggregation dimensions in grouping
        *-----------------------------------------------------------------------

        if (`mrv' > 0) {
            local _mrv_ok 1
            capture confirm variable iso3
            if (_rc != 0) local _mrv_ok 0
            capture confirm variable period
            if (_rc != 0) local _mrv_ok 0
            if (`_mrv_ok' == 1) {
                * A row with no period is never a candidate (#479): gsort
                * -period ranked it after the years, inside the n kept
                drop if missing(period)
                * No row left (every period missing): by makes no _rank on 0
                * observations, and keep if _rank failed with r(111)
                if (_N == 0) local _mrv_ok 0
            }
            if (`_mrv_ok' == 1) {
                * One series per group, as for latest (#274)
                _unicef_circa_key, extra(`_series_od') nonote
                local mrv_group_vars "iso3 `_circa_by'"

                * Sort by group and descending period, then rank within group
                * The n most recent periods, every row of each (#473); it kept
                * the first n rows
                gsort `mrv_group_vars' -period
                by `mrv_group_vars': gen _rank = sum(period != period[_n-1])
                keep if _rank <= `mrv'
                drop _rank
                sort `mrv_group_vars' period
            }
        }
        
        *-----------------------------------------------------------------------
        * The set-aside rows of the years chosen (#480), on the rows returned
        *-----------------------------------------------------------------------
        if (`_sp_aside' == 1) {
            local _sp_n 0
            noisily _unicef_prefer_priority, extra(`_series_od') used("`_sp_file'")
            forvalues _sp_j = 1/`_sp_n' {
                local ++_dw_n
                local _dw_`_dw_n'_code "source_priority_used"
                local _dw_`_dw_n'_msg `"`_sp_`_sp_j'_msg'"'
                local _dw_`_dw_n'_hint `"`_sp_`_sp_j'_hint'"'
            }
        }

        *-----------------------------------------------------------------------
        * A dimension with no total that splits a country-year (#470)
        *-----------------------------------------------------------------------
        * On the rows returned, after latest, mrv and circa and before a wide
        * layout, as in Python and R. Not with raw (no defaults: the rows as
        * served) nor nofilter (every value asked for). _series_od: the served
        * dataflow's dimensions; none (no schema): only data_source. In a wide
        * format the data_source hint says the layout splits those rows (#476).
        if ("`raw'" == "" & "`nofilter_option'" == "") {
            local _nt_n 0
            noisily _unicef_no_total, dims(`_series_od') `=cond("`_wfmt'" != "", "wide", "")'
            forvalues _nt_j = 1/`_nt_n' {
                local ++_dw_n
                local _dw_`_dw_n'_code "no_total_served"
                local _dw_`_dw_n'_msg `"`_nt_`_nt_j'_msg'"'
                local _dw_`_dw_n'_hint `"`_nt_`_nt_j'_hint'"'
            }
        }

        *-----------------------------------------------------------------------
        * indicator_name from the shipped metadata, by default (#241)
        *-----------------------------------------------------------------------
        * As Python and R. The data request serves no label column, so the
        * name was missing unless addmeta(indicator_name) asked for it. Not
        * with raw (Python and R add no column there); the wide layouts keep
        * only their own id columns, so it does not reach them.

        if ("`raw'" == "") {
            local _ind_yaml "`metadata_path'_unicefdata_indicators.yaml"
            if (!fileexists("`_ind_yaml'")) local _ind_yaml "`c(sysdir_plus)'_/_unicefdata_indicators.yaml"
            _unicef_fill_indicator_names, yaml("`_ind_yaml'")
        }

        *-----------------------------------------------------------------------
        * Add metadata columns (region, income_group) - NEW in v1.3.0
        *-----------------------------------------------------------------------
        
        if ("`addmeta'" != "") {
            * Parse requested metadata columns, one token at a time. All
            * country-level columns are data-driven from the shipped
            * country-aggregates store (Country-and-Region-Metadata ETL);
            * region / income_group / continent fall back to the embedded
            * tables inside their helpers when the store is unavailable.
            * Aggregate rows (non-ISO3 codes) stay empty/missing.
            local addmeta_lower = lower("`addmeta'")
            local addmeta_lower = subinstr("`addmeta_lower'", ",", " ", .)

            capture confirm variable iso3
            if (_rc == 0) {
                foreach _am of local addmeta_lower {
                    if ("`_am'" == "region") {
                        _unicef_add_region
                    }
                    else if ("`_am'" == "reporting_region") {
                        _unicef_add_region, generate(reporting_region)
                    }
                    else if ("`_am'" == "programme_region" | "`_am'" == "program_region") {
                        _unicef_add_region, programme
                    }
                    else if ("`_am'" == "income_group" | "`_am'" == "income") {
                        _unicef_add_income_group
                    }
                    else if ("`_am'" == "continent") {
                        _unicef_add_continent
                    }
                    else if ("`_am'" == "wb_region") {
                        capture drop wb_region
                        capture drop wb_region_code
                        capture _unicef_aggregates, assign generate(wb_region) type(WB_REG_GLOBAL) ///
                            toplevel varlabel("World Bank Region")
                        capture _unicef_aggregates, assign generate(wb_region_code) type(WB_REG_GLOBAL) ///
                            toplevel ascode varlabel("World Bank Region code")
                    }
                    else if ("`_am'" == "who_region") {
                        capture drop who_region
                        capture drop who_region_code
                        capture _unicef_aggregates, assign generate(who_region) type(WHO_REG_GLOBAL) ///
                            toplevel varlabel("WHO Region")
                        capture _unicef_aggregates, assign generate(who_region_code) type(WHO_REG_GLOBAL) ///
                            toplevel ascode varlabel("WHO Region code")
                    }
                    else if ("`_am'" == "sids") {
                        capture drop sids
                        capture _unicef_aggregates, assign generate(sids) type(UNSDG_REGION_GLOBAL) ///
                            typename("Small Island") flag varlabel("Small Island Developing State (UNSD)")
                    }
                    else if ("`_am'" == "ldc") {
                        capture drop ldc
                        capture _unicef_aggregates, assign generate(ldc) type(UNSDG_REGION_GLOBAL) ///
                            typename("Least Developed") flag varlabel("Least Developed Country (UNSD)")
                    }
                    else if ("`_am'" == "lldc") {
                        capture drop lldc
                        capture _unicef_aggregates, assign generate(lldc) type(UNSDG_REGION_GLOBAL) ///
                            typename("Land Locked") flag varlabel("Land Locked Developing Country (UNSD)")
                    }
                    else if ("`_am'" == "indicator_name") {
                        * Filled by default since #241 (above), except with
                        * raw. This fills what is still empty: a raw result,
                        * and a code the registry does not name, from the
                        * card (which falls back to the codelist name). Not
                        * with brief: it reads the codelist line, which is
                        * folded for long names, and keeps only the first
                        * line ("... DTP-containing" without "vaccine"); the
                        * full call returns the card's one-line name.
                        capture confirm variable indicator
                        if (_rc == 0) {
                            capture confirm variable indicator_name
                            if (_rc != 0) quietly gen str1 indicator_name = ""
                            quietly levelsof indicator, local(_am_inds) clean
                            foreach _am_ind of local _am_inds {
                                capture quietly _unicef_indicator_info, indicator("`_am_ind'")
                                if (_rc == 0 & `"`r(name)'"' != "") {
                                    quietly replace indicator_name = `"`r(name)'"' ///
                                        if indicator == "`_am_ind'" & indicator_name == ""
                                }
                            }
                            label variable indicator_name "Indicator name"
                        }
                    }
                    else if (inlist("`_am'", "indicator_category", "rdm", "definition", "sector") | ///
                             inlist("`_am'", "domain", "custodian", "data_sources", "sdg", "unit")) {
                        * indicator-level keys are handled elsewhere. Two
                        * inlist() calls: Stata takes at most 9 strings after a
                        * string first argument; one call with ten failed with
                        * r(130) "expression too long" for any addmeta() list.
                    }
                    else if ("`verbose'" != "") {
                        noi di as text "  (addmeta: unknown key '`_am'' ignored)"
                    }
                }
            }
        }
        
        *-----------------------------------------------------------------------
        * Add geo_type classification (country vs aggregate) - NEW in v1.3.0
        *-----------------------------------------------------------------------
        
        capture confirm variable iso3
        if (_rc == 0) {
            local regions_file ""
            * `noisily' here made findfile PRINT the resolved absolute path on
            * every fetch that has an iso3 column - into the results window and
            * into any log the user was keeping, which leaks the local username
            * in shared or published do-file logs. findfile sets r(fn) either
            * way, so the output bought nothing. Same class as the capture
            * noisily that defeated the silent-no-op contract in
            * _unicef_add_country_name.ado.
            capture findfile "_unicefdata_regions.yaml"
            if (_rc == 0) local regions_file "`r(fn)'"

            if ("`regions_file'" == "") {
                foreach candidate in ///
                    "`c(pwd)'/metadata/current/_unicefdata_regions.yaml" ///
                    "`c(pwd)'/stata/src/_/_unicefdata_regions.yaml" ///
                    "`:sysdir PLUS'_/_unicefdata_regions.yaml" {
                    if (fileexists("`candidate'")) {
                        local regions_file "`candidate'"
                        continue, break
                    }
                }
            }

            local aggregates ""
            if ("`regions_file'" != "") {
                tempname fh
                file open `fh' using "`regions_file'", read text
                file read `fh' line
                local in_regions 0
                while (r(eof)==0) {
                    local trimmed = strtrim("`line'")
                    * Check if we're entering the regions section
                    if (regexm("`trimmed'", "^regions:")) {
                        local in_regions 1
                    }
                    * If we're in regions section, extract region codes
                    else if (`in_regions' == 1) {
                        * Check for end of regions section (unindented key or blank line)
                        if ("`trimmed'" == "" | (substr("`line'", 1, 1) != " " & regexm("`trimmed'", "^[a-z_]+:"))) {
                            local in_regions 0
                        }
                        * Extract region code (e.g., "  CODE: 'Region Name'" -> CODE)
                        else if (regexm("`trimmed'", "^([A-Za-z0-9_]+):")) {
                            local code = regexs(1)
                            local aggregates "`aggregates' `code'"
                        }
                    }
                    file read `fh' line
                }
                file close `fh'
            }

            * CL_WORLD_REGIONS misses whole families the warehouse serves (AU,
            * SDGRC, UNICEF_ROSA, ...). Union in the codes of the country-
            * aggregates store (Country-and-Region-Metadata ETL) so the same
            * REF_AREAs are aggregates in Stata, R and Python. Same quiet
            * findfile contract as above (no path leaks into logs).
            local aggstore_file ""
            capture findfile "_unicefdata_country_aggregates.yaml"
            if (_rc == 0) local aggstore_file "`r(fn)'"
            if ("`aggstore_file'" == "") {
                foreach candidate in ///
                    "`c(pwd)'/metadata/current/_unicefdata_country_aggregates.yaml" ///
                    "`c(pwd)'/stata/src/_/_unicefdata_country_aggregates.yaml" ///
                    "`:sysdir PLUS'_/_unicefdata_country_aggregates.yaml" {
                    if (fileexists("`candidate'")) {
                        local aggstore_file "`candidate'"
                        continue, break
                    }
                }
            }
            if ("`aggstore_file'" != "") {
                tempname fh2
                file open `fh2' using "`aggstore_file'", read text
                file read `fh2' line
                local in_aggs 0
                * Compound quotes throughout: country names in the store can
                * carry an apostrophe or a double quote (Cote d'Ivoire).
                while (r(eof)==0) {
                    local _first = substr(`"`macval(line)'"', 1, 1)
                    if ("`_first'" != " " & `"`macval(line)'"' != "") {
                        local in_aggs = (`"`macval(line)'"' == "aggregates:")
                    }
                    else if (`in_aggs' == 1 & substr(`"`macval(line)'"', 1, 2) == "  " & substr(`"`macval(line)'"', 3, 1) != " ") {
                        local trimmed = strtrim(`"`macval(line)'"')
                        if (regexm(`"`macval(trimmed)'"', "^([A-Za-z0-9_]+):")) {
                            local aggregates "`aggregates' `=regexs(1)'"
                        }
                    }
                    file read `fh2' line
                }
                file close `fh2'
            }

            capture drop geo_type
            gen byte geo_type = 0
            if ("`aggregates'" != "") {
                foreach code of local aggregates {
                    replace geo_type = 1 if iso3 == "`code'"
                }
            }
            * A REF_AREA that is not a 3-letter ISO code (WORLD, AUREC_*, ...)
            * is never a country in SDMX: tag it even when no store lists it.
            replace geo_type = 1 if length(iso3) != 3 & iso3 != ""
            capture label drop geo_type_lbl
            label define geo_type_lbl 0 "country" 1 "aggregate"
            label values geo_type geo_type_lbl
            label variable geo_type "Geographic type (1=aggregate, 0=country)"
        }
        
        * =====================================================================
        * #### 11. Wide Format Transform ####
        * =====================================================================
        * The wide formats reshape on the client, as in Python and R (#278):
        * _unicef_pivot_wide, after the names are made the ones
        * returned (below), so that its rules are Python's _pivot_wide and R's
        * (plan step W3; #476). Here only the checks and filter of the
        * deprecated attributes(), which work on the long rows.

        * attributes() applies with wide_dimensions() or wide_indicators
        if ("`attributes'" != "" & !inlist("`_wfmt'", "wide_dimensions", "wide_indicators")) {
            noi di ""
            noi di as error "Error: attributes() requires wide_dimensions() or wide_indicators."
            noi di as text "  The attributes() option specifies which attribute values to keep"
            noi di as text "  when reshaping data, and only applies with wide_dimensions() or wide_indicators."
            noi di as text ""
            noi di as text "  Example: unicefdata, indicator(CME_MRY0T4 CME_MRY0) wide_dimensions(sex) attributes(_T _M) clear"
            noi di ""
            error 198
        }

        * The attributes() filter (deprecated: the selection options say which
        * values are kept), with wide_dimensions() or wide_indicators.
        * attributes() applies its codes to every dimension that serves any
        * of them: attributes(_T _Q1 _Q5) keeps wealth _T, Q1 and Q5 (and sex
        * _T); a dimension serving none of the codes is left as selected. The
        * same rule as the selection options: codes separated by spaces, + or
        * commas, in any case, or ALL; the leading underscore of the
        * documented spelling is optional (_Q1 = Q1, _M = M). Codes no
        * dimension serves are named; if none is served, 0 observations
        * remain. Before 3 Dec 2026 "_Q1" was compared with the served "Q1"
        * and matched nothing, a filter matching nothing kept every row, and a
        * row was kept when ANY dimension matched - with _T listed, every row.
        local pre_filter_n = _N
        if (inlist("`_wfmt'", "wide_dimensions", "wide_indicators") & "`attributes'" != "") {
            local _attr = upper(trim(itrim(subinstr(subinstr("`attributes'", ",", " ", .), "+", " ", .))))
            local _attr_all : list posof "ALL" in _attr
            if (`_attr_all' > 0) {
                * Keep all attributes - no filtering
                if ("`verbose'" != "") {
                    noi di as text "  keeping all attributes (attributes=ALL)"
                }
            }
            else {
                local _attr_vars ""
                foreach v in sex age wealth residence matedu maternal_edu_lvl education_level disability_status {
                    capture confirm string variable `v'
                    if (_rc == 0) local _attr_vars "`_attr_vars' `v'"
                }
                local _attr_served ""
                local _attr_used 0
                local pre_attr_n = _N
                foreach v of local _attr_vars {
                    quietly levelsof `v', local(_attr_lv) clean
                    local _attr_served : list _attr_served | _attr_lv
                    tempvar _attr_in
                    quietly gen byte `_attr_in' = 0
                    foreach a of local _attr {
                        quietly replace `_attr_in' = 1 if upper(`v') == "`a'" | "_" + upper(`v') == "`a'"
                    }
                    quietly count if `_attr_in'
                    if (r(N) > 0) {
                        quietly keep if `_attr_in'
                        local _attr_used 1
                    }
                    drop `_attr_in'
                }
                local _attr_miss ""
                foreach a of local _attr {
                    local _attr_hit = 0
                    foreach sv of local _attr_served {
                        if (upper("`sv'") == "`a'" | "_" + upper("`sv'") == "`a'") local _attr_hit = 1
                    }
                    if (!`_attr_hit') local _attr_miss "`_attr_miss' `a'"
                }
                if ("`_attr_vars'" != "" & !`_attr_used') {
                    quietly keep if 0
                    noi di as error "  attributes(`attributes') matched no observations - returning 0 rows."
                    noi di as text  "        values served: `_attr_served'"
                }
                else if ("`_attr_miss'" != "") {
                    noi di as text "  attributes:`_attr_miss' not in the data; values served: `_attr_served'"
                }
                if ("`verbose'" != "") {
                    noi di as text "  attributes filter: kept `=_N' of `pre_attr_n' obs for attributes: `attributes'"
                }
            }
        }
        
        if ("`_wfmt'" == "") {
            * Long rows: sorted by the key variables available
            capture confirm variable iso3
            local has_iso3 = (_rc == 0)
            capture confirm variable period
            local has_period = (_rc == 0)
            
            if (`has_iso3' & `has_period') {
                sort iso3 period
            }
            else if (`has_iso3') {
                sort iso3
            }
            else if (`has_period') {
                sort period
            }
            * If neither exists, leave data unsorted
        }
        
        *-----------------------------------------------------------------------
        * CRITICAL FOR CROSS-PLATFORM COMPATIBILITY:
        * Rename SHORT NAMES back to LONG NAMES before export/return
        * Ensures CSV exports match R schema: wealth_quintile not wealth, etc.
        * This maintains internal Stata convenience naming while fixing CSV output
        *-----------------------------------------------------------------------
        
        quietly {
            * Map short names back to long names for CSV export consistency
            * These were renamed to short names for Stata convenience (lines 794-807)
            * Now we reverse that ONLY for final export layer
            * exact: with raw the served names stay, and -confirm variable
            * wealth- matched wealth_quintile as an abbreviation; the rename that
            * followed failed with r(110), "wealth_quintile already defined".
            
            capture confirm variable wealth, exact
            if (_rc == 0) rename wealth wealth_quintile
            
            capture confirm variable wealth_name, exact
            if (_rc == 0) rename wealth_name wealth_quintile_name
            
            capture confirm variable matedu, exact
            if (_rc == 0) rename matedu maternal_edu_lvl
            
            capture confirm variable lb, exact
            if (_rc == 0) rename lb lower_bound
            
            capture confirm variable ub, exact
            if (_rc == 0) rename ub upper_bound
            
            capture confirm variable status, exact
            if (_rc == 0) rename status obs_status
            
            capture confirm variable status_name, exact
            if (_rc == 0) rename status_name obs_status_name
            
            capture confirm variable source, exact
            if (_rc == 0) rename source data_source
            
            capture confirm variable refper, exact
            if (_rc == 0) rename refper ref_period
            
            capture confirm variable notes, exact
            if (_rc == 0) rename notes country_notes
        }
        
        *-----------------------------------------------------------------------
        * Normalize known country name encoding issues (UTF-8 accent loss)
        *-----------------------------------------------------------------------
        
        * exact: with raw there is no country, and -country- matched
        * country_notes as an abbreviation; the iso3 test below then failed.
        capture confirm variable country, exact
        if (_rc == 0) {
            // Fix common UTF-8 mojibake patterns from API responses
            // API may return UTF-8 characters mis-interpreted as latin1 by insheet
            // Replace mojibake patterns with correct accented characters
            
            // Côte d'Ivoire: mojibake "C├┤te" or "Cô‰Ût" → proper "Côte"
            replace country = "Côte d'Ivoire" if strpos(country, "Cô") > 0 | strpos(country, "C├") > 0 | iso3 == "CIV"
            
            // Curaçao: mojibake "Curaçao" variations
            replace country = "Curaçao" if strpos(country, "Cura") > 0 | iso3 == "CUW"
            
            // Réunion: mojibake "Réunion" variations  
            replace country = "Réunion" if strpos(country, "Réunion") > 0 | iso3 == "REU"
            
            // São Tomé and Príncipe: mojibake variations
            replace country = "São Tomé and Príncipe" if iso3 == "STP"
        }

        *-----------------------------------------------------------------------
        * Apply metadata column filtering (light vs full)
        * metadata=light (default): Keep only critical ~23 columns
        * metadata=full: Keep all API columns
        *-----------------------------------------------------------------------

        * Default to "light" if not specified
        if ("`metadata'" == "") local metadata "light"

        * Validate metadata parameter
        if ("`metadata'" != "light" & "`metadata'" != "full") {
            if (`noerror_flag' == 0) {
                noi di as error "metadata() must be 'light' or 'full', got '`metadata''"
            }
            exit 198
        }

        * Apply light filtering: keep only critical columns
        * Long results only: the wide formats keep their id columns and cells
        if ("`metadata'" == "light" & "`_wfmt'" == "") {
            * Critical columns for cross-platform consistency (~23 columns)
            local critical_cols "iso3 country period geo_type indicator indicator_name value unit unit_name sex age wealth_quintile residence maternal_edu_lvl lower_bound upper_bound obs_status obs_status_name data_source data_source_priority ref_period country_notes time_detail current_age"

            * Get list of existing columns
            quietly ds
            local all_cols `r(varlist)'

            * Keep only critical columns that exist
            local cols_to_keep ""
            foreach col of local critical_cols {
                local found = 0
                foreach existing of local all_cols {
                    if ("`col'" == "`existing'") {
                        local found = 1
                    }
                }
                if (`found' == 1) {
                    local cols_to_keep "`cols_to_keep' `col'"
                }
            }

            * Also keep any indicator-specific dimension columns (lowercase, no spaces)
            * These include: vaccine, ecd_domain, sub_sector, education_level, disability_status, etc.
            * But EXCLUDE label columns (controlled by labels parameter) and metadata annotation columns

            * Exclusion list: label columns and metadata annotation columns (not critical)
            * ref_area_parent is kept: in a subnational dataflow it is the
            * region's country, which countries() filters (#226), as in Python.
            local exclude_cols "sex_name age_name wealth_quintile_name residence_name maternal_edu_lvl_name unit_multiplier series_footnote rank coverage_time source_link obs_conf obs_footnote time_period_method custodian wgtd_sampl_size cause_group ethnic_group_name disability_status_name education_level_name admin_level_name sowc_flag_a sowc_flag_b sowc_flag_c"

            foreach col of local all_cols {
                * Check if column is lowercase with underscores only (dimension pattern)
                if (regexm("`col'", "^[a-z][a-z0-9_]*$")) {
                    * Check if not already in critical list
                    local in_critical = 0
                    foreach crit of local critical_cols {
                        if ("`col'" == "`crit'") local in_critical = 1
                    }

                    * Check if in exclusion list
                    local in_exclude = 0
                    foreach excl of local exclude_cols {
                        if ("`col'" == "`excl'") local in_exclude = 1
                    }

                    * Keep if not in critical and not in exclude list (indicator-specific dimension)
                    if (`in_critical' == 0 & `in_exclude' == 0) {
                        local cols_to_keep "`cols_to_keep' `col'"
                    }
                }
            }

            * Keep only selected columns
            if ("`cols_to_keep'" != "") {
                keep `cols_to_keep'
            }
        }

        *-----------------------------------------------------------------------
        * Output format: Sparse (only columns with data) vs Full Schema
        * sparse (default): Drop columns that are entirely empty
        * nosparse: Keep all standard columns for cross-platform consistency
        *-----------------------------------------------------------------------
        
        * Default is sparse behavior (drop empty columns)
        * nosparse keeps all standard columns even if empty
        local do_sparse = 1
        if ("`wide_indicators'" != "") local do_sparse = 0
        if ("`sparse'" == "nosparse") local do_sparse = 0

        * Standard column schema - adjust based on metadata parameter
        * metadata=light: exclude label columns (sex_name, wealth_quintile_name, etc.)
        * metadata=full: include all columns
        if ("`metadata'" == "light") {
            * Standard columns without label columns (for metadata=light mode)
            local standard_cols "indicator indicator_name iso3 country geo_type period value unit unit_name sex age wealth_quintile residence maternal_edu_lvl lower_bound upper_bound obs_status obs_status_name data_source data_source_priority ref_period country_notes time_detail current_age"
        }
        else {
            * Full standard columns (for metadata=full mode)
            local standard_cols "indicator indicator_name iso3 country geo_type period value unit unit_name sex sex_name age wealth_quintile wealth_quintile_name residence maternal_edu_lvl lower_bound upper_bound obs_status obs_status_name data_source ref_period country_notes"
        }
        
        if (`do_sparse' == 0) {
            * nosparse: Add missing standard columns as empty
            * BUT: when metadata=light, only keep existing columns (match Python behavior)
            if ("`metadata'" != "light") {
                foreach col of local standard_cols {
                    capture confirm variable `col'
                    if (_rc != 0) {
                        * Column doesn't exist - add it as empty string
                        gen str1 `col' = ""
                    }
                }
            }
        }
        else if (_N > 0) {
            * sparse: Drop columns that are entirely empty/missing.
            * Not on an empty result: every column is "empty" there, so all were
            * dropped and the next `varlist *' failed with r(111) "variable *
            * not found" - a query with no rows ended in an error, not 0 rows.
            * A wide format keeps value: with every value missing the pivot
            * needs it (it fills no cell and ends with the id columns, as R
            * does); dropped, the pivot stopped with r(111).
            foreach v of varlist * {
                if ("`v'" == "value" & "`_wfmt'" != "") continue
                capture confirm string variable `v'
                if (_rc == 0) {
                    * String variable - check if all empty
                    quietly count if !missing(`v') & `v' != ""
                    if (r(N) == 0) {
                        drop `v'
                    }
                }
                else {
                    * Numeric variable - check if all missing
                    quietly count if !missing(`v')
                    if (r(N) == 0) {
                        drop `v'
                    }
                }
            }
        }
        
        * The wide formats (wide, wide_indicators, wide_dimensions()): the long
        * rows reshaped on the client by _unicef_pivot_wide, as Python's
        * _pivot_wide and R's .pivot_wide (plan step W3; #476): id columns
        * iso3 country geo_type first, a dimension with more than one value
        * kept as an id column, data_source an id column only where two
        * sources give one cell, and r(198) naming the cells when two rows
        * that are not the same observation fall in one cell. After the
        * no-total check above (its hint names the wide layout) and on the
        * names returned. Not with raw: the rows as served.
        if ("`_wfmt'" != "" & "`raw'" == "") {
            _unicef_pivot_wide, format(`_wfmt') pivot(`_wpivot') indicators(`indicator_requested') dims(`_series_od')
            * Its note on the rows left out: a program called inside this
            * quietly block cannot print text itself (errors it can)
            if (`"`r(note)'"' != "") noi di as text `"`r(note)'"'
        }

        * Long results only, as in Python and R (#278): after a wide format the
        * values are in the reshaped columns (yr2019, CME_MRY0T4, ...), which
        * this list would drop.
        if ("`simplify'" != "" & "`_wfmt'" == "") {
            * Keep only essential columns like R's simplify option
            local keepvars ""
            foreach v in iso3 country indicator period value lower_bound upper_bound {
                capture confirm variable `v'
                if (_rc == 0) {
                    local keepvars "`keepvars' `v'"
                }
            }
            * Also keep metadata if added
            foreach v in region region_code reporting_region reporting_region_code programme_region programme_region_code income_group income_group_code continent wb_region wb_region_code who_region who_region_code sids ldc lldc geo_type {
                capture confirm variable `v'
                if (_rc == 0) {
                    local keepvars "`keepvars' `v'"
                }
            }
            if ("`keepvars'" != "") {
                keep `keepvars'
            }
        }
        
        * An empty long result ends with the core columns (#335), as R
        * applies .empty_long_result to every empty long result. Most ways to
        * 0 rows end here, not at the exits above: no row for the requested
        * countries, a selection that matched nothing, an exact year list,
        * latest/mrv/dropna, attributes(). The characteristics are written
        * below, as for a result with rows.
        if (_N == 0 & "`raw'" == "" & "`_wfmt'" == "") {
            _unicef_empty_long, `simplify' nochar
        }

        * =====================================================================
        * #### 12. Output & Return Values ####
        * =====================================================================
        * Set return values and display metadata

        return local indicator "`indicator'"
        return local dataflow "`dataflow'"
        return local countries "`countries'"
        return local start_year "`start_year'"
        return local end_year "`end_year'"
        * Set on every return (#259): the empty exits set it, a result with
        * rows did not.
        return scalar success = 1
        return scalar successcode = 0
        return local wide "`wide'"
        return local wide_indicators "`wide_indicators'"
        return local wide_dimensions "`_wpivot'"
        return local addmeta "`addmeta'"
        return local obs_count = _N
        return local url "`full_url'"
        * Query status, on every call, as Python's attrs["query_status"] and
        * R's attr(x, "query_status") (spec query_status_rule; #467): with
        * rows, ok, or partial when some of several indicators have none
        * (r(n_failed), r(failed_<k>_*) say which and why); with none, the
        * reason found (country_not_found, filtered_to_empty, ...), else
        * no_data (with diagnose, indicator_not_found). ok was set only with
        * diagnose, partial never.
        if (_N > 0) {
            local query_status = cond(`multi_nf' > 0, "partial", "ok")
        }
        else if (inlist("`query_status'", "", "ok", "partial")) {
            local query_status = cond("`diagnose'" != "", "indicator_not_found", "no_data")
        }
        return local query_status "`query_status'"
        if (`multi_nf' > 0) {
            return scalar n_failed = `multi_nf'
            local _mf_list ""
            forvalues _mf_k = 1/`multi_nf' {
                local _mf_list "`_mf_list', `_mf_`_mf_k'_ind'"
                if (`_mf_k' <= 20) {
                    return local failed_`_mf_k'_indicator "`_mf_`_mf_k'_ind'"
                    return local failed_`_mf_k'_status "`_mf_`_mf_k'_status'"
                    return local failed_`_mf_k'_message `"`_mf_`_mf_k'_msg'"'
                }
            }
            if ("`query_status'" == "partial") return local message "no rows for `=substr("`_mf_list'", 3, .)' (failed_indicators gives each one's status)"
        }
        if ("`query_status'" == "no_data") return local message "`=subinstr(strtrim(itrim("`indicator'")), " ", ", ", .)': the request returned no data; diagnose tells why"
        * The warning codes, in the spec's form (envelope_storage.warnings):
        * r(n_warnings), r(warning_codes) with every code, and
        * r(warning_<k>_code/_message/_hint) for k = 1 to 20. Python
        * attrs["warnings"], R attr(x, "warnings"). Only when there is one
        * (dimension_absent, #463; filter_not_served, #468; circa_year_used,
        * #469; no_total_served, #470): r(n_warnings) = 0 would say that none
        * applies.
        local _dw_codes ""
        if (`_dw_n' > 0) {
            forvalues _dw_k = 1/`_dw_n' {
                local _dw_codes "`_dw_codes' `_dw_`_dw_k'_code'"
                if (`_dw_k' <= 20) {
                    return local warning_`_dw_k'_code "`_dw_`_dw_k'_code'"
                    return local warning_`_dw_k'_message `"`_dw_`_dw_k'_msg'"'
                    return local warning_`_dw_k'_hint `"`_dw_`_dw_k'_hint'"'
                }
            }
            local _dw_codes = strtrim("`_dw_codes'")
            return scalar n_warnings = `_dw_n'
            return local warning_codes "`_dw_codes'"
            if (`_dw_n' > 20) return scalar warnings_truncated = 1
        }
        * Why the countries gave nothing, in words; with diagnose, also the
        * first 20 codes that have data (Python attrs["available_countries"],
        * R attr(x, "available_countries")).
        if inlist("`query_status'", "country_not_found", "country_unknown") {
            return local message `"`_cty_message'"'
            if ("`diagnose'" != "") return local available_countries "`_cty_available'"
        }
        else if ("`query_status'" == "filtered_to_empty") {
            return local message "`indicator': the data exists, but none of it matches the requested disaggregation values (the note above lists the values served)."
        }

        *-----------------------------------------------------------------------
        * Display indicator metadata
        *-----------------------------------------------------------------------
        
        local n_indicators : word count `indicator'
        
        if (`n_indicators' == 1) {
            * Get indicator info (now fast - direct file search, no full YAML parse)
            capture _unicef_indicator_info, indicator("`indicator'") metapath("`metadata_path'") brief
            if (_rc == 0) {
                * Store metadata return values (use compound quotes for text that may contain quotes)
                return local indicator_name `"`r(name)'"'
                return local indicator_category `"`r(category)'"'
                return local indicator_dataflow `"`r(dataflow)'"'
                return local indicator_description `"`r(description)'"'
                return local indicator_urn `"`r(urn)'"'
                return local has_sex "`r(has_sex)'"
                return local has_age "`r(has_age)'"
                return local has_wealth "`r(has_wealth)'"
                return local has_residence "`r(has_residence)'"
                return local has_maternal_edu "`r(has_maternal_edu)'"
                return local supported_dims `"`r(supported_dims)'"'
                
                if ("`nometadata'" == "") {
                    *-----------------------------------------------------------
                    * STREAMLINED DISPLAY (detailed info via info() option)
                    *-----------------------------------------------------------
                    noi di ""
                    noi di as text "{hline 70}"
                    noi di as text " Indicator: " as result "`indicator'" as text "  |  Dataflow: " as result "`dataflow'"
                    noi di as text "{hline 70}"
                    noi di as text _col(2) "Name:         " as result `"`r(name)'"'
                    if (`"`r(description)'"' != "" & `"`r(description)'"' != ".") {
                        noi di as text _col(2) "Description:  " as result `"`r(description)'"'
                    }
                    noi di as text _col(2) "Observations: " as result _N
                    noi di as text "{hline 70}"
                    noi di as text _col(2) "{p 0 2 2}{bf:Tip:} Use {stata unicefdata, info(`indicator')} for full metadata, API query, and disaggregation codes{p_end}"
                    noi di as text "{hline 70}"
                }
                else {
                    *-----------------------------------------------------------
                    * BRIEF DISPLAY (when nometadata specified)
                    *-----------------------------------------------------------
                    noi di ""
                    noi di as text "{hline 70}"
                    noi di as text "Indicator: " as result "`indicator'" as text " (Dataflow: " as result "`dataflow'" as text ")"
                    noi di as text "Observations: " as result _N
                    noi di as text "{hline 70}"
                    noi di as text "{p 2 2 2}Use {stata unicefdata, info(`indicator')} for detailed metadata{p_end}"
                    noi di as text "{hline 70}"
                }
            }
            else {
                * Fallback if metadata lookup failed
                noi di ""
                noi di as text "{hline 70}"
                noi di as text "Indicator: " as result "`indicator'" as text " (Dataflow: " as result "`dataflow'" as text ")"
                noi di as text "Observations: " as result _N
                noi di as text "{hline 70}"
                noi di as text "{p 2 2 2}Use {stata unicefdata, info(`indicator')} for detailed metadata{p_end}"
                noi di as text "{hline 70}"
            }
        }
        else if (`n_indicators' > 1) {
            noi di ""
            noi di as text "{hline 70}"
            * Several dataflows: "CME, NUTRITION", as Python prints them.
            noi di as text "Retrieved " as result "`n_indicators'" as text " indicators from dataflow " as result "`=subinstr(trim("`dataflow'"), " ", ", ", .)'"
            noi di as text "{hline 70}"
            noi di as text " Observations: " as result _N
            noi di as text "{hline 70}"
        }
        else {
            noi di ""
            noi di as text "{hline 70}"
            noi di as text "Retrieved data from dataflow: " as result "`dataflow'"
            noi di as text "{hline 70}"
            noi di as text " Observations: " as result _N
            noi di as text "{hline 70}"
        }
        
        if ("`verbose'" != "") {
            noi di ""
            noi di as text "Successfully loaded " as result _N as text " observations."
            noi di as text "Indicator: " as result "`indicator'"
            noi di as text "Dataflow:  " as result "`dataflow'"
        }

        * Standardize column order for cross-platform consistency (match Python/R)
        * Standard order: iso3, country, period, geo_type, indicator, indicator_name, value, ...
        * Long results only, as in Python: a wide result keeps the order of
        * its id columns (iso3 country geo_type ...) set by the pivot.
        if ("`_wfmt'" == "") {
            local standard_vars "iso3 country period geo_type indicator indicator_name value unit unit_name sex sex_name age wealth_quintile wealth_quintile_name residence maternal_edu_lvl lower_bound upper_bound obs_status obs_status_name data_source data_source_priority ref_period country_notes"
            local present_standard ""
            foreach v of local standard_vars {
                capture confirm variable `v'
                if (_rc == 0) local present_standard "`present_standard' `v'"
            }
            * Get all variables not in standard list (indicator-specific dimensions)
            local all_vars ""
            if (c(k) > 0) {
                foreach v of varlist * {
                    local all_vars "`all_vars' `v'"
                }
            }
            local remaining ""
            foreach v of local all_vars {
                local in_standard = 0
                foreach s of local standard_vars {
                    if ("`v'" == "`s'") local in_standard = 1
                }
                if (!`in_standard') local remaining "`remaining' `v'"
            }
            * Reorder: standard columns first, then remaining
            order `present_standard' `remaining'
        }

        * =================================================================
        * #### 12b. Characteristic metadata (char) ####
        * =================================================================
        * Embed provenance and indicator metadata in the .dta file using
        * Stata's char mechanism, following freduse (Drukker 2006) and
        * wbopendata v18.1.  Default: on.  Suppress with nochar option.

        if ("`char'" != "nochar") {

            * --- Dataset-level characteristics (_dta) ---
            * Session provenance: version, timestamp, exact syntax
            char _dta[unicefdata_version]   "3.2.0"
            char _dta[unicefdata_timestamp] "`c(current_date)' `c(current_time)'"
            char _dta[unicefdata_retrieved_at] "`_retrieved_at'"
            * The call as typed: `0' already begins with the comma typed after
            * the command, so the comma is not added again (it read
            * "unicefdata, , indicator(...)"; #351).
            local _syn = strtrim(`"`0'"')
            if (substr(`"`_syn'"', 1, 1) != ",") local _syn `" `_syn'"'
            char _dta[unicefdata_syntax]    `"unicefdata`_syn'"'
            char _dta[unicefdata_indicator] "`indicator'"
            char _dta[unicefdata_dataflow]  "`dataflow'"
            if ("`query_status'" != "" & "`query_status'" != "ok") {
                char _dta[unicefdata_query_status] "`query_status'"
            }
            * The warning codes, as r(warning_codes) (#463)
            if ("`_dw_codes'" != "") {
                char _dta[unicefdata_warnings] "`_dw_codes'"
            }
if ("`countries'" != "") {
                char _dta[unicefdata_countries] "`countries'"
            }
            if ("`start_year'" != "" | "`end_year'" != "") {
                char _dta[unicefdata_year] "`start_year':`end_year'"
            }

            * --- Variable-level characteristics ---
            * Attach indicator code, dataflow, and name to the value column
            * For single-indicator queries, also attach description if available
            capture confirm variable value, exact
            if (_rc == 0 & `n_indicators' == 1) {
                char value[indicator]   "`indicator'"
                char value[dataflow]    "`dataflow'"
                * Use return locals captured earlier to avoid r() macro overwrite
                local _ind_name `"`return(indicator_name)'"'
                local _ind_desc `"`return(indicator_description)'"'
                if (`"`_ind_name'"' != "") {
                    char value[name] `"`_ind_name'"'
                }
                if (`"`_ind_desc'"' != "" & `"`_ind_desc'"' != ".") {
                    char value[description] `"`_ind_desc'"'
                }
            }

            * For multi-indicator queries in long format, annotate the indicator variable
            if (`n_indicators' > 1) {
                capture confirm variable indicator
                if (_rc == 0) {
                    char indicator[note] "Multiple indicators: `indicator'"
                    char indicator[dataflow] "`dataflow'"
                }
            }
        }

        * =================================================================
        * #### 12c. RDM reference metadata chars (default on; noRDMmeta) ####
        * =================================================================
        * Attach RDM registry metadata (definition, sector, custodian, data
        * sources) as dataset chars per queried indicator, read from the
        * enriched _unicefdata_indicators.yaml (RDM sync pipeline; see
        * docs/RDM_INTEGRATION_PLAN.md).  ON BY DEFAULT for every queried
        * indicator with enrichment, bulk downloads included (codes read
        * from the indicator variable via levelsof).  Indicators without
        * RDM enrichment are skipped silently.  Suppressed by noRDMmeta or
        * nochar.

        * ----------------------------------------------------------------
        * Resolve the list of indicator codes ACTUALLY PRESENT in the
        * fetched dataset (partial-failure fix): a requested indicator
        * that failed or was skipped must produce neither chars (12c)
        * nor a display block (12d).  When the indicator variable exists
        * the requested list is intersected with its levels (bulk
        * downloads use the levels directly); when it does not exist
        * (wide/pivoted output) the requested list is kept as-is, and an
        * empty dataset yields an empty list.
        * ----------------------------------------------------------------
        local rdm_present_codes ""
        capture confirm variable indicator
        if (_rc == 0) {
            local rdm_data_codes ""
            capture levelsof indicator, local(rdm_data_codes) clean
            if (_rc != 0) local rdm_data_codes ""
            if (lower("`indicator'") == "all") {
                local rdm_present_codes "`rdm_data_codes'"
            }
            else {
                local rdm_data_upper = upper("`rdm_data_codes'")
                foreach rdm_req of local indicator {
                    local rdm_req_upper = upper("`rdm_req'")
                    local rdm_in : list rdm_req_upper in rdm_data_upper
                    if (`rdm_in') {
                        local rdm_present_codes "`rdm_present_codes' `rdm_req'"
                    }
                }
                local rdm_present_codes = strtrim("`rdm_present_codes'")
            }
        }
        else if (lower("`indicator'") != "all" & _N > 0) {
            * Indicator variable absent (wide formats): cannot verify -
            * keep the requested list (previous behavior)
            local rdm_present_codes "`indicator'"
        }

        if ("`nordmmeta'" == "" & "`char'" != "nochar") {
                local rdm_codes "`rdm_present_codes'"

                * Locate the enriched indicators YAML (src/_/ then PLUS/_/)
                local rdm_yaml "`metadata_path'_unicefdata_indicators.yaml"
                capture confirm file "`rdm_yaml'"
                if (_rc != 0) {
                    local rdm_yaml "`c(sysdir_plus)'_/_unicefdata_indicators.yaml"
                    capture confirm file "`rdm_yaml'"
                }

                * Locate the long-form details YAML (offline-only here: the
                * fetch path never downloads; describe handles the download)
                local rdm_dyaml "`metadata_path'_unicefdata_indicator_details.yaml"
                if (!fileexists("`rdm_dyaml'")) {
                    local rdm_dyaml "`c(sysdir_plus)'_/_unicefdata_indicator_details.yaml"
                    if (!fileexists("`rdm_dyaml'")) local rdm_dyaml ""
                }

                if (_rc == 0) {
                    foreach rdm_code of local rdm_codes {
                        capture __unicef_rdm_lookup, yamlfile("`rdm_yaml'") indicator("`rdm_code'")
                        if (_rc == 0 & r(found) == 1 & `"`r(f_rdm_id)'"' != "") {
                            * Char names are capped at 32 chars: prefix
                            * rdm_definition_ (15) leaves 17 for the code.
                            * "-" is invalid in char names, map it to "_".
                            * Codes longer than 17 chars are shortened
                            * deterministically to their first 11 chars plus
                            * "_" plus a zero-padded 5-digit Mata hash1() tag
                            * of the sanitized code (uniform, collision-free
                            * across the registry; plain prefix truncation
                            * collides for siblings like PT_F_20-24_MRD_U15/_U18).
                            local rdm_suffix = subinstr(upper("`rdm_code'"), "-", "_", .)
                            local rdm_hash ""
                            if (length("`rdm_suffix'") > 16) {
                                mata: st_local("rdm_hash", strofreal(hash1(st_local("rdm_suffix"), 99999)))
                                local rdm_hash = string(real("`rdm_hash'"), "%05.0f")
                            }
                            * rdm_limitations_ is a 16-char prefix, so its
                            * suffix is capped at 16 (first 10 chars + "_" +
                            * the same 5-digit hash tag); all other prefixes
                            * keep the established 17-char cap.
                            local rdm_suffix16 "`rdm_suffix'"
                            if (length("`rdm_suffix'") > 17) {
                                local rdm_suffix = substr("`rdm_suffix'", 1, 11) + "_`rdm_hash'"
                            }
                            if (length("`rdm_suffix16'") > 16) {
                                local rdm_suffix16 = substr("`rdm_suffix16'", 1, 10) + "_`rdm_hash'"
                            }
                            * Quote-safe char writes: values are copied from
                            * r(f_*) to _dta[] inside Mata (st_global), so
                            * embedded quotes can never break macro parsing.
                            * Empty fields are skipped inside the helper.
                            mata: _unicef_rdm_setchar("rdm_definition_`rdm_suffix'", "definition")
                            mata: _unicef_rdm_setchar("rdm_sector_`rdm_suffix'", "sector")
                            mata: _unicef_rdm_setchar("rdm_domain_`rdm_suffix'", "domain")
                            mata: _unicef_rdm_setchar("rdm_custodian_`rdm_suffix'", "custodian")
                            mata: _unicef_rdm_setchar("rdm_sources_`rdm_suffix'", "data_sources")
                            mata: _unicef_rdm_setchar("rdm_sdg_target_`rdm_suffix'", "sdg_target")
                            * _dta[rdm_flags_<code>]: space-separated list of
                            * TRUE flags among sdg sowc covid emergency
                            * countdown2030 unicef_custodian (omitted when
                            * none are true)
                            mata: _unicef_rdm_setflags("rdm_flags_`rdm_suffix'")
                            * Long-form chars from the details YAML (full
                            * multi-paragraph text with real newlines);
                            * skipped silently when the file is unavailable
                            if ("`rdm_dyaml'" != "") {
                                capture __unicef_rdm_lookup, yamlfile("`rdm_dyaml'") indicator("`rdm_code'")
                                if (_rc == 0 & r(found) == 1) {
                                    mata: _unicef_rdm_setchar("rdm_rationale_`rdm_suffix'", "rationale")
                                    mata: _unicef_rdm_setchar("rdm_concepts_`rdm_suffix'", "concepts")
                                    mata: _unicef_rdm_setchar("rdm_method_`rdm_suffix'", "computation_method")
                                    mata: _unicef_rdm_setchar("rdm_limitations_`rdm_suffix16'", "limitations")
                                }
                            }
                            if ("`verbose'" != "") {
                                noi di as text "  RDM chars set for " as result "`rdm_code'"
                            }
                        }
                        else if ("`verbose'" != "") {
                            noi di as text "  (no RDM metadata for `rdm_code')"
                        }
                    }
                }
                else if ("`verbose'" != "") {
                    noi di as text "  (enriched _unicefdata_indicators.yaml not found - rdm chars skipped)"
                }
        }

        * =================================================================
        * #### 12d. RDM reference display block (default on; noRDMmeta) ####
        * =================================================================
        * After a successful fetch, print an RDM block per explicitly
        * listed indicator using the quote-safe Mata lookup and display
        * helpers (same output discipline as the post-fetch summary above:
        * noisily inside the quietly block).  By default the compact block
        * (header, definition first ~160 chars, sector, SDG, custodian and
        * sources when present, describe tip); with verbose the fuller
        * block (Sector/Type/SDG/Flags/Related) as before.  Indicators
        * without RDM enrichment are skipped silently.  Bulk downloads
        * (indicator(all)) skip the display to avoid flooding output but
        * still set the rdm_* chars in 12c.  Suppressed by noRDMmeta, and by
        * nometadata (the brief display; the chars are still set), as in
        * Python and R (nometadata=True / nometadata = TRUE).

        if ("`nordmmeta'" == "" & "`nometadata'" == "" & lower("`indicator'") != "all") {
            local rdmv_yaml "`metadata_path'_unicefdata_indicators.yaml"
            capture confirm file "`rdmv_yaml'"
            if (_rc != 0) {
                local rdmv_yaml "`c(sysdir_plus)'_/_unicefdata_indicators.yaml"
                capture confirm file "`rdmv_yaml'"
            }
            local rdmv_dyaml "`metadata_path'_unicefdata_indicator_details.yaml"
            if (!fileexists("`rdmv_dyaml'")) {
                local rdmv_dyaml "`c(sysdir_plus)'_/_unicefdata_indicator_details.yaml"
                if (!fileexists("`rdmv_dyaml'")) local rdmv_dyaml ""
            }
            if (_rc == 0) {
                local rdmv_fullmeta = ("`fullmetadata'" != "")
                * Only codes actually present in the fetched dataset get a
                * block (partial-failure fix - same list as 12c)
                foreach rdmv_code of local rdm_present_codes {
                    capture __unicef_rdm_lookup, yamlfile("`rdmv_yaml'") indicator("`rdmv_code'")
                    if (_rc == 0 & r(found) == 1) {
                        * Quote-safe capture of the short fields into m_*
                        * locals BEFORE the details lookup overwrites r()
                        mata: _unicef_rdm_r2locals("rdm_id definition sector domain subdomain indicator_type custodian data_sources is_sdg is_sowc is_covid is_emergency is_countdown2030 is_unicef_custodian sdg_target related_indicators", "m_")
                        * Long-form sections from the details YAML (det_*)
                        foreach _rdmf in rationale concepts computation_method limitations {
                            local det_`_rdmf' ""
                        }
                        if ("`m_rdm_id'" != "" & "`rdmv_dyaml'" != "") {
                            capture __unicef_rdm_lookup, yamlfile("`rdmv_dyaml'") indicator("`rdmv_code'")
                            if (_rc == 0 & r(found) == 1) {
                                mata: _unicef_rdm_r2locals("rationale concepts computation_method limitations", "det_")
                            }
                        }
                        if ("`verbose'" != "") {
                            noi mata: _unicef_rdm_postblock(strupper(st_local("rdmv_code")), 1, `rdmv_fullmeta')
                        }
                        else {
                            noi mata: _unicef_rdm_postblock(strupper(st_local("rdmv_code")), 0, `rdmv_fullmeta')
                        }
                    }
                }
            }
        }

    }

end


* =============================================================================
* #### 13. Helper Programs ####
* =============================================================================
* Internal subroutines for region/income mapping

* The three country-mapping helpers formerly defined here
* (_unicef_add_region, _unicef_add_income_group, _unicef_add_continent)
* are now STANDALONE ados under src/_/ (roadmap decision 7: standalone +
* data-driven so their mappings can be updated without touching this file):
*   _/_unicef_add_region.ado       - UNICEF reporting regions; reads the
*                                    synced _unicefdata_countries.yaml
*                                    region memberships first, embedded
*                                    list fallback (identical behavior)
*   _/_unicef_add_income_group.ado - World Bank FY2023 income classification
*                                    (embedded table)
*   _/_unicef_add_continent.ado    - continents (embedded table)


*******************************************************************************
* Helper program: Auto-detect dataflow from indicator code using YAML metadata
*******************************************************************************

*******************************************************************************
* _unicef_circa_used: the circa_year_used warnings (spec warning_codes; #469)
*******************************************************************************
* On the circa rows in memory (iso3, period, _target_year; indicator when
* present), before the duplicates are dropped. One warning per indicator, in
* code order, whose rows include another year than the one requested:
* floor(period) != target, so 2016.5 for 2016 is the year asked for. Message
* "<indicator>: circa used another year than requested for <n> of <m>
* countries"; hint the substitutions per country and target ("BGD 2016 ->
* 2015.917/2014.5"; three decimals at most), at most cap() items, then "and N
* more". Each is printed as a note and handed back in the caller's locals
* _cu_n and _cu_<j>_msg/_hint (c_local); the data are not changed. The same
* rule and words as Python (_circa_year_used) and R (.circa_year_used).
* Call it with -noisily- from inside a -quietly- block.
program define _unicef_circa_used
  version 14
  syntax [, CAP(integer 20)]
  capture confirm variable _target_year period iso3
  if (_rc | _N == 0) exit
  local _j 0
  preserve
  tempfile _all
  quietly save "`_all'"
  local _inds "."
  capture confirm string variable indicator, exact
  if (_rc == 0) quietly levelsof indicator, local(_inds) clean
  foreach _ind of local _inds {
    quietly use "`_all'", clear
    if ("`_ind'" != ".") quietly keep if indicator == "`_ind'"
    quietly {
      tempvar _first _sub
      bysort iso3: gen byte `_first' = (_n == 1)
      count if `_first'
      local _ncty = r(N)
      gen byte `_sub' = (floor(period) != _target_year) & !missing(period)
      keep if `_sub'
    }
    if (_N == 0) continue
    quietly {
      bysort iso3: replace `_first' = (_n == 1)
      count if `_first'
      local _nsub = r(N)
      keep iso3 _target_year period
      duplicates drop
      sort iso3 _target_year period
    }
    local _items 0
    local _hint ""
    local _cur ""
    local _txt ""
    forvalues _i = 1/`=_N' {
      local _key = iso3[`_i'] + " " + strofreal(_target_year[`_i'], "%9.0f")
      local _p = strtrim(strofreal(period[`_i'], "%14.3f"))
      while (substr("`_p'", -1, 1) == "0") {
        local _p = substr("`_p'", 1, length("`_p'") - 1)
      }
      if (substr("`_p'", -1, 1) == ".") local _p = substr("`_p'", 1, length("`_p'") - 1)
      if ("`_key'" == "`_cur'") {
        if (strpos("/`_txt'/", "/`_p'/") == 0) local _txt "`_txt'/`_p'"
      }
      else {
        if ("`_cur'" != "") {
          local ++_items
          if (`_items' <= `cap') local _hint = cond("`_hint'" == "", "`_cur' -> `_txt'", "`_hint'; `_cur' -> `_txt'")
        }
        local _cur "`_key'"
        local _txt "`_p'"
      }
    }
    local ++_items
    if (`_items' <= `cap') local _hint = cond("`_hint'" == "", "`_cur' -> `_txt'", "`_hint'; `_cur' -> `_txt'")
    if (`_items' > `cap') local _hint "`_hint'; and `=`_items' - `cap'' more"
    local _pre = cond("`_ind'" == ".", "", "`_ind': ")
    local _msg "`_pre'circa used another year than requested for `_nsub' of `_ncty' countries"
    di as text "Note: `_msg'"
    local ++_j
    c_local _cu_`_j'_msg "`_msg'"
    c_local _cu_`_j'_hint "`_hint'"
  }
  c_local _cu_n `_j'
  restore
end

*******************************************************************************
* _unicef_prefer_priority: circa, latest and mrv prefer the source with
* data_source_priority 1 in a calendar year (#480)
*******************************************************************************
* NUTRITION marks with 0 a second survey in the same calendar year that the
* custodian does not prefer; each such year has exactly one 1. Without this,
* latest took the later month: PAK NT_BF_CBF_12_15 gave NNS 2018-09 (68.4,
* priority 0), not DHS 2018-02 (69.6, priority 1).
*
* saving(file): on the data in memory, in a series (_unicef_circa_key; the
* source is not part of it) and calendar year (floor(period)) where a row
* with priority 1 has a value, the rows with priority 0 are dropped. Saved
* to file are those of them the plain choice would have returned: the steps
* of unicefdata (circa on targets() or the year list years(), latest, mrv(),
* dropna, in that order) on the rows kept and set aside together; the
* caller's local _sp_aside is 1 when there were any. So source_priority_used
* is said only where the preference changed the rows returned; where the
* preferred source was already the one chosen (the later survey of that
* year) nothing is said: in NUTRITION 26 of 28 warnings were of that kind.
* A year with no 1 is left as it is; a row with no priority is never set
* aside.
*
* used(file): the source_priority_used warnings (spec warning_codes), for the
* rows in file whose series and calendar year are among the rows in memory
* with priority 1 (the year chosen). One per indicator, in code order:
* "<indicator>: a source with data_source_priority 1 was used over another in
* the same year for <k> of <n> countries" (n: the countries in memory). Hint:
* per country and year, the sources set aside and the ones used ("PAK 2018:
* Pakistan NNS 2018 -> Pakistan DHS 2017-18"; periods where there is no
* source), at most cap() items, then "and N more". Each is printed as a note
* and handed back in the caller's locals _sp_n and _sp_<j>_msg/_hint
* (c_local); the data are not changed. The same rule and words as Python
* (_prefer_priority_source, _source_priority_used) and R
* (.prefer_priority_source, .source_priority_used). Call it with -noisily-
* from inside a -quietly- block.
program define _unicef_prefer_priority
  version 14
  syntax , [EXTra(string) SAVing(string) USEd(string) CAP(integer 20) ///
    TARGets(string) YEARs(string) LATEST MRV(integer 0) DROPNA]
  if ("`saving'" != "") {
    c_local _sp_aside 0
    capture confirm variable data_source_priority iso3 period, exact
    if (_rc | _N == 0) exit
    tempvar _pr _yr _ok _has1 _aside
    quietly {
      capture confirm string variable data_source_priority, exact
      if (_rc == 0) gen double `_pr' = real(data_source_priority)
      else gen double `_pr' = data_source_priority
      gen double `_yr' = floor(period)
      capture confirm variable value, exact
      if (_rc == 0) gen byte `_ok' = (`_pr' == 1) & !missing(value)
      else gen byte `_ok' = (`_pr' == 1)
      _unicef_circa_key, extra(`extra') nonote
      bysort iso3 `_circa_by' `_yr': egen byte `_has1' = max(`_ok')
      gen byte `_aside' = (`_pr' == 0) & (`_has1' == 1) & !missing(`_yr')
      count if `_aside'
    }
    if (r(N) == 0) exit
    * The plain choice on every row, the same steps as unicefdata's; the
    * rows set aside it returns are saved (circa, latest and mrv's own
    * notes were given on the rows kept)
    tempvar _id _d _rk
    tempfile _sp_all _sp_pick
    local _sp_k 0
    preserve
    quietly {
      gen long `_id' = cond(`_aside', _n, 0)
      drop `_pr' `_yr' `_ok' `_has1'
      capture confirm variable value, exact
      local _hasv = (_rc == 0)
      * No period: never a candidate of circa, latest or mrv (#479)
      drop if missing(period)
      * dropna first, as below (#479)
      if ("`dropna'" != "" & `_hasv') drop if missing(value)
      if ("`targets'" != "") {
        if (`_hasv') drop if missing(value)
        save "`_sp_all'"
        local _first 1
        foreach _t of local targets {
          use "`_sp_all'", clear
          gen double `_d' = abs(period - `_t')
          _unicef_circa_key, extra(`extra') nonote
          bysort iso3 `_circa_by' (`_d' period): keep if `_d' == `_d'[1] & period == period[1]
          drop `_d'
          if (`_first') save "`_sp_pick'"
          else {
            append using "`_sp_pick'"
            save "`_sp_pick'", replace
          }
          local _first 0
        }
        use "`_sp_pick'", clear
      }
      else if ("`years'" != "") {
        gen byte `_d' = 0
        foreach _t of local years {
          replace `_d' = 1 if period == `_t'
        }
        keep if `_d' == 1
        drop `_d'
      }
      if ("`latest'" != "" & `_hasv') {
        drop if missing(value)
        _unicef_circa_key, extra(`extra') nonote
        bysort iso3 `_circa_by' (period): keep if period == period[_N]
      }
      * _N: by makes no variable on 0 observations
      if (`mrv' > 0 & _N > 0) {
        _unicef_circa_key, extra(`extra') nonote
        gsort iso3 `_circa_by' -period
        by iso3 `_circa_by': gen long `_rk' = sum(period != period[_n-1])
        keep if `_rk' <= `mrv'
        drop `_rk'
      }
      keep if `_id' > 0
      * A row nearest two targets: once
      bysort `_id': keep if _n == 1
      drop `_id' `_aside'
      local _sp_k = _N
      if (`_sp_k' > 0) save "`saving'", replace
    }
    restore
    quietly drop if `_aside'
    if (`_sp_k' > 0) c_local _sp_aside 1
    exit
  }
  c_local _sp_n 0
  if ("`used'" == "" | _N == 0) exit
  capture confirm variable data_source_priority iso3 period, exact
  if (_rc) exit
  local _lab ""
  foreach _v in source data_source {
    capture confirm variable `_v', exact
    if (_rc == 0 & "`_lab'" == "") local _lab "`_v'"
  }
  local _j 0
  preserve
  quietly {
    tempfile _res _usedf
    save "`_res'"
    _unicef_circa_key, extra(`extra') nonote
    local _key "iso3 `_circa_by'"
    capture confirm string variable data_source_priority, exact
    if (_rc == 0) keep if real(data_source_priority) == 1
    else keep if data_source_priority == 1
    gen double _sp_yr = floor(period)
    if ("`_lab'" != "") gen _sp_used = `_lab'
    else gen _sp_used = strofreal(period, "%14.3f")
    keep `_key' _sp_yr _sp_used
    save "`_usedf'"
    use "`used'", clear
    gen double _sp_yr = floor(period)
    if ("`_lab'" != "") gen _sp_aside = `_lab'
    else gen _sp_aside = strofreal(period, "%14.3f")
    keep `_key' _sp_yr _sp_aside
    joinby `_key' _sp_yr using "`_usedf'"
  }
  if (_N == 0) {
    restore
    exit
  }
  tempfile _hits
  quietly save "`_hits'"
  local _inds "."
  capture confirm string variable indicator, exact
  if (_rc == 0) quietly levelsof indicator, local(_inds) clean
  foreach _ind of local _inds {
    * n: the countries returned for this indicator
    quietly use "`_res'", clear
    if ("`_ind'" != ".") quietly keep if indicator == "`_ind'"
    quietly {
      tempvar _f
      bysort iso3: gen byte `_f' = (_n == 1)
      count if `_f'
      local _ncty = r(N)
    }
    quietly use "`_hits'", clear
    if ("`_ind'" != ".") quietly keep if indicator == "`_ind'"
    if (_N == 0) continue
    quietly {
      tempvar _f
      bysort iso3: gen byte `_f' = (_n == 1)
      count if `_f'
      local _nsub = r(N)
    }
    * Per country and year, the labels set aside and used, each sorted and
    * once, joined by "/"; the items in country and year order
    local _items 0
    local _hint ""
    tempfile _one
    quietly save "`_one'"
    quietly {
      keep iso3 _sp_yr
      duplicates drop
      sort iso3 _sp_yr
    }
    local _nk = _N
    forvalues _k = 1/`_nk' {
      local _iso`_k' = iso3[`_k']
      local _yr`_k' = _sp_yr[`_k']
    }
    forvalues _k = 1/`_nk' {
      foreach _side in aside used {
        quietly use "`_one'", clear
        quietly keep if iso3 == "`_iso`_k''" & _sp_yr == `_yr`_k''
        quietly keep _sp_`_side'
        quietly duplicates drop
        sort _sp_`_side'
        local _t ""
        forvalues _i = 1/`=_N' {
          local _l = _sp_`_side'[`_i']
          if ("`_lab'" == "") {
            while (substr("`_l'", -1, 1) == "0") {
              local _l = substr("`_l'", 1, length("`_l'") - 1)
            }
            if (substr("`_l'", -1, 1) == ".") local _l = substr("`_l'", 1, length("`_l'") - 1)
          }
          local _t = cond("`_t'" == "", "`_l'", "`_t'/`_l'")
        }
        local _t_`_side' "`_t'"
      }
      local ++_items
      local _it = "`_iso`_k''" + " " + strofreal(`_yr`_k'', "%9.0f") + ": `_t_aside' -> `_t_used'"
      if (`_items' <= `cap') local _hint = cond("`_hint'" == "", "`_it'", "`_hint'; `_it'")
    }
    if (`_items' > `cap') local _hint "`_hint'; and `=`_items' - `cap'' more"
    local _pre = cond("`_ind'" == ".", "", "`_ind': ")
    local _msg "`_pre'a source with data_source_priority 1 was used over another in the same year for `_nsub' of `_ncty' countries"
    di as text "Note: `_msg'"
    local ++_j
    c_local _sp_`_j'_msg "`_msg'"
    c_local _sp_`_j'_hint "`_hint'"
  }
  c_local _sp_n `_j'
  restore
end

*-------------------------------------------------------------------------------
* _unicef_no_total - a dimension with no total splits a country-year (#470)
*-------------------------------------------------------------------------------
* The no_total_served warnings (spec warning_codes): one per indicator and
* dimension D when two rows share country, period, indicator and every other
* dimension and differ only in D, a dimension of the served dataflow (dims())
* that holds no _T and that no option selects (data_source, service_type,
* vaccine, ...); data_source also where it is an attribute, as two sources in
* one country-year always need a choice, after circa, latest and mrv too
* (#473). A D with one value per country-year (one survey a year, the usual
* case) raises nothing. The selectable dimensions are not candidates:
* with no _T they keep every value by design, and sex F and M would warn on
* every such indicator (JP's D1 on #470).
*
* Prints "Note: HVA_PREV_KNOW: data_source has no total; 1 country-year has 2
* values" and hands each entry back in the CALLER's _nt_n and
* _nt_<j>_msg/_hint; the hint lists the values in the split rows and the
* country-years, at most valcap() and cycap() ("and N more"), and how to keep
* one. The data are left as they are. The same rule and words in Python
* (_no_total_served) and R (.no_total_served).
program define _unicef_no_total
  version 14
  syntax [, DIMS(string) CYCAP(integer 5) VALCAP(integer 10) WIDE]
  c_local _nt_n 0
  if (_N == 0) exit
  capture confirm variable iso3 period
  if (_rc) exit
  * _cands: the dimension names, as the message says them; _cvars: their
  * variables. data_source is still the working name source here (renamed
  * back at the end), the only candidate renamed.
  local _cands ""
  local _cvars ""
  foreach _d of local dims {
    if inlist("`_d'", "sex", "age", "wealth_quintile", "residence", "maternal_edu_lvl", "disability_status", "education_level") continue
    if inlist("`_d'", "ref_area", "indicator", "time_period", "unit_measure") continue
    if (`: list _d in _cands') continue
    local _v "`_d'"
    if ("`_d'" == "data_source") {
      capture confirm variable data_source, exact
      if (_rc) local _v "source"
    }
    capture confirm variable `_v', exact
    if (_rc == 0) {
      local _cands "`_cands' `_d'"
      local _cvars "`_cvars' `_v'"
    }
  }
  * data_source, a dimension in three dataflows and an attribute in the
  * rest (and so not in dims): two sources in one country-year always need
  * a choice (#473)
  local _dsv ""
  foreach _v in data_source source {
    capture confirm variable `_v', exact
    if (_rc == 0 & "`_dsv'" == "") local _dsv "`_v'"
  }
  if ("`_dsv'" != "" & !`: list posof "data_source" in _cands') {
    local _cands "`_cands' data_source"
    local _cvars "`_cvars' `_dsv'"
  }
  if ("`_cands'" == "") exit
  * Every dimension present, as circa, latest and mrv key a series, and
  * data_source, which they leave out
  _unicef_circa_key, extra(`dims') nonote
  local _key "`_circa_by' `_dsv'"
  local _j 0
  preserve
  tempfile _all
  quietly save "`_all'"
  local _inds "."
  capture confirm string variable indicator, exact
  if (_rc == 0) quietly levelsof indicator, local(_inds) clean
  foreach _ind of local _inds {
    forvalues _c = 1/`: word count `_cands'' {
      local _d : word `_c' of `_cands'
      local _dv : word `_c' of `_cvars'
      quietly use "`_all'", clear
      if ("`_ind'" != ".") quietly keep if indicator == "`_ind'"
      tempvar _sv _tag _first _nv _cy
      capture confirm string variable `_dv', exact
      if (_rc == 0) quietly gen str `_sv' = `_dv'
      else quietly gen str `_sv' = cond(missing(`_dv'), "", strofreal(`_dv', "%18.0g"))
      quietly drop if `_sv' == ""
      if (_N < 2) continue
      quietly count if `_sv' == "_T"
      if (r(N) > 0) continue
      quietly bysort `_sv': gen byte `_tag' = (_n == 1)
      quietly count if `_tag'
      if (r(N) < 2) continue
      * Every other dimension and the period
      local _by : list _key - _dv
      quietly {
        bysort iso3 `_by' period `_sv': gen byte `_first' = (_n == 1)
        by iso3 `_by' period: egen long `_nv' = total(`_first')
        keep if `_nv' >= 2
      }
      if (_N == 0) continue
      quietly summarize `_nv'
      local _kmin = r(min)
      local _kmax = r(max)
      * The values in the split rows, in byte order as Python and R
      quietly levelsof `_sv', local(_vals)
      local _nv_items 0
      local _vt ""
      foreach _v of local _vals {
        local ++_nv_items
        if (`_nv_items' <= `valcap') local _vt = cond(`"`_vt'"' == "", `"`_v'"', `"`_vt', `_v'"')
      }
      if (`_nv_items' > `valcap') local _vt `"`_vt', and `=`_nv_items' - `valcap'' more"'
      * The country-years
      quietly bysort iso3 period: gen byte `_cy' = (_n == 1)
      quietly keep if `_cy'
      sort iso3 period
      local _ncy = _N
      local _ct ""
      forvalues _i = 1/`=min(_N, `cycap')' {
        local _p = strtrim(strofreal(period[`_i'], "%14.3f"))
        while (substr("`_p'", -1, 1) == "0") {
          local _p = substr("`_p'", 1, length("`_p'") - 1)
        }
        if (substr("`_p'", -1, 1) == ".") local _p = substr("`_p'", 1, length("`_p'") - 1)
        local _it = iso3[`_i'] + " `_p'"
        local _ct = cond("`_ct'" == "", "`_it'", "`_ct', `_it'")
      }
      if (`_ncy' > `cycap') local _ct "`_ct', and `=`_ncy' - `cycap'' more"
      local _pre = cond("`_ind'" == ".", "", "`_ind': ")
      local _kt = cond(`_kmin' == `_kmax', "`_kmax'", "`_kmin' to `_kmax'")
      local _s = cond(`_ncy' == 1, "", "s")
      local _hv = cond(`_ncy' == 1, "has", "have")
      local _msg "`_pre'`_d' has no total; `_ncy' country-year`_s' `_hv' `_kt' values"
      di as text "Note: `_msg'"
      local ++_j
      c_local _nt_`_j'_msg "`_msg'"
      local _wh ""
      if ("`wide'" != "" & "`_d'" == "data_source") local _wh "; the wide layout keeps one row per source for these country-years"
      c_local _nt_`_j'_hint `"`_d': `_vt' (`_ct'); keep one by filtering `_d' after the download`_wh'"'
    }
  }
  c_local _nt_n `_j'
  restore
end

*-------------------------------------------------------------------------------
* _unicef_circa_key - the series key that circa must not collapse across
*-------------------------------------------------------------------------------
* Sets `_circa_by' in the CALLER to every variable that identifies a series, so
* that picking the year nearest a target keeps each series separate instead of
* returning whichever one happened to sort first.
*
* Built from an INCLUDE-list, after measuring that exclusion cannot work: SDMX
* attributes are unbounded and differ per dataflow. For NT_ANT_HAZ_NE2 an
* exclusion key retained indicator_metadata, source_link, series_footnote,
* custodian, publication_date, data_source_priority, sowc_flag_a and obs, all of
* them per-observation, so nothing collapsed at all - 227 rows across 35 periods
* where one year per series was wanted. Keeping such a list correct would mean
* tracking every attribute UNICEF ever publishes, and each miss breaks circa.
*
* The include-list has the opposite failure: a dimension nobody listed lets two
* series share a key. circa, latest and mrv then keep both rows of the period
* chosen rather than whichever sorts first (#473), so nothing is lost; a split
* by data_source, the usual cause, is said by _unicef_no_total.
*
* The names are the RAW short ones - this runs before the rename at :3327, so
* the dataset carries `wealth', `matedu', `lb', `status'. Both spellings are
* listed so the helper survives that rename moving earlier.
*
* iso3 is excluded because every caller names it explicitly as the leading term.
program define _unicef_circa_key
    version 14
    syntax [, EXTRA(string) NONOTE]

    if (c(k) == 0) {
        c_local _circa_by ""
        exit
    }

    * The dimensions, in both their raw and renamed spellings. Anything absent
    * from the dataset is skipped, so listing both costs nothing. ethnic_group
    * as in Python and R. extra(): the served dataflow's other dimensions
    * (sub_domain, sch_type, ...), lower case, from the selection step (#274).
    * data_source (still the working name source here) is where a number
    * comes from, not what is measured: never part of a series (#473). Its
    * values are survey rounds, so with it in the key nearly every series had
    * one observation; Python and R had it, and returned every survey.
    local key ""
    local _skip "ref_area time_period unit_measure obs_value data_source source"
    foreach d in indicator sex age wealth wealth_quintile residence      ///
                 matedu maternal_edu_lvl disability_status               ///
                 education_level ethnic_group head_of_house              ///
                 reporting_lvl freq_coll geo_type unit `extra' {
        if (`: list d in key') continue
        if (`: list d in _skip') continue
        capture confirm variable `d', exact
        if (_rc == 0) local key "`key' `d'"
    }

    * Two rows agreeing on country, key and period are both kept by circa,
    * latest and mrv (#473): before, the collapse kept one by sort order and a
    * note said the others were dropped. Two sources in one year (NT_ANT_HAZ_NE2
    * / BGD / 2012: 44.88 and 41.24) now come back together and
    * _unicef_no_total says so. nonote is still accepted.

    c_local _circa_by "`key'"
end

program define _unicef_detect_dataflow_yaml, sclass
    args indicator metadata_path

    local dataflow ""
    local indicator_name ""

    *-----------------------------------------------------------------------
    * TIER 1: Direct lookup in comprehensive indicators metadata (PRIORITY)
    *-----------------------------------------------------------------------
    * This matches Python's 3-tier approach: check _unicefdata_indicators_metadata.yaml
    * first for the indicator's 'dataflows' field, which provides accurate mapping
    * for indicators like CME_COVID_CASES -> COVID_CASES dataflow

    capture _get_dataflow_direct "`indicator'"
    if (_rc == 0 & "`r(dataflows)'" != "") {
        * Extract FIRST dataflow from space-separated list (may contain fallbacks)
        local dataflows_list "`r(dataflows)'"
        local primary_only : word 1 of `dataflows_list'
        sreturn local dataflow "`primary_only'"
        sreturn local indicator_name ""
        exit
    }

    * No second lookup: until 3.0.1 a "TIER 2" here called -yaml read- with a
    * syntax yaml never had, inside -capture-, so it always failed silently
    * and fell through to the line below. _get_dataflow_direct above already
    * reads _unicefdata_indicators_metadata.yaml (found with findfile).
    * metadata_path is kept in the signature for the caller.

    * Final fallback: use GLOBAL_DATAFLOW if all else fails
    sreturn local dataflow "GLOBAL_DATAFLOW"
    sreturn local indicator_name ""

end


*******************************************************************************
* Helper program: Fallback prefix-based dataflow detection
* DEPRECATED: This function is kept for backward compatibility only.
* Use _get_dataflow_direct for metadata-driven lookup instead.
*******************************************************************************

program define _unicef_detect_dataflow_prefix, sclass
    args indicator
    
    * DEPRECATED: Redirect to direct YAML metadata lookup
    * This hardcoded approach is no longer used; keeping for backward compatibility
    capture _get_dataflow_direct "`indicator'"
    if (_rc == 0 & "`r(dataflows)'" != "") {
        sreturn local dataflow "`r(dataflows)'"
        exit
    }
    
    * If _get_dataflow_direct is not available, use cache-based fallback
    capture _get_dataflow_for_indicator `indicator'
    if (_rc == 0 & "`r(dataflows)'" != "") {
        sreturn local dataflow "`r(first)'"
        exit
    }
    
    * Final fallback: GLOBAL_DATAFLOW
    sreturn local dataflow "GLOBAL_DATAFLOW"

end


*******************************************************************************
* Helper program: apply one disaggregation selection (shared rule with R/Python)
*******************************************************************************

program define _unicef_dataflow_exists, rclass
* r(exists) 0 when the UNICEF warehouse answers 404 for the dataflow, else 1.
* A dataflow with a schema shipped with the package exists; for any other, one
* request to the dataflow endpoint (no network: 1, and the download says so).
* As Python (_check_dataflow_exists) and R (.check_dataflow_exists).
* Syntax: _unicef_dataflow_exists flow

  version 14
  args flow
  return scalar exists = 1
  if ("`flow'" == "") exit
  capture findfile "_dataflows/`flow'.yaml"
  if (_rc == 0) exit
  capture confirm file "`c(sysdir_plus)'_/_dataflows/`flow'.yaml"
  if (_rc == 0) exit
  tempfile resp
  capture copy "https://sdmx.data.unicef.org/ws/public/sdmxapi/rest/dataflow/UNICEF/`flow'/latest" "`resp'", replace public
  if (_rc == 601) return scalar exists = 0
end


*******************************************************************************
* _unicef_empty_long: an empty long result, with the core columns (#335)
*******************************************************************************
* The eight columns of Python's _EMPTY_LONG_COLUMNS and R's .empty_long_result,
* in their order, with no rows: iso3 country period geo_type indicator
* indicator_name value unit. period and value are double, as in a result
* with rows; geo_type is byte. An empty result had no variables, so code
* written for one with rows (keep, generate, merge on iso3) failed on it.
* With simplify, the six Stata's simplify keeps on a result with rows (Python
* and R keep indicator_name instead of geo_type). With raw, nothing is
* created and the data are cleared, as these exits did before; Python and R
* add no columns to a raw result either. (fromfile's empty exit does not call
* it with raw: the file's own columns stay.) Unless nochar, the query is recorded in the characteristics
* a result with rows carries, query_status included (#259).
* Syntax: _unicef_empty_long, [raw simplify nochar status() indicator()
*         dataflow() countries() start() end()]
program define _unicef_empty_long
    version 14
    syntax [, RAW SIMPLIFY NOCHAR STATUS(string) INDicator(string) ///
        DATAflow(string) COUNTRIES(string) START(string) END(string)]
    clear
    if ("`raw'" != "") exit
    quietly {
        generate str3 iso3 = ""
        generate str1 country = ""
        generate double period = .
        generate byte geo_type = .
        generate str1 indicator = ""
        generate str1 indicator_name = ""
        generate double value = .
        generate str1 unit = ""
        if ("`simplify'" != "") keep iso3 country period geo_type indicator value
    }
    if ("`nochar'" != "") exit
    char _dta[unicefdata_timestamp] "`c(current_date)' `c(current_time)'"
    char _dta[unicefdata_indicator] "`indicator'"
    char _dta[unicefdata_dataflow]  "`dataflow'"
    if ("`status'" != "" & "`status'" != "ok") {
        char _dta[unicefdata_query_status] "`status'"
    }
    if ("`countries'" != "") char _dta[unicefdata_countries] "`countries'"
    if (("`start'" != "" & "`start'" != "0") | ("`end'" != "" & "`end'" != "0")) {
        char _dta[unicefdata_year] "`start':`end'"
    }
end

program define _unicef_year_miss, rclass
* Keep the observations in the requested years, for data fetched without the
* year filter (diagnose, and the rerun for years with no data). When the data
* had observations and none is in the years, says why, with the same rule and
* words as Python (_classify_year_miss) and R (.classify_year_miss):
*   r(query_status)    "year_beyond_range": every requested year is before
*                      the first year with data or after the last;
*                      "year_not_found": otherwise (a gap); else empty
*   r(available_years) the years with data
*   r(nearest_year)    the year with data nearest a requested year (the
*                      earlier on a tie)
*   r(message)         that, in words
* varname: the period, numeric (2020, 2020.25 for months) or a string that
* starts with the year (time_period as served, with raw).
* Syntax: _unicef_year_miss varname, [start(#) end(#) list(numlist)
*         indicator(string) countries(string)]

  version 14
  syntax varname, [START(integer 0) END(integer 0) LIST(numlist sort) INDicator(string) COUNTRIES(string)]
  if (_N == 0 | (`start' <= 0 & `end' <= 0 & "`list'" == "")) exit
  local n0 = _N
  tempvar y
  capture confirm string variable `varlist'
  if (_rc == 0) quietly gen int `y' = real(substr(`varlist', 1, 4))
  else quietly gen int `y' = floor(`varlist') if `varlist' < .
  quietly levelsof `y', local(avail_years) clean
  if ("`list'" != "") {
    tempvar inlist
    quietly gen byte `inlist' = 0
    foreach t of local list {
      quietly replace `inlist' = 1 if `y' == `t'
    }
    quietly keep if `inlist'
  }
  else {
    if (`start' > 0) quietly drop if `y' < `start'
    if (`end' > 0) quietly drop if `y' > `end'
  }
  if (_N > 0 | `n0' == 0 | "`avail_years'" == "") exit

  local navail : word count `avail_years'
  local min_yr : word 1 of `avail_years'
  local max_yr : word `navail' of `avail_years'
  if ("`list'" != "") {
    local nlist : word count `list'
    local lo : word 1 of `list'
    local hi : word `nlist' of `list'
    local year_desc = subinstr("`list'", " ", ", ", .)
    local beyond 1
    foreach t of local list {
      if (`t' >= `min_yr' & `t' <= `max_yr') local beyond 0
    }
  }
  else {
    local lo = cond(`start' > 0, `start', `end')
    local hi = cond(`end' > 0, `end', `start')
    local year_desc = cond(`lo' == `hi', "`lo'", "`lo'-`hi'")
    local beyond = (`hi' < `min_yr' | `lo' > `max_yr')
  }
  local nearest = .
  local min_dist = .
  foreach yr of local avail_years {
    if ("`list'" != "") {
      local dist = .
      foreach t of local list {
        if (abs(`yr' - `t') < `dist') local dist = abs(`yr' - `t')
      }
    }
    else local dist = max(`lo' - `yr', `yr' - `hi', 0)
    if (`dist' < `min_dist') {
      local min_dist = `dist'
      local nearest = `yr'
    }
  }
  local where = subinstr(itrim(strtrim(upper(subinstr(`"`countries'"', ",", " ", .)))), " ", ", ", .)
  local for_where = cond("`where'" != "", " for `where'", "")
  local prefix = cond("`indicator'" != "", "`indicator': ", "")
  local span = cond(`min_yr' == `max_yr', "`min_yr'", "`min_yr'-`max_yr'")
  local years_word = cond(`navail' == 1, "year", "years")
  if (`beyond') {
    return local query_status "year_beyond_range"
    return local message "`prefix'no data`for_where' in `year_desc', which is outside the years with data`for_where' (`span'); the nearest is `nearest'."
  }
  else {
    return local query_status "year_not_found"
    return local message "`prefix'no data`for_where' in `year_desc'. There is data`for_where' in `navail' other `years_word' (`span'); the nearest is `nearest'."
  }
  return local available_years "`avail_years'"
  return scalar nearest_year = `nearest'
end


*******************************************************************************
* _unicef_fill_indicator_names: indicator_name from the shipped metadata (#241)
*******************************************************************************
* The name of each code in indicator, from the shipped registry
* _unicefdata_indicators.yaml: the file and field Python
* (_load_indicators_metadata_for_enrichment) and R (.fill_indicator_names)
* read, with no request. A code the registry does not name keeps its value
* (empty, or the label the API served). Creates indicator_name when absent;
* does nothing without a string indicator variable. When the file is
* missing, the column is created and left as it is.
* Syntax: _unicef_fill_indicator_names, yaml(path)
program define _unicef_fill_indicator_names
    version 14
    syntax , YAML(string)
    capture confirm string variable indicator
    if (_rc != 0) exit
    quietly {
        capture confirm variable indicator_name
        if (_rc == 0) {
            * an all-empty served label column can be imported as numeric
            capture confirm string variable indicator_name
            if (_rc != 0) drop indicator_name
        }
        capture confirm variable indicator_name
        if (_rc != 0) generate str1 indicator_name = ""
        label variable indicator_name "Indicator name"
        if (_N == 0 | !fileexists(`"`yaml'"')) exit
        levelsof indicator, local(_codes) clean
        foreach _code of local _codes {
            capture __unicef_rdm_lookup, yamlfile(`"`yaml'"') indicator("`_code'")
            if (_rc != 0) continue
            if (r(found) != 1) continue
            local _nm `"`r(f_name)'"'
            if (`"`_nm'"' != "") replace indicator_name = `"`_nm'"' if indicator == "`_code'"
        }
    }
end


program define _unicef_multi_rows
* The rows of one indicator's fetch that a several-indicator request asked
* for: the requested countries (ref_area) and, unless circa (which wants the
* nearest years), the requested years or year list (time_period). None left
* means the fetch is a miss, so the indicator goes on to the fallbacks and the
* classification, as one indicator does. get_sdmx returns every country's
* rows (its paged request has no country segment), a year list is requested
* as its envelope, and diagnose requests every year. (#204 review.)
* Syntax: _unicef_multi_rows, [countries(string) start(#) end(#)
*         list(numlist) circa]

  version 14
  syntax , [COUNTRIES(string) START(integer 0) END(integer 0) LIST(numlist sort) CIRCA]
  if (_N == 0) exit
  if (`"`countries'"' != "") {
    * ref_area, or ref_area_orig in MG_FLOW (#226)
    _unicef_country_var
    if ("`r(var)'" != "") _unicef_keep_countries `r(var)', countries(`countries') nonote
  }
  if (_N == 0 | "`circa'" != "") exit
  capture confirm variable time_period
  if (_rc) exit
  local yl = cond("`list'" != "", "list(`list')", "")
  _unicef_year_miss time_period, start(`start') end(`end') `yl'
end


program define _unicef_country_var, rclass
* The served variable countries() filters (#226): ref_area, or ref_area_orig
* in a dataflow with no ref_area (MG_FLOW: the country of origin). Python's
* _country_column and R's .country_column. r(var) is "" when neither is there.
  version 14
  local var ""
  foreach v in ref_area ref_area_orig {
    capture confirm variable `v', exact
    if (_rc == 0) {
      local var "`v'"
      continue, break
    }
  }
  return local var "`var'"
end


program define _unicef_keep_countries, rclass
* Keep the requested countries (and aggregates). Codes are compared upper-cased
* on both sides: a few REF_AREA codes carry lower-case letters
* (UNSDG_OCEANIAexAUSNZL). The requested codes are also checked against the
* shipped country list (_unicefdata_countries.yaml, the warehouse's CL_COUNTRY
* codelist) and region list (_unicefdata_regions.yaml, CL_WORLD_REGIONS): an
* unknown code is still requested - the warehouse adds codes
* between syncs - and named in a note. Python and R do the same.
* Returns:
*   r(status)    "country_not_found": the data had observations, none for the
*                requested codes; "country_unknown": the same, and none of the
*                codes is in the shipped list; else ""
*   r(message)   that, in words
*   r(unknown)   the requested codes the shipped list does not have
*   r(available) when nothing was kept: the first 20 codes that have data
* A row is also kept when its ref_area_parent is a requested code (#226).
* Syntax: _unicef_keep_countries varname, countries(string)

  version 14
  syntax [anything(name=var)] [, COUNTRIES(string) INDicator(string) NONOTE]
  if (`"`countries'"' == "" | "`var'" == "") exit
  capture confirm variable `var', exact
  if (_rc) exit
  local n0 = _N
  local codes = upper(subinstr(`"`countries'"', ",", " ", .))
  local codes : list uniq codes

  * The shipped lists, read line by line (one "  CODE: name" per code): the
  * country list, then _unicefdata_regions.yaml (CL_WORLD_REGIONS, which has
  * a few aggregates CL_COUNTRY lacks: WB_MI, UNDEV_*). Python and R read the
  * same two. Nothing is reported when the country list cannot be read.
  local unknown ""
  local listed 0
  local pending "`codes'"
  foreach part in countries regions {
    if ("`part'" == "regions" & `listed' == 0) continue, break
    capture findfile _unicefdata_`part'.yaml
    local yaml = cond(_rc == 0, "`r(fn)'", "`c(sysdir_plus)'_/_unicefdata_`part'.yaml")
    capture confirm file "`yaml'"
    if (_rc) continue
    tempname fh
    file open `fh' using "`yaml'", read text
    file read `fh' line
    local inblock 0
    while (r(eof) == 0 & "`pending'" != "") {
      if (`"`line'"' == "`part':") local inblock 1
      else if (`inblock' & ustrregexm(`"`line'"', "^  ([A-Za-z0-9_]+):")) {
        if ("`part'" == "countries") local listed = `listed' + 1
        local hit = upper(ustrregexs(1))
        local pending : list pending - hit
      }
      else if (`inblock' & ustrregexm(`"`line'"', "^[^ ]")) continue, break
      file read `fh' line
    }
    file close `fh'
  }
  if (`listed' > 0) local unknown "`pending'"

  tempvar keep
  quietly gen byte `keep' = 0
  foreach c of local codes {
    quietly replace `keep' = 1 if upper(`var') == "`c'"
  }
  * Or the region's country, ref_area_parent (#226; JP, 6 Dec 2026). Six
  * dataflows have it. In the subnational ones (EDUCATION_FLS_SUBNATIONAL,
  * CME_SUBNATIONAL, PT_CM_SUBNATIONAL, WASH_HOUSEHOLD_SUBNAT) ref_area is
  * the region and the parent its country, so a country code found nothing.
  * In FUNCTIONAL_DIFF the parent repeats ref_area, except Pakistan's rows:
  * four provincial MICS surveys with parent PAK, which countries(PAK) now
  * finds (live, 6 Dec 2026). As Python's _in_countries and R's .in_countries.
  capture confirm string variable ref_area_parent, exact
  if (_rc == 0 & "`var'" != "ref_area_parent") {
    foreach c of local codes {
      quietly replace `keep' = 1 if upper(ref_area_parent) == "`c'"
    }
  }
  quietly count if `keep'
  local status ""
  if (r(N) == 0 & `n0' > 0) {
    quietly levelsof `var', local(have) clean
    local navail : word count `have'
    local avail ""
    forvalues i = 1/`=min(20, `navail')' {
      local avail "`avail' `: word `i' of `have''"
    }
    return local available = strtrim("`avail'")
    local k_unknown : word count `unknown'
    local k_codes : word count `codes'
    * The words of Python's and R's messages (indicator first, codes
    * separated by commas). country_not_found is a known code with no data in
    * any year; it said "the data exists, but not for ... Check the country
    * codes", for a code that was right.
    local where = subinstr("`codes'", " ", ", ", .)
    local prefix = cond("`indicator'" != "", subinstr(strtrim("`indicator'"), " ", ", ", .) + ": ", "")
    if (`k_unknown' > 0 & `k_unknown' == `k_codes') {
      local status "country_unknown"
      local msg "`prefix'no data for `where', which is not in the country list shipped with unicefdata (CL_COUNTRY). Check the code: ISO3, or an aggregate code (unicefdata aggregates, list)."
    }
    else {
      local status "country_not_found"
      local msg "`prefix'no data for `where' in any year; other countries have data for this indicator."
    }
    if ("`nonote'" == "") di as text "Note: `msg'"
    return local message "`msg'"
    return local status "`status'"
  }
  if ("`unknown'" != "" & "`status'" != "country_unknown") {
    di as text "Note: not in the country list shipped with unicefdata (CL_COUNTRY): `unknown'. Requested anyway; check the code (ISO3, or an aggregate code: unicefdata aggregates, list)."
  }
  return local unknown "`unknown'"
  quietly keep if `keep'
end


program define _unicef_dim_absent, rclass
* A selection on a dimension the data does not have (#463): the selection is
* ignored, said in one line, and returned for r() as the dimension_absent
* warning. The same rule and words as Python (sdmx_client._dimension_absent)
* and R (unicef_core.R .dimension_absent):
*
*   "<indicator> has no <dim> dimension; the selection <codes> is ignored"
*
* Nothing to say (r(absent) empty) for no selection, ALL (which unicefdata.ado
* has already made empty) or _T alone. The hint names what the dataflow does
* serve, from its shipped schema ("CME serves sex, wealth_quintile"); none
* when the schema is not shipped. Before #463 Stata said it before the fetch,
* from the schema, as "NOT supported", in error colour.
  syntax , dim(string) indicator(string) [values(string) dataflow(string) metadatapath(string)]
  local codes = upper(strtrim(subinstr(subinstr(`"`values'"', ",", " ", .), "+", " ", .)))
  if (`"`codes'"' == "" | `"`codes'"' == "_T") exit
  if (strpos(" `codes' ", " ALL ") > 0) exit
  local codes : list uniq codes
  local codes : subinstr local codes " " "+", all
  local indicator = upper(strtrim(`"`indicator'"'))
  local msg "`indicator' has no `dim' dimension; the selection `codes' is ignored"

  local hint ""
  local dataflow = strtrim("`dataflow'")
  if ("`dataflow'" != "" & `"`metadatapath'"' != "") {
    local schema_file `"`metadatapath'_dataflows/`dataflow'.yaml"'
    capture confirm file `"`schema_file'"'
    if (_rc == 0) {
      local served ""
      local in_dims 0
      tempname fh
      file open `fh' using `"`schema_file'"', read text
      file read `fh' line
      while (r(eof) == 0) {
        local t = strtrim(`"`macval(line)'"')
        if (`"`t'"' == "dimensions:") local in_dims 1
        else if (`in_dims' & regexm(`"`macval(line)'"', "^[a-z_]+:")) local in_dims 0
        else if (`in_dims' & regexm(`"`t'"', "^- id: *([A-Za-z0-9_]+)")) {
          local d = regexs(1)
          if (!inlist("`d'", "REF_AREA", "COUNTRY", "INDICATOR", "TIME_PERIOD")) {
            local served "`served' `=lower("`d'")'"
          }
        }
        file read `fh' line
      }
      file close `fh'
      local served = strtrim("`served'")
      if ("`served'" != "") {
        local served : subinstr local served " " ", ", all
        local hint "`dataflow' serves `served'"
      }
      else local hint "`dataflow' has no disaggregation dimension"
    }
  }
  di as text "Note: `msg'"
  return local absent "1"
  return local message "`msg'"
  return local hint "`hint'"
end


program define _unicef_select_dim
* Apply a disaggregation selection to one variable. One rule for every
* dimension, shared with Python (sdmx_client._select_codes) and R
* (unicef_core.R .select_codes):
*
*   values("")  or values("ALL")  -> nothing to do (default handled upstream;
*                                    ALL keeps every value, the total included)
*   values("Q1") / values("Q1+Q5") -> keep those codes, matched in any case
*
* unicefdata.ado normalises the user's spelling first: spaces, "+" and commas
* all separate codes, and ALL anywhere means every value.
*
* Requested codes that are not served are dropped with a note naming the
* values that are. If none is served:
*   - a selection the user made (userspec) returns 0 observations, said
*     loudly - the honest answer to a specific request;
*   - a default the user did not ask for keeps everything: a default never
*     empties a result;
*   - a request for the total _T alone means the default (#276): PD for
*     disability, the age list's first served code for age; else everything.
*     Under raw (no defaults) it keeps everything, judged per indicator (#478).
*
* Replaces seven copies of the same block in unicefdata.ado (3 Dec 2026),
* which also missed codes partly unserved (wealth(Q1 Q9) dropped Q9 without a
* word) and emptied the result when the automatic disability default _T was
* not served. It lives here, not in its own .ado, because the package
* manifest is at Stata's limit of 100 files (see qa/check_pkg_manifests.py).
*
* Syntax: _unicef_select_dim varname, values(string) [userspec name(string)
*         label(string) indicator(string) verbose raw]
* raw: no defaults, as Python and R with raw. An explicit _T alone that is
* not served keeps every value (no PD or age default), judged per indicator
* when the data hold several (#478).
* Call it with -noisily- from inside a -quietly- block, or its notes are lost.
*
* Requested codes not served (userspec only) are the filter_not_served
* warning (#468): one line per indicator, "<indicator>: <label> <codes> not in
* the data[ - returning 0 rows]; values served: <values>", the words of
* Python and R; label() is the output column (wealth_quintile, not wealth).
* Each is handed back to the caller in its locals _fns_n and
* _fns_<j>_msg/_hint (c_local); the caller sets _fns_n to 0 first. With a
* variable indicator (several indicators, raw) each indicator's own served
* values decide, as Python and R select each indicator on its own; else
* indicator() names it.

  version 14
  syntax varname, [VALues(string) USERspec NAME(string) LABel(string) ///
      INDicator(string) VERbose RAW]

  local values = upper("`values'")
  if ("`values'" == "" | "`values'" == "ALL" | _N == 0) exit
  if ("`name'" == "") local name "`varlist'"
  if ("`label'" == "") local label "`varlist'"

  * A row with no value here from an indicator without this dimension,
  * appended to one with it (several indicators), is kept: the selection is
  * not about it. NT_ANT_HAZ_NE2 with CME_MRY0T4 kept only NT's rows: the
  * default age _T dropped every CME row, which has no age. (Parity case
  * C19.) A row with no value from an indicator that has the dimension is not
  * one of the codes selected, and goes, as in Python (isin) and R; it was
  * kept (#479). See the end of this program.
  tempvar keep na
  quietly gen byte `na' = missing(`varlist')
  quietly gen byte `keep' = strpos("+`values'+", "+" + upper(`varlist') + "+") > 0
  quietly count if `keep'
  local nkeep = r(N)

  capture quietly levelsof `varlist', local(served) clean
  local served_up = upper(`"`served'"')
  local missing ""
  foreach c in `=subinstr("`values'", "+", " ", .)' {
    local hit : list c in served_up
    if (!`hit') local missing "`missing' `c'"
  }
  local missing = trim("`missing'")

  if (`nkeep' == 0) {
    * Nothing served. An explicit _T alone means the default, as in Python
    * (_select_codes hands the dimension back) and R (#276): PD for
    * disability, the first served of the age list for age. With no other
    * default served, every value is kept, as below.
    if ("`userspec'" != "" & "`values'" == "_T" & "`raw'" == "") {
      _unicef_default_code `varlist', name(`name')
      local _def "`r(code)'"
      if ("`_def'" != "" & "`_def'" != "_T") {
        if ("`verbose'" != "") di as text "  `name': _T not in the data; the default `_def' is used"
        _unicef_select_dim `varlist', values("`_def'") name(`name') `verbose'
        exit
      }
    }
    if ("`userspec'" == "" | "`values'" == "_T") {
      if ("`verbose'" != "") {
        di as text "  `name' default `values' not present in this data; keeping all"
      }
      exit
    }
  }

  * The caller's codes that are not served: said, and handed back for r(),
  * once per indicator (filter_not_served, #468). A default is never said.
  * Judged per indicator: a code one indicator serves can be missing from
  * another's rows (several indicators in raw), so `missing', over every
  * row, is not the test.
  if ("`userspec'" != "") {
    local _fns_inds ""
    capture confirm string variable indicator, exact
    if (_rc == 0) {
      quietly levelsof indicator if !`na', local(_fns_inds) clean
    }
    if (`"`_fns_inds'"' == "") local _fns_inds "`indicator'"
    if (`"`_fns_inds'"' == "") local _fns_inds "."
    local _fns_j 0
    foreach _fi of local _fns_inds {
      if ("`_fi'" == ".") {
        local _fs "`served'"
        local _fkeep = `nkeep'
        local _fpre ""
      }
      else {
        capture confirm string variable indicator, exact
        if (_rc == 0) {
          capture quietly levelsof `varlist' if indicator == "`_fi'", local(_fs) clean
          quietly count if `keep' & indicator == "`_fi'"
          local _fkeep = r(N)
        }
        else {
          local _fs "`served'"
          local _fkeep = `nkeep'
        }
        local _fpre "`_fi': "
      }
      local _fs_up = upper(`"`_fs'"')
      local _fmiss ""
      foreach c in `=subinstr("`values'", "+", " ", .)' {
        local hit : list c in _fs_up
        if (!`hit') local _fmiss "`_fmiss' `c'"
      }
      local _fmiss = trim("`_fmiss'")
      if ("`_fmiss'" == "") continue
      * An explicit _T alone that this indicator does not serve means its
      * default, not a code to warn about (Python and R hand it back).
      if (`_fkeep' == 0 & "`values'" == "_T") continue
      local _fs_txt = cond(`"`_fs'"' == "", "(none)", `"`_fs'"')
      local _fz = cond(`_fkeep' == 0, " - returning 0 rows", "")
      local _fmsg `"`_fpre'`label' `=subinstr("`_fmiss'", " ", "+", .)' not in the data`_fz'; values served: `_fs_txt'"'
      if (`"`_fs'"' == "") local _fhint "nothing is served for this dimension"
      else local _fhint `"select from `_fs', or ALL for every value"'
      di as text `"Note: `_fmsg'"'
      local ++_fns_j
      c_local _fns_`_fns_j'_msg `"`_fmsg'"'
      c_local _fns_`_fns_j'_hint `"`_fhint'"'
      c_local _fns_`_fns_j'_ind "`_fi'"
    }
    c_local _fns_n `_fns_j'
  }
  * raw, several indicators: an explicit _T alone that an indicator does not
  * serve keeps that indicator's rows, as Python (_filter_raw hands the
  * dimension back and raw applies no default) and R. `keep' was judged over
  * every row, so a _T served by one indicator dropped all the rows of
  * another without a word (#478). Without raw each indicator is selected on
  * its own, so this cannot arise.
  if ("`raw'" != "" & "`values'" == "_T") {
    capture confirm string variable indicator, exact
    if (_rc == 0) {
      tempvar _ik
      quietly egen byte `_ik' = max(`keep' & !`na'), by(indicator)
      quietly replace `keep' = 1 if `_ik' == 0
    }
  }
  * The rows with no value of an indicator that has no value here are kept;
  * an indicator's own rows with no value go (#479). Judged per indicator
  * when there is an indicator variable (several indicators, raw); else over
  * every row.
  tempvar _hv
  capture confirm string variable indicator, exact
  if (_rc == 0) quietly egen byte `_hv' = max(!`na'), by(indicator)
  else {
    quietly count if !`na'
    quietly gen byte `_hv' = (r(N) > 0)
  }
  quietly keep if `keep' | (`na' & !`_hv')
end


*******************************************************************************
* Helper program: the default code of a dimension the user did not select
*******************************************************************************
program define _unicef_default_code, rclass
* Returns in r(code) the value a dimension defaults to, chosen from the values
* served (the same in Python's _clean_dataframe and R's filter_unicef_data):
*   - _T wherever it is served, whatever the indicator metadata says;
*   - else, for age, the first served of Y0T4 Y0T14 Y0T17 Y15T49 ALLAGE
*     (Y0T4 is the whole population of the NUTRITION under-5 indicators);
*   - else, for disability, PD (persons without disabilities);
*   - else "" - every value is kept.
* Syntax: _unicef_default_code varname, name(sex|age|...|disability)

  version 14
  syntax varname, [NAME(string)]

  capture confirm string variable `varlist'
  if (_rc) exit
  local cands "_T"
  if ("`name'" == "age") local cands "_T Y0T4 Y0T14 Y0T17 Y15T49 ALLAGE"
  if ("`name'" == "disability") local cands "_T PD"
  * The first candidate served. A bare -exit- inside the loop acted as
  * -continue- (it does not leave a program from inside a loop), so the LAST
  * served candidate was returned: age Y0T4 where _T and Y0T4 are both
  * served, disability PD where _T and PD are (#336).
  local code ""
  foreach c of local cands {
    quietly count if upper(`varlist') == "`c'"
    if (r(N) > 0) {
      local code "`c'"
      continue, break
    }
  }
  return local code "`code'"
end


*******************************************************************************
* Helper program: Validate disaggregation filters against YAML codelists
*******************************************************************************

program define _unicef_validate_filters, sclass
    args sex age wealth residence maternal_edu metadata_path
    
    local yaml_file "`metadata_path'_unicefdata_codelists.yaml"
    local warnings ""
    
    capture confirm file "`yaml_file'"
    if (_rc != 0) {
        * YAML file not found - skip validation
        exit
    }
    
    capture which yaml
    if (_rc != 0) {
        * yaml command not available - skip validation
        exit
    }
    
    * Validate sex
    * Each code of a list ("F+M") is checked on its own.
    foreach v in `=subinstr("`sex'", "+", " ", .)' {
        if !inlist("`v'", "_T", "F", "M", "ALL") {
            noi di as text "Warning: sex value '`v'' may not be valid. Expected: _T, F, M"
        }
    }
    
    * Validate wealth
    foreach v in `=subinstr("`wealth'", "+", " ", .)' {
        if !inlist("`v'", "_T", "Q1", "Q2", "Q3", "Q4", "Q5", "ALL") {
            noi di as text "Warning: wealth value '`v'' may not be valid. Expected: _T, Q1-Q5"
        }
    }
    
    * Validate residence
    foreach v in `=subinstr("`residence'", "+", " ", .)' {
        * URBAN, RURAL and TOTAL are mapped to U, R and _T before this check.
        if !inlist("`v'", "_T", "U", "R", "ALL") {
            noi di as text "Warning: residence value '`v'' may not be valid. Expected: _T, U, R"
        }
    }
    
end


*******************************************************************************
* Helper program: the from() value of a `unicefdata, sync(aggregates)' line.
* -syntax- strips simple or compound outer quotes and keeps parentheses inside
* the value (e.g. "C:/Program Files (x86)/..."); every other option the user
* typed is swallowed by *. Runs in its own frame so its locals touch nothing.
*******************************************************************************

program define _unicefdata_sync_from, rclass
    syntax [anything] [, FROM(string) *]
    return local from `"`from'"'
end


*******************************************************************************
* Helper program: Legacy fallback (deprecated, kept for compatibility)
*******************************************************************************

program define _unicef_detect_dataflow, sclass
    args indicator
    
    * Use direct YAML metadata lookup (replaces hardcoded prefix mapping)
    capture _get_dataflow_direct "`indicator'"
    if (_rc == 0 & "`r(dataflows)'" != "") {
        sreturn local dataflow "`r(dataflows)'"
        exit
    }
    
    * Final fallback
    sreturn local dataflow "GLOBAL_DATAFLOW"
    
end


*******************************************************************************
* Helper program: drop the subnational dataflows from a list of dataflows
*******************************************************************************
* The spec's resolver walks the same dataflows in Python, R and Stata. Stata
* alone restricts subnational dataflows to the subnational option (large
* downloads), and checked only the first dataflow: since the walk follows the
* resolver, a fallback could reach CME_SUBNATIONAL and the like without it.
* The patterns are those of the first dataflow's check. s(kept), s(dropped).

program define _unicef_drop_subnat, sclass
    sreturn clear
    local kept ""
    local dropped ""
    foreach df of local 0 {
        local u = upper("`df'")
        if (strmatch("`u'", "*_SUBNAT") | strmatch("`u'", "*_SUB") | strmatch("`u'", "*_SUBNATIONAL") | strmatch("`u'", "*_SUBNAT_*")) {
            local dropped "`dropped' `df'"
        }
        else {
            local kept "`kept' `df'"
        }
    }
    sreturn local kept = strtrim("`kept'")
    sreturn local dropped = strtrim("`dropped'")
end


*******************************************************************************
* Mata: quote-safe RDM helpers (rdm_* chars + default/verbose RDM blocks).
* Mata functions in an ado-file are PRIVATE to the ado-file, so this file
* embeds its own copies (see the note in __unicef_rdm_lookup.ado; keep the
* implementations in sync with _unicef_rdm_describe.ado /
* _unicef_indicator_info.ado).
*******************************************************************************

capture mata: mata drop _unicef_rdm_setchar()
capture mata: mata drop _unicef_rdm_setflags()
capture mata: mata drop _unicef_rdm_tax()
capture mata: mata drop _unicef_rdm_r2locals()
capture mata: mata drop _unicef_rdm_paras()
capture mata: mata drop _unicef_rdm_section()
capture mata: mata drop _unicef_rdm_relcodes()
capture mata: mata drop _unicef_rdm_related_line()
capture mata: mata drop _unicef_rdm_postblock()

mata:

// Set dataset char _dta[charname] from r(f_<fkey>) when non-empty
// (quote-safe: never interpolates the value into a command line).
// Values may carry real newlines (multi-paragraph long-form texts).
void _unicef_rdm_setchar(string scalar charname, string scalar fkey)
{
    string scalar v

    v = st_global("r(f_" + fkey + ")")
    if (v != "") st_global("_dta[" + charname + "]", v)
}

// Set dataset char _dta[charname] to the space-separated list of TRUE
// classification flags among sdg sowc covid emergency countdown2030
// unicef_custodian, read from the r(f_is_*) results of an immediately
// preceding __unicef_rdm_lookup call.  Omitted when none are true.
void _unicef_rdm_setflags(string scalar charname)
{
    string rowvector fl
    string scalar    v
    real scalar      i

    fl = ("sdg", "sowc", "covid", "emergency", "countdown2030", "unicef_custodian")
    v = ""
    for (i = 1; i <= cols(fl); i++) {
        if (st_global("r(f_is_" + fl[i] + ")") == "true") {
            v = v + (v != "" ? " " : "") + fl[i]
        }
    }
    if (v != "") st_global("_dta[" + charname + "]", v)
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

// Copy r(f_<name>) return macros into caller locals <prefix><name>
// without any macro interpolation (quote-safe capture)
void _unicef_rdm_r2locals(string scalar names, string scalar lprefix)
{
    string rowvector toks
    real scalar      i

    toks = tokens(names)
    for (i = 1; i <= cols(toks); i++) {
        st_local(lprefix + toks[i], st_global("r(f_" + toks[i] + ")"))
    }
}

// Split a long-form text into paragraphs on blank-line separators
// (one or more consecutive newlines beyond the first); empty paragraphs
// are dropped and each paragraph is trimmed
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

// ---------------------------------------------------------------------------
// Print one long-form section (display tiering, roadmap pass 2):
//   fullmeta = 0 : first paragraph only, header annotated
//                  "(paragraph 1 of N - fullmetadata for all)" when N > 1
//   fullmeta = 1 : all paragraphs, blank line between paragraphs
// Nothing is printed when the text is empty.  Single newlines inside a
// paragraph are flattened to spaces; wrapping is SMCL {p # # #} only.
// ---------------------------------------------------------------------------
void _unicef_rdm_section(string scalar label, string scalar s, real scalar fullmeta)
{
    string colvector paras
    string scalar    ann
    real scalar      n, i, nshow

    if (strtrim(s) == "") return
    paras = _unicef_rdm_paras(s)
    n = rows(paras)
    if (n == 0) return

    nshow = (fullmeta ? n : 1)
    ann = ""
    if (fullmeta == 0 & n > 1) {
        ann = " {txt}(paragraph 1 of " + strofreal(n) + " " + uchar(8212) +
              " {bf:fullmetadata} for all)"
    }
    printf("{txt}    {bf:%s}%s\n", label, ann)
    for (i = 1; i <= nshow; i++) {
        printf("{p 6 6 2}{res}%s{p_end}\n", subinstr(paras[i], char(10), " "))
        if (i < nshow) printf("\n")
    }
}

// Tokenize a related_indicators value ("CODE1; CODE2; ...") into codes
string rowvector _unicef_rdm_relcodes(string scalar rel)
{
    return(tokens(subinstr(rel, ";", " ")))
}

// ---------------------------------------------------------------------------
// Related line with blue info() links: first maxshow codes as
// {stata unicefdata, info(CODE):CODE} links, then "+K more" linking to
// unicefdata describe (which lists all related codes with names)
// ---------------------------------------------------------------------------
void _unicef_rdm_related_line(string scalar rel, real scalar maxshow, string scalar code)
{
    string rowvector codes
    string scalar    q, s
    real scalar      i, n, k

    codes = _unicef_rdm_relcodes(rel)
    n = cols(codes)
    if (n == 0) return

    q = char(34)
    s = ""
    for (i = 1; i <= min((n, maxshow)); i++) {
        s = s + (i > 1 ? "  " : "") +
            "{stata " + q + "unicefdata, info(" + codes[i] + ")" + q + ":" + codes[i] + "}"
    }
    k = n - maxshow
    if (k > 0) {
        s = s + "  {stata " + q + "unicefdata describe, indicator(" + code + ")" + q +
            ":+" + strofreal(k) + " more}"
    }
    printf("{p 4 6 2}{txt}Related ({res}%s{txt}):  %s{p_end}\n", strofreal(n), s)
}

// ---------------------------------------------------------------------------
// Post-fetch RDM reference block (section 12d), reading the pre-captured
// m_* (short fields) and det_* (long-form fields) locals of the caller -
// quote-safe: values travel via st_local() and printf("%s"), never through
// macro interpolation.  Silently prints nothing when the indicator carries
// no RDM enrichment (empty m_rdm_id).
//   full = 0 : compact default block (definition teaser, sector, SDG,
//              custodian/sources) + the four long-form sections (tiered)
//   full = 1 : fuller verbose block (sector, type, SDG, flags incl.
//              countdown2030/unicef_custodian when true, linkified
//              Related) + the four long-form sections (tiered)
//   fullmeta : 1 shows all paragraphs of the long-form sections
// ---------------------------------------------------------------------------
void _unicef_rdm_postblock(string scalar code, real scalar full, real scalar fullmeta)
{
    string scalar rid, def, tax, ityp, sdgline, is_sdg, target, flagline
    string scalar cust, src, rel
    string rowvector fl
    real scalar      i

    rid = st_local("m_rdm_id")
    if (rid == "") return                      // silently omit the whole block

    printf("\n{txt}  {bf:RDM Reference Metadata:} {res}%s\n", code)

    if (full == 0) {
        def = subinstr(st_local("m_definition"), char(10), " ")
        if (def != "") {
            if (ustrlen(def) > 160) def = usubstr(def, 1, 157) + "..."
            printf("{p 4 6 2}{res}%s{p_end}\n", def)
        }
    }

    tax = _unicef_rdm_tax(st_local("m_sector"), st_local("m_domain"),
                          st_local("m_subdomain"))
    if (tax != "") printf("{txt}    Sector:    {res}%s\n", tax)

    if (full) {
        ityp = st_local("m_indicator_type")
        if (ityp != "") printf("{txt}    Type:      {res}%s\n", ityp)
    }

    is_sdg = st_local("m_is_sdg")
    target = st_local("m_sdg_target")
    if (is_sdg != "" | target != "") {
        sdgline = (is_sdg == "true" ? "yes" : (is_sdg == "false" ? "no" : is_sdg))
        if (target != "") {
            sdgline = (sdgline != "" ? sdgline + "  " : "") + "(target " + target + ")"
        }
        printf("{txt}    SDG:       {res}%s\n", sdgline)
    }

    if (full) {
        fl = ("sdg", "sowc", "covid", "emergency")
        flagline = ""
        for (i = 1; i <= cols(fl); i++) {
            if (st_local("m_is_" + fl[i]) != "") {
                flagline = flagline + "  " + strupper(fl[i]) + ": " +
                    (st_local("m_is_" + fl[i]) == "true" ? "yes" : "no")
            }
        }
        if (st_local("m_is_countdown2030") == "true") {
            flagline = flagline + "  COUNTDOWN2030: yes"
        }
        if (st_local("m_is_unicef_custodian") == "true") {
            flagline = flagline + "  UNICEF-CUSTODIAN: yes"
        }
        if (flagline != "") printf("{txt}    Flags: {res}%s\n", flagline)
    }
    else {
        cust = st_local("m_custodian")
        if (cust != "") printf("{txt}    Custodian: {res}%s\n", cust)
        src = st_local("m_data_sources")
        if (src != "") printf("{txt}    Sources:   {res}%s\n", src)
    }

    // Long-form sections (always-shown set, roadmap decision 3), tiered
    _unicef_rdm_section("Why it matters",     st_local("det_rationale"),          fullmeta)
    _unicef_rdm_section("Concepts",           st_local("det_concepts"),           fullmeta)
    _unicef_rdm_section("Computation method", st_local("det_computation_method"), fullmeta)
    _unicef_rdm_section("Limitations",        st_local("det_limitations"),        fullmeta)

    if (full) {
        rel = st_local("m_related_indicators")
        if (rel != "") _unicef_rdm_related_line(rel, 4, code)
    }

    printf(`"{txt}    Tip: {stata "unicefdata describe, indicator(%s)":unicefdata describe, indicator(%s)} for the full RDM record\n"',
           code, code)
    // The RDM record itself, as in Python and R
    printf(`"{txt}    RDM record: {browse "https://rdmapi.unicef.org/api/indicators/%s":https://rdmapi.unicef.org/api/indicators/%s}\n"',
           code, code)
}

end


*******************************************************************************
* Version history
*******************************************************************************
* in v2.2.0:
* - FEATURE: Dataset-level char metadata (_dta[]) records version, timestamp,
*   user, syntax, indicator, dataflow, countries, and year range
* - FEATURE: Variable-level char metadata on value column (single-indicator)
*   and indicator column (multi-indicator) for self-documenting .dta files
* - FEATURE: nochar option suppresses char writes for minimal overhead
* - DOCS: Follows freduse (Drukker 2006) and wbopendata v18.1 char precedent
*
* in v2.0.4:
* - FEATURE: NUTRITION dataflow now defaults age to Y0T4 (0-4 years) instead of _T
*   because the AGE dimension in NUTRITION has no _T total value
* - FEATURE: Added wealth_quintile() as alias for wealth() option
* - WARNING: Message displayed when Y0T4 default is used for NUTRITION
* - ALIGNMENT: Same fix applied to R and Python implementations
*
* in v2.0.0:
* - FEATURE: Metadata-driven filtering using disaggregations_with_totals from YAML
* - FEATURE: New helper _unicef_get_disagg_totals retrieves dims with _T totals
* - FEATURE: Dimensions NOT in disaggregations_with_totals are not defaulted to _T
* - FEATURE: DISABILITY_STATUS special handling - filters to PD when no _T exists
* - ALIGNMENT: Now matches Python/R filtering for cross-platform consistency
*   (Python: sdmx_client.py, R: unicef_core.R both use disaggregations_with_totals)
* - FIX: SYNC-02 enrichment path extraction bug resolved
* - ENHANCEMENT: Improved metadata enrichment pipeline reliability
*
* in v1.12.4:
* - FIX: All variable names now lowercase (INDICATOR → indicator)
* - FIX: All variables now have descriptive labels (including country)
* - DOCS: Updated help file with Default Behavior section
* - NOTE: wide option conflicts with wide_indicators and wide_attributes (different reshape methods)
*
*  in v1.12.0:
* - NEW: Tier filtering for discovery commands (search, indicators)
* - FIXED: Filter ALL handling—map to empty string to fetch all dimension values (e.g., sex(ALL) returns _T, M, F)
*   - showtier2: Include Tier 1-2 (verified + officially defined with no data)
*   - showtier3: Include Tier 1-3 (adds legacy/undocumented indicators)
*   - showall: Include all tiers (1-3)
*   - showorphans: Include orphan indicators (not mapped to dataflows)
*   - showlegacy: Alias for showtier3
* - NEW: Return values for tier filtering metadata
*   - r(tier_mode): Numeric tier level (1, 2, 3, or 999 for all)
*   - r(tier_filter): Descriptive string (tier_1_only, tier_1_and_2, etc.)
*   - r(show_orphans): Boolean flag for orphan inclusion
* - ENHANCEMENT: Tier warnings displayed in discovery results
* - Default behavior: Show Tier 1 only (verified and downloadable indicators)
* - BUGFIX: Normalize ALL/T/_T in disaggregation filters to SDMX total (_T)
*
*  in v1.10.0:
* - NEW: fromfile() option for offline/CI testing (skip API, load from CSV)
* - NEW: tofile() option to save API response for test fixtures
* - Enables deterministic, fast CI testing without network dependency
*
*  in v1.9.3:
* - BUGFIX: nofilter option now correctly skips filter_option (fetches all disaggregations)
*
*  in v1.9.2:
* - BUGFIX: filter_option and nofilter_option now properly passed to get_sdmx
* - BUGFIX: countries() option now passed to get_sdmx for API-level filtering
* - BUGFIX: Multi-value filters (e.g., sex(M F)) now converted to SDMX OR syntax (M+F)
*
*  in v1.9.1:
* - Integrated intelligent SDMX query filter engine (__unicef_get_indicator_filters)
* - Three query modes: auto-detect, bypass, validation
* - Automatic dimension extraction from dataflow schemas
* - Enhanced get_sdmx.ado with query mode detection
* - Indicator-to-dataflow mapping (748 indicators across 69 dataflows)
*
*  in v1.8.0:
* - Added SUBNATIONAL option to enable access to subnational dataflows
* - Without subnational option, WASH_HOUSEHOLD_SUBNAT and other *_SUBNAT dataflows are blocked
*
*  in v1.5.2: 
* - Enhanced wide_indicators: now creates empty columns for all requested indicators
*   (prevents reshape failures when some indicators have zero observations)
* - Network robustness: curl with User-Agent header (better SSL/proxy/retry support)
* - Cross-platform consistency improvements
*
*  in v1.5.1: CI test improvements (offline YAML-based tests)
*
* v 1.3.1   17Dec2025   by Joao Pedro Azevedo
*   Feature parity improvements
*   - NEW: dataflow() filter in search: unicefdata, search(edu) dataflow(EDUCATION)
*         Filter search results by dataflow/category
*   - Improved search results display with tips
*
* v 1.3.0   09Dec2025   by Joao Pedro Azevedo
*   Cross-language parity improvements (aligned with Python unicef_api v0.3.0)
*   - NEW: Discovery subcommands:
*       unicefdata, flows              - List available dataflows
*       unicefdata, search(keyword)    - Search indicators by keyword
*       unicefdata, indicators(CME)    - List indicators in a dataflow
*       unicefdata, info(CME_MRY0T4)   - Get indicator details
*   - NEW: wide_indicators option for reshaping with indicators as columns
*   - NEW: addmeta(region income_group continent) option
*   - NEW: geo_type variable (country vs aggregate classification)
*   - Improved error messages with usage hints
*
* v 1.2.0   04Dec2025   by Joao Pedro Azevedo
*   YAML-based metadata loading (aligned with R/Python)
*   - Added stata/metadata YAML files for indicators, codelists, dataflows
*   - Auto-detect dataflow from YAML indicators.yaml
*   - Added validate option for codelist validation
*   - Uses yaml.ado for metadata parsing (with prefix fallback)
*
* v 1.1.0   04Dec2025   by Joao Pedro Azevedo
*   API alignment with R get_unicef() and Python unicef_api
*   - Renamed options: start_year, end_year, max_retries, page_size
*   - Added long/wide options for output format
*   - Added dropna option to drop missing values
*   - Added simplify option to keep essential columns only
*   - Backward compatible with legacy option syntax
*
* v 1.0.0   03Dec2025   by Joao Pedro Azevedo
*   Initial release
*   - Download UNICEF SDMX data via API
*   - Support for indicator and dataflow selection
*   - Country filtering
*   - Year range filtering
*   - Disaggregation filters (sex, age, wealth, residence, maternal education)
*   - Latest value and MRV options
*   - Auto-detect dataflow from indicator prefix
*******************************************************************************
