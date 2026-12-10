# list_indicators(dataflow=) and search_indicators(category=) with a cache
# shaped like the real one: the API codelist gives code, name, description
# and parent, never 'category'. Both filters read 'category' alone and so
# returned nothing (found while rendering the shared examples, 5 Dec 2026).

real_like_cache <- function(...) {
  list(
    CME_MRY0T4 = list(code = "CME_MRY0T4", name = "Under-five mortality rate", parent = "CME"),
    CME_MRM0 = list(code = "CME_MRM0", name = "Neonatal mortality rate", parent = "CME"),
    NT_ANT_HAZ_NE2 = list(code = "NT_ANT_HAZ_NE2", name = "Height-for-age <-2 SD (stunting)", parent = "NT"),
    IM_DTP3 = list(code = "IM_DTP3", name = "DTP3 coverage", parent = "IM")
  )
}

test_that("list_indicators(dataflow=) finds indicators when the cache has no category", {
  local_mocked_bindings(.ensure_cache_loaded = real_like_cache)
  result <- list_indicators(dataflow = "CME")
  expect_setequal(names(result), c("CME_MRY0T4", "CME_MRM0"))
  expect_setequal(names(list_indicators(dataflow = "cme")), c("CME_MRY0T4", "CME_MRM0"))
})

test_that("search_indicators(category=) filters and fills the category column", {
  local_mocked_bindings(.ensure_cache_loaded = real_like_cache)
  res <- suppressMessages(search_indicators(category = "NUTRITION", limit = 0))
  expect_equal(res$code, "NT_ANT_HAZ_NE2")
  expect_equal(res$category, "NUTRITION")
  all_rows <- suppressMessages(search_indicators("mortality", limit = 0))
  expect_true(all(nzchar(all_rows$category)))
})

test_that("a cached category does not override the indicator's dataflow", {
  # PT_F_20-24_MRD_U18 is category PT in R's cache; its data are in PT_CM.
  local_mocked_bindings(.ensure_cache_loaded = function(...) list(
    `PT_F_20-24_MRD_U18` = list(code = "PT_F_20-24_MRD_U18", name = "Child marriage", category = "PT")
  ))
  expect_equal(names(list_indicators(dataflow = "PT_CM")), "PT_F_20-24_MRD_U18")
  expect_length(list_indicators(dataflow = "PT"), 0)
})
