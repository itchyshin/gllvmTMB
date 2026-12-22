## Issue #1925: AGHQ fits stored a base-only TMB report$eta while predict()
## returned the training-row conditional predictor. Laplace fits always matched.

poisson_aghq_fit_1925 <- function(se = FALSE, n = 60L) {
  set.seed(1)
  nt <- 4L
  loadings <- c(0.8, 0.6, -0.5, 0.7)
  z <- rnorm(n)
  eta <- rep(c(0.2, 0.3, -0.2, 0.5), n) + rep(loadings, n) * rep(z, each = nt)
  dat <- data.frame(
    value = rpois(n * nt, exp(eta)),
    site = factor(rep(seq_len(n), each = nt)),
    trait = factor(rep(paste0("t", seq_len(nt)), n))
  )
  suppressMessages(gllvmTMB(
    value ~ 0 + trait + latent(0 + trait | site, d = 1, unique = FALSE),
    data = dat,
    unit = "site",
    family = poisson(),
    control = gllvmTMBcontrol(
      se = se, aghq = 9L, aghq_multistart = FALSE, n_init = 1L,
      svd_start = FALSE
    )
  ))
}

test_that("in-sample predict() matches report$eta on an AGHQ Poisson fit", {
  skip_on_cran()
  fit <- suppressWarnings(poisson_aghq_fit_1925())
  expect_true(isTRUE(fit$aghq$used))
  expect_true(isTRUE(fit$aghq$penalised))
  expect_equal(as.numeric(fit$report$eta), predict(fit)$est, tolerance = 1e-10)
  ## The tape itself still reports the base predictor, one value per trait, so
  ## the comparison above is not trivially true.
  tape_eta <- as.numeric(fit$tmb_obj$report(fit$tmb_obj$env$last.par.best)$eta)
  expect_equal(tape_eta, predict(fit, re_form = ~0)$est, tolerance = 1e-10)
  expect_gt(max(abs(tape_eta - fit$report$eta)), 0.5)
  ## Syncing again does not add the modes twice.
  expect_identical(.aghq_sync_report_training_eta(fit), fit)
})

test_that("standardized loading SEs on an AGHQ fit do not depend on the stored eta", {
  skip_on_cran()
  fit <- suppressWarnings(poisson_aghq_fit_1925(se = TRUE))
  expect_true(isTRUE(fit$aghq$used))
  ## The fit as it was stored before #1925: base-only eta and no flag.
  before <- fit
  before$report <- fit$tmb_obj$report(fit$tmb_obj$env$last.par.best)
  before$aghq$report_eta_includes_z_B <- NULL
  now <- .loading_delta_at_mle(fit, "B", "standardized")
  then <- .loading_delta_at_mle(before, "B", "standardized")
  expect_true(all(is.finite(now$se)) && all(now$se > 0) && all(now$se < 1))
  expect_equal(now$Lambda, then$Lambda, tolerance = 1e-10)
  expect_equal(now$se, then$se, tolerance = 1e-6)
})

test_that("invalid AGHQ modes degrade the stored eta with a warning, not an error", {
  skip_on_cran()
  local_mocked_bindings(.aghq_conditional_modes = function(object) {
    cli::cli_abort("no modes", class = "gllvmTMB_aghq_modes_unavailable")
  })
  seen <- FALSE
  fit <- withCallingHandlers(poisson_aghq_fit_1925(), warning = function(w) {
    if (inherits(w, "gllvmTMB_aghq_report_eta_base_only")) seen <<- TRUE
    invokeRestart("muffleWarning")
  })
  expect_true(seen)
  expect_true(isTRUE(fit$aghq$used))
  expect_false(isTRUE(fit$aghq$report_eta_includes_z_B))
  expect_length(unique(as.numeric(fit$report$eta)), 4L)
  expect_error(predict(fit), class = "gllvmTMB_aghq_modes_unavailable")
})

test_that("nested Poisson AGHQ fits keep their reported predictor", {
  fit <- list(
    aghq = list(used = TRUE, nested_poisson = TRUE),
    report = list(eta = c(0.1, 0.2))
  )
  expect_identical(.aghq_sync_report_training_eta(fit), fit)
})
