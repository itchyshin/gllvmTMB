# After Task | Masked Poisson structured ranks

## 1. Goal

Select Poisson ranks using the observed response cells in each unit.

## 2. Implemented

The selector validates observed cells against the native fit and scores
only the observed training and held counts. The fold rows record cell
and unit counts and retain diagnostics when a score is unavailable.

## 3a. Decisions and Rejected Alternatives

Fold fits use training responses. The two modeled kernels must remain
distinguishable for the free diagonals on their observed units in the
paired design.

## 4. Files Touched

The scoped changes cover the structured selector, the existing
regression tests, the rank reference and the executable tutorial.

## 5. Checks Run

Exact R source 23e48e643afb87b0150765837e6a325a2f2b2d01 passed the
structured, public structured and Tweedie tests. The ordinary ANOVA
tests passed with three optional skips. All four information-criterion rank
combinations and all 16 blocked scores were eligible on the fixture.
The direct comparison, shortcut and literal reader returned (1,1)
under blocked CV and refitted 195 observed cells.

## 6. Tests of the Tests

Changing a held response preserves the training parameters. A fold
with no held measurement and a fold with a confounded trait diagonal
keep their failure rows and withhold the winner.

## 7a. Issue Ledger

Matched held scores from Julia agree within 4.44e-12 when replayed
on the R predictive evaluator. Independent training fits differ by
up to 0.0235 log units in individual held scores.

## 8. Consistency Audit

An independent numerical review checked the normalized likelihood,
covariance ordering, observed-cell counts and training-only scoring.
The R reader confirmed the same fold counts at the exact revision.

## 9. What Did Not Go Smoothly

An adjacent NB1 regression caught a changed message for insufficient
training units. The existing wording was restored.

## 10. Known Residuals

Predictive calibration and rank recovery require separate checks.
The rank examples apply to a specific phylogenetic and ordinary
covariance model.

## 11. Team Learning

Check each trait's observed training supports both diagonal sources
and count the actual measurements used in each score.

Memory receipt: preserve the response mask in both the native fit
and every likelihood replay.

Golden Set: the four candidate pairs and 16 held folds, exact
shortcut, native tests and literal tutorial.

## 12. Cross-Product Coverage

This task covers the paired sparse-mask Poisson fixture. It does NOT cover
other response families or all mask geometries.
