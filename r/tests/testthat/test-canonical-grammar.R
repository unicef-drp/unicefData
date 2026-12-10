# Canonical disaggregation grammar pin (alignment plan G1/G2) - R surface.
#
# Self-contained (no repo-root fixture) so it runs under R CMD check against
# the installed package; the cross-language fixture lives at
# tests/fixtures/canonical_dims.yaml and is pinned by the Python twin.
# Stata's surface is pinned by qa/verify_install.do V10.

test_that("unicefData() exposes the canonical disaggregation parameters", {
  params <- names(formals(unicefData))
  for (p in c("sex", "age", "wealth", "residence",
              "maternal_edu", "education_level", "disability")) {
    expect_true(p %in% params,
                info = sprintf("unicefData() lacks canonical parameter '%s'", p))
  }
})

test_that("filter_unicef_data() threads the new dimensions", {
  params <- names(formals(filter_unicef_data))
  for (p in c("education_level", "disability")) {
    expect_true(p %in% params,
                info = sprintf("filter_unicef_data() lacks '%s'", p))
  }
})

test_that("maternal_edu and education_level remain distinct parameters", {
  # The G1 invariant: MATERNAL_EDU_LVL and EDUCATION_LEVEL are different SDMX
  # dimensions - both must exist side by side, never merged.
  params <- names(formals(unicefData))
  expect_true(all(c("maternal_edu", "education_level") %in% params))
})
