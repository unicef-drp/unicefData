# The wide formats merge no observations (plan step W2; spec returns.modes).
#
# Every wide format carries geo_type right after country; a dimension with
# more than one value stays an id column; wide_indicators with one indicator
# pivots, with no warning (GET-F07); wide_attributes, and wide_sex, wide_age,
# wide_wealth, wide_residence, wide_maternal_edu, are wide_dimensions with
# that pivot (language_qa); an empty result keeps its id columns (GET-F05);
# and two rows for one cell that are not the same observation are an error of
# class unicef_invalid_request instead of a list-column with tidyr's "values
# are not uniquely identified" warning (pivot_wider until 3.1.0). The same
# cases as Python's tests/test_wide_shape.py. No network.

# CME_MRY0T4 for BGD with the default selections: one value per dimension.
ws_one_series <- function() {
  tibble::tibble(
    iso3 = rep("BGD", 3), country = "Bangladesh", period = c(2018, 2019, 2020),
    geo_type = 0, indicator = "CME_MRY0T4",
    indicator_name = "Under-five mortality rate",
    value = c(33.5, 31.9, 30.1), unit = "D_PER_1000_B",
    sex = "_T", wealth_quintile = "_T",
    obs_status = c("A", "A", "P"), data_source = "UN IGME 2023"
  )
}

# ws_one_series() once per value of `col`, the value raised by 0, 1, 2, ...
ws_by <- function(col, values) {
  dplyr::bind_rows(lapply(seq_along(values), function(i) {
    x <- ws_one_series()
    x[[col]] <- values[i]
    x$value <- x$value + (i - 1)
    x
  }))
}

# --- One indicator, the default selections: today's columns plus geo_type ---

test_that("wide with the default selections keeps today's columns plus geo_type", {
  # GET-F01: one row, iso3 country geo_type and the years
  got <- apply_format(ws_one_series(), "wide", indicators = "CME_MRY0T4")
  expect_identical(names(got), c("iso3", "country", "geo_type", "y2018", "y2019", "y2020"))
  expect_equal(nrow(got), 1L)
})

test_that("wide_indicators with one indicator pivots without a warning", {
  # GET-F07: it always pivots, one column for the indicator; it returned the
  # long table with a "designed for multiple indicators" message
  expect_warning(got <- apply_format(ws_one_series(), "wide_indicators",
                                     indicators = "CME_MRY0T4"), NA)
  expect_identical(names(got), c("iso3", "country", "geo_type", "period", "CME_MRY0T4"))
  expect_equal(got$CME_MRY0T4, c(33.5, 31.9, 30.1))
})

test_that("sex = ALL stays an id column in wide", {
  # GET-F02: three sex values; pivot_wider made list-columns with a warning
  df <- ws_by("sex", c("F", "M", "_T"))
  expect_warning(got <- apply_format(df, "wide", indicators = "CME_MRY0T4"), NA)
  expect_identical(names(got)[1:4], c("iso3", "country", "geo_type", "sex"))
  expect_identical(got$sex, c("F", "M", "_T"))
  expect_equal(got$y2020, c(30.1, 31.1, 32.1))
  expect_false(any(vapply(got, is.list, logical(1))))
})

test_that("wide_dimensions keeps a second dimension apart", {
  # GET-F04: pivot sex while wealth has two values: wealth_quintile is an id column
  df <- ws_by("wealth_quintile", c("Q1", "Q5"))
  got <- apply_format(df, "wide_dimensions", pivot = "sex", indicators = "CME_MRY0T4")
  expect_identical(names(got), c("iso3", "country", "geo_type", "period", "indicator",
                                 "wealth_quintile", "value__T"))
  expect_equal(nrow(got), 6L)
})

test_that("wide_dimensions pivots any dimension", {
  # GET-F08: disability_status, which wide_attributes did not allow
  df <- ws_by("disability_status", c("PD", "PWD"))
  got <- apply_format(df, "wide_dimensions", pivot = "disability_status",
                      indicators = "CME_MRY0T4")
  expect_true(all(c("value_PD", "value_PWD") %in% names(got)))
  expect_false("disability_status" %in% names(got))
})

test_that("the former per-dimension formats are wide_dimensions with that pivot", {
  # language_qa: wide_sex, wide_age, wide_wealth, wide_residence and
  # wide_maternal_edu = wide_dimensions with that pivot (they made
  # <indicator>_<code> columns and dropped the other dimensions)
  aliases <- c(wide_sex = "sex", wide_age = "age", wide_wealth = "wealth_quintile",
               wide_residence = "residence", wide_maternal_edu = "maternal_edu_lvl")
  for (fmt in names(aliases)) {
    dim <- aliases[[fmt]]
    df <- ws_by(dim, c("A1", "A2"))
    a <- apply_format(df, fmt, indicators = "CME_MRY0T4")
    b <- apply_format(df, "wide_dimensions", pivot = dim, indicators = "CME_MRY0T4")
    expect_identical(a, b, info = fmt)
    expect_true(all(c("value_A1", "value_A2") %in% names(a)), info = fmt)
    expect_identical(.check_format(fmt)$format, "wide_dimensions")
    expect_identical(.check_format(fmt)$pivot, dim)
  }
})

# --- No observation merged: a collision is an error, a duplicate counts once ---

test_that("two rows for one cell are an error naming the cell", {
  # Two rows that differ only in obs_status claim one cell: pivot_wider made a
  # list-column. Now an error naming the cell and what differs.
  extra <- ws_one_series()[3, ]
  extra$value <- 29
  extra$obs_status <- "E"
  df <- dplyr::bind_rows(ws_one_series(), extra)
  err <- expect_error(apply_format(df, "wide", indicators = "CME_MRY0T4"),
                      class = "unicef_invalid_request")
  expect_match(conditionMessage(err), "iso3=BGD.*period=2020.*obs_status")
  expect_identical(conditionMessage(err), paste0(
    "format='wide' cannot hold these rows without merging two observations into ",
    "one cell: iso3=BGD, period=2020. They differ in obs_status. format='long' ",
    "returns them all."))
})

test_that("the same observation twice fills its cell once", {
  # keep_duplicates = TRUE keeps exact duplicates; a wide cell holds one
  df <- dplyr::bind_rows(ws_one_series(), ws_one_series()[2, ])
  got <- apply_format(df, "wide", indicators = "CME_MRY0T4")
  expect_equal(nrow(got), 1L)
  expect_equal(got$y2019, 31.9)
  # Also where the result has no data_source column
  got <- apply_format(df[setdiff(names(df), "data_source")], "wide", indicators = "CME_MRY0T4")
  expect_equal(nrow(got), 1L)
  expect_equal(got$y2019, 31.9)
})

test_that("a row with no value fills no cell", {
  extra <- ws_one_series()[1, ]
  extra$value <- NA_real_
  extra$obs_status <- "M"
  got <- apply_format(dplyr::bind_rows(ws_one_series(), extra), "wide",
                      indicators = "CME_MRY0T4")
  expect_equal(got$y2018, 33.5)
})

test_that("a row with no code in a pivot dimension is left out with a warning", {
  df <- ws_by("sex", c("F", "M"))
  df$sex[1] <- NA_character_
  expect_warning(
    got <- apply_format(df, "wide_dimensions", pivot = "sex", indicators = "CME_MRY0T4"),
    paste0("format='wide_dimensions': 1 row(s) with no code in a pivot dimension ",
           "cannot be placed in a column and are left out; format='long' returns them."),
    fixed = TRUE)
  expect_equal(got$value_F, c(NA, 31.9, 30.1))
  expect_equal(got$value_M, c(34.5, 32.9, 31.1))
})

# --- Empty results, and the checks on format and pivot ---

test_that("an empty result keeps its id columns", {
  # GET-F05
  cases <- list(
    wide = c("iso3", "country", "geo_type"),
    wide_indicators = c("iso3", "country", "geo_type", "period"),
    wide_dimensions = c("iso3", "country", "geo_type", "period", "indicator")
  )
  for (fmt in names(cases)) {
    empty <- ws_one_series()[0, ]
    attr(empty, "query_status") <- "filtered_to_empty"
    got <- apply_format(empty, fmt, pivot = if (fmt == "wide_dimensions") "sex",
                        indicators = "CME_MRY0T4")
    expect_identical(names(got), cases[[fmt]], info = fmt)
    expect_equal(nrow(got), 0L, info = fmt)
    expect_identical(attr(got, "query_status"), "filtered_to_empty", info = fmt)
    expect_identical(names(.empty_wide_frame(empty, fmt, "CME_MRY0T4")), cases[[fmt]])
  }
})

test_that("an empty wide result of several indicators has the indicator column", {
  got <- .empty_wide_frame(ws_one_series()[0, ], "wide", c("CME_MRY0T4", "CME_MRM0"))
  expect_identical(names(got), c("iso3", "country", "geo_type", "indicator"))
})

test_that("an unknown format is refused, before any request", {
  expect_error(.check_format("wider", NULL), "not a format", class = "unicef_invalid_request")
  # Before any request: no network is reached
  expect_error(unicefData(indicator = "CME_MRY0T4", format = "wider"),
               "not a format", class = "unicef_invalid_request")
})

test_that("wide_dimensions needs a pivot, before any request", {
  expect_error(.check_format("wide_dimensions", NULL), "needs pivot",
               class = "unicef_invalid_request")
  expect_error(unicefData(indicator = "CME_MRY0T4", format = "wide_dimensions"),
               "needs pivot", class = "unicef_invalid_request")
})

test_that("an attribute cannot be pivoted", {
  for (attr_name in c("obs_status", "unit", "data_source", "value")) {
    expect_error(.check_format("wide_dimensions", attr_name),
                 "not a disaggregation dimension", class = "unicef_invalid_request")
  }
})

test_that("a dimension the result lacks cannot be pivoted", {
  expect_error(apply_format(ws_one_series(), "wide_dimensions", pivot = "age",
                            indicators = "CME_MRY0T4"),
               "not a dimension of the result", class = "unicef_invalid_request")
})

test_that("wide_attributes is an alias", {
  expect_identical(.check_format("wide_attributes", "sex")$format, "wide_dimensions")
})

# --- Layer L1 (spec conformance.offline_fixtures): spec/fixtures/wide ---
#
# The synthetic long table is pivoted with the package's own code and compared
# with each expected file, by the rules of conformance.comparison: id columns
# in order, value columns as a set (R's y prefix of wide's years stripped),
# rows in the mode's sort, doubles within the relative tolerance.

ws_repo <- function(...) testthat::test_path("..", "..", "..", ...)

ws_spec <- function() {
  path <- ws_repo("spec", "unicefdata_api.yaml")
  need_repo_file(path, "the wide formats' layer L1")
  yaml::read_yaml(path)
}

ws_csv <- function(path) {
  utils::read.csv(path, colClasses = "character", na.strings = character(0),
                  check.names = FALSE, encoding = "UTF-8")
}

# long.csv as the long result holds it: codes as text, missing as NA.
ws_read_long <- function(spec, manifest) {
  path <- ws_repo(manifest$dir, manifest$input)
  need_repo_file(path, "the wide formats' layer L1")
  df <- ws_csv(path)
  for (col in names(df)) df[[col]][df[[col]] == ""] <- NA_character_
  for (col in c("period", "geo_type", "value")) df[[col]] <- as.numeric(df[[col]])
  tibble::as_tibble(df)
}

# conventions.canonical_output: doubles with 15 significant digits.
ws_canon <- function(v) {
  ifelse(is.na(v), "", if (is.double(v)) sprintf("%.15g", v) else as.character(v))
}

ws_spec_ids <- c("iso3", "country", "geo_type", "period", "indicator", "sex",
                 "wealth_quintile", "residence", "education_level", "data_source")

ws_compare <- function(got, expected_file, format, tol) {
  exp <- ws_csv(expected_file)
  got_cols <- names(got)
  if (format == "wide") got_cols <- sub("^y([0-9])", "\\1", got_cols)
  exp_ids <- names(exp)[names(exp) %in% ws_spec_ids]
  got_ids <- got_cols[got_cols %in% ws_spec_ids]
  value_cols <- setdiff(names(exp), ws_spec_ids)
  problems <- character(0)
  if (!identical(got_ids, exp_ids)) {
    problems <- c(problems, sprintf("id columns %s, expected %s",
                                    paste(got_ids, collapse = " "), paste(exp_ids, collapse = " ")))
  }
  if (!setequal(setdiff(got_cols, got_ids), value_cols)) {
    problems <- c(problems, sprintf("value columns %s, expected %s",
                                    paste(sort(setdiff(got_cols, got_ids)), collapse = " "),
                                    paste(sort(value_cols), collapse = " ")))
  }
  if (nrow(got) != nrow(exp)) problems <- c(problems, sprintf("%d rows, expected %d", nrow(got), nrow(exp)))
  if (length(problems) > 0) return(problems)
  g <- as.data.frame(got)
  names(g) <- got_cols
  for (col in names(exp)) {
    a <- ws_canon(g[[col]])
    b <- exp[[col]]
    same <- a == b | (suppressWarnings(!is.na(as.numeric(a)) & !is.na(as.numeric(b))) &
      abs(suppressWarnings(as.numeric(a) - as.numeric(b))) <=
        tol * pmax(abs(suppressWarnings(as.numeric(a))), abs(suppressWarnings(as.numeric(b)))))
    same[is.na(same)] <- FALSE
    for (i in which(!same)) {
      problems <- c(problems, sprintf("row %d, %s: '%s', expected '%s'", i, col, a[i], b[i]))
      if (length(problems) > 5) return(problems)
    }
  }
  problems
}

# Each output's long input and indicators, as Python's test reads them.
ws_case <- function(spec, manifest, out) {
  long <- ws_read_long(spec, manifest)
  if (!is.null(out$indicators)) long <- long[long$indicator %in% unlist(out$indicators), ]
  inds <- if (!is.null(out$indicators)) unlist(out$indicators) else sort(unique(long$indicator))
  list(long = long, indicators = inds)
}

test_that("each wide format makes the expected table (L1)", {
  spec <- ws_spec()
  manifest <- spec$conformance$offline_fixtures$wide
  tol <- spec$conformance$comparison$tolerance_relative
  expect_length(manifest$outputs, 5L)
  for (out in manifest$outputs) {
    case <- ws_case(spec, manifest, out)
    # No format warns on this table
    expect_warning(got <- apply_format(case$long, out$format, pivot = unlist(out$pivot),
                                       indicators = case$indicators), NA)
    expect_identical(ws_compare(got, ws_repo(manifest$dir, out$file), out$format, tol),
                     character(0), info = out$file)
  }
})

test_that("wide_attributes is wide_dimensions (L1)", {
  # language_qa: wide_attributes = wide_dimensions
  spec <- ws_spec()
  manifest <- spec$conformance$offline_fixtures$wide
  for (out in manifest$outputs) {
    if (out$format != "wide_dimensions") next
    case <- ws_case(spec, manifest, out)
    a <- apply_format(case$long, "wide_attributes", pivot = unlist(out$pivot),
                      indicators = case$indicators)
    b <- apply_format(case$long, "wide_dimensions", pivot = unlist(out$pivot),
                      indicators = case$indicators)
    expect_identical(a, b, info = out$file)
  }
})

test_that("the former per-dimension formats are wide_dimensions with that pivot (L1)", {
  # language_qa: wide_sex, wide_wealth and wide_residence on the fixture's
  # dimensions; wide_age and wide_maternal_edu, whose dimensions it lacks,
  # refuse as wide_dimensions does
  spec <- ws_spec()
  long <- ws_read_long(spec, spec$conformance$offline_fixtures$wide)
  inds <- c("IND_A", "IND_B", "IND_C")
  for (fmt in c("wide_sex", "wide_wealth", "wide_residence")) {
    dim <- .check_format(fmt)$pivot
    expect_identical(apply_format(long, fmt, indicators = inds),
                     apply_format(long, "wide_dimensions", pivot = dim, indicators = inds),
                     info = fmt)
  }
  expect_identical(
    names(apply_format(long, "wide_sex", indicators = inds)),
    names(ws_csv(ws_repo("spec", "fixtures", "wide", "wide_dimensions_sex.csv"))))
  for (fmt in c("wide_age", "wide_maternal_edu")) {
    expect_error(apply_format(long, fmt, indicators = inds),
                 "not a dimension of the result", class = "unicef_invalid_request")
  }
})

test_that("geo_type comes right after country in every wide format", {
  spec <- ws_spec()
  long <- ws_read_long(spec, spec$conformance$offline_fixtures$wide)
  for (fmt in c("wide", "wide_indicators", "wide_dimensions")) {
    got <- apply_format(long, fmt, pivot = if (fmt == "wide_dimensions") "sex",
                        indicators = c("IND_A", "IND_B", "IND_C"))
    expect_identical(names(got)[1:3], c("iso3", "country", "geo_type"), info = fmt)
  }
})

# --- Two sources in one cell (#476): the row group splits by source ---

# HIV_AIDS-like: BGD has a DHS and an AIS value for 2019 (one cell, two
# sources), DHS alone in 2018 and MICS alone in 2020; NPL one source a year.
ws_two_sources <- function() {
  tibble::tibble(
    iso3 = c("BGD", "BGD", "BGD", "BGD", "NPL", "NPL"),
    country = c(rep("Bangladesh", 4), rep("Nepal", 2)),
    period = c(2018, 2019, 2019, 2020, 2018, 2019),
    geo_type = 0, indicator = "HVA_PREV",
    value = c(38, 37, 36, 35, 20, 19),
    sex = "_T", obs_status = "A",
    data_source = c("DHS", "DHS", "AIS", "MICS", "DHS", "MICS")
  )
}

test_that("wide splits the row group two sources share and labels every row", {
  # #476 D2: BGD gets one row per source, each with its real source (DHS 2018
  # sits on the DHS row); NPL, with no shared cell, one row and an empty
  # data_source.
  got <- apply_format(ws_two_sources(), "wide", indicators = "HVA_PREV")
  expect_identical(names(got), c("iso3", "country", "geo_type", "data_source",
                                 "y2018", "y2019", "y2020"))
  bgd <- got[got$iso3 == "BGD", ]
  ais <- bgd[bgd$data_source %in% "AIS", ]
  dhs <- bgd[bgd$data_source %in% "DHS", ]
  expect_equal(ais$y2019, 36)
  expect_true(is.na(ais$y2018))
  expect_equal(c(dhs$y2018, dhs$y2019), c(38, 37))
  expect_equal(bgd$y2020[bgd$data_source %in% "MICS"], 35)
  npl <- got[got$iso3 == "NPL", ]
  expect_equal(nrow(npl), 1L)
  expect_true(is.na(npl$data_source))
  expect_equal(c(npl$y2018, npl$y2019), c(20, 19))
})

test_that("wide_indicators splits only the period with two sources", {
  got <- apply_format(ws_two_sources(), "wide_indicators", indicators = "HVA_PREV")
  expect_identical(names(got), c("iso3", "country", "geo_type", "period", "data_source",
                                 "HVA_PREV"))
  b19 <- got$iso3 == "BGD" & got$period == 2019
  expect_identical(sort(got$data_source[b19]), c("AIS", "DHS"))
  expect_true(all(is.na(got$data_source[!b19])))
  expect_equal(sum(!b19), 4L)
})

test_that("no data_source column where no cell has two sources", {
  df <- ws_two_sources()
  df <- df[df$data_source != "AIS", ]
  got <- apply_format(df, "wide", indicators = "HVA_PREV")
  expect_false("data_source" %in% names(got))
  expect_equal(nrow(got), 2L)
})

test_that("the same value under two sources is still two rows", {
  # Identical values under two source codes (185 such cells in MNCH) are two
  # observations of two sources, as no_total_served says: split, not one
  df <- ws_two_sources()
  df$value[df$data_source == "AIS"] <- 37
  got <- apply_format(df, "wide", indicators = "HVA_PREV")
  bgd <- got[got$iso3 == "BGD", ]
  expect_identical(sort(bgd$data_source), c("AIS", "DHS", "MICS"))
  expect_equal(sort(bgd$y2019), c(37, 37))
})

test_that("two rows for one cell with no source on either are an error", {
  # #476 D8: nothing tells them apart, so a collision
  df <- ws_two_sources()
  df$data_source <- NA_character_
  expect_error(apply_format(df, "wide", indicators = "HVA_PREV"),
               "iso3=BGD.*period=2019", class = "unicef_invalid_request")
})

test_that("a source and no source in one cell split", {
  df <- ws_two_sources()
  df$data_source[df$data_source == "AIS"] <- NA_character_
  got <- apply_format(df, "wide", indicators = "HVA_PREV")
  bgd <- got[got$iso3 == "BGD", ]
  expect_equal(nrow(bgd), 3L)
  expect_equal(sum(is.na(bgd$data_source)), 1L)
  expect_equal(bgd$y2019[is.na(bgd$data_source)], 36)
})

test_that("wide_dimensions splits by source too", {
  got <- apply_format(ws_two_sources(), "wide_dimensions", pivot = "sex",
                      indicators = "HVA_PREV")
  expect_identical(names(got), c("iso3", "country", "geo_type", "period", "indicator",
                                 "data_source", "value__T"))
  expect_equal(nrow(got), 6L)
})

test_that("the no_total_served hint says the wide layout keeps each source", {
  # #476 D3: the code and message as in long; the hint adds the layout
  long_w <- suppressWarnings(.no_total_served(ws_two_sources(), character(0)))
  wide_w <- suppressWarnings(.no_total_served(ws_two_sources(), character(0), wide = TRUE))
  expect_identical(wide_w$code, "no_total_served")
  expect_identical(wide_w$message, long_w$message)
  expect_identical(wide_w$hint, paste0(
    long_w$hint, "; the wide layout keeps one row per source for these country-years"))
})
