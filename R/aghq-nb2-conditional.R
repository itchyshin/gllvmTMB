# Conditional uncertainty for missing NB2 counts (#1739). Each block describes
# one site's scores z and missing rates mu = exp(X beta + offset + Lambda z).
# Coefficients, loadings and sizes stay fixed, including on penalised fits.
# These moments do not provide parameter standard errors or calibrated intervals.
.aghq_nb2_conditional <- function(object, rows = NULL) {
  # Saved fits may predate the health table. Respect either recorded status
  # when available, even if the optimiser itself reported success.
  status <- if (is.list(object)) {
    unique(c(object$convergence_status, object$fit_health$convergence_status))
  }
  if (!inherits(object, "gllvmTMB_multi") || !isTRUE(object$aghq$used) ||
      !identical(object$aghq$route, "template") ||
      !all(status %in% c("converged", "boundary")) ||
      !isTRUE(object$aghq$converged) || !isTRUE(object$opt$convergence == 0)) {
    cli::cli_abort(c(
      "Conditional NB2 moments require a converged AGHQ fit.",
      ">" = "Check convergence and refit with {.code gllvmTMBcontrol(aghq = 7L)}."
    ))
  }
  data <- object$tmb_data
  n <- length(data$y)
  L <- object$report$Lambda_B
  size <- object$report$phi_nbinom2
  beta <- object$opt$par[names(object$opt$par) == "b_fix"]
  active <- names(which(vapply(object$use, isTRUE, logical(1))))
  if (!identical(active, "rr_B") || !is.matrix(L) || !is.numeric(L) ||
      !ncol(L) %in% 1:2 || !isTRUE(ncol(L) == object$d_B) ||
      !isTRUE(nrow(L) == object$n_traits) ||
      length(data$family_id_vec) != n || !all(data$family_id_vec %in% 5L) ||
      length(data$link_id_vec) != n || !all(data$link_id_vec %in% 0L)) {
    cli::cli_abort(c(
      "Conditional moments support log-link NB2 with one or two shared axes only.",
      ">" = "Use {.fn nbinom2} and one {.code latent(..., unique = FALSE)} term."
    ))
  }

  # Read the retained design, never report$eta (which may include the mode).
  # Check lengths before indexing so a truncated saved fit cannot recycle rows.
  vector_n <- function(x) is.numeric(x) && is.null(dim(x)) && length(x) == n
  index_ok <- function(x, m) {
    vector_n(x) && .aghq_is_count(m) && all(is.finite(x) & x >= 0 & x < m & x == floor(x))
  }
  if (!n || !is.numeric(data$y) || !index_ok(data$site_id, object$n_sites) ||
      !index_ok(data$trait_id, nrow(L)) || !vector_n(data$offset_vec) ||
      !vector_n(data$weights_i) || length(data$is_y_observed) != n ||
      !all(data$is_y_observed %in% 0:1) || !is.matrix(data$X_fix) ||
      !is.numeric(data$X_fix) || nrow(data$X_fix) != n ||
      ncol(data$X_fix) != length(beta) || !is.numeric(beta) ||
      !is.numeric(size) || length(size) != nrow(L) || any(!is.finite(size) | size <= 0) ||
      any(!is.finite(L)) || any(!is.finite(beta))) {
    cli::cli_abort(c(
      "The NB2 fit has incomplete row data or invalid fitted parameters.",
      ">" = "Refit with the current package and retain the design, loadings and positive sizes."
    ))
  }
  observed <- data$is_y_observed == 1L
  if (is.null(rows)) rows <- which(!observed)
  if (!is.numeric(rows) || !is.null(dim(rows)) || !length(rows) ||
      any(!is.finite(rows) | rows < 1 | rows > n | rows != floor(rows)) ||
      anyDuplicated(rows) || any(observed[rows])) {
    cli::cli_abort(c(
      "Select distinct missing response rows in the retained training data.",
      ">" = "Use {.code missing = miss_control(response = 'include')} and omit {.arg rows} to select all missing cells."
    ))
  }

  # Preserve requested order within sites. A masked count is never a zero.
  site <- data$site_id + 1L
  groups <- split(as.integer(rows), site[rows])
  observed_rows <- split(which(observed), site[observed])
  blocks <- lapply(groups, function(target) {
    i <- observed_rows[[as.character(site[target[1L]])]]
    w <- data$weights_i[i]
    if (any(!is.finite(w) | w < 0)) {
      cli::cli_abort(c(
        "Observed NB2 rows have invalid likelihood weights.",
        ">" = "Refit with finite, nonnegative weights."
      ))
    }
    i <- i[w > 0]
    y <- data$y[i]
    idx <- c(i, target)
    j <- data$trait_id[idx] + 1L
    eta <- as.vector(data$X_fix[idx, , drop = FALSE] %*% beta) + data$offset_vec[idx]
    if (any(!is.finite(eta)) || any(!is.finite(y) | y < 0 | y != floor(y))) {
      cli::cli_abort(c(
        "NB2 prediction needs finite predictors and observed nonnegative counts.",
        ">" = "Check the design and offsets for this site and mark missing counts as {.code NA}."
      ))
    }
    moments <- .aghq_nb2_site(y, data$weights_i[i], eta, L[j, , drop = FALSE], size[j])
    c(list(rows = target), moments)
  })
  # Conditional moments can exist at a dispersion boundary. Keep that
  # qualification on the result without counting it as another site.
  if (length(status)) {
    attr(blocks, "convergence_status") <- if ("boundary" %in% status) "boundary" else "converged"
    attr(blocks, "boundary_params") <- object$fit_health$boundary_params
  }
  blocks
}

# Observations come first, followed by the prediction rows. Recompute the
# posterior mode and observed precision so this works after saveRDS/readRDS.
.aghq_nb2_site <- function(y, w, eta, L, size) {
  d <- ncol(L)
  obs <- seq_along(y)
  pred <- seq.int(length(y) + 1L, length(eta))
  A <- L[obs, , drop = FALSE]
  B <- L[pred, , drop = FALSE]
  phi <- size[obs]
  base <- eta[obs] - log(phi)
  if (!length(y) || !any(A != 0)) {
    # The likelihood is constant in z. Use exact multivariate lognormal
    # moments, even for a single target or nearly zero loadings.
    V <- tcrossprod(B)
    m <- exp(eta[pred] + diag(V) / 2)
    out <- list(score_mean = numeric(d), score_cov = diag(d), rate_mean = m,
                score_rate_cov = t(B * m), rate_cov = tcrossprod(m) * expm1(V))
    k <- 0L
  } else {
    mode <- .aghq_nb2_mode(y, w, base, A, phi)
    previous <- NULL
    stable <- FALSE
    for (k in c(21L, 41L, 65L, 97L, 129L)) {
      out <- .aghq_nb2_integrate(mode, y, w, A, phi, B, k)
      # Compare before multiplying by exposure. Small exposure can otherwise
      # hide large relative errors in the second moment of the rate.
      current <- unlist(out, use.names = FALSE)
      if (any(!is.finite(current))) break
      if (!is.null(previous) &&
          all(abs(current - previous) <= 1e-9 * pmax(1, abs(current)))) {
        stable <- TRUE
        break
      }
      previous <- current
    }
    if (!stable) {
      cli::cli_abort(c(
        "NB2 conditional moments did not stabilise across quadrature orders.",
        ">" = "Inspect large counts and loadings and check this site by direct integration."
      ))
    }
    scale <- exp(eta[pred] + as.vector(B %*% mode$z))
    m <- out$rate_mean <- out$rate_mean * scale
    out$rate_cov <- out$rate_cov * tcrossprod(scale)
    out$score_rate_cov <- sweep(out$score_rate_cov, 2L, scale, "*")
  }
  # Var(Y | observed) = Cov(mu) + diag(E[mu + mu^2 / size]).
  # The extra NB2 variance includes Var(mu)/size, absent from a plug-in
  # calculation at the conditional mean. Sampling adds no cross-covariance.
  out$sampling_var <- m + (m^2 + diag(out$rate_cov)) / size[pred]
  out$count_cov <- out$rate_cov
  diag(out$count_cov) <- diag(out$count_cov) + out$sampling_var
  if (any(!is.finite(unlist(out))) || any(m <= 0)) {
    cli::cli_abort(c(
      "The requested NB2 moments exceed the numerical range.",
      ">" = "Check the log offsets, fitted rates and dispersion sizes for this site."
    ))
  }
  out$nodes <- k
  out
}

# With x = log(mu / phi), d log p / dx = y * logistic(-x) - phi * logistic(x).
# Evaluate both tails directly to retain curvature near the Poisson limit.
.aghq_nb2_mode <- function(y, w, base, A, phi) {
  z <- numeric(ncol(A))
  loglik <- function(x) {
    y * stats::plogis(x, log.p = TRUE) + phi * stats::plogis(-x, log.p = TRUE)
  }
  for (it in seq_len(80L)) {
    x <- base + as.vector(A %*% z)
    p <- stats::plogis(x)
    q <- stats::plogis(-x)
    g <- as.vector(crossprod(A, w * (y * q - phi * p))) - z
    H <- diag(length(z)) + crossprod(A, A * (w * (y + phi) * p * q))
    if (!all(is.finite(c(g, H)))) break
    U <- tryCatch(chol(H), error = function(e) NULL)
    if (is.null(U)) break
    step <- backsolve(U, forwardsolve(t(U), g))
    gain <- sum(g * step)
    if (!is.finite(gain)) break
    if (gain <= 1e-16) return(list(z = z, x = x, U = U))
    # Damped Newton on the strictly concave conditional log density.
    ll <- loglik(x)
    alpha <- 1
    repeat {
      delta <- alpha * step
      change <- sum(w * (loglik(x + as.vector(A %*% delta)) - ll)) -
        sum(delta * (z + delta / 2))
      if (is.finite(change) && change >= 1e-4 * alpha * gain - 1e-13) break
      alpha <- alpha / 2
      if (alpha < 1e-12) break
    }
    if (alpha < 1e-12) break
    z <- z + delta
  }
  cli::cli_abort(c(
    "The conditional NB2 mode could not be resolved.",
    ">" = "Inspect the observed counts, weights and log offsets before computing uncertainty."
  ))
}

.aghq_nb2_integrate <- function(mode, y, w, A, phi, B, k) {
  grid <- .aghq_grid(ncol(A), k)
  # U'U is the precision. The Jacobian and all constant log densities
  # cancel in the normalised weights. Centre each contribution separately.
  dz <- t(backsolve(mode$U, t(grid$nodes)))
  logw <- grid$logw - rowSums(dz^2) / 2 - as.vector(dz %*% mode$z)
  for (j in seq_along(y)) {
    x <- mode$x[j] + as.vector(dz %*% A[j, ])
    logw <- logw + w[j] * (
      y[j] * (stats::plogis(x, log.p = TRUE) - stats::plogis(mode$x[j], log.p = TRUE)) +
      phi[j] * (stats::plogis(-x, log.p = TRUE) - stats::plogis(-mode$x[j], log.p = TRUE))
    )
  }
  mass <- exp(logw - max(logw))
  mass <- mass / sum(mass)
  # Centred cross-products avoid subtracting two nearly equal raw moments.
  # expm1 retains the variation in rates with almost zero loadings.
  values <- cbind(dz, expm1(tcrossprod(dz, B)))
  mean <- colSums(values * mass)
  V <- crossprod(sweep(values, 2L, mean, "-") * sqrt(mass))
  z <- seq_along(mode$z)
  list(score_mean = mode$z + mean[z], score_cov = V[z, z, drop = FALSE],
       rate_mean = 1 + mean[-z], score_rate_cov = V[z, -z, drop = FALSE],
       rate_cov = V[-z, -z, drop = FALSE])
}
