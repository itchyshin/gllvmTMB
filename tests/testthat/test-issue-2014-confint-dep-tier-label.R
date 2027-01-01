test_that("confint(Sigma_unit) names dep() tier on dep fits (refs #2014)", {
  skip_on_cran()
  set.seed(11)
  sim <- simulate_unit_trait(
    n_units = 25,
    n_obs_per_unit = 1,
    n_traits = 2,
    Lambda_B = matrix(c(0, 0), ncol = 1),
    psi_B = 0.35,
    sigma2_eps = 0.2
  )
  fit <- suppressMessages(suppressWarnings(gllvmTMB(
    value ~ 0 + trait + dep(0 + trait | unit),
    data = sim$data,
    trait = "trait",
    unit = "unit"
  )))
  expect_true(isTRUE(fit$covstructs[[1]]$extra$.dep))
  msg <- paste(testthat::capture_messages(
    out <- confint(fit, parm = "Sigma_unit", method = "wald")
  ), collapse = " ")
  expect_match(msg, "dep()", fixed = TRUE)
  expect_match(msg, "bootstrap", fixed = TRUE)
  ## That call errors on a dep() fit, so it must not be recommended.
  expect_no_match(msg, "profile_ci_total_variance")
  expect_true(all(is.na(out$lower) & is.na(out$upper)))
})

test_that("confint(Sigma) labels each tier by its own term (refs #2014)", {
  skip_on_cran()
  set.seed(1)
  d <- expand.grid(
    unit = factor(paste0("s", 1:30)), obs = 1:3,
    trait = factor(paste0("t", 1:3))
  )
  d$unit_obs <- factor(paste(d$unit, d$obs))
  u <- matrix(stats::rnorm(90), 30)
  w <- matrix(stats::rnorm(270, 0, 0.6), 90)
  d$value <- u[cbind(as.integer(d$unit), as.integer(d$trait))] +
    w[cbind(as.integer(d$unit_obs), as.integer(d$trait))] +
    stats::rnorm(nrow(d), 0, 0.5)
  tier_message <- function(formula, parm) {
    fit <- suppressMessages(suppressWarnings(gllvmTMB(
      formula, data = d, trait = "trait", unit = "unit",
      unit_obs = "unit_obs"
    )))
    paste(testthat::capture_messages(
      confint(fit, parm = parm, method = "wald")
    ), collapse = " ")
  }
  f <- value ~ 0 + trait + latent(0 + trait | unit, d = 1) +
    dep(0 + trait | unit_obs)
  latent_unit <- tier_message(f, "Sigma_unit")
  expect_match(latent_unit, "latent()", fixed = TRUE)
  expect_match(latent_unit, "profile_ci_total_variance")
  dep_obs <- tier_message(f, "Sigma_unit_obs")
  expect_match(dep_obs, "dep()", fixed = TRUE)
  expect_no_match(dep_obs, "profile_ci_total_variance")
})
