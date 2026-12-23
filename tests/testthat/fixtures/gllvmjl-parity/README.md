# gllvmTMB <-> GLLVModels.jl parity fixtures

Reference values for `tests/testthat/test-gllvmjl-parity-fixtures.R`. The
test refits each table with gllvmTMB and compares quantities that do not
depend on the rotation of the latent axes.

- `data-<family>.csv`: long-format responses (`site`, `trait`, `y`); p = 5
  traits, n = 100 sites, simulated from a rank-2 latent model by `gen-data.R`.
- `reference.csv`: GLLVModels.jl values, one row per number (`case`,
  `quantity`, `i`, `j`, `value`). Quantities: `loglik`; `LL` =
  Lambda Lambda^T; and, for Gaussian only, `Sigma` = Lambda Lambda^T +
  sigma_eps^2 I.
- `reference-meta.csv`: per case, the GLLVModels.jl route, its `converged`
  flag and log-likelihood.
- `gen-reference.jl`: writes the two reference files. It refuses to run
  unless the GLLVModels.jl checkout is clean and at the pinned commit.

Pinned GLLVModels.jl commit: `aed938e1f377a2f584848c5dd100f10f1782b00d`
(version 0.3.0, Julia 1.12.6). Generated 2026-10-31.

The model on both sides is `y ~ 0 + trait + latent(0 + trait | site, d = K,
unique = FALSE)` for K = 1, 2, fitted by Laplace. On the Julia side, five
families go through `bridge_fit` (the contract behind `engine = "julia"`);
Tweedie has no bridge route at the pin and is fitted with `fit_gllvm(...,
disp_group = :species, power_group = :species)`, which matches gllvmTMB's
per-trait dispersion and per-trait power.

To regenerate: run `Rscript gen-data.R`, then `julia --project=<env>
gen-reference.jl <GLLVModels.jl checkout>` from this directory, and update the
pin here and in the test file if it moves.

## Second set: covariates, a random site effect, an offset, K = 3

Reference values for `tests/testthat/test-gllvmjl-parity-extra.R`, same pinned
commit and same approach (the test refits the stored tables with gllvmTMB; Julia
is not needed to run it).

- `data-<group>-<family>.csv`: long-format tables written by `gen-data-extra.R`
  with the covariate or offset column alongside `site`, `trait`, `y`.
  - `xcov-*` (p = 5, n = 100): site-level covariates `x1`, `x2`, one coefficient
    each shared by all traits; gaussian, poisson, nbinom2, binomial, zip.
  - `rowre-*` (p = 5, n = 150): one random intercept per site shared by all
    traits, SD 0.7; poisson, binomial.
  - `offset-*` (p = 5, n = 100): a log-exposure `off` that varies by site and
    trait; poisson, nbinom2.
  - `k3-*` (p = 6, n = 150): rank-3 data; gaussian, poisson.
- `reference-extra.csv`, `reference-extra-meta.csv`: GLLVModels.jl values in the
  same layout as the first set, plus `gamma` (covariate coefficients, `i` =
  covariate), `beta` (trait intercepts, `i` = trait) and `sigma_row` (SD of the
  random site effect).
- `gen-reference-extra.jl`: writes the two reference files. Same pin check as
  `gen-reference.jl`.

gllvmTMB side: `y ~ 0 + trait + x1 + x2 + latent(...)`, `y ~ 0 + trait +
(1 | site) + latent(...)` and `y ~ 0 + trait + offset(off) + latent(...)`, each
with `latent(0 + trait | site, d = K, unique = FALSE)`. Julia side: `bridge_fit`
with `X` (xcov, k3), `fit_row_random_gllvm` (rowre), and `fit_poisson_gllvm` /
`fit_nb_gllvm_grouped(group = 1:p)` with `offset =` (offset). `bridge_fit` wires
an offset for Gaussian only, and gllvmTMB refuses a Gaussian offset, so the offset
cases use the native count fitters. For Gaussian the covariate route takes the
full mean structure, so `X` holds the five trait dummies and then `x1`, `x2`.

Not compared, because the two packages do not fit the same model: Gaussian offset
(gllvmTMB refuses it); a random site effect for Gaussian and NB2 (GLLVModels.jl
has one shared dispersion under a row effect); Tweedie with covariates (no route
at the pin); ZIP with covariates (see the skips in the test: GLLVModels.jl lets the
covariates act on the zero part too).

To regenerate: `Rscript gen-data-extra.R`, then `julia --project=<env>
gen-reference-extra.jl <GLLVModels.jl checkout>`. Generated 2026-11-01.

## Third set: extractor twins on a two-level Gaussian fit

Reference values for `tests/testthat/test-gllvmjl-parity-extractors.R`. Same
approach (the test refits the stored table with gllvmTMB; Julia is not needed to
run it), but a newer pin: GLLVModels.jl `dc132ec95c90a1172dda90e2f7ba25c885698898`
(Julia 1.12.6), because `extract_ICC_site`, `extract_residual_split`,
`extract_residual_cor` and `getResidualCor` were not exported at `aed938e`.

- `data-twolevel-gaussian.csv`: 50 units x 4 replicate observations, 4 traits
  (`unit`, `obs`, `trait`, `y`), written by `gen-data-extractors.R` (rank 1 plus a
  trait-specific diagonal at both tiers).
- `reference-extractors.csv` / `reference-extractors-meta.csv`: written by
  `gen-reference-extractors.jl` from `fit_twolevel_gaussian(Y, unit; K_B = 1,
  K_W = 1)`: `extract_ICC_site`, `extract_repeatability`, `extract_residual_split`
  (`sigma2_d`, `sigma2_e`, `sigma2_total`), and `extract_residual_cor` /
  `getResidualCor` at `level = :unit` and `:unit_obs`; `communality_B` /
  `communality_W`; `correlation_B` / `correlation_W`; and `repeatability_wald_ci`
  (95 percent logit-Wald; estimate, lower, upper, SE on the logit scale), which the
  R side reads from `extract_repeatability(method = "wald")` (R does not report the
  logit SE, so that column is only checked to be finite and positive in the
  fixture test); and `extract_Sigma(part = :total / :shared / :unique)` at both
  levels (R: `extract_Sigma(fit, level, part)`).

gllvmTMB side: `latent(0 + trait | unit, d = 1, unique = TRUE) + latent(0 + trait |
obs, d = 1, unique = TRUE)` with `unit = "unit"`, `unit_obs = "obs"`. Bands: 1e-4 on
logLik and on every extractor value (observed R-Julia differences are a few 1e-6).
A single-level `fit_gllvm(K = 1)` fit has a rank-1 residual correlation of +-1
everywhere, which pins nothing, so the extractors are checked on the two-level
fit. Not covered: non-Gaussian `sigma2_d` (the Julia two-level fit is Gaussian
only) and `extract_ICC_site` for a single-level `GllvmFit` with `K_W > 0` (the
tier split is not identified there, see the Julia docstring).

To regenerate: `Rscript gen-data-extractors.R`, then `julia --project=<env>
gen-reference-extractors.jl <GLLVModels.jl checkout>`. Generated 2026-12-06.

## Communality with the link-implicit residual (non-Gaussian)

Reference values for `tests/testthat/test-gllvmjl-parity-communality-link.R`.
The test refits the existing `data-poisson.csv` (K = 1, 2) and
`data-binomial.csv` (K = 1) tables with `latent(0 + trait | site, d = K,
unique = FALSE)` and compares `extract_communality(fit, level = "unit")`
(default `link_residual = "auto"`) with GLLVModels.jl `communality(fit, Y)`
after `fit_gllvm(Y; family = Poisson() / Binomial(), K = K)`. Both define
c2_t = (Lambda Lambda^T)_tt / ((Lambda Lambda^T)_tt + v_t), with v_t = pi^2/3
for the logit binomial and log(1 + 1/mu_t) for the Poisson.

- `reference-communality-link.csv`: `case`, `quantity`, `i`, `j`, `value`.
  Quantities: `loglik`; per trait (`j` = 0) `communality` and `link_residual`
  (Julia `link_residual(fit, Y)`); and 5 x 5 `Sigma_total` (Julia
  `sigma_y_site(fit, Y)` = Lambda Lambda^T + diag(link residual), R
  `extract_Sigma(part = "total")$Sigma`) and `correlation` (Julia
  `correlation(fit, Y)`, R `extract_Sigma()$R` and `extract_correlations()`).
- `reference-communality-link-meta.csv`: per case, the GLLVModels.jl fit type,
  its `converged` flag and log-likelihood.
- `gen-reference-communality-link.jl`: writes both files; refuses to run unless
  the GLLVModels.jl checkout is clean and at the pinned commit.

Pinned GLLVModels.jl commit: `dc132ec95c90a1172dda90e2f7ba25c885698898`
(Julia 1.12.6). Generated 2026-12-07 on Totoro. Binomial K = 2 and nbinom2 are
left out (see the test file header).

The test also refits `gamma_K1` (Gamma with a log link) and `beta_K1` (Beta
with a logit link) from `data-cl-gamma.csv` and `data-cl-beta.csv`. Both tables
are written in long format (`site`, `trait`, `y`) by
`gen-data-communality-link.R` and fitted with `K = 1` and `unique = FALSE`.
The pinned Julia commit has no fit-level `communality(fit, Y)` or
`link_residual(fit, Y)` methods for `GammaGroupedFit` or `BetaGroupedFit`, so
`gen-reference-communality-link.jl` assembles the references from the public
scalar `link_residual(family, link, mu_t, dispersion_t)` and the fitted `Lambda`.
Only these two cases have `dispersion` rows in `reference-communality-link.csv`:
one per trait (`j = 0`), storing Gamma shape or Beta precision for comparison
with R's `fit$report$phi_gamma` or `fit$report$phi_beta`, respectively.
`gen-data-communality-link.R` uses the GLLVModels.jl scorecard recipe and seeds
(`gamma` seed 142, `beta` seed 141; GLLVModels.jl #1649).

The test also refits `ordinal_probit_K1`, `ordinal_logit_K1` and `student_K1`
from `data-cl-ordinal_probit.csv`, `data-cl-ordinal_logit.csv` and
`data-cl-student.csv` (same generator; scorecard seeds 151, 152 and 144,
n = 200). Julia fits are `fit_ordinal_gllvm_pertrait(Y; K = 1, link)` (native
`communality`, `link_residual`, `sigma_y_site`, `correlation`) and
`fit_gllvm(Y; family = StudentTFamily(4.0), K = 1, disp_group = :species)`,
matching R `ordinal_probit()`, `ordinal_logit()` (with the scorecard's
tightened `nlminb` setting) and `student(df = 4)`. `StudentTFit` has
`link_residual(fit, Y)` but no `communality` / `sigma_y_site` / `correlation`
method at the pinned commit, so its rows are assembled from
`link_residual(fit, Y)` and the fitted `Lambda`. The Student-t `dispersion`
rows hold the per-trait scale, compared with R's `fit$report$sigma_student`.
