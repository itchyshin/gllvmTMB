## Internal nbinom2 LA-MSPL atoms (Pure-R admit-packet science).
##
## Rate: c_NB2 = 2 * sqrt(p_free / max(I_NB2, 1)).
## I_NB2 is the data-plugin information size
##   sum_t n_t * wbar_t,  wbar_t = ybar_t * phi_hat_t / (phi_hat_t + ybar_t),
## with per-trait method-of-moments phi_hat from (ybar, s^2).
## Not Bernoulli c_n (N_rows), not Gaussian c_N (N_units), not Poisson
## c_P (sum y), and not the placeholder c = 1.
##
## Loading atom: sum_t (sqrt(1 + ||lambda_t||^2 * wbar_t) - 1).
## All-zero traits contribute 0 (Jeffreys-on-beta owns that path).
## Not Bernoulli V_loading. Not Poisson ybar-weighted V_lambda^P. Not Hirose.
##
## Jeffreys-on-phi: DROPPED. Mean-atom GLM-outer W = mu*phi/(phi+mu)
## is unchanged. Helpers are not exported. Registry stays planned.
## These pins do not change the live tape (still unpinned c=1).

.gllvmTMB_mspl_nbinom2_phi_poisson_limit <- 1e8

.gllvmTMB_mspl_nbinom2_trait_moments <- function(y, trait_id) {
  .gllvmTMB_mspl_count_trait_moments(y, trait_id)
}

.gllvmTMB_mspl_nbinom2_phi_hat <- function(ybar, s2) {
  ybar <- .gllvmTMB_mspl_count_numeric(
    ybar, "ybar", nonnegative = TRUE, allow_empty = TRUE
  )
  s2 <- .gllvmTMB_mspl_count_numeric(
    s2, "s2", nonnegative = TRUE, allow_empty = TRUE
  )
  .gllvmTMB_mspl_count_same_length(ybar, s2, "ybar", "s2")
  if (!length(ybar)) {
    return(numeric(0L))
  }
  excess <- s2 - ybar
  .gllvmTMB_mspl_count_check_result(excess, "nbinom2 excess variance")
  use_moments <- ybar > 0 & excess > 1e-8
  phi_hat <- rep(
    .gllvmTMB_mspl_nbinom2_phi_poisson_limit, length(ybar)
  )
  m <- ybar[use_moments]
  d <- excess[use_moments]
  estimate <- (m * m) / d
  ## Avoid rejecting a representable estimate merely because the
  ## intermediate square overflowed or underflowed.
  retry <- !is.finite(estimate) | estimate == 0
  estimate[retry] <- m[retry] * (m[retry] / d[retry])
  phi_hat[use_moments] <- estimate
  .gllvmTMB_mspl_count_check_result(
    phi_hat, "nbinom2 phi_hat", positive = TRUE
  )
}

.gllvmTMB_mspl_nbinom2_wbar <- function(ybar, phi_hat) {
  ybar <- .gllvmTMB_mspl_count_numeric(
    ybar, "ybar", nonnegative = TRUE, allow_empty = TRUE
  )
  phi_hat <- .gllvmTMB_mspl_count_numeric(
    phi_hat, "phi_hat", positive = TRUE, allow_empty = TRUE
  )
  .gllvmTMB_mspl_count_same_length(ybar, phi_hat, "ybar", "phi_hat")
  denominator <- phi_hat + ybar
  wbar <- ybar * phi_hat / denominator
  ## Preserve ordinary arithmetic, but use the equivalent scaled
  ## expression when an intermediate operation loses the result.
  retry <- !is.finite(denominator) | !is.finite(wbar) |
    (ybar > 0 & wbar == 0)
  if (any(retry)) {
    lo <- pmin(ybar[retry], phi_hat[retry])
    hi <- pmax(ybar[retry], phi_hat[retry])
    wbar[retry] <- lo / (1 + lo / hi)
  }
  .gllvmTMB_mspl_count_check_result(
    wbar, "nbinom2 weights", nonnegative = TRUE
  )
}

.gllvmTMB_mspl_nbinom2_trait_wbar <- function(y, trait_id) {
  mom <- .gllvmTMB_mspl_nbinom2_trait_moments(y, trait_id)
  mom$phi_hat <- .gllvmTMB_mspl_nbinom2_phi_hat(mom$ybar, mom$s2)
  mom$wbar <- .gllvmTMB_mspl_nbinom2_wbar(mom$ybar, mom$phi_hat)
  mom
}

.gllvmTMB_mspl_nbinom2_info_size <- function(y, trait_id) {
  tw <- .gllvmTMB_mspl_nbinom2_trait_wbar(y, trait_id)
  .gllvmTMB_mspl_count_info_size(tw)
}

.gllvmTMB_mspl_nbinom2_rate <- function(p_free, y, trait_id) {
  p_free <- .gllvmTMB_mspl_count_numeric(
    p_free, "p_free", scalar = TRUE, positive = TRUE, count = TRUE
  )
  .gllvmTMB_mspl_count_check_result(
    2 * sqrt(p_free / .gllvmTMB_mspl_nbinom2_info_size(y, trait_id)),
    "nbinom2 MSPL rate", positive = TRUE
  )
}

.gllvmTMB_mspl_nbinom2_loading_atom <- function(Lambda, wbar) {
  .gllvmTMB_mspl_count_loading(Lambda, wbar, "wbar")
}

.gllvmTMB_mspl_nbinom2_jeffreys <- function(X, mu, phi) {
  X <- .gllvmTMB_mspl_count_matrix(X, "X")
  mu <- .gllvmTMB_mspl_count_numeric(
    mu, "mu", nonnegative = TRUE, allow_column = TRUE
  )
  phi <- .gllvmTMB_mspl_count_numeric(
    phi, "phi", positive = TRUE, allow_column = TRUE
  )
  if (length(mu) != nrow(X)) {
    cli::cli_abort(c(
      "nbinom2 Jeffreys requires mu length nrow(X).",
      ">" = "Supply one non-negative mean for each row of X."
    ))
  }
  if (length(phi) == 1L) {
    phi <- rep(phi, length(mu))
  }
  if (length(phi) != length(mu)) {
    cli::cli_abort(c(
      "nbinom2 Jeffreys requires scalar or observation-specific phi.",
      ">" = "Supply a single positive phi or one positive phi for each mean."
    ))
  }
  w <- .gllvmTMB_mspl_nbinom2_wbar(mu, phi)
  .gllvmTMB_mspl_count_jeffreys(X, w)
}

.gllvmTMB_mspl_nbinom2_I_phi_one <- function(mu, phi, y_max = NULL) {
  mu <- .gllvmTMB_mspl_count_numeric(
    mu, "mu", scalar = TRUE, nonnegative = TRUE
  )
  phi <- .gllvmTMB_mspl_count_numeric(
    phi, "phi", scalar = TRUE, positive = TRUE
  )
  if (is.null(y_max)) {
    v <- .gllvmTMB_mspl_count_check_result(
      mu + (mu * mu) / phi, "nbinom2 variance", nonnegative = TRUE
    )
    bound <- ceiling(mu + 30 * sqrt(max(v, 1e-12)))
    y_max <- max(80L, .gllvmTMB_mspl_count_ymax(bound))
  } else {
    y_max <- .gllvmTMB_mspl_count_ymax(y_max)
  }
  ## At zero mean the distribution is a point mass at zero,
  ## independent of phi. Avoid evaluating unsupported tail scores.
  if (mu == 0) {
    return(0)
  }
  .gllvmTMB_mspl_count_check_result(
    phi + mu, "nbinom2 score denominator", positive = TRUE
  )
  y <- 0:y_max
  p <- stats::dnbinom(y, mu = mu, size = phi)
  .gllvmTMB_mspl_count_check_result(
    p, "nbinom2 PMF", nonnegative = TRUE
  )
  p_sum <- sum(p)
  if (!is.finite(p_sum) || p_sum <= 0) {
    cli::cli_abort(c(
      "The truncated nbinom2 PMF has no finite positive mass.",
      ">" = "Increase y_max or check that mu and phi give a representable PMF."
    ))
  }
  p <- p / p_sum
  score <- digamma(y + phi) -
    digamma(phi) +
    log(phi / (phi + mu)) +
    (mu - y) / (phi + mu)
  .gllvmTMB_mspl_count_check_result(score, "nbinom2 phi score")
  mean_score <- sum(p * score)
  information <- sum(p * score^2) - mean_score^2
  ## The score variance is non-negative. Recompute in centered form
  ## if cancellation produces a negative result or raw moments overflow.
  if (!is.finite(information) || information < 0) {
    information <- sum(p * (score - mean_score)^2)
  }
  .gllvmTMB_mspl_count_check_result(
    information, "nbinom2 phi information", nonnegative = TRUE
  )
}

.gllvmTMB_mspl_nbinom2_I_phi <- function(mu, phi) {
  mu <- .gllvmTMB_mspl_count_numeric(
    mu, "mu", nonnegative = TRUE, allow_empty = TRUE,
    allow_column = TRUE
  )
  phi <- .gllvmTMB_mspl_count_numeric(
    phi, "phi", scalar = TRUE, positive = TRUE
  )
  vapply(mu, function(m) .gllvmTMB_mspl_nbinom2_I_phi_one(m, phi), numeric(1L))
}

.gllvmTMB_mspl_nbinom2_I_log_phi <- function(mu, phi) {
  phi <- .gllvmTMB_mspl_count_numeric(
    phi, "phi", scalar = TRUE, positive = TRUE
  )
  information <- sum(.gllvmTMB_mspl_nbinom2_I_phi(mu, phi))
  if (information == 0) {
    return(0)
  }
  result <- phi * phi * information
  if (!is.finite(result) || result == 0) {
    result <- phi * (phi * information)
  }
  .gllvmTMB_mspl_count_check_result(
    result, "nbinom2 log-phi information", nonnegative = TRUE
  )
}
