# After Task: VP() temporal/spatial shares and extract_proportions() component scope

**Branch**: `cursor/issue-1728-vp-temporal-spatial-1225`
**Date**: `2026-12-25`
**Roles (engaged)**: Emmy, Fisher, Gauss, Curie, Rose, Pat

## 1. Goal

Close the two follow-ups left by #1550 on issue #1728: `VP()` named temporal and spatial components as omitted instead of computing their shares, and `extract_proportions()` likewise omitted those stationary shares. The `(1 | group)`, `propto` and multi-kernel extras stay omitted from `extract_proportions()` by default.

## 2. Implemented

- `VP()` now adds `spatial_rr` / `spatial_diag` and `temporal_rr` / `temporal_diag` when the fitted report slots are present.
- Intercept-only spatial fields are converted from the SPDE field scale to the linear-predictor scale with the Matérn \(\nu = 1\), \(d = 2\) factor \(1 / (4\pi\kappa^2)\). Temporal AR1 / OU states already have stationary variance 1, so the shared column is `rowSums(Lambda_temporal^2)` and the diagonal column is the per-trait variance from `extract_temporal()`.
- Spatial slope fields stay omitted, because their variance changes with the covariate.
- `extract_proportions()` includes `shared_spatial` / `unique_spatial` / `shared_temporal` / `unique_temporal` by default. The new argument `include_vp_components` defaults to `FALSE`, so `(1 | group)`, `propto` and multi-kernel columns stay omitted unless the caller asks for them.
- Wald reconstruction, profile denominators and the `proportion:` vocabulary now include the new default components, so those shares are not treated as zero.
- Fake VP fixtures that set `spde = TRUE` or `temporal$active = TRUE` without report slots still omit those components, so the existing #1395 tests stay valid.

## 3. Files Changed

- `R/output-methods.R`
- `R/extract-omega.R`
- `R/proportions-ci.R`
- `R/profile-derived.R`
- `R/z-confint-gllvmTMB.R`
- `man/VP.Rd`
- `man/extract_proportions.Rd`
- `man/confint.gllvmTMB_multi.Rd`
- `tests/testthat/test-vp-temporal-spatial-1728.R`
- `docs/dev-log/after-task/2026-12-25-vp-temporal-spatial-1728.md`

Intentionally not touched: `NEWS.md`, `.github/`, `docs/dev-log/check-log.md`, `AGENTS.md`. Register rows EXT-32 and EXT-34 were left unchanged.

## 3a. Decisions and Rejected Alternatives

- Decision: include spatial and temporal shares in both `VP()` and default `extract_proportions()`. Rationale: those components have a single stationary per-trait variance, which is the #1728 gap. Rejected alternative: keep naming them as omitted.
- Decision: keep `extract_proportions()` default omission of `(1 | group)`, `propto` and multi-kernel terms, and add opt-in `include_vp_components = FALSE`. Rationale: existing public defaults stay backwards-compatible, and the #1395 test that `(1 | study)` is omitted still holds. Rejected alternative: change the default component set of `extract_proportions()`.
- Decision: convert spatial variance with \(1 / (4\pi\kappa^2)\). Rationale: that is the package's documented Matérn continuum conversion. Rejected alternative: report the raw SPDE field-scale variance.

## 4. Checks Run

Environment: `OPENBLAS_NUM_THREADS=1 OMP_NUM_THREADS=1`, `TMB::openmp(1)`, `NOT_CRAN=true`, `pkgload::load_all(".")`.

Reproduction on `origin/main` @ `77fe55fa5`, then after the fix, using the same seeds:

- Temporal `temporal_indep()`: before, `VP()` warned and returned `residual = 1` while `extract_temporal()` reported variances 0.0657, 0.0254, 0.0734. After, `VP()` returned `temporal_diag` shares 0.487, 0.269, 0.515 with no omission.
- Spatial `spatial_indep()`: before, `VP()` warned and returned `residual = 1` while the Matérn marginal variance for trait `a` was 0.2183 against residual 0.2845. After, `VP()` returned `spatial_diag = 0.434` for trait `a`.
- Group fit: default `extract_proportions()` still omits `(1 | study)`. `include_vp_components = TRUE` matches `VP()` shares, including `re_int_study` 0.730–0.801.

Targeted tests:

- `tests/testthat/test-vp-temporal-spatial-1728.R`: FAIL 0 / PASS 41
- `tests/testthat/test-vp-components-1395-1399.R`: FAIL 0 / SKIP 1 / PASS 89 (ggplot2 plot test skipped)
- `tests/testthat/test-ordiplot-VP.R`: FAIL 0 / PASS 32
- `tests/testthat/test-extract-omega.R`: FAIL 0 / PASS 29
- `tests/testthat/test-proportions-cluster-components.R`: FAIL 0 / PASS 15
- `tests/testthat/test-cov-1125x4g-proportions-extract.R`: FAIL 0 / PASS 13
- `tests/testthat/test-profile-proportions.R`: FAIL 0 / SKIP 19 / PASS 1 (heavy tests)
- `tests/testthat/test-proportions-ci.R`: FAIL 0 / SKIP 4 / PASS 10 (heavy tests)

Not run: full `devtools::test()`, `devtools::check()`, `pkgdown::check_pkgdown()`, `roxygen2::roxygenise()`. Rd files were updated by hand to match the roxygen text.

## 5. Tests of the Tests

The new file fails on the pre-fix behaviour: temporal and spatial `VP()` returned `residual = 1` and named the omitted component. Boundary checks cover missing report slots, a spatial slope field, and a non-scalar `include_vp_components`. The Wald/profile reconstruction tests would catch a silent zero for the new components.

## 6. Consistency Audit

- `rg -n "does not convert it to a per-trait variance|these shares do not add them yet|spatial fields, random-slope" R man tests` — no remaining hits.
- `rg -n "include_vp_components" R man tests` — argument, default `FALSE`, and tests agree.
- `rg -n "shared_spatial|unique_temporal|spatial_diag|temporal_diag" R/output-methods.R R/extract-omega.R R/proportions-ci.R R/profile-derived.R R/z-confint-gllvmTMB.R` — VP, extractor, Wald, profile and vocabulary all name the new components.

## 7. Roadmap Tick

N/A.

## 7a. GitHub Issue Ledger

Inspected itchyshin/gllvmTMB#1728, #1395 and #1399. No issue comments, closes or new issues.

## 8. What Did Not Go Smoothly

`graft` was not installed and `graft/` was absent, so context came from source. The first `TMB::openmp(1)` call ran before the package DLL was loaded. Heavy proportion-interval tests stayed skipped under the default test gate.

## 9. Team Learning

- Emmy: the extractor default stayed backwards-compatible by adding an opt-in argument rather than changing the existing component set.
- Fisher: Wald and profile paths had to learn the new default components; otherwise intervals would have treated them as zero.
- Gauss: spatial shares needed the documented Matérn conversion; the raw SPDE scale is not comparable with the residual.
- Curie: the new tests pin both the conversion identity and the unchanged `(1 | group)` default.
- Rose: help pages and omitted-component wording were updated with the code; NEWS and the validation-debt register were left for a later maintainer slice.
- Pat: a temporal or spatial fit now reports a share for the component the warning used to name.

## 10. Known Limitations And Next Actions

Spatial slope fields, random slopes, `meta_V()` and response-column slopes remain omitted. Default `extract_proportions()` still leaves out `(1 | group)`, `propto` and multi-kernel terms. Register rows EXT-32 and EXT-34 remain stale until a documentation slice updates them. Temporal `confint()` remains unavailable on temporal fits.
