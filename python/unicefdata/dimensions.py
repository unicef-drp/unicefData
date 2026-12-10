"""#B1 (issue #96) — indicator → available disaggregation dimensions.

``dimensions_for(code)`` answers "what dims does indicator X support, and what
codelist values can each take?" in a single call, so wrappers no longer have to
open a per-dataflow YAML, intersect with the indicator's disaggregations, and
drop routing dims by hand.

Design notes:
- Resolves the indicator's primary dataflow via
  :func:`unicefdata.indicator_registry.primary_dataflow` (canonical metadata).
- Reads the codelist values from the **cross-language dimension store**
  ``_unicefdata_dataflow_metadata.yaml`` — the one file Python, R and Stata all
  ship, so ``dims[]`` on the indicator card is byte-identical in the three
  languages (roadmap pass ③b, "dims parity"). It is the exhaustive
  series-key inventory of every dataflow (``dataflows: <DF>: dimensions:
  <DIM>: values: [...]``). Falls back to the *raw* per-dataflow YAML
  (``dataflows/<DF>.yaml``) when that store is not present — an older install
  or a partial metadata tree. The public :func:`unicefdata.flows.dataflow_schema`
  is unusable for either path because it flattens dimensions to ID strings and
  discards ``values``.
- Resolves both files from the SAME candidate roots as the indicator metadata
  (package-bundled, then the dev ``r/inst`` tree, then ``stata``), NOT via
  ``flows._find_metadata_dir`` — in the dev tree the latter finds
  ``python/metadata/current`` whose dataflow YAMLs carry dimension IDs but
  empty value lists, while ``r/inst`` carries the populated values.
- Dimensions come back **sorted by id**, so the order is deterministic and
  identical in all three languages regardless of how a store happens to be
  written.
- Returns ``{}`` (never raises) for tier-2 indicators and when the dataflow
  schema is unavailable — the structured "no dimension metadata" signal.
"""

from functools import lru_cache
from pathlib import Path
from typing import Dict, List, Optional
import os

import yaml

# Dimensions that route the query rather than disaggregate the measure.
_ROUTING_DIMS = frozenset({"REF_AREA", "INDICATOR", "TIME_PERIOD"})


def _candidate_metadata_dirs() -> List[Path]:
    """Candidate ``metadata/current`` directories, richest-in-dev first.

    Mirrors ``unicefdata._load_indicators_metadata``'s resolution so dimension
    values and codelist labels come from the same vintage as the indicator
    metadata. In the dev tree the bundled python copy is sparse/empty, so the
    ``r/inst`` copy is the working source.
    """
    here = Path(__file__).resolve().parent          # python/unicefdata/
    repo_root = here.parent.parent                  # repo root
    dirs: List[Path] = []

    # 0. Environment override. The codebase uses two Python-specific names
    #    (UNICEF_DATA_HOME_PY in indicator_registry, UNICEF_DATA_HOME_PYTHON in
    #    flows._find_metadata_dir) plus the unified UNICEF_DATA_HOME — honour all
    #    three so a user setting any of them isn't silently dropped (Copilot #105).
    env_home = (
        os.environ.get("UNICEF_DATA_HOME_PY")
        or os.environ.get("UNICEF_DATA_HOME_PYTHON")
        or os.environ.get("UNICEF_DATA_HOME")
    )
    if env_home:
        dirs.append(Path(env_home) / "metadata" / "current")

    # 1. Package-bundled metadata (installed package)
    dirs.append(here / "metadata" / "current")
    # 2. Dev repo: r/inst (canonical, value-populated)
    dirs.append(repo_root / "r" / "inst" / "metadata" / "current")
    # 3. Dev repo: stata
    dirs.append(repo_root / "stata" / "metadata" / "current")
    return dirs


def _candidate_dataflow_dirs() -> List[Path]:
    """Candidate ``dataflows/`` directories, richest-in-dev first."""
    return [d / "dataflows" for d in _candidate_metadata_dirs()]


#: The cross-language dimension store — the same file the Stata card reads.
DIMENSION_STORE_FILENAME = "_unicefdata_dataflow_metadata.yaml"


@lru_cache(maxsize=1)
def _load_dimension_store() -> dict:
    """``{DATAFLOW: {dimension: [values]}}`` from the shared dimension store.

    The store (``_unicefdata_dataflow_metadata.yaml``) is the single source the
    card's ``dims[]`` uses in all three languages. Returns ``{}`` when no
    candidate root ships it, which sends :func:`dimensions_for` to the
    per-dataflow fallback.
    """
    for d in _candidate_metadata_dirs():
        path = d / DIMENSION_STORE_FILENAME
        if not path.exists():
            continue
        try:
            with open(path, "r", encoding="utf-8") as f:
                doc = yaml.safe_load(f) or {}
        except Exception:
            continue
        flows = doc.get("dataflows") or {}
        if not isinstance(flows, dict) or not flows:
            continue
        out: Dict[str, Dict[str, List[str]]] = {}
        for flow_id, spec in flows.items():
            if not isinstance(spec, dict):
                continue
            dims = spec.get("dimensions") or {}
            if not isinstance(dims, dict):
                continue
            out[str(flow_id).upper()] = {
                str(dim): [v for v in (info.get("values") or []) if isinstance(v, str)]
                for dim, info in dims.items()
                if isinstance(info, dict)
            }
        if out:
            return out
    return {}


def _load_dataflow_yaml(dataflow_id: str) -> dict:
    """Load the raw ``dataflows/<DF>.yaml`` dict, or ``{}`` if unavailable."""
    fname = f"{dataflow_id.upper()}.yaml"
    for d in _candidate_dataflow_dirs():
        path = d / fname
        if path.exists():
            try:
                with open(path, "r", encoding="utf-8") as f:
                    return yaml.safe_load(f) or {}
            except Exception:
                # A corrupt/partial copy in one root shouldn't mask a valid copy
                # in a later candidate — keep looking (Copilot #105).
                continue
    return {}


def _indicator_disaggregations(indicator_code: str) -> List[str]:
    """The dims an indicator actually carries, per its metadata (may be empty)."""
    import importlib

    mod = importlib.import_module("unicefdata.unicefdata")
    meta = getattr(mod, "INDICATORS_METADATA", {}).get(indicator_code)
    if not isinstance(meta, dict):
        return []
    disagg = meta.get("disaggregations") or []
    return [d for d in disagg if isinstance(d, str)]


def _dataflow_for_dimensions(indicator_code: str) -> Optional[str]:
    """Resolve the dataflow whose dimensions actually apply to this indicator.

    Mirrors what ``unicefData()`` queries: a ``KNOWN_CORRECT_DATAFLOWS`` override
    (when present) wins over the metadata primary, so for load-bearing overrides
    (e.g. ``ED_MAT_L1`` → ``EDUCATION_UIS_SDG``, not the primary ``EDUCATION``)
    ``dimensions_for`` reports the dataflow that is really queried rather than
    showing dimension values the caller can't actually use (Copilot #105).
    Returns ``None`` for tier-2 indicators (no override and no primary dataflow).
    """
    from unicefdata.indicator_registry import KNOWN_CORRECT_DATAFLOWS, primary_dataflow

    return KNOWN_CORRECT_DATAFLOWS.get(indicator_code) or primary_dataflow(indicator_code)


def dimensions_for(indicator_code: str, restrict_to_indicator: bool = True) -> Dict[str, List[str]]:
    """Return ``{dim_id: [codelist values]}`` for the dataflow an indicator is queried from.

    Excludes routing dimensions (``REF_AREA``, ``INDICATOR``, ``TIME_PERIOD``).
    Returns ``{}`` (never raises) for tier-2 indicators (no primary dataflow) and
    when the dataflow schema YAML is unavailable.

    Args:
        indicator_code: UNICEF indicator code (e.g. ``"CME_MRY0T4"``).
        restrict_to_indicator: When True (default) and the indicator records its
            own ``disaggregations``, drop dataflow dims not in that set — the
            dataflow may expose dims a given indicator does not actually carry.

    Returns:
        Mapping of disaggregation dimension id to its list of codelist values
        (the value list may be empty if the metadata vintage has not populated
        it), **sorted by dimension id**. ``{}`` signals "no dimension metadata
        available".

    Examples:
        >>> dimensions_for("CME_MRY0T4")          # doctest: +SKIP
        {'SEX': ['F', 'M', '_T'], 'WEALTH_QUINTILE': [...]}
        >>> dimensions_for("CME")                 # tier-2
        {}
    """
    df_id = _dataflow_for_dimensions(indicator_code)
    if not df_id:
        return {}

    # Preferred: the shared cross-language store; fallback: the per-dataflow YAML.
    raw: Dict[str, List[str]] = dict(_load_dimension_store().get(df_id.upper()) or {})
    if not raw:
        flow = _load_dataflow_yaml(df_id)
        if not flow:
            return {}
        for dim in flow.get("dimensions") or []:
            if not isinstance(dim, dict):
                continue
            dim_id = dim.get("id")
            if not isinstance(dim_id, str):
                continue
            raw[dim_id] = [v for v in (dim.get("values") or []) if isinstance(v, str)]

    indicator_dims = set(_indicator_disaggregations(indicator_code)) if restrict_to_indicator else set()

    out: Dict[str, List[str]] = {}
    for dim_id in sorted(raw):
        if dim_id in _ROUTING_DIMS:
            continue
        if indicator_dims and dim_id not in indicator_dims:
            continue
        out[dim_id] = list(raw[dim_id])
    return out


@lru_cache(maxsize=1)
def _load_codelists() -> dict:
    """Load the ``{codelist_id: {codes: {code: label}}}`` map, or ``{}``.

    Skips candidate copies whose ``codelists`` block is empty — the bundled
    python copy ships ``codelists: {}``; the populated labels live in the
    ``r/inst`` copy in the dev tree.
    """
    for d in _candidate_metadata_dirs():
        path = d / "_unicefdata_codelists.yaml"
        if not path.exists():
            continue
        try:
            with open(path, "r", encoding="utf-8") as f:
                doc = yaml.safe_load(f) or {}
        except Exception:
            continue
        codelists = doc.get("codelists") or {}
        if codelists:
            return codelists
    return {}


def codelist_value_label(dim: str, code: str, lang: str = "en") -> str:
    """Return the human-readable label for a codelist value (#D7 / issue #99).

    Resolves the dimension to its codelist by the ``CL_<DIM>`` convention
    (e.g. ``AGE`` → ``CL_AGE``), then looks up the code's label, so an MCP/wrapper
    can surface ``{code: 'Y15T19', label: '15 to 19 years old'}`` in one wave
    instead of a second round-trip.

    Returns the input ``code`` unchanged (graceful pass-through, never raises)
    when the dimension, codelist, or code is unknown — e.g. ``SEX`` has no
    codelist on the UNICEF SDMX API, so ``codelist_value_label('SEX', 'M')``
    echoes ``'M'``.

    Args:
        dim: Dimension id, e.g. ``"AGE"``, ``"WEALTH_QUINTILE"``, ``"RESIDENCE"``.
        code: The codelist value to label, e.g. ``"Y15T19"``, ``"Q1"``.
        lang: Accepted for API stability. The synced labels are English-only, so
            this argument currently has no effect.

    Examples:
        >>> codelist_value_label("WEALTH_QUINTILE", "Q1")
        'Lowest'
        >>> codelist_value_label("RESIDENCE", "U")
        'Urban area'
        >>> codelist_value_label("AGE", "NOT_A_CODE")
        'NOT_A_CODE'
    """
    codelists = _load_codelists()
    cl = codelists.get(f"CL_{dim.upper()}")
    if isinstance(cl, dict):
        codes = cl.get("codes") or {}
        label = codes.get(code)
        if isinstance(label, str) and label:
            return label
    return code
