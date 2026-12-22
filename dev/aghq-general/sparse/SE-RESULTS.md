# Can the AGHQ fits have standard errors?

**Yes for means, and for variances of traits whose unique variance is above
zero. For correlations, only when the data are not too sparse. This is a
prototype outside the package; `confint()` and `summary()` are unchanged.**

`se-prototype.R` took the 2,400 saved AGHQ fits of the sparse-data comparison
and computed standard errors from the curvature of the AGHQ log-likelihood. It
rebuilt each dataset and first checked that it reproduced the fitted
log-likelihood (largest gap 2e-5). Every fit gave standard errors. They took
about 7 minutes on 28 cores for all fits.

## 95% intervals: how often they held the true value

| Quantity | All settings pooled | Lowest setting | Highest setting |
|---|---|---|---|
| Trait means (link scale) | 94.8% | 93.8% | 96.3% |
| Total trait variances (log scale) | 95.1% | 94.2% | 96.8% |
| Correlations (Fisher z) | 92.8% | **77.6%** | 96.9% |

The low values for correlations come from the sparsest settings: 2 trials with
modest variances (77.6%), counts of 0.3 with modest variances (81.4%), 2 trials
with three traits (90.9%) and 4 trials with modest variances (91.4%).

**Variances.** When a trait's unique variance was estimated as zero, its
interval held the truth 91.3% of the time, against 95.6% for other traits. In
the four settings where zeros were rare (cells 4, 6, 11 and 12) it was 47 of 64,
or 73%, from too few intervals to say more.

**Correlations: two separate problems.**

1. If the unique variances of two traits are both estimated as zero, a model
   with one shared factor makes their correlation exactly 1 or -1, and the
   standard error means nothing. These were most (747 of 799) of the estimates
   beyond 0.99. Such estimates were 2.2% of all correlations; their intervals
   held the truth 9% of the time, and they made up 28% of all misses.
2. In the two sparsest settings the intervals also failed without any zero
   variance: 82% (cell 1) and 86% (cell 5) for pairs with both variances above
   zero. There the correlations were estimated too low, by about 0.15 on
   average. Dropping the estimates beyond 0.99 leaves these settings at 89.6%
   and 92.4%. The cause is not established.

How many of the two unique variances are at zero decides the first problem
(`check/se-zeros.R`, all 2,400 fits):

| Unique variances at zero in the pair | One shared factor | Two shared factors |
|---|---|---|
| none | 94.0% of 22,719 | 95.4% of 6,574 |
| one | 96.3% of 4,453 | 96.4% of 1,671 |
| both | 0.1% of 728 | 96.8% of 155 |

So only pairs with both at zero under one shared factor need to be refused.

These splits were made after seeing the results. An earlier version of this
note gave the first problem as the whole cause; a reviewer showed that it is
not.

## Outside check of the arithmetic, 22 December

A reviewer rebuilt the calculation on four small panels (binomial and Poisson,
one and two factors) with a separate integral. The standard errors agreed to
0.013% or better, and the true values and pooled coverages above were
reproduced. A second reviewer rejected two of the first one's claims, including
that one zero variance is enough to break an interval; the table above agrees
with the second reviewer.

Two limits were confirmed. In a parametric bootstrap (120 and 50 refits on two
binomial panels), standard errors for means and variances matched the spread of
the refits, but intervals for strong correlations were lopsided and the Wald
interval missed that. The rule that treats a unique SD below 0.01 as zero has
not been tested for SDs just above it. The prototype also skips a failed fit
without counting it; none failed here. Three factors were not tested.

## What I would build next, if approved

1. Standard errors for means, loadings-based variances and correlations from
   the same curvature.
2. No interval, with a plain reason, for a correlation when both unique
   variances are at zero and there is one shared factor, which forces it to 1 or
   -1. This does not repair the second problem, so correlations
   in very sparse data would still need a profile or bootstrap interval, or a
   warning.
3. A count of every fit that gives no standard error, never a silent skip.
4. A new study with different true values before any claim of coverage. It would
   run on Totoro or DRAC, timed first.

## Limits

Unique variances at zero were held fixed there, so the intervals ignore that
uncertainty. One true parameter set per setting. Rank-one Poisson belongs to
the interval study in the other lane; its settings are included here only
because the fits existed. In the sparsest settings the intervals are so wide
that they say little: the median width for a correlation was 0.95 in cell 1.

## Where the full table is

The table of every estimate and standard error (`main/se.csv`, 64,501 lines, 6.5 MB) is not
kept on `main`. It is in commit `730a1477c` of the branch `claude/general-aghq-design-1221`, and
`se-prototype.R` makes it again. `check/se-zeros.R` needs it.
