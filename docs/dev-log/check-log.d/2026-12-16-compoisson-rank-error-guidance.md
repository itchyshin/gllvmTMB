# Check log for private COM-Poisson error guidance

## Goal

Restore the existing package-wide bare-abort guard for the private
COM-Poisson selector by adding actionable guidance to its 11 new
messages. Preserve the failed Totoro receipt and fit behavior.

## Commands

The local verification scripts and logs are under
`.unlazy/compoisson-rank-abort-guidance` in the R worktree.

```sh
run="$PWD/.unlazy/compoisson-rank-abort-guidance"
mkdir -p "$run/baseline"
git archive 9468069a R | tar -x -C "$run/baseline"
Rscript --vanilla "$run/check_r_checkout_rank_guard.R" "$PWD" 312a1cb795d7bd1f68476906bbe3dd32fa972be7
Rscript --vanilla -e 'source("dev/gapclose/count-bare-aborts.R"); before <- count_bare_aborts(commandArgs(TRUE)[[1L]]); now <- count_bare_aborts(); stopifnot(identical(now, before), length(now) == 770L); cat("BARE_ABORTS_MATCH_BASELINE", length(now), "\n")' "$run/baseline/R"
Rscript --vanilla "$run/audit-message-ast.R" "$run/before" "$PWD/R"
git diff --exit-code ad5701e828dcc3596f5e22078f59513bb3e77ca4 -- src DESCRIPTION NAMESPACE
env OPENBLAS_NUM_THREADS=1 BLIS_NUM_THREADS=1 MKL_NUM_THREADS=1 VECLIB_MAXIMUM_THREADS=1 OMP_NUM_THREADS=1 RCPP_PARALLEL_NUM_THREADS=1 MAKEFLAGS=-j1 timeout 90s R CMD INSTALL --no-test-load --no-multiarch -l "$run/lib-exact" "$run/source"
env OPENBLAS_NUM_THREADS=1 BLIS_NUM_THREADS=1 MKL_NUM_THREADS=1 VECLIB_MAXIMUM_THREADS=1 OMP_NUM_THREADS=1 RCPP_PARALLEL_NUM_THREADS=1 timeout 60s Rscript --vanilla "$run/check-installed-guidance.R" "$run/lib-exact" "$run/source"
Rscript --vanilla "$run/check_r_checkout_rank_guard.R" "$PWD" "$(git rev-parse HEAD)"
git diff --check
```

The staged installation uses the archive of the parent revision plus
the three corrected R files and the prebuilt native artifacts. The
checkout guard runs only on a clean worktree and prints its revision.

## Results

- Original Totoro receipt `~/rank-preview-compoisson-r-1216-312a1cb7/r-checkout-guard.log`
  remains in place. The copied log has SHA-256
  `622f1a37da4a53dbbdbc8473d3a81ad3d57c6e931485532920c0c5fa95a51b67`.
  The same runner locally failed at `312a1cb795d7bd1f68476906bbe3dd32fa972be7`
  before editing with `781 > 770`.
- The scanner output after the change was identical to `9468069a`,
  including the ordered list of all 770 calls still counted by the guard.
- The parsed-code check identified four changed messages in `compoisson-rank-fit.R`,
  four in `compoisson-rank-native.R`, and three in `compoisson-rank-structured.R`.
  Each kept the original first line and other call arguments. The original
  private `R/gllvmTMB.R` diagnostic already had a next step.
- The staged install reused the archived TMBad binary. The installed
  library matched by byte comparison and SHA-256
  `bfc32b044586619bb6b3ea8b6208a0cae8c4c26b134d98f7a0e8cb0c30dc7378`.
  The 11-message smoke check confirmed the original first lines,
  added guidance, nested Cholesky cause, and incomplete fold results
  through the explicit selector and fitting shortcut.
  The three existing focused files passed 47 assertions.
- The final exact-revision checkout guard records its revision and outcome
  in the local `checkout-guard-after.log`.

## Claim boundary

The scope is the local checkout guard and focused installed R diagnostics.
The coordinator handles the full package rerun. The clade grid was not
repeated for these message-only changes.
