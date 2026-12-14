# Examples: one set, three languages

The R, Python and Stata examples are the same scripts, numbered 00 to 10. Each makes the same calls, with the same indicators, countries and years, and renders to a Markdown page showing every command, its output and its figures. This file is the definition all three follow: change it first, then the three scripts.

## Layout

| What | Python | R | Stata |
|---|---|---|---|
| Scripts | `python/examples/NN_name.py` | `r/examples/NN_name.R` | `stata/examples/NN_name.do` |
| Rendered pages (committed) | `python/examples/output/NN_name.md` | `r/examples/output/NN_name.md` | `stata/examples/output/NN_name.md` |
| Figures (committed) | `python/examples/output/figures/` | `r/examples/output/figures/` | `stata/examples/output/figures/` |
| Data behind each step (not committed) | `validation/data/python/<csv>.csv` | `validation/data/r/<csv>.csv` | `validation/data/stata/<csv>.csv` |
| Renderer | `python python/examples/render.py [NN ...]` | `Rscript r/examples/render.R [NN ...]` | `python stata/examples/render.py --stata PATH [NN ...]` |
| Prose lines in a script | `# %% [markdown]` cell of `# ` lines | `#'` lines (knitr::spin) | `*'` lines (the log converter turns them into prose) |
| Code cells | `# %%` | `#+` (optional) | each command |

`scripts/compare_examples.py` compares the CSVs of the three languages: the same rows and the same values.

Rules for every script:

- It uses the package from this repository (Python: `python/` on `sys.path`; R: `pkgload::load_all("r")`; Stata: installed from `stata/` into a sandbox PLUS folder). Never a copy installed elsewhere.
- It writes nothing inside the repository except its CSVs and figures. Python runs with `UNICEF_METADATA_HOME` pointing outside the repository (dev #233).
- One helper writes each CSV: `save_csv(df, "00_ex1_mortality")` in Python and R, `save_csv 00_ex1_mortality` in Stata. The call stays visible in the page.
- Headings and prose are the same words in all three; the code differs only as the languages do.
- Each page starts with its title, one sentence on what it shows, a line naming the package and language versions it was rendered with, and links to the same page in the other two languages.

## Headings

The same words in all three languages. The page title is `# NN Title`; each step is a `##` heading as named in the tables below ("Example 1: one indicator, three countries", "Figure 1: ...", and so on).

| NN | Page title | The sentence under the title | Step headings not given in the tables |
|---|---|---|---|
| 00 | 00 Quick start | Fetch data with one call: one or several indicators, for the countries and years you choose. | |
| 01 | 01 Indicator discovery | Find dataflows and indicators, filter them by SDG target, sector, custodian or tag, and look up what an indicator measures. | |
| 02 | 02 SDG indicators | Fetch indicators for five Sustainable Development Goals. | |
| 03 | 03 Data formats | The same data in long and wide layouts, only the latest or most recent values, and every value as the API serves it. | |
| 04 | 04 Metadata options | Add region, income group and indicator name columns to the data. | |
| 05 | 05 Disaggregation | Break an indicator down by sex, wealth quintile, residence, education level and disability, one dimension or several at once, and see what the defaults leave out. | |
| 06 | 06 Dataflow fallback | Indicators whose data sit in a dataflow other than the one their prefix suggests are still found. | `## The five tests`, then `## Summary` |
| 07 | 07 Country aggregates | Regional and other aggregates: their members, and a published aggregate set against its members. | |
| 08 | 08 Figures | Three charts drawn from the data: a time series, a bar chart and a scatter plot. | `## Figure 1: under-five mortality over time`, `## Figure 2: the latest value, by income group`, `## Figure 3: neonatal and under-five mortality` |
| 09 | 09 Errors and empty results | What a call returns when it cannot answer: an error for an indicator that no dataflow serves, otherwise an empty result whose status says why. | |
| 10 | 10 What a result carries | The columns of a result, the record of where it came from, and the indicator reference metadata attached to it. | |

Page paths in the output must not show local paths (temporary folders, the user's home): replace them with a placeholder such as `<tempdir>`, so a re-render does not change the page for that reason alone.

## The examples

Years are inclusive ranges: `2015:2024` means 2015 to 2024 (Python `"2015:2024"`, R `"2015:2024"`, Stata `year(2015:2024)`).

### 00 quick start

| Step | Call | CSV |
|---|---|---|
| Example 1: one indicator, three countries | CME_MRY0T4; ALB USA BRA; 2015:2023 | `00_ex1_mortality` |
| Example 2: two indicators | CME_MRM0 and CME_MRY0T4; ALB USA BRA; 2020:2023 | `00_ex2_multiple` |
| Example 3: stunting | NT_ANT_HAZ_NE2_MOD; AFG IND NGA; 2015:2024 | `00_ex3_stunting` |
| Example 4: immunisation | IM_DTP3; NGA KEN ZAF; 2015:2023 | `00_ex4_immunization` |
| Example 5: every country | CME_MRY0T4; all countries; 2020:2024 | `00_ex5_all_countries` |

Each step prints the number of rows and countries and the first rows.

### 01 indicator discovery

No CSVs; the page is the output. All three ask the same questions; the three languages' discovery functions still differ in what they search and print; a common design for all three is in [ARCHITECTURE.md](ARCHITECTURE.md). R's `search_indicators()` has no dataflow or card filters, so Examples 3 and 6 to 9 use `unicefSearch()`; Stata's card filters are in the `unicefdata search` subcommand. The card search is offline.

| Step | Python | R | Stata |
|---|---|---|---|
| Example 1: the dataflows | `list_dataflows()` | `list_dataflows()` | `unicefdata, flows detail` |
| Example 2: search by keyword | `search_indicators("mortality", limit=5)` | `search_indicators("mortality", limit = 5)` | `unicefdata, search(mortality) limit(5)` |
| Example 3: search within a dataflow | `search_indicators("stunting", dataflow="NUTRITION", limit=5)` | `head(unicefSearch("stunting", dataflow = "NUTRITION"), 5)` | `unicefdata, search(stunting) dataflow(NUTRITION) limit(5)` |
| Example 4: the indicators of a dataflow | `list_indicators(dataflow="CME")` | `list_indicators(dataflow = "CME")` | `unicefdata, indicators(CME)` |
| Example 5: one indicator | `get_indicator_info("CME_MRY0T4")` | `get_indicator_info("CME_MRY0T4")` | `unicefdata, info(CME_MRY0T4)` |
| Example 6: by SDG target | `search_indicators(sdg="4.1")` | `unicefSearch(sdg = "4.1")` | `unicefdata search, sdg(4.1)` |
| Example 7: two filters at once | `search_indicators(sector="Nutrition", sdg="2.2")` | `unicefSearch(sector = "Nutrition", sdg = "2.2")` | `unicefdata search, sector(Nutrition) sdg(2.2)` |
| Example 8: by custodian | `search_indicators(custodian="UNAIDS", limit=5)` | `head(unicefSearch(custodian = "UNAIDS"), 5)` | `unicefdata search, custodian(UNAIDS) limit(5)` |
| Example 9: by tag | `search_indicators(tag="handwashing")` | `unicefSearch(tag = "handwashing")` | `unicefdata search, tag(handwashing)` |
| Example 10: the full record | `describe_indicator("CME_MRY0T4")` | `unicefDescribe("CME_MRY0T4")` | `unicefdata describe, indicator(CME_MRY0T4)` |

### 02 SDG indicators

Countries AFG BGD BRA ETH IND NGA PAK; years 2015:2024.

| Step | Indicators | CSV |
|---|---|---|
| Example 1: child mortality (SDG 3.2) | CME_MRY0T4, CME_MRM0 | `02_ex1_child_mortality` |
| Example 2: nutrition (SDG 2.2) | NT_ANT_HAZ_NE2_MOD, NT_ANT_WHZ_NE2, NT_ANT_WHZ_PO2_MOD | `02_ex2_nutrition` |
| Example 3: education completion (SDG 4.1) | ED_CR_L1_UIS_MOD, ED_CR_L2_UIS_MOD, ED_CR_L3_UIS_MOD; dataflow EDUCATION_UIS_SDG | `02_ex3_education` |
| Example 4: child marriage (SDG 5.3) | PT_F_20-24_MRD_U18_TND | `02_ex4_child_marriage` |
| Example 5: water and sanitation (SDG 6) | WS_PPL_W-SM, WS_PPL_S-SM | `02_ex5_wash` |

### 03 data formats

CME_MRY0T4; countries ALB USA BRA IND NGA; years 2015:2024.

| Step | Option | CSV |
|---|---|---|
| Example 1: long (the default) | format long | `03_ex1_long` |
| Example 2: wide, years as columns | format wide | `03_ex2_wide` |
| Example 3: wide, indicators as columns | CME_MRY0T4 and CME_MRM0; format wide_indicators | `03_ex3_wide_indicators` |
| Example 4: latest value per country | latest | `03_ex4_latest` |
| Example 5: the three most recent values | mrv 3 | `03_ex5_mrv3` |
| Example 6: the data as served | raw (column names as served, no default applied) | `03_ex6_raw` |
| Example 7: every value, standard names | Python and R: sex ALL, wealth ALL; Stata: nofilter | `03_ex7_every_value` |

### 04 metadata options

CME_MRY0T4; countries ALB USA BRA IND NGA ETH CHN; years 2015:2024.

| Step | Option | CSV |
|---|---|---|
| Example 1: add the region | latest; add metadata `region` | `04_ex1_region` |
| Example 2: add the income group | latest; add metadata `income_group` | `04_ex2_income` |
| Example 3: add the indicator name | CME_MRY0T4 and CME_MRM0; latest; add metadata `indicator_name` | `04_ex3_indicator_name` |
| Example 4: several at once | latest; add metadata `region`, `income_group`, `indicator_name` | `04_ex4_multiple` |
| Example 5: essential columns only | simplify | `04_ex5_simplify` |

### 05 disaggregation

Years 2015:2024.

| Step | Call | CSV |
|---|---|---|
| Example 1: by sex | CME_MRY0T4; ALB USA BRA; sex M and F | `05_ex1_by_sex` |
| Example 2: by wealth quintile | NT_ANT_HAZ_NE2 (survey stunting); IND NGA ETH; wealth Q1 and Q5 | `05_ex2_by_wealth` |
| Example 3: by residence | NT_ANT_HAZ_NE2 (survey stunting); IND NGA ETH; residence U and R (the codes the API serves) | `05_ex3_by_residence` |
| Example 4: two dimensions at once | NT_ANT_HAZ_NE2; IND NGA ETH; residence U and R, wealth Q1 and Q5 (the API serves residence by quintile for this indicator) | `05_ex4_residence_wealth` |
| Example 5: every value with ALL | CME_MRY0T4; BRA; sex ALL (the total and both sexes) | `05_ex5_all_sex` |
| Example 6: what the defaults leave out | FD_ANAR (attendance by functional difficulty); BGD CUB ARG; no selection. This indicator serves no total for education level or disability, so the defaults keep every education level and take `PD` (persons without disabilities); the note names the values left out | `05_ex6_defaults` |
| Example 7: education level and disability | FD_ANAR; BGD CUB ARG; education level ISCED11_1 (primary), disability PD and PWD | `05_ex7_disability` |

NT_ANT_HAZ_NE2_MOD, the modelled estimate used elsewhere, is served only as totals, so it cannot show a breakdown (checked 5 Dec 2026: 0 rows, "values served: _T").

### 06 dataflow fallback

Years 2015:2024. Each test prints OK (rows), EMPTY (no rows) or FAIL (an error), then one summary line: `n of 5 returned data`. If any test failed (an error, not an empty result), the example then ends with an error, so the page shows it and the renderer exits non-zero.

| Test | Indicator | Countries | CSV |
|---|---|---|---|
| 1 | CME_MRY0T4 | AFG ALB USA | `06_test1_mortality` |
| 2 | NT_ANT_HAZ_NE2_MOD | AFG ALB USA | `06_test2_stunting` |
| 3 | ED_CR_L1_UIS_MOD | AFG ALB USA | `06_test3_education` |
| 4 | PT_F_20-24_MRD_U18_TND | AFG ALB | `06_test4_child_marriage` |
| 5 | PT_F_PS-SX_V_PTNR_12MNTH | AFG ALB | `06_test5_violence` |

### 07 country aggregates

| Step | Call | CSV |
|---|---|---|
| Example 1: members of an aggregate | members of UNICEF_WCA | `07_ex1_members` (one column, `iso3`) |
| Example 2: the aggregates a country belongs to | aggregates of NGA | `07_ex2_nga_aggregates` |
| Example 3: list aggregates | agency UNICEF, type UNICEF_REP_REG_GLOBAL | `07_ex3_list` |
| Example 4: countries and an aggregate, with metadata | CME_MRY0T4; ATG BRA DJI UNICEF_SSA; 2023; add metadata `region`, `programme_region`, `income_group`, `sids` | `07_ex4_metadata` |
| Example 5: published aggregate against its members | CME_MRY0T4; UNICEF_WCA and its members; 2023; print the published value and the unweighted mean of the members | `07_ex5_wca` |

### 08 figures

Same data, same chart, same file name in all three. 1000 x 560 pixels or close to it.

| Figure | Data | Chart | CSV |
|---|---|---|---|
| `fig01_timeseries.png` | CME_MRY0T4; ALB BRA DEU IND NGA USA; 2000:2024 | one line per country; title "Under-5 mortality rate, 2000-2024"; x "Year"; y "Deaths per 1,000 live births" | `08_fig1_timeseries` |
| `fig02_barchart.png` | CME_MRY0T4; ALB BRA CHN DEU ETH IND MEX NGA USA ZAF; 2015:2024; latest; add metadata `income_group` | horizontal bars sorted by value, coloured by income group, value labels with one decimal; title "Under-5 mortality rate, latest year" | `08_fig2_latest` |
| `fig03_scatter.png` | CME_MRM0 and CME_MRY0T4; all countries; 2015:2024; latest; format wide_indicators; add metadata `income_group` | neonatal mortality (x) against under-5 mortality (y), coloured by income group, with a least-squares line; title "Neonatal and under-5 mortality, latest year" | `08_fig3_scatter` |

Income group colours, in every language: Low income `#d7191c`, Lower middle income `#fdae61`, Upper middle income `#abd9e9`, High income `#2c7bb6`, missing `#999999`.

### 09 errors and empty results

One CSV, from the `circa` call in Example 4; otherwise the page is the output. The statuses are those of [QUERY_STATUS_CODES.md](QUERY_STATUS_CODES.md). Each empty-result step prints the number of rows, the status and the message; a step with `diagnose` also prints the years with data and the nearest year.

| Step | Call | What it shows |
|---|---|---|
| Example 1: an indicator no dataflow serves | CME_NOT_AN_INDICATOR; no countries, no years | An error, caught and printed: Python `SDMXNotFoundError` (its message and `tried_fallbacks`), R a condition of class `unicef_not_found` (its message and `tried_dataflows`), Stata return code 677 after `capture noisily` |
| Example 2: a country code that does not exist | CME_MRY0T4; ZZZ; 2020:2023 | 0 rows, status `country_unknown` |
| Example 3: a country with no data for the indicator | NT_ANT_HAZ_NE2; FRA | 0 rows, status `country_not_found` |
| Example 4: a year with no data | NT_ANT_HAZ_NE2; BGD; 2009; diagnose, then the same call with `circa` instead of `diagnose` | 0 rows, status `year_not_found`, with `available_years` and `nearest_year`; then, with `circa`, the observation nearest 2009 and the warning `circa_year_used` (CSV `09_ex4_circa`) |
| Example 5: a year outside the data | CME_MRY0T4; BGD; 2035; diagnose | 0 rows, status `year_beyond_range`, with `available_years` and `nearest_year` |
| Example 6: a code the indicator does not serve | NT_ANT_HAZ_NE2_MOD (served as totals only); IND; 2015:2024; wealth Q1 | 0 rows, status `filtered_to_empty`; the warning lists the values served |
| Example 7: check the rows, not only that the call ran | CME_MRY0T4; ZZZ; 2020:2023 | The defensive pattern: a call that does not fail can still return no data, so test for an error, then for zero rows, and report the status |

The languages differ in how an error reaches the caller (an exception, an R condition, a Stata return code), so each catches it its own way: `try`/`except`, `tryCatch()`, `capture noisily`. The statuses and messages are the same in all three.

### 10 what a result carries

CME_MRY0T4; BRA; 2020:2023. Examples 2 and 3 read the result of Example 1; Example 4 reads the shipped metadata and makes no request.

| Step | Call | What it shows | CSV |
|---|---|---|---|
| Example 1: the columns | the call above | The column names and the first row. Python and R return every column, empty ones included; Stata drops the columns that are empty for this result | `10_ex1_columns` |
| Example 2: where the data came from | (Example 1's result) | What each language records on the result: Python `attrs` `retrieved_at` and `dataflow`, and the package version; R `attr` `retrieved_at`, and the package version; Stata the `_dta` characteristics `unicefdata_version`, `unicefdata_retrieved_at`, `unicefdata_dataflow` and `unicefdata_syntax` (the call itself) | |
| Example 3: the indicator's reference metadata | (Example 1's result) | The RDM record attached per indicator: its fields, the sector and the domain (CME_MRY0T4's record has no custodian). Python `attrs["rdm_metadata"]["CME_MRY0T4"]`, R `attr(df, "rdm_metadata")$CME_MRY0T4`, Stata the characteristics `_dta[rdm_<field>_CME_MRY0T4]` | |
| Example 4: the metadata vintage | the indicator card, offline | The vintage the indicator card reports: when the shipped indicator registry was last synced with the RDM. Python `get_indicator_card()["provenance"]["metadata_vintage"]`, R `unicefCard()$provenance$metadata_vintage`, Stata `unicefdata describe, indicator() nodownload` and `r(metadata_vintage)`. The other shipped files (dataflows, code lists, countries) carry dates of their own; each package's tree records the vintage it was frozen from in `_frozen.yaml` (plan step B2), but the result itself carries no stamp. A synchronization writes new metadata and calls the API, so the examples show the vintage instead of running one | |
| Example 5: a dimension the indicator does not have | the call above, with residence U | A warning that the selection is ignored, and the same rows as Example 1. Python and R keep an empty `residence` column; Stata has none | `10_ex5_no_residence` |
| Example 6: a shorter summary | the call above, with `nometadata` | The printed summary without the reference-metadata block; the record is still attached | |
| Example 7: no reference metadata | the call above, with `rdm_metadata` off (Python `rdm_metadata=False`, R `rdm_metadata = FALSE`, Stata `nordmmeta`) | Neither the printed block nor the attached record | |

Only Stata records the call and the package version on the result itself; none of the three records a metadata vintage there, so Example 4 reads one from the indicator card.
