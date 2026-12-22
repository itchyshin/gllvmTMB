## NA / NaN levels passed to exported interval functions reach their own
## validation messages instead of "missing value where TRUE/FALSE needed".

.fake_multi_w5b <- function() structure(list(), class = "gllvmTMB_multi")

test_that("slope_sd_ci() validates a non-finite level", {
  expect_error(slope_sd_ci(.fake_multi_w5b(), level = NA_real_),
               "must be a single number in \\(0, 1\\)")
  expect_error(slope_sd_ci(.fake_multi_w5b(), level = NaN),
               "must be a single number in \\(0, 1\\)")
})

test_that("loading_ci() validates a non-finite conf_level", {
  expect_error(loading_ci(.fake_multi_w5b(), conf_level = NA_real_),
               "must be a single number in \\(0, 1\\)")
  expect_error(loading_ci(.fake_multi_w5b(), conf_level = NaN),
               "must be a single number in \\(0, 1\\)")
})
