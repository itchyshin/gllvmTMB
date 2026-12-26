test_that("nested kernels require one matching family and link per entry", {
  kernel <- .aghq_nested_kernel_for
  expect_identical(kernel(2L, 0L)$name, "poisson_log")
  expect_identical(kernel(c(1, 1), c(0, 0))$name, "binomial_logit")
  expect_null(kernel(1:2, c(0, 0)))
  expect_null(kernel(2, 1))
  expect_null(kernel(integer(), integer()))
  for (x in list(NULL, integer(), NA_integer_, NaN, Inf, -Inf, TRUE, "2",
                 matrix(2), c(2, 2))) {
    expect_null(kernel(x, 0L))
  }
  for (x in list(NULL, integer(), NA_real_, FALSE, "0", matrix(0), c(0, 0))) {
    expect_null(kernel(2L, x))
  }
  expect_silent(expect_null(kernel(rep(2L, 3), integer(2))))
})

test_that("nested admission distinguishes other routes from invalid panels", {
  panel <- list(n_traits = 3L, n_sites = 2L, X_fix = matrix(1, 6, 1),
                is_y_observed = rep(1L, 6), site_id = rep(0:1, 3),
                trait_id = rep(0:2, each = 2), weights_i = rep(1, 6),
                diag_B_skip = integer(3), n_trials = rep(2, 6),
                family_id_vec = rep(1L, 6), link_id_vec = integer(6))
  pars <- c("b_fix", rep("theta_rr_B", 3), rep("theta_diag_B", 3))
  admit <- function(data = panel, k = 9L, d = 1L, explicit = TRUE,
                    structure_ok = TRUE, random = c("z_B", "s_B"), ridge = FALSE) {
    .aghq_nested_admission(k, explicit, d, data, list(), pars, random, structure_ok, ridge)
  }
  expect_identical(admit()$kernel$name, "binomial_logit")
  expect_null(admit(k = 1L))
  expect_null(admit(explicit = FALSE, d = NULL))
  expect_null(admit(structure_ok = NA))
  expect_null(admit(random = c("s_B", NA, "z_B")))
  expect_match(admit(k = 8L)$reason, "at least 9")
  expect_match(admit(ridge = TRUE)$reason, "ridge")
  expect_match(admit(within(panel, n_trials[1] <- 1))$reason, "two trials")
  for (x in list(NA_real_, NaN, Inf, 0, -1, 1.5, 1:2, numeric(), TRUE, "9")) {
    expect_error(admit(k = x), "positive integer")
    expect_error(admit(d = x), "positive integer")
  }
  for (bad in list(
    list(n_sites = NA), list(n_traits = 0), list(is_y_observed = integer(6)),
    list(is_y_observed = c(NA, rep(1L, 5))), list(diag_B_skip = integer()),
    list(site_id = c(2, 1, 0, 1, 0, 1)), list(trait_id = rep(0.5, 6)),
    list(weights_i = rep(NA_real_, 6)), list(n_trials = rep(Inf, 6)),
    list(n_trials = rep(2.5, 6)), list(family_id_vec = integer()),
    list(link_id_vec = 0L), list(link_id_vec = rep(NA_integer_, 6))
  )) {
    data <- panel
    data[names(bad)] <- bad
    expect_silent(result <- admit(data))
    expect_null(result$kernel)
    expect_type(result$reason, "character")
    expect_type(result$action, "character")
  }
  extra <- panel
  extra$is_y_observed[1] <- 0L
  extra$n_trials[1] <- extra$weights_i[1] <- NA_real_
  expect_match(admit(extra)$reason, "missing cells")
})

test_that("agreement reserves positive infinity for failed starts", {
  agree <- .aghq_nested_starts_agree
  expect_true(agree(c(1, 1), 0)$agree)
  expect_false(agree(c(-2000000000L, 2000000000L))$agree)
  expect_true(agree(c(1, 1.5), 0.5)$agree)
  expect_false(agree(c(1, 2, Inf))$agree)
  expect_true(is.na(agree(c(1, 1, Inf))$agree))
  expect_identical(agree(Inf), list(agree = NA, spread = NA_real_))
  for (x in list(numeric(), c(1, NA), c(1, NaN), -Inf, TRUE, "1", matrix(1))) {
    expect_error(agree(x), "objective values")
  }
  for (x in list(numeric(), NA, NaN, Inf, -1, 1:2, "0", matrix(1))) {
    expect_error(agree(1, x), "tolerance")
  }
})

test_that("fixed draws restore the random stream on success and failure", {
  withr::local_seed(29)
  before <- .Random.seed
  kind <- RNGkind()
  draw <- .aghq_nested_fixed_draws
  expect_identical(draw(stats::rnorm(4)), draw(stats::rnorm(4)))
  expect_equal(draw(list(matrix(1:4, 2))), list(matrix(1:4, 2)))
  expect_error(draw(), "draws")
  for (x in list(NULL, NA, Inf, numeric(), list(), list(1, NaN), "1")) {
    expect_error(draw(x), "draws")
  }
  expect_error(draw({ stats::runif(1); sqrt("bad") }))
  expect_identical(RNGkind(), kind)
  expect_identical(.Random.seed, before)
})

test_that("random starts validate counts and packed indices before drawing", {
  random <- .aghq_nested_random_starts
  problem <- list(loading = 2:3, diagonal = 4L)
  base <- c(10, 0, 0, 0)
  starts <- random(problem, base, 2)
  expect_length(starts, 2)
  expect_identical(starts, random(problem, base, 2L))
  expect_identical(starts[[1]][1], 10)
  expect_false(identical(starts[[1]], starts[[2]]))
  for (x in list(NA, Inf, -1, 0, 1.5, 1:2, numeric(), TRUE, "1")) {
    expect_error(random(problem, base, x), "count")
  }
  for (i in list(0L, 2L, 5L, 3.5, NA_integer_, c(4, 4), integer())) {
    expect_error(random(list(loading = 2:3, diagonal = i), base), "indices")
  }
  expect_error(random(problem, c(NA, 0, 0, 0)), "parameter vector")
})

test_that("nested certificates and optimisation check inputs before evaluation", {
  problem <- list(diagonal = 2L, evaluate = function(par, gradient = FALSE) {
    list(value = sum(par^2), gradient = 2 * par, mode_residual = 0)
  })
  certify <- .aghq_nested_certify
  optimise <- .aghq_nested_optimise
  par <- c(1, 0.5)
  expect_equal(certify(problem, par, 1e-6)$grad_max, 2)
  expect_equal(certify(problem, c(1, 0), 0)$n_boundary, 1L)
  for (x in list(numeric(), c(1, NA), c(1, Inf), c(NaN, 2), matrix(par), "1")) {
    expect_error(certify(problem, x, 0), "parameter vector")
    expect_error(optimise(problem, x, 0), "parameter vector")
  }
  for (x in list(-1, NA_real_, Inf, numeric(), 1:2, FALSE, "1")) {
    expect_error(certify(problem, par, x), "floor")
    expect_error(optimise(problem, par, x), "floor")
    expect_error(certify(problem, par, 0, edge = x), "threshold")
    expect_error(optimise(problem, par, 0, factr = x), "factr")
    expect_error(optimise(problem, par, 0, maxit = x), "maxit")
  }
  expect_error(certify(problem, par, 0.01, edge = 0.01), "threshold")
  expect_error(optimise(problem, par, 0, maxit = 1.5), "maxit")
  for (x in list(numeric(), 1:3, c(1, Inf), NA, matrix(par))) {
    expect_error(optimise(problem, par, 0, shift = x), "shift")
  }
  fit <- optimise(problem, par, 0.1, shift = c(0, 0))
  expect_equal(fit$par, c(0, 0.1), tolerance = 1e-6)
  problem$diagonal <- 3L
  expect_error(certify(problem, par, 0), "indices")
  expect_error(optimise(problem, par, 0), "indices")
})

test_that("a nonfinite objective at the centre cannot pass a certificate", {
  problem <- list(diagonal = 2L, evaluate = function(par) {
    list(value = if (all(par == 1)) Inf else 0, mode_residual = 0)
  })
  expect_identical(.aghq_nested_certify(problem, c(1, 1), 0)$grad_max, Inf)
})
