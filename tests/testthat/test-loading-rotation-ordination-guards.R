test_that('rotation preserves predictors, ordering and anchor conventions', {
  L <- rbind(a = c(-1, 0), b = c(-0.8, 0.2),
             c = c(0.1, -1.4), d = c(0.3, -1), e = c(0, 0))
  Z <- matrix(c(1, 2, -1, 0.4, -0.5, 1), 3, 2)
  fit <- structure(list(), class = 'gllvmTMB_multi')
  local_mocked_bindings(
    extract_ordination = function(...) list(loadings = L, scores = Z),
    .package = 'gllvmTMB'
  )
  for (method in c('varimax', 'promax', 'none')) {
    out <- rotate_loadings(fit, method = method)
    expect_equal(unname(out$Lambda), unname(L %*% out$T), tolerance = 1e-10)
    expect_equal(out$scores %*% t(out$Lambda), Z %*% t(L), tolerance = 1e-10)
    expect_equal(as.numeric(out$Lambda['e', ]), c(0, 0))
    if (method != 'none') {
      expect_true(all(diff(out$axis_variance) <= 0))
      expect_true(all(out$Lambda[cbind(match(out$anchor_traits, rownames(L)), 1:2)] >= 0))
    }
    if (method == 'varimax') {
      expect_equal(tcrossprod(out$Lambda), tcrossprod(L), tolerance = 1e-10)
    }
  }
  raw <- rotate_loadings(fit, method = 'none', order_axes = NA)
  expect_identical(raw$Lambda, L)
  expect_identical(raw$scores, Z)
  expect_equal(raw$T, diag(2))
  expect_equal(rotate_loadings(fit, anchor_traits = c('', NA_character_))$Lambda,
               rotate_loadings(fit)$Lambda)
  anchored <- rotate_loadings(fit, anchor_traits = c('a', 'c'))
  expect_identical(anchored$anchor_traits, c('a', 'c'))
  expect_true(anchored$Lambda['a', 1] >= 0 && anchored$Lambda['c', 2] >= 0)
  for (bad in list(NA, 1, 'TRUE', logical(), c(TRUE, FALSE), matrix(TRUE))) {
    expect_error(rotate_loadings(fit, order_axes = bad), 'order_axes')
  }
  expect_error(rotate_loadings(fit, anchor_traits = 1), 'character vector')
  expect_error(rotate_loadings(fit, anchor_traits = matrix('a')), 'character vector')
  expect_error(rotate_loadings(fit, anchor_traits = letters[1:3]), 'at most')
  expect_error(rotate_loadings(fit, anchor_traits = 'absent'), 'Unknown trait')
})

test_that('rotation handles one axis, unavailable levels and malformed reports', {
  L <- matrix(c(-3, 1), 2, dimnames = list(c('a', 'b'), NULL))
  Z <- matrix(c(1, 2), 2)
  fit <- structure(list(), class = 'gllvmTMB_multi')
  ord <- list(loadings = L, scores = Z)
  local_mocked_bindings(extract_ordination = function(...) ord, .package = 'gllvmTMB')
  one <- rotate_loadings(fit)
  expect_equal(as.numeric(one$Lambda), c(3, -1))
  expect_equal(as.numeric(one$scores), c(-1, -2))
  expect_identical(one$anchor_traits, 'a')
  ord$loadings <- unname(L)
  expect_error(rotate_loadings(fit), 'trait names')
  expect_equal(as.numeric(rotate_loadings(fit, sign_anchor = 'none')$Lambda), c(-3, 1))
  fit$trait_col <- 'trait'
  fit$data <- data.frame(trait = factor(c('a', 'b')))
  expect_identical(rotate_loadings(fit)$anchor_traits, 'a')
  ord <- list(loadings = L, scores = cbind(Z, Z))
  expect_error(rotate_loadings(fit), 'same number of axes')
  ord <- list(loadings = L, scores = Z)
  ord$scores[1] <- Inf
  expect_error(rotate_loadings(fit), 'finite numeric')
  ord <- list(loadings = matrix(0, 2, 2, dimnames = list(c('a', 'b'), NULL)), scores = diag(2))
  expect_error(rotate_loadings(fit), 'non-zero')
  expect_equal(rotate_loadings(fit, method = 'none')$axis_variance, c(0, 0))
  ord$loadings[1] <- NA_real_
  expect_error(rotate_loadings(fit), 'finite numeric')
  ord <- NULL
  expect_error(rotate_loadings(fit), 'nothing to rotate')
})

test_that('loading tables align covariance margins and preserve raw axis metadata', {
  L <- rbind(a = c(2, 0), b = c(0, 3))
  Z <- diag(2)
  S <- diag(c(4, 9))
  dimnames(S) <- list(c('a', 'b'), c('a', 'b'))
  sigma <- list(Sigma = S[2:1, , drop = FALSE])
  fit <- structure(list(), class = 'gllvmTMB_multi')
  local_mocked_bindings(
    extract_ordination = function(...) list(loadings = L, scores = Z),
    extract_Sigma = function(...) sigma,
    .package = 'gllvmTMB'
  )
  tab <- extract_rotated_loadings_table(fit, method = 'none', loading_scale = 'standardized')
  expect_identical(tab$trait, c('a', 'b', 'a', 'b'))
  expect_identical(tab$axis, rep(c('LV1', 'LV2'), each = 2))
  expect_equal(tab$loading, c(1, 0, 0, 1))
  expect_equal(tab$axis_variance, c(4, 4, 9, 9))
  expect_equal(tab$axis_share, c(4, 4, 9, 9) / 13)
  expect_false(any(tab$order_axes))
  expect_identical(attr(tab, 'gllvmTMB_rotation')$loading_scale, 'standardized')
  sigma$Sigma <- S[2:1, 2:1]
  standardize <- function() .standardize_loadings_by_total_variance(fit, L, 'unit')
  expect_equal(unname(standardize()), diag(2))
  sigma$Sigma <- unname(S)
  expect_equal(unname(standardize()), diag(2))
  sigma$Sigma <- Matrix::Matrix(S, sparse = TRUE)
  expect_equal(unname(standardize()), diag(2))
  sigma$Sigma <- diag(3)
  expect_error(standardize(), 'square total covariance')
  sigma$Sigma <- S
  rownames(sigma$Sigma) <- c('a', 'a')
  expect_error(standardize(), 'trait names')
  sigma$Sigma <- S
  colnames(sigma$Sigma) <- c('a', 'missing')
  expect_error(standardize(), 'trait names')
  for (value in list(0, -1, Inf)) {
    sigma$Sigma <- S
    sigma$Sigma[1, 1] <- value
    expect_error(standardize(), 'non-positive total variance')
  }
  sigma$Sigma[1, 1] <- NA_real_
  expect_error(standardize(), 'unavailable for trait')
  sigma <- NULL
  expect_error(standardize(), 'Sigma is unavailable')
  L[,] <- 0
  colnames(L) <- c(NA_character_, 'x')
  zero <- extract_rotated_loadings_table(fit, method = 'none')
  expect_true(all(is.na(zero$axis_share)))
  expect_identical(unique(zero$axis), c('LV1', 'LV2'))
  rownames(L) <- c('a', 'a')
  expect_error(extract_rotated_loadings_table(fit, method = 'none'), 'trait names')
})

test_that('Procrustes comparison validates names and handles constant axes', {
  A <- rbind(a = c(1, 0), b = c(0, 1), c = c(2, -1))
  B <- A[c(3, 1, 2), ] %*% matrix(c(0, 1, -1, 0), 2)
  cmp <- compare_loadings(A, B)
  expect_equal(cmp$frobenius, 0, tolerance = 1e-12)
  expect_identical(rownames(cmp$Lambda_a_rot), rownames(B))
  expect_equal(crossprod(cmp$R), diag(2), tolerance = 1e-12)
  expect_equal(cmp$cor_per_factor, c(1, 1), tolerance = 1e-12)
  expect_gt(compare_loadings(unname(A), B)$frobenius, 0)
  expect_equal(compare_loadings(A > 0, A > 0)$frobenius, 0, tolerance = 1e-12)
  expect_silent(constant <- compare_loadings(matrix(1, 3), matrix(1, 3)))
  expect_true(is.na(constant$cor_per_factor))
  expect_true(is.na(compare_loadings(matrix(1), matrix(-1))$cor_per_factor))
  tiny <- compare_loadings(matrix(1e-200), matrix(-1e-200))
  expect_equal(tiny$R, matrix(-1))
  expect_identical(tiny$frobenius, 0)
  large <- compare_loadings(matrix(1e200), matrix(2e200))
  expect_equal(large$frobenius / 1e200, 1, tolerance = 1e-12)
  small <- compare_loadings(matrix(1e-200), matrix(2e-200))
  expect_equal(small$frobenius / 1e-200, 1, tolerance = 1e-12)
  for (nm in list(c('a', 'a', 'c'), c('a', '', 'c'), c('a', NA, 'c'))) {
    bad <- A
    rownames(bad) <- nm
    expect_error(compare_loadings(bad, bad), 'row names')
  }
  expect_error(compare_loadings(A, A[, 1]), 'matrices')
  expect_error(compare_loadings(A, t(A)), 'same dimensions')
  expect_error(compare_loadings(A[0, ], A[0, ]), 'at least one row')
  expect_error(compare_loadings(A[, 0], A[, 0]), 'at least one column')
  for (bad in list(NA_real_, NaN, Inf, 'x')) {
    X <- A
    X[1] <- bad
    expect_error(compare_loadings(X, A), 'finite entries')
  }
})

test_that('fixed rotation uncertainty follows column-major covariance propagation', {
  L <- matrix(1:6, 3, 2)
  T <- matrix(c(0, 1, -1, 0), 2)
  V <- diag(1:6)
  V[1, 4] <- V[4, 1] <- 0.25
  result <- .lambda_se_after_rotation(L, V, T)
  expect_equal(result$Lambda, cbind(L[, 2], -L[, 1]))
  expect_equal(result$se_lambda, matrix(sqrt(c(4:6, 1:3)), 3))
  expect_equal(result$cov_vec[1, 4], -0.25)
  expect_equal(.lambda_se_after_rotation(L, V, diag(2))$cov_vec, V)
  sparse <- .lambda_se_after_rotation(
    Matrix::Matrix(L, sparse = TRUE), Matrix::Matrix(V, sparse = TRUE),
    Matrix::Matrix(T, sparse = TRUE)
  )
  expect_equal(sparse$Lambda, result$Lambda)
  expect_equal(sparse$cov_vec, result$cov_vec)
  expect_equal(sparse$se_lambda, result$se_lambda)
  single <- .lambda_se_after_rotation(matrix(2), matrix(0), matrix(-1))
  expect_equal(single$Lambda, matrix(-2))
  expect_equal(single$se_lambda, matrix(0))
  for (bad in list(NULL, diag(3), matrix(NA_real_, 2, 2), matrix('x', 2, 2))) {
    expect_error(.lambda_se_after_rotation(L, V, bad), 'Rotation matrix')
  }
  expect_error(.lambda_se_after_rotation(L, diag(5), T), 'covariance matrix')
  V[1, 1] <- Inf
  expect_error(.lambda_se_after_rotation(L, V, T), 'finite numeric covariance')
  expect_error(.lambda_se_after_rotation(L[, 1], diag(3), matrix(1)), 'loading matrix')
})

test_that('numerical delta method checks fixed covariance and perturbed reports', {
  local_mocked_bindings(
    .confint_require_sdreport = function(...) NULL,
    .wald_warn_nonpd_hessian = function(...) NULL,
    .package = 'gllvmTMB'
  )
  report <- function(p) list(Lambda_B = matrix(c(p[1], 2 * p[3]), 2))
  p <- c(0.25, 3, 0.5)
  fit <- list(report = report(p),
              sd_report = structure(list(cov.fixed = diag(c(4, 9))), class = 'sdreport'),
              tmb_obj = list(env = list(last.par.best = p, random = 2L), report = report))
  out <- .lambda_se_at_mle(fit, 'B')
  expect_equal(out$se_lambda, matrix(c(2, 6), 2), tolerance = 1e-7)
  expect_equal(out$cov_vec_lambda, diag(c(4, 36)), tolerance = 1e-7)
  fixed_only <- fit
  fixed_only$tmb_obj$env$random <- NULL
  fixed_only$sd_report$cov.fixed <- Matrix::Diagonal(x = c(4, 1, 9))
  fixed_out <- .lambda_se_at_mle(fixed_only, 'B')
  expect_equal(fixed_out$cov_vec_lambda, diag(c(4, 36)), tolerance = 1e-7)
  expect_error(.loading_delta_at_mle(fit, 'B', T_mat = diag(2)), 'Rotation matrix')
  expect_error(.loading_delta_at_mle(fit, 'W'), 'reported')
  bad <- fit
  bad$sd_report$cov.fixed <- diag(3)
  expect_error(.lambda_se_at_mle(bad, 'B'), 'covariance matrix')
  bad <- fit
  bad$tmb_obj$env$random <- 4L
  expect_error(.lambda_se_at_mle(bad, 'B'), 'random-effect indices')
  for (value in list(NULL, matrix(1), matrix(c(1, Inf), 2))) {
    bad <- fit
    bad$tmb_obj$report <- function(p) list(Lambda_B = value)
    expect_error(.lambda_se_at_mle(bad, 'B'), 'numerical loading report')
  }
})

test_that('Fisher-z intervals validate inputs and keep fixed boundary estimates', {
  rho <- c(-1, -0.4, 0, 0.4, 1)
  se <- c(0, 0.1, 0.1, 0.1, 0)
  ci <- .lambda_ci_asym(rho, se)
  expect_identical(names(ci), c('lower', 'upper', 'rho_hat', 'z_hat', 'se_z'))
  expect_equal(ci$lower, -rev(ci$upper))
  expect_equal(ci$lower[c(1, 5)], c(-1, 1))
  expect_equal(ci$upper[c(1, 5)], c(-1, 1))
  expect_equal(ci$se_z[2], 0.1 / (1 - 0.4^2))
  expect_true(all(ci$lower <= rho & ci$upper >= rho))
  expect_equal(.lambda_ci_asym(numeric(), numeric())$lower, numeric())
  expect_error(.lambda_ci_asym(1, 0.1), 'boundary')
  for (bad in list(0, 1, NA_real_, Inf, c(0.9, 0.95), '0.95', matrix(0.95))) {
    expect_error(.lambda_ci_asym(0.2, 0.1, bad), 'conf_level')
  }
  for (fun in list(.lambda_ci_asym, function(r, s) .salience_prob_asym(r, s, 0.3))) {
    expect_error(fun(c(0, 0.1), 0.1), 'matching lengths')
    expect_error(fun('0', 0.1), 'numeric')
    expect_error(fun(NA_real_, 0.1), 'finite')
    expect_error(fun(0.1, Inf), 'finite')
    expect_error(fun(0.1, -0.1), 'non-negative')
    expect_error(fun(1.1, 0), 'non-negative')
    expect_error(fun(matrix(0, 2, 2), matrix(0, 4)), 'compatible dimensions')
  }
})

test_that('retention probabilities respect strict thresholds and small upper tails', {
  expect_equal(.salience_prob_asym(c(-0.4, 0.3, 0, 0.4), rep(0, 4), 0.3),
               c(1, 0, 0, 1))
  expect_equal(.salience_prob_asym(c(0, 0.1), c(0, 0.2), 0), c(0, 1))
  expect_equal(.salience_prob_asym(c(0, 1), c(0.2, 0), 1), c(0, 0))
  tiny <- .salience_prob_asym(0, 0.03, 0.3)
  expected <- 2 * stats::pnorm(atanh(0.3) / 0.03, lower.tail = FALSE)
  expect_equal(tiny / expected, 1, tolerance = 1e-12)
  for (bad in list(-0.1, 1.1, NA_real_, Inf, numeric(), c(0.2, 0.3), '0.3')) {
    expect_error(.salience_prob_asym(0, 0.1, bad), 'threshold_rho')
  }
})

test_that('confidence eyes retain profile intervals and skip unusable geometry', {
  df <- data.frame(estimate = c(0, 1, 2, 3), se = c(0.1, NA, 0, 0.2),
                   lower = c(-0.2, 0.5, 2, -Inf), upper = c(0.2, 1.5, 2, 4))
  eye <- .eye_polygon_df(df, 1:4, n = 5L)
  expect_identical(names(eye), c('.id', 'x', 'y'))
  expect_identical(unique(eye$.id), 1:2)
  expect_equal(nrow(eye), 20L)
  expect_true(all(is.finite(eye$x)) && all(is.finite(eye$y)))
  expect_equal(range(eye$x[eye$.id == 1]), c(0.65, 1.35))
  expect_equal(nrow(.eye_polygon_df(df[0, ], numeric())), 0L)
  expect_error(.eye_polygon_df(df[, -1], 1:4), 'columns')
  expect_error(.eye_polygon_df(df, 1:3), 'x_pos')
  expect_error(.eye_polygon_df(df, c(1, 2, 3, Inf)), 'x_pos')
  expect_error(.eye_polygon_df(df, 1:4, n = 2.5), 'integer')
  expect_error(.eye_polygon_df(df, 1:4, width_max = -1), 'width')
})

test_that('ellipse points have the requested Mahalanobis radius and closure', {
  mu <- c(1.2, -0.7)
  S <- matrix(c(2, -0.5, -0.5, 1), 2)
  xy <- .gllvmTMB_ellipse_xy(mu, S, conf = 0.9, n_points = 37)
  expect_identical(dim(xy), c(37L, 2L))
  expect_identical(colnames(xy), c('x', 'y'))
  expect_equal(xy[1, ], xy[37, ], tolerance = 1e-12)
  centered <- sweep(xy, 2, mu)
  dist2 <- rowSums((centered %*% solve(S)) * centered)
  expect_equal(dist2, rep(stats::qchisq(0.9, 2), 37), tolerance = 1e-10)
  sparse_xy <- .gllvmTMB_ellipse_xy(mu, Matrix::Matrix(S, sparse = TRUE),
                                   conf = 0.9, n_points = 37)
  expect_equal(sparse_xy, xy, tolerance = 1e-12)
  zero <- .gllvmTMB_ellipse_xy(mu, matrix(0, 2, 2))
  expect_equal(unname(zero), matrix(rep(mu, each = 72), 72, 2))
  singular <- .gllvmTMB_ellipse_xy(c(0, 0), matrix(1, 2, 2))
  expect_equal(singular[, 1], singular[, 2], tolerance = 1e-12)
  expect_true(all(is.finite(.gllvmTMB_ellipse_xy(mu, diag(c(1, -1e-12))))))
  S[1, 2] <- S[1, 2] + 1e-12
  expect_true(all(is.finite(.gllvmTMB_ellipse_xy(mu, S))))
})

test_that('ellipse guards reject invalid centers, geometry and scalar controls', {
  ellipse <- .gllvmTMB_ellipse_xy
  for (bad in list(NULL, 1, 1:3, c(0, NA), c(Inf, 0), c('a', 'b'), matrix(1:2))) {
    expect_error(ellipse(bad, diag(2)), 'center')
  }
  for (bad in list(NULL, 1:4, diag(3), matrix('a', 2, 2), matrix(NA_real_, 2, 2),
                   diag(c(1, Inf)))) {
    expect_error(ellipse(1:2, bad), 'covariance')
  }
  expect_error(ellipse(1:2, matrix(c(1, 0, 0.5, 1), 2)), 'symmetric')
  expect_error(ellipse(1:2, matrix(c(1L, -2000000000L, 2000000000L, 1L), 2)),
               'symmetric')
  expect_error(ellipse(1:2, matrix(c(1, 2, 2, 1), 2)), 'positive semidefinite')
  expect_error(ellipse(1:2, diag(c(1e-20, -1e-20))), 'positive semidefinite')
  for (bad in list(0, 1, NA_real_, NaN, Inf, c(0.8, 0.9), '0.95', matrix(0.9))) {
    expect_error(ellipse(1:2, diag(2), conf = bad), 'confidence')
  }
  for (bad in list(0, 3, 4.2, NA_real_, Inf, 4:5, '72', TRUE, 2^32)) {
    expect_error(ellipse(1:2, diag(2), n_points = bad), 'n_points')
  }
})

test_that('ordination covariance guards preserve the non-PD fallback and class', {
  scores <- matrix(1:4, 2, dimnames = list(c('a', 'b'), c('LV1', 'LV2')))
  fit <- structure(list(d_B = 2L, n_sites = 2L, use = list(lv_B = FALSE),
                        sd_report = list(pdHess = FALSE)), class = 'gllvmTMB_multi')
  Q <- diag(4)
  dimnames(Q) <- list(rep('z_B', 4), rep('z_B', 4))
  local_mocked_bindings(
    .temporal_assert_no_iid_inference = function(...) NULL,
    .gllvmTMB_mspl_assert_inference = function(...) NULL,
    .gllvmTMB_require_unweighted_inference = function(...) NULL,
    .abort_aghq_score_uncertainty = function(...) NULL,
    extract_ordination = function(...) list(scores = scores),
    .gllvmTMB_sdreport_loading_ridge = function(...) list(jointPrecision = Q),
    .package = 'gllvmTMB'
  )
  expect_warning(out <- ordination_uncertainty(fit), 'not positive-definite')
  expect_s3_class(out, 'gllvmTMB_ordination_uncertainty')
  expect_identical(dimnames(out$se), dimnames(scores))
  expect_identical(dim(out$cov), c(2L, 2L, 2L))
  expect_true(all(is.na(out$cov)) && all(is.na(out$se)))
  fit$n_sites <- 3L
  expect_error(ordination_uncertainty(fit), class = 'gllvmTMB_ordination_uncertainty_score_mismatch')
  fit$n_sites <- 2L
  fit$sd_report$pdHess <- TRUE
  Q <- matrix(0, 4, 3)
  expect_error(ordination_uncertainty(fit), class = 'gllvmTMB_ordination_uncertainty_joint_precision_unavailable')
  Q <- diag(4)
  expect_error(ordination_uncertainty(fit), class = 'gllvmTMB_ordination_uncertainty_block_mismatch')
  Q <- Matrix::Diagonal(4L, x = rep(4, 4))
  dimnames(Q) <- list(rep('z_B', 4), rep('z_B', 4))
  solved <- ordination_uncertainty(fit)
  expect_equal(unname(solved$se), matrix(0.5, 2, 2))
  expect_equal(unname(solved$cov[, , 1]), diag(0.25, 2))
  expect_equal(unname(solved$cov[, , 2]), diag(0.25, 2))
  fit$d_B <- 1L
  fit$n_sites <- 1L
  scores <- matrix(1, 1, 1, dimnames = list('a', 'LV1'))
  Q <- Matrix::Diagonal(1L, x = 4)
  dimnames(Q) <- list('z_B', 'z_B')
  single <- ordination_uncertainty(fit)
  expect_identical(dim(single$se), c(1L, 1L))
  expect_identical(dim(single$cov), c(1L, 1L, 1L))
  expect_equal(as.numeric(single$se), 0.5)
  expect_equal(as.numeric(single$cov), 0.25)
})
