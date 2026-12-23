# Check-log: betabinomial cloglog message (#2052)

**Goal:** Confirm `betabinomial(link = "cloglog")` and `gllvmTMB()` no longer disagree: the constructor refuses the link, and neither error recommends `link = "cloglog"`.

**Commands:**

    R_LIBS_USER=$HOME/R/library Rscript --vanilla -e 'pkgload::load_all(".", compile = FALSE, quiet = TRUE); source("tests/testthat/setup.R"); for (f in c("tests/testthat/test-family-constructor-contract.R", "tests/testthat/test-betabinomial-cloglog-link.R", "tests/testthat/test-betabinomial-recovery.R")) print(testthat::test_file(f, load_package = "none"))'

    rg -n 'supports only logit and cloglog|betabinomial\(link = \\"cloglog\\"\)' R tests NEWS.md

R 4.6.2. Before the edit, the issue script on this tree returned a `cloglog` family and then aborted with a hint that still named `betabinomial(link = "cloglog")`.

**Results:** `test-family-constructor-contract.R` FAIL 0 / WARN 0 / SKIP 0 / PASS 122. `test-betabinomial-cloglog-link.R` FAIL 0 / WARN 0 / SKIP 0 / PASS 5. `test-betabinomial-recovery.R` FAIL 0 / WARN 0 / SKIP 3 / PASS 0 (heavy gate; `GLLVMTMB_HEAVY_TESTS` unset). The rg hits that remain are the binomial cloglog link, not betabinomial.

**Not run:** `devtools::test()` full suite, `devtools::check()`, `pkgdown::check_pkgdown()`, three-OS CI. The three recovery tests in `test-betabinomial-recovery.R` were not executed. No validation-debt row was flipped.

**Claim boundary:** This shows the constructor and the fitter message agree that beta-binomial is logit-only. It does not add a cloglog likelihood, and it does not change a validation-debt status.
