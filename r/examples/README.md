# unicefData examples (R)

[unicefData README](../../README.md) · The same examples in **R** · [Python](../../python/examples/) · [Stata](../../stata/examples/)

Eleven short scripts that show how to use the `unicefData` R package: fetching
indicators, finding them, reshaping the result, adding metadata, asking for
disaggregations, the dataflow fallback, country aggregates, figures, errors
and empty results, and what a result carries. Each script is rendered to a Markdown page that shows every command, its output and
its figures, so you can read what the code does without running it.

Python and Stata have the same examples, with the same calls, indicators,
countries, years and headings: see [`python/examples/`](../../python/examples/)
and [`stata/examples/`](../../stata/examples/). The shared definition is
[`docs/EXAMPLES.md`](../../docs/EXAMPLES.md).

| | Script | Rendered page | What it shows |
|---|---|---|---|
| 00 | [`00_quick_start.R`](00_quick_start.R) | [page](output/00_quick_start.md) | One indicator, several indicators, every country |
| 01 | [`01_indicator_discovery.R`](01_indicator_discovery.R) | [page](output/01_indicator_discovery.md) | Dataflows, searching indicators, filters by SDG target, sector, custodian and tag, one indicator's details and full record |
| 02 | [`02_sdg_indicators.R`](02_sdg_indicators.R) | [page](output/02_sdg_indicators.md) | Indicators for five SDG targets |
| 03 | [`03_data_formats.R`](03_data_formats.R) | [page](output/03_data_formats.md) | Long, wide, wide by indicator, latest value, most recent values, raw |
| 04 | [`04_metadata_options.R`](04_metadata_options.R) | [page](output/04_metadata_options.md) | Adding region, income group, indicator name; simplify |
| 05 | [`05_disaggregation.R`](05_disaggregation.R) | [page](output/05_disaggregation.md) | By sex, wealth quintile, residence, education level, disability; two at once; what the defaults leave out |
| 06 | [`06_fallback.R`](06_fallback.R) | [page](output/06_fallback.md) | Finding the dataflow that holds an indicator |
| 07 | [`07_country_aggregates.R`](07_country_aggregates.R) | [page](output/07_country_aggregates.md) | Members of aggregates, a country's aggregates, aggregate against members |
| 08 | [`08_figures.R`](08_figures.R) | [page](output/08_figures.md) | A time series, a bar chart and a scatter plot |
| 09 | [`09_errors_empty.R`](09_errors_empty.R) | [page](output/09_errors_empty.md) | An indicator no dataflow serves, and empty results with their status |
| 10 | [`10_result_contents.R`](10_result_contents.R) | [page](output/10_result_contents.md) | The columns, where the data came from, the reference metadata attached |

## Running a script

The scripts call the live UNICEF Data Warehouse API. Run them from this folder,
`r/examples/`:

```r
setwd("r/examples")        # from the repository root
source("00_quick_start.R")
```

Each script starts with `source("_setup.R")`, which loads the package from this
repository with `pkgload::load_all()` (never a copy installed elsewhere) and
defines `save_csv(df, name)`. `save_csv()` writes the data behind each step to
`validation/data/r/<name>.csv` (not committed), where
`scripts/compare_examples.py` checks that R, Python and Stata return the same
rows and values. You need `pkgload` and the packages listed under `Imports` in
`r/DESCRIPTION`.

The calls themselves are plain `unicefData()` calls, for example:

```r
df <- unicefData(indicator = "CME_MRY0T4", countries = c("ALB", "USA", "BRA"), year = "2015:2023")
df <- unicefData(indicator = c("CME_MRY0T4", "CME_MRM0"), countries = "ALB", format = "wide_indicators")
df <- unicefData(indicator = "CME_MRY0T4", countries = "ALB", latest = TRUE, add_metadata = c("region", "income_group"))
```

## Rendering the pages

From the repository root:

```sh
Rscript --no-init-file r/examples/render.R          # all the examples
Rscript --no-init-file r/examples/render.R 03 08    # only 03 and 08
```

`render.R` needs `knitr` as well. It spins each script with `knitr::spin` (the
`#'` lines become the prose) into `output/NN_name.md`, with code in `r` blocks
and output in `text` blocks; `08_figures.R` writes its PNGs to
`output/figures/` with base R graphics. A step that fails shows its error in
the page, and `render.R` then exits with status 1. The rendered pages and
figures are committed; re-render them after changing a script.
