#' # 00 Quick start
#'
#' Fetch data with one call: one or several indicators, for the countries and years you choose.

source("_setup.R")

#' ## Example 1: one indicator, three countries
#'
#' Under-five mortality (CME_MRY0T4) for Albania, the United States and Brazil, 2015 to 2023.

df <- unicefData(
  indicator = "CME_MRY0T4",
  countries = c("ALB", "USA", "BRA"),
  year = "2015:2023"
)
cat(nrow(df), "rows,", length(unique(df$iso3)), "countries\n")
head(df[, c("iso3", "country", "indicator", "period", "value")])
save_csv(df, "00_ex1_mortality")

#' ## Example 2: two indicators
#'
#' Neonatal (CME_MRM0) and under-five (CME_MRY0T4) mortality for the same countries, 2020 to 2023.

df <- unicefData(
  indicator = c("CME_MRM0", "CME_MRY0T4"),
  countries = c("ALB", "USA", "BRA"),
  year = "2020:2023"
)
cat(nrow(df), "rows,", length(unique(df$iso3)), "countries\n")
head(df[, c("iso3", "country", "indicator", "period", "value")])
save_csv(df, "00_ex2_multiple")

#' ## Example 3: stunting
#'
#' Stunting among children under five (NT_ANT_HAZ_NE2_MOD) for Afghanistan, India and Nigeria, 2015 to 2024.

df <- unicefData(
  indicator = "NT_ANT_HAZ_NE2_MOD",
  countries = c("AFG", "IND", "NGA"),
  year = "2015:2024"
)
cat(nrow(df), "rows,", length(unique(df$iso3)), "countries\n")
head(df[, c("iso3", "country", "indicator", "period", "value")])
save_csv(df, "00_ex3_stunting")

#' ## Example 4: immunisation
#'
#' DTP3 coverage (IM_DTP3) for Nigeria, Kenya and South Africa, 2015 to 2023.

df <- unicefData(
  indicator = "IM_DTP3",
  countries = c("NGA", "KEN", "ZAF"),
  year = "2015:2023"
)
cat(nrow(df), "rows,", length(unique(df$iso3)), "countries\n")
head(df[, c("iso3", "country", "indicator", "period", "value")])
save_csv(df, "00_ex4_immunization")

#' ## Example 5: every country
#'
#' Leave out the countries to get every country (and the published aggregates), here for 2020 to 2024.

df <- unicefData(
  indicator = "CME_MRY0T4",
  year = "2020:2024"
)
cat(nrow(df), "rows,", length(unique(df$iso3)), "countries\n")
head(df[, c("iso3", "country", "indicator", "period", "value")])
save_csv(df, "00_ex5_all_countries")
