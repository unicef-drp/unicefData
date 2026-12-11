# GitHub Actions Workflows

This directory contains automated CI/CD workflows for the unicefdata package.

## What runs when (since 4 December 2026)

The local gate, `python scripts/gate.py GO`, is the pre-merge check: Python,
R, Stata QA and the three-language parity cases, one language at a time
(see `CONTRIBUTING.md`). On 4 December 2026 the Python and R matrices, run on
every push and PR, used up the account's Actions minutes and GitHub stopped
starting jobs. So only cheap checks run on their own now (a maintainers'
decision of 4 December 2026).

| Workflow | Runs on its own | By hand |
|---|---|---|
| `versioning-check.yml` (required on `develop` and `main`) | every PR | — |
| `validate-schemas.yml` | PRs that touch metadata | yes |
| `validate-python.yml` | pushes and PRs that touch `stata/src/py/` (see below) | yes |
| `metadata-sync.yml` | weekly (Monday); push = dry run | yes |
| `ci-canary.yml` | weekly (Monday) | yes |
| `package-stats.yml` | weekly (Monday) | yes |
| `sync-to-public.yml` | push to `main` (pushes to public `stage`; `sync.enabled` in `workflow-config.yml`) | yes |
| `check.yaml` (R CMD check, 5 platforms) | **no** | yes: before a release, or for a platform the gate does not cover |
| `python-tests.yaml` (3 OS × 4 Python) | **no** | yes: same |
| `r-scripted-tests.yaml` | **no** | yes |

Start a manual workflow from the Actions tab, or with
`gh workflow run <file> --ref <branch>` from a clone.

## Workflows

### 1. Validate Metadata Schemas (`validate-schemas.yml`)

**Purpose**: Validates YAML metadata files against expected schemas.

**Triggers**:
- Pull requests to `main` or `develop` that change metadata YAML files or
  either validator (the push trigger was removed on 4 Dec 2026)
- Manual dispatch

**What it validates**:
- ✓ Indicator metadata has complete enrichment (tier, disaggregations)
- ✓ tier_counts accuracy matches actual distribution
- ✓ Dataflow index structure
- ✓ All metadata files have proper YAML structure

**Runtime**: ~30 seconds

**Benefits**:
- Catches schema regressions before merge
- No Stata license required
- Fast feedback loop
- Prevents bad metadata from reaching main branch

**Exit codes**:
- 0 = All validations passed
- 1 = At least one validation failed

### 2. Validate Python Scripts (`validate-python.yml`)

**Purpose**: Validates Python script syntax and imports.

**Triggers**:
- Pushes to `main`, `xcross-platform-validation` or `development` that change
  `stata/src/py/*.py` or `.github/workflows/validate-python.yml`
- Pull requests to `main` that change `stata/src/py/*.py`
- Manual dispatch

**What it validates**:
- ✓ Python syntax (py_compile)
- ✓ Import statements work
- ✓ Scripts can be imported without errors
- ✓ Key scripts have help functionality

**Runtime**: ~20 seconds

**Benefits**:
- Catches Python syntax errors early
- Validates import dependencies
- Ensures scripts are executable
- Quick sanity check before deployment

## Running Workflows Locally

From the repository root:

### Validate Schemas
```bash
python stata/src/py/validate_yaml_schema.py indicators stata/src/_/_unicefdata_indicators_metadata.yaml
python stata/src/py/validate_yaml_schema.py dataflow_index stata/src/_/_dataflow_index.yaml
```

### Validate Python Syntax
```bash
python -m py_compile stata/src/py/*.py
```

## Stata Tests (Not in CI)

The Stata QA suites are **not** in GitHub Actions: the runners have no Stata
licence, and the network suite needs the live UNICEF SDMX API. The local
gate runs them. To run them alone, from the repository root:

```bash
cd stata/qa
python run_qa.py           # the four offline suites
python run_qa.py --full    # adds run_tests.do (network)
```

See `stata/qa/README.md`.

## Future Enhancements

Potential additional workflows:

1. **Nightly Full Tests**:
   - Use self-hosted runner with Stata
   - Run complete test suite
   - Report to Slack/email

2. **API Health Check**:
   - Ping UNICEF SDMX endpoint
   - Verify key dataflows accessible
   - Alert if API down

3. **Package Build**:
   - Test package installation
   - Verify all files present in .pkg
   - Build distribution archive

4. **Documentation Check**:
   - Validate .sthlp files compile
   - Check for broken links
   - Verify examples run

## Checking for CI regressions (development repository)

`scripts/check_ci_regression.ps1` fetches each repository's most recent
Actions runs (one page, `-PerPage`, default 30), keeps those updated in the
last `-LookbackDays` days (default 21), and flags the ones that ended
`failure`, `cancelled`, `timed_out`, `action_required`, `startup_failure` or
`stale`. For the first five flagged runs it lists the failing jobs (not
steps). By default it checks the development repository and the public
`unicef-drp/unicefData`; `-Repos` overrides the list. The script is not copied
to the public repository.

**Limits:** a busy repository can have more than one page of runs in the
window; runs past the first page are not checked, so raise `-PerPage` (the API
allows up to 100) or shorten the window.

Run it after a workflow change, after a release, and before the weekly metadata
refresh:

```powershell
pwsh ./scripts/check_ci_regression.ps1
pwsh ./scripts/check_ci_regression.ps1 -LookbackDays 14 -Repos @('unicef-drp/unicefData')
```

A private repository needs a token with read access to Actions, in
`GITHUB_TOKEN` or `GH_TOKEN`.

| Exit code | Meaning |
|---|---|
| 0 | no flagged run among the runs fetched, in every repository |
| 2 | at least one repository has a flagged run (failed, cancelled, timed out, ...) |
| 3 | no flagged run, but at least one repository could not be checked (token or access) |

2 takes precedence over 3: a failure in one repository and an access error in
another return 2, so read the output to see whether every repository was
checked.

When it reports a failure: open the run URL it prints, find the failing job and
step in the run's log, and decide whether it is the workflow or its config, a transient network
or runner problem, or a real test failure. Fix a workflow or config problem,
start the workflow by hand (`workflow_dispatch`), and run the script again.

## Viewing Results

Results are in the repository's Actions tab.

Each workflow run shows:
- ✅ Pass/Fail status for each step
- Detailed logs
- Summary with validation results
- Artifacts (if any)

## Troubleshooting

### Schema validation fails
1. Check which file failed in workflow logs
2. Run validator locally to see detailed errors
3. Re-sync metadata if corrupted: `unicefdata_sync, all`

### Python validation fails
1. Check syntax error line in logs
2. Verify imports are available: `pip install pyyaml requests`
3. Test script locally: `python stata/src/py/<script>.py`

### Workflow doesn't trigger
1. Check file path filters in `on.push.paths`
2. Verify branch name matches trigger
3. Manually trigger with `workflow_dispatch`

## Contributing

When adding new workflows:
1. Test locally first
2. Use meaningful names and descriptions
3. Add summary output using `$GITHUB_STEP_SUMMARY`
4. Document in this README
5. Set appropriate triggers (don't spam on every commit)
