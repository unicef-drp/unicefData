* =============================================================================
* unicefdata_sync.ado - Sync UNICEF metadata from SDMX API to local YAML
* =============================================================================
*! v 2.11.0  12Dec2026               by Joao Pedro Azevedo (UNICEF)
*
* PATHS: which parser each step can use (decision D1, #225)
*
*   Step                       Target      default          forcestata  forcepython
*   -------------------------  ----------  ---------------  ----------  -----------
*   Dataflows list             dataflows   Stata            refused     Python
*   Dataflow index + schemas   dataflows   Python           refused     Python
*   Codelists                  codelists   Stata            Stata       Python
*   Countries, regions         countries,  Stata            Stata       Python
*                              regions
*   Indicator list             indicators  by size          refused     Python
*   Indicator metadata         indicators  Python           refused     Python
*   Enrichment (always on)     indicators  Python           refused     Python
*   Fallback sequences         indicators  Python           refused     Python
*   RDM, aggregates (download) rdm,        no parser        refused     refused
*                              aggregates
*
*   An option a step cannot honour stops the command with r(198) before
*   anything is fetched or written; it used to be ignored. forcestata is
*   refused for the whole indicators target (enrichment and fallback
*   sequences have no Stata path, and the indicator metadata is too large
*   for Stata's macros) and for the whole dataflows target (the index and
*   schemas have none either: the Stata parser stopped with r(920) and left
*   an index with no entries). Native Stata versions of these steps are
*   planned (internal/PLAN_metadata_download.md, stage D); until then the
*   refusals stand (D1, amended 8 Dec 2026).
*
*   One writer per file: for the dataflows list, codelists, countries,
*   regions and the indicator list, either parser yields the entries and
*   one writer builds the file, so both parsers give the same bytes (#225;
*   DET-26, DET-27, DET-35).
*
* PURPOSE:
*   Synchronizes metadata from the UNICEF SDMX Data Warehouse API.
*   Downloads dataflows, codelists, countries, regions, and indicator
*   definitions, saving them as YAML files with standardized watermarks.
*
* STRUCTURE:
*   1. Main Program - unicefdata_sync (syntax, dispatch)
*   2. Show History - _unicefdata_show_history
*   3. Sync Dataflows - _unicefdata_sync_dataflows
*   4. Sync Codelists - _unicefdata_sync_codelists
*   5. Sync Single Codelist - _unicefdata_sync_cl_single
*   6. Sync Indicators - _unicefdata_sync_indicators
*   7. Sync Dataflow Index - _unicefdata_sync_dataflow_index
*   8. Sync Dataflow Schema - _unicefdata_sync_df_schema
*   9. Sync Indicator Metadata - _unicefdata_sync_ind_meta
*  10. Update Sync History - _unicefdata_update_sync_history
*
* CHANGELOG:
* v2.11.0: the helpers this command alone calls are subprograms of this
*         file (#455): _unicefdata_sync_aggregates (and _uagg_sync_count)
*         and _unicefdata_sync_df_schema moved in verbatim. The separate
*         _unicefdata_sync_ind_meta.ado and _unicefdata_update_sync_history.ado
*         are gone: this file already defined both, and a call from inside
*         an ado-file runs its own subprogram, so those files never ran.
* v2.10.0: one quoting helper for every value written (#225, PLAN_v3.0.1
*         §6): _unicef_yaml_scalar quotes names, descriptions, versions and
*         stamps always and ids, codes, the agency and urls when plain YAML
*         would misread them (NO, 1, 007, true, 2024-01-01, ": "); its
*         reader, _unicef_yaml_unscalar, reads the Python parser's files.
*         The dataflows, codelists, countries and regions parsers and
*         writers moved to Mata, as the indicator list's did: text held in
*         macros crashed a step ("too few quotes") on a name with a double
*         quote before '. Files end lines with LF on every platform (CRLF on
*         Windows before). Output unchanged otherwise (DET-26, 27, 35, 37).
* v2.9.0: the indicator list: one writer for both parsers (#225). The Stata
*         parser, used when Python fails, wrote another layout ("- id:"
*         items with a name only, no description, urn or parent). Now either
*         parser yields entry lines and one writer builds the file, keyed by
*         code, under a _metadata: header (Python's file had a metadata:
*         header). A codelist with no indicators fails the step. The
*         texts hold quotes, $, \ and backticks, so the Stata parser and
*         the writer work in Mata.
* v2.8.0: the enrichment (tiers, disaggregations) runs in any folder, or
*         fails the step (#225, SYNC-02). It took its inputs from the output
*         folder only, so outside the installed one it printed a note, left
*         the file without tiers and the sync reported success. Its base is
*         now the file the step just wrote, which holds each indicator's
*         dataflows, so the dataflow map is not needed; the dimension values
*         come from the output folder, else the installed copy. suffix() now
*         reaches the step (sfx was never set there).
* v2.7.0: dataflows, countries and regions: one writer for both parsers, as
*         codelists in v2.6.0, so forcepython and the default give the same
*         file; forcepython used to write another layout, which the country-
*         name reader cannot read. A code with no English name is named by the
*         first Latin-script name, else the code, and no longer dropped. No
*         entries parsed is an error, not a file with a placeholder or an
*         invented count. forcestata is refused for dataflows, and the index
*         step no longer falls back to a Stata parser that wrote an empty
*         index (#225)
* v2.6.0: codelists honour forcepython: the Python parser reads each XML,
*         and one writer builds the file for both parsers (#225)
* v2.5.0: a failed Python parser on the indicator list is reported in the
*         summary, verbose or not, and in r(python_failed) (#225)
* v2.4.0: forcestata / forcepython on a step without that path is refused
*         with r(198), not ignored (D1, #225); see PATHS above
* v2.2.2: names and descriptions decode XML entities (&amp; &lt; &gt; &apos;)
* v2.2.1: dataflow name/description and codelist_name written as valid YAML
*         (single-quoted, ' doubled); unquoted names broke on ": " and "[DRAFT]"
* v2.0.0: Fixed enrichment path extraction bug (SYNC-02 test now passing)
* v1.5.0: Added staleness detection (warns if metadata >30 days old)
* v1.4.0: Added fallbacksequences option to auto-generate fallback sequences file
* v1.3.0: Indicator metadata enrichment (tier, disaggregations) enabled automatically
* v1.2.0: Added selective sync options (all, dataflows, codelists, countries, regions, indicators, history)
*
* License: MIT
* =============================================================================

/*
DESCRIPTION:
    Synchronizes metadata from the UNICEF SDMX Data Warehouse API.
    Downloads dataflows, codelists, countries, regions, and indicator
    definitions, saving them as YAML files with standardized watermarks.
    
FILE NAMING CONVENTION:
    All files use the _unicefdata_<name>.yaml naming convention:
    - _unicefdata_dataflows.yaml   - SDMX dataflow definitions
    - _unicefdata_codelists.yaml   - Valid dimension codes
    - _unicefdata_countries.yaml   - Country ISO3 codes
    - _unicefdata_regions.yaml     - Regional aggregate codes
    - _unicefdata_indicators_metadata.yaml - Indicator → dataflow mappings (comprehensive)
    - _unicefdata_sync_history.yaml - Sync timestamps and versions
    
WATERMARK FORMAT:
    All YAML files include a _metadata block with:
    - platform: stata
    - version: 2.0.0
    - synced_at: ISO 8601 timestamp
    - source: API URL
    - agency: UNICEF
    - content_type: dataflows|codelists|countries|regions|indicators
    - <counts>: item counts
    
SYNTAX:
    unicefdata_sync [, path(string) suffix(string) verbose force forcepython forcestata enrichdataflows]
    
OPTIONS:
    path(string)   - Directory for metadata files (default: auto-detect)
    suffix(string) - Suffix to append to filenames before .yaml extension
                     e.g., suffix("_stataonly") creates _unicefdata_dataflows_stataonly.yaml
    verbose        - Display detailed progress
    force          - Force sync even if cache is fresh
    forcepython    - Force use of Python parser for XML processing (requires Python 3.6+)
    forcestata     - Force use of pure Stata parser (no Python required)
    enrichdataflows - (Enabled automatically for indicators) Adds complete enrichment:
                     Phase 1: dataflows, Phase 2: tier/tier_reason, Phase 3: disaggregations
                     (requires Python 3.6+, takes ~1-2 min)
    
EXAMPLES:
    . unicefdata_sync
    . unicefdata_sync, verbose
    . unicefdata_sync, path("./metadata") verbose
    . unicefdata_sync, suffix("_stataonly") verbose
    . unicefdata_sync, verbose forcepython     // Force Python parser
    . unicefdata_sync, verbose forcestata      // Force pure Stata parser
    . unicefdata_sync, verbose forcestata suffix("_stataonly")  // Stata parser with suffix
    
REQUIRES:
    Stata 14.0+
    yaml.ado v1.3.0+ (for yaml write)
    
SEE ALSO:
    help unicefdata
    help yaml
*/

* =============================================================================
* #### 1. Main Program ####
* =============================================================================

program define unicefdata_sync, rclass
    version 14.0
    
    syntax [, PATH(string) SUFFIX(string) VERBOSE FORCE FORCEPYTHON FORCESTATA ///
              ALL DATAFLOWS CODELISTS COUNTRIES REGIONS INDICATORS HISTORY RDM ///
              AGGREGATES FROM(string) ENRICHDATAFLOWS FALLBACKSEQUENCES]
    
    * Validate parser options
    if ("`forcepython'" != "" & "`forcestata'" != "") {
        di as err "Cannot specify both forcepython and forcestata options"
        error 198
    }

    * The rdm and aggregates targets download shipped stores and parse no
    * XML, so a parser option cannot apply to them (D1, #225).
    if (("`rdm'" != "" | "`aggregates'" != "") & "`forcepython'`forcestata'" != "") {
        local _tgt = cond("`rdm'" != "", "rdm", "aggregates")
        di as err "`forcepython'`forcestata' does not apply to the `_tgt' target, which downloads a shipped store and parses no XML"
        di as err "  Leave out `forcepython'`forcestata'."
        error 198
    }

    * from() is an aggregates-only option. Check it before the history and
    * rdm branches, which exit early: otherwise `rdm from(<checkout>)' would
    * silently ignore the source and refresh from the default remote.
    if (`"`from'"' != "" & "`aggregates'" == "") {
        di as error "from() applies only to the aggregates target"
        error 198
    }

    * Handle HISTORY option - display sync history and exit
    if ("`history'" != "") {
        _unicefdata_show_history, path("`path'") suffix("`suffix'")
        exit 0
    }

    * Handle RDM option - re-fetch the shipped RDM reference stores and exit.
    * The SDMX regeneration below cannot CREATE rdm_* keys (only the Python
    * RDM sync stamps them); _unicef_rdm_preserve merely keeps whatever the
    * previous copy carried, which is nothing on a pre-RDM tree. The honest
    * refresh is to pull the shipped stores again - setup's rdmfiles path.
    * Runs before the 30-day staleness gate on purpose: that gate governs
    * SDMX regeneration, not fetching reference stores.
    if ("`rdm'" != "") {
        * path()/suffix() steer every OTHER target's writes; setup's rdmonly
        * path always writes to the installed PLUS/_/ tree, so accepting them
        * here would silently escape a caller's sandbox. Refuse instead.
        if ("`path'" != "" | "`suffix'" != "") {
            di as error "the rdm target always writes to the installed PLUS/_/ tree - path() and suffix() are not supported with it"
            error 198
        }
        _unicefdata_setup, rdmonly replace `verbose'
        * Failures must be visible. The rdmfiles group is deliberately
        * non-fatal inside a full setup (an absent store degrades one
        * feature), but fetching that group is this target's ENTIRE job:
        * zero installed is a failed command, not a degraded one.
        local _rdm_in  = r(rdm_installed)
        local _rdm_bad = r(rdm_failed)
        return add
        if (`_rdm_in' == 0 & `_rdm_bad' > 0) {
            di as error "sync(rdm): none of the `_rdm_bad' RDM stores could be fetched - check the connection, or point at a checkout: _unicefdata_setup, rdmonly replace from(<path-to>/stata/src)"
            error 601
        }
        exit 0
    }

    * Handle AGGREGATES option - re-fetch the shipped country-aggregates store
    * and exit. Same contract as rdm: the store is built by the Python sync
    * from the Country-and-Region-Metadata ETL; Stata pulls the shipped copy,
    * validates it, and replaces the installed one. Writes to PLUS/_/ only.
    if ("`aggregates'" != "") {
        if ("`path'" != "" | "`suffix'" != "") {
            di as error "the aggregates target always writes to the installed PLUS/_/ tree - path() and suffix() are not supported with it"
            error 198
        }
        _unicefdata_sync_aggregates, from(`"`from'"') `verbose'
        return add
        exit 0
    }

    *---------------------------------------------------------------------------
    * Staleness Detection: Check when metadata was last synced
    *---------------------------------------------------------------------------
    
    * Build path to sync history file
    local history_path "`path'"
    if ("`history_path'" == "") {
        * Use same detection strategy as main path detection
        * Try to find _unicef_list_dataflows.ado
        capture findfile _unicef_list_dataflows.ado
        if (_rc == 0) {
            local ado_path "`r(fn)'"
            local ado_dir = subinstr("`ado_path'", "\", "/", .)
            local ado_dir = subinstr("`ado_dir'", "_unicef_list_dataflows.ado", "", .)
            local history_path "`ado_dir'"
        }
        else {
            * Fallback: try to find YAML files directly
            capture findfile _unicefdata_sync_history.yaml
            if (_rc == 0) {
                local yaml_path "`r(fn)'"
                local history_path = subinstr("`yaml_path'", "\", "/", .)
                local history_path = subinstr("`history_path'", "_unicefdata_sync_history.yaml", "", .)
            }
            else {
                local history_path "`c(sysdir_plus)'_/"
            }
        }
    }
    
    * Normalize separators and ensure path ends with separator
    local history_path = subinstr("`history_path'", "\", "/", .)
    if (substr("`history_path'", -1, 1) != "/" & substr("`history_path'", -1, 1) != "\") {
        local history_path "`history_path'/"
    }
    
    local sfx "`suffix'"
    local history_file "`history_path'_unicefdata_sync_history`sfx'.yaml"
    
    * Check staleness if force option not specified
    if ("`force'" == "" & fileexists("`history_file'")) {
        capture {
            * Try to parse last sync date from history file
            tempname fh
            file open `fh' using "`history_file'", read text
            file read `fh' line
            
            local found_date 0
            while (r(eof) == 0 & `found_date' == 0) {
                * Look for "vintage_date: 'YYYY-MM-DD'"
                if (regexm("`line'", "vintage_date: '([0-9]{4}-[0-9]{2}-[0-9]{2})'")) {
                    local last_date = regexs(1)
                    local found_date 1
                }
                file read `fh' line
            }
            file close `fh'
            
            * Calculate days since last sync
            if (`found_date') {
                local last_date_num = date("`last_date'", "YMD")
                local today_num = date("`c(current_date)'", "DMY")
                local days_since = `today_num' - `last_date_num'
                
                * Warn if stale (>30 days)
                if (`days_since' > 30) {
                    noi di as text ""
                    noi di as err "{hline 80}"
                    noi di as err "⚠ WARNING: Metadata is `days_since' days old (last sync: `last_date')"
                    noi di as err "  Recommended action:"
                    noi di as err "    1. Run {stata unicefdata_refresh_all, verbose} for full refresh"
                    noi di as err "    2. Or use {stata unicefdata_sync, force verbose} to refresh selectively"
                    noi di as err "{hline 80}"
                    noi di as text ""
                }
                else if ("`verbose'" != "") {
                    noi di as text "Metadata age: `days_since' days (last sync: `last_date')"
                }
            }
        }
        * Silently ignore errors in staleness detection
    }
    
    *---------------------------------------------------------------------------
    * Determine what to sync
    *---------------------------------------------------------------------------
    
    * Determine what to sync
    * If no specific type is selected, or ALL is specified, sync everything
    local any_specific = ("`dataflows'" != "" | "`codelists'" != "" | "`countries'" != "" | "`regions'" != "" | "`indicators'" != "")
    if (`any_specific' == 0 | "`all'" != "") {
        local do_dataflows 1
        local do_codelists 1
        local do_countries 1
        local do_regions 1
        local do_indicators 1
    }
    else {
        local do_dataflows = ("`dataflows'" != "")
        local do_codelists = ("`codelists'" != "")
        local do_countries = ("`countries'" != "")
        local do_regions = ("`regions'" != "")
        local do_indicators = ("`indicators'" != "")
    }

    * Each step declares its paths (D1, #225; the PATHS table at the top).
    * An option a step cannot honour is refused here, before anything is
    * fetched or written. It used to be ignored, step by step.
    if ("`forcestata'" != "" & `do_indicators') {
        di as err "forcestata does not apply to the indicators target: its metadata,"
        di as err "  enrichment and fallback sequences have no Stata path"
        di as err "  Leave out forcestata, or name the targets without indicators:"
        di as err "  {cmd:unicefdata_sync, codelists countries regions forcestata}"
        error 198
    }
    if ("`forcestata'" != "" & `do_dataflows') {
        di as err "forcestata does not apply to the dataflows target: its index and"
        di as err "  schemas have no Stata path (the structures exceed Stata's macro limits)"
        di as err "  Leave out forcestata, or name the targets without dataflows:"
        di as err "  {cmd:unicefdata_sync, codelists countries regions forcestata}"
        error 198
    }

    * Indicator metadata is ONLY useful with complete enrichment, so it is
    * always on when the indicators are synced
    if (`do_indicators' & "`enrichdataflows'" == "") {
        local enrichdataflows "enrichdataflows"
        di as text "  Note: Indicator metadata enrichment enabled (always on)"
    }

    * Set parser option for helper functions
    local parser_opt ""
    if ("`forcepython'" != "") {
        local parser_opt "forcepython"
    }
    else if ("`forcestata'" != "") {
        local parser_opt "forcestata"
    }
    
    *---------------------------------------------------------------------------
    * Configuration
    *---------------------------------------------------------------------------
    
    local base_url "https://sdmx.data.unicef.org/ws/public/sdmxapi/rest"
    local agency "UNICEF"
    local metadata_version "2.0.0"
    
    * File names (matching Python/R convention)
    * Apply suffix if specified (e.g., suffix("_stataonly") creates _unicefdata_dataflows_stataonly.yaml)
    local sfx "`suffix'"
    local FILE_DATAFLOWS "_unicefdata_dataflows`sfx'.yaml"
    local FILE_INDICATORS "_unicefdata_indicators`sfx'.yaml"
    local FILE_CODELISTS "_unicefdata_codelists`sfx'.yaml"
    local FILE_COUNTRIES "_unicefdata_countries`sfx'.yaml"
    local FILE_REGIONS "_unicefdata_regions`sfx'.yaml"
    local FILE_SYNC_HISTORY "_unicefdata_sync_history`sfx'.yaml"
    local FILE_IND_META "_unicefdata_indicators_metadata`sfx'.yaml"
    local FILE_DF_INDEX "_dataflow_index`sfx'.yaml"
    local FILE_FALLBACK "_dataflow_fallback_sequences`sfx'.yaml"
    
    * Get current timestamp
    _unicef_utc_now
    local synced_at "`r(stamp)'"
    local vintage_date : di %tdCCYY-NN-DD date("`c(current_date)'", "DMY")
    local vintage_date = trim("`vintage_date'")
    
    *---------------------------------------------------------------------------
    * Locate/create metadata directory (src/_/ alongside helper ado files)
    * Uses sysdir system to find YAML files in appropriate Stata directory
    *---------------------------------------------------------------------------
    
    if ("`path'" == "") {
        local found_path ""
        
        * Strategy 1: Try to find _unicef_list_dataflows.ado to locate src/_/ folder
        capture findfile _unicef_list_dataflows.ado
        if (_rc == 0) {
            local ado_path "`r(fn)'"
            local ado_dir = subinstr("`ado_path'", "\", "/", .)
            local ado_dir = subinstr("`ado_dir'", "_unicef_list_dataflows.ado", "", .)
            local found_path "`ado_dir'"
            if ("`verbose'" != "") {
                di as text "  (Found via _unicef_list_dataflows.ado: `found_path')"
            }
        }
        
        * Strategy 2: If not found, try to find main unicefdata.ado and locate src/_/
        if ("`found_path'" == "") {
            capture findfile unicefdata.ado
            if (_rc == 0) {
                local ado_path "`r(fn)'"
                local ado_dir = subinstr("`ado_path'", "\", "/", .)
                local ado_dir = subinstr("`ado_dir'", "u/unicefdata.ado", "", .)
                local found_path "`ado_dir'_/"
                if ("`verbose'" != "") {
                    di as text "  (Found via unicefdata.ado: `found_path')"
                }
            }
        }
        
        * Strategy 3: Search for actual YAML metadata files using findfile across sysdir paths
        if ("`found_path'" == "") {
            * Try to find _unicefdata_indicators_metadata.yaml (comprehensive indicator file)
            capture findfile _unicefdata_indicators_metadata.yaml
            if (_rc == 0) {
                local yaml_path "`r(fn)'"
                local found_path = subinstr("`yaml_path'", "\", "/", .)
                local found_path = subinstr("`found_path'", "_unicefdata_indicators_metadata.yaml", "", .)
                if ("`verbose'" != "") {
                    di as text "  (Found via _unicefdata_indicators_metadata.yaml: `found_path')"
                }
            }
        }
        
        * Strategy 4: Check each sysdir location systematically (PLUS, SITE, BASE)
        if ("`found_path'" == "") {
            local sysdirs "`c(sysdir_plus)' `c(sysdir_site)' `c(sysdir_base)'"
            
            foreach sysdir_loc in `sysdirs' {
                * Normalize path separators
                local sysdir_check = subinstr("`sysdir_loc'", "\", "/", .)
                
                * Try _/ subdirectory first
                capture confirm file "`sysdir_check'_/_unicefdata_indicators_metadata.yaml"
                if (_rc == 0) {
                    local found_path "`sysdir_check'_/"
                    if ("`verbose'" != "") {
                        di as text "  (Found in sysdir _/ subdirectory: `found_path')"
                    }
                    continue, break
                }
                
                * Try root sysdir next
                capture confirm file "`sysdir_check'_unicefdata_indicators_metadata.yaml"
                if (_rc == 0) {
                    local found_path "`sysdir_check'"
                    if ("`verbose'" != "") {
                        di as text "  (Found in sysdir root: `found_path')"
                    }
                    continue, break
                }
            }
        }
        
        * Strategy 5: Final fallback to PLUS/_/ if nothing found
        if ("`found_path'" == "") {
            local found_path "`c(sysdir_plus)'_/"
            if ("`verbose'" != "") {
                di as text "  (Using default PLUS/_/ fallback: `found_path')"
            }
        }
        
        local path "`found_path'"
    }
    
    * Normalize path separators (convert backslashes to forward slashes for consistency)
    local path = subinstr("`path'", "\", "/", .)
    
    * Ensure path ends with separator
    if (substr("`path'", -1, 1) != "/" & substr("`path'", -1, 1) != "\") {
        local path "`path'/"
    }
    
    * Validate that path exists and is accessible
    capture confirm file "`path'/."
    if (_rc != 0) {
        * Path doesn't exist; create it
        local cmd = `"mkdir "`path'""'
        capture !`cmd'
        if (_rc != 0 & "`verbose'" != "") {
            di as warn "  ⚠ Cannot create directory at `path', will attempt to use anyway"
        }
    }
    
    * Use the path directly for output (no subdirectories)
    local current_dir "`path'"
    
    *---------------------------------------------------------------------------
    * Display header
    *---------------------------------------------------------------------------
    
    if ("`verbose'" != "") {
        di as text _dup(80) "="
        di as text "UNICEF Metadata Sync"
        di as text _dup(80) "="
        di as text "Output location: " as result "`current_dir'"
        di as text "Timestamp: " as result "`synced_at'"
        di as text _dup(80) "-"
    }
    
    *---------------------------------------------------------------------------
    * Initialize results
    *---------------------------------------------------------------------------
    
    local n_dataflows = 0
    local n_codelists = 0
    local n_countries = 0
    local n_regions = 0
    local n_indicators = 0
    local errors ""
    local first_rc = 0
    local python_failed ""
    local files_created ""
    
    *---------------------------------------------------------------------------
    * 1. Sync Dataflows
    *---------------------------------------------------------------------------
    
    if (`do_dataflows') {
    
    if ("`verbose'" != "") {
        di as text "  📁 Fetching dataflows..."
        if ("`parser_opt'" != "") {
            di as text "     (using `parser_opt' parser)"
        }
    }
    
    local sync_step_reason ""
    capture {
        _unicefdata_sync_dataflows, ///
            url("`base_url'/dataflow/`agency'?references=none&detail=full") ///
            outfile("`current_dir'`FILE_DATAFLOWS'") ///
            version("`metadata_version'") ///
            agency("`agency'") ///
            `parser_opt'
        local n_dataflows = r(count)
        local files_created "`files_created' `FILE_DATAFLOWS'"
    }
    
    if (_rc != 0) {
        local step_rc = _rc
        if (`first_rc' == 0) local first_rc = `step_rc'
        if (`"`macval(errors)'"' != "") local errors `"`macval(errors)'; "'
        local errors `"`macval(errors)'Dataflows (r(`step_rc'))"'
        if (`"`macval(sync_step_reason)'"' != "") {
            local errors `"`macval(errors)': `macval(sync_step_reason)'"'
        }
        if ("`verbose'" != "") {
            di as err "     ✗ Dataflows error: " `step_rc'
        }
    }
    else if ("`verbose'" != "") {
        di as text "     ✓ `FILE_DATAFLOWS' - " as result "`n_dataflows'" as text " dataflows"
    }
    
    } // end do_dataflows
    
    *---------------------------------------------------------------------------
    * 2. Sync Codelists (excluding CL_COUNTRY and CL_WORLD_REGIONS)
    *---------------------------------------------------------------------------
    
    if (`do_codelists') {
    
    if ("`verbose'" != "") {
        di as text "  📁 Fetching codelists..."
        if ("`parser_opt'" != "") {
            di as text "     (using `parser_opt' parser)"
        }
    }
    
    local sync_step_reason ""
    capture {
        _unicefdata_sync_codelists, ///
            baseurl("`base_url'") ///
            outfile("`current_dir'`FILE_CODELISTS'") ///
            version("`metadata_version'") ///
            agency("`agency'") ///
            `parser_opt'
        local n_codelists = r(count)
        local files_created "`files_created' `FILE_CODELISTS'"
    }
    
    if (_rc != 0) {
        local step_rc = _rc
        if (`first_rc' == 0) local first_rc = `step_rc'
        if (`"`macval(errors)'"' != "") local errors `"`macval(errors)'; "'
        local errors `"`macval(errors)'Codelists (r(`step_rc'))"'
        if (`"`macval(sync_step_reason)'"' != "") {
            local errors `"`macval(errors)': `macval(sync_step_reason)'"'
        }
        if ("`verbose'" != "") {
            di as err "     ✗ Codelists error: " `step_rc'
        }
    }
    else if ("`verbose'" != "") {
        di as text "     ✓ `FILE_CODELISTS' - " as result "`n_codelists'" as text " codelists"
    }
    
    } // end do_codelists
    
    *---------------------------------------------------------------------------
    * 3. Sync Countries (CL_COUNTRY)
    *---------------------------------------------------------------------------
    
    if (`do_countries') {
    
    if ("`verbose'" != "") {
        di as text "  📁 Fetching country codes..."
    }
    
    local sync_step_reason ""
    capture noisily {
        _unicefdata_sync_cl_single, ///
            url("`base_url'/codelist/`agency'/CL_COUNTRY/latest") ///
            outfile("`current_dir'`FILE_COUNTRIES'") ///
            contenttype("countries") ///
            version("`metadata_version'") ///
            agency("`agency'") ///
            codelistid("CL_COUNTRY") ///
            `parser_opt'
        local n_countries = r(count)
        local files_created "`files_created' `FILE_COUNTRIES'"
    }
    
    if (_rc != 0) {
        local step_rc = _rc
        if (`first_rc' == 0) local first_rc = `step_rc'
        if (`"`macval(errors)'"' != "") local errors `"`macval(errors)'; "'
        local errors `"`macval(errors)'Countries (r(`step_rc'))"'
        if (`"`macval(sync_step_reason)'"' != "") {
            local errors `"`macval(errors)': `macval(sync_step_reason)'"'
        }
        if ("`verbose'" != "") {
            di as err "     ✗ Countries error: " `step_rc'
        }
    }
    else if ("`verbose'" != "") {
        di as text "     ✓ `FILE_COUNTRIES' - " as result "`n_countries'" as text " country codes"
    }
    
    } // end do_countries
    
    *---------------------------------------------------------------------------
    * 4. Sync Regions (CL_WORLD_REGIONS)
    *---------------------------------------------------------------------------
    
    if (`do_regions') {
    
    if ("`verbose'" != "") {
        di as text "  📁 Fetching regional codes..."
    }
    
    local sync_step_reason ""
    capture noisily {
        _unicefdata_sync_cl_single, ///
            url("`base_url'/codelist/`agency'/CL_WORLD_REGIONS/latest") ///
            outfile("`current_dir'`FILE_REGIONS'") ///
            contenttype("regions") ///
            version("`metadata_version'") ///
            agency("`agency'") ///
            codelistid("CL_WORLD_REGIONS") ///
            `parser_opt'
        local n_regions = r(count)
        local files_created "`files_created' `FILE_REGIONS'"
    }
    
    if (_rc != 0) {
        local step_rc = _rc
        if (`first_rc' == 0) local first_rc = `step_rc'
        if (`"`macval(errors)'"' != "") local errors `"`macval(errors)'; "'
        local errors `"`macval(errors)'Regions (r(`step_rc'))"'
        if (`"`macval(sync_step_reason)'"' != "") {
            local errors `"`macval(errors)': `macval(sync_step_reason)'"'
        }
        if ("`verbose'" != "") {
            di as err "     ✗ Regions error: " `step_rc'
        }
    }
    else if ("`verbose'" != "") {
        di as text "     ✓ `FILE_REGIONS' - " as result "`n_regions'" as text " regional codes"
    }
    
    } // end do_regions
    
    *---------------------------------------------------------------------------
    * 5. Sync Indicators (from SDMX API - CL_UNICEF_INDICATOR codelist)
    *---------------------------------------------------------------------------
    
    if (`do_indicators') {

    if ("`verbose'" != "") {
        di as text "  📁 Syncing indicator catalog from API..."
    }

    * Snapshot the existing enriched indicators YAML BEFORE regeneration so
    * the RDM enrichment keys can be re-merged afterwards (incident fix:
    * the regenerated file used to clobber the RDM-enriched schema)
    local rdm_prev ""
    capture confirm file "`current_dir'`FILE_INDICATORS'"
    if (_rc == 0) {
        tempfile rdm_prev_f
        capture copy "`current_dir'`FILE_INDICATORS'" "`rdm_prev_f'", replace
        if (_rc == 0) local rdm_prev "`rdm_prev_f'"
    }

    local sync_step_reason ""
    local ind_python_rc = 0
    capture noisily {
        _unicefdata_sync_indicators, ///
            outfile("`current_dir'`FILE_INDICATORS'") ///
            version("`metadata_version'") ///
            agency("`agency'") ///
            `parser_opt'
        local n_indicators = r(count)
        local ind_python_rc = r(python_rc)
        local files_created "`files_created' `FILE_INDICATORS'"
    }

    if (_rc != 0) {
        local step_rc = _rc
        if (`first_rc' == 0) local first_rc = `step_rc'
        if (`"`macval(errors)'"' != "") local errors `"`macval(errors)'; "'
        local errors `"`macval(errors)'Indicators (r(`step_rc'))"'
        if (`"`macval(sync_step_reason)'"' != "") {
            local errors `"`macval(errors)': `macval(sync_step_reason)'"'
        }
        if ("`verbose'" != "") {
            di as err "     ✗ Indicators error: " `step_rc'
        }
    }
    else {
        if ("`verbose'" != "") {
            di as text "     ✓ `FILE_INDICATORS' - " as result "`n_indicators'" as text " indicators"
        }
        * The size switch sent the list to Python, which failed; the Stata
        * parser wrote it. Not an error, but not to be passed over (#225).
        if (`ind_python_rc' != 0 & `ind_python_rc' < .) {
            local python_failed "`python_failed' Indicators(r(`ind_python_rc'))"
        }

        * Re-merge the RDM enrichment into the regenerated file (map-schema
        * output; see _unicef_rdm_preserve.ado - factored standalone so QA
        * can exercise the merge offline against fixtures)
        if ("`rdm_prev'" != "") {
            tempfile rdm_merged
            capture noisily _unicef_rdm_preserve, ///
                oldfile("`rdm_prev'") ///
                newfile("`current_dir'`FILE_INDICATORS'") ///
                outfile("`rdm_merged'") `verbose'
            if (_rc == 0) {
                local _n_pres = r(preserved)
                capture copy "`rdm_merged'" "`current_dir'`FILE_INDICATORS'", replace
                if (_rc == 0 & `_n_pres' > 0) {
                    di as text "{p 5 7 2}Note: RDM enrichment preserved for " as result `_n_pres' as text " indicator blocks across the regeneration.{p_end}"
                }
            }
            else {
                di as err "     ⚠ RDM enrichment merge failed (rc=" _rc ") - regenerated file kept as-is"
            }
        }
        di as text "{p 5 7 2}Note: RDM enrichment fields are refreshed by the Python metadata sync; run {cmd:python -m unicefdata.run_sync} to restore them (see {helpb unicefdata}, RDM Reference Metadata).{p_end}"
    }

    } // end do_indicators
    
    *---------------------------------------------------------------------------
    * 6. Extended Sync: Dataflow Index and Schemas (dataflows/ folder)
    *    Only run when syncing dataflows or all
    *---------------------------------------------------------------------------
    
    if (`do_dataflows') {
    
    if ("`verbose'" != "") {
        di as text "  📁 Syncing dataflow schemas (extended)..."
    }
    
    local n_schemas = 0
    local sync_step_reason ""
    capture noisily {
        _unicefdata_sync_dataflow_index, ///
            outdir("`current_dir'") ///
            agency("`agency'") ///
            suffix("`sfx'") ///
            `parser_opt'
        local n_schemas = r(count)
        local files_created "`files_created' `FILE_DF_INDEX'"
    }
    
    if (_rc != 0) {
        local step_rc = _rc
        if (`first_rc' == 0) local first_rc = `step_rc'
        if (`"`macval(errors)'"' != "") local errors `"`macval(errors)'; "'
        local errors `"`macval(errors)'DataflowIndex (r(`step_rc'))"'
        if (`"`macval(sync_step_reason)'"' != "") {
            local errors `"`macval(errors)': `macval(sync_step_reason)'"'
        }
        if ("`verbose'" != "") {
            di as err "     ✗ Dataflow index error: " `step_rc'
        }
    }
    else if ("`verbose'" != "") {
        di as text "     ✓ `FILE_DF_INDEX' + " as result "`n_schemas'" as text " schema files"
    }
    
    } // end do_dataflows extended
    
    *---------------------------------------------------------------------------
    * 7. Extended Sync: Full indicator catalog from API
    *    Only run when syncing indicators or all
    *---------------------------------------------------------------------------
    
    if (`do_indicators') {
    
    if ("`verbose'" != "") {
        di as text "  📁 Syncing full indicator catalog..."
    }
    
    * Build fallback sequences option if specified
    local fallback_opt ""
    if ("`fallbacksequences'" != "") {
        local fallback_opt `"fallbacksequencesout("`current_dir'`FILE_FALLBACK'")"'
    }
    
    local n_full_indicators = 0
    local ind_cached = 0
    local sync_step_reason ""
    capture noisily {
        _unicefdata_sync_ind_meta, ///
            outfile("`current_dir'`FILE_IND_META'") ///
            agency("`agency'") suffix("`sfx'") ///
            `force' `parser_opt' `enrichdataflows' `fallback_opt'
        local n_full_indicators = r(count)
        local ind_cached = r(cached)
        local files_created "`files_created' `FILE_IND_META'"
        if ("`fallbacksequences'" != "") {
            local files_created "`files_created' `FILE_FALLBACK'"
        }
    }
    
    if (_rc != 0) {
        local step_rc = _rc
        if (`first_rc' == 0) local first_rc = `step_rc'
        if (`"`macval(errors)'"' != "") local errors `"`macval(errors)'; "'
        local errors `"`macval(errors)'IndicatorCatalog (r(`step_rc'))"'
        if (`"`macval(sync_step_reason)'"' != "") {
            local errors `"`macval(errors)': `macval(sync_step_reason)'"'
        }
        if ("`verbose'" != "") {
            di as err "     ✗ Indicator catalog error: " `step_rc'
        }
    }
    else if ("`verbose'" != "") {
        if (`ind_cached' == 1) {
            di as text "     ✓ `FILE_IND_META' - " as result "`n_full_indicators'" as text " indicators (cached)"
        }
        else {
            di as text "     ✓ `FILE_IND_META' - " as result "`n_full_indicators'" as text " indicators"
        }
    }
    
    } // end do_indicators extended
    
    *---------------------------------------------------------------------------
    * 8. Create vintage snapshot
    *---------------------------------------------------------------------------
    
    local vintage_dir "`path'vintages/`vintage_date'/"
    capture mkdir "`vintage_dir'"
    
    * Copy files to vintage (if directory didn't exist)
    foreach f in `FILE_DATAFLOWS' `FILE_INDICATORS' `FILE_CODELISTS' `FILE_COUNTRIES' `FILE_REGIONS' {
        capture copy "`current_dir'`f'" "`vintage_dir'`f'", replace
    }
    
    * Create summary.yaml (only if vintage dir exists)
    capture confirm file "`vintage_dir'"
    if (_rc == 0) {
        tempname fh
        capture file open `fh' using "`vintage_dir'summary.yaml", write text replace
        if (_rc == 0) {
            file write `fh' "vintage_date: '`vintage_date''" _n
            file write `fh' "synced_at: '`synced_at''" _n
            file write `fh' "dataflows: `n_dataflows'" _n
            file write `fh' "indicators: `n_indicators'" _n
            file write `fh' "codelists: `n_codelists'" _n
            file write `fh' "countries: `n_countries'" _n
            file write `fh' "regions: `n_regions'" _n
            file write `fh' "dataflow_schemas: `n_schemas'" _n
            file write `fh' "full_indicator_catalog: `n_full_indicators'" _n
            file close `fh'
        }
    }
    
    *---------------------------------------------------------------------------
    * 9. Update sync history
    *---------------------------------------------------------------------------
    
    * Only a sync with no failed step is recorded (dev #223): the history's
    * vintage_date drives the 30-day staleness warning, which a failed sync
    * must not reset.
    if (`first_rc' == 0) {
        capture noisily _unicefdata_update_sync_history, ///
            filepath("`path'`FILE_SYNC_HISTORY'") ///
            vintagedate("`vintage_date'") ///
            syncedat("`synced_at'") ///
            dataflows(`n_dataflows') ///
            indicators(`n_indicators') ///
            codelists(`n_codelists') ///
            countries(`n_countries') ///
            regions(`n_regions')
        local files_created "`files_created' `FILE_SYNC_HISTORY'"
    }
    
    *---------------------------------------------------------------------------
    * Display summary
    *---------------------------------------------------------------------------
    
    if ("`verbose'" != "") {
        di as text _dup(80) "-"
        di as text "Summary:"
        di as text "  Total files created: " as result `: word count `files_created''
        di as text "  - Dataflows:   " as result "`n_dataflows'"
        di as text "  - Indicators:  " as result "`n_indicators'"
        di as text "  - Codelists:   " as result "`n_codelists'"
        di as text "  - Countries:   " as result "`n_countries'"
        di as text "  - Regions:     " as result "`n_regions'"
        di as text "  - Schemas:     " as result "`n_schemas'" as text " (extended)"
        di as text "  - Full catalog:" as result "`n_full_indicators'" as text " (extended)"
        di as text "  Vintage: " as result "`vintage_date'"
        di as text _dup(80) "="
    }
    else if (`first_rc' == 0) {
        di as text "[OK] Sync complete: " ///
            as result "`n_dataflows'" as text " dataflows, " ///
            as result "`n_indicators'" as text " indicators, " ///
            as result "`n_codelists'" as text " codelists, " ///
            as result "`n_countries'" as text " countries, " ///
            as result "`n_regions'" as text " regions"
    }

    * A Python parser that failed, so that Stata's wrote the file, is shown
    * verbose or not (#225)
    if ("`python_failed'" != "") {
        di as err "Note: the Python parser failed for:`python_failed'; the Stata parser wrote those files"
    }

    * A failed step is an error, verbose or not (dev #223). It used to be
    * listed only under -verbose-, after "[OK] Sync complete" otherwise.
    if (`first_rc' != 0) {
        di as err `"Sync finished with errors: `macval(errors)'"'
    }

    *---------------------------------------------------------------------------
    * Invalidate discovery cache (frame may hold stale metadata)
    *---------------------------------------------------------------------------

    if (c(stata_version) >= 16) {
        capture frame drop _unicef_indicators
    }

    *---------------------------------------------------------------------------
    * Return values
    *---------------------------------------------------------------------------

    return scalar dataflows = `n_dataflows'
    return scalar indicators = `n_indicators'
    return scalar codelists = `n_codelists'
    return scalar countries = `n_countries'
    return scalar regions = `n_regions'
    return local vintage_date "`vintage_date'"
    return local synced_at "`synced_at'"
    return local path "`path'"
    return local python_failed = trim("`python_failed'")

    * Exit with the first failed step's return code (dev #223)
    if (`first_rc' != 0) exit `first_rc'

end


* =============================================================================
* #### 2. Show History ####
* =============================================================================

program define _unicefdata_show_history
    syntax [, PATH(string) SUFFIX(string)]
    
    * Determine path
    if ("`path'" == "") {
        capture findfile _unicef_list_dataflows.ado
        if (_rc == 0) {
            local ado_path "`r(fn)'"
            local ado_dir = subinstr("`ado_path'", "\", "/", .)
            local ado_dir = subinstr("`ado_dir'", "_unicef_list_dataflows.ado", "", .)
            local path "`ado_dir'"
        }
        else {
            local path "`c(sysdir_plus)'_/"
        }
    }
    
    * Ensure path ends with separator
    if (substr("`path'", -1, 1) != "/" & substr("`path'", -1, 1) != "\") {
        local path "`path'/"
    }
    
    * Build history filename
    local sfx "`suffix'"
    local histfile "`path'_unicefdata_sync_history`sfx'.yaml"
    
    * Check if history file exists
    capture confirm file "`histfile'"
    if (_rc != 0) {
        di as text "No sync history found."
        di as text "Run {stata unicefdata_sync} to sync metadata."
        exit 0
    }
    
    * Display history file
    di as text _dup(80) "="
    di as text "UNICEF Metadata Sync History"
    di as text _dup(80) "="
    di as text "History file: " as result "`histfile'"
    di as text _dup(80) "-"
    
    * Read and display the file
    tempname fh
    file open `fh' using "`histfile'", read text
    file read `fh' line
    while r(eof) == 0 {
        di as text "`line'"
        file read `fh' line
    }
    file close `fh'
    
    di as text _dup(80) "="
    
end


* =============================================================================
* #### 3. Sync Dataflows ####
* =============================================================================
* The Stata parser and the writer are in Mata (end of this file); forcepython
* reads the list with the Python-based unicefdata_xmltoyaml instead.

program define _unicefdata_sync_dataflows, rclass
    syntax, URL(string) OUTFILE(string) VERSION(string) AGENCY(string) [FORCEPYTHON FORCESTATA]
    
    * Get timestamp
    _unicef_utc_now
    local synced_at "`r(stamp)'"
    
    * Download XML using 'public' option (critical for HTTPS)
    tempfile xmlfile txtfile
    capture copy "`url'" "`xmlfile'", public replace
    
    if (_rc != 0) {
        di as err "     Failed to download dataflows from API"
        c_local sync_step_reason "could not download the dataflow list"
        return scalar count = 0
        exit 677
    }
    
    * Parse the list into entry lines (id, version, name, description) with
    * the Python parser (forcepython) or the Stata one; the writer below
    * builds the file from those lines, so the two parsers give one file
    * (#225; forcepython wrote another layout).
    tempfile lines
    if ("`forcepython'" != "") {
        capture noisily _unicefdata_df_lines_py, xmlfile("`xmlfile'") ///
            linesfile("`lines'") agency("`agency'")
        if (_rc != 0) {
            local rc = _rc
            di as err "     Python parser failed (r(`rc')), cannot proceed with forcepython"
            c_local sync_step_reason "the Python parser failed on the dataflow list"
            return scalar count = 0
            error `rc'
        }
    }
    else {
        _unicefdata_df_lines_stata, xmlfile("`xmlfile'") linesfile("`lines'")
    }
    local n_dataflows = r(count)

    * No entries is a failure: the file is not written. This used to write a
    * file with no dataflows and an invented count of 69.
    if (`n_dataflows' == 0) {
        di as err "     No dataflows found in the API's answer"
        c_local sync_step_reason "no dataflows found in the API's answer"
        return scalar count = 0
        error 677
    }

    * The file, from the entry lines (_unicefdata_write_df, in Mata below):
    * every value through _unicef_yaml_scalar.
    mata: st_local("n_dataflows", strofreal(_unicefdata_write_df(st_local("lines"), ///
        st_local("outfile"), st_local("version"), st_local("synced_at"), ///
        st_local("url"), st_local("agency"))))

    return scalar count = `n_dataflows'
end


* _unicefdata_df_lines_stata: the dataflow list's XML to entry lines (id,
* version, name, description; _unicefdata_xml2lines, in Mata below). Name
* and description follow Python's rule (unicefdata_xml2yaml.py,
* get_text_en): the English text, else the first Latin-script one, else the
* id (name) or nothing (description). r(count): lines written.
program define _unicefdata_df_lines_stata, rclass
    syntax, XMLFILE(string) LINESFILE(string)
    mata: st_local("n", strofreal(_unicefdata_xml2lines(st_local("xmlfile"), "str:Dataflow", st_local("linesfile"))))
    return scalar count = `n'
end


* _unicefdata_df_lines_py: the dataflow list's XML to entry lines, as
* _unicefdata_df_lines_stata, with the Python parser (unicefdata_xml2yaml.py,
* through unicefdata_xmltoyaml, forcepython). Its file is read back with
* _unicef_yaml_unscalar (_unicefdata_py2lines, in Mata below). r(count):
* lines written. Fails when the parser fails.
program define _unicefdata_df_lines_py, rclass
    syntax, XMLFILE(string) LINESFILE(string) AGENCY(string)

    tempfile pyyaml
    unicefdata_xmltoyaml, type(dataflows) xmlfile("`xmlfile'") ///
        outfile("`pyyaml'") agency("`agency'") version("1.0") forcepython
    mata: st_local("n", strofreal(_unicefdata_py2lines(st_local("pyyaml"), st_local("linesfile"))))
    return scalar count = `n'
end


* =============================================================================
* #### 4. Sync Codelists ####
* =============================================================================
* Sync multiple codelists with actual code values

program define _unicefdata_sync_codelists, rclass
    syntax, BASEURL(string) OUTFILE(string) VERSION(string) AGENCY(string) [FORCEPYTHON FORCESTATA]
    
    * Get timestamp
    _unicef_utc_now
    local synced_at "`r(stamp)'"
    
    * Codelists to fetch (matching Python/R implementations)
    * Note: CL_SEX does not exist on UNICEF SDMX API
    local codelist_ids "CL_AGE CL_WEALTH_QUINTILE CL_RESIDENCE CL_UNIT_MEASURE CL_OBS_STATUS"
    local n_codelists : word count `codelist_ids'

    * Download every codelist before touching the output file (dev #223): a
    * failed download used to be skipped silently, which overwrote the file
    * with an empty list for that codelist and still reported success.
    local failed_cl ""
    foreach cl of local codelist_ids {
        local url "`baseurl'/codelist/`agency'/`cl'/latest"
        tempfile xmlfile_`cl'
        capture copy "`url'" "`xmlfile_`cl''", public replace
        if (_rc != 0) local failed_cl "`failed_cl' `cl'"
    }
    local failed_cl = strtrim("`failed_cl'")
    if ("`failed_cl'" != "") {
        di as err "     Failed to download codelists from API: `failed_cl'"
        c_local sync_step_reason "could not download `failed_cl'"
        return scalar count = 0
        error 677
    }

    * Parse each codelist into entry lines (code, name), with the Python
    * parser (forcepython) or the Stata one (default, forcestata). The
    * writer below builds the file from those lines, so the two parsers give
    * one layout (#225; forcepython was ignored here).
    foreach cl of local codelist_ids {
        tempfile lines_`cl'
        if ("`forcepython'" != "") {
            capture noisily _unicefdata_cl_lines_py, xmlfile("`xmlfile_`cl''") ///
                linesfile("`lines_`cl''") agency("`agency'") codelistid("`cl'")
            if (_rc != 0) {
                local rc = _rc
                di as err "     Python parser failed for `cl' (r(`rc')), cannot proceed with forcepython"
                c_local sync_step_reason "the Python parser failed for `cl'"
                return scalar count = 0
                error `rc'
            }
        }
        else {
            _unicefdata_cl_lines_stata, xmlfile("`xmlfile_`cl''") linesfile("`lines_`cl''")
        }
        local count_`cl' = r(count)
    }

    * The file, from each codelist's entry lines (_unicefdata_write_cl, in
    * Mata below; it reads the locals lines_<id>).
    mata: st_local("n_codelists", strofreal(_unicefdata_write_cl(st_local("outfile"), ///
        st_local("version"), st_local("synced_at"), ///
        st_local("baseurl") + "/codelist/" + st_local("agency"), ///
        st_local("agency"), st_local("codelist_ids"))))

    return scalar count = `n_codelists'
end


* _unicefdata_cl_lines_stata: one codelist's XML to its entry lines (code,
* name; _unicefdata_xml2lines, in Mata below). The name by Python's rule:
* the English one, else the first Latin-script one, else the code.
* r(count): lines written.
program define _unicefdata_cl_lines_stata, rclass
    syntax, XMLFILE(string) LINESFILE(string)
    mata: st_local("n", strofreal(_unicefdata_xml2lines(st_local("xmlfile"), "str:Code", st_local("linesfile"))))
    return scalar count = `n'
end


* _unicefdata_cl_lines_py: one codelist's XML to its entry lines, with the
* Python parser (unicefdata_xml2yaml.py, through unicefdata_xmltoyaml,
* forcepython), its file read back with _unicef_yaml_unscalar
* (_unicefdata_py2lines, in Mata below). r(count): lines written. Fails when
* the parser fails.
program define _unicefdata_cl_lines_py, rclass
    syntax, XMLFILE(string) LINESFILE(string) AGENCY(string) CODELISTID(string)

    tempfile pyyaml
    unicefdata_xmltoyaml, type(codelists) xmlfile("`xmlfile'") ///
        outfile("`pyyaml'") agency("`agency'") version("1.0") ///
        codelistid("`codelistid'") forcepython
    mata: st_local("n", strofreal(_unicefdata_py2lines(st_local("pyyaml"), st_local("linesfile"))))
    return scalar count = `n'
end


* =============================================================================
* #### 5. Sync Single Codelist ####
* =============================================================================
* Sync single codelist (countries/regions)

program define _unicefdata_sync_cl_single, rclass
    syntax, URL(string) OUTFILE(string) CONTENTTYPE(string) VERSION(string) AGENCY(string) CODELISTID(string) [FORCEPYTHON FORCESTATA]
    
    * Get timestamp
    _unicef_utc_now
    local synced_at "`r(stamp)'"
    
    * Download XML using the 'public' option (critical for HTTPS)
    tempfile xmlfile
    capture copy "`url'" "`xmlfile'", public replace
    
    if (_rc != 0) {
        di as err "     Failed to download codelist from API"
        c_local sync_step_reason "could not download `codelistid'"
        return scalar count = 0
        exit 677
    }
    
    * The codelist's own name, for the header (either parser)
    mata: st_local("codelist_name", _unicefdata_cl_name(st_local("xmlfile")))

    * The code lines, from the Python parser (forcepython) or the inline Stata
    * one, by one rule (the English name, else the first Latin-script one,
    * else the code); the writer below builds the file from them, so the two
    * parsers give one file (#225). forcepython used to write another layout,
    * which the country-name reader cannot read, and the Stata parser left out
    * a code with no English name while still counting it.
    tempfile lines
    if ("`forcepython'" != "") {
        capture noisily _unicefdata_cl_lines_py, xmlfile("`xmlfile'") ///
            linesfile("`lines'") agency("`agency'") codelistid("`codelistid'")
        if (_rc != 0) {
            local rc = _rc
            di as err "     Python parser failed for `codelistid' (r(`rc')), cannot proceed with forcepython"
            c_local sync_step_reason "the Python parser failed for `codelistid'"
            return scalar count = 0
            error `rc'
        }
    }
    else {
        _unicefdata_cl_lines_stata, xmlfile("`xmlfile'") linesfile("`lines'")
    }
    local n_codes = r(count)

    * No codes is a failure: the file is not written. This used to write a
    * file holding a placeholder note instead of codes.
    if (`n_codes' == 0) {
        di as err "     No codes found in `codelistid'"
        c_local sync_step_reason "no codes found in `codelistid'"
        return scalar count = 0
        error 677
    }

    * The file, from the entry lines (_unicefdata_write_cls, in Mata below).
    mata: st_local("n_codes", strofreal(_unicefdata_write_cls(st_local("lines"), ///
        st_local("outfile"), st_local("version"), st_local("synced_at"), ///
        st_local("url"), st_local("agency"), st_local("contenttype"), ///
        st_local("codelistid"), st_local("codelist_name"))))

    return scalar count = `n_codes'
end


* =============================================================================
* #### 6. Sync Indicators ####
* =============================================================================

program define _unicefdata_sync_indicators, rclass
    syntax, OUTFILE(string) VERSION(string) AGENCY(string) ///
        [URL(string) FORCEPYTHON FORCESTATA]

    * =========================================================================
    * The indicator list, from the SDMX codelist CL_UNICEF_INDICATOR. Either
    * parser reads the XML into entry lines (code, name, description,
    * parent) and the writer below builds the
    * file, so the two parsers give one file (#225). The Stata parser used to
    * write another layout ("- id:" items with a name only) whenever Python
    * failed. url() points the step at local XML (QA, DET-35).
    * =========================================================================

    if (`"`url'"' == "") {
        local url "https://sdmx.data.unicef.org/ws/public/sdmxapi/rest/codelist/`agency'/CL_UNICEF_INDICATOR/latest"
    }

    _unicef_utc_now
    local synced_at "`r(stamp)'"

    di as text "  Fetching indicator codelist from SDMX API..."
    di as text "    URL: `url'"

    tempfile xml_data
    capture copy "`url'" "`xml_data'", public replace
    if (_rc != 0) {
        di as err "  Error: Failed to fetch indicator codelist from API"
        di as err "  URL: `url'"
        c_local sync_step_reason "could not download the indicator codelist"
        error 631
    }

    * The parser: forcepython, forcestata, or by size (Python above 500 KB,
    * the rule unicefdata_xmltoyaml applies). When the size switch picks
    * Python and it fails, the failure is reported with its return code and
    * the Stata parser reads the XML instead; both give the same file.
    local use_py = ("`forcepython'" != "")
    if ("`forcepython'`forcestata'" == "") {
        capture checksum "`xml_data'"
        if (_rc == 0 & !missing(r(filelen))) local use_py = (r(filelen) > 500000)
    }
    local python_rc 0
    tempfile lines
    di as text "  Parsing indicator codelist to YAML..."
    if (`use_py') {
        capture noisily _unicefdata_ind_lines_py, xmlfile("`xml_data'") ///
            linesfile("`lines'") agency("`agency'")
        if (_rc != 0) {
            local python_rc = _rc
            if ("`forcepython'" != "") {
                di as err "     Python parser failed (r(`python_rc')), cannot proceed with forcepython"
                c_local sync_step_reason "the Python parser failed on the indicator codelist"
                error `python_rc'
            }
            di as err "  Python XML parser failed (r(`python_rc')); the Stata parser reads the indicator codelist instead"
            local use_py 0
        }
    }
    if (!`use_py') {
        _unicefdata_ind_lines_stata, xmlfile("`xml_data'") linesfile("`lines'")
    }
    local count = r(count)

    * No entries is a failure: the file is not written.
    if (`count' == 0) {
        di as err "     No indicators found in the API's answer"
        c_local sync_step_reason "no indicators found in the API's answer"
        error 677
    }

    * The file: one block per indicator, keyed by its code, in the order and
    * with the fields of unicefdata_xml2yaml.py (code, name, description,
    * urn, parent), written in Mata (_unicefdata_write_ind, below) because
    * the texts hold characters Stata macros cannot carry.
    * _unicef_rdm_preserve then merges the RDM keys into it.
    mata: st_local("count", strofreal(_unicefdata_write_ind(st_local("lines"), ///
        st_local("outfile"), st_local("version"), st_local("synced_at"), ///
        st_local("url"), st_local("agency"))))

    di as result "  Synced `count' indicators from API"

    return scalar count = `count'
    return scalar python_rc = `python_rc'
end


* _unicefdata_ind_lines_stata: the indicator codelist's XML to entry lines
* (code, name, description, parent; _unicefdata_xml2lines, in Mata below).
* Name and description follow Python's rule (unicefdata_xml2yaml.py,
* get_text_en): the English text, else the first Latin-script one, else the
* code (name) or nothing (description). r(count): lines written.
program define _unicefdata_ind_lines_stata, rclass
    syntax, XMLFILE(string) LINESFILE(string)
    mata: st_local("n", strofreal(_unicefdata_xml2lines(st_local("xmlfile"), "str:Code", st_local("linesfile"))))
    return scalar count = `n'
end


* _unicefdata_ind_lines_py: the indicator codelist's XML to entry lines, as
* _unicefdata_ind_lines_stata, with the Python parser (unicefdata_xml2yaml.py,
* through unicefdata_xmltoyaml, forcepython), its file read back with
* _unicef_yaml_unscalar (_unicefdata_py2lines, in Mata below). r(count):
* lines written. Fails when the parser fails.
program define _unicefdata_ind_lines_py, rclass
    syntax, XMLFILE(string) LINESFILE(string) AGENCY(string)

    tempfile pyyaml
    unicefdata_xmltoyaml, type(indicators) xmlfile("`xmlfile'") ///
        outfile("`pyyaml'") agency("`agency'") version("1.0") forcepython
    mata: st_local("n", strofreal(_unicefdata_py2lines(st_local("pyyaml"), st_local("linesfile"))))
    return scalar count = `n'
end


* =============================================================================
* #### 7. Sync Dataflow Index ####
* =============================================================================
* Generates _dataflow_index.yaml and _dataflows_{ID}.yaml files
* Uses Python helper when forcepython is specified

program define _unicefdata_sync_dataflow_index, rclass
    syntax, OUTDIR(string) AGENCY(string) [SUFFIX(string) FORCEPYTHON FORCESTATA]
    
    * Get timestamp
    _unicef_utc_now
    local synced_at "`r(stamp)'"
    
    local base_url "https://sdmx.data.unicef.org/ws/public/sdmxapi/rest"
    
    * Set suffix for filenames
    local sfx "`suffix'"
    
    *---------------------------------------------------------------------------
    * Auto-detect Python and use it by default (Stata hits macro length limits)
    * Only use Stata if forcestata is explicitly specified
    *---------------------------------------------------------------------------
    local use_python = 0
    if ("`forcestata'" == "") {
        * Check if Python is available
        tempfile pycheck
        capture shell python --version > "`pycheck'" 2>&1
        if (_rc == 0) {
            local use_python = 1
        }
    }
    if ("`forcepython'" != "") {
        local use_python = 1
    }
    
    if (`use_python') {
        * Find Python script location
        local script_name "stata_schema_sync.py"
        local script_path ""
        
        * Try common locations for the Python script
        foreach trypath in "stata/src/py/`script_name'" "`script_name'" {
            capture confirm file "`trypath'"
            if (_rc == 0) {
                local script_path "`trypath'"
                continue, break
            }
        }
        
        * Check Stata system directories for py/ subfolder
        if ("`script_path'" == "") {
            foreach sysdir in plus personal site base {
                local basepath = subinstr("`c(sysdir_`sysdir')'", "\", "/", .)
                if ("`basepath'" != "") {
                    local trypath = "`basepath'py/`script_name'"
                    capture confirm file "`trypath'"
                    if (_rc == 0) {
                        local script_path "`trypath'"
                        continue, break
                    }
                }
            }
        }
        
        if ("`script_path'" == "") {
            di as err "     Python script not found: `script_name'"
            di as err "     Ensure stata_schema_sync.py is in sysdir_plus/py/ or sysdir_personal/py/"
            return scalar count = 0
            error 601
        }
        
        * Build Python command
        local suffix_arg ""
        if ("`sfx'" != "") {
            local suffix_arg `"--suffix "`sfx'""'
        }
        
        tempfile pyout
        local cmd `"python "`script_path'" "`outdir'" `suffix_arg' --verbose"'
        
        di as text "  Script: `script_path'"
        di as text "  Running Python schema sync..."
        
        if ("`c(os)'" == "Windows") {
            shell `cmd' > "`pyout'" 2>&1
        }
        else {
            shell `cmd' > "`pyout'" 2>&1
        }
        
        * Echo the helper's output and fail the step if the helper failed
        * (dev #223): a traceback, an "Error:" line, no "Success: Synced"
        * line, or no index file. A stale index from an earlier run does not
        * count as success: the Success line is required too.
        local index_file "`outdir'_dataflow_index`sfx'.yaml"
        _unicefdata_pyhelper_result, output("`pyout'") ///
            success("Success: Synced") outfile("`index_file'")
        * Copy r() through Mata: expanding `r(reason)' would expand a second
        * time any macro reference the helper's output carries ($ref).
        local pyfailed = r(failed)
        mata: st_local("why", st_global("r(reason)"))
        mata: st_local("pymatch", st_global("r(match)"))
        if (`pyfailed') {
            di as err `"     Dataflow schemas failed: `macval(why)'"'
            c_local sync_step_reason `"`macval(why)'"'
            return scalar count = 0
            error 601
        }

        * "Success: Synced N dataflow schemas". N is 0 when every schema
        * download failed: the index then lists each dataflow with an error.
        local tmp = regexr(`"`macval(pymatch)'"', ".*Synced ", "")
        local tmp = regexr("`tmp'", " dataflow.*", "")
        local n_success = real("`tmp'")
        if (missing(`n_success')) local n_success = 0
        if (`n_success' == 0) {
            local why "the helper synced 0 dataflow schemas"
            di as err "     Dataflow schemas failed: `why'"
            c_local sync_step_reason "`why'"
            return scalar count = 0
            error 601
        }

        return scalar count = `n_success'
        exit
    }
    
    * No Stata path (D1, #225). The Stata parser stopped with r(920) on the
    * dataflow structures after writing an index with no entries over the
    * good one, so it is not used: without Python the step fails and writes
    * nothing. A native Stata build is planned
    * (internal/PLAN_metadata_download.md, stage D). The schema writer it
    * called stays in this file, as _unicefdata_sync_df_schema, uncalled.
    local why "the dataflow index and schemas need Python (no Stata path yet)"
    di as err "     Dataflow schemas not built: `why'"
    c_local sync_step_reason "`why'"
    return scalar count = 0
    error 601
end


* =============================================================================
* #### 9. Sync Indicator Metadata ####
* =============================================================================
* Full indicator catalog from CL_UNICEF_INDICATOR codelist
* Generates _unicefdata_indicators_metadata.yaml matching Python/R format

program define _unicefdata_sync_ind_meta, rclass
    syntax, OUTFILE(string) AGENCY(string) [SUFFIX(string) FORCE FORCEPYTHON FORCESTATA ENRICHDATAFLOWS FALLBACKSEQUENCESOUT(string)]

    * The file suffix, for the dimension-values input (#225: sfx was used
    * below and never set here, so suffix() was ignored)
    local sfx "`suffix'"
    
    local cache_max_age_days = 30
    local codelist_url "https://sdmx.data.unicef.org/ws/public/sdmxapi/rest/codelist/UNICEF/CL_UNICEF_INDICATOR/1.0"
    
    * Get timestamp
    _unicef_utc_now
    local synced_at "`r(stamp)'"
    
    *---------------------------------------------------------------------------
    * Staleness check: skip if file exists and is less than 30 days old
    *---------------------------------------------------------------------------
    if ("`force'" == "") {
        capture confirm file "`outfile'"
        if (_rc == 0) {
            * File exists - check its age using file modification date
            quietly {
                local finfo : dir "." files "`outfile'"
                if (`"`finfo'"' != "") {
                    tempname fh_check
                    capture file open `fh_check' using "`outfile'", read
                    if (_rc == 0) {
                        * Read first few lines to check for synced_at/last_updated date
                        local found_date = 0
                        local line_count = 0
                        file read `fh_check' line
                        while !r(eof) & `line_count' < 20 {
                            local line_count = `line_count' + 1
                            * Check for both synced_at and last_updated (Python/R use last_updated)
                            if (strmatch(`"`line'"', "*synced_at:*") | strmatch(`"`line'"', "*last_updated:*")) {
                                * Extract date from timestamp field
                                local synced_str = regexr(`"`line'"', ".*(synced_at|last_updated): *'?", "")
                                local synced_str = regexr("`synced_str'", "'.*", "")
                                local synced_str = substr("`synced_str'", 1, 10)
                                * Parse YYYY-MM-DD format
                                capture {
                                    local sync_year = real(substr("`synced_str'", 1, 4))
                                    local sync_month = real(substr("`synced_str'", 6, 2))
                                    local sync_day = real(substr("`synced_str'", 9, 2))
                                    local sync_date = mdy(`sync_month', `sync_day', `sync_year')
                                    local today_date = date("`c(current_date)'", "DMY")
                                    local file_age = `today_date' - `sync_date'
                                    local found_date = 1
                                }
                                continue, break
                            }
                            file read `fh_check' line
                        }
                        file close `fh_check'
                        
                        if (`found_date' == 1 & `file_age' < `cache_max_age_days') {
                            * File is fresh enough - count existing indicators and return
                            * Counted in Mata: a line held in a macro
                            * broke on text ending in a double quote.
                            local n_cached = 0
                            capture mata: st_local("n_cached", strofreal(_unicefdata_count_blocks(st_local("outfile"))))
                            * Subtract 1 for metadata entry
                            local n_cached = `n_cached' - 1
                            di as text "     → Using cached file (`file_age' days old, threshold: `cache_max_age_days' days)"
                            return scalar count = `n_cached'
                            return scalar cached = 1
                            exit
                        }
                    }
                }
            }
        }
    }
    
    *---------------------------------------------------------------------------
    * Fetch XML from API
    *---------------------------------------------------------------------------
    local base_url "https://sdmx.data.unicef.org/ws/public/sdmxapi/rest"
    local url "`base_url'/codelist/`agency'/CL_UNICEF_INDICATOR/latest"
    
    tempfile xmlfile
    capture copy "`url'" "`xmlfile'", public replace
    
    if (_rc != 0) {
        di as err "     Failed to download indicator codelist from API"
        c_local sync_step_reason "could not download CL_UNICEF_INDICATOR"
        return scalar count = 0
        return scalar cached = 0
        exit 677
    }
    
    *---------------------------------------------------------------------------
    * Determine parser to use
    * Pure Stata parser has macro length limitations with large XML files
    *---------------------------------------------------------------------------
    local parser_option "forcepython"  // Default: use Python for robustness
    
    if ("`forcestata'" != "") {
        * User explicitly requested pure Stata parser
        * Warn about limitations but try anyway
        di as text "     Note: Pure Stata parser requested for indicator metadata"
        di as text "     Warning: Large XML files may hit Stata macro limits (~730+ indicators)"
        local parser_option "forcestata"
    }
    else if ("`forcepython'" != "") {
        local parser_option "forcepython"
    }
    
    * Build fallback sequences option
    local fallback_opt ""
    if ("`fallbacksequencesout'" != "") {
        local fallback_opt `"fallbacksequencesout("`fallbacksequencesout'")"'
    }

    * Keep the current file: if the enrichment below fails, it is put back
    * (dev #223). Otherwise the unenriched regeneration would stay, and the
    * next sync would take it as a fresh cache and report success.
    tempfile prev_outfile
    local had_outfile 0
    capture confirm file "`outfile'"
    if (_rc == 0) {
        capture copy "`outfile'" "`prev_outfile'", replace
        if (_rc == 0) local had_outfile 1
    }

    capture noisily unicefdata_xmltoyaml, ///
        type(indicators) ///
        xmlfile("`xmlfile'") ///
        outfile("`outfile'") ///
        agency("`agency'") ///
        version("1.0") ///
        source("`codelist_url'") ///
        codelistid("CL_UNICEF_INDICATOR") ///
        codelistname("UNICEF Indicator Codelist") ///
        `parser_option' `enrichdataflows' `fallback_opt'

    if (_rc == 0) {
        local n_indicators = r(count)

        *-----------------------------------------------------------------------
        * COMPLETE ENRICHMENT: Always run full enrichment pipeline
        * Adds Phase 2 (tier) and Phase 3 (disaggregations) to Phase 1 (dataflows)
        *-----------------------------------------------------------------------
        if ("`enrichdataflows'" != "") {
            di as text "  Running complete enrichment pipeline..."
            di as text "  Adding tier and disaggregation fields..."

            * THE ENRICHMENT FAILS ALOUD (#225). Whenever an input was missing
            * - in any folder but the installed one, so in SYNC-02's - it
            * printed a Note, left the file without tiers, and the sync
            * reported success. A missing script ended the step with an
            * uncaptured findfile.
            local enrich_why ""
            local enrich_hint ""
            capture findfile enrich_stata_metadata_complete.py
            if (_rc != 0) {
                local enrich_why "enrich_stata_metadata_complete.py is not on the adopath"
            }
            else {
                local enrich_script = subinstr("`r(fn)'", "\", "/", .)
            }

            * The output folder
            local outdir = subinstr("`outfile'", "\", "/", .)
            local lastslash = 0
            forvalues i = 1/`=length("`outdir'")' {
                if (substr("`outdir'", `i', 1) == "/") local lastslash = `i'
            }
            if (`lastslash' > 0) local outdir = substr("`outdir'", 1, `lastslash')
            else local outdir "./"

            * THE INPUTS. The base is the file just written: the parse with
            * enrichdataflows queried every dataflow and holds each
            * indicator's dataflows, so the script needs no separate map
            * (_indicator_dataflow_map.yaml, which no sync step writes). It
            * used to read _unicefdata_indicators.yaml with the map instead.
            * The dimension values per dataflow come from the output folder,
            * else from the installed package's copy (decision of 10 Dec
            * 2026: no extra API calls); unicefdata_refresh_all rebuilds them.
            local dfmeta "`outdir'_unicefdata_dataflow_metadata`sfx'.yaml"
            if ("`enrich_why'" == "") {
                capture confirm file "`dfmeta'"
                if (_rc != 0) {
                    capture findfile _unicefdata_dataflow_metadata.yaml
                    if (_rc == 0) {
                        local dfmeta = subinstr("`r(fn)'", "\", "/", .)
                    }
                    else {
                        local enrich_why "no _unicefdata_dataflow_metadata`sfx'.yaml in `outdir', and none installed"
                        local enrich_hint "unicefdata_refresh_all builds it"
                    }
                }
            }

            if ("`enrich_why'" == "") {
                di as text "     Dimension values from `dfmeta'"
                local py_cmd `"python "`enrich_script'" --base-indicators "`outfile'" --dataflow-metadata "`dfmeta'" --output "`outfile'""'

                * -shell- returns no exit code, so read what the script
                * printed (dev #223). It used to report success always.
                tempfile enrich_out
                quietly shell `py_cmd' > "`enrich_out'" 2>&1
                _unicefdata_pyhelper_result, output("`enrich_out'") ///
                    success("ENRICHMENT COMPLETE!")
                local pyfailed = r(failed)
                mata: st_local("why", st_global("r(reason)"))
                if (`pyfailed') local enrich_why `"`macval(why)'"'
            }

            if (`"`macval(enrich_why)'"' != "") {
                di as err `"     Complete enrichment failed: `macval(enrich_why)'"'
                if ("`enrich_hint'" != "") di as err "     `enrich_hint'"
                c_local sync_step_reason `"enrichment failed: `macval(enrich_why)'"'
                * put the file from before this sync back
                if (`had_outfile') {
                    capture copy "`prev_outfile'" "`outfile'", replace
                    if (_rc == 0) di as text "     The previous `outfile' was kept."
                }
                else {
                    capture erase "`outfile'"
                }
                return scalar count = 0
                return scalar cached = 0
                error 601
            }
            di as result "  ✓ Complete enrichment successful (tier + disaggregations added)"
        }

        return scalar count = `n_indicators'
        return scalar cached = 0
        exit
    }
    
    * Parser failed
    if ("`forcestata'" != "") {
        di as err "     Pure Stata parser failed for indicator metadata"
        di as err "     This file exceeds Stata's macro length limits (~730+ indicators)"
        di as err "     Use 'forcepython' option or omit parser option for Python fallback"
    }
    else {
        di as err "     Python parser required for indicator metadata (file too large for Stata)"
        di as err "     Ensure Python 3.6+ is installed and unicefdata_xml2yaml.py is accessible"
    }
    return scalar count = 0
    return scalar cached = 0
    error 601
end


* =============================================================================
* #### 10. Update Sync History ####
* =============================================================================

program define _unicefdata_update_sync_history
    syntax, FILEPATH(string) VINTAGEDATE(string) SYNCEDAT(string) ///
            DATAFLOWS(integer) INDICATORS(integer) CODELISTS(integer) ///
            COUNTRIES(integer) REGIONS(integer)
    
    * Write new history file (simplified - doesn't preserve old entries)
    tempname fh
    file open `fh' using "`filepath'", write text replace
    
    file write `fh' "vintages:" _n
    file write `fh' "- vintage_date: '`vintagedate''" _n
    file write `fh' "  synced_at: '`syncedat''" _n
    file write `fh' "  dataflows: `dataflows'" _n
    file write `fh' "  indicators: `indicators'" _n
    file write `fh' "  codelists: `codelists'" _n
    file write `fh' "  countries: `countries'" _n
    file write `fh' "  regions: `regions'" _n
    file write `fh' "  errors: []" _n
    
    file close `fh'
end

*******************************************************************************
* _unicefdata_sync_df_schema
* Was its own file, _/_unicefdata_sync_df_schema.ado (v 1.0.0, 08Dec2025); a subprogram
* of this file since #455.
* Helper program for unicefdata_sync: Write single dataflow schema to YAML
*******************************************************************************

program define _unicefdata_sync_df_schema
    version 14.0
    
    syntax, DSDXML(string) OUTFILE(string) DFID(string) DFNAME(string) ///
            DFVER(string) AGENCY(string) SYNCEDAT(string)
    
    tempfile txt_file
    tempname fh dsdh
    
    file open `fh' using "`outfile'", write text replace
    
    * Write header
    file write `fh' "id: `dfid'" _n
    file write `fh' "name: '`dfname''" _n
    file write `fh' "version: '`dfver''" _n
    file write `fh' "agency: `agency'" _n
    file write `fh' "synced_at: '`syncedat''" _n
    
    * Parse dimensions
    file write `fh' "dimensions:" _n
    
    capture filefilter "`dsdxml'" "`txt_file'", from("<str:Dimension") to("\n<str:Dimension") replace
    
    local pos_num = 0
    capture file open `dsdh' using "`txt_file'", read
    if (_rc == 0) {
        file read `dsdh' line
        while !r(eof) {
            if (strmatch(`"`line'"', `"*<str:Dimension *id=*"') == 1) {
                local tmp = `"`line'"'
                
                * Extract id
                local pos = strpos(`"`tmp'"', `"id=""')
                if (`pos' > 0) {
                    local tmp2 = substr(`"`tmp'"', `pos' + 4, .)
                    local pos2 = strpos(`"`tmp2'"', `"""')
                    if (`pos2' > 0) {
                        local dim_id = substr(`"`tmp2'"', 1, `pos2' - 1)
                        local pos_num = `pos_num' + 1
                        
                        * Extract position
                        local dim_pos = `pos_num'
                        local pos3 = strpos(`"`tmp'"', `"position=""')
                        if (`pos3' > 0) {
                            local tmp3 = substr(`"`tmp'"', `pos3' + 10, .)
                            local pos4 = strpos(`"`tmp3'"', `"""')
                            if (`pos4' > 0) {
                                local dim_pos = substr(`"`tmp3'"', 1, `pos4' - 1)
                            }
                        }
                        
                        * Extract codelist reference
                        local codelist = ""
                        local pos5 = strpos(`"`tmp'"', `"<Ref id=""')
                        if (`pos5' > 0) {
                            local tmp4 = substr(`"`tmp'"', `pos5' + 9, .)
                            local pos6 = strpos(`"`tmp4'"', `"""')
                            if (`pos6' > 0) {
                                local codelist = substr(`"`tmp4'"', 1, `pos6' - 1)
                            }
                        }
                        
                        file write `fh' "- id: `dim_id'" _n
                        file write `fh' "  position: `dim_pos'" _n
                        if ("`codelist'" != "") {
                            file write `fh' "  codelist: `codelist'" _n
                        }
                    }
                }
            }
            file read `dsdh' line
        }
        file close `dsdh'
    }
    
    * Parse time dimension
    file write `fh' "time_dimension: TIME_PERIOD" _n
    
    * Parse primary measure
    file write `fh' "primary_measure: OBS_VALUE" _n
    
    * Parse attributes
    file write `fh' "attributes:" _n
    
    capture filefilter "`dsdxml'" "`txt_file'", from("<str:Attribute") to("\n<str:Attribute") replace
    
    capture file open `dsdh' using "`txt_file'", read
    if (_rc == 0) {
        file read `dsdh' line
        while !r(eof) {
            if (strmatch(`"`line'"', `"*<str:Attribute *id=*"') == 1) {
                local tmp = `"`line'"'
                
                * Extract id
                local pos = strpos(`"`tmp'"', `"id=""')
                if (`pos' > 0) {
                    local tmp2 = substr(`"`tmp'"', `pos' + 4, .)
                    local pos2 = strpos(`"`tmp2'"', `"""')
                    if (`pos2' > 0) {
                        local attr_id = substr(`"`tmp2'"', 1, `pos2' - 1)
                        
                        * Extract codelist reference
                        local codelist = ""
                        local pos5 = strpos(`"`tmp'"', `"<Ref id=""')
                        if (`pos5' > 0) {
                            local tmp4 = substr(`"`tmp'"', `pos5' + 9, .)
                            local pos6 = strpos(`"`tmp4'"', `"""')
                            if (`pos6' > 0) {
                                local codelist = substr(`"`tmp4'"', 1, `pos6' - 1)
                            }
                        }
                        
                        file write `fh' "- id: `attr_id'" _n
                        if ("`codelist'" != "") {
                            file write `fh' "  codelist: `codelist'" _n
                        }
                    }
                }
            }
            file read `dsdh' line
        }
        file close `dsdh'
    }
    
    file close `fh'
end


*******************************************************************************
* _unicefdata_sync_aggregates.ado
* Was its own file, _/_unicefdata_sync_aggregates.ado (v 1.0.0, 23Oct2026); a subprogram
* of this file since #455.
* Re-fetch the shipped country-aggregates store into the installed PLUS/_/
* tree - the engine behind `unicefdata, sync(aggregates)' and
* `unicefdata_sync, aggregates'.
*
* The store is BUILT by the Python sync (python -m unicefdata.crm_client) from
* UNICEF DAPM's Country-and-Region-Metadata ETL; Stata does not rebuild it. Like
* sync(rdm), this target pulls the store the package ships, so an installed copy
* can pick up a newer vintage without reinstalling. Stata twin of R
* sync_country_aggregates() and Python sync_country_aggregates().
*
* Syntax (a subprogram of this file since #455; call it through
* `unicefdata_sync, aggregates' or `unicefdata, sync(aggregates)'):
*     _unicefdata_sync_aggregates [, from(source) verbose]
*
* from() accepts a checkout's stata/src directory, its _/ subdirectory, the
* YAML file itself, or an http(s) base URL. Default: the canonical raw GitHub
* tree. The fetched file is CHECKED before it replaces the installed copy
* (top-level aggregates: and countries: blocks, at least one aggregate, every
* record complete, and counts equal to the totals declared in _metadata), so a
* truncated download or an HTML error page never overwrites a good store
* (r(610)).
*
* Stored results:
*     r(total_aggregates)     aggregates in the new store
*     r(total_countries)      countries in the new store
*     r(previous_aggregates)  aggregates in the replaced copy (. if none)
*     r(target)               installed path written
*     r(source)               file the store was read from
*     r(synced_at)            the store's _metadata synced_at stamp
*******************************************************************************

program define _unicefdata_sync_aggregates, rclass
    version 14.0

    syntax [, FROM(string) VERBOSE]

    local fname "_unicefdata_country_aggregates.yaml"
    if (`"`from'"' == "") {
        local from "https://raw.githubusercontent.com/unicef-drp/unicefData/main/stata/src"
    }

    * ------------------------------------------------------------------
    * Resolve the source file
    * ------------------------------------------------------------------
    local remote = regexm(`"`from'"', "^https?://")
    local src ""
    if (`remote') {
        local base = regexr(`"`from'"', "/+$", "")
        * accept both .../stata/src and .../stata/src/_
        if (regexm("`base'", "/_$")) local src "`base'/`fname'"
        else                         local src "`base'/_/`fname'"
    }
    else {
        local f = subinstr(`"`from'"', "\", "/", .)
        local f = regexr("`f'", "/+$", "")
        if (regexm("`f'", "\.yaml$")) {
            local src "`f'"
        }
        else {
            capture confirm file "`f'/_/`fname'"
            if (_rc == 0) local src "`f'/_/`fname'"
            else {
                capture confirm file "`f'/`fname'"
                if (_rc == 0) local src "`f'/`fname'"
            }
        }
        if ("`src'" == "") {
            di as error `"sync(aggregates): no `fname' under `from'"'
            di as text  "  Pass a checkout's stata/src directory, its _/ subdirectory, or the file itself."
            exit 601
        }
        capture confirm file "`src'"
        if (_rc != 0) {
            di as error "sync(aggregates): `src' not found"
            exit 601
        }
    }
    if ("`verbose'" != "") di as text "Fetching country-aggregates store from: " as result "`src'"

    * ------------------------------------------------------------------
    * Fetch into a temporary file
    * ------------------------------------------------------------------
    tempfile tmp
    capture quietly copy "`src'" "`tmp'", replace
    if (_rc != 0) {
        di as error "sync(aggregates): could not fetch `src' (rc=`=_rc')"
        di as text  "  Check the connection, or point at a checkout: unicefdata_sync, aggregates from(<path-to>/stata/src)"
        exit 601
    }

    * ------------------------------------------------------------------
    * Validate before replacing anything
    * ------------------------------------------------------------------
    _uagg_sync_count "`tmp'"
    local n_agg  = r(n_aggregates)
    local n_ctry = r(n_countries)
    local n_bad  = r(n_incomplete)
    local n_mem  = r(n_memberships)
    local n_mbr  = r(n_members)
    local d_agg  = r(declared_aggregates)
    local d_ctry = r(declared_countries)
    local d_mem  = r(declared_memberships)
    local stamp  "`r(synced_at)'"
    if (`n_agg' == 0 | `n_ctry' == 0) {
        di as error "sync(aggregates): the fetched file is not a country-aggregates store"
        di as text  "  (expected non-empty aggregates: and countries: blocks; got `n_agg' aggregates, `n_ctry' countries)"
        di as text  "  The installed copy was left untouched."
        exit 610
    }
    * Completeness: a store cut off mid-file still has both blocks. Every
    * record must carry its members:/memberships: line, and the parsed counts
    * must equal the totals the builder declares in _metadata.
    local why ""
    if (`n_bad' > 0) {
        local why "`n_bad' record(s) lack their members: or memberships: line"
    }
    else if (`d_agg' == . | `d_ctry' == . | `d_mem' == .) {
        local why "_metadata does not declare total_aggregates, total_countries and total_memberships"
    }
    else if (`n_agg' != `d_agg' | `n_ctry' != `d_ctry') {
        local why "parsed `n_agg' aggregates and `n_ctry' countries; _metadata declares `d_agg' and `d_ctry'"
    }
    else if (`n_mem' != `d_mem' | `n_mbr' != `d_mem') {
        local why "parsed `n_mem' country memberships and `n_mbr' aggregate members; _metadata declares `d_mem'"
    }
    if ("`why'" != "") {
        di as error "sync(aggregates): the fetched store is incomplete"
        di as text  "  (`why')"
        di as text  "  The installed copy was left untouched."
        exit 610
    }

    * ------------------------------------------------------------------
    * Replace the installed copy
    * ------------------------------------------------------------------
    local plusdir : sysdir PLUS
    local targetdir "`plusdir'_"
    capture mkdir "`targetdir'"
    local target "`targetdir'/`fname'"

    local previous = .
    capture confirm file "`target'"
    if (_rc == 0) {
        _uagg_sync_count "`target'"
        local previous = r(n_aggregates)
    }

    * quietly: on a first install copy prints "(file ... not found)", which
    * reads like a failure
    quietly copy "`tmp'" "`target'", replace

    di as text "sync(aggregates): " as result "`n_agg'" as text " aggregates, " ///
        as result "`n_ctry'" as text " countries (synced `stamp') -> `target'"
    if (`previous' != . & `previous' > `n_agg') {
        di as text "  WARNING: fewer aggregates than the replaced copy (`previous')"
    }

    return scalar total_aggregates    = `n_agg'
    return scalar total_countries     = `n_ctry'
    return scalar previous_aggregates = `previous'
    return local  target    "`target'"
    return local  source    "`src'"
    return local  synced_at "`stamp'"
end


*******************************************************************************
* Count the 2-space keys under aggregates: and countries:, check that every
* record carries its members:/memberships: line, count the codes on those
* lines, and read synced_at and the declared totals from _metadata. Mata, so
* values never pass through a macro expression.
*******************************************************************************

program define _uagg_sync_count, rclass
    version 14.0
    args fname
    mata: _uagg_sync_count_m(st_local("fname"))
    return scalar n_aggregates         = `_n_agg'
    return scalar n_countries          = `_n_ctry'
    return scalar n_incomplete         = `_n_bad'
    return scalar n_memberships        = `_n_mem'
    return scalar n_members            = `_n_mbr'
    return scalar declared_aggregates  = `_d_agg'
    return scalar declared_countries   = `_d_ctry'
    return scalar declared_memberships = `_d_mem'
    return local  synced_at            "`_stamp'"
end

capture mata: mata drop _uagg_sync_count_m()
capture mata: mata drop _uagg_sync_ncodes()

mata:

// Number of space-separated codes in a members:/memberships: value
real scalar _uagg_sync_ncodes(string scalar v)
{
    v = strtrim(v)
    if (v == "" | v == "''" | v == char(34) + char(34)) return(0)
    return(cols(tokens(v)))
}

void _uagg_sync_count_m(string scalar fname)
{
    real scalar   fh, n, section, nagg, nctry, nbad, nmem, nmbr
    real scalar   dagg, dctry, dmem, open, has
    string scalar line, t, stamp, want

    nagg = 0
    nctry = 0
    nbad = 0
    nmem = 0
    nmbr = 0
    dagg = .
    dctry = .
    dmem = .
    open = 0
    has = 0
    stamp = ""
    section = 0
    st_local("_n_agg", "0")
    st_local("_n_ctry", "0")
    st_local("_n_bad", "0")
    st_local("_n_mem", "0")
    st_local("_n_mbr", "0")
    st_local("_d_agg", ".")
    st_local("_d_ctry", ".")
    st_local("_d_mem", ".")
    st_local("_stamp", "")

    fh = _fopen(fname, "r")
    if (fh < 0) return

    while ((line = fget(fh)) != J(0, 0, "")) {
        n = strlen(line)
        if (n > 0 & substr(line, n, 1) == char(13)) line = substr(line, 1, n - 1)
        if (strtrim(line) == "") continue
        if (substr(line, 1, 1) != " ") {
            // a new top-level block closes the open record
            if (open & !has) nbad++
            open = 0
            t = strtrim(line)
            if (t == "_metadata:")       section = 3
            else if (t == "aggregates:") section = 1
            else if (t == "countries:")  section = 2
            else                         section = 0
            continue
        }
        t = strtrim(line)
        if (substr(line, 1, 2) == "  " & substr(line, 3, 1) != " ") {
            if ((section == 1 | section == 2) & strpos(t, ":") > 1) {
                if (open & !has) nbad++
                open = 1
                has = 0
                if (section == 1) nagg++
                else              nctry++
            }
            else if (section == 3) {
                if (substr(t, 1, 10) == "synced_at:") {
                    stamp = strtrim(substr(t, 11, .))
                    stamp = subinstr(stamp, "'", "")
                    stamp = subinstr(stamp, char(34), "")
                }
                else if (substr(t, 1, 17) == "total_aggregates:")  dagg  = strtoreal(strtrim(substr(t, 18, .)))
                else if (substr(t, 1, 16) == "total_countries:")   dctry = strtoreal(strtrim(substr(t, 17, .)))
                else if (substr(t, 1, 18) == "total_memberships:") dmem  = strtoreal(strtrim(substr(t, 19, .)))
            }
        }
        else if (open & substr(line, 1, 4) == "    " & substr(line, 5, 1) != " ") {
            want = (section == 1 ? "members:" : "memberships:")
            if (substr(t, 1, strlen(want)) == want) {
                has = 1
                if (section == 1) nmbr = nmbr + _uagg_sync_ncodes(substr(t, strlen(want) + 1, .))
                else              nmem = nmem + _uagg_sync_ncodes(substr(t, strlen(want) + 1, .))
            }
        }
    }
    fclose(fh)
    if (open & !has) nbad++

    st_local("_n_agg", strofreal(nagg))
    st_local("_n_ctry", strofreal(nctry))
    st_local("_n_bad", strofreal(nbad))
    st_local("_n_mem", strofreal(nmem))
    st_local("_n_mbr", strofreal(nmbr))
    st_local("_d_agg", strofreal(dagg))
    st_local("_d_ctry", strofreal(dctry))
    st_local("_d_mem", strofreal(dmem))
    st_local("_stamp", stamp)
}

end


*******************************************************************************
* Mata: the YAML writer and reader helpers, the XML reading, and the sync's
* parsers and writers (#225, PLAN_v3.0.1 §6). Texts hold double quotes,
* dollar signs, backslashes and backticks, which Stata macros cannot carry
* safely, so text is handled here. Mata functions in an ado-file are private
* to it, and the package manifest was full (100 files) when this was
* written, so
* _xmltoyaml_parse_lines.ado carries a copy of the shared helpers under its
* own prefix; DET-36 checks the two copies match.
*******************************************************************************

capture mata: mata drop _unicef_xml_readall()
capture mata: mata drop _unicef_xml_decode()
capture mata: mata drop _unicef_xml_attr()
capture mata: mata drop _unicef_xml_elements()
capture mata: mata drop _unicef_xml_text()
capture mata: mata drop _unicef_yaml_needsq()
capture mata: mata drop _unicef_yaml_scalar()
capture mata: mata drop _unicef_yaml_unscalar()
capture mata: mata drop _unicefdata_put_entry()
capture mata: mata drop _unicefdata_entries()
capture mata: mata drop _unicefdata_fcreate()
capture mata: mata drop _unicefdata_put()
capture mata: mata drop _unicefdata_xml2lines()
capture mata: mata drop _unicefdata_py2lines()
capture mata: mata drop _unicefdata_put_header()
capture mata: mata drop _unicefdata_write_df()
capture mata: mata drop _unicefdata_write_cl()
capture mata: mata drop _unicefdata_write_cls()
capture mata: mata drop _unicefdata_cl_name()
capture mata: mata drop _unicefdata_write_ind()
capture mata: mata drop _unicefdata_count_blocks()

mata:

// ---- BEGIN shared YAML and XML helpers ----
// One writer helper and one reader helper for the YAML the Stata code writes
// by hand (PLAN_v3.0.1 §6, #225), and the XML reading they rely on.

// The whole file as one string.
string scalar _unicef_xml_readall(string scalar fn)
{
    real scalar   fh
    string scalar s, chunk

    fh = fopen(fn, "r")
    s  = ""
    while ((chunk = fread(fh, 1048576)) != J(0, 0, "")) s = s + chunk
    fclose(fh)
    return(s)
}

// XML character references to text, in one pass from the left (so "&amp;lt;"
// gives "&lt;", as an XML parser does). Unknown references stay as they are.
string scalar _unicef_xml_decode(string scalar s)
{
    real scalar   p, q, cp, k, d
    string scalar out, rest, ent, rep

    out  = ""
    rest = s
    while ((p = strpos(rest, "&")) > 0) {
        out  = out + substr(rest, 1, p - 1)
        rest = substr(rest, p, .)
        q    = strpos(rest, ";")
        rep  = ""
        if (q > 2 & q <= 12) {
            ent = substr(rest, 2, q - 2)
            if      (ent == "lt")   rep = "<"
            else if (ent == "gt")   rep = ">"
            else if (ent == "amp")  rep = "&"
            else if (ent == "quot") rep = char(34)
            else if (ent == "apos") rep = "'"
            else if (substr(ent, 1, 2) == "#x" | substr(ent, 1, 2) == "#X") {
                cp = 0
                for (k = 3; k <= strlen(ent); k++) {
                    d = strpos("0123456789abcdef", strlower(substr(ent, k, 1))) - 1
                    if (d < 0) {
                        cp = 0
                        break
                    }
                    cp = cp * 16 + d
                }
                if (cp > 0) rep = uchar(cp)
            }
            else if (substr(ent, 1, 1) == "#") {
                cp = strtoreal(substr(ent, 2, .))
                if (cp < . & cp > 0) rep = uchar(cp)
            }
        }
        if (rep != "") {
            out  = out + rep
            rest = substr(rest, q + 1, .)
        }
        else {
            out  = out + "&"
            rest = substr(rest, 2, .)
        }
    }
    return(out + rest)
}

// The value of attribute a in the start-tag text t ("" when absent).
string scalar _unicef_xml_attr(string scalar t, string scalar a)
{
    real scalar   p, q
    string scalar rest

    p = strpos(" " + t, " " + a + "=" + char(34))
    if (p == 0) return("")
    rest = substr(t, p + strlen(a) + 2, .)
    q    = strpos(rest, char(34))
    if (q == 0) return("")
    return(_unicef_xml_decode(substr(rest, 1, q - 1)))
}

// The elements <tag ...> in s: for each, its text from just after the tag
// name to its end tag (or to the next <tag, or the end): the attributes, ">"
// and the content. "<str:Code" does not match "<str:Codelist".
string colvector _unicef_xml_elements(string scalar s, string scalar tag)
{
    string colvector E
    string scalar    open, rest, nx, c
    real scalar      p, q, k

    open = "<" + tag
    E    = J(0, 1, "")
    rest = s
    p    = strpos(rest, open)
    while (p > 0) {
        rest = substr(rest, p + strlen(open), .)
        q    = strpos(rest, open)
        nx   = substr(rest, 1, 1)
        if (nx == " " | nx == ">" | nx == "/" | nx == char(9) | nx == char(10) | nx == char(13)) {
            c = (q > 0 ? substr(rest, 1, q - 1) : rest)
            k = strpos(c, "</" + tag + ">")
            if (k > 0) c = substr(c, 1, k - 1)
            E = E \ c
        }
        p = q
    }
    return(E)
}

// An element's text for its child <elem> by Python's rule (get_text_en in
// unicefdata_xml2yaml.py): the first non-empty English text, else the first
// non-empty Latin-script one, else "". Line ends as an XML parser reads
// them, references decoded, trimmed as Python's strip(), the known source
// typo corrected (_LABEL_CORRECTIONS).
string scalar _unicef_xml_text(string scalar s, string scalar elem)
{
    real scalar   p, q
    string scalar open, close, rest, attrs, nx, tx, found, latin

    open  = "<" + elem
    close = "</" + elem + ">"
    found = ""
    latin = ""
    rest  = s
    while ((p = strpos(rest, open)) > 0) {
        rest = substr(rest, p + strlen(open), .)
        nx   = substr(rest, 1, 1)
        if (nx != " " & nx != ">") continue
        q = strpos(rest, ">")
        if (q == 0) break
        attrs = substr(rest, 1, q - 1)
        rest  = substr(rest, q + 1, .)
        if (substr(attrs, -1, 1) == "/") continue
        q = strpos(rest, close)
        if (q == 0) break
        tx   = substr(rest, 1, q - 1)
        rest = substr(rest, q + strlen(close), .)
        tx = subinstr(subinstr(tx, char(13) + char(10), char(10)), char(13), char(10))
        tx = ustrtrim(_unicef_xml_decode(tx))
        if (tx == "") continue
        if (_unicef_xml_attr(attrs, "xml:lang") == "en") {
            found = tx
            break
        }
        if (latin == "" & !ustrregexm(tx, "[\x{0600}-\x{06FF}\x{0400}-\x{04FF}\x{4E00}-\x{9FFF}]")) {
            latin = tx
        }
    }
    if (found == "") found = latin
    if (found == "SDS Susceptiblity") found = "SDS Susceptibility"
    return(found)
}

// 1 when plain YAML would not read v back as the same string: empty; space
// at either end; a line end, tab or other control character; a first
// character YAML reserves; ": " or " #" inside, or ":" at the end; a null,
// boolean, number, date or other special word in YAML 1.1 or 1.2. Y and N
// stay plain, as PyYAML reads them.
real scalar _unicef_yaml_needsq(string scalar v)
{
    string scalar lv

    if (v == "") return(1)
    if (ustrtrim(v) != v) return(1)
    if (ustrregexm(v, "[\x{0}-\x{1F}\x{7F}]")) return(1)
    if (strpos("-?:,[]{}#&*!|>'%@" + char(34) + char(96), substr(v, 1, 1))) return(1)
    if (strpos(v, ": ") | strpos(v, " #") | substr(v, -1, 1) == ":") return(1)
    lv = strlower(v)
    if (anyof(("null", "~", "true", "false", "yes", "no", "on", "off", "=", "<<"), lv)) return(1)
    if (ustrregexm(v, "^[-+]?(\.[0-9]+|[0-9][0-9_]*(\.[0-9_]*)?)([eE][-+]?[0-9]+)?$")) return(1)
    if (ustrregexm(v, "^[-+]?0[xXoObB][0-9a-fA-F_]+$")) return(1)
    if (ustrregexm(v, "^[-+]?[0-9][0-9_]*(:[0-5]?[0-9])+(\.[0-9_]*)?$")) return(1)
    if (ustrregexm(lv, "^[-+]?\.(inf|nan)$")) return(1)
    if (ustrregexm(v, "^[0-9]{4}-[0-9]{1,2}-[0-9]{1,2}")) return(1)
    return(0)
}

// THE WRITER HELPER: v as a YAML scalar. A line end becomes a space and a
// carriage return is dropped, as escape_yaml_string does. always = 1 quotes
// it in any case (names, descriptions, versions, stamps: the fields the
// Python parser always quotes); always = 0 quotes it only when plain YAML
// would misread it (ids, codes, agency, urls). Quoting is single quotes
// with ' doubled, YAML's one escape there.
string scalar _unicef_yaml_scalar(string scalar v0, real scalar always)
{
    string scalar v

    v = subinstr(subinstr(v0, char(10), " "), char(13), "")
    if (always | _unicef_yaml_needsq(v)) return("'" + subinstr(v, "'", "''") + "'")
    return(v)
}

// THE READER HELPER: undoes _unicef_yaml_scalar, and reads what the Python
// parser writes. 'single' gives single with '' read as '; "double" gives
// double with \" \\ \n \t \/ read; anything else is returned trimmed, as
// written: a plain null is the text null (the Python parser writes codes
// unquoted, and the writer writes an empty value as '').
string scalar _unicef_yaml_unscalar(string scalar v0)
{
    real scalar   n, k
    string scalar v, out, c

    v = strtrim(v0)
    n = strlen(v)
    if (n >= 2 & substr(v, 1, 1) == "'" & substr(v, -1, 1) == "'") {
        return(subinstr(substr(v, 2, n - 2), "''", "'"))
    }
    if (n >= 2 & substr(v, 1, 1) == char(34) & substr(v, -1, 1) == char(34)) {
        v   = substr(v, 2, n - 2)
        out = ""
        for (k = 1; k <= strlen(v); k++) {
            c = substr(v, k, 1)
            if (c == char(92) & k < strlen(v)) {
                k++
                c = substr(v, k, 1)
                if      (c == "n") c = char(10)
                else if (c == "t") c = char(9)
            }
            out = out + c
        }
        return(out)
    }
    return(v)
}

// ---- END shared YAML and XML helpers ----

// ---- The sync's parsers and writers (unicefdata_sync.ado only) ----
// Each step's parser, Stata (_unicefdata_xml2lines) or Python
// (_unicefdata_py2lines), writes entry lines: id, version, name, description,
// parent, separated by char(31), the text raw (no YAML quoting) with line
// ends turned to spaces. One writer per file builds the YAML from them with
// _unicef_yaml_scalar, so the two parsers give one file. Every file ends its
// lines with LF.

// One entry line from its fields.
void _unicefdata_put_entry(real scalar fh, string rowvector f)
{
    real scalar   k
    string scalar s, v

    s = ""
    for (k = 1; k <= cols(f); k++) {
        v = subinstr(subinstr(f[k], char(10), " "), char(13), "")
        s = s + (k > 1 ? char(31) : "") + v
    }
    fwrite(fh, s + char(10))
}

// The entry lines of a file, as an n x 5 matrix.
string matrix _unicefdata_entries(string scalar linesfile)
{
    string colvector L
    string matrix    M
    string scalar    rest
    real scalar      i, k, p

    L = cat(linesfile)
    M = J(rows(L), 5, "")
    for (i = 1; i <= rows(L); i++) {
        rest = L[i]
        for (k = 1; k <= 4; k++) {
            p = strpos(rest, char(31))
            if (p == 0) break
            M[i, k] = substr(rest, 1, p - 1)
            rest    = substr(rest, p + 1, .)
        }
        M[i, k] = rest
    }
    return(M)
}

// A file opened for writing, replacing any.
real scalar _unicefdata_fcreate(string scalar fn)
{
    if (fileexists(fn)) unlink(fn)
    return(fopen(fn, "w"))
}

void _unicefdata_put(real scalar fh, string scalar s)
{
    fwrite(fh, s + char(10))
}

// The Stata parser: the <tag> elements of an SDMX structure file (Dataflow
// or Code) to entry lines: the id and version attributes, the name (the id
// when it has none), the description, the parent code. Returns the number
// written.
real scalar _unicefdata_xml2lines(string scalar xmlfile, string scalar tag,
    string scalar linesfile)
{
    string colvector E
    string scalar    e, head, id, nm, ds, parent
    real scalar      fh, i, n, q

    E  = _unicef_xml_elements(_unicef_xml_readall(xmlfile), tag)
    fh = _unicefdata_fcreate(linesfile)
    n  = 0
    for (i = 1; i <= rows(E); i++) {
        e = E[i]
        q = strpos(e, ">")
        if (q == 0) continue
        head = substr(e, 1, q - 1)
        id   = _unicef_xml_attr(head, "id")
        if (id == "") continue
        nm = _unicef_xml_text(e, "com:Name")
        if (nm == "") nm = id
        ds = _unicef_xml_text(e, "com:Description")
        parent = ""
        q = strpos(e, "<str:Parent>")
        if (q > 0) {
            parent = substr(e, q + 12, .)
            parent = _unicef_xml_attr(substr(parent, 1, strpos(parent, ">")), "id")
        }
        _unicefdata_put_entry(fh, (id, _unicef_xml_attr(head, "version"), nm, ds, parent))
        n++
    }
    fclose(fh)
    return(n)
}

// The Python parser's file (unicefdata_xml2yaml.py: one block per item,
// keyed by its code) to the same entry lines, each value read back with
// _unicef_yaml_unscalar. Returns the number written.
real scalar _unicefdata_py2lines(string scalar pyfile, string scalar linesfile)
{
    string colvector L
    string rowvector f
    string scalar    l
    real scalar      fh, i, n, k
    string rowvector keys

    keys = ("    code: ", "    version: ", "    name: ", "    description: ", "    parent: ")
    L  = cat(pyfile)
    fh = _unicefdata_fcreate(linesfile)
    n  = 0
    f  = J(1, 5, "")
    for (i = 1; i <= rows(L) + 1; i++) {
        l = (i <= rows(L) ? L[i] : "")
        if (substr(l, -1, 1) == char(13)) l = substr(l, 1, strlen(l) - 1)
        // a new item, or the end, writes the one before
        if ((substr(l, 1, 10) == keys[1] | i > rows(L)) & f[1] != "") {
            if (f[3] == "") f[3] = f[1]
            _unicefdata_put_entry(fh, f)
            n++
            f = J(1, 5, "")
        }
        for (k = 1; k <= 5; k++) {
            if (substr(l, 1, strlen(keys[k])) == keys[k]) {
                f[k] = _unicef_yaml_unscalar(substr(l, strlen(keys[k]) + 1, .))
                break
            }
        }
    }
    fclose(fh)
    return(n)
}

// The _metadata: header every sync file starts with.
void _unicefdata_put_header(real scalar fh, string scalar ver, string scalar stamp,
    string scalar source, string scalar agency, string scalar ctype)
{
    _unicefdata_put(fh, "_metadata:")
    _unicefdata_put(fh, "  platform: Stata")
    _unicefdata_put(fh, "  version: " + _unicef_yaml_scalar(ver, 1))
    _unicefdata_put(fh, "  synced_at: " + _unicef_yaml_scalar(stamp, 1))
    _unicefdata_put(fh, "  source: " + _unicef_yaml_scalar(source, 0))
    _unicefdata_put(fh, "  agency: " + _unicef_yaml_scalar(agency, 0))
    _unicefdata_put(fh, "  content_type: " + ctype)
}

// _unicefdata_dataflows.yaml. Returns the number of dataflows.
real scalar _unicefdata_write_df(string scalar linesfile, string scalar outfile,
    string scalar ver, string scalar stamp, string scalar url, string scalar agency)
{
    string matrix M
    string scalar id, ag
    real scalar   fh, i

    M  = _unicefdata_entries(linesfile)
    ag = _unicef_yaml_scalar(agency, 0)
    fh = _unicefdata_fcreate(outfile)
    _unicefdata_put_header(fh, ver, stamp, url, agency, "dataflows")
    _unicefdata_put(fh, "  total_dataflows: " + strofreal(rows(M)))
    _unicefdata_put(fh, "dataflows:")
    for (i = 1; i <= rows(M); i++) {
        id = _unicef_yaml_scalar(M[i, 1], 0)
        _unicefdata_put(fh, "  " + id + ":")
        _unicefdata_put(fh, "    id: " + id)
        _unicefdata_put(fh, "    name: " + _unicef_yaml_scalar(M[i, 3], 1))
        _unicefdata_put(fh, "    agency: " + ag)
        _unicefdata_put(fh, "    version: " + _unicef_yaml_scalar(M[i, 2], 1))
        _unicefdata_put(fh, "    description: " + (M[i, 4] == "" ? "null" : _unicef_yaml_scalar(M[i, 4], 1)))
        _unicefdata_put(fh, "    dimensions: null")
        _unicefdata_put(fh, "    indicators: null")
        _unicefdata_put(fh, "    last_updated: " + _unicef_yaml_scalar(stamp, 1))
    }
    fclose(fh)
    return(rows(M))
}

// _unicefdata_codelists.yaml: the codelists named in idlist, each read
// from the entry lines in the caller's local lines_<id>.
real scalar _unicefdata_write_cl(string scalar outfile, string scalar ver,
    string scalar stamp, string scalar source, string scalar agency,
    string scalar idlist)
{
    string rowvector ids
    pointer(string matrix) rowvector P
    string scalar    ag
    real scalar      fh, i, j

    ids = tokens(idlist)
    P   = J(1, cols(ids), NULL)
    for (j = 1; j <= cols(ids); j++) P[j] = &(_unicefdata_entries(st_local("lines_" + ids[j])))
    ag = _unicef_yaml_scalar(agency, 0)
    fh = _unicefdata_fcreate(outfile)
    _unicefdata_put_header(fh, ver, stamp, source, agency, "codelists")
    _unicefdata_put(fh, "  total_codelists: " + strofreal(cols(ids)))
    _unicefdata_put(fh, "  codes_per_list:")
    for (j = 1; j <= cols(ids); j++) {
        _unicefdata_put(fh, "    " + _unicef_yaml_scalar(ids[j], 0) + ": " + strofreal(rows(*P[j])))
    }
    _unicefdata_put(fh, "codelists:")
    for (j = 1; j <= cols(ids); j++) {
        _unicefdata_put(fh, "  " + _unicef_yaml_scalar(ids[j], 0) + ":")
        _unicefdata_put(fh, "    id: " + _unicef_yaml_scalar(ids[j], 0))
        _unicefdata_put(fh, "    agency: " + ag)
        _unicefdata_put(fh, "    version: latest")
        _unicefdata_put(fh, "    codes:")
        for (i = 1; i <= rows(*P[j]); i++) {
            _unicefdata_put(fh, "      " + _unicef_yaml_scalar((*P[j])[i, 1], 0) + ": " +
                _unicef_yaml_scalar((*P[j])[i, 3], 1))
        }
    }
    fclose(fh)
    return(cols(ids))
}

// The countries or regions file (one codelist). Returns the number of codes.
real scalar _unicefdata_write_cls(string scalar linesfile, string scalar outfile,
    string scalar ver, string scalar stamp, string scalar url, string scalar agency,
    string scalar ctype, string scalar clid, string scalar clname)
{
    string matrix M
    real scalar   fh, i

    M  = _unicefdata_entries(linesfile)
    fh = _unicefdata_fcreate(outfile)
    _unicefdata_put_header(fh, ver, stamp, url, agency, ctype)
    _unicefdata_put(fh, "  total_" + ctype + ": " + strofreal(rows(M)))
    _unicefdata_put(fh, "  codelist_id: " + _unicef_yaml_scalar(clid, 0))
    _unicefdata_put(fh, "  codelist_name: " + _unicef_yaml_scalar(clname, 1))
    _unicefdata_put(fh, ctype + ":")
    for (i = 1; i <= rows(M); i++) {
        _unicefdata_put(fh, "  " + _unicef_yaml_scalar(M[i, 1], 0) + ": " + _unicef_yaml_scalar(M[i, 3], 1))
    }
    fclose(fh)
    return(rows(M))
}

// A codelist's own name (the Codelist element's, not its codes'), by the
// rule of _unicef_xml_text.
string scalar _unicefdata_cl_name(string scalar xmlfile)
{
    string colvector E
    string scalar    c
    real scalar      q

    E = _unicef_xml_elements(_unicef_xml_readall(xmlfile), "str:Codelist")
    if (rows(E) == 0) return("")
    c = E[1]
    q = strpos(c, "<str:Code ")
    if (q > 0) c = substr(c, 1, q - 1)
    return(_unicef_xml_text(c, "com:Name"))
}

// _unicefdata_indicators.yaml: one block per indicator keyed by its code, in
// the order and with the fields of unicefdata_xml2yaml.py (code, name,
// description, urn, parent). Returns the number of indicators.
real scalar _unicefdata_write_ind(string scalar linesfile, string scalar outfile,
    string scalar ver, string scalar stamp, string scalar url, string scalar agency)
{
    string matrix M
    string scalar id
    real scalar   fh, i

    M  = _unicefdata_entries(linesfile)
    fh = _unicefdata_fcreate(outfile)
    _unicefdata_put_header(fh, ver, stamp, url, agency, "indicators")
    _unicefdata_put(fh, "  total_indicators: " + strofreal(rows(M)))
    _unicefdata_put(fh, "indicators:")
    for (i = 1; i <= rows(M); i++) {
        id = _unicef_yaml_scalar(M[i, 1], 0)
        _unicefdata_put(fh, "  " + id + ":")
        _unicefdata_put(fh, "    code: " + id)
        _unicefdata_put(fh, "    name: " + _unicef_yaml_scalar(M[i, 3], 1))
        _unicefdata_put(fh, "    description: " + _unicef_yaml_scalar(M[i, 4], 1))
        _unicefdata_put(fh, "    urn: urn:sdmx:org.sdmx.infomodel.codelist.Code=UNICEF:CL_UNICEF_INDICATOR(1.0)." + M[i, 1])
        if (M[i, 5] != "") _unicefdata_put(fh, "    parent: " + _unicef_yaml_scalar(M[i, 5], 0))
    }
    fclose(fh)
    return(rows(M))
}

// The blocks in a cached indicator-metadata file: lines "  KEY:" at two
// spaces, less the header's. Counted here: a line held in a Stata macro
// breaks on text that ends in a double quote.
real scalar _unicefdata_count_blocks(string scalar fn)
{
    string colvector L

    L = cat(fn)
    L = subinstr(L, char(13), "")
    return(sum(strmatch(L, "  *:") :& !strmatch(L, "    *")))
}

end
