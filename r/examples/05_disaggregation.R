#' # 05 Disaggregation
#'
#' Break an indicator down by sex, wealth quintile, residence, education level and disability, one dimension or several at once, and see what the defaults leave out.

source("_setup.R")

#' ## Example 1: by sex
#'
#' Under-five mortality (CME_MRY0T4) for boys and girls in Albania, the United States and Brazil, 2015 to 2024.

df <- unicefData(
  indicator = "CME_MRY0T4",
  countries = c("ALB", "USA", "BRA"),
  year = "2015:2024",
  sex = c("M", "F")
)
cat(nrow(df), "rows\n")
table(df$iso3, df$sex)
save_csv(df, "05_ex1_by_sex")

#' ## Example 2: by wealth quintile
#'
#' Stunting from household surveys (NT_ANT_HAZ_NE2) in the poorest (Q1) and richest (Q5) quintiles in India, Nigeria and Ethiopia, 2015 to 2024.

df <- unicefData(
  indicator = "NT_ANT_HAZ_NE2",
  countries = c("IND", "NGA", "ETH"),
  year = "2015:2024",
  wealth = c("Q1", "Q5")
)
cat(nrow(df), "rows\n")
table(df$iso3, df$wealth_quintile)
save_csv(df, "05_ex2_by_wealth")

#' ## Example 3: by residence
#'
#' Stunting from household surveys (NT_ANT_HAZ_NE2) in urban (U) and rural (R) areas of the same countries, 2015 to 2024.

df <- unicefData(
  indicator = "NT_ANT_HAZ_NE2",
  countries = c("IND", "NGA", "ETH"),
  year = "2015:2024",
  residence = c("U", "R")
)
cat(nrow(df), "rows\n")
table(df$iso3, df$residence)
save_csv(df, "05_ex3_by_residence")

#' ## Example 4: two dimensions at once
#'
#' Survey stunting by residence and wealth quintile together: urban and rural children in the poorest and richest quintiles, 2015 to 2024.

df <- unicefData(
  indicator = "NT_ANT_HAZ_NE2",
  countries = c("IND", "NGA", "ETH"),
  year = "2015:2024",
  residence = c("U", "R"),
  wealth = c("Q1", "Q5")
)
cat(nrow(df), "rows\n")
table(df$residence, df$wealth_quintile)
save_csv(df, "05_ex4_residence_wealth")

#' ## Example 5: every value with ALL
#'
#' `ALL` keeps every value of a dimension: under-five mortality in Brazil for both sexes and the total, 2015 to 2024.

df <- unicefData(indicator = "CME_MRY0T4", countries = "BRA", year = "2015:2024", sex = "ALL")
cat(nrow(df), "rows\n")
table(df$sex)
save_csv(df, "05_ex5_all_sex")

#' ## Example 6: what the defaults leave out
#'
#' School attendance by functional difficulty (FD_ANAR) in Bangladesh, Cuba and Argentina, 2015 to 2024, with no selection. This indicator has no total for education level or disability, so the defaults keep every education level and take persons without disabilities (PD); the note names the values left out.

df <- unicefData(indicator = "FD_ANAR", countries = c("BGD", "CUB", "ARG"), year = "2015:2024")
cat(nrow(df), "rows\n")
table(df$education_level, df$disability_status)
save_csv(df, "05_ex6_defaults")

#' ## Example 7: education level and disability
#'
#' Attendance at primary level (ISCED11_1) for children without (PD) and with (PWD) functional difficulties.

df <- unicefData(
  indicator = "FD_ANAR",
  countries = c("BGD", "CUB", "ARG"),
  year = "2015:2024",
  education_level = "ISCED11_1",
  disability = c("PD", "PWD")
)
cat(nrow(df), "rows\n")
print(as.data.frame(df[, c("iso3", "period", "education_level", "disability_status", "value")]), row.names = FALSE)
save_csv(df, "05_ex7_disability")
