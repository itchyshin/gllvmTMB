# Complete rank-one panel, in zero-based TMB order. The two sites have
# different offsets, and the first response is sometimes absent.
w64_panel <- function() {
  id <- rep(0:2, each = 2L)
  d <- list(n_sites = 2L, n_traits = 3L, site_id = rep(0:1, 3L),
            trait_id = id, y = c(0, 3, 4, 0, 1, 2),
            X_fix = diag(3)[id + 1L, ], offset_vec = c(.1, -.2, 0, .25, -.3, .2))
  par <- c(.2, -.1, .45, .65, -.45, .55, log(c(.35, .5, .4)))
  names(par) <- rep(c("b_fix", "theta_rr_B", "theta_diag_B"), each = 3L)
  structure(list(tmb_data = d, opt = list(par = par, convergence = 0L),
                 aghq = list(used = TRUE, nested_poisson = TRUE,
                             converged = TRUE, k = 25L, ridge_tau = Inf)),
            class = "gllvmTMB_multi")
}

test_that("a finite high-offset Poisson likelihood survives the inner mode solve", {
  d <- list(n_sites = 1L, n_traits = 1L, site_id = 0L, trait_id = 0L,
            y = 0, X_fix = matrix(1), offset_vec = 100)
  par <- c(b_fix = 0, theta_rr_B = 0, theta_diag_B = 0)
  objective <- .aghq_poisson_unique_objective(d, par, .aghq_grid(1, 15))
  # Independently integrate after shifting the log kernel near its peak.
  kernel <- function(u) dnorm(u, log = TRUE) - exp(100 + u)
  peak <- kernel(-95.44)
  integral <- function(f) {
    integrate(function(u) exp(kernel(u) - peak) * f(u), -110, -85,
              rel.tol = 1e-12)$value
  }
  mass <- integral(function(u) 1)
  expect_lt(abs(objective(par) + peak + log(mass)), 1e-8)
  fit <- w64_panel()
  fit$tmb_data <- d
  fit$opt$par <- par
  out <- .aghq_poisson_conditional(fit)
  rate <- function(u) exp(100 + u)
  m <- integral(rate) / mass
  v <- integral(function(u) (rate(u) - m)^2) / mass
  expect_identical(dim(out$rate_mean), c(1L, 1L))
  expect_identical(dim(out$count_cov), c(1L, 1L, 1L))
  expect_lt(abs(out$rate_mean[1] - m), 1e-8)
  expect_lt(abs(out$count_cov[1] - (v + m)), 1e-8)
})

test_that("holding out a whole site recovers the joint Poisson-lognormal prior", {
  fit <- w64_panel()
  result <- .aghq_poisson_conditional(fit, holdout = fit$tmb_data$site_id == 1L)
  a <- c(0, .15, .65)
  S <- tcrossprod(c(.65, -.45, .55)) + diag(c(.35, .5, .4)^2)
  m <- exp(a + diag(S) / 2)
  V <- tcrossprod(m) * expm1(S)
  expect_equal(result$log_lik[2], 0, tolerance = 1e-12)
  expect_equal(result$score_mean[2], 0, tolerance = 1e-12)
  expect_equal(result$score_var[2], 1, tolerance = 1e-12)
  expect_equal(result$link_mean[2, ], a, tolerance = 1e-11)
  expect_equal(result$link_cov[, , 2], S, tolerance = 1e-11)
  expect_equal(result$rate_mean[2, ], m, tolerance = 1e-11)
  expect_equal(result$rate_cov[, , 2], V, tolerance = 1e-10)
  expect_equal(result$count_cov[, , 2], V + diag(m), tolerance = 1e-10)
  # With nothing to condition on, even a coarse rule must give the exact
  # prior. Otherwise the exponential link can badly understate variation.
  prior <- .aghq_poisson_conditional(fit, fit$tmb_data$site_id == 1L, k = 3L)
  expect_equal(prior$rate_mean[2, ], m, tolerance = 1e-12)
  expect_equal(prior$count_cov[, , 2], V + diag(m), tolerance = 1e-12)
})

test_that("three-axis Julia likelihood ratios recover nested R moments", {
  # gen-w64-aghq-poisson-conditional.jl, GLLVModels.jl b4dcbe16, k = 25.
  # Site 1 conditions on all counts. Site 2 conditions on just the middle
  # trait, so the two held-out counts share uncertainty in its score.
  fit <- w64_panel()
  held <- c(FALSE, TRUE, FALSE, FALSE, FALSE, TRUE)
  result <- .aghq_poisson_conditional(fit, held)
  check <- function(actual, expected) {
    expect_identical(dim(actual), dim(expected))
    expect_length(actual, length(expected))
    expect_lt(max(abs(actual - expected)), 1e-9)
  }
  check(result$log_lik, c(-5.4473760857876, -1.11520627287499))
  check(result$score_mean, c(-1.06217489160463, .406739027369088))
  check(result$score_var, c(.565264289190195, .874157049009473))
  check(result$link_mean, rbind(
    c(-.478935358733584, .777248241425359, -.397478474037611),
    c(.264380367789907, -.258998688632250, .873706465052998)))
  check(result$rate_mean, rbind(
    c(.722625952576100, 2.40292183918691, .770514272844139),
    c(1.66786620597732, .903864505264640, 2.96441745860804)))
  sym <- function(xx, xy, xz, yy, yz, zz) {
    rbind(c(xx, xy, xz), c(xy, yy, yz), c(xz, yz, zz))
  }
  check(result$link_cov[, , 1], sym(
    .315619974945711, -.096336894064976, .166520769034778,
    .204735497922164, -.079051754863575, .279460047995192))
  check(result$link_cov[, , 2], sym(
    .491831353206502, -.210247648977580, .312511145020887,
    .325254909956770, -.177901856827183, .424432507325366))
  check(result$rate_cov[, , 1], sym(
    .177629994439693, -.151656706930486, .091565048846312,
    1.19103448085546, -.133626189085586, .177453527350364))
  check(result$rate_cov[, , 2], sym(
    1.80100628036352, -.281876428444942, 1.85299534393852,
    .282417833706480, -.428793266876437, 4.70679738515258))
  for (i in 1:2) {
    check(result$count_cov[, , i], result$rate_cov[, , i] + diag(result$rate_mean[i, ]))
    for (field in c("link_cov", "rate_cov", "count_cov")) {
      expect_gt(min(eigen(result[[field]][, , i], symmetric = TRUE)$values), 0)
    }
  }
  # The omitted values contribute to neither adaptation nor likelihood.
  fit$tmb_data$y[held] <- c(123456, 999999)
  expect_identical(.aghq_poisson_conditional(fit, held), result)
})

test_that("conditional uncertainty respects observation order, offsets and axis signs", {
  fit <- w64_panel()
  held <- c(FALSE, TRUE, FALSE, FALSE, FALSE, TRUE)
  reference <- .aghq_poisson_conditional(fit, held)
  reordered <- fit
  perm <- c(4, 2, 1, 5, 6, 3)
  for (field in c("site_id", "trait_id", "offset_vec", "y")) {
    reordered$tmb_data[[field]] <- fit$tmb_data[[field]][perm]
  }
  reordered$tmb_data$X_fix <- fit$tmb_data$X_fix[perm, , drop = FALSE]
  expect_equal(.aghq_poisson_conditional(reordered, held[perm]), reference,
               tolerance = 1e-12)
  flipped <- fit
  flipped$opt$par[4:6] <- -flipped$opt$par[4:6]
  answer <- .aghq_poisson_conditional(flipped, held)
  answer$score_mean <- -answer$score_mean
  expect_equal(answer, reference, tolerance = 1e-10)
  # The ridge changes the fitted point only. It does not penalize scores.
  fit$aghq$ridge_tau <- .4
  expect_identical(.aghq_poisson_conditional(fit, held), reference)
  fit$tmb_data$offset_vec <- .3
  scalar <- .aghq_poisson_conditional(fit)
  fit$tmb_data$offset_vec <- rep(.3, 6)
  expect_identical(.aghq_poisson_conditional(fit), scalar)
  fit$tmb_data$X_fix <- cbind(fit$tmb_data$X_fix, 1)
  fit$tmb_data$offset_vec <- 0
  fit$opt$par <- append(fit$opt$par, c(b_fix = .3), after = 3L)
  expect_equal(.aghq_poisson_conditional(fit), scalar, tolerance = 1e-12)
})

test_that("conditional moments match direct integration at singular and zero Psi", {
  fit <- w64_panel()
  # One shared axis and no unique effects. Include a deterministic rate.
  fit$opt$par[7:9] <- -Inf
  fit$opt$par[6] <- 0
  result <- .aghq_poisson_conditional(fit)
  base <- c(.3, -.1, .15)
  lambda <- c(.65, -.45, 0)
  rate <- function(z) exp(base + lambda * z)
  density <- function(z) dnorm(z) * prod(dpois(c(0, 4, 1), rate(z)))
  integrate_z <- function(f) {
    integrate(function(z) vapply(z, f, numeric(1)), -12, 12,
              rel.tol = 1e-12, abs.tol = 0)$value
  }
  mass <- integrate_z(density)
  average <- function(f) integrate_z(function(z) f(z) * density(z)) / mass
  m <- average(function(z) z)
  v <- average(function(z) (z - m)^2)
  expect_lt(abs(result$log_lik[1] - log(mass)), 1e-10)
  expect_lt(abs(result$score_mean[1] - m), 1e-10)
  expect_lt(abs(result$score_var[1] - v), 1e-10)
  expect_equal(result$link_cov[, , 1], tcrossprod(lambda) * v, tolerance = 1e-10)
  expect_equal(result$rate_cov[3, , 1], numeric(3), tolerance = 1e-14)
  expect_equal(result$count_cov[3, 3, 1], exp(.15), tolerance = 1e-12)
  for (j in 1:3) {
    expect_lt(abs(result$rate_mean[1, j] - average(function(z) rate(z)[j])), 1e-10)
  }
  mixed <- average(function(z) prod(rate(z)[1:2])) - prod(result$rate_mean[1, 1:2])
  expect_lt(abs(result$rate_cov[1, 2, 1] - mixed), 1e-10)
})

test_that("ill-defined uncertainty fails with guidance instead of a point mass", {
  fit <- w64_panel()
  run <- .aghq_poisson_conditional
  expect_error(run(list()), "Refit a complete")
  for (bad in list(NULL, NA_integer_, 1L, FALSE, "0")) {
    trial <- fit
    trial$opt$convergence <- bad
    expect_error(run(trial), "Refit a complete")
  }
  for (flag in c("used", "nested_poisson", "converged")) {
    trial <- fit
    trial$aghq[[flag]] <- FALSE
    expect_error(run(trial), "Refit a complete")
  }
  trial <- fit
  trial$aghq$nested_general <- TRUE
  expect_error(run(trial), "Refit a complete")
  trial <- fit
  trial$aghq$k <- NULL
  trial$aghq$k_requested <- 7L
  expect_error(run(trial), "Supply an explicit")
  expect_error(run(fit, k = 1), "higher quadrature order")
  expect_error(run(fit, k = 2.1), "Supply an explicit")
  expect_error(run(fit, k = 512L), "smaller node count")
  for (bad in list(TRUE, rep(0, 6), matrix(TRUE, 2, 3), rep(NA, 6), logical())) {
    expect_error(run(fit, bad), "Supply one TRUE or FALSE")
  }
  trial <- fit
  trial$opt$par <- c(trial$opt$par, theta_extra = 0)
  expect_error(run(trial), "Use a model")
  trial <- fit
  trial$opt$par[1L] <- Inf
  expect_error(run(trial), "Check the fitted parameters")
  trial <- fit
  trial$tmb_data$offset_vec[1L] <- 800
  expect_error(run(trial, c(TRUE, rep(FALSE, 5))), "Check the fitted parameters")
  trial <- fit
  trial$tmb_data$trait_id[1L] <- 1L
  expect_error(run(trial), "Remove duplicate")
})

test_that("a deterministic high rate has exactly zero conditional variance", {
  fit <- w64_panel()
  fit$opt$par[4:6] <- 0
  fit$opt$par[7:9] <- -Inf
  fit$tmb_data$offset_vec[1L] <- 16
  out <- .aghq_poisson_conditional(fit)
  expect_equal(out$rate_mean[1, 1], exp(16.2), tolerance = 1e-13)
  expect_equal(out$rate_cov, array(0, c(3, 3, 2)), tolerance = 1e-20)
  expect_equal(out$link_cov, array(0, c(3, 3, 2)), tolerance = 1e-20)
  # Squaring this finite rate overflows, but its variance is exactly zero.
  fit$tmb_data$offset_vec[1L] <- 400
  held <- .aghq_poisson_conditional(fit, c(TRUE, rep(FALSE, 5)))
  expect_equal(held$rate_cov[1, 1, 1], 0)
  expect_equal(held$count_cov[1, 1, 1], exp(400.2), tolerance = 1e-13)
})

test_that("a fitted nested model retains its objective and public mode predictions", {
  skip_on_cran()
  set.seed(64)
  wide <- data.frame(
    site = factor(seq_len(18)),
    a = c(0, 1, 3, 0, 3, 1, 1, 0, 4, 2, 5, 4, 0, 3, 2, 6, 3, 0),
    b = c(3, 2, 2, 4, 1, 5, 1, 0, 0, 0, 2, 1, 5, 2, 2, 0, 1, 4),
    c = c(0, 3, 2, 0, 1, 2, 0, 1, 4, 2, 2, 0, 1, 2, 1, 4, 5, 1))
  fit <- gllvmTMB(
    traits(a, b, c) ~ 1 + latent(1 | site, d = 1, unique = TRUE),
    data = wide, family = poisson(), unit = "site",
    control = gllvmTMBcontrol(aghq = 7L, aghq_ridge = 2, se = FALSE,
                              aghq_multistart = FALSE, n_init = 1L))
  expect_true(fit$aghq$nested_poisson)
  expect_true(fit$aghq$penalised)
  par <- fit$opt$par
  prediction <- predict(fit)$est
  state <- fit$tmb_obj$env$last.par.best
  result <- .aghq_poisson_conditional(fit)
  expect_equal(sum(result$log_lik), -fit$opt$objective, tolerance = 1e-11)
  expect_true(all(result$score_var > 0 & result$score_var < 1))
  expect_true(all(result$rate_mean > 0))
  expect_identical(dim(result$rate_mean), c(nrow(wide), 3L))
  expect_identical(fit$opt$par, par)
  expect_identical(fit$tmb_obj$env$last.par.best, state)
  expect_identical(predict(fit)$est, prediction)
  expect_error(confint(fit), "unavailable for nested Poisson AGHQ")
})
