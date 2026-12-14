#' # 10 What a result carries
#'
#' The columns of a result, the record of where it came from, and the indicator reference metadata attached to it.

source("_setup.R")

#' ## Example 1: the columns
#'
#' Under-five mortality (CME_MRY0T4) for Brazil, 2020 to 2023. R returns every column, the empty ones included.

df <- unicefData(indicator = "CME_MRY0T4", countries = "BRA", year = "2020:2023")
cat(nrow(df), "rows,", ncol(df), "columns\n")
names(df)
str(as.list(df[1, ]), give.attr = FALSE)
save_csv(df, "10_ex1_columns")

#' ## Example 2: where the data came from
#'
#' The result records when it was retrieved; the package version comes from the package.

cat("retrieved_at:", attr(df, "retrieved_at"), "\n")
cat("version:     ", getNamespaceVersion("unicefData"), "\n")

#' ## Example 3: the indicator's reference metadata
#'
#' The reference record of each indicator, from UNICEF's Reference Data Manager (RDM), is attached to the result.

rdm <- attr(df, "rdm_metadata")[["CME_MRY0T4"]]
sort(names(rdm))
cat("sector:", rdm$sector, "\n")
cat("domain:", rdm$domain, "\n")

#' ## Example 4: the metadata vintage
#'
#' The vintage the indicator card reports, read without a request: when the shipped indicator registry was last synced with the RDM. The other shipped files carry dates of their own.

card <- unicefCard("CME_MRY0T4")
cat("metadata vintage:", card$provenance$metadata_vintage, "\n")

#' ## Example 5: a dimension the indicator does not have
#'
#' CME_MRY0T4 has no residence dimension, so the selection is ignored, with a warning, and the rows are those of Example 1. R keeps an empty `residence` column. The warning also comes back with the result, in `attr(df, "warnings")`: its code, message and a hint naming what the dataflow serves.

df <- unicefData(indicator = "CME_MRY0T4", countries = "BRA", year = "2020:2023", residence = "U")
cat(nrow(df), "rows\n")
w <- attr(df, "warnings")
cat("warning:", w$code[1], "-", w$hint[1], "\n")
cat("residence values:", unique(stats::na.omit(df$residence)), "\n")
save_csv(df, "10_ex5_no_residence")

#' ## Example 6: a shorter summary
#'
#' `nometadata` prints the summary without the reference-metadata block; the record is still attached.

df <- unicefData(indicator = "CME_MRY0T4", countries = "BRA", year = "2020:2023", nometadata = TRUE)
cat("record attached:", "CME_MRY0T4" %in% names(attr(df, "rdm_metadata")), "\n")

#' ## Example 7: no reference metadata
#'
#' With `rdm_metadata = FALSE`, neither the block nor the record.

df <- unicefData(indicator = "CME_MRY0T4", countries = "BRA", year = "2020:2023", rdm_metadata = FALSE)
cat("record attached:", "CME_MRY0T4" %in% names(attr(df, "rdm_metadata")), "\n")
