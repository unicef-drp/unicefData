"""The dataflows a data call tries, in the spec's order (spec `resolver`).

tests/fixtures/resolver_sequences.csv holds the spec's answer for 2,000-odd
requests (spec/tools/make_resolver_fixture.py); R (test-resolver.R) and Stata
(QA test DET-12) check the same file, so the three languages walk the same
dataflows. Offline: the fetch is mocked.
"""
from __future__ import annotations

import csv
import importlib
import sys
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[2]
FIXTURE = ROOT / "tests" / "fixtures" / "resolver_sequences.csv"

from unicefdata.resolver import is_subnational, resolve_dataflows  # noqa: E402
from unicefdata.sdmx_client import SDMXNotFoundError  # noqa: E402

U = importlib.import_module("unicefdata.unicefdata")


def _rows():
    with open(FIXTURE, encoding="utf-8", newline="") as fh:
        return list(csv.DictReader(fh))


ROWS = _rows()


def test_fixture_is_current():
    """The fixture is what the spec's rule gives for the pinned vintage."""
    sys.path.insert(0, str(ROOT / "spec" / "tools"))
    try:
        import make_resolver_fixture as mk
    finally:
        sys.path.pop(0)
    assert FIXTURE.read_bytes().decode("utf-8") == mk.render(), \
        "stale: run python spec/tools/make_resolver_fixture.py"


def test_every_row():
    bad = []
    for r in ROWS:
        got = resolve_dataflows(r["indicator"], dataflow=r["dataflow"] or None, fallback=r["fallback"] == "1")
        if got != r["dataflows"].split():
            bad.append((r["indicator"], r["dataflow"], r["fallback"], got, r["dataflows"]))
    assert not bad, f"{len(bad)} of {len(ROWS)} rows differ, first: {bad[:3]}"


@pytest.mark.parametrize("code,flow,expected_first", [
    ("CME_MRY0T4", None, "CME"),
    ("CME_MRY0T4", "NUTRITION", "NUTRITION"),     # explicit first (it went second until 3.1.0)
    ("cme_mry0t4", "nutrition", "NUTRITION"),     # upper case
    ("CME", None, "CME"),                         # a code without `_`: its whole code is the prefix
])
def test_examples(code, flow, expected_first):
    assert resolve_dataflows(code, dataflow=flow)[0] == expected_first


class _Recorder:
    """A client whose every request answers 404, recording the dataflows asked."""

    def __init__(self):
        self.tried = []

    def fetch_indicator(self, **kw):
        self.tried.append((kw["indicator_code"], kw["dataflow"]))
        raise SDMXNotFoundError("mock 404")


def _expected(code, flow=""):
    for r in ROWS:
        if r["indicator"] == code and r["dataflow"] == flow and r["fallback"] == "1":
            return r["dataflows"].split()
    raise KeyError(code)


@pytest.mark.parametrize("code,flow", [("CME_MRY0T4", ""), ("CME_MRY0T4", "NUTRITION"), ("NT_ANT_HAZ_NE2", "")])
@pytest.mark.parametrize("subnational", [False, True])
def test_the_walk_follows_the_resolver(code, flow, subnational):
    """With subnational=True the walk is the resolver's; without it, the
    resolver's minus the subnational dataflows (spec resolver.subnational;
    Stata QA DET-14 checks the same)."""
    rec = _Recorder()
    with pytest.raises(SDMXNotFoundError):
        U._fetch_indicator_with_fallback(client=rec, indicator_code=code, dataflow=flow or None,
                                         max_retries=1, subnational=subnational)
    want = _expected(code, flow)
    if not subnational:
        want = [d for d in want if not is_subnational(d)]
    assert [d for _, d in rec.tried] == want


def test_several_indicators_each_walk_their_own(monkeypatch):
    """Without dataflow=, unicefData passes no dataflow down, so each indicator
    walks its own (until 3.1.0 it passed the first indicator's, which every
    other indicator then tried second)."""
    seen = {}

    def fake_fetch(**kw):
        seen.update(kw)
        import pandas as pd
        return pd.DataFrame()

    monkeypatch.setattr(U, "_fetch_with_fallback", fake_fetch)
    try:
        U.unicefData(["CME_MRY0T4", "NT_ANT_HAZ_NE2"], countries=["BGD"])
    except Exception:
        pass  # an empty result may raise or warn; only the argument matters here
    assert seen.get("indicators") == ["CME_MRY0T4", "NT_ANT_HAZ_NE2"]
    assert seen.get("dataflow") is None
