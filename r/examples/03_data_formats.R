#' # 03 Data formats
#'
#' The same data in long and wide layouts, only the latest or most recent values, and every value as the API serves it.

source("_setup.R")

countries <- c("ALB", "USA", "BRA", "IND", "NGA")

#' ## Example 1: long (the default)
#'
#' One row per country, indicator and year.

df <- unicefData(
  indicator = "CME_MRY0T4",
  countries = countries,
  year = "2015:2024",
  format = "long"
)
cat(nrow(df), "rows,", ncol(df), "columns\n")
head(df[, c("iso3", "country", "indicator", "period", "value")])
save_csv(df, "03_ex1_long")

#' ## Example 2: wide, years as columns
#'
#' One row per country, one column per year.

df <- unicefData(
  indicator = "CME_MRY0T4",
  countries = countries,
  year = "2015:2024",
  format = "wide"
)
cat(nrow(df), "rows,", ncol(df), "columns\n")
names(df)
save_csv(df, "03_ex2_wide")

#' ## Example 3: wide, indicators as columns
#'
#' Under-five (CME_MRY0T4) and neonatal (CME_MRM0) mortality side by side: one row per country and year, one column per indicator.

df <- unicefData(
  indicator = c("CME_MRY0T4", "CME_MRM0"),
  countries = countries,
  year = "2015:2024",
  format = "wide_indicators"
)
cat(nrow(df), "rows,", ncol(df), "columns\n")
head(df[, c("iso3", "country", "period", "CME_MRY0T4", "CME_MRM0")])
save_csv(df, "03_ex3_wide_indicators")

#' ## Example 4: latest value per country
#'
#' The most recent year with data, one row per country.

df <- unicefData(
  indicator = "CME_MRY0T4",
  countries = countries,
  year = "2015:2024",
  latest = TRUE
)
cat(nrow(df), "rows,", ncol(df), "columns\n")
df[, c("iso3", "country", "period", "value")]
save_csv(df, "03_ex4_latest")

#' ## Example 5: the three most recent values
#'
#' The three most recent years with data for each country.

df <- unicefData(
  indicator = "CME_MRY0T4",
  countries = countries,
  year = "2015:2024",
  mrv = 3
)
cat(nrow(df), "rows,", ncol(df), "columns\n")
df[, c("iso3", "country", "period", "value")]
save_csv(df, "03_ex5_mrv3")

#' ## Example 6: the data as served
#'
#' `raw = TRUE` returns the columns under the names the API serves (`REF_AREA`, `TIME_PERIOD`, `OBS_VALUE`, ...) and applies no default: every sex and every wealth quintile is kept, not only the totals of Example 1. The countries and years still apply.

df <- unicefData(
  indicator = "CME_MRY0T4",
  countries = countries,
  year = "2015:2024",
  raw = TRUE
)
cat(nrow(df), "rows,", ncol(df), "columns\n")
names(df)
table(df$SEX, df$WEALTH_QUINTILE)
save_csv(df, "03_ex6_raw")

#' ## Example 7: every value, standard names
#'
#' The same rows under the standard column names: pass `"ALL"` for each dimension. (Stata has a `nofilter` option for this; Python and R do not.)

df <- unicefData(
  indicator = "CME_MRY0T4",
  countries = countries,
  year = "2015:2024",
  sex = "ALL",
  wealth = "ALL"
)
cat(nrow(df), "rows,", ncol(df), "columns\n")
table(df$sex, df$wealth_quintile)
save_csv(df, "03_ex7_every_value")
