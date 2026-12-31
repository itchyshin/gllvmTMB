#' Fit multivariate response models from wide or long data
#'
#' Top-level entry point for models with several responses per site,
#' individual, species, or study. Start from a wide data frame with
#' [traits()] on the formula left-hand side, or from already-stacked long
#' data with one row per `(unit, trait)` observation. Both routes estimate
#' the same trait covariance, pairwise correlations, shared latent axes,
#' and trait-specific variance. The formula syntax also supports fixed
#' effects plus covariance-structure keywords organised by
#' \emph{correlation source} (none / animal / phylo / spatial / kernel /
#' temporal) and
#' three \emph{modes} (independent / dependent / latent). The `common = TRUE`
#' modifier on `*_indep()` gives the one-shared-variance special case:
#'
#' \tabular{llll}{
#'   \strong{source \\ mode} \tab \strong{independent} \tab \strong{dependent} \tab \strong{latent} \cr
#'   \emph{none}    \tab [indep()]         \tab [dep()]         \tab [latent()]         \cr
#'   \emph{animal}  \tab [animal_indep()]  \tab [animal_dep()]  \tab [animal_latent()]  \cr
#'   \emph{phylo}   \tab [phylo_indep()]   \tab [phylo_dep()]   \tab [phylo_latent()]   \cr
#'   \emph{spatial} \tab [spatial_indep()] \tab [spatial_dep()] \tab [spatial_latent()] \cr
#'   \emph{kernel}  \tab [kernel_indep()]  \tab [kernel_dep()]  \tab [kernel_latent()]  \cr
#'   \emph{temporal} \tab [temporal_indep()] \tab [temporal_dep()] \tab [temporal_latent()] \cr
#' }
#'
#' The temporal row is currently a Gaussian identity-link ML/Laplace route:
#' it accepts one ordered `series`--`time` provider, AR1 integer occasions or
#' OU elapsed time, and may coexist with ordinary `unit` and `unit_obs`
#' covariance. Other structured sources, new-data prediction, intervals, and
#' rank above one remain unavailable for temporal fits.
#'
#' The three covariance modes (`indep` / `dep` / `latent`) encode
#' covstruct intent across traits:
#'
#' * `latent` — the **decomposition** mode
#'   \eqn{\boldsymbol\Sigma = \boldsymbol\Lambda \boldsymbol\Lambda^\top + \boldsymbol\Psi}:
#'   a low-rank shared part plus a diagonal \eqn{\boldsymbol\Psi} companion.
#'   Ordinary `latent()` carries \eqn{\boldsymbol\Psi} by default; the
#'   `unique =` argument controls it (`latent(..., unique = FALSE)` for the
#'   loadings-only subset, `*_latent(..., unique = TRUE)` to fold the
#'   \eqn{\boldsymbol\Psi} companion into a source-specific term).
#' * `indep` — the **marginal-only** mode: each trait gets its own
#'   variance, no cross-trait covariance.
#' * `dep` — the **full unstructured** mode: \eqn{\boldsymbol\Sigma}
#'   is free with \eqn{T(T+1)/2} parameters via a Cholesky factor.
#'
#' [meta_V()] (known-V meta-analytic; [meta_known_V()] is a deprecated alias)
#' and the engine-internal `propto()` / `equalto()` covstructs (used by the
#' canonical keywords above; not typically called directly) are not grid modes.
#' See the
#' [formula keyword grid article](https://itchyshin.github.io/gllvmTMB/articles/api-keyword-grid.html)
#' for a one-paragraph tour of each cell.
#'
#' Response-column coefficient helpers are also outside the grid.
#' [column_coef()] fits IID random intercept/slope bases across response
#' columns; [phylo_coef()] fits the same bases with fixed or estimated
#' phylogenetic correlation strength; [animal_coef()] fits them from a pedigree,
#' relationship covariance, or relationship precision with fixed correlation
#' strength; [kernel_coef()] uses one labelled dense kernel with fixed or
#' estimated strength; and [spatial_coef()] uses one labelled response-column
#' mesh with `rho = 1`. All five support Gaussian point models in long and
#' `traits(...)` wide form. Non-Gaussian coefficient models, spatial IID
#' mixtures, and interval inference remain unavailable.
#'
#' The older helpers [slope()], [phylo_slope()], [animal_slope()],
#' [kernel_slope()], and [spatial_slope()] still work. With the response-column
#' factor on the right side, as in `slope(x | trait)`, they fit slopes only, to
#' Gaussian long-format data; there, new code uses the coefficient helpers.
#' With another grouping column on the right side, [phylo_slope()] and
#' [animal_slope()] also take non-Gaussian and `traits(...)` wide data.
#'
#' @param formula A glmmTMB-style formula, e.g.
#'   `value ~ 0 + trait + (0 + trait):env_temp + (0 + trait):env_precip`.
#'   Fixed effects and any of the three-mode grid covstructs above are
#'   supported (plus [slope()], [phylo_slope()], [animal_slope()],
#'   [kernel_slope()], [spatial_slope()], [column_coef()], [phylo_coef()],
#'   [animal_coef()], [kernel_coef()], [spatial_coef()], and
#'   [meta_V()]).
#'
#'   An `offset()` term is supported for **count responses**: `poisson()`,
#'   `nbinom1()`, `nbinom2()`, `truncated_poisson()`, and
#'   `truncated_nbinom2()`, where it is the usual exposure or effort
#'   adjustment. Supply it already on the link scale, e.g.
#'   `offset(log(trap_nights))`. It must be its own additive term; it is not
#'   interacted with `trait`.
#'
#'   There is one exception. In an integrated multi-source model declared with
#'   [isdm_sources()], a nonzero offset is also accepted on the
#'   `binomial(link = "cloglog")` detection arm. There it is a change of
#'   support, not a shift: `cloglog(p) = log(E) + eta` with `E` the known
#'   sampled area or effort, so the detection arm observes the same intensity
#'   as the Poisson arms. A standalone `binomial(link = "cloglog")` fit, and
#'   `binomial(link = "logit")`, `binomial(link = "probit")` and
#'   `gaussian()`, keep the refusal, because there an offset would be a fixed
#'   shift in log-odds, probit or mean.
#'
#'   In long format the offset column carries one value per `(unit, trait)`
#'   row, so it can differ by trait. In wide format, `offset(w)` names one
#'   unit-level column and applies it to every trait, while
#'   `offset(e1, e2, ...)` names one column per trait, in [traits()] order.
#'
#'   A **nonzero** offset on any other trait is an error naming that trait.
#'   Zero is always allowed and does nothing (on the log scale it is a
#'   multiplier of one), which is how a mixed-family model gives an offset to
#'   its count traits and not the rest.
#' @param data A data frame. With an ordinary response LHS such as
#'   `value ~ ...`, `data` is long: one row per `(unit, trait)`
#'   observation, with the trait column named by `trait`. With a
#'   [traits()] LHS, `data` is wide: one row per unit and one column per
#'   response named inside `traits(...)`. Missing response values are
#'   allowed: by default they are dropped before fitting, while
#'   `missing = miss_control(response = "include")` masks them out of the
#'   likelihood and keeps original-row accounting for [predict_missing()].
#'   Ordinary missing predictors, grouping variables, and design-matrix values
#'   still error; explicitly modelled missing predictors use `mi(x)` with
#'   `missing = miss_control(predictor = "model")` and `impute = list(...)`.
#' @param column_data Optional keyed response-column metadata. Its key column
#'   must have the same name as `trait` and exactly match the response columns.
#'   Joined fields are available to fixed effects but cannot be coefficient
#'   bases, grouping columns, or covariance sources. In wide input, key this
#'   table by the synthetic column name `trait` and omit the `trait` argument.
#'   A main effect of such a field needs `0 +`, as in
#'   `traits(...) ~ 0 + pathway`, because trait intercepts already contain it.
#' @param trait Name of the column holding the trait factor (the
#'   "trait" dimension of the unit × trait response matrix). Default
#'   `"trait"`.
#' @param unit Name of the column holding the **between-unit** grouping
#'   factor (the "unit" dimension of the unit × trait response matrix).
#'   Examples: `"site"` for site × species data, `"individual"` for
#'   behavioural-syndrome data, `"species"` for PGLLVM, `"paper"` for
#'   systematic mapping. Required — every dataset has its own natural
#'   sampling-unit column, and [gllvmTMB()] aborts naming `unit = ...` if
#'   it is omitted and `data` has no `"site"` column to fall back to.
#'   Omitting `unit` when `data` has a `"site"` column still works via a
#'   deprecated implicit fallback (a one-time warning); pass
#'   `unit = "site"` explicitly to silence it. The fallback remains for
#'   now; a future release will require `unit`.
#' @param unit_obs Optional. Name of the column holding the **within-unit**
#'   grouping factor — one level per (unit, replicate) cell — used by
#'   `latent(0 + trait | unit_obs, ...)` and
#'   `indep(0 + trait | unit_obs)` for the W-tier covariance.
#'   Default `NULL`, which resolves to `"site_species"` (the conventional
#'   name in joint species distribution modelling; safe for site × species
#'   data). If your data has no such column, omit `unit_obs`; the engine
#'   synthesises it from `unit` × `cluster`. For other domains pass e.g.
#'   `unit_obs = "obs"` for behavioural syndromes. If supplied but no
#'   covariance keyword uses that column, [gllvmTMB()] warns; omit the
#'   argument or use the column in the intended covariance keyword.
#' @param site (deprecated) alias for `unit`. Kept for backward
#'   compatibility. Use `unit = ...` in new code.
#' @param cluster Optional. Name of the column holding the **third
#'   grouping** factor (the "cluster" slot). When the column name matches
#'   the row/column names of `phylo_vcv` (or the tip labels of
#'   `phylo_tree`), this slot also drives the phylogenetic random
#'   effects (`phylo_latent`, `phylo_scalar`, `phylo_indep`,
#'   and the historical non-trait-RHS `phylo_slope` route). The
#'   response-column form `phylo_slope(x | trait, tree = tree)` instead takes
#'   its column axis from the parsed RHS and does not use `cluster`. When the
#'   column does **not** match a phylogenetic
#'   correlation, the slot still functions as a regular crossed/nested
#'   third grouping (e.g. `cluster = "population"` for 3-level
#'   personality data, `cluster = "study"` for multi-study
#'   meta-analysis). An ordinary term on this grouping can only be
#'   `indep()`; [latent()] and [dep()] there stop with an error. Default `NULL`, which resolves to `"species"`. For
#'   datasets with no third grouping the column may be absent from `data`
#'   entirely (with or without passing `cluster`); the engine will
#'   synthesise a placeholder. When `cluster` is omitted and one
#'   `kernel_indep()`, `kernel_dep()`, `kernel_latent()`, `kernel_unique()`,
#'   or `kernel_scalar()` term names a bare grouping column, that column is
#'   used so `K` is checked against it. A named `unit` argument is used even
#'   when it is not written first, as in `kernel_indep(K = K, unit = g)`.
#'   An explicit `cluster` is unchanged,
#'   including the replicated kernel example that passes `cluster = "site"`.
#'   For `phylo_latent()`, `phylo_unique()`, `phylo_scalar()`, `phylo_indep()`,
#'   and `phylo_dep()` with `cluster` omitted, the column on the right of a
#'   bar is used when it is in `data`, as in
#'   `phylo_latent(0 + trait | taxon, tree = tree)` or
#'   `phylo_unique(1 + x | taxon, vcv = V)`. That matches an explicit
#'   `cluster = "taxon"`. `kernel_*()` and `animal_*()` bar forms are slopes
#'   and do not adopt `cluster`.
#'   If supplied but no covariance keyword uses
#'   that column, [gllvmTMB()] warns; omit the argument or use the column in
#'   the intended covariance keyword.
#'
#'   The engine does **not** enforce nesting between `unit_obs`,
#'   `unit`, and `cluster` — crossed and nested designs both fit. Two
#'   canonical patterns:
#'   \itemize{
#'     \item Functional biogeography (crossed): `unit = "site"`,
#'           `unit_obs = "site_species"`, `cluster = "species"`. Sites
#'           and species are crossed; `site_species` indexes the
#'           intersection cell.
#'     \item 3-level personality (strictly nested): `unit =
#'           "individual"`, `unit_obs = "session_id"`,
#'           `cluster = "population"`.
#'   }
#' @param cluster2 Optional name of the column holding a **second
#'   independent grouping** factor (the "cluster2" slot), for fitting two
#'   crossed (or nested) plain diagonal per-trait variance components at
#'   once. Default `NULL` (slot inactive). It is a plain crossed/nested
#'   diagonal grouping only -- it carries no phylogenetic or spatial
#'   correlation (those stay bound to `cluster` / `coords`). A
#'   `indep(0 + trait | <cluster2 col>)` term then fits a per-trait
#'   variance at this second grouping, exactly as `cluster` does at the
#'   third slot.
#'   Example: `cluster = "site"`, `cluster2 = "year"` to fit
#'   a site variance and a year variance simultaneously. As with the
#'   other slots, nesting is not enforced (crossed and nested both fit).
#'   The cluster2 column must be disjoint from the `unit` / `unit_obs` /
#'   `cluster` columns (a diagonal term routes to whichever slot its grouping
#'   column matches).
#' @param species (deprecated) alias for `cluster`. Kept for
#'   backward compatibility. Use `cluster = ...` in new code.
#' @param family A `family` object. The multivariate engine
#'   (formulas with `latent()`, `indep()`, etc.) supports `gaussian()`,
#'   `binomial()` (logit / probit / cloglog), `poisson()` (log link),
#'   [ordinal_probit()] and [ordinal_logit()] (the gllvmTMB-native ordinal
#'   threshold families with sigma_d fixed exactly -- 1 for probit,
#'   pi^2/3 for logit; no delta-method approximation),
#'   `lognormal()` (log link), `Gamma(link = "log")`, `exponential()` (log link),
#'   `nbinom2()` (NB2 negative binomial; log link),
#'   `nbinom1()` (NB1 negative binomial; log link),
#'   `tweedie()` (compound Poisson-Gamma; log link),
#'   `Beta()` (logit link, mean-precision parameterisation; y in (0, 1)),
#'   `betabinomial()` (logit link, mean-precision parameterisation;
#'   k-of-n data),
#'   `student()` (heavy-tailed continuous; identity link),
#'   `truncated_poisson()` (zero-truncated count; log link),
#'   `truncated_nbinom2()` (zero-truncated NB2; log link), and the
#'   hurdle / two-part families `delta_lognormal()` / `delta_gamma()`
#'   (Bernoulli for presence + Lognormal/Gamma for the positive
#'   component; share one linear predictor under the current
#'   implementation -- see Details). For multi-trial binomial or
#'   beta-binomial (k-of-n) data, write the LHS of `formula` as
#'   `cbind(successes, failures)` (the canonical R / `glm()` /
#'   `glmmTMB` convention); the engine then uses the per-row trial
#'   count `successes + failures` as the binomial size. A `weights =`
#'   numeric vector of trial counts is also accepted as an alternative
#'   API (see Details). The negative-binomial families fit one
#'   log-dispersion parameter per trait: `nbinom1()` uses
#'   Var = mu * (1 + phi), while `nbinom2()` uses
#'   Var = mu + mu^2 / phi. The `tweedie()` family
#'   fits one log-dispersion and one power per trait. The power stays
#'   inside about 1.000006 and 1.999994.
#'   The `Beta()` and `betabinomial()` families each fit one
#'   log-precision per trait (a = mu*phi, b = (1-mu)*phi; Smithson &
#'   Verkuilen 2006). The `student()` family fits one log-sigma and one
#'   log(df-1) per trait (df > 1; pass `student(df = 3)` to fix df at
#'   a known value). The `truncated_*()` families require strictly
#'   positive integer responses (y >= 1). The delta families fit one
#'   log-dispersion of the *positive* component per trait
#'   (sigma_lognormal or phi_gamma).
#' @param weights Optional numeric vector of length `nrow(data)`, or an
#'   expression evaluated in `data` (for example `weights = wt` when `wt` is a
#'   column). A column of `data` takes precedence over a variable of the same
#'   name in the calling environment. Family-conditional semantics
#'   (glmmTMB convention):
#'   * For **non-binomial** families, `weights` is interpreted as per-
#'     observation likelihood multipliers — each row's log-likelihood
#'     contribution is multiplied by `weights[i]`. This matches the
#'     `weights` argument of `glmmTMB::glmmTMB()`. Use this for
#'     relative-abundance weighting (`sqrt(p_si)`) or to down-weight
#'     outliers.
#'     These are not precision weights: do not pass `1 / var_i` to handle
#'     unequal Gaussian residual variances. For Gaussian rows without
#'     latent or random terms, `sigma_eps^2` is the weighted mean of the
#'     squared residuals, `sum(w * r^2) / sum(w)`, not the residual
#'     variance of an observation with weight 1.
#'     With any latent or random term, the overall scale of the weights
#'     changes the estimated loadings and variances, because the weights
#'     multiply the data term but not the random-effect term. Scale the
#'     weights to mean 1.
#'     Must be non-negative and finite; `weights[i] = 0` zeroes that
#'     row's contribution to the joint NLL.
#'     Non-unit likelihood weights define a weighted estimating objective,
#'     not an ordinary maximum-likelihood fit. The package retains point
#'     estimates but refuses likelihood-based model-selection methods;
#'     Hessian/Wald uncertainty is not sandwich-corrected and must not be
#'     interpreted as calibrated inference for the weighted objective.
#'   * For **binomial** families fit without a `cbind(succ, fail)` LHS,
#'     `weights` continues to be interpreted as the per-row trial count
#'     (binomial size; alternative API to `cbind(succ, fail)`). This
#'     pre-existing semantics is preserved on a per-row basis: in mixed-
#'     family fits, binomial rows use `weights[i]` as their trial count
#'     and non-binomial rows use it as the likelihood multiplier.
#'   Default `NULL` is equivalent to a length-`nrow(data)` vector of
#'   ones (unweighted Bernoulli on binomial rows). Wide matrix calls
#'   through [gllvmTMB_wide()] and wide data-frame calls through
#'   [traits()] normalise their accepted weight shapes to this same
#'   stacked response vector before fitting.
#' @param REML Logical; use restricted maximum likelihood for Gaussian-only
#'   fits. The current REML pilot is deliberately narrow: all response rows
#'   must be Gaussian, observation weights are not supported, and `mi()`
#'   predictor models, predictor-informed `latent(..., lv = ~ x)` scores, and
#'   `Xcoef_fixed` maps are not supported. The observed fixed design must be
#'   full rank with positive residual degrees of freedom. Either
#'   missing-response policy may be used: masked cells
#'   (`miss_control(response = "include")`) contribute nothing to the
#'   likelihood, so the restricted likelihood is formed over the observed rows
#'   and matches the corresponding `"drop"` fit. The default `FALSE` keeps the
#'   historical ML fit. `engine = "julia"` does not forward `REML`, so
#'   `REML = TRUE` there aborts (class `gllvmTMB_julia_unsupported_arg`); use
#'   `engine = "tmb"`.
#'
#'   REML is validated for all-Gaussian fits only. For non-Gaussian families
#'   an opt-in escape hatch exists
#'   (`gllvmTMBcontrol(allow_nongaussian_reml = TRUE)`) that realises the
#'   Cox-Reid adjusted profile likelihood rather than an exact restricted
#'   likelihood -- this is unvalidated: a hypothesis under test, not an
#'   inherited result. Users estimating variance components or heritability
#'   on non-Gaussian data should be aware that plain Laplace can carry
#'   substantial downward bias on latent standard deviations. An opt-in AGHQ
#'   engine exists (`gllvmTMBcontrol(aghq = k)`) with its own,
#'   separately-scoped evidence; AGHQ and `REML = TRUE` cannot be combined.
#' @param mesh Optional mesh object from [make_mesh()]. Required for any
#'   `spatial_*()` or `spatial()` term unless that term supplies its own
#'   `mesh =` argument. A supplied mesh with no spatial term is unused:
#'   the fit warns, and a raw fmesher/INLA mesh is rejected, rather than
#'   being silently ignored.
#' @param phylo_tree (legacy global) Optional `ape::phylo` tree. The current
#'   syntax is to pass `tree =` inside
#'   each `phylo_*()` keyword (e.g. `phylo_latent(species, d = K, tree =
#'   tree)`); this argument is the older outer-level fallback and is
#'   slated for soft deprecation. When supplied (in either form) the
#'   `phylo_*()` terms build a sparse \eqn{\mathbf{A}^{-1}} over tips + internal
#'   nodes natively, using only \pkg{ape} and \pkg{Matrix} -- **no
#'   `MCMCglmm` dependency**. The construction is the deterministic
#'   Hadfield & Nakagawa (2010) sparse phylogenetic inverse (appendix
#'   eqs. 26-29), adopted from that method and ported from the sister
#'   package drmTMB. Provenance is recorded in the package's COPYRIGHTS
#'   file. The result is `~5n`
#'   non-zeros for an `n`-tip tree, vs `n^2` for the dense path. **This is
#'   the recommended path** at any `n_species`; the speedup grows to ~24× at
#'   `n_species = 1000`.
#' @param phylo_vcv (legacy global) Optional tip-only `n_species ×
#'   n_species` phylogenetic correlation matrix. The canonical syntax
#'   is `vcv =` inside each `phylo_*()` keyword. **`r lifecycle::badge("superseded")`** —
#'   prefer `tree =`. The dense path inverts via `Matrix::solve()`,
#'   giving the same MLE as the sparse path but at `O(n^2)` memory and
#'   `O(n^3)` Cholesky cost. Use only when you have a Cphy in hand and
#'   no Newick tree (e.g. comparing against `nlme::corPagel`).
#' @param known_V Optional list of block-diagonal sampling-error matrices
#'   `V_t`. Used by the `equalto()` two-stage workflow when sampling-error
#'   matrices are available from a prior stage of estimation. Not supported by
#'   `engine = "julia"`, which aborts (class `gllvmTMB_julia_unsupported_arg`).
#' @param known_sigma_eps Optional known observation-error standard deviation.
#'   Supply one finite nonnegative number when the same error standard deviation
#'   applies to every observation and all response traits are Gaussian. The
#'   supplied value is fixed during fitting; its square is the observation-error
#'   variance. Zero is admitted only for the exact marginal route with exactly
#'   two named Gaussian `kernel_latent(..., unique = TRUE)` terms under
#'   unpenalized ML, Laplace, unit weights, and trait-specific intercepts only.
#'   Offsets and other covariance terms are excluded, apart from a separately
#'   declared `meta_V()` sampling covariance. That route uses raw kernels and
#'   requires at most one observed row per unit-trait cell. Other fits require
#'   a positive value. This argument is supported only by the TMB engine. With
#'   `NULL` (the default), the usual observation-error rules apply.
#'
#'   For the exact route, supply `known_sigma_eps = 0` and use unit
#'   observation weights (all equal to one). The two kernels
#'   must have distinct covariance patterns among the observed species for
#'   each trait, and every declared trait needs at least two observed rows.
#'   A failure of this check stops the fit rather than dropping a
#'   requested component. Passing the check does not guarantee that the two
#'   components can be estimated precisely; initial known-truth fits show
#'   substantial component error. Recovery remains incomplete and intervals
#'   have not been calibrated. Mixed-family models are not supported with this
#'   argument.
#' @param lambda_constraint Optional list with elements `unit` and / or
#'   `unit_obs` (plus `phy`, `spde` for structural levels), each an
#'   `n_traits × d` matrix of confirmatory loading constraints
#'   (galamm-style). `NA` entries are estimated; numerical entries are
#'   pinned. Upper-triangle zeros are already structural zeros and are
#'   accepted. A non-zero upper-triangle pin is an error — the engine's
#'   lower-triangular parameterisation has no packed slot for it.
#'   Default `NULL` uses the engine's exploratory lower-triangular
#'   convention. See [confirmatory_lambda()] to build the matrix from
#'   functional-group membership, or [suggest_lambda_constraint()] for a
#'   minimum statistical identification scaffold when you have no
#'   biological hypothesis. Deprecated legacy element names `B` and `W`
#'   are still accepted (with a one-shot soft deprecation message) and
#'   map to `unit` and `unit_obs` respectively. Not supported by
#'   `engine = "julia"`, which aborts (class `gllvmTMB_julia_unsupported_arg`).
#' @param Xcoef_fixed Optional named numeric vector of fixed-effect
#'   coefficient constraints. Names must match the expanded fixed-effect
#'   design columns (`fit$X_fix_names`), and each must match only one column;
#'   values must currently be `0`,
#'   pinning those coefficients exactly at structural zero. Use this when a
#'   predictor is meaningful for some responses but should be fixed at zero
#'   for others. Native TMB fits use a parameter map; admitted
#'   `engine = "julia"` fixed-effect-X rows pass the same zero mask to
#'   GLLVModels.jl. This is ML-only: `REML = TRUE` stops loudly. Native fitted
#'   objects still report all fixed-effect rows; pinned rows have
#'   `estimate = 0`, `std.error = NA`, and `status = "fixed"` in
#'   `tidy(fit, "fixed")`.
#' @param control Output of `gllvmTMBcontrol()`.
#' @param missing Output of [miss_control()] configuring missing-data
#'   handling. The default `miss_control()` (`response = "drop"`,
#'   `predictor = "fail"`) omits each missing response *cell*: a unit keeps
#'   every trait it does have, so this is not case-wise deletion.
#'   `miss_control(response = "include")` instead keeps those cells and masks
#'   them out of the likelihood, preserving original-row accounting in
#'   `fit$missing_data`; it reaches the same optimum as the default and differs
#'   in which cells [predict_missing()] can return.
#' @param impute Optional specification of the covariate model for a predictor
#'   declared missing with `mi(x)` in `formula`, used only when
#'   `missing = miss_control(predictor = "model")`. Supply a two-sided
#'   predictor-model formula (for Gaussian sugar, e.g. `x ~ z`) or an
#'   [impute_model()] object for an explicit predictor family. The default
#'   `NULL` is appropriate when no `mi()` term is present.
#' @param silent Logical; suppress TMB and gllvmTMB chatter. Default `TRUE`.
#' @param engine Character; `"tmb"` (default) fits with the native TMB engine,
#'   `"julia"` routes the fit through the experimental GLLVModels.jl bridge via
#'   JuliaCall. The Julia path currently maps
#'   the unconstrained-ordination core (a single `latent()` block + per-trait
#'   intercepts) and errors on structures it does not yet support.
#'   For unstructured Gaussian models (`gaussian()` with ordinary `latent()` and
#'   no phylo/spatial structure), `engine = "julia"` uses the GLLVModels.jl
#'   closed-form profile path instead of the native Laplace engine.
#'   Arguments the bridge does not forward abort rather than being ignored
#'   (class `gllvmTMB_julia_unsupported_arg`): `REML`, `lambda_constraint`,
#'   `known_V`, `cluster2`, `phylo_vcv`, `phylo_tree`, `mesh`, and a modelled
#'   missing predictor (`miss_control(predictor = "model")`). Optimiser and
#'   integration fields of [gllvmTMBcontrol()] that it never reads abort with
#'   class `gllvmTMB_julia_unsupported_control`.
#' @param ci_method Confidence-interval route requested at fit time for
#'   admitted `engine = "julia"` no-X rows. One of `"none"` (default),
#'   `"wald"`, `"profile"`, or `"bootstrap"`. Native `engine = "tmb"` fits use
#'   [confint()] after fitting; non-default `ci_*` arguments therefore error
#'   unless `engine = "julia"`. Grouped-dispersion rows, per-trait ordinal rows,
#'   response masks, mixed-family vectors, and fixed-effect-X rows remain gated.
#' @param ci_level Nominal confidence level when `ci_method != "none"` on the
#'   Julia bridge.
#' @param ci_nboot Number of parametric bootstrap replicates when
#'   `ci_method = "bootstrap"` on the Julia bridge.
#' @param ci_seed Seed passed to the Julia bootstrap CI route.
#' @param estimator Estimation criterion. `"ml"` (the default) preserves the
#'   ordinary maximum Laplace-likelihood route. `"mspl"` opts into the
#'   experimental maximum softly penalised Laplace-likelihood point estimator
#'   for the currently admitted complete-Bernoulli surface. This means exactly
#'   one ordinary `latent()` block with no free Psi and `d = 1` or `2`, standalone
#'   `spatial_indep()`, or standalone `spatial_latent()` with `d = 1` or `2`;
#'   one common logit, probit, or complementary-log-log link; complete
#'   single-trial responses; a full-rank resolved fixed-effect design;
#'   all-zero offsets; and the native Laplace engine. Unsupported
#'   structures fail before optimisation.
#'   MSPL does not activate automatically after a separation warning and never
#'   changes the default ML fit.
#'
#' @param rank_candidates Optional named list of candidate rank vectors for a
#'   wide `traits()` formula. Use the source names documented in [select_lv()].
#'   The full grid is compared and omitted sources keep their formula ranks.
#' @param rank_criterion Required with `rank_candidates`. Choose `"aic"`,
#'   `"bic"`, `"bic_sites"`, or `"blocked_cv"`. The returned fit stores the comparison in
#'   `fit$select_lv`. An unsuccessful grid raises an error with its comparison
#'   in the `rank_selection` field.
#' @param gaussian_restarts Enable bounded training-only restarts for
#'   supported two-kernel Gaussian blocked-CV rank comparisons. See [select_lv()].
#' @param count_restarts Enable bounded training-only restarts for supported
#'   masked, repeated NB1 and zero-inflated NB2 blocked-CV rank comparisons.
#'   For NB1, the restart applies to the joint rank-one candidate on two
#'   named kernels. For zero-inflated NB2, use a rank-one relationship
#'   kernel and a rank-zero ordinary group effect on the same grouping.
#'   Inspect the restart attempts alongside the fold scores. An ineligible
#'   required fold withholds the selected fit.
#' @param delta_restarts Enable one bounded training-only restart for the
#'   rank-one phylogenetic, rank-zero ordinary candidate of a masked delta
#'   Gamma blocked-CV comparison. Off by default. Each training fold keeps the
#'   native fit and adds two fits started from the lower-rank training fits. The
#'   attempt with the highest eligible training likelihood is used. The result
#'   records every attempt in `restart_attempts`. It cannot be combined with
#'   `count_restarts`, `nb1_restarts` or `gaussian_restarts`. See [select_lv()].
#' @param nb1_restarts For supported NB1 blocked CV rank selection, use the
#'   training-only optimizer restart policy described in [select_lv()].
#'   If `d = "auto"` generates a wider grid, use `rank_candidates` to
#'   supply ranks zero or one for both kernel terms.
#' @param max_candidates Maximum candidate grid size. Automatic structured and
#'   positional searches default to 100 candidates.
#' @param site_groups Site labels for crossed-kernel rank selection with
#'   `rank_criterion = "bic_sites"`. Supply one label per input row.
#' @param rank_folds Required with `rank_criterion = "blocked_cv"`. Supply one
#'   fold label per input row, with all measurements of a group in one fold.
#'   See [select_lv()] for supported models and the held-block score.
#' @return A `gllvmTMB` object. Every native fit, with or without
#'   covariance-structure terms in the formula, has class
#'   `c("gllvmTMB_multi", "gllvmTMB")`. `integration = "va"` returns class
#'   `c("gllvmTMB_va", "gllvmTMB")` instead.
#'   Rank selection with [hurdle_poisson()], [hurdle_nbinom2()] or [delta_beta()] returns a
#'   dedicated hurdle fit with the occurrence estimates and native
#'   fit for the positive responses. The [delta_beta()] result exposes
#'   the native Beta model in `positive_fit`.
#'   S3 methods are registered on the **subclasses**, not on bare
#'   `gllvmTMB`: for a multi-trait fit (`gllvmTMB_multi`), `tidy()`,
#'   `predict()`, `summary()`, `confint()` and `logLik()` are available, and
#'   `AIC()` / `BIC()` dispatch through `logLik()` only when the fitted point is
#'   an unpenalised native-Laplace ML maximum. AGHQ uses a different integration
#'   objective and a loading ridge returns a penalised MAP point, so ordinary
#'   likelihood comparisons do not apply. An MSPL result has leading class
#'   `"gllvmTMB_mspl"`; likelihood comparison, standard errors, intervals,
#'   profiles, and hypothesis-test methods fail closed because this experimental
#'   surface is point estimation only. Trait-level extractors such as
#'   `extract_ICC_site()` and `extract_communality()` are multi-trait only.
#'
#'   `vcov()` and `coef()` are available too — see
#'   [gllvmTMB_multi-vcov]. `coef()` works on any fit; `vcov()` needs the
#'   `sdreport()` and raises the same typed errors [confint()] does when it
#'   is missing or non-finite.
#'
#'   *History, 2026-08-04:* this block used to say `vcov()` dispatched on
#'   `gllvmTMB`, which was **never true of any release** — it and `coef()`
#'   existed only for `gllvmTMB_va`, where they refuse. The wording was
#'   corrected first, then the two methods were added, which is why the
#'   promise now holds.
#'
#' @section Dispersion parameters in the report slot:
#' The fitted object's `$report` carries per-family dispersion quantities on
#' the natural scale, each a vector of length `n_traits` indexed by trait
#' (except `sigma_eps`, which has one slot normally and two slots only when
#' Gaussian and lognormal responses coexist). Their names follow the engine's
#' internal parameterisation, **not** standard R distribution arguments —
#' several are easy to misread. What each one IS, and how it maps to
#' standard R arguments (`mu = exp(eta)` unless noted):
#'
#' | Family (report name) | What it is | Standard-R conversion |
#' |---|---|---|
#' | gaussian, lognormal (`sigma_eps`) | residual SD / sdlog; one within-family shared slot in pure fits, or separate Gaussian raw-scale and lognormal log-scale slots when both coexist | `pnorm(y, mean = eta, sd = sigma_eps[1])`; `plnorm(y, meanlog = eta, sdlog = sigma_eps[2])` in a joint fit |
#' | Gamma (`phi_gamma`) | the **shape**, not a dispersion | `pgamma(y, shape = phi, scale = mu / phi)`; `CV(y) = 1 / sqrt(phi)` |
#' | nbinom2 (`phi_nbinom2`) | the NB `size` | `pnbinom(y, size = phi, mu = mu)`; `Var(y) = mu + mu^2 / phi` |
#' | nbinom1 (`phi_nbinom1`) | linear overdispersion, `Var(y) = mu * (1 + phi)` | `pnbinom(y, size = mu / phi, mu = mu)` — the size is mean-dependent |
#' | tweedie (`phi_tweedie`, `p_tweedie`) | dispersion and power `p` in (1, 2) | no base-R CDF; `tweedie::ptweedie(y, mu = mu, phi = phi, power = p)` |
#' | Beta (`phi_beta`) | the precision | `pbeta(y, shape1 = mu * phi, shape2 = (1 - mu) * phi)` with `mu = plogis(eta)` |
#' | betabinomial (`phi_betabinom`) | precision of the Beta mixing | `a = mu * phi`, `b = (1 - mu) * phi` with `mu = plogis(eta)`; no base-R CDF |
#' | student (`sigma_student`, `df_student`) | the **scale**, not the SD | `pt((y - eta) / sigma, df)`; `SD(y) = sigma * sqrt(df / (df - 2))`, undefined for `df <= 2` |
#' | truncated_nbinom2 (`phi_truncnb2`) | the NB `size`; a **separate** vector from `phi_nbinom2` | `pnbinom(y, size = phi, mu = mu)` renormalised by `1 - pnbinom(0, ...)` |
#' | delta_lognormal (`sigma_lognormal_delta`) | sdlog of the positive part | `plnorm(y, meanlog = eta, sdlog = sigma)` for `y > 0`; `P(y > 0) = plogis(eta)` |
#' | delta_gamma (`phi_gamma_delta`) | the **CV** of the positive part, not a shape | `pgamma(y, shape = 1 / phi^2, scale = mu * phi^2)` for `y > 0`; `P(y > 0) = plogis(eta)` |
#'
#' @references
#' Sterzinger, P. and Kosmidis, I. (2023). Maximum softly-penalized
#' likelihood for mixed effects logistic regression. *Statistics and
#' Computing*, 33, 53. \doi{10.1007/s11222-023-10217-3}.
#' This paper is the logistic mixed-effects antecedent for the fixed-effect
#' Jeffreys component. The probit, complementary-log-log, reduced-rank GLLVM,
#' and spatial penalties implemented here are gllvmTMB-specific extensions;
#' that paper does not validate those extensions.
#'
#' @details
#' With a single ordinary [latent()] term, `d = "auto"` calls [select_lv()]
#' to compare ranks from one to `min(5, p - 1)` for `p` traits. It uses
#' BIC with the number of observed units and returns the selected fit.
#' It stops with an error when the ranks were fitted by different methods,
#' or, with the default `bic_sites` criterion, with a ridge. Both are common
#' with binary responses under the default settings. [select_lv()] explains
#' what you can do.
#' Inspect its comparison in `fit$select_lv`. Intervals are conditional
#' on the selected rank. This workflow is exploratory.
#' `rank_criterion` can also override BIC for ordinary or structured automatic fits.
#' With `rank_candidates`, a wide `traits()` formula can compare several
#' covariance ranks with an explicit criterion. Give each
#' `d = "auto"` term a candidate vector and set fixed ranks in the formula.
#' For AIC and BIC, a warning names the candidates that could not be
#' compared and why; see [select_lv()].
#' For blocked cross-validation, pass `rank_criterion = "blocked_cv"` and
#' `rank_folds`. The comparison in `fit$select_lv` includes the fold scores.
#'
#' `gllvmTMB()` parses the glmmTMB-style formula, converts wide
#' [traits()] input to the same internal stacked-trait representation as
#' explicit long data, and dispatches to the underlying TMB template.
#' Covariance-structure terms (`latent()`, `indep()`, `propto()`,
#' `equalto()`, `spatial()`) are processed by extending the formula parser
#' and the TMB template.
#'
#' Per the manuscript, when stacking traits one should set
#' `dispformula = ~ 0` so that no implicit residual variance competes
#' with structured `indep(0 + trait | …)` terms. `gllvmTMB()` enforces
#' this internally.
#'
#' **Multi-trial binomial**. The TMB engine evaluates `dbinom(y, n_trials, p)`
#' so binomial fits are not restricted to Bernoulli (size = 1). `y` must be
#' the integer success count, not a proportion. To pass a per-row trial
#' count, use either:
#' \itemize{
#'   \item `cbind(successes, failures) ~ ...` on the LHS of the formula
#'         (canonical R / `glmmTMB` convention; recommended), or
#'   \item a flat success-count response `y` with `weights = n_trials` (the
#'         alternative glmmTMB API).
#' }
#' The second `cbind()` column is the number of **failures**, not trials; for
#' a trials column write `cbind(s, trials - s)`. Both interfaces produce
#' identical fits when `y` is the success count. A proportion plus
#' `weights = n_trials` is refused.
#'
#' *Mixing with other families.* Binomial counts can share one model with
#' Gaussian, count or other traits. In a mixed fit the second `cbind()` column
#' is read only on binomial-type rows (`binomial()`, `betabinomial()`,
#' `zi_binomial()`); on every other row the first column is the response and
#' the second must be `0`. Long format, with a per-trait `family` list:
#' \preformatted{
#' fams <- list(infected = binomial(), mass = gaussian(), count = poisson())
#' attr(fams, "family_var") <- "trait"
#' gllvmTMB(cbind(value, failures) ~ 0 + trait + latent(0 + trait | site, d = 2),
#'          data = long, trait = "trait", unit = "site", family = fams)
#' }
#' Wide format: give each binomial trait its own pair inside `traits()` and
#' name the `family` list by trait. A pair takes its trait name from its first
#' argument, or from an argument name (`traits(infected = cbind(s, f))`):
#' \preformatted{
#' gllvmTMB(traits(cbind(n_inf, n_uninf), mass, count) ~ 1 + latent(1 | site, d = 2),
#'          data = wide, unit = "site",
#'          family = list(n_inf = binomial(), mass = gaussian(), count = poisson()))
#' }
#' In wide format a plain column with a binomial-type family stays a 0/1
#' (Bernoulli) response, and cells with an `NA` count or zero trials are
#' treated as missing. The single-column route (`value` with
#' `weights = trials`, `1` on non-binomial rows) gives the same fit but does
#' not cover `zi_binomial()`. For Bernoulli data, omit
#' `weights` and use a 0/1 response; the engine sets `n_trials = 1` and
#' the likelihood is identical to the previous Bernoulli-only behaviour.
#'
#' **Missing responses and predictors.** `NA` response cells are treated as
#' unobserved unit-trait cells. Under the default
#' `miss_control(response = "drop")`, they are dropped before the TMB likelihood
#' is built; with `miss_control(response = "include")`, they are kept in the
#' model data, masked out of the likelihood, and available through
#' [predict_missing()]. For `cbind(successes, failures)` binomial responses, a
#' row is treated as missing when either response component is missing.
#' Observation weights, when supplied, are subset to retained likelihood rows
#' before validation. Ordinary missing predictors, grouping variables, or
#' fixed-effect design values still error because the model cannot construct a
#' design row; explicitly modelled missing predictors use `mi(x)`,
#' `miss_control(predictor = "model")`, and `impute = list(...)`.
#' The modelled-`mi()` route is native Laplace only; the variational route
#' refuses `mi()` predictors. Dense missing-response masks have their own
#' narrower VA fence and do not imply predictor-model support.
#' These contracts are covered by the package's missing-data validation tests,
#' both for responses and for predictors.
#'
#' **Delta (hurdle) families.** `delta_lognormal()` and `delta_gamma()`
#' use a *single* linear predictor for both components: presence is
#' \eqn{\Pr(y > 0) = \mathrm{invlogit}(\eta)} and the positive-component
#' mean is \eqn{E[y \mid y > 0] = \exp(\eta)}. This matches sdmTMB's
#' standard delta default (one fixed-effects matrix, one set of trait
#' random effects). The shared-predictor scheme is the simplest hurdle
#' formulation; a future release may decouple the two predictors so
#' presence and abundance can have independent fixed and random effects.
#' Only `type = "standard"` (the default) is currently wired in the
#' multivariate engine; `type = "poisson-link"` is not implemented. Each
#' delta family carries one per-trait dispersion of the *positive*
#' component (no extra Bernoulli dispersion). The response must be
#' non-negative.
#'
#' ## Per-trait residual variance: when does it activate?
#'
#' "Residual" in a mixed-effects model is **scale-relative**: what
#' counts as residual variance shifts as you add levels to the model.
#' In a Gaussian fit without a per-row diagonal term, the residual is row-level
#' noise captured by a within-family shared `sigma_eps`. Once you add a per-row
#' `indep(0 + trait | obs)` term,
#' the *row-level* residual is now T per-trait random-effect variances and
#' `sigma_eps` is auto-suppressed to avoid double-counting. If you also add a
#' site-level diagonal term on top, the row-level term remains the residual and
#' the `site`-level term is now an additional, *higher-level* random effect, not
#' a residual at all. The dispatch table below records this explicitly for the
#' configurations the engine supports today.
#'
#' Gaussian and lognormal responses each have a residual scale parameter,
#' `sigma_eps`, shared within family. Pure fits retain one slot; a joint
#' Gaussian-lognormal fit has separate raw- and log-scale slots. Ordinary
#' Gamma responses instead carry a per-trait shape
#' `phi_gamma` (CV = `1 / sqrt(phi_gamma)`). Per-trait residual variances
#' only appear if you explicitly add a per-row `indep(...)` term.
#' The dispatch is automatic:
#'
#' \describe{
#'   \item{No per-row `indep`, Gaussian/lognormal present}{One slot in a
#'     pure fit; separate Gaussian raw-scale and lognormal log-scale slots when
#'     both coexist. Each slot is shared within family, *not* per-trait.}
#'   \item{No per-row `indep`, no Gaussian/lognormal rows}{`sigma_eps`
#'     is mapped off; the family's intrinsic dispersion handles the residual
#'     (for ordinary Gamma, `phi_gamma`).}
#'   \item{\code{indep(0 + trait | g)} where `g` has fewer levels than
#'     rows (e.g. `g = "site"`)}{`sigma_eps` is still estimated as the
#'     row-level residual; the diagonal term adds a per-trait random
#'     effect at level `g` on top.}
#'   \item{\code{indep(0 + trait | obs)} at the per-row level (one
#'     level per row), Gaussian/lognormal rows fitted}{`sigma_eps` is
#'     auto-suppressed (mapped off, fixed at a tiny stabiliser); the
#'     T per-trait diagonal random effects *are* the residual. A
#'     one-shot `cli::cli_inform` fires at fit time announcing the
#'     auto-suppression.}
#'   \item{\code{indep(0 + trait | obs)} at the per-row level,
#'     non-Gaussian or mixed-family fit}{Treated as observation-level
#'     random effects (OLRE). For Bernoulli traits the OLRE is
#'     statistically unidentifiable and is mapped off; for hurdle /
#'     delta families a warning is emitted (see "Per-family-aware OLRE
#'     selection" below).}
#' }
#'
#' Mnemonic: Gaussian/lognormal `sigma_eps` is the default; ordinary Gamma uses
#' `phi_gamma`; per-row `indep` replaces the Gaussian/lognormal family residual
#' with T per-trait residuals; non-per-row `indep` adds a higher-level random
#' effect on top of the family residual;
#' non-continuous families never carry `sigma_eps` regardless.
#'
#' **Per-family-aware OLRE selection.** When
#' `indep(0 + trait | <unit_obs>)` is at
#' per-row resolution, i.e. one row per `(trait, unit_obs)` cell, the resulting
#' per-trait random effects on the linear predictor are an observation-level
#' random effect (OLRE). The engine now decides per trait what to do with the
#' OLRE variance based on the trait's response family:
#' \itemize{
#'   \item **single-trial Bernoulli** (`binomial()`, all rows have
#'         `n_trials == 1`): `theta_diag_W[t]` and the corresponding
#'         `s_W` column are mapped off. The OLRE is statistically
#'         unidentifiable here (no within-cell replication) and the MLE
#'         is the trivial boundary \eqn{\sigma_W \to 0}; pinning the
#'         parameter at \eqn{\sigma_W \approx 10^{-6}} removes the
#'         spurious free parameter and emits a one-shot informational
#'         message. Multi-trial binomial (via `cbind(succ, fail)` or
#'         `weights = n_trials`) is identifiable and fit normally.
#'   \item **delta / hurdle families** (`delta_lognormal()`,
#'         `delta_gamma()`): OLRE is fit as before, but a one-shot
#'         warning is emitted because the OLRE acts on the *shared*
#'         linear predictor of the hurdle and mixes presence and
#'         positive-component noise.
#'   \item **all other families**: OLRE is fit as before.
#' }
#' In a mixed-family fit (per-row family list) the per-trait decision
#' applies only to the affected trait. References: Nakagawa &
#' Schielzeth (2010) \emph{Biol. Rev.} 85: 935-956; Nakagawa, Johnson &
#' Schielzeth (2017) \emph{J. R. Soc. Interface} 14: 20170213.
#'
#' @section Objective provenance: joint_nll report fields vs objective_components:
#' A fitted object carries two different surfaces that both look like "the
#' objective", and they answer different questions.
#'
#' `report$joint_nll_unpenalized` and `report$joint_nll_penalized` are
#' **conditional joint** quantities computed on the TMB tape (the negative
#' log-likelihood of the data and random effects at their current values,
#' before and after TMB-side MSPL penalty terms are added). They see only
#' penalties applied *inside* the C++ template -- the LA-MSPL penalties
#' documented above -- and never see anything computed at the R level.
#'
#' For ordinary ML and fixed-prior MAP fits, `fit$objective_components`
#' describes the **marginal** objective under the integration method used for
#' the fit. It is decomposed into
#' `likelihood_nll` (the unpenalised marginal negative log-likelihood),
#' `ridge_penalty` (the R-level loading ridge from `aghq_ridge`, added
#' *outside* the TMB objective -- see `.gllvmTMB_penalised_gradient()`),
#' `fixed_effect_prior_nll` (the fixed-effect normal-prior contribution), and
#' `optimization_nll` (their sum, the criterion used for optimisation).
#' `optimizer_reported` records `fit$opt$objective`, whose contents depend on
#' the fitting route: for AGHQ it includes any fixed-effect priors but excludes the
#' separately computed loading ridge. Use `optimization_nll` to inspect the
#' full criterion. This separately itemises the R-level loading ridge;
#' `report$joint_nll_*` cannot see it because it never reaches the TMB tape.
#' For MSPL fits, `likelihood_nll` still includes the TMB-side MSPL penalty;
#' the separate unpenalised value is `fit$mspl$unpenalized_nll_at_estimate`.
#'
#' The two surfaces are **not expected to match**, on a ridged fit or
#' otherwise, and a difference between them is not itself an error: they are
#' conditional-joint and marginal quantities from different penalty regimes.
#'
#' @seealso [screen_gllvmTMB()] for the opt-in fixed-design separation
#'   certificate; \code{vignette("mspl-binary-jsdm", package = "gllvmTMB")}
#'   for the screen-first LA-MSPL workflow; [traits()] for wide data-frame formula input;
#'   [gllvmTMB_wide()] for wide matrix/data-frame input;
#'   [simulate_site_trait()] for
#'   generating recovery test data;
#'   [extract_Sigma()] for the unified post-fit covariance API;
#'   [gllvmTMB_diagnose()] for a one-stop convergence + identifiability
#'   health check; [ordinal_probit()] and [ordinal_logit()] for the
#'   gllvmTMB-native ordinal threshold families.
#'
#' @export
#' @examples
#' set.seed(1)
#' # Simulate 60 individuals, each measured on two occasions for five traits.
#' # All five traits load on one shared latent axis (trait_4 negatively),
#' # and each also has its own between-individual variance (psi_B). Every
#' # measurement carries residual noise as well (sigma2_eps).
#' loadings <- matrix(c(0.9, 0.8, 0.7, -0.6, 0.5), ncol = 1)
#' sim <- simulate_unit_trait(n_units = 60, n_obs_per_unit = 2, n_traits = 5,
#'                            Lambda_B = loadings, psi_B = 0.2,
#'                            sigma2_eps = 0.3)
#' long <- sim$data[c("unit", "observation", "trait", "value")]
#' names(long)[1] <- "individual"
#'
#' # Long format: one row per (individual, occasion, trait) value.
#' head(long)
#'
#' # `0 + trait` gives each trait its own mean. latent() fits one shared
#' # axis (d = 1) across individuals; unique = TRUE adds each trait's own
#' # between-individual variance (Psi) on top of it.
#' fit_long <- gllvmTMB(
#'   value ~ 0 + trait + latent(0 + trait | individual, d = 1, unique = TRUE),
#'   data = long, trait = "trait", unit = "individual"
#' )
#'
#' # Wide format: one row per (individual, occasion), one column per trait.
#' wide <- stats::reshape(long, idvar = c("individual", "observation"),
#'                        timevar = "trait", direction = "wide")
#' names(wide) <- sub("^value[.]", "", names(wide))
#' head(wide)
#'
#' # traits() names the response columns. On the right-hand side, `1` means
#' # one intercept per trait and latent(1 | individual) means
#' # latent(0 + trait | individual), so this is the same model.
#' if (requireNamespace("tidyr", quietly = TRUE)) {
#'   fit_wide <- gllvmTMB(
#'     traits(trait_1, trait_2, trait_3, trait_4, trait_5) ~ 1 +
#'       latent(1 | individual, d = 1, unique = TRUE),
#'     data = wide, unit = "individual"
#'   )
#'   # Same model, same data: the two fits agree.
#'   c(long = logLik(fit_long), wide = logLik(fit_wide))
#' }
#'
#' # Exact zero observation error with two named dense kernels.
#' # Here the simulated covariance is entirely represented by the two kernel
#' # tiers, each with a shared loading and trait-specific Psi variances.
#' set.seed(7)
#' n_kernel <- 30L
#' unit_id <- paste0("u", seq_len(n_kernel))
#' K_phy <- 0.65 ^ abs(outer(seq_len(n_kernel), seq_len(n_kernel), "-"))
#' K_tip <- diag(n_kernel)
#' dimnames(K_phy) <- dimnames(K_tip) <- list(unit_id, unit_id)
#' Sigma_phy <- tcrossprod(c(0.65, 0.35)) + diag(c(0.3, 0.25))
#' Sigma_tip <- tcrossprod(c(0.4, -0.5)) + diag(c(0.2, 0.35))
#' V <- kronecker(K_phy, Sigma_phy) + kronecker(K_tip, Sigma_tip)
#' y_kernel <- matrix(drop(t(chol(V)) %*% rnorm(n_kernel * 2L)),
#'                    nrow = n_kernel, ncol = 2L)
#' colnames(y_kernel) <- c("trait_a", "trait_b")
#' long_kernel <- data.frame(
#'   unit = factor(rep(unit_id, each = 2L), levels = unit_id),
#'   trait = rep(colnames(y_kernel), times = n_kernel),
#'   value = as.vector(t(y_kernel))
#' )
#' wide_kernel <- data.frame(
#'   unit = factor(unit_id, levels = unit_id), y_kernel, check.names = FALSE
#' )
#'
#' fit_kernel_long <- gllvmTMB(
#'   value ~ 0 + trait +
#'     kernel_latent(unit, K = K_phy, d = 1, name = "phy", unique = TRUE) +
#'     kernel_latent(unit, K = K_tip, d = 1, name = "tip", unique = TRUE),
#'   data = long_kernel, trait = "trait", unit = "unit", cluster = "unit",
#'   known_sigma_eps = 0,
#'   control = gllvmTMBcontrol(n_init = 1, se = FALSE)
#' )
#' fit_kernel_wide <- gllvmTMB(
#'   traits(trait_a, trait_b) ~ 1 +
#'     kernel_latent(unit, K = K_phy, d = 1, name = "phy", unique = TRUE) +
#'     kernel_latent(unit, K = K_tip, d = 1, name = "tip", unique = TRUE),
#'   data = wide_kernel, unit = "unit", cluster = "unit",
#'   known_sigma_eps = 0,
#'   control = gllvmTMBcontrol(n_init = 1, se = FALSE)
#' )
#' c(long = logLik(fit_kernel_long), wide = logLik(fit_kernel_wide))
#' # An exact-zero fit includes no additional observation-error covariance.
#'
#' # Trait means, between-individual correlations (trait_4 is negatively
#' # correlated with the rest), and the share of each trait's
#' # between-individual variance carried by the latent axis.
#' summary(fit_long)
#'
#' # The fitted between-individual covariance: the shared-axis part
#' # (Lambda Lambda') plus the trait-specific part (Psi).
#' round(extract_Sigma(fit_long, level = "unit")$Sigma, 2)
gllvmTMB <- function(
  formula,
  data,
  trait = "trait",
  unit = NULL,
  unit_obs = NULL,
  cluster = NULL,
  cluster2 = NULL,
  family = gaussian(),
  weights = NULL,
  REML = FALSE,
  mesh = NULL,
  phylo_vcv = NULL,
  phylo_tree = NULL,
  known_V = NULL,
  lambda_constraint = NULL,
  Xcoef_fixed = NULL,
  control = gllvmTMBcontrol(),
  missing = miss_control(),
  impute = NULL,
  silent = TRUE,
  engine = c("tmb", "julia"),
  ci_method = c("none", "wald", "profile", "bootstrap"),
  ci_level = 0.95,
  ci_nboot = 200L,
  ci_seed = 0L,
  site = NULL, # deprecated alias for `unit`
  species = NULL,
  estimator = c("ml", "mspl"),
  column_data = NULL,
  known_sigma_eps = NULL,
  rank_candidates = NULL,
  rank_criterion = NULL,
  rank_folds = NULL,
  max_candidates = NULL,
  nb1_restarts = FALSE, count_restarts = FALSE, gaussian_restarts = FALSE,
  site_groups = NULL, delta_restarts = FALSE
) {
  .lv_validate_gaussian_restarts(gaussian_restarts)
  .lv_validate_count_restarts(count_restarts, nb1_restarts)
  .lv_validate_delta_restarts(delta_restarts, count_restarts, nb1_restarts)
  # deprecated alias for `cluster`

  .gllvmTMB_check_top_level_call_slots(data, trait, unit, unit_obs, cluster)

  ## ---- Resolve optional slot defaults ------------------------------------
  ## `unit_obs` and `cluster` are OPTIONAL grouping slots: most callers have
  ## no reason to supply them and should not have to invent columns just to
  ## satisfy a signature that looked mandatory. `NULL` (the new default)
  ## resolves here, immediately, to the historical concrete defaults so
  ## every downstream consumer -- and the wide-format recursion below, whose
  ## recursive call re-resolves independently -- sees exactly the values it
  ## always did. Passing `unit_obs = NULL` / `cluster = NULL` explicitly is
  ## therefore equivalent to omitting them.
  ## Record actual caller intent before resolving the historical defaults.
  ## This distinction is needed for the unused-slot warning below and must
  ## survive the traits()-wide recursion: a default we forward internally is
  ## not an argument the caller supplied.
  unit_obs_supplied <- !missing(unit_obs) && !is.null(unit_obs)
  cluster_supplied <- !missing(cluster) && !is.null(cluster)
  ## Capture the deprecated `species` alias before it is overwritten with
  ## the resolved cluster name below. An explicit alias is a supplied
  ## cluster; `species = NULL` is the same as omitting it.
  species_alias_supplied <- !missing(species) && !is.null(species)
  unit_obs <- unit_obs %||% "site_species"
  cluster <- cluster %||% "species"

  ## Call uncalled family constructors (`family = gaussian`, not
  ## `gaussian()`) before the wide/traits rewrite and before later
  ## `$family` / `inherits(..., "family")` gates (`column_coef`,
  ## `temporal_latent`). The scan in `expand_multinomial_response()`
  ## stays as a no-op on an already-resolved family (#1781).
  family <- .gllvmTMB_resolve_family_constructors(family)
  family_objects <- if (inherits(family, "family")) list(family) else family
  is_rank_compoisson <- function(x) inherits(x, "gllvmTMB_compoisson_rank_family")
  if (is.list(family_objects) && any(vapply(family_objects, is_rank_compoisson, logical(1L)))) {
    if (!is_rank_compoisson(family) || is.null(rank_candidates)) {
      cli::cli_abort(c(
        "The COM-Poisson family uses the named blocked rank selection route.",
        ">" = "Supply a single {.fn COMPoisson} family, named {.arg rank_candidates}, and {.code rank_criterion = 'blocked_cv'}."
      ), class = "gllvmTMB_rank_selection_bad_args")
    }
  }
  uses_hurdle <- is.list(family_objects) &&
    any(vapply(family_objects, .lv_is_hurdle_rank_family, logical(1L)))
  if (uses_hurdle && (is.null(rank_candidates) || !.lv_is_hurdle_rank_family(family))) {
    constructor <- if (.lv_is_hurdle_rank_family(family)) family$family else "hurdle rank selection"
    cli::cli_abort(c(
      "{.code {constructor}} requires a single family with {.arg rank_candidates} and {.arg rank_criterion}.",
      ">" = "Pass one hurdle family directly, with named rank candidates such as {.code list(phy = 0:1, tip = 0:1)} and {.code rank_criterion = \"bic\"}."
    ),
      class = "gllvmTMB_rank_selection_bad_args"
    )
  }
  uses_cover_family <- is.list(family_objects) && any(vapply(
    family_objects,
    function(f) is.list(f) && isTRUE(f$family %in% c("tab", "zitab")),
    logical(1)
  ))
  uses_exponential <- is.list(family_objects) &&
    any(vapply(family_objects, inherits, logical(1), what = "gllvmTMB_exponential"))

  estimator_missing <- missing(estimator)
  estimator <- match.arg(estimator)
  if (is.null(missing)) missing <- miss_control()
  .gllvmTMB_assert_miss_control(missing)

  if (!is.logical(REML) || length(REML) != 1L || is.na(REML)) {
    cli::cli_abort(c(
      "{.arg REML} must be a single {.code TRUE} or {.code FALSE} value.",
      ">" = "Pass {.code REML = TRUE} or {.code REML = FALSE}."
    ))
  }
  ## engine = "julia" routes through the experimental GLLVModels.jl bridge fitting
  ## path via JuliaCall; "tmb" (default) keeps the native TMB engine below.
  engine <- match.arg(engine)
  if (uses_cover_family &&
      (!identical(engine, "tmb") || !identical(estimator, "ml") ||
       !identical(control$integration %||% "laplace", "laplace") ||
       !identical(control$aghq %||% FALSE, FALSE) || isTRUE(REML))) {
    cli::cli_abort(c(
      "The cover families require native TMB maximum likelihood with Laplace integration.",
      ">" = "Use {.code engine = \"tmb\"}, {.code estimator = \"ml\"}, and Laplace integration."
    ))
  }
  if (uses_exponential &&
      (!identical(engine, "tmb") || !identical(estimator, "ml") ||
       !identical(control$integration %||% "laplace", "laplace") ||
       !isFALSE(control$aghq %||% FALSE) || isTRUE(REML))) {
    cli::cli_abort(c(
      "Exponential responses require native TMB maximum likelihood with Laplace integration.",
      ">" = "Set {.code engine = \"tmb\"}, {.code estimator = \"ml\"}, and {.code REML = FALSE}, with {.code gllvmTMBcontrol(integration = \"laplace\", aghq = FALSE)}."
    ))
  }
  if (!is.null(known_sigma_eps) &&
      (!is.numeric(known_sigma_eps) || length(known_sigma_eps) != 1L ||
       !is.finite(known_sigma_eps) || known_sigma_eps < 0)) {
    cli::cli_abort(c(
      "{.arg known_sigma_eps} must be one finite nonnegative standard deviation.",
      ">" = "Supply a known SD greater than zero, use zero only for the exact two-kernel Gaussian route, or use {.code NULL} for the usual observation-error rules."
    ))
  }
  if (!is.null(known_sigma_eps) && !identical(engine, "tmb")) {
    cli::cli_abort(c(
      "{.arg known_sigma_eps} is supported only by the TMB engine.",
      ">" = "Set {.code engine = \"tmb\"}, or omit {.arg known_sigma_eps}."
    ))
  }
  ## Keep the caller's pre-adapter controls so update() can replay the exact
  ## original prior rows without feeding derived fixed-effect controls back
  ## through the prior-table adapter.
  prior_table_replay_control <- if (!is.null(control$prior_table)) {
    control
  } else {
    NULL
  }
  control <- .gllvmTMB_adapt_prior_table(control)
  .gllvmTMB_guard_exact_zero_priors(control, known_sigma_eps)
  if (!is.null(control$prior_table) && !identical(engine, "tmb")) {
    cli::cli_abort(c(
      "The generalized prior table currently requires the native TMB engine.",
      ">" = "Use {.code engine = \"tmb\"}, or omit {.arg priors}."
    ), class = "gllvmTMB_prior_table_unsupported_engine")
  }
  .gllvmTMB_fixed_prior_route(control$fixed_effect_priors, engine, estimator, REML, control)
  .gllvmTMB_kernel_psi_sd_prior_route(
    control$kernel_psi_sd_prior, engine, estimator, REML, control
  )
  .gllvmTMB_residual_sd_prior_route(
    control$residual_sd_prior, engine, estimator, REML, control
  )
  if (identical(engine, "julia") &&
      (control$optimizer_passes %||% 1L) > 1L) {
    cli::cli_abort(c(
      "{.arg optimizer_passes} greater than one requires the native TMB Laplace engine.",
      "i" = "The Julia dispatch has its own optimizer and does not consume this control.",
      ">" = "Use {.code optimizer_passes = 1L}, or fit with {.code engine = \"tmb\"}."
    ), class = "gllvmTMB_julia_unsupported_control")
  }
  ## The Julia dispatch passes no start or restart settings to GLLVModels.jl,
  ## so an explicit request for either would be silently ignored. The
  ## defaults (`svd_start = TRUE`, `n_init = 3`) describe the native engine
  ## and are not refused; only an explicit non-default request is.
  if (identical(engine, "julia") &&
      isTRUE(control$n_init_explicit) && (control$n_init %||% 1L) > 1L) {
    cli::cli_abort(c(
      "{.arg n_init} greater than one requires the native TMB engine.",
      "i" = "The Julia dispatch has its own optimizer and does not run gllvmTMB restarts.",
      ">" = "Use {.code n_init = 1L}, or fit with {.code engine = \"tmb\"}."
    ), class = "gllvmTMB_julia_unsupported_control")
  }
  if (identical(engine, "julia") &&
      isTRUE(control$svd_start_explicit) && isFALSE(control$svd_start)) {
    cli::cli_abort(c(
      "{.code svd_start = FALSE} requires the native TMB engine.",
      "i" = "The Julia dispatch has its own optimizer and does not consume gllvmTMB start settings.",
      ">" = "Omit {.arg svd_start}, or fit with {.code engine = \"tmb\"}."
    ), class = "gllvmTMB_julia_unsupported_control")
  }
  ## The remaining optimiser-shaped control fields are also never read by the
  ## Julia dispatch (#1347). A value that differs from the gllvmTMBcontrol()
  ## default is an explicit request that would be silently dropped, so refuse it.
  if (identical(engine, "julia")) {
    control_defaults <- gllvmTMBcontrol()
    ignored_control <- Filter(
      function(f) !identical(control[[f]], control_defaults[[f]]),
      c("optimizer", "optArgs", "init_jitter", "start_from", "se",
        "d_B", "d_W", "init_strategy", "start_method", "aghq", "aghq_ridge")
    )
    if (length(ignored_control) > 0L) {
      cli::cli_abort(c(
        "{.code engine = \"julia\"} does not support non-default {.fn gllvmTMBcontrol} settings: {.arg {ignored_control}}.",
        "i" = "The Julia dispatch has its own optimizer and standard errors, so a non-default value would be silently ignored.",
        ">" = "Omit them, or use {.code engine = \"tmb\"}."
      ), class = "gllvmTMB_julia_unsupported_control")
    }
  }
  ## Kept for anova()'s `formula` column; `formula` itself is rewritten below.
  user_formula <- formula
  structured_rho_capture <- .parse_structured_rho_formula(formula, trait_col = trait, strip = FALSE)
  if (!is.null(control$fixed_effect_priors) && !is.null(structured_rho_capture$spec)) {
    cli::cli_abort(c("Fixed-effect priors do not yet support structured source attenuation.",
      ">" = "Remove the structured source attenuation or omit the fixed-effect priors."),
      class = "gllvmTMB_fixed_prior_unsupported")
  }
  if (!is.null(control$kernel_psi_sd_prior) &&
      !is.null(structured_rho_capture$spec)) {
    cli::cli_abort(c(
      "{.arg kernel_psi_sd_prior} does not yet support structured source attenuation.",
      ">" = "Remove the structured attenuation term or omit the kernel Psi prior."
    ), class = "gllvmTMB_kernel_psi_prior_unsupported")
  }
  .structured_rho_dispatch_fence(structured_rho_capture$spec, engine = engine,
    integration = control$integration %||% "laplace", estimator = estimator,
    aghq = control$aghq %||% FALSE)
  formula <- structured_rho_capture$formula
  ## A spatial `rho` term reads the token right of `|` as its location
  ## column, so the "grouping token is ignored" warning must not fire for it.
  spatial_token_previous <- .gllvmTMB_spatial_token_consumed$token
  .gllvmTMB_set_spatial_token_consumed(structured_rho_capture$spec)
  on.exit({
    .gllvmTMB_spatial_token_consumed$token <- spatial_token_previous
  }, add = TRUE)
  if (isTRUE(REML) && !estimator_missing) {
    cli::cli_abort(c(
      "Do not combine an explicit {.arg estimator} with {.code REML = TRUE}.",
      ">" = "Omit {.arg estimator} to retain the existing Gaussian REML route, or set {.code REML = FALSE}."
    ), class = "gllvmTMB_estimator_reml_conflict")
  }
  if (identical(estimator, "mspl")) {
    if (!identical(engine, "tmb")) {
      .gllvmTMB_mspl_abort("{.code estimator = \"mspl\"} requires {.code engine = \"tmb\"}.")
    }
    if (isTRUE(REML)) {
      .gllvmTMB_mspl_abort("{.code estimator = \"mspl\"} cannot be combined with {.code REML = TRUE}.")
    }
    if (!identical(control$integration %||% "laplace", "laplace")) {
      .gllvmTMB_mspl_abort("{.code estimator = \"mspl\"} requires {.code integration = \"laplace\"}.")
    }
    if (!isFALSE(control$aghq %||% FALSE)) {
      .gllvmTMB_mspl_abort("{.code estimator = \"mspl\"} cannot be combined with AGHQ.")
    }
    if (isTRUE(control$aghq_ridge_explicit)) {
      .gllvmTMB_mspl_abort(c(
        "Do not combine {.code estimator = \"mspl\"} with an explicit loading ridge.",
        "i" = "The combination is an unvalidated hybrid estimator, not LA-MSPL."
      ))
    }
  }
  ## An opt-in integration route must never SILENTLY fall back to Laplace. The
  ## caller would get a fit that is not the one they asked for and no signal
  ## that it happened -- the exact failure `gllvmTMBcontrol()` already records
  ## for arguments that `...` used to swallow. So the fence is checked first,
  ## here, so an out-of-region request fails on its own terms before any
  ## parsing cost -- in particular `engine = "julia"`, which has no variational
  ## route at all. Loud and wrong-shaped beats quiet and wrong.
  ##
  ## Only `engine` is knowable at this point; `q`/`p`/`n`/family/link are not
  ## resolved until the formula and data have been parsed, so the fence is
  ## called a SECOND time inside `gllvmTMB_multi_fit()` with those values.
  integration_route <- control$integration %||% "laplace"
  if (!identical(integration_route, "va") &&
      identical(control$va_polish %||% TRUE, FALSE)) {
    cli::cli_abort(c(
      "{.arg va_polish} applies only to the VA integration route.",
      "i" = "Other routes do not run the VA secondary-solver sequence.",
      ">" = "Use {.code integration = \"va\"}, or leave {.arg va_polish} at its default."
    ), class = "gllvmTMB_unsupported_control")
  }
  if (!identical(integration_route, "laplace")) {
    .gllvmTMB_check_integration_fence(integration_route, engine = engine)
    ## `gllvmTMBcontrol()` admits only "laplace" and "va", so anything else here
    ## arrives from a hand-built control list rather than the documented API.
    ## Abort rather than fall through: an unrouted value must never reach the
    ## Laplace assembly and come back looking like the route that was asked for.
    if (!identical(integration_route, "va")) {
      cli::cli_abort(c(
        "{.arg integration} = {.val {integration_route}} is not a routed
         integration method.",
        "i" = "{.fn gllvmTMBcontrol} admits {.val laplace} and {.val va}.",
        ">" = "Use {.code integration = \"laplace\"} (the default)."
      ))
    }
    ## `integration = "va"` falls through to `gllvmTMB_multi_fit()`, which
    ## performs the data-aware fence check and dispatches to the variational
    ## engine. No-silent-fallback holds there too: that branch either returns a
    ## variational fit or aborts, and never builds the Laplace objective.
  }
  ci_method <- match.arg(ci_method)
  if (!is.null(control$kernel_psi_sd_prior) && !identical(ci_method, "none")) {
    cli::cli_abort(c(
      "{.arg ci_method} is not validated for kernel Psi prior fits.",
      "i" = "The fit reports a MAP estimate and local approximate posterior curvature only.",
      ">" = "Use {.code ci_method = 'none'} and inspect prior sensitivity."
    ), class = "gllvmTMB_kernel_psi_prior_inference_unsupported")
  }
  if (!is.null(control$residual_sd_prior) && !identical(ci_method, "none")) {
    cli::cli_abort(c(
      "{.arg ci_method} is not validated for prior-table residual-SD fits.",
      "i" = "The fit reports a MAP estimate and local approximate posterior curvature only.",
      ">" = "Use {.code ci_method = 'none'} and inspect prior sensitivity."
    ), class = "gllvmTMB_prior_table_residual_sd_inference_unsupported")
  }
  ci_defaults <- identical(ci_method, "none") &&
    is.numeric(ci_level) &&
    length(ci_level) == 1L &&
    isTRUE(all.equal(as.numeric(ci_level), 0.95)) &&
    is.numeric(ci_nboot) &&
    length(ci_nboot) == 1L &&
    isTRUE(all.equal(as.numeric(ci_nboot), 200)) &&
    is.numeric(ci_seed) &&
    length(ci_seed) == 1L &&
    isTRUE(all.equal(as.numeric(ci_seed), 0))
  if (!identical(engine, "julia") && !ci_defaults) {
    cli::cli_abort(c(
      "{.arg ci_method}, {.arg ci_level}, {.arg ci_nboot}, and {.arg ci_seed} are currently fit-time controls only for {.code engine = \"julia\"}.",
      ">" = "For native {.code engine = \"tmb\"} fits, fit the model first and call {.fn confint} with the desired method."
    ))
  }

  ## Resolve `weights = column` from `data` before the formal is used (glmmTMB).
  mc <- match.call(expand.dots = FALSE)
  if (!is.null(mc$weights)) {
    weights <- .gllvmTMB_eval_weights_call_arg(mc, data, parent.frame())
  }

  automatic_structured <- FALSE
  if (is.null(rank_candidates) && inherits(formula, "formula") &&
      length(formula) == 3L && is.call(formula[[2L]]) &&
      identical(formula[[2L]][[1L]], quote(traits))) {
    ntraits <- length(formula[[2L]]) - 1L
    auto_terms <- tryCatch(.lv_rank_terms(formula, ntraits, TRUE),
                           error = function(e) NULL)
    if (length(auto_terms) > 1L ||
        (length(auto_terms) == 1L && names(auto_terms) != "tip")) {
      generated <- .lv_auto_rank_candidates(auto_terms, formula, ntraits)
      if (length(generated)) {
        if ((nb1_restarts || count_restarts) && any(vapply(generated, function(rank) any(rank > 1L), logical(1L)))) {
          stop("The automatic rank grid includes a rank above one. ",
               if (count_restarts) {
                 "With count_restarts, supply rank_candidates of zero or one for both terms: two kernel_latent() terms for NB1, or phylo_latent() and latent() for zero-inflated NB2."
               } else {
                 "With nb1_restarts, supply rank_candidates of zero or one for both NB1 kernel terms."
               }, call. = FALSE)
        }
        if (delta_restarts && any(vapply(generated, function(rank) any(rank > 1L), logical(1L)))) {
          stop("The automatic rank grid includes a rank above one. Supply rank_candidates of zero or one for both delta Gamma terms.",
               call. = FALSE)
        }
        automatic_structured <- TRUE
        rank_candidates <- generated
        rank_criterion <- rank_criterion %||% "bic"
      }
    }
  }

  if ((nb1_restarts || count_restarts) && (is.null(rank_candidates) || !identical(rank_criterion, "blocked_cv"))) {
    stop(if (count_restarts) "count_restarts" else "nb1_restarts",
         " requires candidate ranks with blocked CV.", call. = FALSE)
  }
  if (delta_restarts && (is.null(rank_candidates) || !identical(rank_criterion, "blocked_cv"))) {
    stop("delta_restarts requires candidate ranks with blocked CV.", call. = FALSE)
  }
  if (gaussian_restarts && (is.null(rank_candidates) || !identical(rank_criterion, "blocked_cv"))) {
    stop("gaussian_restarts requires candidate ranks with blocked CV.", call. = FALSE)
  }
  if (!is.null(site_groups) && is.null(rank_candidates)) {
    stop("site_groups requires structured candidate ranks.", call. = FALSE)
  }
  # The named selector needs the user's wide formula and response columns.
  if (!is.null(rank_candidates) || !is.null(rank_folds)) {
    if (is.null(rank_candidates) || !is.character(rank_criterion) ||
        length(rank_criterion) != 1L || !rank_criterion %in% c("aic", "bic", "bic_sites", "blocked_cv")) {
      cli::cli_abort(
        "Supply {.arg rank_candidates} and choose {.arg rank_criterion} from {.val {c('aic', 'bic', 'bic_sites', 'blocked_cv')}}.",
        class = "gllvmTMB_rank_selection_bad_args"
      )
    }
    if (xor(rank_criterion == "blocked_cv", !is.null(rank_folds))) {
      cli::cli_abort(c(
        "{.arg rank_folds} is required with {.val blocked_cv} and unavailable for information criteria.",
        ">" = "Supply one fold label per row for blocked CV, or omit {.arg rank_folds} for AIC or BIC."
      ), class = "gllvmTMB_rank_selection_bad_args")
    }
    if (!identical(engine, "tmb") || !identical(estimator, "ml") || isTRUE(REML) || !is.null(weights)) {
      cli::cli_abort(c(
        "{.arg rank_candidates} requires unweighted native TMB maximum likelihood.",
        ">" = "Set {.code engine = 'tmb'}, {.code estimator = 'ml'}, and {.code REML = FALSE}, and omit {.arg weights}."
      ), class = "gllvmTMB_rank_selection_bad_args")
    }
    assertthat::assert_that(is.data.frame(data))
    unit <- .gllvmTMB_resolve_unit_alias(unit, site)
    if (is.null(unit) && !automatic_structured && !is.null(names(rank_candidates)) &&
        "site" %in% names(data)) {
      unit <- .gllvmTMB_resolve_unit_staged(unit, data)
    }
    forwarded <- setdiff(names(as.list(match.call())[-1L]),
                         c("formula", "data", "unit", "site", "family", "REML", "engine",
                           "estimator", "weights", "rank_candidates", "rank_criterion", "rank_folds", "max_candidates",
                           "nb1_restarts", "count_restarts", "gaussian_restarts", "site_groups",
                           "delta_restarts"))
    selector_args <- c(list(formula = formula, data = data, unit = unit, family = family,
                            ranks = rank_candidates, criterion = rank_criterion, folds = rank_folds,
                            nb1_restarts = nb1_restarts, count_restarts = count_restarts,
                            gaussian_restarts = gaussian_restarts, site_groups = site_groups,
                            delta_restarts = delta_restarts,
                            max_candidates = max_candidates %||% if (automatic_structured) 100L),
                       mget(forwarded, envir = environment(), inherits = FALSE))
    selection <- do.call(select_lv, selector_args)
    fit <- selection$selected_fit
    selection$selected_fit <- NULL
    if (is.null(fit)) {
      cli::cli_abort(c(
        "Rank selection returned no model fit.",
        ">" = "Inspect the condition's {.field rank_selection} field for the candidate table and diagnostics."
      ), class = "gllvmTMB_rank_selection_no_fit", rank_selection = selection)
    }
    fit$select_lv <- selection
    return(fit)
  }

  ## ---- Normalise lambda_constraint element names (B -> unit, W -> unit_obs).
  ## User-facing names match `level` argument naming; legacy `B`/`W` still
  ## accepted with a one-shot soft deprecation message. See
  ## R/normalise-lambda-constraint.R.
  lambda_constraint <- .normalise_lambda_constraint_names(lambda_constraint)

  ## ---- Design 08 Stage 2: traits(...) wide-format pre-pass --------------
  ## When the formula LHS is a `traits(...)` call expression, the user is
  ## supplying wide-format data (one row per individual, one column per
  ## trait). Pivot to long format internally via tidyr::pivot_longer(),
  ## rewrite the LHS to `.y_wide_`, expand compact wide RHS syntax
  ## (`1`, `x`, `latent(1 | g)`) into the long trait-stacked grammar
  ## (`0 + trait`, `(0 + trait):x`, latent(0 + trait | g), ...), and
  ## recurse into gllvmTMB() with the long-format data + formula.
  if (is_traits_lhs(formula)) {
    if (!identical(trait, "trait")) {
      cli::cli_abort(c(
        "Wide {.fn traits} input uses the synthetic response-column key {.field trait}.",
        "x" = "A non-default {.arg trait = {.val {trait}}} was supplied.",
        ">" = "Omit {.arg trait} for wide input and key {.arg column_data} by a column named {.field trait}."
      ), class = "gllvmTMB_traits_custom_trait_unsupported")
    }
    if (.traits_has_column_slope(formula[[3L]])) {
      cli::cli_abort(c(
        "Response-column slope helpers currently require long-format data.",
        "i" = "The slope term is indexed by the explicit response-column factor in the long data.",
        ">" = "Use a coefficient helper, which accepts wide data: {.code column_coef(0 + x | trait)} is the same model as {.code slope(x | trait)}. Or pivot to one row per (unit, trait) observation.",
        "i" = "With a coefficient helper, write a common fixed slope in wide data as {.code shared(x)}; a plain {.code x} gives each response column its own fixed slope."
      ), class = "gllvmTMB_column_slope_wide_unsupported")
    }
    .call_wide <- match.call()
    rewrite <- rewrite_traits_lhs(
      formula = formula,
      data = data,
      column_data = column_data,
      weights = weights,
      eval_env = environment(formula),
      missing = missing
    )
    family_long <- family
    if (is.list(family_long) && !inherits(family_long, "family")) {
      explicit_family_var <- attr(
        family_long,
        "family_var",
        exact = TRUE
      )
      if (is.null(explicit_family_var)) {
        family_names <- names(family_long)
        names_match_traits <-
          !is.null(family_names) &&
          length(family_names) == length(rewrite$trait_cols) &&
          !anyNA(family_names) &&
          all(nzchar(family_names)) &&
          setequal(family_names, rewrite$trait_cols)
        if (names_match_traits) {
          family_var <- ".family_wide_"
          while (family_var %in% names(rewrite$data_long)) {
            family_var <- paste0(".", family_var)
          }
          rewrite$data_long[[family_var]] <- factor(
            as.character(rewrite$data_long$trait),
            levels = rewrite$trait_cols
          )
          attr(family_long, "family_var") <- family_var
        }
      }
    }
    if (length(rewrite$cbind_traits)) {
      rewrite$data_long <- .traits_cbind_family_fixup(
        rewrite, family, family_long
      )
    }
    rewrite$data_long <- .traits_ordinal_codes(rewrite, data, family)
    attr(
      rewrite$data_long,
      ".gllvmTMB_traits_n_dropped_response"
    ) <- rewrite$n_dropped
    ## Wide row of each stacked cell, so a response-support error can name
    ## the rows of the supplied wide data (#1485).
    attr(
      rewrite$data_long,
      ".gllvmTMB_traits_source_row"
    ) <- rewrite$source_row
    ## Units that have a row in the wide data but no stacked cell (#1952).
    wide_unit <- unit %||% site %||% "site"
    all_na_units <- setdiff(
      .empty_factor_levels(rewrite$data_long[[wide_unit]]),
      .empty_factor_levels(data[[wide_unit]])
    )
    if (length(all_na_units)) {
      attr(rewrite$data_long, "gllvmTMB_all_na_units") <- all_na_units
    }
    recurse_args <- list(
      formula = rewrite$formula_long,
      data = rewrite$data_long,
      trait = trait,
      unit = unit,
      cluster2 = cluster2,
      family = family_long,
      weights = rewrite$weights_long,
      REML = REML,
      mesh = mesh,
      phylo_vcv = phylo_vcv,
      phylo_tree = phylo_tree,
      known_V = known_V,
      known_sigma_eps = known_sigma_eps,
      lambda_constraint = lambda_constraint,
      Xcoef_fixed = Xcoef_fixed,
      control = control,
      missing = missing,
      impute = impute,
      silent = silent,
      engine = engine,
      ci_method = ci_method,
      ci_level = ci_level,
      ci_nboot = ci_nboot,
      ci_seed = ci_seed,
      site = site,
      species = species,
      rank_criterion = rank_criterion,
      max_candidates = max_candidates
    )
    ## Keep genuinely omitted / NULL optional slots omitted in the recursive
    ## long-format call. Otherwise their resolved defaults would incorrectly
    ## appear to have been explicitly supplied by the caller.
    if (unit_obs_supplied) recurse_args$unit_obs <- unit_obs
    if (cluster_supplied) recurse_args$cluster <- cluster
    ## Preserve missing(estimator) through the wide-to-long recursion.  This is
    ## load-bearing for the legacy REML route: passing the default "ml"
    ## explicitly would turn an omitted estimator into an API conflict.
    if (!estimator_missing) recurse_args$estimator <- estimator
    ## Exact copies are judged on the wide rows the user supplied, weights
    ## included, before the stacked fit. The stacked rows are not checked: two
    ## wide rows can agree in one trait and differ in another.
    .gllvmTMB_warn_exact_copy_rows(
      formula, data, trait, wide_unit, unit_obs, cluster,
      weights = weights, known_V = known_V, response = rewrite$trait_cols,
      mesh = mesh
    )
    fit <- .gllvmTMB_no_copy_warning(do.call(gllvmTMB, recurse_args))
    ## Round-trip metadata: print method shows the wide form by default
    ## for readability; users who want to see the engine-level long form
    ## inspect fit$call_long_format directly.
    fit$call_wide <- .call_wide
    fit$call_long_format <- rewrite$formula_long
    fit$user_formula_text <- .gllvmTMB_formula_text(
      user_formula, auto_d = fit$select_lv$selected_d
    )
    fit$traits_meta <- list(
      trait_cols = rewrite$trait_cols,
      n_dropped = rewrite$n_dropped,
      source_row = rewrite$source_row,
      input_shape = "wide_data_frame"
    )
    return(fit)
  }

  ## `data` must be a data.frame before ANY of the grouping-argument checks
  ## below inspect it via `names(data)` -- on a non-data-frame `data`,
  ## `names()` returns NULL/something else, so `"site" %in% names(data)`
  ## silently evaluates FALSE rather than erroring, which let the #1196
  ## `unit` requirement below fire first with a misleading "unit is
  ## required" instead of the real "data is not a data.frame" complaint.
  assertthat::assert_that(is.data.frame(data))

  ## ---- Honour deprecated `site = ...` alias for `unit = ...` -------------
  ## The package was originally written for site × species data, so the
  ## between-unit grouping argument was named `site`. The unit × trait
  ## framing makes `unit` the more natural name (rows index *units* —
  ## sites, individuals, species, papers); `site` is now a deprecated
  ## alias that emits a one-shot soft warning and is forwarded to `unit`.
  unit <- .gllvmTMB_resolve_unit_alias(unit, site)
  ## #1196: `unit` has no default -- every dataset has its own natural
  ## sampling-unit column (site, individual, paper, ...) and guessing one
  ## silently risks fitting the wrong grouping. Mirrors the `unit_obs` /
  ## `cluster` NULL handling above: a required slot names itself rather
  ## than failing on a downstream `%in%` with an unhelpful message.
  ## Shared with `suggest_lambda_constraint()`/`suggest_lambda_constraints()`
  ## and `ridge_path()` via `.gllvmTMB_resolve_unit_staged()` (2026-09-02
  ## full-suite follow-up) -- see that function for the staged-rollout
  ## rationale.
  unit <- .gllvmTMB_resolve_unit_staged(unit, data)
  ## Engine-internal name remains `site` to avoid touching every line in
  ## the parser / TMB template / extractors. User-facing argument is `unit`.
  site <- unit

  temporal_spec <- list(active = FALSE)

  ## ---- Honour deprecated `species = ...` alias for `cluster = ...` -----
  ## The package was originally written for site × species data, so the
  ## third grouping slot was named `species`. The slot is generic — it is
  ## the third grouping factor, which activates phylogenetic random
  ## effects when the column matches `phylo_vcv` rownames or `phylo_tree`
  ## tip labels, and otherwise just provides a regular crossed/nested
  ## third grouping (e.g. `cluster = "population"` for 3-level personality
  ## data). `species` is now a deprecated alias that emits a one-shot
  ## soft warning and is forwarded to `cluster`.
  if (!is.null(species)) {
    if (!missing(cluster) && !identical(cluster, "species")) {
      cli::cli_abort(
        "Pass either {.arg cluster} or {.arg species}, not both. {.arg species} is the deprecated alias."
      )
    }
    cli::cli_inform(
      c(
        "!" = "{.arg species = ...} is a deprecated alias; use {.arg cluster = ...} instead.",
        "i" = "{.code gllvmTMB(cluster = {.val {species}}, ...)}",
        ">" = "Internally, both names map to the same third grouping factor (used for phylogenetic random effects when the column matches phylo_vcv rownames)."
      ),
      .frequency = "once",
      .frequency_id = "gllvmTMB-species-deprecation"
    )
    cluster <- species
  }
  ## Engine-internal name remains `species` to avoid touching every line
  ## in the parser / TMB template / extractors. User-facing argument is
  ## `cluster`.
  species <- cluster

  # Route the ordinary automatic rank before building the engine formula.
  # Wide input reaches this point through its normal long-format recursion.
  auto <- .gllvmTMB_scan_auto_d(formula)
  if (length(auto$invalid_latent_d)) {
    cli::cli_abort(c(
      "{.arg d} in {.fn latent} must be a whole number >= 1 or the string {.val auto}.",
      "x" = "Found {.val {auto$invalid_latent_d}}.",
      ">" = "Set a positive integer such as {.code d = 1} for a fixed rank."
    ), class = "gllvmTMB_latent_d_invalid")
  }
  if (auto$latent_auto > 1L) {
    cli::cli_abort(c(
      "Only one ordinary {.fn latent} term can use {.code d = 'auto'}.",
      ">" = "Set numeric ranks on the latent terms to fit this formula."
    ), class = "gllvmTMB_auto_d_multiple")
  }
  if (length(auto$other_auto)) {
    cli::cli_abort(c(
      "{.code d = 'auto'} is only supported on the ordinary {.fn latent} term.",
      "x" = "Found it on {.fn {unique(auto$other_auto)}}.",
      ">" = "Set numeric ranks on the indicated terms."
    ), class = "gllvmTMB_auto_d_unsupported_term")
  }
  if (!is.null(rank_criterion) &&
      (auto$latent_auto != 1L || length(rank_criterion) != 1L ||
       !rank_criterion %in% c("aic", "bic", "bic_sites"))) {
    cli::cli_abort("Supply {.arg rank_candidates} or use {.code d = 'auto'} with AIC or BIC.",
                   class = "gllvmTMB_rank_selection_bad_args")
  }
  if (auto$latent_auto == 1L) {
    if (auto$total_latent > 1L || length(auto$source_latent_found) || auto$temporal_found) {
      cli::cli_abort(c(
        "{.code d = 'auto'} needs exactly one {.fn latent} term and no structured latent or temporal terms.",
        ">" = "Set fixed numeric ranks on the latent terms to fit this formula."
      ), class = "gllvmTMB_auto_d_unsupported_formula")
    }
    n_traits <- length(unique(stats::na.omit(data[[trait]])))
    if (n_traits < 1L) {
      cli::cli_abort(c(
        "{.code d = 'auto'} needs a trait column with observed levels.",
        ">" = "Pass the name of the measured trait column as {.arg trait}, or give a wide {.fn traits} response."
      ), class = "gllvmTMB_auto_d_no_traits")
    }
    d_max <- min(5L, n_traits - 1L)
    if (d_max < 1L) {
      cli::cli_abort(c(
        "{.code d = 'auto'} requires at least two traits.",
        ">" = "Supply at least two measured traits to compare ranks, or remove the latent term for a single-trait fit."
      ), class = "gllvmTMB_auto_d_dmax_too_small")
    }
    if (!is.null(max_candidates) &&
        (!is.numeric(max_candidates) || length(max_candidates) != 1L ||
         is.na(max_candidates) || max_candidates < d_max ||
         (is.finite(max_candidates) && max_candidates != floor(max_candidates)))) {
      stop("max_candidates must permit the ", d_max, " ranks in the ordinary auto search.",
           call. = FALSE)
    }
    selector_args <- list(formula = formula, data = data, d_max = d_max, criterion = rank_criterion %||% "bic_sites",
                          trait = trait, unit = unit, cluster2 = cluster2, family = family,
                          weights = weights, REML = REML, mesh = mesh, phylo_vcv = phylo_vcv,
                          phylo_tree = phylo_tree, known_V = known_V, known_sigma_eps = known_sigma_eps,
                          lambda_constraint = lambda_constraint, Xcoef_fixed = Xcoef_fixed,
                          control = control, missing = missing, impute = impute, silent = silent,
                          engine = engine, ci_method = ci_method, ci_level = ci_level,
                          ci_nboot = ci_nboot, ci_seed = ci_seed, column_data = column_data)
    if (unit_obs_supplied) selector_args$unit_obs <- unit_obs
    if (cluster_supplied || species_alias_supplied) selector_args$cluster <- cluster
    if (!estimator_missing) selector_args$estimator <- estimator
    selection <- do.call(select_lv, selector_args)
    fit <- selection$selected_fit
    selection$selected_fit <- NULL
    selection$fits <- NULL
    fit$select_lv <- selection
    cli::cli_inform(
      "{.code latent(d = 'auto')}: chose d = {selection$selected_d} by {selection$criterion} over d = 1:{d_max}. Intervals are conditional on the chosen d. See {.code fit$select_lv}."
    )
    return(fit)
  }

  ## Rows that are exact copies of another row are fitted, with one warning for
  ## the whole fit (in place of the refusals of #1907 and #1951).
  .gllvmTMB_warn_exact_copy_rows(
    formula, data, trait, unit, unit_obs, cluster,
    weights = weights, known_V = known_V, mesh = mesh
  )

  ## #1752: a documented one-grouping kernel call names its own grouping
  ## (`kernel_indep(unit, K = K)`) and does not pass `cluster`. The dense
  ## kernel reuses the cluster slot, so an omitted cluster must be that
  ## grouping. Otherwise the default `"species"` column is a placeholder
  ## and `K` is checked as if it were a phylogenetic VCV. An explicit
  ## `cluster` (the replicated `?kernel_latent` example) is left alone.
  if (((!cluster_supplied && !species_alias_supplied) || identical(engine, "julia")) &&
      is.data.frame(data)) {
    kernel_groups <- .gllvmTMB_kernel_bare_groups(formula)
    groups <- unique(kernel_groups$group)
    if (length(groups) > 1L && identical(engine, "julia")) {
      cli::cli_abort(c(
        "Named kernels on different grouping columns require the native TMB engine.",
        ">" = "Use {.code engine = 'tmb'}. Supply a fixed positive {.arg known_sigma_eps} only for Gaussian responses."
      ), class = "gllvmTMB_crossed_kernel_unsupported")
    }
    if (length(groups) == 1L && !cluster_supplied && !species_alias_supplied) {
      group <- groups[[1L]]
      if (!group %in% names(data)) {
        cli::cli_abort(c(
          "{.fn {kernel_groups$fn[[1L]]}} groups by {.field {group}}, which is not a column in {.arg data}.",
          ">" = "Name the column whose levels match {.code rownames(K)}, or pass that column as {.arg cluster}."
        ), class = "gllvmTMB_kernel_grouping")
      }
      cluster <- group
      species <- group
    }
  }

  ## #1765: omitted `cluster` on animal_* adopts the grouping named in the
  ## keyword (sibling of #1752 for kernel_*). Phylo and kernel blocks above
  ## are unchanged; phylogenetic keywords stay on their own path.
  if (!cluster_supplied && !species_alias_supplied && is.data.frame(data)) {
    animal_groups <- .gllvmTMB_animal_bare_groups(formula)
    if (nrow(animal_groups) > 0L) {
      groups <- unique(animal_groups$group)
      if (length(groups) > 1L) {
        cli::cli_abort(c(
          "The {.fn animal_*} terms name more than one grouping column ({.val {groups}}), and {.arg cluster} was not given.",
          "i" = "Relatedness inputs are aligned to one grouping column.",
          ">" = "Pass {.arg cluster} equal to the column whose levels match {.code rownames(A)} / the pedigree {.code id} column."
        ), class = "gllvmTMB_animal_grouping")
      }
      group <- groups[[1L]]
      if (!group %in% names(data)) {
        cli::cli_abort(c(
          "{.fn {animal_groups$fn[[1L]]}} groups by {.field {group}}, which is not a column in {.arg data}.",
          ">" = "Rename the column or pass it as {.arg cluster}."
        ), class = "gllvmTMB_animal_grouping")
      }
      cluster <- group
      species <- group
    }
  }

  ## #1766: omitted `cluster` on phylo_* adopts the species column named in the
  ## keyword (sibling of #1752 / #1765). Kernel and animal resolution run first.
  ## Bar-form markers (`phylo_latent(0 + trait | taxon, ...)`) use the RHS of
  ## the bar via `.gllvmTMB_phylo_bare_groups(..., bar_fallback = TRUE)`.
  if (!cluster_supplied && !species_alias_supplied && is.data.frame(data)) {
    phylo_groups <- .gllvmTMB_phylo_bare_groups(formula)
    if (nrow(phylo_groups) > 0L) {
      groups <- unique(phylo_groups$group)
      if (length(groups) > 1L) {
        cli::cli_abort(c(
          "The {.fn phylo_*} terms name more than one grouping column ({.val {groups}}), and {.arg cluster} was not given.",
          "i" = "Tree / VCV rownames must align to one grouping column.",
          ">" = "Pass {.arg cluster} equal to the column whose levels match the phylogeny tips."
        ), class = "gllvmTMB_phylo_grouping")
      }
      group <- groups[[1L]]
      if (!group %in% names(data)) {
        cli::cli_abort(c(
          "{.fn {phylo_groups$fn[[1L]]}} groups by {.field {group}}, which is not a column in {.arg data}.",
          ">" = "Rename the column or pass it as {.arg cluster}."
        ), class = "gllvmTMB_phylo_grouping")
      }
      cluster <- group
      species <- group
    }
  }

  ## ---- Phase L Stage 2 (2026-05-08): soft-deprecate global phylo args ---
  ## The canonical syntax (Phase L Stage 1) is to pass `tree = ...` /
  ## `vcv = ...` *inside* each phylo_*() keyword in the formula, e.g.
  ## `phylo_latent(species, d = 2, tree = tree)`. The older outer
  ## arguments `phylo_tree =` / `phylo_vcv =` to gllvmTMB() continue to
  ## work for backward compatibility but emit a one-shot soft warning
  ## per session pointing at the in-keyword form. See
  ## docs/design/04-random-effects.md for the current contract.
  if (!is.null(phylo_tree)) {
    cli::cli_inform(
      c(
        "!" = "{.arg phylo_tree = ...} as a global argument to {.fun gllvmTMB} is deprecated.",
        "i" = "Pass {.code tree = ...} inside the phylo_*() keyword instead, e.g. {.code phylo_latent(species, d = 2, tree = tree)}.",
        ">" = "The legacy global path still works; the in-keyword syntax avoids silent index/order mismatch."
      ),
      .frequency = "once",
      .frequency_id = "gllvmTMB-phylo_tree-global-deprecation"
    )
  }
  if (!is.null(phylo_vcv)) {
    cli::cli_inform(
      c(
        "!" = "{.arg phylo_vcv = ...} as a global argument to {.fun gllvmTMB} is deprecated.",
        "i" = "Pass {.code vcv = ...} inside the phylo_*() keyword instead, e.g. {.code phylo_scalar(species, vcv = Cphy)}.",
        ">" = "Prefer {.code tree = ...} where you have a phylo object: it triggers the sparse-A^{-1} path (~24x faster at n_species = 1000)."
      ),
      .frequency = "once",
      .frequency_id = "gllvmTMB-phylo_vcv-global-deprecation"
    )
  }
  ## `unit_obs` is the user's chosen within-unit (replicate) grouping
  ## column. The engine uses whatever name the user passed (default
  ## "site_species" for the legacy site × species data layout). If the
  ## column doesn't exist and `unit_obs` is the default, the engine
  ## will synthesise it from `unit` × `species` further down.
  if (!identical(unit_obs, "site_species") && !unit_obs %in% names(data)) {
    cli::cli_abort(c(
      "{.arg unit_obs = {.val {unit_obs}}} is not a column in {.arg data}.",
      ">" = "If you don't have a within-unit replicate column, omit {.arg unit_obs}; the engine will synthesise the default {.field site_species} from {.arg unit} and {.arg species}."
    ))
  }

  ## ---- Validate input ----------------------------------------------------
  ## `is.data.frame(data)` now runs earlier (see the comment above the
  ## `site =`/`unit =` alias block) so it fires before the #1196 `unit`
  ## requirement, whose own `"site" %in% names(data)` check silently
  ## returns FALSE (not an error) for a non-data-frame `data` -- that
  ## masked the real "not a data.frame" complaint behind an unrelated
  ## "unit is required" one (found in the full suite, 2026-09-02).
  if (!trait %in% names(data)) {
    cli::cli_abort(c(
      "{.arg trait = {.val {trait}}} is not a column in {.arg data}.",
      "i" = "Pass the name of the column that identifies which trait each row belongs to."
    ))
  }
  if (!site %in% names(data)) {
    cli::cli_abort(c(
      "{.arg unit = {.val {site}}} is not a column in {.arg data}.",
      "i" = "Pass the name of the column that identifies the between-unit grouping (site, individual, paper, ...)."
    ))
  }
  if (!is.factor(data[[trait]])) {
    data[[trait]] <- factor(data[[trait]])
  }
  ## Levels of each wide traits() column (NULL for long data). Read before the
  ## steps below, which can rebuild `data` and lose the attribute.
  trait_levels <- attr(data, ".gllvmTMB_trait_levels", exact = TRUE)
  inherited_column_vars <- attr(data, "gllvmTMB_column_vars") %||% character()
  prepared_column_data <- .column_data_prepare(
    column_data = column_data,
    trait_col = trait,
    trait_levels = levels(data[[trait]]),
    row_data_names = names(data)
  )
  if (!is.null(prepared_column_data)) {
    data <- .column_data_join(data, prepared_column_data, trait)
  }
  column_vars <- unique(c(
    inherited_column_vars,
    attr(data, "gllvmTMB_column_vars") %||% character()
  ))
  reserved_column_vars <- intersect(
    column_vars,
    unique(stats::na.omit(c(site, unit_obs, species, cluster2)))
  )
  if (length(reserved_column_vars)) {
    .column_data_abort(c(
      "{.arg column_data} fields cannot be grouping columns: {.field {reserved_column_vars}}.",
      "i" = "Response-column metadata are fixed-effect metadata only; rename these fields."
    ))
  }
  if (!is.factor(data[[site]])) {
    data[[site]] <- factor(data[[site]])
  }
  if (species %in% names(data)) {
    if (!is.factor(data[[species]])) data[[species]] <- factor(data[[species]])
  } else {
    ## site-level data (e.g. Stage 6 stage-2): synthesise a species column
    ## so downstream code paths still have the column to reference, but it
    ## carries no information.
    data[[species]] <- factor(rep("placeholder", nrow(data)))
  }

  ## A within-unit grouping factor is needed for W-tier terms. The
  ## column name is whatever the user passed via `unit_obs` (default
  ## "site_species"). If the user accepted the default and the column
  ## isn't there, synthesise it from unit × species.
  if (!unit_obs %in% names(data)) {
    if (identical(unit_obs, "site_species")) {
      data$site_species <- factor(paste(
        data[[site]],
        data[[species]],
        sep = "_"
      ))
    }
    ## else: the user passed a custom name we already validated above,
    ## so this branch is unreachable for non-default `unit_obs`.
  }
  if (!is.factor(data[[unit_obs]])) {
    data[[unit_obs]] <- factor(data[[unit_obs]])
  }

  ## Design 131: validate and unwrap shared fixed effects, then parse
  ## response-column coefficient markers. All five public sources are rewritten
  ## below into their admitted matrix-normal / projected-SPDE engine routes;
  ## any future reserved source still meets the fail-closed engine fence.
  structured_rho_capture <- .parse_structured_rho_formula(formula, trait_col = trait)
  formula <- structured_rho_capture$formula
  .column_data_assert_fixed_only(formula[[3L]], column_vars)
  if (.shared_marker_active(environment(formula))) {
    formula[[3L]] <- .shared_rewrite(
      formula[[3L]],
      row_vars = setdiff(names(data), column_vars),
      column_vars = column_vars,
      response_vars = all.vars(formula[[2L]]),
      unwrap = TRUE
    )
  }
  .column_data_assert_not_trait_aliased(formula, trait, column_vars)
  column_coef_spec <- .parse_column_coef_formula(
    formula = formula,
    trait_col = trait,
    row_vars = setdiff(names(data), column_vars),
    column_vars = column_vars,
    response_vars = all.vars(formula[[2L]])
  )
  if (!is.null(column_coef_spec)) {
    .column_coef_assert_gaussian_family(family, column_coef_spec$helper)
    .column_coef_assert_no_overlap(formula, data, trait, column_coef_spec)
    if (!column_coef_spec$helper %in%
        c("column_coef", "phylo_coef", "animal_coef", "kernel_coef",
          "spatial_coef")) {
      .column_coef_engine_fence(column_coef_spec)
    }
  }

  ## Capture temporal syntax after the wide/data pre-passes, immediately
  ## before generic desugaring. This keeps model-frame construction from ever
  ## attempting to evaluate the formula marker.
  temporal_capture <- .parse_temporal_latent_formula(formula, data, trait_col = trait)
  temporal_spec <- temporal_capture$spec
  if (isTRUE(temporal_spec$active)) {
    temporal_fn <- paste0("temporal_", temporal_spec$mode)
    if (!identical(engine, "tmb") || isTRUE(REML) || !identical(estimator, "ml") ||
        !identical(family$family, "gaussian") || !identical(family$link, "identity")) {
      cli::cli_abort(c("{.fn {temporal_fn}} currently requires the native Gaussian identity-link ML route.", ">" = "Use the Gaussian identity-link ML temporal workflow."))
    }
    if (!identical(control$integration %||% "laplace", "laplace") ||
        !isFALSE(control$aghq %||% FALSE)) {
      cli::cli_abort(c(
        "{.fn {temporal_fn}} currently requires native TMB Laplace integration.",
        "i" = "Variational integration and adaptive Gauss-Hermite quadrature have iid latent-score algorithms.",
        ">" = "Use {.code gllvmTMBcontrol(integration = \"laplace\", aghq = FALSE)}."
      ))
    }
    if (!is.null(known_V) || !is.null(mesh) || !is.null(phylo_vcv) ||
        !is.null(phylo_tree) || !is.null(column_coef_spec) ||
        !is.null(structured_rho_capture$spec)) {
      cli::cli_abort(c(
        "{.fn {temporal_fn}} cannot be combined with another covariance provider in this version.",
        ">" = "Use one temporal intercept block with fixed effects only."
      ))
    }
    formula <- temporal_capture$formula
    data <- temporal_capture$data
    temporal_spec$unit_col <- site
    ## The temporal labels are public metadata and may differ from `unit`.
    ## The partition condition is deferred until ordinary covariance terms
    ## have been parsed: a temporal-only model has no stable-unit component to
    ## constrain.
    same_partition <- function(left, right) {
      left <- as.character(left)
      right <- as.character(right)
      all(vapply(split(right, left), function(x) length(unique(x)) == 1L,
        logical(1))) &&
        all(vapply(split(left, right), function(x) length(unique(x)) == 1L,
          logical(1)))
    }
    temporal_spec$same_unit_partition <- same_partition(
      data[[temporal_spec$series_col]], data[[site]]
    )
    if (isTRUE(unit_obs_supplied) && unit_obs %in% names(data)) {
      unit_per_unit_obs <- tapply(
        as.character(data[[site]]), data[[unit_obs]],
        function(x) length(unique(x))
      )
      if (any(unit_per_unit_obs != 1L)) {
        cli::cli_abort(c("Each {.arg unit_obs} level must be nested inside one {.arg unit} level.", ">" = "Use a unit_obs identifier nested within unit."))
      }
    }
  }

  ## ---- Multinomial response expansion (Design 83) ----------------------
  ## Expand a multinomial() response into K-1 category-contrast pseudo-trait
  ## rows BEFORE desugar/parse so the ordinary trait grammar builds the
  ## per-category fixed-effect design. No-op for non-multinomial families.
  .mn_expand <- expand_multinomial_response(
    formula, data, family, trait_col = trait, trait_levels = trait_levels
  )
  data   <- .mn_expand$data
  family <- .mn_expand$family
  trait_levels <- .mn_expand$trait_levels %||% trait_levels
  .assert_ordinal_order_known(formula, data, family)

  ## ---- Desugar brms-style sugar (phylo / gr / meta) ---------------------
  if (!is.null(column_coef_spec)) {
    formula[[3L]] <- if (identical(column_coef_spec$helper, "column_coef")) {
      .column_coef_rewrite_iid(formula[[3L]], column_coef_spec)
    } else if (identical(column_coef_spec$helper, "animal_coef")) {
      .column_coef_rewrite_fixed_animal(
        formula[[3L]], column_coef_spec, data = data,
        envir = environment(formula)
      )
    } else if (identical(column_coef_spec$helper, "kernel_coef")) {
      .column_coef_rewrite_kernel(formula[[3L]], column_coef_spec)
    } else if (identical(column_coef_spec$helper, "spatial_coef")) {
      .column_coef_rewrite_spatial(formula[[3L]], column_coef_spec)
    } else if (identical(column_coef_spec$rho_mode, "fixed")) {
      .column_coef_rewrite_fixed_phylo(
        formula[[3L]], column_coef_spec, data = data,
        envir = environment(formula)
      )
    } else {
      .column_coef_rewrite_estimated_phylo(formula[[3L]], column_coef_spec)
    }
  }
  ## Keep the keywords as written: desugaring maps them onto shared engine
  ## terms, and a refusal must name the one the user typed (#1937).
  structured_keywords <- .structured_keywords_written(formula)
  formula <- desugar_brms_sugar(
    formula,
    trait_col = trait,
    envir = environment(formula)
  )

  ## ---- Detect covariance-structure terms (Stages 2-4) --------------------
  has_covstruct <- detect_covstruct_terms(formula)
  unsupported <- setdiff(
    has_covstruct,
    c(
      "rr",
      "diag",
      "propto",
      "equalto",
      "spde",
      "phylo_rr",
      "phylo_slope",
      "re_int"
    )
  )
  if (length(unsupported) > 0) {
    cli::cli_abort(c(
      "Covariance-structure terms not yet supported:",
      "x" = "Found {.fn {unsupported}} in formula.",
      ">" = "{.fn exp}/{.fn gau}/{.fn ar1}/{.fn ou}/{.fn cs}/{.fn toep}/{.fn us} are not in scope; use {.fn spde} for fast spatial fields."
    ))
  }
  ## A formula with no covstruct keyword still routes through the
  ## multivariate engine (parsed has empty re_int / rr / diag / spde
  ## blocks). Earlier versions dispatched these to sdmTMB() with
  ## spatial = "off"; that path is removed in 0.2.0 because the
  ## single-response sdmTMB() engine is no longer bundled.
  parsed <- parse_multi_formula(formula, trait_col = trait)
  parsed$structured_keywords <- structured_keywords
  if (isTRUE(temporal_spec$active)) {
    has_stable_unit_component <- any(vapply(parsed$covstructs, function(cs) {
      identical(all.vars(cs$group), site)
    }, logical(1)))
    if (has_stable_unit_component && !isTRUE(temporal_spec$same_unit_partition)) {
      cli::cli_abort(c(
        "The temporal {.code series} column must have the same partition as {.arg unit} when a stable unit covariance component is included.",
        "i" = "Temporal states are separate from ordinary units, but the two components must index the same stable entities.",
        ">" = "Use matching unit groups, even when their labels differ, or omit the stable-unit covariance component."
      ))
    }
  }
  if (!is.null(structured_rho_capture$spec)) {
    parsed$structured_rho <- structured_rho_capture$spec
  }
  ## An explicitly named optional grouping slot is useful only when a
  ## covariance keyword routes through it.  Warn at the R boundary rather than
  ## changing the assembled TMB inputs: unused slots remain exactly the same
  ## harmless historical defaults they were before this diagnostic.
  ## Most covariance keywords consume their grouping column on the right of
  ## `|`, but kernel / phylogenetic terms can carry it on the parsed left-hand
  ## side (for example, `kernel_indep(species, K = K)`).  Both sides therefore
  ## count as use of an explicitly supplied optional slot.
  covstruct_columns <- unique(unlist(lapply(parsed$covstructs, function(cs) {
    c(all.vars(cs$lhs), all.vars(cs$group))
  }), use.names = FALSE))
  if (!is.null(parsed$structured_rho) && parsed$structured_rho$status == "estimated") {
    # Replicate-vector identity is an actual admission input for estimated
    # source strength even without an ordinary covariance term on unit_obs.
    covstruct_columns <- union(covstruct_columns, unit_obs)
  }
  unused_slots <- c(
    if (unit_obs_supplied && !unit_obs %in% covstruct_columns) "unit_obs",
    if (cluster_supplied && !cluster %in% covstruct_columns) "cluster"
  )
  if (length(unused_slots) > 0L) {
    cli::cli_warn(c(
      "Unused optional grouping argument(s): {.field {unused_slots}}.",
      "i" = "No formula covariance keyword uses {cli::cli_vec(unused_slots)}.",
      ">" = "Remove the unused optional grouping argument(s), or use its column in a covariance keyword."
    ))
  }
  ## #1196: a plain random-effect grouping column whose VALUES are
  ## identical to the trait column collides with the fixed per-trait
  ## intercepts (`0 + trait`) -- every random level ends up pinned to one
  ## trait's worth of data, which is a silent fixed/random intercept
  ## collision rather than a useful random effect. Scoped to the
  ## intercept-only covstruct kinds that take a real `lhs | group` bar
  ## (`latent`/`indep`/`dep`/`unique`/`scalar` desugar to
  ## `rr`/`diag`/`propto`/`equalto`). `phylo_slope`/`slope`/`kernel_slope`/
  ## `spatial_slope` are excluded because grouping by `trait` is their
  ## intended, supported response-column-slope form.
  ##
  ## A group symbol whose NAME is literally the trait column is also
  ## excluded outright (not just `phylo_rr`, which was the first case
  ## found): several desugar rewrites -- `phylo_rr`'s bare-species form,
  ## AND `animal_scalar()`/`phylo_scalar()`'s `common = TRUE` collapse to
  ## `propto(0 + species | trait, Ainv)` (found via testing R7's animal_*
  ## examples) -- manufacture a SYNTHETIC literal `trait` symbol as
  ## `$group` that is an engine marker, not a user-chosen column; comparing
  ## `data[["trait"]]` to itself is trivially a false "collision" for any
  ## covstruct kind that pattern reaches, not just `phylo_rr`.
  if (trait %in% all.vars(parsed$fixed)) {
    trait_values <- as.character(data[[trait]])
    collision_kinds <- c("rr", "diag", "propto", "equalto")
    colliding_group_cols <- unique(unlist(lapply(parsed$covstructs, function(cs) {
      if (!cs$kind %in% collision_kinds) {
        return(NULL)
      }
      grp_vars <- all.vars(cs$group)
      if (length(grp_vars) != 1L || !grp_vars %in% names(data)) {
        return(NULL)
      }
      if (identical(grp_vars, trait) || identical(grp_vars, "trait")) {
        return(NULL)
      }
      if (identical(as.character(data[[grp_vars]]), trait_values)) grp_vars else NULL
    })))
    if (length(colliding_group_cols) > 0L) {
      cli::cli_abort(c(
        "A random-effect grouping column is identical to {.arg trait = {.val {trait}}}.",
        "i" = "{.field {colliding_group_cols}} takes exactly the same values as {.var {trait}}, so its random effect collides with the fixed per-trait intercepts.",
        ">" = "Use a response-column coefficient helper instead (e.g. {.code column_coef(0 + x | trait)}, {.code phylo_coef(0 + x | trait, tree = tree, rho = 1)}), or group by a different column."
      ))
    }
  }
  ## ---- Phase 2a: validate mi() BEFORE any model.frame on parsed$fixed ----
  ## drop_missing_response_rows() (below) builds a model.frame on parsed$fixed.
  ## For an invalid mi() term (e.g. mi(log(x)), mi(x):z) the parser leaves the
  ## expression verbatim in parsed$fixed, so model.frame would fail with an
  ## opaque "could not find function mi" before the missing-predictor guards
  ## run. gll_prepare_mi_setup is data-free; running it here fires the precise
  ## loud guards first. The result is recomputed (cheaply) inside the fit.
  invisible(gll_prepare_mi_setup(parsed$mi_rhs, impute, missing))
  ## Snapshot the pre-drop data so the fit can report original-row accounting
  ## (fit$data_original) regardless of the response mode.
  traits_n_dropped_response <- attr(
    data,
    ".gllvmTMB_traits_n_dropped_response",
    exact = TRUE
  ) %||% 0L
  attr(data, ".gllvmTMB_traits_n_dropped_response") <- NULL
  traits_source_row <- attr(data, ".gllvmTMB_traits_source_row", exact = TRUE)
  attr(data, ".gllvmTMB_traits_source_row") <- NULL
  data_original <- data
  observed_response <- drop_missing_response_rows(
    fixed_formula = parsed$fixed,
    data = data,
    weights = weights,
    missing = missing,
    trait_col = trait
  )
  data <- observed_response$data
  ## Kept on the fit's data so that a refit of `fit$data` sees them too.
  attr(data, ".gllvmTMB_trait_levels") <- trait_levels
  weights <- observed_response$weights
  weights <- normalise_weights(
    weights = weights,
    response_shape = "long",
    n_obs = nrow(data)
  )
  ## ---- engine = "julia": route to the GLLVModels.jl bridge ----------------
  ## `parsed` already reflects the desugared user grammar, so the Julia path
  ## interprets latent/dep/indep/unique exactly as the TMB engine does. The
  ## dispatch maps the unconstrained-ordination core and errors loudly on
  ## anything the bridge does not yet cover (R/julia-bridge.R).
  if (identical(engine, "julia")) {
    ## The bridge marshals `parsed$fixed` only, and the offset is deliberately
    ## held out of that formula. Passing an offset through would therefore
    ## drop it from the whole fit with no error -- the silent-offset failure
    ## (#807) one level earlier in the pipeline -- so refuse instead.
    if (!is.null(parsed$offset_expr))
      cli::cli_abort(c(
        "{.code engine = \"julia\"} does not support {.fn offset} terms.",
        "i" = "The GLLVModels.jl bridge has no offset in its linear predictor, so the term would be dropped from the fit rather than applied.",
        ">" = "Use the default {.code engine = \"tmb\"} for a model with an offset."
      ))
    ## The bridge reads `weights` only as binomial trial counts (N). For any
    ## other family it would be dropped without a word (#1347), so refuse.
    if (!is.null(weights)) {
      julia_fam <- .gllvm_julia_family(family)
      if (!all(julia_fam %in% .GLLVM_JULIA_BINOMIAL_FAMILIES))
        cli::cli_abort(c(
          "{.code engine = \"julia\"} does not support {.arg weights} for non-binomial families.",
          "i" = "The GLLVModels.jl bridge uses {.arg weights} only as binomial trial counts, so they would be dropped from the fit rather than applied.",
          ">" = "Use the default {.code engine = \"tmb\"} for weighted non-binomial models."
        ), class = "gllvmTMB_julia_unsupported_weights")
    }
    ## `REML`, `lambda_constraint` and `known_V` are not forwarded to
    ## gllvm_julia_fit(), so each would be dropped and an ML / unconstrained /
    ## no-known-V fit returned without a word (#1347). Refuse them instead.
    ## `cluster2`, `phylo_vcv`, `phylo_tree`, `mesh` and a modelled missing
    ## predictor are likewise never forwarded; a structured term that would use
    ## them is already gated in the dispatch, but supplied alone they were
    ## accepted and dropped (#1347).
    julia_dropped_args <- c(
      if (isTRUE(REML)) "REML",
      if (!is.null(lambda_constraint)) "lambda_constraint",
      if (!is.null(known_V)) "known_V",
      if (!is.null(cluster2)) "cluster2",
      if (!is.null(phylo_vcv)) "phylo_vcv",
      if (!is.null(phylo_tree)) "phylo_tree",
      if (!is.null(mesh)) "mesh",
      if (identical(missing$predictor, "model")) "missing = miss_control(predictor = \"model\")"
    )
    if (length(julia_dropped_args) > 0L)
      cli::cli_abort(c(
        "{.code engine = \"julia\"} does not support {.arg {julia_dropped_args}}.",
        "i" = "The GLLVModels.jl bridge does not receive these arguments, so the fit would silently ignore them.",
        ">" = "Use the default {.code engine = \"tmb\"}, or omit them."
      ), class = "gllvmTMB_julia_unsupported_arg")
    return(.gllvmTMB_julia_dispatch(
      parsed         = parsed,
      data           = data,
      trait          = trait,
      unit_internal  = site,
      family         = family,
      weights        = weights,
      REML           = REML,
      Xcoef_fixed    = Xcoef_fixed,
      ci_method      = ci_method,
      ci_level       = ci_level,
      ci_nboot       = ci_nboot,
      ci_seed        = ci_seed,
      julia_bridge   = isTRUE(control$julia_bridge),
      call           = match.call()
    ))
  }
  ## Refuse unit levels that were already empty in the supplied data (#1952).
  ## Any level still empty here lost its rows because every response is NA.
  ## Only a latent() / indep() / dep() term on the unit gives such a level a
  ## score, so a model without one (for example phylogenetic terms only, with
  ## the levels taken from the tree) is left alone.
  has_unit_tier <- any(vapply(parsed$covstructs, function(cs) {
    cs$kind %in% c("rr", "diag") && identical(deparse(cs$group), site)
  }, logical(1)))
  if (has_unit_tier) .abort_empty_unit_levels(data_original, site)
  attr(data, "gllvmTMB_all_na_units") <- .empty_factor_levels(data[[site]])
  fit_once <- function(.control) gllvmTMB_multi_fit(
    parsed,
    data,
    trait = trait,
    site = site,
    species = species,
    cluster2 = cluster2,
    family = family,
    weights = weights,
    REML = REML,
    phylo_vcv = phylo_vcv,
    phylo_tree = phylo_tree,
    known_V = known_V,
    known_sigma_eps = known_sigma_eps,
    mesh = mesh,
    lambda_constraint = lambda_constraint,
    Xcoef_fixed = Xcoef_fixed,
    control = .control,
    silent = silent,
    unit_obs = unit_obs,
    impute = impute,
    missing = missing,
    is_y_observed = observed_response$is_y_observed,
    missing_meta = list(
      response = missing$response,
      predictor = missing$predictor,
      engine = missing$engine,
      original_row = observed_response$original_row,
      n_missing_response = observed_response$n_missing_response +
        as.integer(traits_n_dropped_response),
      data_original = data_original,
      source_row = traits_source_row
    ),
    temporal = temporal_spec,
    estimator = estimator,
    engine = engine,
    ## The boundary warning is issued once, below, on the fit that is
    ## returned. The AGHQ pilot and the Laplace auto-refit also call
    ## fit_once, and the indep pre-fit calls gllvmTMB_multi_fit itself;
    ## none of those should warn about a fit the caller does not receive.
    warn_tweedie_boundary = FALSE
  )
  .control_fit <- control
  ## A failed zi_poisson Laplace fit may be replaced below; do not warn
  ## about a fit the caller does not receive.
  if (.gllvmTMB_zi_poisson_rescue_eligible(control)) {
    .control_fit$zi_defer_nonconvergence_warning <- TRUE
  }
  fit_once_deferred <- function(.control) {
    if (isTRUE(control$zi_defer_nonconvergence_warning) ||
        .gllvmTMB_zi_poisson_rescue_eligible(control)) {
      .control$zi_defer_nonconvergence_warning <- TRUE
    }
    fit_once(.control)
  }
  .fit <- if (.gllvmTMB_aghq_auto_requested(control)) {
    .gllvmTMB_fit_aghq_auto_ridge(fit_once_deferred, .control_fit)
  } else {
    fit_once_deferred(.control_fit)
  }
  ## #1389 (owner decision 31 Oct 2026): a Laplace fit the accuracy audit flags
  ## is refitted with 9-node AGHQ and THAT fit is returned. Default on; opt out
  ## with `gllvmTMBcontrol(laplace_auto_refit = FALSE)`.
  .la_audit <- NULL
  if (!uses_exponential && .gllvmTMB_laplace_auto_refit_eligible(control, .fit)) {
    .la_audit <- tryCatch(.gllvmTMB_laplace_accuracy(.fit),
                          error = function(e) NULL)
    .refit <- .gllvmTMB_laplace_auto_refit(.fit, .la_audit, fit_once_deferred, control)
    if (!identical(.refit, .fit)) {
      .fit <- .refit
      .la_audit <- NULL
    }
  }
  ## #1330: zi_poisson is not log-concave in eta, so Laplace can stop on a
  ## curvature spike even when the quadrature likelihood is well behaved.
  ## If the returned fit is still that failed Laplace point, refit with AGHQ.
  if (!uses_exponential) {
    .refit_zip <- .gllvmTMB_zi_poisson_aghq_rescue(
      .fit, fit_once_deferred, control
    )
    if (!identical(.refit_zip, .fit)) {
      .fit <- .refit_zip
      .la_audit <- NULL
    }
  }
  ## A failed fit the rescue may not refit gets one warning saying why.
  .zip_block <- if (!uses_exponential &&
                    .gllvmTMB_zi_poisson_rescue_eligible(control) &&
                    .gllvmTMB_zi_poisson_laplace_failed(.fit)) {
    .gllvmTMB_zi_poisson_aghq_block(.fit)
  }
  if (!is.null(.zip_block)) {
    .gllvmTMB_warn_zi_poisson_rescue_skipped(.fit, .zip_block)
  } else if (isTRUE(.control_fit$zi_defer_nonconvergence_warning) &&
             !isTRUE(.fit$aghq$used)) {
    .gllvmTMB_warn_zi_nonconvergence(
      .fit$fit_health,
      .fit$tmb_data$family_id_vec %||% integer(0)
    )
  }
  ## One free-power warning, on the fit the caller receives. The
  ## variational route already warned when it built the object; a second
  ## call here would treat a missing TMB map as "every power is free".
  if (!inherits(.fit, "gllvmTMB_va")) {
    .gllvmTMB_warn_tweedie_p_boundary(.fit)
  }
  ## Public coefficient provenance is attached after fitting. In particular,
  ## no-intercept phylo_coef(..., rho = 1) deliberately hard-dispatches through
  ## the released phylo_slope() TMB bytes; post-fit metadata preserves that
  ## exact engine identity while still giving the coefficient extractor the
  ## user's basis and source semantics.
  if (!is.null(column_coef_spec)) {
    .fit$use$response_column_coef <- TRUE
    .fit$use$response_column_coef_basis <- column_coef_spec$basis
    .fit$use$response_column_coef_source <- column_coef_spec$source
    .fit$use$response_column_coef_rho_status <- switch(
      column_coef_spec$rho_mode,
      none = "not_applicable",
      fixed = "fixed",
      estimated = "estimated"
    )
    .fit$use$response_column_coef_rho <- column_coef_spec$rho
  }
  ## Attach multinomial category metadata (baseline label + category order) so
  ## predict(type = "response") can reconstruct per-category softmax
  ## probabilities from the K-1 pseudo-trait rows.
  if (isTRUE(.mn_expand$expanded)) {
    .fit$multinomial_meta <- .mn_expand[c("K", "categories", "baseline")]
    ## Row before the expansion, for predict_missing(); NULL when the caller
    ## supplied data that were already expanded.
    .fit$multinomial_meta$source_row <- .mn_expand$source_row
  }
  ## The variational route is built inside gllvmTMB_multi_fit(), which cannot
  ## see the user's call. Attach it here, where match.call() is the call the
  ## user actually wrote, so print() can show it.
  if (inherits(.fit, "gllvmTMB_va")) {
    .fit$call <- match.call()
  }
  if (isTRUE(temporal_spec$active)) {
    .fit$temporal <- temporal_spec
    .fit$call <- match.call()
  }
  if (!is.null(control$prior_table)) {
    .fit$prior_table <- control$prior_table
    .fit$prior_table_resolved <- control$prior_table_resolved
    .fit$prior_table_replay_control <- prior_table_replay_control
    if (is.null(.fit$call)) .fit$call <- match.call()
  }
  ## Arc 1A: record resolved integration / criterion / kernel / penalty-eval.
  ## `estimator = "ml"` + `integration = "va"` stays accepted; this only labels
  ## the public ML tag as coarse. Do not reject.
  .fit <- .gllvmTMB_attach_estimator_provenance(
    .fit,
    estimator = estimator,
    reml = REML
  )
  loading_ridge_active <- (isTRUE(control$loading_ridge_explicit) ||
    isTRUE(control$aghq_ridge_explicit)) &&
    is.numeric(control$aghq_ridge) && length(control$aghq_ridge) == 1L &&
    is.finite(control$aghq_ridge)
  has_residual_sd_prior <- !is.null(.fit$residual_sd_prior)
  if (!is.null(.fit$fixed_effect_priors) ||
      !is.null(.fit$kernel_psi_sd_prior) || has_residual_sd_prior) {
    .fit$estimator <- "MAP"
    if (!is.null(.fit$kernel_psi_sd_prior)) {
      .fit$estimator_provenance$criterion_id <- "laplace_plus_kernel_psi_sd_prior"
    } else {
      prior_spec <- .fit$fixed_effect_priors$specification %||% NULL
      prior_types <- if (!is.null(prior_spec) && "distribution" %in% names(prior_spec)) {
        unique(prior_spec$distribution)
      } else if (!is.null(prior_spec)) "normal" else character()
      prior_label <- if (!length(prior_types) && has_residual_sd_prior) {
        "gamma_residual_sd_prior"
      } else if (identical(prior_types, "normal")) {
        "normal_priors"
      } else if (identical(prior_types, "student_t")) {
        "student_t_priors"
      } else if (identical(prior_types, "ridge")) {
        "fixed_effect_ridge_penalty"
      } else if (all(prior_types %in% c("normal", "student_t"))) {
        "mixed_coefficient_priors"
      } else {
        "mixed_coefficient_penalties"
      }
      if (has_residual_sd_prior && length(prior_types)) {
        prior_label <- paste0(prior_label, "_and_gamma_residual_sd_prior")
      }
      if (loading_ridge_active) {
        prior_label <- paste0(prior_label, "_and_loading_ridge")
      }
      prefix <- if (isTRUE(.fit$aghq$used)) "aghq_plus_" else "laplace_plus_"
      .fit$estimator_provenance$criterion_id <- paste0(prefix, prior_label)
    }
    ## The fixed-effect prior is applied in R; penalty_eval_id describes the
    ## TMB tape and must not be confused with the MSPL penalty-on tape. Keep the
    ## source-specific provenance flags accurate when another prior is active.
    .fit$estimator_provenance$fixed_effect_prior_applied <-
      !is.null(.fit$fixed_effect_priors)
    .fit$estimator_provenance$kernel_psi_sd_prior_applied <-
      !is.null(.fit$kernel_psi_sd_prior)
    if (has_residual_sd_prior) {
      .fit$estimator_provenance$residual_sd_prior_applied <- TRUE
    }
    .fit$estimator_provenance$public_estimator <- "MAP"
    .fit$estimator_provenance$notes <- sub(
      "public label ML is coarse: this fit uses AGHQ, not Laplace",
      "MAP fit uses AGHQ; integration is recorded separately",
      .fit$estimator_provenance$notes, fixed = TRUE
    )
  }
  if (loading_ridge_active) {
    .fit$estimator <- "MAP"
    .fit$estimator_provenance$loading_ridge_applied <- TRUE
    .fit$estimator_provenance$public_estimator <- "MAP"
    if (is.null(.fit$fixed_effect_priors)) {
      prefix <- if (isTRUE(.fit$aghq$used)) "aghq_plus_" else "laplace_plus_"
      .fit$estimator_provenance$criterion_id <- paste0(
        prefix,
        if (has_residual_sd_prior) {
          "gamma_residual_sd_prior_and_loading_ridge"
        } else {
          "loading_ridge"
        }
      )
    }
  }
  ## WARN ON AN IMPLAUSIBLE LOADING SCALE -- because the failure is COMMON and SILENT.
  ##
  ## Measured, 12,000 fits, binomial p=6 q=2 (docs/dev-log/audits/
  ## 2026-07-31-campaign-stage1-verified.md): under plain defaults the fitted loading
  ## norm exceeds twice the truth in 98-99% of fits at sigma_lambda = 3 across every
  ## n, and 49% at n = 100 even at sigma_lambda = 1. That is the common case, not an
  ## edge case -- and the fit reports `convergence = 0` with a positive-definite
  ## Hessian and no message, so a user has NO signal unless one is given.
  ##
  ## This SURFACES the detection that already exists in
  ## `.gllvmTMB_binomial_prevalence_loading_row()` rather than inventing a second
  ## rule. Deliberately: a new absolute constant here would be another instance of
  ## the #857 scale-dependent-constant class, and the existing thresholds at least
  ## have a link-scale rationale (a logit loading IS the trait's latent SD in link
  ## units, so 6 saturates) and are already documented and tunable via
  ## `gllvmTMB_diagnose()`.
  ##
  ## It WARNS and does not fix. The remedy has a measured failure regime of its
  ## own, and a fix users trust that silently fails is worse than no fix.
  ##
  ## That regime is NARROW, and an earlier version of this comment stated it in a
  ## way that was wrong twice (corrected 2026-08-02). It read: "`aghq_ridge = 2`
  ## still runs away in 67% of fits at n = 1600, sigma_lambda = 3; see #847".
  ##   (a) WRONG ARM. #847's own table gives `laplace_ridge` 67% and `aghq_ridge`
  ##       0% at that cell -- same tau = 2, same DGP, same seeds, opposite
  ##       outcome. The 67% belongs to the ridge on the LAPLACE path.
  ##   (b) NO REGIME. It was quoted as a property of the ridge. It is not.
  ##       Reproduced 2026-08-02 (720 fits, 30 seeds/cell, Totoro) using #847's
  ##       own statistic, median ||Lambda_hat||_F / ||Lambda||_F, "runaway" being
  ##       that ratio > 2:
  ##
  ##         binomial-LOGIT, sigma_lambda = 3, ridge:
  ##           p = 6 : n=100 0.0%/0.671 | n=400 3.3%/1.252 | n=1600 53.3%/2.087
  ##                   (#847: 0%/0.666  |       1%/1.216   |        67%/2.185)
  ##           p = 12: 0% at EVERY n (median ratio 0.708 / 0.896 / 1.081)
  ##         binomial-PROBIT and ordinal-PROBIT, same arm, 3600 fits: 0% at the
  ##           n=1600 / sigma_lambda=3 cell under BOTH that criterion and
  ##           rel_frob > 10 (median ratio 0.959).
  ##
  ##       So the failure needs LOGIT and small p TOGETHER. Outside that corner
  ##       the ridge was strongly protective in every cell measured -- e.g.
  ##       55.2% -> 0.2% runaway at n = 60 on the probit grid. Do not cite the
  ##       67% without its regime, and do not read it as "the ridge is unsafe".
  ##
  ## Scoped to binomial because that is the family the 12,000 fits measured.
  if (!identical(control$warn_runaway, FALSE)) {
    .gllvmTMB_warn_runaway_loading(.fit)
    .gllvmTMB_warn_laplace_optimism(.fit, control$laplace_warn_thresh %||% 2,
                                    la = .la_audit)

    ## Multinomial contrast degeneracy (fid 16), same control, same
    ## once-per-session discipline, but its OWN frequency id so one family's
    ## slot cannot swallow another's. Armed on the 2026-08-17 calibration:
    ## M1 6/7 labeled collapses plus 7/7 fully out-of-sample, M2 8/8 rails,
    ## M3 3/3 spatial range collapses, zero false positives across the
    ## informative healthy pool. The ORDINAL row is deliberately NOT wired
    ## here: its absolute arm (default 30, #897) misses about a quarter of
    ## degenerate fits and has no fit-time warning decision behind it, so it
    ## reports through check_gllvmTMB() only.
    .mn <- tryCatch(
      .gllvmTMB_multinomial_degeneracy_row(.fit),
      error = function(e) NULL
    )
    if (!is.null(.mn) && identical(as.character(.mn$status), "WARN")) {
      cli::cli_warn(c(
        "This fit shows a degenerate multinomial contrast structure; \
         {.emph treat the among-category covariance as unusable until checked}.",
        "*" = "{as.character(.mn$value)}",
        "i" = "{as.character(.mn$message)}",
        ">" = "{as.character(.mn$action)}",
        ">" = "Full check: {.run gllvmTMB_diagnose(fit)}. Silence this with \
               {.code gllvmTMBcontrol(warn_runaway = FALSE)}."
      ), .frequency = "once", .frequency_id = "gllvmTMB-multinomial-degeneracy")
    }
  }
  .fit$user_formula_text <- .gllvmTMB_formula_text(user_formula)
  .fit
}

## Fit-time runaway-loading warning (binomial). Factored out of `gllvmTMB()` so
## the warning can be exercised on a recorded fit without refitting.
##
## ONCE PER FIT SIGNATURE, NOT ONCE PER SESSION (#1367). The first version used
## one session-wide frequency id, so after any fit tripped the warning every
## later runaway fit in the same R session was silent -- including a probit d = 1
## fit with a loading column norm of 1.6e4 that followed a probit d = 2 fit. On
## the vegan::sipoo data the three fits (probit d = 2, probit d = 1, logit d = 2)
## ran in one session gave warnings 1, 0, 0 while `check_gllvmTMB()` flagged all
## three. The id now carries a hash of what makes a fit a different problem (the
## response, the family/link ids, and the shape of each loading matrix), so a
## re-fit of the same data and model (n_init loops, the same script run twice)
## stays quiet and a different dataset or model warns again. Silence everything
## with `gllvmTMBcontrol(warn_runaway = FALSE)`.
.gllvmTMB_runaway_signature <- function(fit) {
  tmb <- fit$tmb_data
  shapes <- lapply(
    tryCatch(.gllvmTMB_latent_specs(fit), error = function(e) list()),
    function(spec) c(spec$level, dim(spec$matrix))
  )
  rlang::hash(list(
    tmb$y, tmb$family_id_vec, tmb$link_id_vec, tmb$trait_id, shapes
  ))
}

## Ids this session has emitted, so a test (or a user who wants the warning
## again) can reset them: rlang has no "reset everything with this prefix".
.gllvmTMB_runaway_ids <- new.env(parent = emptyenv())

.gllvmTMB_reset_runaway_warnings <- function() {
  for (id in ls(.gllvmTMB_runaway_ids)) {
    rlang::reset_warning_verbosity(id)
  }
  rm(list = ls(.gllvmTMB_runaway_ids), envir = .gllvmTMB_runaway_ids)
  invisible(NULL)
}

.gllvmTMB_warn_runaway_loading <- function(fit) {
  rw <- tryCatch(
    .gllvmTMB_binomial_prevalence_loading_row(fit),
    error = function(e) NULL
  )
  if (is.null(rw) || !identical(as.character(rw$status), "WARN")) {
    return(invisible(FALSE))
  }
  ## Surface the check's OWN message/action verbatim rather than writing a
  ## second copy here. Two reasons: the wording is already reviewed and shipped
  ## via `gllvmTMB_diagnose()`, and a second copy would drift from the first the
  ## moment either is edited.
  id <- paste0("gllvmTMB-loading-runaway:", .gllvmTMB_runaway_signature(fit))
  assign(id, TRUE, envir = .gllvmTMB_runaway_ids)
  cli::cli_warn(c(
    "This fit shows a runaway trait loading; {.emph treat it as unusable until checked}.",
    "*" = "{as.character(rw$value)}",
    "i" = "{as.character(rw$message)}",
    ">" = "{as.character(rw$action)}",
    ">" = "Full check: {.run gllvmTMB_diagnose(fit)}. Silence this with \\
           {.code gllvmTMBcontrol(warn_runaway = FALSE)}."
  ), .frequency = "once", .frequency_id = id)
  invisible(TRUE)
}

## Fit-time Laplace-optimism warning (#1389, owner decision 25 Oct 2026).
##
## `check_gllvmTMB()` already re-evaluates the marginal logLik at the fitted
## parameters by adaptive Gauss-Hermite quadrature (`laplace_accuracy` row). A
## converged Laplace fit can still report a logLik far above that integral
## (67 units on psychTools::ability, probit d = 2; 167 and 171 on birthwt and
## sai), with every convergence and Hessian check passing, so the gap passed
## silently unless the user ran the check. This calls the SAME evaluator, with
## the SAME work cap, at the end of `gllvmTMB()` and warns in one line when the
## optimism exceeds `laplace_warn_thresh`. It warns and does not refit.
##
## Same switch and same once-per-fit-signature discipline as the runaway
## warning (`warn_runaway`), so a re-fit of one problem stays quiet. A problem
## above the work cap, or outside the evaluator's scope, is skipped silently
## here; `check_gllvmTMB()` reports it as an INFO row.
.gllvmTMB_warn_laplace_optimism <- function(fit, thresh = 2, la = NULL) {
  if (isFALSE(thresh)) return(invisible(FALSE))
  if (is.null(la)) {
    la <- tryCatch(.gllvmTMB_laplace_accuracy(fit), error = function(e) NULL)
  }
  if (!is.list(la) || !isTRUE(la$evaluated) || !is.finite(la$optimism) ||
      !(la$optimism > thresh)) {
    return(invisible(FALSE))
  }
  id <- paste0("gllvmTMB-laplace-optimism:", .gllvmTMB_runaway_signature(fit))
  assign(id, TRUE, envir = .gllvmTMB_runaway_ids)
  opt <- sprintf("%.1f", la$optimism)
  cli::cli_warn(c(
    "Laplace logLik is {opt} units above the marginal likelihood (threshold {thresh}); logLik, AIC and LRT for this fit are unreliable.",
    ">" = "Refit with {.code gllvmTMBcontrol(aghq = 9)}, or see {.run gllvmTMB_diagnose(fit)}. Silence this with {.code gllvmTMBcontrol(warn_runaway = FALSE)}."
  ), .frequency = "once", .frequency_id = id)
  invisible(TRUE)
}

## Laplace auto-refit (#1389, owner decision 31 Oct 2026).
##
## DEFAULT CHANGE. The 2026-07-28 decision shipped AGHQ opt-in; the owner has
## now chosen (option A on #1389) to act on the Laplace-accuracy audit instead
## of only warning about it: when the audit above finds the Laplace logLik more
## than `laplace_warn_thresh` units above the quadrature value, gllvmTMB()
## refits with `aghq = 9` and returns THAT fit, with a message. Opt out with
## `gllvmTMBcontrol(laplace_auto_refit = FALSE)`.
##
## Eligibility is deliberately narrow, so that nothing the user asked for
## explicitly is overridden: a plain Laplace route (`integration = "laplace"`),
## no explicit `aghq = ` (including `aghq = FALSE`), no explicit loading ridge
## (`loading_ridge` is folded into `aghq_ridge_explicit`; Laplace + ridge is the documented control for claims about the quadrature),
## and `optimizer_passes = 1` (more passes need `aghq = FALSE`). The audit runs
## only when `warn_runaway` and `laplace_warn_thresh` leave it on, so both
## switches also turn the refit off. Anything the audit cannot evaluate (scope,
## work cap) is never refitted.
.gllvmTMB_laplace_auto_refit_eligible <- function(control, fit) {
  isTRUE(control$laplace_auto_refit %||% TRUE) &&
    !identical(control$warn_runaway, FALSE) &&
    !isFALSE(control$laplace_warn_thresh %||% 2) &&
    identical(control$integration %||% "laplace", "laplace") &&
    isFALSE(control$aghq) &&
    !isTRUE(control$aghq_explicit) &&
    !isTRUE(control$aghq_ridge_explicit) &&
    identical(as.integer(control$optimizer_passes %||% 1L), 1L) &&
    !isTRUE(fit$aghq$used)
}

## Returns `fit` unchanged unless the audit fires AND the AGHQ refit converges;
## a refit that errors or does not converge leaves the Laplace fit (which then
## gets the ordinary fit-time warning) and says so.
.gllvmTMB_laplace_auto_refit <- function(fit, la, fit_once, control) {
  thresh <- control$laplace_warn_thresh %||% 2
  if (!is.list(la) || !isTRUE(la$evaluated) || !is.finite(la$optimism) ||
      !(la$optimism > thresh)) {
    return(fit)
  }
  opt <- sprintf("%.1f", la$optimism)
  refit_control <- control
  refit_control$aghq <- 9L
  refit <- tryCatch(fit_once(refit_control), error = function(e) e)
  problem <- if (inherits(refit, "error")) {
    conditionMessage(refit)
  } else if (!isTRUE(refit$aghq$used)) {
    "the refit did not use AGHQ"
  } else if (!isTRUE(refit$aghq$converged)) {
    "the AGHQ refit did not converge"
  }
  if (!is.null(problem)) {
    cli::cli_inform(c(
      "Laplace logLik is {opt} units above the marginal likelihood, but the automatic AGHQ refit failed; returning the Laplace fit.",
      "x" = "{problem}"
    ), class = "gllvmTMB_laplace_auto_refit_failed")
    return(fit)
  }
  refit$laplace_auto_refit <- list(
    triggered = TRUE, thresh = thresh, k = 9L, optimism = la$optimism,
    loglik_laplace = la$loglik_laplace,
    loglik_quadrature = la$loglik_quadrature
  )
  cli::cli_inform(c(
    "Laplace logLik was {opt} units above the marginal likelihood (threshold {thresh}); refitted with 9-node adaptive Gauss-Hermite quadrature ({.code aghq = 9}) and returning that fit.",
    "i" = "The refit uses the {.code aghq} default loading ridge (tau = {refit$aghq$ridge_tau}), so {.fn logLik} on it is a penalised value; pass {.code aghq_ridge = Inf} for an unpenalised one.",
    "i" = "{.fn getLoadings} and {.fn extract_ordination} work on it (the scores are conditional modes); score uncertainty ({.fn ordination_uncertainty}, {.code getLV(se = TRUE)}) needs {.code laplace_auto_refit = FALSE}.",
    "i" = "This is the default behaviour (#1389). Keep the plain Laplace fit with {.code gllvmTMBcontrol(laplace_auto_refit = FALSE)}; provenance is in {.code fit$laplace_auto_refit}."
  ), class = "gllvmTMB_laplace_auto_refit")
  refit
}

## Default zi_poisson Laplace fits can stop on a curvature spike (#1330).
## Rescue is eligible under the same switches as the Laplace auto-refit:
## plain Laplace, no explicit aghq / ridge, and laplace_auto_refit left on.
.gllvmTMB_zi_poisson_rescue_eligible <- function(control) {
  isTRUE(control$laplace_auto_refit %||% TRUE) &&
    identical(control$integration %||% "laplace", "laplace") &&
    isFALSE(control$aghq) &&
    !isTRUE(control$aghq_explicit) &&
    !isTRUE(control$aghq_ridge_explicit) &&
    identical(as.integer(control$optimizer_passes %||% 1L), 1L)
}

.gllvmTMB_zi_poisson_laplace_failed <- function(fit) {
  if (isTRUE(fit$aghq$used)) return(FALSE)
  fid <- as.integer(fit$tmb_data$family_id_vec %||% integer(0L))
  if (!length(fid) || !any(fid == 17L) || any(fid %in% c(18L, 19L))) {
    return(FALSE)
  }
  conv <- fit$opt$convergence
  curv <- fit$fit_health$min_random_curvature %||% NA_real_
  failed_opt <- !(length(conv) == 1L && !is.na(conv) && identical(as.integer(conv), 0L))
  degenerate <- isTRUE(is.finite(curv) &&
                         curv < .gllvmTMB_zi_degenerate_curvature_tol)
  failed_opt || degenerate
}

## Also carries the `gllvmTMB_zi_nonconvergence` class, so callers that
## collect non-converged zero-inflated fits see this one too.
.gllvmTMB_warn_zi_poisson_rescue_skipped <- function(fit, reason) {
  conv <- fit$opt$convergence
  curv <- fit$fit_health$min_random_curvature %||% NA_real_
  cli::cli_warn(c(
    "The {.fn zi_poisson} Laplace fit failed or is degenerate, and it was not refitted with AGHQ.",
    "x" = "Reason: {reason}.",
    "i" = "Optimiser code {conv}; smallest curvature of a unit's latent scores {signif(curv, 3)} (healthy fits are near 1).",
    "i" = "Estimates and {.fn logLik} from this fit are not reliable.",
    ">" = "The automatic refit needs at most 2 latent factors and no other random effects, for example {.code latent(..., d = 2, unique = FALSE)}. Otherwise try the non-inflated count family or fewer zero-inflated traits."
  ), class = c("gllvmTMB_zi_poisson_aghq_rescue_skipped",
               "gllvmTMB_zi_nonconvergence"))
}

## Returns `fit` unless a zi_poisson Laplace fit failed, the model qualifies
## (.gllvmTMB_zi_poisson_aghq_block) and the AGHQ refit converges. Otherwise
## the Laplace fit is returned, and the caller warns.
.gllvmTMB_zi_poisson_aghq_rescue <- function(fit, fit_once, control) {
  if (!.gllvmTMB_zi_poisson_rescue_eligible(control) ||
      !.gllvmTMB_zi_poisson_laplace_failed(fit) ||
      !is.null(.gllvmTMB_zi_poisson_aghq_block(fit))) {
    return(fit)
  }
  refit_control <- control
  refit_control$aghq <- 9L
  refit_control$zi_defer_nonconvergence_warning <- TRUE
  refit <- tryCatch(fit_once(refit_control), error = function(e) e)
  problem <- if (inherits(refit, "error")) {
    conditionMessage(refit)
  } else if (!isTRUE(refit$aghq$used)) {
    "the refit did not use AGHQ"
  } else if (!isTRUE(refit$aghq$converged)) {
    "the AGHQ refit did not converge"
  }
  if (!is.null(problem)) {
    cli::cli_inform(c(
      "The zi_poisson Laplace fit was degenerate, but the automatic AGHQ refit failed; returning the Laplace fit.",
      "x" = "{problem}"
    ), class = "gllvmTMB_zi_poisson_aghq_rescue_failed")
    return(fit)
  }
  refit$zi_poisson_aghq_rescue <- list(
    triggered = TRUE, k = 9L,
    laplace_convergence = fit$opt$convergence,
    laplace_curvature = fit$fit_health$min_random_curvature %||% NA_real_
  )
  cli::cli_inform(c(
    "The zi_poisson Laplace fit stopped on a degenerate approximation; refitted with 9-node adaptive Gauss-Hermite quadrature ({.code aghq = 9}) and returning that fit.",
    "i" = "The refit uses the {.code aghq} default loading ridge (tau = {refit$aghq$ridge_tau}), so {.fn logLik} on it is a penalised value; pass {.code aghq_ridge = Inf} for an unpenalised one.",
    "i" = "Keep the plain Laplace fit with {.code gllvmTMBcontrol(laplace_auto_refit = FALSE)}; provenance is in {.code fit$zi_poisson_aghq_rescue}."
  ), class = "gllvmTMB_zi_poisson_aghq_rescue")
  refit
}

## Turn one character family name into a family object. This is the
## same lookup `family_to_id()` used to inline. Doing it at `gllvmTMB()`
## entry means `family = "gaussian"` is a family object before the
## `temporal_latent()` gate reads `$family` (#1804). Unknown names abort
## with the same message as before.
.gllvmTMB_family_from_character <- function(f) {
  switch(
    f,
    delta_lognormal = delta_lognormal(),
    delta_gamma     = delta_gamma(),
    {
      nm <- f
      pkg_env <- asNamespace("gllvmTMB")
      stats_families <- c("gaussian", "binomial", "Gamma", "poisson")
      fn <- NULL
      if (exists(nm, envir = pkg_env, mode = "function", inherits = FALSE)) {
        fn <- get(nm, envir = pkg_env, mode = "function", inherits = FALSE)
      } else if (nm %in% stats_families) {
        stats_env <- asNamespace("stats")
        if (exists(nm, envir = stats_env, mode = "function", inherits = FALSE)) {
          fn <- get(nm, envir = stats_env, mode = "function", inherits = FALSE)
        }
      }
      if (is.null(fn)) {
        cli::cli_abort(c(
          "Unsupported family: {.val {nm}}.",
          ">" = "Use a family object like {.code gaussian()} or a character name that matches a family constructor."
        ))
      }
      called <- fn()
      if (!inherits(called, "family")) {
        cli::cli_abort(c(
          "Unsupported family: {.val {nm}}.",
          ">" = "Use a family object like {.code gaussian()} or a character name that matches a family constructor."
        ))
      }
      called
    }
  )
}

## Call an uncalled family constructor (`family = gaussian`, not
## `gaussian()`) the same way `family_to_id()` does. `gllvmTMB()`
## calls this at entry; `expand_multinomial_response()` calls it
## again as a no-op so a direct scan cannot `as.character()` a
## function (#1781). A length-1 character name is resolved here too
## (#1804).
.gllvmTMB_resolve_family_constructors <- function(family) {
  resolve_one <- function(f) {
    if (is.character(f) && length(f) == 1L && !anyNA(f) && nzchar(f)) {
      f <- .gllvmTMB_family_from_character(f)
    }
    if (!is.function(f) || inherits(f, "family")) return(f)
    called <- tryCatch(f(), error = function(e) e)
    if (inherits(called, "error") || !inherits(called, "family")) {
      detail <- if (inherits(called, "error")) {
        .gllvmTMB_cli_escape(conditionMessage(called))
      } else {
        "the constructor did not return a family object"
      }
      cli::cli_abort(c(
        "Could not build a family object from the supplied constructor.",
        "x" = detail,
        "i" = "Pass a family object such as {.code gaussian()} or {.code multinomial()}, or a character name such as {.val gaussian}."
      ), class = "gllvmTMB_family_constructor")
    }
    called
  }
  if (inherits(family, "family") || !is.list(family)) {
    return(resolve_one(family))
  }
  attrs <- attributes(family)
  resolved <- lapply(family, resolve_one)
  attributes(resolved) <- attrs
  resolved
}

## Multinomial (baseline-category logit) response expansion (Design 83).
## A multinomial() response over K unordered categories is expanded, BEFORE
## desugar/parse, into K-1 contiguous "category-contrast" pseudo-trait rows per
## observation: pseudo-trait `<trait>:<cat_k>` for k = 2..K, response set to the
## 0/1 indicator "observed category == this contrast", and a per-observation
## `.multinom_group_` id (0-based, contiguous). The ordinary
## `0 + trait + (0 + trait):x` grammar then builds the (K-1) per-category
## baseline-category logits, and the softmax likelihood (fid 16) is evaluated
## once per observation-group in the TMB engine. Tier 1: fixed-effects only.
##
## `trait_levels` holds the own levels of each wide traits() factor column, or
## NULL. The stacked factor has the union of those levels, in an order that
## need not be the order of any one column.
expand_multinomial_response <- function(formula, data, family, trait_col,
                                        trait_levels = NULL) {
  ## A single family object is itself a list, so test the class FIRST; only a
  ## bare list-of-families (mixed-family API) is treated as a list.
  ## Constructors are called first so `family = multinomial` is still expanded
  ## and `family = gaussian` is not passed to `as.character()` (#1781).
  family <- .gllvmTMB_resolve_family_constructors(family)
  fams <- if (inherits(family, "family")) list(family)
          else if (is.list(family)) family
          else list(family)
  fam_is_mn <- vapply(fams, function(f) {
    if (inherits(f, "family")) identical(f$family, "multinomial")
    else identical(as.character(f)[1L], "multinomial")
  }, logical(1))
  if (!any(fam_is_mn)) {
    return(list(data = data, family = family, expanded = FALSE))
  }
  ## Idempotency / pre-expanded guard: if the data already carries the
  ## multinomial expansion columns (.multinom_group_ / .multinom_L_), treat it
  ## as already expanded and pass through unchanged. This is the entry point
  ## for a multinomial trait that lives INSIDE a multi-trait long dataset
  ## (item 2a-ii cross-family): the caller supplies the expanded long frame
  ## directly, and the family list (with its family_var) already tags the
  ## K-1 pseudo-trait rows as multinomial.
  if (".multinom_group_" %in% names(data)) {
    return(list(data = data, family = family, expanded = TRUE))
  }
  if (sum(fam_is_mn) > 1L) {
    cli::cli_abort(c(
      "More than one {.fn multinomial} trait in a single fit is not supported yet.",
      ">" = "Fit one categorical response per model (item 2a-ii admits exactly one)."
    ))
  }
  ## A mixed-family list with exactly one multinomial: expand ONLY the
  ## categorical trait's rows (item 2a-ii cross-family). Other-family rows pass
  ## through untouched (tagged .multinom_group_ = -1, .multinom_L_ = 0); each
  ## multinomial observation becomes K-1 baseline-contrast pseudo-trait rows
  ## carrying its 0-based observation id and .multinom_L_ = K-1.
  if (!inherits(family, "family") && is.list(family) && length(family) > 1L) {
    resp <- all.vars(formula[[2L]])
    if (length(resp) != 1L || !(resp %in% names(data))) {
      cli::cli_abort(c(
        "multinomial(): the response must be a single column on the formula LHS.",
        ">" = "Write the formula as {.code category ~ ...}, not {.code cbind(a, b, c) ~ ...}."
      ))
    }
    mn_family <- fams[[which(fam_is_mn)[1L]]]
    requested_baseline <- if (inherits(mn_family, "family")) mn_family$baseline else NULL
    fam_var <- attr(family, "family_var") %||% "family"
    if (!(fam_var %in% names(data))) {
      cli::cli_abort(c(
        "A mixed-family {.code list(...)} needs a {.var {fam_var}} column mapping each row to a family.",
        ">" = "Add a {.var {fam_var}} column, or set {.code attr(family, 'family_var') <- 'colname'} to point at an existing one."
      ))
    }
    ## Identify the multinomial family level, matching the fit's family_var ->
    ## list alignment (named lists by name; unnamed lists in family_var-level
    ## order). This runs BEFORE `.align_mixed_family_list()` (R/fit-multi.R),
    ## so it repeats the same disagreement-keyed ambiguity guard
    ## (`.gllvmTMB_resolve_unnamed_family_list()`) rather than inheriting it
    ## -- see issue #1120.
    fam_col    <- data[[fam_var]]
    fam_levels <- if (is.factor(fam_col)) levels(fam_col) else sort(unique(as.character(fam_col)))
    fam_names  <- names(fams)
    mn_pos     <- which(fam_is_mn)[1L]
    if (is.null(fam_names)) {
      .gllvmTMB_resolve_unnamed_family_list(fams, fam_levels, fam_var)
    }
    ## When the family list is keyed by the trait column itself, the expansion
    ## below rewrites that column into contrast pseudo-traits, so the list is
    ## checked here, against the user's own trait levels (issue #1575).
    if (identical(fam_var, trait_col) && length(fam_levels) != length(fams)) {
      cli::cli_abort(c(
        "length(family) must match the number of distinct levels in {.var {fam_var}}.",
        "x" = "Got {length(fams)} famil{?y/ies} for {length(fam_levels)} level{?s}.",
        ">" = "Supply one family per level of {.var {fam_var}}, e.g. {.code list(<level> = <family>(), ...)}."
      ))
    }
    mn_level   <- if (!is.null(fam_names) && all(nzchar(fam_names))) fam_names[mn_pos] else fam_levels[mn_pos]
    mn_rows    <- which(as.character(fam_col) == as.character(mn_level))
    if (length(mn_rows) == 0L) {
      cli::cli_abort(c(
        "No rows map to the {.fn multinomial} family level {.val {mn_level}} in {.var {fam_var}}.",
        ">" = "Check {.var {fam_var}}'s values against the names of the mixed-family {.code list(...)}."
      ))
    }
    mn_trait_lvls <- unique(as.character(data[[trait_col]])[mn_rows])
    if (length(mn_trait_lvls) != 1L) {
      cli::cli_abort(c(
        "The {.fn multinomial} family must map to exactly one trait.",
        "x" = "Found trait(s) {paste(mn_trait_lvls, collapse = ', ')} on multinomial rows.",
        ">" = "Check every row where {.var {fam_var}} is {.val {mn_level}} shares one {.arg trait} level."
      ))
    }
    mn_trait <- mn_trait_lvls
    ## An NA categorical response propagates NA into ALL of its K-1 one-hot
    ## indicator rows below, so the downstream response-missingness machinery
    ## (drop_missing_response_rows) treats the contrast group as one unit:
    ## group-uniform masking under "include", whole-group removal under
    ## "drop". The C++ anchor gate (is_anchor && is_y_observed) then skips
    ## the grouped softmax density exactly once per masked observation.
    if (!identical(attr(trait_levels, "response"), resp)) trait_levels <- NULL
    yf <- data[[resp]][mn_rows]
    yf <- droplevels(if (!is.null(trait_levels[[mn_trait]])) {
      factor(as.character(yf), levels = trait_levels[[mn_trait]])
    } else if (is.factor(yf)) yf else factor(yf))
    if (!is.null(requested_baseline)) {
      requested_baseline <- as.character(requested_baseline)
      if (!(requested_baseline %in% levels(yf))) {
        cli::cli_abort(c(
          "{.fn multinomial}: baseline {.val {requested_baseline}} is not a category.",
          ">" = "Choose {.arg baseline} from the response's observed categories: {.val {levels(yf)}}."
        ))
      }
      yf <- stats::relevel(yf, ref = requested_baseline)
    }
    cats <- levels(yf); K <- length(cats)
    if (K < 3L) {
      cli::cli_abort(c(
        "{.fn multinomial} requires an unordered response with >= 3 categories.",
        ">" = "Use {.fn binomial} for a two-category response, or {.fn ordinal_probit} if the categories are ordered."
      ))
    }
    L <- K - 1L
    yint <- as.integer(yf)
    other <- data[-mn_rows, , drop = FALSE]
    ## The indicator rows are numeric, so a factor response must be coded here.
    ## rbind() would otherwise put 0 and 1 into the factor as unknown levels.
    if (is.factor(data[[resp]])) {
      if (!all(.gllvmTMB_family_names(fams[-mn_pos]) %in% .gllvmTMB_ordinal_families)) {
        cli::cli_abort(c(
          "The response {.field {resp}} is a factor column, which would be fitted as its integer level codes.",
          "x" = "Only {.fn ordinal_probit}, {.fn ordinal_logit} and {.fn multinomial} traits take a factor response.",
          ">" = "Use a numeric response column, with integer codes for the categorical traits."
        ), class = "gllvmTMB_factor_response_unsupported")
      }
      other[[resp]] <- .ordinal_codes_by_trait(
        other[[resp]], other[[trait_col]], trait_levels
      )
      if (is.null(trait_levels)) {
        other_traits <- unique(as.character(other[[trait_col]]))
        trait_levels <- stats::setNames(
          rep(list(levels(data[[resp]])), length(other_traits)), other_traits
        )
        attr(trait_levels, "response") <- resp
      }
    }
    ## Tag off-family rows (rep() keeps the columns present even if nrow == 0, so
    ## the later rbind never column-mismatches).
    other[[trait_col]] <- as.character(other[[trait_col]])
    other[[".multinom_group_"]] <- rep(-1L, nrow(other))
    other[[".multinom_L_"]]     <- rep(0L, nrow(other))
    n_mn     <- length(mn_rows)
    rep_idx  <- rep(seq_len(n_mn), each = L)
    contrast <- rep(seq_len(L), times = n_mn)
    mn_new <- data[mn_rows[rep_idx], , drop = FALSE]
    mn_new[[trait_col]] <- paste0(mn_trait, ":", cats[contrast + 1L])
    mn_new[[resp]] <- as.numeric(yint[rep_idx] == (contrast + 1L))
    mn_new[[".multinom_group_"]] <- as.integer(rep_idx - 1L)
    mn_new[[".multinom_L_"]]     <- as.integer(L)
    other_lvls <- setdiff(unique(as.character(data[[trait_col]])), mn_trait)
    ps_levels  <- paste0(mn_trait, ":", cats[-1L])
    .multinomial_check_contrast_names(
      c(other_lvls, ps_levels), c(other_lvls, rep(mn_trait, L))
    )
    combined <- rbind(other, mn_new)
    combined[[trait_col]] <- factor(as.character(combined[[trait_col]]),
                                    levels = c(other_lvls, ps_levels))
    rownames(combined) <- NULL
    ## Row of `data` that each expanded row comes from.
    source_row <- c(setdiff(seq_len(nrow(data)), mn_rows), mn_rows[rep_idx])
    ## Family list keyed by the trait column: carry the multinomial entry
    ## through to each of its K-1 contrast pseudo-traits so the list matches
    ## the expanded trait levels one-to-one.
    if (identical(fam_var, trait_col)) {
      fam_key  <- if (!is.null(fam_names) && all(nzchar(fam_names))) fam_names
                  else fam_levels
      new_fam  <- list()
      for (i in seq_along(fams)) {
        if (i == mn_pos) {
          for (lv in ps_levels) new_fam[[lv]] <- fams[[i]]
        } else {
          new_fam[[fam_key[i]]] <- fams[[i]]
        }
      }
      new_fam <- new_fam[levels(combined[[trait_col]])]
      attr(new_fam, "family_var") <- trait_col
      family <- new_fam
    }
    return(list(data = combined, trait_levels = trait_levels,
                family = family, expanded = TRUE, source_row = source_row,
                K = K, categories = cats, baseline = cats[1L]))
  }
  ## The user-requested reference category, if any (multinomial(baseline=)).
  mn_family <- fams[[which(fam_is_mn)[1L]]]
  requested_baseline <- if (inherits(mn_family, "family")) mn_family$baseline else NULL
  resp <- all.vars(formula[[2L]])
  if (length(resp) != 1L || !(resp %in% names(data))) {
    cli::cli_abort(c(
      "multinomial(): the response must be a single categorical variable on the formula LHS.",
      ">" = "Write the formula as {.code category ~ ...}, where {.code category} is a factor."
    ))
  }
  y_raw <- data[[resp]]
  ## NA categorical responses are admitted: as.integer(yf) is NA for them, so
  ## every one of the K-1 one-hot indicator rows built below is NA and the
  ## response-missingness machinery masks/drops the contrast group as one
  ## unit (group-uniform by construction; see the anchor gate in
  ## src/gllvmTMB.cpp). A category observed ONLY in NA cells drops out of
  ## levels() the same way under both policies, so include == drop holds.
  yf   <- droplevels(if (is.factor(y_raw)) y_raw else factor(y_raw))
  ## Every trait gets the same K - 1 contrasts. Wide columns with different
  ## categories would get contrasts, or a baseline, that they never show.
  if (identical(resp, ".y_wide_") &&
      (is.character(y_raw) || identical(attr(trait_levels, "response"), resp))) {
    seen <- lapply(split(as.character(yf), as.character(data[[trait_col]])),
                   function(y) sort(unique(y)))
    differs <- which(!vapply(seen, setequal, logical(1L), seen[[1L]]))
    if (length(differs)) {
      cli::cli_abort(c(
        "{.fn multinomial}: the {.fn traits} columns do not have the same categories.",
        "x" = "{.field {names(seen)[[1L]]}} has {.val {seen[[1L]]}}.",
        "x" = "{.field {names(seen)[[differs[[1L]]]]}} has {.val {seen[[differs[[1L]]]]}}.",
        ">" = "If the columns share one set of categories and one was only not observed, make each column a factor with the same {.fn levels} in the same order.",
        "i" = "The contrast for the unobserved category is then not estimable, so choose a {.arg baseline} that every column has observed.",
        "i" = "If the sets of categories truly differ, fit the columns in separate models; the models then share no latent term."
      ), class = "gllvmTMB_multinomial_trait_categories")
    }
  }
  cats <- levels(yf)
  K    <- length(cats)
  if (K < 3L) {
    cli::cli_abort(c(
      "{.fn multinomial} requires an unordered response with >= 3 categories.",
      ">" = "A 2-category response is {.fn binomial}; use {.code family = binomial(link = \"logit\")}."
    ))
  }
  ## Honour multinomial(baseline=): pin the requested category at eta = 0 by
  ## making it the first factor level, so the K-1 contrasts run against it.
  ## Equivalent to relevel()-ing the response before the fit.
  if (!is.null(requested_baseline)) {
    requested_baseline <- as.character(requested_baseline)
    if (length(requested_baseline) != 1L || !(requested_baseline %in% cats)) {
      cli::cli_abort(c(
        "{.fn multinomial}: {.code baseline = {requested_baseline}} is not a category of the response.",
        ">" = "Choose {.arg baseline} from the response's observed categories: {.val {cats}}."
      ))
    }
    yf   <- stats::relevel(yf, ref = requested_baseline)
    cats <- levels(yf)
  }
  yint <- as.integer(yf)                       # observed category 1..K
  L    <- K - 1L
  n    <- nrow(data)
  idx      <- rep(seq_len(n), each = L)        # original-row index per pseudo-row
  contrast <- rep(seq_len(L), times = n)       # 1..L -> categories 2..K
  new <- data[idx, , drop = FALSE]
  orig_trait  <- as.character(data[[trait_col]])[idx]
  orig_levels <- unique(as.character(data[[trait_col]]))
  ps_levels   <- unlist(lapply(orig_levels, function(ol) paste0(ol, ":", cats[-1L])))
  .multinomial_check_contrast_names(ps_levels, rep(orig_levels, each = L))
  new[[trait_col]] <- factor(paste0(orig_trait, ":", cats[contrast + 1L]),
                             levels = ps_levels)
  new[[resp]] <- as.numeric(yint[idx] == (contrast + 1L))   # 0/1 one-hot indicator
  new[[".multinom_group_"]] <- as.integer(idx - 1L)         # 0-based, contiguous
  new[[".multinom_L_"]]     <- as.integer(L)                # K-1, per multinomial row
  rownames(new) <- NULL
  list(data = new, family = multinomial(baseline = requested_baseline),
       expanded = TRUE, source_row = idx,
       K = K, categories = cats, baseline = cats[1L])
}

## Two traits must not get the same "<trait>:<category>" name. `traits` is the
## user's trait behind each of `names`.
.multinomial_check_contrast_names <- function(names, traits) {
  clash <- names[duplicated(names)]
  if (length(clash) > 0L) {
    clash <- clash[[1L]]
    from <- unique(traits[names == clash])
    cli::cli_abort(c(
      "Two traits would get the same name {.val {clash}}.",
      "x" = "{.fn multinomial} names its contrasts {.val <trait>:<category>}, and that name fits the traits {.val {from}}.",
      ">" = "Rename one of these traits or the category, for example without the colon."
    ), class = "gllvmTMB_multinomial_name_clash", call = NULL)
  }
  invisible(NULL)
}

## Guess a response-column name for long-format formula hints, never the trait
## column itself.
.gllvmTMB_suggest_long_response_col <- function(data, trait_col = "trait") {
  preferred <- c("value", "y", "response")
  hit <- setdiff(intersect(preferred, names(data)), c(trait_col, "trait"))
  if (length(hit) > 0L) return(hit[[1L]])
  num_cols <- names(data)[vapply(
    data,
    function(x) is.numeric(x) || is.integer(x),
    logical(1L)
  )]
  num_cols <- setdiff(num_cols, c(trait_col, "trait"))
  if (length(num_cols) > 0L) return(num_cols[[1L]])
  "response"
}

.gllvmTMB_abort_all_response_rows_missing <- function(
    fixed_formula, data, trait_col = "trait") {
  lhs <- if (length(fixed_formula) >= 2L) fixed_formula[[2L]] else NULL
  if (!is.null(lhs) && .is_zero_plus_trait(lhs, trait_col = trait_col)) {
    ## Backtick names such as `my value` so the suggested formula parses.
    as_code <- function(x) deparse(as.name(x), backtick = TRUE)
    resp_col <- as_code(
      .gllvmTMB_suggest_long_response_col(data, trait_col = trait_col)
    )
    trait_col <- as_code(trait_col)
    fml_txt <- paste(deparse(fixed_formula), collapse = " ")
    cli::cli_abort(c(
      "Long-format {.fn gllvmTMB} formulas need a {.emph response} column on the left of {.code ~}, not {.code 0 + {trait_col}}.",
      "i" = "You wrote {.code {fml_txt}}. The per-row response lives in a numeric column (often {.field value}); {.code 0 + {trait_col}} belongs on the right-hand side as the per-trait intercept block.",
      ">" = "Rewrite as {.code {resp_col} ~ 0 + {trait_col} + ...}, with your response column name in place of {.field {resp_col}} if it differs."
    ), class = "gllvmTMB_reversed_long_formula")
  }
  cli::cli_abort(c(
    "All response rows are missing.",
    ">" = "Check the response column was read correctly; at least one observed value is required to fit a model."
  ))
}

drop_missing_response_rows <- function(fixed_formula, data, weights = NULL,
                                       missing = miss_control(),
                                       trait_col = "trait") {
  mf <- stats::model.frame(
    fixed_formula,
    data = data,
    na.action = stats::na.pass
  )
  y_raw <- stats::model.response(mf)
  n_row <- nrow(data)
  if (is.null(y_raw)) {
    return(list(
      data = data, weights = weights, n_dropped = 0L,
      is_y_observed = NULL, original_row = seq_len(n_row),
      n_missing_response = 0L, response = missing$response
    ))
  }

  response_missing <- if (is.matrix(y_raw) || is.data.frame(y_raw)) {
    rowSums(is.na(y_raw)) > 0L
  } else {
    is.na(y_raw)
  }
  response_missing <- as.logical(response_missing)
  response_missing[is.na(response_missing)] <- TRUE
  n_missing_response <- sum(response_missing)

  ## ---- response = "include": keep every row, build the observed mask ------
  ## The masked rows stay in `data` (original-row identity preserved); the
  ## NA response is replaced with a safe sentinel downstream and the C++
  ## likelihood is gated by is_y_observed so the row contributes nothing.
  if (identical(missing$response, "include")) {
    if (!any(!response_missing)) {
      .gllvmTMB_abort_all_response_rows_missing(
        fixed_formula, data, trait_col = trait_col
      )
    }
    ## Include keeps the NA-response rows, so a non-finite weight on one of
    ## them used to reach .validate_observed_weights and was reported as an
    ## observed cell (#2051). Drop mode never validates those rows. Replace
    ## only the non-finite weights on missing-response rows; an NA weight on
    ## an observed row is left in place and still aborts. The value is 1, not
    ## 0, so that it is also a valid binomial trial count and leaves unit
    ## weights unit; the row itself is masked out of the likelihood.
    if (!is.null(weights) && is.null(dim(weights)) &&
        is.numeric(weights) && length(weights) == n_row &&
        any(response_missing)) {
      bad <- response_missing & !is.finite(weights)
      if (any(bad)) {
        weights <- as.numeric(weights)
        weights[bad] <- 1
      }
    }
    return(list(
      data = data,
      weights = weights,
      n_dropped = 0L,
      is_y_observed = as.integer(!response_missing),
      original_row = seq_len(n_row),
      n_missing_response = n_missing_response,
      response = "include"
    ))
  }

  ## ---- response = "drop" (default): historical complete-case behaviour ----
  n_dropped <- n_missing_response
  if (n_dropped == 0L) {
    return(list(
      data = data, weights = weights, n_dropped = 0L,
      is_y_observed = NULL, original_row = seq_len(n_row),
      n_missing_response = 0L, response = "drop"
    ))
  }

  keep <- !response_missing
  if (!any(keep)) {
    .gllvmTMB_abort_all_response_rows_missing(
      fixed_formula, data, trait_col = trait_col
    )
  }

  if (!is.null(weights)) {
    w_dim <- dim(weights)
    if (!is.null(w_dim)) {
      cli::cli_abort(c(
        "{.arg weights} must be a length-{nrow(data)} numeric vector in the long-format API.",
        "x" = "Got {.code dim(weights)} = c({paste(w_dim, collapse = ', ')}).",
        ">" = "For per-cell weights aligned with a wide response matrix, use {.fn gllvmTMB_wide}."
      ))
    }
    if (!is.numeric(weights)) {
      cli::cli_abort(c(
        "{.arg weights} must be numeric.",
        "x" = "Got class {.cls {class(weights)[1]}}.",
        ">" = "Pass a numeric vector, e.g. {.code as.numeric(weights)}."
      ))
    }
    if (length(weights) != nrow(data)) {
      cli::cli_abort(c(
        "{.arg weights} must be a length-{nrow(data)} numeric vector in the long-format API.",
        "x" = "Got length {length(weights)}.",
        ">" = "Pass one weight per row of {.arg data}."
      ))
    }
    weights <- as.numeric(weights)[keep]
  }

  original_row <- which(keep)
  data <- data[keep, , drop = FALSE]
  cli::cli_inform(c(
    "i" = "{.fn gllvmTMB}: dropped {n_dropped} row{?s} with {.code NA} response."
  ))

  list(
    data = data,
    weights = weights,
    n_dropped = n_dropped,
    is_y_observed = NULL,
    original_row = original_row,
    n_missing_response = n_missing_response,
    response = "drop"
  )
}


#' Control parameters for [gllvmTMB()]
#'
#' @param d_B,d_W **Not read by the fitter.** Retained in the control list for
#'   backward compatibility only. Set latent rank in the formula with
#'   `latent(..., d = K)` (or the `d` argument on the keyword helper), not
#'   here.
#' @param spde_mode **Not read by the fitter.** Retained for backward
#'   compatibility only. Spatial field sharing is determined by the
#'   `spatial_*()` formula keyword, not by this control argument.
#' @param n_init Number of random-start replicates. Reduced-rank GLLVMs
#'   are often multimodal because the latent-factor likelihood has many
#'   equivalent local maxima; running several restarts with different
#'   starting values and keeping the fit with the lowest `-logLik`
#'   reduces the risk of settling on a suboptimal solution. Default
#'   3 (the default start and two jittered restarts, plus the `svd_start`
#'   restart when that applies); `n_init = 1L` restores a single start.
#'   Fits that use the exact search of `gaussian_hessian` and have at most 1000
#'   observations use 10 starts instead, unless you give `n_init`, `start_from`
#'   or `start_method`: small data sets often have several optima. Ten starts
#'   can still miss the best one, so with few units (about 30 or fewer) try
#'   `n_init = 20` and check that the log-likelihood does not improve.
#'   The default can differ between two models of the same data, so set the
#'   same `n_init` in both before a likelihood-ratio test or an AIC comparison.
#'   Increase to 5–10 for two-level rr models, and to check any fit whose
#'   log-likelihood will be compared: a single start can stop at a lower
#'   local optimum while reporting `convergence = 0`, a positive-definite
#'   Hessian and a small gradient. The jittered restarts
#'   are drawn under a fixed internal seed, so the same data and model
#'   give the same restarts, and the fit does not change or depend on the
#'   session random-number stream (`.Random.seed`).
#'   For some maximum-likelihood Gaussian fits to a response with an SD below
#'   1e-3 every restart is run a second time in units of that SD
#'   (`restart_history` adds `"(sd units)"` to its label), also with
#'   `n_init = 1L`.
#' @param svd_start Logical. If `TRUE` (default), a fit with an ordinary
#'   `latent()` block is also optimised from a second, data-informed start
#'   whose loadings and latent scores come from one singular value
#'   decomposition of the residual matrix, and the start with the lower
#'   objective is kept (`restart_history` labels it `"svd"`). The default
#'   start alone sometimes stopped at a lower local optimum with clean
#'   diagnostics. This adds one optimisation per fit and uses
#'   no random numbers. It is skipped when `start_from` or `start_method` is
#'   supplied and on the `estimator = "mspl"` route. Set `FALSE` for the
#'   single-start behaviour of gllvmTMB 0.8.0 and earlier.
#' @param optimizer Optimiser for the native Laplace and AGHQ routes. For the
#'   experimental VA route, omission keeps the family registry's automatic
#'   primary solver; explicitly set `"nlminb"` to pin that solver or `"optim"`
#'   to select `"BFGS"` or `"L-BFGS-B"` through `optArgs$method`.
#' @param optArgs Native optimiser arguments. Existing Laplace and AGHQ
#'   behavior is unchanged. For VA, `nlminb` accepts `control`, `lower`,
#'   `upper`, and `scale`; `optim` accepts a nested `control` list and
#'   `method = "BFGS"` or `"L-BFGS-B"` (the latter also accepts bounds).
#'   Put native stopping controls such as `maxit` inside `control`; unknown or
#'   method-incompatible values are rejected before the VA objective is built.
#' @param va_polish For VA fits, whether to run the existing secondary solver
#'   polishing sequence after each primary start. Defaults to `TRUE` to retain
#'   prior behavior; `FALSE` disables every secondary solver and is useful for
#'   controlled optimizer comparisons. The four primary starts and their
#'   existing agreement rule are unchanged. BFGS uses a dense inverse-Hessian
#'   approximation, so its memory use grows quadratically with the parameter
#'   count; use it as an opt-in method for modest models.
#' @param optimizer_passes Number of exact-gradient optimisation passes from
#'   the preceding estimate. The default `1` retains the historical single
#'   pass. A later pass is retained only when it converges and does not increase
#'   the objective. It is available for native Laplace fits with `aghq = FALSE`.
#'   The setting is saved in the public call and replayed by [update()].
#' @param init_jitter Standard deviation of N(0, sigma) jitter applied to
#'   the starting parameter vector across the `n_init` restarts.
#'   Default 0.3.
#' @param init_strategy One of `"default"` (current behaviour) or
#'   `"single_trait_warmup"`. The warmup option fits an intercept-only univariate GLM
#'   per trait — with that trait's family — and seeds the matching
#'   `log_phi_*` entries before `MakeADFun()`. Recommended for count
#'   families (especially `nbinom2`) where the default initialisation
#'   can leave the optimiser walking the
#'   \eqn{(\psi_t, \phi_t)} trade-off ridge. No effect for traits whose
#'   family doesn't carry a `phi` parameter (Gaussian, Poisson, binomial).
#'   Default `"default"`.
#' @param start_method Optional reduced-rank starting-value method, modelled
#'   after `glmmTMB::glmmTMBControl(start_method = ...)` but extended for
#'   two-level gllvmTMB models. Use `list(method = "res", jitter.sd = 0.2)`
#'   to seed `latent()` loadings and latent scores from a reduced-rank
#'   decomposition of fixed-effect residuals. Use `list(method = "indep")`
#'   to first fit the matching independent diagonal GLMM/GLLVM and
#'   copy its estimated fixed effects, per-trait variance starts, and random
#'   effects into the full latent covariance fit. `jitter.sd` adds Normal jitter
#'   to residual-start latent scores. Default
#'   `list(method = NULL, jitter.sd = 0)` keeps the historical starts.
#' @param start_from Optional fitted `gllvmTMB` object, usually a simpler
#'   model such as one `latent()` tier or an independent diagonal model
#'   (`indep()`). Any estimated TMB
#'   parameters with shapes matching the current model are copied into the
#'   starting parameter list before optimisation.
#'   This implements the "fit simpler, then use it as starting values"
#'   workflow recommended for complex reduced-rank models.
#' @param se Logical; if `TRUE`, compute `TMB::sdreport()` after
#'   optimisation so Wald standard errors and Hessian diagnostics are
#'   available. If `FALSE`, skip standard-error calculation and return the
#'   point-estimate fit with `sd_report = NULL` and a diagnostic note. This
#'   is useful for hard models where the point estimate is needed and
#'   uncertainty will be obtained by bootstrap or profile methods. Default
#'   `TRUE`.
#' @param verbose If `TRUE`, prints a one-line summary per restart so
#'   the user can see which seed led to the winning fit. Default
#'   `FALSE`.
#' @param va_H Gauss-Hermite quadrature order for the variational route, a
#'   single odd integer `>= 3` (default `7`). Ignored unless
#'   `integration = "va"`.
#'
#'   Quadrature dominates the cost of a variational fit and the work is linear
#'   in `H`, so this is the main speed control on that route. On a binomial
#'   probit cell with 20 traits, `H = 7` was indistinguishable from `H = 61` in
#'   both the recovered loading scale and the recovered linear predictor, at
#'   two and at five latent dimensions, while running 3.4-6.7 times faster.
#'   `H = 5` was measurably worse at five latent dimensions. These results
#'   support `H = 7` as the default; `H = 61` remains available as a
#'   diagnostic.
#'
#' @param va_eval_method How the variational route evaluates the per-observation
#'   expectation. `"auto"` (default) selects Gauss-Hermite quadrature for every
#'   admitted scalar family/link cell and is what you want unless you are
#'   comparing methods.
#'
#'   `"gh"` uses Gauss-Hermite quadrature. `"jj"` uses the Jaakkola-Jordan
#'   bound, which is defined only for pure binomial-logit fits and is
#'   substantially cheaper. The two differ in more than speed: on binary data
#'   the bound's recovered loading magnitudes are biased downward and do not
#'   improve as the sample grows, whereas quadrature's converge. Latent-variable
#'   *scores*, and therefore ordinations, are effectively unaffected by the
#'   choice. Ignored unless `integration = "va"`.
#'
#' @param integration Which method evaluates the latent-variable integral.
#'   `"laplace"` (default) is the Laplace approximation. For an unpenalised
#'   native-Laplace fit, [logLik()], [AIC()], [BIC()] and likelihood-ratio tests
#'   have their ordinary maximum-likelihood interpretation. AGHQ-refined fits
#'   also expose these methods, but use a different integration objective and
#'   must not be compared across engines; with a loading ridge, the fitted
#'   point is penalised MAP and ordinary likelihood-comparison interpretations
#'   do not apply.
#'
#'   `"va"` selects an opt-in **research** route whose objective is an evidence
#'   lower bound, not a marginal likelihood. Fixed-effect [vcov()] and
#'   [confint()] use profiled-Schur VA-Wald information and are labelled
#'   `calibrated = FALSE`; [getLV()] can return a variational posterior SD,
#'   which is not a frequentist random-effect standard error. No nominal
#'   coverage claim is made. A bound must not be compared across ranks or
#'   models, so it cannot be used for model or rank selection.
#'
#'   It is currently admitted only for these model conditions:
#'   `latent(..., unique = FALSE)`, the 18 scalar family/link cells in the
#'   response-family registry, `d` up to 2, up to 80 responses, at least 100
#'   units, and the native TMB engine. Requesting it outside these conditions
#'   is an **error**, not a warning. The `d`
#'   limit is retained from the historical explicit-JJ preregistered recovery
#'   gate: `d = 4` was measured and refused because, with few responses, the
#'   planted axes collapsed more often than that gate allowed. This is an
#'   implementation admission fence, not recovery evidence for the current
#'   automatic GH-H7 route. In the current 36-cell family-by-rank campaign only
#'   the Poisson-log `q = 5` cell passed the overall point route, and that rank
#'   lies outside the public `d <= 2` fence; VA therefore remains experimental
#'   and `calibrated = FALSE`.
#'   It cannot be combined with `aghq`, which is an alternative evaluation of
#'   the same integral rather than an additional layer.
#'
#'   Offering this value advertises nothing about its accuracy.
#'
#'   `r lifecycle::badge("experimental")` The **ordination surface is
#'   available** for a `"va"` fit: [extract_ordination()], [getLV()],
#'   [getLoadings()] and [extract_loadings()] return latent scores and
#'   loadings as POINT ESTIMATES. Fixed-effect [confint()] and [vcov()] expose
#'   uncalibrated VA-Wald uncertainty; `getLV(se = TRUE)` returns a variational
#'   *posterior* SD, not a frequentist standard error, and only when
#'   `eval_method` resolves to `"gh"`. Loading/covariance intervals remain
#'   unavailable.
#'
#'   **Historical explicit-JJ evidence.** Recovery of the ordination below was
#'   measured with the earlier JJ evaluator against planted truth at the
#'   admitted cells (`d = 2`, 8 responses, n = 150 and 400, 50 seeds per cell),
#'   with the Laplace route run on the same simulated data as a control. This
#'   campaign predates the current
#'   automatic Gauss-Hermite default and must not be used as evidence for the
#'   accuracy of the current GH-default route:
#'
#'   * **Gaussian**: the loading-implied variance is recovered at 0.98–1.02 of
#'     truth, and the mean paired difference in latent-score correlation
#'     against Laplace is below `2e-07` at both `n`.
#'   * **Poisson**: also 0.98–1.02 of truth, with a paired latent-score
#'     difference of ~`4e-04` — negligible in magnitude but statistically
#'     detectable, and the loading scale sits ~1% below Laplace.
#'   * **Binomial**: latent scores recover at about r = 0.59. That ceiling is a limit
#'     of **binary data** at these cells rather than of the historical JJ route —
#'     the Laplace default reaches about r = 0.56–0.59 on the same data, and a third
#'     estimator (Gauss-Hermite) lands in the same place. The loading SCALE,
#'     however, is biased low (0.58–0.67 of truth) and this **is** a real bias
#'     relative to Laplace, whose median brackets 1. Read a binomial
#'     ordination's axes and relative positions, not the absolute magnitude of
#'     its loadings.
#'
#'   The comparison is not effort-matched: the historical JJ arm ran four starts
#'   behind an agreement-and-gradient health gate, the Laplace arm a single
#'   start admitted on a positive-definite Hessian.
#'
#'   `"va"` returns an object of class `"gllvmTMB_va"` (see
#'   [gllvmTMB_va-methods]) rather than an ordinary fit, so that every method
#'   which would treat its objective as a likelihood fails loudly instead of
#'   returning a number. Because the engine runs its own multi-start and
#'   optimiser policy, `optimizer` and `optArgs` select the VA primary solver,
#'   while `va_polish` controls the existing secondary-solver sequence. If
#'   `optimizer` is omitted, the family registry still selects the primary
#'   solver. For a fitted VA object, per-start diagnostics are in
#'   `fit$engine_result$starts[[i]]`: `primary_optimizer` names the selected
#'   primary method and `final_optimizer` names the method whose parameter
#'   vector and objective were retained. `polish_optimizer` summarizes the
#'   polish methods actually attempted (`"disabled"`, `"not_attempted"`,
#'   `"nlminb_attempted"`, or `"nlminb_then_L-BFGS-B_attempted"`). The ordered
#'   `optimizer_attempts` records include an `accepted` flag. The primary result
#'   starts accepted; a polish record is accepted only when it replaces the
#'   retained result. Acceptance records replacement, not convergence or a
#'   healthy fit; inspect `convergence` and `healthy` separately. Thus the last
#'   accepted attempt identifies `final_optimizer`; a failed primary has no
#'   retained solver and records `NA`. The settings `n_init`, `start_from`,
#'   `init_*` and `se` have no effect
#'   on this route. Any model structure the route cannot represent (a latent
#'   term away from the unit grouping, a constrained ordination, an offset,
#'   weights, `REML`, `lambda_constraint`, `Xcoef_fixed`, or a further random
#'   effect) is an **error**, never a silent omission.
#'
#'   There is no `"eva"` value. The EVA engine exists in this package and is
#'   reachable as a research route, but it is not wired to [gllvmTMB()], and an
#'   argument value that could only ever raise an error would advertise a
#'   capability the package does not have. No general coefficient, covariance,
#'   interval, or calibration claim is made for EVA. Existing measurements are
#'   research diagnostics only and do not establish a public estimator route.
#' @param aghq Adaptive Gauss-Hermite quadrature for the between-unit latent
#'   block. `FALSE` (default) fits by Laplace approximation. A positive integer
#'   requests that many quadrature nodes. `"auto"` lets the package decide, and
#'   it declines to Laplace whenever the model is ineligible or the expected
#'   gain does not justify the cost. **Opt-in and experimental**: no capability
#'   claim is made for quadrature-fitted models, and eligibility is narrow — the
#'   random part must be a single ordinary `latent()` block on the unit tier.
#'   Check `fit$aghq$used` and `fit$aghq$converged`; a non-converged AGHQ fit
#'   warns that its estimates may be unreliable.
#'   The route that runs depends on the model; `fit$aghq$route` names it
#'   (`"template"`, `"bernoulli_rank2"`, `"poisson_rank1"` or `"nested"`, and
#'   `"none"` for a Laplace fit). Only a node count you type selects the last
#'   two: `"auto"` and `TRUE` never do.
#'   On the `"nested"` route, `fit$aghq$starts_agree` says whether the starting
#'   points tried reached the same log-likelihood (`NA`: not known). `TRUE` does
#'   not show that no better optimum exists.
#'
#'   \tabular{llllllll}{
#'     Route \tab Families \tab Ranks \tab Traits at least \tab Unique variances \tab Ridge \tab Standard errors \tab Nodes at least \cr
#'     loadings only \tab families the gate admits \tab 1 or more \tab none \tab none (`unique = FALSE`) \tab `aghq_ridge`, default 2 \tab Wald, nodes held fixed \tab 2 \cr
#'     rank-two Bernoulli \tab one trial, logit \tab 2 \tab none \tab none (`unique = FALSE`) \tab `aghq_ridge = Inf` only \tab Wald, nodes held fixed \tab 4 \cr
#'     rank-one Poisson \tab Poisson, log \tab 1 \tab 3 \tab free \tab `aghq_ridge`, default 2 \tab none \tab 2 \cr
#'     nested \tab Poisson (log) ranks 2 to 3; binomial (logit, 2 or more trials) ranks 1 to 3 \tab 1 to 3 \tab 3, 5, 6 for ranks 1, 2, 3 \tab free \tab none \tab none \tab 9 \cr
#'   }
#'
#'   The two free-variance routes need a single ordinary `latent()` block with
#'   its default unique variances, at most one record per site and trait, unit
#'   weights, and unconstrained parameters. Only Poisson with two factors may
#'   have missing cells, as absent rows or `NA`. A missing cell means that the
#'   trait was not recorded at that site. If it was looked for and not found,
#'   the count is zero and needs its own row. Two factors also need enough
#'   pairs of traits recorded together; the Laplace fit is returned, with the
#'   reason, when there are too few. They return point estimates only:
#'   standard errors and intervals are unavailable (the estimates, covariances,
#'   correlations and predictions remain usable), and recovery evidence is
#'   limited to small simulated panels. The nested route refuses a finite
#'   ridge and returns the Laplace fit with a warning. On both free-variance
#'   routes, predictions, scores and [getLV()] are conditional modes at the
#'   AGHQ estimates (the joint mode of the scores and unique effects), not
#'   posterior means.
#'   The nested route is slow: rank three took 2 to 7 minutes on panels of 25
#'   to 80 sites, and typically 30 to 65 minutes with 200 sites and eight
#'   traits.
#' @param aghq_iter_cap Optimiser iteration budget for the first adaptation
#'   pass. Default `1L`. Later passes escalate when continuation is enabled.
#' @param aghq_n_adapt Maximum number of adaptation passes. Default `400L`.
#' @param aghq_ridge Ridge penalty on the loadings, as the scale `tau`;
#'   `Inf` disables it. Default `2`. Naming a numeric value explicitly also
#'   makes the `Laplace + ridge` control reachable without quadrature.
#'   The default does not penalise an ordinary Laplace fit unless the caller
#'   explicitly names `aghq_ridge`. AGHQ itself is opt-in. Once enabled, the
#'   loadings-only and rank-one Poisson routes use the default `tau = 2`
#'   penalised MAP fit unless `Inf` is requested. The nested route applies no
#'   ridge, and a finite ridge named explicitly sends that model back to
#'   Laplace (see `aghq`). `fit$aghq$ridge_tau` is `Inf` when there is none.
#'   `"auto"` is an **opt-in experimental** route for pure single-trial
#'   Bernoulli models with one ordinary unit-tier `latent()` block. It uses an
#'   unpenalised 9-node multi-start AGHQ pilot, then
#'   `tau = min(6, max(1, ||Lambda_pilot||_F / sqrt(pq)))`. If the pilot or
#'   scale-aware final fit is unusable, the returned fit transparently falls
#'   back to the shipped `tau = 2` route; inspect
#'   `fit$aghq$ridge_auto`. Evidence supports failure/runaway avoidance in this
#'   scope, not a broad loading-accuracy improvement. The measured grid used a
#'   logit link with `p = 6`, `q = 2`, and `n = 100`, `400`, or `1600`; other
#'   links and dimensions are extrapolations. The
#'   `"auto"` route always uses 9-node multi-start AGHQ for both pilot and final
#'   fits; a conflicting node/start control is replaced with a warning, while an
#'   explicit `aghq = FALSE` is incompatible.
#' @param fixed_effect_priors Optional data frame with `coefficient`, `mean`
#'   and `sd` columns naming exact fixed-effects model-matrix columns. For
#'   `~ 0 + trait + trait:x`, item intercepts are named `traita`, not
#'   `(Intercept)`, and slopes include `traita:x`. Use [fixed_effect_priors()]
#'   for explicit link-aware reference scales on standardized predictors.
#'   Default `NULL` adds no fixed-effect prior. Finite positive SDs define
#'   independent normal densities including their constants; `Inf` disables
#'   a row. Loading priors remain separately controlled by `loading_ridge`.
#'   Currently supported for ordinary unit-tier latent/indep Gaussian or binomial logit/probit
#'   native Laplace models, without constrained coefficients, structured sources,
#'   missing responses or non-unit weights. Eligible ordinary latent models may
#'   also request AGHQ; check both `fit$aghq$used` and `fit$aghq$converged`.
#'   Ineligible requests fall back to Laplace with a warning; a non-converged
#'   AGHQ fit also warns. Initial AGHQ validation is limited to a
#'   rank-one probit example. `dep()`, Julia, MSPL, REML and VA are rejected. Estimates are MAP points; inverse penalized curvature is local
#'   approximate posterior covariance, not calibrated sampling uncertainty.
#'   Profile intervals, bootstrap intervals and prediction SEs are withheld.
#' @param priors Optional unified prior table with `prior`, `class`, and `coef`
#'   character columns. `class = "fixef"` targets one exact response fixed-effect
#'   coefficient (`dpar = "mu"`, `scale = "link"`) and supports
#'   `normal(mean, sd)`, `student_t(location, scale, df)`, or the compatibility
#'   penalty `ridge(lambda)`. A single `class = "loading"` row supports only the
#'   existing blanket loading ridge, expressed as `ridge(lambda)`, `coef =
#'   "all"`, and `scale = "loading_coef"`; it does not select named loading
#'   coefficients. `class = "residual_sd"` admits one row
#'   `gamma(mean, shape)` targeting `dpar = "sigma"`,
#'   `coef = "(Intercept)"`, and `scale = "natural_sd"`. It is currently
#'   limited to complete, unit-weight Gaussian fits with one estimated
#'   intercept-only residual SD under native TMB ML Laplace. The normalized
#'   Gamma density is on natural sigma and adds no log-sigma Jacobian; shape
#'   must exceed one. `class = "unique_variance"` also admits
#'   `gamma(mean, shape)` on a named kernel's trait-specific Psi SD, selected by
#'   `trait`, `kernel`, and `scale = "natural_sd"`; it requires a fitted
#'   `kernel_latent(..., unique = TRUE)` component. Its normalized density is
#'   on `sqrt(Psi[t,t])`, with no log-SD Jacobian. Fixed-effect, residual-SD,
#'   and unique-variance rows can be combined when their model-specific route
#'   constraints are met. Other group, block, response, latent-score,
#'   random-effect SD, correlation, and non-mean distributional targets are
#'   unsupported. The table cannot be combined with `fixed_effect_priors` for
#'   the same fixed targets or with a legacy loading-ridge control for the
#'   loading target. The original and resolved rows are retained in
#'   `fit$prior_table` and `fit$prior_table_resolved`. `update()` is supported
#'   for prior-table fits and replays the stored rows exactly. Other ordinary
#'   fits must be refit from their formula and data. Normal, Student-t and Gamma
#'   densities retain their normalizing constants; ridge rows reproduce the
#'   existing unnormalized quadratic penalty.
#' @param kernel_psi_sd_prior Optional data frame with `kernel`, `trait`,
#'   and `scale` columns. Each row applies an independent half-normal prior
#'   with density on the natural standard deviation `sqrt(Psi[t,t])` for the
#'   named kernel and trait. The positive `scale` is expressed in response
#'   units. The density is evaluated with respect to the natural SD, so the
#'   objective uses `sigma = exp(log_sigma)` without an additional log-SD
#'   Jacobian. This prior is opt-in and may be combined with fixed-effect
#'   priors, but not a loading penalty (`loading_ridge` or a finite
#'   `aghq_ridge`). It changes neither the default fit nor the loading penalty.
#'   Omitted kernel and trait pairs remain unpenalized. The half-normal density
#'   has its mode at zero and does not prevent near-zero estimates; treat it as
#'   a scale sensitivity, not a boundary-avoidance method. It is currently
#'   supported for native-TMB ML Laplace Gaussian fits with a fitted kernel Psi
#'   (`kernel_latent(..., unique = TRUE)`). MAP estimates and, when requested,
#'   local approximate posterior curvature are returned; calibrated intervals,
#'   profile intervals, bootstrap intervals, Julia, REML, MSPL, and VA are not
#'   supported for this prior.
#' @param loading_ridge Integration-neutral alias for `aghq_ridge`. Use this
#'   spelling to request the same loading MAP penalty on a Laplace fit without
#'   suggesting that the penalty belongs to AGHQ. The default `NULL` preserves
#'   historical unpenalised Laplace fits. Supply at most one of
#'   `loading_ridge` and `aghq_ridge`; neither may be combined with
#'   `estimator = "mspl"`. A finite positive value is the standard deviation
#'   `tau` of independent zero-mean normal priors on free ordinary between-unit loadings:
#'   `loading_ridge = 2` means variance `2^2`, smaller positive values apply
#'   stronger shrinkage, and `Inf` disables the penalty. For unstable binomial
#'   fits with ordinary between-unit latent loadings, an explicit
#'   `loading_ridge = 2` fit is a starting sensitivity analysis; this does not
#'   change the ordinary Laplace default. Estimates
#'   are penalised MAP points. Retained penalised-Hessian LV uncertainty is a
#'   local posterior approximation conditional on `tau`, with delta-method
#'   propagation for trait effects, not calibrated repeated-sampling coverage.
#'   Older fits without the required metadata withhold LV uncertainty.
#' @param warn_runaway If `TRUE` (default), warn when a binomial
#'   latent-variable fit triggers the package's existing runaway-loading
#'   diagnostic. The warning is shown once per session for each distinct
#'   dataset and model (response, family and link, and loading-matrix shape), so
#'   a second, different runaway fit in the same session still warns while a
#'   re-fit of the same data and model does not. Set `FALSE` to silence the
#'   fit-time warning; the diagnostic remains available through
#'   [gllvmTMB_diagnose()]. The same switch also governs the multinomial contrast-degeneracy warning (collapsed contrast
#'   variance, rail-correlated contrasts, or a collapsed spatial range), which
#'   uses its own once-per-session slot so neither family's warning can
#'   suppress the other's. Ordinal fits emit no fit-time warning: the
#'   `ordinal_probit()` loading screen reports through [check_gllvmTMB()] only.
#'   The same switch governs the Laplace-optimism warning (`laplace_warn_thresh`).
#' @param laplace_warn_thresh Numeric scalar, default `2`. At the end of a fit,
#'   the marginal logLik is re-evaluated at the fitted parameters by adaptive
#'   Gauss-Hermite quadrature (the audit behind the `laplace_accuracy` row of
#'   [check_gllvmTMB()], with the same work cap) and a one-line warning is given
#'   when the Laplace logLik exceeds it by more than this many units. It applies
#'   to Laplace fits whose only random block is the between-unit latent block with
#'   `d` from 1 to 3; other fits, and problems above the work cap, are skipped.
#'   `FALSE` turns the audit off. `warn_runaway = FALSE` also turns it off.
#' @param laplace_auto_refit If `TRUE` (default), a Laplace fit that the audit
#'   above flags (Laplace logLik more than `laplace_warn_thresh` units above the
#'   quadrature value) is refitted with 9-node adaptive Gauss-Hermite quadrature
#'   (`aghq = 9`), a message says so, and the AGHQ fit is returned; the
#'   provenance is in `fit$laplace_auto_refit`. **This is a default change:**
#'   AGHQ used to be opt-in only. Set `FALSE` to keep the plain Laplace fit (the
#'   audit warning is then given instead). The refit is skipped, and the Laplace
#'   fit kept, when the audit does not apply (see `laplace_warn_thresh`), when
#'   `aghq` (including `aghq = FALSE`), `aghq_ridge` or `loading_ridge` is set
#'   explicitly, when `integration` is not `"laplace"`, when
#'   `optimizer_passes > 1`, or when the AGHQ refit fails or does not converge.
#'   `laplace_warn_thresh = FALSE` or `warn_runaway = FALSE` also turn it off.
#'   The refit **keeps the default loading ridge** (`aghq_ridge`, tau = 2), so
#'   `logLik()` on it is a penalised value; an explicit ridge is the way to opt
#'   out of the refit, not a way to change it. [getLoadings()], [getLV()],
#'   [extract_ordination()], [extract_loadings()], [rotate_loadings()] and
#'   [ordiplot()] work on the refitted model (the scores are conditional modes,
#'   kept in `fit$aghq$z_B_mode`); score uncertainty
#'   ([ordination_uncertainty()], `getLV(se = TRUE)`) is not available on an
#'   AGHQ fit, so use `laplace_auto_refit = FALSE` for it.
#'
#'   The same switch also covers `zi_poisson()`: a Laplace fit that did not
#'   converge, or stopped where the approximation is degenerate, is refitted
#'   with `aghq = 9`, without consulting the audit (`laplace_warn_thresh` and
#'   `warn_runaway` do not apply). This is limited to models with at most 2
#'   latent factors whose latent scores are the only random effects (e.g.
#'   `latent(..., unique = FALSE)`); any other failed fit is returned as it is,
#'   with a warning. Provenance is in
#'   `fit$zi_poisson_aghq_rescue`, and `fit$aghq$converged` says whether the
#'   quadrature search converged. If it did not, the Laplace fit is returned.
#'   Setting `aghq`, `aghq_ridge`, another `integration` or
#'   `optimizer_passes > 1` turns this off.
#' @param aghq_continuation If `TRUE` (default), the adaptation loop may raise
#'   `aghq_iter_cap` across passes. `FALSE` pins the cap and disables escalation.
#' @param aghq_shift_tol,aghq_grad_tol,aghq_f_tol Convergence tolerances for the
#'   adaptation loop: the quadrature-point shift, the gradient at the adaptation
#'   point, and the change in objective. Defaults `1e-4`, `1e-4`, `1e-9`.
#'   In the ordinary adaptation loop, `aghq_grad_tol` and `aghq_grad_tol_rel`
#'   are checked against the gradient with the quadrature points held fixed;
#'   the gradient of the full AGHQ objective can be larger. Two stops use the
#'   full objective's gradient instead: recovery after a cap-1 stall, and the
#'   direct solver (stop reason containing "fully adapted").
#' @param aghq_grad_tol_rel Relative gradient tolerance, tested as
#'   `max|grad| / max(1, |objective|)`. Default `1e-6`. The gradient of a
#'   likelihood summed over many observations grows with the sample, so the
#'   absolute `aghq_grad_tol` on its own becomes unreachable at scale. The two are
#'   combined with `OR`, so this can only ever admit more fits as converged, never
#'   fewer. Set it to `0` to test the absolute tolerance only. Check
#'   `fit$aghq$converged` and `fit$aghq$stop_reason`. A capped inner
#'   optimiser can report an iteration limit even after the outer loop converges.
#'   For complete Bernoulli logit panels with two latent dimensions, unit
#'   weights, unconstrained loadings, no priors, `aghq_ridge = Inf` and at
#'   least four nodes per dimension, the default multistart schedule can
#'   optimise the adaptive likelihood directly. The solver tries `nlminb`
#'   and can restart with BFGS. When a starting loading exceeds eight in
#'   absolute value, the direct solver rescales the starting loadings to a
#'   maximum absolute value of one and clips starting coefficients to
#'   `[-4, 4]`. The fitted values remain unrestricted.
#'   A stop reason containing "fully adapted"
#'   means `fit$aghq$grad_max` includes node movement. The reporting tape
#'   holds nodes fixed, so its derivatives can differ. Check loading warnings
#'   and compare quadrature orders before interpreting rare-species effects.
#' @param aghq_multistart If `TRUE` (default), the quadrature is run from two
#'   starting points — the Laplace optimum and a data-driven alternative that uses
#'   no knowledge of the truth — and the fit with the better final objective is
#'   kept. `FALSE` uses the Laplace warm start only, reproducing the behaviour of
#'   earlier versions. The extra start costs one additional adaptation run, and
#'   exists because the Laplace optimum is sometimes itself a runaway that the
#'   quadrature would otherwise inherit. The `"nested"` route runs seven
#'   starts: the Laplace optimum, two variations of it, a fixed pattern and three
#'   with random loadings. The random ones are the same in every call and do not
#'   touch the session's random-number stream. On that route a start that ends with a
#'   unique SD near zero is refitted once from a larger value, also with `FALSE`.
#' @param aghq_escalate_patience Number of accepted passes before the iteration
#'   cap is escalated. Default `3L`.
#' @param aghq_rho_min Minimum trust-region-style acceptance ratio for a pass.
#'   Default `1/64`.
#' @param allow_nongaussian_reml Permit `REML = TRUE` for non-Gaussian families.
#'   Default `FALSE`; the restricted likelihood is defined by a Gaussian
#'   marginalisation, so this is an escape hatch, not an endorsement.
#' @param julia_bridge If `TRUE`, `engine = "julia"` also accepts NB1 and
#'   per-trait ordinal models with fixed-effect covariates. These are
#'   experimental point fits without confidence intervals. The default `FALSE`
#'   refuses them. Ignored when `engine = "tmb"`.
#' @param gaussian_hessian If `TRUE` (default), simple Gaussian fits, by
#'   maximum likelihood or `REML = TRUE`, are optimised with exact second
#'   derivatives, which takes far fewer steps. When that search is used, the
#'   standard errors use the same exact derivatives instead of finite
#'   differences. The model and its likelihood do not change. It applies to a complete, unweighted Gaussian response with one
#'   row per trait and unit, whose only covariance term is an ordinary
#'   `latent()` or `dep()`, fitted with the `"nlminb"` optimiser and no prior,
#'   penalty, fixed loading, bound or scaling. Every other fit, and a very large
#'   one, ignores it. When a model
#'   has several local optima, the two searches can stop at different ones;
#'   `FALSE` gives the search of earlier versions. `fit$opt$gaussian_hessian` is
#'   `"used"`, or `"fallback"` when the ordinary search had to take over, and
#'   absent when the exact derivatives do not apply.
#' @param ... Reserved for future use. Currently ignored with a warning,
#'   except that `REML = TRUE` is an error: pass `REML` to [gllvmTMB()].
#' @param opt Not a setting. Supplying it is an error that points to `optArgs`.
#'
#' @return A `gllvmTMBcontrol` list.
#'
#' @details
#' **Recommended workflow for two-level latent models.** Reduced-rank
#' likelihoods are notoriously multimodal in two-level fits like
#' `value ~ 0 + trait + latent(0+trait|ID, d_B) + latent(0+trait|obs_ID, d_W)`.
#' The recommended workflow is:
#'
#' 1. Run several restarts (`n_init = 5` to `10`) and keep the one
#'    with the lowest `-logLik`.
#' 2. If that fails to converge cleanly, switch the optimiser to
#'    `optim` with `BFGS`:
#'    `gllvmTMBcontrol(optimizer = "optim", optArgs = list(method = "BFGS"))`.
#'    This fallback does not help zero-inflated families. Judge such a fit by
#'    `fit$fit_health$convergence_status`, `max_gradient` and
#'    `min_random_curvature` (a large gradient or a curvature near zero means
#'    the fit is not a maximum), not by `converged` alone, which is also
#'    `FALSE` for a sound fit with a parameter at its boundary.
#' 3. `start_method = list(method = "res", jitter.sd = 0.2)` is
#'    **soft-deprecated as of 0.6.0** and warns once per session. It still
#'    fits: it decomposes the fixed-effect residual matrix into starting
#'    values for \eqn{\Lambda} and the latent scores. Do not reach for it.
#'
#'    It was retired on measurement. Across 89 simulated fits — Gaussian,
#'    Poisson and negative-binomial, `d = 1` to `3`, three and five traits —
#'    it was **never materially better** than the default start (its three
#'    best margins were 0.07, 0.29 and 0.66 log-likelihood units) and was
#'    materially worse eight times, once by 14.6 units. At `d >= 2` it made
#'    no difference at all. Every failure reported `convergence == 0` and a
#'    positive-definite Hessian on both sides, so the worse fit was silent,
#'    and restarts did not detect it: in one such fit all five `n_init = 5`
#'    restarts returned the same worse optimum.
#'
#'    If you use it anyway, compare `fit$opt$objective` against a
#'    default-start fit and keep the lower value.
#' 4. For Gaussian two-level models, prefer
#'    `start_method = list(method = "indep")` or manually fit a simpler
#'    model and pass it through `start_from = simpler_fit`. This is a GLMM
#'    warm start rather than a fixed-effect-only GLM residual start.
#'
#' @examples
#' # gllvmTMBcontrol() is a pure-R constructor: it builds and validates a
#' # control list without fitting anything.
#' gllvmTMBcontrol()                                  # historical defaults
#'
#' # Multi-start to guard against multimodal reduced-rank likelihoods, with
#' # jitter on the starting parameter vector across restarts.
#' gllvmTMBcontrol(n_init = 3, init_jitter = 0.2)
#'
#' # Switch the optimiser to optim + BFGS for finicky two-level rr fits.
#' gllvmTMBcontrol(optimizer = "optim", optArgs = list(method = "BFGS"))
#'
#' # Compare VA primary solvers on the same model and four seeded starts.
#' # This example is deliberately not run automatically because each method
#' # performs four variational fits. Reset the seed for each method and disable
#' # polish so the comparison isolates the selected primary solver.
#' \dontrun{
#' set.seed(20260802L)
#' n <- 120L
#' p <- 4L
#' va_data <- data.frame(
#'   y = rbinom(n * p, 1L, 0.5),
#'   trait = factor(rep(seq_len(p), times = n)),
#'   site = factor(rep(seq_len(n), each = p))
#' )
#' va_formula <- y ~ 0 + trait + latent(0 + trait | site, d = 1,
#'                                      unique = FALSE)
#' va_methods <- list(
#'   nlminb = list(optimizer = "nlminb",
#'                 optArgs = list(control = list(iter.max = 2000L,
#'                                                eval.max = 2000L))),
#'   BFGS = list(optimizer = "optim",
#'               optArgs = list(method = "BFGS",
#'                               control = list(maxit = 2000L))),
#'   `L-BFGS-B` = list(optimizer = "optim",
#'                     optArgs = list(method = "L-BFGS-B",
#'                                     control = list(maxit = 2000L)))
#' )
#' va_fits <- lapply(va_methods, function(method) {
#'   set.seed(1595L)
#'   gllvmTMB(
#'     va_formula, data = va_data,
#'     family = stats::binomial(link = "probit"), unit = "site",
#'     control = gllvmTMBcontrol(
#'       integration = "va", va_H = 7L, va_eval_method = "gh",
#'       optimizer = method$optimizer, optArgs = method$optArgs,
#'       va_polish = FALSE
#'     )
#'   )
#' })
#' lapply(va_fits, function(fit) {
#'   starts <- fit$engine_result$starts
#'   data.frame(
#'     start = vapply(starts, `[[`, integer(1), "start"),
#'     primary = vapply(starts, `[[`, character(1), "primary_optimizer"),
#'     final = vapply(starts, `[[`, character(1), "final_optimizer"),
#'     polish = vapply(starts, `[[`, character(1), "polish_optimizer"),
#'     objective = vapply(starts, `[[`, numeric(1), "objective"),
#'     convergence = vapply(starts, `[[`, integer(1), "convergence")
#'   )
#' })
#' }
#'
#' # Experimental, opt-in scale-aware ridge for the evaluated Bernoulli AGHQ
#' # scope. The route uses a fixed 9-node multi-start rule; this is not an
#' # interval-calibration certificate.
#' gllvmTMBcontrol(aghq_ridge = "auto")
#' # The same fixed loading MAP penalty, named independently of integration.
#' gllvmTMBcontrol(loading_ridge = 2)
#'
#' \donttest{
#' # Nested AGHQ: binomial, rank one, free unique variances (a node count is needed).
#' set.seed(1); z <- rnorm(60)
#' d <- data.frame(site = factor(rep(1:60, 5)), trait = factor(rep(1:5, each = 60)))
#' d$y <- rbinom(300, 8, plogis(c(1, -1, 0.8, 0.5, -0.6)[d$trait] * z[d$site]))
#' fit <- gllvmTMB(cbind(y, 8 - y) ~ 0 + trait + latent(0 + trait | site, d = 1),
#'   data = d, family = binomial(), unit = "site",
#'   control = gllvmTMBcontrol(aghq = 9, se = FALSE))
#' fit$aghq$route
#' }
#'
#' # A half-normal prior on selected named-kernel Psi SDs. The scale is in
#' # response units; each row selects one kernel and trait.
#' psi_prior <- data.frame(kernel = "tip", trait = "leaf", scale = 0.5)
#' gllvmTMBcontrol(kernel_psi_sd_prior = psi_prior)
#'
#' # Fit the sensitivity model from either long or wide data. The repeated
#' # kernel names select distinct covariance components, and unique = TRUE
#' # includes each component's trait-specific Psi diagonal.
#' set.seed(42)
#' n <- 8L
#' species <- c(paste0("H", seq_len(n)), paste0("P", seq_len(n)))
#' A <- 0.6^abs(outer(seq_len(n), seq_len(n), "-"))
#' I <- diag(n)
#' K_phy <- rbind(cbind(A, 0.55 * A), cbind(0.55 * A, A))
#' K_tip <- rbind(cbind(I, 0.55 * I), cbind(0.55 * I, I))
#' dimnames(K_phy) <- dimnames(K_tip) <- list(species, species)
#' Y <- cbind(
#'   leaf = c(sin(seq_len(n)), rep(NA_real_, n)),
#'   stem = c(cos(seq_len(n)), rep(NA_real_, n)),
#'   jaw = c(rep(NA_real_, n), sin(seq_len(n) + 0.3)),
#'   limb = c(rep(NA_real_, n), cos(seq_len(n)))
#' )
#' wide <- data.frame(species = factor(species), Y, check.names = FALSE)
#' long <- data.frame(
#'   species = factor(rep(species, each = ncol(Y))),
#'   trait = factor(rep(colnames(Y), times = length(species))),
#'   value = as.vector(t(Y))
#' )
#' psi_prior <- data.frame(kernel = "tip", trait = "leaf", scale = 0.5)
#' wide_map <- gllvmTMB(
#'   traits(leaf, stem, jaw, limb) ~ 1 +
#'     kernel_latent(species, K = K_phy, d = 1, name = "phy", unique = TRUE) +
#'     kernel_latent(species, K = K_tip, d = 1, name = "tip", unique = TRUE),
#'   data = wide, unit = "species", cluster = "species", family = gaussian(),
#'   missing = miss_control(response = "include"), known_sigma_eps = 0.12,
#'   control = gllvmTMBcontrol(se = FALSE, kernel_psi_sd_prior = psi_prior)
#' )
#' long_map <- gllvmTMB(
#'   value ~ 0 + trait +
#'     kernel_latent(species, K = K_phy, d = 1, name = "phy", unique = TRUE) +
#'     kernel_latent(species, K = K_tip, d = 1, name = "tip", unique = TRUE),
#'   data = long, unit = "species", trait = "trait", cluster = "species",
#'   family = gaussian(), missing = miss_control(response = "include"),
#'   known_sigma_eps = 0.12,
#'   control = gllvmTMBcontrol(se = FALSE, kernel_psi_sd_prior = psi_prior)
#' )
#' wide_map$objective_components
#' long_map$objective_components
#'
#' # Experimental scalar variational route: public auto uses GH with H = 7.
#' gllvmTMBcontrol(integration = "va")
#' # H = 61 remains a diagnostic; JJ is explicit binomial-logit only.
#' gllvmTMBcontrol(integration = "va", va_H = 61, va_eval_method = "gh")
#'
#' @export
gllvmTMBcontrol <- function(
  d_B = NULL,
  d_W = NULL,
  spde_mode = c("per_trait", "shared"),
  n_init = 3L,
  optimizer = c("nlminb", "optim"),
  optArgs = list(),
  init_jitter = 0.3,
  init_strategy = c("default", "single_trait_warmup"),
  start_method = list(method = NULL, jitter.sd = 0),
  start_from = NULL,
  se = TRUE,
  verbose = FALSE,
  ## Which integration method evaluates the latent-variable integral. "eva" is
  ## deliberately NOT admitted: its engine exists and is reachable as a research
  ## route, but it is not wired to gllvmTMB(), and offering an argument value
  ## that can only ever error would advertise a capability the package does not
  ## have. See the note on the `integration` parameter.
  ## "laplace" is the default. Its unpenalised native fit carries the ordinary
  ## ML interpretation; AGHQ and loading-ridge qualifications are documented
  ## on the control and logLik methods. "va" and "eva" are OPT-IN research
  ## routes whose objective is an ELBO -- not a marginal likelihood (Design 85
  ## s10) -- with no calibrated uncertainty. Offering a value here does NOT
  ## advertise it: admission to any user-facing claim is Design 85 s11 Gate 3's
  ## to grant, not this argument's.
  integration = c("laplace", "va"),
  ## VA-route knobs. Both were previously UNREACHABLE: the route hard-wired the
  ## tier and the engine's H default, so a caller could select `integration =
  ## "va"` and then not choose how it evaluates. Exposing them changes no
  ## default -- `"auto"` selects GH for every scalar family/link cell, and H=7
  ## is the Gate-E-approved quadrature order.
  ##
  ## `va_H` matters more than its obscurity suggests: GH is ~75% of VA fit time
  ## and the quadrature loop is LINEAR in H, so H is a direct throttle on the
  ## dominant cost. Measured 2026-08-05, probit p=20: H = 7 is indistinguishable
  ## from H = 61 at q=2 (paired trace diff -2e-5) AND q=5 (+2.3e-4) while running
  ## 6.66x / 3.43x faster. H = 5 is NOT safe -- it separates at q=5. Evidence:
  ## dev/va-usability/200-H-ladder.R. Gate E promoted H = 7; H = 61 remains a
  ## deliberately selectable diagnostic.
  ##
  ## `va_eval_method` admits only "auto"/"jj"/"gh" -- the internal "ac"/"ac2"
  ## tiers stay internal. `auto` now selects GH everywhere; explicit JJ remains
  ## available only for pure binomial-logit comparisons.
  ## `jj` is asymptotically biased on the loading scale (plim ~0.53); `gh`
  ## converges. See ?gllvmTMBcontrol's `integration` note on what VA does and
  ## does not certify.
  va_H = 7L,
  va_eval_method = c("auto", "jj", "gh"),
  aghq = FALSE,
  aghq_iter_cap = 1L,
  aghq_n_adapt = 400L,
  aghq_ridge = 2,
  ## The adaptation loop reads all six of these. They were previously absent
  ## from this signature, so `...` swallowed them with an "ignored" warning and
  ## the engine quietly used its own fallbacks -- a caller who set one had a
  ## misconfigured fit that looked configured. These defaults MUST stay equal to
  ## the `%||%` fallbacks in the loop (R/fit-multi.R:5242-5263).
  aghq_continuation = TRUE,
  aghq_shift_tol = 1e-4,
  aghq_grad_tol = 1e-4,
  ## RELATIVE gradient tolerance, and why it exists (#874).
  ##
  ## `aghq_grad_tol` is ABSOLUTE, and the gradient of a log-likelihood summed over
  ## n x p observations grows with the data. Measured, binomial p=6 q=2: the
  ## max |grad| the loop stops at runs 1.39e-4 -> 2.68e-4 -> 6.72e-4 for
  ## n = 100 -> 400 -> 1600 (step ratios 1.93 and 2.51 against an n-ratio of 4).
  ## Against a fixed 1e-4 that made convergence UNREACHABLE at scale: 0% of fits
  ## converged at n = 400 and n = 1600, in gaussian, poisson AND binomial -- i.e.
  ## in exactly the large-n regime AGHQ is for. Gaussian makes it sharpest: AGHQ
  ## returns the Laplace optimum BIT-FOR-BIT (par_shift = 0), Laplace certifies
  ## that point converged, and AGHQ did not.
  ##
  ## The test is an OR -- absolute OR relative, relative being
  ## max|grad| / max(1, |F|). Keeping the absolute leg means nothing that
  ## converged before stops converging; the relative leg only ever ADDS
  ## convergent cases. Set `aghq_grad_tol_rel = 0` for the old absolute-only rule.
  aghq_grad_tol_rel = 1e-6,
  ## READ at R/fit-multi.R but never PRODUCED here, so `control$aghq_multistart`
  ## was always NULL and the documented off-switch was unreachable -- `...` swallowed
  ## it with an "ignored" warning (#871). Same defect class as the six AGHQ fields
  ## noted above and as #844's dead k-ladder. Now load-bearing: it is the opt-out
  ## for the two-start AGHQ search (#843).
  aghq_multistart = TRUE,
  aghq_f_tol = 1e-9,
  aghq_escalate_patience = 3L,
  aghq_rho_min = 1 / 64,
  ## Warn when the fitted loading scale is implausible. Default TRUE: the failure is
  ## common (98-99% of fits at large loadings) and otherwise SILENT. Set FALSE to
  ## suppress; the check itself is always available via `gllvmTMB_diagnose()`.
  warn_runaway = TRUE,
  laplace_warn_thresh = 2,
  laplace_auto_refit = TRUE,
  allow_nongaussian_reml = FALSE,
  loading_ridge = NULL,
  fixed_effect_priors = NULL,
  kernel_psi_sd_prior = NULL,
  optimizer_passes = 1L,
  svd_start = TRUE,
  va_polish = TRUE,
  priors = NULL,
  ## Appended after every pre-existing argument so that adding it does not
  ## shift the position of any argument a caller may pass positionally.
  julia_bridge = FALSE,
  gaussian_hessian = TRUE,
  ...,
  ## Not a setting. R matches `opt =` to several arguments and stops before
  ## the body runs, so the misspelling of `optArgs` gets its own name after
  ## the dots, where it can be refused with a useful message (#1954).
  opt
) {
  if (!missing(opt)) {
    cli::cli_abort(c(
      "{.arg opt} is not a setting of {.fn gllvmTMBcontrol}.",
      "i" = "Pass native optimiser settings through {.arg optArgs}, and choose the solver with {.arg optimizer} ({.val nlminb} or {.val optim}).",
      ">" = "For example: {.code gllvmTMBcontrol(optArgs = list(control = list(iter.max = 200, eval.max = 250)))}."
    ), class = "gllvmTMB_control_opt_typo")
  }
  ## Did the CALLER name `aghq_ridge`, or is this the package default? The
  ## distinction is load-bearing and must be captured before any other
  ## statement can touch the promise.
  ##
  ## The ridge was authored inside the AGHQ branch, so `Laplace + ridge` -- the
  ## fair control for every claim that credits the QUADRATURE rather than the
  ## PENALTY -- was unreachable. That coupling is a packaging accident, not a
  ## property of the method: the ridge is a prior on the loadings and has no
  ## dependence on the quadrature whatsoever. Unbundling it makes the control
  ## runnable.
  ##
  ## But `aghq_ridge` DEFAULTS to 2, so applying the default on the Laplace
  ## path would silently penalise every existing fit in the package -- a change
  ## to every user's numbers that touches no export and that `R CMD check`
  ## cannot see. So the Laplace-path ridge is opt-in ONLY: it fires when the
  ## caller names `aghq_ridge` and never from the default.
  aghq_ridge_explicit <- !missing(aghq_ridge)
  ## Recorded so engine = "julia" can refuse an explicit start/restart
  ## request it would otherwise ignore (#1331 review).
  n_init_explicit <- !missing(n_init)
  svd_start_explicit <- !missing(svd_start)
  optimizer_explicit <- !missing(optimizer)
  loading_ridge_explicit <- !missing(loading_ridge) && !is.null(loading_ridge)
  if (isTRUE(aghq_ridge_explicit) && isTRUE(loading_ridge_explicit)) {
    cli::cli_abort(c(
      "Supply only one loading-ridge argument.",
      "x" = "Both {.arg aghq_ridge} and its integration-neutral alias {.arg loading_ridge} were supplied.",
      ">" = "Use {.arg loading_ridge} for new Laplace code, or retain {.arg aghq_ridge} for compatibility."
    ), class = "gllvmTMB_loading_ridge_alias_conflict")
  }
  if (isTRUE(loading_ridge_explicit)) {
    aghq_ridge <- loading_ridge
    aghq_ridge_explicit <- TRUE
  }
  aghq_explicit <- !missing(aghq)
  aghq_multistart_explicit <- !missing(aghq_multistart)
  spde_mode <- match.arg(spde_mode)
  optimizer <- match.arg(optimizer)
  if (!is.numeric(optimizer_passes) || length(optimizer_passes) != 1L ||
      is.na(optimizer_passes) || !is.finite(optimizer_passes) ||
      optimizer_passes != as.integer(optimizer_passes) || optimizer_passes < 1L) {
    cli::cli_abort(c(
      "{.arg optimizer_passes} must be one or more whole-number passes.",
      ">" = "Use {.code optimizer_passes = 1L} for the historical single pass."
    ))
  }
  init_strategy <- match.arg(init_strategy)
  start_method <- .gllvmTMB_normalize_start_method(start_method)
  integration <- match.arg(integration)
  va_eval_method <- match.arg(va_eval_method)
  if (!is.logical(va_polish) || length(va_polish) != 1L || is.na(va_polish)) {
    cli::cli_abort("{.arg va_polish} must be one non-missing logical value.")
  }
  if (identical(integration, "va")) {
    ## Validate method-native arguments at construction, before the VA route
    ## can assemble an objective. The route repeats this check for hand-built
    ## or older saved controls.
    .va_route_optimizer_spec(list(
      optimizer = optimizer, optimizer_explicit = optimizer_explicit,
      optArgs = optArgs, va_polish = va_polish
    ))
  }
  ## isTRUE() treats 1 as off. Coerce 1/0 first so a numeric on-switch reaches
  ## the later auto-ridge check as a real logical (#1426).
  aghq_continuation <- .gllvmTMB_as_flag(aghq_continuation, "aghq_continuation")
  aghq_multistart <- .gllvmTMB_as_flag(aghq_multistart, "aghq_multistart")
  warn_runaway <- .gllvmTMB_as_flag(warn_runaway, "warn_runaway")
  laplace_auto_refit <- .gllvmTMB_as_flag(laplace_auto_refit, "laplace_auto_refit")
  if (!isFALSE(laplace_warn_thresh) &&
      (!is.numeric(laplace_warn_thresh) || length(laplace_warn_thresh) != 1L ||
       is.na(laplace_warn_thresh) || laplace_warn_thresh < 0)) {
    cli::cli_abort(c(
      "{.arg laplace_warn_thresh} must be one non-negative number, or {.code FALSE}.",
      ">" = "Use {.code laplace_warn_thresh = 2} (the default), or {.code FALSE} to skip the fit-time audit."
    ))
  }
  allow_nongaussian_reml <- .gllvmTMB_as_flag(
    allow_nongaussian_reml, "allow_nongaussian_reml"
  )
  julia_bridge <- .gllvmTMB_as_flag(julia_bridge, "julia_bridge")
  gaussian_hessian <- .gllvmTMB_as_flag(gaussian_hessian, "gaussian_hessian")
  aghq_iter_cap <- .gllvmTMB_as_count(aghq_iter_cap, "aghq_iter_cap")
  aghq_n_adapt <- .gllvmTMB_as_count(aghq_n_adapt, "aghq_n_adapt")
  aghq_escalate_patience <- .gllvmTMB_as_count(
    aghq_escalate_patience, "aghq_escalate_patience"
  )
  aghq_shift_tol <- .gllvmTMB_as_tol(aghq_shift_tol, "aghq_shift_tol")
  aghq_grad_tol <- .gllvmTMB_as_tol(aghq_grad_tol, "aghq_grad_tol")
  aghq_f_tol <- .gllvmTMB_as_tol(aghq_f_tol, "aghq_f_tol")
  aghq_grad_tol_rel <- .gllvmTMB_as_tol(
    aghq_grad_tol_rel, "aghq_grad_tol_rel",
    allow_zero = TRUE
  )
  aghq_rho_min <- .gllvmTMB_as_tol(aghq_rho_min, "aghq_rho_min", upper = 1)
  ## Validate here rather than deep in the engine, so a typo fails at the call
  ## the user wrote. The odd-only rule is the GH rule's own contract: an odd
  ## order keeps a node at the variational mean, where the integrand's mass is.
  if (!is.numeric(va_H) || length(va_H) != 1L || is.na(va_H) ||
      va_H != as.integer(va_H) || va_H < 3L || as.integer(va_H) %% 2L == 0L) {
    cli::cli_abort(c(
      "{.arg va_H} must be a single odd integer >= 3.",
      "x" = "Got {.val {va_H}}.",
      "i" = "H is the Gauss-Hermite quadrature order for {.code integration = \"va\"}.
             It has no effect on the Laplace route.",
      ">" = "H = 7 matched the high-order H = 61 diagnostic at q = 2 and q = 5,
             while running 3.4-6.7x faster."
    ))
  }
  aghq <- .gllvmTMB_normalize_aghq(aghq)
  aghq_ridge <- .gllvmTMB_normalize_aghq_ridge(aghq_ridge)
  if (identical(aghq_ridge, "auto")) {
    if (isTRUE(aghq_explicit) && isFALSE(aghq)) {
      cli::cli_abort(c(
        "{.code aghq_ridge = \"auto\"} cannot be combined with an explicit {.code aghq = FALSE}.",
        "i" = "The scale yardstick is an unpenalised multi-start AGHQ pilot, never a plain Laplace fit.",
        ">" = "Omit {.arg aghq} to use the fixed 9-node rule evaluated for this scope, or set {.code aghq = 9}."
      ))
    }
    if (isTRUE(aghq_explicit) && !identical(aghq, 9L)) {
      cli::cli_warn(c(
        "{.code aghq_ridge = \"auto\"} uses the fixed {.code aghq = 9} final estimator evaluated for this scope.",
        "i" = "The requested {.arg aghq} setting has been replaced by 9 nodes."
      ))
    }
    if (isTRUE(aghq_multistart_explicit) && !isTRUE(aghq_multistart)) {
      cli::cli_warn(c(
        "{.code aghq_ridge = \"auto\"} uses multi-start AGHQ for both the pilot and final fit.",
        "i" = "The requested {.code aghq_multistart = FALSE} setting has been replaced by {.code TRUE}."
      ))
    }
    aghq <- 9L
    aghq_multistart <- TRUE
  }
  ## AGHQ and the variational routes are alternative evaluations of the SAME
  ## latent integral, not layers. Requesting both is incoherent, and silently
  ## letting one win would hand back a fit that is not the one asked for.
  if (!identical(integration, "laplace") && !isFALSE(aghq)) {
    cli::cli_abort(c(
      "{.arg integration} = {.val {integration}} cannot be combined with {.arg aghq}.",
      "i" = "AGHQ and the variational routes are alternative evaluations of the same latent integral, not layers.",
      ">" = "Set {.code aghq = FALSE}, or use {.code integration = \"laplace\"}."
    ))
  }
  if (optimizer_passes > 1L &&
      (!identical(integration, "laplace") || !isFALSE(aghq))) {
    cli::cli_abort(c(
      "{.arg optimizer_passes} greater than one requires native Laplace optimisation with {.code aghq = FALSE}.",
      "i" = "Variational and adaptive-quadrature routes use their own optimisation loops.",
      ">" = "Use {.code optimizer_passes = 1L}, or fit the native Laplace route."
    ))
  }
  if (!is.logical(se) || length(se) != 1L || is.na(se)) {
    cli::cli_abort(c(
      "{.arg se} must be a single {.code TRUE} or {.code FALSE} value.",
      ">" = "Pass {.code se = TRUE} or {.code se = FALSE} to {.fn gllvmTMBcontrol}."
    ))
  }
  if (!is.numeric(n_init) || length(n_init) != 1L || is.na(n_init) ||
      !is.finite(n_init)) {
    cli::cli_abort(c(
      "{.arg n_init} must be one finite whole number of random starts.",
      ">" = "Use {.code n_init = 1L} for a single start, or a positive integer such as {.code 5L}."
    ))
  }
  if (!is.logical(svd_start) || length(svd_start) != 1L || is.na(svd_start)) {
    cli::cli_abort(c(
      "{.arg svd_start} must be {.code TRUE} or {.code FALSE}.",
      ">" = "Use {.code svd_start = FALSE} to fit from the default start only."
    ))
  }
  if (n_init < 1L || n_init != as.integer(n_init)) {
    cli::cli_abort(c(
      "{.arg n_init} must be an integer greater than or equal to 1.",
      ">" = "Fractional values such as {.code 5.5} are not accepted."
    ))
  }
  if (!is.numeric(init_jitter) || length(init_jitter) != 1L ||
      is.na(init_jitter) || !is.finite(init_jitter) || init_jitter < 0) {
    cli::cli_abort(c(
      "{.arg init_jitter} must be one finite non-negative number.",
      ">" = "Use {.code init_jitter = 0} to disable jitter between restarts."
    ))
  }
  if (isTRUE(list(...)[["REML"]])) {
    cli::cli_abort(c(
      "{.arg REML} is not an argument of {.fn gllvmTMBcontrol}.",
      ">" = "Pass it to {.fn gllvmTMB} directly: {.code gllvmTMB(..., REML = TRUE)}."
    ), class = "gllvmTMB_control_reml")
  }
  if (...length() > 0L) {
    cli::cli_warn(
      "Extra arguments to {.fun gllvmTMBcontrol} are ignored in this version."
    )
  }
  control <- list(
    d_B = d_B,
    d_W = d_W,
    spde_mode = spde_mode,
    integration = integration,
    va_H = as.integer(va_H),
    va_eval_method = va_eval_method,
    n_init = as.integer(n_init),
    n_init_explicit = n_init_explicit,
    svd_start = svd_start,
    svd_start_explicit = svd_start_explicit,
    optimizer = optimizer,
    optimizer_explicit = optimizer_explicit,
    optArgs = optArgs,
    va_polish = va_polish,
    optimizer_passes = as.integer(optimizer_passes),
    init_jitter = init_jitter,
    init_strategy = init_strategy,
    start_method = start_method,
    start_from = start_from,
    se = se,
    verbose = verbose,
    aghq = aghq,
    aghq_explicit = aghq_explicit,
    aghq_iter_cap = aghq_iter_cap,
    aghq_n_adapt = aghq_n_adapt,
    aghq_ridge = aghq_ridge,
    aghq_ridge_explicit = aghq_ridge_explicit,
    loading_ridge = if (isTRUE(loading_ridge_explicit)) aghq_ridge else NULL,
    loading_ridge_explicit = loading_ridge_explicit,
    fixed_effect_priors = fixed_effect_priors,
    kernel_psi_sd_prior = kernel_psi_sd_prior,
    aghq_continuation = aghq_continuation,
    aghq_shift_tol = aghq_shift_tol,
    aghq_grad_tol = aghq_grad_tol,
    aghq_grad_tol_rel = aghq_grad_tol_rel,
    aghq_multistart = aghq_multistart,
    aghq_f_tol = aghq_f_tol,
    aghq_escalate_patience = aghq_escalate_patience,
    aghq_rho_min = aghq_rho_min,
    warn_runaway = warn_runaway,
    laplace_warn_thresh = laplace_warn_thresh,
    laplace_auto_refit = laplace_auto_refit,
    allow_nongaussian_reml = allow_nongaussian_reml,
    julia_bridge = julia_bridge,
    gaussian_hessian = gaussian_hessian
  )
  if (!is.null(priors)) {
    control$prior_table <- priors
    control$prior_table_resolved <- NULL
  }
  control
}

.gllvmTMB_resolve_unit_alias <- function(unit, site) {
  if (is.null(site)) return(unit)
  if (!is.null(unit)) {
    cli::cli_abort("Pass either {.arg unit} or {.arg site}, not both. {.arg site} is the deprecated alias.")
  }
  cli::cli_inform(
    c(
      "!" = "{.arg site = ...} is a deprecated alias; use {.arg unit = ...} instead.",
      "i" = "{.code gllvmTMB(unit = {.val {site}}, ...)}",
      ">" = "Internally, both names map to the same between-unit grouping factor."
    ),
    .frequency = "once",
    .frequency_id = "gllvmTMB-site-deprecation"
  )
  site
}

## Rows of the data the user supplied that are exact copies of an earlier row:
## the same value in every column, and the same weights. Returns their row
## numbers. `response` names the response columns; wide `traits()` input passes
## its trait columns, and the rows compared are then the wide rows.
##
## Ordinary replicated data must come back empty. Replicates share a unit and a
## trait and can share a response value by chance (counts, binary responses,
## rounded measurements). Two rules keep them out. A column that tells two rows
## apart (a visit or sample number, say) means they are not copies, whether or
## not the model uses it. And copies are reported only when they are the only
## repeats in the data: if any unit and trait, with the same predictor values,
## holds two different response values, the data are replicated by design and
## nothing is reported. Rows with a missing response are left out (wide rows
## with every trait missing).
##
## Nothing is reported where the rows cannot be compared in full: a matrix or
## list column, weights that are not one value (or one row) per row of the
## data, a `known_V`, which gives each row its own sampling variance, or a mesh
## whose coordinates are not columns of the data.
##
## The formula can also use vectors that are not columns of the data (trial
## counts, an offset or a predictor in the workspace). Those with one value per
## row are compared like the columns the model does not use.
##
## Cost: the rows are grouped one column at a time and only rows that still
## have a partner go on to the next column, so data without repeats are done
## after the unit and trait columns.
.gllvmTMB_exact_copy_rows <- function(formula, data, trait, unit,
                                      unit_obs = NULL, cluster = NULL,
                                      weights = NULL, known_V = NULL,
                                      response = NULL, mesh = NULL) {
  if (!inherits(formula, "formula") || length(formula) < 3L ||
      !is.data.frame(data) || nrow(data) < 2L || !is.null(known_V)) {
    return(integer(0))
  }
  if (is.list(mesh) && !all(mesh$xy_cols %in% names(data))) {
    return(integer(0))
  }
  n <- nrow(data)
  wide <- !is.null(response)
  outside <- lapply(
    setdiff(all.vars(formula), names(data)), get0,
    envir = environment(formula) %||% globalenv()
  )
  outside <- outside[vapply(outside, NROW, integer(1L)) == n]
  response <- intersect(c(response, all.vars(formula[[2L]])), names(data))
  groupings <- intersect(c(unit, trait, unit_obs, cluster), names(data))
  key <- setdiff(
    c(groupings, intersect(names(data), all.vars(formula))), response
  )
  if (!length(response) || !length(key)) return(integer(0))
  weight_columns <- if (is.null(weights)) {
    list()
  } else if (is.numeric(weights) && is.null(dim(weights)) && length(weights) == n) {
    list(weights)
  } else if (is.numeric(weights) && is.matrix(weights) && nrow(weights) == n) {
    lapply(seq_len(ncol(weights)), function(j) weights[, j])
  } else {
    return(integer(0))
  }
  ## Split the groups `id` of `rows` by one more column. Values are matched as
  ## they are, not as text. A group is numbered by its first member, so `id`
  ## must not exceed `length(rows)`; `with_partner()` renumbers after it drops
  ## rows.
  split_by <- function(id, x, rows) {
    if (!is.atomic(x) || !is.null(dim(x)) || length(x) != n) {
      stop("column cannot be compared row by row")
    }
    x <- if (is.factor(x)) as.integer(x)[rows] else x[rows]
    both <- as.numeric(id) + (match(x, x) - 1) * length(rows)
    match(both, both)
  }
  tryCatch({
    seen <- !is.na(data[response])
    rows <- unname(which(
      if (wide) rowSums(seen) > 0L else rowSums(seen) == ncol(seen)
    ))
    id <- rep.int(1L, length(rows))
    with_partner <- function() {
      keep <- duplicated(id) | duplicated(id, fromLast = TRUE)
      rows <<- rows[keep]
      id <<- match(id[keep], id[keep])
      length(rows) > 0L
    }
    ## Rows that share unit, trait and predictors with another row.
    for (column in key) {
      id <- split_by(id, data[[column]], rows)
      if (!with_partner()) return(integer(0))
    }
    ## Two such rows with different responses: replicated data.
    for (column in response) {
      split <- split_by(id, data[[column]], rows)
      if (!identical(split, id)) return(integer(0))
    }
    ## The remaining rows agree in the model's columns. Copies also agree in
    ## every other column and in the weights.
    others <- c(
      unname(as.list(data)[setdiff(names(data), c(key, response))]),
      outside,
      weight_columns
    )
    for (x in others) {
      id <- split_by(id, x, rows)
      if (!with_partner()) return(integer(0))
    }
    rows[duplicated(id)]
  }, error = function(e) integer(0))
}

## The `state` of the call that is refitting the same data (see
## `.gllvmTMB_copy_warning_once()`), or NULL for a single fit.
.gllvmTMB_copy_check <- new.env(parent = emptyenv())

.gllvmTMB_warn_exact_copy_rows <- function(formula, data, trait, unit,
                                           unit_obs = NULL, cluster = NULL,
                                           weights = NULL, known_V = NULL,
                                           response = NULL, mesh = NULL) {
  ## One warning for each call the user makes: once a fit of a sweep has
  ## warned, the later fits of the same data skip the check, as do refits of a
  ## fit that has already been checked.
  state <- .gllvmTMB_copy_check$state
  if (isTRUE(state$seen)) return(invisible(NULL))
  rows <- .gllvmTMB_exact_copy_rows(
    formula, data, trait, unit, unit_obs, cluster,
    weights = weights, known_V = known_V, response = response, mesh = mesh
  )
  if (!length(rows)) return(invisible(NULL))
  if (!is.null(state)) state$seen <- TRUE
  n <- length(rows)
  shown <- utils::head(rows, 5L)
  ## Plain text, so that cli does not read the row numbers as a quantity.
  what <- if (n == 1L) {
    "1 row of {.arg data} is an exact copy"
  } else {
    paste(n, "rows of {.arg data} are exact copies")
  }
  where <- paste0(
    if (n == 1L) "Row " else "Rows ",
    paste(shown, collapse = ", "),
    if (n > length(shown)) paste0(" and ", n - length(shown), " more") else ""
  )
  cli::cli_warn(c(
    paste0(
      what, " of another row: the same value in every column",
      if (is.null(weights)) "" else ", and the same {.arg weights}", "."
    ),
    "i" = "Each copy is fitted as a separate observation, so a row entered twice counts twice.",
    "i" = paste0(where, "."),
    ">" = "Remove the copies if rows were entered twice. If they are separate measurements that happen to agree, keep them and ignore this warning."
  ), class = "gllvmTMB_exact_copy_rows")
  invisible(NULL)
}

## Evaluate `expr`, a call that fits the same data again (one rank of a sweep,
## one candidate of a selection). After the first warning about exact copies
## of rows, the later fits skip the check, so the user gets at most one
## warning. `state` is an environment made once for the whole sweep. A sweep
## inside another sweep shares the outer state.
.gllvmTMB_copy_warning_once <- function(expr, state) {
  outer <- .gllvmTMB_copy_check$state
  .gllvmTMB_copy_check$state <-
    if (isTRUE(state$seen) || is.null(outer)) state else outer
  on.exit(.gllvmTMB_copy_check$state <- outer, add = TRUE)
  expr
}

## Evaluate `expr`, a refit of data that have already been checked (a fit the
## user holds, a fold of it, or the stacked form of wide data): no check and
## no warning.
.gllvmTMB_no_copy_warning <- function(expr) {
  .gllvmTMB_copy_warning_once(
    expr, list2env(list(seen = TRUE), parent = emptyenv())
  )
}

## Catch covariance keywords or family objects passed as positional arguments
## after the formula (common tutorial mistake). Without this, a family object
## lands in {.arg unit_obs} and {.code unit_obs %in% names(data)} coerces a
## length-12 logical vector (#1906). Names the arguments that are wrong.
.gllvmTMB_check_top_level_call_slots <- function(data, trait, unit, unit_obs, cluster) {
  is_name <- function(x) is.character(x) && length(x) == 1L && !is.na(x)
  bad <- c(
    trait = !is_name(trait),
    unit = !is.null(unit) && !is_name(unit),
    unit_obs = !is.null(unit_obs) && !is_name(unit_obs),
    cluster = !is.null(cluster) && !is_name(cluster)
  )
  bad <- names(bad)[bad]
  bad_data <- !is.data.frame(data)
  if (!bad_data && length(bad) == 0L) {
    return(invisible(NULL))
  }
  problems <- c(
    if (bad_data) "{.arg data} must be a {.cls data.frame}.",
    sprintf("{.arg %s} must be a single column name.", bad)
  )
  cli::cli_abort(c(
    problems[[1L]],
    stats::setNames(problems[-1L], rep("x", length(problems) - 1L)),
    "i" = "Covariance keywords such as {.code indep()}, {.code latent()} and {.code dep()} belong inside {.arg formula}, and {.arg data} and {.arg family} are safest as named arguments.",
    "i" = "Expected call shape: {.code gllvmTMB(value ~ 0 + trait + latent(0 + trait | unit, d = K), data = df, unit = \"unit\", family = gaussian())}.",
    ">" = "Move any positional terms after the formula onto the right-hand side of {.arg formula}."
  ), class = "gllvmTMB_misplaced_covstruct")
}

## #1196 staged-rollout resolver for `unit` (2026-09-02 full-suite
## follow-up). `unit` has no default -- every caller must name the column
## that identifies the sampling unit -- but a hard abort here would break
## every existing call site (across `gllvmTMB()` and, discovered later,
## `suggest_lambda_constraint()`/`suggest_lambda_constraints()` and
## `ridge_path()`) that omits `unit=` and relies on the historical
## implicit "site" default (D-88 -- a mechanical rewrite would bleed into
## files other lanes own). So for one release the implicit default still
## resolves when `data` has a literal "site" column, with a one-time
## deprecation warning shared across all four entry points (one
## `getOption()` key); the abort fires only when that fallback column
## does not exist. A future release will require explicit `unit` (NEWS).
##
## Returns the resolved `unit` string, or aborts naming `{.arg unit}`.
.gllvmTMB_resolve_unit_staged <- function(unit, data) {
  if (!is.null(unit)) {
    return(unit)
  }
  if ("site" %in% names(data)) {
    ## `cli::cli_warn(.frequency = "once")`'s internal throttle is not
    ## resettable from tests (see R/normalise-level.R for the same
    ## finding); an `getOption()`-cached one-shot, resettable via
    ## `withr::local_options()`, mirrors that established pattern.
    if (!isTRUE(getOption("gllvmTMB.warned_unit_implicit_site"))) {
      cli::cli_warn(
        c(
          "!" = "Relying on the implicit {.code unit = \"site\"} default is deprecated.",
          "i" = "Pass {.arg unit = \"site\"} explicitly; the implicit fallback still applies for now but will be removed in a future release."
        ),
        class = "lifecycle_warning_deprecated"
      )
      options(gllvmTMB.warned_unit_implicit_site = TRUE)
    }
    return("site")
  }
  cli::cli_abort(c(
    "{.arg unit = ...} is required.",
    ">" = "Pass the name of the column that identifies the sampling unit (site, individual, paper, ...)."
  ))
}


## `aghq` accepts FALSE (Laplace, the current default), "auto" (let the package
## decide), or a positive integer node count. Anything else is a user error and is
## caught here rather than surfacing as a template failure deep inside a fit.
##
## The DEFAULT IS DELIBERATELY `FALSE`, not "auto": the maintainer's decision of
## 2026-07-28 is that AGHQ ships opt-in and Laplace stays the default until the
## head-to-head evidence decides, because flipping it would change every existing
## user's numbers while touching no export and so would be invisible to R CMD check.
## See docs/dev-log/decisions.md. When that evidence lands, this one word is the flip.
.gllvmTMB_as_flag <- function(x, arg) {
  if (is.logical(x) && length(x) == 1L && !is.na(x)) {
    return(x)
  }
  if (is.numeric(x) && length(x) == 1L && is.finite(x) && x %in% c(0, 1)) {
    return(as.logical(x))
  }
  cli::cli_abort(c(
    "{.arg {arg}} must be {.code TRUE}, {.code FALSE}, {.code 1}, or {.code 0}.",
    "x" = "Got {.val {x}}.",
    ">" = "Pass {.code TRUE} or {.code FALSE} (or {.code 1} / {.code 0}) to {.fn gllvmTMBcontrol}."
  ))
}

.gllvmTMB_as_count <- function(x, arg) {
  if (is.numeric(x) && length(x) == 1L && is.finite(x) &&
      x == as.integer(x) && x >= 1) {
    return(as.integer(x))
  }
  cli::cli_abort(c(
    "{.arg {arg}} must be a single positive whole number.",
    "x" = "Got {.val {x}}.",
    ">" = "Pass a whole number of at least 1, e.g. {.code {arg} = 1}."
  ))
}

.gllvmTMB_as_tol <- function(x, arg, allow_zero = FALSE, upper = Inf) {
  lower_ok <- if (isTRUE(allow_zero)) {
    is.numeric(x) && length(x) == 1L && is.finite(x) && x >= 0
  } else {
    is.numeric(x) && length(x) == 1L && is.finite(x) && x > 0
  }
  if (lower_ok && x <= upper) {
    return(as.numeric(x))
  }
  kind <- if (isTRUE(allow_zero)) "non-negative" else "positive"
  ceiling <- if (is.finite(upper)) {
    paste0(" and at most ", upper)
  } else {
    ""
  }
  cli::cli_abort(c(
    "{.arg {arg}} must be a single finite {kind} number{ceiling}.",
    "x" = "Got {.val {x}}.",
    ">" = "Pass a finite {kind} number{ceiling} to {.fn gllvmTMBcontrol}."
  ))
}

.gllvmTMB_normalize_aghq <- function(aghq) {
  if (is.null(aghq) || isFALSE(aghq)) return(FALSE)
  if (is.character(aghq) && length(aghq) == 1L && identical(aghq, "auto")) return("auto")
  if (isTRUE(aghq)) return("auto")
  if (is.numeric(aghq) && length(aghq) == 1L && is.finite(aghq) &&
      aghq >= 1 && aghq == as.integer(aghq)) {
    return(as.integer(aghq))
  }
  cli::cli_abort(c(
    "{.arg aghq} must be {.code FALSE}, {.val auto}, or a single positive integer.",
    "i" = "{.code aghq = FALSE} uses the Laplace approximation (the current default).",
    "i" = "{.code aghq = \"auto\"} lets the package choose the node count.",
    ">" = "Pass {.code aghq = 9} for a fixed 9-node rule per latent dimension, or omit {.arg aghq} for the default."
  ))
}

## Refuse a `missing =` value that is not a list, such as the bare string
## "include", before `missing$response` fails on it (#1912).
.gllvmTMB_assert_miss_control <- function(missing) {
  if (is.list(missing)) {
    return(invisible(missing))
  }
  hint <- if (identical(missing, "drop") || identical(missing, "include")) {
    "Use {.code missing = miss_control(response = {.val {missing}})} rather than {.code missing = {.val {missing}}}."
  } else {
    "For example, {.code missing = miss_control(response = \"include\")}."
  }
  cli::cli_abort(c(
    "{.arg missing} must be the output of {.fn miss_control}.",
    ">" = hint
  ))
}

#' Missing-data control for [gllvmTMB()]
#'
#' Configures how [gllvmTMB()] treats missing **responses** and missing
#' **predictors**. Pass the result to the `missing =` argument of
#' [gllvmTMB()].
#'
#' @param response How to treat rows whose response value is `NA`.
#'   `"drop"` (default) omits each missing response *cell* before the
#'   likelihood is built. In long format one row is one `(unit, trait)` cell,
#'   and the wide `traits()` route drops the same cells, so a unit keeps every
#'   trait it does have -- this is cell-wise omission, not case-wise deletion.
#'   `"include"`
#'   keeps those rows, builds an observed-response mask (`is_y_observed`), and
#'   contributes nothing to the likelihood for the masked rows -- the
#'   frequentist observed-data likelihood. For the supported routes, the
#'   observed-response likelihood contribution matches the corresponding
#'   observed rows, while cell identity is preserved for [predict_missing()].
#' @param predictor How to treat missing **predictors** (covariates).
#'   `"fail"` (the default): a missing value in the fixed-effect design matrix
#'   is an error, exactly as today. `"model"` treats a missing predictor
#'   declared with `mi(x)` as a latent variable integrated out by the Laplace
#'   approximation, with its covariate model supplied via the `impute =`
#'   argument of [gllvmTMB()]. The current routes fit one modelled predictor
#'   at a time: Gaussian fixed-effect, grouped-intercept, or phylogenetic-
#'   intercept covariate models, plus fixed-effect binary, ordered, and
#'   unordered discrete predictors.
#' @param engine The estimation engine. The supported value is `"laplace"`
#'   (TMB Laplace
#'   approximation). `"em"` (the Gaussian-only EM special case) and `"profile"`
#'   are **reserved names, not yet supported**.
#'
#' @details
#' There is deliberately **no** `estimator` argument in `miss_control()`:
#' estimator choice belongs to [gllvmTMB()]. The default `gllvmTMB()` fit uses
#' ML; `gllvmTMB(REML = TRUE)` is a Gaussian-only pilot. It combines with either
#' missing-response policy -- including `miss_control(response = "include")`,
#' where the restricted likelihood is formed over the observed rows -- but not
#' yet with `mi()` predictor models. There
#' is **no** MI ("multiple imputation") engine here; multiple imputation is a
#' separate workflow.
#'
#' Under the default `miss_control(response = "drop", predictor = "fail",
#' engine = "laplace")` the missing-data layer is an exact no-op: a complete-
#' data fit is byte-identical to a fit built before this layer existed.
#'
#' @return A named list with elements `response`, `predictor`, and `engine`.
#'
#' @seealso [gllvmTMB()] for the `missing =` argument; [gllvmTMBcontrol()] for
#'   optimiser / initialisation control.
#'
#' @export
#' @examples
#' miss_control()                          # defaults: drop / fail / laplace
#' miss_control(response = "include")      # keep missing-response rows (masked)
miss_control <- function(
  response = c("drop", "include"),
  predictor = c("fail", "model"),
  engine = "laplace"
) {
  ## `estimator` is NOT a public v1 argument (design 59 sec.4 / sec.10). Catch
  ## it explicitly via a named check so a user passing it gets a clear error
  ## instead of a silent no-op (the formals above do not include it, but a
  ## caller could still write miss_control(estimator = "REML")).
  call_args <- names(match.call())[-1L]
  if ("estimator" %in% call_args) {
    cli::cli_abort(c(
      "{.arg estimator} is not a {.fn miss_control} argument.",
      "i" = "Use {.code gllvmTMB(REML = TRUE)} for the narrow Gaussian-only REML pilot.",
      "i" = "Remove {.arg estimator} from the {.fn miss_control} call."
    ))
  }

  response <- match.arg(response)
  predictor <- match.arg(predictor)

  ## predictor = "model" engages the mi() latent-covariate grammar (Phase 2a:
  ## one continuous Gaussian missing predictor with a fixed-effect covariate
  ## model). predictor = "fail" (default) keeps the historical hard stop on
  ## missing predictors.

  ## v1 engine surface is "laplace" only. "em"/"profile" are reserved names.
  if (!identical(engine, "laplace")) {
    if (engine %in% c("em", "profile")) {
      cli::cli_abort(c(
        "{.code engine = {.val {engine}}} is a reserved name, not yet supported.",
        ">" = "Omit {.arg engine} or pass {.code engine = \"laplace\"} (the only supported value)."
      ))
    }
    cli::cli_abort(c(
      "Unknown {.arg engine}: {.val {engine}}.",
      ">" = "Omit {.arg engine} or pass {.code engine = \"laplace\"} ({.val em} / {.val profile} are reserved names)."
    ))
  }

  list(
    response = response,
    predictor = predictor,
    engine = engine
  )
}

.gllvmTMB_normalize_start_method <- function(start_method) {
  if (is.null(start_method)) {
    return(list(method = NULL, jitter.sd = 0))
  }
  if (is.character(start_method) && length(start_method) == 1L) {
    start_method <- list(method = start_method)
  }
  if (!is.list(start_method)) {
    cli::cli_abort(c(
      "{.arg start_method} must be a list.",
      ">" = "Omit {.arg start_method} for the default start, or pass e.g. {.code list(method = \"res\", jitter.sd = 0.2)} for the soft-deprecated residual start."
    ))
  }

  method <- start_method$method
  if (is.null(method) || length(method) == 0L ||
      (length(method) == 1L && is.na(method))) {
    method <- NULL
  } else {
    if (!is.character(method) || length(method) != 1L) {
      cli::cli_abort(c(
        "{.arg start_method$method} must be NULL or the string {.val res}.",
        ">" = "Omit {.arg start_method} for the default start (recommended); {.val res} is the only other accepted value, and it is soft-deprecated."
      ))
    }
    if (!method %in% c("res", "indep")) {
      cli::cli_abort(c(
        "Unknown {.arg start_method$method}: {.val {method}}.",
        ">" = "Pass {.code NULL} (default), {.code \"res\"}, or {.code \"indep\"}."
      ))
    }
    ## `"res"` remains accepted compatibility syntax but warns once per session:
    ## it was measured to be never materially better than the default start and
    ## sometimes much worse, silently. See
    ## `.gllvmTMB_warn_start_method_res_deprecated()` for the evidence.
    if (identical(method, "res")) {
      .gllvmTMB_warn_start_method_res_deprecated()
    }
  }

  jitter.sd <- start_method$jitter.sd %||% 0
  if (!is.numeric(jitter.sd) || length(jitter.sd) != 1L ||
      !is.finite(jitter.sd) || jitter.sd < 0) {
    cli::cli_abort(c(
      "{.arg start_method$jitter.sd} must be one finite non-negative number.",
      ">" = "{.arg jitter.sd} only applies with the soft-deprecated {.code method = \"res\"} start; pass e.g. {.code 0.2}, or {.code 0} for no jitter."
    ))
  }
  list(method = method, jitter.sd = as.numeric(jitter.sd))
}


#' Detect glmmTMB-style covariance-structure terms in a formula
#'
#' Walks the formula RHS and reports covariance-structure function calls. The
#' glmmTMB spatial names `exp`, `gau`, `ar1`, `ou`, `cs`, `toep`, and `us` are
#' reported only when they look like covariance terms with a bar argument, not
#' when they are ordinary fixed-effect transformations such as `exp(x)`.
#'
#' @param formula A formula.
#' @return Character vector of term names found.
#' @keywords internal
#' @noRd
detect_covstruct_terms <- function(formula) {
  rhs <- formula[[length(formula)]]
  found <- character(0)
  supported_covstruct <- c(
    "rr",
    "diag",
    "propto",
    "equalto",
    "spde",
    "phylo_rr",
    "phylo_slope"
  )
  reserved_bar_covstruct <- c("exp", "gau", "ar1", "ou", "cs", "toep", "us")
  has_bar_call <- function(e) {
    if (!is.call(e)) {
      return(FALSE)
    }
    if (identical(e[[1L]], as.name("|"))) {
      return(TRUE)
    }
    any(vapply(as.list(e)[-1L], has_bar_call, logical(1)))
  }
  walk <- function(e) {
    if (is.call(e)) {
      ## Defensive: only treat `e[[1L]]` as a function name when it is a
      ## plain symbol. Namespaced calls (`pkg::fn` / `pkg:::fn`) — which
      ## can appear inside argument expressions like
      ## `vcv = gllvmTMB:::.pedigree_to_A(ped)` (M2.8 animal-keyword
      ## rewrite) — must not crash this walk.
      head <- e[[1L]]
      fn <- if (is.name(head)) as.character(head) else ""
      if (fn %in% supported_covstruct ||
          (fn %in% reserved_bar_covstruct && has_bar_call(e))) {
        found <<- c(found, fn)
      }
      ## Bar syntax `(... | g)`: detected as the parens wrapping a `|`
      ## call. We label it "re_int" regardless of LHS shape — the actual
      ## dispatch and validation happens in parse_re_int_call().
      if (
        fn == "(" &&
          length(e) == 2L &&
          is.call(e[[2L]]) &&
          identical(e[[2L]][[1L]], as.name("|"))
      ) {
        found <<- c(found, "re_int")
      }
      for (i in seq_along(e)[-1L]) {
        walk(e[[i]])
      }
    }
  }
  walk(rhs)
  unique(found)
}
