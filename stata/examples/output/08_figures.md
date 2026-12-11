# 08 Figures

Three charts drawn from the data: a time series, a bar chart and a scatter plot.

Rendered with unicefData 3.0.0, Stata 17 (MP)

[All examples](../README.md) · [unicefData README](../../../README.md) · This page in [R](../../../r/examples/output/08_figures.md) · [Python](../../../python/examples/output/08_figures.md) · **Stata**

Income group colours (RGB): Low income #d7191c, Lower middle income #fdae61, Upper middle income #abd9e9, High income #2c7bb6, no income group #999999.

```stata
local low    "215 25 28"
local lower  "253 174 97"
local upper  "171 217 233"
local high   "44 123 182"
local nogroup "153 153 153"
```

## Figure 1: under-five mortality over time

Under-five mortality (CME_MRY0T4) for Albania, Brazil, Germany, India, Nigeria and the United States, 2000 to 2024.

```stata
unicefdata, indicator(CME_MRY0T4) countries(ALB BRA DEU IND NGA USA) year(2000:2024) clear
```

```text
Auto-detected dataflow 'CME'
Fetching page 1...
Note: CME_MRY0T4 - defaults applied; other values are available:
  sex: _T (default); also F M
  wealth: _T (default); also Q1 Q2 Q3 Q4 Q5
  Select them with the option, e.g. sex(F), or ALL for every value.

----------------------------------------------------------------------
 Indicator: CME_MRY0T4  |  Dataflow: CME
----------------------------------------------------------------------
 Name:         Under-five mortality rate
 Description:  Probability of dying between birth and exactly 5 years of age, expressed
 Observations: 150
----------------------------------------------------------------------

Tip: Use unicefdata, info(CME_MRY0T4) for full metadata, API query, and disaggregation codes
----------------------------------------------------------------------

  RDM Reference Metadata: CME_MRY0T4
    Probability of dying between birth and exactly 5 years of age, expressed per 1,000 live births
    Sector:    Child mortality
    SDG:       yes  (target 3.2.1)
    Why it matters
      Mortality rates among young children are a key output indicator for child health and well-being, and, more
      broadly, for social and economic development. This is a closely watched public health indicator because it
      reflects the access of children and communities to basic health interventions such as vaccination, medical
      treatment of infectious diseases and adequate nutrition.
    Concepts
      The under-five mortality rate as defined here is, strictly speaking, not a rate (i.e. the number of deaths
      divided by the number of population at risk during a certain period of time), but a probability of death derived
      from a life table and expressed as a rate per 1000 live births.
    Computation method (paragraph 1 of 5 — fullmetadata for all)
      The UN Inter-agency Group for Child Mortality Estimation (UN IGME) estimates are derived from national data from
      censuses, surveys or vital registration systems. The UN IGME does not use any covariates to derive its
      estimates. It only applies a curve fitting method to good-quality empirical data to derive trend estimates after
      data quality assessment. In most cases, the UN IGME estimates are close to the underlying data. The UN IGME aims
      to minimize the errors for each estimate, harmonize trends over time and produce up-to-date and properly
      assessed estimates. The UN IGME applies the Bayesian B-splines bias-reduction model to empirical data to derive
      trend estimates of under-five mortality for all countries. See references for details.
    Limitations (paragraph 1 of 2 — fullmetadata for all)
      The UN IGME estimates are derived based on national data. Countries often use a single source as their official
      estimates or apply methods different from the UN IGME methods to derive estimates. The differences between the
      UN IGME estimates and national official estimates are usually not large if empirical data has good quality.
    Tip: unicefdata describe, indicator(CME_MRY0T4) for the full RDM record
    RDM record: https://rdmapi.unicef.org/api/indicators/CME_MRY0T4
```

```stata
quietly levelsof iso3
display _N " rows, " r(r) " countries"
```

```text
150 rows, 6 countries
```

```stata
save_csv 08_fig1_timeseries
```

```text
Saved validation/data/stata/08_fig1_timeseries.csv (150 rows)
```

```stata
encode country, generate(country_id)
xtset country_id period
```

```text
Panel variable: country_id (strongly balanced)
 Time variable: period, 2000 to 2024
         Delta: 1 unit
```

```stata
xtline value, overlay title("Under-5 mortality rate, 2000-2024") ///
    xtitle("Year") ytitle("Deaths per 1,000 live births") xsize(10) ysize(5.6)
graph export "output/figures/fig01_timeseries.png", width(1000) replace
```

```text
file output/figures/fig01_timeseries.png saved as PNG format
```

![Under-5 mortality rate, 2000-2024](figures/fig01_timeseries.png)

## Figure 2: the latest value, by income group

The latest under-five mortality value for ten countries, 2015 to 2024, coloured by World Bank income group.

```stata
unicefdata, indicator(CME_MRY0T4) countries(ALB BRA CHN DEU ETH IND MEX NGA USA ZAF) ///
    year(2015:2024) latest addmeta(income_group) clear
```

```text
Auto-detected dataflow 'CME'
Fetching page 1...
Note: CME_MRY0T4 - defaults applied; other values are available:
  sex: _T (default); also F M
  wealth: _T (default); also Q1 Q2 Q3 Q4 Q5
  Select them with the option, e.g. sex(F), or ALL for every value.

----------------------------------------------------------------------
 Indicator: CME_MRY0T4  |  Dataflow: CME
----------------------------------------------------------------------
 Name:         Under-five mortality rate
 Description:  Probability of dying between birth and exactly 5 years of age, expressed
 Observations: 10
----------------------------------------------------------------------

Tip: Use unicefdata, info(CME_MRY0T4) for full metadata, API query, and disaggregation codes
----------------------------------------------------------------------

  RDM Reference Metadata: CME_MRY0T4
    Probability of dying between birth and exactly 5 years of age, expressed per 1,000 live births
    Sector:    Child mortality
    SDG:       yes  (target 3.2.1)
    Why it matters
      Mortality rates among young children are a key output indicator for child health and well-being, and, more
      broadly, for social and economic development. This is a closely watched public health indicator because it
      reflects the access of children and communities to basic health interventions such as vaccination, medical
      treatment of infectious diseases and adequate nutrition.
    Concepts
      The under-five mortality rate as defined here is, strictly speaking, not a rate (i.e. the number of deaths
      divided by the number of population at risk during a certain period of time), but a probability of death derived
      from a life table and expressed as a rate per 1000 live births.
    Computation method (paragraph 1 of 5 — fullmetadata for all)
      The UN Inter-agency Group for Child Mortality Estimation (UN IGME) estimates are derived from national data from
      censuses, surveys or vital registration systems. The UN IGME does not use any covariates to derive its
      estimates. It only applies a curve fitting method to good-quality empirical data to derive trend estimates after
      data quality assessment. In most cases, the UN IGME estimates are close to the underlying data. The UN IGME aims
      to minimize the errors for each estimate, harmonize trends over time and produce up-to-date and properly
      assessed estimates. The UN IGME applies the Bayesian B-splines bias-reduction model to empirical data to derive
      trend estimates of under-five mortality for all countries. See references for details.
    Limitations (paragraph 1 of 2 — fullmetadata for all)
      The UN IGME estimates are derived based on national data. Countries often use a single source as their official
      estimates or apply methods different from the UN IGME methods to derive estimates. The differences between the
      UN IGME estimates and national official estimates are usually not large if empirical data has good quality.
    Tip: unicefdata describe, indicator(CME_MRY0T4) for the full RDM record
    RDM record: https://rdmapi.unicef.org/api/indicators/CME_MRY0T4
```

```stata
quietly levelsof iso3
display _N " rows, " r(r) " countries"
```

```text
10 rows, 10 countries
```

```stata
list iso3 country period value income_group, clean noobs
```

```text
    iso3         country   period       value          income_group
     ALB         Albania     2024   9.2270803   Upper middle income
     BRA          Brazil     2024   14.216972   Upper middle income
     CHN           China     2024    5.723935   Upper middle income
     DEU         Germany     2024   3.7112224           High income
     ETH        Ethiopia     2024   44.504464            Low income
     IND           India     2024     26.5799   Lower middle income
     MEX          Mexico     2024   13.052243   Upper middle income
     NGA         Nigeria     2024   115.64943   Lower middle income
     USA   United States     2024   6.4724627           High income
     ZAF    South Africa     2024   35.064691   Upper middle income
```

```stata
save_csv 08_fig2_latest
```

```text
Saved validation/data/stata/08_fig2_latest.csv (10 rows)
```

```stata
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
```

```text
file output/figures/fig02_barchart.png saved as PNG format
```

![Under-5 mortality rate, latest year](figures/fig02_barchart.png)

## Figure 3: neonatal and under-five mortality

The latest neonatal (CME_MRM0) and under-five (CME_MRY0T4) mortality values for every country, 2015 to 2024, one column per indicator, coloured by income group, with a least-squares line.

```stata
unicefdata, indicator(CME_MRM0 CME_MRY0T4) year(2015:2024) latest wide_indicators ///
    addmeta(income_group) clear
```

```text
Note: CME_MRM0 CME_MRY0T4 - defaults applied; other values are available:
  sex: _T (default); also F M
  wealth: _T (default); also Q1 Q2 Q3 Q4 Q5
  Select them with the option, e.g. sex(F), or ALL for every value.

----------------------------------------------------------------------
Retrieved 2 indicators from dataflow CME
----------------------------------------------------------------------
 Observations: 269
----------------------------------------------------------------------

  RDM Reference Metadata: CME_MRM0
    The neonatal mortality rate is the probability that a child born in a specific year or period will die during the
      first 28 completed days of life if subject ...
    Sector:    Child mortality
    SDG:       yes  (target 3.2.2)
    Why it matters
      Mortality rates among young children are a key output indicator for child health and well-being, and, more
      broadly, for social and economic development. This is a closely watched public health indicator because it
      reflects the access of children and communities to basic health interventions such as vaccination, medical
      treatment of infectious diseases and adequate nutrition.
    Computation method (paragraph 1 of 5 — fullmetadata for all)
      The UN Inter-agency Group for Child Mortality Estimation (UN IGME) estimates are derived from nationally
      representative data from censuses, surveys or vital registration systems. The UN IGME does not use any
      covariates to derive its estimates. It only applies a curve fitting method to good-quality empirical data to
      derive trend estimates after data quality assessment. In most cases, the UN IGME estimates are close to the
      underlying data. The UN IGME aims to minimize the errors for each estimate, harmonize trends over time and
      produce up-to-date and properly assessed estimates. The UN IGME produces neonatal mortality rate estimates with
      a Bayesian spline regression model which models the ratio of neonatal mortality rate / (under-five mortality
      rate - neonatal mortality rate). Estimates of NMR are obtained by recombining the estimates of the ratio with
      the UN IGME-estimated under-five mortality rate. See the references for details.
    Limitations (paragraph 1 of 2 — fullmetadata for all)
      The UN IGME estimates are derived based on national data. Countries often use a single source as their official
      estimates or apply methods different from the UN IGME methods to derive estimates. The differences between the
      UN IGME estimates and national official estimates are usually not large if empirical data has good quality.
    Tip: unicefdata describe, indicator(CME_MRM0) for the full RDM record
    RDM record: https://rdmapi.unicef.org/api/indicators/CME_MRM0

  RDM Reference Metadata: CME_MRY0T4
    Probability of dying between birth and exactly 5 years of age, expressed per 1,000 live births
    Sector:    Child mortality
    SDG:       yes  (target 3.2.1)
    Why it matters
      Mortality rates among young children are a key output indicator for child health and well-being, and, more
      broadly, for social and economic development. This is a closely watched public health indicator because it
      reflects the access of children and communities to basic health interventions such as vaccination, medical
      treatment of infectious diseases and adequate nutrition.
    Concepts
      The under-five mortality rate as defined here is, strictly speaking, not a rate (i.e. the number of deaths
      divided by the number of population at risk during a certain period of time), but a probability of death derived
      from a life table and expressed as a rate per 1000 live births.
    Computation method (paragraph 1 of 5 — fullmetadata for all)
      The UN Inter-agency Group for Child Mortality Estimation (UN IGME) estimates are derived from national data from
      censuses, surveys or vital registration systems. The UN IGME does not use any covariates to derive its
      estimates. It only applies a curve fitting method to good-quality empirical data to derive trend estimates after
      data quality assessment. In most cases, the UN IGME estimates are close to the underlying data. The UN IGME aims
      to minimize the errors for each estimate, harmonize trends over time and produce up-to-date and properly
      assessed estimates. The UN IGME applies the Bayesian B-splines bias-reduction model to empirical data to derive
      trend estimates of under-five mortality for all countries. See references for details.
    Limitations (paragraph 1 of 2 — fullmetadata for all)
      The UN IGME estimates are derived based on national data. Countries often use a single source as their official
      estimates or apply methods different from the UN IGME methods to derive estimates. The differences between the
      UN IGME estimates and national official estimates are usually not large if empirical data has good quality.
    Tip: unicefdata describe, indicator(CME_MRY0T4) for the full RDM record
    RDM record: https://rdmapi.unicef.org/api/indicators/CME_MRY0T4
```

```stata
quietly levelsof iso3
display _N " rows, " r(r) " countries"
```

```text
269 rows, 269 countries
```

```stata
list if _n <= 5, clean noobs
```

```text
    iso3       country   period   geo_type    CME_MRM0   CME_MRY~4          income_group   income~e
     AFG   Afghanistan     2024    country   33.136734   53.032021            Low income      WB_LI
     AGO        Angola     2024    country   18.121246   48.999664   Lower middle income     WB_LMI
     AIA      Anguilla     2024    country   2.9485068   5.6077294               Unknown
     ALB       Albania     2024    country   6.7351942   9.2270803   Upper middle income     WB_UMI
     AND       Andorra     2024    country   1.2454661   2.5071337           High income      WB_HI
```

```stata
save_csv 08_fig3_scatter
```

```text
Saved validation/data/stata/08_fig3_scatter.csv (269 rows)
```

```stata
quietly regress CME_MRY0T4 CME_MRM0
display "Least-squares line: under-5 = " %4.2f _b[_cons] " + " %4.2f _b[CME_MRM0] " x neonatal (" e(N) " points)"
```

```text
Least-squares line: under-5 = -4.31 + 2.54 x neonatal (269 points)
```

```stata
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
```

```text
file output/figures/fig03_scatter.png saved as PNG format
```

![Neonatal and under-5 mortality, latest year](figures/fig03_scatter.png)

---

[← 07 Country aggregates](07_country_aggregates.md) · [All examples](../README.md) · [09 Errors and empty results →](09_errors_empty.md)
