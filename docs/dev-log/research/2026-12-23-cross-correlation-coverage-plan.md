# Cross-family correlation interval coverage (register row CI-10): plan

<!-- slop-ok: frozen study plan, field labels kept as written -->

Date: 2026-12-23. All numbers are "MEASURED, NOT certified". The register row is not changed.
This is the plan as fixed before the full run, edited only to remove compute-account details.

## Change from August
The August "18 of 18 base fits failed" was a bug in the simulation script (it loaded the package without attaching it).
The August design used a profile interval for `contrast_r`. `extract_cross_correlations(method = "profile")` is now withdrawn
(typed refusal), so the methods that exist are: `multiple_r`: parametric bootstrap and Wald (Fisher-z); `contrast_r`: Wald only.

## ADEMP
**Aim.** Repeated-sampling coverage of those intervals for a three-category nominal trait paired with a Gaussian or binomial-logit partner.
**Data.** The frozen CI-10 grid: partner {gaussian, binomial} x N {50, 150, 500} x multiple_r {0.2, 0.5, 0.8} (18 cells), 5 observations per
unit, rank 2 shared latent term (`.xfc_simulate_data`).
**Estimands.** With S the unit-tier Sigma on the model scale (`link_residual = "auto"`: latent covariance plus the link residual, pi^2/3 for
binomial-logit and (pi^2/6)(I + J) for the nominal block; no residual for a Gaussian partner, so its observation noise is excluded):
`multiple_r = sqrt(S_pc S_cc^-1 S_cp / S_pp)` (partner p, nominal contrasts c; non-negative) and `contrast_r_k = S_pk / sqrt(S_pp S_kk)`.
The truth is the same formula applied to the simulating Sigma. The pilot checks this against a large-sample fit for both partners.
**Methods.** Wald for all targets; bootstrap (B = 200) for `multiple_r`, seed = data seed + 1000000000.
**Full design (proposed).** 500 replicates per cell, data seed = 20280101 + 1000 x cell + replicate (the pilot uses replicates 1 and 2;
a full run would use replicates 101 to 600).
**Performance and verdicts (fixed now).** Denominator = planned replicates; errors, non-convergence and missing files count as attempted.
Report interval availability, coverage among returned intervals, coverage with a missing interval counted as a miss, one-sided misses, width,
and MCSE. PASS = coverage >= 0.94 among returned intervals (point screen: at 500 replicates a true 0.93 passes about 19% of the time);
above 0.97 CONSERVATIVE; coverage + 2 MCSE < 0.94 ANTICONSERVATIVE; otherwise INCONCLUSIVE. Availability below 0.80 turns PASS into
PASS ON ELIGIBLE FITS ONLY. Each cell and method is reported; nothing is pooled.
**Pilot.** Replicates 1-2 in all 18 cells plus one large-sample truth check per partner.

## Pilot

Replicates 1 and 2 in all 18 cells: 36 of 36 fits converged with a positive-definite Hessian, no errors, no missing intervals.
Two replicates per cell say nothing about coverage.

## Truth-check rule (written before reading its result)

For each partner and each target (multiple_r, two contrast_r), at N = 8000: the truth check is clean if |mean estimate - truth| <= 0.01
with MCSE <= 0.005. If MCSE > 0.005, add seeds before deciding either way. If not clean, separate estimator bias from a truth-definition
mismatch by varying observations per unit (5 against 20) at fixed N: Laplace bias should shrink, a mismatch should not.
If design (b) goes ahead (bootstrap only at N = 50 and 150), nothing is claimed about the bootstrap interval at N = 500.

## Truth-check result

Mean estimate minus truth, in the order multiple_r, contrast_r cat:2, contrast_r cat:3 (multiple_r = 0.5 cell). All fits converged.

| Partner | N | Obs per unit | Fits | Mean - truth | MCSE |
|---|---|---|---|---|---|
| Gaussian | 8000 | 5 | 3 | +0.003, +0.001, +0.003 | 0.003, 0.001, 0.008 |
| Gaussian | 8000 | 5 | 7 more | +0.002, +0.003, -0.001 | 0.001, 0.001, 0.001 |
| Binomial | 8000 | 5 | 3 | -0.015, -0.014, -0.009 | 0.002, 0.003, 0.004 |
| Binomial | 2000 | 5 | 8 | -0.011, -0.009, -0.007 | 0.004, 0.004, 0.007 |
| Binomial | 2000 | 20 | 8 | -0.001, -0.001, 0.000 | 0.003, 0.003, 0.005 |
| Binomial | 2000 | 80 | 8 | -0.002, -0.002, 0.000 | 0.003, 0.003, 0.005 |

Reading: the Gaussian cells are clean. The binomial gap disappears with more observations per unit, so the truth is defined correctly
and the gap is estimator bias with 5 observations per unit (consistent with the Laplace approximation). It does not shrink with more
units, so binomial coverage is expected to fall as N grows. That is a property to report, not a reason to change the truth.

## Amendment before the full run (2026-12-23): design (b)

- **Design.** Replicates 101 to 600 in all 18 cells. Wald for all targets in all cells. Parametric bootstrap (B = 200) for `multiple_r` at
  N = 50 and 150 only. **No bootstrap at N = 500, so nothing is claimed for it there.**
- **Seen before the run.** The two-replicate pilot and the truth checks (table above).
- **Prediction, not a result.** Binomial-partner estimates are biased low by about 0.01 at 5 observations per unit, so binomial coverage is
  expected below nominal, more so as N grows. Gaussian-partner estimates showed no such gap at N = 8000.
- **Pass wording and denominators** are as set above and do not change. Each cell, method and target is reported separately, with mean bias
  (estimate minus truth) beside coverage.
- **Stop rules.** A compute limit, or more than 5% of fits failing in any cell (error or non-convergence).

## Descriptive boundary tables (cut-offs fixed 2026-12-23, before any result was read)

These do not change the pass rules or denominators.
- **Boundary fit:** estimated `multiple_r` or `|contrast_r|` of 0.95 or more (per target). Counted separately from converged and failed fits.
- **SE against spread (Wald only):** standard deviation of `atanh(estimate)` across replicates beside the interval's formula SE, `1/sqrt(N - 3)`,
  with and without boundary fits.
- **Not available:** per-trait variances are not saved, so "variance near 0" is skipped. The bootstrap SE is not saved, so it is skipped too.

## Note added after the run
The truth-check reading above attributes the binomial gap to the Laplace approximation. That is not established: the fit also estimates a
binomial unit-level Psi whose true value is 0. The cause is unknown. See the results file.
