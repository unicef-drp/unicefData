# SOP: Build and submit the unicefdata SSC package

**Scope:** the Stata package as SSC distributes it (RePEc:boc:bocode:s459598,
`ssc install unicefdata`). SSC serves the files from Boston College; a release
reaches it only when its maintainer, Kit Baum, installs a zip we email to him.

## 1) Preconditions
- The release is merged to `main` and tagged (`stata/vX.Y.Z`).
- Build from a clean checkout of that commit: `git status` shows nothing under
  `stata/`. The build script refuses otherwise.
- The Stata QA suite has passed on that commit.

## 2) Version references (set in the release PR)
- `stata/src/u/unicefdata.ado`: header `*! v X.Y.Z  DDMonYYYY`.
- `stata/unicefdata.pkg`: `v X.Y.Z`, `d Distribution-Date: YYYYMMDD`, and one
  line per file. Code and help files are `f` lines; the YAML metadata stores
  are `F` lines, so that `net install ..., replace` refreshes them too. Both
  kinds are package files, and the zip needs both.
- `stata/stata.toc`: `v X.Y.Z`.
- `stata/ssc/README.txt`: version and date.

## 3) Build the zip
```
powershell -NoProfile -ExecutionPolicy Bypass -File stata/ssc/update_zip.ps1
```
It writes `stata/ssc/unicefData_XYZ.zip` (`XYZ` from the pkg's `v` line): one
entry per `f`/`F` line, flat, with no folders. It stops if a listed file is
missing, if two listed files share a name, or if `stata/` has uncommitted
changes (`-AllowDirty` allows a trial build). It prints the file count and the
zip's SHA256.

`.gitignore` excludes `stata/ssc/*.zip`, so the zip is not committed; keep it
until SSC has the release.

## 4) Smoke-test the zip as SSC users will get it
1. Unzip it into an empty folder. Add a copy of `stata/unicefdata.pkg` in which
   each `f`/`F` line is reduced to the file name (`f src/u/unicefdata.ado`
   becomes `f unicefdata.ado`).
2. In a fresh Stata session, remove every ado path but BASE, point PLUS and
   PERSONAL at empty folders, and install from the folder:
   ```stata
   local ap "`c(adopath)'"
   local ap : subinstr local ap ";" " ", all
   foreach p of local ap {
       if "`p'" != "BASE" capture adopath - `"`p'"'
   }
   sysdir set PLUS "<empty folder>/plus/"
   sysdir set PERSONAL "<empty folder>/personal/"
   adopath + PLUS
   net install unicefdata, from("<unzipped folder>") replace
   which unicefdata
   unicefdata, indicator(CME_MRY0T4) countries(BRA ETH) clear
   unicefdata, indicator(CME_MRY0T4) countries(BRA ETH) latest addmeta(region income_group) clear
   ```
3. `which` must show the new version from the new PLUS folder; both downloads
   must return rows, and the second must have `region` and `income_group`.

## 5) Submit
- Compare the zip's file list with the version on SSC
  (<http://fmwww.bc.edu/repec/bocode/u/unicefdata.pkg>): note files added, and
  files no longer in the package, which SSC keeps unless asked to remove them.
- Email Kit Baum (`baum@bc.edu`) from the package's support address
  (jpazevedo@unicef.org), with the zip attached. Say that it is a revision of
  s459598, and give the version, the Distribution-Date, the files added and the
  files to remove, and a short note of what changed.
- Once SSC shows the new Distribution-Date (`ssc describe unicefdata`), check
  that `ssc install unicefdata, replace` installs the new version.
