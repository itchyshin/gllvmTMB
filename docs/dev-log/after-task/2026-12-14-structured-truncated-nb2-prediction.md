## 1. Goal

Compare four latent-rank pairs by holding out whole groups of complete
positive counts in the replicated zero-truncated NB2 fixture.

## 2. Implemented

Both structured selectors estimate one size per trait on each training
fold. Repeated measurements share a fold. Every training set needs at
least two groups and a count above one for each trait. The selector
keeps missing scores and diagnostics and withholds a winner when a
required fold fails.

## 3a. Decisions and Rejected Alternatives

Each held score subtracts the training Laplace log likelihood from the
combined Laplace log likelihood at the native training estimates. Each
term uses its own conditional mode and signed observed curvature. The
positive-count normalizer enters both terms. Julia keeps the direct
source covariance factor for both calculations. R uses a small-rate
expansion after cancelling the leading positive-count mass.

## 4. Files Touched

The changes cover the structured selectors, package help, rank tutorials
and focused tests. The paired development record contains the fixed
controls, fitted points, fold scores and perturbations.

## 5. Checks Run

R `cce616848` and Julia `aac9a139d` scored all 16 combinations and
selected (0,2). Both refits used 400 cells and 29 free parameters. The
selected negative log scores were 1136.8839471 in R and 1136.7849089
in Julia. The R structured-selector regressions passed with two existing
opt-in heavy skips. Julia passed 156 focused assertions. The paired
Gaussian and grouped-binomial reader examples also ran through the
normal loaders and both fitting shortcuts.

## 6. Tests of the Tests

The automatic-rank shortcuts reproduced the comparison and selected
fit in both packages. Julia's fold tables were byte-identical.
Changing only held counts changed the scores and preserved the fitted
training sizes and parameters. A control with every count equal to one
in a training trait retains incomplete fold rows and withholds the
winner. For the fixed signed-curvature control, flooring the curvature
changes the combined likelihood by 0.00513 log units.

## 7a. Issue Ledger

The check log records the tested sources. The paired support matrix
records the validated family and source combination.

## 8. Consistency Audit

Julia reproduced the 16 held scores at R's training estimates within
`6.36e-11`. Astra 6.3 High used a fresh predictor-space calculation
to reproduce all 32 native scores within `6.40e-11`. Its 144 small-rate
checks used a high-precision positive-mass recurrence and agreed with
the R kernel's signed weights within `1.88e-12`. Agreement with quadrature across the
12 small controls was within 0.00695 log units for the Laplace score.
The fixed correlated control differed by 0.04421 log units when the
joint conditional score was replaced by a sum of separate scores.

## 9. What Did Not Go Smoothly

The first R failure-control test tried a rank with more free coordinates
than its two-trait covariance could identify. The corrected test uses
three traits. The fitted production code and the grid scores were the
same before and after that test change.

## 10. Known Residuals

The largest separately optimized difference was 0.099335 log-score
units in fold 3 for (0,2). The training log likelihoods at that pair
were -838.8171071 in R and -838.8396113 in Julia. The agreement at common
training parameters locates this difference in the fitted endpoints.
The package-specific rate and conditional precision checks also have
different numerical boundaries.

## 11. Team Learning

Whole-group training and joint prediction need the same normalized
positive-count density, including at observations equal to one.
Cross-checking the native training likelihood isolates disagreements
before the combined score enters a comparison.

Memory receipt: the operating contract and rank-selection ledger
supplied the evidence, ownership and compute boundaries.
Golden Set: outside the scope of this numerical checkpoint.

## 12. Cross-Product Coverage

The comparison covers complete zero-truncated NB2 counts with the log
link on the replicated two-source fixture. It does NOT cover masked
prediction, rank recovery, predictive calibration, or equivalence of
the separately optimized fits.
