# _setup.R - shared setup for the R examples
#
# Every example starts with source("_setup.R"), run from r/examples/. It
#   1. loads unicefData from THIS repository (pkgload::load_all on r/), never
#      a copy installed elsewhere, and
#   2. defines save_csv(df, name), which writes the data behind a step to
#      validation/data/r/<name>.csv, where scripts/compare_examples.py compares
#      it with the Python and Stata examples.
#
# Needs pkgload and the packages in r/DESCRIPTION Imports.

# The repository root: the first folder, going up from the working directory,
# that holds r/DESCRIPTION.
.find_repo_root <- function(start = getwd()) {
  dir <- normalizePath(start, winslash = "/", mustWork = TRUE)
  repeat {
    if (file.exists(file.path(dir, "r", "DESCRIPTION"))) return(dir)
    parent <- dirname(dir)
    if (identical(parent, dir)) {
      stop("_setup.R: run the examples from inside the unicefData repository ",
           "(for example from r/examples/).", call. = FALSE)
    }
    dir <- parent
  }
}

.repo_root <- .find_repo_root()

if (!requireNamespace("pkgload", quietly = TRUE)) {
  stop("_setup.R: the examples need pkgload (install.packages('pkgload')).",
       call. = FALSE)
}

# Load the package source. Only the "built under R version x.y.z" warnings of
# already-installed dependencies are muffled; any other warning shows.
withCallingHandlers(
  suppressMessages(
    pkgload::load_all(file.path(.repo_root, "r"), quiet = TRUE, export_all = FALSE)
  ),
  warning = function(w) {
    if (grepl("was built under R version", conditionMessage(w), fixed = TRUE)) {
      invokeRestart("muffleWarning")
    }
  }
)

# Write the data behind one step to validation/data/r/<name>.csv.
save_csv <- function(df, name) {
  dir <- file.path(.repo_root, "validation", "data", "r")
  dir.create(dir, recursive = TRUE, showWarnings = FALSE)
  path <- file.path(dir, paste0(name, ".csv"))
  utils::write.csv(as.data.frame(df), path, row.names = FALSE, na = "")
  cat(sprintf("Saved validation/data/r/%s.csv (%d rows)\n", name, nrow(df)))
  invisible(path)
}
