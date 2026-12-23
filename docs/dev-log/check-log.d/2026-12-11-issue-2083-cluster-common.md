# Check-log: cluster `indep(common = TRUE)` (#2083)

**Goal:** Confirm that `indep(..., common = TRUE)` and `scalar()` on the `cluster` and `cluster2` slots pool to one shared trait variance, that the unit-slot pool and default cluster `indep()` stay at the issue's reference numbers, and that multinomial still refuses the request.

**Commands:**

    OPENBLAS_NUM_THREADS=1 OMP_NUM_THREADS=1 R_LIBS=/tmp/Rlib R_LIBS_USER=/tmp/Rlib \
      R CMD INSTALL --preclean --library=/tmp/Rlib .

    OPENBLAS_NUM_THREADS=1 OMP_NUM_THREADS=1 R_LIBS=/tmp/Rlib R_LIBS_USER=/tmp/Rlib \
      Rscript --vanilla -e 'library(gllvmTMB); library(testthat); TMB::openmp(1); testthat::test_file("tests/testthat/test-issue-2083-cluster-indep-common.R", reporter = "summary")'

    NOT_CRAN=true OPENBLAS_NUM_THREADS=1 OMP_NUM_THREADS=1 R_LIBS=/tmp/Rlib R_LIBS_USER=/tmp/Rlib \
      Rscript --vanilla -e 'library(gllvmTMB); library(testthat); TMB::openmp(1); testthat::test_file(...)'

    Files in that second script: `test-multinomial-fence.R`, `test-extract-sigma.R`, `test-two-psi-unit-cluster-1572.R`.

    Same thread limits, without `NOT_CRAN` (those files do not use `skip_on_cran()`): `test-scalar-family-collapse.R`, `test-cluster-rename.R`, `test-cluster2-rename.R`, `test-matrix-nbinom2-unit.R`.

**Results:**

- `R CMD INSTALL`: exit 0 (`* DONE (gllvmTMB)`). Eigen attribute warnings only.
- `test-issue-2083-cluster-indep-common.R`: PASS 3 / FAIL 0 / SKIP 0 (44 expectations). The first run failed 6 expectations because `diag()` names were compared; the numeric pins already matched. `unname()` on the diagonal is the comparison that was re-run.
- `test-scalar-family-collapse.R`: PASS 6 / FAIL 0 / SKIP 0.
- `test-cluster-rename.R`: PASS 7 / FAIL 0 / SKIP 0.
- `test-cluster2-rename.R`: PASS 5 / FAIL 0 / SKIP 1 (`skip_if_not_heavy()`).
- `test-multinomial-fence.R` (`NOT_CRAN=true`): PASS 35 / FAIL 0 / SKIP 0.
- `test-extract-sigma.R` (`NOT_CRAN=true`, `ape` installed): PASS 9 / FAIL 0 / SKIP 0.
- `test-two-psi-unit-cluster-1572.R` (`NOT_CRAN=true`, `ape` installed): PASS 1 / FAIL 0 / SKIP 0.
- `test-matrix-nbinom2-unit.R`: PASS 0 / FAIL 0 / SKIP 6 (`skip_if_not_heavy()`).

**Not run:** `devtools::test()` for the full suite. `GLLVMTMB_HEAVY_TESTS` was not set. `pkgdown::check_pkgdown()` was not run; no roxygen or Rd file changed.

**Claim boundary:** These results support the pooled point estimate and the parameter count (one free `theta_diag_species` or `theta_diag_cluster2`, log-likelihood degrees of freedom down by `n_traits - 1`). They do not calibrate Wald or profile intervals for that pooled variance. FAM-20F stays `partial`. Multinomial `common = TRUE` at cluster and cluster2 stays refused. No validation-debt row was flipped to `covered`.
