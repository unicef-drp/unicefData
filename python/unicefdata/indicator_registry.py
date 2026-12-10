"""
Indicator Registry - Auto-sync UNICEF indicator metadata
=========================================================

This module automatically fetches and caches the complete UNICEF indicator
codelist from the SDMX API. The cache is created on first use and can be
refreshed on demand.

Key features:
- Automatic download of indicator codelist from UNICEF SDMX API
- Maps each indicator code to its dataflow (category)
- Caches metadata locally in metadata/current/unicef_indicators_metadata.yaml
- Supports offline usage after initial sync
- Version tracking for cache freshness

Usage:
    >>> from unicefdata.indicator_registry import get_dataflow_for_indicator
    >>> 
    >>> # Auto-detects dataflow from indicator code
    >>> dataflow = get_dataflow_for_indicator("CME_MRY0T4")
    >>> print(dataflow)  # "CME"
    >>> 
    >>> # Refresh cache manually
    >>> from unicefdata.indicator_registry import refresh_indicator_cache
    >>> refresh_indicator_cache()
"""

import os
import re
import yaml
import logging
from pathlib import Path
from datetime import datetime, timedelta
from typing import Dict, Iterable, Optional, Sequence, Tuple, Union
from xml.etree import ElementTree as ET

logger = logging.getLogger(__name__)

# ============================================================================
# Configuration
# ============================================================================

# SDMX API endpoints
CODELIST_URL = "https://sdmx.data.unicef.org/ws/public/sdmxapi/rest/codelist/UNICEF/CL_UNICEF_INDICATOR/1.0"

# Cache settings
CACHE_FILENAME = "unicef_indicators_metadata.yaml"
CACHE_MAX_AGE_DAYS = 30  # Refresh cache if older than this


def _get_cache_path() -> Path:
    """Get path to the indicator cache file.
    
    Resolution order (non-dev friendly):
    1. Env override: UNICEF_DATA_HOME/metadata/current
    2. Repo/dev path: python/metadata/current/
    3. Cross-language user cache: ~/.unicef_data/metadata/current
    4. Fallback: ~/.unicefdata
    
    Returns:
        Path to cache file
    """
    # 1. Environment overrides (prefer Python-specific, then unified)
    env_home_py = os.getenv("UNICEF_DATA_HOME_PY", "").strip()
    env_home = env_home_py or os.getenv("UNICEF_DATA_HOME", "").strip()
    if env_home:
        metadata_dir = Path(env_home) / "metadata" / "current"
        metadata_dir.mkdir(parents=True, exist_ok=True)
        return metadata_dir / CACHE_FILENAME

    # 2. Bundled metadata inside the package (unicefdata/metadata/current/)
    package_dir = Path(__file__).parent  # unicefdata/
    bundled_dir = package_dir / "metadata" / "current"
    if bundled_dir.exists():
        return bundled_dir / CACHE_FILENAME

    # 3. Repo/dev path (legacy: python/metadata/current/)
    python_dir = package_dir.parent  # python/
    metadata_dir = python_dir / "metadata" / "current"
    if metadata_dir.exists():
        metadata_dir.mkdir(parents=True, exist_ok=True)
        return metadata_dir / CACHE_FILENAME

    # 3. Python-specific user cache (no repo clone required)
    user_cache = Path.home() / ".unicef_data" / "python" / "metadata" / "current"
    user_cache.mkdir(parents=True, exist_ok=True)
    return user_cache / CACHE_FILENAME


_NON_LATIN = re.compile(r'[\u0600-\u06FF\u0400-\u04FF\u4E00-\u9FFF]')
_XML_LANG = '{http://www.w3.org/XML/1998/namespace}lang'

# SDMX namespaces used in codelist XML
_SDMX_NS = {
    'message': 'http://www.sdmx.org/resources/sdmxml/schemas/v2_1/message',
    'structure': 'http://www.sdmx.org/resources/sdmxml/schemas/v2_1/structure',
    'common': 'http://www.sdmx.org/resources/sdmxml/schemas/v2_1/common',
    'xml': 'http://www.w3.org/XML/1998/namespace',
}


def _collect_langs(parent_elem, tag: str) -> dict:
    """Return {lang: text} for direct-child <tag> elements that have text.

    Uses direct-child lookup (no //) so nested elements at deeper levels
    (e.g. Code/Name inside a Codelist) don't overwrite the parent's value.
    """
    result = {}
    for elem in parent_elem.findall(tag, _SDMX_NS):
        lang = elem.get(_XML_LANG, '')
        if elem.text and elem.text.strip():
            result[lang] = elem.text.strip()
    return result


def _best_english(by_lang: dict) -> str:
    """
    Select the best English text from a {lang: text} mapping.

    Priority:
      1. Exact 'en'
      2. Any 'en-*' variant (e.g. en-GB, en-US)
      3. First value whose text contains no non-Latin script characters
      4. Empty string (never return Arabic / Cyrillic / CJK as a fallback)
    """
    if not by_lang:
        return ""
    if 'en' in by_lang:
        return by_lang['en']
    for lang, text in by_lang.items():
        if lang.startswith('en-'):
            return text
    for text in by_lang.values():
        if not _NON_LATIN.search(text):
            return text
    return ""


def _parse_codelist_xml(xml_content: str):
    """Parse SDMX codelist XML into indicators dict and language coverage dict.

    Returns:
        (indicators, coverage) where:
          indicators: {code: {name, description, urn, ...}}
          coverage:   {code: {name_langs: [...], description_langs: [...]}}
    """
    root = ET.fromstring(xml_content)
    indicators = {}
    coverage = {}

    for code_elem in root.findall('.//structure:Code', _SDMX_NS):
        code_id = code_elem.get('id')
        if not code_id:
            continue

        name_by_lang = _collect_langs(code_elem, 'common:Name')
        desc_by_lang = _collect_langs(code_elem, 'common:Description')

        name = _best_english(name_by_lang) or code_id
        description = _best_english(desc_by_lang)

        urn = code_elem.get('urn', '')
        parent_elem = code_elem.find('structure:Parent/Ref', _SDMX_NS)
        parent_id = parent_elem.get('id', '') if parent_elem is not None else ""

        indicator_data = {'code': code_id, 'name': name, 'description': description, 'urn': urn}
        if parent_id:
            indicator_data['parent'] = parent_id
        indicators[code_id] = indicator_data

        coverage[code_id] = {
            'name_langs': sorted(name_by_lang.keys()),
            'description_langs': sorted(desc_by_lang.keys()),
        }

    return indicators, coverage


def _infer_category(indicator_code: str) -> str:
    """Infer the organizational CATEGORY from an indicator code prefix.
    
    DEPRECATED FOR DATAFLOW DETECTION: This function infers category for
    organizational grouping only. For actual API dataflow detection, use
    get_dataflow_for_indicator() which implements the canonical fallback
    sequence from _dataflow_fallback_sequences.yaml.
    
    UNICEF indicator codes typically follow patterns like:
    - CME_MRY0T4 -> CME (Child Mortality Estimates)
    - NT_ANT_HAZ -> NT -> NUTRITION
    - IM_DTP3 -> IM -> IMMUNISATION
    - ED_ANAR_L1 -> ED -> EDUCATION
    
    Note: Category != Dataflow. For example, WS_HCF_* indicators have
    category='WASH' but dataflow='WASH_HEALTHCARE_FACILITY'.
    
    Args:
        indicator_code: The indicator code
        
    Returns:
        Inferred organizational category name
    """
    # =========================================================================
    # YAML FALLBACK SEQUENCES (Single Source of Truth)
    # =========================================================================
    # Uses the centralized YAML fallback sequences to determine which dataflow
    # to try first for indicators with known variants or mismatches.
    # This approach is maintained in unicefdata.py's _load_fallback_sequences()
    # =========================================================================

    import importlib
    _unicefdata_mod = importlib.import_module('unicefdata.unicefdata')

    # Load fallback sequences (cached after first use)
    fallback_sequences = getattr(_unicefdata_mod, 'FALLBACK_SEQUENCES', {})
    if not fallback_sequences:
        fallback_sequences = _unicefdata_mod._load_fallback_sequences()
    
    # Extract indicator prefix (e.g., "COD" from "COD_DENGUE")
    parts = indicator_code.split('_')
    prefix = parts[0] if parts else ''
    
    # Check if this prefix has a known fallback sequence
    if prefix in fallback_sequences:
        dataflows_to_try = fallback_sequences[prefix]
        # Return the first (preferred) dataflow for this prefix
        if dataflows_to_try:
            return dataflows_to_try[0]
    
    # =========================================================================
    # DEPRECATED: PREFIX_TO_CATEGORY
    # =========================================================================
    # These mappings are for ORGANIZATIONAL CATEGORY ONLY, not dataflow detection.
    # For dataflow detection, use get_dataflow_for_indicator() which implements
    # the canonical fallback sequences from _dataflow_fallback_sequences.yaml.
    #
    # WARNING: Category != Dataflow. For example:
    #   - WS_HCF_* -> category=WASH, but dataflow=WASH_HEALTHCARE_FACILITY
    #   - WS_SCH_* -> category=WASH, but dataflow=WASH_SCHOOLS
    # =========================================================================
    PREFIX_TO_CATEGORY = {
        'CME': 'CME',
        'NT': 'NUTRITION',
        'IM': 'IMMUNISATION',
        'ED': 'EDUCATION',
        'WS': 'WASH',  # Category only - NOT dataflow (could be WASH_HOUSEHOLDS, WASH_SCHOOLS, WASH_HEALTHCARE_FACILITY)
        'HVA': 'HIV_AIDS',
        'MNCH': 'MNCH',
        'PT': 'PT',
        'ECD': 'ECD',
        'DM': 'DM',
        'ECON': 'ECON',
        'GN': 'GENDER',
        'MG': 'MIGRATION',
        'FD': 'FUNCTIONAL_DIFF',
        'PP': 'POPULATION',
        'EMPH': 'EMPH',
        'EDUN': 'EDUCATION',
        'SDG4': 'EDUCATION_UIS_SDG',
        'PV': 'CHLD_PVTY',
    }
    
    # Try to match prefix from category mapping
    if prefix in PREFIX_TO_CATEGORY:
        return PREFIX_TO_CATEGORY[prefix]
    
    # Default to GLOBAL_DATAFLOW for unrecognized patterns
    return 'GLOBAL_DATAFLOW'



def _fetch_codelist():
    """Fetch the indicator codelist from UNICEF SDMX API.

    Returns:
        (indicators, coverage) tuple — see _parse_codelist_xml for structure.

    Raises:
        ConnectionError: If API is unreachable
    """
    import requests

    logger.info(f"Fetching indicator codelist from {CODELIST_URL}")

    try:
        response = requests.get(
            CODELIST_URL,
            timeout=60,
            headers={'Accept-Language': 'en', 'User-Agent': 'unicefData/metadata-sync'},
        )
        response.raise_for_status()

        indicators, coverage = _parse_codelist_xml(response.text)
        logger.info(f"Successfully fetched {len(indicators)} indicators")

        return indicators, coverage
        
    except requests.exceptions.RequestException as e:
        logger.error(f"Failed to fetch codelist: {e}")
        raise ConnectionError(f"Could not fetch indicator codelist: {e}")


def _user_cache_path() -> Path:
    """Where an automatic refresh writes: the env override, else the per-user cache.

    Never the installed package: a refresh triggered by a stale bundled file
    used to rewrite unicefdata/metadata/current/ inside site-packages (or a
    source checkout) on an ordinary data call. Explicit refreshes
    (``refresh_indicator_cache()``, ``run_sync.py``) write
    ``_explicit_cache_path()``: root ``metadata/current/`` in a checkout,
    which is how maintainers regenerate it (D7), else the bundled file.
    """
    env_home_py = os.getenv("UNICEF_DATA_HOME_PY", "").strip()
    env_home = env_home_py or os.getenv("UNICEF_DATA_HOME", "").strip()
    if env_home:
        return Path(env_home) / "metadata" / "current" / CACHE_FILENAME
    return Path.home() / ".unicef_data" / "python" / "metadata" / "current" / CACHE_FILENAME


def _naive(dt: Optional[datetime]) -> datetime:
    if dt is None:
        return datetime.min
    return dt.replace(tzinfo=None) if dt.tzinfo else dt


def _load_cache() -> Tuple[Optional[Dict], Optional[datetime]]:
    """Load cached indicator metadata if available: the newest of the bundled
    file (or env override) and the per-user cache.

    Returns:
        Tuple of (indicators_dict, last_updated_datetime) or (None, None)
    """
    best: Tuple[Optional[Dict], Optional[datetime]] = (None, None)
    for path in dict.fromkeys([_get_cache_path(), _user_cache_path()]):
        indicators, last_updated = _read_cache_file(path)
        if indicators and (best[0] is None or _naive(last_updated) > _naive(best[1])):
            best = (indicators, last_updated)
    return best


def _read_cache_file(cache_path: Path) -> Tuple[Optional[Dict], Optional[datetime]]:
    """Read one cache file; (None, None) when it is missing or unreadable."""
    if not cache_path.exists():
        return None, None
    
    try:
        with open(cache_path, 'r', encoding='utf-8') as f:
            data = yaml.safe_load(f)
        
        if not data or 'indicators' not in data:
            return None, None
        
        # Parse last updated date
        last_updated = None
        if 'metadata' in data and 'last_updated' in data['metadata']:
            try:
                last_updated = datetime.fromisoformat(data['metadata']['last_updated'])
            except (ValueError, TypeError):
                pass
        
        return data['indicators'], last_updated
        
    except Exception as e:
        logger.warning(f"Failed to load cache: {e}")
        return None, None


def _explicit_cache_path() -> Path:
    """Where an explicit refresh writes (``refresh_indicator_cache()``, ``run_sync``).

    The env override first, as everywhere here. Then, in a source checkout,
    root ``metadata/current/``: it is the one live tree (D7, #234), and the
    package's own tree is frozen from a vintage of it by
    ``scripts/freeze_metadata.py``. Writing the package's tree would fail the
    gate's ``frozen`` step, and the next freeze would undo it. Outside a
    checkout, the bundled file, as before.
    """
    if (os.getenv("UNICEF_DATA_HOME_PY", "").strip()
            or os.getenv("UNICEF_DATA_HOME", "").strip()):
        return _get_cache_path()
    canonical = _canonical_metadata_dir()
    if canonical:
        return canonical / CACHE_FILENAME
    return _get_cache_path()


def _save_cache(indicators: Dict[str, dict], coverage: dict = None, explicit: bool = False) -> None:
    """Save indicator metadata and language coverage to cache files.

    An explicit refresh writes ``_explicit_cache_path()`` (root
    ``metadata/current/`` in a checkout, else the bundled file); an automatic
    one writes the per-user cache (``_user_cache_path()``).
    """
    cache_path = _explicit_cache_path() if explicit else _user_cache_path()
    cache_path.parent.mkdir(parents=True, exist_ok=True)

    now = datetime.now().isoformat()

    data = {
        'metadata': {
            'version': '1.0',
            'source': 'UNICEF SDMX Codelist CL_UNICEF_INDICATOR',
            'url': CODELIST_URL,
            'last_updated': now,
            'description': 'Comprehensive UNICEF indicator codelist with metadata (auto-generated)',
            'indicator_count': len(indicators),
        },
        'indicators': indicators,
    }

    try:
        with open(cache_path, 'w', encoding='utf-8') as f:
            yaml.dump(data, f, default_flow_style=False, allow_unicode=True, sort_keys=False, width=10000)
        logger.info(f"Saved {len(indicators)} indicators to {cache_path}")
    except Exception as e:
        logger.error(f"Failed to save cache: {e}")

    if coverage is not None:
        # An explicit refresh writes the canonical shared metadata/current/
        # directory when available; an automatic one stays beside the user cache.
        canonical = _canonical_metadata_dir() if explicit else None
        _save_language_coverage(coverage, canonical if canonical else cache_path.parent, now)


def _canonical_metadata_dir() -> Path:
    """Return repo-level metadata/current/ if it exists, else None."""
    # From python/unicefdata/ go up to the repo root and look for metadata/current/
    candidate = Path(__file__).parent.parent.parent / 'metadata' / 'current'
    return candidate if candidate.is_dir() else None


def _save_language_coverage(coverage: dict, directory: Path, timestamp: str) -> None:
    """Build and save language coverage report alongside the indicator cache."""
    from collections import Counter

    all_name_langs = Counter()
    all_desc_langs = Counter()
    missing_en_name = []
    missing_en_desc = []

    for code, info in sorted(coverage.items()):
        name_langs = info.get('name_langs', [])
        desc_langs = info.get('description_langs', [])
        for lang in name_langs:
            all_name_langs[lang] += 1
        for lang in desc_langs:
            all_desc_langs[lang] += 1
        if 'en' not in name_langs and not any(l.startswith('en-') for l in name_langs):
            missing_en_name.append(code)
        if 'en' not in desc_langs and not any(l.startswith('en-') for l in desc_langs):
            missing_en_desc.append(code)

    # Preserve any existing non-indicator sections (codelists added by metadata.py)
    coverage_path = directory / 'unicef_language_coverage.yaml'
    existing = {}
    if coverage_path.exists():
        try:
            with open(coverage_path, encoding='utf-8') as f:
                existing = yaml.safe_load(f) or {}
        except Exception:
            pass

    report = {
        'metadata': {
            'last_updated': timestamp,
            'source': CODELIST_URL,
            'total_indicators': len(coverage),
        },
        'indicators': {
            'summary': {
                'name': {
                    'by_language': dict(sorted(all_name_langs.items(), key=lambda x: -x[1])),
                    'missing_english': len(missing_en_name),
                },
                'description': {
                    'by_language': dict(sorted(all_desc_langs.items(), key=lambda x: -x[1])),
                    'missing_english': len(missing_en_desc),
                },
            },
            'missing_english_name': missing_en_name,
            'missing_english_description': missing_en_desc,
            'by_code': coverage,
        },
    }

    # Merge back any codelist coverage written by metadata.py
    if 'codelists' in existing:
        report['codelists'] = existing['codelists']

    try:
        with open(coverage_path, 'w', encoding='utf-8') as f:
            yaml.dump(report, f, default_flow_style=False, allow_unicode=True, sort_keys=False)
        logger.info(f"Saved language coverage to {coverage_path}")
    except Exception as e:
        logger.error(f"Failed to save language coverage: {e}")


def _is_cache_stale(last_updated: Optional[datetime]) -> bool:
    """Check if cache is too old and needs refresh.
    
    Args:
        last_updated: When cache was last updated
        
    Returns:
        True if cache should be refreshed
    """
    if last_updated is None:
        return True
    
    age = datetime.now() - last_updated
    return age > timedelta(days=CACHE_MAX_AGE_DAYS)


# ============================================================================
# Module-level cache (for performance)
# ============================================================================

_indicator_cache: Optional[Dict[str, dict]] = None
_cache_loaded: bool = False


def _ensure_cache_loaded(force_refresh: bool = False) -> Dict[str, dict]:
    """Ensure indicator cache is loaded, fetching if necessary.
    
    Args:
        force_refresh: If True, always fetch fresh data from API
        
    Returns:
        Dictionary of indicator metadata
    """
    global _indicator_cache, _cache_loaded
    
    # Return memory cache if already loaded
    if _cache_loaded and _indicator_cache and not force_refresh:
        return _indicator_cache
    
    # Try to load from file cache
    cached_indicators, last_updated = _load_cache()
    
    # Use file cache if valid and not stale
    if cached_indicators and not _is_cache_stale(last_updated) and not force_refresh:
        _indicator_cache = cached_indicators
        _cache_loaded = True
        logger.debug(f"Loaded {len(cached_indicators)} indicators from cache")
        return _indicator_cache
    
    # Fetch fresh data from API
    try:
        fresh_indicators, coverage = _fetch_codelist()
        # force_refresh comes only from refresh_indicator_cache(), the explicit
        # maintainer path; a refresh because the file was stale is automatic.
        _save_cache(fresh_indicators, coverage, explicit=force_refresh)
        _indicator_cache = fresh_indicators
        _cache_loaded = True
        return _indicator_cache
        
    except ConnectionError as e:
        # If fetch fails but we have stale cache, use it
        if cached_indicators:
            logger.warning(f"Using stale cache (fetch failed): {e}")
            _indicator_cache = cached_indicators
            _cache_loaded = True
            return _indicator_cache
        
        # No cache and no connection - return empty
        logger.error("No cache available and cannot fetch from API")
        _indicator_cache = {}
        _cache_loaded = True
        return _indicator_cache


# ============================================================================
# Public API
# ============================================================================

# Emergency override: indicator code -> dataflow, consulted FIRST by
# fallback_dataflow_for_indicator so a known-bad resolution costs no failed
# request.
#
# EMPTY, and that is the finished state of issue #93, not an oversight.
#
# It used to hold 22 entries for indicators whose metadata named a dataflow that
# returned no data. Issue #93 proposed dropping them on the theory that unifying
# the caches would make them redundant. Measured against the live API instead:
#
#     20  metadata primary already equalled the override  -> redundant
#      1  ED_ANAR_L02: promoted to EDUCATION_UIS_SDG so its resolution is
#         unchanged. Flagged rather than "fixed": EDUCATION returns 793 rows
#         (2015-2020) against EDUCATION_UIS_SDG's 536, and its sibling
#         ED_ANAR_L2 sits on EDUCATION - but Stata resolves this one to
#         EDUCATION_UIS_SDG too, so switching it would break cross-language
#         parity and change which source serves the indicator. That is a data
#         decision, not a refactor, and it belongs in its own change.
#      1  PT_F_15-49_FGM_TND: PT_FGM, GLOBAL_DATAFLOW and PT all 404, while the
#         sibling PT_F_15-19_FGM_TND returns 518 rows from PT_FGM. No override
#         can fix an indicator with no data; it is tier 2 now.
#
# The six ED_* math/reading codes reached "redundant" by fixing the metadata
# rather than by accident: EDUCATION_UIS_SDG was promoted ahead of EDUCATION in
# their dataflows list, because it measurably carries 1.5-2.2x more rows. That
# is what the comment here used to propose as the follow-up, and it is done.
#
# The table stays because the disagreement it existed for will recur. Adding an
# entry is a legitimate fix for a bad resolution - just verify the row counts
# both ways first, and check what Stata and R resolve, since the card dims
# parity fixture holds all three to the same answer.
KNOWN_CORRECT_DATAFLOWS: Dict[str, str] = {}


def primary_dataflow(indicator_code: str) -> Optional[str]:
    """Return the indicator's primary (first-listed) dataflow, or ``None``.

    Reads the indicator metadata (``INDICATORS_METADATA``, loaded from
    ``_unicefdata_indicators_metadata.yaml``: every code of the
    ``CL_UNICEF_INDICATOR`` codelist) and returns ``dataflows[0]`` — the richest/most-specific dataflow, with
    ``GLOBAL_DATAFLOW`` sorted last by the sync pipeline. Returns ``None`` for
    tier-2 indicators (which carry no dataflows) and for codes absent from
    metadata. (#A2 / issue #95)

    This is the indicator's *actual* primary dataflow as recorded in metadata.
    It does NOT consult the 404-avoidance overrides or the prefix-inference
    fallback chain — for resolution-with-fallback use
    :func:`fallback_dataflow_for_indicator`. The two can differ when
    ``KNOWN_CORRECT_DATAFLOWS`` overrides an indicator (the table is empty
    since the ``ED_*`` codes list ``EDUCATION_UIS_SDG`` first) or when the
    primary is ``GLOBAL_DATAFLOW``, which the fallback chain skips.

    ``dataflows[0]``-as-primary assumes the sync pipeline emits dataflows in
    priority order (specific first, ``GLOBAL_DATAFLOW`` last); see
    ``sort_dataflows_global_last`` in the metadata enrichers.

    Examples:
        >>> primary_dataflow("CME_MRY0T4")
        'CME'
        >>> primary_dataflow("CME")  # tier-2, no dataflows
        (None)
    """
    import importlib
    _mod = importlib.import_module('unicefdata.unicefdata')
    meta = getattr(_mod, 'INDICATORS_METADATA', {}).get(indicator_code)
    if not isinstance(meta, dict):
        return None
    dfs = meta.get('dataflows') or meta.get('dataflow')
    if isinstance(dfs, list):
        return dfs[0] if dfs else None
    if isinstance(dfs, str) and dfs:
        return dfs
    return None


def fallback_dataflow_for_indicator(indicator_code: str, default: str = "GLOBAL_DATAFLOW") -> str:
    """Resolve the dataflow to query for an indicator, via the canonical fallback chain.

    Resolution order:
      1. ``KNOWN_CORRECT_DATAFLOWS`` overrides — indicators where the API
         codelist reports a dataflow that holds no data (avoids a 404). The
         table is empty today (see the comment above it, #93).
      2. The indicator metadata via :func:`primary_dataflow` — #A0
         unification: resolve from ``INDICATORS_METADATA`` (the authoritative,
         enriched source) rather than the API codelist cache. A
         ``GLOBAL_DATAFLOW`` primary is skipped so it falls through to the
         richer tiers below.
      3. The indicator-registry API codelist cache (``category`` key).
      4. Prefix-based inference (:func:`_infer_category`).
      5. ``default``.

    Renamed from ``get_dataflow_for_indicator`` in v2.6 (#A2 / issue #95); the
    old name is a deprecated alias.

    Args:
        indicator_code: UNICEF indicator code (e.g., "CME_MRY0T4")
        default: Dataflow returned if nothing else resolves

    Returns:
        Dataflow name (e.g., "CME", "NUTRITION", "EDUCATION_UIS_SDG")

    Examples:
        >>> fallback_dataflow_for_indicator("CME_MRY0T4")
        'CME'
        >>> fallback_dataflow_for_indicator("ED_CR_L1_UIS_MOD")
        'EDUCATION_UIS_SDG'
        >>> fallback_dataflow_for_indicator("UNKNOWN_IND")
        'GLOBAL_DATAFLOW'
    """
    # 1. Known overrides (kept ahead of metadata: 8/22 disagree with dataflows[0])
    if indicator_code in KNOWN_CORRECT_DATAFLOWS:
        return KNOWN_CORRECT_DATAFLOWS[indicator_code]

    # 2. Canonical static metadata (#A0): the indicator's primary dataflow,
    #    unless it is the generic GLOBAL_DATAFLOW (let those fall through).
    primary = primary_dataflow(indicator_code)
    if primary and primary != 'GLOBAL_DATAFLOW':
        return primary

    # 3. API codelist cache
    indicators = _ensure_cache_loaded()
    if indicator_code in indicators:
        return indicators[indicator_code].get('category', default)

    # 4. Prefix-based inference
    inferred = _infer_category(indicator_code)
    if inferred != 'GLOBAL_DATAFLOW':
        return inferred

    return default


def get_dataflow_for_indicator(indicator_code: str, default: str = "GLOBAL_DATAFLOW") -> str:
    """Deprecated alias for :func:`fallback_dataflow_for_indicator` (#A2 / issue #95).

    Retained for backward compatibility; emits a :class:`DeprecationWarning`.
    Use :func:`fallback_dataflow_for_indicator` for fallback-chain resolution,
    or :func:`primary_dataflow` for the indicator's actual primary dataflow.
    """
    import warnings
    warnings.warn(
        "get_dataflow_for_indicator() is deprecated; use "
        "fallback_dataflow_for_indicator() (fallback-chain resolution) or "
        "primary_dataflow() (the indicator's primary dataflow). "
        "This alias will be removed in a future major release.",
        DeprecationWarning,
        stacklevel=2,
    )
    return fallback_dataflow_for_indicator(indicator_code, default=default)


def get_indicator_info(indicator_code: str) -> Optional[dict]:
    """Get full metadata for an indicator.
    
    Args:
        indicator_code: UNICEF indicator code
        
    Returns:
        Dictionary with indicator metadata or None if not found
        
    Examples:
        >>> info = get_indicator_info("CME_MRY0T4")
        >>> print(info['name'])
        'Under-five mortality rate'
    """
    indicators = _ensure_cache_loaded()
    return indicators.get(indicator_code)


def list_indicators(
    dataflow: Optional[str] = None,
    name_contains: Optional[str] = None,
    category: Optional[str] = None,
    prefix: Optional[str] = None,
    tier: Optional[int] = None,
    has_dim: Optional[str] = None,
) -> Dict[str, dict]:
    """List all known indicators, optionally filtered.

    Args:
        dataflow: Filter by dataflow/category (e.g., "CME", "NUTRITION").
        name_contains: Filter by name substring (case-insensitive).
        category: Alias for ``dataflow`` (#B5 / issue #97). If both are given,
            ``dataflow`` takes precedence.
        prefix: Keep only codes starting with this prefix, e.g. ``"HVA_"``
            (case-insensitive).
        tier: Keep only indicators of this data tier (1 = data + metadata,
            2 = metadata only). Read from canonical ``INDICATORS_METADATA``.
        has_dim: Keep only indicators whose recorded disaggregations include this
            dimension id, e.g. ``"AGE"`` (dimension-awareness, #B1). Read from
            canonical ``INDICATORS_METADATA``.

    Returns:
        Dictionary of matching indicators.

    Examples:
        >>> mortality = list_indicators(dataflow="CME")
        >>> hiv = list_indicators(prefix="HVA_")
        >>> tier1 = list_indicators(tier=1)
        >>> by_age = list_indicators(has_dim="AGE")
    """
    # `category` is an alias for `dataflow` (the cache stores it under 'category').
    dataflow = dataflow or category

    indicators = _ensure_cache_loaded()

    # The registry cache lacks `tier` / `disaggregations`; pull them from the
    # canonical metadata only when those filters are requested. Lazy import
    # avoids a circular import with unicefdata.unicefdata.
    meta_index: Dict[str, dict] = {}
    if tier is not None or has_dim is not None:
        import importlib
        meta_index = getattr(
            importlib.import_module('unicefdata.unicefdata'), 'INDICATORS_METADATA', {}
        )

    prefix_u = prefix.upper() if prefix else None
    has_dim_u = has_dim.upper() if has_dim else None

    dataflow_u = dataflow.upper() if dataflow else None

    result = {}
    for code, info in indicators.items():
        # Dataflow / category filter. The codelist cache from the API has no
        # 'category' (code, name, description, parent), so this filter
        # matched nothing; and a cache that has one (R's, via
        # UNICEF_DATA_HOME) can disagree with the dataflow (PT_F_20-24_MRD_U18:
        # category PT, dataflow PT_CM). Each code is resolved the way
        # unicefData() resolves it, whatever the cache says.
        if dataflow_u:
            resolved = fallback_dataflow_for_indicator(code)
            if (resolved or '').upper() != dataflow_u:
                continue

        # Name filter
        if name_contains and name_contains.lower() not in info.get('name', '').lower():
            continue

        # Prefix filter
        if prefix_u and not code.upper().startswith(prefix_u):
            continue

        # Tier filter (canonical metadata)
        if tier is not None:
            meta = meta_index.get(code)
            meta_tier = meta.get('tier') if isinstance(meta, dict) else None
            if meta_tier is None or int(meta_tier) != int(tier):
                continue

        # Dimension-awareness filter (canonical metadata disaggregations)
        if has_dim_u is not None:
            meta = meta_index.get(code)
            disagg = meta.get('disaggregations') if isinstance(meta, dict) else None
            disagg_u = [d.upper() for d in disagg if isinstance(d, str)] if disagg else []
            if has_dim_u not in disagg_u:
                continue

        result[code] = info

    return result


def _offline_indicator_rows() -> Dict[str, dict]:
    """Indicator rows for search, resolved **offline** (never fetches).

    The **universe is the card store** — the RDM-enriched indicator registry
    (``_unicefdata_indicators.yaml``, byte-identical in the Python, R and Stata
    trees) — because the pass-③ Search spec says search queries the card store
    (``internal/RDM_INTEGRATION_ROADMAP.md``). Every hit therefore has a card
    that resolves (``get_indicator_card(code)['found'] is True``), and the three
    languages report the same counts.

    The SDMX codelist cache is still read, but only to *enrich* those rows with
    ``category`` / ``description``; the 54 codes it carries that the registry
    does not (the ``HAZARD`` / ``CLIMATE_*`` family, ``ED_LG_*``,
    ``PT_F_45-49_*`` — codes outside GLOBAL_DATAFLOW) are **not** search
    results, because no card can be built for them (roadmap pass ③b, finding 3).

    Order of resolution:

    1. the in-memory codelist cache when already loaded (so a test or caller
       that substituted ``_indicator_cache`` is honoured);
    2. the on-disk codelist cache read directly (``_load_cache``) — unlike
       :func:`_ensure_cache_loaded` this never refreshes a stale cache from the
       network, so ``search_indicators()`` stays offline and never rewrites the
       shipped metadata files;
    3. the card store decides membership: rows are restricted to codes it
       carries, and codes it carries that the codelist does not are added;
    4. only if no card store ships at all does the codelist (or, if that is
       empty too, :func:`_ensure_cache_loaded`, which may fetch) define the
       universe.
    """
    rows: Dict[str, dict] = {}

    if _cache_loaded and _indicator_cache:
        rows = dict(_indicator_cache)
    else:
        cached, _ = _load_cache()
        if cached:
            rows = dict(cached)

    try:
        from unicefdata.indicator_card import search_index

        index = search_index()
    except Exception:  # pragma: no cover - card store is optional at runtime
        index = {}

    if index:
        universe: Dict[str, dict] = {}
        for code, card_row in index.items():
            row = dict(rows.get(code) or {})
            row.setdefault('code', code)
            if not row.get('name'):
                row['name'] = card_row.get('name', '')
            universe[code] = row
        return universe

    if not rows:
        rows = dict(_ensure_cache_loaded())
    return rows


def search_indicators(
    query: Optional[str] = None,
    category: Optional[str] = None,
    limit: int = 50,
    show_description: bool = True,
    type: Optional[str] = None,
    sdg: Optional[str] = None,
    flags: Optional[Union[str, Iterable[str]]] = None,
    sector: Optional[str] = None,
    custodian: Optional[str] = None,
    tag: Optional[str] = None,
    dataflow: Optional[str] = None,
    fields: Optional[Sequence[str]] = None,
    quiet: bool = False,
):
    """Search UNICEF indicators over the indicator card store (offline).

    Prints a formatted table (as it always has) **and** returns the matches as a
    DataFrame — existing callers that ignore the return value are unaffected.

    The searched universe is the **card store** (the RDM-enriched registry that
    ships identically to R and Stata), so every hit has a card that resolves and
    the three languages return the same rows for the same query.

    Free text (``query``) matches, case-insensitively, against the card's
    ``code``, ``name``, ``definition``, ``rationale``, ``concepts``,
    ``computation_method``, ``limitations`` and ``tags``; restrict that set with
    ``fields=``. The card facets add filters: ``type``, ``sdg`` (prefix match on a
    target boundary, so ``sdg="3.2"`` finds ``3.2.1`` and ``3.2.2`` and
    ``sdg="1"`` finds Goal 1 but never ``16.2.1``), ``flags`` (OR within the
    list), ``sector``, ``custodian``, ``tag`` and ``dataflow``. Filters
    AND-compose. (``internal/RDM_INTEGRATION_ROADMAP.md``, passes ③ and 3d.)

    ``sdg`` works at all three digit levels: ``sdg="3"`` is the whole of Goal 3,
    ``sdg="3.2"`` the target, ``sdg="3.2.1"`` the single indicator; lettered
    targets such as ``"2.2.2a"`` match at their own level.

    Args:
        query: Free-text search term (case-insensitive). None shows all.
        category: Filter by dataflow/category (e.g., "CME", "NUTRITION").
                  Use list_categories() to see available categories.
        limit: Maximum number of results to display and return (default: 50).
               Set to None or 0 for all matches.
        show_description: If True, includes the description / match column.
        type: Indicator type from the RBM results chain — ``"Impact"``,
            ``"Outcome"``, ``"Output"``, ``"Other"`` (case-insensitive, exact).
        sdg: SDG target **prefix**, e.g. ``"3"``, ``"3.2"``, ``"3.2.1"``. The
            prefix must end on a target boundary (a ``.`` or the end of the
            target), so ``sdg="1"`` is Goal 1 only, never ``16.2.1``.
        flags: One flag name or a list; a row matches if **any** is true.
            Accepted with or without the ``is_`` prefix: ``sdg``, ``sowc``,
            ``covid``, ``emergency``, ``countdown2030``, ``unicef_custodian``.
            A ``flags`` value that names no known flag matches **nothing** (the
            filter is never dropped); the unrecognised names are reported in
            the printed note and in ``result.attrs['flags_unknown']``.
        sector: Case-insensitive substring of the RDM sector name.
        custodian: Case-insensitive substring of the custodian / co-custodians.
        tag: Case-insensitive substring of any RDM tag.
        dataflow: Dataflow **membership**, e.g. ``"CME"`` or
            ``"GLOBAL_DATAFLOW"`` (case-insensitive, exact on the dataflow id).
            An indicator belongs to every dataflow its SDMX codelist entry
            lists, so this is a set membership test — unlike ``category``,
            which is the one organisational label the package assigns a code.
        fields: Restrict the free-text search to these card fields.
        quiet: Suppress the printed table and only return the DataFrame.

    Returns:
        ``pandas.DataFrame`` with columns ``code``, ``name``, ``sector``,
        ``indicator_type``, ``sdg_target`` and ``match`` (a snippet naming the
        field the free text hit; empty when no free text was given).

    Examples:
        >>> search_indicators("mortality")                      # doctest: +SKIP
        >>> search_indicators(category="NUTRITION")             # doctest: +SKIP
        >>> search_indicators(sdg="3.2", quiet=True)            # doctest: +SKIP
        >>> search_indicators("life table", fields=["concepts"], quiet=True)
        ... # doctest: +SKIP
        >>> search_indicators(type="Impact", flags=["sowc"], quiet=True)
        ... # doctest: +SKIP
        >>> search_indicators(dataflow="CME", quiet=True)       # doctest: +SKIP
        >>> search_indicators(sdg="3", dataflow="CME", quiet=True)
        ... # doctest: +SKIP
    """
    import pandas as pd

    from unicefdata.indicator_card import match_row, normalize_flags

    indicators = _offline_indicator_rows()

    # Unrecognised flag names never drop the filter (the query then matches
    # nothing); they are reported instead — printed below and carried on
    # ``result.attrs`` so a quiet caller can still see them. Stata's mirror
    # returns them in r(flags_unknown), R's in attr(x, "flags_unknown").
    _known_flags, flags_unknown = normalize_flags(flags)

    matches = []
    for code, info in indicators.items():
        # Apply category filter
        indicator_category = info.get('category') or _infer_category(code)
        if category and indicator_category.upper() != category.upper():
            continue

        row = match_row(
            code,
            query=query,
            fields=fields,
            indicator_type=type,
            sdg=sdg,
            flags=flags,
            sector=sector,
            custodian=custodian,
            tag=tag,
            dataflow=dataflow,
        )
        if row is None:
            continue

        matches.append({
            'code': code,
            'name': row['name'] or info.get('name', ''),
            'category': indicator_category,
            'sector': row['sector'],
            'indicator_type': row['indicator_type'],
            'sdg_target': row['sdg_target'],
            'match': row['match'],
            'description': row['match'] or (info.get('description', '') or ''),
        })

    # Sort by category, then by code
    matches.sort(key=lambda x: (x['category'], x['code']))

    # Apply limit
    total_matches = len(matches)
    if limit and limit > 0:
        matches = matches[:limit]

    result = pd.DataFrame(
        matches,
        columns=['code', 'name', 'sector', 'indicator_type', 'sdg_target', 'match'],
    )
    result.attrs['flags_unknown'] = list(flags_unknown)

    if quiet:
        return result

    # Print header
    print("\n" + "=" * 100)
    filter_bits = []
    if type:
        filter_bits.append(f"type={type}")
    if sdg:
        filter_bits.append(f"sdg={sdg}*")
    if flags:
        filter_bits.append(f"flags={flags}")
    if sector:
        filter_bits.append(f"sector={sector}")
    if custodian:
        filter_bits.append(f"custodian={custodian}")
    if tag:
        filter_bits.append(f"tag={tag}")
    if dataflow:
        filter_bits.append(f"dataflow={dataflow}")
    if query and category:
        print(f"  UNICEF Indicators matching '{query}' in category '{category}'")
    elif query:
        print(f"  UNICEF Indicators matching '{query}'")
    elif category:
        print(f"  UNICEF Indicators in category '{category}'")
    elif filter_bits:
        print("  UNICEF Indicators matching the card filters")
    else:
        print("  All UNICEF Indicators")
    if filter_bits:
        print(f"  Filters: {', '.join(filter_bits)}")
    print("=" * 100)

    if flags_unknown:
        print(
            f"  Note: unknown flag(s) {', '.join(flags_unknown)} match nothing "
            "(known: sdg, sowc, covid, emergency, countdown2030, unicef_custodian)"
        )

    if not matches:
        print("\n  No indicators found matching your criteria.\n")
        print("  Tips:")
        print("  - Try a different search term")
        print("  - Use list_categories() to see available categories")
        print("  - Use search_indicators() with no arguments to see all indicators")
        print()
        return result

    # Print results
    print(f"\n  Found {total_matches} indicator(s)", end="")
    if limit and limit > 0 and total_matches > limit:
        print(f" (showing first {limit})")
    else:
        print()
    print("-" * 100)

    # Calculate column widths
    code_width = max(len(m['code']) for m in matches)
    code_width = max(code_width, 15)  # Minimum width
    cat_width = max(len(m['category']) for m in matches)
    cat_width = max(cat_width, 10)

    # Available width for name (and description / match)
    if show_description:
        name_width = 35
        desc_width = 100 - code_width - cat_width - name_width - 10  # padding
    else:
        name_width = 100 - code_width - cat_width - 6
        desc_width = 0

    # Print column headers — the last column explains WHY a row matched when a
    # free-text query was given, otherwise it stays the plain description.
    last_col = 'MATCH' if query else 'DESCRIPTION'
    header = f"  {'CODE':<{code_width}}  {'CATEGORY':<{cat_width}}  {'NAME':<{name_width}}"
    if show_description:
        header += f"  {last_col:<{desc_width}}"
    print(header)
    print("-" * 100)

    # Print each indicator
    for m in matches:
        name = m['name'][:name_width-2] + ".." if len(m['name']) > name_width else m['name']

        row_text = f"  {m['code']:<{code_width}}  {m['category']:<{cat_width}}  {name:<{name_width}}"

        if show_description:
            desc = m['description'][:desc_width-2] + ".." if len(m['description']) > desc_width else m['description']
            row_text += f"  {desc}"

        print(row_text)

    print("-" * 100)

    # Print footer with tips
    if total_matches > len(matches):
        print(f"\n  Showing {len(matches)} of {total_matches} results. Use limit=0 to see all.")

    print("\n  Usage tips:")
    print("  - unicefData(indicator='CODE') to fetch data for an indicator")
    print("  - info('CODE') to print the full indicator card")
    print("  - list_categories() to see all available categories")
    print()

    return result


def list_categories() -> None:
    """List all available indicator categories (dataflows) with counts.
    
    Prints a formatted table of categories showing how many indicators
    are in each category.
    
    Examples:
        >>> list_categories()
    """
    indicators = _ensure_cache_loaded()
    
    # Count indicators per category
    category_counts = {}
    for code, info in indicators.items():
        cat = info.get('category') or _infer_category(code)
        category_counts[cat] = category_counts.get(cat, 0) + 1
    
    # Sort by count (descending)
    sorted_cats = sorted(category_counts.items(), key=lambda x: -x[1])
    
    print("\n" + "=" * 50)
    print("  Available Indicator Categories")
    print("=" * 50)
    print(f"\n  {'CATEGORY':<25} {'COUNT':>10}")
    print("-" * 50)
    
    for cat, count in sorted_cats:
        print(f"  {cat:<25} {count:>10}")
    
    print("-" * 50)
    print(f"  {'TOTAL':<25} {sum(category_counts.values()):>10}")
    print()
    print("  Use search_indicators(category='CATEGORY_NAME') to see indicators")
    print()


def refresh_indicator_cache() -> int:
    """Force refresh of the indicator cache from UNICEF SDMX API.
    
    Returns:
        Number of indicators in the refreshed cache
        
    Raises:
        ConnectionError: If API is unreachable
    """
    indicators = _ensure_cache_loaded(force_refresh=True)
    return len(indicators)


def get_cache_info() -> dict:
    """Get information about the current cache state.
    
    Returns:
        Dictionary with cache metadata
    """
    cache_path = _get_cache_path()
    _, last_updated = _load_cache()
    
    return {
        'cache_path': str(cache_path),
        'exists': cache_path.exists(),
        'last_updated': last_updated.isoformat() if last_updated else None,
        'is_stale': _is_cache_stale(last_updated),
        'max_age_days': CACHE_MAX_AGE_DAYS,
        'indicator_count': len(_indicator_cache) if _indicator_cache else 0,
    }


# ============================================================================
# Initialization
# ============================================================================

def _init_registry():
    """Initialize the registry on module import (lazy loading).
    
    This doesn't actually load the cache - it just sets up the module.
    The cache is loaded on first use of any public function.
    """
    pass


_init_registry()
