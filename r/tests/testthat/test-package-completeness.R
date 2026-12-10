# R2 - tarball completeness gate (internal/R_PYTHON_ALIGNMENT_PLAN.md).
#
# Asserts that the INSTALLED unicefData package ships every metadata store the
# code depends on, and that the shipped RDM registry is the enriched vintage.
# This is the R analog of the Stata ENV-03/ENV-04 + META-03 gates and the
# Python wheel-gate (PR #175): tarballs carry their data inside the artifact,
# so the failure class lives at BUILD time - an .Rbuildignore or inst/
# regression ships a tarball with missing or gutted stores and, before this
# test, nothing would notice.
#
# R CMD check runs testthat against the package installed FROM THE BUILT
# TARBALL, so the existing R-CMD-check matrix (5 platform/version combos) is
# the delivery gate - no extra CI job needed; system.file() below resolves
# the installed copy, never the source tree.
#
# Thresholds mirror the `registry` type in stata/src/py/validate_yaml_schema.py
# and python/tests/test_package_completeness.py: RDM header present, >=400
# links, >=50% coverage, header/body agreement with quoted-count coercion.

REQUIRED_CURRENT_STORES <- c(
  "_dataflow_fallback_sequences.yaml",
  "_unicefdata_codelists.yaml",
  "_unicefdata_country_aggregates.yaml",
  "_unicefdata_countries.yaml",
  "_unicefdata_dataflow_metadata.yaml",
  "_unicefdata_dataflows.yaml",
  "_unicefdata_indicator_details.yaml",
  "_unicefdata_indicators.yaml",
  "_unicefdata_indicators_metadata.yaml",
  "_unicefdata_rdm_reference_only.yaml",
  "_unicefdata_rdm_vocabulary.yaml",
  "_unicefdata_regions.yaml",
  "dataflow_index.yaml",
  "unicef_indicators_metadata.yaml"
)
MIN_DATAFLOW_SCHEMAS <- 40   # 46 shipped as of vintage 2026-12-04 (UNICEF delisted the 31 CME_SUBNAT_* and COVID flows); slack for retirements
MIN_RDM_LINKS        <- 400  # absolute anti-empty backstop (552 as of 2026-08-19)
MIN_RDM_COVERAGE     <- 0.5  # ratio tracks registry growth so the floor cannot decay

current_dir <- system.file("metadata", "current", package = "unicefData")

test_that("all required stores ship in the installed package", {
  expect_true(nzchar(current_dir),
              info = "system.file found no metadata/current in the installed package")
  missing <- REQUIRED_CURRENT_STORES[
    !file.exists(file.path(current_dir, REQUIRED_CURRENT_STORES))
  ]
  expect_length(missing, 0)
  if (length(missing) > 0) {
    fail(sprintf(
      "installed package is missing metadata stores: %s (inst/ or .Rbuildignore regression?)",
      paste(missing, collapse = ", ")
    ))
  }
  sync_history <- system.file("metadata", "_unicefdata_sync_history.yaml",
                              package = "unicefData")
  expect_true(nzchar(sync_history) && file.exists(sync_history),
              info = "missing metadata/_unicefdata_sync_history.yaml")
})

test_that("the per-dataflow schema files ride the tarball", {
  dataflows <- file.path(current_dir, "dataflows")
  expect_true(dir.exists(dataflows),
              info = "missing dataflow schema directory metadata/current/dataflows")
  n <- length(list.files(dataflows, pattern = "\\.yaml$"))
  expect_gte(n, MIN_DATAFLOW_SCHEMAS)
})

test_that("the shipped registry carries the RDM enrichment", {
  # A pre-RDM or gutted registry is exactly the artifact that stranded Stata
  # installs on "No RDM metadata" cards; the tarball must never ship one.
  skip_if_not_installed("yaml")
  registry <- file.path(current_dir, "_unicefdata_indicators.yaml")
  expect_true(file.exists(registry))
  data <- yaml::read_yaml(registry)

  meta <- data[["_metadata"]]
  if (is.null(meta)) meta <- data[["metadata"]]
  for (field in c("rdm_synced_at", "rdm_source", "rdm_matched")) {
    expect_true(!is.null(meta[[field]]),
                info = sprintf("registry _metadata lacks '%s' - pre-RDM vintage shipped", field))
  }

  indicators <- data[["indicators"]]
  expect_true(is.list(indicators) && length(indicators) > 0,
              info = "empty indicators section")

  n_rdm <- sum(vapply(
    indicators,
    function(block) is.list(block) && !is.null(block[["rdm_id"]]),
    logical(1)
  ))
  expect_gte(n_rdm, MIN_RDM_LINKS)
  expect_gte(n_rdm, MIN_RDM_COVERAGE * length(indicators))

  matched <- meta[["rdm_matched"]]
  expect_false(is.logical(matched),
               info = "rdm_matched is a logical, expected a count")
  # as.integer() rather than a type test: a YAML writer quoting the number
  # ('552') must not silently disable the header/body agreement check.
  matched_n <- suppressWarnings(as.integer(matched))
  expect_false(is.na(matched_n),
               info = sprintf("rdm_matched=%s is not an integer", format(matched)))
  expect_identical(as.integer(matched_n), as.integer(n_rdm),
                   info = "header rdm_matched and body rdm_id count disagree")
})
