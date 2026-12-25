## #1138: `predict(newdata = )` re-adds the slope-only response-column
## phylogenetic / coefficient tier (`use_phylo_column_slope == 1L`).
##
## Conventions pinned here (src/gllvmTMB.cpp):
##   b_phy_aug_physical is n_aug_phy_slope x n_lhs_cols x n_blocks
##   contrib_aug = sum_k sum_j b_phy_aug_physical(phylo_slope_aug_id(o), j, k) *
##     Z_phy_aug(o, j, k)
##   eta(o) += contrib_aug
## When `standardize_column_coef == 1L`, `b_phy_aug` holds standardized U and
## `report$b_phy_aug_physical` holds B = U L'; otherwise `b_phy_aug` already
## holds physical B. Co-active flags (`use_phylo_slope`,
## `use_phylo_slope_correlated`, `use_phylo_dep_slope`, and
## `use_column_coef_estimated_rho` when `rho = NULL`) are accounted for so no
## `gllvmTMB_predict_newdata_re_dropped` warning fires when all required
## columns are present.

## A ladder tree built by hand (no ape needed): tip i hangs off internal node
## i, the last two tips share the deepest node, every tip is at height 1.
.phylo_col_1138_tree <- function(n_tips) {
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
      tip.label = paste0("t", seq_len(n_tips)),
      Nnode = n_node
    ),
    class = "phylo"
  )
}

## Deterministic fixture with six observed response columns out of eight tree
## tips (not in tip order), eighteen units, and strong per-column slopes on
## both `lat` and `temp`.
.phylo_col_1138_fixture <- function() {
  n_tips <- 8L
  observed <- c("t5", "t2", "t8", "t4", "t1", "t6")
  n_unit <- 18L
  dat <- expand.grid(
    unit = factor(paste0("u", seq_len(n_unit))),
    trait = factor(observed, levels = observed),
    KEEP.OUT.ATTRS = FALSE
  )
  dat$species <- factor(rep(c("sp1", "sp2", "sp3"), length.out = nrow(dat)))
  i <- seq_len(nrow(dat))
  tr <- as.integer(dat$trait)
  dat$lat <- sin(0.7 * i) + 0.4 * cos(1.9 * i)
  dat$temp <- cos(0.5 * i) - 0.3 * sin(2.1 * i)
  dat$value <- c(0.5, -0.3, 0.2, 0.8, -0.6, 0.1)[tr] +
    (0.8 * sin(1.3 * tr)) * dat$lat +
    (0.6 * cos(1.1 * tr)) * dat$temp +
    0.2 * sin(11.3 * i) + 0.15 * cos(3.7 * i)

  A <- exp(-abs(outer(seq_along(observed), seq_along(observed), "-")) / 2.3)
  dimnames(A) <- list(observed, observed)
  list(
    data = dat,
    A = A,
    tree = .phylo_col_1138_tree(n_tips),
    traits = observed
  )
}

.phylo_col_1138_fit <- function(formula, data, cluster = "species",
                                weights = NULL) {
  suppressMessages(suppressWarnings(gllvmTMB::gllvmTMB(
    formula,
    data = data,
    trait = "trait",
    unit = "unit",
    cluster = cluster,
    weights = weights,
    family = stats::gaussian(),
    control = gllvmTMB::gllvmTMBcontrol(se = FALSE, n_init = 1L),
    silent = TRUE
  )))
}

.phylo_col_1138_dropped <- function(fit, newdata) {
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

test_that("#1138: phylo_column_slope matches training predict() to 1e-12 with no dropped warning", {
  fx <- .phylo_col_1138_fixture()
  dat <- fx$data
  A <- fx$A
  tree <- fx$tree

  cases <- list(
    "phylo_indep, vcv" = list(
      formula = value ~ 0 + trait + phylo_indep(0 + lat + temp | trait, vcv = A),
      cluster = "species",
      weights = NULL,
      est_rho = 0L,
      std = 1L
    ),
    "phylo_dep, vcv" = list(
      formula = value ~ 0 + trait + phylo_dep(0 + lat + temp | trait, vcv = A),
      cluster = "species",
      weights = NULL,
      est_rho = 0L,
      std = 1L
    ),
    "phylo_indep, tree" = list(
      formula = value ~ 0 + trait + phylo_indep(0 + lat | trait, tree = tree),
      cluster = "species",
      weights = NULL,
      est_rho = 0L,
      std = 1L
    ),
    "phylo_coef, estimated rho" = list(
      formula = value ~ 1 + phylo_coef(1 + lat | trait, vcv = A, rho = NULL),
      cluster = NULL,
      weights = NULL,
      est_rho = 1L,
      std = 1L
    ),
    "phylo_indep, centered (weighted)" = list(
      formula = value ~ 0 + trait + phylo_indep(0 + lat + temp | trait, vcv = A),
      cluster = "species",
      weights = rep(c(0.9, 1.1), length.out = nrow(dat)),
      est_rho = 0L,
      std = 0L
    )
  )

  for (label in names(cases)) {
    cs <- cases[[label]]
    fit <- .phylo_col_1138_fit(
      cs$formula, dat, cluster = cs$cluster, weights = cs$weights
    )
    expect_identical(
      as.integer(fit$tmb_data$use_phylo_column_slope), 1L, info = label
    )
    expect_identical(
      as.integer(fit$tmb_data$use_phylo_slope_correlated), 1L, info = label
    )
    expect_identical(
      as.integer(fit$tmb_data$use_phylo_dep_slope), 1L, info = label
    )
    expect_identical(
      as.integer(fit$tmb_data$use_column_coef_estimated_rho), cs$est_rho,
      info = label
    )
    expect_identical(
      as.integer(fit$tmb_data$standardize_column_coef), cs$std, info = label
    )

    ## Ensure the random-effect block is active and non-trivial.
    b_phys <- if (cs$std == 1L) {
      fit$report$b_phy_aug_physical
    } else {
      par <- fit$tmb_obj$env$last.par.best
      par[names(par) == "b_phy_aug"]
    }
    expect_gt(max(abs(b_phys)), 1e-3, label = label)

    pred_train <- predict(fit)$est
    dropped <- .phylo_col_1138_dropped(fit, fit$data)
    expect_null(dropped, info = label)

    on_newdata <- suppressMessages(predict(fit, newdata = fit$data))$est
    expect_lte(max(abs(on_newdata - pred_train)), 1e-12, label = label)

    expect_message(
      predict(fit, newdata = fit$data),
      "phylo_column_slope",
      fixed = TRUE
    )
    expect_no_warning(suppressMessages(predict(fit, newdata = fit$data)))

    ## Scrambled subset must preserve exact row-wise identity.
    rows <- c(95L, 7L, 52L, 19L, 84L, 3L, 63L, 41L, 108L, 28L)
    on_sub <- suppressMessages(predict(fit, newdata = fit$data[rows, ]))$est
    expect_lte(max(abs(on_sub - pred_train[rows])), 1e-12, label = label)
  }
})

test_that("#1138: unseen grouping levels get 0 contribution and missing columns warn", {
  fx <- .phylo_col_1138_fixture()
  dat <- fx$data
  A <- fx$A

  ## When the grouping column (`trait`) is not in fixed effects, an unseen
  ## level receives 0 contribution and other rows stay exact.
  fit_coef <- .phylo_col_1138_fit(
    value ~ 1 + phylo_coef(1 + lat | trait, vcv = A, rho = 0.5),
    dat,
    cluster = NULL
  )
  pred_coef <- predict(fit_coef)$est

  nd_unseen <- fit_coef$data
  nd_unseen$trait <- as.character(nd_unseen$trait)
  nd_unseen$trait[2L] <- "t_unseen"
  dropped_unseen <- .phylo_col_1138_dropped(fit_coef, nd_unseen)
  expect_null(dropped_unseen)
  with_unseen <- suppressMessages(predict(fit_coef, newdata = nd_unseen))$est
  fixed_unseen <- predict(fit_coef, newdata = nd_unseen, re_form = ~0)$est
  expect_lte(abs(with_unseen[2L] - fixed_unseen[2L]), 1e-12)
  expect_lte(max(abs(with_unseen[-2L] - pred_coef[-2L])), 1e-12)

  ## An all-unseen newdata frame still gets fixed-effects predictions with no
  ## dropped-tier warning because all required columns are present.
  nd_all_unseen <- fit_coef$data[1:3, , drop = FALSE]
  nd_all_unseen$trait <- "t_unseen"
  expect_null(.phylo_col_1138_dropped(fit_coef, nd_all_unseen))
  expect_lte(
    max(abs(
      suppressMessages(predict(fit_coef, newdata = nd_all_unseen))$est -
        predict(fit_coef, newdata = nd_all_unseen, re_form = ~0)$est
    )),
    1e-12
  )

  ## Missing grouping column falls back cleanly and names phylo_column_slope.
  no_trait <- fit_coef$data[, setdiff(names(fit_coef$data), "trait")]
  dropped_no_trait <- .phylo_col_1138_dropped(fit_coef, no_trait)
  expect_s3_class(dropped_no_trait, "gllvmTMB_predict_newdata_re_dropped")
  expect_match(conditionMessage(dropped_no_trait), "phylo_column_slope", fixed = TRUE)
  expect_lte(
    max(abs(
      suppressWarnings(suppressMessages(predict(fit_coef, newdata = no_trait)))$est -
        predict(fit_coef, newdata = no_trait, re_form = ~0)$est
    )),
    1e-12
  )

  ## Missing covariate column falls back cleanly and names phylo_column_slope.
  fit_indep <- .phylo_col_1138_fit(
    value ~ 0 + trait + phylo_indep(0 + lat + temp | trait, vcv = A),
    dat,
    cluster = "species"
  )
  no_lat <- fit_indep$data[, setdiff(names(fit_indep$data), "lat")]
  dropped_no_lat <- .phylo_col_1138_dropped(fit_indep, no_lat)
  expect_s3_class(dropped_no_lat, "gllvmTMB_predict_newdata_re_dropped")
  expect_match(conditionMessage(dropped_no_lat), "phylo_column_slope", fixed = TRUE)
  expect_lte(
    max(abs(
      suppressWarnings(suppressMessages(predict(fit_indep, newdata = no_lat)))$est -
        predict(fit_indep, newdata = no_lat, re_form = ~0)$est
    )),
    1e-12
  )

  ## Unseen cluster/species level on a response-column model does not disturb
  ## column-slope reconstruction; unseen fixed-effect trait still errors.
  nd_sp <- fit_indep$data
  nd_sp$species <- as.character(nd_sp$species)
  nd_sp$species[1L] <- "sp_unseen"
  expect_null(.phylo_col_1138_dropped(fit_indep, nd_sp))
  expect_lte(
    max(abs(
      suppressMessages(predict(fit_indep, newdata = nd_sp))$est -
        predict(fit_indep)$est
    )),
    1e-12
  )

  nd_bad_trait <- fit_indep$data
  nd_bad_trait$trait <- as.character(nd_bad_trait$trait)
  nd_bad_trait$trait[1L] <- "t_unseen"
  expect_error(
    predict(fit_indep, newdata = nd_bad_trait),
    class = "gllvmTMB_predict_unseen_level"
  )
})
