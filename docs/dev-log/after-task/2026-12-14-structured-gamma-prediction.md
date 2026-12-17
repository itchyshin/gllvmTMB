## 1. Goal

Compare phylogenetic and nonphylogenetic covariance ranks for complete
Gamma log responses using whole-group holdouts.

## 2. Implemented

Both selectors estimate one shape per trait using the training
observations for each fold. Both evaluate the held block at the
training fit, retain failed folds, and check the selected full-data
refit. The implementations use the original response scale.

## 3a. Decisions and Rejected Alternatives

Subtract the training Laplace log likelihood from the joint training
and held likelihood at the same intercepts, covariance parameters and
shapes. Solve a separate conditional mode for each term. Use the observed
Gamma curvature, shape times observed response over fitted mean. Julia
uses damped Newton steps for that conditional mode and bounded
optimizer restarts using only the training data.

## 4. Files Touched

R uses `R/select-lv-structured.R` and updates `R/select-lv.R`,
`man/select_lv.Rd` and the structured selector tests. Julia uses
`src/structured_rank_selection.jl`, `src/poisson_rank_sources.jl` and
the Gamma and Beta selector tests. Both rank tutorials describe Gamma
holdouts. The paired coevolution development record contains the
training parameters and point, fold and shortcut checks.

## 5. Checks Run

R `4fcfe8d9` passed 667 focused assertions with three heavy legacy
skips. Julia `ee64d5cdf` passed 348 focused assertions. Each fold used
300 training cells and 100 held cells. Both packages scored four rank pairs across four folds. Both refit
ranks (1,1) on 400 cells with 30 free parameters. The negative total
held log scores were 585.3886810 in R and 585.3886946 in Julia. The
fitting shortcuts reproduced their full comparisons and selected fits.
The reader replay exercised the existing Gaussian and grouped-binomial
examples and their shortcuts.

## 6. Tests of the Tests

In both packages, changing held responses changes their score and
preserves the training estimates, including estimated shapes. The
small correlated control separates a joint held density from a sum of
marginal held densities. Replacing observed curvature with Fisher
curvature changes a native score by about 0.536. The R test suite also
checks that a full-data shape failure withholds the selected fit after
the folds score.

## 7a. Issue Ledger

The development check log records the source revision and scope.

## 8. Consistency Audit

Astra 6.3 High independently reconstructed the predictor-space modes,
observed curvatures and held scores. At all 16 native R training
estimates, the independently calculated held scores agreed with the
R scores within `2.4e-12` and the Julia scores within `2.3e-12`.
Direct integration of a correlated fixed-point example gave a joint
held score of about −4.68743. The observed-curvature Laplace
approximation there was −4.69122.

## 9. What Did Not Go Smoothly

Julia's first two grids scored 13 and 15 comparisons and withheld a
winner. The observed-mode solver recovered two fits. A cold
derivative-based restart got the remaining training gradient below
`1e-6`. Its joint predictive covariance then failed strict Cholesky
because an eigenvalue rounded to `-6.25e-15`. The fixed-point
evaluator uses the existing rounding-scale semidefinite
factorization and rejects material indefiniteness. The independent
calculation reproduced this held score within `2.0e-12`.
The earlier Beta and Gamma test callbacks also had an outdated
signature. Both now use the production callback signature.

## 10. Known Residuals

Both selectors use an approximate held density. They assess
convergence with their package-specific diagnostics. The largest R and Julia score difference after separate fold
optimization was 0.072202. The small reference cases differed from
direct quadrature by at most 0.008308.

Julia's six Gamma information-criterion candidates still qualify.
The new conditional mode and optimization path improved the (1,1)
log likelihood by about 0.116. Observed-cell BIC therefore chooses
(1,1) by 0.112 in Julia. R's observed-cell BIC favors (0,2).
Both packages favor (1,1) by AIC and group BIC.

## 11. Team Learning

The observed and Fisher curvatures yield different held scores even
when the training estimates are identical. Keep the frozen-point
comparison separate from independently optimized folds.

Memory receipt: the canonical operating contract and prior Gamma
fixture determined the ownership, compute limits and baseline.
Golden Set: outside this numerical checkpoint's scope.

## 12. Cross-Product Coverage

This check covers complete positive Gamma log responses on a replicated
two-source model with whole-group folds. It does NOT cover masked Gamma
responses, other Gamma links, predictive calibration or rank recovery.
