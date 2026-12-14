"""Selection cases shared with R and Stata (live API).

The cases live in tests/fixtures/selection_cases.txt at the repository root;
r/tests/testthat/test-selection-cases.R and the Stata QA test DL-15
(stata/qa/run_tests.do) read the same file, so the three clients are held to
one rule:

- no selection: the total _T of every dimension; where _T is not served, age
  falls back to the first of Y0T4 Y0T14 Y0T17 Y15T49 ALLAGE, disability to PD,
  and any other dimension keeps every value;
- a selection: one code or several (spaces, + or commas; any case), or ALL;
  codes not served are dropped with a warning, and if none is served the
  result has 0 rows.

Each case names the option set (empty for none), the request, and what must
come back: ``dim=A+B`` means the column holds exactly the codes A and B;
``rows=0`` means an empty result. The expectations are sets of codes, not row
counts, so they hold when the data are revised.

The error and edge paths use the same file (3.0.0): ``status=`` is the query
status, ``error=not_found`` a call that must fail, ``warn=`` a phrase a
warning must contain (underscores for spaces), ``error=invalid`` a request
refused before it is sent (InvalidRequestError), ``cols=a+b`` columns that must
be present; the option ``raw`` is ``raw=True``, ``subnational`` is
``subnational=True``, and ``nofallback`` is
``dataflow=<request>`` with ``fallback_dataflows=False``. With UNICEFDATA_PARITY_OUT
set, each case's result is appended to that file for scripts/parity.py.

circa (Y01-Y08): the option ``circa`` is ``circa=True`` with ``year=<request>``
(no year when the request is empty); several options are separated by ``;``,
with their requests in the same order (``circa;sex`` and ``2016;ALL``);
``years=A+B`` means the whole years of the period column are exactly A and B
(circa returns survey dates such as 2015.917); countries, like indicators,
are separated by spaces.

raw (C20-C24, #277): the option ``latest`` is ``latest=True`` and ``mrv`` is
``mrv=<request>``; ``year`` with ``2015,2020`` is a list of years.
"""

import math
import os
import warnings
from pathlib import Path

import pytest

from unicefdata import unicefData
from unicefdata.sdmx_client import InvalidRequestError, SDMXNotFoundError

pytestmark = pytest.mark.network

CASES_FILE = Path(__file__).resolve().parents[2] / "tests" / "fixtures" / "selection_cases.txt"

# Output column for each dimension named in the cases, first match wins.
COLUMNS = {
    "wealth": ["wealth_quintile", "wealth"],
    "maternal_edu": ["maternal_edu_lvl", "matedu"],
    "disability": ["disability_status"],
}


def _load_cases():
    if not CASES_FILE.exists():
        return []
    lines = CASES_FILE.read_text(encoding="utf-8").splitlines()
    header = lines[0].split("|")
    return [dict(zip(header, line.split("|"))) for line in lines[1:] if line.strip()]


CASES = _load_cases()


def _column(df, dim):
    lower = {c.lower(): c for c in df.columns}
    for name in COLUMNS.get(dim, [dim]):
        if name in lower:
            return lower[name]
    return None


def _record(case, problems):
    out = os.environ.get("UNICEFDATA_PARITY_OUT")
    if out:
        with open(out, "a", encoding="utf-8") as f:
            f.write(f"{case['case']}|{'PASS' if not problems else 'FAIL'}|{'; '.join(problems)}\n")


def _check(case):
    """What is wrong with this case's result, as a list (empty: all good)."""
    options = case["option"].split(";") if case["option"] else []
    requests = case["request"].split(";") if case["option"] else []
    kwargs = {}
    for option, request in zip(options, requests):
        if option == "raw":
            kwargs["raw"] = True
        elif option == "nofallback":
            kwargs.update(dataflow=request, fallback_dataflows=False)
        elif option == "circa":
            kwargs["circa"] = True
            if request:
                kwargs["year"] = request
        elif option == "latest":
            kwargs["latest"] = True
        elif option == "mrv":
            kwargs["mrv"] = int(request)
        elif option == "subnational":
            kwargs["subnational"] = True
        else:
            kwargs[option] = request
    expect = dict(tok.split("=", 1) for tok in case["expect"].split())
    special = {k: expect.pop(k) for k in ("status", "error", "warn", "cols", "years") if k in expect}

    with warnings.catch_warnings(record=True) as caught:
        warnings.simplefilter("always")
        try:
            # Several indicators, separated by spaces (C15-C18).
            codes = case["indicator"].split()
            df = unicefData(codes if len(codes) > 1 else case["indicator"],
                            countries=case["country"].split(), **kwargs)
        except SDMXNotFoundError as exc:
            if special.get("error") == "not_found":
                return []
            return [f"raised {type(exc).__name__}"]
        except InvalidRequestError as exc:
            if special.get("error") == "invalid":
                return []
            return [f"raised {type(exc).__name__}: {exc}"]
    if "error" in special:
        return ["expected an error, got a result"]

    problems = []
    messages = " ".join(str(w.message) for w in caught).lower()
    if "warn" in special and special["warn"].replace("_", " ").lower() not in messages:
        problems.append(f"no warning containing {special['warn']!r}")
    if "status" in special and df.attrs.get("query_status") != special["status"]:
        problems.append(f"status {df.attrs.get('query_status')}, expected {special['status']}")
    if "cols" in special:
        have = {c.lower() for c in df.columns}
        missing = [c for c in special["cols"].split("+") if c.lower() not in have]
        if missing:
            problems.append("missing columns " + "+".join(missing))

    if expect.get("rows") == "0":
        if len(df) != 0:
            problems.append(f"expected 0 rows, got {len(df)}")
        return problems
    if len(df) == 0:
        return problems + ["no rows"]

    if "years" in special:
        want = sorted(int(y) for y in special["years"].split("+"))
        got = sorted({int(math.floor(p)) for p in df["period"].dropna()})
        if got != want:
            problems.append(f"years {'+'.join(map(str, got))}, expected {special['years']}")

    for dim, codes in expect.items():
        want = sorted(c.upper() for c in codes.split("+"))
        col = _column(df, dim)
        if col is None:
            # A constant column may be dropped from the output; a selected or
            # multi-valued one may not.
            if not (len(want) == 1 and dim not in options):
                problems.append(f"no {dim} column; expected {'+'.join(want)}")
            continue
        got = sorted(df[col].dropna().astype(str).str.upper().unique())
        if got != want:
            problems.append(f"{dim} is {'+'.join(got)}, expected {'+'.join(want)}")
    return problems


@pytest.mark.skipif(not CASES, reason=f"case file not found: {CASES_FILE}")
@pytest.mark.parametrize("case", CASES, ids=[c["case"] for c in CASES])
def test_selection_case(case):
    problems = _check(case)
    _record(case, problems)
    assert not problems, f"{case['case']}: " + "; ".join(problems)
