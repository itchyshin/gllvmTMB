# Where does Laplace fail? Sparse-data comparison

Written 21 Dec 2026, before any run of it. Requested by Shinichi that evening.

**Aim.** Find the data conditions in which nested AGHQ gives materially better
estimates than Laplace, for the default `latent()` with free unique variances.

**Data.** Complete panels, one row per site and trait. Truth is drawn once per
cell and then fixed. "Modest" loadings are 0.35 to 0.8 and unique SDs 0.3 to
0.6; "large" multiplies both by 1.8.

| Cell | Family | Trials or typical count | Variances | Rank | Traits | Sites |
|---|---|---|---|---|---|---|
| 1, 2 | binomial logit | 2 trials | modest, large | 1 | 6 | 200 |
| 3, 4 | binomial logit | 4 trials | modest, large | 1 | 6 | 200 |
| 5, 6 | Poisson | 0.3 | modest, large | 1 | 6 | 200 |
| 7, 8 | Poisson | 1 | modest, large | 1 | 6 | 200 |
| 9 | binomial logit | 2 trials | large | 2 | 8 | 200 |
| 10 | Poisson | 0.3 | large | 2 | 8 | 200 |
| 11 | binomial logit | 2 trials | large | 1 | 6 | 800 |
| 12 | Poisson | 0.3 | large | 1 | 6 | 800 |
| 13 | binomial logit | 20 trials | modest | 1 | 6 | 200 |
| 14 | Poisson | 10 | modest | 1 | 6 | 200 |

Cells 11 and 12 ask whether a Laplace error shrinks with more sites. Cells 13
and 14 are data-rich controls, where the two methods should agree.

**Estimands.** Total trait variance (loadings plus unique, link scale), its
shared and unique parts, and between-trait correlations.

**Methods.** The same datasets go to plain Laplace (`aghq = FALSE`, so no
automatic refit) and to AGHQ with 9 nodes and no loading ridge. Rank-one
Poisson uses the solver already in the package; every other AGHQ cell uses the
new engine. Each AGHQ optimum is re-evaluated at 15 nodes.

**Measures.** Mean and median relative bias in total variance; root mean
square error of correlations; failures, zero unique variances and loadings
above 10, all out of every attempt.

**Rule, fixed now.** In a cell, "AGHQ is materially better" needs either
(a) Laplace mean bias in total variance beyond 10% in size, with AGHQ at least
5 percentage points closer to zero, on the median as well as the mean; or
(b) correlation error at least 10% lower with AGHQ.
In each case the paired difference must exceed two Monte Carlo standard
errors. Otherwise the cell reads "no material difference". A cell in which
more than 5% of AGHQ optima change by over 0.01 log-likelihood at 15 nodes is
reported as "9 nodes not enough" and is not used for the rule.

**Limits.** One truth per cell, two families, no covariates, no one-trial
binary data. This says nothing about intervals.

**Compute.** Totoro, at most 28 single-thread workers, timed first, under
3 hours. Replicates are set by the timing run, at most 200.
