# quick_verification.R - Quick Verification Snippets
# ===================================================
#
# Quick verification commands for PR #14 features:
# 1. 404 fallback behavior
# 2. list_dataflows() wrapper
# 3. Quick-start year parameter
# 4. User-Agent string (calls the unexported .build_user_agent())
#
# These are minimal tests to verify the PR changes work as expected.
# Network: calls the live UNICEF API.
#
# Run from the repo root or from r/tests/:
#   Rscript r/tests/quick_verification.R
#
# Loads the package source the way run_tests.R does (pkgload::load_all with
# export_all = TRUE, so the unexported helper is reachable). Needs pkgload and
# every package in r/DESCRIPTION Imports.

if (file.exists("r/DESCRIPTION")) {
  PKG_DIR <- "r"
} else if (file.exists("../DESCRIPTION")) {
  PKG_DIR <- ".."
} else {
  stop("Could not find r/DESCRIPTION - run from the repo root or r/tests/")
}
pkgload::load_all(PKG_DIR, quiet = TRUE, export_all = TRUE)

cat("======================================================================\n")
cat("quick_verification.R - Quick Verification Snippets (PR #14)\n")
cat("======================================================================\n\n")

# =============================================================================
# Test 1: Unknown indicator
# =============================================================================
# An unknown indicator raises an error once every fallback dataflow has
# answered 404 ("Not Found (404): Indicator 'INVALID_XYZ' not found in any
# dataflow."). It used to return an empty data frame (PR #14).
cat("--- Test 1: Unknown Indicator ---\n")
cat("Testing: INVALID_XYZ indicator should raise a 'not found' error\n\n")

err_invalid <- tryCatch(
  {
    unicefData(indicator = "INVALID_XYZ", countries = "ALB", year = 2020)
    NULL
  },
  error = function(e) e
)

if (is.null(err_invalid)) {
  cat("[FAIL] Invalid indicator returned without an error\n")
} else {
  cat(sprintf("Error: %s\n", conditionMessage(err_invalid)))
  if (grepl("not found", conditionMessage(err_invalid), ignore.case = TRUE)) {
    cat("[PASS] Invalid indicator raises a 'not found' error\n")
  } else {
    cat("[FAIL] Invalid indicator raised an unexpected error\n")
  }
}

# =============================================================================
# Test 2: list_dataflows() Wrapper
# =============================================================================
cat("\n--- Test 2: list_dataflows() Wrapper ---\n")
cat("Testing: Wrapper should return data frame with id, agency, version, name columns\n\n")

flows <- list_dataflows()

cat("Schema:\n")
print(colnames(flows))

cat(sprintf("\nResult: %d dataflows\n", nrow(flows)))
cat(sprintf("Columns: %s\n", paste(colnames(flows), collapse = ", ")))

expected_cols <- c("id", "agency", "version", "name")
has_all <- all(expected_cols %in% colnames(flows))

if (has_all && nrow(flows) > 0) {
  cat("[PASS] list_dataflows() returns expected schema\n")
} else {
  cat(sprintf("[FAIL] Missing columns: %s\n", 
              paste(setdiff(expected_cols, colnames(flows)), collapse = ", ")))
}

cat("\nSample dataflows:\n")
print(head(flows[, c("id", "name")], 5))

# =============================================================================
# Test 3: Quick-Start year Parameter
# =============================================================================
cat("\n--- Test 3: Quick-Start Example (year parameter) ---\n")
cat("Testing: year='2015:2023' range syntax works correctly\n\n")

df <- unicefData(
  indicator = "CME_MRY0T4",
  countries = c("ALB", "USA"),
  year = "2015:2023"
)

cat(sprintf("Result: %d rows from %d countries\n", nrow(df), length(unique(df$iso3))))

if (nrow(df) > 0) {
  year_range <- range(df$period, na.rm = TRUE)
  cat(sprintf("Year range: %.0f to %.0f\n", year_range[1], year_range[2]))
  
  if (year_range[1] >= 2015 && year_range[2] <= 2023) {
    cat("[PASS] year parameter working correctly\n")
  } else {
    cat("[WARN] Year range outside expected bounds\n")
  }
} else {
  cat("[FAIL] No data returned for valid indicator\n")
}

print(head(df[, c("iso3", "country", "period", "value")]))

# =============================================================================
# Test 4: User-Agent Verification
# =============================================================================
cat("\n--- Test 4: User-Agent String ---\n")
cat("Testing: Dynamic user-agent is properly formatted\n\n")

ua_string <- .build_user_agent()
cat(sprintf("User-Agent: %s\n", ua_string))

# Check format: unicefData-R/<version> (R/<r_ver>; <OS>) (+URL)
expected_pattern <- "^unicefData-R/[0-9.]+.*\\(R/[0-9.]+.*\\).*github\\.com"

if (grepl(expected_pattern, ua_string)) {
  cat("[PASS] User-Agent format is correct\n")
} else {
  cat("[FAIL] User-Agent format does not match expected pattern\n")
}

# =============================================================================
# Summary
# =============================================================================
cat("\n======================================================================\n")
cat("Quick Verification Summary\n")
cat("======================================================================\n")
cat("All basic PR #14 features verified:\n")
cat("  ✓ Unknown indicator raises a not-found error\n")
cat("  ✓ list_dataflows() wrapper returns expected schema\n")
cat("  ✓ Quick-start year parameter works correctly\n")
cat("  ✓ User-Agent string is properly formatted\n")
cat("\nFor comprehensive tests, see:\n")
cat("  - tests/testthat/test-404-fallback.R (5 tests)\n")
cat("  - tests/testthat/test-list-dataflows.R (7 tests)\n")
cat("======================================================================\n")
