# After Task | Masked grouped-binomial structured ranks

## 1. Goal

Fit structured grouped-binomial candidates while preserving the
trial total for each observed response.

## 2. Implemented

A grouped logit cell with a missing success or failure is excluded.
Blocked folds report observed response cells, units, trial totals
and successes. The fit verifies those cells before scoring.

## 3a. Decisions and Rejected Alternatives

Each fold fits the observed training responses. A rank-zero
independent source contributes trait SDs. Its observed link-scale
SD is checked without comparing the independent SDs as loadings.

## 4. Files Touched

The structured selector, its regression tests, reference page and
existing rank tutorial contain the changes.

## 5. Checks Run

At ce6b8114daf67076fe974dd6203d4037f47b1b12 the structured, public
structured and Tweedie regressions pass, including the two heavier
missing-data checks. Four information-criterion fits and all 16
held-group scores qualify on the frozen fixture. The shortcut and
literal tutorial refit (1,1) on 195 observed cells.

## 6. Tests of the Tests

A held denominator change alters the held score while preserving
the training fit. A fold with no observed held response retains zero
trial totals and withholds the winner.

## 7a. Issue Ledger

Native inclusion and drop modes retain the same pairs and select
the same rank. Independently fitted held scores differ by at most
0.000072 log units for these two modes.

## 8. Consistency Audit

The R predictive evaluator reproduced the 21 supplied Julia endpoints.
The independent numerical audit verified the binomial normalizer and
measured trial and success totals.

## 9. What Did Not Go Smoothly

The initial native loading-ratio warning compared very different
independent trait SDs. The selector now applies its projected SD
check on the paired diagonal fit. The final tutorial emits no such warning.

## 10. Known Residuals

The paired fixture checks sparse missingness under a logit link.
Different source layouts and alternative link functions with
masked responses need separate verification.

## 11. Team Learning

Compare the successes and trial total of each native training cell
with the observed response pair before subtracting likelihoods.

Memory receipt: preserve zeros in either count field when the
response pair is observed.

Golden Set: four ranks, 16 scores, two missing-response settings,
one shortcut and one pinned reader.

## 12. Cross-Product Coverage

The report covers the paired masked grouped-logit design. It does NOT cover
mixed single and multi-trial cells or general missingness patterns.
