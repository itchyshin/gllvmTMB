# Generalized Poisson type-1 intercept fit

## 1. Goal

Add the intercept-only part of `jonly_gp1` and compare a signed dispersion profile with Julia.

## 2. Implemented

The count log mass equals `dpois(y, (mu/g)*h, log=TRUE) - log(h)` for `g = 1 + alpha*mu` and `h = 1 + alpha*y`. At fixed dispersion the derivative in log mean is `(y - mu)/g^2`, so the trait intercept is the log sample mean. The fitter profiles the signed dispersion, checks its score and enforces positive support.

## 3a. Decisions and Rejected Alternatives

The fitter uses one intercept per trait and no latent effects. The negative-dispersion criterion retains the raw Julia convention. Both packages return a mass sum of `0.9825183` at mean 8 and dispersion `-0.1`. Normalizing that likelihood would change the model. The draft is internal pending an API decision.

## 4. Files Touched

- `R/gp1-intercepts.R`
- `tests/testthat/test-gp1-intercepts.R`
- `docs/dev-log/check-log.d/2026-12-06-gp1-intercepts.md`
- `docs/dev-log/after-task/2026-12-06-gp1-intercepts.md`

## 5. Checks Run

The check log names the R tests and Totoro reference. Tests compare both signs of dispersion, fitted means, fixed-parameter log masses and the refined optima. Large-count and Poisson-limit fixtures check arithmetic at both ends of the scale.

## 6. Tests of the Tests

The initial tests failed at the missing helpers. The first scalar optimizer stopped before meeting the raw-score threshold on a simulated positive-dispersion sample. The fitter now checks a bracketed stationary point and retains the original threshold.

## 7a. Issue Ledger

GLLVModels.jl scorecard PR #1649, row `jonly_gp1`. The scorecard and roadmap are unchanged.

## 8. Consistency Audit

The Julia default grid reached a nearby point on the underdispersed fixture. Comparing both implementations at that exact dispersion gives the same objective. Both refined profiles use a tighter tolerance and also agree at their optima. Only the K=0 likelihood is compared.

## 9. What Did Not Go Smoothly

The first attempt compared different search endpoints as if they were the same solution. The R profile was about `0.000258` better on the negative side. R now compares its mass sum at the Julia default estimate and compares the fitted optimum with the independently refined Julia profile.

## 10. Known Residuals

No public API, normalization rule for strong negative dispersion, offset fit, or latent effect has been added. A finite dispersion bound or support limit prevents convergence certification for this internal fit.

## 11. Team Learning

Memory receipt: lane preflight and the gllvmTMB LOAD-FIRST manifest guided scope and exact-source verification. The Poisson representation avoids subtracting two terms of order `y log(y)`.

Golden Set: outside this scoped fit.

## 12. Cross-Product Coverage

Covers: K=0 intercepts, both dispersion signs, a scalar profile, positive-alpha recovery, and the raw Julia criterion on finite count support.

Does NOT cover: latent effects, offsets, calibrated inference, or a normalized negative-dispersion model.
