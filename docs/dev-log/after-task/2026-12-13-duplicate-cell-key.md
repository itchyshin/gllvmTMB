# After Task: valid unit-trait key for the duplicate-cell guard

**Branch**: `cursor/1127fx-1951`
**Date**: 2026-12-13
**Roles (engaged)**: Curie, Boole, Grace, Rose

## 1. Goal

CI on `cc1754515` aborted ordinary multi-trait fits inside `.gllvmTMB_check_unique_observed_cells()` with keys such as `"11:0"`. The guard has to keep refusing a copied `(unit, trait)` row, including the grouped site-by-species case, without refusing legitimate replicates.

## 2. Implemented

`"11:0"` is unit 11 and trait 0. `cc1754515` keyed the guard on `site_species_id`. When `unit_obs` is omitted, `site_species` is `paste(unit, placeholder)` and collapses onto the unit, so every replicate of trait 0 shares that key.

The cell id is now:

- `site_species_id` when that factor splits the unit, crossed with replicate indices that vary inside the cell;
- otherwise the unit id crossed with those same indices (`observation`, `occasion`, `rep`, `visit`, `source`, `sample`, ...);
- otherwise one id per row, except when an index is a row id after exact copies are set aside. A copied `unit_observation` from `simulate_unit_trait()` still collides. Two assays of one Pastes sample do not, including a tied strength.

No likelihood, family, or formula grammar change. The error class and message are unchanged.

## 3. Files Changed

- `R/exact-marginal-gaussian.R` — `.gllvmTMB_observed_cell_unit_id()`
- `R/fit-multi.R` — call site
- `tests/testthat/test-issue-1951-duplicate-unit-trait.R`
- `docs/dev-log/check-log.d/2026-12-13-1951-duplicate-cell-key.md`
- `docs/dev-log/after-task/2026-12-13-duplicate-cell-key.md`

No README, NEWS, ROADMAP, vignette, or `man/*.Rd` change. The user-facing error text is unchanged.

## 3a. Decisions and Rejected Alternatives

Decision: do not key every row on `site_id` or on `site_species_id` alone. `site_id` refuses a real site-by-species cross. `site_species_id` refuses within-unit replicates once `site_species` is only a relabeling of the unit.

Rejected: treating every repeated `(unit, trait)` as an error. Ordinal draws, multinomial replicates, temporal occasions, and the two Pastes assays are real rows. Rejected: requiring the response to differ. Ordinal categories and four Pastes strengths tie, and those fits must proceed.

## 4. Checks Run

`OMP_NUM_THREADS=1 OPENBLAS_NUM_THREADS=1` and `TMB::openmp(1)`, `NOT_CRAN=true`.

| Check | Result |
| --- | --- |
| `test-issue-1951-duplicate-unit-trait.R` | 3 tests, 16 passed, 0 failed, 0 errors, 0 skipped |
| `test-fix-1804-character-family.R` | 2 tests, 9 passed, 0 failed |
| `test-issue-1574-explicit-ordinal-indep.R` | 3 tests, 8 passed, 0 failed |
| `test-nongaussian-latent-slope-psi-warn.R` | 2 tests, 2 passed, 0 failed |
| `test-temporal-program-bootstrap.R` | 3 tests, 12 passed, 0 failed |
| example `isdm_sources` | 17 expressions, no error, 0 warnings |
| example `families` | 73 expressions, no error, 0 warnings |
| `lme4::Pastes` smoke | PASS, convergence 0 |

Not run: full shard 1/4, `devtools::test()`, `R CMD check`, loading-profile at `n_units = 100`, the N=300 multinomial recovery, and `fm_nest`.

## 5. Tests of the Tests

The new helper expectations fail if a copied `unit_observation` is given a unique id, if two within-unit observations collide, if tied ordinal rows with no index are refused, or if two Pastes assays (one pair tied) collide. The existing `gllvmTMB()` expectations still require class `gllvmTMB_duplicate_unit_trait_cell` on a copied site-by-species row and a successful fit on the clean cross.

## 6. Consistency Audit

```
rg -n "nocov" R/exact-marginal-gaussian.R R/fit-multi.R tests/testthat/test-issue-1951-duplicate-unit-trait.R
rg -n "unit_id = site_species_id" R/fit-multi.R
```

No `nocov` hits. The fit no longer passes `site_species_id` straight into the guard. No public wording to sweep.

## 7. Roadmap Tick

N/A. No `ROADMAP.md` row changed.

## 7a. GitHub Issue Ledger

Inspected #1951 (the copied-row refusal) and draft PR #1973. No comment, close, or new issue. The PR stays draft.

## 8. What Did Not Go Smoothly

The first row-id rule treated any exact copy of `sample` as a reason to key every Pastes row on `sample`. Four samples in `lme4::Pastes` have identical paired strengths, so that rule aborted the whole fit. The row id is now a column that is unique within the trait after exact copies are removed.

## 9. Team Learning

Curie: the #1951 tests only rbind `simulate_*` rows, which carry `unit_observation` or `site_species`. A guard that passes those tests can still abort Pastes, ordinal replicates, and temporal occasions. The new expectations cover a tied assay and a no-index ordinal tie.

Boole: the printed key is `paste(unit_id, trait_id)`, so the second field of `"11:0"` is the trait.

Grace: `NOT_CRAN` must be set or `skip_on_cran()` skips the fits that actually call the guard.

Rose: an exact tied replicate is not the same event as a duplicated row id. Keying the whole frame on the tied column punishes the rows that are not ties.

## 10. Known Limitations And Next Actions

A repeated `(unit, trait)` with no replicate-index column and no splitting `site_species` is allowed, which is what ordinal and multinomial replicates need. A copied row that has neither a row id nor a splitting `site_species` is not refused. CI on the branch is the next check; this session did not run shard 1/4.
