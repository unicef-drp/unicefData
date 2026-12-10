# %% [markdown]
# # 06 Dataflow fallback
#
# Indicators whose data sit in a dataflow other than the one their prefix suggests are still found.

# %%
import pandas as pd

from _helpers import save_csv
from unicefdata import unicefData

pd.set_option("display.width", 120)
pd.set_option("display.max_columns", 10)

years = "2015:2024"

# %% [markdown]
# ## The five tests
#
# Each test prints OK (rows), EMPTY (no rows) or FAIL (an error).

# %%
tests = [
    ("06_test1_mortality", "CME_MRY0T4", ["AFG", "ALB", "USA"]),
    ("06_test2_stunting", "NT_ANT_HAZ_NE2_MOD", ["AFG", "ALB", "USA"]),
    ("06_test3_education", "ED_CR_L1_UIS_MOD", ["AFG", "ALB", "USA"]),
    ("06_test4_child_marriage", "PT_F_20-24_MRD_U18_TND", ["AFG", "ALB"]),
    ("06_test5_violence", "PT_F_PS-SX_V_PTNR_12MNTH", ["AFG", "ALB"]),
]

results = []
for number, (csv_name, indicator, countries) in enumerate(tests, start=1):
    print(f"\n=== Test {number}: {indicator} ({' '.join(countries)}) ===")
    try:
        df = unicefData(indicator=indicator, countries=countries, year=years)
    except Exception as error:
        print(f"Test {number} {indicator}: FAIL ({type(error).__name__}: {error})")
        results.append("FAIL")
        continue
    if len(df) > 0:
        print(f"Test {number} {indicator}: OK ({len(df)} rows)")
        results.append("OK")
    else:
        print(f"Test {number} {indicator}: EMPTY")
        results.append("EMPTY")
    save_csv(df, csv_name)

# %% [markdown]
# ## Summary

# %%
print(f"{results.count('OK')} of {len(tests)} returned data")

# An error is a failure; an empty result is not. All five tests have
# printed, so the example now stops if any fetch failed.
failed = results.count("FAIL")
if failed:
    raise RuntimeError(f"{failed} of {len(tests)} fetches failed")
