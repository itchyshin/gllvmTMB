# Ordered-beta intercept fit

## 1. Goal

Add the latent-free part of parity row `jonly_ordered_beta` and pin it to Julia on the same response matrix.

## 2. Implemented

The model has endpoint masses `logistic(c0 - eta)` and `logistic(eta - c1)`. The interior mass is the difference between the two lower-tail probabilities at `eta - c0` and `eta - c1`. For an interior response, the conditional distribution is beta with mean `logistic(eta)` and positive shared precision. The positive gap `c1 - c0` is optimized on the log scale.

## 3a. Decisions and Rejected Alternatives

The helper is internal and takes a trait-by-site matrix. It estimates one intercept per trait and shares the cutpoints and precision. A fit must have enough response variation to estimate the three parts of the distribution. The factored interior probability avoids subtracting two logistic CDFs that have rounded to one.

## 4. Files Touched

- `R/ordered-beta-intercepts.R`
- `tests/testthat/test-ordered-beta-intercepts.R`
- `docs/dev-log/check-log.d/2026-12-06-ordered-beta-intercepts.md`
- `docs/dev-log/after-task/2026-12-06-ordered-beta-intercepts.md`

## 5. Checks Run

The check log records the focused tests and Totoro reference. The R and Julia fit likelihoods agreed within `1e-9` on the fixed fixture.

## 6. Tests of the Tests

The initial tests failed at the missing helper. They then found an optimizer stop with an excessive gradient in the independent simulation. A local Newton step with positive curvature, a descending midpoint score and a strict final gradient check provides the stationarity check for that case.

## 7a. Issue Ledger

GLLVModels.jl scorecard PR #1649, row `jonly_ordered_beta`. The scorecard and roadmap are unchanged.

## 8. Consistency Audit

The comparison uses the zero-latent-dimension Julia likelihood. The test checks both endpoint branches and the beta interior, including both tails. It also verifies that masked values enter neither the fit nor its initialization.

## 9. What Did Not Go Smoothly

The larger simulation exposed round-off in the objective close to the optimum. The proposed Newton step was on a scale where the evaluated loss could rise despite a decreasing directional derivative. The corrected fit retains the original numerical gradient threshold. Independent review also found apparent convergence at a flat common location when every interior mean is clipped. The regression now checks for an unclipped interior mean.

## 10. Known Residuals

The draft establishes an internal matrix fit. A public name, latent effects and prediction conventions need separate decisions and evidence.

## 11. Team Learning

Memory receipt: the gllvmTMB LOAD-FIRST and lane preflight informed the exact-source reference and kept the changes out of active shared source paths.

Golden Set: outside this focused fit.

## 12. Cross-Product Coverage

Covers: two endpoint masses, interior density, shared cutpoints and precision, inter-trait fixed intercepts and missing-cell handling.

Does NOT cover: latent effects, covariate slopes, public prediction or uncertainty methods.
