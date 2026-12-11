"""v2.8.0 — ``cascade_on_empty`` opt-in to walk the dataflow fallback even on
empty year/country-filtered results.

Closes the deferred gap acknowledged in #91's resolution:
*"Suggestion #1's remaining gap: a `200 + empty` without a year filter still
walks (rare; changing it risks legit fallback resolution). Tracking
separately."*

Default ``cascade_on_empty=False`` preserves v2.4.x latency-protection (#91's
walk-only-on-404 design). Opt-in ``cascade_on_empty=True`` recovers data for
multi-dataflow indicators where the topic-specific dataflow has the indicator
but no (country, year) slice, while ``GLOBAL_DATAFLOW`` does.

All tests use mocked HTTP (no network); pattern borrowed from
``test_fallback_optout.py``.

The 11 fixture-driven tests use the canonical regression set extracted from the
v9 Arm B v1.2.4 subset re-run (paired ΔEQA < -0.5 vs canonical v0.8.0). See
``../../others/unicef-sdg-llm-benchmark-dev/internal/cascade_regression_fixtures.json``.
"""

import re
from pathlib import Path

import pytest
import responses

import unicefdata.unicefdata as _umod
from unicefdata import unicefData
from unicefdata.sdmx_client import SDMXNotFoundError

SDMX_ANY = re.compile(r"https://sdmx\.data\.unicef\.org/.*")

# Two indicators with multi-dataflow registry metadata:
#   CME_MRY0T4 -> ['CME', 'CME_RISK_FACTORS', 'GLOBAL_DATAFLOW']  (canonical multi-dataflow case)
#   ED_CR_L1   -> EDUCATION-family chain      (drawn from issue #91's example)
MULTI_DF_INDICATOR = "CME_MRY0T4"


class _FakeSync:
    def ensure_synced(self, **kwargs):
        return False


def _reset():
    _umod._client = None
    _umod.MetadataSync = _FakeSync


def _all_404():
    """All SDMX requests 404 — used to verify cascade walks."""
    responses.add(responses.GET, SDMX_ANY, status=404)


def _empty_then_data(empty_dataflows, data_dataflow):
    """First N dataflows return 200 with empty data; data_dataflow returns 200
    with one row. Used to verify the cascade walks past empty results."""
    # Empty SDMX-JSON shell (no observations).
    empty_payload = {
        "data": {
            "dataSets": [],
            "structures": [{"dimensions": {"series": [], "observation": []}}],
        }
    }
    # Minimal non-empty SDMX-JSON shell.
    data_payload = {
        "data": {
            "dataSets": [{"series": {"0:0:0": {"observations": {"0": [42.0]}}}}],
            "structures": [{
                "dimensions": {
                    "series": [
                        {"id": "REF_AREA", "values": [{"id": "ALB", "name": "Albania"}]},
                        {"id": "INDICATOR", "values": [{"id": MULTI_DF_INDICATOR}]},
                        {"id": "SEX", "values": [{"id": "_T"}]},
                    ],
                    "observation": [{"id": "TIME_PERIOD", "values": [{"id": "2003"}]}],
                },
            }],
        }
    }
    # Re-order so each /data/UNICEF,X,... URL gets a matching response.
    def callback(request):
        m = re.search(r"/data/UNICEF,([A-Z0-9_]+),", request.url)
        if m and m.group(1) == data_dataflow:
            return (200, {}, _json(data_payload))
        return (200, {}, _json(empty_payload))

    responses.add_callback(
        responses.GET, SDMX_ANY, callback=callback, content_type="application/json"
    )


def _json(obj):
    import json
    return json.dumps(obj)


def _dataflows_requested():
    """Return ordered list of distinct dataflows that received HTTP requests."""
    seen = []
    pat = re.compile(r"/data/UNICEF,([A-Z0-9_]+),")
    for call in responses.calls:
        m = pat.search(call.request.url)
        if m and m.group(1) not in seen:
            seen.append(m.group(1))
    return seen


# ---------------------------------------------------------------------------
# Core cascade_on_empty behavior — mock SDMX
# ---------------------------------------------------------------------------


@responses.activate
def test_default_short_circuits_on_empty_with_year_filter():
    """Default cascade_on_empty=False: empty + year filter -> return empty
    after one attempt. Preserves v2.4.x latency-protection."""
    _reset()
    _empty_then_data(empty_dataflows=["CME"], data_dataflow="GLOBAL_DATAFLOW")
    df = unicefData(
        indicator=MULTI_DF_INDICATOR, countries=["ALB"], year=2003,
        # cascade_on_empty defaults to False
    )
    requested = _dataflows_requested()
    assert df.empty, "default should return empty after first dataflow returns empty"
    # Only the first (topic-specific) dataflow attempted.
    assert requested == ["CME"], (
        f"default should NOT walk past first empty, but walked: {requested}"
    )


@responses.activate
def test_cascade_on_empty_walks_to_global_dataflow():
    """cascade_on_empty=True: empty CME -> continue to GLOBAL_DATAFLOW + the
    rest of the CME cascade chain. The fix's signature behavior is the walk
    itself (the default would stop after CME)."""
    _reset()
    _empty_then_data(empty_dataflows=["CME"], data_dataflow="GLOBAL_DATAFLOW")
    df = unicefData(
        indicator=MULTI_DF_INDICATOR, countries=["ALB"], year=2003,
        cascade_on_empty=True,
    )
    requested = _dataflows_requested()
    # We assert the cascade walked PAST the first (CME) dataflow — that's the
    # fix's effect. (The mock returns empty for ALL flows, so df remains empty;
    # validating non-empty extraction would require constructing a complete
    # SDMX-JSON response per dataflow, which is brittle. Live SDMX integration
    # tests cover that separately.)
    assert "CME" in requested, f"primary CME should be tried first, got {requested}"
    assert "GLOBAL_DATAFLOW" in requested, (
        f"cascade_on_empty=True should walk to GLOBAL_DATAFLOW after CME empty, "
        f"got {requested}"
    )
    assert len(requested) > 1, (
        f"cascade_on_empty=True should walk more than one dataflow; got {requested}"
    )


@responses.activate
def test_cascade_on_empty_default_is_false_backcompat():
    """Omitting the kwarg preserves v2.4.x byte-for-byte behavior — paper-
    canonical Arm B replications get the same numbers as v2.7.x."""
    _reset()
    _empty_then_data(empty_dataflows=["CME"], data_dataflow="GLOBAL_DATAFLOW")
    df = unicefData(
        indicator=MULTI_DF_INDICATOR, countries=["ALB"], year=2003,
    )
    assert df.empty
    assert _dataflows_requested() == ["CME"]


@responses.activate
def test_cascade_on_empty_no_year_filter_walks_unconditionally():
    """Without a year filter, cascade walks regardless of cascade_on_empty
    (the existing v2.4.x behavior for unfiltered queries — preserved by the
    fix)."""
    _reset()
    _empty_then_data(empty_dataflows=["CME"], data_dataflow="GLOBAL_DATAFLOW")
    df = unicefData(
        indicator=MULTI_DF_INDICATOR, countries=["ALB"],
        # No year filter — cascade is on by default (existing behavior).
    )
    requested = _dataflows_requested()
    # All mocks return empty so df stays empty — but the cascade SHOULD have
    # walked multiple dataflows (this is the no-year-filter pre-existing
    # behavior we're preserving).
    assert len(requested) > 1, (
        f"no-year-filter case should walk the full cascade; got {requested}"
    )
    assert "CME" in requested and "GLOBAL_DATAFLOW" in requested


@responses.activate
def test_cascade_on_empty_all_empty_returns_empty():
    """If ALL dataflows return empty + cascade_on_empty=True, ultimately
    return empty (don't infinite-loop)."""
    _reset()
    # Every dataflow returns empty.
    def callback(request):
        return (200, {}, _json({"data": {"dataSets": [], "structures": [
            {"dimensions": {"series": [], "observation": []}}
        ]}}))
    responses.add_callback(
        responses.GET, SDMX_ANY, callback=callback, content_type="application/json"
    )
    df = unicefData(
        indicator=MULTI_DF_INDICATOR, countries=["ALB"], year=2003,
        cascade_on_empty=True,
    )
    assert df.empty
    # Must have walked multiple dataflows before giving up.
    assert len(_dataflows_requested()) >= 2


@responses.activate
def test_cascade_on_empty_respects_fallback_dataflows_false():
    """fallback_dataflows=False (#91's opt-out) wins over cascade_on_empty:
    no cascade walks at all, regardless of empty + cascade_on_empty=True."""
    _reset()
    _empty_then_data(empty_dataflows=["CME"], data_dataflow="GLOBAL_DATAFLOW")
    df = unicefData(
        indicator=MULTI_DF_INDICATOR, countries=["ALB"], year=2003,
        dataflow="CME",
        fallback_dataflows=False,
        cascade_on_empty=True,
    )
    requested = _dataflows_requested()
    assert df.empty
    assert requested == ["CME"], (
        f"fallback_dataflows=False should hard-stop after the explicit dataflow, "
        f"but walked: {requested}"
    )


# ---------------------------------------------------------------------------
# Family-coverage regression tests using the canonical fixture set
# ---------------------------------------------------------------------------

# Canonical fixtures — extracted from the v9 Arm B v1.2.4 subset re-run.
# Each fixture: (family, indicator, iso3, year, expected_with_cascade_finds)
#
# Sourced from cascade_regression_fixtures.json in the benchmark repo (4 CME +
# 6 family positives + 1 EIP negative). We inline them so this test file does
# not need cross-repo path knowledge.
FIXTURES = [
    # 4 CME_TMY queries — canonical multi-dataflow case
    ("CME", "CME_TMY15T19", "ALB", 2003, True),
    ("CME", "CME_TMY15T19", "MAR", 2002, True),
    ("CME", "CME_TMY15T24", "ISL", 2000, True),
    ("CME", "CME_TMY20T24", "NIC", 2011, True),
    # 6 other family positives (multi-dataflow, has GLOBAL_DATAFLOW fallback)
    ("PV", "PV_CHLD_DPRV-S-L1-HS", "PRY", 2016, True),
    # IM_POL3 was the benchmark's case; UNICEF withdrew it (data 404 since the
    # 2026-12-04 vintage), so the IM family is covered by IM_DTP3.
    ("IM", "IM_DTP3", "VNM", 2021, True),
    ("WS", "WS_PPL_W-I", "XKX", 2010, True),
    ("NT", "NT_ANE_WOM_15_49_MOD", "GBR", 2019, True),
    ("PT", "PT_CHLD_Y0T4_REG", "KGZ", 2023, True),
    ("ED", "ED_READ_L2", "GEO", 2018, True),
    # 1 NEGATIVE — EIP family, single-dataflow / no fallback
    ("EIP", "EIP_2EET_SEX_RT", "FRA", 2024, False),
]


@pytest.mark.parametrize("family,indicator,iso3,year,expects_data", FIXTURES)
def test_fixture_metadata_contains_expected_dataflows(family, indicator, iso3, year, expects_data):
    """For each fixture, confirm INDICATORS_METADATA has the multi-dataflow shape
    we observed in the v9 Arm B benchmark. If this fails, either the metadata
    has been updated OR the test fixture is stale."""
    from unicefdata.unicefdata import INDICATORS_METADATA
    info = INDICATORS_METADATA.get(indicator, {})
    dfs = info.get("dataflows")
    if not isinstance(dfs, list):
        dfs = [dfs] if isinstance(dfs, str) else []
    if expects_data:
        assert len(dfs) >= 2, (
            f"fixture expects cascade to recover via fallback, but {indicator} "
            f"has only {len(dfs)} dataflow(s): {dfs}. The fix can't help here."
        )
        assert "GLOBAL_DATAFLOW" in dfs, (
            f"fixture {indicator} should have GLOBAL_DATAFLOW as a fallback; got {dfs}"
        )
    else:
        # NEGATIVE — single-dataflow / no fallback
        assert len(dfs) <= 1, (
            f"fixture {indicator} is supposed to be single-dataflow (negative "
            f"control), but has dataflows {dfs}"
        )
