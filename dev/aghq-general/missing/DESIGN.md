# Missing trait cells, rank-two Poisson: design

22 December 2026. A proposal. Nothing in the package has changed, and work starts only
after the restart gate is settled.

## Likelihood

For a site with observed traits O, the likelihood is the same integral with the product
taken over O only. An unobserved cell integrates to one, so leaving it out is exact.
This assumes the cells are missing at random given the observed data.

**A missing row is not a zero.** If a species was looked for and not found, the count is
zero and must be in the data. The help text and messages should say this first.

## Scope

Poisson with log link, two factors, free unique variances, no weights, at most one row
per site and trait. A missing response and a deleted row must give the same fit.
Refused as now: binomial with missing cells, other ranks, weights, repeated cells.

## Change

- `.aghq_nested_admission`: apply its checks to observed rows, and drop the
  requirement of one row for every site and trait.
- `.aghq_nested_problem`: build a site by trait 0/1 matrix of observed cells.
- `.aghq_nested_sites`: evaluate unobserved cells at a harmless value (count 0, linear
  predictor 0), then set their log density, slope, curvature and SD slope to zero.
  Unobserved cells must never see the real linear predictor: it can overflow, and one
  bad cell fails the whole evaluation.

A scratch prototype of the last item agreed with an independent 321 by 321 grid to
3e-10 per site (six sites, five traits, 12 of 30 cells missing, one empty site). Its
loading and SD slopes agreed with differences to 8e-9. The full fit was not tried.

## When the model can be estimated

Loadings are learned from pairs of traits seen at the same site. With p traits and two
factors, the pairs must determine 2p - 1 loadings.

- Every trait needs at least two partners, and the matrix of derivatives of the
  covariances of observed pairs must have full rank, 3p - 1 with the variances.
- With five traits, one missing pair is the limit. With six, counting pairs is not
  enough: 184 of the 1,941 patterns with 11 or more pairs fail, all with exactly 11.
- This is a local check at random loadings. It does not rule out several solutions, or
  promise that a given dataset is informative.
- One shared site is not enough information about a pair. The fit should be refused
  below a minimum number of shared sites, set from the pilot.

## Tests

1. Agreement with an independent grid for value and slopes, with fixed effects and an
   offset. This one is essential: most others share code with the engine.
2. The value stored in a missing cell makes no difference.
3. A deleted row and a missing response give the same fit.
4. A complete panel gives exactly the present result.
5. An empty site adds zero.
6. Patterns that cannot be estimated are refused, with a message naming the trait.

## Validation study (rules to be agreed before it runs)

Eight traits, 100 and 300 sites, own loadings for every dataset; complete, 10% and 30%
missing at random, and missingness that depends on an always-observed trait. Every
dataset is fitted complete and with its cells removed, so comparisons are paired.

- Intercepts: the change from the complete fit has mean zero within its Monte Carlo
  error. This is where counting missing cells as zeros would show.
- Covariances: median error within 1.15 times the complete fit's at 10% missing and
  1.5 times at 30%.
- Better optima from 20 random starts, failures and run time, as in the restart retest.
- Reported without a rule: missingness that depends on the unseen count, to show what
  goes wrong, and Laplace on the same data.

About 21 to 40 core-hours, so one to two hours on 30 cores of Totoro. The thresholds
are proposals and need Shinichi's agreement.
