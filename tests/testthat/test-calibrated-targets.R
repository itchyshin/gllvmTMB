test_that("structured variance and repeatability preserve their exact nulls", {
  d <- list(p = 4L, x = matrix(1, 8, 1), ranks = c(2L, 1L), noise = c(0, .1, .1, .1))
  W <- matrix(seq_len(24) / 24, 6L)
  for (target in c("variance", "repeatability")) {
    for (x in c(0, .25, 1)) {
      for (j in 1:2) {
        if (target == "repeatability" && x == 1 && d$noise[j] > 0) next
        map <- gllvmTMB:::.target_map(d, W, target, x, j, j)
        blocks <- gllvmTMB:::.quartet_blocks(d, gllvmTMB:::.target_parameters(d, map$W))
        expect_equal(gllvmTMB:::.target_value(blocks, target, j, j), x, tolerance = 1e-13)
        if (x == 0) expect_identical(blocks$P[j, j], 0)
        if (target == "repeatability" && x == 1) expect_identical(blocks$Q[j, j], 0)
      }
    }
  }
})

test_that("zero-total ratios stay undefined and variance is defined at zero", {
  blocks <- list(P = matrix(0, 2, 2), Q = diag(2))
  value <- gllvmTMB:::.target_value
  expect_identical(value(blocks, "variance", 1, 1), 0)
  expect_identical(value(blocks, "repeatability", 1, 1), 0)
  blocks$Q[1, 1] <- 0
  expect_true(is.na(value(blocks, "repeatability", 1, 1)))
  expect_true(is.na(value(blocks, "correlation", 1, 2)))
  expect_error(calibrated_confset(NULL, NULL, NULL, NULL, 1, c(1, 1),
                                  target = "variance"), "variance grid")
})

test_that("structured correlation preserves its constraint across ranks", {
  for (rank in 1:3) {
    d <- list(p = 4L, x = matrix(1, 8, 1), ranks = c(rank, 1L), noise = rep(.1, 4))
    W <- matrix(seq_len((rank + 4L) * 4L) / 16, rank + 4L)
    for (rho in c(-1, -.47, 0, .47, 1)) {
      map <- gllvmTMB:::.target_map(d, W, "correlation", rho, 1, 2)
      blocks <- gllvmTMB:::.quartet_blocks(d, gllvmTMB:::.target_parameters(d, map$W))
      expect_equal(gllvmTMB:::.target_value(blocks, "correlation", 1, 2), rho, tolerance = 1e-13)
      G <- matrix(sin(seq_along(W)), nrow(W))
      objective <- function(w) sum(gllvmTMB:::.target_map(d, w, "correlation", rho, 1, 2)$W * G)
      g <- map$pullback(G)
      for (k in seq_along(W)) {
        step <- replace(0 * W, k, 1e-6)
        expect_lt(abs((objective(W + step) - objective(W - step)) / 2e-6 - g[k]), 1e-8)
      }
    }
  }
})
