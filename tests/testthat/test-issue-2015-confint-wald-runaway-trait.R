## refs #2015 — Wald confint withholds only runaway-screen traits.

test_that("Wald confint is NA for near-constant binomial trait intercept only", {
  skip_on_cran()
  set.seed(28L)
  sim <- simulate_unit_trait(
    n_units = 30L, n_obs_per_unit = 1L, n_traits = 2L,
    Lambda_B = matrix(c(0.6, 0.5), ncol = 1L),
    psi_B = 0.2, sigma2_eps = 1
  )
  sim$data$value <- ifelse(sim$data$value > 0, 1L, 0L)
  fit <- suppressMessages(gllvmTMB(
    value ~ 0 + trait + latent(0 + trait | unit, d = 1L, unique = TRUE),
    data = sim$data, trait = "trait", unit = "unit",
    family = binomial("probit")
  ))
  ci <- suppressWarnings(confint(fit, method = "wald"))
  expect_true(nrow(ci) >= 2L)
  na_rows <- apply(ci, 1L, function(x) all(is.na(x)))
  expect_true(any(na_rows))
  expect_true(any(!na_rows))
})