*******************************************************************************
*! _unicefdata_check_yaml v1.2.0  11Dec2026
*! Check that the yaml.ado Stata finds is at least minversion; if not, try to
*! install one that is
*! v1.2.0: unicefdata no longer ships yaml (#455): it is a dependency, and
*!   this check installs it when it is missing. The pin is now the yaml
*!   release to install (3.0.2), not the copy in src/y, which is gone.
*! v1.1.0: never installs a yaml older than minversion, and fails if none is
*!   found (#422). Before, it ran -ssc install yaml, replace- first and called
*!   any install a success: SSC serves yaml 1.9.2, so a user on 3.0.0 could be
*!   moved to 1.9.2 with no error.
*!   - each source's yaml.ado is read first; one older than minversion is
*!     skipped, so nothing is installed from it
*!   - sources: GitHub jpazvd/yaml at the pinned tag (pin below),
*!     then GitHub main, then SSC
*!   - after an install, the version Stata finds is checked again; a stale
*!     copy earlier on the adopath is named in the error
*!   - option sources() replaces the list, for offline tests
*******************************************************************************

program define _unicefdata_check_yaml, rclass
    version 14.0
    syntax [, MINVERSION(string) QUIET SOURCES(string asis)]

    * Default minimum version required for indicators preset
    if ("`minversion'" == "") local minversion "1.9.0"

    * The yaml release installed when none is found (#455: unicefdata no
    * longer ships one). The GitHub source is pinned to this tag, not main.
    * QA checks that it is at least the minversion the indicator parser asks for.
    local pin "3.0.2"
    local pin_url "https://raw.githubusercontent.com/jpazvd/yaml/v`pin'/src"
    local main_url "https://raw.githubusercontent.com/jpazvd/yaml/main/src"
    if (`"`sources'"' == "") local sources `"`pin_url' `main_url' ssc"'

    local install_source ""

    *---------------------------------------------------------------------------
    * Step 1: the yaml.ado Stata finds now
    *---------------------------------------------------------------------------
    _unicefdata_yaml_found "`minversion'"
    local yaml_fn "`r(fn)'"
    local yaml_version "`r(version)'"
    local ok = r(ok)
    local needs_install = !`ok'

    if ("`quiet'" == "") {
        if (`ok') di as text "(yaml.ado v`yaml_version' OK)"
        else if ("`yaml_fn'" == "") di as text "(yaml.ado not found - will attempt to install)"
        else if ("`yaml_version'" == "") di as text "(yaml.ado found but version unknown - will attempt update)"
        else di as text "(yaml.ado v`yaml_version' found, but v`minversion'+ required)"
    }

    *---------------------------------------------------------------------------
    * Step 2: install from the first source whose yaml meets minversion
    *---------------------------------------------------------------------------
    if (!`ok') {
        foreach src of local sources {
            if ("`src'" == "ssc") local peek "http://fmwww.bc.edu/repec/bocode/y/yaml.ado"
            else local peek "`src'/y/yaml.ado"

            * Read the source's version before installing anything from it
            tempfile peekf
            capture copy `"`peek'"' "`peekf'", replace
            if (_rc != 0) {
                if ("`quiet'" == "") di as text `"(could not read yaml from `src' - skipped)"'
                continue
            }
            _unicefdata_parse_yaml_version "`peekf'"
            local src_version "`r(version)'"
            if ("`src_version'" == "") {
                if ("`quiet'" == "") di as text `"(yaml version unknown at `src' - skipped)"'
                continue
            }
            _unicefdata_compare_versions "`src_version'" "`minversion'"
            if (r(newer) == 1) {
                if ("`quiet'" == "") di as text `"(`src' has yaml v`src_version', older than v`minversion' - skipped)"'
                continue
            }

            if ("`quiet'" == "") di as text `"(installing yaml v`src_version' from `src'...)"'
            if ("`src'" == "ssc") capture ssc install yaml, replace
            else capture net install yaml, from(`"`src'"') replace force
            if (_rc != 0) {
                if ("`quiet'" == "") di as text `"(install from `src' failed with r(`=_rc') - skipped)"'
                continue
            }

            * Check what Stata finds now, not what was installed
            _unicefdata_yaml_found "`minversion'"
            local yaml_fn "`r(fn)'"
            local yaml_version "`r(version)'"
            local ok = r(ok)
            if (`ok') {
                local install_source `"`src'"'
                if ("`quiet'" == "") di as result "yaml.ado v`yaml_version' installed from `src'"
            }
            * Installed, but another copy comes first on the adopath: another
            * source would be shadowed too
            continue, break
        }
    }

    if (!`ok') {
        _unicefdata_compare_versions "`pin'" "`minversion'"
        local fix_url = cond(r(newer) == 1, "`main_url'", "`pin_url'")
        di as error "yaml v`minversion' or later is required, and none could be installed."
        if ("`yaml_fn'" != "") {
            local shown = cond("`yaml_version'" == "", "of unknown version", "v`yaml_version'")
            di as error `"  Stata finds yaml.ado `shown' at: `yaml_fn'"'
            di as error "  A copy earlier on the adopath is used before the one unicefdata"
            di as error "  installs (see {cmd:adopath}). Remove or update that copy."
        }
        di as text "To update yaml:"
        di as text `"  . net install yaml, from("`fix_url'") replace force"'
        exit 601
    }

    return local installed "1"
    return local version "`yaml_version'"
    return local source `"`install_source'"'
    return local file `"`yaml_fn'"'
    return scalar needed_install = `needs_install'
end


*******************************************************************************
* Helper: the yaml.ado Stata finds, its version, and whether it meets the
* minimum. r(fn) is "" when there is none; r(ok) = 0 when the version is
* unknown.
*******************************************************************************
program define _unicefdata_yaml_found, rclass
    version 14.0
    args minversion

    local fn ""
    local version ""
    local ok = 0
    capture findfile yaml.ado
    if (_rc == 0) {
        local fn `"`r(fn)'"'
        _unicefdata_parse_yaml_version `"`fn'"'
        local version "`r(version)'"
        if ("`version'" != "") {
            _unicefdata_compare_versions "`version'" "`minversion'"
            local ok = (r(newer) == 0)
        }
    }
    return local fn `"`fn'"'
    return local version "`version'"
    return scalar ok = `ok'
end


*******************************************************************************
* Helper: Parse yaml.ado version from file header
*******************************************************************************
program define _unicefdata_parse_yaml_version, rclass
    version 14.0
    args yaml_path

    local version ""

    tempname fh
    capture file open `fh' using "`yaml_path'", read
    if (_rc != 0) {
        return local version ""
        exit
    }

    * Read first 20 lines looking for version pattern
    forvalues i = 1/20 {
        file read `fh' line
        if r(eof) continue, break

        * Look for patterns like:
        *   *! v 1.9.0
        *   *! yaml v1.9.0
        *   * v1.9.0
        if regexm(`"`line'"', "v[ ]*([0-9]+\.[0-9]+\.[0-9]+)") {
            local version = regexs(1)
            continue, break
        }
    }

    file close `fh'
    return local version "`version'"
end


*******************************************************************************
* Helper: Compare two semantic versions (MAJOR.MINOR.PATCH)
* Returns r(newer) = 1 if v2 > v1
*******************************************************************************
capture program drop _unicefdata_compare_versions
program define _unicefdata_compare_versions, rclass
    version 14.0
    args v1 v2

    tokenize "`v1'", parse(".")
    local v1a = real("`1'")
    local v1b = real("`3'")
    local v1c = real("`5'")

    tokenize "`v2'", parse(".")
    local v2a = real("`1'")
    local v2b = real("`3'")
    local v2c = real("`5'")

    local newer = 0
    if (`v2a' > `v1a') local newer = 1
    else if (`v2a' == `v1a') {
        if (`v2b' > `v1b') local newer = 1
        else if (`v2b' == `v1b') {
            if (`v2c' > `v1c') local newer = 1
        }
    }

    return scalar newer = `newer'
end
