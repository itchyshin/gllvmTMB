# Record the rotation advisory before signaling it on PR #1961

## 1. Goal

Record the rotation advisory before signaling it.

## 2. Implemented

A message handler can exit the call after receiving the rotation advisory. Mark the advisory as shown before signaling the message so the next call can return the loadings.

## 3. Files changed

`R/output-methods.R`, `tests/testthat/test-rotation-advisory.R`, this report, and the matching check-log entry.

## 3a. Decisions

The patch follows the existing behavior intended by the parent.

## 4. Checks run

The focused source regression had one pass and one failure on the parent. Both checks passed on the patch. The installed candidate gave 150 passes, zero failures, errors or skips, and 13 warnings in the existing extractor and package-attachment tests. See the [check log](../check-log.d/2026-12-12-cce24-1961-rotation-advisory.md).

## 5. Tests of the tests

An exiting tryCatch handler receives the first advisory. The added package assertions require a message class on that call and silence on the next.

## 6. Consistency audit

All 13 assertions in the rotation-advisory file passed, including the tests for independent fits and levels.

## 7. Roadmap tick

A correction in an open parent PR. The validation register retains its current status.

## 8. What did not go smoothly

The auxiliary extractor and attachment tests gave 13 warnings. The rotation-advisory file gave none.

## 9. Team learning

An exiting condition handler can skip any bookkeeping that follows the call that signals the condition.

## 10. Issue ledger and residuals

The draft targets the head branch of #1961. Package-wide checks and cross-platform CI are pending.
