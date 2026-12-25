## Pure-R contracts for the internal count-family LA-MSPL atoms.
## No model fitting, compilation, simulation or Julia process is needed.

## Shape exceptions are opt-in: scalar and ordinary vector contracts
## continue to reject empty inputs and matrices unless explicitly allowed.
count_bad_numeric <- function(allow_empty = FALSE) {
  bad <- list(
    NULL, "1", TRUE, factor("1"), list(1), 1 + 0i,
    as.Date("2020-01-01"), structure(1, class = "invalid_numeric"),
    NA_real_, NaN, Inf, -Inf
  )
  if (!allow_empty) {
    bad <- c(bad, list(numeric()))
  }
  bad
}

count_bad_vectors <- function(allow_empty = FALSE, allow_column = FALSE) {
  bad <- c(
    count_bad_numeric(allow_empty = allow_empty),
    list(
      matrix(1, 1L, 2L), matrix(1, 2L, 2L),
      array(1, dim = c(1L, 1L, 1L))
    )
  )
  if (!allow_column) {
    bad <- c(bad, list(matrix(1), matrix(1:2, ncol = 1L)))
  } else {
    bad <- c(bad, list(
      matrix("1"), matrix(TRUE), matrix(1 + 0i),
      matrix(NA_real_), matrix(NaN), matrix(Inf), matrix(-Inf),
      structure(matrix(1), class = "invalid_matrix"),
      matrix(numeric(), 1L, 0L)
    ))
    if (!allow_empty) {
      bad <- c(bad, list(matrix(numeric(), 0L, 1L)))
    }
  }
  bad
}

count_bad_matrices <- function(allow_zero_cols = FALSE) {
  bad <- list(
    NULL, numeric(), 1, c(1, 2), data.frame(x = 1),
    matrix("1"), matrix(TRUE), matrix(1 + 0i),
    matrix(numeric(), 0L, 1L), matrix(numeric(), 0L, 0L),
    array(1, dim = c(1L, 1L, 1L)),
    matrix(NA_real_), matrix(NaN), matrix(Inf), matrix(-Inf),
    structure(matrix(1), class = "invalid_matrix")
  )
  if (!allow_zero_cols) {
    bad <- c(bad, list(matrix(numeric(), 1L, 0L)))
  }
  bad
}

count_nb_atoms <- function() {
  list(
    nb1 = list(
      moments = gllvmTMB:::.gllvmTMB_mspl_nbinom1_trait_moments,
      phi_hat = gllvmTMB:::.gllvmTMB_mspl_nbinom1_phi_hat,
      wbar = gllvmTMB:::.gllvmTMB_mspl_nbinom1_wbar,
      trait_wbar = gllvmTMB:::.gllvmTMB_mspl_nbinom1_trait_wbar,
      info = gllvmTMB:::.gllvmTMB_mspl_nbinom1_info_size,
      rate = gllvmTMB:::.gllvmTMB_mspl_nbinom1_rate,
      loading = gllvmTMB:::.gllvmTMB_mspl_nbinom1_loading_atom,
      jeffreys = gllvmTMB:::.gllvmTMB_mspl_nbinom1_jeffreys
    ),
    nb2 = list(
      moments = gllvmTMB:::.gllvmTMB_mspl_nbinom2_trait_moments,
      phi_hat = gllvmTMB:::.gllvmTMB_mspl_nbinom2_phi_hat,
      wbar = gllvmTMB:::.gllvmTMB_mspl_nbinom2_wbar,
      trait_wbar = gllvmTMB:::.gllvmTMB_mspl_nbinom2_trait_wbar,
      info = gllvmTMB:::.gllvmTMB_mspl_nbinom2_info_size,
      rate = gllvmTMB:::.gllvmTMB_mspl_nbinom2_rate,
      loading = gllvmTMB:::.gllvmTMB_mspl_nbinom2_loading_atom,
      jeffreys = gllvmTMB:::.gllvmTMB_mspl_nbinom2_jeffreys
    )
  )
}

test_that("shared numeric guards keep caller shape exceptions independent", {
  validate <- gllvmTMB:::.gllvmTMB_mspl_count_numeric
  validate_matrix <- gllvmTMB:::.gllvmTMB_mspl_count_matrix
  empty_column <- matrix(numeric(), 0L, 1L)
  zero_cols <- matrix(numeric(), 2L, 0L)
  column <- matrix(1:3, ncol = 1L)
  row <- matrix(1:3, nrow = 1L)

  expect_error(validate(numeric(), "x"), "length")
  expect_error(validate(column, "x"), "dimension")
  expect_error(validate(column, "x", allow_empty = TRUE), "dimension")
  expect_error(validate(numeric(), "x", allow_column = TRUE), "length")
  expect_error(validate(empty_column, "x", allow_column = TRUE), "length")
  expect_error(validate(row, "x", allow_column = TRUE), "dimension")
  expect_error(validate(zero_cols, "x", allow_column = TRUE), "dimension")
  expect_error(validate(numeric(), "x", scalar = TRUE, allow_empty = TRUE),
               "length")
  expect_error(validate(column, "x", scalar = TRUE, allow_column = TRUE),
               "length")
  expect_error(validate(NULL, "x", allow_empty = TRUE), "numeric")
  expect_error(validate(matrix(NA_real_), "x", allow_column = TRUE), "finite")
  expect_error(validate(matrix(-1), "x", allow_column = TRUE, count = TRUE),
               "non-negative")
  expect_error(validate(matrix(0.5), "x", allow_column = TRUE, count = TRUE),
               "whole-number")

  expect_identical(validate(integer(), "x", allow_empty = TRUE), numeric())
  expect_identical(validate(column, "x", allow_column = TRUE), c(1, 2, 3))
  expect_identical(
    validate(empty_column, "x", allow_empty = TRUE, allow_column = TRUE),
    numeric()
  )
  expect_identical(validate(row, "x", allow_matrix = TRUE), c(1, 2, 3))
  expect_error(validate(zero_cols, "x", allow_matrix = TRUE), "length")
  expect_identical(
    validate(zero_cols, "x", allow_matrix = TRUE, allow_empty = TRUE),
    numeric()
  )
  expect_error(validate_matrix(zero_cols, "X"), "X")
  expect_identical(
    validate_matrix(zero_cols, "Lambda", allow_zero_cols = TRUE),
    zero_cols
  )
  expect_error(
    validate_matrix(empty_column, "Lambda", allow_zero_cols = TRUE),
    "Lambda"
  )
})

test_that("Poisson event counts preserve matrix input and the unit floor", {
  events <- gllvmTMB:::.gllvmTMB_mspl_poisson_event_count
  expect_identical(events(0), 1)
  expect_identical(events(integer(4L)), 1)
  expect_identical(events(c(0L, 1L, 2L, 3L)), 6)
  expect_identical(events(matrix(0:3, 2L)), 6)
  expect_identical(events(c(a = 2, b = 5)), 7)
  expect_identical(events(matrix(0, 2L, 3L)), 1)
  expect_identical(events(numeric()), 1)
  expect_identical(events(integer()), 1)
  expect_identical(events(matrix(numeric(), 0L, 1L)), 1)
  expect_identical(events(matrix(numeric(), 2L, 0L)), 1)
  expect_identical(events(matrix(numeric(), 0L, 0L)), 1)
  expect_identical(events(matrix(1:3, ncol = 1L)), 6)
  expect_identical(events(matrix(1:3, nrow = 1L)), 6)

  for (bad in count_bad_numeric(allow_empty = TRUE)) {
    expect_error(events(bad), "y")
  }
  for (bad in list(
    -1, 0.5, c(1, -1), c(0, 2.5), c(0, NA_real_),
    matrix(c(1, Inf)), matrix(-1), matrix(0.5),
    matrix("1"), matrix(TRUE), matrix(1 + 0i),
    structure(matrix(1), class = "invalid_matrix"),
    array(1, c(1L, 1L, 1L)), array(numeric(), c(0L, 1L, 1L))
  )) {
    expect_error(events(bad), "y")
  }
  expect_error(events(rep(.Machine$double.xmax, 2L)), "event count")
})

test_that("Poisson rate validates scalar counts and retains its closed form", {
  rate <- gllvmTMB:::.gllvmTMB_mspl_poisson_rate
  expect_identical(rate(1, 0), 2)
  expect_identical(rate(4L, 1L), 4)
  expect_identical(rate(9, 36), 1)
  expect_equal(rate(3, 11), 2 * sqrt(3 / 11))
  expect_gt(rate(5, 10), rate(5, 20))
  expect_gt(rate(5, 10), rate(4, 10))

  for (bad in c(count_bad_vectors(), list(0, -1, 1.5, c(1, 2)))) {
    expect_error(rate(bad, 1), "p_free")
  }
  for (bad in c(count_bad_vectors(), list(-1, 1.5, c(1, 2)))) {
    expect_error(rate(1, bad), "event_count")
  }
})

test_that("all loading atoms reject malformed loadings and invalid weights", {
  atoms <- list(
    gllvmTMB:::.gllvmTMB_mspl_poisson_loading_atom,
    gllvmTMB:::.gllvmTMB_mspl_nbinom1_loading_atom,
    gllvmTMB:::.gllvmTMB_mspl_nbinom2_loading_atom
  )
  for (atom in atoms) {
    for (bad in count_bad_matrices(allow_zero_cols = TRUE)) {
      expect_error(atom(bad, 1), "Lambda")
    }
    for (bad in c(count_bad_vectors(allow_column = TRUE), list(-1))) {
      expect_error(atom(matrix(1), bad), "ybar|wbar")
    }
    expect_error(atom(diag(2), 1), "n_traits")
    expect_error(atom(diag(2), 1:3), "n_traits")
    expect_error(atom(diag(2), matrix(1)), "n_traits")
    expect_error(atom(diag(2), matrix(1:2, nrow = 1L)), "dimension")
    expect_error(atom(diag(2), c(1, -1)), "non-negative")
    expect_error(atom(diag(2), matrix(c(1, -1))), "non-negative")
    expect_error(atom(diag(2), c(1, NA_real_)), "finite")
    expect_error(atom(diag(2), matrix(c(1, Inf))), "finite")
    expect_error(atom(matrix(numeric(), 2L, 0L), 1), "n_traits")
    expect_error(atom(matrix(numeric(), 1L, 0L), -1), "non-negative")
    expect_error(atom(matrix(1e200), 1), "loading norms")
    expect_error(atom(matrix(1e150), 1e100), "loading atom")
  }
})

test_that("loading atoms have the stated radial and zero-weight invariances", {
  atoms <- list(
    gllvmTMB:::.gllvmTMB_mspl_poisson_loading_atom,
    gllvmTMB:::.gllvmTMB_mspl_nbinom1_loading_atom,
    gllvmTMB:::.gllvmTMB_mspl_nbinom2_loading_atom
  )
  Lambda <- rbind(c(3, 4), c(0, 2), c(1, -1))
  weights <- c(2, 0, 1.5)
  expected <- sqrt(51) - 1 + sqrt(4) - 1
  Q <- matrix(c(0, -1, 1, 0), 2L)
  perm <- c(3L, 1L, 2L)

  for (atom in atoms) {
    value <- atom(Lambda, weights)
    expect_equal(value, expected)
    expect_true(is.finite(value))
    expect_gt(value, 0)
    expect_identical(atom(-Lambda, weights), value)
    expect_identical(atom(Lambda, matrix(weights, ncol = 1L)), value)
    expect_equal(atom(Lambda %*% Q, weights), value)
    expect_equal(atom(Lambda[perm, ], weights[perm]), value)
    expect_identical(atom(Lambda, rep(0, 3L)), 0)
    expect_identical(atom(matrix(0, 3L, 2L), weights), 0)
    expect_identical(atom(matrix(numeric(), 1L, 0L), 1), 0)
    expect_identical(atom(matrix(numeric(), 3L, 0L), weights), 0)
    expect_identical(
      atom(matrix(numeric(), 3L, 0L), matrix(weights, ncol = 1L)), 0
    )
    expect_identical(atom(matrix(1e200), matrix(0)), 0)
    expect_equal(atom(matrix(2, 1L), 2), 2)
    expect_equal(atom(matrix(2, 1L), matrix(2)), 2)
    expect_gt(atom(2 * Lambda, weights), value)
  }
})

test_that("Poisson Jeffreys validates the design and linear predictor", {
  J <- gllvmTMB:::.gllvmTMB_mspl_poisson_jeffreys
  for (bad in count_bad_matrices()) {
    expect_error(J(bad, 0), "X")
  }
  for (bad in count_bad_vectors(allow_column = TRUE)) {
    expect_error(J(matrix(1), bad), "eta")
  }
  expect_error(J(diag(2), 0), "eta")
  expect_error(J(diag(2), 0:2), "eta")
  expect_error(J(diag(2), matrix(0)), "eta")
  expect_error(J(diag(2), matrix(0:1, nrow = 1L)), "dimension")
  expect_error(J(diag(2), c(0, Inf)), "eta")
  expect_error(J(diag(2), matrix(c(0, Inf))), "finite")
  expect_error(J(matrix(1e200), 0), "information matrix")
})

test_that("Poisson Jeffreys is the logistic working-weight twin", {
  J <- gllvmTMB:::.gllvmTMB_mspl_poisson_jeffreys
  X <- cbind(1, c(-1, 0, 1, 2))
  eta <- c(-2, -0.5, 0.5, 2)
  mu <- stats::plogis(eta)
  w <- mu * (1 - mu)
  I <- crossprod(X, X * w)
  expected <- 0.5 * as.numeric(determinant(I, logarithm = TRUE)$modulus)

  expect_equal(I, t(I))
  expect_true(all(eigen(I, symmetric = TRUE)$values > 0))
  expect_equal(J(X, eta), expected)
  expect_equal(J(X, matrix(eta, ncol = 1L)), expected)
  expect_identical(J(matrix(1), matrix(1)), J(matrix(1), 1))
  expect_equal(J(X, -eta), expected)
  expect_equal(J(-X, eta), expected)
  expect_equal(J(X, eta), J(X[4:1, ], eta[4:1]))
  expect_equal(J(matrix(1, 4L), rep(0, 4L)), 0)
  expect_equal(J(diag(2), c(0, 0)), log(0.25))
  expect_identical(J(matrix(0, 2L, 1L), c(0, 0)), -Inf)
  expect_identical(J(matrix(1), 1000), -Inf)
  expect_false(isTRUE(all.equal(
    J(X, eta),
    0.5 * as.numeric(determinant(
      crossprod(X, X * exp(eta)), logarithm = TRUE
    )$modulus)
  )))
})

test_that("negative-binomial moments validate counts and trait identifiers", {
  bad_inputs <- count_bad_vectors(allow_empty = TRUE, allow_column = TRUE)
  for (a in count_nb_atoms()) {
    for (bad in c(bad_inputs, list(-1, 0.5))) {
      expect_error(a$moments(bad, 1), "y")
    }
    for (bad in c(
      bad_inputs,
      list(0, -1, 1.5, .Machine$integer.max + 1)
    )) {
      expect_error(a$moments(1, bad), "trait_id")
    }
    expect_error(a$moments(numeric(), 1), "equal length")
    expect_error(a$moments(1, integer()), "equal length")
    expect_error(a$moments(matrix(numeric(), 0L, 1L), 1), "equal length")
    expect_error(a$moments(1:3, 1:2), "equal length")
    expect_error(a$moments(matrix(1:2, nrow = 1L), 1:2), "dimension")
    expect_error(a$moments(1:2, matrix(1:2, nrow = 1L)), "dimension")
    expect_error(a$moments(matrix(c(1, -1)), 1:2), "non-negative")
    expect_error(a$moments(matrix(c(1, 0.5)), 1:2), "whole-number")
    expect_error(a$moments(1:2, matrix(c(1, 0))), "positive")
    expect_error(a$moments(1:2, matrix(c(1, 1.5))), "whole-number")
    expect_error(a$moments(c(1, NA_real_), c(1, 1)), "finite")
    expect_error(a$moments(c(1, 2), c(1, NaN)), "finite")
    expect_error(a$moments(c(0, 1e200), c(1, 1)), "trait moments")
  }
})

test_that("trait moments preserve sorting, integer fields and sample variance", {
  y <- c(4L, 0L, 2L, 0L, 6L, 7L)
  id <- c(3L, 1L, 3L, 1L, 3L, 8L)
  expected <- data.frame(
    trait = c(1L, 3L, 8L),
    n = c(2L, 3L, 1L),
    ybar = c(0, 4, 7),
    s2 = c(0, 4, 0)
  )
  empty <- data.frame(
    trait = integer(), n = integer(), ybar = numeric(), s2 = numeric()
  )
  empty_column <- matrix(numeric(), 0L, 1L)
  for (a in count_nb_atoms()) {
    expect_identical(a$moments(y, id), expected)
    expect_identical(a$moments(rev(y), rev(id)), expected)
    expect_identical(a$moments(as.numeric(y), as.numeric(id)), expected)
    expect_identical(a$moments(matrix(y), id), expected)
    expect_identical(a$moments(y, matrix(id)), expected)
    expect_identical(a$moments(matrix(y), matrix(id)), expected)
    expect_identical(a$moments(numeric(), integer()), empty)
    expect_identical(a$moments(empty_column, empty_column), empty)
    expect_identical(a$moments(integer(), empty_column), empty)
    expect_identical(
      a$moments(0, 1),
      data.frame(trait = 1L, n = 1L, ybar = 0, s2 = 0)
    )
    expect_identical(a$moments(matrix(0), matrix(1)), a$moments(0, 1))
  }
})

test_that("negative-binomial moment estimators validate paired inputs", {
  for (a in count_nb_atoms()) {
    for (bad in c(count_bad_vectors(), list(-1))) {
      expect_error(a$phi_hat(bad, 1), "ybar")
      expect_error(a$phi_hat(1, bad), "s2")
    }
    expect_error(a$phi_hat(c(1, 2), 1), "equal length")
    expect_error(a$phi_hat(1, c(1, 2)), "equal length")
    expect_error(a$phi_hat(c(0, 1), c(0, Inf)), "s2")
    expect_error(a$phi_hat(c(0, -1), c(0, 1)), "ybar")
  }

  nb1 <- gllvmTMB:::.gllvmTMB_mspl_nbinom1_phi_hat
  nb2 <- gllvmTMB:::.gllvmTMB_mspl_nbinom2_phi_hat
  expect_error(nb1(1e-300, 1e100), "variance-to-mean")
  expect_error(nb2(1e-200, 1), "phi_hat")
  ## The representable ratio must survive overflow of a naive ybar^2.
  expect_equal(nb2(1e200, 2e200), 1e200)
  expect_error(nb2(1e308, 1.1e308), "phi_hat")
})

test_that("moment dispersions retain family-specific Poisson limits", {
  nb1 <- gllvmTMB:::.gllvmTMB_mspl_nbinom1_phi_hat
  nb2 <- gllvmTMB:::.gllvmTMB_mspl_nbinom2_phi_hat
  limit1 <- gllvmTMB:::.gllvmTMB_mspl_nbinom1_phi_poisson_limit
  limit2 <- gllvmTMB:::.gllvmTMB_mspl_nbinom2_phi_poisson_limit
  expect_identical(limit1, 1e-8)
  expect_identical(limit2, 1e8)

  ybar <- c(0, 1, 2, 2, 4)
  s2 <- c(0, 0, 2, 6, 12)
  expect_identical(nb1(ybar, s2), c(limit1, limit1, limit1, 2, 2))
  expect_identical(nb2(ybar, s2), c(limit2, limit2, limit2, 1, 2))
  expect_identical(nb1(1, 1 + 1e-9), limit1)
  expect_identical(nb2(1, 1 + 1e-9), limit2)
  expect_identical(nb1(0, 1), limit1)
  expect_identical(nb2(0, 1), limit2)
  expect_equal(nb1(2, 8), 3)
  expect_equal(nb2(2, 8), 4 / 6)
})

test_that("negative-binomial weights require matching, finite positive dispersions", {
  for (a in count_nb_atoms()) {
    for (bad in c(count_bad_vectors(), list(-1))) {
      expect_error(a$wbar(bad, 1), "ybar")
    }
    for (bad in c(count_bad_vectors(), list(0, -1))) {
      expect_error(a$wbar(1, bad), "phi_hat")
      expect_error(a$wbar(0, bad), "phi_hat")
    }
    expect_error(a$wbar(c(0, 1), 1), "equal length")
    expect_error(a$wbar(1, c(1, 2)), "equal length")
    expect_error(a$wbar(c(0, 1), c(1, 0)), "phi_hat")
    expect_identical(a$wbar(c(0, 0), c(1, 2)), c(0, 0))
  }

  w <- gllvmTMB:::.gllvmTMB_mspl_nbinom2_wbar
  ## Equal positive operands give half the operand even when either
  ## the naive product or the naive denominator would overflow.
  for (large in c(1e200, .Machine$double.xmax)) {
    result <- w(large, large)
    expect_true(is.finite(result))
    expect_equal(result, large / 2)
    expect_error(w(large, Inf), "phi_hat")
    expect_error(w(Inf, large), "ybar")
  }
})

test_that("nbinom2 weights have the closed form and expected bounds", {
  w <- gllvmTMB:::.gllvmTMB_mspl_nbinom2_wbar
  mu <- c(0, 1, 2, 4, 10)
  phi <- c(1, 1, 2, 4, 5)
  result <- w(mu, phi)
  expect_equal(result, c(0, 0.5, 1, 2, 10 / 3))
  expect_equal(result, mu * phi / (phi + mu))
  expect_true(all(is.finite(result)))
  expect_true(all(result >= 0))
  expect_true(all(result[-1] < mu[-1]))
  expect_true(all(result[-1] < phi[-1]))
  expect_equal(w(mu[-1], phi[-1]), w(phi[-1], mu[-1]))
  expect_gt(w(2, 4), w(2, 1))
  expect_equal(w(2, 1e8), 2 * 1e8 / (1e8 + 2))
})

test_that("nbinom1 exact eta information rejects invalid scalar parameters", {
  exact <- gllvmTMB:::.gllvmTMB_mspl_nbinom1_exact_I_eta
  for (bad in c(count_bad_vectors(), list(-1, c(1, 2)))) {
    expect_error(exact(bad, 1), "mu")
  }
  for (bad in c(count_bad_vectors(), list(0, -1, c(1, 2)))) {
    expect_error(exact(1, bad), "phi")
    expect_error(exact(0, bad), "phi")
  }
  for (bad in c(
    count_bad_vectors(),
    list(0, -1, 1, 2, 1e-30, c(0.1, 0.2))
  )) {
    expect_error(exact(1, 1, bad), "tail_prob")
  }
  expect_error(exact(1e300, 1e-100), "size")
  expect_error(exact(1e-300, 1e100), "size")
  expect_error(exact(1, 1e-20), "probability")
  expect_identical(exact(0, 1), 0)
  expect_identical(exact(0, 1e-8), 0)
})

test_that("nbinom1 exact eta information matches its PMF score sum", {
  exact <- gllvmTMB:::.gllvmTMB_mspl_nbinom1_exact_I_eta
  w <- gllvmTMB:::.gllvmTMB_mspl_nbinom1_wbar
  mu <- c(0.5, 1, 2, 3)
  phi <- c(0.5, 1, 0.75, 2)
  reference <- vapply(seq_along(mu), function(i) {
    size <- mu[[i]] / phi[[i]]
    prob <- 1 / (1 + phi[[i]])
    k <- 0:stats::qnbinom(1 - 1e-13, size = size, prob = prob)
    p <- stats::dnbinom(k, size = size, prob = prob)
    score <- size * (digamma(k + size) - digamma(size) + log(prob))
    sum(p * score^2)
  }, numeric(1L))

  result <- w(mu, phi)
  expect_equal(result, reference, tolerance = 1e-13)
  expect_true(all(is.finite(result)))
  expect_true(all(result > 0))
  expect_equal(result, vapply(seq_along(mu), function(i) {
    exact(mu[[i]], phi[[i]])
  }, numeric(1L)))
  expect_equal(w(c(0, mu), c(1, phi)), c(0, reference))
  expect_gt(exact(1, 1), 1 / 2)
  expect_equal(exact(1, 1, 1e-10), exact(1, 1), tolerance = 1e-7)

  ## With size = 1 and prob = 1/2 the score variance is Li_2(1/2).
  expect_equal(
    exact(1, 1),
    pi^2 / 12 - log(2)^2 / 2,
    tolerance = 1e-10
  )
})

test_that("trait weight tables preserve data-frame structure and zero traits", {
  y <- c(0, 0, 0, 2, 4, 6)
  id <- c(1, 1, 2, 2, 3, 3)
  for (a in count_nb_atoms()) {
    tab <- a$trait_wbar(y, id)
    expect_s3_class(tab, "data.frame")
    expect_identical(
      names(tab), c("trait", "n", "ybar", "s2", "phi_hat", "wbar")
    )
    expect_identical(tab[1:4], a$moments(y, id))
    expect_identical(tab$phi_hat, a$phi_hat(tab$ybar, tab$s2))
    expect_equal(tab$wbar, a$wbar(tab$ybar, tab$phi_hat))
    expect_identical(tab$wbar[[1L]], 0)
    expect_true(all(is.finite(tab$wbar)))
    expect_true(all(tab$wbar[-1L] > 0))
    expect_equal(a$trait_wbar(rev(y), rev(id)), tab)
    expect_identical(a$trait_wbar(matrix(y), matrix(id)), tab)
    expect_error(a$trait_wbar(c(0, -1), c(1, 1)), "y")
    expect_error(a$trait_wbar(1:2, 1), "equal length")
    expect_error(a$trait_wbar(1, NA_real_), "trait_id")
  }
})

test_that("negative-binomial information sizes and rates obey their contracts", {
  y <- c(0, 4, 0, 6)
  id <- c(1, 1, 2, 2)
  for (a in count_nb_atoms()) {
    tw <- a$trait_wbar(y, id)
    expected <- max(sum(tw$n * tw$wbar), 1)
    expect_equal(a$info(y, id), expected)
    expect_equal(a$info(rev(y), rev(id)), expected)
    expect_equal(a$info(matrix(y), matrix(id)), expected)
    expect_equal(a$rate(3, y, id), 2 * sqrt(3 / expected))
    expect_equal(a$rate(3, matrix(y), matrix(id)), a$rate(3, y, id))
    expect_equal(a$rate(12, y, id), 2 * a$rate(3, y, id))
    expect_true(is.finite(a$rate(3, y, id)))
    expect_gt(a$rate(3, y, id), 0)
    expect_identical(a$info(c(0, 0), c(1, 2)), 1)
    expect_identical(a$rate(4, c(0, 0), c(1, 2)), 4)
    expect_identical(a$info(0, 1), 1)

    for (bad in c(count_bad_vectors(), list(0, -1, 1.5, c(1, 2)))) {
      expect_error(a$rate(bad, y, id), "p_free")
    }
    expect_error(a$info(-1, 1), "y")
    expect_error(a$info(1, 0), "trait_id")
    expect_error(a$info(1:2, 1), "equal length")
    expect_error(a$rate(1, 1.5, 1), "y")
    expect_error(a$rate(1, 1, NA_real_), "trait_id")
    expect_error(a$rate(1, 1:2, 1), "equal length")
  }

  info2 <- gllvmTMB:::.gllvmTMB_mspl_nbinom2_info_size
  ## For (0, 4), ybar = 2, s2 = 8, phi_hat = 2/3, wbar = 1/2.
  expect_equal(info2(c(0, 4), c(1, 1)), 1)
})

test_that("shared numerical guards reject unusable information and PMF bounds", {
  info <- gllvmTMB:::.gllvmTMB_mspl_count_info_size
  check <- gllvmTMB:::.gllvmTMB_mspl_count_check_result
  bound <- gllvmTMB:::.gllvmTMB_mspl_count_ymax
  J <- gllvmTMB:::.gllvmTMB_mspl_count_jeffreys

  expect_error(info(data.frame(n = 2, wbar = 1e308)), "information size")
  expect_error(info(data.frame(n = 1, wbar = NaN)), "information size")
  expect_error(info(data.frame(n = 1, wbar = -1)), "information size")
  expect_identical(info(data.frame(n = 2, wbar = 0.1)), 1)
  expect_identical(info(data.frame(n = 2, wbar = 1.5)), 3)
  expect_error(check(Inf, "test result"), "test result")
  expect_error(check(-1, "test result", nonnegative = TRUE), "test result")
  expect_error(check(0, "test result", positive = TRUE), "test result")
  expect_identical(check(c(0, 1), "test result", nonnegative = TRUE), c(0, 1))
  expect_error(bound(.Machine$integer.max), "integer range")
  expect_error(bound(.Machine$integer.max + 1), "integer range")
  expect_error(bound(Inf), "y_max")
  expect_error(bound(-1), "y_max")
  expect_error(bound(0.5), "y_max")
  expect_identical(bound(0L), 0)
  expect_error(J(diag(2), 1), "weights")
  expect_error(J(diag(2), c(1, -1)), "weights")
  expect_error(J(diag(2), c(1, Inf)), "weights")
})

test_that("negative-binomial Jeffreys validates designs, means and dispersions", {
  atoms <- count_nb_atoms()
  for (family in names(atoms)) {
    a <- atoms[[family]]
    for (bad in count_bad_matrices()) {
      expect_error(a$jeffreys(bad, 1, 1), "X")
    }
    for (bad in c(count_bad_vectors(allow_column = TRUE), list(-1))) {
      expect_error(a$jeffreys(matrix(1), bad, 1), "mu")
    }
    ## NB1 requires scalar phi; NB2 also accepts an observation column.
    bad_phi <- count_bad_vectors(allow_column = family == "nb2")
    for (bad in c(bad_phi, list(0, -1))) {
      expect_error(a$jeffreys(matrix(1), 1, bad), "phi")
    }
    expect_error(a$jeffreys(diag(2), 1, 1), "mu")
    expect_error(a$jeffreys(diag(2), 1:3, 1), "mu")
    expect_error(a$jeffreys(diag(2), matrix(1), 1), "mu")
    expect_error(a$jeffreys(diag(2), matrix(1:2, nrow = 1L), 1), "mu")
    expect_error(a$jeffreys(diag(2), matrix(c(1, -1)), 1), "mu")
    expect_error(a$jeffreys(diag(2), c(1, NA_real_), 1), "mu")
    expect_error(a$jeffreys(diag(2), matrix(c(1, Inf)), 1), "mu")
    expect_error(a$jeffreys(matrix(1e200), 1, 1), "information matrix")
    expect_equal(
      a$jeffreys(matrix(1), matrix(1), 1),
      a$jeffreys(matrix(1), 1, 1)
    )
    expect_equal(
      a$jeffreys(diag(2), matrix(1:2), 1),
      a$jeffreys(diag(2), 1:2, 1)
    )
  }

  J1 <- gllvmTMB:::.gllvmTMB_mspl_nbinom1_jeffreys
  J2 <- gllvmTMB:::.gllvmTMB_mspl_nbinom2_jeffreys
  expect_error(J1(diag(2), 1:2, c(1, 2)), "phi")
  expect_error(J1(diag(2), 1:2, matrix(1:2)), "phi")
  expect_error(J2(diag(2), 1:2, 1:3), "phi")
  expect_error(J2(diag(2), 1:2, matrix(1:3)), "phi")
  expect_error(J2(diag(2), 1:2, matrix(1:2, nrow = 1L)), "phi")
  expect_error(J2(diag(2), 1:2, c(1, 0)), "phi")
  expect_error(J2(diag(2), 1:2, matrix(c(1, 0))), "phi")
  expect_error(J2(diag(2), 1:2, c(1, Inf)), "phi")
  expect_error(J2(diag(2), 1:2, matrix(c(1, Inf))), "phi")
  expect_equal(J2(matrix(1), 1, matrix(1)), J2(matrix(1), 1, 1))

  ## Stable NB2 weights remain finite at these scales; genuinely
  ## overflowing weighted crossproducts must still be rejected.
  for (large in c(1e200, .Machine$double.xmax)) {
    value <- J2(matrix(1), large, large)
    expect_true(is.finite(value))
    expect_equal(value, 0.5 * log(large / 2))
  }
  expect_error(J2(matrix(1e100), 1e200, 1e200), "information matrix")
})

test_that("negative-binomial Jeffreys matches the weighted log determinant", {
  J1 <- gllvmTMB:::.gllvmTMB_mspl_nbinom1_jeffreys
  J2 <- gllvmTMB:::.gllvmTMB_mspl_nbinom2_jeffreys
  exact <- gllvmTMB:::.gllvmTMB_mspl_nbinom1_exact_I_eta
  X <- cbind(1, c(-1, 0, 1, 2))
  mu <- c(0, 1, 2, 3)
  phi <- 2
  w1 <- vapply(mu, function(m) exact(m, phi), numeric(1L))
  w2 <- mu * phi / (phi + mu)
  I1 <- crossprod(X, X * w1)
  I2 <- crossprod(X, X * w2)

  for (I in list(I1, I2)) {
    expect_equal(I, t(I))
    expect_true(all(is.finite(I)))
    expect_true(all(eigen(I, symmetric = TRUE)$values > 0))
  }
  expect_equal(J1(X, mu, phi), 0.5 * log(det(I1)))
  expect_equal(J2(X, mu, phi), 0.5 * log(det(I2)))
  expect_equal(J1(X, matrix(mu), phi), 0.5 * log(det(I1)))
  expect_equal(J2(X, matrix(mu), phi), 0.5 * log(det(I2)))
  expect_equal(J1(-X, mu, phi), J1(X, mu, phi))
  expect_equal(J2(-X, mu, phi), J2(X, mu, phi))
  expect_equal(J1(X[4:1, ], rev(mu), phi), J1(X, mu, phi))
  expect_equal(J2(X[4:1, ], rev(mu), phi), J2(X, mu, phi))
  expect_equal(J2(X, mu, phi), J2(X, mu, rep(phi, length(mu))))

  phi_vec <- c(1, 2, 3, 4)
  w <- mu * phi_vec / (phi_vec + mu)
  expected <- 0.5 * log(det(crossprod(X, X * w)))
  expect_equal(J2(X, mu, phi_vec), expected)
  expect_equal(J2(X, mu, matrix(phi_vec)), expected)
  expect_equal(J2(X, matrix(mu), matrix(phi_vec)), expected)
  expect_equal(J2(diag(2), c(2, 2), 2), 0)
  expect_equal(J1(matrix(1), 1, 1), 0.5 * log(exact(1, 1)))
  expect_identical(J1(matrix(1), 0, 1), -Inf)
  expect_identical(J2(matrix(1), 0, 1), -Inf)
})

test_that("nbinom2 phi information validates scalar and vector contracts", {
  one <- gllvmTMB:::.gllvmTMB_mspl_nbinom2_I_phi_one
  many <- gllvmTMB:::.gllvmTMB_mspl_nbinom2_I_phi
  log_info <- gllvmTMB:::.gllvmTMB_mspl_nbinom2_I_log_phi

  for (bad in c(count_bad_vectors(), list(-1))) {
    expect_error(one(bad, 1), "mu")
  }
  expect_error(one(c(1, 2), 1), "mu")
  bad_means <- count_bad_vectors(allow_empty = TRUE, allow_column = TRUE)
  for (bad in c(bad_means, list(-1, matrix(-1), matrix(c(1, -1))))) {
    expect_error(many(bad, 1), "mu")
    expect_error(log_info(bad, 1), "mu")
  }
  for (bad in c(count_bad_vectors(), list(0, -1, c(1, 2)))) {
    expect_error(one(1, bad), "phi")
    expect_error(many(1:2, bad), "phi")
    expect_error(log_info(1:2, bad), "phi")
  }
  ## NULL is the documented automatic truncation sentinel, not a bound.
  bad_bounds <- Filter(Negate(is.null), count_bad_vectors())
  for (bad in c(
    bad_bounds,
    list(-1, 0.5, c(1, 2), .Machine$integer.max)
  )) {
    expect_error(one(1, 1, bad), "y_max")
  }

  expect_error(one(1e200, 1), "variance")
  expect_error(one(1e10, 1), "integer range")
  expect_error(one(1e6, 1e6, 0), "PMF")
  expect_error(
    one(.Machine$double.xmax, .Machine$double.xmax, 0),
    "denominator"
  )
  ## A finite dispersion whose square overflows is not itself invalid.
  large_info <- log_info(1, 1e200)
  expect_type(large_info, "double")
  expect_length(large_info, 1L)
  expect_true(is.finite(large_info))
  expect_gte(large_info, 0)
  expect_error(log_info(1, Inf), "phi")
})

test_that("nbinom2 phi information accepts empty and column mean inputs", {
  many <- gllvmTMB:::.gllvmTMB_mspl_nbinom2_I_phi
  log_info <- gllvmTMB:::.gllvmTMB_mspl_nbinom2_I_log_phi
  means <- c(0, 0.5, 1, 2, 3)
  phi <- 2

  for (empty in list(numeric(), integer(), matrix(numeric(), 0L, 1L))) {
    expect_identical(many(empty, phi), numeric())
    expect_identical(log_info(empty, phi), 0)
  }
  expect_identical(many(matrix(1), phi), many(1, phi))
  expect_identical(log_info(matrix(1), phi), log_info(1, phi))
  expect_identical(many(matrix(means), phi), many(means, phi))
  expect_equal(log_info(matrix(means), phi), log_info(means, phi))
  expect_error(many(matrix(means, nrow = 1L), phi), "mu")
  expect_error(log_info(matrix(means, nrow = 1L), phi), "mu")
  expect_error(many(matrix(c(1, NA_real_)), phi), "mu")
  expect_error(log_info(matrix(c(1, Inf)), phi), "mu")
})

test_that("nbinom2 phi information matches an independent truncated score variance", {
  one <- gllvmTMB:::.gllvmTMB_mspl_nbinom2_I_phi_one
  many <- gllvmTMB:::.gllvmTMB_mspl_nbinom2_I_phi
  log_info <- gllvmTMB:::.gllvmTMB_mspl_nbinom2_I_log_phi

  mu <- 3
  phi <- 2
  y_max <- 120L
  k <- 0:y_max
  p <- stats::dnbinom(k, mu = mu, size = phi)
  p <- p / sum(p)
  score <- digamma(k + phi) - digamma(phi) +
    log(phi / (phi + mu)) + (mu - k) / (phi + mu)
  expected <- sum(p * (score - sum(p * score))^2)

  expect_equal(one(mu, phi, y_max), expected, tolerance = 1e-12)
  expect_equal(one(mu, phi), expected, tolerance = 1e-10)
  expect_equal(one(mu, phi, NULL), one(mu, phi))
  expect_equal(one(mu, phi, 0), 0)
  expect_identical(one(0, phi), 0)

  means <- c(0, 0.5, 1, 2, 3)
  result <- many(means, phi)
  expect_type(result, "double")
  expect_length(result, length(means))
  expect_identical(result[[1L]], 0)
  expect_true(all(is.finite(result)))
  expect_true(all(result[-1L] > 0))
  expect_equal(result, vapply(means, function(m) one(m, phi), numeric(1L)))
  expect_equal(many(rev(means), phi), rev(result))
  expect_equal(log_info(means, phi), phi * phi * sum(result))
  expect_equal(log_info(rev(means), phi), log_info(means, phi))
  expect_equal(log_info(c(means, means), phi), 2 * log_info(means, phi))
  expect_identical(log_info(c(0, 0), phi), 0)
})

test_that("count-family validation errors include actionable next steps", {
  events <- gllvmTMB:::.gllvmTMB_mspl_poisson_event_count
  rate <- gllvmTMB:::.gllvmTMB_mspl_poisson_rate
  loading <- gllvmTMB:::.gllvmTMB_mspl_poisson_loading_atom
  J <- gllvmTMB:::.gllvmTMB_mspl_nbinom2_jeffreys
  exact <- gllvmTMB:::.gllvmTMB_mspl_nbinom1_exact_I_eta
  one <- gllvmTMB:::.gllvmTMB_mspl_nbinom2_I_phi_one

  expect_error(events(-1), "Supply values")
  expect_error(events(NA_real_), "Remove or replace")
  expect_error(events(0.5), "Supply integer-valued")
  expect_error(rate(0, 1), "Supply values")
  expect_error(rate(c(1, 2), 1), "Supply a non-empty input")
  expect_error(loading(diag(2), 1), "Supply one")
  expect_error(J(diag(2), 1:2, 1:3), "Supply a single positive")
  expect_error(exact(1, 1, 1), "Choose a tail_prob")
  expect_error(one(1e6, 1e6, 0), "Increase y_max")
  expect_error(
    events(rep(.Machine$double.xmax, 2L)),
    "Check the input scales"
  )
})
