test_that("GP-1 log masses match Julia for both signs and large counts", {
  # Totoro, GLLVModels.jl dc132ec95c90a1172dda90e2f7ba25c885698898, Julia 1.12.7.
  y <- c(0, 7, 3, 3, 1e18)
  mu <- c(2, 5, 3, 3, 8.23e10)
  alpha <- c(0.3, 0.2, -0.05, 0, 0.0361)
  ref <- c(-1.25, -2.858313813822929, -1.3334036737259507,
           -1.4959226032237258, -59.82391788399257)
  actual <- mapply(.gllvm_gp1_logmass, y, mu, alpha)
  expect_lt(max(abs(actual[1:4] - ref[1:4])), 1e-12)
  expect_lt(abs(actual[[5L]] - ref[[5L]]), 1e-6)
  expect_equal(.gllvm_gp1_logmass(0:8, 3, 0), dpois(0:8, 3, log = TRUE))
  expect_equal(.gllvm_gp1_logmass(c(10, 12), 3, -0.1), c(-Inf, -Inf))
  expect_equal(.gllvm_gp1_logmass(2, 11, -0.1), -Inf)

  grid <- 0:1500
  p <- exp(.gllvm_gp1_logmass(grid, 4, 0.2))
  expect_equal(sum(p), 1, tolerance = 1e-10)
  expect_equal(sum(p * grid), 4, tolerance = 1e-9)
  expect_equal(sum(p * (grid - 4)^2), 4 * (1 + 0.2 * 4)^2, tolerance = 1e-8)
  # The raw negative-dispersion criterion has finite support and can lose mass.
  expect_equal(sum(exp(.gllvm_gp1_logmass(0:9, 8, -0.1))),
               0.9825183271840479, tolerance = 1e-12)
})

test_that("signed GP-1 intercept profiles match Julia near the reference optima", {
  under <- rbind(c(0, 1, 2, 2, 3, 1, 2, 4, 1, 2, 3, 2, 0, 3, 2, 1, 4, 3, 2, 2, 0, 1, 3, 2),
                 c(4, 6, 5, 3, 5, 7, 4, 6, 4, 4, 2, 3, 5, 7, 6, 3, 4, 4, 5, 6, 5, 8, 5, 7))
  over <- rbind(c(0, 0, 10, 3, 0, 1, 4, 0, 2, 3, 0, 13, 0, 4, 0, 2, 1, 0, 7, 0, 0, 6, 1, 10),
                c(0, 3, 1, 0, 4, 16, 2, 8, 0, 0, 11, 0, 2, 0, 10, 23, 0, 0, 12, 0, 5, 0, 2, 0))
  fit_under <- .gllvm_fit_gp1_intercepts(under)
  fit_over <- .gllvm_fit_gp1_intercepts(over)
  expect_true(fit_under$converged)
  expect_true(fit_over$converged)
  expect_lt(max(abs(fit_under$beta - c(0.6505875932180832, 1.592630799471645))), 1e-5)
  expect_lt(max(abs(fit_over$beta - c(1.026638801259267, 1.4170658630860347))), 1e-5)
  # Julia's Brent refinement uses an absolute dispersion tolerance of 1e-3.
  expect_lt(abs(fit_under$dispersion - (-0.0713086601017968)), 5e-4)
  expect_lt(abs(fit_over$dispersion - 0.758231860388318), 5e-4)
  # Compare both optimizers at the same alpha before comparing refined fits.
  expect_equal(sum(.gllvm_gp1_logmass(as.vector(under), rowMeans(under), -0.0713086601017968)),
               -79.91254780145205, tolerance = 1e-10)
  expect_equal(sum(.gllvm_gp1_logmass(as.vector(over), rowMeans(over), 0.758231860388318)),
               -108.9106817204587, tolerance = 1e-10)
  expect_lt(abs(fit_under$dispersion - (-0.07093027258116238)), 1e-6)
  expect_lt(abs(fit_over$dispersion - 0.7584935511976176), 1e-6)
  expect_lt(abs(fit_under$loglik - (-79.91229006274817)), 1e-8)
  expect_lt(abs(fit_over$loglik - (-108.91068066852037)), 1e-8)

  incomplete <- under
  incomplete[1L, 2L] <- NA_real_
  under[1L, 2L] <- -3
  expect_equal(.gllvm_fit_gp1_intercepts(incomplete),
               .gllvm_fit_gp1_intercepts(under, mask = !is.na(incomplete)))
  expect_error(.gllvm_fit_gp1_intercepts(under), "non-negative integer counts")
  expect_error(.gllvm_fit_gp1_intercepts(rbind(rep(0, ncol(over)), over[2L, ])),
               "positive observed count")
})

test_that("the GP-1 intercept fit recovers a simulated positive dispersion", {
  withr::local_seed(1206)
  mu <- c(2, 4)
  alpha <- 0.18
  k <- 0:1500
  y <- t(vapply(mu, function(m) {
    g <- 1 + alpha * m
    h <- 1 + alpha * k
    logp <- k * log(m / g) + (k - 1) * log(h) - lgamma(k + 1) - m * h / g
    sample(k, size = 2000, replace = TRUE, prob = exp(logp))
  }, integer(2000)))
  fit <- .gllvm_fit_gp1_intercepts(y)
  expect_true(fit$converged)
  expect_lt(max(abs(fit$mean - mu)), 0.25)
  expect_lt(abs(fit$dispersion - alpha), 0.04)
})
