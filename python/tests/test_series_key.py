"""latest and mrv keep each series, as circa does (#274, item 1).

A series is a country, an indicator and its dimension values. latest and mrv
grouped by country and indicator only: latest with sex="ALL" kept one sex,
chosen by row order, and mrv=2 gave two rows across the sexes. The same rule
in R (test-series-key.R) and Stata (DET-24). Offline.
"""

import pandas as pd
import pytest

from unicefdata.unicefdata import _apply_latest, _apply_mrv, _apply_circa, _series_key, _dataflow_dimensions


def _frame(rows, cols=("iso3", "indicator", "sex", "period", "value")):
    return pd.DataFrame(rows, columns=list(cols))


# The issue's example: BRA, one indicator, F to 2020 and M to 2019
ROWS = [
    ("BRA", "X", "F", 2019.0, 1.0),
    ("BRA", "X", "F", 2020.0, 2.0),
    ("BRA", "X", "M", 2018.0, 3.0),
    ("BRA", "X", "M", 2019.0, 4.0),
]


def test_latest_keeps_each_sex():
    out = _apply_latest(_frame(ROWS))
    got = sorted(zip(out["sex"], out["period"]))
    assert got == [("F", 2020.0), ("M", 2019.0)]


def test_mrv_counts_years_within_each_sex():
    out = _apply_mrv(_frame(ROWS + [("BRA", "X", "F", 2018.0, 0.5)]), 2)
    got = sorted(zip(out["sex"], out["period"]))
    assert got == [("F", 2019.0), ("F", 2020.0), ("M", 2018.0), ("M", 2019.0)]


def test_latest_keeps_each_disability_group():
    df = _frame(
        [("BGD", "FD_STUNTING", "PD", 2019.0, 30.0), ("BGD", "FD_STUNTING", "PWD", 2019.0, 40.0),
         ("BGD", "FD_STUNTING", "PD", 2012.0, 33.0)],
        cols=("iso3", "indicator", "disability_status", "period", "value"),
    )
    out = _apply_latest(df)
    assert sorted(out["disability_status"]) == ["PD", "PWD"]
    assert set(out["period"]) == {2019.0}


def test_a_dimension_one_indicator_lacks_does_not_drop_its_rows():
    # Two indicators: one has age, the other not (missing). Both stay.
    df = pd.DataFrame({
        "iso3": ["BGD"] * 4,
        "indicator": ["A", "A", "B", "B"],
        "age": ["Y0T4", "Y0T4", None, None],
        "period": [2019.0, 2020.0, 2019.0, 2021.0],
        "value": [1.0, 2.0, 3.0, 4.0],
    })
    out = _apply_latest(df)
    assert sorted(zip(out["indicator"], out["period"])) == [("A", 2020.0), ("B", 2021.0)]
    assert len(_apply_mrv(df, 1)) == 2


def test_a_dataflow_dimension_is_part_of_the_key():
    df = _frame(
        [("NGA", "ED_FLS_NUM_ITEMS", "_T", 2021.0, 21.0), ("NGA", "ED_FLS_NUM_ITEMS", "ADD", 2021.0, 5.0),
         ("NGA", "ED_FLS_NUM_ITEMS", "_T", 2017.0, 20.0)],
        cols=("iso3", "indicator", "sub_domain", "period", "value"),
    )
    assert "sub_domain" not in _series_key(df)
    assert _series_key(df, ["sub_domain"]) == ["iso3", "indicator", "sub_domain"]
    assert len(_apply_latest(df, ["sub_domain"])) == 2
    assert len(_apply_circa(df, [2021], ["sub_domain"])) == 2


def test_attributes_are_not_part_of_the_key():
    # obs_status and data_source differ by year within one series
    df = _frame(
        [("USA", "X", "_T", 2022.0, 1.0, "A", "S1"), ("USA", "X", "_T", 2023.0, 2.0, "E", "S2")],
        cols=("iso3", "indicator", "sex", "period", "value", "obs_status", "data_source"),
    )
    out = _apply_latest(df)
    assert len(out) == 1 and out["period"].iloc[0] == 2023.0


def test_the_dimensions_of_a_shipped_dataflow_are_read():
    dims = _dataflow_dimensions(["EDUCATION_FLS_NUMERACY"])
    if not dims:
        pytest.skip("no shipped schema for EDUCATION_FLS_NUMERACY")
    assert "sub_domain" in dims
    assert not {"ref_area", "indicator", "time_period"} & set(dims)
