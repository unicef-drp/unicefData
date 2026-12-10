"""P1 - wheel completeness gate (internal/R_PYTHON_ALIGNMENT_PLAN.md).

Asserts that the INSTALLED ``unicefdata`` package ships every metadata store
the code depends on, and that the shipped RDM registry is the enriched
vintage. This is the Python analog of the Stata ENV-03/ENV-04 + META-03
gates: wheels carry their data inside the artifact, so the failure class
lives at BUILD time - a ``[tool.setuptools.package-data]`` glob regression
ships a wheel with missing or gutted stores and, before this test, nothing
would notice (the exact analog of the 2026-09-01 Stata ``f``/``F`` manifest
incident).

Run it against the *installed* package: the CI ``wheel-gate`` job builds the
wheel, installs it into a clean environment, and runs only this file from a
neutral working directory so ``import unicefdata`` cannot resolve to the
source tree. The same assertions hold under an editable install, so the test
also runs harmlessly in the regular suite.

The registry thresholds mirror the ``registry`` type in
``stata/src/py/validate_yaml_schema.py`` (RDM header present, >=400 links,
>=50% coverage, header/body agreement with quoted-count coercion).
"""

import hashlib
from pathlib import Path

import pytest
import yaml

import unicefdata

try:  # Python 3.9+: importlib.resources.files
    from importlib.resources import files as _pkg_files

    PKG_ROOT = Path(str(_pkg_files("unicefdata")))
except Exception:  # pragma: no cover - very old interpreters only
    PKG_ROOT = Path(unicefdata.__file__).resolve().parent

CURRENT = PKG_ROOT / "metadata" / "current"

# Every YAML store the package code reads (grep-verified 2026-09-02 across
# python/unicefdata/*.py). ``_unicefdata_rdm_sync_report.yaml`` is referenced
# by the registry header but is deliberately NOT shipped (report artifact, not
# a store) - keep it out of the required set.
REQUIRED_CURRENT_STORES = [
    "_dataflow_fallback_sequences.yaml",
    "_unicefdata_codelists.yaml",
    "_unicefdata_country_aggregates.yaml",
    "_unicefdata_countries.yaml",
    "_unicefdata_dataflow_metadata.yaml",
    "_unicefdata_dataflows.yaml",
    "_unicefdata_indicator_details.yaml",
    "_unicefdata_indicators.yaml",
    "_unicefdata_indicators_metadata.yaml",
    "_unicefdata_rdm_reference_only.yaml",
    "_unicefdata_rdm_vocabulary.yaml",
    "_unicefdata_regions.yaml",
    "dataflow_index.yaml",
    "unicef_indicators_metadata.yaml",
]

MIN_DATAFLOW_SCHEMAS = 40  # 46 shipped as of vintage 2026-12-04 (UNICEF delisted the 31 CME_SUBNAT_* and COVID flows); slack for retirements
MIN_RDM_LINKS = 400        # absolute anti-empty backstop (552 as of 2026-08-19)
MIN_RDM_COVERAGE = 0.5     # ratio tracks registry growth so the floor cannot decay


def test_all_required_stores_ship():
    """Every store the code reads must exist in the installed package."""
    missing = [n for n in REQUIRED_CURRENT_STORES if not (CURRENT / n).is_file()]
    assert not missing, (
        f"installed package is missing metadata stores {missing} under "
        f"{CURRENT} - package-data glob regression? "
        "(pyproject [tool.setuptools.package-data] unicefdata = metadata/**/*.yaml)"
    )
    sync_history = PKG_ROOT / "metadata" / "_unicefdata_sync_history.yaml"
    assert sync_history.is_file(), f"missing {sync_history}"


def test_dataflow_schemas_ship():
    """The per-dataflow schema files must ride the wheel too."""
    dataflows = CURRENT / "dataflows"
    assert dataflows.is_dir(), f"missing dataflow schema directory {dataflows}"
    n = len(list(dataflows.glob("*.yaml")))
    assert n >= MIN_DATAFLOW_SCHEMAS, (
        f"only {n} dataflow schemas shipped (expected >= {MIN_DATAFLOW_SCHEMAS})"
    )


def test_registry_carries_rdm_enrichment():
    """The shipped registry must be the RDM-enriched vintage, internally consistent.

    A pre-RDM or gutted registry is exactly the artifact that stranded Stata
    installs on "No RDM metadata" cards; the wheel must never ship one.
    """
    with open(CURRENT / "_unicefdata_indicators.yaml", encoding="utf-8") as fh:
        data = yaml.safe_load(fh)

    meta = data.get("_metadata") or data.get("metadata") or {}
    for field in ("rdm_synced_at", "rdm_source", "rdm_matched"):
        assert field in meta, (
            f"registry _metadata lacks '{field}' - pre-RDM vintage shipped"
        )

    indicators = data.get("indicators")
    assert isinstance(indicators, dict) and indicators, "empty indicators section"

    n_rdm = sum(
        1 for block in indicators.values()
        if isinstance(block, dict) and block.get("rdm_id") is not None
    )
    assert n_rdm >= MIN_RDM_LINKS, (
        f"only {n_rdm} indicators carry rdm_id (expected >= {MIN_RDM_LINKS}) - "
        "stale or gutted registry shipped"
    )
    assert n_rdm >= MIN_RDM_COVERAGE * len(indicators), (
        f"only {n_rdm} of {len(indicators)} indicators carry rdm_id "
        f"(under {MIN_RDM_COVERAGE:.0%}) - coverage collapsed"
    )

    matched = meta.get("rdm_matched")
    assert not isinstance(matched, bool), "rdm_matched is a bool, expected a count"
    # int() rather than isinstance: a YAML writer quoting the number ('552')
    # must not silently disable the header/body agreement check.
    matched_n = int(matched)
    assert matched_n == n_rdm, (
        f"_metadata.rdm_matched={matched_n} but {n_rdm} blocks carry rdm_id - "
        "header and body disagree"
    )


# ---------------------------------------------------------------------------
# The indicator map follows the indicators metadata (#261)
# ---------------------------------------------------------------------------

def _load(filename):
    with open(CURRENT / filename, encoding="utf-8") as fh:
        return yaml.safe_load(fh)


def _primary_dataflow(info):
    """First dataflow the metadata lists (str or list), else None."""
    dfs = info.get("dataflows")
    if dfs is None:
        dfs = info.get("dataflow")
    if isinstance(dfs, str):
        dfs = [dfs]
    for df in dfs or []:
        if isinstance(df, str) and df.strip():
            return df.strip()
    return None


def test_registry_holds_the_codes_of_the_indicators_metadata():
    """The map must carry exactly the codes of the metadata it is built from.

    Until #261 the map stayed at a 738-code vintage while the metadata grew
    to 821, so 83 codes (35 with data) could not be found by search.
    """
    registry = _load("_unicefdata_indicators.yaml")
    metadata = _load("_unicefdata_indicators_metadata.yaml")["indicators"]
    codes = registry["indicators"]
    missing = sorted(set(metadata) - set(codes))
    extra = sorted(set(codes) - set(metadata))
    assert not missing, f"{len(missing)} metadata codes not in the map, e.g. {missing[:5]}"
    assert not extra, f"{len(extra)} map codes not in the metadata, e.g. {extra[:5]}"
    assert int(registry["_metadata"]["total_indicators"]) == len(codes)


def test_registry_dataflow_is_the_primary_dataflow():
    """Each entry's dataflow is the metadata's first-listed one, None for tier 2."""
    codes = _load("_unicefdata_indicators.yaml")["indicators"]
    metadata = _load("_unicefdata_indicators_metadata.yaml")["indicators"]
    wrong = [c for c, entry in codes.items()
             if entry.get("dataflow") != _primary_dataflow(metadata.get(c) or {})]
    assert not wrong, f"{len(wrong)} entries carry a dataflow other than the primary, e.g. {wrong[:5]}"


def test_registry_header_names_rdm_synced_at_within_40_lines():
    """Stata's self-heal looks for rdm_synced_at in the first 40 lines only.

    If it is not there, every session reinstalls the RDM stores from GitHub.
    The per-dataflow counts therefore go after the rdm_* keys.
    """
    with open(CURRENT / "_unicefdata_indicators.yaml", encoding="utf-8") as fh:
        head = [next(fh, "") for _ in range(40)]
    assert any("rdm_synced_at:" in line for line in head)


REPO_ROOT = Path(__file__).resolve().parents[2]
SHARED_STORES = [
    "_unicefdata_indicators.yaml",
    "_unicefdata_indicators_metadata.yaml",
    "_unicefdata_indicator_details.yaml",
    "_unicefdata_rdm_vocabulary.yaml",
    "_unicefdata_rdm_reference_only.yaml",
    "_unicefdata_dataflow_metadata.yaml",
]


@pytest.mark.parametrize("filename", SHARED_STORES)
def test_shared_store_is_identical_in_every_tree(filename):
    """Python, R and Stata must ship the same bytes (#261).

    Each language reads only its own copy, so a tree updated alone leaves the
    others stale. Root ``metadata/current`` is not compared: under D7 (#234)
    it is the live tree and moves ahead with every refresh, while the package
    trees stay frozen at their vintage (``scripts/freeze_metadata.py check``,
    the gate's ``frozen`` step).
    """
    trees = [
        CURRENT / filename,
        REPO_ROOT / "r" / "inst" / "metadata" / "current" / filename,
        REPO_ROOT / "stata" / "src" / "_" / filename,
    ]
    present = [p for p in trees if p.is_file()]
    if len(present) < 2:
        pytest.skip("not running from a repository checkout")
    digests = {hashlib.sha256(p.read_bytes()).hexdigest() for p in present}
    assert len(digests) == 1, f"{filename} differs between shipped trees"


# Each language writes these files itself, in its own YAML style (#272), so the
# four copies differ byte for byte; their content must not.
PER_LANGUAGE_FILES = [
    "_unicefdata_dataflows.yaml",
    "_unicefdata_regions.yaml",
    "_unicefdata_countries.yaml",
    "_unicefdata_codelists.yaml",
]


def _content(path):
    """The file without its _metadata block and its last_updated stamps."""
    with open(path, encoding="utf-8") as fh:
        data = yaml.safe_load(fh)

    def strip(value):
        if isinstance(value, dict):
            return {k: strip(v) for k, v in value.items() if k != "last_updated"}
        return value

    return {k: strip(v) for k, v in data.items() if k not in ("_metadata", "metadata")}


@pytest.mark.parametrize("filename", PER_LANGUAGE_FILES)
def test_per_language_file_has_the_same_content_in_every_tree(filename):
    """Python, R and Stata must list the same records (#272).

    The root copy of the dataflow list stayed at 71 dataflows from March
    while the package trees moved to 46; no byte check could see it. Root is
    no longer compared: under D7 (#234) it moves ahead of the frozen package
    trees by design, and the ``frozen`` gate step checks each tree against
    its vintage.
    """
    trees = {
        "python": CURRENT / filename,
        "r": REPO_ROOT / "r" / "inst" / "metadata" / "current" / filename,
        "stata": REPO_ROOT / "stata" / "src" / "_" / filename,
    }
    present = {name: p for name, p in trees.items() if p.is_file()}
    if len(present) < 2:
        pytest.skip("not running from a repository checkout")
    contents = {name: _content(p) for name, p in present.items()}
    base_name, base = next(iter(contents.items()))
    for name, content in contents.items():
        if content == base:
            continue
        diffs = []
        for section in sorted(set(base) | set(content)):
            a, b = base.get(section) or {}, content.get(section) or {}
            extra, missing = sorted(set(b) - set(a)), sorted(set(a) - set(b))
            changed = sorted(k for k in set(a) & set(b) if a[k] != b[k])
            diffs.append(f"{section}: {len(extra)} extra {extra[:5]}, "
                         f"{len(missing)} missing {missing[:5]}, "
                         f"{len(changed)} changed {changed[:5]}")
        pytest.fail(f"{filename}: {name} differs from {base_name}; " + "; ".join(diffs))
