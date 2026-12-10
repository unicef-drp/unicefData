"""scripts/freeze_metadata.py: one vintage of root metadata/ frozen into the
shipped trees, and the gate check that they still match it (D7, #234).

Offline, on a small repository laid out in a temporary folder.
"""
import importlib.util
import sys
from pathlib import Path

import pytest

REPO_ROOT = Path(__file__).resolve().parents[2]
SCRIPT = REPO_ROOT / "scripts" / "freeze_metadata.py"


@pytest.fixture
def fm(tmp_path, monkeypatch):
    spec = importlib.util.spec_from_file_location("freeze_metadata_under_test", SCRIPT)
    mod = importlib.util.module_from_spec(spec)
    sys.modules[spec.name] = mod
    spec.loader.exec_module(mod)
    monkeypatch.setattr(mod, "ROOT", tmp_path)
    live = tmp_path / "metadata" / "current"
    (live / "dataflows").mkdir(parents=True)
    (live / "_unicefdata_codelists.yaml").write_bytes(b"codelists: {}\n")
    (live / "dataflows" / "CME.yaml").write_bytes(b"id: CME\n")
    (live / "_unicefdata_rdm_sync_report.yaml").write_bytes(b"report: 1\n")  # not shipped
    for tree in mod.COPY_TREES.values():
        (tmp_path / tree).mkdir(parents=True)
    (tmp_path / mod.STATA_TREE).mkdir(parents=True)
    # Stata's build has its own tests; here only the copied trees are frozen.
    monkeypatch.setattr(mod, "freeze_stata", lambda vintage, date: None, raising=False)
    monkeypatch.setattr(mod, "check_stata", lambda: [], raising=False)
    return mod


def _tree(fm, lang):
    return fm.ROOT / fm.COPY_TREES[lang]


def test_freeze_copies_the_vintage_into_each_tree(fm):
    fm.freeze("2026-12-06")
    vintage = fm.ROOT / "metadata" / "vintages" / "2026-12-06"
    assert fm.files_under(vintage) == fm.files_under(fm.ROOT / "metadata" / "current")
    for lang in fm.COPY_TREES:
        tree = _tree(fm, lang)
        assert fm.files_under(tree) == ["_frozen.yaml", "_unicefdata_codelists.yaml", "dataflows/CME.yaml"]
        assert (tree / "dataflows" / "CME.yaml").read_bytes() == b"id: CME\n"
        marker = fm.read_marker(tree)
        assert marker["frozen_from"] == "2026-12-06"
        assert marker["vintage"] == "metadata/vintages/2026-12-06"
        assert marker["files"]["dataflows/CME.yaml"] == fm.sha256(tree / "dataflows" / "CME.yaml")
        assert b"\r" not in (tree / "_frozen.yaml").read_bytes()


def test_freeze_removes_files_the_vintage_does_not_hold(fm):
    stale = _tree(fm, "r") / "dataflows" / "GONE.yaml"
    stale.parent.mkdir(parents=True)
    stale.write_bytes(b"id: GONE\n")
    fm.freeze("2026-12-06")
    assert not stale.exists()


def test_freeze_twice_gives_the_same_bytes(fm):
    fm.freeze("2026-12-06")
    first = {p: (_tree(fm, "python") / p).read_bytes() for p in fm.files_under(_tree(fm, "python"))}
    fm.freeze("2026-12-06")
    second = {p: (_tree(fm, "python") / p).read_bytes() for p in fm.files_under(_tree(fm, "python"))}
    assert first == second


def test_a_vintage_is_never_rewritten(fm, capsys):
    """Root moved on after the freeze: freezing the same date again uses the
    vintage as it is, and writes the trees from it, not from root (the review
    of #374: re-freezing Stata from its vintage was refused)."""
    fm.freeze("2026-12-06")
    (fm.ROOT / "metadata" / "current" / "dataflows" / "CME.yaml").write_bytes(b"id: CME\nname: new\n")
    fm.freeze("2026-12-06", ("r",))
    vintage = fm.ROOT / "metadata" / "vintages" / "2026-12-06"
    assert (vintage / "dataflows" / "CME.yaml").read_bytes() == b"id: CME\n"
    assert (_tree(fm, "r") / "dataflows" / "CME.yaml").read_bytes() == b"id: CME\n"
    assert "has moved on and is not used" in capsys.readouterr().out
    assert fm.check() == 0


def test_a_metadata_sync_vintage_is_refused(fm):
    """MetadataSync's own vintages (five files and a summary) would empty the
    trees; a freeze refuses them, and leaves the trees alone."""
    old = fm.ROOT / "metadata" / "vintages" / "2026-01-21"
    old.mkdir(parents=True)
    (old / "_unicefdata_codelists.yaml").write_bytes(b"codelists: {}\n")
    (old / "summary.yaml").write_bytes(b"vintage: 2026-01-21\n")
    fm.freeze("2026-12-06")
    with pytest.raises(SystemExit, match="not written by a freeze"):
        fm.freeze("2026-01-21")
    assert fm.read_marker(_tree(fm, "python"))["frozen_from"] == "2026-12-06"


@pytest.mark.parametrize("date", ["latest", "2026-13-45", "2026-02-30"])
def test_the_date_is_checked(fm, date):
    with pytest.raises(SystemExit, match="YYYY-MM-DD"):
        fm.freeze(date)


def test_a_root_file_with_cr_line_ends_is_refused(fm):
    """Frozen with CR, the hashes would not survive .gitattributes' LF on commit."""
    (fm.ROOT / "metadata" / "current" / "_unicefdata_codelists.yaml").write_bytes(b"codelists: {}\r\n")
    with pytest.raises(SystemExit, match="CR line ends"):
        fm.freeze("2026-12-06")
    assert not (fm.ROOT / "metadata" / "vintages" / "2026-12-06").exists()


def test_check_fails_on_a_marker_without_its_date(fm, capsys):
    fm.freeze("2026-12-06")
    tree = _tree(fm, "python")
    text = (tree / "_frozen.yaml").read_text(encoding="utf-8")
    (tree / "_frozen.yaml").write_text(text.replace("frozen_from: '2026-12-06'", "frozen_from: ''"),
                                       encoding="utf-8", newline="\n")
    assert fm.check() == 1
    assert "has no frozen_from date" in capsys.readouterr().out


def test_check_passes_after_a_freeze(fm, capsys):
    fm.freeze("2026-12-06")
    assert fm.check() == 0
    assert "frozen: PASS" in capsys.readouterr().out


@pytest.mark.parametrize("damage, message", [
    (lambda t: (t / "dataflows" / "CME.yaml").write_bytes(b"id: CME\nedited: true\n"), "changed since the freeze"),
    (lambda t: (t / "dataflows" / "NEW.yaml").write_bytes(b"id: NEW\n"), "not part of the frozen vintage"),
    (lambda t: (t / "_unicefdata_codelists.yaml").unlink(), "listed in _frozen.yaml but missing"),
    (lambda t: (t / "_frozen.yaml").unlink(), "no _frozen.yaml"),
])
def test_check_names_what_moved(fm, capsys, damage, message):
    fm.freeze("2026-12-06")
    damage(_tree(fm, "r"))
    assert fm.check() == 1
    out = capsys.readouterr().out
    assert f"PROBLEM: r: " in out and message in out
    assert "PROBLEM: python" not in out


def test_check_fails_when_the_vintage_is_gone(fm, capsys):
    import shutil
    fm.freeze("2026-12-06")
    shutil.rmtree(fm.ROOT / "metadata" / "vintages" / "2026-12-06")
    assert fm.check() == 1
    assert "which does not exist" in capsys.readouterr().out


def test_check_fails_when_tree_and_marker_both_moved(fm, capsys):
    """A hand edit that also updates the marker's hash still differs from the vintage."""
    fm.freeze("2026-12-06")
    tree = _tree(fm, "python")
    (tree / "dataflows" / "CME.yaml").write_bytes(b"id: CME\nedited: true\n")
    marker = (tree / "_frozen.yaml").read_text(encoding="utf-8")
    old = fm.read_marker(tree)["files"]["dataflows/CME.yaml"]
    (tree / "_frozen.yaml").write_text(marker.replace(old, fm.sha256(tree / "dataflows" / "CME.yaml")),
                                       encoding="utf-8", newline="\n")
    assert fm.check() == 1
    assert "differs from metadata/vintages/2026-12-06/dataflows/CME.yaml" in capsys.readouterr().out


# ---------------------------------------------------------------------------
# Stata's tree, built from the repository's own root metadata/current
# ---------------------------------------------------------------------------

@pytest.fixture(scope="module")
def built():
    spec = importlib.util.spec_from_file_location("freeze_metadata_stata", SCRIPT)
    mod = importlib.util.module_from_spec(spec)
    sys.modules[spec.name] = mod
    spec.loader.exec_module(mod)
    live = REPO_ROOT / "metadata" / "current"
    if not (live / "dataflows").is_dir():
        pytest.skip("not a repository checkout")
    return mod, mod.build_stata(live, "2026-12-06")


def test_stata_schemas_have_no_values_and_no_blank_line(built):
    """__unicef_get_indicator_filters stops reading at a blank line."""
    _, files = built
    schemas = {k: v for k, v in files.items() if k.startswith("_dataflows/")}
    assert len(schemas) == len(list((REPO_ROOT / "metadata/current/dataflows").glob("*.yaml")))
    for name, data in schemas.items():
        text = data.decode("utf-8")
        assert "values:" not in text and "\n\n" not in text and "\r" not in text, name


def test_stata_schemas_keep_python_s_dimensions(built):
    import yaml
    _, files = built
    for path in sorted((REPO_ROOT / "metadata/current/dataflows").glob("*.yaml")):
        py = yaml.safe_load(path.read_text(encoding="utf-8"))
        st = yaml.safe_load(files[f"_dataflows/{path.name}"])
        assert [(d["id"], d["position"]) for d in st["dimensions"]] == \
               [(d["id"], d["position"]) for d in py["dimensions"]], path.name
        assert st["name"] == py["name"] and st["version"] == py["version"]


def test_stata_lists_have_python_s_content(built):
    import yaml
    _, files = built
    live = REPO_ROOT / "metadata" / "current"
    py = yaml.safe_load((live / "_unicefdata_dataflows.yaml").read_text(encoding="utf-8"))["dataflows"]
    st = yaml.safe_load(files["_unicefdata_dataflows.yaml"])["dataflows"]
    assert {k: (v["name"], v["version"]) for k, v in st.items()} == \
           {k: (v["name"], v["version"]) for k, v in py.items()}
    py_r = yaml.safe_load((live / "_unicefdata_regions.yaml").read_text(encoding="utf-8"))["regions"]
    assert yaml.safe_load(files["_unicefdata_regions.yaml"])["regions"] == py_r


def test_stata_history_carries_the_vintage_date_quoted(built):
    """unicefdata_sync's age warning matches vintage_date: 'YYYY-MM-DD'."""
    _, files = built
    assert "- vintage_date: '2026-12-06'\n" in files["_unicefdata_sync_history.yaml"].decode("utf-8")


def test_stata_copies_are_the_vintage_s_bytes(built):
    mod, files = built
    for name in mod.STATA_COPY:
        assert files[name] == (REPO_ROOT / "metadata" / "current" / name).read_bytes(), name


def test_the_setup_list_is_checked(fm, tmp_path):
    tree = tmp_path / fm.STATA_TREE
    (tree / "_dataflows").mkdir(parents=True)
    for df in ("CME", "MG_FLOW"):
        (tree / "_dataflows" / f"{df}.yaml").write_text("id: x\n", encoding="utf-8")
    (tmp_path / fm.STATA_SETUP).write_text(
        'local dataflows "CME"\nlocal dataflows "`dataflows\' NUTRITION"\n', encoding="utf-8")
    problems = fm.check_setup_list(tree)
    assert any("does not install ['MG_FLOW']" in p for p in problems)
    assert any("lacks: ['NUTRITION']" in p for p in problems)


def test_freeze_then_check_on_the_real_tree(tmp_path, monkeypatch, capsys):
    """The whole freeze on a copy of root metadata/current, then a hand edit
    of a Stata schema that the check must name."""
    import shutil
    live = REPO_ROOT / "metadata" / "current"
    if not (live / "dataflows").is_dir():
        pytest.skip("not a repository checkout")
    spec = importlib.util.spec_from_file_location("freeze_metadata_e2e", SCRIPT)
    mod = importlib.util.module_from_spec(spec)
    sys.modules[spec.name] = mod
    spec.loader.exec_module(mod)
    monkeypatch.setattr(mod, "ROOT", tmp_path)
    shutil.copytree(live, tmp_path / "metadata" / "current")
    for tree in list(mod.COPY_TREES.values()) + [mod.STATA_TREE]:
        (tmp_path / tree).mkdir(parents=True, exist_ok=True)
    shutil.copyfile(REPO_ROOT / mod.STATA_SETUP, tmp_path / mod.STATA_SETUP)
    (tmp_path / mod.STATA_TREE / "_retired_dataflows.yaml").write_text("retired: []\n", encoding="utf-8")

    mod.freeze("2026-12-06")
    assert mod.check() == 0
    assert (tmp_path / mod.STATA_TREE / "_retired_dataflows.yaml").read_text(encoding="utf-8") == "retired: []\n"
    cme = tmp_path / mod.STATA_TREE / "_dataflows" / "CME.yaml"
    cme.write_bytes(cme.read_bytes().replace(b"position: 2", b"position: 3", 1))
    capsys.readouterr()
    assert mod.check() == 1
    out = capsys.readouterr().out
    assert "PROBLEM: stata: _dataflows/CME.yaml changed since the freeze" in out
    assert "PROBLEM: stata: _dataflows/CME.yaml differs from what the build makes" in out


def test_a_release_freezes_only_its_own_trees(fm):
    """The languages release at different times (D7): R keeps its vintage."""
    fm.freeze("2026-12-06")
    (fm.ROOT / "metadata" / "current" / "dataflows" / "CME.yaml").write_bytes(b"id: CME\nname: new\n")
    fm.freeze("2027-02-01", ("python",))
    assert fm.read_marker(_tree(fm, "python"))["frozen_from"] == "2027-02-01"
    assert fm.read_marker(_tree(fm, "r"))["frozen_from"] == "2026-12-06"
    assert (_tree(fm, "r") / "dataflows" / "CME.yaml").read_bytes() == b"id: CME\n"
    assert fm.check() == 0


def test_an_unknown_tree_is_refused(fm):
    with pytest.raises(SystemExit, match="trees are python, r, stata"):
        fm.freeze("2026-12-06", ("julia",))
