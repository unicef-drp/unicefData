"""#A2 (issue #95) + #A0 (issue #93) — dataflow resolution accessors.

- ``primary_dataflow(code)``: the indicator's *actual* primary dataflow, read
  from canonical 738-indicator metadata (``dataflows[0]``); ``None`` for tier-2.
- ``fallback_dataflow_for_indicator(code)``: the full fallback chain
  (overrides -> canonical metadata -> API codelist cache -> prefix inference ->
  default). The v2.6 rename of the now-deprecated ``get_dataflow_for_indicator``.

These run against the real metadata (no cache monkeypatch) on purpose — #A0
makes resolution metadata-first, so the canonical metadata is what matters.
"""

import warnings

import pytest

from unicefdata.indicator_registry import (
    KNOWN_CORRECT_DATAFLOWS,
    fallback_dataflow_for_indicator,
    get_dataflow_for_indicator,
    primary_dataflow,
)


class TestPrimaryDataflow:
    def test_tier1_returns_first_listed_dataflow(self):
        assert primary_dataflow("CME_MRY0T4") == "CME"
        assert primary_dataflow("IM_MCV1") == "IMMUNISATION"
        assert primary_dataflow("NT_ANT_HAZ_NE2") == "NUTRITION"

    def test_single_dataflow_indicator_coerced(self):
        # ED_CR_L1_UIS_MOD is stored as a bare string on disk; #A1 makes it a list.
        assert primary_dataflow("ED_CR_L1_UIS_MOD") == "EDUCATION_UIS_SDG"

    def test_tier2_indicator_returns_none(self):
        # 'CME' is the dataflow-less tier-2 parent indicator.
        assert primary_dataflow("CME") is None

    def test_absent_code_returns_none(self):
        assert primary_dataflow("TOTALLY_FAKE_IND_XYZ") is None


class TestFallbackResolution:
    def test_metadata_first_for_known_indicators(self):
        assert fallback_dataflow_for_indicator("CME_MRY0T4") == "CME"
        assert fallback_dataflow_for_indicator("NT_ANT_HAZ_NE2") == "NUTRITION"
        assert fallback_dataflow_for_indicator("IM_MCV1") == "IMMUNISATION"

    def test_unknown_indicator_returns_default(self):
        assert fallback_dataflow_for_indicator("NONEXISTENT_CODE") == "GLOBAL_DATAFLOW"

    def test_custom_default_is_respected(self):
        assert fallback_dataflow_for_indicator("NONEXISTENT_CODE", default="ZZZ") == "ZZZ"


class TestOverrideGate:
    """#93 (closed): the override table is empty, and resolution is unharmed.

    This class used to guard 22 entries and assert that at least 8 were
    load-bearing, deliberately failing the day they stopped being so - its
    message was "all overrides now match the metadata primary - the table can be
    retired (issue #93)". That day came. Measured against the live API:

        20  metadata primary already equalled the override
         1  ED_ANAR_L02 - promoted to match, preserving the resolution it
            already had. Worth revisiting on its own: EDUCATION returns 793
            rows (2015-2020) against EDUCATION_UIS_SDG's 536, and its sibling
            ED_ANAR_L2 sits on EDUCATION. Switching a data source is not a
            refactor, so it is not done here.
         1  PT_F_15-49_FGM_TND - PT_FGM, GLOBAL_DATAFLOW and PT all 404

    The six ED_* math/reading codes became redundant because the metadata was
    fixed, not by luck: EDUCATION_UIS_SDG was promoted ahead of EDUCATION in
    their dataflows list, where it carries 1.5-2.2x more rows.

    What is guarded now is the outcome, not the mechanism.
    """

    # Where each formerly-overridden code must still resolve. Written out rather
    # than derived, so a metadata regression that silently changes a resolution
    # fails here instead of agreeing with itself.
    EXPECTED = {
        "ED_CR_L1_UIS_MOD": "EDUCATION_UIS_SDG",
        "ED_CR_L2_UIS_MOD": "EDUCATION_UIS_SDG",
        "ED_CR_L3_UIS_MOD": "EDUCATION_UIS_SDG",
        "ED_ROFST_L1_UIS_MOD": "EDUCATION_UIS_SDG",
        "ED_ROFST_L2_UIS_MOD": "EDUCATION_UIS_SDG",
        "ED_ROFST_L3_UIS_MOD": "EDUCATION_UIS_SDG",
        "ED_MAT_G23": "EDUCATION_UIS_SDG",
        "ED_MAT_L1": "EDUCATION_UIS_SDG",
        "ED_MAT_L2": "EDUCATION_UIS_SDG",
        "ED_READ_G23": "EDUCATION_UIS_SDG",
        "ED_READ_L1": "EDUCATION_UIS_SDG",
        "ED_READ_L2": "EDUCATION_UIS_SDG",
        "ED_ANAR_L02": "EDUCATION_UIS_SDG",
        "PT_F_15-49_FGM": "PT_FGM",
        "PT_F_0-14_FGM": "PT_FGM",
        "PT_F_15-19_FGM_TND": "PT_FGM",
        "PT_F_15-49_FGM_ELIM": "PT_FGM",
        "PT_M_15-49_FGM_ELIM": "PT_FGM",
        "PT_F_20-24_MRD_U15": "PT_CM",
        "PT_F_20-24_MRD_U18_TND": "PT_CM",
        "PV_CHLD_DPRV-S-L1-HS": "CHLD_PVTY",
    }

    def test_override_table_is_empty(self):
        assert KNOWN_CORRECT_DATAFLOWS == {}, (
            "the override table has entries again - if that is deliberate, "
            "record the row counts that justify each one (see issue #93; one of "
            "the original 22 was steering callers to a smaller dataset)"
        )

    def test_formerly_overridden_codes_still_resolve_correctly(self):
        wrong = {
            code: primary_dataflow(code)
            for code, expected in self.EXPECTED.items()
            if primary_dataflow(code) != expected
        }
        assert wrong == {}, f"metadata regressed for: {wrong}"

    def test_resolution_matches_metadata_now_that_the_table_is_empty(self):
        wrong = {
            code: (fallback_dataflow_for_indicator(code), primary_dataflow(code))
            for code in self.EXPECTED
            if fallback_dataflow_for_indicator(code) != primary_dataflow(code)
        }
        assert wrong == {}, f"resolver and metadata disagree for: {wrong}"

    def test_indicator_with_no_data_anywhere_is_tier2(self):
        # PT_F_15-49_FGM_TND 404s in PT_FGM, GLOBAL_DATAFLOW and PT, while the
        # sibling PT_F_15-19_FGM_TND returns 518 rows from PT_FGM. No dataflow
        # ordering fixes an indicator with no data.
        import importlib
        meta = getattr(importlib.import_module("unicefdata.unicefdata"),
                       "INDICATORS_METADATA", {}).get("PT_F_15-49_FGM_TND")
        assert meta is not None
        assert int(meta.get("tier", 0)) == 2
        assert not meta.get("dataflows")


class TestDeprecation:
    def test_get_dataflow_for_indicator_emits_deprecationwarning(self):
        with pytest.warns(DeprecationWarning):
            result = get_dataflow_for_indicator("CME_MRY0T4")
        assert result == "CME"

    def test_deprecated_alias_matches_new_name(self):
        with warnings.catch_warnings():
            warnings.simplefilter("ignore", DeprecationWarning)
            old = get_dataflow_for_indicator("CME_MRY0T4")
        assert old == fallback_dataflow_for_indicator("CME_MRY0T4")
