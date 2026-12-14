# Selection cases shared with Python and Stata (live API).
#
# The cases live in tests/fixtures/selection_cases.txt at the repository root;
# python/tests/test_selection_cases.py and the Stata QA test DL-15
# (stata/qa/run_tests.do) read the same file, so the three clients are held to
# one rule:
#   - no selection: the total _T of every dimension; where _T is not served,
#     age falls back to the first of Y0T4 Y0T14 Y0T17 Y15T49 ALLAGE,
#     disability to PD, and any other dimension keeps every value;
#   - a selection: one code or several (spaces, + or commas; any case), or
#     ALL; codes not served are dropped with a warning, and if none is served
#     the result has 0 rows.
# "dim=A+B" means the column holds exactly the codes A and B; "rows=0" an
# empty result. Sets of codes, not row counts, so the cases hold when the data
# are revised. Skipped when the repository's tests/ folder is not reachable
# (R CMD check runs on the built package alone).

.selection_cases_file <- function() {
  root <- normalizePath(file.path(testthat::test_path(), "..", "..", ".."), mustWork = FALSE)
  file.path(root, "tests", "fixtures", "selection_cases.txt")
}

.selection_column <- function(df, dim) {
  candidates <- switch(dim,
    wealth = c("wealth_quintile", "wealth"),
    maternal_edu = c("maternal_edu_lvl", "matedu"),
    disability = c("disability_status"),
    dim
  )
  lower <- tolower(names(df))
  for (name in candidates) {
    hit <- which(lower == name)
    if (length(hit) > 0) return(names(df)[hit[1]])
  }
  NULL
}

# The error and edge paths use the same file (3.0.0): status= is the query
# status, error=not_found a call that must fail (class unicef_not_found),
# error=invalid one refused before it is sent (class unicef_invalid_request),
# warn= a phrase a warning must contain (underscores for spaces), cols=a+b
# columns that must be present; the option "raw" is raw = TRUE,
# "subnational" is subnational = TRUE, and
# "nofallback" is dataflow = <request> with fallback_dataflows = FALSE. With
# UNICEFDATA_PARITY_OUT set, each case's result is appended to that file for
# scripts/parity.py.
# circa (Y01-Y08): the option "circa" is circa = TRUE with year = <request>
# (no year when the request is empty); several options are separated by ";",
# with their requests in the same order ("circa;sex" and "2016;ALL");
# years=A+B means the whole years of the period column are exactly A and B
# (circa returns survey dates such as 2015.917); countries, like indicators,
# are separated by spaces. raw (C20-C24, #277): the option "latest" is
# latest = TRUE and "mrv" is mrv = <request>; year "2015,2020" is a list.
.selection_case_problems <- function(cs) {
  # Several indicators, separated by spaces (C15-C18).
  args <- list(indicator = strsplit(trimws(cs$indicator), "[[:space:]]+")[[1]],
               countries = strsplit(trimws(cs$country), "[[:space:]]+")[[1]])
  options <- if (nzchar(cs$option)) strsplit(cs$option, ";", fixed = TRUE)[[1]] else character(0)
  requests <- if (nzchar(cs$option)) strsplit(cs$request, ";", fixed = TRUE)[[1]] else character(0)
  for (k in seq_along(options)) {
    request <- if (k <= length(requests)) requests[k] else ""
    if (identical(options[k], "raw")) {
      args$raw <- TRUE
    } else if (identical(options[k], "nofallback")) {
      args$dataflow <- request
      args$fallback_dataflows <- FALSE
    } else if (identical(options[k], "circa")) {
      args$circa <- TRUE
      if (nzchar(request)) args$year <- request
    } else if (identical(options[k], "latest")) {
      args$latest <- TRUE
    } else if (identical(options[k], "subnational")) {
      args$subnational <- TRUE
    } else if (identical(options[k], "mrv")) {
      args$mrv <- as.integer(request)
    } else {
      args[[options[k]]] <- request
    }
  }
  tokens <- strsplit(strsplit(cs$expect, " ", fixed = TRUE)[[1]], "=", fixed = TRUE)
  expect <- stats::setNames(vapply(tokens, `[`, "", 2), vapply(tokens, `[`, "", 1))
  special <- expect[names(expect) %in% c("status", "error", "warn", "cols", "years")]
  expect <- expect[!names(expect) %in% c("status", "error", "warn", "cols", "years")]

  warns <- character(0)
  df <- tryCatch(
    withCallingHandlers(
      suppressMessages(do.call(unicefData, args)),
      warning = function(w) { warns <<- c(warns, conditionMessage(w)); invokeRestart("muffleWarning") }
    ),
    unicef_not_found = function(e) structure(list(), class = "unicef_not_found_seen"),
    unicef_invalid_request = function(e) structure(list(msg = conditionMessage(e)), class = "unicef_invalid_seen")
  )
  if (inherits(df, "unicef_not_found_seen")) {
    return(if (identical(unname(special["error"]), "not_found")) character(0) else "raised unicef_not_found")
  }
  if (inherits(df, "unicef_invalid_seen")) {
    return(if (identical(unname(special["error"]), "invalid")) character(0) else
      paste("raised unicef_invalid_request:", df$msg))
  }
  if ("error" %in% names(special)) return("expected an error, got a result")

  problems <- character(0)
  if ("warn" %in% names(special)) {
    phrase <- tolower(gsub("_", " ", special[["warn"]], fixed = TRUE))
    if (!grepl(phrase, tolower(paste(warns, collapse = " ")), fixed = TRUE))
      problems <- c(problems, sprintf("no warning containing '%s'", special[["warn"]]))
  }
  if ("status" %in% names(special)) {
    st <- attr(df, "query_status")
    if (!identical(st, special[["status"]]))
      problems <- c(problems, sprintf("status %s, expected %s",
                                      if (is.null(st)) "NULL" else st, special[["status"]]))
  }
  if ("cols" %in% names(special)) {
    want <- strsplit(special[["cols"]], "+", fixed = TRUE)[[1]]
    missing <- want[!tolower(want) %in% tolower(names(df))]
    if (length(missing) > 0)
      problems <- c(problems, paste("missing columns", paste(missing, collapse = "+")))
  }

  if (identical(unname(expect["rows"]), "0")) {
    if (nrow(df) != 0) problems <- c(problems, sprintf("expected 0 rows, got %d", nrow(df)))
    return(problems)
  }
  if (nrow(df) == 0) return(c(problems, "no rows"))

  if ("years" %in% names(special)) {
    want <- sort(as.integer(strsplit(special[["years"]], "+", fixed = TRUE)[[1]]))
    got <- sort(unique(as.integer(floor(stats::na.omit(as.numeric(df$period))))))
    if (!identical(got, want))
      problems <- c(problems, sprintf("years %s, expected %s",
                                      paste(got, collapse = "+"), special[["years"]]))
  }

  for (dim in names(expect)) {
    want <- sort(toupper(strsplit(expect[[dim]], "+", fixed = TRUE)[[1]]))
    col <- .selection_column(df, dim)
    if (is.null(col)) {
      # A constant column may be dropped from the output; a selected or
      # multi-valued one may not.
      if (!(length(want) == 1 && !dim %in% options))
        problems <- c(problems, sprintf("no %s column; expected %s", dim, paste(want, collapse = "+")))
      next
    }
    got <- sort(unique(toupper(stats::na.omit(as.character(df[[col]])))))
    if (!identical(got, want))
      problems <- c(problems, sprintf("%s is %s, expected %s", dim,
                                      paste(got, collapse = "+"), paste(want, collapse = "+")))
  }
  problems
}

test_that("selection cases shared with Python and Stata", {
  skip_on_cran()
  skip_if_offline()
  cases_file <- .selection_cases_file()
  need_repo_file(cases_file, "the shared selection cases")

  cases <- utils::read.delim(cases_file, sep = "|", colClasses = "character",
                             na.strings = character(0), quote = "")
  out <- Sys.getenv("UNICEFDATA_PARITY_OUT", "")
  for (i in seq_len(nrow(cases))) {
    cs <- cases[i, ]
    problems <- .selection_case_problems(cs)
    if (nzchar(out)) {
      cat(sprintf("%s|%s|%s\n", cs$case, if (length(problems) == 0) "PASS" else "FAIL",
                  paste(problems, collapse = "; ")), file = out, append = TRUE)
    }
    expect_true(length(problems) == 0,
                info = sprintf("%s: %s", cs$case, paste(problems, collapse = "; ")))
  }
})
