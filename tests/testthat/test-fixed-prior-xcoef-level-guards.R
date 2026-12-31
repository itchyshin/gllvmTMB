# Regression tests for fixed priors, structural-zero maps, and level aliases.
# All fixtures are synthetic; no model fitting or compiled objectives are needed.

fp_guard_table <- function() {
  data.frame(coefficient = c('a', 'b'), mean = c(0, 1), sd = c(1, 2),
             stringsAsFactors = FALSE)
}

fp_guard_general <- function() {
  x <- fp_guard_table()
  x$distribution <- c('normal', 'student_t')
  x$df <- c(NA_real_, 4)
  x
}

fp_guard_resolve <- function(x, design = c('a', 'b')) {
  .gllvmTMB_resolve_fixed_priors(x, design)
}

fp_guard_object <- function() {
  list(par = c(b_fix = 1, other = 7, b_fix = 3),
       fn = function(p, ...) sum(p^2) / 2,
       gr = function(p, ...) p,
       he = function(p, ...) diag(length(p)))
}

fp_guard_surface <- function(...) {
  args <- list(priors = fp_guard_table(),
               data = list(weights_i = c(1, 1), is_y_observed = c(1L, 1L)),
               family_id = c(0L, 0L), link_id = 0L,
               Xcoef_fixed = NULL, known_V = NULL, lambda_constraint = NULL)
  supplied <- list(...)
  args[names(supplied)] <- supplied
  do.call(.gllvmTMB_fixed_prior_surface, args)
}

test_that('fixed prior construction preserves calibration and exact coefficient labels', {
  p <- fixed_effect_priors('logit', intercepts = c(first = 'trait a'),
                           slopes = c(second = 'traitb:x'), standardized = TRUE,
                           intercept_scale = 2, slope_scale = 3,
                           additional_variance = 0.5)
  expect_identical(names(p), c('coefficient', 'mean', 'sd'))
  expect_identical(p$coefficient, c('trait a', 'traitb:x'))
  expect_equal(p$mean, c(0, 0))
  expect_equal(p$sd, c(2, 3) * sqrt(pi^2 / 3 + 0.5))
  cal <- attr(p, 'calibration')
  expect_equal(cal$residual_variance, pi^2 / 3)
  expect_equal(cal$additional_variance, 0.5)
  expect_false(cal$predictors_rescaled)
  expect_equal(cal$continuous_predictor_sd, 0.5)
  expect_equal(fixed_effect_priors('probit', slopes = 'x', standardized = TRUE)$sd, 1)
  expect_equal(fixed_effect_priors('probit', intercepts = 'x', standardized = TRUE,
                                   intercept_scale = 2L)$sd, 2)
  p <- fixed_effect_priors('probit', intercepts = c(tag = 'a', tag = 'b'),
                           standardized = TRUE)
  expect_identical(p$coefficient, c('a', 'b'))
})

test_that('fixed prior construction rejects malformed link and standardization inputs', {
  for (x in list(NULL, character(), NA_character_, '', 'LOGIT', c('logit', 'probit'),
                 1, factor('logit'), matrix('logit'))) {
    expect_error(fixed_effect_priors(x, 'a', standardized = TRUE), 'link')
  }
  for (x in list(NULL, FALSE, NA, 1, 'TRUE', logical(), c(TRUE, TRUE), matrix(TRUE))) {
    expect_error(fixed_effect_priors('logit', 'a', standardized = x), 'standardized')
  }
})

test_that('fixed prior coefficient groups are exact nonblank disjoint vectors', {
  construct <- function(i, s = character()) {
    fixed_effect_priors('probit', intercepts = i, slopes = s, standardized = TRUE)
  }
  for (x in list(NULL, character(), NA_character_, '', ' \t ', 1, factor('a'),
                 list('x'), matrix('a'), c('a', 'a'), c('a', NA_character_))) {
    expect_error(construct(x), 'distinct')
    expect_error(construct(character(), x), 'distinct')
  }
  expect_error(construct('a', 'a'), 'distinct')
  expect_identical(construct(' a ', 'a')$coefficient, c(' a ', 'a'))
})

test_that('prior scale and variance checks reject malformed scalars and overflow', {
  make <- function(...) fixed_effect_priors('logit', 'a', 'b', TRUE, ...)
  for (x in list(NULL, numeric(), NA_real_, NaN, Inf, -Inf, -1, FALSE, '1',
                 c(1, 2), matrix(1))) {
    expect_error(make(intercept_scale = x), 'scales')
    expect_error(make(slope_scale = x), 'scales')
    if (!identical(x, matrix(1))) {
      expect_error(make(additional_variance = x), 'variance')
    }
  }
  expect_error(make(intercept_scale = 0), 'scales')
  expect_error(make(slope_scale = 0), 'scales')
  expect_equal(make(additional_variance = 0)$sd, rep(pi / sqrt(3), 2))
  expect_error(make(intercept_scale = .Machine$double.xmax), 'overflow')
  expect_error(make(slope_scale = 1e-200), 'precision')
  expect_error(make(slope_scale = 1e200), 'precision')
})

test_that('prior resolution preserves row ordering, subsets, and disabled rows', {
  expect_null(fp_guard_resolve(NULL, NULL))
  p <- fp_guard_table()
  p$sd[1] <- Inf
  r <- fp_guard_resolve(p[c('sd', 'coefficient', 'mean')], c('b', 'other', 'a'))
  expect_identical(r$index, c(3L, 1L))
  expect_identical(attr(r, 'n_coefficients'), 3L)
  expect_identical(r$sd, c(Inf, 2))
  expect_identical(fp_guard_resolve(p[1, , drop = FALSE], c('a', 'b', 'b'))$index, 1L)
  expect_identical(fp_guard_resolve(fp_guard_general())$distribution,
                   c('normal', 'student_t'))
})

test_that('prior resolution rejects invalid schemas and malformed column dimensions', {
  p <- fp_guard_table()
  for (x in list(as.list(p), as.matrix(p), p['sd'], transform(p, extra = 1),
                 transform(p, distribution = 'normal'), transform(p, df = 1))) {
    expect_error(fp_guard_resolve(x), 'data.frame')
  }
  for (bad in list(c('coefficient', 'mean', 'mean'),
                   c('coefficient', 'mean', NA_character_),
                   c('coefficient', 'mean', 'sd', NA_character_))) {
    x <- if (length(bad) == 3L) p else transform(p, extra = 1)
    names(x) <- bad
    expect_error(fp_guard_resolve(x), 'data.frame')
  }
  expect_null(fp_guard_resolve(p[0, , drop = FALSE]))
  for (nm in names(fp_guard_general())) {
    x <- fp_guard_general()
    x[[nm]] <- matrix(x[[nm]], ncol = 1L)
    expect_error(fp_guard_resolve(x), 'one value')
  }
  x <- unclass(p)
  x$mean <- 0
  class(x) <- 'data.frame'
  expect_error(fp_guard_resolve(x), 'one value')
})

test_that('prior names must match exactly one valid design column', {
  p <- fp_guard_table()
  for (design in list(NULL, 1:2, factor(c('a', 'b')), matrix(c('a', 'b')),
                      c('a', 'b', NA_character_), c('a', 'b', ''), c('a', 'b', '  '))) {
    expect_error(fp_guard_resolve(p, design), 'column names')
  }
  for (design in list(character(), 'a', c('a', 'b', 'a'))) {
    expect_error(fp_guard_resolve(p, design), 'distinct column')
  }
  for (bad in list(c('a', 'a'), c('a', NA_character_), c('a', ''), c('a', '  '),
                   c('a', 'missing'), factor(c('a', 'b')), 1:2)) {
    x <- p
    x$coefficient <- bad
    expect_error(fp_guard_resolve(x), 'distinct column')
  }
})

test_that('prior numeric columns distinguish disabled rows from invalid numbers', {
  for (v in list(NA_real_, NaN, Inf, -Inf, '1', TRUE)) {
    x <- fp_guard_table()
    x$mean <- v
    expect_error(fp_guard_resolve(x), 'mean')
  }
  for (v in list(NA_real_, NaN, -Inf, 0, -1, '1', TRUE)) {
    x <- fp_guard_table()
    x$sd <- v
    expect_error(fp_guard_resolve(x), 'sd')
  }
  for (v in c(1e-200, 1e200)) {
    x <- fp_guard_table()
    x$sd <- v
    expect_error(fp_guard_resolve(x), 'precision')
  }
  x <- fp_guard_table()
  x$sd <- Inf
  expect_true(all(is.infinite(fp_guard_resolve(x)$sd)))
})

test_that('generalized prior rows enforce distribution, df, and ridge centering', {
  for (v in list(NA_character_, '', 'Normal', 'student', factor('normal'), 1)) {
    x <- fp_guard_general()
    x$distribution <- v
    expect_error(fp_guard_resolve(x), 'distribution')
  }
  for (v in list(NA_real_, NaN, Inf, -Inf, 0, -1)) {
    x <- fp_guard_general()
    x$df[2] <- v
    expect_error(fp_guard_resolve(x), 'df')
  }
  for (v in c(NaN, Inf, -Inf, 0, 1)) {
    x <- fp_guard_general()
    x$df[1] <- v
    expect_error(fp_guard_resolve(x), 'df')
  }
  x <- fp_guard_general()
  x$df <- c('NA', '4')
  expect_error(fp_guard_resolve(x), 'df')
  x <- fp_guard_general()
  x$distribution[1] <- 'ridge'
  expect_identical(fp_guard_resolve(x)$distribution[1], 'ridge')
  x$mean[1] <- 1
  expect_error(fp_guard_resolve(x), 'zero-centered')
  x$mean[1] <- 0
  x$df[1] <- NaN
  expect_error(fp_guard_resolve(x), 'df')
})

test_that('fixed prior routing fails closed while retaining supported defaults', {
  route <- function(engine = 'tmb', estimator = 'ml', REML = FALSE, control = list()) {
    .gllvmTMB_fixed_prior_route(fp_guard_table(), engine, estimator, REML, control)
  }
  expect_null(.gllvmTMB_fixed_prior_route(NULL, 'other', 'other', TRUE, NULL))
  expect_null(route())
  expect_null(route(control = NULL))
  expect_null(route(control = list(integration = 'laplace')))
  expect_null(route(control = new.env(parent = emptyenv())))
  for (x in list(TRUE, NA, NULL, 0L, logical(), c(FALSE, FALSE), matrix(FALSE))) {
    expect_error(route(REML = x), class = 'gllvmTMB_fixed_prior_unsupported')
  }
  for (x in list('laplace', 1, list(integration = 'variational'))) {
    expect_error(route(control = x), class = 'gllvmTMB_fixed_prior_unsupported')
  }
  expect_error(route(engine = 'julia'), class = 'gllvmTMB_fixed_prior_unsupported')
  expect_error(route(estimator = 'mspl'), class = 'gllvmTMB_fixed_prior_unsupported')
})

test_that('prior inference guard retains its class and curvature opt-in', {
  expect_null(.gllvmTMB_fixed_prior_inference(list(), 'test'))
  for (nm in c('fixed_effect_priors', 'kernel_psi_sd_prior', 'residual_sd_prior')) {
    obj <- stats::setNames(list(list()), nm)
    expect_error(.gllvmTMB_fixed_prior_inference(obj, 'test'),
                 class = 'gllvmTMB_fixed_prior_inference_unsupported')
    expect_null(.gllvmTMB_fixed_prior_inference(obj, 'test', TRUE))
  }
})

test_that('prior surface validates families without silent link recycling', {
  expect_null(fp_guard_surface())
  expect_null(fp_guard_surface(data = list()))
  expect_null(fp_guard_surface(family_id = c(1L, 1L), link_id = 0L))
  expect_null(fp_guard_surface(family_id = c(1L, 1L), link_id = c(0L, 1L)))
  for (fam in list(NULL, integer(), NA_integer_, NaN, Inf, '0', c(0L, 1L), 2L)) {
    expect_error(fp_guard_surface(family_id = fam),
                 class = 'gllvmTMB_fixed_prior_unsupported')
  }
  for (link in list(NULL, integer(), NA_integer_, Inf, '0', 2L, c(0L, 1L, 0L))) {
    expect_error(fp_guard_surface(family_id = c(1L, 1L), link_id = link),
                 class = 'gllvmTMB_fixed_prior_unsupported')
  }
  expect_null(fp_guard_surface(priors = NULL, family_id = NA_integer_))
  off <- fp_guard_table()
  off$sd <- Inf
  expect_null(fp_guard_surface(priors = off, family_id = NA_integer_))
})

test_that('prior surface rejects nonunit weights, incomplete data, and unsupported flags', {
  unsupported <- 'gllvmTMB_fixed_prior_unsupported'
  for (x in list(NA_real_, NaN, Inf, -1, 0, 2, '1')) {
    expect_error(fp_guard_surface(data = list(weights_i = x)), class = unsupported)
    expect_error(fp_guard_surface(data = list(is_y_observed = x)), class = unsupported)
  }
  expect_null(fp_guard_surface(data = list(weights_i = 1, is_y_observed = TRUE)))
  for (x in list(NA, NaN, Inf, 1L, -1L, '0')) {
    expect_error(fp_guard_surface(data = list(use_temporal = x)), class = unsupported)
  }
  expect_null(fp_guard_surface(data = list(use_temporal = FALSE, use_lv_B = 0L)))
  expect_error(fp_guard_surface(data = list(use_phylo_rr = 1L)), class = unsupported)
  expect_null(fp_guard_surface(data = list(use_phylo_rr = 1L), allow_kernel_psi = TRUE))
  expect_null(fp_guard_surface(data = list(use_phylo_rr = 1L),
                               allow_kernel_psi = c(enabled = TRUE)))
  expect_error(fp_guard_surface(data = list(use_phylo_rr = 1L),
                                allow_kernel_psi = matrix(TRUE)), class = unsupported)
  expect_error(fp_guard_surface(data = list(use_phylo_diag = 1L, use_spde = 1L),
                                allow_kernel_psi = TRUE), class = unsupported)
  for (x in list(NULL, numeric(), NA_real_, NaN, Inf, -1, 1, '0', c(0, 0), matrix(0))) {
    expect_error(fp_guard_surface(n_missing_response = x), class = unsupported)
  }
  expect_null(fp_guard_surface(is_dep_B = c(dependent = FALSE)))
  for (x in list(TRUE, NA, NULL, 0L, logical(), c(FALSE, FALSE), matrix(FALSE))) {
    expect_error(fp_guard_surface(is_dep_B = x), class = unsupported)
  }
  expect_error(fp_guard_surface(Xcoef_fixed = c(a = 0)), class = unsupported)
  expect_error(fp_guard_surface(known_V = diag(2)), class = unsupported)
  expect_error(fp_guard_surface(lambda_constraint = list(NULL, 1)), class = unsupported)
  expect_null(fp_guard_surface(lambda_constraint = list(NULL, NULL)))
})

test_that('attachment rejects invalid resolved index metadata before indexing parameters', {
  obj <- fp_guard_object()
  resolved <- fp_guard_resolve(fp_guard_table())
  expect_identical(.gllvmTMB_attach_fixed_priors(obj, NULL), obj)
  off <- resolved
  off$sd <- Inf
  expect_identical(.gllvmTMB_attach_fixed_priors(obj, off), obj)
  for (idx in list(NULL, c(0, 2), c(-1, 2), c(1, 3), c(1, 1), c(1.5, 2),
                   c(NA_real_, 2), c(NaN, 2), c(Inf, 2), c('1', '2'), matrix(1:2))) {
    x <- resolved
    x$index <- idx
    expect_error(.gllvmTMB_attach_fixed_priors(obj, x), 'unmapped')
  }
  x <- resolved
  names(x)[names(x) == 'index'] <- 'index_backup'
  expect_error(.gllvmTMB_attach_fixed_priors(obj, x), 'unmapped')
  x <- resolved
  attr(x, 'n_coefficients') <- NULL
  expect_error(.gllvmTMB_attach_fixed_priors(obj, x), 'unmapped')
  x <- resolved
  attr(x, 'n_coefficients') <- 3L
  expect_error(.gllvmTMB_attach_fixed_priors(obj, x), 'unmapped')
  obj$par <- c(b_fix = 1, other = 7)
  expect_error(.gllvmTMB_attach_fixed_priors(obj, resolved), 'unmapped')
})

test_that('attached priors preserve parameter alignment, disabled rows, and derivatives', {
  obj <- fp_guard_object()
  p <- obj$par
  tab <- fp_guard_table()
  tab$sd[1] <- Inf
  resolved <- fp_guard_resolve(tab)
  penalized <- .gllvmTMB_attach_fixed_priors(obj, resolved)
  expect_identical(penalized$fixed_effect_priors$indices, 3L)
  expect_equal(penalized$fn(p), obj$fn(p) - stats::dnorm(3, 1, 2, log = TRUE))
  expect_equal(unname(penalized$gr(p)), c(1, 7, 3.5))
  expect_equal(penalized$he(p), diag(c(1, 1, 1.25)))
  expect_error(.gllvmTMB_attach_fixed_priors(penalized, resolved), 'already')
  tab <- fp_guard_general()
  tab$distribution[1] <- 'ridge'
  resolved <- fp_guard_resolve(tab, c('b', 'a'))
  penalized <- .gllvmTMB_attach_fixed_priors(obj, resolved)
  expect_identical(penalized$fixed_effect_priors$indices, c(3L, 1L))
  expect_equal(penalized$fn(p), obj$fn(p) + 4.5 - stats::dt(0, 4, log = TRUE) + log(2))
  expect_equal(unname(penalized$gr(p)), c(1, 7, 6))
  expect_equal(penalized$he(p), diag(c(1 + 5 / 16, 1, 2)))
  obj$he <- NULL
  expect_null(.gllvmTMB_attach_fixed_priors(obj, resolved)$he)
})

test_that('structural-zero maps retain null, partial, and all-fixed behavior', {
  empty <- .normalise_Xcoef_fixed(NULL, character(), REML = TRUE)
  expect_false(empty$has_fixed)
  expect_identical(empty$terms, character())
  expect_length(empty$map, 0L)
  plain <- .normalise_Xcoef_fixed(NULL, c('a', 'b'))
  expect_identical(as.integer(plain$map), 1:2)
  expect_true(all(is.na(plain$init_fixed)))
  out <- .normalise_Xcoef_fixed(c(c = 0L, a = 0L), c('a', 'b', 'c', 'd'))
  expect_identical(out$terms, c('c', 'a'))
  expect_identical(out$status, c('fixed', 'estimated', 'fixed', 'estimated'))
  expect_identical(out$init_fixed, c(0, NA_real_, 0, NA_real_))
  expect_identical(as.integer(out$map), c(NA_integer_, 1L, NA_integer_, 2L))
  expect_true(out$has_fixed)
  all_fixed <- .normalise_Xcoef_fixed(c(a = 0, b = 0), c('a', 'b'))
  expect_true(all(is.na(all_fixed$map)))
  expect_identical(all_fixed$status, rep('fixed', 2))
  expect_true(.normalise_Xcoef_fixed(c(a = 0), c('a', 'b', 'b'))$has_fixed)
})

test_that('structural-zero inputs require a nonempty named numeric vector', {
  named_matrix <- matrix(0)
  names(named_matrix) <- 'a'
  for (x in list(0, c(FALSE), c(a = FALSE), c(a = '0'), list(a = 0),
                 named_matrix)) {
    expect_error(.normalise_Xcoef_fixed(x, 'a'), 'named numeric vector')
  }
  expect_identical(.normalise_Xcoef_fixed(stats::setNames(numeric(), character()), 'a'),
                   .normalise_Xcoef_fixed(NULL, 'a'))
  for (x in list(TRUE, NA, NULL, 0, logical(), c(FALSE, FALSE), matrix(FALSE))) {
    expect_error(.normalise_Xcoef_fixed(c(a = 0), 'a', REML = x), 'REML')
  }
  for (nm in c(NA_character_, '', '  ', '\t')) {
    expect_error(.normalise_Xcoef_fixed(stats::setNames(0, nm), 'a'), 'non-empty')
  }
  expect_error(.normalise_Xcoef_fixed(c(a = 0, a = 0), 'a'), 'unique')
  expect_error(.normalise_Xcoef_fixed(c(b = 0), 'a'), 'must match')
  expect_error(.normalise_Xcoef_fixed(c(a = 0), character()), 'must match')
  expect_error(.normalise_Xcoef_fixed(c(a = 0), c('a', 'a')),
               class = 'gllvmTMB_xcoef_fixed_ambiguous')
  for (design in list(NULL, 1, factor('a'), matrix('a'), c('a', NA_character_),
                      c('a', ''), c('a', ' \t'))) {
    expect_error(.normalise_Xcoef_fixed(c(a = 0), design), 'column names')
  }
  for (v in c(NA_real_, NaN, Inf, -Inf)) {
    expect_error(.normalise_Xcoef_fixed(c(a = v), 'a'), 'finite')
  }
  for (v in c(-1, 1, .Machine$double.eps)) {
    expect_error(.normalise_Xcoef_fixed(c(a = v), 'a'), 'structural-zero')
  }
})

test_that('profile mapping handles legacy fits, constraints, and invalid metadata safely', {
  fit <- list(X_fix_names = c('a', 'b', 'c'),
              opt = list(par = c(b_fix = 1, other = 0, b_fix = 2, b_fix = 3)))
  expect_identical(.gllvmTMB_xcoef_status(fit), rep('estimated', 3))
  expect_identical(.gllvmTMB_b_fix_profile_which(fit), 1:3)
  expect_identical(.gllvmTMB_b_fix_profile_which(list()), integer())
  missing_map <- rep(NA_integer_, 3)
  for (bad in list('fixed', c('estimated', NA_character_, 'fixed'),
                   c('estimated', 'other', 'estimated'), 1:3,
                   factor(rep('estimated', 3)), matrix(rep('estimated', 3)))) {
    fit$Xcoef_fixed <- list(status = bad)
    expect_identical(.gllvmTMB_xcoef_status(fit), rep('estimated', 3))
    expect_identical(.gllvmTMB_b_fix_profile_which(fit), missing_map)
  }
  fit$Xcoef_fixed <- 1
  expect_identical(.gllvmTMB_xcoef_status(fit), rep('estimated', 3))
  expect_identical(.gllvmTMB_b_fix_profile_which(fit), missing_map)
  fit$Xcoef_fixed <- list(status = c('estimated', 'fixed', 'estimated'))
  expect_identical(.gllvmTMB_b_fix_profile_which(fit), missing_map)
  fit$opt$par <- c(b_fix = 3, other = 2, b_fix = 1)
  expect_identical(.gllvmTMB_b_fix_profile_which(fit), c(1L, NA_integer_, 2L))
  names(fit$opt$par)[2] <- NA_character_
  expect_identical(.gllvmTMB_b_fix_profile_which(fit), missing_map)
  fit$opt$par <- unname(fit$opt$par)
  expect_identical(.gllvmTMB_b_fix_profile_which(fit), missing_map)
  fit$Xcoef_fixed$status <- rep('fixed', 3)
  expect_identical(.gllvmTMB_b_fix_profile_which(fit), missing_map)
})

test_that('standard-error extraction rejects unsafe indices without coercion warnings', {
  se <- function(cv, idx = 1L) {
    .gllvmTMB_sdreport_se_index(list(sd_report = list(cov.fixed = cv)), idx)
  }
  cv <- diag(c(4, 9))
  dimnames(cv) <- list(c('a', 'b'), c('a', 'b'))
  expect_identical(se(cv, 1), 2)
  expect_identical(se(cv, 2L), 3)
  expect_identical(se(cv, c(index = 2)), 3)
  expect_identical(se(matrix(0)), 0)
  for (idx in list(NULL, integer(), NA_integer_, NaN, Inf, -Inf, -1, 0, 3, 1.5,
                   1e100, '1', TRUE, factor('1'), list(1), c(1, 2), matrix(1))) {
    expect_silent(value <- se(cv, idx))
    expect_identical(value, NA_real_)
  }
  for (bad in list(NULL, 1:4, data.frame(a = 1), matrix('4'), matrix(TRUE),
                   matrix(1, 2, 1), matrix(1, 1, 2), matrix(numeric(), 0, 0))) {
    expect_identical(se(bad), NA_real_)
  }
  for (v in c(NA_real_, NaN, Inf, -Inf, -1)) {
    expect_identical(se(matrix(v)), NA_real_)
  }
  # An unavailable variance for another parameter does not invalidate this one.
  expect_identical(se(diag(c(4, NA_real_))), 2)
  expect_identical(.gllvmTMB_sdreport_se_index(list(), 1L), NA_real_)
})

test_that('canonical and legacy level mappings are stable for named scalars', {
  direct <- c(unit = 'B', unit_slope = 'B_slope', unit_obs = 'W',
              spatial = 'spde', Omega = 'Omega', phy = 'phy', cluster = 'cluster',
              cluster2 = 'cluster2', B_slope = 'B_slope')
  for (nm in names(direct)) {
    expect_identical(.normalise_level(nm), unname(direct[[nm]]))
    expect_identical(.normalise_level(c(label = nm)), unname(direct[[nm]]))
  }
  legacy <- c(B = 'unit', B_slope = 'unit_slope', W = 'unit_obs',
              spde = 'spatial', total = 'Omega')
  for (nm in names(legacy)) {
    expect_identical(.normalise_level(c(label = nm), .skip_warn = TRUE), nm)
    expect_identical(.canonical_level_name(c(label = nm)), unname(legacy[[nm]]))
  }
  for (nm in c(unname(legacy), 'phy', 'cluster', 'cluster2')) {
    expect_identical(.canonical_level_name(c(label = nm)), nm)
  }
})

test_that('recognized one-element level matrices become plain character scalars', {
  for (nm in c('phy', 'cluster', 'cluster2', 'B_slope')) {
    expect_identical(.normalise_level(matrix(nm)), nm)
  }
  for (nm in c('B', 'W', 'spde', 'total')) {
    expect_identical(.normalise_level(matrix(nm), .skip_warn = TRUE), nm)
  }
  for (nm in c('unit', 'unit_obs', 'unit_slope', 'spatial', 'Omega',
               'phy', 'cluster', 'cluster2')) {
    expect_identical(.canonical_level_name(matrix(nm)), nm)
  }
  unknown <- matrix('unknown', dimnames = list('row', 'column'))
  expect_identical(.normalise_level(unknown), unknown)
  expect_identical(.canonical_level_name(unknown), unknown)
})

test_that('level boundary helpers preserve downstream-owned inputs', {
  for (x in list(NULL, character(), NA_character_, '', 'unknown', c(tag = 'unknown'),
                 c('B', 'W'), 1L, NA, factor('B'), list('unit'))) {
    expect_identical(.normalise_level(x), x)
    expect_identical(.canonical_level_name(x), x)
  }
})

test_that('legacy level warnings are cached by argument and alias and can be skipped', {
  withr::local_options(list(gllvmTMB.warned_level_B = NULL,
                            gllvmTMB.warned_tier_B = NULL,
                            gllvmTMB.warned_level_W = NULL))
  expect_silent(value <- .normalise_level('B', .skip_warn = TRUE))
  expect_identical(value, 'B')
  expect_null(getOption('gllvmTMB.warned_level_B'))
  expect_warning(value <- .normalise_level(c(label = 'B')),
                 class = 'lifecycle_warning_deprecated')
  expect_identical(value, 'B')
  expect_true(getOption('gllvmTMB.warned_level_B'))
  expect_silent(.normalise_level('B'))
  expect_warning(.normalise_level('B', arg_name = c(label = 'tier')),
                 class = 'lifecycle_warning_deprecated')
  expect_true(getOption('gllvmTMB.warned_tier_B'))
  expect_warning(.normalise_level('W'), class = 'lifecycle_warning_deprecated')
  expect_silent(.normalise_level('W'))
  expect_silent(.normalise_level('B_slope'))
})

test_that('legacy warning controls reject malformed values before touching options', {
  withr::local_options(list(gllvmTMB.warned_level_B = NULL))
  for (x in list(NULL, logical(), NA, 0L, 'FALSE', c(FALSE, TRUE), matrix(FALSE))) {
    expect_error(.normalise_level('B', .skip_warn = x), 'skip_warn')
  }
  for (x in list(NULL, character(), NA_character_, '', ' \t', 1L,
                 c('level', 'tier'), matrix('level'))) {
    expect_error(.normalise_level('B', arg_name = x), 'arg_name')
  }
  expect_null(getOption('gllvmTMB.warned_level_B'))
  expect_identical(.normalise_level('unit', arg_name = NULL), 'B')
})

test_that('an empty named Xcoef_fixed pins nothing, like NULL', {
  empty <- .normalise_Xcoef_fixed(stats::setNames(numeric(), character()), c('a', 'b'))
  expect_identical(empty, .normalise_Xcoef_fixed(NULL, c('a', 'b')))
})

test_that('a 1-d named array Xcoef_fixed matches the named vector', {
  x <- tapply(c(0, 0), c('a', 'c'), sum)
  expect_length(dim(x), 1L)
  expect_identical(.normalise_Xcoef_fixed(x, c('a', 'b', 'c')),
                   .normalise_Xcoef_fixed(c(a = 0, c = 0), c('a', 'b', 'c')))
})

test_that('a zero-row prior table attaches no prior', {
  for (x in list(fp_guard_table(), fp_guard_general())) {
    priors <- fp_guard_resolve(x[0, , drop = FALSE])
    expect_null(priors)
    expect_null(fp_guard_surface(priors = priors))
    obj <- fp_guard_object()
    expect_identical(.gllvmTMB_attach_fixed_priors(obj, priors), obj)
  }
})

test_that('a 1 x 1 matrix additional_variance gives the scalar SDs', {
  make <- function(v, ...) fixed_effect_priors('logit', 'a', standardized = TRUE,
                                               additional_variance = v, ...)
  expect_identical(make(matrix(0.5))$sd, make(0.5)$sd)
})

test_that('1-d array prior table columns, such as tapply() results, still work', {
  plain <- fp_guard_table()
  arrayed <- plain
  for (nm in names(arrayed)) arrayed[[nm]] <- array(plain[[nm]], nrow(plain))
  expect_length(dim(arrayed$sd), 1L)
  got <- fp_guard_resolve(arrayed)
  ref <- fp_guard_resolve(plain)
  expect_identical(got$index, ref$index)
  expect_identical(as.vector(got$sd), ref$sd)
})
