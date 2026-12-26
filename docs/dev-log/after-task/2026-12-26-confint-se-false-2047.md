# Fixed-effect intervals without standard errors (#2047)

## 1. Goal

Give callers a recovery step when the binomial fit in #2047 yields no finite profile limits.

## 2. Implemented

After selecting the requested rows, `confint()` raises `gllvmTMB_confint_no_sdreport` if every fixed-effect limit is nonfinite and the fit lacks an SE report. This applies to term names and to `b_fix[k]` labels. The error suggests checking the fit and computing standard errors for Wald intervals when available.

## 3a. Decisions and Rejected Alternatives

The profile search already uses `ystep = 0.5` independently of standard errors. The Gaussian example returned finite limits. A blanket refusal would have dropped those results. One finite endpoint still triggers the usual handling of partial intervals.

## 4. Files Touched

`R/z-confint-gllvmTMB.R`, `tests/testthat/test-w19a-confint-se-false.R` and this report. No examples, exported signatures, likelihoods or formula rules changed.

## 5. Checks Run

Kohaku ran `pkgload::load_all(quiet=TRUE)` and `testthat::test_file()` with one OpenBLAS and one OpenMP thread. The regression file passed 10 expectations and the next-step file passed 33. All nine `test-confint*.R` files plus `test-standard-errors.R` passed 280 expectations under the regular settings, with 56 skips and two warnings about missing bounds.

## 6. Tests of the Tests

On base 217a2e6b, both binomial rows had raw bounds of negative and positive infinity. The public method warned and returned missing values. The new error expectation catches that behavior. The Gaussian test catches a blanket refusal.

## 7a. Issue Ledger

Refs #2047. No change to the roadmap or validation claims.

## 8. Consistency Audit

Codex checked the two fixed-effect routes and the Wald gate. The scan `rg -n 'sd_report|ystep|asymptotic' R/profile-ci.R` confirmed that the wrapper uses a fixed step and the bound finder can classify a flat tail as asymptotic. No independent reviewer participated.

## 9. What Did Not Go Smoothly

The public result on this branch differed from the original report. Inspecting the raw profile table exposed the infinities before the final conversion to missing values.

With heavy tests enabled, the covariance bootstrap exceeded its 30-second limit on both this branch (47.1 s) and base 217a2e6b (60.4 s). The other 29 expectations in that file passed on both versions. Two #1959 checks skipped because the fit did not converge.

## 10. Known Residuals

Standard errors enabled finite Wald intervals on the example. They did not recover the profile limits. No interval coverage study, full package check or three-platform CI verification was part of this draft.

## 11. Team Learning

For a profile failure, compare the raw bounds with the returned matrix before changing the search step.

## 12. Cross-Product Coverage

Both examples exercise default profiling, Wald refusal and deferred standard errors. The guard does NOT cover covariance, mixed target lists, derived parameters or bootstrap intervals.
