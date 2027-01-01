test_that("link_residual_per_trait() aborts on unsupported binomial link (#1864)", {
  skip_on_cran()
  set.seed(7)
  dat <- data.frame(
    site = factor(rep(1:20, each = 2)),
    trait = factor(rep(1:2, times = 20)),
    y = rbinom(40, 1, 0.4)
  )
  fit <- suppressMessages(suppressWarnings(gllvmTMB(
    y ~ 0 + trait + latent(0 + trait | site, d = 1, unique = FALSE),
    data = dat,
    family = binomial(),
    unit = "site",
    control = gllvmTMBcontrol(se = FALSE)
  )))
  fit$tmb_data$link_id_vec[] <- 3L
  expect_error(
    gllvmTMB:::link_residual_per_trait(fit),
    class = "gllvmTMB_link_residual_unsupported_link"
  )
})

test_that("link_residual_per_trait() aborts on non-log Poisson link (#1864)", {
  skip_on_cran()
  set.seed(7)
  dat <- data.frame(
    site = factor(rep(1:15, 2)),
    trait = factor(rep(1:2, each = 15)),
    y = rpois(30, 2)
  )
  fit <- suppressMessages(suppressWarnings(gllvmTMB(
    y ~ 0 + trait + latent(0 + trait | site, d = 1, unique = FALSE),
    data = dat,
    family = poisson(),
    unit = "site",
    control = gllvmTMBcontrol(se = FALSE)
  )))
  fit$tmb_data$link_id_vec[] <- 1L
  expect_error(
    gllvmTMB:::link_residual_per_trait(fit),
    "Poisson link",
    class = "gllvmTMB_link_residual_unsupported_link"
  )
})
