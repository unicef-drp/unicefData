"""Country & Region Metadata (CRM) sync client.

Pulls country-to-aggregate memberships from UNICEF DAPM's
Country-and-Region-Metadata ETL and writes the shipped store
``_unicefdata_country_aggregates.yaml`` - the data-driven source behind
``add_metadata`` / ``addmeta`` (``region``, ``income_group``, ``continent``,
``reporting_region``, ``programme_region``), the ``geo_type`` tagging of
aggregate rows, and the ``country_aggregates()`` / ``aggregate_members()``
query surface in all three languages.

Same pattern as ``rdm_client``: sync-time pull, offline-first consumption.
Credentials live here only; nothing at runtime needs them.

Sources (``source=``)
---------------------
``db``    The weekly artifact committed by the ETL to the private
          ``unicef-drp/Country-and-Region-Metadata-API-DB`` repository
          (branch ``staging``): ``country_region.csv`` plus its
          ``country_region.provenance.json``. Needs a GitHub token
          (``GH_TOKEN`` / ``GITHUB_TOKEN``, or a logged-in ``gh`` CLI).
``solr``  The Solr index the ETL publishes to. Needs the read-only HTTP
          Basic credentials, which are never stored in this package: set
          ``CRM_SOLR_USER`` / ``CRM_SOLR_PASSWORD`` (or crmeta's
          ``SOLR_READ_USER`` / ``SOLR_READ_PASSWORD``), or put the latter
          in the user-level ``~/.crmeta.env`` that crmeta also reads.
          Note: the upstream Solr refresh is currently gated off, so the
          index can lag the DB artifact.
``auto``  ``db`` when a token is available, else ``solr`` (default).
``csv``   An already-downloaded CSV (``from_csv=``) - offline rebuilds and
          tests.

Output schema (one line per key/value, Stata-parseable)
--------------------------------------------------------
::

    _metadata:            watermark (platform, version, synced_at, source,
                          source_kind, upstream_*, counts, roots_dropped)
    aggregates:
      UNICEF_LAC:
        agency: UNICEF
        type: UNICEF_REP_REG_GLOBAL          # aggregate_type_id
        type_name: Reporting Region          # aggregate_type (';'-joined if several)
        name: Latin America and the Caribbean (UNICEF Rep.Regions)
        label: Latin America and Caribbean   # display label (CL_WORLD_REGIONS name when known)
        parent: ''                           # inferred strict superset within the same type
        n_members: 37
        members: AIA ARG ATG ...             # space-separated ISO3, sorted
    countries:
      BRA:
        name: Brazil
        memberships: SDGRC_ECLAC_ALL ... WB_UMI   # space-separated codes, sorted

Rows are kept only when ``is_latest`` is true and both ``country_iso3`` and
``unicef_aggregate_code`` are non-blank. Hierarchy root nodes (an aggregate
whose members cover every other aggregate of its type, e.g.
``UNICEF_REPORTING_REGIONS``) are dropped and recorded in
``_metadata.roots_dropped``; they carry no information a consumer wants to
join on.

Usage::

    python -m unicefdata.crm_client                 # auto source, mirror to all trees
    python -m unicefdata.crm_client --source solr
    python -m unicefdata.crm_client --from-csv country_region.csv --no-mirror
"""

from __future__ import annotations

import argparse
import csv
import io
import json
import logging
import os
import re
import subprocess
import sys
from datetime import datetime, timezone
from pathlib import Path
from typing import Any, Dict, Iterable, List, Optional, Tuple

import yaml

logger = logging.getLogger(__name__)

FILE_COUNTRY_AGGREGATES = "_unicefdata_country_aggregates.yaml"
FILE_REGIONS = "_unicefdata_regions.yaml"

CRM_SOLR_SELECT = (
    "https://ss529626-pa5e13zk-westeurope-azure.searchstax.com/solr/"
    "country_regions_metadata/select"
)
# Solr read credentials are never stored in source. They resolve, in order,
# from the arguments, CRM_SOLR_USER / CRM_SOLR_PASSWORD, SOLR_READ_USER /
# SOLR_READ_PASSWORD (the names the crmeta clients use) and the user-level
# settings file ~/.crmeta.env that crmeta also reads.
CRM_USER_ENV_FILE = ".crmeta.env"

CRM_DB_REPO = "unicef-drp/Country-and-Region-Metadata-API-DB"
CRM_DB_BRANCH = "staging"
CRM_DB_CSV = "country_region.csv"
CRM_DB_PROVENANCE = "country_region.provenance.json"

CRM_UPSTREAM_REPO = "https://github.com/unicef-drp/Country-and-Region-Metadata-API"

METADATA_VERSION = "2.0.0"
DUMP_WIDTH = 1_000_000  # one key/value per line: Stata reads the store line by line

_TRUE = {"true", "1", "yes", "t"}
_PAREN_SUFFIX = re.compile(r"\s*\([^()]*\)\s*$")


# ---------------------------------------------------------------------------
# Paths
# ---------------------------------------------------------------------------

def _repo_root() -> Optional[Path]:
    """Repository root when running from a checkout (python/unicefdata/..)."""
    here = Path(__file__).resolve()
    candidate = here.parents[2]
    if (candidate / "python").is_dir() and (candidate / "stata").is_dir():
        return candidate
    return None


def _default_output_dir() -> Path:
    """Root metadata/current in a repository checkout, else the per-user
    cache: never the package's own tree, which is frozen at its release
    (D7, #234)."""
    root = _repo_root()
    if root is not None and (root / "metadata" / "current").is_dir():
        return root / "metadata" / "current"
    from unicefdata.metadata import default_cache_dir
    return default_cache_dir() / "current"


def _regions_yaml_candidates(output_dir: Path) -> List[Path]:
    cands = [output_dir / FILE_REGIONS,
             Path(__file__).resolve().parent / "metadata" / "current" / FILE_REGIONS]
    root = _repo_root()
    if root is not None:
        cands.append(root / "stata" / "src" / "_" / FILE_REGIONS)
    return cands


# ---------------------------------------------------------------------------
# Fetch
# ---------------------------------------------------------------------------

def _github_token() -> Optional[str]:
    for var in ("GH_TOKEN", "GITHUB_TOKEN"):
        tok = os.environ.get(var, "").strip()
        if tok:
            return tok
    try:
        out = subprocess.run(["gh", "auth", "token"], capture_output=True,
                             text=True, timeout=15)
        if out.returncode == 0 and out.stdout.strip():
            return out.stdout.strip()
    except (OSError, subprocess.SubprocessError):
        pass
    return None


def _requests():
    try:
        import requests  # noqa: WPS433 (lazy: only the sync path needs it)
    except ImportError as exc:  # pragma: no cover - environment dependent
        raise ImportError(
            "[unicefdata.crm_client] requires the 'requests' package.\n"
            "  Fix: pip install requests"
        ) from exc
    return requests


def fetch_db_artifact(token: Optional[str] = None, timeout: int = 120
                      ) -> Tuple[List[Dict[str, str]], Dict[str, Any]]:
    """Download the weekly CSV + provenance from the private DB repository."""
    requests = _requests()
    token = token or _github_token()
    if not token:
        raise PermissionError(
            "[unicefdata.crm_client] source='db' needs a GitHub token with read "
            f"access to {CRM_DB_REPO}.\n"
            "  Fix: set GH_TOKEN (or log in with `gh auth login`), or use "
            "source='solr'."
        )
    headers = {"Authorization": f"token {token}",
               "Accept": "application/vnd.github.raw",
               "User-Agent": "unicefData-crm-client"}
    base = f"https://api.github.com/repos/{CRM_DB_REPO}/contents"
    csv_url = f"{base}/{CRM_DB_CSV}?ref={CRM_DB_BRANCH}"
    prov_url = f"{base}/{CRM_DB_PROVENANCE}?ref={CRM_DB_BRANCH}"

    resp = requests.get(csv_url, headers=headers, timeout=timeout)
    resp.raise_for_status()
    rows = list(csv.DictReader(io.StringIO(resp.content.decode("utf-8"))))

    provenance: Dict[str, Any] = {}
    try:
        p = requests.get(prov_url, headers=headers, timeout=timeout)
        if p.ok:
            provenance = json.loads(p.content.decode("utf-8"))
    except (ValueError, OSError) as exc:  # provenance is nice-to-have
        logger.warning("CRM: provenance file unavailable (%s)", exc)

    source = (f"https://github.com/{CRM_DB_REPO}/blob/{CRM_DB_BRANCH}/{CRM_DB_CSV}")
    provenance["_source_url"] = source
    provenance["_source_kind"] = "db_repo"
    return rows, provenance


def _user_env_path() -> Path:
    """The user-level settings file shared with crmeta (may not exist)."""
    return Path.home() / CRM_USER_ENV_FILE


def _parse_env_file(path: Path) -> Dict[str, str]:
    """KEY=VALUE lines from one file; comments, blanks and the rest ignored."""
    out: Dict[str, str] = {}
    try:
        text = path.read_text(encoding="utf-8")
    except OSError:
        return out
    for line in text.splitlines():
        line = line.strip()
        if not line or line.startswith("#") or "=" not in line:
            continue
        key, _, value = line.partition("=")
        out[key.strip()] = value.strip().strip('"').strip("'")
    return out


def solr_credentials(user: Optional[str] = None, password: Optional[str] = None
                     ) -> Tuple[str, str]:
    """Resolve the Solr read credentials; raise a clear error when absent.

    Order: arguments, ``CRM_SOLR_USER`` / ``CRM_SOLR_PASSWORD``,
    ``SOLR_READ_USER`` / ``SOLR_READ_PASSWORD``, then ``~/.crmeta.env``.
    Never stored in source: the upstream API repository is private.
    """
    env = os.environ
    user = user or env.get("CRM_SOLR_USER") or env.get("SOLR_READ_USER") or ""
    password = (password or env.get("CRM_SOLR_PASSWORD")
                or env.get("SOLR_READ_PASSWORD") or "")
    if not user or not password:
        dot = _parse_env_file(_user_env_path())
        user = user or dot.get("SOLR_READ_USER", "")
        password = password or dot.get("SOLR_READ_PASSWORD", "")
    if not user or not password:
        raise PermissionError(
            "[unicefdata.crm_client] source='solr' needs the Solr read "
            "credentials, which this package does not store.\n"
            "  Fix: set CRM_SOLR_USER and CRM_SOLR_PASSWORD (or SOLR_READ_USER "
            "and SOLR_READ_PASSWORD),\n"
            f"  or put SOLR_READ_USER= / SOLR_READ_PASSWORD= in {_user_env_path()},\n"
            "  or use source='db' with a GitHub token that can read "
            f"{CRM_DB_REPO}."
        )
    return user, password


def fetch_solr(user: Optional[str] = None, password: Optional[str] = None,
               timeout: int = 120, rows_cap: int = 50000
               ) -> Tuple[List[Dict[str, str]], Dict[str, Any]]:
    """Download the ``is_latest:true`` memberships from the Solr index."""
    user, password = solr_credentials(user, password)
    requests = _requests()
    params = {"q": "*:*", "fq": "is_latest:true", "rows": str(rows_cap), "wt": "csv"}
    resp = requests.get(CRM_SOLR_SELECT, params=params, auth=(user, password),
                        timeout=timeout, headers={"User-Agent": "unicefData-crm-client"})
    resp.raise_for_status()
    rows = list(csv.DictReader(io.StringIO(resp.text)))
    if len(rows) >= rows_cap:
        raise RuntimeError(
            f"[unicefdata.crm_client] Solr returned {len(rows)} rows, hitting the "
            f"rows cap ({rows_cap}); raise rows_cap - the store would be truncated."
        )
    # Solr carries no provenance document; the newest valid_from is the best
    # available stamp of the index load.
    stamps = sorted({r.get("valid_from", "") for r in rows if r.get("valid_from")})
    provenance = {"_source_url": CRM_SOLR_SELECT + "?q=*:*&fq=is_latest:true&wt=csv",
                  "_source_kind": "solr",
                  "generated_at": stamps[-1] if stamps else ""}
    return rows, provenance


def read_csv_rows(path: str | Path) -> Tuple[List[Dict[str, str]], Dict[str, Any]]:
    """Rows from a saved CSV export (DB artifact or Solr ``wt=csv`` download)."""
    path = Path(path)
    with open(path, encoding="utf-8", newline="") as fh:
        rows = list(csv.DictReader(fh))
    provenance: Dict[str, Any] = {"_source_url": str(path), "_source_kind": "csv"}
    sidecar = path.with_name(CRM_DB_PROVENANCE)
    if sidecar.exists():
        try:
            provenance.update(json.loads(sidecar.read_text(encoding="utf-8")))
        except ValueError:
            pass
    return rows, provenance


def fetch_crm_rows(source: str = "auto", *, from_csv: Optional[str | Path] = None,
                   token: Optional[str] = None
                   ) -> Tuple[List[Dict[str, str]], Dict[str, Any]]:
    """Dispatch on ``source``; see the module docstring."""
    source = (source or "auto").lower()
    if from_csv is not None or source == "csv":
        if from_csv is None:
            raise ValueError("[unicefdata.crm_client] source='csv' needs from_csv=<path>")
        return read_csv_rows(from_csv)
    if source == "auto":
        source = "db" if (token or _github_token()) else "solr"
    if source == "db":
        return fetch_db_artifact(token=token)
    if source == "solr":
        return fetch_solr()
    raise ValueError(f"[unicefdata.crm_client] unknown source {source!r}; "
                     "use 'auto', 'db', 'solr' or 'csv'")


# ---------------------------------------------------------------------------
# Build
# ---------------------------------------------------------------------------

def _is_true(value: Any) -> bool:
    return str(value).strip().lower() in _TRUE


def _load_region_labels(candidates: Iterable[Path]) -> Dict[str, str]:
    """``CL_WORLD_REGIONS`` code -> name, from the shipped regions store."""
    for cand in candidates:
        if cand.exists():
            try:
                with open(cand, encoding="utf-8") as fh:
                    data = yaml.safe_load(fh) or {}
                regions = data.get("regions") or {}
                if isinstance(regions, dict):
                    return {str(k): str(v) for k, v in regions.items()}
            except (OSError, yaml.YAMLError) as exc:
                logger.warning("CRM: could not read %s (%s)", cand, exc)
    return {}


def _display_label(code: str, name: str, agency: str,
                   region_labels: Dict[str, str]) -> str:
    """Display label for an aggregate.

    UNICEF's own codes take the ``CL_WORLD_REGIONS`` name (the spelling the
    embedded tables and the SDMX warehouse already use, e.g. "Latin America
    and Caribbean"); every other agency keeps its native name minus a
    trailing parenthetical, so e.g. World Bank income levels stay "Upper
    middle income" rather than the codelist's hyphenated variant.
    """
    if agency.upper() == "UNICEF" and region_labels.get(code):
        return region_labels[code]
    return _PAREN_SUFFIX.sub("", name).strip() or name


def _infer_parents(groups: Dict[str, Dict[str, set]]) -> Dict[str, str]:
    """Within each (agency, type) group: parent = smallest strict superset."""
    parents: Dict[str, str] = {}
    for _key, members_by_code in groups.items():
        for code, members in members_by_code.items():
            best = ""
            best_n = None
            for other, other_members in members_by_code.items():
                if other == code or not (members < other_members):
                    continue
                if best_n is None or len(other_members) < best_n:
                    best, best_n = other, len(other_members)
            parents[code] = best
    return parents


def _detect_roots(groups: Dict[str, Dict[str, set]]) -> List[str]:
    """Aggregates that cover every sibling of their type are hierarchy roots."""
    roots: List[str] = []
    for _key, members_by_code in groups.items():
        if len(members_by_code) < 2:
            continue
        for code, members in members_by_code.items():
            others = set().union(*(m for c, m in members_by_code.items() if c != code))
            if others and others <= members:
                roots.append(code)
    return sorted(set(roots))


def build_country_aggregates(rows: List[Dict[str, str]],
                             provenance: Optional[Dict[str, Any]] = None,
                             region_labels: Optional[Dict[str, str]] = None,
                             synced_at: Optional[str] = None) -> Dict[str, Any]:
    """Turn CRM long-format rows into the shipped store (a plain dict)."""
    provenance = provenance or {}
    region_labels = region_labels or {}

    kept: List[Dict[str, str]] = []
    skipped_not_latest = skipped_blank_iso3 = skipped_blank_code = 0
    for r in rows:
        if "is_latest" in r and not _is_true(r.get("is_latest")):
            skipped_not_latest += 1
            continue
        iso3 = (r.get("country_iso3") or "").strip().upper()
        code = (r.get("unicef_aggregate_code") or "").strip()
        if not iso3:
            skipped_blank_iso3 += 1
            continue
        if not code:
            skipped_blank_code += 1
            continue
        kept.append({**r, "country_iso3": iso3, "unicef_aggregate_code": code})

    if not kept:
        raise RuntimeError("[unicefdata.crm_client] no usable membership rows "
                           "(all filtered out) - refusing to write an empty store")

    # Per aggregate code
    agg_rows: Dict[str, Dict[str, Any]] = {}
    groups: Dict[str, Dict[str, set]] = {}
    for r in kept:
        code = r["unicef_aggregate_code"]
        agency = (r.get("source_agency") or "").strip()
        type_id = (r.get("aggregate_type_id") or "").strip()
        type_name = (r.get("aggregate_type") or "").strip()
        entry = agg_rows.setdefault(code, {
            "agency": agency, "type": type_id, "type_names": [],
            "name": (r.get("native_aggregate_name") or "").strip(),
            "native_code": (r.get("native_aggregate_code") or "").strip(),
            "members": set(),
        })
        if type_name and type_name not in entry["type_names"]:
            entry["type_names"].append(type_name)
        if not entry["name"]:
            entry["name"] = (r.get("native_aggregate_name") or "").strip()
        entry["members"].add(r["country_iso3"])
        groups.setdefault((agency, type_id), {})
        groups[(agency, type_id)].setdefault(code, set()).add(r["country_iso3"])

    roots = _detect_roots(groups)
    for code in roots:
        agg_rows.pop(code, None)
        for g in groups.values():
            g.pop(code, None)
    parents = _infer_parents(groups)

    aggregates: Dict[str, Dict[str, Any]] = {}
    for code in sorted(agg_rows):
        e = agg_rows[code]
        members = sorted(e["members"])
        aggregates[code] = {
            "agency": e["agency"],
            "type": e["type"],
            "type_name": "; ".join(e["type_names"]),
            "name": e["name"],
            "label": _display_label(code, e["name"], e["agency"], region_labels),
            "native_code": e["native_code"],
            "parent": parents.get(code, ""),
            "n_members": len(members),
            "members": " ".join(members),
        }

    # Per country
    names: Dict[str, str] = {}
    memberships: Dict[str, set] = {}
    for r in kept:
        code = r["unicef_aggregate_code"]
        if code not in aggregates:
            continue
        iso3 = r["country_iso3"]
        memberships.setdefault(iso3, set()).add(code)
        if not names.get(iso3):
            names[iso3] = ((r.get("unicef_country_name") or "").strip()
                           or (r.get("native_country_name") or "").strip())
    countries = {
        iso3: {"name": names.get(iso3, ""),
               "memberships": " ".join(sorted(memberships[iso3]))}
        for iso3 in sorted(memberships)
    }

    agencies = sorted({a["agency"] for a in aggregates.values() if a["agency"]})
    types = sorted({a["type"] for a in aggregates.values() if a["type"]})
    n_memberships = sum(a["n_members"] for a in aggregates.values())

    meta: Dict[str, Any] = {
        "platform": "python",
        "version": METADATA_VERSION,
        "synced_at": synced_at or datetime.now(timezone.utc).isoformat(),
        "source": provenance.get("_source_url", ""),
        "source_kind": provenance.get("_source_kind", ""),
        "upstream": CRM_UPSTREAM_REPO,
        "upstream_generated_at": str(provenance.get("generated_at", "") or ""),
        "upstream_commit": str(provenance.get("source_commit", "") or ""),
        "upstream_rows": provenance.get("rows", len(rows)),
        "agency": "UNICEF",
        "content_type": "country_aggregates",
        "total_aggregates": len(aggregates),
        "total_countries": len(countries),
        "total_memberships": n_memberships,
        "agencies": " ".join(agencies),
        "aggregate_types": " ".join(types),
        "roots_dropped": " ".join(roots),
        "rows_skipped_not_latest": skipped_not_latest,
        "rows_skipped_blank_iso3": skipped_blank_iso3,
        "rows_skipped_blank_code": skipped_blank_code,
        "note": ("members/memberships are space-separated and sorted; label is the "
                 "CL_WORLD_REGIONS name for UNICEF codes, else the native name "
                 "without its trailing parenthetical; parent is inferred as the "
                 "smallest strict superset within the same agency and type"),
    }
    return {"_metadata": meta, "aggregates": aggregates, "countries": countries}


# ---------------------------------------------------------------------------
# Write / mirror
# ---------------------------------------------------------------------------

class _OneLineDumper(yaml.SafeDumper):
    """Never emit anchors; keep every scalar on its own single line."""

    def ignore_aliases(self, data):  # noqa: D401 - PyYAML hook
        return True


def write_country_aggregates(doc: Dict[str, Any], path: str | Path) -> Path:
    path = Path(path)
    path.parent.mkdir(parents=True, exist_ok=True)
    with open(path, "w", encoding="utf-8", newline="\n") as fh:
        yaml.dump(doc, fh, Dumper=_OneLineDumper, default_flow_style=False,
                  allow_unicode=True, sort_keys=False, width=DUMP_WIDTH)
    return path


def mirror_country_aggregates(source: Path) -> List[Path]:
    """Copy the store into root metadata/current, if it was written elsewhere.

    Only root: the packages' trees (Python, R, Stata) are frozen from a vintage
    of root at their release and never written between releases (D7, #234).
    Until then this copied the store into all four trees.
    """
    import shutil
    targets = []
    root = _repo_root()
    if root is not None:
        targets.append(root / "metadata" / "current")
    mirrored: List[Path] = []
    for target_dir in targets:
        if not target_dir.is_dir():
            continue
        target = target_dir / source.name
        if target.resolve() == source.resolve():
            continue
        shutil.copyfile(source, target)
        mirrored.append(target)
    return mirrored


# ---------------------------------------------------------------------------
# Diagnostics
# ---------------------------------------------------------------------------

def compare_with_embedded(doc: Dict[str, Any]) -> Dict[str, Any]:
    """How the data-driven store differs from the embedded fallback tables.

    Returns counts only (no network, no side effects); used by the CLI report
    and by the tests as a sanity floor.
    """
    try:
        from unicefdata.aggregates import (  # noqa: WPS433
            reporting_region_map, income_group_map, continent_map,
        )
        from unicefdata.utils import (  # noqa: WPS433
            get_country_regions, get_income_groups, get_continents,
        )
    except ImportError:  # pragma: no cover
        return {}

    out: Dict[str, Any] = {}
    pairs = [
        ("region", reporting_region_map(doc), get_country_regions()),
        ("income_group", income_group_map(doc), get_income_groups()),
        ("continent", continent_map(doc), get_continents()),
    ]
    for label, data_driven, embedded in pairs:
        common = set(data_driven) & set(embedded)
        disagree = sorted(c for c in common if data_driven[c] != embedded[c])
        out[label] = {
            "data_driven": len(data_driven),
            "embedded": len(embedded),
            "added": len(set(data_driven) - set(embedded)),
            "lost": sorted(set(embedded) - set(data_driven)),
            "disagree": {c: (embedded[c], data_driven[c]) for c in disagree},
        }
    return out


# ---------------------------------------------------------------------------
# Entry point
# ---------------------------------------------------------------------------

def sync_country_aggregates(source: str = "auto", *,
                            from_csv: Optional[str | Path] = None,
                            output_dir: Optional[str | Path] = None,
                            mirror: bool = True,
                            verbose: bool = True,
                            fail_soft: bool = False) -> Optional[Dict[str, Any]]:
    """Fetch, build, write and mirror ``_unicefdata_country_aggregates.yaml``.

    Returns a summary dict (``path``, ``mirrored``, ``metadata``) or ``None``
    when ``fail_soft`` swallowed an error.
    """
    out_dir = Path(output_dir) if output_dir else _default_output_dir()
    try:
        rows, provenance = fetch_crm_rows(source, from_csv=from_csv)
        labels = _load_region_labels(_regions_yaml_candidates(out_dir))
        doc = build_country_aggregates(rows, provenance, labels)
        path = write_country_aggregates(doc, out_dir / FILE_COUNTRY_AGGREGATES)
        mirrored = mirror_country_aggregates(path) if mirror else []
    except Exception as exc:  # noqa: BLE001 - reported, then re-raised unless soft
        if fail_soft:
            logger.error("CRM sync failed: %s", exc)
            if verbose:
                print(f"  X country aggregates: {exc}")
            return None
        raise

    meta = doc["_metadata"]
    if verbose:
        print(f"  OK {FILE_COUNTRY_AGGREGATES} - {meta['total_aggregates']} aggregates, "
              f"{meta['total_countries']} countries, {meta['total_memberships']} "
              f"memberships ({meta['source_kind']})")
        if meta["roots_dropped"]:
            print(f"     roots dropped: {meta['roots_dropped']}")
        for m in mirrored:
            print(f"     mirrored -> {m}")
    return {"path": path, "mirrored": mirrored, "metadata": meta, "doc": doc}


def main(argv: Optional[List[str]] = None) -> int:
    parser = argparse.ArgumentParser(
        prog="python -m unicefdata.crm_client",
        description="Sync _unicefdata_country_aggregates.yaml from the "
                    "Country-and-Region-Metadata ETL.")
    parser.add_argument("--source", default="auto", choices=["auto", "db", "solr", "csv"])
    parser.add_argument("--from-csv", default=None, help="build from a saved CSV export")
    parser.add_argument("--output-dir", default=None)
    parser.add_argument("--no-mirror", action="store_true")
    parser.add_argument("--report", action="store_true",
                        help="print how the store differs from the embedded tables")
    parser.add_argument("--quiet", action="store_true")
    args = parser.parse_args(argv)

    logging.basicConfig(level=logging.WARNING, format="%(levelname)s %(message)s")
    result = sync_country_aggregates(args.source, from_csv=args.from_csv,
                                     output_dir=args.output_dir,
                                     mirror=not args.no_mirror,
                                     verbose=not args.quiet)
    if result is None:
        return 1
    if args.report:
        rep = compare_with_embedded(result["doc"])
        for label, r in rep.items():
            print(f"  {label}: data-driven={r['data_driven']} embedded={r['embedded']} "
                  f"added={r['added']} lost={len(r['lost'])} disagree={len(r['disagree'])}")
            for iso3, (old, new) in list(r["disagree"].items())[:40]:
                print(f"      {iso3}: {old} -> {new}")
            if r["lost"]:
                print(f"      lost: {' '.join(r['lost'])}")
    return 0


if __name__ == "__main__":  # pragma: no cover
    sys.exit(main())
