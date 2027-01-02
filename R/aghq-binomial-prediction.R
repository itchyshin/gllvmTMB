# Internal check for #1739. Predict a missing count, or a new replicate at
# an explicitly selected model row. A replicate conditions on the original
# observation. This is not leave-one-out prediction. Use the retained rows
# of a rank-one, loadings-only binomial AGHQ fit, with no likelihood weights.
#
# The covariance of the predicted means (local parameter uncertainty) is
# separate from response covariance at fixed parameters. Adding the two
# would miss the change in conditional variance as parameters vary. In
# particular, a Bernoulli mixture is still Bernoulli. No interval calibration
# or change to predict_missing() is implied. The mean, its Jacobian, SE
# and all three covariance matrices are on the count scale. Supply trials
# in the order of rows, using 1 for probabilities. Matrices are dense, so
# select just the rows needed for a joint comparison in a large data set.
.aghq_binomial_prediction <- function(fit, rows = NULL, trials = NULL) {
  if (!inherits(fit, "gllvmTMB_multi") || !isTRUE(fit$aghq$used) ||
      !identical(fit$aghq$blocks, "z_B") || !isTRUE(fit$d_B == 1L) ||
      !identical(fit$family$family, "binomial") ||
      !isTRUE(fit$family$link %in% c("logit", "probit")) ||
      !identical(fit$random, "z_B") || !is.null(fit$lambda_constraint) ||
      isTRUE(fit$REML) || isTRUE(fit$likelihood_weights$active)) {
    cli::cli_abort(c(
      "Prediction requires an ordinary rank-one binomial AGHQ fit.",
      ">" = "Use logit or probit with unique = FALSE, free loadings and unit weights."
    ))
  }
  d <- fit$tmb_data
  par <- fit$opt$par
  p <- ncol(d$X_fix)
  q <- d$n_traits
  n <- length(d$y)
  mode <- fit$aghq$z_B_mode
  tau <- fit$aghq$ridge_tau
  link <- fit$family$link
  fields <- c("family_id_vec", "link_id_vec", "weights_i", "offset_vec",
              "is_y_observed", "n_trials", "trait_id", "site_id")
  if (!isTRUE(
    is.matrix(d$X_fix) && is.numeric(par) && length(q) == 1L && q >= 1 &&
      all(lengths(d[fields]) == n) &&
      identical(names(par), c(rep("b_fix", p), rep("theta_rr_B", q))) &&
      all(is.finite(par)) && nrow(d$X_fix) == n && all(is.finite(d$X_fix)) &&
      d$d_B == 1 && d$use_rr_B == 1 && d$n_lhs_cols_B_lat == 1 &&
      d$use_lv_B == 0 && d$use_diag_B == 0 &&
      all(d$family_id_vec == 1L) &&
      all(d$link_id_vec == as.integer(link == "probit")) &&
      all(d$weights_i == 1) && all(d$offset_vec == 0) &&
      is.numeric(tau) && length(tau) == 1L && tau > 0 &&
      is.matrix(mode) && nrow(mode) == 1 && ncol(mode) == d$n_sites &&
      all(is.finite(mode)) && all(d$is_y_observed %in% 0:1) &&
      all(d$trait_id %in% (seq_len(q) - 1L)) &&
      all(d$site_id %in% (seq_len(d$n_sites) - 1L))
  )) {
    cli::cli_abort(c(
      "The fitted data or parameter map do not match a single latent intercept.",
      ">" = "Refit with one unconstrained latent intercept and no additional random effects."
    ))
  }

  observed <- d$is_y_observed == 1L
  y <- d$y[observed]
  size <- d$n_trials[observed]
  if (!length(y) || any(!is.finite(size) | size < 1 | size != floor(size) | size > 2^53) ||
      any(!is.finite(y) | y < 0 | y != floor(y) | y > size)) {
    cli::cli_abort(c(
      "Invalid observed successes or trial counts.",
      ">" = "Supply whole successes between zero and the positive trial total."
    ))
  }
  if (is.null(rows)) rows <- which(!observed)
  if (!is.numeric(rows) || !is.null(dim(rows)) || !length(rows) ||
      any(!is.finite(rows) | rows != floor(rows) | rows < 1 | rows > n) ||
      anyDuplicated(rows)) {
    cli::cli_abort(c(
      "No valid set of prediction rows was selected.",
      ">" = "Retain missing rows with miss_control(response = 'include') or pass distinct model row numbers."
    ))
  }
  # The fit can store one placeholder trial where both counts were missing.
  if (is.null(trials) && all(size == 1)) trials <- 1L
  if (!is.numeric(trials) || !is.null(dim(trials)) ||
      !length(trials) %in% c(1L, length(rows)) ||
      any(!is.finite(trials) | trials < 1 | trials != floor(trials) | trials > 2^53)) {
    cli::cli_abort(c(
      "Grouped predictions need explicit positive integer trial counts.",
      ">" = "Pass trials = 1 for probabilities or a trial total for each selected row."
    ))
  }
  trials <- rep_len(as.numeric(trials), length(rows))
  # The column order is the native fixed effects followed by the signed
  # loadings. A single prior contribution applies to the entire fit.
  idx <- p + seq_len(q)
  prior <- fit$fixed_effect_priors$specification
  precision <- center <- numeric(length(par))
  precision[idx] <- 1 / tau^2
  if (!is.null(prior)) {
    if (!isTRUE(is.data.frame(prior) && nrow(prior) > 0 &&
                all(c("index", "mean", "sd") %in% names(prior)) &&
                all(prior$index %in% seq_len(p)) && !anyDuplicated(prior$index) &&
                all(is.finite(prior$mean)) && all(is.finite(prior$sd) & prior$sd > 0))) {
      cli::cli_abort(c(
        "Invalid fixed-effect prior specification in the fit.",
        ">" = "Refit with one finite mean and positive SD per selected coefficient."
      ))
    }
    precision[prior$index] <- 1 / prior$sd^2
    center[prior$index] <- prior$mean
  }
  dat <- list(
    x = unname(d$X_fix), loading = diag(q)[d$trait_id + 1L, , drop = FALSE],
    eta = as.vector(d$X_fix %*% par[seq_len(p)]),
    lambda = unname(par[p + d$trait_id + 1L]), modes = mode[1L, d$site_id + 1L],
    sites = split(seq_len(n), d$site_id), observed = observed,
    y = d$y, size = d$n_trials, link = link, target = match(seq_len(n), rows)
  )
  coarse <- .aghq_prediction_integrals(dat, 21L)
  fine <- .aghq_prediction_integrals(dat, 41L)
  info <- fine$information + diag(precision)
  score <- fine$score - precision * (par - center)
  J <- fine$jacobian * trials
  latent <- fine$latent * tcrossprod(trials)
  response <- latent
  diag(response) <- diag(response) + trials * fine$noise

  converged <- isTRUE(fit$aghq$converged) && isTRUE(fit$opt$convergence == 0)
  check <- .aghq_prediction_check(coarse, fine, info, score, converged)
  mean_cov <- check$cov * tcrossprod(trials)
  list(
    predictions = data.frame(
      row = rows, observed = observed[rows], trials = trials,
      probability = fine$probability, expected = trials * fine$probability,
      se = sqrt(diag(mean_cov))
    ),
    mean_cov = mean_cov, latent_cov = latent, response_cov = response,
    jacobian = J, information = info, score = score, nll = fine$nll,
    parameter_target = if (any(precision > 0)) "local_posterior" else "likelihood",
    status = check$status, quadrature_change = check$change
  )
}

# Numerical safeguards only. Measure the change in curvature in units of
# the local parameter covariance, so a weak direction cannot be hidden by
# a well-estimated coefficient. No generalized inverse or diagonal jitter.
.aghq_prediction_check <- function(coarse, fine, info, score, converged) {
  change <- max(vapply(names(fine), function(key) {
    max(abs(fine[[key]] - coarse[[key]]) / (1 + abs(fine[[key]])))
  }, numeric(1)))
  m <- nrow(fine$jacobian)
  withhold <- function(status) {
    list(status = status, change = change, cov = matrix(NA_real_, m, m))
  }
  if (!converged) return(withhold("fit_not_converged"))
  if (!is.finite(change) || change > 1e-5) return(withhold("quadrature_unstable"))
  if (any(!is.finite(info)) || any(!is.finite(score))) return(withhold("weak_information"))
  ev <- eigen(info, symmetric = TRUE, only.values = TRUE)$values
  if (min(ev) <= max(ev) * 1e-8) return(withhold("weak_information"))
  L <- t(chol(info))
  delta <- forwardsolve(L, fine$information - coarse$information)
  change <- max(change, norm(forwardsolve(L, t(delta)), "F"))
  if (change > 1e-5) return(withhold("quadrature_unstable"))
  # A Newton step over 0.01 local standard errors signals a material score
  # at the fitted point even if the optimizer stopped on a frozen rule.
  if (sum(forwardsolve(L, score)^2) > 0.01^2) return(withhold("nonstationary"))
  list(status = "ok", change = change,
       cov = crossprod(forwardsolve(L, t(fine$jacobian))))
}

# Site by site, integrate against the conditional distribution of z given
# observed counts. Keep the grid fixed at the stored mode, with its scale
# determined by observed curvature. The derivative identities below are for
# the integral, not a finite difference of a low-order quadrature rule.
.aghq_prediction_integrals <- function(dat, k) {
  grid <- .gllvmTMB_aghq_grid(1L, k)
  m <- sum(!is.na(dat$target))
  r <- ncol(dat$x) + ncol(dat$loading)
  probability <- noise <- numeric(m)
  latent <- matrix(0, m, m)
  jacobian <- matrix(0, m, r)
  score <- numeric(r)
  information <- matrix(0, r, r)
  nll <- 0
  for (site in dat$sites) {
    obs <- site[dat$observed[site]]
    target <- site[!is.na(dat$target[site])]
    if (length(obs)) {
      mode <- dat$modes[obs[1L]]
      a <- dat$eta[obs]
      b <- dat$lambda[obs]
      y <- dat$y[obs]
      n <- dat$size[obs]
      h <- .aghq_prediction_binomial(a + b * mode, y, n, dat$link)$h
      scale <- 1 / sqrt(1 + sum(h * b^2))
      z <- mode + scale * as.vector(grid$nodes)
      terms <- .aghq_prediction_binomial(a + outer(b, z), y, n, dat$link)
      lw <- grid$logw + log(scale) + stats::dnorm(z, log = TRUE) +
        colSums(terms$ll)
      peak <- max(lw)
      w <- exp(lw - peak)
      nll <- nll - peak - log(sum(w))
      w <- w / sum(w)

      # Observed information = E[-complete Hessian] - Var(complete score).
      X <- dat$x[obs, , drop = FALSE]
      L <- dat$loading[obs, , drop = FALSE]
      S <- cbind(crossprod(terms$s, X), crossprod(terms$s, L) * z)
      s <- as.vector(crossprod(w, S))
      S <- sweep(S, 2, s)
      score <- score + s
      H <- terms$h %*% cbind(w, w * z, w * z^2)
      xl <- crossprod(X, L * H[, 2])
      information <- information + rbind(
        cbind(crossprod(X, X * H[, 1]), xl),
        cbind(t(xl), crossprod(L, L * H[, 3]))
      ) - crossprod(S, S * w)
    } else {
      # No observations means no likelihood or score contribution.
      z <- as.vector(grid$nodes)
      w <- exp(grid$logw + stats::dnorm(z, log = TRUE))
      w <- w / sum(w)
      S <- matrix(0, k, r)
    }
    if (!length(target)) next
    j <- dat$target[target]
    eta <- dat$eta[target] + outer(dat$lambda[target], z)
    pred <- .aghq_prediction_link(eta, dat$link)
    P <- pred$p
    G <- pred$g
    probability[j] <- as.vector(P %*% w)
    noise[j] <- as.vector((P * (1 - P)) %*% w)
    centered <- P - probability[j]
    latent[j, j] <- tcrossprod(centered * rep(w, each = length(j)), centered)
    # d E[p] = E[dp] + Cov(p, score). The second term lets observations
    # of one trait change the predicted probability of another.
    jacobian[j, ] <- cbind(
      dat$x[target, , drop = FALSE] * as.vector(G %*% w),
      dat$loading[target, , drop = FALSE] * as.vector(G %*% (w * z))
    ) + centered %*% (S * w)
  }
  list(nll = nll, score = score, information = information,
       probability = probability, noise = noise, latent = latent,
       jacobian = jacobian)
}

# Match the binomial likelihood's probability floor. A clamped probability
# contributes a constant to the objective and has zero derivatives.
.aghq_prediction_link <- function(eta, link) {
  p <- if (link == "logit") stats::plogis(eta) else stats::pnorm(eta)
  flat <- p <= 1e-12 | p >= 1 - 1e-12
  p[flat] <- pmin(1 - 1e-12, pmax(1e-12, p[flat]))
  g <- if (link == "logit") p * (1 - p) else stats::dnorm(eta)
  g[flat] <- 0
  list(p = p, g = g, flat = flat)
}

.aghq_prediction_binomial <- function(eta, y, n, link) {
  val <- .aghq_prediction_link(eta, link)
  p <- val$p
  if (link == "logit") {
    s <- y - n * p
    h <- n * p * (1 - p)
  } else {
    left <- val$g / p
    right <- val$g / (1 - p)
    s <- y * left - (n - y) * right
    h <- y * left * (left + eta) + (n - y) * right * (right - eta)
  }
  s[val$flat] <- h[val$flat] <- 0
  list(ll = lchoose(n, y) + y * log(p) + (n - y) * log1p(-p), s = s, h = h)
}
