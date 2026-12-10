"""#B5 (issue #97) — list_indicators() filter extensions.

New kwargs: ``category`` (alias for ``dataflow``), ``prefix``, ``tier``,
``has_dim``. ``tier`` / ``has_dim`` are read from canonical INDICATORS_METADATA
(the registry cache lacks them), so the fixture below uses real indicator codes.
"""

import pytest

from unicefdata.indicator_registry import list_indicators


@pytest.fixture(autouse=True)
def small_registry(monkeypatch):
    """Patch the registry cache with a few REAL codes so tier/has_dim cross-ref
    against the real INDICATORS_METADATA resolves deterministically."""
    import unicefdata.indicator_registry as reg

    cache = {
        # tier-1; disagg = REF_AREA, SEX, WEALTH_QUINTILE
        "CME_MRY0T4": {"name": "Under-five mortality rate", "category": "CME"},
        # tier-1; disagg includes RESIDENCE (CME_MRY0T4 does not)
        "HVA_PMTCT_MTCT": {"name": "MTCT rate", "category": "HIV_AIDS"},
        # tier-1; disagg includes MATERNAL_EDU_LVL (others do not)
        "NT_ANT_HAZ_NE2": {"name": "Stunting prevalence", "category": "NUTRITION"},
    }
    monkeypatch.setattr(reg, "_ensure_cache_loaded", lambda: cache)
    return cache


def test_category_is_alias_for_dataflow():
    assert list_indicators(category="CME").keys() == list_indicators(dataflow="CME").keys()
    assert set(list_indicators(category="CME")) == {"CME_MRY0T4"}


def test_prefix_filter():
    assert set(list_indicators(prefix="HVA_")) == {"HVA_PMTCT_MTCT"}
    assert set(list_indicators(prefix="cme")) == {"CME_MRY0T4"}  # case-insensitive


def test_tier_filter():
    assert set(list_indicators(tier=1)) == {"CME_MRY0T4", "HVA_PMTCT_MTCT", "NT_ANT_HAZ_NE2"}
    assert list_indicators(tier=2) == {}  # none of the fixture codes are tier-2


def test_has_dim_filter_common_dim():
    # All three carry SEX.
    assert set(list_indicators(has_dim="SEX")) == {
        "CME_MRY0T4", "HVA_PMTCT_MTCT", "NT_ANT_HAZ_NE2"
    }


def test_has_dim_filter_is_discriminating():
    # RESIDENCE: HVA + NT carry it; CME_MRY0T4 does not.
    assert set(list_indicators(has_dim="RESIDENCE")) == {"HVA_PMTCT_MTCT", "NT_ANT_HAZ_NE2"}
    # MATERNAL_EDU_LVL: only the nutrition indicator.
    assert set(list_indicators(has_dim="MATERNAL_EDU_LVL")) == {"NT_ANT_HAZ_NE2"}


def test_unknown_dim_returns_empty():
    assert list_indicators(has_dim="NOT_A_REAL_DIM") == {}


def test_filters_combine():
    # prefix + has_dim
    assert set(list_indicators(prefix="HVA_", has_dim="RESIDENCE")) == {"HVA_PMTCT_MTCT"}
    # prefix that excludes the only RESIDENCE-less code, intersected with tier
    assert set(list_indicators(tier=1, has_dim="MATERNAL_EDU_LVL")) == {"NT_ANT_HAZ_NE2"}


def test_no_filters_returns_all():
    assert set(list_indicators()) == {"CME_MRY0T4", "HVA_PMTCT_MTCT", "NT_ANT_HAZ_NE2"}
