## Parametric bootstrap CIs for individual entries of the reduced-rank
## loading matrix Lambda from a confirmatory gllvmTMB() fit.
##
## Sits alongside the Wald / Wald-asym (R/loading-ci.R) and the
## profile-likelihood (R/loading-profile.R) paths. The orchestrator
## (Claude session) wires this into `loading_ci(method = "bootstrap")`
## after Lane 1 lands; this file only provides the implementation and
## a small Procrustes helper.
##
## Method:
##   1. Simulate `nsim` replicate response vectors from the fit
##      (reuses `simulate.gllvmTMB_multi()` -- same machinery as
##      `bootstrap_Sigma()`).
##   2. Refit the same formula on each replicate, forwarding the same
##      `lambda_constraint` so the parameter space matches.
##   3. Extract Lambda on each replicate via `getLoadings()`.
##   4. Procrustes-align each replicate's Lambda to the original
##      Lambda_hat -- without this, the bootstrap is just rotation
##      noise (per Mansolf & Reise 2016, Mulaik 2010).
##   5. Compute per-entry percentile CIs.
##
## Pinned entries (the user's `lambda_constraint` fixed values) have
## CI bounds collapsed to the point estimate, matching the convention
## used by the Wald / Wald-asym / profile paths.


#' Procrustes-align a bootstrap loading matrix to the reference Lambda
#'
#' Given a reference loading matrix `L_ref` (T x d) and a bootstrap
#' replicate `L_boot` (T x d), find the orthogonal rotation
#' `Q` (d x d) minimising `|| L_ref - L_boot %*% Q ||_F`. Solution is
#' the standard `svd(t(L_boot) %*% L_ref)` SVD trick. Returns
#' `L_boot %*% Q`.
#'
#' This duplicates the small helper at the top of
#' `R/check-identifiability.R` (`.procrustes_align()`) so this file
#' is self-contained without forcing a cross-file dependency for the
#' orchestrator to wire up. The maths is the same.
#'
#' @keywords internal
#' @noRd
.procrustes_align_lambda <- function(L_boot, L_ref) {
  if (!.loading_valid_matrix(L_boot) || !.loading_valid_matrix(L_ref) ||
      !identical(dim(L_boot), dim(L_ref)))
    cli::cli_abort(c(
      "{.arg L_boot} and {.arg L_ref} must be nonempty finite numeric matrices with identical dimensions.",
      ">" = "Use loading matrices with the same trait and axis ordering."
    ))
  cross <- crossprod(L_boot, L_ref)
  s <- if (all(is.finite(cross)))
    tryCatch(svd(cross), error = function(e) NULL) else NULL
  if (is.null(s) || any(!is.finite(s[["d"]])))
    cli::cli_abort(c(
      "Procrustes alignment could not compute a finite singular value decomposition.",
      ">" = "Check the loading magnitudes or discard the failed bootstrap replicate."
    ))
  Q <- s[["u"]] %*% t(s[["v"]])
  aligned <- L_boot %*% Q
  if (any(!is.finite(aligned)))
    cli::cli_abort(c(
      "Procrustes alignment produced non-finite loadings.",
      ">" = "Check the loading magnitudes or discard the failed bootstrap replicate."
    ))
  aligned
}

.loading_bootstrap_scale_guard <- function(Lambda,
                                           multiplier = 5,
                                           absolute_floor = 2) {
  if (!.loading_valid_matrix(Lambda))
    cli::cli_abort(c(
      "{.arg Lambda} must be a nonempty finite numeric matrix.",
      ">" = "Use the fitted reference loading matrix before screening replicates."
    ))
  if (!.loading_finite_scalar(multiplier) || multiplier <= 0 ||
      !.loading_finite_scalar(absolute_floor) || absolute_floor < 0)
    cli::cli_abort(c(
      "{.arg multiplier} must be positive and {.arg absolute_floor} nonnegative; both must be finite scalars.",
      ">" = "Use a positive multiplier and a finite nonnegative absolute floor."
    ))
  guard <- max(multiplier * max(abs(Lambda)), absolute_floor)
  if (!is.finite(guard))
    cli::cli_abort(c(
      "The bootstrap loading scale guard must be finite.",
      ">" = "Reduce the multiplier or check the magnitude of the fitted loadings."
    ))
  guard
}


#' Parametric bootstrap CI on individual entries of Lambda
#'
#' Internal worker behind `loading_ci(method = "bootstrap")`. Returns a
#' data frame with the same column layout as `loading_ci(method = "wald")`
#' so the orchestrator can drop this in behind a `method == "bootstrap"`
#' branch without further reshaping.
#'
#' @param fit A multi-trait `gllvmTMB()` fit with a confirmatory
#'   `lambda_constraint`.
#' @param level Either `"unit"` or `"unit_obs"` (canonical names).
#' @param entries Reserved for a future `entries` filter; currently
#'   unused (all entries are returned).
#' @param conf_level Confidence level for the percentile CI.
#' @param nsim Number of bootstrap replicates.
#' @param seed Optional RNG seed for reproducibility.
#'
#' @return Data frame with one row per Lambda entry. Columns:
#'   `trait`, `axis`, `estimate`, `se` (NA), `lower`, `upper`,
#'   `method = "bootstrap"`, `loading_scale = "raw"`, `pinned`,
#'   `pd_hessian` (NA),
#'   `ci_status`. Pinned entries: bounds = estimate.
#'
#' @keywords internal
#' @noRd
.loading_ci_bootstrap <- function(fit,
                                  level      = c("unit", "unit_obs"),
                                  entries    = NULL,
                                  conf_level = 0.95,
                                  nsim       = 999L,
                                  seed       = NULL) {
  if (!inherits(fit, "gllvmTMB_multi") || !is.list(fit))
    cli::cli_abort(c(
      "{.code fit} must be a multi-trait {.fun gllvmTMB} fit.",
      ">" = "Use a fitted multivariate gllvmTMB model."
    ))
  .temporal_assert_no_iid_inference(fit, ".loading_ci_bootstrap")
  .structured_rho_refit_assert(fit, ".loading_ci_bootstrap")

  level <- .loading_choice(level, c("unit", "unit_obs"), "level")
  .loading_check_conf_level(conf_level)
  nsim <- .loading_check_count(nsim, "nsim")
  if (!is.null(seed) && (!.loading_finite_scalar(seed) ||
      abs(seed) > .Machine$integer.max || seed != trunc(seed)))
    cli::cli_abort(c(
      "{.arg seed} must be NULL or a single finite integer in the R integer range.",
      ">" = "Use a representable whole-number seed, or NULL to use the current RNG state."
    ))
  internal_level <- .normalise_level(level, arg_name = "level")
  canonical_level <- .canonical_level_name(internal_level)
  inputs <- .loading_fit_matrix(fit, internal_level, "bootstrap")
  Lambda <- inputs[["Lambda"]]

  ## Identifiability gate -- the same gate the Wald paths use.
  M_user <- inputs[["M"]]
  if (is.null(M_user) || sum(!is.na(M_user)) == 0L)
    cli::cli_abort(c(
      "Per-entry bootstrap CIs on {.code Lambda} are well-defined only for confirmatory fits.",
      i = "This fit has no {.code lambda_constraint} pins at level {.val {level}}; {.code Lambda} is identified only up to rotation.",
      ">" = "Build a constraint with {.fn confirmatory_lambda} or {.fn suggest_lambda_constraint} and refit."
    ))

  ## ---- Reference Lambda and labels (shared with Wald path) ----
  n_traits <- nrow(Lambda)
  d        <- ncol(Lambda)
  labels <- .loading_labels(fit, Lambda, M_user)
  axis_names <- labels[["axis"]]
  trait_names <- labels[["trait"]]
  scale_guard <- .loading_bootstrap_scale_guard(Lambda)

  est    <- as.numeric(Lambda)
  pinned <- as.logical(!is.na(M_user))

  ## ---- Simulate response vectors (reuse the parametric simulator) ----
  .gllvmTMB_local_seed(seed)
  Y_sim <- simulate(fit, nsim = nsim)
  if (!is.matrix(Y_sim) || !nrow(Y_sim) || ncol(Y_sim) != nsim)
    cli::cli_abort(c(
      "Internal: {.fn simulate.gllvmTMB_multi} did not return an n x nsim matrix.",
      ">" = "Check the response simulator and the requested replicate count."
    ))

  ## ---- Refit machinery: same approach as bootstrap_Sigma() ----
  response <- .bootstrap_response_setup(fit)
  formula <- response$formula
  trait   <- fit[["trait_col"]]
  site    <- fit[["unit_col"]]
  species <- fit[["species_col"]]
  family  <- if (!is.null(fit[["family_input"]])) fit[["family_input"]] else fit[["family"]]

  ## Auxiliary args to forward: phylo_vcv, mesh, lambda_constraint (the
  ## last is essential -- otherwise the confirmatory pins are dropped
  ## and Lambda would be identified only up to rotation).
  aux <- list(
    weights = response$weights,
    known_sigma_eps = fit[["known_sigma_eps"]],
    missing = response[["missing"]],
    phylo_vcv         = fit[["phylo_vcv"]],
    phylo_tree        = fit[["phylo_tree"]],
    mesh              = fit[["mesh"]],
    lambda_constraint = fit[["lambda_constraint"]]
  )
  aux <- aux[!vapply(aux, is.null, logical(1))]

  ## Allocate a (T * d) x nsim matrix of aligned bootstrap entries.
  boot_entries <- matrix(NA_real_, nrow = n_traits * d, ncol = nsim)
  n_failed <- 0L

  ## Scale guard for the separation-corrupted-refit screen below.
  ## A replicate whose aligned |Lambda| exceeds this threshold is
  ## treated as a numerical-pathology refit (binary probit fits with
  ## sparse / quasi-separated bootstrap data routinely converge to
  ## flat-likelihood regions with inflated Lambda magnitudes -- the
  ## refit is technically convergent and pdHess but its CI contribution
  ## is meaningless). The multiplier catches orders-of-magnitude
  ## inflation, while the floor avoids truncating legitimate percentile
  ## tails when the fitted loading scale is genuinely small.
  ## The reference guard was validated before consuming any RNG state.

  for (b in seq_len(nsim)) {
    dat <- .bootstrap_response_data(response, Y_sim[, b])
    call_args <- c(
      list(
        formula = formula, data = dat,
        trait = trait, site = site, species = species,
        family = family, silent = TRUE
      ),
      aux
    )
    fit_b <- tryCatch(
      suppressMessages(suppressWarnings(do.call(gllvmTMB, call_args))),
      error = function(e) NULL
    )
    if (!inherits(fit_b, "gllvmTMB_multi") || !is.list(fit_b) ||
        !is.list(fit_b[["opt"]]) ||
        !.loading_finite_scalar(fit_b[["opt"]][["convergence"]]) ||
        fit_b[["opt"]][["convergence"]] != 0L) {
      n_failed <- n_failed + 1L
      next
    }

    L_boot <- tryCatch(
      suppressMessages(getLoadings(fit_b, level = canonical_level,
                                   rotate = "none")),
      error = function(e) NULL
    )
    if (!.loading_valid_matrix(L_boot) ||
        !identical(dim(L_boot), dim(Lambda))) {
      n_failed <- n_failed + 1L
      next
    }

    ## Procrustes-align to the reference Lambda. Without this step the
    ## bootstrap collapses to rotation noise (each replicate may sit in
    ## a different orthogonal-rotation neighbourhood of the same
    ## column space).
    L_aligned <- tryCatch(.procrustes_align_lambda(L_boot, Lambda),
                          error = function(e) NULL)
    if (is.null(L_aligned)) {
      n_failed <- n_failed + 1L
      next
    }

    ## Separation-corrupted-refit screen (see scale_guard comment above).
    ## A replicate that passes nlminb / pdHess but whose loadings are
    ## inflated by orders of magnitude is symptomatic of binary-probit
    ## quasi-separation. These percentile contributions distort the
    ## tails arbitrarily; drop them like a non-convergent refit.
    if (max(abs(L_aligned)) > scale_guard) {
      n_failed <- n_failed + 1L
      next
    }

    boot_entries[, b] <- as.numeric(L_aligned)
  }

  ## ---- Percentile CIs per entry ----
  alpha <- 1 - conf_level
  q_lo  <- alpha / 2
  q_hi  <- 1 - alpha / 2

  lower <- apply(
    boot_entries, 1L, stats::quantile,
    probs = q_lo, na.rm = TRUE, names = FALSE
  )
  upper <- apply(
    boot_entries, 1L, stats::quantile,
    probs = q_hi, na.rm = TRUE, names = FALSE
  )

  ## Per-entry status: ok if both bounds finite; otherwise unavailable.
  ci_status <- ifelse(is.finite(lower) & is.finite(upper),
                      "ok", "interval_unavailable")

  ## Pinned entries: enforce bounds == estimate and a "pinned" status,
  ## matching the convention used by the Wald / Wald-asym / profile paths.
  lower[pinned]      <- est[pinned]
  upper[pinned]      <- est[pinned]
  ci_status[pinned]  <- "pinned"

  out <- data.frame(
    trait      = factor(rep(trait_names, times = d), levels = trait_names),
    axis       = factor(rep(axis_names,  each  = n_traits), levels = axis_names),
    estimate   = est,
    se         = NA_real_,
    lower      = lower,
    upper      = upper,
    method     = "bootstrap",
    loading_scale = "raw",
    pinned     = pinned,
    pd_hessian = NA,
    ci_status  = ci_status,
    stringsAsFactors = FALSE
  )
  ## Surface the count of dropped replicates so intervals built from a small
  ## surviving fraction are not mistaken for fully reliable ones (mirrors
  ## .phylo_signal_bootstrap_ci, which also attaches attr(out, "n_failed")).
  attr(out, "n_failed") <- n_failed
  if (n_failed > 0L) {
    n_total <- ncol(boot_entries)
    cli::cli_warn(c(
      "{n_failed} of {n_total} loading bootstrap refit{?s} failed or were rejected and are excluded from the CIs.",
      "i" = "Percentile intervals are computed from the {n_total - n_failed} surviving replicate{?s}."
    ))
  }
  out
}
