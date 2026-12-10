"""
unicefData() must not write into the caller's working directory (dev #233).

The automatic metadata sync used to default to ``Path.cwd() / "metadata"``, so
every call made from a project folder left a ``metadata/`` tree there, and a call
from the repository root could overwrite the shipped metadata. The default is now
the per-user cache, ``~/.unicef_data/python/metadata``, the root that
``indicator_registry.py`` and ``flows.py`` already use; ``UNICEF_METADATA_HOME``
still overrides it.

These tests make a real ``unicefData()`` call with the HTTP layer mocked
(``responses``), from an empty temporary working directory, with the home
directory redirected to a second temporary directory, so nothing touches the
real home or the repository. ``MetadataSync.sync_all`` is replaced by a stand-in
that records where it was asked to write and writes one file there, so the test
needs no network and can see where the sync's files would land.
"""

from pathlib import Path

import pytest
import responses

from unicefdata import unicefData
from unicefdata.metadata import MetadataSync


@pytest.fixture
def sandbox(tmp_path, monkeypatch):
    """An empty working directory and a fake home; UNICEF_METADATA_HOME unset."""
    cwd = tmp_path / "project"
    home = tmp_path / "home"
    cwd.mkdir()
    home.mkdir()
    monkeypatch.chdir(cwd)
    # The session fixture in conftest.py sets UNICEF_METADATA_HOME; this test is
    # about the default, so it must be unset here.
    monkeypatch.delenv("UNICEF_METADATA_HOME", raising=False)
    monkeypatch.setattr(Path, "home", classmethod(lambda cls: home))
    monkeypatch.setenv("HOME", str(home))
    monkeypatch.setenv("USERPROFILE", str(home))

    synced_to = []

    def fake_sync_all(self, verbose=True, create_vintage=True):
        synced_to.append(self.cache_dir)
        (self.current_dir / MetadataSync.FILE_DATAFLOWS).write_text(
            "dataflows: {}\n", encoding="utf-8")
        return {}

    monkeypatch.setattr(MetadataSync, "sync_all", fake_sync_all)
    return cwd, home, synced_to


def _user_cache(home: Path) -> Path:
    return home / ".unicef_data" / "python" / "metadata"


def test_default_cache_dir_is_the_user_cache(sandbox):
    cwd, home, _ = sandbox
    sync = MetadataSync()
    assert sync.cache_dir == _user_cache(home)
    assert sync.current_dir.is_dir()
    assert sync.vintages_dir.is_dir()
    assert list(cwd.iterdir()) == []


def test_env_override_still_wins(sandbox, tmp_path, monkeypatch):
    cwd, _, _ = sandbox
    chosen = tmp_path / "chosen"
    monkeypatch.setenv("UNICEF_METADATA_HOME", str(chosen))
    assert MetadataSync().cache_dir == chosen
    assert list(cwd.iterdir()) == []


def test_explicit_cache_dir_is_honoured(sandbox, tmp_path):
    cwd, _, _ = sandbox
    chosen = tmp_path / "explicit"
    assert MetadataSync(cache_dir=str(chosen)).cache_dir == chosen
    assert list(cwd.iterdir()) == []


@responses.activate
def test_unicefdata_writes_nothing_in_the_working_directory(
        sandbox, mock_pipeline_endpoints):
    cwd, home, synced_to = sandbox
    mock_pipeline_endpoints()

    df = unicefData(indicator="CME_MRY0T4", countries=["ALB"], year="2020:2022")

    assert len(df) > 0
    # The sync ran (no history in the fresh home), and it wrote to the user cache.
    assert synced_to == [_user_cache(home)]
    assert (_user_cache(home) / "current" / MetadataSync.FILE_DATAFLOWS).is_file()
    # Nothing at all was created in the working directory.
    assert list(cwd.iterdir()) == []
