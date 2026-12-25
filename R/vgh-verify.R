## Rotation-invariant verification of cold- and warm-started Laplace fits.
## Compare G = Lambda Lambda', not raw loadings. The relative Frobenius
## statistic is unsquared; eigenvalues are in squared-loading units.

.vgh_verify_abort <- function(message, guidance) {
  cli::cli_abort(c("{message}", ">" = "{guidance}"))
}

.vgh_verify_label <- function(label) {
  if (!is.character(label) || !is.null(dim(label)) ||
      length(label) != 1L || is.na(label) || !nzchar(trimws(label))) {
    .vgh_verify_abort(
      "The fit label or tier must be a non-empty character scalar.",
      "Supply a single descriptive name such as fit_cold or Lambda_B."
    )
  }
  invisible(TRUE)
}

.vgh_verify_component <- function(fit, name, label) {
  .vgh_verify_label(label)
  .vgh_verify_label(name)
  if (!is.list(fit) || is.data.frame(fit) || !is.null(dim(fit))) {
    .vgh_verify_abort(
      sprintf("%s must be a fit list.", label),
      "Supply the complete fitted model rather than a parameter or report vector."
    )
  }
  x <- fit[[name]]
  if (!is.null(x) &&
      (!is.list(x) || is.data.frame(x) || !is.null(dim(x)))) {
    .vgh_verify_abort(
      sprintf("%s$%s must be a list.", label, name),
      "Use the unmodified optimizer, report and Hessian components of the fit."
    )
  }
  x
}

.vgh_verify_scalar <- function(x) {
  is.numeric(x) && !is.complex(x) && is.null(dim(x)) &&
    length(x) == 1L && is.finite(x)
}

.vgh_verify_loading <- function(x, label) {
  if (!is.matrix(x)) {
    .vgh_verify_abort(
      sprintf("%s is not a matrix.", label),
      "Supply a trait-by-rank loading matrix without dropping dimensions."
    )
  }
  if (!is.numeric(x) || is.complex(x) || any(dim(x) < 1L) ||
      any(!is.finite(x))) {
    .vgh_verify_abort(
      sprintf("%s must be a non-empty finite numeric loading matrix.", label),
      "Check the fitted loadings for missing values, overflow and empty tiers."
    )
  }
  invisible(TRUE)
}

## Read the same primitive as logLik.gllvmTMB_multi(), without S3 dispatch.
.vgh_read_loglik <- function(fit, label) {
  opt <- .vgh_verify_component(fit, "opt", label)
  obj <- opt[["objective"]]
  if (!.vgh_verify_scalar(obj)) {
    .vgh_verify_abort(
      sprintf(
        "%s$opt$objective is missing, non-scalar, or non-finite; cannot compare optima.",
        label
      ),
      "Supply a fit with a single finite numeric optimizer objective."
    )
  }
  -as.numeric(obj)
}

## Either optimizer convergence or a positive-definite Hessian is sufficient.
## Missing evidence, including scalar NA placeholders, is not convergence.
.vgh_read_converged <- function(fit) {
  opt <- .vgh_verify_component(fit, "opt", "fit")
  sd_report <- .vgh_verify_component(fit, "sd_report", "fit")
  conv <- opt[["convergence"]]
  pd <- sd_report[["pdHess"]]

  unavailable <- function(x) {
    is.null(x) ||
      ((is.logical(x) || is.numeric(x)) && !is.complex(x) &&
       is.null(dim(x)) && length(x) == 1L &&
       is.na(x) && !is.nan(x))
  }

  if (unavailable(conv)) conv <- NULL
  if (unavailable(pd)) pd <- NULL
  if (is.null(conv) && is.null(pd)) return(NA)

  if (!is.null(conv) &&
      (!.vgh_verify_scalar(conv) || conv != floor(conv))) {
    .vgh_verify_abort(
      "fit$opt$convergence must be a finite integer-valued scalar or NA.",
      "Supply the optimizer convergence code or omit it when unavailable."
    )
  }
  if (!is.null(pd) &&
      (!is.logical(pd) || !is.null(dim(pd)) || length(pd) != 1L)) {
    .vgh_verify_abort(
      "fit$sd_report$pdHess must be a logical scalar or NA.",
      "Supply the Hessian definiteness flag or omit it when unavailable."
    )
  }
  isTRUE(conv == 0) || isTRUE(pd)
}

## Exclude theta_rr_* and z_* together: their coordinates are ambiguous
## under rotation. Repeated parameter names are legitimate in TMB vectors.
.vgh_compare_params <- function(fit_cold, fit_warm) {
  p_cold <- .vgh_verify_component(fit_cold, "opt", "fit_cold")[["par"]]
  p_warm <- .vgh_verify_component(fit_warm, "opt", "fit_warm")[["par"]]

  validate <- function(p, label) {
    if (is.null(p)) return(invisible(TRUE))
    if (!is.numeric(p) || is.complex(p) || !is.null(dim(p))) {
      .vgh_verify_abort(
        sprintf("%s$opt$par must be a numeric parameter vector.", label),
        "Supply the original real-valued optimizer parameter vector."
      )
    }
    if (any(!is.finite(p))) {
      .vgh_verify_abort(
        "Non-finite entries in opt$par; refusing to certify an optimum.",
        "Resolve missing or infinite optimizer parameters and refit both models."
      )
    }
    nms <- names(p)
    if (!is.null(nms) && (anyNA(nms) || any(!nzchar(trimws(nms))))) {
      .vgh_verify_abort(
        sprintf("%s$opt$par has missing or empty parameter names.", label),
        "Retain the original parameter names, including repeated TMB block names."
      )
    }
    invisible(TRUE)
  }
  validate(p_cold, "fit_cold")
  validate(p_warm, "fit_warm")
  if (is.null(p_cold) || is.null(p_warm)) {
    return(list(param_rel_maxdiff = NA_real_, param_compared = 0L))
  }
  if (length(p_cold) != length(p_warm)) {
    .vgh_verify_abort(
      sprintf(
        "fit_cold$opt$par has length %.0f but fit_warm$opt$par has length %.0f.",
        as.double(length(p_cold)), as.double(length(p_warm))
      ),
      "Compare fits with the same model specification and parameter mapping."
    )
  }
  if (!length(p_cold)) {
    return(list(param_rel_maxdiff = 0, param_compared = 0L))
  }
  nms <- names(p_cold)
  if (!identical(nms, names(p_warm))) {
    .vgh_verify_abort(
      "fit_cold$opt$par and fit_warm$opt$par have different parameter names or ordering.",
      "Align both parameter vectors using the same TMB parameter mapping."
    )
  }
  keep <- if (is.null(nms)) rep(TRUE, length(p_cold)) else
    !grepl("^(theta_rr|z)(_|$)", nms)
  if (!any(keep)) return(list(param_rel_maxdiff = 0, param_compared = 0L))

  a <- as.numeric(p_cold)[keep]
  b <- as.numeric(p_warm)[keep]
  scale <- pmax(1, abs(a))
  relative <- abs(b - a) / scale
  overflow <- !is.finite(relative)
  if (any(overflow)) {
    relative[overflow] <- abs(
      b[overflow] / scale[overflow] - a[overflow] / scale[overflow]
    )
  }
  diff <- max(relative)
  if (!is.finite(diff)) {
    .vgh_verify_abort(
      "The relative difference in opt$par is non-finite.",
      "Check parameter scaling and resolve numerical overflow before comparing fits."
    )
  }
  list(param_rel_maxdiff = diff, param_compared = sum(keep))
}

## A different optimum on any reported tier is a different optimum overall.
## A numeric matrix with zero columns can represent a disabled TMB tier.
.vgh_find_lambdas <- function(fit, label) {
  report <- .vgh_verify_component(fit, "report", label)
  tiers <- c("Lambda_B", "Lambda_W", "Lambda_phy")
  found <- list()
  for (nm in tiers) {
    lam <- report[[nm]]
    if (is.null(lam)) next
    if (is.matrix(lam) && is.numeric(lam) && !is.complex(lam) &&
        ncol(lam) == 0L) next
    .vgh_verify_loading(lam, sprintf("%s$report$%s", label, nm))
    found[[nm]] <- lam
  }
  if (!length(found)) {
    .vgh_verify_abort(
      sprintf(
        "%s$report has no loading matrix (checked %s); cannot form G = Lambda %%*%% t(Lambda).",
        label, paste(tiers, collapse = ", ")
      ),
      "Compare reduced-rank fits that report at least one loading matrix."
    )
  }
  found
}

.vgh_tier_g_stats <- function(lam_cold, lam_warm, tier) {
  .vgh_verify_label(tier)
  .vgh_verify_loading(lam_cold, "lam_cold")
  .vgh_verify_loading(lam_warm, "lam_warm")
  if (!identical(dim(lam_cold), dim(lam_warm))) {
    .vgh_verify_abort(
      sprintf(
        "Loading matrices at tier '%s' have different shapes: %s vs %s.",
        tier, paste(dim(lam_cold), collapse = " x "),
        paste(dim(lam_warm), collapse = " x ")
      ),
      "Compare the same traits and latent rank on the corresponding tier."
    )
  }

  g_cold <- tcrossprod(lam_cold)
  g_warm <- tcrossprod(lam_warm)

  if (!all(is.finite(g_cold)) || !any(g_cold != 0)) {
    .vgh_verify_abort(
      sprintf(paste(
        "G_cold at tier '%s' has zero or non-finite Frobenius norm;",
        "cannot form a relative ratio."
      ), tier),
      "Check the cold fit for a degenerate tier or excessively large loadings."
    )
  }
  if (!all(is.finite(g_warm))) {
    .vgh_verify_abort(
      sprintf("G_warm or the relative Frobenius difference at tier '%s' is non-finite.",
              tier),
      "Check loading magnitudes and rescale the model before comparing tiers."
    )
  }

  ## Preserve ordinary arithmetic while avoiding a spurious zero or infinite
  ## norm when squaring very small or very large finite matrix entries.
  g_cold_norm <- sqrt(sum(g_cold^2))
  g_diff_norm <- sqrt(sum((g_warm - g_cold)^2))
  if (is.finite(g_cold_norm) && g_cold_norm > 0 &&
      is.finite(g_diff_norm) &&
      (g_diff_norm > 0 || all(g_warm == g_cold))) {
    g_rel_frob <- g_diff_norm / g_cold_norm
  } else {
    scale <- max(abs(g_cold), abs(g_warm))
    a <- g_cold / scale
    b <- g_warm / scale
    norm_f <- function(x) {
      s <- max(abs(x))
      if (s == 0) return(0)
      s * sqrt(sum((x / s)^2))
    }
    g_rel_frob <- norm_f(b - a) / norm_f(a)
  }

  if (!is.finite(g_rel_frob)) {
    .vgh_verify_abort(
      sprintf("G_warm or the relative Frobenius difference at tier '%s' is non-finite.",
              tier),
      "Check loading magnitudes and rescale the model before comparing tiers."
    )
  }

  ev <- function(g) {
    values <- tryCatch(
      eigen(g, symmetric = TRUE, only.values = TRUE)$values,
      error = function(e) {
        .vgh_verify_abort(
          sprintf("G eigendecomposition failed at tier '%s': %s",
                  tier, conditionMessage(e)),
          "Check the loading scale and refit before comparing eigenvalues."
        )
      }
    )
    if (length(values) != nrow(g) || any(!is.finite(values))) {
      .vgh_verify_abort(
        sprintf("Non-finite G eigenvalue diagnostic at tier '%s'.", tier),
        "Check the loading scale and refit before comparing eigenvalues."
      )
    }
    sort(values, decreasing = TRUE)
  }
  e_cold <- ev(g_cold)
  e_warm <- ev(g_warm)
  eigen_diff <- max(abs(e_warm - e_cold))
  if (!is.finite(eigen_diff)) {
    .vgh_verify_abort(
      sprintf("Non-finite G eigenvalue diagnostic at tier '%s'.", tier),
      "Check the loading scale and refit before comparing eigenvalues."
    )
  }
  list(
    g_rel_frob = g_rel_frob,
    g_eigen_cold = e_cold,
    g_eigen_warm = e_warm,
    g_eigen_max_absdiff = eigen_diff
  )
}

## A missing eta is explicitly unchecked, not a measured zero difference.
.vgh_compare_eta <- function(fit_cold, fit_warm) {
  eta_cold <- .vgh_verify_component(fit_cold, "report", "fit_c_cold")[["eta"]]
  eta_warm <- .vgh_verify_component(fit_warm, "report", "fit_warm")[["eta"]]

  validate <- function(x) {
    if (is.null(x)) return(invisible(TRUE))
    if (!is.numeric(x) || is.complex(x) || !length(x)) {
      .vgh_verify_abort(
        "report$eta must be a non-empty numeric vector or array.",
        "Supply the fitted linear predictor on its original observation grid."
      )
    }
    if (any(!is.finite(x))) {
      .vgh_verify_abort(
        paste(
          "Non-finite entries in report$eta; refusing to certify an optimum from",
          "an undefined diagnostic."
        ),
        "Check fitted linear predictors for missing values or numerical overflow."
      )
    }
    invisible(TRUE)
  }
  validate(eta_cold)
  validate(eta_warm)
  if (is.null(eta_cold) || is.null(eta_warm)) {
    return(list(eta_max_absdiff = NA_real_, eta_checked = FALSE))
  }
  has_dim <- !is.null(dim(eta_cold)) || !is.null(dim(eta_warm))
  same_shape <- if (has_dim) {
    identical(dim(eta_cold), dim(eta_warm))
  } else {
    length(eta_cold) == length(eta_warm)
  }
  if (!same_shape) {
    .vgh_verify_abort(
      "fit_cold$report$eta and fit_warm$report$eta have incompatible shapes.",
      "Compare predictors with identical observation counts and dimensions."
    )
  }
  a <- as.numeric(eta_cold)
  b <- as.numeric(eta_warm)
  scale <- max(1, max(abs(a)))
  diff <- max(abs(b - a)) / scale
  if (!is.finite(diff)) {
    diff <- max(abs(b / scale - a / scale))
  }
  if (!is.finite(diff)) {
    .vgh_verify_abort(
      "The relative difference in report$eta is non-finite.",
      "Resolve numerical overflow in the predictors before comparing fits."
    )
  }
  list(eta_max_absdiff = diff, eta_checked = TRUE)
}

## All tolerances are relative, with a floor of one on the loglik, eta and
## elementwise parameter scales. Both fits must independently converge.
.vgh_compare_optima <- function(fit_cold, fit_warm, tol_loglik = 1e-8,
                                 tol_g_rel_frob = 1e-6,
                                 tol_eta = 1e-6, tol_param = 1e-6) {
  tolerances <- list(tol_loglik = tol_loglik, tol_g_rel_frob = tol_g_rel_frob,
                     tol_eta = tol_eta, tol_param = tol_param)
  for (nm in names(tolerances)) {
    x <- tolerances[[nm]]
    if (!.vgh_verify_scalar(x) || x < 0) {
      .vgh_verify_abort(
        sprintf("`%s` must be a finite non-negative numeric scalar.", nm),
        "Use a non-negative relative tolerance, or zero for an exact comparison."
      )
    }
  }

  loglik_cold <- .vgh_read_loglik(fit_cold, "fit_cold")
  loglik_warm <- .vgh_read_loglik(fit_warm, "fit_warm")
  loglik_absdiff <- abs(loglik_warm - loglik_cold)
  if (!is.finite(loglik_absdiff)) {
    .vgh_verify_abort(
      "The absolute log-likelihood difference is non-finite.",
      "Check objective magnitudes and numerical scaling before comparing fits."
    )
  }

  converged_cold <- .vgh_read_converged(fit_cold)
  converged_warm <- .vgh_read_converged(fit_warm)

  lams_cold <- .vgh_find_lambdas(fit_cold, "fit_cold")
  lams_warm <- .vgh_find_lambdas(fit_warm, "fit_warm")
  if (!identical(names(lams_cold), names(lams_warm))) {
    .vgh_verify_abort(
      sprintf(
        "fit_cold reports loading tiers {%s} but fit_warm reports {%s}; cannot compare.",
        paste(names(lams_cold), collapse = ", "),
        paste(names(lams_warm), collapse = ", ")
      ),
      "Compare fits with the same reduced-rank tiers enabled and reported."
    )
  }

  tier_stats <- lapply(names(lams_cold), function(nm) {
    .vgh_tier_g_stats(lams_cold[[nm]], lams_warm[[nm]], nm)
  })
  names(tier_stats) <- names(lams_cold)

  g_rel_frob_by_tier <- vapply(tier_stats, function(s) s$g_rel_frob, numeric(1))
  g_rel_frob <- max(g_rel_frob_by_tier)
  g_eigen_max_absdiff <- max(vapply(tier_stats,
                                    function(s) s$g_eigen_max_absdiff, numeric(1)))

  eta_part <- .vgh_compare_eta(fit_cold, fit_warm)
  param_part <- .vgh_compare_params(fit_cold, fit_warm)

  loglik_scale <- max(1, abs(loglik_cold))
  loglik_reldiff <- loglik_absdiff / loglik_scale
  both_converged <- isTRUE(converged_cold) && isTRUE(converged_warm)

  checks <- c(
    loglik = is.finite(loglik_reldiff) && loglik_reldiff <= tol_loglik,
    converged = both_converged,
    g = is.finite(g_rel_frob) && g_rel_frob <= tol_g_rel_frob,
    eta = !isTRUE(eta_part$eta_checked) ||
      (is.finite(eta_part$eta_max_absdiff) && eta_part$eta_max_absdiff <= tol_eta),
    params = is.na(param_part$param_rel_maxdiff) ||
      (is.finite(param_part$param_rel_maxdiff) &&
         param_part$param_rel_maxdiff <= tol_param)
  )
  identical_optimum <- all(checks)

  if (identical_optimum) {
    verdict <- sprintf(paste(
      "SAME optimum: loglik rel diff %.3e (tol %.3e), g_rel_frob %.3e over %d tier(s)",
      "(tol %.3e), eta %s, params %s; both converged."
    ),
    loglik_reldiff, tol_loglik, g_rel_frob, length(tier_stats), tol_g_rel_frob,
    if (isTRUE(eta_part$eta_checked)) sprintf("%.3e", eta_part$eta_max_absdiff) else "not reported",
    if (param_part$param_compared > 0L) sprintf("%.3e over %.0f", param_part$param_rel_maxdiff, as.double(param_part$param_compared)) else "not reported")
  } else {
    reasons <- character(0)
    if (!checks[["loglik"]]) reasons <- c(reasons, sprintf(
      "loglik differs by %.3e relative > tol %.3e", loglik_reldiff, tol_loglik))
    if (!checks[["converged"]]) reasons <- c(reasons, sprintf(
      "not both converged (cold = %s, warm = %s)", converged_cold, converged_warm))
    if (!checks[["g"]]) reasons <- c(reasons, sprintf(
      "G differs, worst tier '%s' g_rel_frob = %.3e > tol %.3e",
      names(g_rel_frob_by_tier)[which.max(g_rel_frob_by_tier)],
      g_rel_frob, tol_g_rel_frob))
    if (!checks[["eta"]]) reasons <- c(reasons, sprintf(
      "eta differs by %.3e > tol %.3e", eta_part$eta_max_absdiff, tol_eta))
    if (!checks[["params"]]) reasons <- c(reasons, sprintf(
      "identified parameters differ by %.3e relative > tol %.3e",
      param_part$param_rel_maxdiff, tol_param))
    verdict <- sprintf("DIFFERENT optima: %s.", paste(reasons, collapse = "; "))
  }

  out <- list(
    loglik_cold = loglik_cold,
    loglik_warm = loglik_warm,
    loglik_absdiff = loglik_absdiff,
    loglik_reldiff = loglik_reldiff,
    g_rel_frob = g_rel_frob,
    g_rel_frob_by_tier = g_rel_frob_by_tier,
    tiers = names(lams_cold),
    g_eigen_cold = tier_stats[[1L]]$g_eigen_cold,
    g_eigen_warm = tier_stats[[1L]]$g_eigen_warm,
    g_eigen_max_absdiff = g_eigen_max_absdiff,
    converged_cold = converged_cold,
    converged_warm = converged_warm,
    checks = checks,
    identical_optimum = identical_optimum,
    verdict = verdict
  )
  c(out, eta_part, param_part)
}
