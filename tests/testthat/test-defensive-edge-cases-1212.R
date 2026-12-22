## Defensive edge cases (12 Dec): NA / non-finite / empty inputs reach the
## package's own validation messages instead of base-R errors such as
## "missing value where TRUE/FALSE needed" or La.svd() failures.

.fake_multi_1212 <- function() structure(list(), class = "gllvmTMB_multi")

test_that("communality Wald CI validates NA level and NA trait_idx", {
  f <- .fake_multi_1212()
  expect_error(
    gllvmTMB:::.communality_wald_ci(f, tier = "unit", trait_idx = 1L, level = NA_real_),
    "must be a single number in \\(0, 1\\)"
  )
  expect_error(
    gllvmTMB:::.communality_wald_ci(f, tier = "unit", trait_idx = NA_integer_),
    "must be a single integer"
  )
})

test_that("communality bootstrap CI validates NA level, nsim and trait_idx", {
  f <- .fake_multi_1212()
  expect_error(
    gllvmTMB:::.communality_bootstrap_ci(f, tier = "unit", trait_idx = 1L, level = NA_real_),
    "must be a single number in \\(0, 1\\)"
  )
  expect_error(
    gllvmTMB:::.communality_bootstrap_ci(f, tier = "unit", trait_idx = 1L, nsim = NA_real_),
    "must be a positive integer"
  )
  expect_error(
    gllvmTMB:::.communality_bootstrap_ci(f, tier = "unit", trait_idx = 1L, nsim = Inf),
    "must be a positive integer"
  )
  expect_error(
    gllvmTMB:::.communality_bootstrap_ci(f, tier = "unit", trait_idx = NA_integer_),
    "must be a single integer"
  )
})

test_that("compare_loadings() refuses non-finite and zero-column loadings clearly", {
  expect_error(
    compare_loadings(matrix(c(1, NA, 0, 1), 2, 2), diag(2)),
    "finite entries"
  )
  expect_error(
    compare_loadings(diag(2), matrix(c(1, Inf, 0, 1), 2, 2)),
    "finite entries"
  )
  expect_error(
    compare_loadings(matrix(numeric(0), 3, 0), matrix(numeric(0), 3, 0)),
    "at least one column"
  )
  ## ordinary input is unchanged
  L <- matrix(c(1, 0.5, 0.2, 0, 1, 0.3), 3, 2)
  out <- compare_loadings(L, L)
  expect_lt(out$frobenius, 1e-12)
})

test_that("compare_loadings() still takes logical loading matrices", {
  L <- matrix(c(TRUE, TRUE, FALSE, FALSE, FALSE, TRUE), 3, 2)
  expect_equal(compare_loadings(L, L * 0.5), compare_loadings(L + 0, L * 0.5))
  expect_lt(compare_loadings(L, L)$frobenius, 1e-12)
})
