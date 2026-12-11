test_that("COM-Poisson normalizing constants match Julia and the Poisson identity", {
  # GLLVModels.jl dc132ec95c90a1172dda90e2f7ba25c885698898, Julia 1.12.7 on Totoro.
  log_rates <- c(1.1, 2.3, 7.9, 18.1, -4)
  nu <- c(0.7, 1.8, 1, 2, 0.5)
  ref <- c(4.051050852621094, 4.93527766177449, 2697.282328268502,
           17031.285337014753, 0.018385327629442172)
  actual <- mapply(function(b, n) .gllvm_cmp_partition(b, n)[["log_z"]], log_rates, nu)
  expect_lt(max(abs(actual - ref)), 2e-8)
  # At nu = 1, the exact normalizer is the Poisson rate.
  for (b in c(-2, 1.4, 7.9)) {
    log_z <- .gllvm_cmp_partition(b, 1)[["log_z"]]
    y <- c(0, 3, 7)
    expect_equal(y * b - lgamma(y + 1) - log_z,
                 dpois(y, lambda = exp(b), log = TRUE), tolerance = 1e-10)
  }
  for (b in c(2.3, 18.1)) {
    n <- 2
    step <- 1e-5
    dz <- .gllvm_cmp_partition(b, n)[c("d_log_rate", "d_nu")]
    log_z <- function(beta, nu) .gllvm_cmp_partition(beta, nu)[["log_z"]]
    fd <- c((log_z(b + step, n) - log_z(b - step, n)) / (2 * step),
            (log_z(b, n + step) - log_z(b, n - step)) / (2 * step))
    expect_equal(unname(dz), fd, tolerance = 1e-7)
  }
})

test_that("COM-Poisson intercept fit matches Julia's latent-free likelihood", {
  y <- rbind(c(0, 1, 2, 2, 3, 1, 2, 4, 1, 2, 3, 2, 0, 3, 2, 1, 4, 3, 2, 2, 0, 1, 3, 2),
             c(4, 6, 5, 3, 5, 7, 4, 6, 4, 4, 2, 3, 5, 7, 6, 3, 4, 4, 5, 6, 5, 8, 5, 7))
  fit <- .gllvm_fit_compoisson_intercepts(y)
  expect_true(fit$converged)
  expect_lt(max(abs(fit$beta - c(1.5299379503390613, 3.221149696266297))), 1e-5)
  expect_lt(abs(fit$nu - 1.9610564713991843), 1e-5)
  expect_lt(abs(fit$loglik - (-80.49877458712683)), 1e-8)
  expect_equal(fit$rate, exp(fit$beta))

  incomplete <- y
  incomplete[1L, 2L] <- NA_real_
  y[1L, 2L] <- -100
  expect_equal(.gllvm_fit_compoisson_intercepts(incomplete),
               .gllvm_fit_compoisson_intercepts(y, mask = !is.na(incomplete)))
  expect_error(.gllvm_fit_compoisson_intercepts(y), "non-negative integer counts")
  expect_error(.gllvm_fit_compoisson_intercepts(rbind(rep(0, ncol(y)), y[2L, ])),
               "positive observed count")
  expect_error(.gllvm_fit_compoisson_intercepts(matrix(2, 2, 10)),
               "distinct observed counts")
  expect_error(.gllvm_fit_compoisson_intercepts(incomplete,
                                               mask = matrix(TRUE, nrow(y), ncol(y))),
               "non-negative integer counts")
})

test_that("the intercept fit recovers overdispersion from independent draws", {
  withr::local_seed(1206)
  beta <- c(1.2, 1.9)
  nu <- 0.75
  support <- 0:100
  y <- t(vapply(beta, function(b) {
    sample(support, size = 1200, replace = TRUE,
           prob = exp(support * b - nu * lgamma(support + 1)))
  }, integer(1200)))
  fit <- .gllvm_fit_compoisson_intercepts(y)
  expect_true(fit$converged)
  expect_lt(abs(fit$nu - nu), 0.15)
  expect_lt(max(abs(fit$beta - beta)), 0.35)
})

test_that("a vanishing exponent does not certify dispersion convergence", {
  y <- matrix(c(rep(0, 19), 20), nrow = 1)
  fit <- .gllvm_fit_compoisson_intercepts(y)
  expect_true(is.finite(fit$loglik))
  expect_false(fit$converged)
})
