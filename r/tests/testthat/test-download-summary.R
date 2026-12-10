# The summary printed after a download - the same as Stata's and Python's.
# A header (indicator, dataflow, name, description, observations, where to
# find the full metadata), then the indicator's RDM reference metadata and the
# links to the full record. nometadata = TRUE prints a brief header and no RDM
# block; rdm_metadata = FALSE drops the RDM block only; fullmetadata = TRUE
# prints every paragraph. Python: test_download_summary.py; Stata: QA DL-18.

frame <- data.frame(indicator = "CME_MRY0T4", value = c(1, 2), stringsAsFactors = FALSE)
sl <- function(...) unicefData:::.download_summary_lines(frame, "CME_MRY0T4", "CME", ...)

test_that("the default prints the header and the RDM block", {
  lines <- sl()
  expect_true(" Indicator: CME_MRY0T4  |  Dataflow: CME" %in% lines)
  expect_true(" Name:         Under-five mortality rate" %in% lines)
  expect_true(" Observations: 2" %in% lines)
  expect_true(' Tip: unicefInfo("CME_MRY0T4") for full metadata, API query, and disaggregation codes' %in% lines)
  expect_true("  RDM Reference Metadata: CME_MRY0T4" %in% lines)
  expect_true("    SDG:       yes  (target 3.2.1)" %in% lines)
  expect_true("    Why it matters" %in% lines)
  expect_true(any(grepl("^    Computation method \\(paragraph 1 of [0-9]+ - fullmetadata = TRUE for all\\)$", lines)))
  expect_true('    Tip: unicefDescribe("CME_MRY0T4") for the full RDM record' %in% lines)
  expect_true("    RDM record: https://rdmapi.unicef.org/api/indicators/CME_MRY0T4" %in% lines)
})

test_that("nometadata prints a brief header only", {
  lines <- sl(nometadata = TRUE)
  expect_true("Indicator: CME_MRY0T4 (Dataflow: CME)" %in% lines)
  expect_true("Observations: 2" %in% lines)
  expect_true('  Use unicefInfo("CME_MRY0T4") for detailed metadata' %in% lines)
  expect_false(any(grepl("RDM Reference Metadata|Name:", lines)))
})

test_that("rdm_metadata = FALSE keeps the header and drops the block", {
  lines <- sl(rdm_display = FALSE)
  expect_true(" Name:         Under-five mortality rate" %in% lines)
  expect_false(any(grepl("RDM Reference Metadata", lines)))
})

test_that("fullmetadata prints every paragraph; lines stay within 78 characters", {
  short <- sl()
  full <- sl(fullmetadata = TRUE)
  expect_true(any(grepl("paragraph 1 of", short)))
  expect_false(any(grepl("paragraph 1 of", full)))
  expect_gt(length(full), length(short))
  expect_true(all(nchar(full[!startsWith(full, " Tip:")]) <= 78))
})

test_that("an indicator without an RDM record gets the header only", {
  f <- data.frame(indicator = "NOT_A_CODE", value = 1, stringsAsFactors = FALSE)
  lines <- unicefData:::.download_summary_lines(f, "NOT_A_CODE", "CME")
  expect_true(" Indicator: NOT_A_CODE  |  Dataflow: CME" %in% lines)
  expect_false(any(grepl("RDM Reference Metadata", lines)))
})

test_that("unicefData() prints the summary unless nometadata = TRUE", {
  skip_on_cran()
  skip_if_offline()
  msgs <- function(...) {
    out <- character(0)
    withCallingHandlers(unicefData(indicator = "CME_MRY0T4", countries = "BGD", ...),
      message = function(m) { out <<- c(out, conditionMessage(m)); invokeRestart("muffleMessage") })
    unlist(strsplit(paste(out, collapse = ""), "\n"))
  }
  lines <- msgs()
  expect_true(" Indicator: CME_MRY0T4  |  Dataflow: CME" %in% lines)
  expect_true("    RDM record: https://rdmapi.unicef.org/api/indicators/CME_MRY0T4" %in% lines)
  lines <- msgs(nometadata = TRUE)
  expect_true("Indicator: CME_MRY0T4 (Dataflow: CME)" %in% lines)
  expect_false(any(grepl("RDM Reference Metadata", lines)))
})
