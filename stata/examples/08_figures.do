*' # 08 Figures
*'
*' Three charts drawn from the data: a time series, a bar chart and a scatter plot.

run _setup.do

*' Income group colours (RGB): Low income #d7191c, Lower middle income #fdae61, Upper middle income #abd9e9, High income #2c7bb6, no income group #999999.

local low    "215 25 28"
local lower  "253 174 97"
local upper  "171 217 233"
local high   "44 123 182"
local nogroup "153 153 153"

*' ## Figure 1: under-five mortality over time
*'
*' Under-five mortality (CME_MRY0T4) for Albania, Brazil, Germany, India, Nigeria and the United States, 2000 to 2024.

unicefdata, indicator(CME_MRY0T4) countries(ALB BRA DEU IND NGA USA) year(2000:2024) clear
quietly levelsof iso3
display _N " rows, " r(r) " countries"
save_csv 08_fig1_timeseries

encode country, generate(country_id)
xtset country_id period
xtline value, overlay title("Under-5 mortality rate, 2000-2024") ///
    xtitle("Year") ytitle("Deaths per 1,000 live births") xsize(10) ysize(5.6)
graph export "output/figures/fig01_timeseries.png", width(1000) replace

*' ![Under-5 mortality rate, 2000-2024](figures/fig01_timeseries.png)

*' ## Figure 2: the latest value, by income group
*'
*' The latest under-five mortality value for ten countries, 2015 to 2024, coloured by World Bank income group.

unicefdata, indicator(CME_MRY0T4) countries(ALB BRA CHN DEU ETH IND MEX NGA USA ZAF) ///
    year(2015:2024) latest addmeta(income_group) clear
quietly levelsof iso3
display _N " rows, " r(r) " countries"
list iso3 country period value income_group, clean noobs
save_csv 08_fig2_latest

* One bar per country, sorted by value, labelled with the country name
sort value
generate rank = _n
forvalues i = 1/`=_N' {
    label define rank `i' "`=country[`i']'", add
}
label values rank rank
generate value_label = string(value, "%4.1f")

local bar "horizontal barwidth(0.8) fintensity(100)"
twoway (bar value rank if income_group == "Low income", `bar' color("`low'"))            ///
       (bar value rank if income_group == "Lower middle income", `bar' color("`lower'"))  ///
       (bar value rank if income_group == "Upper middle income", `bar' color("`upper'"))  ///
       (bar value rank if income_group == "High income", `bar' color("`high'"))          ///
       (scatter rank value, msymbol(none) mlabel(value_label) mlabposition(3) mlabcolor(black)), ///
    ylabel(1(1)`=_N', valuelabel angle(0) noticks) ytitle("")                               ///
    xtitle("Deaths per 1,000 live births") title("Under-5 mortality rate, latest year")     ///
    legend(order(1 "Low income" 2 "Lower middle income" 3 "Upper middle income"             ///
                 4 "High income") rows(2))                                                  ///
    xsize(10) ysize(5.6)
graph export "output/figures/fig02_barchart.png", width(1000) replace

*' ![Under-5 mortality rate, latest year](figures/fig02_barchart.png)

*' ## Figure 3: neonatal and under-five mortality
*'
*' The latest neonatal (CME_MRM0) and under-five (CME_MRY0T4) mortality values for every country, 2015 to 2024, one column per indicator, coloured by income group, with a least-squares line.

unicefdata, indicator(CME_MRM0 CME_MRY0T4) year(2015:2024) latest wide_indicators ///
    addmeta(income_group) clear
quietly levelsof iso3
display _N " rows, " r(r) " countries"
list if _n <= 5, clean noobs
save_csv 08_fig3_scatter

quietly regress CME_MRY0T4 CME_MRM0
display "Least-squares line: under-5 = " %4.2f _b[_cons] " + " %4.2f _b[CME_MRM0] " x neonatal (" e(N) " points)"

twoway (scatter CME_MRY0T4 CME_MRM0 if income_group == "Low income", mcolor("`low'"))           ///
       (scatter CME_MRY0T4 CME_MRM0 if income_group == "Lower middle income", mcolor("`lower'")) ///
       (scatter CME_MRY0T4 CME_MRM0 if income_group == "Upper middle income", mcolor("`upper'")) ///
       (scatter CME_MRY0T4 CME_MRM0 if income_group == "High income", mcolor("`high'"))         ///
       (scatter CME_MRY0T4 CME_MRM0 if !inlist(income_group, "Low income", "Lower middle income",   ///
                "Upper middle income", "High income"), mcolor("`nogroup'"))                     ///
       (lfit CME_MRY0T4 CME_MRM0, lcolor(black)),                                                ///
    title("Neonatal and under-5 mortality, latest year")                                         ///
    xtitle("Neonatal mortality rate (deaths per 1,000 live births)")                             ///
    ytitle("Under-5 mortality rate (deaths per 1,000 live births)")                              ///
    legend(order(1 "Low income" 2 "Lower middle income" 3 "Upper middle income"                  ///
                 4 "High income" 5 "No income group") rows(2))                                   ///
    xsize(10) ysize(5.6)
graph export "output/figures/fig03_scatter.png", width(1000) replace

*' ![Neonatal and under-5 mortality, latest year](figures/fig03_scatter.png)
