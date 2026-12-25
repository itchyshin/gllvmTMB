# After Task: Spatial / iSDM prediction-map SE for #1133

**Branch**: `cursor/issue-1133-spatial-prediction-map-1225`
**Date**: `2026-12-25`
**Roles (engaged)**: Ada / Gauss / Fisher / Pat / Rose

## 1. Goal

Issue #1133 asked for a prediction-map API on spatial and iSDM fits:
off-mesh `A_proj` projection, an effort-free intensity scale, an arm
column, and random-effect-aware uncertainty. Items 1–3 were already on
`origin/main`. This slice adds the remaining feasible piece: a
joint-precision `se.fit` on `newdata` for ordinary intercept-only SPDE
fits, without claiming calibrated map intervals.

## 2. Implemented

- `predict(..., newdata, se.fit = TRUE)` now returns a joint-precision
  delta-method standard error when the fit has only an intercept-only
  SPDE field and the default `re_form`.
- The route rebuilds `A_proj` with `fmesher::fm_basis()`, then forms
  `var(eta) = w' Q^{-1} w` from the free `b_fix` columns plus
  `omega_spde` and/or `omega_spde_lv` / `theta_rr_spde_lv`.
- Training-row `se.fit` stays the historical fixed-effect-only quantity.
- Other `newdata` fits, including `re_form = ~0`, still refuse with
  class `gllvmTMB_predict_se_newdata_unsupported`.
- Effort-free intensity remains the documented `log_support = 0`
  `newdata` idiom. No `type = "intensity"` was added.

## 3. Files Changed

- `R/methods-gllvmTMB.R`
- `man/predict.gllvmTMB_multi.Rd`
- `tests/testthat/test-spatial-prediction-map-1133.R`
- `docs/design/126-isdm-prediction-api.md`
- `docs/design/127-isdm-prediction-map-implementation.md`
- `docs/design/129-prediction-uncertainty-new-locations.md`
- `docs/design/35-validation-debt-register.md`
- `docs/dev-log/after-task/2026-12-25-spatial-prediction-map-1133.md`

## 3a. Decisions and Rejected Alternatives

- Decision: implement Design 129 regime A as a Wald SE, not a calibrated
  interval. Rationale: eta at a new in-hull coordinate is linear in
  parameters already in `Q`. Rejected: returning the training-row
  fixed-effect-only SE on a map. Confidence: high for the construction,
  none for coverage.
- Decision: keep `type = "intensity"` out. Rationale: maintainer comment
  on #1133. Rejected: a third predict scale. Confidence: high.
- Decision: leave ISDM-03 `partial`. Rationale: held-out accuracy and
  coverage remain unmeasured. Confidence: high.

## 4. Checks Run

```sh
OPENBLAS_NUM_THREADS=1 OMP_NUM_THREADS=1
# after pkgload::load_all(); TMB::openmp(1)
testthat::test_file("tests/testthat/test-spatial-prediction-map-1133.R")
# 5 tests, 5 passed, 0 failed, 0 skipped
testthat::test_file("tests/testthat/test-isdm-predict.R")
# 21 tests, 21 passed, 0 failed, 0 skipped
testthat::test_file("tests/testthat/test-predict-se.R")
# 5 tests, 5 passed, 0 failed, 0 skipped
testthat::test_file("tests/testthat/test-gapclose-next-steps.R")
# 10 tests, 10 passed, 0 failed, 0 skipped
Rscript --vanilla dev/gapclose/count-bare-aborts.R
# 753 bare aborts found (ceiling 754)
pkgdown::check_pkgdown()
# No problems found
```

`devtools::document()` was run, then unrelated Rd / DESCRIPTION churn from
the local roxygen 7.3.1 install was reverted. Only
`man/predict.gllvmTMB_multi.Rd` was kept.

Not run: full `devtools::test()`, `devtools::check()`, article rebuilds.
The user asked for targeted spatial/iSDM predict tests only.

## 5. Tests of the Tests

- New-coordinate projection: a centroid grid must return finite,
  varying `est`; an out-of-hull grid must warn.
- Intensity: zeroing `log_support` must change the link predictor by
  exactly `log(support)`.
- Arm column: spatial iSDM `predict()` must carry `isdm_source`.
- RE-aware SE: training-row `se.fit` stays conditional; map `se.fit` is
  marked `se.fit.re_aware` and is at least as wide as the fixed-only SE
  on the training rows.
- Refusal: non-spatial `latent()`, mixed spatial+latent, and
  `re_form = ~0` still raise `gllvmTMB_predict_se_newdata_unsupported`.

## 6. Consistency Audit

- `rg "se.fit remains refused|hard-refuses \`se.fit\`|Currently only supported for \`newdata = NULL\`" R man docs/design`
  — no remaining matches on the old blanket refusal.
- `rg "newdata \\+ se.fit"` in the register — ISDM-03 now records the
  uncertified SPDE Wald route and keeps `partial`.
- Reader-facing help states that the map SE is not a calibrated
  interval and carries no register codes.

## 7. Roadmap Tick

N/A. No ROADMAP row was changed.

## 7a. GitHub Issue Ledger

Inspected [#1133](https://github.com/itchyshin/gllvmTMB/issues/1133)
and the related prediction notes in Designs 126, 127, and 129. No issue
comment was posted. The PR uses `refs #1133` only.

## 8. What Did Not Go Smoothly

`graft` was not installed in this environment, so orientation used the
design docs and source. Local `devtools::document()` used roxygen 7.3.1
against a tree recorded at 8.0.0 and rewrote unrelated Rd files; those
rewrites were discarded.

## 9. Team Learning

- Gauss: the SPDE map SE uses the same sparse joint-precision solve as
  `predict_missing()`. Dense `solve(Q)` is ill-conditioned even when
  the sparse solve matches the predicted SE.
- Fisher: a finite Wald SE is not coverage evidence. ISDM-03 stays
  `partial`.
- Pat: help text now tells the reader when map `se.fit` is available
  and that the number is not a certified interval.
- Rose: training-row defaults are unchanged; NEWS and the article map
  were left alone because this slice does not advertise a calibrated
  surface.

## 10. Known Limitations And Next Actions

- Coverage of the new-location Wald SE is unmeasured.
- Spatial slope engines, mixed random-effect tiers, AGHQ, and
  rho-attenuated spatial sources still refuse map `se.fit`.
- A spatial iSDM fixture in this slice converged with a non-PD Hessian,
  so its map `se.fit` correctly returned `NA`.
- Held-out in-hull point accuracy remains owed.
- Next: a pre-registered coverage campaign before any interval claim.
