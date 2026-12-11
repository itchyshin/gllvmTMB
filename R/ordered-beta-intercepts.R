.gllvm_ordered_beta_mean_min <- 1e-12

# Per-cell log density and scores in eta, c0, c1 and precision.
.gllvm_ordered_beta_terms <- function(y, eta, c0, c1, precision) {
  a <- eta - c0
  b <- eta - c1
  at_zero <- y == 0
  at_one <- y == 1
  interior <- !at_zero & !at_one
  logp <- numeric(length(y))
  score <- matrix(0, length(y), 4L)

  logp[at_zero] <- stats::plogis(-a[at_zero], log.p = TRUE)
  score[at_zero, 2L] <- stats::plogis(a[at_zero])
  score[at_zero, 1L] <- -score[at_zero, 2L]
  logp[at_one] <- stats::plogis(b[at_one], log.p = TRUE)
  score[at_one, 1L] <- stats::plogis(-b[at_one])
  score[at_one, 3L] <- -score[at_one, 1L]

  ai <- a[interior]
  bi <- b[interior]
  yi <- y[interior]
  gap <- c1 - c0
  gap_mass <- -expm1(-gap)
  # Factor the difference of two logistic CDFs to avoid subtracting two ones.
  log_mass <- stats::plogis(ai, log.p = TRUE) +
    stats::plogis(-bi, log.p = TRUE) + log(gap_mass)
  mu_raw <- stats::plogis(eta[interior])
  lower_mean <- .gllvm_ordered_beta_mean_min
  mu <- pmin(pmax(mu_raw, lower_mean), 1 - lower_mean)
  shape1 <- precision * mu
  shape2 <- precision * (1 - mu)
  logp[interior] <- log_mass + stats::dbeta(yi, shape1, shape2, log = TRUE)

  d_shape1 <- digamma(precision) - digamma(shape1) + log(yi)
  d_shape2 <- digamma(precision) - digamma(shape2) + log1p(-yi)
  d_mu <- ifelse(mu == mu_raw, mu * (1 - mu), 0)
  left_tail <- stats::plogis(-ai)
  right_tail <- stats::plogis(bi)
  gap_score <- exp(-gap) / gap_mass
  score[interior, 1L] <- left_tail - right_tail +
    precision * d_mu * (d_shape1 - d_shape2)
  score[interior, 2L] <- -left_tail - gap_score
  score[interior, 3L] <- right_tail + gap_score
  score[interior, 4L] <- mu * d_shape1 + (1 - mu) * d_shape2
  list(logp = logp, score = score)
}

# Fit trait intercepts, shared ordered cutpoints, and one Beta precision.
.gllvm_fit_ordered_beta_intercepts <- function(y, mask = !is.na(y)) {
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
  response <- y[mask]
  if (any(!is.finite(response) | response < 0 | response > 1)) {
    cli::cli_abort(c(
      "Observed responses must be finite and in [0, 1].",
      ">" = "Check that the observed values are proportions and mask any unobserved cells."
    ))
  }
  if (!all(c(0, 1) %in% response) || !any(response > 0 & response < 1)) {
    cli::cli_abort(c(
      "Estimating both cutpoints requires observed zeros, ones, and interior values.",
      ">" = "Use a model for the support present in the observed data when any of the three response classes is absent."
    ))
  }
  p <- nrow(y)
  trait <- row(y)[mask]
  observed <- split(response, factor(trait, levels = seq_len(p)))
  interior <- lapply(observed, function(x) x[x > 0 & x < 1])
  if (any(lengths(interior) == 0L & lengths(lapply(observed, unique)) != 2L)) {
    cli::cli_abort(c(
      "Each trait needs an interior response or both endpoints for a finite intercept.",
      ">" = "For traits observed at one endpoint only, use a model that can represent a boundary intercept."
    ))
  }
  if (!any(lengths(lapply(interior, unique)) > 1L)) {
    cli::cli_abort(c(
      "At least one trait needs distinct interior responses to estimate the precision.",
      ">" = "Use a model with fixed precision when the observed interiors have no within-trait variation."
    ))
  }

  start <- vapply(observed, function(x) mean(stats::qlogis(pmin(pmax(x, 1e-3), 1 - 1e-3))),
                  numeric(1), USE.NAMES = FALSE)
  penalty <- 1e12
  invalid <- list(loss = penalty, gradient = rep(0, p + 3L), natural = c(Inf, Inf))
  evaluate <- function(par) {
    c0 <- par[[p + 1L]]
    gap <- exp(par[[p + 2L]])
    c1 <- c0 + gap
    precision <- exp(par[[p + 3L]])
    if (any(!is.finite(c(c0, c1, precision))) || c0 >= c1 || precision <= 0) {
      return(invalid)
    }
    terms <- .gllvm_ordered_beta_terms(response, par[trait], c0, c1, precision)
    loss <- -sum(terms$logp)
    if (!is.finite(loss) || loss >= penalty || any(!is.finite(terms$score))) {
      return(invalid)
    }
    totals <- colSums(terms$score)
    gradient <- -c(as.vector(rowsum(terms$score[, 1L], trait)),
                   totals[[2L]] + totals[[3L]], gap * totals[[3L]],
                   precision * totals[[4L]])
    if (any(!is.finite(gradient))) {
      return(invalid)
    }
    list(loss = loss, gradient = gradient, natural = -totals[3:4])
  }
  loss <- function(par) evaluate(par)$loss
  gradient <- function(par) evaluate(par)$gradient
  opt <- stats::optim(c(start, -1, log(2), log(10)), loss, gradient,
                      method = "BFGS", control = list(maxit = 500L, reltol = 1e-16))
  par <- opt$par
  at_fit <- evaluate(par)
  # Near the optimum, summing many log densities can hide the change in loss
  # before the score reaches tolerance. Try one local Newton correction.
  if (opt$convergence == 0L && at_fit$loss < penalty && max(abs(at_fit$gradient)) > 1e-5) {
    curvature <- tryCatch(chol(stats::optimHess(par, loss, gradient)), error = function(e) NULL)
    if (!is.null(curvature)) {
      delta <- backsolve(curvature, forwardsolve(t(curvature), at_fit$gradient))
      candidate <- evaluate(par - delta)
      # The midpoint score resolves descent when the summed loss rounds off.
      midpoint <- evaluate(par - delta / 2)
      if (candidate$loss < penalty && midpoint$loss < penalty &&
          sum(delta * midpoint$gradient) > 0 &&
          max(abs(c(candidate$gradient, candidate$natural))) <= 1e-5) {
        par <- par - delta
        at_fit <- candidate
      }
    }
  }
  beta <- par[seq_len(p)]
  c0 <- par[[p + 1L]]
  # Clipping every interior mean leaves the common location unidentified.
  fitted_mu <- stats::plogis(beta[lengths(interior) > 0L])
  lower_mean <- .gllvm_ordered_beta_mean_min
  anchored <- any(fitted_mu > lower_mean & fitted_mu < 1 - lower_mean)
  converged <- opt$convergence == 0L && at_fit$loss < penalty && anchored &&
    max(abs(c(at_fit$gradient, at_fit$natural))) <= 1e-5
  list(beta = beta, cutpoints = c(c0, c0 + exp(par[[p + 2L]])),
       precision = exp(par[[p + 3L]]),
       loglik = if (at_fit$loss < penalty) -at_fit$loss else -Inf,
       converged = converged, evaluations = opt$counts[["function"]])
}
