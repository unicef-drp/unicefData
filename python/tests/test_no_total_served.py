"""A dimension with no total splits a country-year: said, and returned as the
no_total_served warning (#470).

The spec's warning_codes.no_total_served: two rows share country, period,
indicator and every other dimension and differ only in a dimension that
serves no _T and that no rule narrowed (DATA_SOURCE, SERVICE_TYPE,
VACCINE, ...). A dimension with several values that never splits a
country-year raises nothing. Conformance GET-N10: HVA_PREV_KNOW, UGA, 2011,
the DHS and the AIDS Indicator Survey.

JP's decisions on #470: the dimensions a caller can select are not
candidates (D1: sex F and M would warn everywhere); the hint says to filter
after the download (D2: no option selects data_source); not raised with raw
(D3); on the rows returned, after latest/mrv/circa (D4); at most 5
country-years and 10 values in the hint (D5). One entry per indicator and
dimension. The same in R (test-no-total-served.R) and Stata (QA DET-46).
Offline.
"""
import warnings

import pandas as pd

from unicefdata.unicefdata import _no_total_served

DIMS = ["age", "sex", "wealth_quintile", "residence", "data_source"]
AIS = "AIDS Indicator Survey 2011"
DHS = "Demographic and Health Survey 2011"


def _frame(rows):
    return pd.DataFrame(
        rows, columns=["iso3", "indicator", "sex", "age", "period", "data_source", "value"])


def _run(df, dims=DIMS):
    with warnings.catch_warnings(record=True) as caught:
        warnings.simplefilter("always")
        out = _no_total_served(df, dims)
    said = [str(w.message) for w in caught if "has no total" in str(w.message)]
    return said, out


def _n10():
    # GET-N10's shape: girls and boys, each from two surveys in 2011
    return _frame([
        ("UGA", "HVA_PREV_KNOW", "F", "Y15T49", 2011.0, AIS, 36.0),
        ("UGA", "HVA_PREV_KNOW", "F", "Y15T49", 2011.0, DHS, 38.0),
        ("UGA", "HVA_PREV_KNOW", "M", "Y15T49", 2011.0, AIS, 40.0),
        ("UGA", "HVA_PREV_KNOW", "M", "Y15T49", 2011.0, DHS, 43.0),
    ])


def test_two_sources_in_one_year_are_said_and_returned():
    said, w = _run(_n10())
    text = "HVA_PREV_KNOW: data_source has no total; 1 country-year has 2 values"
    assert said == [text]
    assert w == [{
        "code": "no_total_served", "message": text,
        "hint": f"data_source: {AIS}, {DHS} (UGA 2011); "
                "keep one by filtering data_source after the download",
    }]


def test_one_source_a_year_is_silent():
    # Several values, never two in one country-year: the usual case
    df = _frame([
        ("UGA", "X", "F", "Y15T49", 2011.0, AIS, 1.0),
        ("UGA", "X", "F", "Y15T49", 2016.0, DHS, 2.0),
        ("KEN", "X", "F", "Y15T49", 2011.0, DHS, 3.0),
    ])
    assert _run(df) == ([], [])


def test_rows_that_differ_in_another_dimension_too_are_not_a_split():
    # Girls from one survey, boys from the other: the rows differ in sex as
    # well, so data_source does not split a series (review of #474; R
    # NTS-11, Stata DET-46 "other"). Grouping by country and year alone
    # would warn here.
    df = _frame([
        ("UGA", "X", "F", "Y15T49", 2011.0, AIS, 1.0),
        ("UGA", "X", "M", "Y15T49", 2011.0, DHS, 2.0),
    ])
    assert _run(df) == ([], [])


def test_a_missing_value_in_the_key_is_a_value_like_any_other():
    # Two rows with no sex share a series; one with no sex and one with F do
    # not (review of #474; R NTS-12). groupby's default would drop the rows
    # with no sex and say nothing.
    nan = float("nan")
    df = _frame([
        ("UGA", "X", nan, "Y15T49", 2011.0, AIS, 1.0),
        ("UGA", "X", nan, "Y15T49", 2011.0, DHS, 2.0),
    ])
    said, _ = _run(df)
    assert said == ["X: data_source has no total; 1 country-year has 2 values"]
    df = _frame([
        ("UGA", "X", nan, "Y15T49", 2011.0, AIS, 1.0),
        ("UGA", "X", "F", "Y15T49", 2011.0, DHS, 2.0),
    ])
    assert _run(df) == ([], [])


def test_a_selectable_dimension_with_no_total_is_silent():
    # sex F and M split every country-year; sex is an option (D1)
    df = _frame([
        ("UGA", "X", "F", "Y15T49", 2011.0, DHS, 1.0),
        ("UGA", "X", "M", "Y15T49", 2011.0, DHS, 2.0),
    ])
    assert _run(df) == ([], [])


def test_a_dimension_that_serves_a_total_is_silent():
    df = _frame([
        ("UGA", "X", "F", "Y15T49", 2011.0, "_T", 1.0),
        ("UGA", "X", "F", "Y15T49", 2011.0, DHS, 2.0),
    ])
    assert _run(df) == ([], [])


def test_no_schema_only_data_source():
    # Without a schema the dimensions are unknown, but data_source is always
    # a candidate (#473): two sources in one year still need a choice
    said, _ = _run(_n10(), dims=[])
    assert said == ["HVA_PREV_KNOW: data_source has no total; 1 country-year has 2 values"]
    df = _n10().assign(data_source=DHS, service_type=["A", "B", "A", "B"])
    assert _run(df, dims=[]) == ([], [])


def test_one_entry_per_indicator():
    df = pd.concat([
        _n10().assign(indicator="B"),
        _frame([("UGA", "A", "F", "Y15T49", 2011.0, DHS, 1.0)]),
        _n10().assign(indicator="C", data_source=[AIS, "Other 2011", AIS, "Other 2011"]),
    ], ignore_index=True)
    said, w = _run(df)
    assert [x["message"].split(":")[0] for x in w] == ["B", "C"]
    assert len(said) == 2
    assert w[1]["hint"].startswith(f"data_source: {AIS}, Other 2011 (UGA 2011);")


def test_the_counts_and_the_caps():
    # 7 country-years, 12 values; one country-year has 3 values
    rows = []
    for i in range(7):
        for s in (2 * i, 2 * i + 1):
            rows.append((f"C{i}", "X", "F", "Y15T49", 2011.0, f"S{s:02d}", 1.0))
    rows.append(("C0", "X", "F", "Y15T49", 2011.0, "S99", 1.0))
    said, w = _run(_frame(rows))
    assert said == ["X: data_source has no total; 7 country-years have 2 to 3 values"]
    hint = w[0]["hint"]
    assert hint.startswith("data_source: S00, S01, S02, S03, S04, S05, S06, S07, S08, S09, "
                           "and 5 more (C0 2011, C1 2011, C2 2011, C3 2011, C4 2011, and 2 more);")


def test_the_period_is_written_as_in_the_other_hints():
    df = _n10().assign(period=2011.5)
    _, w = _run(df)
    assert "(UGA 2011.5)" in w[0]["hint"]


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


HEADER = "REF_AREA,INDICATOR,SEX,AGE,DATA_SOURCE,TIME_PERIOD,OBS_VALUE,UNIT_MEASURE\n"


def _call(**kw):
    from unicefdata import unicefData

    with warnings.catch_warnings(record=True) as caught:
        warnings.simplefilter("always")
        df = unicefData("HVA_PREV_KNOW", countries=["UGA"], **kw)
    said = [str(w.message) for w in caught if "has no total" in str(w.message)]
    return df, said


def test_unicefData_returns_the_warning(monkeypatch):
    _serve(monkeypatch, HEADER + "".join(
        f"UGA,HVA_PREV_KNOW,{sex},Y15T49,{src},2011,{v},PCNT\n"
        for sex, src, v in [("F", AIS, 36), ("F", DHS, 38), ("M", AIS, 40), ("M", DHS, 43)]))
    df, said = _call()
    assert len(df) == 4
    assert said == ["HVA_PREV_KNOW: data_source has no total; 1 country-year has 2 values"]
    assert [w["code"] for w in df.attrs["warnings"]] == ["no_total_served"]
    assert df.attrs["warnings"][0]["hint"] == (
        f"data_source: {AIS}, {DHS} (UGA 2011); "
        "keep one by filtering data_source after the download")


def test_unicefData_raw_is_silent(monkeypatch):
    # A contract test: raw returns before any post-processing, so this cannot
    # fail through the no_total_served step itself (its old "if not raw"
    # guard was dead code, removed in #479); it fails if raw ever reaches
    # the post-processing.
    _serve(monkeypatch, HEADER + "".join(
        f"UGA,HVA_PREV_KNOW,F,Y15T49,{src},2011,{v},PCNT\n" for src, v in [(AIS, 36), (DHS, 38)]))
    df, said = _call(raw=True)
    assert len(df) == 2
    assert said == []
    assert "no_total_served" not in [w["code"] for w in df.attrs.get("warnings") or []]


def test_unicefData_judges_the_rows_returned(monkeypatch):
    # AIS and DHS in 2011, DHS in 2014: two sources in 2011. latest keeps the
    # latest year across sources (DHS 2014, #473), so no year is split (D4).
    _serve(monkeypatch, HEADER + "".join(
        f"UGA,HVA_PREV_KNOW,F,Y15T49,{src},{yr},{v},PCNT\n"
        for src, yr, v in [("AIS", 2011, 36), ("DHS", 2011, 38), ("DHS", 2014, 40)]))
    _, said = _call()
    assert len(said) == 1
    df, said = _call(latest=True)
    assert list(df["period"]) == [2014.0]
    assert said == []
