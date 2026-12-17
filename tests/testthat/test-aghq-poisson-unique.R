# Directly integrate over the untransformed normal effects. This reference
# does not use the nested solver's modes, curvatures, or Hermite rule.
.poisson_unique_direct <- function(y, beta, loading, sd) {
  integral <- function(f) stats::integrate(
    function(z) vapply(z, f, numeric(1L)), -9, 9,
    rel.tol = 1e-9, abs.tol = 0)$value
  apply(y, 1L, function(counts) {
    log(integral(function(shared) {
      eta <- beta + loading * shared
      # Pull out the maximum log density on a coarse grid so that even
      # the integrals at extreme shared scores stay representable.
      factors <- vapply(seq_along(counts), function(j) {
        log_density <- function(z) stats::dpois(
          counts[j], exp(eta[j] + sd[j] * z), log = TRUE) +
          stats::dnorm(z, log = TRUE)
        shift <- max(log_density(seq(-9, 9, by = 0.5)))
        exp(shift + log(integral(function(z) exp(log_density(z) - shift))))
      }, numeric(1L))
      prod(factors) * stats::dnorm(shared)
    }))
  })
}

test_that("nested Poisson AGHQ fits and retains the shared and unique variances", {
  skip_on_cran()
  set.seed(8123)
  n <- 55L
  eta <- sweep(tcrossprod(rnorm(n), c(.65, -.45, .55)), 2L,
               c(.2, -.15, .45), "+")
  y <- matrix(rpois(n * 3L, exp(eta + matrix(
    rnorm(n * 3L, sd = rep(c(.35, .50, .65), each = n)), n))), n)
  wide <- data.frame(t1 = y[, 1L], t2 = y[, 2L], t3 = y[, 3L],
                     site = factor(seq_len(n)))
  fit <- gllvmTMB(
    traits(t1, t2, t3) ~ 1 + latent(1 | site, d = 1, unique = TRUE),
    wide, family = poisson(), unit = "site",
    control = gllvmTMBcontrol(aghq = 15L, aghq_ridge = Inf, se = FALSE)
  )
  expect_true(fit$aghq$nested_poisson)
  expect_true(fit$aghq$converged)
  expect_setequal(fit$aghq$blocks, c("z_B", "s_B"))
  expect_null(fit$sd_report)
  expect_error(confint(fit), "unavailable for nested Poisson AGHQ")
  expect_true(all(is.finite(predict(fit)$est)))
  expect_error(aghq_psi_profile(fit, "unknown", 0.02),
               class = "gllvmTMB_aghq_psi_profile_trait")
  expect_error(aghq_psi_profile(fit, "t2", -0.02),
               class = "gllvmTMB_aghq_psi_profile_grid")
  expect_error(aghq_psi_profile(list(), "t2", 0.02),
               class = "gllvmTMB_aghq_psi_profile_fit")
  before <- fit$opt$par
  report_state <- fit$tmb_obj$env$last.par.best
  profile <- aghq_psi_profile(fit, "t2", c(0, 0.02, 0.02))
  expect_identical(profile$variance, c(0, 0.02))
  expect_true(all(profile$status == "ok"))
  expect_lt(abs(profile$delta_nll[1L]), 1e-6)
  expect_gt(profile$delta_nll[2L], 0)
  expect_identical(fit$opt$par, before)
  expect_identical(fit$tmb_obj$env$last.par.best, report_state)
  par <- fit$opt$par
  beta <- unname(par[names(par) == "b_fix"])
  loading <- drop(fit$report$Lambda_B)
  sd <- exp(unname(par[names(par) == "theta_diag_B"]))
  expect_true(all(sd > 0))
  expect_gt(max(sd), 0.1)
  idx <- c(1L, 4L, 5L, 12L)
  fitted <- .poisson_unique_direct(y, beta, loading, sd)
  expect_lt(abs(sum(fitted) - as.numeric(logLik(fit))), 1e-5)
  expect_equal(as.numeric(fit$tmb_obj$fn(par)), -as.numeric(logLik(fit)),
               tolerance = 1e-9)
  # Re-evaluate with positive Psi and at the zero-Psi limit, independently
  # of the simulation's boundary estimate.
  data <- fit$tmb_data
  keep <- (data$site_id + 1L) %in% idx
  for (name in c("y", "site_id", "trait_id", "offset_vec")) {
    data[[name]] <- data[[name]][keep]
  }
  data$site_id <- match(data$site_id + 1L, idx) - 1L
  data$X_fix <- data$X_fix[keep, , drop = FALSE]
  data$n_sites <- length(idx)
  obj <- .aghq_poisson_unique_objective(data, par, .gllvmTMB_aghq_grid(1L, 25L))
  positive_sd <- c(0.35, 0.5, 0.65)
  par[names(par) == "theta_diag_B"] <- log(positive_sd)
  expect_lt(abs(obj(par) + sum(.poisson_unique_direct(
    y[idx, ], beta, loading, positive_sd))), 1e-7)
  par[names(par) == "theta_diag_B"] <- -30
  expect_lt(abs(obj(par) + sum(.poisson_unique_direct(
    y[idx, ], beta, loading, rep(0, 3L)))), 1e-7)
})
