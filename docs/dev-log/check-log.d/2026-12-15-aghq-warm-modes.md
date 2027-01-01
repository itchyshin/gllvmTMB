# Check log for rank-two Bernoulli AGHQ warm starts

Check the existing direct solver after adding a per-optimizer mode cache (#2147).

| Command or check | Result |
|---|---|
| `R CMD INSTALL --no-multiarch -l "$candidate_lib" .` | PASS on macOS arm64 |
| `NOT_CRAN=true R_LIBS="$candidate_lib" Rscript --vanilla -e 'library(gllvmTMB); testthat::test_dir("tests/testthat", filter="^aghq", package="gllvmTMB", load_package="installed", reporter="summary")'` | PASS, 17 files and seven masked-data warnings identical to the cold baseline |
| `Rscript --vanilla -e 'pkgdown::check_pkgdown()'` | PASS |
| `R_LIBS="$candidate_lib" Rscript --vanilla warm-retry.R` (local synthetic fixture) | PASS, injected warm failure took the zero-start retry |
| `rg -n '\.aghq_binary_eval|\.aghq_binary_solve' R tests/testthat` | PASS, callers confined to the direct solver, evaluator and tests |
| `git diff --check` | PASS |

The original examples and their verification logs are private. The local
verifier regenerates and checks each input against its archive, verifies
warm-mode usage, and compares the converged full/reduced fits with the
archived cold runs at the same node orders. All eight fits passed at four
and nine nodes per dimension. The largest absolute log-likelihood change
was below `2e-10`. The largest absolute change in the LRT statistic was
below `3e-10`.

The standalone full package check and article renders were outside the local
test run. There are no changes to exported functions or formula parsing.
AGHQ-BIN-02 keeps its current validation status.
