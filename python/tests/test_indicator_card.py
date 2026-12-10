"""Tests for the indicator card (pass ③ of internal/RDM_INTEGRATION_ROADMAP.md).

Covers the Python reference implementation of the card architecture — the
contract the R and Stata mirrors follow:

* card assembly from the shipped YAMLs (rich code, no-RDM code, unknown code);
* ``describe_indicator()`` as a stable flat view over the card;
* the text renderer behind ``info()`` (section markers + ``full=`` tiering);
* the card-store search filters (type / sdg prefix / flags / sector / tag +
  free text hitting a long-form field);
* the standalone single-indicator YAML export and its round-trip.

Everything runs offline against the metadata that ships with the package — no
network, no fixture mocking, so a card-shape regression in the shipped YAMLs
fails here too.
"""

import importlib
import json
import os
from pathlib import Path

import pytest
import yaml

card_mod = importlib.import_module('unicefdata.indicator_card')
core = importlib.import_module('unicefdata.unicefdata')
registry_mod = importlib.import_module('unicefdata.indicator_registry')

get_indicator_card = card_mod.get_indicator_card
card_to_yaml = card_mod.card_to_yaml
card_to_json = card_mod.card_to_json
card_export = card_mod.card_export
export_format_for = card_mod.export_format_for
format_indicator_card = card_mod.format_indicator_card
info = card_mod.info
describe_indicator = core.describe_indicator
search_indicators = registry_mod.search_indicators

# Separators of the cross-language dims parity fixture (build_dims_parity_fixture.py)
SEP_DIMS = '|'
SEP_NAMES = ' ;; '
SEP_LABEL = ' ~ '

RICH = 'CME_MRY0T4'      # RDM-matched, details, SDG 3.2.1, related, dims
NO_RDM = 'COD_DENGUE'    # in the registry, no RDM record
UNKNOWN = 'NO_SUCH_CODE_XYZ'


@pytest.fixture(scope='module')
def rich_card():
    return get_indicator_card(RICH)


# ---------------------------------------------------------------------------
# Card assembly — rich indicator
# ---------------------------------------------------------------------------

class TestCardRichIndicator:

    def test_top_level_keys(self, rich_card):
        assert rich_card['code'] == RICH
        assert rich_card['found'] is True
        assert 'message' not in rich_card

    def test_identity(self, rich_card):
        identity = rich_card['identity']
        assert identity['code'] == RICH
        assert identity['name'] == 'Under-five mortality rate'
        assert identity['category']
        assert isinstance(identity['dataflows'], list)
        assert 'CME' in identity['dataflows']
        assert identity['found'] is True
        assert identity['has_rdm'] is True
        assert identity['has_details'] is True

    def test_reference_definition_is_the_full_text(self, rich_card):
        definition = rich_card['reference']['definition']
        assert 'Probability of dying' in definition
        # Full text from the details file, not a truncated stub
        assert not definition.endswith('...')

    def test_long_form_paragraphs_preserved(self, rich_card):
        long_form = rich_card['long_form']
        assert 'rationale' in long_form
        assert 'concepts' in long_form
        assert 'computation_method' in long_form
        assert 'limitations' in long_form
        # Multi-paragraph values keep their real '\n\n' separators
        assert '\n\n' in long_form['computation_method']
        assert len(card_mod.paragraphs(long_form['computation_method'])) > 1

    def test_taxonomy(self, rich_card):
        taxonomy = rich_card['taxonomy']
        assert taxonomy['sector'] == 'Child mortality'
        assert taxonomy['indicator_type'] == 'Impact'
        # Multi-value fields are lists, never '; '-joined scalars
        for field in ('co_custodians', 'data_sources', 'tags'):
            if field in taxonomy:
                assert isinstance(taxonomy[field], list)

    def test_classification(self, rich_card):
        classification = rich_card['classification']
        assert classification['sdg_target'] == '3.2.1'
        assert classification['is_sdg'] is True
        for flag in card_mod.FLAG_FIELDS:
            assert isinstance(classification[flag], bool)

    def test_related_is_code_name_pairs(self, rich_card):
        related = rich_card['related']
        assert related, 'CME_MRY0T4 must carry related indicators'
        assert all(set(item) <= {'code', 'name'} for item in related)
        assert all(item['code'] for item in related)
        # At least some names resolve from the registry
        assert any('name' in item for item in related)

    def test_dims_from_the_dataflow_schema_store(self, rich_card):
        dims = rich_card['dims']
        assert dims, 'CME_MRY0T4 must carry disaggregations'
        by_dim = {d['dimension']: d for d in dims}
        assert 'SEX' in by_dim
        assert 'REF_AREA' not in by_dim          # routing dim, never a disagg
        wealth = by_dim.get('WEALTH_QUINTILE')
        assert wealth is not None
        assert 'Q1' in wealth['codes']
        assert wealth['names'][0] == 'Lowest'    # labels when resolvable

    def test_links(self, rich_card):
        links = rich_card['links']
        assert links['rdm_record'] == f'https://rdmapi.unicef.org/api/indicators/{RICH}'
        assert links['api_query'].startswith(
            'https://sdmx.data.unicef.org/ws/public/sdmxapi/rest/data/UNICEF,'
        )
        assert RICH in links['api_query']
        assert links['urn'].startswith('urn:sdmx:')

    def test_provenance(self, rich_card):
        provenance = rich_card['provenance']
        assert provenance['rdm_id'] == 138
        assert provenance['rdm_published'] is True
        assert provenance['source'] == 'UNICEF RDM + SDMX'
        assert provenance['metadata_vintage']
        assert provenance['retrieved'] == provenance['metadata_vintage'][:10]
        assert 'CME_MRY0T4' in provenance['citation']
        assert provenance['retrieved'] in provenance['citation']

    def test_lookup_is_case_insensitive_and_stripped(self):
        card = get_indicator_card('  cme_mry0t4 ')
        assert card['code'] == RICH
        assert card['found'] is True


# ---------------------------------------------------------------------------
# Card assembly — no-RDM and unknown codes
# ---------------------------------------------------------------------------

class TestCardEdgeCases:

    def test_registry_code_without_rdm_record(self):
        card = get_indicator_card(NO_RDM)
        assert card['found'] is True
        assert card['identity']['has_rdm'] is False
        assert card['identity']['has_details'] is False
        assert 'long_form' not in card
        assert 'classification' not in card
        assert 'rdm_record' not in (card.get('links') or {})
        assert NO_RDM in card['message']

    def test_unknown_code_never_raises(self):
        card = get_indicator_card(UNKNOWN)
        assert card == {
            'code': UNKNOWN,
            'found': False,
            'message': card['message'],
        }
        assert UNKNOWN in card['message']

    def test_empty_code_is_not_found(self):
        card = get_indicator_card('')
        assert card['found'] is False


# ---------------------------------------------------------------------------
# describe_indicator() — stable flat view over the card
# ---------------------------------------------------------------------------

class TestDescribeIndicatorDelegates:

    def test_flat_view_keeps_documented_keys(self):
        flat = describe_indicator(RICH)
        assert flat['code'] == RICH
        assert flat['name'] == 'Under-five mortality rate'
        assert flat['rdm_id'] == 138
        assert flat['sector'] == 'Child mortality'
        assert 'rationale' in flat
        assert 'computation_method' in flat
        assert 'message' not in flat

    def test_no_rdm_code_carries_message(self):
        flat = describe_indicator(NO_RDM)
        assert flat['code'] == NO_RDM
        assert 'message' in flat

    def test_unknown_code_shape_unchanged(self):
        flat = describe_indicator(UNKNOWN)
        assert flat == {'code': UNKNOWN, 'message': flat['message']}


# ---------------------------------------------------------------------------
# info() — text renderer
# ---------------------------------------------------------------------------

#: info() card layout v2 (roadmap pass ③b) — facts complete before the
#: narrative, then the ``Indicator details`` tail. Identical order and labels
#: in Python, R and Stata.
SECTION_MARKERS = (
    'Definition',
    'Sector',
    'Flags',
    'Dataflow',
    'Disaggreg.',
    'Related (',
    'Links',
    'Indicator details',
    'Why it matters',
    'Concepts',
    'Computation method',
    'Limitations',
    'Fetch:',
)


def markers_in(text):
    """Section markers found in a rendered card, in order of appearance."""
    found = []
    for line in text.splitlines():
        stripped = line.strip()
        for marker in SECTION_MARKERS:
            if stripped.startswith(marker):
                if not found or found[-1] != marker:
                    found.append(marker)
                break
    return found


class TestInfoRenderer:

    def test_prints_every_section_marker_and_returns_the_card(self, capsys):
        card = info(RICH)
        out = capsys.readouterr().out
        for marker in SECTION_MARKERS:
            assert marker in out, f'missing section marker: {marker}'
        assert f' {RICH} ' in out
        assert 'Under-five mortality rate' in out
        assert 'SDG 3.2.1' in out
        assert card['code'] == RICH
        assert card['found'] is True

    def test_section_order_is_layout_v2(self):
        """Facts complete before the narrative, then Indicator details."""
        text = format_indicator_card(get_indicator_card(RICH))
        assert markers_in(text) == list(SECTION_MARKERS)

    def test_header_carries_code_name_and_right_aligned_sdg(self):
        text = format_indicator_card(get_indicator_card(RICH))
        header = text.splitlines()[1]
        assert header.startswith(f' {RICH} — Under-five mortality rate')
        assert header.endswith('SDG 3.2.1')
        assert len(header) <= 78

    def test_long_header_name_wraps_to_the_gutter(self):
        # MNCH_ANC4's name is far too long for one line: it must wrap onto a
        # second line at column 15, never truncate (roadmap pass ③b).
        text = format_indicator_card(get_indicator_card('MNCH_ANC4'))
        head, second = text.splitlines()[1], text.splitlines()[2]
        assert head.startswith(' MNCH_ANC4 — Antenatal care 4+ visits')
        assert not head.rstrip().endswith('...')
        assert second.startswith(' ' * card_mod._GUTTER) and second.strip()
        assert second[card_mod._GUTTER] != ' '

    def test_related_codes_are_distinct_with_a_more_tally(self):
        # MNCH_ANC4 shipped CME_MRM0 twice; the sync step dedupes at source and
        # the card dedupes again, order-preservingly, so the tally is honest
        # whichever registry vintage is installed.
        card = get_indicator_card('MNCH_ANC4')
        codes = [item['code'] for item in card['related']]
        assert codes == list(dict.fromkeys(codes))

        card = get_indicator_card(RICH)
        codes = [item['code'] for item in card['related']]
        assert codes == list(dict.fromkeys(codes))
        line = [
            ln for ln in format_indicator_card(card).splitlines()
            if ln.strip().startswith('Related (')
        ][0]
        assert f'Related ({len(codes)})' in line
        assert codes[0] in line
        assert f'+{len(codes) - 4} more' in line

    def test_details_section_is_omitted_without_long_form(self):
        """No long-form record -> the card ends after the facts rule."""
        card = get_indicator_card(NO_RDM)
        assert not (card.get('long_form') or {})
        text = format_indicator_card(card)
        assert 'Indicator details' not in text
        for marker in ('Why it matters', 'Concepts', 'Computation method'):
            assert marker not in text
        # what remains is still the v2 order, just without the narrative tail
        seen = markers_in(text)
        assert seen[-1] == 'Fetch:'
        assert seen == [m for m in SECTION_MARKERS if m in seen]

    @pytest.mark.parametrize('width', [79, 110, 160])
    @pytest.mark.parametrize('full', [False, True])
    @pytest.mark.parametrize('code', [RICH, 'MNCH_ANC4', NO_RDM])
    def test_no_line_ever_exceeds_the_card_width(self, width, full, code):
        """Nothing overruns the rule — URLs included (roadmap pass ③b).

        The Links row used to print raw URLs, so a 102-character API query blew
        through a 78-column box at every width. Now the row is labelled and the
        URLs are listed only under ``full``, hard-wrapped on the gutter.
        """
        text = format_indicator_card(get_indicator_card(code), full=full, width=width)
        widest = max(len(line) for line in text.splitlines())
        assert widest <= width, f'{code} @{width} full={full}: {widest}'
        # the rules span the requested width exactly
        assert text.splitlines()[0] == '-' * width

    def test_first_paragraph_tier_by_default(self, capsys):
        info(RICH)
        out = capsys.readouterr().out
        assert 'paragraph 1 of' in out
        # The option is named once, in the section header — never per section
        assert out.count('full text: full=True') == 1
        assert 'full=True for all' not in out

    def test_annotation_only_when_more_than_one_paragraph(self):
        card = get_indicator_card(RICH)
        text = format_indicator_card(card)
        labels = {
            'Why it matters': 'rationale',
            'Concepts': 'concepts',
            'Computation method': 'computation_method',
            'Limitations': 'limitations',
        }
        multi = single = 0
        for label, field in labels.items():
            n = len(card_mod.paragraphs(card['long_form'][field]))
            line = [
                ln for ln in text.splitlines() if ln.strip().startswith(label)
            ][0]
            if n > 1:
                multi += 1
                assert f'(paragraph 1 of {n})' in line, label
            else:
                single += 1
                assert 'paragraph' not in line, label
        assert multi and single, 'RICH must exercise both branches'

    def test_full_prints_all_paragraphs(self, capsys):
        card = info(RICH, full=True)
        out = capsys.readouterr().out
        assert 'paragraph 1 of' not in out
        assert 'full text: full=True' not in out
        last_paragraph = card_mod.paragraphs(card['long_form']['computation_method'])[-1]
        assert last_paragraph.split()[0] in out

    def test_full_yields_strictly_more_lines(self):
        card = get_indicator_card(RICH)
        tiered = format_indicator_card(card).splitlines()
        every = format_indicator_card(card, full=True).splitlines()
        assert len(every) > len(tiered)
        assert markers_in('\n'.join(every)) == markers_in('\n'.join(tiered))

    def test_quiet_prints_nothing(self, capsys):
        card = info(RICH, quiet=True)
        assert capsys.readouterr().out == ''
        assert card['identity']['name'] == 'Under-five mortality rate'

    def test_unknown_code_renders_a_not_found_card(self, capsys):
        card = info(UNKNOWN)
        out = capsys.readouterr().out
        assert 'not found' in out
        assert card['found'] is False

    def test_no_rdm_code_omits_the_flag_line(self):
        text = format_indicator_card(get_indicator_card(NO_RDM))
        assert 'Flags' not in text
        assert 'Dataflow' in text


# ---------------------------------------------------------------------------
# Card geometry — the numbers the three languages must agree on
# ---------------------------------------------------------------------------

class TestCardGeometry:
    """One gutter, one annotation column, one width contract (pass ③b)."""

    def test_gutter_is_column_15_everywhere(self):
        """Every value and narrative body starts at 1-based column 15.

        Stata's ``{p2colset 2 15 15 2}`` puts values in column 15 (an indent of
        14). Python/R used to pad by 15 and sit one column to the right of the
        Stata card; the constant and the rendered lines must now agree.
        """
        assert card_mod._GUTTER == 14
        text = format_indicator_card(get_indicator_card(RICH), full=True, width=110)
        offsets = {
            len(line) - len(line.lstrip(' '))
            for line in text.splitlines()
            if line.strip() and set(line.strip()) != {'-'}
        }
        assert offsets <= {1, card_mod._GUTTER}, sorted(offsets)
        # the label column: " Definition" starts in column 2
        definition = [
            ln for ln in text.splitlines() if ln.startswith(' Definition')
        ][0]
        assert definition[: card_mod._GUTTER].rstrip() == ' Definition'
        assert definition[card_mod._GUTTER] != ' '

    def test_annotation_sits_at_the_fixed_column(self):
        """``(paragraph 1 of N)`` starts at 0-based column 31 in every section.

        A fixed column (not flush right) is what the locked layout-v2 sample
        and the shipped Stata help example show, so successive annotations line
        up under each other; Stata's ``_unicef_info_annotcol()`` is the same
        column, 1-based.
        """
        assert card_mod._ANNOT_COL == 31
        text = format_indicator_card(get_indicator_card(RICH), width=110)
        annotated = [ln for ln in text.splitlines() if '(paragraph 1 of' in ln]
        assert len(annotated) >= 2, 'RICH must exercise more than one annotation'
        assert {ln.index('(paragraph 1 of') for ln in annotated} == {card_mod._ANNOT_COL}

    @pytest.mark.parametrize('width', [60, 79, 110, 160, 255])
    def test_rule_width_tracks_the_requested_width(self, width):
        text = format_indicator_card(get_indicator_card(RICH), width=width)
        rules = [ln for ln in text.splitlines() if set(ln) == {'-'}]
        assert rules, 'the card always draws rules'
        assert {len(rule) for rule in rules} == {width}

    def test_width_is_clamped_to_a_sane_range(self):
        narrow = format_indicator_card(get_indicator_card(RICH), width=5)
        wide = format_indicator_card(get_indicator_card(RICH), width=10_000)
        assert len(narrow.splitlines()[0]) == card_mod._MIN_WIDTH
        assert len(wide.splitlines()[0]) == card_mod._MAX_WIDTH
        # a non-numeric width falls back rather than raising
        assert len(
            format_indicator_card(get_indicator_card(RICH), width='wide').splitlines()[0]
        ) == card_mod._CARD_WIDTH

    def test_default_width_follows_the_terminal(self, monkeypatch):
        """``width=None`` asks the terminal, exactly as Stata reads linesize."""
        import shutil as _shutil

        monkeypatch.setattr(
            card_mod, '_terminal_size', lambda fallback=(80, 24): os.terminal_size((123, 24))
        )
        assert card_mod.terminal_width() == 123
        text = format_indicator_card(get_indicator_card(RICH))
        assert len(text.splitlines()[0]) == 123

    def test_default_width_falls_back_without_a_terminal(self, monkeypatch):
        def boom(fallback=(80, 24)):
            raise OSError('no tty')

        # Patch the module's own probe, NOT shutil.get_terminal_size: pytest's
        # reporter calls that while the patch is live and dies with
        # INTERNALERROR (seen in CI: all tests passed, exit code 1).
        monkeypatch.setattr(card_mod, '_terminal_size', boom)
        assert card_mod.terminal_width() == card_mod._CARD_WIDTH

    def test_info_forwards_width(self, capsys):
        info(RICH, width=110)
        out = capsys.readouterr().out
        assert out.splitlines()[0] == '-' * 110


class TestLinksRow:
    """Labelled affordances, never a raw URL inline (pass ③b, finding 1)."""

    def test_links_row_is_labelled_and_carries_no_url(self):
        text = format_indicator_card(get_indicator_card(RICH), width=110)
        row = [ln for ln in text.splitlines() if ln.startswith(' Links')][0]
        assert 'methodology & limitations' in row
        assert 'RDM record' in row and 'API query' in row
        assert 'http' not in row
        # and no URL is printed anywhere on the default card
        assert 'http' not in text

    def test_full_lists_the_urls_on_the_gutter(self):
        card = get_indicator_card(RICH)
        text = format_indicator_card(card, full=True, width=160)
        urls = [ln for ln in text.splitlines() if 'http' in ln]
        assert len(urls) == 2
        for line in urls:
            assert line.startswith(' ' * card_mod._GUTTER)
            assert line[card_mod._GUTTER] != ' '
        assert card['links']['rdm_record'] in '\n'.join(urls)

    def test_narrow_width_hard_wraps_a_url_instead_of_overrunning(self):
        text = format_indicator_card(get_indicator_card(RICH), full=True, width=79)
        assert max(len(ln) for ln in text.splitlines()) <= 79
        assert 'http' in text


class TestDimsParity:
    """``dims[]`` must be identical in Python, R and Stata (pass ③b).

    All three suites assert against the SAME fixture — see
    ``python/scripts/build_dims_parity_fixture.py``.
    """

    @staticmethod
    def _fixture():
        path = (
            Path(__file__).resolve().parents[2]
            / 'stata' / 'qa' / 'fixtures' / 'card_dims_parity.yaml'
        )
        if not path.exists():
            pytest.fail(
                'dims parity fixture missing: stata/qa/fixtures/card_dims_parity.yaml '
                'is a tracked release gate. A skip here would let cross-language dims '
                'drift ship unnoticed.'
            )
        with open(path, 'r', encoding='utf-8') as handle:
            return yaml.safe_load(handle)

    def test_fixture_covers_many_indicators_and_dataflows(self):
        fixture = self._fixture()
        codes = [c for c in fixture if c != '_metadata']
        assert len(codes) >= 25
        from unicefdata.indicator_registry import (
            KNOWN_CORRECT_DATAFLOWS,
            primary_dataflow,
        )

        flows = {KNOWN_CORRECT_DATAFLOWS.get(c) or primary_dataflow(c) for c in codes}
        assert len(flows - {None}) >= 8

    def test_every_indicator_matches_the_fixture(self):
        fixture = self._fixture()
        mismatches = []
        for code, want in fixture.items():
            if code == '_metadata':
                continue
            card = get_indicator_card(code)
            got_dims = SEP_DIMS.join(
                f"{d['dimension']} ({' '.join(d['codes'])})" if d.get('codes')
                else d['dimension']
                for d in (card.get('dims') or [])
            )
            got_names = SEP_NAMES.join(
                f"{d['dimension']} ({SEP_LABEL.join(d['names'])})"
                for d in (card.get('dims') or [])
                if d.get('names')
            )
            if got_dims != (want.get('dims') or ''):
                mismatches.append(f"{code} dims:\n  want {want.get('dims')!r}\n  got  {got_dims!r}")
            if got_names != (want.get('names') or ''):
                mismatches.append(f"{code} names:\n  want {want.get('names')!r}\n  got  {got_names!r}")
            if len(card.get('dims') or []) != want.get('n_dims'):
                mismatches.append(f"{code} n_dims: {want.get('n_dims')} vs {len(card.get('dims') or [])}")
        assert not mismatches, '\n'.join(mismatches)

    def test_dimensions_are_sorted_and_routing_free(self):
        for code in ('MNCH_ANC4', RICH, 'ED_ANAR_L02'):
            dims = [d['dimension'] for d in (get_indicator_card(code).get('dims') or [])]
            assert dims == sorted(dims), code
            assert not ({'REF_AREA', 'INDICATOR', 'TIME_PERIOD'} & set(dims)), code

    def test_a_dimension_over_the_cap_omits_its_codes(self):
        """MNCH.DATA_SOURCE is a data universe (2,878 values), not a codelist."""
        dims = {d['dimension']: d for d in get_indicator_card('MNCH_ANC4')['dims']}
        assert 'DATA_SOURCE' in dims
        assert 'codes' not in dims['DATA_SOURCE']
        assert 'names' not in dims['DATA_SOURCE']

    def test_the_three_trees_ship_the_same_dimension_store(self):
        """The dims source must be one FILE, not three near-copies.

        ``dims[]`` parity rests on Python, R and Stata reading identical bytes
        of ``_unicefdata_dataflow_metadata.yaml``. The weekly metadata-refresh
        workflow currently regenerates only the Stata copy, so this guard fails
        loudly the first time the mirrors drift.
        """
        import hashlib

        from unicefdata.dimensions import DIMENSION_STORE_FILENAME

        repo = Path(__file__).resolve().parents[2]
        copies = [
            repo / 'stata' / 'src' / '_' / DIMENSION_STORE_FILENAME,
            repo / 'python' / 'unicefdata' / 'metadata' / 'current' / DIMENSION_STORE_FILENAME,
            repo / 'r' / 'inst' / 'metadata' / 'current' / DIMENSION_STORE_FILENAME,
        ]
        if not all(path.exists() for path in copies):
            missing = [str(p) for p in copies if not p.exists()]
            pytest.fail(
                'dimension-store mirrors missing, so the three-tree hash gate cannot run: '
                + ', '.join(missing)
            )
        digests = {
            path.parts[-4]: hashlib.sha256(path.read_bytes()).hexdigest()
            for path in copies
        }
        assert len(set(digests.values())) == 1, digests

    def test_the_override_dataflow_supplies_the_dimensions(self):
        """A KNOWN_CORRECT_DATAFLOWS code reports the dataflow really queried."""
        from unicefdata.dimensions import _dataflow_for_dimensions

        assert _dataflow_for_dimensions('ED_MAT_L1') == 'EDUCATION_UIS_SDG'
        dims = [d['dimension'] for d in (get_indicator_card('ED_MAT_L1').get('dims') or [])]
        assert dims  # the override dataflow does carry dimensions


# ---------------------------------------------------------------------------
# Search over the card store
# ---------------------------------------------------------------------------

class TestSearch:

    def test_free_text_hits_a_long_form_field(self):
        out = search_indicators('life table', quiet=True, limit=0)
        assert RICH in list(out['code'])
        row = out[out['code'] == RICH].iloc[0]
        assert row['match'].startswith('concepts:')
        assert 'life table' in row['match'].lower()

    def test_columns_are_the_card_contract(self):
        out = search_indicators('mortality', quiet=True, limit=0)
        assert list(out.columns) == [
            'code', 'name', 'sector', 'indicator_type', 'sdg_target', 'match'
        ]

    def test_fields_restricts_the_free_text_search(self):
        # 'life table' lives in concepts only — restricting to name finds nothing
        assert len(search_indicators('life table', fields=['name'], quiet=True, limit=0)) == 0
        assert len(search_indicators('life table', fields=['concepts'], quiet=True, limit=0)) >= 1

    def test_type_filter(self):
        out = search_indicators(type='Impact', quiet=True, limit=0)
        assert len(out) > 0
        assert set(out['indicator_type']) == {'Impact'}
        assert RICH in list(out['code'])
        # Case-insensitive
        assert len(search_indicators(type='impact', quiet=True, limit=0)) == len(out)

    def test_sdg_filter_is_a_prefix_match(self):
        out = search_indicators(sdg='3.2', quiet=True, limit=0)
        codes = list(out['code'])
        assert RICH in codes
        assert all(t.startswith('3.2') for t in out['sdg_target'])
        goal3 = search_indicators(sdg='3', quiet=True, limit=0)
        assert len(goal3) >= len(out)

    def test_sdg_prefix_stops_at_a_target_boundary(self):
        # sdg('3.2') is exactly the two under-five / neonatal mortality targets
        assert sorted(search_indicators(sdg='3.2', quiet=True, limit=0)['code']) == [
            'CME_MRM0', 'CME_MRY0T4'
        ]
        # sdg('1') is Goal 1 — it must not leak Goal 16 (roadmap pass ③b, finding 2)
        goal1 = search_indicators(sdg='1', quiet=True, limit=0)
        assert len(goal1) > 0
        for target in goal1['sdg_target']:
            assert target == '1' or target.startswith('1.'), target
        assert not any(t.startswith('16') for t in goal1['sdg_target'])
        # and Goal 16 is still reachable on its own
        goal16 = search_indicators(sdg='16', quiet=True, limit=0)
        assert len(goal16) > 0
        assert all(t.startswith('16.') for t in goal16['sdg_target'])
        assert not set(goal1['code']) & set(goal16['code'])

    @pytest.mark.parametrize('prefix', ['.', '..', '...', '  ', ' . '])
    def test_an_sdg_that_normalises_to_nothing_matches_nothing(self, prefix):
        # sdg('.') used to normalise to an empty needle, fall through the filter
        # and return the WHOLE store — the same class of bug as an unknown
        # flags() name silently dropping its filter (roadmap pass ③b, finding 1)
        assert len(search_indicators(sdg=prefix, quiet=True, limit=0)) == 0
        assert card_mod.sdg_prefix_matches('3.2.1', prefix) is False

    def test_an_absent_sdg_is_still_no_filter(self):
        everything = len(search_indicators(quiet=True, limit=0))
        assert everything > 0
        assert len(search_indicators(sdg='', quiet=True, limit=0)) == everything
        assert len(search_indicators(sdg=None, quiet=True, limit=0)) == everything
        assert card_mod.sdg_prefix_matches('3.2.1', '') is True

    def test_a_dropped_sdg_cannot_poison_and_composition(self):
        assert len(search_indicators(type='Impact', quiet=True, limit=0)) > 0
        assert len(search_indicators(sdg='.', type='Impact', quiet=True, limit=0)) == 0
        assert len(search_indicators(sdg='.', flags=['sdg'], quiet=True, limit=0)) == 0

    def test_trailing_dots_on_a_real_prefix_are_still_stripped(self):
        assert sorted(search_indicators(sdg='3.2.', quiet=True, limit=0)['code']) == [
            'CME_MRM0', 'CME_MRY0T4'
        ]

    def test_flags_or_within(self):
        sowc = search_indicators(flags=['sowc'], quiet=True, limit=0)
        emergency = search_indicators(flags=['emergency'], quiet=True, limit=0)
        both = search_indicators(flags=['sowc', 'emergency'], quiet=True, limit=0)
        assert len(sowc) > 0 and len(emergency) > 0
        assert len(both) >= max(len(sowc), len(emergency))
        assert set(sowc['code']) <= set(both['code'])
        # 'is_' prefix accepted, bare string accepted
        assert len(search_indicators(flags='is_sowc', quiet=True, limit=0)) == len(sowc)

    def test_unknown_flag_matches_nothing_and_is_reported(self):
        # A non-empty flags= that names no known flag must NOT drop the filter
        # (the Stata regression behind roadmap pass ③b, finding 1).
        out = search_indicators(flags='sowk', quiet=True, limit=0)
        assert len(out) == 0
        assert out.attrs['flags_unknown'] == ['sowk']

        # ... and it must not poison AND-composition either
        impact = search_indicators(type='Impact', quiet=True, limit=0)
        assert len(impact) > 0
        assert len(search_indicators(type='Impact', flags='sowk', quiet=True, limit=0)) == 0

        # a half-known list keeps the known half
        sowc = search_indicators(flags=['sowc'], quiet=True, limit=0)
        mixed = search_indicators(flags=['sowc', 'sowk'], quiet=True, limit=0)
        assert len(mixed) == len(sowc)
        assert mixed.attrs['flags_unknown'] == ['sowk']

    def test_unknown_flag_is_printed(self, capsys):
        search_indicators(flags='sowk')
        printed = capsys.readouterr().out
        assert 'unknown flag' in printed
        assert 'sowk' in printed

    def test_sector_and_tag_filters(self):
        sector = search_indicators(sector='child mortality', quiet=True, limit=0)
        assert RICH in list(sector['code'])
        assert all('child mortality' in s.lower() for s in sector['sector'])
        tagged = search_indicators(tag='mortality', quiet=True, limit=0)
        assert len(tagged) > 0

    def test_filters_and_compose(self):
        impact = search_indicators(type='Impact', quiet=True, limit=0)
        combined = search_indicators(
            type='Impact', sector='child mortality', quiet=True, limit=0
        )
        assert 0 < len(combined) < len(impact)
        assert set(combined['code']) <= set(impact['code'])

    def test_backward_compatible_printing(self, capsys):
        out = search_indicators('mortality')
        printed = capsys.readouterr().out
        assert 'CME_MRY0T4' in printed
        assert 'mortality' in printed.lower()
        assert len(out) > 0

    def test_category_filter_still_works(self, capsys):
        search_indicators(category='CME')
        printed = capsys.readouterr().out
        assert 'CME_MRY0T4' in printed
        assert 'IM_MCV1' not in printed

    def test_no_match_returns_empty_frame(self):
        out = search_indicators('zzz-no-such-text-zzz', quiet=True, limit=0)
        assert len(out) == 0
        assert list(out.columns) == [
            'code', 'name', 'sector', 'indicator_type', 'sdg_target', 'match'
        ]

    def test_the_searched_universe_is_the_card_store(self):
        """Search reaches exactly the card store — no cardless codes.

        The wider SDMX codelist cache carries 54 codes the registry does not
        (the ``HAZARD`` / ``CLIMATE_*`` family, ``ED_LG_*``, ``PT_F_45-49_*``).
        They used to show up in Python results while R and Stata could not
        return them, and their own card reported ``found=False``
        (roadmap pass ③b, finding 3). Since #261 the store holds every code
        of the metadata, so the hazard family is in it.
        """
        store = card_mod.search_index()
        everything = search_indicators(quiet=True, limit=0)
        assert len(everything) == len(store)
        assert set(everything['code']) == set(store)

        # every hit resolves to a card
        for code in list(everything['code'])[:25]:
            assert get_indicator_card(code)['found'] is True

        # The hazard family joined the store in #261, when the map was rebuilt
        # from the 821-code metadata: search now finds the HAZARD_* codes, the
        # same rows in every language, and each resolves as a card (tier 2,
        # identity only). "climate" matches two drought definitions
        # ("TerraClimate").
        heat = search_indicators('heatwave', quiet=True, limit=0)
        assert len(heat) == 6
        assert all(code.startswith('HAZARD_') for code in heat['code'])
        for code in heat['code']:
            assert get_indicator_card(code)['found'] is True
        assert len(search_indicators('climate', quiet=True, limit=0)) == 2
        assert 'HAZARD' in store
        assert get_indicator_card('HAZARD')['found'] is True

        # A code outside the metadata is in neither the store nor search, and
        # has no card: `found` and "in the search universe" still agree.
        assert 'CLIMATE_HAZARD_HEATWAVE_DURATION' not in store
        assert get_indicator_card('CLIMATE_HAZARD_HEATWAVE_DURATION')['found'] is False


# ---------------------------------------------------------------------------
# YAML export
# ---------------------------------------------------------------------------

class TestCardExport:

    def test_round_trips_through_safe_load(self, tmp_path, rich_card):
        path = tmp_path / 'card.yaml'
        card_to_yaml(rich_card, path, generated_at='2026-08-17T00:00:00Z')
        loaded = yaml.safe_load(path.read_text(encoding='utf-8'))

        header = loaded['_metadata']
        assert header['generated_by'].startswith('unicefData python ')
        assert header['content_type'] == 'indicator_card'
        assert header['code'] == RICH
        assert header['metadata_vintage'] == rich_card['provenance']['metadata_vintage']
        assert header['rdm_record'] == rich_card['links']['rdm_record']
        assert header['api_query'] == rich_card['links']['api_query']
        assert header['generated_at'] == '2026-08-17T00:00:00Z'

        assert loaded['code'] == RICH
        assert loaded['found'] is True
        for section in card_mod.CARD_SECTIONS:
            if section in rich_card:
                assert loaded[section] == rich_card[section]

    def test_paragraphs_survive_the_round_trip(self, tmp_path, rich_card):
        path = tmp_path / 'card.yaml'
        card_to_yaml(rich_card, path)
        text = path.read_text(encoding='utf-8')
        assert 'limitations: |' in text          # real paragraphs, literal block
        loaded = yaml.safe_load(text)
        assert loaded['long_form']['limitations'] == rich_card['long_form']['limitations']
        assert '\n\n' in loaded['long_form']['limitations']

    def test_generated_at_is_omitted_when_not_supplied(self, tmp_path, rich_card):
        path = tmp_path / 'card.yaml'
        card_to_yaml(rich_card, path)
        loaded = yaml.safe_load(path.read_text(encoding='utf-8'))
        assert 'generated_at' not in loaded['_metadata']

    def test_export_is_byte_reproducible(self, tmp_path, rich_card):
        first = tmp_path / 'a.yaml'
        second = tmp_path / 'b.yaml'
        card_to_yaml(rich_card, first)
        card_to_yaml(get_indicator_card(RICH), second)
        assert first.read_bytes() == second.read_bytes()

    def test_describe_indicator_save_writes_the_full_card(self, tmp_path):
        path = tmp_path / 'from_describe.yaml'
        flat = describe_indicator(RICH, save=path, generated_at='2026-08-17T00:00:00Z')
        assert flat['code'] == RICH          # flat view still returned
        loaded = yaml.safe_load(path.read_text(encoding='utf-8'))
        assert loaded['identity']['name'] == 'Under-five mortality rate'
        assert loaded['classification']['sdg_target'] == '3.2.1'
        assert loaded['provenance']['source'] == 'UNICEF RDM + SDMX'

    def test_unknown_code_export_raises_and_writes_nothing(self, tmp_path):
        # One contract in the three languages: exporting a code the registry
        # does not carry is an ERROR (R stop()s, Stata exits 111). A
        # "found: false" document is not a card.
        path = tmp_path / 'unknown.yaml'
        with pytest.raises(KeyError):
            card_to_yaml(get_indicator_card(UNKNOWN), path)
        assert not path.exists()

    def test_unknown_code_save_from_describe_raises(self, tmp_path):
        path = tmp_path / 'unknown_describe.yaml'
        with pytest.raises(KeyError):
            describe_indicator(UNKNOWN, save=path)
        assert not path.exists()
        # ... while describe WITHOUT save still degrades gracefully
        assert describe_indicator(UNKNOWN)['message']


# ---------------------------------------------------------------------------
# JSON export — pass-3 contract: YAML *and* JSON, format from the extension
# ---------------------------------------------------------------------------

class TestCardExportJSON:

    @pytest.mark.parametrize('name,expected', [
        ('card.yaml', 'yaml'),
        ('card.yml', 'yaml'),
        ('card.json', 'json'),
        ('CARD.JSON', 'json'),          # case-insensitive
        ('card', 'yaml'),               # no extension → the default
        ('/tmp/my.dir/card', 'yaml'),   # a dot in a directory name is not an extension
    ])
    def test_format_follows_the_extension(self, name, expected):
        assert export_format_for(name) == expected

    @pytest.mark.parametrize('name,override,expected', [
        ('card.yaml', 'json', 'json'),
        ('card.json', 'yaml', 'yaml'),
        ('card.txt', 'JSON', 'json'),
        ('card.txt', '.yml', 'yaml'),
    ])
    def test_explicit_format_overrides_the_extension(self, name, override, expected):
        assert export_format_for(name, override) == expected

    def test_an_unknown_format_raises_instead_of_falling_back(self):
        # a silent fallback is exactly how saving("card.json") came to write YAML
        with pytest.raises(ValueError, match='unknown export format'):
            export_format_for('card.txt', 'xml')

    def test_a_json_path_writes_real_json(self, tmp_path, rich_card):
        jpath = tmp_path / 'card.json'
        ypath = tmp_path / 'card.yaml'
        card_export(rich_card, jpath)
        card_export(rich_card, ypath)

        # the regression itself: the two files used to be byte-identical
        assert jpath.read_bytes() != ypath.read_bytes()

        loaded = json.loads(jpath.read_text(encoding='utf-8'))
        assert loaded['_metadata']['content_type'] == 'indicator_card'
        assert loaded['code'] == RICH
        assert loaded['found'] is True
        assert loaded['classification']['is_sdg'] is True   # bare JSON true
        assert loaded['provenance']['rdm_id'] == 138
        assert isinstance(loaded['identity']['dataflows'], list)

    def test_json_and_yaml_carry_identical_values(self, tmp_path, rich_card):
        jpath = tmp_path / 'card.json'
        ypath = tmp_path / 'card.yaml'
        card_export(rich_card, jpath)
        card_export(rich_card, ypath)

        loaded_json = json.loads(jpath.read_text(encoding='utf-8'))
        loaded_yaml = yaml.safe_load(ypath.read_text(encoding='utf-8'))

        # same document, two encodings — interchangeable inputs downstream
        assert loaded_json == loaded_yaml
        assert list(loaded_json) == list(loaded_yaml)      # same key order

        assert loaded_json['reference']['definition'] == rich_card['reference']['definition']
        assert loaded_json['taxonomy']['sector'] == rich_card['taxonomy']['sector']
        assert loaded_json['classification']['sdg_target'] == '3.2.1'
        for field in ('rationale', 'concepts', 'computation_method', 'limitations'):
            assert loaded_json['long_form'][field] == rich_card['long_form'][field]
        # paragraphs survive as real "\n\n" inside the JSON string
        assert '\n\n' in loaded_json['long_form']['limitations']

    def test_non_ascii_is_written_through_not_escaped(self, tmp_path, rich_card):
        path = tmp_path / 'card.json'
        card_to_json(rich_card, path)
        raw = path.read_text(encoding='utf-8')
        # ensure_ascii=False: no \uXXXX escapes for text we can read as-is
        assert '\\u' not in raw
        assert json.loads(raw)['code'] == RICH

    def test_json_export_is_reproducible(self, tmp_path, rich_card):
        first = tmp_path / 'a.json'
        second = tmp_path / 'b.json'
        card_to_json(rich_card, first)
        card_to_json(get_indicator_card(RICH), second)
        assert first.read_bytes() == second.read_bytes()

    def test_describe_indicator_save_picks_the_format(self, tmp_path):
        jpath = tmp_path / 'from_describe.json'
        flat = describe_indicator(RICH, save=jpath)
        assert flat['code'] == RICH               # flat view still returned

        loaded = json.loads(jpath.read_text(encoding='utf-8'))
        assert loaded['identity']['name'] == 'Under-five mortality rate'
        assert loaded['classification']['sdg_target'] == '3.2.1'
        assert loaded['provenance']['source'] == 'UNICEF RDM + SDMX'

        # format= overrides an extension that implies nothing
        opath = tmp_path / 'from_describe.txt'
        describe_indicator(RICH, save=opath, format='json')
        assert opath.read_bytes() == jpath.read_bytes()

    def test_unknown_code_json_export_raises_and_writes_nothing(self, tmp_path):
        path = tmp_path / 'unknown.json'
        with pytest.raises(KeyError):
            card_export(get_indicator_card(UNKNOWN), path)
        assert not path.exists()

    def test_no_rdm_code_exports_valid_json(self, tmp_path):
        path = tmp_path / 'no_rdm.json'
        card_export(get_indicator_card(NO_RDM), path)
        loaded = json.loads(path.read_text(encoding='utf-8'))
        assert loaded['found'] is True
        assert loaded['code'] == NO_RDM


# ---------------------------------------------------------------------------
# The Fetch hint suggests the FULL pull
# ---------------------------------------------------------------------------

class TestFetchHint:

    def test_the_fetch_hint_carries_no_countries_filter(self, rich_card):
        lines = format_indicator_card(rich_card).splitlines()
        # Assert on the Fetch LINE, not the whole card: the word "countries"
        # legitimately occurs in the Limitations prose ("Countries often use a
        # single source as their official estimates ...").
        fetch = [ln for ln in lines if 'Fetch:' in ln]
        assert len(fetch) == 1

        # copying the hint must fetch the database, not a 2-country subset
        assert 'countries' not in fetch[0]
        assert f'Fetch: unicefData(indicator="{RICH}")' in fetch[0]

    def test_the_hint_names_the_card_code_even_without_rdm(self):
        card = get_indicator_card(NO_RDM)
        fetch = [ln for ln in format_indicator_card(card).splitlines() if 'Fetch:' in ln]
        assert len(fetch) == 1
        assert 'countries' not in fetch[0]
        assert NO_RDM in fetch[0]


# ---------------------------------------------------------------------------
# Case-insensitive lookup, canonical spelling — the CROSS-LANGUAGE code set
# ---------------------------------------------------------------------------

class TestCodeCaseParity:
    """Every code comes back exactly as the store spells it.

    The registry is not all upper-case (``TRGT_2030_PV_CHLD_AllPOP_NATPOVL``),
    so "try it, then try it upper-cased" was not a case-insensitive lookup, and
    Stata's upper-cased search codes diverged from Python's and R's result sets.
    Asserted over the WHOLE store, not a sample.
    """

    MIXED = 'TRGT_2030_PV_CHLD_AllPOP_NATPOVL'

    def test_every_stored_code_resolves_from_any_casing(self):
        registry = card_mod._registry()
        assert len(registry) > 700
        mismatches = [
            code for code in registry
            if card_mod._resolve_code(code.lower()) != code
            or card_mod._resolve_code(code.upper()) != code
            or card_mod._resolve_code(code) != code
        ]
        assert mismatches == []

    def test_the_mixed_case_key_is_the_witness(self):
        assert self.MIXED in card_mod._registry()      # guard the fixture
        for probe in (self.MIXED, self.MIXED.lower(), self.MIXED.upper()):
            card = get_indicator_card(probe)
            assert card['found'] is True
            assert card['code'] == self.MIXED

    def test_search_returns_the_stored_spelling_for_every_row(self):
        codes = list(search_indicators(quiet=True, limit=0)['code'])
        stored = set(card_mod._registry())
        assert set(codes) == stored
        assert self.MIXED in codes


# ---------------------------------------------------------------------------
# A SUPPLIED filter that normalises to nothing matches ZERO rows
# ---------------------------------------------------------------------------

class TestEmptyFilterRule:
    """The locked rule, uniform over every filter and every language.

    ``sector="   "`` used to return the whole store (the needle became "" and
    ``"" in anything`` is True) — a filter that silently dropped itself, the
    same class of bug as an unknown ``flags`` name. Absent (``None``/``""``)
    still means "no filter".
    """

    @pytest.mark.parametrize('kwargs', [
        {'sector': '   '},
        {'custodian': '  '},
        {'tag': ' '},
        {'type': '  '},
        {'sdg': '  '},
        {'sdg': '.'},
        {'flags': '  '},
        {'dataflow': '  '},
    ])
    def test_whitespace_only_filter_matches_nothing(self, kwargs):
        assert len(search_indicators(quiet=True, limit=0, **kwargs)) == 0

    @pytest.mark.parametrize('kwargs', [
        {'sector': ''},
        {'custodian': ''},
        {'tag': ''},
        {'type': ''},
        {'sdg': ''},
        {'flags': ''},
        {'flags': []},
        {'flags': ['']},
        {'dataflow': ''},
    ])
    def test_absent_filter_is_no_filter(self, kwargs):
        everything = len(search_indicators(quiet=True, limit=0))
        assert len(search_indicators(quiet=True, limit=0, **kwargs)) == everything

    def test_an_empty_first_element_never_drops_a_vector_filter(self):
        # R's has() read element 1 only, so flags = c("", "sowc") returned all
        # 738 rows instead of 101. Python must agree with the fixed R rule.
        sowc = len(search_indicators(flags=['sowc'], quiet=True, limit=0))
        assert sowc > 0
        assert len(search_indicators(flags=['', 'sowc'], quiet=True, limit=0)) == sowc

    def test_and_composition_is_not_poisoned(self):
        assert len(search_indicators(sector='   ', flags=['sdg'], quiet=True, limit=0)) == 0

    def test_a_real_value_still_filters(self):
        everything = len(search_indicators(quiet=True, limit=0))
        out = search_indicators(sector='child mortality', quiet=True, limit=0)
        assert 0 < len(out) < everything


# ---------------------------------------------------------------------------
# limit() keeps the first codes: the case shared with Stata and R (#345)
# ---------------------------------------------------------------------------

UNAIDS_FIRST_FIVE = [
    'HVA_EPI_DTH_ANN', 'HVA_EPI_DTH_ANN_0-19', 'HVA_EPI_DTH_ANN_15-24',
    'HVA_EPI_DTH_RT', 'HVA_EPI_INF_ANN',
]


def test_custodian_unaids_limit_five_is_the_case_shared_with_stata_and_r():
    """Stata kept the first five hits in file order (#345), skipping
    HVA_EPI_DTH_ANN and HVA_EPI_INF_ANN. The same five codes are asserted in
    stata/qa/test_rdm_card.do (TEST 44) and r/tests/testthat/test-indicator-card.R.
    """
    everything = search_indicators(custodian='UNAIDS', quiet=True, limit=0)
    assert len(everything) > 5
    out = search_indicators(custodian='UNAIDS', quiet=True, limit=5)
    assert list(out['code']) == UNAIDS_FIRST_FIVE
    assert list(out['code']) == sorted(everything['code'])[:5]
