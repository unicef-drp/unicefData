# %% [markdown]
# # 10 What a result carries
#
# The columns of a result, the record of where it came from, and the indicator reference metadata attached to it.

# %%
import pandas as pd

import unicefdata
from _helpers import save_csv
from unicefdata import get_indicator_card, unicefData

pd.set_option("display.width", 120)
pd.set_option("display.max_columns", 30)

# %% [markdown]
# ## Example 1: the columns
#
# Under-five mortality (CME_MRY0T4) for Brazil, 2020 to 2023. Python returns every column, the empty ones included.

# %%
df = unicefData(indicator="CME_MRY0T4", countries=["BRA"], year="2020:2023")
print(f"{len(df)} rows, {len(df.columns)} columns")
print(list(df.columns))
print(df.iloc[0].to_string())
save_csv(df, "10_ex1_columns")

# %% [markdown]
# ## Example 2: where the data came from
#
# The result records when it was retrieved and from which dataflow; the package version comes from the package.

# %%
print("retrieved_at:", df.attrs.get("retrieved_at"))
print("dataflow:    ", df.attrs.get("dataflow"))
print("version:     ", unicefdata.__version__)

# %% [markdown]
# ## Example 3: the indicator's reference metadata
#
# The reference record of each indicator, from UNICEF's Reference Data Manager (RDM), is attached to the result.

# %%
rdm = df.attrs["rdm_metadata"]["CME_MRY0T4"]
print(sorted(rdm))
print("sector:", rdm.get("sector"))
print("domain:", rdm.get("domain"))

# %% [markdown]
# ## Example 4: the metadata vintage
#
# The vintage the indicator card reports, read without a request: when the shipped indicator registry was last synced with the RDM. The other shipped files carry dates of their own.

# %%
card = get_indicator_card("CME_MRY0T4")
print("metadata vintage:", card["provenance"]["metadata_vintage"])

# %% [markdown]
# ## Example 5: a dimension the indicator does not have
#
# CME_MRY0T4 has no residence dimension, so the selection is ignored, with a warning, and the rows are those of Example 1. Python keeps an empty `residence` column. The warning also comes back with the result, in `df.attrs["warnings"]`: its code, message and a hint naming what the dataflow serves.

# %%
df = unicefData(indicator="CME_MRY0T4", countries=["BRA"], year="2020:2023", residence="U")
print(f"{len(df)} rows")
w = df.attrs["warnings"][0]
print("warning:", w["code"], "-", w["hint"])
print("residence values:", df["residence"].dropna().unique().tolist())
save_csv(df, "10_ex5_no_residence")

# %% [markdown]
# ## Example 6: a shorter summary
#
# `nometadata` prints the summary without the reference-metadata block; the record is still attached.

# %%
df = unicefData(indicator="CME_MRY0T4", countries=["BRA"], year="2020:2023", nometadata=True)
print("record attached:", "CME_MRY0T4" in df.attrs.get("rdm_metadata", {}))

# %% [markdown]
# ## Example 7: no reference metadata
#
# With `rdm_metadata=False`, neither the block nor the record.

# %%
df = unicefData(indicator="CME_MRY0T4", countries=["BRA"], year="2020:2023", rdm_metadata=False)
print("record attached:", "CME_MRY0T4" in df.attrs.get("rdm_metadata", {}))
