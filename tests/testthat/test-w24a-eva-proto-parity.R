# Pure R checks. No compilation, optimisation of model parameters or simulated data.
.w24a_eva_data <- function() {
  list(y = c(0, 1, 1, 0), n_trials = rep(1, 4), X = cbind(1, 1:4),
       unit_id = c(1, 1, 2, 2), trait_id = c(1, 2, 1, 2), q = 1)
}

.w24a_eva_fixture <- function() {
  list(N = 1L, T = 2L, q = 1L, unit_id = c(0, 0), trait_id = 0:1,
       X = matrix(1, 2, 1), beta = 0, y = c(0, 1), theta_rr = c(0, 0),
       a = matrix(0), log_A_diag = matrix(0), A_off = matrix(0, 1, 0),
       gaussian_sd = 1)
}

.w24a_eva_error <- function(expr, pattern) {
  err <- expect_error(expr, pattern, class = "rlang_error")
  expect_match(err$body[[">"]], "^[A-Z]")
}

test_that("EVA packs the diagonal first and computes lengths without integer overflow", {
  expect_identical(.eva_theta_length(1, 1), 1L)
  expect_identical(.eva_theta_length(50000L, 50000L), 1250025000L)
  expect_equal(.eva_unpack_theta(1:5, 3, 2), cbind(c(1, 3, 4), c(0, 2, 5)))
  expect_equal(.eva_unpack_theta(1:3, 2, 2), cbind(c(1, 3), c(0, 2)))
  for (bad in list(NULL, numeric(), NA, NaN, Inf, -Inf, 0, -1, 1.5, TRUE,
                   "2", 1:2, 2^31, matrix(1))) {
    .w24a_eva_error(.eva_theta_length(bad, 1), "T")
    .w24a_eva_error(.eva_theta_length(3, bad), "q")
    .w24a_eva_error(.eva_unpack_theta(1:3, 3, bad), "q")
  }
  .w24a_eva_error(.eva_theta_length(2, 3), "q")
  .w24a_eva_error(.eva_theta_length(65536L, 65536L), "length")
  for (bad in list(NULL, 1, 1:3, c(1, NA), c(NaN, 0), c(0, Inf),
                   c("1", "2"), list(1, 2), matrix(1:2))) {
    .w24a_eva_error(.eva_unpack_theta(bad, 2, 1), "theta_rr")
  }
})

test_that("EVA keeps both index bases, family defaults and trial handling", {
  d <- .w24a_eva_data()
  d$n_trials <- rep(3, 4)
  b <- do.call(.eva_validate_data, d)
  expect_identical(b$unit_id, c(0L, 0L, 1L, 1L))
  expect_identical(b$trait_id, c(0L, 1L, 0L, 1L))
  expect_identical(b$n_trials, d$n_trials)
  expect_identical(b$link, "logit")
  d$unit_id <- b$unit_id
  d$trait_id <- b$trait_id
  expect_identical(do.call(.eva_validate_data, d), b)
  d$family <- "poisson"
  p <- do.call(.eva_validate_data, d)
  expect_identical(p$link, "log")
  expect_identical(p$n_trials, rep(1, 4))
  d$family <- "gaussian_anchor"
  d$y <- d$y - 0.5
  g <- do.call(.eva_validate_data, d)
  expect_identical(g$link, "identity")
  expect_identical(g$y, d$y)
})

test_that("EVA checks finite inputs before replacing trials or inferring indices", {
  for (family in c("binomial", "poisson", "gaussian_anchor")) {
    for (field in c("y", "X", "n_trials", "unit_id", "trait_id", "q")) {
      for (bad in c(NA_real_, NaN, Inf, -Inf)) {
        d <- .w24a_eva_data()
        d$family <- family
        d[[field]][1] <- bad
        .w24a_eva_error(do.call(.eva_validate_data, d), field)
      }
    }
  }
  for (bad in list(NA_character_, NA, NaN, Inf, NULL, "gamma", "", 1, c("poisson", "binomial"))) {
    d <- c(.w24a_eva_data(), list(family = bad))
    .w24a_eva_error(do.call(.eva_validate_data, d), "family")
  }
})

test_that("EVA rejects inconsistent counts, grids and model settings", {
  check <- function(field, value, pattern = field, family = "binomial") {
    d <- .w24a_eva_data()
    d$family <- family
    d[[field]] <- value
    .w24a_eva_error(do.call(.eva_validate_data, d), pattern)
  }
  for (field in c("unit_id", "trait_id")) {
    for (bad in list(c(0, 1, 1, 3), c(0, 0, 1.5, 1), c(-1, 0, 0, 1), rep("1", 4))) {
      check(field, bad)
    }
  }
  check("trait_id", c(1, 1, 2, 2), "complete")
  check("q", 3)
  check("q", 7)
  check("N", 2^31)
  check("T", 1.5)
  check("X", matrix(1, 4, 2), "rank")
  check("unique", TRUE)
  check("link", "probit")
  check("n_trials", 1)
  check("n_trials", c(0, 1, 1, 1))
  check("n_trials", rep(1.5, 4))
  check("y", 0:3)
  check("n_trials", rep(2^31, 4))
  check("y", rep(2^31, 4), family = "poisson")
  check("y", rep(-1, 4), family = "poisson")
  check("y", rep(0.5, 4), family = "poisson")
  check("gaussian_sd", 0, family = "gaussian_anchor")
})

test_that("Gate-1 validates dimensions, complete pairs and numeric family codes", {
  x <- .w24a_eva_fixture()
  expect_identical(.eva_validate_fixture(x, 1L), x)
  x$y[1] <- -0.25
  expect_identical(.eva_validate_fixture(x, 0), x)
  .w24a_eva_error(.eva_validate_fixture(x, 1), "Bernoulli")
  for (bad in list(NULL, NA, NaN, Inf, 2, 0.5, 0:1, "1", TRUE)) {
    .w24a_eva_error(.eva_validate_fixture(x, bad), "family")
  }
  for (field in setdiff(names(x), "A_off")) {
    for (bad in c(NA_real_, NaN, Inf, -Inf)) {
      z <- x
      z[[field]][1] <- bad
      .w24a_eva_error(.eva_validate_fixture(z, 0L), field)
    }
  }
  for (field in c("a", "log_A_diag", "A_off")) {
    z <- x
    z[[field]] <- matrix(0, 2, 1)
    .w24a_eva_error(.eva_validate_fixture(z, 0L), field)
  }
  for (ids in list(0, c(0, 0), c(0, 0.5), 1:2)) {
    x$trait_id <- ids
    .w24a_eva_error(.eva_validate_fixture(x, 0L), "trait_id")
  }
  x$beta <- NULL
  .w24a_eva_error(.eva_validate_fixture(x, 0L), "fields")
})

test_that("AGHQ validates the order and only needs the one-unit Bernoulli inputs", {
  x <- .w24a_eva_fixture()[c("N", "T", "q", "y", "X", "beta", "theta_rr")]
  # Zero loadings and zero intercept give two independent fair Bernoulli trials.
  expect_equal(.eva_aghq_marginal_q1(x, 7), -2 * log(2), tolerance = 1e-10)
  for (bad in list(NULL, NA, Inf, -Inf, NaN, "7", TRUE, 0, -1, 1, 4, 7.5, 3:5, 2^31)) {
    .w24a_eva_error(.eva_aghq_marginal_q1(x, bad), "H")
  }
  for (field in names(x)) {
    .w24a_eva_error(.eva_aghq_marginal_q1(x[names(x) != field], 7), field)
    z <- x
    z[[field]][1] <- Inf
    .w24a_eva_error(.eva_aghq_marginal_q1(z, 7), field)
  }
  for (bad in list(list(y = 1), list(y = c(0, 2)), list(beta = 1:2),
                   list(X = 1:2), list(theta_rr = 0), list(q = 2), list(N = 2))) {
    z <- x
    z[names(bad)] <- bad
    .w24a_eva_error(.eva_aghq_marginal_q1(z, 7), names(bad))
  }
})

test_that("softplus stays stable at extreme logits", {
  expect_equal(.eva_softplus_R(c(-1000, 0, 1000)), c(0, log(2), 1000))
})
