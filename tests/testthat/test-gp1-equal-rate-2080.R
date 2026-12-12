test_that("GP-1 uses the exact Poisson rate when the count equals its mean", {
  y <- 2^120
  alpha <- 49 / 32
  expected <- stats::dpois(y, y, log = TRUE) - log1p(alpha * y)
  expect_identical(.gllvm_gp1_logmass(y, y, alpha), expected)
  # GLLVModels.jl ae1c5a305726ca1d5115f410b08441229421dc2c, GP-1 log mass.
  expect_lt(abs(.gllvm_gp1_logmass(y, y, alpha) - (-126.11151542930574)), 1e-12)
  expect_identical(.gllvm_gp1_logmass(2, 2, -1), -Inf)
})
