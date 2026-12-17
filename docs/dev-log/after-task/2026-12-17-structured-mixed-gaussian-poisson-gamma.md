# Gaussian–Poisson–Gamma named rank selection

## 1. Goal

Admit the three response types in the public named selector and verify
information criteria, whole-group prediction and the fitting shortcut.
The tutorial uses the same fixture as the Julia companion.

## 2. Implemented

For each trait, its linear predictor includes an intercept and
phylogenetic and nonphylogenetic group effects. Gaussian traits have
mean `eta` and one fitted residual SD. Poisson traits have mean
`exp(eta)`. Gamma traits have mean `exp(eta)` and a fitted shape per
trait. The three components use the existing likelihood and parameter
counting. Rank zero retains a separate variance per trait for each
source.

For blocked CV, each candidate trains on measured cells from the
training groups. The predictive log score is the joint Laplace log
likelihood minus the training Laplace log likelihood, both evaluated
with the training parameters. The score checks for a nonpositive log mass
when every measured held cell is discrete. A fold with a continuous held
response can have a positive log density. The support rule now accepts Gamma log
alongside Gaussian identity, Poisson log, or both.

## 3a. Decisions and Rejected Alternatives

The selector reuses the existing joint likelihood. The held-score check
uses measured held responses to distinguish log masses from log densities.
The example uses nominal parameter counts at near-zero variances.

## 4. Files Touched

- `R/select-lv-structured.R` for the mixed-family support rule.
- `R/select-lv.R` and `man/select_lv.Rd` for the selector reference.
- `tests/testthat/test-select-lv-mixed-gaussian-poisson-gamma.R` for
  the public grids, shortcuts and unsuccessful fold.
- `tests/testthat/test-select-lv-mixed-gaussian-gamma.R` and
  `tests/testthat/test-select-lv-mixed-poisson-gamma.R` for the adjacent
  family checks.
- `inst/extdata/structured-rank-mixed-gaussian-poisson-gamma.csv` for
  the measured responses and fold labels.
- `vignettes/articles/model-selection-latent-rank.Rmd` and
  `vignettes/articles/figures/structured-rank-mixed-gaussian-poisson-gamma-cv.png`
  for the example and rank comparison.
- `docs/design/35-validation-debt-register.md` for the fixture scope.
- The check-log entry and this report for the verification record.

## 5. Checks Run

The [check log](../check-log.d/2026-12-17-structured-mixed-gaussian-poisson-gamma.md)
records the commands and results. The Roxygen and Rd wording match the
admitted combinations. The nearby Gaussian–Gamma, Poisson–Gamma and
Poisson–NB2 cases pass alongside the new grid. The final tutorial ran in
a clean R session and the updated section rendered locally with its figure.

## 6. Tests of the Tests

The regression changes the Poisson trait to an unsupported binary
family and checks that the mixed-family guard still refuses it. A
separate case sets Poisson counts to zero outside one held fold.
The missing required score prevents selection and retains a diagnostic.
A separate masked fold holds out only measured Poisson counts. The
numerical guard test injects a positive held score, which fails for a
discrete-only holdout and succeeds when the fold includes a measured
Gaussian cell.

## 7a. Issue Ledger

This slice adds one mixed response combination to the paired family plan.
The validation register records the measured two-source case as partial.

## 8. Consistency Audit

The article explains the shared Gaussian SD, trait-specific Gamma shapes
and conditional interpretation of intervals after selection. Rose
checked the held-score guard and family boundaries against the paired
numerical results.

## 9. What Did Not Go Smoothly

The narrow check reused a native library from a byte-matched source
build because storage was limited. After the wider mixed-family test
run reported temporary-directory warnings, the targeted replay used
temporary space on the attached volume and passed without warnings.
Pandoc printed a deprecation note during the successful pkgdown check.

## 10. Known Residuals

The full package suite, hosted CI and full site build are release steps.
Predictive calibration, rank recovery and post-selection intervals need
separate evidence.

## 11. Team Learning

The paired fixture coordinates preserve the measured row, trait and
fold across the languages. The R reader audit maps the fitted
observation indices to those coordinates before comparing scores.

Memory receipt: file-level preflight and a path lease isolated this
work from the existing R test split.

Golden Set: the completion-overclaim and worktree detectors were checked
with the local regression self-test.

## 12. Cross-Product Coverage

The checks cover the named two-source grid, measured response cells,
information criteria, blocked scoring and fitting shortcuts. The wider
family and structure checks remain in the coverage plan.
<!-- does NOT cover: wider family and structure coverage or release qualification -->
