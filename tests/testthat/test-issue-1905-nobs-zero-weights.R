## refs #1905 — Rule A: nobs() counts every row; BIC uses effective n.

test_that("nobs() includes zero-weight rows; likelihood_rows and BIC use effective n", {
  skip_on_cran()
  set.seed(47L)
  sim <- simulate_site_trait(
    n_sites = 11L, n_species = 3L, n_traits = 2L,
    mean_species_per_site = 3L, seed = 47L
  )
  w <- rep(1, nrow(sim$data))
  w[1:5] <- 0
  fit <- suppressMessages(gllvmTMB(
    value ~ 0 + trait,
    data = sim$data,
    unit = "site",
    weights = w
  ))
  expect_true(isTRUE(fit$likelihood_weights$active))
  n_all <- nrow(sim$data)
  n_eff <- sum(w > 0)
  expect_equal(nobs(fit), n_all)
  expect_equal(fit$missing_data$counts$likelihood_rows, n_eff)
  expect_equal(n_eff, n_all - 5L)
  expect_equal(as.integer(attr(stats::logLik(fit), "nobs")), n_all)
  expect_equal(.gllvmTMB_bic_n(fit), n_eff)
})