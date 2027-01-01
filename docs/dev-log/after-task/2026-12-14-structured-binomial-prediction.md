## 1. Goal

Compare structured ranks for held grouped-binomial counts and verify the
public fitting shortcut against the explicit selector.

## 2. Implemented

The selector records joint held-block scores from complete logit counts
with variable trial totals. The fitting shortcut uses the same selector
and returns its selected full-data fit.

## 3a. Decisions and Rejected Alternatives

The score subtracts the training Laplace likelihood from the joint
Laplace likelihood at the training estimates. Each likelihood finds its
own latent mode. The two likelihoods include their binomial normalizers.

## 4. Files Touched

The changes cover the structured selector, its focused tests and the
rank selection tutorial. The tutorial uses the existing forty-unit
grouped-binomial asset with four held blocks.

## 5. Checks Run

The selector passed 534 focused assertions with three legacy skips.
The four rank pairs scored 16 of 16 folds. R refit ranks (1,1) on
200 cells. R also scored all four repeated-measurement folds for
ranks (1,1) and refit on 400 cells. Shortcut and legacy tests passed
98 assertions.

## 6. Tests of the Tests

Held success and trial updates move the held score without changing the
training fit. Deliberately failed folds leave no winner. The shortcut
tests compare candidates, fold diagnostics and the selected fit with the
explicit selector, then force failure.

## 7a. Issue Ledger

The selector passed at `7135abf24`. The shortcut evidence is
recorded at `63506c6ec`. Both are local workflow changes.

## 8. Consistency Audit

An independent Astra 6.3 High review reconstructed all 16 held scores
at the native R parameters. A Terra 6.1 Medium review checked the
public shortcut arguments, failure handling and legacy paths.

## 9. What Did Not Go Smoothly

A standalone legacy test run needed the package namespace to expose its
internal helpers. It passed through the installed namespace.

## 10. Known Residuals

The two packages select the same ranks on this fixture. Candidate fold
scores can differ after independent optimization.

## 11. Team Learning

Splitting a count into measurements that share their predictor gives
a known offset from their binomial coefficients. This checks both
the trial layout and the held score.

## 12. Cross-Product Coverage

The paired grid covers complete grouped-binomial logit counts with two
covariance sources. This checkpoint does NOT cover Bernoulli prediction,
other links, missing cells or calibration.
