## Derived CI contracts. No fitted DLL, compilation, or random simulation.
## Clone a helper into a private child environment to inject only its external
## dependencies. Package namespace bindings and global S3 methods stay intact.
ci_private <- function(fun, ...) {
  e <- list2env(list(...), parent = environment(fun))
  environment(fun) <- e
  fun
}

ci_mock <- function() {
  structure(list(
    data = data.frame(trait = factor(c('a', 'b'), levels = c('a', 'b'))),
    trait_col = 'trait',
    use = list(rr_B = TRUE, diag_B = TRUE),
    tmb_data = list(family_id_vec = c(0L, 1L)),
    report = list(Lambda_B = matrix(c(2, 1), 2L), sd_B = c(1, 2)),
    sd_report = structure(list(pdHess = TRUE, cov.fixed = diag(c(.04, .09))),
                          class = 'sdreport'),
    tmb_obj = list(
      env = list(last.par.best = c(2, 1), random = integer()),
      report = function(p) list(Lambda_B = matrix(p, 2L), sd_B = c(1, 2))
    )
  ), class = 'gllvmTMB_multi')
}

ci_noop <- function(...) invisible(NULL)

## Match both the primary diagnostic and the actionable guidance from the
## named '>' bullet, independently of cli's Unicode/ASCII arrow rendering.
ci_expect_guard <- function(expr, message, guidance) {
  expect_error(force(expr), paste0('(?s)', message, '.*', guidance), perl = TRUE)
}

ci_wald <- function() {
  ci_private(gllvmTMB:::.communality_wald_ci,
             .confint_require_sdreport = ci_noop,
             .wald_warn_nonpd_hessian = ci_noop,
             .normalise_level = function(x, ...) if (x == 'unit') 'B' else x,
             link_residual_per_trait = function(fit) c(1, 0))
}

ci_prop_point <- function(fit, format) {
  data.frame(trait = c('b', 'a', 'a', 'b'),
             component = c('shared_unit', 'shared_unit', 'unique_unit', 'unique_unit'),
             proportion = c(.2, .8, .2, .8), stringsAsFactors = FALSE)
}

ci_prop_validate <- function(extract = ci_prop_point) {
  ci_private(gllvmTMB:::.proportions_validate_inputs,
             .proportions_components_present = function(fit) {
               unique(as.character(extract(fit, 'long')$component))
             }, extract_proportions = extract)
}

ci_prop_wald <- function() {
  ci_private(gllvmTMB:::.proportions_wald_ci,
             .gllvmTMB_mspl_assert_inference = ci_noop,
             .gllvmTMB_require_unweighted_inference = ci_noop,
             .confint_require_sdreport = ci_noop,
             .wald_warn_nonpd_hessian = ci_noop,
             .proportions_validate_inputs = ci_prop_validate(),
             .variance_share_residual_slots = function(fit) c(0L, 0L),
             .gllvmTMB_sigma_eps_mapped_off = function(fit) FALSE)
}

ci_prop_boot <- function(...) {
  ci_private(gllvmTMB:::.proportions_bootstrap_ci,
             .temporal_assert_no_iid_inference = ci_noop,
             .gllvmTMB_mspl_assert_inference = ci_noop,
             .gllvmTMB_require_unweighted_inference = ci_noop,
             .proportions_validate_inputs = ci_prop_validate(), ...)
}

ci_slope <- function(...) {
  ci_private(gllvmTMB::slope_sd_ci,
             .gllvmTMB_mspl_assert_inference = ci_noop,
             .gllvmTMB_require_unweighted_inference = ci_noop, ...)
}

ci_slope_fit <- function() {
  fit <- ci_mock()
  fit$use <- list(diag_B_slope = TRUE, diag_B_slope_col = 'x')
  fit$opt <- list(par = setNames(log(c(8, 2, 9, 3)), rep('theta_diag_B_slope', 4)))
  fit$sd_report$cov.fixed <- diag(c(1, .04, 1, .09))
  fit
}

test_that('level rejects non-scalars and non-finite values before inference', {
  fit <- ci_mock()
  w <- ci_wald()
  v <- ci_prop_validate()
  s <- ci_slope()
  for (bad in list(NULL, numeric(), NA_real_, NaN, Inf, -Inf, 0, 1, -.1,
                   1.1, c(.5, .9), matrix(.95), '0.95', TRUE)) {
    ci_expect_guard(w(fit, 'B', 1, bad), 'level', 'Supply one finite confidence level')
    ci_expect_guard(v(fit, NULL, NULL, bad), 'level', 'Supply one finite confidence level')
    ci_expect_guard(s(fit, bad), 'level', 'Supply one finite confidence level')
  }
})

test_that('indices cannot be truncated, recycled, or silently omitted', {
  fit <- ci_mock()
  w <- ci_wald()
  v <- ci_prop_validate()
  for (bad in list(numeric(), NA_real_, NaN, Inf, -Inf, 1.2, matrix(1),
                   '1', TRUE, .Machine$integer.max + 1)) {
    ci_expect_guard(w(fit, 'B', bad), 'trait_idx', 'Supply one finite')
    ci_expect_guard(v(fit, NULL, bad, .95), 'trait_idx', 'Supply a non-empty')
  }
  for (bad in list(0, -1, 3)) {
    ci_expect_guard(w(fit, 'B', bad), 'trait_idx', 'Check the fitted trait')
    ci_expect_guard(v(fit, NULL, bad, .95), 'trait_idx', 'Supply a non-empty')
  }
  ci_expect_guard(w(fit, 'B', c(1, 2)), 'trait_idx', 'Supply one finite')
  ci_expect_guard(v(fit, NULL, c(1, NA), .95), 'trait_idx', 'Supply a non-empty')
  for (bad in list(NULL, NA_character_, '', ' ', c('B', 'W'), 1, matrix('B'))) {
    ci_expect_guard(w(fit, bad, 1), 'tier', 'Choose unit')
  }
  ci_expect_guard(w(fit, 'B', 1, link_residual = 'bad'), 'link_residual', 'Choose auto')
  ci_expect_guard(w(fit, 'B', 1, link_residual = NA_character_), 'link_residual', 'Choose auto')
})

test_that('bootstrap counts and seeds are checked before simulation', {
  fit <- ci_mock()
  b <- gllvmTMB:::.communality_bootstrap_ci
  p <- ci_prop_boot()
  for (bad in list(NULL, numeric(), NA_real_, NaN, Inf, -1, 0, 2.5,
                   matrix(3), c(2, 3), '3', .Machine$integer.max + 1)) {
    ci_expect_guard(b(fit, 'B', 1, nsim = bad), 'nsim', 'Supply a whole bootstrap')
    ci_expect_guard(p(fit, nsim = bad), 'nsim', 'Supply a whole bootstrap')
  }
  ci_expect_guard(p(fit, nsim = 1), 'nsim', 'at least 2')
  for (bad in list(numeric(), NA_real_, NaN, Inf, -Inf, 1.2, c(1, 2),
                   matrix(1), '1', TRUE, .Machine$integer.max + 1, -2147483648)) {
    ci_expect_guard(b(fit, 'B', 1, seed = bad), 'seed', 'Supply an integer seed')
    ci_expect_guard(p(fit, seed = bad), 'seed', 'Supply an integer seed')
  }
  for (seed in list(NULL, 0L, 42, -1L, .Machine$integer.max))
    expect_silent(gllvmTMB:::.ci_guard_seed(seed))
})

test_that('communality Wald agrees with the scalar delta method and support', {
  fit <- ci_mock()
  w <- ci_wald()
  a <- w(fit, 'unit', 1, link_residual = 'none')
  expect_identical(names(a), c('estimate', 'lower', 'upper'))
  expect_equal(unname(a[1]), .8)
  expect_equal(unname(a[2:3]), plogis(qlogis(.8) + c(-1, 1) * qnorm(.975) * .2),
               tolerance = 2e-6)
  expect_equal(unname(w(fit, 'B', 1)[1]), 4 / 6)
  expect_equal(unname(w(fit, 'B', 2)[1]), .2)
  expect_true(a[2] < a[1] && a[1] < a[3])
  expect_true(all(a > 0 & a < 1))
  fit$report$Lambda_B[1, 1] <- 0
  expect_equal(unname(w(fit, 'B', 1)), c(0, NA_real_, NA_real_))
  fit$report$sd_B[1] <- 0
  expect_true(all(is.na(w(fit, 'B', 1, link_residual = 'none'))))
  fit$report$Lambda_B[1, 1] <- 1
  expect_equal(unname(w(fit, 'B', 1, link_residual = 'none')), c(1, NA, NA))
  fit$report$Lambda_B <- matrix(1, 1, 2)
  expect_true(all(is.na(w(fit, 'B', 2))))
})

test_that('invalid derivatives and covariance never manufacture communality bounds', {
  w <- ci_wald()
  for (V in list(matrix(1), matrix(1, 2, 3), matrix('x', 2, 2),
                 matrix(c(1, 0, .2, 1), 2), diag(c(-1, 1)),
                 diag(c(NA_real_, 1)), diag(c(Inf, 1)), matrix(0, 2, 2))) {
    fit <- ci_mock()
    fit$sd_report$cov.fixed <- V
    expect_equal(unname(w(fit, 'B', 1)), c(4 / 6, NA, NA))
  }
  fit <- ci_mock()
  fit$tmb_obj$report <- function(p) {
    list(Lambda_B = matrix(c(if (p[2] > 1) NA_real_ else p[1], p[2]), 2),
         sd_B = c(1, 2))
  }
  expect_equal(unname(w(fit, 'B', 1)), c(4 / 6, NA, NA))
  fit$tmb_obj$report <- function(p) NULL
  expect_equal(unname(w(fit, 'B', 1)), c(4 / 6, NA, NA))
  fit <- ci_mock()
  fit$tmb_obj$env$random <- 2L
  fit$sd_report$cov.fixed <- matrix(.04)
  expect_true(all(is.finite(w(fit, 'B', 1))))
})

test_that('bootstrap communality preserves names and rejects malformed bounds', {
  fit <- ci_mock()
  run <- function(pe, lo, hi) {
    f <- ci_private(gllvmTMB:::.communality_bootstrap_ci,
                    .normalise_level = function(x, ...) 'B',
                    .canonical_level_name = function(x) 'unit',
                    bootstrap_Sigma = function(...) list(
                      point_est = list(communality_B = pe),
                      ci_lower = list(communality_B = lo),
                      ci_upper = list(communality_B = hi)))
    f(fit, 'B', 2L, nsim = 1L, seed = 0L)
  }
  expect_equal(run(c(.2, .5), c(.1, .3), c(.3, .9)),
               c(estimate = .5, lower = .3, upper = .9))
  expect_true(all(is.na(run(c(.2, .5), .1, c(.3, .9)))))
  expect_true(all(is.na(run(c(.2, Inf), c(.1, .3), c(.3, .9)))))
  expect_equal(unname(run(c(.2, .5), c(.1, .8), c(.3, .2))), c(.5, NA, NA))
  expect_equal(unname(run(c(.2, .5), c(.1, .3), c(.3, Inf))), c(.5, NA, NA))
})

test_that('proportion validation preserves trait order and component alignment', {
  v <- ci_prop_validate()
  fit <- ci_mock()
  for (bad in list(character(), '', ' ', NA_character_, 1, TRUE,
                   matrix('shared_unit'), c('shared_unit', NA_character_)))
    ci_expect_guard(v(fit, bad, NULL, .95), 'components', 'Supply a character vector')
  ci_expect_guard(v(fit, 'absent', NULL, .95), 'not present', 'Select only available')
  x <- v(fit, NULL, c(2, 1), .95)
  expect_identical(x$trait_idx, c(2L, 1L))
  expect_identical(x$components, c('shared_unit', 'unique_unit'))
  expect_equal(unname(x$pt_mat), matrix(c(.8, .2, .2, .8), 2))
  expect_equal(unname(rowSums(x$pt_mat)), c(1, 1))
  fit$data$trait <- as.character(fit$data$trait)
  ci_expect_guard(v(fit, NULL, NULL, .95), 'trait factor', 'Refit with a non-empty')
})

test_that('variance reconstruction preserves shared, unique and link contributions', {
  fit <- ci_mock()
  f <- ci_private(gllvmTMB:::.proportions_components_at,
                  link_residual_per_trait = function(fit) c(1, 0))
  comps <- c('shared_unit', 'unique_unit', 'link_residual')
  x <- f(fit, c(2, 1), comps, 2L)
  expect_equal(unname(x$num), matrix(c(4, 1, 1, 4, 1, 0), 2))
  expect_identical(colnames(x$num), comps)
  expect_equal(x$den, c(6, 5))
  expect_equal(rowSums(x$num / x$den), c(1, 1))
  fit$tmb_obj$report <- function(p) list(Lambda_B = matrix(c(1, 2), 2), sd_B = 1)
  expect_true(all(is.na(f(fit, 1, comps, 2L)$den)))
  fit$tmb_obj$report <- function(p) list(Lambda_B = matrix(c(1, 2), 2), sd_B = c(-1, 1))
  expect_equal(f(fit, 1, comps, 2L)$den, c(NA_real_, 5))
  fit$tmb_obj$report <- function(p) list(Lambda_B = matrix(c(1, 2), 1), sd_B = c(1, 1))
  expect_true(all(is.na(f(fit, 1, comps, 2L)$den)))
})

test_that('proportion Wald uses the full denominator and isolates failed perturbations', {
  fit <- ci_mock()
  w <- ci_prop_wald()
  x <- w(fit, 'shared_unit')
  expect_identical(names(x), c('trait', 'component', 'proportion', 'lower', 'upper', 'method'))
  expect_equal(x$proportion, c(.8, .2))
  expect_equal(x$lower, plogis(qlogis(c(.8, .2)) - qnorm(.975) * c(.2, .6)),
               tolerance = 2e-6)
  expect_true(all(x$lower < x$proportion & x$proportion < x$upper))
  expect_identical(x$method, rep('wald', 2))
  fit$tmb_obj$report <- function(p) list(
    Lambda_B = matrix(c(if (p[2] > 1) NA_real_ else p[1], p[2]), 2), sd_B = c(1, 2))
  x <- w(fit, 'shared_unit')
  expect_true(is.na(x$lower[1]) && is.na(x$upper[1]))
  expect_true(is.finite(x$lower[2]) && is.finite(x$upper[2]))
  fit <- ci_mock()
  fit$sd_report$cov.fixed <- matrix(0, 2, 2)
  expect_true(all(is.na(w(fit)$lower)))
  ## An unusable covariance leaves the bounds NA and keeps the estimates.
  point <- w(fit)$proportion
  for (V in list(matrix(c(1, 0, .5, 1), 2), matrix(NaN, 2, 2), diag(c(-1, 1)))) {
    fit$sd_report$cov.fixed <- V
    x <- w(fit)
    expect_identical(x$proportion, point)
    expect_true(all(is.na(x$lower)) && all(is.na(x$upper)))
  }
  fit$sd_report$cov.fixed <- diag(c(.04, .09)) + c(0, 1e-7, 0, 0)
  expect_true(all(is.finite(w(fit, 'shared_unit')$lower)))
  fit$sd_report$cov.fixed <- diag(3)
  ci_expect_guard(w(fit), 'matching their dimension', 'Refit with a valid')
  fit <- ci_mock()
  fit$tmb_obj$report <- function(p) list(Lambda_B = matrix(c(0, 1), 2), sd_B = c(0, 2))
  ci_expect_guard(w(fit), 'denominator', 'Check for missing')
})

test_that('bootstrap failed refits preserve replicate slots and finite percentiles', {
  fit <- ci_mock()
  run <- function(success) {
    f <- ci_prop_boot(
      .bootstrap_response_setup = function(fit) list(formula = y ~ 1),
      .bootstrap_response_data = function(response, y) data.frame(y = y),
      .gllvmTMB_local_seed = ci_noop,
      simulate = function(object, nsim) matrix(rep(seq_len(nsim), each = 2), 2),
      gllvmTMB = function(data, ...) {
        b <- data$y[1]
        if (!b %in% success) return(NULL)
        structure(list(opt = list(convergence = 0L), b = b), class = 'gllvmTMB_multi')
      },
      extract_proportions = function(fit, format) {
        data.frame(trait = c('a', 'b'), component = 'shared_unit',
                   proportion = c(fit$b / 10, if (fit$b == 2) Inf else .5))
      })
    f(fit, 'shared_unit', nsim = 5L, level = .8)
  }
  x <- run(c(2L, 4L))
  expect_equal(x$lower[1], .22)
  expect_equal(x$upper[1], .38)
  expect_true(is.na(x$lower[2]) && is.na(x$upper[2]))
  expect_identical(x$method, rep('bootstrap', 2))
  ci_expect_guard(run(2L), 'only 1', 'Check refit convergence')
})

test_that('slope transformations retain positive support and scale parity', {
  log_sd <- gllvmTMB:::.slope_ci_natural_to_log
  rows <- gllvmTMB:::.slope_ci_rows
  expect_silent(x <- log_sd(c(2, 0, -1, Inf, NA_real_), c(.4, 1, 1, 1, 1)))
  expect_equal(x$theta, c(log(2), rep(NA_real_, 4)))
  expect_equal(x$se_theta, c(.2, rep(NA_real_, 4)))
  expect_true(is.na(log_sd(2, -1)$se_theta))
  ci_expect_guard(log_sd(1:2, .2), 'equal length', 'Supply one standard error')
  ci_expect_guard(log_sd(numeric(), numeric()), 'non-empty', 'Supply one standard error')
  ci_expect_guard(log_sd(matrix(1), 1), 'numeric vectors', 'Supply one standard error')
  a <- rows(log(c(2, 3)), c(.2, .3), TRUE, .95, 'sd')
  b <- rows(log(c(2, 3)), c(.2, .3), TRUE, .95, 'variance')
  expect_equal(a$estimate, c(2, 3))
  expect_equal(a$lower, exp(log(c(2, 3)) - qnorm(.975) * c(.2, .3)))
  expect_equal(a$upper, exp(log(c(2, 3)) + qnorm(.975) * c(.2, .3)))
  for (nm in c('estimate', 'lower', 'upper')) expect_equal(b[[nm]], a[[nm]]^2)
  expect_identical(a$status, c('ok', 'ok'))
  expect_identical(a$status, b$status)
  ci_expect_guard(rows(0, .1, NA, .95, 'sd'), 'pd_ok', 'Supply TRUE')
  ci_expect_guard(rows(0, .1, TRUE, .95, 'bad'), 'scale', 'Choose sd')
  ci_expect_guard(rows(0, .1, TRUE, .95, c('sd', 'variance')), 'scale', 'Choose sd')
})

test_that('slope kill switches suppress invalid and unrepresentable intervals', {
  rows <- gllvmTMB:::.slope_ci_rows
  x <- rows(rep(0, 6), c(0, -1, NA, Inf, 10, 10.1), TRUE, .95, 'sd')
  expect_identical(x$status, c(rep('se_nonfinite', 4), 'ok', 'se_blowup'))
  expect_true(all(is.na(x$lower[-5])))
  expect_true(all(is.na(x$upper[-5])))
  x <- rows(log(c(.005, 1)), c(.1, .1), TRUE, .95, 'sd')
  expect_identical(x$status, c('near_zero_relative', 'ok'))
  x <- rows(c(0, Inf), c(.2, NA), FALSE, .95, 'sd')
  expect_identical(x$status, rep('no_pd_hessian', 2))
  expect_true(all(is.na(x$lower)))
  expect_equal(x$estimate, c(1, NA_real_))
  for (theta in c(710, -800, Inf, -Inf, NaN)) {
    x <- rows(theta, .1, TRUE, .95, 'sd')
    expect_identical(x$status, 'se_nonfinite')
    expect_true(is.na(x$estimate) && is.na(x$lower) && is.na(x$upper))
  }
  x <- rows(709, 1, TRUE, .95, 'sd')
  expect_true(is.finite(x$estimate) && is.na(x$upper) && is.na(x$lower))
  expect_identical(x$status, 'se_nonfinite')
  x <- rows(0, .1, TRUE, 1 - .Machine$double.eps / 2, 'sd')
  expect_true(all(is.finite(c(x$lower, x$upper))))
})

test_that('diagonal slope extraction asserts packing and covariance alignment', {
  s <- ci_slope()
  fit <- ci_slope_fit()
  a <- s(fit)
  expect_s3_class(a, 'gllvmTMB_slope_ci')
  expect_equal(a$estimate, c(2, 3))
  expect_equal(a$se_theta, c(.2, .3))
  expect_equal(a$total_sd, a$estimate)
  expect_identical(attr(a, 'calibrated'), FALSE)
  expect_identical(attr(a, 'level'), .95)
  expect_identical(as.character(a$trait), c('a', 'b'))
  expect_identical(a$term, c('x', 'x'))
  b <- s(fit, scale = 'variance')
  expect_equal(b$total_sd, a$total_sd)
  expect_equal(b$estimate, a$estimate^2)
  expect_equal(b$total_lower, a$total_lower^2)
  fit$sd_report$cov.fixed <- diag(3)
  ci_expect_guard(s(fit), 'symmetric numeric matrix', 'Refit with a correctly')
  fit <- ci_slope_fit()
  fit$sd_report$cov.fixed[1, 2] <- 1e-7
  expect_equal(s(fit)$se_theta, c(.2, .3))
  fit$sd_report$cov.fixed[1, 2] <- .5
  ci_expect_guard(s(fit), 'symmetric numeric matrix', 'Refit with a correctly')
  fit <- ci_slope_fit()
  colnames(fit$sd_report$cov.fixed) <- letters[1:4]
  ci_expect_guard(s(fit), 'column names', 'Refit to restore')
  fit <- ci_slope_fit()
  fit$sd_report$pdHess <- FALSE
  expect_warning(x <- s(fit), 'not positive-definite')
  expect_identical(x$status, rep('no_pd_hessian', 2))
  expect_true(all(is.na(x$upper)))
  expect_equal(x$estimate, c(2, 3))
})

test_that('ADREPORT routes use the same interleaved coordinates as REPORT', {
  fit <- ci_mock()
  fit$use <- list(phylo_dep_slope_cols = c('x', 'z'))
  fit$report$sd_b <- c(9, 2, 3, 8, 4, 5)
  lookup <- function(fit, name, n_expected) {
    value <- fit$report[[name]]
    list(ok = TRUE, estimate = value, se = value * .1)
  }
  phy <- ci_private(gllvmTMB:::.slope_sd_ci_phylo_dep, .slope_ci_adreport_lookup = lookup)
  a <- phy(fit, .95, 'sd', TRUE)
  expect_equal(a$estimate, c(2, 3, 4, 5))
  expect_identical(a$term, c('x', 'z', 'x', 'z'))
  expect_identical(as.character(a$trait), c('a', 'a', 'b', 'b'))
  expect_equal(a$se_theta, rep(.1, 4))
  fit$use <- list(rr_B_slope_col = 'x')
  fit$report$sd_rr_B_slope <- c(9, 2, 8, 4)
  rr <- ci_private(gllvmTMB:::.slope_sd_ci_loadings_only, .slope_ci_adreport_lookup = lookup)
  b <- rr(fit, .95, 'variance', TRUE)
  expect_equal(b$estimate, c(4, 16))
  expect_equal(b$total_sd, c(2, 4))
  expect_identical(attr(b, 'rr_B_slope_present'), TRUE)
  wrong <- ci_private(gllvmTMB:::.slope_sd_ci_loadings_only,
                      .slope_ci_adreport_lookup = function(...) {
                        list(ok = TRUE, estimate = c(9, 4, 8, 2), se = rep(.1, 4))
                      })
  ci_expect_guard(wrong(fit, .95, 'sd', TRUE), 'packing mismatch', 'Refit and verify')
})
