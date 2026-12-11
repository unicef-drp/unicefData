"""#B1 (issue #96) — unicefdata.dimensions_for(code) -> {dim_id: [values]}.

One-call dimension awareness: the indicator's primary-dataflow disaggregation
dimensions and their codelist values, routing dims excluded, {} for tier-2.

Targets indicators whose dataflow YAML is present with populated values in the
dev tree (CME, NUTRITION via the r/inst metadata root).
"""

import pytest

import unicefdata.dimensions as _dim
from unicefdata.dimensions import dimensions_for, _ROUTING_DIMS


class TestDimensionsFor:
    def test_returns_dims_with_values_for_known_indicator(self):
        dims = dimensions_for("CME_MRY0T4")
        assert isinstance(dims, dict) and dims, "expected non-empty dims for CME_MRY0T4"
        assert "SEX" in dims
        assert dims["SEX"] == ["F", "M", "_T"]
        assert "WEALTH_QUINTILE" in dims

    def test_excludes_routing_dimensions(self):
        for code in ("CME_MRY0T4", "NT_ANT_HAZ_NE2"):
            dims = dimensions_for(code)
            assert not (set(dims) & _ROUTING_DIMS), (
                f"{code} leaked routing dims: {set(dims) & _ROUTING_DIMS}"
            )

    def test_all_values_are_string_lists(self):
        for dim, vals in dimensions_for("NT_ANT_HAZ_NE2").items():
            assert isinstance(vals, list)
            assert all(isinstance(v, str) for v in vals)

    def test_tier2_indicator_returns_empty(self):
        # 'CME' is the dataflow-less tier-2 parent -> no dimension metadata.
        assert dimensions_for("CME") == {}

    def test_absent_code_returns_empty(self):
        assert dimensions_for("TOTALLY_FAKE_IND_XYZ") == {}

    def test_restrict_to_indicator_is_a_subset_of_full(self):
        # The unrestricted view is a superset of the indicator-restricted view.
        restricted = dimensions_for("NT_ANT_HAZ_NE2", restrict_to_indicator=True)
        full = dimensions_for("NT_ANT_HAZ_NE2", restrict_to_indicator=False)
        assert set(restricted).issubset(set(full))


class TestResolverRobustness:
    """Copilot #105 follow-ups: env-var coverage + corrupt-candidate fallthrough."""

    @pytest.mark.parametrize(
        "var", ["UNICEF_DATA_HOME_PY", "UNICEF_DATA_HOME_PYTHON", "UNICEF_DATA_HOME"]
    )
    def test_env_override_honours_all_three_names(self, monkeypatch, tmp_path, var):
        for v in ("UNICEF_DATA_HOME_PY", "UNICEF_DATA_HOME_PYTHON", "UNICEF_DATA_HOME"):
            monkeypatch.delenv(v, raising=False)
        monkeypatch.setenv(var, str(tmp_path))
        expected = tmp_path / "metadata" / "current"
        assert expected in _dim._candidate_metadata_dirs(), f"{var} not honoured"

    def test_load_dataflow_yaml_skips_corrupt_candidate(self, monkeypatch, tmp_path):
        bad = tmp_path / "bad"
        good = tmp_path / "good"
        bad.mkdir()
        good.mkdir()
        (bad / "CME.yaml").write_text("[unterminated", encoding="utf-8")  # invalid YAML
        (good / "CME.yaml").write_text(
            "dimensions:\n- id: SEX\n  values: [F, M, _T]\n", encoding="utf-8"
        )
        monkeypatch.setattr(_dim, "_candidate_dataflow_dirs", lambda: [bad, good])
        out = _dim._load_dataflow_yaml("CME")
        # Must fall through the corrupt 'bad' copy to the valid 'good' one.
        assert out.get("dimensions"), "should have used the valid later candidate"


class TestOverrideAwareDataflow:
    """Copilot #105: dimensions_for must resolve the dataflow the SAME way
    unicefData queries it — an override wins over the metadata primary — so
    override indicators aren't shown dimension values they can't actually use."""

    def test_indicator_with_corrected_metadata_uses_the_richer_dataflow(self):
        # Was: asserted ED_MAT_L1 resolved via KNOWN_CORRECT_DATAFLOWS. The
        # requirement behind that (Copilot #105) is unchanged - dimensions_for
        # must resolve the dataflow the same way unicefData queries it - but the
        # override table is empty since #93, and ED_MAT_L1 now reaches
        # EDUCATION_UIS_SDG because the metadata lists it first. It carries 385
        # rows against EDUCATION's 171 (2015-2020), which is why it is primary.
        assert _dim._dataflow_for_dimensions("ED_MAT_L1") == "EDUCATION_UIS_SDG"

    def test_non_override_indicator_uses_primary(self):
        from unicefdata.indicator_registry import primary_dataflow

        assert _dim._dataflow_for_dimensions("CME_MRY0T4") == primary_dataflow("CME_MRY0T4")

    def test_tier2_returns_none(self):
        assert _dim._dataflow_for_dimensions("CME") is None
