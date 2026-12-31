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
