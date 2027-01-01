# After-task — refs #2046: `simulate()` `n=` partial match

## Scope

Replace the opaque R error `argument 2 matches multiple formal arguments` when users call `simulate(fit, n = ...)` with a classed `cli` message naming `nsim`.

## Outcome

- `simulate.gllvmTMB_multi()`: trap `n` via an explicit formal; abort with `gllvmTMB_simulate_n_use_nsim` or `gllvmTMB_simulate_n_nsim_conflict`.
- Regression test: `tests/testthat/test-simulate-n-partial-2046.R` (fails on `main` without the guard).
- Rd: `man/simulate.gllvmTMB_multi.Rd` usage + `@param n`.

## Checks

- `testthat::test_file("tests/testthat/test-simulate-n-partial-2046.R")`: 4 passed, 0 failed (`NOT_CRAN=true`, `OMP_NUM_THREADS=1`).

## Follow-up

- Maintainer choice vs draft PR #2045 (`n` as alias for `nsim` rather than error).