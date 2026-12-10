"""Render the Python examples to Markdown pages.

    python render.py            # every NN_name.py in this folder
    python render.py 03 08      # only the examples whose number is given

Each script is run cell by cell (cells start with ``# %%``) in one namespace,
with this folder as the working directory. The page ``output/NN_name.md``
shows each prose cell as Markdown and each code cell as a ``python`` block
followed by what it printed (stdout and stderr) in a ``text`` block. A cell
that raises shows its traceback; the renderer then exits with status 1 once
every page is written.

Before running, the renderer puts this repository's ``python/`` folder first
on ``sys.path``, sets ``MPLBACKEND=Agg`` and points ``UNICEF_METADATA_HOME`` at
a folder outside the repository, so nothing is synced into the repository
(dev #233).
"""
import contextlib
import io
import os
import platform
import re
import sys
import tempfile
import traceback
from pathlib import Path

HERE = Path(__file__).resolve().parent
REPO_ROOT = HERE.parents[1]
OUTPUT = HERE / "output"
SCRIPT_NAME = re.compile(r"^(\d\d)_[A-Za-z0-9_]+\.py$")

sys.path.insert(0, str(HERE))
import _nav  # noqa: E402  (navigation lines shared with the Stata renderer)


def setup_environment():
    """Package path, plotting backend and metadata home; returns the home."""
    for p in (str(HERE), str(REPO_ROOT / "python")):
        if p in sys.path:
            sys.path.remove(p)
        sys.path.insert(0, p)
    os.environ["MPLBACKEND"] = "Agg"
    home = Path(tempfile.gettempdir()) / "unicefdata-examples-metadata"
    home = home.resolve()
    if REPO_ROOT in home.parents:
        raise SystemExit(f"UNICEF_METADATA_HOME {home} is inside the repository")
    os.environ["UNICEF_METADATA_HOME"] = str(home)
    os.chdir(HERE)
    return home


def parse_cells(text):
    """Split a script into cells: a list of (kind, first_line, lines)."""
    cells = []
    kind, start, lines = "code", 1, []
    for number, line in enumerate(text.splitlines(), start=1):
        if line.startswith("# %%"):
            cells.append((kind, start, lines))
            kind = "markdown" if "[markdown]" in line else "code"
            start, lines = number + 1, []
        else:
            lines.append(line)
    cells.append((kind, start, lines))
    out = []
    for kind, start, lines in cells:
        if kind == "markdown":
            lines = [re.sub(r"^# ?", "", ln) if ln.startswith("#") else ln for ln in lines]
        while lines and not lines[0].strip():
            lines, start = lines[1:], start + 1
        while lines and not lines[-1].strip():
            lines = lines[:-1]
        if lines:
            out.append((kind, start, lines))
    return out


def fence(text):
    """A code fence longer than any run of backticks in the text."""
    longest = max((len(m) for m in re.findall(r"`+", text)), default=0)
    return "`" * max(3, longest + 1)


class Cleaner:
    """Replace local paths in the output with neutral names."""

    def __init__(self, home):
        places = [
            (home, "<UNICEF_METADATA_HOME>"),
            (Path(os.environ["UNICEF_METADATA_HOME"]), "<UNICEF_METADATA_HOME>"),
            (REPO_ROOT, "<repo>"),
            (Path(sys.prefix), "<python>"),
            (Path(sys.base_prefix), "<python>"),
        ]
        self.pairs = []
        for path, name in places:
            for p in {path, path.resolve()}:
                for form in {str(p), p.as_posix()}:
                    self.pairs.append((form, name))
        # Longest first, so a folder inside another is replaced first.
        self.pairs.sort(key=lambda pair: len(pair[0]), reverse=True)

    def __call__(self, text):
        for old, new in self.pairs:
            text = text.replace(old, new)
        return text


def run_cell(source, filename, first_line, namespace):
    """Run one code cell; return (output, failed)."""
    buffer = io.StringIO()
    failed = False
    code_text = "\n" * (first_line - 1) + source
    with contextlib.redirect_stdout(buffer), contextlib.redirect_stderr(buffer):
        try:
            exec(compile(code_text, filename, "exec"), namespace)
        except (Exception, SystemExit):
            failed = True
            etype, value, tb = sys.exc_info()
            # Drop the renderer's own frame from the traceback.
            tb = tb.tb_next if tb is not None and tb.tb_next is not None else tb
            buffer.write("".join(traceback.format_exception(etype, value, tb)))
    return buffer.getvalue(), failed


def render(script, header, clean):
    """Run one script and write its page; return True if a cell failed."""
    stem = script.stem
    cells = parse_cells(script.read_text(encoding="utf-8"))
    namespace = {"__name__": "__main__"}
    parts, any_failed, header_done = [], False, False
    for kind, first_line, lines in cells:
        if kind == "markdown":
            parts.append("\n".join(lines))
            if not header_done:
                parts.append(header(stem))
                header_done = True
            continue
        if not header_done:
            parts.append(f"# {stem}")
            parts.append(header(stem))
            header_done = True
        source = "\n".join(lines)
        output, failed = run_cell(source, script.name, first_line, namespace)
        any_failed |= failed
        parts.append(f"```python\n{source}\n```")
        output = clean(output).rstrip()
        if output:
            f = fence(output)
            parts.append(f"{f}text\n{output}\n{f}")
    if "matplotlib.pyplot" in sys.modules:
        sys.modules["matplotlib.pyplot"].close("all")
    OUTPUT.mkdir(exist_ok=True)
    page = OUTPUT / f"{stem}.md"
    stems = sorted(q.stem for q in HERE.glob("*.py") if SCRIPT_NAME.match(q.name))
    parts.append(_nav.bottom(stem, stems))
    # open(), not write_text(newline=): the package supports Python 3.9
    with page.open("w", encoding="utf-8", newline="\n") as fh:
        fh.write("\n\n".join(parts) + "\n")
    status = "FAILED" if any_failed else "ok"
    print(f"{status:6} {page.relative_to(REPO_ROOT).as_posix()}", file=sys.__stdout__, flush=True)
    return any_failed


def main(argv):
    home = setup_environment()
    import unicefdata

    def header(stem):
        return (
            f"Rendered with unicefData {unicefdata.__version__}, "
            f"Python {platform.python_version()}\n\n"
            + _nav.top(stem, "python")
        )

    scripts = sorted(p for p in HERE.glob("*.py") if SCRIPT_NAME.match(p.name))
    if argv:
        wanted = {a.zfill(2) for a in argv}
        unknown = wanted - {SCRIPT_NAME.match(p.name).group(1) for p in scripts}
        if unknown:
            raise SystemExit(f"No example numbered {', '.join(sorted(unknown))}")
        scripts = [p for p in scripts if SCRIPT_NAME.match(p.name).group(1) in wanted]

    clean = Cleaner(home)
    failed = [p.name for p in scripts if render(p, header, clean)]
    if failed:
        print(f"{len(failed)} example(s) had a cell that raised: {', '.join(failed)}",
              file=sys.__stderr__)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
