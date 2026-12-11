make_query_status_fixture <- function(country = "BRA", years = c(2015, 2016, 2017, 2018, 2019)) {
  tibble::tibble(
    DATAFLOW = "MNCH",
    REF_AREA = rep(country, length(years)),
    INDICATOR = "MNCH_CSEC",
    SEX = "_T",
    TIME_PERIOD = as.character(years),
    OBS_VALUE = seq(55.5, by = 0.1, length.out = length(years)),
    UNIT_MEASURE = "PCT",
    OBS_STATUS = "AVAILABLE",
    DATA_SOURCE = "SURVEY"
  )
}

with_mocked_unicef_raw <- function(mock_fetcher, code) {
  original <- getFromNamespace("unicefData_raw", "unicefData")
  assignInNamespace("unicefData_raw", mock_fetcher, ns = "unicefData")
  on.exit(assignInNamespace("unicefData_raw", original, ns = "unicefData"), add = TRUE)
  force(code)
}

test_that("diagnose=TRUE returns ok attr for matching data", {
  skip_if_not_installed("unicefData")

  fixture <- make_query_status_fixture()
  mock_fetcher <- function(indicator, dataflow = NULL, countries = NULL,
                           start_year = NULL, end_year = NULL, ...) {
    df <- fixture
    if (!is.null(countries)) {
      df <- df[df$REF_AREA %in% countries, , drop = FALSE]
    }
    if (!is.null(start_year)) {
      df <- df[as.integer(df$TIME_PERIOD) >= as.integer(start_year), , drop = FALSE]
    }
    if (!is.null(end_year)) {
      df <- df[as.integer(df$TIME_PERIOD) <= as.integer(end_year), , drop = FALSE]
    }
    tibble::as_tibble(df)
  }

  with_mocked_unicef_raw(mock_fetcher, {
    df <- unicefData::unicefData(
      indicator = "MNCH_CSEC",
      countries = "BRA",
      dataflow = "MNCH",
      diagnose = TRUE,
      raw = TRUE,
      country_names = FALSE
    )
    expect_gt(nrow(df), 0)
    expect_identical(attr(df, "query_status"), "ok")
  })
})

test_that("diagnose=TRUE classifies country_not_found from probe fetch", {
  skip_if_not_installed("unicefData")

  fixture <- make_query_status_fixture(country = "ARG", years = 2020)
  mock_fetcher <- function(indicator, dataflow = NULL, countries = NULL,
                           start_year = NULL, end_year = NULL, ...) {
    df <- fixture
    if (!is.null(countries)) {
      df <- df[df$REF_AREA %in% countries, , drop = FALSE]
    }
    tibble::as_tibble(df)
  }

  with_mocked_unicef_raw(mock_fetcher, {
    df <- unicefData::unicefData(
      indicator = "MNCH_CSEC",
      countries = "BRA",
      dataflow = "MNCH",
      diagnose = TRUE
    )
    expect_equal(nrow(df), 0)
    expect_identical(attr(df, "query_status"), "country_not_found")
    expect_true("ARG" %in% attr(df, "available_countries"))
  })
})

test_that("diagnose=TRUE classifies year_not_found for non-contiguous year lists", {
  skip_if_not_installed("unicefData")

  fixture <- make_query_status_fixture(years = c(2015, 2017, 2019))
  mock_fetcher <- function(indicator, dataflow = NULL, countries = NULL,
                           start_year = NULL, end_year = NULL, ...) {
    df <- fixture
    if (!is.null(countries)) {
      df <- df[df$REF_AREA %in% countries, , drop = FALSE]
    }
    if (!is.null(start_year)) {
      df <- df[as.integer(df$TIME_PERIOD) >= as.integer(start_year), , drop = FALSE]
    }
    if (!is.null(end_year)) {
      df <- df[as.integer(df$TIME_PERIOD) <= as.integer(end_year), , drop = FALSE]
    }
    tibble::as_tibble(df)
  }

  with_mocked_unicef_raw(mock_fetcher, {
    df <- unicefData::unicefData(
      indicator = "MNCH_CSEC",
      countries = "BRA",
      year = "2016,2018",
      dataflow = "MNCH",
      diagnose = TRUE,
      # Not raw = TRUE: raw refuses a list of years since #277.
      country_names = FALSE
    )
    expect_equal(nrow(df), 0)
    expect_identical(attr(df, "query_status"), "year_not_found")
    expect_identical(attr(df, "available_years"), c(2015L, 2017L, 2019L))
    # 2016 and 2018 are each a year from 2015, 2017 and 2019: the earlier
    # on a tie, as in Python and Stata.
    expect_identical(attr(df, "nearest_year"), 2015L)
  })
})

