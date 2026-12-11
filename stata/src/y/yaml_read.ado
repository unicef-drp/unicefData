*******************************************************************************
* yaml_read
*! v 3.0.1   09Dec2026               by Joao Pedro Azevedo (UNICEF)
* Read YAML file into Stata (dataset by default, or frame)
* v3.0.1: a quoted value (or list item) that does not close on its line runs
*         on to the closing quote: every line up to it is text, folded as
*         YAML folds it, and the quotes are stripped. A continuation line
*         with a colon used to start a new key, cutting the value (#61). A
*         quote that never closes, or is cut off by a line no deeper than
*         its key, is kept as written, as before.
* v3.0.0: fastread returns the canonical layout (key value level parent
*         type) and the same rows: _yaml_fastread is a Mata port of the
*         parser below. It accepts rawkeys and returns r(max_level).
*         cache(): a hit returned no rows (the storage set-up emptied it);
*         it now returns the cached rows and the r() of the read that
*         filled the cache, and the cache key includes the row options.
* v2.1.0: reads back what yaml write 2.1.0 writes. (1) Inside single quotes a
*         doubled quote is one quote ('it''s' is it's); (2) a quoted empty
*         value ('' or "") is a string, not a parent; (3) a line opening with
*         a single-quoted key ('a: b': v) is split after the closing quote;
*         (4) a quoted | or [ is text; (5) rawkeys keeps keys as written;
*         (6) the canonical parser trims, tests and splits each line in Mata
*         and never expands it, so a backtick or a double quote followed by
*         a single quote no longer fails the read with r(132) (#42).
* v1.9.2: Strip quotes from list item values in canonical parser (parity with Mata bulk)
* v1.9.1: Fix parent_stack contamination for sibling keys; add source_org to indicators preset
* v1.9.0: INDICATORS preset for wbopendata/unicefdata indicator metadata
* v1.8.0: collapse fields() and maxlevel() options for selective columns
* v1.7.0: Mata bulk-load (BULK), collapsed wide-format output (COLLAPSE)
* v1.6.0: Mata st_sstore for embedded quote safety, strL option,
*         block scalar support in canonical parser, continuation lines
*******************************************************************************

program define yaml_read, rclass
    version 14.0
    
    syntax using/ [, Locals Scalars FRAME(string) Prefix(string) Replace Verbose ///
        FASTREAD FIELDS(string) LISTKEYS(string) CACHE(string) ///
        TARGETS(string) EARLYEXIT STREAM BLOCKSCALARS INDEX(string) STRL ///
        BULK COLLAPSE COLFIELDS(string) MAXLEVEL(integer 0) INDICATORS RAWKEYS]
    
    * INDICATORS preset: auto-set bulk, collapse, and default colfields
    if ("`indicators'" != "") {
        local bulk "bulk"
        local collapse "collapse"
        * Use standard indicator metadata fields if colfields not specified
        if ("`colfields'" == "") {
            local colfields "code;name;source_id;source_name;description;unit;topic_ids;topic_names;source_org;note;limited_data"
        }
    }
    
    * Validate option combinations
    if ("`fastread'" != "" & ("`locals'" != "" | "`scalars'" != "")) {
        di as err "fastread is not compatible with locals/scalars"
        exit 198
    }
    if ("`listkeys'" != "" & "`fastread'" == "") {
        di as err "listkeys() requires fastread"
        exit 198
    }
    if ("`targets'" != "" & "`fastread'" != "") {
        di as err "targets() is not supported with fastread"
        exit 198
    }
    if ("`stream'" != "" & "`fastread'" != "") {
        di as err "stream is not supported with fastread"
        exit 198
    }
    if ("`index'" != "" & "`fastread'" != "") {
        di as err "index() is not supported with fastread"
        exit 198
    }
    if ("`earlyexit'" != "" & "`targets'" == "") {
        di as err "earlyexit requires targets()"
        exit 198
    }
    if ("`bulk'" != "" & "`fastread'" != "") {
        di as err "bulk is not compatible with fastread"
        exit 198
    }
    if ("`bulk'" != "" & ("`locals'" != "" | "`scalars'" != "")) {
        di as err "bulk is not compatible with locals/scalars"
        exit 198
    }
    if ("`collapse'" != "" & "`fastread'" != "") {
        di as err "collapse is not compatible with fastread"
        exit 198
    }
    * rawkeys keeps keys as written (no folding of space, - and . to _), so
    * they are not valid macro or scalar names, and a cache holds one form.
    if ("`rawkeys'" != "" & ("`locals'" != "" | "`scalars'" != "")) {
        di as err "rawkeys is not compatible with locals/scalars"
        exit 198
    }
    if ("`rawkeys'" != "" & "`cache'" != "") {
        di as err "rawkeys is not compatible with cache()"
        exit 198
    }
    if ("`collapse'" != "" & ("`locals'" != "" | "`scalars'" != "")) {
        di as err "collapse is not compatible with locals/scalars"
        exit 198
    }
    if ("`colfields'" != "" & "`collapse'" == "") {
        di as err "colfields() requires collapse"
        exit 198
    }
    if (`maxlevel' > 0 & "`collapse'" == "") {
        di as err "maxlevel() requires collapse"
        exit 198
    }
    if ("`colfields'" != "") {
        local colfields_trim = strtrim(subinstr("`colfields'", ";", " ", .))
        if ("`colfields_trim'" == "") {
            di as err "colfields() must include at least one field name"
            exit 198
        }
    }
    if (`maxlevel' < 0) {
        di as err "maxlevel() must be >= 0 (0 = no limit)"
        exit 198
    }
    if ("`fields'" != "") {
        local fields_trim = strtrim(subinstr("`fields'", ";", " ", .))
        if ("`fields_trim'" == "") {
            di as err "fields() must include at least one key"
            exit 198
        }
    }
    if ("`listkeys'" != "") {
        local list_trim = strtrim(subinstr("`listkeys'", ";", " ", .))
        if ("`list_trim'" == "") {
            di as err "listkeys() must include at least one key"
            exit 198
        }
    }
    if ("`index'" != "") {
        if (`c(stata_version)' < 16) {
            di as err "index() option requires Stata 16 or later"
            exit 198
        }
    }

    * Set default prefix
    if ("`prefix'" == "") {
        local prefix "yaml_"
    }
    
    * Check file exists
    confirm file "`using'"

    * Readability + empty-file check
    tempname fh_check
    capture file open `fh_check' using "`using'", read text
    if (_rc != 0) {
        di as err "YAML file not readable: `using'"
        exit 603
    }
    file read `fh_check' line
    if (r(eof) == 1) {
        file close `fh_check'
        di as err "YAML file is empty: `using'"
        exit 198
    }
    file close `fh_check'

    * Parse cache() option (Stata 16+)
    local cache_frame ""
    if ("`cache'" != "") {
        if (`c(stata_version)' < 16) {
            di as err "cache() option requires Stata 16 or later"
            exit 198
        }
        if (strpos("`cache'", "frame=") == 1) {
            local cache_frame = substr("`cache'", 7, .)
        }
        else {
            local cache_frame "`cache'"
        }
        if (substr("`cache_frame'", 1, 5) != "yaml_") {
            local cache_frame "yaml_`cache_frame'"
        }
    }

    * Parse index() option (Stata 16+)
    local index_frame ""
    if ("`index'" != "") {
        if (strpos("`index'", "frame=") == 1) {
            local index_frame = substr("`index'", 7, .)
        }
        else {
            local index_frame "`index'"
        }
        if (substr("`index_frame'", 1, 5) != "yaml_") {
            local index_frame "yaml_`index_frame'"
        }
    }

    * If frame specified, add yaml_ prefix if not present
    if ("`frame'" != "") {
        * Check Stata version for frames support
        if (`c(stata_version)' < 16) {
            di as err "frame() option requires Stata 16 or later"
            exit 198
        }
        if (substr("`frame'", 1, 5) != "yaml_") {
            local frame "yaml_`frame'"
        }
    }
    
    * Compute file checksum if caching
    local file_hash ""
    if ("`cache_frame'" != "") {
        capture checksum "`using'"
        if (_rc != 0) {
            di as err "checksum failed for: `using'"
            exit 198
        }
        local file_hash = r(checksum)
    }

    * Cache hit? (Stata 16+) The cache holds one read: the same file
    * (checksum), the same parser and the same options that change the rows.
    * A read that sets locals, scalars or targets always parses, and so does
    * bulk (its cache is written, not read). Until 3.0.0 the storage set-up
    * below then emptied what a hit had loaded, and the options were not
    * part of the cache key.
    local cache_hit = 0
    local skip_parse = 0
    local yaml_mode = cond("`fastread'" != "", "fastread", "canonical")
    local cache_opts `"`fields'|`listkeys'|`blockscalars'|`strl'|`collapse'|`colfields'|`maxlevel'"'
    local use_frame = ("`frame'" != "")
    if ("`cache_frame'" != "" & "`locals'`scalars'`targets'`bulk'" == "") {
        capture frame `cache_frame': count
        if (_rc == 0 & r(N) > 0) {
            capture frame `cache_frame': local cache_hash : char _dta[yaml_checksum]
            capture frame `cache_frame': local cache_mode : char _dta[yaml_mode]
            capture frame `cache_frame': local cache_o : char _dta[yaml_opts]
            if ("`cache_hash'" == "`file_hash'" & "`cache_mode'" == "`yaml_mode'" & `"`cache_o'"' == `"`cache_opts'"') {
                if (!`use_frame' & "`replace'" == "" & _N > 0) {
                    di as err "Data in memory would be lost. Use 'replace' option."
                    exit 4
                }
                frame `cache_frame' {
                    local cache_nk : char _dta[yaml_n_keys]
                    local cache_ml : char _dta[yaml_max_level]
                }
                if ("`frame'" != "") {
                    if ("`frame'" != "`cache_frame'") {
                        capture frame drop `frame'
                        frame copy `cache_frame' `frame', replace
                    }
                    return local frame "`frame'"
                }
                else {
                    tempfile cache_tmp
                    frame `cache_frame' {
                        quietly save `cache_tmp', replace
                    }
                    quietly use `cache_tmp', clear
                }
                local cache_hit = 1
                local skip_parse = 1
            }
        }
    }

    * Initialize
    local n_keys = 0
    local max_level = 0
    
    if ("`verbose'" != "") {
        di as text "Reading YAML file: " as result "`using'"
        if ("`frame'" != "") {
            di as text "Loading into frame: " as result "`frame'"
        }
        else {
            di as text "Loading into current dataset"
        }
    }
    
    * Determine value storage type
    local val_type = cond("`strl'" != "", "strL", "str2000")

    * Prepare storage location (not on a cache hit: the data is loaded)
    if (`skip_parse' == 1) {
        * nothing to set up
    }
    else if ("`frame'" != "") {
        * Load into frame (explicit request)
        capture frame drop `frame'
        frame create `frame'
        frame `frame' {
            quietly {
                gen str244 key = ""
                gen `val_type' value = ""
                gen int level = .
                gen str244 parent = ""
                gen str32 type = ""
            }
            * Set characteristic to track YAML source
            char _dta[yaml_source] "`using'"
        }
        local use_frame = 1
    }
    else {
        * Load into current dataset (default)
        if ("`replace'" == "") {
            if (_N > 0) {
                di as err "Data in memory would be lost. Use 'replace' option."
                exit 4
            }
        }
        clear
        quietly {
            gen str244 key = ""
            gen `val_type' value = ""
            gen int level = .
            gen str244 parent = ""
            gen str32 type = ""
        }
        * Set characteristic to track YAML source
        char _dta[yaml_source] "`using'"
        local use_frame = 0
    }

    * Bulk (Mata) path (opt-in)
    if ("`bulk'" != "" & `skip_parse' == 0) {
        if (`use_frame' == 1) {
            frame `frame' {
                _yaml_mataread using "`using'", `blockscalars' `rawkeys'
            }
        }
        else {
            _yaml_mataread using "`using'", `blockscalars' `rawkeys'
        }

        * Post-process: clean up and label
        if (`use_frame' == 1) {
            frame `frame' {
                qui drop if key == ""
                qui compress
                label variable key "YAML key name"
                label variable value "YAML value"
                label variable level "Nesting level (1=root)"
                label variable parent "Parent key"
                label variable type "Value type"
                if ("`collapse'" != "") {
                    _yaml_collapse, fields(`colfields') maxlevel(`maxlevel')
                }
            }
        }
        else {
            qui drop if key == ""
            qui compress
            label variable key "YAML key name"
            label variable value "YAML value"
            label variable level "Nesting level (1=root)"
            label variable parent "Parent key"
            label variable type "Value type"
            if ("`collapse'" != "") {
                _yaml_collapse, fields(`colfields') maxlevel(`maxlevel')
            }
        }

        * Cache bulk results if requested
        if ("`cache_frame'" != "") {
            if (`use_frame' == 1) {
                if ("`frame'" != "`cache_frame'") {
                    capture frame drop `cache_frame'
                    frame copy `frame' `cache_frame', replace
                }
            }
            else {
                capture frame drop `cache_frame'
                frame put *, into(`cache_frame')
            }
            frame `cache_frame' {
                char _dta[yaml_source] "`using'"
                char _dta[yaml_checksum] "`file_hash'"
                char _dta[yaml_mode] "bulk"
            }
        }

        return local filename "`using'"
        return local yaml_mode "bulk"
        return scalar cache_hit = 0
        exit 0
    }

    * Fast-read path (opt-in): the canonical parser, in Mata. It returns the
    * same layout and rows (fields() as below; listkeys() keeps list items
    * only under the named lists).
    if ("`fastread'" != "" & `skip_parse' == 0) {
        if (`use_frame' == 1) {
            frame `frame' {
                _yaml_fastread using "`using'", fields("`fields'") listkeys("`listkeys'") `blockscalars' `rawkeys'
                local n_keys = r(n_keys)
                local max_level = r(max_level)
                qui drop if key == ""
                qui compress
                label variable key "YAML key name"
                label variable value "YAML value"
                label variable level "Nesting level (1=root)"
                label variable parent "Parent key"
                label variable type "Value type"
            }
            return local frame "`frame'"
        }
        else {
            _yaml_fastread using "`using'", fields("`fields'") listkeys("`listkeys'") `blockscalars' `rawkeys'
            local n_keys = r(n_keys)
            local max_level = r(max_level)
            qui drop if key == ""
            qui compress
            label variable key "YAML key name"
            label variable value "YAML value"
            label variable level "Nesting level (1=root)"
            label variable parent "Parent key"
            label variable type "Value type"
        }

        * Cache fastread results if requested
        if ("`cache_frame'" != "") {
            if (`use_frame' == 1) {
                if ("`frame'" != "`cache_frame'") {
                    capture frame drop `cache_frame'
                    frame copy `frame' `cache_frame', replace
                }
            }
            else {
                capture frame drop `cache_frame'
                frame put *, into(`cache_frame')
            }
            frame `cache_frame' {
                char _dta[yaml_source] "`using'"
                char _dta[yaml_checksum] "`file_hash'"
                char _dta[yaml_mode] "fastread"
                char _dta[yaml_opts] `"`cache_opts'"'
                char _dta[yaml_n_keys] "`n_keys'"
                char _dta[yaml_max_level] "`max_level'"
            }
        }

        return local filename "`using'"
        return local yaml_mode "fastread"
        return scalar cache_hit = 0
        return scalar n_keys = `n_keys'
        return scalar max_level = `max_level'
        exit 0
    }

    * Fast-read cache hit (skip parse): the rows and the counts of the read
    * that filled the cache
    if ("`fastread'" != "" & `skip_parse' == 1) {
        if (`use_frame' == 1) return local frame "`frame'"
        return local filename "`using'"
        return local yaml_mode "fastread"
        return scalar cache_hit = 1
        return scalar n_keys = `cache_nk'
        return scalar max_level = `cache_ml'
        exit 0
    }

    * Early-exit targets (canonical)
    local earlyexit_on = ("`earlyexit'" != "" | "`targets'" != "")
    local n_targets = 0
    if ("`targets'" != "") {
        local targets_list = lower("`targets'")
        local targets_list = subinstr("`targets_list'", ";", " ", .)
        foreach t of local targets_list {
            local n_targets = `n_targets' + 1
            local target`n_targets' "`t'"
            if ("`rawkeys'" == "") {
                local target`n_targets' = subinstr("`t'", "-", "_", .)
                local target`n_targets' = subinstr("`target`n_targets''", " ", "_", .)
                local target`n_targets' = subinstr("`target`n_targets''", ".", "_", .)
            }
            local found`n_targets' = 0
        }
    }
    local found_count = 0

    if (`skip_parse' == 0) {
        * Read file line by line
        tempname fh
        file open `fh' using "`using'", read text
        
        local linenum = 0
        local current_indent = 0
        local parent_stack ""
        local n_levels = 1
        local indent_1 = 0
        local parent_1 ""
        local list_index = 0
        local has_pending = 0
        local pending_line ""
        file read `fh' line

        while r(eof) == 0 | `has_pending' == 1 {
        if (`has_pending' == 1) {
            mata: _yaml_set("line", "pending_line")
            local has_pending = 0
        }
        local linenum = `linenum' + 1

        * Trim the line, count its indentation, skip empty lines and comments.
        * Done in Mata (_yaml_line), which never expands the line: a backtick
        * or a double quote followed by a single quote used to fail the whole
        * read with r(132) (#42). stream gives the same result as before.
        mata: _yaml_line("line", "trimmed", "_ln_")
        local indent = `_ln_ind'
        local is_list = `_ln_dash'
        if (`_ln_skip') {
            file read `fh' line
            continue
        }
        
        * Handle indent changes to track parent hierarchy
        * We track: indent_N = indent value at level N, parent_N = parent full_key for items at level N
        if (`indent' > `current_indent') {
            * Going deeper - add new indent level
            local n_levels = `n_levels' + 1
            local indent_`n_levels' = `indent'
            * The parent for this new level is the current parent_stack (set by previous parent key)
            local parent_`n_levels' "`parent_stack'"
        }
        else if (`indent' < `current_indent') {
            * Going back up - find the level that matches this indent
            * We want the level where indent_N == indent (sibling level)
            * or the highest level where indent_N < indent (new intermediate level)
            local found_level = 1
            forvalues lv = `n_levels'(-1)1 {
                if (`indent_`lv'' == `indent') {
                    * Exact match - this is a sibling level
                    local found_level = `lv'
                    continue, break
                }
                else if (`indent_`lv'' < `indent') {
                    * This indent is between levels - would be a new level
                    local found_level = `lv'
                    continue, break
                }
            }
            * End any sequence-of-mappings bookkeeping on the deeper levels we
            * are leaving, so a later re-descent to the same level number starts
            * a fresh list rather than reusing a stale list key (needed once the
            * reuse guard below no longer keys on parent_stack).
            forvalues _lv = `=`found_level' + 1'/`n_levels' {
                local mapitem_key_`_lv' ""
            }
            * Restore parent_stack to the parent at that level
            local parent_stack "`parent_`found_level''"
            local n_levels = `found_level'
        }
        else {
            * Same indent = sibling. Restore parent_stack for non-list
            * key-value pairs so a preceding parent key (e.g. topic_ids:)
            * does not contaminate its sibling (e.g. topic_names:).
            if (!`_ln_dash') {
                local parent_stack "`parent_`n_levels''"
            }
        }
        local current_indent = `indent'
        
        * Calculate level for display
        local level = `n_levels'
        if (`level' > `max_level') local max_level = `level'
        
        * ----- Sequence-of-mappings item: "- key: value" (v2.0.0) -----------
        * The item becomes a structural row <list>_N (type list_map); its
        * inline first pair and the following deeper-indented lines are
        * parsed as ordinary key:value children of <list>_N. One flat
        * mapping level per item is supported.
        if (`is_list') {
            mata: _yaml_rest("item_probe", "trimmed")
            mata: _yaml_seq("item_probe")
            if (`_isseq') {

                * Resolve the list key this item belongs to. On the first
                * item, derive it from the current context (as scalar items
                * do); on later items, last_key is stale (it points at the
                * previous item's last child), so reuse the per-level state.
                local lv = `n_levels'
                * A non-empty list key at this level means the sequence is still
                * open (a sibling key clears it below; abandoning the level clears
                * it above), so this item continues that list. This must NOT key
                * on parent_stack: with flush-style dashes (the item at the same
                * indent as its parent key), going back up restores parent_stack
                * to the enclosing level, which no longer matches the list's own
                * parent -- the bug that split such sequences.
                if ("`mapitem_key_`lv''" != "") {
                    local lk "`mapitem_key_`lv''"
                }
                else {
                    local lk "`last_key'"
                    if ("`parent_stack'" != "" & strpos("`last_key'", "`parent_stack'") != 1) {
                        local lk "`parent_stack'_`last_key'"
                    }
                    local mapitem_key_`lv' "`lk'"
                    local mapitem_parent_`lv' "`parent_stack'"
                    local mapitem_idx_`lv' = 0
                }
                local mapitem_idx_`lv' = `mapitem_idx_`lv'' + 1
                local _mi = `mapitem_idx_`lv''
                local full_key "`lk'_`_mi'"

                * Store the structural item row
                local n_keys = `n_keys' + 1
                if (`use_frame' == 1) {
                    frame `frame' {
                        local newobs = _N + 1
                        qui set obs `newobs'
                        qui replace key = "`full_key'" in `newobs'
                        qui replace level = `level' in `newobs'
                        qui replace parent = "`lk'" in `newobs'
                        qui replace type = "list_map" in `newobs'
                    }
                }
                else {
                    local newobs = _N + 1
                    qui set obs `newobs'
                    qui replace key = "`full_key'" in `newobs'
                    qui replace level = `level' in `newobs'
                    qui replace parent = "`lk'" in `newobs'
                    qui replace type = "list_map" in `newobs'
                }

                * Synthetic descent: children of this item live two columns
                * deeper (the inline pair defines that indent level)
                local n_levels = `n_levels' + 1
                local indent_`n_levels' = `indent' + 2
                local parent_`n_levels' "`full_key'"
                local parent_stack "`full_key'"
                local current_indent = `indent' + 2
                local indent = `indent' + 2
                local level = `n_levels'
                if (`level' > `max_level') local max_level = `level'

                * Hand the inline first pair to the key:value logic below
                mata: _yaml_set("trimmed", "item_probe")
                local is_list = 0
            }
        }
        * --------------------------------------------------------------------

        if (`is_list') {
            * List item - store as separate row with type "list_item"
            mata: _yaml_rest("item_value", "trimmed")

            * A quoted item that does not close on its line runs on over the
            * next lines up to the closing quote, whatever they hold (#61).
            * The lines are joined only if the quote closes before the end of
            * the file and before a line no deeper than the dash; otherwise
            * the item is kept as written (as before) and reading resumes on
            * the next line.
            mata: _yaml_qopen("item_value")
            if (`_qo') {
                mata: _yaml_set("_qsave", "item_value")
                file seek `fh' query
                local _qpos = r(loc)
                local _qnb = 0
                local _qok = 0
                file read `fh' line
                while (r(eof) == 0) {
                    mata: _yaml_line("line", "next_trim", "_nx_")
                    if (`_nx_e') local _qnb = `_qnb' + 1
                    else if (`_nx_ind' <= `indent') continue, break
                    else {
                        mata: _yaml_qfold("item_value", "next_trim", `_qnb')
                        local _qnb = 0
                        mata: _yaml_qopen("item_value")
                        if (!`_qo') {
                            local _qok = 1
                            continue, break
                        }
                    }
                    file read `fh' line
                }
                if (!`_qok') {
                    mata: _yaml_set("item_value", "_qsave")
                    file seek `fh' `_qpos'
                }
            }

            * Strip one matching pair of outer quotes. This is done in Mata, not with
            * substr(`"`value'"', 1, 1), because expanding a macro into an expression
            * re-exposes any quote characters it contains to Stata's parser: a value like
            *     'treated if it a) is long-lasting, b) pre-treated'
            * becomes substr(`"'treated if it a) ...'"',1,1), where the apostrophes break
            * the compound quotes and the stray ")" closes the call early -- r(133),
            * "unknown function ()". macval() and sentinel prefixes do not save it.
            * Mata reads the macro's bytes via st_local() and never expands them.
            mata: _yaml_q("item_value", "_yi_", 1)

            * Increment list index for this parent
            local list_index = `list_index' + 1
            
            * Build the full key: parent_N where N is the index
            local full_key "`last_key'_`list_index'"
            if ("`parent_stack'" != "" & "`parent_stack'" != "`last_key'") {
                * Only prepend parent if last_key doesn't already include it
                if (strpos("`last_key'", "`parent_stack'") != 1) {
                    local full_key "`parent_stack'_`last_key'_`list_index'"
                }
            }
            
            local vtype "list_item"
            mata: _yaml_set("value", "item_value")
            
            * The parent for list items is the list key itself
            local this_parent "`last_key'"
            if ("`parent_stack'" != "" & strpos("`last_key'", "`parent_stack'") != 1) {
                local this_parent "`parent_stack'_`last_key'"
            }
            
            local n_keys = `n_keys' + 1
            
            * Store the list item in frame or dataset
            if (`use_frame' == 1) {
                frame `frame' {
                    local newobs = _N + 1
                    qui set obs `newobs'
                    qui replace key = "`full_key'" in `newobs'
                    mata: st_sstore(`newobs', "value", st_local("value"))
                    qui replace level = `level' in `newobs'
                    qui replace parent = "`this_parent'" in `newobs'
                    qui replace type = "`vtype'" in `newobs'
                }
            }
            else {
                local newobs = _N + 1
                qui set obs `newobs'
                qui replace key = "`full_key'" in `newobs'
                mata: st_sstore(`newobs', "value", st_local("value"))
                qui replace level = `level' in `newobs'
                qui replace parent = "`this_parent'" in `newobs'
                qui replace type = "`vtype'" in `newobs'
            }
            
            * Also accumulate list items in the parent's value for backward compatibility
            if ("`dataset'" != "") {
                * Find and update the parent key's value
                local parent_key "`this_parent'"
                qui count if key == "`parent_key'"
                if (r(N) > 0) {
                    mata: _yaml_dsapp("parent_key", "item_value")
                }
            }
            
            * For locals, append to existing
            if ("`locals'" != "") {
                mata: _yaml_cat("`prefix'`last_key'", "item_value")
            }

            * Early-exit check for targets
            if (`earlyexit_on' & `n_targets' > 0) {
                local key_check = lower("`full_key'")
                forvalues ti = 1/`n_targets' {
                    if (`found`ti'' == 0 & "`key_check'" == "`target`ti''") {
                        local found`ti' = 1
                        local found_count = `found_count' + 1
                    }
                }
                if (`found_count' == `n_targets') {
                    continue, break
                }
            }
        }
        else {
            * Reset list index when we encounter a non-list item
            local list_index = 0

            * A key:value line at this level ends any sequence-of-mappings
            * bookkeeping for the level (the list is over)
            local mapitem_key_`n_levels' ""

            * Key-value pair or nested key. A line that opens with a
            * single-quoted key ('a: b': value) is split in Mata at the colon
            * after the closing quote (_yaml_qkey sets colon_pos, key, value).
            mata: _yaml_qkey("trimmed")
            if (!`_kq') {
                mata: _yaml_kv("trimmed")
            }

            if (`colon_pos' > 0) {

                * Reset vtype for this new key-value pair
                local vtype ""
                
                * Strip and classify in Mata (_yaml_q, end of this file); no value
                * is ever expanded into a Stata expression.
                mata: _yaml_q("value", "_yq_", 1)
                local was_quoted = `_yq_q'

                * A quoted value that does not close on its line runs on over
                * the next lines up to the closing quote: every line is text,
                * whatever it holds (a colon, "- ", "#"), folded as YAML folds
                * it. It used to stop at a line with a colon, cutting the
                * value, and kept the quotes of a joined value (#61). The
                * lines are joined only if the quote closes before the end of
                * the file and before a line no deeper than the key; otherwise
                * the value is kept as written (as before) and the file is
                * read on from the next line.
                local _qjoined = 0
                if (!`was_quoted' & !`_yq_blk') {
                    mata: _yaml_qopen("value")
                    if (`_qo') {
                        mata: _yaml_set("_qsave", "value")
                        file seek `fh' query
                        local _qpos = r(loc)
                        local _qnb = 0
                        file read `fh' line
                        while (r(eof) == 0) {
                            mata: _yaml_line("line", "next_trim", "_nx_")
                            if (`_nx_e') local _qnb = `_qnb' + 1
                            else if (`_nx_ind' <= `indent') continue, break
                            else {
                                mata: _yaml_qfold("value", "next_trim", `_qnb')
                                local _qnb = 0
                                mata: _yaml_qopen("value")
                                if (!`_qo') {
                                    local _qjoined = 1
                                    continue, break
                                }
                            }
                            file read `fh' line
                        }
                        if (`_qjoined') {
                            mata: _yaml_q("value", "_yq_", 1)
                            local was_quoted = `_yq_q'
                        }
                        else {
                            mata: _yaml_set("value", "_qsave")
                            file seek `fh' `_qpos'
                        }
                    }
                }

                * Block scalar handling (|, >, |-, >-)
                if ("`blockscalars'" != "" & `_yq_blk') {
                    local block_style `"`value'"'
                    local block_indent = `indent'
                    local block_val ""
                    file read `fh' line
                    while (r(eof) == 0) {
                        mata: _yaml_line("line", "next_trim", "_nx_")
                        local next_indent = `_nx_ind'
                        if (!`_nx_e' & `next_indent' <= `block_indent') {
                            mata: _yaml_set("pending_line", "line")
                            local has_pending = 1
                            continue, break
                        }
                        if (!`_nx_e') {
                            if ("`block_style'" == "|" | "`block_style'" == "|-") {
                                mata: _yaml_bjoin("block_val", "next_trim", char(10))
                            }
                            else {
                                mata: _yaml_bjoin("block_val", "next_trim", " ")
                            }
                        }
                        file read `fh' line
                    }
                    mata: _yaml_set("value", "block_val")
                }

                * Continuation lines: plain scalar spanning multiple lines
                local _vn : length local value
                local _joined = 0
                if (`_vn' > 0 & `has_pending' == 0 & !`_yq_blk' & !`_qjoined') {
                    file read `fh' line
                    while (r(eof) == 0) {
                        mata: _yaml_line("line", "next_trim", "_nx_")
                        local next_indent = `_nx_ind'
                        * Continuation if: deeper indent, not empty/comment, not list, not key:value.
                        * A line ending in ':' is a parent key, never a plain-scalar
                        * continuation (YAML forbids key-shaped plain continuations).
                        if (`next_indent' <= `indent' | `_nx_skip' | `_nx_dash' | ///
                            `_nx_endc' | `_nx_kv') {
                            mata: _yaml_set("pending_line", "line")
                            local has_pending = 1
                            continue, break
                        }
                        mata: _yaml_cat("value", "next_trim")
                        local _joined = 1
                        file read `fh' line
                    }
                }
                * a joined value changed; re-classify (no second strip)
                if (`_joined') {
                    mata: _yaml_q("value", "_yq_", 0)
                    local _vn : length local value
                }

                * Build full key name with parent hierarchy
                local full_key "`key'"
                if ("`parent_stack'" != "") {
                    local full_key "`parent_stack'_`key'"
                }
                
                * Clean key name (replace spaces and special chars with underscore).
                * rawkeys keeps the key as written, so codes such as
                * PV_CHLD_DPRV-S-L1-HS or SP.POP.TOTL can be written back.
                if ("`rawkeys'" == "") {
                    local full_key = subinstr("`full_key'", " ", "_", .)
                    local full_key = subinstr("`full_key'", "-", "_", .)
                    local full_key = subinstr("`full_key'", ".", "_", .)
                }
                
                * Create truncated key for locals/scalars (prefix + key <= 32 chars)
                local prefixlen = length("`prefix'")
                local maxkeylen = 32 - `prefixlen'
                if (length("`full_key'") > `maxkeylen') {
                    local short_key = substr("`full_key'", 1, `maxkeylen')
                    * Notice is only relevant when locals/scalars are produced
                    if ("`verbose'" != "" & ("`locals'" != "" | "`scalars'" != "")) {
                        di as text "  (key truncated to `maxkeylen' chars for locals)"
                    }
                }
                else {
                    local short_key "`full_key'"
                }
                
                * Determine type and save current parent for storage
                local this_parent "`parent_stack'"
                
                * An empty value makes the key a parent - unless it was
                * written as a quoted empty string ('' or ""), which is a
                * string with no characters (v2.1.0).
                if (`_vn' == 0 & !`was_quoted') {
                    local vtype "parent"
                    * This key becomes a parent for nested items AFTER storing
                    local last_key "`full_key'"
                }
                else {
                    * Check if numeric (but quoted values are always strings)
                    if (`was_quoted') {
                        local vtype "string"
                    }
                    else {
                        * a value holding a quote or a backtick is not a number,
                        * and expanding it would fail (#42)
                        mata: _yaml_plain("value")
                        local _isnum = 0
                        if (`_vsafe') {
                            capture confirm number `value'
                            local _isnum = (_rc == 0)
                        }
                        if (`_isnum') {
                            local vtype "numeric"
                        }
                    }
                    if ("`vtype'" == "" & `_yq_bool' == 1) {
                        local vtype "boolean"
                        local value "1"
                    }
                    else if ("`vtype'" == "" & `_yq_bool' == 2) {
                        local vtype "boolean"
                        local value "0"
                    }
                    else if ("`vtype'" == "" & `_yq_null') {
                        local vtype "null"
                        local value ""
                    }
                    else if ("`vtype'" == "") {
                        local vtype "string"
                    }
                    local last_key "`full_key'"
                }
                
                * Store the key-value pair
                local n_keys = `n_keys' + 1
                
                if (`use_frame' == 1) {
                    frame `frame' {
                        local newobs = _N + 1
                        qui set obs `newobs'
                        qui replace key = "`full_key'" in `newobs'
                        mata: st_sstore(`newobs', "value", st_local("value"))
                        qui replace level = `level' in `newobs'
                        qui replace parent = "`this_parent'" in `newobs'
                        qui replace type = "`vtype'" in `newobs'
                    }
                }
                else {
                    local newobs = _N + 1
                    qui set obs `newobs'
                    qui replace key = "`full_key'" in `newobs'
                    mata: st_sstore(`newobs', "value", st_local("value"))
                    qui replace level = `level' in `newobs'
                    qui replace parent = "`this_parent'" in `newobs'
                    qui replace type = "`vtype'" in `newobs'
                }

                * Update parent_stack AFTER storing (for parent types)
                if ("`vtype'" == "parent") {
                    local parent_stack "`full_key'"
                }

                if ("`locals'" != "") {
                    * Store as return local (using truncated key)
                    local _vl : length local value
                    if (`_vl' > 0) {
                        return local `prefix'`short_key' : copy local value

                        if ("`verbose'" != "") {
                            di as text "  `prefix'`short_key' = " _c
                            mata: printf("{res}%s{txt}\n", st_local("value"))
                        }
                    }
                }
                
                if ("`scalars'" != "" & "`vtype'" == "numeric") {
                    * Store as scalar (using truncated key)
                    scalar `prefix'`short_key' = real(`"`value'"')
                    
                    if ("`verbose'" != "") {
                        di as text "  scalar `prefix'`short_key' = " as result `value'
                    }
                }

                * Early-exit check for targets
                if (`earlyexit_on' & `n_targets' > 0) {
                    local key_check = lower("`full_key'")
                    forvalues ti = 1/`n_targets' {
                        if (`found`ti'' == 0 & "`key_check'" == "`target`ti''") {
                            local found`ti' = 1
                            local found_count = `found_count' + 1
                        }
                    }
                    if (`found_count' == `n_targets') {
                        continue, break
                    }
                }
            }
        }

        if (`has_pending' == 0) file read `fh' line
    }

        file close `fh'
    }

    * If cache hit: the counts of the read that filled the cache. Its rows
    * are already filtered, cleaned and collapsed.
    if (`skip_parse' == 1) {
        local n_keys = `cache_nk'
        local max_level = `cache_ml'
    }

    * Apply fields() filter (canonical parse)
    if ("`fields'" != "" & `skip_parse' == 0) {
        local fields_list = lower("`fields'")
        local fields_list = subinstr("`fields_list'", ";", " ", .)
        if (`use_frame' == 1) {
            frame `frame' {
                gen byte _keep = 0
                foreach f of local fields_list {
                    replace _keep = 1 if regexm(lower(key), "_`f'$") | lower(key) == "`f'"
                }
                keep if _keep
                drop _keep
            }
        }
        else {
            gen byte _keep = 0
            foreach f of local fields_list {
                replace _keep = 1 if regexm(lower(key), "_`f'$") | lower(key) == "`f'"
            }
            keep if _keep
            drop _keep
        }
    }
    
    * Clean up frame or dataset
    if (`use_frame' == 1) {
        if (`skip_parse' == 0) {
            frame `frame' {
                qui drop if key == ""
                qui compress

                * Add variable labels
                label variable key "YAML key name"
                label variable value "YAML value"
                label variable level "Nesting level (1=root)"
                label variable parent "Parent key"
                label variable type "Value type"

                if ("`collapse'" != "") {
                    _yaml_collapse, fields(`colfields') maxlevel(`maxlevel')
                }
            }
        }

        if ("`verbose'" != "") {
            frame `frame' {
                di as text ""
                di as text "Loaded " as result _N as text " key-value pairs into frame " as result "`frame'" as text "."
            }
        }

        return local frame "`frame'"
    }
    else if (`skip_parse' == 0) {
        * Clean up current dataset (default)
        qui drop if key == ""
        qui compress

        * Add variable labels
        label variable key "YAML key name"
        label variable value "YAML value"
        label variable level "Nesting level (1=root)"
        label variable parent "Parent key"
        label variable type "Value type"

        if ("`collapse'" != "") {
            _yaml_collapse, fields(`colfields') maxlevel(`maxlevel')
        }

        if ("`verbose'" != "") {
            di as text ""
            di as text "Loaded " as result _N as text " key-value pairs into dataset."
        }
    }
    
    * Materialize index frame if requested (canonical)
    if ("`index_frame'" != "") {
        tempfile idx_tmp
        if (`use_frame' == 1) {
            frame `frame' {
                preserve
                keep key value parent type
                sort key
                quietly save `idx_tmp', replace
                restore
            }
        }
        else {
            preserve
            keep key value parent type
            sort key
            quietly save `idx_tmp', replace
            restore
        }
        capture frame drop `index_frame'
        frame create `index_frame'
        frame `index_frame' {
            quietly use `idx_tmp', clear
            char _dta[yaml_source] "`using'"
            char _dta[yaml_checksum] "`file_hash'"
            char _dta[yaml_mode] "canonical"
        }
        if (`use_frame' == 1) {
            frame `frame' {
                char _dta[yaml_index_frame] "`index_frame'"
            }
        }
        else {
            char _dta[yaml_index_frame] "`index_frame'"
        }
    }

    * Cache canonical results if requested
    if ("`cache_frame'" != "" & `cache_hit' == 0) {
        if (`use_frame' == 1) {
            if ("`frame'" != "`cache_frame'") {
                capture frame drop `cache_frame'
                frame copy `frame' `cache_frame', replace
            }
        }
        else {
            capture frame drop `cache_frame'
            frame put *, into(`cache_frame')
        }
        frame `cache_frame' {
            char _dta[yaml_source] "`using'"
            char _dta[yaml_checksum] "`file_hash'"
            char _dta[yaml_mode] "canonical"
            char _dta[yaml_opts] `"`cache_opts'"'
            char _dta[yaml_n_keys] "`n_keys'"
            char _dta[yaml_max_level] "`max_level'"
        }
    }

    * Return values
    return local filename "`using'"
    return scalar n_keys = `n_keys'
    return scalar max_level = `max_level'
    return local yaml_mode "canonical"
    return scalar cache_hit = `cache_hit'
    
    if ("`verbose'" != "") {
        di as text ""
        di as text "Successfully parsed " as result `n_keys' as text " keys from YAML file."
        di as text "Maximum nesting level: " as result `max_level'
    }

end

*-------------------------------------------------------------------------------
* Mata primitives, compiled when this file loads. Values are NEVER expanded
* into Stata expressions: expanding a macro re-exposes its quote characters
* to the parser, so a real catalog description such as
*     'treated if it a) is long-lasting, b) pre-treated'
* aborts with "unknown function ()" (r(133)) inside substr()/inlist()/regexm().
* macval() and sentinel prefixes do not save it; st_local() reads the macro's
* bytes without expansion. Called directly (not through a wrapper program),
* so st_local() acts on the CALLER's macros.
*-------------------------------------------------------------------------------
version 14.0
capture mata: mata drop _yaml_q()
capture mata: mata drop _yaml_seq()
capture mata: mata drop _yaml_cat()
capture mata: mata drop _yaml_qend()
capture mata: mata drop _yaml_qkey()
capture mata: mata drop _yaml_line()
capture mata: mata drop _yaml_set()
capture mata: mata drop _yaml_rest()
capture mata: mata drop _yaml_kv()
capture mata: mata drop _yaml_bjoin()
capture mata: mata drop _yaml_plain()
capture mata: mata drop _yaml_dsapp()
capture mata: mata drop _yaml_dqend()
capture mata: mata drop _yaml_qopen()
capture mata: mata drop _yaml_qfold()

mata:

// Line primitives (v2.1.0, #42). The canonical parser used to trim, test and
// split each line with Stata expressions such as strtrim(`"`line'"'). Expanding
// the line re-exposes its characters to Stata's parser: a backtick anywhere
// (comments included) opens a macro reference, and a double quote followed by
// a single quote closes the compound quotes early, so the whole read failed
// with r(132). These read the line with st_local(), which never expands it.

// the line in local src: sets local tname to it without leading and trailing
// blanks, and
//   pfx ind   number of leading spaces
//   pfx e     the trimmed line is empty
//   pfx skip  empty or a comment
//   pfx dash  starts with "- "
//   pfx endc  ends with ":"
//   pfx kv    contains ": "
void _yaml_line(string scalar src, string scalar tname, string scalar pfx)
{
    string scalar l, t
    real scalar i, n

    l = st_local(src)
    t = strtrim(l)
    n = strlen(l)
    i = 1
    while (i <= n & substr(l, i, 1) == " ") i++
    st_local(tname, t)
    st_local(pfx + "ind",  strofreal(i - 1))
    st_local(pfx + "e",    strofreal(t == ""))
    st_local(pfx + "skip", strofreal(t == "" | substr(t, 1, 1) == "#"))
    st_local(pfx + "dash", strofreal(substr(t, 1, 2) == "- "))
    st_local(pfx + "endc", strofreal(t != "" & substr(t, strlen(t), 1) == ":"))
    st_local(pfx + "kv",   strofreal(strpos(t, ": ") > 0))
}

// a := b
void _yaml_set(string scalar a, string scalar b)
{
    st_local(a, st_local(b))
}

// a := the list item in b ("- x"), without the dash and blanks
void _yaml_rest(string scalar a, string scalar b)
{
    st_local(a, strtrim(substr(st_local(b), 3, .)))
}

// split the line in macname at its first colon: sets colon_pos and, when
// there is a colon, key and value
void _yaml_kv(string scalar macname)
{
    string scalar t
    real scalar c

    t = st_local(macname)
    c = strpos(t, ":")
    st_local("colon_pos", strofreal(c))
    if (c) {
        st_local("key",   strtrim(substr(t, 1, c - 1)))
        st_local("value", strtrim(substr(t, c + 1, .)))
    }
}

// a := b if a is empty, else a + sep + b   (block scalar lines)
void _yaml_bjoin(string scalar a, string scalar b, string scalar sep)
{
    if (st_local(a) == "") st_local(a, st_local(b))
    else st_local(a, st_local(a) + sep + st_local(b))
}

// dataset option: append " " + the list item in local b to the value of every
// row whose key is the content of local a
void _yaml_dsapp(string scalar a, string scalar b)
{
    real colvector r
    real scalar i

    r = selectindex(st_sdata(., "key") :== st_local(a))
    for (i = 1; i <= rows(r); i++) {
        st_sstore(r[i], "value", st_sdata(r[i], "value") + " " + st_local(b))
    }
}

// sets _vsafe: 1 if the value in macname can be expanded (it holds no quote,
// backtick, dollar sign or backslash). A number never holds one, so a value
// that does is not tested with confirm number.
void _yaml_plain(string scalar macname)
{
    string scalar v

    v = st_local(macname)
    st_local("_vsafe", strofreal(!(strpos(v, char(96)) | strpos(v, char(34)) |
        strpos(v, char(39)) | strpos(v, char(36)) | strpos(v, char(92)))))
}

// strip one matching pair of outer quotes (if dostrip) and classify:
//   pfx q    1 if a quote pair was removed
//   pfx n    length after any strip
//   pfx blk  value is a bare block indicator  | |- > >-
//   pfx flow value starts a flow collection   { [
//   pfx bool 1 true-like, 2 false-like, 0 neither
//   pfx null value is null or ~
void _yaml_q(string scalar macname, string scalar pfx, real scalar dostrip)
{
    string scalar v, f
    real scalar n, q

    v = st_local(macname)
    n = strlen(v)
    f = substr(v, 1, 1)
    q = (n >= 2 & f == substr(v, n, 1) & (f == char(34) | f == char(39)))
    if (q & dostrip) {
        v = substr(v, 2, n - 2)
        // inside single quotes a doubled quote is one quote (v2.1.0). A
        // double-quoted value is left as written: backslashes are data.
        if (f == char(39)) v = subinstr(v, char(39) + char(39), char(39))
        st_local(macname, v)
        n = strlen(v)
        f = substr(v, 1, 1)
    }
    st_local(pfx + "q",    strofreal(q & dostrip))
    st_local(pfx + "n",    strofreal(n))
    // a quoted "|" or "[x]" is text, not a block indicator or a flow start
    st_local(pfx + "blk",  strofreal(!(q & dostrip) & (v == "|" | v == "|-" | v == ">" | v == ">-")))
    st_local(pfx + "flow", strofreal(!(q & dostrip) & (f == "{" | f == "[")))
    st_local(pfx + "bool", strofreal(2*(v=="false"|v=="False"|v=="FALSE"|v=="no"|v=="No"|v=="NO") + (v=="true"|v=="True"|v=="TRUE"|v=="yes"|v=="Yes"|v=="YES")))
    st_local(pfx + "null", strofreal(v == "null" | v == "~"))
}

// sets _isseq: item is an (unquoted) mapping, outside the one-scalar model
void _yaml_seq(string scalar macname)
{
    string scalar v, f, rest
    real scalar e

    v = st_local(macname)
    f = substr(v, 1, 1)
    if (f == char(39)) {
        // a single-quoted first key ('a: b': 1) opens a mapping item too
        e = _yaml_qend(v)
        rest = (e ? substr(v, e + 1, .) : "")
        st_local("_isseq", strofreal(e > 0 & regexm(rest, "^[ ]*:([ ]|$)")))
        return
    }
    st_local("_isseq", strofreal(f != char(34) & regexm(v, "^[^:#]+:([ ]|$)")))
}

// a := a + " " + b   (plain-scalar continuation join)
void _yaml_cat(string scalar a, string scalar b)
{
    st_local(a, st_local(a) + " " + st_local(b))
}

// position of the quote that closes the single-quoted scalar opening v
// (a doubled quote inside it is data); 0 if it never closes
real scalar _yaml_qend(string scalar v)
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

// position of the quote that closes the double-quoted scalar opening v (a
// backslash escapes the character after it); 0 if it never closes
real scalar _yaml_dqend(string scalar v)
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

// sets _qo: 1 if the value in macname opens a quoted scalar that does not
// close on its line, so it runs on over the next lines (#61)
void _yaml_qopen(string scalar macname)
{
    string scalar v, f

    v = st_local(macname)
    f = substr(v, 1, 1)
    if (f == char(39)) st_local("_qo", strofreal(_yaml_qend(v) == 0))
    else if (f == char(34)) st_local("_qo", strofreal(_yaml_dqend(v) == 0))
    else st_local("_qo", "0")
}

// a := a + the next line b of a quoted scalar, folded as YAML folds it: one
// space, or one line break for each of the nb blank lines in between (#61)
void _yaml_qfold(string scalar a, string scalar b, real scalar nb)
{
    string scalar s
    real scalar k

    s = st_local(a)
    if (nb == 0) s = s + " "
    for (k = 1; k <= nb; k++) s = s + char(10)
    st_local(a, s + st_local(b))
}

// A line that opens with a single-quoted key, as yaml write emits for a key
// that is not a plain scalar ('a: b': value), must be split at the colon
// AFTER the closing quote, not at the first colon. Sets _kq (1 if the line
// is such a pair) and, when it is, colon_pos, key and value. The key keeps
// its quotes, as every quoted key always has in this package.
void _yaml_qkey(string scalar macname)
{
    string scalar t, rest
    real scalar e, c

    t = st_local(macname)
    st_local("_kq", "0")
    if (substr(t, 1, 1) != char(39)) return
    e = _yaml_qend(t)
    if (!e) return
    rest = substr(t, e + 1, .)
    c = strpos(rest, ":")
    if (!c | strtrim(substr(rest, 1, c - 1)) != "") return
    st_local("_kq", "1")
    st_local("colon_pos", strofreal(e + c))
    st_local("key", substr(t, 1, e))
    st_local("value", strtrim(substr(rest, c + 1, .)))
}

end
