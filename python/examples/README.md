# unicefData examples (Python)

[unicefData README](../../README.md) · The same examples in [R](../../r/examples/) · **Python** · [Stata](../../stata/examples/)

Eleven short scripts that show how to use the `unicefdata` Python package: fetching indicators, finding them, reshaping the data, adding metadata, disaggregating, the dataflow fallback, country aggregates, figures, errors and empty results, and what a result carries. Each script is rendered to a Markdown page that shows every command, the output it produced and its figures, so you can read an example without running it.

R and Stata have the same examples, with the same calls, indicators, countries and years: see [r/examples](../../r/examples/) and [stata/examples](../../stata/examples/). [docs/EXAMPLES.md](../../docs/EXAMPLES.md) defines what all three do.

| # | Example | Script | Rendered page |
|---|---|---|---|
| 00 | Quick start | [00_quick_start.py](00_quick_start.py) | [page](output/00_quick_start.md) |
| 01 | Indicator discovery (search, filters, full record) | [01_indicator_discovery.py](01_indicator_discovery.py) | [page](output/01_indicator_discovery.md) |
| 02 | SDG indicators | [02_sdg_indicators.py](02_sdg_indicators.py) | [page](output/02_sdg_indicators.md) |
| 03 | Data formats (long, wide, latest, most recent values, raw) | [03_data_formats.py](03_data_formats.py) | [page](output/03_data_formats.md) |
| 04 | Metadata options (region, income group, indicator name) | [04_metadata_options.py](04_metadata_options.py) | [page](output/04_metadata_options.md) |
| 05 | Disaggregation (sex, wealth, residence, education level, disability, defaults) | [05_disaggregation.py](05_disaggregation.py) | [page](output/05_disaggregation.md) |
| 06 | Dataflow fallback | [06_fallback.py](06_fallback.py) | [page](output/06_fallback.md) |
| 07 | Country aggregates | [07_country_aggregates.py](07_country_aggregates.py) | [page](output/07_country_aggregates.md) |
| 08 | Figures | [08_figures.py](08_figures.py) | [page](output/08_figures.md) |
| 09 | Errors and empty results | [09_errors_empty.py](09_errors_empty.py) | [page](output/09_errors_empty.md) |
| 10 | What a result carries (columns, provenance, reference metadata) | [10_result_contents.py](10_result_contents.py) | [page](output/10_result_contents.md) |

## Rendering the pages

From this folder:

```bash
python render.py          # all the examples
python render.py 03 08    # only examples 03 and 08
```

The renderer runs each script cell by cell (cells start with `# %%`; prose cells with `# %% [markdown]`), using the package in this repository's `python/` folder, and writes `output/NN_name.md`. Figures go to `output/figures/`. The examples call the live UNICEF Data Warehouse API, so rendering needs an internet connection and takes a few minutes. If a cell raises an error, its page shows the traceback and the renderer exits with status 1.

Metadata the package syncs goes to a folder outside the repository (`UNICEF_METADATA_HOME`, set by the renderer and by `_helpers.py`), so rendering changes nothing in the repository except the pages, the figures and the CSVs below.

You can also run a script on its own, from this folder: `python 00_quick_start.py`.

## The data behind each step

Each step saves the data it fetched with `save_csv(df, "<name>")` (from [_helpers.py](_helpers.py)) to `validation/data/python/<name>.csv`. These files are not committed. `python scripts/compare_examples.py`, run from the repository root, checks that R, Python and Stata returned the same rows and values.
