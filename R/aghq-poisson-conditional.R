# Internal diagnostic for issue 1739. Condition on the retained counts and
# hold the fitted parameters fixed, including any effect of a loading ridge.
# A holdout changes the conditioning set only. It does not refit the model.
# Means are sites x traits, covariances are traits x traits x sites, in
# zero-based TMB ID order. Replicate counts reuse both random effects.
.aghq_poisson_conditional <- function(fit, holdout = NULL, k = NULL) {
  zero_code <- function(x) {
    .aghq_poisson_vector(x, FALSE) && length(x) == 1L && isTRUE(x == 0)
  }
  if (!inherits(fit, "gllvmTMB_multi") || !is.list(fit) ||
      !is.list(fit[["aghq"]]) || !is.list(fit[["opt"]]) ||
      !isTRUE(fit$aghq[["used"]]) || !isTRUE(fit$aghq[["nested_poisson"]]) ||
      isTRUE(fit$aghq[["nested_general"]]) || !isTRUE(fit$aghq[["converged"]]) ||
      !zero_code(fit$opt[["convergence"]])) {
    cli::cli_abort(c(
      "Conditional moments require a converged rank-one nested Poisson AGHQ fit.",
      ">" = "Refit a complete Poisson panel with one factor and unique variances."
    ))
  }
  if (is.null(k)) k <- fit$aghq[["k"]]
  .aghq_poisson_check_k(k)
  if (k < 2L) {
    cli::cli_abort(c(
      "One quadrature node cannot estimate conditional variation.",
      ">" = "Use a higher quadrature order, for example {.code k = 15L}."
    ))
  }
  data <- fit[["tmb_data"]]
  par <- fit$opt[["par"]]
  panel <- .aghq_poisson_check_data(data)
  .aghq_poisson_check_par(par, panel$p, panel$n_fixed)
  if (length(par) != panel$n_fixed + 2 * panel$p) {
    cli::cli_abort(c(
      "The fit has parameters outside the nested Poisson model.",
      ">" = "Use a model with only fixed effects, one shared loading per trait and unique log-SDs."
    ))
  }
  if (is.null(holdout)) holdout <- rep(FALSE, panel$size)
  if (!is.logical(holdout) || !is.null(dim(holdout)) ||
      length(holdout) != panel$size || anyNA(holdout)) {
    cli::cli_abort(c(
      "Invalid Poisson {.arg holdout} mask.",
      ">" = "Supply one TRUE or FALSE per original observation, in TMB row order."
    ))
  }
  # The checked grid uses the same normal rule as the fitter and guards
  # against oversized orders before allocating a dense Jacobi matrix.
  grid <- .aghq_grid(1L, k)
  evaluate <- .aghq_poisson_unique_integrator(data, par, grid, holdout)
  out <- evaluate(par)
  if (!is.list(out) || !all(is.finite(unlist(out, use.names = FALSE)))) {
    cli::cli_abort(c(
      "The Poisson conditional moments could not be evaluated reliably.",
      ">" = "Check the fitted parameters and offsets, and compare higher quadrature orders."
    ))
  }
  out
}

# For each shared node the unique effects are conditionally independent.
# Normalize over the inner nodes separately for each site and trait.
.aghq_poisson_inner_moments <- function(density, shared, predictor, sigma,
                                        z, scale, nodes, terms) {
  # Subtracting a rounded log normalizer can distort even a constant rate
  # in the far tail. Normalize shifted masses and center at the inner mode.
  mass <- exp(do.call(cbind, terms) - do.call(pmax, unname(terms)))
  w <- mass / rowSums(mass)
  mode <- predictor + sigma * z
  delta <- tcrossprod(sigma * scale, nodes)
  link_shift <- rowSums(w * delta)
  rate <- exp(mode + delta)
  mode_rate <- exp(mode)
  rate_mean <- mode_rate + rowSums(w * (rate - mode_rate))
  list(density = density, shared = shared,
       link_mean = mode + link_shift, link_var = rowSums(w * (delta - link_shift)^2),
       rate_mean = rate_mean, rate_var = rowSums(w * (rate - rate_mean)^2))
}

.aghq_poisson_outer_moments <- function(rows, logw, scale, hidden, base, lambda, sd) {
  n <- nrow(base)
  p <- ncol(base)
  collect <- function(name) do.call(cbind, lapply(rows, `[[`, name))
  log_mass <- sweep(collect("density"), 2L, logw, "+")
  peak <- apply(log_mass, 1L, max)
  mass <- exp(log_mass - peak)
  total <- rowSums(mass)
  w <- mass / total
  log_lik <- peak + log(total) + log(scale)
  score <- collect("shared")
  score_mean <- rowSums(score * w)
  score_var <- rowSums(w * (score - score_mean)^2)
  link <- collect("link_mean")
  link_var <- collect("link_var")
  rate <- collect("rate_mean")
  rate_var <- collect("rate_var")
  # A held-out unique effect keeps its Gaussian prior at every shared
  # node. Integrate its lognormal rate exactly, even at zero variance.
  if (length(hidden)) {
    psi <- rep(sd^2, each = n)[hidden]
    link_var[hidden, ] <- psi
    m <- exp(link[hidden, , drop = FALSE] + psi / 2)
    rate[hidden, ] <- m
    rate_var[hidden, ] <- m * (m * expm1(psi))
  }

  # Total covariance = covariance of conditional means across shared
  # nodes + expected diagonal conditional covariance. Center before
  # multiplying to retain small variances at large means.
  summarize <- function(x, inner_var) {
    mean <- matrix(0, n, p)
    cov <- array(0, c(p, p, n))
    for (i in seq_len(n)) {
      ix <- i + n * (seq_len(p) - 1L)
      values <- x[ix, , drop = FALSE]
      anchor <- values[, which.max(w[i, ])]
      mean[i, ] <- anchor + (values - anchor) %*% w[i, ]
      centered <- values - mean[i, ]
      between <- tcrossprod(sweep(centered, 2L, sqrt(w[i, ]), "*"))
      diag(between) <- diag(between) + inner_var[ix, , drop = FALSE] %*% w[i, ]
      cov[, , i] <- between
    }
    list(mean = mean, cov = cov)
  }
  eta <- summarize(link, link_var)
  mu <- summarize(rate, rate_var)
  # With no observed counts the shared score also retains its prior.
  # Use exact joint lognormal moments even for a low-order fitted rule.
  empty <- which(tabulate((hidden - 1L) %% n + 1L, nbins = n) == p)
  if (length(empty)) {
    S <- tcrossprod(as.vector(lambda))
    diag(S) <- diag(S) + sd^2
    log_lik[empty] <- score_mean[empty] <- 0
    score_var[empty] <- 1
    for (i in empty) {
      eta$mean[i, ] <- base[i, ]
      eta$cov[, , i] <- S
      m <- exp(base[i, ] + diag(S) / 2)
      mu$mean[i, ] <- m
      mu$cov[, , i] <- sweep(m * expm1(S), 2L, m, "*")
    }
  }
  count_cov <- mu$cov
  for (j in seq_len(p)) count_cov[j, j, ] <- count_cov[j, j, ] + mu$mean[, j]
  list(log_lik = log_lik, score_mean = score_mean, score_var = score_var,
       link_mean = eta$mean, link_cov = eta$cov,
       rate_mean = mu$mean, rate_cov = mu$cov, count_cov = count_cov)
}
