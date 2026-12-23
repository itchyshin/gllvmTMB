test_that("missing predictor Gamma Laplace uses the observed joint Hessian", {
  skip_on_cran()
  # GLLVModels.jl #1717, 0a86c417aa04c04d43c998a5ced20df853ccf7d4,
  # test/test_missing_predictor_multi.jl. Only the benchmark site's response
  # enters the comparison. Other sites establish the fitted model's design.
  response <- c(0.12, 4.5, 0.18, 3.2)
  intercept <- c(0.1, -0.4, 0.6, 0)
  loading <- c(0.7, -0.45, 0.55, 0.3)
  slope <- 0.8
  shape <- 2.5
  x_mean <- 0.15
  x_sd <- 0.6
  n_site <- 12L
  set.seed(1717)
  data <- data.frame(
    site = factor(rep(seq_len(n_site), each = 4L)),
    trait = factor(rep(seq_len(4L), n_site)),
    x = rep(c(NA, seq(-1, 1, length.out = n_site - 1L)), each = 4L),
    y = stats::rgamma(4L * n_site, shape = shape, rate = 1)
  )
  data$y[seq_along(response)] <- response
  fit <- gllvmTMB(
    y ~ 0 + trait + mi(x) + latent(1 | site, d = 1, unique = FALSE),
    data = data, trait = "trait", unit = "site", family = Gamma(link = "log"),
    impute = list(x = x ~ 1), missing = miss_control(predictor = "model"),
    control = gllvmTMBcontrol(n_init = 1L, se = FALSE), silent = TRUE
  )

  tmb_data <- fit$tmb_data
  expect_identical(as.integer(tmb_data$mi_missing_index), 0L)
  site_rows <- tmb_data$mi_unit_id == 0L
  expect_equal(tmb_data$y[site_rows], response)
  tmb_data$is_y_observed <- as.integer(site_rows)
  pars <- fit$tmb_params
  slope_col <- tmb_data$mi_col + 1L
  pars$b_fix[-slope_col] <- intercept
  pars$b_fix[slope_col] <- slope
  pars$theta_rr_B[] <- loading
  pars$log_phi_gamma[] <- log(shape)
  pars$beta_mi[] <- x_mean
  pars$log_sigma_mi[] <- log(x_sd)
  obj <- TMB::MakeADFun(
    tmb_data, pars, map = fit$tmb_map, random = c("z_B", "x_mis"),
    DLL = "gllvmTMB", silent = TRUE
  )
  other_x_ll <- sum(stats::dnorm(tmb_data$mi_x_unit[-1L], x_mean, x_sd, log = TRUE))
  actual <- -obj$fn(obj$par) - other_x_ll

  design <- cbind(loading, slope)
  prior_precision <- diag(c(1, 1 / x_sd^2))
  conditional_mean <- function(par) exp(intercept + drop(design %*% par))
  joint_ll <- function(par) {
    mu <- conditional_mean(par)
    sum(stats::dgamma(response, shape = shape, rate = shape / mu, log = TRUE)) +
      stats::dnorm(par[1L], log = TRUE) + stats::dnorm(par[2L], x_mean, x_sd, log = TRUE)
  }
  joint_score <- function(par) {
    drop(crossprod(design, shape * (response / conditional_mean(par) - 1))) -
      drop(prior_precision %*% (par - c(0, x_mean)))
  }
  mode <- stats::optim(
    c(0, x_mean), function(par) -joint_ll(par), function(par) -joint_score(par),
    method = "BFGS", control = list(reltol = 1e-14)
  )$par
  joint_hessian <- function(weight) {
    prior_precision + crossprod(design, weight * design)
  }
  # Polish the independent mode so rounding in the oracle's optimizer
  # does not dominate the log-determinant comparison.
  weight <- shape * response / conditional_mean(mode)
  mode <- mode + drop(solve(joint_hessian(weight), joint_score(mode)))
  laplace_ll <- function(weight) {
    joint_ll(mode) + log(2 * pi) - sum(log(diag(chol(joint_hessian(weight)))))
  }
  observed <- laplace_ll(shape * response / conditional_mean(mode))
  fisher <- laplace_ll(shape)
  expect_gt(abs(observed - fisher), 1e-3)
  expect_lt(abs(actual - observed), 1e-8)
  expect_lt(abs(actual - (-11.34199479042485)), 1e-8)
})
