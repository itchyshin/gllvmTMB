## 1. Goal

Qualify the same six zero-truncated NB2 rank pairs in the R and Julia
selectors and verify their information criteria on the replicated fixture.

## 2. Implemented

The selectors estimate one size per trait and keep failed candidates in
the comparison. Julia factors the covariance directly from the source
projections, loadings and trait-specific standard deviations. The default
optimizer retries use that factor throughout the fit.

## 3a. Decisions and Rejected Alternatives

The source factors are combined before QR, so their product recovers the
same projected covariance without forming it as a dense matrix first.
The same conditioned count density, signed observed curvature and outer
gradient cutoff apply. Julia's existing warm BFGS retry was sufficient
for this grid.

## 4. Files Touched

Both package changes cover the structured fitters, selector diagnostics,
tests and help. The paired development record includes separate fitted
candidate tables and the historical incomplete Julia comparison.

## 5. Checks Run

R `c4cc58f69` and Julia `ea7b03b7e` qualified all six pairs on 400
positive counts. AIC, BIC based on 400 observed cells and BIC based on
40 groups each selected (0,1). The largest difference between separately
optimized likelihoods was `1.126e-7`. The R structured regression passed
with two existing opt-in heavy skips. Julia passed 214 focused checks.

## 6. Tests of the Tests

The regression tests retain scores when a candidate fails a diagnostic.
The R tests check an indefinite conditional Hessian and the consistency
of dropping and masking two response cells. The Julia tests compare
the covariance with its source factor, including rank-deficient projected
kernels, log standard deviations near −24 and coordinate-wise finite
differences of the likelihood.

## 7a. Issue Ledger

The paired development log records the original failure and the evidence
for the candidate tables and criterion arithmetic.

## 8. Consistency Audit

Astra 6.3 High independently replayed all six native R parameter points
using the conditioned mass and signed Hessian. The maximum difference
was `3.48e-11`. Julia also replayed those historical R parameter points
within `5.01e-11`. Each candidate used the expected free-parameter
count. The largest Julia gradient at an accepted endpoint was
`9.63345e-7`.

## 9. What Did Not Go Smoothly

The earlier Julia grid qualified three of six candidates. At (0,1), the
prior covariance was ill-conditioned enough that dense Cholesky failed
at nearby parameters. The conditional mode already satisfied its score
check. Direct source factorization restored finite evaluations and the
existing BFGS retry reached the original cutoff.

## 10. Known Residuals

Several higher-rank pairs reached practically equal likelihoods. The
conditional precision diagnostics operate in different coordinates in
R and Julia. Julia's structured count route in this comparison uses
complete responses. Blocked prediction requires a separate comparison.

## 11. Team Learning

An extreme condition number for the prior covariance can interfere
with outer search even when the conditional mode and its Hessian are
well behaved. Check those two quantities separately.

Memory receipt: the operating contract and rank-selection ledger
supplied the evidence, ownership and compute boundaries.
Golden Set: outside the scope of this engineering checkpoint.

## 12. Cross-Product Coverage

The comparison covers information criteria for the tested complete,
replicated two-source model. It does NOT cover rank recovery, global
optimality, masked Julia fits or predictive calibration.
