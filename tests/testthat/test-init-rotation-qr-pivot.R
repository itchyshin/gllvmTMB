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
