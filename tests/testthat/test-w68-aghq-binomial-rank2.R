# Rows are sites in R. Julia uses the transpose and packs both diagonals first.
w68_panel <- function(k = 7L) {
  list(Y = rbind(c(2, 0, NA, NA), c(1, NA, 2, 0), c(3, 1, 1, 0)),
       trials = rbind(c(3, 2, 4, 1), c(1, 5, 3, 2), c(4, 2, 3, 1)),
       base = rbind(c(-.2, .6, .3, -.8), c(.4, -.7, .9, -.1),
                    c(.1, .25, -.35, .45)),
       L = cbind(c(.9, -.6, .8, -.5), c(0, .75, .55, 1.1)),
       grid = .gllvmTMB_aghq_grid(2L, k))
}

w68_observed <- function(x) {
  x$trials[is.na(x$Y)] <- 0
  x$Y[is.na(x$Y)] <- 0
  x
}

w68_move <- function(x, delta) {
  x$base <- sweep(x$base, 2L, delta[1:4], "+")
  at <- c(1, 6, 2:4, 7:8)
  x$L[at] <- x$L[at] + delta[5:11]
  x
}

test_that("a large independent loss cannot flatten another response's node weights", {
  grid <- .gllvmTMB_aghq_grid(2L, 5L)
  a <- .aghq_binary_eval(matrix(1, 1), matrix(0, 1), matrix(c(1, 0), 1), grid)
  b <- .aghq_binary_eval(matrix(0:1, 1), matrix(c(2^60, 0), 1),
                         matrix(c(0, 1, 0, 0), 2), grid)
  expect_equal(a$base[1], b$base[2], tolerance = 1e-12)
  expect_lt(max(abs(a$L[1, ] - b$L[2, ])), 1e-15)
  expect_equal(a$mode, b$mode, tolerance = 1e-12)
})

test_that("rank-two curvature keeps the unit prior and recognises roundoff", {
  grid <- list(nodes = matrix(0, 1, 2), logw = log(2 * pi))
  # eigenvalues of I + L'WL are 1 and 1 + 2 * (2^30)^2.
  a <- .aghq_binary_eval(matrix(rep(0:1, 2), 1), matrix(0, 1, 4),
                         matrix(2^30, 4, 2), grid)
  expect_equal(a$value, 4 * log(2) + log1p(2^61) / 2, tolerance = 1e-13)
  expect_true(all(is.finite(unlist(a))))
  b <- .aghq_binary_eval(matrix(0, 1), matrix(12800 + 3 * 2^-39, 1),
                         matrix(c(160, 0), 1), grid)
  expect_equal(b$mode[1], -80, tolerance = 1e-13)
})

test_that("grouped and masked likelihood includes constants and moving nodes", {
  x <- w68_observed(w68_panel(3L))
  a <- do.call(.aghq_binary_eval, x)
  grad <- c(colSums(a$base), a$L[c(1, 6, 2:4, 7:8)])
  f <- function(d) do.call(.aghq_binary_eval, w68_move(x, d))$value
  fd <- apply(diag(11) * 1e-5, 2, function(d) (f(d) - f(-d)) / 2e-5)
  expect_lt(max(abs(grad - fd)), 1e-8)
  expect_equal(a$base[x$trials == 0], numeric(3))
  x$L[] <- 0
  b <- do.call(.aghq_binary_eval, x)
  expect_equal(b$value, -sum(dbinom(x$Y, x$trials, plogis(x$base), log = TRUE)),
               tolerance = 1e-13)
  expect_equal(b$base, x$trials * plogis(x$base) - x$Y, tolerance = 1e-12)
})

test_that("score and probability derivatives include the moving nodes", {
  x <- w68_panel(3L)
  a <- do.call(.aghq_binomial_rank2_predict, x)
  f <- function(d) {
    b <- do.call(.aghq_binomial_rank2_predict, w68_move(x, d))
    c(t(b$score), b$probability)
  }
  fd <- apply(diag(11) * 1e-5, 2, function(d) (f(d) - f(-d)) / 2e-5)
  expect_lt(max(abs(a$jacobian - fd)), 1e-8)
  expect_equal(a$index, data.frame(site = c(1L, 1L, 2L), trait = c(3L, 4L, 2L)))
  expect_identical(dim(a$score), c(2L, 2L))
  expect_null(a$parameter)
})

test_that("Julia likelihood ratios recover joint probabilities and derivatives", {
  # gen-w68-aghq-binomial-rank2.jl, GLLVModels.jl b4dcbe167, k = 7.
  x <- w68_panel()
  a <- do.call(.aghq_binary_eval, w68_observed(x))
  b <- do.call(.aghq_binomial_rank2_predict, x)
  expect_lt(abs(a$value - 9.465060380975563), 2e-12)
  prob <- c(.6083283250845238, .1726525310866687, .2065004290848020)
  cov <- diag(c(.03125451028321441, .01827095932439458, .01398803679527728))
  cov[1, 2] <- cov[2, 1] <- .00791473684936160
  expect_lt(max(abs(b$probability - prob)), 2e-12)
  expect_lt(max(abs(b$conditional[5:7, 5:7] - cov)), 2e-12)
  d <- cos(1:11)
  grad <- c(colSums(a$base), a$L[c(1, 6, 2:4, 7:8)])
  expect_lt(abs(sum(grad * d) + 2.189446757405733), 1e-8)
  dp <- c(-.2921987291126804, -.2074813525834718, -.0830608329352445)
  expect_lt(max(abs(b$jacobian[5:7, ] %*% d - dp)), 1e-8)
})

test_that("direct planar integration agrees on scores, probabilities and counts", {
  # Independent rectangular integration on [-9, 9]^2, including the normal
  # density. No conditional mode, Hermite nodes or Cholesky map enter here.
  x <- w68_panel(25L)
  z <- as.matrix(expand.grid(seq(-9, 9, .1), seq(-9, 9, .1)))
  p <- plogis(sweep(tcrossprod(z, x$L), 2, x$base[1, ], "+"))
  w <- dnorm(z[, 1]) * dnorm(z[, 2]) *
    dbinom(2, 3, p[, 1]) * dbinom(0, 2, p[, 2]) * .1^2
  site <- w68_observed(x)
  site[1:3] <- lapply(site[1:3], function(v) v[1, , drop = FALSE])
  expect_lt(abs(do.call(.aghq_binary_eval, site)$value + log(sum(w))), 1e-10)
  w <- w / sum(w)
  u <- cbind(z, p[, 3:4])
  m <- colSums(w * u)
  S <- crossprod(u, w * u) - tcrossprod(m)
  answer <- do.call(.aghq_binomial_rank2_predict, x)
  idx <- c(1, 2, 5, 6)
  expect_lt(max(abs(c(answer$score[1, ], answer$probability[1:2]) - m)), 1e-10)
  expect_lt(max(abs(answer$conditional[idx, idx] - S)), 1e-10)
  expect_gt(abs(m[1] - do.call(.aghq_binary_eval, site)$mode[1]), .01)
  # Enumerate all ten possible future outcomes at this site.
  outcomes <- as.matrix(expand.grid(0:4, 0:1))
  mass <- apply(outcomes, 1, function(y) {
    sum(w * dbinom(y[1], 4, p[, 3]) * dbinom(y[2], 1, p[, 4]))
  })
  means <- colSums(mass * outcomes)
  count <- crossprod(outcomes, mass * outcomes) - tcrossprod(means)
  expect_lt(max(abs(answer$expected[1:2] - means)), 1e-10)
  expect_lt(max(abs(answer$count[1:2, 1:2] - count)), 1e-10)
})

test_that("shared parameter uncertainty connects otherwise independent sites", {
  x <- w68_panel()
  b <- do.call(.aghq_binomial_rank2_predict, x)
  d <- cos(1:11) / 10
  x$vcov <- tcrossprod(d)
  a <- do.call(.aghq_binomial_rank2_predict, x)
  expect_identical(b$total, b$conditional)
  expect_identical(a$conditional, b$conditional)
  expect_identical(a$sampling, b$sampling)
  expect_identical(a$probability, b$probability)
  effect <- as.vector(b$jacobian %*% d)
  expect_equal(a$parameter, tcrossprod(effect), tolerance = 1e-12)
  expect_equal(a$total, a$conditional + a$parameter)
  expect_equal(a$count - b$count, tcrossprod(effect[5:7] * c(4, 1, 5)),
               tolerance = 1e-12)
  expect_equal(b$count[1:2, 3], c(0, 0))
  expect_gt(abs(a$count[1, 3]), .001)
  expect_gt(min(eigen(a$total, symmetric = TRUE)$values), -1e-14)
  expect_gt(min(eigen(a$count, symmetric = TRUE)$values), 0)
})

test_that("a new site uses the score prior, and the mask hides the response", {
  x <- w68_panel()
  a <- do.call(.aghq_binomial_rank2_predict, x)
  x$mask <- !is.na(x$Y)
  x$Y[!x$mask] <- c(-99, Inf, 3.5)
  expect_identical(do.call(.aghq_binomial_rank2_predict, x), a)
  x$mask[,] <- FALSE
  x$trials <- NULL
  x$base[] <- 0
  b <- do.call(.aghq_binomial_rank2_predict, x)
  expect_equal(b$sites, 1:3)
  expect_lt(max(abs(b$score)), 1e-12)
  expect_equal(b$conditional[1:6, 1:6], diag(6), tolerance = 1e-12)
  expect_lt(max(abs(b$jacobian[1:6, ])), 1e-12)
  expect_equal(b$probability, rep(.5, 12))
  expect_equal(diag(b$count), rep(.25, 12))
  expect_gt(b$count[1, 3], 0)
  expect_lt(b$count[1, 2], 0)
})

test_that("complementary outcomes preserve uncertainty even at rounded probabilities", {
  x <- w68_panel()
  x$base[1, 3] <- 41
  a <- do.call(.aghq_binomial_rank2_predict, x)
  x$base <- -x$base
  x$L <- -x$L
  x$Y <- x$trials - x$Y
  b <- do.call(.aghq_binomial_rank2_predict, x)
  expect_equal(a$score, b$score)
  expect_equal(a$probability + b$probability, rep(1, 3))
  expect_gt(a$sampling[1], 0)
  expect_gt(a$conditional[5, 5], 0)
  expect_gt(a$jacobian[5, 3], 0)
  expect_equal(a$sampling[1] / b$sampling[1], 1, tolerance = 1e-12)
  expect_equal(a$conditional[5, 5] / b$conditional[5, 5], 1, tolerance = 1e-12)
  expect_equal(a$jacobian[5, 3] / b$jacobian[5, 3], 1, tolerance = 1e-12)
  expect_equal(a$count, b$count)
})

test_that("grouped log likelihood keeps precision at high counts and in the tails", {
  grid <- list(nodes = matrix(0, 1, 2), logw = log(2 * pi))
  for (n in c(1e6, 2^53)) {
    a <- .aghq_binary_eval(matrix(n / 2), matrix(0), matrix(0, 1, 2), grid,
                           trials = matrix(n))
    expect_equal(a$value, -dbinom(n / 2, n, .5, log = TRUE), tolerance = 1e-13)
    expect_equal(a$base[1], 0)
  }
  a <- .aghq_binary_eval(matrix(c(1, 2), 1), matrix(c(-1000, 1000), 1),
                         matrix(0, 2, 2), grid, trials = matrix(3, 1, 2))
  expect_equal(a$value, 2000 - 2 * log(3), tolerance = 1e-13)
  expect_equal(c(a$base), c(-1, 1))
})

test_that("perfectly aligned loadings share the one-point log determinant derivative", {
  grid <- list(nodes = matrix(0, 1, 2), logw = log(2 * pi))
  a <- .aghq_binary_eval(matrix(rep(0:1, 2), 1), matrix(0, 1, 4),
                         matrix(2^30, 4, 2), grid)
  # Divide by the common scale after differentiating 0.5 log(1 + 2 L^2).
  expect_equal(a$L * 2^30, matrix(1/8, 4, 2), tolerance = 1e-12)
})

test_that("unusable grids, counts and covariance inputs give a next step", {
  x <- w68_panel()
  check <- function(field, bad, hint) {
    z <- x
    z[[field]] <- bad
    expect_error(do.call(.aghq_binomial_rank2_predict, z), hint)
  }
  for (bad in list(matrix(TRUE, 3, 4), TRUE, matrix(NA, 3, 4), matrix(1, 3, 4))) {
    check("mask", bad, "Supply a site")
  }
  for (bad in list(matrix(-1, 3, 4), matrix(.1, 3, 4), matrix(1, 2, 4),
                   replace(x$trials, 7, 0), replace(x$trials, 1, Inf))) {
    check("trials", bad, "Supply whole")
  }
  check("Y", replace(x$Y, 1, 4), "Supply whole")
  check("L", replace(x$L, 5, .1), "Supply finite")
  check("base", replace(x$base, 7, NA), "Supply finite")
  for (bad in list(diag(10), -diag(11), replace(diag(11), 2, 1),
                   replace(diag(11), 1, NaN), rep(1, 11))) {
    check("vcov", bad, "Supply a symmetric")
  }
  check("grid", list(nodes = matrix(0, 1, 2), logw = log(2 * pi)), "two nodes")
  bad <- x$grid
  bad$nodes[, 2L] <- bad$nodes[, 1L]
  check("grid", bad, "two nodes")
  for (bad in list(matrix(1, 3, 4), x$trials / 2, x$trials[, 1:2],
                   matrix(2^54, 3, 4), matrix(Inf, 3, 4))) {
    z <- w68_observed(x)
    z$trials <- bad
    expect_error(do.call(.aghq_binary_eval, z), "Supply matching")
  }
})

test_that("the masked 48-site fit reproduces Julia probabilities and local errors", {
  # Deterministic grouped panel from gen-w68-aghq-binomial-rank2.jl. Julia
  # differences the re-adapted likelihood directly, R differences its gradient.
  i <- 1:48
  off <- outer(i, 1:4, function(s, t) .2 * cos(s + 3 * t))
  N <- outer(i, 1:4, function(s, t) 6 + (s + t) %% 4)
  eta <- off + tcrossprod(cbind(1.5 * sin(1.2 * i), 1.5 * cos(2.7 * i)),
                          cbind(c(.9, -.6, .8, -.5), c(0, .75, .55, 1.1)))
  Y <- round(N * plogis(eta + .4 * sin(outer(i, 1:4))))
  Y[1, 3:4] <- Y[2, 2] <- NA
  grid <- .gllvmTMB_aghq_grid(2L, 5L)
  input <- function(theta) {
    L <- matrix(0, 4, 2)
    L[c(1, 6, 2:4, 7:8)] <- theta[5:11]
    list(Y = Y, trials = N, base = sweep(off, 2, theta[1:4], "+"), L = L, grid = grid)
  }
  evaluate <- function(theta) do.call(.aghq_binary_eval, w68_observed(input(theta)))
  grad <- function(theta) {
    a <- evaluate(theta)
    c(colSums(a$base), a$L[c(1, 6, 2:4, 7:8)])
  }
  start <- c(rep(0, 4), .9, .75, -.6, .8, -.5, .55, 1.1)
  f <- function(theta) evaluate(theta)$value
  fit <- nlminb(start, f, grad, control = list(rel.tol = 1e-13))
  expect_equal(fit$convergence, 0L)
  expect_lt(max(abs(grad(fit$par))), 5e-5)
  expect_lt(abs(fit$objective - 327.74889936248167), 1e-9)
  H <- optimHess(fit$par, f, grad, control = list(ndeps = rep(1e-5, 11)))
  expect_gt(min(eigen(H, symmetric = TRUE)$values), 10)
  a <- do.call(.aghq_binomial_rank2_predict, c(input(fit$par), list(vcov = solve(H))))
  prob <- c(.547092334547413, .32236798796286925, .5368618505241791)
  se <- c(.0566084808049424, .05199946179847495, .05076077117988842)
  expect_lt(max(abs(a$probability - prob)), 1e-6)
  expect_lt(max(abs(sqrt(diag(a$parameter)[5:7]) - se)), 1e-7)
})

test_that("trial counts, warm modes and masks survive a partial final block", {
  x <- w68_observed(w68_panel(9L))
  ref <- do.call(.aghq_binary_eval, x)
  # 3102 * 4 * 9^2 exceeds the evaluator's 1e6 element block budget.
  rows <- rep(1:3, 1034L)
  for (field in c("Y", "base", "trials")) x[[field]] <- x[[field]][rows, ]
  x$mode <- ref$mode[rows, ] + .1
  big <- do.call(.aghq_binary_eval, x)
  expect_equal(big$value / 1034, ref$value, tolerance = 1e-12)
  expect_equal(big$L / 1034, ref$L, tolerance = 1e-10)
  expect_lt(max(abs(big$mode - ref$mode[rows, ])), 1e-10)
  expect_lt(max(abs(big$base - ref$base[rows, ])), 1e-10)
})

test_that("grouped unit trials preserve the original Bernoulli evaluator", {
  x <- w68_panel()
  x$Y <- x$base > 0
  x$trials <- NULL
  old <- do.call(.aghq_binary_eval, x)
  x$trials <- matrix(1L, 3, 4)
  expect_equal(do.call(.aghq_binary_eval, x), old, tolerance = 1e-12)
  x$Y[2, 2] <- NA
  a <- do.call(.aghq_binomial_rank2_predict, x)
  expect_identical(dim(a$count), c(1L, 1L))
  expect_identical(a$sites, 2L)
  expect_identical(dim(a$jacobian), c(3L, 11L))
  expect_equal(a$count[1, 1], a$probability * (1 - a$probability), tolerance = 1e-12)
  expect_true(isSymmetric(a$conditional))
  # Only the conditioning responses should affect a site's score estimates.
  expect_equal(a$jacobian[1:2, c(2, 6, 7)], matrix(0, 2, 3))
})

test_that("invalid site targets are refused before any indexing", {
  x <- w68_observed(w68_panel())
  for (field in c("Y", "base", "trials")) x[[field]] <- x[[field]][1, , drop = FALSE]
  for (bad in list(0, 1L, NA_integer_, 3.5, 5L, c(3L, 3L), 3:5, TRUE, integer())) {
    expect_error(do.call(.aghq_binary_eval, c(x, list(targets = bad))), "Pass one site")
  }
})
