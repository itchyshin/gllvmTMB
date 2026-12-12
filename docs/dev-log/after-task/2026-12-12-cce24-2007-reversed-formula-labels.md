# Suggest the actual response in reversed formulas on PR #2007

## 1. Goal

Suggest the actual response in reversed formulas.

## 2. Implemented

The reversed-formula hint could choose the trait column as the response, or print a response with spaces without quoting it. Exclude the trait column from the guess and format the chosen response as an R name.

## 3. Files changed

`R/gllvmTMB.R`, `tests/testthat/test-reversed-formula-hint-names.R`, this report, and the matching check-log entry.

## 3a. Decisions

The patch follows the existing behavior intended by the parent.

## 4. Checks run

Both source regression assertions failed on the parent and passed on the patch. The installed candidate gave six passes, zero failures, errors or skips, and one factor-arithmetic warning from the existing reversed-formula test. See the [check log](../check-log.d/2026-12-12-cce24-2007-reversed-formula-labels.md).

## 5. Tests of the tests

The two new cases test a trait column named y and a response named count per site.

## 6. Consistency audit

The ordinary value response hint still passes. The correction is limited to the example in the error message.

## 7. Roadmap tick

A correction in an open parent PR. The validation register retains its current status.

## 8. What did not go smoothly

The existing reversed-formula fixture emits a factor-arithmetic warning before it checks the diagnostic.

## 9. Team learning

An error hint should use the user's response name and quote it as valid R syntax.

## 10. Issue ledger and residuals

The draft targets the head branch of #2007. Package-wide checks and cross-platform CI are pending.
