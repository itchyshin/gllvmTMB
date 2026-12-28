# #1739. Julia references use derivatives of a tilted log integral, not the
# weighted sample covariance used in R. Regenerate with GLLVModels.jl 75a7a9e1
# and fixtures/gllvmjl-parity/gen-aghq-conditional-moments.jl.
test_that("two-axis moments match Julia's log-integral derivatives", {
  grid <- .gllvmTMB_aghq_grid(2L, 7L)
  mode <- c(-0.1581529696125562, 0.271118896842905)
  # R stores the transpose of Julia's inverse Cholesky factor.
  Lt <- matrix(c(0.7946095977715777, -0.028544491180169038,
                 0, 0.843323380476928), 2L)
  L <- cbind(c(1.2, 0.9, -0.5, -0.8), c(0, 0.8, 1.1, 0.7))
  base <- c(-0.3, 0.4, -1.2, 0.8)
  y <- c(1, 0, 1, NA)
  got <- .aghq_site_moments(grid, mode, Lt, base, L, y, !is.na(y), "logit")
  expect_equal(got$log_marginal, -3.5360966824152773, tolerance = 1e-12)
  expect_equal(got$mean, c(-0.15084496849311807, 0.2557449668771635),
               tolerance = 1e-12)
  expect_equal(got$cov, matrix(c(0.6694524735138669, -0.021402402775970535,
                                 -0.021402402775970535, 0.7420757424975063), 2L),
               tolerance = 1e-12)
  expect_equal(got$response_mean[4], 0.7197583877181188, tolerance = 1e-12)
  expect_equal(got$mean_sd[4]^2, 0.026569855906444704, tolerance = 1e-12)
  expect_equal(got$predictive_sd^2, got$response_mean * (1 - got$response_mean))
  expect_equal(got$link_sd^2, diag(L %*% got$cov %*% t(L)))
  expect_gt(max(abs(got$mean - mode)), 0.01)
})

test_that("one-axis Bernoulli scores and masked responses match direct integration", {
  grid <- .gllvmTMB_aghq_grid(1L, 31L)
  for (link in c("logit", "probit")) {
    inv <- switch(link, logit = plogis, probit = pnorm)
    # The fourth response is hidden. Its placeholder must not enter the likelihood.
    y <- c(1, 0, 0, 999)
    obs <- c(TRUE, TRUE, TRUE, FALSE)
    b <- c(0.3, -0.2, 0.8, -0.3)
    L <- matrix(c(0.8, -0.5, 0.7, -0.6))
    f <- function(z) {
      dnorm(z) * inv(0.3 + 0.8 * z) * (1 - inv(-0.2 - 0.5 * z)) *
        (1 - inv(0.8 + 0.7 * z))
    }
    integral <- function(g) integrate(function(z) g(z) * f(z), -Inf, Inf,
                                      rel.tol = 1e-12)$value
    mass <- integral(function(z) 1)
    E <- function(g) integral(g) / mass
    p <- function(z) inv(-0.3 - 0.6 * z)
    got <- .aghq_site_moments(grid, 0.2, matrix(0.75), b, L, y, obs, link)
    expect_equal(got$log_marginal, log(mass), tolerance = 1e-9)
    expect_equal(got$mean, E(identity), tolerance = 1e-9)
    expect_equal(got$cov[1, 1], E(function(z) z^2) - E(identity)^2,
                 tolerance = 1e-9)
    expect_equal(got$response_mean[4], E(p), tolerance = 1e-9)
    expect_equal(got$mean_sd[4]^2, E(function(z) p(z)^2) - E(p)^2,
                 tolerance = 1e-9)
  }
})

test_that("an entirely masked site retains the prior and lognormal-Poisson variance", {
  b <- c(-0.4, 0.2)
  L <- cbind(c(0.7, -0.3), c(0.1, 0.5))
  got <- .aghq_site_moments(.gllvmTMB_aghq_grid(2L, 15L), c(0, 0), diag(2),
                            b, L, c(NA, NA), c(FALSE, FALSE), "log")
  v <- rowSums(L^2)
  mu <- exp(b + v / 2)
  expect_equal(got$log_marginal, 0, tolerance = 1e-12)
  expect_equal(got$mean, c(0, 0), tolerance = 1e-12)
  expect_equal(got$cov, diag(2), tolerance = 1e-12)
  expect_equal(got$response_mean, mu, tolerance = 1e-12)
  expect_equal(got$mean_sd^2, mu^2 * expm1(v), tolerance = 1e-12)
  expect_equal(got$predictive_sd^2, mu + mu^2 * expm1(v), tolerance = 1e-12)
})

test_that("rare data and large rates retain finite, nonnegative uncertainty", {
  # The likelihood underflows on the original scale and the variance
  # overflows. The log likelihood and the SD are both representable.
  got <- .aghq_site_moments(.gllvmTMB_aghq_grid(1L, 15L), 0, matrix(1),
                            c(-800, 400), matrix(c(0, 0.1)), c(1, NA),
                            c(TRUE, FALSE), "log")
  expect_equal(got$log_marginal, -800, tolerance = 1e-12)
  rate <- exp(400 + 0.005)
  expect_equal(got$response_mean[2] / rate, 1, tolerance = 1e-12)
  expect_equal(got$mean_sd[2] / rate, sqrt(expm1(0.01)), tolerance = 1e-12)
  expect_equal(got$predictive_sd[2] / rate, sqrt(expm1(0.01)), tolerance = 1e-12)
  saturated <- .aghq_site_moments(.gllvmTMB_aghq_grid(1L, 3L), 0, matrix(1),
                                  c(50, 1000), matrix(0, 2L), c(NA, NA),
                                  c(FALSE, FALSE), "logit")
  expect_equal(saturated$predictive_sd[1] / sqrt(plogis(-50)), 1, tolerance = 1e-14)
  expect_equal(saturated$predictive_sd[2], 0, tolerance = 1e-14)
  constant <- .aghq_site_moments(.gllvmTMB_aghq_grid(1L, 9L), 0, matrix(1),
                                 c(400, -400), matrix(c(0, 0.1)), c(NA, NA),
                                 c(FALSE, FALSE), "log")
  expect_equal(constant$mean_sd[1], 0)
  expect_equal(constant$predictive_sd[1] / exp(200), 1)
  expect_equal(constant$mean_sd[2] / exp(-400 + 0.005), sqrt(expm1(0.01)),
               tolerance = 1e-12)
  expect_error(.aghq_site_moments(.gllvmTMB_aghq_grid(1L, 3L), 0, matrix(1),
                                  800, matrix(0), NA, FALSE, "log"), "offsets")
})

test_that("masked Poisson AGHQ reproduces the Julia fit and both held-out moments", {
  skip_on_cran()
  d <- read.csv(test_path("fixtures", "gllvmjl-parity", "data-poisson.csv"))
  d$site <- factor(d$site)
  d$trait <- factor(d$trait)
  held <- c(1L, 12L)
  d$y[held] <- NA
  fit <- suppressMessages(gllvmTMB(
    y ~ 0 + trait + latent(0 + trait | site, d = 1, unique = FALSE),
    data = d, trait = "trait", unit = "site", family = poisson(),
    missing = miss_control(response = "include"),
    control = gllvmTMBcontrol(se = FALSE, aghq = 9L, loading_ridge = Inf,
                              aghq_n_adapt = 30L, aghq_multistart = TRUE)
  ))
  expect_true(fit$aghq$converged)
  expect_lt(abs(as.numeric(logLik(fit)) + 888.2344406444553), 1e-4)
  out <- .aghq_conditional_moments(fit)
  expect_false(out$parameter_uncertainty)
  expect_equal(out$log_marginal, fit$report$aghq_site_logL, tolerance = 1e-10)
  expect_identical(which(!out$rows$observed), held)
  expect_identical(out$rows$model_row, seq_len(nrow(d)))
  sites <- c(1L, 3L)
  expect_lt(max(abs(out$mode[sites, 1] - c(-0.40388628885, 0.14717810476))), 1e-4)
  expect_lt(max(abs(out$mean[sites, 1] - c(-0.36195219029, 0.09686701594))), 1e-4)
  expect_lt(max(abs(out$sd[sites, 1]^2 - c(0.29363481621, 0.24734676319))), 1e-4)
  expect_lt(max(abs(out$rows$response_mean[held] - c(1.45013318858, 1.38798933145))), 1e-4)
  expect_lt(max(abs(out$rows$mean_sd[held]^2 - c(0.64768553492, 0.31481496776))), 1e-4)
  expect_equal(out$rows$predictive_sd^2, out$rows$response_mean + out$rows$mean_sd^2)
  expect_gt(max(abs(out$rows$response_mean[held] - predict_missing(fit)$est)), 0.05)
  expect_error(predict_missing(fit, se = TRUE), class = "gllvmTMB_aghq_missing_se_unsupported")

  # The per-pass iteration cap can fire even on a healthy AGHQ fit (#874).
  capped <- fit
  capped$opt$convergence <- 1L
  expect_equal(.aghq_conditional_moments(capped), out)
  bad <- fit
  bad$aghq$converged <- FALSE
  expect_error(.aghq_conditional_moments(bad), "converged")
  bad <- fit
  bad$fit_health$converged <- FALSE
  expect_error(.aghq_conditional_moments(bad), "converged")
  bad <- fit
  bad$aghq$route <- "nested"
  expect_error(.aghq_conditional_moments(bad), "loadings-only")
  bad <- fit
  bad$tmb_data$weights_i <- NULL
  expect_error(.aghq_conditional_moments(bad), "weight")
  bad <- fit
  bad$tmb_data$site_id[held[1]] <- fit$n_sites
  expect_error(.aghq_conditional_moments(bad), "model rows")
  bad <- fit
  bad$tmb_data$trait_id[held[2]] <- -1L
  expect_error(.aghq_conditional_moments(bad), "model rows")
  bad <- fit
  bad$report$aghq_site_logL[3] <- bad$report$aghq_site_logL[3] + 0.001
  expect_error(.aghq_conditional_moments(bad), "site 3")
  bad <- fit
  bad$tmb_obj <- list(env = list(data = fit$tmb_obj$env$data))
  bad$tmb_obj$env$data$aghq_Lt[1, 1] <- -1
  expect_error(.aghq_conditional_moments(bad), "Cholesky")
  bad$tmb_obj$env$data$aghq_Lt <- NULL
  expect_error(.aghq_conditional_moments(bad), "incomplete")
})

test_that("logit predictions use the fixed design once and ignore masked placeholders", {
  skip_on_cran()
  set.seed(9174)
  n <- 30L
  dat <- expand.grid(trait = factor(letters[1:3]), unit = factor(seq_len(n)))
  dat$x <- rep(seq(-1, 1, length.out = n), each = 3L)
  eta <- c(-0.5, 0.1, 0.3) + c(0.2, -0.3, 0.4) * dat$x +
    c(0.7, -0.5, 0.3) * rep(rnorm(n), each = 3L)
  dat$value <- rbinom(nrow(dat), 1, pnorm(eta))
  dat$value[c(2, 5, 10)] <- NA
  fit <- suppressMessages(gllvmTMB(
    value ~ 0 + trait + trait:x + latent(0 + trait | unit, d = 1, unique = FALSE),
    dat, trait = "trait", unit = "unit", family = binomial("logit"),
    missing = miss_control(response = "include"),
    control = gllvmTMBcontrol(loading_ridge = 0.75, aghq = 9L, aghq_n_adapt = 30L,
                              aghq_multistart = FALSE, svd_start = FALSE, n_init = 1L, se = FALSE)
  ))
  got <- .aghq_conditional_moments(fit)
  expect_lt(max(abs(got$log_marginal - fit$report$aghq_site_logL)), 1e-10)
  expect_identical(got$rows$observed, !is.na(dat$value))
  beta <- as.vector(model.matrix(~ 0 + trait + trait:x, dat) %*% coef(fit))
  load <- fit$report$Lambda_B[dat$trait, 1]
  expect_equal(got$rows$link_mean, beta + load * got$mean[dat$unit, 1])
  expect_equal(got$rows$link_sd, abs(load) * got$sd[dat$unit, 1])
  fit$tmb_data$y[is.na(dat$value)] <- NA
  expect_equal(.aghq_conditional_moments(fit), got)
})

test_that("two-axis probit moments reconstruct penalised fits after serialisation", {
  skip_on_cran()
  set.seed(5)
  n <- 80L
  L <- cbind(c(1.2, 0.8, 0.6, 0.9, 0.5, 0.7), c(0, 0.7, -0.5, 0.4, 0.8, -0.6))
  eta <- tcrossprod(matrix(rnorm(n * 2L), n), L)
  eta <- sweep(eta, 2L, c(0, 0.3, -0.2, 0.5, -0.5, 0), "+")
  dat <- expand.grid(unit = factor(seq_len(n)), trait = factor(paste0("t", 1:6)))
  dat$value <- rbinom(nrow(dat), 1, pnorm(eta))
  prior <- data.frame(coefficient = paste0("traitt", 1:6), mean = 0, sd = 10)
  fit <- suppressWarnings(suppressMessages(gllvmTMB(
    value ~ 0 + trait + latent(0 + trait | unit, d = 2, unique = FALSE),
    dat, trait = "trait", unit = "unit", family = binomial("probit"),
    control = gllvmTMBcontrol(se = FALSE, fixed_effect_priors = prior,
                              aghq = 9L, aghq_multistart = FALSE, n_init = 1L)
  )))
  expect_true(fit$aghq$converged)
  expect_true(fit$aghq$penalised)
  out <- .aghq_conditional_moments(unserialize(serialize(fit, NULL)))
  expect_identical(dim(out$cov), c(2L, 2L, n))
  expect_identical(out$mode, fit$tmb_obj$env$data$aghq_mode)
  expect_lt(max(abs(out$log_marginal - fit$report$aghq_site_logL)), 1e-10)
  expect_gt(max(abs(out$cov[1, 2, ])), 0.01)
  expect_equal(out$sd^2, t(apply(out$cov, 3L, diag)))
  expect_equal(out$rows$site, as.integer(dat$unit))
  expect_equal(out$rows$trait, as.integer(dat$trait))
  base <- as.vector(model.matrix(~ 0 + trait, dat) %*% coef(fit))
  fitted_L <- fit$report$Lambda_B[dat$trait, , drop = FALSE]
  expect_equal(out$rows$link_mean, base + rowSums(fitted_L * out$mean[dat$unit, ]))
  expect_equal(out$rows$predictive_sd^2, out$rows$response_mean * (1 - out$rows$response_mean))
  expect_equal(predict(fit, type = "link")$est,
               base + rowSums(fitted_L * out$mode[dat$unit, ]))
  fit$tmb_data$n_trials <- NULL
  expect_error(.aghq_conditional_moments(fit), "Bernoulli")
})
