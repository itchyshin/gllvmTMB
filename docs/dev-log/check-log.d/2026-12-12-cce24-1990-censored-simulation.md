# Check log for finite censored Poisson draws (#1990)

The regression uses a Poisson mean of 1 and a censoring limit of 25, where the lower CDF rounds to one. The source PR head is `fa34a90cce193a4cbbca77140c6cd14419d45e9e`.

For both runs, install with `R CMD INSTALL -l "$R_LIBS_USER" .` and run the four complete files with `NOT_CRAN=true`, R 4.6.0 and TMB 1.9.21. Run these files with testthat.

```r
testthat::test_dir(
  "tests/testthat", package = "gllvmTMB", load_package = "installed",
  filter = "^(censored-poisson|simulate-families|simulate-n-trials-size-1865|predict-simulate-refusal-classes)$",
  reporter = "summary", stop_on_failure = FALSE, stop_on_warning = FALSE
)
```

The parent head gave 107 passes and 2 failures. The patched code gave 109 passes, with zero failures, errors, skips, and warnings. The new fixture gave 256 infinite draws before the patch and 247 draws at 25 plus 9 at 26 after it.

`git diff --check` passed. The surface scan used `rg -n 'right-censored|cens_limit|draw_y_per_family' R/methods-gllvmTMB.R tests/testthat/test-{censored-poisson,simulate-families}.R`. The patch covers the existing conditional tail simulation. Package-wide checks and cross-platform CI are pending.
