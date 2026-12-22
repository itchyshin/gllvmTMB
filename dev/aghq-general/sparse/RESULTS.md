# Results: where Laplace fails on sparse data

Run on Totoro, 21 to 22 December 2026: 16 settings, 150 datasets each, both
methods on every dataset, about 2.5 hours on 28 cores. All 4,800 fits finished,
AGHQ was used in every AGHQ fit, and no loading ran away. The rule was written
before the run and is applied as written (`DESIGN.md`, `main/summary.csv`).

**AGHQ was materially better in 11 of 16 settings and Laplace in none. The
other 5 showed no material difference.** Nine settings test the new engine, and
AGHQ was better in seven of them. The other seven are rank-one Poisson (cells 5
to 8, 12, 14 and 16), fitted by the solver already in the package.

| Cell | Setting | Bias in variance, Laplace | AGHQ | Correlation error, Laplace | AGHQ | Verdict |
|---|---|---|---|---|---|---|
| 1 | 2 trials, modest | -17% | +20% | 0.285 | 0.262 | no material difference |
| 2 | 2 trials, large | -25% | +7% | 0.208 | 0.139 | AGHQ: both |
| 3 | 4 trials, modest | -11% | +3% | 0.188 | 0.172 | AGHQ: variance |
| 4 | 4 trials, large | -11% | +1% | 0.108 | 0.088 | AGHQ: both |
| 5 | count 0.3, modest | +22% | +3% | 0.319 | 0.266 | AGHQ: both |
| 6 | count 0.3, large | -2% | +1% | 0.139 | 0.117 | AGHQ: correlation |
| 7 | count 1, modest | -1% | 0% | 0.139 | 0.132 | no material difference |
| 8 | count 1, large | -4% | 0% | 0.066 | 0.063 | no material difference |
| 9 | 2 trials, large, rank 2 | -22% | +5% | 0.165 | 0.131 | AGHQ: both |
| 10 | count 0.3, large, rank 2 | -4% | +1% | 0.110 | 0.098 | AGHQ: correlation |
| 11 | 2 trials, large, 800 sites | -30% | +2% | 0.190 | 0.076 | AGHQ: both |
| 12 | count 0.3, large, 800 sites | -4% | -1% | 0.083 | 0.056 | AGHQ: correlation |
| 13 | 20 trials (control) | -2% | 0% | 0.075 | 0.074 | no material difference |
| 14 | count 10 (control) | -1% | 0% | 0.047 | 0.046 | no material difference |
| 15 | 2 trials, large, 3 traits | -28% | +6% | 0.248 | 0.180 | AGHQ: both |
| 16 | count 0.3, large, 3 traits | -3% | -3% | 0.146 | 0.126 | AGHQ: correlation |

Cells 3 and 4 only just crossed the 10% mark for variance (-10.6% and -10.5%,
standard error about 1 point), so do not count them as clear wins on variance.

## What it means

1. **More sites do not repair Laplace.** With 2 trials, its bias was -25% at
   200 sites and -30% at 800. AGHQ went from +7% to +2%.
2. **With 20 trials or counts near 10, Laplace is fine.** Both controls agree.
3. **Counts near 1 are also fine here.** The trouble starts below that.
4. **A small Laplace bias in the total can hide two errors.** In cell 12 it put
   too little variance in the shared part (-0.13) and too much in the unique
   part (+0.04). That is why its correlations were off.

## Where AGHQ is not better

- **Cell 1 is poor for both.** AGHQ overestimates by about as much as Laplace
  underestimates, and its estimates vary more: the root mean square error of
  the variance is 0.34 against 0.25. These data hold too little information.
- **In four binomial settings with 200 sites (cells 1, 2, 3 and 9), the whole
  covariance matrix was further from the truth under AGHQ,** and cell 15 could
  not be told apart. Three of those four are among the 11 wins above. The
  difference was small except in cell 1 (cell 2: 0.49 against 0.46; cell 3: 0.126
  against 0.119), because lower bias came with more spread. At 800 sites
  AGHQ was clearly closer (0.24 against 0.35). This measure was not in the rule
  and was looked at afterwards.
- **It costs more.** Processor time was 5 to 118 times that of Laplace, with a
  median of 8 seconds to 6 minutes per fit.

## Three factors (added 22 December)

Eight traits, 200 sites, 30 datasets per setting, same rule
(`DESIGN-RANK3.md`, `rank3/`). AGHQ was better in both sparse settings and the
control agreed. All of these use the new engine.

| Setting | Bias in variance, Laplace | AGHQ | Correlation error, Laplace | AGHQ | Verdict |
|---|---|---|---|---|---|
| 2 trials, large | -20% | +8% | 0.146 | 0.127 | AGHQ: both |
| count 0.3, large | -3% | 0% | 0.132 | 0.115 | AGHQ: correlation |
| 20 trials (control) | -2% | -1% | 0.085 | 0.085 | no material difference |

- Standard errors of the mean biases are 1 to 3 points, so with 30 datasets a
  modest difference could have been missed.
- The covariance matrix was closer under AGHQ for counts (0.51 against 0.55) and
  could not be told apart with 2 trials (0.74 against 0.70, standard error of
  the difference 0.03).
- One count dataset (replicate 30) had not finished at the 3-hour limit. The
  rule needs 95% of 30, and 29 is enough. Its AGHQ correlation error would have
  to exceed 0.20 to change the verdict; the largest seen was 0.18.
- More nodes moved the log-likelihood by more than 0.01 in one fit of 30 and one
  of 29 (0.012 in each). The limit is 5% of fits, so both settings pass, narrowly.
- At least one unique variance was at zero in 90 to 100% of fits in the sparse
  settings, with either method.
- A fit took a median of 31 to 65 minutes, 130 to 420 times as long as Laplace.

## Checks

- `check/recheck-main.R` rebuilt every error from the saved loadings and unique
  variances with separate code. The largest gap was 3e-15 (`check/recheck-main.txt`). The saved fits it reads are on
  Totoro, not in the repository.
- Six more nodes moved the log-likelihood by more than 0.01 in at most 1.3% of
  fits in any setting; the limit was 5%.

- Unique variances at zero were common. With 2 trials and 200 sites, 89 to 100% of
  Laplace fits had at least one, and 54 to 95% of AGHQ fits. The restart check
  (G7) was run on the pilot settings and not on these.
- A reviewer refitted 21 Laplace fits (cells 2, 5 and 11) from other starts,
  including the AGHQ estimate. None improved, so the bias belongs to the Laplace
  approximation and not to its optimiser. The refits were not saved.

## Limits

One true parameter set per setting, two families, complete panels, no
covariates and no one-trial data. Nothing here concerns standard errors or
intervals; for those see `SE-RESULTS.md`.
