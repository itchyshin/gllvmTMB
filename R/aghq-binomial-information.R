# Rank-one binomial AGHQ information diagnostic (#1739). This is deliberately
# separate from vcov() and predict_missing(). It compares local curvature at
# the fitted point, without asserting that either approximation has coverage.
#
# At site i the conditional predictor is a + lambda * z. X and L are the
# derivatives of a and lambda with respect to (beta, loadings). Both are
# linear in the fitted parameters. All derivatives below are on that scale.

# First four derivatives of the conditional log likelihood with respect to
# eta. The third and fourth enter only through the adaptive change of scale.
.aghq_binomial_derivatives <- function(eta, y, n, link) {
  if (link == "logit") {
    p <- stats::plogis(eta)
    q <- stats::plogis(-eta)
    t <- -n * p * q
    return(list(
      logp = stats::plogis(eta, log.p = TRUE),
      logq = stats::plogis(-eta, log.p = TRUE),
      s = y * q - (n - y) * p, t = t,
      u = t * (q - p), v = t * (1 - 6 * p * q)
    ))
  }

  # Differentiate log Phi(x) on each tail separately. Computing 1 - Phi(x)
  # directly loses all failures for sufficiently large positive predictors.
  tail <- function(x) {
    lp <- stats::pnorm(x, log.p = TRUE)
    s <- exp(stats::dnorm(x, log = TRUE) - lp)
    t <- -s * (x + s)
    u <- -s - (x + 2 * s) * t
    v <- -2 * t * (1 + t) - (x + 2 * s) * u
    # In the far tail the subtraction x + s loses precision that the next
    # two recurrences amplify. Differentiate the continued fraction for
    # the inverse Mills ratio instead: -x + 1/(-x + 2/(-x + ...)).
    i <- which(x < -8)
    if (length(i)) {
      r <- dr <- d2r <- d3r <- numeric(length(i))
      for (j in 16:1) {
        denom <- r - x[i]
        r <- j / denom
        first <- (1 - dr) / denom
        d3r <- r * (6 * first^3 - (6 * first * d2r + d3r) / denom)
        d2r <- r * (2 * first^2 - d2r / denom)
        dr <- r * first
      }
      s[i] <- r - x[i]
      t[i] <- dr - 1
      u[i] <- d2r
      v[i] <- d3r
    }
    list(lp = lp, s = s, t = t, u = u, v = v)
  }
  a <- tail(eta)
  b <- tail(-eta)
  list(logp = a$lp, logq = b$lp,
       s = y * a$s - (n - y) * b$s, t = y * a$t + (n - y) * b$t,
       u = y * a$u - (n - y) * b$u, v = y * a$v + (n - y) * b$v)
}

# Implicitly differentiate m = sum(lambda * s) and log(scale) = -log(H)/2,
# H = 1 - sum(lambda^2 * t). At fixed nodes all four derivatives are zero.
.aghq_binomial_adaptation <- function(m, scale, lambda, X, L, d, adapt) {
  zero <- numeric(ncol(X))
  if (!adapt) {
    return(list(dm = zero, d2m = tcrossprod(zero),
                dl = zero, d2l = tcrossprod(zero)))
  }
  H <- 1 - sum(lambda^2 * d$t)
  if (!is.finite(H) || H <= 0 ||
      abs(sum(lambda * d$s) - m) * scale > 1e-6 ||
      abs(H * scale^2 - 1) > 1e-6) {
    cli::cli_abort(c(
      "The stored nodes do not match the conditional mode and curvature.",
      ">" = "Refit with more adaptation passes or check the frozen nodes with {.code adapt = FALSE}."
    ), class = "gllvmTMB_aghq_information_adaptation")
  }
  sym <- function(A) A + t(A)
  D <- X + m * L
  dm <- drop(crossprod(L, d$s) + crossprod(D, lambda * d$t)) / H
  A <- D + outer(lambda, dm)
  # Sum w_j * Hessian(eta_j), excluding the lambda_j * Hessian(m) term.
  mixed <- function(w) sym(outer(drop(crossprod(L, w)), dm))
  d2m <- (sym(crossprod(L, d$t * A)) + crossprod(A, (lambda * d$u) * A) +
            mixed(lambda * d$t)) / H
  dH <- -drop(2 * crossprod(L, lambda * d$t) + crossprod(A, lambda^2 * d$u))
  d2H <- -(2 * crossprod(L, d$t * L) +
             2 * sym(crossprod(L, (lambda * d$u) * A)) +
             crossprod(A, (lambda^2 * d$v) * A) +
             mixed(lambda^2 * d$u) + sum(lambda^3 * d$u) * d2m)
  list(dm = dm, d2m = d2m, dl = -dH / (2 * H),
       d2l = (tcrossprod(dH / H) - d2H / H) / 2)
}

.aghq_binomial_site <- function(a, lambda, X, L, y, n, observed, link,
                                mode, scale, nodes, logw, adapt) {
  # Retain the design for missing cells, but never read their response or
  # trial placeholders in the likelihood, score or adaptation.
  y[!observed] <- n[!observed] <- 0
  at_mode <- .aghq_binomial_derivatives(a + lambda * mode, y, n, link)
  change <- .aghq_binomial_adaptation(mode, scale, lambda, X, L, at_mode, adapt)
  k <- length(nodes)
  p <- ncol(X)
  log_mass <- logw + log(scale) + sum(lchoose(n, y))
  score <- matrix(0, k, p)
  second <- vector("list", k)
  missing <- which(!observed)
  prob <- matrix(0, k, length(missing))
  dp <- vector("list", k)
  for (j in seq_len(k)) {
    r <- scale * nodes[j]
    z <- mode + r
    dz <- change$dm + r * change$dl
    d2z <- change$d2m + r * (change$d2l + tcrossprod(change$dl))
    eta <- a + lambda * z
    D <- X + z * L + outer(lambda, dz)
    d <- .aghq_binomial_derivatives(eta, y, n, link)
    log_mass[j] <- log_mass[j] + stats::dnorm(z, log = TRUE) +
      sum(y * d$logp + (n - y) * d$logq)
    score[j, ] <- drop(crossprod(D, d$s)) - z * dz + change$dl
    mixed <- outer(drop(crossprod(L, d$s)), dz)
    second[[j]] <- crossprod(D, d$t * D) + mixed + t(mixed) +
      (sum(lambda * d$s) - z) * d2z - tcrossprod(dz) + change$d2l
    if (length(missing)) {
      prob[j, ] <- exp(d$logp[missing])
      slope <- if (link == "logit") prob[j, ] * exp(d$logq[missing]) else
        stats::dnorm(eta[missing])
      dp[[j]] <- slope * D[missing, , drop = FALSE]
    }
  }
  peak <- max(log_mass)
  mass <- exp(log_mass - peak)
  w <- mass / sum(mass)
  gradient <- drop(crossprod(w, score))
  centered <- sweep(score, 2L, gradient)
  # Hessian(log sum exp) = E[Hessian(log mass)] + Cov(score).
  curvature <- crossprod(centered, w * centered)
  # d E[p] = E[dp] + Cov(p, score). The second term accounts for changes
  # in the distribution of z given the other observations at this site.
  jacobian <- crossprod(prob, w * centered)
  for (j in seq_len(k)) {
    curvature <- curvature + w[j] * second[[j]]
    if (length(missing)) jacobian <- jacobian + w[j] * dp[[j]]
  }
  list(nll = -peak - log(sum(mass)), gradient = -gradient, hessian = -curvature,
       probability = drop(crossprod(w, prob)), jacobian = jacobian)
}

# Test conditioning after rescaling to a unit diagonal so changing a
# predictor's measurement units alone cannot invalidate the inverse.
.aghq_information_inverse <- function(H) {
  if (any(!is.finite(H)) || any(diag(H) <= 0)) return(NULL)
  scale <- sqrt(diag(H))
  scaled <- H / outer(scale, scale)
  R <- tryCatch(chol(scaled), error = function(e) NULL)
  if (is.null(R) || rcond(scaled) <= sqrt(.Machine$double.eps)) return(NULL)
  V <- chol2inv(R) / outer(scale, scale)
  if (all(is.finite(V))) V else NULL
}

# Return the observed information and the sensitivity of held-out success
# probabilities. The delta SE measures local parameter uncertainty only.
# No refitting, numerical differentiation, or live TMB tape is required.
.aghq_binomial_information <- function(fit, adapt = TRUE) {
  if (!is.logical(adapt) || length(adapt) != 1L || is.na(adapt)) {
    cli::cli_abort(c(
      "{.arg adapt} must be a single logical value.",
      ">" = "Use TRUE for moving nodes or FALSE to reproduce the frozen objective."
    ), class = "gllvmTMB_aghq_information_adapt")
  }
  if (!inherits(fit, "gllvmTMB_multi") || !isTRUE(fit$aghq$used) ||
      !identical(fit$aghq$blocks, "z_B") || !isTRUE(fit$d_B == 1L) ||
      !identical(fit$family$family, "binomial") ||
      !fit$family$link %in% c("logit", "probit") ||
      isTRUE(fit$Xcoef_fixed$has_fixed) || !is.null(fit$lambda_constraint) ||
      isTRUE(fit$likelihood_weights$active)) {
    cli::cli_abort(c(
      "This diagnostic requires an unweighted rank-one binomial AGHQ fit with free coefficients and loadings.",
      ">" = "Fit a logit or probit model with {.code latent(0 + trait | unit, d = 1, unique = FALSE)} and {.code aghq = 11L}."
    ), class = "gllvmTMB_aghq_information_model")
  }

  # The final adaptation is in the objective's data. fit$tmb_data may still
  # contain the placeholders from the first Laplace fit.
  d <- fit$tmb_obj$env$data
  theta <- fit$opt$par
  p <- length(theta)
  q <- fit$n_traits
  rows <- length(d$y)
  units <- fit$n_sites
  k <- fit$aghq$k
  link <- fit$family$link
  valid_matrix <- function(x, nr, nc) {
    is.matrix(x) && is.numeric(x) && nrow(x) == nr && ncol(x) == nc && all(is.finite(x))
  }
  fields <- c("trait_id", "site_id", "is_y_observed", "n_trials", "offset_vec",
              "family_id_vec", "link_id_vec", "weights_i")
  if (!isTRUE(d$use_aghq == 1) || !isTRUE(d$aghq_d == 1) || rows == 0L ||
      !isTRUE(k > 1L) || !valid_matrix(d$aghq_nodes, k, 1L) ||
      length(d$aghq_logw) != k || any(!is.finite(d$aghq_logw)) ||
      !valid_matrix(d$aghq_mode, units, 1L) || !valid_matrix(d$aghq_Lt, units, 1L) ||
      any(d$aghq_Lt <= 0) || !valid_matrix(d$X_fix, rows, p - q) ||
      any(!is.finite(theta)) || !identical(names(theta),
        c(rep("b_fix", p - q), rep("theta_rr_B", q))) ||
      any(lengths(d[fields]) != rows) ||
      !all(d$site_id %in% (seq_len(units) - 1L)) ||
      !all(d$trait_id %in% (seq_len(q) - 1L)) ||
      !all(d$is_y_observed %in% 0:1) || any(!is.finite(d$offset_vec)) ||
      !all(d$family_id_vec %in% 1L) || !all(d$link_id_vec %in% as.integer(link == "probit")) ||
      !all(d$weights_i %in% 1)) {
    cli::cli_abort(c(
      "The fitted parameter layout, model data or quadrature grid is incompatible.",
      ">" = "Refit the original binomial model and pass its complete fitted object."
    ), class = "gllvmTMB_aghq_information_data")
  }
  obs <- as.logical(d$is_y_observed)
  y <- d$y[obs]
  n <- d$n_trials[obs]
  if (any(!is.finite(y) | !is.finite(n) | y != floor(y) | n != floor(n) |
          y < 0 | y > n)) {
    cli::cli_abort(c(
      "Observed binomial counts or trial sizes are invalid.",
      ">" = "Check that both are whole numbers and successes lie between zero and the trial size."
    ), class = "gllvmTMB_aghq_information_counts")
  }
  fixed <- seq_len(p - q)
  loading <- length(fixed) + seq_len(q)
  a <- drop(d$X_fix %*% theta[fixed]) + d$offset_vec
  lambda <- theta[loading][d$trait_id + 1L]
  gradient <- numeric(p)
  hessian <- matrix(0, p, p)
  nll <- 0
  held <- which(!obs)
  probability <- numeric(length(held))
  jacobian <- matrix(0, length(held), p)
  missing_id <- cumsum(!obs)
  by_site <- split(seq_len(rows), d$site_id)
  for (idx in by_site) {
    i <- d$site_id[idx[1L]] + 1L
    X <- cbind(d$X_fix[idx, , drop = FALSE], matrix(0, length(idx), q))
    L <- matrix(0, length(idx), p)
    L[cbind(seq_along(idx), loading[d$trait_id[idx] + 1L])] <- 1
    site <- .aghq_binomial_site(
      a[idx], lambda[idx], X, L, d$y[idx], d$n_trials[idx], obs[idx], link,
      d$aghq_mode[i, 1L], d$aghq_Lt[i, 1L], d$aghq_nodes[, 1L], d$aghq_logw, adapt
    )
    nll <- nll + site$nll
    gradient <- gradient + site$gradient
    hessian <- hessian + site$hessian
    j <- missing_id[idx[!obs[idx]]]
    probability[j] <- site$probability
    jacobian[j, ] <- site$jacobian
  }
  tolerance <- 1e-6 + 16 * .Machine$double.eps * units * abs(nll)
  if (!is.finite(nll) || !isTRUE(abs(nll - fit$objective_components$likelihood_nll) < tolerance) ||
      any(!is.finite(c(gradient, hessian, probability, jacobian)))) {
    cli::cli_abort(c(
      "The reconstructed binomial quadrature disagrees with the fitted likelihood or derivatives are non-finite.",
      ">" = "Check the model, offsets and stored nodes before interpreting uncertainty."
    ), class = "gllvmTMB_aghq_information_likelihood")
  }

  # The fixed priors are in the R objective. The loading penalty is outside
  # it. Starting from the likelihood alone lets us add both exactly once.
  likelihood_hessian <- hessian
  prior <- fit$fixed_effect_priors$specification
  tau <- fit$aghq$ridge_tau
  penalty <- 0
  if (!is.null(prior)) {
    j <- prior$index
    penalty <- -sum(stats::dnorm(theta[j], prior$mean, prior$sd, log = TRUE))
    gradient[j] <- gradient[j] + (theta[j] - prior$mean) / prior$sd^2
    diag(hessian)[j] <- diag(hessian)[j] + 1 / prior$sd^2
  }
  if (is.finite(tau)) {
    penalty <- penalty + sum(theta[loading]^2) / (2 * tau^2)
    gradient[loading] <- gradient[loading] + theta[loading] / tau^2
    diag(hessian)[loading] <- diag(hessian)[loading] + 1 / tau^2
  }
  expected <- fit$objective_components$fixed_effect_prior_nll + fit$objective_components$ridge_penalty
  if (!isTRUE(abs(penalty - expected) < 1e-8 * (1 + abs(expected)))) {
    cli::cli_abort(c(
      "The reconstructed penalty differs from the fitted objective.",
      ">" = "Check the fixed-effect priors and loading ridge in the original fit."
    ), class = "gllvmTMB_aghq_information_penalty")
  }

  nll <- nll + penalty
  labels <- c(fit$X_fix_names, paste0("loading[", seq_len(q), "]"))
  names(gradient) <- colnames(jacobian) <- labels
  dimnames(hessian) <- dimnames(likelihood_hessian) <- list(labels, labels)
  # A frozen optimum need not be stationary when the nodes move. Apply the
  # fit's own gradient criteria separately to the requested objective.
  tol <- max(fit$aghq$grad_tol, fit$aghq$grad_tol_rel * max(1, abs(nll)))
  covariance <- NULL
  status <- if (!isTRUE(fit$aghq$converged) || !isTRUE(fit$opt$convergence == 0)) {
    "not_converged"
  } else if (max(abs(gradient)) > tol) {
    "not_stationary"
  } else {
    covariance <- .aghq_information_inverse(hessian)
    if (is.null(covariance)) "unreliable_curvature" else "ok"
  }
  se <- rep(NA_real_, length(held))
  if (status == "ok") {
    dimnames(covariance) <- dimnames(hessian)
    se <- sqrt(rowSums((jacobian %*% covariance) * jacobian))
  }
  list(status = status, adaptation = if (adapt) "moving" else "frozen",
       target = if (is.null(prior) && is.infinite(tau)) "likelihood" else "local_posterior",
       calibrated_sampling_covariance = FALSE, nll = nll, gradient = gradient,
       hessian = hessian, likelihood_hessian = likelihood_hessian,
       covariance = covariance, jacobian = jacobian,
       missing = data.frame(model_row = held, probability = probability, parameter_se = se))
}
