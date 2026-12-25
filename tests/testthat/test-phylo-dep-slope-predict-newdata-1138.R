## #1138: `predict(newdata = )` re-adds the augmented phylogenetic / pedigree
## random-regression tiers (`phylo_slope_correlated` and `phylo_dep_slope`,
## covering `phylo_dep(1 + x | species)`, `phylo_dep(1 + x1 + x2 | species)`,
## `phylo_indep(1 + x | species)`, and legacy `phylo_unique(1 + x | species)`).
##
## Conventions pinned here (src/gllvmTMB.cpp, R/fit-multi.R):
##   PARAMETER_ARRAY(b_phy_aug)   -- n_aug_phy x n_lhs_cols x 1
##   use_phylo_dep_slope == 1:
##     n_lhs_cols = (1 + s) * n_traits, interleaved per trait
##     (alpha_t0, beta1_t0, ..., betas_t0, alpha_t1, ...)
##   use_phylo_dep_slope == 0:
##     n_lhs_cols = 2, (alpha, beta) shared across traits
##   eta(o) += sum_j b_phy_aug(species_aug_id(o), j, 0) * Z_phy_aug(o, j, 0)

.phylo_dep_1138_tree <- function(n_tips) {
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

.phylo_dep_1138_vcv <- function(n_tips) {
  n_node <- n_tips - 1L
  depth <- (seq_len(n_node) - 1) / n_node
  C <- outer(seq_len(n_tips), seq_len(n_tips), function(i, j) {
    depth[pmin(i, j, n_node)]
  })
  diag(C) <- 1
  dimnames(C) <- list(paste0("sp", seq_len(n_tips)), paste0("sp", seq_len(n_tips)))
  C
}

## Seven observed species out of nine tips (non-tip order, two unobserved tips
## sp5 and sp8), so species_aug_id is non-identity on the tree route.
.phylo_dep_1138_fixture <- function(n_traits = 3L) {
  n_tips <- 9L
  observed <- c("sp6", "sp2", "sp9", "sp4", "sp1", "sp7", "sp3")
  traits <- paste0("t", seq_len(n_traits))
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
  dat$x <- sin(0.9 * i) + 0.5 * cos(2.3 * i)
  dat$x2 <- cos(0.7 * i) - 0.4 * sin(1.9 * i)
  int_eff <- 0.5 * cos(1.3 * sp + 0.8 * tr)
  slope_eff <- sin(1.7 * sp - 0.6 * tr)
  slope2_eff <- 0.4 * cos(1.1 * sp + 1.5 * tr)
  dat$value <- seq(0.4, -0.2, length.out = n_traits)[tr] +
    int_eff + slope_eff * dat$x + slope2_eff * dat$x2 +
    0.2 * sin(12.9898 * i) + 0.15 * cos(4.1 * i)
  list(
    data = dat,
    tree = .phylo_dep_1138_tree(n_tips),
    vcv = .phylo_dep_1138_vcv(n_tips)
  )
}

.phylo_dep_1138_fit <- function(formula, data) {
  suppressMessages(suppressWarnings(gllvmTMB::gllvmTMB(
    formula,
    data = data, trait = "trait", unit = "site", cluster = "species",
    family = gaussian(),
    control = gllvmTMB::gllvmTMBcontrol(se = FALSE, n_init = 1L),
    silent = TRUE
  )))
}

.phylo_dep_1138_dropped <- function(fit, newdata) {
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

test_that("#1138: phylo_dep and phylo_indep slopes match predict(fit) on newdata", {
  skip_on_cran()
  skip_if_not_installed("TMB")

  fx <- .phylo_dep_1138_fixture(n_traits = 3L)
  dat <- fx$data
  tree <- fx$tree
  vcv <- fx$vcv

  formulas <- list(
    "phylo_dep, tree" =
      value ~ 0 + trait + phylo_dep(1 + x | species, tree = tree),
    "phylo_dep, vcv" =
      value ~ 0 + trait + phylo_dep(1 + x | species, vcv = vcv),
    "phylo_indep, tree" =
      value ~ 0 + trait + phylo_indep(1 + x | species, tree = tree)
  )

  for (label in names(formulas)) {
    fit <- .phylo_dep_1138_fit(formulas[[label]], dat)
    expect_identical(as.integer(fit$tmb_data$use_phylo_slope), 1L, info = label)
    expect_identical(
      as.integer(fit$tmb_data$use_phylo_slope_correlated), 1L,
      info = label
    )
    expect_identical(as.integer(fit$tmb_data$use_phylo_dep_slope), 1L, info = label)

    ref <- suppressMessages(predict(fit))$est
    fixed_only <- suppressMessages(predict(fit, newdata = fit$data, re_form = ~0))$est
    expect_gt(max(abs(ref - fixed_only)), 0.05, label = label)

    expect_null(.phylo_dep_1138_dropped(fit, fit$data))
    expect_no_warning(suppressMessages(predict(fit, newdata = fit$data)))
    on_newdata <- suppressMessages(predict(fit, newdata = fit$data))$est
    expect_equal(on_newdata, ref, tolerance = 1e-12, info = label)
    expect_equal(on_newdata, as.numeric(fit$report$eta), tolerance = 1e-12, info = label)

    expect_message(
      predict(fit, newdata = fit$data),
      "phylo_dep_slope", fixed = TRUE
    )
  }
})

test_that("#1138: multi-slope phylo_dep (s = 2) matches predict(fit) on newdata", {
  skip_on_cran()
  skip_if_not_installed("TMB")

  fx <- .phylo_dep_1138_fixture(n_traits = 2L)
  dat <- fx$data
  tree <- fx$tree
  fit <- .phylo_dep_1138_fit(
    value ~ 0 + trait + phylo_dep(1 + x + x2 | species, tree = tree),
    dat
  )
  expect_identical(as.integer(fit$tmb_data$use_phylo_dep_slope), 1L)
  expect_identical(as.integer(fit$tmb_data$n_lhs_cols), 6L)

  ref <- suppressMessages(predict(fit))$est
  expect_null(.phylo_dep_1138_dropped(fit, fit$data))
  on_newdata <- suppressMessages(predict(fit, newdata = fit$data))$est
  expect_equal(on_newdata, ref, tolerance = 1e-12)

  ## Dropping the second slope covariate must warn and fall back to fixed effects.
  no_x2 <- fit$data[, setdiff(names(fit$data), "x2"), drop = FALSE]
  dropped <- .phylo_dep_1138_dropped(fit, no_x2)
  expect_s3_class(dropped, "gllvmTMB_predict_newdata_re_dropped")
  expect_match(conditionMessage(dropped), "phylo_dep_slope", fixed = TRUE)
  expect_equal(
    suppressWarnings(suppressMessages(predict(fit, newdata = no_x2)))$est,
    suppressMessages(predict(fit, newdata = no_x2, re_form = ~0))$est,
    tolerance = 1e-12
  )
})

test_that("#1138: legacy closed-form phylo_unique(1 + x | species) matches predict(fit)", {
  skip_on_cran()
  skip_if_not_installed("TMB")

  fx <- .phylo_dep_1138_fixture(n_traits = 3L)
  dat <- fx$data
  tree <- fx$tree
  fit <- .phylo_dep_1138_fit(
    value ~ 0 + trait + phylo_unique(1 + x | species, tree = tree),
    dat
  )
  expect_identical(as.integer(fit$tmb_data$use_phylo_slope_correlated), 1L)
  expect_identical(as.integer(fit$tmb_data$use_phylo_dep_slope), 0L)
  expect_identical(as.integer(fit$tmb_data$n_lhs_cols), 2L)

  ref <- suppressMessages(predict(fit))$est
  fixed_only <- suppressMessages(predict(fit, newdata = fit$data, re_form = ~0))$est
  expect_gt(max(abs(ref - fixed_only)), 0.05)

  expect_null(.phylo_dep_1138_dropped(fit, fit$data))
  on_newdata <- suppressMessages(predict(fit, newdata = fit$data))$est
  expect_equal(on_newdata, ref, tolerance = 1e-12)
})

test_that("#1138: phylo_dep_slope respects row order, interleaved layout, and unseen species", {
  skip_on_cran()
  skip_if_not_installed("TMB")

  fx <- .phylo_dep_1138_fixture(n_traits = 3L)
  dat <- fx$data
  tree <- fx$tree
  fit <- .phylo_dep_1138_fit(
    value ~ 0 + trait + phylo_dep(1 + x | species, tree = tree),
    dat
  )
  ref <- suppressMessages(predict(fit))$est
  fixed_only <- suppressMessages(predict(fit, newdata = fit$data, re_form = ~0))$est

  ## Scrambled subset must recover exact training predictions.
  rows <- c(71L, 3L, 44L, 18L, 80L, 9L, 57L, 26L, 62L, 35L, 1L, 84L, 50L)
  sub <- suppressMessages(predict(fit, newdata = fit$data[rows, ]))$est
  expect_equal(sub, ref[rows], tolerance = 1e-12)

  ## Verify interleaved layout: (alpha_t0, beta_t0, alpha_t1, beta_t1, ...).
  par <- fit$tmb_obj$env$last.par.best
  b_aug <- array(
    par[names(par) == "b_phy_aug"],
    dim = c(fit$tmb_data$n_aug_phy, fit$tmb_data$n_lhs_cols, 1L)
  )
  n_idx <- as.integer(fit$tmb_data$species_aug_id) + 1L
  t0 <- as.integer(fit$data$trait) - 1L
  b_int <- b_aug[cbind(n_idx, 2L * t0 + 1L, 1L)]
  b_slp <- b_aug[cbind(n_idx, 2L * t0 + 2L, 1L)]
  at0 <- fit$data
  at0$x <- 0
  at1 <- fit$data
  at1$x <- 1
  expect_equal(
    suppressMessages(predict(fit, newdata = at0))$est,
    fixed_only + b_int,
    tolerance = 1e-12
  )
  expect_equal(
    suppressMessages(predict(fit, newdata = at1))$est,
    fixed_only + b_int + b_slp,
    tolerance = 1e-12
  )

  ## Unseen species levels (both unknown and unobserved tree tip sp5) get 0.
  for (new_level in c("sp_unseen", "sp5")) {
    nd <- fit$data[rows, ]
    nd$species <- as.character(nd$species)
    nd$species[2L] <- new_level
    est <- suppressMessages(predict(fit, newdata = nd))$est
    fix <- suppressMessages(predict(fit, newdata = nd, re_form = ~0))$est
    expect_null(.phylo_dep_1138_dropped(fit, nd))
    expect_equal(est[2L], fix[2L], tolerance = 1e-12, info = new_level)
    expect_equal(est[-2L], ref[rows][-2L], tolerance = 1e-12, info = new_level)
  }

  ## All-unseen newdata with required columns present still gets 0 cleanly.
  nd_all_unseen <- fit$data[rows[1:3], ]
  nd_all_unseen$species <- "sp_unseen"
  expect_null(.phylo_dep_1138_dropped(fit, nd_all_unseen))
  expect_equal(
    suppressMessages(predict(fit, newdata = nd_all_unseen))$est,
    suppressMessages(predict(fit, newdata = nd_all_unseen, re_form = ~0))$est,
    tolerance = 1e-12
  )

  ## NA covariate produces NA only on that row.
  na_x <- fit$data[rows, ]
  na_x$x[4L] <- NA
  est_na <- suppressMessages(predict(fit, newdata = na_x))$est
  expect_true(is.na(est_na[4L]))
  expect_equal(est_na[-4L], ref[rows][-4L], tolerance = 1e-12)
})

test_that("#1138: phylo_dep_slope warns and falls back when required columns are missing", {
  skip_on_cran()
  skip_if_not_installed("TMB")

  fx <- .phylo_dep_1138_fixture(n_traits = 3L)
  fit <- .phylo_dep_1138_fit(
    value ~ 0 + trait + phylo_dep(1 + x | species, tree = fx$tree),
    fx$data
  )

  for (drop_col in c("x", "species")) {
    nd_drop <- fit$data[, setdiff(names(fit$data), drop_col), drop = FALSE]
    dropped <- .phylo_dep_1138_dropped(fit, nd_drop)
    expect_s3_class(dropped, "gllvmTMB_predict_newdata_re_dropped")
    expect_match(conditionMessage(dropped), "phylo_dep_slope", fixed = TRUE)
    expect_match(conditionMessage(dropped), "phylo_slope_correlated", fixed = TRUE)
    expect_equal(
      suppressWarnings(suppressMessages(predict(fit, newdata = nd_drop)))$est,
      suppressMessages(predict(fit, newdata = nd_drop, re_form = ~0))$est,
      tolerance = 1e-12,
      info = drop_col
    )
  }
})
