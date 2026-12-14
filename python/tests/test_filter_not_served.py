"""Requested codes that are not served: dropped, said once, and returned as
the filter_not_served warning (#468).

The spec's selection_syntax.not_served; conformance GET-W07 (one code kept,
one not) and GET-W08 (none kept: filtered_to_empty). The text is a
UserWarning, "<indicator>: <column> <codes> not in the data; values served:
<values>" (" - returning 0 rows" when none is kept), the same words as R and
Stata. The warning, {code, message, hint}, is in attrs["warnings"]. ALL, a
_T that is not served (the default applies) and the defaults themselves are
never a code that is not served.

Offline: session.get answers with a canned CSV.
"""
from __future__ import annotations

import re
import warnings
from unittest.mock import MagicMock

import pytest

from unicefdata.sdmx_client import UNICEFSDMXClient

CME_CSV = (
    "REF_AREA,INDICATOR,SEX,WEALTH_QUINTILE,TIME_PERIOD,OBS_VALUE,UNIT_MEASURE,OBS_STATUS\n"
    "BGD,CME_MRY0T4,_T,_T,2020,29.1,D_PER_1000_B,A\n"
    "BGD,CME_MRY0T4,_T,Q1,2020,40.2,D_PER_1000_B,A\n"
    "BGD,CME_MRY0T4,F,_T,2020,26.9,D_PER_1000_B,A\n"
)
KEPT = "CME_MRY0T4: wealth_quintile Q9 not in the data; values served: Q1 _T"
NONE = "CME_MRY0T4: wealth_quintile Q9 not in the data - returning 0 rows; values served: Q1 _T"
HINT = "select from Q1 _T, or ALL for every value"


def _resp(csv):
    resp = MagicMock()
    resp.status_code = 200
    resp.text = csv
    resp.content = csv.encode()
    resp.raise_for_status = MagicMock()
    return resp


def _fetch(csv=CME_CSV, **kw):
    c = UNICEFSDMXClient()
    c.session = MagicMock()
    c.session.get.return_value = _resp(csv)
    with warnings.catch_warnings(record=True) as caught:
        warnings.simplefilter("always")
        df = c.fetch_indicator("CME_MRY0T4", countries=["BGD"], dataflow="CME", **kw)
    said = [str(w.message) for w in caught if "not in the data" in str(w.message)]
    return df, said


@pytest.mark.parametrize("raw", [False, True])
def test_a_code_not_served_is_dropped_said_and_returned(raw):
    df, said = _fetch(dim_filters={"wealth_quintile": "Q1 Q9"}, return_raw=raw)
    assert said == [KEPT]
    assert df.attrs["warnings"] == [{"code": "filter_not_served", "message": KEPT, "hint": HINT}]
    col = "WEALTH_QUINTILE" if raw else "wealth_quintile"
    assert set(df[col]) == {"Q1"}
    assert df.attrs.get("query_status") is None


@pytest.mark.parametrize("raw", [False, True])
def test_none_served_is_filtered_to_empty_with_the_warning(raw):
    df, said = _fetch(dim_filters={"wealth_quintile": "Q9"}, return_raw=raw)
    assert said == [NONE]
    assert len(df) == 0
    assert df.attrs["query_status"] == "filtered_to_empty"
    assert df.attrs["warnings"] == [{"code": "filter_not_served", "message": NONE, "hint": HINT}]


def test_codes_typed_in_lower_case_are_said_in_upper_case():
    # As served and as Stata says them (DET-44 "lower"), and R (FNS-13) (#479).
    df, said = _fetch(dim_filters={"wealth_quintile": "q1 q9"})
    assert said == [KEPT]
    assert set(df["wealth_quintile"]) == {"Q1"}


def test_several_codes_not_served_are_one_warning():
    df, said = _fetch(dim_filters={"wealth_quintile": "Q1+Q8+Q9"})
    assert said == ["CME_MRY0T4: wealth_quintile Q8+Q9 not in the data; values served: Q1 _T"]
    assert [w["code"] for w in df.attrs["warnings"]] == ["filter_not_served"]


def test_an_explicit_sex_not_served():
    df, said = _fetch(sex_disaggregation="M")
    assert said == ["CME_MRY0T4: sex M not in the data - returning 0 rows; values served: F _T"]
    assert df.attrs["warnings"][0]["hint"] == "select from F _T, or ALL for every value"


@pytest.mark.parametrize("value", ["ALL", "all", "Q1", "_T", None])
@pytest.mark.parametrize("raw", [False, True])
def test_served_codes_all_and_the_default_give_no_warning(value, raw):
    df, said = _fetch(dim_filters={"wealth_quintile": value}, return_raw=raw)
    assert said == []
    assert "warnings" not in df.attrs


def test_a_total_that_is_not_served_means_the_default():
    csv = CME_CSV.replace(",_T,2020", ",Q2,2020")  # WEALTH_QUINTILE: no _T
    df, said = _fetch(csv, dim_filters={"wealth_quintile": "_T"})
    assert said == []
    assert "warnings" not in df.attrs


@pytest.mark.parametrize("raw", [False, True])
def test_after_an_earlier_selection_empties_one_warning(raw):
    # sex M is not served, so no rows are left when wealth is selected: Q1 is
    # served, and no second warning says it is not (review of #471; as R
    # FNS-08 and Stata, which stops at _N == 0).
    df, said = _fetch(sex_disaggregation="M", dim_filters={"wealth_quintile": "Q1"},
                      return_raw=raw)
    assert said == ["CME_MRY0T4: sex M not in the data - returning 0 rows; values served: F _T"]
    assert [w["code"] for w in df.attrs["warnings"]] == ["filter_not_served"]
    assert len(df) == 0


def test_with_dimension_absent_both_in_order():
    df, said = _fetch(dim_filters={"wealth_quintile": "Q9", "residence": "U"})
    assert said == [NONE]
    assert [w["code"] for w in df.attrs["warnings"]] == ["filter_not_served", "dimension_absent"]


@pytest.mark.parametrize("raw", [False, True])
def test_with_dimension_absent_in_dimension_order(raw):
    # Age (not in the CME file: dimension_absent) comes before wealth (Q9 not
    # served: filter_not_served), with and without raw, as in R FNS-11 and
    # Stata DET-44 "order" (#477).
    df, said = _fetch(age_filter="Y0T4", dim_filters={"wealth_quintile": "Q9"}, return_raw=raw)
    assert said == [NONE]
    assert [w["code"] for w in df.attrs["warnings"]] == ["dimension_absent", "filter_not_served"]
    assert "age" in df.attrs["warnings"][0]["message"].lower()


def _patch_get(monkeypatch):
    import requests

    def get(self, url, *a, **k):
        # Each indicator's own rows: the code is in the request's URL
        ind = "CME_MRY0" if "CME_MRY0." in url or "CME_MRY0/" in url else "CME_MRY0T4"
        csv = CME_CSV.replace("CME_MRY0T4", ind)
        if ind == "CME_MRY0":
            csv = csv.replace(",_T,Q1,", ",_T,Q2,")
        return _resp(csv)

    monkeypatch.setattr(requests.Session, "get", get)


@pytest.mark.parametrize("raw", [False, True])
def test_unicefData_returns_the_warning(monkeypatch, raw):
    from unicefdata import unicefData

    _patch_get(monkeypatch)
    with warnings.catch_warnings(record=True) as caught:
        warnings.simplefilter("always")
        df = unicefData("CME_MRY0T4", countries=["BGD"], wealth="Q1 Q9", raw=raw)
    assert [str(w.message) for w in caught if "not in the data" in str(w.message)] == [KEPT]
    assert df.attrs["warnings"] == [{"code": "filter_not_served", "message": KEPT, "hint": HINT}]


def test_unicefData_filtered_to_empty_keeps_the_warning(monkeypatch):
    from unicefdata import unicefData

    _patch_get(monkeypatch)
    with warnings.catch_warnings():
        warnings.simplefilter("ignore")
        df = unicefData("CME_MRY0T4", countries=["BGD"], wealth="Q9")
    assert len(df) == 0
    assert [w["code"] for w in df.attrs["warnings"]] == ["filter_not_served"]


def test_two_indicators_one_emptied_both_said(monkeypatch):
    # Q1 is served by CME_MRY0T4 only: CME_MRY0 is emptied by the selection,
    # and its warning is kept with the other's rows (it was lost: only frames
    # with rows passed their warnings on).
    from unicefdata import unicefData

    _patch_get(monkeypatch)
    with warnings.catch_warnings(record=True) as caught:
        warnings.simplefilter("always")
        df = unicefData(["CME_MRY0T4", "CME_MRY0"], countries=["BGD"], wealth="Q1")
    said = [str(w.message) for w in caught if "not in the data" in str(w.message)]
    assert said == [
        "CME_MRY0: wealth_quintile Q1 not in the data - returning 0 rows; values served: Q2 _T",
    ]
    assert set(df["indicator"]) == {"CME_MRY0T4"}
    assert [(w["code"], w["message"].split(":")[0]) for w in df.attrs["warnings"]] == [
        ("filter_not_served", "CME_MRY0"),
    ]


@pytest.mark.parametrize("raw", [False, True])
def test_two_indicators_each_ones_warnings_together_in_order(monkeypatch, raw):
    # Each indicator's warnings in dimension order, the indicators in the
    # order requested, with and without raw; as R FNS-12 and Stata DET-44
    # "indord"/"rawindord" (#477). CME_MRY0 serves Q2, not Q1.
    from unicefdata import unicefData

    _patch_get(monkeypatch)
    with warnings.catch_warnings(record=True):
        warnings.simplefilter("always")
        df = unicefData(["CME_MRY0T4", "CME_MRY0"], countries=["BGD"], wealth="Q1 Q2",
                        age="Y0T4", raw=raw)
    # age (absent) before wealth (not served): the dimension order, not the
    # kind (review of #483)
    assert [(w["code"], re.match(r"[A-Z0-9_]+", w["message"]).group()) for w in df.attrs["warnings"]] == [
        ("dimension_absent", "CME_MRY0T4"),
        ("filter_not_served", "CME_MRY0T4"),
        ("dimension_absent", "CME_MRY0"),
        ("filter_not_served", "CME_MRY0"),
    ]


def test_raw_a_total_one_indicator_does_not_serve_keeps_its_rows(monkeypatch):
    # raw applies no default: an explicit _T that an indicator does not serve
    # keeps all that indicator's rows, whatever another indicator serves
    # (#478; R FNS-09, Stata DET-44 "rawtot" and "rawage").
    import requests

    from unicefdata import unicefData

    def get(self, url, *a, **k):
        if "CME_MRY0." in url or "CME_MRY0/" in url:
            csv = CME_CSV.replace("CME_MRY0T4", "CME_MRY0")
            csv = csv.replace(",_T,_T,", ",_T,Q2,").replace(",F,_T,", ",F,Q3,")
        else:
            csv = CME_CSV
        return _resp(csv)

    monkeypatch.setattr(requests.Session, "get", get)
    with warnings.catch_warnings(record=True) as caught:
        warnings.simplefilter("always")
        df = unicefData(["CME_MRY0T4", "CME_MRY0"], countries=["BGD"], wealth="_T", raw=True)
    assert [str(w.message) for w in caught if "not in the data" in str(w.message)] == []
    got = sorted(zip(df["INDICATOR"], df["WEALTH_QUINTILE"]))
    assert got == [("CME_MRY0", "Q1"), ("CME_MRY0", "Q2"), ("CME_MRY0", "Q3"),
                   ("CME_MRY0T4", "_T"), ("CME_MRY0T4", "_T")]


def test_raw_an_age_total_not_served_keeps_every_age():
    # Without raw an age _T that is not served means the default age; raw has
    # no defaults, so every age is kept (#478; R FNS-10, Stata DET-44 "rawage")
    csv = ("REF_AREA,INDICATOR,SEX,AGE,TIME_PERIOD,OBS_VALUE,UNIT_MEASURE\n"
           "BGD,CME_MRY0T4,_T,Y0T4,2020,29.1,PCNT\n"
           "BGD,CME_MRY0T4,_T,Y15T49,2020,12.0,PCNT\n")
    df, said = _fetch(csv, age_filter="_T", return_raw=True)
    assert said == []
    assert sorted(df["AGE"]) == ["Y0T4", "Y15T49"]
