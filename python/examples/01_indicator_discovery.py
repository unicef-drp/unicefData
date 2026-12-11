# %% [markdown]
# # 01 Indicator discovery
#
# Find dataflows and indicators, filter them by SDG target, sector, custodian or tag, and look up what an indicator measures.

# %%
import pandas as pd

import _helpers  # noqa: F401  (this repository's package; no CSVs in this example)
from unicefdata import (
    describe_indicator,
    get_indicator_info,
    list_dataflows,
    list_indicators,
    search_indicators,
)

pd.set_option("display.width", 120)
pd.set_option("display.max_columns", 10)
pd.set_option("display.max_colwidth", 60)

# %% [markdown]
# ## Example 1: the dataflows
#
# Every dataflow the warehouse serves.

# %%
flows = list_dataflows()
print(f"{len(flows)} dataflows")
print(flows.to_string(index=False))

# %% [markdown]
# ## Example 2: search by keyword
#
# The first five indicators that mention "mortality".

# %%
search_indicators("mortality", limit=5)

# %% [markdown]
# ## Example 3: search within a dataflow
#
# Indicators in the NUTRITION dataflow that mention "stunting"; the first five.

# %%
search_indicators("stunting", dataflow="NUTRITION", limit=5)

# %% [markdown]
# ## Example 4: the indicators of a dataflow
#
# Every indicator in the CME (child mortality estimates) dataflow.

# %%
cme = list_indicators(dataflow="CME")
print(f"{len(cme)} indicators")
for code, meta in cme.items():
    print(f"{code:16} {meta.get('name', '')}")

# %% [markdown]
# ## Example 5: one indicator
#
# What the package knows about CME_MRY0T4.

# %%
info = get_indicator_info("CME_MRY0T4")
for key, value in info.items():
    print(f"{key}: {value}")

# %% [markdown]
# ## Example 6: by SDG target
#
# Indicators for SDG target 4.1. The match is on whole levels of the target code: `"4.1"` finds 4.1.1 and its parts, and `"1"` would find Goal 1 but never 16.2.1.

# %%
search_indicators(sdg="4.1")

# %% [markdown]
# ## Example 7: two filters at once
#
# Filters combine: indicators in the Nutrition sector that are also under SDG target 2.2.

# %%
search_indicators(sector="Nutrition", sdg="2.2")

# %% [markdown]
# ## Example 8: by custodian
#
# Indicators whose record names UNAIDS as custodian or co-custodian; the first five.

# %%
search_indicators(custodian="UNAIDS", limit=5)

# %% [markdown]
# ## Example 9: by tag
#
# Indicators tagged "handwashing".

# %%
search_indicators(tag="handwashing")

# %% [markdown]
# ## Example 10: the full record
#
# Example 5 is the short description; `describe_indicator()` prints the full reference record for the indicator, offline, and returns it as a dictionary.

# %%
record = describe_indicator("CME_MRY0T4")
print(f"{len(record)} fields")
