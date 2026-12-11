*' # 04 Metadata options
*'
*' Add region, income group and indicator name columns to the data.

run _setup.do

local countries "ALB USA BRA IND NGA ETH CHN"
local years "2015:2024"

*' ## Example 1: add the region
*'
*' The latest under-five mortality value for each country, with its UNICEF region.

unicefdata, indicator(CME_MRY0T4) countries(`countries') year(`years') latest addmeta(region) clear
quietly levelsof iso3
display _N " rows, " r(r) " countries"
list iso3 country period value region, clean noobs
save_csv 04_ex1_region

*' ## Example 2: add the income group
*'
*' The same data, with the World Bank income group.

unicefdata, indicator(CME_MRY0T4) countries(`countries') year(`years') latest addmeta(income_group) clear
quietly levelsof iso3
display _N " rows, " r(r) " countries"
list iso3 country period value income_group, clean noobs
save_csv 04_ex2_income

*' ## Example 3: add the indicator name
*'
*' Under-five mortality (CME_MRY0T4) and neonatal mortality (CME_MRM0), with the name of each indicator.

unicefdata, indicator(CME_MRY0T4 CME_MRM0) countries(`countries') year(`years') latest ///
    addmeta(indicator_name) clear
quietly levelsof iso3
display _N " rows, " r(r) " countries"
list iso3 indicator indicator_name period value, clean noobs
save_csv 04_ex3_indicator_name

*' ## Example 4: several at once
*'
*' The region, the income group and the indicator name together.

unicefdata, indicator(CME_MRY0T4) countries(`countries') year(`years') latest ///
    addmeta(region income_group indicator_name) clear
quietly levelsof iso3
display _N " rows, " r(r) " countries"
list iso3 period value region income_group indicator_name, clean noobs
save_csv 04_ex4_multiple

*' ## Example 5: essential columns only
*'
*' Every year from 2015 to 2024, keeping only the essential columns.

unicefdata, indicator(CME_MRY0T4) countries(`countries') year(`years') simplify clear
quietly levelsof iso3
display _N " rows, " r(r) " countries"
describe, simple
list if _n <= 5, clean noobs
save_csv 04_ex5_simplify
