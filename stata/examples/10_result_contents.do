*' # 10 What a result carries
*'
*' The columns of a result, the record of where it came from, and the indicator reference metadata attached to it.

run _setup.do

local call "indicator(CME_MRY0T4) countries(BRA) year(2020:2023)"

*' ## Example 1: the columns
*'
*' Under-five mortality (CME_MRY0T4) for Brazil, 2020 to 2023. Stata drops the columns that are empty for this result.

unicefdata, `call' clear
display _N " rows, " c(k) " variables"
describe, simple
list in 1, noobs abbreviate(16)
save_csv 10_ex1_columns

*' ## Example 2: where the data came from
*'
*' The result records the package version, when it was retrieved, the dataflow and the call itself, as characteristics of the dataset.

foreach c in version retrieved_at dataflow syntax {
    display "unicefdata_`c': `: char _dta[unicefdata_`c']'"
}

*' ## Example 3: the indicator's reference metadata
*'
*' The reference record of each indicator, from UNICEF's Reference Data Manager (RDM), is attached to the dataset as characteristics.

local fields ""
foreach f in definition sector domain custodian sources sdg_target flags rationale concepts method limitations {
    if (`"`: char _dta[rdm_`f'_CME_MRY0T4]'"' != "") local fields "`fields' `f'"
}
display "fields:`fields'"
display "sector: `: char _dta[rdm_sector_CME_MRY0T4]'"
display "domain: `: char _dta[rdm_domain_CME_MRY0T4]'"

*' ## Example 4: the metadata vintage
*'
*' The vintage the indicator card reports, read without a request: when the shipped indicator registry was last synced with the RDM. The other shipped files carry dates of their own.

quietly unicefdata describe, indicator(CME_MRY0T4) nodownload
display "metadata vintage: `r(metadata_vintage)'"

*' ## Example 5: a dimension the indicator does not have
*'
*' CME_MRY0T4 has no residence dimension, so the selection is ignored, with a warning, and the rows are those of Example 1. Stata has no `residence` variable. The warning also comes back in r(): `r(warning_codes)`, and the code, message and a hint naming what the dataflow serves in `r(warning_1_code)`, `r(warning_1_message)` and `r(warning_1_hint)`.

unicefdata, `call' residence(U) clear
display _N " rows"
display "warning: " r(warning_1_code) " - " r(warning_1_hint)
capture confirm variable residence
display cond(_rc, "no residence variable", "a residence variable")
save_csv 10_ex5_no_residence

*' ## Example 6: a shorter summary
*'
*' `nometadata` prints the summary without the reference-metadata block; the record is still attached.

unicefdata, `call' nometadata clear
display "record attached: " cond(`"`: char _dta[rdm_definition_CME_MRY0T4]'"' != "", "yes", "no")

*' ## Example 7: no reference metadata
*'
*' With `nordmmeta`, neither the block nor the record.

unicefdata, `call' nordmmeta clear
display "record attached: " cond(`"`: char _dta[rdm_definition_CME_MRY0T4]'"' != "", "yes", "no")
