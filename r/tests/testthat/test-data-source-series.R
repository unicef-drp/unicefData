# =============================================================================
# data_source is not part of a series, and ties are kept and said (#473)
# =============================================================================
# data_source says where a number comes from, not what is measured; its values
# are survey rounds, so with it in the series key (R and Python since #274)
# nearly every series had one observation and circa, latest and mrv returned
# every survey. JP's decision on #473: data_source leaves the key in all three
# languages; every row of the chosen period is kept (never one by row order);
# two sources in one country-year always raise no_total_served, where
# data_source is a dimension and where it is an attribute. Python twin:
# python/tests/test_data_source_series.py; Stata: QA DET-47. No network.
# =============================================================================

DHS <- "Demographic and Health Survey"
MICS <- "Multiple Indicator Cluster Survey"
DIMS <- c("sex", "data_source")
fn <- getFromNamespace("unicefData", "unicefData")

frame <- function(sex, period, data_source, value = 1) {
  data.frame(iso3 = "UGA", indicator = "X", sex = sex, period = period,
             data_source = data_source, value = value, stringsAsFactors = FALSE)
}
# Uganda: DHS 2006, 2011 and 2016, and a MICS in 2016
rows4 <- function() {
  frame("_T", c(2006, 2011, 2016, 2016),
        c(paste(DHS, 2006), paste(DHS, 2011), paste(DHS, 2016), paste(MICS, 2016)),
        c(40, 45, 52, 50))
}
pairs <- function(out) {
  o <- order(out$period, out$data_source, method = "radix")
  paste(out$period[o], out$data_source[o])
}
quiet <- function(expr) suppressWarnings(expr)

test_that("DSS-01: data_source is not in the key", {
  expect_equal(unicefData:::.series_key(rows4(), DIMS), c("iso3", "indicator", "sex"))
})

test_that("DSS-02: latest is the latest year across sources, the tie kept", {
  expect_equal(pairs(unicefData:::apply_latest(rows4(), DIMS)),
               c(paste(2016, DHS, 2016), paste(2016, MICS, 2016)))
})

test_that("DSS-03: mrv counts years, not rows", {
  expect_equal(pairs(unicefData:::apply_mrv(rows4(), 2, DIMS)),
               c(paste(2011, DHS, 2011), paste(2016, DHS, 2016), paste(2016, MICS, 2016)))
  expect_equal(pairs(unicefData:::apply_mrv(rows4(), 1, DIMS)),
               pairs(unicefData:::apply_latest(rows4(), DIMS)))
})

test_that("DSS-04: circa is the nearest year across sources, the tie kept", {
  expect_equal(pairs(quiet(unicefData:::apply_circa(rows4(), 2015, DIMS))),
               c(paste(2016, DHS, 2016), paste(2016, MICS, 2016)))
  expect_equal(pairs(quiet(unicefData:::apply_circa(rows4(), 2012, DIMS))),
               paste(2011, DHS, 2011))
})

test_that("DSS-05: the other dimensions still make series; one source keeps one row", {
  df <- rbind(rows4(), frame("F", 2011, paste(DHS, 2011), 47))
  out <- unicefData:::apply_latest(df, DIMS)
  expect_equal(sort(paste(out$sex, out$period), method = "radix"), c("F 2011", "_T 2016", "_T 2016"))
  expect_equal(nrow(unicefData:::apply_latest(rows4()[1:3, ], DIMS)), 1)
})

said_by <- function(df, dims) {
  w <- character(0)
  out <- withCallingHandlers(unicefData:::.no_total_served(df, dims), warning = function(c) {
    w <<- c(w, conditionMessage(c)); invokeRestart("muffleWarning")
  })
  list(said = grep("has no total", w, value = TRUE), w = out)
}

test_that("DSS-06: the tie after latest is said, data_source a dimension or an attribute", {
  r <- said_by(unicefData:::apply_latest(rows4(), DIMS), DIMS)
  expect_equal(r$said, "X: data_source has no total; 1 country-year has 2 values")
  expect_equal(r$w$hint, paste0("data_source: ", DHS, " 2016, ", MICS,
                                " 2016 (UGA 2016); keep one by filtering data_source after the download"))
  r <- said_by(unicefData:::apply_latest(rows4(), "sex"), "sex")
  expect_equal(r$said, "X: data_source has no total; 1 country-year has 2 values")
})

call_with <- function(served, indicator, flow, ...) {
  testthat::local_mocked_bindings(
    unicefData_raw = function(...) { d <- served; attr(d, "dataflow") <- flow; d },
    .package = "unicefData")
  w <- character(0)
  out <- withCallingHandlers(
    suppressMessages(fn(indicator = indicator, countries = "UGA",
                        rdm_metadata = FALSE, nometadata = TRUE, ...)),
    warning = function(c) { w <<- c(w, conditionMessage(c)); invokeRestart("muffleWarning") })
  list(out = out, said = grep("has no total", w, value = TRUE))
}

test_that("DSS-07: unicefData() latest across sources (DATA_SOURCE a dimension)", {
  served <- dplyr::tibble(REF_AREA = "UGA", INDICATOR = "HVA_PREV_KNOW", SEX = "F", AGE = "Y15T49",
                          DATA_SOURCE = c(paste(DHS, 2006), paste(DHS, 2016), paste(MICS, 2016)),
                          TIME_PERIOD = c("2006", "2016", "2016"), OBS_VALUE = c("30", "40", "41"),
                          UNIT_MEASURE = "PCNT")
  r <- call_with(served, "HVA_PREV_KNOW", "HIV_AIDS", latest = TRUE)
  expect_equal(sort(r$out$data_source), c(paste(DHS, 2016), paste(MICS, 2016)))
  expect_equal(r$said, "HVA_PREV_KNOW: data_source has no total; 1 country-year has 2 values")
  expect_equal(attr(r$out, "warnings")$code, "no_total_served")
})

test_that("DSS-08: unicefData() with DATA_SOURCE an attribute (CME)", {
  served <- dplyr::tibble(REF_AREA = "UGA", INDICATOR = "CME_MRY0T4", SEX = "_T",
                          TIME_PERIOD = c("2015", "2016", "2016"), OBS_VALUE = c("50", "48", "47"),
                          UNIT_MEASURE = "D_PER_1000", DATA_SOURCE = c("IGME", "IGME", "DHS"))
  r <- call_with(served, "CME_MRY0T4", "CME", latest = TRUE)
  expect_equal(sort(r$out$data_source), c("DHS", "IGME"))
  expect_equal(r$said, "CME_MRY0T4: data_source has no total; 1 country-year has 2 values")
})

test_that("DSS-09: circa with two targets keeps a tied year once", {
  rows <- rows4()[rows4()$period == 2016, ]
  expect_equal(pairs(quiet(unicefData:::apply_circa(rows, c(2015, 2017), DIMS))),
               c(paste(2016, DHS, 2016), paste(2016, MICS, 2016)))
})

test_that("DSS-10: other dimensions are judged with data_source in the key", {
  df <- data.frame(iso3 = "UGA", indicator = "X", period = 2011, value = 1,
                   service_type = c("A", "B"), data_source = c("DHS", "AIS"),
                   stringsAsFactors = FALSE)
  dims <- c("service_type", "data_source")
  r <- said_by(df, dims)
  expect_length(r$said, 0)
  expect_null(r$w)
  df$data_source <- "DHS"
  expect_equal(said_by(df, dims)$said, "X: service_type has no total; 1 country-year has 2 values")
})
