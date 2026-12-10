#' # 04 Metadata options
#'
#' Add region, income group and indicator name columns to the data.

source("_setup.R")

countries <- c("ALB", "USA", "BRA", "IND", "NGA", "ETH", "CHN")

#' ## Example 1: add the region
#'
#' The latest under-five mortality value per country, with the UNICEF region.

df <- unicefData(
  indicator = "CME_MRY0T4",
  countries = countries,
  year = "2015:2024",
  latest = TRUE,
  add_metadata = "region"
)
cat(nrow(df), "rows\n")
df[, c("iso3", "country", "period", "value", "region")]
save_csv(df, "04_ex1_region")

#' ## Example 2: add the income group
#'
#' The same, with the World Bank income group.

df <- unicefData(
  indicator = "CME_MRY0T4",
  countries = countries,
  year = "2015:2024",
  latest = TRUE,
  add_metadata = "income_group"
)
cat(nrow(df), "rows\n")
df[, c("iso3", "country", "period", "value", "income_group")]
save_csv(df, "04_ex2_income")

#' ## Example 3: add the indicator name
#'
#' Under-five (CME_MRY0T4) and neonatal (CME_MRM0) mortality, with the name of each indicator.

df <- unicefData(
  indicator = c("CME_MRY0T4", "CME_MRM0"),
  countries = countries,
  year = "2015:2024",
  latest = TRUE,
  add_metadata = "indicator_name"
)
cat(nrow(df), "rows\n")
df[, c("iso3", "indicator", "indicator_name", "period", "value")]
save_csv(df, "04_ex3_indicator_name")

#' ## Example 4: several at once
#'
#' The region, the income group and the indicator name together.

df <- unicefData(
  indicator = "CME_MRY0T4",
  countries = countries,
  year = "2015:2024",
  latest = TRUE,
  add_metadata = c("region", "income_group", "indicator_name")
)
cat(nrow(df), "rows\n")
df[, c("iso3", "value", "region", "income_group", "indicator_name")]
save_csv(df, "04_ex4_multiple")

#' ## Example 5: essential columns only
#'
#' simplify keeps only the essential columns.

df <- unicefData(
  indicator = "CME_MRY0T4",
  countries = countries,
  year = "2015:2024",
  simplify = TRUE
)
cat(nrow(df), "rows,", ncol(df), "columns\n")
names(df)
head(df)
save_csv(df, "04_ex5_simplify")
