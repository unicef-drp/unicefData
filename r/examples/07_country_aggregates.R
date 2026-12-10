#' # 07 Country aggregates
#'
#' Regional and other aggregates: their members, and a published aggregate set against its members.

source("_setup.R")

#' ## Example 1: members of an aggregate
#'
#' The member countries of UNICEF_WCA (West and Central Africa). The membership tables ship with the package, so this needs no network call.

wca <- unicefAggregateMembers("UNICEF_WCA")
cat(length(wca), "members\n")
wca
save_csv(data.frame(iso3 = wca), "07_ex1_members")

#' ## Example 2: the aggregates a country belongs to
#'
#' Every aggregate Nigeria belongs to, across agencies.

nga <- unicefCountryAggregates("NGA")
cat(nrow(nga), "aggregates\n")
as.data.frame(nga[, c("code", "agency", "type", "label")])
save_csv(nga, "07_ex2_nga_aggregates")

#' ## Example 3: list aggregates
#'
#' The UNICEF reporting regions, with the region each one sits in and its number of members.

regions <- unicefListAggregates(agency = "UNICEF", type = "UNICEF_REP_REG_GLOBAL")
cat(nrow(regions), "aggregates\n")
as.data.frame(regions[, c("code", "label", "parent", "n_members")])
save_csv(regions, "07_ex3_list")

#' ## Example 4: countries and an aggregate, with metadata
#'
#' Under-five mortality in 2023 for Antigua and Barbuda, Brazil, Djibouti and the UNICEF_SSA aggregate, with each country's region, programme region, income group and small-island flag. The region, programme region and income group each come with a `_code` column holding the aggregate code.

df <- unicefData(
  indicator = "CME_MRY0T4",
  countries = c("ATG", "BRA", "DJI", "UNICEF_SSA"),
  year = 2023,
  add_metadata = c("region", "programme_region", "income_group", "sids")
)
cat(nrow(df), "rows\n")
as.data.frame(df[, c("iso3", "geo_type", "value", "region", "region_code",
                     "programme_region_code", "income_group", "income_group_code", "sids")])
save_csv(df, "07_ex4_metadata")

#' ## Example 5: published aggregate against its members
#'
#' Under-five mortality in 2023 for UNICEF_WCA and its member countries. The published aggregate is weighted by live births, so it differs from the unweighted mean of the members.

df <- unicefData(
  indicator = "CME_MRY0T4",
  countries = c("UNICEF_WCA", wca),
  year = 2023
)
cat(nrow(df), "rows\n")
published <- df$value[df$iso3 == "UNICEF_WCA"]
members <- df[df$iso3 %in% wca, ]
cat(sprintf("Published value for UNICEF_WCA:  %.1f\n", published))
cat(sprintf("Unweighted mean of the members:  %.1f (%d of %d members have a value)\n",
            mean(members$value, na.rm = TRUE), sum(!is.na(members$value)), length(wca)))
save_csv(df, "07_ex5_wca")
