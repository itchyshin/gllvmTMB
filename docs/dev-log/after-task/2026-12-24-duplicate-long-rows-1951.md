# After Task: Refuse invalid duplicate long-format observation rows

**Branch**: `cursor/issue-1951-duplicate-long-rows-1224`
**Date**: `2026-12-24`
**Roles (engaged)**: Curie / Boole / Pat / Rose

## 1. Goal

Stop the native Laplace path from silently fitting copied long-format rows that repeat an already identified observation. Issues #1951 and #1907 showed that appending one duplicate row could change `logLik()` and, in the Gaussian single-observation case, leave `convergence = 1`. The guard must still admit legitimate repeated measurements: two-level / repeated-measures data, site-species tables, unlabeled replicates, binomial replicate rows, temporal occasions, and replicated temporal measurements.

## 2. Implemented

`gllvmTMB()` now aborts before the likelihood is assembled when long-format data repeat an observation key. The key is `(unit, trait)` plus any observation-index columns that actually distinguish repeated measurements: a supplied `unit_obs` column, `observation`, `unit_observation`, `site_species` when it varies within a unit, temporal `series` / `time` / `occasion`, `measurement`, `rep`, and a temporal `replicate =` column.

The existing exact-copy warning remains for copies that have no observation index. Wide `traits()` input is left on that warning path, because the stacked rewrite invents a `site_species` value that does not identify a second visit. `logLik()` defaults are unchanged.

## 3. Files Changed

- `R/gllvmTMB.R`
- `tests/testthat/test-duplicate-long-rows-1951.R`
- `docs/dev-log/after-task/2026-12-24-duplicate-long-rows-1951.md`

`NEWS.md`, `docs/dev-log/check-log.md`, `AGENTS.md`, and `.github/` were left unchanged.

## 3a. Decisions and Rejected Alternatives

Decision: refuse only indexed duplicate observation keys. Rationale: a blanket unique `(unit, trait)` rule would also stop ordinary replicated data, two-level fits, and site-species tables. Rejected alternative: refuse every repeated `(unit, trait)` pair. Confidence: high for the issue repros and the targeted suite; unlabeled copies without an index still warn and fit.

## 4. Checks Run

Reproduction on `origin/main` @ `77fe55fa5`:

```r
# #1951
baseline logLik= -26.91228  conv= 0
duplicate logLik= 35.51847  conv= 1
nobs= 17  nrow= 17

# #1907
convergence = 0, nrow = 155, nobs = 155
```

After this branch, both duplicate fits abort with class `gllvmTMB_duplicate_observation_rows`. The clean #1951 baseline remains `logLik = -26.91228`, `conv = 0`.

Targeted tests with `OPENBLAS_NUM_THREADS=1`, `OMP_NUM_THREADS=1`, `TMB::openmp(1)`, `NOT_CRAN=true`:

```
test-duplicate-long-rows-1951.R          PASS=22 FAIL=0 SKIP=0 ERROR=0
test-exact-copy-rows.R                   PASS=713 FAIL=0 SKIP=0 ERROR=0
test-simulate-unit-trait.R               PASS=38 FAIL=0 SKIP=1 ERROR=0
test-print-labels.R                      PASS=12 FAIL=0 SKIP=0 ERROR=0
test-gaussian-reml.R                     PASS=31 FAIL=0 SKIP=2 ERROR=0
test-simulate-site-trait.R               PASS=83 FAIL=0 SKIP=0 ERROR=0
test-temporal-sixth-source-engine.R      PASS=94 FAIL=0 SKIP=0 ERROR=0
test-temporal-ar1-parser.R               PASS=12 FAIL=0 SKIP=0 ERROR=0
test-temporal-sixth-source-api.R         PASS=14 FAIL=0 SKIP=0 ERROR=0
test-temporal-program-spatial-replicated.R PASS=47 FAIL=0 SKIP=0 ERROR=0
test-temporal-program-kernel-replicated.R  PASS=32 FAIL=0 SKIP=0 ERROR=0
test-temporal-program-phylo-replicated.R   PASS=24 FAIL=0 SKIP=0 ERROR=0
test-temporal-program-animal-replicated.R  PASS=40 FAIL=0 SKIP=0 ERROR=0
test-spatial-mode-dispatch.R             PASS=12 FAIL=0 SKIP=0 ERROR=0
test-spatial-orientation.R               PASS=18 FAIL=0 SKIP=0 ERROR=0
test-spatial-deprecation.R               PASS=11 FAIL=0 SKIP=0 ERROR=0
test-spatial-latent-unique-fold.R        PASS=29 FAIL=0 SKIP=0 ERROR=0
test-matrix-binomial-logit-unit.R        PASS=0 FAIL=0 SKIP=4 ERROR=0
test-cbind-binomial-weights.R            PASS=1 FAIL=0 SKIP=0 ERROR=0
test-binomial-cbind-missing-response.R   PASS=3 FAIL=0 SKIP=0 ERROR=0
test-cv-binomial-response.R              PASS=70 FAIL=0 SKIP=0 ERROR=0
test-predict-newdata-binomial-single-trial-1982.R PASS=36 FAIL=0 SKIP=0 ERROR=0
test-fitted-multi.R                      PASS=25 FAIL=0 SKIP=0 ERROR=0
test-fit-health-converged.R              PASS=15 FAIL=0 SKIP=0 ERROR=0
test-unused-grouping-slots.R             PASS=13 FAIL=0 SKIP=0 ERROR=0
test-aghq-laplace-agreement.R            PASS=152 FAIL=0 SKIP=0 ERROR=0
TOTAL PASS=1547 FAIL=0 SKIP=7 ERROR=0
```

The first targeted pass of the new file recorded optimizer `NA/NaN` warnings on a tiny replicated temporal fixture; the later re-run of that file after `suppressWarnings()` was PASS=22 FAIL=0 SKIP=0 ERROR=0 WARN=0.

`graft` was not installed in this environment, so context came from the issues, source, and tests.

## 5. Tests of the Tests

The new file fails on `origin/main` because the duplicate #1951 and #1907 fits currently succeed. Boundary cases cover two-level repeats, unlabeled replicates, wide input, binomial `rep` rows, temporal occasions, and replicated temporal `measurement` rows. Feature combination: Bernoulli unique cells fit, and a copied indexed Bernoulli row is refused.

## 6. Consistency Audit

```sh
rg "gllvmTMB_duplicate_observation_rows" R tests
rg "duplicate observation rows" R tests
```

Both patterns hit the new abort and the new test file only. No reader-facing article or NEWS claim was added.

## 7. Roadmap Tick

N/A. No `ROADMAP.md` row changed.

## 7a. GitHub Issue Ledger

Inspected https://github.com/itchyshin/gllvmTMB/issues/1951 and https://github.com/itchyshin/gllvmTMB/issues/1907. Both remain open. No issue comment, assignment, or review request was posted.

## 8. What Did Not Go Smoothly

A first uniqueness rule that treated every extra column as an index broke exact-copy, CV binomial, and replicated temporal tests. The guard had to ignore placeholder `site_species`, keep unlabeled copies on the warning path, and read temporal `replicate =` columns.

## 9. Team Learning

Curie: the regression file has to fit the legitimate repeated-measures cases, otherwise a uniqueness check looks correct on the issue repro and fails the suite. Boole: `(unit, trait)` is not the observation key once an index column is present. Pat: the abort names the duplicated key and the columns that distinguish repeats. Rose: existing exact-copy tests still require unlabeled copies to fit with a warning, so that path was left intact.

## 10. Known Limitations And Next Actions

Copies with no observation-index column still warn and fit, matching the current exact-copy tests. NEWS was not updated in this draft. Maintainer review is needed before any public wording change.
