# Check log for new-data simulation trait labels (#1985)

The source head is `2d11c8ed1f1e58126f5987d20ec0b519b8e8a92c`. The isolated regression evaluated the parent and patched definitions of the row-metadata helper. Its three assertions failed on the parent, with one coercion warning. All three passed on the patch.

Install with `R CMD INSTALL -l "$R_LIBS_USER" .` (R 4.6.0, TMB 1.9.21). With `NOT_CRAN=true`, run:

```r
testthat::test_dir(
  "tests/testthat", package = "gllvmTMB", load_package = "installed",
  filter = "^(simulate-newdata-family-1975|simulate-families|simulate-n-trials-size-1865|predict-simulate-refusal-classes)$",
  reporter = "summary", stop_on_failure = FALSE, stop_on_warning = FALSE
)
```

The installed candidate gave 89 passes and zero failures, errors, skips, or warnings. `git diff --check` passed. The surface scan used `rg -n 'newdata_simulate_row_meta|trait_idx|n_trials' R/methods-gllvmTMB.R tests/testthat/test-simulate-newdata-family-1975.R`.

The evidence covers label alignment. Validation and defaults for missing new-data trial counts need a separate decision. Package-wide checks and cross-platform CI are pending.
