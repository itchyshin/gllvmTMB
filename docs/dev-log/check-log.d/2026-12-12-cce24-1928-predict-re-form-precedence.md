# Check log for #1928

When callers supplied both spellings, re.form silently replaced an explicit re_form and could change the prediction target. Consume the alias only when re_form is omitted. The existing unused-argument warning handles a conflicting alias.

Parent head `30578eaf1901032a02763ee9ddd4e04fd4c9c25c`. The source-only argument probe went from one pass and six failures to seven passes. The installed candidate gave 67 passes, zero failures, errors, skips or warnings.

```sh
R CMD INSTALL --no-byte-compile -l "$R_LIBS_USER" .
NOT_CRAN=true Rscript --vanilla -e '.libPaths(c(Sys.getenv("R_LIBS_USER"), .libPaths())); testthat::test_dir("tests/testthat", package = "gllvmTMB", load_package = "installed", filter = "^(predict-unused-args|predict-simulate-refusal-classes)$", reporter = "summary", stop_on_failure = FALSE, stop_on_warning = FALSE)'
git diff --check
```

R 4.6.0 and TMB 1.9.21. Scope scan `rg -n 're\.form|missing\(re_form\)|predict_warn_unused' R/methods-gllvmTMB.R tests/testthat/test-predict-unused-args.R`. Package-wide checks and cross-platform CI are pending.
