"""
An automatic indicator-registry refresh no longer rewrites the installed package (no network).

The bundled unicef_indicators_metadata.yaml is older than CACHE_MAX_AGE_DAYS soon
after a release, so the first data call on a fresh install refreshed it from the
API and wrote the result back into unicefdata/metadata/current/ - inside
site-packages, or into a source checkout (seen on 2 Dec 2026: every run of the
MCP benchmark's client check left the checkout's metadata modified, 793 -> 821
indicators). Automatic refreshes now go to the per-user cache. The explicit
refresh_indicator_cache() (run_sync.py) writes root metadata/current/ in a
checkout (D7: the package's tree is frozen), and the bundled file otherwise.
"""

import yaml

from unicefdata import indicator_registry as reg


def _write(path, n, when):
    path.parent.mkdir(parents=True, exist_ok=True)
    data = {"metadata": {"last_updated": when, "indicator_count": n},
            "indicators": {f"IND_{i}": {"code": f"IND_{i}", "name": f"Indicator {i}"} for i in range(n)}}
    path.write_text(yaml.safe_dump(data), encoding="utf-8")


def _setup(tmp_path, monkeypatch, fetch):
    bundled = tmp_path / "pkg" / "metadata" / "current" / reg.CACHE_FILENAME
    user = tmp_path / "home" / ".unicef_data" / "python" / "metadata" / "current" / reg.CACHE_FILENAME
    _write(bundled, 1, "2026-01-01T00:00:00")
    monkeypatch.setattr(reg, "_get_cache_path", lambda: bundled)
    monkeypatch.setattr(reg, "_user_cache_path", lambda: user)
    monkeypatch.setattr(reg, "_canonical_metadata_dir", lambda: None)
    monkeypatch.setattr(reg, "_fetch_codelist", fetch)
    monkeypatch.setattr(reg, "_indicator_cache", None)
    monkeypatch.setattr(reg, "_cache_loaded", False)
    return bundled, user


def test_stale_bundled_file_refreshes_into_the_user_cache(tmp_path, monkeypatch):
    fresh = {f"NEW_{i}": {"code": f"NEW_{i}"} for i in range(3)}
    bundled, user = _setup(tmp_path, monkeypatch, lambda: (fresh, None))
    before = bundled.read_bytes()

    assert len(reg._ensure_cache_loaded()) == 3
    assert bundled.read_bytes() == before, "the bundled file must not change"
    assert user.exists()

    # The next session loads the newer user copy without fetching again.
    def no_network():
        raise AssertionError("should not fetch: the user cache is fresh")
    monkeypatch.setattr(reg, "_fetch_codelist", no_network)
    monkeypatch.setattr(reg, "_indicator_cache", None)
    monkeypatch.setattr(reg, "_cache_loaded", False)
    assert set(reg._ensure_cache_loaded()) == set(fresh)


def test_explicit_refresh_in_a_checkout_writes_root_not_the_frozen_tree(tmp_path, monkeypatch):
    """D7 (#234): in a checkout the package's tree is frozen from a vintage of
    root; refresh_indicator_cache() (run_sync step 2) writes root metadata/current/,
    never the package's tree (the review of #374)."""
    fresh = {f"NEW_{i}": {"code": f"NEW_{i}"} for i in range(2)}
    bundled, user = _setup(tmp_path, monkeypatch, lambda: (fresh, None))
    root = tmp_path / "repo" / "metadata" / "current"
    root.mkdir(parents=True)
    monkeypatch.setattr(reg, "_canonical_metadata_dir", lambda: root)
    monkeypatch.delenv("UNICEF_DATA_HOME_PY", raising=False)
    monkeypatch.delenv("UNICEF_DATA_HOME", raising=False)
    before = bundled.read_bytes()

    assert reg.refresh_indicator_cache() == 2
    written = yaml.safe_load((root / reg.CACHE_FILENAME).read_text(encoding="utf-8"))
    assert written["metadata"]["indicator_count"] == 2
    assert bundled.read_bytes() == before, "the frozen package file must not change"
    assert not user.exists()


def test_explicit_refresh_still_updates_the_bundled_file(tmp_path, monkeypatch):
    fresh = {f"NEW_{i}": {"code": f"NEW_{i}"} for i in range(2)}
    bundled, user = _setup(tmp_path, monkeypatch, lambda: (fresh, None))

    assert reg.refresh_indicator_cache() == 2
    assert yaml.safe_load(bundled.read_text(encoding="utf-8"))["metadata"]["indicator_count"] == 2
    assert not user.exists()
