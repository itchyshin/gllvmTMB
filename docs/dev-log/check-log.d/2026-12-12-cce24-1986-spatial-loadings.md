# Check log for #1986

The spatial ordination helper converted `Lambda_spde` before checking it. If the report omits that field, `as.matrix(NULL)` raises an error. The guard now runs first.

Parent head `5642650022c4b51d2fc4f1b75be4d1805d723ec3`. The parent source probe raised one error. Both the absent-loading and mismatched-column checks passed on the patch. The installed candidate gave 126 passes, no failures, errors or skips, and 12 deprecation warnings for old covariance accessors.

```sh
R CMD INSTALL --no-byte-compile -l "$R_LIBS_USER" .
NOT_CRAN=true Rscript --vanilla -e '.libPaths(c(Sys.getenv("R_LIBS_USER"), .libPaths())); testthat::test_dir("tests/testthat", package = "gllvmTMB", load_package = "installed", filter = "^(spatial-latent-ordination-1976|extractors|extractors-extra|ordination-input-integrity|extract-latent-scores|ordiplot-plot-args)$", reporter = "summary", stop_on_failure = FALSE, stop_on_warning = FALSE)'
git diff --check
```

R 4.6.0 and TMB 1.9.21. Scope scan `rg -n 'Lambda_spde|extract_spatial_latent_ordination' R/extractors.R tests/testthat/test-spatial-latent-ordination-1976.R`. Package-wide checks and cross-platform CI are pending.
