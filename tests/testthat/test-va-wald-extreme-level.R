## Wave 7B (W7G-11): the VA Wald cutoff used qnorm(1 - (1 - level) / 2).
## At level = 1 - 2^-53 the upper-tail probability is 2^-54, but 1 - 2^-54
## rounds to 1 in double precision, so z = qnorm(1) = Inf and every
## positive-SE interval became (-Inf, Inf). The upper-tail form
## qnorm((1 - level) / 2, lower.tail = FALSE) stays finite.

skip_on_cran()

.va_intervals_fixture <- function(seed = 20260804L, N = 50L, Tn = 4L, q = 1L) {
  set.seed(seed)
  trait_names <- paste0("sp", seq_len(Tn))
  long <- data.frame(
    unit = factor(rep(seq_len(N), each = Tn)),
    trait = factor(rep(trait_names, N), levels = trait_names)
  )
  beta_true <- seq(0.2, by = 0.15, length.out = Tn)
  Lambda_true <- matrix(c(0.6, 0.4, -0.3, 0.5)[seq_len(Tn * q)], Tn, q)
  score <- matrix(stats::rnorm(N * q), N, q)
  unit <- as.integer(long$unit)
  trait <- as.integer(long$trait)
  eta <- beta_true[trait] +
    rowSums(Lambda_true[trait, , drop = FALSE] * score[unit, , drop = FALSE])
  y <- stats::rbinom(N * Tn, 1L, stats::plogis(eta))
  n_trials <- rep(1L, N * Tn)
  X <- stats::model.matrix(~ 0 + trait, long)

  fit <- .va_r3_fit(
    y = y, n_trials = n_trials, X = X, unit_id = unit, trait_id = trait,
    q = q, family = "binomial", link = "logit", H = 15L, n_starts = 4L
  )
  list(fit = fit, y = y, n_trials = n_trials, X = X, unit_id = unit,
       trait_id = trait, N = N, Tn = Tn, q = q)
}

test_that("VA Wald cutoff stays finite at the largest valid level", {
  fx <- .va_intervals_fixture()
  expect_identical(fx$fit$status, "healthy")
  L <- 1 - 2^-53
  z_ref <- stats::qnorm((1 - L) / 2, lower.tail = FALSE)
  expect_true(is.finite(z_ref))

  ci <- .va_wald_beta_ci(fx$fit, level = L)
  expect_true(all(is.finite(ci$lower)))
  expect_true(all(is.finite(ci$upper)))
  expect_equal(ci$upper - ci$estimate, z_ref * ci$se, tolerance = 1e-10)

  lci <- .va_wald_loadings_ci(fx$fit, level = L)
  expect_true(all(is.finite(lci$lower)))
  expect_true(all(is.finite(lci$upper)))

  sci <- .va_sandwich_beta_ci(fx$fit, level = L)
  ok <- is.finite(sci$se) & sci$se > 0
  expect_true(any(ok))
  expect_true(all(is.finite(sci$lower[ok])))
  expect_true(all(is.finite(sci$upper[ok])))

  slci <- .va_sandwich_loadings_ci(fx$fit, level = L)
  expect_true(all(is.finite(slci$lower)))
  expect_true(all(is.finite(slci$upper)))

  ## Ordinary levels are unchanged.
  ci95 <- .va_wald_beta_ci(fx$fit, level = 0.95)
  expect_equal(ci95$upper - ci95$estimate, stats::qnorm(0.975) * ci95$se,
               tolerance = 1e-12)
})
