guard_fit <- function() {
  structure(
    list(
      data = data.frame(trait = factor(c('a', 'b'), levels = c('a', 'b'))),
      trait_col = 'trait',
      use = list(rr_B = FALSE, rr_W = FALSE, lv_B = FALSE),
      report = list(),
      lv = list(X_lv_B_names = 'x', X_lv_B = matrix(1, 2, 1))
    ),
    class = 'gllvmTMB_multi'
  )
}

guard_sigma <- function(v = c(1, 2)) {
  list(Sigma = diag(v, nrow = length(v)), R = diag(length(v)))
}

guard_seed_draw <- function(seed) {
  gllvmTMB:::.gllvmTMB_local_seed(seed)
  stats::runif(4)
}

guard_capture_table <- function(x, ...) {
  capture.output(gllvmTMB:::print.gllvmTMB_reportable_table(x, ...))
}

testthat::test_that('extractor fit checks reject unrelated objects and retain supported classes', {
  old <- options(lifecycle_verbosity = 'quiet')
  on.exit(options(old), add = TRUE)
  for (bad in list(NULL, 1, 'fit', TRUE, list(), data.frame(x = 1), structure(1, class = 'gllvmTMB_multi'))) {
    testthat::expect_error(gllvmTMB::extract_Sigma_B(bad), 'fit')
    testthat::expect_error(gllvmTMB::extract_Sigma_W(bad), 'fit')
    testthat::expect_error(gllvmTMB::extract_ICC_site(bad), 'fit')
    testthat::expect_error(gllvmTMB::extract_ordination(bad), 'fit')
  }
  for (cls in c('gllvmTMB_multi', 'gllvmTMB_julia', 'gllvmTMB_va')) {
    testthat::expect_null(gllvmTMB:::.extractor_check_fit(structure(list(), class = cls)))
  }
  testthat::expect_error(gllvmTMB::extract_communality(list()), 'Provide a fit')
})

testthat::test_that('extractor argument choices are scalar and retain unambiguous abbreviations', {
  fit <- guard_fit()
  for (bad in list(NA_character_, character(), '', 'invalid', 1, TRUE, c('x', 'y'))) {
    testthat::expect_error(gllvmTMB:::.extract_Sigma_legacy_payload(fit, bad), 'level')
    testthat::expect_error(gllvmTMB::extract_ICC_site(fit, link_residual = bad), 'link_residual')
    testthat::expect_error(gllvmTMB::extract_ordination(fit, level = bad), 'level')
    testthat::expect_error(gllvmTMB::extract_ordination(fit, component = bad), 'component')
    testthat::expect_error(gllvmTMB::extract_lv_effects(fit, type = bad), 'type')
    testthat::expect_error(gllvmTMB::extract_lv_effects(fit, method = bad), 'method')
    testthat::expect_error(gllvmTMB::extract_communality(fit, level = bad), 'level')
  }
  testthat::expect_error(gllvmTMB:::.extract_Sigma_legacy_payload(fit, 'unit', 'other'), 'link_residual')
  testthat::expect_error(gllvmTMB::extract_communality(fit, link_residual = 'bad'), 'link_residual')
  testthat::expect_error(gllvmTMB::extract_communality(fit, method = 'bad'), 'method')
  testthat::expect_error(gllvmTMB::extract_lv_effects(fit, level = 'bad'), 'level')
  testthat::expect_identical(gllvmTMB:::.extractor_choice(NULL, c('auto', 'none'), 'link_residual'), 'auto')
  testthat::expect_identical(gllvmTMB:::.extractor_choice(c('auto', 'none'), c('auto', 'none'), 'link_residual'), 'auto')
  testthat::expect_identical(gllvmTMB:::.extractor_choice('au', c('auto', 'none'), 'link_residual'), 'auto')
  testthat::expect_identical(gllvmTMB:::.extractor_choice('unit', c('unit', 'unit_obs'), 'level'), 'unit')
  ## match.arg() accepts 1-d arrays and 1 x 1 matrices; so do the extractors.
  for (ok in list(array('unit'), matrix('unit'))) {
    testthat::expect_equal(c(gllvmTMB:::.extractor_choice(ok, c('unit', 'unit_obs'), 'level')), 'unit')
  }
  testthat::expect_error(gllvmTMB:::.extractor_choice('u', c('unit', 'unit_obs'), 'level'), 'level')
  testthat::expect_null(gllvmTMB::extract_communality(fit))
  testthat::expect_null(gllvmTMB::extract_ordination(fit))
  testthat::expect_null(gllvmTMB::extract_ordination(fit, level = 'unit_obs', component = 'innovation'))
})

testthat::test_that('covariance payload validation distinguishes missing tiers and malformed reports', {
  check <- gllvmTMB:::.extractor_check_sigma
  for (bad in list(NULL, 1, list(), list(Sigma = 1:2), list(Sigma = matrix('x')),
                   list(Sigma = matrix(numeric(), 0, 0)), list(Sigma = matrix(1, 2, 3)),
                   list(Sigma = diag(c(1, -1))))) {
    testthat::expect_error(check(bad), 'Sigma')
  }
  testthat::expect_null(check(guard_sigma()))
  testthat::expect_null(check(list(Sigma = Matrix::Matrix(diag(2), sparse = TRUE))))
  testthat::expect_null(check(guard_sigma(c(0, 0))))
  for (x in c(NA_real_, NaN, Inf, -Inf)) {
    testthat::expect_null(check(list(Sigma = matrix(x))))
  }
  testthat::expect_null(check(list(Sigma = matrix(c(1, -0.5, -0.5, 1), 2))))
})

testthat::test_that('legacy covariance wrappers preserve names, null tiers and undefined correlations', {
  old <- options(lifecycle_verbosity = 'quiet')
  on.exit(options(old), add = TRUE)
  payload <- guard_sigma()
  seen <- NULL
  testthat::local_mocked_bindings(
    extract_Sigma = function(fit, level, part, link_residual) {
      seen <<- c(level, part, link_residual)
      payload
    },
    .package = 'gllvmTMB'
  )
  fit <- guard_fit()
  b <- gllvmTMB::extract_Sigma_B(fit)
  testthat::expect_identical(names(b), c('Sigma_B', 'R_B'))
  testthat::expect_identical(b$Sigma_B, payload$Sigma)
  testthat::expect_identical(b$R_B, payload$R)
  testthat::expect_identical(seen, c('unit', 'total', 'none'))
  w <- gllvmTMB::extract_Sigma_W(fit)
  testthat::expect_identical(names(w), c('Sigma_W', 'R_W'))
  testthat::expect_identical(w$Sigma_W, payload$Sigma)
  testthat::expect_identical(seen, c('unit_obs', 'total', 'none'))
  payload$R[1, 2] <- NA_real_
  testthat::expect_true(is.na(gllvmTMB::extract_Sigma_B(fit)$R_B[1, 2]))
  for (bad in list(NULL, 'x', 1:2, matrix(1), matrix('x', 2, 2))) {
    payload$R <- bad
    testthat::expect_error(gllvmTMB::extract_Sigma_W(fit), 'correlation matrix')
  }
  payload <- list(Sigma = diag(c(Inf, NaN)), R = matrix(Inf, 2, 2))
  testthat::expect_identical(gllvmTMB::extract_Sigma_B(fit)$Sigma_B, payload$Sigma)
  testthat::expect_identical(gllvmTMB::extract_Sigma_W(fit)$R_W, payload$R)
  payload <- list(R = diag(2))
  testthat::expect_error(gllvmTMB::extract_Sigma_B(fit), 'Sigma')
  payload <- NULL
  testthat::expect_null(gllvmTMB::extract_Sigma_B(fit))
  testthat::expect_null(gllvmTMB::extract_Sigma_W(fit))
})

testthat::test_that('ICC trait metadata and observation standard deviations are validated', {
  fit <- guard_fit()
  testthat::expect_identical(gllvmTMB:::.icc_trait_names(fit), c('a', 'b'))
  testthat::expect_identical(gllvmTMB:::.icc_trait_names(unclass(fit)), c('a', 'b'))
  for (bad in list(NULL, character(), NA_character_, '', ' ', 'missing', 1, TRUE, c('trait', 'other'), matrix('trait'))) {
    broken <- fit
    broken$trait_col <- bad
    testthat::expect_error(gllvmTMB:::.icc_trait_names(broken), 'trait')
  }
  for (bad in list(NULL, 1, list(), data.frame(trait = c('a', 'b')), data.frame(trait = factor(character())))) {
    broken <- fit
    broken$data <- bad
    testthat::expect_error(gllvmTMB:::.icc_trait_names(broken), 'trait')
  }
  mapped_off <- FALSE
  testthat::local_mocked_bindings(
    .gllvmTMB_sigma_eps_mapped_off = function(fit) mapped_off,
    .package = 'gllvmTMB'
  )
  for (bad in list('1', TRUE, numeric(), -Inf, -1, c(1, -1))) {
    testthat::expect_error(gllvmTMB:::.icc_observation_residual(fit, bad), 'sigma_eps')
  }
  mapped_off <- TRUE
  testthat::expect_identical(gllvmTMB:::.icc_observation_residual(fit, numeric()), c(a = 0, b = 0))
  testthat::expect_identical(gllvmTMB:::.icc_observation_residual(fit), c(a = 0, b = 0))
  testthat::expect_identical(gllvmTMB:::.icc_observation_residual(fit, c(1, 2)), c(a = 0, b = 0))
})

testthat::test_that('safe ICC ratios never recycle variances or divide by zero', {
  ratio <- gllvmTMB:::.safe_icc_ratio
  testthat::expect_identical(ratio(numeric(), numeric()), numeric())
  testthat::expect_identical(ratio(0, 0), NA_real_)
  testthat::expect_identical(ratio(1, 0), 1)
  testthat::expect_identical(ratio(0, 1), 0)
  testthat::expect_equal(ratio(c(1, 2, 0), c(3, 2, 0)), c(0.25, 0.5, NA_real_))
  testthat::expect_identical(ratio(c(NA_real_, Inf, NaN), c(1, 1, 1)), rep(NA_real_, 3))
  testthat::expect_identical(ratio(1, Inf), NA_real_)
  testthat::expect_identical(ratio(.Machine$double.xmax, .Machine$double.xmax), NA_real_)
  for (bad in list(NULL, TRUE, '1', list(1), matrix(1), -1, c(1, 2))) {
    testthat::expect_error(ratio(bad, 1), 'vB')
    testthat::expect_error(ratio(1, bad), 'vW')
  }
})

testthat::test_that('ICC extraction aligns tiers, adds residuals and handles unavailable link variance', {
  fit <- guard_fit()
  between <- guard_sigma(c(1, 0))
  within <- guard_sigma(c(2, 0))
  residual <- c(1, 0)
  seen <- character()
  testthat::local_mocked_bindings(
    extract_Sigma = function(fit, level, part, link_residual) {
      seen <<- c(seen, link_residual)
      if (level == 'unit') between else within
    },
    .icc_observation_residual = function(fit, sigma_eps = NULL) residual,
    .package = 'gllvmTMB'
  )
  testthat::expect_equal(gllvmTMB::extract_ICC_site(fit), c(a = 0.25, b = NA_real_))
  testthat::expect_identical(seen, c('none', 'auto'))
  seen <- character()
  testthat::expect_equal(gllvmTMB::extract_ICC_site(fit, 'none'), c(a = 0.25, b = NA_real_))
  testthat::expect_identical(seen, c('none', 'none'))
  within <- guard_sigma(c(NA_real_, 1))
  testthat::expect_equal(gllvmTMB::extract_ICC_site(fit), c(a = NA_real_, b = 0))
  testthat::expect_equal(gllvmTMB::extract_ICC_site(fit, 'none'), c(a = NA_real_, b = 0))
  within <- guard_sigma(1)
  testthat::expect_error(gllvmTMB::extract_ICC_site(fit), 'dimensions')
  between <- guard_sigma(1)
  testthat::expect_error(gllvmTMB::extract_ICC_site(fit), 'dimensions')
  between <- guard_sigma()
  within <- guard_sigma()
  for (bad in list(NULL, 1, 'x', c(1, -1), matrix(1, 2, 1))) {
    residual <- bad
    testthat::expect_error(gllvmTMB::extract_ICC_site(fit), 'observation residual')
  }
  residual <- c(0, NA_real_)
  testthat::expect_equal(gllvmTMB::extract_ICC_site(fit), c(a = 0.5, b = NA_real_))
  residual <- c(0, 0)
  between <- guard_sigma(c(Inf, 2))
  testthat::expect_equal(gllvmTMB::extract_ICC_site(fit), c(a = NA_real_, b = 0.5))
  between <- NULL
  testthat::expect_null(gllvmTMB::extract_ICC_site(fit))
  between <- guard_sigma()
  within <- NULL
  testthat::expect_null(gllvmTMB::extract_ICC_site(fit))
})

testthat::test_that('bootstrap and latent-effect diagnostics retain their original headlines', {
  bound <- gllvmTMB:::.communality_bootstrap_bound
  testthat::expect_error(bound(1, c('a', 'b'), 'lower'), 'point-estimate length')
  testthat::expect_identical(bound(NULL, c('a', 'b'), 'lower'), rep(NA_real_, 2))
  testthat::expect_equal(bound(c(b = 2, a = 1), c('a', 'b'), 'lower'), c(1, 2))
  boot <- structure(list(point_est = list()), class = 'bootstrap_Sigma')
  testthat::expect_error(gllvmTMB::extract_communality(boot), 'No communality')
  boot$point_est <- list(communality_W = c(a = 0.5))
  testthat::expect_error(gllvmTMB::extract_communality(boot), 'not present')
  boot$point_est <- list(communality_B = NULL)
  testthat::expect_error(gllvmTMB::extract_communality(boot), 'point estimates are missing')
  boot$point_est <- list(communality_B = c(a = 0.5, b = 0.2))
  testthat::expect_equal(gllvmTMB::extract_communality(boot), c(a = 0.5, b = 0.2))
  for (bad in list(NULL, '0.5', NA_real_, Inf, 0, 1, -1, c(0.1, 0.2))) {
    testthat::expect_error(gllvmTMB:::.lv_effects_conf_level(bad), 'conf.level')
  }
  testthat::expect_identical(gllvmTMB:::.lv_effects_conf_level(0.95), 0.95)
  testthat::local_mocked_bindings(
    .gllvmTMB_mspl_assert_inference = function(...) NULL,
    .gllvmTMB_require_unweighted_inference = function(...) NULL,
    .package = 'gllvmTMB'
  )
  fit <- guard_fit()
  testthat::expect_error(gllvmTMB::extract_lv_effects(fit, level = 'unit_obs'), 'currently supports only')
  testthat::expect_error(gllvmTMB::extract_lv_effects(fit), 'predictor-informed')
  fit$use$lv_B <- TRUE
  testthat::expect_error(gllvmTMB::extract_lv_effects(fit), 'alpha_lv_B')
  testthat::expect_error(gllvmTMB::extract_lv_effects(fit, type = 'trait_effect'), 'B_lv_unit')
  fit$report$alpha_lv_B <- 1
  fit$report$B_lv_unit <- matrix('bad', 2, 1)
  testthat::expect_error(gllvmTMB::extract_lv_effects(fit), 'dimensions')
  testthat::expect_error(gllvmTMB::extract_lv_effects(fit, type = 'trait_effect'), 'dimensions')
  fit$report$alpha_lv_B <- matrix(0.5)
  fit$report$B_lv_unit <- matrix(c(0.2, 0.3), 2, 1)
  testthat::expect_equal(gllvmTMB::extract_lv_effects(fit)$estimate, 0.5)
  testthat::expect_equal(gllvmTMB::extract_lv_effects(fit, type = 'trait_effect')$estimate, c(0.2, 0.3))
})

testthat::test_that('reportable tables validate input and keep provenance out of printed output', {
  tag <- gllvmTMB:::.reportable_table
  for (bad in list(NULL, 1, 'x', list(x = 1), matrix(1), factor('x'))) {
    testthat::expect_identical(tag(bad), bad)
    testthat::expect_error(guard_capture_table(bad), 'data frame')
  }
  raw <- data.frame(label = c('first', 'second', 'third'), value = c(1.23456, 2.34567, 3.45678), validation_row = c('EXT-18', 'EXT-19', 'EXT-20'))
  x <- tag(raw)
  testthat::expect_s3_class(x, 'gllvmTMB_reportable_table')
  testthat::expect_true(is.data.frame(x))
  testthat::expect_identical(tag(x), x)
  testthat::expect_identical(x$validation_row, raw$validation_row)
  text <- guard_capture_table(x)
  testthat::expect_false(any(grepl('validation_row|EXT-', text)))
  testthat::expect_true(any(grepl('first', text)))
  testthat::expect_true(any(grepl('third', text)))
  text <- guard_capture_table(x, digits = 3, max_rows = 1, title = 'Covariance', row.names = FALSE)
  testthat::expect_identical(text[[1]], 'Covariance')
  testthat::expect_true(any(grepl('1.23', text, fixed = TRUE)))
  testthat::expect_false(any(grepl('second|third|EXT-', text)))
  testthat::expect_false(any(grepl('first', guard_capture_table(x, max_rows = 0))))
  testthat::expect_identical(guard_capture_table(x, max_rows = 99), guard_capture_table(x))
  testthat::expect_identical(guard_capture_table(x, 3), guard_capture_table(x, digits = 3))
  testthat::expect_identical(guard_capture_table(x, digits = NULL, max_rows = NULL, title = NULL), guard_capture_table(x))
  printed <- NULL
  invisible(capture.output(printed <- withVisible(print(x))))
  testthat::expect_false(printed$visible)
  testthat::expect_identical(printed$value, x)
  testthat::expect_identical(nrow(x), 3L)
  testthat::expect_true(length(guard_capture_table(tag(data.frame()))) > 0L)
  testthat::expect_false(any(grepl('EXT-', guard_capture_table(tag(raw['validation_row'])))))
})

testthat::test_that('reportable print options reject malformed scalar values before printing', {
  x <- gllvmTMB:::.reportable_table(data.frame(x = 1.234))
  for (bad in list('3', TRUE, numeric(), NA_real_, NaN, Inf, -Inf, -1, 1.5, c(1, 2))) {
    testthat::expect_error(guard_capture_table(x, digits = bad), 'digits')
    if (!identical(bad, Inf)) {
      testthat::expect_error(guard_capture_table(x, max_rows = bad), 'max_rows')
    }
  }
  testthat::expect_error(guard_capture_table(x, digits = 0), 'digits')
  testthat::expect_error(guard_capture_table(x, digits = 23), 'digits')
  testthat::expect_error(guard_capture_table(x, max_rows = 2^31), 'max_rows')
  for (bad in list(1, TRUE, character(), NA_character_, '', '  ', c('a', 'b'), matrix('title'))) {
    testthat::expect_error(guard_capture_table(x, title = bad), 'title')
  }
  testthat::expect_true(length(guard_capture_table(x, digits = 1)) > 0L)
  testthat::expect_true(length(guard_capture_table(x, digits = 22)) > 0L)
  for (ok in list(array(3), matrix(3))) {
    testthat::expect_identical(guard_capture_table(x, digits = ok), guard_capture_table(x, digits = 3))
  }
})

testthat::test_that('local seeds validate before mutation and restore RNG state even on error', {
  gllvmTMB:::.gllvmTMB_local_seed(812L)
  previous <- .Random.seed
  for (bad in list('a', list(1), NA_integer_, NA_real_, NaN, Inf, -Inf, 2^31, -2^31, c(1, 2))) {
    testthat::expect_error(guard_seed_draw(bad), 'seed')
    testthat::expect_identical(.Random.seed, previous)
  }
  ## Values set.seed() accepts give the stream set.seed() gives.
  for (ok in list('42', '1.5', 1.5, -1.5, TRUE, FALSE, factor('5'), matrix(1))) {
    set.seed(ok)
    expected <- stats::runif(4)
    assign('.Random.seed', previous, envir = globalenv())
    testthat::expect_identical(guard_seed_draw(ok), expected)
    testthat::expect_identical(.Random.seed, previous)
  }
  testthat::expect_identical(guard_seed_draw(42L), guard_seed_draw(42))
  testthat::expect_identical(guard_seed_draw(-10), guard_seed_draw(-10L))
  testthat::expect_identical(guard_seed_draw(0), guard_seed_draw(0L))
  testthat::expect_identical(guard_seed_draw(.Machine$integer.max), guard_seed_draw(.Machine$integer.max))
  testthat::expect_identical(.Random.seed, previous)
  fail <- function() {
    gllvmTMB:::.gllvmTMB_local_seed(11L)
    stats::runif(3)
    gllvmTMB:::.gllvmTMB_local_seed(Inf)
  }
  testthat::expect_error(fail(), 'seed')
  testthat::expect_identical(.Random.seed, previous)
  for (empty in list(NULL, integer(), numeric(), character(), list())) {
    testthat::expect_null(gllvmTMB:::.gllvmTMB_local_seed(empty))
    testthat::expect_identical(.Random.seed, previous)
  }
})

testthat::test_that('local seeds remove a temporary RNG state when none existed', {
  gllvmTMB:::.gllvmTMB_local_seed(914L)
  rm('.Random.seed', envir = globalenv())
  x <- guard_seed_draw(1L)
  testthat::expect_false(exists('.Random.seed', envir = globalenv(), inherits = FALSE))
  y <- guard_seed_draw(1L)
  testthat::expect_false(exists('.Random.seed', envir = globalenv(), inherits = FALSE))
  testthat::expect_identical(x, y)
})

testthat::test_that('jitter counts and scale are guarded and deterministic', {
  jitter <- gllvmTMB:::.gllvmTMB_jitter_offsets
  gllvmTMB:::.gllvmTMB_local_seed(710L)
  previous <- .Random.seed
  for (bad in list(NULL, '1', TRUE, numeric(), NA_real_, NaN, Inf, 1.5, 2^31, c(1, 2), matrix(1))) {
    testthat::expect_error(jitter(bad, 2, 0.1), 'n')
    testthat::expect_error(jitter(2, bad, 0.1), 'len')
  }
  for (bad in c(-1, -Inf)) testthat::expect_error(jitter(2, bad, 0.1), 'len')
  testthat::expect_identical(jitter(-1, 2, 0.1), list())
  testthat::expect_identical(jitter(0L, 2, sd = NULL), list())
  for (bad in list(NULL, '1', TRUE, numeric(), NA_real_, NaN, Inf, -Inf, -0.1, c(1, 2))) {
    testthat::expect_error(jitter(2, 3, bad), 'sd')
  }
  testthat::expect_error(jitter(1, 2, 1, seed = 'bad'), 'seed')
  testthat::expect_identical(.Random.seed, previous)
  testthat::expect_identical(jitter(0, 2, 0.1), list())
  testthat::expect_identical(jitter(2, 0, 0.1), list(numeric(), numeric()))
  testthat::expect_identical(jitter(2, 3, 0), list(numeric(3), numeric(3)))
  offsets <- jitter(3, 4, 0.2)
  testthat::expect_length(offsets, 3L)
  testthat::expect_identical(lengths(offsets), rep(4L, 3))
  testthat::expect_true(all(is.finite(unlist(offsets))))
  testthat::expect_identical(offsets, jitter(3L, 4L, 0.2, seed = 1331L))
  testthat::expect_false(identical(offsets, jitter(3, 4, 0.2, seed = 42L)))
  testthat::expect_identical(.Random.seed, previous)
  expected <- function() {
    gllvmTMB:::.gllvmTMB_local_seed(1331L)
    lapply(seq_len(3), function(i) stats::rnorm(4, sd = 0.2))
  }
  testthat::expect_identical(offsets, expected())
  testthat::expect_identical(.Random.seed, previous)
})

testthat::test_that('a plain control list still fits', {
  set.seed(2243)
  d <- expand.grid(unit = factor(1:20), trait = factor(c('a', 'b', 'c')), rep = 1:3)
  d$obs <- factor(paste(d$unit, d$rep))
  d$value <- stats::rnorm(nrow(d))
  fit <- function(control) {
    suppressMessages(suppressWarnings(gllvmTMB::gllvmTMB(
      value ~ 0 + trait + indep(0 + trait | unit) + indep(0 + trait | obs),
      data = d, trait = 'trait', unit = 'unit', unit_obs = 'obs', control = control
    )))
  }
  empty <- fit(list())
  one <- fit(gllvmTMB::gllvmTMBcontrol(n_init = 1L))
  testthat::expect_equal(empty$opt$objective, one$opt$objective, tolerance = 1e-6)
  boxed <- fit(list(n_init = 2, init_jitter = array(0.1)))
  testthat::expect_equal(boxed$opt$objective, one$opt$objective, tolerance = 1e-6)
  testthat::expect_identical(
    gllvmTMB::extract_communality(empty, level = array('unit'), method = array('wald')),
    gllvmTMB::extract_communality(empty)
  )

  ## A non-finite entry in the report does not stop summary() or the ICC.
  empty$report$sd_B[1] <- NaN
  s <- summary(empty)
  testthat::expect_true(is.nan(s$Sigma_B$Sigma_B[1, 1]))
  testthat::expect_true(is.na(s$ICC_site[[1]]))
  testthat::expect_true(all(is.finite(s$ICC_site[-1])))
})
