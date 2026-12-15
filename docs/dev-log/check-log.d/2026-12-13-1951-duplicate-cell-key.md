# Check-log: duplicate-cell key (#1951)

**Goal:** Confirm the duplicate `(unit, trait)` guard still refuses a copied row, and that ordinary replicates no longer abort with a key such as `"11:0"`.

**Commands:**

    OMP_NUM_THREADS=1 OPENBLAS_NUM_THREADS=1 NOT_CRAN=true \
      R CMD INSTALL --library="$HOME/R/library" --no-docs --no-multiarch .
    OMP_NUM_THREADS=1 OPENBLAS_NUM_THREADS=1 NOT_CRAN=true \
      Rscript --vanilla -e 'TMB::openmp(1); testthat::test_file(...)'

Test files: `test-issue-1951-duplicate-unit-trait.R`, `test-fix-1804-character-family.R`, `test-issue-1574-explicit-ordinal-indep.R`, `test-nongaussian-latent-slope-psi-warn.R`, `test-temporal-program-bootstrap.R`.

Examples, via `tools::Rd2ex(..., commentDonttest = FALSE)` then `eval`: `man/isdm_sources.Rd`, `man/families.Rd`.

Smoke: `lme4::Pastes` with `unit = "batch"`, `trait = cask`, `n_init = 1`, `se = FALSE`.

**Results:**

| Check | Result |
| --- | --- |
| `test-issue-1951-duplicate-unit-trait.R` | 3 tests, 16 expectations passed, 0 failed, 0 errors, 0 skipped |
| `test-fix-1804-character-family.R` | 2 tests, 9 expectations passed, 0 failed, 0 errors |
| `test-issue-1574-explicit-ordinal-indep.R` | 3 tests, 8 expectations passed, 0 failed, 0 errors |
| `test-nongaussian-latent-slope-psi-warn.R` | 2 tests, 2 expectations passed, 0 failed, 0 errors |
| `test-temporal-program-bootstrap.R` | 3 tests, 12 expectations passed, 0 failed, 0 errors |
| example `isdm_sources` | 17 expressions, error none, 0 warnings |
| example `families` | 73 expressions, error none, 0 warnings |
| Pastes smoke | PASS, class `gllvmTMB`, convergence 0 |

**Not run:** shard 1/4 as a whole, `devtools::test()`, `R CMD check`, `pkgdown`, the N=300 cross-family multinomial recovery, `test-loading-profile-refit-1584.R` (the `n_obs_per_unit = 2` shape is covered by the new #1951 fit), and `fm_nest` (glmmTMB is not installed here).

**Claim boundary:** This is a guard-key correction. It does not change a likelihood, family, formula grammar, validation-debt row, or public wording. `"11:0"` is unit 11 and trait 0, not a zero `site_species_id`.

Consistency searches:

    rg -n "nocov" R/exact-marginal-gaussian.R R/fit-multi.R tests/testthat/test-issue-1951-duplicate-unit-trait.R
    rg -n "gllvmTMB_observed_cell_unit_id|gllvmTMB_check_unique_observed_cells" R/fit-multi.R

No `nocov` hits. The fit path calls the new helper.
