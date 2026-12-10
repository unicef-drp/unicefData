#' # 08 Figures
#'
#' Three charts drawn from the data: a time series, a bar chart and a scatter plot.

source("_setup.R")

#' The figures use base R graphics only. Each is written to a PNG of 1000 x 560 pixels in output/figures/.
#' The income group colours are the same in R, Python and Stata.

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

#' ## Figure 1: under-five mortality over time
#'
#' Under-five mortality (CME_MRY0T4) for Albania, Brazil, Germany, India, Nigeria and the United States, 2000 to 2024, one line per country.

df <- unicefData(
  indicator = "CME_MRY0T4",
  countries = c("ALB", "BRA", "DEU", "IND", "NGA", "USA"),
  year = "2000:2024"
)
cat(nrow(df), "rows,", length(unique(df$iso3)), "countries\n")
save_csv(df, "08_fig1_timeseries")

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

#' ![Under-5 mortality rate, 2000-2024](figures/fig01_timeseries.png)
#'
#' ## Figure 2: the latest value, by income group
#'
#' The latest under-five mortality value for ten countries, 2015 to 2024, with the income group: bars sorted by value and coloured by income group.

df <- unicefData(
  indicator = "CME_MRY0T4",
  countries = c("ALB", "BRA", "CHN", "DEU", "ETH", "IND", "MEX", "NGA", "USA", "ZAF"),
  year = "2015:2024",
  latest = TRUE,
  add_metadata = "income_group"
)
cat(nrow(df), "rows\n")
save_csv(df, "08_fig2_latest")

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

#' ![Under-5 mortality rate, latest year](figures/fig02_barchart.png)
#'
#' ## Figure 3: neonatal and under-five mortality
#'
#' The latest neonatal (CME_MRM0) and under-five (CME_MRY0T4) mortality for every country, 2015 to 2024, one column per indicator, with the income group; the line is a least-squares fit.

df <- unicefData(
  indicator = c("CME_MRM0", "CME_MRY0T4"),
  year = "2015:2024",
  latest = TRUE,
  format = "wide_indicators",
  add_metadata = "income_group"
)
cat(nrow(df), "rows,", length(unique(df$iso3)), "countries\n")
save_csv(df, "08_fig3_scatter")

fit <- lm(CME_MRY0T4 ~ CME_MRM0, data = df)
coef(fit)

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

#' ![Neonatal and under-5 mortality, latest year](figures/fig03_scatter.png)
