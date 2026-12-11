# =============================================================================
# The data key puts the indicator where the dataflow's schema puts INDICATOR
# (#226). Most dataflows start REF_AREA.INDICATOR and keep the key they had;
# EDUCATION_FLS_SUBNATIONAL, MG_FLOW and HAZARD_* put other dimensions first,
# where the indicator in the second position got a 404. MG_FLOW has no
# REF_AREA: `countries` filters REF_AREA_ORIG, the country of origin.
# Offline: the shipped schemas, and the fetch mocked; no request is made.
# =============================================================================

schema_dir <- function() {
  d <- tryCatch(.find_metadata_dir(), error = function(e) NULL)
  if (is.null(d) || !dir.exists(file.path(d, "dataflows"))) skip("shipped schemas not found")
  file.path(d, "dataflows")
}

schema_ids <- function(flow) {
  dims <- yaml::read_yaml(file.path(schema_dir(), paste0(flow, ".yaml")))$dimensions
  ids <- vapply(dims, function(d) d$id, character(1))
  ids[order(vapply(dims, function(d) as.numeric(d$position), numeric(1)))]
}

# The path .fetch_one_flow requests, with the fetch mocked
fetched_path <- function(code, flow, totals = FALSE) {
  seen <- NULL
  local_mocked_bindings(fetch_sdmx_text = function(url, ...) {
    seen <<- url
    "REF_AREA,INDICATOR,TIME_PERIOD,OBS_VALUE\n"
  })
  .fetch_one_flow(code, flow, verbose = FALSE, totals = totals)
  sub("\\?.*$", "", sub("^.*/rest/data/[^/]+/", "", seen))
}

test_that("every shipped schema: the indicator lands at INDICATOR's position", {
  flows <- sub("\\.yaml$", "", list.files(schema_dir(), pattern = "\\.yaml$"))
  expect_gt(length(flows), 40)
  for (flow in flows) {
    ids <- schema_ids(flow)
    if (!"INDICATOR" %in% ids) next
    layout <- .indicator_key_layout(flow)
    expect_equal(unname(layout[["before"]]), match("INDICATOR", ids) - 1L, info = flow)
    parts <- strsplit(fetched_path("XX_CODE", flow), ".", fixed = TRUE)[[1]]
    expect_equal(match("XX_CODE", parts), match("INDICATOR", ids), info = flow)
  }
})

test_that("REF_AREA.INDICATOR dataflows keep the key they had", {
  expect_equal(fetched_path("CME_MRY0T4", "CME"), ".CME_MRY0T4.")
  expect_equal(fetched_path("CME_MRY0T4", "CME", totals = TRUE), ".CME_MRY0T4._T")
  expect_equal(fetched_path("NT_ANT_HAZ_NE2", "NUTRITION"), ".NT_ANT_HAZ_NE2.")
})

test_that("the two dataflows of #226 put the code third", {
  expect_equal(fetched_path("ED_FLS_NUM_GAP_SEX", "EDUCATION_FLS_SUBNATIONAL"), "..ED_FLS_NUM_GAP_SEX.")
  expect_equal(fetched_path("MG_INTNL_ORIG_DEST", "MG_FLOW"), "..MG_INTNL_ORIG_DEST.")
})

test_that("no schema, or no INDICATOR: the old key", {
  expect_null(.indicator_key_layout("NO_SUCH_FLOW_X"))
  expect_null(.indicator_key_layout("UNICEF_REGIONS_CLASSIFICATION"))
  expect_equal(fetched_path("XX_CODE", "NO_SUCH_FLOW_X"), ".XX_CODE.")
})

test_that("countries filters REF_AREA_ORIG where there is no REF_AREA (MG_FLOW)", {
  expect_equal(.country_column(c("REF_AREA", "REF_AREA_ORIG")), "REF_AREA")
  expect_equal(.country_column(c("REF_AREA_ORIG", "REF_AREA_DEST")), "REF_AREA_ORIG")
  expect_null(.country_column(c("INDICATOR")))
  csv <- paste0("REF_AREA_ORIG,REF_AREA_DEST,INDICATOR,TIME_PERIOD,OBS_VALUE\n",
                "BGD,IND,MG_INTNL_ORIG_DEST,2020,1\n",
                "BGD,ARE,MG_INTNL_ORIG_DEST,2020,2\n",
                "IND,BGD,MG_INTNL_ORIG_DEST,2020,3\n")
  local_mocked_bindings(fetch_sdmx_text = function(url, ...) csv)
  out <- .fetch_one_flow("MG_INTNL_ORIG_DEST", "MG_FLOW", countries = "bgd", verbose = FALSE)
  expect_equal(out$status, "ok")
  expect_equal(out$df$REF_AREA_DEST, c("IND", "ARE"))
  none <- .fetch_one_flow("MG_INTNL_ORIG_DEST", "MG_FLOW", countries = "ZZZ", verbose = FALSE)
  expect_equal(nrow(none$df), 0)
  expect_equal(attr(none$df, "query_status"), "country_not_found")
})

test_that("cleaned MG_FLOW: iso3 is REF_AREA_ORIG", {
  # Live, 6 Dec 2026: countries = "BGD" gave 34,744 rows with iso3 empty
  # (no REF_AREA to rename), and REF_AREA_ORIG was dropped.
  raw <- data.frame(
    REF_AREA_ORIG = c("BGD", "BGD"), REF_AREA_DEST = c("IND", "ARE"),
    INDICATOR = "MG_INTNL_ORIG_DEST", SEX = "_T", AGE = "_T",
    TIME_PERIOD = 2020, OBS_VALUE = c(1, 2), stringsAsFactors = FALSE
  )
  out <- clean_unicef_data(raw)
  expect_equal(nrow(out), 2)
  expect_equal(out$iso3, c("BGD", "BGD"))
  expect_equal(out$country, c("Bangladesh", "Bangladesh"))
  expect_equal(out$REF_AREA_DEST, c("IND", "ARE"))
  expect_false("REF_AREA_ORIG" %in% names(out))
})

test_that("a missing iso3 is not joined to the codelist's missing codes", {
  # The country-name join matched NA to the 43 countrycode entities with no
  # iso3c, so each row with no country came back 43 times (live, 6 Dec 2026:
  # MG_FLOW, BGD, 808 rows -> 34,744).
  nocountry <- data.frame(INDICATOR = "X", TIME_PERIOD = 2020, OBS_VALUE = c(1, 2))
  expect_equal(nrow(clean_unicef_data(nocountry)), 2)
})

test_that("raw = TRUE gives REF_AREA_ORIG back under its served name", {
  df <- data.frame(iso3 = "BGD", indicator = "X", period = 2020, value = 1)
  expect_equal(names(.raw_served_names(df)), c("REF_AREA", "INDICATOR", "TIME_PERIOD", "OBS_VALUE"))
  expect_equal(names(.raw_served_names(df, country = "REF_AREA_ORIG")),
               c("REF_AREA_ORIG", "INDICATOR", "TIME_PERIOD", "OBS_VALUE"))
})


test_that("countries keeps a row whose REF_AREA or REF_AREA_PARENT is asked for", {
  # Live, 6 Dec 2026: countries = "BGD" gave 0 rows for ED_FLS_NUM_GAP_SEX
  # (country_not_found): REF_AREA is the region, REF_AREA_PARENT its country.
  fls <- data.frame(
    REF_AREA = c("BGD_SNG1_10_2019_MICS6", "BGD_SNG1_20_2019_MICS6", "_T", "PAK_SNG1_1_2019_MICS6"),
    REF_AREA_PARENT = c("BGD", "BGD", "PAK", "PAK"), stringsAsFactors = FALSE
  )
  expect_equal(.in_countries(fls, "bgd"), c(TRUE, TRUE, FALSE, FALSE))
  # A national dataflow, where the parent repeats REF_AREA: the same rows as before
  nat <- data.frame(REF_AREA = c("BGD", "IND"), REF_AREA_PARENT = c("BGD", "IND"))
  expect_equal(.in_countries(nat, "BGD"), c(TRUE, FALSE))
  expect_equal(.in_countries(nat["REF_AREA"], "IND"), c(FALSE, TRUE))
  csv <- paste0("REF_AREA,REF_AREA_PARENT,INDICATOR,TIME_PERIOD,OBS_VALUE
",
                "BGD_SNG1_10_2019_MICS6,BGD,ED_FLS_NUM_GAP_SEX,2019,1
",
                "_T,PAK,ED_FLS_NUM_GAP_SEX,2019,3
",
                "PAK_SNG1_1_2019_MICS6,PAK,ED_FLS_NUM_GAP_SEX,2019,4
")
  local_mocked_bindings(fetch_sdmx_text = function(url, ...) csv)
  out <- .fetch_one_flow("ED_FLS_NUM_GAP_SEX", "EDUCATION_FLS_SUBNATIONAL", countries = "PAK", verbose = FALSE)
  expect_equal(out$df$REF_AREA, c("_T", "PAK_SNG1_1_2019_MICS6"))
})
