"""Four selection rules, one in all three languages (#479, the third part).

- F: a row whose period is missing (a TIME_PERIOD that did not convert) is
  never a candidate for latest, mrv or circa; a series whose every period is
  missing returns no row. Python already did this (pinned here); Stata's
  latest returned only such a row, and R's latest kept it when every period
  of its series was missing. R test-selection-rules.R SELR-01..03, Stata QA
  DET-51.
- G: keep_duplicates=True is honoured with circa. circa only drops the same
  source row nearest two targets; two rows alike in every column are left to
  the duplicates step. SELR-04, DET-51.
- H: latest=True with mrv is refused before any request (InvalidRequestError,
  R unicef_invalid_request, Stata r(198)). SELR-05, DET-51.
- K: a selection or a default drops the rows with no value in the dimension
  (Python's rule, pinned here); R and Stata kept them. Rows of an indicator
  with no value in it at all are another matter: that indicator lacks the
  dimension (dimension_absent, #479 second part). SELR-06, DET-52.

Offline: session.get answers with a canned CSV.
"""
import warnings
from unittest.mock import MagicMock

import pandas as pd
import pytest
import requests

from unicefdata import unicefData
from unicefdata.sdmx_client import UNICEFSDMXClient
from unicefdata.unicefdata import InvalidRequestError, _apply_circa, _apply_latest, _apply_mrv

HDR = "REF_AREA,INDICATOR,SEX,TIME_PERIOD,OBS_VALUE,UNIT_MEASURE,OBS_STATUS\n"


def _serve(monkeypatch, csv):
    calls = []

    def get(self, url, *a, **k):
        calls.append(url)
        resp = MagicMock()
        resp.status_code = 200
        resp.text = csv
        resp.content = csv.encode()
        resp.raise_for_status = MagicMock()
        return resp

    monkeypatch.setattr(requests.Session, "get", get)
    return calls


def _call(**kw):
    with warnings.catch_warnings():
        warnings.simplefilter("ignore")
        return unicefData("CME_MRY0T4", countries=["BGD"], **kw)


# F --------------------------------------------------------------------------

def _frame(periods, values=None):
    values = values or list(range(1, len(periods) + 1))
    return pd.DataFrame({"iso3": "BGD", "indicator": "X", "sex": "_T",
                         "period": periods, "value": [float(v) for v in values]})


def test_f_latest_never_takes_a_row_with_no_period():
    out = _apply_latest(_frame([2018.0, 2020.0, float("nan")]))
    assert list(out["period"]) == [2020.0] and list(out["value"]) == [2.0]


def test_f_mrv_never_takes_a_row_with_no_period():
    # mrv=3 asks for more periods than there are: still not the missing one
    out = _apply_mrv(_frame([2018.0, 2020.0, float("nan")]), 3)
    assert sorted(out["period"]) == [2018.0, 2020.0]


def test_f_circa_never_takes_a_row_with_no_period():
    out = _apply_circa(_frame([2018.0, float("nan")]), [2016])
    assert list(out["period"]) == [2018.0]


def test_f_a_series_whose_every_period_is_missing_returns_no_row():
    every = _frame([float("nan"), float("nan")])
    assert len(_apply_latest(every)) == 0
    assert len(_apply_mrv(every, 1)) == 0
    with warnings.catch_warnings():
        warnings.simplefilter("ignore")
        assert len(_apply_circa(every, [2016])) == 0


def test_f_unicefData_latest_with_a_period_that_does_not_convert(monkeypatch):
    # Stata DET-51 "flat": the same rows; Stata returned only the 2015-Q1 row
    _serve(monkeypatch, HDR + "BGD,CME_MRY0T4,_T,2018,1,D_PER_1000_B,A\n"
                              "BGD,CME_MRY0T4,_T,2020,2,D_PER_1000_B,A\n"
                              "BGD,CME_MRY0T4,_T,2015-Q1,3,D_PER_1000_B,A\n")
    df = _call(latest=True)
    assert list(df["period"]) == [2020.0] and list(df["value"]) == [2.0]
    df = _call(mrv=3)
    assert sorted(df["value"]) == [1.0, 2.0]


# G --------------------------------------------------------------------------

def test_g_circa_keeps_exact_duplicates_for_the_duplicates_step():
    df = _frame([2015.0, 2015.0], [5, 5])
    out = _apply_circa(df, [2016])
    assert len(out) == 2


def test_g_a_row_nearest_two_targets_is_still_one_row():
    out = _apply_circa(_frame([2015.0]), [2010, 2020])
    assert len(out) == 1


def test_g_unicefData_circa_honours_keep_duplicates(monkeypatch):
    # R SELR-04 and Stata DET-51 "gdup"/"gkeep"
    row = "BGD,CME_MRY0T4,_T,2015,29.1,D_PER_1000_B,A\n"
    _serve(monkeypatch, HDR + row + row)
    assert len(_call(year=2016, circa=True, keep_duplicates=True)) == 2
    assert len(_call(year=2016, circa=True)) == 1


# H --------------------------------------------------------------------------

def test_h_latest_with_mrv_is_refused_before_any_request(monkeypatch):
    calls = _serve(monkeypatch, HDR)
    with pytest.raises(InvalidRequestError, match=r"latest=True and mrv cannot be combined"):
        unicefData("CME_MRY0T4", countries=["BGD"], latest=True, mrv=2)
    assert calls == []


@pytest.mark.parametrize("kw", [dict(latest=True), dict(mrv=2), dict(latest=True, mrv=0)])
def test_h_either_alone_is_fine(monkeypatch, kw):
    _serve(monkeypatch, HDR + "BGD,CME_MRY0T4,_T,2020,2,D_PER_1000_B,A\n")
    assert len(_call(**kw)) == 1


# K --------------------------------------------------------------------------

K_CSV = HDR + ("BGD,CME_MRY0T4,_T,2020,29.1,D_PER_1000_B,A\n"
               "BGD,CME_MRY0T4,F,2020,26.9,D_PER_1000_B,A\n"
               "BGD,CME_MRY0T4,,2020,30.0,D_PER_1000_B,A\n")


def _fetch(**kw):
    c = UNICEFSDMXClient()
    resp = MagicMock()
    resp.status_code = 200
    resp.text = K_CSV
    resp.content = K_CSV.encode()
    resp.raise_for_status = MagicMock()
    c.session = MagicMock()
    c.session.get.return_value = resp
    with warnings.catch_warnings():
        warnings.simplefilter("ignore")
        return c.fetch_indicator("CME_MRY0T4", countries=["BGD"], dataflow="CME", **kw)


@pytest.mark.parametrize("raw", [False, True])
def test_k_a_selection_drops_the_rows_with_no_value(raw):
    df = _fetch(sex_disaggregation="F", return_raw=raw)
    col = "SEX" if raw else "sex"
    assert list(df[col]) == ["F"]


def test_k_a_default_drops_the_rows_with_no_value():
    df = _fetch()
    assert list(df["sex"]) == ["_T"]
