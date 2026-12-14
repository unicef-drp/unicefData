"""A selection on a dimension the data does not have: ignored, said once, and
returned as the dimension_absent warning (#463).

The spec's selection_syntax.dimension_absent; conformance GET-X01. The text is
a UserWarning, "<indicator> has no <dim> dimension; the selection <codes> is
ignored", the same words as R and Stata. The warning, {code, message, hint},
is in attrs["warnings"]. ALL and _T are not selections that can be absent.
Sex is no longer checked before the fetch: an explicit sex on a dataflow
without SEX was said twice, in two wordings (#462 left that half).

Offline: session.get answers with a canned CSV.
"""
from __future__ import annotations

import logging
import warnings
from unittest.mock import MagicMock

import pytest

from unicefdata.sdmx_client import UNICEFSDMXClient

CME_CSV = (
    "REF_AREA,INDICATOR,SEX,WEALTH_QUINTILE,TIME_PERIOD,OBS_VALUE,UNIT_MEASURE,OBS_STATUS\n"
    "BGD,CME_MRY0T4,_T,_T,2020,29.1,D_PER_1000_B,A\n"
    "BGD,CME_MRY0T4,F,_T,2020,26.9,D_PER_1000_B,A\n"
)
# CME_COUNTRY_PROFILES_DATA: area and indicator only, no SEX
PROFILES_CSV = (
    "REF_AREA,INDICATOR,TIME_PERIOD,OBS_VALUE,UNIT_MEASURE,OBS_STATUS\n"
    "BGD,CME_MRY0T4,2020,29.1,D_PER_1000_B,A\n"
)
TEXT = "CME_MRY0T4 has no residence dimension; the selection U is ignored"


def _client(csv):
    c = UNICEFSDMXClient()
    resp = MagicMock()
    resp.status_code = 200
    resp.text = csv
    resp.content = csv.encode()
    resp.raise_for_status = MagicMock()
    c.session = MagicMock()
    c.session.get.return_value = resp
    return c


def _fetch(csv, dataflow="CME", **kw):
    with warnings.catch_warnings(record=True) as caught:
        warnings.simplefilter("always")
        df = _client(csv).fetch_indicator("CME_MRY0T4", countries=["BGD"], dataflow=dataflow, **kw)
    said = [str(w.message) for w in caught if "dimension" in str(w.message)]
    return df, said


@pytest.mark.parametrize("raw", [False, True])
def test_an_absent_dimension_is_said_and_returned(raw):
    df, said = _fetch(CME_CSV, dim_filters={"residence": "U"}, return_raw=raw)
    assert said == [TEXT]
    assert df.attrs["warnings"] == [{
        "code": "dimension_absent",
        "message": TEXT,
        "hint": "CME serves sex, wealth_quintile",
    }]
    assert len(df) > 0  # the selection is ignored, not applied


def test_words_are_said_as_codes():
    _, said = _fetch(CME_CSV, dim_filters={"residence": "urban"})
    assert said == [TEXT]


@pytest.mark.parametrize("value", ["ALL", "_T", "_t", None])
@pytest.mark.parametrize("raw", [False, True])
def test_all_and_total_are_not_absent_selections(value, raw):
    df, said = _fetch(CME_CSV, dim_filters={"residence": value}, return_raw=raw)
    assert said == []
    assert "warnings" not in df.attrs


def test_a_dimension_the_data_has_gives_no_warning():
    df, said = _fetch(CME_CSV, sex_disaggregation="F")
    assert said == []
    assert "warnings" not in df.attrs


def test_the_default_sex_is_not_a_selection():
    df, said = _fetch(PROFILES_CSV, dataflow="CME_COUNTRY_PROFILES_DATA")
    assert said == []
    assert "warnings" not in df.attrs


@pytest.mark.parametrize("sex", ["F", "_T"])
def test_an_explicit_sex_without_sex_is_said_once(sex, caplog):
    with caplog.at_level(logging.WARNING):
        df, said = _fetch(PROFILES_CSV, dataflow="CME_COUNTRY_PROFILES_DATA", sex_disaggregation=sex)
    # the pre-fetch schema check said it a second time, in other words
    assert "Filter key 'SEX'" not in caplog.text
    if sex == "_T":
        assert said == []
        return
    assert said == ["CME_MRY0T4 has no sex dimension; the selection F is ignored"]
    assert df.attrs["warnings"][0]["hint"] == "CME_COUNTRY_PROFILES_DATA has no disaggregation dimension"


@pytest.mark.parametrize("raw", [False, True])
def test_unicefData_returns_the_warning(monkeypatch, raw):
    import requests
    from unicefdata import unicefData

    def get(self, url, *a, **k):
        resp = MagicMock()
        resp.status_code = 200
        resp.text = CME_CSV
        resp.content = CME_CSV.encode()
        resp.raise_for_status = MagicMock()
        return resp

    monkeypatch.setattr(requests.Session, "get", get)
    with warnings.catch_warnings(record=True) as caught:
        warnings.simplefilter("always")
        df = unicefData("CME_MRY0T4", countries=["BGD"], residence="U", raw=raw)
    assert [str(w.message) for w in caught if "dimension" in str(w.message)] == [TEXT]
    assert [w["code"] for w in df.attrs["warnings"]] == ["dimension_absent"]


@pytest.mark.parametrize("raw", [False, True])
def test_two_indicators_one_without_the_dimension(monkeypatch, raw):
    # CME_MRY0T4 has no age; NT_ANT_HAZ_NE2 has Y0T4 and Y0T2. Each indicator
    # is fetched on its own, so the one without age has no age column:
    # dimension_absent, its row kept. R (DIMABS-08) and Stata (DET-42
    # "empty", "rawempty") bind the indicators' rows first and now give the
    # same, where an empty column gave filter_not_served or nothing (#479).
    import requests
    from unicefdata import unicefData

    nt_csv = (
        "REF_AREA,INDICATOR,SEX,AGE,TIME_PERIOD,OBS_VALUE,UNIT_MEASURE,OBS_STATUS\n"
        "BGD,NT_ANT_HAZ_NE2,_T,Y0T4,2020,30.0,PCNT,A\n"
        "BGD,NT_ANT_HAZ_NE2,_T,Y0T2,2020,25.0,PCNT,A\n"
    )

    def get(self, url, *a, **k):
        csv = nt_csv if "NT_ANT_HAZ_NE2" in url else CME_CSV
        resp = MagicMock()
        resp.status_code = 200
        resp.text = csv
        resp.content = csv.encode()
        resp.raise_for_status = MagicMock()
        return resp

    monkeypatch.setattr(requests.Session, "get", get)
    with warnings.catch_warnings(record=True):
        warnings.simplefilter("always")
        df = unicefData(["CME_MRY0T4", "NT_ANT_HAZ_NE2"], countries=["BGD"], age="Y0T4", raw=raw)
    assert [(w["code"], w["message"]) for w in df.attrs["warnings"]] == [
        ("dimension_absent", "CME_MRY0T4 has no age dimension; the selection Y0T4 is ignored"),
    ]
    ind_col = "INDICATOR" if raw else "indicator"
    assert sorted(df[ind_col]) == (["CME_MRY0T4", "CME_MRY0T4", "NT_ANT_HAZ_NE2"] if raw
                                   else ["CME_MRY0T4", "NT_ANT_HAZ_NE2"])
