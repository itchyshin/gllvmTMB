# Replicated Brownian relaxed-clock fit

## 1. Goal

Add a native R fit for replicated complete Brownian data and compare rate shrinkage and boundary flags on `jonly_relaxed_clock`.

## 2. Implemented

Each branch increment has variance equal to the product of branch length and rate. A Gaussian conditional solve with the root fixed at zero gives posterior branch second moments summed across replicates. The conditional maximizer shrinks the log rates toward their common prior mean. Free hyperparameters follow Julia's unshrunk-rate moment matching and leaf reconstruction updates.

## 3a. Decisions and Rejected Alternatives

Use the prototype's conditioned-node calculation and return rates in `tree$edge` order. The R fit takes `ape::phylo` and checks tip order when row names are supplied. The dense solve is intended for small trees. The iteration cap, numerical threshold and variance floors mirror Julia's defaults. Pinned variances never count as boundary estimates.

## 4. Files Touched

- `R/relaxed-clock-replicated.R`
- `tests/testthat/test-relaxed-clock-replicated.R`
- `docs/dev-log/after-task/2026-12-06-relaxed-clock-replicated.md`
- `docs/dev-log/check-log.d/2026-12-06-relaxed-clock-replicated.md`

## 5. Checks Run

The check log records the R tests and exact-source Julia comparison. With pinned variances, both fits stopped after 76 iterations and agreed on rates and the checked posterior states. The 128-replicate case estimated the prior variance away from its floor.

## 6. Tests of the Tests

The tests first failed at the missing fit. They separately verify both variance boundaries and require a converged interior fit when the parameters are pinned. The zero-data fixture checks that a numerical floor never counts as an interior solution.

## 7a. Issue Ledger

GLLVModels.jl scorecard PR #1649, row `jonly_relaxed_clock`. The scorecard and roadmap are unchanged.

## 8. Consistency Audit

The R comparison remaps Julia's edge and node order explicitly. The output trace is the same surrogate used to stop the Julia iteration. The learned rates remain on the variance-per-branch-length scale.

## 9. What Did Not Go Smoothly

The independent simulated recovery case needed 518 iterations to meet the increment threshold. Its test requests an 800-iteration budget. The fitter's default cap and stopping threshold are unchanged. Independent review also reproduced apparent convergence on all-zero pinned data with tiny branches. The R fit now requires a nonzero response scale before certifying convergence.

## 10. Known Residuals

The fit uses a dense solve. Broad tree sizes, missing values, branch-rate intervals, and the two separate Julia functions listed alongside `fit_relaxed_clock` in the scorecard need further work.

## 11. Team Learning

Memory receipt: the gllvmTMB LOAD-FIRST manifest guided the source-bound comparison, and file preflight kept the fit out of the existing tree precision and release code.

Golden Set: outside this bounded tree fit.

## 12. Cross-Product Coverage

Covers: complete replicated data, root-conditioned Brownian moments, rate shrinkage, pinned variances, free variance updates, and variance floors.

Does NOT cover: missing observations, an estimated root state, latent GLLVM factors, calibrated intervals, or single-realization recovery claims.
