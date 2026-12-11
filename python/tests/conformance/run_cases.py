"""Python runner for the spec's conformance cases (plan step A2, layer L2).

scripts/conformance.py writes the calls (one per distinct request, already in
Python's spelling) and runs this file; this file only makes the calls and
writes what came back. All checking happens in scripts/conformance.py, so the
three languages are judged by one implementation.

    python python/tests/conformance/run_cases.py CALLS.jsonl OUTDIR

CALLS.jsonl holds one JSON object per line: {"id": "c001", "verb":
"unicefData", "kwargs": {...}}. For each call the runner writes into OUTDIR:

    <id>.csv   the table as returned (columns in the order returned; UTF-8, LF;
               doubles with 15 significant digits; missing is empty)
    <id>.json  the outcome: ok or error (with its kind), query_status, the
               warning texts, and every result attribute that is JSON-able
               (the envelope as far as Python returns one today)

and, at the end, _done.json with the counts. Not a pytest file (no test_
prefix): it calls the live API and is run only by scripts/conformance.py.
"""
from __future__ import annotations

import json
import math
import sys
import time
import warnings
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "python"))

from unicefdata import unicefData  # noqa: E402
from unicefdata.sdmx_client import InvalidRequestError, SDMXNotFoundError  # noqa: E402


def _jsonable(v):
    """v as plain JSON, or None when it cannot be written (a frame, a module)."""
    try:
        import numpy as np  # pandas brings it
        if isinstance(v, np.generic):
            v = v.item()
        if isinstance(v, np.ndarray):
            v = v.tolist()
    except ImportError:  # pragma: no cover
        pass
    if isinstance(v, float) and math.isnan(v):
        return None
    if isinstance(v, (str, int, float, bool)) or v is None:
        return v
    if isinstance(v, (list, tuple, set)):
        out = [_jsonable(x) for x in v]
        return out
    if isinstance(v, dict):
        return {str(k): _jsonable(x) for k, x in v.items()}
    return None


def _cell(v):
    if v is None:
        return ""
    # Booleans as 1 and 0 in all three runners (Stata has no boolean type).
    try:
        import numpy as np
        if isinstance(v, np.bool_):
            v = bool(v)
        elif isinstance(v, np.generic):
            v = v.item()
    except ImportError:  # pragma: no cover
        pass
    if isinstance(v, bool):
        return "1" if v else "0"
    if isinstance(v, float):
        return "" if math.isnan(v) else format(v, ".15g")
    if isinstance(v, (list, tuple)):
        return ";".join(str(x) for x in v)
    s = str(v)
    return "" if s in ("nan", "NaN", "<NA>", "None") else s


def write_table(df, path: Path):
    import csv
    with open(path, "w", encoding="utf-8", newline="") as fh:
        w = csv.writer(fh, lineterminator="\n")
        w.writerow([str(c) for c in df.columns])
        for row in df.itertuples(index=False, name=None):
            w.writerow([_cell(v) for v in row])


def run_one(call: dict, out: Path) -> str:
    kwargs = dict(call["kwargs"])
    indicator = kwargs.pop("indicator")
    res = {"call": call["id"], "language": "python", "outcome": "ok"}
    started = time.time()
    with warnings.catch_warnings(record=True) as caught:
        warnings.simplefilter("always")
        try:
            df = unicefData(indicator, **kwargs)
        except SDMXNotFoundError as exc:
            res.update(outcome="error", error_kind="not_found", error_class=type(exc).__name__, message=str(exc))
            df = None
        except InvalidRequestError as exc:
            res.update(outcome="error", error_kind="invalid_request", error_class=type(exc).__name__, message=str(exc))
            df = None
        except Exception as exc:  # anything else is a failure of the call, reported as such
            res.update(outcome="error", error_kind="other", error_class=type(exc).__name__, message=str(exc)[:2000])
            df = None
    res["elapsed"] = round(time.time() - started, 2)
    res["warnings_text"] = [str(w.message) for w in caught]
    res["warning_classes"] = [w.category.__name__ for w in caught]
    if df is not None:
        # An attribute that is not JSON-able is kept as null, so its presence still shows.
        attrs = {str(k): _jsonable(v) for k, v in getattr(df, "attrs", {}).items()}
        res["envelope"] = attrs
        res["query_status"] = attrs.get("query_status")
        res["n_rows"] = int(len(df))
        res["columns"] = [str(c) for c in df.columns]
        write_table(df, out / f"{call['id']}.csv")
    (out / f"{call['id']}.json").write_text(json.dumps(res, indent=1, ensure_ascii=False) + "\n", encoding="utf-8")
    return res["outcome"] if res["outcome"] == "ok" else f"error:{res.get('error_kind')}"


def main(argv=None) -> int:
    argv = sys.argv[1:] if argv is None else argv
    if len(argv) != 2:
        print(__doc__)
        return 2
    calls_file, out = Path(argv[0]), Path(argv[1])
    out.mkdir(parents=True, exist_ok=True)
    calls = [json.loads(l) for l in calls_file.read_text(encoding="utf-8").splitlines() if l.strip()]
    counts = {}
    for i, call in enumerate(calls, 1):
        verdict = run_one(call, out)
        counts[verdict] = counts.get(verdict, 0) + 1
        print(f"[{i}/{len(calls)}] {call['id']} {verdict}", flush=True)
    (out / "_done.json").write_text(json.dumps({"language": "python", "calls": len(calls), "counts": counts}) + "\n",
                                     encoding="utf-8")
    return 0


if __name__ == "__main__":
    sys.exit(main())
