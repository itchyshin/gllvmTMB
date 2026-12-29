## #929: Regression tests for the sparse `vcv = <sparseMatrix>` / `Ainv =`
## phylogenetic and pedigree precision route through
## `.resolve_sparse_phylo_precision()` and its direct resolver callers.

.make_issue929_pedigree <- function() {
  ## 9-individual 3-generation pedigree: 4 founders (f1..f4), 2 parents
  ## (p1, p2), 3 offspring (o1..o3). When only c("o3", "p1", "o1", "o2") are
  ## observed, unphenotyped ancestors p2 and f4 bridge o1-o2 and o1/o2-o3, so
  ## subsetting Ainv instead of keeping the full augmented precision changes
  ## the induced marginal covariance.
  ped <- data.frame(
    id   = c("f1", "f2", "f3", "f4", "p1", "p2", "o1", "o2", "o3"),
    sire = c(NA,   NA,   NA,   NA,   "f1", "f3", "p1", "p1", "p1"),
    dam  = c(NA,   NA,   NA,   NA,   "f2", "f4", "p2", "p2", "f4"),
    stringsAsFactors = FALSE
  )
  A_full <- gllvmTMB::pedigree_to_A(ped)
  Ainv_full <- gllvmTMB::pedigree_to_Ainv_sparse(ped)
  list(ped = ped, A_full = A_full, Ainv_full = Ainv_full)
}

test_that(".resolve_sparse_phylo_precision aligns tip-only sparse Ainv and matches dense A", {
  fx <- .make_issue929_pedigree()
  levs <- c("o3", "f2", "p1", "o1", "f4", "p2", "o2", "f1", "f3")
  species <- factor(
    c("o1", "f2", "o3", "o1", "p2", "f1", "o2", "p1", "f4", "f3"),
    levels = levs
  )
  species_id <- as.integer(species) - 1L

  res_canon <- gllvmTMB:::.resolve_sparse_phylo_precision(
    fx$Ainv_full, levs = levs, species_id = species_id
  )

  A_ord <- fx$A_full[levs, levs, drop = FALSE]
  expect_s4_class(res_canon$Ainv_phy_rr, "sparseMatrix")
  expect_identical(rownames(res_canon$Ainv_phy_rr), levs)
  expect_identical(colnames(res_canon$Ainv_phy_rr), levs)
  expect_identical(res_canon$n_aug_phy, length(levs))
  expect_identical(res_canon$species_aug_id, species_id)
  expect_equal(
    as.matrix(res_canon$Ainv_phy_rr),
    solve(A_ord),
    tolerance = 1e-10
  )
  ## Engine stores +log|A| = -log|A^{-1}|.
  expect_equal(
    res_canon$log_det_A_phy_rr,
    as.numeric(determinant(A_ord, logarithm = TRUE)$modulus),
    tolerance = 1e-10
  )

  ## Distinct row and column permutations and omitted colnames must resolve to
  ## the exact same aligned precision, log-determinant, and row map.
  perm_r <- rev(fx$ped$id)
  perm_c <- c(fx$ped$id[4:9], fx$ped$id[1:3])
  Ainv_perm <- fx$Ainv_full[perm_r, perm_c, drop = FALSE]
  res_perm <- gllvmTMB:::.resolve_sparse_phylo_precision(
    Ainv_perm, levs = levs, species_id = species_id
  )
  expect_identical(rownames(res_perm$Ainv_phy_rr), levs)
  expect_identical(colnames(res_perm$Ainv_phy_rr), levs)
  expect_equal(
    as.matrix(res_perm$Ainv_phy_rr),
    as.matrix(res_canon$Ainv_phy_rr),
    tolerance = 1e-12
  )
  expect_equal(res_perm$log_det_A_phy_rr, res_canon$log_det_A_phy_rr, tolerance = 1e-12)
  expect_identical(res_perm$n_aug_phy, res_canon$n_aug_phy)
  expect_identical(res_perm$species_aug_id, res_canon$species_aug_id)

  Ainv_nocol <- fx$Ainv_full[perm_r, perm_r, drop = FALSE]
  dimnames(Ainv_nocol) <- list(perm_r, NULL)
  res_nocol <- gllvmTMB:::.resolve_sparse_phylo_precision(
    Ainv_nocol, levs = levs, species_id = species_id
  )
  expect_equal(
    as.matrix(res_nocol$Ainv_phy_rr),
    as.matrix(res_canon$Ainv_phy_rr),
    tolerance = 1e-12
  )
  expect_equal(res_nocol$log_det_A_phy_rr, res_canon$log_det_A_phy_rr, tolerance = 1e-12)
  expect_identical(res_nocol$species_aug_id, res_canon$species_aug_id)
})

test_that(".resolve_sparse_phylo_precision keeps unphenotyped ancestors and preserves marginal density", {
  fx <- .make_issue929_pedigree()
  levs <- c("o3", "p1", "o1", "o2")
  species <- factor(c("o2", "o3", "p1", "o1", "o2", "o3"), levels = levs)
  species_id <- as.integer(species) - 1L

  res <- gllvmTMB:::.resolve_sparse_phylo_precision(
    fx$Ainv_full, levs = levs, species_id = species_id
  )

  expect_s4_class(res$Ainv_phy_rr, "sparseMatrix")
  expect_identical(res$n_aug_phy, nrow(fx$Ainv_full))
  expect_gt(res$n_aug_phy, length(levs))
  expect_identical(rownames(res$Ainv_phy_rr), rownames(fx$Ainv_full))
  expect_identical(colnames(res$Ainv_phy_rr), rownames(fx$Ainv_full))
  expect_true(all(res$species_aug_id >= 0L & res$species_aug_id < res$n_aug_phy))
  expect_identical(
    rownames(res$Ainv_phy_rr)[res$species_aug_id + 1L],
    as.character(species)
  )
  expect_false(identical(res$species_aug_id, species_id))
  expect_equal(
    res$log_det_A_phy_rr,
    as.numeric(determinant(fx$A_full, logarithm = TRUE)$modulus),
    tolerance = 1e-10
  )

  ## Marginalizing unphenotyped ancestors (Schur complement + block determinant)
  ## must recover the dense marginal covariance A_obs and its log-determinant.
  Q <- as.matrix(res$Ainv_phy_rr)
  obs_idx <- match(levs, rownames(Q))
  unobs_idx <- setdiff(seq_len(nrow(Q)), obs_idx)
  Q_uu <- Q[unobs_idx, unobs_idx, drop = FALSE]
  Q_marg <- Q[obs_idx, obs_idx, drop = FALSE] -
    Q[obs_idx, unobs_idx, drop = FALSE] %*% solve(Q_uu, Q[unobs_idx, obs_idx, drop = FALSE])
  A_obs <- fx$A_full[levs, levs, drop = FALSE]

  expect_equal(unname(Q_marg), unname(solve(A_obs)), tolerance = 1e-10)
  expect_equal(unname(solve(Q)[obs_idx, obs_idx, drop = FALSE]), unname(A_obs), tolerance = 1e-10)
  expect_equal(
    res$log_det_A_phy_rr + as.numeric(determinant(Q_uu, logarithm = TRUE)$modulus),
    as.numeric(determinant(A_obs, logarithm = TRUE)$modulus),
    tolerance = 1e-10
  )
  ## Subsetting the precision directly conditions on dropped ancestors (#612)
  ## and disagrees materially with the marginal covariance A_obs.
  expect_false(isTRUE(all.equal(
    unname(solve(Q[obs_idx, obs_idx, drop = FALSE])),
    unname(A_obs),
    tolerance = 1e-3
  )))

  ## Distinct row/column permutations on an augmented precision must align
  ## columns to rownames and remap species_aug_id to the same observed labels.
  rn <- rownames(fx$Ainv_full)
  perm_r <- rev(rn)
  perm_c <- c(rn[4:9], rn[1:3])
  res_perm <- gllvmTMB:::.resolve_sparse_phylo_precision(
    fx$Ainv_full[perm_r, perm_c, drop = FALSE],
    levs = levs,
    species_id = species_id
  )
  expect_identical(rownames(res_perm$Ainv_phy_rr), perm_r)
  expect_identical(colnames(res_perm$Ainv_phy_rr), perm_r)
  expect_identical(res_perm$n_aug_phy, res$n_aug_phy)
  expect_equal(res_perm$log_det_A_phy_rr, res$log_det_A_phy_rr, tolerance = 1e-10)
  expect_identical(
    rownames(res_perm$Ainv_phy_rr)[res_perm$species_aug_id + 1L],
    as.character(species)
  )
  expect_equal(
    unname(solve(as.matrix(res_perm$Ainv_phy_rr))[levs, levs, drop = FALSE]),
    unname(A_obs),
    tolerance = 1e-10
  )
})

test_that("direct precision resolvers agree across equivalent dense and sparse pedigree inputs", {
  fx <- .make_issue929_pedigree()

  ## Tip-only: dense phylo_slope adds a 1e-8 ridge whereas sparse Ainv does not.
  levs_all <- c("o3", "f2", "p1", "o1", "f4", "p2", "o2", "f1", "f3")
  df_all <- data.frame(
    species = factor(c("o1", "f2", "o3", "o1", "p2", "f1", "o2", "p1", "f4", "f3"),
                     levels = levs_all)
  )
  slope_dense <- gllvmTMB:::.resolve_phylo_slope_precision(
    phylo_tree = NULL, phylo_vcv = fx$A_full, data = df_all, group = "species"
  )
  slope_sparse <- gllvmTMB:::.resolve_phylo_slope_precision(
    phylo_tree = NULL, phylo_vcv = fx$Ainv_full, data = df_all, group = "species"
  )
  expect_identical(slope_sparse$n_aug, slope_dense$n_aug)
  expect_identical(slope_sparse$aug_id, slope_dense$aug_id)
  expect_identical(dimnames(slope_sparse$Ainv), dimnames(slope_dense$Ainv))
  expect_equal(as.matrix(slope_sparse$Ainv), as.matrix(slope_dense$Ainv), tolerance = 1e-5)
  expect_equal(slope_sparse$log_det, slope_dense$log_det, tolerance = 1e-5)

  Ainv_ridged <- Matrix::Matrix(
    solve(fx$A_full[levs_all, levs_all, drop = FALSE] + diag(1e-8, length(levs_all))),
    sparse = TRUE
  )
  dimnames(Ainv_ridged) <- list(levs_all, levs_all)
  slope_sparse_ridged <- gllvmTMB:::.resolve_phylo_slope_precision(
    phylo_tree = NULL, phylo_vcv = Ainv_ridged, data = df_all, group = "species"
  )
  expect_equal(as.matrix(slope_sparse_ridged$Ainv), as.matrix(slope_dense$Ainv), tolerance = 1e-10)
  expect_equal(slope_sparse_ridged$log_det, slope_dense$log_det, tolerance = 1e-10)

  ## Unphenotyped ancestors: sparse slope keeps full augmented precision while
  ## dense slope subsets A; induced marginal covariance matches on observed levels.
  levs_sub <- c("o3", "p1", "o1", "o2")
  df_sub <- data.frame(
    species = factor(c("o2", "o3", "p1", "o1", "o2", "o3"), levels = levs_sub)
  )
  slope_dense_sub <- gllvmTMB:::.resolve_phylo_slope_precision(
    phylo_tree = NULL, phylo_vcv = fx$A_full, data = df_sub, group = "species"
  )
  slope_sparse_sub <- gllvmTMB:::.resolve_phylo_slope_precision(
    phylo_tree = NULL, phylo_vcv = fx$Ainv_full, data = df_sub, group = "species"
  )
  expect_identical(slope_sparse_sub$n_aug, nrow(fx$Ainv_full))
  expect_identical(slope_dense_sub$n_aug, length(levs_sub))
  expect_identical(
    rownames(slope_sparse_sub$Ainv)[slope_sparse_sub$aug_id + 1L],
    as.character(df_sub$species)
  )
  expect_equal(
    unname(solve(as.matrix(slope_sparse_sub$Ainv))[levs_sub, levs_sub, drop = FALSE]),
    unname(solve(as.matrix(slope_dense_sub$Ainv))),
    tolerance = 1e-6
  )

  ## Unridged fixed-rho column-coef resolver matches to machine precision on
  ## equivalent dense A and augmented sparse Ainv.
  coef_dense <- gllvmTMB:::.resolve_phylo_coef_precision(
    phylo_tree = NULL, phylo_vcv = fx$A_full, data = df_sub,
    group = "species", rho = 1, allow_label_superset = TRUE
  )
  coef_sparse <- gllvmTMB:::.resolve_phylo_coef_precision(
    phylo_tree = NULL, phylo_vcv = fx$Ainv_full, data = df_sub,
    group = "species", rho = 1, allow_label_superset = TRUE
  )
  expect_identical(coef_sparse$n_aug, coef_dense$n_aug)
  expect_identical(coef_sparse$aug_id, coef_dense$aug_id)
  expect_equal(coef_sparse$K_rho, coef_dense$K_rho, tolerance = 1e-10)
  expect_equal(as.matrix(coef_sparse$Ainv), as.matrix(coef_dense$Ainv), tolerance = 1e-10)
  expect_equal(coef_sparse$log_det, coef_dense$log_det, tolerance = 1e-10)
})

test_that("tree-derived sparse precision matches tree and dense routes in .resolve_phylo_slope_precision", {
  skip_if_not_installed("ape")
  tree <- ape::read.tree(
    text = "(((sp1:0.25,sp2:0.25):0.25,(sp3:0.375,sp4:0.375):0.125):0.5,(sp5:0.625,sp6:0.625):0.375);"
  )
  phy_prec <- gllvmTMB:::.gllvm_phylo_tree_precision(tree, correlation = TRUE)
  Cphy <- ape::vcv(tree, corr = TRUE)

  ## Observe 5 of 6 tips in non-tree order so both internal nodes and an
  ## unobserved tip remain in the augmented precision.
  levs <- c("sp4", "sp1", "sp6", "sp2", "sp5")
  df <- data.frame(
    species = factor(c("sp6", "sp1", "sp4", "sp6", "sp2", "sp5"), levels = levs)
  )

  res_tree <- gllvmTMB:::.resolve_phylo_slope_precision(
    phylo_tree = tree, phylo_vcv = NULL, data = df, group = "species"
  )
  res_sparse <- gllvmTMB:::.resolve_phylo_slope_precision(
    phylo_tree = NULL, phylo_vcv = phy_prec$precision, data = df, group = "species"
  )
  res_dense <- gllvmTMB:::.resolve_phylo_slope_precision(
    phylo_tree = NULL, phylo_vcv = Cphy, data = df, group = "species"
  )

  expect_identical(res_sparse$n_aug, res_tree$n_aug)
  expect_identical(res_sparse$aug_id, res_tree$aug_id)
  expect_identical(
    rownames(res_sparse$Ainv)[res_sparse$aug_id + 1L],
    as.character(df$species)
  )
  expect_equal(as.matrix(res_sparse$Ainv), as.matrix(res_tree$Ainv), tolerance = 1e-12)
  expect_equal(res_sparse$log_det, res_tree$log_det, tolerance = 1e-10)

  A_marg <- solve(as.matrix(res_sparse$Ainv))[levs, levs, drop = FALSE]
  expect_equal(unname(A_marg), unname(Cphy[levs, levs, drop = FALSE]), tolerance = 1e-10)
  expect_equal(unname(A_marg), unname(solve(as.matrix(res_dense$Ainv))), tolerance = 1e-6)
})

test_that(".resolve_sparse_phylo_precision rejects malformed sparse inputs cleanly", {
  Q_rect <- Matrix::sparseMatrix(i = 1:2, j = 1:2, x = c(1, 1), dims = c(2L, 3L))
  expect_error(
    gllvmTMB:::.resolve_sparse_phylo_precision(Q_rect, levs = "a", species_id = 0L),
    regexp = "must be square"
  )

  Q_noname <- Matrix::sparseMatrix(i = 1:2, j = 1:2, x = c(1, 1))
  expect_error(
    gllvmTMB:::.resolve_sparse_phylo_precision(
      Q_noname, levs = c("a", "b"), species_id = 0:1
    ),
    regexp = "must have rownames"
  )

  Q_dupr <- Matrix::sparseMatrix(
    i = 1:2, j = 1:2, x = c(1, 1),
    dimnames = list(c("a", "a"), c("a", "b"))
  )
  expect_error(
    gllvmTMB:::.resolve_sparse_phylo_precision(Q_dupr, levs = "a", species_id = 0L),
    regexp = "must be unique"
  )

  Q_dupc <- Matrix::sparseMatrix(
    i = 1:2, j = 1:2, x = c(1, 1),
    dimnames = list(c("a", "b"), c("a", "a"))
  )
  expect_error(
    gllvmTMB:::.resolve_sparse_phylo_precision(
      Q_dupc, levs = c("a", "b"), species_id = 0:1
    ),
    regexp = "must be unique"
  )

  Q_mismatch <- Matrix::sparseMatrix(
    i = 1:2, j = 1:2, x = c(1, 1),
    dimnames = list(c("a", "b"), c("a", "c"))
  )
  expect_error(
    gllvmTMB:::.resolve_sparse_phylo_precision(
      Q_mismatch, levs = c("a", "b"), species_id = 0:1
    ),
    regexp = "must name the same levels"
  )

  Q_uncovered <- Matrix::sparseMatrix(
    i = 1:2, j = 1:2, x = c(1, 1),
    dimnames = list(c("a", "b"), c("a", "b"))
  )
  expect_error(
    gllvmTMB:::.resolve_sparse_phylo_precision(
      Q_uncovered, levs = c("a", "b", "c"), species_id = 0:2
    ),
    regexp = "do not cover all species levels"
  )
})
