# Check log for #1945

Converting the full covariance matrix set the fixed coefficient's correlation diagonal to one, although its covariance row and column were missing. Convert the finite positive-variance submatrix and retain NA for the remaining rows and columns.

Parent head `ab6ae545dbc36f264825899cbb392da2913a4f7e`. The source reproduction showed the fixed coefficient's diagonal as one on the parent. The patch retained NA in the fixed row and column and preserved inference status. The installed candidate gave 91 passes, zero failures, errors, skips or warnings.

```sh
R CMD INSTALL --no-byte-compile -l "$R_LIBS_USER" .
NOT_CRAN=true Rscript --vanilla -e '.libPaths(c(Sys.getenv("R_LIBS_USER"), .libPaths())); testthat::test_dir("tests/testthat", package = "gllvmTMB", load_package = "installed", filter = "^(issue-1943-vcov-corr|issue-1580-vcov-sigma-notes|standard-errors)$", reporter = "summary", stop_on_failure = FALSE, stop_on_warning = FALSE)'
git diff --check
```

R 4.6.0 and TMB 1.9.21. Scope scan `rg -n 'cov2cor|inference_status|finite' R/vcov-coef.R tests/testthat/test-issue-1943-vcov-corr.R`. Package-wide checks and cross-platform CI are pending.
