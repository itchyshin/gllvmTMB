# Unique variance profiles for rank-one Poisson AGHQ

AGHQ-POIS-01 remains partial. The diagnostic holds one trait's unique
variance fixed, evaluates the original nested Poisson AGHQ objective,
and refits the remaining parameters. It includes exact zero and the
fitted variance, and retains failed optimisations as rows with missing
likelihood values. A constrained optimum more than 1e-6 below the
unrestricted negative log-likelihood is labelled for review.

The Totoro comparison uses the first matched 200-site, five-trait
panels from the rank-one stress test, with true focal variances of
zero, 0.0144, and 0.1225. Package results use 15 adaptive nodes per
integral. The independent reference fits at 101 fixed Gauss-Legendre
nodes and rechecks the objective at 121 nodes on a wider domain.
The same grid and replicate IDs are used throughout.

Checks include `R CMD INSTALL`, the focused
`test-aghq-poisson-unique.R` test, the public diagnostic on all three
panels, `pkgdown::check_pkgdown()`, the capability-ledger generator
in `--check` mode, and the error-message count. The wording check uses
`rg -n 'aghq_psi_profile|AGHQ-POIS-01'` across the source, help, NEWS,
pkgdown index, and validation register. Confidence interval
calibration and broader Poisson designs are outside this study.

The installed diagnostic produced 35 successful profile rows, including
33 rows on the shared comparison grid. The largest difference from the
direct profile was 1.46 × 10⁻⁷ negative log-likelihood units. The increase
at zero was 0.02233 for the zero-truth panel and 0.04355 for the weak
panel. The moderate-truth panel fitted at the zero boundary. The
focused test passed 21 expectations, including argument errors and
checks that the original fit and its TMB report state remain intact.
