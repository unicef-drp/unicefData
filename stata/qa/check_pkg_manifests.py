#!/usr/bin/env python3
"""Gate the two Stata package manifests against each other and the tree.

WHY THIS EXISTS
---------------
The 2026-09-01 incident: stata/unicefdata.pkg listed every YAML store with
lowercase ``f`` while stata/src/unicefdata.pkg used ``F``. Stata treats ``f``
on a non-installation extension as an ancillary file - ``net install`` ignores
it - so a root install never refreshed PLUS/_/ and a pre-RDM registry survived
every upgrade. ENV-03/ENV-04 had been advertised in run_tests.do's menu for a
long time without existing (PRE_RELEASE_CHECKLIST.md 4.1c); this script is
their engine.

INVARIANTS (internal/METADATA_INTEGRITY_PLAN.md)
  ENV-03  parity     stata/unicefdata.pkg == stata/src/unicefdata.pkg up to the
                     "src/" path prefix (same directives, same order, same v);
                     every *.yaml directly under src/_/ listed with F;
                     an f entry only for a program-file extension
                     (F_INSTALLS); any other file (.txt, .dta, ...) is F.
                     every *.ado / *.sthlp under src/ listed.
                     no file under src/y and no y/ or _/_yaml_ entry: yaml is a
                     dependency, not bundled (#455).
  ENV-04  existence  every f/F entry in both manifests exists on disk, and
                     there are no more than MAX_PKG_FILES of them.

Output: human-readable findings plus two machine lines run_tests.do keys on:
    ENV03=PASS|FAIL
    ENV04=PASS|FAIL
Exit code: 0 when both pass, 1 otherwise, 2 on usage/IO errors.

Usage:  python check_pkg_manifests.py <path-to-stata-root>
"""

import os
import sys

# Stata refuses a manifest with more file entries (f and F lines together)
# than this: `net install` and `net describe` stop with "package file too
# long", r(640). Measured on Stata 17, 3 Dec 2026, with variants of
# unicefdata.pkg: 100 entries install, 101 do not, whatever the byte size or
# the number of comment and d lines. It is why the dataflow schemas are
# installed by _unicefdata_setup instead of being listed, and why a new helper
# program goes inside an existing .ado while the manifest is full.
MAX_PKG_FILES = 100

# Extensions `net install` copies into PLUS when listed with lowercase f.
# Any other file listed with f is "ancillary": net install skips it with no
# message (only `net get` copies it, into the working directory), so it must
# be F. Measured on Stata 17, 12 Dec 2026: a test package with f a.txt and
# F b.txt installed b.txt only; .ado, .sthlp and .py install with f. #455
# found _dataflow_indicators_list.txt listed with f and never installed.
# Only the extensions this package ships and that were measured are here;
# Stata documents others (.mlib, .dlg, .class, ...). Add one after checking
# it installs with f; until then the check fails safe and asks for F.
F_INSTALLS = (".ado", ".sthlp", ".py")


def read_lines(path):
    with open(path, "r", encoding="utf-8", errors="replace") as fh:
        return [ln.rstrip("\r\n") for ln in fh]


def entries(lines):
    """(directive, path) for every f/F line, in file order."""
    out = []
    for ln in lines:
        if ln[:2] in ("f ", "F "):
            out.append((ln[0], ln[2:].strip()))
    return out


def first_v(lines):
    for ln in lines:
        if ln.startswith("v "):
            return ln[2:].strip()
    return None


def main():
    if len(sys.argv) != 2:
        print(__doc__)
        return 2
    root = sys.argv[1]
    pkg_root = os.path.join(root, "unicefdata.pkg")
    pkg_src = os.path.join(root, "src", "unicefdata.pkg")
    for p in (pkg_root, pkg_src):
        if not os.path.isfile(p):
            print("missing manifest: %s" % p)
            print("ENV03=FAIL")
            print("ENV04=FAIL")
            return 2

    root_lines = read_lines(pkg_root)
    src_lines = read_lines(pkg_src)
    root_ent = entries(root_lines)
    src_ent = entries(src_lines)
    env03 = []
    env04 = []

    # --- ENV-03: parity ------------------------------------------------------
    v_root, v_src = first_v(root_lines), first_v(src_lines)
    if v_root != v_src:
        env03.append("v line differs: root=%s src=%s" % (v_root, v_src))
    for toc in ("stata.toc", os.path.join("src", "stata.toc")):
        tp = os.path.join(root, toc)
        if not os.path.isfile(tp):
            env03.append("missing toc: %s" % toc)
            continue
        tv = first_v(read_lines(tp))
        if tv != v_src:
            env03.append("%s v=%s does not match pkg v=%s" % (toc, tv, v_src))

    stripped = [(d, p[4:] if p.startswith("src/") else "!" + p)
                for d, p in root_ent]
    if len(stripped) != len(src_ent):
        env03.append("entry count differs: root=%d src=%d"
                     % (len(stripped), len(src_ent)))
    for i, (r, s) in enumerate(zip(stripped, src_ent)):
        if r != s:
            env03.append("entry %d differs: root '%s %s' vs src '%s %s'"
                         % (i + 1, r[0], r[1], s[0], s[1]))
            break  # one anchored mismatch is enough; order matters

    src_dir = os.path.join(root, "src")
    listed = {p for _, p in src_ent}
    f_upper = {p for d, p in src_ent if d == "F"}
    yaml_dir = os.path.join(src_dir, "_")
    if not os.path.isdir(yaml_dir):
        env03.append("missing directory: src/_")
    for name in sorted(os.listdir(yaml_dir) if os.path.isdir(yaml_dir) else []):
        if name.endswith(".yaml"):
            rel = "_/" + name
            if rel not in f_upper:
                env03.append("src/_/%s is a YAML store but not an F entry "
                             "(f = ancillary = never installed to PLUS)" % name)
    for d, p in src_ent:
        if d == "f" and not p.lower().endswith(F_INSTALLS):
            env03.append("src pkg lists '%s %s': f on this extension is "
                         "ancillary, so net install skips it; use F" % (d, p))
    # yaml is a dependency, not part of the package (#455): it ships from
    # jpazvd/yaml. A bundled copy overwrote a newer standalone yaml, and the
    # 17 files pushed the manifest to Stata's 100-entry limit.
    # A folder holding no files is not a bundle: a branch switch on Windows
    # can leave src/y behind empty when a file was locked.
    y_dir = os.path.join(src_dir, "y")
    if os.path.isdir(y_dir) and any(
            os.path.isfile(os.path.join(dp, f))
            for dp, _, fs in os.walk(y_dir) for f in fs):
        env03.append("src/y holds files: yaml is a dependency, not bundled (#455)")
    for _, p in src_ent:
        if p.startswith("y/") or p.startswith("_/_yaml_"):
            env03.append("src pkg lists %s: yaml is a dependency, not "
                         "bundled (#455)" % p)
    for sub in ("_", "g", "u"):
        d = os.path.join(src_dir, sub)
        if not os.path.isdir(d):
            env03.append("missing directory: src/%s" % sub)
            continue
        for name in sorted(os.listdir(d)):
            if name.endswith((".ado", ".sthlp")):
                rel = sub + "/" + name
                if rel not in listed:
                    env03.append("src/%s exists but is not listed" % rel)

    # --- ENV-04: existence ---------------------------------------------------
    for label, ent in (("root", root_ent), ("src", src_ent)):
        if len(ent) > MAX_PKG_FILES:
            env04.append("%s pkg lists %d files; Stata installs at most %d "
                         "(r(640) \"package file too long\")"
                         % (label, len(ent), MAX_PKG_FILES))
    for label, base, ent in (("root", root, root_ent), ("src", src_dir, src_ent)):
        for d, p in ent:
            if not os.path.isfile(os.path.join(base, p.replace("/", os.sep))):
                env04.append("%s pkg lists missing file: %s" % (label, p))

    for name, issues in (("ENV-03 parity", env03), ("ENV-04 existence", env04)):
        if issues:
            print("%s: %d issue(s)" % (name, len(issues)))
            for msg in issues:
                print("  - " + msg)
        else:
            print("%s: OK" % name)
    print("ENV03=%s" % ("PASS" if not env03 else "FAIL"))
    print("ENV04=%s" % ("PASS" if not env04 else "FAIL"))
    return 0 if not (env03 or env04) else 1


if __name__ == "__main__":
    sys.exit(main())
