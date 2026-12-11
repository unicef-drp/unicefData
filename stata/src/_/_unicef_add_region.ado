*******************************************************************************
* _unicef_add_region.ado
*! v 1.1.0  20Oct2026               by Joao Pedro Azevedo (UNICEF)
* Add a UNICEF reporting-region column (string variable "region") keyed on
* the iso3 variable of the dataset in memory.
*
* Extracted from unicefdata.ado section 13 (roadmap decision 7: standalone +
* data-driven country-mapping helpers).
*
* DATA-DRIVEN PATH (preferred): reads the synced _unicefdata_countries.yaml
* and, when it carries a top-level "region_memberships:" block (UNICEF
* reporting regions, written by the metadata sync), assigns regions from it:
*
*   region_memberships:
*     <REGION_CODE>:
*       name: '<display name>'
*       members: ISO3 ISO3 ISO3 ...
*
* FALLBACK PATH: when the YAML or its memberships block is absent, the
* embedded region lists below are used - behavior is IDENTICAL to the
* pre-extraction unicefdata.ado section 13 helper (unmatched iso3 codes get
* region "Unknown").
*
* Quote-safe: YAML content is read and tokenized in Mata; values reach the
* replace commands only as region names captured via st_local().
*******************************************************************************

program define _unicef_add_region
    version 14.0

    syntax [, PROGramme GENerate(name) VERBOSE]

    * region = UNICEF reporting region at its top level (EAP, ECA, LAC, MENA,
    * NA, SA, SSA); programme = the regional-office classification (EAPRO,
    * ECARO, ESARO, LACRO, MENARO, ROSA, WCARO) under `programme_region'.
    if ("`generate'" == "") {
        local generate = cond("`programme'" != "", "programme_region", "region")
    }
    capture confirm variable iso3
    if (_rc != 0) exit 0
    capture drop `generate'

    *---------------------------------------------------------------------------
    * Data-driven path 1: the country-aggregates store (Country-and-Region-
    * Metadata ETL). Single-valued because only top-level aggregates are used;
    * unmatched countries keep the legacy "Unknown"; aggregate rows stay empty.
    *---------------------------------------------------------------------------
    local _type   = cond("`programme'" != "", "UNICEF_PROG_REG_GLOBAL", "UNICEF_REP_REG_GLOBAL")
    local _vlabel = cond("`programme'" != "", "UNICEF Programme Region", "UNICEF Region")
    capture drop `generate'_code
    capture _unicef_aggregates, assign generate(`generate') type(`_type') toplevel ///
        unknown(Unknown) varlabel(`_vlabel') `verbose'
    if (_rc == 0) {
        if (r(matched) > 0) {
            * `_code' companion: the aggregate code behind the label
            * (UNICEF_SSA, UNICEF_LACRO, ...); empty for unmatched countries
            * and for aggregate rows
            capture _unicef_aggregates, assign generate(`generate'_code) type(`_type') ///
                toplevel ascode varlabel("`_vlabel' code")
            exit
        }
    }
    capture drop `generate'
    capture drop `generate'_code
    if ("`programme'" != "") {
        * No embedded programme-region table exists: without the store the
        * columns are created empty rather than silently mislabelled.
        gen `generate' = ""
        gen `generate'_code = ""
        label variable `generate' "`_vlabel'"
        label variable `generate'_code "`_vlabel' code"
        exit
    }

    *---------------------------------------------------------------------------
    * Data-driven path 2 (legacy): region memberships from the synced countries YAML
    *---------------------------------------------------------------------------

    local _yaml ""
    capture findfile _unicefdata_countries.yaml
    if (_rc == 0) local _yaml "`r(fn)'"

    local _n_regions 0
    if ("`_yaml'" != "") {
        capture mata: _unicef_region_memberships(st_local("_yaml"))
        if (_rc != 0) local _n_regions 0
    }

    if (`_n_regions' > 0) {
        * Memberships found: assign from the YAML (UNICEF reporting regions)
        gen `generate' = ""
        forvalues i = 1/`_n_regions' {
            foreach c of local _r_members_`i' {
                capture replace `generate' = `"`_r_name_`i''"' if iso3 == "`c'"
            }
        }
        replace `generate' = "Unknown" if `generate' == ""
        label variable `generate' "UNICEF Region"
        * the countries YAML block carries no aggregate codes
        gen `generate'_code = ""
        label variable `generate'_code "UNICEF Region code"
        exit
    }

    *---------------------------------------------------------------------------
    * Fallback: embedded region lists (identical to the pre-extraction helper)
    *---------------------------------------------------------------------------

    * The embedded block below writes `region' literally; park any existing
    * `region' when a different target name was requested and rename at the end.
    local _parked ""
    if ("`generate'" != "region") {
        capture confirm variable region
        if (_rc == 0) {
            tempvar _parked
            rename region `_parked'
        }
    }

    * UNICEF regions mapping (simplified - can be expanded)
    gen region = ""

    * East Asia and Pacific
    replace region = "East Asia and Pacific" if inlist(iso3, "AUS", "BRN", "KHM", "CHN", "FJI")
    replace region = "East Asia and Pacific" if inlist(iso3, "IDN", "JPN", "KOR", "LAO", "MYS")
    replace region = "East Asia and Pacific" if inlist(iso3, "MNG", "MMR", "NZL", "PNG", "PHL")
    replace region = "East Asia and Pacific" if inlist(iso3, "SGP", "THA", "TLS", "VNM")

    * Europe and Central Asia
    replace region = "Europe and Central Asia" if inlist(iso3, "ALB", "ARM", "AZE", "BLR", "BIH")
    replace region = "Europe and Central Asia" if inlist(iso3, "BGR", "HRV", "CZE", "EST", "GEO")
    replace region = "Europe and Central Asia" if inlist(iso3, "HUN", "KAZ", "KGZ", "LVA", "LTU")
    replace region = "Europe and Central Asia" if inlist(iso3, "MDA", "MNE", "MKD", "POL", "ROU")
    replace region = "Europe and Central Asia" if inlist(iso3, "RUS", "SRB", "SVK", "SVN", "TJK")
    replace region = "Europe and Central Asia" if inlist(iso3, "TUR", "TKM", "UKR", "UZB")

    * Latin America and Caribbean
    replace region = "Latin America and Caribbean" if inlist(iso3, "ARG", "BLZ", "BOL", "BRA", "CHL")
    replace region = "Latin America and Caribbean" if inlist(iso3, "COL", "CRI", "CUB", "DOM", "ECU")
    replace region = "Latin America and Caribbean" if inlist(iso3, "SLV", "GTM", "GUY", "HTI", "HND")
    replace region = "Latin America and Caribbean" if inlist(iso3, "JAM", "MEX", "NIC", "PAN", "PRY")
    replace region = "Latin America and Caribbean" if inlist(iso3, "PER", "SUR", "TTO", "URY", "VEN")

    * Middle East and North Africa
    replace region = "Middle East and North Africa" if inlist(iso3, "DZA", "BHR", "EGY", "IRN", "IRQ")
    replace region = "Middle East and North Africa" if inlist(iso3, "ISR", "JOR", "KWT", "LBN", "LBY")
    replace region = "Middle East and North Africa" if inlist(iso3, "MAR", "OMN", "PSE", "QAT", "SAU")
    replace region = "Middle East and North Africa" if inlist(iso3, "SYR", "TUN", "ARE", "YEM")

    * South Asia
    replace region = "South Asia" if inlist(iso3, "AFG", "BGD", "BTN", "IND", "MDV")
    replace region = "South Asia" if inlist(iso3, "NPL", "PAK", "LKA")

    * Sub-Saharan Africa
    replace region = "Sub-Saharan Africa" if inlist(iso3, "AGO", "BEN", "BWA", "BFA", "BDI")
    replace region = "Sub-Saharan Africa" if inlist(iso3, "CMR", "CPV", "CAF", "TCD", "COM")
    replace region = "Sub-Saharan Africa" if inlist(iso3, "COD", "COG", "CIV", "DJI", "GNQ")
    replace region = "Sub-Saharan Africa" if inlist(iso3, "ERI", "SWZ", "ETH", "GAB", "GMB")
    replace region = "Sub-Saharan Africa" if inlist(iso3, "GHA", "GIN", "GNB", "KEN", "LSO")
    replace region = "Sub-Saharan Africa" if inlist(iso3, "LBR", "MDG", "MWI", "MLI", "MRT")
    replace region = "Sub-Saharan Africa" if inlist(iso3, "MUS", "MOZ", "NAM", "NER", "NGA")
    replace region = "Sub-Saharan Africa" if inlist(iso3, "RWA", "STP", "SEN", "SYC", "SLE")
    replace region = "Sub-Saharan Africa" if inlist(iso3, "SOM", "ZAF", "SSD", "SDN", "TZA")
    replace region = "Sub-Saharan Africa" if inlist(iso3, "TGO", "UGA", "ZMB", "ZWE")

    * North America
    replace region = "North America" if inlist(iso3, "CAN", "USA")

    * Western Europe
    replace region = "Western Europe" if inlist(iso3, "AUT", "BEL", "DNK", "FIN", "FRA")
    replace region = "Western Europe" if inlist(iso3, "DEU", "GRC", "ISL", "IRL", "ITA")
    replace region = "Western Europe" if inlist(iso3, "LUX", "NLD", "NOR", "PRT", "ESP")
    replace region = "Western Europe" if inlist(iso3, "SWE", "CHE", "GBR")

    * Mark remaining as Unknown
    replace region = "Unknown" if region == ""

    label variable region "UNICEF Region"

    if ("`generate'" != "region") {
        rename region `generate'
        if ("`_parked'" != "") rename `_parked' region
    }
    * the embedded table carries no aggregate codes
    gen `generate'_code = ""
    label variable `generate'_code "UNICEF Region code"
end


*******************************************************************************
* Mata: quote-safe parse of the region_memberships block.
* Sets caller locals: _n_regions, and _r_name_<i> / _r_members_<i> per region.
* Leaves _n_regions at 0 when the block is absent or empty.
*******************************************************************************

capture mata: mata drop _unicef_region_memberships()

mata:

void _unicef_region_memberships(string scalar fname)
{
    real scalar   fh, n, in_block, nreg, cpos
    string scalar line, trimmed, key, val, cur_name, cur_members

    st_local("_n_regions", "0")

    fh = _fopen(fname, "r")
    if (fh < 0) return

    in_block    = 0
    nreg        = 0
    cur_name    = ""
    cur_members = ""

    while ((line = fget(fh)) != J(0, 0, "")) {
        n = strlen(line)
        if (n > 0 & substr(line, n, 1) == char(13)) line = substr(line, 1, n - 1)

        if (in_block == 0) {
            if (line == "region_memberships:") in_block = 1
            continue
        }

        // Inside the block: top-level key (no indent) ends it
        if (strtrim(line) != "" & substr(line, 1, 1) != " ") break

        trimmed = strtrim(line)
        if (trimmed == "") continue

        if (substr(line, 1, 4) == "    ") {
            // "    name: ..." / "    members: ..." for the current region
            cpos = strpos(trimmed, ":")
            if (cpos > 1 & nreg > 0) {
                key = substr(trimmed, 1, cpos - 1)
                val = strtrim(substr(trimmed, cpos + 1, .))
                // Strip surrounding YAML quotes
                if (strlen(val) >= 2) {
                    if ((substr(val, 1, 1) == "'"      & substr(val, strlen(val), 1) == "'") |
                        (substr(val, 1, 1) == char(34) & substr(val, strlen(val), 1) == char(34))) {
                        val = substr(val, 2, strlen(val) - 2)
                        val = subinstr(val, "''", "'")
                    }
                }
                if (key == "name")    st_local("_r_name_" + strofreal(nreg), val)
                if (key == "members") st_local("_r_members_" + strofreal(nreg),
                                               strtrim(subinstr(val, ",", " ")))
            }
        }
        else if (substr(line, 1, 2) == "  " & substr(line, 3, 1) != " ") {
            // "  REGION_CODE:" starts a new region
            cpos = strpos(trimmed, ":")
            if (cpos > 1) {
                nreg = nreg + 1
                st_local("_r_name_" + strofreal(nreg), "")
                st_local("_r_members_" + strofreal(nreg), "")
            }
        }
    }
    fclose(fh)

    st_local("_n_regions", strofreal(nreg))
}

end
*! v 1.1.0  20Oct2026               by Joao Pedro Azevedo (UNICEF)
* Roadmap decision 7: standalone, data-driven country-mapping helpers.
