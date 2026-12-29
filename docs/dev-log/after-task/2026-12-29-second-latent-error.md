# After Task: stop with an error for a second latent() term on one grouping

**Branch**: `claude/second-latent-error` (from `main` at `becece83f9`)
**Date**: `2026-12-29`
**Roles (engaged)**: Ada

## 1. Goal

With two `latent()` terms on one grouping, only the first was fitted, without a message. The maintainer asked for a clear error in its own draft PR.

## 2. Implemented

`gllvmTMB()` stops when a formula has two ordinary `latent()` terms on one grouping, or two `spatial_latent()` terms. The error says to use one term with `d` set to the total number of latent variables.

## 3. Files Changed

`R/fit-multi.R`, `R/brms-sugar.R` and the help for `latent()` and `spatial_latent()`, `NEWS.md`, `tests/testthat/test-second-latent-error.R`.

## 3a. Decisions and Rejected Alternatives

`spatial_latent()` had the same fault and is included. Adding the two values of `d` automatically was rejected: it would fit a model the user did not write.

## 4. Checks Run

Fits on `main` in small simulated data sets:

| Repeated term | Result on `main` |
|---|---|
| `latent()` on `unit` or `unit_obs` | second term ignored |
| `spatial_latent()` | second term ignored |
| `phylo_latent()`, `animal_latent()`, `kernel_latent()`, `latent(1 + x \| ...)` | already an error |
| `dep()` or `indep()` written twice | fitted once; the same model |

- The full test suite ran on Linux: 1,101 files, 49,549 checks pass. In that run two files failed, `test-gapclose-parity-ledger.R` and `test-interval-calibration-ci09.R`, because the test copy had no git history. Rerun from a real git clone, both pass on `main` and on this branch. 939 checks were skipped; the scan in section 6 covers those files too.
- `R CMD check --as-cran`, without tests or vignettes: 0 errors, 1 warning (tests use `cluster` and `survival`, which `DESCRIPTION` does not list; also on `main`), 3 notes.

## 5. Tests of the Tests

On `main`'s code, all six error checks fail and the three checks that valid models still fit pass.

## 6. Consistency Audit

A scan of formulas in the tests, articles, help pages and scripts found three existing tests with two `latent()` terms on one grouping. Each expects an earlier, more specific error and still passes. The help pages match roxygen's output.

## 7. Roadmap Tick

None.

## 7a. GitHub Issue Ledger

No issue opened or closed.

## 8. What Did Not Go Smoothly

The first spatial test used a mesh that did not cover every location, so it stopped before reaching the new error. A finer mesh fixed it.

## 9. Team Learning

Comparing the log-likelihood with the shorter formula shows an ignored term; a successful fit does not.

## 10. Known Limitations And Next Actions

`dep()` or `indep()` written twice is still accepted without a message.
