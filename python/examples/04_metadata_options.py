# %% [markdown]
# # 04 Metadata options
#
# Add region, income group and indicator name columns to the data.

# %%
import pandas as pd

from _helpers import save_csv
from unicefdata import unicefData

pd.set_option("display.width", 120)
pd.set_option("display.max_columns", 12)

countries = ["ALB", "USA", "BRA", "IND", "NGA", "ETH", "CHN"]
years = "2015:2024"

# %% [markdown]
# ## Example 1: add the region
#
# The latest under-five mortality value for each country, with its UNICEF region.

# %%
df = unicefData(
    indicator="CME_MRY0T4",
    countries=countries,
    year=years,
    latest=True,
    add_metadata=["region"],
)
print(f"{len(df)} rows, {df['iso3'].nunique()} countries")
print(df[["iso3", "country", "period", "value", "region"]])
save_csv(df, "04_ex1_region")

# %% [markdown]
# ## Example 2: add the income group
#
# The same data, with the World Bank income group.

# %%
df = unicefData(
    indicator="CME_MRY0T4",
    countries=countries,
    year=years,
    latest=True,
    add_metadata=["income_group"],
)
print(f"{len(df)} rows, {df['iso3'].nunique()} countries")
print(df[["iso3", "country", "period", "value", "income_group"]])
save_csv(df, "04_ex2_income")

# %% [markdown]
# ## Example 3: add the indicator name
#
# Under-five mortality (CME_MRY0T4) and neonatal mortality (CME_MRM0), with the name of each indicator.

# %%
df = unicefData(
    indicator=["CME_MRY0T4", "CME_MRM0"],
    countries=countries,
    year=years,
    latest=True,
    add_metadata=["indicator_name"],
)
print(f"{len(df)} rows, {df['iso3'].nunique()} countries")
print(df[["iso3", "indicator", "indicator_name", "period", "value"]])
save_csv(df, "04_ex3_indicator_name")

# %% [markdown]
# ## Example 4: several at once
#
# The region, the income group and the indicator name together.

# %%
df = unicefData(
    indicator="CME_MRY0T4",
    countries=countries,
    year=years,
    latest=True,
    add_metadata=["region", "income_group", "indicator_name"],
)
print(f"{len(df)} rows, {df['iso3'].nunique()} countries")
print(df[["iso3", "period", "value", "region", "income_group", "indicator_name"]])
save_csv(df, "04_ex4_multiple")

# %% [markdown]
# ## Example 5: essential columns only
#
# Every year from 2015 to 2024, keeping only the essential columns.

# %%
df = unicefData(
    indicator="CME_MRY0T4",
    countries=countries,
    year=years,
    simplify=True,
)
print(f"{len(df)} rows, {df['iso3'].nunique()} countries")
print(df.columns.tolist())
print(df.head())
save_csv(df, "04_ex5_simplify")
