test_that("both two-psi comparisons accept phylogeny overrides on legacy fits", {
  skip_if_not_installed("ape")
  set.seed(1568)
  n_sp <- 30L
  tree <- ape::rcoal(n_sp)
  tree$tip.label <- paste0("sp", seq_len(n_sp))
  Cphy <- ape::vcv(tree, corr = TRUE)
  df <- expand.grid(
    species = factor(tree$tip.label, levels = tree$tip.label),
    trait = factor(paste0("t", 1:3))
  )
  df$value <- rnorm(nrow(df))
  fit <- suppressWarnings(suppressMessages(gllvmTMB(
    value ~ 0 + trait +
      phylo_latent(species, d = 1, unique = TRUE, vcv = Cphy) +
      indep(0 + trait | species),
    data = df, trait = "trait", unit = "species", cluster = "species"
  )))

  ## Current fits still recover their stored phylogeny without an override.
  stored <- .refit_inputs(fit)
  expect_false(is.null(stored$phylo_vcv))
  expect_identical(stored$phylo_vcv, fit$phylo_vcv)
  expect_identical(stored$phylo_tree, fit$phylo_tree)

  ## Simulate a fit saved before phylogenies were stored.
  old <- fit
  old[c("phylo_vcv", "phylo_tree")] <- list(NULL, NULL)
  for (cmp in list(compare_dep_vs_two_psi, compare_indep_vs_two_psi)) {
    expect_error(cmp(old), "Could not find .*phylo_vcv.*phylo_tree")

    from_vcv <- suppressMessages(cmp(old, phylo_vcv = Cphy))
    expect_s3_class(from_vcv$alt_fit, "gllvmTMB_multi")

    from_tree <- suppressMessages(cmp(old, phylo_tree = tree))
    expect_s3_class(from_tree$alt_fit, "gllvmTMB_multi")
  }
})

test_that("explicit phylogeny overrides replace stored representations", {
  fit <- structure(
    list(
      use = list(phylo_rr = TRUE, phylo_diag = TRUE),
      phylo_vcv = diag(2),
      phylo_tree = NULL
    ),
    class = "gllvmTMB_multi"
  )
  tree <- structure(
    list(
      edge = matrix(c(3L, 3L, 1L, 2L), ncol = 2L),
      edge.length = c(1, 1),
      tip.label = c("sp1", "sp2"),
      Nnode = 1L
    ),
    class = "phylo"
  )
  Cphy <- matrix(c(1, 0.5, 0.5, 1), 2, 2)

  ## An explicit matrix takes precedence over a different stored matrix.
  inputs <- .refit_inputs(fit, phylo_vcv = Cphy)
  expect_identical(inputs$phylo_vcv, Cphy)
  expect_null(inputs$phylo_tree)

  ## An explicit tree must not inherit the stored matrix.
  inputs <- .refit_inputs(fit, phylo_tree = tree)
  expect_identical(inputs$phylo_tree, tree)
  expect_null(inputs$phylo_vcv)

  ## Conversely, an explicit matrix must not inherit a stored tree.
  fit[c("phylo_vcv", "phylo_tree")] <- list(NULL, tree)
  inputs <- .refit_inputs(fit, phylo_vcv = Cphy)
  expect_identical(inputs$phylo_vcv, Cphy)
  expect_null(inputs$phylo_tree)

  ## Without an override, the stored tree is still used.
  inputs <- .refit_inputs(fit)
  expect_identical(inputs$phylo_tree, tree)
  expect_null(inputs$phylo_vcv)
})
