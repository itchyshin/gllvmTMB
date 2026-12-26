test_that("unbounded binomial profiles without SEs give a recovery step (#2047)", {
  set.seed(1)
  dat <- data.frame(
    value = rbinom(20, 1, 0.4),
    trait = factor(rep(1:2, each = 10)),
    site = factor(rep(1:10, 2))
  )
  fit <- suppressMessages(gllvmTMB(
    value ~ 0 + trait + latent(0 + trait | site, d = 1, unique = TRUE),
    data = dat, family = binomial(), trait = "trait", unit = "site",
    control = gllvmTMBcontrol(se = FALSE)
  ))
  expect_null(fit$sd_report)
  expect_error(confint(fit), "standard_errors", class = "gllvmTMB_confint_no_sdreport")
  expect_error(confint(fit, method = "wald"), class = "gllvmTMB_confint_no_sdreport")
  expect_error(vcov(fit), class = "gllvmTMB_confint_no_sdreport")
  expect_true(all(is.finite(confint(standard_errors(fit), method = "wald"))))
})

test_that("finite Gaussian profiles remain available without SEs (#2047)", {
  set.seed(1)
  dat <- data.frame(
    value = rnorm(20),
    trait = factor(rep(1:2, each = 10)),
    site = factor(rep(1:10, 2))
  )
  fit <- gllvmTMB(
    value ~ 0 + trait, data = dat, family = gaussian(), trait = "trait",
    unit = "site", control = gllvmTMBcontrol(se = FALSE)
  )
  expect_null(fit$sd_report)
  ci <- confint(fit)
  expect_equal(dim(ci), c(2L, 2L))
  expect_true(all(is.finite(ci)))
  expect_error(confint(fit, method = "wald"), class = "gllvmTMB_confint_no_sdreport")
  expect_true(all(is.finite(confint(standard_errors(fit), method = "wald"))))
})
