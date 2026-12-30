## 1. Goal

Compare phylogenetic and nonphylogenetic covariance ranks for complete
Bernoulli logit responses using whole-group holdouts.

## 2. Implemented

Both named selectors fit the training observations for each required
fold. Each package applies its Bernoulli loading and saturation checks
to the training fit and again to the selected full-data refit. An
incomplete comparison retains fold messages and withholds the winner.

## 3a. Decisions and Rejected Alternatives

Use a joint held-block score at the fitted training parameters. Subtract
the training Laplace log likelihood from the joint training and held
Laplace log likelihood, solving a separate conditional mode for each.
In R, plain numeric or logical 0/1 columns identify Bernoulli data. In
Julia, omit the trial matrix or supply a matrix of ones. Grouped inputs
retain their trial-count requirements.

## 4. Files Touched

The changes cover the structured rank selector, focused tests and
reader documentation.

The paired coevolution development record contains the fixed-point
comparisons, native training estimates, complete grids and shortcut
checks.

## 5. Checks Run

R `bfba078cf` passed 623 focused assertions with three heavy legacy
skips. Julia `9795967d7` passed 250 focused assertions. Both scored
four rank pairs across four whole-group folds, with 300 training and
100 held cells per fold. Both refit ranks (1,2) using 400 cells and
29 free parameters. The fitting
shortcuts reproduced the full grid and the selected fit in each package.

## 6. Tests of the Tests

Changing a held binary outcome changed the score and preserved the
training estimates in both packages. A one-class training trait left
failed fold rows without a winner. A separate native R example scored
both folds, retained the chosen ranks and withheld the refit after
the full-data loading diagnostic failed.

## 7a. Issue Ledger

The development check log records the source revision and scope.

## 8. Consistency Audit

Astra 6.3 High independently solved the predictor-space mode and
recomputed the held-block likelihoods. At 16 native R training points,
the largest difference from the independently calculated held score
was `1.28e-12`. The fixed-point quadrature replay included a correlated
control. Separately optimized fold scores differed by up to `2.38e-5`.
In Julia, review verified the refit guard in source and an injected
failure test. R also has a native Bernoulli refit failure receipt.

## 9. What Did Not Go Smoothly

The first R test expected a selected fit on a small fixture whose
full-data refit triggered the existing runaway-loading check. The
positive test now uses the shared replicated fixture. The original
fixture verifies that this diagnostic still withholds the fitted model.

## 10. Known Residuals

Both packages use a Laplace approximation and retain their own native
loading and convergence checks. The maximum gap from quadrature was
0.00803 in the nine small fixed-point cases.

## 11. Team Learning

Inspect the fold comparison and the selected full-data fit separately.
A complete grid can support a rank choice even when the final refit
fails a diagnostic.

Memory receipt: the canonical operating contract and the rank-selection
check log supplied the ownership, compute limits and fixture baseline.
Golden Set: outside this numerical checkpoint's scope.

## 12. Cross-Product Coverage

This comparison covers complete 0/1 logit responses with replicated
measurements assigned to whole-group folds. It does NOT cover missing
responses, other links, predictive calibration or rank recovery.
