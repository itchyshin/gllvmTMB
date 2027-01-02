# After Task: ten starts for small Gaussian fits

**Branch**: `claude/gaussian-starts-small` (follows PR 2294)
**Date**: `2026-12-28`
**Roles (engaged)**: Ada, with one independent reviewer

## 1. Goal

Small Gaussian data sets often have several optima, and three starts can stop at a poor one. The maintainer asked for ten starts on small data, advice on the help page, and the results on file.

## 2. Implemented

- Fits that use the exact Hessian search and have at most 1000 observations (traits times units) use 10 starts instead of 3.
- A number given through `gllvmTMBcontrol(n_init = )` is always kept. Fits with a loading ridge, `start_from` or `start_method` keep three.
- `loading_profile()` and `suggest_lambda_constraint(convention = "profile_retention")` refit with a fixed loading, which the exact search does not cover. Those refits now use at least as many starts as the original fit.
- Messages that suggested `n_init = 5` now suggest 20 when the fit already used five or more.

## 3. Files Changed

`R/gaussian-curvature.R`, `R/fit-multi.R`, `R/gllvmTMB.R`, `R/diagnose.R`, `R/loading-profile.R`, `R/suggest-lambda-constraint.R`, `man/gllvmTMBcontrol.Rd`, `NEWS.md`, `vignettes/articles/convergence-start-values.Rmd`, `tests/testthat/test-gaussian-curvature.R`, `dev/aireml-timing/`. No C++ change.

## 3a. Decisions and Rejected Alternatives

The limit comes from 6552 simulated fits with 30 starts each: 4 to 30 traits, 15 to 300 units, one to three axes, ML and REML. A fit counts as missed when it is more than 0.001 log-likelihood units below the best of its 30 starts.

| Observations | Fits | Missed, 3 starts | Missed, 10 starts | Mean extra time |
|---|---|---|---|---|
| up to 300 | 2232 | 61 (2.7%) | 17 (0.8%) | 0.5 s |
| 301 to 600 | 1440 | 24 (1.7%) | 9 (0.6%) | 1.1 s |
| 601 to 1000 | 1008 | 15 (1.5%) | 6 (0.6%) | 1.6 s |
| 1001 to 1500 | 720 | 5 (0.7%) | 1 (0.1%) | 2.3 s |
| over 1500 | 1152 | 6 (0.5%) | 4 (0.3%) | 3.1 to 7.6 s |

- A limit on units alone was tried first. The full results did not support it.
- Larger data are not free of the problem. One fit with 20 traits and 60 units stopped 27.5 units short with three starts. The limit balances few misses against a cost that grows with size.
- Times were measured on a busy shared machine and are rough.

Files: `starts_by_size.R`, `starts_by_size_fresh.R` (new seeds and sizes), their `_rows.txt`, and `starts_summary.py`. `starts_hard_cases.R` compares 3, 6 and 10 starts on 800 difficult fits. `false_edge.R` tested whether the misses were false edges at a zero variance; they were not.

The raw rows were dropped in favour of `dev/aireml-timing/starts_summary.md` and can be regenerated with `starts_by_size.R`, `starts_by_size_fresh.R` and `starts_hard_cases.R`.

## 4. Checks Run

- Full test suite on Totoro, one process per file: 1100 files, 49,535 passes, 34 failures in 8 files.
- Four of those files failed only because of how the test copy was set up, and pass on `main` and on this branch when rerun from a real git clone: `direct-marker-call-deprecations`, `gapclose-parity-ledger`, `interval-calibration-ci09`, `sigma-rename`.
- The other four reload the package from source, and failed because the compiled file looked out of date in the test copy: `bfgs-smoke-contract`, `g2c-replicated-pa-harness`, `g2d-six-species-harness`, `temporal-ar1-verify-runner`. All four pass once that is corrected.
- `R CMD check --as-cran` without tests, vignettes or the manual: no errors, three notes, and one warning about test lines that are already on `main`. The pkgdown site was not built.

## 5. Tests of the Tests

The reviewer removed the feature (4 failures) and the upper limit (1 failure). Their other changes showed that the exact limit and the three exclusions were untested. Tests at 1000 and 1005 observations and for each exclusion were added.

## 6. Consistency Audit

`bootstrap_Sigma()`, `check_identifiability()` and `select_lv()` also use ten starts per refit on small data, so they take longer: one bootstrap of 20 took 10.7 s instead of 4.9 s. Two different models can still get different numbers of starts by default. The help page says to set `n_init` in both before comparing them.

## 7. Roadmap Tick

None.

## 7a. GitHub Issue Ledger

Follows GLLVModels.jl issue 2172. No issue opened or closed.

## 8. What Did Not Go Smoothly

- The first full test run was invalid. Some tests reload the package from source, and one rebuilt the shared compiled file during the run. 600 files could not load it and still exited with status 0.
- Archives made on the Mac carried hidden `._*` files, which broke a later build.

## 9. Team Learning

Judge a parallel test run by its logs, not exit codes. Before it starts, make the compiled file newer than its sources and the `src` folder read-only.

## 10. Known Limitations And Next Actions

- Ten starts still miss some optima. The help page suggests `n_init = 20` for few units.
- Simulated data only.
- `anova()` and cross-validation were not checked for uneven starts.
