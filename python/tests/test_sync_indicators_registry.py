"""MetadataSync.sync_indicators(): the indicator map rebuild (#261).

The map (``_unicefdata_indicators.yaml``) is rebuilt from the comprehensive
indicators metadata: one entry per code, ``dataflow`` = the primary
(first-listed) dataflow or None, the RDM fields of the existing map carried
over by Stata's ``_unicef_rdm_preserve`` rules, and one key per line. The
SDMX client is stubbed, so nothing here touches the network.
"""

import warnings

import pytest
import yaml

import unicefdata.metadata as md
import unicefdata.sdmx_client as sdmx_client


def _stub_client(monkeypatch, metadata):
    class _Client:
        def __init__(self, *args, **kwargs):
            self._indicators_metadata = metadata

    monkeypatch.setattr(sdmx_client, "UNICEFSDMXClient", _Client)


METADATA = {
    "AAA_ONE": {"code": "AAA_ONE", "name": "One", "description": "first",
                "dataflows": ["CME", "GLOBAL_DATAFLOW"], "sdg_target": "3.2.1"},
    "BBB_TWO": {"code": "BBB_TWO", "name": "Two", "description": "second",
                "dataflows": "NUTRITION"},
    "CCC_TIER2": {"code": "CCC_TIER2", "name": "Tier two", "description": "x",
                  "tier": 2},
}

OLD_MAP = {
    "_metadata": {
        "platform": "python", "total_indicators": 2,
        "rdm_synced_at": "2026-08-19T00:38:45+00:00",
        "rdm_source": "https://rdmapi.unicef.org",
        "rdm_matched": 1,
    },
    "indicators": {
        "AAA_ONE": {"code": "AAA_ONE", "name": "Old one",
                    "dataflow": "GLOBAL_DATAFLOW", "sdg_target": "9.9.9",
                    "rdm_id": 101, "definition": "Def one", "is_sdg": True,
                    "aggregation_extra": "kept by pattern", "name_fr": "Un",
                    "unit": "old unit"},
        "BBB_TWO": {"code": "BBB_TWO", "name": "Old two",
                    "dataflow": "GLOBAL_DATAFLOW", "sdg_target": "2.2.1",
                    "sector": ""},
        "ZZZ_GONE": {"code": "ZZZ_GONE", "name": "Gone", "rdm_id": 999},
    },
}


@pytest.fixture
def sync(tmp_path):
    return md.MetadataSync(cache_dir=str(tmp_path))


def _write_old(sync):
    path = sync.current_dir / sync.FILE_INDICATORS
    with open(path, "w", encoding="utf-8") as fh:
        yaml.safe_dump(OLD_MAP, fh, sort_keys=False)
    return path


def _read(sync):
    with open(sync.current_dir / sync.FILE_INDICATORS, encoding="utf-8") as fh:
        return yaml.safe_load(fh)


def test_rebuild_follows_the_metadata_and_keeps_rdm_fields(monkeypatch, sync):
    _stub_client(monkeypatch, METADATA)
    _write_old(sync)
    inds, by_df = sync.sync_indicators(verbose=False)
    doc = _read(sync)
    entries = doc["indicators"]

    # One entry per metadata code, in its order; old-only codes not re-added
    assert list(entries) == list(METADATA)
    # Primary dataflow: list -> first, str -> itself, none -> None
    assert entries["AAA_ONE"]["dataflow"] == "CME"
    assert entries["BBB_TWO"]["dataflow"] == "NUTRITION"
    assert entries["CCC_TIER2"]["dataflow"] is None
    assert by_df == {"CME": ["AAA_ONE"], "NUTRITION": ["BBB_TWO"]}
    assert inds["CCC_TIER2"].dataflow is None

    a = entries["AAA_ONE"]
    # Names and descriptions come from the metadata, a real new value wins
    assert a["name"] == "One"
    assert a["sdg_target"] == "3.2.1"
    # RDM keys missing from the rebuilt entry are appended, by list and pattern
    assert a["rdm_id"] == 101 and a["definition"] == "Def one"
    assert a["is_sdg"] is True
    assert a["aggregation_extra"] == "kept by pattern" and a["name_fr"] == "Un"
    # A non-RDM key is not carried over
    assert a["unit"] is None
    # An empty new value takes the old one; a missing key with an empty old value is appended
    b = entries["BBB_TWO"]
    assert b["sdg_target"] == "2.2.1"
    assert "sector" in b and b["sector"] == ""
    assert "rdm_id" not in entries["CCC_TIER2"]


def test_header_keeps_rdm_keys_before_the_per_dataflow_counts(monkeypatch, sync):
    _stub_client(monkeypatch, METADATA)
    _write_old(sync)
    sync.sync_indicators(verbose=False)
    header = _read(sync)["_metadata"]
    assert header["total_indicators"] == 3
    assert header["dataflows_covered"] == 2
    assert header["indicators_without_dataflow"] == 1
    assert header["rdm_synced_at"] == "2026-08-19T00:38:45+00:00"
    assert header["rdm_matched"] == 1
    keys = list(header)
    assert keys[-1] == "indicators_per_dataflow"
    assert keys.index("rdm_synced_at") < keys.index("indicators_per_dataflow")
    assert list(header["indicators_per_dataflow"]) == ["CME", "NUTRITION"]


def test_every_key_is_on_one_line(monkeypatch, sync):
    long_text = "word " * 60 + "\nsecond line"
    meta = {"AAA_ONE": dict(METADATA["AAA_ONE"], description=long_text)}
    _stub_client(monkeypatch, meta)
    sync.sync_indicators(verbose=False)
    text = (sync.current_dir / sync.FILE_INDICATORS).read_text(encoding="utf-8")
    desc_lines = [line for line in text.splitlines() if line.strip().startswith("description:")]
    assert len(desc_lines) == 1 and "second line" in desc_lines[0]
    assert "\r" not in text


def test_without_a_map_the_shipped_copy_supplies_the_rdm_fields(monkeypatch, sync):
    shipped = md.Path(md.__file__).parent / "metadata" / "current" / "_unicefdata_indicators.yaml"
    with open(shipped, encoding="utf-8") as fh:
        rdm_id = yaml.safe_load(fh)["indicators"]["CME_MRY0T4"]["rdm_id"]
    meta = {"CME_MRY0T4": {"code": "CME_MRY0T4", "name": "U5MR",
                           "dataflows": ["CME", "GLOBAL_DATAFLOW"]}}
    _stub_client(monkeypatch, meta)
    assert not (sync.current_dir / sync.FILE_INDICATORS).exists()
    sync.sync_indicators(verbose=False)
    entry = _read(sync)["indicators"]["CME_MRY0T4"]
    assert entry["rdm_id"] == rdm_id
    assert entry["dataflow"] == "CME"


def test_no_metadata_leaves_the_map_unchanged(monkeypatch, sync):
    _stub_client(monkeypatch, {})
    path = _write_old(sync)
    before = path.read_bytes()
    with warnings.catch_warnings(record=True) as caught:
        warnings.simplefilter("always")
        inds, by_df = sync.sync_indicators(verbose=False)
    assert inds == {} and by_df == {}
    assert path.read_bytes() == before
    assert any("left unchanged" in str(w.message) for w in caught)


def test_a_second_sync_changes_only_the_timestamp(monkeypatch, sync):
    _stub_client(monkeypatch, METADATA)
    _write_old(sync)
    sync.sync_indicators(verbose=False)
    first = _read(sync)
    sync.sync_indicators(verbose=False)
    second = _read(sync)
    first["_metadata"].pop("synced_at")
    second["_metadata"].pop("synced_at")
    assert first == second


def test_an_empty_description_takes_the_rdm_definition(monkeypatch, sync):
    # The RDM sync fills an empty description from the RDM definition
    # (rdm_client); a rebuild applies the same rule, or it would empty them.
    meta = {
        "AAA_ONE": dict(METADATA["AAA_ONE"], description=""),
        "BBB_TWO": dict(METADATA["BBB_TWO"], description=None),
        "CCC_BLANK": {"code": "CCC_BLANK", "name": "Blank", "description": "   "},
        "DDD_REAL": {"code": "DDD_REAL", "name": "Real", "description": "from the metadata"},
        "EEE_NODEF": {"code": "EEE_NODEF", "name": "No definition", "description": ""},
    }
    old = {
        "_metadata": dict(OLD_MAP["_metadata"]),
        "indicators": {
            "AAA_ONE": {"code": "AAA_ONE", "rdm_id": 1, "definition": "Def one"},
            "BBB_TWO": {"code": "BBB_TWO", "rdm_id": 2, "definition": "Def two"},
            "CCC_BLANK": {"code": "CCC_BLANK", "rdm_id": 3, "definition": "Def three"},
            "DDD_REAL": {"code": "DDD_REAL", "rdm_id": 4, "definition": "Def four"},
            "EEE_NODEF": {"code": "EEE_NODEF", "rdm_id": 5},
        },
    }
    _stub_client(monkeypatch, meta)
    with open(sync.current_dir / sync.FILE_INDICATORS, "w", encoding="utf-8") as fh:
        yaml.safe_dump(old, fh, sort_keys=False)
    sync.sync_indicators(verbose=False)
    entries = _read(sync)["indicators"]
    assert entries["AAA_ONE"]["description"] == "Def one"
    assert entries["BBB_TWO"]["description"] == "Def two"
    assert entries["CCC_BLANK"]["description"] == "Def three"
    # A real description wins; with no definition an empty one stays empty
    assert entries["DDD_REAL"]["description"] == "from the metadata"
    assert entries["EEE_NODEF"]["description"] == ""
    # The key keeps its place, after unit
    keys = list(entries["AAA_ONE"])
    assert keys.index("description") == keys.index("unit") + 1


def test_rebuilding_the_shipped_map_keeps_its_descriptions(monkeypatch, sync):
    # Rebuilt from the shipped metadata over the shipped map, every entry keeps
    # its description; #353's rebuild emptied 86 that the RDM sync had filled.
    current = md.Path(md.__file__).parent / "metadata" / "current"
    with open(current / "_unicefdata_indicators_metadata.yaml", encoding="utf-8") as fh:
        meta = yaml.safe_load(fh)["indicators"]
    with open(current / "_unicefdata_indicators.yaml", encoding="utf-8") as fh:
        shipped = yaml.safe_load(fh)["indicators"]
    _stub_client(monkeypatch, meta)
    sync.sync_indicators(verbose=False)
    rebuilt = _read(sync)["indicators"]
    assert list(rebuilt) == list(shipped)
    differ = sorted(c for c in shipped
                    if rebuilt[c].get("description") != shipped[c].get("description"))
    assert differ == [], f"{len(differ)} descriptions changed, e.g. {differ[:5]}"


def test_the_refresh_builds_the_map_from_root_not_the_frozen_tree(tmp_path, sync):
    """D7 (#234): the packages' trees are frozen, so the weekly refresh passes
    root metadata/current; the map follows that folder's metadata, not the
    package's shipped copy. Real client, offline: it only reads YAML."""
    live = tmp_path / "live"
    live.mkdir()
    with open(live / "_unicefdata_indicators_metadata.yaml", "w", encoding="utf-8") as fh:
        yaml.safe_dump({"indicators": {"NEW_ONLY_IN_ROOT": {
            "code": "NEW_ONLY_IN_ROOT", "name": "New", "dataflows": ["CME"]}}}, fh)
    inds, by_df = sync.sync_indicators(verbose=False, metadata_dir=str(live))
    assert list(inds) == ["NEW_ONLY_IN_ROOT"]
    assert by_df == {"CME": ["NEW_ONLY_IN_ROOT"]}
