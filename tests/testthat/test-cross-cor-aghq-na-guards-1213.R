## NA / NaN inputs reach the existing validation messages instead of base R's
## "missing value where TRUE/FALSE needed".

test_that("extract_cross_correlations() validates a non-finite conf", {
  fake <- structure(list(), class = "gllvmTMB_multi")
  expect_error(extract_cross_correlations(fake, conf = NA_real_),
               "must be a single number in \\(0, 1\\)")
  expect_error(extract_cross_correlations(fake, conf = NaN),
               "must be a single number in \\(0, 1\\)")
})

test_that("AGHQ node helpers validate a non-finite size", {
  expect_error(gllvmTMB:::.gauss_hermite_physicist(NA_real_), "k must be a positive integer")
  expect_error(gllvmTMB:::.aghq_grid(NA_real_, 3L), "d must be a positive integer")
  expect_error(gllvmTMB:::.aghq_grid(Inf, 3L), "d must be a positive integer")
  ## ordinary input unchanged
  expect_equal(gllvmTMB:::.gauss_hermite_physicist(1L)$weights, sqrt(pi))
})
