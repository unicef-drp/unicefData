"""circa, latest and mrv prefer the source with data_source_priority 1 in a
calendar year (#480, option 2).

NUTRITION marks with 0 a second survey in the same calendar year that the
custodian does not prefer; each such year has exactly one 1. latest took
the later month: PAK NT_BF_CBF_12_15 gave NNS 2018-09 (68.4, priority 0),
not DHS 2018-02 (69.6, priority 1). Now, with circa, latest or mrv, in a
series and calendar year where a priority 1 row has a value, the priority 0
rows are set aside before the choice, and source_priority_used names them
where that year is chosen. Without these options every row is returned; a
year with no 1 and a dataflow without the attribute are left alone (raw
does not take these options).
R twin: test-source-priority.R; Stata: QA DET-49. Offline.
"""
import warnings
from unittest.mock import MagicMock

import pytest
import requests

from unicefdata import unicefData

HDR = ("REF_AREA,INDICATOR,SEX,AGE,WEALTH_QUINTILE,RESIDENCE,MATERNAL_EDU_LVL,HEAD_OF_HOUSE,"
       "TIME_PERIOD,OBS_VALUE,UNIT_MEASURE,DATA_SOURCE,DATA_SOURCE_PRIORITY,OBS_STATUS\n")
ROW = "{c},NT_BF_CBF_12_15,{x},_T,_T,_T,_T,_T,{t},{v},PCNT,{s},{p},A\n"
def _row(c, t, v, s, p, x="_T"):
    return ROW.format(c=c, t=t, v=v, s=s, p=p, x=x)


NUT = HDR + "".join(_row(**r) for r in [
    dict(c="PAK", t="2018-02", v="69.6", s="Pakistan DHS 2017-18", p="1"),
    dict(c="PAK", t="2018-09", v="68.4", s="Pakistan NNS 2018", p="0"),
    dict(c="PAK", t="2013-01", v="70.1", s="Pakistan DHS 2012-13", p="1"),
])
MSG = ("NT_BF_CBF_12_15: a source with data_source_priority 1 was used over another "
       "in the same year for 1 of 1 countries")
HINT = "PAK 2018: Pakistan NNS 2018 -> Pakistan DHS 2017-18"


def _get(monkeypatch, csv, countries=("PAK",), **kw):
    def get(self, url, *a, **k):
        resp = MagicMock()
        resp.status_code = 200
        resp.text = csv
        resp.content = csv.encode()
        resp.raise_for_status = MagicMock()
        return resp

    monkeypatch.setattr(requests.Session, "get", get)
    with warnings.catch_warnings(record=True) as caught:
        warnings.simplefilter("always")
        df = unicefData("NT_BF_CBF_12_15", countries=list(countries), **kw)
    said = [str(w.message) for w in caught if "data_source_priority 1" in str(w.message)]
    return df, said


def _codes(df):
    return [w["code"] for w in df.attrs.get("warnings", [])]


@pytest.mark.parametrize("opt", [dict(latest=True), dict(mrv=1)])
def test_latest_and_mrv_take_the_preferred_source(monkeypatch, opt):
    df, said = _get(monkeypatch, NUT, **opt)
    assert list(df["value"]) == [69.6]
    assert list(df["data_source"]) == ["Pakistan DHS 2017-18"]
    assert said == [MSG]
    w = [w for w in df.attrs["warnings"] if w["code"] == "source_priority_used"]
    assert w == [{"code": "source_priority_used", "message": MSG, "hint": HINT}]


def test_circa_takes_the_preferred_source(monkeypatch):
    # 2019: NNS 2018-09 is nearer than DHS 2018-02; the year is 2018 either way
    df, said = _get(monkeypatch, NUT, year=2019, circa=True)
    assert list(df["value"]) == [69.6]
    assert said == [MSG]
    assert _codes(df) == ["circa_year_used", "source_priority_used"]


def test_mrv_2_keeps_both_years_the_preferred_one_in_2018(monkeypatch):
    df, said = _get(monkeypatch, NUT, mrv=2)
    assert sorted(df["value"]) == [69.6, 70.1]
    assert said == [MSG]


def test_without_these_options_every_row(monkeypatch):
    df, said = _get(monkeypatch, NUT)
    assert sorted(df["value"]) == [68.4, 69.6, 70.1]
    assert said == []
    assert "source_priority_used" not in _codes(df)


def test_a_year_not_chosen_is_not_said(monkeypatch):
    # latest is 2021: the 2018 choice does not reach the result
    csv = NUT + _row(c="PAK", t="2021", v="66.0", s="Pakistan MICS 2021", p="1")
    df, said = _get(monkeypatch, csv, latest=True)
    assert list(df["value"]) == [66.0]
    assert said == []


def test_a_year_with_no_priority_1_is_left_alone(monkeypatch):
    csv = HDR + "".join(_row(**r) for r in [
        dict(c="PAK", t="2018-02", v="69.6", s="Pakistan DHS 2017-18", p="0"),
        dict(c="PAK", t="2018-09", v="68.4", s="Pakistan NNS 2018", p="0"),
    ])
    df, said = _get(monkeypatch, csv, latest=True)
    assert list(df["value"]) == [68.4]
    assert said == []


def test_a_preferred_row_with_no_value_does_not_set_the_other_aside(monkeypatch):
    csv = HDR + "".join(_row(**r) for r in [
        dict(c="PAK", t="2018-02", v="", s="Pakistan DHS 2017-18", p="1"),
        dict(c="PAK", t="2018-09", v="68.4", s="Pakistan NNS 2018", p="0"),
    ])
    df, said = _get(monkeypatch, csv, latest=True)
    assert list(df["value"]) == [68.4]
    assert said == []


def test_a_disaggregated_series_and_two_countries(monkeypatch):
    # sex F in PAK 2018 is its own series: its MICS row is not "used over"
    # NNS, so the hint names DHS alone; BGD has one survey: 1 of 2 countries
    # (review of #484; as R SPRI-08 and Stata DET-49 "sex")
    csv = NUT + "".join(_row(**r) for r in [
        dict(c="PAK", t="2018-05", v="71.0", s="Pakistan MICS 2018", p="1", x="F"),
        dict(c="BGD", t="2019", v="60.0", s="Bangladesh MICS 2019", p="1"),
    ])
    df, said = _get(monkeypatch, csv, countries=("PAK", "BGD"), latest=True, sex="ALL")
    assert sorted(df["value"]) == [60.0, 69.6, 71.0]
    msg = MSG.replace("1 of 1", "1 of 2")
    assert said == [msg]
    w = [w for w in df.attrs["warnings"] if w["code"] == "source_priority_used"]
    assert w == [{"code": "source_priority_used", "message": msg, "hint": HINT}]


# The preferred survey is the later one of 2018: the plain choice took it too
LATER = HDR + "".join(_row(**r) for r in [
    dict(c="PAK", t="2018-09", v="69.6", s="Pakistan DHS 2017-18", p="1"),
    dict(c="PAK", t="2018-02", v="68.4", s="Pakistan NNS 2018", p="0"),
    dict(c="PAK", t="2013-01", v="70.1", s="Pakistan DHS 2012-13", p="1"),
])


@pytest.mark.parametrize("opt", [dict(latest=True), dict(mrv=1), dict(year=2019, circa=True)])
def test_not_said_where_the_plain_choice_was_the_preferred_row(monkeypatch, opt):
    # Said only where the preference changed the rows returned: in NUTRITION
    # 26 of 28 warnings were of this kind (as R SPRI-09, Stata DET-49
    # "plat", "pmrv1", "pcirca")
    df, said = _get(monkeypatch, LATER, **opt)
    assert list(df["value"]) == [69.6]
    assert said == []
    assert "source_priority_used" not in _codes(df)


@pytest.mark.parametrize("opt", [dict(mrv=3), dict(year=2017, circa=True)])
def test_said_where_an_earlier_survey_set_aside_would_have_been_returned(monkeypatch, opt):
    # mrv=3 would have returned NNS 2018-02 as well; circa 2017 would have
    # taken it, being nearer (as R SPRI-09, Stata DET-49 "pmrv3",
    # "pcirca17")
    df, said = _get(monkeypatch, LATER, **opt)
    assert 68.4 not in list(df["value"])
    assert 69.6 in list(df["value"])
    assert said == [MSG]
    w = [w for w in df.attrs["warnings"] if w["code"] == "source_priority_used"]
    assert w == [{"code": "source_priority_used", "message": MSG, "hint": HINT}]
