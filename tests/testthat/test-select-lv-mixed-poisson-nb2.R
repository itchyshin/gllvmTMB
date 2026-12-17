test_that("mixed NB2 and Poisson use separate normalized count likelihoods", {
  families <- list(overdispersed = nbinom2(), count = poisson())
  expect_identical(.lv_mixed_rank_families(families, names(families)),
                   c(overdispersed = 5L, count = 2L))
  expect_error(.lv_mixed_rank_families(c(families, list(z = gaussian())), c(names(families), "z")),
               "requires NB2 log and Poisson log")
  y <- c(0, 3, 8, 0)
  eta <- c(-0.3, 1.4, 1.6, 0.8)
  sizes <- c(0.4, NA_real_, 2.3, NA_real_)
  score <- function(y = c(0, 3, 8, 0), size = sizes) {
    .lv_mixed_laplace(y, eta, matrix(0, 4, 4), rep(FALSE, 4), numeric(), nb2_size = size)
  }
  nb2 <- !is.na(sizes)
  expected <- sum(dnbinom(y[nb2], size = sizes[nb2], mu = exp(eta[nb2]), log = TRUE)) +
    sum(dpois(y[!nb2], lambda = exp(eta[!nb2]), log = TRUE))
  expect_equal(score(), expected, tolerance = 1e-12)
  expect_error(score(replace(y, 1, -1)), "nonnegative integer NB2 counts")
  expect_error(score(size = replace(sizes, 1, Inf)), "finite positive size")
})
