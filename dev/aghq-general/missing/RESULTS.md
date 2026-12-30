# Missing trait cells with two-factor Poisson: study results

22 December 2026. The rules are in `PLAN.md`. Shinichi accepted them while the study ran and
before anyone had read a result.

**All five rules are met.** All 900 fits finished and converged. When cells were missing at
random, or depended on a trait that was always recorded, the fits stayed close to the
complete-data fits. The loss of accuracy was within the limits set beforehand.

## Results against the rules

Each row is 100 datasets with 8 traits. M1 and M2 are the mean change from the complete-data fit
of the same dataset. The 90% intervals are for that mean, not for single datasets.

| Sites | Missing cells | M1 intercepts (limit 0.10) | M2 log mean counts (limit 0.05) | M3 covariance error, times the complete fit | M4 failed |
|---|---|---|---|---|---|
| 100 | 10% at random | -0.003 (-0.006 to 0.000) | 0.000 (-0.003 to 0.002) | 1.05 (limit 1.25) | 0 |
| 100 | 30% at random | -0.012 (-0.019 to -0.006) | -0.005 (-0.011 to 0.000) | 1.30 (limit 1.50) | 0 |
| 100 | 35%, depending on trait 1 | -0.011 (-0.020 to -0.002) | -0.009 (-0.017 to -0.001) | 1.41 (limit 1.75) | 0 |
| 300 | 10% at random | 0.001 (0.000 to 0.003) | 0.000 (-0.001 to 0.002) | 1.06 (limit 1.25) | 0 |
| 300 | 30% at random | -0.001 (-0.004 to 0.003) | 0.000 (-0.003 to 0.004) | 1.25 (limit 1.50) | 0 |
| 300 | 35%, depending on trait 1 | -0.004 (-0.009 to 0.002) | 0.000 (-0.005 to 0.005) | 1.38 (limit 1.75) | 0 |

**Single datasets vary more.** With 35% missing at 100 sites, the intercept change in the middle
90% of datasets ran from -0.11 to 0.07, and the largest was 0.20.

**M5, better answers missed: 0 of 400** (limit 4). Each search used 20 other random starts for the
loadings and unique variances, keeping the fitted intercepts. All 8,000 starts finished. In 27 of the 900 fits some of the engine's own starts ended at a
worse answer. The 13 of these that were searched had found the best one.

`study/recheck.py` scored the results a second time and got the same numbers. An independent
reviewer then scored them from `PLAN.md` alone and also got the same numbers.

## AGHQ was only slightly better than Laplace here

This was reported without a rule. Both methods were fitted to the same data.

- AGHQ's covariance was closer to the truth in 56 to 65 of 100 datasets. At 300 sites with random
  gaps it was 64 and 65, which is unlikely to be chance.
- The median covariance errors differed by less than 1% in every row of the table except 10%
  missing with 100 sites, where AGHQ's was 1.4% smaller.
- The average error of the intercepts was closer to zero by about 0.01 with AGHQ. Laplace's
  variances were too high by 0.01 to 0.02 on average, and AGHQ's were within 0.01 of the truth.
- AGHQ took a median of 3.5 to 4.6 minutes with 100 sites and 13 to 15 minutes with 300, on one
  busy core. Laplace was not timed.

So this study supports AGHQ with gaps as correct. For counts like these its advantage is small but
consistent, and it costs much more time. Only one way of making data was tried, at two sizes.

## Two harder cases, without a rule

50 datasets each, 100 sites.

- **Two sets of traits never recorded together:** all fits converged. The covariance error was
  typically 1.25 times that of the complete fit of the same dataset. In 8 of 50, some starts ended at a worse answer.
- **Counts above zero recorded less often than zeros:** intercepts were lower by 0.39 and the
  covariance error was typically 2.4 times that of the complete fit. In 3 of 50, some starts ended
  at a worse answer. No method that treats the gaps as unrelated to the missing value
  can repair this. All 50 fits converged, so the fit gives no sign of the problem.

## What this does not show

- Fewer than 100 sites, other numbers of traits, covariates, or one or three factors.
- Whether the caution at fewer than 10 shared sites is set well. No fit here triggered it. It does
  not fire for every pair with few shared sites, only when the other pairs cannot estimate the
  factors. Four pairs were never recorded together in the first harder case, and the other 24 were
  enough.
- Standard errors and intervals. These fits have none.
- Any other family. Gaps are admitted only for Poisson with two factors.

## Files

`study/one.R` runs one fit and `study/run.sh` all of them (Totoro, 100 cores, 2 h 15 min). That is
50% over the estimate of 1.5 h, because fits on the busy machine took about twice as long as in the
timing run. `study/join.R` made `results.csv` and `estimates.csv`. The scores are in
`score.txt` and `recheck.txt`.
