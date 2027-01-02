# After Task: ordinal tidy and confint Wald limits agree when the profile falls below the fit

**Branch**: `cursor/issue-1924-ordinal-tidy-confint-1224`
**Date**: `2026-12-24`
**Roles (engaged)**: Fisher / Curie / Rose / Pat

## 1. Goal

Issue #1924 reported that an ordinal latent fit with `convergence = 0` and `pdHess = TRUE` gave finite Wald limits from `tidy(fit, "fixed", conf.int = TRUE)` and unbounded or half-bounded limits from `confint(fit)`, including a profile limit of -17.8 beside an estimate of 0.006. The task was to make the two exported Wald interval surfaces agree without weakening existing guards.

## 2. Implemented

On `origin/main` the disagreement was still present. `confint(fit, method = "wald")` already matched `tidy()`, but default `confint()` is the profile method. On the issue data the Laplace profile fell below the fitted objective and then climbed back through the cutoff far from the estimate.

`.profile_bounds()` now returns `NA` with status `below_fit` when the trace falls below the fitted objective by more than 5% of the cutoff before it reaches the cutoff. A dip after a genuine crossing keeps the bound.

For fits that contain `ordinal_logit()` or `ordinal_probit()`, `tidy(..., conf.int = TRUE)` and `confint(method = "wald")` now return `NA` limits on those same fixed-effect rows and warn with class `gllvmTMB_wald_profile_below_fit`. The exact Gauss-Hermite profile on the issue data stays below a deviance of 0.06 from intercept -8 to 8, so the old finite Wald limits were local Laplace curvature on a ridge, not a usable interval.

Default `confint()` remains the profile method. The #1916 unbounded-limit warning is unchanged.

## 3. Files Changed

- `R/profile-ci.R`
- `R/methods-gllvmTMB.R`
- `R/z-confint-gllvmTMB.R`
- `tests/testthat/test-ordinal-tidy-confint-1924.R`
- `docs/dev-log/after-task/2026-12-24-issue-1924-ordinal-tidy-confint.md`

`NEWS.md` is kept identical to `origin/main` after the 2026-12-27 forward merge.

## 3a. Decisions and Rejected Alternatives

Decision: withhold the finite Wald limits when the ordinal profile falls below the fit, and stop reporting the far profile crossing.
Rationale: the exact profile is nearly flat, so matching `tidy()` to the old finite Wald interval would keep a misleading interval. Returning `NA` on both Wald surfaces and on the profile makes the exported intervals agree.
Rejected alternative: copy the finite Wald limits into default `confint()`. That would hide the ridge.
Rejected alternative: change the default `confint()` method to Wald. Tests require the profile default.
Confidence: high for the issue repro; the Wald withhold is limited to ordinal fits.

## 4. Checks Run

Environment: `OPENBLAS_NUM_THREADS=1 OMP_NUM_THREADS=1`, `TMB::openmp(1)`, `NOT_CRAN=true`.

Reproduction on `origin/main` before the change, issue `dput` data, `ordinal_logit()`, `n_init = 1`:

```
convergence: 0 pdHess: TRUE
tidy conf.low/high: traita [-0.7799242, 0.7917604]; traitb [-0.5128513, 1.1136578]
confint(fit): traita [-17.8167, NA]; traitb [NA, NA]
confint(fit, method = "wald"): matched tidy
```

After the change, the same fit:

```
tidy conf.low/high: NA NA, inference_status profile_below_fit
confint(fit): NA NA
confint(fit, method = "wald"): NA NA
```

Targeted testthat, expectations:

- Fast run of ordinal, tidy, confint, profile-bound, and #1916 files: PASS 706, FAIL 0, SKIP 72, WARN 3, ERROR 0
- Heavy rerun (`GLLVMTMB_HEAVY_TESTS=1`) of previously skipped ordinal, confint, and profile files: PASS 552, FAIL 0, SKIP 3, WARN 6, ERROR 0
- 2026-12-27 after merging `origin/main` (`217a2e6b3`): `tests/testthat/test-ordinal-tidy-confint-1924.R` with `OMP_NUM_THREADS=1 OPENBLAS_NUM_THREADS=1` and `TMB::openmp(1)`: 4 tests, PASS 34, FAIL 0, SKIP 0, WARN 2, ERROR 0. The two warnings are the existing unbounded-`confint()` warning on the default profile method for logit and probit.

Stale-wording scans:

```
rg "profile_below_fit|below_fit" R tests NEWS.md
rg "confint\\(fit\\) defaults" tests/testthat/test-profile-ci.R
```

Verdict: the new status appears only in the profile helper, the Wald withhold paths, the new test, and NEWS. The profile-default test is unchanged.

## 5. Tests of the Tests

`tests/testthat/test-ordinal-tidy-confint-1924.R` fails on the old code because `tidy()` returned finite limits and `confint()` returned -17.8. It also checks that a dip after the first cutoff crossing keeps the profile bound, and that a Gaussian Wald interval stays finite.

## 6. Consistency Audit

```
rg "gllvmTMB_confint_unbounded" tests/testthat/test-convergence-degenerate-1126ap.R
rg "method = c\\(\"profile\", \"wald\", \"bootstrap\"\\)" R/z-confint-gllvmTMB.R
```

Verdict: #1916 still expects the unbounded `confint()` warning. The default method remains profile.

## 7. Roadmap Tick

N/A. No roadmap row changed.

## 7a. GitHub Issue Ledger

Inspected issue #1924 (open, no comments). Related closed issue #1916 and merged PR #1932 added the unbounded `confint()` warning and did not close #1924. Open PR #2190 also touches profile-below-fit behaviour and is not on `main`. Open draft PR #2185 touches `R/z-confint-gllvmTMB.R` near the missing-`sd_report` gate; this change does not edit lines 836, 905, or 954. No issue comment was posted.

## 8. What Did Not Go Smoothly

The issue text says the data have an empty intermediate category. The supplied `dput` has categories 1, 2, and 3 on both traits. The "minimal repro" data frame also has 30 unit labels for 60 values; the `dput` is the usable table. `graft` was not installed in this environment, so the diagnosis used the source files directly.

## 9. Team Learning

Fisher: a positive-definite Laplace Hessian is not evidence that an ordinal intercept is identified when each unit contributes one ordinal row.
Curie: the regression test checks both the synthetic below-fit trace and the issue fit for logit and probit.
Rose: #1916 still requires the unbounded profile warning, so the fix could not replace every failed profile with the old finite Wald interval.
Pat: the after-task note records that both Wald surfaces now return `NA` on this ridge and that a later profile climb is not a confidence limit. `NEWS.md` stays equal to `origin/main` on this branch.

## 10. Known Limitations And Next Actions

The Wald withhold profiles the fixed effects of ordinal fits, so `tidy(..., conf.int = TRUE)` and `confint(method = "wald")` are slower on those fits. Non-ordinal Wald intervals are unchanged. Coverage of the `NA` rule outside this ordinal ridge is not claimed. FAM-14 and the ordinal logit family remain at their existing register status; this change does not promote an interval claim.
