"""Offline tests of scripts/gate.py: it must refuse to run without GO, and its
skip / known-failure comparison must fail on anything not listed.

The gate is what stands between a branch and develop (issue #223), so the two
ways it could go soft are pinned here: starting work without being told to,
and letting an unlisted skip or failure through.
"""
import importlib.util
import sys
from pathlib import Path

import pytest

REPO_ROOT = Path(__file__).resolve().parents[2]
GATE = REPO_ROOT / "scripts" / "gate.py"


@pytest.fixture(scope="module")
def gate():
    spec = importlib.util.spec_from_file_location("unicefdata_gate", GATE)
    mod = importlib.util.module_from_spec(spec)
    sys.modules[spec.name] = mod   # dataclasses look the module up by name
    spec.loader.exec_module(mod)
    return mod


def test_without_go_it_prints_the_plan_and_runs_nothing(gate, capsys, monkeypatch):
    monkeypatch.setattr(gate, "run", lambda *a, **k: pytest.fail("a step ran without GO"))
    assert gate.main([]) == 2
    out = capsys.readouterr().out
    assert "nothing runs without GO" in out
    for name in gate.STEP_NAMES:
        assert name in out


@pytest.mark.parametrize("token", ["go", "Go", "yes", "RUN"])
def test_only_the_exact_word_go_starts_it(gate, capsys, monkeypatch, token):
    monkeypatch.setattr(gate, "run", lambda *a, **k: pytest.fail("a step ran without GO"))
    assert gate.main([token]) == 2
    assert "is not GO" in capsys.readouterr().out


def test_an_unknown_step_is_a_usage_error(gate):
    with pytest.raises(SystemExit) as exc:
        gate.main(["GO", "--only", "nosuch"])
    assert exc.value.code == 2


def test_offline_leaves_out_every_live_step(gate):
    args = type("A", (), {"only": None, "skip": None, "offline": True})()
    chosen = gate.choose_steps(args)
    live = {s[0] for s in gate.STEPS if s[1]}
    assert chosen and not live.intersection(chosen)


def test_a_listed_skip_is_accepted_and_an_unlisted_one_is_not(gate):
    expected = [{"id": "test-a.R::*", "reason": "NONEXISTENT", "issue": None}]
    found = [("test-a.R::missing file", "Fixture not found: NONEXISTENT_FILE.csv"),
             ("test-b.R::regression", "Fixture not found: snap.csv")]
    listed, unlisted, unused = gate.compare(found, expected)
    assert [x[0] for x in listed] == ["test-a.R::missing file"]
    assert unlisted == [("test-b.R::regression", "Fixture not found: snap.csv")]
    assert unused == []


def test_the_reason_must_match_too(gate):
    """The same test skipped for another reason is a new skip."""
    expected = [{"id": "test-a.R::*", "reason": "NONEXISTENT", "issue": None}]
    listed, unlisted, _ = gate.compare([("test-a.R::x", "On CRAN")], expected)
    assert listed == [] and len(unlisted) == 1


def test_an_entry_that_matches_nothing_is_reported(gate):
    expected = [{"id": "gone::*", "issue": 1}]
    _, _, unused = gate.compare([], expected)
    assert unused == expected


def test_junit_failures_errors_and_skips_are_read(gate, tmp_path):
    xml = tmp_path / "r.xml"
    xml.write_text(
        '<testsuites><testsuite>'
        '<testcase classname="t.a" name="ok"/>'
        '<testcase classname="t.a" name="sk"><skipped message="set RUN_LIVE_TESTS=1"/></testcase>'
        '<testcase classname="t.a" name="bad"><failure message="HTTP 429 after 3 attempts"/></testcase>'
        '<testcase classname="t.a" name="err"><error message="boom"/></testcase>'
        '</testsuite></testsuites>', encoding="utf-8")
    res = gate.parse_junit(xml)
    assert res.ran == 4
    assert res.skips == [("t.a::sk", "set RUN_LIVE_TESTS=1")]
    assert [f[0] for f in res.failures] == ["t.a::bad", "t.a::err"]
    assert gate.is_throttled(res.failures[0][1]) and not gate.is_throttled(res.failures[1][1])


def test_a_missing_junit_file_is_a_failure_not_a_pass(gate, tmp_path):
    res = gate.parse_junit(tmp_path / "absent.xml")
    assert res.failures and res.ran == 0


def test_the_expected_file_is_well_formed(gate):
    expected = gate.load_expected()
    for section in ("skips", "known_failures"):
        for step, entries in expected[section].items():
            assert step in gate.STEP_NAMES, f"{section}: unknown step {step}"
            for e in entries:
                assert e.get("id"), f"{section}/{step}: an entry has no id"
                assert "issue" in e, f"{section}/{step}/{e['id']}: say where it is tracked"
    # A known failure must cite an issue; only a deliberate skip may have none.
    for step, entries in expected["known_failures"].items():
        for e in entries:
            assert e["issue"], f"known failure {e['id']} has no issue"


# ---- fixes from the review of the first version ----------------------------

def test_an_empty_reason_does_not_crash_the_comparison(gate):
    expected = [{"id": "a::*", "reason": None, "issue": 1}]
    listed, unlisted, _ = gate.compare([("a::x", "anything")], expected)
    assert len(listed) == 1 and unlisted == []


def test_every_known_failure_names_its_reason(gate):
    """A known failure without a reason would cover any new failure in that test."""
    for step, entries in gate.load_expected()["known_failures"].items():
        for e in entries:
            assert e.get("reason"), f"known failure {step}/{e['id']} has no reason"


def test_a_known_failure_does_not_cover_a_worse_count(gate):
    expected = [{"id": "r/tests/run_tests.R", "reason": "5 of 8 passed", "issue": 223}]
    _, unlisted, _ = gate.compare([("r/tests/run_tests.R", "3 of 8 passed")], expected)
    assert unlisted, "a new failure in the same script was accepted as known"


@pytest.mark.parametrize("message, throttled", [
    ("HTTP 429 after 3 attempts for 'CME_MRY0T4'", True),
    ("429 Client Error: Too Many Requests for url", True),
    ("status 429", True),
    ("expected 1429 rows, got 1300", False),
    ("indicator ED_429_X not found", False),
])
def test_only_an_http_429_counts_as_throttling(gate, message, throttled):
    assert gate.is_throttled(message) is throttled


@pytest.mark.parametrize("line, reason", [
    ("[22:48:58]   SKIP: metadata/current/dataflows not found", "metadata/current/dataflows not found"),
    ("  SKIP  Cache validation tests", "Cache validation tests"),
    ("SKIP: Missing packages: dplyr, httr", "Missing packages: dplyr, httr"),
])
def test_r_script_skips_are_found_in_every_format(gate, line, reason):
    res = gate.Result()
    gate.parse_r_script("x.R", "header\n" + line + "\nTotal: 6/6 tests passed\n", 0, res)
    assert res.skips == [("x.R", reason)] and res.failures == []


def test_r_script_skips_count_even_when_the_script_fails(gate):
    res = gate.Result()
    gate.parse_r_script("x.R", "SKIP: no network\nError in f(): boom\n", 1, res)
    assert res.skips and res.failures
    assert "Error in f(): boom" in res.failures[0][1]


def test_r_script_total_is_read_from_the_last_summary(gate):
    res = gate.Result()
    gate.parse_r_script("x.R", "Total: 8/8 tests passed\n...\nTotal: 5/8 tests passed\n", 0, res)
    assert res.failures == [("x.R", "5 of 8 passed, no failed check named")]


RUN_TESTS_LOG = """TEST RESULTS
============================================================
[PASS] YAML Dataflows
[FAIL] List Dataflows API
       Error: could not find function ".aggregate_codes"
[FAIL] Child Mortality API
       Error: could not find function ".aggregate_codes"

Total: 6/8 tests passed
"""


def test_r_script_failures_are_named_one_check_each(gate):
    res = gate.Result()
    gate.parse_r_script("r/tests/run_tests.R", RUN_TESTS_LOG, 0, res)
    assert res.failures == [
        ("r/tests/run_tests.R::List Dataflows API", 'could not find function ".aggregate_codes"'),
        ("r/tests/run_tests.R::Child Mortality API", 'could not find function ".aggregate_codes"'),
    ]


def test_a_known_r_check_does_not_cover_another_that_regressed(gate):
    # Copilot on #231: with a count, one fixed check and one new failure
    # kept "6 of 8" and passed. By name, the new one is unlisted.
    expected = [{"id": "r/tests/run_tests.R::List Dataflows API", "reason": "aggregate_codes", "issue": 223},
                {"id": "r/tests/run_tests.R::Child Mortality API", "reason": "aggregate_codes", "issue": 223}]
    log = RUN_TESTS_LOG.replace("[FAIL] List Dataflows API", "[PASS] List Dataflows API").replace(
        "[PASS] YAML Dataflows", "[FAIL] YAML Dataflows\n       Error: only 46 dataflows")
    res = gate.Result()
    gate.parse_r_script("r/tests/run_tests.R", log, 0, res)
    _, unlisted, unused = gate.compare(res.failures, expected)
    assert [t for t, _ in unlisted] == ["r/tests/run_tests.R::YAML Dataflows"]
    assert unused and unused[0]["id"].endswith("List Dataflows API")


@pytest.mark.parametrize("line, name, msg", [
    ("  FAIL  filter keeps Y0T4: object 'AGE' not found", "filter keeps Y0T4", "object 'AGE' not found"),
    ("  FAIL  Cache validation : no cache dir ", "Cache validation", "no cache dir"),
])
def test_pipeline_and_cross_language_failures_are_named(gate, line, name, msg):
    res = gate.Result()
    gate.parse_r_script("x.R", f"{line}\nResults: 5/6 passed, 1 failed\n", 1, res)
    assert res.failures == [(f"x.R::{name}", msg)]


def test_an_r_script_without_a_summary_did_not_finish_even_with_exit_0(gate):
    res = gate.Result()
    gate.parse_r_script("x.R", "  PASS  first check\n", 0, res)
    assert res.failures and "no summary line" in res.failures[0][1]


def _fake_run(rc, write=None):
    def run(cmd, log, cwd=None, env=None, timeout=None):
        if write:
            write()
        return rc
    return run


def test_an_abnormal_pytest_exit_is_kept_beside_known_failures(gate, monkeypatch, tmp_path):
    # Copilot on #231: failures in the XML hid a timeout (124).
    xml = tmp_path / "python-live.junit.xml"
    body = ('<testsuite><testcase classname="t" name="a">'
            '<failure message="known"/></testcase></testsuite>')
    monkeypatch.setattr(gate, "run", _fake_run(124, lambda: xml.write_text(body)))
    ctx = gate.Ctx(out=tmp_path, python="py", rscript="", r_libs="", stata="", base="", stata_timeout=1)
    res = gate.pytest_step(ctx, "python-live", [], cwd=tmp_path)
    assert ("t::a", "known") in res.failures
    assert any(t == "python-live" and "124" in m for t, m in res.failures)


@pytest.mark.parametrize("lines, rc", [
    (["fail\ttest-x.R\tt1\tboom"], 0),                 # no "ran" line: R died writing
    (["fail\ttest-x.R\tt1\tboom", "ran\t10"], 1),     # Rscript did not exit cleanly
])
def test_an_incomplete_r_result_file_is_a_failure(gate, monkeypatch, tmp_path, lines, rc):
    tsv = tmp_path / "r.results.tsv"
    monkeypatch.setattr(gate, "run", _fake_run(rc, lambda: tsv.write_text("\n".join(lines) + "\n")))
    ctx = gate.Ctx(out=tmp_path, python="py", rscript="R", r_libs="", stata="", base="", stata_timeout=1)
    res = gate.step_r(ctx)
    assert ("test-x.R::t1", "boom") in res.failures
    assert any(t == "r" for t, _ in res.failures)


def test_a_complete_r_result_file_adds_nothing(gate, monkeypatch, tmp_path):
    tsv = tmp_path / "r.results.tsv"
    monkeypatch.setattr(gate, "run", _fake_run(0, lambda: tsv.write_text("ran\t10\n")))
    ctx = gate.Ctx(out=tmp_path, python="py", rscript="R", r_libs="", stata="", base="", stata_timeout=1)
    res = gate.step_r(ctx)
    assert res.failures == [] and res.ran == 10


def test_kill_tree_stops_the_process_group_off_windows(gate, monkeypatch):
    killed = []

    class Proc:
        pid = 4242

        def wait(self, timeout=None):
            return -9

        def kill(self):
            killed.append("proc only")

    monkeypatch.setattr(gate, "WINDOWS", False)
    monkeypatch.setattr(gate.os, "killpg", lambda pid, sig: killed.append(("group", pid)), raising=False)
    gate.kill_tree(Proc())
    assert killed == [("group", 4242)]


def test_a_relative_out_is_made_absolute_before_any_step(gate, monkeypatch, tmp_path):
    # Copilot on #231: the steps run from python/, r/ and stata/qa/.
    seen = []

    def step(ctx):
        seen.append(ctx.out)
        return gate.Result()

    monkeypatch.chdir(tmp_path)
    monkeypatch.setattr(gate, "dirty", lambda paths=None: [])
    monkeypatch.setattr(gate, "untracked", lambda paths: set())
    monkeypatch.setattr(gate, "restore_side_effects", lambda before: ([], []))
    monkeypatch.setattr(gate, "STEPS", [("yaml", False, step, "records ctx.out")])
    monkeypatch.setattr(gate, "STEP_NAMES", ["yaml"])
    gate.main(["GO", "--out", "rel/out"])
    assert seen == [(tmp_path / "rel" / "out").resolve()] and seen[0].is_absolute()


def test_a_dirty_tree_is_refused(gate, monkeypatch, capsys):
    monkeypatch.setattr(gate, "dirty", lambda paths=None: [] if paths else [" M python/x.py"])
    monkeypatch.setattr(gate, "run", lambda *a, **k: pytest.fail("a step ran on a dirty tree"))
    assert gate.main(["GO", "--offline"]) == 2
    assert "uncommitted changes" in capsys.readouterr().out


def test_a_used_log_folder_is_refused(gate, monkeypatch, tmp_path, capsys):
    (tmp_path / "old.log").write_text("Total: 8/8 tests passed\n")
    monkeypatch.setattr(gate, "dirty", lambda paths=None: [])
    monkeypatch.setattr(gate, "run", lambda *a, **k: pytest.fail("a step ran"))
    assert gate.main(["GO", "--offline", "--out", str(tmp_path)]) == 2
    assert "not empty" in capsys.readouterr().out


def test_tracked_files_are_restored_when_a_step_crashes(gate, monkeypatch, tmp_path):
    restored = []

    def boom(ctx):
        raise KeyboardInterrupt

    monkeypatch.setattr(gate, "dirty", lambda paths=None: [])
    monkeypatch.setattr(gate, "untracked", lambda paths: set())
    monkeypatch.setattr(gate, "restore_side_effects",
                        lambda before: restored.append(True) or ([], []))
    monkeypatch.setattr(gate, "STEPS", [("yaml", False, boom, "crashes")])
    monkeypatch.setattr(gate, "STEP_NAMES", ["yaml"])
    with pytest.raises(KeyboardInterrupt):
        gate.main(["GO", "--out", str(tmp_path / "out")])
    assert restored == [True]


def test_stata_failed_ids_are_split_in_run_tests_form(gate):
    # run_tests.do joins ids with ", " (global failed_tests); the verdict file
    # carries them without spaces. Both forms must give clean ids.
    assert gate.split_test_ids("SYNC-02, DL-15") == ["SYNC-02", "DL-15"]
    assert gate.split_test_ids("SYNC-02,DL-15") == ["SYNC-02", "DL-15"]
    assert gate.split_test_ids("") == []


SYNC02_MSG = "Python validator rejected the file. Enrichment missing: No tier fields found (Phase 1 only)"
SYNC02_KNOWN = [{"id": "run_tests::SYNC-02", "reason": "Enrichment missing: No tier fields found", "issue": 225}]


def _stata_tree(root, suites, failures=None, nfail=1):
    qa = root / "stata" / "qa"
    (qa / "_results").mkdir(parents=True)
    (qa / "run_qa.py").write_text(
        'CORE_SUITES = ["test_country_name", "test_pass3d"]\nFULL_SUITES = ["run_tests"]\n')
    for suite in suites:
        lines = [f"suite={suite}", "nskip=0"]
        if suite == "run_tests":
            lines += [f"nfail={nfail}", "verdict=FAIL", "failed=SYNC-02"]
        else:
            lines += ["nfail=0", "verdict=PASS"]
        (qa / "_results" / f"{suite}.result").write_text("\n".join(lines) + "\n")
    if failures is not None:
        (qa / "_results" / "run_tests.failures").write_text(failures)


def _stata_step(gate, monkeypatch, tmp_path, rc=1):
    out = tmp_path / "out"
    out.mkdir()
    monkeypatch.setattr(gate, "ROOT", tmp_path)
    monkeypatch.setattr(gate, "run", _fake_run(rc))
    ctx = gate.Ctx(out=out, python="py", rscript="", r_libs="", stata="stata", base="", stata_timeout=1)
    return gate.step_stata(ctx)


ALL_SUITES = ["pyvalidators", "test_country_name", "test_pass3d", "run_tests"]


def test_a_known_stata_failure_is_matched_by_its_message(gate, monkeypatch, tmp_path):
    _stata_tree(tmp_path, ALL_SUITES, f"SYNC-02\t{SYNC02_MSG}\n")
    res = _stata_step(gate, monkeypatch, tmp_path)
    assert res.failures == [("run_tests::SYNC-02", SYNC02_MSG)]
    listed, unlisted, _ = gate.compare(res.failures, SYNC02_KNOWN)
    assert listed and not unlisted


@pytest.mark.parametrize("failures", [
    "SYNC-02\tunicefdata_sync failed\n",       # another way for SYNC-02 to fail
    "",                                         # no message recorded
    None,                                       # no failures file at all
])
def test_another_failure_of_the_same_stata_test_is_not_the_known_one(gate, monkeypatch, tmp_path, failures):
    # Copilot on #232: one constant message made any SYNC-02 failure "known".
    _stata_tree(tmp_path, ALL_SUITES, failures)
    res = _stata_step(gate, monkeypatch, tmp_path)
    _, unlisted, _ = gate.compare(res.failures, SYNC02_KNOWN)
    assert [t for t, _ in unlisted] == ["run_tests::SYNC-02"]


def test_a_missing_stata_verdict_fails_beside_a_known_failure(gate, monkeypatch, tmp_path):
    # Copilot on #232: test_pass3d died before its verdict, SYNC-02 failed as
    # expected, and run_qa's exit 1 was put down to the known failure.
    _stata_tree(tmp_path, ["pyvalidators", "test_country_name", "run_tests"], f"SYNC-02\t{SYNC02_MSG}\n")
    res = _stata_step(gate, monkeypatch, tmp_path)
    _, unlisted, _ = gate.compare(res.failures, SYNC02_KNOWN)
    assert [t for t, _ in unlisted] == ["test_pass3d"]


def test_a_crashed_run_qa_fails_beside_a_known_failure(gate, monkeypatch, tmp_path):
    _stata_tree(tmp_path, ALL_SUITES, f"SYNC-02\t{SYNC02_MSG}\n")
    res = _stata_step(gate, monkeypatch, tmp_path, rc=124)
    _, unlisted, _ = gate.compare(res.failures, SYNC02_KNOWN)
    assert [t for t, _ in unlisted] == ["run_qa"]


def test_the_required_stata_suites_come_from_run_qa(gate):
    suites = gate.stata_required_suites()
    assert suites[0] == "pyvalidators" and "run_tests" in suites and "test_pass3d" in suites


def test_frozen_names_each_problem(gate, monkeypatch, tmp_path):
    """D7 (#234): one failure per tree that moved from its vintage."""
    log = tmp_path / "frozen.log"
    text = ("PROBLEM: r: dataflows/CME.yaml changed since the freeze (hash differs from _frozen.yaml)\n"
            "PROBLEM: stata: no _frozen.yaml in stata/src/_\nfrozen: FAIL (2 problems)\n")
    monkeypatch.setattr(gate, "run", _fake_run(1, lambda: log.write_text(text)))
    ctx = gate.Ctx(out=tmp_path, python="py", rscript="", r_libs="", stata="", base="", stata_timeout=1)
    res = gate.step_frozen(ctx)
    assert res.failures == [
        ("frozen::r", "dataflows/CME.yaml changed since the freeze (hash differs from _frozen.yaml)"),
        ("frozen::stata", "no _frozen.yaml in stata/src/_")]


@pytest.mark.parametrize("rc, text, failed", [
    (0, "frozen: PASS (0 problems)\n", False),
    (1, "Traceback (most recent call last):\n", True),   # crashed: no PROBLEM line, still a failure
])
def test_frozen_passes_only_on_a_clean_check(gate, monkeypatch, tmp_path, rc, text, failed):
    log = tmp_path / "frozen.log"
    monkeypatch.setattr(gate, "run", _fake_run(rc, lambda: log.write_text(text)))
    ctx = gate.Ctx(out=tmp_path, python="py", rscript="", r_libs="", stata="", base="", stata_timeout=1)
    assert bool(gate.step_frozen(ctx).failures) is failed


def test_the_frozen_step_is_offline(gate):
    assert ("frozen", False) in [(s[0], s[1]) for s in gate.STEPS]
