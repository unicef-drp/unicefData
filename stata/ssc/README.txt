unicefData: Stata module for accessing UNICEF SDMX indicators

Version: 3.2.0 (14Dec2026)

This package downloads indicator data from the UNICEF Data Warehouse using the
SDMX REST API. It covers 748+ indicators on child health, nutrition,
education, protection, HIV/AIDS, WASH, and more. The same call returns the
same data in Stata, Python and R.

MAIN FEATURES:
- Download data by indicator, geography, and time period
- One default for every dimension (its total, _T, where it is served) and one
  rule for selecting disaggregations: one code, several, or ALL
- An empty result says why (for example, the country is not served, or a
  selection matched nothing)
- Indicator metadata (definition, SDG target, custodian, sources) after each
  download
- Discovery tools: search, indicators, flows, info
- Country classifications (UNICEF, World Bank, WHO and UNSD regions, income
  group, SIDS, LDC, LLDC) via addmeta()
- Multiple output formats: long, wide, wide_indicators
- Automatic dataflow detection from indicator codes
- Metadata and dataflow schemas installed on first use; sync with
  unicefdata_sync
- Stata 16+ frames support for faster discovery

REQUIREMENTS:
- Stata 14.0+ (Stata 16+ recommended for frames support)
- The yaml package 3.0.1+ for faster search() on Stata 16+ (installed from
  GitHub on first use; not part of this package)

INSTALLATION:

From SSC:
  ssc install unicefdata, replace

From GitHub:
  net install unicefdata, from("https://raw.githubusercontent.com/unicef-drp/unicefData/main/stata") replace

No setup command is needed: the first download installs the metadata files.

EXAMPLE USAGE:

  * Under-five mortality for all countries
  unicefdata, indicator(CME_MRY0T4) clear

  * Search for nutrition indicators
  unicefdata, search(nutrition)

  * Latest values for girls and boys
  unicefdata, indicator(NT_ANT_HAZ_NE2) sex(F M) latest clear

  * Add region and income group columns
  unicefdata, indicator(CME_MRY0T4) latest addmeta(region income_group) clear

  * See all available dataflows
  unicefdata, flows

DOCUMENTATION:
  help unicefdata
  help unicefdata_examples
  help unicefdata_whatsnew
  help unicefdata_sync
  help unicefdata_xmltoyaml
  help unicefdata_xmltoyaml_py
  help get_sdmx

AUTHOR:
  Joao Pedro Azevedo (UNICEF)
  Contact: https://jpazvd.github.io

LICENSE:
  MIT License

For complete documentation and examples, visit:
https://github.com/unicef-drp/unicefData
