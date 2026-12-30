# Spatial fits that never leave their starting scales

## 1. Goal

Stop a Gaussian `spatial_indep()` fit from reporting convergence when its range
and field scales were never estimated, as Julia already does.

## 2. Implemented

The fit records the spatial start of the selected restart. If the scales end
within 1e-4 of that start on the log scale, and the likelihood is within 1e-3 of
the model without a spatial field, `convergence_status` becomes `not_converged`
and `check_gllvmTMB()` adds a failing row. Estimates do not change.

## 3a. Decisions and Rejected Alternatives

The check applies to separate and shared trait variances. The first version
missed the shared form. The start itself was not changed, because that would
change fitted values. Assumptions made without asking: none.

## 4. Files Touched

- `R/fit-multi.R`, `R/diagnose.R`, `NEWS.md`
- `tests/testthat/test-spatial-no-field-plateau.R`
- `tests/testthat/fixtures/spatial-plateau.csv`
- `vignettes/articles/api-keyword-grid.Rmd`

## 5. Checks Run

- R 4.6.1 on Totoro, installed package: 20 assertions passed in the new file,
  with no failures or skips. Files that mention spatial terms were also run.
  `test-interval-calibration-ci09.R` failed there because the uploaded copy had
  no git history and no `docs` folder.
- Paired R and Julia run at the previous heads: 29 of 29 checks passed.

## 6. Tests of the Tests

The original test file fails on main (3 failures, 1 error). A Julia
log-likelihood moved by 0.001 and a flipped verdict each failed the comparison.
A copy that compared with the supplied start instead of the selected restart's
start failed 3 of the 20 assertions.

## 7a. Issue Ledger

Fixed: the check never ran for `spatial_indep(common = TRUE)` or
`spatial_scalar()`. No other open item.

## 8. Consistency Audit

The guard condition now uses the package's own flag for both spellings.

## 9. What Did Not Go Smoothly

Tests used one restart only, so they did not cover the default control. A test
with the default restarts was added. A second review found that no jittered
restart wins in that test, so it could not detect a comparison with the wrong
start. A supplied start now lets a jittered restart win.

## 10. Known Residuals

A badly scaled response can move the scales and still end at a poor fit that
reports convergence. The guide says so and advises rescaling. No package test
reaches the branch where a further optimisation pass replaces the selected fit. Evidence is one
16-site example.

## 11. Team Learning

When a keyword has two spellings, test both.

## 12. Cross-Product Coverage

Covers unweighted Gaussian ML fits with an identity link and one spatial field
as the only random effect. It does NOT cover other families, REML, AGHQ,
weights, penalties, `spatial_dep()`, `spatial_latent()`, or models with further
random effects.
