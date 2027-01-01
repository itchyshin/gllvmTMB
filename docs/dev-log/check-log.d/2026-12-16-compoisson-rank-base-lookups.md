# Check log for private COM-Poisson base-only fitting

## Goal

Resolve the three COM-Poisson lookups from the R-code NOTE at
`7c4157e04c03c6e671577784d4d9a89ecf3380fc` and verify the fitted
selector with only base R attached.

## Commands

Run from the R worktree. Scratch scripts, logs, and the staged archive
are under `.unlazy/compoisson-rank-base-lookups`. The inputs came from
the example CSVs in the archive, with the paired grid as score reference.

```sh
run="$PWD/.unlazy/compoisson-rank-base-lookups"
previous="$PWD/.unlazy/compoisson-rank-namespace"
guard="$PWD/.unlazy/compoisson-rank-abort-guidance/check_r_checkout_rank_guard.R"
prior='/Users/z3437171/Dropbox/Github Local/coevolution/.unlazy/rank-selection/compoisson-package-r/training-start-messages'
git diff --exit-code ad5701e828dcc3596f5e22078f59513bb3e77ca4 -- src DESCRIPTION
env OPENBLAS_NUM_THREADS=1 BLIS_NUM_THREADS=1 MKL_NUM_THREADS=1 VECLIB_MAXIMUM_THREADS=1 OMP_NUM_THREADS=1 RCPP_PARALLEL_NUM_THREADS=1 MAKEFLAGS=-j1 timeout 90s R CMD INSTALL --no-test-load --no-multiarch -l "$run/lib" "$run/source"
cmp "$prior/lib/gllvmTMB/libs/gllvmTMB.so" "$run/lib/gllvmTMB/libs/gllvmTMB.so"
env R_DEFAULT_PACKAGES=NULL OPENBLAS_NUM_THREADS=1 BLIS_NUM_THREADS=1 MKL_NUM_THREADS=1 VECLIB_MAXIMUM_THREADS=1 OMP_NUM_THREADS=1 RCPP_PARALLEL_NUM_THREADS=1 timeout 150s Rscript --vanilla "$run/check-base-singleton.R" "$run/lib" "$run/source" "$prior/shortcut-grid/grid-shortcut-folds.csv"
env OPENBLAS_NUM_THREADS=1 BLIS_NUM_THREADS=1 MKL_NUM_THREADS=1 VECLIB_MAXIMUM_THREADS=1 OMP_NUM_THREADS=1 RCPP_PARALLEL_NUM_THREADS=1 Rscript --vanilla "$previous/check-focused.R" "$run/lib" "$run/source"
Rscript --vanilla "$guard" "$PWD" "$(git rev-parse HEAD)"
git diff --check
```

## Results

- The complete Linux NOTE matched the local base-only `codetools` check
  for `nlminb`, `tail`, and `ave`. A call to the original training-start
  helper returned the captured `nlminb` error. The partition helper and
  unqualified refit expression returned the `tail` and `ave` lookup errors.
  These controls used the installed library from `7c4157e0`.
- After reverse substitution of `stats::nlminb`, `utils::tail`, and
  `stats::ave`, all three corrected R files were byte-identical to their
  prior versions.
- The staged install reused the verified DLL with SHA-256
  `bfc32b044586619bb6b3ea8b6208a0cae8c4c26b134d98f7a0e8cb0c30dc7378`.
  Both installed CSVs matched the frozen inputs byte for byte. The
  local `codetools` scan reported no undefined lookups in the 12 COM-Poisson
  functions. The singleton `(0,1)` run took 59.928 seconds with only base
  R attached. All four held scores agreed with the saved result within
  `3.98e-13`, and the refit passed the named-variance and 1,144-count checks.
- The three focused files passed 47 assertions. The bare-abort list
  matched the 770-entry baseline.
- The final exact-revision checkout receipt is in `checkout-guard-after.log`.

## Claim boundary

The local replay addresses the three new COM-Poisson lookups on one
frozen fixture. The full Linux suite and publication remain with the
coordinator.
