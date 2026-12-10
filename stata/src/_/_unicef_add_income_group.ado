*******************************************************************************
* _unicef_add_income_group.ado
*! v 1.1.0  20Oct2026               by Joao Pedro Azevedo (UNICEF)
* Add a World Bank income-group column (string variable "income_group")
* keyed on the iso3 variable of the dataset in memory.
*
* Extracted from unicefdata.ado section 13 (roadmap decision 7: standalone
* country-mapping helpers).  Income groups keep the embedded table as
* primary - the classification is not available from the RDM API.
*
* CLASSIFICATION: World Bank FY2023 classification (simplified).
* Unmatched iso3 codes get income_group "Unknown".
*******************************************************************************

program define _unicef_add_income_group
    version 14.0

    syntax [, VERBOSE]

    capture confirm variable iso3
    if (_rc != 0) exit 0
    capture drop income_group
    capture drop income_group_code

    *---------------------------------------------------------------------------
    * Data-driven path: World Bank income level from the country-aggregates
    * store (current classification, refreshed by the metadata sync).
    * Unmatched countries keep the legacy "Unknown"; aggregate rows stay empty.
    *---------------------------------------------------------------------------
    capture _unicef_aggregates, assign generate(income_group) type(WB_INCOME) toplevel ///
        unknown(Unknown) varlabel("World Bank Income Group") `verbose'
    if (_rc == 0) {
        if (r(matched) > 0) {
            * `_code' companion: WB_HI / WB_UMI / WB_LMI / WB_LI
            capture _unicef_aggregates, assign generate(income_group_code) type(WB_INCOME) ///
                toplevel ascode varlabel("World Bank Income Group code")
            exit
        }
    }
    capture drop income_group
    capture drop income_group_code

    *---------------------------------------------------------------------------
    * Fallback: embedded World Bank FY2023 classification (simplified); the
    * embedded table carries no aggregate codes, so the companion is empty
    *---------------------------------------------------------------------------
    gen income_group_code = ""
    label variable income_group_code "World Bank Income Group code"
    gen income_group = ""

    * High Income
    replace income_group = "High income" if inlist(iso3, "AUS", "AUT", "BEL", "CAN", "CHE")
    replace income_group = "High income" if inlist(iso3, "CHL", "CZE", "DEU", "DNK", "ESP")
    replace income_group = "High income" if inlist(iso3, "EST", "FIN", "FRA", "GBR", "GRC")
    replace income_group = "High income" if inlist(iso3, "HRV", "HUN", "IRL", "ISL", "ISR")
    replace income_group = "High income" if inlist(iso3, "ITA", "JPN", "KOR", "KWT", "LTU")
    replace income_group = "High income" if inlist(iso3, "LUX", "LVA", "NLD", "NOR", "NZL")
    replace income_group = "High income" if inlist(iso3, "POL", "PRT", "QAT", "SAU", "SGP")
    replace income_group = "High income" if inlist(iso3, "SVK", "SVN", "SWE", "TTO", "ARE")
    replace income_group = "High income" if inlist(iso3, "URY", "USA")

    * Upper-Middle Income
    replace income_group = "Upper middle income" if inlist(iso3, "ALB", "ARG", "ARM", "AZE", "BGR")
    replace income_group = "Upper middle income" if inlist(iso3, "BIH", "BLR", "BRA", "BWA", "CHN")
    replace income_group = "Upper middle income" if inlist(iso3, "COL", "CRI", "CUB", "DOM", "ECU")
    replace income_group = "Upper middle income" if inlist(iso3, "GEO", "GTM", "IDN", "IRN", "IRQ")
    replace income_group = "Upper middle income" if inlist(iso3, "JAM", "JOR", "KAZ", "LBN", "LBY")
    replace income_group = "Upper middle income" if inlist(iso3, "MEX", "MKD", "MNE", "MYS", "NAM")
    replace income_group = "Upper middle income" if inlist(iso3, "PER", "PRY", "ROU", "RUS", "SRB")
    replace income_group = "Upper middle income" if inlist(iso3, "THA", "TUR", "TKM", "ZAF")

    * Lower-Middle Income
    replace income_group = "Lower middle income" if inlist(iso3, "AGO", "BGD", "BEN", "BTN", "BOL")
    replace income_group = "Lower middle income" if inlist(iso3, "CMR", "CIV", "COG", "DJI", "EGY")
    replace income_group = "Lower middle income" if inlist(iso3, "GHA", "HND", "IND", "KEN", "KGZ")
    replace income_group = "Lower middle income" if inlist(iso3, "KHM", "LAO", "LKA", "MAR", "MDA")
    replace income_group = "Lower middle income" if inlist(iso3, "MMR", "MNG", "MRT", "NGA", "NIC")
    replace income_group = "Lower middle income" if inlist(iso3, "NPL", "PAK", "PHL", "PNG", "PSE")
    replace income_group = "Lower middle income" if inlist(iso3, "SEN", "SLV", "TJK", "TLS", "TUN")
    replace income_group = "Lower middle income" if inlist(iso3, "TZA", "UKR", "UZB", "VNM", "ZMB")
    replace income_group = "Lower middle income" if inlist(iso3, "ZWE")

    * Low Income
    replace income_group = "Low income" if inlist(iso3, "AFG", "BDI", "BFA", "CAF", "TCD")
    replace income_group = "Low income" if inlist(iso3, "COD", "ERI", "ETH", "GMB", "GIN")
    replace income_group = "Low income" if inlist(iso3, "GNB", "HTI", "LBR", "MDG", "MLI")
    replace income_group = "Low income" if inlist(iso3, "MOZ", "MWI", "NER", "RWA", "SLE")
    replace income_group = "Low income" if inlist(iso3, "SOM", "SSD", "SDN", "SYR", "TGO")
    replace income_group = "Low income" if inlist(iso3, "UGA", "YEM")

    * Mark remaining as Unknown
    replace income_group = "Unknown" if income_group == ""

    label variable income_group "World Bank Income Group"
end
*! v 1.1.0  20Oct2026               by Joao Pedro Azevedo (UNICEF)
* Roadmap decision 7: standalone country-mapping helpers.
* World Bank FY2023 classification.
