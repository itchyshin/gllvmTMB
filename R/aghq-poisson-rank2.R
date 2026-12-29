## #1739. Conditional moments for missing Poisson responses, with the
## fitted coefficients and loadings held fixed. This internal diagnostic
## does not supply parameter SEs or calibrated intervals to predict_missing().
## Scores at distinct sites are independent conditional on the parameters.
## Keep one covariance block per site, indexed by the original model rows.
## rate_mean and rate_cov describe the Poisson means. count_cov also
## includes sampling variation. score_rate_cov has axes in rows.
.aghq_poisson_rank2_prediction <- function(fit, k = 31L) {
  if (!.aghq_is_count(k, 3L) || k > 100L) {
    cli::cli_abort(c(
      "The two-axis Poisson check needs 3 to 100 nodes per axis.",
      ">" = "Pass an integer such as {.code k = 31L} for the first rule."
    ))
  }
  if (!inherits(fit, "gllvmTMB_multi") || !is.list(fit) ||
      !is.list(fit$use) || !is.list(fit$opt) || !is.list(fit$tmb_data) ||
      !is.list(fit$report) ||
      (!is.null(fit$likelihood_weights) && !is.list(fit$likelihood_weights)) ||
      !is.list(fit$aghq) || !identical(.aghq_route(fit), "template") ||
      !identical(fit$aghq$blocks, "z_B") || !isTRUE(fit$d_B == 2L) ||
      !isTRUE(fit$use$rr_B) || isTRUE(fit$use$diag_B) || isTRUE(fit$use$lv_B) ||
      !isTRUE(fit$aghq$converged) || !isTRUE(fit$opt$convergence == 0) ||
      isTRUE(fit$likelihood_weights$active)) {
    cli::cli_abort(c(
      "Conditional moments require a converged, unweighted two-axis Poisson AGHQ fit.",
      ">" = "Use a single {.code latent(..., d = 2, unique = FALSE)} term and check AGHQ convergence."
    ), class = "gllvmTMB_aghq_poisson_rank2_unsupported")
  }

  d <- fit$tmb_data
  L <- fit$report$Lambda_B
  n <- length(d$y)
  valid <- function(x) is.numeric(x) && is.null(dim(x)) && length(x) == n && all(is.finite(x))
  index <- function(x, size) valid(x) && all(x == floor(x) & x >= 0 & x < size)
  if (!n || !.aghq_is_count(fit$n_sites) || !.aghq_is_count(fit$n_traits, 2L) ||
      !is.matrix(L) || !is.numeric(L) || any(!is.finite(L)) ||
      !all(dim(L) == c(fit$n_traits, 2L)) || !valid(fit$report$eta) ||
      !index(d$site_id, fit$n_sites) || !index(d$trait_id, fit$n_traits) ||
      !index(d$is_y_observed, 2L) || !valid(d$family_id_vec) || any(d$family_id_vec != 2L) ||
      !valid(d$link_id_vec) || any(d$link_id_vec != 0L) ||
      !valid(d$weights_i) || any(d$weights_i[d$is_y_observed == 1L] != 1)) {
    cli::cli_abort(c(
      "The AGHQ rows or loadings do not describe an unweighted Poisson log-link model.",
      ">" = "Refit with {.code family = poisson()} and retain the original data and report."
    ), class = "gllvmTMB_aghq_poisson_rank2_data")
  }
  seen <- d$is_y_observed == 1L
  y <- d$y[seen]
  if (!is.numeric(d$y) || !is.null(dim(d$y)) || any(!is.finite(y)) ||
      any(y < 0 | y != floor(y) | y > 2^53)) {
    cli::cli_abort(c(
      "Observed Poisson responses must be finite nonnegative counts.",
      ">" = "Check observed rows and mark missing responses with {.code NA} before fitting."
    ), class = "gllvmTMB_aghq_poisson_rank2_data")
  }
  if (all(seen)) return(list())

  # The stored eta can already contain the modes. Use the same convention
  # as predict(), including offsets on rows omitted from the likelihood.
  mode <- .aghq_conditional_modes(fit)
  eta <- .aghq_conditional_training_eta(fit)
  grids <- lapply(c(k, k + 10L), function(order) .aghq_grid(2L, order))
  site <- d$site_id + 1L
  rows <- split(seq_len(n), site)
  lapply(rows[as.character(sort(unique(site[!seen])))], function(i) {
    obs <- i[seen[i]]
    target <- i[!seen[i]]
    s <- site[i[1L]]
    a <- L[d$trait_id[obs] + 1L, , drop = FALSE]
    b <- L[d$trait_id[target] + 1L, , drop = FALSE]
    out <- .aghq_poisson_rank2_site(d$y[obs], eta[obs], a, eta[target], b,
                                    mode[s, ], grids, s)
    c(list(model_row = target), out)
  })
}

.aghq_poisson_rank2_site <- function(y, eta, A, target_eta, B, mode, grids, site) {
  fail <- function() {
    cli::cli_abort(c(
      "Poisson conditional moments are unreliable at site {site}.",
      ">" = "Check offsets, loadings and convergence, then compare higher quadrature orders."
    ), class = "gllvmTMB_aghq_poisson_rank2_unreliable")
  }
  mu <- exp(eta)
  if (any(!is.finite(mu)) || any(!is.finite(target_eta))) fail()
  log_mass <- sum(stats::dpois(y, mu, log = TRUE))

  # If no observations inform the two scores, use the exact lognormal
  # moments. A finite grid can miss most of the second moment in the tail.
  if (!any(A != 0)) {
    log_mean <- target_eta - drop(B %*% mode) + rowSums(B^2) / 2
    score_mean <- numeric(2L)
    score_cov <- diag(2L)
    relative_cov <- expm1(tcrossprod(B))
    cross <- t(B)
    log_likelihood <- log_mass
  } else {
    # H = R'R. Each row displacement is (R^{-1} u)' for a standard
    # normal node u, as in GLLVModels.aghq_adaptation.
    H <- diag(2L) + crossprod(A, A * mu)
    if (any(!is.finite(H))) fail()
    R <- tryCatch(chol(H), error = function(e) fail())
    gradient <- drop(crossprod(A, y - mu)) - mode
    # A stale report can put the rule far from the conditional mode.
    # Check the residual gradient in local standard deviation units.
    step <- forwardsolve(t(R), gradient)
    if (any(!is.finite(step)) || max(abs(step)) > 1e-3) fail()

    integrate_site <- function(grid) {
      dz <- t(backsolve(R, t(grid$nodes)))
      delta <- tcrossprod(dz, A)
      # Log joint relative to the stored mode. Subtract the linear term
      # analytically so a large constant Poisson loss cannot erase the
      # weight differences. The grid already includes the GH correction.
      lw <- grid$logw - rowSums(dz^2) / 2 + drop(dz %*% gradient) -
        drop((expm1(delta) - delta) %*% mu)
      peak <- max(lw)
      if (!is.finite(peak)) fail()
      normalizer <- peak + log(sum(exp(lw - peak)))
      lw <- lw - normalizer
      w <- exp(lw)
      shift <- drop(crossprod(dz, w))
      z <- sweep(dz, 2L, shift) * sqrt(w)

      # Scale out the target offsets. Compute sqrt(w) * (rate/E(rate) - 1)
      # before the cross-product to avoid raw second-moment subtraction.
      v <- tcrossprod(dz, B)
      if (any(!is.finite(v))) fail()
      log_ratio <- apply(v, 2L, function(x) {
        # A tiny loading can still give substantial rate variance when
        # exposure is large. Keep its deviation from one on both scales.
        if (max(abs(x)) < 0.5) return(log1p(sum(w * expm1(x))))
        t <- lw + x
        m <- max(t)
        m + log(sum(exp(t - m)))
      })
      centered <- sweep(v, 2L, log_ratio)
      r <- exp(centered + lw / 2) - sqrt(w)
      small <- abs(centered) < 0.5
      r[small] <- sqrt(w)[row(centered)[small]] * expm1(centered[small])
      list(log_integral = normalizer, shift = shift, score_cov = crossprod(z),
           log_ratio = log_ratio, relative_cov = crossprod(r), cross = crossprod(z, r))
    }

    # Compare every moment on an offset-free scale. A small fitted rate
    # must not hide an inaccurate relative variance or cross-covariance.
    lo <- integrate_site(grids[[1L]])
    hi <- integrate_site(grids[[2L]])
    x <- unlist(lo, use.names = FALSE)
    ref <- unlist(hi, use.names = FALSE)
    if (any(!is.finite(c(x, ref))) || any(abs(x - ref) > 1e-6 * pmax(1, abs(ref)))) fail()
    score_mean <- mode + hi$shift
    score_cov <- hi$score_cov
    log_mean <- target_eta + hi$log_ratio
    relative_cov <- hi$relative_cov
    cross <- hi$cross
    log_likelihood <- log_mass + sum(stats::dnorm(mode, log = TRUE)) -
      sum(log(diag(R))) + hi$log_integral
  }
  rate <- exp(log_mean)
  rate_cov <- sweep(relative_cov * rate, 2L, rate, "*")
  count_cov <- rate_cov
  diag(count_cov) <- diag(rate_cov) + rate
  out <- list(log_likelihood = log_likelihood, score_mean = unname(score_mean),
              score_cov = unname(score_cov), rate_mean = unname(rate),
              rate_cov = unname(rate_cov), count_cov = unname(count_cov),
              score_rate_cov = unname(sweep(cross, 2L, rate, "*")))
  if (any(rate <= 0) || any(!is.finite(unlist(out)))) fail()
  out
}
