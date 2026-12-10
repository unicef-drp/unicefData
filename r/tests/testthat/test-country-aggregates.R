# =============================================================================
# Country aggregates: the shipped store, the offline query surface, and the
# add_metadata enrichment it drives. Everything here is offline.
# =============================================================================

top_level_reporting <- c(
  "East Asia and Pacific", "Europe and Central Asia", "Latin America and Caribbean",
  "Middle East and North Africa", "North America", "South Asia", "Sub-Saharan Africa"
)

store_path <- function() {
  p <- .find_country_aggregates()
  if (is.null(p)) skip("country-aggregates store not found")
  p
}

test_that("AGG-01: the store ships and parses", {
  p <- store_path()
  doc <- .load_country_aggregates(p, refresh = TRUE)
  expect_equal(doc[["_metadata"]]$content_type, "country_aggregates")
  expect_true(doc[["_metadata"]]$total_aggregates >= 100)
  expect_true(doc[["_metadata"]]$total_countries >= 200)
  expect_true(doc[["_metadata"]]$total_memberships >= 3000)
  expect_true(all(nchar(names(doc$countries)) == 3))
})

test_that("AGG-02: roots are dropped and parents inferred", {
  store_path()
  aggs <- unicefListAggregates()
  expect_false("UNICEF_REPORTING_REGIONS" %in% aggs$code)
  expect_false("UNICEF_PROGRAMME_REGIONS" %in% aggs$code)
  expect_equal(aggs$parent[aggs$code == "UNICEF_ESA"], "UNICEF_SSA")
  expect_equal(aggs$parent[aggs$code == "UNICEF_WE"], "UNICEF_ECA")
  expect_equal(aggs$parent[aggs$code == "UNICEF_SSA"], "")
  expect_equal(aggs$label[aggs$code == "UNICEF_LAC"], "Latin America and Caribbean")
  expect_equal(aggs$label[aggs$code == "WB_UMI"], "Upper middle income")
  expect_setequal(names(aggs), c("code", "agency", "type", "type_name", "name",
                                 "label", "parent", "n_members"))
})

test_that("AGG-03: unicefAggregateMembers() returns sorted ISO3 and errors clearly", {
  store_path()
  m <- unicefAggregateMembers("UNICEF_LAC")
  expect_true(all(c("BRA", "ATG") %in% m))
  expect_true(length(m) >= 30)
  expect_equal(m, sort(m))
  expect_equal(unicefAggregateMembers("unicef_lac"), m)   # case-insensitive
  expect_error(unicefAggregateMembers("UNICEF_NOWHERE"), "unknown aggregate code")
  expect_identical(aggregate_members, unicefAggregateMembers)  # Python-named alias
})

test_that("AGG-04: unicefCountryAggregates() filters combine with AND", {
  store_path()
  df <- unicefCountryAggregates("BRA")
  expect_setequal(names(df), c("iso3", "country", "agency", "type", "type_name",
                               "code", "name", "label", "parent"))
  expect_true(all(c("UNICEF_LAC", "UNICEF_LACRO", "WB_LAC", "WB_UMI") %in% df$code))
  expect_true(all(df$iso3 == "BRA" & df$country == "Brazil"))

  u <- unicefCountryAggregates("bra", agency = "UNICEF")
  expect_true(all(u$agency == "UNICEF") && nrow(u) >= 2)

  inc <- unicefCountryAggregates(c("BRA", "KEN"), type = "WB_INCOME")
  expect_setequal(inc$iso3, c("BRA", "KEN"))
  expect_true(all(inc$type == "WB_INCOME"))

  ssa <- unicefCountryAggregates(code = "UNICEF_SSA")
  expect_setequal(ssa$iso3, unicefAggregateMembers("UNICEF_SSA"))

  # agency/type/code are sets too: a vector filters with %in%, no if() warning
  two <- expect_silent(unicefCountryAggregates("KEN", code = c("unicef_ssa", "UNICEF_ESA")))
  expect_setequal(two$code, c("UNICEF_SSA", "UNICEF_ESA"))
  both <- unicefCountryAggregates("BRA", agency = c("unicef", "WORLD_BANK"))
  expect_setequal(unique(both$agency), c("UNICEF", "WORLD_BANK"))

  expect_equal(nrow(unicefCountryAggregates("XXX")), 0)
  expect_identical(country_aggregates, unicefCountryAggregates)
  expect_identical(list_aggregates, unicefListAggregates)
})

test_that("AGG-05: region maps are single-valued and fix the Caribbean", {
  store_path()
  region <- .reporting_region_map()
  expect_setequal(unique(unname(region)), top_level_reporting)
  caribbean <- c("AIA", "ATG", "BHS", "BRB", "DMA", "GRD", "KNA", "LCA", "MSR", "TCA", "VCT", "VGB")
  expect_true(all(region[caribbean] == "Latin America and Caribbean"))
  expect_equal(unname(region["DEU"]), "Europe and Central Asia")   # WE nested under ECA
  expect_equal(unname(region["ETH"]), "Sub-Saharan Africa")        # ESA nested under SSA

  programme <- .programme_region_map()
  expect_match(unname(programme["BRA"]), "^Latin America")
  expect_equal(unname(programme["IND"]), unname(programme["BGD"]))  # both ROSA
  expect_false(programme["KEN"] == programme["NGA"])                # ESARO vs WCARO

  income <- .income_group_map()
  expect_equal(unname(income["BRA"]), "Upper middle income")
  expect_setequal(unique(unname(income)), c("High income", "Upper middle income",
                                            "Lower middle income", "Low income"))

  continent <- .continent_map()
  expect_equal(unname(continent[c("BRA", "MEX", "JAM", "DEU", "KEN", "AUS")]),
               c("South America", "North America", "North America", "Europe", "Africa", "Oceania"))

  expect_true(isTRUE(.sids_map()[["ATG"]]))
  expect_false("BRA" %in% names(.sids_map()))
  expect_true(isTRUE(.ldc_map()[["ETH"]]))
  expect_true(isTRUE(.lldc_map()[["BOL"]]))
})

test_that("AGG-06: data-driven maps are a superset of the embedded tables", {
  store_path()
  region <- .reporting_region_map()
  embedded <- get_country_regions()
  expect_length(setdiff(names(embedded), names(region)), 0)
  common <- intersect(names(embedded), names(region))
  disagree <- common[embedded[common] != region[common]]
  # The SDMX hierarchy places Djibouti and Sudan under ESA; nothing else may move.
  expect_true(all(disagree %in% c("DJI", "SDN")))
  expect_true(length(setdiff(names(region), names(embedded))) >= 10)

  continent <- .continent_map()
  embedded_c <- get_continents()
  common_c <- intersect(names(embedded_c), names(continent))
  expect_length(setdiff(names(embedded_c), names(continent)), 0)
  expect_true(all(embedded_c[common_c] == continent[common_c]))
})

test_that("AGG-07: add_country_metadata() is data-driven, leaves aggregates NA, keeps fallback", {
  store_path()
  df <- data.frame(iso3 = c("BRA", "ATG", "UNICEF_SSA", "DJI", "TWN"),
                   value = 1:5, stringsAsFactors = FALSE)
  out <- add_country_metadata(df, c("region", "programme_region", "income_group",
                                    "continent", "sids"))
  rownames(out) <- out$iso3
  expect_equal(out["ATG", "region"], "Latin America and Caribbean")
  expect_match(out["BRA", "programme_region"], "^Latin America")
  expect_equal(out["BRA", "income_group"], "Upper middle income")
  expect_equal(out["BRA", "continent"], "South America")
  expect_true(out["ATG", "sids"])
  expect_false(out["BRA", "sids"])
  for (col in c("region", "programme_region", "income_group", "continent", "sids")) {
    expect_true(is.na(out["UNICEF_SSA", col]), info = col)
  }
  # embedded fallback fills what the store lacks (Taiwan has no World Bank
  # row): the value must be exactly what the embedded table says, NA when the
  # embedded table does not carry it either
  embedded_twn <- unname(get_income_groups()["TWN"])
  expect_equal(out["TWN", "income_group"],
               if (is.na(embedded_twn)) NA_character_ else embedded_twn)
  expect_true(is.na(out["TWN", "continent"]) == !("TWN" %in% names(get_continents())))
  # every classification key travels with its _code companion
  expect_equal(out["ATG", "region_code"], "UNICEF_LAC")
  expect_equal(out["DJI", "region_code"], "UNICEF_SSA")
  expect_equal(out["BRA", "programme_region_code"], "UNICEF_LACRO")
  expect_equal(out["BRA", "income_group_code"], "WB_UMI")
  expect_true(is.na(out["UNICEF_SSA", "region_code"]))
  expect_true(is.na(out["TWN", "income_group_code"]))  # no code behind a fallback label
  expect_equal(names(out)[3:10], c("region", "region_code",
                                   "programme_region", "programme_region_code",
                                   "income_group", "income_group_code",
                                   "continent", "sids"))
})

test_that("AGG-07b: code maps mirror the label maps", {
  store_path()
  labels <- .reporting_region_map()
  codes <- .reporting_region_code_map()
  expect_setequal(names(labels), names(codes))
  expect_equal(unname(codes["BRA"]), "UNICEF_LAC")
  expect_equal(unname(codes["DEU"]), "UNICEF_ECA")   # WE collapsed to its top level
  expect_setequal(unique(unname(codes)), c("UNICEF_EAP", "UNICEF_ECA", "UNICEF_LAC",
                                           "UNICEF_MENA", "UNICEF_NA", "UNICEF_SA",
                                           "UNICEF_SSA"))
  expect_equal(unname(.income_group_code_map()["BRA"]), "WB_UMI")
  expect_equal(unname(.programme_region_code_map()["IND"]), "UNICEF_ROSA")
  expect_equal(unname(.who_region_code_map()["BRA"]), "WHO_AMRO")
  expect_equal(unname(.wb_region_code_map()["BRA"]), "WB_LAC")
  # one code per label within a type
  pairs <- unique(data.frame(code = unname(codes[names(labels)]), label = unname(labels)))
  expect_equal(nrow(pairs), length(unique(pairs$code)))
})

test_that("AGG-08: geo_type codes include the families CL_WORLD_REGIONS misses", {
  store_path()
  codes <- .aggregate_codes()
  expect_true(all(c("AU_CENTRAL_AFRICA", "SDGRC_ECA_ALL", "UNICEF_ROSA",
                    "UNICEF_SSA", "WB_LMI", "UNSDG_AFRICA", "WORLD_UNICEF") %in% codes))
  expect_true(all(c("UNICEF_SSA", "AU_CENTRAL_AFRICA") %in% .load_region_codes_yaml()))
})

test_that("AGG-09: clear_unicef_cache() covers the store", {
  store_path()
  .load_country_aggregates()
  # reload = TRUE so the region-code cache other test files rely on is rebuilt
  # in this session; the store itself reloads lazily, hence the NULL check.
  cleared <- clear_unicef_cache(reload = TRUE, verbose = FALSE)
  expect_true("country_aggregates" %in% cleared)
  # reloading the region codes re-reads the store through .aggregate_codes(),
  # so after reload = TRUE the cache is populated again (and consistent)
  expect_true(length(.get_region_codes()) > 0)
  expect_true("UNICEF_SSA" %in% .get_region_codes())
  cleared2 <- clear_unicef_cache(reload = FALSE, verbose = FALSE)
  expect_null(.AGGREGATES_ENV$doc)
  # reload = FALSE must still reload lazily on next use (its documented
  # contract): before this was fixed, the getters returned the cleared NULL
  # for the rest of the session and later test files (the indicator card,
  # pass3d) saw an empty indicator store.
  expect_false(is.null(.get_indicators_metadata()))
  expect_true("UNICEF_SSA" %in% .get_region_codes())
})

test_that("AGG-10: explicit path, env override and malformed stores", {
  tmp <- withr::local_tempdir()
  good <- file.path(tmp, "good.yaml")
  writeLines(c(
    "_metadata:",
    "  content_type: country_aggregates",
    "aggregates:",
    "  TEST_REG:",
    "    agency: TEST",
    "    type: TEST_TYPE",
    "    type_name: Test",
    "    name: Test region",
    "    label: Test region",
    "    parent: ''",
    "    n_members: 2",
    "    members: AAA BBB",
    "countries:",
    "  AAA:",
    "    name: Alpha",
    "    memberships: TEST_REG",
    "  BBB:",
    "    name: Beta",
    "    memberships: TEST_REG"
  ), good)
  withr::local_envvar(c(UNICEFDATA_COUNTRY_AGGREGATES = good))
  .clear_country_aggregates_cache()
  withr::defer(.clear_country_aggregates_cache())
  expect_equal(unicefAggregateMembers("TEST_REG"), c("AAA", "BBB"))
  expect_equal(unicefCountryAggregates("AAA")$label, "Test region")
  expect_equal(unname(.membership_map("TEST_TYPE")), c("Test region", "Test region"))

  bad <- file.path(tmp, "bad.yaml")
  writeLines(c("regions:", "  X: Y"), bad)
  expect_error(.load_country_aggregates(bad), "not a country-aggregates store")
  expect_error(.load_country_aggregates(file.path(tmp, "missing.yaml")), "not found")
})

test_that("AGG-11: sync_country_aggregates() validates before replacing", {
  p <- store_path()
  out <- withr::local_tempdir()
  withr::defer(.clear_country_aggregates_cache())
  # point the resolver at the destination, so the written copy is the active one
  withr::local_envvar(c(UNICEFDATA_COUNTRY_AGGREGATES =
                          file.path(out, "_unicefdata_country_aggregates.yaml")))

  # local directory source
  res <- sync_country_aggregates(from = dirname(p), output_dir = out, verbose = FALSE)
  expect_true(file.exists(file.path(out, "_unicefdata_country_aggregates.yaml")))
  expect_true(res$total_aggregates >= 100)
  expect_true(is.na(res$previous_aggregates))

  # local file source, second run reports the previous count
  res2 <- sync_country_aggregates(from = p, output_dir = out, verbose = FALSE)
  expect_equal(res2$previous_aggregates, res$total_aggregates)

  # a malformed source never overwrites a good store
  bad_dir <- withr::local_tempdir()
  writeLines(c("<html>404</html>"), file.path(bad_dir, "_unicefdata_country_aggregates.yaml"))
  before <- tools::md5sum(file.path(out, "_unicefdata_country_aggregates.yaml"))
  expect_error(sync_country_aggregates(from = bad_dir, output_dir = out, verbose = FALSE),
               "not a country-aggregates store")
  expect_equal(tools::md5sum(file.path(out, "_unicefdata_country_aggregates.yaml")), before)

  expect_error(sync_country_aggregates(from = file.path(out, "nope"), output_dir = out,
                                       verbose = FALSE),
               "neither an existing file or directory")

  # an invalid current copy (scalar root) is repaired by a valid store
  writeLines("<html>500</html>", file.path(out, "_unicefdata_country_aggregates.yaml"))
  res3 <- sync_country_aggregates(from = p, output_dir = out, verbose = FALSE)
  expect_true(is.na(res3$previous_aggregates))
  expect_true(res3$active)
  expect_equal(unname(tools::md5sum(file.path(out, "_unicefdata_country_aggregates.yaml"))),
               unname(tools::md5sum(p)))

  # a store truncated mid-file keeps both maps; it is still refused and the
  # installed copy is left as it was (cut 1: right after "  ABW:"; cut 2: after
  # ABW's memberships line, so every record is complete but too few)
  lines <- readLines(p, encoding = "UTF-8")
  i_ctry <- match("countries:", lines)
  i_abw <- i_ctry + match("  ABW:", lines[-seq_len(i_ctry)])
  i_mem <- i_abw + match(TRUE, startsWith(lines[-seq_len(i_abw)], "    memberships: "))
  before <- tools::md5sum(file.path(out, "_unicefdata_country_aggregates.yaml"))
  for (cut in c(i_abw, i_mem)) {
    tdir <- withr::local_tempdir()
    writeLines(lines[seq_len(cut)], file.path(tdir, "_unicefdata_country_aggregates.yaml"))
    expect_error(sync_country_aggregates(from = tdir, output_dir = out, verbose = FALSE),
                 "store is incomplete")
    expect_equal(tools::md5sum(file.path(out, "_unicefdata_country_aggregates.yaml")), before)
  }

  # an output_dir that cannot be created fails before anything is reported
  not_a_dir <- file.path(out, "a-file")
  writeLines("x", not_a_dir)
  expect_error(suppressWarnings(
    sync_country_aggregates(from = p, output_dir = not_a_dir, verbose = FALSE)),
    "could not create the output directory")
})

test_that("AGG-12: the resolver reads the copy a default sync writes", {
  cands <- .country_aggregates_candidates()
  cache <- file.path(.user_metadata_cache_dir(), "_unicefdata_country_aggregates.yaml")
  expect_true(cache %in% cands)
  bundled <- system.file("metadata", "current", "_unicefdata_country_aggregates.yaml",
                         package = "unicefData", mustWork = FALSE)
  if (nzchar(bundled)) expect_lt(match(cache, cands), match(bundled, cands))

  # a copy that does not take effect is reported, not claimed as installed
  p <- store_path()
  out <- withr::local_tempdir()
  withr::defer(.clear_country_aggregates_cache())
  withr::local_envvar(c(UNICEFDATA_COUNTRY_AGGREGATES = p))
  expect_warning(res <- sync_country_aggregates(from = p, output_dir = out, verbose = FALSE),
                 "takes precedence")
  expect_false(res$active)
})

test_that("AGG-13: a stale user cache does not hide a newer bundled store", {
  p <- store_path()
  bundled <- system.file("metadata", "current", "_unicefdata_country_aggregates.yaml",
                         package = "unicefData", mustWork = FALSE)
  skip_if(!nzchar(bundled) || !file.exists(bundled), "no bundled store to compare with")
  withr::defer(.clear_country_aggregates_cache())
  withr::local_envvar(c(UNICEFDATA_COUNTRY_AGGREGATES = ""))
  cache_dir <- withr::local_tempdir()
  local_mocked_bindings(.user_metadata_cache_dir = function() cache_dir)
  withr::local_dir(withr::local_tempdir())   # no checkout tree under the cwd
  cache <- file.path(cache_dir, "_unicefdata_country_aggregates.yaml")

  # an earlier sync left a cache stamped 2020-01-01; the release ships newer
  lines <- readLines(p, encoding = "UTF-8")
  stamp <- grep("^  synced_at:", lines)[1]
  lines[stamp] <- "  synced_at: '2020-01-01T00:00:00+00:00'"
  writeLines(lines, cache)
  expect_identical(.find_country_aggregates(), bundled)

  # a cache newer than the bundled store still wins
  lines[stamp] <- "  synced_at: '2099-01-01T00:00:00+00:00'"
  writeLines(lines, cache)
  expect_identical(.find_country_aggregates(), cache)
})

test_that("AGG-14: syncing a store older than the bundled one says the bundled store stays in use", {
  p <- store_path()
  bundled <- system.file("metadata", "current", "_unicefdata_country_aggregates.yaml",
                         package = "unicefData", mustWork = FALSE)
  skip_if(!nzchar(bundled) || !file.exists(bundled), "no bundled store to compare with")
  withr::defer(.clear_country_aggregates_cache())
  withr::local_envvar(c(UNICEFDATA_COUNTRY_AGGREGATES = ""))
  cache_dir <- withr::local_tempdir()
  local_mocked_bindings(.user_metadata_cache_dir = function() cache_dir)
  src_dir <- withr::local_tempdir()
  lines <- readLines(p, encoding = "UTF-8")
  lines[grep("^  synced_at:", lines)[1]] <- "  synced_at: '2020-01-01T00:00:00+00:00'"
  writeLines(lines, file.path(src_dir, "_unicefdata_country_aggregates.yaml"))
  withr::local_dir(withr::local_tempdir())   # no checkout tree under the cwd

  w <- NULL
  res <- withCallingHandlers(
    sync_country_aggregates(from = src_dir, output_dir = cache_dir, verbose = FALSE),
    warning = function(cnd) { w <<- conditionMessage(cnd); invokeRestart("muffleWarning") })
  expect_false(res$active)
  expect_match(w, "bundled store .* is newer .* remains in use")
  expect_no_match(w, "unset|working directory")
})
