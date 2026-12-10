"""The RDM and CRM refreshes write root metadata/current only (D7, #234).

The packages' trees are frozen from a vintage of root at a release
(scripts/freeze_metadata.py). Until D7 both clients mirrored their stores into
all four trees, so the shipped trees changed between releases. Offline: the
repository root is a temporary folder.
"""
from pathlib import Path

import pytest

import unicefdata.crm_client as crm
import unicefdata.rdm_client as rdm


@pytest.fixture
def repo(tmp_path):
    for tree in ("metadata/current", "python/unicefdata/metadata/current",
                 "r/inst/metadata/current", "stata/src/_"):
        (tmp_path / tree).mkdir(parents=True)
    return tmp_path


def _package_trees(repo):
    return [repo / "python/unicefdata/metadata/current", repo / "r/inst/metadata/current",
            repo / "stata/src/_", Path(crm.__file__).resolve().parent / "metadata" / "current"]


def test_crm_mirror_writes_root_only(repo, monkeypatch):
    monkeypatch.setattr(crm, "_repo_root", lambda: repo)
    elsewhere = repo / "out"
    elsewhere.mkdir()
    source = elsewhere / crm.FILE_COUNTRY_AGGREGATES
    source.write_text("aggregates: {}\n", encoding="utf-8")
    mirrored = crm.mirror_country_aggregates(source)
    assert mirrored == [repo / "metadata" / "current" / crm.FILE_COUNTRY_AGGREGATES]
    for tree in _package_trees(repo)[:3]:
        assert not (tree / crm.FILE_COUNTRY_AGGREGATES).exists()


def test_crm_store_in_root_is_not_copied_anywhere(repo, monkeypatch):
    monkeypatch.setattr(crm, "_repo_root", lambda: repo)
    source = repo / "metadata" / "current" / crm.FILE_COUNTRY_AGGREGATES
    source.write_text("aggregates: {}\n", encoding="utf-8")
    assert crm.mirror_country_aggregates(source) == []


def test_crm_without_a_checkout_writes_the_user_cache(monkeypatch, tmp_path):
    monkeypatch.setattr(crm, "_repo_root", lambda: None)
    monkeypatch.setenv("UNICEF_METADATA_HOME", str(tmp_path / "home"))
    assert crm._default_output_dir() == tmp_path / "home" / "current"


def test_rdm_mirror_writes_root_only(repo, monkeypatch):
    monkeypatch.setattr(rdm, "_repo_root", lambda: repo)
    elsewhere = repo / "out"
    elsewhere.mkdir()
    sources = []
    for name in ("_unicefdata_indicators.yaml", "_unicefdata_indicator_details.yaml"):
        (elsewhere / name).write_text("x: 1\n", encoding="utf-8")
        sources.append(elsewhere / name)
    mirrored = rdm._mirror_to_package(sources)
    assert sorted(mirrored) == sorted(repo / "metadata" / "current" / s.name for s in sources)
    for tree in _package_trees(repo)[:3]:
        assert not any(tree.iterdir())


def test_schema_sync_default_is_root_in_a_checkout(repo, monkeypatch):
    """run_sync step 1: sync_dataflow_schemas() with no output_dir writes root
    metadata/current/ in a checkout, not a package tree (the review of #374)."""
    import unicefdata.schema_sync as ss
    monkeypatch.setattr(ss, "PACKAGE_DIR", str(repo / "python"))
    monkeypatch.setattr(ss, "METADATA_DIR", str(repo / "python" / "metadata" / "current"))
    assert Path(ss.default_sync_dir()) == repo / "metadata" / "current"


def test_schema_sync_default_without_a_checkout_is_unchanged(tmp_path, monkeypatch):
    import unicefdata.schema_sync as ss
    pkg = tmp_path / "site-packages"
    monkeypatch.setattr(ss, "PACKAGE_DIR", str(pkg))
    monkeypatch.setattr(ss, "METADATA_DIR", str(pkg / "metadata" / "current"))
    assert ss.default_sync_dir() == str(pkg / "metadata" / "current")
