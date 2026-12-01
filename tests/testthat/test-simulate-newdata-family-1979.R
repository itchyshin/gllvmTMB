## #1979: ordinary latent() Poisson — simulate(newdata) must not use Gaussian link noise.

test_that("simulate(newdata) on ordinary latent Poisson draws non-negative integers (#1979)", {
  skip_on_cran()
  set.seed(1701)
  df <- expand.grid(unit = factor(1:15), trait = factor(c("a", "b")))
  df$value <- stats::rpois(nrow(df), lambda = 2)
  fit <- suppressMessages(gllvmTMB(
    value ~ 0 + trait + latent(0 + trait | unit, d = 1),
    data = df,
    unit = "unit",
    family = stats::poisson(),
    silent = TRUE,
    control = gllvmTMBcontrol(se = FALSE)
  ))
  newdata <- fit$data[1:6, c("unit", "trait")]
  cache_key <- "gllvmTMB.warned_simulate_newdata_gaussian_fallback"
  withr::local_options(stats::setNames(list(NULL), cache_key))
  set.seed(11L)
  expect_no_warning(
    sim <- simulate(fit, newdata = newdata, nsim = 8L)
  )
  expect_equal(nrow(sim), nrow(newdata))
  expect_equal(ncol(sim), 8L)
  vals <- as.numeric(sim)
  expect_true(all(vals >= 0))
  expect_equal(vals, round(vals))
  expect_false(any(is.na(vals)))
})