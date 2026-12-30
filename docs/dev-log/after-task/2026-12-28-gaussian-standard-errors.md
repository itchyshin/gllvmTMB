# After Task: faster standard errors for simple Gaussian fits

**Branch**: `claude/lazy-cell-errors` (contains `claude/gaussian-exact-se` and follows the ten-starts branch)
**Date**: `2026-12-28`
**Roles (engaged)**: Ada, with one independent reviewer

## 1. Goal

After PR 2294 made the search faster, most of the time in a simple Gaussian fit went on standard errors. Make that step faster without changing the standard errors that can be trusted.

## 2. Implemented

- Fits that used the exact search pass its exact Hessian to `TMB::sdreport()`, in place of finite differences. `standard_errors()` and accepted warm restarts do the same.
- The Hessian is inverted after scaling to a unit diagonal.
- Maximum-likelihood Gaussian fits no longer compute a standard error for every trait-by-unit effect. `getREsd(fit, "diag_unit")` computes them on request.

## 3. Files Changed

`src/gllvmTMB.cpp` (one optional data flag, `report_cell_mean_se`), `R/gaussian-curvature.R`, `R/fit-multi.R`, `R/standard-errors.R`, `R/re-uncertainty.R`, `R/gllvmTMB.R`, `NAMESPACE`, `man/getREsd.Rd`, `man/gllvmTMBcontrol.Rd`, `NEWS.md`, two test files, `dev/aireml-timing/`.

## 3a. Decisions and Rejected Alternatives

- `sdreport()` inverts the Hessian it is given with `solve()`, and has no argument for a known inverse. The Hessian therefore carries its inverse in a small internal class with a `solve()` method.
- Falling back to finite differences when `solve()` fails was rejected: in 11 of 18 such fits they failed too.
- Rebuilding the Hessian from the stored covariance was the first version of `getREsd()`. It lost accuracy and was replaced.

## 4. Checks Run

Installed copies, 200 units, two axes, median of three simulated data sets, three starts and the final refinement. "Before" is the ten-starts branch, which already has the exact search. The timed copy predates the review fixes in section 5.

| Traits | ML before | ML after | REML before | REML after |
|---|---|---|---|---|
| 10 | 0.98 s | 0.23 s | 0.74 s | 0.52 s |
| 20 | 2.85 s | 0.38 s | 2.39 s | 1.39 s |
| 40 | 9.43 s | 0.83 s | 8.36 s | 3.29 s |

- The reviewer's 240 difficult data sets, ML and REML, after the fixes: all 480 covariance matrices are finite, and `standard_errors()` gives the identical matrix in all 480. Four ML fits have a Hessian that is not positive definite. They are flagged, and their cell standard errors are missing.
- Full test suite and `R CMD check`: see the pull request.

## 5. Tests of the Tests

The reviewer confirmed that tests failed for a Hessian 1% too large, a Hessian at the wrong parameters, the flag left on, and a TMB object not restored. The reviewer also found four faults, now fixed:

- In 5 of 240 ML fits `getREsd()` lost every value.
- In 7 of 480 fits the exact Hessian gave missing standard errors where finite differences did not.
- `standard_errors()` did not match the standard errors computed at fit time.
- Accepted warm restarts still used finite differences. No test triggers this case.

New tests use the reviewer's failing seeds.

## 6. Consistency Audit

`getREsd()` is the only reader of the removed values. Summary, tidy, confint, predict with standard errors, simulate, getLV, vcov and plot ran on a reloaded fit. Fits saved by an earlier version give the same values.

## 7. Roadmap Tick

None.

## 7a. GitHub Issue Ledger

Follows GLLVModels.jl issue 2172. No issue opened or closed.

## 8. What Did Not Go Smoothly

Whole-fit times were first measured on a package loaded with `pkgload::load_all()`. One call in each session took about 10 seconds longer than the rest, so those times were discarded.

## 9. Team Learning

A positive-definite Hessian can still make `solve()` fail when its rows differ greatly in size. Time installed copies only.

## 10. Known Limitations And Next Actions

- `getREsd(fit, "diag_unit")` is now the slow call.
- For a variance estimated at zero, the standard error of its log is not meaningful.
- Not checked: the Julia bridge, and data larger than 40 traits by 200 units.
- With 40 traits, most of the remaining REML time is the TMB objective and gradient. Closed forms for both could be tried.
