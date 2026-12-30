# After Task: stop with an error for a repeated variance term

**Branch**: `claude/repeated-variance-error` (from `main` at `becece83f9`)
**Date**: `2026-12-29`
**Roles (engaged)**: Ada

## 1. Goal

A variance term written twice on one grouping was fitted without a message, sometimes as a different model. The maintainer asked for an error for all repeats, in its own draft PR.

## 2. Implemented

`gllvmTMB()` stops when `indep()`, `dep()` or `(1 | g)` appears more than once on one grouping, or when `spatial_indep()` or `spatial_dep()` appears twice. The error names the term to keep.

## 3. Files Changed

`R/fit-multi.R`, `NEWS.md`, `tests/testthat/test-repeated-variance-error.R`.

## 3a. Decisions and Rejected Alternatives

Exact repeats of `indep()` or `dep()` gave the right model but also stop, so the rule is the same for every repeat. The older spellings `unique()` and `scalar()` count as `indep()`. `latent()` with an explicit `unique()` is still accepted.

## 4. Checks Run

Fits before the change, in one simulated Gaussian data set:

| Repeated term | Result before |
|---|---|
| `indep(common = TRUE)`, then `indep()` | one shared variance |
| `indep()`, then `indep(common = TRUE)` | separate variances |
| `(1 \| g)` twice | two variances; only their sum is determined |
| `spatial_indep(common = TRUE)`, then `spatial_indep()` | one shared variance |
| `indep()`, `dep()`, `spatial_indep()` or `spatial_dep()` repeated exactly | fitted once |
| `phylo_indep()`, `phylo_dep()` or `animal_indep()` repeated exactly | already an error |

- With all eight of today's branches merged, 300 pairs of terms were fitted in both orders on one Gaussian data set. No term was ignored, and the order made no difference.
- The full test suite ran on Linux: 1,101 files, 49,556 checks pass. In that run two files failed, `test-gapclose-parity-ledger.R` and `test-interval-calibration-ci09.R`, because the test copy had no git history. Rerun from a real git clone, both pass on `main` and on this branch. 939 checks were skipped; the scan of formulas covers those files too.
- `R CMD check --as-cran`, without tests or vignettes: 0 errors, 1 warning (tests use `cluster` and `survival`, which `DESCRIPTION` does not list; also on `main`), 3 notes.

## 5. Tests of the Tests

On `main`'s code, all 12 error checks fail and the four checks that valid models still fit pass.

## 6. Consistency Audit

A scan of formulas in the tests, articles, help pages and scripts found four existing tests with a repeated term. Each expects an earlier, more specific error and still passes.

## 7. Roadmap Tick

None.

## 7a. GitHub Issue Ledger

No issue opened or closed.

## 8. What Did Not Go Smoothly

The first search ran each pair of terms in one order only, which made the `indep()` case look harmless.

## 9. Team Learning

Fit pairs of terms in both orders. A term that is ignored may matter in only one of them.

## 10. Known Limitations And Next Actions

`phylo_indep(common = TRUE)` with `phylo_indep()` still fits, with one extra parameter that did not improve the log-likelihood. `(1 | g)` with `indep()` on the same grouping also still fits; that is a different model, not a repeat.
