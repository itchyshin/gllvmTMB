# Rank-one Poisson AGHQ variance intervals

Keep the validation status partial. The AGHQ intervals missed the prespecified coverage evidence criterion at 800 sites when the true variance was zero or 0.1225. The study does not support adding these intervals to `confint()`.

The study used 1,200 fresh, paired five-trait datasets and profiled one trait’s unique variance. There were 200 datasets per combination of site count and true variance. AGHQ and Laplace used the same counts. All 2,400 method processes exited with code 0.

## Primary cutoff

Coverage among evaluable intervals estimates calibration. Coverage across all 200 attempts also counts unavailable intervals. The median width uses finite evaluable intervals. Zero exclusion is shown for positive true variances.

| Sites | True variance | Method | Available | Covered of 200 | Evaluable coverage (95% Wilson interval) | MCSE | Median width | Zero excluded of evaluable |
|---:|---:|---|---:|---:|---|---:|---:|---:|
| 200 | 0 | AGHQ | 200/200 | 189/200 | 189/200 (90.42%–96.90%) | 1.61% | 0.2095 | n/a |
| 200 | 0 | Laplace | 192/200 | 176/200 | 176/192 (86.89%–94.81%) | 1.99% | 0.2379 | n/a |
| 200 | 0.0144 | AGHQ | 200/200 | 190/200 | 190/200 (91.04%–97.26%) | 1.54% | 0.2258 | 16/200 |
| 200 | 0.0144 | Laplace | 195/200 | 181/200 | 181/195 (88.31%–95.68%) | 1.85% | 0.2563 | 23/195 |
| 200 | 0.1225 | AGHQ | 200/200 | 193/200 | 193/200 (92.95%–98.29%) | 1.30% | 0.3671 | 45/200 |
| 200 | 0.1225 | Laplace | 197/200 | 190/200 | 190/197 (92.85%–98.27%) | 1.32% | 0.3894 | 51/197 |
| 800 | 0 | AGHQ | 200/200 | 188/200 | 188/200 (89.81%–96.53%) | 1.68% | 0.1053 | n/a |
| 800 | 0 | Laplace | 192/200 | 172/200 | 172/192 (84.46%–93.16%) | 2.20% | 0.1330 | n/a |
| 800 | 0.0144 | AGHQ | 200/200 | 197/200 | 197/200 (95.68%–99.49%) | 0.86% | 0.1189 | 12/200 |
| 800 | 0.0144 | Laplace | 197/200 | 189/200 | 189/197 (92.19%–97.93%) | 1.41% | 0.1435 | 27/197 |
| 800 | 0.1225 | AGHQ | 200/200 | 185/200 | 185/200 (88.00%–95.40%) | 1.86% | 0.2250 | 125/200 |
| 800 | 0.1225 | Laplace | 200/200 | 182/200 | 182/200 (86.22%–94.23%) | 2.02% | 0.2297 | 146/200 |

The AGHQ threshold required a 95% Wilson lower bound of at least 90% in each cell. The lower bounds were 89.81% at 800 sites with zero variance and 88.00% at 800 sites with moderate variance. Both Monte Carlo intervals include 95%.

Laplace had 27 unavailable primary intervals, including 12 unstable zero approximations, 10 constrained-refit failures, and 5 failed endpoint rechecks. AGHQ covered all 27 corresponding panels. Across the jointly evaluable pairs, both methods covered 1,087 panels, AGHQ alone covered 28, Laplace alone covered 3, and both missed 55. Neither method had an unbounded primary interval. AGHQ had a smaller median width in each group. Those medians use each method’s available intervals.

## Constant-cutoff sensitivity

Using 3.841459 at zero as well as at positive values raised coverage in the 800-site AGHQ zero-variance group from 188 to 192 out of 200. The moderate-variance group stayed at 185 out of 200.

| Sites | True variance | AGHQ covered of 200 | Laplace covered of 200 | AGHQ zero exclusions | Laplace zero exclusions |
|---:|---:|---:|---:|---:|---:|
| 200 | 0 | 193 | 182 | n/a | n/a |
| 200 | 0.0144 | 190 | 181 | 13/200 | 14/195 |
| 200 | 0.1225 | 193 | 190 | 26/200 | 31/197 |
| 800 | 0 | 192 | 180 | n/a | n/a |
| 800 | 0.0144 | 197 | 189 | 7/200 | 12/197 |
| 800 | 0.1225 | 185 | 182 | 101/200 | 127/200 |

## Direct-integration audit

All 12 targeted direct-integration checks passed. Each group contributed its first panel and its first panel where both methods returned usable intervals but differed in coverage or zero inclusion. The largest discrepancy at a positive endpoint was 1.3e-06 variance units and the largest LR discrepancy at those endpoints was 2.5e-05. The audit checks the AGHQ profile numerically on the selected panels. It excludes Laplace-only interval failures.

Fisher, Melissa and Rose independently reviewed the complete panel results and agreed that the coverage criterion rules out a `confint()` proposal. The findings apply to one unique variance in this rank-one Poisson design.
## Closeout

Temporary study scripts used the current profile function and pinned objectives. The results apply to one trait's unique variance. The initial smoke pass exposed redundant profile evaluations, four timeouts and a package-library path error. The revised driver batched the grid, checked endpoint refits from cold starts and resolved a Laplace floor instability with two stable floors. Curie checked boundary membership and forced failure with synthetic objectives. Fisher checked numerical agreement and paired coverage. Melissa and Rose independently reviewed the gate decision, and Rose reproduced the audit selection.

The [check log](../check-log.d/2026-12-22-aghq-poisson-interval-study.md) and this report are the repository evidence files. The validation register remains partial. Roadmap, package functions, likelihood, formula grammar, examples and pkgdown are outside this study. GitHub reads verified rank PRs R #2158 and Julia #2079. The separate generalized AGHQ work carries its own evidence.
