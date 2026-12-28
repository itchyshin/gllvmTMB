# Conditional moments for the ordinary z_B quadrature route (#1739).
# The fitted coefficients and loadings stay fixed. These internal diagnostics
# do not supply parameter SEs or change the mode-based prediction methods.

# Each row of nodes is a standard-normal abscissa. The grid's log weights
# already correct for the standard-normal measure. The adapted density needs
# the prior at z and one Jacobian, constant across nodes within the site.
.aghq_site_moments <- function(grid, mode, Lt, base, L, y, observed, link) {
  z <- sweep(grid$nodes %*% Lt, 2L, mode, "+")
  eta <- tcrossprod(L, z) + base
  mu <- switch(link, log = exp(eta), logit = stats::plogis(eta),
               probit = stats::pnorm(eta))
  log_mass <- grid$logw + rowSums(stats::dnorm(z, log = TRUE))
  if (any(observed)) {
    yy <- y[observed]
    m <- mu[observed, , drop = FALSE]
    if (link == "log") {
      ll <- yy * eta[observed, , drop = FALSE] - m - lgamma(yy + 1)
    } else {
      # Use the fitted Bernoulli likelihood's probability bounds only for
      # node weights. Predictions below use the original inverse link.
      p <- pmin(pmax(m, 1e-12), 1 - 1e-12)
      ll <- yy * log(p) + (1 - yy) * log1p(-p)
    }
    log_mass <- log_mass + colSums(ll)
  }
  peak <- max(log_mass)
  if (!is.finite(peak) || any(!is.finite(mu))) {
    cli::cli_abort(c(
      "The conditional quadrature has non-finite mass or response means.",
      ">" = "Check the offsets and loadings for extreme values before refitting."
    ))
  }
  mass <- exp(log_mass - peak)
  total <- sum(mass)
  w <- mass / total
  score <- as.vector(crossprod(w, z))
  centered <- sweep(z, 2L, score, "-")
  cov <- crossprod(centered * sqrt(w))
  if (link == "log") {
    # Scale before squaring. A finite rate and SD can have infinite
    # variance in double precision. Var(Y | data) = E[mu] + Var(mu).
    scale <- pmax(.Machine$double.xmin, apply(mu, 1L, max))
    rate <- mu / scale
    # Centre before summing so a constant rate has exactly zero spread,
    # even if the normalised weights sum to one minus a rounding error.
    anchor <- rate[, which.max(w)]
    avg <- anchor + as.vector((rate - anchor) %*% w)
    variance <- as.vector((rate - avg)^2 %*% w)
    response_mean <- scale * avg
    mean_sd <- scale * sqrt(variance)
    predictive_sd <- scale * sqrt(variance + avg / scale)
  } else {
    # Evaluate the two Bernoulli tails separately. Subtracting from one
    # loses the failure probability for large positive linear predictors.
    failure <- if (link == "logit") stats::plogis(-eta) else stats::pnorm(-eta)
    response_mean <- pmin(1, as.vector(mu %*% w))
    failure_mean <- pmin(1, as.vector(failure %*% w))
    predictive_sd <- sqrt(response_mean) * sqrt(failure_mean)
    near_one <- response_mean > 0.5
    delta <- mu - response_mean
    delta[near_one, ] <- (failure - failure_mean)[near_one, , drop = FALSE]
    mean_sd <- sqrt(as.vector(delta^2 %*% w))
  }
  list(
    log_marginal = peak + log(total) + sum(log(diag(Lt))),
    mean = score, cov = cov,
    link_mean = base + as.vector(L %*% score),
    link_sd = sqrt(as.vector(tcrossprod(L, centered)^2 %*% w)),
    response_mean = response_mean, mean_sd = mean_sd, predictive_sd = predictive_sd
  )
}

# Return site-by-axis modes, means and SDs in the native loading basis,
# axis-by-axis covariance per site, and predictions in model-row order.
# mean_sd describes uncertainty in a rate or probability. predictive_sd
# includes the variation of a new observation at the same site.
.aghq_conditional_moments <- function(object) {
  a <- if (inherits(object, "gllvmTMB_multi")) object$aghq
  # opt$convergence can describe an intermediate iteration cap (#874).
  if (!isTRUE(a$used) || !identical(a$route, "template") ||
      !identical(a$blocks, "z_B") || !isTRUE(a$converged) ||
      !isTRUE(object$fit_health$converged) ||
      !isTRUE(a$k >= 3L) || isTRUE(object$use$diag_B)) {
    cli::cli_abort(c(
      "Conditional moments need a converged, loadings-only AGHQ template fit.",
      ">" = "Check the fit diagnostics and the integration route.",
      ">" = "Use one ordinary latent term with unique = FALSE and at least three nodes per axis."
    ))
  }
  td <- object$tmb_data
  nr <- length(td$y)
  link <- object$family$link
  poisson <- identical(object$family$family, "poisson") && identical(link, "log")
  binary <- identical(object$family$family, "binomial") && length(link) == 1L &&
    link %in% c("logit", "probit") && length(td$n_trials) == nr &&
    isTRUE(all(td$n_trials == 1))
  if ((!poisson && !binary) || isTRUE(object$likelihood_weights$active) ||
      length(td$weights_i) != nr || !isTRUE(all(td$weights_i == 1))) {
    cli::cli_abort(c(
      "This conditional calculation needs unweighted Poisson or Bernoulli observations.",
      ">" = "Use Poisson with a log link or Bernoulli with a logit or probit link."
    ))
  }

  # tmb_data contains the pre-fit grid stub. Read the final adaptation on
  # the fitted tape. These arrays remain available after an RDS round trip.
  ad <- object$tmb_obj$env$data
  n <- object$n_sites
  d <- object$d_B
  mode <- ad$aghq_mode
  roots <- ad$aghq_Lt
  grid <- list(nodes = ad$aghq_nodes, logw = ad$aghq_logw)
  L <- object$report$Lambda_B
  reference <- object$report$aghq_site_logL
  if (!isTRUE(ad$use_aghq == 1) || !identical(dim(mode), c(n, d)) ||
      !identical(dim(roots), c(n, d * d)) ||
      !identical(dim(L), c(object$n_traits, d)) ||
      !identical(dim(grid$nodes), c(as.integer(a$k^d), d)) ||
      length(grid$logw) != nrow(grid$nodes) || length(reference) != n ||
      any(!is.finite(c(mode, roots, L, grid$nodes, grid$logw, reference)))) {
    cli::cli_abort(c(
      "The final AGHQ grid, loadings or site adaptation is incomplete.",
      ">" = "Refit the model and retain the fitted object with its quadrature data."
    ))
  }

  site <- td$site_id + 1L
  trait <- td$trait_id + 1L
  if (!nr || length(site) != nr || length(trait) != nr ||
      length(td$is_y_observed) != nr || !all(td$is_y_observed %in% 0:1) ||
      !all(site %in% seq_len(n)) || !all(trait %in% seq_len(nrow(L)))) {
    cli::cli_abort(c(
      "The AGHQ model rows have incomplete site, trait or observation indices.",
      ">" = "Refit with the original data and retain the response mask."
    ))
  }
  # Removing all random effects retains the fixed design and offsets, even
  # when the report already includes the fitted score modes.
  base <- stats::predict(object, type = "link", re_form = ~0)$est
  observed <- as.logical(td$is_y_observed)
  by_site <- split(seq_along(site), factor(site, levels = seq_len(n)))
  score <- sd <- matrix(NA_real_, n, d)
  cov <- array(NA_real_, c(d, d, n))
  log_marginal <- numeric(n)
  columns <- c("link_mean", "link_sd", "response_mean", "mean_sd", "predictive_sd")
  predictions <- matrix(NA_real_, length(site), length(columns),
                        dimnames = list(NULL, columns))
  for (s in seq_len(n)) {
    i <- by_site[[s]]
    Lt <- matrix(roots[s, ], d, d)
    if (any(diag(Lt) <= 0) || any(Lt[upper.tri(Lt)] != 0)) {
      cli::cli_abort(c(
        "The AGHQ inverse Cholesky factor is invalid at site {s}.",
        ">" = "Refit the model and check the site adaptation."
      ))
    }
    m <- .aghq_site_moments(grid, mode[s, ], Lt, base[i],
                            L[trait[i], , drop = FALSE], td$y[i], observed[i], link)
    log_marginal[s] <- m$log_marginal
    # Do not report moments for a likelihood different from the fitted one.
    if (abs(log_marginal[s] - reference[s]) > 1e-7) {
      cli::cli_abort(c(
        "The reconstructed AGHQ log likelihood disagrees with the fit at site {s}.",
        ">" = "Check the original responses, offsets and quadrature data before refitting."
      ))
    }
    score[s, ] <- m$mean
    cov[, , s] <- m$cov
    sd[s, ] <- sqrt(diag(m$cov))
    predictions[i, ] <- do.call(cbind, m[columns])
  }
  rows <- data.frame(model_row = seq_along(site), site = site, trait = trait,
                     observed = observed, predictions)
  list(mode = mode, mean = score, sd = sd, cov = cov, rows = rows,
       log_marginal = log_marginal, parameter_uncertainty = FALSE)
}
