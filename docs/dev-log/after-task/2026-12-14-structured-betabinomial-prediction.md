## 1. Goal

Compare latent ranks for two covariance sources by holding out whole
groups of complete beta-binomial logit responses with varying trial counts.

## 2. Implemented

The R and Julia structured selectors use the observed success and trial
counts for each cell. They estimate a precision per trait on each
training fold, then score the held group jointly at those estimates.
Each group belongs to one fold. Each training set needs two or more
groups and both successes and failures in each trait. The selector
retains the diagnostic for a failed required fold and withholds the
winner. The fitting shortcuts return the same selection and refit.

## 3a. Decisions and Rejected Alternatives

The held score is the combined Laplace log likelihood minus the training
Laplace log likelihood, each with its own conditional mode at the same
training estimates. This retains dependence across held responses.
Individual response curvature can be negative, so the final assembled
conditional Hessian uses signed contributions and must be positive definite.
For the fixed correlated control, flooring negative curvature shifts
the joint Laplace likelihood by 0.05419.

## 4. Files Touched

The changes cover both structured selectors, focused tests and rank
tutorials. The paired development record contains the fixed controls,
candidate and fold scores, training estimates and shortcut replays.

## 5. Checks Run

R `89299e077` and Julia `65eb46ee2` each scored four rank pairs across
four whole-group folds. Both selected (0,2) and refit on 400 cells with
29 free parameters. The selected negative log scores were 1032.5427464
in R and 1032.5429212 in Julia. The R structured selector regressions
passed with two existing opt-in heavy skips. Julia passed 346 focused
assertions. Both installed packages replayed the matched Gaussian and
grouped-binomial tutorials, including their fitting shortcuts.

## 6. Tests of the Tests

Both shortcuts reproduced their package's explicit candidate grid,
fold scores and refit. Independently changing held successes or held
denominators changed the held score and preserved the fitted training
parameters, including precision. The R checks retain failed fold rows
for insufficient groups, absent training outcomes and data-dependent
count transformations that change when the held rows are removed.

## 7a. Issue Ledger

The check log records the source and gate evidence. The paired support
matrix records the tested response and source combinations.

## 8. Consistency Audit

The independent R calculation reproduced the held scores at all 32
native training estimates within `2.28e-12`. Julia reproduced the held
scores at all 16 R training estimates within `1.09e-12`. The largest
difference between Laplace and quadrature across the 12 small fixed
cases was 0.01118 log-score units. In a fresh review, Astra 6.3 High used
finite products for the beta-binomial likelihood and solved the latent
modes in predictor coordinates. It reproduced the 32 native held scores
within `2.17e-12` and the 12 quadrature controls within `8.04e-14` on the
log scale. It also checked success and trial pairing in all 4,800 saved
R training cells.

## 9. What Did Not Go Smoothly

An initial R check script had a parse error after exporting its direct
grid. The corrected script exited successfully at the pinned R source
and reproduced the candidate, fold, fitted-point and refit tables byte
for byte. The archived grid log is from the corrected run.

## 10. Known Residuals

The held score is a Laplace approximation. Separate optimization changed
individual fold scores by up to 0.001572 log-score units on this example.
That gap occurred in fold 1 for the nonwinning pair (0,1).

## 11. Team Learning

Successes and denominators need separate held-data perturbations.
Changing successes alone would leave a trial-count leak undetected.

Memory receipt: the operating contract and rank-selection ledger
supplied the evidence, ownership and compute boundaries.
Golden Set: outside the scope of this numerical checkpoint.

## 12. Cross-Product Coverage

The checks apply to complete grouped beta-binomial logit responses on
the tested replicated two-source model. This checkpoint does NOT cover
masked responses, other links, rank recovery or predictive calibration.
