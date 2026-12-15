## 1. Goal

Compare four rank pairs for two covariance components by holding
out whole groups of complete Beta responses with a logit link.

## 2. Implemented

The structured selectors support full rank grids for complete Beta
responses between `1e-12` and `1 - 1e-12`, inclusive. They estimate a precision
per trait on each training fold. Each group belongs to one fold
and each training set needs at least two groups. A missing required
score leaves its diagnostic in the grid and withholds the winner.

## 3a. Decisions and Rejected Alternatives

The Beta likelihood uses a logit mean and trait-specific precision.
The two shape parameters are the precision times the mean and
the precision times one minus that mean. The joint held score
subtracts the training Laplace log likelihood from the combined
Laplace log likelihood at the same training estimates. Each term
uses its own conditional mode. The observed response curvature
can be negative. The final joint conditional Hessian uses signed
contributions and must be positive definite.

## 4. Files Touched

The changes cover the structured selectors, focused tests and
rank-selection tutorials. The paired development record contains the shared drivers, saved
training estimates, holdouts, refits and shortcut checks.

## 5. Checks Run

R `67e7f251e` and Julia `f89f57a6d` both scored four rank pairs
across four whole-group folds and selected (0,2). Each refit used
400 observations and 29 parameters. Their selected negative log
scores were -240.4478775 and -240.4529824. The R structured-selector
suite passed with two existing opt-in heavy skips. Julia passed
354 focused assertions. The R optimized build reproduced the
four grid and refit tables byte for byte. The two packages also
replayed the Gaussian and grouped-binomial tutorial examples
through their selectors and fitting shortcuts.

## 6. Tests of the Tests

Both shortcut replays reproduced the candidate table, fold
scores and selected fit. Changing held responses moved the
held score and preserved the training responses, precisions and
fitted parameters. The R control with too few training groups
kept all eight failed rows and withheld the winner. The Julia
focused checks cover the response endpoints, split groups and
retained failures. In a correlated fixed case, flooring negative
cell curvature changes the joint Laplace likelihood by 0.09575.

## 7a. Issue Ledger

The local check log records the source and gate evidence. The paired
support matrix records tested response and source combinations.

## 8. Consistency Audit

Twelve fixed score comparisons matched the independent
calculation within `8e-12`. The largest observed difference
between Laplace and numerical quadrature on those small examples
was 0.01827. The independent calculation reproduced the held
scores at all 32 saved training fits within `1.75e-11`. Julia
matched the 16 held scores at R's training estimates within
`2.18e-11`. Astra 6.3 High independently solved the modes in
trait predictors and reproduced all 32 fitted-point held scores
within `1.74e-11`. Independent one-factor quadrature reproduced
the 12 joint and separate integral references within `3.49e-13`
on the log scale.

## 9. What Did Not Go Smoothly

The first Julia grid qualified 11 of 16 combinations. Cold
backtracking and Wolfe restarts recovered four. The remaining
fit qualified on a targeted replay after Beta prediction
reused the rounding-scale covariance factorization already used
by other families. This factorization handles computed
roundoff at a variance boundary without adding observation
variance. The ordinary outer gradient cutoff remained `1e-6`.
The final full rerun also changed the score for a previously
eligible combination by 2.0029 log-score units.
The debug R build reached the tutorial time limit. The optimized
build used the same native source and passed the tutorial replay.

## 10. Known Residuals

The held score is a Laplace approximation. Separately optimized
fold scores differed by up to 13.7570 log-score units on the
fixture. That difference was in fold 1 for the nonwinning pair
(0,1). The training log likelihoods there were about 169.3430
in R and 168.2691 in Julia. The score needs separate checks for
other kernels, designs and boundary-inflated responses.

## 11. Team Learning

Retaining the signed response weights and checking the assembled
conditional Hessian lets the likelihood use the observed
curvature even when some individual responses contribute negative
weights.

Memory receipt: the operating contract and rank-selection ledger
supplied the evidence, ownership and compute boundaries.
Golden Set: outside the scope of this numerical checkpoint.

## 12. Cross-Product Coverage

The comparison covers complete interior Beta logit responses
on the tested replicated two-source model. It does NOT cover
masked Beta prediction, rank recovery or predictive calibration.
