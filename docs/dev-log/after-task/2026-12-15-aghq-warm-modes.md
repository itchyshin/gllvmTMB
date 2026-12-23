# Warm conditional mode starts for rank-two Bernoulli AGHQ

## Goal

Reduce the work in repeated rank-two Bernoulli conditional mode solves (#2147).

## Implemented

The direct solver passes its last solved modes to the next evaluation. The evaluator solves again at the current parameters. A failed warm evaluation gets a zero-start retry, and the BFGS restart begins with an empty cache.

## Mathematical contract

For site \(i\), a warm start changes only the initial iterate for minimizing the conditional negative log joint \(f_i(z;\theta)\). The mode equation \(\nabla_z f_i=0\), observed curvature, tensor grid, marginal likelihood and total derivative use the same calculations. The existing independent TMB objective check still certifies the candidate on the ordinary fit path.

## Files changed

- `R/aghq-binary.R` accepts initial modes, returns the solved modes, and carries them through row blocks.
- `R/fit-multi.R` owns the cache and the cold retry.
- `tests/testthat/test-aghq-sods.R` checks that substantial parameter changes and chunking preserve modes, likelihood and gradient.

## Checks run

The fresh install, all 17 AGHQ test files, and the pkgdown index check passed locally. The seven masked-data warnings matched the cold baseline. The synthetic injected-error probe verified the cold retry. Both private full/reduced pairs passed at four and nine nodes per dimension. All eight fits used warm modes and passed the existing convergence check. The check-log entry records commands and the private verification boundary.

## Tests of the tests

The new fixture crosses the memory chunk boundary with a partial final block. It also tests a starting mode matrix with the wrong row count. The injected-error probe checks that the already-installed package actually tries a warm start, then falls back from that attempt and returns the same likelihood as the reference fit.

## Consistency audit

All callers of the evaluator are internal. The solver and tests were checked with `rg -n '\.aghq_binary_eval|\.aghq_binary_solve' R tests/testthat`. The only user-facing entry point remains the existing fit API. No example signatures changed. Roxygen help, generated Rd, README, NEWS and the AGHQ article needed no edits. AGHQ-BIN-02 retains its current scope.

## What did not go smoothly

The saved baseline is a plain list. The comparison reads its stored likelihood directly.

## Team learning

Warm starts can change the optimizer's iteration path. Compare final likelihood, gradient and convergence on the same fits, and verify that the warm evaluator is actually called.

## Known limitations

These checks cover the existing rank-two, complete, unpenalized Bernoulli-logit direct solver. Julia work is a separate local prototype. Broad timing and recovery studies are outside this slice.

## Next action

Review the draft and its CI results before merging. The new test covers an optimizer initialization change. There is no new estimator, formula syntax, or likelihood parameterization requiring recovery or documentation changes. The existing public example exercises the edited fit path.
