guard_cutpoint_fit <- function() {
  structure(list(
    data = data.frame(trait = factor(c('a', 'b', 'c'), levels = c('b', 'a', 'c'))),
    trait_col = 'trait',
    tmb_data = list(
      family_id_vec = c(14L, 0L, 20L),
      n_ordinal_cuts_per_trait = c(2L, 0L, 1L),
      ordinal_offset_per_trait = c(0L, -1L, 2L)
    ),
    report = list(ordinal_cutpoints = c(0.4, 1.2, 0.7))
  ), class = 'gllvmTMB_multi')
}

guard_boot <- function() {
  structure(list(
    point_est = list(ICC_site = c(b = 0.6, a = 0.3)),
    ci_lower = list(ICC_site = c(a = 0.1, b = 0.4)),
    ci_upper = list(ICC_site = c(b = 0.8, a = 0.5)),
    n_boot = 100L, n_failed = 2L, conf = 0.9,
    ci_method = 'percentile', link_residual = 'default'
  ), class = 'bootstrap_Sigma')
}

guard_sim <- function(z = matrix(c(3, -2, 1, 4), 2L,
                                  dimnames = list(c('s2', 's1'), c('LV1', 'LV2')))) {
  structure(list(truth = list(z_B = z, z_W = matrix(1:3, 3L, 1L))),
            class = 'gllvmTMB_site_trait_sim')
}

test_that('ordinal cutpoints preserve trait order, zero-based offsets and empty schema', {
  fit <- guard_cutpoint_fit()
  out <- extract_cutpoints(fit, quiet = TRUE)
  expect_identical(names(out), c('trait', 'cutpoint_index', 'cutpoint_label',
                                 'tau_estimate', 'tau_se'))
  expect_identical(out$trait, c('b', 'b', 'c'))
  expect_identical(out$cutpoint_index, c(2L, 3L, 2L))
  expect_identical(out$cutpoint_label, c('cutpoint_2', 'cutpoint_3', 'cutpoint_2'))
  expect_equal(out$tau_estimate, c(0.4, 1.2, 0.7))
  expect_identical(out$tau_se, rep(NA_real_, 3L))
  fit$tmb_data$ordinal_offset_per_trait <- c(1L, -1L, 0L)
  expect_equal(extract_cutpoints(fit, quiet = TRUE)$tau_estimate, c(1.2, 0.7, 0.4))
  fit$tmb_data$family_id_vec <- rep(0L, 3L)
  empty <- extract_cutpoints(fit)
  expect_identical(empty, out[FALSE, ])
  fit$tmb_data$family_id_vec[1L] <- 14L
  fit$tmb_data$n_ordinal_cuts_per_trait <- integer(3L)
  ## Only binary ordinal traits: the report carries an unused entry.
  fit$report$ordinal_cutpoints <- 0
  expect_identical(extract_cutpoints(fit, quiet = TRUE), empty)
  fit$report$ordinal_cutpoints <- NULL
  expect_identical(extract_cutpoints(fit), empty)
})

test_that('ordinal metadata cannot silently truncate, recycle or index outside the report', {
  for (counts in list(NULL, c(1, 2), c(2, 0, NA), c(2, 0, Inf),
                      c(1.5, 0, 1.5), c(-1, 0, 4), c('2', '0', '1'),
                      c(2, 0, 2), c(.Machine$integer.max + 1, 0, 1))) {
    fit <- guard_cutpoint_fit()
    fit$tmb_data$n_ordinal_cuts_per_trait <- counts
    expect_error(extract_cutpoints(fit, quiet = TRUE), 'Supply')
  }
  for (offsets in list(NULL, c(0, 2), c(0, 0, 1), c(0, 0, 3),
                       c(-1, 0, 2), c(0, 0, NA), c(0, 0, 1.5), c(0, 0, Inf))) {
    fit <- guard_cutpoint_fit()
    fit$tmb_data$ordinal_offset_per_trait <- offsets
    expect_error(extract_cutpoints(fit, quiet = TRUE), 'Supply')
  }
  for (tau in list(NULL, c(1, 2), c(1, 2, 3, 4), c(1, NA, 3),
                   c(1, NaN, 3), c(1, Inf, 3), letters[1:3])) {
    fit <- guard_cutpoint_fit()
    fit$report$ordinal_cutpoints <- tau
    expect_error(extract_cutpoints(fit, quiet = TRUE), 'Supply')
  }
  fit <- guard_cutpoint_fit()
  fit$data$trait <- as.character(fit$data$trait)
  expect_error(extract_cutpoints(fit, quiet = TRUE), 'trait labels')
})

test_that('cutpoint SE extraction tolerates missing rows and unusable uncertainty', {
  fit <- guard_cutpoint_fit()
  fit$sd_report <- list()
  adr <- cbind(Estimate = 1:4, `Std. Error` = c(0.1, 99, Inf, -1))
  rownames(adr) <- c('ordinal_cutpoints', 'other', 'ordinal_cutpoints', 'ordinal_cutpoints')
  # summary is inherited from base, not bound in the package namespace.
  extract_cutpoints <- extract_cutpoints
  environment(extract_cutpoints) <- list2env(
    list(summary = function(object, ...) adr),
    parent = environment(extract_cutpoints)
  )
  expect_identical(extract_cutpoints(fit)$tau_se, c(0.1, NA_real_, NA_real_))
  adr <- adr[-1L, , drop = FALSE]
  expect_true(all(is.na(extract_cutpoints(fit)$tau_se)))
  adr <- matrix(1:3, ncol = 1L, dimnames = list(rep('ordinal_cutpoints', 3L), 'Estimate'))
  expect_true(all(is.na(extract_cutpoints(fit)$tau_se)))
})

test_that('simulation scores preserve values, axis and unit ordering, and absent levels', {
  sim <- guard_sim()
  expect_identical(extract_latent_scores(sim), sim$truth$z_B)
  expect_identical(extract_latent_scores(sim, NULL), sim$truth$z_B)
  singleton <- matrix(0.25, 1L, 1L)
  expect_identical(extract_latent_scores(guard_sim(singleton)), singleton)
  expect_identical(extract_latent_scores(sim, 'unit'), sim$truth$z_B)
  expect_identical(extract_latent_scores(sim, 'unit_obs'), sim$truth$z_W)
  expect_identical(extract_latent_scores(sim, 'unit_o'), sim$truth$z_W)
  expect_identical(suppressWarnings(extract_latent_scores(sim, 'B')), sim$truth$z_B)
  expect_identical(suppressWarnings(extract_latent_scores(sim, 'W')), sim$truth$z_W)
  sim$truth$z_W <- NULL
  sim$truth$z_W_other <- matrix(9, 1L, 1L)
  expect_null(extract_latent_scores(sim, 'unit_obs'))
  expect_null(extract_latent_scores(guard_sim(NULL)))
  expect_error(extract_latent_scores(1), 'Pass a fitted')
})

test_that('malformed latent score matrices and ambiguous levels fail explicitly', {
  for (z in list(1:3, matrix(letters[1:2]), matrix(NA_real_), matrix(NaN),
                 matrix(Inf), array(1:4, c(2L, 2L, 1L)))) {
    expect_error(extract_latent_scores(guard_sim(z)), 'finite numeric matrix')
  }
  for (nm in list(c('a', 'a'), c('a', ''), c('a', NA_character_))) {
    z <- diag(2)
    rownames(z) <- nm
    expect_error(extract_latent_scores(guard_sim(z)), 'unique')
    expect_error(extract_latent_scores(guard_sim(t(z))), 'unique')
  }
  for (level in list(NA_character_, 1L, FALSE, '', 'u', 'unknown',
                     character(), c('unit_obs', 'unit'))) {
    expect_error(extract_latent_scores(guard_sim(), level), 'should be one of')
  }
  sim <- guard_sim()
  sim$truth <- 1
  expect_error(extract_latent_scores(sim), 'truth')
  sim <- guard_sim()
  names(sim) <- 'truth_backup'
  expect_error(extract_latent_scores(sim), 'truth')
})

test_that('numeric Matrix scores retain their class and dimensions', {
  skip_if_not_installed('Matrix')
  z <- Matrix::Matrix(matrix(c(1, 0, 0, 2), 2L), sparse = TRUE)
  expect_identical(extract_latent_scores(guard_sim(z)), z)
  z[1L, 1L] <- Inf
  expect_error(extract_latent_scores(guard_sim(z)), 'finite numeric matrix')
})

test_that('fitted and VA scores delegate to innovation ordination without reordering', {
  z <- guard_sim()$truth$z_B
  local_mocked_bindings(
    extract_ordination = function(x, level, component) {
      expect_identical(component, 'innovation')
      if (level == 'unit_obs') return(NULL)
      list(scores = z)
    }, .package = 'gllvmTMB'
  )
  for (cls in c('gllvmTMB_multi', 'gllvmTMB_va')) {
    fit <- structure(list(), class = cls)
    expect_identical(extract_latent_scores(fit), z)
    expect_null(extract_latent_scores(fit, 'unit_obs'))
    expect_error(extract_latent_scores(fit, NA_character_), 'should be one of')
  }
  z[1L] <- Inf
  expect_error(extract_latent_scores(fit), 'finite numeric matrix')
})

test_that('stored bootstrap aligns names, retains metadata and supports missing bounds', {
  b <- guard_boot()
  out <- extract_repeatability(b)
  expect_identical(names(out), c('trait', 'R', 'lower', 'upper', 'method'))
  expect_identical(out$trait, c('b', 'a'))
  expect_equal(out$R, c(0.6, 0.3))
  expect_equal(out$lower, c(0.4, 0.1))
  expect_equal(out$upper, c(0.8, 0.5))
  expect_identical(out$method, rep('bootstrap', 2L))
  expect_identical(attr(out, 'bootstrap')$conf, 0.9)
  expect_match(attr(out, 'notes'), 'n_failed = 2')
  b$ci_lower <- NULL
  b$ci_upper$ICC_site <- c(NA_real_, 0.5)
  out <- extract_repeatability(b)
  expect_identical(out$lower, rep(NA_real_, 2L))
  expect_identical(out$upper, c(NA_real_, 0.5))
  b$point_est$ICC_site <- c(0, 1)
  b$ci_upper <- NULL
  expect_identical(extract_repeatability(b)$trait, c('trait_1', 'trait_2'))
  expect_error(extract_repeatability(b, method = 'profile'),
               class = 'gllvmTMB_repeatability_profile_withdrawn')
})

test_that('bootstrap summaries use exact fields and accept singleton matrices', {
  b <- guard_boot()
  b$point_est <- list(ICC_site_other = c(b = 0.6, a = 0.3))
  expect_error(extract_repeatability(b), class = 'gllvmTMB_invalid_bootstrap_Sigma')
  b <- guard_boot()
  b$ci_lower <- list(ICC_site_other = c(b = 0.4, a = 0.1))
  expect_identical(extract_repeatability(b)$lower, rep(NA_real_, 2L))
  b <- guard_boot()
  b$point_est$ICC_site <- matrix(0.5)
  b$ci_lower$ICC_site <- matrix(0.2)
  b$ci_upper$ICC_site <- matrix(0.8)
  out <- extract_repeatability(b)
  expect_identical(out$trait, 'trait_1')
  expect_identical(out$R, 0.5)
  expect_identical(out$lower, 0.2)
  expect_identical(out$upper, 0.8)
  expect_identical(.repeatability_from_bootstrap(b, fit_traits = 'a')$trait, 'a')
})

test_that('bootstrap rejects malformed estimates, ambiguous names and invalid bounds', {
  bad_class <- 'gllvmTMB_invalid_bootstrap_Sigma'
  for (pe in list(NULL, numeric(), c(NA, 0.5), c(NaN, 0.5), c(Inf, 0.5),
                  c(-0.1, 0.5), c(1.1, 0.5), c('a', 'b'), matrix(c(0.2, 0.4)),
                  c(a = 0.2, a = 0.4), setNames(c(0.2, 0.4), c('a', '')),
                  setNames(c(0.2, 0.4), c('a', NA_character_)))) {
    b <- guard_boot()
    b$point_est$ICC_site <- pe
    expect_error(extract_repeatability(b), class = bad_class)
  }
  for (field in c('ci_lower', 'ci_upper')) {
    for (bound in list(0.1, c(0.2, 0.3, 0.4), c(Inf, 0.1),
                       c('a', 'b'), matrix(c(0.1, 0.2)), c(a = 0.1, a = 0.2),
                       c(a = 0.1, c = 0.2),
                       setNames(c(0.1, 0.2), c('a', NA_character_)))) {
      b <- guard_boot()
      b[[field]]$ICC_site <- bound
      expect_error(extract_repeatability(b), class = bad_class)
    }
    b <- guard_boot()
    b[[field]] <- 1
    expect_error(extract_repeatability(b), class = bad_class)
  }
  ## Named bounds are matched to the estimates; a bound for another trait is unused.
  b <- guard_boot()
  expected <- extract_repeatability(b)
  b$ci_lower$ICC_site <- c(c = 0.3, b$ci_lower$ICC_site)
  expect_equal(extract_repeatability(b), expected)
  b <- guard_boot()
  b$ci_lower$ICC_site['a'] <- 0.9
  expect_error(extract_repeatability(b), 'ordered confidence bounds', class = bad_class)
})

test_that('fresh bootstrap aligns point estimates and positional bounds together', {
  b <- guard_boot()
  b$ci_lower$ICC_site <- c(0.4, 0.1)
  out <- .repeatability_from_bootstrap(b, fit_traits = c('a', 'b'))
  expect_identical(out$trait, c('a', 'b'))
  expect_equal(out$R, c(0.3, 0.6))
  expect_equal(out$lower, c(0.1, 0.4))
  expect_equal(out$upper, c(0.5, 0.8))
  expect_null(attr(out, 'bootstrap'))
  expect_null(attr(out, 'notes'))
  expect_error(.repeatability_from_bootstrap(b, fit_traits = c('a', 'c')),
               class = 'gllvmTMB_invalid_bootstrap_Sigma')
  b$point_est$ICC_site <- unname(b$point_est$ICC_site)
  expect_equal(.repeatability_from_bootstrap(b, fit_traits = c('b', 'a'))$R, c(0.6, 0.3))
})

test_that('repeatability rejects invalid active confidence and simulation parameters', {
  fit <- guard_cutpoint_fit()
  for (level in list(NULL, numeric(), c(0.9, 0.95), NA_real_, NaN, Inf, -Inf,
                     0, 1, -0.1, 1.1, '0.95', TRUE, matrix(0.95))) {
    expect_error(extract_repeatability(fit, level = level), 'confidence level')
  }
  for (n in list(NULL, numeric(), c(2, 3), NA_real_, NaN, Inf, 0, -1, 1.5,
                 .Machine$integer.max + 1, '10', TRUE, matrix(5))) {
    expect_error(extract_repeatability(fit, method = 'bootstrap', nsim = n), 'nsim')
  }
})

test_that('Wald repeatability checks dimensions and remains finite near confidence one', {
  fit <- guard_cutpoint_fit()
  fit$sd_report <- list(cov.fixed = matrix(0.04, 1L, 1L), pdHess = TRUE)
  fit$tmb_obj <- list(env = list(last.par.best = 0, random = integer()),
                      report = function(par) list(sd_B = rep(exp(par), 3L), sd_W = rep(1, 3L)))
  local_mocked_bindings(
    .confint_require_sdreport = function(...) NULL,
    .gllvmTMB_mspl_assert_inference = function(...) NULL,
    .gllvmTMB_require_unweighted_inference = function(...) NULL,
    link_residual_per_trait = function(...) numeric(3L),
    .icc_observation_residual = function(...) numeric(3L),
    .package = 'gllvmTMB'
  )
  out <- extract_repeatability(fit)
  expect_equal(out$R, rep(0.5, 3L))
  expect_equal(out$lower, rep(plogis(-qnorm(0.975) * 0.4), 3L), tolerance = 1e-7)
  expect_equal(out$upper, 1 - out$lower, tolerance = 1e-7)
  fit$sd_report$cov.fixed[,] <- 0
  out <- extract_repeatability(fit, level = 1 - .Machine$double.eps / 2)
  expect_identical(out$lower, out$R)
  expect_identical(out$upper, out$R)
  for (cov in list(diag(2), 0.04)) {
    fit$sd_report$cov.fixed <- cov
    expect_error(extract_repeatability(fit), 'matches the fixed parameters')
  }
  for (cov in list(matrix(NA_real_), matrix(NaN), matrix(NA))) {
    fit$sd_report$cov.fixed <- cov
    out <- extract_repeatability(fit)
    expect_equal(out$R, rep(0.5, 3L))
    expect_true(all(is.na(out$lower)) && all(is.na(out$upper)))
  }
  fit$sd_report$cov.fixed <- matrix(0.04)
  fit$tmb_obj$report <- function(par) list(sd_B = 1, sd_W = rep(1, 3L))
  expect_error(extract_repeatability(fit), 'variance components')
  fit$tmb_obj$report <- function(par) list(
    sd_B = matrix(rep(exp(par), 3L), ncol = 1L),
    sd_W = matrix(1, nrow = 1L, ncol = 3L)
  )
  expect_identical(extract_repeatability(fit)$R, rep(0.5, 3L))
  fit$tmb_obj$report <- function(par) list(
    sd_B = array(1, c(3L, 1L, 1L)), sd_W = rep(1, 3L)
  )
  expect_error(extract_repeatability(fit), 'variance components')
  if (requireNamespace('Matrix', quietly = TRUE)) {
    fit$sd_report$cov.fixed <- Matrix::Matrix(matrix(0.04), sparse = TRUE)
    fit$tmb_obj$report <- function(par) list(
      Lambda_B = Matrix::Matrix(matrix(rep(exp(par), 3L), ncol = 1L), sparse = TRUE),
      sd_W = rep(1, 3L)
    )
    expect_equal(extract_repeatability(fit)$R, rep(0.5, 3L))
    fit$sd_report$cov.fixed <- matrix(0.04)
  }
  fit$tmb_obj$report <- function(par) list(sd_B = rep(0, 3L), sd_W = rep(1, 3L))
  expect_error(extract_repeatability(fit), 'vB > 0')
  fit$tmb_obj$report <- function(par) list(sd_B = rep(1e200, 3L), sd_W = rep(1, 3L))
  expect_error(extract_repeatability(fit), 'both finite')
})
