"""
Tests for the RDM enrichment surface (Phase 2, Python).

Covers the new ``add_metadata`` options resolved from the RDM-enriched
indicator registry (``_unicefdata_indicators.yaml``) and the
``describe_indicator()`` helper — all against a small in-memory DataFrame
with a monkeypatched registry (no file or network access).

See docs/RDM_INTEGRATION_PLAN.md (Phase 2) and docs/RDM_API_REFERENCE.md.
"""

import importlib

import pandas as pd
import pytest

# NOTE: `import unicefdata.unicefdata as X` would bind the *function*
# `unicefdata` re-exported by the package __init__ (attribute shadowing);
# importlib resolves the actual submodule — same pattern the package uses
# internally (see indicator_registry.py).
core = importlib.import_module('unicefdata.unicefdata')

RDM_METADATA_GROUP = core.RDM_METADATA_GROUP
_add_indicator_metadata = core._add_indicator_metadata
describe_indicator = core.describe_indicator
unicefData = core.unicefData


# ---------------------------------------------------------------------------
# Fixtures: fake registry + details, small in-memory DataFrame
# ---------------------------------------------------------------------------

FAKE_REGISTRY = {
    # RDM-matched indicator with full enrichment
    'CME_MRY0T4': {
        'code': 'CME_MRY0T4',
        'name': 'Under-five mortality rate',
        'rdm_id': 138,
        'rdm_published': True,
        'definition': 'Probability of dying between birth and exactly 5 years...',
        'sector': 'Child mortality',
        'domain': 'Child mortality',
        'custodian': 'UN IGME',
        'data_sources': 'Censuses; Surveys; Vital registration',
        'sdg_target': '3.2.1',
        'is_sdg': True,
        'sp_indicator': '3.4',
        'is_countdown2030': True,
        'is_unicef_custodian': False,
    },
    # Registry indicator WITHOUT an RDM record (e.g. borrowed WHO series)
    'COD_DENGUE': {
        'code': 'COD_DENGUE',
        'name': 'Deaths from dengue',
    },
    # Matched but sparse: some enrichment keys omitted (empty in RDM)
    'CME_ARR_10T19': {
        'code': 'CME_ARR_10T19',
        'name': 'Annual Rate of Reduction in Mortality Rate Age 10-19',
        'rdm_id': 757,
        'sector': 'Child mortality',
        'is_sdg': False,
    },
}

FAKE_DETAILS = {
    'CME_MRY0T4': {
        'definition': 'Probability of dying between birth and exactly 5 years '
                      'of age, expressed per 1,000 live births (full text).',
        'rationale': 'Key output indicator for child health and well-being.',
        'computation_method': 'UN IGME B-splines bias-reduction model.',
        'concepts': 'A live birth is the complete expulsion of a product of '
                    'conception showing signs of life.',
        # Paragraph boundary preserved as the two-char '\n\n' separator
        # (details-YAML contract; internal/RDM_INTEGRATION_ROADMAP.md pass 2)
        'limitations': 'Estimates are derived from national data.\n\n'
                       'Many countries lack a single high-quality source.',
    },
}


@pytest.fixture
def fake_registry(monkeypatch):
    """Monkeypatch the module-level enrichment caches (no file access)."""
    monkeypatch.setattr(core, '_RDM_REGISTRY', dict(FAKE_REGISTRY))
    monkeypatch.setattr(core, '_INDICATOR_DETAILS', dict(FAKE_DETAILS))


@pytest.fixture
def df():
    """Small in-memory query result covering matched + unmatched indicators."""
    return pd.DataFrame({
        'iso3': ['BRA', 'BRA', 'ALB'],
        'indicator': ['CME_MRY0T4', 'COD_DENGUE', 'CME_MRY0T4'],
        'period': [2020, 2020, 2021],
        'value': [14.2, 0.1, 9.2],
    })


# ---------------------------------------------------------------------------
# add_metadata: individual RDM options
# ---------------------------------------------------------------------------

class TestAddMetadataRdmOptions:

    def test_definition_column(self, fake_registry, df):
        out = _add_indicator_metadata(df, ['definition'])
        assert 'definition' in out.columns
        assert (
            out.loc[out['indicator'] == 'CME_MRY0T4', 'definition']
            == FAKE_REGISTRY['CME_MRY0T4']['definition']
        ).all()

    def test_sector_domain_custodian_data_sources(self, fake_registry, df):
        out = _add_indicator_metadata(
            df, ['sector', 'domain', 'custodian', 'data_sources']
        )
        row = out[out['indicator'] == 'CME_MRY0T4'].iloc[0]
        assert row['sector'] == 'Child mortality'
        assert row['domain'] == 'Child mortality'
        assert row['custodian'] == 'UN IGME'
        assert row['data_sources'] == 'Censuses; Surveys; Vital registration'

    def test_sdg_adds_boolean_is_sdg_column(self, fake_registry, df):
        out = _add_indicator_metadata(df, ['sdg'])
        assert 'is_sdg' in out.columns
        assert 'sdg' not in out.columns
        matched = out.loc[out['indicator'] == 'CME_MRY0T4', 'is_sdg']
        assert (matched == True).all()  # noqa: E712 — object column holds bools

    def test_missing_enrichment_gives_nan_never_error(self, fake_registry, df):
        out = _add_indicator_metadata(df, ['definition', 'sdg'])
        unmatched = out[out['indicator'] == 'COD_DENGUE']
        assert unmatched['definition'].isna().all()
        assert unmatched['is_sdg'].isna().all()

    def test_sparse_record_missing_key_gives_nan(self, fake_registry):
        df = pd.DataFrame({
            'iso3': ['BRA'],
            'indicator': ['CME_ARR_10T19'],
            'period': [2020],
            'value': [1.0],
        })
        out = _add_indicator_metadata(df, ['sector', 'custodian'])
        assert out['sector'].iloc[0] == 'Child mortality'
        assert out['custodian'].isna().all()  # key omitted in registry record

    def test_unknown_indicator_code_gives_nan(self, fake_registry):
        df = pd.DataFrame({
            'iso3': ['BRA'],
            'indicator': ['NOT_IN_REGISTRY'],
            'period': [2020],
            'value': [1.0],
        })
        out = _add_indicator_metadata(df, ['definition'])
        assert out['definition'].isna().all()

    def test_empty_registry_no_error(self, monkeypatch, df):
        monkeypatch.setattr(core, '_RDM_REGISTRY', {})
        out = _add_indicator_metadata(df, ['definition', 'sector'])
        assert out['definition'].isna().all()
        assert out['sector'].isna().all()

    def test_unrelated_options_add_no_rdm_columns(self, fake_registry, df):
        out = _add_indicator_metadata(df, ['region'])
        for col in ('definition', 'sector', 'domain', 'custodian',
                    'data_sources', 'is_sdg'):
            assert col not in out.columns


# ---------------------------------------------------------------------------
# add_metadata: "rdm" convenience group
# ---------------------------------------------------------------------------

class TestAddMetadataRdmGroup:

    def test_group_composition(self):
        assert RDM_METADATA_GROUP == [
            'definition', 'sector', 'domain', 'custodian', 'data_sources'
        ]

    def test_rdm_in_list_expands_to_group(self, fake_registry, df):
        out = _add_indicator_metadata(df, ['rdm'])
        for col in RDM_METADATA_GROUP:
            assert col in out.columns
        assert 'is_sdg' not in out.columns  # "sdg" is not part of the group

    def test_rdm_bare_string_expands_to_group(self, fake_registry, df):
        out = _add_indicator_metadata(df, 'rdm')
        for col in RDM_METADATA_GROUP:
            assert col in out.columns

    def test_rdm_combines_with_other_options(self, fake_registry, df):
        out = _add_indicator_metadata(df, ['rdm', 'sdg'])
        for col in RDM_METADATA_GROUP + ['is_sdg']:
            assert col in out.columns

    def test_rdm_group_values_and_nan_split(self, fake_registry, df):
        out = _add_indicator_metadata(df, ['rdm'])
        matched = out[out['indicator'] == 'CME_MRY0T4']
        unmatched = out[out['indicator'] == 'COD_DENGUE']
        assert (matched['custodian'] == 'UN IGME').all()
        assert unmatched[RDM_METADATA_GROUP].isna().all().all()

    def test_no_indicator_column_is_noop(self, fake_registry):
        df = pd.DataFrame({'iso3': ['BRA'], 'value': [1.0]})
        out = _add_indicator_metadata(df, ['rdm'])
        assert list(out.columns) == ['iso3', 'value']


# ---------------------------------------------------------------------------
# df.attrs['rdm_metadata'] — attached by default; rdm_metadata=False opts out
# ---------------------------------------------------------------------------

class _FakeSync:
    """Stand-in for MetadataSync: pretend the metadata cache is current."""

    def ensure_synced(self, verbose=False):
        return False


@pytest.fixture
def fetch_stub(monkeypatch):
    """Route unicefData() through an offline fetch returning a small frame."""
    frame = pd.DataFrame({
        'iso3': ['BRA', 'BRA', 'ALB'],
        'indicator': ['CME_MRY0T4', 'COD_DENGUE', 'CME_MRY0T4'],
        'period': [2020, 2020, 2021],
        'value': [14.2, 0.1, 9.2],
    })
    monkeypatch.setattr(core, 'MetadataSync', _FakeSync)
    monkeypatch.setattr(
        core, '_fetch_with_fallback', lambda **kwargs: frame.copy()
    )


class TestRdmMetadataAttrs:

    def test_default_fetch_populates_attrs(self, fake_registry, fetch_stub):
        out = unicefData(
            indicator=['CME_MRY0T4', 'COD_DENGUE'], dataflow='CME'
        )
        attrs = out.attrs['rdm_metadata']
        assert attrs['CME_MRY0T4'] == {
            # Registry-sourced short fields (registry definition wins over
            # the details full text)
            'definition': FAKE_REGISTRY['CME_MRY0T4']['definition'],
            'sector': 'Child mortality',
            'domain': 'Child mortality',
            'custodian': 'UN IGME',
            'data_sources': 'Censuses; Surveys; Vital registration',
            'sdg_target': '3.2.1',
            'is_sdg': True,
            'sp_indicator': '3.4',
            'is_countdown2030': True,
            'is_unicef_custodian': False,
            # Long-form fields sourced from the details registry
            'rationale': FAKE_DETAILS['CME_MRY0T4']['rationale'],
            'concepts': FAKE_DETAILS['CME_MRY0T4']['concepts'],
            'computation_method': (
                FAKE_DETAILS['CME_MRY0T4']['computation_method']
            ),
            'limitations': FAKE_DETAILS['CME_MRY0T4']['limitations'],
        }
        # No RDM enrichment for COD_DENGUE -> code omitted, never an error
        assert 'COD_DENGUE' not in attrs

    def test_attrs_preserve_paragraph_separator(self, fake_registry, fetch_stub):
        # The details-YAML '\n\n' paragraph boundary survives into the attrs
        out = unicefData(indicator='CME_MRY0T4', dataflow='CME')
        limitations = out.attrs['rdm_metadata']['CME_MRY0T4']['limitations']
        assert '\n\n' in limitations
        # No other control characters: stripping the separators leaves none
        assert '\n' not in limitations.replace('\n\n', '')

    def test_sparse_record_omits_long_form_fields(self, fake_registry, fetch_stub):
        # CME_ARR_10T19 has no details entry -> no long-form keys in attrs
        out = unicefData(indicator='CME_ARR_10T19', dataflow='CME')
        entry = out.attrs['rdm_metadata']['CME_ARR_10T19']
        for field in ('rationale', 'concepts', 'computation_method',
                      'limitations', 'sp_indicator', 'is_countdown2030',
                      'is_unicef_custodian'):
            assert field not in entry

    def test_sparse_record_omits_absent_keys(self, fake_registry, fetch_stub):
        out = unicefData(indicator='CME_ARR_10T19', dataflow='CME')
        # attrs come from the QUERIED codes, not the frame's contents
        assert out.attrs['rdm_metadata']['CME_ARR_10T19'] == {
            'sector': 'Child mortality',
            'is_sdg': False,  # False is a value, not an absence
        }

    def test_opt_out_leaves_attrs_unset(self, fake_registry, fetch_stub):
        out = unicefData(
            indicator='CME_MRY0T4', dataflow='CME', rdm_metadata=False
        )
        assert 'rdm_metadata' not in out.attrs

    def test_no_matched_codes_leaves_attrs_unset(self, fake_registry, fetch_stub):
        out = unicefData(indicator='COD_DENGUE', dataflow='CME')
        assert 'rdm_metadata' not in out.attrs

    def test_empty_result_skips_silently(self, fake_registry, monkeypatch):
        monkeypatch.setattr(core, 'MetadataSync', _FakeSync)
        monkeypatch.setattr(
            core, '_fetch_with_fallback', lambda **kwargs: pd.DataFrame()
        )
        out = unicefData(indicator='CME_MRY0T4', dataflow='CME')
        assert 'rdm_metadata' not in out.attrs

    def test_add_metadata_columns_stay_opt_in(self, fake_registry, fetch_stub):
        # Default attrs-on fetch adds NO enrichment columns
        out = unicefData(indicator='CME_MRY0T4', dataflow='CME')
        for col in ('definition', 'sector', 'domain', 'custodian',
                    'data_sources', 'is_sdg'):
            assert col not in out.columns
        assert 'rdm_metadata' in out.attrs

    def test_opt_out_does_not_disable_requested_columns(
        self, fake_registry, fetch_stub
    ):
        out = unicefData(
            indicator='CME_MRY0T4', dataflow='CME',
            add_metadata=['definition'], rdm_metadata=False,
        )
        assert 'definition' in out.columns
        assert 'rdm_metadata' not in out.attrs

    def test_columns_and_attrs_combine(self, fake_registry, fetch_stub):
        out = unicefData(
            indicator='CME_MRY0T4', dataflow='CME', add_metadata=['sector']
        )
        assert 'sector' in out.columns
        assert out.attrs['rdm_metadata']['CME_MRY0T4']['sector'] == (
            'Child mortality'
        )


# ---------------------------------------------------------------------------
# describe_indicator()
# ---------------------------------------------------------------------------

class TestDescribeIndicator:

    def test_hit_merges_short_and_long_records(self, fake_registry):
        info = describe_indicator('CME_MRY0T4')
        assert info['code'] == 'CME_MRY0T4'
        assert info['name'] == 'Under-five mortality rate'
        assert info['rdm_id'] == 138
        assert info['sector'] == 'Child mortality'
        # Long-form keys come from the details file
        assert info['rationale'] == FAKE_DETAILS['CME_MRY0T4']['rationale']
        assert info['computation_method'] == (
            FAKE_DETAILS['CME_MRY0T4']['computation_method']
        )
        # Full-text definition overrides the (truncated) short-record one
        assert info['definition'] == FAKE_DETAILS['CME_MRY0T4']['definition']
        assert 'message' not in info

    def test_matched_without_details_has_no_message(self, fake_registry):
        info = describe_indicator('CME_ARR_10T19')
        assert info['rdm_id'] == 757
        assert info['sector'] == 'Child mortality'
        assert 'message' not in info

    def test_registry_hit_without_rdm_record_carries_message(self, fake_registry):
        info = describe_indicator('COD_DENGUE')
        assert info['code'] == 'COD_DENGUE'
        assert info['name'] == 'Deaths from dengue'  # SDMX fields still present
        assert 'message' in info
        assert 'COD_DENGUE' in info['message']

    def test_unknown_code_carries_message_not_exception(self, fake_registry):
        info = describe_indicator('NO_SUCH_CODE')
        assert info == {
            'code': 'NO_SUCH_CODE',
            'message': info['message'],
        }
        assert 'NO_SUCH_CODE' in info['message']

    def test_code_is_stripped(self, fake_registry):
        info = describe_indicator('  CME_MRY0T4 ')
        assert info['code'] == 'CME_MRY0T4'
        assert info['rdm_id'] == 138

    def test_lazy_cache_is_used_not_reloaded(self, fake_registry, monkeypatch):
        # With the module caches populated, the file loader must not run.
        def _boom(filename):
            raise AssertionError('loader must not be called when cache is set')
        monkeypatch.setattr(core, '_load_enrichment_yaml', _boom)
        info = describe_indicator('CME_MRY0T4')
        assert info['rdm_id'] == 138
