"""Indicator card — one accessor, many renderers (Python reference implementation).

The card is the single assembled view of everything the package knows about an
indicator, built **offline** from the shipped metadata YAMLs:

``_unicefdata_indicators.yaml`` (RDM-enriched registry) +
``_unicefdata_indicator_details.yaml`` (long-form texts, paragraph-preserving) +
``_unicefdata_indicators_metadata.yaml`` (SDMX codelist: urn, dataflows,
disaggregations) + the per-dataflow schema store (``dataflows/<DF>.yaml``) and
codelists for dimension values/labels.

::

    get_indicator_card(code)      one accessor per language, identical field set
              |
      +-------+--------+-----------+-----------+-----------+
      v       v        v           v           v           v
    info()  attrs/   search      factsheet   chars/r()   docs site
    (text)  chars    (filters)   (HTML)      (Stata)     (batch)

**Card contract** (``internal/RDM_INTEGRATION_ROADMAP.md``, pass 3) — the R and
Stata implementations mirror these exact section and key names:

===============  ==========================================================
Section          Keys
===============  ==========================================================
(top level)      ``code``, ``found`` (always); ``message`` when the code is
                 unknown or carries no RDM record
``identity``     ``code``, ``name``, ``category``, ``dataflows`` (list),
                 ``found``, ``has_rdm``, ``has_details``, ``has_sdmx``
``reference``    ``definition``, ``numerator``, ``denominator``,
                 ``additional_details``, ``aggregation_method``,
                 ``aggregation_population``
``long_form``    ``rationale``, ``concepts``, ``computation_method``,
                 ``limitations``, ``sdg_progress_methodology``
                 (paragraphs preserved as ``"\\n\\n"``)
``taxonomy``     ``sector``, ``domain``, ``subdomain``, ``indicator_type``,
                 ``custodian``, ``co_custodians`` (list),
                 ``data_sources`` (list), ``tags`` (list)
``classification`` ``sdg_target``, ``sp_indicator``, ``is_sdg``, ``is_sowc``,
                 ``is_covid``, ``is_emergency``, ``is_countdown2030``,
                 ``is_unicef_custodian``
``related``      list of ``{code, name}`` (name resolved where known;
                 codes de-duplicated order-preservingly)
``dims``         list of ``{dimension, codes, names}``
``links``        ``urn``, ``api_query``, ``rdm_record``
``provenance``   ``rdm_id``, ``rdm_published``, ``metadata_vintage``,
                 ``source``, ``retrieved``, ``citation``
===============  ==========================================================

Keys whose value is absent or empty are omitted; sections that end up empty are
omitted too. Unknown codes return ``{'code': ..., 'found': False, 'message':
...}`` — the accessor never raises.

**Resolvability — the locked three-way contract** (roadmap pass 3d, item 1).
A card is built whenever *either* upstream source knows the code, and
``message`` says which half is missing:

1. in the registry, no RDM record (186 codes) — the SDMX card, plus "No RDM
   reference metadata for this indicator";
2. in RDM only, no SDMX row (``has_sdmx: False``; the ``SP_*`` Strategic-Plan
   codes, shipped in ``_unicefdata_rdm_reference_only.yaml``) — what RDM
   knows, plus "No SDMX data available … reference metadata only", and no
   fetch hint, because there is nothing to fetch;
3. in neither — ``found: False`` and the search hint.

Case 2 is why every related-indicator link the package renders now resolves:
those codes are unpublished in RDM, so they reach neither the SDMX codelist
nor the sync's fetched set, and clicking one used to raise ``r(111)``.
"""

from __future__ import annotations

import importlib
import json
import shutil
import sys
import textwrap
from pathlib import Path
from typing import Any, Dict, Iterable, List, Optional, Sequence, Tuple, Union

import yaml

__all__ = [
    "get_indicator_card",
    "card_to_describe",
    "card_document",
    "card_to_yaml",
    "card_to_json",
    "card_export",
    "export_format_for",
    "format_indicator_card",
    "info",
    "paragraphs",
    "search_index",
    "match_row",
    "clear_search_index",
    "clear_code_index",
    "normalize_flags",
    "sdg_prefix_matches",
    "filter_supplied",
    "CARD_SECTIONS",
    "SEARCH_TEXT_FIELDS",
    "FLAG_FIELDS",
]

# ---------------------------------------------------------------------------
# Constants — shared with the R and Stata mirrors
# ---------------------------------------------------------------------------

#: Card sections, in card order.
CARD_SECTIONS = (
    "identity",
    "reference",
    "long_form",
    "taxonomy",
    "classification",
    "related",
    "dims",
    "links",
    "provenance",
)

#: RDM record permalink (one record per helix code).
RDM_RECORD_URL = "https://rdmapi.unicef.org/api/indicators/{code}"

#: SDMX data query — same shape the Stata card builds (``_unicef_indicator_info.ado``).
SDMX_DATA_URL = (
    "https://sdmx.data.unicef.org/ws/public/sdmxapi/rest/data/"
    "UNICEF,{dataflow},1.0/..{code}._T"
)

#: ``provenance.source`` — the two upstream systems the card is assembled from.
PROVENANCE_SOURCE = "UNICEF RDM + SDMX"

#: Boolean classification flags, in card order (RDM_API_REFERENCE.md §5.1).
FLAG_FIELDS = (
    "is_sdg",
    "is_sowc",
    "is_covid",
    "is_emergency",
    "is_countdown2030",
    "is_unicef_custodian",
)

#: Free-text search fields, in match-precedence order.
SEARCH_TEXT_FIELDS = (
    "code",
    "name",
    "definition",
    "rationale",
    "concepts",
    "computation_method",
    "limitations",
    "tags",
)

#: Multi-value registry fields stored as ``"a; b; c"`` single-line scalars.
_LIST_FIELDS = ("co_custodians", "data_sources", "tags")

#: ``dims[]`` cap, shared with R (``CARD_MAX_CODES``) and Stata
#: (``_unicef_card_maxcodes()``). Above it a dimension is a data universe, not a
#: disaggregation codelist, and ``codes`` is omitted rather than truncated.
CARD_MAX_CODES = 500

# Text-card geometry (info() card layout v2 — roadmap pass ③b).
#
# One gutter throughout: labels start at column 2, every value and every
# narrative body starts at column 15 (1-based) — i.e. an indent of 14, the same
# left edge SMCL's ``{p2colset 2 15 15 2}`` gives the Stata card. Narrative
# labels keep their own line and carry the "(paragraph 1 of N)" annotation at a
# fixed column so the annotations line up under each other.
#: Fallback card width when the terminal width cannot be determined.
_CARD_WIDTH = 78
#: Clamp for a requested/derived width — Stata's own ``set linesize`` range.
_MIN_WIDTH = 40
_MAX_WIDTH = 255
#: Indent (0-based) of every card value and narrative body = 1-based column 15.
_GUTTER = 14
#: Column (0-based) where a narrative section's "(paragraph 1 of N)" starts.
#: Locked by the layout-v2 sample in internal/RDM_INTEGRATION_ROADMAP.md and by
#: the shipped Stata help example — a FIXED column (not flush right), so
#: successive annotations line up under each other in all three languages.
_ANNOT_COL = 31
#: Header of the long-form tail; omitted whole when there is no long-form text.
_DETAILS_HEADER = "Indicator details"
#: Related codes shown inline before the "+K more" tally.
_RELATED_SHOWN = 4
#: Separator between related codes — a bullet, mirroring the Stata card's
#: ``{c 183}`` (single-space runs read as one token at a glance).
_RELATED_SEP = " · "

_REFERENCE_FIELDS = (
    "definition",
    "numerator",
    "denominator",
    "additional_details",
    "aggregation_method",
    "aggregation_population",
)

_LONG_FORM_FIELDS = (
    "rationale",
    "concepts",
    "computation_method",
    "limitations",
    "sdg_progress_methodology",
)

_TAXONOMY_FIELDS = (
    "sector",
    "domain",
    "subdomain",
    "indicator_type",
    "custodian",
    "co_custodians",
    "data_sources",
    "tags",
)

_CLASSIFICATION_FIELDS = ("sdg_target", "sp_indicator") + FLAG_FIELDS

_MSG_UNKNOWN = (
    "Indicator '{code}' not found in the unicefData registry. "
    "Use search_indicators() to find valid indicator codes."
)

_MSG_NO_RDM = (
    "No RDM reference metadata for this indicator ('{code}'). "
    "RDM coverage is about 75% of the registry (e.g. COD_* cause-of-death "
    "series have no RDM record); SDMX codelist fields are still "
    "included above."
)

#: Reference-only codes: RDM knows them, SDMX has no data for them.
_MSG_NO_SDMX = (
    "No SDMX data available for this indicator ('{code}') - reference "
    "metadata only. Its RDM record is unpublished, so the indicator carries "
    "no SDMX dataflow and cannot be fetched; everything RDM knows about it is "
    "shown above."
)


# ---------------------------------------------------------------------------
# Store access — reuse the package's existing loaders, never re-read ad hoc
# ---------------------------------------------------------------------------

def _core():
    """The ``unicefdata.unicefdata`` module (lazy: avoids a circular import)."""
    return importlib.import_module("unicefdata.unicefdata")


def _registry() -> Dict[str, dict]:
    """RDM-enriched registry (``_unicefdata_indicators.yaml``), cached upstream."""
    return _core()._get_rdm_registry() or {}


def _details() -> Dict[str, dict]:
    """Long-form texts (``_unicefdata_indicator_details.yaml``), cached upstream."""
    return _core()._get_indicator_details() or {}


def _codelist_metadata() -> Dict[str, dict]:
    """Canonical SDMX metadata (``INDICATORS_METADATA``): urn, dataflows, dims."""
    return getattr(_core(), "INDICATORS_METADATA", {}) or {}


def _reference_only() -> Dict[str, dict]:
    """Reference-only RDM records (``_unicefdata_rdm_reference_only.yaml``).

    Codes RDM knows but SDMX has no data for. They are the third store the
    card reads, and the reason ``info()`` no longer dead-ends on a related
    link the package itself rendered (roadmap pass 3d, item 1).
    """
    return _core()._get_rdm_reference_only() or {}


def _vintage() -> str:
    """Metadata vintage stamp from the registry YAML's ``_metadata`` header."""
    header = _core()._get_enrichment_header("_unicefdata_indicators.yaml") or {}
    for key in ("rdm_synced_at", "synced_at", "last_updated"):
        value = header.get(key)
        if isinstance(value, str) and value.strip():
            return value.strip()
        if value is not None and not isinstance(value, (dict, list)):
            return str(value)
    return ""


def _known(code: str) -> bool:
    """Is ``code`` carried by any of the four shipped stores?"""
    return (
        code in _registry()
        or code in _codelist_metadata()
        or code in _details()
        or code in _reference_only()
    )


_CODE_INDEX: Optional[Dict[str, str]] = None
_CODE_INDEX_TOKEN: Optional[int] = None


def _code_index() -> Dict[str, str]:
    """``lower(code) -> stored code`` over the shipped stores, memoized.

    The stores are **not** all upper-case (``TRGT_2030_PV_CHLD_AllPOP_NATPOVL``),
    so "try it, then try it upper-cased" is not a case-insensitive lookup — it
    misses every mixed-case key. This index folds case and always yields the
    spelling the store itself uses, which is what the card, the export and every
    search result carry, identically in R (``.card_code_index``) and Stata
    (``__unicef_rdm_lookup``'s ``r(key)``).
    """
    global _CODE_INDEX, _CODE_INDEX_TOKEN

    stores = (_registry(), _codelist_metadata(), _details(), _reference_only())
    token = hash(tuple(id(store) for store in stores))
    if _CODE_INDEX is not None and _CODE_INDEX_TOKEN == token:
        return _CODE_INDEX

    index: Dict[str, str] = {}
    for store in stores:
        for stored in store:
            index.setdefault(str(stored).strip().lower(), str(stored))

    _CODE_INDEX = index
    _CODE_INDEX_TOKEN = token
    return index


def clear_code_index() -> None:
    """Drop the cached case-folded code index (called by ``clear_cache()``)."""
    global _CODE_INDEX, _CODE_INDEX_TOKEN
    _CODE_INDEX = None
    _CODE_INDEX_TOKEN = None


def _resolve_code(code: str) -> str:
    """Return the canonical stored code for ``code`` (case-insensitive).

    Matching folds case; the value returned is the store's own spelling, so
    ``get_indicator_card("trgt_2030_pv_chld_allpop_natpovl")['code']`` comes
    back as ``"TRGT_2030_PV_CHLD_AllPOP_NATPOVL"``. Unknown codes are returned
    unchanged.
    """
    code = str(code).strip()
    if not code:
        return code
    if _known(code):
        return code
    return _code_index().get(code.lower(), code)


def _records(code: str):
    """``(registry record, details record, codelist record)`` for a resolved code.

    A **reference-only** code has no registry row and no details sibling: its
    one fused entry stands in for both, so the rest of the card assembly reads
    it exactly as it reads an SDMX-backed indicator.
    """
    record = _registry().get(code)
    detail = _details().get(code)
    meta = _codelist_metadata().get(code)
    if not isinstance(record, dict):
        reference = _reference_only().get(code)
        if isinstance(reference, dict):
            record = reference
            if not isinstance(detail, dict):
                detail = reference
    return (
        record if isinstance(record, dict) else {},
        detail if isinstance(detail, dict) else {},
        meta if isinstance(meta, dict) else {},
    )


def _has_sdmx(code: str) -> bool:
    """Does the code have an SDMX presence (registry row or codelist entry)?

    ``False`` only for the reference-only store — the codes whose card must
    say "reference metadata only" instead of offering a fetch.
    """
    return code in _registry() or code in _codelist_metadata()


# ---------------------------------------------------------------------------
# Value helpers
# ---------------------------------------------------------------------------

def _clean(value: Any) -> Any:
    """Drop absent/empty values; strip strings. Booleans and 0 are kept."""
    if value is None:
        return None
    if isinstance(value, str):
        text = value.strip()
        return text or None
    if isinstance(value, (list, tuple)):
        items = [v for v in (_clean(v) for v in value) if v is not None]
        return items or None
    if isinstance(value, dict):
        return value or None
    return value


def _as_list(value: Any) -> Optional[List[str]]:
    """Split a ``"a; b"`` single-line scalar into a list (lists stay lists)."""
    value = _clean(value)
    if value is None:
        return None
    if isinstance(value, (list, tuple)):
        return [str(v).strip() for v in value if str(v).strip()] or None
    parts = [p.strip() for p in str(value).split(";")]
    return [p for p in parts if p] or None


def paragraphs(text: Any) -> List[str]:
    """Split a long-form value into paragraphs on the ``"\\n\\n"`` separators."""
    if not isinstance(text, str) or not text.strip():
        return []
    normalized = text.replace("\r\n", "\n").replace("\r", "\n")
    out = [p.strip() for p in normalized.split("\n\n")]
    return [p for p in out if p]


def _put(section: Dict[str, Any], key: str, value: Any) -> None:
    """Set ``key`` only when the value survives :func:`_clean` (omit-if-empty)."""
    value = _clean(value)
    if value is not None:
        section[key] = value


# ---------------------------------------------------------------------------
# Card sections
# ---------------------------------------------------------------------------

def _dims_for(code: str) -> List[Dict[str, Any]]:
    """Disaggregations for the card — the cross-language ``dims[]`` contract.

    One source (``_unicefdata_dataflow_metadata.yaml``, shipped in all three
    metadata trees), one filtering rule (routing dims dropped; restricted to the
    dimensions the indicator itself records, when it records any), one order
    (dimension ids sorted) and one cap — so Python, R and Stata return the same
    ``[{dimension, codes, names}]`` for every indicator (roadmap pass ③b).

    A "dimension" carrying more than :data:`CARD_MAX_CODES` values is a data
    universe rather than a disaggregation codelist (``MNCH.DATA_SOURCE`` has
    2,878 entries): ``codes`` is omitted for those — never a silent partial
    list — exactly as the Stata card does.
    """
    try:
        from unicefdata.dimensions import codelist_value_label, dimensions_for
    except Exception:  # pragma: no cover - dimensions module always ships
        return []
    try:
        dims = dimensions_for(code)
    except Exception:  # pragma: no cover - dimensions_for is graceful by contract
        return []
    out: List[Dict[str, Any]] = []
    for dim in sorted(dims or {}):
        entry: Dict[str, Any] = {"dimension": dim}
        codes = [c for c in (dims[dim] or []) if isinstance(c, str)]
        if codes and len(codes) <= CARD_MAX_CODES:
            entry["codes"] = codes
            labels = [codelist_value_label(dim, c) for c in codes]
            if any(label != c for label, c in zip(labels, codes)):
                entry["names"] = labels
        out.append(entry)
    return out


def _dedupe(codes: Iterable[str]) -> List[str]:
    """Order-preserving de-duplication of a code list (case-sensitive).

    RDM records can repeat a code in ``related_indicators`` (``MNCH_ANC4``
    shipped ``CME_MRM0`` twice — six entries for five indicators), which made
    the ``Related (N)`` tally and the ``+K more`` count dishonest. The sync
    step de-duplicates at source; this guard is the independent, defensive
    layer, so the card is right regardless of what the shipped YAML holds
    (roadmap pass ③b, "duplicate related codes").
    """
    seen: set = set()
    out: List[str] = []
    for code in codes:
        if code and code not in seen:
            seen.add(code)
            out.append(code)
    return out


def _related_for(record: dict) -> List[Dict[str, str]]:
    """Related indicator codes with names resolved from the registry where known.

    Codes are de-duplicated order-preservingly, so ``len(card['related'])`` is
    the number of *distinct* related indicators.
    """
    codes = _dedupe(_as_list(record.get("related_indicators")) or [])
    registry = _registry()
    meta = _codelist_metadata()
    out: List[Dict[str, str]] = []
    for rel in codes:
        entry: Dict[str, str] = {"code": rel}
        name = (registry.get(rel) or {}).get("name") or (meta.get(rel) or {}).get("name")
        name = _clean(name)
        if name:
            entry["name"] = name
        out.append(entry)
    return out


def _citation(code: str, name: str, taxonomy: dict, vintage: str) -> str:
    """One-line citation naming the custodian/source and the metadata vintage."""
    who = taxonomy.get("custodian")
    if not who:
        sources = taxonomy.get("data_sources")
        if isinstance(sources, list) and sources:
            who = "; ".join(sources)
    who = who or "UNICEF"
    label = f"{name} ({code})" if name else code
    stamp = f", vintage {vintage[:10]}" if vintage else ""
    return f"{who}. {label}. {PROVENANCE_SOURCE}{stamp}."


def get_indicator_card(code: str) -> Dict[str, Any]:
    """Assemble the full indicator card, offline, from the shipped YAMLs.

    Args:
        code: UNICEF indicator (RDM helix) code, e.g. ``"CME_MRY0T4"``.
            Whitespace is stripped and the lookup is case-insensitive.

    Returns:
        The card dict described in the module docstring. Always carries
        ``code`` and ``found``; unknown codes return
        ``{'code': ..., 'found': False, 'message': ...}``. Never raises.

    Examples:
        >>> card = get_indicator_card("CME_MRY0T4")           # doctest: +SKIP
        >>> card['identity']['name']                          # doctest: +SKIP
        'Under-five mortality rate'
        >>> card['classification']['sdg_target']              # doctest: +SKIP
        '3.2.1'
        >>> get_indicator_card("NOPE")['found']               # doctest: +SKIP
        False
    """
    code = _resolve_code(code)
    record, detail, meta = _records(code)

    found = bool(record or detail or meta)
    if not found:
        return {
            "code": code,
            "found": False,
            "message": _MSG_UNKNOWN.format(code=code),
        }

    has_rdm = bool(record.get("rdm_id") is not None)
    has_details = bool(detail)
    has_sdmx = _has_sdmx(code)

    card: Dict[str, Any] = {"code": code, "found": True}

    # -- identity ----------------------------------------------------------
    name = _clean(record.get("name")) or _clean(meta.get("name"))
    dataflows = meta.get("dataflows") or record.get("dataflows")
    if isinstance(dataflows, str):
        dataflows = [dataflows]
    identity: Dict[str, Any] = {"code": code}
    _put(identity, "name", name)
    _put(identity, "category", _category_for(code))
    _put(identity, "dataflows", list(dataflows) if dataflows else None)
    identity["found"] = True
    identity["has_rdm"] = has_rdm
    identity["has_details"] = has_details
    identity["has_sdmx"] = has_sdmx
    card["identity"] = identity

    # -- reference (long text wins over the short registry copy) -----------
    reference: Dict[str, Any] = {}
    for field in _REFERENCE_FIELDS:
        value = detail.get(field)
        if _clean(value) is None:
            value = record.get(field)
        if field == "definition" and _clean(value) is None:
            value = meta.get("description") or record.get("description")
        _put(reference, field, value)
    if reference:
        card["reference"] = reference

    # -- long_form (paragraphs preserved as '\n\n') ------------------------
    long_form: Dict[str, Any] = {}
    for field in _LONG_FORM_FIELDS:
        value = detail.get(field)
        if _clean(value) is None:
            value = record.get(field)
        _put(long_form, field, value)
    if long_form:
        card["long_form"] = long_form

    # -- taxonomy ----------------------------------------------------------
    taxonomy: Dict[str, Any] = {}
    for field in _TAXONOMY_FIELDS:
        value = record.get(field)
        if field in _LIST_FIELDS:
            _put(taxonomy, field, _as_list(value))
        else:
            _put(taxonomy, field, value)
    if taxonomy:
        card["taxonomy"] = taxonomy

    # -- classification ----------------------------------------------------
    classification: Dict[str, Any] = {}
    for field in _CLASSIFICATION_FIELDS:
        value = record.get(field)
        if field in FLAG_FIELDS and value is not None:
            classification[field] = bool(value)
        elif field not in FLAG_FIELDS:
            _put(classification, field, value)
    if classification:
        card["classification"] = classification

    # -- related / dims ----------------------------------------------------
    related = _related_for(record)
    if related:
        card["related"] = related
    dims = _dims_for(code)
    if dims:
        card["dims"] = dims

    # -- links -------------------------------------------------------------
    links: Dict[str, Any] = {}
    _put(links, "urn", meta.get("urn"))
    # No SDMX row means no dataflow to query: offering an api_query here would
    # be a link to a 404. The RDM record link below is the only one that works.
    if has_sdmx:
        _put(links, "api_query", _api_query(code))
    if has_rdm:
        links["rdm_record"] = RDM_RECORD_URL.format(code=code)
    if links:
        card["links"] = links

    # -- provenance --------------------------------------------------------
    vintage = _vintage()
    provenance: Dict[str, Any] = {}
    _put(provenance, "rdm_id", record.get("rdm_id"))
    if record.get("rdm_published") is not None:
        provenance["rdm_published"] = bool(record.get("rdm_published"))
    _put(provenance, "metadata_vintage", vintage)
    provenance["source"] = PROVENANCE_SOURCE
    _put(provenance, "retrieved", vintage[:10] if vintage else None)
    provenance["citation"] = _citation(code, name or "", taxonomy, vintage)
    card["provenance"] = provenance

    # The locked three-way contract (roadmap pass 3d, item 1): a code known to
    # EITHER source renders a card and says which half is missing; only a code
    # known to neither is an error, and that path returned above.
    if not has_sdmx:
        card["message"] = _MSG_NO_SDMX.format(code=code)
    elif not has_rdm:
        card["message"] = _MSG_NO_RDM.format(code=code)

    return card


def _category_for(code: str) -> str:
    """Organizational category (dataflow family) — the package's existing notion.

    Resolved by :func:`unicefdata.indicator_registry._infer_category`: the first
    dataflow listed for the code's prefix in ``_dataflow_fallback_sequences.yaml``,
    else the prefix→category table, else ``GLOBAL_DATAFLOW``. Offline by
    construction (no codelist cache read, so no network fetch).
    """
    try:
        from unicefdata.indicator_registry import _infer_category

        return _infer_category(code)
    except Exception:  # pragma: no cover - registry always ships
        return ""


def _api_query(code: str) -> Optional[str]:
    """SDMX data URL for the indicator's primary dataflow (Stata-card parity)."""
    try:
        from unicefdata.indicator_registry import primary_dataflow

        dataflow = primary_dataflow(code)
    except Exception:  # pragma: no cover
        dataflow = None
    if not dataflow:
        return None
    return SDMX_DATA_URL.format(dataflow=dataflow, code=code)


# ---------------------------------------------------------------------------
# describe_indicator()'s stable flat view over the card
# ---------------------------------------------------------------------------

def card_to_describe(card: Dict[str, Any]) -> Dict[str, Any]:
    """Flatten a card into ``describe_indicator()``'s documented return shape.

    The flat view is the historical contract: the short registry record merged
    with the long-form details record (long text overriding the truncated short
    copy), plus ``code`` and — for unknown codes or codes without an RDM record
    — ``message``. Mapping from the card:

    ==========================  ================================================
    Flat key                    Card location
    ==========================  ================================================
    ``code``                    ``card['code']``
    ``message``                 ``card['message']``
    ``name``                    ``card['identity']['name']``
    ``definition``, ``numerator``, ``denominator``, ``additional_details``,
    ``aggregation_method``, ``aggregation_population``
                                ``card['reference'][...]``
    ``rationale``, ``concepts``, ``computation_method``, ``limitations``,
    ``sdg_progress_methodology``
                                ``card['long_form'][...]``
    ``sector``, ``domain``, ``subdomain``, ``indicator_type``, ``custodian``
                                ``card['taxonomy'][...]``
    ``co_custodians``, ``data_sources``, ``tags``
                                ``card['taxonomy'][...]`` (flat view keeps the
                                original ``"a; b"`` scalars; the card splits
                                them into lists)
    ``sdg_target``, ``sp_indicator``, ``is_*``
                                ``card['classification'][...]``
    ``related_indicators``      ``card['related']`` (flat view keeps the raw
                                ``"A; B"`` scalar — duplicates and all; the
                                card's list is de-duplicated)
    ``rdm_id``, ``rdm_published``
                                ``card['provenance'][...]``
    ``dataflow``, ``unit``, ``dimensions``, ``source``, ``description``,
    ``rdm_code``                registry passthrough (not carried by the card)
    ==========================  ================================================
    """
    code = card.get("code", "")
    if not card.get("found"):
        return {"code": code, "message": card.get("message", _MSG_UNKNOWN.format(code=code))}

    record, detail, _ = _records(code)
    result: Dict[str, Any] = {"code": code}
    result.update(record)
    result.update(detail)
    result["code"] = code
    message = card.get("message")
    if message:
        result["message"] = message
    return result


# ---------------------------------------------------------------------------
# Card export — YAML *and* JSON, identical keys and values
# ---------------------------------------------------------------------------

class _CardDumper(yaml.SafeDumper):
    """SafeDumper that writes multi-paragraph strings as literal blocks.

    Subclassed (rather than reusing :class:`unicefdata.yaml_formatter.YAMLFormatter`)
    because that class registers its representer on the *global* ``yaml.Dumper``,
    which would change how every other dump in the process is formatted.
    """


def _literal_str_representer(dumper, data):
    if "\n" in data:
        return dumper.represent_scalar("tag:yaml.org,2002:str", data, style="|")
    return dumper.represent_scalar("tag:yaml.org,2002:str", data)


_CardDumper.add_representer(str, _literal_str_representer)


def card_document(
    card: Dict[str, Any],
    generated_at: Optional[str] = None,
) -> Dict[str, Any]:
    """Build the export document — the one payload both writers serialise.

    YAML and JSON exports are the *same* document in two encodings, so this
    builder is the single place the exported key set is decided. Emitting each
    format from its own assembly is how the two drifted apart before.

    ``_metadata`` keys: ``generated_by`` (``"unicefData python <version>"``),
    ``content_type`` (``"indicator_card"``), ``code``, ``metadata_vintage``,
    ``rdm_record``, ``api_query``, and ``generated_at`` when supplied. Absent
    values are omitted.

    Raises:
        KeyError: when the card is a not-found card. Exporting an unknown code
            is an error in all three languages (R ``stop()``s, Stata exits
            111): a ``found: false`` document is not a card, and writing one
            handed downstream readers an artifact that looked like one. A code
            that *is* known but carries no RDM record still exports — that is a
            real card with fewer sections.
    """
    from unicefdata import __version__

    if not card.get("found"):
        code = card.get("code", "")
        raise KeyError(
            card.get("message")
            or f"indicator {code!r} not found in the unicefData registry"
        )

    links = card.get("links") or {}
    provenance = card.get("provenance") or {}

    header: Dict[str, Any] = {
        "generated_by": f"unicefData python {__version__}",
        "content_type": "indicator_card",
        "code": card.get("code", ""),
    }
    _put(header, "metadata_vintage", provenance.get("metadata_vintage"))
    _put(header, "rdm_record", links.get("rdm_record"))
    _put(header, "api_query", links.get("api_query"))
    _put(header, "generated_at", generated_at)

    document: Dict[str, Any] = {"_metadata": header}
    document["code"] = card.get("code", "")
    document["found"] = bool(card.get("found"))
    if card.get("message"):
        document["message"] = card["message"]
    for section in CARD_SECTIONS:
        if section in card:
            document[section] = card[section]
    return document


def export_format_for(
    path: Union[str, Path],
    format: Optional[str] = None,
) -> str:
    """Resolve the export encoding: explicit ``format`` wins, else the suffix.

    ``.json`` means JSON; ``.yaml`` / ``.yml`` (and any other suffix) mean YAML,
    which stays the default so an extension-less path keeps its historical
    behaviour. Identical rule in R (``.card_export_format``) and Stata
    (``_unicef_cardexp_fmt``).

    Raises:
        ValueError: for an explicit ``format`` that names no encoding — a
            silent fallback is what let ``saving("card.json")`` write YAML.
    """
    if format is not None and str(format).strip():
        wanted = str(format).strip().lower().lstrip(".")
        if wanted in ("yaml", "yml"):
            return "yaml"
        if wanted == "json":
            return "json"
        raise ValueError(
            f"unknown export format {format!r} (expected 'yaml' or 'json')"
        )
    suffix = Path(path).suffix.lower().lstrip(".")
    return "json" if suffix == "json" else "yaml"


def card_to_yaml(
    card: Dict[str, Any],
    path: Union[str, Path],
    generated_at: Optional[str] = None,
) -> Path:
    """Write a card as a standalone single-indicator YAML file.

    The file carries a top-level ``_metadata`` provenance block followed by the
    card sections. Long-form values keep real paragraphs (literal block
    scalars), and the file round-trips through :func:`yaml.safe_load`.

    Always writes YAML, whatever the file extension — use :func:`card_export`
    (or ``describe_indicator(save=...)``) to pick the encoding from the path.

    Args:
        card: A card from :func:`get_indicator_card`.
        path: Destination file path (parent directories are created).
        generated_at: Optional ISO-8601 timestamp for the provenance block.
            Never auto-filled, so exports stay byte-reproducible in tests.

    Returns:
        The :class:`~pathlib.Path` written.
    """
    path = Path(path)
    document = card_document(card, generated_at=generated_at)

    path.parent.mkdir(parents=True, exist_ok=True)
    with open(path, "w", encoding="utf-8") as handle:
        yaml.dump(
            document,
            handle,
            Dumper=_CardDumper,
            default_flow_style=False,
            allow_unicode=True,
            sort_keys=False,
            width=100,
        )
    return path


def card_to_json(
    card: Dict[str, Any],
    path: Union[str, Path],
    generated_at: Optional[str] = None,
) -> Path:
    """Write a card as a standalone single-indicator JSON file.

    Same document as :func:`card_to_yaml` — same keys, same values, same
    order — so the two files are interchangeable inputs downstream. JSON is the
    form the factsheet template's data island and ``jq`` pipelines read
    natively; long-form paragraphs travel as real ``\\n\\n`` inside JSON
    strings.

    Written with ``ensure_ascii=False`` (so the metadata's accented names and
    ``·``/``—`` glyphs stay themselves rather than ``\\uXXXX`` escapes) and
    ``indent=2``.

    Args:
        card: A card from :func:`get_indicator_card`.
        path: Destination file path (parent directories are created).
        generated_at: Optional ISO-8601 timestamp for the provenance block.

    Returns:
        The :class:`~pathlib.Path` written.
    """
    path = Path(path)
    document = card_document(card, generated_at=generated_at)

    path.parent.mkdir(parents=True, exist_ok=True)
    with open(path, "w", encoding="utf-8") as handle:
        json.dump(document, handle, ensure_ascii=False, indent=2, sort_keys=False)
        handle.write("\n")
    return path


def card_export(
    card: Dict[str, Any],
    path: Union[str, Path],
    generated_at: Optional[str] = None,
    format: Optional[str] = None,
) -> Path:
    """Write a card as YAML **or** JSON, inferring the format from ``path``.

    The pass-3 export contract: ``card.yaml`` gets YAML, ``card.json`` gets
    JSON, and ``format="json"`` / ``format="yaml"`` overrides the extension
    (for a path like ``card.txt`` or a temporary name). Both encodings carry
    identical keys and values.

    Args:
        card: A card from :func:`get_indicator_card`.
        path: Destination file path (parent directories are created).
        generated_at: Optional ISO-8601 timestamp for the provenance block.
        format: ``"yaml"`` or ``"json"``; ``None`` infers from the extension.

    Returns:
        The :class:`~pathlib.Path` written.

    Raises:
        KeyError: for a not-found card — exporting an unknown code is an error
            in all three languages, and nothing is written.
        ValueError: for an explicit ``format`` that names no encoding.
    """
    if export_format_for(path, format) == "json":
        return card_to_json(card, path, generated_at=generated_at)
    return card_to_yaml(card, path, generated_at=generated_at)


# ---------------------------------------------------------------------------
# Text renderer — mirrors the Stata info() card section order
# ---------------------------------------------------------------------------

def terminal_width() -> int:
    """The card width to use when the caller names none.

    The terminal's own width (``shutil.get_terminal_size``, which honours
    ``COLUMNS``), clamped to :data:`_MIN_WIDTH`/:data:`_MAX_WIDTH`; the
    :data:`_CARD_WIDTH` fallback when there is no terminal (a captured stdout,
    a notebook, a CI log). The Stata card does the same with ``c(linesize)``.
    """
    try:
        columns = _terminal_size().columns
    except Exception:  # pragma: no cover - platform dependent
        columns = _CARD_WIDTH
    return _clamp_width(columns)


def _terminal_size(fallback: Tuple[int, int] = (_CARD_WIDTH, 24)) -> os.terminal_size:
    """Terminal probe, isolated so tests can simulate a missing terminal.

    Tests must patch THIS, never ``shutil.get_terminal_size`` itself: pytest's
    own terminal reporter calls that function while writing each test's
    progress line — i.e. while a global patch is still live — so patching it
    process-wide raises inside pytest and aborts the run with INTERNALERROR
    (every test passing, exit code 1).
    """
    return shutil.get_terminal_size(fallback=fallback)


def _clamp_width(width: Any) -> int:
    """Clamp a requested width into the renderable range."""
    try:
        value = int(width)
    except (TypeError, ValueError):
        return _CARD_WIDTH
    return max(_MIN_WIDTH, min(_MAX_WIDTH, value))


def _resolve_width(width: Optional[int]) -> int:
    """``width=None`` means "ask the terminal"; anything else is clamped."""
    if width is None:
        return terminal_width()
    return _clamp_width(width)


def _wrap(
    text: str,
    indent: int,
    width: int = _CARD_WIDTH,
    break_long_words: bool = False,
) -> List[str]:
    pad = " " * indent
    lines = textwrap.wrap(
        text,
        width=width,
        initial_indent=pad,
        subsequent_indent=pad,
        break_long_words=break_long_words,
        break_on_hyphens=False,
    )
    return lines or [pad + text]


def _field_lines(label: str, value: Any, width: int = _CARD_WIDTH) -> List[str]:
    """Two-column card field: label in the gutter, value wrapped at col 15."""
    paras = paragraphs(value) if isinstance(value, str) else []
    if not paras:
        return []
    lines: List[str] = []
    head = (" " + label).ljust(_GUTTER)
    first = textwrap.wrap(
        paras[0],
        width=width,
        initial_indent=head,
        subsequent_indent=" " * _GUTTER,
        break_long_words=False,
        break_on_hyphens=False,
    )
    lines.extend(first or [head + paras[0]])
    for para in paras[1:]:
        lines.extend(_wrap(para, _GUTTER, width))
    return lines


def _section_lines(label: str, text: Any, full: bool, width: int = _CARD_WIDTH) -> List[str]:
    """One ``Indicator details`` section: label line, then body at the gutter.

    Layout v2: the label owns its line (narrative labels are longer than the
    gutter), the body starts at column 15 like every card value, and the
    ``(paragraph 1 of N)`` annotation appears **only when N > 1** at a fixed
    column so the annotations align. The annotation names no option — the
    section header carries the one ``full=True`` hint.
    """
    paras = paragraphs(text)
    if not paras:
        return []
    n = len(paras)
    head = f" {label}"
    if not full and n > 1:
        annotation = f"(paragraph 1 of {n})"
        head += " " * max(_ANNOT_COL - len(head), 2) + annotation
    lines = [head]
    shown = paras if full else paras[:1]
    for i, para in enumerate(shown):
        lines.extend(_wrap(para, _GUTTER, width))
        if i < len(shown) - 1:
            lines.append("")
    return lines


def _details_header_lines(full: bool, width: int = _CARD_WIDTH) -> List[str]:
    """``Indicator details`` banner with the right-aligned ``full=True`` hint.

    The hint is shown once for the whole tail (never repeated per section) and
    disappears under ``full=True``, where there is nothing more to print.
    """
    head = f" {_DETAILS_HEADER}"
    if full:
        return [head]
    tag = "full text: full=True"
    return [head + " " * max(width - len(head) - len(tag), 2) + tag]


def _header_lines(card: Dict[str, Any], width: int = _CARD_WIDTH) -> List[str]:
    """``CODE — Name`` with the SDG target right-aligned on the first line.

    A name too long for one line wraps onto a second line at the card gutter
    (column 15) instead of being truncated mid-phrase; the SDG target stays
    right-aligned on the first line either way.
    """
    code = card.get("code", "")
    name = (card.get("identity") or {}).get("name", "")
    text = " ".join((f"{code} — {name}" if name else str(code)).split())
    sdg = (card.get("classification") or {}).get("sdg_target")
    tag = f"SDG {sdg}" if sdg else ""

    room = width - len(tag) - 2 if tag else width
    chunks = textwrap.wrap(
        text,
        width=max(room - 1, _GUTTER),
        initial_indent=" ",
        subsequent_indent="",
        break_long_words=False,
        break_on_hyphens=False,
    ) or [" " + text]

    first = chunks[0]
    remainder = text[len(first.strip()):].lstrip()
    if tag:
        first = first + " " * max(width - len(first) - len(tag), 1) + tag
    lines = [first]
    if remainder:
        lines.extend(_wrap(remainder, _GUTTER, width))
    return lines


def _flags_line(classification: Dict[str, Any]) -> str:
    def glyph(field: str) -> str:
        return "x" if classification.get(field) else "-"

    line = (
        f"SDG {glyph('is_sdg')}   SOWC {glyph('is_sowc')}   "
        f"COVID {glyph('is_covid')}   Emergency {glyph('is_emergency')}"
    )
    if classification.get("is_countdown2030"):
        line += "   Countdown2030 x"
    if classification.get("is_unicef_custodian"):
        line += "   Custodian x"
    return line


def _link_lines(links: Dict[str, Any], full: bool, width: int) -> List[str]:
    """The ``Links`` row — labelled affordances, never a raw URL inline.

    A printed URL is 100+ characters and blew straight through the card rule at
    every width (the defect layout v2 removed from the Stata card, which prints
    ``{browse}`` links instead). The row therefore carries the same labels the
    Stata card shows — ``methodology & limitations · RDM record · API query`` —
    and the URLs themselves are listed under ``full=True``, one per line on the
    card gutter, hard-wrapped so no rendered line can exceed the card width.
    """
    labels = ["methodology & limitations"]
    urls: List[str] = []
    if links.get("rdm_record"):
        labels.append("RDM record")
        urls.append(str(links["rdm_record"]))
    if links.get("api_query"):
        labels.append("API query")
        urls.append(str(links["api_query"]))

    lines = _field_lines("Links", " · ".join(labels), width)
    if full:
        for url in urls:
            lines.extend(_wrap(url, _GUTTER, width, break_long_words=True))
    return lines


def format_indicator_card(
    card: Dict[str, Any], full: bool = False, width: Optional[int] = None
) -> str:
    """Render a card as the plain-text info card (the string ``info()`` prints).

    Section order mirrors the Stata ``info()`` card, layout v2 (roadmap pass
    ③b) — the **facts block is complete before the narrative**::

        ------------------------------------------------------------
         CME_MRY0T4 — Under-five mortality rate           SDG 3.2.1
        ------------------------------------------------------------
         Definition    Probability of dying between birth and …
         Sector        Child mortality · Type: Impact
         Flags         SDG x   SOWC -   COVID -   Emergency -
         Dataflow      CME, GLOBAL_DATAFLOW
         Disaggreg.    SEX (F M _T) · WEALTH_QUINTILE (Q1 … _T)
         Related (26)  SP_NUM_CEF · MNCH_ANC4 · … · +22 more
         Links         methodology & limitations · RDM record · API query
        ------------------------------------------------------------
         Indicator details                     full text: full=True
        ------------------------------------------------------------
         Why it matters
                       Mortality rates among young children …
         Computation method            (paragraph 1 of 5)
                       The UN Inter-agency Group …
        ------------------------------------------------------------
         Fetch: unicefData(indicator="CME_MRY0T4")
        ------------------------------------------------------------

    One gutter throughout: labels at column 2, values and narrative bodies at
    column 15. The ``Indicator details`` block is omitted whole — header, rule
    and all — for the 661 of 738 indicators with no long-form record.

    The ``Fetch:`` hint carries **no** ``countries=``: that is the call which
    pulls every country, matching the clickable Stata card. Add
    ``countries=["AFG", "BGD"]`` yourself to restrict the pull.

    Args:
        card: A card from :func:`get_indicator_card`.
        full: Print every long-form paragraph (and the link URLs) instead of the
            first-paragraph tier.
        width: Card width. ``None`` (default) asks the terminal — see
            :func:`terminal_width`; any value is clamped to 40…255. **No line
            of the rendered card ever exceeds it.**
    """
    width = _resolve_width(width)
    if not card.get("found"):
        return "\n".join(
            [
                "-" * width,
                f" {card.get('code', '')} — not found",
                "-" * width,
                *_wrap(card.get("message", ""), 1, width),
                "-" * width,
            ]
        )

    rule = "-" * width
    reference = card.get("reference") or {}
    taxonomy = card.get("taxonomy") or {}
    classification = card.get("classification") or {}
    long_form = card.get("long_form") or {}
    identity = card.get("identity") or {}
    links = card.get("links") or {}

    lines: List[str] = [rule]
    lines.extend(_header_lines(card, width))
    lines.append(rule)

    lines.extend(_field_lines("Definition", reference.get("definition"), width))

    # Sector · Type · Source
    parts = [taxonomy.get(k) for k in ("sector", "domain", "subdomain")]
    seen: List[str] = []
    for part in parts:
        if part and part not in seen:
            seen.append(part)
    sector_line = " > ".join(seen)
    if taxonomy.get("indicator_type"):
        sector_line += (" · " if sector_line else "") + f"Type: {taxonomy['indicator_type']}"
    source = taxonomy.get("custodian")
    if not source and taxonomy.get("data_sources"):
        source = "; ".join(taxonomy["data_sources"])
    if source:
        sector_line += (" · " if sector_line else "") + f"Source: {source}"
    lines.extend(_field_lines("Sector", sector_line, width))

    if identity.get("has_rdm"):
        lines.extend(_field_lines("Flags", _flags_line(classification), width))

    dataflows = identity.get("dataflows")
    if dataflows:
        lines.extend(_field_lines("Dataflow", ", ".join(dataflows), width))

    dims = card.get("dims") or []
    if dims:
        items = []
        for dim in dims:
            codes = dim.get("codes") or []
            items.append(f"{dim['dimension']} ({' '.join(codes)})" if codes else dim["dimension"])
        lines.extend(_field_lines("Disaggreg.", " · ".join(items), width))

    # Dedupe again at render time: a hand-built card never shows a dishonest tally.
    related = _dedupe([r.get("code", "") for r in (card.get("related") or [])])
    if related:
        shown = related[:_RELATED_SHOWN]
        extra = len(related) - len(shown)
        text = _RELATED_SEP.join(shown)
        if extra > 0:
            text += f"{_RELATED_SEP}+{extra} more"
        lines.extend(_field_lines(f"Related ({len(related)})", text, width))

    lines.extend(_link_lines(links, full, width))

    # The card NEVER dead-ends and never lies about what it is showing:
    # when one of the two upstream halves is missing, say so ON the card
    # rather than only in the returned dict (roadmap pass 3d, item 1).
    if card.get("message"):
        lines.extend(_field_lines("Note", card["message"], width))

    lines.append(rule)

    # -- Indicator details: the narrative tail, omitted whole when empty -----
    body: List[str] = []
    body.extend(_section_lines("Why it matters", long_form.get("rationale"), full, width))
    body.extend(_section_lines("Concepts", long_form.get("concepts"), full, width))
    body.extend(
        _section_lines("Computation method", long_form.get("computation_method"), full, width)
    )
    body.extend(_section_lines("Limitations", long_form.get("limitations"), full, width))
    if body:
        lines.extend(_details_header_lines(full, width))
        lines.append(rule)
        lines.extend(body)
        lines.append(rule)

    # The suggested call fetches EVERY country: countries=None is the engine's
    # documented "all countries" form (sdmx_client logs "Fetching … for ALL
    # countries"), and a hint that hardcoded a two-country subset handed anyone
    # who copied it two rows' worth of the database instead of the database
    # (roadmap, "Bug — clickable Fetch/search links suggest a 2-country
    # subset"). The country-filtered form stays a labelled example in the docs.
    code = card.get("code", "")
    if identity.get("has_sdmx", True):
        lines.extend(_wrap(f'Fetch: unicefData(indicator="{code}")', 1, width))
    else:
        # Reference-only: no dataflow to fetch from, so a fetch hint would
        # hand the reader a query that can only come back empty.
        lines.extend(
            _wrap(f'Reference only: describe_indicator("{code}")', 1, width)
        )
    lines.append(rule)
    return "\n".join(lines)


def _safe_print(text: str) -> None:
    """Print, degrading gracefully on consoles that cannot encode the glyphs."""
    try:
        print(text)
    except UnicodeEncodeError:  # pragma: no cover - console-encoding dependent
        encoding = getattr(sys.stdout, "encoding", None) or "ascii"
        fallback = (
            text.replace("—", "--").replace("·", "*").replace("≥", ">=")
        )
        print(fallback.encode(encoding, errors="replace").decode(encoding))


def info(
    code: str,
    full: bool = False,
    quiet: bool = False,
    width: Optional[int] = None,
) -> Dict[str, Any]:
    """Print the indicator card as text and return the card dict.

    The text card mirrors the Stata ``unicefdata, info()`` card, layout v2 —
    the same section order and labels in all three languages:

    1. header — ``CODE — Name`` with the SDG target right-aligned (a long name
       wraps to a second line at the gutter rather than truncating);
    2. **facts**, complete before any narrative — ``Definition``, ``Sector``
       (type and source on the same line), ``Flags``, ``Dataflow``,
       ``Disaggreg.``, ``Related (N)`` (distinct codes, first four then
       ``+K more``) and ``Links`` (labelled affordances — ``methodology &
       limitations · RDM record · API query``; the URLs themselves are listed
       at the gutter under ``full=True``, never inline where they would
       overrun the rule);
    3. ``Indicator details`` — ``Why it matters``, ``Concepts``, ``Computation
       method``, ``Limitations``. Only the first paragraph of each is printed
       and a section with more carries ``(paragraph 1 of N)``; the block header
       names the option once (``full text: full=True``). The whole block —
       header, rule and all — is omitted for indicators with no long-form
       record;
    4. the closing ``Fetch:`` hint.

    The card is rendered at the **terminal's width** (clamped to 40…255),
    exactly as the Stata card tracks ``c(linesize)``; labels sit at column 2 and
    every value and narrative body at column 15.

    Args:
        code: UNICEF indicator code, e.g. ``"CME_MRY0T4"``.
        full: Print every paragraph of the long-form sections instead of the
            first-paragraph tier (and drop the tiering annotations), plus the
            link URLs.
        quiet: Assemble and return the card without printing.
        width: Card width. ``None`` (default) asks the terminal
            (:func:`terminal_width`), falling back to 78 when there is none.

    Returns:
        The card dict from :func:`get_indicator_card` (also for unknown codes,
        which print a short not-found card and carry ``found: False``).

    Examples:
        >>> card = info("CME_MRY0T4")             # doctest: +SKIP
        >>> card = info("CME_MRY0T4", full=True)  # doctest: +SKIP
        >>> card = info("CME_MRY0T4", width=110)  # doctest: +SKIP
        >>> card = info("CME_MRY0T4", quiet=True)['classification']['is_sdg']
        ... # doctest: +SKIP
    """
    card = get_indicator_card(code)
    if not quiet:
        _safe_print(format_indicator_card(card, full=full, width=width))
    return card


# ---------------------------------------------------------------------------
# Search index over the card store
# ---------------------------------------------------------------------------

_SEARCH_INDEX: Optional[Dict[str, dict]] = None
_SEARCH_INDEX_TOKEN: Optional[int] = None


def search_index(refresh: bool = False) -> Dict[str, dict]:
    """Lightweight per-code search rows built from the card store.

    Each row carries the searchable free-text fields plus the filterable card
    facets: ``name``, ``sector``, ``indicator_type``, ``sdg_target``,
    ``custodian``, ``tags`` and the six boolean flags. Cached; the cache is keyed
    on the identity of the loaded registry so ``clear_cache()`` invalidates it.

    Note: assembling this index does **not** build full cards (no dataflow
    schema reads) — it is the search-shaped projection of the same store.
    """
    global _SEARCH_INDEX, _SEARCH_INDEX_TOKEN

    registry = _registry()
    details = _details()
    token = id(registry) ^ id(details)
    if not refresh and _SEARCH_INDEX is not None and _SEARCH_INDEX_TOKEN == token:
        return _SEARCH_INDEX

    meta_store = _codelist_metadata()

    index: Dict[str, dict] = {}
    for code, record in registry.items():
        if not isinstance(record, dict):
            continue
        detail = details.get(code) if isinstance(details.get(code), dict) else {}
        row: Dict[str, Any] = {
            "code": code,
            "dataflows": _dataflows_of(code, record, meta_store),
            "name": _clean(record.get("name")) or "",
            "sector": _clean(record.get("sector")) or "",
            "indicator_type": _clean(record.get("indicator_type")) or "",
            "sdg_target": _clean(record.get("sdg_target")) or "",
            "custodian": _clean(record.get("custodian")) or "",
            "co_custodians": _clean(record.get("co_custodians")) or "",
            "tags": _as_list(record.get("tags")) or [],
            "flags": {f for f in FLAG_FIELDS if record.get(f)},
        }
        definition = detail.get("definition") or record.get("definition") or record.get("description")
        text: Dict[str, str] = {
            "code": code,
            "name": row["name"],
            "definition": _clean(definition) or "",
        }
        for field in ("rationale", "concepts", "computation_method", "limitations"):
            text[field] = _clean(detail.get(field) or record.get(field)) or ""
        text["tags"] = "; ".join(row["tags"])
        row["text"] = text
        index[code] = row

    _SEARCH_INDEX = index
    _SEARCH_INDEX_TOKEN = token
    return index


def _dataflows_of(
    code: str,
    record: Optional[dict] = None,
    meta_store: Optional[Dict[str, dict]] = None,
) -> List[str]:
    """The dataflows an indicator belongs to, upper-cased.

    ONE source in all three languages: the SDMX codelist metadata
    (``_unicefdata_indicators_metadata.yaml``), whose ``dataflows`` list is the
    indicator's real membership — ``CME_MRY0T4`` is in ``CME`` *and*
    ``GLOBAL_DATAFLOW``.

    **Evidenced membership only.** A code the codelist carries no ``dataflows``
    for reports *no* membership and is absent from every ``dataflow()`` search.
    There is deliberately no fallback to the registry's ``dataflow`` field:
    that field reads ``GLOBAL_DATAFLOW`` for all 738 registry codes, so using
    it would not recover a real membership, it would assert a constant for
    every code we have no dataflow data on (it inflated
    ``dataflow('GLOBAL_DATAFLOW')`` from the 358 evidenced codes to 616, and
    diverged from Stata, which never did it).

    This is deliberately NOT ``category``: the category is one organisational
    label per code, while membership is a set (roadmap pass 3d, item 3).
    """
    if meta_store is None:
        meta_store = _codelist_metadata()
    meta = meta_store.get(code)
    values = (meta or {}).get("dataflows") if isinstance(meta, dict) else None
    # NO fallback to the registry's ``dataflow`` field. It reads
    # ``GLOBAL_DATAFLOW`` for all 738 registry codes, so it carries no
    # per-indicator information: using it would not recover a real membership,
    # it would assert a constant for every code the codelist has no data on.
    # That inflated dataflow('GLOBAL_DATAFLOW') from the 358 codes the codelist
    # actually evidences to 616, and diverged from Stata, which never did it.
    # A code with no codelist entry now reports no membership - honest, and
    # identical in all three languages.
    if not values:
        return []
    if isinstance(values, str):
        values = [v for v in values.replace(";", ",").split(",")]
    out: List[str] = []
    for value in values:
        text = str(value).strip().upper()
        if text and text not in out:
            out.append(text)
    return out


def clear_search_index() -> None:
    """Drop the cached search index (called by ``clear_cache()``)."""
    global _SEARCH_INDEX, _SEARCH_INDEX_TOKEN
    _SEARCH_INDEX = None
    _SEARCH_INDEX_TOKEN = None


def snippet(field: str, text: str, needle: str, context: int = 30) -> str:
    """``"field: ...matched text..."`` — a one-line why-it-matched fragment."""
    flat = " ".join(text.split())
    pos = flat.lower().find(needle.lower())
    if pos < 0:
        return f"{field}: {flat[: context * 2]}".rstrip()
    start = max(0, pos - context)
    end = min(len(flat), pos + len(needle) + context)
    fragment = flat[start:end]
    if start > 0:
        fragment = "..." + fragment
    if end < len(flat):
        fragment = fragment + "..."
    return f"{field}: {fragment}"


def normalize_flags(
    flags: Optional[Union[str, Iterable[str]]]
) -> "tuple[set, list]":
    """Split a user ``flags=`` value into recognised and unrecognised names.

    Accepts one name or an iterable, with or without the ``is_`` prefix, and
    with ``-`` in place of ``_`` (``"unicef-custodian"``). Identical
    normalisation in R (``.card_normalize_flags``) and Stata
    (``_unicef_card_search.ado``).

    Returns:
        ``(known, unknown)`` — ``known`` is the set of canonical ``is_*``
        names, ``unknown`` the input spellings that name no flag, in order.
        A **non-empty** ``flags=`` whose ``known`` set is empty must match
        nothing (the filter is never dropped) — see the Stata regression this
        rule was written for (roadmap pass ③b, finding 1).
    """
    if flags is None:
        return set(), []
    wanted = [flags] if isinstance(flags, str) else list(flags)
    known: set = set()
    unknown: List[str] = []
    for flag in wanted:
        raw = str(flag).strip()
        if not raw:
            continue
        key = raw.lower().replace("-", "_")
        if not key.startswith("is_"):
            key = "is_" + key
        if key in FLAG_FIELDS:
            known.add(key)
        else:
            unknown.append(raw)
    return known, unknown


def filter_supplied(value: Any) -> bool:
    """Was a search filter **supplied** at all?

    The locked rule, identical in R (``.card_filter_supplied``) and Stata
    (``_unicef_search_test``): a filter is *absent* when the caller passed
    ``None``, ``""`` or a sequence with nothing but empty strings in it — and
    *supplied* the moment any character reaches it, whitespace included. A
    supplied filter that then normalises to nothing matches **zero** rows; it is
    never dropped, and never degrades into "substring of the empty string",
    which is how ``sector="   "`` used to return the whole store.
    """
    if value is None:
        return False
    if isinstance(value, str):
        return value != ""
    if isinstance(value, (list, tuple, set, frozenset)):
        return any(filter_supplied(item) for item in value)
    return str(value) != ""


def sdg_prefix_matches(target: str, prefix: str) -> bool:
    """Does ``target`` fall under the SDG ``prefix``, on a target boundary?

    ``sdg("3")`` means *all of Goal 3*, so the character after the prefix must
    be a ``.`` or the end of the string: ``"3"`` matches ``"3.2.1"`` but
    ``"1"`` must **not** match ``"16.2.1"`` (roadmap pass ③b, finding 2;
    docs/RDM_API_REFERENCE.md §5.3). Identical rule in R and Stata.

    A **supplied** prefix that normalises to nothing — ``sdg(".")``,
    ``sdg("...")``, ``sdg("  ")`` — matches **nothing**. It used to normalise to
    the empty needle and then match everything, i.e. the filter silently dropped
    itself and ``sdg(".")`` returned the whole store; the same class of bug as
    the ``flags()`` fix (roadmap pass ③b, finding 1), and just as poisonous to
    AND-composition. Only a genuinely absent prefix (``""``/``None``) is "no
    filter at all".
    """
    raw = "" if prefix is None else str(prefix)
    needle = raw.strip().lower().rstrip(".")
    if not needle:
        return not raw
    hay = str(target).strip().lower()
    return hay == needle or hay.startswith(needle + ".")


def match_row(
    code: str,
    query: Optional[str] = None,
    fields: Optional[Sequence[str]] = None,
    indicator_type: Optional[str] = None,
    sdg: Optional[str] = None,
    flags: Optional[Union[str, Iterable[str]]] = None,
    sector: Optional[str] = None,
    custodian: Optional[str] = None,
    tag: Optional[str] = None,
    dataflow: Optional[str] = None,
) -> Optional[Dict[str, Any]]:
    """Apply the card-store filters to one code.

    Returns the row payload (``sector``, ``indicator_type``, ``sdg_target``,
    ``match``) when the code satisfies every supplied filter, else ``None``.
    Filters AND-compose; ``flags`` ORs internally (and a ``flags`` value that
    names no known flag matches nothing); ``sdg`` prefix-matches on a target
    boundary (``sdg="1"`` does not reach ``16.2.1``) and, like ``flags``,
    matches nothing when a supplied value normalises away (``sdg="."``);
    ``dataflow`` is an exact (case-insensitive) match against the indicator's
    dataflow **membership**, so ``dataflow="CME"`` finds every indicator
    carried by the CME dataflow; all matching is case-insensitive.
    """
    row = search_index().get(code)

    # Filters that need a card row: a code outside the card store can only pass
    # when no card-backed filter was requested.
    card_filters = (indicator_type, sdg, sector, custodian, tag, flags, dataflow)
    if row is None:
        if any(filter_supplied(f) for f in card_filters):
            return None
        row = {
            "code": code,
            "dataflows": [],
            "name": "",
            "sector": "",
            "indicator_type": "",
            "sdg_target": "",
            "custodian": "",
            "co_custodians": "",
            "tags": [],
            "flags": set(),
            "text": {"code": code, "name": ""},
        }

    if filter_supplied(indicator_type):
        needle = str(indicator_type).strip().lower()
        if not needle:
            return None
        if row["indicator_type"].strip().lower() != needle:
            return None
    if filter_supplied(sdg):
        if not sdg_prefix_matches(row["sdg_target"], sdg):
            return None
    if filter_supplied(sector):
        needle = str(sector).strip().lower()
        if not needle:
            return None
        if needle not in row["sector"].lower():
            return None
    if filter_supplied(custodian):
        needle = str(custodian).strip().lower()
        if not needle:
            return None
        haystack = f"{row['custodian']} {row['co_custodians']}".lower()
        if needle not in haystack:
            return None
    if filter_supplied(tag):
        needle = str(tag).strip().lower()
        if not needle:
            return None
        if not any(needle in t.lower() for t in row["tags"]):
            return None
    if filter_supplied(flags):
        # A supplied flags= that normalises to nothing matches NOTHING; the
        # filter is never silently dropped (roadmap pass ③b, finding 1).
        known, _unknown = normalize_flags(flags)
        if not (known & row["flags"]):
            return None
    if filter_supplied(dataflow):
        wanted = str(dataflow).strip().upper()
        if not wanted:
            return None
        if wanted not in (row.get("dataflows") or []):
            return None

    match = ""
    if query:
        needle = str(query).strip().lower()
        search_fields = tuple(fields) if fields else SEARCH_TEXT_FIELDS
        hit = False
        for field in search_fields:
            key = "definition" if field == "description" else field
            value = row["text"].get(key, "")
            if value and needle in value.lower():
                match = snippet(key, value, needle)
                hit = True
                break
        if not hit:
            return None

    return {
        "code": code,
        "name": row["name"],
        "sector": row["sector"],
        "indicator_type": row["indicator_type"],
        "sdg_target": row["sdg_target"],
        "match": match,
    }
