# After Task: closed-form search for simple Gaussian fits

**Branch**: `claude/closed-form-search` (follows `claude/lazy-cell-errors`)
**Date**: `2026-12-28`
**Roles (engaged)**: Ada, with one independent reviewer

## 1. Goal

With an exact Hessian and faster standard errors in place, TMB's objective and gradient were the slow part of a REML fit. Replace them during the search without changing the answer.

## 2. Implemented

- The search uses closed forms for the objective, gradient and Hessian.
- At the end TMB must confirm the objective (relative 1e-7) and the gradient (relative 1e-5), and the search must have converged. Otherwise that start is searched again with TMB, as before.

## 3. Files Changed

`R/gaussian-curvature.R`, `NEWS.md`, `tests/testthat/test-gaussian-curvature.R`, `dev/aireml-timing/`. No C++ change.

## 3a. Decisions and Rejected Alternatives

The estimates, standard errors and report still come from TMB. Replacing TMB altogether was not considered.

## 4. Checks Run

- The reviewer's 240 difficult data sets, ML and REML, against the earlier search: all 480 objectives agree within 0.001 log-likelihood units.
- Eighteen `dep()` fits and six larger fits (up to 60 traits, or 1000 units): the same objectives. In the larger fits the standard errors agree within 1e-6.
- The objective against a dense calculation in 72 settings: relative error at most 1.3e-15.
- Installed copies, 200 units, median of three data sets, both versions run side by side on a busy machine:

| Traits | REML before | REML after | ML before | ML after |
|---|---|---|---|---|
| 10 | 0.67 s | 0.37 s | 0.30 s | 0.29 s |
| 20 | 1.60 s | 1.03 s | 0.67 s | 0.35 s |
| 40 | 3.77 s | 2.07 s | 1.10 s | 0.91 s |

- Full test suite, before the review fix: 1100 files, 49,608 passes, 15 failures in four files. They failed only because of how the test copy was set up. Rerun from a real git clone, all four pass on `main` and on this branch.
- After the review fix, on the branch combined with `main` at `76a207bb68`: 1100 files, 49,612 passes, and the same 15 failures in four files.
- `R CMD check --as-cran` on the combined branch, without tests, vignettes or the manual: no errors, three notes, and one warning about test lines that are already on `main`.
- The changed article ran and rendered. The full pkgdown site was not built, because the test machine has no pandoc.

## 5. Tests of the Tests

The tests fail when the determinant, REML term, residual term, constant, objective check, gradient check, convergence check or missing-value check is broken. The last two were added after the review. The first test written for the missing value passed with the fault in place, and was replaced.

## 6. Consistency Audit

The reviewer checked TMB's stored parameters, the report, standard errors, control limits, `verbose`, `bootstrap_Sigma()` and `loading_profile()`.

## 7. Roadmap Tick

None.

## 7a. GitHub Issue Ledger

Follows GLLVModels.jl issue 2172. No issue opened or closed.

## 8. What Did Not Go Smoothly

The first safeguard accepted a wrong answer when TMB's first value was missing. The reviewer forced this case; no data set has produced it.

## 9. Team Learning

A tolerance relative to a value must first check that the value is finite.

## 10. Known Limitations And Next Actions

- With 4 traits, 2 axes and trait variances there are 11 parameters for 10 covariances. Rounding then decides `pdHess`, and it can be `TRUE` beside a very large standard error. This is not new.
- `fit$opt` does not show when a start was searched again.
- A search that reaches a user's iteration limit now runs three times instead of two.
- `opt$iterations` is twice the true number. This is an older fault, also present without the exact search, and is not fixed here.
- In `dep()` models with one row per trait and unit, the residual variance and the full covariance cannot be separated. The standard errors of single loadings and of the residual are then arbitrary, with either search. Fixed-effect standard errors agree within 1e-5 in nine fits. `check_gllvmTMB()` reported `hessian_rank` in seven of the nine.
- About half of the `dep()` searches go back to TMB, so those models gain less.
