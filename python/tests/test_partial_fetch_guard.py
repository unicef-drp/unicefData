"""Run the partial-fetch guard's bash self-test under pytest.

The guard (.github/scripts/partial_fetch_guard.sh) is what lets the weekly
metadata refresh commit a partial fetch. Its behaviour is pinned by fixtures
and two lints on the real record; running them here means a guard, fixture or
record edit is exercised on the PR, not first inside the refresh job.
"""
import shutil
import subprocess
from pathlib import Path

import pytest

REPO_ROOT = Path(__file__).resolve().parents[2]
SELFTEST = REPO_ROOT / ".github" / "scripts" / "partial_fetch_guard_selftest.sh"


def _working_bash():
    exe = shutil.which("bash")
    if exe is None:
        return None
    try:
        probe = subprocess.run([exe, "-c", "echo ok"], capture_output=True, text=True, timeout=60)
    except (OSError, subprocess.TimeoutExpired):
        return None
    return exe if probe.returncode == 0 and probe.stdout.strip() == "ok" else None


def test_partial_fetch_guard_selftest():
    exe = _working_bash()
    if exe is None:
        pytest.skip("no working bash on PATH (Windows without Git Bash); the ubuntu leg is the one that counts")
    result = subprocess.run([exe, str(SELFTEST)], cwd=str(REPO_ROOT), capture_output=True, text=True, timeout=600)
    assert result.returncode == 0, result.stdout + result.stderr
