test_that("Felsenstein contrasts match Julia for an unequal-edge tree", {
  skip_if_not_installed("ape")
  tree <- ape::read.tree(text = "((A:0.3,B:0.7):0.2,(C:0.5,(D:0.1,E:0.9):0.4):0.6);")
  fc <- .gllvm_felsenstein_contrasts(tree)

  # GLLVModels.jl dc132ec95c90a1172dda90e2f7ba25c885698898 on Totoro.
  # Julia input: make_phy([(6,7,.2), (7,1,.3), (7,2,.7), (6,8,.6),
  #     (8,3,.5), (8,9,.4), (9,4,.1), (9,5,.9)], 5; root_index=6).
  U <- rbind(
    c(0, 0, 0, 1, -1),
    c(0, 0, 1, -0.9, -0.1),
    c(1, -1, 0, 0, 0),
    c(0.7, 0.3, -0.49494949494949503, -0.45454545454545464,
      -0.050505050505050525)
  )
  expect_s4_class(fc$U, "dgCMatrix")
  expect_identical(colnames(fc$U), tree$tip.label)
  expect_equal(unname(as.matrix(fc$U)), U, tolerance = 1e-12)
  expect_equal(fc$weights, c(1, 0.99, 1, 1.2574747474747476), tolerance = 1e-12)
  expect_equal(unname(fc$c_root), c(0.47176480038557306, 0.20218491445095987,
                                  0.1613784239697968, 0.14820467507430318,
                                  0.01646718611936702), tolerance = 1e-12)
  expect_equal(fc$t_root, 0.27631938308297854, tolerance = 1e-12)
  expect_equal(fc$logabsdet_T, 0, tolerance = 1e-12)

  transform <- rbind(fc$c_root, as.matrix(fc$U))
  covariance <- ape::vcv.phylo(tree)[tree$tip.label, tree$tip.label]
  expect_equal(unname(transform %*% covariance %*% t(transform)),
               diag(c(fc$t_root, fc$weights)), tolerance = 1e-12)
  expect_equal(as.numeric(determinant(transform)$modulus), fc$logabsdet_T,
               tolerance = 1e-12)
  expect_equal(.gllvm_felsenstein_contrasts(ape::reorder.phylo(tree, "postorder")), fc)
})

test_that("Felsenstein contrasts check topology and Brownian branch lengths", {
  skip_if_not_installed("ape")
  two <- ape::read.tree(text = "(A:1,B:2);")
  fc <- .gllvm_felsenstein_contrasts(two)
  expect_equal(unname(as.matrix(fc$U)), matrix(c(1, -1), 1L))
  expect_equal(fc$weights, 3)
  expect_equal(unname(fc$c_root), c(2/3, 1/3))
  expect_equal(fc$t_root, 2/3)
  expect_error(.gllvm_felsenstein_contrasts(ape::read.tree(text = "(A:1,B:1,C:1);")),
               "bifurcating")
  zero <- ape::read.tree(text = "((A:1,B:1):0,C:1);")
  expect_error(.gllvm_felsenstein_contrasts(zero), "positive branch lengths")
  expect_error(.gllvm_felsenstein_contrasts("(A:1,B:2);"), "phylogeny object")
})
