# %% [markdown]
# # 08 Figures
#
# Three charts drawn from the data: a time series, a bar chart and a scatter plot.

# %%
from pathlib import Path

import matplotlib.pyplot as plt
import numpy as np
import pandas as pd

from _helpers import save_csv
from unicefdata import unicefData

pd.set_option("display.width", 120)
pd.set_option("display.max_columns", 12)

figures = Path("output/figures")
figures.mkdir(parents=True, exist_ok=True)

income_colours = {
    "Low income": "#d7191c",
    "Lower middle income": "#fdae61",
    "Upper middle income": "#abd9e9",
    "High income": "#2c7bb6",
}
missing_colour = "#999999"

# %% [markdown]
# ## Figure 1: under-five mortality over time
#
# Under-five mortality (CME_MRY0T4) for Albania, Brazil, Germany, India, Nigeria and the United States, 2000 to 2024.

# %%
df = unicefData(
    indicator="CME_MRY0T4",
    countries=["ALB", "BRA", "DEU", "IND", "NGA", "USA"],
    year="2000:2024",
)
print(f"{len(df)} rows, {df['iso3'].nunique()} countries")
save_csv(df, "08_fig1_timeseries")

fig, ax = plt.subplots(figsize=(10, 5.6), dpi=100)
for country, rows in df.sort_values("period").groupby("country"):
    ax.plot(rows["period"], rows["value"], marker="o", markersize=3, label=country)
ax.set_title("Under-5 mortality rate, 2000-2024")
ax.set_xlabel("Year")
ax.set_ylabel("Deaths per 1,000 live births")
ax.legend(frameon=False)
ax.grid(alpha=0.3)
fig.tight_layout()
fig.savefig(figures / "fig01_timeseries.png")

# %% [markdown]
# ![Under-5 mortality rate, 2000-2024](figures/fig01_timeseries.png)

# %% [markdown]
# ## Figure 2: the latest value, by income group
#
# The latest under-five mortality value for ten countries, 2015 to 2024, coloured by World Bank income group.

# %%
df = unicefData(
    indicator="CME_MRY0T4",
    countries=["ALB", "BRA", "CHN", "DEU", "ETH", "IND", "MEX", "NGA", "USA", "ZAF"],
    year="2015:2024",
    latest=True,
    add_metadata=["income_group"],
)
print(f"{len(df)} rows, {df['iso3'].nunique()} countries")
print(df[["iso3", "country", "period", "value", "income_group"]].to_string(index=False))
save_csv(df, "08_fig2_latest")

df = df.sort_values("value")
colours = [income_colours.get(g, missing_colour) for g in df["income_group"]]
fig, ax = plt.subplots(figsize=(10, 5.6), dpi=100)
bars = ax.barh(df["country"], df["value"], color=colours)
ax.bar_label(bars, labels=[f"{v:.1f}" for v in df["value"]], padding=3)
ax.set_title("Under-5 mortality rate, latest year")
ax.set_xlabel("Deaths per 1,000 live births")
handles = [plt.Rectangle((0, 0), 1, 1, color=c) for c in income_colours.values()]
ax.legend(handles, income_colours.keys(), frameon=False, loc="lower right")
fig.tight_layout()
fig.savefig(figures / "fig02_barchart.png")

# %% [markdown]
# ![Under-5 mortality rate, latest year](figures/fig02_barchart.png)

# %% [markdown]
# ## Figure 3: neonatal and under-five mortality
#
# The latest neonatal (CME_MRM0) and under-five (CME_MRY0T4) mortality values for every country, 2015 to 2024, one column per indicator, coloured by income group, with a least-squares line.

# %%
df = unicefData(
    indicator=["CME_MRM0", "CME_MRY0T4"],
    year="2015:2024",
    latest=True,
    format="wide_indicators",
    add_metadata=["income_group"],
)
print(f"{len(df)} rows, {df['iso3'].nunique()} countries")
print(df.head())
save_csv(df, "08_fig3_scatter")

both = df.dropna(subset=["CME_MRM0", "CME_MRY0T4"])
colours = [income_colours.get(g, missing_colour) for g in both["income_group"]]
slope, intercept = np.polyfit(both["CME_MRM0"], both["CME_MRY0T4"], 1)
print(f"Least-squares line: under-5 = {intercept:.2f} + {slope:.2f} x neonatal "
      f"({len(both)} points)")

fig, ax = plt.subplots(figsize=(10, 5.6), dpi=100)
ax.scatter(both["CME_MRM0"], both["CME_MRY0T4"], c=colours, s=25, alpha=0.8)
x = np.linspace(both["CME_MRM0"].min(), both["CME_MRM0"].max(), 100)
ax.plot(x, intercept + slope * x, color="black", linewidth=1)
ax.set_title("Neonatal and under-5 mortality, latest year")
ax.set_xlabel("Neonatal mortality rate (deaths per 1,000 live births)")
ax.set_ylabel("Under-5 mortality rate (deaths per 1,000 live births)")
labels = list(income_colours) + ["No income group"]
handles = [plt.Line2D([], [], marker="o", linestyle="", color=c)
           for c in list(income_colours.values()) + [missing_colour]]
ax.legend(handles, labels, frameon=False)
ax.grid(alpha=0.3)
fig.tight_layout()
fig.savefig(figures / "fig03_scatter.png")

# %% [markdown]
# ![Neonatal and under-5 mortality, latest year](figures/fig03_scatter.png)
