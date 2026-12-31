# Check-log: join of 19 input-check drafts

**Goal**: check that the joined drafts, with fixes, keep every call that worked on `main` at `309322dd8`.

**Commands** (Linux, R 4.6.1, `NOT_CRAN=true`): each test file was run with `testthat::test_file()` after `pkgload::load_all(compile = FALSE)`, on a build of the branch. Help pages: `roxygen2::roxygenise()`, version 8.1.2.

**Results**

- Full suite: 1,132 files, 60,056 expectations (skips included), 927 skips, 49 failures and 12 errors in 13 files.
- One of the 13, `test-extract-cutpoints-scores-repeatability-guards.R`, asserted a refusal that a fix removed. Corrected and rerun: 188 pass.
- Five need git history or an installed package, and pass once they have them: `test-bfgs-smoke-contract.R`, `test-g2e-information-diagnostic.R`, `test-g2f-pa-replication.R`, `test-gapclose-parity-ledger.R`, `test-m3-pilot-manifest.R`.
- Seven fail with the same counts on `main` in the same setup: `test-g2c-replicated-pa-harness.R`, `test-g2d-six-species-harness.R`, `test-interval-calibration-ci09.R`, `test-interval-calibration-claims.R`, `test-isdm-diagnostic-contract.R`, `test-plot-visual-snapshots.R`, `test-temporal-ar1-verify-runner.R`.
- `test-input-guards-keep-valid-calls.R`: 9 expectations pass on `main` and here; all 4 tests error on the drafts joined without the fixes.

**Not run**: `R CMD check`, macOS and Windows, tests that need `GLLVMTMB_HEAVY_TESTS=1`.

**Claim boundary**: input checks only. No change to validation status or to any likelihood.

## Second review of the same drafts (31 December)

Fixes from a separate review of the drafts were ported where the branch did not already have them.

- Linux, R 4.6.1, `NOT_CRAN=true`, `GLLVMTMB_HEAVY_TESTS=1`, installed package, one R process per file.
- 408 test files that call the changed functions: 31,136 pass, 3 fail, 0 errors, 73 skips. The 3 failures are in `test-plot-visual-snapshots.R`, which also fails on `main`.
- Not run: the other test files, `R CMD check`, macOS and Windows.

## Owner choices applied (31 December)

Numeric and factor anchors are accepted when name and row position agree. Extra coordinate columns, `TRUE`, label-matched factor and text axis numbers, any `digits` that `print()` takes, fractional `digits` in the rotated-loadings plot, and matrix or array forms of several single values are accepted again. The other refusals are listed in `NEWS.md`.

- Linux, R 4.6.1, `NOT_CRAN=true`, `GLLVMTMB_HEAVY_TESTS=1`, installed package, one R process per file, one thread each.
- The new tests were run first on the previous head: 8 errors in `test-input-guards-keep-valid-calls.R` and `test-lambda-confirmatory-constraint-guards.R`.
- 225 test files that name a function changed here. Outdated refusal assertions were corrected and those files rerun. `test-plot-visual-snapshots.R` keeps its 3 known failures (also on `main`).
- `test-m2-2b-binary-cis-extractors.R` failed 2 expectations once in the batch run and also once on the previous head; 4 reruns here and 1 on `main` passed (29 expectations).
- Not run: the other test files, `R CMD check`, macOS and Windows.

## 2026-12-31: restores after review

Restored `main` behaviour for empty `anchor_traits`, argument names in
`fixed_effect_priors()`, named confidence levels, text (unit simulator) and
1 x 1 matrix counts, and unusable `title`/`max_rows`. The new tests failed
before the code changed (5 failures, 3 errors). Linux, heavy-gated, one
thread: guard files pass on the final code; `plot-visual-snapshots` keeps the
3 failures that `main` has.
