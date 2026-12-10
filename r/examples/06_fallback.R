#' # 06 Dataflow fallback
#'
#' Indicators whose data sit in a dataflow other than the one their prefix suggests are still found.

source("_setup.R")

#' ## The five tests
#'
#' Each indicator is fetched without naming its dataflow, for 2015 to 2024. Each test prints OK (rows), EMPTY (no rows) or FAIL (an error).

n_failed <- 0
check <- function(test, df) {
  if (inherits(df, "error")) {
    cat(test, "FAIL:", conditionMessage(df), "\n")
    n_failed <<- n_failed + 1
    return(FALSE)
  }
  if (nrow(df) == 0) {
    cat(test, "EMPTY (no rows)\n")
    return(FALSE)
  }
  cat(test, " OK (", nrow(df), " rows)\n", sep = "")
  TRUE
}
returned <- logical(0)

#' Test 1: under-five mortality (CME_MRY0T4) for Afghanistan, Albania and the United States.

df <- tryCatch(
  unicefData(indicator = "CME_MRY0T4", countries = c("AFG", "ALB", "USA"), year = "2015:2024"),
  error = function(e) e
)
returned["test1"] <- check("Test 1 CME_MRY0T4:", df)
if (is.data.frame(df)) save_csv(df, "06_test1_mortality")

#' Test 2: stunting (NT_ANT_HAZ_NE2_MOD) for Afghanistan, Albania and the United States.

df <- tryCatch(
  unicefData(indicator = "NT_ANT_HAZ_NE2_MOD", countries = c("AFG", "ALB", "USA"), year = "2015:2024"),
  error = function(e) e
)
returned["test2"] <- check("Test 2 NT_ANT_HAZ_NE2_MOD:", df)
if (is.data.frame(df)) save_csv(df, "06_test2_stunting")

#' Test 3: primary completion rate (ED_CR_L1_UIS_MOD) for Afghanistan, Albania and the United States.

df <- tryCatch(
  unicefData(indicator = "ED_CR_L1_UIS_MOD", countries = c("AFG", "ALB", "USA"), year = "2015:2024"),
  error = function(e) e
)
returned["test3"] <- check("Test 3 ED_CR_L1_UIS_MOD:", df)
if (is.data.frame(df)) save_csv(df, "06_test3_education")

#' Test 4: child marriage (PT_F_20-24_MRD_U18_TND) for Afghanistan and Albania.

df <- tryCatch(
  unicefData(indicator = "PT_F_20-24_MRD_U18_TND", countries = c("AFG", "ALB"), year = "2015:2024"),
  error = function(e) e
)
returned["test4"] <- check("Test 4 PT_F_20-24_MRD_U18_TND:", df)
if (is.data.frame(df)) save_csv(df, "06_test4_child_marriage")

#' Test 5: intimate partner violence (PT_F_PS-SX_V_PTNR_12MNTH) for Afghanistan and Albania.

df <- tryCatch(
  unicefData(indicator = "PT_F_PS-SX_V_PTNR_12MNTH", countries = c("AFG", "ALB"), year = "2015:2024"),
  error = function(e) e
)
returned["test5"] <- check("Test 5 PT_F_PS-SX_V_PTNR_12MNTH:", df)
if (is.data.frame(df)) save_csv(df, "06_test5_violence")

#' ## Summary

cat(sum(returned), "of", length(returned), "returned data\n")

# An error is a failure; an empty result is not. All five tests have
# printed, so the example now stops if any fetch failed.
if (n_failed > 0) stop(n_failed, " of ", length(returned), " fetches failed", call. = FALSE)
