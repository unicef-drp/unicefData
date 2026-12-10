#' # 02 SDG indicators
#'
#' Fetch indicators for five Sustainable Development Goals.

source("_setup.R")

countries <- c("AFG", "BGD", "BRA", "ETH", "IND", "NGA", "PAK")

#' ## Example 1: child mortality (SDG 3.2)
#'
#' Under-five (CME_MRY0T4) and neonatal (CME_MRM0) mortality.

df <- unicefData(
  indicator = c("CME_MRY0T4", "CME_MRM0"),
  countries = countries,
  year = "2015:2024"
)
cat(nrow(df), "rows,", length(unique(df$iso3)), "countries\n")
table(df$indicator)
save_csv(df, "02_ex1_child_mortality")

#' ## Example 2: nutrition (SDG 2.2)
#'
#' Stunting (NT_ANT_HAZ_NE2_MOD), wasting (NT_ANT_WHZ_NE2) and overweight (NT_ANT_WHZ_PO2_MOD) among children under five.

df <- unicefData(
  indicator = c("NT_ANT_HAZ_NE2_MOD", "NT_ANT_WHZ_NE2", "NT_ANT_WHZ_PO2_MOD"),
  countries = countries,
  year = "2015:2024"
)
cat(nrow(df), "rows,", length(unique(df$iso3)), "countries\n")
table(df$indicator)
save_csv(df, "02_ex2_nutrition")

#' ## Example 3: education completion (SDG 4.1)
#'
#' Completion rates for primary (ED_CR_L1_UIS_MOD), lower secondary (ED_CR_L2_UIS_MOD) and upper secondary (ED_CR_L3_UIS_MOD) education, from the EDUCATION_UIS_SDG dataflow.

df <- unicefData(
  indicator = c("ED_CR_L1_UIS_MOD", "ED_CR_L2_UIS_MOD", "ED_CR_L3_UIS_MOD"),
  dataflow = "EDUCATION_UIS_SDG",
  countries = countries,
  year = "2015:2024"
)
cat(nrow(df), "rows,", length(unique(df$iso3)), "countries\n")
table(df$indicator)
save_csv(df, "02_ex3_education")

#' ## Example 4: child marriage (SDG 5.3)
#'
#' Women aged 20 to 24 who were first married or in union before age 18 (PT_F_20-24_MRD_U18_TND).

df <- unicefData(
  indicator = "PT_F_20-24_MRD_U18_TND",
  countries = countries,
  year = "2015:2024"
)
cat(nrow(df), "rows,", length(unique(df$iso3)), "countries\n")
table(df$indicator)
save_csv(df, "02_ex4_child_marriage")

#' ## Example 5: water and sanitation (SDG 6)
#'
#' Population using safely managed drinking water (WS_PPL_W-SM) and sanitation (WS_PPL_S-SM) services.

df <- unicefData(
  indicator = c("WS_PPL_W-SM", "WS_PPL_S-SM"),
  countries = countries,
  year = "2015:2024"
)
cat(nrow(df), "rows,", length(unique(df$iso3)), "countries\n")
table(df$indicator)
save_csv(df, "02_ex5_wash")
