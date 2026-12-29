# After Task: stop with an error for latent() and dep() on the cluster grouping

**Branch**: `claude/latent-cluster-error` (from `main` at `becece83f9`)
**Date**: `2026-12-29`
**Roles (engaged)**: Ada

## 1. Goal

Ordinary `latent()` and `dep()` terms on the `cluster` grouping were fitted as a different model, without a message. The maintainer asked for a clear error in its own draft PR.

## 2. Implemented

`gllvmTMB()` stops when an ordinary `latent()`, `rr()` or `dep()` term is on the `cluster` grouping, unless that column is also the `unit` or `unit_obs` grouping. The error names `indep()` and `unit =` as the two ways forward.

## 3. Files Changed

`R/fit-multi.R`, `R/gllvmTMB.R` and `man/gllvmTMB.Rd` (help for `cluster`), `NEWS.md`, `tests/testthat/test-latent-cluster-error.R`.

## 3a. Decisions and Rejected Alternatives

Adding a covariance slot on this grouping would be a new capability and was not attempted. Models with a phylogenetic term keep their existing, more specific error.

## 4. Checks Run

What each form did on `main`, in a small simulated data set:

| Term on the `cluster` grouping | Fitted as |
|---|---|
| `latent()` | separate trait variances only |
| `latent(unique = FALSE)`, `rr()`, `dep()`, `latent(1 + w \| ...)` | nothing; the term was left out |

- The full test suite ran on Linux: 1,101 files, 49,551 checks pass. In that run two files failed, `test-gapclose-parity-ledger.R` and `test-interval-calibration-ci09.R`, because the test copy had no git history. Rerun from a real git clone, both pass on `main` and on this branch.
- 939 checks were skipped. A scan of all test files and scripts found one call the new error could reach; it already expects the phylogenetic error and passes. The slower tests in `test-tiers-beta.R` also pass.
- `R CMD check --as-cran`, without tests or vignettes: 0 errors, 1 warning (tests use `cluster` and `survival`, which `DESCRIPTION` does not list; also on `main`), 3 notes.

## 5. Tests of the Tests

On `main`'s code, all nine error checks fail and the two checks that valid models still fit pass.

## 6. Consistency Audit

A scan of the articles, `README.md` and the R help examples found no call that the new error stops. The help page matches roxygen's output.

## 7. Roadmap Tick

None.

## 7a. GitHub Issue Ledger

No issue opened or closed.

## 8. What Did Not Go Smoothly

The first report to the maintainer said only that the loadings were dropped. Trying each form showed that most are left out entirely.

## 9. Team Learning

A code comment already said that such a term "is silently ignored", but the guard beside it ran only for models with a phylogenetic term.

## 10. Known Limitations And Next Actions

Noticed and not fixed: when the same column is given as both `unit_obs` and `cluster`, the trait variances of a `latent()` term are entered twice, once for each grouping. The same double count was fixed earlier for `unit` and `cluster`.
