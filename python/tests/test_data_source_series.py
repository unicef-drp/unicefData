"""data_source is not part of a series, and ties are kept and said (#473).

data_source says where a number comes from, not what is measured. Its values
are survey rounds ("Demographic and Health Survey 2011", MNCH_SRC_2917), so
with it in the series key (Python and R since #274) nearly every series had
one observation, and circa, latest and mrv returned every survey; Stata left
it out but kept one of two rows in a tied year by sort order. JP's decision
on #473: data_source leaves the key in all three languages; every row of
the chosen period is kept (never one by row order); and two sources in one
country-year always raise no_total_served, where data_source is a dimension
(HIV_AIDS, MNCH, FUNCTIONAL_DIFF) and where it is an attribute (the other
dataflows), because a choice is still needed to get one value per country.
The same in R (test-data-source-series.R) and Stata (QA DET-47). Offline.
"""
import warnings

import pandas as pd

from unicefdata.unicefdata import (
    _apply_circa, _apply_latest, _apply_mrv, _no_total_served, _series_key,
)

DHS = "Demographic and Health Survey"
MICS = "Multiple Indicator Cluster Survey"


def _frame(rows):
    return pd.DataFrame(rows, columns=["iso3", "indicator", "sex", "period", "data_source", "value"])


# Uganda: DHS 2006, 2011 and 2016, and a MICS in 2016
ROWS = [
    ("UGA", "X", "_T", 2006.0, f"{DHS} 2006", 40.0),
    ("UGA", "X", "_T", 2011.0, f"{DHS} 2011", 45.0),
    ("UGA", "X", "_T", 2016.0, f"{DHS} 2016", 52.0),
    ("UGA", "X", "_T", 2016.0, f"{MICS} 2016", 50.0),
]
DIMS = ["sex", "data_source"]


def _pairs(out):
    return sorted(zip(out["period"], out["data_source"]))


def test_data_source_is_not_in_the_key():
    assert _series_key(_frame(ROWS), DIMS) == ["iso3", "indicator", "sex"]


def test_latest_is_the_latest_year_across_sources_with_the_tie_kept():
    # It returned all four rows (one series per survey)
    out = _apply_latest(_frame(ROWS), DIMS)
    assert _pairs(out) == [(2016.0, f"{DHS} 2016"), (2016.0, f"{MICS} 2016")]


def test_mrv_counts_years_not_rows():
    out = _apply_mrv(_frame(ROWS), 2, DIMS)
    assert _pairs(out) == [(2011.0, f"{DHS} 2011"), (2016.0, f"{DHS} 2016"),
                           (2016.0, f"{MICS} 2016")]
    assert _pairs(_apply_mrv(_frame(ROWS), 1, DIMS)) == _pairs(_apply_latest(_frame(ROWS), DIMS))


def test_circa_is_the_nearest_year_across_sources_with_the_tie_kept():
    with warnings.catch_warnings():
        warnings.simplefilter("ignore")
        assert _pairs(_apply_circa(_frame(ROWS), [2015], DIMS)) == [
            (2016.0, f"{DHS} 2016"), (2016.0, f"{MICS} 2016")]
        assert _pairs(_apply_circa(_frame(ROWS), [2012], DIMS)) == [(2011.0, f"{DHS} 2011")]


def test_the_other_dimensions_still_make_series():
    rows = ROWS + [("UGA", "X", "F", 2011.0, f"{DHS} 2011", 47.0)]
    out = _apply_latest(_frame(rows), DIMS)
    assert sorted(zip(out["sex"], out["period"])) == [("F", 2011.0), ("_T", 2016.0), ("_T", 2016.0)]


def test_a_tie_with_one_source_keeps_one_row():
    out = _apply_latest(_frame(ROWS[:3]), DIMS)
    assert _pairs(out) == [(2016.0, f"{DHS} 2016")]


def _said(df, dims):
    with warnings.catch_warnings(record=True) as caught:
        warnings.simplefilter("always")
        out = _no_total_served(df, dims)
    return [str(w.message) for w in caught if "has no total" in str(w.message)], out


def test_the_tie_after_latest_is_said():
    said, w = _said(_apply_latest(_frame(ROWS), DIMS), DIMS)
    assert said == ["X: data_source has no total; 1 country-year has 2 values"]
    assert w[0]["hint"] == (f"data_source: {DHS} 2016, {MICS} 2016 (UGA 2016); "
                            "keep one by filtering data_source after the download")


def test_data_source_as_an_attribute_is_said_too():
    # A dataflow whose schema has DATA_SOURCE as an attribute: dims lack it
    said, _ = _said(_apply_latest(_frame(ROWS), ["sex"]), ["sex"])
    assert said == ["X: data_source has no total; 1 country-year has 2 values"]


# --- Through unicefData ----------------------------------------------------

def _serve(monkeypatch, csv):
    from unittest.mock import MagicMock

    import requests

    def get(self, url, *a, **k):
        resp = MagicMock()
        resp.status_code = 200
        resp.text = csv
        resp.content = csv.encode()
        resp.raise_for_status = MagicMock()
        return resp

    monkeypatch.setattr(requests.Session, "get", get)


def _call(indicator, **kw):
    from unicefdata import unicefData

    with warnings.catch_warnings(record=True) as caught:
        warnings.simplefilter("always")
        df = unicefData(indicator, countries=["UGA"], **kw)
    return df, [str(w.message) for w in caught if "has no total" in str(w.message)]


def test_unicefData_latest_across_sources(monkeypatch):
    # HIV_AIDS: DATA_SOURCE is a dimension
    header = "REF_AREA,INDICATOR,SEX,AGE,DATA_SOURCE,TIME_PERIOD,OBS_VALUE,UNIT_MEASURE\n"
    _serve(monkeypatch, header + "".join(
        f"UGA,HVA_PREV_KNOW,F,Y15T49,{src},{yr},{v},PCNT\n"
        for src, yr, v in [(f"{DHS} 2006", 2006, 30), (f"{DHS} 2016", 2016, 40),
                           (f"{MICS} 2016", 2016, 41)]))
    df, said = _call("HVA_PREV_KNOW", latest=True)
    assert sorted(df["data_source"]) == [f"{DHS} 2016", f"{MICS} 2016"]
    assert said == ["HVA_PREV_KNOW: data_source has no total; 1 country-year has 2 values"]
    assert [w["code"] for w in df.attrs["warnings"]] == ["no_total_served"]


def test_unicefData_data_source_attribute(monkeypatch):
    # CME: DATA_SOURCE is an attribute; two sources in 2016 are said
    header = "REF_AREA,INDICATOR,SEX,TIME_PERIOD,OBS_VALUE,UNIT_MEASURE,DATA_SOURCE\n"
    _serve(monkeypatch, header + "".join(
        f"UGA,CME_MRY0T4,_T,{yr},{v},D_PER_1000,{src}\n"
        for src, yr, v in [("IGME", 2015, 50), ("IGME", 2016, 48), ("DHS", 2016, 47)]))
    df, said = _call("CME_MRY0T4", latest=True)
    assert sorted(df["data_source"]) == ["DHS", "IGME"]
    assert said == ["CME_MRY0T4: data_source has no total; 1 country-year has 2 values"]


def test_circa_two_targets_keep_a_tied_year_once():
    # DHS and MICS 2016 are nearest both 2015 and 2017: two rows, not 1 or 4
    rows = [r for r in ROWS if r[3] == 2016.0]
    with warnings.catch_warnings():
        warnings.simplefilter("ignore")
        out = _apply_circa(_frame(rows), [2015, 2017], DIMS)
    assert _pairs(out) == [(2016.0, f"{DHS} 2016"), (2016.0, f"{MICS} 2016")]


def test_other_dimensions_are_judged_with_data_source_in_the_key():
    # service_type A and B from two different sources: not a service_type
    # split (the rows differ in data_source too), nor a data_source split
    base = {"iso3": "UGA", "indicator": "X", "period": 2011.0, "value": 1.0}
    df = pd.DataFrame([dict(base, service_type="A", data_source="DHS"),
                       dict(base, service_type="B", data_source="AIS")])
    dims = ["service_type", "data_source"]
    assert _said(df, dims) == ([], [])
    # one source: service_type splits the year
    said, _ = _said(df.assign(data_source="DHS"), dims)
    assert said == ["X: service_type has no total; 1 country-year has 2 values"]
