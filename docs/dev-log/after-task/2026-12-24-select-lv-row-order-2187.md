# After Task: select_lv() row-order eligibility (issue #2187)

**Branch**: `cursor/issue-2187-select-lv-row-order-1224`
**Date**: `2026-12-24`
**Roles (engaged)**: `Ada, Fisher, Rose`

## 1. Goal

Stop `select_lv()` from changing the chosen rank, or aborting with no
eligible fit, when the only change is the order of the input rows.

## 2. Implemented

On the issue example, the four ranks reached the same log-likelihoods in
every row order. What changed was TMB's `pdHess` flag. That flag is
`chol()` of the finite-difference Hessian, so a smallest eigenvalue near
`1e-11` can change sign with row order. `select_lv()` dropped every rank
whose flag was `FALSE`.

When TMB reports `pdHess = FALSE`, the sweep now recomputes the
symmetrised Hessian and treats the fit as eligible if the smallest
eigenvalue is negative by no more than
`sqrt(.Machine$double.eps) * max(1, max(abs(eigenvalues)))`, the same
cutoff already used for unpenalised curvature checks. A clearly negative
eigenvalue still excludes the rank. `pdHess = TRUE` and `NA` (`se =
FALSE`) keep their previous meaning. Defaults for `criterion`, `d_max`
and the rest of the public API are unchanged.

Mathematical contract: no likelihood, formula grammar, family, or
parameterisation change. Eligibility now uses a numerical Hessian check
instead of the raw Cholesky sign.

## 3. Files Changed

- `R/select-lv.R`
- `man/select_lv.Rd`
- `NEWS.md`
- `tests/testthat/test-select-lv-row-order-2187.R` (new)
- this report

No example cascade: argument names, defaults, and formula syntax did not
change.

## 3a. Decisions and Rejected Alternatives

Decision: keep the documented rule that a confirmed non-positive-definite
Hessian is ineligible, and define "confirmed" with an eigenvalue
tolerance. Pros: fewer changes of the chosen rank with row order (it can
still change, as can whether any rank is eligible); clearly indefinite
Hessians stay out; mock tests that set `pdHess = FALSE`
without a Hessian keep the old rule. Cons: a rank whose table flag used
to flip can now stay in the comparison, so a dataset that previously
errored or picked a higher rank can now pick a lower eligible rank.

Rejected: reordering the user's rows before fitting. That would make
`selected_fit` residuals follow a canonical order rather than the input
order, and a direct `gllvmTMB()` call on the same data would no longer
match the selected fit.

Rejected: dropping the Hessian check entirely. AIC and BIC need only the
log-likelihood, but the help page and existing tests still exclude a
confirmed non-PD Hessian.

## 4. Checks Run

Reproduction on `origin/main` at `77fe55fa5`, issue example, seed 9238,
`OPENBLAS_NUM_THREADS=1 OMP_NUM_THREADS=1 TMB::openmp(1) NOT_CRAN=true`:

```
ORDER 1 error: No `d` in 1:4 produced a converged, positive-definite-Hessian fit.
ORDER 2 rank 2  pd_hessian FALSE TRUE FALSE FALSE  logLik -1029.897884 -1016.126436 -1012.468571 -1009.899933
ORDER 3 error: No `d` in 1:4 produced a converged, positive-definite-Hessian fit.
ORDER 4 rank 2  pd_hessian FALSE TRUE FALSE FALSE  logLik -1029.897884 -1016.126436 -1012.468571 -1009.899933
```

Per-rank Hessian on those orders: rank 1 `min_eig ≈ -4.23e-4` and
`pdHess = FALSE` in every order; ranks 2 to 4 had `|min_eig|` about
`1e-11`, and rank 2's `pdHess` was `FALSE`, `TRUE`, `FALSE`, `TRUE`.

After the change, the same four orders all returned:

```
rank 2  pd_hessian FALSE TRUE TRUE TRUE  logLik -1029.897884 -1016.126436 -1012.468571 -1009.899933
```

Targeted tests, same thread settings:

- `tests/testthat/test-select-lv-row-order-2187.R`: PASS 12 FAIL 0 SKIP 0 WARN 0
- `tests/testthat/test-select-lv-refusal-classes.R`: PASS 42 FAIL 0 SKIP 0 WARN 0
- `tests/testthat/test-select-lv-legacy-print.R`: PASS 4 FAIL 0 SKIP 0 WARN 0
- `tests/testthat/test-select-lv-anova.R`: PASS 60 FAIL 0 SKIP 4 WARN 0
- Total: PASS 118 FAIL 0 SKIP 4 WARN 0

`pkgdown::check_pkgdown()`: `No problems found.`

Stale-wording scans:

- `rg "confirmed non-positive-definite Hessian" R/select-lv.R man/select_lv.Rd NEWS.md`
- `rg "pdHess" R/select-lv.R`
- `rg "\\bS_B\\b|\\bS_W\\b" NEWS.md R/select-lv.R man/select_lv.Rd tests/testthat/test-select-lv-row-order-2187.R`

Not run: full `devtools::test()`, `devtools::check()`, article rebuild.
No formula parsing change.

## 5. Tests of the Tests

The new file would have failed on `origin/main`: the issue example's
original order aborted, and a permutation returned rank 2. The helper
tests fail if a `-0.5` eigenvalue is treated as eligible, or if a
`-1e-12` eigenvalue stays ineligible. The mock test fails if a `pdHess =
FALSE` fit with no Hessian becomes eligible.

## 6. Consistency Audit

- Help, Rd, and NEWS all say a numerically indefinite Hessian is not
  confirmed non-positive-definite.
- MS-01 in `docs/design/35-validation-debt-register.md` still says a
  non-PD-Hessian rank is excluded. That remains true for a confirmed
  failure. The row stays `partial`. Register text was left unchanged
  because this slice does not promote the capability.
- Reader-facing NEWS carries no register codes.

## 7. Roadmap Tick

N/A. No roadmap row changed.

## 7a. GitHub Issue Ledger

Inspected https://github.com/itchyshin/gllvmTMB/issues/2187. No comments.
This draft PR references the issue and does not close it.

## 8. What Did Not Go Smoothly

The issue's published output was rank 3, rank 2, error, rank 2 on R 4.6.1
and TMB 1.9.25. This machine, R 4.3.3 and TMB 1.9.27, reproduced the same
failure mode with a different pattern: error, rank 2, error, rank 2.
Log-likelihoods still agreed.

`roxygen2::roxygenise()` also rewrote unrelated Rd files and
`DESCRIPTION`/`NAMESPACE`; those files were restored.

## 9. Team Learning

- Ada: the eligibility rule was documented; the unstable part was the
  Cholesky sign test on a near-zero eigenvalue.
- Fisher: log-likelihood agreement across orders showed the fits had
  reached the same point; the rank change was an eligibility artefact.
- Rose: `select_lv()` table `pd_hessian` can now be `TRUE` when the
  fit's own `pdHess` is `FALSE`. The help page states that difference.

## 10. Known Limitations And Next Actions

The chosen rank can still depend on row order. A rank shown as
`pd_hessian = TRUE`, including the selected one, can have TMB
`pdHess = FALSE` and non-finite standard errors, with no warning from
`select_lv()`.

A clearly negative Hessian, such as rank 1 on the issue example
(`min_eig ≈ -4.23e-4`), is still ineligible even when that rank has the
lowest BIC. Whether a boundary variance should stay in the comparison is
still the maintainer's design choice from the issue. Optimizer paths that
reach different log-likelihoods after a row permutation are outside this
fix. Rank recovery was not remeasured.
