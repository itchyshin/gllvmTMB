# Check log for four R and Julia reference fixtures

Add four R regression tests against the fixtures and invariants from the pinned Julia fixes.

| Julia PR and exact head | R check | R passes |
| --- | --- | --- |
| #1717 `0a86c417aa04c04d43c998a5ced20df853ccf7d4` | Gamma missing-predictor Laplace likelihood at fixed parameters agrees with the observed-Hessian calculation and the pinned Julia result. | 5 |
| #1719 `48d72c38c675a078f6e2cb9a83d4a48521bc9310` | Ordinal logit and probit far-tail likelihoods and scores agree with the shared analytic references. R Hessians are finite. | 12 |
| #1720 `5e1228e46d4bf085549459c7b9293c2df984c3d4` | Unconditional simulation from the fitted ten-trial binomial retains count support and meets the 0.5 mean-error bound on the shared balanced fixture. | 5 |
| #1722 `ae1c5a305726ca1d5115f410b08441229421dc2c` | The two exact Julia Gaussian folds and pre-existing missing cells select the same observed likelihood in R at fixed parameters. | 7 |

R 4.6.0 and TMB 1.9.21 on base `0e60c077003aec9b3b138ace1e6bfd416ac72031` gave 29 passes and no failures, errors, or skips. The Gaussian CV refits emitted two optional-grouping warnings. The fixture CSV SHA-256 is `a1b7ebc6331757227f2ce1a361bdfafba2da7e2a38421562363ff0985283ca30`.

```sh
R CMD INSTALL --no-byte-compile -l "$R_LIBS_USER" .
NOT_CRAN=true Rscript --vanilla -e '.libPaths(c(Sys.getenv("R_LIBS_USER"), .libPaths())); testthat::test_dir("tests/testthat", package = "gllvmTMB", load_package = "installed", filter = "^parity-julia-(binomial-stored-trials|mi-observed-hessian|ordinal-logscale-tail|cv-gaussian-masked)$", reporter = "summary", stop_on_failure = FALSE, stop_on_warning = FALSE)'
git diff --check
```

The Julia reference files ran on Julia 1.13.4 at the heads above. Use the following command from each corresponding Julia worktree.

```sh
julia +1.13 --project=. --check-bounds=yes --startup-file=no <test-file>
```

- #1717 `test/test_missing_predictor_multi.jl`, `test/test_missing_predictor_dispersion.jl`, and `test/test_missing_predictor_poisson.jl` (39 passes).
- #1719 `test/auto/test_ordinal_logscale_tail.jl` (64 passes).
- #1720 `test/test_simulate.jl` (13 passes).
- #1722 `test/test_cv.jl` (197 passes).

The Julia CV test used StableRNGs 1.1.0. The scope scan used `rg -n 'GLLVModels.jl|expected_loglik|ordinal|Laplace|ten-trial' tests/testthat/test-parity-julia-*.R`. Package-wide checks and cross-platform CI are pending.
