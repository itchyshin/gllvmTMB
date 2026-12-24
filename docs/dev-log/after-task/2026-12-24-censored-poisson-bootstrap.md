# After Task: censored_poisson bootstrap refits re-decide censoring

**Branch**: `cursor/issue-2177-censored-poisson-bootstrap-1224`
**Date**: `2026-12-24`
**Roles (engaged)**: Curie / Fisher / Rose / Emmy

## 1. Goal

Fix GitHub issue #2177: parametric bootstrap refits of a `censored_poisson()` fit reused the original censoring indicator, so a zero draw on a previously censored row aborted the refit, and a draw below the stored limit was treated as right-censored.

## 2. Implemented

`.bootstrap_response_setup()` now stores the per-row `censored_poisson` mask and `cens_limit`. `.bootstrap_response_data()` re-applies each originally censored row's stored limit and sets the second response column to 1 only when the simulated count still reaches that limit. A draw below the limit, including zero, is refitted as an ordinary uncensored count. Binomial two-column handling and all-uncensored `censored_poisson()` fits are unchanged.

The issue's minimal repro on `origin/main` failed 40 of 40 refits with `a right-censored row (censored = 1) needs a censoring limit y >= 1`. After the fix the same call returned `n_failed = 0`.

## 3. Files Changed

- `R/bootstrap-response.R`
- `tests/testthat/test-bootstrap-censored-poisson-response.R`
- `NEWS.md`
- `docs/dev-log/after-task/2026-12-24-censored-poisson-bootstrap.md`

No roxygen, Rd, vignette, formula grammar, or likelihood change.

## 3a. Decisions and Rejected Alternatives

Decision: re-apply the stored row-level limit already used by `simulate()`.
Rationale: `simulate()` draws a latent Poisson count and caps originally censored rows at `cens_limit`. The refit must then treat a count below that limit as uncensored.
Rejected alternative: abort bootstrap whenever any row is censored. That would leave a working simulate/refit path unused.
Rejected alternative: infer a global detection ceiling and censor originally uncensored rows that later exceed it. Uncensored rows store `cens_limit = 0`, so that ceiling is not on the fitted object.
Confidence: high for the two failure modes in #2177.

## 4. Checks Run

Environment: `OPENBLAS_NUM_THREADS=1`, `OMP_NUM_THREADS=1`, `TMB::openmp(1)`, `NOT_CRAN=true`.

Reproduction on `origin/main` (`77fe55fa5`), issue example with `n_boot = 40`, `seed = 11`:

```
n_failed: 40  n_boot: 40
Every bootstrap refit failed (40 of 40) ... a right-censored row (censored = 1) needs a censoring limit `y >= 1`.
```

Same call after the fix:

```
n_failed: 0  n_boot: 40
finite ci_lower: TRUE
```

`pkgload::load_all()` then `testthat::test_file()`:

- `tests/testthat/test-bootstrap-censored-poisson-response.R`: 9 tests, 0 failed, 49 passing expectations
- `tests/testthat/test-bootstrap-binomial-response.R`: 6 tests, 0 failed, 69 passing expectations
- `tests/testthat/test-censored-poisson.R`: 15 tests, 0 failed, 26 passing expectations
- `tests/testthat/test-bootstrap-isdm-response.R`: 1 test, 0 failed, 7 passing expectations
- `tests/testthat/test-1748-censored-poisson-tail.R`: 5 tests, 0 failed, 242 passing expectations

Total: 0 failed, 393 passing expectations.

The new test file was also run against `origin/main`'s `R/bootstrap-response.R`: 21 failed expectations, including reused indicators on zero and below-limit draws, and `bootstrap_Sigma()` refit failure.

Not run: full `devtools::test()`, `devtools::check()`, `pkgdown::check_pkgdown()`. `docs/dev-log/check-log.md` was left untouched as instructed.

Stale-wording scans:

```
rg "\\bS_B\\b|\\bS_W\\b|\\\\bf S" NEWS.md R/bootstrap-response.R tests/testthat/test-bootstrap-censored-poisson-response.R
rg "gllvmTMB_wide" NEWS.md
rg "meta_known_V" NEWS.md
rg -n "gllvmTMB\\(" tests/testthat/test-bootstrap-censored-poisson-response.R
```

The first pattern had no hits in the touched source or test files. Historical NEWS hits for `gllvmTMB_wide` and `meta_known_V` are pre-existing. Every new long-format `gllvmTMB()` call in the test file passes `trait =`.

## 5. Tests of the Tests

Failure-before-fix: the new tests failed against the unfixed helper (21 failed expectations). Boundary: zero draws on previously censored rows, draws below the stored limit, draws that still equal the limit, and an all-uncensored `censored_poisson()` fit. Feature combination: `bootstrap_Sigma()` plus the shared `.bootstrap_response_data()` path used by the other bootstrap wrappers.

## 6. Consistency Audit

Binomial bootstrap tests still pass, so two-column trial reconstruction is unchanged. Original censored responses round-trip through `.bootstrap_response_data()`, which keeps the internal CV refit path aligned with the fitted indicator. NEWS states the behaviour change in plain language and cites refs #2177.

## 7. Roadmap Tick

N/A. No ROADMAP row changed.

## 7a. GitHub Issue Ledger

Inspected: [#2177](https://github.com/itchyshin/gllvmTMB/issues/2177) (this fix) and related [#1987](https://github.com/itchyshin/gllvmTMB/issues/1987) (`simulate()` draws below the limit on originally censored rows). No issue comment, close, or new issue.

## 8. What Did Not Go Smoothly

The cloud image had no R, so the package and test dependencies had to be installed before the repro could run. `testthat::test_file()` against the installed package could not see unexported helpers until `pkgload::load_all()`.

## 9. Team Learning

Curie: the regression tests pin both #2177 failure modes on reconstructed refit data, not only on `n_failed`.
Fisher: reusing the original indicator censors counts that the new draw observed exactly, which biases intercepts upward; the tests check the indicator, which is the source of that bias.
Rose: binomial two-column bootstrap tests remain the guard that this change did not rewrite failure counts.
Emmy: the fix belongs in the shared response helpers, so every bootstrap and refit caller gets the same indicator.

## 10. Known Limitations And Next Actions

Originally uncensored rows still have no stored detection ceiling (`cens_limit = 0`). A later draw on such a row is left uncensored, matching `simulate()`. A global or user-supplied per-row ceiling for every observation is a separate change. Interval coverage for `censored_poisson()` bootstrap remains uncertified.

Needs you: review the draft PR for #2177.
