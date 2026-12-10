# R runner for the spec's conformance cases (plan step A2, layer L2).
#
# scripts/conformance.py writes the calls (one per distinct request, already
# in R's spelling) and runs this file from r/; this file only makes the calls
# and writes what came back. All checking happens in scripts/conformance.py,
# so the three languages are judged by one implementation.
#
#   Rscript --no-init-file tests/conformance/run_cases.R CALLS.txt OUTDIR
#
# CALLS.txt: one call per line, "<id><TAB><R expression giving the argument
# list>". For each call the runner writes into OUTDIR:
#
#   <id>.csv   the table as returned (columns in the order returned; UTF-8,
#              LF; doubles with 15 significant digits; booleans 1 and 0;
#              missing is empty)
#   <id>.json  the outcome: ok or error (with its kind), query_status, the
#              warning texts, and every attribute of the result that can be
#              written as JSON (the envelope as far as R returns one today)
#
# and, at the end, _done.json with the counts. Not a testthat file: it calls
# the live API and is run only by scripts/conformance.py.

args <- commandArgs(trailingOnly = TRUE)
if (length(args) != 2) {
  cat("usage: Rscript tests/conformance/run_cases.R CALLS.txt OUTDIR\n")
  quit(status = 2)
}
calls_file <- args[1]
out <- args[2]
dir.create(out, recursive = TRUE, showWarnings = FALSE)

suppressMessages(pkgload::load_all(".", quiet = TRUE))

.cell_column <- function(x) {
  if (is.list(x)) {
    return(vapply(x, function(v) if (length(v) == 0 || all(is.na(v))) "" else paste(v, collapse = ";"), ""))
  }
  if (is.logical(x)) return(ifelse(is.na(x), "", ifelse(x, "1", "0")))
  if (is.double(x)) return(ifelse(is.na(x), "", sprintf("%.15g", x)))
  if (is.factor(x)) x <- as.character(x)
  x <- as.character(x)
  ifelse(is.na(x), "", x)
}

.write_table <- function(df, path) {
  df <- as.data.frame(df, stringsAsFactors = FALSE, check.names = FALSE)
  cells <- as.data.frame(lapply(df, .cell_column), stringsAsFactors = FALSE, check.names = FALSE)
  names(cells) <- names(df)
  # A binary connection, so the lines end in LF on Windows too.
  con <- file(path, open = "wb")
  on.exit(close(con))
  utils::write.csv(cells, con, row.names = FALSE, na = "")
}

.jsonable <- function(v) {
  ok <- tryCatch({ jsonlite::toJSON(v, auto_unbox = TRUE, null = "null", na = "null"); TRUE },
                 error = function(e) FALSE)
  if (ok) v else NULL
}

.run_one <- function(id, expr) {
  res <- list(call = id, language = "r", outcome = "ok")
  warns <- character(0)
  started <- Sys.time()
  a <- eval(parse(text = expr))
  df <- tryCatch(
    withCallingHandlers(
      suppressMessages(do.call(unicefData, a)),
      warning = function(w) { warns <<- c(warns, conditionMessage(w)); invokeRestart("muffleWarning") }
    ),
    unicef_not_found = function(e) {
      res$outcome <<- "error"; res$error_kind <<- "not_found"
      res$error_class <<- class(e)[1]; res$message <<- conditionMessage(e); NULL
    },
    unicef_invalid_request = function(e) {
      res$outcome <<- "error"; res$error_kind <<- "invalid_request"
      res$error_class <<- class(e)[1]; res$message <<- conditionMessage(e); NULL
    },
    error = function(e) {
      res$outcome <<- "error"; res$error_kind <<- "other"
      res$error_class <<- class(e)[1]; res$message <<- substr(conditionMessage(e), 1, 2000); NULL
    }
  )
  res$elapsed <- round(as.numeric(difftime(Sys.time(), started, units = "secs")), 2)
  res$warnings_text <- as.list(warns)
  if (!is.null(df)) {
    at <- attributes(df)
    at <- at[setdiff(names(at), c("names", "row.names", "class", "spec", "problems"))]
    env <- list()
    for (k in names(at)) env[k] <- list(.jsonable(at[[k]]))
    res$envelope <- env
    res$query_status <- if (is.null(at$query_status)) NULL else as.character(at$query_status)[1]
    res$n_rows <- nrow(df)
    res$columns <- as.list(names(df))
    .write_table(df, file.path(out, paste0(id, ".csv")))
  }
  jsonlite::write_json(res, file.path(out, paste0(id, ".json")), auto_unbox = TRUE,
                       null = "null", na = "null", pretty = TRUE, digits = NA)
  if (identical(res$outcome, "ok")) "ok" else paste0("error:", res$error_kind)
}

lines <- readLines(calls_file, encoding = "UTF-8", warn = FALSE)
lines <- lines[nzchar(lines)]
counts <- list()
for (i in seq_along(lines)) {
  tab <- regexpr("\t", lines[i], fixed = TRUE)
  id <- substr(lines[i], 1, tab - 1)
  expr <- substr(lines[i], tab + 1, nchar(lines[i]))
  verdict <- .run_one(id, expr)
  counts[[verdict]] <- (if (is.null(counts[[verdict]])) 0 else counts[[verdict]]) + 1
  cat(sprintf("[%d/%d] %s %s\n", i, length(lines), id, verdict))
  flush.console()
}
jsonlite::write_json(list(language = "r", calls = length(lines), counts = counts),
                     file.path(out, "_done.json"), auto_unbox = TRUE)
