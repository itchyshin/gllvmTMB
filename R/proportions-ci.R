## Wald (delta-method) and parametric-bootstrap CIs for per-(trait,
## component) variance proportions
##   p_c,t(theta) = Sigma_c[tt](theta) / Sigma_total[tt](theta)
## complementing the profile-likelihood path in `profile_ci_proportions`
## (R/profile-derived.R). Adds the Wald and Bootstrap branches required
## by Lane 1 / agent A2 of Design 58 (Phase B-INF).
##
## Design choices, mirroring the surrounding code:
##   * Wald: numerical Jacobian of the proportion w.r.t. the fixed
##     parameters via `fit$tmb_obj$report()` -- the same Jacobian pattern
##     used by `.lambda_se_at_mle()` and the Wald path in
##     `extract_repeatability()`. CI built on the logit-p scale and
##     back-transformed via `plogis()` so bounds always lie in [0, 1] and
##     respect the bounded-support asymmetry near the boundaries.
##   * Bootstrap: parametric simulate-refit driven by `simulate(fit)` +
##     `gllvmTMB(...)` -- the same scaffolding as `bootstrap_Sigma()`.
##     Percentile quantiles across replicates that converged. Forwards
##     auxiliary fit arguments (`phylo_vcv`, `mesh`, `lambda_constraint`,
##     ...) so phylogenetic / spatial fits refit cleanly.
##
## `link_residual` component:
##   For fixed-scale families (Gaussian / binomial with any standard
##   link; `family_id_vec %in% {0, 1}`) the numerator is constant in
##   theta. Wald and Bootstrap collapse the bounds to the point estimate
##   and label `method = "(unavailable)"` -- matching the profile-path
##   semantics. Mean-dependent families (Poisson, Gamma, ...) return NA
##   bounds with the same label.

## ---- Component vocabulary + helpers ----------------------------------

#' @keywords internal
#' @noRd
.proportions_components_present <- function(fit) {
  pt <- suppressMessages(extract_proportions(fit, format = "long"))
  as.character(unique(pt$component))
}

#' @keywords internal
#' @noRd
.proportions_validate_inputs <- function(
  fit,
  components,
  trait_idx,
  level
) {
  if (!inherits(fit, "gllvmTMB_multi")) {
    .gllvmTMB_abort_not_multi_fit(fit)
  }
  level <- .drop_scalar_dim(level)
  if (!.ci_guard_number(level) || level <= 0 || level >= 1) {
    cli::cli_abort(c(
      "{.arg level} must be a scalar in (0, 1); got {.val {level}}.",
      ">" = "Supply one finite confidence level, for example 0.95."
    ))
  }
  trait_names <- levels(fit$data[[fit$trait_col]])
  T <- length(trait_names)
  if (T < 1L || anyNA(trait_names) || any(!nzchar(trait_names)))
    cli::cli_abort(c(
      "The fitted trait factor has no usable trait levels.",
      ">" = "Refit with a non-empty trait factor and named levels."
    ))
  if (is.null(trait_idx)) {
    trait_idx <- seq_len(T)
  }
  if (!is.numeric(trait_idx) || !is.null(dim(trait_idx)) ||
      !length(trait_idx) || any(!is.finite(trait_idx)) ||
      any(trait_idx != trunc(trait_idx)) || any(trait_idx < 1L) ||
      any(trait_idx > T)) {
    cli::cli_abort(c(
      "{.arg trait_idx} must be integers in 1:{T}; got {.val {trait_idx}}.",
      ">" = "Supply a non-empty vector of whole, 1-based trait indices or NULL."
    ))
  }
  trait_idx <- as.integer(trait_idx)

  if (!is.null(components) &&
      (!(is.character(components) || is.factor(components)) ||
       !is.null(dim(components)) || !length(components) || anyNA(components) ||
       any(!nzchar(trimws(as.character(components))))))
    cli::cli_abort(c(
      "{.arg components} must contain non-empty component names.",
      ">" = "Supply a character vector of component names or NULL for all components."
    ))
  comps_present <- .proportions_components_present(fit)
  if (!length(comps_present) || anyNA(comps_present) ||
      any(!nzchar(trimws(comps_present))))
    cli::cli_abort(c(
      "No usable variance components are present in this fit.",
      ">" = "Inspect extract_proportions(fit) before requesting intervals."
    ))
  if (is.null(components)) {
    components <- comps_present
  } else {
    components <- as.character(components)
    bad <- setdiff(components, comps_present)
    if (length(bad) > 0L) {
      cli::cli_abort(c(
        "{cli::qty(length(bad))} component name{?s} not present in this fit: {.val {bad}}.",
        i = "Available components: {.val {comps_present}}.",
        ">" = "Select only available components or use NULL."
      ))
    }
  }

  ## Build a (trait x component) matrix of point-estimate proportions
  ## from the long-format extractor (matches profile_ci_proportions()).
  ## The omitted-component warning was already raised by the call above.
  pt <- suppressWarnings(
    suppressMessages(extract_proportions(fit, format = "long")),
    classes = "gllvmTMB_variance_component_omitted"
  )
  pt_mat <- matrix(
    NA_real_,
    nrow = T,
    ncol = length(comps_present),
    dimnames = list(trait_names, comps_present)
  )
  for (cc in comps_present) {
    rows_c <- pt[as.character(pt$component) == cc, , drop = FALSE]
    row_idx <- match(as.character(rows_c$trait), trait_names)
    if (anyNA(row_idx) || anyDuplicated(row_idx) ||
        !is.numeric(rows_c$proportion) || length(rows_c$proportion) != length(row_idx))
      cli::cli_abort(c(
        "Cannot align extracted proportions to the fitted traits for {.val {cc}}.",
        ">" = "Check that extract_proportions(fit) has one numeric value per trait and component."
      ))
    values <- rows_c$proportion
    values[!is.finite(values) | values < 0 | values > 1] <- NA_real_
    pt_mat[row_idx, cc] <- values
  }

  list(
    trait_names = trait_names,
    T = T,
    trait_idx = trait_idx,
    components = components,
    comps_present = comps_present,
    pt_mat = pt_mat
  )
}

#' @keywords internal
#' @noRd
.proportions_link_resid_fixed <- function(fit) {
  fids <- fit$tmb_data$family_id_vec
  if (is.null(fids)) {
    return(TRUE)
  }
  ## Match the profile-path convention: only family ids 0 (gaussian) and
  ## 1 (binomial / probit / cloglog) have a numerator constant in theta.
  all(unique(fids) %in% c(0L, 1L))
}

#' Build a row of the output frame for one (trait, component) cell.
#' @keywords internal
#' @noRd
.proportions_row <- function(
  trait_name,
  comp,
  p_hat,
  lower = NA_real_,
  upper = NA_real_,
  method = NA_character_
) {
  data.frame(
    trait = trait_name,
    component = comp,
    proportion = p_hat,
    lower = lower,
    upper = upper,
    method = method,
    stringsAsFactors = FALSE,
    row.names = NULL
  )
}


## ---- Wald (delta-method) CI ------------------------------------------

#' Reconstruct per-(trait, component) variance matrix from `fit$tmb_obj$report(par)`
#'
#' Returns a list with two T x C matrices on the canonical component
#' vocabulary used by `extract_proportions()`: `num` (per-component
#' numerator variance per trait) and `den` (total denominator variance
#' per trait, summed across present components plus the link-implicit
#' residual). `comps` is the column order. Used by the Wald path to
#' build a numerical Jacobian without re-running `extract_proportions`.
#'
#' @keywords internal
#' @noRd
.proportions_components_at <- function(fit, par_full, comps_present, T) {
  rep <- fit$tmb_obj$report(par_full)
  num <- matrix(0, nrow = T, ncol = length(comps_present),
                dimnames = list(NULL, comps_present))

  ## A requested component is present in the original fit. A missing or
  ## malformed report slot is not evidence of a zero variance.
  pull_LLt_diag <- function(slot) {
    L <- rep[[slot]]
    if (!is.numeric(L) || (!is.null(dim(L)) && !is.matrix(L)))
      return(rep(NA_real_, T))
    L <- as.matrix(L)
    if (nrow(L) != T || ncol(L) < 1L)
      return(rep(NA_real_, T))
    diag(L %*% t(L))
  }
  pull_diag_var <- function(slot) {
    s <- rep[[slot]]
    if (!is.numeric(s) || length(s) != T ||
        (!is.null(dim(s)) && (!is.matrix(s) || ncol(s) != 1L)))
      return(rep(NA_real_, T))
    s <- as.numeric(s)
    s[!is.finite(s) | s < 0] <- NA_real_
    s^2
  }

  for (cc in comps_present) {
    v <- switch(
      cc,
      shared_unit     = pull_LLt_diag("Lambda_B"),
      unique_unit     = pull_diag_var("sd_B"),
      shared_unit_obs = pull_LLt_diag("Lambda_W"),
      unique_unit_obs = pull_diag_var("sd_W"),
      unique_cluster  = pull_diag_var("sd_q"),
      unique_cluster2 = pull_diag_var("sd_c2"),
      shared_phy      = pull_LLt_diag("Lambda_phy"),
      unique_phy      = pull_diag_var("sd_phy_diag"),
      shared_spatial  = {
        sp <- .variance_share_spatial_components(fit, report = rep)
        if (is.null(sp$shared)) rep(0, T) else sp$shared
      },
      unique_spatial  = {
        sp <- .variance_share_spatial_components(fit, report = rep)
        if (is.null(sp$unique)) rep(0, T) else sp$unique
      },
      shared_temporal = {
        tm <- .variance_share_temporal_components(fit, report = rep)
        if (is.null(tm$shared)) rep(0, T) else tm$shared
      },
      unique_temporal = {
        tm <- .variance_share_temporal_components(fit, report = rep)
        if (is.null(tm$unique)) rep(0, T) else tm$unique
      },
      ## sigma_eps^2 of Gaussian/lognormal traits: a function of
      ## log_sigma_eps, so it enters the Jacobian like any tier (#1399).
      residual        = unname(.variance_share_residual_per_trait(
        fit,
        sigma_eps = rep$sigma_eps
      )),
      link_residual   = rep(0, T),  ## handled separately below
      rep(NA_real_, T)
    )
    if (!is.numeric(v) || length(v) != T) v <- rep(NA_real_, T)
    v[!is.finite(v) | v < 0] <- NA_real_
    num[, cc] <- v
  }

  ## Treat the per-trait link-implicit residual as a constant in theta
  ## (point-estimate offset). This matches the profile-path convention
  ## for fixed-scale families and yields the same Wald variance for
  ## those families. For mean-dependent families the caller has already
  ## rejected the `link_residual` component above.
  if ("link_residual" %in% comps_present) {
    link_const <- tryCatch(link_residual_per_trait(fit), error = function(e) NULL)
    if (!is.numeric(link_const) || length(link_const) != T)
      link_const <- rep(NA_real_, T)
    link_const[!is.finite(link_const) | link_const < 0] <- NA_real_
    num[, "link_residual"] <- link_const
  }
  ## Denominator = sum across present components (link_residual already
  ## populated into `num` when present so it enters the rowSum). When
  ## link_residual is *not* in `comps_present` (e.g. Gaussian-only fit)
  ## the constant is zero anyway and rowSums covers it.
  den <- rowSums(num)
  list(num = num, den = den)
}

#' Wald (delta-method) CIs for per-(trait, component) variance proportions
#'
#' Numerical-Jacobian Wald CI on the logit-transformed proportion
#' `p_c,t = Sigma_c[tt] / Sigma_total[tt]`. The Jacobian is built by
#' perturbing each fixed parameter and re-reading the relevant
#' `Lambda_*` / `sd_*` slots from `fit$tmb_obj$report()`; the asymptotic
#' covariance is `J Cov(theta_fix) J^T` from
#' `fit$sd_report$cov.fixed`. Bounds are computed on `z = qlogis(p)`
#' (symmetric Wald) and back-transformed via `plogis()`, so they always
#' lie in \eqn{[0, 1]} and respect the bounded-support asymmetry.
#'
#' @param fit A fit returned by [gllvmTMB()].
#' @param components Character vector of component names. `NULL`
#'   (default) uses all components present in
#'   [extract_proportions()].
#' @param trait_idx Integer indices of traits, or `NULL` for all.
#' @param level Confidence level. Default `0.95`.
#'
#' @return A data frame with columns `trait`, `component`, `proportion`,
#'   `lower`, `upper`, `method`. `method = "wald"` for delta-method
#'   rows, `"(unavailable)"` for link-residual rows (bounds collapse to
#'   point for fixed-scale families; bounds are NA for mean-dependent
#'   families).
#'
#' @keywords internal
#' @noRd
.proportions_wald_ci <- function(
  fit,
  components = NULL,
  trait_idx  = NULL,
  level      = 0.95
) {
  .gllvmTMB_mspl_assert_inference(fit, ".proportions_wald_ci")
  .gllvmTMB_require_unweighted_inference(fit, ".proportions_wald_ci")
  level <- .drop_scalar_dim(level)
  v <- .proportions_validate_inputs(fit, components, trait_idx, level)
  trait_names <- v$trait_names
  T <- v$T
  trait_idx <- v$trait_idx
  components <- v$components
  comps_present <- v$comps_present
  pt_mat <- v$pt_mat

  fixed_only_components <- setdiff(components, "link_residual")
  link_resid_fixed <- .proportions_link_resid_fixed(fit)

  ## Short-circuit if only link_residual was requested (no Jacobian
  ## needed) -- saves the sdreport check.
  if (length(fixed_only_components) == 0L) {
    out_rows <- list()
    for (t in trait_idx) {
      p_hat <- pt_mat[t, "link_residual"]
      if (link_resid_fixed) {
        out_rows[[length(out_rows) + 1L]] <- .proportions_row(
          trait_names[t], "link_residual", p_hat,
          lower = p_hat, upper = p_hat,
          method = "(unavailable)"
        )
      } else {
        out_rows[[length(out_rows) + 1L]] <- .proportions_row(
          trait_names[t], "link_residual", p_hat,
          method = "(unavailable)"
        )
      }
    }
    return(do.call(rbind, out_rows))
  }

  ## #1379: all-non-finite covariance is an error; pdHess = FALSE a warning.
  .confint_require_sdreport(fit, "wald", caller = "confint", route = "bootstrap")
  ## sdreport (asymptotic covariance of the fixed parameters) is
  ## required for the delta-method Jacobian. If absent, abort with the
  ## same message as `.lambda_se_at_mle()`.
  if (is.null(fit$sd_report) || !inherits(fit$sd_report, "sdreport")) {
    cli::cli_abort(c(
      "Fit does not carry a TMB {.code sdreport}.",
      ">" = "Refit so {.code fit$sd_report} is populated."
    ))
  }

  .wald_warn_nonpd_hessian(fit, "proportion")

  cov_fix <- fit$sd_report$cov.fixed
  obj <- fit$tmb_obj
  par_full_at_mle <- obj$env$last.par.best
  random_idx <- if (length(obj$env$random) > 0L) obj$env$random else integer(0)
  fixed_idx <- setdiff(seq_along(par_full_at_mle), random_idx)
  par_fix_at_mle <- par_full_at_mle[fixed_idx]
  n_par <- length(par_fix_at_mle)
  if (!is.numeric(par_full_at_mle) || any(!is.finite(par_full_at_mle)) ||
      !is.function(obj$report) || !is.matrix(cov_fix) || !is.numeric(cov_fix) ||
      !identical(dim(cov_fix), c(n_par, n_par)))
    cli::cli_abort(c(
      "Wald CI requires finite fixed parameters and a numeric {.code cov.fixed} matrix matching their dimension.",
      ">" = "Refit with a valid sdreport or use bootstrap intervals."
    ))
  ## A covariance that is not usable (non-finite, negative variance or
  ## asymmetric) leaves the bounds NA; the estimates are still reported.
  if (!.ci_guard_covariance(cov_fix, n_par)) cov_fix[] <- NA_real_

  ## Evaluate at the MLE. We always evaluate the *full* present-
  ## component set so the denominator is reconstructed correctly even
  ## when the caller subsets `components`.
  base <- .proportions_components_at(fit, par_full_at_mle, comps_present, T)
  num_hat <- base$num
  den_hat <- base$den
  bad_den <- !is.finite(den_hat) | den_hat <= 0
  if (any(bad_den)) {
    cli::cli_abort(c(
      "Total variance denominator is non-positive at the MLE for {sum(bad_den)} trait{?s}; Wald CI undefined.",
      ">" = "Check for missing, non-finite, or zero variance components in the fitted report."
    ))
  }

  ## Build per-(trait, component) p_hat from the reconstruction so the
  ## logit transform anchor lines up exactly with the Jacobian.
  p_hat_mat <- sweep(num_hat, 1, den_hat, FUN = "/")
  z_hat_mat <- stats::qlogis(pmin(pmax(p_hat_mat, .Machine$double.eps),
                                  1 - .Machine$double.eps))

  ## Forward-difference Jacobian: perturb each fixed parameter, re-read
  ## report(), compute z_c,t at the perturbed point.
  ##
  ## Storage: an array (n_par x T x length(fixed_only_components)) of
  ## partial z_c,t / partial theta_fix. We only carry the columns we
  ## need to return (fixed_only_components) into the SE step.
  C <- length(fixed_only_components)
  Jz <- array(
    0,
    dim = c(n_par, T, C),
    dimnames = list(NULL, NULL, fixed_only_components)
  )
  eps <- 1e-6
  for (j in seq_len(n_par)) {
    par_plus <- par_full_at_mle
    par_plus[fixed_idx[j]] <- par_plus[fixed_idx[j]] + eps
    pert <- tryCatch(
      .proportions_components_at(fit, par_plus, comps_present, T),
      error = function(e) NULL
    )
    if (is.null(pert)) {
      Jz[j, , ] <- NA_real_
      next
    }
    ## Invalidate only the affected traits, never substitute a zero
    ## derivative or discard a valid sibling trait's perturbation.
    pert$den[!is.finite(pert$den) | pert$den <= 0] <- NA_real_
    p_pert <- sweep(pert$num[, fixed_only_components, drop = FALSE], 1,
                    pert$den, FUN = "/")
    z_pert <- stats::qlogis(pmin(pmax(p_pert, .Machine$double.eps),
                                 1 - .Machine$double.eps))
    z_base <- z_hat_mat[, fixed_only_components, drop = FALSE]
    Jz[j, , ] <- (z_pert - z_base) / eps
  }

  zcrit <- stats::qnorm((1 - level) / 2, lower.tail = FALSE)

  ## The residual numerator is constant in theta for a trait that does not
  ## use sigma_eps (structurally 0) and for a sigma_eps the engine fixed (a
  ## per-row diagonal term is present). Report those rows like the
  ## fixed-scale link residual: the estimate, method "(unavailable)".
  resid_constant <- .variance_share_residual_slots(fit) == 0L |
    .gllvmTMB_sigma_eps_mapped_off(fit)

  out_rows <- list()
  for (comp in components) {
    for (t in trait_idx) {
      p_hat <- pt_mat[t, comp]

      if (identical(comp, "residual") && isTRUE(resid_constant[t])) {
        out_rows[[length(out_rows) + 1L]] <- .proportions_row(
          trait_names[t], comp, p_hat,
          lower = p_hat, upper = p_hat,
          method = "(unavailable)"
        )
        next
      }

      if (identical(comp, "link_residual")) {
        if (link_resid_fixed) {
          out_rows[[length(out_rows) + 1L]] <- .proportions_row(
            trait_names[t], comp, p_hat,
            lower = p_hat, upper = p_hat,
            method = "(unavailable)"
          )
        } else {
          out_rows[[length(out_rows) + 1L]] <- .proportions_row(
            trait_names[t], comp, p_hat,
            method = "(unavailable)"
          )
        }
        next
      }

      ## Wald SE on the logit scale: J^T Cov(theta_fix) J for the
      ## column of Jz indexed by (t, comp).
      jvec <- Jz[, t, comp]
      var_z <- as.numeric(t(jvec) %*% cov_fix %*% jvec)
      lo <- hi <- NA_real_
      if (is.finite(p_hat) && p_hat > 0 && p_hat < 1 &&
          p_hat_mat[t, comp] > 0 && p_hat_mat[t, comp] < 1 &&
          is.finite(var_z) && var_z > 0) {
        se_z <- sqrt(var_z)
        z_pt <- z_hat_mat[t, comp]
        lo <- stats::plogis(z_pt - zcrit * se_z)
        hi <- stats::plogis(z_pt + zcrit * se_z)
      }
      out_rows[[length(out_rows) + 1L]] <- .proportions_row(
        trait_names[t], comp, p_hat,
        lower = lo, upper = hi,
        method = "wald"
      )
    }
  }
  do.call(rbind, out_rows)
}


## ---- Parametric-bootstrap CI -----------------------------------------

#' Parametric-bootstrap CIs for per-(trait, component) variance proportions
#'
#' Simulate `nsim` response vectors via `simulate(fit, nsim = nsim)`,
#' refit the same formula on each, and recompute `extract_proportions()`.
#' Percentile-quantile bounds across replicates that converged. Reuses
#' the formula-reconstruction and auxiliary-args plumbing from
#' [bootstrap_Sigma()] so phylogenetic / spatial / lambda-constraint
#' fits refit cleanly.
#'
#' @param fit A fit returned by [gllvmTMB()].
#' @param components Character vector of component names. `NULL`
#'   (default) uses all components present.
#' @param trait_idx Integer indices of traits, or `NULL` for all.
#' @param level Confidence level. Default `0.95`.
#' @param nsim Number of bootstrap replicates. Default `500`.
#' @param seed Optional RNG seed for reproducibility.
#'
#' @return A data frame with columns `trait`, `component`, `proportion`,
#'   `lower`, `upper`, `method`. `method = "bootstrap"` for percentile
#'   rows, `"(unavailable)"` for link-residual rows.
#'
#' @keywords internal
#' @noRd
.proportions_bootstrap_ci <- function(
  fit,
  components = NULL,
  trait_idx  = NULL,
  level      = 0.95,
  nsim       = 500L,
  seed       = NULL
) {
  .temporal_assert_no_iid_inference(fit, ".proportions_bootstrap_ci")
  .gllvmTMB_mspl_assert_inference(fit, ".proportions_bootstrap_ci")
  .gllvmTMB_require_unweighted_inference(fit, ".proportions_bootstrap_ci")
  level <- .drop_scalar_dim(level)
  v <- .proportions_validate_inputs(fit, components, trait_idx, level)
  trait_names <- v$trait_names
  T <- v$T
  trait_idx <- v$trait_idx
  components <- v$components
  comps_present <- v$comps_present
  pt_mat <- v$pt_mat

  ## A fraction is truncated.
  nsim <- .drop_scalar_dim(nsim)
  if (!.ci_guard_number(nsim) || nsim < 2 || nsim > .Machine$integer.max)
    cli::cli_abort(c(
      "{.arg nsim} must be an integer >= 2; got {.val {nsim}}.",
      ">" = "Supply a whole bootstrap replicate count of at least 2 within the R integer range."
    ))
  nsim <- as.integer(nsim)

  fixed_only_components <- setdiff(components, "link_residual")
  link_resid_fixed <- .proportions_link_resid_fixed(fit)

  ## --- Set up the refit closure (parallels bootstrap_Sigma()) ---------
  response <- .bootstrap_response_setup(fit)
  formula <- response$formula
  trait <- fit$trait_col
  unit <- fit$unit_col
  unit_obs <- fit$unit_obs_col
  cluster <- fit$cluster_col %||% fit$species_col
  cluster2 <- fit$cluster2_col
  family <- if (!is.null(fit$family_input)) fit$family_input else fit$family
  aux <- list(
    weights = response$weights,
    known_sigma_eps = fit$known_sigma_eps,
    missing = response$missing,
    phylo_vcv = fit$phylo_vcv,
    phylo_tree = fit$phylo_tree,
    mesh = fit$mesh,
    lambda_constraint = fit$lambda_constraint
  )
  aux <- aux[!vapply(aux, is.null, logical(1))]

  .gllvmTMB_local_seed(seed)
  Y_sim <- simulate(fit, nsim = nsim)
  if (!is.matrix(Y_sim) || !is.numeric(Y_sim) || nrow(Y_sim) < 1L ||
      ncol(Y_sim) != nsim) {
    cli::cli_abort(c(
      "Internal: {.fn simulate.gllvmTMB_multi} did not return an n x nsim matrix.",
      ">" = "Check that simulation returns a non-empty numeric matrix with one column per replicate."
    ))
  }

  refit_one <- function(b) {
    dat <- .bootstrap_response_data(response, Y_sim[, b])
    call_args <- c(
      list(
        formula = formula,
        data = dat,
        trait = trait,
        unit = unit,
        unit_obs = unit_obs,
        cluster = cluster,
        cluster2 = cluster2,
        family = family,
        silent = TRUE
      ),
      aux
    )
    out <- tryCatch(
      withCallingHandlers(
        suppressMessages(suppressWarnings(do.call(gllvmTMB, call_args))),
        error = function(e) NULL
      ),
      error = function(e) NULL
    )
    if (
      is.null(out) ||
        !inherits(out, "gllvmTMB_multi") ||
        !isTRUE(out$opt$convergence == 0L)
    ) {
      return(NULL)
    }
    ## extract_proportions() can change which components are present
    ## (a refit may drop a near-singular term); align replicates to the
    ## original `comps_present` ordering, NA for absent.
    pt_b <- tryCatch(
      suppressWarnings(
        suppressMessages(extract_proportions(out, format = "long")),
        classes = "gllvmTMB_variance_component_omitted"
      ),
      error = function(e) NULL
    )
    if (is.null(pt_b)) {
      return(NULL)
    }
    ## A replicate whose spatial range is not resolved has no spatial share,
    ## and its other shares are over a smaller total: leave it out.
    spatial_comps <- grep("_spatial$", comps_present, value = TRUE)
    if (!all(spatial_comps %in% as.character(pt_b$component))) {
      return(NULL)
    }
    mat <- matrix(
      NA_real_,
      nrow = T,
      ncol = length(comps_present),
      dimnames = list(trait_names, comps_present)
    )
    for (cc in comps_present) {
      rows_c <- pt_b[as.character(pt_b$component) == cc, , drop = FALSE]
      if (nrow(rows_c) == 0L) next
      row_idx <- match(as.character(rows_c$trait), trait_names)
      if (!is.numeric(rows_c$proportion) || anyDuplicated(row_idx[!is.na(row_idx)]))
        next
      ok <- !is.na(row_idx) & is.finite(rows_c$proportion) &
        rows_c$proportion >= 0 & rows_c$proportion <= 1
      mat[row_idx[ok], cc] <- rows_c$proportion[ok]
    }
    mat
  }

  draws <- vector("list", nsim)
  for (b in seq_len(nsim)) {
    ## [[<- NULL deletes a list element and shifts replicate indices.
    draws[b] <- list(refit_one(b))
  }

  ok_idx <- which(!vapply(draws, is.null, logical(1)))
  if (length(ok_idx) < 2L) {
    cli::cli_abort(c(
      "Bootstrap: only {length(ok_idx)} replicate{?s} converged out of {nsim}; cannot form a percentile CI.",
      ">" = "Check refit convergence and increase the number of bootstrap replicates."
    ))
  }

  alpha <- 1 - level
  q_lo <- alpha / 2
  q_hi <- 1 - alpha / 2

  out_rows <- list()
  for (comp in components) {
    for (t in trait_idx) {
      p_hat <- pt_mat[t, comp]

      if (identical(comp, "link_residual")) {
        if (link_resid_fixed) {
          out_rows[[length(out_rows) + 1L]] <- .proportions_row(
            trait_names[t], comp, p_hat,
            lower = p_hat, upper = p_hat,
            method = "(unavailable)"
          )
        } else {
          out_rows[[length(out_rows) + 1L]] <- .proportions_row(
            trait_names[t], comp, p_hat,
            method = "(unavailable)"
          )
        }
        next
      }

      vals <- vapply(
        ok_idx,
        function(b) draws[[b]][t, comp],
        numeric(1)
      )
      vals <- vals[is.finite(vals)]
      if (!is.finite(p_hat) || length(vals) < 2L) {
        out_rows[[length(out_rows) + 1L]] <- .proportions_row(
          trait_names[t], comp, p_hat,
          method = "bootstrap"
        )
        next
      }
      lo <- stats::quantile(vals, probs = q_lo, na.rm = TRUE, names = FALSE)
      hi <- stats::quantile(vals, probs = q_hi, na.rm = TRUE, names = FALSE)
      out_rows[[length(out_rows) + 1L]] <- .proportions_row(
        trait_names[t], comp, p_hat,
        lower = lo, upper = hi,
        method = "bootstrap"
      )
    }
  }
  do.call(rbind, out_rows)
}
