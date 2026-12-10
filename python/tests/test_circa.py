"""circa: the nearest year, per series (offline).

The same rule in R (test-circa.R) and Stata (_unicef_circa_key); the live
cases Y01-Y08 in tests/fixtures/selection_cases.txt hold the three clients
to it on real data.
"""

import pandas as pd
import pytest

from unicefdata import unicefData
from unicefdata.sdmx_client import InvalidRequestError
from unicefdata.unicefdata import _apply_circa


def _frame(rows):
    return pd.DataFrame(rows, columns=["iso3", "indicator", "sex", "period", "value"])


def test_each_series_keeps_its_own_nearest_year():
    # sex="ALL": F, M and _T each; it kept one row per country and indicator.
    df = _frame([
        ("BGD", "X", "F", 2014.0, 1.0), ("BGD", "X", "F", 2019.0, 2.0),
        ("BGD", "X", "M", 2017.0, 3.0),
        ("BGD", "X", "_T", 2015.9, 4.0), ("BGD", "X", "_T", 2019.0, 5.0),
    ])
    out = _apply_circa(df, [2016])
    got = dict(zip(out["sex"], out["period"]))
    assert got == {"F": 2014.0, "M": 2017.0, "_T": 2015.9}


def test_a_tie_goes_to_the_earlier_year():
    # 2015 and 2017 are both a year from 2016: the earlier, as nearest_year,
    # whatever the row order.
    for rows in ([("BGD", "X", "_T", 2017.0, 1.0), ("BGD", "X", "_T", 2015.0, 2.0)],
                 [("BGD", "X", "_T", 2015.0, 2.0), ("BGD", "X", "_T", 2017.0, 1.0)]):
        out = _apply_circa(_frame(rows), [2016])
        assert out["period"].tolist() == [2015.0]


def test_rows_with_no_value_are_not_candidates():
    df = _frame([("BGD", "X", "_T", 2016.0, None), ("BGD", "X", "_T", 2013.0, 7.0)])
    out = _apply_circa(df, [2016])
    assert out["period"].tolist() == [2013.0]


def test_a_range_takes_the_nearest_to_each_end_once():
    df = _frame([("BGD", "X", "_T", y, float(y)) for y in (2011.5, 2019.25)])
    out = _apply_circa(df, [2010, 2020])
    assert sorted(out["period"]) == [2011.5, 2019.25]
    # One observation nearest both ends appears once.
    one = _apply_circa(_frame([("BGD", "X", "_T", 2015.0, 1.0)]), [2010, 2020])
    assert len(one) == 1


def test_a_series_with_a_missing_dimension_is_kept():
    # Mixed-dimension frames (two indicators, one without sex): the NaN key
    # is a series, not dropped by groupby.
    df = _frame([("BGD", "X", None, 2015.0, 1.0), ("BGD", "Y", "_T", 2016.0, 2.0)])
    out = _apply_circa(df, [2016])
    assert sorted(out["indicator"]) == ["X", "Y"]


def test_circa_without_a_year_is_refused():
    # As R and Stata (r(198)); it was ignored and every year came back.
    with pytest.raises(InvalidRequestError, match="circa needs a year"):
        unicefData(indicator="CME_MRY0T4", countries=["BGD"], circa=True)
