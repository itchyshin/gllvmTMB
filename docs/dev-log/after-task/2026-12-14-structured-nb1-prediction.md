## 1. Goal

Compare four rank pairs for two covariance components by holding
out whole groups of complete NB1 counts with a log link.

## 2. Implemented

The structured selectors estimate one dispersion per trait from
each fold's training data. A training set needs at least two groups
and at least one positive count per trait. The comparison preserves
failed folds and withholds a winner when a required score is missing.

## 3a. Decisions and Rejected Alternatives

For a mean of `mu` and dispersion `phi`, the negative binomial
size is `mu / phi` and its probability is `1 / (1 + phi)`. The
score subtracts the training Laplace log likelihood from the
joint Laplace log likelihood. Both terms use the training estimates
and each solves its own conditional mode. Curvature for an individual
count can be negative. The final curvature matrix uses signed
contributions and must be positive definite.

## 4. Files Touched

The changes cover the structured selectors, focused tests and
rank-selection tutorials. The paired development record contains the shared drivers, saved
training estimates, holdouts, refits and shortcut checks.

## 5. Checks Run

Both packages scored all 16 folds and selected ranks (1,2),
refitting on 400 observations with 34 free parameters. The selected
negative log scores were 1122.3001796 in R and 1122.3744846 in Julia.
R passed 751 focused selector assertions with five existing opt-in
skips. Julia passed 296 focused assertions. Each shortcut reproduced
its package's grid and selected fit. The paired Gaussian and
grouped-binomial tutorials also replayed through both entry points.

## 6. Tests of the Tests

Changing held counts changed both packages' scores and preserved
their training counts, dispersions and fitted parameters. R retained
all 16 failed scores in a control with a zero-count training trait.
Julia also checked failure when a training trait has no positive counts.
The fixed-point comparison includes a correlated case where flooring
negative cell curvature changes the Laplace log likelihood by
`4.95e-4`. For a separate control, summing individual held log
probabilities changes the score when cells share a random effect.

## 7a. Issue Ledger

The local package check log records the source. The paired support
matrix records the checked response and source combinations.

## 8. Consistency Audit

On 12 fixed examples the paired kernels agreed with the independent
calculation to within `3.90e-12` in log likelihood. Gaussian quadrature
gave a maximum observed Laplace held-score difference of 0.00610.
The independent group-coordinate calculation reproduced all 32
native held scores within `9.36e-11`. Julia matched all 16 held scores
at R's training parameters within `9.42e-11`.
Astra 6.3 High independently repeated the 32 native calculations
with rising factorial sums and a group-coordinate mode solve.
The largest discrepancy in a held score was `9.35e-11`. A separate
Gaussian integration reproduced all 12 joint quadrature references
to `1.5e-13` on the log scale.

## 9. What Did Not Go Smoothly

The first R eligibility control hit the covariance rank coordinate
guard. Using three traits gave a valid covariance structure for the
requested ranks and reached the blocked-fold checks.

## 10. Known Residuals

The scores compare predictive log masses under a Laplace
approximation. The largest separately optimized fold score
difference was 0.782315. The next best rank pair in both packages
was (1,1), with a higher negative log score by 0.241272 in R
and 0.010215 in Julia.
Rank zero retains a free phylogenetic variance for each trait.
In one Julia training fit at ranks (0,2), three of those variances
were exactly zero in floating point and two were below `2.3e-14`.

## 11. Team Learning

A negative single-cell curvature need not make the joint
conditional mode unusable. Evaluate curvature after combining
the signed contributions with the latent Gaussian precision.

Memory receipt: the operating contract and rank-selection check
ledger supplied the scope, preflight and compute bounds.
Golden Set: outside the scope of this numerical checkpoint.

## 12. Cross-Product Coverage

The comparison covers complete NB1 log-link counts on the tested
two-source replicated model with whole-group folds. It
does NOT cover masked NB1 prediction, other NB1 structures, rank recovery
or predictive calibration.
