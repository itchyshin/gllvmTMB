# Check log for #2007

The reversed-formula hint could choose the trait column as the response, or print a response with spaces without quoting it. Exclude the trait column from the guess and format the chosen response as an R name.

Parent head `7b5cab606c1e33e7f168561bda30e979319ae8a7`. Both source regression assertions failed on the parent and passed on the patch. The installed candidate gave six passes, zero failures, errors or skips, and one factor-arithmetic warning from the existing reversed-formula test.

```sh
R CMD INSTALL --no-byte-compile -l "$R_LIBS_USER" .
NOT_CRAN=true Rscript --vanilla -e '.libPaths(c(Sys.getenv("R_LIBS_USER"), .libPaths())); testthat::test_dir("tests/testthat", package = "gllvmTMB", load_package = "installed", filter = "^(cursor-1127fx-2001|reversed-formula-hint-names)$", reporter = "summary", stop_on_failure = FALSE, stop_on_warning = FALSE)'
git diff --check
```

R 4.6.0 and TMB 1.9.21. Scope scan `rg -n 'reversed.*formula|backtick|guess_response' R/gllvmTMB.R tests/testthat/test-reversed-formula-hint-names.R`. Package-wide checks and cross-platform CI are pending.
