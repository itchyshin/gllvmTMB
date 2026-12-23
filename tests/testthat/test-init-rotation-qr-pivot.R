test_that("RR packing preserves a nearly dependent leading loading block", {
  b <- 1e-8
  lambda <- rbind(
    c(1, 0, 0),
    c(1, 0, b),
    c(0, 1, 0),
    c(1, 0, -b),
    c(0, 0, 0.5)
  )
  scores <- diag(3)
  rot <- gllvmTMB:::.gllvmTMB_lower_triangular_rotation(lambda, scores)
  theta <- gllvmTMB:::.gllvmTMB_pack_rr_theta(rot$loadings)
  unpacked <- matrix(0, nrow(lambda), ncol(lambda))
  d <- seq_len(ncol(lambda))
  diag(unpacked) <- theta[d]
  unpacked[lower.tri(unpacked)] <- theta[-d]
  expect_equal(tcrossprod(unpacked), tcrossprod(lambda), tolerance = 1e-12)
  expect_equal(tcrossprod(unpacked, rot$scores), tcrossprod(lambda, scores), tolerance = 1e-12)
})

test_that("the svd start packs a nearly dependent leading loading block", {
  b <- 1e-8
  lambda <- rbind(
    c(1, 0, 0),
    c(1, 0, b),
    c(0, 1, 0),
    c(1, 0, -b),
    c(0, 0, 0.5)
  )
  n_groups <- 4L
  ## Centred orthogonal scores with unit variance, so that the rank-3 SVD of
  ## the residual matrix has loadings with crossproduct lambda lambda^T.
  scores <- cbind(c(1, 1, -1, -1), c(1, -1, 1, -1), c(1, -1, -1, 1)) / 2 *
    sqrt(n_groups - 1L)
  resid <- scores %*% t(lambda)
  start <- gllvmTMB:::.gllvmTMB_svd_latent_start(
    resid = as.vector(resid),
    trait_id = rep(0:4, each = n_groups),
    group_id = rep(0:3, times = 5L),
    n_traits = 5L, n_groups = n_groups, rank = 3L
  )
  expect_false(is.null(start))
  unpacked <- matrix(0, 5L, 3L)
  diag(unpacked) <- start$theta[1:3]
  unpacked[lower.tri(unpacked)] <- start$theta[-(1:3)]
  expect_equal(tcrossprod(unpacked), tcrossprod(lambda), tolerance = 1e-12)
  expect_equal(unpacked %*% start$z, t(resid), tolerance = 1e-12)
})
