# Missing trait cells with two-factor Poisson: study results

22 December 2026. The rules are in `PLAN.md`. Shinichi accepted them while the study ran and
before anyone had read a result.

**All five rules are met.** All 900 fits finished and converged. When cells were missing at
random, or depended on a trait that was always recorded, the fits stayed close to the
complete-data fits. The loss of accuracy was within the limits set beforehand.

## Results against the rules

Each row is 100 datasets with 8 traits. Changes are from the complete-data fit of the same
dataset, with 90% intervals.

| Sites | Missing cells | M1 intercepts (limit 0.10) | M2 log mean counts (limit 0.05) | M3 covariance error, times the complete fit | M4 failed |
|---|---|---|---|---|---|
| 100 | 10% at random | -0.003 (-0.006 to 0.000) | 0.000 (-0.003 to 0.002) | 1.05 (limit 1.25) | 0 |
| 100 | 30% at random | -0.012 (-0.019 to -0.006) | -0.005 (-0.011 to 0.000) | 1.30 (limit 1.50) | 0 |
| 100 | 35%, depending on trait 1 | -0.011 (-0.020 to -0.002) | -0.009 (-0.017 to -0.001) | 1.41 (limit 1.75) | 0 |
| 300 | 10% at random | 0.001 (0.000 to 0.003) | 0.000 (-0.001 to 0.002) | 1.06 (limit 1.25) | 0 |
| 300 | 30% at random | -0.001 (-0.004 to 0.003) | 0.000 (-0.003 to 0.004) | 1.25 (limit 1.50) | 0 |
| 300 | 35%, depending on trait 1 | -0.004 (-0.009 to 0.002) | 0.000 (-0.005 to 0.005) | 1.38 (limit 1.75) | 0 |

**M5, better answers missed: 0 of 400** (limit 4). Each search used 20 other random starts, and
all 8,000 starts finished. In 27 of the 900 fits some of the engine's own starts ended at a
worse answer. The 13 of these that were searched had found the best one.

`study/recheck.py` scored the results a second time with separate code and got the same
numbers. The author of the study wrote both scripts.

## AGHQ was only slightly better than Laplace here

This was reported without a rule. Both methods were fitted to the same data.

- AGHQ's covariance was closer to the truth in 56 to 65 of 100 datasets.
- The median covariance errors differed by less than 1% in every row of the table except 10%
  missing with 100 sites, where AGHQ's was 1.4% smaller.
- The average error of the intercepts was closer to zero by about 0.01 with AGHQ.
- AGHQ took a median of 3.5 to 4.6 minutes with 100 sites and 13 to 15 minutes with 300, on one
  busy core. Laplace was not timed.

So this study supports AGHQ with gaps as correct. It is no reason to prefer AGHQ to Laplace
for counts like these.

## Two harder cases, without a rule

50 datasets each, 100 sites.

- **Two sets of traits never recorded together:** all fits converged. The covariance error was
  1.19 times that of the complete fit. In 8 of 50, some starts ended at a worse answer.
- **Large counts recorded less often than zeros:** intercepts were too low by 0.39 and the
  covariance error doubled. No method that treats the gaps as unrelated to the missing value
  can repair this. All 50 fits converged, so the fit gives no sign of the problem.

## What this does not show

- Fewer than 100 sites, other numbers of traits, covariates, or one or three factors.
- Whether the caution at fewer than 10 shared sites is set well. No fit here triggered it.
- Standard errors and intervals. These fits have none.
- Any other family. Gaps are admitted only for Poisson with two factors.

## Files

`study/one.R` runs one fit and `study/run.sh` all of them (Totoro, 100 cores, 2 h 15 min; the
estimate was 1.5 h). `study/join.R` made `results.csv` and `estimates.csv`. The scores are in
`score.txt` and `recheck.txt`.
