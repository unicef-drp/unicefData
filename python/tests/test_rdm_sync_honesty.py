"""P2 pin (alignment plan): a zero-matched RDM enrichment must not read as
success. Offline: rdm_data injection means no network; mirror=False keeps the
run inside tmp_path (no writes to the tracked trees - the P3 wart)."""

import yaml

import pytest

from unicefdata import sync_rdm_metadata

EMPTY_RDM = {"index": [], "details": {}, "lookups": {}}


def _tmp_registry(tmp_path):
    registry = tmp_path / "_unicefdata_indicators.yaml"
    registry.write_text(
        yaml.safe_dump(
            {
                "_metadata": {"content_type": "indicators"},
                "indicators": {
                    "CME_MRY0T4": {"code": "CME_MRY0T4", "name": "Under-five mortality rate"}
                },
            }
        ),
        encoding="utf-8",
    )
    return registry


def test_zero_matched_raises_when_strict(tmp_path):
    with pytest.raises(RuntimeError, match="matched 0"):
        sync_rdm_metadata(
            indicators_yaml_path=_tmp_registry(tmp_path),
            rdm_data=EMPTY_RDM,
            fail_soft=False,
            mirror=False,
            verbose=False,
        )


def test_zero_matched_degrades_to_none_when_fail_soft(tmp_path):
    summary = sync_rdm_metadata(
        indicators_yaml_path=_tmp_registry(tmp_path),
        rdm_data=EMPTY_RDM,
        fail_soft=True,
        mirror=False,
        verbose=False,
    )
    assert summary is None, "fail_soft zero-match must return None, not a success summary"
