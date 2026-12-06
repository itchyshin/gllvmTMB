# COM-Poisson log partition and derivatives in the rate parameterization.
# The cap and large-mode approximation match GLLVModels.jl's reference.
.gllvm_cmp_partition <- function(log_rate, nu) {
  invalid <- c(log_z = NA_real_, d_log_rate = NA_real_, d_nu = NA_real_)
  if (!is.finite(log_rate) || !is.finite(nu) || nu <= 0) {
    return(invalid)
  }
  log_mode <- log_rate / nu
  mode <- exp(log_mode)
  if (!is.finite(mode)) {
    return(invalid)
  }
  if (mode > 8000) {
    return(c(
      log_z = nu * mode - (nu - 1) * (log_mode + log(2 * pi)) / 2 - log(nu) / 2,
      d_log_rate = mode - (nu - 1) / (2 * nu),
      d_nu = mode * (1 - log_mode) - (log_mode + 1) / (2 * nu) - log(2 * pi) / 2
    ))
  }

  counts <- 0:10000
  log_factorials <- lgamma(counts + 1)
  log_weights <- counts * log_rate - nu * log_factorials
  shift <- max(log_weights)
  weights <- exp(log_weights - shift)
  total <- sum(weights)
  # Successive ratios decrease. Bound the omitted mass by a geometric tail.
  ratio <- exp(log_rate - nu * log(10001))
  if (ratio >= 1 || weights[[length(counts)]] * ratio / (1 - ratio) > 1e-12 * total) {
    return(invalid)
  }
  c(log_z = shift + log(total), d_log_rate = sum(counts * weights) / total,
    d_nu = -sum(log_factorials * weights) / total)
}

# Fit trait-specific intercepts and one positive dispersion exponent. `y` is
# trait by site, as in Julia. The likelihood only reads explicitly observed cells.
.gllvm_fit_compoisson_intercepts <- function(y, mask = !is.na(y)) {
  if (!is.matrix(y) || !is.numeric(y) || any(dim(y) < 1L)) {
    cli::cli_abort("Supply a non-empty numeric trait-by-site matrix in {.arg y}.")
  }
  if (!is.matrix(mask) || !is.logical(mask) || anyNA(mask) ||
        !identical(dim(mask), dim(y))) {
    cli::cli_abort(c(
      "{.arg mask} must be a logical matrix matching {.arg y}, with no missing entries.",
      ">" = "Pass a complete logical matrix of the same dimensions, or omit {.arg mask} to use the observed cells."
    ))
  }
  counts <- y[mask]
  if (any(!is.finite(counts) | counts < 0 | counts != floor(counts))) {
    cli::cli_abort(c(
      "Observed cells of {.arg y} must be finite non-negative integer counts.",
      ">" = "Check the count units and use {.arg mask} to exclude unobserved cells."
    ))
  }
  y[!mask] <- 0
  n_obs <- rowSums(mask)
  sum_y <- rowSums(y)
  if (any(sum_y == 0)) {
    cli::cli_abort(c(
      "Each trait needs a positive observed count for a finite log-rate estimate.",
      ">" = "Use a model that allows a zero count rate for traits with only observed zeros."
    ))
  }
  has_variation <- vapply(seq_len(nrow(y)), function(t) {
    length(unique(y[t, mask[t, ]])) > 1L
  }, logical(1))
  if (!any(has_variation)) {
    cli::cli_abort(c(
      "At least one trait needs distinct observed counts to identify the dispersion exponent.",
      ">" = "Use a fixed-dispersion model when every trait has constant observed counts."
    ))
  }
  log_factorials <- sum(lgamma(y + 1))
  p <- nrow(y)
  penalty <- 1e12
  invalid <- list(loss = penalty, gradient = rep(0, p + 1L))
  evaluate <- function(par) {
    beta <- par[seq_len(p)]
    nu <- exp(par[[p + 1L]])
    z <- vapply(beta, .gllvm_cmp_partition, numeric(3), nu = nu)
    if (any(!is.finite(z))) {
      return(invalid)
    }
    loss <- sum(n_obs * z["log_z", ] - sum_y * beta) + nu * log_factorials
    gradient <- c(n_obs * z["d_log_rate", ] - sum_y,
                  nu * (log_factorials + sum(n_obs * z["d_nu", ])))
    if (!is.finite(loss) || loss < 0 || loss >= penalty || any(!is.finite(gradient))) {
      return(invalid)
    }
    list(loss = loss, gradient = gradient)
  }
  upper <- 30
  start <- rowSums(log(y + 0.5) * mask) / n_obs
  if (any(abs(start) >= upper)) {
    cli::cli_abort(c(
      "The initial log-rate lies outside the supported range (-30, 30).",
      ">" = "Check the units and magnitude of the counts before fitting this profile."
    ))
  }
  opt <- stats::optim(
    c(start, 0), fn = function(par) evaluate(par)$loss,
    gr = function(par) evaluate(par)$gradient,
    method = "L-BFGS-B", lower = c(rep(-upper, p), -Inf),
    upper = c(rep(upper, p), Inf),
    control = list(maxit = 500L, factr = 0, pgtol = 1e-7)
  )
  beta <- opt$par[seq_len(p)]
  nu <- exp(opt$par[[p + 1L]])
  at_fit <- evaluate(opt$par)
  # Multiplication by nu can hide a nonzero score at the geometric limit.
  nu_score <- at_fit$gradient[[p + 1L]] / nu
  converged <- opt$convergence == 0L && is.finite(at_fit$loss) && at_fit$loss < penalty &&
    max(abs(at_fit$gradient)) <= 1e-5 && is.finite(nu_score) &&
    abs(nu_score) <= 1e-5 && all(abs(beta) < upper - 0.01)
  list(beta = beta, rate = exp(beta), nu = nu,
       loglik = if (at_fit$loss < penalty) -at_fit$loss else -Inf,
       converged = converged, evaluations = opt$counts[["function"]])
}
