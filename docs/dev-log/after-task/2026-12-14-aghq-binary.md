# Direct adaptive quadrature for binary panels

## 1. Goal

Recover unpenalised rank-two Bernoulli logit fits and check the complete
gradient on the same finite quadrature grid as TMB.

## 2. Implemented

The direct solver differentiates the conditional mode and its Cholesky
factor. Given the mode equation g = 0 with Hessian H, the derivative of the
mode with respect to a parameter is -solve(H, dg/dparameter), holding the
mode fixed in the partial derivative. R computes the reverse derivative
through the triangular solve and the log determinant for each unit.
TMB checks the resulting objective. The reporting tape holds nodes fixed.
The standard-error warning explains the remaining uncertainty issue.

## 3. Files Changed

R/aghq-binary.R, R/fit-multi.R, R/aghq-report.R, R/gllvmTMB.R,
man/anova.gllvmTMB_multi.Rd, man/gllvmTMBcontrol.Rd,
tests/testthat/test-aghq-sods.R, the validation register and this log pair.
No formula or example convention changed.

## 3a. Decisions and Rejected Alternatives

Keep the likelihood unpenalised. Preserve the single-start route and
custom iteration schedules. Reject an automatic reference p-value for
a released structural zero when a boundary flag or reversed likelihood
order makes the test unreliable. Stringer (arXiv 2310.01589) motivated
the derivative check. The implementation includes estimated loadings.

## 4. Checks Run

See check-log.d/2026-12-14-aghq-binary.md. The installed archive reproduced
eight model fits on two selected panels at orders four and nine. Independent
finite-rule calculations checked both gradients and objective values.

The first 100 simulated pairs gave 93 numerical passes, five timeouts
and two reversed likelihoods. A restart from the reduced point resolved
both reversals in diagnostic replays. After rescaling extreme starts,
98 of 100 fresh pairs passed with two timeouts at 12 minutes per pair.
All 98 maximum absolute scores were below 0.0001. Of those pairs, 23
had loading or boundary warnings and three more lacked two positive
definite Hessians. The remaining 72 passed both screens. Both samples
used 500 units, 32 binary traits and four nodes per dimension. The two
samples used different seeds, so the difference in proportions is
descriptive.

In a separate calibration at order four, 19 of 800 full/reduced comparisons
timed out. The diagnostic screens admitted 312 null comparisons and 307
nonzero-effect comparisons. The 5% test rejected 17 of the 312 null
comparisons. The 95% Wald intervals covered the true effect in 297 of 312
null comparisons and 292 of 307 nonzero-effect comparisons. Counting
every unscreened outcome first as a miss and then as a hit gives
all-dataset coverage bounds of 74.25% to 96.25% under the null and
73.00% to 96.25% under the alternative. These results describe a single
focal slope in the simulated design.

## 5. Tests of the Tests

The original fixed-node route stalled on the small regression fixture.
An early implementation changed the single-start reference objective.
The existing compatibility test caught that change. Changed designs and
loading constraints are negative controls for the comparison classifier.

## 6. Consistency Audit

AGHQ-BIN-02 is partial. Both generated help topics describe the affected
workflow. Term checks covered fixed zeros, gradient tolerances and the
reporting tape. The kernel bootstrap help drift was excluded.

## 7. Roadmap Tick

This local candidate addresses part of issue 1776. No milestone or issue
closure is implied. The separate recovery performance work in PR 2127
requires an integration check before merging.

## 8. What Did Not Go Smoothly

An inactive slope map partially matched the loading-map name in R.
Exact indexing fixed dispatch. Very large Laplace starts led to timeouts.
Scaling the initial point can help. Multiple stationary points still occur.

## 9. Team Learning

Gauss reviewed the numerical route and comparison guard. Noether checked
the derivatives. Fisher reviewed the simulation criteria. Rose reviewed
scope and inference. Codex ran the tests and inspected the output.

## 10. Known Limitations and Next Actions

The fitted Hessian uses fixed nodes. A warning identifies that limitation.
Calibration covers one design and one focal slope. The first
three-platform CI run exposed a missing capability-ledger mapping and a
spatial orientation test that had also failed in PR #2138. The corrected
ledger and a private integration build with the spatial test fix passed
the targeted checks. Three-platform CI on the integrated PR head
remains pending.
