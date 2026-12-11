# CI/CD Reliability Policy (Public Repo)

This document defines the **public-facing reliability guarantees** for the `unicefData` repository.

## Scope

This policy covers:
- GitHub Actions workflows in `.github/workflows/`
- quality gates for merge and release paths
- metadata validation and refresh behavior

This policy does **not** include internal operational runbooks or dev-only implementation plans.

## Reliability Guarantees

1. **Checks before merge** (since 4 December 2026)
   - One required status check on `develop` and `main`: the version-bump
     check (`versioning-check.yml`), on every pull request.
   - The test run before a merge is local: `python scripts/gate.py GO` runs the
     Python and R tests, the Stata QA suite and the three-language parity
     cases, one language at a time, and its result table goes in the pull
     request (see [CONTRIBUTING.md](../CONTRIBUTING.md)).
   - Schema validation runs on its own for pull requests that touch metadata.
   - The heavy workflows (R CMD check on five platforms, the Python test
     matrix, the R scripted tests) run by hand: before a release, or for a
     platform the local run does not cover.

2. **Deterministic metadata validation**
   - critical metadata/schema checks must fail fast on real regressions
   - warnings are allowed only for non-critical checks

3. **Scheduled metadata refresh transparency**
   - scheduled refresh failures are visible in Actions history
   - remediation should be traceable via workflow logs and issue/PR history

4. **Branch safety**
   - `main` and `develop` are protected; changes reach them through pull
     requests, with the version-bump check required

## What users can expect

- Regressions in core package behavior should be caught by the pre-merge checks before release branches advance.
- Metadata/schema-breaking changes should be visible quickly through validation workflows.
- Public releases should reflect validated, reviewable changes.

## Incident reporting

If you identify CI/CD behavior that appears inconsistent with this policy:
- open an issue with workflow run URL(s), failing job/step, and expected behavior.

## Notes

Operational implementation details and migration plans are maintained in the development repository and are intentionally not duplicated here.
