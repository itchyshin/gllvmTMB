# Check log for the private COM-Poisson namespace import

## Goal

Reproduce the private G83 failure under base-only R and verify the
minimal import repair using the prebuilt TMBad library.

## Commands

The scratch directory contains the verification scripts and logs.

```sh
run="$PWD/.unlazy/compoisson-rank-namespace"
red_lib="$PWD/.unlazy/compoisson-rank-abort-guidance/lib-exact"
guard="$PWD/.unlazy/compoisson-rank-abort-guidance/check_r_checkout_rank_guard.R"
env R_DEFAULT_PACKAGES=NULL Rscript --vanilla -e 'stopifnot(identical(search(), c(".GlobalEnv", "Autoloads", "package:base"))); library(gllvmTMB, lib.loc = commandArgs(TRUE)[[1L]])' "$red_lib"
env OPENBLAS_NUM_THREADS=1 BLIS_NUM_THREADS=1 MKL_NUM_THREADS=1 VECLIB_MAXIMUM_THREADS=1 OMP_NUM_THREADS=1 RCPP_PARALLEL_NUM_THREADS=1 Rscript --vanilla -e 'args <- commandArgs(TRUE); .libPaths(c(args[[2L]], .libPaths())); stopifnot(as.character(utils::packageVersion("roxygen2")) == "8.0.0"); roxygen2::roxygenise(args[[1L]], roclets = "namespace", load_code = roxygen2::load_installed)' "$run/source" "$red_lib"
env OPENBLAS_NUM_THREADS=1 BLIS_NUM_THREADS=1 MKL_NUM_THREADS=1 VECLIB_MAXIMUM_THREADS=1 OMP_NUM_THREADS=1 RCPP_PARALLEL_NUM_THREADS=1 MAKEFLAGS=-j1 timeout 90s R CMD INSTALL --no-test-load --no-multiarch -l "$run/lib" "$run/source"
env R_DEFAULT_PACKAGES=NULL OPENBLAS_NUM_THREADS=1 BLIS_NUM_THREADS=1 MKL_NUM_THREADS=1 VECLIB_MAXIMUM_THREADS=1 OMP_NUM_THREADS=1 RCPP_PARALLEL_NUM_THREADS=1 Rscript --vanilla "$run/check-base-namespace.R" "$run/lib"
env OPENBLAS_NUM_THREADS=1 BLIS_NUM_THREADS=1 MKL_NUM_THREADS=1 VECLIB_MAXIMUM_THREADS=1 OMP_NUM_THREADS=1 RCPP_PARALLEL_NUM_THREADS=1 Rscript --vanilla "$run/check-focused.R" "$run/lib" "$run/source"
Rscript --vanilla "$guard" "$PWD" "$(git rev-parse HEAD)"
git diff --check
```

The install source uses the parent archive with the corrected roxygen
source and resulting namespace. The original native object and shared
library were copied and timestamped before install.

## Results

- The R 4.6.0 base-only load failed at `354f842350a12270bd5eef65e0f410d78def5f90`
  with `object 'nobs' not found whilst loading namespace 'gllvmTMB'`,
  matching the Linux shards. The baseline DLL SHA-256 was
  `bfc32b044586619bb6b3ea8b6208a0cae8c4c26b134d98f7a0e8cb0c30dc7378`.
- Roxygen 8.0.0 regenerated exactly `importFrom(stats,nobs)` as the entire
  namespace diff. In the local R version, the S3 registration table
  already locates `coef` and `logLik` in `stats` and has no entry for `nobs`.
- The installation reused the byte-identical archive DLL. The base-only
  process loaded the namespace, dispatched `stats::nobs`, `stats::logLik`
  and `stats::coef` on the mock rank fit, and attached and detached the
  package with `stats` unattached throughout. The three focused test files
  passed 47 assertions. Parsed R code was identical before and after the
  roxygen declaration.
- The final exact-revision checkout receipt is in `checkout-guard-after.log`.

## Claim boundary

Local loading, mocked dispatch and focused checks qualify the corrected
namespace on this installation. The full Linux checks and publication
remain with the coordinator.
