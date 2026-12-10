# =============================================================================
# Shared fixture path utilities for testthat tests
#
# Place this file in tests/testthat/ and source it from tests that need fixtures.
# Uses testthat::test_path() which works correctly during R CMD check.
#
# The deterministic fixtures (fixtures/deterministic/*.csv) are NOT in git:
# run `python scripts/prepare_r_test_fixtures.py` from the repo root to
# unpack them from stata/qa/fixtures/fixtures.zip (the local gate and CI's
# R CMD check do). Without them the regression tests error wherever
# NOT_CRAN is "true", and skip on CRAN (see missing_fixture() below).
# =============================================================================

#' Get the path to the deterministic fixtures directory
#'
#' Tries multiple locations to handle both interactive use and R CMD check.
#'
#' @return Character string path to fixtures directory
get_fixtures_dir <- function() {
  candidates <- c(
    testthat::test_path("..", "fixtures", "deterministic"),
    "tests/fixtures/deterministic",
    "fixtures/deterministic",
    file.path("..", "fixtures", "deterministic")
  )
  for (path in candidates) {
    if (dir.exists(path)) return(path)
  }
  candidates[1]
}

#' Get the path to the API fixtures directory (api_responses)
#'
#' @return Character string path to API fixtures directory
get_api_fixtures_dir <- function() {
  candidates <- c(
    testthat::test_path("..", "fixtures", "api_responses"),
    "tests/fixtures/api_responses",
    "fixtures/api_responses",
    file.path("..", "fixtures", "api_responses")
  )
  for (path in candidates) {
    if (dir.exists(path)) return(path)
  }
  candidates[1]
}

#' Get the path to the XML fixtures directory
#'
#' @return Character string path to XML fixtures directory
get_xml_fixtures_dir <- function() {
  candidates <- c(
    testthat::test_path("..", "fixtures", "xml"),
    "tests/fixtures/xml",
    "fixtures/xml",
    file.path("..", "fixtures", "xml")
  )
  for (path in candidates) {
    if (dir.exists(path)) return(path)
  }
  candidates[1]
}

#' Get the path to the YAML fixtures directory
#'
#' @return Character string path to YAML fixtures directory
get_yaml_fixtures_dir <- function() {
  candidates <- c(
    testthat::test_path("..", "fixtures", "yaml"),
    "tests/fixtures/yaml",
    "fixtures/yaml",
    file.path("..", "fixtures", "yaml")
  )
  for (path in candidates) {
    if (dir.exists(path)) return(path)
  }
  candidates[1]
}

#' Read a deterministic fixture CSV file
#'
#' @param filename Character. Filename within fixtures/deterministic/
#' @return data.frame
read_fixture <- function(filename) {
  path <- file.path(get_fixtures_dir(), filename)
  if (!file.exists(path)) {
    missing_fixture(path)
  }
  read.csv(path, stringsAsFactors = FALSE)
}

#' A missing fixture fails the test, except on CRAN
#'
#' The deterministic fixtures are unpacked from stata/qa/fixtures/fixtures.zip
#' by scripts/prepare_r_test_fixtures.py and are not in the package tarball.
#' Until 3.0.1 a missing one SKIPPED, so a local run that had not unpacked
#' them skipped 51 regression tests without saying so (dev #223). Now it is
#' an error wherever NOT_CRAN is "true" (devtools, the local gate, CI); on
#' CRAN, where the files cannot exist, it still skips.
#'
#' @param path Character. The path that was not found
missing_fixture <- function(path) {
  msg <- paste0("Fixture not found: ", path,
                ". Run python scripts/prepare_r_test_fixtures.py first.")
  if (identical(Sys.getenv("NOT_CRAN"), "true")) {
    stop(msg, call. = FALSE)
  }
  testthat::skip(msg)
}

#' Skip test if fixture directory is missing
#'
#' @param fixtures_dir Character. Path to fixtures directory to check
skip_if_no_fixtures <- function(fixtures_dir = get_fixtures_dir()) {
  if (!dir.exists(fixtures_dir)) {
    missing_fixture(fixtures_dir)
  }
}

#' Require a file that lives in the source repository, outside the package
#'
#' Some checks read shared fixtures from the repository (the selection cases,
#' the dims parity fixture). In a source checkout - devtools, the local gate -
#' a missing one is an error. R CMD check and CRAN run from the package
#' tarball, which cannot include them, so there the test skips, and says that
#' the local gate runs it (dev #223).
#'
#' @param path Character. The repo-level file
#' @param what Character. What the test checks, for the message
need_repo_file <- function(path, what) {
  if (file.exists(path)) return(invisible(TRUE))
  repo_root <- testthat::test_path("..", "..", "..")
  in_source_repo <- dir.exists(file.path(repo_root, "stata")) &&
    dir.exists(file.path(repo_root, "python"))
  if (in_source_repo) {
    stop(sprintf("%s: %s is missing from the source tree", what, path), call. = FALSE)
  }
  testthat::skip(sprintf(paste0(
    "%s needs %s from the source repository; R CMD check runs from the package ",
    "tarball, which does not include it. The local gate (scripts/gate.py) runs ",
    "it from the source tree."), what, basename(path)))
}
