test_that("ordered-beta masses and interior log densities match Julia", {
  # GLLVModels.jl dc132ec95c90a1172dda90e2f7ba25c885698898, Julia 1.12.7 on Totoro.
  y <- c(0, 1, 0.3, 0.3, 0.3)
  eta <- c(0.6, 0.6, 0.6, 40, -40)
  c0 <- -0.7
  c1 <- 1.1
  phi <- 8
  terms <- .gllvm_ordered_beta_terms(y, eta, c0, c1, phi)
  expect_lt(max(abs(terms$logp - c(-1.541008453832992, -0.9740769841801067,
                                    -2.0159582016312223, -72.70341795070544,
                                    -66.32501294565657))), 1e-8)
  expect_true(is.finite(.gllvm_ordered_beta_terms(0.3, 1000, c0, c1, phi)$logp))
  x <- c(0.6, c0, c1, phi)
  cell_logs <- function(p) .gllvm_ordered_beta_terms(y[1:3], rep(p[1L], 3L),
                                                   p[2L], p[3L], p[4L])$logp
  fd <- vapply(seq_along(x), function(i) {
    perturb <- numeric(4L)
    perturb[i] <- 1e-6
    (cell_logs(x + perturb) - cell_logs(x - perturb)) / 2e-6
  }, numeric(3L))
  expect_equal(unname(terms$score[1:3, ]), fd, tolerance = 1e-8)
})

test_that("the ordered-beta intercept fit matches Julia and excludes masked values", {
  y <- rbind(c(0, 0.15, 0.24, 1, 0.20, 0, 0.40, 0.32, 0.36, 0.17, 0.58, 0, 0.42, 1, 0.27, 0.48),
             c(1, 0.74, 0.83, 0, 0.80, 1, 0.61, 0.73, 0.64, 0.81, 0.47, 1, 0.57, 0, 0.72, 0.52))
  fit <- .gllvm_fit_ordered_beta_intercepts(y)
  expect_true(fit$converged)
  expect_lt(max(abs(fit$beta - c(-0.6891191281784653, 0.6893601706054773))), 1e-5)
  expect_lt(max(abs(fit$cutpoints - c(-1.8171589226260252, 1.8174000127082317))), 1e-5)
  expect_lt(abs(fit$precision - 13.894252581150067), 1e-4)
  expect_lt(abs(fit$loglik - (-11.560623228345099)), 1e-9)

  incomplete <- y
  incomplete[1L, 3L] <- NA_real_
  y[1L, 3L] <- -3
  expect_equal(.gllvm_fit_ordered_beta_intercepts(incomplete),
               .gllvm_fit_ordered_beta_intercepts(y, mask = !is.na(incomplete)))
  expect_error(.gllvm_fit_ordered_beta_intercepts(y), "in \\[0, 1\\]")
  expect_error(.gllvm_fit_ordered_beta_intercepts(matrix(c(0, 0.2, 0.6), nrow = 1)),
               "zeros, ones, and interior values")
})

test_that("the ordered-beta intercept fit recovers its three-part generating model", {
  withr::local_seed(1206)
  beta <- c(-0.55, 0.75)
  c0 <- -1
  c1 <- 1.3
  phi <- 9
  y <- t(vapply(beta, function(b) {
    u <- runif(2000)
    mu <- plogis(b)
    prop <- rbeta(length(u), phi * mu, phi * (1 - mu))
    prop[u < plogis(c0 - b)] <- 0
    prop[u > plogis(c1 - b)] <- 1
    prop
  }, numeric(2000)))
  fit <- .gllvm_fit_ordered_beta_intercepts(y)
  expect_true(fit$converged)
  expect_lt(max(abs(fit$beta - beta)), 0.15)
  expect_lt(max(abs(fit$cutpoints - c(c0, c1))), 0.2)
  expect_lt(abs(fit$precision - phi), 1.5)
})

test_that("clipped interior means cannot identify the common location", {
  fit <- .gllvm_fit_ordered_beta_intercepts(matrix(c(0, 1, 1e-20, 2e-20, 3e-20), nrow = 1))
  expect_true(is.finite(fit$loglik))
  expect_false(fit$converged)
})
