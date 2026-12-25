## refs #2133. A scalar weight of 1 is broadcast and masked where Y is NA.
## An explicit all-ones matrix is the same unit-weight input and must be
## accepted the same way. Non-unit matrices still need NA on masked cells.

nw_2133 <- function(...) {
  gllvmTMB:::normalise_weights(...)
}

test_that("all-ones weight matrix matches scalar 1 on a masked wide response", {
  mask <- matrix(c(FALSE, TRUE), 2, 1)
  scalar <- nw_2133(
    1, "wide_matrix",
    n_obs = 1L, n_units = 2L, n_traits = 1L, na_mask = mask
  )
  ones <- nw_2133(
    matrix(1, 2, 1), "wide_matrix",
    n_obs = 1L, n_units = 2L, n_traits = 1L, na_mask = mask
  )
  expect_equal(scalar, 1)
  expect_equal(ones, scalar)
})

test_that("all-ones weight matrix keeps masked cells at 0 when drop_masked is FALSE", {
  mask <- matrix(c(FALSE, TRUE), 2, 1)
  expect_equal(
    nw_2133(
      matrix(1, 2, 1), "wide_matrix",
      n_obs = 2L, n_units = 2L, n_traits = 1L,
      na_mask = mask, drop_masked = FALSE
    ),
    c(1, 0)
  )
})

test_that("non-unit weight matrix still requires NA on masked response cells", {
  mask <- matrix(c(FALSE, TRUE), 2, 1)
  expect_error(
    nw_2133(
      matrix(2, 2, 1), "wide_matrix",
      n_obs = 1L, n_units = 2L, n_traits = 1L, na_mask = mask
    ),
    "value where"
  )
  expect_error(
    nw_2133(
      matrix(c(1, 2), 2, 1), "wide_matrix",
      n_obs = 1L, n_units = 2L, n_traits = 1L, na_mask = mask
    ),
    "value where"
  )
})

test_that("NA weights on observed cells are still rejected for an otherwise unit matrix", {
  mask <- matrix(c(FALSE, TRUE), 2, 1)
  expect_error(
    nw_2133(
      matrix(c(NA, 1), 2, 1), "wide_matrix",
      n_obs = 1L, n_units = 2L, n_traits = 1L, na_mask = mask
    ),
    "NA where"
  )
})

test_that("aligned NA weights on masked cells remain accepted", {
  mask <- matrix(c(FALSE, TRUE), 2, 1)
  expect_equal(
    nw_2133(
      matrix(c(1, NA), 2, 1), "wide_matrix",
      n_obs = 1L, n_units = 2L, n_traits = 1L, na_mask = mask
    ),
    1
  )
})
