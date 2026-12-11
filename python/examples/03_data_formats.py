# %% [markdown]
# # 03 Data formats
#
# The same data in long and wide layouts, only the latest or most recent values, and every value as the API serves it.

# %%
import pandas as pd

from _helpers import save_csv
from unicefdata import unicefData

pd.set_option("display.width", 120)
pd.set_option("display.max_columns", 12)

countries = ["ALB", "USA", "BRA", "IND", "NGA"]
years = "2015:2024"

# %% [markdown]
# ## Example 1: long (the default)
#
# One row per country and year.

# %%
df = unicefData(
    indicator="CME_MRY0T4",
    countries=countries,
    year=years,
    format="long",
)
print(f"{len(df)} rows, {df['iso3'].nunique()} countries")
print(df[["iso3", "country", "indicator", "period", "value"]].head())
save_csv(df, "03_ex1_long")

# %% [markdown]
# ## Example 2: wide, years as columns
#
# One row per country, one column per year.

# %%
df = unicefData(
    indicator="CME_MRY0T4",
    countries=countries,
    year=years,
    format="wide",
)
print(f"{len(df)} rows, {len(df.columns)} columns")
print(df.columns.tolist())
print(df)
save_csv(df, "03_ex2_wide")

# %% [markdown]
# ## Example 3: wide, indicators as columns
#
# Under-five mortality (CME_MRY0T4) and neonatal mortality (CME_MRM0): one row per country and year, one column per indicator.

# %%
df = unicefData(
    indicator=["CME_MRY0T4", "CME_MRM0"],
    countries=countries,
    year=years,
    format="wide_indicators",
)
print(f"{len(df)} rows, {len(df.columns)} columns")
print(df.columns.tolist())
print(df.head())
save_csv(df, "03_ex3_wide_indicators")

# %% [markdown]
# ## Example 4: latest value per country
#
# The most recent value for each country; the year can differ between countries.

# %%
df = unicefData(
    indicator="CME_MRY0T4",
    countries=countries,
    year=years,
    latest=True,
)
print(f"{len(df)} rows, {df['iso3'].nunique()} countries")
print(df[["iso3", "country", "indicator", "period", "value"]])
save_csv(df, "03_ex4_latest")

# %% [markdown]
# ## Example 5: the three most recent values
#
# The three most recent values for each country.

# %%
df = unicefData(
    indicator="CME_MRY0T4",
    countries=countries,
    year=years,
    mrv=3,
)
print(f"{len(df)} rows, {df['iso3'].nunique()} countries")
print(df[["iso3", "country", "indicator", "period", "value"]])
save_csv(df, "03_ex5_mrv3")

# %% [markdown]
# ## Example 6: the data as served
#
# `raw=True` returns the columns under the names the API serves (`REF_AREA`, `TIME_PERIOD`, `OBS_VALUE`, ...) and applies no default: every sex and every wealth quintile is kept, not only the totals of Example 1. The countries and years still apply.

# %%
df = unicefData(
    indicator="CME_MRY0T4",
    countries=countries,
    year=years,
    raw=True,
)
print(f"{len(df)} rows, {len(df.columns)} columns")
print(df.columns.tolist())
print(df.groupby(["SEX", "WEALTH_QUINTILE"]).size().to_string())
save_csv(df, "03_ex6_raw")

# %% [markdown]
# ## Example 7: every value, standard names
#
# The same rows under the standard column names: pass `"ALL"` for each dimension. (Stata has a `nofilter` option for this; Python and R do not.)

# %%
df = unicefData(
    indicator="CME_MRY0T4",
    countries=countries,
    year=years,
    sex="ALL",
    wealth="ALL",
)
print(f"{len(df)} rows, {len(df.columns)} columns")
print(df.groupby(["sex", "wealth_quintile"]).size().to_string())
save_csv(df, "03_ex7_every_value")
