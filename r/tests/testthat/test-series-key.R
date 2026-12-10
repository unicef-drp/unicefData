# latest and mrv keep each series, as circa does (#274, item 1). A series is a
# country, an indicator and its dimension values. latest and mrv grouped by
# country and indicator only: with sex = "ALL", latest kept the rows of the
# latest year (a sex whose data stopped a year earlier was lost) and mrv = 2
# gave two rows across the sexes. The same rule in Python
# (test_series_key.py) and Stata (DET-24). Offline.

.sk_frame <- function(rows, dim = "sex") {
  df <- as.data.frame(do.call(rbind, rows), stringsAsFactors = FALSE)
  names(df) <- c("iso3", "indicator", dim, "period", "value")
  df$period <- as.numeric(df$period)
  df$value <- as.numeric(df$value)
  tibble::as_tibble(df)
}

# The issue's example: BRA, one indicator, F to 2020 and M to 2019
.sk_rows <- list(c("BRA", "X", "F", 2019, 1), c("BRA", "X", "F", 2020, 2),
                 c("BRA", "X", "M", 2018, 3), c("BRA", "X", "M", 2019, 4))

test_that("latest keeps each sex", {
  out <- apply_latest(.sk_frame(.sk_rows))
  out <- out[order(out$sex), ]
  expect_equal(out$sex, c("F", "M"))
  expect_equal(out$period, c(2020, 2019))
})

test_that("mrv counts the years within each sex", {
  out <- apply_mrv(.sk_frame(c(.sk_rows, list(c("BRA", "X", "F", 2018, 0.5)))), 2)
  out <- out[order(out$sex, out$period), ]
  expect_equal(paste(out$sex, out$period), c("F 2019", "F 2020", "M 2018", "M 2019"))
})

test_that("latest keeps each disability group", {
  df <- .sk_frame(list(c("BGD", "FD_STUNTING", "PD", 2019, 30), c("BGD", "FD_STUNTING", "PWD", 2019, 40),
                       c("BGD", "FD_STUNTING", "PD", 2012, 33)), dim = "disability_status")
  out <- apply_latest(df)
  expect_equal(sort(out$disability_status), c("PD", "PWD"))
  expect_true(all(out$period == 2019))
})

test_that("a dimension one indicator lacks does not drop its rows", {
  df <- tibble::tibble(iso3 = "BGD", indicator = c("A", "A", "B", "B"),
                       age = c("Y0T4", "Y0T4", NA, NA),
                       period = c(2019, 2020, 2019, 2021), value = c(1, 2, 3, 4))
  out <- apply_latest(df)
  expect_equal(paste(out$indicator, out$period)[order(out$indicator)], c("A 2020", "B 2021"))
  expect_equal(nrow(apply_mrv(df, 1)), 2L)
})

test_that("a dataflow dimension is part of the key", {
  df <- .sk_frame(list(c("NGA", "ED_FLS_NUM_ITEMS", "_T", 2021, 21), c("NGA", "ED_FLS_NUM_ITEMS", "ADD", 2021, 5),
                       c("NGA", "ED_FLS_NUM_ITEMS", "_T", 2017, 20)), dim = "sub_domain")
  expect_false("sub_domain" %in% .series_key(df))
  expect_equal(.series_key(df, "sub_domain"), c("iso3", "indicator", "sub_domain"))
  expect_equal(nrow(apply_latest(df, "sub_domain")), 2L)
  expect_equal(nrow(apply_circa(df, 2021, "sub_domain")), 2L)
})

test_that("attributes are not part of the key", {
  df <- tibble::tibble(iso3 = "USA", indicator = "X", sex = "_T", period = c(2022, 2023),
                       value = c(1, 2), obs_status = c("A", "E"), data_source = c("S1", "S2"))
  out <- apply_latest(df)
  expect_equal(nrow(out), 1L)
  expect_equal(out$period, 2023)
})

test_that("the dimensions of a shipped dataflow are read", {
  dims <- .dataflow_dimensions("EDUCATION_FLS_NUMERACY")
  skip_if(length(dims) == 0, "no shipped schema for EDUCATION_FLS_NUMERACY")
  expect_true("sub_domain" %in% dims)
  expect_false(any(c("ref_area", "indicator", "time_period") %in% dims))
})
