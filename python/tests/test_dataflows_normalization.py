"""#A1 (issue #94) — the ``dataflows`` field is always ``list[str]`` at the runtime boundary.

The on-disk metadata YAML stores single-dataflow (tier-1) indicators as a bare
string (124 in the canonical r/inst copy) and multi-dataflow ones as a list.
``_load_indicators_metadata`` coerces the bare strings to list form so downstream
code that does ``dataflows[0]`` never indexes into a string. Tier-2 indicators
carry no resolvable dataflows and are left untouched.

These assert the loaded ``INDICATORS_METADATA`` contract (post-normalisation),
which is what every Python consumer actually sees — independent of the on-disk
serialisation, which the generator fix (always-list) brings into line on the
next metadata regeneration.
"""

from unicefdata.unicefdata import INDICATORS_METADATA


def _tier(meta):
    t = meta.get("tier")
    return int(t) if isinstance(t, (int, float)) else t


def test_no_indicator_exposes_str_dataflows():
    """Loader normaliser leaves zero bare-string dataflows."""
    offenders = [
        code
        for code, meta in INDICATORS_METADATA.items()
        if isinstance(meta, dict) and isinstance(meta.get("dataflows"), str)
    ]
    assert offenders == [], (
        f"{len(offenders)} indicators still expose 'dataflows' as a bare string: "
        f"{offenders[:5]}"
    )


def test_tier1_indicators_have_nonempty_list_dataflows():
    """Every tier-1 indicator carrying a dataflows field exposes a non-empty list."""
    tier1_with_df = {
        code: meta
        for code, meta in INDICATORS_METADATA.items()
        if isinstance(meta, dict) and _tier(meta) == 1 and "dataflows" in meta
    }
    assert tier1_with_df, "expected tier-1 indicators carrying a dataflows field"
    bad = [
        code
        for code, meta in tier1_with_df.items()
        if not (isinstance(meta["dataflows"], list) and meta["dataflows"])
    ]
    assert bad == [], f"tier-1 indicators with non-list/empty dataflows: {bad[:5]}"


def test_tier2_indicators_have_no_resolvable_dataflows():
    """Decision (#A1): tier-2 indicators stay dataflows-less (absent/None/empty)."""
    bad = [
        code
        for code, meta in INDICATORS_METADATA.items()
        if isinstance(meta, dict) and _tier(meta) == 2 and meta.get("dataflows")
    ]
    assert bad == [], f"tier-2 indicators with resolvable dataflows: {bad[:5]}"


def test_known_single_dataflow_indicator_is_coerced_to_list():
    """ED_CR_L1_UIS_MOD is stored as a bare string on disk; load yields a list."""
    meta = INDICATORS_METADATA.get("ED_CR_L1_UIS_MOD")
    assert meta is not None, "ED_CR_L1_UIS_MOD missing from metadata"
    assert meta["dataflows"] == ["EDUCATION_UIS_SDG"]


def test_normalizer_is_idempotent_and_handles_edge_shapes():
    """The normaliser coerces str, preserves list, and leaves other shapes alone."""
    from unicefdata.unicefdata import _normalize_dataflows_field

    sample = {
        "A": {"dataflows": "CME"},               # bare string -> list
        "B": {"dataflows": ["NUTRITION", "GLOBAL_DATAFLOW"]},  # list preserved
        "C": {"tier": 2},                          # tier-2, no field -> untouched
        "D": {"dataflows": None},                  # explicit null -> untouched (falsy)
    }
    out = _normalize_dataflows_field(sample)
    assert out["A"]["dataflows"] == ["CME"]
    assert out["B"]["dataflows"] == ["NUTRITION", "GLOBAL_DATAFLOW"]
    assert "dataflows" not in out["C"]
    assert out["D"]["dataflows"] is None
    # idempotent: a second pass changes nothing
    assert _normalize_dataflows_field(out)["A"]["dataflows"] == ["CME"]
