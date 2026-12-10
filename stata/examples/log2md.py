"""Turn a Stata text log of one example into a Markdown page.

    python log2md.py output/00_quick_start.log output/00_quick_start.md

- An echoed command (". cmd", with "> " continuation lines and the numbered
  lines of a program or loop) goes into a ```stata block. Commands with no
  output between them share one block.
- Its output goes into a ```text block; empty output is left out.
- A *' comment line is Markdown prose: "*' ## Example 1" becomes "## Example 1".
- The setup line (run _setup.do), blank prompts and the log's open and close
  lines are left out. The page is what the example do-file printed, from its
  first line to "end of do-file"; an error (r(...);) stays in the page.

render.py calls convert() and adds the version line and the links to the
other two languages after the first prose paragraph (the title and the
sentence under it).
"""

import re
import sys
from pathlib import Path

SETUP = re.compile(r"^(run|do)\s+\"?_setup(\.do)?\"?\s*$")
NUMBERED = re.compile(r"^\s*(\d+)\.\s?(.*)$")
ERROR = re.compile(r"^r\(\d+\);\s*$")


def _example_body(lines, do_name=None):
    """The lines the example printed: after its `do` line, up to end of do-file."""
    start = None
    for i, line in enumerate(lines):
        if line.startswith(". do ") and (do_name is None or do_name in line):
            start = i + 1
            break
    if start is None:
        # Not run through a wrapper: skip the log header (up to the first
        # blank line after "opened on:"), if there is one.
        start = 0
        for i, line in enumerate(lines):
            if line.strip().startswith("opened on:"):
                start = i + 1
                break
    body = []
    for line in lines[start:]:
        if line.strip() == "end of do-file":
            break
        body.append(line)
    return body


def _continue(code, rest):
    """Add a "> " line to a command: a new line after ///, else a wrapped line."""
    if code[-1].rstrip().endswith("///"):
        code[-1] = code[-1].rstrip()
        code.append(rest if rest[:1].isspace() else "    " + rest)
    else:
        # Stata wraps a long echoed line at the line width, mid-word if need
        # be: the two pieces join with nothing between them.
        code[-1] += rest


BLOCK_START = re.compile(r"^(?:(?:cap(?:ture)?|qui(?:etly)?|noi(?:sily)?)\s+)*"
                         r"(?:program|mata|python)\b")


def _opens_block(code):
    """Does the echoed command open a program, loop or block?"""
    joined = " ".join(c.strip() for c in code)
    return joined.endswith("{") or bool(BLOCK_START.match(joined))


def _chunks(body):
    """Split the body into (kind, lines) chunks: prose, stata, text or break."""
    chunks = []
    i = 0
    n = len(body)
    skip_output = False
    while i < n:
        line = body[i]
        if line.startswith(". ") or line == ".":
            cmd = line[2:]
            i += 1
            if cmd.strip() == "":
                chunks.append(("break", []))
                continue
            if cmd.startswith("*'"):
                text = cmd[2:]
                if text.startswith(" "):
                    text = text[1:]
                while i < n and body[i].startswith("> "):
                    text += body[i][2:]
                    i += 1
                chunks.append(("prose", [text.rstrip()]))
                continue
            code = [cmd]
            # Continuation of the same command: "> " lines (/// or wrapping),
            # then the numbered lines of a program, loop or block.
            expect = None
            while i < n:
                nxt = body[i]
                if nxt.startswith("> "):
                    _continue(code, nxt[2:])
                    i += 1
                    continue
                m = NUMBERED.match(nxt)
                # Numbered lines are source only after a command that opens
                # a block; after any other command " 1. text" is output.
                if m and (expect is not None or _opens_block(code)) and nxt.startswith(" ") \
                        and (expect is None or int(m.group(1)) == expect):
                    if expect is None and int(m.group(1)) not in (1, 2):
                        break
                    code.append(m.group(2))
                    expect = int(m.group(1)) + 1
                    i += 1
                    continue
                break
            code = [c.rstrip() for c in code]
            if SETUP.match(code[0].strip()):
                skip_output = True
                continue
            skip_output = False
            chunks.append(("stata", code))
            continue
        # Output: everything up to the next prompt.
        out = []
        while i < n and not (body[i].startswith(". ") or body[i] == "."):
            out.append(body[i].rstrip())
            i += 1
        if skip_output and not any(ERROR.match(o) for o in out):
            # What the setup printed (net install), unless it failed.
            skip_output = False
            continue
        skip_output = False
        chunks.append(("text", out))
    return chunks


def _merge(chunks):
    """Drop empty output, then join neighbouring chunks of the same kind.

    A blank line in the do-file ends a prose paragraph; commands on either
    side of one share a block, with the blank line kept.
    """
    cleaned = []
    for kind, lines in chunks:
        if kind == "text":
            while lines and not lines[0].strip():
                lines = lines[1:]
            while lines and not lines[-1].strip():
                lines = lines[:-1]
            if not lines:
                continue
        cleaned.append((kind, list(lines)))
    merged = []
    gap = False
    for kind, lines in cleaned:
        if kind == "break":
            gap = True
            continue
        if merged and merged[-1][0] == kind and not (gap and kind == "prose"):
            if gap and kind == "stata":
                merged[-1][1].append("")
            merged[-1][1].extend(lines)
        else:
            merged.append((kind, lines))
        gap = False
    return merged


def convert(log_text, do_name=None, header=None):
    """Markdown for one log. `header` goes after the first prose paragraph."""
    lines = log_text.replace("\r\n", "\n").replace("\r", "\n").split("\n")
    chunks = _merge(_chunks(_example_body(lines, do_name)))
    parts = []
    header_done = header is None
    for kind, lines in chunks:
        if kind == "prose":
            text = "\n".join(lines).strip("\n")
            if not header_done:
                # The first prose chunk is the title and its sentence.
                parts.append(text)
                parts.append(header)
                header_done = True
            elif text:
                parts.append(text)
        else:
            lang = "stata" if kind == "stata" else "text"
            parts.append(f"```{lang}\n" + "\n".join(lines) + "\n```")
    if not header_done:
        parts.insert(0, header)
    return "\n\n".join(p for p in parts if p) + "\n"


def main(argv):
    if len(argv) not in (1, 2):
        raise SystemExit("usage: python log2md.py LOG [MD]")
    log = Path(argv[0])
    md = convert(log.read_text(encoding="utf-8", errors="replace"))
    if len(argv) == 2:
        # open(), not write_text(newline=): Python 3.9 is supported
        with Path(argv[1]).open("w", encoding="utf-8", newline="\n") as fh:
            fh.write(md)
    else:
        sys.stdout.write(md)


if __name__ == "__main__":
    main(sys.argv[1:])
