# After Task: zi_poisson latent convergence rescue (#1330)

**Branch**: `cursor/issue-1330-zip-convergence-1225`
**Date**: `2026-12-25`
**Roles (engaged)**: `Gauss / Fisher / Curie / Boole / Rose`

## 1. Goal

Issue #1330 reports that default `zi_poisson()` latent fits fail to
converge on 18-38% of simulated datasets, with optimiser code 1,
`NA/NaN function evaluation`, and max|grad| from 1e5 to 1e11. The
start-value bug was already fixed. This slice keeps Laplace as the
default and returns a usable fit on the campaign fixture that still
failed on `origin/main`.

## 2. Implemented

- The `zi_poisson` kernel now evaluates `mu = exp(eta)` through
  `gll_exp_eta_finite()`, which caps the exponent at 700 so a large
  intercept cannot overflow to Inf/NaN. The `y * eta` term still uses
  the uncapped eta.
- Laplace optimisation for family 17 wraps non-finite objective and
  gradient evaluations with a finite fallback, so nlminb no longer
  reports `NA/NaN function evaluation` on the campaign fixture. The
  AGHQ tape is not wrapped.
- AGHQ now admits `zi_poisson()` on the Stage 1a loadings-only path.
  `zi_nbinom2()` and `zi_binomial()` still decline.
- A default Laplace `zi_poisson()` fit that returns code other than 0,
  or latent curvature below 1e-3, is refitted with 9-node AGHQ when
  `laplace_auto_refit` is left on. The Laplace fit is kept if that
  refit does not converge. Public defaults `aghq = FALSE` and
  `integration = "laplace"` are unchanged.
- Convergence checks are unchanged: with
  `laplace_auto_refit = FALSE` the campaign fixture still returns
  code 1, `pdHess = FALSE`, and curvature below 1e-3.

Mathematical contract: the ZIP mixture
`P(Y=0) = pi + (1-pi) exp(-mu)`, `P(Y=k>0) = (1-pi) dpois(k, mu)`
with `mu = exp(eta)` is unchanged at ordinary eta. The only density
change is the overflow cap at eta > 700. The integration change is
that a failed Laplace `zi_poisson()` fit may be replaced by the
existing AGHQ quadrature of the same mixture.

## 3. Files Changed

- `src/gllvmTMB.cpp`
- `R/fit-multi.R`
- `R/gllvmTMB.R`
- `R/laplace-accuracy.R` (comment only)
- `tests/testthat/test-zi-poisson-convergence-1330.R`
- `tests/testthat/fixtures/issue-1330-cell10-rep02.csv`
- `tests/testthat/test-zi-families.R`
- `docs/design/02-family-registry.md`
- `docs/design/03-likelihoods.md`
- `docs/design/35-validation-debt-register.md`
- `docs/dev-log/after-task/2026-12-25-zi-poisson-convergence-1330.md`

NEWS.md, `.github/`, `docs/dev-log/check-log.md`, and `AGENTS.md`
were left untouched, as requested.

## 3a. Decisions and Rejected Alternatives

- **Decision:** rescue a failed default Laplace `zi_poisson()` fit
  with AGHQ, rather than change the Laplace objective.
  **Rationale:** ZIP is not log-concave in eta, so the Laplace
  log-likelihood can grow as one unit's curvature cancels. Start
  values, extra jitters, BFGS, and a loading ridge do not remove
  that spike. The maintainer decision on 25 Oct 2026 was to add
  AGHQ or a regularised Laplace for the zero-inflated count
  families.
  **Rejected:** default-on loading ridge (penalised MAP, and an
  unpenalised polish returns to the spike); flooring the Laplace
  log-determinant; returning the failed Laplace fit with only a
  warning.
- **Decision:** leave the Laplace-accuracy audit skipping family 17.
  **Rationale:** a healthy Laplace `zi_poisson()` fit should stay
  on Laplace. The rescue keys off the existing degeneracy
  diagnosis, not off optimism of a converged fit.

## 4. Checks Run

Environment: R 4.3.3, TMB 1.9.10, `OPENBLAS_NUM_THREADS=1`,
`OMP_NUM_THREADS=1`, `TMB::openmp(1)`.

Reproduction on `origin/main` @ `77fe55fa5`, campaign fixture
cell 10, rep 2:

- default `gllvmTMB(..., family = zi_poisson())`: convergence 1,
  `pdHess` FALSE, logLik -3034.142, max|grad| 8.63e5, curvature
  9.54e-6, warnings `NA/NaN function evaluation` and `NaNs produced`.

After the change, same fixture and default call:

- AGHQ used, `aghq$converged` TRUE, `pdHess` TRUE, logLik -3040.014,
  `aghq$grad_max` 0.0016, no warnings.

Targeted tests, `NOT_CRAN=true`:

- `tests/testthat/test-zi-poisson-convergence-1330.R`: DONE, no FAIL
- `tests/testthat/test-zi-start-curvature-1330.R`: DONE, no FAIL
- `tests/testthat/test-zi-families.R`: DONE, no FAIL
- `tests/testthat/test-zi-recovery.R`: DONE, no FAIL; one heavy
  5-seed block skipped without `GLLVMTMB_HEAVY_TESTS=1`
- `tests/testthat/test-cpp-numeric-edges.R`: DONE, no FAIL

Not run: full `devtools::test()`, `R CMD check`, pkgdown. The
request was targeted `zi_poisson` tests only.

## 5. Tests of the Tests

- The campaign fixture test would fail on `origin/main`, where the
  default fit is the Laplace spike.
- The `laplace_auto_refit = FALSE` test fails if the Laplace
  convergence checks are weakened.
- The overflow test fails if `exp(eta)` at eta = 800 or 1000 again
  returns a non-finite objective or gradient.
- The healthy small-data test fails if every default `zi_poisson()`
  fit is silently switched to AGHQ.

## 6. Consistency Audit

- `rg "zi_poisson/zi_nbinom2/zi_binomial" R/fit-multi.R`: no match;
  the AGHQ decline now names only `zi_nbinom2/zi_binomial`.
- `rg "aghq DECLINES" docs/design/03-likelihoods.md docs/design/02-family-registry.md`:
  remaining decline text is limited to `zi_nbinom2` and
  `zi_binomial`.
- NEWS.md was not edited, so the public changelog still describes
  the previous AGHQ decline for all three families.

## 7. Roadmap Tick

N/A. No ROADMAP row changed.

## 7a. GitHub Issue Ledger

Inspected itchyshin/gllvmTMB#1330, including the 25 Oct 2026
maintainer decision to add AGHQ or regularised Laplace for
zero-inflated count families. No issue comment was posted. The
issue is referenced as `refs #1330` and is not closed by this
draft.

## 8. What Did Not Go Smoothly

Wrapping the AGHQ tape with the same finite fallback stalled the
quadrature at the Laplace warm start. The wrapper is therefore
Laplace-only. AGHQ fits still store nlminb code 1 from the
continuation cap; `fit$aghq$converged` is the AGHQ verdict.

## 9. Team Learning

- **Gauss:** the remaining #1330 failure is a Laplace spike, not an
  overflow of `exp(eta)` at the returned point. Overflow and inner
  NaNs still appear on trial intercepts near 50, which is why the
  finite optimiser fallback is needed.
- **Fisher:** the Laplace logLik near -3034 on the fixture is the
  inflated spike. The quadrature value near -3040 is the usable
  comparison.
- **Curie:** the campaign CSV is the regression fixture. A
  regenerated DGP that does not draw the unused covariates is not
  byte-identical.
- **Boole:** default `aghq` stays FALSE. The rescue is an internal
  refit, opted out with `laplace_auto_refit = FALSE`.
- **Rose:** design docs now say AGHQ admits `zi_poisson` and still
  declines the other two ZIP families. NEWS was intentionally not
  updated.

## 10. Known Limitations And Next Actions

- `zi_nbinom2()` and `zi_binomial()` still decline AGHQ and can
  still hit the same Laplace degeneracy.
- The rescued fit uses the AGHQ default loading ridge, so its
  `logLik` is penalised.
- Ordinary `latent()` with default Psi is still outside AGHQ
  Stage 1a, so the rescue cannot run there.
- FAM-21 stays `partial`: no calibrated interval on `zi`.

## Addendum, 30 December 2026: rerun of the 50-data-set cells

Run on kohaku, not Totoro as planned (Totoro had under 220 GiB free all evening),
one R process, one thread. R 4.6.1. Data: the campaign's own CSVs (cells 10 and 11).
Arms: `origin/main` 309322dd8, and that commit merged with this branch (e452af0b0).
"Converged" means `aghq$converged` and `pdHess` for a refitted fit, otherwise
`opt$convergence == 0` and `pdHess`.

| | main | this branch |
|---|---|---|
| zero inflation 0.2: converged | 33/50 | 47/50 |
| zero inflation 0.5: converged | 47/50 | 50/50 |
| `opt$convergence == 0` (0.2; 0.5) | 33; 47 | 43; 49 |
| total fit seconds (0.2; 0.5) | 337; 274 | 1359; 495 |

* The 80 fits that converged on main did not take AGHQ; logLik differs by under 1e-7.
* Median relative Frobenius error of Sigma, rescued against converged Laplace fits:
  0.30 against 0.28 (14 fits, 0.2); 0.61 against 0.41 (3 fits, 0.5; largest 1.35).
* Median zero-inflation bias stays within 0.01. No Sigma norm ratio above 2.
* Not rescued: cell 10 reps 6, 17 and 47 (AGHQ stalled; Laplace fit returned with warnings).

## Addendum, 31 December 2026: no change outside the rescue

An independent review of 17efe5691 against `origin/main` 309322dd8 found that the
branch also changed models the rescue does not cover. This replaces sections 2
and 3 where they differ.

* `select_lv()`, `latent(d = "auto")` and the `ranks` workflow switch the rescue off.
  Before, a rescued rank could stop the choice with
  `gllvmTMB_select_lv_mixed_engine`.
* Models with 3 or more latent factors, ordinary `latent()`, no `latent()`, or other
  random effects give the warnings of main again. The
  `gllvmTMB_zi_poisson_aghq_rescue_skipped` warning is gone.
* The finite search surface is used only where AGHQ can follow (the rescue, or a
  requested `aghq`).
* The `exp(eta)` cap in `src/gllvmTMB.cpp` is removed, so that file equals main. With
  the cap, failed fits outside the rescue stopped at other points than on main.
* The rescue message, NEWS and help now say that `logLik()` on a rescued fit is the
  unpenalised log-likelihood at a penalised estimate.

Run on Totoro, R 4.6.1, one thread per process, against main 309322dd8, on the
campaign data (cells 10 and 11). "Identical" compares parameters, logLik, Hessian
status, warnings and messages; for `select_lv()`, the table and choice.

| | identical to main |
|---|---|
| ordinary `latent(d = 2)` | 100 of 100 |
| `latent(d = 3, unique = FALSE)`, cell 10 reps 1-20 | 20 of 20 |
| 8-iteration cap: ordinary `latent()`, no `latent()`, `indep()`, `(1 \| g)` | 4 of 4 |
| `select_lv(d_max = 3)`, cell 10 reps 1-15, complete data | 15 of 15 |
| the same with every 37th response missing | 15 of 15 |
| `latent(d = "auto")`, cell 10 rep 2, missing responses | 1 of 1 |

At 17efe5691, `select_lv()` refused to choose in 4 of the 15 complete and 6 of the
15 incomplete data sets, where main chose a rank.

Eligible model, `latent(d = 2, unique = FALSE)`, "converged" as in the table above:

| | main | this branch |
|---|---|---|
| zero inflation 0.2 | 33/50 | 46/50 |
| zero inflation 0.5 | 47/50 | 50/50 |
| total fit seconds (0.2; 0.5) | 155; 135 | 643; 248 |

The 80 fits that converged on main are unchanged (same logLik). Not converged:
cell 10 reps 6, 13, 17 and 47. Which fits are rescued can differ between machines,
because the failed Laplace search does not stop at a stationary point: the fixture
(cell 10 rep 2) was not rescued on Totoro with the cap, and is without it.
A rescued fit can still show "NaNs produced", from the standard errors of the
replaced Laplace fit.

Not run: full `devtools::test()`, `R CMD check`, pkgdown.
