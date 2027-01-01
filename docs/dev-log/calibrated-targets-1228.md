# Experimental calibrated covariance targets

The private Gaussian test-inversion entry point now accepts structured
variance, repeatability and structured pairwise correlation. The ordinary
confidence interval entry points retain their defaults. The new option takes a
complete response matrix, a supplied covariance kernel, known observation
variances and two supplied latent ranks.

For structured covariance P and independent covariance Q, the targets are
P[j,j], P[j,j] / (P[j,j] + Q[j,j]), and P[j,k] / sqrt(P[j,j] P[k,k]).
Q includes known observation noise. If the kernel diagonal is one,
repeatability uses the marginal variance of a single response at a unit.

The constrained optimizer splits a focal variance between a loading
and its diagonal term. To constrain repeatability, it links the two
marginal variances while respecting the known noise floor. A positive
noise floor makes repeatability one infeasible. A zero total leaves the
ratio undefined. For correlation, the first loading axis determines the
covariance and a second axis, when available, can carry residual loading
variance. At structured rank one and correlation zero, the optimizer
fits both possible loading-zero constraints. If either fitted structured
variance is zero, the correlation remains undefined.

The exact constraint specifies each null. Numerical optimization still
qualifies the fit. The fitted-null bootstrap and finite grid give a
numerical confidence set candidate. Larger variances beyond the grid
remain untested, and failed or undefined candidate fits stay visible.
Empirical interval coverage, interval width and coverage after rank
selection await separate validation.

The package tests exercise exact endpoints, undefined ratios, and
analytic gradients against finite differences. The private cross-language
validation checks covariance-based likelihoods and compares candidate
decisions on shared response panels. See the calibrated-target Unlazy
ledger in the local validation lane for the commands and recorded inputs.
