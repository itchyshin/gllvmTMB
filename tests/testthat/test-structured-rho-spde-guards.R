test_that("structured rho accepts only finite scalar strengths or NULL", {
  for (x in list(NULL, 0, 1L, 0.25, c(strength = 0.7))) {
    result <- withVisible(.structured_rho_validate(x))
    expect_identical(result$value, x)
    expect_false(result$visible)
  }
  for (x in list(TRUE, '0.2', factor('1'), numeric(), c(0, 1), NA_real_,
                 NaN, Inf, -Inf, -0.01, 1.01, matrix(0.5), list(0.5))) {
    expect_error(.structured_rho_validate(x), class = 'gllvmTMB_structured_rho_invalid')
  }
})

test_that("structured parsing retains source expressions and formula environments", {
  strength <- 0.35
  f <- y ~ x + kernel_indep(0 + trait | species, K = unavailable_kernel, rho = strength)
  parsed <- .parse_structured_rho_formula(f)
  expect_identical(environment(parsed$formula), environment(f))
  expect_identical(parsed$spec$source, 'kernel')
  expect_identical(parsed$spec$mode, 'indep')
  expect_identical(parsed$spec$grouping, 'species')
  expect_identical(parsed$spec$status, 'fixed')
  expect_identical(parsed$spec$value, strength)
  expect_identical(parsed$spec$source_arguments$K, quote(unavailable_kernel))
  expect_false('rho' %in% names(as.list(parsed$formula[[3L]][[3L]])))
  expect_identical(f[[3L]][[3L]]$rho, quote(strength))

  estimated <- .parse_structured_rho_formula(
    y ~ spatial_indep(0 + trait | site, rho = NULL), strip = FALSE)
  expect_identical(estimated$spec$status, 'estimated')
  expect_null(estimated$spec$value)
  expect_true(is.call(estimated$formula[[3L]]$rho))
  expect_null(eval(estimated$formula[[3L]]$rho))
  expect_identical(.parse_structured_rho_formula(estimated$formula)$spec$status, 'estimated')

  endpoint <- .parse_structured_rho_formula(y ~ spatial_indep(site, rho = 1), strip = FALSE)
  expect_null(endpoint$spec)
  expect_identical(endpoint$formula[[3L]], quote(spatial_indep(site)))
  legacy <- .parse_structured_rho_formula(y ~ phylo(species, rho = 1))
  expect_null(legacy$spec)
  expect_identical(legacy$formula[[3L]], quote(phylo(species)))
})

test_that("rho parsing rejects duplicate, unresolved, alias and unsupported terms", {
  for (f in list(y ~ phylo(species, rho = 1, rho = 1),
                 y ~ spatial_indep(site, rho = 0.3, rho = 0.4),
                 y ~ phylo(species, rho = .missing_rho_guard_value),
                 y ~ spatial_indep(site, rho = .missing_rho_guard_value),
                 y ~ spatial_indep(site, rho = NaN))) {
    expect_error(.parse_structured_rho_formula(f), class = 'gllvmTMB_structured_rho_invalid')
  }
  expect_error(.parse_structured_rho_formula(y ~ phylo(species, rho = 0.2)),
               class = 'gllvmTMB_structured_rho_alias')
  expect_error(.parse_structured_rho_formula(y ~ spde(coords | trait, rho = NULL)),
               class = 'gllvmTMB_structured_rho_alias')
  expect_error(.parse_structured_rho_formula(y ~ spatial_indep(x + trait | site, rho = 0.2)),
               class = 'gllvmTMB_structured_rho_slope')
  expect_error(.parse_structured_rho_formula(y ~ spatial_indep(0 + trait | interaction(a, b), rho = 0.2)),
               class = 'gllvmTMB_structured_rho_slope')
  expect_error(.parse_structured_rho_formula(y ~ spatial_indep(rho = 0.2)),
               class = 'gllvmTMB_structured_rho_slope')
  expect_error(.parse_structured_rho_formula(y ~ spatial_indep(site, rho = 0.2) + spde(coords | trait)),
               class = 'gllvmTMB_structured_rho_blocks')
  expect_null(.parse_structured_rho_formula(y ~ x + spde(coords | trait))$spec)
})

test_that("attenuation preserves the source diagonal, names and endpoints", {
  K <- matrix(c(4, 1.5, 1.5, 9), 2L, dimnames = list(c('a', 'b'), c('a', 'b')))
  original <- K
  expect_identical(.structured_rho_covariance(K, 1), K)
  expected <- K
  expected[row(K) != col(K)] <- 0
  expect_equal(.structured_rho_covariance(K, 0), expected)
  expected[1, 2] <- expected[2, 1] <- 0.375
  expect_equal(.structured_rho_covariance(K, 0.25), expected)
  expect_identical(K, original)
  expect_equal(.structured_rho_covariance(matrix(7, 1, 1), 0.2), matrix(7, 1, 1))
  sparse <- Matrix::Matrix(K, sparse = TRUE)
  expect_identical(.structured_rho_covariance(sparse, 1), sparse)
  expect_equal(as.matrix(.structured_rho_covariance(sparse, 0.25)), expected)
  expect_error(.structured_rho_covariance(K, NULL), class = 'gllvmTMB_structured_rho_invalid')
  for (bad in list(1:4, matrix(1, 2, 3), matrix(numeric(), 0, 0), matrix('a'),
                   matrix(NA_real_), matrix(Inf), matrix(NaN))) {
    expect_error(.structured_rho_covariance(bad, 1), class = 'gllvmTMB_structured_rho_source')
  }
})

test_that("spectral normalization and source contrast reject invalid numerical inputs", {
  K <- matrix(c(4, 1, 1, 9), 2L)
  spectral <- .structured_rho_spectral(K)
  reconstructed <- spectral$vectors %*% diag(spectral$values) %*% t(spectral$vectors)
  expect_equal(reconstructed, K / outer(c(2, 3), c(2, 3)), tolerance = 1e-12)
  expect_equal(.structured_rho_spectral(matrix(7))$values, 1)
  for (bad in list(diag(c(1, 0)), diag(c(-1, 1)), matrix(c(1, 2, 2, 1), 2),
                   matrix(c(1, 0, 0.2, 1), 2), matrix(NA_real_), matrix(1, 2, 3))) {
    expect_error(.structured_rho_spectral(bad), class = 'gllvmTMB_structured_rho_source')
  }
  expect_null(.structured_rho_assert_source(c(1, 4), 5e-10))
  expect_error(.structured_rho_assert_source(c(1, 4), 4e-10),
               class = 'gllvmTMB_structured_rho_identification')
  for (bad in list(numeric(), NA_real_, NaN, Inf, c(1, 2), '1')) {
    expect_error(.structured_rho_assert_source(c(1, 2), bad),
                 class = 'gllvmTMB_structured_rho_identification')
  }
  expect_error(.structured_rho_assert_source(numeric(), 1),
               class = 'gllvmTMB_structured_rho_identification')
})

test_that("selected inverse uses modeled labels in order and retains ancestors", {
  nm <- c('ancestor', 'a', 'b')
  P <- matrix(c(4, -1, -1, -1, 3, 0, -1, 0, 2), 3,
              dimnames = list(nm, nm))
  Q <- Matrix::Matrix(P, sparse = TRUE)
  labels <- c('b', 'a')
  result <- .structured_rho_marginal_diagonal(Q, labels)
  V <- solve(P)[labels, labels]
  expect_equal(result$diagonal, diag(V), tolerance = 1e-12)
  expect_equal(result$contrast, abs(V[1, 2]), tolerance = 1e-12)
  expect_identical(.structured_rho_marginal_diagonal(Q, 'a')$contrast, 0)
  for (precision in list(P, Matrix::Matrix(P, sparse = FALSE))) {
    expect_equal(.structured_rho_marginal_diagonal(precision, labels), result,
                 tolerance = 1e-12)
  }
  asymmetric <- P
  asymmetric[2, 1] <- 0
  expect_error(.structured_rho_marginal_diagonal(asymmetric, labels),
               class = 'gllvmTMB_structured_rho_source')
  for (bad in list(character(), c('a', 'a'), NA_character_, 'missing')) {
    expect_error(.structured_rho_marginal_diagonal(Q, bad),
                 class = 'gllvmTMB_structured_rho_source')
  }
  misordered <- methods::as(Q, 'generalMatrix')
  colnames(misordered) <- rev(nm)
  expect_error(.structured_rho_marginal_diagonal(misordered, labels),
               class = 'gllvmTMB_structured_rho_source')
  unnamed <- Q
  dimnames(unnamed) <- list(NULL, NULL)
  expect_error(.structured_rho_marginal_diagonal(unnamed, labels),
               class = 'gllvmTMB_structured_rho_source')
})

test_that("estimated rho requires aligned complete replicated observations", {
  args <- list(spec = list(status = 'estimated', mode = 'indep'), family_id = 0L,
               group_id = rep(1:2, each = 4), observation_id = rep(rep(1:2, each = 2), 2),
               trait_id = rep(1:2, 4), n_traits = 2L, is_observed = rep(1L, 8))
  check <- function(changes) do.call(.structured_rho_assert_estimation,
                                     utils::modifyList(args, changes, keep.null = TRUE))
  expect_null(check(list()))
  for (changes in list(list(n_traits = NA_integer_), list(n_groups = 2.5),
                       list(observation_id = 1:4), list(is_observed = 1L),
                       list(family_id = NA_integer_), list(competing = NA),
                       list(trait_id = rep(1L, 8)), list(n_groups = 3L))) {
    expect_error(check(changes), class = 'gllvmTMB_structured_rho_identification')
  }
  expect_null(check(list(spec = list(status = 'fixed'), family_id = NA_integer_)))
})

test_that("spatial preparation preserves factor order and checks every replicate", {
  spec <- list(grouping = 'site')
  dat <- data.frame(site = factor(c('b', 'a', 'b', 'a'), levels = c('a', 'b')))
  A <- rbind(c(0, 1), c(1, 0), c(0, 1), c(1, 0))
  out <- .structured_rho_spatial_prepare(spec, dat, A)
  expect_identical(out$id, c(1L, 0L, 1L, 0L))
  expect_identical(out$labels, c('a', 'b'))
  expect_equal(out$A, diag(2))
  sparse <- .structured_rho_spatial_prepare(spec, dat, Matrix::Matrix(A, sparse = TRUE))
  expect_equal(as.matrix(sparse$A), out$A)
  expect_true(inherits(sparse$A, 'sparseMatrix'))
  chars <- data.frame(site = as.character(dat$site), stringsAsFactors = FALSE)
  expect_identical(.structured_rho_spatial_prepare(spec, chars, A)$labels, c('b', 'a'))
  near <- A
  near[3, 1] <- 5e-13
  expect_equal(.structured_rho_spatial_prepare(spec, dat, near)$A, diag(2))
  integer_A <- matrix(c(.Machine$integer.max, 0L, -.Machine$integer.max, 0L), ncol = 1L)
  expect_true(is.integer(integer_A))
  expect_error(.structured_rho_spatial_prepare(spec, dat, integer_A),
               class = 'gllvmTMB_structured_rho_spatial_group')
  different <- A
  different[3, 1] <- 1e-6
  for (bad in list(different, A[-1, ], rbind(A, A[1, ]), A[, FALSE, drop = FALSE],
                   replace(A, 2, Inf), replace(A, 3, NA_real_), as.vector(A))) {
    expect_error(.structured_rho_spatial_prepare(spec, dat, bad),
                 class = 'gllvmTMB_structured_rho_spatial_group')
  }
  unused <- dat
  levels(unused$site) <- c('a', 'b', 'unused')
  for (bad in list(unused, data.frame(site = c(1, 2, Inf, 2)),
                   data.frame(site = c('a', 'b', NA, 'b')), data.frame(x = 1:4))) {
    expect_error(.structured_rho_spatial_prepare(spec, bad, A),
                 class = 'gllvmTMB_structured_rho_spatial_group')
  }
})

test_that("projected spatial covariance agrees with a direct precision solve", {
  A <- rbind(c(1, 0, 0), c(0.25, 0.75, 0), c(0, 0.4, 0.6))
  M0 <- diag(c(1, 2, 3))
  M1 <- matrix(c(2, -1, 0, -1, 2, -1, 0, -1, 2), 3)
  M2 <- diag(c(3, 2, 1))
  k <- 0.8
  expected <- A %*% solve(k^4 * M0 + 2 * k^2 * M1 + M2, t(A))
  expect_equal(.structured_rho_spatial_cov(A, M0, M1, M2, k), expected, tolerance = 1e-12)
  S <- function(x) Matrix::Matrix(x, sparse = TRUE)
  expect_equal(.structured_rho_spatial_cov(S(A), S(M0), S(M1), S(M2), k),
               expected, tolerance = 1e-12)
  for (bad in list(NULL, numeric(), c(1, 2), 0, -1, Inf, NA_real_, NaN, '1', 1e100, 1e-100)) {
    expect_error(.structured_rho_spatial_cov(A, M0, M1, M2, bad),
                 class = 'gllvmTMB_structured_rho_spatial_geometry')
  }
  for (bad in list(diag(2), matrix(1, 3, 2), replace(M1, 1, Inf), matrix('1', 3, 3))) {
    expect_error(.structured_rho_spatial_cov(A, M0, bad, M2, k),
                 class = 'gllvmTMB_structured_rho_spatial_geometry')
  }
  empty_row <- A
  empty_row[1, ] <- 0
  expect_error(.structured_rho_spatial_cov(empty_row, M0, M1, M2, k),
               class = 'gllvmTMB_structured_rho_spatial_geometry')
})

test_that("spatial geometry rejects uninformative designs and admits separated derivatives", {
  I <- diag(3)
  Z <- matrix(0, 3, 3)
  singleton <- .structured_rho_spatial_geometry(matrix(c(1, 0, 0), 1), I, Z, I, 1, 0.5)
  expect_identical(singleton$n_locations, 1L)
  expect_equal(singleton$relative_singular_value, 0)
  expect_equal(singleton$derivative_norms, c(0, 0), tolerance = 1e-10)
  expect_error(.structured_rho_spatial_admit(I, I, Z, I),
               class = 'gllvmTMB_structured_rho_identification')
  expect_error(.structured_rho_spatial_geometry(I, I, Z, I, 1, NULL),
               class = 'gllvmTMB_structured_rho_spatial_geometry')
  expect_error(.structured_rho_spatial_geometry(I, I, Z, I, 1, 1.1),
               class = 'gllvmTMB_structured_rho_invalid')
  expect_error(.structured_rho_spatial_geometry(matrix(numeric(), 0, 3), I, Z, I, 1, 0.5),
               class = 'gllvmTMB_structured_rho_spatial_geometry')

  A <- rbind(c(1, 0, 0), c(0.5, 0.5, 0), c(0, 0.25, 0.75))
  M0 <- diag(c(1, 2, 4))
  checks <- withVisible(.structured_rho_spatial_admit(A, M0, Z, I))
  expect_false(checks$visible)
  expect_equal(vapply(checks$value, function(x) x$kappa, numeric(1)), c(0.5, 1, 2))
  expect_true(all(vapply(checks$value, function(x) {
    is.finite(x$relative_singular_value) && x$relative_singular_value > x$tolerance
  }, logical(1))))
  g <- checks$value[[2L]]
  expect_equal(g$fixed_rho_range_shape_norm, g$derivative_norms[2L])
  expect_equal(g$location_indices, 1:3)
  scaled <- .structured_rho_spatial_geometry(10 * A, M0, Z, I, 1, 0.5)
  expect_equal(scaled$relative_singular_value, g$relative_singular_value, tolerance = 1e-7)
  many <- A[rep(1:3, length.out = 70L), , drop = FALSE]
  sampled <- .structured_rho_spatial_geometry(many, M0, Z, I, 1, 0.5)
  expect_identical(sampled$n_locations, 70L)
  expect_length(sampled$location_indices, 64L)
  expect_equal(range(sampled$location_indices), c(1, 70))
})

test_that("spatial diagnostics degrade gracefully when geometry is unavailable", {
  fit <- list(tmb_data = list(spatial_rho_A = diag(2), spde_M0 = diag(2),
                              spde_M1 = diag(2), spde_M2 = diag(2)),
              source_strength = list(kappa = NA_real_, value = 0.5))
  diagnostic <- .structured_rho_spatial_diagnostic(fit)
  expect_false(diagnostic$available)
  expect_true(is.na(diagnostic$relative_singular_value))
  expect_match(diagnostic$reason, 'kappa')
})

test_that("spde keyword checks syntax without evaluating unquoted formula tokens", {
  for (result in list(withVisible(spde(coords, trait)),
                      withVisible(spde(coords | trait)),
                      withVisible(spde(0 + trait | coords)),
                      withVisible(spde(0L + trait | coords)),
                      withVisible(spde(trait | coords)),
                      withVisible(spde(trait = response, coords = location)))) {
    expect_null(result$value)
    expect_false(result$visible)
  }
  expect_error(spde(), class = 'gllvmTMB_spde_keyword_invalid')
  expect_error(spde(trait = trait), class = 'gllvmTMB_spde_keyword_invalid')
  expect_error(spde(coords), class = 'gllvmTMB_spde_keyword_invalid')
  expect_error(spde('coords', trait), class = 'gllvmTMB_spde_keyword_invalid')
  expect_error(spde(coords, 1), class = 'gllvmTMB_spde_keyword_invalid')
  expect_error(spde(x + trait | coords), class = 'gllvmTMB_spde_keyword_invalid')
  expect_error(spde(trait | interaction(x, y)), class = 'gllvmTMB_spde_keyword_invalid')
  expect_error(spde(log(coords), trait), class = 'gllvmTMB_spde_keyword_invalid')
})
