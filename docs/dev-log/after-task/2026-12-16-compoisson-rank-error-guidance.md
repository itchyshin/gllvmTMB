# COM-Poisson rank-selection error guidance

## 1. Goal

Give each of the 11 new literal COM-Poisson errors a useful next step
and restore the existing checkout guard on the private rank branch.

## 2. Implemented

The fit, native-data, and selector helpers now tell readers what to
check or correct when these conditions fire. An error caused by an
internal parameter-order mismatch asks for the formula, kernels, and
fold assignment so the problem can be reproduced.

Mathematical contract. This change is limited to condition messages.

## 3a. Decisions and Rejected Alternatives

The existing `cli` next-step bullet supports both immediate errors and
the messages carried in failed fold results. The package-wide ceiling
remains 770.

## 4. Files Touched

- `R/compoisson-rank-fit.R`
- `R/compoisson-rank-native.R`
- `R/compoisson-rank-structured.R`
- `docs/dev-log/check-log.d/2026-12-16-compoisson-rank-error-guidance.md`
- `docs/dev-log/after-task/2026-12-16-compoisson-rank-error-guidance.md`

## 5. Checks Run

The scanner recovered the original 770-entry list. All 11 corrected
diagnostics were exercised against the installed package. The three
focused files passed 47 assertions.

See the [check log](../check-log.d/2026-12-16-compoisson-rank-error-guidance.md)
for the before and after counts, parsed-code comparison, and installed
checks. The original Totoro failure is retained in place and copied
into the local verification folder.

## 6. Tests of the Tests

The clean-checkout runner fails on `312a1cb795d7bd1f68476906bbe3dd32fa972be7`
with all 11 additional bare aborts. A parsed-code comparison checks
that each change is a literal `cli_abort()` message vector with the
original first line and one next-step bullet. The nested Cholesky
error and a training fold with all-zero counts exercise the parent
condition and the retained failed-fold messages.

## 7a. Issue Ledger

The existing checkout test traces to #1247. Work for the private COM-Poisson
branch was local. No tracker change or public integration was needed.

## 8. Consistency Audit

The exact baseline scanner output matched after the correction. The code
comparison keeps validation conditions, error classes, and parent-error
arguments intact. The changes are limited to diagnostics, so the article,
model specification, design register, and roadmap remain as recorded in
the preceding private checks.

## 9. What Did Not Go Smoothly

The first local installation started a native rebuild because the
archived object retained its earlier timestamp. That process was stopped.
The retry refreshed the timestamps of the verified prebuilt object and
library in the staged source before installing. The smoke driver pins
the CLI output width so it can check the full first line independently
of how a narrow terminal wraps it.

## 10. Known Residuals

The coordinator owns the full exact-revision Totoro package suite. The
report validator's repository-wide scan also includes open iSDM and
temporal AR(1) work in separate lanes.

## 11. Team Learning

Memory receipt: Used the checkout scanner on the public-preview baseline
and private head before editing. Golden Set: The Totoro guard's original
failure and the 11-message parsed-code comparison provide the negative
and positive controls for this correction.

## 12. Cross-Product Coverage

Covers: actionable errors in the private R COM-Poisson rank selector,
including an audited failed fold.

Does NOT cover: new model or optimizer support, full package CI, rerunning
the clade grid, or public deployment.
