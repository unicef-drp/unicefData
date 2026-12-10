# =============================================================================
# rdm_record.R - raw RDM record download (export path A, "what RDM says")
# =============================================================================
#
# The roadmap locks TWO export paths and warns not to conflate them
# (internal/RDM_INTEGRATION_ROADMAP.md, "Two distinct export paths"):
#
#   A  the record RDM SERVES, verbatim - every attribute, all nested objects,
#      unnormalised. Live, needs the network. The audit/provenance artifact:
#      diff it against upstream, hand it to a partner.
#         unicefRdmRecord()  /  unicefdata rdmrecord  /  rdm_record()
#   B  the ASSEMBLED indicator card - normalised, cross-language identical,
#      vintage-stamped, offline. The reproducible analysis artifact and the
#      factsheet's input.
#         unicefDescribe(file=)  /  unicefdata describe, saving()
#
# JSON is written byte-for-byte as the API served it (no re-serialisation), so
# the file is exactly what a reviewer would get from curl. YAML is produced by
# converting that JSON LOCALLY - the API has no YAML representation - with
# SINGLE-LINE SCALARS only, so Stata's line-oriented Mata YAML reader can
# consume the output: multi-line text becomes a double-quoted scalar with \n
# escapes, never a block scalar. Python (rdm_record.json_to_yaml) and Mata
# (_unicef_rdmrec_yaml) implement the same converter shape.
# =============================================================================

# One record per helix code; the code route also serves UNPUBLISHED indicators,
# which is why reference-only codes can be exported at all.
RDM_RECORD_URL <- "https://rdmapi.unicef.org/api/indicators/%s"


#' One YAML scalar on one physical line
#'
#' Strings are always double-quoted and escaped (backslash, quote, and the
#' control characters as \\n / \\r / \\t): quoting unconditionally is what keeps
#' a value that merely looks like a number, a date or `null` from changing type
#' on the way back in.
#' @keywords internal
.rdm_yaml_scalar <- function(value) {
  if (is.null(value) || length(value) == 0L) return("null")
  value <- value[[1]]
  if (is.null(value) || (length(value) == 1L && is.na(value))) return("null")
  if (is.logical(value)) return(if (isTRUE(value)) "true" else "false")
  if (is.numeric(value)) {
    return(format(value, scientific = FALSE, trim = TRUE))
  }
  text <- as.character(value)
  text <- gsub("\\", "\\\\", text, fixed = TRUE)
  text <- gsub('"', '\\"', text, fixed = TRUE)
  text <- gsub("\r", "\\r", text, fixed = TRUE)
  text <- gsub("\n", "\\n", text, fixed = TRUE)
  text <- gsub("\t", "\\t", text, fixed = TRUE)
  paste0('"', text, '"')
}

#' Is this value a container that needs its own indented block?
#' @keywords internal
.rdm_yaml_is_block <- function(value) {
  is.list(value) && length(value) > 0L
}

#' Empty containers inline; everything else a single-line scalar
#' @keywords internal
.rdm_yaml_inline <- function(value) {
  if (is.list(value) && length(value) == 0L) {
    return(if (!is.null(names(value))) "{}" else "[]")
  }
  .rdm_yaml_scalar(value)
}

#' Emit one decoded-JSON node as YAML lines with single-line scalars
#' @keywords internal
.rdm_yaml_lines <- function(value, indent = 0L) {
  pad <- strrep(" ", indent)
  if (is.list(value)) {
    if (length(value) == 0L) {
      return(paste0(pad, if (!is.null(names(value))) "{}" else "[]"))
    }
    keys <- names(value)
    if (!is.null(keys) && all(nzchar(keys))) {
      out <- character(0)
      for (key in keys) {
        item <- value[[key]]
        if (.rdm_yaml_is_block(item)) {
          out <- c(out, paste0(pad, key, ":"),
                   .rdm_yaml_lines(item, indent + 2L))
        } else {
          out <- c(out, paste0(pad, key, ": ", .rdm_yaml_inline(item)))
        }
      }
      return(out)
    }
    out <- character(0)
    for (item in value) {
      if (.rdm_yaml_is_block(item)) {
        nested <- .rdm_yaml_lines(item, indent + 2L)
        # "- " takes the place of the first two indent spaces
        out <- c(out, paste0(pad, "- ", trimws(nested[1], "left")), nested[-1])
      } else {
        out <- c(out, paste0(pad, "- ", .rdm_yaml_inline(item)))
      }
    }
    return(out)
  }
  paste0(pad, .rdm_yaml_scalar(value))
}

#' Convert a decoded JSON payload to single-line-scalar YAML text
#'
#' Every scalar occupies exactly one physical line - no block scalars, no
#' folding - which is the contract Stata's Mata YAML reader depends on.
#' @keywords internal
.rdm_json_to_yaml <- function(payload) {
  paste0(paste(.rdm_yaml_lines(payload, 0L), collapse = "\n"), "\n")
}

#' Resolve the export encoding: explicit format wins, else the file extension
#' @keywords internal
.rdm_record_format <- function(file, format = NULL) {
  if (!is.null(format) && nzchar(trimws(as.character(format)[1]))) {
    wanted <- tolower(sub("^\\.", "", trimws(as.character(format)[1])))
    if (wanted %in% c("yaml", "yml")) return("yaml")
    if (identical(wanted, "json")) return("json")
    stop(sprintf("unknown format '%s' (expected 'yaml' or 'json')", wanted),
         call. = FALSE)
  }
  suffix <- tolower(tools::file_ext(file))
  if (suffix %in% c("yaml", "yml")) "yaml" else "json"
}


#' @title Download the raw RDM record for one indicator (export path A)
#' @description
#' Fetches the indicator record the UNICEF Reference Data Manager
#' \emph{serves}, verbatim: every attribute, all nested objects, unnormalised.
#' This is the audit/provenance artifact - compare it against upstream, or hand
#' the raw record to a partner.
#'
#' It is deliberately \strong{not} the package's assembled card: use
#' \code{\link{unicefDescribe}} with \code{file =} for the offline, normalised,
#' cross-language-identical card (export path B). The two answer different
#' questions - "what RDM says" versus "what unicefData knows" - and only this
#' one needs the network.
#'
#' \code{file = "x.json"} writes the API payload byte-for-byte as served;
#' \code{file = "x.yaml"} writes the same record converted \emph{locally} to
#' YAML (the API has no YAML representation), with single-line scalars only, so
#' the Stata reader can consume it. Both carry the same content.
#'
#' The code route also resolves indicators that are \strong{unpublished} in
#' RDM, so reference-only codes such as "SP_QLTY_MNHC" work too.
#'
#' @param code Character. UNICEF indicator (RDM helix) code, e.g. "CME_MRY0T4".
#' @param file Character. Optional destination path. The format follows the
#'   extension; without one, JSON.
#' @param format Character. "json" or "yaml", overriding the extension. An
#'   unrecognised value is an error, never a silent fallback.
#' @param replace Logical. Overwrite an existing file. Without it an existing
#'   path is an error - the same guard Stata's \code{replace} option gives.
#' @param timeout Integer. HTTP timeout in seconds (default 30).
#' @return Invisibly, the decoded record as a nested list.
#' @seealso \code{\link{unicefDescribe}} (export path B, offline card)
#' @examples
#' \dontrun{
#' record <- unicefRdmRecord("CME_MRY0T4")
#' record$indicatorId
#'
#' unicefRdmRecord("CME_MRY0T4", file = "CME_MRY0T4.json")
#' unicefRdmRecord("CME_MRY0T4", file = "CME_MRY0T4.yaml")
#' }
#' @export
unicefRdmRecord <- function(code, file = NULL, format = NULL,
                            replace = FALSE, timeout = 30) {
  if (!is.character(code) || length(code) != 1 || !nzchar(trimws(code))) {
    stop("code must be a single indicator code, e.g. unicefRdmRecord('CME_MRY0T4')",
         call. = FALSE)
  }
  code <- toupper(trimws(code))
  url <- sprintf(RDM_RECORD_URL, code)

  resp <- httr::GET(url, httr::timeout(timeout))
  httr::stop_for_status(resp)
  text <- httr::content(resp, as = "text", encoding = "UTF-8")
  payload <- jsonlite::fromJSON(text, simplifyVector = FALSE)

  if (!is.null(file)) {
    if (file.exists(file) && !isTRUE(replace)) {
      stop(sprintf("%s already exists (pass replace = TRUE to overwrite)", file),
           call. = FALSE)
    }
    dir.create(dirname(file), recursive = TRUE, showWarnings = FALSE)
    body <- if (identical(.rdm_record_format(file, format), "yaml")) {
      .rdm_json_to_yaml(payload)
    } else {
      # Verbatim: the bytes RDM served, so the file is diffable against
      # upstream without a re-serialisation step in between.
      text
    }
    con <- file(file, open = "wb")
    on.exit(close(con), add = TRUE)
    writeBin(charToRaw(body), con)
  }

  invisible(payload)
}
