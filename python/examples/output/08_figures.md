# 08 Figures

Three charts drawn from the data: a time series, a bar chart and a scatter plot.

Rendered with unicefData 3.0.0, Python 3.11.9

[All examples](../README.md) · [unicefData README](../../../README.md) · This page in [R](../../../r/examples/output/08_figures.md) · **Python** · [Stata](../../../stata/examples/output/08_figures.md)

```python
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
```

## Figure 1: under-five mortality over time

Under-five mortality (CME_MRY0T4) for Albania, Brazil, Germany, India, Nigeria and the United States, 2000 to 2024.

```python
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
```

```text
Auto-detected dataflow 'CME'


08_figures.py:36: DefaultsAppliedWarning: Note: CME_MRY0T4 - defaults applied; other values are available:
  sex: _T (default); also F M
  wealth: _T (default); also Q1 Q2 Q3 Q4 Q5
  Select them with the option, e.g. sex="F", or "ALL" for every value.
  df = unicefData(
----------------------------------------------------------------------
 Indicator: CME_MRY0T4  |  Dataflow: CME
----------------------------------------------------------------------
 Name:         Under-five mortality rate
 Description:  Probability of dying between birth and exactly 5 years of age,
               expressed per 1,000 live births
 Observations: 150
----------------------------------------------------------------------
 Tip: info("CME_MRY0T4") for full metadata, API query, and disaggregation codes
----------------------------------------------------------------------

  RDM Reference Metadata: CME_MRY0T4
    Probability of dying between birth and exactly 5 years of age, expressed
      per 1,000 live births
    Sector:    Child mortality
    SDG:       yes  (target 3.2.1)
    Why it matters
      Mortality rates among young children are a key output indicator for
      child health and well-being, and, more broadly, for social and economic
      development. This is a closely watched public health indicator because
      it reflects the access of children and communities to basic health
      interventions such as vaccination, medical treatment of infectious
      diseases and adequate nutrition.
    Concepts
      The under-five mortality rate as defined here is, strictly speaking, not
      a rate (i.e. the number of deaths divided by the number of population at
      risk during a certain period of time), but a probability of death
      derived from a life table and expressed as a rate per 1000 live births.
    Computation method (paragraph 1 of 5 - fullmetadata=True for all)
      The UN Inter-agency Group for Child Mortality Estimation (UN IGME)
      estimates are derived from national data from censuses, surveys or vital
      registration systems. The UN IGME does not use any covariates to derive
      its estimates. It only applies a curve fitting method to good-quality
      empirical data to derive trend estimates after data quality assessment.
      In most cases, the UN IGME estimates are close to the underlying data.
      The UN IGME aims to minimize the errors for each estimate, harmonize
      trends over time and produce up-to-date and properly assessed estimates.
      The UN IGME applies the Bayesian B-splines bias-reduction model to
      empirical data to derive trend estimates of under-five mortality for all
      countries. See references for details.
    Limitations (paragraph 1 of 2 - fullmetadata=True for all)
      The UN IGME estimates are derived based on national data. Countries
      often use a single source as their official estimates or apply methods
      different from the UN IGME methods to derive estimates. The differences
      between the UN IGME estimates and national official estimates are
      usually not large if empirical data has good quality.
    Tip: describe_indicator("CME_MRY0T4") for the full RDM record
    RDM record: https://rdmapi.unicef.org/api/indicators/CME_MRY0T4
150 rows, 6 countries
Saved 150 rows to validation/data/python/08_fig1_timeseries.csv
```

![Under-5 mortality rate, 2000-2024](figures/fig01_timeseries.png)

## Figure 2: the latest value, by income group

The latest under-five mortality value for ten countries, 2015 to 2024, coloured by World Bank income group.

```python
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
```

```text
Auto-detected dataflow 'CME'


08_figures.py:64: DefaultsAppliedWarning: Note: CME_MRY0T4 - defaults applied; other values are available:
  sex: _T (default); also F M
  wealth: _T (default); also Q1 Q2 Q3 Q4 Q5
  Select them with the option, e.g. sex="F", or "ALL" for every value.
  df = unicefData(
----------------------------------------------------------------------
 Indicator: CME_MRY0T4  |  Dataflow: CME
----------------------------------------------------------------------
 Name:         Under-five mortality rate
 Description:  Probability of dying between birth and exactly 5 years of age,
               expressed per 1,000 live births
 Observations: 10
----------------------------------------------------------------------
 Tip: info("CME_MRY0T4") for full metadata, API query, and disaggregation codes
----------------------------------------------------------------------

  RDM Reference Metadata: CME_MRY0T4
    Probability of dying between birth and exactly 5 years of age, expressed
      per 1,000 live births
    Sector:    Child mortality
    SDG:       yes  (target 3.2.1)
    Why it matters
      Mortality rates among young children are a key output indicator for
      child health and well-being, and, more broadly, for social and economic
      development. This is a closely watched public health indicator because
      it reflects the access of children and communities to basic health
      interventions such as vaccination, medical treatment of infectious
      diseases and adequate nutrition.
    Concepts
      The under-five mortality rate as defined here is, strictly speaking, not
      a rate (i.e. the number of deaths divided by the number of population at
      risk during a certain period of time), but a probability of death
      derived from a life table and expressed as a rate per 1000 live births.
    Computation method (paragraph 1 of 5 - fullmetadata=True for all)
      The UN Inter-agency Group for Child Mortality Estimation (UN IGME)
      estimates are derived from national data from censuses, surveys or vital
      registration systems. The UN IGME does not use any covariates to derive
      its estimates. It only applies a curve fitting method to good-quality
      empirical data to derive trend estimates after data quality assessment.
      In most cases, the UN IGME estimates are close to the underlying data.
      The UN IGME aims to minimize the errors for each estimate, harmonize
      trends over time and produce up-to-date and properly assessed estimates.
      The UN IGME applies the Bayesian B-splines bias-reduction model to
      empirical data to derive trend estimates of under-five mortality for all
      countries. See references for details.
    Limitations (paragraph 1 of 2 - fullmetadata=True for all)
      The UN IGME estimates are derived based on national data. Countries
      often use a single source as their official estimates or apply methods
      different from the UN IGME methods to derive estimates. The differences
      between the UN IGME estimates and national official estimates are
      usually not large if empirical data has good quality.
    Tip: describe_indicator("CME_MRY0T4") for the full RDM record
    RDM record: https://rdmapi.unicef.org/api/indicators/CME_MRY0T4
10 rows, 10 countries
iso3       country  period      value        income_group
 ALB       Albania  2024.0   9.227080 Upper middle income
 BRA        Brazil  2024.0  14.216972 Upper middle income
 CHN         China  2024.0   5.723935 Upper middle income
 DEU       Germany  2024.0   3.711222         High income
 ETH      Ethiopia  2024.0  44.504464          Low income
 IND         India  2024.0  26.579900 Lower middle income
 MEX        Mexico  2024.0  13.052243 Upper middle income
 NGA       Nigeria  2024.0 115.649434 Lower middle income
 USA United States  2024.0   6.472463         High income
 ZAF  South Africa  2024.0  35.064691 Upper middle income
Saved 10 rows to validation/data/python/08_fig2_latest.csv
```

![Under-5 mortality rate, latest year](figures/fig02_barchart.png)

## Figure 3: neonatal and under-five mortality

The latest neonatal (CME_MRM0) and under-five (CME_MRY0T4) mortality values for every country, 2015 to 2024, one column per indicator, coloured by income group, with a least-squares line.

```python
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
```

```text
Auto-detected dataflow 'CME'


08_figures.py:96: DefaultsAppliedWarning: Note: CME_MRY0T4 - defaults applied; other values are available:
  sex: _T (default); also F M
  wealth: _T (default); also Q1 Q2 Q3 Q4 Q5
  Select them with the option, e.g. sex="F", or "ALL" for every value.
  df = unicefData(
----------------------------------------------------------------------
Retrieved 2 indicators from dataflow CME
----------------------------------------------------------------------
 Observations: 269
----------------------------------------------------------------------

  RDM Reference Metadata: CME_MRM0
    The neonatal mortality rate is the probability that a child born in a
      specific year or period will die during the first 28 completed days of
      life if subject ...
    Sector:    Child mortality
    SDG:       yes  (target 3.2.2)
    Why it matters
      Mortality rates among young children are a key output indicator for
      child health and well-being, and, more broadly, for social and economic
      development. This is a closely watched public health indicator because
      it reflects the access of children and communities to basic health
      interventions such as vaccination, medical treatment of infectious
      diseases and adequate nutrition.
    Computation method (paragraph 1 of 5 - fullmetadata=True for all)
      The UN Inter-agency Group for Child Mortality Estimation (UN IGME)
      estimates are derived from nationally representative data from censuses,
      surveys or vital registration systems. The UN IGME does not use any
      covariates to derive its estimates. It only applies a curve fitting
      method to good-quality empirical data to derive trend estimates after
      data quality assessment. In most cases, the UN IGME estimates are close
      to the underlying data. The UN IGME aims to minimize the errors for each
      estimate, harmonize trends over time and produce up-to-date and properly
      assessed estimates. The UN IGME produces neonatal mortality rate
      estimates with a Bayesian spline regression model which models the ratio
      of neonatal mortality rate / (under-five mortality rate - neonatal
      mortality rate). Estimates of NMR are obtained by recombining the
      estimates of the ratio with the UN IGME-estimated under-five mortality
      rate. See the references for details.
    Limitations (paragraph 1 of 2 - fullmetadata=True for all)
      The UN IGME estimates are derived based on national data. Countries
      often use a single source as their official estimates or apply methods
      different from the UN IGME methods to derive estimates. The differences
      between the UN IGME estimates and national official estimates are
      usually not large if empirical data has good quality.
    Tip: describe_indicator("CME_MRM0") for the full RDM record
    RDM record: https://rdmapi.unicef.org/api/indicators/CME_MRM0

  RDM Reference Metadata: CME_MRY0T4
    Probability of dying between birth and exactly 5 years of age, expressed
      per 1,000 live births
    Sector:    Child mortality
    SDG:       yes  (target 3.2.1)
    Why it matters
      Mortality rates among young children are a key output indicator for
      child health and well-being, and, more broadly, for social and economic
      development. This is a closely watched public health indicator because
      it reflects the access of children and communities to basic health
      interventions such as vaccination, medical treatment of infectious
      diseases and adequate nutrition.
    Concepts
      The under-five mortality rate as defined here is, strictly speaking, not
      a rate (i.e. the number of deaths divided by the number of population at
      risk during a certain period of time), but a probability of death
      derived from a life table and expressed as a rate per 1000 live births.
    Computation method (paragraph 1 of 5 - fullmetadata=True for all)
      The UN Inter-agency Group for Child Mortality Estimation (UN IGME)
      estimates are derived from national data from censuses, surveys or vital
      registration systems. The UN IGME does not use any covariates to derive
      its estimates. It only applies a curve fitting method to good-quality
      empirical data to derive trend estimates after data quality assessment.
      In most cases, the UN IGME estimates are close to the underlying data.
      The UN IGME aims to minimize the errors for each estimate, harmonize
      trends over time and produce up-to-date and properly assessed estimates.
      The UN IGME applies the Bayesian B-splines bias-reduction model to
      empirical data to derive trend estimates of under-five mortality for all
      countries. See references for details.
    Limitations (paragraph 1 of 2 - fullmetadata=True for all)
      The UN IGME estimates are derived based on national data. Countries
      often use a single source as their official estimates or apply methods
      different from the UN IGME methods to derive estimates. The differences
      between the UN IGME estimates and national official estimates are
      usually not large if empirical data has good quality.
    Tip: describe_indicator("CME_MRY0T4") for the full RDM record
    RDM record: https://rdmapi.unicef.org/api/indicators/CME_MRY0T4
269 rows, 269 countries
  iso3      country  period         income_group income_group_code   CME_MRM0  CME_MRY0T4
0  AFG  Afghanistan  2024.0           Low income             WB_LI  33.136734   53.032021
1  AGO       Angola  2024.0  Lower middle income            WB_LMI  18.121246   48.999666
2  AIA     Anguilla  2024.0                  NaN               NaN   2.948507    5.607729
3  ALB      Albania  2024.0  Upper middle income            WB_UMI   6.735194    9.227080
4  AND      Andorra  2024.0          High income             WB_HI   1.245466    2.507134
Saved 269 rows to validation/data/python/08_fig3_scatter.csv
Least-squares line: under-5 = -4.31 + 2.54 x neonatal (269 points)
```

![Neonatal and under-5 mortality, latest year](figures/fig03_scatter.png)

---

[← 07 Country aggregates](07_country_aggregates.md) · [All examples](../README.md) · [09 Errors and empty results →](09_errors_empty.md)
