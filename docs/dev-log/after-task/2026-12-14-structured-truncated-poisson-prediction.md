## 1. Goal

Compare two covariance ranks by scoring whole-group holdouts for
complete positive counts with a zero-truncated Poisson family and log link.

## 2. Implemented

Both selectors fit each training fold using its positive counts. They
retain scores and failure messages for each attempted rank and fold.
Each training set needs two or more groups and at least one count
above one per trait. A failed required fold withholds the winner.

## 3a. Decisions and Rejected Alternatives

The link models the untruncated Poisson rate. Each likelihood term
conditions on a positive count. The joint held score subtracts the
training Laplace log likelihood from the joint training and held
likelihood. Both terms use the same training parameters and solve
their own conditional mode. Near zero rate, the log mass and score
are evaluated relative to the unit-count limit.

## 4. Files Touched

The package changes cover the structured selectors, focused tests
and rank-selection reader pages. The paired coevolution development
record contains the fixed points, training parameters, holdouts,
refits and shortcut checks.

## 5. Checks Run

R `06baede93` passed 710 focused assertions with three heavy legacy
skips. Julia `8d60d9965` passed 489 focused assertions. Both scored
four rank pairs across four whole-group folds and refit ranks (0,2)
on 400 cells with 24 free parameters. Each fold used 300 training
cells and 100 held cells. The selected negative log scores were
695.1881883 in R and 695.1881843 in Julia. Each shortcut reproduced
its full candidate comparison and fitted parameters.
The ordinary Poisson comparison and the Gaussian and grouped-binomial
reader examples also passed through the fitting shortcuts.

## 6. Tests of the Tests

Changing held counts preserved the training inputs and optimizer
parameters and changed the score in each package. When a training
trait contains only ones, the selector records a failed fold and
withholds the comparison winner. At fixed parameters the R test
detects substitution of the ordinary Poisson likelihood. The
correlated reference also distinguishes a joint held mass from a sum
of separate held masses.

## 7a. Issue Ledger

The development check log records the source revision and scope.

## 8. Consistency Audit

The independent predictor-space reference and Julia evaluator
reproduced the held scores at 16 frozen R training points within
`1.82e-12`. On the twelve small quadrature cases, the largest
observed Laplace approximation error was 0.0206473. At the unit-count
limit the paired fixed-point score was about `-1.9875e-9`, with a
quadrature reference of about `-2.0760e-9`.
Astra 6.3 High independently recomputed the twelve reference points
and all 16 saved native points with a positive-count recurrence.
The largest held-score difference from that calculation was
`1.94e-12`. Independent integration also verified the correlated
joint and separate masses.

## 9. What Did Not Go Smoothly

The first R control used two traits with a requested covariance rank
that exceeded the available free coordinates. The corrected control
uses three traits and reaches the intended fold and response checks.
The ordinary Poisson benchmark also needed its qualified Julia family
constructor after its command-line driver was extended.

## 10. Known Residuals

Separately optimized fold scores differed by up to 0.370153 on the
fixture. The two packages qualified the complete comparison and
selected the same ranks. The held score remains a Laplace
approximation. Julia rejects modal rates below `1e-12` and linear
predictors outside `[-30,30]`. R uses a different extreme-rate check.
The shared small-rate case used rates around `1e-9`.

## 11. Team Learning

A trait can contain counts above one in the full data and reach the
unit-count limit in a particular training split. Check that condition
after defining each training fold.

Memory receipt: the operating contract and the rank-selection
log supplied the fixed model, ownership and compute limits.
Golden Set: outside this numerical checkpoint's scope.

## 12. Cross-Product Coverage

The comparison covers complete positive zero-truncated Poisson log
responses with replicate measurements assigned to whole-group folds.
It does NOT cover masked observations, zero-inflated counts, rank
recovery or predictive calibration.
