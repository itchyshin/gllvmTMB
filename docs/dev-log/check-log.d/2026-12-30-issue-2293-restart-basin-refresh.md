# Check-log: refresh extra starts for Gaussian second-covariance restarts (#2293)

**Goal:** Merge `origin/main` into draft PR #2311 and apply the
review fixes for the extra second-term starts.

**Commands:**

```
OPENBLAS_NUM_THREADS=1 OMP_NUM_THREADS=1
# TMB::openmp(1) inside the R session
# R_LIBS=/home/ubuntu/R/library
```

- `testthat::test_file("tests/testthat/test-restart-basin-2293.R")`: FAIL 0 / PASS 30
- `testthat::test_file("tests/testthat/test-stage39-multi-start.R")`: FAIL 0 / PASS 15, WARN 1
- `testthat::test_file("tests/testthat/test-svd-start-1331.R")`: FAIL 0 / PASS 27
- `testthat::test_file("tests/testthat/test-restart-selection-1335.R")`: FAIL 0 / PASS 15, SKIP 1, WARN 3
- `testthat::test_file("tests/testthat/test-gllvmTMBcontrol.R")`: FAIL 0 / PASS 61
- `testthat::test_file("tests/testthat/test-gaussian-curvature.R")`: FAIL 0 / PASS 146
- seven issue examples with default starts and with `second_term_starts = FALSE`
- `Rscript --vanilla dev/restart-basin-timing/run.R 4`
- `devtools::document()`
- `pkgdown::check_pkgdown()`: missing topic `calibrated_confset`

**rg patterns:**

```
rg -n "small_data_starts" R/fit-multi.R
rg -n "second_term_starts" R/gllvmTMB.R man/gllvmTMBcontrol.Rd NEWS.md
rg -n "unique log-SD set to -6|unique1.*uniqueT|second_term_starts" R man NEWS.md tests/testthat/test-restart-basin-2293.R
```

**Not run:** full `R CMD check`, full `devtools::test()`, article builds.

**Claim boundary:** These checks refresh the draft against `main`.
They do not close #2293.
