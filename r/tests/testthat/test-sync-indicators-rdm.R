# sync_indicators() rebuilds _unicefdata_indicators.yaml from the comprehensive
# indicator metadata and carries the RDM enrichment of the existing file over
# (#287, alignment plan R3). Before, it wrote the 25 curated indicators of
# config/common_indicators.yaml and dropped every rdm_* key.

write_metadata <- function(dir, codes) {
  indicators <- stats::setNames(lapply(codes, function(code) {
    list(code = code, name = paste("Name of", code), description = "",
         dataflows = list("CME", "GLOBAL_DATAFLOW"), tier = 1L)
  }), codes)
  yaml::write_yaml(list(metadata = list(version = "test"), indicators = indicators),
                   file.path(dir, "_unicefdata_indicators_metadata.yaml"))
}

write_old_catalog <- function(dir) {
  old <- list(
    `_metadata` = list(platform = "python", content_type = "indicators",
                       rdm_synced_at = "2026-08-19T00:38:45.025641+00:00",
                       rdm_matched = 2L, rdm_source = "https://rdmapi.unicef.org"),
    indicators = list(
      A_ONE = list(code = "A_ONE", name = "old name", dataflow = "GLOBAL_DATAFLOW",
                   sdg_target = "3.2.1", unit = NULL, description = "old",
                   dimensions = NULL, source = "comprehensive_metadata",
                   rdm_id = 101L, rdm_published = TRUE, sector = "Health",
                   is_sdg = TRUE, name_fr = "Un", tags = "a; b",
                   aggregation_method = "weighted", unrelated_key = "dropped"),
      B_TWO = list(code = "B_TWO", name = "old", dataflow = "GLOBAL_DATAFLOW",
                   source = "comprehensive_metadata", rdm_id = 102L,
                   is_covid = FALSE),
      GONE = list(code = "GONE", name = "retired", rdm_id = 999L)
    )
  )
  yaml::write_yaml(old, file.path(dir, "_unicefdata_indicators.yaml"))
}

test_that("the catalog is rebuilt from the full metadata, keeping RDM keys", {
  dir <- withr::local_tempdir()
  write_metadata(dir, c("A_ONE", "B_TWO", "C_NEW"))
  write_old_catalog(dir)

  res <- suppressMessages(sync_indicators(verbose = FALSE, output_dir = dir))
  out <- yaml::read_yaml(file.path(dir, "_unicefdata_indicators.yaml"))
  ind <- out$indicators

  # every metadata code, in order; an old-only code is not added back
  expect_equal(names(ind), c("A_ONE", "B_TWO", "C_NEW"))
  expect_equal(length(res$indicators), 3L)
  expect_equal(out[["_metadata"]]$total_indicators, 3L)

  # base fields come from the metadata, as Python writes them
  a <- ind$A_ONE
  expect_equal(names(a)[1:8], c("code", "name", "dataflow", "sdg_target", "unit",
                                "description", "dimensions", "source"))
  expect_equal(a$name, "Name of A_ONE")
  expect_equal(a$source, "comprehensive_metadata")

  # RDM keys carried over with their values and types
  expect_identical(a$rdm_id, 101L)
  expect_identical(a$rdm_published, TRUE)
  expect_identical(a$is_sdg, TRUE)
  expect_identical(a$sector, "Health")
  expect_identical(a$name_fr, "Un")
  expect_identical(a$tags, "a; b")
  expect_identical(a$aggregation_method, "weighted")
  # sdg_target is null in the rebuilt entry, so the old value fills it
  expect_identical(a$sdg_target, "3.2.1")
  # keys that are not RDM-owned are not carried over
  expect_null(a$unrelated_key)

  expect_identical(ind$B_TWO$rdm_id, 102L)
  expect_identical(ind$B_TWO$is_covid, FALSE)
  # a code new to the catalog gets no RDM keys
  expect_false(any(grepl("^rdm_", names(ind$C_NEW))))

  # the rdm_* keys of the old header are kept
  h <- out[["_metadata"]]
  expect_identical(h$rdm_synced_at, "2026-08-19T00:38:45.025641+00:00")
  expect_identical(h$rdm_matched, 2L)
  expect_identical(h$platform, "R")
})

test_that("logicals are written as true/false and the timestamp stays quoted", {
  dir <- withr::local_tempdir()
  write_metadata(dir, c("A_ONE"))
  write_old_catalog(dir)
  suppressMessages(sync_indicators(verbose = FALSE, output_dir = dir))
  lines <- readLines(file.path(dir, "_unicefdata_indicators.yaml"), encoding = "UTF-8")
  expect_true(any(grepl("^    rdm_published: true$", lines)))
  expect_true(any(grepl("^    is_sdg: true$", lines)))
  expect_false(any(grepl(": (yes|no)$", lines)))
  expect_true(any(grepl("^  rdm_synced_at: '2026-08-19T00:38:45.025641\\+00:00'$", lines)))
})

test_that("a real value in the rebuilt entry wins over the old one", {
  old <- list(X = list(code = "X", sdg_target = "1.1.1", rdm_id = 1L))
  new <- list(X = list(code = "X", sdg_target = "9.9.9"))
  f <- withr::local_tempfile(fileext = ".yaml")
  yaml::write_yaml(list(indicators = old), f)
  kept <- .preserve_rdm_enrichment(new, f)
  expect_identical(kept$indicators$X$sdg_target, "9.9.9")
  expect_identical(kept$indicators$X$rdm_id, 1L)
  expect_identical(kept$preserved, 1L)
})

test_that("a second sync gives the same file apart from synced_at", {
  dir <- withr::local_tempdir()
  write_metadata(dir, c("A_ONE", "B_TWO"))
  write_old_catalog(dir)
  path <- file.path(dir, "_unicefdata_indicators.yaml")
  suppressMessages(sync_indicators(verbose = FALSE, output_dir = dir))
  first <- grep("^  synced_at:", readLines(path), value = TRUE, invert = TRUE)
  suppressMessages(sync_indicators(verbose = FALSE, output_dir = dir))
  second <- grep("^  synced_at:", readLines(path), value = TRUE, invert = TRUE)
  expect_identical(second, first)
})

test_that("without metadata an existing catalog is left unchanged", {
  dir <- withr::local_tempdir()
  write_old_catalog(dir)
  path <- file.path(dir, "_unicefdata_indicators.yaml")
  before <- readLines(path)
  local_mocked_bindings(.load_indicators_metadata_yaml = function() NULL)
  expect_warning(res <- sync_indicators(verbose = FALSE, output_dir = dir),
                 "left unchanged")
  expect_identical(readLines(path), before)
  expect_equal(names(res$indicators), c("A_ONE", "B_TWO", "GONE"))
})

test_that("the shipped catalog keeps its enrichment through a sync", {
  src <- system.file("metadata", "current", package = "unicefData")
  skip_if(!nzchar(src) ||
            !file.exists(file.path(src, "_unicefdata_indicators.yaml")) ||
            !file.exists(file.path(src, "_unicefdata_indicators_metadata.yaml")),
          "shipped metadata not available")
  dir <- withr::local_tempdir()
  for (f in c("_unicefdata_indicators.yaml", "_unicefdata_indicators_metadata.yaml")) {
    file.copy(file.path(src, f), file.path(dir, f))
  }
  old <- yaml::read_yaml(file.path(dir, "_unicefdata_indicators.yaml"))$indicators
  meta <- yaml::read_yaml(file.path(dir, "_unicefdata_indicators_metadata.yaml"))$indicators
  suppressMessages(sync_indicators(verbose = FALSE, output_dir = dir))
  new <- yaml::read_yaml(file.path(dir, "_unicefdata_indicators.yaml"))$indicators

  expect_equal(names(new), names(meta))
  with_rdm <- names(old)[vapply(old, function(x) !is.null(x$rdm_id), logical(1))]
  expect_gt(length(with_rdm), 0)
  # an indicator dropped from the metadata is rightly not carried over
  for (code in intersect(with_rdm, names(new))) {
    expect_identical(new[[code]]$rdm_id, old[[code]]$rdm_id, info = code)
  }
  # every RDM-linked description survives, those the RDM sync filled from the
  # definition included (#353's rebuild emptied 86 of them). Codes without RDM
  # are left out: a few metadata descriptions read differently in R's and
  # Python's YAML parsers (whitespace), and the shipped map is Python-written.
  differ <- with_rdm[vapply(with_rdm, function(code) {
    !identical(new[[code]]$description, old[[code]]$description)
  }, logical(1))]
  expect_identical(differ, character(0))
})

test_that("an empty description takes the RDM definition, as the RDM sync does", {
  old <- list(
    A = list(code = "A", rdm_id = 1L, definition = "Def A"),
    B = list(code = "B", rdm_id = 2L, definition = "Def B"),
    C = list(code = "C", rdm_id = 3L, definition = "Def C"),
    D = list(code = "D", rdm_id = 4L, definition = "Def D"),
    E = list(code = "E", rdm_id = 5L)
  )
  new <- list(
    A = list(code = "A", unit = NULL, description = "", source = "s"),
    B = list(code = "B", unit = NULL, description = NULL, source = "s"),
    C = list(code = "C", unit = NULL, description = "   ", source = "s"),
    D = list(code = "D", unit = NULL, description = "from the metadata", source = "s"),
    E = list(code = "E", unit = NULL, description = "", source = "s")
  )
  f <- withr::local_tempfile(fileext = ".yaml")
  yaml::write_yaml(list(indicators = old), f)
  ind <- .preserve_rdm_enrichment(new, f)$indicators
  expect_identical(ind$A$description, "Def A")
  expect_identical(ind$B$description, "Def B")
  expect_identical(ind$C$description, "Def C")
  # a real description wins; with no definition an empty one stays empty
  expect_identical(ind$D$description, "from the metadata")
  expect_identical(ind$E$description, "")
  # the key keeps its place
  expect_identical(names(ind$A)[1:4], c("code", "unit", "description", "source"))
})

# #261: dataflow is the primary (first-listed) dataflow, NULL for tier 2;
# the header counts codes without one and keeps the rdm_* keys within the
# first lines, before the per-dataflow counts (Stata reads 40 lines).
test_that("dataflow is the primary dataflow, null for tier-2 codes", {
  dir <- withr::local_tempdir()
  meta <- list(
    A_ONE = list(code = "A_ONE", name = "One", dataflows = list("CME", "GLOBAL_DATAFLOW")),
    B_TWO = list(code = "B_TWO", name = "Two", dataflows = "NUTRITION"),
    C_TIER2 = list(code = "C_TIER2", name = "Tier two", tier = 2L)
  )
  yaml::write_yaml(list(metadata = list(version = "test"), indicators = meta),
                   file.path(dir, "_unicefdata_indicators_metadata.yaml"))
  write_old_catalog(dir)

  res <- suppressMessages(sync_indicators(verbose = FALSE, output_dir = dir))
  out <- yaml::read_yaml(file.path(dir, "_unicefdata_indicators.yaml"))
  expect_identical(out$indicators$A_ONE$dataflow, "CME")
  expect_identical(out$indicators$B_TWO$dataflow, "NUTRITION")
  expect_true("dataflow" %in% names(out$indicators$C_TIER2))
  expect_null(out$indicators$C_TIER2$dataflow)
  expect_identical(names(res$indicators_by_dataflow), c("CME", "NUTRITION"))

  h <- out[["_metadata"]]
  expect_identical(h$dataflows_covered, 2L)
  expect_identical(h$indicators_without_dataflow, 1L)
  expect_identical(names(h)[length(h)], "indicators_per_dataflow")
  expect_lt(match("rdm_synced_at", names(h)), match("indicators_per_dataflow", names(h)))
  expect_identical(h$indicators_per_dataflow, list(CME = 1L, NUTRITION = 1L))
})

test_that("without a catalog in output_dir the shipped copy supplies the RDM keys", {
  shipped <- system.file("metadata", "current", "_unicefdata_indicators.yaml",
                         package = "unicefData")
  skip_if(!nzchar(shipped), "shipped catalog not available")
  rdm_id <- yaml::read_yaml(shipped)$indicators$CME_MRY0T4$rdm_id
  skip_if(is.null(rdm_id), "shipped catalog has no RDM link for CME_MRY0T4")

  dir <- withr::local_tempdir()
  meta <- list(CME_MRY0T4 = list(code = "CME_MRY0T4", name = "U5MR",
                                 dataflows = list("CME", "GLOBAL_DATAFLOW")))
  yaml::write_yaml(list(metadata = list(version = "test"), indicators = meta),
                   file.path(dir, "_unicefdata_indicators_metadata.yaml"))
  suppressMessages(sync_indicators(verbose = FALSE, output_dir = dir))
  out <- yaml::read_yaml(file.path(dir, "_unicefdata_indicators.yaml"))
  expect_identical(out$indicators$CME_MRY0T4$rdm_id, rdm_id)
  expect_identical(out$indicators$CME_MRY0T4$dataflow, "CME")
})
