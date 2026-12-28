# Issue 1246. Julia stores responses in rows and sites in columns.
quad_data <- function() {
  list(
    Y = rbind(c(0, 3, 2, 1), c(4, 1, 2, 3), c(2, 0, 5, 1)),
    N = rbind(c(5, 4, 6, 3), c(7, 2, 4, 5), c(3, 6, 8, 4)),
    Lambda = cbind(c(0.5, -0.8, 0.2), c(0, 0.4, -0.45)),
    D = cbind(c(-0.12, 0.09, -0.04), c(0.04, -0.15, -0.12)),
    beta = c(0.5, -0.25, 0.1)
  )
}

test_that("quadratic modes and determinant agree with independent scalar calculations", {
  # At z = 0 the score vanishes but the log posterior has a local MINIMUM.
  # eta = z^2, y = 5 gives two modes at exp(z^2) = 4.5.
  fit <- .quadratic_response(matrix(5), matrix(0), matrix(1), 0)
  z2 <- log(4.5)
  expect_true(fit$mode_ok[1])
  expect_equal(as.numeric(fit$scores)^2, z2, tolerance = 1e-10)
  expect_equal(fit$loglik, dpois(5, 4.5, log = TRUE) - z2 / 2 -
                 log1p(4 * z2 * 4.5) / 2, tolerance = 1e-11)

  # At a weakly curved unimodal site, check against the integral as well
  # as the scalar optimum. The Laplace approximation is not exact.
  y <- c(7, 5, 4, 8, 6, 5)
  l <- c(0.3, -0.2, 0.18, 0.5, -0.25, -0.4)
  q <- function(z) {
    mu <- 6 * exp(l * z - 0.01 * z^2)
    sum(dpois(y, mu, log = TRUE)) - z^2 / 2
  }
  mode <- optimize(q, c(-6, 6), maximum = TRUE, tol = 1e-10)$maximum
  exact <- integrate(function(z) exp(vapply(z, q, numeric(1))) / sqrt(2 * pi),
                     -9, 9, abs.tol = 1e-15)$value
  fit <- .quadratic_response(matrix(y), matrix(l), matrix(-0.01, 6), rep(log(6), 6))
  expect_equal(as.numeric(fit$scores), mode, tolerance = 1e-6)
  expect_lt(abs(fit$loglik - log(exact)), 0.02)
})

test_that("damped mode search survives the Julia runaway, and fails closed on exhaustion", {
  # GLLVModels.jl test/auto/test_quadratic_mode_damped_f8_12.jl
  y <- matrix(c(2, 3, 2, 1, 6, 5))
  L <- matrix(c(0.15, 0.19, -0.3, -0.005, -0.42, 0.16))
  D <- matrix(-0.3, 6)
  b <- rep(0.5, 6)
  fit <- .quadratic_response(y, L, D, b)
  z <- as.numeric(fit$scores)
  expect_lt(abs(z), 10)
  expect_true(is.finite(fit$loglik))
  expect_lt(abs(sum((L + 2 * D * z) * (y - exp(b + L * z + D * z^2))) - z), 1e-8)
  failed <- .quadratic_response(y, L, D, b, newton_maxiter = 1)
  expect_identical(failed$loglik, -Inf)
  expect_false(failed$mode_ok[1])
  expect_error(.quadratic_predict(failed), "mode")
})

# GLLVModels.jl 75a7a9e1, Julia 1.13.5. Reproduce with
# fixtures/gllvmjl-parity/gen-w52-quadratic.jl. The third column comes
# from Julia's independent *linear* kernel with the same linear loadings.
test_that("two-axis likelihoods match Julia under both determinant conventions", {
  ref <- rbind(
    poisson = c(-24.43616270873014, -24.43616270873014, -24.19722377465886),
    binomial = c(-21.20525503448581, -21.20525503448581, -21.49722519204071),
    nbinom2 = c(-24.72928095692924, -24.47173848353086, -24.62113437952753),
    gamma = c(-11.12384289283332, -11.66729195766965, -11.15171408144942),
    beta = c(0.63275265769270, 0.70093686793780, 0.38618776335277)
  )
  x <- quad_data()
  for (family in rownames(ref)) {
    y <- switch(family, gamma = (x$Y + 1) / 3, beta = (x$Y + 1) / (x$N + 2), x$Y)
    n <- if (family == "binomial") x$N
    disp <- switch(family, nbinom2 = 2.5, gamma = 3.2, beta = 7.5, NULL)
    evaluate <- function(L = x$Lambda, D = x$D, hessian = "observed") {
      .quadratic_response(y, L, D, x$beta, family, n, disp, hessian)
    }
    fit <- evaluate()
    fisher <- evaluate(hessian = "fisher")
    expect_true(all(fit$mode_ok))
    expect_equal(fit$scores, fisher$scores, tolerance = 1e-12)
    expect_lt(max(abs(c(fit$loglik, fisher$loglik, evaluate(D = 0 * x$D)$loglik) -
                        ref[family, ])), 1e-8)
    expect_equal(fit$loglik, sum(fit$site_loglik))
    swap <- evaluate(-x$Lambda[, 2:1], x$D[, 2:1])
    expect_equal(swap$loglik, fit$loglik, tolerance = 1e-10)
    expect_equal(.quadratic_predict(swap), .quadratic_predict(fit), tolerance = 1e-9)
  }
})

test_that("grouped trials, canonical rotation and conditional responses match Julia", {
  x <- quad_data()
  fit <- do.call(.quadratic_response, c(x, list(family = "binomial")))
  raw <- .quadratic_get_lv(fit, rotate = FALSE)
  expect_identical(dim(raw), c(4L, 2L))
  expect_equal(as.vector(raw), c(
    -1.10192046346, -0.08961701382, -0.54915101407, -0.59909193351,
    -0.36494623622, 1.50011530706, -0.30581274308, 0.40149771786
  ), tolerance = 1e-9)
  expect_equal(as.vector(.quadratic_get_lv(fit)), c(
    0.80661819107, 0.77569647314, 0.34445518969, 0.71700716288,
    0.83473442301, -1.28711775887, 0.52577456422, -0.07753896195
  ), tolerance = 1e-9)
  eta <- x$beta + x$Lambda %*% t(raw) + x$D %*% t(raw^2)
  expect_equal(.quadratic_predict(fit, type = "link"), eta)
  prob <- .quadratic_predict(fit, x$Y)
  expect_equal(prob, plogis(eta))
  expect_equal(as.vector(prob), c(
    0.45231034720, 0.63988397431, 0.49482275370, 0.63279856577,
    0.52121491835, 0.29664240316, 0.54809516871, 0.52001642529,
    0.52610132296, 0.54086680963, 0.59820573984, 0.44171792257
  ), tolerance = 1e-9)
  expect_error(.quadratic_predict(fit, x$Y[, 2:3]), "N")
  expect_equal(.quadratic_predict(fit, x$Y[, 2:3], N = x$N[, 2:3]), prob[, 2:3])
  expect_equal(as.vector(.quadratic_predict(fit, x$Y, N = x$N + 2)), c(
    0.45785492399, 0.61338178905, 0.51105730859, 0.64729567673,
    0.50443507949, 0.25208373302, 0.54363062563, 0.51728712836,
    0.53134948224, 0.55849896265, 0.58651227270, 0.42402004004
  ), tolerance = 1e-9)
})

quad_counts <- function() {
  rbind(c(1, 3, 4, 2, 5, 3, 8, 3, 1, 6, 3, 9, 2, 2, 4, 7),
        c(7, 5, 1, 4, 3, 6, 1, 3, 6, 2, 5, 3, 3, 8, 4, 1),
        c(1, 4, 5, 6, 6, 4, 2, 6, 2, 3, 3, 1, 4, 1, 4, 3))
}

test_that("free quadratic fits reproduce two converged Julia optima", {
  Y <- quad_counts()
  for (grouped in c(FALSE, TRUE)) {
    if (grouped) {
      family <- "binomial"
      N <- 10 + (row(Y) + 3 * col(Y)) %% 5
      ll <- -91.3909778137841
      b <- c(-0.8591991684, -0.8637352656, -0.5579342344)
      d <- c(0.0684364641, 0.0931442904, -0.5330037182)
      shared <- c(0.7000842768, -0.5657858379, 0.0368665505,
                  0.4572501125, -0.0297943732, 0.0019413985)
      pred <- c(0.1149640618, 0.6190767955, 0.1145269041,
                0.2322338889, 0.3621572194, 0.3387882448)
    } else {
      family <- "poisson"
      N <- NULL
      ll <- -95.54454471204915
      b <- c(1.2546732293, 1.2835413068, 1.4031219944)
      d <- c(0.0085973956, -0.0119046134, -0.3520151393)
      shared <- c(0.2233977010, -0.1898368239, 0.0294756559,
                  0.1613177734, -0.0250475492, 0.0038890924)
      pred <- c(1.7990610389, 6.3029145814, 1.7722323054,
                3.0178255128, 4.0986334038, 3.8468770627)
    }
    fit <- .fit_quadratic_gllvm(Y, K = 1, family = family, N = N)
    expect_true(fit$converged)
    expect_gte(fit$loglik, fit$linear_loglik - 1e-4)
    expect_lt(abs(fit$loglik - ll), 1e-6)
    expect_lt(max(abs(fit$beta - b)), 1e-5)
    expect_lt(max(abs(fit$D - d)), 1e-5)
    S <- tcrossprod(fit$Lambda)
    expect_lt(max(abs(S[lower.tri(S, diag = TRUE)] - shared)), 1e-5)
    expect_lt(max(abs(.quadratic_predict(fit, Y)[, 1:2] - pred)), 1e-5)
    expect_equal(fit$npar, 9)
  }
})

test_that("trial defaults work on new sites and named counts cannot silently shift", {
  x <- quad_data()
  x$Y <- 1 * (x$Y > 1)
  x$N <- NULL
  fit <- do.call(.quadratic_response, c(x, list(family = "binomial")))
  expect_null(fit$N)
  expect_equal(.quadratic_predict(fit, x$Y[, 1:2]), .quadratic_predict(fit)[, 1:2])
  x$N <- matrix(1, 3, 4)
  colnames(x$Y) <- colnames(x$N) <- letters[1:4]
  named <- do.call(.quadratic_response, c(x, list(family = "binomial")))
  expect_error(.quadratic_predict(named, x$Y[, 4:1]), "N")
  expect_equal(.quadratic_predict(named, x$Y[, 4:1], N = x$N[, 4:1]),
               .quadratic_predict(named)[, 4:1])
  expect_error(.quadratic_predict(named, N = x$N), "Y")
  expect_error(.quadratic_get_lv(fit, rotate = NA), "rotate")
  expect_error(.quadratic_predict(fit, type = "count"), "type")
})

test_that("invalid parameters and responses stop before optimization", {
  x <- quad_data()
  check <- function(...) {
    args <- utils::modifyList(x, list(...))
    do.call(.quadratic_response, c(args, list(family = "binomial")))
  }
  for (bad in list(matrix(1, 4, 3), x$N + 0.1, x$N * -1, x$N * NA, 2)) {
    expect_error(check(N = bad), "whole counts")
  }
  expect_error(check(Y = x$Y + 0.1), "support")
  expect_error(check(Y = x$N + 1), "support")
  expect_error(check(Y = x$Y * NA), "complete")
  expect_error(check(beta = x$beta[-1]), "beta")
  expect_error(check(D = t(x$D)), "Lambda")
  expect_error(check(Lambda = x$Lambda * Inf), "Lambda")
  expect_error(check(Lambda = matrix(1, 3, 4), D = matrix(1, 3, 4)), "axes")
  expect_error(check(newton_tol = 0), "newton_tol")
  expect_error(check(newton_maxiter = 1.1), "newton_maxiter")
  expect_error(check(hessian = "full"), "hessian")
  expect_error(.fit_quadratic_gllvm(x$Y, 0), "K")
  expect_error(.fit_quadratic_gllvm(x$Y, 4), "K")
  expect_error(.fit_quadratic_gllvm(x$Y, 1, iterations = 0), "iterations")
  expect_error(.fit_quadratic_gllvm(x$Y, 1, g_tol = NA), "g_tol")
  expect_error(.fit_quadratic_gllvm(x$Y, 1, "ordinal"), "family")
  expect_error(.fit_quadratic_gllvm(x$Y, 1, "poisson", x$N), "binomial")
  expect_error(.fit_quadratic_gllvm(x$Y, 1, "gamma"), "support")
  expect_error(.fit_quadratic_gllvm(x$Y / 5, 1, "beta"), "support")
  expect_error(.quadratic_response(x$Y, x$Lambda, x$D, x$beta, "nbinom2"), "size")
  expect_error(.quadratic_response(x$Y, x$Lambda, x$D, x$beta, dispersion = 3),
               "dispersion")
})

test_that("singular steps, exhausted searches and early stops cannot pass as fits", {
  singular <- .quadratic_response(matrix(1, 2), matrix(1e10, 2, 2),
                                  matrix(0, 2, 2), c(0, 0))
  expect_identical(singular$loglik, -Inf)
  fit <- .fit_quadratic_gllvm(quad_counts(), 2, iterations = 1)
  expect_false(fit$converged)
  expect_equal(fit$npar, 14)
  expect_equal(fit$Lambda[1, 2], 0)
  expect_identical(dim(fit$D), c(3L, 2L))
  expect_true(is.finite(fit$loglik))
  expect_gt(fit$max_gradient, 1e-5)
  failed <- .fit_quadratic_gllvm(quad_counts(), 1, newton_maxiter = 1)
  expect_false(failed$converged)
  expect_identical(failed$loglik, -Inf)
  expect_error(.quadratic_predict(failed, quad_counts()), "mode")
})

test_that("quadratic fits estimate one common NB2 size, Gamma shape or beta precision", {
  ref <- rbind(nbinom2 = c(-174.133112929712, 10.16700529808),
               gamma = c(-89.581695653854, 9.70066165655),
               beta = c(29.116766014686, 31.03084732668))
  for (family in rownames(ref)) {
    y <- switch(family, nbinom2 = quad_counts()^2, beta = quad_counts() / 10,
                gamma = quad_counts())
    fit <- .fit_quadratic_gllvm(y, 1, family)
    expect_true(fit$converged)
    expect_equal(fit$npar, 10)
    expect_lte(fit$max_gradient, 1e-5)
    expect_lt(abs(fit$loglik - ref[family, 1]), 1e-6)
    expect_lt(abs(fit$dispersion - ref[family, 2]), 1e-4)
  }
})

test_that("the NB2 likelihood matches even where the optimizer flag is misleading", {
  # Julia marked this point converged. Hold the point fixed, since two
  # optimizers may stop at different points on the multimodal surface.
  y <- 3 * quad_counts()
  y[1, c(3, 7, 13)] <- 0
  y[2, c(6, 11)] <- 0
  y[3, c(4, 7, 12, 14)] <- 0
  b <- c(2.3249054929323454, 2.196649751414133, 2.2522860146957764)
  L <- matrix(c(-0.023764644008532322, 0.02014912415360252, -0.3010383076155323))
  D <- matrix(c(-0.45233773565627355, 0.1558069450119461, -6.807351841377954))
  ll <- function(h) {
    .quadratic_response(y, L, D, b + c(h, 0, 0), "nbinom2",
                        dispersion = 2.1396413522251785)$loglik
  }
  expect_lt(abs(ll(0) + 152.59860644964775), 1e-8)
  slope <- (ll(1e-5) - ll(-1e-5)) / 2e-5
  expect_lt(abs(slope + 8.91764608), 1e-5)
  verdict <- function(s, nested) .quad_converged(0L, ll(0), nested, abs(s), 1e-5)
  expect_false(verdict(slope, -155))
  expect_false(verdict(0, -150))
  expect_false(verdict(Inf, -155))
  expect_true(verdict(0, -155))
})

# Symbol | model       | generation | estimate                | truth
# z      | K = 1       | rnorm(30)  | raw conditional scores  | z up to sign
# beta   | intercept   | fixed      | beta                    | b
# Lambda | linear      | L z        | Lambda Lambda'          | L L'
# D      | quadratic   | D z^2      | D                       | d
# mu     | Poisson/log | exp(eta)   | conditional predictions | mu
test_that("one high-count fixture recovers the direction and curvature of a known gradient", {
  set.seed(1246)
  z <- rnorm(30)
  b <- log(c(45, 55, 60))
  L <- c(0.7, -0.6, 0.15)
  d <- c(-0.08, -0.12, -0.35)
  mu <- exp(b + outer(L, z) + outer(d, z^2))
  Y <- matrix(rpois(length(mu), mu), nrow = 3)
  fit <- .fit_quadratic_gllvm(Y, 1)
  expect_true(fit$converged)
  expect_gt(fit$loglik, fit$linear_loglik)
  expect_gt(abs(as.numeric(cor(z, fit$scores))), 0.95)
  expect_lt(max(abs(fit$beta - b)), 0.1)
  expect_lt(max(abs(tcrossprod(fit$Lambda) - tcrossprod(L))), 0.18)
  expect_lt(max(abs(fit$D - d)), 0.1)
  expect_lt(mean(abs(.quadratic_predict(fit) - mu)) / mean(mu), 0.1)
})

test_that("the gradient includes movement of the conditional modes and Jacobian", {
  x <- quad_data()
  for (family in c("poisson", "binomial", "nbinom2", "gamma", "beta")) {
    y <- switch(family, gamma = (x$Y + 1) / 3, beta = (x$Y + 1) / (x$N + 2), x$Y)
    n <- if (family == "binomial") x$N
    has_disp <- family %in% c("nbinom2", "gamma", "beta")
    par <- c(x$beta, x$Lambda, x$D, if (has_disp) log(3))
    evaluate <- function(t) {
      .quadratic_response(y, matrix(t[4:9], 3), matrix(t[10:15], 3),
                          t[1:3], family, n, if (has_disp) exp(t[16]))
    }
    grad <- .quad_gradient(evaluate(par), y)
    fd <- vapply(seq_along(par), function(i) {
      step <- numeric(length(par))
      step[i] <- 1e-5
      (evaluate(par + step)$loglik - evaluate(par - step)$loglik) / 2e-5
    }, numeric(1))
    expect_length(unlist(grad), length(par))
    expect_lt(max(abs(unlist(grad) - fd)), 1e-6)
  }
})
