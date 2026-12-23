# Interval coverage, arms A and C: study plan and pass rules (2026-12-23)

A cleaned copy of the working plan, made after the run. The rules below are the ones in force when the full run started. **The plan was amended
after a pilot and before the full run**; the changes are listed at the end.

## Aim

Repeated-sampling coverage of (A) the unit-tier `Sigma` correlation and total-variance intervals, and (C) the per-unit latent-score covariance
from `ordination_uncertainty()`.

## Data, targets and methods

- Stacked Gaussian traits: n units, 2 observations each, 6 traits, latent rank d; unit scores z ~ N(0, I); unique effects with SD 0.4 to 0.6;
  residual SD 0.5; fixed loadings. Truth: `Sigma = Lambda Lambda' + diag(psi^2)`.
- Arm A: n in {100, 300} by d in {1, 2}; 500 replicates per cell. Correlations r12, r24, r36 (Fisher-z and parametric bootstrap with B = 200) and
  total variances V1, V2 (`profile_ci_total_variance()`).
- Arm C: n in {100, 300}, d = 2; 1,000 replicates per cell. 95% ellipse (chi-square on d degrees of freedom) and marginal z intervals for the true
  scores.

## Performance measures and pass rules

- Coverage with its Monte Carlo SE (clustered by replicate in arm C), interval width, one-sided miss rates, availability and failed bootstrap draws.
- Availability uses the planned number of replicates as the denominator; errors and missing files count as attempted. Coverage is given among
  returned intervals and with a missing interval counted as a miss.
- Nominal level 0.95. PASS: coverage of at least 0.94 among returned intervals (a point screen: at 500 replicates a method with true coverage 0.93
  still passes about 19% of the time). CONSERVATIVE: above 0.97. ANTICONSERVATIVE: coverage plus 2 SE below 0.94. Otherwise INCONCLUSIVE.
  Availability below 0.80 turns PASS into "pass on eligible fits only". Each cell is judged separately; nothing is pooled.

## Changes made after the pilot, before the full run

1. Arm C scores are aligned to the truth by sign only (primary). A Procrustes-aligned version is reported beside it. The pilot had used Procrustes.
2. The bootstrap seed became the data seed plus 1,000,000,000, so it cannot collide with another replicate's data seed.
3. The denominator rules above were written down.
4. The pass rule became the point screen above; an earlier clause about the Monte Carlo interval added nothing and was dropped.
5. Full-run seeds are separate from the pilot seeds, so no pilot replicate is reused.

## Added after submission

A descriptive table of boundary fits (estimated |r| of 0.95 or more) and of SE against spread was added after the jobs were submitted and before
any coverage result was read. It does not change a pass rule.
