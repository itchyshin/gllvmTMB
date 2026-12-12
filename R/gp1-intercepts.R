# Raw GP-1 log mass in the Julia mean parameterization. The dpois identity
# uses R's stable Poisson evaluation even when a count is very large.
.gllvm_gp1_logmass <- function(y, mu, alpha) {
  mu <- rep_len(mu, length(y))
  g <- 1 + alpha * mu
  h <- 1 + alpha * y
  valid <- is.finite(y) & y >= 0 & y == floor(y) & is.finite(mu) & mu > 0 &
    is.finite(g) & g > 0 & is.finite(h) & h > 0
  log_mass <- rep(-Inf, length(y))
  rate <- (mu[valid] / g[valid]) * h[valid]
  # When y equals mu, h equals g and the exact rate is y. Avoid a
  # divide-then-multiply rounding error in the Poisson deviance.
  equal <- y[valid] == mu[valid]
  rate[equal] <- y[valid][equal]
  log_mass[valid] <- stats::dpois(y[valid], rate, log = TRUE) -
    log1p(alpha * y[valid])
  log_mass
}

# For fixed alpha, the score in each log mean is sum((y - mu) / g^2).
# This leaves only one scalar dispersion profile when there are no latent terms.
.gllvm_fit_gp1_intercepts <- function(y, mask = !is.na(y)) {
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
  trait <- row(y)[mask]
  observed <- split(counts, factor(trait, levels = seq_len(nrow(y))))
  mean_y <- vapply(observed, mean, numeric(1), USE.NAMES = FALSE)
  if (any(!is.finite(mean_y) | mean_y <= 0)) {
    cli::cli_abort(c(
      "Each trait needs a positive observed count for a finite log-mean estimate.",
      ">" = "Use a model that allows a zero mean for traits with only observed zeros."
    ))
  }
  mu <- mean_y[trait]
  beta <- log(mean_y)
  # Use the Julia default dispersion cap and intersect it with observed support.
  upper <- 0.99 * 2
  lower <- max(-upper, -1 / max(counts))
  supported_lower <- lower + 16 * .Machine$double.eps * abs(lower)
  base <- c(-0.1, -0.05, 0, 0.05, 0.1, 0.2, 0.3, 0.5, 0.75, 1, 1.5)
  grid <- c(supported_lower, base[base > supported_lower & base < upper], upper)
  penalty <- 1e12
  profile <- function(alpha) {
    log_mass <- .gllvm_gp1_logmass(counts, mu, alpha)
    loss <- -sum(log_mass)
    if (!is.finite(loss) || loss >= penalty || any(log_mass > 1e-8)) {
      return(penalty)
    }
    loss
  }
  scores <- vapply(grid, profile, numeric(1))
  best <- which.min(scores)
  interval <- grid[c(max(1L, best - 1L), min(length(grid), best + 1L))]
  refine <- stats::optimize(profile, interval, tol = 1e-10)
  dispersion <- if (refine$objective < scores[[best]]) refine$minimum else grid[[best]]
  loss <- min(refine$objective, scores[[best]])

  profile_slope <- function(alpha) {
    g <- 1 + alpha * mu
    h <- 1 + alpha * counts
    sum((counts - 1) * counts / h - counts * mu / g - mu * (counts - mu) / g^2)
  }
  slope <- profile_slope(dispersion)
  # Once the loss rounds off, refine the stationary point using its score.
  if (loss < penalty && is.finite(slope) && abs(slope) > 1e-5 &&
        all(vapply(interval, profile, numeric(1)) < penalty)) {
    ends <- vapply(interval, profile_slope, numeric(1))
    if (all(is.finite(ends)) && ends[[1L]] > 0 && ends[[2L]] < 0) {
      root <- stats::uniroot(profile_slope, interval, f.lower = ends[[1L]],
                             f.upper = ends[[2L]], tol = 1e-12)
      candidate <- profile(root$root)
      step <- root$root - dispersion
      small_descent <- abs(step) <= sqrt(.Machine$double.eps) * max(1, abs(dispersion)) &&
        step * profile_slope(dispersion + step / 2) > 0
      if (candidate < penalty && (candidate <= loss || small_descent) &&
          abs(root$f.root) < abs(slope)) {
        dispersion <- root$root
        loss <- candidate
        slope <- root$f.root
      }
    }
  }
  margin <- sqrt(.Machine$double.eps) * max(abs(lower), .Machine$double.eps)
  converged <- loss < penalty && is.finite(slope) && abs(slope) <= 1e-5 &&
    dispersion > lower + margin && dispersion < upper - margin && max(beta) < 29.99
  list(beta = beta, mean = mean_y, dispersion = dispersion,
       loglik = if (loss < penalty) -loss else -Inf, converged = converged)
}
