# Pure R fixtures: no TMB tape, optimizer, fitting, or Julia process required.
.guard_unit <- function(...) {
  args <- list(n_units = 2L, n_obs_per_unit = 1L, n_traits = 3L, seed = 41L)
  extra <- list(...)
  args[names(extra)] <- extra
  do.call(simulate_unit_trait, args)
}

.guard_site <- function(...) {
  args <- list(n_sites = 2L, n_species = 3L, n_traits = 3L,
               n_predictors = 1L, mean_species_per_site = 2, seed = 41L)
  extra <- list(...)
  args[names(extra)] <- extra
  do.call(simulate_site_trait, args)
}

.guard_call <- function(fun, arg, value) {
  do.call(fun, stats::setNames(list(value), arg))
}

.guard_wood <- function(...) {
  args <- list(kernel_matrices = list(matrix(c(1, 0.25, 0.25, 1), 2L), diag(2)),
               unit_id = rep(0:1, 3L), trait_id = rep(0:2, each = 2L),
               n_traits = 3L)
  extra <- list(...)
  args[names(extra)] <- extra
  do.call(.gllvmTMB_exact_pair_woodbury_data, args)
}

.guard_par <- function(x = c(0.1, 0.2, 0.3, 0.4)) {
  stats::setNames(c(0.5, x), c("beta", rep("psi_kernel_variance", length(x))))
}

.guard_obj <- function(tag = 1, par = .guard_par()) {
  state <- new.env(parent = emptyenv())
  state$calls <- 0L
  evaluate <- function(p) {
    state$calls <- state$calls + 1L
    state$last.par <- p
    state$last.par.best <- p
    tag
  }
  list(par = par, env = state, fn = evaluate,
       gr = function(p) { evaluate(p); rep(tag, length(p)) },
       he = function(p) { evaluate(p); diag(tag, length(p)) },
       report = function() list(tag = tag, par = state$last.par))
}

.guard_route <- function(fast = .guard_obj(), factory = function() .guard_obj(2),
                         nt = 2L, nr = 2L, safe = FALSE) {
  .gllvmTMB_route_exact_pair_objective(fast, factory, nt, nr, safe)
}

test_that("design counts reject invalid scalars before integer conversion", {
  bad <- list(NULL, numeric(), NA_real_, NaN, Inf, -Inf, 0, -1, 1.25,
              c(1, 2), TRUE, "2", factor("2"), matrix(2), 2^31, 1 + 0i)
  for (x in bad) {
    expect_error(.check_design_count(x, "n_units"), "n_units")
  }
  for (x in list(1, 1L, 3, .Machine$integer.max)) {
    expect_null(.check_design_count(x, "n_units"))
  }
  for (arg in c("n_units", "n_obs_per_unit", "n_traits")) {
    expect_error(.guard_call(.guard_unit, arg, 0), "at least 1")
    expect_error(.guard_call(.guard_unit, arg, 1.5), arg)
  }
  for (arg in c("n_sites", "n_species", "n_traits")) {
    expect_error(.guard_call(.guard_site, arg, 0), "at least 1")
    expect_error(.guard_call(.guard_site, arg, Inf), arg)
  }
  expect_error(.guard_unit(n_units = 2^30), "integer size limit")
  expect_error(.guard_site(n_sites = 2^30), "integer size limit")
  expect_error(.guard_site(n_predictors = 2^30), "integer size limit")
})

test_that("seed validation is shared and does not advance the RNG on rejection", {
  set.seed(713)
  before <- .Random.seed
  for (x in list(NA_real_, NaN, Inf, -Inf, 1.2, numeric(), c(1L, 2L),
                 "1", TRUE, 2^31, -2^31, matrix(1.2))) {
    expect_error(.guard_unit(seed = x), "seed")
    expect_error(.guard_site(seed = x), "seed")
  }
  expect_identical(.Random.seed, before)
  for (x in list(0L, -1L, 11, .Machine$integer.max)) {
    expect_identical(.guard_unit(seed = x), .guard_unit(seed = x))
    expect_identical(.guard_site(seed = x), .guard_site(seed = x))
  }
  expect_identical(.Random.seed, before)
  ## With a seed, a later refusal leaves the stream alone. Without one, the
  ## defaults drawn before the refused argument is read move it, as on main.
  expect_error(.guard_unit(psi_W = -1), "psi_W")
  expect_error(.guard_site(coords = matrix(1, 3, 2)), "coords")
  expect_identical(.Random.seed, before)
})

test_that("Gaussian family is explicit without forcing unrelated reserved dots", {
  ref <- .guard_unit()
  for (family in list("gaussian", "Gaussian", stats::gaussian(), stats::gaussian)) {
    expect_identical(.guard_unit(family = family), ref)
  }
  for (family in list("poisson", "", NA_character_, c("gaussian", "poisson"),
                      stats::binomial(), stats::gaussian(link = "log"), 1, FALSE)) {
    expect_error(.guard_unit(family = family), "family")
  }
  expect_identical(simulate_unit_trait(2, 1, 3, seed = 41L,
                                      reserved = stop("must not be forced")), ref)
})

test_that("intercepts, loadings and diagonal variances are dimensionally safe", {
  for (fun in list(.guard_unit, .guard_site)) {
    for (x in list(1, numeric(), 1:2, c(0, NA, 1), c(0, Inf, 1),
                   letters[1:3], matrix(1:3), rep(TRUE, 3))) {
      expect_error(fun(alpha = x), "alpha")
    }
    for (arg in c("Lambda_B", "Lambda_W")) {
      for (x in list(1:3, matrix(1, 2, 1), matrix(NA_real_, 3, 1),
                     matrix(Inf, 3, 1), matrix("a", 3, 1))) {
        expect_error(.guard_call(fun, arg, x), arg)
      }
    }
    for (arg in c("psi_B", "psi_W", "sigma2_eps")) {
      for (x in list(-1, NA_real_, Inf, c(0, -1, 1), numeric(),
                     "1", matrix(1))) {
        expect_error(.guard_call(fun, arg, x), arg)
      }
    }
    sim <- fun(alpha = 1:3, Lambda_B = matrix(0, 3, 1),
               Lambda_W = diag(3), psi_B = 0, psi_W = c(0, 1, 2),
               sigma2_eps = c(0, 0.5, 1))
    expect_identical(sim$truth$alpha, 1:3)
    expect_equal(sim$truth$psi_B, rep(0, 3))
    expect_equal(sim$truth$psi_W, c(0, 1, 2))
    expect_true(all(is.finite(sim$data$value)))
  }
  ## tapply() output, a loading matrix without columns, and more columns
  ## than traits are all usable.
  per_trait <- tapply(c(0.1, 0.2, 0.3), 1:3, sum)
  for (fun in list(.guard_unit, .guard_site)) {
    expect_identical(fun(alpha = per_trait, psi_B = per_trait, sigma2_eps = per_trait)$data$value,
                     fun(alpha = as.vector(per_trait), psi_B = as.vector(per_trait),
                         sigma2_eps = as.vector(per_trait))$data$value)
    for (arg in c("Lambda_B", "Lambda_W")) {
      expect_identical(.guard_call(fun, arg, matrix(1, 3, 0))$data$value, fun()$data$value)
      expect_true(all(is.finite(.guard_call(fun, arg, matrix(1, 3, 4))$data$value)))
    }
  }
  expect_error(.guard_unit(sigma2_eps = 1:2), "length 1 or 3")
  expect_error(.guard_site(sigma2_eps = 1:2), "length 1 or 3")
  expect_error(.guard_site(sigma2_eps = NULL), "sigma2_eps")
})

test_that("unit simulator preserves the original draw sequence and layout", {
  B <- matrix(c(1, -1), 2, 1)
  W <- matrix(c(2, 3), 2, 1)
  set.seed(159)
  alpha <- stats::rnorm(2)
  z <- matrix(stats::rnorm(2), 2, 1)
  b <- z %*% t(B)
  for (j in 1:2) b[, j] <- b[, j] + stats::rnorm(2, sd = sqrt(0.2))
  y <- numeric()
  for (u in 1:2) {
    w <- as.numeric(W %*% stats::rnorm(1)) + stats::rnorm(2, sd = sqrt(0.3))
    for (j in 1:2) {
      y <- c(y, alpha[j] + b[u, j] + w[j] + stats::rnorm(1, sd = sqrt(0.5)))
    }
  }
  end <- .Random.seed
  set.seed(159)
  sim <- simulate_unit_trait(2, 1, 2, Lambda_B = B, Lambda_W = W,
                             psi_B = 0.2, psi_W = 0.3)
  expect_identical(.Random.seed, end)
  expect_equal(sim$data$value, y, tolerance = 1e-14)
  expect_identical(sim$truth$alpha, alpha)
  expect_identical(names(sim), c("data", "truth"))
  expect_identical(names(sim$data), c("unit", "observation", "trait", "value", "unit_observation"))
  expect_identical(names(sim$truth), c("alpha", "Lambda_B", "Lambda_W", "psi_B", "psi_W", "sigma2_eps"))
  expect_identical(as.character(sim$data$trait), rep(c("trait_1", "trait_2"), 2))
  expect_identical(as.character(sim$data$unit_observation), rep(c("1_1", "2_1"), each = 2))
  zero <- simulate_unit_trait(1, 1, 1, alpha = -2, sigma2_eps = 0, seed = 1)
  expect_equal(zero$data$value, -2)
})

test_that("site covariate dimensions, counts and Poisson means are guarded", {
  for (x in list(-1, 0.5, NA_real_, NaN, Inf, -Inf, 2^31, "1", TRUE,
                 numeric(), c(1, 2), matrix(1.5))) {
    expect_error(.guard_site(n_predictors = x), "n_predictors")
  }
  for (x in list(-1, NA_real_, NaN, Inf, -Inf, "1", TRUE, numeric(), c(1, 2))) {
    expect_error(.guard_site(mean_species_per_site = x), "mean_species_per_site")
  }
  for (x in list(1:3, matrix(0, 2, 1), matrix(0, 3, 2), matrix(NA_real_, 3, 1),
                 matrix(Inf, 3, 1), matrix(TRUE, 3, 1), matrix("0", 3, 1))) {
    expect_error(.guard_site(beta = x), "beta")
  }
  no_x <- .guard_site(n_predictors = 0, beta = matrix(numeric(), 3, 0),
                      alpha = 1:3, sigma2_eps = 0, mean_species_per_site = 0)
  expect_identical(dim(no_x$truth$beta), c(3L, 0L))
  expect_false(any(grepl("^env_", names(no_x$data))))
  expect_equal(no_x$data$value, rep(1:3, 2))
  expect_equal(nrow(no_x$data), 6L)
  expect_identical(class(no_x), c("gllvmTMB_site_trait_sim", "list"))
  expect_identical(names(no_x), c("data", "truth", "Cphy", "coords"))
  expect_error(.guard_site(n_predictors = 0, beta = matrix(1, 3, 1)), "beta")
  expect_true(all(is.finite(.guard_site(mean_species_per_site = 0.25)$data$value)))
})

test_that("site phylogenetic, spatial and species variance inputs are checked", {
  for (arg in c("sigma2_sp", "sigma2_phy", "sigma2_spa")) {
    for (x in list(-1, NA_real_, Inf, numeric(), 1:2, c(0, 1, -1), "1")) {
      expect_error(.guard_call(.guard_site, arg, x), arg)
    }
  }
  expect_error(.guard_site(sigma2_phy = 1), "Cphy")
  expect_error(.guard_site(spatial_range = 1), "sigma2_spa")
  expect_error(.guard_site(sigma2_spa = 1), "spatial_range")
  for (x in list(0, -1, Inf, NaN, NA_real_, c(1, 2), "1", TRUE)) {
    expect_error(.guard_site(spatial_range = x, sigma2_spa = 1), "spatial_range")
  }
  for (x in list(1:4, matrix(1, 1, 2), matrix(1, 2, 1))) {
    expect_error(.guard_site(coords = x), "coords")
  }
  ## With a spatial range the coordinates must give finite distances.
  for (x in list(data.frame(1:2, c("a", "b")), matrix(Inf, 2, 2),
                 matrix(NA_real_, 2, 2), matrix("a", 2, 2))) {
    expect_error(.guard_site(coords = x, spatial_range = 1, sigma2_spa = 1),
                 "coords")
  }
  asymmetric <- diag(3)
  asymmetric[2, 1] <- 0.5
  indefinite <- diag(3)
  indefinite[1, 2] <- indefinite[2, 1] <- 2
  for (x in list(1:3, diag(2), matrix(1, 3, 2), matrix(Inf, 3, 3),
                 matrix(NA_real_, 3, 3), matrix("1", 3, 3), asymmetric,
                 indefinite, diag(c(1, 0, 1)))) {
    expect_error(.guard_site(Cphy = x), "Cphy")
  }
  expect_error(.guard_site(Cphy = indefinite), "positive definite")
  expect_error(.guard_site(Cphy = asymmetric), "symmetric")
  phy <- .guard_site(Cphy = diag(3))
  expect_equal(phy$truth$sigma2_phy, rep(1, 3))
  expect_identical(phy$Cphy, diag(3))
  expect_true(all(is.finite(phy$data$value)))
  xy <- matrix(c(1, 2, 3, 4), 2, 2)
  sim <- .guard_site(coords = xy, sigma2_spa = 0, spatial_range = 1)
  expect_identical(sim$coords, xy)
  frame <- .guard_site(coords = data.frame(lon = 1:2, lat = 3:4),
                       sigma2_spa = 0, spatial_range = 1)
  expect_equal(frame$data, sim$data)
  expect_equal(sim$data$lon, xy[as.integer(sim$data$site), 1])
  expect_equal(sim$data$lat, xy[as.integer(sim$data$site), 2])
  expect_equal(sim$truth$sigma2_spa, rep(0, 3))
})

test_that("site simulation preserves draw order including zero spatial variance", {
  set.seed(91)
  a <- stats::rnorm(2)
  beta <- matrix(stats::rnorm(2, sd = 0.5), 2, 1)
  X <- matrix(stats::rnorm(2), 2, 1)
  xy <- cbind(lon = stats::runif(2), lat = stats::runif(2))
  for (j in 1:2) invisible(stats::rnorm(2))
  z <- matrix(stats::rnorm(2), 2, 1)
  occur <- vector("list", 2)
  for (s in 1:2) {
    n <- max(1L, min(2L, stats::rpois(1, 2)))
    occur[[s]] <- sort(sample.int(2L, n, replace = FALSE))
  }
  y <- numeric()
  for (s in 1:2) {
    for (i in occur[[s]]) {
      w <- stats::rnorm(1)
      noise <- stats::rnorm(2, sd = sqrt(0.5))
      y <- c(y, a + X[s, 1] * beta[, 1] + z[s, 1] * c(1, 2) + w * c(3, 4) + noise)
    }
  }
  end <- .Random.seed
  set.seed(91)
  sim <- simulate_site_trait(2, 2, 2, 2, 1, Lambda_B = matrix(1:2, 2),
                             Lambda_W = matrix(3:4, 2), spatial_range = 1,
                             sigma2_spa = 0)
  expect_identical(.Random.seed, end)
  expect_equal(sim$data$value, y, tolerance = 1e-14)
  expect_identical(sim$truth$alpha, a)
  expect_identical(sim$truth$beta, beta)
  expect_identical(sim$coords, xy)
  expect_equal(unname(sim$truth$z_B), z)
  expect_identical(rownames(sim$truth$z_W), levels(sim$data$site_species))
  expect_identical(colnames(sim$truth$z_W), "LV1")
  expect_true(all(is.finite(sim$truth$z_W)))
})

test_that("Matrix arithmetic agrees with ordinary matrices without losing truth classes", {
  skip_if_not_installed("Matrix")
  B <- matrix(c(1, 0, -1), 3, 1)
  W <- matrix(c(0, 1, 2), 3, 1)
  beta <- matrix(c(0, 0.5, 1), 3, 1)
  xy <- matrix(c(0, 1, 1, 0), 2, 2)
  sparse <- function(x) Matrix::Matrix(x, sparse = TRUE)
  u <- .guard_unit(Lambda_B = B, Lambda_W = W)
  us <- .guard_unit(Lambda_B = sparse(B), Lambda_W = sparse(W))
  expect_equal(us$data, u$data)
  expect_identical(us$truth$Lambda_B, sparse(B))
  expect_identical(us$truth$Lambda_W, sparse(W))
  s <- .guard_site(Lambda_B = B, Lambda_W = W, beta = beta, Cphy = diag(3),
                   coords = xy, spatial_range = 1, sigma2_spa = 0.1)
  ss <- .guard_site(Lambda_B = sparse(B), Lambda_W = sparse(W), beta = sparse(beta),
                    Cphy = Matrix::Diagonal(3), coords = sparse(xy),
                    spatial_range = 1, sigma2_spa = 0.1)
  expect_equal(ss$data, s$data, tolerance = 1e-12)
  expect_identical(ss$truth$beta, sparse(beta))
  expect_identical(ss$Cphy, Matrix::Diagonal(3))
  expect_identical(ss$coords, sparse(xy))
  expect_equal(ss$truth$z_B, s$truth$z_B)
  expect_equal(ss$truth$z_W, s$truth$z_W)
  bad <- sparse(matrix(c(NA_real_, 1, 2), 3, 1))
  expect_error(.guard_site(beta = bad), "beta")
  expect_error(.guard_unit(Lambda_W = bad), "Lambda_W")
  K <- matrix(c(1, 0.25, 0.25, 1), 2)
  expect_equal(.guard_wood(kernel_matrices = list(sparse(K), Matrix::Diagonal(2))),
               .guard_wood(), tolerance = 1e-12)
})

test_that("marginal cell validation keeps the dedicated duplicate condition", {
  check <- .gllvmTMB_check_unique_marginal_cells
  expect_null(check(0:2, c(0, 0, 1)))
  expect_null(check(integer(), integer()))
  expect_null(check(factor(c("a", "a")), factor(c("x", "y"))))
  expect_null(check(c("a:b", "a"), c("c", "b:c")))
  expect_null(check(c(a = 1, a = 2), c(z = 1, z = 1)))
  expect_error(check(1:2, 1), "equal length")
  for (bad in list(c(1, NA), c(1, Inf), c(1, NaN), c("a", NA_character_),
                   factor(c("a", NA)), matrix(1:2), list(1, 2))) {
    expect_error(check(bad, 1:2), "unit_id")
    expect_error(check(1:2, bad), "trait_id")
  }
  expect_error(check(c(0, 0), c(1, 1)), class = "gllvmTMB_exact_gaussian_duplicate_cell")
  expect_error(check(c("a", "a"), c("x", "x")), "at most one observation")
  expect_error(check(factor(c("a", "a")), factor(c("b", "b"))),
               class = "gllvmTMB_exact_gaussian_duplicate_cell")
})

test_that("Woodbury rejects unsafe indices, counts and ranks with dense fallback", {
  disabled <- function(...) expect_identical(.guard_wood(...)$enabled, 0L)
  for (x in list(NULL, 0, -1, 1.5, NA_real_, Inf, "3", TRUE, c(2, 3),
                 matrix(3), 2^31, .Machine$integer.max)) {
    disabled(n_traits = x)
  }
  for (x in list(NULL, integer(), 1L, 1:3, c(0, 1), c(-1, 1), c(1.5, 1),
                 c(NA, 1), c(Inf, 1), c(1, 4), c("1", "1"), matrix(1, 2, 1))) {
    disabled(loading_ranks = x)
  }
  for (x in list(c(0, 1, 0, 1, 0, NA), c(0, 1, 0, 1, 0, Inf),
                 c(0, 1, 0, 1, 0, -1), c(0, 1, 0, 1, 0, 1.5),
                 as.character(rep(0:1, 3)), matrix(rep(0:1, 3)), rep(0L, 6))) {
    disabled(unit_id = x)
  }
  disabled(unit_id = c(0, 1, 0, 1, 0, 2))
  disabled(unit_id = integer(), trait_id = integer())
  disabled(trait_id = 0:2)
  disabled(trait_id = c(0, 0, 1, 1, 2, 3))
  disabled(trait_id = c(0, 0, 1, 1, 2, NA))
  disabled(trait_id = c(0, 0, 1, 1, 2, 2.5))
  disabled(trait_id = rep(0:1, 3))
  disabled(known_V = diag(6))
  disabled(loading_ranks = c(2, 2))
  expect_identical(.guard_wood(loading_ranks = c(1, 2))$enabled, 1L)
  expect_identical(.guard_wood(unit_id = as.double(rep(0:1, 3)))$enabled, 1L)
})

test_that("Woodbury validates both full kernels before block extraction", {
  I <- diag(2)
  K <- matrix(c(1, 0.25, 0.25, 1), 2)
  bad_kernels <- list(NULL, numeric(), 1:4, matrix(1, 0, 0), diag(1), diag(3),
                      matrix(1, 2, 3), matrix(NA_real_, 2, 2), matrix(Inf, 2, 2),
                      matrix("1", 2, 2), matrix(TRUE, 2, 2), matrix(1, 2, 2),
                      matrix(c(1, 2, 2, 1), 2), matrix(c(1, 0, 0.25, 1), 2),
                      diag(c(-1, 1)))
  for (bad in bad_kernels) {
    expect_identical(.guard_wood(kernel_matrices = list(bad, I))$enabled, 0L)
    expect_identical(.guard_wood(kernel_matrices = list(I, bad))$enabled, 0L)
  }
  for (ks in list(NULL, list(), list(I), list(I, I, I), I, list(K, K))) {
    expect_identical(.guard_wood(kernel_matrices = ks)$enabled, 0L)
  }
  near <- I
  near[1, 2] <- near[2, 1] <- 1e-14
  expect_identical(.guard_wood(kernel_matrices = list(K, near))$enabled, 0L)
  d <- .guard_wood(known_V = diag(6))
  expect_identical(dim(d$rotated_kernel_factor), c(2L, 3L, 1L, 2L))
  expect_identical(d$trait_count, integer(3))
  expect_identical(dim(d$trait_rows), c(3L, 1L))
  expect_true(all(d$trait_eigenvalues == 1))
})

test_that("Woodbury rotations reconstruct kernels for complete and ragged masks", {
  K <- matrix(c(1, 0.25, 0.25, 1), 2)
  out <- .guard_wood()
  expect_identical(out$enabled, 1L)
  expect_identical(out$eigenmode, 1L)
  expect_identical(out$identity_tier, 1L)
  expect_identical(out$base_tier, 0L)
  expect_identical(out$trait_count, rep(2L, 3))
  expect_identical(out$trait_rows, matrix(0:5, 3, 2, byrow = TRUE))
  expect_identical(dim(out$rotated_kernel_factor), c(2L, 3L, 2L, 2L))
  expect_true(all(is.finite(out$rotated_kernel_factor)))
  for (j in 1:3) {
    Q <- out$trait_eigenvectors[j, , ]
    expect_equal(crossprod(Q), diag(2), tolerance = 1e-12)
    expect_equal(Q %*% diag(out$trait_eigenvalues[j, ]) %*% t(Q), K, tolerance = 1e-12)
    for (r in 1:2) {
      L <- Q %*% out$rotated_kernel_factor[r, j, , ]
      expect_equal(tcrossprod(L), list(K, diag(2))[[r]], tolerance = 1e-12)
    }
  }
  swapped <- .guard_wood(kernel_matrices = list(diag(2), K))
  expect_identical(swapped$identity_tier, 0L)
  expect_identical(swapped$base_tier, 1L)
  ragged <- .guard_wood(unit_id = c(0, 1, 0, 1, 0), trait_id = c(0, 0, 1, 1, 2))
  expect_identical(ragged$enabled, 1L)
  expect_identical(ragged$eigenmode, 0L)
  expect_identical(ragged$trait_count, c(2L, 2L, 1L))
  expect_identical(ragged$trait_rows[3, 1], 4L)
  expect_equal(ragged$trait_eigenvalues[3, 1], 1)
  singleton <- .guard_wood(kernel_matrices = list(matrix(2, 1, 1), diag(1)),
                           unit_id = c(0, 0), trait_id = 0:1, n_traits = 2)
  expect_identical(singleton$enabled, 1L)
  expect_identical(dim(singleton$rotated_kernel_factor), c(2L, 2L, 1L, 1L))
})

test_that("objective routing is lazy, boundary-aware and synchronizes backend state", {
  calls <- 0L
  fast <- .guard_obj()
  dense <- .guard_obj(2)
  factory <- function() { calls <<- calls + 1L; dense }
  obj <- .guard_route(fast, factory)
  router <- attr(obj, "gllvmTMB_exact_pair_router")
  high <- .guard_par()
  low <- .guard_par(c(0, 0.2, 0, 0.4))
  edge <- .guard_par(c(0.0005, 0.2, 0.0005, 0.4))
  expect_identical(calls, 0L)
  expect_null(router$dense)
  expect_identical(obj$fn(high), 1)
  expect_equal(obj$gr(high), rep(1, 5))
  expect_equal(obj$he(high), diag(5))
  expect_identical(calls, 0L)
  expect_identical(obj$fn(edge), 2)
  expect_identical(calls, 1L)
  expect_equal(obj$gr(low), rep(2, 5))
  expect_equal(obj$he(low), diag(2, 5))
  expect_identical(calls, 1L)
  expect_identical(fast$env$last.par, low)
  expect_identical(fast$env$last.par.best, low)
  expect_identical(router$last_par, low)
  expect_identical(obj$report()$tag, 2)
  expect_identical(obj$report(high)$par, high)
  expect_identical(obj$fn(.guard_par(c(-0.01, 0.1, 0, 0.1))), 2)
  expect_identical(obj$fn(high), 1)
  expect_identical(router$last_par, high)
  expect_identical(.gllvmTMB_exact_pair_backend(obj, low), obj)
  expect_identical(fast$env$last.par, low)
  expect_identical(.gllvmTMB_exact_pair_backend(fast, low), fast)
  safe <- .guard_route(factory = function() stop("unexpected dense build"), safe = TRUE)
  expect_identical(safe$fn(low), 1)
  expect_identical(safe$report(low)$tag, 1)
})

test_that("objective and optimizer guards fail before poisoning the cached route", {
  for (x in list(0, -1, NA_real_, Inf, 1.5, c(1, 2), TRUE, "2")) {
    expect_error(.guard_route(nt = x), "n_traits")
    expect_error(.guard_route(nr = x), "n_tiers")
  }
  for (x in list(NA, 0, 1, NULL, c(TRUE, FALSE), matrix(TRUE))) {
    expect_error(.guard_route(safe = x), "boundary_safe")
  }
  expect_error(.guard_route(nt = 2^30, nr = 2), "product")
  expect_error(.guard_route(fast = NULL), "fast_obj")
  expect_error(.guard_route(fast = list(fn = identity)), "gr")
  expect_error(.guard_route(fast = list(fn = 1, gr = identity)), "fn")
  expect_error(.guard_route(factory = NULL), "make_dense_obj")
  bad_env <- .guard_obj()
  bad_env$env <- 1
  expect_error(.guard_route(fast = bad_env), "env")
  obj <- .guard_route()
  router <- attr(obj, "gllvmTMB_exact_pair_router")
  old <- router$last_par
  for (p in list(unname(old), old[-2], .guard_par(rep(1, 5)))) {
    expect_error(obj$fn(p), "Psi parameters are missing")
  }
  for (p in list(matrix(old), as.character(old))) {
    expect_error(obj$fn(p), "numeric vector")
  }
  expect_error(obj$gr(c(old, beta = 1)), "length")
  expect_error(obj$he(.guard_par(rep(.Machine$double.xmax, 4))), "Psi sums")
  expect_identical(router$last_par, old)
  expect_null(router$dense)
  expect_identical(router$fast$env$calls, 0L)
  low <- .guard_par(rep(0, 4))
  attempts <- 0L
  retry <- .guard_route(factory = function() {
    attempts <<- attempts + 1L
    if (attempts == 1L) list(fn = identity) else .guard_obj(2)
  })
  expect_error(retry$fn(low), "dense")
  expect_null(attr(retry, "gllvmTMB_exact_pair_router")$dense)
  expect_identical(retry$fn(low), 2)
  expect_identical(attempts, 2L)
  mismatch <- .guard_route(factory = function() .guard_obj(2, par = 1:3))
  expect_error(mismatch$fn(low), "parameter length")
  no_he <- .guard_obj(2)
  no_he$he <- NULL
  expect_error(.guard_route(factory = function() no_he)$he(low), "curvature")
  no_report <- .guard_obj()
  no_report$report <- NULL
  expect_error(.guard_route(fast = no_report)$report(old), "report")
  broken <- .guard_obj()
  attr(broken, "gllvmTMB_exact_pair_router") <- list()
  expect_error(.gllvmTMB_exact_pair_backend(broken, old), "router")
  attr(broken, "gllvmTMB_exact_pair_router") <- new.env(parent = emptyenv())
  expect_error(.gllvmTMB_exact_pair_backend(broken, old), "router")
})

test_that("data.frame coords are accepted and match matrix coords", {
  xy <- data.frame(lon = c(0.1, 0.7), lat = c(0.2, 0.9))
  for (extra in list(list(), list(spatial_range = 1, sigma2_spa = 0.3))) {
    a <- do.call(.guard_site, c(list(coords = xy), extra))
    b <- do.call(.guard_site, c(list(coords = as.matrix(xy)), extra))
    expect_identical(a$data, b$data)
    expect_identical(a$truth, b$truth)
    expect_identical(a$coords, xy)
    expect_identical(a$data$lon, xy$lon[as.integer(a$data$site)])
  }
})

test_that("1-d arrays such as tapply() results are accepted as vectors", {
  v <- c(0.1, 0.2, 0.3)
  a1 <- tapply(v, c("a", "b", "c"), identity)
  expect_length(dim(a1), 1L)
  # A named 1-d array can name the unit simulator's rows, as it did before.
  rows <- function(sim) {
    rownames(sim$data) <- NULL
    sim$data
  }
  for (fun in list(.guard_unit, .guard_site)) {
    for (arg in c("alpha", "psi_B", "psi_W", "sigma2_eps")) {
      expect_identical(rows(.guard_call(fun, arg, a1)),
                       rows(.guard_call(fun, arg, v)))
    }
  }
  for (arg in c("sigma2_sp", "sigma2_phy")) {
    expect_identical(.guard_site(Cphy = diag(3), sigma2_sp = a1)$data,
                     .guard_site(Cphy = diag(3), sigma2_sp = v)$data)
    expect_identical(do.call(.guard_site, c(list(Cphy = diag(3)),
                                            stats::setNames(list(a1), arg)))$data,
                     do.call(.guard_site, c(list(Cphy = diag(3)),
                                            stats::setNames(list(v), arg)))$data)
  }
  expect_identical(.guard_site(spatial_range = 1, sigma2_spa = a1)$data,
                   .guard_site(spatial_range = 1, sigma2_spa = v)$data)
})

test_that("psi_B and psi_W of other lengths are recycled as before", {
  for (fun in list(.guard_unit, .guard_site)) {
    for (arg in c("psi_B", "psi_W")) {
      for (x in list(c(0.1, 0.4), c(0.1, 0.2, 0.3, 0.4, 0.5))) {
        got <- .guard_call(fun, arg, x)
        ref <- .guard_call(fun, arg, rep_len(x, 3L))
        expect_identical(got$data, ref$data)
        expect_identical(got$truth[[arg]], rep_len(x, 3L))
      }
    }
  }
})

test_that("loading matrices keep their previously accepted ranks", {
  wide <- matrix(seq(0.1, 1.2, 0.1), 3, 4)
  for (fun in list(.guard_unit, .guard_site)) {
    for (arg in c("Lambda_B", "Lambda_W")) {
      sim <- .guard_call(fun, arg, wide)
      expect_identical(sim$truth[[arg]], wide)
      expect_true(all(is.finite(sim$data$value)))
    }
  }
  # Zero columns worked in simulate_unit_trait() only; it adds no draws.
  none <- matrix(0, 3, 0)
  expect_identical(.guard_unit(Lambda_B = none, Lambda_W = none)$data,
                   .guard_unit()$data)
})

test_that("data.frame beta and Cphy are accepted and match matrices", {
  beta <- matrix(c(0.1, 0.2, 0.3), 3, 1)
  C <- diag(3)
  C[1, 2] <- C[2, 1] <- 0.5
  a <- .guard_site(beta = as.data.frame(beta), Cphy = as.data.frame(C))
  b <- .guard_site(beta = beta, Cphy = C)
  expect_identical(a$data, b$data)
  expect_identical(a$truth$beta, as.data.frame(beta))
  expect_identical(a$Cphy, as.data.frame(C))
})

test_that("non-finite optimizer probes reach the backend instead of aborting", {
  obj <- .guard_route()
  old <- attr(obj, "gllvmTMB_exact_pair_router")$last_par
  for (p in list(replace(old, 1, Inf), replace(old, 2, NA_real_),
                 replace(old, 3, NaN))) {
    expect_no_error(obj$fn(p))
  }
})
