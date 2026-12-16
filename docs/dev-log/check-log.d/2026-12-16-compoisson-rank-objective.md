# 2026-12-16 COM-Poisson package objective and trained fold

Private branch `codex/compoisson-rank-objective`, base `9468069a`.
The native build uses `16b8a840a` and the fitted check uses R source
`24c9a5995` with the same installed DLL.

- `R CMD INSTALL --no-test-load --no-multiarch -l LIB SOURCE`: exit 0
  for the TMBad build and the fitter install. The reused native
  library hashes to
  `bfc32b044586619bb6b3ea8b6208a0cae8c4c26b134d98f7a0e8cb0c30dc7378`.
- `testthat::test_file()` on `test-compoisson-rank-objective.R` and
  `test-compoisson-rank-fit.R`: 20 assertions, zero failures.
- In the coevolution verification workspace,
  `verify_compoisson_package_r.R` checks three frozen boundary points
  through the installed DLL. `fit_compoisson_package_r.R` retains both
  trained starts and scores the selected fit on the held block.
- The reviewer checked `rg -n 'compoisson_rank_objective|support_log_factorial'`
  on the C++ and R files for the private dispatch and partition inputs.

The branch has no public entry point at this checkpoint. Whole-package
test shards and vignette renders will apply once the package selector
is wired to the fitter.
