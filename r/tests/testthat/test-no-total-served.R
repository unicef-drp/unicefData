# =============================================================================
# A dimension with no total splits a country-year (#470)
# =============================================================================
# Said with warning() ("<indicator>: <dim> has no total; <n> country-year(s)
# has/have <k> values") and returned as the no_total_served warning in
# attr(x, "warnings"); the hint lists the values in the split rows and the
# country-years, at most 10 and 5, then how to keep one. Raised when two rows
# share country, period, indicator and every other dimension and differ only
# in a dimension of the served dataflow that holds no _T and that no option
# selects (spec warning_codes.no_total_served; conformance GET-N10). JP's
# decisions on #470: selectable dimensions are not candidates (D1); filter
# after the download (D2); not with raw (D3); the rows returned, after
# latest/mrv/circa (D4); caps 5 and 10 (D5). Python twin:
# python/tests/test_no_total_served.py; Stata: QA DET-46. No network.
# =============================================================================

nts <- function(...) unicefData:::.no_total_served(...)
fn <- getFromNamespace("unicefData", "unicefData")

DIMS <- c("age", "sex", "wealth_quintile", "residence", "data_source")
AIS <- "AIDS Indicator Survey 2011"
DHS <- "Demographic and Health Survey 2011"

frame <- function(iso3, indicator, sex, period, data_source, value = 1) {
  data.frame(iso3 = iso3, indicator = indicator, sex = sex, age = "Y15T49",
             period = period, data_source = data_source, value = value,
             stringsAsFactors = FALSE)
}
n10 <- function() {
  frame("UGA", "HVA_PREV_KNOW", c("F", "F", "M", "M"), 2011,
        c(AIS, DHS, AIS, DHS), c(36, 38, 40, 43))
}
run <- function(df, dims = DIMS) {
  w <- character(0)
  out <- withCallingHandlers(nts(df, dims), warning = function(c) {
    w <<- c(w, conditionMessage(c)); invokeRestart("muffleWarning")
  })
  list(said = grep("has no total", w, value = TRUE), w = out)
}

test_that("NTS-01: two sources in one year are said and returned", {
  r <- run(n10())
  text <- "HVA_PREV_KNOW: data_source has no total; 1 country-year has 2 values"
  expect_equal(r$said, text)
  expect_equal(r$w$code, "no_total_served")
  expect_equal(r$w$message, text)
  expect_equal(r$w$hint, paste0("data_source: ", AIS, ", ", DHS,
                                " (UGA 2011); keep one by filtering data_source after the download"))
})

test_that("NTS-02: one source a year is silent", {
  r <- run(frame(c("UGA", "UGA", "KEN"), "X", "F", c(2011, 2016, 2011), c(AIS, DHS, DHS)))
  expect_length(r$said, 0)
  expect_null(r$w)
})

test_that("NTS-03: a selectable dimension with no total is silent", {
  r <- run(frame("UGA", "X", c("F", "M"), 2011, DHS))
  expect_length(r$said, 0)
  expect_null(r$w)
})

test_that("NTS-11: rows that differ in another dimension too are not a split", {
  # Girls from one survey, boys from the other: the rows differ in sex as
  # well (review of #474; Python twin, Stata DET-46 "other"). Grouping by
  # country and year alone would warn here.
  r <- run(frame("UGA", "X", c("F", "M"), 2011, c(AIS, DHS)))
  expect_length(r$said, 0)
  expect_null(r$w)
})

test_that("NTS-12: a missing value in the key is a value like any other", {
  # Two rows with no sex share a series; one with no sex and one with F do
  # not (review of #474; Python twin).
  r <- run(frame("UGA", "X", NA_character_, 2011, c(AIS, DHS)))
  expect_equal(r$said, "X: data_source has no total; 1 country-year has 2 values")
  r <- run(frame("UGA", "X", c(NA, "F"), 2011, c(AIS, DHS)))
  expect_length(r$said, 0)
  expect_null(r$w)
})

test_that("NTS-04: a dimension that serves a total is silent; no schema: only data_source", {
  expect_null(run(frame("UGA", "X", "F", 2011, c("_T", DHS)))$w)
  # Without a schema data_source is still a candidate (#473)
  r <- run(n10(), dims = character(0))
  expect_equal(r$said, "HVA_PREV_KNOW: data_source has no total; 1 country-year has 2 values")
  df <- n10(); df$data_source <- DHS; df$service_type <- c("A", "B", "A", "B")
  expect_null(run(df, dims = character(0))$w)
})

test_that("NTS-05: one entry per indicator", {
  b <- n10(); b$indicator <- "B"
  cc <- n10(); cc$indicator <- "C"; cc$data_source <- c(AIS, "Other 2011", AIS, "Other 2011")
  df <- rbind(b, frame("UGA", "A", "F", 2011, DHS), cc)
  r <- run(df)
  expect_equal(sub(":.*", "", r$w$message), c("B", "C"))
  expect_length(r$said, 2)
  expect_true(startsWith(r$w$hint[2], paste0("data_source: ", AIS, ", Other 2011 (UGA 2011);")))
})

test_that("NTS-06: the counts and the caps", {
  # 7 country-years, 15 values; one country-year has 3 values
  iso <- rep(sprintf("C%d", 0:6), each = 2)
  src <- sprintf("S%02d", 0:13)
  df <- rbind(frame(iso, "X", "F", 2011, src), frame("C0", "X", "F", 2011, "S99"))
  r <- run(df)
  expect_equal(r$said, "X: data_source has no total; 7 country-years have 2 to 3 values")
  expect_true(startsWith(r$w$hint, paste0(
    "data_source: S00, S01, S02, S03, S04, S05, S06, S07, S08, S09, and 5 more ",
    "(C0 2011, C1 2011, C2 2011, C3 2011, C4 2011, and 2 more);")))
})

test_that("NTS-07: the period is written as in the other hints", {
  df <- n10(); df$period <- 2011.5
  expect_true(grepl("(UGA 2011.5)", run(df)$w$hint, fixed = TRUE))
})

# --- Through unicefData() ----------------------------------------------------

call_with <- function(served, ...) {
  testthat::local_mocked_bindings(
    unicefData_raw = function(...) { d <- served; attr(d, "dataflow") <- "HIV_AIDS"; d },
    .package = "unicefData")
  w <- character(0)
  out <- withCallingHandlers(
    suppressMessages(fn(indicator = "HVA_PREV_KNOW", countries = "UGA",
                        rdm_metadata = FALSE, nometadata = TRUE, ...)),
    warning = function(c) { w <<- c(w, conditionMessage(c)); invokeRestart("muffleWarning") })
  list(out = out, said = grep("has no total", w, value = TRUE))
}
served <- function(sex, src, year, value) {
  dplyr::tibble(REF_AREA = "UGA", INDICATOR = "HVA_PREV_KNOW", SEX = sex, AGE = "Y15T49",
                DATA_SOURCE = src, TIME_PERIOD = as.character(year),
                OBS_VALUE = as.character(value), UNIT_MEASURE = "PCNT")
}

test_that("NTS-08: unicefData() returns the warning", {
  r <- call_with(served(c("F", "F", "M", "M"), c(AIS, DHS, AIS, DHS), 2011, c(36, 38, 40, 43)))
  expect_equal(nrow(r$out), 4)
  expect_equal(r$said, "HVA_PREV_KNOW: data_source has no total; 1 country-year has 2 values")
  expect_equal(attr(r$out, "warnings")$code, "no_total_served")
  expect_equal(attr(r$out, "warnings")$hint, paste0(
    "data_source: ", AIS, ", ", DHS, " (UGA 2011); keep one by filtering data_source after the download"))
})

test_that("NTS-09: raw is silent", {
  r <- call_with(served("F", c(AIS, DHS), 2011, c(36, 38)), raw = TRUE)
  expect_equal(nrow(r$out), 2)
  expect_length(r$said, 0)
  expect_false("no_total_served" %in% attr(r$out, "warnings")$code)
})

test_that("NTS-10: the rows returned are judged (after latest)", {
  # AIS and DHS in 2011, DHS in 2014: two sources in 2011. latest keeps the
  # latest year across sources (DHS 2014, #473), so no year is split.
  rows <- served("F", c("AIS", "DHS", "DHS"), c(2011, 2011, 2014), c(36, 38, 40))
  expect_length(call_with(rows)$said, 1)
  r <- call_with(rows, latest = TRUE)
  expect_equal(unname(r$out$period), 2014)
  expect_length(r$said, 0)
})
