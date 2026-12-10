# render.R - render the R examples to Markdown pages
#
#   Rscript --no-init-file r/examples/render.R          # all of them
#   Rscript --no-init-file r/examples/render.R 03 08    # only 03 and 08
#
# Each NN_name.R is spun with knitr::spin (the #' lines become the prose) and
# written to r/examples/output/NN_name.md: code in ```r blocks, its output in
# ```text blocks. Figures are written by 08_figures.R itself, into
# output/figures/. A step that fails shows its error in the page; render.R
# then exits with status 1 once every page is written.
#
# Needs knitr, pkgload and the packages in r/DESCRIPTION Imports.

.args_all <- commandArgs(trailingOnly = FALSE)
.file_arg <- grep("^--file=", .args_all, value = TRUE)
examples_dir <- if (length(.file_arg)) {
  dirname(normalizePath(sub("^--file=", "", .file_arg[1]), winslash = "/"))
} else {
  getwd()
}
setwd(examples_dir)

wanted <- commandArgs(trailingOnly = TRUE)
scripts <- sort(list.files(".", pattern = "^[0-9]{2}_.*\\.R$"))
all_stems <- sub("\\.R$", "", scripts)  # every page, for previous / next

# Navigation lines, the same as python/examples/_nav.py writes for Python and
# Stata: titles from the Headings table of docs/EXAMPLES.md; relative links,
# so they work in the dev and the public repository.
nav_titles <- local({
  spec <- readLines(file.path("..", "..", "docs", "EXAMPLES.md"), encoding = "UTF-8")
  rows <- regmatches(spec, regexec("^\\| ([0-9]{2}) \\| ([0-9]{2} [^|]+?) \\|", spec, perl = TRUE))
  rows <- Filter(function(m) length(m) == 3, rows)
  setNames(vapply(rows, `[`, "", 3), vapply(rows, `[`, "", 2))
})
nav_top <- function(stem) {
  langs <- c(r = "R", python = "Python", stata = "Stata")
  across <- vapply(names(langs), function(code) {
    if (code == "r") sprintf("**%s**", langs[[code]])
    else sprintf("[%s](../../../%s/examples/output/%s.md)", langs[[code]], code, stem)
  }, "")
  paste0("[All examples](../README.md) · [unicefData README](../../../README.md) · ",
         "This page in ", paste(across, collapse = " · "))
}
nav_bottom <- function(stem) {
  i <- match(stem, all_stems)
  title <- function(s) { t <- nav_titles[substr(s, 1, 2)]; if (is.na(t)) s else t }
  parts <- character(0)
  if (i > 1) parts <- c(parts, sprintf("[← %s](%s.md)", title(all_stems[i - 1]), all_stems[i - 1]))
  parts <- c(parts, "[All examples](../README.md)")
  if (i < length(all_stems)) parts <- c(parts, sprintf("[%s →](%s.md)", title(all_stems[i + 1]), all_stems[i + 1]))
  paste0("---\n\n", paste(parts, collapse = " · "))
}
if (length(wanted)) {
  unknown <- setdiff(wanted, substr(scripts, 1, 2))
  if (length(unknown)) {
    stop("render.R: no example numbered ", paste(unknown, collapse = ", "),
         call. = FALSE)
  }
  scripts <- scripts[substr(scripts, 1, 2) %in% wanted]
}

dir.create(file.path("output", "figures"), recursive = TRUE, showWarnings = FALSE)

pkg_version <- read.dcf(file.path("..", "DESCRIPTION"), fields = "Version")[1, 1]
r_version <- as.character(getRversion())

# Fenced blocks: ```r for code, ```text for everything the code prints.
# Text blocks close with a marker so that consecutive ones (knitr makes one
# per message) can be merged into a single block after knitting.
TEXT_END <- "```<!--text-end-->"
fence <- function(x, lang) {
  x <- paste(x, collapse = "")
  if (!nzchar(trimws(x))) return("")
  if (!grepl("\n$", x)) x <- paste0(x, "\n")
  close <- if (lang == "text") TEXT_END else "```"
  paste0("\n```", lang, "\n", x, close, "\n")
}

# No local paths in the pages (docs/EXAMPLES.md): R's session temp folder
# becomes <tempdir> and the user's home folder <home>, in either slash style,
# so a re-render does not change a page for that reason alone.
scrub_local_paths <- function(x) {
  sep <- "[\\\\/]"
  # the session temp folder, e.g. C:\Users\me\AppData\Local\Temp\RtmpAbC123
  x <- gsub(paste0("[A-Za-z]:", sep, "[^\\s\"'`<>]*?", sep, "Rtmp[A-Za-z0-9]+"),
            "<tempdir>", x, perl = TRUE)
  x <- gsub("(?<![\\w.:/])/tmp/Rtmp[A-Za-z0-9]+", "<tempdir>", x, perl = TRUE)
  # the home folder: C:\Users\<name>, /Users/<name>, /home/<name>
  x <- gsub(paste0("[A-Za-z]:", sep, "Users", sep, "[^\\\\/\\s\"'`<>]+"),
            "<home>", x, perl = TRUE)
  x <- gsub("(?<![\\w.:/])/(Users|home)/[^/\\s\"'`<>]+", "<home>", x, perl = TRUE)
  x
}

n_errors <- 0L
knitr::render_markdown()
knitr::knit_hooks$set(
  source  = function(x, options) fence(paste0(x, "\n"), "r"),
  output  = function(x, options) fence(x, "text"),
  message = function(x, options) fence(x, "text"),
  warning = function(x, options) fence(x, "text"),
  error   = function(x, options) {
    n_errors <<- n_errors + 1L
    fence(x, "text")
  }
)
knitr::opts_chunk$set(
  error = TRUE,        # a failing step shows its error and the page goes on
  comment = "",        # no "##" in front of output lines
  # figures are written explicitly with png(); knitr keeps no plots of its
  # own, and any it would make go to a temporary folder, not the repository
  fig.keep = "none",
  fig.path = file.path(tempdir(), "knitr-figures", "")
)

failed <- character(0)
for (script in scripts) {
  name <- sub("\\.R$", "", script)
  out <- file.path("output", paste0(name, ".md"))
  cat(sprintf("Rendering %s -> %s\n", script, out))
  errors_before <- n_errors

  # spin(text = ...) returns the R Markdown without writing a file
  rmd <- knitr::spin(text = readLines(script, encoding = "UTF-8"),
                     knit = FALSE, format = "Rmd")
  rmd <- unlist(strsplit(paste(rmd, collapse = "\n"), "\n", fixed = TRUE))

  # Header after the title and the one-sentence summary, i.e. before the
  # first code chunk: versions, and the same page in Python and Stata.
  header <- c(
    sprintf("Rendered with unicefData %s, R %s.", pkg_version, r_version),
    "",
    nav_top(name),
    ""
  )
  first_chunk <- grep("^```\\{r", rmd)[1]
  rmd <- c(rmd[seq_len(first_chunk - 1)], header, rmd[first_chunk:length(rmd)])

  md <- knitr::knit(text = rmd, quiet = TRUE, envir = new.env(parent = globalenv()))
  md <- paste(md, collapse = "\n")
  md <- gsub(paste0(TEXT_END, "\n+```text\n"), "", md)
  md <- gsub(TEXT_END, "```", md, fixed = TRUE)
  md <- gsub("\n{3,}", "\n\n", md)
  md <- scrub_local_paths(md)
  md <- paste0(sub("\\s+$", "", md), "\n\n", nav_bottom(name), "\n")
  writeLines(trimws(md, which = "left"), out, useBytes = TRUE)

  if (n_errors > errors_before) {
    failed <- c(failed, script)
    cat(sprintf("  %d step(s) failed in %s\n", n_errors - errors_before, script))
  }
}

if (length(failed)) {
  cat(sprintf("\n%d example(s) with errors: %s\n", length(failed),
              paste(failed, collapse = ", ")))
  quit(status = 1)
}
cat("\nAll pages rendered without errors.\n")
