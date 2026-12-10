# %% [markdown]
# # 07 Country aggregates
#
# Regional and other aggregates: their members, and a published aggregate set against its members.

# %%
import pandas as pd

from _helpers import save_csv
from unicefdata import (
    aggregate_members,
    country_aggregates,
    list_aggregates,
    unicefData,
)

pd.set_option("display.width", 120)
pd.set_option("display.max_columns", 12)
pd.set_option("display.max_colwidth", 50)

# %% [markdown]
# ## Example 1: members of an aggregate
#
# The member countries of UNICEF_WCA (West and Central Africa).

# %%
wca = aggregate_members("UNICEF_WCA")
print(f"{len(wca)} members: {' '.join(wca)}")
save_csv(pd.DataFrame({"iso3": wca}), "07_ex1_members")

# %% [markdown]
# ## Example 2: the aggregates a country belongs to
#
# Every aggregate Nigeria (NGA) belongs to, across agencies.

# %%
nga = country_aggregates("NGA")
print(f"{len(nga)} aggregates")
print(nga[["code", "agency", "type", "label"]].to_string(index=False))
save_csv(nga, "07_ex2_nga_aggregates")

# %% [markdown]
# ## Example 3: list aggregates
#
# The UNICEF reporting regions (agency UNICEF, type UNICEF_REP_REG_GLOBAL).

# %%
regions = list_aggregates(agency="UNICEF", agg_type="UNICEF_REP_REG_GLOBAL")
print(f"{len(regions)} aggregates")
print(regions[["code", "label", "parent", "n_members"]].to_string(index=False))
save_csv(regions, "07_ex3_list")

# %% [markdown]
# ## Example 4: countries and an aggregate, with metadata
#
# Under-five mortality in 2023 for Antigua and Barbuda, Brazil, Djibouti and UNICEF_SSA, with the region, programme region, income group and SIDS flag.

# %%
df = unicefData(
    indicator="CME_MRY0T4",
    countries=["ATG", "BRA", "DJI", "UNICEF_SSA"],
    year=2023,
    add_metadata=["region", "programme_region", "income_group", "sids"],
)
print(f"{len(df)} rows")
print(df[["iso3", "geo_type", "value", "region", "region_code",
          "programme_region", "income_group", "sids"]].to_string(index=False))
save_csv(df, "07_ex4_metadata")

# %% [markdown]
# ## Example 5: published aggregate against its members
#
# Under-five mortality in 2023 for UNICEF_WCA and its members: the published value and the unweighted mean of the members.

# %%
df = unicefData(
    indicator="CME_MRY0T4",
    countries=["UNICEF_WCA"] + wca,
    year=2023,
)
published = df.loc[df["iso3"] == "UNICEF_WCA", "value"].iloc[0]
members = df[df["iso3"].isin(wca)]
print(f"{len(df)} rows")
print(f"Published value for UNICEF_WCA:   {published:.1f}")
print(f"Unweighted mean of the members:  {members['value'].mean():.1f} "
      f"({members['value'].notna().sum()} of {len(wca)} members have a value)")
save_csv(df, "07_ex5_wca")

# %% [markdown]
# The published value is weighted by live births, so it differs from the unweighted mean.
