# Cross-family correlation interval coverage (register row CI-10): results

Date: 2026-12-23. All numbers are **MEASURED, NOT certified**. No register row, help page or public claim changes because of this file.
Plan, truth check and amendment: `2026-12-23-cross-correlation-coverage-plan.md`.

## What was run

18 cells: partner (Gaussian, binomial-logit) x units N (50, 150, 500) x true multiple_r (0.2, 0.5, 0.8), with a three-category nominal
trait, 5 observations per unit and a rank-2 shared latent term. 500 replicates per cell (101 to 600). Wald intervals for all targets;
parametric bootstrap (200 refits) for multiple_r at N = 50 and 150 only, so nothing is claimed about the bootstrap at N = 500.

- 9,000 of 9,000 replicates present, 500 distinct per cell. No fit errors, none unconverged; 2 fits lacked a positive-definite Hessian
  and are kept. No interval was missing, so coverage counting missing as a miss is the same as coverage among returned.
- Failed draws inside each bootstrap were not saved, so they are unknown.

Package code: version 0.9.3, as on main commit 95afecf75b. The study scripts, the fixed copy of the simulation script and the raw results
are not in this repository yet, so these numbers cannot be rerun from it.

## Scope: what the two partner families are

- **Binomial partner.** The simulated latent multiple correlation is exactly 1 in every cell. The values 0.2, 0.5 and 0.8 differ only in
  how large the loadings are compared with the fixed link residual.
- **Gaussian partner.** The latent multiple correlation is about 0.69, 0.90 and 0.98 for the same three targets.
- So cells with the same true multiple_r are different latent models across partners, and a difference between partners mixes family with
  loading size.
- No cell has multiple_r = 0, so nothing is measured about intervals when there is no association.
- **Extra Psi.** With 5 observations per unit, the package keeps a unit-level Psi for the binomial trait, although its true value is 0.
  The comment in `dev/cross-family-coverage.R` saying it is suppressed is wrong for this design.
  That file on main also still has the loading bug that the study copy fixed.

## Coverage of nominal 95% intervals

Each entry: coverage in per cent, verdict, then mean bias (estimate minus truth). P = pass (94 to 97), C = conservative (above 97),
A = anticonservative (coverage + 2 Monte Carlo SE below 94), I = inconclusive. Monte Carlo SE is about 1 point near 94% and 2 points near 72%.

| Cell | Partner | N | True multiple_r | Bootstrap multiple_r | Wald multiple_r | Wald contrast cat:2 | Wald contrast cat:3 |
|---|---|---|---|---|---|---|---|
| 1 | binomial | 50 | 0.2 | 95.4 P (-0.005) | 100.0 C (-0.005) | 100.0 C (-0.014) | 100.0 C (-0.009) |
| 2 | binomial | 50 | 0.5 | 89.8 A (-0.023) | 99.6 C (-0.023) | 98.0 C (-0.025) | 99.4 C (-0.024) |
| 3 | binomial | 50 | 0.8 | 89.4 A (-0.030) | 93.2 I (-0.030) | 88.0 A (-0.033) | 86.4 A (-0.016) |
| 4 | binomial | 150 | 0.2 | 91.2 A (-0.011) | 100.0 C (-0.011) | 100.0 C (-0.014) | 100.0 C (-0.011) |
| 5 | binomial | 150 | 0.5 | 87.2 A (-0.019) | 98.6 C (-0.019) | 98.6 C (-0.018) | 99.0 C (-0.014) |
| 6 | binomial | 150 | 0.8 | 71.8 A (-0.024) | 89.6 A (-0.024) | 88.6 A (-0.024) | 86.4 A (-0.012) |
| 7 | binomial | 500 | 0.2 | not run | 100.0 C (-0.009) | 100.0 C (-0.009) | 100.0 C (-0.008) |
| 8 | binomial | 500 | 0.5 | not run | 98.4 C (-0.015) | 98.2 C (-0.013) | 99.2 C (-0.010) |
| 9 | binomial | 500 | 0.8 | not run | 71.8 A (-0.024) | 79.8 A (-0.021) | 82.8 A (-0.019) |
| 10 | gaussian | 50 | 0.2 | 93.2 I (+0.023) | 99.4 C (+0.023) | 99.8 C (-0.000) | 99.0 C (-0.001) |
| 11 | gaussian | 50 | 0.5 | 93.8 I (+0.006) | 97.0 P (+0.006) | 97.4 C (-0.002) | 97.2 C (+0.001) |
| 12 | gaussian | 50 | 0.8 | 94.4 P (+0.000) | 94.8 P (+0.000) | 92.2 I (-0.001) | 92.6 I (+0.000) |
| 13 | gaussian | 150 | 0.2 | 93.0 I (+0.005) | 100.0 C (+0.005) | 99.6 C (-0.002) | 100.0 C (-0.003) |
| 14 | gaussian | 150 | 0.5 | 92.4 I (+0.001) | 97.6 C (+0.001) | 97.4 C (-0.002) | 98.2 C (-0.000) |
| 15 | gaussian | 150 | 0.8 | 94.8 P (-0.001) | 94.4 P (-0.001) | 93.8 I (-0.001) | 89.8 A (+0.006) |
| 16 | gaussian | 500 | 0.2 | not run | 99.4 C (+0.004) | 99.2 C (+0.002) | 99.8 C (+0.002) |
| 17 | gaussian | 500 | 0.5 | not run | 96.8 P (+0.003) | 97.6 C (+0.001) | 98.2 C (+0.002) |
| 18 | gaussian | 500 | 0.8 | not run | 91.8 I (-0.000) | 91.8 I (-0.001) | 89.6 A (-0.001) |

Counts: bootstrap (12 results) 3 pass, 4 inconclusive, 5 anticonservative. Wald (54 results) 4 pass, 6 inconclusive,
34 conservative, 10 anticonservative.

**Borderline.** Four verdicts change if one data set had gone the other way: cell 11 Wald multiple_r (pass), cell 11 bootstrap multiple_r
(inconclusive), cell 15 Wald contrast cat:2 (inconclusive) and cell 11 Wald contrast cat:3 (conservative).

## Reading

1. **Binomial partner.** The bootstrap for multiple_r fell short in 5 of 6 cells (71.8 to 91.2%); in those 5 nearly all misses had the
   truth above the interval. Wald fell short only at multiple_r = 0.8: in multiple_r at N = 150 and 500 (N = 50 was inconclusive), and in
   both contrasts at every N.
2. **Gaussian partner.** Bootstrap passed or was inconclusive in all 6 cells (92.4 to 94.8%). Wald for multiple_r was never
   anticonservative. Contrast cat:3 at N = 150 and 500 with multiple_r = 0.8 was anticonservative (about 90%).
3. **multiple_r at 0.8, binomial.** The bias stays at about -0.02 to -0.03 as N grows while the interval narrows. If the mean bias is
   removed on the Fisher-z scale (a diagnostic using the truth, not a usable method), Wald coverage is 94 to 95%.
4. **Contrasts at 0.8.** Bias is not the whole story: the formula standard error, 1/sqrt(N - 3), is also too small, for both partners
   (the spread of the estimates is up to about 1.3 times larger).
5. **At 0.2 the formula standard error is far too large** (for example the estimates vary by 0.065 against 0.146 in cell 1), so Wald
   intervals are much too wide and coverage reaches 100%.
6. **Cause of the bias: unknown.** The truth check showed the gap closing with more observations per unit. That fits Laplace bias at
   5 observations, and it also fits the extra binomial Psi above. Neither was tested on its own. This replaces the Laplace reading in the
   plan file.
7. **The written prediction was partly right.** Binomial coverage was low and fell with N at multiple_r = 0.8. At 0.2 and 0.5 the Wald
   intervals were conservative despite the bias.

## Do not carry over the other help-page advice

The help-page note in itchyshin/gllvmTMB#2178 is about `extract_correlations()` in a Gaussian design, and advises preferring the bootstrap
there. These results are for `extract_cross_correlations()`, where the bootstrap often fell short with a binomial partner. That advice must
not be applied to this function.

## Boundary fits (description only)

No fit had an estimated multiple_r or |contrast_r| of 0.95 or more, so figures with and without boundary fits are identical.
Per-trait variances and bootstrap standard errors were not saved.

## Limits

One simulation design: 5 observations per unit, rank 2, three categories, two partner families. Profile intervals are withdrawn and were
not run. The pass screen is a point screen: at 500 replicates a true coverage of 93% passes about 19% of the time.
