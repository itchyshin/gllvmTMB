test_that("both Psi bootstrap helpers reject invalid levels even without draws", {
  invalid <- list(
    NULL, numeric(), c(.5, .9), NA, NA_real_, NaN, Inf, -Inf,
    -0.1, 0, 1, 1.1, "0.95", TRUE, list(.9)
  )
  for (level in invalid) {
    expect_error(
      gllvmTMB:::.psi_bootstrap_summary(c(a = 1), list(), level),
      "level"
    )
    expect_error(
      gllvmTMB:::.confint_named_kernel_psi_bootstrap(list(), level, 2L, NULL),
      "level"
    )
  }
})

test_that("Psi bootstrap requires a representable draw count of at least two", {
  invalid <- list(
    NULL, numeric(), 2:3, NA, NA_real_, NaN, Inf, -Inf, -2, 0, 1,
    2.5, .Machine$integer.max + 1, "2", TRUE
  )
  for (nsim in invalid) {
    expect_error(
      gllvmTMB:::.confint_named_kernel_psi_bootstrap(list(), .95, nsim, NULL),
      "nsim"
    )
  }
})

test_that("Psi bootstrap accepts only NULL or one representable integer seed", {
  limit <- .Machine$integer.max
  invalid <- list(
    numeric(), 1:2, NA, NA_real_, NaN, Inf, -Inf, 1.5, -1.5,
    limit + 1, -limit - 1, "1", FALSE, list(1)
  )
  for (seed in invalid) {
    expect_error(
      gllvmTMB:::.confint_named_kernel_psi_bootstrap(list(), .95, 2L, seed),
      "seed"
    )
  }

  # Valid controls reach the fit check without simulating any responses.
  for (seed in list(NULL, -limit, -1L, 0, 42, limit)) {
    expect_error(
      gllvmTMB:::.confint_named_kernel_psi_bootstrap(list(), .95, 2L, seed),
      class = "gllvmTMB_kernel_derived_interval_unsupported"
    )
  }
})

test_that("Psi bounds interpolate the two tails separately for each trait", {
  estimate <- c(phy.a = 2, phy.b = 14)
  draws <- list(c(phy.a = 4, phy.b = 10), c(phy.a = 0, phy.b = 18))
  out <- gllvmTMB:::.psi_bootstrap_summary(estimate, draws, level = .5)
  expect_equal(out$estimate, unname(estimate))
  expect_equal(out$lower, c(1, 12))
  expect_equal(out$upper, c(3, 16))
  expect_equal(out$n_admissible, c(2L, 2L))
  expect_equal(out$n_failed, c(0L, 0L))
})

test_that("a Psi trait order mismatch tells the caller how to refit", {
  fit <- list(
    tmb_data = list(
      use_exact_pair_marginal = 1L, exact_sigma_eps = 0, exact_has_known_V = 0L,
      exact_y = c(1, 2), n_kernel_levels = 1L, n_traits = 2L, kernel_rank = c(1L, 1L)
    ),
    opt = list(convergence = 0L),
    kernel_levels = list(name = c("phy", "tip")),
    kernel_matrices = list(diag(1), diag(1)),
    data = data.frame(trait = factor(c("a", "b"))),
    trait_col = "trait"
  )
  testthat::local_mocked_bindings(
    extract_Sigma = function(...) list(s = c(b = 2, a = 1)),
    .package = "gllvmTMB"
  )
  expect_error(
    gllvmTMB:::.confint_named_kernel_psi_bootstrap(fit, .95, 2L, NULL),
    "Refit with the traits"
  )
})
