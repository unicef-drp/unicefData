"""config.get_indicator_codes() (#256).

It called get_indicators(), removed in January 2026, so every call raised
NameError. It now lists the codes in the shipped indicator metadata
(INDICATORS_METADATA), optionally filtered by dataflow membership.
"""

import importlib

import pytest

from unicefdata.config import get_indicator_codes

core = importlib.import_module("unicefdata.unicefdata")


@pytest.fixture
def small_metadata(monkeypatch):
    metadata = {
        "CME_MRY0T4": {"dataflows": ["CME", "CME_RISK_FACTORS", "GLOBAL_DATAFLOW"]},
        "CME_MRM0": {"dataflows": ["CME", "GLOBAL_DATAFLOW"]},
        "NT_ANT_HAZ_NE2": {"dataflows": ["NUTRITION", "GLOBAL_DATAFLOW"]},
        "TIER2_ONLY": {"tier": 2},  # tier-2: no dataflows
    }
    monkeypatch.setattr(core, "INDICATORS_METADATA", metadata)
    return metadata


def test_no_filter_returns_every_code_sorted(small_metadata):
    assert get_indicator_codes() == sorted(small_metadata)


def test_dataflow_filter_is_membership(small_metadata):
    assert get_indicator_codes(dataflow="CME") == ["CME_MRM0", "CME_MRY0T4"]
    # A code is kept under every dataflow it lists, not only the first.
    assert get_indicator_codes(dataflow="CME_RISK_FACTORS") == ["CME_MRY0T4"]
    assert get_indicator_codes(dataflow="GLOBAL_DATAFLOW") == [
        "CME_MRM0", "CME_MRY0T4", "NT_ANT_HAZ_NE2"]


def test_dataflow_filter_ignores_case(small_metadata):
    assert get_indicator_codes(dataflow="cme") == get_indicator_codes(dataflow="CME")


def test_unknown_dataflow_and_tier2(small_metadata):
    assert get_indicator_codes(dataflow="NO_SUCH_FLOW") == []
    assert "TIER2_ONLY" not in get_indicator_codes(dataflow="GLOBAL_DATAFLOW")


def test_reloads_after_clear_cache_without_reload(monkeypatch):
    # clear_cache(reload=False) leaves INDICATORS_METADATA empty.
    monkeypatch.setattr(core, "INDICATORS_METADATA", {})
    assert get_indicator_codes() == sorted(core._load_indicators_metadata())


def test_dropped_arguments_fail_clearly():
    with pytest.raises(TypeError):
        get_indicator_codes(category="mortality")


def test_shipped_metadata():
    codes = get_indicator_codes()
    assert codes == sorted(codes) and len(codes) == len(set(codes))
    assert "CME_MRY0T4" in codes
    cme = get_indicator_codes(dataflow="CME")
    assert "CME_MRY0T4" in cme and set(cme) <= set(codes)
    metadata = core.INDICATORS_METADATA or core._load_indicators_metadata()
    assert all("CME" in (metadata[c].get("dataflows") or []) for c in cme)
