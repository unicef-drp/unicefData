"""The wide formats merge no observations (plan step W1; spec returns.modes).

Layer L1 (spec conformance.offline_fixtures): the synthetic long table in
spec/fixtures/wide is pivoted with the package's own code and compared with
each expected file, by the rules of conformance.comparison. No network.

Also: every wide format carries geo_type right after country; a dimension
with more than one value stays an id column; wide_indicators with one
indicator pivots, with no warning (GET-F07); wide_attributes is an alias of
wide_dimensions (language_qa); an empty result keeps its id columns
(GET-F05); and two rows for one cell that are not the same observation raise
InvalidRequestError instead of one being kept (pivot_table(aggfunc="first")
until 3.1.0).
"""
from __future__ import annotations

import math
import warnings
from pathlib import Path

import pandas as pd
import pytest
import yaml

from unicefdata.sdmx_client import InvalidRequestError
from unicefdata.unicefdata import _apply_format, _check_format, _empty_wide_frame
from unicefdata.utils import pivot_wide

ROOT = Path(__file__).resolve().parents[2]
SPEC = yaml.safe_load((ROOT / "spec" / "unicefdata_api.yaml").read_text(encoding="utf-8"))
MANIFEST = SPEC["conformance"]["offline_fixtures"]["wide"]
FOLDER = ROOT / MANIFEST["dir"]
TOL = SPEC["conformance"]["comparison"]["tolerance_relative"]


def _read_long() -> pd.DataFrame:
    """long.csv as the long result holds it: codes as text, missing as NaN."""
    df = pd.read_csv(FOLDER / MANIFEST["input"], dtype=str, keep_default_na=False)
    df = df.replace("", float("nan"))
    df["period"] = pd.to_numeric(df["period"])
    df["geo_type"] = pd.to_numeric(df["geo_type"]).astype("int64")
    df["value"] = pd.to_numeric(df["value"])
    return df


def _canon(v) -> str:
    """conventions.canonical_output: doubles with 15 significant digits."""
    if v is None or (isinstance(v, float) and math.isnan(v)):
        return ""
    if isinstance(v, float):
        return f"{v:.15g}"
    return str(v)


def _equal(a: str, b: str) -> bool:
    if a == b:
        return True
    try:
        x, y = float(a), float(b)
    except ValueError:
        return False
    return abs(x - y) <= TOL * max(abs(x), abs(y))


def _compare(got: pd.DataFrame, expected_file: Path) -> list[str]:
    """conformance.comparison: id columns in order, value columns as a set,
    rows in the mode's sort, values within the tolerance."""
    exp = pd.read_csv(expected_file, dtype=str, keep_default_na=False)
    got_cols = [_canon(c) for c in got.columns]
    problems = []
    value_cols = [c for c in exp.columns if c not in SPEC_IDS]
    exp_ids = [c for c in exp.columns if c in SPEC_IDS]
    got_ids = [c for c in got_cols if c in SPEC_IDS]
    if got_ids != exp_ids:
        problems.append(f"id columns {got_ids}, expected {exp_ids}")
    if set(got_cols) - set(got_ids) != set(value_cols):
        problems.append(f"value columns {sorted(set(got_cols) - set(got_ids))}, expected {sorted(value_cols)}")
    if len(got) != len(exp):
        problems.append(f"{len(got)} rows, expected {len(exp)}")
    if problems:
        return problems
    g = got.copy()
    g.columns = got_cols
    for i in range(len(exp)):
        for c in exp.columns:
            a, b = _canon(g.iloc[i][c]), exp.iloc[i][c]
            if not _equal(a, b):
                problems.append(f"row {i + 1}, {c}: {a!r}, expected {b!r}")
                if len(problems) > 5:
                    return problems
    return problems


SPEC_IDS = {"iso3", "country", "geo_type", "period", "indicator", "sex", "wealth_quintile",
            "residence", "education_level", "data_source"}


@pytest.mark.parametrize("out", MANIFEST["outputs"], ids=lambda o: o["file"])
def test_each_wide_format_makes_the_expected_table(out):
    long = _read_long()
    if out.get("indicators"):
        long = long[long["indicator"].isin(out["indicators"])].reset_index(drop=True)
    inds = list(out.get("indicators") or sorted(long["indicator"].unique()))
    with warnings.catch_warnings():
        warnings.simplefilter("error")          # no format warns on this table
        got = _apply_format(long, out["format"], inds, pivot=out.get("pivot"))
    assert _compare(got, FOLDER / out["file"]) == []


@pytest.mark.parametrize("out", [o for o in MANIFEST["outputs"] if o["format"] == "wide_dimensions"],
                         ids=lambda o: o["file"])
def test_wide_attributes_is_wide_dimensions(out):
    """language_qa: wide_attributes = wide_dimensions (L1)."""
    long = _read_long()
    if out.get("indicators"):
        long = long[long["indicator"].isin(out["indicators"])].reset_index(drop=True)
    inds = list(out.get("indicators") or sorted(long["indicator"].unique()))
    a = _apply_format(long, "wide_attributes", inds, pivot=out["pivot"])
    b = _apply_format(long, "wide_dimensions", inds, pivot=out["pivot"])
    pd.testing.assert_frame_equal(a, b)


@pytest.mark.parametrize("fmt", ["wide", "wide_indicators", "wide_dimensions"])
def test_geo_type_right_after_country(fmt):
    long = _read_long()
    got = _apply_format(long, fmt, ["IND_A", "IND_B", "IND_C"],
                        pivot="sex" if fmt == "wide_dimensions" else None)
    assert list(got.columns[:3]) == ["iso3", "country", "geo_type"]


# --- One indicator, the default selections: today's columns plus geo_type ---

def _one_series() -> pd.DataFrame:
    """CME_MRY0T4 for BGD with the default selections: one value per dimension."""
    return pd.DataFrame({
        "iso3": ["BGD"] * 3, "country": ["Bangladesh"] * 3, "period": [2018, 2019, 2020],
        "geo_type": [0] * 3, "indicator": ["CME_MRY0T4"] * 3,
        "indicator_name": ["Under-five mortality rate"] * 3,
        "value": [33.5, 31.9, 30.1], "unit": ["D_PER_1000_B"] * 3,
        "sex": ["_T"] * 3, "wealth_quintile": ["_T"] * 3,
        "obs_status": ["A", "A", "P"], "data_source": ["UN IGME 2023"] * 3,
    })


def test_wide_with_the_default_selections_keeps_todays_columns_plus_geo_type():
    """GET-F01: one row, iso3 country geo_type and the years."""
    got = _apply_format(_one_series(), "wide", ["CME_MRY0T4"])
    assert list(got.columns) == ["iso3", "country", "geo_type", 2018, 2019, 2020]
    assert len(got) == 1


def test_wide_indicators_with_one_indicator_pivots_without_a_warning():
    """GET-F07: it always pivots, one column for the indicator; it returned
    the long table with a "designed for multiple indicators" warning."""
    with warnings.catch_warnings():
        warnings.simplefilter("error")
        got = _apply_format(_one_series(), "wide_indicators", ["CME_MRY0T4"])
    assert list(got.columns) == ["iso3", "country", "geo_type", "period", "CME_MRY0T4"]
    assert got["CME_MRY0T4"].tolist() == [33.5, 31.9, 30.1]


def test_sex_all_stays_an_id_column_in_wide():
    """GET-F02: three sex values; pivot_table kept the first and returned
    one row (the _T value was lost)."""
    df = pd.concat([_one_series().assign(sex=s, value=_one_series()["value"] + i)
                    for i, s in enumerate(["F", "M", "_T"])], ignore_index=True)
    got = _apply_format(df, "wide", ["CME_MRY0T4"])
    assert list(got.columns[:4]) == ["iso3", "country", "geo_type", "sex"]
    assert got["sex"].tolist() == ["F", "M", "_T"]
    assert got[2020].tolist() == [30.1, 31.1, 32.1]


def test_wide_dimensions_keeps_a_second_dimension_apart():
    """GET-F04: pivot sex while wealth has two values: wealth_quintile is an id column."""
    df = pd.concat([_one_series().assign(wealth_quintile=w, value=_one_series()["value"] + i)
                    for i, w in enumerate(["Q1", "Q5"])], ignore_index=True)
    got = _apply_format(df, "wide_dimensions", ["CME_MRY0T4"], pivot="sex")
    assert list(got.columns) == ["iso3", "country", "geo_type", "period", "indicator",
                                 "wealth_quintile", "value__T"]
    assert len(got) == 6


def test_wide_dimensions_pivots_any_dimension():
    """GET-F08: disability_status, which wide_attributes did not allow."""
    df = pd.concat([_one_series().assign(disability_status=d, value=_one_series()["value"] + i)
                    for i, d in enumerate(["PD", "PWD"])], ignore_index=True)
    got = _apply_format(df, "wide_dimensions", ["CME_MRY0T4"], pivot="disability_status")
    assert {"value_PD", "value_PWD"} <= set(got.columns)
    assert "disability_status" not in got.columns


# --- No observation merged: a collision is an error, a duplicate counts once ---

def test_two_rows_for_one_cell_raise_naming_the_cell():
    """Two rows that differ only in obs_status claim one cell: pivot_table kept
    the first. Now an error naming the cell and what differs."""
    df = pd.concat([_one_series(), _one_series().iloc[[2]].assign(value=29.0, obs_status="E")],
                   ignore_index=True)
    with pytest.raises(InvalidRequestError, match=r"iso3=BGD.*period=2020.*obs_status"):
        _apply_format(df, "wide", ["CME_MRY0T4"])


def test_the_same_observation_twice_fills_its_cell_once():
    """keep_duplicates=True keeps exact duplicates; a wide cell holds one."""
    df = pd.concat([_one_series(), _one_series().iloc[[1]]], ignore_index=True)
    got = _apply_format(df, "wide", ["CME_MRY0T4"])
    assert len(got) == 1 and got[2019].tolist() == [31.9]


def test_a_row_with_no_value_fills_no_cell():
    df = pd.concat([_one_series(), _one_series().iloc[[0]].assign(value=float("nan"), obs_status="M")],
                   ignore_index=True)
    got = _apply_format(df, "wide", ["CME_MRY0T4"])
    assert got[2018].tolist() == [33.5]


# --- Empty results, and the checks on format and pivot ---

@pytest.mark.parametrize("fmt,cols", [
    ("wide", ["iso3", "country", "geo_type"]),
    ("wide_indicators", ["iso3", "country", "geo_type", "period"]),
    ("wide_dimensions", ["iso3", "country", "geo_type", "period", "indicator"]),
])
def test_an_empty_result_keeps_its_id_columns(fmt, cols):
    """GET-F05."""
    empty = _one_series().iloc[0:0]
    empty.attrs["query_status"] = "filtered_to_empty"
    got = _apply_format(empty, fmt, ["CME_MRY0T4"], pivot="sex" if fmt == "wide_dimensions" else None)
    assert list(got.columns) == cols and got.empty
    assert got.attrs["query_status"] == "filtered_to_empty"
    assert list(_empty_wide_frame(empty, fmt, ["CME_MRY0T4"]).columns) == cols


def test_an_empty_wide_result_of_several_indicators_has_the_indicator_column():
    empty = _one_series().iloc[0:0]
    got = _empty_wide_frame(empty, "wide", ["CME_MRY0T4", "CME_MRM0"])
    assert list(got.columns) == ["iso3", "country", "geo_type", "indicator"]


@pytest.mark.parametrize("fmt,cols", [
    ("wide", ["iso3", "country", "geo_type"]),
    ("wide_indicators", ["iso3", "country", "geo_type", "period"]),
    ("wide_dimensions", ["iso3", "country", "geo_type", "period", "indicator"]),
])
def test_every_value_missing_keeps_the_id_columns(fmt, cols):
    """GET-F05 also when there are rows but none has a value: no row fills a
    cell, so none is left. It returned a table with no columns; R and Stata
    return the id columns. A row with no value is not "left out" (no warning)."""
    df = _one_series().assign(value=float("nan"))
    df.attrs["query_status"] = "ok"
    with warnings.catch_warnings():
        warnings.simplefilter("error")
        got = _apply_format(df, fmt, ["CME_MRY0T4"], pivot="sex" if fmt == "wide_dimensions" else None)
    assert list(got.columns) == cols and got.empty
    assert got.attrs["query_status"] == "ok"


def test_every_value_missing_of_several_indicators_keeps_the_indicator_column():
    df = pd.concat([_one_series(), _one_series().assign(indicator="CME_MRM0")],
                   ignore_index=True).assign(value=float("nan"))
    got = _apply_format(df, "wide", ["CME_MRY0T4", "CME_MRM0"])
    assert list(got.columns) == ["iso3", "country", "geo_type", "indicator"] and got.empty


def test_no_row_that_can_be_placed_keeps_the_id_columns_with_the_warning():
    """Every period missing: the rows are left out, as the warning says, and
    the id columns stay."""
    df = _one_series().assign(period=float("nan"))
    with pytest.warns(UserWarning, match=r"3 row\(s\) with no period cannot be placed"):
        got = _apply_format(df, "wide", ["CME_MRY0T4"])
    assert list(got.columns) == ["iso3", "country", "geo_type"] and got.empty


def test_an_unknown_format_is_refused():
    with pytest.raises(InvalidRequestError, match="not a format"):
        _check_format("wide_sex", None)


def test_wide_dimensions_needs_a_pivot():
    with pytest.raises(InvalidRequestError, match="needs pivot"):
        _check_format("wide_dimensions", None)


@pytest.mark.parametrize("attr", ["obs_status", "unit", "data_source", "value"])
def test_an_attribute_cannot_be_pivoted(attr):
    with pytest.raises(InvalidRequestError, match="not a disaggregation dimension"):
        _check_format("wide_dimensions", attr)


def test_a_dimension_the_result_lacks_cannot_be_pivoted():
    with pytest.raises(InvalidRequestError, match="not a dimension of the result"):
        _apply_format(_one_series(), "wide_dimensions", ["CME_MRY0T4"], pivot="age")


def test_wide_attributes_is_an_alias():
    assert _check_format("wide_attributes", "sex") == "wide_dimensions"


# --- The public helper follows the same rule ---

def test_utils_pivot_wide_raises_instead_of_keeping_one():
    df = pd.DataFrame({"country_code": ["BGD", "BGD"], "year": [2020, 2020],
                       "indicator_code": ["X", "X"], "value": [1.0, 2.0]})
    with pytest.raises(ValueError, match="two different values"):
        pivot_wide(df)


def test_utils_pivot_wide_counts_a_duplicate_once():
    df = pd.DataFrame({"country_code": ["BGD", "BGD", "NPL"], "year": [2020, 2020, 2020],
                       "indicator_code": ["X", "X", "X"], "value": [1.0, 1.0, 3.0]})
    got = pivot_wide(df)
    assert got["X"].tolist() == [1.0, 3.0]


# --- Two sources in one cell (#476): the row group splits by source ---

def _two_sources() -> pd.DataFrame:
    """HIV_AIDS-like: BGD has a DHS and an AIS value for 2019 (one cell, two
    sources), DHS alone in 2018 and MICS alone in 2020; NPL one source a year."""
    rows = [("BGD", 2018, "DHS", 38.0), ("BGD", 2019, "DHS", 37.0), ("BGD", 2019, "AIS", 36.0),
            ("BGD", 2020, "MICS", 35.0), ("NPL", 2018, "DHS", 20.0), ("NPL", 2019, "MICS", 19.0)]
    return pd.DataFrame({
        "iso3": [r[0] for r in rows], "country": [{"BGD": "Bangladesh", "NPL": "Nepal"}[r[0]] for r in rows],
        "period": [r[1] for r in rows], "geo_type": [0] * len(rows),
        "indicator": ["HVA_PREV"] * len(rows), "value": [r[3] for r in rows],
        "sex": ["_T"] * len(rows), "obs_status": ["A"] * len(rows),
        "data_source": [r[2] for r in rows],
    })


def test_wide_splits_the_row_group_two_sources_share_and_labels_every_row():
    """#476 D2: BGD gets one row per source, each with its real source (DHS
    2018 sits on the DHS row); NPL, with no shared cell, one row and an empty
    data_source. pivot_table kept the DHS 2019 value and dropped AIS."""
    got = _apply_format(_two_sources(), "wide", ["HVA_PREV"])
    assert list(got.columns) == ["iso3", "country", "geo_type", "data_source", 2018, 2019, 2020]
    bgd = got[got["iso3"] == "BGD"].set_index("data_source")
    assert bgd.loc["AIS", 2019] == 36.0 and pd.isna(bgd.loc["AIS", 2018])
    assert bgd.loc["DHS", 2018] == 38.0 and bgd.loc["DHS", 2019] == 37.0
    assert bgd.loc["MICS", 2020] == 35.0
    npl = got[got["iso3"] == "NPL"]
    assert len(npl) == 1 and pd.isna(npl["data_source"].iloc[0])
    assert npl[[2018, 2019]].values.tolist() == [[20.0, 19.0]]


def test_wide_indicators_splits_only_the_period_with_two_sources():
    got = _apply_format(_two_sources(), "wide_indicators", ["HVA_PREV"])
    assert list(got.columns) == ["iso3", "country", "geo_type", "period", "data_source", "HVA_PREV"]
    b19 = got[(got["iso3"] == "BGD") & (got["period"] == 2019)]
    assert sorted(b19["data_source"]) == ["AIS", "DHS"]
    others = got[~((got["iso3"] == "BGD") & (got["period"] == 2019))]
    assert others["data_source"].isna().all() and len(others) == 4


def test_no_data_source_column_where_no_cell_has_two_sources():
    df = _two_sources()
    df = df[df["data_source"] != "AIS"]
    got = _apply_format(df, "wide", ["HVA_PREV"])
    assert "data_source" not in got.columns and len(got) == 2


def test_the_same_value_under_two_sources_is_still_two_rows():
    """Identical values under two source codes (185 such cells in MNCH) are
    two observations of two sources, as no_total_served says: split, not one."""
    df = _two_sources()
    df.loc[df["data_source"] == "AIS", "value"] = 37.0
    got = _apply_format(df, "wide", ["HVA_PREV"])
    bgd = got[got["iso3"] == "BGD"]
    assert sorted(bgd["data_source"]) == ["AIS", "DHS", "MICS"]
    assert bgd[2019].tolist() == [37.0, 37.0, float("nan")] or \
        sorted(bgd[2019].dropna().tolist()) == [37.0, 37.0]


def test_two_rows_for_one_cell_with_no_source_on_either_raise():
    """#476 D8: nothing tells them apart, so a collision."""
    df = _two_sources()
    df["data_source"] = float("nan")
    with pytest.raises(InvalidRequestError, match=r"iso3=BGD.*period=2019"):
        _apply_format(df, "wide", ["HVA_PREV"])


def test_a_source_and_no_source_in_one_cell_split():
    df = _two_sources()
    df.loc[df["data_source"] == "AIS", "data_source"] = float("nan")
    got = _apply_format(df, "wide", ["HVA_PREV"])
    bgd = got[got["iso3"] == "BGD"]
    assert len(bgd) == 3 and bgd["data_source"].isna().sum() == 1
    assert bgd.loc[bgd["data_source"].isna(), 2019].tolist() == [36.0]


def test_wide_dimensions_splits_by_source_too():
    got = _apply_format(_two_sources(), "wide_dimensions", ["HVA_PREV"], pivot="sex")
    assert list(got.columns) == ["iso3", "country", "geo_type", "period", "indicator",
                                 "data_source", "value__T"]
    assert len(got) == 6


def test_no_total_served_hint_says_the_wide_layout_keeps_each_source():
    """#476 D3: the code and message as in long; the hint adds the layout."""
    from unicefdata.unicefdata import _no_total_served
    with warnings.catch_warnings():
        warnings.simplefilter("ignore")
        long_w = _no_total_served(_two_sources(), [])
        wide_w = _no_total_served(_two_sources(), [], wide=True)
    assert [w["code"] for w in wide_w] == ["no_total_served"]
    assert wide_w[0]["message"] == long_w[0]["message"]
    assert wide_w[0]["hint"] == (long_w[0]["hint"]
                                 + "; the wide layout keeps one row per source for these country-years")
