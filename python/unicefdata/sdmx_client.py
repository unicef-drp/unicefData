"""
UNICEF SDMX API Client
======================

Fetches official child welfare statistics from UNICEF's SDMX data repository.

This module provides a robust Python interface for downloading indicator data from 
the UNICEF SDMX API with comprehensive error handling, retry logic, and data cleaning.

SDMX API Documentation: https://data.unicef.org/sdmx-api-documentation/

Features:
- Automatic retry with exponential backoff
- Comprehensive error handling with helpful error messages
- Data validation and cleaning
- Support for multiple dataflows
- Country and year filtering
- CSV output with optional pandas DataFrame conversion

Example:
    >>> from unicefdata import UNICEFSDMXClient
    >>> client = UNICEFSDMXClient()
    >>> 
    >>> # Fetch under-5 mortality for specific countries
    >>> df = client.fetch_indicator(
    ...     'CME_MRY0T4', 
    ...     countries=['ALB', 'USA', 'BRA'],
    ...     start_year=2015,
    ...     end_year=2023
    ... )
    >>> 
    >>> # Fetch all countries with auto-detect dataflow
    >>> df = client.fetch_indicator('NT_ANT_HAZ_NE2_MOD')
"""

import os
import re
import requests
import pandas as pd
import yaml
from typing import List, Optional, Union, Dict, Set
from io import StringIO
import time
import logging
import warnings
from unicefdata.metadata_manager import MetadataManager

# A library does not configure logging: basicConfig(level=INFO) here set up
# the caller's root logger at import and printed every progress line
# ("Requesting SDMX CSV: ...") to stderr, which quiet=True could not silence.
# Warnings and errors still reach stderr through Python's last-resort
# handler; logging.basicConfig(level=logging.INFO) in the caller shows the
# progress lines again.
logger = logging.getLogger(__name__)


# ============================================================================
# Disaggregation selection - one rule for every dimension, shared with R
# (r/R/unicef_core.R .select_codes) and Stata (_unicef_select_dim in unicefdata.ado)
# ============================================================================
#
#   None                         -> the dimension's default (the caller's job)
#   "Q1", "Q1 Q5", "Q1+Q5",
#   "Q1,Q5", ["Q1", "Q5"]        -> those codes, matched in any case
#   "ALL" (anywhere, any case)   -> every value served, the total included
#
# Requested codes that are not served are dropped with a warning naming the
# values that are. If none is served the result is empty: the caller asked for
# something specific and the honest answer is "none". Asking for the total
# "_T" alone where there is none behaves like the default (keeps everything),
# because the default never empties a result.
#
# Before 3 Dec 2026 each dimension had its own rule: sex took a list, the
# others a single string compared with ==, so wealth_quintile="Q1+Q5" matched
# nothing and the request was dropped silently, returning every quintile.
#
# With no selection, every dimension defaults to its total _T wherever _T is
# served - whatever the indicator metadata says, so a stale
# disaggregations_with_totals cannot change the answer. Where _T is not
# served, age takes the first of _AGE_DEFAULTS, disability PD (persons without
# disabilities), and any other dimension keeps every value. The cases in
# tests/fixtures/selection_cases.txt hold R, Python and Stata to this.

_AGE_DEFAULTS = ["_T", "Y0T4", "Y0T14", "Y0T17", "Y15T49", "ALLAGE"]


class InvalidRequestError(ValueError):
    """A request unicefData() cannot send: a malformed year, or neither an
    indicator nor a dataflow. A ValueError, so ``except ValueError`` still
    catches it. R signals the same as a condition of class
    ``unicef_invalid_request``; Stata exits with r(198)."""


class DefaultsAppliedWarning(UserWarning):
    """The defaults note: a default (``_T``, or an age group) left out values
    the indicator serves. unicefData() issues it through ``warnings``, so it
    can be filtered (``warnings.simplefilter("ignore", DefaultsAppliedWarning)``)
    or silenced with ``quiet=True``. R sends the same note with message(),
    Stata displays it."""


class _DefaultCode(str):
    """A default value, told apart from the same code passed by the caller.

    ``sex`` defaults to "_T". With ``raw=True`` no default applies, but a
    caller who passes sex="_T" asked for it; the default is this subclass, so
    ``isinstance(sex, _DefaultCode)`` tells the two apart. It is still the
    string "_T" everywhere else. (R uses missing(sex); Stata an empty option.)
    """


SEX_DEFAULT = _DefaultCode("_T")

# When a default drops other values the indicator serves, the user is told,
# with the values available - the same note, in the same order, in R and
# Stata. Option names as the user types them.
_OPTION_NAMES = {"wealth_quintile": "wealth", "maternal_edu_lvl": "maternal_edu",
                 "disability_status": "disability"}
_NOTE_ORDER = ["sex", "age", "wealth", "residence", "maternal_edu", "education_level", "disability"]
# The order of the selection warnings (filter_not_served, dimension_absent)
# for one indicator: the dimension order of the spec's selection table, by
# output column; any other dimension after these, in the order handled. The
# same order in R and Stata (#477).
_WARNING_DIM_ORDER = ["sex", "age", "wealth_quintile", "residence", "maternal_edu_lvl",
                      "education_level", "disability_status"]


def _in_dimension_order(tagged):
    """The warnings of ``tagged`` ((column, warning) pairs), sorted by the
    column's place in _WARNING_DIM_ORDER; the sort is stable (#477)."""
    rank = {c: i for i, c in enumerate(_WARNING_DIM_ORDER)}
    ordered = sorted(tagged, key=lambda t: rank.get(t[0].lower(), len(rank)))
    return [w for _, w in ordered]


def _format_default_note(indicator: str, notes) -> str:
    """The defaults note: one line per dimension a default narrowed.

    ``notes`` holds (option, default kept, other values served) triples.
    """
    notes = sorted(notes, key=lambda n: (_NOTE_ORDER.index(n[0]) if n[0] in _NOTE_ORDER
                                         else len(_NOTE_ORDER), n[0]))
    lines = [f"Note: {indicator} - defaults applied; other values are available:"]
    for opt, chosen, others in notes:
        lines.append(f"  {opt}: {chosen} (default); also {' '.join(others)}")
    with_option = [n for n in notes if n[0] in _NOTE_ORDER]
    if with_option:
        opt, _, others = with_option[0]
        lines.append(f'  Select them with the option, e.g. {opt}="{others[0]}", or "ALL" for every value.')
    no_option = [n[0] for n in notes if n[0] not in _NOTE_ORDER]
    if no_option:
        lines.append(f"  {', '.join(no_option)}: no option; raw=True returns every value.")
    return "\n".join(lines)


def _empty_message(status: str, indicator: str, countries=None) -> str:
    """What an empty result marked ``status`` means, in words (the same
    statuses in R's attr(x, "query_status") and Stata's r(query_status))."""
    where = ", ".join(map(str, countries or [])) or "the requested countries"
    if status == "country_not_found":
        # A known code with no data in any year (an unknown code is
        # country_unknown). The same words in R and Stata.
        return (f"{indicator}: no data for {where} in any year; other "
                f"countries have data for this indicator.")
    if status == "country_unknown":
        return (f"{indicator}: no data for {where}, which is not in the "
                f"country list shipped with unicefdata (CL_COUNTRY). Check the "
                f"code: ISO3, or an aggregate code (list_aggregates()).")
    return (f"{indicator}: the data exists, but none of it matches the requested "
            f"disaggregation values (the warning above lists the values served).")


def _parse_selection(value) -> Optional[List[str]]:
    """Normalise a selection to a list of codes, ["ALL"], or None."""
    if value is None:
        return None
    items = value if isinstance(value, (list, tuple, set)) else [value]
    codes: List[str] = []
    for item in items:
        if item is None:
            continue
        for tok in re.split(r"[+,\s]+", str(item).strip()):
            if tok and tok not in codes:
                codes.append(tok)
    if not codes:
        return None
    if any(c.upper() == "ALL" for c in codes):
        return ["ALL"]
    return codes


# Words users type for a dimension's codes (#239). The API serves U, R and _T
# for residence; URBAN and RURAL were passed on unchanged and returned 0 rows
# in all three languages. Matched in any case. R (.SELECTION_WORDS in
# unicef_core.R) and Stata (unicefdata.ado, where it normalises the
# selections) map the same words.
_SELECTION_WORDS = {
    "residence": {"URBAN": "U", "RURAL": "R", "TOTAL": "_T"},
}


def _words_to_codes(col: str, codes: Optional[List[str]]) -> Optional[List[str]]:
    """Replace the words of ``_SELECTION_WORDS`` with the codes they name."""
    words = _SELECTION_WORDS.get(str(col).lower())
    if not words or codes is None or codes == ["ALL"]:
        return codes
    out: List[str] = []
    for c in codes:
        c = words.get(c.upper(), c)
        if c not in out:
            out.append(c)
    return out


def _dimension_absent(indicator: str, dim: str, value, dataflow: Optional[str],
                      served: Optional[List[str]]) -> Optional[Dict[str, str]]:
    """The warning for a selection on a dimension the data does not have.

    The selection is ignored. Its text is issued as a UserWarning, and the
    warning is returned, in the spec's form ({code, message, hint}, code
    dimension_absent), for the result's attrs["warnings"]. None when there is
    nothing to say: no selection, ALL, or _T alone. The same rule and words
    in R (.dimension_absent) and Stata (_unicef_dim_absent) (#463).
    """
    codes = _words_to_codes(dim, _parse_selection(value))
    if not codes or codes == ["ALL"] or [c.upper() for c in codes] == ["_T"]:
        return None
    message = f"{indicator} has no {dim} dimension; the selection {'+'.join(codes)} is ignored"
    if not dataflow or served is None:  # no schema shipped: no hint
        hint = ""
    elif served:
        hint = f"{dataflow} serves {', '.join(served)}"
    else:
        hint = f"{dataflow} has no disaggregation dimension"
    warnings.warn(message, UserWarning, stacklevel=4)
    return {"code": "dimension_absent", "message": message, "hint": hint}


def _filter_not_served(indicator: Optional[str], col: str, missing, served,
                       none_kept: bool) -> Dict[str, str]:
    """The filter_not_served warning: requested codes of ``col`` that are not
    served (spec warning_codes). Said as a UserWarning and returned for the
    result's attrs["warnings"]. The same words in R (.filter_not_served) and
    Stata (_unicef_select_dim) (#468).
    """
    served_txt = " ".join(sorted(map(str, served))) or "(none)"
    prefix = f"{indicator}: " if indicator else ""
    message = "%s%s %s not in the data%s; values served: %s" % (
        prefix, col.lower(), "+".join(map(str, missing)),
        " - returning 0 rows" if none_kept else "", served_txt)
    hint = (f"select from {served_txt}, or ALL for every value" if served
            else "nothing is served for this dimension")
    warnings.warn(message, UserWarning, stacklevel=3)
    return {"code": "filter_not_served", "message": message, "hint": hint}


def _select_codes(df: pd.DataFrame, col: str, requested, notes: List[str],
                  indicator: Optional[str] = None,
                  found: Optional[List[Dict[str, str]]] = None):
    """Apply a selection to column ``col``.

    Returns ``(df, handled)``. ``handled`` is False when the caller should
    apply the dimension's default instead (nothing requested, or only a "_T"
    that is not served). Requested codes that are not served are said, and
    their filter_not_served warning is appended to ``found`` (#468).
    """
    codes = _words_to_codes(col, _parse_selection(requested))
    if codes is None:
        return df, False
    if codes == ["ALL"]:
        notes.append(f"{col}=ALL")
        return df, True
    if df.empty:
        # An earlier selection (or the countries) left no rows: nothing is
        # served to compare with, so no filter_not_served, as R and Stata
        # (_unicef_select_dim stops at _N == 0). Review of #471.
        return df, True
    served = df[col].dropna().unique().tolist()
    by_upper = {str(v).upper(): v for v in served}
    keep = [by_upper[c.upper()] for c in codes if c.upper() in by_upper]
    # Said in upper case, as served and as Stata says them: "q9" is Q9 (#479).
    missing = [c.upper() for c in codes if c.upper() not in by_upper]
    if not keep and all(c.upper() == "_T" for c in codes):
        return df, False
    if missing:
        # A warning, as in R and Stata, and the filter_not_served code (#468).
        # It was a log record, which warnings filters did not see.
        w = _filter_not_served(indicator, col, missing, served, not keep)
        if found is not None:
            found.append(w)
    if not keep:
        return df.iloc[0:0].copy(), True
    notes.append(f"{col}={'+'.join(map(str, keep))}")
    return df[df[col].isin(keep)].copy(), True


# ============================================================================
# Exception Classes
# ============================================================================

class SDMXError(Exception):
    """Base exception for SDMX API errors"""
    pass


class SDMXBadRequestError(SDMXError):
    """HTTP 400: Bad Request - malformed query or invalid parameters"""
    pass


class SDMXAuthenticationError(SDMXError):
    """HTTP 401: Authentication failed"""
    pass


class SDMXForbiddenError(SDMXError):
    """HTTP 403: Access forbidden to resource.

    Structured attributes (v2.8.1, forensic-propagation patch for the v9 Arm B
    HOLD investigation) let callers inspect the response envelope without
    re-issuing the request or substring-sniffing the message:

    - ``response_text``: first 500 chars of the 403 body (Cloudflare / SDMX
      gateway pages often hide the real reason in a banner)
    - ``response_headers``: dict copy of the response headers (CF-Ray,
      Server, Retry-After, X-Request-Id etc. — load-bearing for triage)
    - ``status_code``: 403 when raised by ``_handle_http_error``; defaults
      to ``None`` on direct construction (back-compat). Kept for symmetry
      with the envelope dicts that downstream callers build.
    - ``last_url``: the URL of the request that was rejected

    ``message`` stays the first positional argument, so ``str(err)`` and
    ``err.args[0]`` are unchanged (back-compatible with existing callers
    that only do ``except SDMXForbiddenError``).
    """

    def __init__(self, message, *, response_text=None, response_headers=None,
                 status_code=None, last_url=None):
        super().__init__(message)
        self.response_text = response_text
        self.response_headers = dict(response_headers) if response_headers else {}
        self.status_code = status_code
        self.last_url = last_url


class SDMXNotFoundError(SDMXError):
    """HTTP 404: Resource not found (indicator, country, or dataflow).

    Structured attributes (#D9 / issue #100) let callers branch on the failure
    without substring-sniffing the message:

    - ``code``: the indicator code that was not found
    - ``dataflow``: the primary dataflow actually attempted first (head of the
      fallback cascade; may differ from a caller-supplied ``dataflow`` arg)
    - ``tried_fallbacks``: the ordered list of dataflows attempted in the cascade
    - ``last_url``: the URL of the last request made before giving up

    ``message`` stays the first positional argument, so ``str(err)`` and
    ``err.args[0]`` are unchanged (back-compatible with existing callers).
    """

    def __init__(self, message, *, code=None, dataflow=None,
                 tried_fallbacks=None, last_url=None):
        super().__init__(message)
        self.code = code
        self.dataflow = dataflow
        self.tried_fallbacks = list(tried_fallbacks) if tried_fallbacks else []
        self.last_url = last_url


class SDMXServerError(SDMXError):
    """HTTP 500: Server error on SDMX API side"""
    pass


class SDMXUnavailableError(SDMXError):
    """HTTP 503: Service temporarily unavailable"""
    pass


class SDMXTimeoutError(SDMXError):
    """Request timed out after all retries"""
    pass


def _indicator_key_layout(dimensions) -> Optional[tuple]:
    """Where INDICATOR sits in a dataflow's key (#226).

    ``dimensions`` is the schema's list (each with ``id`` and, usually,
    ``position``). Returns ``(n_before, n_after)``, the number of dimensions
    before and after INDICATOR in key order, or None when the schema has no
    INDICATOR dimension (then the caller keeps its old key). Positions are
    the schema's when every dimension has one, else the list order.
    """
    dims = [d for d in (dimensions or []) if isinstance(d, dict) and d.get("id")]
    if all(isinstance(d.get("position"), int) for d in dims):
        dims = sorted(dims, key=lambda d: d["position"])
    ids = [str(d["id"]).upper() for d in dims]
    if "INDICATOR" not in ids:
        return None
    i = ids.index("INDICATOR")
    return i, len(ids) - i - 1


# The numeric columns of an SDMX CSV. Every other column is read as text.
_SDMX_NUMERIC_COLUMNS = ("OBS_VALUE", "LOWER_BOUND", "UPPER_BOUND")


def read_sdmx_csv(text: str) -> pd.DataFrame:
    """Read an SDMX CSV response: every column as text, then the numbers.

    ``pd.read_csv`` without ``dtype`` guesses each column's type chunk by
    chunk, so a text column that is empty in most rows (COUNTRY_NOTES) came
    back as floats and strings mixed, with a DtypeWarning, and its type
    depended on the size of the response (#350). Here OBS_VALUE and the
    bounds are numbers, as the spec says (docs/ARCHITECTURE.md, section 5);
    TIME_PERIOD is a number when every value is one (annual periods, as
    before), else left as served (monthly ``2020-06``); every other column
    is a string, an empty cell missing.
    """
    df = pd.read_csv(StringIO(text), dtype=str)
    for col in _SDMX_NUMERIC_COLUMNS:
        if col in df.columns:
            df[col] = pd.to_numeric(df[col], errors="coerce")
    if "TIME_PERIOD" in df.columns:
        try:
            df["TIME_PERIOD"] = pd.to_numeric(df["TIME_PERIOD"])
        except (ValueError, TypeError):
            pass
    return df


def _country_column(columns) -> Optional[str]:
    """The column ``countries=`` filters on: REF_AREA, or REF_AREA_ORIG in a
    dataflow that has no REF_AREA (MG_FLOW: the country of origin; #226)."""
    for name in ("REF_AREA", "REF_AREA_ORIG"):
        if name in columns:
            return name
    return None


def _in_countries(df: pd.DataFrame, columns, countries) -> "pd.Series":
    """The rows ``countries=`` keeps: those whose country column holds a
    requested code, or whose REF_AREA_PARENT does (#226).

    ``columns`` are the country column and the parent column, by the names
    the frame has (served or cleaned); those it lacks are ignored. Six
    dataflows have REF_AREA_PARENT. In the subnational ones
    (EDUCATION_FLS_SUBNATIONAL, CME_SUBNATIONAL, PT_CM_SUBNATIONAL,
    WASH_HOUSEHOLD_SUBNAT) REF_AREA is the region and the parent its country,
    so a country code found nothing. In FUNCTIONAL_DIFF the parent repeats
    REF_AREA, except Pakistan's rows: four provincial MICS surveys
    (PKMICS2020901428, ...) with parent PAK, which countries=["PAK"] now finds
    (live, 6 Dec 2026; PT_CONFLICT serves no data). Codes are compared
    upper-cased, as in R and Stata (JP, 6 Dec 2026: all six dataflows). As R's
    .in_countries and Stata's _unicef_keep_countries.
    """
    wanted = {str(c).upper() for c in countries}
    mask = pd.Series(False, index=df.index)
    for col in columns:
        if col and col in df.columns:
            mask |= df[col].astype(str).str.upper().isin(wanted)
    return mask


# ============================================================================
# UNICEF SDMX Client
# ============================================================================

class UNICEFSDMXClient:
    """
    Client for UNICEF SDMX REST API
    
    Provides methods to fetch indicator data from UNICEF's SDMX data repository
    with comprehensive error handling, automatic retries, and data cleaning.
    
    Attributes:
        base_url (str): Base URL for SDMX API endpoint
        agency (str): Data agency identifier (default: 'UNICEF')
        default_dataflow (str): Default dataflow identifier (default: 'GLOBAL_DATAFLOW')
        version (str): Dataflow version (default: '1.0')
        session (requests.Session): HTTP session for connection pooling
    
    SDMX API Error Reference:
        - 400 Bad Request: Invalid parameters or malformed query
        - 401 Unauthorized: Authentication failed (if API requires key)
        - 403 Forbidden: Access denied to the requested resource
        - 404 Not Found: Indicator or dataflow doesn't exist
        - 500 Server Error: SDMX API server issue
        - 503 Service Unavailable: API temporarily down
    
    Example:
        >>> client = UNICEFSDMXClient()
        >>> df = client.fetch_indicator('CME_MRY0T4', countries=['USA', 'BRA'])
    """

    # Critical columns for metadata="light" mode (cross-platform consistency)
    CRITICAL_COLUMNS = [
        'iso3', 'country', 'period', 'geo_type',
        'indicator', 'indicator_name',
        'value', 'unit', 'unit_name',
        'sex', 'age', 'wealth_quintile', 'residence', 'maternal_edu_lvl',
        'education_level', 'disability_status',
        'lower_bound', 'upper_bound',
        'obs_status', 'obs_status_name',
        'data_source', 'data_source_priority', 'ref_period', 'country_notes',
        'time_detail', 'current_age'
    ]

    def __init__(
        self,
        base_url: str = "https://sdmx.data.unicef.org/ws/public/sdmxapi/rest",
        agency: str = "UNICEF",
        default_dataflow: str = "GLOBAL_DATAFLOW",
        version: str = "1.0",
        metadata_dir: Optional[str] = None,
        timeout: int = 120
    ):
        """
        Initialize UNICEF SDMX client

        Args:
            base_url: Base URL for SDMX API endpoint
            agency: Data agency identifier (default: 'UNICEF')
            default_dataflow: Default dataflow identifier
            version: Dataflow version (default: '1.0')
            metadata_dir: Path to metadata directory with canonical YAML files
            timeout: Request timeout in seconds (default: 120)
        """
        self.base_url = base_url
        self.agency = agency
        self.default_dataflow = default_dataflow
        self.version = version
        self.timeout = timeout
        self.session = requests.Session()
        self.metadata_manager = MetadataManager(metadata_dir=metadata_dir)
        # Track last request for debugging/parity checks
        self._last_url: Optional[str] = None
        self._last_params: Optional[Dict[str, str]] = None
        # Load comprehensive indicators metadata (primary source)
        self._indicators_metadata = self._load_indicators_metadata()
        # Load canonical fallback sequences (fallback for indicators not in metadata)
        self._fallback_sequences = self._load_canonical_fallback_sequences()
        # Load region/aggregate codes for geo_type classification
        self._region_codes: Set[str] = self._load_region_codes()
        
        # Set default headers with dynamic User-Agent
        try:
            from unicefdata import __version__
            import platform
            py_ver = platform.python_version()
            system = platform.system()
            ua = f"unicefData-Python/{__version__} (Python/{py_ver}; {system}) (+https://github.com/unicef-drp/unicefData)"
        except Exception:
            ua = 'unicefData-Python/unknown (+https://github.com/unicef-drp/unicefData)'
        self.session.headers.update({
            'User-Agent': ua,
            'Accept-Encoding': 'gzip, deflate',
            'Accept-Language': 'en',
        })

    def _load_indicators_metadata(self) -> Dict[str, dict]:
        """
        Load comprehensive indicators metadata from canonical YAML file.
        
        This enables direct dataflow lookup by indicator code instead of using
        prefix-based fallback sequences. Much faster (O(1) vs trying multiple dataflows).
        
        Priority:
        1. Metadata directory (from MetadataManager)
        2. Workspace root metadata/current/
        3. Stata src folder (canonical source in private -dev repo)
        4. Fallback to empty dict (uses prefix fallback method if not available)
        
        Returns:
            Dict mapping indicator code -> {dataflow: str, ...metadata}
        """
        import yaml
        import os
        
        candidates = []
        
        # Add metadata_dir if available
        if self.metadata_manager.metadata_dir:
            candidates.append(
                os.path.join(self.metadata_manager.metadata_dir, '_unicefdata_indicators_metadata.yaml')
            )
        
        # Add bundled metadata inside the package (unicefdata/metadata/current/)
        package_dir = os.path.dirname(__file__)
        candidates.append(
            os.path.join(package_dir, 'metadata', 'current', '_unicefdata_indicators_metadata.yaml')
        )

        # Add workspace locations (dev mode)
        try:
            package_root = os.path.abspath(os.path.join(package_dir, '..', '..'))
            candidates.extend([
                os.path.join(package_root, 'metadata', 'current', '_unicefdata_indicators_metadata.yaml'),
                os.path.join(package_root, 'stata', 'src', '_', '_unicefdata_indicators_metadata.yaml'),
            ])
        except Exception:
            pass
        
        # Try each candidate
        for candidate in candidates:
            if os.path.exists(candidate):
                try:
                    with open(candidate, 'r', encoding='utf-8') as f:
                        data = yaml.safe_load(f)
                        if data and 'indicators' in data:
                            logger.info(f"Loaded comprehensive indicators metadata from: {candidate}")
                            # Coerce 'dataflows' str -> list[str] (#A1 / issue #94)
                            # so the client cache never exposes a bare-string dataflow.
                            from unicefdata.unicefdata import _normalize_dataflows_field
                            return _normalize_dataflows_field(data['indicators'])
                except Exception as e:
                    logger.warning(f"Error loading {candidate}: {e}. Trying next location...")
        
        # No metadata file found - will fall back to prefix-based logic
        logger.debug("No comprehensive indicators metadata found. Will use prefix-based fallback sequences.")
        return {}

    def _load_canonical_fallback_sequences(self) -> Dict[str, list]:
        """
        Load canonical fallback sequences from shared YAML file.
        
        Used as fallback when comprehensive indicators metadata is not available.
        
        Priority:
        1. Metadata directory (from MetadataManager)
        2. Workspace root metadata/current/
        3. Stata src folder (canonical source in private -dev repo)
        4. Hardcoded defaults (backward compatibility)
        
        This ensures Python, R, and Stata all use identical dataflow resolution.
        """
        import yaml
        import os
        
        candidates = []
        
        # Add metadata_dir if available
        if self.metadata_manager.metadata_dir:
            candidates.append(
                os.path.join(self.metadata_manager.metadata_dir, '_dataflow_fallback_sequences.yaml')
            )
        
        # Add bundled metadata inside the package (unicefdata/metadata/current/)
        package_dir = os.path.dirname(__file__)
        candidates.append(
            os.path.join(package_dir, 'metadata', 'current', '_dataflow_fallback_sequences.yaml')
        )

        # Add workspace locations (dev mode)
        try:
            package_root = os.path.abspath(os.path.join(package_dir, '..', '..'))
            candidates.extend([
                os.path.join(package_root, 'metadata', 'current', '_dataflow_fallback_sequences.yaml'),
                os.path.join(package_root, 'stata', 'src', '_', '_dataflow_fallback_sequences.yaml'),
            ])
        except Exception:
            pass
        
        # Try each candidate
        for candidate in candidates:
            if os.path.exists(candidate):
                try:
                    with open(candidate, 'r', encoding='utf-8') as f:
                        data = yaml.safe_load(f)
                        if data and 'fallback_sequences' in data:
                            logger.info(f"Loaded canonical fallback sequences from: {candidate}")
                            return data['fallback_sequences']
                except Exception as e:
                    logger.warning(f"Error loading {candidate}: {e}. Trying next location...")
        
        # Hardcoded fallback (backward compatibility)
        logger.warning(
            "Could not load canonical _dataflow_fallback_sequences.yaml. "
            "Using hardcoded defaults. To use latest metadata, ensure "
            "metadata/current/_dataflow_fallback_sequences.yaml exists."
        )
        return {
            'CME': ['CME', 'CME_DF_2021_WQ', 'GLOBAL_DATAFLOW'],
            'COD': ['CAUSE_OF_DEATH', 'CME', 'GLOBAL_DATAFLOW'],
            'ED': ['EDUCATION_UIS_SDG', 'EDUCATION', 'GLOBAL_DATAFLOW'],
            'PT': ['PT', 'PT_CM', 'PT_FGM', 'GLOBAL_DATAFLOW'],
            'NT': ['NUTRITION', 'GLOBAL_DATAFLOW'],
            'WS': ['WASH_HOUSEHOLDS', 'WASH_SCHOOLS', 'WASH_HEALTHCARE_FACILITY', 'GLOBAL_DATAFLOW'],
            'HVA': ['HIV_AIDS', 'GLOBAL_DATAFLOW'],
            'IM': ['IMMUNISATION', 'GLOBAL_DATAFLOW'],
            'MNCH': ['MNCH', 'GLOBAL_DATAFLOW'],
            'ECD': ['ECD', 'GLOBAL_DATAFLOW'],
            'PV': ['CHLD_PVTY', 'GLOBAL_DATAFLOW'],
            'DM': ['DM', 'GLOBAL_DATAFLOW'],
            'MG': ['GLOBAL_DATAFLOW'],
            'FP': ['GLOBAL_DATAFLOW'],
            'GN': ['GENDER', 'GLOBAL_DATAFLOW'],
            'SPP': ['SOC_PROTECTION', 'GLOBAL_DATAFLOW'],
            'WT': ['PT', 'GLOBAL_DATAFLOW'],
            'FD': ['EDUCATION', 'EDUCATION_FLS', 'GLOBAL_DATAFLOW'],
            'TRGT': ['CHILD_RELATED_SDG', 'GLOBAL_DATAFLOW'],
            'ECON': ['ECONOMIC', 'GLOBAL_DATAFLOW'],
            'DEFAULT': ['GLOBAL_DATAFLOW'],
        }

    def _load_region_codes(self) -> Set[str]:
        """
        Load aggregate/region ISO3 codes from canonical YAML.

        Priority order mirrors Stata: metadata_dir, workspace metadata/current,
        and the canonical Stata source under stata/src/_. Returns an empty set
        if no file can be loaded.
        """
        candidates = []

        if self.metadata_manager.metadata_dir:
            candidates.append(
                os.path.join(self.metadata_manager.metadata_dir, '_unicefdata_regions.yaml')
            )

        # Add bundled metadata inside the package (unicefdata/metadata/current/)
        package_dir = os.path.dirname(__file__)
        candidates.append(
            os.path.join(package_dir, 'metadata', 'current', '_unicefdata_regions.yaml')
        )

        try:
            package_root = os.path.abspath(os.path.join(package_dir, '..', '..'))
            candidates.extend([
                os.path.join(package_root, 'metadata', 'current', '_unicefdata_regions.yaml'),
                os.path.join(package_root, 'stata', 'src', '_', '_unicefdata_regions.yaml'),
            ])
        except Exception:
            pass

        codes: Set[str] = set()
        for candidate in candidates:
            if os.path.exists(candidate):
                try:
                    with open(candidate, 'r', encoding='utf-8') as f:
                        data = yaml.safe_load(f)
                        if data and 'regions' in data and isinstance(data['regions'], dict):
                            codes = set(data['regions'].keys())
                            logger.info(f"Loaded aggregate/region codes from: {candidate} ({len(codes)} codes)")
                            break
                except Exception as e:
                    logger.warning(f"Error loading {candidate}: {e}. Trying next location...")

        if not codes:
            logger.warning(
                "Could not load _unicefdata_regions.yaml. geo_type will fall back to the "
                "country-aggregates store and the code-shape rule. "
                "Ensure metadata/current/_unicefdata_regions.yaml is available for parity with Stata/R."
            )

        # CL_WORLD_REGIONS misses whole families the warehouse serves (AU, AUREC,
        # SDGRC, UNICEF_ROSA, ...). The country-aggregates store synced from the
        # Country-and-Region-Metadata ETL carries them; union the two so the
        # same codes are aggregates in Python, R and Stata.
        try:
            from unicefdata.aggregates import aggregate_codes
            extra = aggregate_codes()
            if extra:
                codes |= extra
                logger.info(f"Added {len(extra)} aggregate codes from the country-aggregates store")
        except Exception as e:  # pragma: no cover - store always ships
            logger.warning(f"Country-aggregates store unavailable for geo_type: {e}")
        return codes

    def _get_fallback_dataflows(self, indicator_code: str, primary_dataflow: str) -> list:
        """
        Get ordered list of fallback dataflows for an indicator.
        
        Uses comprehensive indicators metadata (direct lookup) or falls back to
        prefix-based sequences. This ensures all platforms use identical logic.
        
        Args:
            indicator_code: Indicator code (e.g., 'CME_MRY0T4')
            primary_dataflow: Primary dataflow to try first
        
        Returns:
            Ordered list of dataflows to try, starting with primary_dataflow
        """
        candidates = [primary_dataflow]
        
        # Priority 1: Direct lookup in comprehensive indicators metadata
        if indicator_code in self._indicators_metadata:
            meta = self._indicators_metadata[indicator_code]
            if 'dataflow' in meta:
                dataflow = meta['dataflow']
                if dataflow != primary_dataflow and dataflow not in candidates:
                    candidates.append(dataflow)
                logger.debug(
                    f"Found indicator {indicator_code} in metadata: dataflow={dataflow}"
                )
                return candidates
        
        # Priority 2: Prefix-based fallback sequences (fallback for indicators not in metadata)
        prefix = indicator_code.split('_')[0].upper()
        if prefix in self._fallback_sequences:
            fallbacks = self._fallback_sequences[prefix]
        else:
            # Unknown prefix: use DEFAULT sequence
            fallbacks = self._fallback_sequences.get('DEFAULT', ['GLOBAL_DATAFLOW'])
        
        # Add fallback flows
        for flow in fallbacks:
            if flow != primary_dataflow and flow not in candidates:
                candidates.append(flow)
        
        logger.debug(
            f"Using fallback sequence for {indicator_code} (prefix={prefix}): {candidates}"
        )
        return candidates

    def _build_schema_aware_key(
        self,
        indicator_code: str,
        dataflow: str,
        sex_disaggregation: str = "_T",
        nofilter: bool = False,
        totals: bool = False,
    ) -> str:
        """
        Build SDMX data key using schema-aware dimension construction.
        
        This method dynamically extracts dimension structure from dataflow schema
        and constructs an efficient pre-fetch filter key with explicit dimension values.
        
        When nofilter=True:
            Constructs: .{INDICATOR}.... (all values for all dimensions)
            Server returns ALL disaggregations, 50-100x more data
        
        When totals=True (and nofilter=False):
            Constructs: .{INDICATOR}._T._T._T... using schema (one _T per known dimension)
            Ensures explicit totals filtering across all dimensions

        Special case: WS_HCF_* indicators expand HCF_TYPE and RESIDENCE dimensions.
        
        Args:
            indicator_code: UNICEF indicator code
            dataflow: Dataflow name (CME, GLOBAL_DATAFLOW, WASH_HEALTHCARE_FACILITY, etc.)
            sex_disaggregation: Sex filter ('_T' for total, 'F' for female, 'M' for male)
                Only used when nofilter=False
            nofilter: If True, fetch all disaggregations (empty string for dims)
                If False (default), use _T for all dimensions (pre-fetch filtering)
        
        Returns:
            SDMX data key string for URL construction
        """
        # Load schema to get dimension structure and ordering
        schema = self.metadata_manager.get_schema(dataflow) or {}
        dimensions = schema.get("dimensions", [])
        
        # Handle special case: WS_HCF_* indicators in WASH_HEALTHCARE_FACILITY
        if indicator_code.upper().startswith("WS_HCF_") and dataflow == "WASH_HEALTHCARE_FACILITY":
            # Map indicator prefix to service type
            tail = indicator_code.upper().split("WS_HCF_")[1]
            service_type_map = {
                "W-": "WAT",    # Water
                "S-": "SAN",    # Sanitation
                "H-": "HYG",    # Hygiene
                "WM-": "HCW",   # Healthcare workers
                "C-": "CLEAN"   # Cleaning
            }
            service_type = next(
                (v for prefix, v in service_type_map.items() if tail.startswith(prefix)),
                ""
            )
            
            # Extract dimension lists from schema
            dims_dict = {d.get("id"): d for d in dimensions}
            
            hcf_vals = []
            res_vals = []
            
            if "HCF_TYPE" in dims_dict and dims_dict["HCF_TYPE"].get("values"):
                hcf_vals = dims_dict["HCF_TYPE"]["values"]
            else:
                hcf_vals = ["_T", "NON_HOS", "HOS", "GOV", "NON_GOV"]
            
            if "RESIDENCE" in dims_dict and dims_dict["RESIDENCE"].get("values"):
                res_vals = dims_dict["RESIDENCE"]["values"]
            else:
                res_vals = ["_T", "U", "R"]
            
            hcf_part = "+".join(hcf_vals)
            res_part = "+".join(res_vals)
            
            # REF_AREA left empty for all countries
            # Key order per schema: REF_AREA.INDICATOR.SERVICE_TYPE.HCF_TYPE.RESIDENCE
            if service_type:
                return f".{indicator_code}.{service_type}.{hcf_part}.{res_part}"
            else:
                # Fallback: no service_type mapping found
                return f".{indicator_code}..{hcf_part}.{res_part}"
        
        # The indicator goes where the schema puts INDICATOR (#226). Most
        # dataflows start REF_AREA.INDICATOR, and for them the key is what it
        # was: .{INDICATOR}... Some put other dimensions first:
        # EDUCATION_FLS_SUBNATIONAL (REF_AREA.REF_AREA_PARENT.INDICATOR),
        # MG_FLOW (REF_AREA_ORIG.REF_AREA_DEST.INDICATOR), HAZARD_*
        # (ISO3_PARENT.REF_AREA.INDICATOR). Each dimension before INDICATOR
        # gets an empty position (all values), so the code lands third there;
        # in the second position the API answered 404.
        layout = _indicator_key_layout(dimensions)
        if layout is not None:
            n_before, n_after = layout
            lead = "." * n_before
            if nofilter:
                return lead + indicator_code + "." * n_after
            if totals:
                return lead + indicator_code + "._T" * max(n_after, 1)
            return lead + indicator_code + "."

        # A schema with no INDICATOR dimension, or none at all: the key as
        # before, with the indicator second.
        # Standard case: Use R's simpler approach
        # R uses: .INDICATOR. without dimension wildcards
        # This lets the server decide which dimensions to include
        # Python's schema-aware ._T._T._T approach caused 404s for some dataflows

        # For nofilter mode, use empty strings for all dimensions (fetch all disaggregations)
        if nofilter:
            key_parts = [indicator_code]
            for dim in dimensions:
                dim_id = dim.get("id")
                # Skip REF_AREA and INDICATOR (handled specially)
                if dim_id in ["REF_AREA", "INDICATOR"]:
                    continue
                # Empty string = all values for this dimension
                key_parts.append("")
            return "." + ".".join(key_parts)
        
        # For filtered mode (default):
        if totals:
            # Explicit totals per known dimensions (exclude REF_AREA and INDICATOR)
            dim_ids = [d.get("id") for d in dimensions if d.get("id") not in ["REF_AREA", "INDICATOR"]]
            key_suffix = ""
            if len(dim_ids) > 0:
                key_suffix = "." + ".".join(["_T" for _ in dim_ids])
            else:
                # Fallback: apply single _T when schema unavailable
                key_suffix = "._T"
            return f".{indicator_code}{key_suffix}"
        # Default: R's simple .INDICATOR. pattern (no explicit wildcards)
        return f".{indicator_code}."

    def fetch_indicator(
        self,
        indicator_code: str,
        countries: Optional[List[str]] = None,
        start_year: Optional[int] = None,
        end_year: Optional[int] = None,
        dataflow: Optional[str] = None,
        sex_disaggregation: Optional[Union[str, List[str]]] = SEX_DEFAULT,
        # Keyword-only from here on: age_filter is new and precedes dim_filters,
        # so a positional dim_filters would silently bind to age_filter and
        # filter on the wrong dimension. A TypeError is the better failure.
        *,
        age_filter: Optional[Union[str, List[str]]] = None,
        dim_filters: Optional[Dict[str, Union[str, List[str]]]] = None,
        nofilter: bool = False,
        totals: bool = False,
        max_retries: int = 3,
        return_raw: bool = False,
        dropna: bool = True,
        labels: str = "id",
        metadata: str = "light",
    ) -> pd.DataFrame:
        """
        Fetch data for a specific indicator using CSV format
        
        This is the main method for downloading indicator data from UNICEF SDMX API.
        
        Args:
            indicator_code: UNICEF indicator code (e.g., 'CME_MRY0T4' for under-5 mortality)
                See: https://data.unicef.org/ for available indicators
            countries: List of ISO 3166-1 alpha-3 country codes (e.g., ['ALB', 'USA']).
                If None, fetches ALL countries.
            start_year: Starting year for data (e.g., 2015). If None, fetches from earliest available.
            end_year: Ending year for data (e.g., 2023). If None, fetches up to latest available.
            dataflow: SDMX dataflow name (e.g., 'CME', 'NUTRITION').
                If None, auto-detected from indicators metadata then prefix sequences.
            sex_disaggregation: Sex filter for data ('_T' for total, 'F' for female, 'M' for male)
                Default: '_T' (total population). Ignored if nofilter=True.
            age_filter: Age (AGE dimension) filter. None (default) runs the
                auto-collapse heuristic that picks a total age band. Pass an
                SDMX AGE code (e.g. 'Y0T14') or a list of codes to pin the
                result to those bands, or the literal 'all' to skip the
                auto-collapse and keep every AGE row.
            dim_filters: Optional per-dimension overrides for the remaining
                disaggregation columns (wealth_quintile, residence,
                maternal_edu_lvl, education_level, ethnic_group,
                disability_status), filtering to the requested value instead
                of collapsing to the dimension total.
            nofilter: If True, fetches ALL disaggregations (50-100x more data).
                Default: False.
            totals: If True (and nofilter=False), explicitly append _T for each known
                dimension using schema to ensure totals across all dimensions.
            max_retries: Number of retry attempts on failure (default: 3)
            return_raw: If True, returns raw DataFrame without cleaning (default: False)
            dropna: If True (default), drops rows with missing values
            labels: Column label format. Options: "id" (codes only, default), "both" (codes + labels), "none"
                Default: "id" for cross-platform consistency with R and Stata
            metadata: Column selection mode. Options: "light" (critical columns only, default), "full" (all columns)
                Default: "light" returns ~23 critical columns for cross-platform consistency with R and Stata
        
        Returns:
            pandas.DataFrame with indicator data, or empty DataFrame on error.

        Column schema (cross-platform parity):
            This client requests SDMX with `labels=id` (codes-only) and returns
            code columns without duplicate human-readable label columns. The
            resulting column structure aligns with the default R and Stata
            implementations (codes-only by default). Human-readable labels can
            be joined from metadata if needed.
            
        Raises:
            SDMXBadRequestError: Invalid indicator or country codes
            SDMXNotFoundError: Indicator or country not found in database
            SDMXServerError: SDMX API server error
            
        Example:
            >>> client = UNICEFSDMXClient()
            >>> 
            >>> # Fetch under-5 mortality for Albania and USA, 2015-2023 (totals only)
            >>> df = client.fetch_indicator(
            ...     'CME_MRY0T4',
            ...     countries=['ALB', 'USA'],
            ...     start_year=2015,
            ...     end_year=2023
            ... )
            >>> 
            >>> # Fetch ALL disaggregations (sex/age/wealth/etc)
            >>> df = client.fetch_indicator(
            ...     'CME_MRY0T4',
            ...     countries=['ALB', 'USA'],
            ...     start_year=2015,
            ...     end_year=2023,
            ...     nofilter=True
            ... )
            >>> 
            >>> # Fetch all countries, all years
            >>> df = client.fetch_indicator('NT_ANT_HAZ_NE2_MOD')
        """
        
        # Country and aggregate codes are case-insensitive, as in R and Stata:
        # normalise once so validation and the post-fetch REF_AREA filter agree.
        # Normalise to the codelist's own spelling, not to upper case: a few
        # REF_AREA codes carry lower-case letters (UNSDG_OCEANIAexAUSNZL), and an
        # upper-cased one is neither a known code nor what the warehouse serves.
        if isinstance(countries, list):
            countries = [self._canonical_area_code(c) if isinstance(c, str) else c
                         for c in countries]

        # Validate inputs
        self._validate_inputs(indicator_code, countries, start_year, end_year)
        
        # Use provided dataflow or auto-detect from metadata/prefix sequences
        if dataflow:
            current_dataflow = dataflow
        elif indicator_code in self._indicators_metadata:
            meta = self._indicators_metadata[indicator_code]
            meta_df = meta.get('dataflow') or meta.get('dataflows')
            if isinstance(meta_df, list):
                meta_df = meta_df[0] if meta_df else None
            current_dataflow = meta_df if meta_df else self.default_dataflow
        else:
            prefix = indicator_code.split('_')[0].upper() if '_' in indicator_code else indicator_code[:2].upper()
            seq = self._fallback_sequences.get(prefix, self._fallback_sequences.get('DEFAULT', [self.default_dataflow]))
            current_dataflow = seq[0] if seq else self.default_dataflow
        # Special-case mapping for indicators requiring specific dataflows
        # WS_HCF_H-L should use the WASH_HEALTHCARE_FACILITY dataflow to expose service_type/hcf_type
        if indicator_code.upper() == "WS_HCF_H-L" and (not dataflow or dataflow == self.default_dataflow):
            current_dataflow = "WASH_HEALTHCARE_FACILITY"
        
        # Validate filters against schema
        # We construct a filter dict from the arguments
        # Note: 'countries' is handled post-fetch in this implementation, so we don't validate it here as a pre-fetch filter
        # But 'sex_disaggregation' is used in _clean_dataframe, so we can validate it.
        # 'indicator_code' is part of the key.
        
        filters_to_validate = {
            'INDICATOR': indicator_code,
        }
        # Sex is not checked here. A dataflow without SEX gets the
        # dimension_absent warning after the fetch (_dimension_absent), as in
        # R and Stata; checking it here as well said it twice, in other words,
        # and on every fallback dataflow tried (#462, #463).

        warnings =self.metadata_manager.validate_filters(filters_to_validate, current_dataflow)
        for w in warnings:
            logger.warning(w)
        
        # Build data query using schema-aware dimension construction
        # Dynamically extract dimension structure from dataflow schema to construct efficient pre-fetch filters
        data_key = self._build_schema_aware_key(
            indicator_code, 
            current_dataflow, 
            sex_disaggregation,
            nofilter,
            totals
        )
        
        # Build URL
        url = f"{self.base_url}/data/{self.agency},{current_dataflow},{self.version}/{data_key}"
        
        # Validate labels parameter
        if labels not in ["id", "both", "none"]:
            raise ValueError(f"labels must be 'id', 'both', or 'none', got '{labels}'")

        # Validate metadata parameter
        if metadata not in ["light", "full"]:
            raise ValueError(f"metadata must be 'light' or 'full', got '{metadata}'")

        # Build query parameters
        # Default: request codes only to avoid duplicate label columns (cross-platform consistency)
        # SDMX will return code values; human-readable labels can be added client-side if needed
        params = {"format": "csv", "labels": labels}
        if start_year:
            params["startPeriod"] = str(start_year)
        if end_year:
            params["endPeriod"] = str(end_year)
        # Save for external inspection
        self._last_url = url
        self._last_params = params.copy()
        
        # Log request details
        if countries and len(countries) > 0:
            logger.info(
                f"Fetching {indicator_code} for {len(countries)} countries "
                f"(will filter post-fetch)"
            )
        else:
            logger.info(f"Fetching {indicator_code} for ALL countries")
        
        # The last HTTP status other than 400/401/403/404 (those raise at
        # once): a 429, a 5xx. When the retries run out it is raised, not
        # returned as an empty frame. #207.
        last_status = None

        # Retry loop
        for attempt in range(max_retries):
            try:
                logger.info(
                    f"API request attempt {attempt + 1}/{max_retries}: {indicator_code}"
                )
                logger.debug(f"URL: {url}")
                logger.debug(f"Params: {params}")
                # Build complete URL with query parameters for easy browser testing
                param_str = "&".join([f"{k}={v}" for k, v in params.items()])
                complete_url = f"{url}?{param_str}" if param_str else url
                logger.info(f"Requesting SDMX CSV: {complete_url}")
                
                # Make request
                response = self.session.get(url, params=params, timeout=self.timeout)
                response.raise_for_status()
                
                # Parse CSV response
                df = read_sdmx_csv(response.text)
                
                # Validate against schema
                self.metadata_manager.validate_dataframe(df, current_dataflow)
                
                if return_raw:
                    logger.info(f"Successfully fetched {len(df)} raw observations")
                    return self._filter_raw(
                        df, indicator_code, countries, sex_disaggregation,
                        age_filter, dim_filters, dataflow=current_dataflow,
                    )
                
                # Clean and filter data
                df = self._clean_dataframe(
                    df,
                    indicator_code,
                    countries,
                    sex_disaggregation,
                    age_filter=age_filter,
                    dropna=dropna,
                    dataflow=current_dataflow,
                    dim_filters=dim_filters,
                )

                # Apply column filtering based on metadata parameter
                if metadata == "light" and not df.empty:
                    # Keep only critical columns that exist in the dataframe
                    available_critical = [col for col in self.CRITICAL_COLUMNS if col in df.columns]
                    # ...and any other dimension that still varies: dropping it
                    # would make distinct series look like duplicate rows.
                    varying = [col for col in self._other_dimension_columns(current_dataflow, df)
                               if col not in available_critical and df[col].nunique(dropna=True) > 1]
                    df = df[available_critical + varying]
                    logger.debug(f"metadata=light: kept {len(available_critical)}/{len(self.CRITICAL_COLUMNS)} critical columns")

                logger.info(
                    f"Successfully fetched and cleaned {len(df)} observations "
                    f"for {df['iso3'].nunique()} countries"
                )
                return df
                
            except requests.exceptions.HTTPError as e:
                self._handle_http_error(e, indicator_code, attempt, max_retries)
                last_status = e.response.status_code
                if attempt < max_retries - 1:
                    sleep_time = 2 ** attempt
                    logger.info(f"Retrying in {sleep_time} seconds...")
                    time.sleep(sleep_time)
                    
            except requests.exceptions.Timeout:
                logger.warning(
                    f"Timeout on attempt {attempt + 1}/{max_retries}: "
                    f"API did not respond within {self.timeout} seconds"
                )
                if attempt < max_retries - 1:
                    time.sleep(2 ** attempt)
                else:
                    raise SDMXTimeoutError(
                        f"Request timed out after {max_retries} attempts "
                        f"({self.timeout}s each). Indicator: {indicator_code}"
                    )
                    
            except requests.exceptions.ConnectionError as e:
                logger.warning(
                    f"Connection error on attempt {attempt + 1}/{max_retries}: {e}"
                )
                if attempt < max_retries - 1:
                    time.sleep(2 ** attempt)
                else:
                    # Raised, as in R (an error) and Stata (r(631)): an
                    # empty frame could not be told from "no data". #207.
                    raise SDMXServerError(
                        f"Request failed: no connection to the SDMX API after "
                        f"{max_retries} attempts ({e}). Indicator: {indicator_code}. "
                        f"This is not a 'not found'; check the connection and "
                        f"try again."
                    )
                    
            except pd.errors.ParserError as e:
                logger.error(
                    f"Failed to parse CSV response: {e}. "
                    f"The API may have returned an error page instead of data."
                )
                return pd.DataFrame()
                
            except Warning:
                # A warning the caller turned into an error
                # (warnings.simplefilter("error")) is theirs, not a failed
                # response: retrying it lost the served rows and returned an
                # empty frame. (#203 review.)
                raise

            except Exception as e:
                logger.error(
                    f"Unexpected error processing response: {type(e).__name__}: {e}"
                )
                if attempt < max_retries - 1:
                    time.sleep(2 ** attempt)
                else:
                    return pd.DataFrame()
        
        if last_status is not None:
            # A 429 (rate limit) or a 5xx after every retry: an error, as in R
            # (httr's http_<code>) and Stata (r(631)). It returned an empty
            # frame with no status, which a caller could not tell from a
            # valid empty result. #207.
            cls = SDMXUnavailableError if last_status == 503 else SDMXServerError
            raise cls(
                f"Request failed: HTTP {last_status} after {max_retries} attempts "
                f"for '{indicator_code}' ({getattr(self, '_last_url', '')}). "
                f"The server refused or failed the request; this is not a "
                f"'not found'. Try again later."
            )
        return pd.DataFrame()

    def fetch_multiple_indicators(
        self,
        indicator_codes: List[str],
        countries: Optional[List[str]] = None,
        start_year: Optional[int] = None,
        end_year: Optional[int] = None,
        dataflow: Optional[str] = None,
        combine: bool = True,
    ) -> Union[pd.DataFrame, dict]:
        """
        Fetch multiple indicators at once
        
        Args:
            indicator_codes: List of indicator codes to fetch
            countries: List of country codes (None = all countries)
            start_year: Start year for all indicators
            end_year: End year for all indicators
            dataflow: Dataflow to use for all indicators
            combine: If True, combine into single DataFrame; if False, return dict
        
        Returns:
            Single DataFrame (if combine=True) or dict of DataFrames (if combine=False)
            
        Example:
            >>> indicators = ['CME_MRY0T4', 'NT_ANT_HAZ_NE2_MOD', 'IM_DTP3']
            >>> df = client.fetch_multiple_indicators(
            ...     indicators,
            ...     countries=['ALB', 'USA'],
            ...     start_year=2015
            ... )
        """
        results = {}
        
        for indicator in indicator_codes:
            logger.info(f"Fetching indicator {indicator}...")
            df = self.fetch_indicator(
                indicator,
                countries=countries,
                start_year=start_year,
                end_year=end_year,
                dataflow=dataflow,
            )
            
            if not df.empty:
                results[indicator] = df
            else:
                logger.warning(f"No data retrieved for {indicator}")
        
        if combine:
            if results:
                combined_df = pd.concat(results.values(), ignore_index=True)
                logger.info(
                    f"Combined {len(results)} indicators into single DataFrame "
                    f"with {len(combined_df)} total observations"
                )
                return combined_df
            else:
                logger.warning("No data retrieved for any indicator")
                return pd.DataFrame()
        else:
            return results
    
    def _flow_dimensions(self, dataflow: Optional[str]) -> Optional[List[str]]:
        """The dimensions of ``dataflow`` other than area, indicator and time, lower case.

        In schema order; for the hint of the dimension_absent warning ("CME
        serves sex, wealth_quintile"). None when the schema is not shipped.
        """
        if not dataflow:
            return None
        try:
            schema = self.metadata_manager.get_schema(dataflow)
        except Exception:  # pragma: no cover - defensive
            return None
        if not schema:
            return None
        skip = {"REF_AREA", "COUNTRY", "INDICATOR", "TIME_PERIOD"}
        return [d["id"].lower() for d in schema.get("dimensions", [])
                if isinstance(d, dict) and d.get("id") and d["id"] not in skip]

    def _other_dimension_columns(self, dataflow: Optional[str], df: pd.DataFrame) -> List[str]:
        """Dimension columns of ``dataflow`` present in ``df``, other than area, indicator and time.

        Names are as ``_clean_dataframe`` renames them (lower case). Empty when
        the dataflow's schema is not available.
        """
        if not dataflow:
            return []
        try:
            schema = self.metadata_manager.get_schema(dataflow) or {}
        except Exception:  # pragma: no cover - defensive
            return []
        skip = {"REF_AREA", "COUNTRY", "INDICATOR", "TIME_PERIOD"}
        cols = []
        for dim in schema.get("dimensions", []):
            dim_id = dim.get("id") if isinstance(dim, dict) else None
            if dim_id and dim_id not in skip and dim_id.lower() in df.columns:
                cols.append(dim_id.lower())
        return cols

    def _canonical_area_code(self, code: str) -> str:
        """Return a country or aggregate code in the codelist's own spelling.

        Matching is case-insensitive, as in R and Stata. Most REF_AREA codes are
        upper case, but some are not (UNSDG_OCEANIAexAUSNZL,
        UNSDG_SOUTHEASTERNASIAexAUSNZL), and the warehouse serves them only as
        spelt. A code that is in no shipped list is returned upper-cased, so an
        ISO3 code typed in lower case still works.
        """
        text = code.strip()
        index = getattr(self, "_area_code_index", None)
        if index is None:
            known = set(self._region_codes)
            try:
                known |= set(self._load_countries_metadata_for_enrichment().keys())
            except Exception:  # pragma: no cover - defensive
                pass
            index = {k.upper(): k for k in known if isinstance(k, str)}
            self._area_code_index = index
        return index.get(text.upper(), text.upper())

    def unknown_area_codes(self, countries) -> List[str]:
        """The requested codes that are not in the shipped country list.

        The list is ``_unicefdata_countries.yaml`` (the warehouse's CL_COUNTRY
        codelist, countries and aggregates) plus the region codes; matching is
        case-insensitive. Nothing is reported when the list cannot be read.
        An unknown code is still requested, because the warehouse adds codes
        between syncs; R and Stata check the same list.
        """
        if not countries:
            return []
        codes = [countries] if isinstance(countries, str) else list(countries)
        try:
            listed = self._load_countries_metadata_for_enrichment()
        except Exception:  # pragma: no cover - defensive
            listed = {}
        if not listed:
            return []
        self._canonical_area_code("")  # builds self._area_code_index
        index = self._area_code_index
        out: List[str] = []
        for code in codes:
            if isinstance(code, str) and code.strip() and code.strip().upper() not in index:
                if code.strip() not in out:
                    out.append(code.strip())
        return out

    def _validate_inputs(
        self,
        indicator_code: str,
        countries: Optional[List[str]],
        start_year: Optional[int],
        end_year: Optional[int],
    ) -> None:
        """Validate input parameters before API call"""
        
        if not indicator_code or not isinstance(indicator_code, str):
            raise SDMXBadRequestError(
                f"Invalid indicator code: '{indicator_code}'. "
                f"Indicator code must be a non-empty string (e.g., 'CME_MRY0T4')."
            )
        
        if countries is not None:
            if not isinstance(countries, list):
                raise SDMXBadRequestError(
                    f"countries must be a list, got {type(countries).__name__}"
                )
            known_ref_areas = None
            for code in countries:
                if isinstance(code, str):
                    code = self._canonical_area_code(code)  # case-insensitive, as in R/Stata
                # ISO3 countries, or a known aggregate code (UNICEF_SSA, WB_LMI,
                # UNSDG_AFRICA, ...): the warehouse publishes regional rows under
                # those REF_AREA codes and R/Stata already pass them through.
                # CL_COUNTRY itself carries further aggregates (AUREC_*, WORLD),
                # so the shipped countries codelist is the last word.
                ok = isinstance(code, str) and (len(code) == 3 or code in self._region_codes)
                if not ok and isinstance(code, str):
                    if known_ref_areas is None:
                        try:
                            known_ref_areas = set(self._load_countries_metadata_for_enrichment().keys())
                        except Exception:  # pragma: no cover - defensive
                            known_ref_areas = set()
                    ok = code in known_ref_areas
                if not ok:
                    raise SDMXBadRequestError(
                        f"Invalid country code: '{code}'. "
                        f"Country codes must be ISO 3166-1 alpha-3 codes (e.g., 'ALB', 'USA') "
                        f"or a known aggregate code (e.g., 'UNICEF_SSA'; see list_aggregates())."
                    )
        
        if start_year is not None and (
            not isinstance(start_year, int) or start_year < 1900
        ):
            raise SDMXBadRequestError(
                f"Invalid start_year: {start_year}. Must be an integer >= 1900."
            )
        
        if end_year is not None and (
            not isinstance(end_year, int) or end_year < 1900
        ):
            raise SDMXBadRequestError(
                f"Invalid end_year: {end_year}. Must be an integer >= 1900."
            )
        
        if (
            start_year is not None
            and end_year is not None
            and start_year > end_year
        ):
            raise SDMXBadRequestError(
                f"Invalid year range: start_year ({start_year}) > end_year ({end_year})"
            )
    
    def _handle_http_error(
        self,
        error: requests.exceptions.HTTPError,
        indicator_code: str,
        attempt: int,
        max_retries: int,
    ) -> None:
        """Handle HTTP errors with detailed error messages"""
        
        status_code = error.response.status_code
        response_text = error.response.text[:500]  # First 500 chars
        
        if status_code == 400:
            error_msg = (
                f"Bad Request (400): Invalid API parameters for '{indicator_code}'.\n"
                f"Verify:\n"
                f"  - Indicator code format (e.g., 'CME_MRY0T4')\n"
                f"  - Country codes are ISO 3166-1 alpha-3 (e.g., 'ALB', 'USA')\n"
                f"  - Year parameters are valid integers\n"
                f"API Response: {response_text}\n"
                f"See: https://data.unicef.org/sdmx-api-documentation/"
            )
            logger.error(error_msg)
            raise SDMXBadRequestError(error_msg)
            
        elif status_code == 401:
            error_msg = (
                f"Authentication Error (401): API authentication failed. "
                f"Check credentials or API key validity."
            )
            logger.error(error_msg)
            raise SDMXAuthenticationError(error_msg)
            
        elif status_code == 403:
            error_msg = (
                f"Access Denied (403): You do not have permission to access '{indicator_code}'."
            )
            logger.error(error_msg)
            raise SDMXForbiddenError(
                error_msg,
                response_text=response_text,
                response_headers=error.response.headers,
                status_code=status_code,
                last_url=getattr(self, "_last_url", None),
            )
            
        elif status_code == 404:
            # One dataflow answered 404. The caller decides what it means
            # (another dataflow, the year retry, or the final not-found
            # error), so it is a debug record, not an ERROR claiming the
            # indicator does not exist.
            error_msg = (
                f"Not Found (404): no data for '{indicator_code}' in this request."
            )
            logger.debug(error_msg)
            raise SDMXNotFoundError(
                error_msg,
                code=indicator_code,
                last_url=getattr(self, "_last_url", None),
            )
            
        elif status_code == 500:
            error_msg = (
                f"Server Error (500): SDMX API internal error "
                f"(attempt {attempt + 1}/{max_retries}). "
                f"This may be temporary. Will retry."
            )
            logger.warning(error_msg)
            
        elif status_code == 503:
            error_msg = (
                f"Service Unavailable (503): SDMX API is temporarily down "
                f"(attempt {attempt + 1}/{max_retries})."
            )
            logger.warning(error_msg)
            
        else:
            error_msg = (
                f"HTTP Error {status_code}: Unexpected error from SDMX API.\n"
                f"Response: {response_text}"
            )
            logger.warning(error_msg)
    
    def _load_indicators_metadata_for_enrichment(self) -> Dict[str, dict]:
        """
        Load indicators metadata for enrichment (indicator names).
        
        Returns:
            Dict mapping indicator code -> {name: str, ...metadata}
        """
        import yaml
        import os
        
        candidates = []
        
        # Add metadata_dir if available
        if self.metadata_manager.metadata_dir:
            candidates.append(
                os.path.join(self.metadata_manager.metadata_dir, '_unicefdata_indicators.yaml')
            )
        
        # Add workspace locations
        try:
            package_root = os.path.abspath(os.path.join(os.path.dirname(__file__), '..', '..'))
            candidates.extend([
                os.path.join(package_root, 'metadata', 'current', '_unicefdata_indicators.yaml'),
                os.path.join(package_root, 'stata', 'src', '_', '_unicefdata_indicators.yaml'),
            ])
        except Exception:
            pass
        
        # Try each candidate
        for candidate in candidates:
            if os.path.exists(candidate):
                try:
                    with open(candidate, 'r', encoding='utf-8') as f:
                        data = yaml.safe_load(f)
                        if data and 'indicators' in data:
                            logger.debug(f"Loaded indicators metadata for enrichment from: {candidate}")
                            # Convert 'name' field to standard format
                            result = {}
                            for code, meta in data['indicators'].items():
                                result[code] = {
                                    'name': meta.get('name', ''),
                                    **meta
                                }
                            return result
                except Exception as e:
                    logger.debug(f"Error loading {candidate}: {e}")
        
        logger.debug("Could not load indicators metadata for enrichment")
        return {}

    def _load_countries_metadata_for_enrichment(self) -> Dict[str, str]:
        """
        Load countries metadata for enrichment (country names).
        
        Returns:
            Dict mapping ISO3 code -> country name
        """
        import yaml
        import os
        
        candidates = []
        
        # Add metadata_dir if available
        if self.metadata_manager.metadata_dir:
            candidates.append(
                os.path.join(self.metadata_manager.metadata_dir, '_unicefdata_countries.yaml')
            )
        
        # Add workspace locations
        try:
            package_root = os.path.abspath(os.path.join(os.path.dirname(__file__), '..', '..'))
            candidates.extend([
                os.path.join(package_root, 'metadata', 'current', '_unicefdata_countries.yaml'),
                os.path.join(package_root, 'stata', 'src', '_', '_unicefdata_countries.yaml'),
            ])
        except Exception:
            pass
        
        # Try each candidate
        for candidate in candidates:
            if os.path.exists(candidate):
                try:
                    with open(candidate, 'r', encoding='utf-8') as f:
                        data = yaml.safe_load(f)
                        if data and 'countries' in data:
                            logger.debug(f"Loaded countries metadata for enrichment from: {candidate}")
                            return data['countries']
                except Exception as e:
                    logger.debug(f"Error loading {candidate}: {e}")
        
        logger.debug("Could not load countries metadata for enrichment")
        return {}

    # The SDMX column of each selection option, for raw=True (the columns
    # keep the names the API serves).
    _RAW_SELECTION_COLUMNS = {
        "wealth_quintile": "WEALTH_QUINTILE",
        "residence": "RESIDENCE",
        "maternal_edu_lvl": "MATERNAL_EDU_LVL",
        "education_level": "EDUCATION_LEVEL",
        "disability_status": "DISABILITY_STATUS",
    }

    def _filter_raw(
        self,
        df: pd.DataFrame,
        indicator_code: str,
        countries: Optional[List[str]],
        sex_filter,
        age_filter,
        dim_filters: Optional[Dict[str, Union[str, List[str]]]],
        dataflow: Optional[str] = None,
    ) -> pd.DataFrame:
        """raw=True: the columns as served, no defaults - but the countries
        and the selections the caller made still apply.

        Before 3.0.0, raw=True ignored both: countries=["BGD"] returned every
        country (67,210 rows for CME_MRY0T4). R applied them, and Stata's raw
        failed with r(110). The same rule in all three now.
        """
        status = None
        country_col = _country_column(df.columns)
        if countries and country_col:
            before = len(df)
            df = df[_in_countries(df, (country_col, "REF_AREA_PARENT"), countries)]
            if before > 0 and df.empty:
                status = "country_not_found"
        requested = {"SEX": None if isinstance(sex_filter, _DefaultCode) else sex_filter,
                     "AGE": age_filter}
        for opt, col in self._RAW_SELECTION_COLUMNS.items():
            requested[col] = (dim_filters or {}).get(opt)
        rows_before = len(df)
        applied: List[str] = []
        absent = []
        served_dims = self._flow_dimensions(dataflow)
        for col, val in requested.items():
            if col in df.columns:
                df, _ = _select_codes(df, col, val, applied, indicator_code, absent)
            else:
                # Said, as without raw and as R does with raw (#463)
                w = _dimension_absent(indicator_code, col.lower(), val, dataflow, served_dims)
                if w:
                    absent.append(w)
        if status is None and rows_before > 0 and df.empty:
            status = "filtered_to_empty"
        if status or absent:
            df = df.copy()
        if status:
            df.attrs["query_status"] = status
            df.attrs["message"] = _empty_message(status, indicator_code, countries)
        if absent:
            df.attrs["warnings"] = absent
        return df

    def _clean_dataframe(
        self,
        df: pd.DataFrame,
        indicator_code: str,
        countries: Optional[List[str]] = None,
        sex_filter: Union[str, List[str]] = "_T",
        age_filter: Optional[Union[str, List[str]]] = None,
        dropna: bool = True,
        dataflow: Optional[str] = None,
        dim_filters: Optional[Dict[str, Union[str, List[str]]]] = None,
    ) -> pd.DataFrame:
        """
        Clean and standardize the CSV dataframe
        
        Args:
            df: Raw DataFrame from API
            indicator_code: Indicator code being fetched
            countries: List of countries to filter to
            sex_filter: Sex disaggregation to filter ('_T', 'F', 'M', or None for all)
            dropna: If True (default), drop rows with missing year or value
            dataflow: Dataflow ID for schema-based standardization
        
        Returns:
            Cleaned DataFrame with standardized columns
        """
        try:
            # Rename columns to standard format
            # Map ALL columns from the API - never drop data
            # Use consistent naming with R: iso3, indicator, period
            column_mapping = {
                "REF_AREA": "iso3",
                "Geographic area": "country",
                "GEO_TYPE": "geo_type",  # Geographic type (country, region, etc.)
                "INDICATOR": "indicator",
                "Indicator": "indicator_name",
                "TIME_PERIOD": "period",
                "OBS_VALUE": "value",
                "UNIT_MEASURE": "unit",
                "Unit of measure": "unit_name",
                "SEX": "sex",
                "Sex": "sex_name",
                "AGE": "age",
                "WEALTH_QUINTILE": "wealth_quintile",
                "Wealth Quintile": "wealth_quintile_name",
                "RESIDENCE": "residence",
                "MATERNAL_EDU_LVL": "maternal_edu_lvl",
                "EDUCATION_LEVEL": "education_level",
                "DISABILITY_STATUS": "disability_status",
                "LOWER_BOUND": "lower_bound",
                "UPPER_BOUND": "upper_bound",
                "OBS_STATUS": "obs_status",
                "Observation Status": "obs_status_name",
                "DATA_SOURCE": "data_source",
                "REF_PERIOD": "ref_period",
                "COUNTRY_NOTES": "country_notes",
            }
            
            # Update with schema-based mapping if available
            if dataflow:
                schema_mapping = self.metadata_manager.get_column_mapping(dataflow)
                # We want schema mapping to take precedence for dimensions
                column_mapping.update(schema_mapping)

            # MG_FLOW has no REF_AREA: iso3 is the country of origin
            # (REF_AREA_ORIG), the column countries= filters; REF_AREA_DEST
            # stays as ref_area_dest (#226). As in R and Stata.
            if _country_column(df.columns) == "REF_AREA_ORIG":
                column_mapping["REF_AREA_ORIG"] = "iso3"

            df = df.rename(columns=column_mapping)

            # geo_type: 1 for aggregates in YAML, 0 otherwise (numeric)
            if "iso3" in df.columns:
                if not self._region_codes:
                    logger.warning(
                        "geo_type classification skipped: region codes not loaded; treating all as country (0)."
                    )
                def classify_geo_type(code):
                    if pd.isna(code):
                        return None
                    # Known aggregate (CL_WORLD_REGIONS or the country-aggregates
                    # store), or a REF_AREA that is not a 3-letter ISO code
                    # (e.g. WORLD) - SDMX never uses such codes for countries.
                    text = str(code)
                    return 1 if (text in self._region_codes or len(text) != 3) else 0
                df["geo_type"] = df["iso3"].apply(classify_geo_type)
            elif "geo_type" in df.columns:
                df["geo_type"] = pd.to_numeric(df["geo_type"], errors="coerce")
            else:
                df["geo_type"] = None
            
            # Filter by country if specified
            country_not_found = False
            # The country column: iso3 (REF_AREA, or REF_AREA_ORIG in MG_FLOW,
            # renamed above), or the region's country, ref_area_parent (#226).
            if countries and len(countries) > 0 and "iso3" in df.columns:
                rows_before_countries = len(df)
                df = df[_in_countries(df, ("iso3", "ref_area_parent"), countries)]
                # The indicator is served, just not for these countries: said
                # on the frame (query_status), so the dataflow cascade does not
                # end in "indicator not found" - it did for countries=["ZZZ"].
                country_not_found = rows_before_countries > 0 and df.empty
                logger.debug(
                    f"Filtered to {len(df)} observations for {len(countries)} countries"
                )
            
            # Convert numeric columns
            if "value" in df.columns:
                df["value"] = pd.to_numeric(df["value"], errors="coerce")
            
            # Convert period column - handle YYYY-MM format by converting to decimal
            # e.g., "2006-01" -> 2006 + 1/12 = 2006.0833, "2006-11" -> 2006 + 11/12 = 2006.9167
            if "period" in df.columns:
                def convert_period_to_decimal(val):
                    """Convert TIME_PERIOD to decimal year (YYYY-MM -> YYYY + MM/12)"""
                    if pd.isna(val):
                        return None
                    val_str = str(val)
                    # Check for YYYY-MM format
                    if '-' in val_str and len(val_str) >= 7:
                        parts = val_str.split('-')
                        if len(parts) >= 2:
                            try:
                                year = int(parts[0])
                                month = int(parts[1])
                                return year + month / 12
                            except (ValueError, IndexError):
                                pass
                    # Try direct numeric conversion for YYYY format
                    try:
                        return float(val)
                    except (ValueError, TypeError):
                        return None
                
                df["period"] = df["period"].apply(convert_period_to_decimal)
            
            if "lower_bound" in df.columns:
                df["lower_bound"] = pd.to_numeric(df["lower_bound"], errors="coerce")
            if "upper_bound" in df.columns:
                df["upper_bound"] = pd.to_numeric(df["upper_bound"], errors="coerce")
            
            # =================================================================
            # Drop rows with missing period or value (data quality requirement)
            # =================================================================
            if dropna:
                initial_rows = len(df)
                
                # Check for rows with missing period or value
                missing_period = df["period"].isna() if "period" in df.columns else pd.Series([False] * len(df))
                missing_value = df["value"].isna() if "value" in df.columns else pd.Series([False] * len(df))
                
                # Log cross-tabulation for transparency
                both_missing = (missing_period & missing_value).sum()
                period_only_missing = (missing_period & ~missing_value).sum()
                value_only_missing = (~missing_period & missing_value).sum()
                
                # Drop rows with missing period OR missing value
                df = df[~(missing_period | missing_value)].copy()
                
                n_dropped = initial_rows - len(df)
                if n_dropped > 0:
                    logger.info(
                        f"Dropped {n_dropped} rows with missing data: "
                        f"{both_missing} with both missing, "
                        f"{period_only_missing} with missing period only, "
                        f"{value_only_missing} with missing value only. "
                        f"Use dropna=False to keep these rows."
                    )
            
            # =================================================================
            # Select: the caller's codes, else each dimension's default - _T
            # wherever it is served (see _AGE_DEFAULTS at the top of the file)
            # =================================================================

            available_disaggregations = []
            defaults_applied = []
            default_notes = []  # (option, default kept, other values served)

            def _note_default(col, served, chosen):
                others = sorted(set(map(str, served)) - {chosen})
                if others:
                    default_notes.append((_OPTION_NAMES.get(col, col), chosen, others))

            # Defaults only ever keep values that are served, so if the frame is
            # empty after this section, a selection the caller made emptied it.
            rows_before_selection = len(df)
            # Requested codes not served, for attrs["warnings"] (#468), each
            # with its column, to put them in dimension order (#477)
            not_served: List[Dict[str, str]] = []
            not_served_cols: List[str] = []

            def _sel(frame, col, requested):
                n = len(not_served)
                out = _select_codes(frame, col, requested, defaults_applied, indicator_code, not_served)
                not_served_cols.extend([col] * (len(not_served) - n))
                return out

            # Special handling for sex (user can override with sex_filter parameter)
            if "sex" in df.columns:
                sex_values = df["sex"].dropna().unique().tolist()
                if len(sex_values) > 1 or (len(sex_values) == 1 and sex_values[0] != "_T"):
                    available_disaggregations.append(f"sex: {sex_values}")

                # None (or "") keeps every sex; the default "_T" is passed in
                # by the caller and, like any total, never empties a result.
                if sex_filter:
                    df, _ = _sel(df, "sex", sex_filter)
                    if _parse_selection(sex_filter) == ["_T"] and "_T" in sex_values:
                        _note_default("sex", sex_values, "_T")

            # Age: _T, else the first of _AGE_DEFAULTS served (Y0T4 for the
            # NUTRITION under-5 indicators, which serve no _T).
            # Caller-supplied age_filter overrides the auto-collapse:
            #   - age_filter='all' (or 'ALL') skips the collapse and keeps every AGE row
            #     (mirrors Stata `wide(age)` — needed for series like HVA_EPI_INF_RT
            #     where the AGE dim carries only specific bands like Y0T14, Y15T19 and
            #     the heuristic would otherwise silently keep one band as the "total")
            #   - age_filter='Y0T14' / ['Y15T19', 'Y20T24'] pins the result to that band(s)
            if "age" in df.columns:
                age_values = df["age"].dropna().unique().tolist()
                if len(age_values) > 1:
                    available_disaggregations.append(f"age: {age_values}")

                age_done = False
                if age_filter is not None:
                    df, age_done = _sel(df, "age", age_filter)
                if not age_done and len(age_values) > 1:
                    # Default: _T; where it is not served, the first of the
                    # age groups below (Y0T4 is the whole population of the
                    # NUTRITION under-5 indicators); else every age is kept.
                    # The same list in R and Stata.
                    age_totals = [a for a in _AGE_DEFAULTS if a in age_values]
                    if age_totals:
                        df = df[df["age"] == age_totals[0]].copy()
                        _note_default("age", age_values, age_totals[0])
                        defaults_applied.append(
                            f"age='{age_totals[0]}'" + ("" if age_totals[0] == "_T" else " (_T not served)")
                        )

            # Named dimensions: the caller's codes, else _T where it is served
            for col in ['wealth_quintile', 'residence', 'maternal_edu_lvl', 'education_level', 'ethnic_group']:
                if col in df.columns:
                    col_values = df[col].dropna().unique().tolist()
                    if len(col_values) > 1 or (len(col_values) == 1 and col_values[0] != "_T"):
                        available_disaggregations.append(f"{col}: {col_values}")

                    # First-class user selection (#C4): one code, several, or ALL
                    # (see _select_codes); otherwise collapse to the total.
                    df, done = _sel(df, col, (dim_filters or {}).get(col))
                    if done:
                        continue

                    # Default: the total wherever it is served, whatever the
                    # metadata says (a stale disaggregations_with_totals must
                    # not change the answer); else every value is kept.
                    if "_T" in col_values:
                        df = df[df[col] == "_T"].copy()
                        defaults_applied.append(f"{col}='_T'")
                        _note_default(col, col_values, "_T")

            # Every other dimension with a total (SCH_TYPE and HCF_TYPE in the WASH
            # dataflows, ...) defaults to it too. Before, only the dimensions named
            # above were collapsed: WASH_SCHOOLS returned primary, secondary and
            # all schools as three rows per year with the school type column
            # dropped, so they read as duplicates. Whether a dimension has a total
            # is read from the codes actually served, not from the metadata.
            handled = {"sex", "age", "wealth_quintile", "residence", "maternal_edu_lvl",
                       "education_level", "ethnic_group", "disability_status"}
            for col in self._other_dimension_columns(dataflow, df):
                if col in handled:
                    continue
                col_values = df[col].dropna().unique().tolist()
                if len(col_values) > 1 or (len(col_values) == 1 and col_values[0] != "_T"):
                    available_disaggregations.append(f"{col}: {col_values}")
                df, done = _sel(df, col, (dim_filters or {}).get(col))
                if done:
                    continue
                if "_T" in col_values:
                    df = df[df[col] == "_T"].copy()
                    defaults_applied.append(f"{col}='_T'")
                    _note_default(col, col_values, "_T")

            # DISABILITY_STATUS: _T where served, else PD (persons without
            # disabilities) as the baseline
            if "disability_status" in df.columns:
                dis_values = df["disability_status"].dropna().unique().tolist()
                if len(dis_values) > 1 or (len(dis_values) == 1 and dis_values[0] not in ["_T", "PD"]):
                    available_disaggregations.append(f"disability_status: {dis_values}")

                df, done = _sel(df, "disability_status", (dim_filters or {}).get("disability_status"))
                if not done:
                    # Default: _T where served; else PD (persons without
                    # disabilities), the baseline; else every value is kept.
                    if "_T" in dis_values:
                        df = df[df["disability_status"] == "_T"].copy()
                        defaults_applied.append("disability_status='_T'")
                        _note_default("disability_status", dis_values, "_T")
                    elif "PD" in dis_values:
                        df = df[df["disability_status"] == "PD"].copy()
                        defaults_applied.append("disability_status='PD' (_T not served)")
                        _note_default("disability_status", dis_values, "PD")

            # A selection on a dimension this indicator does not have is ignored,
            # as in Stata and R - but said, not dropped in silence: a
            # UserWarning, and the dimension_absent warning in
            # attrs["warnings"] (#463). The default sex is not a selection.
            requested = {k: v for k, v in (dim_filters or {}).items()}
            requested["age"] = age_filter
            requested["sex"] = None if isinstance(sex_filter, _DefaultCode) else sex_filter
            served_dims = self._flow_dimensions(dataflow)
            # Both kinds in dimension order, as in R and Stata (#477): a
            # dimension is either in the data (filter_not_served) or not
            # (dimension_absent), never both.
            tagged = list(zip(not_served_cols, not_served))
            for col, val in requested.items():
                if col not in df.columns:
                    w = _dimension_absent(indicator_code, col, val, dataflow, served_dims)
                    if w:
                        tagged.append((col, w))
            absent = _in_dimension_order(tagged)

            filtered_to_empty = rows_before_selection > 0 and df.empty

            # Tell the user when a default dropped values the indicator serves,
            # and which. Kept on the frame (attrs["defaults_note"]) for
            # unicefData() to issue as a DefaultsAppliedWarning, which the
            # caller can filter or silence with quiet=True. It was printed
            # with no switch; before that it went to logger.info, among many
            # other INFO lines, and listed only some values.
            defaults_note = (_format_default_note(indicator_code, default_notes)
                             if default_notes else None)
            if available_disaggregations:
                logger.debug(
                    "Disaggregations served for %s: %s; defaults used: %s",
                    indicator_code, ", ".join(available_disaggregations), ", ".join(defaults_applied),
                )
            
            # =================================================================
            # METADATA ENRICHMENT: Add indicator_name and country name
            # =================================================================
            # Load and add indicator metadata (indicator_name)
            if "indicator" in df.columns:
                # Load comprehensive indicators metadata
                indicators_meta = self._load_indicators_metadata_for_enrichment()
                if indicators_meta:
                    df["indicator_name"] = df["indicator"].apply(
                        lambda code: indicators_meta.get(code, {}).get("name", "")
                    )
            
            # Load and add country names  
            if "iso3" in df.columns:
                countries_meta = self._load_countries_metadata_for_enrichment()
                if countries_meta:
                    df["country"] = df["iso3"].apply(
                        lambda code: countries_meta.get(code, "")
                    )
            
            # Standard output columns - always include all for cross-language consistency
            # Including all disaggregation columns and names for transparency
            # PRINCIPLE: Never drop columns - preserve all data from API
            standard_columns = [
                "indicator",
                "indicator_name",
                "iso3",
                "country",
                "geo_type",  # Geographic type (country, region, etc.)
                "period",
                "value",
                "unit",
                "unit_name",
                "sex",
                "sex_name",
                "age",
                "wealth_quintile",
                "wealth_quintile_name",
                "residence",
                "maternal_edu_lvl",
                "lower_bound",
                "upper_bound",
                "obs_status",
                "obs_status_name",
                "data_source",
                "ref_period",
                "country_notes",
            ]
            
            # Add missing columns with NA
            for col in standard_columns:
                if col not in df.columns:
                    df[col] = None
            
            # Reorder standard columns first, then add any extra columns not in standard list
            extra_cols = [c for c in df.columns if c not in standard_columns]
            df = df[standard_columns + extra_cols]
            
            # Sort by country and period
            if "iso3" in df.columns and "period" in df.columns:
                df = df.sort_values(["iso3", "period"]).reset_index(drop=True)

            # Said on the frame, so the dataflow cascade does not read "none of
            # the requested values is served" as "this dataflow lacks the
            # indicator" and walk every fallback to a misleading not-found.
            if country_not_found:
                df.attrs["query_status"] = "country_not_found"
                df.attrs["message"] = _empty_message("country_not_found", indicator_code, countries)
            elif filtered_to_empty:
                df.attrs["query_status"] = "filtered_to_empty"
                df.attrs["message"] = _empty_message("filtered_to_empty", indicator_code)
            if defaults_note:
                df.attrs["defaults_note"] = defaults_note
            if absent:
                df.attrs["warnings"] = absent

            return df

        except Warning:
            # A warning the caller turned into an error is raised to them,
            # not logged as a cleaning error with the unfiltered frame
            # returned. (#203 review.)
            raise
        except Exception as e:
            logger.error(f"Error cleaning dataframe: {e}")
            return df
