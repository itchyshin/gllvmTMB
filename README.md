# gllvmTMB

<!-- badges: start -->
[![R-CMD-check](https://github.com/itchyshin/gllvmTMB/actions/workflows/R-CMD-check.yaml/badge.svg)](https://github.com/itchyshin/gllvmTMB/actions/workflows/R-CMD-check.yaml)
[![pkgdown](https://github.com/itchyshin/gllvmTMB/actions/workflows/pkgdown.yaml/badge.svg)](https://github.com/itchyshin/gllvmTMB/actions/workflows/pkgdown.yaml)
[![Lifecycle: experimental](https://img.shields.io/badge/lifecycle-experimental-orange.svg)](https://lifecycle.r-lib.org/articles/stages.html#experimental)
<!-- badges: end -->

## Find shared patterns across many responses

**GLLVM** means **generalized linear latent-variable model**. A GLLVM analyses
several responses together and uses a small number of unobserved shared
patterns, called latent variables, to describe how those responses vary together.
The word *generalized* means the model can use response distributions suited
to different data, such as continuous measurements, counts, or presence and
absence. The supported choices and their limits are in
[Response families](https://itchyshin.github.io/gllvmTMB/articles/response-families.html).

`gllvmTMB` is an R package for data in which each site, individual, species, or
study has several measurements: body traits, species counts or occurrences,
behaviours, clinical outcomes, or similar data. It helps answer questions such
as:

- Which traits vary together across individuals?
- Which species tend to occur together after accounting for measured conditions?
- How much variation is shared, and how much is specific to each response?

Latent variables describe patterns of association. They do not, by themselves,
show that one trait, species, or treatment causes another to change.

> [!WARNING]
> **Experimental software.** Start with a documented example, check the fitted
> model, and read [Current limitations and
> boundaries](https://itchyshin.github.io/gllvmTMB/articles/current-limits.html)
> before reporting a result. A model that converges is not, by itself, evidence
> that every extension is reliable.
> Broad package-wide interval coverage is not yet confirmed. A handful of
> standardized-loading interval calculations have been checked for one Gaussian
> model, in a few fixed sample-size and rank combinations, and for one fixed simulated dataset with known true values.
> They are only for fits that converge cleanly. They do not carry over to other
> sample sizes, ranks, models, or datasets. Total-variance penalty profiles
> remain approximate; agreement with the exact answer has not been confirmed.

`gllvmTMB` uses **Template Model Builder (TMB)** to fit models by default.
`GLLVModels.jl` is an optional Julia companion. The experimental
`engine = "julia"` option fits a supported subset of models from R; it does
not provide every R/TMB feature. See the
[Julia setup reference](https://itchyshin.github.io/gllvmTMB/reference/gllvm_julia_setup.html)
and the Julia-engine entry in
[Current limitations and boundaries](https://itchyshin.github.io/gllvmTMB/articles/current-limits.html).
Julia is not required to install or use the default R workflow.

## Start with your scientific question

| If you want to... | Read this |
|---|---|
| learn from a first continuous-trait model | [Get started with gllvmTMB](https://itchyshin.github.io/gllvmTMB/articles/gllvmTMB.html) |
| model community counts at sites | [Response families](https://itchyshin.github.io/gllvmTMB/articles/response-families.html), then [choose the matching example](https://itchyshin.github.io/gllvmTMB/articles/) |
| model presence or absence of many species | [Joint species distribution models](https://itchyshin.github.io/gllvmTMB/articles/joint-sdm.html) |
| model traits measured repeatedly through time | [Temporal covariance](https://itchyshin.github.io/gllvmTMB/articles/temporal-ar1.html) |
| check whether a fitted model is interpretable | [Can I trust this fit?](https://itchyshin.github.io/gllvmTMB/articles/fit-diagnostics.html) |
| apply priors to selected coefficients, loadings, the Gaussian residual SD, or a named kernel's unique SD | [Prior table](https://itchyshin.github.io/gllvmTMB/articles/generalized-prior-table.html) |
| compare primary optimisers for a variational approximation (VA) fit | [Compare VA optimisers](#compare-va-optimisers) |
| choose another guide | [Browse all articles](https://itchyshin.github.io/gllvmTMB/articles/) |

The first tutorials focus on continuous responses and explain how to interpret
shared and response-specific variation. For random slopes, temporal dependence,
phylogeny, spatial structure, or another response family, start with the linked
guide and use its stated boundary rather than extending a simple example by
analogy.

The comparison with PCA or NMDS, the likelihood, and technical terms such as
loadings and communality are explained after the first example. They are useful
for interpreting a fitted model, not prerequisites for deciding whether this is
the right question for your data.

## Compare VA optimisers

For an experimental variational approximation (VA) fit, set the primary
optimiser in `gllvmTMBcontrol()` and pass that control object to your usual
`gllvmTMB()` call. These controls compare `nlminb` with BFGS while turning off
the secondary polishing sequence:

```r
library(gllvmTMB)

ctrl_nlminb <- gllvmTMBcontrol(
  integration = "va", optimizer = "nlminb",
  optArgs = list(control = list(iter.max = 2000L, eval.max = 4000L)),
  va_polish = FALSE
)
ctrl_bfgs <- gllvmTMBcontrol(
  integration = "va", optimizer = "optim",
  optArgs = list(method = "BFGS", control = list(maxit = 2000L)),
  va_polish = FALSE
)
```

Pass each control object to the same model call and reset `set.seed()` before
each fit to use the same four seeded starts. The iteration limits above are
native to each optimiser, so they do not represent equal computational effort.
BFGS uses a dense inverse-Hessian approximation and is best reserved for
modest models. See [`gllvmTMBcontrol()`](https://itchyshin.github.io/gllvmTMB/reference/gllvmTMBcontrol.html)
for a complete comparison example and the returned start-level diagnostics.
VA remains experimental; these settings do not establish that either optimiser
will converge or recover the best solution for a particular model.

## What the model does

The teaching example uses one ordinary Gaussian `latent()` model. It splits
the trait covariance matrix into shared axes plus trait-specific variance:

```math
\boldsymbol{\Sigma} = \boldsymbol{\Lambda}\boldsymbol{\Lambda}^{\mathsf{T}} + \boldsymbol{\Psi}, \qquad \boldsymbol{\Psi} = \mathrm{diag}(\psi_1,\ldots,\psi_T).
```

In words: total trait covariance = shared multivariate structure +
response-specific variation. Read the equation from left to right:

| Model piece | R syntax | What it means |
|---|---|---|
| `Sigma` | `extract_Sigma_table(fit, level = "unit")` | The total covariance among traits, one report-ready row per entry. This is usually the first report-ready target. |
| `Lambda` | `latent(..., d = K)` | The loading matrix: one row per trait and one column per latent axis. Its raw entries are rotation-dependent, so start interpretation from `Sigma`, correlations, or communality. |
| `Lambda Lambda^T` | `extract_Sigma(fit, part = "shared")` | Shared axes: traits that rise and fall together across units. |
| `Psi` | ordinary `latent(...)` by default | Trait-specific variance left over after the shared axes. Each diagonal entry is one `psi_t`. |

Use `latent(...)` for this decomposed model, and `indep(...)` for a
standalone diagonal baseline.

Most readers will start from a wide data frame: one row per unit, one
column per trait. Use that shape directly with the `traits(...)` formula
marker. If your data are already stacked long, use the same `gllvmTMB()`
entry point with `value ~ ...`, `trait =`, and `unit =`. Internally, both
paths reach the same stacked-trait model.

## What "stacked-trait" Means

The user-facing data shape can be wide or long. The model itself is
stacked-trait: internally, every fit sees one row per `(unit, trait)`
observation. Five traits on 100 individuals become 500 model rows. The
wide `traits(...)` interface does that stacking for you; the long
interface lets you supply the stacked table yourself.

## Install

Install the released version from CRAN (currently 0.7.1):

```r
install.packages("gllvmTMB")
```

To try development changes before a release, install from GitHub with `pak`:

```r
install.packages("pak")
pak::pak("itchyshin/gllvmTMB")
```

Then load the package and run a small smoke test:

```r
library(gllvmTMB)

set.seed(1)
n_ind <- 30
n_rep <- 3
individual <- factor(rep(seq_len(n_ind), each = n_rep))

z <- rnorm(n_ind)[individual]
u <- matrix(rnorm(n_ind * 3, sd = 0.35), n_ind, 3)[individual, ]

df_wide <- data.frame(
  individual = individual,
  visit = rep(seq_len(n_rep), times = n_ind),
  bill_length = 0.8 * z + u[, 1] + rnorm(n_ind * n_rep, sd = 0.5),
  body_mass = 0.5 * z + u[, 2] + rnorm(n_ind * n_rep, sd = 0.5),
  wing_length = -0.3 * z + u[, 3] + rnorm(n_ind * n_rep, sd = 0.5)
)

fit <- gllvmTMB(
  traits(bill_length, body_mass, wing_length) ~ 1 +
    latent(1 | individual, d = 1),
  data = df_wide,
  unit = "individual"
)

fit
extract_communality(fit, level = "unit")
extract_Sigma_table(fit, level = "unit")
# Complete symmetric correlation table, including the diagonal:
extract_correlations(fit, tier = "unit", entries = "all")
# Symmetric heatmap:
plot_correlations(fit, tier = "unit", style = "heatmap")
```

Numeric pair indices must be whole numbers. Matrix plots accept identical
mirrored rows and reject conflicting values or intervals for the same pair.
Native Laplace/AGHQ `bootstrap_Sigma()` refits retain ridge, integration, optimiser and REML
settings while skipping the unused standard-error calculation in refits.

In an interactive session the first ordinary `latent()` fit prints a
one-time warning that `latent()` includes per-trait Psi by default; that
note is expected, not a failed fit.
The printed `Covstructs:` line uses internal names: `latent_unit` is your
`latent()` term and `indep_unit` is the automatic per-row Gaussian residual
structure the stacked model adds even when you did not type `indep()`.
If the print method mentions `gllvmTMB_diagnose()`, use `check_gllvmTMB()`
for the same health checklist taught in [Get started with
gllvmTMB](https://itchyshin.github.io/gllvmTMB/articles/gllvmTMB.html).

You need R 4.1.0 or newer and a working compiler toolchain because
TMB models are compiled during installation. If installation fails
while compiling C++, install the usual R build tools for your
platform: Rtools on Windows, Xcode Command Line Tools on macOS,
or the R development toolchain on Linux.

On Linux, installation also builds a spatial stack even if you never fit
a spatial model: `gllvmTMB` imports `fmesher`, which imports `sf`, which
needs `s2` and `units`. Building those from source needs system libraries
(GDAL, GEOS, PROJ, SQLite, udunits2, and abseil plus cmake for `s2`), and
installing them usually needs administrator rights. On Debian or Ubuntu:

```sh
sudo apt-get install libgdal-dev gdal-bin libgeos-dev libproj-dev \
  libsqlite3-dev libudunits2-dev libabsl-dev cmake
```

Without administrator rights (for example on a cluster), install binary
builds of `sf` and `fmesher` first, for example from
[Posit Package Manager](https://packagemanager.posit.co) or
[r-universe](https://r-universe.dev), then install `gllvmTMB`.
If the failure names `s2`, `sf`, `units` or `fmesher`, the problem is
this spatial stack, not the TMB toolchain.

## Data shapes: wide or long, one entry point

One entry point handles both shapes. Start with wide data if that is
what you have on disk; use long data when your workflow already stores
one response per row.

- **Wide data frame** -- one row per unit, one column per trait. The
  `traits(...)` LHS marker names the response columns and the RHS uses
  compact wide shorthand (no `trait =` argument needed -- the LHS *is*
  the trait spec):
  ```r
  gllvmTMB(traits(t1, t2, t3) ~ 1 + latent(1 | unit, d = 2),
           data = df_wide, unit = "unit")
  ```
- **Long data frame** -- one row per `(unit, trait)` observation, one
  `value` column for the response:
  ```r
  gllvmTMB(value ~ 0 + trait + latent(0 + trait | unit, d = 2),
           data = df_long, trait = "trait", unit = "unit")
  ```

Predictors go into the formula in either form. Both paths reach the same
stacked-trait model and produce the same fit (identical log-likelihood and
estimates). The [Get started](https://itchyshin.github.io/gllvmTMB/articles/gllvmTMB.html)
vignette shows the runnable wide/long equivalence.

When the response-column factor has another name, such as `analysis_word`,
use that name in the fixed effects and set `trait = "analysis_word"`.
Use the same name in both places: `0 + analysis_word` and
`latent(0 + analysis_word | unit, ...)`. If the data column is named `trait`,
use `0 + trait` and `latent(0 + trait | unit, ...)` with `trait = "trait"`.
The historical placeholder `trait` inside `latent()` remains accepted when
a different response-column name is selected, including with `lv = ~ predictor`.

For `latent(..., lv = ~ predictor)`, `summary(fit)` reports the predictor's
latent-axis coefficients and trait-scale effects. Axis coefficients depend
on axis orientation; trait-scale effects are the basis for comparisons.
For unstable binomial fits with ordinary between-unit latent loadings, try
an explicit sensitivity fit with
`control = gllvmTMBcontrol(loading_ridge = 2)`. This puts a zero-mean normal
prior with standard deviation 2 on the free ordinary between-unit loadings; smaller
positive values shrink more, and `Inf` disables the penalty. Ordinary
Laplace fits remain unpenalised by default, equivalent to `loading_ridge = Inf`.
A 24,000-fit native-Laplace comparison found modest recovery benefits from
`2`, but no overall Hessian or interval-coverage improvement. Use it as an
explicit sensitivity choice when ordinary unit-tier loadings become extreme
or unstable, and compare covariance and effect estimates as well as fit health.
See [when to try a loading ridge](https://itchyshin.github.io/gllvmTMB/articles/fit-diagnostics.html#loading-ridge-sensitivity)
for the measured recovery and coverage trade-offs. Ridged fits are penalised
estimates, so ordinary AIC, BIC, and likelihood-ratio comparisons do not
apply. With retained penalised-Hessian metadata, their LV uncertainty is a
local posterior approximation conditional on the chosen ridge scale,
including delta-method propagation for trait effects. It does not establish
repeated-sampling coverage: `std.error` holds an approximate posterior SD,
and bounds are normal-approximation credible bounds. Older fits without
that metadata withhold LV uncertainty.
For a factor in `lv = ~ group`, default treatment contrasts compare levels
with the reference level, selected using `relevel()` before fitting.
Use this form rather than `lv = ~ 0 + group`, whose full indicator coding
violates the no-LV-intercept contract.
`ordiplot(fit)` also supports a single latent axis. See
[Explaining latent ecological axes](https://itchyshin.github.io/gllvmTMB/articles/explaining-latent-ecological-axes.html)
for interpretation, uncertainty limits, and a complete CSV-to-fit example
with 35 articles, 22 words, and `Fox_Nativeness` as the LV predictor.

Missing response cells are allowed. In a wide `traits(...)` data frame,
an `NA` trait value can be treated as an unobserved unit-trait cell; in
long data, an `NA` in the response column is treated the same way. The
other observed traits for that unit stay in the likelihood, and
`predict_missing()` reconstructs masked response cells when
`missing = miss_control(response = "include")` is used. Missing predictors
default to fail-loud, but one explicitly modelled `mi()` predictor is
supported through `missing = miss_control(predictor = "model")` and
`impute = list(...)` for the covered native-Laplace Gaussian, grouped,
phylogenetic, binary, ordered, and unordered fixed-effect routes. VA refuses
modelled `mi()` predictors. **Do not treat parser support as an NB2 reliability
claim:** the frozen NB2 latent missing-response cell produced catastrophic
dispersion failures that ordinary fit diagnostics often missed; that route is
not recommended for dependable inference. Ordinary missing
grouping variables, offsets, weights, or design-matrix values still error
because the model cannot build that row.

## Current support boundary

The canonical reader-facing boundary is
[Current limitations and boundaries](https://itchyshin.github.io/gllvmTMB/articles/current-limits.html).
Read it before choosing a family, covariance source, estimator, or interval
method. In brief:

- start from an ordinary native-Laplace model and inspect fit health;
- interpret rotation-invariant `Sigma`, correlations, and communality before
  raw loading columns;
- treat structured sources, slopes, alternative integration engines, and most
  non-Gaussian combinations as experimental or partial unless their guide names
  the evidence regime;
- do not infer interval calibration from the availability of Wald, bootstrap,
  or profile bounds.

Intervals cost more than the fit. For fixed effects and direct scalar
parameters handled by the main `confint()` route, `method = "profile"` is the
default where supported. Profiling refits the model many times and can take
far longer than the original fit. Other targets have their own defaults:
loading and communality intervals use Wald methods, correlations (`rho`) use
Fisher-z intervals, and some covariance targets use a parametric bootstrap
when a direct profile is not available. Check the returned `method` column and
the target-specific help. Start with a Wald interval when its assumptions suit
the target, then profile or bootstrap only the quantities you plan to report.

`gllvmTMB` is for stacked-trait multivariate models. Use `glmmTMB` for a
single-response GLMM, `sdmTMB` for a single-response spatial model, and
`drmTMB` for one- or two-response distributional regression.

## Citation and acknowledgements

If you use gllvmTMB, please cite the package and its TMB engine.
Run `citation("gllvmTMB")` for formatted entries:

- **gllvmTMB**: Nakagawa S (2026). *gllvmTMB: Generalised Linear
  Latent Variable Models.* Use the version reported by `citation("gllvmTMB")`.
  <https://itchyshin.github.io/gllvmTMB/>
- **TMB engine**: Kristensen K, Nielsen A, Berg CW, Skaug H,
  Bell BM (2016). *TMB: Automatic Differentiation and Laplace
  Approximation.* Journal of Statistical Software, 70(5), 1-21.
  <https://doi.org/10.18637/jss.v070.i05>
The current spatial helpers were substantially rewritten in gllvmTMB against
the published SPDE/GMRF construction and public `fmesher` API after an earlier
implementation derived from the GPL-3 `sdmTMB` helpers. We retain sdmTMB
attribution in `inst/COPYRIGHTS`; the current implementation is covered by
focused tests, while the broader spatial family remains partial. TMB
itself is a runtime dependency rather than included code. Most of the
gllvmTMB C++ engine in `src/gllvmTMB.cpp` is original package code written
against the TMB API; `inst/COPYRIGHTS` separately records the same-author
GPL-3 numerical and missing-predictor code reused from `drmTMB`.
See the [spatial-model guide](https://itchyshin.github.io/gllvmTMB/articles/spatial-models.html#provenance-acknowledgement-and-licensing)
for the public provenance, acknowledgement, and GPL-3 explanation.

## Sister packages

- `drmTMB` fits univariate and bivariate distributional
  regression, including location-scale and bivariate
  residual-correlation models.
- `glmmTMB` fits single-response GLMMs.
- `sdmTMB` fits spatial single-response models; `gllvmTMB` fits
  multivariate stacked-trait spatial models through its own `spatial_*()`
  helper layer.
- `gllvm` (Niku et al. 2019; Korhonen et al. 2025 for `gllvm`
  2.0) is the established multivariate GLLVM / ordination package,
  with variational, extended-variational, and Laplace approximation
  paths plus a matrix-in API; `gllvmTMB` is the TMB-Laplace
  alternative with stacked-trait formula grammar and the three-mode
  covariance-keyword grid plus `common` and `unique` modifiers.
- `MCMCglmm` and `brms` are Bayesian alternatives for multivariate
  phylogenetic / multi-response models; `gllvmTMB` returns ML point
  estimates with profile, Wald, or bootstrap routes where supported. Method
  availability does not establish calibrated interval coverage; follow the
  boundary in the relevant guide before reporting uncertainty.

A full scope comparison and decision matrix lives in
[`docs/design/04-sister-package-scope.md`](https://github.com/itchyshin/gllvmTMB/blob/main/docs/design/04-sister-package-scope.md)
on GitHub.

## Support boundary

Reader-facing support is defined by the current guides linked above. A formula
being accepted by the parser does not guarantee that its covariance parameters
are estimable from a particular data set; check fit health and the boundary in
the relevant guide before interpreting a model.
