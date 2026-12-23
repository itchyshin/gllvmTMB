# block_V() refused NA but not Inf in sampling_var. An infinite variance went
# through and came back as Inf and NaN (Inf * 0) entries in V, which meta_V()
# would then use as a sampling covariance.

test_that("block_V() refuses Inf in sampling_var", {
  expect_error(
    block_V(c("s1", "s1"), c(Inf, 1)),
    regexp = "must be finite",
    class = "rlang_error"
  )
  expect_error(
    block_V(c("s1", "s1", "s2"), c(0.1, 0.2, Inf), rho_within = 0.5),
    regexp = "must be finite",
    class = "rlang_error"
  )
  expect_error(
    block_V(c("a", "b"), c(-Inf, 0.2)),
    regexp = "must be finite",
    class = "rlang_error"
  )
})

test_that("block_V() with finite sampling_var is unchanged", {
  V <- block_V(c("s1", "s1", "s2"), c(0.1, 0.4, 0.3), rho_within = 0.5)
  expect_true(all(is.finite(V)))
  expect_equal(V[1, 2], 0.5 * sqrt(0.1 * 0.4))
  expect_equal(diag(V), c(0.1, 0.4, 0.3))
})

test_that("block_V() does not call text sampling_var infinite", {
  err <- expect_error(block_V(c("s1", "s1"), c("0.1", "0.4")))
  expect_false(grepl("infinite", conditionMessage(err), fixed = TRUE))
})
