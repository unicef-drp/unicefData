"""
RDM Client Tests (RDM JSON -> enrichment YAML)
===============================================
Tests that the RDM normalization layer maps raw API responses onto the
pinned enrichment schema and that the YAML merge honors the
fill-only-if-empty and best-effort (fail-soft) rules. Uses trimmed real
JSON fixtures from tests/fixtures/rdm/.

All tests run offline: RDM payloads come from fixtures, and the outage
test uses `responses` with no registered rdmapi.unicef.org mocks so every
HTTP call raises.

Test IDs: RDM-01 through RDM-17
"""

import json
import pytest
import responses
import yaml
from pathlib import Path

# ---------------------------------------------------------------------------
# Fixture paths
# ---------------------------------------------------------------------------
FIXTURES = Path(__file__).resolve().parent / "fixtures" / "rdm"

# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

def load_fixture(name: str) -> dict:
    """Load a JSON fixture file."""
    with open(FIXTURES / name, "r", encoding="utf-8") as f:
        return json.load(f)


@pytest.fixture
def lookups() -> dict:
    return load_fixture("lookups.json")


@pytest.fixture
def rdm_data() -> dict:
    """Pre-fetched RDM data bundle (offline substitute for the live API)."""
    return {
        "index": load_fixture("index.json"),
        "lookups": load_fixture("lookups.json"),
        "details": {
            138: load_fixture("indicator_CME_MRY0T4.json"),
            208: load_fixture("indicator_DM_POP_U18.json"),
        },
    }


@pytest.fixture
def registry_yaml(tmp_path) -> Path:
    """A miniature _unicefdata_indicators.yaml with matched + unmatched codes."""
    doc = {
        "_metadata": {
            "platform": "python",
            "content_type": "indicators",
            "total_indicators": 3,
        },
        "indicators": {
            "CME_MRY0T4": {
                "code": "CME_MRY0T4",
                "name": "Under-five mortality rate",
                "dataflow": "GLOBAL_DATAFLOW",
                "description": "",
            },
            "DM_POP_U18": {
                "code": "DM_POP_U18",
                "name": "Population under age 18",
                "dataflow": "GLOBAL_DATAFLOW",
                "description": "Existing SDMX description (authoritative)",
            },
            # Hand-crafted unmatched case: COD_* series have no RDM record
            "COD_DENGUE": {
                "code": "COD_DENGUE",
                "name": "Deaths from dengue",
                "dataflow": "CAUSE_OF_DEATH",
                "description": "",
            },
        },
    }
    path = tmp_path / "_unicefdata_indicators.yaml"
    with open(path, "w", encoding="utf-8") as f:
        yaml.dump(doc, f, default_flow_style=False, allow_unicode=True, sort_keys=False)
    return path


# ===========================================================================
# RDM-01 to RDM-05: normalize_rdm mapping (rich case, CME_MRY0T4)
# ===========================================================================

class TestNormalizeRich:
    """normalize_rdm on the rich CME_MRY0T4 record."""

    @pytest.fixture(autouse=True)
    def _normalize(self, lookups):
        from unicefdata.rdm_client import normalize_rdm
        self.result = normalize_rdm(load_fixture("indicator_CME_MRY0T4.json"), lookups)

    def test_rdm01_provenance_keys(self):
        """RDM-01: rdm_id / rdm_code / rdm_published mapped; rdm_code kept
        because it differs from the helix code."""
        record = self.result["record"]
        assert record["rdm_id"] == 138
        assert record["rdm_code"] == "MRY0T4"
        assert record["rdm_published"] is True

    def test_rdm02_definition_mapped(self):
        """RDM-02: DEFINITION attribute -> definition."""
        record = self.result["record"]
        assert record["definition"].startswith(
            "Probability of dying between birth and exactly 5 years of age"
        )

    def test_rdm03_sector_ids_resolved_to_names(self):
        """RDM-03: sector '5' / domain '6' resolve to names via /api/sectors
        lookups; empty subdomain omitted."""
        record = self.result["record"]
        assert record["sector"] == "Child mortality"
        assert record["domain"] == "Child mortality"
        assert "subdomain" not in record

    def test_rdm04_classification_flags(self):
        """RDM-04: boolean classifications collapse to is_* flags (all six);
        the string-typed 'SDG Indicator: 3.2.1' does not override the
        boolean, and the empty 'Strategic Plan Indicator' string is
        omitted."""
        record = self.result["record"]
        assert record["is_sdg"] is True
        assert record["is_sowc"] is False
        assert record["is_covid"] is False
        assert record["is_emergency"] is False
        assert record["is_countdown2030"] is False
        assert record["is_unicef_custodian"] is False
        assert "sp_indicator" not in record  # empty string in RDM -> omitted

    def test_rdm05_na_attributes_omitted_and_details_present(self):
        """RDM-05: 'NA' numerator/denominator omitted from the short record;
        long-form texts land in the details record."""
        record = self.result["record"]
        details = self.result["details"]
        assert "numerator" not in record
        assert "denominator" not in record
        assert record["indicator_type"] == "Impact"
        assert "MNCH_ANC4" in record["related_indicators"]
        for key in ("rationale", "concepts", "limitations",
                    "computation_method", "sdg_progress_methodology"):
            assert key in details, f"missing details key: {key}"


# ===========================================================================
# RDM-06 to RDM-07: normalize_rdm mapping (minimal case + truncation)
# ===========================================================================

class TestNormalizeMinimal:
    """normalize_rdm on the minimal DM_POP_U18 record and the truncation rule."""

    def test_rdm06_minimal_record(self, lookups):
        """RDM-06: minimal record maps its few attributes; rdm_code omitted
        when identical to the helix code."""
        from unicefdata.rdm_client import normalize_rdm
        result = normalize_rdm(load_fixture("indicator_DM_POP_U18.json"), lookups)
        record = result["record"]
        assert record["rdm_id"] == 208
        assert "rdm_code" not in record  # code == helixCode
        assert record["numerator"] == "Population under age 18"
        assert "denominator" not in record  # 'NA'
        assert record["additional_details"] == "Expressed in thousands"
        assert record["aggregation_method"] == "Accumulation over countries"
        assert record["aggregation_population"] == "Population under 18"
        assert record["sector"] == "Demography"
        assert record["domain"] == "Demography"
        assert record["tags"] == "under-eighteen"
        assert record["is_covid"] is True
        assert "is_sdg" not in record  # RDM provides no SDG classification here

    def test_rdm07_definition_truncated_at_300(self, lookups):
        """RDM-07: definition > 300 chars truncated to 297 + '...' in the
        short record; details keep the full text."""
        from unicefdata.rdm_client import normalize_rdm
        long_definition = "x" * 350
        indicator = {
            "indicatorId": 999,
            "code": "LONG",
            "helixCode": "TST_LONG",
            "isPublished": True,
            "attributes": [
                {"attributeCode": "DEFINITION", "value": long_definition,
                 "languageISO": "eng"},
            ],
        }
        result = normalize_rdm(indicator, lookups)
        assert len(result["record"]["definition"]) == 300
        assert result["record"]["definition"] == "x" * 297 + "..."
        assert result["details"]["definition"] == long_definition


# ===========================================================================
# RDM-08 to RDM-11: enrich_indicators_yaml merge rules
# ===========================================================================

class TestEnrichMerge:
    """YAML merge: fill-only-if-empty, unmatched passthrough, provenance."""

    def test_rdm08_fill_only_if_empty(self, registry_yaml, tmp_path, rdm_data):
        """RDM-08: empty description filled from RDM definition; non-empty
        SDMX description never overwritten."""
        from unicefdata.rdm_client import enrich_indicators_yaml
        details_path = tmp_path / "_unicefdata_indicator_details.yaml"
        matched, unmatched, unmatched_codes = enrich_indicators_yaml(
            registry_yaml, details_path, rdm_data=rdm_data,
        )
        assert (matched, unmatched) == (2, 1)
        assert unmatched_codes == ["COD_DENGUE"]

        with open(registry_yaml, "r", encoding="utf-8") as f:
            data = yaml.safe_load(f)
        cme = data["indicators"]["CME_MRY0T4"]
        dm = data["indicators"]["DM_POP_U18"]
        # Empty description filled from RDM definition
        assert cme["description"].startswith("Probability of dying")
        # Non-empty description untouched (SDMX stays authoritative)
        assert dm["description"] == "Existing SDMX description (authoritative)"
        # New RDM keys added alongside
        assert cme["rdm_id"] == 138
        assert dm["is_covid"] is True

    def test_rdm09_unmatched_passthrough(self, registry_yaml, tmp_path, rdm_data):
        """RDM-09: unmatched indicators pass through byte-identical (no RDM
        keys added, existing fields untouched)."""
        from unicefdata.rdm_client import enrich_indicators_yaml
        with open(registry_yaml, "r", encoding="utf-8") as f:
            before = yaml.safe_load(f)["indicators"]["COD_DENGUE"]
        enrich_indicators_yaml(
            registry_yaml, tmp_path / "details.yaml", rdm_data=rdm_data,
        )
        with open(registry_yaml, "r", encoding="utf-8") as f:
            after = yaml.safe_load(f)["indicators"]["COD_DENGUE"]
        assert after == before
        assert "rdm_id" not in after

    def test_rdm10_provenance_header(self, registry_yaml, tmp_path, rdm_data):
        """RDM-10: _metadata header gains rdm_* provenance keys."""
        from unicefdata.rdm_client import enrich_indicators_yaml
        enrich_indicators_yaml(
            registry_yaml, tmp_path / "details.yaml", rdm_data=rdm_data,
        )
        with open(registry_yaml, "r", encoding="utf-8") as f:
            header = yaml.safe_load(f)["_metadata"]
        assert header["rdm_source"] == "https://rdmapi.unicef.org"
        assert header["rdm_matched"] == 2
        assert header["rdm_unmatched"] == 1
        assert "rdm_synced_at" in header

    def test_rdm11_details_file_single_line_scalars(self, registry_yaml, tmp_path, rdm_data):
        """RDM-11: details YAML round-trips and holds one key per line
        (no block scalars, so Stata's line parser can read it)."""
        from unicefdata.rdm_client import enrich_indicators_yaml
        details_path = tmp_path / "_unicefdata_indicator_details.yaml"
        enrich_indicators_yaml(registry_yaml, details_path, rdm_data=rdm_data)

        with open(details_path, "r", encoding="utf-8") as f:
            content = f.read()
        doc = yaml.safe_load(content)
        assert "CME_MRY0T4" in doc["indicators"]
        assert doc["indicators"]["CME_MRY0T4"]["rationale"].startswith("Mortality rates")
        # No block scalars, and every details key starts its own line
        assert "|-" not in content and ": |" not in content
        for key in ("definition", "rationale", "computation_method"):
            assert f"    {key}:" in content


# ===========================================================================
# RDM-12: fail-soft on RDM outage
# ===========================================================================

class TestFailSoft:
    """An RDM outage must never abort the sync nor clobber existing YAML."""

    @responses.activate
    def test_rdm12_outage_fails_soft(self, registry_yaml, tmp_path, capsys):
        """RDM-12: with all rdmapi.unicef.org calls failing (no mocks
        registered -> ConnectionError), sync_rdm_metadata returns None,
        prints a warning, and the registry YAML is unchanged."""
        from unicefdata.rdm_client import sync_rdm_metadata
        with open(registry_yaml, "r", encoding="utf-8") as f:
            before = f.read()

        result = sync_rdm_metadata(
            indicators_yaml_path=registry_yaml,
            details_yaml_path=tmp_path / "details.yaml",
            cache_dir=tmp_path / "rdm_cache",  # never the real cache
            max_retries=1,
            mirror=False,
        )

        assert result is None
        assert "WARNING: RDM enrichment failed" in capsys.readouterr().out
        with open(registry_yaml, "r", encoding="utf-8") as f:
            assert f.read() == before
        assert not (tmp_path / "details.yaml").exists()


# ===========================================================================
# RDM-13 to RDM-15: paragraph preservation (details) + flattening (main)
# ===========================================================================

class TestParagraphPreservation:
    """Details keep '\\n\\n' paragraph separators; the main YAML stays flat."""

    def test_rdm13_sp_indicator_mapped_when_non_empty(self, lookups):
        """RDM-13: a non-empty string-typed 'Strategic Plan Indicator'
        classification maps to record['sp_indicator']."""
        from unicefdata.rdm_client import normalize_rdm
        indicator = {
            "indicatorId": 998,
            "code": "TST_SP",
            "helixCode": "TST_SP",
            "isPublished": True,
            "classifications": [
                {"iclassId": 2, "name": "Strategic Plan Indicator",
                 "type": "string", "value": "3.4"},
            ],
        }
        record = normalize_rdm(indicator, lookups)["record"]
        assert record["sp_indicator"] == "3.4"

    def test_rdm14_details_preserve_paragraph_boundaries(self, lookups):
        """RDM-14: CRLF paragraph breaks in RDM long-form texts normalize to
        exactly '\\n\\n'; no CR, tab, NBSP, or lone LF survives."""
        from unicefdata.rdm_client import normalize_rdm
        details = normalize_rdm(
            load_fixture("indicator_CME_MRY0T4.json"), lookups
        )["details"]
        limitations = details["limitations"]
        assert "\n\n" in limitations  # fixture holds a \r\n\r\n break
        for field_value in details.values():
            assert "\r" not in field_value
            assert "\t" not in field_value
            assert "\xa0" not in field_value
            # Only the two-char paragraph separator remains
            assert "\n" not in field_value.replace("\n\n", "")

    def test_rdm15_yaml_files_honor_the_paragraph_contract(
        self, registry_yaml, tmp_path, rdm_data
    ):
        """RDM-15: the details YAML round-trips '\\n\\n' through one
        physical line per key (double-quoted escapes, no backslash-EOL
        folding); the main indicators YAML contains no newlines at all."""
        from unicefdata.rdm_client import enrich_indicators_yaml
        details_path = tmp_path / "_unicefdata_indicator_details.yaml"
        enrich_indicators_yaml(registry_yaml, details_path, rdm_data=rdm_data)

        with open(details_path, "r", encoding="utf-8") as f:
            content = f.read()
        # One physical line per key, never folded with a trailing backslash
        assert not any(
            line.endswith("\\") for line in content.splitlines()
        )
        for key in ("definition", "rationale", "limitations",
                    "computation_method"):
            assert f'    {key}:' in content or f'    {key}: ' in content
        # Paragraph separator survives the YAML round-trip
        doc = yaml.safe_load(content)
        limitations = doc["indicators"]["CME_MRY0T4"]["limitations"]
        assert "\n\n" in limitations
        assert "\n" not in limitations.replace("\n\n", "")

        # The MAIN indicators file stays fully flattened (no newlines)
        with open(registry_yaml, "r", encoding="utf-8") as f:
            main_doc = yaml.safe_load(f)

        def _assert_flat(obj):
            if isinstance(obj, dict):
                for value in obj.values():
                    _assert_flat(value)
            elif isinstance(obj, list):
                for value in obj:
                    _assert_flat(value)
            elif isinstance(obj, str):
                assert "\n" not in obj and "\r" not in obj
        _assert_flat(main_doc)


# ===========================================================================
# RDM-16 to RDM-17: vocabulary sidecar (_unicefdata_rdm_vocabulary.yaml)
# ===========================================================================

class TestVocabulary:
    """The sync emits the machine-readable RDM data dictionary."""

    @pytest.fixture
    def vocabulary(self, registry_yaml, tmp_path, rdm_data):
        from unicefdata.rdm_client import (
            VOCABULARY_FILENAME, enrich_indicators_yaml,
        )
        enrich_indicators_yaml(
            registry_yaml, tmp_path / "details.yaml", rdm_data=rdm_data,
        )
        path = registry_yaml.parent / VOCABULARY_FILENAME
        assert path.exists()
        with open(path, "r", encoding="utf-8") as f:
            content = f.read()
        return yaml.safe_load(content), content, registry_yaml.parent

    def test_rdm16_vocabulary_sections(self, vocabulary):
        """RDM-16: all roadmap pass-2 sections present with resolved
        content — classification catalog keyed by enrichment key, observed
        type counts, sector taxonomy, lookup name lists, tags resolved to
        helix codes, observed SDG targets."""
        doc, _, _ = vocabulary
        header = doc["_metadata"]
        assert header["content_type"] == "rdm_vocabulary"
        assert header["source"] == "https://rdmapi.unicef.org"
        assert "synced_at" in header

        cls = doc["classifications"]
        assert set(cls) == {
            "sdg_target", "sp_indicator", "is_sdg", "is_sowc", "is_covid",
            "is_emergency", "is_countdown2030", "is_unicef_custodian",
        }
        assert cls["sdg_target"] == {"name": "SDG Indicator", "type": "string"}
        assert cls["is_countdown2030"]["type"] == "boolean"

        # Observed values from the two fixture records (CME typed 'Impact')
        assert doc["indicator_types"] == {"Impact": 1}
        assert doc["sdg_targets"] == ["3.2.1"]

        # Taxonomy: NO SECTOR dropped; subdomain names nested under domains
        assert doc["sectors"] == {
            "Child mortality": {"Child mortality": ["Neonatal mortality"]},
            "Demography": {"Demography": []},
        }

        assert doc["custodians"] == ["UN IGME"]
        assert doc["data_sources"] == ["Vital registration"]
        assert doc["collection_processes"] == ["UN IGME Country consultation"]
        assert doc["year_assignment_methods"] == ["End of Fieldwork"]

        # Tag indicator IDs resolved to helix codes; unresolvable dropped
        assert doc["tags"] == {"mortality": ["CME_MRY0T4"], "orphaned tag": []}

    def test_rdm17_vocabulary_file_contract(self, vocabulary):
        """RDM-17: single-line scalars only (no block scalars, no
        backslash-EOL folding), and the sync report points at the
        vocabulary file."""
        from unicefdata.rdm_client import SYNC_REPORT_FILENAME, VOCABULARY_FILENAME
        _, content, out_dir = vocabulary
        assert "|-" not in content and ": |" not in content
        assert not any(line.endswith("\\") for line in content.splitlines())
        with open(out_dir / SYNC_REPORT_FILENAME, "r", encoding="utf-8") as f:
            report = yaml.safe_load(f)
        assert report["_metadata"]["vocabulary_file"] == VOCABULARY_FILENAME
