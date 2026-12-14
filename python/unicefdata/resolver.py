"""The dataflows a data call tries for an indicator, in order (spec `resolver`).

One rule in all three languages (R: ``.resolve_dataflows`` in
``r/R/unicef_core.R``; Stata: ``_unicef_resolve_dataflows``), checked against
the same fixture, ``tests/fixtures/resolver_sequences.csv``, which
``spec/tools/make_resolver_fixture.py`` writes from the spec's own rule
(``resolve`` in ``spec/tools/compute_expectations.py``):

1. the indicator's dataflows in the shipped metadata (``dataflows``, else
   ``dataflow``), in listed order;
2. then the sequence for the code's prefix in
   ``_dataflow_fallback_sequences.yaml``, else its ``DEFAULT``. The prefix is
   the text before the first ``_``, or the whole code when it has none;
3. ``GLOBAL_DATAFLOW`` at the end when steps 1 and 2 do not list it (one the
   metadata lists keeps its place). Duplicates are dropped, the first place
   kept;
4. an explicit ``dataflow`` is tried first, ahead of all of these;
5. with ``fallback=False`` only one is tried: the explicit one, else the first.

Codes and dataflow ids are matched in upper case.
"""
from __future__ import annotations

from typing import Iterable, List, Mapping, Optional


def _as_list(value) -> List[str]:
    if value is None:
        return []
    if isinstance(value, str):
        # one string, or several separated by commas or semicolons (spec)
        return [v for v in value.replace(";", ",").split(",") if v.strip()]
    if isinstance(value, Iterable):
        return [str(v) for v in value if v is not None and str(v).strip()]
    return [str(value)]


def prefix_of(code: str) -> str:
    """The text before the first ``_``, or the whole code when it has none."""
    return str(code).split("_", 1)[0].upper()


def resolve_dataflows(
    indicator_code: str,
    dataflow: Optional[str] = None,
    fallback: bool = True,
    metadata: Optional[Mapping[str, dict]] = None,
    sequences: Optional[Mapping[str, list]] = None,
) -> List[str]:
    """The dataflows to try for ``indicator_code``, first to last.

    ``metadata`` and ``sequences`` default to the ones the package loaded
    (``INDICATORS_METADATA`` and ``FALLBACK_SEQUENCES`` in ``unicefdata.py``).
    """
    if metadata is None or sequences is None:
        import importlib
        mod = importlib.import_module("unicefdata.unicefdata")
        if metadata is None:
            metadata = getattr(mod, "INDICATORS_METADATA", {}) or {}
        if sequences is None:
            sequences = getattr(mod, "FALLBACK_SEQUENCES", {}) or {}
    code = str(indicator_code).strip().upper()

    meta = metadata.get(code)
    if meta is None and code != indicator_code:
        meta = metadata.get(indicator_code)
    tried: List[str] = []
    if isinstance(meta, dict):
        listed = meta.get("dataflows") or meta.get("dataflow")
        for d in _as_list(listed):                                   # 1. the metadata's
            d = d.strip().upper()
            if d not in tried:
                tried.append(d)
    seq = sequences.get(prefix_of(code)) or sequences.get("DEFAULT") or []
    for d in _as_list(seq):                                          # 2. the prefix's
        d = d.strip().upper()
        if d not in tried:
            tried.append(d)
    if "GLOBAL_DATAFLOW" not in tried:                               # 3. GLOBAL at the end
        tried.append("GLOBAL_DATAFLOW")
    if dataflow:                                                     # 4. explicit first
        explicit = str(dataflow).strip().upper()
        tried = [explicit] + [d for d in tried if d != explicit]
    if not fallback:                                                 # 5. one only
        tried = tried[:1]
    return tried


# Subnational dataflows (spec `resolver.subnational`): restricted by default,
# for their size. A call needs subnational=True (R: subnational = TRUE; Stata:
# subnational) to request one. Without it, a first dataflow that is
# subnational is an InvalidRequestError (with several indicators, that
# indicator is skipped with a warning), and the fallbacks leave them out.
# The patterns are Stata's (`_unicef_drop_subnat`), matched in upper case.
SUBNATIONAL_PATTERNS = ("*_SUBNAT", "*_SUB", "*_SUBNATIONAL", "*_SUBNAT_*")


def is_subnational(dataflow: Optional[str]) -> bool:
    """True when ``dataflow`` is a subnational dataflow (spec patterns)."""
    import fnmatch
    if not dataflow:
        return False
    d = str(dataflow).strip().upper()
    return any(fnmatch.fnmatchcase(d, p) for p in SUBNATIONAL_PATTERNS)


def drop_subnational(dataflows: Iterable[str]) -> "tuple[List[str], List[str]]":
    """Split ``dataflows`` into (kept, dropped): dropped are the subnational ones."""
    kept: List[str] = []
    dropped: List[str] = []
    for d in dataflows:
        (dropped if is_subnational(d) else kept).append(d)
    return kept, dropped
