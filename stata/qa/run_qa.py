#!/usr/bin/env python3
"""Run the Stata QA suites and gate on their verdicts. One command, real exit code.

WHY THIS EXISTS
---------------
Stata is not in CI - it needs a licence, API access, and minutes that GitHub
Actions does not give this project (see .github/workflows/README.md). So Stata
verification has been "remember to run four do-files and read the logs", and
this audit established that reading the logs does not work:

  * Stata batch mode ALWAYS exits 0, so the process return code says nothing.
  * The logs echo source text, so a sentinel string appears even when the
    branch that prints it never ran. A suite that genuinely failed was observed
    reporting PASS to a grep.

``_qa_verdict.do`` therefore has each suite write ``_results/<suite>.result``,
which only execution can create, and ``check_qa_results.py`` reads those. This
script is the missing piece: it runs the suites, then calls that gate.

WHAT IT GUARANTEES
------------------
* Stale verdicts cannot be mistaken for fresh ones. ``_results/`` is cleared
  before the run, and the gate is called with ``--max-age-minutes``. A verdict
  left by an earlier run was observed reading as current, so this is belt and
  braces.
* A missing verdict is a failure, not a skip - that is the case where a suite
  died before its summary block, which is exactly what the old log-scrape
  scored as green.
* Running in the working tree is safe. The suites sandbox both ``sysdir PLUS``
  and the metadata sync, so they no longer write to the package tree or to the
  user's installed ado directory. That was not true before 2026-08.

USAGE
-----
    python run_qa.py                 # the seven core suites + the Python checks (~3 min)
    python run_qa.py --full          # adds run_tests.do (network, ~4 min more)
    python run_qa.py --full --release  # the pre-version-bump gate
    python run_qa.py --stata <path>  # explicit Stata executable
    python run_qa.py --list          # show what would run

Exit codes: 0 all required suites passed; 1 a suite failed, is missing or is
stale; 2 Stata could not be found or a suite could not be launched.
"""

from __future__ import annotations

import argparse
import glob
import io
import os
import shutil
import subprocess
import sys
import tempfile
import time

HERE = os.path.dirname(os.path.abspath(__file__))
RESULTS = os.path.join(HERE, "_results")

# Offline, fast, and the ones that gate day-to-day work.
CORE_SUITES = [
    "test_country_name",
    "test_rdm_card",
    "test_rdm_describe",
    "test_pass3d",
    "test_sync_xml_entities",
    "test_sync_failure",
    "test_check_yaml",
]

# Network-dependent and slow; the flagship coverage of fetch/schema/sync.
FULL_SUITES = ["run_tests"]

# Ordered guesses. STATA_EXE wins over all of them.
STATA_CANDIDATES = [
    r"D:\Program Files\Stata18\StataMP-64.exe",
    r"D:\Program Files\Stata17\StataMP-64.exe",
    r"C:\Program Files\Stata18\StataMP-64.exe",
    r"C:\Program Files\Stata17\StataMP-64.exe",
    r"C:\Program Files\Stata18\StataSE-64.exe",
    r"C:\Program Files\Stata17\StataSE-64.exe",
    "/Applications/Stata/StataMP.app/Contents/MacOS/StataMP",
    "/Applications/Stata/StataSE.app/Contents/MacOS/StataSE",
    "/usr/local/stata18/stata-mp",
    "/usr/local/stata17/stata-mp",
]


def stata_runs(exe, timeout=90):
    """Can this executable actually run a do-file in batch mode?

    Being on disk is not enough. An installed Stata with an expired licence
    prints "request ignored because of batch mode" and exits 0 having done
    nothing - which is how a newer-but-unlicensed Stata was observed producing
    four suites that "ran" in seconds and wrote no verdicts. Since Stata batch
    always exits 0, the only honest check is to make it produce something and
    look for it.
    """
    tmp = tempfile.mkdtemp(prefix="qa_stataprobe_")
    try:
        do = os.path.join(tmp, "probe.do")
        with io.open(do, "w", encoding="utf-8", newline="\n") as fh:
            fh.write('di as result "STATA_BATCH_OK"\n')
        try:
            subprocess.run([exe, "/e", "do", "probe.do"], cwd=tmp, timeout=timeout,
                           stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                           check=False)
        except (subprocess.TimeoutExpired, OSError):
            return (False, "did not run")
        for log in glob.glob(os.path.join(tmp, "*.log")):
            with io.open(log, encoding="utf-8", errors="replace") as fh:
                text = fh.read()
            if "STATA_BATCH_OK" in text:
                return (True, "")
            if "request ignored because of batch mode" in text:
                return (False, "batch mode refused - licence expired or not activated")
            if "expir" in text.lower():
                return (False, "licence problem")
        return (False, "produced no usable log")
    finally:
        shutil.rmtree(tmp, ignore_errors=True)


def find_stata(explicit=None, verify=True):
    """Locate a Stata executable that can actually run a do-file.

    Candidates are tried newest-first, but a candidate is only accepted if it
    passes stata_runs(). An explicit --stata or STATA_EXE is honoured as given
    and reported on rather than silently skipped - if you name one, you should
    be told what is wrong with it, not quietly handed another.
    """
    rejected = []

    def check(path, label):
        if not verify:
            return True
        ok, why = stata_runs(path)
        if not ok:
            rejected.append((path, why or label))
        return ok

    if explicit:
        if not os.path.isfile(explicit):
            return (None, [(explicit, "no such file")])
        return ((explicit, rejected) if check(explicit, "explicit")
                else (None, rejected))

    env = os.environ.get("STATA_EXE")
    if env and os.path.isfile(env):
        if check(env, "STATA_EXE"):
            return (env, rejected)

    for c in STATA_CANDIDATES:
        if os.path.isfile(c) and check(c, "candidate"):
            return (c, rejected)

    for name in ("stata-mp", "stata-se", "stata", "StataMP-64", "StataSE-64"):
        found = shutil.which(name)
        if found and check(found, "PATH"):
            return (found, rejected)

    return (None, rejected)


def run_python_prechecks():
    """Run the pure-Python gates and write one pyvalidators verdict.

    These need no Stata and no network: the pkg-manifest invariants
    (check_pkg_manifests.py, the ENV-03/ENV-04 engine) and the RDM registry
    schema on the src tree (validate_yaml_schema.py registry). run_tests.do
    re-runs the registry check against its sandbox INSTALL (META-03) - the
    src-tree copy here is the fast, always-on half of that pair.
    """
    stata_root = os.path.dirname(HERE)
    checks = [
        ("manifests", [sys.executable,
                       os.path.join(HERE, "check_pkg_manifests.py"), stata_root]),
        ("registry", [sys.executable,
                      os.path.join(stata_root, "src", "py", "validate_yaml_schema.py"),
                      "registry",
                      os.path.join(stata_root, "src", "_", "_unicefdata_indicators.yaml")]),
    ]
    nfail = 0
    for name, cmd in checks:
        proc = None
        try:
            proc = subprocess.run(cmd, stdout=subprocess.PIPE,
                                  stderr=subprocess.STDOUT, check=False)
            rc = proc.returncode
        except OSError:
            rc = 2
        print("  %-20s %s" % ("py:" + name, "ok" if rc == 0 else "FAIL"))
        if rc != 0:
            nfail += 1
            # The engines print one line per violated invariant; discarding
            # that and asking the operator to rerun by hand wastes the work
            # the machine just did (and loses it entirely in logged runs).
            if proc is not None and proc.stdout:
                sys.stdout.write(proc.stdout.decode("utf-8", "replace"))

    os.makedirs(RESULTS, exist_ok=True)
    with io.open(os.path.join(RESULTS, "pyvalidators.result"), "w",
                 encoding="utf-8", newline="\n") as fh:
        fh.write("suite=pyvalidators\n")
        fh.write("nfail=%d\n" % nfail)
        fh.write("nskip=0\n")
        fh.write("verdict=%s\n" % ("PASS" if nfail == 0 else "FAIL"))

def clear_results():
    """Remove prior verdicts so nothing stale can be read as current."""
    if os.path.isdir(RESULTS):
        shutil.rmtree(RESULTS, ignore_errors=True)


def run_suite(stata, suite, timeout):
    """Run one suite. Returns (elapsed_seconds, launch_ok).

    Stata batch always exits 0, so the return code is deliberately ignored -
    the verdict file is the only signal. `launch_ok` reports whether the
    process ran at all, which is a different question from whether it passed.
    """
    do_file = suite + ".do"
    if not os.path.isfile(os.path.join(HERE, do_file)):
        print("  %-20s MISSING  (%s not found)" % (suite, do_file))
        return (0.0, False)

    # test_sync_failure stands a python.bat in its working directory in for a
    # Python without `requests`. cmd.exe skips the working directory when
    # NoDefaultCurrentDirectoryInExePath is set, and the suite then skips
    # those tests; drop the variable so the gate runs them.
    # (os.environ upper-cases its keys on Windows, so compare case-blind.)
    env = {k: v for k, v in os.environ.items()
           if k.upper() != "NODEFAULTCURRENTDIRECTORYINEXEPATH"}

    started = time.time()
    try:
        subprocess.run(
            [stata, "/e", "do", do_file],
            cwd=HERE,
            env=env,
            timeout=timeout,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
            check=False,
        )
    except subprocess.TimeoutExpired:
        print("  %-20s TIMEOUT after %ds" % (suite, timeout))
        return (time.time() - started, False)
    except OSError as exc:
        print("  %-20s LAUNCH FAILED: %s" % (suite, exc))
        return (time.time() - started, False)

    elapsed = time.time() - started
    print("  %-20s ran in %5.1fs" % (suite, elapsed))
    return (elapsed, True)


def main(argv=None):
    ap = argparse.ArgumentParser(
        description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter
    )
    ap.add_argument("--stata", help="path to the Stata executable")
    ap.add_argument("--full", action="store_true",
                    help="also run run_tests.do (network, several minutes)")
    ap.add_argument("--only", nargs="+", metavar="SUITE",
                    help="run only these suites")
    ap.add_argument("--timeout", type=int, default=900,
                    help="per-suite timeout in seconds (default 900)")
    ap.add_argument("--release", action="store_true",
                    help="pre-release gate: also fail if the test fixtures have "
                         "fallen behind the source data. The suites can pass "
                         "while the baselines describe superseded numbers, which "
                         "is not something to discover after a version bump.")
    ap.add_argument("--max-age-minutes", type=float, default=60.0,
                    help="reject verdicts older than this (default 60)")
    ap.add_argument("--keep-results", action="store_true",
                    help="do NOT clear _results/ first (for debugging only)")
    ap.add_argument("--no-verify", action="store_true",
                    help="skip the batch-mode check when choosing Stata")
    ap.add_argument("--list", action="store_true",
                    help="print the suites that would run, then exit")
    args = ap.parse_args(argv)

    suites = args.only if args.only else (CORE_SUITES + FULL_SUITES if args.full
                                          else list(CORE_SUITES))

    # The staleness check lives in REGR-01, which lives in run_tests - and
    # run_tests is NOT in CORE_SUITES. Without this, `--release' alone ran the
    # four offline suites, produced no advisory at all and exited 0: a release
    # gate that certifies a release it never checked. Refuse instead of
    # quietly widening the run, because --only is an explicit instruction and
    # overriding it silently is the same class of bug.
    if args.release and "run_tests" not in suites:
        if args.only:
            print("ERROR: --release needs the run_tests suite - REGR-01 is what "
                  "checks fixture freshness.")
            print("       Add it:  --only %s run_tests" % " ".join(args.only))
            return 2
        print("Note: --release implies --full (REGR-01 is where the fixture "
              "check runs).")
        suites = CORE_SUITES + FULL_SUITES

    if args.list:
        print("Would run, in order:")
        for s in suites:
            print("  " + s)
        return 0

    # The Python gates need no Stata: run them FIRST so a manifest regression
    # fails in under a second and a Stata-less machine still gets them
    # (find_stata below returns 2 before anything else otherwise). Their
    # verdict is enforced through --require pyvalidators at the gate.
    if not args.keep_results:
        clear_results()
    run_python_prechecks()

    stata, rejected = find_stata(args.stata, verify=not args.no_verify)
    for path, why in rejected:
        print("  skipped %s\n            %s" % (path, why))
    if not stata:
        print("ERROR: no usable Stata executable found.")
        if rejected:
            print("  Found %d installation(s), but none could run a do-file in"
                  " batch mode." % len(rejected))
            print("  An expired licence is the usual cause - Stata still starts,")
            print("  prints 'request ignored because of batch mode', and exits 0.")
        else:
            print("  Set STATA_EXE, or pass --stata <path>.")
            print("  Looked in: " + ", ".join(STATA_CANDIDATES[:4]) + ", ...")
        return 2

    print("Stata QA")
    print("  executable : %s" % stata)
    print("  suites     : %s" % ", ".join(suites))
    print("  working dir: %s" % HERE)
    print("  (the suites sandbox sysdir PLUS and the metadata sync, so this")
    print("   does not write to the package tree or your installed ado files)")
    print()

    launched = 0
    total = 0.0
    for s in suites:
        elapsed, ok = run_suite(stata, s, args.timeout)
        total += elapsed
        launched += 1 if ok else 0

    print("\n  %d of %d suite(s) launched, %.1fs total\n" % (launched, len(suites), total))

    # Delegate the verdict to the gate rather than re-implementing it here.
    sys.path.insert(0, HERE)
    import check_qa_results  # noqa: E402

    gate_args = ["--results-dir", RESULTS, "--require", "pyvalidators"] + suites
    # `is not None', not truthiness: --max-age-minutes 0 means "must be from
    # this very run", the STRICTEST setting. A truthy test read 0 as "not
    # given" and silently dropped the staleness gate altogether - the exact
    # inversion of what the user asked for.
    if args.max_age_minutes is not None:
        gate_args += ["--max-age-minutes", str(args.max_age_minutes)]
    if args.release:
        gate_args += ["--release"]
    rc = check_qa_results.main(gate_args)

    if rc != 0 and launched < len(suites):
        print("\nNote: %d suite(s) never launched, so their verdicts are absent."
              % (len(suites) - launched))
        print("That is reported as a failure on purpose - an absent verdict is")
        print("indistinguishable from a suite that died before its summary.")

    if rc == 0:
        logs = sorted(glob.glob(os.path.join(HERE, "*.log")))
        if logs:
            print("\nLogs: %d file(s) in %s" % (len(logs), HERE))
    return rc


if __name__ == "__main__":
    sys.exit(main())
