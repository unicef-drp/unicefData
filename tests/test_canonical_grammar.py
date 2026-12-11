"""Cross-language pin of the canonical disaggregation grammar (G1/G2).

Asserts that Python's unicefData() surface matches
tests/fixtures/canonical_dims.yaml - every canonical parameter and every
alias present - so a rename cannot silently re-point a filter. The R twin
(r/tests/testthat/test-canonical-grammar.R) pins the R surface; Stata's is
pinned by qa/verify_install.do V10.
"""

import inspect
import sys
from pathlib import Path

import pytest
import yaml

REPO_ROOT = Path(__file__).parent.parent
sys.path.insert(0, str(REPO_ROOT / "python"))

FIXTURE = REPO_ROOT / "tests" / "fixtures" / "canonical_dims.yaml"

if not FIXTURE.exists():
    pytest.skip(f"fixture not found: {FIXTURE}", allow_module_level=True)

from unicefdata import unicefData  # noqa: E402

# Python's spelling of each surface name: canonical names are used verbatim;
# these two aliases keep their released long forms alongside.
PYTHON_PARAM_FOR = {
    "sex": "sex",
    "age": "age",
    "residence": "residence",
    "wealth": "wealth",
    "wealth_quintile": "wealth_quintile",
    "maternal_edu": "maternal_edu",
    "education_level": "education_level",
    "disability": "disability",
    "disability_status": "disability_status",
}


def test_python_surface_matches_fixture():
    spec = yaml.safe_load(FIXTURE.read_text(encoding="utf-8"))["canonical"]
    params = set(inspect.signature(unicefData).parameters)

    missing = []
    for canonical, entry in spec.items():
        names = [canonical] + [
            a for a in entry.get("aliases", []) if a != "maternal_edu_lvl"
        ]  # maternal_edu_lvl is the COLUMN alias, not a Python kwarg
        for name in names:
            expected = PYTHON_PARAM_FOR.get(name, name)
            if expected not in params:
                missing.append(f"{name} (expected kwarg '{expected}')")
    assert not missing, (
        f"Python unicefData() is missing canonical-grammar parameters: {missing}"
    )


def test_maternal_edu_and_education_level_stay_distinct():
    """The G1 invariant: two SDMX dimensions, never aliased to each other."""
    spec = yaml.safe_load(FIXTURE.read_text(encoding="utf-8"))["canonical"]
    assert spec["maternal_edu"]["sdmx_dimension"] != spec["education_level"]["sdmx_dimension"]
    assert "education_level" not in spec["maternal_edu"].get("aliases", [])
    assert "maternal_edu" not in spec["education_level"].get("aliases", [])


def test_conflicting_alias_spellings_refused():
    with pytest.raises(ValueError, match="wealth"):
        unicefData("CME_MRY0T4", wealth="Q1", wealth_quintile="Q2")
    with pytest.raises(ValueError, match="disability"):
        unicefData("CME_MRY0T4", disability="PD", disability_status="_T")
