#!/usr/bin/env python3
"""Gate the Stata QA suites on their machine-readable verdicts.

WHY THIS EXISTS
---------------
The previous gate was "scrape the log for zero ``r(<n>);`` lines and an
``ALL ... PASSED`` sentinel".  Both halves fail at the same time on a genuinely
broken suite, which was reproduced by forcing one assertion false in
``test_pass3d.do``::

    r(<n>); error lines ................. 0
    grep "ALL PASS-3D TESTS PASSED" ..... TRUE    <- reported PASS
    truth, same log, line 802 ........... "PASS-3D TESTS FAILED: 1 failure(s)"

Stata's ``do`` echoes source text, so the sentinel reaches the log twice before
it is ever printed - from the header comment and from the *unexecuted* branch of
the ``if``.  And because Stata batch mode always exits 0, and a failure path
built on ``di as error`` sets no return code, a failing suite can produce zero
error lines.

``_qa_verdict.do`` therefore writes a small file per suite.  A file cannot be
echoed; only execution creates one.  This script reads those files.

A MISSING verdict is a FAILURE, not a skip.  That is deliberate: the most likely
reason a verdict is absent is that the suite died before reaching its summary
block, which is exactly the case the old gate scored as green.

Usage::

    python check_qa_results.py                       # all suites found
    python check_qa_results.py --require test_pass3d test_rdm_card
    python check_qa_results.py --results-dir _results --max-age-minutes 120

Exit codes: 0 all required suites PASS; 1 any FAIL/missing/stale; 2 bad usage.
"""

from __future__ import annotations

import argparse
import os
import sys
import time

RESULT_SUFFIX = ".result"


def parse_verdict(path):
    """Read a key=value verdict file into a dict. Unreadable -> None."""
    data = {}
    try:
        with open(path, "r", encoding="utf-8", errors="replace") as fh:
            for line in fh:
                line = line.strip()
                if not line or "=" not in line:
                    continue
                key, _, value = line.partition("=")
                data[key.strip()] = value.strip()
    except OSError:
        return None
    return data


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument(
        "--results-dir",
        default=os.path.join(os.path.dirname(os.path.abspath(__file__)), "_results"),
        help="directory holding <suite>.result files (default: qa/_results)",
    )
    ap.add_argument(
        "--require",
        nargs="+",
        default=None,
        metavar="SUITE",
        help="suites that MUST be present and PASS. Without this, every verdict "
             "found is checked but an empty directory is an error.",
    )
    ap.add_argument(
        "--release",
        action="store_true",
        help="treat a fixture-staleness advisory as a failure. Use before a "
             "version bump: the baselines still match, but UNICEF has published "
             "a revision since they were captured, so the release would ship "
             "against superseded reference data.",
    )
    ap.add_argument(
        "--max-age-minutes",
        type=float,
        default=None,
        help="fail if a verdict is older than this, so a stale file from an "
             "earlier run cannot be mistaken for the current one",
    )
    args = ap.parse_args(argv)

    results_dir = args.results_dir
    found = {}
    if os.path.isdir(results_dir):
        for name in sorted(os.listdir(results_dir)):
            if name.endswith(RESULT_SUFFIX):
                suite = name[: -len(RESULT_SUFFIX)]
                found[suite] = os.path.join(results_dir, name)

    required = args.require if args.require else sorted(found)

    if not required:
        print("FAIL: no QA verdicts found in %s" % results_dir)
        print("      A missing verdict means the suite never reached its summary")
        print("      block. Run the suites first; do not treat this as 'nothing to do'.")
        return 1

    now = time.time()
    failures = []
    advisories = []
    checked_freshness = False
    rows = []

    for suite in required:
        path = found.get(suite)
        if path is None:
            rows.append((suite, "MISSING", "-", "-", "no verdict file"))
            failures.append(suite)
            continue

        data = parse_verdict(path)
        if data is None:
            rows.append((suite, "UNREADABLE", "-", "-", path))
            failures.append(suite)
            continue

        verdict = data.get("verdict", "?")
        nfail = data.get("nfail", "?")
        nskip = data.get("nskip", "0")
        note = ""

        if args.max_age_minutes is not None:
            age_min = (now - os.path.getmtime(path)) / 60.0
            if age_min > args.max_age_minutes:
                verdict = "STALE"
                note = "%.0f min old" % age_min

        if verdict != "PASS":
            failures.append(suite)
        elif nskip not in ("0", "", "?"):
            # Not a failure, but a green with skips is not a green run.
            note = "%s test(s) skipped - coverage is lower than it looks" % nskip

        if "advisory" in data:
            checked_freshness = True
        if data.get("advisory", "0") not in ("0", "", "?"):
            advisories.append(data.get("advisory_msg", "%s: fixtures may be stale" % suite))

        rows.append((suite, verdict, nfail, nskip, note))

    width = max(len(r[0]) for r in rows)
    print("Stata QA verdicts (%s)" % results_dir)
    print("-" * (width + 40))
    for suite, verdict, nfail, nskip, note in rows:
        print("  %-*s  %-10s nfail=%-4s nskip=%-4s %s" % (width, suite, verdict, nfail, nskip, note))
    print("-" * (width + 40))

    if advisories:
        print("")
        print("REFRESH RECOMMENDED - test fixtures have fallen behind the source data:")
        for a in advisories:
            print("  * %s" % a)
        print("  The suites still pass; the baselines match within tolerance. But a")
        print("  revision has landed since they were captured, so a release cut now")
        print("  would ship against superseded reference data. Regenerate with")
        print("  qa/fixtures/regenerate_baselines.do and repack fixtures/fixtures.zip.")
        print("")

    if failures:
        print("FAIL: %d of %d suite(s) did not pass: %s"
              % (len(failures), len(required), ", ".join(failures)))
        return 1

    if advisories and args.release:
        print("FAIL (--release): fixtures are stale. Refresh them before bumping "
              "the version, or re-run without --release to ship anyway.")
        return 1

    if args.release and not checked_freshness:
        # Same fail-closed rule as a missing verdict: silence is not evidence.
        # No verdict carried an `advisory' field, so no suite performed the
        # fixture check and this run cannot certify anything about freshness.
        print("FAIL (--release): no suite reported a fixture-freshness check.")
        print("      REGR-01 in run_tests is what performs it; without that "
              "suite this gate would pass a release it never inspected.")
        return 1

    skipped = sum(1 for r in rows if r[3] not in ("0", "", "?"))
    if skipped:
        # PASS with skips is not a clean run - some tests never executed.
        print("PASS (with skips): %d suite(s) passed, %d reported skipped tests"
              % (len(required), skipped))
    else:
        print("PASS: %d suite(s) passed with no skipped tests" % len(required))
    return 0


if __name__ == "__main__":
    sys.exit(main())
