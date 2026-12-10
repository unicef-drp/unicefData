# %% [markdown]
# # 02 SDG indicators
#
# Fetch indicators for five Sustainable Development Goals.

# %%
import pandas as pd

from _helpers import save_csv
from unicefdata import unicefData

pd.set_option("display.width", 120)
pd.set_option("display.max_columns", 10)

countries = ["AFG", "BGD", "BRA", "ETH", "IND", "NGA", "PAK"]
years = "2015:2024"

# %% [markdown]
# ## Example 1: child mortality (SDG 3.2)
#
# Under-five mortality (CME_MRY0T4) and neonatal mortality (CME_MRM0).

# %%
df = unicefData(
    indicator=["CME_MRY0T4", "CME_MRM0"],
    countries=countries,
    year=years,
)
print(f"{len(df)} rows, {df['iso3'].nunique()} countries")
print(df.groupby("indicator").size().to_string())
print(df[["iso3", "country", "indicator", "period", "value"]].head())
save_csv(df, "02_ex1_child_mortality")

# %% [markdown]
# ## Example 2: nutrition (SDG 2.2)
#
# Stunting (NT_ANT_HAZ_NE2_MOD), wasting (NT_ANT_WHZ_NE2) and overweight (NT_ANT_WHZ_PO2_MOD).

# %%
df = unicefData(
    indicator=["NT_ANT_HAZ_NE2_MOD", "NT_ANT_WHZ_NE2", "NT_ANT_WHZ_PO2_MOD"],
    countries=countries,
    year=years,
)
print(f"{len(df)} rows, {df['iso3'].nunique()} countries")
print(df.groupby("indicator").size().to_string())
print(df[["iso3", "country", "indicator", "period", "value"]].head())
save_csv(df, "02_ex2_nutrition")

# %% [markdown]
# ## Example 3: education completion (SDG 4.1)
#
# Completion rates for primary (ED_CR_L1_UIS_MOD), lower secondary (ED_CR_L2_UIS_MOD) and upper secondary (ED_CR_L3_UIS_MOD) education, from the EDUCATION_UIS_SDG dataflow.

# %%
df = unicefData(
    indicator=["ED_CR_L1_UIS_MOD", "ED_CR_L2_UIS_MOD", "ED_CR_L3_UIS_MOD"],
    countries=countries,
    year=years,
    dataflow="EDUCATION_UIS_SDG",
)
print(f"{len(df)} rows, {df['iso3'].nunique()} countries")
print(df.groupby("indicator").size().to_string())
print(df[["iso3", "country", "indicator", "period", "value"]].head())
save_csv(df, "02_ex3_education")

# %% [markdown]
# ## Example 4: child marriage (SDG 5.3)
#
# Women aged 20 to 24 who were first married or in union before age 18 (PT_F_20-24_MRD_U18_TND).

# %%
df = unicefData(
    indicator="PT_F_20-24_MRD_U18_TND",
    countries=countries,
    year=years,
)
print(f"{len(df)} rows, {df['iso3'].nunique()} countries")
print(df.groupby("indicator").size().to_string())
print(df[["iso3", "country", "indicator", "period", "value"]].head())
save_csv(df, "02_ex4_child_marriage")

# %% [markdown]
# ## Example 5: water and sanitation (SDG 6)
#
# Safely managed drinking water (WS_PPL_W-SM) and safely managed sanitation (WS_PPL_S-SM).

# %%
df = unicefData(
    indicator=["WS_PPL_W-SM", "WS_PPL_S-SM"],
    countries=countries,
    year=years,
)
print(f"{len(df)} rows, {df['iso3'].nunique()} countries")
print(df.groupby("indicator").size().to_string())
print(df[["iso3", "country", "indicator", "period", "value"]].head())
save_csv(df, "02_ex5_wash")
