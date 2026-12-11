"""  
Core UNICEF API Functions
=========================

Main functions for retrieving data from the UNICEF SDMX API.

Version: 2.0.0 (2026-01-31)
Unified fallback architecture with canonical YAML-based metadata.

Cross-platform alignment: R, Python, Stata all use identical:
- Fallback dataflow sequences
- Indicator metadata
- Output column schemas
"""

import contextlib
import io
import logging
import re
import textwrap
import warnings
from datetime import datetime, timezone
from typing import Any, List, Optional, Union, Tuple, Dict
import pandas as pd
import yaml
from pathlib import Path

from unicefdata.sdmx import get_sdmx
from unicefdata.flows import list_dataflows
from unicefdata.utils import (
    validate_country_codes,
    validate_year_range,
    load_country_codes,
    clean_dataframe,
    get_country_regions,
    get_income_groups,
    get_continents,
)
from unicefdata.indicator_registry import (
    fallback_dataflow_for_indicator,
    get_indicator_info,
)
from unicefdata.sdmx_client import (
    UNICEFSDMXClient,
    SDMXNotFoundError,
    SDMXServerError,
    InvalidRequestError,
    DefaultsAppliedWarning,
    SEX_DEFAULT,
    _empty_message,
)
from unicefdata.metadata import MetadataSync
from unicefdata.resolver import resolve_dataflows

# A library does not configure logging: basicConfig(level=INFO) here set up
# the caller's root logger at import and printed every progress line
# ("Requesting SDMX CSV: ...") to stderr, which quiet=True could not silence.
# Warnings and errors still reach stderr through Python's last-resort
# handler; logging.basicConfig(level=logging.INFO) in the caller shows the
# progress lines again.
logger = logging.getLogger(__name__)

__all__ = ['unicefData', 'unicefdata', 'parse_year', 'describe_indicator']


# =============================================================================
# Year Parameter Parsing
# =============================================================================

def parse_year(year: Union[int, str, List[int], Tuple[int, int], None]) -> dict:
    """
    Parse the flexible year parameter into start_year, end_year, and year_list.
    
    Supported formats:
        - None: All years (no filtering)
        - int: Single year (e.g., 2020)
        - str with colon: Range (e.g., "2015:2023")
        - str with comma: List (e.g., "2015,2018,2020")
        - tuple: Range as (start, end)
        - list: Explicit list of years
    
    Args:
        year: Year specification in any supported format
        
    Returns:
        dict with keys:
            - start_year: int or None
            - end_year: int or None
            - year_list: List[int] or None (for non-contiguous years)
            
    Examples:
        >>> parse_year(2020)
        {'start_year': 2020, 'end_year': 2020, 'year_list': None}
        
        >>> parse_year("2015:2023")
        {'start_year': 2015, 'end_year': 2023, 'year_list': None}
        
        >>> parse_year("2015,2018,2020")
        {'start_year': 2015, 'end_year': 2020, 'year_list': [2015, 2018, 2020]}
        
        >>> parse_year(None)
        {'start_year': None, 'end_year': None, 'year_list': None}
    """
    if year is None:
        return {'start_year': None, 'end_year': None, 'year_list': None}

    def _yr(value) -> int:
        # 4-digit years only, as in R and Stata; anything else is an
        # InvalidRequestError naming what was given (it was int()'s own
        # "invalid literal for int() with base 10").
        text = str(value).strip()
        if isinstance(value, bool) or not re.fullmatch(r"[0-9]{4}", text):
            raise InvalidRequestError(
                f'year takes 4-digit years: 2020, "2015:2023" or '
                f'"2015,2018,2020" (got: {year}).'
            )
        return int(text)

    # Single integer
    if isinstance(year, int) and not isinstance(year, bool):
        y = _yr(year)
        return {'start_year': y, 'end_year': y, 'year_list': None}

    # Tuple (start, end)
    if isinstance(year, tuple) and len(year) == 2:
        return {'start_year': _yr(year[0]), 'end_year': _yr(year[1]), 'year_list': None}

    # List of years
    if isinstance(year, list):
        years = [_yr(y) for y in year]
        return {
            'start_year': min(years),
            'end_year': max(years),
            'year_list': sorted(years)
        }
    
    # String formats
    if isinstance(year, str):
        # Range format: "2015:2023"
        if ':' in year:
            parts = year.split(':')
            if len(parts) == 2:
                start = _yr(parts[0])
                end = _yr(parts[1])
                return {'start_year': start, 'end_year': end, 'year_list': None}
            _yr(year)  # raises

        # List format: "2015,2018,2020"
        if ',' in year:
            years = [_yr(y) for y in year.split(',')]
            return {
                'start_year': min(years),
                'end_year': max(years),
                'year_list': sorted(years)
            }
        
        # Single year as string: "2020"
        y = _yr(year)
        return {'start_year': y, 'end_year': y, 'year_list': None}

    # Anything else (a numpy integer, a float): a 4-digit year or an error.
    y = _yr(year)
    return {'start_year': y, 'end_year': y, 'year_list': None}


_DATAFLOW_URL = "https://sdmx.data.unicef.org/ws/public/sdmxapi/rest/dataflow/UNICEF/{}/latest"


def _check_dataflow_exists(dataflow) -> None:
    """Raise SDMXNotFoundError for a dataflow the UNICEF warehouse does not
    have, as R (unicef_not_found) and Stata (r(677)) do. It used to be
    ignored: the fallbacks ran and returned another dataflow's data.

    A dataflow with a schema shipped with the package exists. For any other,
    one request to the dataflow endpoint: 404 is the error; anything else (a
    dataflow added since the schemas were synced, no network) lets the call
    go on as before.
    """
    import requests

    flows = [dataflow] if isinstance(dataflow, str) else list(dataflow or [])
    shipped = Path(__file__).parent / "metadata" / "current" / "dataflows"
    for flow in flows:
        flow = str(flow).strip().upper()
        if not flow or (shipped / f"{flow}.yaml").exists():
            continue
        url = _DATAFLOW_URL.format(flow)
        try:
            status = requests.get(url, timeout=30).status_code
        except Exception:  # no network: the request itself will say so
            continue
        if status == 404:
            raise SDMXNotFoundError(
                f"Not Found (404): Dataflow '{flow}' does not exist. "
                f"List the dataflows with list_dataflows().",
                dataflow=flow,
                last_url=url,
            )


# The columns that identify a series for circa, latest and mrv, besides iso3:
# the dimensions, as Stata's _unicef_circa_key. A list of what to keep, not of
# what to leave out: the attribute columns differ by dataflow and by
# observation.
_CIRCA_KEY = (
    "indicator", "sex", "age", "wealth_quintile", "residence",
    "maternal_edu_lvl", "disability_status", "education_level",
    "ethnic_group", "head_of_house", "reporting_lvl", "freq_coll",
    "geo_type", "unit",
)

# Dimensions that are not part of a series key: the country and time have
# their own columns, the indicator is in _CIRCA_KEY.
_NOT_SERIES_DIMS = {"ref_area", "country", "indicator", "time_period"}

_series_schema_manager = None


def _dataflow_dimensions(flows) -> List[str]:
    """The dimensions of the dataflows that served the data, lower case.

    sub_domain, sch_type and the like, which _CIRCA_KEY does not name: with
    nofilter, or any other value than _T, they tell one series from another
    (#274). Empty when no schema is shipped.
    """
    global _series_schema_manager
    dims: List[str] = []
    if not flows:
        return dims
    try:
        if _series_schema_manager is None:
            from unicefdata.metadata_manager import MetadataManager
            _series_schema_manager = MetadataManager()
        for flow in flows:
            schema = _series_schema_manager.get_schema(flow) or {}
            for dim in schema.get("dimensions", []):
                dim_id = dim.get("id") if isinstance(dim, dict) else None
                if dim_id and dim_id.lower() not in _NOT_SERIES_DIMS and dim_id.lower() not in dims:
                    dims.append(dim_id.lower())
    except Exception:  # pragma: no cover - a missing schema leaves the fixed list
        return dims
    return dims


def _series_key(df: pd.DataFrame, extra=()) -> List[str]:
    """iso3 and every dimension column of ``df``: what one series shares.

    The same key for circa, latest and mrv, in Python, R and Stata (#274).
    ``extra`` adds the served dataflows' dimensions (_dataflow_dimensions).
    """
    key = ['iso3']
    for col in tuple(_CIRCA_KEY) + tuple(extra):
        if col in df.columns and col not in key:
            key.append(col)
    return key


def _apply_circa(df: pd.DataFrame, target_years: List[int], extra=()) -> pd.DataFrame:
    """
    For each series and target year, keep the observation nearest the target.

    A series is a country and its dimension values, so sex="ALL" keeps the
    nearest year for F, M and _T each (it kept one row per country and
    indicator, whichever sex came first). Rows with no value are not
    candidates. On a tie the earlier year wins, as for nearest_year.
    Different countries may have different years in the result. The same
    rule in R (apply_circa) and Stata (_unicef_circa_key).

    Args:
        df: DataFrame with iso3, period, value columns
        target_years: List of target years to match
        extra: dimensions of the served dataflows (_dataflow_dimensions)

    Returns:
        DataFrame with one observation per series per target year, and a
        target_year column (an observation nearest two targets appears once)
    """
    if 'period' not in df.columns or 'iso3' not in df.columns:
        return df

    if 'value' in df.columns:
        df = df.dropna(subset=['value'])
    if df.empty:
        return df

    key = _series_key(df, extra)
    picks = []
    for target in target_years:
        # Nearest first, the earlier year on a tie; a stable sort keeps the
        # rest in their order. dropna=False: a series with no value in some
        # dimension (a mixed-dimension frame) is still a series.
        ranked = (
            df.assign(_dist=(df['period'] - target).abs())
            .sort_values(['_dist', 'period'], kind='mergesort')
        )
        nearest = ranked.groupby(key, dropna=False, sort=False).head(1)
        picks.append(nearest.drop(columns='_dist').assign(target_year=target))

    result = pd.concat(picks, ignore_index=True)

    # Remove duplicates if same observation is closest to multiple targets
    result = result.drop_duplicates(subset=[c for c in result.columns if c != 'target_year'])

    return result.reset_index(drop=True)


# =============================================================================
# Dataflow Fallback Logic - Load from Canonical YAML
# =============================================================================

def _load_fallback_sequences() -> Dict[str, List[str]]:
    """
    Load fallback dataflow sequences from canonical YAML file.
    
    Tries multiple locations:
    1. Canonical metadata directory (parent level)
    2. Package metadata directory (if bundled)
    
    Returns:
        Dict mapping indicator prefix to list of dataflows to try
        
    Example:
        {
            'CME': ['CME', 'CME_DF_2021_WQ', 'GLOBAL_DATAFLOW'],
            'ED': ['EDUCATION_UIS_SDG', 'EDUCATION', 'GLOBAL_DATAFLOW'],
            ...
        }
    """
    fallback_file = None
    
    # Try canonical location first (parent of python/metadata/current/)
    canonical_path = Path(__file__).parent.parent.parent / 'metadata/current/_dataflow_fallback_sequences.yaml'
    if canonical_path.exists():
        fallback_file = canonical_path
    
    # Fallback to package bundled version
    if not fallback_file:
        pkg_path = Path(__file__).parent / 'metadata/current/_dataflow_fallback_sequences.yaml'
        if pkg_path.exists():
            fallback_file = pkg_path
    
    # Default fallback if no file found
    if not fallback_file:
        logger.warning("Canonical fallback sequences file not found, using defaults")
        return {
            'ED': ['EDUCATION_UIS_SDG', 'EDUCATION', 'GLOBAL_DATAFLOW'],
            'PT': ['PT', 'PT_CM', 'PT_FGM', 'GLOBAL_DATAFLOW'],
            'PV': ['CHLD_PVTY', 'GLOBAL_DATAFLOW'],
            'NT': ['NUTRITION', 'GLOBAL_DATAFLOW'],
            'DEFAULT': ['GLOBAL_DATAFLOW'],
        }
    
    try:
        with open(fallback_file, 'r', encoding='utf-8') as f:
            data = yaml.safe_load(f)
            
        if 'fallback_sequences' in data:
            return data['fallback_sequences']
        
        logger.warning(f"No 'fallback_sequences' key in {fallback_file}, using defaults")
        return {'DEFAULT': ['GLOBAL_DATAFLOW']}
        
    except Exception as e:
        logger.error(f"Error loading fallback sequences from {fallback_file}: {e}")
        return {'DEFAULT': ['GLOBAL_DATAFLOW']}


def _normalize_dataflows_field(indicators: Dict[str, dict]) -> Dict[str, dict]:
    """Coerce each indicator's ``dataflows`` field to ``list[str]`` (issue #94 / #A1).

    The on-disk metadata YAML stores single-dataflow (tier-1) indicators as a
    bare string (e.g. ``dataflows: EDUCATION_UIS_SDG``) and multi-dataflow ones
    as a list. Without coercion, downstream code that does ``dataflows[0]`` on a
    bare string gets the first *character*. This normaliser guarantees the
    in-memory contract: any indicator carrying a ``dataflows`` value exposes it
    as a list. Tier-2 indicators carry no resolvable dataflows and are left
    untouched. Mutates entries in place and returns the same dict.
    """
    for meta in indicators.values():
        if isinstance(meta, dict) and isinstance(meta.get('dataflows'), str):
            meta['dataflows'] = [meta['dataflows']]
    return indicators


def _load_indicators_metadata() -> Dict[str, dict]:
    """
    Load comprehensive indicators metadata from canonical YAML file.
    
    This provides O(1) direct lookup of the correct dataflow for each indicator,
    matching R's .INDICATORS_METADATA_YAML functionality.
    
    Tries multiple locations (in priority order):
    1. Package bundled metadata (installed package: unicefdata/metadata/current/)
    2. Dev repo: r/inst/metadata/current/
    3. Dev repo: stata/src/_/
    
    Returns:
        Dict mapping indicator code -> {dataflow: str, ...metadata}
        
    Example:
        {
            'COD_ALCOHOL_USE_DISORDERS': {
                'code': 'COD_ALCOHOL_USE_DISORDERS',
                'dataflow': 'CAUSE_OF_DEATH',
                'name': 'Alcohol use disorders',
                ...
            },
            ...
        }
    """
    import os
    
    candidates = []
    
    # Get the repository root (parent of python/)
    # python/unicefdata/core.py -> python/ -> repo_root/
    repo_root = Path(__file__).parent.parent.parent

    # Priority 1: Python package bundled metadata (installed package location)
    # Path(__file__).parent = python/unicefdata/
    pkg_meta = Path(__file__).parent / 'metadata' / 'current' / '_unicefdata_indicators_metadata.yaml'
    if pkg_meta.exists():
        candidates.append(pkg_meta)

    # Priority 2 (dev repo): r/inst/metadata/current/ — canonical cross-language source
    r_meta = repo_root / 'r' / 'inst' / 'metadata' / 'current' / '_unicefdata_indicators_metadata.yaml'
    if r_meta.exists():
        candidates.append(r_meta)

    # Priority 3 (dev repo): stata/src/_/ — Stata-side copy
    stata_path = repo_root / 'stata' / 'src' / '_' / '_unicefdata_indicators_metadata.yaml'
    if stata_path.exists():
        candidates.append(stata_path)
    
    # Try each candidate
    for candidate in candidates:
        try:
            logger.info(f"Attempting to load indicators metadata from: {candidate}")
            with open(candidate, 'r', encoding='utf-8') as f:
                data = yaml.safe_load(f)
                if data and 'indicators' in data:
                    num_indicators = len(data['indicators'])
                    logger.info(f"✅ Loaded comprehensive indicators metadata: {num_indicators} indicators from {candidate.name}")
                    return _normalize_dataflows_field(data['indicators'])
                else:
                    logger.warning(f"⚠️ File exists but has no 'indicators' key: {candidate}")
        except Exception as e:
            logger.warning(f"Error loading {candidate}: {e}. Trying next location...")
    
    # No metadata file found - will fall back to prefix-based logic
    logger.warning("No comprehensive indicators metadata found. Will use prefix-based fallback sequences only.")
    return {}


# The statuses of an indicator that is served but has no rows for the request:
# each comes with a message, given as a warning.
_CLASSIFIED_MISSES = ("country_not_found", "country_unknown",
                      "year_not_found", "year_beyond_range")


def _classify_year_miss(
    avail_years,
    countries=None,
    start_year: Optional[int] = None,
    end_year: Optional[int] = None,
    year_list: Optional[List[int]] = None,
    indicator: Optional[str] = None,
) -> Dict[str, object]:
    """Why a year-filtered result is empty, from the years the data has for
    the requested countries (all countries when none was requested).

    The same rule and words as R (.classify_year_miss) and Stata
    (_unicef_year_miss):

    - ``year_beyond_range``: every requested year is before the first year
      with data or after the last;
    - ``year_not_found``: otherwise (a gap between years with data).

    ``nearest_year`` is the year with data nearest a requested year (the
    earlier on a tie). ``available_years`` are the years with data.
    """
    avail = sorted({int(y) for y in avail_years})
    if isinstance(countries, str):
        countries = [countries]
    where = ", ".join(str(c) for c in (countries or []))
    for_where = f" for {where}" if where else ""
    prefix = f"{indicator}: " if indicator else ""

    if year_list is not None:
        targets = sorted({int(y) for y in year_list})
        lo, hi = targets[0], targets[-1]
        year_desc = ", ".join(str(y) for y in targets)
        query_year = targets

        def dist(y):
            return min(abs(y - t) for t in targets)

        beyond = bool(avail) and all(t < avail[0] or t > avail[-1] for t in targets)
    else:
        lo = int(start_year or end_year)
        hi = int(end_year or start_year)
        year_desc = str(lo) if lo == hi else f"{lo}-{hi}"
        query_year = lo if lo == hi else (lo + hi) // 2

        def dist(y):
            return max(lo - y, y - hi, 0)

        beyond = bool(avail) and (hi < avail[0] or lo > avail[-1])

    nearest = min(avail, key=lambda y: (dist(y), y)) if avail else None
    span = "" if not avail else (
        f"{avail[0]}" if avail[0] == avail[-1] else f"{avail[0]}-{avail[-1]}")
    n = len(avail)
    if beyond:
        status = "year_beyond_range"
        message = (f"{prefix}no data{for_where} in {year_desc}, which is outside "
                   f"the years with data{for_where} ({span}); the nearest is {nearest}.")
    else:
        status = "year_not_found"
        message = (f"{prefix}no data{for_where} in {year_desc}. There is data"
                   f"{for_where} in {n} other {'year' if n == 1 else 'years'} "
                   f"({span}); the nearest is {nearest}.")
    return {
        "query_status": status,
        "query_year": query_year,
        "available_years": avail,
        "nearest_year": nearest,
        "message": message,
    }


# =============================================================================
# RDM enrichment registry (Phase 2 — docs/RDM_INTEGRATION_PLAN.md)
# =============================================================================

# add_metadata options resolved from the RDM-enriched indicator registry
# (_unicefdata_indicators.yaml). Option name -> (output column, registry key).
RDM_METADATA_OPTIONS = {
    'definition': ('definition', 'definition'),
    'sector': ('sector', 'sector'),
    'domain': ('domain', 'domain'),
    'custodian': ('custodian', 'custodian'),
    'data_sources': ('data_sources', 'data_sources'),
    'sdg': ('is_sdg', 'is_sdg'),
    'unit': ('unit', 'unit'),
}

# Convenience group: add_metadata="rdm" (or a list containing "rdm")
RDM_METADATA_GROUP = ['definition', 'sector', 'domain', 'custodian', 'data_sources']

# Fields copied into df.attrs['rdm_metadata'] per queried indicator when the
# default-on rdm_metadata=True is in effect (docs/RDM_INTEGRATION_PLAN.md,
# decision #3: display/attrs enrichment on by default; columns stay opt-in).
RDM_ATTRS_FIELDS = (
    'definition', 'sector', 'domain', 'custodian',
    'data_sources', 'sdg_target', 'is_sdg',
    'sp_indicator', 'is_countdown2030', 'is_unicef_custodian',
    'rationale', 'concepts', 'computation_method', 'limitations',
)

# The long-form subset of RDM_ATTRS_FIELDS lives in the details sibling file
# (_unicefdata_indicator_details.yaml), not the main registry — sourced
# lazily via _get_indicator_details(). Values keep their two-char '\n\n'
# paragraph separators (see internal/RDM_INTEGRATION_ROADMAP.md, pass 2).
RDM_ATTRS_DETAIL_FIELDS = (
    'rationale', 'concepts', 'computation_method', 'limitations',
)

# Lazy module-level caches for the enriched registry and the long-form
# details sibling file. None = not loaded yet; reset via clear_cache().
_RDM_REGISTRY: Optional[Dict[str, dict]] = None
_INDICATOR_DETAILS: Optional[Dict[str, dict]] = None
# Reference-only RDM records (no SDMX data) - the third store the card reads.
_RDM_REFERENCE_ONLY: Optional[Dict[str, dict]] = None

# ``_metadata:`` provenance headers of the enrichment YAMLs, captured by
# _load_enrichment_yaml() on load (no second file read) and keyed by file name.
# Consumed by the indicator card's provenance block; reset via clear_cache().
_ENRICHMENT_HEADERS: Dict[str, dict] = {}


def _find_enrichment_file(filename: str) -> Optional[Path]:
    """Return the first existing copy of ``filename`` among the metadata dirs.

    Same search order the package already uses for the enriched registry
    (see ``UNICEFSDMXClient._load_indicators_metadata_for_enrichment``):

    1. Package-bundled: ``unicefdata/metadata/current/``
    2. Dev repo root: ``metadata/current/``
    3. Stata-side copy: ``stata/src/_/``
    """
    repo_root = Path(__file__).parent.parent.parent
    candidates = [
        Path(__file__).parent / 'metadata' / 'current' / filename,
        repo_root / 'metadata' / 'current' / filename,
        repo_root / 'stata' / 'src' / '_' / filename,
    ]
    for candidate in candidates:
        if candidate.exists():
            return candidate
    return None


def _load_enrichment_yaml(filename: str) -> Dict[str, dict]:
    """Load the ``indicators:`` mapping from an enrichment YAML file.

    Best-effort: returns ``{}`` when the file is missing or unreadable —
    enrichment must degrade gracefully, never error.
    """
    path = _find_enrichment_file(filename)
    if path is None:
        logger.debug(f"Enrichment file not found: {filename}")
        return {}
    try:
        with open(path, 'r', encoding='utf-8') as f:
            data = yaml.safe_load(f)
        if data and 'indicators' in data:
            header = data.get('_metadata')
            if isinstance(header, dict):
                _ENRICHMENT_HEADERS[filename] = header
            return data['indicators']
        logger.debug(f"No 'indicators' key in {path}")
    except Exception as e:
        logger.debug(f"Error loading {path}: {e}")
    return {}


def _get_rdm_registry() -> Dict[str, dict]:
    """RDM-enriched indicator registry (``_unicefdata_indicators.yaml``), cached."""
    global _RDM_REGISTRY
    if _RDM_REGISTRY is None:
        _RDM_REGISTRY = _load_enrichment_yaml('_unicefdata_indicators.yaml')
    return _RDM_REGISTRY


def _get_indicator_details() -> Dict[str, dict]:
    """Long-form RDM texts (``_unicefdata_indicator_details.yaml``), lazy + cached."""
    global _INDICATOR_DETAILS
    if _INDICATOR_DETAILS is None:
        _INDICATOR_DETAILS = _load_enrichment_yaml('_unicefdata_indicator_details.yaml')
    return _INDICATOR_DETAILS


def _get_rdm_reference_only() -> Dict[str, dict]:
    """Reference-only RDM records (``_unicefdata_rdm_reference_only.yaml``).

    Indicators that have RDM reference metadata but **no SDMX data**: they are
    unpublished in RDM, so they never reach the GLOBAL_DATAFLOW codelist the
    registry is built from, yet published indicators list them as related.
    Shipping them lets ``info()`` resolve every link the package renders
    instead of erroring (roadmap pass 3d, item 1). Each entry carries
    ``has_sdmx: false`` and fuses the short and long-form fields, because these
    codes have neither a registry row nor a details-file sibling.

    Lazy + cached; ``{}`` when the file is unavailable (older metadata vintage).
    """
    global _RDM_REFERENCE_ONLY
    if _RDM_REFERENCE_ONLY is None:
        _RDM_REFERENCE_ONLY = _load_enrichment_yaml(
            '_unicefdata_rdm_reference_only.yaml'
        )
    return _RDM_REFERENCE_ONLY


def _get_enrichment_header(filename: str = '_unicefdata_indicators.yaml') -> Dict[str, Any]:
    """Return the ``_metadata:`` provenance header of an enrichment YAML.

    Captured while the file's ``indicators:`` mapping is loaded (no extra read)
    and served from the same lazy cache, so this never triggers a reload of its
    own. Returns ``{}`` when the file is unavailable or has no header — e.g.
    when the registry cache has been substituted in tests.
    """
    if filename == '_unicefdata_indicators.yaml':
        _get_rdm_registry()
    elif filename == '_unicefdata_indicator_details.yaml':
        _get_indicator_details()
    return _ENRICHMENT_HEADERS.get(filename, {})


def _build_rdm_attrs(codes) -> Dict[str, dict]:
    """Build the ``df.attrs['rdm_metadata']`` payload for queried codes.

    Returns ``{code: {field: value, ...}, ...}`` restricted to
    ``RDM_ATTRS_FIELDS``. Short fields come from the main registry; the
    long-form ``RDM_ATTRS_DETAIL_FIELDS`` (rationale, concepts,
    computation_method, limitations) come from the details sibling file,
    lazily loaded on the first matched code and cached
    (``_get_indicator_details``) — their values keep the ``'\\n\\n'``
    paragraph separators. Graceful by construction — never an error:

    - codes without an RDM record (about 25% of the registry, e.g. ``COD_*``
      cause-of-death series) are simply omitted;
    - within a matched record, absent/None fields are dropped, so sparse
      records yield sparse entries;
    - a record whose fields are all absent contributes no entry at all.
    """
    registry = _get_rdm_registry()
    details: Optional[Dict[str, dict]] = None  # loaded lazily on first match
    payload: Dict[str, dict] = {}
    for code in codes:
        code = str(code).strip()
        record = registry.get(code)
        if not isinstance(record, dict):
            continue
        if details is None:
            details = _get_indicator_details()
        detail = details.get(code)
        if not isinstance(detail, dict):
            detail = {}
        entry: Dict[str, Any] = {}
        for field in RDM_ATTRS_FIELDS:
            value = record.get(field)
            if value is None and field in RDM_ATTRS_DETAIL_FIELDS:
                value = detail.get(field)
            if value is not None:
                entry[field] = value
        if entry:
            payload[code] = entry
    return payload


# =============================================================================
# The summary printed after a download - the same as Stata's
# =============================================================================
# A header (indicator, dataflow, name, description, observations, where to find
# the full metadata), then for each indicator with an RDM record its reference
# metadata: definition, sector, SDG target, custodian, sources, the first
# paragraph of why it matters, concepts, computation method and limitations
# (every paragraph with fullmetadata=True), and links to the full record.
# nometadata=True prints a brief header and no RDM block; rdm_metadata=False
# drops the RDM block only (Stata: nometadata, noRDMmeta, fullmetadata).

_RULE = "-" * 70
_RDM_SECTIONS = (
    ("Why it matters", "rationale"),
    ("Concepts", "concepts"),
    ("Computation method", "computation_method"),
    ("Limitations", "limitations"),
)


def _rdm_text(value) -> str:
    """A registry value as text; '' for None, NaN and 'None'."""
    if value is None:
        return ""
    text = str(value).strip()
    return "" if text in ("", "None", "nan") else text


def _wrap(text: str, first: str, rest: str, width: int = 78) -> List[str]:
    return textwrap.wrap(" ".join(text.split()), width=width,
                         initial_indent=first, subsequent_indent=rest) or [first.rstrip()]


def _paragraphs(text: str) -> List[str]:
    return [p.strip() for p in re.split(r"\n\s*\n", text) if p.strip()]


def _download_summary_lines(
    result: pd.DataFrame,
    indicators: List[str],
    dataflows: List[str],
    nometadata: bool = False,
    rdm_display: bool = True,
    fullmetadata: bool = False,
) -> List[str]:
    """The lines unicefData() prints after a download (see the note above)."""
    flow = ", ".join(dataflows) if dataflows else "?"
    n_obs = len(result)
    lines: List[str] = []
    registry = _get_rdm_registry() or {}
    single = len(indicators) == 1 and indicators[0].upper() != "ALL"
    if single:
        code = indicators[0]
        rec = registry.get(code) or {}
        tip = f'info("{code}")'
        if nometadata:
            lines += [_RULE, f"Indicator: {code} (Dataflow: {flow})", f"Observations: {n_obs}",
                      _RULE, f"  Use {tip} for detailed metadata", _RULE]
        else:
            name = _rdm_text(rec.get("name"))
            if not name and "indicator_name" in result.columns and n_obs:
                name = _rdm_text(result["indicator_name"].iloc[0])
            lines += [_RULE, f" Indicator: {code}  |  Dataflow: {flow}", _RULE,
                      f" Name:         {name}"]
            desc = _rdm_text(rec.get("description"))
            if desc:
                lines += _wrap(desc, " Description:  ", " " * 15)
            lines += [f" Observations: {n_obs}", _RULE,
                      f" Tip: {tip} for full metadata, API query, and disaggregation codes",
                      _RULE]
    else:
        what = (f"Retrieved {len(indicators)} indicators from dataflow {flow}"
                if len(indicators) > 1 else f"Retrieved data from dataflow: {flow}")
        lines += [_RULE, what, _RULE, f" Observations: {n_obs}", _RULE]

    if nometadata or not rdm_display or any(i.upper() == "ALL" for i in indicators):
        return lines

    # The RDM block, for each queried indicator present in the data
    present = indicators
    if "indicator" in result.columns:
        served = {str(c).upper() for c in result["indicator"].dropna().unique()}
        present = [i for i in indicators if i.upper() in served]
    details = None
    for code in present:
        rec = registry.get(code) or {}
        if not _rdm_text(rec.get("rdm_id")):
            continue  # no RDM record: nothing to show (about 25% of codes)
        if details is None:
            details = _get_indicator_details() or {}
        det = details.get(code) or {}
        lines += ["", f"  RDM Reference Metadata: {code}"]
        definition = _rdm_text(rec.get("definition"))
        if definition:
            definition = " ".join(definition.split())
            if len(definition) > 160:
                definition = definition[:157] + "..."
            lines += _wrap(definition, "    ", "      ")
        tax = [t for t in (_rdm_text(rec.get("sector")), _rdm_text(rec.get("domain")),
                           _rdm_text(rec.get("subdomain"))) if t]
        tax = list(dict.fromkeys(tax))
        if tax:
            lines.append(f"    Sector:    {' > '.join(tax)}")
        is_sdg = _rdm_text(rec.get("is_sdg")).lower()
        target = _rdm_text(rec.get("sdg_target"))
        if is_sdg or target:
            sdg = {"true": "yes", "false": "no"}.get(is_sdg, is_sdg)
            if target:
                sdg = (sdg + "  " if sdg else "") + f"(target {target})"
            lines.append(f"    SDG:       {sdg}")
        for label, key in (("Custodian:", "custodian"), ("Sources:", "data_sources")):
            val = _rdm_text(rec.get(key))
            if val:
                lines += _wrap(val, f"    {label:<11}", " " * 15)
        for label, key in _RDM_SECTIONS:
            text = _rdm_text(rec.get(key)) or _rdm_text(det.get(key))
            paras = _paragraphs(text) if text else []
            if not paras:
                continue
            shown = paras if fullmetadata else paras[:1]
            note = "" if fullmetadata or len(paras) == 1 else \
                f" (paragraph 1 of {len(paras)} - fullmetadata=True for all)"
            lines.append(f"    {label}{note}")
            for i, para in enumerate(shown):
                if i:
                    lines.append("")
                lines += _wrap(para, "      ", "      ")
        lines.append(f'    Tip: describe_indicator("{code}") for the full RDM record')
        lines.append(f"    RDM record: https://rdmapi.unicef.org/api/indicators/{code}")
    return lines


# The fields describe_indicator() prints, in order, with their labels: the
# same as R's unicefDescribe().
_DESCRIBE_FIELDS = (
    ("name", "Name"), ("dataflow", "Dataflow"), ("rdm_id", "RDM id"),
    ("rdm_code", "RDM code"), ("definition", "Definition"),
    ("numerator", "Numerator"), ("denominator", "Denominator"),
    ("aggregation_method", "Aggregation method"), ("sector", "Sector"),
    ("domain", "Domain"), ("subdomain", "Subdomain"),
    ("indicator_type", "Type"), ("sdg_target", "SDG target"),
    ("sp_indicator", "SP indicator"), ("custodian", "Custodian"),
    ("co_custodians", "Co-custodians"), ("data_sources", "Data sources"),
    ("tags", "Tags"), ("related_indicators", "Related indicators"),
    ("rationale", "Rationale"), ("concepts", "Concepts"),
    ("limitations", "Limitations"), ("computation_method", "Computation method"),
    ("sdg_progress_methodology", "SDG progress methodology"),
)
_DESCRIBE_FLAGS = ("is_sdg", "is_sowc", "is_covid", "is_emergency",
                   "is_countdown2030", "is_unicef_custodian")


def _print_describe(code: str, record: dict) -> None:
    """Print the record as R's unicefDescribe(verbose = TRUE) does."""
    if record.get("message"):
        print(record["message"])
    if len(record) <= 2 and "name" not in record:
        return
    rule = "=" * 78
    print("")
    print(rule)
    print(f"  {record.get('code', code)}")
    print(rule)
    for key, label in _DESCRIBE_FIELDS:
        val = record.get(key)
        if val is None or (isinstance(val, float) and val != val):
            continue
        if isinstance(val, (list, tuple)):
            val = ", ".join(str(v) for v in val)
        val = str(val)
        if not val.strip():
            continue
        print(f"  {label + ':':<24} {val}")
    flags = [f for f in _DESCRIBE_FLAGS if record.get(f) is True]
    if flags:
        print(f"  {'Classifications:':<24} {', '.join(flags)}")
    print(rule)
    print("")


def describe_indicator(
    code: str,
    save: Optional[Union[str, Path]] = None,
    generated_at: Optional[str] = None,
    format: Optional[str] = None,
    verbose: bool = True,
) -> dict:
    """Return the full reference record for an indicator, offline.

    Thin flat view over :func:`unicefdata.indicator_card.get_indicator_card` —
    the card is the single assembled source (identity, reference, long-form,
    taxonomy, classification, related, dims, links, provenance) and this
    function keeps ``describe_indicator``'s historical flat shape: the short
    record from the RDM-enriched registry (``_unicefdata_indicators.yaml``)
    merged with the long-form texts from the sibling
    ``_unicefdata_indicator_details.yaml`` (definition, rationale, concepts,
    limitations, computation method, SDG progress methodology), long text
    overriding its truncated short-record counterpart. The flat-key → card-key
    mapping is documented on
    :func:`unicefdata.indicator_card.card_to_describe`.

    Both files ship with the package — no API call is made (Phase 3 of
    ``docs/RDM_INTEGRATION_PLAN.md`` may add an opt-in ``live`` mode).

    Args:
        code: UNICEF indicator code (an RDM helix code, e.g. "CME_MRY0T4").
            Whitespace is stripped; the lookup folds case and resolves to the
            code as the store spells it (``"cme_mry0t4"`` and
            ``"trgt_2030_pv_chld_allpop_natpovl"`` both resolve).
        save: Optional path. When given, the **full card** (all sections,
            paragraphs preserved, provenance block) is also written there as a
            standalone single-indicator file — **YAML or JSON, chosen by the
            extension**: ``card.yaml`` writes YAML, ``card.json`` writes JSON,
            and both carry identical keys and values. See
            :func:`unicefdata.indicator_card.card_export`. Saving an **unknown**
            code raises ``KeyError`` and writes nothing (R ``stop()``s, Stata
            exits 111): a ``found: false`` document is not a card.
        generated_at: Optional ISO-8601 timestamp stamped into the exported
            file's ``_metadata`` block. Never auto-filled, so exports stay
            byte-reproducible.
        verbose: If True (the default), print the record - name, definition,
            sector, SDG target, custodian, sources, rationale, concepts,
            limitations, computation method - as R's ``unicefDescribe()``
            and Stata's ``unicefdata describe`` do. False returns the dict
            silently (the behaviour before 3.0.0; the tip printed after a
            download points here, and it printed nothing).
        format: ``"yaml"`` or ``"json"``, overriding what ``save``'s extension
            implies. Unknown values raise ``ValueError`` rather than falling
            back silently.

    Returns:
        dict with at least ``code``. For RDM-matched indicators: the merged
        short + long-form record (``name``, ``definition``, ``sector``,
        ``custodian``, ``is_sdg``, ``rationale``, ...). For codes without an
        RDM record (about 25% of the registry, e.g. ``COD_*`` series) or
        unknown codes: any available registry fields plus a human-readable
        ``message`` key — never an exception. ``save=`` on an unknown code is
        the one exception, and it raises ``KeyError`` before writing anything.

    Examples:
        >>> info = describe_indicator("CME_MRY0T4")
        >>> info['name']
        'Under-five mortality rate'
        >>> 'rationale' in info
        True
        >>> describe_indicator("COD_DENGUE")['message']
        "No RDM reference metadata for indicator 'COD_DENGUE'. ..."
        >>> describe_indicator("CME_MRY0T4", save="card.yaml")['code']
        'CME_MRY0T4'
        >>> describe_indicator("CME_MRY0T4", save="card.json")['code']
        'CME_MRY0T4'
    """
    from unicefdata.indicator_card import (
        card_to_describe,
        card_export,
        get_indicator_card,
    )

    card = get_indicator_card(code)
    if save is not None:
        card_export(card, save, generated_at=generated_at, format=format)
    record = card_to_describe(card)
    if verbose:
        _print_describe(code, record)
    return record


# Load fallback sequences and indicators metadata at module initialization
FALLBACK_SEQUENCES = _load_fallback_sequences()
INDICATORS_METADATA = _load_indicators_metadata()

import logging
_logger = logging.getLogger(__name__)

# Global client instance
_client = None


def clear_cache(reload: bool = True, verbose: bool = True) -> list:
    """Clear all in-memory caches across the unicefdata package.

    Resets module-level caches for fallback sequences, indicators metadata,
    the global SDMX client instance, indicator registry cache, and config
    cache. After clearing, the next API call will reload all metadata from
    YAML files (or fetch fresh from the API if file cache is stale).

    Args:
        reload: If True (default), immediately reload YAML-based caches
            (fallback sequences, indicators metadata). If False, caches
            are cleared but not reloaded until next use.
        verbose: If True (default), print what was cleared.

    Returns:
        List of cleared cache names.
    """
    global FALLBACK_SEQUENCES, INDICATORS_METADATA, _client
    global _RDM_REGISTRY, _INDICATOR_DETAILS, _RDM_REFERENCE_ONLY

    cleared = []

    # 1. Fallback sequences (core.py module-level)
    FALLBACK_SEQUENCES = {} if not reload else _load_fallback_sequences()
    cleared.append("fallback_sequences")

    # 2. Indicators metadata (core.py module-level)
    INDICATORS_METADATA = {} if not reload else _load_indicators_metadata()
    cleared.append("indicators_metadata")

    # 2b. RDM enrichment registry + long-form details (lazy; reloaded on next use),
    #     their provenance headers, and the card-store search index built on top.
    _RDM_REGISTRY = None
    _INDICATOR_DETAILS = None
    _RDM_REFERENCE_ONLY = None
    _ENRICHMENT_HEADERS.clear()
    try:
        from unicefdata.indicator_card import (
            clear_code_index,
            clear_search_index,
        )
        clear_search_index()
        clear_code_index()
    except ImportError:  # pragma: no cover - module always ships
        pass
    cleared.append("rdm_enrichment")

    # 2c. Country-aggregates store (country_aggregates.py; lazy reload on next use)
    try:
        from unicefdata.aggregates import clear_country_aggregates_cache
        clear_country_aggregates_cache()
    except ImportError:  # pragma: no cover - module always ships
        pass
    cleared.append("country_aggregates")

    # 3. Global client instance (core.py)
    _client = None
    cleared.append("sdmx_client")

    # 4. Indicator registry cache (indicator_registry.py)
    from unicefdata import indicator_registry
    indicator_registry._indicator_cache = None
    indicator_registry._cache_loaded = False
    cleared.append("indicator_registry")

    # 5. Config cache (config_loader.py)
    try:
        from unicefdata.config_loader import clear_config_cache
        clear_config_cache()
        cleared.append("config_cache")
    except ImportError:
        pass

    # 6. Per-process 404-warning dedupe set (schema_sync.py, issue #91)
    try:
        from unicefdata.schema_sync import clear_404_cache
        clear_404_cache()
        cleared.append("schema_404_warnings")
    except ImportError:
        pass

    if verbose:
        msg = f"Cleared {len(cleared)} caches: {', '.join(cleared)}"
        if reload:
            msg += " (YAML caches reloaded)"
        print(msg)

    return cleared


def _fetch_indicator_with_fallback(
    client: UNICEFSDMXClient,
    indicator_code: str,
    dataflow: str,
    countries: Optional[List[str]] = None,
    start_year: Optional[int] = None,
    end_year: Optional[int] = None,
    sex: Optional[Union[str, List[str]]] = "_T",
    age: Optional[Union[str, List[str]]] = None,
    dim_filters: Optional[Dict[str, Union[str, List[str]]]] = None,
    max_retries: int = 3,
    tidy: bool = True,
    totals: bool = False,
    diagnose: bool = False,
    fallback_dataflows: bool = True,
    cascade_on_empty: bool = False,
) -> pd.DataFrame:
    """
    Fetch indicator data with automatic dataflow fallback on 404 errors.

    The dataflows are tried in the spec's order (``resolver.resolve_dataflows``):
    an explicit dataflow, the indicator's dataflows in the shipped metadata,
    its prefix's fallback sequence, then GLOBAL_DATAFLOW.
    
    If the initial dataflow returns a 404 (Not Found), this function will
    automatically try alternative dataflows. This handles cases where the
    UNICEF API metadata reports an indicator in one dataflow but the data
    actually exists in another.
    
    Args:
        client: UNICEFSDMXClient instance
        indicator_code: UNICEF indicator code
        dataflow: An explicit dataflow, tried first; None for the resolved order
        countries: List of ISO3 country codes
        start_year: Starting year
        end_year: Ending year
        sex: Sex disaggregation
        max_retries: Number of retries per dataflow
        tidy: Whether to return cleaned data
        
    Returns:
        DataFrame with indicator data, or empty DataFrame if all attempts fail
    """
    # The dataflows to try, in the spec's order (`resolver`; one rule in
    # Python, R and Stata, checked against tests/fixtures/resolver_sequences.csv):
    # an explicit dataflow first, then the indicator's dataflows from the
    # shipped metadata, then its prefix's sequence (else DEFAULT), then
    # GLOBAL_DATAFLOW unless already listed; one only with fallback_dataflows=False
    # (#91). Until 3.1.0 an explicit dataflow went second, the prefix of a
    # code without `_` was its first two characters, and unicefData passed
    # the first indicator's dataflow in for every indicator.
    dataflows_to_try = resolve_dataflows(
        indicator_code, dataflow=dataflow, fallback=fallback_dataflows,
        metadata=INDICATORS_METADATA, sequences=FALLBACK_SEQUENCES,
    )
    _logger.debug(f"Dataflows to try for {indicator_code}: {dataflows_to_try}")

    # ==========================================================================
    # TIER 3: Try all dataflows in sequence until success
    # ==========================================================================
    last_error = None
    country_miss = None  # an empty frame marked country_not_found, if any
    # An empty frame from a dataflow that has the indicator but not in the
    # requested years: returned only if no later dataflow has those years.
    year_miss = None

    def _without_years(df_attempt):
        # Fetch df_attempt again without the years and keep them here. Used
        # when the year-filtered request answered 404, and when rows came
        # back only for other countries. Returns the rows in the years, or an
        # empty frame that says why: the years (year_not_found /
        # year_beyond_range, from the requested countries' own years) or the
        # countries (country_not_found: no data in any year). As in R and
        # Stata. (4 Dec 2026: all three said "country_not_found" for
        # NT_ANT_HAZ_NE2, BGD, 2023, and BGD has data to 2022.)
        full = client.fetch_indicator(
            indicator_code=indicator_code,
            countries=countries,
            start_year=None,
            end_year=None,
            dataflow=df_attempt,
            sex_disaggregation=sex,
            age_filter=age,
            dim_filters=dim_filters,
            totals=totals,
            max_retries=1,
            return_raw=not tidy,
        )
        if full.empty and len(full.columns) == 0:
            # fetch_indicator returns a bare empty frame, with no columns,
            # when every attempt failed (a 5xx, a connection error, a reply
            # it could not parse). That is not evidence of "no data in any
            # year". (#203 review.)
            raise SDMXServerError(
                f"Fetching '{indicator_code}' from '{df_attempt}' again without "
                f"the years failed (server or connection error), so which years "
                f"have data could not be checked. Try again later."
            )
        if full.empty:
            return full
        period_col = 'period' if 'period' in full.columns else 'TIME_PERIOD'
        if period_col not in full.columns:
            return full
        years = pd.to_numeric(full[period_col].astype(str).str.slice(0, 4), errors="coerce")
        mask = pd.Series(True, index=full.index)
        if start_year:
            mask &= years >= start_year
        if end_year:
            mask &= years <= end_year
        out = full[mask].copy()
        out.attrs = dict(full.attrs)
        if out.empty:
            out.attrs.update(_classify_year_miss(
                years.dropna(), countries=countries, start_year=start_year,
                end_year=end_year, indicator=indicator_code))
            out.attrs["query_indicator"] = indicator_code
            out.attrs["query_countries"] = countries or []
        out.attrs["dataflow"] = df_attempt
        return out

    _logger.info(
        f"Will try {len(dataflows_to_try)} dataflows for '{indicator_code}': {dataflows_to_try}"
    )
    
    for df_attempt in dataflows_to_try:
        # Log fallback attempts (matching R's verbose output)
        if df_attempt != dataflows_to_try[0]:
            _logger.info(f"Trying fallback dataflow '{df_attempt}'...")

        try:
            # diagnose=True: fetch WITHOUT year filter, filter client-side.
            #   Avoids SDMX API 404 quirk on survey dataflows and enables
            #   query_status classification (available_years, nearest_year).
            # diagnose=False: pass year filters to the API (server-side).
            #   Faster — downloads only matching data, but no diagnostics.
            fetch_start = start_year if not diagnose else None
            fetch_end = end_year if not diagnose else None
            df = client.fetch_indicator(
                indicator_code=indicator_code,
                countries=countries,
                start_year=fetch_start,
                end_year=fetch_end,
                dataflow=df_attempt,
                sex_disaggregation=sex,
                age_filter=age,
                dim_filters=dim_filters,
                totals=totals,
                max_retries=max_retries,
                return_raw=not tidy,
            )

            if df.empty and df.attrs.get("query_status") == "filtered_to_empty":
                # The dataflow has the indicator; the caller's disaggregation
                # selection matched none of it. Another dataflow would not
                # change that, and walking the cascade ended in a misleading
                # "indicator not found" (pinned until 3 Dec 2026 as a known
                # rough edge in test_age_parameter.py).
                _logger.info(df.attrs.get("message", ""))
                return df

            if df.empty and not diagnose and df.attrs.get("query_status") == "country_not_found":
                # The dataflow serves the indicator, not for these countries.
                # Another dataflow may serve them, so the walk goes on as for
                # any empty result; if none does, this frame is the answer.
                # Before 3.0.0 the walk ended in the fallbacks' 404s and
                # raised "Indicator ... not found" for an unknown country.
                if start_year or end_year:
                    # Rows came back for other countries in the years: the
                    # requested ones may have data in other years. Only a 404
                    # is caught: a timeout or server error is not evidence of
                    # "no data in any year". (#203 review.)
                    try:
                        again = _without_years(df_attempt)
                    except SDMXNotFoundError:
                        again = None
                    if again is not None:
                        status = again.attrs.get("query_status")
                        if not again.empty or status == "filtered_to_empty":
                            return again
                        if status in ("year_not_found", "year_beyond_range"):
                            # Not in these years here: a fallback dataflow may
                            # have them, as after a 404 below. (#203 review.)
                            if year_miss is None:
                                year_miss = again
                            continue
                        if status == "country_not_found":
                            df = again
                country_miss = df
                if (start_year or end_year) and not cascade_on_empty:
                    return df
                continue

            if df.empty and not diagnose:
                # Without diagnose: empty result, no classification.
                if not (start_year or end_year):
                    # No year filter — true empty. Try next dataflow.
                    continue
                if cascade_on_empty:
                    # Caller opted into walking the cascade even with a year /
                    # country filter set. The right call for indicators whose
                    # INDICATORS_METADATA declares multiple dataflows (~48% of
                    # the registry) — the same code lives in a topic-specific
                    # dataflow AND in GLOBAL_DATAFLOW with different (country,
                    # year) coverage profiles. Closes the deferred gap in
                    # issue #91's resolution.
                    continue
                # Default: trust the server-side empty and short-circuit.
                # Preserves the v2.4.x latency-protection design from issue #91
                # — single-dataflow indicators don't walk a 5-7 step cascade
                # for legitimate empties. Documented gap for multi-dataflow
                # indicators; caller opts in via cascade_on_empty=True.
                return pd.DataFrame()

            if df.empty and diagnose:
                # With diagnose: classify why the result is empty.
                empty = pd.DataFrame()
                all_countries = set()
                try:
                    df_probe = client.fetch_indicator(
                        indicator_code=indicator_code,
                        countries=None,
                        start_year=None,
                        end_year=None,
                        dataflow=df_attempt,
                        sex_disaggregation=sex,
                        age_filter=age,
                        max_retries=1,
                        return_raw=True,
                    )
                    if not df_probe.empty:
                        ref_col = 'REF_AREA' if 'REF_AREA' in df_probe.columns else 'iso3'
                        if ref_col in df_probe.columns:
                            all_countries = set(df_probe[ref_col].unique())
                except Exception:
                    pass

                # Common attrs for all empty statuses
                empty.attrs["query_indicator"] = indicator_code
                empty.attrs["query_countries"] = countries or []
                if start_year or end_year:
                    empty.attrs["query_year"] = start_year or end_year

                if all_countries:
                    sample = sorted(all_countries)[:20]
                    empty.attrs["query_status"] = "country_not_found"
                    empty.attrs["available_countries"] = sample
                    empty.attrs["message"] = _empty_message(
                        "country_not_found", indicator_code, countries)
                    _logger.info(empty.attrs["message"])
                else:
                    empty.attrs["query_status"] = "indicator_not_found"
                    empty.attrs["message"] = (
                        f"Indicator '{indicator_code}' returned no data from "
                        f"dataflow '{df_attempt}'."
                    )
                return empty

            # diagnose=True: apply year filter client-side
            if diagnose and (start_year or end_year):
                period_col = 'period' if 'period' in df.columns else 'TIME_PERIOD'
                if period_col in df.columns:
                    df_pre_filter = df.copy()

                    years = pd.to_numeric(
                        df[period_col].astype(str).str.slice(0, 4),
                        errors="coerce",
                    )
                    mask = pd.Series(True, index=df.index)
                    if start_year:
                        mask &= years >= start_year
                    if end_year:
                        mask &= years <= end_year
                    df = df[mask]

                    if df.empty:
                        years_pre = pd.to_numeric(
                            df_pre_filter[period_col].astype(str).str.slice(0, 4),
                            errors="coerce",
                        )
                        avail = sorted(years_pre.dropna().unique())
                        avail_years = [int(y) for y in avail]
                        df.attrs.update(
                            _classify_year_miss(
                                avail_years=avail_years,
                                countries=countries,
                                start_year=start_year,
                                end_year=end_year,
                                indicator=indicator_code,
                            )
                        )
                        df.attrs["query_indicator"] = indicator_code
                        df.attrs["query_countries"] = countries or []
                        _logger.info(df.attrs["message"])
                        return df

            if df_attempt != dataflows_to_try[0]:
                _logger.info(
                    f"Successfully fetched '{indicator_code}' using fallback "
                    f"dataflow '{df_attempt}' (primary '{dataflows_to_try[0]}' failed)"
                )
            if diagnose:
                df.attrs["query_status"] = "ok"
            df.attrs["dataflow"] = df_attempt
            return df

        except SDMXNotFoundError as e:
            # diagnose=False with year filters: the SDMX API returns 404 for
            # valid survey-based indicators when the specific country+year has
            # no data. Retry once without year filters before giving up.
            if not diagnose and (start_year or end_year) and fetch_start is not None:
                _logger.info(
                    f"404 with year filter on '{df_attempt}' — retrying without "
                    f"period params (survey dataflow quirk)"
                )
                try:
                    again = _without_years(df_attempt)
                except SDMXNotFoundError:
                    # Fall through to the next dataflow. Other failures
                    # (timeout, server error) propagate. (#203 review.)
                    again = None
                if again is not None:
                    status = again.attrs.get("query_status")
                    if not again.empty or status == "filtered_to_empty":
                        return again
                    if status in ("year_not_found", "year_beyond_range"):
                        # Not in these years here: a fallback dataflow may
                        # have them (as in R, #201 review).
                        if year_miss is None:
                            year_miss = again
                        continue
                    if status == "country_not_found":
                        country_miss = again
                        continue

            last_error = e
            if df_attempt != dataflows_to_try[-1]:
                _logger.debug(
                    f"Dataflow '{df_attempt}' returned 404 for '{indicator_code}', "
                    f"trying next dataflow..."
                )
            continue

        except Exception as e:
            # For non-404 errors, don't try alternatives (fatal errors)
            _logger.error(f"Error fetching '{indicator_code}': {e}")
            raise

    # A dataflow served the indicator, none in the requested years.
    if year_miss is not None:
        return year_miss

    # A dataflow served the indicator, none for these countries.
    if country_miss is not None:
        return country_miss

    # The server answers 404 for an indicator it does not have: an error, as
    # in R (an error of class unicef_not_found) and Stata (r(677)). Dataflows
    # that answered with no rows (a year with no data) give an empty frame.
    empty = pd.DataFrame()
    tried_str = ", ".join(dataflows_to_try)
    error_msg = (
        f"Not Found (404): Indicator '{indicator_code}' not found in any dataflow.\n"
        f"  Tried dataflows: {tried_str}\n"
        f"  Browse available indicators at: https://data.unicef.org/"
    )
    empty.attrs["query_status"] = "indicator_not_found"
    empty.attrs["query_indicator"] = indicator_code
    empty.attrs["message"] = error_msg
    _logger.error(error_msg)

    if last_error:
        raise SDMXNotFoundError(
            error_msg,
            code=indicator_code,
            # The primary dataflow actually attempted is the first in the
            # (metadata-first) cascade, which may differ from the requested
            # `dataflow` arg — report what was tried first (Copilot #105).
            dataflow=(dataflows_to_try[0] if dataflows_to_try else dataflow),
            tried_fallbacks=dataflows_to_try,
            last_url=getattr(client, "_last_url", None),
        ) from last_error

    return empty


def _fetch_with_fallback(
    indicators: List[str],
    dataflow: str,
    countries: Optional[List[str]] = None,
    start_year: Optional[int] = None,
    end_year: Optional[int] = None,
    sex: Optional[Union[str, List[str]]] = "_T",
    age: Optional[Union[str, List[str]]] = None,
    dim_filters: Optional[Dict[str, Union[str, List[str]]]] = None,
    max_retries: int = 3,
    tidy: bool = True,
    totals: bool = False,
    diagnose: bool = False,
    fallback_dataflows: bool = True,
    cascade_on_empty: bool = False,
) -> pd.DataFrame:
    """
    Fetch multiple indicators using get_sdmx() with fallback logic.

    Iterates over the indicator list, fetches each via _fetch_indicator_with_fallback,
    and applies the dataflow fallback mechanism.
    
    Args:
        indicators: List of indicator codes
        dataflow: Primary dataflow to try
        countries: ISO3 country codes to filter
        start_year: Starting year
        end_year: Ending year
        sex: Sex disaggregation
        max_retries: Number of retries per dataflow
        tidy: Whether to return cleaned data
        
    Returns:
        Combined DataFrame with all indicator data
    """
    global _client
    
    # Lazy initialization of client
    if _client is None:
        _client = UNICEFSDMXClient()
    
    dfs = []
    failed_indicators = {}  # {indicator_code: {status attrs}}
    for ind in indicators:
        df = _fetch_indicator_with_fallback(
            client=_client,
            indicator_code=ind,
            dataflow=dataflow,
            countries=countries,
            start_year=start_year,
            end_year=end_year,
            sex=sex,
            age=age,
            dim_filters=dim_filters,
            max_retries=max_retries,
            tidy=tidy,
            totals=totals,
            diagnose=diagnose,
            fallback_dataflows=fallback_dataflows,
            cascade_on_empty=cascade_on_empty,
        )
        if not df.empty:
            dfs.append(df)
        elif df.attrs.get("query_status"):
            failed_indicators[ind] = df.attrs.copy()

    # With several indicators, why each one with no rows has none (its year
    # or country status), for unicefData() to warn about one by one, whether
    # or not the others have data - as R warns and Stata notes for each. Only
    # the last indicator's reason was given, and only when none had data.
    # (#204 parity cases C15-C18.)
    missing_notes = []
    if len(indicators) > 1:
        missing_notes = [
            attrs["message"] for attrs in failed_indicators.values()
            if attrs.get("message") and attrs.get("query_status") in _CLASSIFIED_MISSES
        ]

    if not dfs:
        # All indicators failed — return the last empty with status
        if failed_indicators:
            last_key = list(failed_indicators.keys())[-1]
            empty = pd.DataFrame()
            empty.attrs.update(failed_indicators[last_key])
            if len(failed_indicators) > 1:
                empty.attrs["failed_indicators"] = failed_indicators
            if missing_notes:
                empty.attrs["missing_notes"] = missing_notes
            return empty
        return pd.DataFrame()

    flows = list(dict.fromkeys(d.attrs.get("dataflow") for d in dfs if d.attrs.get("dataflow")))
    # Read before concat, which keeps attrs only when every frame has the same.
    notes = [d.attrs["defaults_note"] for d in dfs if d.attrs.get("defaults_note")]
    result = pd.concat(dfs, ignore_index=True)
    # The dataflows that served the data (after any fallback), for the
    # summary unicefData() prints.
    result.attrs["dataflows"] = flows
    result.attrs.pop("defaults_note", None)
    if notes:
        # One per indicator; unicefData() issues them as DefaultsAppliedWarning.
        result.attrs["defaults_notes"] = notes
    if missing_notes:
        result.attrs["missing_notes"] = missing_notes
    if failed_indicators:
        if diagnose:
            result.attrs["query_status"] = "partial"
            result.attrs["failed_indicators"] = failed_indicators
    else:
        if diagnose:
            result.attrs["query_status"] = "ok"
    return result


# =============================================================================
# Low-level get_sdmx() function - matching R API
# =============================================================================




# =============================================================================
# Unified unicefData() function - Primary API
# =============================================================================

def unicefData(
    indicator: Union[str, List[str]],
    countries: Optional[List[str]] = None,
    year: Union[int, str, List[int], Tuple[int, int], None] = None,
    dataflow: Optional[str] = None,
    sex: Optional[Union[str, List[str]]] = SEX_DEFAULT,
    # Keyword-only from here on. `age` is new in this release and sits between
    # `sex` and the disaggregation kwargs, so a caller passing them positionally
    # would silently bind e.g. wealth_quintile="Q1" to age= and get the wrong
    # data back with no error. A TypeError is the better failure.
    *,
    age: Optional[Union[str, List[str]]] = None,
    wealth: Optional[Union[str, List[str]]] = None,
    wealth_quintile: Optional[Union[str, List[str]]] = None,
    residence: Optional[Union[str, List[str]]] = None,
    maternal_edu: Optional[Union[str, List[str]]] = None,
    education_level: Optional[Union[str, List[str]]] = None,
    disability: Optional[Union[str, List[str]]] = None,
    disability_status: Optional[Union[str, List[str]]] = None,
    totals: bool = False,
    tidy: bool = True,
    country_names: bool = True,
    max_retries: int = 3,
    fallback_dataflows: bool = True,
    cascade_on_empty: bool = False,
    # NEW: Post-production options
    format: str = "long",
    pivot: Optional[Union[str, List[str]]] = None,
    latest: bool = False,
    circa: bool = False,
    add_metadata: Optional[Union[str, List[str]]] = None,
    dropna: bool = False,
    simplify: bool = False,
    mrv: Optional[int] = None,
    raw: bool = False,
    ignore_duplicates: bool = False,
    keep_duplicates: bool = False,
    diagnose: bool = False,
    rdm_metadata: bool = True,
    nometadata: bool = False,
    fullmetadata: bool = False,
    quiet: bool = False,
) -> pd.DataFrame:
    """
    Fetch UNICEF indicator data from SDMX API.
    
    This is the primary function for downloading indicator data. It provides
    a simple, consistent interface matching the R package's unicefData().
    
    Args:
        indicator: Indicator code(s). Single string or list of codes.
            Examples: "CME_MRY0T4" (under-5 mortality), "NT_ANT_HAZ_NE2_MOD" (stunting)
        countries: ISO 3166-1 alpha-3 country codes. If None, fetches all countries.
            Examples: ["ALB", "USA", "BRA"]
        year: Year specification. Supports multiple formats:
            - None: All available years (default)
            - int: Single year (e.g., 2020)
            - str range: "2015:2023" for years 2015-2023
            - str list: "2015,2018,2020" for non-contiguous years
            - tuple: (2015, 2023) equivalent to "2015:2023"
            - list: [2015, 2018, 2020] equivalent to "2015,2018,2020"
        dataflow: SDMX dataflow ID. If None, auto-detected from indicator.
            Examples: "CME", "NUTRITION", "EDUCATION_UIS_SDG"
        Selecting disaggregations (sex, age, wealth, residence, maternal_edu,
        education_level, disability) - the same rule in R and Stata:
            - one code: "Q1"; several: ["Q1", "Q5"], "Q1+Q5", "Q1 Q5" or
              "Q1,Q5"; codes match in any case;
            - "ALL": every value served, the total included;
            - requested codes that are not served are dropped with a warning
              listing the values that are; if none is served the result is
              empty (0 rows). A total "_T" that is not served behaves like
              the default and keeps everything;
            - a dimension the indicator does not have is ignored, with a
              warning.
        Defaults (no selection) - the same rule in R and Stata:
            - each dimension keeps its total "_T" wherever "_T" is served,
              whatever the indicator metadata says;
            - where "_T" is not served, age takes the first served of
              "Y0T4", "Y0T14", "Y0T17", "Y15T49", "ALLAGE"; disability
              takes "PD" (persons without disabilities); any other
              dimension keeps every value;
            - dimensions with no option of their own (head_of_house,
              ethnic_group, ...) follow the same rule;
            - a default only ever keeps values that are served, so it never
              empties a result; when it leaves other values out, a note
              names the dimension, the value kept and the others;
            - raw=True applies no default.
        sex: Sex disaggregation filter.
            "_T" = Total (default), "F" = Female, "M" = Male,
            ["F", "M"] or "F+M" = both, "ALL" or None = every value.
        age: Age disaggregation filter. None (default) applies the age
            default above ("_T", else the first served of "Y0T4", "Y0T14",
            "Y0T17", "Y15T49", "ALLAGE", else every age); pass an SDMX AGE code (e.g.
            "Y0T14", "Y15T19") or several to pin to those age bands, or
            "ALL" to skip the default and keep every AGE row
            (mirrors Stata's `wide(age)`). When `pivot` includes "age" and
            no explicit `age` is given, this is auto-promoted to "all" so
            the pivot has multiple rows to widen.
        wealth: Canonical short spelling of wealth_quintile (alignment plan
            G1) - the name shared with R and Stata. Pass one or the other,
            not both.
        wealth_quintile: First-class wealth-quintile filter (e.g. "Q1",
            ["Q1", "Q5"], "ALL"). If None (default), the total "_T" where
            served, else every value. (#C4)
        maternal_edu: First-class maternal-education filter on the
            MATERNAL_EDU_LVL dimension (the name shared with R and Stata).
            Distinct from education_level, which filters the separate
            EDUCATION_LEVEL dimension. If None (default), the total "_T"
            where served, else every value.
        residence: First-class residence filter (e.g. "U" urban, "R" rural,
            "U+R", "ALL"). The words "URBAN", "RURAL" and "TOTAL" (any case)
            mean U, R and _T. If None (default), the total "_T" where
            served, else every value. (#C4)
        education_level: First-class education-level filter. If None (default),
            the total "_T" where served, else every value (case E01). (#C4)
        disability: Canonical short spelling of disability_status (alignment
            plan G2) - the name shared with R and Stata. Pass one or the
            other, not both.
        disability_status: First-class disability-status filter. If None
            (default), the total "_T" where served, else "PD" (persons
            without disabilities), else every value. (#C4)
            Use `dimensions_for(code)` to see the values an indicator has.
        totals: If True, explicitly append `_T` for each known dimension using
            schema to ensure totals across all dimensions (analogous to Stata's
            efficient filter). Default False.
        tidy: If True, returns cleaned DataFrame with standardized columns.
            If False, returns raw API response.
        country_names: If True, adds country name column (requires tidy=True).
        max_retries: Number of retry attempts on network failure.
        fallback_dataflows: If True (default), walk the metadata + prefix-based
            fallback dataflow chain when the primary dataflow 404s/empties. Set
            False to try ONLY the explicit/resolved dataflow and stop — avoids the
            5-7 request cascade (latency + log noise) for high-throughput callers
            who already know the right dataflow (#91).
        cascade_on_empty: If True, keep walking the fallback cascade even when the
            current attempt returned an empty result (200 OK, no rows) with a year
            or country filter set. Default False preserves the v2.4.x latency-
            protection design from #91 — single-dataflow indicators don't walk
            a 5-7 step cascade for legitimate empties. Set True for the ~48% of
            the registry where the same indicator code lives in multiple data-
            flows with different (country, year) coverage profiles (e.g. CME has
            ``['CME', 'GLOBAL_DATAFLOW']`` and the topic-specific CME dataflow
            may not have older / less-common slices that GLOBAL_DATAFLOW carries).
            Adds +1 to +N SDMX round-trips per affected query when the topic-
            specific dataflow is empty; per-request caching keeps repeated
            queries near-free. Closes the deferred gap acknowledged in #91's
            resolution ("200 + empty with a year filter still doesn't walk —
            rare; changing it risks legit fallback resolution").

            ⚠ When ``start_year``, ``end_year``, or ``countries`` is set and the
            current dataflow returns empty, the cascade short-circuits by
            default. Pass cascade_on_empty=True if the indicator's coverage
            differs across dataflows.
        raw: If True, return the data with the columns as the API serves
            them (REF_AREA, TIME_PERIOD, SEX, ...), with no default applied:
            every value of a dimension you do not select is kept. countries,
            the years and the selections you pass (sex, age, wealth, ...)
            still apply, as in R and Stata; before 3.0.0 raw=True ignored
            them. A year or a range applies; a list of two or more years,
            circa, latest and mrv do not take raw=True and raise
            InvalidRequestError, in all three languages (#277). Default is
            False (clean, standardized output matching R).
        
        # Post-production options:
        format: Output format. Options:
            - "long" (default): One row per observation
            - "wide": Years as columns (time-series format, aligned with Stata)
            - "wide_indicators": Indicators as columns
            - "wide_attributes": Disaggregation dimension as columns (requires pivot=)
        pivot: For format="wide_attributes", the dimension(s) to pivot.
            - Single dimension: pivot="sex"
            - Compound: pivot=["sex", "wealth_quintile"]
            - Valid dimensions: sex, age, wealth_quintile, residence, maternal_edu_lvl
        latest: If True, keep only the most recent non-missing value of each
            series: a country, an indicator and its dimension values (sex="ALL"
            keeps one row per sex). The year may differ by series. Useful for
            cross-sectional analysis.
        circa: If True, for each specified year find the closest available data point.
            When exact years aren't available, returns observations with periods
            closest to the requested year(s). Different countries may have different
            actual years. Only applies when specific years are requested.
            Example: year=2015, circa=True might return 2014 data for Country A
            and 2016 data for Country B if 2015 isn't available.
        add_metadata: Metadata columns to add — a list of option names, or a
            bare string (e.g. add_metadata="rdm"). Options:
            Country-level options, resolved offline from the shipped
            country-aggregates store (Country-and-Region-Metadata ETL;
            missing for aggregate rows). Each classification key adds its
            label column and a "<key>_code" companion holding the aggregate
            code (region_code = "UNICEF_SSA", income_group_code = "WB_LMI"):
            - "region": UNICEF reporting region, top level (EAP, ECA, LAC,
              MENA, NA, SA, SSA) - alias "reporting_region"
            - "programme_region": UNICEF programme region / regional office
              (EAPRO, ECARO, ESARO, LACRO, MENARO, ROSA, WCARO)
            - "income_group": World Bank income level (current classification)
            - "continent": Continent name (six continents, from UNSD M49)
            - "wb_region": World Bank region
            - "who_region": WHO region
            - "sids", "ldc", "lldc": boolean UNSD list flags (Small Island
              Developing States, Least Developed, Land Locked Developing)
            Indicator-level options:
            - "indicator_name": Full indicator name
            - "indicator_category": Indicator category (CME, NUTRITION, etc.)
            RDM-enriched options, resolved offline from the shipped RDM
            indicator registry (NaN when the indicator has no RDM record —
            about 25% of the registry; see describe_indicator()):
            - "definition": Indicator definition
            - "sector": DAIU technical sector
            - "domain": DAIU technical domain
            - "custodian": Custodian agency
            - "data_sources": Data sources (semicolon-joined)
            - "sdg": adds boolean is_sdg column (SDG-linked indicator flag)
            - "unit": indicator-registry unit of measure (NaN when the
              registry has no unit for the indicator)
            - "rdm": convenience group = ["definition", "sector", "domain",
              "custodian", "data_sources"]
            Example: add_metadata=["region", "income_group", "definition"]
        rdm_metadata: If True (default), attach RDM indicator reference
            metadata as ``df.attrs['rdm_metadata']`` — a dict keyed by
            queried indicator code, each entry carrying whichever of
            ``definition``, ``sector``, ``domain``, ``custodian``,
            ``data_sources``, ``sdg_target``, ``is_sdg``, ``sp_indicator``,
            ``is_countdown2030``, ``is_unicef_custodian``, plus the
            long-form ``rationale``, ``concepts``, ``computation_method``,
            and ``limitations`` the shipped RDM metadata has for that code
            (absent fields are omitted; the long-form texts come from the
            details sibling file and keep their ``'\\n\\n'`` paragraph
            separators). Indicators without an RDM record (about 25% of the
            registry) simply do not appear — never an error — and empty
            results skip the attrs entirely. Set rdm_metadata=False to
            disable.
            Metadata COLUMNS remain opt-in via ``add_metadata`` and are
            unaffected by this flag. Caveat: pandas ``attrs`` are
            experimental and may not survive all DataFrame operations
            (e.g. ``concat``/``merge`` can drop them); use
            describe_indicator() to re-derive the record if lost.
            rdm_metadata=False also drops the RDM block from the summary
            printed after the download (Stata: noRDMmeta).
        nometadata: If False (default), print after the download what Stata
            prints: the indicator, dataflow, name, description and number of
            observations, then for each indicator with an RDM record its
            definition, sector, SDG target, custodian and sources, the first
            paragraph of why it matters, concepts, computation method and
            limitations, and where to find the full metadata (info(),
            describe_indicator() and the RDM record's URL). If True, print
            only the indicator, dataflow and number of observations.
        fullmetadata: If True, print every paragraph of the long-form RDM
            sections, not only the first.
        dropna: If True, remove rows with missing values.
        simplify: If True, keep only essential columns (iso3, country, indicator, 
            period, value). Removes metadata columns.
        mrv: Most Recent Value(s). Keep only the N most recent years of each
            series, as for latest. Example: mrv=3 keeps the last 3 years.
        keep_duplicates: Exact duplicate rows (all values identical) are
            dropped, with a warning saying how many, as in R and Stata. If
            True, they are kept. (Not applied with raw=True.)
        ignore_duplicates: No longer needed: duplicates are dropped by
            default. Before 3.0.0 they raised ValueError unless this was True.
            Accepted and ignored.
        quiet: If True, print nothing: no dataflow line, no metadata display,
            and no defaults note (DefaultsAppliedWarning). Warnings about the
            request itself (a code not served, duplicates dropped, a country
            with no data) are still issued. R: quiet = TRUE; Stata: prefix
            the command with -quietly-.
        diagnose: If True, fetch all data without year filter and classify
            empty results via df.attrs["query_status"]. Enables available_years,
            nearest_year, and message metadata. Slower (downloads full dataset).
            If False (default), pass year filter to API (faster, no diagnostics).
            MCP tools should set diagnose=True for structured error reporting.

    Returns:
        pandas.DataFrame with columns (varies by options):
            - indicator_code: Indicator code
            - country_code: ISO 3166-1 alpha-3 country code
            - country_name: Country name (if country_names=True)
            - period: Time period as decimal year. Monthly periods (YYYY-MM) are 
                converted to decimal format: 2020-06 becomes 2020.5 (year + month/12).
                This preserves temporal precision for sub-annual survey data.
            - value: Observation value
            - unit: Unit of measure
            - sex: Sex disaggregation
            - age: Age group
            - wealth_quintile: Wealth quintile disaggregation
            - residence: Residence type (Urban/Rural/Total)
            - maternal_edu_lvl: Maternal education level
            - lower_bound: Lower bound (if available)
            - upper_bound: Upper bound (if available)
            - obs_status: Observation status
            - data_source: Data source
            - region: Region (if add_metadata includes "region")
            - income_group: Income group (if add_metadata includes "income_group")
        By default the frame also carries ``df.attrs['rdm_metadata']`` with
        the RDM reference record per queried indicator (see the rdm_metadata
        argument above; rdm_metadata=False disables).

    Note:
        TIME PERIOD CONVERSION: The UNICEF API returns periods in formats like 
        "2020" (annual) or "2020-03" (monthly). Monthly periods are automatically 
        converted to decimal years: "2020-01" → 2020.0833, "2020-06" → 2020.5, 
        "2020-11" → 2020.9167. Formula: decimal_year = year + month/12
    
    Raises:
        SDMXNotFoundError: No dataflow serves the indicator (R: an error of
            class unicef_not_found; Stata: r(677)). An indicator that is
            served, but not for the requested countries or disaggregation
            values, gives an empty frame instead, marked
            attrs["query_status"] = "country_not_found" or
            "filtered_to_empty", with a warning; "country_unknown" when none
            of the requested codes is in the shipped country list (an
            unknown code among known ones is named in a warning and still
            requested).
        SDMXBadRequestError: Invalid parameters
        SDMXServerError: API server error
    
    Examples:
        >>> from unicefdata import unicefData
        >>> 
        >>> # Basic usage - under-5 mortality for year range
        >>> df = unicefData(
        ...     indicator="CME_MRY0T4",
        ...     countries=["ALB", "USA", "BRA"],
        ...     year="2015:2023"
        ... )
        >>> 
        >>> # Single year
        >>> df = unicefData(
        ...     indicator="CME_MRY0T4",
        ...     countries=["ALB", "USA"],
        ...     year=2020
        ... )
        >>> 
        >>> # Non-contiguous years
        >>> df = unicefData(
        ...     indicator="CME_MRY0T4",
        ...     year="2015,2018,2020"
        ... )
        >>> 
        >>> # Circa mode - find closest available year
        >>> df = unicefData(
        ...     indicator="CME_MRY0T4",
        ...     year=2015,
        ...     circa=True  # Returns closest to 2015 for each country
        ... )
        >>> 
        >>> # Get latest value per country (cross-sectional)
        >>> df = unicefData(
        ...     indicator="CME_MRY0T4",
        ...     latest=True
        ... )
        >>> 
        >>> # Wide format with region metadata
        >>> df = unicefData(
        ...     indicator="CME_MRY0T4",
        ...     format="wide",
        ...     add_metadata=["region", "income_group"]
        ... )
        >>> 
        >>> # Multiple indicators merged automatically
        >>> df = unicefData(
        ...     indicator=["CME_MRY0T4", "NT_ANT_HAZ_NE2_MOD"],
        ...     format="wide_indicators",
        ...     latest=True
        ... )
    
    See Also:
        - get_sdmx(): Low-level function with direct SDMX control
        - list_dataflows(): List available dataflows
        - search_indicators(): Find indicator codes
    """
    if quiet:
        # Everything this call prints goes nowhere, and the defaults note is
        # filtered; warnings about the request itself still reach the caller.
        # (redirect_stdout swaps sys.stdout for the whole process while the
        # call runs.)
        args = dict(locals())
        args["quiet"] = False
        with contextlib.redirect_stdout(io.StringIO()), warnings.catch_warnings():
            warnings.simplefilter("ignore", DefaultsAppliedWarning)
            return unicefData(**args)

    # Ensure metadata is synced (one-time check)
    # This ensures dataflows.yaml, codelists.yaml, and indicators.yaml exist
    # Individual dataflow schemas are fetched lazily by MetadataManager
    try:
        sync = MetadataSync()
        if sync.ensure_synced(verbose=False):
            print("Initialized UNICEF metadata cache.")
    except Exception as e:
        print(f"Warning: Metadata sync failed ({e}). Proceeding without cached metadata.")

    # Handle single indicator or list
    if indicator is None:
        # An InvalidRequestError, as R's unicef_invalid_request and Stata's
        # r(198); it was "'NoneType' object is not iterable".
        raise InvalidRequestError(
            "indicator must be given: an indicator code or a list of codes.")
    if isinstance(indicator, str):
        # Normalize single string: strip whitespace and discard if empty
        normalized = indicator.strip()
        indicators = [normalized] if normalized else []
    else:
        # Normalize iterable: skip None, strip whitespace, and discard empties
        indicators = []
        for ind in indicator:
            if ind is None:
                continue
            code = str(ind).strip()
            if code:
                indicators.append(code)
    if not indicators:
        raise InvalidRequestError(
            "No valid indicator codes provided (all values were None or empty/whitespace)."
        )

    # Parse the year parameter
    year_spec = parse_year(year)
    if circa and year_spec['start_year'] is None and year_spec['year_list'] is None:
        # As R and Stata (r(198)): circa needs a year to be near. It was
        # ignored, and every year came back.
        raise InvalidRequestError(
            "circa needs a year: year=2015, circa=True returns, for each "
            "country, the observation nearest 2015.")
    if raw:
        # raw=True returns the rows as served, so the steps that choose rows
        # by year do not apply. They were skipped without a word (R applied
        # them), so the same call returned different rows by language; now
        # all three refuse them (#277). A year or a range is a filter the
        # API applies, and stays.
        _raw_refused = [name for name, given in (
            ("a list of years", year_spec['year_list'] is not None
             and len(set(year_spec['year_list'])) > 1),
            ("circa", bool(circa)),
            ("latest", bool(latest)),
            ("mrv", mrv is not None),
        ) if given]
        if _raw_refused:
            raise InvalidRequestError(
                "raw=True returns the rows as served, so it does not take "
                + ", ".join(_raw_refused) + ". Use a year or a range "
                '(year="2015:2020") with raw=True, or drop raw=True.')

    # A dataflow() the warehouse does not have is an error (R and Stata too).
    if dataflow is not None:
        _check_dataflow_exists(dataflow)
    start_year = year_spec['start_year']
    end_year = year_spec['end_year']
    year_list = year_spec['year_list']
    
    # Without dataflow=, each indicator walks its own dataflows (the spec's
    # resolver, in _fetch_indicator_with_fallback); the first indicator's
    # first is printed, as before. Until 3.1.0 that dataflow was passed in as
    # if the caller had chosen it, so every other indicator tried it second.
    detected_dataflow = dataflow
    if dataflow is None:
        detected_dataflow = resolve_dataflows(
            indicators[0], metadata=INDICATORS_METADATA, sequences=FALLBACK_SEQUENCES)[0]
        print(f"Auto-detected dataflow '{detected_dataflow}'")
    
    print("")
    
    # Resolve effective AGE filter. When the caller asks to pivot or widen
    # the AGE dimension (Stata's `wide(age)`), promote to 'all' so the
    # downstream auto-collapse in _clean_dataframe doesn't silently drop
    # specific age bands. Explicit caller-supplied `age` overrides this.
    effective_age = age
    if effective_age is None and pivot is not None:
        pivot_list = pivot if isinstance(pivot, list) else [pivot]
        if any(str(p).lower() == "age" for p in pivot_list):
            effective_age = "all"

    # Canonical short spellings (alignment plan G1/G2): each pairs with its
    # long form; both accepted everywhere, conflicting values refused loudly
    # rather than one silently winning.
    if wealth is not None:
        if wealth_quintile is not None:
            raise ValueError("pass either wealth= or wealth_quintile=, not both")
        wealth_quintile = wealth
    if disability is not None:
        if disability_status is not None:
            raise ValueError("pass either disability= or disability_status=, not both")
        disability_status = disability

    # First-class disaggregation overrides (#C4): non-None values replace the
    # default collapse-to-total for their dimension during post-fetch cleaning.
    # maternal_edu feeds the MATERNAL_EDU_LVL column - already iterated by the
    # collapse loop in sdmx_client - and is DISTINCT from education_level
    # (EDUCATION_LEVEL): two SDMX dimensions, two parameters (G1 resolution).
    dim_filters = {
        col: val
        for col, val in {
            "wealth_quintile": wealth_quintile,
            "residence": residence,
            "maternal_edu_lvl": maternal_edu,
            "education_level": education_level,
            "disability_status": disability_status,
        }.items()
        if val is not None
    }

    # Use get_sdmx() for the actual data fetch
    # This provides the low-level SDMX query with fallback logic
    # Every year is asked for with circa, as in Stata: it needs the years
    # around the target to find the nearest. Asked for 2016 alone, the API
    # answered 404 and the result was year_not_found, naming the nearest year
    # without returning it. diagnose with a year list also needs them.
    wide_years = circa or (diagnose and year_list is not None)
    fetch_start_year = None if wide_years else start_year
    fetch_end_year = None if wide_years else end_year

    result = _fetch_with_fallback(
        indicators=indicators,
        dataflow=dataflow,
        countries=countries,
        start_year=fetch_start_year,
        end_year=fetch_end_year,
        sex=sex,
        age=effective_age,
        dim_filters=dim_filters,
        totals=totals,
        max_retries=max_retries,
        tidy=not raw,
        diagnose=diagnose,
        fallback_dataflows=fallback_dataflows,
        cascade_on_empty=cascade_on_empty,
    )
    # When the data came back, in UTC: travels with the frame as
    # attrs['retrieved_at'] so a caller can cite it (R: attr "retrieved_at";
    # Stata stamps char _dta[unicefdata_timestamp], in the local clock).
    retrieved_at = datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
    fetched_flows = list(result.attrs.get("dataflows") or ([detected_dataflow] if detected_dataflow else []))
    # Their dimensions, for the series key of circa, latest and mrv (#274)
    series_dims = _dataflow_dimensions(fetched_flows) if (circa or latest or mrv) else []

    # Codes not in the shipped country list (CL_COUNTRY). They were requested
    # anyway - the warehouse adds codes between syncs - and are named in a
    # warning. When none of the requested codes is known and nothing came
    # back, the status is country_unknown rather than country_not_found: the
    # code is the likelier problem. The same in R and Stata.
    try:
        unknown_codes = (_client or UNICEFSDMXClient()).unknown_area_codes(countries)
    except Exception:  # pragma: no cover - the check never breaks a fetch
        unknown_codes = []
    requested_codes = [countries] if isinstance(countries, str) else list(countries or [])
    if (unknown_codes and result.empty
            and result.attrs.get("query_status") == "country_not_found"
            and len(unknown_codes) == len({str(c).strip().upper() for c in requested_codes})):
        result.attrs["query_status"] = "country_unknown"
        result.attrs["message"] = _empty_message("country_unknown", indicators[0], unknown_codes)
    defaults_notes = list(result.attrs.get("defaults_notes") or [])
    # One per indicator with no rows, among several (read before the
    # processing below, which may drop attrs).
    missing_notes = list(result.attrs.get("missing_notes") or [])

    def _summary(frame: pd.DataFrame) -> None:
        # Before the summary: the defaults notes (one per indicator), as a
        # DefaultsAppliedWarning (quiet=True filters it), and a warning when
        # the indicator is served but not for the requested countries. The
        # warnings point at the caller's line (stacklevel 3).
        for note in defaults_notes:
            warnings.warn(note, DefaultsAppliedWarning, stacklevel=3)
        status = frame.attrs.get("query_status") if frame.empty else None
        # Several indicators: why each one with no rows has none, one warning
        # each (R: one warning each; Stata: one note each). Not when no
        # requested code is in the country list: that warning says it all.
        notes = missing_notes if status != "country_unknown" else []
        for note in notes:
            warnings.warn(note, UserWarning, stacklevel=3)
        if status in _CLASSIFIED_MISSES and not notes:
            # Why there is no row, as a warning (R: warning(); Stata: a note).
            warnings.warn(frame.attrs.get("message", "no data for the requested countries"),
                          UserWarning, stacklevel=3)
        if unknown_codes and status != "country_unknown":
            warnings.warn(
                f"Not in the country list shipped with unicefdata (CL_COUNTRY): "
                f"{', '.join(unknown_codes)}. Requested anyway; check the code "
                f"(ISO3, or an aggregate code: list_aggregates()).",
                UserWarning, stacklevel=3)
        # The summary Stata prints after a download; never breaks a fetch.
        if frame.empty:
            return
        try:
            print("\n".join(_download_summary_lines(
                frame, indicators, fetched_flows, nometadata=nometadata,
                rdm_display=rdm_metadata, fullmetadata=fullmetadata)))
        except Exception as exc:  # pragma: no cover - display only
            _logger.debug("download summary failed: %s", exc)

    print("")

    # RDM reference metadata as DataFrame attrs (default-on; rdm_metadata=
    # False disables). Built once from the queried codes and attached at each
    # return point below, because pandas does not guarantee attrs survive
    # intermediate transformations. Empty results skip silently.
    rdm_attrs: Dict[str, dict] = {}
    if rdm_metadata and not result.empty:
        try:
            rdm_attrs = _build_rdm_attrs(indicators)
        except Exception:  # enrichment must never break a successful fetch
            rdm_attrs = {}

    # If raw=True, return the data as-is without post-processing
    if raw or result.empty:
        if not raw and result.empty and format == "long":
            # An empty result keeps the core columns, so code written for a
            # non-empty one still runs (#237; R does the same).
            result = _empty_long_frame(result, simplify)
        if rdm_attrs:
            result.attrs['rdm_metadata'] = rdm_attrs
        result.attrs['retrieved_at'] = retrieved_at
        _summary(result)
        return result
    
    # ==========================================================================
    # POST-PRODUCTION PROCESSING
    # ==========================================================================
    
    # Standardize column names for processing
    # Use short, consistent names: indicator, iso3, country, period
    # These match the R package output for cross-language consistency
    col_mapping = {
        'REF_AREA': 'iso3',
        'country_code': 'iso3',
        'INDICATOR': 'indicator', 
        'indicator_code': 'indicator',
        'TIME_PERIOD': 'period',
        'year': 'period',
        'OBS_VALUE': 'value',
        'country_name': 'country',
    }
    for old, new in col_mapping.items():
        if old in result.columns and new not in result.columns:
            result = result.rename(columns={old: new})
    
    # Ensure period is numeric
    if 'period' in result.columns:
        result['period'] = pd.to_numeric(result['period'], errors='coerce')

    result_pre_year_list = (
        result.copy()
        if diagnose and year_list is not None and not circa and 'period' in result.columns
        else None
    )
    
    # Filter to specific years if year_list provided (non-contiguous years)
    if year_list is not None and 'period' in result.columns:
        # For non-contiguous years, filter to exact matches OR apply circa
        if circa:
            # Apply circa: find closest available year for each target
            result = _apply_circa(result, year_list, series_dims)
        else:
            # Strict filter to only requested years
            result = result[result['period'].isin(year_list)]
            if diagnose and result.empty and result_pre_year_list is not None and not result_pre_year_list.empty:
                years_pre = pd.to_numeric(
                    result_pre_year_list['period'],
                    errors='coerce',
                )
                avail = sorted(years_pre.dropna().unique())
                result.attrs.update(
                    _classify_year_miss(
                        avail_years=[int(y) for y in avail],
                        countries=countries,
                        year_list=year_list,
                        indicator=indicators[0],
                    )
                )
                result.attrs["query_indicator"] = indicators[0]
                result.attrs["query_countries"] = countries or []
    elif circa and year is not None and 'period' in result.columns:
        # Circa mode with single year or range
        # For ranges, circa finds closest to start and end
        target_years = [start_year] if start_year == end_year else [start_year, end_year]
        result = _apply_circa(result, target_years, series_dims)
    
    # 0. Exact duplicates (every column identical): dropped, with a warning
    # saying how many - the same in R and Stata; keep_duplicates=True keeps
    # them. Before 3.0.0 they raised ValueError unless ignore_duplicates=True;
    # R ignored its ignore_duplicates argument and kept them, and Stata kept
    # them. ignore_duplicates is accepted and no longer needed.
    if len(result) > 0 and not keep_duplicates:
        deduped = result.drop_duplicates(keep='first')
        n_duplicates = len(result) - len(deduped)
        if n_duplicates > 0:
            result = deduped
            warnings.warn(
                f"Dropped {n_duplicates} exact duplicate rows (all values identical); "
                f"keep_duplicates=True keeps them.",
                UserWarning,
                stacklevel=2,
            )
    
    # 1. Add metadata columns
    # Allow a bare string (e.g. add_metadata="rdm") as shorthand for a list
    if isinstance(add_metadata, str):
        add_metadata = [add_metadata]
    if add_metadata:
        # Country-level options need country rows; indicator-level options
        # only need an 'indicator' column (checked inside the helper), so
        # they apply regardless of iso3 — same behavior as the R package.
        if 'iso3' in result.columns:
            result = _add_country_metadata(result, add_metadata)
        result = _add_indicator_metadata(result, add_metadata)
    
    # 2. Drop NA values
    if dropna and 'value' in result.columns:
        result = result.dropna(subset=['value'])
    
    # 3. Most Recent Values (MRV)
    if mrv is not None and mrv > 0 and 'iso3' in result.columns and 'period' in result.columns:
        result = _apply_mrv(result, mrv, series_dims)
    
    # 4. Latest value per country
    if latest and 'iso3' in result.columns and 'period' in result.columns:
        result = _apply_latest(result, series_dims)
    
    # 5. Format transformation (long/wide)
    if format != "long" and 'iso3' in result.columns:
        result = _apply_format(result, format, indicators, pivot=pivot)
    
    # 6. Simplify columns
    if simplify:
        result = _simplify_columns(result, format)

    # 7. Standardize column order for cross-platform consistency
    # Order: iso3, country, period, geo_type, indicator, indicator_name, then rest
    if not raw and result is not None and len(result) > 0 and format == "long":
        standard_order = [
            'iso3', 'country', 'period', 'geo_type', 'indicator', 'indicator_name',
            'value', 'unit', 'unit_name', 'sex', 'sex_name', 'age',
            'wealth_quintile', 'wealth_quintile_name', 'residence', 'maternal_edu_lvl',
            'lower_bound', 'upper_bound', 'obs_status', 'obs_status_name',
            'data_source', 'ref_period', 'country_notes'
        ]

        # Get columns present in result that are in standard order
        present_standard = [col for col in standard_order if col in result.columns]
        # Get remaining columns not in standard order
        remaining = [col for col in result.columns if col not in standard_order]
        # Reorder: standard columns first, then remaining
        result = result[present_standard + remaining]

    # Attach the RDM attrs last so post-production transforms can't drop them
    if rdm_attrs:
        result.attrs['rdm_metadata'] = rdm_attrs
    result.attrs['retrieved_at'] = retrieved_at
    _summary(result)

    return result


#: Country-level ``add_metadata`` columns, in output order. Data-driven from
#: ``_unicefdata_country_aggregates.yaml`` (Country-and-Region-Metadata ETL);
#: ``region``/``income_group``/``continent`` fall back to the embedded tables
#: in :mod:`unicefdata.utils` when the store is unavailable. Every
#: classification key yields its label column and a ``<key>_code`` companion.
_COUNTRY_META_COLS = [
    'region', 'region_code',
    'reporting_region', 'reporting_region_code',
    'programme_region', 'programme_region_code',
    'income_group', 'income_group_code',
    'continent',
    'wb_region', 'wb_region_code',
    'who_region', 'who_region_code',
    'sids', 'ldc', 'lldc',
]


def _country_metadata_maps(metadata_list: List[str]) -> Dict[str, dict]:
    """ISO3 -> value maps for the requested country-level columns.

    A classification key (``region``, ``programme_region``, ``income_group``,
    ``wb_region``, ``who_region``, ``reporting_region``) produces two maps:
    the label and the ``<key>_code`` aggregate code. ``continent`` is
    recomposed from several M49 regions and has no single code; the flags
    are booleans.
    """
    from unicefdata import aggregates as ca

    wanted = set(metadata_list)
    maps: Dict[str, dict] = {}

    def _with_fallback(primary: dict, fallback: dict) -> dict:
        # Data-driven first; embedded table only fills codes the store lacks.
        merged = dict(fallback)
        merged.update(primary)
        return merged

    if 'region' in wanted:
        maps['region'] = _with_fallback(ca.reporting_region_map(), get_country_regions())
        maps['region_code'] = ca.reporting_region_code_map()
    if 'reporting_region' in wanted:
        maps['reporting_region'] = ca.reporting_region_map()
        maps['reporting_region_code'] = ca.reporting_region_code_map()
    if 'programme_region' in wanted:
        maps['programme_region'] = ca.programme_region_map()
        maps['programme_region_code'] = ca.programme_region_code_map()
    if 'income_group' in wanted:
        maps['income_group'] = _with_fallback(ca.income_group_map(), get_income_groups())
        maps['income_group_code'] = ca.income_group_code_map()
    if 'continent' in wanted:
        maps['continent'] = _with_fallback(ca.continent_map(), get_continents())
    if 'wb_region' in wanted:
        maps['wb_region'] = ca.wb_region_map()
        maps['wb_region_code'] = ca.wb_region_code_map()
    if 'who_region' in wanted:
        maps['who_region'] = ca.who_region_map()
        maps['who_region_code'] = ca.who_region_code_map()
    if 'sids' in wanted:
        maps['sids'] = ca.sids_map()
    if 'ldc' in wanted:
        maps['ldc'] = ca.ldc_map()
    if 'lldc' in wanted:
        maps['lldc'] = ca.lldc_map()
    return maps


def _add_country_metadata(df: pd.DataFrame, metadata_list: List[str]) -> pd.DataFrame:
    """Add country-level metadata columns (see ``_COUNTRY_META_COLS``).

    ``region`` is the UNICEF *reporting* region at its top level (EAP, ECA,
    LAC, MENA, NA, SA, SSA); ``programme_region`` is the regional-office
    classification (EAPRO, ECARO, ESARO, LACRO, MENARO, ROSA, WCARO). Every
    classification key adds its label column and a ``<key>_code`` companion
    (``region_code`` = ``UNICEF_SSA``, ``income_group_code`` = ``WB_LMI``, ...).
    Aggregate rows (``geo_type == 1``) are left missing. The boolean flags
    ``sids``, ``ldc`` and ``lldc`` are ``True``/``False`` for countries and
    missing for aggregates.
    """
    maps = _country_metadata_maps(metadata_list)
    if not maps:
        return df
    iso3 = df['iso3'].astype('string')
    is_country = iso3.str.len() == 3
    for col in _COUNTRY_META_COLS:
        if col not in maps:
            continue
        mapping = maps[col]
        if col in ('sids', 'ldc', 'lldc'):
            values = iso3.map(lambda c: bool(mapping.get(c, False)) if isinstance(c, str) else None)
            df[col] = values.where(is_country, other=pd.NA)
        else:
            df[col] = iso3.map(mapping).where(is_country, other=pd.NA)
    return df


def _add_indicator_metadata(df: pd.DataFrame, metadata_list: Union[str, List[str]]) -> pd.DataFrame:
    """Add indicator-level metadata columns."""
    if 'indicator' not in df.columns:
        return df

    # Allow a bare string (e.g. "rdm") as shorthand for a one-item list
    if isinstance(metadata_list, str):
        metadata_list = [metadata_list]

    if 'indicator_name' in metadata_list or 'indicator_category' in metadata_list:
        # Get indicator info from registry
        unique_indicators = df['indicator'].unique()
        for ind in unique_indicators:
            info = get_indicator_info(ind)
            if info:
                if 'indicator_name' in metadata_list:
                    df.loc[df['indicator'] == ind, 'indicator_name'] = info.get('name', '')
                if 'indicator_category' in metadata_list:
                    df.loc[df['indicator'] == ind, 'indicator_category'] = info.get('category', '')

    # RDM-enriched registry lookups (docs/RDM_INTEGRATION_PLAN.md Phase 2).
    # "rdm" expands to the standard enrichment group; indicators without an
    # RDM record get NaN in the new columns — never an error.
    requested: List[str] = []
    for item in metadata_list:
        key = str(item).strip().lower()
        if key == 'rdm':
            requested.extend(k for k in RDM_METADATA_GROUP if k not in requested)
        elif key in RDM_METADATA_OPTIONS and key not in requested:
            requested.append(key)

    if requested:
        registry = _get_rdm_registry()
        unique_indicators = df['indicator'].unique()
        for option in requested:
            column, field = RDM_METADATA_OPTIONS[option]
            mapping = {}
            for ind in unique_indicators:
                meta = registry.get(ind)
                mapping[ind] = meta.get(field) if isinstance(meta, dict) else None
            df[column] = df['indicator'].map(mapping)

    return df


def _apply_mrv(df: pd.DataFrame, n: int, extra=()) -> pd.DataFrame:
    """Keep the N most recent observations of each series.

    A series is a country, an indicator and its dimension values
    (_series_key), as for circa and latest, in R and Stata too (#274). It
    was the country and indicator, so mrv=2 with sex="ALL" gave two rows
    across the sexes, not two years for each.
    """
    key = _series_key(df, extra)
    df = df.sort_values(key + ['period'], ascending=[True] * len(key) + [False],
                        kind='mergesort', na_position='last')
    return df.groupby(key, dropna=False, sort=False).head(n).reset_index(drop=True)


def _apply_latest(df: pd.DataFrame, extra=()) -> pd.DataFrame:
    """Keep the latest non-missing observation of each series.

    A series as for mrv (#274): latest=True with sex="ALL" kept one row per
    country and indicator, whichever sex came first. One row per series; on
    two rows with the latest period, the first.
    """
    if 'value' in df.columns:
        df = df.dropna(subset=['value'])
    key = _series_key(df, extra)
    df = df.sort_values('period', ascending=False, kind='mergesort', na_position='last')
    df = df.groupby(key, dropna=False, sort=False).head(1)
    return df.sort_values(key, kind='mergesort', na_position='last').reset_index(drop=True)


_PIVOT_NA = "__unicefdata_missing__"


def _pivot_wide(df: pd.DataFrame, index_cols: List[str], columns) -> Tuple[pd.DataFrame, List[str]]:
    """``pivot_table`` that loses no row to a missing index value.

    pandas drops every row whose index columns hold a missing value. A
    dimension the indicator does not have (age, residence for CME_MRY0T4) is a
    column of missing values, so wide_attributes returned 0 rows; a country
    with no region did the same to its own rows in every wide format. Columns
    with no value at all leave the index; partly missing values are kept.
    Returns the pivoted frame and the index columns used.
    """
    index_cols = [c for c in index_cols if df[c].notna().any()]
    part = [c for c in index_cols if df[c].isna().any()]
    if part:
        df = df.copy()
        for c in part:
            df[c] = df[c].astype(object).where(df[c].notna(), _PIVOT_NA)
    out = df.pivot_table(index=index_cols, columns=columns, values="value", aggfunc="first").reset_index()
    if part:
        out = out.replace(_PIVOT_NA, float("nan"))
    return out, index_cols


def _apply_format(df: pd.DataFrame, format: str, indicators: List[str], pivot: str = None) -> pd.DataFrame:
    """Transform between long and wide formats.

    Args:
        df: Input DataFrame
        format: One of "long", "wide", "wide_indicators", "wide_attributes"
        indicators: List of indicator codes
        pivot: For wide_attributes, the dimension to pivot (e.g., "sex", "age")
    """
    if format == "wide":
        # Years as columns (time-series format) - aligned with Stata behavior
        print("Note: format='wide' returns years as columns (time-series format).")
        print("      Other options: 'wide_indicators' (indicators as columns),")
        print("                     'wide_attributes' with pivot= (disaggregation as columns)")

        # Countries as rows, years as columns
        # Only works well for single indicator
        if 'indicator' in df.columns and df['indicator'].nunique() > 1:
            print("Warning: 'wide' format with multiple indicators may produce complex output.")
            print("         Consider using 'wide_indicators' format instead.")
        
        # Identify columns to keep as index
        index_cols = ['iso3']
        if 'country' in df.columns:
            index_cols.append('country')
        for col in _COUNTRY_META_COLS:
            if col in df.columns:
                index_cols.append(col)
        if 'indicator' in df.columns and df['indicator'].nunique() > 1:
            index_cols.append('indicator')
        
        # Pivot
        df, index_cols = _pivot_wide(df, index_cols, 'period')
        
        # Flatten column names if multi-index
        if isinstance(df.columns, pd.MultiIndex):
            df.columns = [f"{a}_{b}" if b else a for a, b in df.columns]
    
    elif format == "wide_indicators":
        # Years as rows, indicators as columns
        # Useful when comparing multiple indicators
        if 'indicator' not in df.columns or df['indicator'].nunique() == 1:
            print("Warning: 'wide_indicators' format is designed for multiple indicators.")
            return df
        
        # Identify columns to keep as index
        index_cols = ['iso3', 'period']
        if 'country' in df.columns:
            index_cols.insert(1, 'country')
        for col in _COUNTRY_META_COLS:
            if col in df.columns:
                index_cols.append(col)
        
        # Pivot
        df, index_cols = _pivot_wide(df, index_cols, 'indicator')

        # Flatten column names
        df.columns.name = None

    elif format == "wide_attributes":
        # Disaggregation dimension becomes columns
        # Valid pivot dimensions: sex, age, wealth_quintile, residence, maternal_edu_lvl
        valid_pivots = ['sex', 'age', 'wealth_quintile', 'residence', 'maternal_edu_lvl']

        if pivot is None:
            print("Error: 'wide_attributes' requires pivot= parameter.")
            print(f"       Valid options: {', '.join(valid_pivots)}")
            return df

        # Handle compound pivot (list of dimensions)
        if isinstance(pivot, str):
            pivot_cols = [pivot]
        else:
            pivot_cols = list(pivot)

        # Validate pivot columns
        for p in pivot_cols:
            if p not in valid_pivots:
                print(f"Warning: '{p}' is not a standard disaggregation dimension.")
                print(f"         Valid options: {', '.join(valid_pivots)}")
            if p not in df.columns:
                print(f"Error: Column '{p}' not found in data. Cannot pivot.")
                return df

        # Identify columns to keep as index
        index_cols = ['iso3', 'period']
        if 'country' in df.columns:
            index_cols.insert(1, 'country')
        if 'indicator' in df.columns:
            index_cols.append('indicator')
        for col in _COUNTRY_META_COLS:
            if col in df.columns:
                index_cols.append(col)
        # Add non-pivot disaggregation dimensions to index
        for dim in valid_pivots:
            if dim in df.columns and dim not in pivot_cols:
                index_cols.append(dim)

        # Pivot on the specified dimension(s)
        df, index_cols = _pivot_wide(df, index_cols, pivot_cols)

        # Flatten column names if multi-index
        if isinstance(df.columns, pd.MultiIndex):
            df.columns = ['_'.join(str(c) for c in col if c) if isinstance(col, tuple) else col for col in df.columns]
        else:
            # Rename value columns with prefix
            df.columns = [f"value_{c}" if c not in index_cols else c for c in df.columns]

        df.columns.name = None

    return df


#: The columns an empty long result carries, in output order, with their types
#: (docs/ARCHITECTURE.md section 5.1; #237). The dataflow's dimension and
#: attribute columns are not known without rows, so they are left out.
_EMPTY_LONG_COLUMNS = {
    'iso3': 'str', 'country': 'str', 'period': 'float64', 'geo_type': 'int64',
    'indicator': 'str', 'indicator_name': 'str', 'value': 'float64', 'unit': 'str',
}


def _empty_long_frame(frame: pd.DataFrame, simplify: bool) -> pd.DataFrame:
    """An empty long result with the core columns and ``frame``'s attrs.

    Before #237 an empty result had no columns, so ``df["iso3"]`` raised
    ``KeyError`` on a valid empty answer. ``simplify`` keeps the same columns
    it keeps on a non-empty result.
    """
    out = pd.DataFrame({c: pd.Series(dtype=t) for c, t in _EMPTY_LONG_COLUMNS.items()})
    if simplify:
        # In the standard order, as step 7 orders a non-empty result.
        kept = _simplify_columns(out, "long").columns
        out = out[[c for c in _EMPTY_LONG_COLUMNS if c in kept]]
    out.attrs.update(frame.attrs)
    return out


def _simplify_columns(df: pd.DataFrame, format: str) -> pd.DataFrame:
    """Keep only essential columns."""
    if format == "long":
        essential = ['iso3', 'country', 'indicator', 'period', 'value']
        available = [c for c in essential if c in df.columns]
        # Also keep metadata if added
        for col in _COUNTRY_META_COLS + ['indicator_name']:
            if col in df.columns:
                available.append(col)
        return df[available]
    else:
        # For wide format, keep all pivoted columns
        return df


# =============================================================================
# Lowercase Alias (for consistency with Stata's case-insensitive commands)
# =============================================================================

# Alias for users accustomed to Stata's case-insensitive unicefdata command
unicefdata = unicefData

