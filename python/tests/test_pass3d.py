"""Pass-3d surfaces: resolvability, dataflow() search, SDG digit levels, rdmrecord.

Covers ``internal/RDM_INTEGRATION_ROADMAP.md``, "Pass 3d":

1. **info() must never dead-end** — the locked three-way contract. The shipped
   bug: ``describe`` rendered ``SP_QLTY_MNHC`` / ``SP_POLIO_TRANS`` as clickable
   related indicators and clicking one raised ``r(111)``, because those codes
   are *unpublished* in RDM and therefore reach neither the SDMX codelist nor
   the sync's fetched set.
2. **the reference-only store** — every code named by any ``related_indicators``
   list now resolves offline.
3. **dataflow() search filter**, AND-composing with the rest.
4. **sdg() at 1, 2 and 3 digits** plus a lettered target.
5. **rdmrecord** (export path A) — the JSON→YAML converter, offline.

All offline: the counts are asserted against the shipped metadata, and the same
numbers are asserted in the R suite (``test-pass3d.R``) and the Stata QA
(``test_pass3d.do``), which is what makes them cross-language claims.
"""

import json

import pytest
import yaml

from unicefdata.indicator_card import (
    format_indicator_card,
    get_indicator_card,
    match_row,
    search_index,
)
from unicefdata.indicator_registry import search_indicators
from unicefdata.rdm_record import json_to_yaml

# A published indicator, an SDMX indicator with no RDM record, and the two
# reference-only codes from the shipped bug report.
CODE_FULL = "CME_MRY0T4"
CODE_NO_RDM = "COD_DENGUE"
CODE_REFERENCE_ONLY = "SP_QLTY_MNHC"
CODE_REFERENCE_ONLY_2 = "SP_POLIO_TRANS"


# ===========================================================================
# 1. The three-way resolvability contract
# ===========================================================================

class TestResolvability:
    """A code known to EITHER upstream source renders; only the third errors."""

    def test_registry_code_without_rdm_renders_and_says_so(self):
        """In the registry, no RDM record -> the SDMX card + a plain statement."""
        card = get_indicator_card(CODE_NO_RDM)
        assert card["found"] is True
        assert card["identity"]["has_sdmx"] is True
        assert card["identity"]["has_rdm"] is False
        assert "No RDM reference metadata" in card["message"]

        text = format_indicator_card(card, width=100)
        assert "No RDM reference metadata" in text
        # It still offers the fetch: this indicator HAS data.
        assert f'Fetch: unicefData(indicator="{CODE_NO_RDM}")' in text

    @pytest.mark.parametrize("code", [CODE_REFERENCE_ONLY, CODE_REFERENCE_ONLY_2])
    def test_reference_only_code_renders_what_rdm_knows(self, code):
        """In RDM only -> the RDM card + "reference metadata only", never r(111)."""
        card = get_indicator_card(code)
        assert card["found"] is True, f"{code} must resolve (this was the shipped bug)"
        assert card["identity"]["has_sdmx"] is False
        assert card["identity"]["has_rdm"] is True
        assert card["identity"].get("name"), "the name comes from the RDM record"
        assert "No SDMX data available" in card["message"]

        # RDM knows things about it, and the card shows them
        assert card["taxonomy"].get("sector")
        assert card["links"].get("rdm_record")
        # ... but there is no dataflow to query, so no api_query is offered
        assert "api_query" not in card["links"]

    def test_reference_only_card_offers_no_fetch(self):
        """No dataflow means no fetch hint — a fetch could only come back empty."""
        text = format_indicator_card(
            get_indicator_card(CODE_REFERENCE_ONLY), width=100
        )
        assert "Fetch:" not in text
        assert "Reference only:" in text
        assert "No SDMX data available" in text

    def test_unknown_code_still_reports_not_found(self):
        """In neither source -> found False and the search hint, as before."""
        card = get_indicator_card("NO_SUCH_INDICATOR_XYZ")
        assert card["found"] is False
        assert "not found" in card["message"]
        assert "search_indicators()" in card["message"]


# ===========================================================================
# 2. Every related code resolves (the root fix)
# ===========================================================================

def _related_codes():
    from unicefdata.unicefdata import _get_rdm_registry

    codes = []
    seen = set()
    for record in _get_rdm_registry().values():
        if not isinstance(record, dict):
            continue
        raw = record.get("related_indicators")
        if not raw:
            continue
        for code in str(raw).split(";"):
            code = code.strip()
            if code and code not in seen:
                seen.add(code)
                codes.append(code)
    return codes


class TestRelatedResolvability:
    """The links the package renders must all lead somewhere."""

    def test_every_related_code_resolves_offline(self):
        codes = _related_codes()
        assert len(codes) > 100, "expected 100+ distinct related codes"
        unresolved = [c for c in codes if not get_indicator_card(c)["found"]]
        assert unresolved == [], f"{len(unresolved)} dead related link(s): {unresolved[:10]}"

    def test_reference_only_codes_are_excluded_from_search_by_default(self):
        """Search keeps the registry as its universe, so these do not pollute it."""
        index = search_index()
        assert CODE_REFERENCE_ONLY not in index
        assert CODE_FULL in index
        hits = search_indicators(query=CODE_REFERENCE_ONLY, quiet=True, limit=0)
        assert CODE_REFERENCE_ONLY not in list(hits["code"])


# ===========================================================================
# 3. dataflow() search filter
# ===========================================================================

class TestDataflowFilter:
    """Membership, not category: an indicator belongs to several dataflows."""

    def test_dataflow_filter_matches_membership(self):
        hits = search_indicators(dataflow="CME", quiet=True, limit=0)
        assert len(hits) == 34, "the R and Stata suites assert the same 34"
        assert CODE_FULL in list(hits["code"])

    def test_dataflow_filter_is_case_insensitive(self):
        assert len(search_indicators(dataflow="cme", quiet=True, limit=0)) == len(
            search_indicators(dataflow="CME", quiet=True, limit=0)
        )

    def test_dataflow_and_composes_with_sdg(self):
        both = search_indicators(dataflow="CME", sdg="3", quiet=True, limit=0)
        assert len(both) == 2
        assert set(both["code"]) <= set(search_indicators(dataflow="CME", quiet=True, limit=0)["code"])
        assert set(both["code"]) <= set(search_indicators(sdg="3", quiet=True, limit=0)["code"])

    def test_unknown_dataflow_matches_nothing(self):
        assert len(search_indicators(dataflow="NO_SUCH_DATAFLOW", quiet=True, limit=0)) == 0

    def test_dataflow_matches_whole_ids_only(self):
        """CME is a prefix of CME_DF_2021_WQ — a prefix must not match."""
        assert len(search_indicators(dataflow="CME_DF", quiet=True, limit=0)) == 0

    def test_global_dataflow_is_the_broad_membership(self):
        """Membership is a SET: CME indicators are in GLOBAL_DATAFLOW too.

        Not every one: since the 2026-12-04 vintage UNICEF serves the three
        CME_ARR_* (annual rate of reduction) indicators only from CME.
        """
        glob = search_indicators(dataflow="GLOBAL_DATAFLOW", quiet=True, limit=0)
        cme = search_indicators(dataflow="CME", quiet=True, limit=0)
        assert len(glob) > len(cme)
        cme_only = set(cme["code"]) - set(glob["code"])
        assert "CME_MRY0T4" in set(glob["code"])
        assert cme_only <= {"CME_ARR_10T19", "CME_ARR_SBR", "CME_ARR_U5MR"}

    def test_limit_zero_is_required_for_a_complete_count(self):
        """limit defaults to 50 and truncates — the Stata mirror uses limit(0)."""
        capped = search_indicators(dataflow="GLOBAL_DATAFLOW", quiet=True)
        full = search_indicators(dataflow="GLOBAL_DATAFLOW", quiet=True, limit=0)
        assert len(capped) == 50
        assert len(full) > 50

    def test_match_row_dataflow_filter_is_the_shared_primitive(self):
        assert match_row(CODE_FULL, dataflow="CME") is not None
        assert match_row(CODE_FULL, dataflow="NUTRITION") is None


# ===========================================================================
# 4. SDG digit levels (goal / target / indicator + lettered targets)
# ===========================================================================

class TestSdgDigitLevels:
    """sdg() is a prefix match that stops on a target boundary."""

    def test_three_digit_levels_nest(self):
        goal = search_indicators(sdg="3", quiet=True, limit=0)
        target = search_indicators(sdg="3.2", quiet=True, limit=0)
        indicator = search_indicators(sdg="3.2.1", quiet=True, limit=0)

        assert len(goal) == 9
        assert len(target) == 2
        assert len(indicator) == 1

        assert set(indicator["code"]) <= set(target["code"]) <= set(goal["code"])
        assert CODE_FULL in list(indicator["code"])

    def test_lettered_target_matches_at_its_own_level(self):
        lettered = search_indicators(sdg="2.2.2a", quiet=True, limit=0)
        assert len(lettered) == 1
        # ... and its numeric sibling is a DIFFERENT target, not a prefix of it
        assert len(search_indicators(sdg="2.2.2", quiet=True, limit=0)) == 0

    def test_goal_level_never_crosses_a_digit_boundary(self):
        """sdg("1") is Goal 1 only — it must never reach 16.x."""
        goal1 = search_indicators(sdg="1", quiet=True, limit=0)
        for target in goal1["sdg_target"]:
            assert target == "1" or target.startswith("1.")


# ===========================================================================
# 5. rdmrecord — export path A ("what RDM says")
# ===========================================================================

class TestRdmRecordConverter:
    """The JSON -> YAML conversion, offline (no API call)."""

    PAYLOAD = {
        "indicatorId": 584,
        "code": "SP_QLTY_MNHC",
        "isPublished": False,
        "ratio": 1.5,
        "empty_object": {},
        "empty_list": [],
        "text": "para one\n\npara two",
        "quoted": 'he said "hi" \\ then left',
        "attributes": [
            {"attributeCode": "NAME", "weight": 1},
            {"attributeCode": "DEFINITION", "weight": 2},
        ],
        "nested": {"a": {"b": [1, 2, 3]}},
    }

    def test_yaml_round_trips_to_the_same_object(self):
        text = json_to_yaml(self.PAYLOAD)
        assert yaml.safe_load(text) == self.PAYLOAD

    def test_every_scalar_is_single_line(self):
        """The Mata YAML reader is line-oriented: no block scalars, no folding."""
        text = json_to_yaml(self.PAYLOAD)
        assert ": |" not in text and ": >" not in text
        assert not any(line.endswith("\\") for line in text.splitlines())
        # the multi-paragraph text survives as an escape on ONE physical line
        text_lines = [ln for ln in text.splitlines() if ln.startswith("text:")]
        assert len(text_lines) == 1
        assert "\\n\\n" in text_lines[0]

    def test_empty_containers_render_inline(self):
        text = json_to_yaml(self.PAYLOAD)
        assert "empty_object: {}" in text
        assert "empty_list: []" in text

    def test_a_json_string_that_looks_numeric_stays_a_string(self):
        """Quoting unconditionally is what stops "19" becoming 19 on the way back."""
        payload = {"sector": "19", "flag": "true", "nothing": "null"}
        loaded = yaml.safe_load(json_to_yaml(payload))
        assert loaded == payload
        assert isinstance(loaded["sector"], str)
        assert isinstance(loaded["flag"], str)
        assert isinstance(loaded["nothing"], str)

    def test_export_writes_both_encodings(self, tmp_path, monkeypatch):
        """saving path A: JSON verbatim, YAML converted — no network in the test."""
        # `unicefdata.rdm_record` is the re-exported FUNCTION, so the module
        # has to come from sys.modules rather than the package attribute.
        import importlib

        module = importlib.import_module("unicefdata.rdm_record")

        served = json.dumps(self.PAYLOAD, ensure_ascii=False)

        class _FakeResponse:
            status_code = 200
            encoding = "utf-8"
            text = served

            def raise_for_status(self):
                return None

        monkeypatch.setattr(module.requests, "get", lambda *a, **k: _FakeResponse())

        json_path = tmp_path / "rec.json"
        record = module.rdm_record("SP_QLTY_MNHC", saving=json_path)
        assert record == self.PAYLOAD
        # verbatim: byte-for-byte what the API served
        assert json_path.read_text(encoding="utf-8") == served

        yaml_path = tmp_path / "rec.yaml"
        module.rdm_record("SP_QLTY_MNHC", saving=yaml_path)
        assert yaml.safe_load(yaml_path.read_text(encoding="utf-8")) == self.PAYLOAD

        # the replace guard
        with pytest.raises(FileExistsError):
            module.rdm_record("SP_QLTY_MNHC", saving=yaml_path)
        module.rdm_record("SP_QLTY_MNHC", saving=yaml_path, replace=True)

        # format() overrides the extension, and an unknown one is an error
        txt_path = tmp_path / "rec.txt"
        module.rdm_record("SP_QLTY_MNHC", saving=txt_path, format="yaml")
        assert yaml.safe_load(txt_path.read_text(encoding="utf-8")) == self.PAYLOAD
        with pytest.raises(ValueError):
            module.rdm_record("SP_QLTY_MNHC", saving=tmp_path / "x.out", format="toml")
