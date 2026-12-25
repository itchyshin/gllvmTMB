# DLL-free loading inference guards and numerical parity checks.
# Check the actionable text of the `>` bullet rather than its terminal glyph:
# cli renders bullet symbols differently across platforms and themes.
loading_guard_error <- function(expr, primary, guidance) {
  err <- expect_error(force(expr), regexp = primary)
  expect_match(conditionMessage(err), guidance)
  invisible(err)
}

loading_guard_fit <- function() {
  L <- matrix(c(0.8, -0.4, 0.3, 0, 0.7, -0.2), 3L, 2L,
              dimnames = list(c('a', 'b', 'c'), c('A', 'B')))
  M <- matrix(c(0.8, NA, NA, NA, 0.7, NA), 3L, 2L)
  structure(list(report = list(Lambda_B = L),
                 lambda_constraint = list(B = M),
                 sd_report = list(pdHess = FALSE),
                 data = data.frame(trait = factor(c('a', 'b', 'c'))),
                 trait_col = 'trait'), class = 'gllvmTMB_multi')
}

loading_guard_curve <- function() {
  z <- data.frame(trait = 'a', axis = 'A', i = 1L, k = 1L,
                  profile_value = -2:2, objective = c(4, 1, 0, 1, 4),
                  delta_deviance = c(8, 2, 0, 2, 8), estimate = 0,
                  conf_level = 0.95, stringsAsFactors = FALSE)
  class(z) <- c('profile_loadings', 'data.frame')
  attr(z, 'conf_level') <- 0.95
  z
}

loading_guard_table <- function() {
  data.frame(estimate = c(-0.2, 0.2, 0, 0.5, 0),
             lower = c(-0.3, 0.1, -0.1, 0.4, NA_real_),
             upper = c(-0.1, 0.3, 0.1, 0.6, NA_real_),
             pinned = c(FALSE, FALSE, TRUE, FALSE, FALSE),
             loading_scale = 'raw', stringsAsFactors = FALSE)
}

test_that('loading scalar guards reject non-scalars before any fitting', {
  bad <- list(NULL, numeric(), NA_real_, NaN, Inf, -Inf, TRUE, '0.95',
              c(0.8, 0.9), matrix(0.95), 0, 1, -0.1, 1.1)
  for (v in bad) {
    loading_guard_error(gllvmTMB:::.loading_check_conf_level(v),
                        'conf_level', 'Use a finite scalar')
  }
  expect_identical(gllvmTMB:::.loading_check_conf_level(0.95), 0.95)
  expect_equal(gllvmTMB:::.loading_check_conf_level(1e-8), 1e-8)
  expect_true(gllvmTMB:::.loading_finite_scalar(0L))
  expect_false(gllvmTMB:::.loading_finite_scalar(matrix(1)))
  expect_false(gllvmTMB:::.loading_finite_scalar(1 + 2i))
  for (v in list(0, -1, 1.5, NA_real_, Inf, numeric(), matrix(2),
                 .Machine$integer.max + 1, TRUE)) {
    loading_guard_error(gllvmTMB:::.loading_check_count(v, 'nsim'),
                        'nsim', 'Use a whole number')
  }
  expect_identical(gllvmTMB:::.loading_check_count(1, 'nsim'), 1L)
  expect_identical(gllvmTMB:::.loading_check_count(4, 'n_grid', 3L), 4L)
  expect_identical(gllvmTMB:::.loading_check_count(.Machine$integer.max, 'nsim'),
                   .Machine$integer.max)
})

test_that('choice matching preserves defaults, explicit NULL and forwarding', {
  methods <- c('wald', 'wald_asym', 'profile')
  choose <- gllvmTMB:::.loading_choice
  expect_identical(choose(NULL, methods, 'method'), 'wald')
  expect_identical(choose(methods, methods, 'method'), 'wald')
  expect_identical(choose('prof', methods, 'method'), 'profile')
  expect_identical(choose('wald', methods, 'method'), 'wald')
  expect_identical(choose('wald_a', methods, 'method'), 'wald_asym')
  expect_identical(choose(c('unit', 'unit_obs'), c('unit', 'unit_obs'), 'level'), 'unit')
  for (v in list('w', '', NA_character_, character(), TRUE, matrix('wald'),
                 c('profile', 'wald'))) {
    loading_guard_error(choose(v, methods, 'method'), 'method', 'Use a single')
  }
})

test_that('public loading entry points reject malformed fits with guidance', {
  loading_guard_error(loading_ci(NULL), 'multi-trait', 'Use a fitted')
  loading_guard_error(loading_profile(list()), 'multi-trait', 'Use a fitted')
  loading_guard_error(gllvmTMB:::.loading_ci_bootstrap(1), 'multi-trait', 'Use a fitted')
  fit <- loading_guard_fit()
  loading_guard_error(loading_ci(fit, conf_level = matrix(0.9)),
                      'conf_level', 'Use a finite scalar')
  loading_guard_error(loading_profile(fit, conf_level = NaN),
                      'conf_level', 'Use a finite scalar')
  loading_guard_error(loading_ci(fit, method = 'wald_asym', loading_scale = 'raw'),
                      'standardised-loading', 'Use')
  loading_guard_error(loading_ci(fit, method = 'profile', loading_scale = 'standardized'),
                      'Standardised profile', 'current profile targets')
  loading_guard_error(loading_profile(fit, level = 'unknown'),
                      'level', 'Use a single')
})

test_that('loading reports and constraints are exact, finite, conformable matrices', {
  fit <- loading_guard_fit()
  read <- gllvmTMB:::.loading_fit_matrix
  expect_identical(read(fit, 'B', 'summarise')$Lambda, fit$report$Lambda_B)
  expect_identical(read(fit, 'B', 'profile')$M, fit$lambda_constraint$B)
  for (v in list(1:6, matrix(numeric(), 0L, 2L), matrix('a'), matrix(NA_real_),
                 matrix(NaN), matrix(Inf), array(1:6, c(3, 2, 1)))) {
    bad <- fit
    bad$report$Lambda_B <- v
    loading_guard_error(read(bad, 'B', 'profile'), 'Lambda_B', 'Check the fitted')
  }
  for (v in list(matrix(NA_real_, 2, 3), 1:6, matrix(Inf, 3, 2),
                 matrix(NaN, 3, 2), matrix('0', 3, 2))) {
    bad <- fit
    bad$lambda_constraint$B <- v
    loading_guard_error(read(bad, 'B', 'profile'), 'lambda_constraint',
                        'Use a numeric constraint')
  }
  bad <- fit
  names(bad)[1] <- 'report_extra'
  loading_guard_error(read(bad, 'B', 'bootstrap'), 'no .*Lambda_B', 'Refit with')
  bad <- fit
  names(bad$report) <- 'Lambda_B_extra'
  loading_guard_error(read(bad, 'B', 'profile'), 'no .*Lambda_B', 'Refit with')
  bad <- fit
  names(bad)[2] <- 'lambda_constraint_extra'
  expect_null(read(bad, 'B', 'profile')$M)
  loading_guard_error(loading_ci(bad), 'confirmatory fits', 'Build a constraint')
  bad <- fit
  bad$lambda_constraint$B <- matrix(NA, 3, 2)
  expect_true(all(is.na(read(bad, 'B', 'profile')$M)))
})

test_that('non-PD estimates retain column-major ordering and exact Hessian slots', {
  fit <- loading_guard_fit()
  ci <- suppressWarnings(loading_ci(fit, method = NULL, level = NULL))
  expect_s3_class(ci, 'data.frame')
  expect_identical(names(ci), c('trait', 'axis', 'estimate', 'se', 'lower', 'upper',
                               'method', 'loading_scale', 'pinned', 'pd_hessian', 'ci_status'))
  expect_equal(nrow(ci), 6L)
  expect_identical(as.character(ci$trait), rep(c('a', 'b', 'c'), 2))
  expect_identical(as.character(ci$axis), rep(c('A', 'B'), each = 3))
  expect_identical(ci$estimate, as.numeric(fit$report$Lambda_B))
  expect_identical(ci$pinned, as.logical(!is.na(fit$lambda_constraint$B)))
  expect_true(all(is.na(ci$se) & is.na(ci$lower) & is.na(ci$upper)))
  expect_true(all(!ci$pd_hessian))
  expect_true(all(ci$ci_status == 'not_available_non_positive_definite_hessian'))
  expect_true(all(ci$method == 'wald' & ci$loading_scale == 'raw'))
  fit$sd_report <- list(pdHess_extra = TRUE)
  expect_false(gllvmTMB:::.loading_pd_ok(fit))
  expect_identical(suppressWarnings(loading_ci(fit, method = c('wald', 'wald_asym', 'profile'))), ci)
  names(fit)[3] <- 'sd_report_extra'
  expect_false(gllvmTMB:::.loading_pd_ok(fit))
  L <- unname(fit$report$Lambda_B)
  labels <- gllvmTMB:::.loading_labels(fit, L, NULL)
  expect_identical(labels$trait, c('a', 'b', 'c'))
  expect_identical(labels$axis, c('LV1', 'LV2'))
  rownames(L) <- c('a', 'a', 'c')
  loading_guard_error(gllvmTMB:::.loading_labels(fit, L, NULL), 'labels', 'Check the loading')
})

test_that('fixed covariance must be symmetric, finite and conformable', {
  fit <- loading_guard_fit()
  V <- matrix(c(1, 0.2, 0.2, 2), 2L)
  fit$sd_report <- list(pdHess = TRUE, cov.fixed = V, par.fixed = c(0, 1))
  expect_identical(gllvmTMB:::.loading_check_vcov(fit), V)
  for (v in list(NULL, matrix(1, 2, 3), diag(3), matrix(c(1, 2, 0, 1), 2),
                 matrix(Inf, 2, 2), diag(c(1, -1)))) {
    bad <- fit
    bad$sd_report$cov.fixed <- v
    loading_guard_error(gllvmTMB:::.loading_check_vcov(bad), 'cov.fixed', 'Check the fixed')
  }
  fit$sd_report$par.fixed[2] <- NA_real_
  loading_guard_error(loading_ci(fit), 'cov.fixed', 'Check the fixed')
})

test_that('profile selectors are checked before coercion or refitting', {
  fit <- loading_guard_fit()
  for (v in list(1:2, matrix(1, 2, 1), matrix(1, 1, 3))) {
    loading_guard_error(loading_profile(fit, entries = v), '2-column', 'Use one row')
  }
  for (v in list(cbind(0, 1), cbind(4, 1), cbind(2, 3), cbind(1.5, 1),
                 cbind(Inf, 1), cbind(NA_real_, 1), matrix(c('2', '1'), 1))) {
    loading_guard_error(loading_profile(fit, entries = v), 'entries', 'Use trait indices')
  }
  loading_guard_error(loading_profile(fit, entries = data.frame(i = factor('2'), k = 1)),
                      'entries', 'Use two numeric')
  loading_guard_error(loading_profile(fit, entries = matrix(numeric(), 0, 2)),
                      'No free entries', 'Select at least')
  for (v in list(cbind(1, 1), cbind(1, 2), data.frame(i = 2, k = 2))) {
    err <- loading_guard_error(loading_profile(fit, entries = v), 'fixed loading', 'Drop those rows')
    expect_s3_class(err, 'gllvmTMB_loading_profile_fixed_entry')
  }
  for (v in list(0, 2, 3.5, Inf, matrix(5))) {
    loading_guard_error(loading_profile(fit, n_grid = v), 'n_grid', 'Use a whole number')
  }
  for (v in list(0, -1, Inf, NA_real_, numeric())) {
    loading_guard_error(loading_profile(fit, grid_extent = v), 'grid_extent', 'Use a positive')
  }
})

test_that('profile inversion uses the profile minimum and adjacent finite brackets', {
  invert <- gllvmTMB:::.invert_profile_loadings
  x <- loading_guard_curve()
  ans <- invert(x)
  width <- 1 + (stats::qchisq(0.95, 1) - 2) / 6
  expect_equal(ans$lower, -width)
  expect_equal(ans$upper, width)
  expect_identical(ans$ci_status, 'profile')
  expect_equal(ans$estimate, 0)
  expect_equal(invert(x[5:1, ])$lower, -width)
  x$estimate <- 1.8
  expect_equal(invert(x)$upper, width)
  x$objective[] <- NA_real_
  ans <- invert(x)
  expect_identical(ans$ci_status, 'interval_unavailable_no_minimum')
  expect_true(is.na(ans$lower) && is.na(ans$upper))
  x <- loading_guard_curve()
  x$objective[2] <- NA_real_
  ans <- invert(x)
  expect_true(is.na(ans$lower))
  expect_equal(ans$upper, width)
  expect_identical(ans$ci_status, 'interval_unavailable')
  x <- loading_guard_curve()
  x$delta_deviance <- rep(0, 5)
  expect_identical(invert(x)$ci_status, 'interval_unavailable')
  x <- loading_guard_curve()
  attr(x, 'conf_level') <- NULL
  expect_equal(invert(x)$upper, width)
  x$conf_level[1] <- 0.9
  loading_guard_error(invert(x), 'conf_level', 'Use a finite scalar')
  x <- loading_guard_curve()
  x$profile_value[1] <- Inf
  loading_guard_error(invert(x), 'Profile columns', 'Check the profile')
  x <- loading_guard_curve()
  x$objective <- NULL
  loading_guard_error(invert(x), 'required columns', 'Use the complete')
  loading_guard_error(invert(data.frame()), 'profile_loadings', 'Use the result')
  loading_guard_error(gllvmTMB:::plot.profile_loadings(loading_guard_curve(), interval = NA),
                      'interval', 'Use TRUE')
})

test_that('bootstrap arguments fail before simulation or RNG mutation', {
  fit <- loading_guard_fit()
  boot <- gllvmTMB:::.loading_ci_bootstrap
  for (v in list(NA_real_, Inf, 1.2, c(1, 2), matrix(1), '1', .Machine$integer.max + 1)) {
    loading_guard_error(boot(fit, seed = v), 'seed', 'Use a representable')
  }
  loading_guard_error(boot(fit, nsim = 2.2), 'nsim', 'Use a whole number')
  loading_guard_error(boot(fit, conf_level = 1), 'conf_level', 'Use a finite scalar')
  fit$lambda_constraint <- NULL
  loading_guard_error(boot(fit, level = NULL, seed = 0L), 'confirmatory fits', 'Build a constraint')
  loading_guard_error(boot(fit, level = c('unit', 'unit_obs'), seed = 42L),
                      'confirmatory fits', 'Build a constraint')
})

test_that('Procrustes alignment preserves rotation-invariant covariance', {
  align <- gllvmTMB:::.procrustes_align_lambda
  L <- unname(loading_guard_fit()$report$Lambda_B)
  Q <- matrix(c(0, 1, -1, 0), 2)
  rotated <- L %*% Q
  expect_equal(align(rotated, L), L, tolerance = 1e-12)
  expect_equal(align(-L, L), L, tolerance = 1e-12)
  expect_equal(align(L, L), L, tolerance = 1e-12)
  expect_equal(tcrossprod(align(rotated, L)), tcrossprod(rotated), tolerance = 1e-12)
  expect_equal(align(matrix(0, 3, 2), L), matrix(0, 3, 2))
  expect_equal(align(-L[, 1, drop = FALSE], L[, 1, drop = FALSE]), L[, 1, drop = FALSE])
  for (v in list(NULL, 1:6, matrix(1, 2, 3), matrix(Inf, 3, 2), matrix('x', 3, 2))) {
    loading_guard_error(align(v, L), 'identical dimensions', 'Use loading matrices')
  }
  scale <- gllvmTMB:::.loading_bootstrap_scale_guard
  expect_equal(scale(L), 4)
  expect_equal(scale(matrix(0, 2, 2)), 2)
  expect_equal(scale(L, multiplier = 2, absolute_floor = 0), 1.6)
  loading_guard_error(scale(matrix(NA_real_)), 'Lambda', 'Use the fitted')
  loading_guard_error(scale(L, multiplier = 0), 'multiplier', 'Use a positive')
  loading_guard_error(scale(L, absolute_floor = Inf), 'absolute_floor', 'Use a positive')
})

test_that('reliability flags preserve closed endpoints, pinned rows and missing bounds', {
  x <- loading_guard_table()
  out <- flag_unreliable_loadings(x)
  expect_identical(out$unreliable, c(TRUE, TRUE, NA, FALSE, NA))
  expect_equal(out$null_region_lo, rep(-0.1, nrow(x)))
  expect_equal(out$null_region_hi, rep(0.1, nrow(x)))
  expect_identical(out[names(x)], x)
  x$loading_scale <- factor(x$loading_scale)
  expect_identical(flag_unreliable_loadings(x, loading_scale = 'r')$unreliable,
                   out$unreliable)
  for (v in list(c(-Inf, 1), c(0, Inf), c(0, 0), matrix(c(-1, 1)), c(NA, 1))) {
    loading_guard_error(flag_unreliable_loadings(x, null_region = v),
                        'null_region', 'Use two finite')
  }
  x <- loading_guard_table()
  x$lower[1] <- 1
  loading_guard_error(flag_unreliable_loadings(x), 'ordered numeric', 'Use loading_ci')
  x <- loading_guard_table()
  x$pinned[1] <- NA
  loading_guard_error(flag_unreliable_loadings(x), 'pinned', 'Use loading_ci')
  x <- loading_guard_table()
  x$loading_scale[1] <- NA_character_
  loading_guard_error(flag_unreliable_loadings(x), 'unambiguous', 'Use a nonempty')
  loading_guard_error(flag_unreliable_loadings(loading_guard_table(), loading_scale = 'standardized'),
                      'does not match', 'Use the scale')
})
