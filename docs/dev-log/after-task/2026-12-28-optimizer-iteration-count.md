# After Task: count each optimizer pass once

**Branch**: `claude/iteration-count` (from `main` at `76a207bb68`)
**Date**: `2026-12-28`
**Roles (engaged)**: Ada

## 1. Goal

`fit$opt$iterations` and `fit$opt$passes_accepted` were twice the true number for `nlminb` fits. An independent reviewer of the closed-form search found this.

## 2. Implemented

`nlminb()` returns a function count and a gradient count, so each pass has two rows in `pass_history`. The totals for iterations and accepted passes now use one row per pass. The evaluation total still adds both counts.

## 3. Files Changed

`R/fit-multi.R`, `NEWS.md`, `tests/testthat/test-optimizer-iteration-count.R`.

## 3a. Decisions and Rejected Alternatives

`pass_history` keeps its two rows, because `R/select-lv-structured.R` reads the first row as the function count.

## 4. Checks Run

- The new test: 4 failures on `main`'s code, none after the fix.
- The 100 test files that mention iterations, passes, evaluations or restarts: all finished. The only failures are 9 in `test-gapclose-parity-ledger.R`, because the test copy had no git history. Rerun from a real git clone, that file passes on `main` and on this branch.
- Full suite, one process per file: 1100 files, 49,474 passes and 15 failures in four files, because of how the test copy was set up. Rerun from a real git clone, all four pass on `main` and on this branch.
- After merging `main` at `becece83f9`: 82 related test files, 4,070 passes and no failures. `R CMD check` without tests and vignettes gave no errors, one warning that `main` also gives, and three notes. The full suite was not rerun after the merge.

## 5. Tests of the Tests

On `main`'s code the test reports 30 iterations where the pass took 15, and 4 accepted passes where 2 were requested.

## 6. Consistency Audit

`check_gllvmTMB()` flags a fit that stops within two iterations at an absurd objective. It reads this count, so a stop after exactly two iterations was missed. The corrected count reaches that check; no test was added for it.

## 7. Roadmap Tick

None.

## 7a. GitHub Issue Ledger

No issue opened or closed.

## 8. What Did Not Go Smoothly

Nothing to record.

## 9. Team Learning

When a list is turned into a data frame, one element of length two duplicates every other value.

## 10. Known Limitations And Next Actions

With `optimizer_passes` above 1, the convergence message now gives the true number of accepted passes, so saved messages can differ.
