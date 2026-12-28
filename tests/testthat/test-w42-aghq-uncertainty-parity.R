# AGHQ parameter uncertainty (#1739). The Julia constants below come from
# GLLVModels.jl 36dde4a1a, src/families/aghq_{gaussian,poisson}.jl.
# For each k, use Y = reshape(y, 3, n), K = 1 and -a.objective(t, a.adapt(t))
# for the indicated parameter vector t. No Julia installation is needed here.
.w42_fit <- function(gaussian_response) {
  set.seed(if (gaussian_response) 1739L else 5L)
  n <- if (gaussian_response) 24L else 45L
  site <- factor(rep(seq_len(n), each = 3L))
  trait <- factor(rep(1:3, n))
  z <- rnorm(n)
  b <- c(-.3, .5, .2)
  L <- if (gaussian_response) c(.9, -.6, .4) else c(.45, -.36, .24)
  eta <- b[trait] + L[trait] * z[site]
  y <- if (gaussian_response) eta + rnorm(length(eta), sd = .55) else
    rpois(length(eta), exp(eta))
  fit <- gllvmTMB(
    y ~ 0 + trait + latent(0 + trait | site, d = 1, unique = FALSE),
    data = data.frame(site, trait, y), unit = "site",
    family = if (gaussian_response) gaussian() else poisson(),
    control = gllvmTMBcontrol(
      n_init = 1L, init_jitter = 0, se = FALSE, aghq = 7L,
      aghq_ridge = Inf, aghq_multistart = FALSE, laplace_auto_refit = FALSE
    )
  )
  expect_true(fit$aghq$used)
  expect_true(fit$aghq$converged)
  list(fit = fit, theta = c(b, if (gaussian_response) log(.55), L))
}

test_that("unreliable information does not produce standard errors", {
  good <- .w42_information(diag(c(4, 9)), 1e8)
  expect_equal(good$se, c(.5, 1 / 3))
  expect_equal(good$condition, 9 / 4)
  expect_error(.w42_information(diag(c(1, Inf)), 1e8), "finite symmetric")
  for (x in c(-1, 0, 1e-12)) {
    bad <- .w42_information(diag(c(1, x)), 1e8)
    expect_identical(bad$pd, x > 0)
    expect_true(all(is.na(bad$se)))
  }
})

test_that("Gaussian quadrature agrees with the exact marginal and Laplace curvature", {
  x <- .w42_fit(TRUE)
  fit <- x$fit
  ref <- .w42_gaussian_reference(fit)
  expect_true(ref$ok)
  expect_lt(abs(ref$exact - ref$reported), 1e-9)
  expect_lt(max(abs(ref$site - fit$report$aghq_site_logL)), 1e-9)

  # Deliberately corrupt a stored likelihood to check that the oracle can fail.
  changed <- fit
  changed$objective_components$likelihood_nll <- -ref$exact + .1
  expect_false(.w42_gaussian_reference(changed)$ok)

  before <- fit$tmb_obj$env$data$aghq_mode
  probe <- .w42_aghq_problem(fit)
  expect_error(probe$nll(x$theta[-1L]), "Supply finite values")
  expect_error(probe$nll(replace(x$theta, 1, NA_real_)), "Supply finite values")
  expect_error(.w42_gaussian_reference(fit, 0), "positive tolerance")
  changed$aghq$ridge_tau <- 2
  expect_error(.w42_aghq_uncertainty(changed), "aghq_ridge = Inf")
  expect_lt(max(abs(probe$nll(x$theta) - 88.14530878243937)), 1e-9)
  d <- .w42_aghq_uncertainty(fit)
  expect_identical(d$order$k, c(3L, 5L, 7L))
  expect_lt(max(abs(d$order$logLik - ref$exact)), 1e-9)
  expect_true(all(d$order$pd))
  expect_true(all(d$order$condition < 1e4))
  expect_true(all(d$order$fd_consistent))
  expect_lt(max(d$order$gradient_change), 1e-4)
  expect_lt(max(d$order$hessian_change), 1e-3)
  expect_lt(d$frozen_gradient_gap, 1e-5)
  # With complete panels and trait intercepts, H_beta = n Sigma^{-1}.
  sigma <- exp(fit$opt$par[names(fit$opt$par) == "log_sigma_eps"])
  V <- tcrossprod(fit$report$Lambda_B) + diag(sigma^2, 3L)
  exact_H <- fit$tmb_data$n_sites * solve(V)
  expect_lt(max(abs(d$hessian[["7"]][1:3, 1:3] - exact_H)), 1e-4)
  expect_lt(max(abs(d$hessian[["7"]] - d$frozen_hessian)), 1e-3)
  expect_lt(max(abs(d$hessian[["7"]] - d$laplace$hessian)), 1e-3)
  expect_lt(max(abs(d$se_ratio - 1)), 1e-5)
  expect_true(d$stable)
  expect_identical(fit$tmb_obj$env$data$aghq_mode, before)
  expect_equal(fit$tmb_obj$fn(fit$opt$par), -ref$exact, tolerance = 1e-10)
})

test_that("Poisson adaptive rules approach direct integration and distinguish frozen scores", {
  x <- .w42_fit(FALSE)
  fit <- x$fit
  julia <- c(-193.69138245030328, -193.68835004083394, -193.68841223644728)
  expect_lt(max(abs(.w42_aghq_problem(fit)$nll(x$theta) + julia)), 1e-8)
  d <- .w42_aghq_uncertainty(fit)
  td <- fit$tmb_data
  eta <- drop(td$X_fix %*% fit$opt$par[names(fit$opt$par) == "b_fix"])
  L <- fit$report$Lambda_B[td$trait_id + 1L, 1L]
  # Move only the final loading and compare its score and second derivative
  # to a separate adaptive integral, including the normalising constants.
  direct <- function(shift) {
    loading <- L + shift * (td$trait_id == 2L)
    sum(vapply(split(seq_along(eta), td$site_id), function(i) {
      density <- function(z) {
        vapply(z, function(u) {
          mu <- exp(eta[i] + loading[i] * u)
          dnorm(u) * prod(dpois(td$y[i], mu))
        }, numeric(1))
      }
      log(integrate(density, -Inf, Inf, rel.tol = 1e-10, abs.tol = 0)$value)
    }, numeric(1)))
  }
  h <- 1e-3
  nll <- -vapply(c(-h, 0, h), direct, numeric(1))
  error <- abs(d$order$logLik + nll[2])
  expect_lt(error[3], error[1])
  expect_lt(error[3], 1e-4)
  expect_lt(d$logLik_error, 1e-7)
  expect_lt(abs(d$gradient[6, "7"] - (nll[3] - nll[1]) / (2 * h)), 1e-4)
  curvature <- diff(nll, differences = 2) / h^2
  expect_lt(abs(d$hessian[["7"]][6, 6] - curvature), .002)
  expect_lt(abs(d$hessian[["7"]][6, 6] - curvature),
            abs(d$frozen_hessian[6, 6] - curvature))
  expect_true(all(d$order$pd))
  expect_true(all(is.finite(d$se) & d$se > 0))
  expect_lt(max(d$order$gradient_change), 1e-4)
  expect_lt(max(d$order$hessian_change), 1e-3)
  expect_lt(max(abs(d$gradient[, "7"])), 1e-3)
  expect_gt(d$frozen_gradient_gap, 1e-8)
  expect_gt(max(abs(d$se_ratio[, "7"] - 1)), 1e-3)
  expect_lt(d$order$se_change[3], .01)
  expect_true(d$stable)
  expect_error(.w42_gaussian_reference(fit), "Gaussian")
})

test_that("the compiled cloglog likelihood and scores stay finite in both tails", {
  # Keep exactly one row active. Differencing cumulative log likelihoods
  # would lose a tiny tail contribution after a large negative value.
  dat <- data.frame(site = factor(rep(1:6, each = 2)),
                    trait = factor(rep(1:2, 6)), y = rep(c(0, 1, 1, 0), 3))
  fit <- gllvmTMB(y ~ 0 + trait, data = dat, unit = "site",
                  family = binomial("cloglog"), control = gllvmTMBcontrol(se = FALSE))
  td <- fit$tmb_data
  td$is_y_observed[] <- 0L
  td$is_y_observed[1L] <- 1L
  eta <- sort(c(seq(-50, 50, .5), -20 + c(-1, 1) * 1e-9, -5 + c(-1, 1) * 1e-9))
  for (counts in list(c(0, 1), c(1, 1), c(2, 5), c(5, 5))) {
    y <- counts[1]
    n <- counts[2]
    td$y[1] <- y
    td$n_trials[1] <- n
    obj <- TMB::MakeADFun(td, fit$tmb_params, map = fit$tmb_map,
                          random = NULL, DLL = "gllvmTMB", silent = TRUE)
    ref <- .w42_cloglog_parity(eta, y, n)
    expect_true(all(ref$ok))
    expect_true(all(is.finite(ref$log_p)))
    actual <- vapply(eta, function(t) {
      par <- obj$par
      par[names(par) == "b_fix"] <- t
      c(-obj$fn(par), -sum(obj$gr(par)), -sum(obj$he(par)))
    }, numeric(3))
    expect_true(all(is.finite(actual)))
    expect_lt(max(abs(actual[1, ] - ref$log_mass) / pmax(1, abs(ref$log_mass))), 1e-12)
    # The log success score is lambda / expm1(lambda), vanishing at +Inf.
    lambda <- exp(eta)
    score <- y * lambda / expm1(lambda) - (n - y) * lambda
    expect_lt(max(abs(actual[2, ] - score) / pmax(1, abs(score))), 1e-12)
    if (y == 0) expect_lt(max(abs(actual[1, ] / -lambda - 1)), 1e-14)
    if (y == 1 && n == 1) {
      # The first omitted term in the curvature expansion is O(lambda^4).
      left <- eta <= -17
      x <- lambda[left]
      expect_lt(max(abs(actual[3, left] / (-x / 2 + x^2 / 6) - 1)), 1e-12)
    }
  }
  # Actual _isdm_* values from the same Julia revision as the AGHQ cases.
  ref <- .w42_cloglog_parity(c(-50, -20 + 1e-9, 0, 50), 2, 5)
  expect_equal(ref$julia_log_p, c(-50, -20.00000002003398, -.45867514538708193, 0),
               tolerance = 1e-14)
  expect_equal(ref$julia_log_mass / c(-97.69741490700595, -37.69741495325738,
                                     -1.6147651977801183, -1.5554116585761217e22),
               rep(1, 4), tolerance = 1e-14)
})

test_that("rare binary traits expose a Laplace runaway with healthy probit VA", {
  # Reduced from dev/gapclose/tau-prerun-dataset2.R. The second trait has
  # a low baseline probability independent of the latent axis.
  set.seed(20260903L)
  n <- 100L
  p <- 6L
  L <- rnorm(p, sd = 1.5)
  eta <- sweep(outer(rnorm(n), L), 2L, qnorm(seq(.01, .30, length.out = p)), "+")
  eta[, 2] <- qnorm(.02)
  dat <- data.frame(site = factor(rep(seq_len(n), p)),
                    trait = factor(rep(seq_len(p), each = n)),
                    y = rbinom(n * p, 1, pnorm(eta)))
  one <- function(control) {
    gllvmTMB(y ~ 0 + trait + latent(0 + trait | site, d = 1, unique = FALSE),
             data = dat, unit = "site", family = binomial("probit"), control = control)
  }
  lap <- one(gllvmTMBcontrol(n_init = 1L, se = TRUE, laplace_auto_refit = FALSE,
                             laplace_warn_thresh = FALSE, warn_runaway = FALSE))
  va <- one(gllvmTMBcontrol(integration = "va"))
  result <- .w42_binary_degeneracy(lap, va)
  expect_equal(min(result$prevalence), .03)
  expect_true(result$low_prevalence)
  expect_gt(result$laplace_max, 8)
  expect_lt(result$va_max, 3)
  expect_true(result$va_pd)
  expect_lt(result$va_condition, 1e3)
  expect_true(result$va_well_conditioned)
  expect_true(result$runaway)
  expect_true(result$flagged)
  # The Laplace Hessian is positive definite but much worse conditioned.
  # A stricter condition limit isolates that signal on the same live fits.
  expect_true(result$laplace_pd)
  expect_gt(result$laplace_condition, 1e3)
  condition_only <- .w42_binary_degeneracy(lap, va, loading_limit = 100,
                                             condition_limit = 1e3)
  expect_false(condition_only$runaway)
  expect_true(condition_only$hessian_collapse)
  expect_true(condition_only$flagged)
  expect_false(.w42_binary_degeneracy(lap, va, prevalence_limit = .01)$flagged)
  expect_false(.w42_binary_degeneracy(lap, va, condition_limit = 1)$flagged)
  penalised <- lap
  penalised$aghq$penalised <- TRUE
  expect_error(.w42_binary_degeneracy(penalised, va), "without priors")

  # Isolate the second failure mode and distinguish missing information.
  lap$sd_report <- NULL
  missing <- .w42_binary_degeneracy(lap, va, loading_limit = 100)
  expect_true(is.na(missing$hessian_collapse))
  expect_true(is.na(missing$flagged))
  lap$sd_report <- list(pdHess = FALSE)
  collapsed <- .w42_binary_degeneracy(lap, va, loading_limit = 100)
  expect_false(collapsed$runaway)
  expect_true(collapsed$hessian_collapse)
  expect_true(collapsed$flagged)
  lap$tmb_data$y[1] <- 1 - lap$tmb_data$y[1]
  expect_error(.w42_binary_degeneracy(lap, va), "Use identical rows")
})

test_that("invalid data and unsupported fit routes give a next step", {
  expect_error(.w42_aghq_uncertainty(NULL), "Refit with")
  expect_error(.w42_aghq_uncertainty(NULL, step = NaN), "Try")
  expect_error(.w42_aghq_uncertainty(NULL, condition_limit = .5), "Try")
  expect_error(.w42_binary_degeneracy(NULL, NULL), "Fit the same binary data")
  expect_error(.w42_binary_degeneracy(NULL, NULL, prevalence_limit = 1), "Try")
  for (bad in list(NULL, TRUE, NA_real_, Inf, -51, 51, "0", matrix(0))) {
    expect_error(.w42_cloglog_parity(bad), "Use 0")
  }
  for (bad in list(-1, 2, 0.5, NA_real_, 1:3, FALSE)) {
    expect_error(.w42_cloglog_parity(c(0, 1), bad), "Use 0")
  }
  expect_error(.w42_cloglog_parity(0, 0, 0), "Use 0")
})
