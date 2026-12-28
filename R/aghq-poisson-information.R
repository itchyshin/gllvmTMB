# Internal uncertainty diagnostic for rank-one, loadings-only Poisson AGHQ
# (#1739). The template and GLLVModels.jl vcov differentiate a frozen grid.
# Moving the grid also differentiates each mode, scale and log Jacobian.
# Neither calculation establishes interval coverage.

# Derivatives with respect to (beta, lambda), on the fitted loading scale.
# A and B are the designs for the fixed predictor and the loading. At z = m
# the conditional score S = lambda' (y - mu) - m vanishes. Since S_m = -h,
# dm = S_theta / h. Differentiate this identity again for d2m, then take
# total derivatives of log(scale) = -log(h)/2 along the mode.
.aghq_poisson_adaptation <- function(y, eta, l, A, B, m) {
  sym <- function(x) x + t(x)
  U <- A + m * B
  mu <- exp(eta + l * m)
  r <- y - mu
  h <- 1 + sum(mu * l^2)
  residual <- sum(l * r) - m
  if (!is.finite(h) || !is.finite(residual) || abs(residual) > 1e-7 * sqrt(h)) {
    cli::cli_abort(c(
      "The stored Poisson site mode is not stationary.",
      ">" = "Refit with more adaptation passes and check the fitted offsets."
    ))
  }
  dm <- drop(crossprod(B, r) - crossprod(U, mu * l)) / h
  ht <- drop(crossprod(U, mu * l^2) + 2 * crossprod(B, mu * l))
  hz <- sum(mu * l^3)
  Stt <- -crossprod(U, (mu * l) * U) - sym(crossprod(B, mu * U))
  d2m <- (Stt - sym(outer(ht, dm)) - hz * tcrossprod(dm)) / h

  W <- U + outer(l, dm)
  dh <- ht + hz * dm
  d2h <- crossprod(W, (mu * l^2) * W) + 2 * crossprod(B, mu * B) +
    2 * sym(crossprod(B, (mu * l) * W)) +
    sym(outer(drop(crossprod(B, mu * l^2)), dm)) + hz * d2m
  list(scale = 1 / sqrt(h), dm = dm, d2m = d2m,
       db = -dh / (2 * h), d2b = (tcrossprod(dh / h) - d2h / h) / 2)
}

.aghq_poisson_site <- function(y, eta, loading, X, grid, mode = 0,
                               trait = seq_along(y)) {
  # Keep a missing row's design and offset for prediction only.
  obs <- !is.na(y)
  q <- ncol(X) + length(loading)
  A <- cbind(X, matrix(0, length(y), length(loading)))
  B <- cbind(matrix(0, length(y), ncol(X)), diag(length(loading))[trait, , drop = FALSE])
  l <- loading[trait]
  # An empty site contributes exactly zero information. Its latent prior
  # gives closed-form lognormal moments even for a low-order fitted rule.
  if (!any(obs)) {
    zero <- list(score = numeric(q), information = matrix(0, q, q))
    mean <- exp(eta + l^2 / 2)
    return(.aghq_poisson_moments(0, zero, zero, mean, mean^2 * expm1(l^2),
                                 mean * (A + l * B)))
  }
  a <- A[obs, , drop = FALSE]
  b <- B[obs, , drop = FALSE]
  lo <- l[obs]
  ad <- .aghq_poisson_adaptation(y[obs], eta[obs], lo, a, b, mode)
  step <- as.vector(grid$nodes) * ad$scale
  z <- mode + step
  k <- length(z)
  # Each row is a node. Include the standard normal density and the change
  # of variables exactly once. Rescale before taking posterior moments.
  link <- outer(z, lo) + rep(eta[obs], each = k)
  mu <- exp(link)
  lw <- grid$logw + stats::dnorm(z, log = TRUE) + log(ad$scale) +
    rowSums(link * rep(y[obs], each = k) - mu) - sum(lgamma(y[obs] + 1))
  if (any(!is.finite(lw))) {
    cli::cli_abort(c(
      "The Poisson log density is not finite at every quadrature node.",
      ">" = "Check the offsets and rescale large predictors before refitting."
    ))
  }
  w <- exp(lw - max(lw))
  ll <- max(lw) + log(sum(w))
  w <- w / sum(w)
  dz <- outer(step, ad$db) + rep(ad$dm, each = k)
  d2scale <- ad$d2b + tcrossprod(ad$db)
  gf <- gm <- matrix(0, k, q)
  Hf <- Hm <- matrix(0, q, q)
  for (j in seq_len(k)) {
    U <- a + z[j] * b
    r <- y[obs] - mu[j, ]
    gf[j, ] <- crossprod(U, r)
    H <- -crossprod(U, mu[j, ] * U)
    Hf <- Hf + w[j] * H

    # Chain rule for log joint(theta, z(theta)) + log(scale).
    fz <- sum(lo * r) - z[j]
    fzz <- -1 - sum(mu[j, ] * lo^2)
    ftz <- drop(crossprod(b, r) - crossprod(U, mu[j, ] * lo))
    cross <- outer(ftz, dz[j, ])
    d2z <- ad$d2m + step[j] * d2scale
    gm[j, ] <- gf[j, ] + fz * dz[j, ] + ad$db
    Hm <- Hm + w[j] * (H + cross + t(cross) + fzz * tcrossprod(dz[j, ]) +
                         fz * d2z + ad$d2b)
  }

  # Hessian of log sum exp = mean Hessian + covariance of node scores.
  combine <- function(g, H) {
    score <- drop(crossprod(w, g))
    centered <- g - rep(score, each = k)
    list(score = score, information = -H - crossprod(centered, w * centered))
  }
  frozen <- combine(gf, Hf)
  moving <- combine(gm, Hm)

  # d E(rate) = E(d rate) + Cov(rate, d log joint). Include both the
  # shift in nodes and the shift in posterior mass at those nodes.
  rate <- exp(outer(z, l[!obs]) + rep(eta[!obs], each = k))
  mean <- drop(crossprod(w, rate))
  centered <- rate - rep(mean, each = k)
  variance <- colSums(w * centered^2)
  gradient <- mean * A[!obs, , drop = FALSE] +
    drop(crossprod(w * z, rate)) * B[!obs, , drop = FALSE] +
    l[!obs] * crossprod(rate, w * dz) + crossprod(centered, w * gm)
  .aghq_poisson_moments(ll, frozen, moving, mean, variance, gradient)
}

.aghq_poisson_moments <- function(ll, frozen, moving, mean, variance, gradient) {
  if (any(!is.finite(c(mean, variance, gradient)))) {
    cli::cli_abort(c(
      "The held-out Poisson rate or its sensitivity is not finite.",
      ">" = "Check offsets and predictor values for the missing responses."
    ))
  }
  list(loglik = ll, frozen = frozen, moving = moving, mean = mean,
       variance = variance, gradient = gradient)
}

# Return derivatives even at a non-stationary fit, but only invert a reliable
# information matrix. Apply the fitted absolute/relative gradient rule to
# each objective separately. Moving-node stationarity need not follow from
# convergence of the frozen surrogate.
.aghq_poisson_curvature <- function(score, information, converged, tolerance) {
  information <- (information + t(information)) / 2
  status <- if (!converged) {
    "fit_not_converged"
  } else if (any(!is.finite(c(score, information)))) {
    "nonfinite"
  } else if (max(abs(score)) > tolerance) {
    "not_stationary"
  } else {
    R <- tryCatch(chol(information), error = function(e) NULL)
    if (is.null(R)) {
      "not_positive_definite"
    } else if (rcond(information) < sqrt(.Machine$double.eps)) {
      "ill_conditioned"
    } else {
      "ok"
    }
  }
  V <- information
  V[] <- NA_real_
  if (status == "ok") V[] <- chol2inv(R)
  list(status = status, score = score, information = information,
       vcov = V, se = sqrt(diag(V)))
}

# Evaluate at the fitted parameters without refitting or using a live TMB
# pointer. Only rows retained by miss_control(response = "include") can
# supply predictions. Rate and count variances condition on the parameters.
# parameter_se uses the full moving-node covariance and is reported apart
# from conditional variation. With a ridge this is local posterior curvature.
.aghq_poisson_information <- function(fit) {
  if (!inherits(fit, "gllvmTMB_multi") || !inherits(fit$family, "family") ||
      !identical(fit$family$family, "poisson") || !identical(fit$family$link, "log") ||
      !isTRUE(fit$aghq$used) || !identical(fit$aghq$route, "template") ||
      !identical(fit$aghq$blocks, "z_B") || !isTRUE(fit$d_B == 1L) ||
      !is.null(fit$lambda_constraint) || !is.null(fit$fixed_effect_priors) ||
      isTRUE(fit$REML)) {
    cli::cli_abort(c(
      "Poisson information requires rank-one, loadings-only AGHQ with a log link.",
      ">" = "Use latent(..., d = 1, unique = FALSE) and check that the fit used AGHQ."
    ))
  }
  d <- fit$tmb_data
  X <- d$X_fix
  p <- fit$n_traits
  n <- length(d$y)
  par <- fit$opt$par
  tau <- fit$aghq$ridge_tau
  modes <- fit$aghq$z_B_mode
  k <- fit$aghq$k
  scalar <- function(x) is.numeric(x) && length(x) == 1L && is.finite(x)
  if (!scalar(k) || k < 2 || k != floor(k) ||
      !scalar(fit$aghq$grad_tol) || fit$aghq$grad_tol < 0 ||
      !scalar(fit$aghq$grad_tol_rel) || fit$aghq$grad_tol_rel < 0) {
    cli::cli_abort(c(
      "Poisson information needs multiple nodes and finite gradient tolerances.",
      ">" = "Refit with aghq = 9 and the default convergence tolerances."
    ))
  }
  if (!scalar(p) || p < 1 || p != floor(p) || !scalar(fit$n_sites) ||
      !is.matrix(X) || nrow(X) != n || !n || any(!is.finite(X)) ||
      length(fit$X_fix_names) != ncol(X) ||
      !identical(names(par), c(rep("b_fix", ncol(X)), rep("theta_rr_B", p))) ||
      any(!is.finite(par)) || !is.numeric(tau) || !isTRUE(tau > 0) ||
      !is.matrix(modes) || nrow(modes) != 1L || ncol(modes) != fit$n_sites ||
      any(!is.finite(modes))) {
    cli::cli_abort(c(
      "The fit lacks the expected Poisson parameters, design or site modes.",
      ">" = "Refit with free loadings and retain the full AGHQ fit."
    ))
  }
  y <- d$y
  if (any(lengths(d[c("is_y_observed", "site_id", "trait_id", "offset_vec",
                      "weights_i")]) != n) ||
      !all(d$is_y_observed %in% 0:1) || !all(d$weights_i %in% 1) ||
      !all(d$site_id %in% (seq_len(fit$n_sites) - 1L)) ||
      !all(d$trait_id %in% (seq_len(p) - 1L)) || any(!is.finite(d$offset_vec))) {
    cli::cli_abort(c(
      "Poisson information needs aligned site, response, mask and offset rows with unit weights.",
      ">" = "Use the original unweighted fit with finite offsets for held-out rows."
    ))
  }
  missing <- which(d$is_y_observed == 0L)
  y[missing] <- NA_real_
  observed <- y[d$is_y_observed == 1L]
  if (any(!is.finite(observed) | observed < 0 | observed != floor(observed))) {
    cli::cli_abort(c(
      "Observed Poisson responses must be finite nonnegative counts.",
      ">" = "Check the counts and mark missing cells as NA before fitting."
    ))
  }
  beta <- seq_len(ncol(X))
  lambda <- ncol(X) + seq_len(p)
  labels <- c(fit$X_fix_names, paste0("Lambda[", seq_len(p), ",1]"))
  loading <- unname(par[lambda])
  eta <- as.vector(X %*% par[beta]) + d$offset_vec
  grid <- .gllvmTMB_aghq_grid(1L, k)
  # One N(0, tau^2) penalty per loading, outside the sum over sites.
  penalty <- sum((loading / tau)^2) / 2
  score <- stats::setNames(numeric(length(par)), labels)
  score[lambda] <- -loading / tau^2
  info <- matrix(0, length(par), length(par), dimnames = list(labels, labels))
  diag(info)[lambda] <- 1 / tau^2
  frozen <- moving <- list(score = score, information = info)
  ll <- 0
  means <- variances <- numeric(length(missing))
  G <- matrix(0, length(missing), length(par), dimnames = list(NULL, labels))
  target <- match(seq_len(n), missing)
  for (i in split(seq_len(n), d$site_id)) {
    site <- .aghq_poisson_site(y[i], eta[i], loading, unname(X[i, , drop = FALSE]),
                               grid, modes[1, d$site_id[i[1]] + 1L], d$trait_id[i] + 1L)
    ll <- ll + site$loglik
    frozen$score <- frozen$score + site$frozen$score
    frozen$information <- frozen$information + site$frozen$information
    moving$score <- moving$score + site$moving$score
    moving$information <- moving$information + site$moving$information
    rows <- target[i[is.na(y[i])]]
    means[rows] <- site$mean
    variances[rows] <- site$variance
    G[rows, ] <- site$gradient
  }
  if (!isTRUE(abs(ll + fit$opt$objective) <= 1e-8 * (1 + abs(ll)))) {
    cli::cli_abort(c(
      "Reconstructed Poisson quadrature disagrees with the fitted log likelihood.",
      ">" = "Check that the data, offsets, parameters and modes come from the same fit."
    ))
  }
  tol <- max(fit$aghq$grad_tol, fit$aghq$grad_tol_rel * abs(penalty - ll))
  finish <- function(x) {
    .aghq_poisson_curvature(x$score, x$information, isTRUE(fit$aghq$converged), tol)
  }
  frozen <- finish(frozen)
  moving <- finish(moving)
  parameter_se <- sqrt(rowSums((G %*% moving$vcov) * G))
  list(target = if (is.finite(tau)) "local_posterior" else "likelihood",
       nobs = length(observed), loglik = ll, penalty = penalty,
       frozen = frozen, moving = moving, rate_gradient = G,
       missing = data.frame(row = missing, rate = means, rate_variance = variances,
                            count_variance = means + variances, parameter_se = parameter_se))
}
