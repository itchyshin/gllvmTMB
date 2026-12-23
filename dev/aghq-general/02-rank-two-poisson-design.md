# Rank-two Poisson with free unique variances: design

Status: design note plus a standalone numerical smoke test. No package code
is changed and nothing here is fitted. The register row AGHQ-POIS-01 is
untouched and stays partial. A new row is proposed only after the checks in
`03-acceptance-ledger.md` pass and Shinichi has seen the results.

## 1. Model

For site `i = 1..n` and trait `j = 1..p`, one observation per cell:

    y_ij | z_i, u_ij ~ Poisson(exp(eta_ij))
    eta_ij = x_ij' beta + offset_ij + lambda_j' z_i + sigma_j u_ij
    z_i ~ N(0, I_2),   u_ij ~ N(0, 1),   all independent

On the log scale the latent covariance is `Sigma = Lambda Lambda' + diag(sigma^2)`.
This is `latent(1 | site, d = 2, unique = TRUE)` with `family = poisson()`.

## 2. Factorisation

Write `a_ij = x_ij' beta + offset_ij` and define the scalar function

    g(eta; y, sigma) = integral Poisson(y | exp(eta + sigma u)) phi(u) du.

Given `z_i`, the unique effects are independent across traits, so

    L_i = integral phi_2(z) prod_j g(a_ij + lambda_j' z; y_ij, sigma_j) dz.

The inner integrals are scalar and the outer integral is over two
dimensions. This is the route C factorisation with the outer dimension
raised from one to two. It holds because there is one observation per cell,
the unique effects have a diagonal covariance, and sites are independent. It
fails as soon as a grouping factor, a second tier, or a structured source
links sites.

## 3. Two facts the algorithm rests on

**The outer integrand has a single peak.** `g(eta)` is the convolution of
`eta -> Poisson(y | exp(eta))`, which is log-concave in `eta`, with a normal
density. A convolution of log-concave functions is log-concave (Prekopa).
So `log g` is concave in `eta`, and

    log phi_2(z) + sum_j log g(a_ij + lambda_j' z)

is strictly concave in `z`. Each site has one mode, Newton's method with
step halving converges, and the curvature `H_i = I + Lambda' diag(w_i) Lambda`
is positive definite, where `w_ij = -d2 log g / d eta2 >= 0`. The smoke test
observed a smallest `w` of 0.19 and never a negative one. The same argument
covers any family whose likelihood is log-concave in the linear predictor
(binomial with the usual links, NB2 and Gamma with the dispersion held
fixed). It does not cover Tweedie, Student or Beta.

**The derivatives of `log g` are posterior moments.** With `mu = exp(eta + sigma u)`
and expectations over the posterior of `u` given `y`:

    d log g / d eta   = E[y - mu]
    d2 log g / d eta2 = Var(mu) - E[mu]
    d log g / d sigma = E[(y - mu) u]

The inner rule already produces the weights for these, so the outer Newton
step and a gradient for the optimiser cost almost nothing extra.

## 4. Algorithm

1. Inner rule, per cell and per outer node: Newton for the mode of
   `y (eta + sigma u) - exp(eta + sigma u) - u^2 / 2`, then a `k_inner`-node
   adaptive Gauss-Hermite rule. At `sigma = 0` this returns the plain Poisson
   term without a special case.
2. Outer mode, per site: damped Newton on `z` using the moments above.
3. Outer rule, per site: a `k_outer^2` tensor rule centred at the mode and
   scaled by the Cholesky factor of `H_i^-1`.
4. Sum the site log-likelihoods.

Cost of one evaluation is `n * k_outer^2 * p * k_inner` Poisson terms plus the
mode searches. Rank three would multiply this by `k_outer`.

## 5. Parameters and identification

- Free parameters: `beta`, `2p - 1` loadings with `lambda_12 = 0` (the
  package's lower-triangular convention), and `p` unique SDs. With five
  traits and intercepts only that is 19.
- The Poisson-lognormal mean and covariance determine `Sigma`, so `Lambda`
  and the unique variances are identified exactly when they are in a
  Gaussian two-factor model. That needs `(p - 2)^2 >= p + 2`, so **at least
  five traits**. Admission should require `p >= 5` (rank one needs three).
- `Lambda` is determined up to the sign of each column. All comparisons use
  `Lambda Lambda'` and `Sigma`, never raw loadings.
- If the second column is zero the model is rank one. The likelihood is
  symmetric under a sign flip of that column, so its gradient is zero there.
  A likelihood-ratio test of rank is not a chi-square problem and is out of
  scope.
- A unique SD at zero is a valid point of the parameter space. The rule
  evaluates there exactly, so optimisation can use the natural scale with a
  lower bound of zero. Only TMB's log-SD report needs a small floor, as in
  the rank-one route.

## 6. Smoke test at fixed parameters

Script: `dev/aghq-general/smoke-rank2-poisson.R` (base R). Logs:
`smoke-rank2-poisson-totoro.log` (R 4.6.1, one thread) and
`smoke-rank2-poisson-mac.log`. Fixture: six sites by five traits, including
an all-zero site and a count of 60. The reference is a fixed Gauss-Legendre
grid over the original normal variables (121 by 121 outer nodes, 201 inner).
It shares no modes, curvatures or Hermite nodes with the nested rule, and
changed by 5.7e-14 when refined to 161 and 301 nodes.

| Check | Result |
|---|---|
| Nested rule minus reference, whole panel, equal node counts 3, 5, 7, 9, 11, 15, 21 | -2.9e-2, 2.7e-4, 2.3e-5, -4.5e-6, 3.1e-8, -5.1e-9, 4.7e-12 |
| Outer 9 with inner 15; outer 15 with inner 9 | -3.6e-8; -4.5e-6 |
| All unique SDs zero, 15 nodes | -5.5e-11 |
| Two of five unique SDs zero, 15 nodes | -5.0e-9 |
| Second loading column zero, against a one-dimensional reference | -5.3e-9 |
| Shipped rank-one objective on the same panel | -5.3e-9 (identical to the new rule) |
| Loadings rotated by 0.7 rad, nodes 5, 9, 15 | -4.4e-6, 1.8e-8, 1.5e-12 |
| One column's sign flipped | 0 to rounding |
| Moment-based gradient minus central differences, nodes 5, 9, 15 (largest gradient entry 48) | 4.8e-3, 2.1e-5, 1.3e-7 |
| One evaluation with gradient, 200 sites by 5 traits, Totoro, one thread | 0.07 s at 9 nodes, 0.24 s at 15 |

What this shows. The factorisation and the rule are correct at fixed
parameters, including both limits and a boundary mix. Error falls by roughly
a factor of ten per two nodes. The inner node count limits accuracy more
than the outer one. The rule is not exactly rotation invariant at low order,
which is expected, and the size of that effect is a direct read of
quadrature error.

What it does not show. Nothing has been optimised. There is no evidence yet
about fitted optima, recovery, boundary frequency, or intervals. The fixture
is one panel.

Two findings to carry into implementation:

- At three and five inner nodes the per-site mode search stalls, because
  the rule's value and its moment-based gradient disagree. The stall cost
  100 Newton passes at five nodes (0.66 s against 0.05 s at nine). Use a
  step-size stopping rule, and treat nine as the floor for this route.
- The moment-based gradient is not the exact derivative of the finite rule.
  At nine nodes it is off by 2e-5 against a gradient of 48. It is good
  enough to drive the optimiser, but convergence must be certified on
  central differences of the objective itself. This is the same issue as
  #1776, answered up front.

## 7. Comparison sequence (in this order)

1. **Fixed-parameter likelihoods** against direct integration on tiny
   panels. Done for one fixture; extend to a set of random fixtures.
2. **Fitted optima** on tiny panels against an independent optimiser of the
   direct integral, started from the same points. Compare log-likelihood and
   `Sigma`.
3. **Limits and boundaries**: data generated at rank one and at zero unique
   variance; count how often estimates sit on a boundary; record flat
   profiles as results.
4. **Node order**: refit at 9, 11 and 15 nodes; report the change in
   log-likelihood and `Sigma`.
5. **Sign and rotation**: refit from sign-flipped and rotated starts; check
   `Lambda Lambda'` agrees before any covariance comparison.
6. **Laplace on matched datasets**, every attempt counted, failures and
   non-convergence included in the denominators.

Steps 2 to 6 involve fitting and belong on Totoro. Estimated time for steps
2 to 5 on tiny panels: under one hour on a few cores, a guess from the
per-evaluation times above and not yet measured for whole fits. Step 6 needs
its own plan and a timed pre-run before any size is chosen.

## 8. Where the code would live

A new file, for example `R/aghq-poisson-nested.R`, generalising the rank-one
objective to rank `d`, plus one branch in the eligibility chain of
`R/fit-multi.R`. Two ownership constraints apply before any of that:

- `R/aghq-poisson-unique.R` and `aghq_psi_profile()` are the subject of the
  Codex interval study. They should not change until that study reports.
- `R/fit-multi.R` is shared by many lanes; the edit is one short branch and
  should land as its own small pull request.

Implementation is therefore not started. It is a change to fitting
behaviour and waits for a go-ahead.

## Added 21 December 2026 (evening): policies the first version left open

**Loading ridge.** The new route is unpenalised, whatever `aghq_ridge` says,
and the fit object says so. The existing ridge is added in R outside the
compiled objective, which made gradient checks read a different function
(issue #1092). If a ridge is added later it goes inside the one objective that
the optimiser, the certificate and `logLik()` all read.

**Several starts.** Every fit uses more than one start and keeps the best
objective. The spread across starts is stored, because a rank-two fit can have
more than one local optimum. Starts are compared at the same node count that
is reported, and never below nine nodes, because a coarse rule can be
exploited by the optimiser.

**Convergence.** The cheap moment gradient drives the optimiser. It never
certifies the answer. The certificate is a central-difference gradient of the
same re-adapted objective at the stopped point. A unique standard deviation at
zero has zero derivative by symmetry, so it is checked by a one-sided change
in the objective.

**Counting floor for identification.** With `p` traits and one row per cell,
the covariance has `p(p + 1)/2` free entries and the model has
`p(d + 1) - d(d - 1)/2` parameters. The smallest usable `p` is therefore:

| Shared rank `d` | Smallest `p` by counting |
|---:|---:|
| 1 | 3 |
| 2 | 5 |
| 3 | 6 |

Counting is necessary and not sufficient. At rank two with five traits, and at
rank three with six, there is little or no slack, so flat directions and
boundary estimates are expected there.
