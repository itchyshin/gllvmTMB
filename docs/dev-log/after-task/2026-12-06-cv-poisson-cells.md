# Poisson cell-fold CV scores

## 1. Goal

Add a native R score summary for the Poisson cell-fold part of `jonly_cv` and compare it with Julia on the same held-out cells.

## 2. Implemented

The helper reuses `.cv_run()` to refit and score masked Poisson cells. It sums fold log scores and weights fold MSEs by their scored cell counts. Failed, degenerate, and incomplete folds prevent pooled metrics.

## 3a. Decisions and Rejected Alternatives

The first slice takes a fitted R model and limits MSE to Poisson counts. Grouped binomial uses proportions in the existing R driver and counts in Julia. The shared reference uses explicit cell assignments because the two fold builders differ by design. The public name and return structure are maintainer decisions.

## 4. Files Touched

- `R/cv-poisson-cells.R`
- `tests/testthat/test-cv-gllvm-cell-parity.R`
- `docs/dev-log/after-task/2026-12-06-cv-poisson-cells.md`
- `docs/dev-log/check-log.d/2026-12-06-cv-poisson-cells.md`

## 5. Checks Run

The check log records the package tests and the exact-source Totoro reference. The pooled conditional log score was approximately `-41.86443` and the pooled count MSE was `2.758204`.

## 6. Tests of the Tests

The initial test reached the existing R fold builder and failed at the missing helper. The fixture's unequal fold sizes distinguish cell-weighted MSE from a mean of fold MSEs. A zero-scored fold checks that pooling stays unavailable.

## 7a. Issue Ledger

GLLVModels.jl scorecard PR #1649, row `jonly_cv`. The scorecard and roadmap are unchanged.

## 8. Consistency Audit

The wrapper uses the original driver without changing its fold masks, convergence rules, or scoring code. It preserves per-fold diagnostics and does not introduce a public export.

## 9. What Did Not Go Smoothly

A first fixture had equal fold sizes. Trimming one site yielded folds of 8, 7, and 7 and allowed the test to distinguish weighting schemes.

## 10. Known Residuals

The numeric reference uses two Poisson intercepts, with no latent variables. Other families, site and species folds, and held-out residuals require separate checks. The API remains internal.

## 11. Team Learning

Memory receipt: the gllvmTMB LOAD-FIRST manifest and file-scoped lane preflight kept this change separate from the CV driver and the release surface.

Golden Set: outside this focused CV score addition.

## 12. Cross-Product Coverage

Covers: held-out cell folds, Poisson count MSE, conditional plug-in log score, and unusable-fold reporting.

Does NOT cover: marginal log prediction, randomized residuals, other response families, or block splits.
