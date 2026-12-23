# Interval coverage, arms A and C: results (2026-12-23)

**MEASURED, NOT certified.** No register, help or claim change.

## Arm A (row CI-08): intervals on the unit-tier Sigma

Coverage in percent of nominal 95% intervals, 500 replicates per cell. Every fit was eligible, no interval was missing and no bootstrap draw failed,
so coverage among returned intervals equals coverage with a missing interval counted as a miss. Monte Carlo SE is 0.9 to 1.8 points.
Verdicts: PASS = 94 to 97; INC = inconclusive; ANTI = anticonservative (coverage + 2 SE below 94).

| Method | Target | n100 d1 | n100 d2 | n300 d1 | n300 d2 |
|---|---|---|---|---|---|
| Bootstrap (B = 200) | r12 | 93.2 INC | 93.6 INC | 94.8 PASS | 95.8 PASS |
| Bootstrap | r24 | 94.6 PASS | 93.4 INC | 94.4 PASS | 93.0 INC |
| Bootstrap | r36 | 94.6 PASS | 93.2 INC | 94.0 PASS | 91.4 ANTI |
| Fisher-z (opt-in) | r12 | 92.8 INC | 93.2 INC | 94.0 PASS | 93.4 INC |
| Fisher-z | r24 | 93.6 INC | 89.0 ANTI | 93.4 INC | 88.6 ANTI |
| Fisher-z | r36 | 87.0 ANTI | 81.8 ANTI | 85.6 ANTI | 79.4 ANTI |
| Profile, total variance | V1 | 94.2 PASS | 95.2 PASS | 95.2 PASS | 94.8 PASS |
| Profile, total variance | V2 | 92.6 INC | 92.6 INC | 95.4 PASS | 92.8 INC |

Profile-likelihood intervals for total variance miss more often above than below (for example V1 at n100 d1: 1.0% of truths below, 4.8% above).

## Arm C (row EXT-38): `ordination_uncertainty()` scores

1,000 replicates per cell, sign-aligned scores (primary), Monte Carlo SE clustered by replicate (0.05 to 0.12 points).

| Quantity | n100 | n300 |
|---|---|---|
| 95% ellipse | 93.35 ANTI | 94.32 PASS |
| Marginal z interval | 94.02 PASS | 94.57 PASS |

With Procrustes alignment (secondary, not judged): ellipse 93.87 and 94.50, marginal 94.42 and 94.72.

## Why the Fisher-z intervals fall short

The interval uses SE = 1/sqrt(n - 3) with n the number of units, as if the unit-level correlation had been observed directly. The spread of
atanh(estimate) across replicates is 1.06 to 1.55 times that SE. With the observed spread in its place (same intervals otherwise), coverage is
93.8 to 95.8% in every cell. The estimates of r are within 0.003 of the truth on average. So the shortfall comes from the SE, and more units do
not remove it (the ratio does not fall from n = 100 to n = 300). No fit had an estimated |r| of 0.95 or more.

`extract_correlations()` returns no interval by default (`method = "none"`); Fisher-z is opt-in and its help already calls it a heuristic. These
results put a size on that limit for this setting.

## Limits

Gaussian responses only, 6 traits, 2 observations per unit, balanced data, latent rank 1 or 2, one set of loadings per rank, B = 200 bootstrap.
Nothing here speaks to other families, unbalanced data or other numbers of traits.

## Note on register row CI-09 (not edited)

Row CI-09 ("Fisher-z CI on correlations") has status `covered`. Its 2026-08-25 addendum limits that to routing and algebra and marks calibration
`blocked`. A reader of the status column alone could take it as a coverage claim, which these results do not support (6 of 12 cells anticonservative).
CI-09's own frozen design was not rerun here.

## How it was run

gllvmTMB 0.9.3 on a Digital Research Alliance of Canada cluster; 500 replicates per cell (arm A) and 1,000 (arm C), about 481 core-hours.

- Data: unit scores are standard normal with the stated rank; 6 traits; 2 observations per unit with residual SD 0.5; per-trait unique SD 0.4 to 0.6.
- Loadings (traits 1 to 6): first axis 0.9, 0.7, 0.6, 0.8, 0.5, 0.7; second axis (d = 2) 0, 0.8, -0.5, 0.6, 0.7, -0.6.
- Fit: `value ~ 0 + trait + latent(0 + trait | unit, d = d, unique = TRUE)`, Laplace.
- True correlations for the pairs (1,2), (2,4) and (3,6): 0.664, 0.644, 0.722 for d = 1 and 0.501, 0.762, 0.816 for d = 2.
- A replicate was eligible if the optimizer converged and the Hessian was positive definite.
- The simulation and scoring scripts and the raw result files are not part of this change.
