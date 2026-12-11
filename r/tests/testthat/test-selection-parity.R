# =============================================================================
# One selection rule for every disaggregation, the same in Python and Stata
# =============================================================================
#   NULL                                  -> the dimension's default (total)
#   "Q1" / c("Q1","Q5") / "Q1+Q5" /
#   "Q1 Q5" / "Q1,Q5" / "q1+q5"           -> those codes
#   "ALL" (any case, anywhere)            -> every value served, total included
#   codes not served                      -> dropped, with a warning
#   no code served                        -> 0 rows (fail closed)
#   "_T" alone, not served                -> the default (never 0 rows)
#   a dimension the data does not have    -> ignored, with a warning
#
# Before 3 Dec 2026 wealth, residence, maternal_edu, education_level and
# disability took one value compared with ==: a vector errored, "Q1+Q5"
# matched nothing, and a value not served kept every row. The Python twin is
# python/tests/test_selection_parity.py; the Stata one is QA DL-14.
# No network.
# =============================================================================

fu <- function(...) unicefData:::filter_unicef_data(..., verbose = FALSE)

# BRA 2020: every sex x wealth cell (F/M/_T x Q1..Q5/_T), 18 rows.
grid <- expand.grid(SEX = c("_T", "F", "M"),
                    WEALTH_QUINTILE = c("_T", "Q1", "Q2", "Q3", "Q4", "Q5"),
                    stringsAsFactors = FALSE)
grid$REF_AREA <- "BRA"
grid$INDICATOR <- "CME_MRY0T4"
grid$TIME_PERIOD <- "2020"
grid$OBS_VALUE <- seq_len(nrow(grid))

test_that("parse_selection splits every spelling the same way", {
  ps <- unicefData:::.parse_selection
  expect_null(ps(NULL))
  expect_null(ps(""))
  expect_equal(ps("Q1"), "Q1")
  expect_equal(ps("Q1+Q5"), c("Q1", "Q5"))
  expect_equal(ps("Q1 Q5"), c("Q1", "Q5"))
  expect_equal(ps("Q1, Q5"), c("Q1", "Q5"))
  expect_equal(ps(c("Q1", "Q5")), c("Q1", "Q5"))
  expect_equal(ps(c("Q1+Q2", "Q5")), c("Q1", "Q2", "Q5"))
  expect_equal(ps("all"), "ALL")
  expect_equal(ps(c("Q1", "All")), "ALL")
})

test_that("the default is the total", {
  out <- fu(grid, sex = "_T")
  expect_equal(nrow(out), 1)
  expect_equal(out$WEALTH_QUINTILE, "_T")
})

for (spelling in list("Q1+Q5", "Q1 Q5", "Q1,Q5", c("Q1", "Q5"), "q1+q5")) {
  test_that(sprintf("several codes: %s", paste(spelling, collapse = " | ")), {
    out <- fu(grid, sex = "_T", wealth = spelling)
    expect_setequal(out$WEALTH_QUINTILE, c("Q1", "Q5"))
    expect_equal(nrow(out), 2)
  })
}

test_that("ALL keeps every value, the total included", {
  out <- fu(grid, sex = "_T", wealth = "ALL")
  expect_setequal(out$WEALTH_QUINTILE, c("_T", "Q1", "Q2", "Q3", "Q4", "Q5"))
  expect_equal(nrow(fu(grid, sex = "all", wealth = "ALL")), 18)
})

test_that("a sex vector and a wealth vector compose", {
  out <- fu(grid, sex = c("F", "M"), wealth = c("Q1", "Q5"))
  expect_equal(nrow(out), 4)
  expect_setequal(out$SEX, c("F", "M"))
})

test_that("codes partly unserved keep the served ones and warn", {
  expect_warning(out <- fu(grid, sex = "_T", wealth = "Q1+Q9"), "Q9 not in the data")
  expect_equal(out$WEALTH_QUINTILE, "Q1")
})

test_that("no code served returns 0 rows", {
  expect_warning(out <- fu(grid, sex = "_T", wealth = "Q9"), "returning 0 rows")
  expect_equal(nrow(out), 0)
})

test_that("an unserved total behaves like the default", {
  no_total <- grid[grid$SEX != "_T", ]
  out <- fu(no_total, sex = "_T")
  expect_setequal(unique(out$SEX), c("F", "M"))
})

test_that("a dimension the data lacks is ignored with a warning", {
  expect_warning(out <- fu(grid, sex = "_T", residence = "U"), "has no residence dimension")
  expect_equal(nrow(out), 1)
})

# Residence words (#239): URBAN, RURAL and TOTAL are what users type; the API
# serves U, R and _T. They were passed on unchanged and returned 0 rows in all
# three languages. Live cases R02 and R03 in tests/fixtures/selection_cases.txt
# check the same on real data.
test_that("words_to_codes maps the residence words, in any case", {
  wc <- unicefData:::.words_to_codes
  expect_equal(wc("RESIDENCE", c("URBAN", "RURAL")), c("U", "R"))
  expect_equal(wc("residence", "urban"), "U")
  expect_equal(wc("RESIDENCE", "Total"), "_T")
  expect_equal(wc("RESIDENCE", c("U", "URBAN")), "U")
  expect_equal(wc("RESIDENCE", "ALL"), "ALL")
  expect_null(wc("RESIDENCE", NULL))
  expect_equal(wc("WEALTH_QUINTILE", "TOTAL"), "TOTAL")
})

res_grid <- data.frame(REF_AREA = "BRA", INDICATOR = "NT_ANT_HAZ_NE2", SEX = "_T",
                       RESIDENCE = c("_T", "U", "R"), TIME_PERIOD = "2020",
                       OBS_VALUE = 1:3, stringsAsFactors = FALSE)
for (case in list(list("URBAN", "U"), list("RURAL", "R"), list("URBAN RURAL", c("U", "R")),
                  list("urban+Rural", c("U", "R")), list(c("URBAN", "R"), c("U", "R")),
                  list("TOTAL", "_T"), list("total", "_T"))) {
  test_that(sprintf("residence words mean the codes: %s", paste(case[[1]], collapse = " | ")), {
    expect_no_warning(out <- fu(res_grid, sex = "_T", residence = case[[1]]))
    expect_setequal(out$RESIDENCE, case[[2]])
  })
}

test_that("TOTAL on a dimension the data lacks is not warned about, as _T", {
  expect_no_warning(out <- fu(grid, sex = "_T", residence = "TOTAL"))
  expect_equal(nrow(out), 1)
})

test_that("unicefData() decides default filters without erroring on vectors", {
  # `sex == "_T"` on c("F", "M") gave a length-2 condition, which `||` refuses.
  src <- deparse(body(unicefData))
  expect_false(any(grepl('is_default_filters <- (sex == "_T")', src, fixed = TRUE)))
})

# --- Defaults where _T is not served -------------------------------------
# No selection: _T wherever it is served, whatever the metadata says; where it
# is not, age takes the first of _T Y0T4 Y0T14 Y0T17 Y15T49 ALLAGE, disability
# PD, and any other dimension keeps every value. Same as Python; the live
# cases in tests/fixtures/selection_cases.txt check it on real indicators.

one_dim <- function(col, codes) {
  d <- data.frame(REF_AREA = "BRA", INDICATOR = "CME_MRY0T4", TIME_PERIOD = "2020",
                  SEX = "_T", OBS_VALUE = seq_along(codes), stringsAsFactors = FALSE)
  d[[col]] <- codes
  d
}

test_that("age defaults to _T, else the first served of the age list, else all", {
  expect_equal(unique(fu(one_dim("AGE", c("_T", "Y0T4", "M0T11")))$AGE), "_T")
  expect_equal(unique(fu(one_dim("AGE", c("Y0T4", "M0T11", "M12T23")))$AGE), "Y0T4")
  expect_equal(unique(fu(one_dim("AGE", c("Y15T19", "Y15T49", "Y20T24")))$AGE), "Y15T49")
  expect_setequal(unique(fu(one_dim("AGE", c("Y2T4", "Y3T4")))$AGE), c("Y2T4", "Y3T4"))
})

test_that("disability defaults to _T, else PD", {
  expect_equal(unique(fu(one_dim("DISABILITY_STATUS", c("_T", "PD", "PWD")))$DISABILITY_STATUS), "_T")
  expect_equal(unique(fu(one_dim("DISABILITY_STATUS", c("PD", "PWD")))$DISABILITY_STATUS), "PD")
})

test_that("the total is the default whatever the metadata says", {
  # CME_MRY0T4's metadata lists no RESIDENCE total; _T is served all the same.
  out <- fu(one_dim("RESIDENCE", c("_T", "U", "R")), indicator_code = "CME_MRY0T4")
  expect_equal(unique(out$RESIDENCE), "_T")
  out <- fu(one_dim("RESIDENCE", c("U", "R")), indicator_code = "CME_MRY0T4")
  expect_setequal(unique(out$RESIDENCE), c("U", "R"))
})

# --- Reshaped output: the same selection, then the pivot ------------------

test_that("wide_attributes pivots the selection; the default is the total", {
  wide <- function(...) {
    unicefData:::apply_format(unicefData:::clean_unicef_data(fu(grid, ...)),
                              "wide_attributes", pivot = "wealth_quintile")
  }
  w <- wide(sex = "_T", wealth = "Q1+Q5")
  expect_true(all(c("value_Q1", "value_Q5") %in% names(w)))
  expect_false(any(c("value_Q2", "value__T") %in% names(w)))
  w <- wide(sex = "_T")
  expect_true("value__T" %in% names(w))
  expect_false("value_Q1" %in% names(w))
})

# --- The user is told when a default drops values -------------------------
# One line per dimension a default narrowed, with the values left out, then
# how to get them. The same note in Python and Stata.

note_of <- function(...) {
  msgs <- character(0)
  withCallingHandlers(
    unicefData:::filter_unicef_data(..., verbose = TRUE),
    message = function(m) { msgs <<- c(msgs, conditionMessage(m)); invokeRestart("muffleMessage") }
  )
  unlist(strsplit(paste(msgs, collapse = ""), "\n"))
}

test_that("the defaults note lists the other values served", {
  lines <- note_of(grid, sex = "_T", indicator_code = "CME_MRY0T4")
  expect_true("Note: CME_MRY0T4 - defaults applied; other values are available:" %in% lines)
  expect_true("  sex: _T (default); also F M" %in% lines)
  expect_true("  wealth: _T (default); also Q1 Q2 Q3 Q4 Q5" %in% lines)
  expect_lt(match("  sex: _T (default); also F M", lines),
            match("  wealth: _T (default); also Q1 Q2 Q3 Q4 Q5", lines))
  expect_true('  Select them with the option, e.g. sex = "F", or "ALL" for every value.' %in% lines)
})

test_that("the defaults note names only the defaulted dimensions", {
  lines <- note_of(grid, sex = "ALL")
  expect_true(any(startsWith(lines, "  wealth: _T (default)")))
  expect_false(any(startsWith(lines, "  sex:")))
  expect_false(any(grepl("defaults applied", note_of(grid, sex = "ALL", wealth = "Q1"))))
})

test_that("the defaults note gives a fallback default and dimensions without an option", {
  lines <- note_of(one_dim("DISABILITY_STATUS", c("PD", "PWD")), sex = "_T")
  expect_true("  disability: PD (default); also PWD" %in% lines)
  expect_equal(
    unicefData:::.format_default_note("WS_SCH_W-I", list(
      list(option = "sch_type", chosen = "_T", others = c("PRE_SCH", "PRI_SCH")),
      list(option = "residence", chosen = "_T", others = c("R", "U")))),
    c("Note: WS_SCH_W-I - defaults applied; other values are available:",
      "  residence: _T (default); also R U",
      "  sch_type: _T (default); also PRE_SCH PRI_SCH",
      '  Select them with the option, e.g. residence = "R", or "ALL" for every value.',
      "  sch_type: no option; raw = TRUE returns every value."))
})
