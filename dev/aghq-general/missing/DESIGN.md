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
  enough: 180 of the 1,941 patterns with 11 or more pairs fail, all with exactly 11.
  (Corrected: an earlier count of 184 came from a loose numerical tolerance.)
- Passing this check does not make the answer unique. With six traits and 11 pairs, 45
  patterns have two solutions. In one exact example both match every observed
  covariance and variance, yet a missing covariance is -6 in one and -3 in the other
  (`identification/recheck.py`).
- Two partners per trait is necessary but not sufficient.

Check before fitting (`.aghq_nested_pattern`):

1. Refuse when a trait was recorded together with fewer than two others, and name every
   such trait.
2. Refuse when the derivative matrix has rank below 2p - 1 at fixed random loadings, and
   list the pairs never seen together.
3. Caution when the solution is not certified unique, when the factors rest on pairs with
   fewer than 10 shared sites, or when some traits are essential: if their loadings are near
   zero, the rest cannot be estimated. With five traits every trait is essential, on a
   complete panel too, so nothing is said.

Few shared sites give a caution and not a refusal, because complete panels have no minimum
number of sites either. An independent check compared the rank and uniqueness steps with
exact arithmetic for every pattern of five and six traits, and found no wrong answer.

None of this promises that the data are informative enough.

## Tests

1. Agreement with an independent grid for value and slopes, with fixed effects and an
   offset. This one is essential: most others share code with the engine.
2. The value stored in a missing cell makes no difference.
3. A deleted row and a missing response give the same fit.
4. A complete panel gives exactly the present result.
5. An empty site adds zero.
6. Patterns that cannot be estimated are refused, with a message naming the trait.

## Validation study

The rules are in `PLAN.md`, fixed on 22 December before any study data were made.
