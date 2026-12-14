"""scripts/package_stats.py: the Stata version it reports is SSC's, not the repository's.

Offline: SSC's files are stubbed. Until 14 Dec 2026 the script read the
repository's stata/src/unicefdata.pkg and reported the development version
(3.1.0) under "SSC", while SSC distributed 2.3.1.
"""
import importlib.util
from pathlib import Path

import pytest

REPO_ROOT = Path(__file__).resolve().parents[2]
SCRIPT = REPO_ROOT / "scripts" / "package_stats.py"

# The first lines of the files SSC served on 14 Dec 2026
SSC_ADO = "*! v 2.3.1  22Feb2026               by Joao Pedro Azevedo (UNICEF)\n* ====\n"
SSC_PKG = (
    "d 'UNICEFDATA': module to download indicators from UNICEF Data Warehouse\n"
    "d\n"
    "d Distribution-Date: 20260223\n"
    "f unicefdata.ado\n"
)


@pytest.fixture(scope="module")
def stats():
    pytest.importorskip("requests")
    spec = importlib.util.spec_from_file_location("unicefdata_package_stats", SCRIPT)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


@pytest.mark.parametrize("text, expected", [
    (SSC_ADO, "2.3.1"),
    ("*! version 3.0.0  10Dec2026\n", "3.0.0"),
    ("*!v3.1\n", "3.1"),
    ("* no header\nprogram define x\n", None),
    ("*! a header without a version\n*! v 9.9.9\n", None),  # only the first *! line counts
    ("", None),
    (None, None),
])
def test_parse_ado_version(stats, text, expected):
    assert stats.parse_ado_version(text) == expected


@pytest.mark.parametrize("text, expected", [
    (SSC_PKG, "2026-02-23"),
    ("d distribution-date: 20251130\n", "2025-11-30"),
    ("d 'X': module\nf x.ado\n", None),
    (None, None),
])
def test_parse_distribution_date(stats, text, expected):
    assert stats.parse_distribution_date(text) == expected


def test_fetch_ssc_version_reads_ssc_files(stats):
    asked = []

    def get_text(url):
        asked.append(url)
        return {"ado": SSC_ADO, "pkg": SSC_PKG}[url.rsplit(".", 1)[1]]

    assert stats.fetch_ssc_version("UNICEFDATA", get_text=get_text) == ("2.3.1", "2026-02-23")
    assert asked == [
        "http://fmwww.bc.edu/repec/bocode/u/unicefdata.ado",
        "http://fmwww.bc.edu/repec/bocode/u/unicefdata.pkg",
    ]


def test_fetch_ssc_version_unreadable_is_unknown_not_the_repo_version(stats):
    # SSC down: "unknown", never the repository's own (development) version
    assert stats.fetch_ssc_version("UNICEFDATA", get_text=lambda url: None) == ("unknown", None)


def test_report_shows_ssc_version_and_date(stats):
    cran = {"package": "unicefData", "version": "2.3.0"}
    pypi = {"package": "unicefdata", "version": "3.1.0"}
    # fetch_ssc_stats always sets a note; the report prints it
    ssc = {"package": "UNICEFDATA", "version": "2.3.1", "distribution_date": "2026-02-23",
           "note": "Monthly hits from RePEc SSC archive."}
    report = stats.generate_report(cran, pypi, ssc)
    assert "| Stata | UNICEFDATA | 2.3.1 (2026-02-23) | SSC |" in report
    del ssc["distribution_date"]
    assert "| Stata | UNICEFDATA | 2.3.1 | SSC |" in stats.generate_report(cran, pypi, ssc)
