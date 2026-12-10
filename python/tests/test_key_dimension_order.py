"""The data key puts the indicator where the dataflow's schema puts INDICATOR (#226).

Most dataflows start REF_AREA.INDICATOR, and for them the key must not change
(every request uses it). EDUCATION_FLS_SUBNATIONAL, MG_FLOW and HAZARD_* put
other dimensions first; with the indicator second the API answered 404.
MG_FLOW has no REF_AREA: ``countries=`` filters REF_AREA_ORIG, the country of
origin. Offline: reads the shipped schemas; no request is made.
"""
from __future__ import annotations

from pathlib import Path

import pandas as pd
import pytest
import yaml

from unicefdata.sdmx_client import (
    UNICEFSDMXClient,
    _country_column,
    _in_countries,
    _indicator_key_layout,
)

SCHEMAS = Path(__file__).resolve().parents[1] / "unicefdata" / "metadata" / "current" / "dataflows"
FLOWS = sorted(p.stem for p in SCHEMAS.glob("*.yaml"))


def _ids(flow):
    dims = yaml.safe_load((SCHEMAS / f"{flow}.yaml").read_text(encoding="utf-8")).get("dimensions") or []
    return [d["id"] for d in sorted(dims, key=lambda d: d["position"])]


# Chosen here, not skipped in the tests: the gate fails on any skip it does
# not list (scripts/gate_expected.yaml).
WITH_INDICATOR = [f for f in FLOWS if "INDICATOR" in _ids(f)]
STANDARD = [f for f in FLOWS if _ids(f)[:2] == ["REF_AREA", "INDICATOR"]]


@pytest.fixture(scope="module")
def client():
    return UNICEFSDMXClient()


def test_schemas_are_shipped():
    assert len(FLOWS) > 40
    assert len(STANDARD) > 35 and set(STANDARD) <= set(WITH_INDICATOR)
    assert set(FLOWS) - set(WITH_INDICATOR) == {"UNICEF_REGIONS_CLASSIFICATION"}
    # The dataflows #226 is about, and the other ones with dimensions before INDICATOR
    odd = {f for f in FLOWS if "INDICATOR" in _ids(f) and _ids(f).index("INDICATOR") != 1}
    assert {"EDUCATION_FLS_SUBNATIONAL", "MG_FLOW"} <= odd
    assert odd <= {"EDUCATION_FLS_SUBNATIONAL", "MG_FLOW", "HAZARD_EXPOSURE", "HAZARD_INTENSITY",
                   "HAZARD_POPULATION"}


@pytest.mark.parametrize("flow", WITH_INDICATOR)
@pytest.mark.parametrize("mode", ["default", "nofilter", "totals"])
def test_indicator_at_its_position(client, flow, mode):
    ids = _ids(flow)
    kw = {"nofilter": mode == "nofilter", "totals": mode == "totals"}
    key = client._build_schema_aware_key("XX_CODE", flow, "_T", **kw)
    parts = key.split(".")
    assert parts.index("XX_CODE") == ids.index("INDICATOR"), (flow, key)
    assert all(p == "" for p in parts[: ids.index("INDICATOR")]), (flow, key)


@pytest.mark.parametrize("flow", STANDARD)
def test_standard_dataflows_keep_their_key(client, flow):
    """REF_AREA.INDICATOR first: the key is the one every release before sent."""
    ids = _ids(flow)
    rest = len(ids) - 2
    assert client._build_schema_aware_key("XX_CODE", flow, "_T") == ".XX_CODE."
    assert client._build_schema_aware_key("XX_CODE", flow, "_T", nofilter=True) == ".XX_CODE" + "." * rest
    assert client._build_schema_aware_key("XX_CODE", flow, "_T", totals=True) == ".XX_CODE" + "._T" * max(rest, 1)


def test_the_two_dataflows_of_the_issue(client):
    assert client._build_schema_aware_key("ED_FLS_NUM_GAP_SEX", "EDUCATION_FLS_SUBNATIONAL", "_T") == "..ED_FLS_NUM_GAP_SEX."
    assert client._build_schema_aware_key("MG_INTNL_ORIG_DEST", "MG_FLOW", "_T") == "..MG_INTNL_ORIG_DEST."


def test_layout_without_indicator_or_schema():
    assert _indicator_key_layout([]) is None
    assert _indicator_key_layout([{"id": "CODE_PARENT", "position": 1}]) is None
    # Positions win over list order
    dims = [{"id": "INDICATOR", "position": 3}, {"id": "A", "position": 1}, {"id": "B", "position": 2},
            {"id": "SEX", "position": 4}]
    assert _indicator_key_layout(dims) == (2, 1)


def test_no_schema_keeps_the_old_key(client):
    client.metadata_manager.schemas["NO_SCHEMA_FLOW"] = {}
    assert client._build_schema_aware_key("XX_CODE", "NO_SCHEMA_FLOW", "_T") == ".XX_CODE."


def test_country_column():
    assert _country_column(["REF_AREA", "REF_AREA_ORIG"]) == "REF_AREA"
    assert _country_column(["REF_AREA_ORIG", "REF_AREA_DEST"]) == "REF_AREA_ORIG"
    assert _country_column(["INDICATOR"]) is None


def test_raw_countries_filter_origin_in_mg_flow(client):
    """raw=True on an MG_FLOW-shaped frame: countries= keeps the rows whose origin is asked for."""
    df = pd.DataFrame({
        "REF_AREA_ORIG": ["BGD", "BGD", "IND"],
        "REF_AREA_DEST": ["IND", "ARE", "BGD"],
        "INDICATOR": ["MG_INTNL_ORIG_DEST"] * 3,
        "TIME_PERIOD": [2020] * 3,
        "OBS_VALUE": [1.0, 2.0, 3.0],
    })
    out = client._filter_raw(df, "MG_INTNL_ORIG_DEST", ["bgd"], None, None, None)
    assert list(out["REF_AREA_DEST"]) == ["IND", "ARE"]
    none = client._filter_raw(df, "MG_INTNL_ORIG_DEST", ["ZZZ"], None, None, None)
    assert none.empty and none.attrs.get("query_status") == "country_not_found"


def _mg_frame():
    return pd.DataFrame({
        "REF_AREA_ORIG": ["BGD", "BGD", "IND"],
        "REF_AREA_DEST": ["IND", "ARE", "BGD"],
        "INDICATOR": ["MG_INTNL_ORIG_DEST"] * 3,
        "SEX": ["_T"] * 3,
        "AGE": ["_T"] * 3,
        "TIME_PERIOD": [2020] * 3,
        "OBS_VALUE": [1.0, 2.0, 3.0],
    })


def test_cleaned_mg_flow_iso3_is_the_origin(client):
    """The cleaned result: iso3 is REF_AREA_ORIG, the column countries= filters.

    Live, 6 Dec 2026: countries=["BGD"] returned all 184,335 rows with iso3
    empty, because the filter looked for REF_AREA_ORIG after the rename had
    made it ref_area_orig.
    """
    out = client._clean_dataframe(_mg_frame(), "MG_INTNL_ORIG_DEST", countries=["BGD"], dataflow="MG_FLOW")
    assert list(out["iso3"]) == ["BGD", "BGD"]
    assert list(out["ref_area_dest"]) == ["IND", "ARE"]
    assert "ref_area_orig" not in out.columns
    assert list(out["geo_type"]) == [0, 0]
    every = client._clean_dataframe(_mg_frame(), "MG_INTNL_ORIG_DEST", dataflow="MG_FLOW")
    assert list(every["iso3"]) == ["BGD", "BGD", "IND"]


def _fls_frame():
    """EDUCATION_FLS_SUBNATIONAL as served: REF_AREA the region, REF_AREA_PARENT its country."""
    return pd.DataFrame({
        "REF_AREA": ["BGD_SNG1_10_2019_MICS6", "BGD_SNG1_20_2019_MICS6", "_T", "PAK_SNG1_1_2019_MICS6"],
        "REF_AREA_PARENT": ["BGD", "BGD", "PAK", "PAK"],
        "INDICATOR": ["ED_FLS_NUM_GAP_SEX"] * 4,
        "SEX": ["_T"] * 4,
        "AGE": ["Y7T14"] * 4,
        "TIME_PERIOD": [2019] * 4,
        "OBS_VALUE": [1.0, 2.0, 3.0, 4.0],
    })


def test_countries_match_the_region_s_country():
    """countries= keeps a row whose REF_AREA or REF_AREA_PARENT is asked for (JP, 6 Dec 2026)."""
    df = _fls_frame()
    assert list(_in_countries(df, ("REF_AREA", "REF_AREA_PARENT"), ["bgd"])) == [True, True, False, False]
    # A national dataflow, where the parent repeats REF_AREA: the same rows as before
    nat = pd.DataFrame({"REF_AREA": ["BGD", "IND"], "REF_AREA_PARENT": ["BGD", "IND"]})
    assert list(_in_countries(nat, ("REF_AREA", "REF_AREA_PARENT"), ["BGD"])) == [True, False]
    # No parent column: REF_AREA alone; a column named but absent is ignored
    assert list(_in_countries(nat[["REF_AREA"]], ("REF_AREA", "REF_AREA_PARENT"), ["IND"])) == [False, True]


def test_subnational_raw_and_cleaned_filter_the_parent(client):
    """Live, 6 Dec 2026: countries=["BGD"] gave 0 rows for ED_FLS_NUM_GAP_SEX (country_not_found)."""
    raw = client._filter_raw(_fls_frame(), "ED_FLS_NUM_GAP_SEX", ["BGD"], None, None, None)
    assert list(raw["REF_AREA"]) == ["BGD_SNG1_10_2019_MICS6", "BGD_SNG1_20_2019_MICS6"]
    out = client._clean_dataframe(_fls_frame(), "ED_FLS_NUM_GAP_SEX", countries=["PAK"],
                                  age_filter=None, dataflow="EDUCATION_FLS_SUBNATIONAL")
    assert sorted(out["iso3"]) == ["PAK_SNG1_1_2019_MICS6", "_T"]
    assert list(out["ref_area_parent"]) == ["PAK", "PAK"]
