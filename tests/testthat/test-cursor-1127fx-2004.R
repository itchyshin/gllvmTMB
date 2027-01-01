## #2004: simulate() accepted family= in ... but ignored it with no warning.

test_that("#2004 simulate() warns on family= in ... and still draws from fit family", {
  skip_on_cran()
  set.seed(271127L)
  sim <- simulate_unit_trait(
    n_units = 30L, n_obs_per_unit = 1L, n_traits = 2L,
    Lambda_B = matrix(c(0.45, 0.35), 2L, 1L),
    psi_B = c(0.1, 0.1), seed = 271127L
  )
  sim$data$value <- stats::rpois(nrow(sim$data), lambda = 5)
  fit <- suppressMessages(suppressWarnings(gllvmTMB(
    value ~ 0 + trait + latent(0 + trait | unit, d = 1L),
    data = sim$data, trait = "trait", unit = "unit",
    family = poisson(), silent = TRUE,
    control = gllvmTMBcontrol(se = FALSE)
  )))
  skip_if_not(fit$fit$convergence == 0L, "fit did not converge")

  s_default <- simulate(fit, nsim = 1L)
  expect_no_warning(simulate(fit, nsim = 1L))

  expect_warning(
    s_binom <- simulate(fit, nsim = 1L, family = binomial()),
    regexp = "family",
    class = "gllvmTMB_simulate_unused_arg"
  )
  expect_gt(max(s_binom), 1)

  expect_warning(
    s_gauss <- simulate(fit, nsim = 1L, family = gaussian()),
    regexp = "fitted",
    class = "gllvmTMB_simulate_unused_arg"
  )
  expect_true(all(s_gauss == floor(s_gauss)))
  expect_equal(dim(s_default), dim(s_binom))
})

test_that("#2004 simulate() names extra arguments without evaluating them", {
  skip_on_cran()
  set.seed(271127L)
  sim <- simulate_unit_trait(
    n_units = 30L, n_obs_per_unit = 1L, n_traits = 2L,
    Lambda_B = matrix(c(0.45, 0.35), 2L, 1L),
    psi_B = c(0.1, 0.1), seed = 271127L
  )
  fit <- suppressMessages(suppressWarnings(gllvmTMB(
    value ~ 0 + trait + latent(0 + trait | unit, d = 1L),
    data = sim$data, trait = "trait", unit = "unit", silent = TRUE,
    control = gllvmTMBcontrol(se = FALSE)
  )))
  catch <- function(expr) {
    w <- NULL
    value <- withCallingHandlers(expr, gllvmTMB_simulate_unused_arg = function(c) {
      w <<- c
      invokeRestart("muffleWarning")
    })
    list(value = value, message = conditionMessage(w))
  }

  ## An extra argument that would stop, or that would use up random numbers,
  ## must leave the draws as they are without it.
  set.seed(20041L)
  plain <- simulate(fit, nsim = 2L)
  set.seed(20041L)
  stopping <- catch(simulate(fit, nsim = 2L, foo = stop("evaluated")))
  expect_identical(stopping$value, plain)
  expect_match(stopping$message, "`foo` is not an argument of simulate()", fixed = TRUE)
  set.seed(20041L)
  random <- catch(simulate(fit, nsim = 2L, foo = stats::runif(1)))
  expect_identical(random$value, plain)

  ## Named and unnamed extras together.
  both <- catch(simulate(
    fit, nsim = 2L, seed = 7L, newdata = NULL, condition_on_RE = FALSE,
    stop("evaluated"), family = stop("evaluated")
  ))
  expect_identical(both$value, simulate(fit, nsim = 2L, seed = 7L))
  expect_match(both$message, "ignored 2 unused arguments", fixed = TRUE)
  expect_match(both$message, "`<unnamed>` is not an argument", fixed = TRUE)
  expect_match(both$message, "`family` is not an argument", fixed = TRUE)
  expect_match(both$message, "family fitted to each row", fixed = TRUE)
})

test_that("#2004 the unused-argument warning reads missing names as unnamed", {
  ## R 4.1.0 to 4.1.2 may not return "" for an unnamed argument.
  expect_warning(
    gllvmTMB:::.gllvmTMB_simulate_warn_unused(2L, c(NA_character_, "foo")),
    "<unnamed>", fixed = TRUE, class = "gllvmTMB_simulate_unused_arg"
  )
  expect_warning(
    gllvmTMB:::.gllvmTMB_simulate_warn_unused(1L, NULL),
    "<unnamed>", fixed = TRUE, class = "gllvmTMB_simulate_unused_arg"
  )
  expect_no_warning(gllvmTMB:::.gllvmTMB_simulate_warn_unused(0L, NULL))
})
