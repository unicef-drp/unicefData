*******************************************************************************
* _unicef_add_country_name.ado
*! v 1.0.2  05Dec2026               by Joao Pedro Azevedo (UNICEF)
* Add the `country` column (ISO3 -> country name) to the data in memory.
*
* WHY THIS EXISTS
* ---------------
* `country` is the second column of the cross-platform output (README.md,
* "Output columns"; docs/SCHEMA_SPECIFICATION.md), and both Python and R return it on every
* fetch. Stata did not: unicefdata.ado gated its country merge on
* `_unicefdata_countries.dta`, a file the package has never shipped, so the
* whole block was skipped in silence and a Stata fetch came back with 12
* columns where Python and R returned 21. The help text documented `country`
* throughout, which made the gap look like a documentation error rather than a
* missing file (roadmap R6).
*
* The package DOES ship `_unicefdata_countries.yaml` (454 countries), synced
* from CL_COUNTRY, so this reads that instead - one source of truth, no binary
* artifact to keep in step, and the same data-driven direction as the region /
* income / continent helpers (roadmap decision 7).
*
* Values travel from the YAML into the variable via Mata st_sstore(), never
* through a macro expression, so a country name containing a quote or an
* apostrophe (e.g. "Cote d'Ivoire") cannot break parsing. The variable itself
* is created by st_addvar() at the width the longest matched name needs.
*
* Usage:
*     _unicef_add_country_name            // adds `country` after iso3
*     _unicef_add_country_name, verbose
*
* Silent no-op when: there is no `iso3` variable, `country` already exists, or
* the countries YAML cannot be found. Never errors a fetch.
*******************************************************************************

program define _unicef_add_country_name, rclass
    version 14.0

    syntax [, VERBOSE]

    quietly {
        return scalar added = 0
        return scalar matched = 0

        capture confirm variable iso3
        if (_rc != 0) {
            if ("`verbose'" != "") noi di as text "  (no iso3 variable; skipping country names)"
            exit 0
        }
        capture confirm variable country
        if (_rc == 0) {
            if ("`verbose'" != "") noi di as text "  (country already present; leaving it)"
            exit 0
        }

        * ------------------------------------------------------------------
        * Locate the shipped countries YAML
        * ------------------------------------------------------------------
        local _yaml ""
        capture findfile _unicefdata_countries.yaml
        if (_rc == 0) local _yaml "`r(fn)'"
        if ("`_yaml'" == "") {
            local _cand "`c(sysdir_plus)'_/_unicefdata_countries.yaml"
            capture confirm file "`_cand'"
            if (_rc == 0) local _yaml "`_cand'"
        }
        if ("`_yaml'" == "") {
            if ("`verbose'" != "") noi di as text "  (countries YAML not found; skipping country names)"
            exit 0
        }

        * ------------------------------------------------------------------
        * Build the lookup in Mata and apply it
        * ------------------------------------------------------------------
        * The variable is created inside Mata at the width the longest matched
        * name actually needs: pre-creating it here as str# truncated every
        * value to that width (a str1 gen turned "Brazil" into "B").
        * Silent by default, per this program's contract: `noisily` would leak
        * Mata error output into an ordinary fetch. Diagnostics only on request.
        if ("`verbose'" != "") {
            capture noisily mata: _unicef_country_names("`_yaml'")
        }
        else {
            capture mata: _unicef_country_names("`_yaml'")
        }
        if (_rc != 0) {
            capture drop country
            if ("`verbose'" != "") noi di as text "  (country name lookup failed; leaving data unchanged)"
            exit 0
        }

        capture confirm variable country
        if (_rc != 0) exit 0

        count if country != ""
        local _matched = r(N)

        order iso3 country
        label variable country "Country name"

        return scalar added = 1
        return scalar matched = `_matched'

        if ("`verbose'" != "") {
            count
            noi di as text "  country names: " as result "`_matched'" ///
                as text " of " as result "`r(N)'" as text " observations matched"
        }
    }
end


*******************************************************************************
* Mata: parse `countries:` (ISO3 -> name) and fill the variable.
*
* NOTE ON VISIBILITY: Mata functions compiled inside an ado-file are PRIVATE to
* that ado-file, which is why this lives here rather than being shared.
*******************************************************************************

capture mata: mata drop _unicef_country_names()

mata:

void _unicef_country_names(string scalar fname)
{
    real scalar    fh, n, in_block, cpos, i, N, maxlen, idx
    string scalar  line, trimmed, key, val, q, dq
    transmorphic   map
    string colvector iso, out

    map = asarray_create("string", 1)
    q   = "'"
    dq  = char(34)

    fh = _fopen(fname, "r")
    if (fh < 0) return

    in_block = 0
    while ((line = fget(fh)) != J(0, 0, "")) {
        n = strlen(line)
        if (n > 0 & substr(line, n, 1) == char(13)) line = substr(line, 1, n - 1)

        if (in_block == 0) {
            if (strtrim(line) == "countries:") in_block = 1
            continue
        }

        // a top-level key ends the block
        if (strtrim(line) != "" & substr(line, 1, 1) != " ") break

        trimmed = strtrim(line)
        if (trimmed == "") continue

        cpos = strpos(trimmed, ":")
        if (cpos < 2) continue

        key = strtrim(substr(trimmed, 1, cpos - 1))
        val = strtrim(substr(trimmed, cpos + 1, .))

        // strip surrounding YAML quotes and unescape a doubled single quote
        if (strlen(val) >= 2) {
            if ((substr(val, 1, 1) == q  & substr(val, strlen(val), 1) == q) |
                (substr(val, 1, 1) == dq & substr(val, strlen(val), 1) == dq)) {
                val = substr(val, 2, strlen(val) - 2)
                val = subinstr(val, q + q, q)
            }
        }
        if (key != "" & val != "") asarray(map, strupper(key), val)
    }
    fclose(fh)

    // Resolve every row first, then create the variable at exactly the width
    // the longest matched name needs. st_sstore never interpolates, so a name
    // containing a quote or apostrophe is stored verbatim.
    iso = st_sdata(., "iso3")
    N   = rows(iso)
    out = J(N, 1, "")
    maxlen = 1
    for (i = 1; i <= N; i++) {
        if (asarray_contains(map, strupper(strtrim(iso[i])))) {
            out[i] = asarray(map, strupper(strtrim(iso[i])))
            if (strlen(out[i]) > maxlen) maxlen = strlen(out[i])
        }
    }
    idx = st_addvar("str" + strofreal(maxlen), "country")
    st_sstore(., idx, out)
}

end
