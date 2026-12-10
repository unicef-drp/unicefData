# unicefData Quality Assurance (QA) Test Suite

**Last Updated:** August 19, 2026
**Branch:** develop
**Package version:** 2.5.0

---

## Read this first: how to tell whether the suites passed

**Do not grep the log.** Stata's `do` echoes source text, so a sentinel string
appears in the log even when the branch that prints it never ran. This was
reproduced by forcing one assertion false in `test_pass3d.do`:

| gate | result on a genuinely FAILING run |
|---|---|
| `r(<n>);` error lines | 0 |
| grep `ALL PASS-3D TESTS PASSED` | **TRUE** ← false green |

Stata batch mode also always exits 0, so the process exit code is not a gate
either.

Each suite now writes a verdict file that only execution can create:

```
stata/qa/_results/<suite>.result    suite= / nfail= / nskip= / verdict=PASS|FAIL
```

(just `_results/` when your working directory is `stata/qa`, which is where
the suites must be run from.)

Read those, via the gate script:

```bash
python check_qa_results.py --require test_country_name test_rdm_card test_rdm_describe test_pass3d test_sync_xml_entities test_sync_failure test_check_yaml
# exit 0 = all passed;  exit 1 = any failed, missing or stale
```

A **missing** verdict counts as a failure - the likeliest reason one is absent
is that the suite died before its summary block, which is exactly the case the
old log-scrape scored as green.

A **stale** verdict is the other trap. `_results/` is gitignored, but it still
sits on disk, so a copy of the tree (or a re-run that dies early) can leave
yesterday's PASS in place. Pass `--max-age-minutes` whenever the verdict is
being read by anything other than the person who just watched the run:

```bash
python check_qa_results.py --require run_tests --max-age-minutes 30
```
```
Stata QA verdicts (stata/qa/_results)
-------------------------------------------------
  run_tests  STALE      nfail=1    nskip=0    46 min old
-------------------------------------------------
FAIL: 1 of 1 suite(s) did not pass: run_tests
```
(exit 1)

This is not hypothetical - staging a scratch copy with `tar` carried a
46-minute-old verdict into a fresh run directory and it read as current.

---

## Quick Reference

| Metric | Value |
|--------|-------|
| **Live suites** | 7 (`test_country_name`, `test_rdm_card`, `test_rdm_describe`, `test_pass3d`, `test_sync_xml_entities`, `test_sync_failure`, `test_check_yaml`) |
| **Flagship suite** | `run_tests.do` - 92 test ids across 17 families |
| **`run_tests.do` results** | from a gate run (`scripts/gate.py`): its `stata` step and `stata/qa/_results/` |
| **Test Families** | 17 (CIRCA, DATA, DET, DISC, DL, EDGE, ENV, ERR, EXT, META, MULTI, PERF, REGR, SYNC, TIER, TRANS, XPLAT) |
| **Regression Baselines** | 2 (mortality, vaccination) |
| **Stata Version** | 14+ (tested on Stata 17 MP) |

The run of 19 Aug 2026 had 2 failures and 11 skips; both causes are fixed.
`XPLAT-01` and `XPLAT-04` read `qa/fixtures/xplat/*.yaml`, copies that existed on
one machine only; they now compare the shipped metadata trees. The 11 skips were
fixture-gated on CSVs inside `fixtures/fixtures.zip`, which nothing unzipped;
`run_tests.do` now extracts it at the start of the run.

---

## `run_tests.do` is sandboxed

The suite installs the package into `qa/_plus/`, and `SYNC-01`, `SYNC-02` and
`SYNC-03` write their metadata to `qa/_synctmp/`; both are gitignored. Earlier
versions synced into `stata/src/_` and could revert a metadata reconciliation,
so if you change `metadir` back, check `git status` afterwards.

Run it from `stata/qa`: it stops with `r(601)` if the working directory does not
end in `/qa`.

---

## Known harness limitations

Recorded so results are read with the right amount of trust. Checked against the
code on 5 Dec 2026.

- `DL-05` and `DL-09` still have lenient passes. `DL-05` passes when the age
  disaggregation or the alternative indicator is missing; `DL-09` passes on any
  disaggregation variable, or on more than five observations.
- `EDGE-03` reports a missing `country` column as a skip that blames the API,
  not as a failure.
- No test covers the `dataflow()` search filter on indicators whose `dataflows`
  is a single string rather than a list (109 indicators).
- The repository path used by `META-02` and the summary is derived with
  `subinstr(..., "/qa", "", .)`, which strips every `/qa` in the path, so a
  checkout under a folder whose name starts with `qa` gets the wrong path.
- `stata/tests/run_tier_examples.do` (in the development repository only; the
  public repository does not carry `stata/tests/`) is a demonstration, not a
  test: it has no assertions.
- Skipped tests are reported but do not fail the run; the summary says
  `PASSED WITH SKIPS` rather than `ALL TESTS PASSED` so a partial run cannot read
  as full coverage.

---

## Running Tests

### Full Test Suite
```stata
cd "C:/path/to/unicefData/stata/qa"
do run_tests.do
```

### Test Output
- **Console:** Real-time pass/fail status
- **Log file:** `run_tests.log` (detailed execution trace; not tracked)
- **History:** `test_history.txt` (cumulative test run summary; not tracked)

---

## Test Family Architecture

The QA suite follows a **progressive validation strategy**, building from simple to complex:

```
ENV (Foundation)    → Verify basic environment
   ↓
DL (Core)          → Test basic data retrieval  
   ↓
DIS (Demographics) → Validate subpopulation filtering
   ↓
FILT (Subsetting)  → Test data limiting/targeting
   ↓
META (Discovery)   → Validate search and metadata
   ↓
EDGE (Resilience)  → Handle edge cases
   ↓
REGR (Stability)   → Monitor API consistency
```

### Why 7 Families?

Each family addresses a distinct **failure mode**:

| Family | Failure Mode | Example Impact |
|--------|--------------|----------------|
| **ENV** | Installation/setup issues | User can't run command |
| **DL** | API connectivity/parsing | Primary use case broken |
| **DIS** | Disaggregation logic errors | Wrong population subsets |
| **FILT** | Filter implementation bugs | Too much/too little data |
| **META** | Metadata cache corruption | Can't discover indicators |
| **EDGE** | Unhandled edge cases | Crashes on unusual inputs |
| **REGR** | Silent API data changes | Analyses use stale values |

---

## Test Categories (30 Tests)

### 1. 🔧 Environment Tests (ENV-01 to ENV-03)
**Purpose:** Verify testing environment is properly configured

| Test | Validates |
|------|-----------|
| **ENV-01** | `unicefdata` command is installed and callable |
| **ENV-02** | Help documentation is available via `help unicefdata` |
| **ENV-03** | Package version matches expected format (X.Y.Z) |

**Why These Matter:** Ensures test failures are due to code issues, not setup problems.

---

### 2. 📥 Download Tests (DL-01 to DL-10)
**Purpose:** Validate core data retrieval from UNICEF SDMX API

| Test | Validates |
|------|-----------|
| **DL-01** | Basic indicator download (CME_MRY0T4) |
| **DL-02** | `countries()` option filters properly |
| **DL-03** | `year()` option restricts periods |
| **DL-04** | Response contains expected variables (iso3, period, value, unit) |
| **DL-05** | Multi-indicator download works |
| **DL-06** | Wide format reshaping (wide_indicators) |
| **DL-07** | `latest` option returns most recent value |
| **DL-08** | Results contain expected observation counts |
| **DL-09** | `clear` option replaces data in memory |
| **DL-10** | Invalid inputs produce appropriate errors |

**Why These Matter:** Ensures primary use case (fetching data) works across parameter combinations.

---

### 3. 🔍 Disaggregation Tests (DIS-01 to DIS-09)
**Purpose:** Verify filtering by demographic and socioeconomic dimensions

| Test | Validates |
|------|-----------|
| **DIS-01** | Sex filter (_T, M, F) |
| **DIS-02** | Wealth quintile filter (Q1-Q5, _T) |
| **DIS-03** | Residence filter (U, R, _T) |
| **DIS-04** | Age group filter (e.g., Y0T4, Y5T9) |
| **DIS-05** | Maternal education filter (ISCED levels) |
| **DIS-06** | Combined disaggregations (sex + wealth) |
| **DIS-07** | Default behavior returns totals only |
| **DIS-08** | Response includes disaggregation variables |
| **DIS-09** | Warning displayed when filters applied |

**Why These Matter:** Critical for equity analysis and targeting interventions by subpopulations.

---

### 4. 🎯 Filter Tests (FILT-01 to FILT-04)
**Purpose:** Validate data subsetting and limiting options

| Test | Validates |
|------|-----------|
| **FILT-01** | `maxobs()` option limits result size |
| **FILT-02** | Year range filtering (e.g., 2015:2023) |
| **FILT-03** | Multiple countries specification |
| **FILT-04** | Combined filters (year + country + disagg) |

**Why These Matter:** Ensures users can retrieve targeted subsets efficiently.

---

### 5. 📊 Metadata Tests (META-01 to META-02)
**Purpose:** Validate metadata retrieval and documentation queries

| Test | Validates |
|------|-----------|
| **META-01** | `addmeta(region income_group)` adds metadata columns |
| **META-02** | Local YAML metadata cache files are valid |

**Why These Matter:** Ensures discovery features work for finding indicators.

---

### 6. ⚠️ Edge Case Tests (EDGE-01 to EDGE-02)
**Purpose:** Validate handling of unusual or problematic scenarios

| Test | Validates |
|------|-----------|
| **EDGE-01** | Graceful handling of queries with no data |
| **EDGE-02** | Network timeout resilience without crashes |

**Why These Matter:** Ensures graceful degradation under adverse conditions.

---

### 7. 🔄 Regression Tests (REGR-01)
**Purpose:** Detect silent regressions in UNICEF API responses

| Test | Validates |
|------|-----------|
| **REGR-01** | Current API data matches historical baselines (±0.01 tolerance) |

**Baselines Tested:**

1. **Mortality Snapshot** (`fixtures/snap_mortality_baseline.csv`)
   - Indicator: CME_MRY0T4 (Under-5 mortality rate, deaths per 1,000 live births)
   - Countries: BRA, CHN, IND, MEX, USA
   - Year: 2015
   - Tolerance: 0.25 (the `tol` column)

2. **Vaccination Snapshot** (`fixtures/snap_vaccination_baseline.csv`)
   - Indicator: IM_DTP3 (DTP3 vaccination coverage, %)
   - Countries: CHN, LKA, THA, VNM
   - Year: 2015
   - Tolerance: 0.5 (the `tol` column)

Both were captured on 30 Aug 2026 (the `captured` column). The values are in
the CSVs inside `fixtures/fixtures.zip`; value drift within `tol` is reported,
not failed.

**Why This Matters:** Provides early warning when UNICEF updates data or changes API behavior.

**Known Limitation:** Multi-indicator wide format not supported (different dataflows can't be combined with `wide_indicators`).

---

## Baseline Maintenance

### When to Update Baselines

- ✅ After UNICEF announces official data revisions
- ✅ After coordinated API schema changes
- ❌ NEVER automatically - baselines are stable reference points

### How to Regenerate Baselines

Only `fixtures/fixtures.zip` is tracked; the loose files in `fixtures/`,
including `regenerate_baselines.do` and the baseline CSVs, are gitignored and
come out of the archive. `run_tests.do` extracts it at the start of every run;
on a fresh checkout, run the suite once (or unzip the archive into `fixtures/`)
first.

```stata
cd "C:/path/to/unicefData/stata/qa"
do fixtures/regenerate_baselines.do
```

### Verification Workflow

1. Compare the regenerated CSVs with the copies in `fixtures.zip`.
   (`git diff` shows nothing: the loose files are gitignored.)
2. Confirm the changes are expected (a UNICEF data revision or API change).
3. Repack `fixtures/fixtures.zip` with the new baselines.
4. Commit the archive, with the reason in the commit message.

---

## Coverage Matrix

| User Workflow | Tests Validating It | Families |
|---------------|---------------------|----------|
| "Find mortality indicators" | META-01, DIS-01 | META, DIS |
| "Get under-5 mortality for Brazil" | DL-01, DL-02, DL-03 | DL |
| "Show urban vs rural stunting" | DIS-03, DIS-06 | DIS |
| "Give me latest vaccination data" | DL-07 | DL |
| "What if API changes silently?" | REGR-01 | REGR |

---

## Test Maintenance

### Adding New Tests

1. Choose appropriate category (ENV/DL/DIS/FILT/META/EDGE/REGR)
2. Assign next available test ID
3. Add test implementation to `run_tests.do`
4. Document in this README
5. Update test count in summary

### Test Naming Convention

- **Format:** `CATEGORY-##` (e.g., `DL-05`, `EDGE-01`)
- **Categories:** ENV, DL, DIS, FILT, META, EDGE, REGR
- **IDs:** Sequential within category, zero-padded

---

## Files

| File | Purpose |
|------|---------|
| `run_tests.do` | Main test suite runner |
| `run_tests.log` | Latest test run (detailed trace; not tracked) |
| `test_history.txt` | Cumulative test run log (not tracked) |
| `fixtures/snap_mortality_baseline.csv` | Mortality regression baseline |
| `fixtures/snap_vaccination_baseline.csv` | Vaccination regression baseline |
| `fixtures/regenerate_baselines.do` | Baseline regeneration script |
| `fixtures/README.md` | Fixture documentation |
| `fixtures/python_card_CME_MRY0T4.yaml` | Real PyYAML output of `card_to_yaml()` — the cross-language parity fixture read by `test_rdm_card.do` TEST 26 (YAML literal block scalars). Tracked in git by an explicit `.gitignore` exception so a change in Python's output shows up in a diff; regenerate it after a metadata resync (command in the TEST 26 header) |
| `COMPLETION_SUMMARY.md` | Project completion summary |

---

## Rendered-output tests (`test_rdm_card.do`, TESTs 28–30)

Most assertions here read `r()`. TESTs 28–30 instead assert on **what the user
sees**: the `info()` card is rendered into a named plain-text log at
`linesize` 79, 110 and 160, and the log is scanned in Mata. They check that
every rule spans `linesize`, that no line overruns it, that every line sits on
the one gutter (leading spaces ∈ {0, 1, 14}), that the SDG target is
right-aligned flush with `linesize`, that a long name wraps instead of
truncating, that no SMCL directive leaks as literal text, that `Related` is
deduped, that `Indicator details` appears only when there is long-form text,
and that the URN is `verbose`-only.

Two mechanics worth keeping in mind when extending them:

- The scan is windowed between two printed sentinels (`QA_CARD_BEGIN` /
  `QA_CARD_END`), **not** between the first and last rule: Stata writes its own
  log-file header between two full-width dashed rules, and its
  `log:  C:\…\path.log` line can be wider than `linesize`.
- Widths are measured with `ustrlen()`, not `strlen()` — the em dash and the
  middle dot on the card are multibyte, so byte length would over-count and
  pass a card that actually overruns.

### Two brace traps, one rule

Put braces on their own lines, in Stata code *and* in Mata code:

| Where | Bad | Symptom |
|---|---|---|
| Stata | `if (cond) { di as error "…" }` | the block is silently **skipped** — the assertion looks green because it never ran — and the do-file ends `r(198) matching close brace not found` |
| Mata, inside a **do-file** | `if (cond) { r++ }` | `invalid expression` / `r(3000)` at compile time, even though it is legal Mata and compiles fine in an ado-file |

---

## Dependencies

- **Stata:** Version 14+ (tested on Stata 17 MP)
- **Internet:** Required for API downloads
- **unicefdata:** Latest version from `stata/src/u/unicefdata.ado`
- **yaml:** YAML metadata parsing package

---

## Troubleshooting

### REGR-01 Failures

1. Check if UNICEF API has been updated
2. Review baseline values in `fixtures/*.csv`
3. If API legitimately changed, regenerate baselines
4. Document reason for baseline update in commit message

### Network Failures

- Check internet connectivity
- Verify UNICEF SDMX API is accessible: https://sdmx.data.unicef.org
- Review EDGE-02 (timeout resilience) test

### Schema Failures

- Check if API response format changed
- Review DL-04 (schema validation) test
- May require package update

### Test Hangs

- Check for infinite loops in test code
- Kill hung Stata process: `Stop-Process -Name "StataMP-64" -Force`
- Review `run_tests.log` for last executed line

---

## Version History

| Version | Date | Tests | Status | Notes |
|---------|------|-------|--------|-------|
| 2.0.0 | Jan 24, 2026 | 38/38 | ✅ 100% | SYNC-02 enrichment fix, all tests passing |
| 1.10.0 | Jan 19, 2026 | 30/30 | ✅ 100% | REGR-01 complete, full cleanup |
| 1.9.0 | Jan 18, 2026 | 29/30 | ⚠️ 97% | META-02 fixed |
| 1.8.0 | Jan 2026 | 28/30 | ⚠️ 93% | Initial test suite |

---

## Contact

For questions about the test suite, see the main [unicefData README](../../README.md) or [Stata README](../README.md).
