"""`dataflows` in the indicator metadata is always a list (#286).

109 codes stored a single dataflow as a plain string. Stata's line-by-line
search parser (used before Stata 16, or when the cache fails) cannot read it
and takes the code for an orphan, so the search hides it. The generator now
writes a list even for one dataflow. No network.
"""
import importlib.util
from pathlib import Path

import pytest

REPO_ROOT = Path(__file__).resolve().parents[2]
GENERATOR = REPO_ROOT / "stata" / "src" / "py" / "enrich_stata_metadata_complete.py"


def _load_generator():
    spec = importlib.util.spec_from_file_location("enrich_stata_metadata_complete", GENERATOR)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


@pytest.mark.parametrize("given, expected", [
    ("CAUSE_OF_DEATH", ["CAUSE_OF_DEATH"]),
    (["GLOBAL_DATAFLOW"], ["GLOBAL_DATAFLOW"]),
    (["GLOBAL_DATAFLOW", "NUTRITION", "CME"], ["CME", "NUTRITION", "GLOBAL_DATAFLOW"]),
])
def test_generator_writes_a_list(given, expected):
    assert _load_generator().sort_dataflows_global_last(given) == expected


def test_root_metadata_stores_every_dataflows_as_a_list():
    # Root metadata/current is the live tree; the package trees are frozen
    # from it, so a plain string here would reach the next release.
    yaml = pytest.importorskip("yaml")
    path = REPO_ROOT / "metadata" / "current" / "_unicefdata_indicators_metadata.yaml"
    indicators = yaml.safe_load(path.read_text(encoding="utf-8"))["indicators"]
    bad = sorted(code for code, rec in indicators.items()
                 if "dataflows" in rec
                 and not (isinstance(rec["dataflows"], list) and rec["dataflows"]
                          and all(isinstance(d, str) and d for d in rec["dataflows"])))
    assert not bad, f"{len(bad)} codes whose dataflows is not a list of names: {bad[:10]}"
