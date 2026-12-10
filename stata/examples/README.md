# unicefData examples (Stata)

[unicefData README](../../README.md) · The same examples in [R](../../r/examples/) · [Python](../../python/examples/) · **Stata**

Eleven short do-files that show how to use the `unicefdata` Stata command: fetching indicators, finding them, reshaping the data, adding metadata, disaggregating, the dataflow fallback, country aggregates, figures, errors and empty results, and what a result carries. Each do-file is rendered to a Markdown page that shows every command, the output it produced and its figures, so you can read an example without running it.

Python and R have the same examples, with the same calls, indicators, countries and years: see [python/examples](../../python/examples/) and [r/examples](../../r/examples/). [docs/EXAMPLES.md](../../docs/EXAMPLES.md) defines what all three do.

| # | Example | Do-file | Rendered page |
|---|---|---|---|
| 00 | Quick start | [00_quick_start.do](00_quick_start.do) | [page](output/00_quick_start.md) |
| 01 | Indicator discovery (search, filters, full record) | [01_indicator_discovery.do](01_indicator_discovery.do) | [page](output/01_indicator_discovery.md) |
| 02 | SDG indicators | [02_sdg_indicators.do](02_sdg_indicators.do) | [page](output/02_sdg_indicators.md) |
| 03 | Data formats (long, wide, latest, most recent values, raw) | [03_data_formats.do](03_data_formats.do) | [page](output/03_data_formats.md) |
| 04 | Metadata options (region, income group, indicator name) | [04_metadata_options.do](04_metadata_options.do) | [page](output/04_metadata_options.md) |
| 05 | Disaggregation (sex, wealth, residence, education level, disability, defaults) | [05_disaggregation.do](05_disaggregation.do) | [page](output/05_disaggregation.md) |
| 06 | Dataflow fallback | [06_fallback.do](06_fallback.do) | [page](output/06_fallback.md) |
| 07 | Country aggregates | [07_country_aggregates.do](07_country_aggregates.do) | [page](output/07_country_aggregates.md) |
| 08 | Figures | [08_figures.do](08_figures.do) | [page](output/08_figures.md) |
| 09 | Errors and empty results | [09_errors_empty.do](09_errors_empty.do) | [page](output/09_errors_empty.md) |
| 10 | What a result carries (columns, provenance, reference metadata) | [10_result_contents.do](10_result_contents.do) | [page](output/10_result_contents.md) |

## Running an example

Start Stata in the repository root, then:

```stata
cd stata/examples
do 00_quick_start.do
```

Each example first runs [_setup.do](_setup.do), which installs `unicefdata` from this repository into a sandbox folder, `stata/examples/_plus` (not committed), so the examples use the code in this checkout and never touch your own installed copy. The sandbox lasts for the Stata session only (`sysdir set PLUS`); start a new session to get your usual PLUS folder back.

## Rendering the pages

From the repository root (or anywhere), with the path to your Stata executable:

```bash
python stata/examples/render.py --stata "C:/Program Files/Stata17/StataMP-64.exe"          # all the examples
python stata/examples/render.py --stata "C:/Program Files/Stata17/StataMP-64.exe" 03 08    # only 03 and 08
```

For each example, `render.py` runs Stata in batch mode from this folder: a small wrapper opens a text log at `output/NN_name.log`, runs the do-file and closes the log. [log2md.py](log2md.py) then turns the log into `output/NN_name.md`: echoed commands become `stata` code blocks, their output `text` blocks, and `*'` comment lines become the page's prose. Figures go to `output/figures/`. The logs are not committed.

Stata's batch mode exits with status 0 even when a do-file fails, so the wrapper writes a marker file only after the example has finished. If an example stops with an error, its page shows the error (`r(...)`) and `render.py` exits with status 1 once all the requested examples have run. The examples call the live UNICEF Data Warehouse API, so rendering needs an internet connection and takes a few minutes.

## The data behind each step

Each step saves the data it fetched with `save_csv <name>` (defined in `_setup.do`) to `validation/data/stata/<name>.csv`. These files are not committed. `python scripts/compare_examples.py`, run from the repository root, checks that R, Python and Stata returned the same rows and values.

## Quick reference

```stata
* One indicator, a few countries, a range of years (inclusive)
unicefdata, indicator(CME_MRY0T4) countries(ALB USA) year(2015:2023) clear

* Several indicators
unicefdata, indicator(CME_MRY0T4 CME_MRM0) countries(ALB) clear

* Latest value per country; the three most recent values
unicefdata, indicator(CME_MRY0T4) countries(ALB) latest clear
unicefdata, indicator(CME_MRY0T4) countries(ALB) mrv(3) clear

* Wide: years as columns
unicefdata, indicator(CME_MRY0T4) countries(ALB USA) year(2015:2024) wide clear

* Wide: indicators as columns
unicefdata, indicator(CME_MRY0T4 CME_MRM0) countries(ALB USA) wide_indicators clear

* Country metadata columns
unicefdata, indicator(CME_MRY0T4) countries(ALB USA) latest addmeta(region income_group) clear

* Disaggregation
unicefdata, indicator(CME_MRY0T4) countries(ALB) sex(M F) clear

* Discovery
unicefdata, flows
unicefdata, search(mortality) limit(5)
unicefdata, indicators(CME)
unicefdata, info(CME_MRY0T4)

* Country aggregates
unicefdata aggregates, members(UNICEF_WCA)
```

Years are given with `year()`: one year (`year(2020)`), an inclusive range (`year(2015:2024)`) or a list (`year(2015,2018,2020)`). There are no `start_year()` or `end_year()` options. The tiered-search demonstration that used to live here is now [stata/tests/run_tier_examples.do](../tests/run_tier_examples.do).
