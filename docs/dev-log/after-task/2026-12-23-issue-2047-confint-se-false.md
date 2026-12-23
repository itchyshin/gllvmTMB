# After Task: profile confint error when se = FALSE

**Branch**: `cursor/issue-2047-confint-se-false-1223`
**Date**: `2026-12-23`
**Roles (engaged)**: Ada (implementation), Fisher (interval gate)

## 1. Goal

Make `confint()` raise a clear error on a fit with no `sd_report`, including the default profile path, instead of returning silent unbounded or missing limits (issue #2047).

## 2. Implemented

`confint()` default is profile. On a fit made with `gllvmTMBcontrol(se = FALSE)`, Wald already aborted with class `gllvmTMB_confint_no_sdreport`, while profile skipped that gate. On current `main` the binomial repro now returns `NA`/`NA` rather than `-Inf`/`Inf`, because later unbounded-limit handling maps infinities to `NA`. That is still a silent non-answer.

Wald and profile now share the missing-`sd_report` abort. The error names `standard_errors()` and does not advertise `method = "profile"`. Once `sd_report` exists, profile still runs even if the Hessian is not positive-definite. Bootstrap is not gated here, because it refits the model. Fits with `se = TRUE`, and lazy fits after `standard_errors()`, keep the usual profile intervals.

No likelihood, formula grammar, or family change. The public `confint()` contract now refuses a missing-`sd_report` profile call.

## 3. Files Changed

- `R/z-confint-gllvmTMB.R`
- `tests/testthat/test-issue-2047-confint-se-false.R`
- `NEWS.md`
- `docs/dev-log/after-task/2026-12-23-issue-2047-confint-se-false.md`

## 3a. Decisions and Rejected Alternatives

Decision: refuse both default and explicit profile when `sd_report` is missing. The task asked for that, and an explicit profile call on the same fit is the same missing-report problem.

Rejected: refuse only the default and leave explicit `method = "profile"` open (issue option A). Rejected: warn and still return the unbounded or `NA` matrix (option B). Rejected: change the default method to Wald (option C).

## 4. Checks Run

```
OPENBLAS_NUM_THREADS=1 OMP_NUM_THREADS=1 NOT_CRAN=true
pkgload::load_all("."); TMB::openmp(1)
```

Issue repro on `origin/main` at `4f2a77402`: `confint(fit)` returned `NA`/`NA` with no error; `confint(fit, method = "wald")` aborted.

After the change, with `GLLVMTMB_HEAVY_TESTS=1`:

- `test-issue-2047-confint-se-false.R`: 3 tests, 14 expectations passed, 0 failed, 0 skipped
- confint suite: 163 tests, 639 expectations passed, 0 failed, 3 skipped

Suite files: `test-issue-2047-confint-se-false.R`, `test-standard-errors.R`, `test-issue-1944-confint-nonpd-hessian.R`, `test-issue-1385-confint-rho-docs.R`, `test-issue-2014-confint-dep-tier-label.R`, `test-issue-2073-confint-bootstrap.R`, `test-cov-1125x4g-consistency-confint.R`, `test-confint-binomial-indep-1959.R`, `test-confint-bootstrap.R`, `test-confint-derived.R`, `test-confint-inspect.R`, `test-confint-kernel-derived.R`, `test-confint-lambda.R`, `test-confint-routes-1588-items-2-4-6.R`, `test-confint-routes-1588.R`, `test-profile-ci.R`, `test-profile-targets.R`.

`origin/main` later fast-forwarded to `30d5ee130`. That update did not touch `R/z-confint-gllvmTMB.R`. After the fast-forward: `test-issue-2047-confint-se-false.R`, `test-standard-errors.R`, and `test-issue-1944-confint-nonpd-hessian.R` together ran 28 tests, 119 expectations passed, 0 failed, 0 skipped.

Stale-wording scans:

```
rg -n "which does not need them" R tests NEWS.md man
rg -n "which does not need" NEWS.md
rg -n "identical\\(method, \"profile\"\\)" R/z-confint-gllvmTMB.R
```

Not run: full `devtools::test()`, `R CMD check`, `pkgdown::check_pkgdown()`. This slice changes the missing-`sd_report` gate and its tests; the confint suite covers that path. Help pages were not regenerated because roxygen was not edited.

## 5. Tests of the Tests

The new tests fail on the old profile path: default `confint()` and `method = "profile"` returned a matrix instead of aborting. They also check that the message names `standard_errors()` and does not offer profile. The Gaussian `se = TRUE` and post-`standard_errors()` cases would fail if the gate were keyed on `se = FALSE` rather than a missing `sd_report`. Existing `test-issue-1944-confint-nonpd-hessian.R` still requires profile to return finite limits when `sd_report` exists and `pdHess` is FALSE.

## 6. Consistency Audit

- `rg -n "which does not need them" R tests NEWS.md man`: the live missing-`sd_report` error still uses this phrase only when the caller offers a non-profile route.
- `rg -n "which does not need" NEWS.md`: the historical 0.6.0 Wald note no longer offers profile as a missing-`sd_report` remedy; the development note records the new refusal.
- `rg -n "gllvmTMB_confint_no_sdreport" tests/testthat`: Wald tests and the new profile tests share the class.

## 7. Roadmap Tick

N/A. No ROADMAP row changed.

## 7a. GitHub Issue Ledger

Inspected [#2047](https://github.com/itchyshin/gllvmTMB/issues/2047): open, unassigned, no claiming PR. Related [#1959](https://github.com/itchyshin/gllvmTMB/issues/1959) is the unbounded-limit mapping, not this missing-`sd_report` gate. No issue comment, close, or new issue.

## 8. What Did Not Go Smoothly

The issue text still describes `-Inf`/`Inf`. Current `main` maps those limits to `NA` and warns, so the repro had to be re-read against the live return value. `origin/main` moved twice during the work; the branch was fast-forwarded with a normal merge of the uncommitted tree.

## 9. Team Learning

Fisher: a profile interval that does not read the Hessian can still be a non-answer when `sdreport()` was skipped. The gate has to key on missing `sd_report`, not on a later `NA` bound.

Pat: the error has to name `standard_errors()` and must not send the reader to profile, because profile is now refused on the same fit.

Rose: NEWS for 0.6.0 still says profile does not need standard errors. The development note is the current statement; rewriting historical release notes was left alone.

## 10. Known Limitations And Next Actions

Lambda, ICC, communality, and other derived-token routes keep their own helpers and were not retargeted in this slice. A `sd_report` that exists with all non-finite standard errors is still the separate non-finite-SE abort on Wald, and profile still proceeds when `sd_report` exists. Draft PR only.
