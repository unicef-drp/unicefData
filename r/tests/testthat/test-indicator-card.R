# Test the indicator card (pass 3 of internal/RDM_INTEGRATION_ROADMAP.md)
#
# Covers the R mirror of the card architecture - the same contract the Python
# reference (python/unicefdata/indicator_card.py) and the Stata card follow:
#
#   * card assembly from the shipped YAMLs (rich code, no-RDM code, unknown);
#   * unicefDescribe() as a stable flat view over the card;
#   * the text renderer behind unicefInfo() + the print.unicefCard method;
#   * the card-store search filters (type / sdg prefix / flags / sector / tag +
#     free text hitting a long-form field);
#   * the standalone single-indicator YAML export and its round-trip.
#
# Fully offline against the metadata that ships in inst/metadata/current, so a
# card-shape regression in the shipped YAMLs fails here too. Run with the
# development package loaded, e.g.:
#   Rscript -e "pkgload::load_all('.'); testthat::test_dir('tests/testthat')"

RICH <- "CME_MRY0T4"      # RDM-matched, details, SDG 3.2.1, related, dims
NO_RDM <- "COD_DENGUE"    # in the registry, no RDM record
UNKNOWN <- "NO_SUCH_CODE_XYZ"

# Resolve a function from the loaded unicefData namespace (works both for the
# installed package and pkgload::load_all); skip if this build predates the
# indicator card.
card_ns <- function(name) {
  ns <- tryCatch(asNamespace("unicefData"), error = function(e) NULL)
  if (!is.null(ns) && exists(name, envir = ns, inherits = FALSE)) {
    return(get(name, envir = ns))
  }
  if (exists(name, inherits = TRUE)) {
    return(get(name))
  }
  testthat::skip(sprintf(
    "'%s' not available - load the development package (pkgload::load_all('.'))", name
  ))
}

# The card tests read the shipped registry, not the RDM stub fixtures; make
# sure no leftover UNICEF_DATA_HOME override from another test file is active.
skip_without_shipped_registry <- function() {
  card <- card_ns("unicefCard")(RICH)
  if (!isTRUE(card$found) || !isTRUE(card$identity$has_rdm)) {
    testthat::skip("shipped RDM-enriched registry not available in this build")
  }
  invisible(card)
}


# --- card assembly: rich indicator -------------------------------------------

test_that("the card carries the top-level contract keys", {
  card <- skip_without_shipped_registry()

  expect_identical(card$code, RICH)
  expect_true(card$found)
  expect_null(card$message)
})

test_that("identity mirrors the Python card fields", {
  card <- skip_without_shipped_registry()
  identity <- card$identity

  expect_identical(identity$code, RICH)
  expect_identical(identity$name, "Under-five mortality rate")
  expect_true(nzchar(identity$category))
  expect_true("CME" %in% identity$dataflows)
  expect_true(identity$found)
  expect_true(identity$has_rdm)
  expect_true(identity$has_details)
})

test_that("reference$definition is the full long-form text", {
  card <- skip_without_shipped_registry()
  definition <- card$reference$definition

  expect_true(grepl("Probability of dying", definition, fixed = TRUE))
  # Full text from the details file, not the truncated registry stub
  expect_false(grepl("\\.\\.\\.$", definition))
})

test_that("long-form paragraphs survive with real separators", {
  card <- skip_without_shipped_registry()
  long_form <- card$long_form
  paragraphs <- card_ns(".card_paragraphs")

  for (field in c("rationale", "concepts", "computation_method", "limitations")) {
    expect_true(!is.null(long_form[[field]]), info = field)
  }
  expect_true(grepl("\n\n", long_form$computation_method, fixed = TRUE))
  expect_gt(length(paragraphs(long_form$computation_method)), 1)
})

test_that("taxonomy splits the '; '-joined scalars into character vectors", {
  card <- skip_without_shipped_registry()
  taxonomy <- card$taxonomy

  expect_identical(taxonomy$sector, "Child mortality")
  expect_identical(taxonomy$indicator_type, "Impact")
  for (field in c("co_custodians", "data_sources", "tags")) {
    if (!is.null(taxonomy[[field]])) {
      expect_type(taxonomy[[field]], "character")
    }
  }

  # A record whose tags really are a multi-value scalar becomes a vector
  tagged <- card_ns("unicefCard")("ED_MAT_L1")
  expect_type(tagged$taxonomy$tags, "character")
  expect_gt(length(tagged$taxonomy$tags), 1)
})

test_that("classification carries the target and six logical flags", {
  card <- skip_without_shipped_registry()
  classification <- card$classification

  expect_identical(classification$sdg_target, "3.2.1")
  expect_true(classification$is_sdg)
  for (flag in card_ns("CARD_FLAG_FIELDS")) {
    expect_type(classification[[flag]], "logical")
  }
})

test_that("related is a list of code/name pairs", {
  card <- skip_without_shipped_registry()
  related <- card$related

  expect_gt(length(related), 0)
  expect_true(all(vapply(related, function(x) nzchar(x$code), logical(1))))
  expect_true(all(vapply(
    related, function(x) all(names(x) %in% c("code", "name")), logical(1)
  )))
  # At least some names resolve from the registry
  expect_true(any(vapply(related, function(x) !is.null(x$name), logical(1))))
})

test_that("dims come from the dataflow schema store without routing dims", {
  card <- skip_without_shipped_registry()
  dims <- card$dims

  expect_gt(length(dims), 0)
  by_dim <- stats::setNames(dims, vapply(dims, function(d) d$dimension, character(1)))
  expect_true("SEX" %in% names(by_dim))
  expect_false("REF_AREA" %in% names(by_dim))   # routing dim, never a disagg

  wealth <- by_dim[["WEALTH_QUINTILE"]]
  expect_false(is.null(wealth))
  expect_true("Q1" %in% wealth$codes)
  expect_identical(wealth$names[[1]], "Lowest")  # labels when resolvable
})

test_that("links carry the RDM record, the SDMX query and the URN", {
  card <- skip_without_shipped_registry()
  links <- card$links

  expect_identical(
    links$rdm_record, sprintf("https://rdmapi.unicef.org/api/indicators/%s", RICH)
  )
  expect_true(startsWith(
    links$api_query,
    "https://sdmx.data.unicef.org/ws/public/sdmxapi/rest/data/UNICEF,"
  ))
  expect_true(grepl(RICH, links$api_query, fixed = TRUE))
  expect_true(startsWith(links$urn, "urn:sdmx:"))
})

test_that("provenance stamps the vintage, source and citation", {
  card <- skip_without_shipped_registry()
  provenance <- card$provenance

  expect_identical(provenance$rdm_id, 138L)
  expect_true(provenance$rdm_published)
  expect_identical(provenance$source, "UNICEF RDM + SDMX")
  expect_true(nzchar(provenance$metadata_vintage))
  expect_identical(provenance$retrieved, substr(provenance$metadata_vintage, 1, 10))
  expect_true(grepl(RICH, provenance$citation, fixed = TRUE))
  expect_true(grepl(provenance$retrieved, provenance$citation, fixed = TRUE))
})

test_that("lookup strips whitespace and is case-insensitive", {
  skip_without_shipped_registry()
  card <- card_ns("unicefCard")("  cme_mry0t4 ")

  expect_identical(card$code, RICH)
  expect_true(card$found)
})


# --- card assembly: no-RDM and unknown codes ---------------------------------

test_that("a registry code without an RDM record degrades gracefully", {
  skip_without_shipped_registry()
  card <- card_ns("unicefCard")(NO_RDM)

  expect_true(card$found)
  expect_false(card$identity$has_rdm)
  expect_false(card$identity$has_details)
  expect_null(card$long_form)
  expect_null(card$classification)
  expect_null(card$links$rdm_record)
  expect_true(grepl(NO_RDM, card$message, fixed = TRUE))
})

test_that("an unknown code never raises and returns exactly three keys", {
  card <- card_ns("unicefCard")(UNKNOWN)

  expect_identical(names(card), c("code", "found", "message"))
  expect_identical(card$code, UNKNOWN)
  expect_false(card$found)
  expect_true(grepl(UNKNOWN, card$message, fixed = TRUE))
})

test_that("an empty code is not found", {
  expect_false(card_ns("unicefCard")("")$found)
  expect_false(card_ns("unicefCard")(NULL)$found)
})


# --- unicefDescribe: flat view over the card ---------------------------------

test_that("unicefDescribe keeps its documented flat keys", {
  skip_without_shipped_registry()
  flat <- suppressMessages(unicefDescribe(RICH, verbose = FALSE))

  expect_identical(flat$code, RICH)
  expect_identical(flat$name, "Under-five mortality rate")
  expect_identical(flat$rdm_id, 138L)
  expect_identical(flat$sector, "Child mortality")
  expect_true("rationale" %in% names(flat))
  expect_true("computation_method" %in% names(flat))
  # Multi-value fields keep their registry "a; b" scalars in the flat view
  expect_length(flat$related_indicators, 1)
  expect_null(flat$message)
})

test_that("unicefDescribe still reports no-RDM and unknown codes", {
  skip_without_shipped_registry()

  # matched loosely on purpose: the no-RDM wording is the fallback contract's
  # (roadmap pass 3d, item 1), and this test asserts the BRANCH, not its prose
  expect_message(
    flat <- unicefDescribe(NO_RDM, verbose = FALSE), "No RDM"
  )
  expect_identical(flat$code, NO_RDM)
  expect_null(flat$rdm_id)

  expect_message(
    missing_flat <- unicefDescribe(UNKNOWN, verbose = FALSE), "not found"
  )
  expect_null(missing_flat)

  expect_error(unicefDescribe(c("A", "B")), "single indicator code")
})


# --- unicefInfo / print.unicefCard -------------------------------------------

# info() card layout v2 (roadmap pass 3b) - facts complete before the
# narrative, then the "Indicator details" tail. Identical order and labels in
# Python, R and Stata.
SECTION_MARKERS <- c(
  "Definition", "Sector", "Flags", "Dataflow", "Disaggreg.", "Related (",
  "Links", "Indicator details", "Why it matters", "Concepts",
  "Computation method", "Limitations", "Fetch:"
)

# Section markers found in a rendered card, in order of appearance
markers_in <- function(text) {
  lines <- trimws(strsplit(paste(text, collapse = "\n"), "\n")[[1]])
  found <- character(0)
  for (line in lines) {
    for (marker in SECTION_MARKERS) {
      if (startsWith(line, marker)) {
        if (length(found) == 0L || found[[length(found)]] != marker) {
          found <- c(found, marker)
        }
        break
      }
    }
  }
  found
}

test_that("unicefInfo prints every section marker and returns the card", {
  skip_without_shipped_registry()
  printed <- capture.output(card <- unicefInfo(RICH))

  for (marker in SECTION_MARKERS) {
    expect_true(any(grepl(marker, printed, fixed = TRUE)), info = marker)
  }
  expect_true(any(grepl(paste0(" ", RICH, " "), printed, fixed = TRUE)))
  expect_true(any(grepl("Under-five mortality rate", printed, fixed = TRUE)))
  expect_true(any(grepl("SDG 3.2.1", printed, fixed = TRUE)))
  expect_identical(card$code, RICH)
  expect_true(card$found)
  expect_s3_class(card, "unicefCard")
})

test_that("the section order is layout v2 (facts before the narrative)", {
  skip_without_shipped_registry()
  text <- card_ns(".card_format")(card_ns("unicefCard")(RICH))

  expect_identical(markers_in(text), SECTION_MARKERS)
})

test_that("the header carries CODE - Name with the SDG target right-aligned", {
  skip_without_shipped_registry()
  lines <- strsplit(
    card_ns(".card_format")(card_ns("unicefCard")(RICH), width = 78L), "\n"
  )[[1]]

  expect_true(startsWith(lines[[2]], paste0(" ", RICH, " — Under-five mortality rate")))
  expect_true(endsWith(lines[[2]], "SDG 3.2.1"))
  expect_lte(nchar(lines[[2]]), 78L)
})

test_that("a long header name wraps to the gutter instead of truncating", {
  skip_without_shipped_registry()
  lines <- strsplit(card_ns(".card_format")(card_ns("unicefCard")("MNCH_ANC4")), "\n")[[1]]

  expect_true(startsWith(lines[[2]], " MNCH_ANC4 — Antenatal care 4+ visits"))
  expect_false(endsWith(trimws(lines[[2]]), "..."))
  expect_true(startsWith(lines[[3]], strrep(" ", card_ns("CARD_GUTTER"))))
  expect_true(nzchar(trimws(lines[[3]])))
})

test_that("related codes are distinct and tallied with +K more", {
  skip_without_shipped_registry()

  # MNCH_ANC4 shipped CME_MRM0 twice; the sync step dedupes at source and the
  # card dedupes again, so the tally is honest whichever vintage is installed
  codes <- vapply(card_ns("unicefCard")("MNCH_ANC4")$related, `[[`, character(1), "code")
  expect_identical(codes, unique(codes))

  card <- card_ns("unicefCard")(RICH)
  codes <- vapply(card$related, `[[`, character(1), "code")
  expect_identical(codes, unique(codes))

  lines <- strsplit(card_ns(".card_format")(card), "\n")[[1]]
  line <- lines[startsWith(trimws(lines), "Related (")][[1]]
  expect_true(grepl(sprintf("Related (%d)", length(codes)), line, fixed = TRUE))
  expect_true(grepl(codes[[1]], line, fixed = TRUE))
  expect_true(grepl(sprintf("+%d more", length(codes) - 4L), line, fixed = TRUE))
})

test_that("the Indicator details block is omitted without a long-form record", {
  skip_without_shipped_registry()
  card <- card_ns("unicefCard")(NO_RDM)
  expect_length(card$long_form, 0L)

  text <- card_ns(".card_format")(card)
  expect_false(grepl("Indicator details", text, fixed = TRUE))
  for (marker in c("Why it matters", "Concepts", "Computation method")) {
    expect_false(grepl(marker, text, fixed = TRUE), info = marker)
  }
  # what remains is still the v2 order, just without the narrative tail
  seen <- markers_in(text)
  expect_identical(seen[[length(seen)]], "Fetch:")
  expect_identical(seen, SECTION_MARKERS[SECTION_MARKERS %in% seen])
})

test_that("no rendered line ever exceeds the card width", {
  # The Links row used to print raw URLs, so a 102-character API query blew
  # through the box at every width; the row is labelled now and the URLs are
  # listed only under full = TRUE, hard-wrapped on the gutter (pass 3b).
  skip_without_shipped_registry()
  fmt <- card_ns(".card_format")
  card <- card_ns("unicefCard")

  for (code in c(RICH, "MNCH_ANC4", NO_RDM)) {
    for (w in c(79L, 110L, 160L)) {
      for (fl in c(FALSE, TRUE)) {
        lines <- strsplit(fmt(card(code), full = fl, width = w), "
")[[1]]
        expect_lte(max(nchar(lines)), w,
                   label = sprintf("%s @%d full=%s", code, w, fl))
      }
    }
  }
})

test_that("long-form sections are tiered unless full = TRUE", {
  skip_without_shipped_registry()

  tiered <- capture.output(unicefInfo(RICH))
  expect_true(any(grepl("paragraph 1 of", tiered, fixed = TRUE)))
  # The option is named once, in the section header - never per section
  expect_equal(sum(grepl("full text: full = TRUE", tiered, fixed = TRUE)), 1L)
  expect_false(any(grepl("full = TRUE for all", tiered, fixed = TRUE)))

  full <- capture.output(card <- unicefInfo(RICH, full = TRUE))
  expect_false(any(grepl("paragraph 1 of", full, fixed = TRUE)))
  expect_false(any(grepl("full text:", full, fixed = TRUE)))
  paragraphs <- card_ns(".card_paragraphs")(card$long_form$computation_method)
  last_word <- strsplit(paragraphs[[length(paragraphs)]], " ")[[1]][[1]]
  expect_true(any(grepl(last_word, full, fixed = TRUE)))
})

test_that("the (paragraph 1 of N) annotation appears only when N > 1", {
  skip_without_shipped_registry()
  card <- card_ns("unicefCard")(RICH)
  text <- card_ns(".card_format")(card)
  lines <- strsplit(text, "\n")[[1]]

  labels <- c(
    "Why it matters" = "rationale",
    "Concepts" = "concepts",
    "Computation method" = "computation_method",
    "Limitations" = "limitations"
  )
  multi <- single <- 0L
  for (label in names(labels)) {
    n <- length(card_ns(".card_paragraphs")(card$long_form[[labels[[label]]]]))
    line <- lines[startsWith(trimws(lines), label)][[1]]
    if (n > 1L) {
      multi <- multi + 1L
      expect_true(grepl(sprintf("(paragraph 1 of %d)", n), line, fixed = TRUE), info = label)
    } else {
      single <- single + 1L
      expect_false(grepl("paragraph", line, fixed = TRUE), info = label)
    }
  }
  expect_gt(multi, 0L)
  expect_gt(single, 0L)
})

test_that("full = TRUE yields strictly more lines, same sections", {
  skip_without_shipped_registry()
  card <- card_ns("unicefCard")(RICH)
  tiered <- strsplit(card_ns(".card_format")(card), "\n")[[1]]
  every <- strsplit(card_ns(".card_format")(card, full = TRUE), "\n")[[1]]

  expect_gt(length(every), length(tiered))
  expect_identical(markers_in(every), markers_in(tiered))
})

test_that("print.unicefCard renders the card again", {
  skip_without_shipped_registry()
  card <- suppressWarnings(capture.output(returned <- unicefInfo(RICH)))
  reprinted <- capture.output(print(returned))

  expect_true(any(grepl("Under-five mortality rate", reprinted, fixed = TRUE)))
  expect_true(any(grepl("Fetch:", reprinted, fixed = TRUE)))
  # full = TRUE is remembered from the call that built the card
  wide <- capture.output(print(unicefInfo(RICH, full = TRUE)))
  expect_false(any(grepl("paragraph 1 of", wide, fixed = TRUE)))
})

test_that("unknown and no-RDM codes render a degraded card", {
  skip_without_shipped_registry()

  printed <- capture.output(card <- unicefInfo(UNKNOWN))
  expect_true(any(grepl("not found", printed, fixed = TRUE)))
  expect_false(card$found)

  text <- card_ns(".card_format")(card_ns("unicefCard")(NO_RDM))
  expect_false(grepl("Flags", text, fixed = TRUE))
  expect_true(grepl("Dataflow", text, fixed = TRUE))
})


# --- unicefSearch ------------------------------------------------------------

test_that("free text hits a long-form field", {
  skip_without_shipped_registry()
  out <- unicefSearch("life table")

  expect_true(RICH %in% out$code)
  row <- out[out$code == RICH, ]
  expect_true(startsWith(row$match, "concepts:"))
  expect_true(grepl("life table", tolower(row$match), fixed = TRUE))
})

test_that("the result columns are the card contract", {
  skip_without_shipped_registry()
  out <- unicefSearch("mortality")

  expect_identical(
    names(out),
    c("code", "name", "sector", "indicator_type", "sdg_target", "match")
  )
  expect_s3_class(out, "tbl_df")
  expect_gt(nrow(out), 0)
})

test_that("fields restricts the free-text search", {
  skip_without_shipped_registry()

  expect_equal(nrow(unicefSearch("life table", fields = "name")), 0)
  expect_gte(nrow(unicefSearch("life table", fields = "concepts")), 1)
})

test_that("the type filter is exact and case-insensitive", {
  skip_without_shipped_registry()
  out <- unicefSearch(type = "Impact")

  expect_gt(nrow(out), 0)
  expect_identical(unique(out$indicator_type), "Impact")
  expect_true(RICH %in% out$code)
  expect_equal(nrow(unicefSearch(type = "impact")), nrow(out))
})

test_that("the sdg filter is a prefix match", {
  skip_without_shipped_registry()
  out <- unicefSearch(sdg = "3.2")

  expect_true(RICH %in% out$code)
  expect_true(all(startsWith(out$sdg_target, "3.2")))
  expect_gte(nrow(unicefSearch(sdg = "3")), nrow(out))
})

test_that("the sdg prefix stops at a target boundary", {
  skip_without_shipped_registry()

  # exactly the two under-five / neonatal mortality targets
  expect_identical(sort(unicefSearch(sdg = "3.2")$code), c("CME_MRM0", "CME_MRY0T4"))

  # sdg("1") is Goal 1 - it must not leak Goal 16 (roadmap pass 3b, finding 2)
  goal1 <- unicefSearch(sdg = "1")
  expect_gt(nrow(goal1), 0)
  expect_true(all(goal1$sdg_target == "1" | startsWith(goal1$sdg_target, "1.")))
  expect_false(any(startsWith(goal1$sdg_target, "16")))

  goal16 <- unicefSearch(sdg = "16")
  expect_gt(nrow(goal16), 0)
  expect_true(all(startsWith(goal16$sdg_target, "16.")))
  expect_length(intersect(goal1$code, goal16$code), 0)
})

test_that("an sdg filter that normalises to nothing matches nothing", {
  skip_without_shipped_registry()

  everything <- nrow(unicefSearch())
  expect_gt(everything, 0)

  # sdg(".") used to normalise to an empty needle, fall through the filter and
  # return the WHOLE store - the same class of bug as an unknown flags() name
  # silently dropping its filter (roadmap pass 3b, finding 1)
  for (prefix in c(".", "..", "...", "  ")) {
    expect_equal(nrow(unicefSearch(sdg = prefix)), 0)
  }

  # ... and it must not poison AND-composition either
  expect_equal(nrow(unicefSearch(sdg = ".", flags = "sdg")), 0)

  # an ABSENT sdg is still "no filter at all"
  expect_equal(nrow(unicefSearch(sdg = "")), everything)
  expect_equal(nrow(unicefSearch(sdg = NULL)), everything)

  # trailing dots on a REAL prefix are still stripped, not treated as empty
  expect_identical(sort(unicefSearch(sdg = "3.2.")$code), c("CME_MRM0", "CME_MRY0T4"))
})

test_that("flags OR within the vector", {
  skip_without_shipped_registry()

  sowc <- unicefSearch(flags = "sowc")
  emergency <- unicefSearch(flags = "emergency")
  both <- unicefSearch(flags = c("sowc", "emergency"))

  expect_gt(nrow(sowc), 0)
  expect_gt(nrow(emergency), 0)
  expect_gte(nrow(both), max(nrow(sowc), nrow(emergency)))
  expect_true(all(sowc$code %in% both$code))
  # the is_ prefix is accepted too
  expect_equal(nrow(unicefSearch(flags = "is_sowc")), nrow(sowc))
})

test_that("an unknown flag matches nothing and is reported", {
  skip_without_shipped_registry()

  # a non-empty flags= that names no known flag must NOT drop the filter
  # (the Stata regression behind roadmap pass 3b, finding 1)
  expect_warning(bad <- unicefSearch(flags = "sowk"), "unknown flag")
  expect_equal(nrow(bad), 0)
  expect_identical(attr(bad, "flags_unknown"), "sowk")

  # ... and it must not poison AND-composition either
  expect_gt(nrow(unicefSearch(type = "Impact")), 0)
  expect_warning(
    composed <- unicefSearch(type = "Impact", flags = "sowk"), "unknown flag"
  )
  expect_equal(nrow(composed), 0)

  # a half-known list keeps the known half
  sowc <- unicefSearch(flags = "sowc")
  expect_warning(mixed <- unicefSearch(flags = c("sowc", "sowk")), "unknown flag")
  expect_equal(nrow(mixed), nrow(sowc))
  expect_identical(attr(mixed, "flags_unknown"), "sowk")
})

test_that("sector and tag filters are case-insensitive substrings", {
  skip_without_shipped_registry()

  sector <- unicefSearch(sector = "child mortality")
  expect_true(RICH %in% sector$code)
  expect_true(all(grepl("child mortality", tolower(sector$sector), fixed = TRUE)))

  expect_gt(nrow(unicefSearch(tag = "mortality")), 0)
})

test_that("filters AND-compose", {
  skip_without_shipped_registry()

  impact <- unicefSearch(type = "Impact")
  combined <- unicefSearch(type = "Impact", sector = "child mortality")

  expect_gt(nrow(combined), 0)
  expect_lt(nrow(combined), nrow(impact))
  expect_true(all(combined$code %in% impact$code))
})

test_that("no match returns an empty tibble with the contract columns", {
  skip_without_shipped_registry()
  out <- unicefSearch("zzz-no-such-text-zzz")

  expect_equal(nrow(out), 0)
  expect_identical(
    names(out),
    c("code", "name", "sector", "indicator_type", "sdg_target", "match")
  )
})

test_that("the searched universe is the card store", {
  skip_without_shipped_registry()

  # Search must reach exactly the card store, in all three languages
  # (roadmap pass 3b, finding 3). Until #261 the wider SDMX codelist carried
  # codes the store did not (the HAZARD / CLIMATE_* family); now the store
  # holds every code of the metadata.
  store <- card_ns(".card_search_index")()
  everything <- unicefSearch()

  expect_equal(nrow(everything), length(store))
  expect_setequal(everything$code, names(store))

  for (code in head(everything$code, 15L)) {
    expect_true(isTRUE(unicefCard(code)$found))
  }

  # The hazard family joined the store in #261, when the map was rebuilt from
  # the 821-code metadata: search now finds the HAZARD_* codes, the same rows
  # in every language, and each resolves as a card (tier 2, identity only).
  # "climate" matches two drought definitions ("TerraClimate").
  heat <- unicefSearch("heatwave")
  expect_equal(nrow(heat), 6)
  expect_true(all(startsWith(heat$code, "HAZARD_")))
  for (code in heat$code) {
    expect_true(isTRUE(unicefCard(code)$found))
  }
  expect_equal(nrow(unicefSearch("climate")), 2)
  expect_true("HAZARD" %in% names(store))
  expect_true(isTRUE(unicefCard("HAZARD")$found))

  # A code outside the metadata is in neither the store nor search, and has
  # no card: `found` and "in the search universe" still agree.
  expect_false("CLIMATE_HAZARD_HEATWAVE_DURATION" %in% names(store))
  expect_false(isTRUE(unicefCard("CLIMATE_HAZARD_HEATWAVE_DURATION")$found))
})


# --- YAML export -------------------------------------------------------------

test_that("the export round-trips and keeps every card section", {
  card <- skip_without_shipped_registry()
  path <- file.path(tempdir(), "card_roundtrip.yaml")
  on.exit(unlink(path), add = TRUE)

  card_ns(".card_to_yaml")(card, path, generated_at = "2026-08-17T00:00:00Z")
  loaded <- yaml::read_yaml(path)

  header <- loaded[["_metadata"]]
  expect_true(startsWith(header$generated_by, "unicefData R "))
  expect_identical(header$content_type, "indicator_card")
  expect_identical(header$code, RICH)
  expect_identical(header$metadata_vintage, card$provenance$metadata_vintage)
  expect_identical(header$rdm_record, card$links$rdm_record)
  expect_identical(header$api_query, card$links$api_query)
  expect_identical(header$generated_at, "2026-08-17T00:00:00Z")

  expect_identical(loaded$code, RICH)
  expect_true(loaded$found)
  expect_identical(loaded$identity$name, card$identity$name)
  expect_identical(unlist(loaded$identity$dataflows), card$identity$dataflows)
  expect_identical(loaded$classification$sdg_target, "3.2.1")
  expect_identical(loaded$provenance$source, "UNICEF RDM + SDMX")
  expect_identical(loaded$provenance$rdm_id, 138L)
  expect_identical(
    vapply(loaded$dims, function(d) d$dimension, character(1)),
    vapply(card$dims, function(d) d$dimension, character(1))
  )
})

test_that("long-form paragraphs survive the export", {
  card <- skip_without_shipped_registry()
  path <- file.path(tempdir(), "card_paragraphs.yaml")
  on.exit(unlink(path), add = TRUE)

  card_ns(".card_to_yaml")(card, path)
  text <- paste(readLines(path, warn = FALSE), collapse = "\n")
  expect_true(grepl("limitations: |", text, fixed = TRUE))

  loaded <- yaml::read_yaml(path)
  expect_identical(loaded$long_form$limitations, card$long_form$limitations)
  expect_true(grepl("\n\n", loaded$long_form$limitations, fixed = TRUE))
})

test_that("generated_at is omitted unless supplied and exports are stable", {
  card <- skip_without_shipped_registry()
  first <- file.path(tempdir(), "card_a.yaml")
  second <- file.path(tempdir(), "card_b.yaml")
  on.exit(unlink(c(first, second)), add = TRUE)

  card_ns(".card_to_yaml")(card, first)
  expect_null(yaml::read_yaml(first)[["_metadata"]]$generated_at)

  card_ns(".card_to_yaml")(card_ns("unicefCard")(RICH), second)
  expect_identical(readLines(first, warn = FALSE), readLines(second, warn = FALSE))
})

test_that("unicefDescribe(file =) writes the full card", {
  skip_without_shipped_registry()
  path <- file.path(tempdir(), "card_from_describe.yaml")
  on.exit(unlink(path), add = TRUE)

  flat <- suppressMessages(unicefDescribe(
    RICH, verbose = FALSE, file = path, generated_at = "2026-08-17T00:00:00Z"
  ))
  expect_identical(flat$code, RICH)          # flat view still returned

  loaded <- yaml::read_yaml(path)
  expect_identical(loaded$identity$name, "Under-five mortality rate")
  expect_identical(loaded$classification$sdg_target, "3.2.1")
  expect_identical(loaded$provenance$source, "UNICEF RDM + SDMX")
  expect_true(length(loaded$related) > 0)
})

test_that("an unknown code is an export ERROR and writes nothing", {
  # One contract in the three languages: exporting a code the registry does
  # not carry stops (Python raises KeyError, Stata exits 111). A
  # "found: false" document is not a card.
  path <- file.path(tempdir(), "card_unknown.yaml")
  on.exit(unlink(path), add = TRUE)

  expect_error(
    card_ns(".card_to_yaml")(card_ns("unicefCard")(UNKNOWN), path),
    UNKNOWN, fixed = TRUE
  )
  expect_false(file.exists(path))

  # ... and the same through the public surface
  expect_error(unicefDescribe(UNKNOWN, verbose = FALSE, file = path), "not found")
  expect_false(file.exists(path))

  # while unicefDescribe WITHOUT file = still degrades gracefully
  expect_message(out <- unicefDescribe(UNKNOWN, verbose = FALSE), "not found")
  expect_null(out)
})


# --- JSON export (pass-3 contract: YAML *and* JSON, format from the extension)

test_that("the format follows the extension and format= overrides it", {
  fmt <- card_ns(".card_export_format")

  expect_identical(fmt("card.yaml"), "yaml")
  expect_identical(fmt("card.yml"), "yaml")
  expect_identical(fmt("card.json"), "json")
  expect_identical(fmt("CARD.JSON"), "json")        # case-insensitive
  expect_identical(fmt("card"), "yaml")             # no extension -> default
  expect_identical(fmt("/tmp/my.dir/card"), "yaml") # dot in a directory name

  expect_identical(fmt("card.yaml", "json"), "json")
  expect_identical(fmt("card.json", "yaml"), "yaml")
  expect_identical(fmt("card.txt", "JSON"), "json")

  # an unrecognised format is an error, never a silent fallback - a silent
  # fallback is exactly how file = "card.json" came to hold YAML
  expect_error(fmt("card.txt", "xml"), "unknown export format")
})

test_that("saving a .json writes real JSON, not YAML", {
  card <- skip_without_shipped_registry()
  jpath <- file.path(tempdir(), "card_real.json")
  ypath <- file.path(tempdir(), "card_real.yaml")
  on.exit(unlink(c(jpath, ypath)), add = TRUE)

  card_ns(".card_export")(card, jpath)
  card_ns(".card_export")(card, ypath)

  # the regression itself: the two files used to be byte-identical
  expect_false(identical(
    readLines(jpath, warn = FALSE), readLines(ypath, warn = FALSE)
  ))

  loaded <- jsonlite::fromJSON(jpath, simplifyVector = FALSE)
  expect_identical(loaded[["_metadata"]]$content_type, "indicator_card")
  expect_identical(loaded$code, RICH)
  expect_true(loaded$found)
  expect_identical(loaded$classification$sdg_target, "3.2.1")
  expect_true(loaded$classification$is_sdg)         # bare JSON true, not "TRUE"
  expect_identical(loaded$provenance$rdm_id, 138L)
  # a one-element list must stay a JSON array, not collapse to a bare string
  expect_true(is.list(loaded$identity$dataflows))
})

test_that("the JSON export carries the same values as the YAML one", {
  card <- skip_without_shipped_registry()
  jpath <- file.path(tempdir(), "card_parity.json")
  ypath <- file.path(tempdir(), "card_parity.yaml")
  on.exit(unlink(c(jpath, ypath)), add = TRUE)

  card_ns(".card_export")(card, jpath)
  card_ns(".card_export")(card, ypath)

  j <- jsonlite::fromJSON(jpath, simplifyVector = FALSE)
  y <- yaml::read_yaml(ypath)

  expect_identical(j$reference$definition, y$reference$definition)
  expect_identical(j$taxonomy$sector, y$taxonomy$sector)
  expect_identical(j$classification$sdg_target, y$classification$sdg_target)
  for (field in c("rationale", "concepts", "computation_method", "limitations")) {
    expect_identical(j$long_form[[field]], y$long_form[[field]])
  }
  # paragraphs survive as real "\n\n" inside the JSON string
  expect_true(grepl("\n\n", j$long_form$limitations, fixed = TRUE))
  expect_identical(names(j), names(y))
})

test_that("unicefDescribe(file =) picks the format from the extension", {
  skip_without_shipped_registry()
  jpath <- file.path(tempdir(), "describe_card.json")
  opath <- file.path(tempdir(), "describe_card.txt")
  on.exit(unlink(c(jpath, opath)), add = TRUE)

  flat <- suppressMessages(unicefDescribe(RICH, verbose = FALSE, file = jpath))
  expect_identical(flat$code, RICH)              # flat view still returned
  loaded <- jsonlite::fromJSON(jpath, simplifyVector = FALSE)
  expect_identical(loaded$identity$name, "Under-five mortality rate")
  expect_identical(loaded$classification$sdg_target, "3.2.1")
  expect_identical(loaded$provenance$source, "UNICEF RDM + SDMX")

  # format= overrides an extension that implies nothing
  suppressMessages(unicefDescribe(RICH, verbose = FALSE, file = opath, format = "json"))
  expect_identical(
    readLines(opath, warn = FALSE), readLines(jpath, warn = FALSE)
  )
})

test_that("an unknown code is a JSON export ERROR and writes nothing", {
  path <- file.path(tempdir(), "card_unknown.json")
  on.exit(unlink(path), add = TRUE)

  expect_error(
    card_ns(".card_export")(card_ns("unicefCard")(UNKNOWN), path),
    UNKNOWN, fixed = TRUE
  )
  expect_false(file.exists(path))
})


# --- the Fetch hint suggests the FULL pull ------------------------------------

test_that("the card's Fetch hint carries no countries filter", {
  card <- skip_without_shipped_registry()
  lines <- strsplit(card_ns(".card_format")(card), "\n", fixed = TRUE)[[1]]

  # Assert on the Fetch LINE, not on the whole card: the word "countries"
  # legitimately occurs in the Limitations prose ("Countries often use a single
  # source as their official estimates ...").
  fetch <- grep("Fetch:", lines, fixed = TRUE, value = TRUE)
  expect_length(fetch, 1L)

  # copying the hint must fetch the database, not a hardcoded 2-country subset
  expect_false(grepl("countries", fetch[[1]], fixed = TRUE))
  expect_true(grepl(
    sprintf('Fetch: unicefData(indicator = "%s")', RICH), fetch[[1]], fixed = TRUE
  ))
})


# --- card geometry: one gutter, one annotation column, one width --------------

test_that("the gutter is column 15 everywhere", {
  # Stata's {p2colset 2 15 15 2} puts values in column 15 (an indent of 14);
  # R/Python padded by 15 and sat one column to the right (pass 3b).
  card <- skip_without_shipped_registry()
  gutter <- card_ns("CARD_GUTTER")
  expect_identical(gutter, 14L)

  lines <- strsplit(card_ns(".card_format")(card, full = TRUE, width = 110L), "\n")[[1]]
  body <- lines[nzchar(trimws(lines)) & !grepl("^-+$", lines)]
  offsets <- nchar(body) - nchar(sub("^ +", "", body))
  expect_true(all(offsets %in% c(1L, gutter)), info = paste(sort(unique(offsets)), collapse = ","))

  definition <- body[startsWith(body, " Definition")][[1]]
  expect_identical(trimws(substr(definition, 1L, gutter), "right"), " Definition")
  expect_false(substr(definition, gutter + 1L, gutter + 1L) == " ")
})

test_that("the (paragraph 1 of N) annotation sits at the fixed column", {
  card <- skip_without_shipped_registry()
  expect_identical(card_ns("CARD_ANNOT_COL"), 31L)

  lines <- strsplit(card_ns(".card_format")(card, width = 110L), "\n")[[1]]
  annotated <- lines[grepl("(paragraph 1 of", lines, fixed = TRUE)]
  expect_gte(length(annotated), 2L)
  starts <- vapply(
    annotated,
    function(line) as.integer(regexpr("(paragraph 1 of", line, fixed = TRUE)) - 1L,
    integer(1), USE.NAMES = FALSE
  )
  expect_identical(unique(starts), card_ns("CARD_ANNOT_COL"))
})

test_that("the rule width tracks the requested width and is clamped", {
  card <- skip_without_shipped_registry()
  fmt <- card_ns(".card_format")

  for (w in c(60L, 79L, 110L, 160L, 255L)) {
    lines <- strsplit(fmt(card, width = w), "\n")[[1]]
    rules <- lines[grepl("^-+$", lines)]
    expect_gt(length(rules), 0L)
    expect_identical(unique(nchar(rules)), w)
  }
  expect_identical(
    nchar(strsplit(fmt(card, width = 5L), "\n")[[1]][[1]]), card_ns("CARD_MIN_WIDTH")
  )
  expect_identical(
    nchar(strsplit(fmt(card, width = 10000L), "\n")[[1]][[1]]), card_ns("CARD_MAX_WIDTH")
  )
})

test_that("width = NULL follows the console width", {
  card <- skip_without_shipped_registry()
  old <- getOption("width")
  on.exit(options(width = old), add = TRUE)

  options(width = 123L)
  expect_identical(card_ns(".card_terminal_width")(), 123L)
  lines <- strsplit(card_ns(".card_format")(card), "\n")[[1]]
  expect_identical(nchar(lines[[1]]), 123L)

  options(width = 20L)  # below the clamp
  expect_identical(card_ns(".card_terminal_width")(), card_ns("CARD_MIN_WIDTH"))
})

test_that("unicefInfo forwards width", {
  skip_without_shipped_registry()
  printed <- capture.output(unicefInfo(RICH, width = 110L))
  expect_identical(nchar(printed[[1]]), 110L)
})


# --- the Links row: labelled affordances, never a raw URL inline --------------

test_that("the Links row is labelled and the default card prints no URL", {
  card <- skip_without_shipped_registry()
  text <- card_ns(".card_format")(card, width = 110L)
  lines <- strsplit(text, "\n")[[1]]
  row <- lines[startsWith(lines, " Links")][[1]]

  expect_true(grepl("methodology & limitations", row, fixed = TRUE))
  expect_true(grepl("RDM record", row, fixed = TRUE))
  expect_true(grepl("API query", row, fixed = TRUE))
  expect_false(grepl("http", text, fixed = TRUE))
})

test_that("full = TRUE lists the URLs on the gutter", {
  card <- skip_without_shipped_registry()
  lines <- strsplit(card_ns(".card_format")(card, full = TRUE, width = 160L), "\n")[[1]]
  urls <- lines[grepl("http", lines, fixed = TRUE)]

  expect_length(urls, 2L)
  pad <- strrep(" ", card_ns("CARD_GUTTER"))
  expect_true(all(startsWith(urls, pad)))
  expect_true(any(grepl(card$links$rdm_record, urls, fixed = TRUE)))
})


# --- dims[] parity: the same fixture Python and Stata assert against ----------

dims_parity_fixture <- function() {
  path <- testthat::test_path("..", "..", "..", "stata", "qa", "fixtures",
                              "card_dims_parity.yaml")
  need_repo_file(path, "the cross-language dims parity check")
  yaml::read_yaml(path)
}

test_that("dims[] reproduces the cross-language parity fixture", {
  skip_without_shipped_registry()
  fixture <- dims_parity_fixture()
  codes <- setdiff(names(fixture), "_metadata")
  expect_gte(length(codes), 25L)

  dims_string <- function(card) {
    items <- vapply(card$dims %||% list(), function(d) {
      if (length(d$codes) > 0) {
        sprintf("%s (%s)", d$dimension, paste(d$codes, collapse = " "))
      } else {
        d$dimension
      }
    }, character(1))
    paste(items, collapse = "|")
  }
  names_string <- function(card) {
    items <- character(0)
    for (d in card$dims %||% list()) {
      if (length(d$names) > 0) {
        items <- c(items, sprintf("%s (%s)", d$dimension,
                                  paste(d$names, collapse = " ~ ")))
      }
    }
    paste(items, collapse = " ;; ")
  }

  for (code in codes) {
    card <- card_ns("unicefCard")(code)
    want <- fixture[[code]]
    expect_identical(dims_string(card), want$dims %||% "", info = code)
    expect_identical(names_string(card), want$names %||% "", info = code)
    expect_identical(length(card$dims %||% list()), as.integer(want$n_dims), info = code)
  }
})

test_that("dimensions are sorted, routing-free, and capped consistently", {
  skip_without_shipped_registry()
  for (code in c("MNCH_ANC4", RICH, "ED_ANAR_L02")) {
    dims <- vapply(card_ns("unicefCard")(code)$dims, `[[`, character(1), "dimension")
    expect_identical(dims, sort(dims), info = code)
    expect_length(intersect(dims, card_ns("CARD_ROUTING_DIMS")), 0L)
  }

  # MNCH.DATA_SOURCE is a data universe (2,878 values), not a codelist
  dims <- card_ns("unicefCard")("MNCH_ANC4")$dims
  entry <- Filter(function(d) identical(d$dimension, "DATA_SOURCE"), dims)[[1]]
  expect_null(entry$codes)
  expect_null(entry$names)
})


# --- case-insensitive lookup, canonical spelling ------------------------------
#
# The registry is not all upper-case (TRGT_2030_PV_CHLD_AllPOP_NATPOVL), so
# "try it, then try it upper-cased" was not a case-insensitive lookup. Every
# language must resolve any casing AND hand back the stored spelling, or the
# three result sets diverge. Asserted over the WHOLE store, not a sample.

MIXED_CASE_CODE <- "TRGT_2030_PV_CHLD_AllPOP_NATPOVL"

test_that("every stored code resolves from any casing, to the stored spelling", {
  skip_without_shipped_registry()
  resolve <- card_ns(".card_resolve_code")
  codes <- names(card_ns(".card_registry")())

  expect_gt(length(codes), 700)
  mismatched <- codes[
    vapply(codes, function(code) {
      !identical(resolve(code), code) ||
        !identical(resolve(tolower(code)), code) ||
        !identical(resolve(toupper(code)), code)
    }, logical(1))
  ]
  expect_identical(unname(mismatched), character(0))
})

test_that("the mixed-case key is the witness", {
  skip_without_shipped_registry()
  expect_true(MIXED_CASE_CODE %in% names(card_ns(".card_registry")()))

  for (probe in c(MIXED_CASE_CODE, tolower(MIXED_CASE_CODE), toupper(MIXED_CASE_CODE))) {
    card <- card_ns("unicefCard")(probe)
    expect_true(isTRUE(card$found))
    expect_identical(card$code, MIXED_CASE_CODE)
  }
})

test_that("search returns the stored spelling for every row", {
  skip_without_shipped_registry()
  codes <- unicefSearch()$code

  expect_setequal(codes, names(card_ns(".card_registry")()))
  expect_true(MIXED_CASE_CODE %in% codes)
})


# --- a SUPPLIED filter that normalises to nothing matches ZERO rows -----------
#
# The locked rule, uniform over every filter and every language. Two bugs of
# the same family: has() read element 1 only, so flags = c("", "sowc") dropped
# the filter and returned all 738 rows instead of 101; and a whitespace-only
# value normalised to "" and then matched everything.

test_that("an empty first element never drops a vector filter", {
  skip_without_shipped_registry()
  sowc <- nrow(unicefSearch(flags = "sowc"))

  expect_gt(sowc, 0)
  expect_equal(nrow(unicefSearch(flags = c("", "sowc"))), sowc)
  expect_equal(nrow(unicefSearch(flags = c(NA, "sowc"))), sowc)
})

test_that("a whitespace-only filter matches nothing, for every filter", {
  skip_without_shipped_registry()

  expect_equal(nrow(unicefSearch(sector = "   ")), 0)
  expect_equal(nrow(unicefSearch(custodian = "  ")), 0)
  expect_equal(nrow(unicefSearch(tag = " ")), 0)
  expect_equal(nrow(unicefSearch(type = "  ")), 0)
  expect_equal(nrow(unicefSearch(sdg = "  ")), 0)
  expect_warning(empty_flags <- unicefSearch(flags = "  "), NA)
  expect_equal(nrow(empty_flags), 0)
  expect_equal(nrow(unicefSearch(dataflow = "  ")), 0)

  # AND-composition is not poisoned by one empty-normalising filter
  expect_equal(nrow(unicefSearch(sector = "   ", flags = "sdg")), 0)
})

test_that("an absent filter is no filter", {
  skip_without_shipped_registry()
  everything <- nrow(unicefSearch())

  expect_equal(nrow(unicefSearch(sector = "")), everything)
  expect_equal(nrow(unicefSearch(custodian = NULL)), everything)
  expect_equal(nrow(unicefSearch(tag = character(0))), everything)
  expect_equal(nrow(unicefSearch(flags = "")), everything)
  expect_equal(nrow(unicefSearch(flags = c("", ""))), everything)
  expect_equal(nrow(unicefSearch(dataflow = "")), everything)
})

test_that("custodian UNAIDS: the first five codes are the case shared with Python and Stata (#345)", {
  skip_without_shipped_registry()
  # Stata kept the first five hits in file order and skipped HVA_EPI_DTH_ANN and
  # HVA_EPI_INF_ANN. The same five are asserted in python/tests/test_indicator_card.py
  # and stata/qa/test_rdm_card.do (TEST 44).
  out <- unicefSearch(custodian = "UNAIDS")
  expect_gt(nrow(out), 5)
  expect_identical(
    head(out$code, 5),
    c("HVA_EPI_DTH_ANN", "HVA_EPI_DTH_ANN_0-19", "HVA_EPI_DTH_ANN_15-24",
      "HVA_EPI_DTH_RT", "HVA_EPI_INF_ANN")
  )
})
