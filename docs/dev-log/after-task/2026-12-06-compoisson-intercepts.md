# Conway–Maxwell–Poisson intercept fit

## 1. Goal

Implement and check the latent-free part of parity row `jonly_compoisson`.

## 2. Implemented

For trait `t`, the log mass is `y * beta[t] - nu * lgamma(y + 1) - log Z(beta[t], nu)`, with `rate[t] = exp(beta[t])` and positive shared `nu`. The optimizer uses the derivative of the partition function and observed counts only. The series check bounds the omitted mass and the large-mode approximation follows the Julia reference.

## 3a. Decisions and Rejected Alternatives

Use the same rate parameterization as Julia. Keep the intercept-only fit internal pending a decision on the family API and latent effects. Refuse all-zero observed traits because their log-rate estimate is unbounded below. Use an independent gradient and rate-boundary check to distinguish a stationary solution from an optimizer stop.

## 4. Files Touched

- `R/compoisson-intercepts.R`
- `tests/testthat/test-compoisson-intercepts.R`
- `docs/dev-log/check-log.d/2026-12-06-compoisson-intercepts.md`
- `docs/dev-log/after-task/2026-12-06-compoisson-intercepts.md`

## 5. Checks Run

The check log records the R tests and exact Julia reference. The fit fixture has Julia log likelihood `-80.49877458712683` and shared exponent `1.9610564713991843`.

## 6. Tests of the Tests

The tests first failed because the partition and fitting helpers did not exist. The first optimizer also failed the tests because it stopped before satisfying the gradient check. The distribution tests combine the exact Poisson identity, two finite-difference checks, and independent overdispersed simulation.

## 7a. Issue Ledger

GLLVModels.jl scorecard PR #1649, row `jonly_compoisson`. The scorecard and roadmap are unchanged.

## 8. Consistency Audit

The comparison uses the Julia zero-latent-dimension likelihood on the same count matrix. Both the series and the large-mode approximation have a fixed-parameter reference. The mask check changes only unobserved cells.

## 9. What Did Not Go Smoothly

`nlminb` reported singular convergence on both fixtures, with maximum gradients of about `2.3e-4` and `6.8e-4`. The bounded L-BFGS-B fit satisfied the same `1e-5` gradient rule on both. The independent review then reproduced a geometric boundary case where the log-scale gradient vanishes. The R fit now also checks the natural-scale gradient.

## 10. Known Residuals

The implementation is internal and restricted to trait intercepts and a shared exponent. The large-mode approximation has a point check. Extreme-rate fits and the latent-effects path need their own validation.

## 11. Team Learning

Memory receipt: the gllvmTMB LOAD-FIRST manifest guided the exact-source comparison, and lane preflight kept the new R module out of the family registry and release paths.

Golden Set: outside this focused fit.

## 12. Cross-Product Coverage

Covers: rate parameterization, shared exponent, missing observations, Poisson limit, overdispersion recovery and underdispersed fitted parity for `K = 0`.

Does NOT cover: covariates, latent effects, inference intervals, response means, or the public family registry.
