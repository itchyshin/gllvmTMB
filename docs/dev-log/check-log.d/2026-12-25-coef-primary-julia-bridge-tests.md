# Coefficient helpers first, live Julia bridge tests: checks

Goal: teach the `*_coef()` helpers first and map the slope helpers to them
(#1277); bring the live Julia bridge tests in line with the engine (#1477).

Commands, on Totoro:

- `testthat::test_file()` on 64 files that name a changed function, article or
  message: no failures except `test-gapclose-parity-ledger.R`, which needs git
  history that the server copy lacks.
- `testthat::test_file("test-julia-bridge.R")` with a live engine: 1581 passed,
  2 failed (capability list; repaired by `948e9e170` on another branch).

Not run: whole suite, `R CMD check`, pkgdown build, Windows, macOS.

Claim boundary: no fitting code changed. The slope helpers give no deprecation
warning.

Details: `docs/dev-log/after-task/2026-12-25-coef-primary-julia-bridge-tests.md`.
