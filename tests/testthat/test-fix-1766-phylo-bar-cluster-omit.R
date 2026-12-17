## Issue #1766: with `cluster` omitted, a bar-form phylo_* marker takes its
## grouping from the right of the bar and matches `cluster = "taxon"`.
## Kernel bars are slopes that keep their own grouping and are not adopted.

.fix1766_bar_layout <- function() {
  set.seed(1766)
  taxa <- paste0("tx", 1:6)
  tree <- ape::rcoal(length(taxa), tip.label = taxa)
  df <- expand.grid(
    plot = factor(paste0("p", 1:5)),
    taxon = factor(taxa),
    trait = factor(c("a", "b")),
    KEEP.OUT.ATTRS = FALSE
  )
  df$x <- stats::rnorm(nrow(df))
  df$value <- stats::rnorm(nrow(df))
  list(
    df = df,
    tree = tree,
    V = ape::vcv(tree, corr = TRUE),
    taxa = taxa
  )
}

.fix1766_bar_control <- function() {
  gllvmTMBcontrol(n_init = 1L, se = FALSE, laplace_auto_refit = FALSE)
}

.fix1766_bar_fit_pair <- function(formula, df) {
  ctrl <- .fix1766_bar_control()
  fit_omit <- gllvmTMB(
    formula,
    data = df, unit = "plot", trait = "trait",
    control = ctrl, silent = TRUE
  )
  fit_cluster <- gllvmTMB(
    formula,
    data = df, unit = "plot", trait = "trait", cluster = "taxon",
    control = ctrl, silent = TRUE
  )
  list(omit = fit_omit, cluster = fit_cluster)
}

.fix1766_expect_bar_match <- function(fits) {
  expect_s3_class(fits$omit, "gllvmTMB")
  expect_equal(fits$omit$opt$convergence, 0L)
  expect_equal(fits$cluster$opt$convergence, 0L)
  expect_equal(
    as.numeric(stats::logLik(fits$omit)),
    as.numeric(stats::logLik(fits$cluster)),
    tolerance = 1e-8
  )
}

test_that("phylo_latent(0 + trait | taxon) omits cluster with vcv and tree (#1766)", {
  skip_if_not_installed("ape")
  fx <- .fix1766_bar_layout()
  V <- fx$V
  tree <- fx$tree
  .fix1766_expect_bar_match(.fix1766_bar_fit_pair(
    value ~ 0 + trait + phylo_latent(0 + trait | taxon, d = 1, vcv = V),
    fx$df
  ))
  .fix1766_expect_bar_match(.fix1766_bar_fit_pair(
    value ~ 0 + trait + phylo_latent(0 + trait | taxon, d = 1, tree = tree),
    fx$df
  ))
})

test_that("phylo_latent(1 + x | taxon) omits cluster with vcv and tree (#1766)", {
  skip_if_not_installed("ape")
  fx <- .fix1766_bar_layout()
  V <- fx$V
  tree <- fx$tree
  .fix1766_expect_bar_match(.fix1766_bar_fit_pair(
    value ~ 0 + trait + phylo_latent(1 + x | taxon, d = 1, vcv = V),
    fx$df
  ))
  .fix1766_expect_bar_match(.fix1766_bar_fit_pair(
    value ~ 0 + trait + phylo_latent(1 + x | taxon, d = 1, tree = tree),
    fx$df
  ))
})

test_that("phylo_unique(0 + trait | taxon) omits cluster with vcv and tree (#1766)", {
  skip_if_not_installed("ape")
  fx <- .fix1766_bar_layout()
  V <- fx$V
  tree <- fx$tree
  .fix1766_expect_bar_match(.fix1766_bar_fit_pair(
    value ~ 0 + trait + phylo_unique(0 + trait | taxon, vcv = V),
    fx$df
  ))
  .fix1766_expect_bar_match(.fix1766_bar_fit_pair(
    value ~ 0 + trait + phylo_unique(0 + trait | taxon, tree = tree),
    fx$df
  ))
})

test_that("phylo_unique(1 + x | taxon) omits cluster with vcv and tree (#1766)", {
  skip_if_not_installed("ape")
  fx <- .fix1766_bar_layout()
  V <- fx$V
  tree <- fx$tree
  .fix1766_expect_bar_match(.fix1766_bar_fit_pair(
    value ~ 0 + trait + phylo_unique(1 + x | taxon, vcv = V),
    fx$df
  ))
  .fix1766_expect_bar_match(.fix1766_bar_fit_pair(
    value ~ 0 + trait + phylo_unique(1 + x | taxon, tree = tree),
    fx$df
  ))
})

test_that("phylo_scalar(0 + trait | taxon) omits cluster with vcv and tree (#1766)", {
  skip_if_not_installed("ape")
  fx <- .fix1766_bar_layout()
  V <- fx$V
  tree <- fx$tree
  .fix1766_expect_bar_match(.fix1766_bar_fit_pair(
    value ~ 0 + trait + phylo_scalar(0 + trait | taxon, vcv = V),
    fx$df
  ))
  .fix1766_expect_bar_match(.fix1766_bar_fit_pair(
    value ~ 0 + trait + phylo_scalar(0 + trait | taxon, tree = tree),
    fx$df
  ))
})

test_that("phylo bar markers report the bar grouping column (#1766)", {
  groups <- gllvmTMB:::.gllvmTMB_phylo_bare_groups(quote(
    value ~ phylo_latent(0 + trait | taxon, d = 1, vcv = V) +
      phylo_unique(1 + x | taxon, vcv = V) +
      phylo_scalar(0 + trait | taxon, vcv = V)
  ))
  expect_equal(
    groups$fn,
    c("phylo_latent", "phylo_unique", "phylo_scalar")
  )
  expect_equal(groups$group, rep("taxon", 3L))
})

test_that("kernel bar terms keep their own grouping when cluster is omitted (#1766)", {
  groups <- gllvmTMB:::.gllvmTMB_kernel_bare_groups(quote(
    value ~ kernel_indep(1 + x | g, K = K) +
      kernel_dep(1 + x | g, K = K) +
      kernel_latent(1 + x | g, K = K, d = 1) +
      kernel_indep(0 + trait | g, K = K)
  ))
  expect_equal(nrow(groups), 0L)

  fx <- .fix1766_bar_layout()
  K <- diag(length(fx$taxa))
  dimnames(K) <- list(fx$taxa, fx$taxa)
  ctrl <- .fix1766_bar_control()
  err <- tryCatch(
    suppressWarnings(gllvmTMB(
      value ~ 0 + trait + kernel_indep(1 + x | taxon, K = K),
      data = fx$df, unit = "plot", trait = "trait",
      control = ctrl, silent = TRUE
    )),
    error = function(e) e
  )
  expect_s3_class(err, "error")
  expect_false(inherits(err, "gllvmTMB_kernel_grouping"))
  expect_false(inherits(err, "gllvmTMB_cluster_grouping"))
  expect_match(conditionMessage(err), "placeholder")

  fit_cluster <- suppressWarnings(gllvmTMB(
    value ~ 0 + trait + kernel_indep(1 + x | taxon, K = K),
    data = fx$df, unit = "plot", trait = "trait", cluster = "taxon",
    control = ctrl, silent = TRUE
  ))
  expect_s3_class(fit_cluster, "gllvmTMB")
})
