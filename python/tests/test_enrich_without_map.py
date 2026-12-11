"""The Stata enrichment takes each indicator's dataflows from its base file (#225).

unicefdata_sync's indicator step wrote the enrichment's base with the
dataflows already in it (the --enrich-dataflows parse queries every
dataflow), but the script also required _indicator_dataflow_map.yaml, which
no sync step writes. In any folder but the installed one the enrichment was
skipped with a note and the file had no tiers (SYNC-02). Now the map is
optional. No network.
"""
import importlib.util
from pathlib import Path

import pytest

yaml = pytest.importorskip("yaml")

REPO_ROOT = Path(__file__).resolve().parents[2]
SCRIPT = REPO_ROOT / "stata" / "src" / "py" / "enrich_stata_metadata_complete.py"


def _load():
    spec = importlib.util.spec_from_file_location("enrich_stata_metadata_complete", SCRIPT)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


BASE = {
    "metadata": {"version": "1.0"},
    "indicators": {
        "CME_MRY0T4": {"code": "CME_MRY0T4", "name": "Under-five mortality rate",
                       "dataflows": ["GLOBAL_DATAFLOW", "CME"]},
        "ED_ONE": {"code": "ED_ONE", "name": "One flow", "dataflows": "EDUCATION"},
        "CME": {"code": "CME", "name": "Child mortality", "dataflows": []},
        "NO_KEY": {"code": "NO_KEY", "name": "No key"},
    },
}
DFMETA = {
    "dataflows": {
        "CME": {"dimensions": {"INDICATOR": {"values": ["CME_MRY0T4"]},
                               "SEX": {"values": ["F", "M", "_T"]},
                               "REF_AREA": {"values": ["BGD"]}}},
        "EDUCATION": {"dimensions": {"AGE": {"values": ["Y6T11"]}}},
    },
}


def _write(path, data):
    path.write_text(yaml.safe_dump(data, sort_keys=False), encoding="utf-8")
    return path


def test_dataflows_come_from_the_base_without_a_map(tmp_path):
    base = _write(tmp_path / "base.yaml", BASE)
    dfmeta = _write(tmp_path / "dfmeta.yaml", DFMETA)
    out = tmp_path / "out.yaml"
    assert _load().enrich_complete(str(base), None, str(dfmeta), str(out))
    got = yaml.safe_load(out.read_text(encoding="utf-8"))
    ind = got["indicators"]
    # mapped: a list, GLOBAL_DATAFLOW last, tier 1, disaggregations from the
    # primary (first) dataflow, INDICATOR left out
    assert ind["CME_MRY0T4"]["dataflows"] == ["CME", "GLOBAL_DATAFLOW"]
    assert ind["CME_MRY0T4"]["tier"] == 1
    assert ind["CME_MRY0T4"]["disaggregations"] == ["REF_AREA", "SEX"]
    assert ind["CME_MRY0T4"]["disaggregations_with_totals"] == ["SEX"]
    # a single dataflow given as a string becomes a list (#286)
    assert ind["ED_ONE"]["dataflows"] == ["EDUCATION"]
    assert ind["ED_ONE"]["tier"] == 1
    # no dataflow: tier 2, and no "dataflows: []" left behind
    for code in ("CME", "NO_KEY"):
        assert ind[code]["tier"] == 2
        assert "dataflows" not in ind[code]
    assert got["metadata"]["tier_counts"] == {"tier_1": 2, "tier_2": 2, "tier_3": 0, "tier_4": 0}


def test_a_base_with_no_dataflows_at_all_is_refused(tmp_path):
    # The --enrich-dataflows parse did not add them (requests missing, the
    # API unreachable): every indicator would be tier 2, so no file is written
    bare = {"indicators": {k: {kk: vv for kk, vv in v.items() if kk != "dataflows"}
                           for k, v in BASE["indicators"].items()}}
    base = _write(tmp_path / "base.yaml", bare)
    dfmeta = _write(tmp_path / "dfmeta.yaml", DFMETA)
    out = tmp_path / "out.yaml"
    assert not _load().enrich_complete(str(base), None, str(dfmeta), str(out))
    assert not out.exists()


def test_a_map_still_wins_when_given(tmp_path):
    base = _write(tmp_path / "base.yaml", BASE)
    dfmeta = _write(tmp_path / "dfmeta.yaml", DFMETA)
    dmap = _write(tmp_path / "map.yaml", {"indicator_to_dataflow": {"NO_KEY": ["CME"]}})
    out = tmp_path / "out.yaml"
    assert _load().enrich_complete(str(base), str(dmap), str(dfmeta), str(out))
    ind = yaml.safe_load(out.read_text(encoding="utf-8"))["indicators"]
    assert ind["NO_KEY"]["tier"] == 1 and ind["NO_KEY"]["dataflows"] == ["CME"]
    # the map is the only source: the base's own dataflows do not count
    assert ind["CME_MRY0T4"]["tier"] == 2
