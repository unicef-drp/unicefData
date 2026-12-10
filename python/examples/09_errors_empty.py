# %% [markdown]
# # 09 Errors and empty results
#
# What a call returns when it cannot answer: an error for an indicator that no dataflow serves, otherwise an empty result whose status says why.

# %%
from _helpers import save_csv
from unicefdata import SDMXNotFoundError, unicefData


def show_status(df):
    """Rows, status and message of a result; the years with data under diagnose."""
    print(f"{len(df)} rows")
    print("status: ", df.attrs.get("query_status"))
    print("message:", df.attrs.get("message"))
    if "available_years" in df.attrs:
        years = df.attrs["available_years"]
        print(f"years with data: {min(years)}-{max(years)} ({len(years)} years); "
              f"nearest: {df.attrs.get('nearest_year')}")


# %% [markdown]
# ## Example 1: an indicator no dataflow serves
#
# An indicator code that no dataflow serves is an error, not an empty result. Python raises `SDMXNotFoundError`; its `tried_fallbacks` lists the dataflows that were tried.

# %%
try:
    df = unicefData(indicator="CME_NOT_AN_INDICATOR")
except SDMXNotFoundError as e:
    print(type(e).__name__)
    print(e)
    print("tried:", e.tried_fallbacks)

# %% [markdown]
# ## Example 2: a country code that does not exist
#
# ZZZ is not in the country list, so the result is empty and its status is `country_unknown`.

# %%
df = unicefData(indicator="CME_MRY0T4", countries=["ZZZ"], year="2020:2023")
show_status(df)

# %% [markdown]
# ## Example 3: a country with no data for the indicator
#
# France is a known country, but household-survey stunting (NT_ANT_HAZ_NE2) has no data for it: status `country_not_found`.

# %%
df = unicefData(indicator="NT_ANT_HAZ_NE2", countries=["FRA"])
show_status(df)

# %% [markdown]
# ## Example 4: a year with no data
#
# Bangladesh has survey stunting for other years, but not for 2009: a gap between survey rounds. With `diagnose`, the result names the years with data and the nearest one.

# %%
df = unicefData(indicator="NT_ANT_HAZ_NE2", countries=["BGD"], year=2009, diagnose=True)
show_status(df)

# %% [markdown]
# To take the nearest year instead, ask for `circa`: it returns, for each country, the observation closest to the year requested.

# %%
df = unicefData(indicator="NT_ANT_HAZ_NE2", countries=["BGD"], year=2009, circa=True)
print(f"{len(df)} rows")
print(df[["iso3", "period", "value"]].to_string(index=False))
save_csv(df, "09_ex4_circa")

# %% [markdown]
# ## Example 5: a year outside the data
#
# 2035 is after the last year with data for Bangladesh: status `year_beyond_range`.

# %%
df = unicefData(indicator="CME_MRY0T4", countries=["BGD"], year=2035, diagnose=True)
show_status(df)

# %% [markdown]
# ## Example 6: a code the indicator does not serve
#
# Modelled stunting (NT_ANT_HAZ_NE2_MOD) is served as totals only, so asking for the poorest quintile (Q1) returns no rows: status `filtered_to_empty`. The warning lists the values served.

# %%
df = unicefData(indicator="NT_ANT_HAZ_NE2_MOD", countries=["IND"], year="2015:2024", wealth="Q1")
show_status(df)

# %% [markdown]
# ## Example 7: check the rows, not only that the call ran
#
# A call that does not fail can still return no data. Test for an error first, then for zero rows, and report the status.

# %%
try:
    df = unicefData(indicator="CME_MRY0T4", countries=["ZZZ"], year="2020:2023")
except SDMXNotFoundError as e:
    print(f"the call failed: {e}")
else:
    if df.empty:
        print(f"no data: {df.attrs.get('query_status')}")
    else:
        print(f"{len(df)} rows")
