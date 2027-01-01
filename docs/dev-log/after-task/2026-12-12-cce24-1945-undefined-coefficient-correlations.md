# Keep undefined coefficient correlations missing on PR #1945

## 1. Goal

Keep undefined coefficient correlations missing.

## 2. Implemented

Converting the full covariance matrix set the fixed coefficient's correlation diagonal to one, although its covariance row and column were missing. Convert the finite positive-variance submatrix and retain NA for the remaining rows and columns.

## 3. Files changed

`R/vcov-coef.R`, `tests/testthat/test-issue-1943-vcov-corr.R`, this report, and the matching check-log entry.

## 3a. Decisions

The patch follows the existing behavior intended by the parent.

## 4. Checks run

The source reproduction showed the fixed coefficient's diagonal as one on the parent. The patch retained NA in the fixed row and column and preserved inference status. The installed candidate gave 91 passes, zero failures, errors, skips or warnings. See the [check log](../check-log.d/2026-12-12-cce24-1945-undefined-coefficient-correlations.md).

## 5. Tests of the tests

The live-fit regression checks the fixed row and column and the estimable coefficient correlations.

## 6. Consistency audit

The estimable submatrix uses the same R conversion as before. Directional and prediction standard error tests passed.

## 7. Roadmap tick

A correction in an open parent PR. The validation register retains its current status.

## 8. What did not go smoothly

The parent conversion could emit a warning as it filled the undefined diagonal.

## 9. Team learning

An estimable variance is a precondition for a coefficient's correlation.

## 10. Issue ledger and residuals

The draft targets the head branch of #1945. Package-wide checks and cross-platform CI are pending.
