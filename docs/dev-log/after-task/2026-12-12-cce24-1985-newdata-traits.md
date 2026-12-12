# New-data simulation trait labels on PR #1985

## 1. Goal

Resolve simulated traits and their family metadata correctly when new data omit fitted factor levels.

## 2. Implemented

Match the new labels to the fitted trait levels once. The family and link lookups and the trait-specific draw use that same mapping.

## 3. Files changed

`R/methods-gllvmTMB.R`, `tests/testthat/test-simulate-newdata-family-1975.R`, this report, and the matching check-log entry.

## 3a. Decisions

An absent or unknown label uses the existing unresolved-metadata path. The same data contract applies to factor and character labels.

## 4. Checks run

The source-level regression went from zero of three to three of three. The installed candidate passed all 89 assertions across four files. See the [check log](../check-log.d/2026-12-12-cce24-1985-newdata-traits.md).

## 5. Tests of the tests

After dropping the first level, the parent reads the second trait as the first and uses the Poisson family in place of Gamma. A character label also maps to the first trait after a coercion warning. The three assertions detect both paths.

## 6. Consistency audit

Both lookups refer to the training level order. The existing tests cover the simulation entry point and fallback conditions.

## 7. Roadmap tick

This corrects row metadata in the open parent PR. Validation status remains at the current tier.

## 8. What did not go smoothly

The audit also reproduced reuse of variable training trial counts by position. Missing trial counts for new rows need a data requirement decision.

## 9. Team learning

New and fitted factor codes can differ for the same label. The regression uses a subset with unused levels dropped.

## 10. Issue ledger and residuals

The draft targets #1985's head branch. Trial-count semantics, package-wide checks, and cross-platform CI remain open.
