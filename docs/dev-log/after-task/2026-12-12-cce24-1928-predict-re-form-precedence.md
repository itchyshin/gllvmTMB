# Honor an explicit re_form argument on PR #1928

## 1. Goal

Honor an explicit re_form argument.

## 2. Implemented

When callers supplied both spellings, re.form silently replaced an explicit re_form and could change the prediction target. Consume the alias only when re_form is omitted. The existing unused-argument warning handles a conflicting alias.

## 3. Files changed

`R/methods-gllvmTMB.R`, `tests/testthat/test-predict-unused-args.R`, this report, and the matching check-log entry.

## 3a. Decisions

The patch follows the existing behavior intended by the parent.

## 4. Checks run

The source-only argument probe went from one pass and six failures to seven passes. The installed candidate gave 67 passes, zero failures, errors, skips or warnings. See the [check log](../check-log.d/2026-12-12-cce24-1928-predict-re-form-precedence.md).

## 5. Tests of the tests

The full method tests cover explicit NULL, NA and the formula default alongside a conflicting alias. The existing alias-only test still passes.

## 6. Consistency audit

The collision case honors the formerly supported explicit argument. The alias-only and unused se_fit checks still pass.

## 7. Roadmap tick

A correction in an open parent PR. The validation register retains its current status.

## 8. What did not go smoothly

No extra warnings were counted by testthat on the installed candidate.

## 9. Team learning

Use missing() to identify an explicitly supplied argument even when its value equals the default.

## 10. Issue ledger and residuals

The draft targets the head branch of #1928. Package-wide checks and cross-platform CI are pending.
