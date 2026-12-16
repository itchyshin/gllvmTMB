## refs #1941 — simulate() returns NA on masked response rows.

test_that("simulate() is NA on masked rows when response = include", {
  skip_on_cran()
  set.seed(1126L)
  long <- data.frame(
    site = factor(rep(1:12, each = 2L)),
    trait = factor(rep(c("a", "b"), 12L)),
    value = rnorm(24)
  )
  long$value[7L] <- NA_real_
  fit <- suppressMessages(suppressWarnings(gllvmTMB(
    value ~ 0 + trait + latent(0 + trait | site, d = 1L),
    data = long, trait = "trait", unit = "site", family = gaussian(),
    missing = miss_control(response = "include"),
    control = gllvmTMBcontrol(se = FALSE)
  )))
  sm <- simulate(fit, nsim = 1L)[, 1L]
  rq <- residuals(fit, type = "randomized_quantile", seed = 99L)
  expect_true(is.na(long$value[7L]))
  expect_true(is.na(rq$residual[7L]))
  expect_true(is.na(sm[7L]))
})