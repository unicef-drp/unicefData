# Regression Test Baselines (REGR-01)

## Purpose

Baseline snapshots for the suite's **only end-to-end value check**.

`DET-01`..`DET-11` use `fromfile()` and never touch the network, so they cannot
catch a broken URL, a dropped dimension or a wrong filter. REGR-01 is the one
test that exercises the whole path — query construction, API, parse, values —
against known numbers.

## Files

Tracked **only inside `fixtures.zip`**. The loose `.csv` files are gitignored
(`.gitignore` line 151); `run_tests.do` extracts the archive on **every** run,
so the archive is authoritative in fact and not merely by convention. It used to
extract only when no loose copy existed, which let a tree keep superseded
fixtures indefinitely — see *What was wrong with the previous fixture* below.

| File | Indicator | Countries | Year |
|------|-----------|-----------|------|
| `snap_mortality_baseline.csv` | `CME_MRY0T4` | BRA, CHN, IND, MEX, USA | 2015 |
| `snap_vaccination_baseline.csv` | `IM_DTP3` | CHN, LKA, THA, VNM | 2015 |

### Why these series, countries and years

Measured, not assumed. The selection exists to keep routine UNICEF revision work
from reading as a test failure, without making REGR-01 blind to real breakage.

| | `IM_DTP3` | `CME_MRY0T4` |
|---|---|---|
| `obs_status` | **`E`** — estimated, 120/120 rows | **`A`** — normal, 120/120 rows |
| integer-valued | **120/120** | 0/120 |
| drift Jan→Aug 2026 | ETH **62 → 71 (14.5%)** | BRA 0.012%, USA 0.017% |
| revised | WHO/UNICEF WUENIC, annually in July | UN IGME, annually in Q1 |

**2015, not 2020.** The previous selection used 2020 on the argument that it was
"old enough to be stable". Ethiopia's DTP3 coverage for 2020 was then revised
62 → 71. COVID-era immunisation estimates are among the most heavily revised data
UNICEF publishes, so the premise was backwards. 2015 sits clear of that window.

**`CME_MRY0T4` keeps its indicator and gains countries.** `A`-status and
continuous, so revisions arrive as small fractions. It was never the churn
problem, and the structural tier does not move on revision — extra rows are free
coverage.

**`IM_DTP3` moves to the ceiling.** Every value is `E` (a model output,
re-estimated each round) and integer-valued, so one percentage point is the
smallest revision possible and its relative cost is entirely the base. At 2015:

```
NGA 42 = 2.38%    ETH 62 = 1.61%   <- the old fixture, churniest end
IDN 84 = 1.19%    IND 87 = 1.15%
USA 95 = 1.05%    BRA 96 = 1.04%
VNM 97 = 1.03%    CHN/THA/LKA 99 = 1.01%   <- and 99 has nowhere to go
```

`IM_DTP3` stays in the set on purpose: coverage data exercises a different path
from modelled rates, and dropping it to buy stability would buy it by deleting
the test.

### When a revision does land

You no longer have to remember to check. REGR-01 reports `REFRESH RECOMMENDED`
when drift passes `$qa_drift_advisory` (0.01) or the baseline passes
`$qa_age_advisory` (180 days), writes `advisory=1` into the verdict file, and
`run_qa.py --full --release` turns that into a non-zero exit — so a version bump
cannot quietly ship against superseded reference data.

## Schema

```
iso3,period,indicator,value,unit,tol,captured
BRA,2015,CME_MRY0T4,15.9633303724791,D_PER_1000_B,.25,2026-08-30
```

| column | meaning |
|---|---|
| `value` | the observation as the API returned it at capture time |
| `unit` | compared as a hard assertion — a unit swap is a 10× error |
| `tol` | the **"cannot be a revision"** threshold for this series. Deliberately loose (see below). Not a precision target |
| `captured` | capture date, reported by the test so baseline age is visible |

## How REGR-01 uses them

Three tiers, split by what each can actually guarantee:

| tier | check | fails on |
|---|---|---|
| **structural** | every baseline row must match; `unit` unchanged | renamed indicator, dropped dimension, wrong slice, key mismatch |
| **range** | `PCNT` ∈ 0–100; rates > 0 | decimal shift, unit swap, wrong series |
| **value** | `reldif` vs `tol` | magnitudes a revision cannot produce |

Drift **inside** the band is reported in the pass message, never failed.

The structural and range tiers do the real work, because they do not move when
an estimate is revised. The value tier is a backstop.

## Why `tol` is loose

Measured at the 2026-08-19 refresh, against the 2026-01-19 baseline:

| series | before | after | drift |
|---|---|---|---|
| BRA `CME_MRY0T4` | 14.871896 | 14.8736123724333 | 0.012% |
| USA `CME_MRY0T4` | 6.4687848 | 6.46987056849818 | 0.017% |
| IND `IM_DTP3` | 85 | 85 | 0% |
| **ETH `IM_DTP3`** | **62** | **71** | **14.5%** |

That ETH row is the whole argument. A 14.5% move is a genuine WUENIC revision,
independently confirmed against SDMX. Any band tight enough to be interesting
for a percentage series would fail on legitimate upstream work — so the value
check only catches what a revision cannot produce, and the structural and range
tiers carry the guarantee.

Current values: `0.25` for continuous rates, `0.50` for `PCNT`.

---

## What was wrong with the previous fixture

Recorded because several of these were mutually reinforcing — the design, the
code and this README each said something different, and no single one of them
was obviously wrong on its own.

### The premise was false

The old README argued 2020 was a safe year because it is *"old enough to be
stable (no longer provisional)"* and *"pre-COVID disruptions stabilized by
2020"*. Ethiopia's DTP3 coverage for 2020 was revised **62 → 71** between
January and August 2026. COVID-era immunization estimates are among the most
heavily revised data UNICEF publishes. The fixture was built on the assumption
that its numbers would not move, and they moved by 14.5%.

### Documented behaviour did not match implemented behaviour

| claim | reality |
|---|---|
| README: *"allows ±0.01 tolerance"* | code used `1e-6` — **10,000× tighter** |
| README: `USA 6.97`, `BRA 14.63` | CSV held `6.4687848`, `14.871896` |
| README: `IND 91.00%`, `ETH 87.00%` | CSV held `85`, `62` |
| README: *"Weekly: Automated CI runs REGR-01"* | **no CI runs Stata at all** — see `.github/workflows/README.md` |
| README + regen script: *"review with `git diff qa/fixtures/`"* | the CSVs are gitignored, so that diff is **always empty** |
| header: *"See `qa/REGR-01_PROPOSAL.md`"* | file does not exist |

Notably, had the code implemented the **documented** ±0.01, it would not have
failed on the mortality drift at all. The `1e-6` was a bug, not a decision.

### The comparison could pass while matching nothing

```stata
merge 1:1 indicator iso3 period using `baseline', keep(1 3) nogen
count if rdiff > 1e-6 & !missing(current_value) & !missing(baseline_value)
```

`keep(1 3)` discards baseline-only rows and the count excludes missing
`baseline_value`. A total key miss — renamed indicator, `period` returned as a
string, lowercased codes — left zero rows to compare, counted zero differences,
and reported **PASS**. Nothing asserted that any row had matched.

### `unit` was captured and then thrown away

The baselines carried `unit`, and the test did `keep indicator iso3 period
value` — dropping it before the merge. A per-1000 → per-100 switch is a 10×
value change that the fixture had the data to catch and did not.

### Smaller defects

- **No per-series tolerance.** One global threshold for a continuous rate and
  an integer percentage, which revise on completely different scales.
- **No provenance.** Nothing in the CSV recorded when it was captured; the only
  way to date the baseline was the zip's file timestamp.
- **Inconsistent column order** between the two baselines — `unit` in position
  3 in one, position 5 in the other.
- **`snap_multi_baseline.csv`** was generated by `regenerate_baselines.do`,
  documented here as a shipped baseline, **never read** by `run_tests.do`, and
  not present in the archive. Generating an artifact nobody consumes invited
  the belief that it was under test. No longer generated.

---

## When to update

**DO** update when:
- UNICEF publishes a revision (WUENIC and CME both revise annually)
- the API schema changes
- an indicator is deprecated

**DO NOT** update to make a red test green. Check the failure tier first:
a **structural** or **range** failure is a bug, not a revision, and refreshing
the baseline would bury it.

## How to update

```bash
cd stata/qa
stata /e do fixtures/regenerate_baselines.do
```

Then, because the loose CSVs are gitignored:

```bash
# compare the regenerated CSVs against what the archive currently holds
python -c "import zipfile;print(zipfile.ZipFile('fixtures/fixtures.zip').read('snap_mortality_baseline.csv').decode())"

# repackage and commit the ARCHIVE, not the CSVs
git add stata/qa/fixtures/fixtures.zip
git commit -m "chore: refresh REGR-01 baselines (reason: <revision>)"
```

Record the reason in the commit message. A refresh with no stated cause is
indistinguishable from hiding a regression.

## Maintenance

- **Before releases:** run `run_tests.do` and check REGR-01's reported drift.
- **Annually:** expect a refresh. CME and WUENIC both publish new rounds; the
  test reports `captured` so the baseline's age is visible in the output.
- **Not in CI:** no GitHub workflow runs Stata. REGR-01 only runs when someone
  runs it.

## Why these indicators and countries

**`CME_MRY0T4`** (under-5 mortality) — referenced by MULTI-01 and PERF-01,
continuous, high-value.
**`IM_DTP3`** (DTP3 coverage) — used by MULTI-01 for `wide_indicators`, and an
integer percentage, which usefully exercises a different value regime.

USA, BRA, IND, ETH span developed / Latin America / South Asia / Sub-Saharan
Africa and are unlikely to leave UNICEF databases.

Note the 2020 choice is now understood as a **trade-off**, not a safe default:
it is well-covered, but COVID-era estimates revise more than most.
