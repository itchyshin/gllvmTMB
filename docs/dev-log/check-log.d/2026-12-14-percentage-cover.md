# Check log · Percentage-cover families

## Goal

Validate native TMB Laplace fitting and post-fit diagnostics
for reported cover with known endpoint rounding. No issue number is
assigned.

## Commands

Run from the package root unless noted. On Totoro, the
package was installed into a run-specific library with `R CMD INSTALL
--preclean -l library source-clean`, one compiler job, and one thread
each for BLAS and OpenMP. The recovery script takes an output path,
replicate count per scenario, and first replicate ID.

```sh
OPENBLAS_NUM_THREADS=1 Rscript --vanilla dev/tab-cover/numerical-pilot.R
Rscript --vanilla source-clean/dev/tab-cover/recovery.R pilot.csv 6 1
Rscript --vanilla source-clean/dev/tab-cover/recovery.R recovery.csv 150 7
Rscript --vanilla dev/tab-cover/summarize-recovery.R .unlazy/tab-cover/recovery.csv
OPENBLAS_NUM_THREADS=1 Rscript --vanilla -e 'pkgload::load_all(quiet=TRUE); for (f in c("test-tab-family.R","test-enum-runtime-ids.R","test-predictive-diagnostics.R")) testthat::test_file(file.path("tests/testthat", f), stop_on_failure=TRUE, reporter="summary"); pkgdown::check_pkgdown(); print(rmarkdown::render("vignettes/articles/percentage-cover.Rmd", output_dir=tempdir(), quiet=TRUE))'
NOT_CRAN=true OPENBLAS_NUM_THREADS=1 Rscript --vanilla -e 'pkgload::load_all(quiet=TRUE); testthat::test_file("tests/testthat/test-predictive-diagnostics.R", stop_on_failure=TRUE, reporter="summary")'
git diff --check
Rscript --vanilla dev/gapclose/build-capability-status.R --check
NOT_CRAN=true OPENBLAS_NUM_THREADS=1 Rscript --vanilla -e 'pkgload::load_all(quiet=TRUE); for (f in c("test-gapclose-next-steps.R","test-gapclose-parity-ledger.R")) testthat::test_file(file.path("tests/testthat",f),stop_on_failure=TRUE,reporter="summary")'
rg -n 'trio|profile-likelihood default|meta_known_V|gllvmTMB_wide|diag\(U\)' R/tab-family.R man/tab.Rd vignettes/articles/percentage-cover.Rmd
```

## Results

The TMBad numerical pilot passed the reference values,
shape gradients, and finite Hessians across 256 endpoint evaluations.
The reference fit included both endpoints. The enum and diagnostic
fixtures passed, including the non-CRAN predictive diagnostics. The final
cover fixture passed 29 assertions. The
article rendered with long and wide log-likelihood equality checks.
The first complete package check stopped at the missing suggested
package `psych`. It was installed into an isolated local library for
the rerun. That check had five failed assertions. Four covered user
error wording and mapping the new family rows into the capability
ledger. Both targeted suites passed after the fixes. The fifth,
a temporal-phylogenetic check, failed when the test process was nested
more than four levels below an enclosing source checkout. The same
failure reproduced on the unchanged baseline fixture at that depth.
The next check used an external check directory.

The Totoro confirmation completed 450 of 450 usable fits in 16.4
seconds after installation. All three scenarios had 150 usable fits.
The extra-zero estimate in the separable setting had mean error
-0.0014 and replicate SD 0.0259. In the weak-separation setting, the
extra-zero estimate had SD 0.1866, while the total zero probability
estimate had SD 0.0257. The small pilot had suggested positive bias
in that setting. The confirmation found substantially greater
variation with mean error -0.0009. The 95% Monte Carlo interval for
that mean error was [-0.0310, 0.0292].

## Claim boundary

Rows FAM-COVER-TAB and FAM-COVER-ZITAB record
partial validation for native TMB ML/Laplace. The campaign isolates
response-family recovery with independent observations. The mixed
latent fixture exercises integration and missing responses for TAB.
The checks leave interval calibration, broader latent-family
recovery, and alternative estimators open.
