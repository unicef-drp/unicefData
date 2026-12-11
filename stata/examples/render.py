"""Render the Stata examples to Markdown pages.

    python stata/examples/render.py --stata PATH [NN ...]

PATH is the Stata executable, e.g. C:/Program Files/Stata17/StataMP-64.exe.
With no NN, every example (00_*.do to 99_*.do) is rendered, one at a time.

For each example, Stata runs in batch mode (/e on Windows, -b elsewhere) from
stata/examples. A small wrapper opens output/NN_name.log, runs the example and
closes the log; log2md.py turns the log into output/NN_name.md. Stata's batch
mode exits 0 even when a do-file fails, so the wrapper writes a marker file
only after the example has finished: no marker means the example failed. The
page is written either way, so the error shows in it, and render.py exits 1
at the end if any example failed.
"""

import argparse
import os
import platform
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

HERE = Path(__file__).resolve().parent
REPO = HERE.parent.parent
OUTPUT = HERE / "output"
SANDBOX = HERE / "_plus"
EXAMPLE = re.compile(r"^(\d\d)_[A-Za-z0-9_]+\.do$")

sys.path.insert(0, str(HERE))
from log2md import convert  # noqa: E402

# Navigation lines shared with the Python renderer (python/examples/_nav.py).
sys.path.insert(0, str(REPO / "python" / "examples"))
import _nav  # noqa: E402

WRAPPER = """\
capture log close _all
set more off
set linesize 120
tempname fh
file open `fh' using "{info}", write text replace
file write `fh' "`c(stata_version)'" _n
local edition = cond(c(MP), "MP", cond(c(SE), "SE", "BE"))
file write `fh' "`edition'" _n
file close `fh'
log using "output/{stem}.log", text replace
do {stem}.do
log close
file open `fh' using "{ok}", write text replace
file write `fh' "ok" _n
file close `fh'
"""


def package_version():
    head = (REPO / "stata" / "src" / "u" / "unicefdata.ado").read_text(
        encoding="utf-8", errors="replace").splitlines()[0]
    m = re.search(r"\bv\s*(\d+(?:\.\d+)+)", head)
    return m.group(1) if m else "unknown"


def header(stem, stata_version):
    return (
        f"Rendered with unicefData {package_version()}, Stata {stata_version}\n\n"
        + _nav.top(stem, "stata")
    )


def scrub_paths(text):
    """Replace local paths (temp folder, this checkout, home) with placeholders."""
    places = [
        (tempfile.gettempdir(), "<tempdir>"),
        (os.path.realpath(tempfile.gettempdir()), "<tempdir>"),
        (str(REPO), "<repo>"),
        (str(Path.home()), "<home>"),
    ]
    for path, placeholder in places:
        for form in {path, path.replace("\\", "/"), path.replace("/", "\\")}:
            text = re.sub(re.escape(form), placeholder, text, flags=re.IGNORECASE)
    return text


def render(stata, do_file):
    stem = do_file.stem
    OUTPUT.mkdir(exist_ok=True)
    (OUTPUT / "figures").mkdir(exist_ok=True)
    log = OUTPUT / f"{stem}.log"
    page = OUTPUT / f"{stem}.md"
    if log.exists():
        log.unlink()
    # A fresh sandbox for each run: net install into a used one can fail
    # with r(602).
    def _writable(func, path, _exc):
        os.chmod(path, 0o666)
        func(path)
    if SANDBOX.exists():
        shutil.rmtree(SANDBOX, onerror=_writable)

    tmp = Path(tempfile.mkdtemp(prefix="unicefdata_render_"))
    try:
        info = tmp / "info.txt"
        ok = tmp / "ok.txt"
        wrapper = tmp / f"render_{stem}.do"
        wrapper.write_text(
            WRAPPER.format(stem=stem, info=info.as_posix(), ok=ok.as_posix()),
            encoding="utf-8")
        flag = "/e" if platform.system() == "Windows" else "-b"
        cmd = [stata, flag, "do", str(wrapper)]
        proc = subprocess.run(cmd, cwd=HERE, stdin=subprocess.DEVNULL,
                              stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        # Batch mode writes <wrapper>.log in the working directory (or next to
        # the wrapper): not part of the page.
        batch_log = ""
        for stray in (HERE / f"render_{stem}.log", tmp / f"render_{stem}.log"):
            if stray.exists():
                batch_log = stray.read_text(encoding="utf-8", errors="replace")
                stray.unlink()
        succeeded = ok.exists()
        lines = info.read_text().split() if info.exists() else []
        version = f"{lines[0]} ({lines[1]})" if len(lines) >= 2 else "unknown"
    finally:
        shutil.rmtree(tmp, ignore_errors=True)

    if log.exists():
        text = log.read_text(encoding="utf-8", errors="replace")
    else:
        text = ""
        succeeded = False
    md = convert(text, do_name=f"{stem}.do", header=header(stem, version))
    if not log.exists():
        md += "\n```text\nStata wrote no log (exit code {}).\n{}\n```\n".format(
            proc.returncode, batch_log.strip())
    errors = re.findall(r"^r\(\d+\);$", text, flags=re.M)
    if not succeeded and not errors:
        md += "\n```text\nThe example did not finish.\n```\n"
    stems = sorted(p.stem for p in HERE.glob("*.do") if EXAMPLE.match(p.name))
    md = md.rstrip() + "\n\n" + _nav.bottom(stem, stems) + "\n"
    # open(), not write_text(newline=): Python 3.9 is supported
    with page.open("w", encoding="utf-8", newline="\n") as fh:
        fh.write(scrub_paths(md))
    status = "ok" if succeeded else "FAILED"
    print(f"{status:6} {page.relative_to(REPO).as_posix()}", flush=True)
    return succeeded


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    parser.add_argument("--stata", required=True, help="path to the Stata executable")
    parser.add_argument("examples", nargs="*", help="example numbers, e.g. 00 03")
    args = parser.parse_args(argv)

    # Stata is launched with cwd=stata/examples, so a relative path (or a
    # name found on PATH) is made absolute here.
    found = Path(args.stata) if Path(args.stata).exists() else None
    if found is None and shutil.which(args.stata):
        found = Path(shutil.which(args.stata))
    if found is None:
        raise SystemExit(f"Stata not found: {args.stata}")
    args.stata = str(found.resolve())
    scripts = sorted(p for p in HERE.glob("*.do") if EXAMPLE.match(p.name))
    if args.examples:
        wanted = {a.zfill(2) for a in args.examples}
        known = {EXAMPLE.match(p.name).group(1) for p in scripts}
        unknown = wanted - known
        if unknown:
            raise SystemExit(f"No example numbered {', '.join(sorted(unknown))}")
        scripts = [p for p in scripts if EXAMPLE.match(p.name).group(1) in wanted]

    failed = [p.name for p in scripts if not render(args.stata, p)]
    if failed:
        print(f"\n{len(failed)} example(s) failed: {', '.join(failed)}", file=sys.stderr)
        return 1
    print("\nAll pages rendered without errors.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
