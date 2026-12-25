# Collapsed spatial range on the replicated temporal+spatial fixture

**Branch**: `cursor/issue-1933-temporal-spatial-kappa-1225`
**Date**: `2026-12-25`
**Roles (engaged)**: Ada (implementation), Fisher (boundary classification)

## 1. Goal

Issue #1933: the shipped replicated temporal+spatial Gaussian fixture reports
optimizer convergence 0 with AR1 `phi` near 0.9 and SPDE `kappa` in the
hundreds, while `check_gllvmTMB()` still treated the fit as healthy. After
PR #1932, that fixture should be classified as a boundary fit.

## 2. Implemented

A fitted SPDE range whose practical range (`sqrt(8) / kappa`) is below 2% of
the coordinate-domain diameter is now a boundary parameter. The same 0.02
cut-off is already used by the multinomial spatial-range screen.
`fit$fit_health$convergence_status` becomes `"boundary"`, and
`check_gllvmTMB()` adds a `spatial_range_collapse` row. Optimizer starts and
public defaults are unchanged. The flag is stored on `boundary_params` only,
so the automatic warm restart is unchanged.

On current `origin/main` the fixture still fitted with `convergence = 0`,
`phi ≈ 0.897`, `kappa ≈ 743`, `convergence_status = "converged"`. After this
change the same numbers remain, and the status is `"boundary"`.

Mathematical contract: no likelihood, formula grammar, family, or public
API default change.

## 3. Files Changed

- `R/diagnose.R`
- `man/check_gllvmTMB.Rd`
- `tests/testthat/test-temporal-spatial-kappa-1933.R`
- `docs/dev-log/after-task/2026-12-25-temporal-spatial-kappa-1933.md`

`NEWS.md`, `.github/`, `docs/dev-log/check-log.md`, and `AGENTS.md` were left
untouched, as requested.

## 3a. Decisions and Rejected Alternatives

Decision: classify a collapsed range as a boundary, using the existing 0.02
range/diameter cut-off. Rejected: changing the `log_kappa_spde` start, which
would change fitted values. Rejected: putting the flag on `boundary_flags`,
which also decides the warm restart. `phi ≈ 0.90` is high persistence, not a
numerical bound, so it is not itself a boundary flag.

## 4. Checks Run

Reproduction on `origin/main` @ `77fe55fa5`, `OPENBLAS_NUM_THREADS=1`,
`OMP_NUM_THREADS=1`, `TMB::openmp(1)`:

- `opt$convergence == 0`
- `phi ≈ 0.8968`
- `kappa ≈ 743.4`
- practical range / diameter `≈ 0.00269`
- `convergence_status == "converged"`
- `check_gllvmTMB()` PASS on optimizer, gradient, and boundary flags

After the change, same fixture: status `"boundary"`, `spatial_range_collapse`
WARN, `boundary_kappa_spde`.

Targeted tests with the same thread settings and `NOT_CRAN=true`:

- `tests/testthat/test-temporal-spatial-kappa-1933.R`: 3 tests, 24 expectations, 0 failed
- `tests/testthat/test-spatial-no-field-plateau.R`: 4 tests, 0 failed
- `tests/testthat/test-temporal-program-spatial-replicated.R`: 8 tests, 0 failed
- `tests/testthat/test-fit-health-prior-contract.R`: 8 tests, 0 failed
- `pkgdown::check_pkgdown()`: no problems found

## 5. Tests of the Tests

The new fixture test asserts the observed pathology (`kappa > 100`,
range/diameter `< 0.02`) and the new boundary classification. A mock metric
test fails if a healthy `kappa = 2` is flagged or a collapsed `kappa = 743`
is not. A healthy `spatial_indep()` fit on the plateau fixture must stay
`"converged"`.

## 6. Consistency Audit

The 0.02 cut-off matches `multinomial_range_collapse_thresh`. Reader-facing
help text names the new row in plain language and carries no register codes.

## 7. Roadmap Tick

N/A.

## 7a. GitHub Issue Ledger

refs #1933. Classification only; the optimizer still returns the collapsed
range.

## 8. Definition of Done

Implementation, tests, documentation, and this report are present. No new
family, keyword, or advertised capability. Simulation recovery is not
applicable: the change is a diagnostic, not a new estimator.
