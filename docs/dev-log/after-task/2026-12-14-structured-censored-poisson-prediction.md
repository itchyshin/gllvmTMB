## 1. Goal

Compare four rank pairs for two covariance components by scoring
whole-group holdouts for complete right-censored Poisson responses
with a log link.

## 2. Implemented

The selectors fit each training fold with its exact counts and
right-censoring limits. Each training set needs at least two groups.
Each training trait needs an exact count and a positive count or limit.
The comparison retains all required fold rows and withholds the
winner when one or more folds fail.

## 3a. Decisions and Rejected Alternatives

An exact observation contributes the Poisson count mass, including
at zero. A right-censored observation contributes the probability of
a count at or above the limit. The held log score is the joint
Laplace log likelihood minus the training Laplace log likelihood,
both evaluated at the training parameters with their own conditional
modes. Each training fit must agree with the score's reconstruction
of its likelihood. Phylogenetic rank zero retains trait-specific
variances.

## 4. Files Touched

The changes cover the structured selectors, focused tests and
rank-selection tutorials. The paired development record contains the shared drivers, saved
training estimates, holdouts, refits and shortcut checks.

## 5. Checks Run

R `483162358` passed 587 focused and 140 public and legacy assertions
with two legacy opt-in skips. Julia `8e5a5b741` passed 375 focused
assertions. Each package
scored four rank pairs across four folds and selected ranks (1,1).
Each fold used 300 training cells and 100 held cells. The refits used
400 cells and 25 free parameters. The selected negative log scores
were 791.4793109 in R and 791.4793144 in Julia. Each shortcut
reproduced the explicit grid and fitted parameters. The Julia
ordinary Poisson comparison and shortcut replay passed. Both packages
replayed the Gaussian and grouped-binomial tutorial examples through
the explicit selector and the fitting shortcut.

## 6. Tests of the Tests

Changes to held exact counts and held censor limits changed both
packages' scores and preserved their training inputs and fitted
parameters. An all-censored training trait fails the affected fold.
The R all-censored control records all 16 failures and withholds
the winner. The Julia focused suite also checks this behavior.
The fixed-point control distinguishes a joint held mass from a sum of
separate held masses in the presence of correlated random effects.

## 7a. Issue Ledger

The package check log records the source and local gate. The paired
support matrix records the verified response and source combinations.

## 8. Consistency Audit

The independent predictor-space calculation reproduced the scores at
all 32 saved training fits within `1.46e-11`. Julia evaluated the 16
R training points and agreed with the native held scores within
`1.47e-11`. The R and Julia evaluators matched the independent Laplace
calculation on 12 fixed cases within `6.36e-12`. The biggest difference
from 112-node Gaussian quadrature at those small points was 0.051623.
Astra 6.3 High independently reproduced all 32 native points using a
Poisson-tail recurrence and combined the replicate derivatives in
group coordinates. The largest held-score discrepancy from that
calculation was `1.44e-11`. Its separate numerical integration of the
12 small points reproduced joint held log probabilities within
`9.33e-13`.

## 9. What Did Not Go Smoothly

R's long-form diagonal phylogenetic keyword initially rejected the
trait term before it reached the native fitter. The censored
selector constructs that native diagonal term directly. The rare-tail
reference needed 88 and 112 quadrature nodes to pass the convergence
check.

## 10. Known Residuals

Separately optimized fold scores differed by up to 1.846711 log-score
units. Both comparisons chose the same ranks on this fixture. The
held score is a Laplace approximation. Its accuracy for more extreme
censoring and other covariance structures still needs evidence.

## 11. Team Learning

A censoring indication and the recorded count must travel together
into a training fold. Checking the count, limit, trait and group
against the fitted rows catches an accidental change to that pairing.

Memory receipt: the operating contract and rank-selection ledger
supplied the compute, evidence and scope boundaries.
Golden Set: outside the scope of this numerical checkpoint.

## 12. Cross-Product Coverage

The comparison covers complete replicated right-censored Poisson
responses assigned to whole-group folds. It does NOT cover masked
prediction, other censoring mechanisms, rank recovery or predictive
calibration.
