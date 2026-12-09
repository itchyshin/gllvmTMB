# Trait intercepts in LV summaries

**Branch** `codex/lv-intercept-summary` in both packages
**Date** 2026-12-09
**Review** Codex self-review

## 1. Goal

Show a trait's fitted baseline on the same line as its predictor-informed latent variable (LV) effect.

## 2. Implemented

The native R summary evaluates the existing fixed-effect design at one row per trait. The R-to-Julia summary uses the bridge's retained trait baselines. Native Julia fit displays use the fitted intercepts where the fit records an intercept design. Raw Gaussian fits without a fixed intercept and native ordinal fits display the induced LV effects without an intercept column.

The response-link predictor still combines the existing fixed mean and the loading times the latent score. For an LV-only predictor design, the induced trait slope is still the corresponding column of `Lambda %*% t(alpha_lv)`. The change is confined to reporting. The models, coefficient extractors, formula grammar, and fitting and inference paths retain their original behavior.

## 3a. Decisions and Rejected Alternatives

R displays the baseline beside each contrast so its trait label stays visible. Julia uses a matrix with one row per trait and one column per design term. An arbitrary Julia fixed-effect design carries no formula metadata from which to identify a baseline.

## 4. Files Touched

- R display in `R/methods-gllvmTMB.R` and `R/julia-bridge.R`.
- R regression coverage in `tests/testthat/test-summary-lv-effects.R`, `tests/testthat/test-lv-factor-runtime.R`, and `tests/testthat/test-julia-bridge.R`.
- Julia display and regression coverage in GLLVModels.jl's `src/postfit.jl` and `test/test_lv_predictor.jl`.
- This report and `docs/dev-log/check-log.d/2026-12-09-lv-intercept-summary.md`.

## 5. Checks Run

- Native R summary tests passed 70 assertions.
- Native R factor runtime tests passed 47 assertions, including reconstruction of the link-scale mean from the displayed baseline and factor contrasts.
- The retained R bridge payload regression passed 26 assertions. A live Gaussian R-to-Julia fit with three factor levels displayed both contrasts beside the existing baseline for each trait and returned identical extractor output before and after display.
- Julia 1.12 predictor-informed tests passed 32 assertions. The existing validation tests emitted two identifiability warnings for deliberately unsupported variance structures.
- `git diff --check` passed in both worktrees.

## 6. Tests of the Tests

The summary tests compare the displayed values with the fitted coefficients and check that the extractor output is identical. The factor test detects row misalignment and swapped contrasts through the reconstructed mean. The Julia Gaussian test exercises both a fitted trait-intercept design and the zero-mean path.

## 7. Roadmap Tick

N/A. This change reuses fitted coefficients.

## 7a. Issue Ledger

The request came from the maintainer in chat. The pre-edit open PR listing showed no matching LV summary change. No GitHub issue was opened or updated.

## 8. Consistency Audit

`rg -n 'trait_intercept|Induced trait effects' R/methods-gllvmTMB.R R/julia-bridge.R ../GLLVModels.jl/src/postfit.jl` confirmed the baseline label at all three displays. Validation rows LV-01 and LV-04 continue to describe the existing model scope. The files changed contain no formula or example revision. Generated help, pkgdown, and roadmap updates are outside this display change.

## 9. What Did Not Go Smoothly

The installed R package was older than the worktree. The native tests were rerun against a newly compiled worktree build. The Julia worktree needed dependency instantiation before it could load. Starting JuliaCall with the package project active resolved a dependency version conflict on the first live attempt. The report structure passed validation. The repository-wide validator also flagged open gates in unrelated iSDM and temporal AR(1) lanes.

## 10. Known Residuals

Evidence is limited to the focused regressions and the admitted model paths they exercise. Full package checks and three-platform CI were outside this local change.

## 11. Team Learning

Checking the fitted design is more reliable than deriving trait names from coefficient labels. For Julia, the Gaussian fit's mean-design metadata identifies which stored coefficients are intercepts.

## 12. Cross-Product Coverage

The change covers native R summaries, R summaries of Julia fits, and native Julia fit display. Tests cover saved bridge coefficients and the native R and Julia fits. The reporting evidence does NOT cover other inference methods or unsupported combinations of model terms.
