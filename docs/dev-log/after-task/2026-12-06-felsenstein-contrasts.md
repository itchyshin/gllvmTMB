# Felsenstein contrasts for rooted binary trees

## 1. Goal

Add the Brownian tree transform for parity row `jonly_felsenstein` and verify it on a shared unequal-edge tree.

## 2. Implemented

The helper walks the tree from tips to root. At an internal node it returns the difference of the two child centroids, with variance `t_left + t_right` under unit Brownian diffusion. The parent centroid weights are `t_right / (t_left + t_right)` and `t_left / (t_left + t_right)`. Its extended length is the sum of its own edge length and `t_left * t_right / (t_left + t_right)`. Each two-child substitution has determinant magnitude one.

## 3a. Decisions and Rejected Alternatives

The helper takes an `ape::phylo` tree. Tests pass the same integer topology to Julia `make_phy()` so signs and row order are reproducible. Package exports and site navigation have active work in other lanes. An export is a maintainer decision.

## 4. Files Touched

- `R/felsenstein-contrasts.R`
- `tests/testthat/test-felsenstein-contrasts.R`
- `docs/dev-log/check-log.d/2026-12-06-felsenstein-contrasts.md`
- `docs/dev-log/after-task/2026-12-06-felsenstein-contrasts.md`

## 5. Checks Run

The check-log entry records the focused test, package checks and Julia source. The R test ran 17 assertions and passed each one. Its independent checks used `ape::vcv.phylo()` and `determinant()`.

## 6. Tests of the Tests

The test rejected the missing helper before implementation and detected a deliberate contrast sign reversal with the implementation loaded.

## 7a. Issue Ledger

GLLVModels.jl parity scorecard PR #1649, row `jonly_felsenstein`. The row status and roadmap chip are unchanged.

## 8. Consistency Audit

Tip naming and branch validation come from the existing R phylogeny utilities. The helper returns unscaled contrasts and their variances. Its transform orders children by node ID and uses tree tip labels for columns. The public function and reference documentation are pending the export decision.

## 9. What Did Not Go Smoothly

The initial zero-edge test used a zero-length tip attached to the root, which the shared validator already refuses. The test now uses a zero internal edge to reach the new positive-edge check.

## 10. Known Residuals

The helper is internal. The proposed export and its reader-facing documentation are subject to review.

## 11. Team Learning

Memory receipt: the gllvmTMB LOAD-FIRST manifest and lane preflight shaped source pinning and file ownership. A covariance check alone cannot detect sign or row-order changes, so exact comparison with Julia is also required.

Golden Set: outside this bounded tree-helper change.

## 12. Cross-Product Coverage

Covers: deterministic internal R contrast and centroid calculations for bifurcating Brownian trees with positive edges. The test includes a non-ultrametric tree and fixed root.

Does NOT cover: formula integration, model fitting, polytomies, zero-length edges, or relaxed branch rates.
