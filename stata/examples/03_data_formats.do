*' # 03 Data formats
*'
*' The same data in long and wide layouts, only the latest or most recent values, and every value as the API serves it.

run _setup.do

local countries "ALB USA BRA IND NGA"
local years "2015:2024"

*' ## Example 1: long (the default)
*'
*' One row per country and year.

unicefdata, indicator(CME_MRY0T4) countries(`countries') year(`years') long clear
quietly levelsof iso3
display _N " rows, " r(r) " countries"
list iso3 country indicator period value if _n <= 5, clean noobs
save_csv 03_ex1_long

*' ## Example 2: wide, years as columns
*'
*' One row per country, one column per year.

unicefdata, indicator(CME_MRY0T4) countries(`countries') year(`years') wide clear
display _N " rows, " c(k) " columns"
describe, simple
format yr* %6.2f
list iso3 yr*, clean noobs
save_csv 03_ex2_wide

*' ## Example 3: wide, indicators as columns
*'
*' Under-five mortality (CME_MRY0T4) and neonatal mortality (CME_MRM0): one row per country and year, one column per indicator.

unicefdata, indicator(CME_MRY0T4 CME_MRM0) countries(`countries') year(`years') wide_indicators clear
display _N " rows, " c(k) " columns"
describe, simple
list if _n <= 5, clean noobs
save_csv 03_ex3_wide_indicators

*' ## Example 4: latest value per country
*'
*' The most recent value for each country; the year can differ between countries.

unicefdata, indicator(CME_MRY0T4) countries(`countries') year(`years') latest clear
quietly levelsof iso3
display _N " rows, " r(r) " countries"
list iso3 country indicator period value, clean noobs
save_csv 03_ex4_latest

*' ## Example 5: the three most recent values
*'
*' The three most recent values for each country.

unicefdata, indicator(CME_MRY0T4) countries(`countries') year(`years') mrv(3) clear
quietly levelsof iso3
display _N " rows, " r(r) " countries"
list iso3 country indicator period value, clean noobs
save_csv 03_ex5_mrv3

*' ## Example 6: the data as served
*'
*' `raw` keeps the variables as the API serves them (`ref_area`, `time_period`, `obs_value`, ..., in lower case) and applies no default: every sex and every wealth quintile is kept, not only the totals of Example 1. The countries and years still apply.

unicefdata, indicator(CME_MRY0T4) countries(`countries') year(`years') raw clear
display _N " rows, " c(k) " columns"
describe, simple
tabulate sex wealth_quintile
save_csv 03_ex6_raw

*' ## Example 7: every value, standard names
*'
*' `nofilter` returns the same rows under the standard variable names. (Python and R have no such option; there you pass `"ALL"` for each dimension.)

unicefdata, indicator(CME_MRY0T4) countries(`countries') year(`years') nofilter clear
display _N " rows, " c(k) " columns"
tabulate sex wealth_quintile
save_csv 03_ex7_every_value
