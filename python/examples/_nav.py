"""Navigation lines for the rendered example pages.

Used by python/examples/render.py and stata/examples/render.py; r/examples/
render.R writes the same lines. The page titles come from the Headings table
of docs/EXAMPLES.md, so all three languages name and order the pages alike.

All links are relative, so they work in the dev repository and in the public
one: `../README.md` is the language's examples README, `../../../README.md`
the package README, `../../../<lang>/examples/output/<page>.md` the same page
in another language. scripts/check_example_links.py checks them.
"""
from __future__ import annotations

import re
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]
LANGS = [("r", "R"), ("python", "Python"), ("stata", "Stata")]


def titles() -> dict:
    """{"00": "00 Quick start", ...} from the Headings table of docs/EXAMPLES.md."""
    text = (REPO / "docs" / "EXAMPLES.md").read_text(encoding="utf-8")
    return dict(re.findall(r"^\| (\d\d) \| (\d\d [^|]+?) \|", text, flags=re.M))


def top(stem: str, lang: str) -> str:
    """The line under the version line: back to the indexes, across to the twins."""
    across = []
    for code, name in LANGS:
        across.append(f"**{name}**" if code == lang
                      else f"[{name}](../../../{code}/examples/output/{stem}.md)")
    return ("[All examples](../README.md) · [unicefData README](../../../README.md) · "
            "This page in " + " · ".join(across))


def bottom(stem: str, stems: list) -> str:
    """The last line: previous and next example, and back to the index."""
    names = titles()
    i = stems.index(stem)
    parts = []
    if i > 0:
        prev = stems[i - 1]
        parts.append(f"[← {names.get(prev[:2], prev)}]({prev}.md)")
    parts.append("[All examples](../README.md)")
    if i < len(stems) - 1:
        nxt = stems[i + 1]
        parts.append(f"[{names.get(nxt[:2], nxt)} →]({nxt}.md)")
    return "---\n\n" + " · ".join(parts)
