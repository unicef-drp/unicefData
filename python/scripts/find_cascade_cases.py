#!/usr/bin/env python3
"""Find live cases for tests/test_cascade_on_empty_integration.py.

Those tests need an indicator, a country and a year such that the
indicator's FIRST dataflow has no observation for that country-year, while
GLOBAL_DATAFLOW has one. Then unicefData() with fallback_dataflows=False
returns empty, and the default (which walks on after a year miss since
3.0.0) and cascade_on_empty=True find the row.

The cases go stale when UNICEF fills the first dataflow (on 4 Dec 2026 all
five old ones did; dev #223). Rerun this after a metadata refresh, and
replace the cases that stopped holding.

    python python/scripts/find_cascade_cases.py            # 5 cases
    python python/scripts/find_cascade_cases.py --n 10 --max-indicators 60

It reads the shipped indicator metadata for the dataflow lists, then asks
the SDMX API for each candidate's country-years in both dataflows. One
request per dataflow per indicator, with a pause between requests (the API
answers HTTP 429 to bursts).
"""
from __future__ import annotations

import argparse
import csv
import io
import sys
import time
from pathlib import Path

import requests
import yaml

ROOT = Path(__file__).resolve().parents[2]
META = ROOT / "python" / "unicefdata" / "metadata" / "current" / "_unicefdata_indicators_metadata.yaml"
BASE = "https://sdmx.data.unicef.org/ws/public/sdmxapi/rest/data"


def country_years(dataflow: str, indicator: str, session: requests.Session) -> set | None:
    """{(REF_AREA, year)} with a value, or None if the request failed."""
    url = f"{BASE}/UNICEF,{dataflow},1.0/.{indicator}.?format=csv&labels=id"
    for attempt in range(3):
        try:
            r = session.get(url, timeout=120)
        except requests.RequestException:
            time.sleep(10 * (attempt + 1))   # a timeout or a dropped connection
            continue
        if r.status_code == 429:
            time.sleep(20 * (attempt + 1))
            continue
        if r.status_code == 404:
            return set()
        if r.status_code != 200:
            return None
        out = set()
        for row in csv.DictReader(io.StringIO(r.text)):
            year = (row.get("TIME_PERIOD") or "")[:4]
            if row.get("OBS_VALUE") not in (None, "") and year.isdigit():
                out.add((row.get("REF_AREA", ""), int(year)))
        return out
    return None


def main(argv=None) -> int:
    ap = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    ap.add_argument("--n", type=int, default=5, help="cases to find (default 5)")
    ap.add_argument("--max-indicators", type=int, default=40,
                    help="candidate indicators to query at most (default 40)")
    ap.add_argument("--pause", type=float, default=1.5, help="seconds between requests")
    ap.add_argument("--per-dataflow", type=int, default=0,
                    help="query at most this many indicators per first dataflow (0 = no limit)")
    ap.add_argument("--first", default="",
                    help="only indicators whose first dataflow is this one")
    args = ap.parse_args(argv)

    meta = yaml.safe_load(META.read_text(encoding="utf-8"))["indicators"]
    candidates = []
    for code, info in meta.items():
        flows = info.get("dataflows") or []
        if isinstance(flows, str):
            flows = [flows]
        if (len(flows) >= 2 and flows[0] != "GLOBAL_DATAFLOW" and "GLOBAL_DATAFLOW" in flows
                and str(info.get("tier", "")) == "1"):
            candidates.append((code, flows[0]))
    print(f"{len(candidates)} tier-1 indicators list GLOBAL_DATAFLOW after another dataflow",
          file=sys.stderr)
    if args.first:
        candidates = [(c, f) for c, f in candidates if f == args.first]
    if args.per_dataflow:
        seen = {}
        kept = []
        for code, first in candidates:
            if seen.get(first, 0) < args.per_dataflow:
                seen[first] = seen.get(first, 0) + 1
                kept.append((code, first))
        candidates = kept
        print(f"{len(candidates)} after --per-dataflow {args.per_dataflow} "
              f"({len(seen)} first dataflows)", file=sys.stderr)

    found = []
    s = requests.Session()
    s.headers["User-Agent"] = "unicefdata find_cascade_cases"
    for code, first in candidates[: args.max_indicators]:
        a = country_years(first, code, s)
        time.sleep(args.pause)
        g = country_years("GLOBAL_DATAFLOW", code, s)
        time.sleep(args.pause)
        if a is None or g is None:
            print(f"  {code}: a request failed; skipped", file=sys.stderr)
            continue
        only_global = sorted(g - a)
        # a country with data in the first dataflow in OTHER years is the
        # interesting case (the year filter is what makes the default empty)
        countries_in_first = {c for c, _ in a}
        good = [(c, y) for c, y in only_global if c in countries_in_first and len(c) == 3]
        print(f"  {code} ({first}): {len(a)} vs {len(g)} country-years, "
              f"{len(good)} only in GLOBAL_DATAFLOW", file=sys.stderr)
        if good:
            c, y = good[len(good) // 2]
            found.append((code, c, y, first))
            if len(found) >= args.n:
                break

    print("LIVE_FIXTURES = [")
    for code, c, y, first in found:
        print(f'    ("{code}", "{c}", {y}),   # first dataflow {first} has no {y} row for {c}')
    print("]")
    return 0 if len(found) >= args.n else 1


if __name__ == "__main__":
    sys.exit(main())
