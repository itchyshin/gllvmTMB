## #1138: `predict(newdata = )` re-adds the reduced-rank phylogenetic / animal
## random-regression tier (`phylo_latent_slope`), the intercept and slope
## blocks of `phylo_latent(1 + x | species, d = K)` and
## `animal_latent(1 + x | id, d = K, ...)`.
##
## Conventions pinned here (src/gllvmTMB.cpp):
##   PARAMETER_ARRAY(g_phy_slope) -- n_aug_phy x d_phy_slope x n_lhs_cols_lat
##   REPORT(Lambda_phy_slope)     -- n_traits  x d_phy_slope x n_lhs_cols_lat
##   eta(o) += sum_k Z_phy_lat(o, k) *
##     sum_f Lambda_phy_slope(t, f, k) * g_phy_slope(species_aug_id(o), f, k)
##
## On training rows (`newdata = fit$data`), `predict(fit, newdata = fit$data)$est`
## must match `predict(fit)$est` (and `fit$report$eta`) to `<= 1e-12` with no
## `gllvmTMB_predict_newdata_re_dropped` warning. Unseen species levels (including
## unobserved tips of the tree) get zero contribution; missing grouping or
## covariate columns fall back cleanly to fixed-effects-only with the omitted
## warning naming `"phylo_latent_slope"`.

## A ladder tree built by hand (no ape needed): tip i hangs off internal node
## i, the last two tips share the deepest node, every tip is at height 1.
.phylo_latent_slope_1138_tree <- function(n_tips) {
  n_node <- n_tips - 1L
  depth <- (seq_len(n_node) - 1) / n_node
  parent <- integer(0)
  child <- integer(0)
  len <- numeric(0)
  for (i in seq_len(n_node)) {
    parent <- c(parent, n_tips + i)
    child <- c(child, i)
    len <- c(len, 1 - depth[i])
    if (i < n_node) {
      parent <- c(parent, n_tips + i)
      child <- c(child, n_tips + i + 1L)
      len <- c(len, depth[i + 1L] - depth[i])
    } else {
      parent <- c(parent, n_tips + i)
      child <- c(child, n_tips)
      len <- c(len, 1 - depth[i])
    }
  }
  structure(
    list(
      edge = cbind(parent, child, deparse.level = 0),
      edge.length = len,
      tip.label = paste0("sp", seq_len(n_tips)),
      Nnode = n_node
    ),
    class = "phylo"
  )
}

## The correlation matrix the same ladder tree implies.
.phylo_latent_slope_1138_vcv <- function(n_tips) {
  n_node <- n_tips - 1L
  depth <- (seq_len(n_node) - 1) / n_node
  C <- outer(seq_len(n_tips), seq_len(n_tips), function(i, j) {
    depth[pmin(i, j, n_node)]
  })
  diag(C) <- 1
  dimnames(C) <- list(paste0("sp", seq_len(n_tips)), paste0("sp", seq_len(n_tips)))
  C
}

## Nine observed species out of eleven tips, four traits, four replicates per
## species. Species factor levels are out of tip order and two tips ("sp5",
## "sp7") are unobserved, so with `tree =` `species_aug_id` differs from both
## `species_id` and tip number. Rank-2 intercept and slope signals ensure both
## factors and both design columns are non-trivial.
.phylo_latent_slope_1138_fixture <- function() {
  n_tips <- 11L
  observed <- c("sp6", "sp2", "sp11", "sp4", "sp1", "sp9", "sp3", "sp8", "sp10")
  traits <- paste0("t", 1:4)
  dat <- expand.grid(
    trait = traits, rep = 1:4, species = observed,
    stringsAsFactors = FALSE
  )
  dat$species <- factor(dat$species, levels = observed)
  dat$trait <- factor(dat$trait, levels = traits)
  dat$site <- factor(paste(dat$species, dat$rep, sep = "_"))
  sp <- as.integer(dat$species)
  tr <- as.integer(dat$trait)
  i <- seq_len(nrow(dat))
  x_vals <- c(-2, -0.5, 0.5, 2)
  dat$x <- x_vals[((dat$rep + sp - 2L) %% length(x_vals)) + 1L]

  a1 <- sin(1.3 * sp)
  a2 <- cos(2.1 * sp)
  b1 <- cos(1.7 * sp)
  b2 <- sin(2.7 * sp)
  load_a1 <- c(1.0, 0.6, -0.5, 0.8)[tr]
  load_a2 <- c(-0.5, 0.9, 0.7, 0.2)[tr]
  load_b1 <- c(0.8, -0.5, 0.6, 0.3)[tr]
  load_b2 <- c(0.4, 0.7, -0.6, -0.8)[tr]
  dat$value <- c(0.4, -0.2, 0.7, 0.1)[tr] +
    load_a1 * a1 + load_a2 * a2 +
    dat$x * (load_b1 * b1 + load_b2 * b2) +
    0.15 * sin(12.9898 * i) + 0.1 * cos(4.1 * i)
  list(
    data = dat,
    tree = .phylo_latent_slope_1138_tree(n_tips),
    vcv = .phylo_latent_slope_1138_vcv(n_tips)
  )
}

.phylo_latent_slope_1138_fit <- function(formula, data) {
  suppressMessages(suppressWarnings(gllvmTMB::gllvmTMB(
    formula,
    data = data, trait = "trait", unit = "site", cluster = "species",
    family = gaussian(),
    control = gllvmTMB::gllvmTMBcontrol(se = FALSE, n_init = 1L),
    silent = TRUE
  )))
}

## Capture any gllvmTMB_predict_newdata_re_dropped warning, or return NULL.
.phylo_latent_slope_1138_dropped <- function(fit, newdata) {
  caught <- NULL
  withCallingHandlers(
    suppressMessages(predict(fit, newdata = newdata)),
    gllvmTMB_predict_newdata_re_dropped = function(w) {
      caught <<- w
      invokeRestart("muffleWarning")
    }
  )
  caught
}

test_that("#1138: phylo_latent_slope is re-added on newdata, exactly", {
  skip_on_cran()
  skip_if_not_installed("TMB")

  fx <- .phylo_latent_slope_1138_fixture()
  dat <- fx$data
  tree <- fx$tree
  vcv <- fx$vcv

  formulas <- list(
    "phylo_latent d=1, tree" =
      value ~ 0 + trait + phylo_latent(1 + x | species, d = 1, tree = tree),
    "phylo_latent d=1, vcv" =
      value ~ 0 + trait + phylo_latent(1 + x | species, d = 1, vcv = vcv),
    "animal_latent d=1, A" =
      value ~ 0 + trait + animal_latent(1 + x | species, d = 1, A = vcv),
    "phylo_latent d=1, tree + (1 | site)" =
      value ~ 0 + trait + phylo_latent(1 + x | species, d = 1, tree = tree) + (1 | site)
  )

  for (label in names(formulas)) {
    fit <- .phylo_latent_slope_1138_fit(formulas[[label]], dat)
    expect_identical(
      as.integer(fit$tmb_data$use_phylo_latent_slope), 1L,
      info = label
    )
    expect_identical(
      as.integer(fit$tmb_data$d_phy_slope), 1L,
      info = label
    )

    ref <- suppressMessages(predict(fit))$est
    eta <- as.numeric(fit$report$eta)

    ## Ensure the random-effect block is genuinely active and non-trivial.
    fixed_only <- suppressMessages(predict(fit, newdata = fit$data, re_form = ~0))$est
    expect_gt(max(abs(ref - fixed_only)), 0.05, label = label)

    ## Exact identity on training rows with zero re_dropped warning.
    expect_null(.phylo_latent_slope_1138_dropped(fit, fit$data), info = label)
    expect_no_warning(suppressMessages(predict(fit, newdata = fit$data)))
    on_newdata <- suppressMessages(predict(fit, newdata = fit$data))$est
    expect_lte(max(abs(on_newdata - ref)), 1e-12)
    expect_lte(max(abs(on_newdata - eta)), 1e-12)
    expect_message(
      predict(fit, newdata = fit$data),
      "phylo_latent_slope", fixed = TRUE
    )
  }
})

test_that("#1138: phylo_latent_slope is re-added with rank d = 2 and right array layout", {
  skip_on_cran()
  skip_if_not_installed("TMB")

  fx <- .phylo_latent_slope_1138_fixture()
  dat <- fx$data
  tree <- fx$tree
  fit <- .phylo_latent_slope_1138_fit(
    value ~ 0 + trait + phylo_latent(1 + x | species, d = 2, tree = tree),
    dat
  )
  expect_identical(as.integer(fit$tmb_data$use_phylo_latent_slope), 1L)
  expect_identical(as.integer(fit$tmb_data$d_phy_slope), 2L)

  expect_null(.phylo_latent_slope_1138_dropped(fit, fit$data))
  expect_no_warning(suppressMessages(predict(fit, newdata = fit$data)))
  ref <- suppressMessages(predict(fit))$est
  on_newdata <- suppressMessages(predict(fit, newdata = fit$data))$est
  expect_lte(max(abs(on_newdata - ref)), 1e-12)

  ## Swapping the factor and design-column axes of g_phy_slope must fail
  ## decisively, confirming the 3D reshape order matches src/gllvmTMB.cpp.
  n_aug <- as.integer(fit$tmb_data$n_aug_phy)
  par <- fit$tmb_obj$env$last.par.best
  g_swapped <- aperm(
    array(par[names(par) == "g_phy_slope"], dim = c(n_aug, 2L, 2L)),
    c(1L, 3L, 2L)
  )
  lam <- array(as.numeric(fit$report$Lambda_phy_slope),
               dim = c(fit$n_traits, 2L, 2L))
  node_train <- as.integer(fit$tmb_data$species_aug_id) + 1L
  tr <- as.integer(fit$data$trait)
  Z <- cbind(1, as.numeric(fit$data$x))
  wrong <- numeric(nrow(fit$data))
  for (k in 1:2) {
    u <- numeric(nrow(fit$data))
    for (f in 1:2) {
      u <- u + lam[tr, f, k] * g_swapped[node_train, f, k]
    }
    wrong <- wrong + Z[, k] * u
  }
  fixed_only <- suppressMessages(predict(fit, newdata = fit$data, re_form = ~0))$est
  expect_gt(max(abs(fixed_only + wrong - ref)), 1e-3)
})

test_that("#1138: phylo_latent_slope follows row order, covariate values, and unseen species", {
  skip_on_cran()
  skip_if_not_installed("TMB")

  fx <- .phylo_latent_slope_1138_fixture()
  dat <- fx$data
  tree <- fx$tree
  fit <- .phylo_latent_slope_1138_fit(
    value ~ 0 + trait + phylo_latent(1 + x | species, d = 1, tree = tree),
    dat
  )
  ref <- suppressMessages(predict(fit))$est

  ## Scrambled subset and single-row prediction match training rows exactly.
  rows <- c(123L, 5L, 67L, 19L, 140L, 12L, 88L, 41L, 99L, 3L, 54L)
  sub <- suppressMessages(predict(fit, newdata = fit$data[rows, ]))$est
  expect_lte(max(abs(sub - ref[rows])), 1e-12)
  one <- suppressMessages(predict(fit, newdata = fit$data[rows[1L], ]))$est
  expect_lte(abs(one - ref[rows[1L]]), 1e-12)

  ## Separate intercept (x = 0) and slope (x = 1) contributions match template.
  n_aug <- as.integer(fit$tmb_data$n_aug_phy)
  par <- fit$tmb_obj$env$last.par.best
  g <- array(par[names(par) == "g_phy_slope"], dim = c(n_aug, 1L, 2L))
  lam <- array(as.numeric(fit$report$Lambda_phy_slope),
               dim = c(fit$n_traits, 1L, 2L))
  node_train <- as.integer(fit$tmb_data$species_aug_id) + 1L
  tr <- as.integer(fit$data$trait)
  eff_int <- lam[tr, 1L, 1L] * g[node_train, 1L, 1L]
  eff_slp <- lam[tr, 1L, 2L] * g[node_train, 1L, 2L]
  fixed_only <- suppressMessages(predict(fit, newdata = fit$data, re_form = ~0))$est

  at0 <- fit$data
  at0$x <- 0
  at1 <- fit$data
  at1$x <- 1
  expect_lte(
    max(abs(suppressMessages(predict(fit, newdata = at0))$est - (fixed_only + eff_int))),
    1e-12
  )
  expect_lte(
    max(abs(suppressMessages(predict(fit, newdata = at1))$est - (fixed_only + (eff_int + eff_slp)))),
    1e-12
  )
  expect_gt(max(abs(eff_slp)), 1e-2)

  ## A row with NA covariate gets NA on that row without corrupting others.
  na_x <- fit$data[rows, ]
  na_x$x[3L] <- NA_real_
  est_na <- suppressMessages(predict(fit, newdata = na_x))$est
  expect_true(is.na(est_na[3L]))
  expect_lte(max(abs(est_na[-3L] - ref[rows][-3L])), 1e-12)

  ## Unseen species level (both novel label and unobserved tip "sp5") gets
  ## zero contribution while seen rows stay exact and no warning fires.
  for (new_level in c("sp_unseen", "sp5")) {
    nd <- fit$data[rows, ]
    nd$species <- as.character(nd$species)
    nd$species[2L] <- new_level
    expect_null(.phylo_latent_slope_1138_dropped(fit, nd), info = new_level)
    with_unseen <- suppressMessages(predict(fit, newdata = nd))$est
    fixed_nd <- predict(fit, newdata = nd, re_form = ~0)$est
    expect_lte(abs(with_unseen[2L] - fixed_nd[2L]), 1e-12)
    expect_lte(max(abs(with_unseen[-2L] - ref[rows][-2L])), 1e-12)
  }

  ## All-unseen newdata with all required columns present gets zero
  ## contribution and does not fire gllvmTMB_predict_newdata_re_dropped.
  all_unseen <- fit$data[rows, ]
  all_unseen$species <- "sp_unseen"
  expect_null(.phylo_latent_slope_1138_dropped(fit, all_unseen))
  expect_no_warning(suppressMessages(predict(fit, newdata = all_unseen)))
  expect_lte(
    max(abs(
      suppressMessages(predict(fit, newdata = all_unseen))$est -
        predict(fit, newdata = all_unseen, re_form = ~0)$est
    )),
    1e-12
  )
})

test_that("#1138: phylo_latent_slope falls back with warning when columns are missing", {
  skip_on_cran()
  skip_if_not_installed("TMB")

  fx <- .phylo_latent_slope_1138_fixture()
  dat <- fx$data
  tree <- fx$tree
  fit <- .phylo_latent_slope_1138_fit(
    value ~ 0 + trait + phylo_latent(1 + x | species, d = 1, tree = tree),
    dat
  )
  fixed_only <- suppressMessages(predict(fit, newdata = fit$data, re_form = ~0))$est

  ## Missing covariate column: warns and falls back to fixed-effects-only.
  no_x <- fit$data[, setdiff(names(fit$data), "x"), drop = FALSE]
  dropped_x <- .phylo_latent_slope_1138_dropped(fit, no_x)
  expect_s3_class(dropped_x, "gllvmTMB_predict_newdata_re_dropped")
  expect_match(conditionMessage(dropped_x), "phylo_latent_slope", fixed = TRUE)
  expect_lte(
    max(abs(suppressWarnings(suppressMessages(predict(fit, newdata = no_x)))$est - fixed_only)),
    1e-12
  )

  ## Missing species grouping column: warns and falls back to fixed-effects-only.
  no_sp <- fit$data[, setdiff(names(fit$data), "species"), drop = FALSE]
  dropped_sp <- .phylo_latent_slope_1138_dropped(fit, no_sp)
  expect_s3_class(dropped_sp, "gllvmTMB_predict_newdata_re_dropped")
  expect_match(conditionMessage(dropped_sp), "phylo_latent_slope", fixed = TRUE)
  expect_lte(
    max(abs(suppressWarnings(suppressMessages(predict(fit, newdata = no_sp)))$est - fixed_only)),
    1e-12
  )
})
