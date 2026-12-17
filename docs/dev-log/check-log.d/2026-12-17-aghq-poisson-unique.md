# Rank-one Poisson nested AGHQ

AGHQ-POIS-01 is partial. For a complete Poisson log-link panel with
one observation per site and trait, the conditional predictor is
`X beta + offset + lambda[j] z[i] + sd[j] u[i,j]`. The shared score
and all trait-specific scores are independent standard normals.
Conditional on the shared score, each trait has its own scalar
integral. Nested quadrature evaluates those integrals before
integrating over the shared score.

An explicit node count admits this point estimator for one ordinary
rank-one latent block with free diagonal variances, at least three
traits, unit weights, and unconstrained coefficients. It uses
L-BFGS-B with a small positive SD floor for the TMB log-SD
parameterisation. TMB supplies the conditional joint mode and report
at the quadrature estimates. The stored marginal likelihood comes
from the nested objective. Standard errors and intervals are
unavailable for this route.

The focused tests use direct integration over the original normal
variables at the fitted parameters, at strictly positive unique SDs,
and at the loadings-only limit. The previous negative test now checks
rank-two Poisson with free unique variances. The expanded simulation
used 12 fresh matched datasets per site count with three and five
traits. It informed this narrow implementation and does not validate
inference for other designs.

## Checks on Totoro

Installed the changed R sources over the unchanged v0.9.3 compiled
source with `R CMD INSTALL --library=lib package`. The package's source
and compiled template were identical between v0.9.3 and base
`eb50de80b` before this change. Ran the focused tests with
`NOT_CRAN=true` and `testthat::test_file()` against the installed package.
The separate fixed-coordinate 25-node check agreed with direct
integration to (1.5 \\times 10^{-14}) in panel log likelihood.

For the 55-site fixture, the 15-node package fit gave log likelihood
−268.842627034. Independent optimisation using 101-point fixed
Gauss–Legendre integration gave −268.842627027 when checked with 121
points on a wider domain. The largest loading difference was
0.00000105, and the largest unique variance difference was 0.00000061.
Both fitted the second unique variance effectively at zero.

Ran `git diff --check`, parsed the updated help with `tools::parse_Rd()`,
and ran `pkgdown::check_pkgdown()`. The stale-scope scan used
`rg -n 'AGHQ.*loadings.only|AGHQ.*unique = FALSE'` on the control help,
README, and Bernoulli tutorial. Full package CI is separate from these
focused checks.
