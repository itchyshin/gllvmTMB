lv_guard_fit <- function() {
  structure(list(
    report = list(B_lv_unit = matrix(c(1, 2), 2, dimnames = list(c('a', 'b'), 'x'))),
    data = data.frame(y = 1:4), REML = FALSE
  ), class = 'gllvmTMB_multi')
}

pair_guard_args <- function() {
  mu <- matrix(1:4, 2, dimnames = list(c('u', 'v'), c('a', 'b')))
  tier <- list(kernel = diag(2), Lambda = matrix(c(.2, .4), 2,
    dimnames = list(colnames(mu), NULL)), psi = c(a = .1, b = .2))
  list(tiers = list(first = tier, second = tier), mean = mu,
       observed_unit_id = c(2L, 1L), observed_trait_id = c(1L, 2L), seed = 17L)
}

pair_guard_fit <- function() {
  K <- diag(2)
  dimnames(K) <- list(c('u', 'v'), c('u', 'v'))
  raw <- array(0, c(2, 2, 2))
  raw[1, , ] <- raw[2, , ] <- K
  dat <- data.frame(unit = factor(c('u', 'v', 'u', 'v')),
                    trait = factor(c('a', 'a', 'b', 'b')))
  td <- list(use_exact_pair_marginal = 1L, n_kernel_tiers = 2L,
    exact_sigma_eps = 0, exact_has_known_V = 0L, n_kernel_levels = 2L,
    n_traits = 2L, K_kernel_raw = raw, y = 1:4, X_fix = matrix(1, 4, 1),
    family_id_vec = integer(4), link_id_vec = integer(4),
    exact_unit_id = c(0L, 1L, 0L, 1L), exact_trait_id = c(0L, 0L, 1L, 1L),
    exact_eta_index = 0:3, is_y_observed = rep(1L, 4), exact_y = 1:4)
  structure(list(estimator = 'ML', data = dat, tmb_data = td,
    kernel_levels = data.frame(name = c('first', 'second'), index = 1:2),
    kernel_matrices = list(first = K, second = K),
    trait_col = 'trait', species_col = 'unit',
    report = list(eta = 1:4, Lambda_kernel = array(.2, c(2, 1, 2),
      dimnames = list(c('a', 'b'), NULL, c('first', 'second')))),
    opt = list(par = stats::setNames(rep(.1, 4), paste0('psi_kernel_variance', 1:4)))),
    class = 'gllvmTMB_multi')
}

testthat::test_that('latent bootstrap validates fit and scalar controls before simulation', {
  boot <- gllvmTMB:::bootstrap_ci_lv_effects
  testthat::expect_error(boot(list()), 'gllvmTMB|fit|model')
  testthat::expect_error(boot(structure(1, class = 'gllvmTMB_multi')), 'report')
  testthat::local_mocked_bindings(
    .temporal_assert_no_iid_inference = function(...) NULL,
    .gllvmTMB_mspl_assert_inference = function(...) NULL,
    .package = 'gllvmTMB')
  fit <- lv_guard_fit()
  bad <- fit
  bad$report <- list()
  testthat::expect_error(boot(bad), 'predictor-informed')
  for (arg in c('n_boot', 'n_cores')) {
    for (x in list(0, -1, 1.5, NA_real_, Inf, 2^31, 1:2, '2', matrix(1))) {
      testthat::expect_error(do.call(boot, c(list(fit), stats::setNames(list(x), arg))), arg)
    }
  }
  for (x in list(0, 1, -.1, Inf, NA_real_, c(.2, .3), 'x', matrix(.9))) {
    testthat::expect_error(boot(fit, conf = x), 'conf')
  }
  for (x in list(NA_real_, Inf, 2^31, -2^31, 1.5, 1:2, '2', matrix(1))) {
    testthat::expect_error(boot(fit, seed = x), 'seed')
  }
  for (x in list(1, NA, c(TRUE, FALSE), matrix(TRUE))) {
    testthat::expect_error(boot(fit, progress = x), 'progress')
  }
  for (x in list(matrix(Inf), matrix('a'), matrix(numeric(), 0, 1))) {
    bad <- fit
    bad$report$B_lv_unit <- x
    testthat::expect_error(boot(bad), 'latent effects')
  }
})

testthat::test_that('latent bootstrap checks simulated shape and uses finite draws by cell', {
  fit <- lv_guard_fit()
  boot <- gllvmTMB:::bootstrap_ci_lv_effects
  sim <- NULL
  testthat::local_mocked_bindings(
    .temporal_assert_no_iid_inference = function(...) NULL,
    .gllvmTMB_mspl_assert_inference = function(...) NULL,
    .bootstrap_response_setup = function(fit) list(formula = y ~ 1),
    .bootstrap_response_data = function(response, y) data.frame(y = y),
    .bootstrap_refit_control = function(...) list(),
    .bootstrap_lv_simulate = function(fit, n_boot) sim,
    gllvmTMB = function(data, ...) {
      b <- data$y[1]
      ans <- fit
      ans$opt <- list(convergence = if (b == 4) 1L else 0L)
      ans$report$B_lv_unit <- switch(as.character(b),
        '1' = matrix(c(1, 4), 2), '2' = matrix(c(3, Inf), 2),
        '3' = matrix(c(5, NA_real_), 2), '5' = matrix('bad', 2, 1),
        '6' = matrix(1, 1, 1), matrix(0, 2, 1))
      ans
    }, .package = 'gllvmTMB')
  for (x in list(1:8, matrix(1, 3, 2), matrix(1, 4, 1), matrix('x', 4, 2),
                 matrix(numeric(), 0, 2))) {
    sim <- x
    testthat::expect_error(boot(fit, n_boot = 2), 'n x n_boot')
  }
  sim <- matrix(NA_real_, 4, 2)
  testthat::expect_error(boot(fit, n_boot = 2), 'finite observations')
  ## One bad simulated value costs at most its own replicate, not the run.
  for (x in list(Inf, NaN, NA_real_)) {
    sim <- cbind(rep(1, 4), c(3, 3, 3, x), rep(5, 4))
    testthat::expect_identical(boot(fit, n_boot = 3L)$n_boot[1L], 2L)
  }
  sim <- matrix(rep(1:6, each = 4), 4)
  out <- boot(fit, n_boot = 6L, seed = 19L, conf = .8)
  testthat::expect_s3_class(out, 'data.frame')
  testthat::expect_identical(out$n_boot, c(3L, 1L))
  testthat::expect_equal(out$lower, c(1.4, NA_real_))
  testthat::expect_equal(out$upper, c(4.6, NA_real_))
  testthat::expect_identical(out$trait, c('a', 'b'))
  testthat::expect_equal(out$estimate, c(1, 2))
  sim <- matrix(4, 4, 1)
  out <- boot(fit, n_boot = 1L)
  testthat::expect_true(all(out$n_boot == 0L))
  testthat::expect_true(all(is.na(out$lower)))
})

testthat::test_that('exact paired draws validate coordinates, means, kernels and loadings', {
  draw <- gllvmTMB:::.gllvmTMB_simulate_exact_pair_gaussian
  args <- pair_guard_args()
  run <- function(x) do.call(draw, x)
  set.seed(813)
  rng <- .Random.seed
  out <- run(args)
  testthat::expect_identical(.Random.seed, rng)
  testthat::expect_identical(out, run(args))
  testthat::expect_equal(out$observed, out$response[cbind(c(2, 1), c(1, 2))])
  testthat::expect_identical(dimnames(out$response), dimnames(args$mean))
  for (x in list(NULL, 1:2, NA_real_, Inf, 1.2, 2^31, '2', matrix(1))) {
    a <- args
    a['seed'] <- list(x)
    testthat::expect_error(run(a), 'seed')
  }
  for (x in list(list(), unname(args$tiers), list(a = 1, a = 2), list(a = 1, b = 2))) {
    a <- args
    a$tiers <- x
    testthat::expect_error(run(a), 'tier')
  }
  for (x in list(matrix(NA_real_), matrix('x'), matrix(1, 2, 2),
                 matrix(numeric(), 0, 2), 1:4)) {
    a <- args
    a$mean <- x
    testthat::expect_error(run(a), 'mean')
  }
  for (x in list(c('', 'v'), c(NA_character_, 'v'), c('u', 'u'))) {
    a <- args
    rownames(a$mean) <- x
    testthat::expect_error(run(a), 'unique')
    a <- args
    colnames(a$mean) <- x
    testthat::expect_error(run(a), 'unique')
  }
  for (x in list(0:1, c(1, 3), c(1, NA), c(1, 1.2), 1L, matrix(1:2))) {
    a <- args
    a$observed_unit_id <- x
    testthat::expect_error(run(a), 'cell IDs')
  }
  a <- args
  a$observed_unit_id <- a$observed_trait_id <- c(1, 1)
  testthat::expect_error(run(a), 'unique')
  for (x in list(diag(3), matrix(Inf, 2, 2), matrix(c(1, 0, .2, 1), 2),
                 matrix(1, 2, 2), diag(c(1, -1)), matrix('x', 2, 2))) {
    a <- args
    a$tiers$first$kernel <- x
    testthat::expect_error(run(a), 'kernel')
  }
  for (x in list(matrix(1, 2), matrix(Inf, 2), matrix(1, 1), matrix(numeric(), 2, 0))) {
    a <- args
    a$tiers$first$Lambda <- x
    testthat::expect_error(run(a), 'Lambda')
  }
  for (x in list(-1:0, c(Inf, 1), 1, c(b = 1, a = 2), matrix(1:2))) {
    a <- args
    a$tiers$first$psi <- x
    testthat::expect_error(run(a), 'psi')
  }
})

testthat::test_that('exact adapter rejects inconsistent fitted data before drawing', {
  draw <- gllvmTMB:::.gllvmTMB_simulate_exact_pair_from_fit
  many <- gllvmTMB:::.gllvmTMB_simulate_exact_pair_nsim_from_fit
  fit <- pair_guard_fit()
  out <- draw(fit, 11L)
  testthat::expect_equal(out$long_response, as.vector(out$response))
  testthat::expect_identical(draw(fit, 11), out)
  logical_fit <- fit
  logical_fit$tmb_data$X_fix <- matrix(TRUE, 4, 1)
  testthat::expect_identical(draw(logical_fit, 11L), out)
  testthat::expect_identical(dim(many(fit, 2L, 9L)), c(4L, 2L))
  testthat::expect_identical(many(fit, 1L, 9L), many(fit, 1L, 9L))
  for (x in list(NULL, 1, list(), structure(1, class = 'gllvmTMB_multi'))) {
    testthat::expect_error(draw(x, 1), 'ML')
  }
  testthat::expect_error(draw(fit, 1.5), 'seed')
  testthat::expect_error(many(fit, 1, Inf), 'seed')
  testthat::expect_error(many(list(), 1), 'ML')
  for (x in list(0, 1.5, Inf, 2^31, TRUE, factor('2'), matrix(1), list(1), list(list(1)))) {
    testthat::expect_error(many(fit, x), 'nsim')
  }
  for (field in c('n_traits', 'n_kernel_levels')) {
    for (x in list(0, 1.5, NA_real_, 1:2, 2^31)) {
      f <- fit
      f$tmb_data[[field]] <- x
      testthat::expect_error(draw(f, 1), 'counts')
    }
  }
  changes <- list(exact_sigma_eps = .1, n_kernel_tiers = 2.5, exact_has_known_V = 1L,
    use_exact_pair_marginal = 0L, K_kernel_raw = array('x', c(2, 2, 2)),
    X_fix = matrix('1', 4), family_id_vec = rep(NA_integer_, 4),
    link_id_vec = rep(1L, 4), exact_unit_id = c(.5, 1, 0, 1),
    exact_trait_id = c(1L, 0L, 1L, 1L), exact_eta_index = c(0L, 0L, 2L, 3L),
    exact_y = c(Inf, 2:4), is_y_observed = 1L)
  for (nm in names(changes)) {
    f <- fit
    f$tmb_data[[nm]] <- changes[[nm]]
    testthat::expect_error(draw(f, 1), 'route|array|Gaussian|exact-cell')
  }
  for (x in list(1, list(eta = Inf), list(eta = 1:4, Lambda_kernel = array(0, c(2, 0, 2))),
                 list(eta = 1:4, Lambda_kernel = array('x', c(2, 1, 2))))) {
    f <- fit
    f$report <- x
    testthat::expect_error(draw(f, 1), 'loadings')
  }
  f <- fit
  f$opt <- 1
  testthat::expect_error(draw(f, 1), 'direct-Psi')
  f <- fit
  f$opt$par[1] <- -1
  testthat::expect_error(draw(f, 1), 'nonnegative')
  f <- fit
  colnames(f$kernel_matrices$first) <- c('v', 'u')
  testthat::expect_error(draw(f, 1), 'stored named kernel')
  f <- fit
  f$trait_col <- c('trait', 'unit')
  testthat::expect_error(draw(f, 1), 'trait factor')
  f <- fit
  f$likelihood_weights <- 1
  testthat::expect_error(draw(f, 1), 'Gaussian')
})

testthat::test_that('cross kernels retain PSD boundaries and validate dimensions and names', {
  make <- gllvmTMB::make_cross_kernel
  A <- diag(2)
  W <- diag(2)
  for (x in list(NA_real_, Inf, 1.01, -1.01, '1', c(0, 1), matrix(.5))) {
    testthat::expect_error(make(A, A, W, rho = x), 'rho')
  }
  for (x in list(0, Inf, -1, matrix(.1))) {
    testthat::expect_error(make(A, A, W, eps = x), 'eps')
  }
  for (x in list(1:2, matrix(numeric(), 0, 0), matrix(1, 2, 3),
                 matrix(Inf, 2, 2), diag(c(1, 2)), matrix(c(1, .5, 0, 1), 2),
                 matrix(c(1, 2, 2, 1), 2))) {
    testthat::expect_error(make(x, A, W), 'A_H')
  }
  testthat::expect_error(make(A, A, matrix(1, 2, 3)), 'dimensions')
  for (nm in list(c('a', 'a'), c('', 'b'), c(NA_character_, 'b'))) {
    B <- A
    dimnames(B) <- list(nm, nm)
    testthat::expect_error(make(B, A, W), 'unique')
  }
  B <- A
  dimnames(B) <- list(c('a', 'b'), c('b', 'a'))
  testthat::expect_error(make(B, A, W), 'match')
  colnames(B) <- rownames(B)
  testthat::expect_error(make(B, B, W), 'unique')
  rownames(W) <- c('a', 'missing')
  testthat::expect_error(make(B, A, W), 'row names')
  rownames(W) <- c('b', 'a')
  colnames(W) <- c('P2', 'P1')
  K <- make(B, A, W, rho = .5)
  testthat::expect_equal(unname(K[1:2, 3:4]), .5 * diag(2))
  testthat::expect_identical(rownames(K), c('a', 'b', 'P1', 'P2'))
  for (r in c(-1, 0, 1)) {
    K <- make(A, A, diag(2), r)
    testthat::expect_true(min(eigen(K, symmetric = TRUE)$values) >= -1e-8)
    testthat::expect_equal(gllvmTMB:::.cross_kernel_rho(K), r)
  }
  testthat::expect_equal(diag(make(matrix(1, 2, 2), A, matrix(0, 2, 2))),
                         stats::setNames(rep(1, 4), c('H1', 'H2', 'P1', 'P2')))
})

testthat::test_that('rho profiles handle failed callbacks, scalar metrics and finite CI grids', {
  A <- diag(2)
  refit <- function(K, rho) stats::lm(c(1, 3, 2, 5) ~ c(0, 1, 0, 1))
  profile <- function(rho = c(-.5, 0, .5), fun = refit, ...) {
    gllvmTMB::profile_cross_rho(A, A, A, rho, fun, ...)
  }
  for (x in list(numeric(), NA_real_, Inf, -1.1, 'x', matrix(.5))) {
    testthat::expect_error(profile(x), 'rho')
  }
  testthat::expect_error(profile(fun = 1), 'refit')
  testthat::expect_error(profile(metrics = TRUE), 'metrics')
  testthat::expect_error(profile(keep_fits = matrix(TRUE)), 'keep_fits')
  p <- profile(keep_fits = TRUE, metrics = function(...) list(score = 1))
  testthat::expect_s3_class(p, 'gllvmTMB_cross_rho_profile')
  testthat::expect_length(attr(p, 'fits'), 3L)
  testthat::expect_true(all(p$status == 'ok' & p$score == 1))
  testthat::expect_equal(sum(p$is_best), 1)
  testthat::expect_equal(nrow(profile(metrics = function(...) NULL)), 3L)
  p <- profile(fun = function(K, rho) if (rho == 0) NULL else 1, keep_fits = TRUE)
  testthat::expect_true(all(p$status == 'logLik_error'))
  testthat::expect_length(attr(p, 'fits'), 3L)
  testthat::expect_true(is.na(attr(p, 'best_rho')))
  for (x in list(1, list(x = 1:2), list(x = 1, x = 2), list(is_best = 1),
                 data.frame(x = 1:2), list(rho = 1))) {
    testthat::expect_error(profile(metrics = function(...) x), 'metrics|Metric')
  }
  testthat::expect_true(is.na(gllvmTMB:::.cross_rho_convergence(list(opt = list(convergence = Inf)))))
  testthat::expect_true(is.na(gllvmTMB:::.cross_rho_pd_hessian(list(fit_health = list(pd_hessian = 1:2)))))
  ci <- gllvmTMB::profile_cross_rho_ci
  d <- data.frame(rho = c(-1, 0, 1), delta_deviance = c(8, 0, 8))
  for (x in list(0, 1, NA_real_, Inf, 'x', matrix(.95))) {
    testthat::expect_error(ci(d, x), 'level')
  }
  for (x in list(list(), data.frame(rho = 1), transform(d, rho = 'x'),
                 transform(d, delta_deviance = -1),
                 transform(d, rho = 0), d[1, , drop = FALSE])) {
    testthat::expect_error(ci(x), 'profile|Profile|finite')
  }
  out <- ci(d)
  testthat::expect_equal(out$estimate, 0)
  testthat::expect_equal(out$lower, -stats::qchisq(.95, 1) / 8)
  testthat::expect_equal(out$upper, -out$lower)
  testthat::expect_true(out$lower_bounded && out$upper_bounded)
  testthat::expect_equal(ci(transform(d, rho = 2 * rho))$upper, 2 * out$upper)
  d$delta_deviance[1] <- NA_real_
  testthat::expect_false(ci(d)$lower_bounded)
})