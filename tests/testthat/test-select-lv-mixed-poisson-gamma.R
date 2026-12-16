test_that("mixed Gamma and Poisson retain their two normalized cell likelihoods", {
  families <- list(amount = Gamma(link = "log"), count = poisson())
  expect_identical(.lv_mixed_rank_families(families, names(families)), c(amount = 4L, count = 2L))
  expect_error(.lv_mixed_rank_families(c(families, list(z = gaussian())), c(names(families), "z")),
               "requires Gamma log and Poisson log")
  response <- c(2.2, 0, 0.6, 7)
  eta <- c(-0.4, 0.2, 1.1, 0.9)
  shape <- c(2.3, NA, 6.1, NA)
  score <- function(y = response, alpha = shape) {
    .lv_mixed_laplace(y, eta, matrix(0, 4, 4), rep(FALSE, 4), numeric(), gamma_shape = alpha)
  }
  expected <- sum(dgamma(response[c(1, 3)], shape[c(1, 3)], rate = shape[c(1, 3)] / exp(eta[c(1, 3)]),
                         log = TRUE)) +
    sum(dpois(response[c(2, 4)], exp(eta[c(2, 4)]), log = TRUE))
  expect_equal(score(), expected, tolerance = 1e-12)
  expect_error(score(c(0, response[-1])), "strictly positive Gamma")
  expect_error(score(alpha = replace(shape, 1, -1)), "finite positive shape")
})
