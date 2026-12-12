# Check log for #1961

A message handler can exit the call after receiving the rotation advisory. Mark the advisory as shown before signaling the message so the next call can return the loadings.

Parent head `24e245416eedfe0c31f4094656ced1999350e432`. The focused source regression had one pass and one failure on the parent. Both checks passed on the patch. The installed candidate gave 150 passes, zero failures, errors or skips, and 13 warnings in the existing extractor and package-attachment tests.

```sh
R CMD INSTALL --no-byte-compile -l "$R_LIBS_USER" .
NOT_CRAN=true Rscript --vanilla -e '.libPaths(c(Sys.getenv("R_LIBS_USER"), .libPaths())); testthat::test_dir("tests/testthat", package = "gllvmTMB", load_package = "installed", filter = "^(rotation-advisory|extractors-extra|fix-1759-gllvm-masking)$", reporter = "summary", stop_on_failure = FALSE, stop_on_warning = FALSE)'
git diff --check
```

R 4.6.0 and TMB 1.9.21. Scope scan `rg -n 'rotation_hint|cli_inform' R/output-methods.R tests/testthat/test-rotation-advisory.R`. Package-wide checks and cross-platform CI are pending.
