test_that("native long fits reject copied unit-trait cells before fitting (#1951)", {
  d <- simulate_unit_trait(n_units = 8, n_obs_per_unit = 1,
                           n_traits = 2, seed = 42)$data
  fit <- function(dat) suppressMessages(gllvmTMB(
    value ~ indep(1 | unit), data = dat, unit = "unit"
  ))
  err <- expect_error(fit(rbind(d, d[1, ])), "Duplicate .*unit, trait")
  expect_match(conditionMessage(err), "Remove")
  expect_match(conditionMessage(err), "17")
  for (aq in list("auto", TRUE)) {
    expect_error(
      suppressMessages(gllvmTMB(
        value ~ indep(1 | unit), data = rbind(d, d[1, ]), unit = "unit",
        control = gllvmTMBcontrol(aghq = aq)
      )),
      class = "gllvmTMB_duplicate_unit_trait"
    )
  }

  clean <- fit(d)
  expect_equal(clean$fit$convergence, 0)
  expect_equal(nobs(clean), nrow(d))
  expect_true(is.finite(as.numeric(logLik(clean))))
})

test_that("copied cells preserve the nested AGHQ fallback only when requested", {
  d <- nested_long(nested_panel(72, 25L, 5L, 1L))
  doubled <- rbind(d, d[3L, ])
  fit <- function(...) suppressMessages(gllvmTMB(
    y ~ 0 + trait + latent(0 + trait | site, d = 2L),
    data = doubled, unit = "site", family = stats::poisson(),
    control = gllvmTMBcontrol(se = FALSE, ...)
  ))
  expect_error(fit(), class = "gllvmTMB_duplicate_unit_trait")
  expect_error(fit(aghq = 1L), class = "gllvmTMB_duplicate_unit_trait")
  expect_error(fit(aghq = "auto"), class = "gllvmTMB_duplicate_unit_trait")
  expect_error(fit(aghq = TRUE), class = "gllvmTMB_duplicate_unit_trait")

  # The separate AGHQ ineligibility warning may already have fired this session.
  suppressWarnings(expect_warning(
    fallback <- fit(aghq = 9L), class = "gllvmTMB_exact_copy_rows"
  ))
  expect_false(fallback$aghq$used)
  expect_identical(fallback$aghq$route, "none")
  expect_match(fallback$aghq$reason, "at most one .* row")
  expect_equal(nobs(fallback), nrow(doubled))
})

test_that("within-unit measurements retain every observation", {
  d <- simulate_unit_trait(
    n_units = 20, n_obs_per_unit = 3, n_traits = 3, seed = 42,
    psi_B = rep(1, 3), Lambda_W = matrix(c(1, 0.8, -0.7), 3)
  )$data
  fit <- suppressMessages(gllvmTMB(
    value ~ 0 + trait + indep(0 + trait | unit) +
      latent(0 + trait | unit_observation, d = 1, unique = FALSE),
    data = d, unit = "unit", unit_obs = "unit_observation",
    control = gllvmTMBcontrol(n_init = 1L, se = FALSE)
  ))
  expect_equal(nobs(fit), nrow(d))
  expect_equal(fit$fit$convergence, 0)
})

test_that("identical Bernoulli trials can repeat a unit-trait cell", {
  d <- expand.grid(trait = factor(c("a", "b")), unit = factor(1:20))
  d$value <- rep(c(0, 0, 1, 1, 1, 0, 0, 1), 5)
  d <- rbind(d, d[1, ])
  expect_warning(
    fit <- suppressMessages(gllvmTMB(
      value ~ 0 + trait + indep(0 + trait | unit), data = d,
      unit = "unit", family = binomial()
    )),
    class = "gllvmTMB_exact_copy_rows"
  )
  expect_equal(nobs(fit), nrow(d))
})
