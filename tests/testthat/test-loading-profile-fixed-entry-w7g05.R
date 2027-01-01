## An explicit loading_profile() selector must name a free loading: pinned or
## engine-fixed entries are rejected before any refit (W7G-05).

test_that("explicit entries cannot move a user pin", {
  skip_on_cran()
  set.seed(1)
  sim <- simulate_unit_trait(n_units = 100, n_obs_per_unit = 2, n_traits = 4,
                             Lambda_B = matrix(c(0.9, 0.7, 0.5, 0)),
                             sigma2_eps = 0.3)
  fit <- gllvmTMB(value ~ 0 + trait + latent(0 + trait | unit, d = 1, unique = TRUE),
                  data = sim$data, trait = "trait", unit = "unit",
                  lambda_constraint = list(unit = matrix(c(NA, NA, NA, 0))))
  fit_nopd <- fit
  fit_nopd$sd_report$pdHess <- FALSE
  refits <- 0L
  testthat::local_mocked_bindings(
    gllvmTMB = function(...) { refits <<- refits + 1L; stop("should not refit") }
  )
  expect_error(loading_profile(fit, entries = cbind(4, 1), n_grid = 3),
               class = "gllvmTMB_loading_profile_fixed_entry")
  expect_error(loading_profile(fit_nopd, entries = cbind(4, 1), n_grid = 3),
               class = "gllvmTMB_loading_profile_fixed_entry")
  expect_error(loading_profile(fit, entries = cbind(c(2, 4), c(1, 1)), n_grid = 3),
               "\\(4, 1\\)")
  expect_error(loading_profile(fit, entries = data.frame(i = 4, k = 1), n_grid = 3),
               class = "gllvmTMB_loading_profile_fixed_entry")
  expect_identical(refits, 0L)
})

test_that("explicit entries cannot move an engine-fixed upper-triangle zero", {
  skip_on_cran()
  set.seed(2)
  sim <- simulate_unit_trait(n_units = 80, n_obs_per_unit = 2, n_traits = 5,
                             Lambda_B = cbind(c(0.9, 0.7, 0.5, 0.3, 0.6),
                                              c(0, 0.6, -0.4, 0.5, 0.2)),
                             sigma2_eps = 0.3)
  M <- matrix(NA_real_, 5, 2); M[3, 1] <- 0.5
  fit <- suppressWarnings(gllvmTMB(
    value ~ 0 + trait + latent(0 + trait | unit, d = 2, unique = TRUE),
    data = sim$data, trait = "trait", unit = "unit",
    lambda_constraint = list(unit = M)))
  refits <- 0L
  testthat::local_mocked_bindings(
    gllvmTMB = function(...) { refits <<- refits + 1L; stop("should not refit") }
  )
  expect_error(loading_profile(fit, entries = cbind(1, 2), n_grid = 3),
               class = "gllvmTMB_loading_profile_fixed_entry")
  expect_error(loading_profile(fit, entries = cbind(3, 1), n_grid = 3),
               class = "gllvmTMB_loading_profile_fixed_entry")
  expect_identical(refits, 0L)
})
