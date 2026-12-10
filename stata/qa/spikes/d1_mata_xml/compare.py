"""D1 spike: compare the Mata reader's files with the Python reference.

    python compare.py <out_dir> <name> [<name> ...]

For each name, compares <out_dir>/mata_<name>_{codes,texts,components}.tsv
with <out_dir>/py_<name>_*.tsv line by line, and reports the counts and the
first differences. Exit 1 if any file differs.
"""
import pathlib
import sys


def main(out, names):
    out = pathlib.Path(out)
    bad = 0
    for name in names:
        for part in ("codes", "texts", "components"):
            m = (out / f"mata_{name}_{part}.tsv").read_text(encoding="utf-8").splitlines()
            p = (out / f"py_{name}_{part}.tsv").read_text(encoding="utf-8").splitlines()
            diffs = [(i, a, b) for i, (a, b) in enumerate(zip(m, p), 1) if a != b]
            same = len(m) == len(p) and not diffs
            print(f"{name:<24} {part:<11} mata {len(m):>6}  python {len(p):>6}  "
                  f"{'SAME' if same else f'DIFF ({len(diffs)} lines)'}")
            if not same:
                bad += 1
                for i, a, b in diffs[:5]:
                    print(f"    line {i}\n      mata:   {a[:160]}\n      python: {b[:160]}")
    print("RESULT:", "ALL SAME" if bad == 0 else f"{bad} file(s) differ")
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1], sys.argv[2:]))
