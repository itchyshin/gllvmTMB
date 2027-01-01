# R checks for four Julia reference fixes

## 1. Goal

Exercise the R behavior implicated by Julia PRs #1717, #1719, #1720, and #1722 on pinned cases.

## 2. Implemented

Add R tests for the observed Gamma Hessian, far-tail ordinal likelihood and score, stored binomial trials, and observed Gaussian CV cells. The CV test ships the original data and fold assignments.

## 3. Files changed

Four `tests/testthat/test-parity-julia-*.R` files, the Gaussian fixture under `tests/testthat/fixtures/gllvmjl-parity/`, this report, and the matching check-log entry.

## 3a. Decisions

Compare numeric likelihoods at fixed parameters. For binomial simulation compare support and a mean bound because the random generators differ.

## 4. Checks run

All four R files passed, with 29 assertions and two CV grouping warnings. The pinned Julia files passed. See the [check log](../check-log.d/2026-12-12-cce24-four-julia-reference-fixtures.md) for each head, test count, and command.

## 5. Tests of the tests

The Gamma fixture distinguishes observed from Fisher curvature. The ordinal fixtures enter tails below a naive probability floor. The binomial fixture detects Bernoulli simulation. The Gaussian fixture changes held-out values before masking and checks the two masked likelihoods.

## 6. Consistency audit

The evidence applies to the tested Gamma, ordinal, binomial, and Gaussian cases at the named heads. It establishes the Gaussian observed-cell likelihood at fixed parameters, with each language's fitted solution outside that comparison.

## 7. Roadmap tick

Four targeted regression checks. The existing method and validation-register entries retain their current scope.

## 8. What did not go smoothly

The first independent Gamma mode calculation missed the absolute 1e-8 bound by about 1e-9. A Newton refinement in the test oracle brought the independent calculation into agreement at the same bound.

## 9. Team learning

Use exact held-out cell IDs when languages shuffle cells differently.

## 10. Issue ledger and residuals

The four Julia source heads are recorded in the check log. Package-wide checks and cross-platform CI are pending.
