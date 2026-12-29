# After Task: exact second derivatives for simple Gaussian fits

**Branch**: `claude/gaussian-curvature-2172`
**Date**: `2026-12-28`
**Roles (engaged)**: Ada, with one independent reviewer

## 1. Goal

Make simple Gaussian ML and REML fits faster without changing the model. The maintainer chose "REML and ML, on by default, draft PR" after seeing the trials in `docs/dev-log/plans/2026-12-28-gaussian-reml-curvature-plan.md`.

## 2. Implemented

- `nlminb()` gets the exact Hessian for a complete, unweighted Gaussian response with one ordinary `latent()` term as the only covariance term, with or without Psi.
- Before use, the same formulas must reproduce TMB's gradient at a point near the start. If they do not, the ordinary search runs.
- If the new search errors or does not converge, the ordinary search runs from the same start and the better result is kept.
- `gllvmTMBcontrol(gaussian_hessian = FALSE)` gives the earlier search. `fit$opt$gaussian_hessian` records what happened.

This is Newton's method on the exact likelihood, not AI-REML.

## 3. Files Changed

`R/gaussian-curvature.R` (new), `R/fit-multi.R`, `R/gllvmTMB.R`, `man/gllvmTMBcontrol.Rd`, `NEWS.md`, `tests/testthat/test-gaussian-curvature.R` (new), `tests/testthat/test-julia-bridge.R` (argument order), `dev/aireml-timing/`. No C++ change.

## 3a. Decisions and Rejected Alternatives

- Exact Hessian rather than average or expected information: about as fast, and the most reliable in the trials. Expected information often failed to converge.
- Admission by the names of the free and random parameter blocks, plus the gradient check, rather than a list of flags. A new model term adds a block and is refused without anyone updating a list.
- Not covered, by choice: missing cells, weights, other covariance terms, priors, penalties, bounds, and responses with an SD below 1e-3.

## 4. Checks Run

- All 1100 test files, longer tests included, on Totoro in 60 parallel parts plus single reruns of files that gave no result in the parts: about 49,000 assertions pass. Failures remain in `test-gapclose-parity-ledger.R` (needs a local Julia ledger), `test-direct-marker-call-deprecations.R`, `test-sigma-rename.R` and `test-interval-calibration-ci09.R`; each fails the same way on `main`. `test-isdm-diagnostic-contract.R` failed only under the parallel runner, which passes a relative script path, and passes alone. `test-lme4-style-weights.R` has one error when run against an installed package, on `main` too.
- New test file: 61 assertions pass.
- `R CMD check --as-cran` on Totoro, without tests (run separately), vignettes or PDF manual, because pandoc and eight suggested packages are missing there: 0 errors, 1 warning, 3 notes. The warning is that tests use `cluster` and `survival` without declaring them, which `main` also does. The notes are about the missing vignette index, pandoc and a compiler flag of that machine. The pkgdown site was not built.

Whole default fits with standard errors, seconds, optimised build, one thread, two simulated datasets per size (200 units, 2 axes):

| Traits | REML before | REML after | ML before | ML after |
|---|---|---|---|---|
| 10 | 4.3, 4.5 | 0.8, 0.9 | 2.2, 2.4 | 1.1, 1.1 |
| 20 | 9.9, 19.2 | 2.5, 3.0 | 5.0, 5.9 | 3.2, 2.9 |
| 40 | 51.2, 51.2 | 9.1, 8.2 | 13.6, 14.4 | 9.3, 9.3 |

The machine was busy, so read these as ratios. In every pair the objectives agree within 1e-6. At 40 traits the earlier REML search ended with convergence code 1 both times.

Large models, one start, no standard errors: at 250 traits ML took 8.0 s against 6.8 s, so the size limit is 1000 parameters. At 180 traits the reviewer found REML slower, so REML also has a work limit. Between those limits the new search was faster in every case tried.

Hard cases (`hard_compare.R`, rows in `hard_compare_rows.txt`): 400 small datasets with 4 to 8 traits and 15 to 60 units. With Psi, 800 fits: the new search ended more than 1e-4 log-likelihood units lower than the old one in 12 and higher in 7, by up to 4.0 units lower. Judged against the best optimum found by any run, the old search missed it in 15 and the new one in 19. With 15 starts the new search missed it in 1. Without Psi, 266 fits: no differences. One fit fell back. The reviewer's own 134 datasets gave 7 lower and 3 higher. Together these lean slightly towards the old search but do not show a clear difference.

## 5. Tests of the Tests

The derivative test compares gradient and Hessian with TMB for four formulas under ML and REML, at a point away from the optimum. The reviewer broke the Hessian in eight ways and the tests failed each time. A 30-trait test covers the crash described in section 8. Other tests force a wrong gradient and a broken Hessian and check the refusal and the fallback.

## 6. Consistency Audit

`rg -n 'gllvmTMB_run_nlminb\\(|run_one\\(' R/`: every call was read. Refits on a changed objective and penalised fits do not get the Hessian. The help page, NEWS and the argument-order test were updated; no other page lists the control arguments.

## 7. Roadmap Tick

N/A.

## 7a. GitHub Issue Ledger

GLLVModels.jl issue 2172 is the source. No issue was opened, closed or commented on.

## 8. What Did Not Go Smoothly

The first timings used a `pkgload` build, which compiles without optimisation, and showed no gain. They were discarded and rerun on an installed build.

The independent review found that the first version stopped with an error for some fits with more than about 20 traits and no trait-specific mean, for example `y ~ 1 + latent(...)`. `qr()` returned NaN for a design with many equal columns. It now uses a singular value decomposition of the distinct columns, and an error while preparing the Hessian leaves the ordinary search in place.

The first full test run left `NOT_CRAN` unset and skipped the longer tests. It was repeated with them.

## 9. Team Learning

Time TMB code only on an installed build.

## 10. Known Limitations And Next Actions

- With maximum likelihood, standard errors now take most of the time. Faster standard errors would be separate work.
- Small datasets can have several local optima. Neither search always finds the best one.
- All data here are simulated.

## Addendum: axis signs (found by the PR checks)

`test-scale-equivariance.R` failed on GitHub and passed on Totoro. The sign of a latent axis is arbitrary, several starts often reach the same optimum, and rounding decided which one was kept. The ordinary search shares this: it reversed an axis between response scales in 2 of 4 datasets tried. The new search now points every axis the way of the fit's first start. Between response scales, axes reversed in 10 of 160 comparisons before the change and in none after it. The test that failed was not changed. A new test reverses an axis on purpose and fails without the fix. Of the 209 test files that use Gaussian fits with loadings or scores, 197 had finished on Totoro without a failure when the fix was pushed.
