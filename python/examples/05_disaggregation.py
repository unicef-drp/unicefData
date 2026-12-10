# %% [markdown]
# # 05 Disaggregation
#
# Break an indicator down by sex, wealth quintile, residence, education level and disability, one dimension or several at once, and see what the defaults leave out.

# %%
import pandas as pd

from _helpers import save_csv
from unicefdata import unicefData

pd.set_option("display.width", 120)
pd.set_option("display.max_columns", 12)

years = "2015:2024"

# %% [markdown]
# ## Example 1: by sex
#
# Under-five mortality (CME_MRY0T4) for boys and girls in Albania, the United States and Brazil.

# %%
df = unicefData(
    indicator="CME_MRY0T4",
    countries=["ALB", "USA", "BRA"],
    year=years,
    sex=["M", "F"],
)
print(f"{len(df)} rows, {df['iso3'].nunique()} countries")
print(df.groupby(["iso3", "sex"]).size().to_string())
print(df[["iso3", "period", "sex", "value"]].head())
save_csv(df, "05_ex1_by_sex")

# %% [markdown]
# ## Example 2: by wealth quintile
#
# Stunting from household surveys (NT_ANT_HAZ_NE2) in the poorest (Q1) and richest (Q5) quintiles in India, Nigeria and Ethiopia.

# %%
df = unicefData(
    indicator="NT_ANT_HAZ_NE2",
    countries=["IND", "NGA", "ETH"],
    year=years,
    wealth=["Q1", "Q5"],
)
print(f"{len(df)} rows, {df['iso3'].nunique()} countries")
print(df.groupby(["iso3", "wealth_quintile"]).size().to_string())
print(df[["iso3", "period", "wealth_quintile", "value"]].head())
save_csv(df, "05_ex2_by_wealth")

# %% [markdown]
# ## Example 3: by residence
#
# Stunting from household surveys in urban (U) and rural (R) areas of the same countries.

# %%
df = unicefData(
    indicator="NT_ANT_HAZ_NE2",
    countries=["IND", "NGA", "ETH"],
    year=years,
    residence=["U", "R"],
)
print(f"{len(df)} rows, {df['iso3'].nunique()} countries")
print(df.groupby(["iso3", "residence"]).size().to_string())
print(df[["iso3", "period", "residence", "value"]].head())
save_csv(df, "05_ex3_by_residence")

# %% [markdown]
# ## Example 4: two dimensions at once
#
# Survey stunting by residence and wealth quintile together: urban and rural children in the poorest and richest quintiles.

# %%
df = unicefData(
    indicator="NT_ANT_HAZ_NE2",
    countries=["IND", "NGA", "ETH"],
    year=years,
    residence=["U", "R"],
    wealth=["Q1", "Q5"],
)
print(f"{len(df)} rows, {df['iso3'].nunique()} countries")
print(df.groupby(["residence", "wealth_quintile"]).size().to_string())
print(df[["iso3", "period", "residence", "wealth_quintile", "value"]].head())
save_csv(df, "05_ex4_residence_wealth")

# %% [markdown]
# ## Example 5: every value with ALL
#
# `ALL` keeps every value of a dimension: under-five mortality in Brazil for both sexes and the total.

# %%
df = unicefData(indicator="CME_MRY0T4", countries=["BRA"], year=years, sex="ALL")
print(f"{len(df)} rows")
print(df.groupby("sex").size().to_string())
save_csv(df, "05_ex5_all_sex")

# %% [markdown]
# ## Example 6: what the defaults leave out
#
# School attendance by functional difficulty (FD_ANAR) in Bangladesh, Cuba and Argentina, with no selection. This indicator has no total for education level or disability, so the defaults keep every education level and take persons without disabilities (PD); the note names the values left out.

# %%
df = unicefData(indicator="FD_ANAR", countries=["BGD", "CUB", "ARG"], year=years)
print(f"{len(df)} rows")
print(df.groupby(["education_level", "disability_status"]).size().to_string())
save_csv(df, "05_ex6_defaults")

# %% [markdown]
# ## Example 7: education level and disability
#
# Attendance at primary level (ISCED11_1) for children without (PD) and with (PWD) functional difficulties.

# %%
df = unicefData(
    indicator="FD_ANAR",
    countries=["BGD", "CUB", "ARG"],
    year=years,
    education_level="ISCED11_1",
    disability=["PD", "PWD"],
)
print(f"{len(df)} rows")
print(df[["iso3", "period", "education_level", "disability_status", "value"]].to_string(index=False))
save_csv(df, "05_ex7_disability")
