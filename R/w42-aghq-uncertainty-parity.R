# Internal checks for small ordinary latent models (#1739, #1189).
# Curvature here concerns the outer parameters on the optimiser's scale.
# It gives no interval calibration, latent-score SE or prediction SE.

.w42_positive <- function(x) {
  is.numeric(x) && length(x) == 1L && is.null(dim(x)) && is.finite(x) && x > 0
}

.w42_check_aghq <- function(fit) {
  if (!inherits(fit, "gllvmTMB_multi") ||
      !.aghq_route(fit) %in% c("template", "bernoulli_rank2") ||
      !identical(fit$random, "z_B") || !isTRUE(fit$tmb_data$use_rr_B == 1L) ||
      !isTRUE(fit$tmb_obj$env$data$use_aghq == 1L) ||
      !.w42_positive(fit$aghq$k) || fit$aghq$k < 2 ||
      !isTRUE(fit$aghq$k^fit$tmb_data$d_B == nrow(fit$tmb_obj$env$data$aghq_nodes)) ||
      !is.numeric(fit$opt$par) || !length(fit$opt$par) ||
      any(!is.finite(fit$opt$par)) || is.null(names(fit$opt$par))) {
    cli::cli_abort(c(
      "Expected a loadings-only AGHQ fit with finite outer parameters.",
      ">" = "Refit with {.code latent(..., unique = FALSE)}, {.code aghq = 7} and {.code aghq_ridge = Inf}."
    ))
  }
  if (!identical(fit$estimator, "ML") || isTRUE(fit$likelihood_weights$active) ||
      !is.null(fit$fixed_effect_priors) || !is.null(fit$residual_sd_prior) ||
      !is.null(fit$kernel_psi_sd_prior) || isTRUE(fit$aghq$penalised) ||
      .gllvmTMB_loading_ridge_applies(fit$aghq$ridge_tau, names(fit$opt$par))) {
    cli::cli_abort(c(
      "This check compares unpenalised marginal likelihoods.",
      ">" = "Use ML with unit weights, no priors and {.code aghq_ridge = Inf}."
    ))
  }
}

# Evaluate every rule at the SAME theta. The fitted tape freezes its mode
# and node transform. Recompute both at every probe, sharing one conditional
# solve across orders. As in .gllvmTMB_aghq_live_value(), DATA_UPDATE reads
# new arrays without retaping. Only the private tapes below are mutated.
.w42_aghq_problem <- function(fit) {
  .w42_check_aghq(fit)
  td <- fit$tmb_data
  theta <- fit$opt$par
  d <- td$d_B
  k <- sort(unique(c(3L, 5L, 7L, as.integer(fit$aghq$k))))
  dll <- fit$tmb_obj$env$DLL
  lap <- TMB::MakeADFun(td, fit$tmb_params, map = fit$tmb_map,
                        random = "z_B", DLL = dll, silent = TRUE)
  map <- fit$tmb_map
  map$z_B <- factor(rep(NA_integer_, length(fit$tmb_params$z_B)))
  rules <- lapply(k, function(order) {
    grid <- .aghq_grid(d, order)
    data <- lapply(fit$tmb_obj$env$data, identity)
    data$aghq_live_adapt <- 1L
    data$aghq_nodes <- grid$nodes
    data$aghq_logw <- grid$logw
    TMB::MakeADFun(data, fit$tmb_params, map = map, random = NULL,
                   DLL = dll, silent = TRUE)
  })
  names(rules) <- as.character(k)
  if (!all(vapply(c(rules, list(lap)), function(x) {
    identical(names(x$par), names(theta))
  }, logical(1)))) {
    cli::cli_abort(c(
      "The Laplace and quadrature parameter maps differ.",
      ">" = "Refit the model with the current package before comparing curvature."
    ))
  }

  nll <- function(par) {
    if (!is.numeric(par) || !is.null(dim(par)) || length(par) != length(theta) ||
        any(!is.finite(par)) || (!is.null(names(par)) &&
                                 !identical(names(par), names(theta)))) {
      cli::cli_abort(c(
        "Invalid outer parameter vector.",
        ">" = "Supply finite values in the order of {.code fit$opt$par}."
      ))
    }
    a <- tryCatch(
      .gllvmTMB_aghq_adapt(lap, par, d, td$n_sites),
      error = function(e) cli::cli_abort(c(
        "Could not compute the conditional modes and curvature.",
        ">" = "Check the fit for extreme loadings and reduce the step size."
      ), parent = e)
    )
    ans <- vapply(rules, function(obj) {
      obj$env$data$aghq_mode <- a$mode
      obj$env$data$aghq_Lt <- a$Lt
      obj$env$data$aghq_logdet <- a$logdet
      as.numeric(obj$fn(par))
    }, numeric(1))
    if (any(!is.finite(ans))) {
      cli::cli_abort(c(
        "The adaptive marginal likelihood is nonfinite at a probe.",
        ">" = "Check the fitted parameters and try a smaller finite-difference step."
      ))
    }
    ans
  }
  list(nll = nll, lap = lap, k = k, fitted_rule = rules[[as.character(fit$aghq$k)]])
}

# Central differences of a vector of negative log likelihoods. Axis probes
# supply both scores and diagonal curvature. Four corners give each mixed
# partial without differentiating a frozen-node score.
.w42_differences <- function(fn, theta, step, center) {
  p <- length(theta)
  h <- step * pmax(1, abs(theta))
  delta <- diag(h, p)
  nm <- make.unique(names(theta))
  g <- matrix(0, p, length(center), dimnames = list(nm, names(center)))
  H <- array(0, c(p, p, length(center)), dimnames = list(nm, nm, names(center)))
  for (i in seq_len(p)) {
    x <- theta + delta[, i]
    y <- theta - delta[, i]
    high <- fn(x)
    low <- fn(y)
    g[i, ] <- (high - low) / (2 * h[i])
    H[i, i, ] <- ((high - center) + (low - center)) / h[i]^2
    for (j in seq_len(i - 1L)) {
      e <- delta[, j]
      H[i, j, ] <- H[j, i, ] <-
        ((fn(x + e) - fn(x - e)) - (fn(y + e) - fn(y - e))) / (4 * h[i] * h[j])
    }
  }
  list(gradient = g, hessian = H)
}

# Spectral condition number. Never repair negative eigenvalues or turn
# a near-singular information matrix into apparently usable standard errors.
.w42_information <- function(H, condition_limit) {
  if (!is.matrix(H) || !is.numeric(H) || !nrow(H) || nrow(H) != ncol(H) ||
      any(!is.finite(H)) || !isSymmetric(unname(H), tol = 1e-8)) {
    cli::cli_abort(c(
      "The outer Hessian is invalid.",
      ">" = "Check for a finite symmetric matrix and repeat with a different step."
    ))
  }
  ev <- eigen(H, symmetric = TRUE, only.values = TRUE)$values
  pd <- min(ev) > 0
  condition <- if (min(abs(ev)) == 0) Inf else max(abs(ev)) / min(abs(ev))
  se <- rep(NA_real_, nrow(H))
  if (pd && condition <= condition_limit) {
    se <- sqrt(diag(chol2inv(chol(H))))
  }
  list(hessian = H, pd = pd, min_eigenvalue = min(ev), condition = condition, se = se)
}

# Compare the observed outer information with the Laplace marginal
# curvature at the AGHQ estimate, not the conditional z_B Hessian.
# Each column corresponds to one k. A ratio above one means a larger AGHQ
# SE. Gradient and Hessian changes compare h and h/2 for the re-adapted
# objective. The frozen derivatives are evaluated at the original k.
# Stability describes the last pair of rules only, separately from
# optimiser convergence and the size of the re-adapted gradient.
.w42_aghq_uncertainty <- function(fit, step = 5e-4, condition_limit = 1e8) {
  if (!.w42_positive(step) || step < sqrt(.Machine$double.eps) ||
      !.w42_positive(condition_limit) || condition_limit < 1) {
    cli::cli_abort(c(
      "Invalid finite-difference step or condition number limit.",
      ">" = "Try {.code step = 5e-4} and {.code condition_limit = 1e8}."
    ))
  }
  problem <- .w42_aghq_problem(fit)
  theta <- fit$opt$par
  center <- problem$nll(theta)
  fitted_k <- as.character(fit$aghq$k)
  frozen <- as.numeric(problem$fitted_rule$gr(theta))
  frozen_H <- problem$fitted_rule$he(theta)
  coarse <- .w42_differences(problem$nll, theta, step, center)
  fine <- .w42_differences(problem$nll, theta, step / 2, center)
  # TMB differentiates the Laplace approximation including its log determinant.
  lap <- problem$lap
  H <- stats::optimHess(theta, lap$fn, lap$gr,
                        control = list(ndeps = rep(step / 2, length(theta))))
  laplace <- .w42_information(H, condition_limit)
  laplace$logLik <- -as.numeric(lap$fn(theta))
  info <- lapply(names(center), function(k) {
    .w42_information(matrix(fine$hessian[, , k], nrow = length(theta),
                            dimnames = dimnames(fine$hessian)[1:2]), condition_limit)
  })
  names(info) <- names(center)
  se <- do.call(cbind, lapply(info, function(x) x$se))
  dimnames(se) <- dimnames(fine$gradient)
  change <- vapply(seq_len(ncol(se) - 1L), function(i) {
    max(abs(se[, i + 1L] / se[, i] - 1))
  }, numeric(1))
  order <- data.frame(
    k = problem$k, logLik = -center, logLik_change = c(NA, -diff(center)),
    pd = vapply(info, function(x) x$pd, logical(1)),
    condition = vapply(info, function(x) x$condition, numeric(1)),
    min_eigenvalue = vapply(info, function(x) x$min_eigenvalue, numeric(1)),
    max_gradient = apply(abs(fine$gradient), 2, max),
    gradient_change = apply(abs(fine$gradient - coarse$gradient), 2, max),
    hessian_change = apply(abs(fine$hessian - coarse$hessian), 3, max),
    se_change = c(NA, change)
  )
  # Step sensitivity uses a mixed absolute/relative tolerance per derivative.
  scaled_change <- function(x, y) abs(x - y) / pmax(1, abs(x))
  order$fd_consistent <-
    apply(scaled_change(fine$gradient, coarse$gradient), 2, max) <= 1e-4 &
    apply(scaled_change(fine$hessian, coarse$hessian), 3, max) <= 1e-4
  # Descriptive thresholds of 0.01 log-likelihood units and 1% in every SE.
  last <- nrow(order)
  stable <- isTRUE(all(order$fd_consistent[c(last - 1L, last)]) &&
                     abs(order$logLik_change[last]) <= .01 && order$se_change[last] <= .01)
  list(order = order, fitted_k = fit$aghq$k, converged = isTRUE(fit$aghq$converged),
       stable = stable, logLik_error = abs(center[[fitted_k]] + as.numeric(stats::logLik(fit))),
       gradient = fine$gradient, frozen_gradient = frozen,
       frozen_gradient_gap = max(abs(fine$gradient[, fitted_k] - frozen)),
       frozen_hessian = frozen_H,
       hessian = lapply(info, function(x) x$hessian), se = se,
       laplace = laplace, se_ratio = sweep(se, 1L, laplace$se, "/"))
}

# The Gaussian adapter in GLLVModels.jl uses a shared residual SD. Integrate
# analytically in observation space, independent of the quadrature caches:
# y_s ~ N(X_s b + offset_s, L_s L_s' + sigma^2 I). Subset each site to
# observed rows before constructing its covariance, including repeated traits.
.w42_gaussian_reference <- function(fit, tolerance = 1e-9) {
  .w42_check_aghq(fit)
  td <- fit$tmb_data
  par <- fit$opt$par
  b <- par[names(par) == "b_fix"]
  sigma <- exp(par[names(par) == "log_sigma_eps"])
  L <- fit$report$Lambda_B
  if (!.w42_positive(tolerance) || !all(td$family_id_vec == 0L) ||
      !.w42_positive(sigma) || length(b) != ncol(td$X_fix) ||
      isTRUE(fit$integrated_gaussian_diag_B) || !is.matrix(L) || any(!is.finite(L))) {
    cli::cli_abort(c(
      "The exact reference needs a Gaussian model with a shared residual SD and a positive tolerance.",
      ">" = "Use {.code gaussian()}, unconstrained fixed effects and {.code tolerance = 1e-9}."
    ))
  }
  r <- td$y - drop(td$X_fix %*% b) - td$offset_vec
  rows <- which(td$is_y_observed == 1L)
  site <- numeric(td$n_sites)
  for (i in split(rows, td$site_id[rows])) {
    A <- L[td$trait_id[i] + 1L, , drop = FALSE]
    R <- chol(tcrossprod(A) + diag(sigma^2, length(i)))
    z <- forwardsolve(t(R), r[i])
    site[td$site_id[i[1L]] + 1L] <-
      -0.5 * (length(i) * log(2 * pi) + sum(z^2)) - sum(log(diag(R)))
  }
  exact <- sum(site)
  reported <- as.numeric(stats::logLik(fit))
  error <- abs(exact - reported)
  list(exact = exact, site = site, reported = reported, error = error,
       ok = is.finite(error) && error <= tolerance)
}

# Stable reference for gll_log_cloglog_p and gll_dbinom_cloglog. Evaluate
# both tails in log space, including the exact failure term -exp(eta).
# Compare to the separate Julia formula at GLLVModels.jl 36dde4a1a
# (src/families/isdm_laplace.jl). Just above its -20 switch the subtraction
# can lose about 2e-8 per success. This allowance is for Julia only.
.w42_cloglog_parity <- function(eta, y = 1L, n = 1L) {
  valid <- function(x) is.numeric(x) && is.null(dim(x)) &&
    length(x) %in% c(1L, length(eta)) && all(is.finite(x))
  if (!length(eta) || !valid(eta) || any(abs(eta) > 50) ||
      !valid(y) || !valid(n) || any(y != floor(y) | y < 0) ||
      any(n != floor(n) | n < 1 | n > 2^53) || any(y > n)) {
    cli::cli_abort(c(
      "Expected finite predictors in [-50, 50] and integer successes and trials.",
      ">" = "Use 0 <= y <= n with n positive, once or once per predictor."
    ))
  }
  lambda <- exp(eta)
  log_p <- ifelse(eta <= 0, log(-expm1(-lambda)), log1p(-exp(-lambda)))
  left <- eta <= -20
  x <- lambda[left]
  julia_p <- numeric(length(eta))
  julia_p[left] <- eta[left] + log(1 - x / 2 + x^2 / 6 - x^3 / 24)
  julia_p[!left] <- log(1 - exp(-lambda[!left]))
  log_mass <- lchoose(n, y) + y * log_p - (n - y) * lambda
  julia_mass <- lgamma(n + 1) - lgamma(y + 1) - lgamma(n - y + 1) +
    y * julia_p - (n - y) * lambda
  roundoff <- 32 * .Machine$double.eps * pmax(1, abs(log_mass))
  data.frame(eta = eta, log_p = log_p, log_mass = log_mass,
             julia_log_p = julia_p, julia_log_mass = julia_mass,
             ok = abs(log_p - julia_p) <= 3e-8 &
               abs(log_mass - julia_mass) <= 3e-8 * y + roundoff)
}

# A covariance and its inverse have the same spectral condition number.
# Missing curvature (e.g. se = FALSE) is unknown, not evidence of collapse.
.w42_cov_condition <- function(V) {
  if (is.null(V)) return(NA_real_)
  if (!is.matrix(V) || !nrow(V) || nrow(V) != ncol(V) || any(!is.finite(V))) {
    return(Inf)
  }
  ev <- eigen(V, symmetric = TRUE, only.values = TRUE)$values
  if (min(ev) <= 0) Inf else max(ev) / min(ev)
}

# Compare the same Bernoulli-probit panel, rank and design. Never compare
# the variational lower bound with a Laplace log likelihood or AIC.
# A rare trait and a runaway may be different traits. The loading screen
# uses the absolute cutoff from .gllvmTMB_binomial_prevalence_loading_row.
# The VA Schur complement profiles out the site variational parameters.
.w42_binary_degeneracy <- function(laplace, va, prevalence_limit = .1,
                                   loading_limit = 8, condition_limit = 1e8) {
  if (!.w42_positive(prevalence_limit) || prevalence_limit >= 1 ||
      !.w42_positive(loading_limit) || !.w42_positive(condition_limit) ||
      condition_limit < 1) {
    cli::cli_abort(c(
      "Invalid prevalence, loading or condition number threshold.",
      ">" = "Try {.code prevalence_limit = 0.1}, {.code loading_limit = 8} and {.code condition_limit = 1e8}."
    ))
  }
  if (!inherits(laplace, "gllvmTMB_multi") || !inherits(va, "gllvmTMB_va") ||
      !identical(laplace$estimator, "ML") || isTRUE(laplace$aghq$used) ||
      isTRUE(laplace$aghq$penalised) || !is.null(laplace$fixed_effect_priors) ||
      length(laplace$lambda_constraint) || isTRUE(laplace$Xcoef_fixed$has_fixed) ||
      !identical(laplace$random, "z_B") || !identical(va$family, "binomial") ||
      !identical(va$link, "probit") || is.null(va$engine_result$objective) ||
      is.null(va$engine_result$best$par)) {
    cli::cli_abort(c(
      "Expected Laplace and variational probit fits with ordinary latent loadings.",
      ">" = "Fit the same binary data without priors or constraints, first with {.code laplace_auto_refit = FALSE} and then {.code integration = 'va'}."
    ))
  }
  td <- laplace$tmb_data
  raw <- va$engine_result
  vd <- raw$objective$env$data
  same <- function(a, b) identical(as.numeric(a), as.numeric(b))
  L <- laplace$report$Lambda_B
  if (!is.numeric(L) || !identical(dim(L), c(td$n_traits, td$d_B)) ||
      !length(td$y) || !isTRUE(all(td$family_id_vec == 1L & td$link_id_vec == 1L)) ||
      !isTRUE(all(td$n_trials == 1 & td$weights_i == 1 & td$offset_vec == 0)) ||
      !isTRUE(all(vd$n_trials == 1L)) || !isTRUE(va$q == td$d_B) ||
      !same(td$site_id, vd$unit_id) || !same(td$trait_id, vd$trait_id) ||
      !same(td$is_y_observed, vd$is_y_observed) || !same(td$y, vd$y) ||
      !identical(dim(td$X_fix), dim(vd$X)) || !same(td$X_fix, vd$X)) {
    cli::cli_abort(c(
      "The fits must describe the same unweighted Bernoulli-probit model.",
      ">" = "Use identical rows, traits, predictors and rank with one trial per observation."
    ))
  }
  seen <- td$is_y_observed == 1L
  prevalence <- tapply(td$y[seen], td$trait_id[seen], mean)
  rare <- any(prevalence < prevalence_limit)
  lap_max <- max(abs(L))
  va_max <- max(abs(getLoadings(va, level = "unit")))
  schur <- .va_r3_schur_fixed_covariance(raw$objective, raw$best$par, va$n, va$q)
  va_condition <- .w42_cov_condition(schur$covariance)
  va_ok <- identical(va$status, "healthy") && isTRUE(schur$pd) &&
    isTRUE(va_condition <= condition_limit) && isTRUE(va_max < loading_limit)
  lap_pd <- laplace$sd_report$pdHess %||% NA
  lap_condition <- .w42_cov_condition(laplace$sd_report$cov.fixed)
  collapsed <- !lap_pd || lap_condition > condition_limit
  runaway <- !is.finite(lap_max) || lap_max >= loading_limit
  list(prevalence = prevalence, low_prevalence = rare,
       laplace_max = lap_max, va_max = va_max, runaway = runaway,
       laplace_pd = lap_pd, laplace_condition = lap_condition,
       hessian_collapse = collapsed, va_pd = schur$pd, va_condition = va_condition,
       va_well_conditioned = va_ok, flagged = rare && (runaway || collapsed) && va_ok)
}
