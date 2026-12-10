# %% [markdown]
# # 00 Quick start
#
# Fetch data with one call: one or several indicators, for the countries and years you choose.

# %%
import pandas as pd

from _helpers import save_csv
from unicefdata import unicefData

pd.set_option("display.width", 120)
pd.set_option("display.max_columns", 10)

# %% [markdown]
# ## Example 1: one indicator, three countries
#
# Under-five mortality (CME_MRY0T4) for Albania, the United States and Brazil, 2015 to 2023.

# %%
df = unicefData(
    indicator="CME_MRY0T4",
    countries=["ALB", "USA", "BRA"],
    year="2015:2023",
)
print(f"{len(df)} rows, {df['iso3'].nunique()} countries")
print(df[["iso3", "country", "indicator", "period", "value"]].head())
save_csv(df, "00_ex1_mortality")

# %% [markdown]
# ## Example 2: two indicators
#
# Neonatal mortality (CME_MRM0) and under-five mortality (CME_MRY0T4) for the same countries, 2020 to 2023.

# %%
df = unicefData(
    indicator=["CME_MRM0", "CME_MRY0T4"],
    countries=["ALB", "USA", "BRA"],
    year="2020:2023",
)
print(f"{len(df)} rows, {df['iso3'].nunique()} countries")
print(df[["iso3", "country", "indicator", "period", "value"]].head())
save_csv(df, "00_ex2_multiple")

# %% [markdown]
# ## Example 3: stunting
#
# Stunting prevalence among children under five (NT_ANT_HAZ_NE2_MOD) for Afghanistan, India and Nigeria, 2015 to 2024.

# %%
df = unicefData(
    indicator="NT_ANT_HAZ_NE2_MOD",
    countries=["AFG", "IND", "NGA"],
    year="2015:2024",
)
print(f"{len(df)} rows, {df['iso3'].nunique()} countries")
print(df[["iso3", "country", "indicator", "period", "value"]].head())
save_csv(df, "00_ex3_stunting")

# %% [markdown]
# ## Example 4: immunisation
#
# DTP3 immunisation coverage (IM_DTP3) for Nigeria, Kenya and South Africa, 2015 to 2023.

# %%
df = unicefData(
    indicator="IM_DTP3",
    countries=["NGA", "KEN", "ZAF"],
    year="2015:2023",
)
print(f"{len(df)} rows, {df['iso3'].nunique()} countries")
print(df[["iso3", "country", "indicator", "period", "value"]].head())
save_csv(df, "00_ex4_immunization")

# %% [markdown]
# ## Example 5: every country
#
# Under-five mortality for every country, 2020 to 2024: leave the countries out.

# %%
df = unicefData(
    indicator="CME_MRY0T4",
    year="2020:2024",
)
print(f"{len(df)} rows, {df['iso3'].nunique()} countries")
print(df[["iso3", "country", "indicator", "period", "value"]].head())
save_csv(df, "00_ex5_all_countries")
