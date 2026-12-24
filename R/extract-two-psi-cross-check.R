## Likelihood-based cross-check diagnostics for the two-psi PGLLVM
## decomposition. The two-psi joint REML fit decomposes the
## phylogenetic and non-phylogenetic trait covariances as
##
##   Sigma_phy = Lambda_phy Lambda_phy^T + Psi_phy,
##   Sigma_non = Lambda_non Lambda_non^T + Psi_non.
##
## The split into Lambda Lambda^T and Psi is only weakly identified
## from a single fit -- different optimiser starts can rotate variance
## between the shared and unique parts at the same likelihood. The
## diagnostics in this file refit the same data, family, and grouping
## under alternative covstruct intent and compare the implied total
## Sigma matrices apples-to-apples.
##
## Two complementary diagnostics, mapping onto the maintainer's
## three-levels-of-success framing in `dev/two-psi-rewrite-plan.md`:
##
##   * `compare_dep_vs_two_psi()` (canonical, gold standard).
##     Refits with `phylo_dep` (full unstructured T x T Sigma_phy via
##     Cholesky, T(T+1)/2 free parameters) and `dep` (full unstructured
##     T x T Sigma_non). Tests the FULL T x T Sigma_phy and Sigma_non
##     including off-diagonals. Most informative; T(T+1)/2 parameters
##     per tier means the unstructured fit is the strongest available
##     benchmark for the implied total covariance from the joint two-psi
##     fit. Tractable for T <= ~30.
##
##   * `compare_indep_vs_two_psi()` (cheap diagonal fallback).
##     Refits with `phylo_indep + indep` (T univariate phylogenetic
##     GLMMs, stacked across traits, in the spirit of Williams et al.
##     2025). Tests only the per-trait diagonals. Cheap alternative
##     when T >= 30 and the unstructured fit is intractable; misses
##     all cross-trait off-diagonals.
##
## Both share the same engine, family, and link as the joint two-psi
## fit, so disagreement at a given regime is an identifiability flag
## rather than a method gap.
##
## References:
##   * Williams, McGillycuddy, Drobniak, Bolker, Warton, Nakagawa
##     (2025). Fast phylogenetic generalised linear mixed-effects
##     modelling using the glmmTMB R package. bioRxiv
##     2025.12.20.695312.
##   * Hadfield, J. D. & Nakagawa, S. (2010). General quantitative
##     genetic methods for comparative biology. JEB 23, 494-508.
##   * Meyer, K. & Kirkpatrick, M. (2008). Perils of parsimony:
##     properties of reduced-rank estimates of genetic covariance
##     matrices. Genetics 180, 1153-1166.
##   * Felsenstein, J. (2005). Using the quantitative genetic threshold
##     model for inferences between and within populations. Genetics
##     169, 925-942.

## ---- Helpers ---------------------------------------------------------

#' Frobenius RMSE / relative disagreement of two same-shape arrays
#' @keywords internal
#' @noRd
.rmse_arr <- function(A, B) {
  stopifnot(
    identical(dim(A), dim(B)) ||
      (length(dim(A)) == 0L &&
        length(A) == length(B))
  )
  sqrt(mean((A - B)^2))
}

#' Frobenius magnitude of a matrix or numeric vector
#' @keywords internal
#' @noRd
.frob_mag <- function(A) sqrt(mean(A^2))

#' Diagonal of a square matrix as a named numeric vector
#' @keywords internal
#' @noRd
.diag_named <- function(M) {
  d <- diag(M)
  names(d) <- rownames(M)
  d
}

#' Pull a one-element formula slot from the ${\tt covstructs}$ list of a fit
#'
#' Identifies which component (phylo or non-phylo) currently contains a
#' two-psi decomposition (a folded `phylo_latent(..., unique = TRUE)`, or a
#' folded `latent(..., unique = TRUE)` / standalone `indep()` at the cluster
#' tier). Used by the cross-check diagnostics to confirm the supplied fit
#' really is a two-psi fit.
#'
#' @keywords internal
#' @noRd
.is_two_psi_fit <- function(fit) {
  if (!inherits(fit, "gllvmTMB_multi")) {
    return(FALSE)
  }
  has_phy_pair <- isTRUE(fit$use$phylo_rr) && isTRUE(fit$use$phylo_diag)
  ## "Phylo-only two-psi" is allowed: phylo_latent + phylo_unique with no
  ## non-phylo unique() term. The non-phy side may sit at the cluster
  ## tier (unique(... | species)) or at unit/unit_obs level. We accept
  ## any of these as long as phy_pair is present.
  has_phy_pair
}

#' Build the data frame, family, and grouping spec to refit a two-psi dataset
#' under a different covstruct intent.
#'
#' Pulls everything the diagnostic needs from `fit_two_psi` so the call to
#' [gllvmTMB()] for the alternative fit reuses the same likelihood,
#' family, link, units, and phylogeny.
#'
#' @keywords internal
#' @noRd
.refit_inputs <- function(fit_two_psi) {
  .structured_rho_refit_assert(fit_two_psi, "two-Psi comparison")
  if (!inherits(fit_two_psi, "gllvmTMB_multi")) {
    .gllvmTMB_abort_not_multi_fit(fit_two_psi)
  }
  if (!.is_two_psi_fit(fit_two_psi)) {
    cli::cli_abort(c(
      "{.arg fit_two_psi} does not look like a joint two-psi fit.",
      "i" = "Expected a folded {.code phylo_latent(species, d = K, unique = TRUE)} term in the formula.",
      ">" = "Refit with both terms before calling the cross-check."
    ))
  }
  ## phylo_vcv / phylo_tree are stored on the fit (R/fit-multi.R after
  ## Phase C). Older fits that lack them must be supplied via the
  ## `phylo_vcv` argument of the diagnostic; we surface a clear error.
  phylo_vcv <- fit_two_psi$phylo_vcv
  phylo_tree <- fit_two_psi$phylo_tree
  if (is.null(phylo_vcv) && is.null(phylo_tree)) {
    cli::cli_abort(c(
      "Could not find {.code phylo_vcv} or {.code phylo_tree} on the fit object.",
      "i" = "The diagnostic refits the data with {.fn phylo_dep}/{.fn phylo_indep}; that requires the phylogenetic correlation matrix or tree the original fit used.",
      ">" = "Either refit {.arg fit_two_psi} with the current package version (which stores them automatically), or pass {.arg phylo_vcv}/{.arg phylo_tree} to the diagnostic."
    ))
  }
  list(
    data = fit_two_psi$data,
    family = fit_two_psi$family,
    trait = fit_two_psi$trait_col,
    unit = fit_two_psi$unit_col,
    unit_obs = fit_two_psi$unit_obs_col,
    cluster = fit_two_psi$cluster_col %||% fit_two_psi$species_col,
    phylo_vcv = phylo_vcv,
    phylo_tree = phylo_tree
  )
}

#' Extract joint two-psi Sigma_phy and Sigma_non implied by Lambda Lambda^T + Psi
#'
#' For Sigma_phy: this is the implied phylogenetic covariance from the
#' joint fit, computed as `Lambda_phy %*% t(Lambda_phy) + Psi_phy`.
#' Pulls from `extract_Sigma(fit, level = "phy", part = "total",
#' link_residual = "none")` so the comparison is on the latent-scale
#' covariance the engine actually fit (no link-residual correction
#' added; the `dep`/`indep` baseline does not have it either).
#'
#' For Sigma_non: pulls from the cluster tier when the joint fit places
#' the non-phylo unique on the species column (legacy two-psi layout),
#' otherwise from the B (between-unit) tier.
#'
#' @keywords internal
#' @noRd
.joint_two_psi_sigmas <- function(fit_two_psi) {
  T_n <- fit_two_psi$n_traits
  trait_names <- levels(fit_two_psi$data[[fit_two_psi$trait_col]])
  ## Phylogenetic implied total
  phy_total <- suppressMessages(
    extract_Sigma(
      fit_two_psi,
      level = "phy",
      part = "total",
      link_residual = "none"
    )
  )
  if (is.null(phy_total$Sigma)) {
    cli::cli_abort("Internal: cannot extract Sigma_phy from the two-psi fit.")
  }
  Sigma_phy <- phy_total$Sigma
  ## Non-phylogenetic side. Two-psi layouts in the wild:
  ##  * cluster tier:             `indep(0 + trait | species)`
  ##  * unit-tier (functional bio): `unique(0 + trait | site_species)`
  ##  * paired with `latent + unique` at unit level
  ## Prefer cluster tier first if available.
  Sigma_non <- NULL
  if (isTRUE(fit_two_psi$use$diag_species)) {
    ## phylo_unique with cluster grouping; pull from level = "cluster"
    cl <- suppressMessages(extract_Sigma(
      fit_two_psi,
      level = "cluster",
      part = "total",
      link_residual = "none"
    ))
    if (!is.null(cl$Sigma)) Sigma_non <- cl$Sigma
  }
  if (
    is.null(Sigma_non) &&
      (isTRUE(fit_two_psi$use$rr_B) || isTRUE(fit_two_psi$use$diag_B))
  ) {
    bb <- suppressMessages(extract_Sigma(
      fit_two_psi,
      level = "unit",
      part = "total",
      link_residual = "none"
    ))
    if (!is.null(bb$Sigma)) Sigma_non <- bb$Sigma
  }
  if (
    is.null(Sigma_non) &&
      (isTRUE(fit_two_psi$use$rr_W) || isTRUE(fit_two_psi$use$diag_W))
  ) {
    ww <- suppressMessages(extract_Sigma(
      fit_two_psi,
      level = "unit_obs",
      part = "total",
      link_residual = "none"
    ))
    if (!is.null(ww$Sigma)) Sigma_non <- ww$Sigma
  }
  ## No non-phylo tier in the joint model: leave Sigma_non NULL so the
  ## cross-check skips that component (#609). Fabricating a zero here made the
  ## baseline -- which always appends a non-phylo term -- look like a ~100%
  ## disagreement and spuriously flagged phylo-only two-psi fits.
  list(Sigma_phy = Sigma_phy, Sigma_non = Sigma_non, trait_names = trait_names)
}

#' Build the formula for the alternative cross-check fit
#'
#' Replaces the user's two-psi formula with one of:
#'   - `phylo_dep + dep` (full unstructured)
#'   - `phylo_indep + indep` (per-trait diagonal, marginal-only)
#'
#' The fixed-effect part (everything outside covstruct keywords) is
#' preserved verbatim from `fit_two_psi$formula`.
#'
#' @keywords internal
#' @noRd
.alt_formula <- function(fit_two_psi, kind = c("dep", "indep"), inputs) {
  kind <- match.arg(kind)
  ## fit_two_psi$formula is the parsed FIXED-EFFECT-ONLY formula (covstruct
  ## terms have been stripped). We append the alternative covstruct
  ## terms.
  fixed <- fit_two_psi$formula
  ## Build new RHS = fixed RHS + alt covstructs
  fixed_rhs <- fixed[[length(fixed)]]
  species_sym <- as.name(inputs$cluster)
  if (kind == "dep") {
    phy_term <- substitute(phylo_dep(0 + trait | sp), list(sp = species_sym))
    non_term <- substitute(dep(0 + trait | sp), list(sp = species_sym))
  } else {
    phy_term <- substitute(phylo_indep(0 + trait | sp), list(sp = species_sym))
    non_term <- substitute(indep(0 + trait | sp), list(sp = species_sym))
  }
  ## Replace `trait` symbol in the templated terms with the actual
  ## trait column name (usually "trait" but the user can override).
  trait_sym <- as.name(inputs$trait)
  swap_trait <- function(e) {
    if (is.name(e) && identical(as.character(e), "trait")) {
      return(trait_sym)
    }
    if (is.call(e)) {
      for (i in seq_along(e)[-1L]) {
        e[[i]] <- swap_trait(e[[i]])
      }
    }
    e
  }
  phy_term <- swap_trait(phy_term)
  non_term <- swap_trait(non_term)
  new_rhs <- call("+", call("+", fixed_rhs, phy_term), non_term)
  ## Reassemble the formula
  out <- fixed
  out[[length(out)]] <- new_rhs
  out
}

#' Put the stored phylogeny inside the generated phylo_*() term (#1568).
#'
#' A global `phylo_vcv` / `phylo_tree` argument still fits, but it prints
#' the once-per-session deprecation on every fresh session. The matrices
#' live in a child of the formula environment so the parser can evaluate
#' `vcv =` / `tree =` without splicing a large matrix into the call.
#'
#' @keywords internal
#' @noRd
.attach_refit_phylo <- function(formula, phylo_tree, phylo_vcv) {
  if (is.null(phylo_tree) && is.null(phylo_vcv)) {
    return(formula)
  }
  parent <- environment(formula)
  if (is.null(parent)) parent <- globalenv()
  env <- new.env(parent = parent)
  if (!is.null(phylo_tree)) env$.refit_phylo_tree <- phylo_tree
  if (!is.null(phylo_vcv)) env$.refit_phylo_vcv <- phylo_vcv
  inject <- function(e) {
    if (!is.call(e)) return(e)
    fn <- if (is.name(e[[1L]])) as.character(e[[1L]]) else ""
    if (fn %in% c("phylo_dep", "phylo_indep")) {
      if (!is.null(phylo_tree)) e$tree <- as.name(".refit_phylo_tree")
      if (!is.null(phylo_vcv)) e$vcv <- as.name(".refit_phylo_vcv")
      return(e)
    }
    for (i in seq_along(e)[-1L]) e[[i]] <- inject(e[[i]])
    e
  }
  formula[[length(formula)]] <- inject(formula[[length(formula)]])
  environment(formula) <- env
  formula
}

#' Refit `fit_two_psi`'s data under the alt covstruct
#'
#' Wraps [gllvmTMB()] with the same family, units, and phylogeny as the
#' original two-psi fit. Errors are captured and returned as `NULL` so
#' the diagnostic can flag a refit failure rather than crash.
#'
#' @keywords internal
#' @noRd
.refit_alt <- function(
  fit_two_psi,
  kind = c("dep", "indep"),
  inputs,
  silent = TRUE
) {
  kind <- match.arg(kind)
  alt_form <- .attach_refit_phylo(
    .alt_formula(fit_two_psi, kind, inputs),
    inputs$phylo_tree,
    inputs$phylo_vcv
  )
  call_args <- list(
    formula = alt_form,
    data = inputs$data,
    trait = inputs$trait,
    unit = inputs$unit,
    cluster = inputs$cluster,
    family = inputs$family,
    known_sigma_eps = fit_two_psi$known_sigma_eps,
    silent = silent
  )
  ## The generated alt formulas group by the cluster column only, so pass
  ## unit_obs just when the formula actually uses that column (#1568).
  if (!is.null(inputs$unit_obs) && inputs$unit_obs %in% all.vars(alt_form)) {
    call_args$unit_obs <- inputs$unit_obs
  }
  ## The two-Psi fit has already warned about exact copies of rows.
  tryCatch(.gllvmTMB_no_copy_warning(do.call(gllvmTMB, call_args)), error = function(e) {
    cli::cli_warn(c(
      "Refit under {.code {kind}} covstruct failed: {.val {conditionMessage(e)}}.",
      "i" = "The cross-check returns {.code NULL} for this side. The refit may have failed because of a layout or data restriction as well as numerical trouble, so read the message above before drawing a conclusion; this is not a clean disagreement."
    ))
    NULL
  })
}

#' Pull Sigma_phy and Sigma_non from the alternative fit
#'
#' For both `phylo_dep + dep` and `phylo_indep + indep` the Sigma_phy
#' lives at level `"phy"` and Sigma_non lives at the cluster tier
#' (legacy two-psi layout). All four use cases reduce to the same
#' extraction; the difference is only how many free parameters were
#' estimated.
#'
#' @keywords internal
#' @noRd
.alt_sigmas <- function(fit_alt) {
  if (is.null(fit_alt)) {
    return(list(Sigma_phy = NULL, Sigma_non = NULL))
  }
  phy <- suppressMessages(extract_Sigma(
    fit_alt,
    level = "phy",
    part = "total",
    link_residual = "none"
  ))
  Sigma_phy <- if (!is.null(phy)) phy$Sigma else NULL
  ## Non-phylo: indep/dep terms with `g = species` deposit into the
  ## cluster slot (use$diag_species) for indep, or rr_B / diag_B for
  ## dep with grouping = unit. Try cluster, then B, then W.
  Sigma_non <- NULL
  if (isTRUE(fit_alt$use$diag_species)) {
    cl <- suppressMessages(extract_Sigma(
      fit_alt,
      level = "cluster",
      part = "total",
      link_residual = "none"
    ))
    if (!is.null(cl)) Sigma_non <- cl$Sigma
  }
  if (
    is.null(Sigma_non) &&
      (isTRUE(fit_alt$use$rr_B) || isTRUE(fit_alt$use$diag_B))
  ) {
    bb <- suppressMessages(extract_Sigma(
      fit_alt,
      level = "unit",
      part = "total",
      link_residual = "none"
    ))
    if (!is.null(bb)) Sigma_non <- bb$Sigma
  }
  list(Sigma_phy = Sigma_phy, Sigma_non = Sigma_non)
}

## ---- Likelihood-ratio comparison (#1571) -----------------------------

#' Likelihood-ratio comparison of the paired fit and its refit
#'
#' The `dep` refit contains the paired fit (rank-d + diagonal inside an
#' unstructured covariance), so the paired fit is the reduced model. The
#' `indep` refit is the reverse: it is the paired fit with the shared
#' loadings set to zero, so the paired fit is the full model. Returns one
#' row; the statistics are `NA` when the refit failed, when the two fits
#' are not nested (a phylo-only paired fit lacks the non-phylogenetic term
#' the refit always adds), when a log-likelihood is unavailable, or when
#' the full model has no more parameters than the reduced one.
#'
#' @keywords internal
#' @noRd
.two_psi_lrt <- function(fit_joint, fit_alt, joint_sigma_non, alt_is_full) {
  out <- data.frame(
    loglik_joint = NA_real_,
    loglik_alt = NA_real_,
    chi2 = NA_real_,
    df = NA_real_,
    p_value = NA_real_
  )
  if (is.null(fit_alt) || is.null(joint_sigma_non)) {
    return(out)
  }
  ll_joint <- tryCatch(stats::logLik(fit_joint), error = function(e) NULL)
  ll_alt <- tryCatch(stats::logLik(fit_alt), error = function(e) NULL)
  if (is.null(ll_joint) || is.null(ll_alt)) {
    return(out)
  }
  out$loglik_joint <- as.numeric(ll_joint)
  out$loglik_alt <- as.numeric(ll_alt)
  full <- if (alt_is_full) ll_alt else ll_joint
  reduced <- if (alt_is_full) ll_joint else ll_alt
  out$chi2 <- 2 * (as.numeric(full) - as.numeric(reduced))
  out$df <- attr(full, "df") - attr(reduced, "df")
  if (is.finite(out$chi2) && is.finite(out$df) && out$df > 0) {
    ## A negative statistic is optimiser noise: use 0 for the p-value.
    out$p_value <- stats::pchisq(max(out$chi2, 0), df = out$df, lower.tail = FALSE)
  }
  out
}

## Boundary flags of the two fits (#1732). A variance estimated at zero can
## still come with pdHess = TRUE, so the LR test's chi-square reference is
## unreliable; list the flags and say so once.
.two_psi_boundary <- function(fit_joint, fit_alt) {
  flags_of <- function(f) {
    if (is.null(f)) {
      return(character(0))
    }
    tryCatch(.gllvmTMB_boundary_flags(f), error = function(e) character(0))
  }
  out <- list(joint = flags_of(fit_joint), alt = flags_of(fit_alt))
  if (length(out$joint) > 0L || length(out$alt) > 0L) {
    cli::cli_inform(c(
      "i" = "A fit sits on a boundary, so the likelihood-ratio {.field p_value} is unreliable even when {.code pdHess} is {.code TRUE}.",
      "i" = "Boundary flags: {.field joint} {.val {out$joint}}; {.field refit} {.val {out$alt}}. See {.field boundary}."
    ))
  }
  out
}

## ---- compare_dep_vs_two_psi (canonical) -------------------------------

#' Canonical likelihood-based cross-check for the paired phylogenetic decomposition
#'
#' Refits the user's data with full unstructured T x T phylogenetic and
#' non-phylogenetic trait covariances (`phylo_dep + dep`) using the same
#' engine, family, link, and unit / cluster grouping as the supplied
#' two-psi fit. Compares the joint two-psi fit's implied
#' \eqn{\boldsymbol\Sigma_{\mathrm{phy}} = \boldsymbol\Lambda_{\mathrm{phy}}\boldsymbol\Lambda_{\mathrm{phy}}^\top + \boldsymbol\Psi_{\mathrm{phy}}}
#' (and the analogous \eqn{\boldsymbol\Sigma_{\mathrm{non}}}) against
#' the unstructured baseline. Per-component RMSE plus a `flag` field
#' (`TRUE` when any component disagrees beyond `threshold`). A flag means
#' the two fits disagree; it does not show that the paired two-psi model
#' is wrong or not identified.
#'
#' Conceptual basis: Williams et al. (2025) bioRxiv 2025.12.20.695312
#' Eq. 3, generalised across traits. The unstructured fit has
#' \eqn{T(T+1)/2} free parameters per tier and is the strongest available
#' benchmark for the implied total covariance. Agreement between the two
#' fits is reassuring. Disagreement is a prompt to look further, not a
#' verdict: the more flexible baseline estimates many more parameters
#' (for example non-phylogenetic off-diagonals whose true value may be 0)
#' and carries its own sampling noise at realistic species counts. In
#' simulations from the paired model itself (T = 3, d = 1; see issue 1571),
#' the default threshold flagged nearly every dataset: 24/24 seeds at 64
#' species, 4/4 at 128 and 3/4 at 256, with the paired fit usually closer
#' to the true non-phylogenetic Sigma than the baseline. The `0.10`
#' default of `threshold` is therefore **not calibrated**; treat a flag as
#' a comparison to inspect, for example by checking the boundary and
#' convergence diagnostics of both fits.
#'
#' The `lrt` component is the likelihood-based comparison: because the paired
#' fit is nested in the unstructured refit, it reports their
#' likelihood-ratio test, which accounts for the refit's many extra
#' parameters. `rel_disagreement` and `flag` are kept as descriptive
#' summaries only.
#'
#' The cross-check separates three questions:
#'
#' \describe{
#'   \item{Level 1: can we fit?}{Both fits converged.}
#'   \item{Level 2: total Sigma_phy and Sigma_non agree?}{This diagnostic
#'     answers Level 2 directly. The two estimators target the SAME
#'     total covariance with different parameterisations, so agreement
#'     is what is compared (see the caveat above).}
#'   \item{Level 3: split into Lambda Lambda^T + Psi?}{Diagnostic
#'     does not test Level 3 directly; Level 2 agreement is the
#'     pre-requisite for Level 3 to be meaningful.}
#' }
#'
#' Computational scope: tractable for T <= ~30. For larger T, prefer
#' [compare_indep_vs_two_psi()].
#'
#' @param fit_two_psi A joint two-psi fit returned by [gllvmTMB()], e.g.
#'   one produced by `gllvmTMB(value ~ 0 + trait + phylo_latent(species, d = K_phy, unique = TRUE) +
#'             indep(0 + trait | species), ...)`.
#'   The cross-check refits the same data and family with
#'   `phylo_dep + dep` and compares.
#' @param threshold Numeric (default `0.10`): relative-disagreement
#'   threshold (Frobenius RMSE / Frobenius magnitude of the unstructured
#'   estimate) above which a component is flagged. The default is not
#'   calibrated: it flags most datasets simulated from the paired model
#'   itself at realistic species counts, so a flag marks disagreement
#'   only.
#' @param phylo_vcv,phylo_tree Optional. The phylogenetic correlation
#'   matrix or `ape::phylo` tree, only needed if `fit_two_psi` was
#'   produced by an older package version that did not store the
#'   phylogeny on the fit. Default is to recover them from the fit
#'   (`fit_two_psi$phylo_vcv` / `fit_two_psi$phylo_tree`).
#'
#' @return A list with components:
#' \describe{
#'   \item{`joint`}{The two-psi fit's implied `Sigma_phy` and `Sigma_non`
#'     (T x T matrices).}
#'   \item{`dep`}{The unstructured `phylo_dep + dep` baseline's implied
#'     `Sigma_phy` and `Sigma_non` (T x T matrices). May contain `NULL`
#'     entries if the alt fit failed.}
#'   \item{`agreement`}{Data frame with rows for `Sigma_phy` and
#'     `Sigma_non`, columns `rmse` (Frobenius RMSE between joint and
#'     dep), `dep_mag` (Frobenius magnitude of the dep estimate),
#'     `rel_disagreement` (`rmse / dep_mag`), and `flag`
#'     (`rel_disagreement > threshold`, or `NA` when the alt refit
#'     failed so the component could not be tested).}
#'   \item{`flag`}{Logical: `TRUE` if any component is flagged, `FALSE`
#'     if all tested components agreed, `NA` if nothing could be tested
#'     (distinguishes agreement from a failed refit).}
#'   \item{`threshold`}{The threshold used.}
#'   \item{`lrt`}{One-row data frame: the likelihood-ratio test of the
#'     paired fit against the unstructured refit, which contains it.
#'     Columns `loglik_joint`, `loglik_alt`, `chi2` (twice the
#'     log-likelihood gain of the refit), `df` (the refit's extra free
#'     parameters) and `p_value` (upper tail of a chi-square with `df`
#'     degrees of freedom). All `NA` when the refit failed, when
#'     `fit_two_psi` has no non-phylogenetic term (the refit always adds
#'     one, so the fits are not nested) or when a log-likelihood is
#'     unavailable. The chi-square reference is approximate because the
#'     paired model sits on a reduced-rank and variance boundary of the
#'     unstructured one; use `p_value` as a guide, after checking
#'     `alt_fit$opt$convergence`. `rel_disagreement` and `flag` stay as
#'     descriptive summaries; the likelihood ratio is the comparison that
#'     accounts for the refit's extra flexibility.}
#'   \item{`boundary`}{List with character vectors `joint` and `alt`: the
#'     boundary flags of the paired fit and of the refit (from
#'     [gllvmTMB_diagnose()], for example `"near_zero_sd_B"`). A variance
#'     estimated at zero can still report `pdHess = TRUE`. When either
#'     vector is non-empty the chi-square reference of the `lrt` is
#'     unreliable, because the null value lies on the edge of the
#'     parameter space; read `p_value` as a rough guide only. The
#'     function also prints a one-line note in that case.}
#'   \item{`alt_fit`}{The refit `gllvmTMB_multi` object (or `NULL` on
#'     failure), retained so users can inspect convergence and pull
#'     other extractor outputs.}
#' }
#'
#' @references
#' Williams, M. J., McGillycuddy, M., Drobniak, S. M., Bolker, B. M.,
#' Warton, D. I., & Nakagawa, S. (2025). Fast phylogenetic generalised
#' linear mixed-effects modelling using the glmmTMB R package.
#' \emph{bioRxiv} 2025.12.20.695312.
#' \doi{10.64898/2025.12.20.695312}
#'
#' Hadfield, J. D. & Nakagawa, S. (2010). General quantitative genetic
#' methods for comparative biology: phylogenies, taxonomies and multi-
#' trait models for continuous and categorical characters.
#' \emph{Journal of Evolutionary Biology} 23, 494-508.
#' \doi{10.1111/j.1420-9101.2009.01915.x}
#'
#' Meyer, K. & Kirkpatrick, M. (2008). Perils of parsimony: properties
#' of reduced-rank estimates of genetic covariance matrices.
#' \emph{Genetics} 180, 1153-1166. \doi{10.1534/genetics.108.090159}
#'
#' Felsenstein, J. (2005). Using the quantitative genetic threshold
#' model for inferences between and within species.
#' \emph{Philosophical Transactions of the Royal Society B} 360,
#' 1427-1434. \doi{10.1098/rstb.2005.1669}
#'
#' Felsenstein, J. (2012). A comparative method for both discrete and
#' continuous characters using the threshold model.
#' \emph{American Naturalist} 179, 145-156. \doi{10.1086/663681}
#'
#' @seealso [compare_indep_vs_two_psi()] for the cheap diagonal fallback
#'   when T is large; [extract_Sigma()] for the underlying covariance
#'   extractor.
#'
#' @export
#' @examples
#' set.seed(18)
#' ## A balanced phylogeny of 64 species, built in base R: six rounds of
#' ## evenly spaced splits. Two species' phylogenetic correlation is the
#' ## share of the tree's depth they spent as one lineage (5/6 for sister
#' ## species, 0 for species on opposite sides of the root).
#' n_sp <- 64
#' Cphy <- matrix(0, n_sp, n_sp)
#' for (level in 1:6) {
#'   clade <- (seq_len(n_sp) - 1) %/% 2^(6 - level)
#'   Cphy <- Cphy + outer(clade, clade, "==") / 6
#' }
#' sp <- paste0("sp", seq_len(n_sp))
#' dimnames(Cphy) <- list(sp, sp)
#'
#' ## Three traits. A species' value for each trait is the sum of a shared
#' ## phylogenetic factor (with a trait-specific loading), a trait-specific
#' ## phylogenetic effect and a non-phylogenetic species effect. Three
#' ## individuals are measured per species, so these species effects can be
#' ## told apart from measurement noise.
#' L <- t(chol(Cphy))  # turns independent draws into tree-correlated ones
#' phy <- outer(drop(L %*% rnorm(n_sp)), c(0.8, 0.6, -0.5)) +
#'   L %*% matrix(rnorm(n_sp * 3, sd = 0.6), n_sp, 3)
#' non <- matrix(rnorm(n_sp * 3, sd = 0.5), n_sp, 3)
#' df <- expand.grid(trait = c("t1", "t2", "t3"), individual = 1:3,
#'                   species = sp)
#' idx <- cbind(match(df$species, sp), as.integer(df$trait))
#' df$value <- phy[idx] + non[idx] + rnorm(nrow(df), sd = 0.5)
#'
#' ## The paired ("two-psi") fit: the phylogenetic covariance is one shared
#' ## factor plus trait-specific phylogenetic variances; the
#' ## non-phylogenetic species variances are independent across traits.
#' fit <- gllvmTMB(
#'   value ~ 0 + trait +
#'     phylo_latent(species, d = 1, unique = TRUE, vcv = Cphy) +
#'     indep(0 + trait | species),
#'   data = df, trait = "trait", unit = "species", cluster = "species"
#' )
#'
#' ## Refit with unrestricted phylogenetic and non-phylogenetic covariances
#' ## (phylo_dep + dep) and compare the two fits' covariance matrices.
#' check <- compare_dep_vs_two_psi(fit)
#' check$alt_fit$opt$convergence  # 0 means the refit converged
#' ## rel_disagreement is the gap between the two fits relative to the size
#' ## of the unrestricted estimate; flag marks gaps above `threshold`
#' ## (0.10 by default).
#' check$agreement
#' check$flag
#' ## Both components are flagged here, even though the data were simulated
#' ## from the paired model itself. The unrestricted refit gains little
#' ## log-likelihood for its three extra parameters, yet it splits the trait
#' ## covariance differently between the phylogenetic and non-phylogenetic
#' ## parts: with 64 species the data only loosely determine that split.
#' ## So a flag means the two fits disagree; on its own it does not show
#' ## that the paired model is wrong.
#' c(two_psi = logLik(fit), unrestricted = logLik(check$alt_fit))
#' ## The likelihood-ratio test of the two fits (the unrestricted refit
#' ## contains the paired fit); this accounts for its extra parameters.
#' check$lrt
#' check$joint$Sigma_phy  # paired fit
#' check$dep$Sigma_phy    # unrestricted refit
compare_dep_vs_two_psi <- function(
  fit_two_psi,
  threshold = 0.10,
  phylo_vcv = NULL,
  phylo_tree = NULL
) {
  inputs <- .refit_inputs(fit_two_psi)
  if (!is.null(phylo_vcv)) {
    inputs$phylo_vcv <- phylo_vcv
  }
  if (!is.null(phylo_tree)) {
    inputs$phylo_tree <- phylo_tree
  }

  ## The `dep(0 + trait | cluster)` refit registers at the unit tier, so it
  ## needs `unit == cluster` (#1572). Refuse the layout up front instead of
  ## reporting the structural refusal as an unstable fit.
  if (!identical(inputs$unit, inputs$cluster)) {
    cli::cli_abort(
      c(
        "{.fn compare_dep_vs_two_psi} needs {.code unit} and {.code cluster} to be the same column.",
        "x" = "This fit has {.code unit = {.val {inputs$unit}}} and {.code cluster = {.val {inputs$cluster}}}.",
        "i" = "The full unstructured {.fn dep} refit cannot be placed at the {.val {inputs$cluster}} level when the unit is a different column.",
        ">" = "Use {.fn compare_indep_vs_two_psi}, which supports this layout, or refit with {.code unit = {.val {inputs$cluster}}}."
      ),
      class = "gllvmTMB_two_psi_unit_cluster"
    )
  }

  joint <- .joint_two_psi_sigmas(fit_two_psi)
  fit_alt <- .refit_alt(fit_two_psi, kind = "dep", inputs = inputs)
  alt <- .alt_sigmas(fit_alt)

  ## Per-component Frobenius RMSE and relative disagreement
  if (!is.null(alt$Sigma_phy)) {
    nm <- intersect(rownames(alt$Sigma_phy), rownames(joint$Sigma_phy))
    A <- joint$Sigma_phy[nm, nm, drop = FALSE]
    B <- alt$Sigma_phy[nm, nm, drop = FALSE]
    rmse_phy <- .rmse_arr(A, B)
    mag_phy <- .frob_mag(B)
  } else {
    rmse_phy <- NA_real_
    mag_phy <- NA_real_
  }
  if (!is.null(alt$Sigma_non) && !is.null(joint$Sigma_non)) {
    nm <- intersect(rownames(alt$Sigma_non), rownames(joint$Sigma_non))
    A <- joint$Sigma_non[nm, nm, drop = FALSE]
    B <- alt$Sigma_non[nm, nm, drop = FALSE]
    rmse_non <- .rmse_arr(A, B)
    mag_non <- .frob_mag(B)
  } else {
    rmse_non <- NA_real_
    mag_non <- NA_real_
  }

  agreement <- data.frame(
    component = c("Sigma_phy", "Sigma_non"),
    rmse = c(rmse_phy, rmse_non),
    dep_mag = c(mag_phy, mag_non),
    rel_disagreement = c(
      if (is.finite(mag_phy) && mag_phy > 0) rmse_phy / mag_phy else NA_real_,
      if (is.finite(mag_non) && mag_non > 0) rmse_non / mag_non else NA_real_
    ),
    stringsAsFactors = FALSE
  )
  ## NA (not FALSE) when a component could not be tested (the alt refit
  ## failed, so rel_disagreement is NA): FALSE must mean "tested and
  ## agreed", never "refit failed".
  agreement$flag <- ifelse(
    is.na(agreement$rel_disagreement),
    NA,
    agreement$rel_disagreement > threshold
  )

  list(
    joint = joint,
    dep = alt,
    agreement = agreement,
    flag = if (all(is.na(agreement$flag))) {
      NA
    } else {
      any(agreement$flag, na.rm = TRUE)
    },
    threshold = threshold,
    lrt = .two_psi_lrt(
      fit_two_psi, fit_alt, joint$Sigma_non, alt_is_full = TRUE
    ),
    boundary = .two_psi_boundary(fit_two_psi, fit_alt),
    alt_fit = fit_alt
  )
}

## ---- compare_indep_vs_two_psi (cheap fallback) ------------------------

#' Cheap diagonal cross-check for the paired phylogenetic decomposition (large T)
#'
#' Refits the user's data with `phylo_indep + indep` -- a stacked
#' multivariate generalisation of T univariate phylogenetic GLMMs in
#' the spirit of Williams et al. (2025) Eq. 3 -- using the same engine,
#' family, link, and grouping as the supplied two-psi fit. Compares the
#' per-trait diagonals of the joint two-psi fit's implied
#' \eqn{\boldsymbol\Sigma_{\mathrm{phy}}} (and \eqn{\boldsymbol\Sigma_{\mathrm{non}}})
#' against the marginal-only baseline. Tests **only** the diagonals
#' (cheap); does not test the off-diagonal cross-trait covariances.
#'
#' Use this diagnostic when T is large (T \eqn{\geq} 30) and the
#' unstructured fit needed by [compare_dep_vs_two_psi()] is intractable.
#' Otherwise prefer [compare_dep_vs_two_psi()] (gold standard).
#'
#' Cross-check intent: the per-trait diagonals are the simplest summary
#' the joint two-psi fit and the marginal baseline both target. A flag
#' means the two fits disagree beyond `threshold`; it does not show that
#' the paired model is wrong. The baseline carries its own sampling noise
#' and the `0.10` default is not calibrated (on the issue 1571
#' simulations from the paired model, this check also flagged, with
#' `rel_disagreement` of 0.24 and 0.16 for the two components at seed 18).
#'
#' @inheritParams compare_dep_vs_two_psi
#'
#' @return A list with components:
#' \describe{
#'   \item{`joint`}{Joint two-psi fit's implied `diag(Sigma_phy)` and
#'     `diag(Sigma_non)` (named numeric vectors of length T).}
#'   \item{`indep`}{The marginal-only baseline's `diag(Sigma_phy)` and
#'     `diag(Sigma_non)` (same shape; may contain `NULL` if alt fit
#'     failed).}
#'   \item{`agreement`}{Data frame with rows for `Sigma_phy_diag` and
#'     `Sigma_non_diag`, columns `rmse`, `indep_mag`,
#'     `rel_disagreement`, and `flag`.}
#'   \item{`flag`, `threshold`, `alt_fit`}{As in
#'     [compare_dep_vs_two_psi()].}
#'   \item{`lrt`}{One-row data frame with the same columns as in
#'     [compare_dep_vs_two_psi()], but the direction is reversed: the
#'     `phylo_indep + indep` refit is the paired fit with its shared
#'     loadings set to zero, so the paired fit is the larger model. `chi2`
#'     is twice the log-likelihood gain of the paired fit over the refit
#'     and `df` its extra free parameters. A small `p_value` means the
#'     shared loadings improve the fit. The chi-square reference is
#'     approximate, because the loadings are not identified under the
#'     refit.}
#'   \item{`boundary`}{As in [compare_dep_vs_two_psi()].}
#' }
#'
#' @references
#' Williams, M. J., McGillycuddy, M., Drobniak, S. M., Bolker, B. M.,
#' Warton, D. I., & Nakagawa, S. (2025). Fast phylogenetic generalised
#' linear mixed-effects modelling using the glmmTMB R package.
#' \emph{bioRxiv} 2025.12.20.695312.
#' \doi{10.64898/2025.12.20.695312}
#'
#' @seealso [compare_dep_vs_two_psi()] (canonical, full Sigma);
#'   [extract_Sigma()].
#'
#' @export
#' @examples
#' set.seed(18)
#' ## A balanced phylogeny of 64 species, built in base R: six rounds of
#' ## evenly spaced splits. Two species' phylogenetic correlation is the
#' ## share of the tree's depth they spent as one lineage (5/6 for sister
#' ## species, 0 for species on opposite sides of the root).
#' n_sp <- 64
#' Cphy <- matrix(0, n_sp, n_sp)
#' for (level in 1:6) {
#'   clade <- (seq_len(n_sp) - 1) %/% 2^(6 - level)
#'   Cphy <- Cphy + outer(clade, clade, "==") / 6
#' }
#' sp <- paste0("sp", seq_len(n_sp))
#' dimnames(Cphy) <- list(sp, sp)
#'
#' ## Three traits. A species' value for each trait is the sum of a shared
#' ## phylogenetic factor (with a trait-specific loading), a trait-specific
#' ## phylogenetic effect and a non-phylogenetic species effect. Three
#' ## individuals are measured per species, so these species effects can be
#' ## told apart from measurement noise.
#' L <- t(chol(Cphy))  # turns independent draws into tree-correlated ones
#' phy <- outer(drop(L %*% rnorm(n_sp)), c(0.8, 0.6, -0.5)) +
#'   L %*% matrix(rnorm(n_sp * 3, sd = 0.6), n_sp, 3)
#' non <- matrix(rnorm(n_sp * 3, sd = 0.5), n_sp, 3)
#' df <- expand.grid(trait = c("t1", "t2", "t3"), individual = 1:3,
#'                   species = sp)
#' idx <- cbind(match(df$species, sp), as.integer(df$trait))
#' df$value <- phy[idx] + non[idx] + rnorm(nrow(df), sd = 0.5)
#'
#' ## The paired ("two-psi") fit: the phylogenetic covariance is one shared
#' ## factor plus trait-specific phylogenetic variances; the
#' ## non-phylogenetic species variances are independent across traits.
#' fit <- gllvmTMB(
#'   value ~ 0 + trait +
#'     phylo_latent(species, d = 1, unique = TRUE, vcv = Cphy) +
#'     indep(0 + trait | species),
#'   data = df, trait = "trait", unit = "species", cluster = "species"
#' )
#'
#' ## Refit with per-trait variances only (phylo_indep + indep) and compare
#' ## the two fits' per-trait phylogenetic and non-phylogenetic variances.
#' ## This cheap check is meant for fits with many traits, where the
#' ## unrestricted refit of compare_dep_vs_two_psi() is too slow; three
#' ## traits keep the example fast.
#' check <- compare_indep_vs_two_psi(fit)
#' check$alt_fit$opt$convergence  # 0 means the refit converged
#' ## rel_disagreement is the gap between the two fits relative to the size
#' ## of the per-trait estimates; flag marks gaps above `threshold`
#' ## (0.10 by default).
#' check$agreement
#' check$flag
#' ## Both components are flagged here, even though the data were simulated
#' ## from the paired model itself: with 64 species each trait's
#' ## phylogenetic and non-phylogenetic variances are only loosely
#' ## determined, and the paired fit (which also uses the covariances among
#' ## traits) and this per-trait refit land some way apart. A flag means the
#' ## two fits disagree; on its own it does not show that the paired model
#' ## is wrong. The phylogenetic variances of the two fits:
#' rbind(two_psi = check$joint$Sigma_phy_diag,
#'       per_trait = check$indep$Sigma_phy_diag)
#' ## Likelihood-ratio test: does the paired fit's shared factor improve on
#' ## the per-trait refit?
#' check$lrt
compare_indep_vs_two_psi <- function(
  fit_two_psi,
  threshold = 0.10,
  phylo_vcv = NULL,
  phylo_tree = NULL
) {
  inputs <- .refit_inputs(fit_two_psi)
  if (!is.null(phylo_vcv)) {
    inputs$phylo_vcv <- phylo_vcv
  }
  if (!is.null(phylo_tree)) {
    inputs$phylo_tree <- phylo_tree
  }

  joint_full <- .joint_two_psi_sigmas(fit_two_psi)
  joint_diag_phy <- .diag_named(joint_full$Sigma_phy)
  ## Sigma_non is NULL for a phylo-only two-psi fit (#609); keep it NULL so
  ## the non-phylo component is skipped rather than compared against a
  ## fabricated zero.
  joint_diag_non <- if (!is.null(joint_full$Sigma_non)) {
    .diag_named(joint_full$Sigma_non)
  } else {
    NULL
  }

  fit_alt <- .refit_alt(fit_two_psi, kind = "indep", inputs = inputs)
  alt <- .alt_sigmas(fit_alt)

  alt_diag_phy <- if (!is.null(alt$Sigma_phy)) {
    .diag_named(alt$Sigma_phy)
  } else {
    NULL
  }
  alt_diag_non <- if (!is.null(alt$Sigma_non)) {
    .diag_named(alt$Sigma_non)
  } else {
    NULL
  }

  if (!is.null(alt_diag_phy)) {
    nm <- intersect(names(alt_diag_phy), names(joint_diag_phy))
    rmse_phy <- sqrt(mean((joint_diag_phy[nm] - alt_diag_phy[nm])^2))
    mag_phy <- sqrt(mean(alt_diag_phy[nm]^2))
  } else {
    rmse_phy <- NA_real_
    mag_phy <- NA_real_
  }
  if (!is.null(alt_diag_non) && !is.null(joint_diag_non)) {
    nm <- intersect(names(alt_diag_non), names(joint_diag_non))
    rmse_non <- sqrt(mean((joint_diag_non[nm] - alt_diag_non[nm])^2))
    mag_non <- sqrt(mean(alt_diag_non[nm]^2))
  } else {
    rmse_non <- NA_real_
    mag_non <- NA_real_
  }

  agreement <- data.frame(
    component = c("Sigma_phy_diag", "Sigma_non_diag"),
    rmse = c(rmse_phy, rmse_non),
    indep_mag = c(mag_phy, mag_non),
    rel_disagreement = c(
      if (is.finite(mag_phy) && mag_phy > 0) rmse_phy / mag_phy else NA_real_,
      if (is.finite(mag_non) && mag_non > 0) rmse_non / mag_non else NA_real_
    ),
    stringsAsFactors = FALSE
  )
  ## NA (not FALSE) when a component could not be tested (failed alt refit):
  ## FALSE must mean "tested and agreed", never "refit failed".
  agreement$flag <- ifelse(
    is.na(agreement$rel_disagreement),
    NA,
    agreement$rel_disagreement > threshold
  )

  list(
    joint = list(
      Sigma_phy_diag = joint_diag_phy,
      Sigma_non_diag = joint_diag_non
    ),
    indep = list(Sigma_phy_diag = alt_diag_phy, Sigma_non_diag = alt_diag_non),
    agreement = agreement,
    flag = if (all(is.na(agreement$flag))) {
      NA
    } else {
      any(agreement$flag, na.rm = TRUE)
    },
    threshold = threshold,
    lrt = .two_psi_lrt(
      fit_two_psi, fit_alt, joint_full$Sigma_non, alt_is_full = FALSE
    ),
    boundary = .two_psi_boundary(fit_two_psi, fit_alt),
    alt_fit = fit_alt
  )
}
