"""Offline query surface over ``_unicefdata_country_aggregates.yaml``.

The store is produced at sync time by :mod:`unicefdata.crm_client` from
UNICEF DAPM's Country-and-Region-Metadata ETL and ships inside the package,
so everything here works without a network call.

Public functions
----------------
``country_aggregates(iso3=..., agency=..., agg_type=..., code=...)``
    Long table of memberships (one row per country x aggregate).
``aggregate_members(code)``
    Member ISO3 codes of one aggregate, e.g. ``"UNICEF_LAC"``.
``list_aggregates(agency=..., agg_type=...)``
    One row per aggregate with agency, type, name, label, parent, size.
``aggregate_codes()``
    Every aggregate code - what ``geo_type`` uses to tag aggregate rows.

Enrichment maps (ISO3 -> label) used by ``add_metadata``:
``reporting_region_map``, ``programme_region_map``, ``income_group_map``,
``continent_map``, ``who_region_map``, ``wb_region_map`` and the boolean
``sids_map`` / ``ldc_map`` / ``lldc_map``.

R mirrors these as ``unicefCountryAggregates()`` / ``unicefAggregateMembers()``
/ ``unicefListAggregates()``; Stata as ``unicefdata aggregates, country() |
members() | list``.
"""

from __future__ import annotations

import os
from pathlib import Path
from typing import Any, Dict, Iterable, List, Optional, Set

import yaml

FILE_COUNTRY_AGGREGATES = "_unicefdata_country_aggregates.yaml"
ENV_OVERRIDE = "UNICEFDATA_COUNTRY_AGGREGATES"

# Aggregate types (aggregate_type_id in the ETL) behind each enrichment column.
TYPE_REPORTING_REGION = "UNICEF_REP_REG_GLOBAL"
TYPE_PROGRAMME_REGION = "UNICEF_PROG_REG_GLOBAL"
TYPE_WB_INCOME = "WB_INCOME"
TYPE_WB_REGION = "WB_REG_GLOBAL"
TYPE_WHO_REGION = "WHO_REG_GLOBAL"
TYPE_UNSD = "UNSDG_REGION_GLOBAL"

# UNSD M49 codes that keep the legacy six-continent labels: the ETL's
# continental hierarchy stops at "Americas", so North/South America are
# recomposed from the M49 sub-regions (Northern America + Central America +
# Caribbean = North America; South America stands alone).
_CONTINENT_TOP = {
    "UNSDG_AFRICA": "Africa",
    "UNSDG_ASIA": "Asia",
    "UNSDG_EUROPE": "Europe",
    "UNSDG_OCEANIA": "Oceania",
}
_CONTINENT_NORTH_AMERICA = {"UNSDG_NORTHERNAMR", "UNSDG_CENTRALAMR", "UNSDG_CARIBBEAN"}
_CONTINENT_SOUTH_AMERICA = {"UNSDG_SOUTHAMR"}

_cache: Dict[str, Any] = {"path": None, "doc": None}


# ---------------------------------------------------------------------------
# Loading
# ---------------------------------------------------------------------------

def _candidate_paths(metadata_dir: Optional[str | Path] = None) -> List[Path]:
    cands: List[Path] = []
    env = os.environ.get(ENV_OVERRIDE, "").strip()
    if env:
        cands.append(Path(env))
    if metadata_dir:
        cands.append(Path(metadata_dir) / FILE_COUNTRY_AGGREGATES)
    package_dir = Path(__file__).resolve().parent
    cands.append(package_dir / "metadata" / "current" / FILE_COUNTRY_AGGREGATES)
    root = package_dir.parents[1]
    cands.append(root / "metadata" / "current" / FILE_COUNTRY_AGGREGATES)
    cands.append(root / "stata" / "src" / "_" / FILE_COUNTRY_AGGREGATES)
    return cands


def find_country_aggregates_path(metadata_dir: Optional[str | Path] = None
                                 ) -> Optional[Path]:
    """First existing store on the search path, or ``None``."""
    for cand in _candidate_paths(metadata_dir):
        if cand.is_file():
            return cand
    return None


def load_country_aggregates(path: Optional[str | Path] = None, *,
                            metadata_dir: Optional[str | Path] = None,
                            refresh: bool = False) -> Dict[str, Any]:
    """Parsed store (``_metadata`` / ``aggregates`` / ``countries``), cached.

    Raises ``FileNotFoundError`` with a fix hint when no store can be found.
    """
    resolved = Path(path) if path else find_country_aggregates_path(metadata_dir)
    if resolved is None or not resolved.is_file():
        searched = "\n    ".join(str(p) for p in _candidate_paths(metadata_dir))
        raise FileNotFoundError(
            f"[unicefdata.aggregates] {FILE_COUNTRY_AGGREGATES} not found.\n"
            f"  Searched:\n    {searched}\n"
            "  Fix: reinstall the package (the store ships with it), or run "
            "`python -m unicefdata.crm_client` to regenerate it, or point "
            f"{ENV_OVERRIDE} at a copy."
        )
    if (not refresh and _cache["doc"] is not None
            and _cache["path"] == resolved.resolve()):
        return _cache["doc"]
    with open(resolved, encoding="utf-8") as fh:
        doc = yaml.safe_load(fh) or {}
    if not isinstance(doc.get("aggregates"), dict) or not isinstance(doc.get("countries"), dict):
        raise ValueError(
            f"[unicefdata.aggregates] {resolved} is not a country-aggregates "
            "store (expected top-level 'aggregates:' and 'countries:' maps).\n"
            "  Fix: regenerate it with `python -m unicefdata.crm_client`."
        )
    _cache["path"] = resolved.resolve()
    _cache["doc"] = doc
    return doc


def clear_country_aggregates_cache() -> None:
    """Forget the cached store (``clear_cache()`` calls this)."""
    _cache["path"] = None
    _cache["doc"] = None


def _doc(doc: Optional[Dict[str, Any]]) -> Dict[str, Any]:
    return doc if doc is not None else load_country_aggregates()


def _split(value: Any) -> List[str]:
    if value is None:
        return []
    if isinstance(value, (list, tuple)):
        return [str(v) for v in value if str(v)]
    return [tok for tok in str(value).split() if tok]


# ---------------------------------------------------------------------------
# Queries
# ---------------------------------------------------------------------------

def aggregate_codes(doc: Optional[Dict[str, Any]] = None) -> Set[str]:
    """All aggregate codes in the store (for ``geo_type`` and validation)."""
    try:
        return set(_doc(doc)["aggregates"].keys())
    except (FileNotFoundError, ValueError):
        return set()


def list_aggregates(agency: Optional[str] = None, agg_type: Optional[str] = None,
                    doc: Optional[Dict[str, Any]] = None):
    """One row per aggregate: code, agency, type, type_name, name, label,
    parent, n_members."""
    import pandas as pd
    d = _doc(doc)
    rows = []
    for code, a in d["aggregates"].items():
        if agency and str(a.get("agency", "")).upper() != agency.upper():
            continue
        if agg_type and str(a.get("type", "")).upper() != agg_type.upper():
            continue
        rows.append({
            "code": code,
            "agency": a.get("agency", ""),
            "type": a.get("type", ""),
            "type_name": a.get("type_name", ""),
            "name": a.get("name", ""),
            "label": a.get("label", ""),
            "parent": a.get("parent", "") or "",
            "n_members": int(a.get("n_members", len(_split(a.get("members"))))),
        })
    return pd.DataFrame(rows, columns=["code", "agency", "type", "type_name", "name",
                                       "label", "parent", "n_members"])


def aggregate_members(code: str, doc: Optional[Dict[str, Any]] = None) -> List[str]:
    """Member ISO3 codes of one aggregate (sorted)."""
    d = _doc(doc)
    key = str(code).strip()
    aggs = d["aggregates"]
    if key not in aggs:
        upper = key.upper()
        hits = [c for c in aggs if c.upper() == upper]
        if not hits:
            near = sorted(c for c in aggs if upper and upper in c.upper())[:8]
            hint = f" Did you mean: {', '.join(near)}?" if near else ""
            raise KeyError(
                f"[unicefdata.aggregates] unknown aggregate code {code!r}.{hint}\n"
                "  Fix: list_aggregates() shows every code; filter with agency= / agg_type=."
            )
        key = hits[0]
    return _split(aggs[key].get("members"))


def country_aggregates(iso3: Optional[str | Iterable[str]] = None,
                       agency: Optional[str] = None,
                       agg_type: Optional[str] = None,
                       code: Optional[str] = None,
                       doc: Optional[Dict[str, Any]] = None):
    """Long membership table: one row per country x aggregate.

    Columns: iso3, country, agency, type, type_name, code, name, label, parent.
    All filters are optional and combine with AND; ``iso3`` may be one code
    or an iterable of codes.
    """
    import pandas as pd
    d = _doc(doc)
    want: Optional[Set[str]] = None
    if iso3 is not None:
        codes = [iso3] if isinstance(iso3, str) else list(iso3)
        want = {str(c).strip().upper() for c in codes}
    rows = []
    for country, c in d["countries"].items():
        if want is not None and country.upper() not in want:
            continue
        for agg in _split(c.get("memberships")):
            a = d["aggregates"].get(agg)
            if a is None:
                continue
            if agency and str(a.get("agency", "")).upper() != agency.upper():
                continue
            if agg_type and str(a.get("type", "")).upper() != agg_type.upper():
                continue
            if code and agg.upper() != code.upper():
                continue
            rows.append({
                "iso3": country,
                "country": c.get("name", ""),
                "agency": a.get("agency", ""),
                "type": a.get("type", ""),
                "type_name": a.get("type_name", ""),
                "code": agg,
                "name": a.get("name", ""),
                "label": a.get("label", ""),
                "parent": a.get("parent", "") or "",
            })
    return pd.DataFrame(rows, columns=["iso3", "country", "agency", "type", "type_name",
                                       "code", "name", "label", "parent"])


# ---------------------------------------------------------------------------
# Enrichment maps (ISO3 -> label); empty dict when the store is unavailable
# ---------------------------------------------------------------------------

def _safe_doc(doc: Optional[Dict[str, Any]]) -> Optional[Dict[str, Any]]:
    try:
        return _doc(doc)
    except (FileNotFoundError, ValueError):
        return None


def membership_map(agg_type: str, *, top_level_only: bool = True,
                   type_name_contains: Optional[str] = None,
                   codes: Optional[Iterable[str]] = None,
                   labels: Optional[Dict[str, str]] = None,
                   value: str = "label",
                   doc: Optional[Dict[str, Any]] = None) -> Dict[str, str]:
    """ISO3 -> label (or aggregate code) for the aggregates of one type.

    ``top_level_only`` keeps aggregates with no inferred parent, which is
    what makes the map single-valued for hierarchical taxonomies (UNICEF
    reporting regions nest ESA/WCA under SSA and EECA/WE under ECA).
    ``codes`` restricts to an explicit code set; ``labels`` overrides the
    display label per code; ``value="code"`` returns the aggregate code
    (``UNICEF_SSA``, ``WB_LMI``, ...) instead of the label.
    """
    if value not in ("label", "code"):
        raise ValueError(f"[unicefdata.aggregates] value must be 'label' or 'code', got {value!r}")
    d = _safe_doc(doc)
    if d is None:
        return {}
    wanted = {c.upper() for c in codes} if codes else None
    out: Dict[str, str] = {}
    for code, a in d["aggregates"].items():
        if str(a.get("type", "")).upper() != agg_type.upper():
            continue
        if type_name_contains and type_name_contains.lower() not in str(a.get("type_name", "")).lower():
            continue
        if wanted is not None and code.upper() not in wanted:
            continue
        if wanted is None and top_level_only and (a.get("parent") or ""):
            continue
        if value == "code":
            label = code
        else:
            label = (labels or {}).get(code) or a.get("label") or a.get("name") or code
        for iso3 in _split(a.get("members")):
            out.setdefault(iso3, label)
    return out


def reporting_region_map(doc: Optional[Dict[str, Any]] = None) -> Dict[str, str]:
    """UNICEF reporting region (top level: EAP, ECA, LAC, MENA, NA, SA, SSA)."""
    return membership_map(TYPE_REPORTING_REGION, doc=doc)


def programme_region_map(doc: Optional[Dict[str, Any]] = None) -> Dict[str, str]:
    """UNICEF programme region (regional office: EAPRO, ECARO, ESARO, ...)."""
    return membership_map(TYPE_PROGRAMME_REGION, doc=doc)


def income_group_map(doc: Optional[Dict[str, Any]] = None) -> Dict[str, str]:
    """World Bank income level (current classification in the ETL)."""
    return membership_map(TYPE_WB_INCOME, doc=doc)


def wb_region_map(doc: Optional[Dict[str, Any]] = None) -> Dict[str, str]:
    """World Bank region."""
    return membership_map(TYPE_WB_REGION, doc=doc)


def who_region_map(doc: Optional[Dict[str, Any]] = None) -> Dict[str, str]:
    """WHO region."""
    return membership_map(TYPE_WHO_REGION, doc=doc)


# Code companions: the same single-valued maps, with the aggregate code as
# value (what ``aggregate_members()`` takes and the warehouse uses as REF_AREA).

def reporting_region_code_map(doc: Optional[Dict[str, Any]] = None) -> Dict[str, str]:
    """UNICEF reporting region code (UNICEF_EAP, ..., UNICEF_SSA)."""
    return membership_map(TYPE_REPORTING_REGION, value="code", doc=doc)


def programme_region_code_map(doc: Optional[Dict[str, Any]] = None) -> Dict[str, str]:
    """UNICEF programme region code (UNICEF_EAPRO, ..., UNICEF_WCARO)."""
    return membership_map(TYPE_PROGRAMME_REGION, value="code", doc=doc)


def income_group_code_map(doc: Optional[Dict[str, Any]] = None) -> Dict[str, str]:
    """World Bank income level code (WB_HI, WB_UMI, WB_LMI, WB_LI)."""
    return membership_map(TYPE_WB_INCOME, value="code", doc=doc)


def wb_region_code_map(doc: Optional[Dict[str, Any]] = None) -> Dict[str, str]:
    """World Bank region code."""
    return membership_map(TYPE_WB_REGION, value="code", doc=doc)


def who_region_code_map(doc: Optional[Dict[str, Any]] = None) -> Dict[str, str]:
    """WHO region code (WHO_AFRO, ...)."""
    return membership_map(TYPE_WHO_REGION, value="code", doc=doc)


def continent_map(doc: Optional[Dict[str, Any]] = None) -> Dict[str, str]:
    """Legacy six-continent labels recomposed from UNSD M49 regions."""
    d = _safe_doc(doc)
    if d is None:
        return {}
    out: Dict[str, str] = {}
    # Order matters only for ties, and the M49 sets are disjoint.
    for code, label in _CONTINENT_TOP.items():
        a = d["aggregates"].get(code)
        for iso3 in _split(a.get("members")) if a else []:
            out.setdefault(iso3, label)
    for code in sorted(_CONTINENT_NORTH_AMERICA):
        a = d["aggregates"].get(code)
        for iso3 in _split(a.get("members")) if a else []:
            out.setdefault(iso3, "North America")
    for code in sorted(_CONTINENT_SOUTH_AMERICA):
        a = d["aggregates"].get(code)
        for iso3 in _split(a.get("members")) if a else []:
            out.setdefault(iso3, "South America")
    return out


def _flag_map(type_name_contains: str, doc: Optional[Dict[str, Any]]) -> Dict[str, bool]:
    members = membership_map(TYPE_UNSD, top_level_only=False,
                             type_name_contains=type_name_contains, doc=doc)
    return {iso3: True for iso3 in members}


def sids_map(doc: Optional[Dict[str, Any]] = None) -> Dict[str, bool]:
    """Small Island Developing States flag (UNSD list)."""
    return _flag_map("Small Island", doc)


def ldc_map(doc: Optional[Dict[str, Any]] = None) -> Dict[str, bool]:
    """Least Developed Countries flag (UNSD list)."""
    return _flag_map("Least Developed", doc)


def lldc_map(doc: Optional[Dict[str, Any]] = None) -> Dict[str, bool]:
    """Land Locked Developing Countries flag (UNSD list)."""
    return _flag_map("Land Locked", doc)


#: ``add_metadata`` keys served by this module. Each classification key
#: yields the label column and a ``<key>_code`` companion (see
#: ``ENRICHMENT_COLUMNS`` for the output column order).
ENRICHMENT_KEYS = (
    "region", "reporting_region", "programme_region", "income_group", "continent",
    "wb_region", "who_region", "sids", "ldc", "lldc",
)

#: Keys that carry a ``_code`` companion column.
CODED_KEYS = ("region", "reporting_region", "programme_region", "income_group",
              "wb_region", "who_region")

#: Output column order for the country-level enrichment.
ENRICHMENT_COLUMNS = (
    "region", "region_code",
    "reporting_region", "reporting_region_code",
    "programme_region", "programme_region_code",
    "income_group", "income_group_code",
    "continent",
    "wb_region", "wb_region_code",
    "who_region", "who_region_code",
    "sids", "ldc", "lldc",
)

__all__ = [
    "FILE_COUNTRY_AGGREGATES", "ENV_OVERRIDE", "ENRICHMENT_KEYS", "CODED_KEYS",
    "ENRICHMENT_COLUMNS",
    "load_country_aggregates", "find_country_aggregates_path",
    "clear_country_aggregates_cache",
    "aggregate_codes", "list_aggregates", "aggregate_members", "country_aggregates",
    "membership_map", "reporting_region_map", "programme_region_map",
    "income_group_map", "wb_region_map", "who_region_map", "continent_map",
    "reporting_region_code_map", "programme_region_code_map", "income_group_code_map",
    "wb_region_code_map", "who_region_code_map",
    "sids_map", "ldc_map", "lldc_map",
]
