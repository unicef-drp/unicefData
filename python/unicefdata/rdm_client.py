"""
RDM Client - UNICEF Reference Data Manager enrichment
======================================================

Fetches indicator reference metadata (definitions, numerator/denominator,
methodology, sector/domain, SDG/SOWC classifications, custodians, data
sources, tags, multilingual names) from the UNICEF RDM API and merges it
into the canonical ``_unicefdata_indicators.yaml`` at metadata sync time.

Design (see docs/RDM_INTEGRATION_PLAN.md and docs/RDM_API_REFERENCE.md):

- **Sync-time enrichment, not query-time** — no package calls RDM at query
  time; the three language packages read the enriched YAML offline.
- **Join on helixCode** — unicefData indicator codes are RDM helix codes;
  fall back to the RDM short ``code`` when the helix code does not match.
- **Fill, never overwrite** — the SDMX codelist stays authoritative; RDM
  values only fill fields that are currently empty (``description``), and
  add new RDM-owned keys.
- **Best-effort, never blocking** — an RDM outage must not fail a metadata
  sync; :func:`sync_rdm_metadata` fails soft and keeps previous values.
- **Short vs long form** — short fields (definition <= 300 chars, sector,
  flags, custodian, ...) go in the main YAML; long-form texts (rationale,
  concepts, limitations, computation method) go in the sibling
  ``_unicefdata_indicator_details.yaml`` loaded on demand. The main YAML is
  fully flattened (no newlines in any value); details values preserve
  paragraph boundaries as the two-char ``\\n\\n`` separator, emitted as
  PyYAML double-quoted escapes so every key still occupies one physical
  line (see internal/RDM_INTEGRATION_ROADMAP.md, pass 2).
- **Vocabulary sidecar** — the sync also emits
  ``_unicefdata_rdm_vocabulary.yaml`` (classification catalog, observed
  indicator types and SDG targets, sector taxonomy, custodians, data
  sources, collection processes, year-assignment methods, tags): the
  machine-readable form of the docs/RDM_API_REFERENCE.md section 5 data
  dictionary. Intended consumers (roadmap pass 3 / factsheet branch; nothing
  reads it yet): search validation, card labels, factsheet chips.
- **Reference-only sidecar** — the sync also fetches RDM records for every
  code that appears in some indicator's ``related_indicators`` list but has
  no SDMX row of its own (unpublished RDM indicators, reachable on the code
  route) and writes them to ``_unicefdata_rdm_reference_only.yaml`` flagged
  ``has_sdmx: false``. Without it the packages rendered clickable related
  links they could not resolve (roadmap pass 3d, item 1). Search keeps the
  registry as its universe, so these codes are excluded by default.

Usage:
    >>> from unicefdata.rdm_client import sync_rdm_metadata
    >>> summary = sync_rdm_metadata()   # fail-soft; None on failure

    # Or standalone:
    #   python -m unicefdata.rdm_client [--refresh] [--no-mirror]
"""

import json
import logging
import os
import re
import time
from concurrent.futures import ThreadPoolExecutor, as_completed
from datetime import datetime, timezone
from pathlib import Path
from typing import Any, Dict, List, Optional, Tuple

import requests
import yaml

logger = logging.getLogger(__name__)

# ============================================================================
# Configuration
# ============================================================================

RDM_BASE_URL = "https://rdmapi.unicef.org"

# Small lookup endpoints (all return the full set in one response, no auth).
# Mixed casing is intentional — preserve the documented route casing.
LOOKUP_ENDPOINTS = {
    'sectors': '/api/sectors',
    'domains': '/api/sectors/domains',
    'subdomains': '/api/sectors/subdomains',
    'custodians': '/api/custodians',
    'datasources': '/api/datasources',
    'collectionprocesses': '/api/collectionprocesses',
    'year_assignment_methods': '/api/YearAssignmentMethods',
    'indicator_classifications': '/api/IndicatorClassifications',
    'tags': '/api/tags',
}

# Attribute codes -> short-record keys (main YAML, <= ~300 chars each)
SHORT_ATTRIBUTES = {
    'DEFINITION': 'definition',
    'NUM_DEFINITION': 'numerator',
    'DEN_DEFINITION': 'denominator',
    'METH_AGGR': 'aggregation_method',
    'POP_AGGR': 'aggregation_population',
    'ADD_DET': 'additional_details',
}

# Attribute codes -> details-record keys (sibling details YAML, full text)
DETAIL_ATTRIBUTES = {
    'DEFINITION': 'definition',
    'NUM_DEFINITION': 'numerator',
    'DEN_DEFINITION': 'denominator',
    'SUMMARY_RAT': 'rationale',
    'SDG_CONCEPTS': 'concepts',
    'SDG_LIMIT': 'limitations',
    'SDG_METHOD': 'computation_method',
    'SDG_PROGRESS': 'sdg_progress_methodology',
}

# Classification-name substrings -> boolean flag keys (case-insensitive).
# Together with the two string-typed classifications ('SDG Indicator' ->
# sdg_target, 'Strategic Plan Indicator' -> sp_indicator) this covers the
# complete 8-entry RDM catalog (docs/RDM_API_REFERENCE.md section 5.1).
CLASSIFICATION_FLAGS = {
    'sdg': 'is_sdg',
    'sowc': 'is_sowc',
    'covid': 'is_covid',
    'emergency': 'is_emergency',
    'countdown2030': 'is_countdown2030',
    'custodian': 'is_unicef_custodian',
}

# Classification catalog name (lowercased) -> enrichment key, for the
# vocabulary YAML (docs/RDM_API_REFERENCE.md section 5.1). The catalog is
# closed today (8 entries) but treated as open: unknown classifications get
# a slugified name as their key.
CLASSIFICATION_ENRICHMENT_KEYS = {
    'sdg indicator': 'sdg_target',
    'strategic plan indicator': 'sp_indicator',
    'is sdg progress indicator': 'is_sdg',
    'is sowc': 'is_sowc',
    'iscovid': 'is_covid',
    'is emergency indicator': 'is_emergency',
    'iscountdown2030': 'is_countdown2030',
    'is unicef reporting custodian': 'is_unicef_custodian',
}

# NAME-attribute languageISO / language2Name keys -> translated-name keys
NAME_LANGUAGES = {
    'fre': ('French', 'name_fr'),
    'spa': ('Spanish', 'name_es'),
    'ara': ('Arabic', 'name_ar'),
}

# Definition longer than this is truncated in the main YAML (full text goes
# in the details file).
DEFINITION_MAX_CHARS = 300

# Fetch behavior
REQUEST_TIMEOUT = 30
MAX_RETRIES = 3
BACKOFF_BASE_SECONDS = 0.5
MAX_CONCURRENT_FETCHES = 6
FETCH_DELAY_SECONDS = 0.05

DETAILS_FILENAME = "_unicefdata_indicator_details.yaml"
SYNC_REPORT_FILENAME = "_unicefdata_rdm_sync_report.yaml"
VOCABULARY_FILENAME = "_unicefdata_rdm_vocabulary.yaml"
REFERENCE_ONLY_FILENAME = "_unicefdata_rdm_reference_only.yaml"

# Dump width for the enrichment YAMLs: far longer than any scalar so PyYAML
# never folds a value across physical lines (Stata's YAML parser is
# line-oriented — every key/value pair must occupy exactly one line).
DUMP_WIDTH = 1_000_000


def _repo_root() -> Path:
    """Repo root: python/unicefdata/rdm_client.py -> python/ -> repo/."""
    return Path(__file__).resolve().parent.parent.parent


def _default_cache_dir() -> Path:
    """Raw-response cache: metadata/.rdm_cache/ at the repo root (gitignored)."""
    return _repo_root() / 'metadata' / '.rdm_cache'


def _default_indicators_yaml() -> Path:
    return _repo_root() / 'metadata' / 'current' / '_unicefdata_indicators.yaml'


# ============================================================================
# HTTP layer (retry + backoff + raw-response cache)
# ============================================================================

def _build_session() -> requests.Session:
    session = requests.Session()
    session.headers.update({
        'Accept': 'application/json',
        'User-Agent': 'unicefData/metadata-sync (+https://github.com/unicef-drp/unicefData)',
    })
    return session


def _get_json(
    session: requests.Session,
    url: str,
    max_retries: int = MAX_RETRIES,
    timeout: int = REQUEST_TIMEOUT,
) -> Any:
    """GET a JSON payload with exponential backoff (raises on final failure).

    Deterministic client errors (4xx other than 429) are raised immediately
    — retrying a 404 only burns the RDM API's goodwill.
    """
    last_error: Optional[Exception] = None
    for attempt in range(max_retries):
        try:
            response = session.get(url, timeout=timeout)
            response.raise_for_status()
            return response.json()
        except requests.exceptions.HTTPError as e:
            status = e.response.status_code if e.response is not None else None
            if status is not None and 400 <= status < 500 and status != 429:
                raise
            last_error = e
        except Exception as e:  # noqa: BLE001 - retry any transport/parse error
            last_error = e
        if attempt < max_retries - 1:
            delay = BACKOFF_BASE_SECONDS * (2 ** attempt)
            logger.debug(f"RDM GET {url} failed ({last_error}); retrying in {delay}s")
            time.sleep(delay)
    raise ConnectionError(f"RDM request failed after {max_retries} tries: {url}: {last_error}")


def _cached_json(
    cache_dir: Optional[Path],
    cache_name: str,
    fetch,
    refresh: bool = False,
) -> Any:
    """Return cached JSON if present, else call ``fetch()`` and cache the result."""
    cache_path = Path(cache_dir) / cache_name if cache_dir else None
    if cache_path and cache_path.exists() and not refresh:
        try:
            with open(cache_path, 'r', encoding='utf-8') as f:
                return json.load(f)
        except Exception as e:
            logger.debug(f"Ignoring unreadable cache {cache_path}: {e}")
    data = fetch()
    if cache_path:
        try:
            cache_path.parent.mkdir(parents=True, exist_ok=True)
            with open(cache_path, 'w', encoding='utf-8') as f:
                json.dump(data, f, ensure_ascii=False)
        except Exception as e:
            logger.debug(f"Could not write cache {cache_path}: {e}")
    return data


# ============================================================================
# Fetchers
# ============================================================================

def fetch_rdm_index(
    session: Optional[requests.Session] = None,
    cache_dir: Optional[Path] = None,
    max_retries: int = MAX_RETRIES,
    refresh: bool = True,
) -> List[dict]:
    """Fetch the full indicator index (``GET /api/indicators``, ~1.1 MB, no pagination).

    Shallow records only: indicatorId / code / helixCode / isPublished plus
    sector-ID strings. Refetched by default (it is one cheap call); pass
    ``refresh=False`` to reuse a cached copy.
    """
    session = session or _build_session()
    return _cached_json(
        cache_dir, 'indicators_index.json',
        lambda: _get_json(session, f"{RDM_BASE_URL}/api/indicators", max_retries),
        refresh=refresh,
    )


def fetch_rdm_indicators(
    indicator_ids: Optional[List[int]] = None,
    session: Optional[requests.Session] = None,
    cache_dir: Optional[Path] = None,
    max_retries: int = MAX_RETRIES,
    max_workers: int = MAX_CONCURRENT_FETCHES,
    code_by_id: Optional[Dict[int, str]] = None,
) -> Dict[int, dict]:
    """Fetch full indicator records (``GET /api/indicators/{id}`` per indicator).

    Args:
        indicator_ids: Integer ``indicatorId`` values to fetch. If None, the
            index is fetched first and every listed indicator is pulled.
        session: Optional shared :class:`requests.Session`.
        cache_dir: Raw-JSON cache directory (default ``metadata/.rdm_cache/``);
            responses are cached as ``indicator_{id}.json`` so re-runs skip
            completed fetches.
        max_retries: Retry budget per request (exponential backoff).
        max_workers: Concurrent fetches (be polite: ~6).
        code_by_id: Optional ``indicatorId -> helixCode/code`` fallback map.
            Unpublished indicators 404 on the numeric-ID route but resolve on
            the code route (verified live), so the code route is tried when
            the ID route fails.

    Returns:
        Dict mapping ``indicatorId`` -> full indicator JSON. Indicators that
        still fail after retries are skipped with a warning (best-effort).
    """
    session = session or _build_session()
    if cache_dir is None:
        cache_dir = _default_cache_dir()

    if indicator_ids is None:
        index = fetch_rdm_index(session, cache_dir, max_retries)
        indicator_ids = [item['indicatorId'] for item in index if item.get('indicatorId') is not None]
        if code_by_id is None:
            code_by_id = {
                item['indicatorId']: _clean(item.get('helixCode')) or _clean(item.get('code'))
                for item in index if item.get('indicatorId') is not None
            }
    code_by_id = code_by_id or {}

    def _fetch_one(ind_id: int) -> Tuple[int, Optional[dict]]:
        def _do_fetch():
            time.sleep(FETCH_DELAY_SECONDS)  # small delay to throttle
            try:
                return _get_json(session, f"{RDM_BASE_URL}/api/indicators/{ind_id}", max_retries)
            except Exception:
                fallback_code = code_by_id.get(ind_id)
                if not fallback_code:
                    raise
                # Unpublished indicators 404 by ID; the code route still works
                return _get_json(session, f"{RDM_BASE_URL}/api/indicators/{fallback_code}", max_retries)
        try:
            return ind_id, _cached_json(cache_dir, f"indicator_{ind_id}.json", _do_fetch)
        except Exception as e:
            logger.warning(f"RDM detail fetch failed for indicatorId={ind_id}: {e}")
            return ind_id, None

    results: Dict[int, dict] = {}
    with ThreadPoolExecutor(max_workers=max_workers) as pool:
        futures = [pool.submit(_fetch_one, ind_id) for ind_id in indicator_ids]
        for future in as_completed(futures):
            ind_id, record = future.result()
            if record is not None:
                results[ind_id] = record
    return results


def fetch_rdm_lookups(
    session: Optional[requests.Session] = None,
    cache_dir: Optional[Path] = None,
    max_retries: int = MAX_RETRIES,
) -> Dict[str, list]:
    """Fetch the small RDM lookup tables (sectors, domains, custodians, ...).

    Returns:
        Dict keyed by lookup name (see ``LOOKUP_ENDPOINTS``) -> raw JSON list.
    """
    session = session or _build_session()
    lookups: Dict[str, list] = {}
    for name, endpoint in LOOKUP_ENDPOINTS.items():
        lookups[name] = _cached_json(
            cache_dir, f"lookup_{name}.json",
            lambda endpoint=endpoint: _get_json(session, f"{RDM_BASE_URL}{endpoint}", max_retries),
        )
    return lookups


# ============================================================================
# Normalization (RDM JSON -> pinned enrichment schema)
# ============================================================================

def _clean(value: Any) -> Optional[str]:
    """Treat 'NA', '', and None as absent; return a stripped string otherwise."""
    if value is None:
        return None
    text = str(value).strip()
    if not text or text.upper() == 'NA':
        return None
    return text


def _attributes_by_code(indicator_json: dict) -> Dict[str, str]:
    """Key attributes by ``attributeCode`` (English value preferred).

    The attribute vocabulary is open — unknown codes are kept so schema
    drift on the RDM side does not break normalization.
    """
    by_code: Dict[str, str] = {}
    for attr in indicator_json.get('attributes') or []:
        code = attr.get('attributeCode')
        value = _clean(attr.get('value'))
        if not code or value is None:
            continue
        iso = (attr.get('languageISO') or '').lower()
        if code not in by_code or iso in ('', 'eng'):
            by_code[code] = value
    return by_code


def _english_name(indicator_json: dict) -> Optional[str]:
    """The record's English indicator name.

    The registry normally supplies the name (it comes from the SDMX codelist),
    so ``normalize_rdm`` deliberately does not carry it. Reference-only records
    have no registry row at all, so their name has to come from RDM itself:
    the English ``NAME`` attribute first, then ``language2Name['English']``.
    """
    for attr in indicator_json.get('attributes') or []:
        if attr.get('attributeCode') != 'NAME':
            continue
        iso = (attr.get('languageISO') or '').lower()
        if iso in ('', 'eng'):
            value = _clean(attr.get('value'))
            if value:
                return value
    return _clean((indicator_json.get('language2Name') or {}).get('English'))


def _translated_names(indicator_json: dict) -> Dict[str, str]:
    """Collect name_fr / name_es / name_ar from multilingual NAME attributes
    or ``language2Name`` (when present — most records are English-only)."""
    names: Dict[str, str] = {}
    for attr in indicator_json.get('attributes') or []:
        if attr.get('attributeCode') != 'NAME':
            continue
        iso = (attr.get('languageISO') or '').lower()
        if iso in NAME_LANGUAGES:
            value = _clean(attr.get('value'))
            if value:
                names[NAME_LANGUAGES[iso][1]] = value
    language2name = indicator_json.get('language2Name') or {}
    for iso, (lang_name, key) in NAME_LANGUAGES.items():
        if key not in names:
            value = _clean(language2name.get(lang_name))
            if value:
                names[key] = value
    return names


def _classification_flags(indicator_json: dict) -> Dict[str, bool]:
    """Collapse boolean classifications[] to the four is_* flags.

    Substring match on the classification name ('SDG', 'SOWC', 'Covid',
    'Emergency'), case-insensitive; only boolean-typed classifications count
    (e.g. the string-typed "SDG Indicator: 3.2.1" is ignored). A flag is
    included only when RDM provides that classification.
    """
    flags: Dict[str, bool] = {}
    for cls in indicator_json.get('classifications') or []:
        if (cls.get('type') or '').lower() != 'boolean':
            continue
        value = (cls.get('value') or '').strip().lower()
        if value not in ('true', 'false'):
            continue
        name = (cls.get('name') or '').lower()
        for substring, key in CLASSIFICATION_FLAGS.items():
            if substring in name:
                flags[key] = flags.get(key, False) or (value == 'true')
    return flags


def _string_classification(indicator_json: dict, name: str) -> Optional[str]:
    """Value of the string-typed classification ``name`` (lowercased), or None."""
    for cls in indicator_json.get('classifications') or []:
        if (cls.get('type') or '').strip().lower() != 'string':
            continue
        if (cls.get('name') or '').strip().lower() != name:
            continue
        return _clean(cls.get('value'))
    return None


def _sdg_target(indicator_json: dict) -> Optional[str]:
    """Extract the SDG target from the string-typed 'SDG Indicator' classification.

    RDM carries the actual SDG target (e.g. ``'3.2.1'`` for CME_MRY0T4) as a
    *string*-typed classification named ``SDG Indicator`` — distinct from the
    boolean 'Is SDG Progress indicator' flag that feeds ``is_sdg``. Used to
    fill an empty registry ``sdg_target`` (fill-only-if-empty, same rule as
    ``description``).
    """
    return _string_classification(indicator_json, 'sdg indicator')


def _resolve_taxonomy(indicator_json: dict, lookups: Dict[str, list]) -> Dict[str, str]:
    """Resolve the numeric sector/domain/subdomain ID strings to names.

    ``IndicatorItem`` carries numeric ID strings (e.g. ``"9"``) into
    ``/api/sectors``, ``/api/sectors/domains``, ``/api/sectors/subdomains``.
    Placeholder entries ('NO SECTOR') are treated as absent.
    """
    id_maps = {
        'sector': {str(s.get('sectorId')): s.get('name') for s in lookups.get('sectors') or []},
        'domain': {str(d.get('domainId')): d.get('name') for d in lookups.get('domains') or []},
        'subdomain': {str(s.get('subdomainId')): s.get('name') for s in lookups.get('subdomains') or []},
    }
    resolved: Dict[str, str] = {}
    for key, id_map in id_maps.items():
        raw_id = _clean(indicator_json.get(key))
        if raw_id is None:
            continue
        name = _clean(id_map.get(raw_id))
        if name and not name.upper().startswith('NO '):
            resolved[key] = name
    return resolved


def _join_names(items: Optional[list], field: str) -> Optional[str]:
    """Semicolon-join a list of objects on ``field``, dropping empties."""
    values = []
    for item in items or []:
        value = _clean((item or {}).get(field))
        if value:
            values.append(value)
    return '; '.join(values) if values else None


def normalize_rdm(indicator_json: dict, lookups: Dict[str, list]) -> Dict[str, dict]:
    """Normalize one full RDM indicator record to the enrichment schema.

    Args:
        indicator_json: Full record from ``GET /api/indicators/{id}``.
        lookups: Output of :func:`fetch_rdm_lookups` (sector/domain/subdomain
            ID resolution).

    Returns:
        ``{'record': short_record, 'details': details_record, 'sdg_target': str|None}``
        where ``record`` holds the flat scalar keys merged into
        ``_unicefdata_indicators.yaml``, ``details`` holds the long-form
        texts for ``_unicefdata_indicator_details.yaml`` (paragraph
        boundaries preserved as ``'\\n\\n'``; no other control characters),
        and ``sdg_target`` is the string-typed 'SDG Indicator'
        classification value (e.g. ``'3.2.1'``) used to fill an empty
        registry ``sdg_target`` field.
        Keys with empty / 'NA' values are omitted entirely. RDM date strings
        are never parsed (locale-formatted, often empty) — they are simply
        not carried.
    """
    attributes = _attributes_by_code(indicator_json)
    helix_code = _clean(indicator_json.get('helixCode'))
    rdm_code = _clean(indicator_json.get('code'))

    record: Dict[str, Any] = {}

    # Provenance
    if indicator_json.get('indicatorId') is not None:
        record['rdm_id'] = int(indicator_json['indicatorId'])
    if rdm_code and rdm_code != helix_code:
        record['rdm_code'] = rdm_code
    if indicator_json.get('isPublished') is not None:
        record['rdm_published'] = bool(indicator_json['isPublished'])

    # Short attributes (definition truncated; full text goes in details)
    for attr_code, key in SHORT_ATTRIBUTES.items():
        value = attributes.get(attr_code)
        if value:
            record[key] = value
    definition = record.get('definition')
    if definition and len(definition) > DEFINITION_MAX_CHARS:
        record['definition'] = definition[:DEFINITION_MAX_CHARS - 3] + '...'

    # Taxonomy (resolved names, not numeric IDs)
    record.update(_resolve_taxonomy(indicator_json, lookups))

    # Type / governance / sources / tags
    indicator_type = _clean((indicator_json.get('type') or {}).get('typeName'))
    if indicator_type:
        record['indicator_type'] = indicator_type
    custodian = _clean((indicator_json.get('custodian') or {}).get('name'))
    if custodian:
        record['custodian'] = custodian
    co_custodians = _join_names(indicator_json.get('coCustodians'), 'name')
    if co_custodians:
        record['co_custodians'] = co_custodians
    data_sources = _join_names(indicator_json.get('dataSources'), 'sourceName')
    if data_sources:
        record['data_sources'] = data_sources
    tags = _join_names(indicator_json.get('tags'), 'tagName')
    if tags:
        record['tags'] = tags

    # Classification flags (only when RDM provides that classification)
    record.update(_classification_flags(indicator_json))

    # Strategic Plan indicator reference (string-typed classification,
    # e.g. '3.4'); omitted when RDM carries it empty — the common case.
    sp_indicator = _string_classification(indicator_json, 'strategic plan indicator')
    if sp_indicator:
        record['sp_indicator'] = sp_indicator

    # Related indicators (helix codes; fall back to short code).
    # DEDUPED, order-preservingly: RDM ships repeated entries for the same
    # code (14 of the 85 indicators that carry a related list — MNCH_ANC4
    # lists CME_MRM0 twice, CME_MRM0 lists 33 entries for 17 distinct codes).
    # Deduping here, at sync time, keeps the shipped YAML honest so counts and
    # lists agree in Stata, Python and R without per-language display hacks.
    related: List[str] = []
    seen_related = set()
    for rel in indicator_json.get('relatedIndicators') or []:
        rel_code = _clean(rel.get('helixCode')) or _clean(rel.get('code'))
        if rel_code and rel_code not in seen_related:
            seen_related.add(rel_code)
            related.append(rel_code)
    if related:
        record['related_indicators'] = '; '.join(related)

    # Multilingual names (when present)
    record.update(_translated_names(indicator_json))

    # Long-form details record (full definition, rationale, SDG metadata).
    # Paragraph boundaries are preserved as the two-char '\n\n' separator;
    # all other whitespace is flattened (see _normalize_paragraph_whitespace).
    details: Dict[str, str] = {}
    for attr_code, key in DETAIL_ATTRIBUTES.items():
        value = attributes.get(attr_code)
        if value:
            value = _normalize_paragraph_whitespace(value)
        if value:
            details[key] = value

    # SDG target from the string-typed 'SDG Indicator' classification —
    # kept out of `record` because sdg_target is a registry-owned field
    # (fill-only-if-empty at merge time, never rebuilt).
    return {'record': record, 'details': details, 'sdg_target': _sdg_target(indicator_json)}


# ============================================================================
# Enrichment (merge into the canonical YAML)
# ============================================================================

# RDM-owned keys in the main YAML: stripped and rebuilt on every sync so
# stale values never linger after an indicator changes on the RDM side.
_RDM_RECORD_KEYS = (
    'rdm_id', 'rdm_code', 'rdm_published',
    'definition', 'numerator', 'denominator',
    'aggregation_method', 'aggregation_population', 'additional_details',
    'sector', 'domain', 'subdomain',
    'indicator_type', 'custodian', 'co_custodians',
    'data_sources', 'tags',
    'is_sdg', 'is_sowc', 'is_covid', 'is_emergency',
    'is_countdown2030', 'is_unicef_custodian', 'sp_indicator',
    'related_indicators', 'name_fr', 'name_es', 'name_ar',
)


class _SingleLineDumper(yaml.SafeDumper):
    """YAML dumper that keeps every string scalar on a single physical line.

    Used together with ``width=DUMP_WIDTH`` (so no scalar ever folds) and
    :func:`_normalize_document_whitespace`: every key/value pair then
    occupies exactly one physical line, which Stata's line-oriented YAML
    parser requires. Strings that contain newlines (the preserved
    ``'\\n\\n'`` paragraph separators of the details file) are emitted as
    double-quoted scalars, whose newlines PyYAML writes as literal ``\\n``
    escapes — still one physical line per key.
    """


def _represent_single_line_str(dumper: yaml.SafeDumper, data: str):
    if '\n' in data or '\r' in data:
        return dumper.represent_scalar('tag:yaml.org,2002:str', data, style='"')
    return dumper.represent_scalar('tag:yaml.org,2002:str', data)


_SingleLineDumper.add_representer(str, _represent_single_line_str)


def _normalize_scalar_whitespace(value: str) -> str:
    """Normalize in-value whitespace so scalars dump as plain single lines.

    CRLF / CR / LF each become a single space, NBSP (U+00A0) and tabs become
    plain spaces — otherwise PyYAML must emit escaped double-quoted scalars
    (``"...\\r\\n..."``), which Stata's line parser corrupts into backslash
    junk. Runs of spaces left behind (e.g. by paragraph breaks) collapse to
    one, and the value is stripped.
    """
    for seq in ('\r\n', '\r', '\n', '\t', '\xa0'):
        value = value.replace(seq, ' ')
    return re.sub(' {2,}', ' ', value).strip()


# Sentinel used while rebuilding paragraph breaks (never survives the pass).
_PARAGRAPH_SENTINEL = '\x00'


def _normalize_paragraph_whitespace(value: str) -> str:
    """Normalize long-form text, preserving paragraph boundaries as ``'\\n\\n'``.

    CRLF / CR become LF; tabs and NBSP become spaces; any other control
    character becomes a space. Runs of 2+ LFs (blank lines, possibly with
    stray spaces) collapse to exactly one two-char ``'\\n\\n'`` paragraph
    separator; single LFs (soft wraps) become a space; space runs collapse.
    The result contains no control characters other than the ``'\\n\\n'``
    separators, no space adjacent to a separator, and no leading/trailing
    whitespace — so PyYAML dumps it as a double-quoted scalar with literal
    ``\\n`` escapes on one physical line.
    """
    value = value.replace('\r\n', '\n').replace('\r', '\n')
    value = value.replace('\t', ' ').replace('\xa0', ' ')
    # C0 + DEL + the full C1 block (U+0080\u2013U+009F, incl. NEL U+0085) + line/
    # paragraph separators. C1 matters in practice: Windows-1252 mojibake such
    # as U+0092 would otherwise force PyYAML into an \xNN escape that the Stata
    # Mata unquote (which decodes only \\, \" and \n) cannot decode.
    value = re.sub('[\x00-\x08\x0b\x0c\x0e-\x1f\x7f\x80-\x9f\u2028\u2029]', ' ', value)
    value = re.sub(r'\n[ \n]*\n', _PARAGRAPH_SENTINEL, value)  # paragraph break
    value = value.replace('\n', ' ')  # lone LF = soft wrap
    value = re.sub(' {2,}', ' ', value)
    value = re.sub(f' ?{_PARAGRAPH_SENTINEL} ?', '\n\n', value)
    return value.strip()


def _normalize_document_whitespace(obj: Any, preserve_paragraphs: bool = False) -> Any:
    """Deep-copy ``obj`` with every string scalar whitespace-normalized.

    With ``preserve_paragraphs=True`` (the details file), string values keep
    their ``'\\n\\n'`` paragraph separators; otherwise every value is fully
    flattened to a single line (the main indicators file, reports, and the
    vocabulary file).
    """
    if isinstance(obj, dict):
        return {
            key: _normalize_document_whitespace(value, preserve_paragraphs)
            for key, value in obj.items()
        }
    if isinstance(obj, list):
        return [_normalize_document_whitespace(value, preserve_paragraphs) for value in obj]
    if isinstance(obj, str):
        if preserve_paragraphs:
            return _normalize_paragraph_whitespace(obj)
        return _normalize_scalar_whitespace(obj)
    return obj


def _dump_single_line_yaml(doc: Any, path: Path, preserve_paragraphs: bool = False) -> None:
    """Write ``doc`` so every key/value pair occupies exactly one line."""
    with open(path, 'w', encoding='utf-8', newline='\n') as f:
        yaml.dump(
            _normalize_document_whitespace(doc, preserve_paragraphs), f,
            Dumper=_SingleLineDumper,
            default_flow_style=False, allow_unicode=True, sort_keys=False,
            width=DUMP_WIDTH,
        )


def _is_empty(value: Any) -> bool:
    """True for the values the fill-only-if-empty rule treats as empty."""
    return value is None or (isinstance(value, str) and not value.strip())


# ============================================================================
# Vocabulary (RDM lookups + observed values -> _unicefdata_rdm_vocabulary.yaml)
# ============================================================================

def _slugify(name: str) -> str:
    """Lowercase ``name`` and collapse non-alphanumerics to underscores."""
    return re.sub(r'[^a-z0-9]+', '_', name.lower()).strip('_')


def _sdg_target_sort_key(target: str):
    """Natural sort key for SDG targets: 2.1.2 < 2.2.2a < 2.2.2b < 2.2.4 < 2.b.1."""
    key = []
    for part in target.split('.'):
        match = re.match(r'(\d*)(.*)$', part)
        digits, suffix = match.group(1), match.group(2)
        key.append((int(digits) if digits else 10 ** 6, suffix))
    return key


def build_rdm_vocabulary(
    lookups: Dict[str, list],
    index: Optional[List[dict]] = None,
    records: Optional[List[dict]] = None,
    synced_at: Optional[str] = None,
) -> dict:
    """Build the vocabulary document (``_unicefdata_rdm_vocabulary.yaml``).

    The machine-readable form of the docs/RDM_API_REFERENCE.md section 5
    data dictionary, emitted at sync time from :func:`fetch_rdm_lookups`
    output plus the fetched full records (see
    internal/RDM_INTEGRATION_ROADMAP.md, pass 2). Consumed by search
    validation / "did you mean", card labels, factsheet chips, and section 5
    doc regeneration.

    Args:
        lookups: Output of :func:`fetch_rdm_lookups`.
        index: Optional indicator index (``GET /api/indicators``) used to
            resolve tag indicator IDs to helix codes.
        records: Optional full indicator records (the sync's fetched set)
            feeding the observed sections (``indicator_types``,
            ``sdg_targets``).
        synced_at: Provenance timestamp (defaults to now, UTC).

    Returns:
        Dict with ``_metadata`` provenance plus sections ``classifications``
        (catalog keyed by enrichment key, with name/type),
        ``indicator_types`` (observed ``type.typeName`` counts), ``sectors``
        (sector -> domains -> subdomain-name lists), ``custodians``,
        ``data_sources``, ``collection_processes``,
        ``year_assignment_methods``, ``tags`` (tagName -> helix codes where
        resolvable), and ``sdg_targets`` (observed values, natural order).
        Every scalar is single-line (the file is dumped fully flattened).
    """
    records = [r for r in records or [] if isinstance(r, dict)]

    # --- classifications: catalog keyed by enrichment key ---------------
    classifications: Dict[str, dict] = {}
    for cls in lookups.get('indicator_classifications') or []:
        name = _clean(cls.get('name'))
        if not name:
            continue
        key = CLASSIFICATION_ENRICHMENT_KEYS.get(name.lower()) or _slugify(name)
        classifications[key] = {
            'name': name,
            'type': _clean(cls.get('type')) or 'string',
        }

    # --- indicator_types: observed typeName counts ----------------------
    type_counts: Dict[str, int] = {}
    for record in records:
        type_name = _clean((record.get('type') or {}).get('typeName'))
        if type_name:
            type_counts[type_name] = type_counts.get(type_name, 0) + 1
    indicator_types = dict(
        sorted(type_counts.items(), key=lambda item: (-item[1], item[0]))
    )

    # --- sectors: sector -> domains -> subdomain names ------------------
    # Built from the flat lookups (placeholder 'NO ...' entries dropped).
    subdomains_by_domain: Dict[str, List[str]] = {}
    for sub in lookups.get('subdomains') or []:
        name = _clean(sub.get('name'))
        if not name or name.upper().startswith('NO '):
            continue
        subdomains_by_domain.setdefault(str(sub.get('domainId')), []).append(name)
    sectors: Dict[str, dict] = {}
    domains = lookups.get('domains') or []
    for sec in lookups.get('sectors') or []:
        sec_name = _clean(sec.get('name'))
        if not sec_name or sec_name.upper().startswith('NO '):
            continue
        sec_id = sec.get('sectorId')
        sector_domains: Dict[str, list] = {}
        for dom in domains:
            if dom.get('sectorId') != sec_id:
                continue
            dom_name = _clean(dom.get('name'))
            if not dom_name or dom_name.upper().startswith('NO '):
                continue
            sector_domains[dom_name] = subdomains_by_domain.get(
                str(dom.get('domainId')), []
            )
        sectors[sec_name] = sector_domains

    # --- flat name lists -------------------------------------------------
    def _names(lookup_name: str, field: str) -> List[str]:
        values = []
        for item in lookups.get(lookup_name) or []:
            value = _clean((item or {}).get(field))
            if value:
                values.append(value)
        return values

    # --- tags: tagName -> indicator helix codes (where resolvable) -------
    code_by_id: Dict[int, str] = {}
    for item in index or []:
        if item.get('indicatorId') is None:
            continue
        code = _clean(item.get('helixCode')) or _clean(item.get('code'))
        if code:
            code_by_id[int(item['indicatorId'])] = code
    tags: Dict[str, list] = {}
    for tag in lookups.get('tags') or []:
        tag_name = _clean(tag.get('tagName'))
        if not tag_name:
            continue
        resolved = []
        for ind_id in tag.get('indicators') or []:
            code = code_by_id.get(ind_id)
            if code:
                resolved.append(code)
        tags[tag_name] = resolved

    # --- sdg_targets: observed string 'SDG Indicator' values -------------
    observed_targets = set()
    for record in records:
        target = _sdg_target(record)
        if target:
            observed_targets.add(target)
    sdg_targets = sorted(observed_targets, key=_sdg_target_sort_key)

    return {
        '_metadata': {
            'platform': 'python',
            'synced_at': synced_at or datetime.now(timezone.utc).isoformat(),
            'source': RDM_BASE_URL,
            'content_type': 'rdm_vocabulary',
            'description': (
                'RDM lookup vocabularies and observed classification values '
                '(machine-readable data dictionary; see '
                'docs/RDM_API_REFERENCE.md section 5)'
            ),
            'rdm_records_observed': len(records),
        },
        'classifications': classifications,
        'indicator_types': indicator_types,
        'sectors': sectors,
        'custodians': _names('custodians', 'name'),
        'data_sources': _names('datasources', 'sourceName'),
        'collection_processes': _names('collectionprocesses', 'name'),
        'year_assignment_methods': _names('year_assignment_methods', 'name'),
        'tags': tags,
        'sdg_targets': sdg_targets,
    }


# ============================================================================
# Reference-only records (related codes that are not in the SDMX registry)
# ============================================================================

def related_codes_in(indicators: Dict[str, dict]) -> List[str]:
    """Every distinct code named by any ``related_indicators`` list, in order.

    The registry stores the list as the single-line ``"A; B; C"`` scalar that
    :func:`normalize_rdm` writes.
    """
    seen: set = set()
    out: List[str] = []
    for entry in indicators.values():
        if not isinstance(entry, dict):
            continue
        raw = entry.get('related_indicators')
        if not raw:
            continue
        for code in str(raw).split(';'):
            code = code.strip()
            if code and code not in seen:
                seen.add(code)
                out.append(code)
    return out


def reference_only_record(indicator_json: dict, lookups: Dict[str, list]) -> dict:
    """One reference-only entry: the normalized short record + long-form text.

    Reference-only codes have **no SDMX row**, so there is no registry entry to
    merge into and no sibling details record to look up — everything the
    package can say about them lives in this one entry. It is therefore the
    short record and the details record fused (long text wins over the
    truncated short copy), plus the two keys that only make sense here:

    ``name``       resolved from RDM itself (:func:`_english_name`), since the
                   registry — the usual source of ``name`` — has no row;
    ``has_sdmx``   always ``False``: the flag that lets every consumer mark the
                   card "reference metadata only" and lets search exclude these
                   codes by default.
    """
    normalized = normalize_rdm(indicator_json, lookups)
    record: Dict[str, Any] = dict(normalized['record'])
    # Long-form text wins over the 300-char short copy: with no details sibling
    # to fall back on, a truncated definition here would be the only one.
    record.update(normalized['details'])
    name = _english_name(indicator_json)
    if name:
        record['name'] = name
    if normalized.get('sdg_target'):
        record.setdefault('sdg_target', normalized['sdg_target'])
    record['has_sdmx'] = False
    return record



#: Hops to follow when closing over ``related_indicators``. A reference-only
#: record names its own related codes, so one pass leaves dangling links; the
#: cap stops a cycle or a runaway fan-out from spinning the sync.
REFERENCE_ONLY_MAX_DEPTH = 6


def _related_of(record: dict) -> List[str]:
    """The related codes on a normalized record, as a list."""
    raw = record.get('related_indicators') or ''
    return [c.strip() for c in str(raw).split(';') if c.strip()]


def build_reference_only(
    indicators: Dict[str, dict],
    index: List[dict],
    lookups: Dict[str, list],
    details_by_id: Dict[int, dict],
    session: Optional[requests.Session] = None,
    cache_dir: Optional[Path] = None,
    max_retries: int = MAX_RETRIES,
    allow_fetch: bool = True,
) -> Tuple[Dict[str, dict], List[str]]:
    """Fetch and normalize RDM records for related codes outside the registry.

    Every card links its ``related_indicators`` — and until this step existed,
    a link could point at a code the package could not resolve at all: the
    ``SP_*`` Strategic-Plan indicators are **unpublished** in RDM, so they are
    absent from the SDMX GLOBAL_DATAFLOW codelist the registry is built from
    *and* absent from the sync's fetched set (which only covers registry
    matches). ``info(SP_QLTY_MNHC)`` therefore died with ``r(111)`` on a link
    the package itself had rendered (roadmap pass 3d, item 1).

    The extra set is bounded — the union of every related list minus the
    registry — and the **code route returns 200 for unpublished indicators**
    (docs/RDM_API_REFERENCE.md §1 gotcha 4), which is why these records are
    reachable at all.

    Args:
        indicators: The merged registry mapping (source of the related lists).
        index: The RDM indicator index, for code -> indicatorId resolution.
        lookups: Output of :func:`fetch_rdm_lookups`.
        details_by_id: Records already fetched this run (reused, never refetched).
        session: Optional shared session.
        cache_dir: Raw-response cache directory.
        max_retries: Retry budget per request.
        allow_fetch: ``False`` uses only ``details_by_id`` (offline/tests).

    Returns:
        ``(records, unresolved)`` — ``records`` keyed by code, ``unresolved``
        the related codes RDM itself could not resolve.
    """
    by_helix = {item['helixCode']: item for item in index if _clean(item.get('helixCode'))}
    by_code = {item['code']: item for item in index if _clean(item.get('code'))}

    records: Dict[str, dict] = {}
    unresolved: List[str] = []
    seen: set = set(indicators)          # never re-fetch a registry code
    frontier = [c for c in related_codes_in(indicators) if c not in indicators]

    # Iterate to closure. A reference-only record carries its OWN
    # related_indicators, and those can name codes outside both the registry and
    # the batch we just fetched -- so a single pass leaves dangling links one
    # hop out. Observed before this loop existed: ED_GER_L3 is itself a
    # reference-only record whose 30 related codes included 20 the package could
    # not resolve, and 34 such codes existed store-wide. Bounded by
    # REFERENCE_ONLY_MAX_DEPTH so a cycle or a pathological fan-out cannot spin.
    depth = 0
    while frontier and depth < REFERENCE_ONLY_MAX_DEPTH:
        depth += 1
        wanted = [c for c in dict.fromkeys(frontier) if c not in seen]
        seen.update(wanted)
        if not wanted:
            break

        id_by_code: Dict[str, int] = {}
        for code in wanted:
            item = by_helix.get(code) or by_code.get(code)
            if item is not None and item.get('indicatorId') is not None:
                id_by_code[code] = int(item['indicatorId'])
            else:
                unresolved.append(code)

        missing_ids = sorted({i for i in id_by_code.values() if i not in details_by_id})
        fetched: Dict[int, dict] = {}
        if missing_ids and allow_fetch:
            fetched = fetch_rdm_indicators(
                missing_ids, session, cache_dir, max_retries,
                # Unpublished indicators are exactly the population here, and the
                # code route is the one that serves them.
                code_by_id={ind_id: code for code, ind_id in id_by_code.items()},
            )

        next_frontier: List[str] = []
        for code, ind_id in id_by_code.items():
            raw = details_by_id.get(ind_id) or fetched.get(ind_id)
            if raw is None:
                unresolved.append(code)
                continue
            record = reference_only_record(raw, lookups)
            records[code] = record
            for nxt in _related_of(record):
                if nxt not in seen:
                    next_frontier.append(nxt)

        frontier = next_frontier

    if frontier:
        logger.warning(
            "reference-only closure stopped at depth %d with %d code(s) still "
            "unvisited; raise REFERENCE_ONLY_MAX_DEPTH if this is legitimate",
            REFERENCE_ONLY_MAX_DEPTH, len(set(frontier)),
        )
        unresolved.extend(dict.fromkeys(frontier))

    return {code: records[code] for code in sorted(records)}, sorted(set(unresolved))


def enrich_indicators_yaml(
    indicators_yaml_path: Optional[Path] = None,
    details_yaml_path: Optional[Path] = None,
    cache_dir: Optional[Path] = None,
    max_retries: int = MAX_RETRIES,
    rdm_data: Optional[dict] = None,
) -> Tuple[int, int, List[str]]:
    """Enrich ``_unicefdata_indicators.yaml`` with RDM metadata.

    Matches registry codes against the RDM index (helixCode first, then
    code), fetches full records for the matches, merges the normalized
    short records into the indicators YAML (fill-only-if-empty for
    ``description`` and ``sdg_target``; RDM-owned keys rebuilt), and writes
    the long-form details to the sibling details YAML. The ``_metadata``
    header gains ``rdm_synced_at`` / ``rdm_source`` / ``rdm_matched`` /
    ``rdm_unmatched`` / ``rdm_sync_report`` provenance. A sync report
    (full unmatched code list + published-state transitions vs. the
    previous file content) is written to a sibling
    ``_unicefdata_rdm_sync_report.yaml``, and the vocabulary sidecar
    (:func:`build_rdm_vocabulary`) to a sibling
    ``_unicefdata_rdm_vocabulary.yaml``.

    The indicators YAML stays fully flattened (single-line values, no
    newlines); the details YAML preserves paragraph boundaries as
    ``'\\n\\n'`` escapes inside double-quoted scalars — still one physical
    line per key.

    Args:
        indicators_yaml_path: Registry YAML (default:
            ``metadata/current/_unicefdata_indicators.yaml``).
        details_yaml_path: Details YAML (default: sibling
            ``_unicefdata_indicator_details.yaml``).
        cache_dir: Raw-response cache directory.
        max_retries: Retry budget per request.
        rdm_data: Optional pre-fetched data for offline use/testing:
            ``{'index': [...], 'details': {indicatorId: json}, 'lookups': {...}}``.
            When given, no network calls are made.

    Returns:
        ``(matched, unmatched, unmatched_codes)``.
    """
    if indicators_yaml_path is None:
        indicators_yaml_path = _default_indicators_yaml()
    indicators_yaml_path = Path(indicators_yaml_path)
    if details_yaml_path is None:
        details_yaml_path = indicators_yaml_path.parent / DETAILS_FILENAME
    details_yaml_path = Path(details_yaml_path)
    if cache_dir is None:
        cache_dir = _default_cache_dir()

    with open(indicators_yaml_path, 'r', encoding='utf-8') as f:
        data = yaml.safe_load(f)
    if not data or 'indicators' not in data:
        raise ValueError(f"No 'indicators' key in {indicators_yaml_path}")
    indicators: Dict[str, dict] = data['indicators']

    # Previous RDM state, captured before the merge mutates entries in place
    # (feeds the published-state transition section of the sync report).
    previous_state = {
        code: {
            'matched': isinstance(entry, dict) and 'rdm_id' in entry,
            'published': entry.get('rdm_published') if isinstance(entry, dict) else None,
        }
        for code, entry in indicators.items()
    }

    # --- Fetch (or reuse injected) RDM data ---------------------------------
    session: Optional[requests.Session] = None
    if rdm_data is not None:
        index = rdm_data['index']
        lookups = rdm_data['lookups']
        details_by_id = rdm_data['details']
    else:
        session = _build_session()
        index = fetch_rdm_index(session, cache_dir, max_retries)
        lookups = fetch_rdm_lookups(session, cache_dir, max_retries)
        details_by_id = None  # fetched below, once matches are known

    # --- Match registry codes: helixCode first, then code -------------------
    by_helix = {item['helixCode']: item for item in index if _clean(item.get('helixCode'))}
    by_code = {item['code']: item for item in index if _clean(item.get('code'))}

    matches: Dict[str, int] = {}  # registry code -> indicatorId
    unmatched_codes: List[str] = []
    for code in indicators:
        item = by_helix.get(code) or by_code.get(code)
        if item is not None and item.get('indicatorId') is not None:
            matches[code] = int(item['indicatorId'])
        else:
            unmatched_codes.append(code)

    if details_by_id is None:
        # The registry code resolved via helixCode/code, so it doubles as the
        # code-route fallback for unpublished indicators (404 by numeric ID).
        code_by_id = {ind_id: code for code, ind_id in matches.items()}
        details_by_id = fetch_rdm_indicators(
            sorted(set(matches.values())), session, cache_dir, max_retries,
            code_by_id=code_by_id,
        )

    # --- Merge ---------------------------------------------------------------
    details_records: Dict[str, dict] = {}
    merged_published: Dict[str, Optional[bool]] = {}  # code -> new rdm_published
    matched = 0
    for code, ind_id in sorted(matches.items()):
        raw = details_by_id.get(ind_id)
        if raw is None:
            unmatched_codes.append(code)
            continue
        normalized = normalize_rdm(raw, lookups)
        record = normalized['record']
        entry = indicators[code]

        # Rebuild RDM-owned keys from scratch (no stale carry-over)
        for key in _RDM_RECORD_KEYS:
            entry.pop(key, None)
        entry.update(record)

        # Fill-only-if-empty: existing SDMX 'description' stays authoritative
        if _is_empty(entry.get('description')) and record.get('definition'):
            entry['description'] = record['definition']

        # Fill-only-if-empty: sdg_target from the string-typed 'SDG
        # Indicator' classification (e.g. '3.2.1' for CME_MRY0T4)
        if _is_empty(entry.get('sdg_target')) and normalized.get('sdg_target'):
            entry['sdg_target'] = normalized['sdg_target']

        if normalized['details']:
            details_records[code] = normalized['details']
        merged_published[code] = entry.get('rdm_published')
        matched += 1

    unmatched_codes = sorted(unmatched_codes)
    unmatched = len(unmatched_codes)

    # --- Reference-only records (related codes outside the SDMX registry) ----
    # Fetched AFTER the merge so the related lists are the ones just written.
    # Failure here must not cost the enrichment: the file is simply not
    # refreshed and the previous copy (if any) stays in place.
    reference_records: Dict[str, dict] = {}
    reference_unresolved: List[str] = []
    try:
        reference_records, reference_unresolved = build_reference_only(
            indicators, index, lookups, details_by_id,
            session=session, cache_dir=cache_dir, max_retries=max_retries,
            allow_fetch=rdm_data is None,
        )
    except Exception as e:  # noqa: BLE001 - best-effort, like the rest of the sync
        logger.warning(f"RDM reference-only fetch failed: {e}")

    # --- Published-state transitions (vs the previous file content) ---------
    newly_matched = sorted(
        code for code in merged_published
        if not previous_state.get(code, {}).get('matched')
    )
    newly_published = sorted(
        code for code, published in merged_published.items()
        if published is True and previous_state.get(code, {}).get('published') is False
    )
    newly_unpublished = sorted(
        code for code, published in merged_published.items()
        if published is False and previous_state.get(code, {}).get('published') is True
    )

    # --- Provenance + write-back --------------------------------------------
    synced_at = datetime.now(timezone.utc).isoformat()
    header = data.setdefault('_metadata', {})
    header['rdm_synced_at'] = synced_at
    header['rdm_source'] = RDM_BASE_URL
    header['rdm_matched'] = matched
    header['rdm_unmatched'] = unmatched
    header['rdm_sync_report'] = SYNC_REPORT_FILENAME
    header['rdm_reference_only'] = len(reference_records)
    header['rdm_reference_only_file'] = REFERENCE_ONLY_FILENAME

    _dump_single_line_yaml(data, indicators_yaml_path)

    details_doc = {
        '_metadata': {
            'platform': 'python',
            'synced_at': synced_at,
            'source': RDM_BASE_URL,
            'content_type': 'indicator_details',
            'description': 'Long-form RDM indicator metadata (loaded on demand)',
            'rdm_matched': matched,
            'rdm_unmatched': unmatched,
            'total_indicators': len(details_records),
        },
        'indicators': details_records,
    }
    _dump_single_line_yaml(details_doc, details_yaml_path, preserve_paragraphs=True)

    # --- Reference-only sidecar --------------------------------------------
    # Same `indicators:` shape as the registry, so every language's existing
    # single-file loader (and Stata's line-oriented Mata reader) consumes it
    # unchanged. Short and long-form fields are FUSED in one entry: these codes
    # have no registry row and no details sibling, so a card built from them
    # reads this record for both roles. Dumped paragraph-preserving, like the
    # details file, because it carries the same long-form texts.
    reference_path = indicators_yaml_path.parent / REFERENCE_ONLY_FILENAME
    reference_doc = {
        '_metadata': {
            'platform': 'python',
            'synced_at': synced_at,
            'source': RDM_BASE_URL,
            'content_type': 'rdm_reference_only',
            'description': (
                'RDM reference metadata for indicators that have NO SDMX data '
                '(unpublished RDM records reachable only by the code route). '
                'Fetched because some published indicator lists them as a '
                'related indicator; without them those links do not resolve.'
            ),
            'has_sdmx': False,
            'total_indicators': len(reference_records),
            'unresolved': len(reference_unresolved),
        },
        'indicators': reference_records,
    }
    if reference_records or not reference_path.exists():
        _dump_single_line_yaml(reference_doc, reference_path, preserve_paragraphs=True)

    # --- Sync report (full unmatched list + published-state transitions) ----
    report_path = indicators_yaml_path.parent / SYNC_REPORT_FILENAME
    report_doc = {
        '_metadata': {
            'platform': 'python',
            'synced_at': synced_at,
            'source': RDM_BASE_URL,
            'content_type': 'rdm_sync_report',
            'indicators_file': indicators_yaml_path.name,
            'rdm_matched': matched,
            'rdm_unmatched': unmatched,
            'vocabulary_file': VOCABULARY_FILENAME,
            'reference_only_file': REFERENCE_ONLY_FILENAME,
            'rdm_reference_only': len(reference_records),
        },
        'unmatched_codes': unmatched_codes,
        'reference_only_codes': sorted(reference_records),
        'reference_only_unresolved': reference_unresolved,
        'transitions': {
            'newly_matched': newly_matched,
            'newly_published': newly_published,
            'newly_unpublished': newly_unpublished,
        },
    }
    _dump_single_line_yaml(report_doc, report_path)

    # --- Vocabulary sidecar (lookup catalogs + observed values) --------------
    vocabulary_path = indicators_yaml_path.parent / VOCABULARY_FILENAME
    vocabulary_doc = build_rdm_vocabulary(
        lookups, index=index,
        records=list(details_by_id.values()), synced_at=synced_at,
    )
    _dump_single_line_yaml(vocabulary_doc, vocabulary_path)

    logger.info(
        f"RDM enrichment: {matched} matched, {unmatched} unmatched, "
        f"{len(reference_records)} reference-only "
        f"-> {indicators_yaml_path.name}, {details_yaml_path.name}, "
        f"{report_path.name}, {vocabulary_path.name}, {reference_path.name}"
    )
    return matched, unmatched, unmatched_codes


def _mirror_to_package(source_paths: List[Path]) -> List[Path]:
    """Copy enriched files into root ``metadata/current``, if written elsewhere.

    Only root. Each language package reads its own bundled copy (Python
    ``unicefdata/metadata/current/``, R ``r/inst/metadata/current/``, Stata
    ``stata/src/_/``), and since D7 (#234) those trees are frozen from one
    vintage of root at a release (``scripts/freeze_metadata.py``), so all three
    move together, at the freeze, and never between releases. Until then this
    copied into the three trees, which kept them in step (R and Stata once
    shipped 107 reference-only records to Python's 142) but changed them
    between releases.
    """
    import shutil
    root = _repo_root()
    targets = [root / 'metadata' / 'current']
    mirrored: List[Path] = []
    for target_dir in targets:
        if not target_dir.is_dir():
            continue
        for source in source_paths:
            source = Path(source)
            if not source.exists():
                continue
            target = target_dir / source.name
            if source.resolve() == target.resolve():
                continue
            shutil.copyfile(source, target)
            mirrored.append(target)
    return mirrored


def sync_rdm_metadata(
    indicators_yaml_path: Optional[Path] = None,
    details_yaml_path: Optional[Path] = None,
    cache_dir: Optional[Path] = None,
    max_retries: int = MAX_RETRIES,
    rdm_data: Optional[dict] = None,
    fail_soft: bool = True,
    mirror: bool = True,
    verbose: bool = True,
) -> Optional[dict]:
    """Run the RDM enrichment step (fail-soft wrapper for the sync pipeline).

    On any error the previous YAML values are kept untouched and a warning
    is printed — an RDM outage must never abort the SDMX metadata sync.

    Returns:
        Summary dict ``{'matched', 'unmatched', 'unmatched_codes',
        'reference_only', 'mirrored', 'report', 'vocabulary',
        'reference_only_file'}`` on success (the three path keys are the
        persisted sync report, vocabulary and reference-only YAMLs),
        ``None`` on (soft) failure.
    """
    try:
        if indicators_yaml_path is None:
            indicators_yaml_path = _default_indicators_yaml()
        indicators_yaml_path = Path(indicators_yaml_path)
        if details_yaml_path is None:
            details_yaml_path = indicators_yaml_path.parent / DETAILS_FILENAME
        details_yaml_path = Path(details_yaml_path)

        matched, unmatched, unmatched_codes = enrich_indicators_yaml(
            indicators_yaml_path, details_yaml_path, cache_dir, max_retries, rdm_data,
        )
        if matched == 0:
            # P2 (alignment plan): a run that matched NOTHING must not return
            # a summary that reads as success - under fail_soft it degrades to
            # the warned None path, strict callers get the raise.
            raise RuntimeError(
                "RDM enrichment matched 0 indicators - refusing to report success"
            )
        vocabulary_path = indicators_yaml_path.parent / VOCABULARY_FILENAME
        reference_path = indicators_yaml_path.parent / REFERENCE_ONLY_FILENAME
        mirrored = _mirror_to_package(
            [indicators_yaml_path, details_yaml_path, vocabulary_path, reference_path]
        ) if mirror else []
        report_path = indicators_yaml_path.parent / SYNC_REPORT_FILENAME
        reference_only = 0
        try:
            with open(reference_path, 'r', encoding='utf-8') as f:
                reference_only = len((yaml.safe_load(f) or {}).get('indicators') or {})
        except Exception:  # noqa: BLE001 - a missing sidecar is not a failure
            pass
        if verbose:
            print(
                f"RDM enrichment complete: {matched} matched, {unmatched} unmatched, "
                f"{reference_only} reference-only."
            )
            if mirrored:
                dirs = sorted({str(m.parent) for m in mirrored})
                print(f"Mirrored {len(mirrored)} file(s) to {len(dirs)} tree(s):")
                for d in dirs:
                    print(f"  - {d}")
        return {
            'matched': matched,
            'unmatched': unmatched,
            'unmatched_codes': unmatched_codes,
            'reference_only': reference_only,
            'mirrored': [str(p) for p in mirrored],
            'report': str(report_path),
            'vocabulary': str(vocabulary_path),
            'reference_only_file': str(reference_path),
        }
    except Exception as e:
        if not fail_soft:
            raise
        logger.warning(f"RDM enrichment failed (keeping previous values): {e}")
        if verbose:
            print(f"WARNING: RDM enrichment failed: {e}")
            print("Previous RDM values (if any) kept; SDMX metadata unaffected.")
        return None


# ============================================================================
# CLI
# ============================================================================

def main(argv: Optional[List[str]] = None) -> int:
    """Standalone entry point: enrich the canonical YAML from the live RDM API."""
    import argparse

    parser = argparse.ArgumentParser(
        description="Enrich _unicefdata_indicators.yaml with UNICEF RDM metadata",
    )
    parser.add_argument(
        '--indicators-yaml', type=Path, default=None,
        help="Path to _unicefdata_indicators.yaml (default: metadata/current/)",
    )
    parser.add_argument(
        '--details-yaml', type=Path, default=None,
        help=f"Path to {DETAILS_FILENAME} (default: sibling of indicators YAML)",
    )
    parser.add_argument(
        '--cache-dir', type=Path, default=None,
        help="Raw-response cache directory (default: metadata/.rdm_cache/)",
    )
    parser.add_argument(
        '--refresh', action='store_true',
        help="Ignore cached raw responses and refetch everything",
    )
    parser.add_argument(
        '--no-mirror', action='store_true',
        help="Do not copy enriched files into root metadata/current/ (a checkout only)",
    )
    args = parser.parse_args(argv)

    cache_dir = args.cache_dir if args.cache_dir is not None else _default_cache_dir()
    if args.refresh and cache_dir.is_dir():
        import shutil
        shutil.rmtree(cache_dir)

    print("Syncing RDM indicator metadata...")
    summary = sync_rdm_metadata(
        indicators_yaml_path=args.indicators_yaml,
        details_yaml_path=args.details_yaml,
        cache_dir=cache_dir,
        fail_soft=False,
        mirror=not args.no_mirror,
    )
    if summary and summary['unmatched_codes']:
        print(f"Unmatched codes ({summary['unmatched']}): "
              f"{', '.join(summary['unmatched_codes'][:10])}"
              f"{', ...' if summary['unmatched'] > 10 else ''}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
