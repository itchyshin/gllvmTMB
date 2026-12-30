## NA / NaN confidence levels (and NA nsim) reach the package's own validation
## messages instead of base R's "missing value where TRUE/FALSE needed".

test_that("profile thresholds validate a non-finite level", {
  expect_error(gllvmTMB:::.qchisq_threshold(NA_real_), "must be a single value in \\(0, 1\\)")
  expect_error(gllvmTMB:::.qchisq_threshold(NaN), "must be a single value in \\(0, 1\\)")
  expect_error(gllvmTMB:::.qt_threshold(NA_real_, 5), "must be a single value in \\(0, 1\\)")
  expect_equal(gllvmTMB:::.qchisq_threshold(0.95), stats::qchisq(0.95, df = 1L) / 2)
})

test_that("VA bootstrap intervals validate a non-finite level", {
  expect_error(gllvmTMB:::.va_bootstrap_beta_ci(NULL, level = NA_real_),
               "must be a single number in \\(0, 1\\)")
  expect_error(gllvmTMB:::.va_bootstrap_loadings_ci(NULL, level = NaN),
               "must be a single number in \\(0, 1\\)")
})

test_that("proportion intervals validate a non-finite level", {
  fake <- structure(list(), class = "gllvmTMB_multi")
  expect_error(
    gllvmTMB:::.proportions_validate_inputs(fake, components = NULL, trait_idx = 1L, level = NA_real_),
    "must be a scalar in \\(0, 1\\)"
  )
})
