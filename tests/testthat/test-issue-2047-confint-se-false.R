## refs #2047. Default confint() is the profile path. On a fit made with
## gllvmTMBcontrol(se = FALSE) that path used to return silent unbounded
## or missing limits, while method = "wald" already aborted. Both routes
## now raise the same no-sd_report error. Fits with standard errors keep
## the usual profile intervals.

.issue2047_binom_data <- function() {
  set.seed(1)
  data.frame(
    value = stats::rbinom(20, 1, 0.4),
    trait = factor(rep(1:2, each = 10)),
    site = factor(rep(1:10, 2))
  )
}

.issue2047_binom_fit <- function(se) {
  suppressMessages(gllvmTMB(
    value ~ 0 + trait + latent(0 + trait | site, d = 1),
    data = .issue2047_binom_data(),
    family = binomial(),
    trait = "trait",
    unit = "site",
    silent = TRUE,
    control = gllvmTMBcontrol(se = se, n_init = 1L)
  ))
}

.issue2047_gauss_data <- function() {
  set.seed(2024L)
  n_reps <- 40L
  grid <- expand.grid(rep_idx = seq_len(n_reps), trait_idx = 1:2)
  grid$trait <- factor(c("a", "b")[grid$trait_idx], levels = c("a", "b"))
  grid$obs_id <- factor(seq_len(nrow(grid)))
  grid$value <- c(1.0, 2.0)[grid$trait_idx] +
    stats::rnorm(nrow(grid), 0, 0.2) +
    stats::rnorm(nrow(grid), 0, 0.3)
  grid
}

.issue2047_gauss_fit <- function(se) {
  gllvmTMB(
    value ~ 0 + trait,
    data = .issue2047_gauss_data(),
    family = gaussian(),
    unit = "obs_id",
    silent = TRUE,
    control = gllvmTMBcontrol(se = se)
  )
}

test_that("default profile confint aborts when se = FALSE (#2047)", {
  skip_on_cran()
  fit <- .issue2047_binom_fit(se = FALSE)
  expect_null(fit$sd_report)

  expect_error(
    confint(fit),
    class = "gllvmTMB_confint_no_sdreport"
  )
  expect_error(
    confint(fit, method = "profile"),
    class = "gllvmTMB_confint_no_sdreport"
  )
  expect_error(
    confint(fit, method = "wald"),
    class = "gllvmTMB_confint_no_sdreport"
  )
  err <- tryCatch(confint(fit), error = function(e) conditionMessage(e))
  expect_match(err, "standard_errors", fixed = TRUE)
  expect_false(grepl("method = \"profile\"", err, fixed = TRUE))
})

test_that("profile confint on a Gaussian se = FALSE fit also aborts", {
  skip_on_cran()
  fit <- .issue2047_gauss_fit(se = FALSE)
  expect_null(fit$sd_report)
  expect_error(
    confint(fit),
    class = "gllvmTMB_confint_no_sdreport"
  )
  expect_error(
    confint(fit, parm = "sigma_eps", method = "profile"),
    class = "gllvmTMB_confint_no_sdreport"
  )
})

test_that("profile confint still works after standard_errors() and on se = TRUE fits", {
  skip_on_cran()
  lazy <- .issue2047_gauss_fit(se = FALSE)
  filled <- standard_errors(lazy)
  expect_false(is.null(filled$sd_report))
  ci_lazy <- confint(filled, method = "profile")
  expect_true(is.matrix(ci_lazy))
  expect_false(any(!is.finite(ci_lazy)))

  eager <- .issue2047_gauss_fit(se = TRUE)
  ci_default <- confint(eager)
  ci_profile <- confint(eager, method = "profile")
  expect_equal(ci_default, ci_profile)
  expect_false(any(!is.finite(ci_default)))
})
