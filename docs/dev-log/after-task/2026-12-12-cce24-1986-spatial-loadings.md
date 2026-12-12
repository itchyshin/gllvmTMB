# Handle absent spatial loading matrices on PR #1986

## 1. Goal

Handle absent spatial loading matrices.

## 2. Implemented

The spatial ordination helper converted `Lambda_spde` before checking it. If the report omits that field, `as.matrix(NULL)` raises an error. The guard now runs first.

## 3. Files changed

`R/extractors.R`, `tests/testthat/test-spatial-latent-ordination-1976.R`, this report, and the matching check-log entry.

## 3a. Decisions

The patch follows the existing behavior intended by the parent.

## 4. Checks run

The parent source probe raised one error. Both the absent-loading and mismatched-column checks passed on the patch. The installed candidate gave 126 passes, no failures, errors or skips, and 12 deprecation warnings for old covariance accessors. See the [check log](../check-log.d/2026-12-12-cce24-1986-spatial-loadings.md).

## 5. Tests of the tests

The missing-loading case reaches matrix conversion on the parent and returns NULL on the patch.

## 6. Consistency audit

The existing real spatial fit test still projects scores and returns loadings for the ordination plot.

## 7. Roadmap tick

A correction in an open parent PR. The validation register retains its current status.

## 8. What did not go smoothly

The older extractor tests emit deprecation warnings.

## 9. Team learning

Check for a missing report field before converting it to a matrix.

## 10. Issue ledger and residuals

The draft targets the head branch of #1986. Package-wide checks and cross-platform CI are pending.
