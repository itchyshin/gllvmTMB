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
| 15 | binomial logit | 2 trials | large | 1 | 3 | 200 |
| 16 | Poisson | 0.3 | large | 1 | 3 | 200 |

Cells 11 and 12 ask whether a Laplace error shrinks with more sites. Cells 13
and 14 are data-rich controls, where the two methods should agree; if they do
not, look for a fault before reading any other cell. Cells 15 and 16 use the
fewest traits the model allows, where earlier loadings-only work found Laplace
at its worst.

**Estimands.** Total trait variance (loadings plus unique, link scale), its
shared and unique parts, and between-trait correlations.

**Methods.** The same datasets go to plain Laplace (`aghq = FALSE`, so no
automatic refit) and to AGHQ with 9 or more nodes and no loading ridge. Rank-one
Poisson uses the solver already in the package; every other AGHQ cell uses the
new engine. Each AGHQ optimum is re-evaluated with six more nodes.

**Measures.** Mean and median relative bias in total variance; root mean
square error of correlations; failures, zero unique variances and loadings
above 10, all out of every attempt.

**Rule, fixed now.** In a cell, one method is "materially better" than the other if either
(a) the other's mean bias in total variance is beyond 10% in size, and its own
is at least 5 percentage points closer to zero, on the median as well as the
mean; or (b) its correlation error is lower by at least 10% and by at least
0.01. In each case the paired difference must exceed two Monte Carlo standard
errors. The rule is the same in both directions, and a cell can favour one
method on variance and the other on correlation. Otherwise the cell reads "no
material difference", with the standard error printed so that low power shows.
A cell in which more than 5% of AGHQ optima change by over 0.01
log-likelihood with six more nodes, or cannot be checked, reads "nodes not
enough".
A cell in which fewer than 95% of planned datasets give a fit from both
methods, with AGHQ actually used, reads "not decided: failures".

**Convergence.** The rank-one Poisson solver reports convergence whenever its
optimiser stops normally, while the new engine certifies its gradient. The two
convergence counts are not comparable.

**Amended 21 Dec, 21:25, before any run,** after an outside review: the rule
was one-sided, silently dropped fits that fell back to Laplace, and had no
floor on the correlation gain. Cells 15 and 16 were added.

**Second amendment, 21 Dec, 22:23, after the timing run and before the main run.**
One dataset per cell was timed. The change with six more nodes was 0.004
(cell 6), 0.003 (cell 8), 0.007 (cell 10) and 0.016 (cell 12), close to or over
the 0.01 limit. The limit stays. Cells 6, 8 and 12 now use 15 nodes and cell 10
uses 11; the check compares each cell with six more nodes than it used. The
timing datasets are replicate 1 of each cell and are refitted. Replicates: 150
per cell, about 2.5 hours on 28 cores.

**Limits.** Earlier (July) campaigns had no unique variances, so their numbers
do not carry over. One truth per cell, two families, no covariates, no one-trial
binary data. This says nothing about intervals.

**Compute.** Totoro, at most 28 single-thread workers, timed first, under
3 hours. Replicates are set by the timing run, at most 200.
