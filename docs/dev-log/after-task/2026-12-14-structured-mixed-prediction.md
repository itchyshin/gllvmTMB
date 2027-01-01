## 1. Goal

Compare covariance ranks for held groups containing Gaussian and Poisson
traits in the same model.

## 2. Implemented

The named selector scores complete mixed responses and keeps the fold
results. When the comparison is complete, the fitting shortcut returns
the selected full-data fit.

## 3a. Decisions and Rejected Alternatives

Approximate each joint held-block log density by subtracting the
training Laplace likelihood from the full likelihood. Both terms use
the training estimates, including the shared Gaussian residual SD.
Each likelihood has a separate conditional mode.

## 4. Files Touched

The changes cover the structured selector, focused tests, rank selection
tutorial and development records.

## 5. Checks Run

`f1a3629d9` passed 606 focused assertions. The shared
fixture scored four candidates across four folds. The selected (1,1)
fit used all 400 cells. Three legacy heavy cases were skipped.

## 6. Tests of the Tests

Separate reruns perturb the held Gaussian and Poisson responses at one
fold and rank pair. The fitted training state is identical and the held
score changes in each case. Failed folds leave no winner.

## 7a. Issue Ledger

The development log records the tested source revision and scores.

## 8. Consistency Audit

Astra 6.3 High independently checked six small fixed-point scores and all
16 held scores at native R training estimates. The largest package
difference at those estimates was `1.17e-11`.

## 9. What Did Not Go Smoothly

The largest held score gap after independently optimizing the two
packages was about 3.117 units at rank (0,1). Both packages chose (1,1).

## 10. Known Residuals

The verified design uses complete replicated measurements with whole
groups assigned to folds. The packages use different convergence checks.

## 11. Team Learning

Testing both kinds of held changes detects leaks that a perturbation of
only one response type could miss.

## 12. Cross-Product Coverage

This check covers replicated Gaussian identity and Poisson log responses.
It does NOT cover mixed predictive masks, other mixtures, predictive
calibration or rank recovery.
