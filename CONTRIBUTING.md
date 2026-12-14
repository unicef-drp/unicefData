# Contributing to unicefData

Thank you for your interest in contributing to the **unicefData** package.

## Reporting Issues

- Open an [issue](https://github.com/unicef-drp/unicefData/issues) with a clear description
- Include the platform (R, Python, or Stata), version, and steps to reproduce
- Attach sample code or error output when possible

## Development Setup

```bash
git clone https://github.com/unicef-drp/unicefData.git
cd unicefData
```

### R

From the repository root (the package is in `r/`):

```r
devtools::load_all("r")
devtools::test("r")
```

### Python

```bash
cd python
pip install -e ".[dev]"    # the dev extra brings pytest and responses
pytest tests/
```

### Stata

```stata
net install unicefdata, from("<path-to-checkout>/stata") replace
discard
```

## Branching Strategy

- Create feature branches from `develop` (e.g., `feature/my-change`)
- Open pull requests targeting `develop`, not `main`
- Releases are merged from `develop` to `main` with version tags

## Commit Conventions

We follow [Conventional Commits](https://www.conventionalcommits.org/):

| Prefix | Meaning | Version Impact |
|--------|---------|----------------|
| `fix:` | Bug fix | Patch |
| `feat:` | New feature | Minor |
| `feat!:` / `BREAKING CHANGE:` | Breaking change | Major |
| `docs:` | Documentation only | None |
| `test:` | Test additions/fixes | None |
| `chore:` | Maintenance | None |

## Cross-Platform Consistency

This is a trilingual package (R, Python, Stata). When modifying shared behavior:

1. Update **all three platforms** to maintain API parity
2. Run tests on all platforms before submitting
3. Update platform-specific READMEs as needed

| Platform | Primary File | Tests |
|----------|-------------|-------|
| R | `r/R/unicefData.R` | `devtools::test("r")` |
| Python | `python/unicefdata/unicefdata.py` | `pytest python/tests/` |
| Stata | `stata/src/u/unicefdata.ado` | `cd stata/qa`, then `do run_tests.do` (it must run from `stata/qa`) |

## The local gate (run before every push)

One command runs every check that guards a merge: YAML and schema
validation, the API spec and its conformance cases, the version check, the
frozen metadata trees, Python, R, Stata QA, and the three-language parity and
conformance cases. It runs one language at a time, because the live API refuses
parallel requests (HTTP 429).

```bash
python scripts/gate.py                 # prints the plan; runs nothing
python scripts/gate.py GO --offline    # about a minute, no API
python scripts/gate.py GO --rscript <Rscript> --r-libs <R library> --stata <StataMP-64.exe>
```

- A full run takes about 90 minutes. It prints a table to paste into the PR.
- **No test may skip without notice.** The gate compares every skip and
  failure with `scripts/gate_expected.yaml`. Anything not listed there fails
  the gate. Do not add an entry to get a run through: fix the test, or open
  an issue and cite it in the entry.
- A run with steps left out says "partial" in its verdict. Only a full run
  counts before a merge that touches code or metadata.
- It restores the few tracked files the test runs rewrite, and fails if
  anything else changed.

## Pull Request Guidelines

- Keep PRs focused on a single change
- Include a clear description of what changed and why
- Reference related issues (e.g., "Fixes #42")
- Ensure all P0/P1 tests pass before requesting review
- Paste the table from `python scripts/gate.py GO` into the PR description

## Documentation

- Update `CHANGELOG.md` and the language's own (`r/NEWS.md`,
  `python/CHANGELOG.md`, `stata/CHANGELOG.md`) for user-facing changes
- For R: update roxygen2 comments and run `devtools::document()`
- For Stata: update the `.sthlp` help files manually
- For Python: update docstrings inline

## License

By contributing, you agree that your contributions will be licensed under the [MIT License](LICENSE).
