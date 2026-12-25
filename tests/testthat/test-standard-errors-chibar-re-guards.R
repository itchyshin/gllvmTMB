## Synthetic objects only: no TMB compilation, optimisation or model fitting.

se_guard_fit <- function(...) {
  structure(list(...), class = 'gllvmTMB_multi')
}

se_guard_object <- function(par = c(beta = 1), value = 1, last = par) {
  env <- new.env(parent = emptyenv())
  env$last.par <- last
  env$last.par.best <- 97
  list(par = par, env = env, fn = function(x) value)
}

se_guard_lazy <- function(obj = se_guard_object(), par = c(beta = 1)) {
  se_guard_fit(tmb_obj = obj, opt = list(par = par))
}

se_guard_re <- function(parameter = 's_B', n = 6L, pd = TRUE) {
  coordinates <- setNames(seq_len(n) / 10, rep(parameter, n))
  se_guard_fit(
    use = list(diag_B = TRUE, diag_W = TRUE, diag_species = TRUE,
               propto = TRUE, re_int = TRUE, equalto = TRUE),
    n_traits = 2L, n_sites = 3L, n_site_species = 3L, n_species = 3L,
    unit_col = 'unit', unit_obs_col = 'visit', species_col = 'species',
    tmb_data = list(),
    re_int = list(groups = c('site', 'observer'), n_groups = c(2L, 4L),
                  offsets = c(0L, 2L)),
    sd_report = list(par.random = coordinates,
                     diag.cov.random = as.numeric(seq_len(n))^2,
                     pdHess = pd)
  )
}

se_guard_integrated <- function() {
  fit <- se_guard_re()
  fit$integrated_gaussian_diag_B <- TRUE
  fit$sd_report$value <- setNames(rep(0, 7),
    c('other', rep('s_B_conditional_mean', 6)))
  fit$sd_report$sd <- c(100, 1:6)
  fit$report <- list(s_B_conditional_variance = matrix(1:6, 2, 3))
  fit
}

se_guard_mismatch <- function(fit, block = 'diag_unit') {
  expect_error(getREsd(fit, block), class = 'gllvmTMB_getREsd_block_mismatch')
}

test_that('standard_errors rejects missing and malformed fit containers', {
  expect_error(standard_errors(), class = 'gllvmTMB_standard_errors_bad_fit')
  for (x in list(NULL, 1, list(), structure(1, class = 'gllvmTMB_multi'))) {
    expect_error(standard_errors(x), class = 'gllvmTMB_standard_errors_bad_fit')
  }
})

test_that('standard_errors preserves cached reports and does not partially match fields', {
  fit <- se_guard_fit(sd_report = list(pdHess = TRUE), sdreport_error = 'old')
  expect_identical(standard_errors(fit), fit)
  fit <- se_guard_fit(sd_report_backup = list(pdHess = TRUE))
  expect_error(standard_errors(fit), class = 'gllvmTMB_standard_errors_no_tmb_obj')
  fit <- se_guard_lazy()
  fit$opt <- list(parameters = 1)
  expect_error(standard_errors(fit), class = 'gllvmTMB_standard_errors_no_tmb_obj')
})

test_that('standard_errors validates optimiser and ADFun parameter structure', {
  cls <- 'gllvmTMB_standard_errors_no_tmb_obj'
  for (obj in list(NULL, FALSE, 1, 'bad')) {
    expect_error(standard_errors(se_guard_lazy(obj)), class = cls)
  }
  for (opt in list(NULL, 1, FALSE, 'bad', list())) {
    fit <- se_guard_lazy()
    fit$opt <- opt
    expect_error(standard_errors(fit), class = cls)
  }
  for (par in list(NULL, numeric(), NA_real_, NaN, Inf, -Inf, TRUE, '1',
                   list(1), matrix(1), c(1, 2), c(1, NA_real_))) {
    expect_error(standard_errors(se_guard_lazy(par = par)), class = cls)
  }
  for (template in list('1', matrix(1), c(1, 2), list(1))) {
    obj <- se_guard_object()
    obj$par <- template
    expect_error(standard_errors(se_guard_lazy(obj)), class = cls)
  }
  obj <- se_guard_object()
  obj$par <- NULL
  expect_error(standard_errors(se_guard_lazy(obj, numeric())), class = cls)
})

test_that('standard_errors reports unusable objective functions and environments', {
  cls <- 'gllvmTMB_standard_errors_dead_tmb_obj'
  for (fn in list(NULL, 1, 'bad')) {
    obj <- se_guard_object()
    obj$fn <- fn
    expect_error(standard_errors(se_guard_lazy(obj)), class = cls)
  }
  for (env in list(NULL, list(), 1)) {
    obj <- se_guard_object()
    obj$env <- env
    expect_error(standard_errors(se_guard_lazy(obj)), class = cls)
  }
  obj <- se_guard_object()
  obj$fn <- function(x) sqrt('not numeric')
  expect_error(standard_errors(se_guard_lazy(obj)), class = cls)
})

test_that('standard_errors rejects failed replay without overwriting last.par.best', {
  cls <- 'gllvmTMB_standard_errors_dead_tmb_obj'
  for (value in list(NULL, numeric(), NA_real_, NaN, Inf, -Inf, FALSE,
                     '1', c(1, 2), matrix(1))) {
    obj <- se_guard_object(value = value)
    expect_error(standard_errors(se_guard_lazy(obj)), class = cls)
    expect_identical(obj$env$last.par.best, 97)
  }
  for (last in list(NULL, numeric(), NA_real_, NaN, Inf, -Inf, FALSE,
                    '1', matrix(1), c(1, Inf))) {
    obj <- se_guard_object(last = last)
    expect_error(standard_errors(se_guard_lazy(obj)), class = cls)
    expect_identical(obj$env$last.par.best, 97)
  }
  obj <- se_guard_object(par = c(1, 2), last = 1)
  expect_error(standard_errors(se_guard_lazy(obj, c(1, 2))), class = cls)
})

test_that('standard_errors allows repeated fixed names and matching empty templates', {
  cls <- 'gllvmTMB_standard_errors_dead_tmb_obj'
  for (par in list(setNames(c(1, 2), c('beta', 'beta')), numeric())) {
    obj <- se_guard_object(par = par, value = Inf)
    expect_error(standard_errors(se_guard_lazy(obj, par)), class = cls)
  }
})

test_that('standard_errors keeps the reporting path and wraps reporting failures', {
  local_mocked_bindings(
    .gllvmTMB_sdreport_loading_ridge = function(...) sqrt('not numeric'),
    .package = 'gllvmTMB'
  )
  obj <- se_guard_object(last = c(beta = 1, random = 2))
  expect_error(standard_errors(se_guard_lazy(obj)),
               class = 'gllvmTMB_standard_errors_sdreport_failed')
  expect_identical(obj$env$last.par.best, c(beta = 1, random = 2))
})

test_that('standard_errors returns updated health and preserves extra health fields', {
  local_mocked_bindings(
    .gllvmTMB_sdreport_loading_ridge = function(obj, par, ridge_tau,
                                                getJointPrecision,
                                                getReportCovariance) {
      expect_identical(par, c(beta = 1))
      expect_identical(ridge_tau, 2)
      expect_false(getJointPrecision)
      expect_false(getReportCovariance)
      structure(list(pdHess = TRUE), loading_ridge_curvature = 3)
    },
    .gllvmTMB_build_fit_health = function(fit) list(pd = fit$sd_report$pdHess),
    .package = 'gllvmTMB'
  )
  fit <- se_guard_lazy()
  fit$aghq <- list(ridge_tau = 2)
  fit$integrated_gaussian_diag_B <- TRUE
  fit$sdreport_error <- 'previous failure'
  fit$fit_health <- list(pd = FALSE, extra = 42)
  out <- standard_errors(fit)
  expect_true(out$sd_report$pdHess)
  expect_identical(out$loading_ridge_curvature, 3)
  expect_null(out$sdreport_error)
  expect_identical(out$fit_health, list(pd = TRUE, extra = 42))
  expect_null(fit$sd_report)
  expect_identical(standard_errors(out), out)
})

test_that('chi-bar boundary counts are validated before coercion and early returns', {
  bad <- list(NULL, integer(), 0, -1, 0.5, 1.5, NA_integer_, NA_real_, NaN,
              Inf, -Inf, .Machine$integer.max + 1, 1e100, TRUE, '1',
              factor('1'), list(1), c(1, 2), matrix(1), array(1, c(1, 1, 1)))
  expect_error(chibar2_pvalue(1), class = 'gllvmTMB_chibar2_bad_q')
  for (q in bad) {
    expect_error(chibar2_pvalue(0, q), class = 'gllvmTMB_chibar2_bad_q')
    expect_error(variance_lrt(1, 0, q), class = 'gllvmTMB_chibar2_bad_q')
  }
  expect_no_warning(expect_error(chibar2_pvalue(1, Inf),
                                 class = 'gllvmTMB_chibar2_bad_q'))
  expect_no_warning(expect_error(chibar2_pvalue(1, 1e100),
                                 class = 'gllvmTMB_chibar2_bad_q'))
  expect_identical(chibar2_pvalue(0, .Machine$integer.max), 1)
})

test_that('chi-bar statistics must be finite numeric scalars', {
  bad <- list(NULL, numeric(), NA_real_, NaN, Inf, -Inf, TRUE, '1', list(1),
              c(0, 1), matrix(1), factor('1'), 1i)
  expect_error(chibar2_pvalue(q = 1), class = 'gllvmTMB_chibar2_bad_LRT')
  for (x in bad) {
    expect_error(chibar2_pvalue(x, 1), class = 'gllvmTMB_chibar2_bad_LRT')
  }
  expect_identical(chibar2_pvalue(-1, 1), 1)
  expect_identical(chibar2_pvalue(0, 2), 1)
  expect_equal(chibar2_pvalue(c(stat = 3.84), c(q = 1)),
               0.5 * stats::pchisq(3.84, 1, lower.tail = FALSE))
})

test_that('chi-bar mixtures agree with independent numerical references', {
  for (q in c(1L, 2L, 3L, 10L, 1030L, 2000L, 10000L)) {
    j <- seq_len(q)
    x <- q / 2
    expected <- sum(stats::dbinom(j, q, 0.5) *
                      stats::pchisq(x, j, lower.tail = FALSE))
    p <- chibar2_pvalue(x, q)
    expect_equal(p, min(1, expected), tolerance = 1e-13)
    expect_true(is.finite(p) && p >= 0 && p <= 1)
  }
  expect_equal(chibar2_pvalue(1e-12, 3), 7 / 8, tolerance = 1e-5)
  expect_identical(chibar2_pvalue(.Machine$double.xmax, 1), 0)
})

test_that('variance_lrt validates likelihoods and retains penalised-fit refusal', {
  cls <- 'gllvmTMB_variance_lrt_bad_loglik'
  expect_error(variance_lrt(), class = cls)
  expect_error(variance_lrt(1), class = cls)
  expect_error(variance_lrt(ll_reduced = 1), class = cls)
  for (x in list(NULL, numeric(), NA_real_, NaN, Inf, -Inf, TRUE, '1',
                 factor('1'), list(1), c(1, 2), matrix(1), 1i)) {
    expect_error(variance_lrt(x, 1), class = cls)
    expect_error(variance_lrt(1, x), class = cls)
  }
  penalised <- structure(-1, class = 'logLik', penalised = TRUE)
  for (pair in list(list(penalised, -2), list(-1, penalised))) {
    expect_error(variance_lrt(pair[[1]], pair[[2]]),
                 class = 'gllvmTMB_variance_lrt_penalised_unsupported')
  }
  ll <- structure(-1, class = 'logLik', df = 2L, nobs = 10L)
  ans <- variance_lrt(ll, -2, 2)
  expect_identical(ans$LRT, 2)
  expect_identical(ans$n_boundary, 2L)
  expect_equal(ans$pvalue, chibar2_pvalue(2, 2))
  expect_identical(variance_lrt(-2, -1)$pvalue, 1)
  expect_identical(variance_lrt(-1, -1)$LRT, 0)
})

test_that('variance_lrt avoids integer overflow and rejects double overflow', {
  mx <- .Machine$integer.max
  ans <- expect_no_warning(variance_lrt(mx, -mx))
  expect_equal(ans$LRT, 4 * as.double(mx))
  expect_identical(ans$pvalue, 0)
  for (pair in list(c(.Machine$double.xmax, -.Machine$double.xmax),
                    c(.Machine$double.xmax, 0),
                    c(-.Machine$double.xmax, 0))) {
    expect_error(variance_lrt(pair[1], pair[2]),
                 class = 'gllvmTMB_variance_lrt_bad_loglik')
  }
})

test_that('getREsd validates fit, block argument, and report containers', {
  expect_error(getREsd(), class = 'gllvmTMB_getREsd_bad_fit')
  for (x in list(NULL, list(), 1, structure(1, class = 'gllvmTMB_multi'))) {
    expect_error(getREsd(x), class = 'gllvmTMB_getREsd_bad_fit')
  }
  fit <- se_guard_re()
  for (x in list(NA_character_, '', TRUE, 1, list('phylo'), character(),
                 c('diag_unit', 'phylo'), matrix('diag_unit'))) {
    expect_error(getREsd(fit, x), class = 'gllvmTMB_getREsd_bad_block')
  }
  expect_error(getREsd(fit, 'not_a_block'))
  expect_error(getREsd(fit, 'diag'))
  expect_identical(getREsd(fit, NULL), getREsd(fit))
  expect_identical(getREsd(fit, 'diag_unit'), getREsd(fit))
  for (x in list(NULL, 1, 'bad', FALSE)) {
    bad <- fit
    bad$sd_report <- x
    expect_error(getREsd(bad), class = 'gllvmTMB_getREsd_no_sdreport')
  }
  bad <- fit
  bad$sd_report_backup <- bad$sd_report
  bad$sd_report <- NULL
  expect_error(getREsd(bad), class = 'gllvmTMB_getREsd_no_sdreport')
  bad <- fit
  bad$use <- 1
  se_guard_mismatch(bad)
  bad <- fit
  bad$use <- list(diag_B_slope = TRUE)
  expect_error(getREsd(bad), class = 'gllvmTMB_getREsd_block_absent')
})

test_that('getREsd preserves all established orientations and repeated parameter names', {
  for (item in list(c('s_B', 'diag_unit'), c('s_W', 'diag_unit_obs'),
                    c('q_sp', 'diag_species'), c('p_phy', 'phylo'))) {
    fit <- se_guard_re(item[1])
    expected <- if (item[2] == 'phylo') matrix(1:6, 3, 2) else matrix(1:6, 2, 3)
    expect_equal(getREsd(fit, item[2]), expected)
  }
  fit <- se_guard_re('p_phy')
  expect_equal(getREsd(fit, 'phy'), matrix(1:6, 3, 2))
  fit <- se_guard_re('e_eq')
  expect_equal(getREsd(fit, 'equalto'), as.numeric(1:6))
  fit <- se_guard_re()
  fit$sd_report$par.random <- setNames(rep(0, 8),
    c('other', rep('s_B', 3), 'other', rep('s_B', 3)))
  fit$sd_report$diag.cov.random <- c(NA, 1, 4, 9, Inf, 16, 25, 36)
  expect_equal(getREsd(fit), matrix(1:6, 2, 3))
  names(fit$sd_report$diag.cov.random) <- names(fit$sd_report$par.random)
  expect_equal(getREsd(fit), matrix(1:6, 2, 3))
})

test_that('getREsd detects absent, unnamed, malformed, and incomplete coordinates', {
  for (coordinates in list(NULL, numeric(), 1:6, setNames(1:6, rep('other', 6)))) {
    fit <- se_guard_re()
    fit$sd_report$par.random <- coordinates
    expect_error(getREsd(fit), class = 'gllvmTMB_getREsd_block_missing')
  }
  for (name in c(NA_character_, '')) {
    fit <- se_guard_re()
    names(fit$sd_report$par.random)[2] <- name
    se_guard_mismatch(fit)
  }
  for (x in list(rep('0', 6), as.list(1:6), matrix(1:6, 2, 3))) {
    fit <- se_guard_re()
    names(x) <- rep('s_B', 6)
    fit$sd_report$par.random <- x
    se_guard_mismatch(fit)
  }
  fit <- se_guard_re('other')
  expect_error(getREsd(fit), class = 'gllvmTMB_getREsd_block_missing')
})

test_that('getREsd refuses invalid uncertainty vectors instead of silently indexing them', {
  for (x in list(NULL, numeric(), 1, 1:5, 1:7, rep(TRUE, 6), rep('1', 6),
                 as.list(1:6), matrix(1:6, 2, 3),
                 c(NA, 1:5), c(NaN, 1:5), c(Inf, 1:5), c(-Inf, 1:5),
                 c(-0.1, 1:5), setNames(1:6, rep('other', 6)),
                 setNames(1:6, c(rep('s_B', 5), NA_character_)))) {
    fit <- se_guard_re()
    fit$sd_report$diag.cov.random <- x
    se_guard_mismatch(fit)
  }
  fit <- se_guard_re()
  fit$sd_report$diag.cov.random[1:2] <- c(-.Machine$double.eps, 0)
  expect_equal(as.vector(getREsd(fit)), c(0, 0, 3:6))
})

test_that('non-positive-definite Hessians retain warning and shaped NA contract', {
  for (pd in list(FALSE, NA, NULL)) {
    fit <- se_guard_re(pd = pd)
    fit$sd_report$diag.cov.random <- NULL
    expect_warning(se <- getREsd(fit), 'not positive-definite')
    expect_identical(se, matrix(NA_real_, 2, 3))
  }
  fit <- se_guard_re('u_re_int', pd = FALSE)
  expect_warning(out <- getREsd(fit, 're_int'), 'not positive-definite')
  expect_identical(out, list(site = rep(NA_real_, 2), observer = rep(NA_real_, 4)))
  fit <- se_guard_integrated()
  fit$sd_report$pdHess <- FALSE
  fit$report <- NULL
  fit$sd_report$sd <- NULL
  expect_warning(se <- getREsd(fit), 'not positive-definite')
  expect_identical(se, matrix(NA_real_, 2, 3))
})

test_that('getREsd validates matrix dimensions before reshaping or allocating', {
  bad <- list(NULL, numeric(), 0L, -1L, 1.5, NA_real_, NaN, Inf, -Inf,
              TRUE, '2', list(2), c(2, 2), matrix(2), .Machine$integer.max + 1)
  for (field in c('n_traits', 'n_sites')) {
    for (x in bad) {
      fit <- se_guard_re()
      fit[[field]] <- x
      se_guard_mismatch(fit)
    }
  }
  fit <- se_guard_re()
  fit$n_sites <- 2L
  se_guard_mismatch(fit)
  fit <- se_guard_re()
  fit$n_traits <- .Machine$integer.max
  fit$n_sites <- 2L
  expect_no_warning(se_guard_mismatch(fit))
  fit <- se_guard_re('p_phy')
  fit$n_species <- NULL
  se_guard_mismatch(fit, 'phylo')
  fit <- se_guard_re('q_sp')
  fit$n_species <- 0
  se_guard_mismatch(fit, 'diag_species')
  fit <- se_guard_re('s_W')
  fit$n_site_species <- NA_integer_
  se_guard_mismatch(fit, 'diag_unit_obs')
})

test_that('getREsd validates diagonal skip masks and reconstructs free rows', {
  for (item in list(c('s_B', 'diag_unit', 'diag_B_skip'),
                    c('s_W', 'diag_unit_obs', 'diag_W_skip'))) {
    for (mask in list(c(0L, 1L), c(FALSE, TRUE), c(0, 1))) {
      fit <- se_guard_re(item[1], n = 3L)
      fit$tmb_data[[item[3]]] <- mask
      out <- getREsd(fit, item[2])
      expect_equal(out[1, ], as.numeric(1:3))
      expect_true(all(is.na(out[2, ])))
    }
    for (mask in list(TRUE, c(0, 1, 0), c(0, NA), c(NaN, 0), c(Inf, 0),
                      c(-1, 0), c(0, 2), c(0, 0.5), c('0', '1'),
                      list(0, 1), matrix(c(0, 1), 2, 1))) {
      fit <- se_guard_re(item[1])
      fit$tmb_data[[item[3]]] <- mask
      se_guard_mismatch(fit, item[2])
    }
  }
  fit <- se_guard_re()
  fit$tmb_data <- 1
  se_guard_mismatch(fit)
  fit <- se_guard_re()
  fit$tmb_data$diag_B_skip <- integer()
  expect_equal(getREsd(fit), matrix(1:6, 2, 3))
  fit$tmb_data$diag_B_skip <- c(0L, 0L)
  expect_equal(getREsd(fit), matrix(1:6, 2, 3))
  fit <- se_guard_re(n = 4L)
  fit$tmb_data$diag_B_skip <- c(1, 0)
  se_guard_mismatch(fit)
  fit <- se_guard_re(n = 3L, pd = FALSE)
  fit$tmb_data$diag_B_skip <- c(1, 0)
  expect_warning(se <- getREsd(fit), 'not positive-definite')
  expect_identical(se, matrix(NA_real_, 2, 3))
})

test_that('integrated Gaussian uncertainty combines both variance contributions', {
  fit <- se_guard_integrated()
  expected <- matrix(sqrt((1:6)^2 + 1:6), 2, 3)
  expect_equal(getREsd(fit), expected)
  fit$report$s_B_conditional_variance <- as.numeric(1:6)
  expect_equal(getREsd(fit), expected)
  fit$sd_report$sd[1] <- NA_real_
  expect_equal(getREsd(fit), expected)
  names(fit$sd_report$sd) <- names(fit$sd_report$value)
  expect_equal(getREsd(fit), expected)
  fit$tmb_data$diag_B_skip <- c(1, 0)
  expect_equal(getREsd(fit), expected)
})

test_that('integrated Gaussian uncertainty rejects missing and malformed report data', {
  fit <- se_guard_integrated()
  fit$sd_report$value <- NULL
  expect_error(getREsd(fit), class = 'gllvmTMB_getREsd_block_missing')
  fit <- se_guard_integrated()
  fit$report <- 1
  se_guard_mismatch(fit)
  for (x in list(NULL, numeric(), 1, 1:5, 1:7, rep('1', 6), rep(TRUE, 6),
                 list(1, 2, 3, 4, 5, 6), c(-1, 1:5), c(NA, 1:5),
                 c(NaN, 1:5), c(Inf, 1:5), matrix(1:6, 3, 2),
                 array(1:6, c(2, 3, 1)))) {
    fit <- se_guard_integrated()
    fit$report$s_B_conditional_variance <- x
    se_guard_mismatch(fit)
  }
  for (x in list(NULL, numeric(), 1:6, 1:8, rep('1', 7), matrix(1:7),
                 c(0, -1, 1:5), c(0, NA, 1:5), c(0, NaN, 1:5),
                 c(0, Inf, 1:5), c(0, .Machine$double.xmax, 1:5),
                 setNames(1:7, rep('wrong', 7)))) {
    fit <- se_guard_integrated()
    fit$sd_report$sd <- x
    se_guard_mismatch(fit)
  }
})

test_that('random-intercept packing preserves group order and optional end sentinel', {
  fit <- se_guard_re('u_re_int')
  expected <- list(site = as.numeric(1:2), observer = as.numeric(3:6))
  expect_identical(getREsd(fit, 're_int'), expected)
  fit$re_int$offsets <- c(0, 2, 6)
  expect_identical(getREsd(fit, 're_int'), expected)
  fit$re_int <- list(groups = 'site', n_groups = 6, offsets = 0)
  expect_identical(getREsd(fit, 're_int'), list(site = as.numeric(1:6)))
})

test_that('random-intercept packing rejects malformed grouping metadata', {
  for (info in list(NULL, 1, 'bad', list())) {
    fit <- se_guard_re('u_re_int')
    fit$re_int <- info
    se_guard_mismatch(fit, 're_int')
  }
  for (groups in list(NULL, character(), c('a', 'a'), c('', 'b'),
                      c(' ', 'b'), c(NA_character_, 'b'), 1:2,
                      factor(c('a', 'b')), list('a', 'b'), matrix(c('a', 'b')))) {
    fit <- se_guard_re('u_re_int')
    fit$re_int$groups <- groups
    se_guard_mismatch(fit, 're_int')
  }
  for (counts in list(NULL, numeric(), 6, c(2, 3), c(2, 5), c(0, 6),
                      c(-1, 7), c(1.5, 4.5), c(NA, 4), c(NaN, 4),
                      c(Inf, 4), c('2', '4'), list(2, 4), matrix(c(2, 4)))) {
    fit <- se_guard_re('u_re_int')
    fit$re_int$n_groups <- counts
    se_guard_mismatch(fit, 're_int')
  }
  for (offsets in list(NULL, numeric(), 0, c(0, 1), c(0, 3), c(1, 2),
                       c(-1, 2), c(0, 2.5), c(0, NA), c(0, NaN),
                       c(0, Inf), c(0, 2, 5), c(0, 2, 6, 7),
                       c('0', '2'), list(0, 2), matrix(c(0, 2)))) {
    fit <- se_guard_re('u_re_int')
    fit$re_int$offsets <- offsets
    se_guard_mismatch(fit, 're_int')
  }
})
