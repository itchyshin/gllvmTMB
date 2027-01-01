## cursor-cloud-1128: coverage for R/rng-utils.R helpers.

test_that(".gllvmTMB_jitter_offsets() returns no offsets when n < 1", {
  expect_identical(gllvmTMB:::.gllvmTMB_jitter_offsets(0L, 3L, 0.1), list())
  expect_identical(gllvmTMB:::.gllvmTMB_jitter_offsets(-1L, 3L, 0.1), list())
})

test_that(".gllvmTMB_jitter_offsets() is reproducible and does not clobber the caller RNG", {
  set.seed(20251129L)
  a <- runif(1L)
  set.seed(20251129L)
  off <- gllvmTMB:::.gllvmTMB_jitter_offsets(2L, 4L, sd = 0.05, seed = 77L)
  expect_length(off, 2L)
  expect_true(all(vapply(off, length, integer(1)) == 4L))
  expect_identical(a, runif(1L))
  again <- gllvmTMB:::.gllvmTMB_jitter_offsets(2L, 4L, sd = 0.05, seed = 77L)
  expect_equal(off, again)
})