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

## `BIC(fit1, fit2)` must keep stats' data.frame(df, BIC) with call row
## names. The penalty stays Rule A's effective n, which is smaller than
## logLik()$nobs on a masked include fit.
test_that("BIC(fit1, fit2) is a data.frame with Rule A effective-n values", {
  skip_on_cran()
  set.seed(1905L)
  sim <- simulate_site_trait(
    n_sites = 12L, n_species = 2L, n_traits = 2L,
    mean_species_per_site = 2L, seed = 1905L
  )
  dat1 <- sim$data
  dat2 <- sim$data
  dat1$value[1:4] <- NA_real_
  dat2$value[5:9] <- NA_real_
  fit1 <- suppressMessages(gllvmTMB(
    value ~ 0 + trait + latent(0 + trait | site, d = 1, unique = FALSE),
    data = dat1,
    unit = "site",
    missing = miss_control(response = "include"),
    silent = TRUE
  ))
  fit2 <- suppressMessages(gllvmTMB(
    value ~ 0 + trait,
    data = dat2,
    unit = "site",
    missing = miss_control(response = "include"),
    silent = TRUE
  ))
  expect_true(inherits(fit1, "gllvmTMB_multi"))
  expect_true(inherits(fit1, "gllvmTMB"))
  expect_true(inherits(fit2, "gllvmTMB_multi"))
  expect_true(inherits(fit2, "gllvmTMB"))

  rule_a_bic <- function(fit) {
    ll <- stats::logLik(fit)
    n_eff <- gllvmTMB:::.gllvmTMB_bic_n(fit)
    -2 * as.numeric(ll) + attr(ll, "df") * log(n_eff)
  }
  nobs_bic <- function(fit) {
    ll <- stats::logLik(fit)
    -2 * as.numeric(ll) + attr(ll, "df") * log(stats::nobs(fit))
  }
  expect_lt(gllvmTMB:::.gllvmTMB_bic_n(fit1), stats::nobs(fit1))
  expect_lt(gllvmTMB:::.gllvmTMB_bic_n(fit2), stats::nobs(fit2))
  expect_gt(abs(rule_a_bic(fit1) - nobs_bic(fit1)), 1e-6)
  expect_gt(abs(rule_a_bic(fit2) - nobs_bic(fit2)), 1e-6)

  b1 <- stats::BIC(fit1)
  b2 <- stats::BIC(fit2)
  expect_type(b1, "double")
  expect_type(b2, "double")
  expect_length(b1, 1L)
  expect_length(b2, 1L)
  expect_null(dim(b1))
  expect_null(dim(b2))
  expect_equal(as.numeric(b1), rule_a_bic(fit1), tolerance = 1e-8)
  expect_equal(as.numeric(b2), rule_a_bic(fit2), tolerance = 1e-8)

  tab <- stats::BIC(fit1, fit2)
  expect_s3_class(tab, "data.frame")
  expect_named(tab, c("df", "BIC"))
  expect_identical(rownames(tab), c("fit1", "fit2"))
  expect_equal(
    tab$df,
    c(
      as.numeric(attr(stats::logLik(fit1), "df")),
      as.numeric(attr(stats::logLik(fit2), "df"))
    )
  )
  expect_equal(tab$BIC, c(rule_a_bic(fit1), rule_a_bic(fit2)), tolerance = 1e-8)
  expect_equal(tab$BIC, c(as.numeric(b1), as.numeric(b2)), tolerance = 1e-8)
  expect_equal(tab[["BIC"]], c(as.numeric(b1), as.numeric(b2)), tolerance = 1e-8)
})