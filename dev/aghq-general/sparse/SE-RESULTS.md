# Can the AGHQ fits have standard errors?

**Yes for means and variances. Correlations need a rule for one case. This is a
prototype outside the package; `confint()` and `summary()` are unchanged.**

`se-prototype.R` took the 2,400 saved AGHQ fits of the sparse-data comparison
and computed standard errors from the curvature of the AGHQ log-likelihood. It
rebuilt each dataset and first checked that it reproduced the fitted
log-likelihood (largest gap 2e-5). Every fit gave standard errors. They took
about 7 minutes on 28 cores for all fits.

## 95% intervals: how often they held the true value

| Quantity | Average over 16 settings | Lowest | Highest |
|---|---|---|---|
| Trait means (link scale) | 94.8% | 93.8% | 96.3% |
| Total trait variances (log scale) | 95.1% | 94.2% | 96.8% |
| Correlations (Fisher z) | 92.8% | **77.6%** | 96.9% |

The low values for correlations come from the sparsest settings: 2 trials with
modest variances (77.6%), counts of 0.3 with modest variances (81.4%), 2 trials
with three traits (90.9%) and 4 trials with modest variances (91.4%).

**Cause.** If the unique variances of two traits are both estimated as zero, a
model with one shared factor makes their correlation exactly 1 or -1. The
standard error is then zero or meaningless. Estimates beyond 0.99 were 2.2% of
all correlations, and their intervals held the truth 9% of the time. All other
correlations did so 94.7% of the time (lowest setting 89.6%). That split was
made after seeing the results.

## What I would build next, if approved

1. Standard errors for means, loadings-based variances and correlations from
   the same curvature.
2. No interval, with a plain reason, for a correlation that the zero variances
   force to 1 or -1. A profile or bootstrap interval would be the alternative.
3. A new study with different true values before any claim of coverage.

## Limits

Unique variances at zero were held fixed there, so the intervals ignore that
uncertainty. One true parameter set per setting. Rank-one Poisson belongs to
the interval study in the other lane; its settings are included here only
because the fits existed. In the sparsest settings the intervals are so wide
that they say little: the median width for a correlation was 0.95 in cell 1.
