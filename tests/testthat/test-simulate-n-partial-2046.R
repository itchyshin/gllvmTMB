test_that("simulate() rejects stats-style n= with a classed nsim hint (refs #2046)", {
  skip_on_cran()
  set.seed(1)
  dat <- data.frame(
    value = rnorm(20),
    trait = factor(rep(c("t1", "t2"), each = 10)),
    site = factor(rep(1:10, 2))
  )
  fit <- suppressMessages(suppressWarnings(gllvmTMB(
    value ~ 0 + trait + latent(0 + trait | site, d = 1),
    data = dat,
    family = gaussian(),
    trait = "trait",
    unit = "site"
  )))
  expect_error(simulate(fit, nsim = 2L), NA)
  yn <- simulate(fit, nsim = 2L, seed = 1L)
  expect_equal(dim(yn), c(20L, 2L))
  expect_error(
    simulate(fit, n = 2L),
    "nsim",
    class = "gllvmTMB_simulate_n_use_nsim"
  )
  expect_error(
    simulate(fit, n = 2L, nsim = 3L),
    "only one of",
    class = "gllvmTMB_simulate_n_nsim_conflict"
  )
})