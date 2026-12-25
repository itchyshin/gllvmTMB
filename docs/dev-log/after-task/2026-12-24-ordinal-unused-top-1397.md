# After Task: Ordinal unused top-level diagnostic (#1397)

**Branch**: `cursor/issue-1397-ordinal-boundary-1224`
**Date**: `2026-12-24`
**Roles (engaged)**: Ada / Boole / Pat / Curie / Rose

## 1. Goal

Close the remaining #1397 follow-up on current `origin/main`: a factor ordinal response whose highest declared level is never observed still fitted a smaller K with no fit-time warning and with every `check_gllvmTMB()` row PASS. The empty-intermediate warning (#1541) and the `boundary_ordinal_cutpoint` flag (#1833) were already on `main`.

## 2. Implemented

- Fit-time warning of class `gllvmTMB_ordinal_unused_top_level` when a factor or ordered-factor ordinal response has unused top levels. Fitted K remains the largest observed code, so estimates match the previous K fit.
- `fit$ordinal_unused_top` records the unused labels and fitted K. `check_gllvmTMB()` adds an `ordinal_unused_top_level_<trait>` WARN row from that record.
- Integer responses still cannot declare intended K. That case stays silent and documented.
- Family help for `ordinal_probit()` and `ordinal_logit()` now describes the factor warning and the remaining integer limitation.

No `ordinal_K` argument was added. The family constructors still take only `link`. Declared K is taken from factor `levels()` versus observed codes.

## 3. Files Changed

- `R/fit-multi.R`
- `R/diagnose.R`
- `R/families.R`
- `man/ordinal_probit.Rd`
- `man/ordinal_logit.Rd`
- `tests/testthat/test-ordinal-boundary-1397.R`
- `docs/dev-log/after-task/2026-12-24-ordinal-unused-top-1397.md`

`NEWS.md`, `.github/`, `docs/dev-log/check-log.md`, and `AGENTS.md` were left unchanged, as requested.

## 3a. Decisions and Rejected Alternatives

- Decision: warn and keep fitted K. Rationale: changing K would change default estimates for existing factor fits. Rejected alternative: fit the declared factor K and treat unused top levels as empty categories. Confidence: high.
- Decision: do not add `ordinal_K`. Rationale: that is a public API change; factor levels already declare K when the user supplies them. Rejected alternative: a new constructor argument. Confidence: high.

## 4. Checks Run

Reproduction on `origin/main` at `77fe55fa5`, then after the change, with `OPENBLAS_NUM_THREADS=1`, `OMP_NUM_THREADS=1`, `TMB::openmp(1)`, `NOT_CRAN=true`.

Original empty-middle integer repro (`set.seed(8)`, category 3 recoded to 4):

- Before this branch, already on `main`: fit-time empty-category warning; `fit_health$boundary_flags = boundary_ordinal_cutpoint`; `check_gllvmTMB()` `boundary_flags` WARN. Log-increment still `-21.50` with SE `9546`.
- After this branch: same estimates and the same WARN.

Unused top category, ordered factor with levels 1:5 and no 5s:

- Before: no warning; two free increments; every `check_gllvmTMB()` row PASS.
- After: warning naming top level `"5"` and `K = 4`; two free increments; `ordinal_unused_top_level_a` WARN.

Integer unused top (codes 1..4 only): still silent; K shrinks to 4.

Targeted tests:

```
NOT_CRAN=true OPENBLAS_NUM_THREADS=1 OMP_NUM_THREADS=1
pkgload::load_all(); TMB::openmp(1)
testthat::test_file() on ordinal + check files listed below
TOTAL pass=423 fail=0 error=0 skip=15
```

Files: `test-ordinal-boundary-1397.R` (37), `test-boundary-flags-1397.R` (16), `test-issue-1397-ordinal-empty-category.R` (4), `test-ordinal-probit.R`, `test-ordinal-logit.R`, `test-ordinal-loading-default-897.R`, `test-issue-1484-ordinal-floor-documented.R`, `test-issue-1574-explicit-ordinal-indep.R`, `test-issue-1949-ordinal-predict-response.R`, `test-select-lv-ordinal.R`, `test-tiers-ordinal.R` (2 skipped heavy), `test-check-consistency.R`, `test-check-identifiability.R` (13 skipped heavy), `test-check-dispersion-ceilings.R`, `test-check-auto-residual.R`, `test-gllvmTMB-diagnose.R`, `test-boundary-flags-1119.R`, `test-mapped-off-boundary-flags.R`, `test-slope-boundary-flag.R`, `test-diagnose-ordinal-spde-sweep.R`.

Heavy matrix/recovery files skipped under the default gate: `test-ordinal-recovery-depth.R`, `test-matrix-ordinal-unit.R`, `test-matrix-slope-ordinal.R`.

`roxygen2::roxygenise(roclets = "rd")` regenerated `man/ordinal_probit.Rd` and `man/ordinal_logit.Rd`. Unrelated Rd drift from that run was restored and not committed.

Stale-wording scans:

```
rg "Known limitation — unobserved top" R man tests
rg "ordinal_unused_top_level" R man tests
rg "unobserved top category" R/families.R man/ordinal_probit.Rd man/ordinal_logit.Rd
```

## 5. Tests of the Tests

`tests/testthat/test-ordinal-boundary-1397.R` covers:

- failure-before-fix: unused top factor levels previously produced no warning and no check row;
- boundary: unused top, two unused top levels, integer unused top, fully observed factor;
- acceptance: unused-top warning leaves the K = 4 objective and parameters unchanged versus the integer recode.

## 6. Consistency Audit

- `rg "Known limitation — unobserved top" R man tests` — no remaining matches; help text now describes the factor warning.
- `rg "ordinal_unused_top_level" R man tests` — warning class, check row, help, and tests agree.
- Existing `test-boundary-flags-1397.R` still pins integer unused top as unflagged by `boundary_ordinal_cutpoint`. That remains true.

## 7. Roadmap Tick

N/A. No `ROADMAP.md` row changed.

## 7a. GitHub Issue Ledger

- Inspected: https://github.com/itchyshin/gllvmTMB/issues/1397 and its comments.
- Inspected merged PRs #1541 and #1833.
- Noted open overlapping PR #2190, which also edits `R/fit-multi.R`, `R/diagnose.R`, and `R/families.R`. This branch is off current `origin/main` and does not include that batch.
- Issue #1397 left open; this draft PR does not close it.

## 8. What Did Not Go Smoothly

The first unused-top warning used a cli plural without a quantity and aborted the fit. The `>` bullet now calls `cli::qty()`. `roxygen2::roxygenise()` also rewrote unrelated Rd files; those were restored.

## 9. Team Learning

- Boole: declared K comes from factor levels, not from a family argument. Integer codes still cannot support the check.
- Pat: the warning names the unused labels, the fitted K, and `droplevels()` as the next step.
- Curie: the new tests pin both the warning and the unchanged K = 4 estimates.
- Rose: help text, check row name, and tests use the same `ordinal_unused_top_level_<trait>` label.

## 10. Known Limitations And Next Actions

- Integer ordinal responses with an unused intended top category remain undetectable.
- Wide `traits()` fits whose factor columns have different `levels()` can still fail in `tidyr::pivot_longer()` on current `main`; that is outside this slice.
- Open PR #2190 overlaps these files and should be reconciled before either lands.
