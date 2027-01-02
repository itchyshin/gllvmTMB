# Check-log: extra starts for Gaussian second-covariance restarts (#2293)

**Goal:** Record the diagnosis and the targeted checks for extra
starts that recover the better Gaussian optimum on issue #2293
without changing default `n_init`.

**Commands:**

    OPENBLAS_NUM_THREADS=1 OMP_NUM_THREADS=1
    Rscript --vanilla /tmp/issue-2293-after.R
    NOT_CRAN=true Rscript --vanilla -e 'pkgload::load_all("."); TMB::openmp(1); testthat::test_file("tests/testthat/test-restart-basin-2293.R")'
    NOT_CRAN=true Rscript --vanilla -e 'pkgload::load_all("."); TMB::openmp(1); testthat::test_file("tests/testthat/test-stage39-multi-start.R")'
    NOT_CRAN=true Rscript --vanilla -e 'pkgload::load_all("."); TMB::openmp(1); testthat::test_file("tests/testthat/test-svd-start-1331.R")'
    NOT_CRAN=true Rscript --vanilla -e 'pkgload::load_all("."); TMB::openmp(1); testthat::test_file("tests/testthat/test-restart-selection-1335.R")'
    NOT_CRAN=true Rscript --vanilla -e 'pkgload::load_all("."); TMB::openmp(1); testthat::test_file("tests/testthat/test-svd-start-runaway-1713.R")'
    NOT_CRAN=true Rscript --vanilla -e 'pkgload::load_all("."); TMB::openmp(1); testthat::test_file("tests/testthat/test-gllvmTMBcontrol.R")'
    NOT_CRAN=true Rscript --vanilla -e 'pkgload::load_all("."); TMB::openmp(1); testthat::test_file("tests/testthat/test-sigma-eps-autosuppress-floor-2050.R")'
    Rscript --vanilla -e 'roxygen2::roxygenise()'
    Rscript --vanilla -e 'pkgdown::check_pkgdown()'

**Results:**

- Issue examples, default `n_init = 3`: seed 1 `phylo_latent(d = 1)`
  773.485 -> 764.549; seed 2 `phylo_latent(1 + x)` 773.104 -> 750.146;
  remaining issue rows in the after-task report.
- `test-restart-basin-2293.R`: FAIL 0 / PASS 10
- `test-stage39-multi-start.R`: FAIL 0 / PASS 15
- `test-svd-start-1331.R`: FAIL 0 / PASS 27
- `test-restart-selection-1335.R`: FAIL 0 / PASS 15, SKIP 1
- `test-svd-start-runaway-1713.R`: FAIL 0 / PASS 18, SKIP 1
- `test-gllvmTMBcontrol.R`: FAIL 0 / PASS 57
- `test-sigma-eps-autosuppress-floor-2050.R`: FAIL 0 / PASS 105
- `pkgdown::check_pkgdown()`: no problems found

**Not run:** full `R CMD check`, full `devtools::test()`, article builds.

**Claim boundary:** These checks show that the extra starts recover
the issue's `n_init = 20` objectives on the measured Gaussian
examples, and that ordinary latent restart labels and the #2050
tiny-response tests still pass. They do not change validation-debt
status, and they are not a coverage study. Default `n_init` is
unchanged. This slice leaves #2293 open.
