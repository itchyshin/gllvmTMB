# Check-log for `jonly_cv`

R and Julia score the same three held-out sets of 8, 7 and 7 Poisson cells. The Julia reference ran on Totoro with GLLVModels.jl `dc132ec95c90a1172dda90e2f7ba25c885698898` under Julia 1.12.7. The fixture checks both fold scores and pooled scores, with absolute tolerance `2e-6`, and compares MSE against the closed-form Poisson fit using training cells only.

```sh
Rscript --vanilla -e 'devtools::document(quiet = TRUE); pkgdown::check_pkgdown(); devtools::test(filter = "^cv-(gllvm-cell-parity|binomial-response|logscore-edges|internal)$", reporter = "summary", stop_on_failure = TRUE)'
```

With `GLLVMTMB_HEAVY_TESTS=1` and `NOT_CRAN=true`, the four focused CV files passed 220 assertions without failures, warnings or skips. The package reference check found no problems and roxygen regenerated no tracked files.

The scoped package check ran with `--no-manual --no-examples --no-tests --ignore-vignettes`. It reported 0 errors, 0 warnings and the existing note for `TMB:::EvalADFunObject`. The CV suite ran separately as above.

Three validation messages now give a corrective action. The package-wide bare-abort count returns to 770 without a change to the ratchet, and all 16 assertions in the Poisson cell-fold file passed again.
