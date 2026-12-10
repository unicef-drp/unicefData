# 08 Figures

Three charts drawn from the data: a time series, a bar chart and a scatter plot.

Rendered with unicefData 3.0.0, R 4.6.1.

[All examples](../README.md) · [unicefData README](../../../README.md) · This page in **R** · [Python](../../../python/examples/output/08_figures.md) · [Stata](../../../stata/examples/output/08_figures.md)

```r
source("_setup.R")
```

The figures use base R graphics only. Each is written to a PNG of 1000 x 560 pixels in output/figures/.
The income group colours are the same in R, Python and Stata.

```r
income_colours <- c(
  "Low income"          = "#d7191c",
  "Lower middle income" = "#fdae61",
  "Upper middle income" = "#abd9e9",
  "High income"         = "#2c7bb6"
)
missing_colour <- "#999999"
income_fill <- function(group) {
  fill <- unname(income_colours[group])
  fill[is.na(fill)] <- missing_colour
  fill
}
```

## Figure 1: under-five mortality over time

Under-five mortality (CME_MRY0T4) for Albania, Brazil, Germany, India, Nigeria and the United States, 2000 to 2024, one line per country.

```r
df <- unicefData(
  indicator = "CME_MRY0T4",
  countries = c("ALB", "BRA", "DEU", "IND", "NGA", "USA"),
  year = "2000:2024"
)
```

```text
Auto-detected dataflow 'CME'
Fetching 'CME_MRY0T4' from 'CME'...
Using metadata for CME_MRY0T4: dimensions with totals = SEX, WEALTH_QUINTILE
Note: CME_MRY0T4 - defaults applied; other values are available:
  sex: _T (default); also F M
  wealth: _T (default); also Q1 Q2 Q3 Q4 Q5
  Select them with the option, e.g. sex = "F", or "ALL" for every value.
Applied filters: sex: _T; wealth_quintile: _T (Default).
----------------------------------------------------------------------
 Indicator: CME_MRY0T4  |  Dataflow: CME
----------------------------------------------------------------------
 Name:         Under-five mortality rate
 Description:  Probability of dying between birth and exactly 5 years of age,
               expressed per 1,000 live births
 Observations: 150
----------------------------------------------------------------------
 Tip: unicefInfo("CME_MRY0T4") for full metadata, API query, and disaggregation codes
----------------------------------------------------------------------

  RDM Reference Metadata: CME_MRY0T4
    Probability of dying between birth and exactly 5 years of age, expressed
      per 1,000 live births
    Sector:    Child mortality
    SDG:       yes  (target 3.2.1)
    Why it matters
      Mortality rates among young children are a key output indicator for
      child health and well-being, and, more broadly, for social and economic
      development. This is a closely watched public health indicator because
      it reflects the access of children and communities to basic health
      interventions such as vaccination, medical treatment of infectious
      diseases and adequate nutrition.
    Concepts
      The under-five mortality rate as defined here is, strictly speaking, not
      a rate (i.e. the number of deaths divided by the number of population at
      risk during a certain period of time), but a probability of death
      derived from a life table and expressed as a rate per 1000 live births.
    Computation method (paragraph 1 of 5 - fullmetadata = TRUE for all)
      The UN Inter-agency Group for Child Mortality Estimation (UN IGME)
      estimates are derived from national data from censuses, surveys or vital
      registration systems. The UN IGME does not use any covariates to derive
      its estimates. It only applies a curve fitting method to good-quality
      empirical data to derive trend estimates after data quality assessment.
      In most cases, the UN IGME estimates are close to the underlying data.
      The UN IGME aims to minimize the errors for each estimate, harmonize
      trends over time and produce up-to-date and properly assessed estimates.
      The UN IGME applies the Bayesian B-splines bias-reduction model to
      empirical data to derive trend estimates of under-five mortality for all
      countries. See references for details.
    Limitations (paragraph 1 of 2 - fullmetadata = TRUE for all)
      The UN IGME estimates are derived based on national data. Countries
      often use a single source as their official estimates or apply methods
      different from the UN IGME methods to derive estimates. The differences
      between the UN IGME estimates and national official estimates are
      usually not large if empirical data has good quality.
    Tip: unicefDescribe("CME_MRY0T4") for the full RDM record
    RDM record: https://rdmapi.unicef.org/api/indicators/CME_MRY0T4
```

```r
cat(nrow(df), "rows,", length(unique(df$iso3)), "countries\n")
```

```text
150 rows, 6 countries
```

```r
save_csv(df, "08_fig1_timeseries")
```

```text
Saved validation/data/r/08_fig1_timeseries.csv (150 rows)
```

```r
countries <- sort(unique(df$country))
line_colours <- setNames(hcl.colors(length(countries), "Dark 3"), countries)

png("output/figures/fig01_timeseries.png", width = 1000, height = 560)
par(mar = c(5, 5, 4, 2))
plot(range(df$period), range(df$value), type = "n",
     main = "Under-5 mortality rate, 2000-2024",
     xlab = "Year", ylab = "Deaths per 1,000 live births")
grid()
for (country in countries) {
  d <- df[df$country == country, ]
  d <- d[order(d$period), ]
  lines(d$period, d$value, col = line_colours[country], lwd = 2.5)
}
legend("topright", legend = countries, col = line_colours, lwd = 2.5, bty = "n")
invisible(dev.off())
```

![Under-5 mortality rate, 2000-2024](figures/fig01_timeseries.png)

## Figure 2: the latest value, by income group

The latest under-five mortality value for ten countries, 2015 to 2024, with the income group: bars sorted by value and coloured by income group.

```r
df <- unicefData(
  indicator = "CME_MRY0T4",
  countries = c("ALB", "BRA", "CHN", "DEU", "ETH", "IND", "MEX", "NGA", "USA", "ZAF"),
  year = "2015:2024",
  latest = TRUE,
  add_metadata = "income_group"
)
```

```text
Auto-detected dataflow 'CME'
Fetching 'CME_MRY0T4' from 'CME'...
Using metadata for CME_MRY0T4: dimensions with totals = SEX, WEALTH_QUINTILE
Note: CME_MRY0T4 - defaults applied; other values are available:
  sex: _T (default); also F M
  wealth: _T (default); also Q1 Q2 Q3 Q4 Q5
  Select them with the option, e.g. sex = "F", or "ALL" for every value.
Applied filters: sex: _T; wealth_quintile: _T (Default).
----------------------------------------------------------------------
 Indicator: CME_MRY0T4  |  Dataflow: CME
----------------------------------------------------------------------
 Name:         Under-five mortality rate
 Description:  Probability of dying between birth and exactly 5 years of age,
               expressed per 1,000 live births
 Observations: 10
----------------------------------------------------------------------
 Tip: unicefInfo("CME_MRY0T4") for full metadata, API query, and disaggregation codes
----------------------------------------------------------------------

  RDM Reference Metadata: CME_MRY0T4
    Probability of dying between birth and exactly 5 years of age, expressed
      per 1,000 live births
    Sector:    Child mortality
    SDG:       yes  (target 3.2.1)
    Why it matters
      Mortality rates among young children are a key output indicator for
      child health and well-being, and, more broadly, for social and economic
      development. This is a closely watched public health indicator because
      it reflects the access of children and communities to basic health
      interventions such as vaccination, medical treatment of infectious
      diseases and adequate nutrition.
    Concepts
      The under-five mortality rate as defined here is, strictly speaking, not
      a rate (i.e. the number of deaths divided by the number of population at
      risk during a certain period of time), but a probability of death
      derived from a life table and expressed as a rate per 1000 live births.
    Computation method (paragraph 1 of 5 - fullmetadata = TRUE for all)
      The UN Inter-agency Group for Child Mortality Estimation (UN IGME)
      estimates are derived from national data from censuses, surveys or vital
      registration systems. The UN IGME does not use any covariates to derive
      its estimates. It only applies a curve fitting method to good-quality
      empirical data to derive trend estimates after data quality assessment.
      In most cases, the UN IGME estimates are close to the underlying data.
      The UN IGME aims to minimize the errors for each estimate, harmonize
      trends over time and produce up-to-date and properly assessed estimates.
      The UN IGME applies the Bayesian B-splines bias-reduction model to
      empirical data to derive trend estimates of under-five mortality for all
      countries. See references for details.
    Limitations (paragraph 1 of 2 - fullmetadata = TRUE for all)
      The UN IGME estimates are derived based on national data. Countries
      often use a single source as their official estimates or apply methods
      different from the UN IGME methods to derive estimates. The differences
      between the UN IGME estimates and national official estimates are
      usually not large if empirical data has good quality.
    Tip: unicefDescribe("CME_MRY0T4") for the full RDM record
    RDM record: https://rdmapi.unicef.org/api/indicators/CME_MRY0T4
```

```r
cat(nrow(df), "rows\n")
```

```text
10 rows
```

```r
save_csv(df, "08_fig2_latest")
```

```text
Saved validation/data/r/08_fig2_latest.csv (10 rows)
```

```r
df <- df[order(df$value), ]
groups <- names(income_colours)[names(income_colours) %in% df$income_group]

png("output/figures/fig02_barchart.png", width = 1000, height = 560)
par(mar = c(5, 10, 4, 2))
bars <- barplot(df$value, names.arg = df$country, horiz = TRUE, las = 1,
                col = income_fill(df$income_group), border = NA,
                xlim = c(0, max(df$value) * 1.12),
                main = "Under-5 mortality rate, latest year",
                xlab = "Deaths per 1,000 live births")
text(df$value, bars, sprintf("%.1f", df$value), pos = 4)
legend("bottomright", legend = groups, fill = income_colours[groups], border = NA, bty = "n")
invisible(dev.off())
```

![Under-5 mortality rate, latest year](figures/fig02_barchart.png)

## Figure 3: neonatal and under-five mortality

The latest neonatal (CME_MRM0) and under-five (CME_MRY0T4) mortality for every country, 2015 to 2024, one column per indicator, with the income group; the line is a least-squares fit.

```r
df <- unicefData(
  indicator = c("CME_MRM0", "CME_MRY0T4"),
  year = "2015:2024",
  latest = TRUE,
  format = "wide_indicators",
  add_metadata = "income_group"
)
```

```text
Auto-detected dataflow 'CME'
Fetching 'CME_MRM0' from 'CME'...
Auto-detected dataflow 'CME'
Fetching 'CME_MRY0T4' from 'CME'...
Note: this indicator - defaults applied; other values are available:
  sex: _T (default); also F M
  wealth: _T (default); also Q1 Q2 Q3 Q4 Q5
  Select them with the option, e.g. sex = "F", or "ALL" for every value.
Applied filters: sex: _T; wealth_quintile: _T (Default).
----------------------------------------------------------------------
Retrieved 2 indicators from dataflow CME
----------------------------------------------------------------------
 Observations: 269
----------------------------------------------------------------------

  RDM Reference Metadata: CME_MRM0
    The neonatal mortality rate is the probability that a child born in a
      specific year or period will die during the first 28 completed days of
      life if subject ...
    Sector:    Child mortality
    SDG:       yes  (target 3.2.2)
    Why it matters
      Mortality rates among young children are a key output indicator for
      child health and well-being, and, more broadly, for social and economic
      development. This is a closely watched public health indicator because
      it reflects the access of children and communities to basic health
      interventions such as vaccination, medical treatment of infectious
      diseases and adequate nutrition.
    Computation method (paragraph 1 of 5 - fullmetadata = TRUE for all)
      The UN Inter-agency Group for Child Mortality Estimation (UN IGME)
      estimates are derived from nationally representative data from censuses,
      surveys or vital registration systems. The UN IGME does not use any
      covariates to derive its estimates. It only applies a curve fitting
      method to good-quality empirical data to derive trend estimates after
      data quality assessment. In most cases, the UN IGME estimates are close
      to the underlying data. The UN IGME aims to minimize the errors for each
      estimate, harmonize trends over time and produce up-to-date and properly
      assessed estimates. The UN IGME produces neonatal mortality rate
      estimates with a Bayesian spline regression model which models the ratio
      of neonatal mortality rate / (under-five mortality rate - neonatal
      mortality rate). Estimates of NMR are obtained by recombining the
      estimates of the ratio with the UN IGME-estimated under-five mortality
      rate. See the references for details.
    Limitations (paragraph 1 of 2 - fullmetadata = TRUE for all)
      The UN IGME estimates are derived based on national data. Countries
      often use a single source as their official estimates or apply methods
      different from the UN IGME methods to derive estimates. The differences
      between the UN IGME estimates and national official estimates are
      usually not large if empirical data has good quality.
    Tip: unicefDescribe("CME_MRM0") for the full RDM record
    RDM record: https://rdmapi.unicef.org/api/indicators/CME_MRM0

  RDM Reference Metadata: CME_MRY0T4
    Probability of dying between birth and exactly 5 years of age, expressed
      per 1,000 live births
    Sector:    Child mortality
    SDG:       yes  (target 3.2.1)
    Why it matters
      Mortality rates among young children are a key output indicator for
      child health and well-being, and, more broadly, for social and economic
      development. This is a closely watched public health indicator because
      it reflects the access of children and communities to basic health
      interventions such as vaccination, medical treatment of infectious
      diseases and adequate nutrition.
    Concepts
      The under-five mortality rate as defined here is, strictly speaking, not
      a rate (i.e. the number of deaths divided by the number of population at
      risk during a certain period of time), but a probability of death
      derived from a life table and expressed as a rate per 1000 live births.
    Computation method (paragraph 1 of 5 - fullmetadata = TRUE for all)
      The UN Inter-agency Group for Child Mortality Estimation (UN IGME)
      estimates are derived from national data from censuses, surveys or vital
      registration systems. The UN IGME does not use any covariates to derive
      its estimates. It only applies a curve fitting method to good-quality
      empirical data to derive trend estimates after data quality assessment.
      In most cases, the UN IGME estimates are close to the underlying data.
      The UN IGME aims to minimize the errors for each estimate, harmonize
      trends over time and produce up-to-date and properly assessed estimates.
      The UN IGME applies the Bayesian B-splines bias-reduction model to
      empirical data to derive trend estimates of under-five mortality for all
      countries. See references for details.
    Limitations (paragraph 1 of 2 - fullmetadata = TRUE for all)
      The UN IGME estimates are derived based on national data. Countries
      often use a single source as their official estimates or apply methods
      different from the UN IGME methods to derive estimates. The differences
      between the UN IGME estimates and national official estimates are
      usually not large if empirical data has good quality.
    Tip: unicefDescribe("CME_MRY0T4") for the full RDM record
    RDM record: https://rdmapi.unicef.org/api/indicators/CME_MRY0T4
```

```r
cat(nrow(df), "rows,", length(unique(df$iso3)), "countries\n")
```

```text
269 rows, 269 countries
```

```r
save_csv(df, "08_fig3_scatter")
```

```text
Saved validation/data/r/08_fig3_scatter.csv (269 rows)
```

```r
fit <- lm(CME_MRY0T4 ~ CME_MRM0, data = df)
coef(fit)
```

```text
(Intercept)    CME_MRM0 
  -4.313304    2.538017 
```

```r
png("output/figures/fig03_scatter.png", width = 1000, height = 560)
par(mar = c(5, 5, 4, 2))
plot(df$CME_MRM0, df$CME_MRY0T4, pch = 21, cex = 1.4, col = "white",
     bg = income_fill(df$income_group),
     main = "Neonatal and under-5 mortality, latest year",
     xlab = "Neonatal mortality rate (deaths per 1,000 live births)",
     ylab = "Under-5 mortality rate (deaths per 1,000 live births)")
abline(fit, lwd = 2)
legend("topleft", legend = c(names(income_colours), "Missing"),
       pt.bg = c(income_colours, missing_colour), pch = 21, col = "white",
       pt.cex = 1.4, bty = "n")
invisible(dev.off())
```

![Neonatal and under-5 mortality, latest year](figures/fig03_scatter.png)

---

[← 07 Country aggregates](07_country_aggregates.md) · [All examples](../README.md) · [09 Errors and empty results →](09_errors_empty.md)

