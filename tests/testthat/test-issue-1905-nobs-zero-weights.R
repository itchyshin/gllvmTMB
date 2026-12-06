## refs #1905 — twin Rule A (Nov 2025): nobs() = all model rows; BIC effective n.

test_that("nobs() includes zero-weight rows; likelihood_rows is effective n", {
  skip_on_cran()
  set.seed(47L)
  sim <- simulate_site_trait(
    n_sites = 11L, n_species = 3L, n_traits = 2L,
    mean_species_per_site = 3L, seed = 47L
  )
  w <- rep(1, nrow(sim$data))
  w[1:5] <- 0
  fit <- suppressMessages(gllvmTMB(
    value ~ 0 + trait,
    data = sim$data,
    unit = "site",
    weights = w
  ))
  n_all <- nrow(sim$data)
  n_eff <- sum(w > 0)
  expect_equal(nobs(fit), n_all)
  expect_equal(fit$missing_data$counts$likelihood_rows, n_eff)
  expect_equal(.gllvmTMB_bic_n(fit), n_eff)
  if (isTRUE(fit$likelihood_weights$active)) {
    expect_error(stats::logLik(fit), "undefined.*weighted objective")
    expect_error(stats::BIC(fit), "undefined.*weighted objective")
  } else {
    ll <- stats::logLik(fit)
    expect_equal(as.integer(attr(ll, "nobs")), n_all)
    bic_manual <- -2 * as.numeric(ll) + attr(ll, "df") * log(n_eff)
    expect_equal(as.numeric(stats::BIC(fit)), bic_manual, tolerance = 1e-8)
  }
})

test_that("BIC uses effective n on unit-weight fits with masked missing responses", {
  skip_on_cran()
  set.seed(91L)
  sim <- simulate_site_trait(
    n_sites = 12L, n_species = 2L, n_traits = 2L,
    mean_species_per_site = 2L, seed = 91L
  )
  dat <- sim$data
  dat$value[1:4] <- NA_real_
  fit <- suppressMessages(gllvmTMB(
    value ~ 0 + trait + latent(0 + trait | site, d = 1, unique = FALSE),
    data = dat,
    missing = miss_control(response = "include"),
    silent = TRUE
  ))
  n_all <- stats::nobs(fit)
  n_eff <- as.integer(fit$missing_data$counts$likelihood_rows)
  expect_equal(n_all, fit$missing_data$counts$n_model_rows)
  expect_lt(n_eff, n_all)
  ll <- stats::logLik(fit)
  expect_equal(as.integer(attr(ll, "nobs")), n_all)
  expect_equal(
    as.numeric(stats::BIC(fit)),
    -2 * as.numeric(ll) + attr(ll, "df") * log(n_eff),
    tolerance = 1e-8
  )
})

test_that("prior weight 2 is not equivalent to duplicating rows (Gaussian)", {
  skip_on_cran()
  set.seed(8L)
  sim <- simulate_site_trait(
    n_sites = 20, n_species = 1, n_traits = 3,
    mean_species_per_site = 1,
    Lambda_B = matrix(rnorm(6, sd = 0.3), 3, 2),
    psi_B = rep(0.2, 3),
    seed = 8L
  )
  df <- sim$data
  form <- value ~ 0 + trait + latent(0 + trait | site, d = 1, unique = FALSE)
  fit_dup <- suppressMessages(suppressWarnings(gllvmTMB(
    form, data = rbind(df, df), silent = TRUE
  )))
  fit_w2 <- suppressMessages(suppressWarnings(gllvmTMB(
    form, data = df, weights = rep(2, nrow(df)), silent = TRUE
  )))
  expect_equal(fit_dup$opt$convergence, 0L)
  expect_equal(fit_w2$opt$convergence, 0L)
  ## Prior weights scale the objective but do not duplicate the model frame:
  ## nobs() counts rows (duplication doubles nobs; weight 2 does not).
  expect_equal(nobs(fit_w2), nrow(df))
  expect_equal(nobs(fit_dup), 2L * nrow(df))
  expect_true(isTRUE(fit_w2$likelihood_weights$active))
  expect_false(isTRUE(fit_dup$likelihood_weights$active))
})