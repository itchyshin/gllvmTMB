# Negative-binomial type 2, log mean and log size. The Julia generator in
# fixtures/gllvmjl-parity uses the same 100 sites and four missing cells.
w66_nb2_data <- function() {
  x <- utils::read.csv(testthat::test_path(
    "fixtures", "gllvmjl-parity", "data-offset-nbinom2.csv"))
  x$site <- factor(x$site)
  x$trait <- factor(x$trait)
  x$y[c(7, 83, 211, 410)] <- NA
  x
}

w66_nb2_panel <- function(x) {
  list(n_sites = nlevels(x$site), n_traits = nlevels(x$trait),
       y = x$y, offset_vec = x$off, X_fix = stats::model.matrix(~ 0 + trait, x),
       site_id = as.integer(x$site) - 1L, trait_id = as.integer(x$trait) - 1L,
       is_y_observed = as.integer(!is.na(x$y)))
}

w66_nb2_theta <- c(.4, .2, -.3, .7, .1, .9, -.6, .8, .5, -.4, log(2.5), log(4))
w66_nb2_groups <- c(8, 3, 8, 3, 3)

test_that("masking and dispersion groups act on the likelihood and its derivatives", {
  dat <- w66_nb2_panel(w66_nb2_data())
  eval <- .aghq_nb2_problem(dat, w66_nb2_groups)
  theta <- w66_nb2_theta
  ref <- eval(theta, 5)
  # The chain rule adds the per-trait scores in sorted group order.
  idx <- c(1:10, 12, 11, 12, 11, 11)
  split <- .aghq_nb2_problem(dat)(theta[idx], 5)
  expect_equal(ref$objective, split$objective, tolerance = 1e-12)
  expect_equal(ref$gradient, drop(rowsum(split$gradient, idx)), ignore_attr = TRUE,
               tolerance = 1e-11)

  dat$y[dat$is_y_observed == 0] <- -1e8
  dat$offset_vec[dat$is_y_observed == 0] <- Inf
  dat$n_sites <- dat$n_sites + 1L
  perm <- rev(seq_along(dat$y))
  dat$X_fix <- dat$X_fix[perm, ]
  for (nm in c("site_id", "trait_id", "offset_vec", "is_y_observed", "y"))
    dat[[nm]] <- dat[[nm]][perm]
  alt <- .aghq_nb2_problem(dat, w66_nb2_groups)(theta, 5)
  expect_equal(alt$objective, ref$objective, tolerance = 1e-12)
  expect_equal(alt$gradient, ref$gradient, tolerance = 1e-11)
})

test_that("a one-node rule still differentiates its normalising scale", {
  dat <- w66_nb2_panel(w66_nb2_data()[1:15, ])
  eval <- .aghq_nb2_problem(dat, w66_nb2_groups)
  theta <- w66_nb2_theta
  for (k in c(1L, 3L, 15L)) {
    out <- eval(theta, k)
    numerical <- apply(diag(length(theta)) * 1e-5, 2, function(d) {
      (eval(theta + d, k)$objective - eval(theta - d, k)$objective) / 2e-5
    })
    expect_lt(max(abs(out$gradient - numerical)), 2e-8)
    if (k == 1L) expect_gt(max(abs(out$gradient - out$frozen_gradient)), .1)
  }
})

test_that("grouped scores and curvature agree with GLLVModels.jl at identical parameters", {
  # gen-w66-aghq-nb2-information.jl, b4dcbe167. ForwardDiff differentiates
  # a frozen cache. The five-point reference re-adapts at every perturbation.
  problem <- .aghq_nb2_problem(w66_nb2_panel(w66_nb2_data()), w66_nb2_groups)
  theta <- w66_nb2_theta
  fixed <- c(-23.94490358196, -5.25337128980, 8.50381527927, 27.51136062480,
             -1.84537775864, -19.82166631106, -7.21848622073, -15.80704863960,
             24.20970632693, 12.17076076066, 19.65546823814, 9.15736757509)
  moving <- c(-23.91789265379, -5.25503129675, 8.53917656803, 27.51423982119,
              -1.84537619390, -19.46619495821, -7.36723944731, -15.61986612378,
              24.34813940463, 12.08127628795, 19.71029843588, 9.25192256877)
  coarse <- problem(theta, 3L)
  fine <- problem(theta, 25L)
  expect_lt(abs(coarse$objective - 952.6353669163336), 1e-9)
  expect_lt(abs(fine$objective - 952.5740945661103), 1e-9)
  expect_lt(max(abs(coarse$frozen_gradient - fixed)), 1e-8)
  expect_lt(max(abs(coarse$gradient - moving)), 1e-8)
  expect_gt(max(abs(coarse$gradient - coarse$frozen_gradient)), .35)
  expect_lt(max(abs(fine$gradient - fine$frozen_gradient)), 1e-8)
  direction <- seq_len(12L) / 12
  for (k in c(3L, 25L)) {
    H <- .aghq_nb2_curvature(problem, theta, k)
    ref <- if (k == 3L) 250.248001025947 else 249.273735275798
    expect_lt(abs(sum(direction * (H$information %*% direction)) - ref), 2e-6)
    expect_lt(H$asymmetry, 1e-6)
  }
})

test_that("direct integration verifies the marginal objective, slope and curvature", {
  dat <- w66_nb2_panel(w66_nb2_data()[1:15, ])
  problem <- .aghq_nb2_problem(dat, w66_nb2_groups)
  theta <- w66_nb2_theta
  direction <- seq_len(12L) / 12
  exact <- function(step) {
    t <- theta + step * direction
    value <- vapply(0:2, function(i) {
      rows <- which(dat$site_id == i & dat$is_y_observed == 1)
      j <- dat$trait_id[rows] + 1L
      size <- exp(t[10 + c(2, 1, 2, 1, 1)[j]])
      joint <- function(z) {
        vapply(z, function(v) {
          mu <- exp(t[j] + dat$offset_vec[rows] + v * t[5 + j])
          stats::dnorm(v) * prod(stats::dnbinom(dat$y[rows], size, mu = mu))
        }, numeric(1))
      }
      stats::integrate(joint, -12, 12, abs.tol = 1e-25, rel.tol = 1e-10)$value
    }, numeric(1))
    -sum(log(value))
  }
  h <- 1e-4
  ref <- vapply(c(-h, 0, h), exact, numeric(1))
  result <- problem(theta, 25L)
  H <- .aghq_nb2_curvature(problem, theta, 25L)$information
  expect_lt(abs(result$objective - ref[2]), 1e-10)
  expect_lt(abs(sum(direction * result$gradient) - (ref[3] - ref[1]) / (2 * h)), 1e-7)
  expect_lt(abs(sum(direction * (H %*% direction)) - diff(ref, differences = 2) / h^2), 5e-6)
})

test_that("Poisson-limit size scores and extreme log means remain informative", {
  dat <- list(n_sites = 1, n_traits = 1, site_id = 0, trait_id = 0,
              is_y_observed = 1, y = 3, offset_vec = 0, X_fix = matrix(1))
  for (y in c(0, 1, 3, 10)) {
    dat$y <- y
    problem <- .aghq_nb2_problem(dat)
    r <- 1e12
    mu <- 1.7
    x <- problem(c(log(mu), 0, log(r)), 5)
    expect_lt(abs(x$objective + stats::dpois(y, mu, log = TRUE)), 1e-9)
    expect_equal(x$gradient[1], mu - y, tolerance = 1e-9)
    expect_lt(abs(x$gradient[2]), 1e-12)
    expect_equal(r * x$gradient[3], ((y - mu)^2 - y) / 2, tolerance = 1e-9)
    for (eta in c(-800, 800)) {
      tail <- problem(c(eta, 0, log(2)), 3)
      expect_true(all(is.finite(c(tail$objective, tail$gradient))))
      expect_equal(tail$gradient[1], if (eta > 0) 2 else -y, tolerance = 1e-12)
    }
  }
})

w66_nb2_stack <- function() {
  x <- w66_nb2_data()
  second <- utils::read.csv(testthat::test_path(
    "fixtures", "gllvmjl-parity", "data-nbinom2.csv"))
  second$site <- factor(second$site + 100L)
  second$off <- 0
  rbind(x, second)
}

test_that("a dispersion restart recovers the interior Julia solution without changing the fit", {
  x <- w66_nb2_stack()
  # Start at the observed flat solution so this regression does not depend
  # on which Laplace start a platform happens to choose.
  control <- gllvmTMBcontrol(aghq = 25L, loading_ridge = Inf, se = FALSE,
                             aghq_multistart = FALSE)
  control$aghq_start_par <- stats::setNames(c(
    .75414638056, .24506114251, -.80026995256, .62530935486, .10559658062,
    .75214613960, -.69344236839, 1.17142060275, .19936474058, -.51366386741,
    .39497381465, .67612076474, 17.62371530998, .06370192254, .53092168403),
    rep(c("b_fix", "theta_rr_B", "log_phi_nbinom2"), each = 5))
  fit <- withCallingHandlers(gllvmTMB(
    y ~ 0 + trait + offset(off) + latent(0 + trait | site, d = 1, unique = FALSE),
    data = x, family = nbinom2(), unit = "site", control = control,
    missing = miss_control(response = "include")), warning = function(w) {
      # The no-movement warning fires only once per session. Check the
      # actual parameters below regardless of whether it was already shown.
      if (grepl("AGHQ ran but did not move", conditionMessage(w), fixed = TRUE))
        invokeRestart("muffleWarning")
    })
  par <- fit$opt$par
  expect_equal(par, control$aghq_start_par, tolerance = 1e-7)
  expect_true(fit$aghq$converged)
  bad <- .aghq_nb2_information(fit)
  expect_identical(bad$status, "weak_curvature")
  expect_null(bad$se)
  expect_null(bad$vcov)
  expect_gt(bad$size[3], 1e6)
  expect_lt(abs(bad$objective - 1780.98959817225), 1e-6)
  expect_lt(max(abs(bad$original$frozen_gradient - fit$tmb_obj$gr(par))), 1e-6)
  expect_lt(max(abs(bad$original$frozen_information - fit$tmb_obj$he(par))), 1e-5)

  # No external pointer from the live TMB tape may be required after reload.
  saved <- unserialize(serialize(fit, NULL))
  good <- .aghq_nb2_information(saved, restart = TRUE)
  expect_identical(saved$opt$par, par)
  expect_identical(good$original$parameters, par)
  expect_true(good$restarted)
  expect_identical(good$status, "ok")
  expect_identical(good$target, "likelihood")
  expect_false(good$calibrated)
  expect_lt(good$relative_change, 1e-6)
  expect_gt(good$original$objective - good$objective, .25)
  # Independent restart from size = 1 in Julia's native outer optimiser.
  expect_lt(abs(good$objective - 1780.72998034597), 1e-8)
  expect_lt(max(abs(good$parameters[1:5] - c(
    .739600614, .235156276, -.720163675, .620569474, .108889105))), 5e-6)
  expect_lt(max(abs(good$Sigma[, 1] - c(
    .591196767, -.543732303, .844729786, .169132890, -.390896241))), 5e-6)
  expect_lt(max(abs(good$size - c(
    1.561380378, 2.052494567, 5.619458867, 1.078705257, 1.674549365))), 5e-5)
  # At 25 nodes the frozen Julia Hessian and the re-adapted R information
  # should agree. The three-node check above shows why this needs testing.
  se <- c(.110520052, .109446416, .176878461, .087807781, .101472750,
          .125741830, .111290984, .155748780, .114095807, .103834069,
          .249969873, .358666795, 1.448243494, .171569004, .308947063)
  expect_lt(max(abs(good$se - se)), 2e-5)
  expect_equal(good$size_se, good$size * good$se[11:15])
  expect_equal(unname(good$vcov %*% good$information), diag(15), tolerance = 1e-9)
})

test_that("large counts near their means retain the log-size derivative", {
  dat <- list(n_sites = 1, n_traits = 1, site_id = 0, trait_id = 0,
              is_y_observed = 1, y = 1e12, offset_vec = 0, X_fix = matrix(1))
  # The observation pins z to -0.1. In the limit the marginal density is
  # phi(-0.1) / y and is locally insensitive to the size.
  x <- .aghq_nb2_problem(dat)(c(log(dat$y) + .1, 1, log(dat$y)), 5)
  expect_lt(abs(x$objective - log(dat$y) + stats::dnorm(-.1, log = TRUE)), 1e-7)
  expect_lt(max(abs(x$gradient - c(.1, .99, 0))), 1e-7)
})

test_that("nonstationarity, low node order and failure withhold uncertainty", {
  # Numeric fields only, no TMB callbacks. Start near the interior solution.
  dat <- w66_nb2_panel(w66_nb2_stack())
  dat$family_id_vec <- rep(5L, length(dat$y))
  dat$link_id_vec <- rep(0L, length(dat$y))
  dat$weights_i <- rep(1, length(dat$y))
  par <- stats::setNames(c(
    .73960071, .23515614, -.72016357, .62056951, .10888906,
    .76889316, -.70716235, 1.09863076, .21996924, -.50838825,
    .44557032, .71905637, 1.72623759, .07576140, .51554443),
    rep(c("b_fix", "theta_rr_B", "log_phi_nbinom2"), each = 5))
  problem <- .aghq_nb2_problem(dat)
  fit <- structure(list(
    d_B = 1L, tmb_data = dat, opt = list(par = par, objective = problem(par, 25)$objective),
    aghq = list(used = TRUE, route = "template", blocks = "z_B", k = 25L,
                ridge_tau = Inf, converged = FALSE, grad_tol = 1e-4, grad_tol_rel = 1e-6)),
    class = "gllvmTMB_multi")
  failed <- .aghq_nb2_information(fit)
  expect_identical(failed$status, "fit_not_converged")
  expect_null(failed$se)
  fit$aghq$converged <- TRUE
  fit$aghq$ridge_tau <- 2
  ridge <- .aghq_nb2_information(fit)
  expect_identical(ridge$target, "local_posterior")
  expect_identical(ridge$status, "nonstationary")
  expect_null(ridge$vcov)
  expect_equal(ridge$objective - failed$objective, sum(par[6:10]^2) / 8)
  expect_equal(unname(ridge$gradient - failed$gradient),
               c(rep(0, 5), unname(par[6:10]) / 4, rep(0, 5)))
  expect_equal(unname(ridge$information - failed$information),
               diag(rep(c(0, .25, 0), each = 5)), tolerance = 1e-8)
  fit$aghq$k <- 3L
  fit$opt$objective <- problem(par, 3)$objective
  low <- .aghq_nb2_information(fit, restart = TRUE)
  expect_identical(low$status, "unstable_quadrature")
  expect_null(low$size_se)
  expect_null(low$se)
  expect_null(low$vcov)

  fit$opt$objective <- fit$opt$objective + .1
  expect_error(.aghq_nb2_information(fit), "reconstructed objective")
  fit$tmb_data$weights_i[1] <- 2
  expect_error(.aghq_nb2_information(fit), "unit weights")
  fit$d_B <- 2
  expect_error(.aghq_nb2_information(fit), "single-axis")
  expect_error(.aghq_nb2_information(fit, 1), "Use restart")
})

test_that("malformed NB2 data and quadrature inputs give next steps", {
  dat <- w66_nb2_panel(w66_nb2_data()[1:10, ])
  for (group in list(1:4, c(1:4, NA), rep(.25, 5), matrix(1:5))) {
    expect_error(.aghq_nb2_problem(dat, group), "Supply the original")
  }
  problem <- .aghq_nb2_problem(dat, w66_nb2_groups)
  for (k in list(0, 2.5, NA, 41, c(1, 2))) {
    expect_error(problem(w66_nb2_theta, k), "Supply finite")
  }
  expect_error(problem(w66_nb2_theta[-1], 5), "Supply finite")
  expect_error(problem(w66_nb2_theta, 5, list()), "positive curvature")
  expect_error(problem(replace(w66_nb2_theta, 11, 900), 5), "Check the counts")
  for (nm in c("site_id", "trait_id", "offset_vec", "y", "is_y_observed")) {
    broken <- dat
    broken[[nm]][1] <- NA
    expect_error(.aghq_nb2_problem(broken), "Supply the original")
  }
})
