# 09 Errors and empty results

What a call returns when it cannot answer: an error for an indicator that no dataflow serves, otherwise an empty result whose status says why.

Rendered with unicefData 3.0.0, Python 3.11.9

[All examples](../README.md) · [unicefData README](../../../README.md) · This page in [R](../../../r/examples/output/09_errors_empty.md) · **Python** · [Stata](../../../stata/examples/output/09_errors_empty.md)

```python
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
```

## Example 1: an indicator no dataflow serves

An indicator code that no dataflow serves is an error, not an empty result. Python raises `SDMXNotFoundError`; its `tried_fallbacks` lists the dataflows that were tried.

```python
try:
    df = unicefData(indicator="CME_NOT_AN_INDICATOR")
except SDMXNotFoundError as e:
    print(type(e).__name__)
    print(e)
    print("tried:", e.tried_fallbacks)
```

```text
Auto-detected dataflow 'CME'

Dataflow CME_COUNTRY_ESTIMATES not found (404)
Could not fetch schema for CME_COUNTRY_ESTIMATES
Schema for CME_COUNTRY_ESTIMATES not found. Cannot validate filters.
Could not fetch schema for CME_COUNTRY_ESTIMATES
Dataflow CME_ESTIMATE_2021 not found (404)
Could not fetch schema for CME_ESTIMATE_2021
Schema for CME_ESTIMATE_2021 not found. Cannot validate filters.
Could not fetch schema for CME_ESTIMATE_2021
Dataflow MORTALITY not found (404)
Could not fetch schema for MORTALITY
Schema for MORTALITY not found. Cannot validate filters.
Could not fetch schema for MORTALITY
Not Found (404): Indicator 'CME_NOT_AN_INDICATOR' not found in any dataflow.
  Tried dataflows: CME, CME_DF_2021_WQ, CME_COUNTRY_ESTIMATES, CME_SUBNATIONAL, CME_ESTIMATE_2021, MORTALITY, GLOBAL_DATAFLOW
  Browse available indicators at: https://data.unicef.org/
SDMXNotFoundError
Not Found (404): Indicator 'CME_NOT_AN_INDICATOR' not found in any dataflow.
  Tried dataflows: CME, CME_DF_2021_WQ, CME_COUNTRY_ESTIMATES, CME_SUBNATIONAL, CME_ESTIMATE_2021, MORTALITY, GLOBAL_DATAFLOW
  Browse available indicators at: https://data.unicef.org/
tried: ['CME', 'CME_DF_2021_WQ', 'CME_COUNTRY_ESTIMATES', 'CME_SUBNATIONAL', 'CME_ESTIMATE_2021', 'MORTALITY', 'GLOBAL_DATAFLOW']
```

## Example 2: a country code that does not exist

ZZZ is not in the country list, so the result is empty and its status is `country_unknown`.

```python
df = unicefData(indicator="CME_MRY0T4", countries=["ZZZ"], year="2020:2023")
show_status(df)
```

```text
Auto-detected dataflow 'CME'

<repo>\python\unicefdata\sdmx_client.py:1001: DtypeWarning: Columns (5: COUNTRY_NOTES) have mixed types. Specify dtype option on import or set low_memory=False.
  df = pd.read_csv(StringIO(response.text))

09_errors_empty.py:41: UserWarning: CME_MRY0T4: no data for ZZZ, which is not in the country list shipped with unicefdata (CL_COUNTRY). Check the code: ISO3, or an aggregate code (list_aggregates()).
  df = unicefData(indicator="CME_MRY0T4", countries=["ZZZ"], year="2020:2023")
0 rows
status:  country_unknown
message: CME_MRY0T4: no data for ZZZ, which is not in the country list shipped with unicefdata (CL_COUNTRY). Check the code: ISO3, or an aggregate code (list_aggregates()).
```

## Example 3: a country with no data for the indicator

France is a known country, but household-survey stunting (NT_ANT_HAZ_NE2) has no data for it: status `country_not_found`.

```python
df = unicefData(indicator="NT_ANT_HAZ_NE2", countries=["FRA"])
show_status(df)
```

```text
Auto-detected dataflow 'NUTRITION'

Dataflow NUTRITION_STUNTING not found (404)
Could not fetch schema for NUTRITION_STUNTING
Schema for NUTRITION_STUNTING not found. Cannot validate filters.
Could not fetch schema for NUTRITION_STUNTING
Dataflow NUTRITION_WASTING not found (404)
Could not fetch schema for NUTRITION_WASTING
Schema for NUTRITION_WASTING not found. Cannot validate filters.
Could not fetch schema for NUTRITION_WASTING
Dataflow CHILD_NUTRITION not found (404)
Could not fetch schema for CHILD_NUTRITION
Schema for CHILD_NUTRITION not found. Cannot validate filters.
Could not fetch schema for CHILD_NUTRITION
Dataflow HEALTH not found (404)
Could not fetch schema for HEALTH
Schema for HEALTH not found. Cannot validate filters.
Could not fetch schema for HEALTH

09_errors_empty.py:50: UserWarning: NT_ANT_HAZ_NE2: no data for FRA in any year; other countries have data for this indicator.
  df = unicefData(indicator="NT_ANT_HAZ_NE2", countries=["FRA"])
0 rows
status:  country_not_found
message: NT_ANT_HAZ_NE2: no data for FRA in any year; other countries have data for this indicator.
```

## Example 4: a year with no data

Bangladesh has survey stunting for other years, but not for 2009: a gap between survey rounds. With `diagnose`, the result names the years with data and the nearest one.

```python
df = unicefData(indicator="NT_ANT_HAZ_NE2", countries=["BGD"], year=2009, diagnose=True)
show_status(df)
```

```text
Auto-detected dataflow 'NUTRITION'


09_errors_empty.py:59: UserWarning: NT_ANT_HAZ_NE2: no data for BGD in 2009. There is data for BGD in 27 other years (1986-2022); the nearest is 2007.
  df = unicefData(indicator="NT_ANT_HAZ_NE2", countries=["BGD"], year=2009, diagnose=True)
0 rows
status:  year_not_found
message: NT_ANT_HAZ_NE2: no data for BGD in 2009. There is data for BGD in 27 other years (1986-2022); the nearest is 2007.
years with data: 1986-2022 (27 years); nearest: 2007
```

To take the nearest year instead, ask for `circa`: it returns, for each country, the observation closest to the year requested.

```python
df = unicefData(indicator="NT_ANT_HAZ_NE2", countries=["BGD"], year=2009, circa=True)
print(f"{len(df)} rows")
print(df[["iso3", "period", "value"]].to_string(index=False))
save_csv(df, "09_ex4_circa")
```

```text
Auto-detected dataflow 'NUTRITION'


09_errors_empty.py:66: DefaultsAppliedWarning: Note: NT_ANT_HAZ_NE2 - defaults applied; other values are available:
  sex: _T (default); also F M
  age: _T (default); also M0T11 M0T23 M0T5 M12T17 M12T23 M18T23 M24T29 M24T35 M24T59 M30T35 M36T41 M36T47 M42T47 M48T53 M48T59 M54T59 M6T11
  wealth: _T (default); also B20 B40 B60 B80 Q1 Q2 Q3 Q4 Q5 R20 R40 R60 R80
  residence: _T (default); also R U
  maternal_edu: _T (default); also AGG_0_1 AGG_2_3 AGG_3S_H AGG_5T8 ISCED11A_01 ISCED11_1
  Select them with the option, e.g. sex="F", or "ALL" for every value.
  df = unicefData(indicator="NT_ANT_HAZ_NE2", countries=["BGD"], year=2009, circa=True)
----------------------------------------------------------------------
 Indicator: NT_ANT_HAZ_NE2  |  Dataflow: NUTRITION
----------------------------------------------------------------------
 Name:         Height-for-age <-2 SD (stunting)
 Description:  Percentage of under-fives falling below minus 2 standard
               deviations (moderate and severe) from the median height-for-age
               of the reference population
 Observations: 1
----------------------------------------------------------------------
 Tip: info("NT_ANT_HAZ_NE2") for full metadata, API query, and disaggregation codes
----------------------------------------------------------------------

  RDM Reference Metadata: NT_ANT_HAZ_NE2
    Percentage of under-fives falling below minus 2 standard deviations
      (moderate and severe) from the median height-for-age of the reference
      population
    Sector:    Nutrition > Anthropometry > Child Anthropometry
    SDG:       yes  (target 2.2.1)
    Why it matters
      Child stunting refers to a child who is too short for his or her age and
      is the result of chronic or recurrent malnutrition. Stunting is a
      contributing risk factor to child mortality and is also a marker of
      inequalities in human development. Stunted children fail to reach their
      physical and cognitive potential. Child stunting is also one of the
      World Health Assembly 2025 global nutrition target indicators.
    Concepts
      NA.
    Computation method
      Survey estimates are based on standardized methodology using the WHO
      Child Growth Standards as described elsewhere (1). Global and regional
      estimates are based on methodology outlined in UNICEF-WHO-The World
      Bank: Joint child malnutrition estimates – Levels and trends (2,3)
    Limitations
      Survey estimates come with levels of uncertainty due to both sampling
      error and non-sampling error (e.g. measurement technical error,
      recording error etc.,). None of the two sources of errors have been
      fully taken into account for deriving estimates neither at country nor
      at regional and global levels.
    Tip: describe_indicator("NT_ANT_HAZ_NE2") for the full RDM record
    RDM record: https://rdmapi.unicef.org/api/indicators/NT_ANT_HAZ_NE2
1 rows
iso3  period   value
 BGD  2007.0 43.1892
Saved 1 rows to validation/data/python/09_ex4_circa.csv
```

## Example 5: a year outside the data

2035 is after the last year with data for Bangladesh: status `year_beyond_range`.

```python
df = unicefData(indicator="CME_MRY0T4", countries=["BGD"], year=2035, diagnose=True)
show_status(df)
```

```text
Auto-detected dataflow 'CME'

<repo>\python\unicefdata\sdmx_client.py:1001: DtypeWarning: Columns (5: COUNTRY_NOTES) have mixed types. Specify dtype option on import or set low_memory=False.
  df = pd.read_csv(StringIO(response.text))

09_errors_empty.py:77: UserWarning: CME_MRY0T4: no data for BGD in 2035, which is outside the years with data for BGD (1950-2024); the nearest is 2024.
  df = unicefData(indicator="CME_MRY0T4", countries=["BGD"], year=2035, diagnose=True)
0 rows
status:  year_beyond_range
message: CME_MRY0T4: no data for BGD in 2035, which is outside the years with data for BGD (1950-2024); the nearest is 2024.
years with data: 1950-2024 (75 years); nearest: 2024
```

## Example 6: a code the indicator does not serve

Modelled stunting (NT_ANT_HAZ_NE2_MOD) is served as totals only, so asking for the poorest quintile (Q1) returns no rows: status `filtered_to_empty`. The warning lists the values served.

```python
df = unicefData(indicator="NT_ANT_HAZ_NE2_MOD", countries=["IND"], year="2015:2024", wealth="Q1")
show_status(df)
```

```text
Auto-detected dataflow 'NUTRITION'

<repo>\python\unicefdata\sdmx_client.py:1769: UserWarning: wealth_quintile: Q1 not in the data - returning 0 rows; values served: _T
  df, done = _select_codes(df, col, (dim_filters or {}).get(col), defaults_applied)

0 rows
status:  filtered_to_empty
message: NT_ANT_HAZ_NE2_MOD: the data exists, but none of it matches the requested disaggregation values (the warning above lists the values served).
```

## Example 7: check the rows, not only that the call ran

A call that does not fail can still return no data. Test for an error first, then for zero rows, and report the status.

```python
try:
    df = unicefData(indicator="CME_MRY0T4", countries=["ZZZ"], year="2020:2023")
except SDMXNotFoundError as e:
    print(f"the call failed: {e}")
else:
    if df.empty:
        print(f"no data: {df.attrs.get('query_status')}")
    else:
        print(f"{len(df)} rows")
```

```text
Auto-detected dataflow 'CME'

<repo>\python\unicefdata\sdmx_client.py:1001: DtypeWarning: Columns (5: COUNTRY_NOTES) have mixed types. Specify dtype option on import or set low_memory=False.
  df = pd.read_csv(StringIO(response.text))

09_errors_empty.py:96: UserWarning: CME_MRY0T4: no data for ZZZ, which is not in the country list shipped with unicefdata (CL_COUNTRY). Check the code: ISO3, or an aggregate code (list_aggregates()).
  df = unicefData(indicator="CME_MRY0T4", countries=["ZZZ"], year="2020:2023")
no data: country_unknown
```

---

[← 08 Figures](08_figures.md) · [All examples](../README.md) · [10 What a result carries →](10_result_contents.md)
