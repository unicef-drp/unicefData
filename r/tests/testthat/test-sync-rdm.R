# R1 pin (alignment plan): sync_rdm() exists, copies the four RDM stores, and
# fails loudly - zero-fetch is an error, partial fetch warns. Fully offline:
# the local-directory source path exercises the copy machinery; the error path
# uses an empty source. Base-R temp dirs only (no withr dependency).

.tmpdir <- function() {
  d <- tempfile("syncrdm")
  dir.create(d)
  d
}

test_that("sync_rdm is exported with the expected surface", {
  expect_true("sync_rdm" %in% getNamespaceExports("unicefData"))
  params <- names(formals(sync_rdm))
  expect_true(all(c("from", "output_dir", "verbose") %in% params))
})

test_that("sync_rdm copies the four stores from a local source", {
  src <- .tmpdir(); dst <- .tmpdir()
  on.exit(unlink(c(src, dst), recursive = TRUE), add = TRUE)
  stores <- c("_unicefdata_indicators.yaml",
              "_unicefdata_indicator_details.yaml",
              "_unicefdata_rdm_vocabulary.yaml",
              "_unicefdata_rdm_reference_only.yaml")
  for (f in stores) writeLines(sprintf("stub: %s", f), file.path(src, f))

  res <- sync_rdm(from = src, output_dir = dst, verbose = FALSE)
  expect_identical(res$installed, 4L)
  expect_identical(res$failed, 0L)
  for (f in stores) expect_true(file.exists(file.path(dst, f)))
})

test_that("sync_rdm warns on a partial fetch and errors on zero-fetch", {
  src <- .tmpdir(); dst <- .tmpdir(); empty <- .tmpdir()
  on.exit(unlink(c(src, dst, empty), recursive = TRUE), add = TRUE)
  writeLines("stub", file.path(src, "_unicefdata_indicators.yaml"))

  expect_warning(
    res <- sync_rdm(from = src, output_dir = dst, verbose = FALSE),
    "3 store\\(s\\) not fetched"
  )
  expect_identical(res$installed, 1L)

  expect_error(
    sync_rdm(from = empty, output_dir = dst, verbose = FALSE),
    "none of the 4 RDM stores"
  )
})

test_that("sync_rdm fails fast on a mistyped source instead of treating it as a URL", {
  dst <- .tmpdir()
  on.exit(unlink(dst, recursive = TRUE), add = TRUE)
  expect_error(
    sync_rdm(from = "C:/no/such/dir-typo", output_dir = dst, verbose = FALSE),
    "neither an existing directory nor an http"
  )
})
