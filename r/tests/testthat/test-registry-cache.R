# The indicator registry reads the copy shipped in inst/ as well as the
# session cache (#301). Before, a new session never looked at the shipped copy:
# it fetched the codelist on first use, and offline the registry was empty.

write_registry <- function(path, codes, last_updated) {
  indicators <- stats::setNames(
    lapply(codes, function(code) list(code = code, name = code)),
    codes
  )
  yaml::write_yaml(
    list(
      metadata = list(last_updated = last_updated,
                      indicator_count = length(codes)),
      indicators = indicators
    ),
    path
  )
  path
}

# Run with a fresh in-memory cache and restore it afterwards
local_fresh_registry <- function(env = parent.frame()) {
  old_data <- .indicator_cache$data
  old_loaded <- .indicator_cache$loaded
  .indicator_cache$data <- NULL
  .indicator_cache$loaded <- FALSE
  withr::defer({
    .indicator_cache$data <- old_data
    .indicator_cache$loaded <- old_loaded
  }, envir = env)
}

stamp <- function(days_ago) {
  format(Sys.time() - days_ago * 86400, "%Y-%m-%dT%H:%M:%S")
}

test_that("the package ships a readable registry copy", {
  path <- .shipped_cache_path()
  expect_true(nzchar(path))
  shipped <- .read_cache_file(path)
  expect_false(is.null(shipped))
  expect_gt(length(shipped$indicators), 500)
})

test_that("with no session cache, .load_cache() returns the shipped copy", {
  dir <- withr::local_tempdir()
  shipped <- write_registry(file.path(dir, "shipped.yaml"), c("AAA", "BBB"), stamp(1))
  local_mocked_bindings(
    .get_cache_path = function() file.path(dir, "missing.yaml"),
    .shipped_cache_path = function() shipped
  )
  cached <- .load_cache()
  expect_equal(cached$path, shipped)
  expect_setequal(names(cached$indicators), c("AAA", "BBB"))
})

test_that(".load_cache() takes the newer of the session cache and the shipped copy", {
  dir <- withr::local_tempdir()
  session <- file.path(dir, "session.yaml")
  shipped <- write_registry(file.path(dir, "shipped.yaml"), c("OLD"), stamp(10))
  local_mocked_bindings(
    .get_cache_path = function() session,
    .shipped_cache_path = function() shipped
  )

  write_registry(session, c("NEW"), stamp(1))
  expect_equal(.load_cache()$path, session)

  write_registry(session, c("NEW"), stamp(20))
  expect_equal(.load_cache()$path, shipped)
})

test_that("a fresh shipped copy is used without fetching", {
  local_fresh_registry()
  dir <- withr::local_tempdir()
  shipped <- write_registry(file.path(dir, "shipped.yaml"), c("AAA", "BBB"), stamp(1))
  fetched <- FALSE
  local_mocked_bindings(
    .get_cache_path = function() file.path(dir, "missing.yaml"),
    .shipped_cache_path = function() shipped,
    .fetch_indicator_codelist = function() {
      fetched <<- TRUE
      stop("no network in this test")
    }
  )
  registry <- .ensure_cache_loaded()
  expect_false(fetched)
  expect_setequal(names(registry), c("AAA", "BBB"))
})

test_that("offline with a stale shipped copy, the registry is the shipped copy, not empty", {
  local_fresh_registry()
  dir <- withr::local_tempdir()
  shipped <- write_registry(file.path(dir, "shipped.yaml"), c("AAA", "BBB"), stamp(90))
  local_mocked_bindings(
    .get_cache_path = function() file.path(dir, "missing.yaml"),
    .shipped_cache_path = function() shipped,
    .fetch_indicator_codelist = function() stop("no network in this test")
  )
  expect_warning(registry <- .ensure_cache_loaded(), "stale cache")
  expect_setequal(names(registry), c("AAA", "BBB"))
})

test_that("the codelist parser keeps the English name when another language comes first", {
  xml <- paste0(
    '<?xml version="1.0" encoding="UTF-8"?>',
    '<m:Structure xmlns:m="http://www.sdmx.org/resources/sdmxml/schemas/v2_1/message"',
    ' xmlns:str="http://www.sdmx.org/resources/sdmxml/schemas/v2_1/structure"',
    ' xmlns:com="http://www.sdmx.org/resources/sdmxml/schemas/v2_1/common">',
    '<m:Structures><str:Codelists><str:Codelist id="CL_UNICEF_INDICATOR">',
    '<str:Code id="MULTI">',
    '<com:Name xml:lang="es">Tasa anual</com:Name>',
    '<com:Name xml:lang="en">Annual rate</com:Name>',
    '<com:Description xml:lang="ar">desc-ar</com:Description>',
    '<com:Description xml:lang="en">desc-en</com:Description>',
    '</str:Code>',
    '<str:Code id="ONLYES"><com:Name xml:lang="es">Solo</com:Name></str:Code>',
    '</str:Codelist></str:Codelists></m:Structures></m:Structure>'
  )
  parsed <- .parse_codelist_xml(xml)
  expect_equal(parsed$MULTI$name, "Annual rate")
  expect_equal(parsed$MULTI$description, "desc-en")
  expect_equal(parsed$ONLYES$name, "Solo")
  expect_equal(parsed$ONLYES$description, "")
})

test_that("get_cache_info() reports which file was loaded", {
  dir <- withr::local_tempdir()
  shipped <- write_registry(file.path(dir, "shipped.yaml"), c("AAA"), stamp(1))
  local_mocked_bindings(
    .get_cache_path = function() file.path(dir, "missing.yaml"),
    .shipped_cache_path = function() shipped
  )
  info <- get_cache_info()
  expect_equal(info$loaded_from, shipped)
  expect_false(info$exists)
})
