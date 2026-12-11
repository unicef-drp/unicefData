*! _unicefdata_setup v2.4.2  10Dec2026
*! Install YAML metadata and dataflow schema files for unicefdata
*! Internal subroutine — called automatically on first use
*! Author: Joao Pedro Azevedo (jpazevedo@unicef.org)

program define _unicefdata_setup, rclass
    version 14.0

    syntax [, FROM(string) REPLACE VERBOSE QUIET RDMONLY SCHEMASONLY STATUS]

    * The release a default install fetches its files from: the tag of the
    * release that shipped this package. Set it at each Stata release to the
    * tag being created (.github/RELEASE_GUIDE.md); check_versions.py checks it
    * is not behind stata.toc. Until 3.0.1 the default was the public repo's
    * `main', a moving branch, so a first use could install files of another
    * vintage than the package's own, undoing its frozen metadata (D1, #329).
    local release_tag "v3.1.0"

    * status: report the vintages and install nothing. The package's vintage
    * is in _frozen.yaml, which net install ships; the installed metadata's is
    * in _unicefdata_installed.yaml, which this routine writes after a full
    * install, with the package vintage it installed for. r(refresh_needed)
    * is 1 when neither is the package's vintage (or there is no record, as
    * for an install before 3.0.1): unicefdata then refreshes the metadata.
    if ("`status'" != "") {
        local plusdir : sysdir PLUS
        _unicefdata_vintage_of "`plusdir'_/_frozen.yaml"
        local pkg_vintage "`r(frozen_from)'"
        if ("`pkg_vintage'" == "") {
            cap findfile _frozen.yaml
            if (_rc == 0) {
                _unicefdata_vintage_of "`r(fn)'"
                local pkg_vintage "`r(frozen_from)'"
            }
        }
        _unicefdata_vintage_of "`plusdir'_/_unicefdata_installed.yaml"
        local inst_vintage "`r(frozen_from)'"
        local inst_for "`r(package)'"
        return local installed_vintage "`inst_vintage'"
        return local installed_for "`inst_for'"
        return scalar refresh_needed = ("`pkg_vintage'" != "" & "`inst_vintage'" != "`pkg_vintage'" & "`inst_for'" != "`pkg_vintage'")
        return local package_vintage "`pkg_vintage'"
        return local release_tag "`release_tag'"
        exit
    }

    if ("`rdmonly'" != "" & "`schemasonly'" != "") {
        di as error "rdmonly and schemasonly cannot be combined"
        exit 198
    }

    * Source: from() if given (a local checkout's stata/src, or a URL), else
    * the release's files. Until v2.3.2 this also probed four hard-coded
    * developer checkout paths first, so on a machine that had one it
    * installed that checkout's files instead of the published ones (#257).
    if "`from'" == "" {
        local _repo "https://raw.githubusercontent.com/unicef-drp/unicefData"
        local from "`_repo'/`release_tag'/stata/src"
        local source_type "remote"
        * Probe the release with one small file before the loop. If the tag is
        * not published yet, fall back to main (the source until 3.0.1) and
        * say so; if neither answers, the source is unreachable, and failing
        * now spares one failed download per file (an offline refresh).
        tempfile _probe
        cap _unicefdata_safe_copy "`from'/_/_unicefdata_sync_history.yaml" "`_probe'" replace
        if (_rc) {
            cap _unicefdata_safe_copy "`_repo'/main/stata/src/_/_unicefdata_sync_history.yaml" "`_probe'" replace
            if (_rc == 0) {
                local from "`_repo'/main/stata/src"
                local source_type "remote_main"
                if "`quiet'" == "" {
                    di as text "Note: release `release_tag' is not published on GitHub yet; installing from main."
                }
            }
            else {
                if "`quiet'" == "" di as error "unicefdata metadata source unreachable: `_repo' (check the network, or use from())"
                error 631
            }
        }
        if "`quiet'" == "" & "`verbose'" != "" {
            di as text "Using remote repository: `from'"
        }
    }
    else {
        * User provided explicit path
        local source_type "user"
    }

    * Get the ado/plus directory
    local plusdir : sysdir PLUS
    local targetdir "`plusdir'_"

    * Create target directory if it doesn't exist
    cap mkdir "`targetdir'"

    if "`verbose'" != "" {
        di as text "Source: `from'"
        di as text "Target: `targetdir'"
    }

    * List of YAML files to install (REQUIRED - a failure here is fatal)
    local yamlfiles ///
        _unicefdata_dataflows.yaml ///
        _unicefdata_codelists.yaml ///
        _unicefdata_countries.yaml ///
        _unicefdata_regions.yaml ///
        _unicefdata_sync_history.yaml ///
        _dataflow_index.yaml ///
        _dataflow_fallback_sequences.yaml ///
        _unicefdata_indicators_metadata.yaml ///
        _indicator_dataflow_map.yaml ///
        _unicefdata_dataflow_metadata.yaml

    * Also include the text file
    local txtfiles _dataflow_indicators_list.txt

    * rdmonly: refresh ONLY the RDM reference stores (the rdmfiles group
    * below). Used by unicefdata_sync's rdm target; cheap and safe to rerun.
    * schemasonly: install ONLY the dataflow schemas. Used when a data call
    * finds the schema folder missing; it must not touch the other files.
    if ("`rdmonly'" != "" | "`schemasonly'" != "") {
        local yamlfiles ""
        local txtfiles ""
    }

    * RDM metadata (OPTIONAL - the package works without it, showing no RDM
    * card). These were missing from the list above entirely, which is why
    * every indicator reported "no RDM record" on every installation.
    *
    * _unicefdata_indicators.yaml is here despite once being called deprecated:
    * it carries all 552 rdm_id links and __unicef_rdm_lookup.ado reads it for
    * them. _unicefdata_indicators_metadata.yaml carries none.
    *
    * Kept separate from yamlfiles on purpose. This routine ends with
    * `if `failed' > 0 { error 601 }' and unicefdata.ado escalates that, so a
    * required-list entry that cannot be fetched makes the command unusable.
    * An absent RDM store degrades one feature; it must not break the package.
    * _retired_dataflows.yaml rides in this group for the same reason: it is a
    * new file, the mirror may not carry it yet, and an absent retirement record
    * costs an explanation rather than the package.
    * _unicefdata_country_aggregates.yaml rides in this optional group too:
    * without it addmeta() falls back to the embedded tables and the
    * `aggregates` subcommand explains what to do, but nothing breaks.
    local rdmfiles ///
        _unicefdata_indicators.yaml ///
        _unicefdata_indicator_details.yaml ///
        _unicefdata_rdm_vocabulary.yaml ///
        _unicefdata_rdm_reference_only.yaml ///
        _retired_dataflows.yaml ///
        _unicefdata_country_aggregates.yaml
    if ("`schemasonly'" != "") local rdmfiles ""

    local installed 0
    local skipped 0
    local failed 0
    local rdmok 0
    local rdmfailed 0

    if "`quiet'" == "" {
        di as text ""
        di as text "{hline 70}"
        di as text "Installing unicefdata metadata files..."
        di as text "{hline 70}"
    }

    * Every copy goes through _unicefdata_safe_copy: it downloads to a
    * temporary file and replaces the installed file only with a complete
    * one. A failed `copy ..., replace' straight onto the installed file
    * deleted it (#329), so a data call could leave the package without its
    * metadata.

    * Install YAML files
    foreach f of local yamlfiles {
        local srcfile "`from'/_/`f'"
        local destfile "`targetdir'/`f'"

        if "`verbose'" != "" {
            di as text "  Downloading: `f'"
        }

        cap _unicefdata_safe_copy "`srcfile'" "`destfile'" `replace'

        if _rc == 0 {
            local installed = `installed' + 1
            if "`quiet'" == "" {
                di as text "  {result:OK} `f'"
            }
        }
        else if _rc == 602 & "`replace'" == "" {
            local skipped = `skipped' + 1
            if "`quiet'" == "" {
                di as text "  {result:SKIP} `f' (already exists, use replace option)"
            }
        }
        else {
            local failed = `failed' + 1
            di as error "  {error:FAIL} `f' (error `=_rc')"
        }
    }

    * Install RDM metadata. Failures are reported but not fatal - see the note
    * on `rdmfiles' above.
    foreach f of local rdmfiles {
        local srcfile "`from'/_/`f'"
        local destfile "`targetdir'/`f'"

        cap _unicefdata_safe_copy "`srcfile'" "`destfile'" `replace'

        if _rc == 0 {
            local rdmok = `rdmok' + 1
            local installed = `installed' + 1
            if "`quiet'" == "" di as text "  {result:OK} `f'"
        }
        else if _rc == 602 & "`replace'" == "" {
            local rdmok = `rdmok' + 1
            local skipped = `skipped' + 1
            if "`quiet'" == "" di as text "  {result:SKIP} `f' (already exists, use replace option)"
        }
        else {
            local rdmfailed = `rdmfailed' + 1
            if "`quiet'" == "" di as text "  {error:SKIP} `f' (rc=`=_rc') - RDM metadata"
        }
    }

    * Install TXT files
    foreach f of local txtfiles {
        local srcfile "`from'/_/`f'"
        local destfile "`targetdir'/`f'"

        if "`verbose'" != "" {
            di as text "  Downloading: `f'"
        }

        cap _unicefdata_safe_copy "`srcfile'" "`destfile'" `replace'

        if _rc == 0 {
            local installed = `installed' + 1
            if "`quiet'" == "" {
                di as text "  {result:OK} `f'"
            }
        }
        else if _rc == 602 & "`replace'" == "" {
            local skipped = `skipped' + 1
            if "`quiet'" == "" {
                di as text "  {result:SKIP} `f' (already exists, use replace option)"
            }
        }
        else {
            local failed = `failed' + 1
            di as error "  {error:FAIL} `f' (error `=_rc')"
        }
    }

    * Install individual dataflow schema files
    local dfdir "`targetdir'/_dataflows"
    cap mkdir "`dfdir'"
    local dataflows "CAUSE_OF_DEATH CCRI CHILD_RELATED_SDG CHLD_PVTY"
    local dataflows "`dataflows' CME CME_CAUSE_OF_DEATH CME_COUNTRY_PROFILES_DATA CME_DF_2021_WQ"
    local dataflows "`dataflows' CME_RISK_FACTORS CME_SUBNATIONAL"
    local dataflows "`dataflows' DM DM_PROJECTIONS ECD ECONOMIC"
    local dataflows "`dataflows' EDUCATION EDUCATION_FLS EDUCATION_FLS_NUMERACY EDUCATION_FLS_SUBNATIONAL"
    local dataflows "`dataflows' EDUCATION_LG EDUCATION_UIS_SDG"
    local dataflows "`dataflows' FUNCTIONAL_DIFF GENDER GLOBAL_DATAFLOW"
    local dataflows "`dataflows' HAZARD_EXPOSURE HAZARD_INTENSITY HAZARD_POPULATION HIV_AIDS IMMUNISATION"
    local dataflows "`dataflows' MG MG_FLOW MNCH NUTRITION PT PT_CM PT_CM_SUBNATIONAL PT_CONFLICT PT_FGM"
    local dataflows "`dataflows' SDG_PROG_ASSESSMENT SOC_PROTECTION UNICEF_REGIONS_CLASSIFICATION"
    local dataflows "`dataflows' WASH_HEALTHCARE_FACILITY WASH_HOUSEHOLD_MH WASH_HOUSEHOLD_SUBNAT"
    local dataflows "`dataflows' WASH_HOUSEHOLDS WASH_SCHOOLS WT"
    if ("`rdmonly'" != "") local dataflows ""
    local df_installed 0
    local df_failed 0
    if ("`quiet'" == "" & "`rdmonly'" == "") {
        di as text ""
        di as text "Installing dataflow schema files..."
    }
    foreach df of local dataflows {
        local srcfile "`from'/_/_dataflows/`df'.yaml"
        local destfile "`dfdir'/`df'.yaml"
        cap _unicefdata_safe_copy "`srcfile'" "`destfile'" `replace'
        if _rc == 0 {
            local df_installed = `df_installed' + 1
        }
        else if _rc == 602 & "`replace'" == "" {
            local skipped = `skipped' + 1
        }
        else {
            local df_failed = `df_failed' + 1
        }
    }
    if ("`quiet'" == "" & "`rdmonly'" == "") {
        di as text "  `df_installed' dataflow schemas installed, `df_failed' failed"
    }
    local installed = `installed' + `df_installed'
    local failed = `failed' + `df_failed'

    * The vintages, for full installs only (rdmonly and schemasonly touch a
    * part of the tree and fetch nothing more). After a full install that
    * wrote every file (no failure, no skip), _unicefdata_installed.yaml
    * records the source's vintage and `package:', the package vintage the
    * install was made for. unicefdata refreshes the metadata once when
    * `package:' is not the package's vintage - after an upgrade - and not
    * again: a source of another vintage (main before the tag exists, or a
    * deliberate from()) is installed once and kept, not reinstalled every
    * session. A source whose vintage differs from the package's is reported.
    local src_vintage ""
    local pkg_vintage ""
    if ("`rdmonly'" == "" & "`schemasonly'" == "") {
        tempfile _src_frozen
        cap _unicefdata_safe_copy "`from'/_/_frozen.yaml" "`_src_frozen'" replace
        if (_rc == 0) {
            _unicefdata_vintage_of "`_src_frozen'"
            local src_vintage "`r(frozen_from)'"
        }
        _unicefdata_vintage_of "`targetdir'/_frozen.yaml"
        local pkg_vintage "`r(frozen_from)'"
        if ("`pkg_vintage'" == "") {
            cap findfile _frozen.yaml
            if (_rc == 0) {
                _unicefdata_vintage_of "`r(fn)'"
                local pkg_vintage "`r(frozen_from)'"
            }
        }
        if ("`quiet'" == "" & "`pkg_vintage'" != "" & "`src_vintage'" != "`pkg_vintage'") {
            local src_says = cond("`src_vintage'" == "", "no vintage", "vintage `src_vintage'")
            di as text "Note: the source's metadata (`src_says') is not this package's (vintage `pkg_vintage')."
            di as text "  Source: `from'"
        }
        if (`failed' == 0 & `skipped' == 0) {
            tempname _sfh
            cap file open `_sfh' using "`targetdir'/_unicefdata_installed.yaml", write text replace
            if (_rc == 0) {
                file write `_sfh' "# Written by _unicefdata_setup; do not edit." _n
                file write `_sfh' `"source: '`from''"' _n
                file write `_sfh' "frozen_from: '`src_vintage''" _n
                file write `_sfh' "package: '`pkg_vintage''" _n
                file write `_sfh' "installed: '`c(current_date)' `c(current_time)''" _n
                file close `_sfh'
            }
        }
    }

    if "`quiet'" == "" {
        di as text "{hline 70}"
        di as text "Installation complete: `installed' installed, `failed' failed"
        if "`source_type'" == "remote" {
            di as text "Source: GitHub, release `release_tag'"
        }
        else if "`source_type'" == "remote_main" {
            di as text "Source: GitHub, main (release `release_tag' not published yet)"
        }
        else {
            di as text "Source: `from'"
        }
        di as text "Files installed to: `targetdir'"
        di as text "{hline 70}"
    }
    if `rdmfailed' > 0 {
        di as text ""
        di as error "RDM metadata not installed (`rdmfailed' of `=`rdmok'+`rdmfailed'' file(s) unavailable)."
        di as text  "  The package works, but {bf:info()} and {bf:describe} will report"
        di as text  "  {it:no RDM record} for every indicator - because the store is absent,"
        di as text  "  not because the indicator is missing from the RDM."
        di as text  "  Fetch them from a source that has them, e.g. a local checkout:"
        di as text  `"    _unicefdata_setup, replace from("<path-to>/stata/src")"'
    }

    if `failed' > 0 {
        di as error "Some files failed to install. Check network connection or use from() option."
        error 601
    }
    return local targetdir "`targetdir'"
    return local source "`from'"
    return local source_type "`source_type'"
    return local release_tag "`release_tag'"
    return local source_vintage "`src_vintage'"
    return local package_vintage "`pkg_vintage'"
    return scalar installed = `installed'
    return scalar skipped = `skipped'
    return scalar failed = `failed'
    return scalar rdm_installed = `rdmok'
    return scalar rdm_failed = `rdmfailed'
end


* Copy src to dest without ever losing dest (#329). Without replace, an
* existing dest is kept (rc 602) and nothing is downloaded. Otherwise src is
* copied to a temporary file first, and dest is replaced only by a complete,
* non-empty file. A failed copy returns its own rc and leaves dest as it was.
program define _unicefdata_safe_copy
    version 14.0
    args src dest replace

    if ("`replace'" == "") {
        cap confirm file "`dest'"
        if (_rc == 0) exit 602
    }

    tempfile t
    cap copy "`src'" "`t'", replace
    if (_rc) exit _rc

    * An empty download (a proxy's empty answer) is a failure, not a file.
    tempname fh
    cap file open `fh' using "`t'", read binary
    if (_rc) exit _rc
    file seek `fh' eof
    file seek `fh' query
    local size = r(loc)
    file close `fh'
    if (`size' == 0) exit 601

    * Nor is a web page (a captive portal's or proxy's answer with HTTP 200):
    * the metadata files are YAML and text, and none starts with "<".
    cap file open `fh' using "`t'", read text
    if (_rc) exit _rc
    file read `fh' line
    file close `fh'
    if (substr(strtrim(`"`macval(line)'"'), 1, 1) == "<") exit 601

    copy "`t'" "`dest'", replace
end


* r(frozen_from) of a _frozen.yaml or _unicefdata_installed.yaml file, and
* r(package) of the latter; empty if the file is absent or has no such line.
program define _unicefdata_vintage_of, rclass
    version 14.0
    args fn

    local v ""
    local p ""
    tempname fh
    cap file open `fh' using "`fn'", read text
    if (_rc == 0) {
        file read `fh' line
        while (r(eof) == 0) {
            if regexm(`"`macval(line)'"', "^frozen_from: '([0-9]+-[0-9]+-[0-9]+)'") {
                if ("`v'" == "") local v = regexs(1)
            }
            if regexm(`"`macval(line)'"', "^package: '([0-9]+-[0-9]+-[0-9]+)'") {
                if ("`p'" == "") local p = regexs(1)
            }
            file read `fh' line
        }
        file close `fh'
    }
    return local frozen_from "`v'"
    return local package "`p'"
end
