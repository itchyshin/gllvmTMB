## Internal nbinom1 LA-MSPL atoms (Pure-R admit-packet science).
##
## Rate: c_NB1 = 2 * sqrt(p_free / max(I_NB1, 1)).
## I_NB1 is the data-plugin information size
##   sum_t n_t * I_eta(ybar_t, phi_hat_t),
## the PMF-summed exact eta-information at the trait mean, with
## per-trait method-of-moments phi_hat from (ybar, s^2).
## Not quasi sum mu/(1+phi), not sum mu, not sum y, not c_P, not c=1.
##
## Loading atom: sum_t (sqrt(1 + ||lambda_t||^2 * Ibar_t) - 1).
## All-zero traits contribute 0. Not Bernoulli V_loading. Not Poisson
## ybar-weighted V_lambda^P. Not Hirose. Not the NB2 wbar atom.
##
## Dedicated phi atom: OPEN / not pinned as a keep. Mean-atom exact
## I_eta is not a phi -> 0 repair. Helpers are not exported. Registry
## stays planned. These pins do not change the live tape.

.gllvmTMB_mspl_nbinom1_phi_poisson_limit <- 1e-8

.gllvmTMB_mspl_nbinom1_trait_moments <- function(y, trait_id) {
  .gllvmTMB_mspl_count_trait_moments(y, trait_id)
}

.gllvmTMB_mspl_nbinom1_phi_hat <- function(ybar, s2) {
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
  positive_mean <- ybar > 0
  ratio <- numeric(length(ybar))
  ratio[positive_mean] <- s2[positive_mean] / ybar[positive_mean]
  .gllvmTMB_mspl_count_check_result(
    ratio, "nbinom1 variance-to-mean ratio", nonnegative = TRUE
  )
  phi_hat <- ifelse(
    ratio > 1 + 1e-8,
    ratio - 1,
    .gllvmTMB_mspl_nbinom1_phi_poisson_limit
  )
  .gllvmTMB_mspl_count_check_result(
    phi_hat, "nbinom1 phi_hat", positive = TRUE
  )
}

## PMF-summed exact I_eta (score outer product). Tail via qnbinom.
## This is the science pin, not the live-tape ymax truncation.
.gllvmTMB_mspl_nbinom1_exact_I_eta <- function(mu, phi, tail_prob = 1e-13) {
  mu <- .gllvmTMB_mspl_count_numeric(
    mu, "mu", scalar = TRUE, nonnegative = TRUE
  )
  phi <- .gllvmTMB_mspl_count_numeric(
    phi, "phi", scalar = TRUE, positive = TRUE
  )
  tail_prob <- .gllvmTMB_mspl_count_numeric(
    tail_prob, "tail_prob", scalar = TRUE, positive = TRUE
  )
  if (tail_prob >= 1 || 1 - tail_prob >= 1) {
    cli::cli_abort(c(
      "tail_prob must give a representable quantile probability strictly between zero and one.",
      ">" = "Choose a tail_prob between zero and one, such as 1e-13."
    ))
  }
  if (mu == 0) {
    return(0)
  }
  size <- .gllvmTMB_mspl_count_check_result(
    mu / phi, "nbinom1 size", positive = TRUE
  )
  prob <- 1 / (1 + phi)
  if (!is.finite(prob) || prob <= 0 || prob >= 1) {
    cli::cli_abort(c(
      "The nbinom1 success probability is outside the open unit interval.",
      ">" = "Choose a positive phi that yields a representable probability strictly between zero and one."
    ))
  }
  ymax <- stats::qnbinom(1 - tail_prob, size = size, prob = prob)
  ymax <- .gllvmTMB_mspl_count_ymax(ymax)
  y <- 0:ymax
  pmf <- stats::dnbinom(y, size = size, prob = prob)
  .gllvmTMB_mspl_count_check_result(
    pmf, "nbinom1 PMF", nonnegative = TRUE
  )
  .gllvmTMB_mspl_count_check_result(
    sum(pmf), "nbinom1 PMF mass", positive = TRUE
  )
  score_eta <- size * (digamma(y + size) - digamma(size) + log(prob))
  .gllvmTMB_mspl_count_check_result(score_eta, "nbinom1 eta score")
  .gllvmTMB_mspl_count_check_result(
    sum(pmf * score_eta^2), "nbinom1 eta information", nonnegative = TRUE
  )
}

.gllvmTMB_mspl_nbinom1_wbar <- function(ybar, phi_hat) {
  ybar <- .gllvmTMB_mspl_count_numeric(
    ybar, "ybar", nonnegative = TRUE, allow_empty = TRUE
  )
  phi_hat <- .gllvmTMB_mspl_count_numeric(
    phi_hat, "phi_hat", positive = TRUE, allow_empty = TRUE
  )
  .gllvmTMB_mspl_count_same_length(ybar, phi_hat, "ybar", "phi_hat")
  wbar <- vapply(
    seq_along(ybar),
    function(i) {
      .gllvmTMB_mspl_nbinom1_exact_I_eta(ybar[[i]], phi_hat[[i]])
    },
    numeric(1L)
  )
  .gllvmTMB_mspl_count_check_result(
    wbar, "nbinom1 weights", nonnegative = TRUE
  )
}

.gllvmTMB_mspl_nbinom1_trait_wbar <- function(y, trait_id) {
  mom <- .gllvmTMB_mspl_nbinom1_trait_moments(y, trait_id)
  mom$phi_hat <- .gllvmTMB_mspl_nbinom1_phi_hat(mom$ybar, mom$s2)
  mom$wbar <- .gllvmTMB_mspl_nbinom1_wbar(mom$ybar, mom$phi_hat)
  mom
}

.gllvmTMB_mspl_nbinom1_info_size <- function(y, trait_id) {
  tw <- .gllvmTMB_mspl_nbinom1_trait_wbar(y, trait_id)
  .gllvmTMB_mspl_count_info_size(tw)
}

.gllvmTMB_mspl_nbinom1_rate <- function(p_free, y, trait_id) {
  p_free <- .gllvmTMB_mspl_count_numeric(
    p_free, "p_free", scalar = TRUE, positive = TRUE, count = TRUE
  )
  .gllvmTMB_mspl_count_check_result(
    2 * sqrt(p_free / .gllvmTMB_mspl_nbinom1_info_size(y, trait_id)),
    "nbinom1 MSPL rate", positive = TRUE
  )
}

.gllvmTMB_mspl_nbinom1_loading_atom <- function(Lambda, wbar) {
  .gllvmTMB_mspl_count_loading(Lambda, wbar, "wbar")
}

.gllvmTMB_mspl_nbinom1_jeffreys <- function(X, mu, phi) {
  X <- .gllvmTMB_mspl_count_matrix(X, "X")
  mu <- .gllvmTMB_mspl_count_numeric(
    mu, "mu", nonnegative = TRUE, allow_column = TRUE
  )
  phi <- .gllvmTMB_mspl_count_numeric(
    phi, "phi", scalar = TRUE, positive = TRUE
  )
  if (length(mu) != nrow(X)) {
    cli::cli_abort(c(
      "nbinom1 Jeffreys requires mu length nrow(X).",
      ">" = "Supply one non-negative mean for each row of X."
    ))
  }
  w <- vapply(
    mu,
    function(m) .gllvmTMB_mspl_nbinom1_exact_I_eta(m, phi),
    numeric(1L)
  )
  .gllvmTMB_mspl_count_jeffreys(X, w)
}
