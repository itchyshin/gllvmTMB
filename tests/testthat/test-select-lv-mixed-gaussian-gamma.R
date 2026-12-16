test_that("Gaussian-Gamma uses one Gaussian SD and separate Gamma shapes", {
  families <- list(x = gaussian(), a = Gamma(link = "log"), z = gaussian(),
                   b = Gamma(link = "log"))
  expect_identical(.lv_mixed_rank_families(families, names(families)),
                   c(x = 0L, a = 4L, z = 0L, b = 4L))
  expect_error(.lv_mixed_rank_families(c(families, list(count = poisson())),
                                      c(names(families), "count")),
               "requires Gamma log paired with")
  expect_error(.lv_mixed_rank_families(c(families, list(amount = exponential())),
                                      c(names(families), "amount")),
               "requires Gamma log paired with")

  y <- c(-.5, 1.5, .8, 3)
  eta <- c(.1, .3, -.2, .8)
  sigma <- .65
  shape <- c(NA_real_, 1.7, NA_real_, 6.2)
  normal <- is.na(shape)
  expected <- sum(dnorm(y[normal], eta[normal], sigma, log = TRUE)) +
    sum(dgamma(y[!normal], shape[!normal], rate = shape[!normal] / exp(eta[!normal]), log = TRUE))
  expect_equal(.lv_mixed_laplace(y, eta, matrix(0, 4, 4), normal, sigma, gamma_shape = shape),
               expected, tolerance = 1e-12)
})
