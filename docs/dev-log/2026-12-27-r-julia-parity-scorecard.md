# R and Julia scorecard for Poisson site effects and hurdle counts

The Poisson cases in [GLLVModels.jl scorecard #1649](https://github.com/itchyshin/GLLVModels.jl/pull/1649)
have native R fits. The comparisons below use the stored Julia point estimates
from `dc132ec95` and a fresh R build of `217a2e6b`. They cover the named
fixtures with Laplace integration. They say nothing about interval coverage.

| Scorecard row | Julia call | Native R mapping | Result | R logLik | Julia logLik |
| --- | --- | --- | --- | ---: | ---: |
| `jonly_row_effects`, fixed | `fit_roweffect_gllvm(Y; family=Poisson(), K=1)` | Treatment-coded site contrasts | PASS | -468.093565004 | -468.093565002 |
| `jonly_row_effects`, random | `fit_row_random_gllvm(Y; family=Poisson(), K=1)` | One shared normal intercept per site | PASS | -518.304565529 | -518.304565522 |
| `jonly_hurdle`, Poisson | `fit_hurdle_poisson_gllvm(Y; K=1)` | Bernoulli plus zero-truncated Poisson | PASS | -831.373774718 | -831.373774717 |
| `jonly_hurdle`, negative binomial | `fit_hurdle_nb_gllvm(Y; K=1)` | Dispersion and curvature differ | KNOWN_GAP | -899.702529168 | -901.607372284 |

The NB values come from [#2063](https://github.com/itchyshin/gllvmTMB/issues/2063)
at R revision `c6a2bced7`. Only the Poisson comparisons were rerun.
The [regression suite](../../tests/testthat/test-w39-issues-2059-2063-1933-parity.R)
uses `gllvmTMB()` with `trait = "trait"` and `unit = "site"`.
Julia's matrix has traits in rows and sites in columns.

## Site effects [#2059](https://github.com/itchyshin/gllvmTMB/issues/2059)

Both models use the same complete six-trait, 24-site counts and `poisson()`.
A site effect adds the same amount to every trait's log mean at that site.

```r
# Fixed
value ~ 0 + trait + site + latent(0 + trait | site, d = 1, unique = FALSE)
# Random
value ~ 0 + trait + (1 | site) + latent(0 + trait | site, d = 1, unique = FALSE)
```

For Julia's fixed `ρ`, prepend zero for `s01` to the 23 coefficients
`sites02` through `sites24` from `coef(fixed)` or `tidy(fixed)`.
For `row_effects(random, Y)`, take the 24 fitted modes from
`env$parList(par = env$last.par.best)$u_re_int` where
`env <- random$tmb_obj$env`. Julia's `σ_row` corresponds to
`exp(random$report$log_sigma_re_int)`. The largest absolute site differences
were 0.00000506 (fixed) and 0.00000215 (random), rounded up.

The 52 fixed comparisons comprise logLik, six trait intercepts, 24 site
effects and 21 upper-triangle entries of the shared latent covariance.
The random fit adds the site SD. The original scorecard allows an
absolute log-likelihood difference of 10⁻⁶(1 + m), where m is the larger
absolute value in a pair. The new suite also checks a 0.0001 absolute
bound on these two fits. For other quantities the bound is 0.0001m plus
0.0001 when m < 0.05, or 0.000001 otherwise.

Compare `extract_Sigma(fit, level = "unit",
part = "shared")$Sigma` with ΛΛᵀ. Keep the random intercept variance separate.

## Hurdle counts [#2063](https://github.com/itchyshin/gllvmTMB/issues/2063)

Fit `present ~ 0 + trait` with `binomial()` on all 384 cells, where
`present = as.integer(y > 0)`. Keep the four sites with only zeros.
For the positive counts, drop unused site levels and fit
`y ~ 0 + trait + latent(0 + trait | site, d = 1, unique = FALSE)`
with `truncated_poisson()` and `gllvmTMBcontrol(laplace_auto_refit = FALSE)`.

Only the positive component has a latent factor. The joint log likelihood
therefore splits into two terms, −248.852647375 + (−582.521127343) =
−831.373774718. Match the four logit intercepts to `occurrence`, the four
log-mean intercepts to `count` and the ten shared covariance entries to
`LL` in the [Julia reference](../../tests/testthat/fixtures/gllvmjl-parity/reference-hurdle-poisson.csv).
The absolute log-likelihood tolerance is 0.0001.

For hurdle NB, Julia at `dc132ec95` shares
one NB2 size across traits. R's `truncated_nbinom2()` estimates four.
Julia uses expected information for the Laplace log determinant even with
`hessian = :observed`. TMB uses observed curvature. With size tied at the
Julia estimates, switching curvature alone changed logLik by 0.19545 in
#2063. Matching size alone would leave that discrepancy.

## Replicated Gaussian diagnostic [#1933](https://github.com/itchyshin/gllvmTMB/issues/1933)

In this R fixture the 96 deterministic observations have unit
differences between successive trait intercepts. They have no generating
AR1 correlation or spatial range. The fit recovered the trait differences,
and its negative log likelihood agreed with the dense covariance calculation
to within 2 × 10⁻⁶.

On Totoro, `check_gllvmTMB()` passed the optimizer and gradient checks
with φ = 0.89684 and κ = 750.82. The practical range √8/κ was 0.00377,
well below the closest distinct locations (0.14142 apart). The issue
reported κ near 2268. Comparing range with spacing detects the same problem
in both runs. Convergence gives no evidence that these locations resolve
the fitted range. The test adds no warning to the package.
