.temporal_edge_data <- function() {
  d <- expand.grid(
    series = c("a", "b", "c"), occasion = 1:3,
    trait = c("t1", "t2", "t3"), KEEP.OUT.ATTRS = FALSE
  )
  set.seed(260910L)
  d$value <- stats::rnorm(nrow(d))
  d
}

.temporal_edge_fit <- function() {
  d <- .temporal_edge_data()
  suppressWarnings(gllvmTMB(
    value ~ 0 + trait + temporal_indep(0 + trait | series, time = occasion),
    data = d, unit = "series", family = stats::gaussian(), silent = TRUE,
    control = gllvmTMBcontrol(se = FALSE)
  ))
}

.temporal_edge_covariance_fixture <- function() {
  d <- data.frame(
    series = rep("a", 3L), occasion = c(1L, 1L, 2L),
    trait = factor(c("t2", "t1", "t2"), levels = c("t1", "t2"))
  )
  list(
    data = d, trait_col = "trait",
    temporal = list(series_col = "series", time_col = "occasion",
      structure = "ar1", mode = "indep"),
    tmb_obj = list(env = list(parList = function(par) par)),
    opt = list(par = list(
      theta_temporal_time = atanh(0.5 / (1 - 1e-6)),
      theta_temporal_diag = log(c(2, 3))
    )),
    report = list(sigma_eps = c(0.25, 0.75))
  )
}

test_that("temporal covariance preserves singleton row and column dimensions", {
  fit <- .temporal_edge_covariance_fixture()
  covariance <- gllvmTMB:::.temporal_forecast_covariance
  d <- fit$data
  one <- d[1L, , drop = FALSE]
  left <- covariance(fit, one, d, add_obs_noise = FALSE)
  right <- covariance(fit, d, one, add_obs_noise = FALSE)
  single <- covariance(fit, one, one, add_obs_noise = FALSE)

  expect_identical(dim(left), c(1L, 3L))
  expect_identical(dim(right), c(3L, 1L))
  expect_identical(dim(single), c(1L, 1L))
  expect_equal(left, matrix(c(9, 0, 4.5), nrow = 1L))
  expect_equal(right, t(left))
  expect_equal(single, matrix(9, nrow = 1L))
  expect_equal(covariance(fit, one), matrix(9 + 0.75^2, nrow = 1L))

  # A single fitted trait must still produce a matrix, not a scalar.
  fit$data <- droplevels(one)
  fit$opt$par$theta_temporal_diag <- log(3)
  fit$report$sigma_eps <- 0.5
  single_trait <- covariance(fit, fit$data)
  expect_identical(dim(single_trait), c(1L, 1L))
  expect_equal(single_trait, matrix(9.25, nrow = 1L))
  expect_equal(diag(single_trait), 9.25)
})

test_that("temporal observation noise follows trait indices and explicit flags", {
  fit <- .temporal_edge_covariance_fixture()
  covariance <- gllvmTMB:::.temporal_forecast_covariance
  d <- fit$data
  latent <- matrix(c(9, 0, 4.5, 0, 4, 0, 4.5, 0, 9), nrow = 3L)
  observed <- latent + diag(c(0.75, 0.25, 0.75)^2)

  expect_equal(covariance(fit, d), observed)
  expect_equal(covariance(fit, d, d), observed)
  expect_equal(covariance(fit, d, d, add_obs_noise = FALSE), latent)

  # Irrelevant columns must not determine whether a diagonal is requested.
  other <- transform(d, unused = seq_len(nrow(d)))
  expect_equal(covariance(fit, d, other), latent)
  expect_equal(covariance(fit, d, other, add_obs_noise = TRUE), observed)

  fit$report$sigma_eps <- 0.5
  expect_equal(covariance(fit, d), latent + diag(0.5^2, nrow(d)))
})

test_that("temporal forecasts agree with dense conditioning in future row order", {
  fit <- .temporal_edge_fit()
  future <- data.frame(
    series = rep("b", 3L), occasion = rep(4L, 3L),
    trait = c("t3", "t1", "t2")
  )
  forecast <- forecast_temporal(fit, future, se.fit = TRUE)
  panel <- rbind(fit$data[, names(future), drop = FALSE], future)
  par <- fit$tmb_obj$env$parList(fit$opt$par)
  trait_levels <- levels(fit$data$trait)
  trait <- match(as.character(panel$trait), trait_levels)
  series <- as.character(panel$series)
  rho <- (1 - 1e-6) * tanh(par$theta_temporal_time)
  gap <- abs(outer(panel$occasion, panel$occasion, "-"))
  trait_sd <- exp(par$theta_temporal_diag)[trait]
  covariance <- rho^gap * outer(trait_sd, trait_sd) *
    outer(series, series, "==") * outer(trait, trait, "==")
  residual_sd <- rep_len(as.numeric(fit$report$sigma_eps), length(trait_levels))
  diag(covariance) <- diag(covariance) + residual_sd[trait]^2

  observed <- seq_len(nrow(fit$data))
  requested <- nrow(fit$data) + seq_len(nrow(future))
  Voo <- covariance[observed, observed, drop = FALSE]
  Von <- covariance[observed, requested, drop = FALSE]
  Vnn <- covariance[requested, requested, drop = FALSE]
  X <- stats::model.matrix(~ 0 + trait, panel)
  mu <- as.numeric(X %*% gllvmTMB:::.gllvmTMB_b_fix_values(fit))
  gain <- t(solve(Voo, Von))
  expected_mean <- mu[requested] +
    as.numeric(gain %*% (fit$data$value - mu[observed]))
  expected_variance <- diag(Vnn - gain %*% Von)

  expect_identical(as.character(forecast$trait), future$trait)
  expect_equal(forecast$est, expected_mean, tolerance = 1e-8)
  expect_equal(forecast$se.fit, sqrt(pmax(expected_variance, 0)), tolerance = 1e-8)
  expect_equal(forecast_temporal(fit, future)$est, expected_mean, tolerance = 1e-8)
})

test_that("temporal bootstrap accepts NULL seeds and performs both refits", {
  fit <- .temporal_edge_fit()
  set.seed(7L)
  expected_seeds <- sample.int(.Machine$integer.max, size = 2L)
  set.seed(7L)
  out <- bootstrap_temporal(fit, n_boot = 2L, seed = NULL)

  expect_identical(out$replicate, 1:2)
  expect_equal(out$seed, expected_seeds)
  expect_true(all(is.finite(out$convergence)), info = paste(out$error, collapse = "; "))
  expect_true(all(is.finite(out$objective)), info = paste(out$error, collapse = "; "))
  expect_true(all(is.finite(out$time_estimate)))
  expect_true(all(abs(out$time_estimate) < 1))
})

test_that("temporal bootstrap recovers locally scoped fitting arguments", {
  local_fit <- function() {
    local_data <- .temporal_edge_data()
    local_control <- gllvmTMBcontrol(se = FALSE)
    local_family <- stats::gaussian()
    local_formula <- value ~ 0 + trait +
      temporal_indep(0 + trait | series, time = occasion)
    suppressWarnings(gllvmTMB(
      local_formula, data = local_data, unit = "series",
      family = local_family, control = local_control, silent = TRUE
    ))
  }
  fit <- local_fit()
  set.seed(260917L)
  expected_next <- stats::runif(1L)
  set.seed(260917L)
  out <- bootstrap_temporal(fit, n_boot = 2L, seed = 7L)

  expect_equal(stats::runif(1L), expected_next)
  expect_identical(out$replicate, 1:2)
  expect_true(all(is.finite(out$convergence)), info = paste(out$error, collapse = "; "))
  expect_true(all(is.finite(out$objective)), info = paste(out$error, collapse = "; "))
  expect_true(all(is.finite(out$time_estimate)))
  expect_true(all(abs(out$time_estimate) < 1))
})

test_that("temporal bootstrap with seed = NULL leaves the caller's RNG state unchanged", {
  fit <- .temporal_edge_fit()
  set.seed(11L)
  before <- get(".Random.seed", envir = globalenv(), inherits = FALSE)
  out <- bootstrap_temporal(fit, n_boot = 2L, seed = NULL)
  expect_identical(get(".Random.seed", envir = globalenv(), inherits = FALSE), before)
  expect_identical(out$replicate, 1:2)

  # The NULL-seed draws still continue the caller's stream.
  set.seed(11L)
  expected_seeds <- sample.int(.Machine$integer.max, size = 2L)
  set.seed(11L)
  out <- bootstrap_temporal(fit, n_boot = 2L, seed = NULL)
  expect_equal(out$seed, expected_seeds)
  expect_identical(get(".Random.seed", envir = globalenv(), inherits = FALSE)[1:2],
                   before[1:2])

  # A supplied seed is still restored as before.
  set.seed(12L)
  before <- get(".Random.seed", envir = globalenv(), inherits = FALSE)
  invisible(bootstrap_temporal(fit, n_boot = 2L, seed = 7L))
  expect_identical(get(".Random.seed", envir = globalenv(), inherits = FALSE), before)
})

test_that("temporal bootstrap with seed = NULL does not create .Random.seed", {
  fit <- .temporal_edge_fit()
  had_seed <- exists(".Random.seed", envir = globalenv(), inherits = FALSE)
  old_seed <- if (had_seed) get(".Random.seed", envir = globalenv(), inherits = FALSE)
  withr::defer({
    if (had_seed) {
      assign(".Random.seed", old_seed, envir = globalenv())
    }
  })
  if (had_seed) {
    suppressWarnings(rm(".Random.seed", envir = globalenv()))
  }
  skip_if(
    exists(".Random.seed", envir = globalenv(), inherits = FALSE),
    "could not clear .Random.seed"
  )
  out <- bootstrap_temporal(fit, n_boot = 2L, seed = NULL)
  expect_false(exists(".Random.seed", envir = globalenv(), inherits = FALSE))
  expect_identical(out$replicate, 1:2)
})
