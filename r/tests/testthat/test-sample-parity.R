# Schema sample values: R and Python apply the same rules (#302 part 2).
# Both languages are checked against the same expected output,
# fixtures/api_responses/sample_data_parity.expected.yaml (written by Python;
# python/tests/test_sample_parity.py checks Python against it).

API_DIR <- get_api_fixtures_dir()
FIXTURE <- file.path(API_DIR, "sample_data_parity.csv")
EXPECTED <- file.path(API_DIR, "sample_data_parity.expected.yaml")

# Compare one summary with the expected one, field by field
expect_summary_equal <- function(got, want, label) {
  expect_identical(names(got), names(want), info = label)
  for (col in names(want)) {
    g <- got[[col]]
    w <- want[[col]]
    info <- paste(label, col)
    expect_identical(g$type, w$type, info = info)
    expect_equal(as.numeric(g$total_count), as.numeric(w$total_count), info = info)
    if (identical(w$type, "numerical")) {
      expect_equal(g$min, as.numeric(w$min), info = info)
      expect_equal(g$max, as.numeric(w$max), info = info)
    } else {
      expect_identical(as.character(unlist(g$values)),
                       as.character(unlist(w$values)), info = info)
      expect_identical(g$is_exhaustive, w$is_exhaustive, info = info)
    }
  }
}

test_that("the sample summary matches the shared expected output", {
  skip_if_not(file.exists(FIXTURE) && file.exists(EXPECTED), "parity fixture missing")
  text <- paste(readLines(FIXTURE, encoding = "UTF-8", warn = FALSE), collapse = "\n")
  want <- yaml::read_yaml(EXPECTED)
  cat_cols <- unlist(want$categorical_cols)

  expect_summary_equal(.summarise_sample_csv(text, categorical_cols = cat_cols),
                       want$full, "full")
  expect_summary_equal(.summarise_sample_csv(text, max_rows = 3, categorical_cols = cat_cols),
                       want$max_rows_3, "max_rows = 3")
})

test_that("the sample block matches the shared expected output (#305)", {
  skip_if_not(file.exists(FIXTURE) && file.exists(EXPECTED), "parity fixture missing")
  text <- paste(readLines(FIXTURE, encoding = "UTF-8", warn = FALSE), collapse = "\n")
  want <- yaml::read_yaml(EXPECTED)
  cat_cols <- unlist(want$categorical_cols)

  expect_identical(.summarise_sample(text, categorical_cols = cat_cols)$sample,
                   want$sample_full)
  expect_identical(.summarise_sample(text, max_rows = 3, categorical_cols = cat_cols)$sample,
                   want$sample_max_rows_3)
  expect_identical(.summarise_sample(text, categorical_cols = cat_cols,
                                     start_period = "2020")$sample,
                   want$sample_start_period)
})

test_that("is_exhaustive needs a complete sample (#305)", {
  skip_if_not(file.exists(FIXTURE) && file.exists(EXPECTED), "parity fixture missing")
  text <- paste(readLines(FIXTURE, encoding = "UTF-8", warn = FALSE), collapse = "\n")
  cat_cols <- unlist(yaml::read_yaml(EXPECTED)$categorical_cols)
  full <- .summarise_sample_csv(text, categorical_cols = cat_cols)
  expect_true(full$INDICATOR$is_exhaustive)
  for (args in list(list(max_rows = 3), list(start_period = "2020"))) {
    got <- do.call(.summarise_sample_csv,
                   c(list(text, categorical_cols = cat_cols), args))
    flags <- unlist(lapply(got, function(x) x$is_exhaustive))
    expect_true(length(flags) > 0)
    expect_false(any(flags), info = names(args))
  }
})

test_that("exactly max_rows records is not truncated (#305)", {
  text <- "INDICATOR\nA\nB\n\n"
  got <- .summarise_sample(text, max_rows = 2)
  expect_false(got$sample$truncated)
  expect_identical(got$sample$rows_read, 2L)
  expect_true(got$columns$INDICATOR$is_exhaustive)
  got <- .summarise_sample(paste0(text, "C\n"), max_rows = 2)
  expect_true(got$sample$truncated)
  expect_identical(unlist(got$columns$INDICATOR$values), c("A", "B"))
  expect_false(got$columns$INDICATOR$is_exhaustive)
})

test_that("the sample block is written as Python writes it (#305)", {
  path <- withr::local_tempfile(fileext = ".yaml")
  .write_schema_yaml(list(sample = .summarise_sample("INDICATOR\nA\n",
                                                     start_period = "2020")$sample),
                     path)
  expect_identical(readLines(path),
                   c("sample:", "  start_period: '2020'", "  max_rows: 10000",
                     "  rows_read: 1", "  truncated: false", "  top_n: 10"))
})

test_that("coded columns stay text: F, TRUE and 20232024 are not numbers", {
  text <- "OBS_CONF,SERIES_YEAR,IN_AGGREGATE\nF,20232024,TRUE\nF,2020,FALSE\n"
  got <- .summarise_sample_csv(text, categorical_cols = c("OBS_CONF", "SERIES_YEAR"))
  expect_identical(got$OBS_CONF$values, list("F"))
  expect_identical(unlist(got$SERIES_YEAR$values), c("2020", "20232024"))
  expect_identical(got$IN_AGGREGATE$type, "categorical")
  expect_identical(unlist(got$IN_AGGREGATE$values), c("FALSE", "TRUE"))
})

test_that("sync writes the sample block, and no list is exhaustive (#305)", {
  skip_if_not(file.exists(FIXTURE), "parity fixture missing")
  text <- paste(readLines(FIXTURE, encoding = "UTF-8", warn = FALSE), collapse = "\n")
  urls <- character(0)
  out <- withr::local_tempdir()
  local_mocked_bindings(
    get_dataflow_list = function(...) data.frame(
      id = "CME", name = "Child mortality", version = "1.0", agency = "UNICEF",
      stringsAsFactors = FALSE),
    get_dataflow_schema = function(...) list(
      dimensions = list(list(id = "REF_AREA", position = 1L, codelist = "CL_COUNTRY"),
                        list(id = "INDICATOR", position = 2L, codelist = "CL_INDICATOR"),
                        list(id = "SEX", position = 3L, codelist = "CL_SEX")),
      time_dimension = "TIME_PERIOD", primary_measure = "OBS_VALUE",
      attributes = list(list(id = "OBS_CONF", codelist = "CL_OBS_CONF"))),
    fetch_with_retry = function(url, ...) {
      urls <<- c(urls, url)
      structure(list(content = charToRaw(enc2utf8(text)), status_code = 200L,
                     headers = list(`content-type` = "text/csv; charset=utf-8")),
                class = "response")
    }
  )
  sync_dataflow_schemas(output_dir = out, verbose = FALSE)
  got <- yaml::read_yaml(file.path(out, "dataflows", "CME.yaml"))

  expect_match(urls[1], "startPeriod=2020$")
  expect_identical(got$sample, list(start_period = "2020", max_rows = 10000L,
                                    rows_read = 14L, truncated = FALSE, top_n = 10L))
  cols <- c(got$dimensions, got$attributes)
  names(cols) <- vapply(cols, function(x) x$id, character(1))
  expect_identical(unlist(cols$INDICATOR$values), c("CME_MRM0", "CME_MRY0T4", "cme_lower"))
  expect_identical(vapply(cols[c("REF_AREA", "INDICATOR", "SEX", "OBS_CONF")],
                          function(x) x$is_exhaustive, logical(1)),
                   c(REF_AREA = FALSE, INDICATOR = FALSE, SEX = FALSE, OBS_CONF = FALSE))
})

test_that("an empty response summarises to nothing", {
  expect_identical(.summarise_sample_csv(""), list())
  expect_identical(.summarise_sample("")$sample,
                   list(max_rows = 10000L, rows_read = 0L, truncated = FALSE,
                        top_n = 10L))
})

test_that("codes that look like YAML 1.1 numbers are written quoted", {
  # Unquoted, a YAML 1.1 reader (Python's PyYAML) reads 3_7_1 as 371 and
  # 2023_2024 as 20232024; R's own reader keeps them as text either way.
  path <- withr::local_tempfile(fileext = ".yaml")
  .write_schema_yaml(list(values = list("3_7_1", "2023_2024", "1_000.5",
                                        "2024", "Admin", "A_B")), path)
  lines <- readLines(path)
  expect_true(all(c('- "3_7_1"', '- "2023_2024"', '- "1_000.5"') %in% lines))
  expect_true("- Admin" %in% lines)
  expect_true("- A_B" %in% lines)
  expect_identical(unlist(yaml::read_yaml(path)$values),
                   c("3_7_1", "2023_2024", "1_000.5", "2024", "Admin", "A_B"))
})

test_that("schema files are written with true/false and full precision", {
  path <- withr::local_tempfile(fileext = ".yaml")
  .write_schema_yaml(list(is_exhaustive = TRUE, max = 1234567890.5, min = 2020), path)
  lines <- readLines(path)
  expect_true("is_exhaustive: true" %in% lines)
  expect_true("max: 1234567890.5" %in% lines)
  expect_true("min: 2020.0" %in% lines)
})
