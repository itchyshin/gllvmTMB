# After Task: enter each covariance term once when groupings share a column

**Branch**: `claude/unit-obs-cluster-once` (from `main` at `becece83f9`)
**Date**: `2026-12-29`
**Roles (engaged)**: Ada

## 1. Goal

When the same column was given as `unit_obs` and `cluster`, trait variances on it were entered twice. The maintainer asked for this to be fixed.

## 2. Implemented

A term now belongs to the first of `unit`, `unit_obs`, `cluster` and `cluster2` that names its column. An earlier fix did this for `unit` and `cluster` only.

## 3. Files Changed

`R/fit-multi.R`, `NEWS.md`, `tests/testthat/test-diag-one-grouping.R`, `tests/testthat/test-mixed-family-olre.R`.

## 3a. Decisions and Rejected Alternatives

The request named one pair. Every other pair had the same fault, so all are fixed together. An error for repeated columns was rejected: `cluster = "unit"` is used in the articles, and the model is well defined once the term is entered once.

## 4. Checks Run

On `main`, in a small simulated data set:

| One column used for | Entered twice |
|---|---|
| `unit_obs` and `cluster`, or `unit_obs` and `cluster2` | trait variances |
| `unit` and `cluster2`, or `cluster` and `cluster2` | trait variances |
| `unit` and `unit_obs` | trait variances and `latent()` loadings |

With the fix, the estimates equal those of the same model with the column named once.

- The full test suite ran on Linux: 1,101 files, 49,553 checks pass. In that run two files failed, `test-gapclose-parity-ledger.R` and `test-interval-calibration-ci09.R`, because the test copy had no git history. Rerun from a real git clone, both pass on `main` and on this branch.
- That run also found one failure in `test-mixed-family-olre.R`. The ordinal test there named one column as both `unit` and `unit_obs`, and so relied on the double entry. It now uses a separate `unit_obs` column and passes on `main` and here. Only tests changed after the full run; both changed files were rerun.
- 939 checks were skipped. A scan of the tests, articles and help pages found no other call that names one column twice in these pairs.
- `R CMD check --as-cran`, without tests or vignettes: 0 errors, 1 warning (tests use `cluster` and `survival`, which `DESCRIPTION` does not list; also on `main`), 3 notes.

## 5. Tests of the Tests

On `main`'s code, the four tests for repeated columns fail. The test with four different columns and the ordinal warning test pass on both. The slower tests in `test-tiers-beta.R` pass with the fix (36 checks).

## 6. Consistency Audit

`extract_Sigma()` at the `unit_obs` level now returns the whole variance; before, it returned one part of an arbitrary split.

With one observation per cell and one column as both `unit` and `unit_obs`, the fitted model is the same as before for ordinal and binary traits. Ordinal fits still warn that the variance cannot be estimated. Binary fits no longer print that a variance was skipped; that message was misleading, because the other copy of the same variance was still estimated.

## 7. Roadmap Tick

None.

## 7a. GitHub Issue Ledger

No issue opened or closed.

## 8. What Did Not Go Smoothly

The full suite found a test that depended on the double entry. The related tests chosen beforehand had missed it.

## 9. Team Learning

A fix for one pair of slots should be tried on every pair.

## 10. Known Limitations And Next Actions

A random-slope `latent(1 + x | unit)` term with `unit_obs` set to the same column still stops with the existing error about the `unit_obs` grouping.
