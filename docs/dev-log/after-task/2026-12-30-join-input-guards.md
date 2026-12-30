# After Task: join 19 input-check drafts without refusing valid calls

**Branch**: `claude/join-input-guards-20261230` (from `main` at `309322dd8`)
**Date**: `2026-12-30`
**Roles (engaged)**: Ada, Curie, Rose

## 1. Goal

Join 19 draft pull requests that add input checks, and undo the checks that refused input `main` handles correctly.

## 2. Implemented

The pull request lists the drafts, each fix, and the input that is now refused. No likelihood, parameterisation, family or formula grammar changed.

## 3. Files Changed

Source files in `R/` touched by the drafts, their guard tests, two existing tests, the new `tests/testthat/test-input-guards-keep-valid-calls.R`, `NEWS.md`, and the help pages `diag_re`, `simulate_site_trait`, `simulate_unit_trait` and `slope_sd_ci`.

## 3a. Decisions and Rejected Alternatives

- `compare_temporal()` compares series, time, replicate and trait values, because row names are arbitrary.
- Variances of the wrong length are still refused. `main` recycled them, which gave traits variances the user did not state.
- A Wald covariance with a negative variance gives `NA` bounds for every proportion, not only for the affected ones.

## 4. Checks Run

See `docs/dev-log/check-log.d/2026-12-30-join-input-guards.md`.

## 5. Tests of the Tests

All four tests in the new file pass on `main` and fail on the drafts joined without the fixes.

## 6. Consistency Audit

Calls were run on `main`, on the unfixed join and on this branch, and the results compared. The drafts' guard tests were also run against `main`, to find input that `main` accepted.

## 7. Roadmap Tick

N/A.

## 7a. GitHub Issue Ledger

The 19 drafts stay open. No issue was opened or closed.

## 8. What Did Not Go Smoothly

One draft test still asserted a refusal that a fix removed; the full suite found it.

## 9. Team Learning

- Curie: the drafts' tests mostly checked that bad input is refused. Running the same calls on `main` showed which refusals were new.
- Rose: a check on an argument should not run when the argument is unused. That is how a plain `control = list(...)` broke.

## 10. Known Limitations And Next Actions

The pull request names four refusals that may still be too strict. `R CMD check` and the heavy tests have not been run.
