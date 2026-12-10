# Release & Versioning Guide (Concise)

This guide standardizes how we bump versions, gate releases with tests, and publish builds.

## Conventional Commits → SemVer
- **fix:** Patch bump (X.Y.Z → X.Y.Z+1) — critical bug fixes only (see Minimum Bump Rule)
- **feat:** Minor bump (X.Y.Z → X.Y+1.0)
- **feat! / BREAKING CHANGE:** Major bump (X.Y.Z → X+1.0.0)
- **docs/chore/test/refactor:** No bump unless included in a release that warrants a new version

## What Counts as Breaking

A change is breaking, and needs a major bump, when an **unchanged call** in
any of the three clients can give a different result. That includes fixes:
a bug fix that changes what a user's existing script gets is breaking. For
this package, that means any of:

- **Rows:** a different set of rows or observations for the same arguments
  (a new default, a filter that now keeps or drops other values, a different
  fallback).
- **Columns:** a column added, removed, renamed or retyped in the default
  output.
- **Errors and return codes:** an exception raised or no longer raised, an R
  error or warning class changed, a Stata `_rc` changed.
- **Arguments and options:** one removed or renamed, or its default changed.
- **Printed output** that scripts may parse or capture (new lines on stdout
  in Python, new `message()`s in R, new display lines in Stata), when it is
  on by default.

Not breaking: new optional arguments with a backward-compatible default, new
functions or subcommands, faster code, documentation, and output that is
only printed on request.

A breaking change must be:

1. marked in the commit: `feat!:` / `fix!:`, or a `BREAKING CHANGE:` footer;
2. listed under a **`### Breaking changes`** heading at the top of the version's
   section in each affected changelog (`CHANGELOG.md`, `python/CHANGELOG.md`,
   `r/NEWS.md`, `stata/CHANGELOG.md`), with what users have to change;
3. noted in the platform READMEs and in Stata's `unicefdata_whatsnew.sthlp`.

When a breaking change touches behaviour shared by the three clients (the
selection rule and defaults, tested on `tests/fixtures/selection_cases.txt`),
the three move to the same major version together, as in 3.0.0.

Before a release, run the shared cases in the three clients:
`python scripts/parity.py --rscript <Rscript> --stata <stata-mp>` (live API,
a few minutes; exit status 0 only when every case passes in every language).
It is a local check, not a GitHub Actions job. The Stata logs it writes,
`stata/qa/run_tests.log` and `test_history.txt`, are not tracked.

## Minimum Bump Rule

**Every platform release must increment at least the minor version.**

- Bug fixes, improvements, and CI changes accumulate on `develop` and ship together as a minor release (`X.Y+1.0`).
- **Patch releases** (`X.Y.Z+1`) are reserved exclusively for **critical fixes**: data integrity issues, broken installs, or security vulnerabilities that cannot wait for the next minor release.
- Never release a patch just because it is ready — wait and bundle it into a minor release.

This prevents micro-release noise (e.g., shipping `2.2.1` and `2.2.2` on the same day) and ensures every release is meaningful to users.

## Monotonic Version Rule

**Platform versions may never decrease.** Once a version is published to a registry (PyPI, CRAN, SSC) or tagged on GitHub:
- You cannot re-release the same version number with different content.
- You cannot release a lower version number on the same platform.
- If a release is mistakenly tagged, create a new incremented tag — never delete and re-tag.
- PyPI, CRAN, and SSC all enforce this at the registry level; GitHub tags must follow the same principle.

## GitHub Release Tag Policy

The GitHub release tag represents the **repository release**, independent of any individual platform version.

- Tag format: `vMAJOR.MINOR.PATCH` (e.g., `v2.4.0`)
- The tag increments whenever any platform ships a new release.
- MAJOR.MINOR tracks the highest shared minor version across platforms; PATCH increments with each release bundle.
- Release notes must document the current version of **each platform**:
  ```
  R:      X.Y.Z
  Python: X.Y.Z
  Stata:  X.Y.Z
  ```
- The GitHub tag must also be strictly increasing — never lower than the previous tag.

## Platform Version Locations

| Platform | Version file(s) |
|---|---|
| R | `r/DESCRIPTION` (`Version:` field) |
| Python | `python/unicefdata/__init__.py` (`__version__`) and `python/pyproject.toml` |
| Stata | `stata/src/unicefdata.pkg` (`v` line) and ADO headers (`*! v X.Y.Z  DDMMMYYYY`); `release_tag` in `stata/src/_/_unicefdata_setup.ado` |

## When to Change Version
- **Bump version at release time** (develop → main), not on every merge to develop.
- Use **pre-release tags** when needed: `vX.Y.Z-rc.1`, `-beta.1`.

## Test Gating Policy
- **Required to release:** All P0 and P1 tests pass.
- **Optional:** P2 (edge/perf) may be allowed with documented issues or pre-release tags.
- Run the full suite before tagging:
  - Stata: `do stata/qa/run_tests.do`

## Release Flow

### Branch → Registry Pipeline

```
feature branch ──PR──▶ develop ──PR──▶ main ──tag──▶ PyPI / CRAN / SSC
                         │                    │
                    CI runs here          Version bump
                    No version bump       Tag created
                    No registry publish   Registry publish
                    No tags               Sync to public repo
```

**Rules:**
- **Never publish to a registry (PyPI, CRAN, SSC) from `develop`.** Registries are only updated after code reaches `main` and is tagged.
- **Never bump version numbers on `develop`.** Version bumps happen in the `develop → main` PR, alongside the tag.
- **Never tag on `develop`.** Tags are only created on `main` after the merge.

### Step-by-Step

1. **Feature work:** Create feature branches from `develop`. PR into `develop`. CI must pass.
2. **Accumulate on `develop`:** Multiple feature PRs merge to `develop` between releases.
3. **Release PR (`develop → main`):**
   - Bump version numbers in all platform version files (see table above).
   - Update CITATION.cff, changelogs, README.
   - **Freeze the metadata** of each language being released (D7, #234):
     `python scripts/freeze_metadata.py freeze <YYYY-MM-DD> --trees python,r,stata`
     (name only the languages this release ships). It copies root
     `metadata/current` into `metadata/vintages/<date>/` and makes each named
     tree from it, recording the vintage in the tree's `_frozen.yaml`. A date
     whose vintage already exists is used as it is, never rewritten, so to
     freeze today's root choose a new date; a folder the freeze did not write
     (one with `summary.yaml`, from `MetadataSync`) is refused. Then
     `python scripts/freeze_metadata.py check` must pass. Between releases the
     trees do not change; the weekly refresh writes root only. Never delete a
     vintage a tree's `_frozen.yaml` names. If the spec's cases should read the
     new vintage, set `vintage.id` and `vintage.path` in `spec/unicefdata_api.yaml`.
   - **Stata's setup tag** (D1, #329): when the release ships Stata, set
     `local release_tag` in `stata/src/_/_unicefdata_setup.ado` to the tag
     this release creates. First use downloads the metadata from that tag
     on the public repository `unicef-drp/unicefData`, so the tag and its
     files must be there before users install: the release is not done
     until the public repository carries it. `check_versions.py` fails if
     the tag is behind `stata.toc`.
   - PR title: `release: vX.Y.Z — description`.
   - CI must pass on all platforms.
4. **Merge to `main`:** Merge the release PR.
5. **Tag:** `git tag -a vX.Y.Z -m "Release vX.Y.Z"; git push origin vX.Y.Z`.
6. **Publish to registries:**
   - Python: `cd python && python -m build && twine upload dist/*`
   - R: Submit to CRAN (when R changes warrant it).
   - Stata: `stata/ssc/update_zip.ps1` + SSC submission.
7. **Sync to the public repository:** the merge to `main` in step 4, not the
   tag, triggers `sync-to-public.yml` (on a push to `main` that touches a
   synced path; it can also be run by hand). When `sync.enabled` is true in
   `.github/workflow-config.yml`, it pushes the allow-listed content to the
   `stage` branch of `unicef-drp/unicefData`. It does not touch public `main`
   and pushes no tag. Then merge `stage` into public `main` and create the
   tag `vX.Y.Z` there too: Stata's first use downloads its metadata from that
   tag, so the release is not usable by Stata users until it exists.
8. **GitHub Release:** Draft release notes on both dev and public repos.

## Branching & Artifacts
- Feature branches from `develop`; merge to `develop`; then release to `main`.
- Do not commit SSC zips: `.gitignore` excludes `stata/ssc/*.zip` (#325). Build
  one with `stata/ssc/update_zip.ps1` when sending a release to SSC.
- Keep LaTeX build artifacts out of git; keep source `.tex/.bib/.sty/.cls` + final `.pdf`.

## Notes
- Prefer Conventional Commits to automate bump decisions.
- Use pre-release tags if you must share builds before all tests pass.
