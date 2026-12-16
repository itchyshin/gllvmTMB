## loading_profile() measures deviances from the fitted objective, so a grid
## that skips the estimate (an even n_grid) is not shifted down (W7G-03).

test_that("an even grid that skips the estimate is measured from the fitted objective", {
  skip_on_cran()
  set.seed(1)
  sim <- simulate_unit_trait(n_units = 100, n_obs_per_unit = 2, n_traits = 4,
                             Lambda_B = matrix(c(0.9, 0.7, 0.5, 0)),
                             sigma2_eps = 0.3)
  fit <- gllvmTMB(value ~ 0 + trait + latent(0 + trait | unit, d = 1, unique = TRUE),
                  data = sim$data, trait = "trait", unit = "unit",
                  lambda_constraint = list(unit = matrix(c(NA, NA, NA, 0))))
  fit_obj <- -as.numeric(logLik(fit))
  pf <- loading_profile(fit, entries = cbind(2, 1), n_grid = 4)
  expect_true(all(is.finite(pf$objective)))
  ## No grid point sits at the estimate, so no deviance is zero.
  expect_true(all(pf$delta_deviance > 0.1))
  expect_equal(pf$delta_deviance, 2 * (pf$objective - fit_obj))
  ## An odd grid still bottoms out at (about) zero at the estimate.
  pf3 <- loading_profile(fit, entries = cbind(2, 1), n_grid = 3)
  expect_equal(pf3$delta_deviance[2], 0, tolerance = 1e-3)
  expect_gte(min(pf3$delta_deviance), 0)
})

test_that("a refit that beats the fitted objective keeps deviances non-negative", {
  skip_on_cran()
  set.seed(1)
  sim <- simulate_unit_trait(n_units = 100, n_obs_per_unit = 2, n_traits = 4,
                             Lambda_B = matrix(c(0.9, 0.7, 0.5, 0)),
                             sigma2_eps = 0.3)
  fit <- gllvmTMB(value ~ 0 + trait + latent(0 + trait | unit, d = 1, unique = TRUE),
                  data = sim$data, trait = "trait", unit = "unit",
                  lambda_constraint = list(unit = matrix(c(NA, NA, NA, 0))))
  fake <- fit
  ## Make the stored fitted objective worse than any refit can be.
  fake$objective_components$likelihood_nll <-
    fake$objective_components$likelihood_nll + 5
  expect_equal(-as.numeric(logLik(fake)), -as.numeric(logLik(fit)) + 5)
  pf <- loading_profile(fake, entries = cbind(2, 1), n_grid = 3)
  expect_gte(min(pf$delta_deviance), 0)
  expect_equal(min(pf$delta_deviance), 0)
})


test_that("profile inversion does not extrapolate when no grid point is below the cutoff", {
  pf <- data.frame(trait = factor("t"), axis = factor("LV1"), i = 2L, k = 1L,
                   profile_value = c(-3, -1, 1, 3),
                   objective = c(40.5, 4.5, 5, 42.5),
                   delta_deviance = c(81, 9, 10, 85),
                   estimate = 0, conf_level = 0.95)
  class(pf) <- c("profile_loadings", class(pf))
  attr(pf, "conf_level") <- 0.95
  b <- gllvmTMB:::.invert_profile_loadings(pf)
  expect_true(is.na(b$lower))
  expect_true(is.na(b$upper))
  ## An ordinary bracketing curve still inverts.
  pf$delta_deviance <- c(9, 0, 1, 9)
  pf$objective <- pf$delta_deviance / 2
  b2 <- gllvmTMB:::.invert_profile_loadings(pf)
  expect_true(is.finite(b2$lower) && is.finite(b2$upper))
  expect_lt(b2$lower, -1)
  expect_gt(b2$upper, 1)
})
