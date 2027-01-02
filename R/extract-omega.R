## extract_Omega() / extract_phylo_signal() / extract_proportions() /
## extract_residual_split():
## convenience layers on top of extract_Sigma() for the multi-tier PGLLVM
## decomposition.
## See also: extract_residual_split() for separating the per-trait OLRE
## variance sigma^2_e from the distribution-specific sigma^2_d.

#' Separate OLRE residual variance from the distribution-specific latent
#' residual
#'
#' For an additive overdispersion (OLRE) model
#' \deqn{\eta_{it} = \mathbf{X}\boldsymbol\beta + \ldots + e_{it},
#'        \quad e_{it} \sim N(0, \sigma^2_e),}
#' the total residual variance for trait \eqn{t} is
#' \deqn{\sigma^2_{d,t} + \sigma^2_{e,t},}
#' where \eqn{\sigma^2_d} is the **distribution-specific (theoretical)**
#' component implied by the family/link, and \eqn{\sigma^2_e}
#' is the **estimated OLRE variance** -- the per-trait diagonal of the
#' within-unit residual covariance \eqn{\boldsymbol{\Psi}_W}. The total is on
#' the **liability scale** (de Villemereuil et al. 2016, Eq. 24) only for
#' binomial, ordinal and multinomial traits. For Poisson, negative binomial,
#' Gamma, Tweedie and Beta traits \eqn{\sigma^2_d} is a distribution-specific
#' variance approximation.
#'
#' The function detects whether the fit includes a genuine observation-level
#' random effect: normally a per-row `indep(0 + trait | <obs-level>)` term.
#' When every (trait, obs) cell has one row per observation level per trait,
#' `sigma2_e` is populated; otherwise it is zero.
#'
#' ## Terminology note
#'
#' Nakagawa & Schielzeth (2010) use \eqn{\sigma^2_d} for both components.
#' Nakagawa, Johnson & Schielzeth (2017) §7 refine the terminology:
#' \eqn{\sigma^2_d} (distribution-specific) applies only to binomial-type
#' families whose link function introduces a fixed **liability-scale** link
#' variance (e.g. \eqn{\pi^2/3} for logit, 1 for probit);
#' \eqn{\sigma^2_\varepsilon} (observation-level) applies to
#' overdispersed Poisson / NB / Gamma and is estimated from the data.
#' **gllvmTMB** keeps the colloquial `sigma2_d` column name for
#' compatibility but documents the distinction here (NJS 2017 §7).
#'
#' ## Per-family \eqn{\sigma^2_d} table
#'
#' \tabular{lll}{
#'   Family \tab Link \tab \eqn{\sigma^2_d} \cr
#'   `gaussian` \tab identity \tab 0 \cr
#'   `binomial` \tab logit \tab \eqn{\pi^2/3 \approx 3.290} \cr
#'   `binomial` \tab probit \tab \eqn{1} \cr
#'   `binomial` \tab cloglog \tab \eqn{\pi^2/6 \approx 1.645} \cr
#'   `poisson` \tab log \tab \eqn{\log(1 + 1/\hat{\mu}_t)} (lognormal-Poisson approx.) \cr
#'   `lognormal` \tab log \tab 0 \cr
#'   `Gamma` \tab log \tab \eqn{\psi_1(\hat\nu)}, \eqn{\hat\nu = \hat\phi_{\gamma,t}} \cr
#'   `Beta` \tab logit \tab \eqn{\psi_1(\hat\mu_t \hat\phi) + \psi_1((1 - \hat\mu_t)\hat\phi)} (Smithson & Verkuilen 2006) \cr
#'   `betabinomial` \tab logit \tab \eqn{\pi^2/3 + \psi_1(\hat\mu_t \hat\phi) + \psi_1((1 - \hat\mu_t)\hat\phi)}
#' }
#'
#' @param fit A fit returned by [gllvmTMB()].
#' @return A data frame with one row per trait and columns:
#' \describe{
#'   \item{`trait`}{Factor of trait names.}
#'   \item{`sigma2_d`}{Theoretical / parameter-dependent distribution-specific
#'     latent residual (computed by the internal `link_residual_per_trait()`
#'     helper; see the per-family table above; zero for `gaussian` and
#'     `lognormal`).}
#'   \item{`sigma2_e`}{Estimated OLRE variance per trait -- the per-trait
#'     diagonal of \eqn{\boldsymbol{\Psi}_W} when the fit has a genuine
#'     observation-level diagonal term, else 0.}
#'   \item{`sigma2_total`}{`sigma2_d + sigma2_e`.}
#' }
#' @references
#' Nakagawa, S. & Schielzeth, H. (2010) Repeatability for Gaussian and
#'   non-Gaussian data: a practical guide for biologists. *Biological
#'   Reviews* **85**(4): 935-956. \doi{10.1111/j.1469-185X.2010.00141.x}
#'
#' Nakagawa, S., Johnson, P. C. D. & Schielzeth, H. (2017) The coefficient
#'   of determination \eqn{R^2} and intra-class correlation coefficient from
#'   generalized linear mixed-effects models revisited and expanded.
#'   *Journal of the Royal Society Interface* **14**(134): 20170213.
#'   \doi{10.1098/rsif.2017.0213}
#' @seealso [extract_Omega()] (returns `residual_split` as a list component
#'   when `link_residual = "auto"`); [extract_Sigma()]; [extract_proportions()]
#'   (`unique_unit_obs` carries \eqn{\sigma^2_e} and `link_residual` carries
#'   \eqn{\sigma^2_d} for OLRE-style fits; legacy `unique_W` labels are not
#'   used).
#' @keywords internal
#' @export
#' @examples
#' set.seed(2)
#' ## Counts for 4 traits recorded on a few species at each of 50 sites.
#' ## The simulator gives each record a Gaussian value for every trait;
#' ## here it is turned into a Poisson count. A zero beta matrix turns off
#' ## the simulator's environmental effects, which this model does not
#' ## include.
#' sim <- simulate_site_trait(
#'   n_sites = 50, n_species = 10, n_traits = 4,
#'   mean_species_per_site = 3,
#'   beta = matrix(0, 4, 2),
#'   Lambda_B = matrix(c(0.8, 0.6, -0.5, 0.4), 4, 1),
#'   psi_B = rep(0.3, 4),
#'   sigma2_eps = 0.3
#' )
#' dat <- sim$data
#' dat$count <- rpois(nrow(dat), exp(1 + 0.5 * dat$value))
#' ## Each species record (site_species) has one count per trait, so a
#' ## trait-specific indep() term at that level is an observation-level
#' ## random effect (OLRE): extra-Poisson variation for each record.
#' fit <- gllvmTMB(
#'   count ~ 0 + trait + indep(0 + trait | site_species),
#'   data     = dat,
#'   trait    = "trait",
#'   unit     = "site",
#'   unit_obs = "site_species",
#'   family   = poisson()
#' )
#' ## Per trait: sigma2_d is the approximate variance the Poisson
#' ## distribution itself implies on the log scale, sigma2_e is the
#' ## estimated OLRE variance, and sigma2_total is their sum
#' extract_residual_split(fit)
extract_residual_split <- function(fit) {
  if (!inherits(fit, "gllvmTMB_multi")) {
    .gllvmTMB_abort_not_multi_fit(fit)
  }

  trait_names <- levels(fit$data[[fit$trait_col]])
  Tn <- length(trait_names)

  ## --- Is there a genuine observation-level diagonal term? ---------------
  ## Mirror the cell-uniqueness logic from fit-multi.R lines 557-560.
  ## trait_id and site_species_id are both 0-based in tmb_data.
  is_olre_W <- FALSE
  if (isTRUE(fit$use$diag_W)) {
    cell_W <- paste(
      fit$tmb_data$trait_id,
      fit$tmb_data$site_species_id,
      sep = "_"
    )
    n_obs <- length(fit$tmb_data$trait_id)
    is_olre_W <- length(unique(cell_W)) == n_obs
  }

  ## --- sigma2_e per trait ------------------------------------------------
  sigma2_e <- rep(0.0, Tn)
  names(sigma2_e) <- trait_names
  if (is_olre_W) {
    out_W <- suppressMessages(
      extract_Sigma(fit, level = "unit_obs", part = "unique")
    )
    if (!is.null(out_W)) {
      sigma2_e <- as.numeric(out_W$s)
      names(sigma2_e) <- trait_names
    }
  }

  ## --- sigma2_d per trait ------------------------------------------------
  sigma2_d <- link_residual_per_trait(fit)

  data.frame(
    trait = factor(trait_names, levels = trait_names),
    sigma2_d = as.numeric(sigma2_d),
    sigma2_e = sigma2_e,
    sigma2_total = as.numeric(sigma2_d) + sigma2_e,
    row.names = NULL,
    stringsAsFactors = FALSE
  )
}

#' Total trait covariance and correlation across the levels of a model
#'
#' Adds up the trait covariance matrices from the levels (tiers) of a fitted
#' model and returns the total, both as a covariance matrix (`Omega`) and as a
#' correlation matrix (`R_Omega`). Use it when you want one overall
#' trait-by-trait summary rather than a separate matrix for each level.
#'
#' What the total means depends on the tiers you add:
#'
#' * **Two-level model, `tiers = c("B", "W")`:** the **phenotypic** trait
#'   covariance and correlation, between plus within,
#'   \eqn{\boldsymbol\Sigma_P = \boldsymbol\Sigma_B + \boldsymbol\Sigma_W}.
#'   For example, `B` can be individuals and `W` the repeated occasions within
#'   them.
#' * **Phylogenetic model, `tiers = c("phy", "B")`:** the **species-level**
#'   total when `B` is the species level, not a phenotypic total. It adds the
#'   phylogenetic part to the shared and trait-specific non-phylogenetic parts:
#'   \deqn{\boldsymbol\Omega \;=\; \boldsymbol\Sigma_\text{phy} \;+\; \boldsymbol\Sigma_\text{non,shared} \;+\; \boldsymbol\Psi_\text{non},}
#'   where
#'   \eqn{\boldsymbol\Sigma_B = \boldsymbol\Lambda_B \boldsymbol\Lambda_B^{\!\top} + \boldsymbol\Psi_B}
#'   holds the two non-phylogenetic parts.
#'
#' For non-Gaussian traits, the variance implied by the family and link is added
#' once to the total, not once per tier (see `link_residual`).
#'
#' A Gaussian or lognormal residual variance that the model estimates
#' separately (`sigma_eps`) is not included. The between plus within total is
#' therefore the full phenotypic covariance only when the within tier already
#' takes in the residual, as it does with one row per trait and occasion and a
#' trait-specific term at the occasion level. [extract_proportions()] reports
#' that residual as its own component.
#'
#' @param fit A fit returned by [gllvmTMB()].
#' @param tiers Character vector. Subset of `c("B", "W", "phy")`. Default
#'   `NULL` auto-detects: includes `"phy"` if `phylo_latent()` is in the
#'   formula, `"B"` if any `latent()`/`indep()` at `unit`, `"W"` if any
#'   `latent()`/`indep()` at `unit_obs`.
#' @param link_residual For non-Gaussian fits: `"auto"` (default) adds a
#'   per-trait link-specific implicit residual to the diagonal of the
#'   summed `Omega` (once, not per tier — see "Family-aware link residuals"
#'   in [extract_Sigma()]); mixed-family fits get the residual implied by
#'   each trait's family/link. `"none"` returns the summed fitted covariance
#'   without link-residual additions.
#'   Gaussian / lognormal-only fits are unaffected.
#' @return A list with `Omega` (T × T summed covariance), `R_Omega`
#'   (correlation), `tiers_used` (which tiers were actually summed),
#'   `note` (notes from each underlying [extract_Sigma()] call), and
#'   (when `link_residual = "auto"`) `residual_split` — the per-trait
#'   \eqn{\sigma^2_d / \sigma^2_e / \sigma^2_\text{total}} data frame
#'   from [extract_residual_split()].
#' @seealso [extract_Sigma()]; [extract_phylo_signal()];
#'   [extract_proportions()]; [extract_residual_split()].
#' @export
#' @examples
#' \dontrun{
#' # PGLLVM three-piece total
#' set.seed(1)
#' tree <- ape::rcoal(20)
#' tree$tip.label <- paste0("sp", seq_len(20))
#' sim <- simulate_site_trait(
#'   n_sites = 25, n_species = 20, n_traits = 3,
#'   mean_species_per_site = 20, sigma2_eps = 0.4,
#'   Lambda_B = matrix(0.6, 3, 1), psi_B = rep(0.2, 3),
#'   Cphy = ape::vcv(tree, corr = TRUE), sigma2_phy = rep(0.4, 3),
#'   seed = 1
#' )
#' dat <- sim$data
#' levels(dat$species) <- tree$tip.label
#' fit <- gllvmTMB(
#'   value ~ 0 + trait + phylo_latent(species, d = 1, tree = tree) +
#'                       latent(0 + trait | site, d = 1) +
#'                       unique(0 + trait | site),
#'   data    = dat,
#'   cluster = "species"
#' )
#' om <- extract_Omega(fit, tiers = c("phy", "B"))
#' round(om$R_Omega, 2)
#'
#' # Phenotypic covariance from a two-level behavioural-syndromes fit
#' set.seed(1)
#' sim <- simulate_site_trait(
#'   n_sites = 40, n_species = 6, n_traits = 4, mean_species_per_site = 4,
#'   Lambda_B = matrix(c(1, .5, -.4, .3, 0, .8, .4, -.2), 4, 2),
#'   psi_B = c(.2, .15, .1, .25),
#'   Lambda_W = matrix(c(.4, .2, -.1, .3), 4, 1),
#'   psi_W = c(.1, .08, .05, .12),
#'   beta = matrix(0, 4, 2), seed = 1
#' )
#' dat <- sim$data
#' fit <- gllvmTMB(
#'   value ~ 0 + trait +
#'           latent(0 + trait | site, d = 2) + unique(0 + trait | site) +
#'           latent(0 + trait | site_species, d = 1) +
#'           unique(0 + trait | site_species),
#'   data = dat
#' )
#' om2 <- extract_Omega(fit, tiers = c("B", "W"))
#' }
extract_Omega <- function(
  fit,
  tiers = NULL,
  link_residual = c("auto", "none")
) {
  if (!inherits(fit, "gllvmTMB_multi")) {
    .gllvmTMB_abort_not_multi_fit(fit)
  }
  link_residual <- match.arg(link_residual)
  if (is.null(tiers)) {
    tiers <- character(0)
    ## Paired phylogenetic PGLLVM: phy tier is present when EITHER
    ## phylo_latent (phylo_rr) OR phylo_unique-paired-with-latent
    ## (phylo_diag) is fit.
    if (isTRUE(fit$use$phylo_rr) || isTRUE(fit$use$phylo_diag)) {
      tiers <- c(tiers, "phy")
    }
    if (isTRUE(fit$use$rr_B) || isTRUE(fit$use$diag_B)) {
      tiers <- c(tiers, "B")
    }
    if (isTRUE(fit$use$rr_W) || isTRUE(fit$use$diag_W)) tiers <- c(tiers, "W")
  }
  if (length(tiers) == 0L) {
    cli::cli_abort("No covariance tiers available in this fit.")
  }
  T <- fit$n_traits
  trait_names <- levels(fit$data[[fit$trait_col]])
  Omega <- matrix(0, T, T, dimnames = list(trait_names, trait_names))
  notes <- character(0)
  tiers_used <- character(0)
  ## The implicit binomial link residual is an observation-level variance
  ## that sits at the row level of the model — adding it inside the per-
  ## tier loop would double-count it across multiple tiers. Add it once
  ## to Omega after summing the tier-wise covariances.
  for (tier in tiers) {
    out <- suppressMessages(
      extract_Sigma(
        fit,
        level = tier,
        part = "total",
        link_residual = "none",
        .skip_warn = TRUE
      )
    )
    if (is.null(out)) {
      next
    }
    sigma <- out$Sigma
    if (
      !is.matrix(sigma) ||
        length(dim(sigma)) != 2L ||
        !identical(dim(sigma), dim(Omega))
    ) {
      sigma_dim <- if (is.null(dim(sigma))) {
        "not a matrix"
      } else {
        paste(dim(sigma), collapse = " x ")
      }
      omega_dim <- paste(dim(Omega), collapse = " x ")
      cli::cli_abort(c(
        "Cannot add the {.field {tier}} covariance tier to trait-level Omega.",
        "x" = "{.fn extract_Sigma} returned a {.field {sigma_dim}} block; {.fn extract_Omega} needs a {.field {omega_dim}} trait covariance.",
        "i" = "Augmented structural tiers such as {.code phylo_dep(1 + x | species)} expose intercept/slope blocks rather than plain trait-level matrices.",
        ">" = "Use {.code extract_Sigma(level = \"{tier}\", part = \"total\")} to inspect that block directly, or request only trait-level tiers."
      ))
    }
    sigma_names <- dimnames(sigma)
    omega_names <- dimnames(Omega)
    if (!identical(sigma_names[[1L]], omega_names[[1L]]) ||
        !identical(sigma_names[[2L]], omega_names[[2L]])) {
      cli::cli_abort(c(
        "Cannot add the {.field {tier}} covariance tier to trait-level Omega.",
        "x" = "{.fn extract_Sigma} returned row or column names that do not match the fitted trait order.",
        "i" = "Trait-level Omega summation requires each tier to use the same trait names in the same order.",
        ">" = "Use {.code extract_Sigma(level = \"{tier}\", part = \"total\")} to inspect the tier-specific covariance block."
      ))
    }
    Omega <- Omega + sigma
    notes <- c(notes, out$note)
    tiers_used <- c(tiers_used, tier)
  }
  if (link_residual == "auto") {
    ## Per-trait link-implicit residual added once at the Omega level
    ## (NOT inside the per-tier loop -- that would double-count it).
    link_resid_per_trait <- link_residual_per_trait(fit)
    if (.has_link_residual(link_resid_per_trait)) {
      diag(Omega) <- diag(Omega) + link_resid_per_trait
      tbl <- paste0(
        "  - ",
        trait_names,
        ": ",
        formatC(link_resid_per_trait, digits = 3, format = "f"),
        collapse = "\n"
      )
      notes <- c(
        notes,
        paste0(
          "Added per-trait link-implicit residual variance to diag(Omega):\n",
          tbl
        )
      )
    }
    ## Multinomial off-diagonal coupling: mirror extract_Sigma() so the
    ## trait-level Omega and the per-tier Sigma agree for a multinomial trait.
    ## The diagonal pi^2/3 is added above (per-trait); a multinomial trait
    ## additionally carries pi^2/6 OFF-diagonal within its (K-1)-contrast block,
    ## so the full added residual is (pi^2/6)(I + J). Without this, Omega would
    ## silently disagree with extract_Sigma(level, part = "total").
    mn_off <- .multinomial_link_residual_offdiag(
      trait_names, fit$tmb_data$multinom_K_per_trait,
      .multinomial_blocks(trait_names, fit$tmb_data)$block
    )
    if (any(mn_off != 0)) {
      Omega <- Omega + mn_off
      notes <- c(
        notes,
        paste0(
          "Added the multinomial softmax off-diagonal link residual pi^2/6 ~= ",
          formatC(pi^2 / 6, digits = 3, format = "f"),
          " within each (K-1)-contrast block of Omega (matching extract_Sigma)."
        )
      )
    }
  }
  R_Omega <- .safe_cov2cor(Omega, trait_names)
  out <- list(
    Omega = Omega,
    R_Omega = R_Omega,
    tiers_used = tiers_used,
    note = notes
  )
  if (link_residual == "auto") {
    out$residual_split <- extract_residual_split(fit)
  }
  out
}

#' Phylogenetic-signal proportions per trait
#'
#' For a phylogenetic species-level GLLVM, decomposes each trait's
#' between-species latent variance into three additive components that
#' sum to one:
#' \deqn{H_t^2 \;=\; \frac{[\boldsymbol\Sigma_\text{phy}]_{tt}}{V_{\eta,t}}, \qquad C^2_{\text{non},t} \;=\; \frac{[\boldsymbol\Sigma_\text{non,shared}]_{tt}}{V_{\eta,t}}, \qquad \psi_t \;=\; \frac{[\boldsymbol\Psi_\text{non}]_{tt}}{V_{\eta,t}},}
#' where \eqn{V_{\eta,t} = [\boldsymbol\Sigma_\text{phy}]_{tt} + [\boldsymbol\Sigma_\text{non,shared}]_{tt} + [\boldsymbol\Psi_\text{non}]_{tt}}
#' is the total between-species latent variance for trait \eqn{t}
#' .
#'
#' Interpretation:
#' \describe{
#'   \item{\eqn{H_t^2}}{phylogenetic signal — proportion of between-
#'     species latent variance attributable to phylogenetically structured
#'     variation ("evolutionary conservatism"). When the model uses the folded
#'     `phylo_latent(..., unique = TRUE)` decomposition, \eqn{\boldsymbol\Sigma_\text{phy}}
#'     is the sum \eqn{\boldsymbol\Lambda_\text{phy} \boldsymbol\Lambda_\text{phy}^{\!\top} + \boldsymbol\Psi_\text{phy}}
#'     and \eqn{H_t^2} reflects both parts. The variance of a
#'     `phylo_scalar()`, `(1 | species)` or random-slope term is not included in
#'     any of the three proportions, and a warning says so.}
#'   \item{\eqn{C^2_{\text{non},t}}}{non-phylogenetic communality —
#'     proportion of variance attributable to shared non-phylogenetic
#'     axes ("coordinated tip-level lability" across traits).}
#'   \item{\eqn{\psi_t}}{uniqueness — proportion of variance not captured
#'     by any shared axis ("relative modularity").}
#' }
#'
#' Requires `phylo_latent()` (optionally with `unique = TRUE` for a
#' phylogenetic Psi) plus a species-level `latent()` term, which carries its
#' diagonal Psi companion by default. If the species-tier Psi is absent (a
#' `latent(..., unique = FALSE)` subset), \eqn{\psi_t = 0} for all traits and a
#' `cli::cli_inform()` advisory fires.
#'
#' @section Interval calibration:
#' The point estimates are the supported claim. When `ci = TRUE`, the interval
#' methods are provided for exploration: their empirical coverage is not
#' certified for this estimand, so treat the intervals as exploratory rather
#' than coverage-calibrated. See `NEWS.md` for the current coverage status.
#'
#' @section Which variances enter the denominator:
#' `V_eta` is the **species-level** latent variance: only components whose
#' grouping is the `cluster` column contribute. Concretely
#' \eqn{V_\eta = \sigma^2_{phy} + \sigma^2_{non}}, where \eqn{\sigma^2_{non}}
#' collects the *species-grouped* non-phylogenetic variance.
#'
#' * When `unit == cluster` (the usual `unit = "species"` setup) the ordinary
#'   `latent()` term and its `Psi` companion are species-level, so both enter.
#' * When `unit != cluster` (a crossed `site x species` design) `Lambda_B` and
#'   its `Psi` are **site**-level and do **not** enter; the species-level
#'   non-phylogenetic variance is the cluster-tier `q_it` term
#'   (`indep(0 + trait | <cluster>)`, reported as `sd_q^2`).
#'
#' The denominator is defined at the species level. **Other defensible
#' definitions exist** — for instance a *total*-variance denominator
#' that also absorbs site-level variation, which would give a smaller `H2` for
#' the same fit. Before 2026-07-08 this function used the unit tier
#' unconditionally, which silently reported `H2 = 1` for every trait in a
#' crossed design because the `q_it` variance was never read. Compare
#' [extract_proportions()] if you want every component reported separately
#' rather than folded into a species-level ratio.
#'
#' @section Liability-scale heritability for categorical families:
#' With the default `link_residual = "none"` the denominator contains only
#' the *estimated* species-level components, so a phylogenetic-only fit
#' reports `H2 = 1` for every trait. For threshold/liability families the
#' conventional phylogenetic heritability (Mizuno et al. 2025 J. Evol. Biol.,
#' eq 4/18/19; de Villemereuil & Nakagawa 2014) instead includes the
#' distribution-specific latent residual \eqn{\sigma^2_d} in the
#' denominator. Request it with `link_residual = "auto"`, which adds each
#' trait's fixed link-scale residual (see [extract_Sigma()]'s
#' "Family-aware link residuals" table) as a fourth component:
#'
#' * **`ordinal_probit()`** (and binomial probit): \eqn{\sigma^2_d = 1}
#'   exactly, so a phylogenetic-only fit reports the paper's
#'   \eqn{H^2 = V_a / (V_a + 1)} per trait.
#' * **`multinomial()`**: each of the K-1 baseline-category contrasts is a
#'   logit, so \eqn{\sigma^2_d = \pi^2/3} per *contrast* and a
#'   phylogenetic-only fit reports \eqn{H^2_{(k)} = V_{a(k)} / (V_{a(k)} +
#'   \pi^2/3)} for contrast \eqn{k}. **Contrast heritabilities are
#'   baseline-referenced**: the softmax link residual is the full matrix
#'   \eqn{(\pi^2/6)(\mathbf{I} + \mathbf{J})} — the shared baseline category
#'   couples the contrasts with \eqn{\pi^2/6} off-diagonals — so each
#'   \eqn{H^2_{(k)}} is the heritability of the "category k vs baseline"
#'   liability under that baseline choice, not of "the trait". Do **not**
#'   average or otherwise collapse the per-contrast values into a single
#'   scalar heritability; changing the baseline changes the contrasts.
#'
#' When a categorical family (fid 14/16) is present and
#' `link_residual = "none"`, an advisory fires pointing at
#' `link_residual = "auto"`; the default is unchanged for backward
#' compatibility. `ci = TRUE` is not yet implemented for the
#' liability-scale denominator and refuses with a typed error.
#'
#'
#' Structured trait-intercept rho fits are excluded: source strength is not
#' phylogenetic variance share. Use `extract_Sigma()` and its `source_strength`
#' metadata.
#'
#' @param fit A fit returned by [gllvmTMB()] with a `phylo_latent()` term.
#' @param ci Logical. When `TRUE`, adds confidence-interval columns to
#'   the output for the H^2 column. Default `FALSE` for backward
#'   compatibility.
#' @param conf_level Confidence level when `ci = TRUE`. Default 0.95.
#' @param method One of `"profile"` (default), `"wald"`, `"bootstrap"`.
#'   Only used when `ci = TRUE`. Every method gives an interval for the
#'   reported `H2`. A profile-likelihood interval is computed when
#'   `phylo_indep(0 + trait | species)` and `indep(0 + trait | species)` are
#'   the only species-level terms. For any other model, including
#'   `phylo_latent(species, d, unique = TRUE)` with
#'   `indep(0 + trait | species)`, `"profile"` says so and returns the
#'   delta-method Wald interval; read the `H2_method` column, which is then
#'   `"wald(numeric)"`.
#' @param nsim Number of bootstrap replicates when
#'   `method = "bootstrap"`. Default 500.
#' @param seed Optional RNG seed for the bootstrap.
#' @param link_residual `"none"` (default) keeps the historical
#'   species-level-latent denominator. `"auto"` adds each trait's
#'   distribution-specific link-scale residual \eqn{\sigma^2_d} to the
#'   denominator and reports it as a fourth `link_residual` proportion
#'   column — the liability-scale phylogenetic heritability for
#'   threshold families (see the dedicated section below). Not yet
#'   compatible with `ci = TRUE`.
#' @return A data frame with columns `trait`, `H2`, `C2_non`, `Psi`,
#'   `V_eta` (the denominator), one row per trait. The three proportions
#'   sum to 1.0 by construction. With `link_residual = "auto"` an extra
#'   `link_residual` proportion column is inserted before `V_eta`, the
#'   four proportions sum to 1.0, and `V_eta` includes \eqn{\sigma^2_d}.
#'   When `ci = TRUE`, three additional
#'   columns are added: `H2_lower`, `H2_upper`, `H2_method`.
#' @seealso [extract_Sigma()]; [extract_Omega()]; [extract_proportions()];
#'   [extract_repeatability()]; [extract_communality()];
#'   [extract_correlations()].
#' @export
#' @examples
#' \dontrun{
#' set.seed(1)
#' tree <- ape::rcoal(20)
#' tree$tip.label <- paste0("sp", seq_len(20))
#' sim <- simulate_site_trait(
#'   n_sites = 25, n_species = 20, n_traits = 3,
#'   mean_species_per_site = 20, sigma2_eps = 0.4,
#'   Lambda_B = matrix(0.6, 3, 1), psi_B = rep(0.2, 3),
#'   Cphy = ape::vcv(tree, corr = TRUE), sigma2_phy = rep(0.4, 3),
#'   seed = 1
#' )
#' dat <- sim$data
#' levels(dat$species) <- tree$tip.label
#' fit <- gllvmTMB(
#'   value ~ 0 + trait + phylo_latent(species, d = 1, tree = tree) +
#'                       latent(0 + trait | site, d = 1) +
#'                       unique(0 + trait | site),
#'   data    = dat,
#'   cluster = "species"
#' )
#' extract_phylo_signal(fit)
#' }
extract_phylo_signal <- function(
  fit,
  ci = FALSE,
  conf_level = 0.95,
  method = c("profile", "wald", "bootstrap"),
  nsim = 500L,
  seed = NULL,
  link_residual = c("none", "auto")
) {
  .structured_rho_source_allocation_assert(fit, "extract_phylo_signal")
  if (!inherits(fit, "gllvmTMB_multi")) {
    .gllvmTMB_abort_not_multi_fit(fit)
  }
  link_residual <- match.arg(link_residual)
  method <- match.arg(method)
  if (isTRUE(ci) && link_residual == "auto") {
    cli::cli_abort(
      c(
        "{.code ci = TRUE} is not implemented for the liability-scale denominator ({.code link_residual = \"auto\"}).",
        "i" = "The profile/Wald/bootstrap machinery targets the species-level-latent H^2; its intervals do not transfer to the sigma^2_d-augmented ratio.",
        ">" = "Use {.code link_residual = \"auto\"} for point estimates, or {.code ci = TRUE} with the default denominator."
      ),
      class = "gllvmTMB_phylo_signal_ci_link_residual_unsupported"
    )
  }
  if (isTRUE(ci)) {
    .gllvmTMB_mspl_assert_inference(fit, "extract_phylo_signal(ci = TRUE)")
  }
  if (isTRUE(ci)) {
    .gllvmTMB_require_unweighted_inference(
      fit,
      paste0("extract_phylo_signal(ci = TRUE, method = '", method, "')")
    )
  }
  has_phy <- isTRUE(fit$use$phylo_rr) || isTRUE(fit$use$phylo_diag)
  if (!has_phy) {
    cli::cli_abort(
      c(
        "Fit has no {.code phylo_latent()} term.",
        "i" = "Phylogenetic-signal proportions require a phylogenetic component."
      ),
      class = "gllvmTMB_phylo_signal_no_phylo_tier"
    )
  }
  ## With `ci = TRUE` the interval route gives this warning.
  if (!isTRUE(ci)) {
    .phylo_signal_warn_omitted_terms(fit)
  }
  ## Liability-family advisory: for the fixed-latent-residual categorical
  ## families the conventional (Mizuno et al. 2025) H^2 denominator includes
  ## sigma^2_d, which the default excludes. Advisory only -- the default is
  ## unchanged for backward compatibility.
  fids <- unique(as.integer(fit$tmb_data$family_id_vec %||% integer(0)))
  if (link_residual == "none" && any(fids %in% c(14L, 16L, 20L))) {
    cli::cli_inform(c(
      "Categorical liability family detected ({.code ordinal_probit()} / {.code ordinal_logit()} / {.code multinomial()}).",
      "i" = "The default denominator excludes the fixed latent residual sigma^2_d (1 for ordinal probit; pi^2/3 for ordinal logit or per multinomial contrast), so a phylogenetic-only fit reports H2 = 1.",
      ">" = "For the liability-scale phylogenetic heritability H^2 = V_a / (V_a + sigma^2_d) use {.code extract_phylo_signal(fit, link_residual = \"auto\")}."
    ))
  }
  trait_names <- levels(fit$data[[fit$trait_col]])

  ## Sigma_phy = Lambda_phy Lambda_phy^T + Psi_phy when phylo_diag is
  ## fit; just Lambda_phy Lambda_phy^T otherwise. Both contribute to the
  ## phylogenetic signal H2.
  out_phy <- suppressMessages(extract_Sigma(
    fit,
    level = "phy",
    part = "total",
    link_residual = "none"
  ))
  ## H^2's denominator is the SPECIES-level latent variance, so only components
  ## living on the cluster/species grouping may enter it (maintainer ruling
  ## 2026-07-08). The unit-tier pieces (`Lambda_B`, `sd_B`) are species-level
  ## only when `unit == cluster`; in a crossed `site x species` design they are
  ## site-level. Previously both were taken unconditionally from `level = "unit"`,
  ## which in a crossed design read `Psi = 0` and reported `H2 = 1` for every
  ## trait while the `q_it` variance sat unread at the cluster tier.
  unit_is_cluster <- identical(
    as.character(fit$unit_col),
    as.character(fit$cluster_col %||% fit$species_col)
  )

  ## Sigma_non,shared = Lambda_B Lambda_B^T -- species-level only when the
  ## ordinary latent sits on the species grouping.
  out_share <- if (unit_is_cluster) {
    suppressMessages(extract_Sigma(fit, level = "unit", part = "shared"))
  } else {
    NULL
  }

  Sigma_phy <- if (!is.null(out_phy)) {
    diag(out_phy$Sigma)
  } else {
    rep(0, fit$n_traits)
  }
  Sigma_non_s <- if (!is.null(out_share)) {
    diag(out_share$Sigma)
  } else {
    rep(0, fit$n_traits)
  }

  ## Psi_non: the non-phylogenetic per-trait diagonal AT THE SPECIES GROUPING.
  ## Tier-claiming (R/fit-multi.R) guarantees at most one of `sd_B` / `sd_q` is
  ## populated there, so this is a selection, not a sum.
  Psi_diag <- rep(0, fit$n_traits)
  if (unit_is_cluster) {
    out_uniq <- suppressMessages(extract_Sigma(
      fit,
      level = "unit",
      part = "unique"
    ))
    if (!is.null(out_uniq)) Psi_diag <- as.numeric(out_uniq$s)
  } else if (isTRUE(fit$use$diag_species)) {
    ## The cluster-tier `q_it` term (Nakagawa et al. functional biogeography).
    Psi_diag <- as.numeric(fit$report$sd_q)^2
  }

  ## Liability-scale denominator: the per-trait distribution-specific link
  ## residual sigma^2_d (fixed by construction for probit/ordinal/multinomial;
  ## family-aware for the rest -- see link_residual_per_trait()). NA per-trait
  ## values propagate to NA proportions rather than being silently replaced.
  Sigma_d <- if (link_residual == "auto") {
    as.numeric(link_residual_per_trait(fit))
  } else {
    NULL
  }

  V_eta <- Sigma_phy + Sigma_non_s + Psi_diag + (Sigma_d %||% 0)
  phylo_parts <- .safe_phylo_signal_components(
    Sigma_phy = Sigma_phy,
    Sigma_non_s = Sigma_non_s,
    Psi_diag = Psi_diag,
    Sigma_d = Sigma_d
  )

  ## Build advisory if any component is structurally zero
  if (sum(Psi_diag) == 0) {
    if (unit_is_cluster) {
      cli::cli_inform(
        "Psi_non = 0 across all traits. For the ordinary non-phylogenetic species tier, use default `latent(0 + trait | species, d = K)` to include Psi; `latent(..., unique = FALSE)` is the explicit no-Psi subset."
      )
    } else {
      cli::cli_inform(c(
        "Psi_non = 0 across all traits.",
        "i" = "{.arg unit} ({.val {fit$unit_col}}) differs from {.arg cluster} ({.val {fit$cluster_col}}), so only species-grouped components enter {.field V_eta}.",
        ">" = "Add {.code indep(0 + trait | {fit$cluster_col})} for a non-phylogenetic species-level diagonal (the q_it term)."
      ))
    }
  }

  pe_df <- data.frame(
    trait = factor(trait_names, levels = trait_names),
    H2 = phylo_parts[, "H2"],
    C2_non = phylo_parts[, "C2_non"],
    Psi = phylo_parts[, "Psi"],
    V_eta = V_eta,
    row.names = NULL,
    stringsAsFactors = FALSE
  )
  if (!is.null(Sigma_d)) {
    pe_df$link_residual <- phylo_parts[, "link_residual"]
    ## Keep V_eta last among the point-estimate columns.
    pe_df <- pe_df[, c("trait", "H2", "C2_non", "Psi", "link_residual", "V_eta")]
  }

  if (!isTRUE(ci)) {
    return(pe_df)
  }

  ## CI path on H^2
  if (method == "profile") {
    h2_ci <- profile_ci_phylo_signal(fit, level = conf_level)
    pe_df$H2_lower <- h2_ci$lower
    pe_df$H2_upper <- h2_ci$upper
    pe_df$H2_method <- h2_ci$method
    return(pe_df)
  }
  if (method == "wald") {
    ## Use the same closed-form delta-method Wald CI as
    ## confint(fit, parm = "phylo_signal", method = "wald"). It exists in
    ## .phylo_signal_wald_ci(); do not silently demote to bootstrap (that
    ## made the same target/method disagree across entry points).
    h2_ci <- .phylo_signal_wald_ci(fit, level = conf_level)
    pe_df$H2_lower <- h2_ci$lower
    pe_df$H2_upper <- h2_ci$upper
    pe_df$H2_method <- h2_ci$method
    return(pe_df)
  }
  ## Parametric bootstrap on H^2: delegate to the same worker that
  ## confint(fit, parm = "phylo_signal", method = "bootstrap") uses, so
  ## both entry points agree for a given `nsim` / `seed` (issue #1398; this
  ## branch used to log "running N replicates" and return NA bounds).
  cli::cli_inform(
    "Bootstrap CI for H^2: running {.val {nsim}} replicates (parametric re-fit)."
  )
  h2_ci <- .phylo_signal_bootstrap_ci(
    fit,
    level = conf_level,
    nsim = nsim,
    seed = seed
  )
  pe_df$H2_lower <- h2_ci$lower
  pe_df$H2_upper <- h2_ci$upper
  pe_df$H2_method <- h2_ci$method
  pe_df
}

.safe_phylo_signal_components <- function(Sigma_phy, Sigma_non_s, Psi_diag,
                                          Sigma_d = NULL) {
  M <- cbind(
    H2 = Sigma_phy,
    C2_non = Sigma_non_s,
    Psi = Psi_diag
  )
  if (!is.null(Sigma_d)) {
    M <- cbind(M, link_residual = Sigma_d)
  }
  .safe_variance_proportion_matrix(M)
}

#' Per-trait proportion-of-variance decomposition across all model components
#'
#' For each trait, returns the proportion of total latent variance
#' attributable to each component present in the model:
#' shared (rr) and unique (diag) at each tier (unit, unit_obs, phy), diagonal
#' cluster / cluster2 components when present, the observation residual
#' \eqn{\sigma^2_\varepsilon} of Gaussian and lognormal traits (`residual`),
#' plus optionally the link's implicit residual of non-Gaussian traits.
#' Intercept-only spatial fields and temporal states are included on the
#' same linear-predictor scale as [VP()]. A spatial field whose range is
#' collapsed or below the mesh spacing is left out, as described in [VP()].
#'
#' Some active components are not partitioned here by default:
#' `(1 | group)` random intercepts, common-variance phylogenetic terms such
#' as `phylo_indep(common = TRUE)`, terms of a fit with several named
#' `kernel_*()` terms, random-slope terms (intercepts included),
#' response-column slopes and coefficients, spatial slope fields, and the
#' known sampling variance of `meta_V()`. `extract_proportions()` leaves
#' each of them out, names them in a warning of class
#' `gllvmTMB_proportions_component_omitted`, and records them in the
#' `"omitted_components"` attribute of the result. The proportions are then
#' shares of the included components only, and `total_variance` is their sum,
#' not the trait's total variance. [VP()] does count the `(1 | group)`
#' intercepts, the common-variance phylogenetic terms and the multi-kernel
#' terms. Pass `include_vp_components = TRUE` to add those same columns
#' here. The default remains `FALSE`, so existing calls keep the previous
#' component set.
#'
#' This is the most general proportion-decomposition function in the
#' package. [extract_phylo_signal()] is the focused PGLLVM
#' \eqn{H^2 / C^2_\text{non} / \psi^2} convenience wrapper for the
#' species-level case; [extract_communality()] gives the rr-only
#' "shared" proportion at one tier; [extract_ICC_site()] gives the
#' between-vs-within proportion. `extract_proportions()` returns all of
#' these in one tidy frame.
#'
#'
#' Structured trait-intercept rho fits are excluded because this source-
#' allocation summary does not account for attenuation. Use `extract_Sigma()`
#' and its `source_strength` metadata.
#'
#' @param fit A fit returned by [gllvmTMB()].
#' @param link_residual For non-Gaussian fits: `"auto"` (default) adds the
#'   link's implicit residual as its own per-trait component (e.g.
#'   \eqn{\pi^2/3} for binomial logit, \eqn{\log(1 + 1/\hat\mu_t)} for
#'   Poisson log; see "Family-aware link residuals" in [extract_Sigma()]
#'   for the full per-family table). Mixed-family fits get the residual
#'   implied by each trait's family/link. `"none"` omits the link-implicit
#'   component. The Gaussian and lognormal `residual` is a model variance,
#'   not a link-implied constant, so it is kept under either value.
#' @param format `"long"` (default) returns a tibble-like data frame
#'   with one row per (trait, component); `"wide"` returns one row per
#'   trait with one column per component.
#' @param include_vp_components Logical; default `FALSE`. When `TRUE`,
#'   also add the `(1 | group)`, `propto` and multi-kernel columns that
#'   [VP()] already counts. Spatial and temporal shares are included
#'   under either value.
#' @return Long format: data frame with columns `trait`, `component`
#'   (e.g. `"shared_unit"`, `"unique_unit"`, `"shared_unit_obs"`,
#'   `"unique_unit_obs"`, `"unique_phy"`, `"shared_phy"`, `"unique_cluster"`,
#'   `"unique_cluster2"`, `"shared_spatial"`, `"unique_spatial"`,
#'   `"shared_temporal"`, `"unique_temporal"`, `"residual"`, `"link_residual"`),
#'   `variance` (the absolute variance), `proportion` (the share of
#'   the total). Wide format: data frame with one column per component
#'   plus a `total_variance` column; the per-trait proportions sum to 1.
#'   When a component was left out, the `"omitted_components"` attribute
#'   names it.
#'
#'   **OLRE interpretation:** for fits with a genuine observation-level
#'   diagonal term, usually written as per-row `indep()` in new code (see
#'   [extract_residual_split()]), the `unique_unit_obs` component is
#'   \eqn{\sigma^2_e} (the estimated OLRE variance) and the `link_residual`
#'   component is \eqn{\sigma^2_d} (the distribution-specific latent residual).
#'   For a Gaussian or lognormal trait with such a per-row term (including the
#'   default `latent()` Psi when each unit has one observation per trait), the
#'   package does not estimate \eqn{\sigma_\varepsilon}: it fixes it at 1/1000
#'   of the standard deviation of all responses pooled on the raw scale, and for
#'   lognormal traits at no less than 1e-6. That fixed value is still part of
#'   the fitted variance and appears as `residual`. It is negligible when the
#'   traits share a scale, but not when trait scales differ widely or when
#'   lognormal responses are large.
#' @seealso [extract_phylo_signal()] — the PGLLVM-specific shortcut;
#'   [extract_communality()]; [extract_ICC_site()];
#'   [extract_residual_split()] — explicit \eqn{\sigma^2_d / \sigma^2_e}
#'   decomposition for OLRE fits.
#' @export
#' @examples
#' set.seed(3)
#' ## Simulate 4 traits recorded on a few species at each of 50 sites, with
#' ## trait variation at two tiers: between sites (the "unit" tier) and
#' ## between species records within a site (the "unit_obs" tier). A zero
#' ## beta matrix turns off the simulator's environmental effects, which
#' ## this model does not include.
#' sim <- simulate_site_trait(
#'   n_sites = 50, n_species = 10, n_traits = 4,
#'   mean_species_per_site = 3,
#'   beta = matrix(0, 4, 2),
#'   Lambda_B = matrix(c(0.8, 0.6, -0.5, 0.4), 4, 1),
#'   psi_B = rep(0.3, 4),
#'   Lambda_W = matrix(c(0.5, -0.4, 0.4, 0.3), 4, 1),
#'   sigma2_eps = 0.3
#' )
#' ## One latent factor plus trait-specific variances at each tier. Each
#' ## species record has one value per trait, so the within-site
#' ## trait-specific variances also absorb the measurement noise
#' ## (gllvmTMB prints a note saying so).
#' fit <- gllvmTMB(
#'   value ~ 0 + trait +
#'     latent(0 + trait | site, d = 1, unique = TRUE) +
#'     latent(0 + trait | site_species, d = 1, unique = TRUE),
#'   data     = sim$data,
#'   trait    = "trait",
#'   unit     = "site",
#'   unit_obs = "site_species"
#' )
#' ## Each trait's variance split into components (shared and
#' ## trait-specific, at each tier): one row per trait and component,
#' ## with the variance and its share of the trait's total
#' extract_proportions(fit)
#' ## The same shares with one row per trait and one column per component;
#' ## each row of proportions sums to 1
#' extract_proportions(fit, format = "wide")
extract_proportions <- function(
  fit,
  link_residual = c("auto", "none"),
  format = c("long", "wide"),
  include_vp_components = FALSE
) {
  .structured_rho_source_allocation_assert(fit, "extract_proportions")
  if (!inherits(fit, "gllvmTMB_multi")) {
    .gllvmTMB_abort_not_multi_fit(fit)
  }
  link_residual <- match.arg(link_residual)
  format <- match.arg(format)
  if (!is.logical(include_vp_components) || length(include_vp_components) != 1L ||
      is.na(include_vp_components)) {
    cli::cli_abort(c(
      "{.arg include_vp_components} must be TRUE or FALSE.",
      ">" = "Supply a single TRUE or FALSE."
    ))
  }
  trait_names <- levels(fit$data[[fit$trait_col]])
  T <- length(trait_names)

  ## Build a list of (component, per-trait variance vector) pairs. An active
  ## tier whose extracted block is not one value per trait is named in
  ## `omitted`, not dropped silently.
  comps <- list()
  omitted <- character(0)
  add_comp <- function(name, v) {
    if (length(v) != T) {
      omitted <<- c(omitted, name)
    } else if (anyNA(v) || any(v > 0)) {
      comps[[name]] <<- v
    }
  }

  ## Phylogenetic shared (Lambda_phy Lambda_phy^T)
  if (isTRUE(fit$use$phylo_rr)) {
    out <- suppressMessages(extract_Sigma(fit, level = "phy", part = "shared"))
    if (!is.null(out)) add_comp("shared_phy", diag(out$Sigma))
  }
  ## Phylogenetic unique (Psi_phy) -- present only in paired phylogenetic PGLLVM
  if (isTRUE(fit$use$phylo_diag)) {
    out <- suppressMessages(extract_Sigma(fit, level = "phy", part = "unique"))
    if (!is.null(out)) add_comp("unique_phy", out$s)
  }
  ## unit-tier shared and unique (Stage 4 of design 02: was B-tier)
  if (isTRUE(fit$use$rr_B)) {
    out <- suppressMessages(extract_Sigma(fit, level = "unit", part = "shared"))
    if (!is.null(out)) add_comp("shared_unit", diag(out$Sigma))
  }
  if (isTRUE(fit$use$diag_B)) {
    out <- suppressMessages(extract_Sigma(fit, level = "unit", part = "unique"))
    if (!is.null(out)) add_comp("unique_unit", out$s)
  }
  ## unit_obs-tier shared and unique (Stage 4 of design 02: was W-tier)
  if (isTRUE(fit$use$rr_W)) {
    out <- suppressMessages(extract_Sigma(
      fit,
      level = "unit_obs",
      part = "shared"
    ))
    if (!is.null(out)) add_comp("shared_unit_obs", diag(out$Sigma))
  }
  if (isTRUE(fit$use$diag_W)) {
    out <- suppressMessages(extract_Sigma(
      fit,
      level = "unit_obs",
      part = "unique"
    ))
    if (!is.null(out)) add_comp("unique_unit_obs", out$s)
  }
  ## Extra diagonal grouping tiers. These have no shared/rr component in the
  ## current engine, so they enter the all-tier denominator as unique-only
  ## components.
  if (isTRUE(fit$use$diag_species)) {
    out <- suppressMessages(extract_Sigma(
      fit,
      level = "cluster",
      part = "unique"
    ))
    if (!is.null(out)) add_comp("unique_cluster", out$s)
  }
  if (isTRUE(fit$use$diag_cluster2)) {
    out <- suppressMessages(extract_Sigma(
      fit,
      level = "cluster2",
      part = "unique"
    ))
    if (!is.null(out)) add_comp("unique_cluster2", out$s)
  }
  handled <- character(0)
  spatial <- .variance_share_spatial_components(fit)
  if (!is.null(spatial$shared)) {
    add_comp("shared_spatial", spatial$shared)
    handled <- c(handled, "spatial")
  }
  if (!is.null(spatial$unique)) {
    add_comp("unique_spatial", spatial$unique)
    handled <- c(handled, "spatial")
  }
  temporal <- .variance_share_temporal_components(fit)
  if (!is.null(temporal$shared)) {
    add_comp("shared_temporal", temporal$shared)
    handled <- c(handled, "temporal")
  }
  if (!is.null(temporal$unique)) {
    add_comp("unique_temporal", temporal$unique)
    handled <- c(handled, "temporal")
  }
  if (isTRUE(include_vp_components)) {
    extras <- .variance_share_vp_extra_components(fit)
    for (nm in names(extras)) {
      add_comp(nm, extras[[nm]])
    }
    handled <- c(handled, "re_int", "propto", "kernel")
  }
  ## Observation residual sigma_eps^2 of Gaussian and lognormal traits
  ## (#1399). It is a model variance, not a link-implied constant, so it is
  ## counted under either `link_residual` value, and also when the engine
  ## fixed sigma_eps because a per-row diagonal term is present (the fixed
  ## value still enters the likelihood). Non-Gaussian traits contribute 0.
  add_comp("residual", .variance_share_residual_per_trait(fit))
  ## Optional per-trait link-implicit residual (family-aware: gaussian/
  ## lognormal contribute 0; binomial/poisson/Gamma each contribute their
  ## own per-trait variance).
  if (link_residual == "auto") {
    v <- link_residual_per_trait(fit)
    if (anyNA(v) || any(v != 0)) add_comp("link_residual", v)
  }

  omitted <- c(
    stats::setNames(omitted, rep("", length(omitted))),
    .variance_share_active_tiers(fit, handled = unique(handled))
  )
  .variance_share_warn_omitted(
    omitted,
    caller = "extract_proportions",
    class = "gllvmTMB_proportions_component_omitted"
  )
  omitted <- unname(omitted)

  if (length(comps) == 0L) {
    cli::cli_abort("No identifiable variance components in this fit.")
  }

  M <- do.call(cbind, comps)
  rownames(M) <- trait_names
  total <- rowSums(M)
  P <- .safe_variance_proportion_matrix(M)

  if (format == "long") {
    out <- data.frame(
      trait = factor(rep(trait_names, ncol(M)), levels = trait_names),
      component = factor(rep(colnames(M), each = T), levels = colnames(M)),
      variance = as.vector(M),
      proportion = as.vector(P),
      stringsAsFactors = FALSE
    )
  } else {
    out <- data.frame(
      trait = factor(trait_names, levels = trait_names),
      P,
      total_variance = total,
      stringsAsFactors = FALSE,
      check.names = FALSE
    )
  }
  attr(out, "format") <- format
  attr(out, "components") <- colnames(M)
  if (length(omitted)) {
    attr(out, "omitted_components") <- omitted
  }
  out
}

.safe_variance_proportion_matrix <- function(M) {
  total <- rowSums(M)
  P <- M / total
  bad <- !is.finite(total) | total <= 0
  if (any(bad)) {
    P[bad, ] <- NA_real_
  }
  P
}
