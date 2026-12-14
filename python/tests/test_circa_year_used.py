"""circa returned another year: said, and returned as the circa_year_used
warning (#469).

The spec's status_by_option.circa ("Warning circa_year_used names each
substitution") and warning_codes.circa_year_used; conformance GET-Y01. A
substitution is a row whose year differs from its target: floor(period) !=
target, so 2016.5 for 2016 is the year asked for and 2015.917 is not (JP's
D1 on #469). One entry per indicator (D2): the message "<indicator>: circa
used another year than requested for <n> of <m> countries", the hint the
substitutions per country and target ("BGD 2016 -> 2015.917/2014.5"), at
most 20, then "and N more" (D3). The same in R (test-circa-year-used.R) and
Stata (QA DET-45). Offline.
"""
import warnings

import pandas as pd

from unicefdata.unicefdata import _apply_circa


def _frame(rows):
    return pd.DataFrame(rows, columns=["iso3", "indicator", "sex", "period", "value"])


def _run(df, targets):
    with warnings.catch_warnings(record=True) as caught:
        warnings.simplefilter("always")
        out = _apply_circa(df, targets)
    said = [str(w.message) for w in caught if "circa used" in str(w.message)]
    return out, said, out.attrs.get("circa_warnings", [])


def test_a_substitution_is_said_and_returned():
    df = _frame([
        ("BGD", "NT_ANT_HAZ_NE2", "_T", 2015.917, 30.0),
        ("BGD", "NT_ANT_HAZ_NE2", "_T", 2019.0, 28.0),
    ])
    out, said, w = _run(df, [2016])
    assert list(out["period"]) == [2015.917]
    text = "NT_ANT_HAZ_NE2: circa used another year than requested for 1 of 1 countries"
    assert said == [text]
    assert w == [{"code": "circa_year_used", "message": text, "hint": "BGD 2016 -> 2015.917"}]


def test_the_year_asked_for_is_not_a_substitution():
    # 2016 and 2016.5 are both the year 2016
    df = _frame([
        ("BGD", "X", "_T", 2016.0, 1.0), ("ETH", "X", "_T", 2016.5, 2.0),
    ])
    out, said, w = _run(df, [2016])
    assert len(out) == 2
    assert said == [] and w == []


def test_only_the_countries_substituted_are_listed():
    df = _frame([
        ("BGD", "X", "_T", 2016.0, 1.0),
        ("ETH", "X", "_T", 2014.0, 2.0),
        ("NPL", "X", "_T", 2018.25, 3.0),
    ])
    _, said, w = _run(df, [2016])
    assert said == ["X: circa used another year than requested for 2 of 3 countries"]
    assert w[0]["hint"] == "ETH 2016 -> 2014; NPL 2016 -> 2018.25"


def test_several_series_of_one_country_are_one_item():
    df = _frame([
        ("BGD", "X", "F", 2015.917, 1.0), ("BGD", "X", "M", 2014.5, 2.0),
        ("BGD", "X", "_T", 2015.917, 3.0),
    ])
    _, _, w = _run(df, [2016])
    assert w[0]["hint"] == "BGD 2016 -> 2014.5/2015.917"
    assert w[0]["message"].endswith("for 1 of 1 countries")


def test_each_target_of_a_range_is_its_own_item():
    # One observation nearest both ends: it substitutes for both
    df = _frame([("BGD", "X", "_T", 2015.0, 1.0)])
    out, _, w = _run(df, [2010, 2020])
    assert len(out) == 1
    assert w[0]["hint"] == "BGD 2010 -> 2015; BGD 2020 -> 2015"


def test_one_entry_per_indicator():
    df = _frame([
        ("BGD", "A", "_T", 2014.0, 1.0), ("BGD", "B", "_T", 2016.0, 2.0),
        ("BGD", "C", "_T", 2017.0, 3.0),
    ])
    _, said, w = _run(df, [2016])
    assert [x["message"].split(":")[0] for x in w] == ["A", "C"]
    assert len(said) == 2


def test_the_hint_lists_at_most_20():
    isos = [f"C{i:02d}" for i in range(25)]
    df = _frame([(iso, "X", "_T", 2014.0, 1.0) for iso in isos])
    _, _, w = _run(df, [2016])
    items = w[0]["hint"].split("; ")
    assert len(items) == 21
    assert items[0] == "C00 2016 -> 2014" and items[19] == "C19 2016 -> 2014"
    assert items[20] == "and 5 more"
    assert w[0]["message"].endswith("for 25 of 25 countries")


def test_unicefData_returns_the_warning(monkeypatch):
    from unittest.mock import MagicMock

    import requests

    from unicefdata import unicefData

    csv = (
        "REF_AREA,INDICATOR,SEX,TIME_PERIOD,OBS_VALUE,UNIT_MEASURE\n"
        "BGD,NT_ANT_HAZ_NE2,_T,2015-11,30.0,PCNT\n"
        "BGD,NT_ANT_HAZ_NE2,_T,2019,28.0,PCNT\n"
    )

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
        df = unicefData("NT_ANT_HAZ_NE2", countries=["BGD"], year=2016, circa=True)
    said = [str(w.message) for w in caught if "circa used" in str(w.message)]
    assert said == ["NT_ANT_HAZ_NE2: circa used another year than requested for 1 of 1 countries"]
    assert [w["code"] for w in df.attrs["warnings"]] == ["circa_year_used"]
    assert df.attrs["warnings"][0]["hint"] == "BGD 2016 -> 2015.917"


def test_two_periods_written_alike_are_listed_once():
    # 2015.9166 and 2015.9171 differ, but the hint writes both 2015.917: it
    # is listed once, as R (CYU-10) and Stata do (#479). Stata's
    # _unicef_circa_used de-duplicates after formatting; no Stata test, as
    # Stata reads a period as year + month/12, which never writes alike.
    df = _frame([
        ("BGD", "X", "F", 2015.9166, 1.0),
        ("BGD", "X", "M", 2015.9171, 2.0),
    ])
    _, _, w = _run(df, [2016])
    assert w[0]["hint"] == "BGD 2016 -> 2015.917"


def test_a_missing_period_is_not_another_year():
    # A TIME_PERIOD that did not convert leaves period missing (review of
    # #472): no crash, not in the hint; its country still counts in the
    # denominator, as in R (CYU-09) and Stata. circa itself never returns
    # such a row (#479; Stata DET-45 "missing" reads "1 of 1").
    from unicefdata.unicefdata import _circa_year_used

    picked = pd.DataFrame({
        "iso3": ["BGD", "ETH"], "indicator": ["X", "X"], "sex": ["_T", "_T"],
        "period": [2015.0, float("nan")], "value": [1.0, 2.0],
        "target_year": [2016, 2016],
    })
    with warnings.catch_warnings():
        warnings.simplefilter("ignore")
        w = _circa_year_used(picked)
    assert w == [{"code": "circa_year_used",
                  "message": "X: circa used another year than requested for 1 of 2 countries",
                  "hint": "BGD 2016 -> 2015"}]
    df = _frame([("ETH", "X", "_T", float("nan"), 2.0)])
    _, said, w = _run(df, [2016])
    assert said == [] and w == []
