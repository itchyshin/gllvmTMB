## #1138: predict(newdata = ) re-adds the spatial response-column slope /
## coefficient tier (`spatial_column_slope`) of
## `spatial_slope(... | trait, mesh = ...)` and
## `spatial_coef(... | trait, mesh = ...)`.
##
## Acceptance follows the issue contract: on a fit carrying the tier,
## `predict(fit, newdata = fit$data)$est` matches `predict(fit)$est` (and
## `fit$report$eta`) to tolerance <= 1e-12 with zero
## `gllvmTMB_predict_newdata_re_dropped` warning. Unseen coordinates supplied
## via `mesh$xy_cols` are projected onto the fitted mesh and normalized by the
## exact SPDE projected variance `a(o)' Q_slope^{-1} a(o)`; missing required
## covariates or missing location metadata gracefully return `NULL` so the
## tier is named as omitted.

.spatial_col_1138_fixture <- function(seed = 11381L, n_unit = 18L,
                                      n_rep = 2L) {
  set.seed(seed)
  locations <- expand.grid(
    east_km = 0:2,
    north_km = 0:1,
    KEEP.OUT.ATTRS = FALSE
  )
  locations$trait <- paste0("t", seq_len(nrow(locations)))
  locations <- locations[c("trait", "east_km", "north_km")]
  mesh <- gllvmTMB::make_mesh(
    locations, c("east_km", "north_km"), cutoff = 0.15,
    id_col = "trait"
  )
  dat <- expand.grid(
    unit = factor(paste0("u", seq_len(n_unit))),
    trait = factor(locations$trait, levels = locations$trait),
    rep = seq_len(n_rep),
    KEEP.OUT.ATTRS = FALSE
  )
  dat$x <- sample(c(-2, -1, -0.5, 0, 0.5, 1, 2), nrow(dat), replace = TRUE)
  dat$z <- sample(c(-1, -0.5, 0, 0.5, 1), nrow(dat), replace = TRUE)
  loc_index <- match(as.character(dat$trait), locations$trait)
  b0 <- scale(locations$east_km - locations$north_km, scale = FALSE)[, 1L] * 0.35
  bx <- scale(locations$east_km, scale = FALSE)[, 1L] * 0.45
  bz <- scale(locations$north_km, scale = FALSE)[, 1L] * -0.40
  dat$value <- 0.25 + b0[loc_index] +
    dat$x * bx[loc_index] + dat$z * bz[loc_index] +
    stats::rnorm(nrow(dat), sd = 0.25)
  list(data = dat, locations = locations, mesh = mesh)
}

.spatial_col_1138_fit <- local({
  cache <- list()
  function(kind = c("dep", "indep", "coef")) {
    kind <- match.arg(kind)
    if (is.null(cache[[kind]])) {
      fx <- .spatial_col_1138_fixture()
      column_mesh <- fx$mesh
      form <- switch(kind,
        dep = value ~ 0 + trait + spatial_slope(x + z | trait, mesh = column_mesh),
        indep = value ~ 0 + trait + spatial_slope(x + z || trait, mesh = column_mesh),
        coef = value ~ 1 + spatial_coef(1 + x | trait, mesh = column_mesh)
      )
      fit <- suppressMessages(suppressWarnings(gllvmTMB::gllvmTMB(
        form,
        data = fx$data,
        trait = "trait",
        unit = "unit",
        family = stats::gaussian(),
        control = gllvmTMB::gllvmTMBcontrol(se = FALSE),
        silent = TRUE
      )))
      cache[[kind]] <<- list(fit = fit, fx = fx)
    }
    cache[[kind]]
  }
})

.spatial_col_1138_flag <- function(fit, name) {
  isTRUE(as.integer(fit$tmb_data[[name]]) == 1L)
}

## Independent oracle for the rescaled projected column coefficients at arbitrary
## coordinates `loc` (n x 2 matrix):
##   B(o, j) = (A(o, ) %*% omega_spde_aug[, j]) / sqrt(a(o)' Q_slope^{-1} a(o)).
.spatial_col_1138_oracle_fields <- function(fit, loc) {
  A <- fmesher::fm_basis(fit$mesh$mesh, loc = loc)
  par <- fit$tmb_obj$env$last.par.best
  n_mesh <- ncol(A)
  n_lhs <- as.integer(fit$tmb_data$n_lhs_cols_spde)
  om <- matrix(par[names(par) == "omega_spde_aug"], nrow = n_mesh, ncol = n_lhs)
  kappa_s <- as.numeric(fit$report$kappa_s)
  Q <- kappa_s^4 * as.matrix(fit$tmb_data$spde_M0) +
    2 * kappa_s^2 * as.matrix(fit$tmb_data$spde_M1) +
    as.matrix(fit$tmb_data$spde_M2)
  A_dense <- as.matrix(A)
  C_diag <- diag(A_dense %*% solve(Q, t(A_dense)))
  inv_sd <- ifelse(C_diag > 0, 1 / sqrt(C_diag), 0)
  as.matrix(A %*% om) * inv_sd
}

test_that("#1138: spatial_column_slope is re-added on newdata, exactly (dep and indep)", {
  skip_on_cran()
  skip_if_not_installed("TMB")
  skip_if_not_installed("fmesher")

  for (kind in c("dep", "indep")) {
    entry <- .spatial_col_1138_fit(kind)
    fit <- entry$fit

    expect_true(.spatial_col_1138_flag(fit, "use_spatial_column_slope"))
    expect_true(.spatial_col_1138_flag(fit, "use_spde_slope"))
    expect_true(.spatial_col_1138_flag(fit, "use_spde_dep_slope"))
    expect_false(.spatial_col_1138_flag(fit, "use_spde"))

    pred_train <- suppressMessages(predict(fit))
    expect_no_warning(
      on_newdata <- suppressMessages(predict(fit, newdata = fit$data))
    )
    expect_equal(on_newdata$est, pred_train$est, tolerance = 1e-12)
    expect_equal(max(abs(on_newdata$est - fit$report$eta)), 0, tolerance = 1e-12)

    ## Non-trivial random effect contribution so exact match cannot pass trivially.
    fixed_only <- suppressMessages(predict(fit, newdata = fit$data, re_form = ~0))
    expect_gt(max(abs(fit$report$eta - fixed_only$est)), 0.05)

    expect_message(
      predict(fit, newdata = fit$data),
      "spatial_column_slope", fixed = TRUE
    )
  }
})

test_that("#1138: spatial_column_slope matches on row subsets, single row, and spatial_coef", {
  skip_on_cran()
  skip_if_not_installed("TMB")
  skip_if_not_installed("fmesher")

  entry <- .spatial_col_1138_fit("dep")
  fit <- entry$fit
  df <- fit$data

  set.seed(11382L)
  rows <- sample(nrow(df), 35L)
  expect_no_warning(
    sub <- suppressMessages(predict(fit, newdata = df[rows, ]))
  )
  expect_equal(sub$est, fit$report$eta[rows], tolerance = 1e-12)

  expect_no_warning(
    one <- suppressMessages(predict(fit, newdata = df[rows[1L], ]))
  )
  expect_equal(one$est, fit$report$eta[rows[1L]], tolerance = 1e-12)

  last_trait <- df[df$trait == "t6", ]
  expect_no_warning(
    est_last <- suppressMessages(predict(fit, newdata = last_trait))$est
  )
  expect_equal(est_last, fit$report$eta[df$trait == "t6"], tolerance = 1e-12)

  ## spatial_coef(1 + x | trait) adds a synthetic (Intercept) basis column.
  coef_entry <- .spatial_col_1138_fit("coef")
  coef_fit <- coef_entry$fit
  expect_true(.spatial_col_1138_flag(coef_fit, "use_spatial_column_slope"))
  expect_true(isTRUE(coef_fit$use$response_column_coef))

  expect_no_warning(
    coef_nd <- suppressMessages(predict(coef_fit, newdata = coef_fit$data))
  )
  expect_equal(coef_nd$est, suppressMessages(predict(coef_fit))$est, tolerance = 1e-12)
  coef_fixed <- suppressMessages(
    predict(coef_fit, newdata = coef_fit$data, re_form = ~0)
  )
  expect_gt(max(abs(coef_nd$est - coef_fixed$est)), 0.05)

  ## At x = 0 the spatial column intercept remains active.
  at0 <- coef_fit$data
  at0$x <- 0
  expect_no_warning(est0 <- suppressMessages(predict(coef_fit, newdata = at0))$est)
  expect_gt(max(abs(est0 - coef_fixed$est)), 0.01)
})

test_that("#1138: spatial_column_slope follows covariate variation and NA covariates", {
  skip_on_cran()
  skip_if_not_installed("TMB")
  skip_if_not_installed("fmesher")

  entry <- .spatial_col_1138_fit("dep")
  fit <- entry$fit
  df <- fit$data
  locs <- entry$fx$locations
  ord <- match(levels(df$trait), locs$trait)
  B_col <- .spatial_col_1138_oracle_fields(
    fit, as.matrix(locs[ord, c("east_km", "north_km"), drop = FALSE])
  )
  ## Rescaling is genuinely non-unit, so omitting spatial_column_inv_sd would fail.
  expect_gt(max(abs(fit$report$spatial_column_variance_raw - 1)), 1e-3)

  fixed_only <- suppressMessages(predict(fit, newdata = df, re_form = ~0))$est
  t1 <- as.integer(df$trait)

  at00 <- transform(df, x = 0, z = 0)
  at10 <- transform(df, x = 1, z = 0)
  at01 <- transform(df, x = 0, z = 1)
  at_mix <- transform(df, x = 2.5, z = -1.5)

  expect_equal(
    suppressMessages(predict(fit, newdata = at00))$est,
    fixed_only, tolerance = 1e-12
  )
  expect_equal(
    suppressMessages(predict(fit, newdata = at10))$est,
    fixed_only + B_col[t1, 1L], tolerance = 1e-12
  )
  expect_equal(
    suppressMessages(predict(fit, newdata = at01))$est,
    fixed_only + B_col[t1, 2L], tolerance = 1e-12
  )
  expect_equal(
    suppressMessages(predict(fit, newdata = at_mix))$est,
    fixed_only + 2.5 * B_col[t1, 1L] - 1.5 * B_col[t1, 2L],
    tolerance = 1e-12
  )

  ## A row with an NA slope covariate gets NA while remaining rows stay exact.
  na_x <- df
  na_x$x[3L] <- NA_real_
  expect_no_warning(
    est_na <- suppressMessages(predict(fit, newdata = na_x))$est
  )
  expect_true(is.na(est_na[3L]))
  expect_equal(est_na[-3L], fit$report$eta[-3L], tolerance = 1e-12)
})

test_that("#1138: spatial_column_slope projects unseen coordinates and warns outside hull", {
  skip_on_cran()
  skip_if_not_installed("TMB")
  skip_if_not_installed("fmesher")

  entry <- .spatial_col_1138_fit("dep")
  fit <- entry$fit
  df <- fit$data
  locs <- entry$fx$locations

  ## Supplying training coordinates reproduces predict(fit) exactly.
  idx <- match(as.character(df$trait), locs$trait)
  df_xy <- df
  df_xy$east_km <- locs$east_km[idx]
  df_xy$north_km <- locs$north_km[idx]
  expect_no_warning(
    est_train_xy <- suppressMessages(predict(fit, newdata = df_xy))$est
  )
  expect_equal(est_train_xy, fit$report$eta, tolerance = 1e-12)

  ## Unseen coordinates inside the mesh hull match the normalized SPDE oracle.
  unseen <- df[1:6, , drop = FALSE]
  unseen$x <- c(1, -1, 0.5, 2, -0.5, 1.5)
  unseen$z <- c(-0.5, 1, 1.5, -1, 0.5, 0.25)
  unseen$east_km <- c(0.35, 0.75, 1.25, 1.65, 0.5, 1.5)
  unseen$north_km <- c(0.25, 0.65, 0.4, 0.8, 0.5, 0.5)
  loc_unseen <- as.matrix(unseen[, c("east_km", "north_km"), drop = FALSE])
  B_unseen <- .spatial_col_1138_oracle_fields(fit, loc_unseen)
  fixed_unseen <- suppressMessages(
    predict(fit, newdata = unseen, re_form = ~0)
  )$est
  expected_unseen <- fixed_unseen +
    B_unseen[, 1L] * unseen$x + B_unseen[, 2L] * unseen$z

  expect_no_warning(
    est_unseen <- suppressMessages(predict(fit, newdata = unseen))$est
  )
  expect_equal(est_unseen, expected_unseen, tolerance = 1e-12)

  ## Unseen coordinates differ from the training trait projection at the same rows.
  no_xy_same_cov <- unseen[, setdiff(names(unseen), c("east_km", "north_km")), drop = FALSE]
  est_trait_lookup <- suppressMessages(predict(fit, newdata = no_xy_same_cov))$est
  expect_gt(max(abs(est_unseen - est_trait_lookup)), 1e-4)

  ## On spatial_coef(1 + x | trait) with value ~ 1 fixed effects, unseen
  ## coordinates work even when `trait` is omitted from newdata.
  coef_fit <- .spatial_col_1138_fit("coef")$fit
  coef_unseen <- data.frame(
    x = c(0, 1, -1),
    east_km = c(0.4, 1.1, 1.7),
    north_km = c(0.3, 0.7, 0.2)
  )
  B_coef_unseen <- .spatial_col_1138_oracle_fields(
    coef_fit, as.matrix(coef_unseen[, c("east_km", "north_km"), drop = FALSE])
  )
  coef_fixed_u <- suppressMessages(
    predict(coef_fit, newdata = coef_unseen, re_form = ~0)
  )$est
  expect_no_warning(
    est_coef_unseen <- suppressMessages(
      predict(coef_fit, newdata = coef_unseen)
    )$est
  )
  expect_equal(
    est_coef_unseen,
    coef_fixed_u + B_coef_unseen[, 1L] + B_coef_unseen[, 2L] * coef_unseen$x,
    tolerance = 1e-12
  )

  ## Outside the mesh hull the projected field is 0 and warns honestly.
  far <- unseen
  far$east_km <- far$east_km + 500
  far$north_km <- far$north_km + 500
  expect_warning(
    est_far <- suppressMessages(predict(fit, newdata = far))$est,
    class = "gllvmTMB_predict_newdata_outside_mesh"
  )
  expect_true(all(is.finite(est_far)))
  expect_equal(est_far, fixed_unseen, tolerance = 1e-12)
})

test_that("#1138: spatial_column_slope warns as omitted when required columns are missing", {
  skip_on_cran()
  skip_if_not_installed("TMB")
  skip_if_not_installed("fmesher")

  entry <- .spatial_col_1138_fit("dep")
  fit <- entry$fit
  df <- fit$data
  fixed_only <- suppressMessages(predict(fit, newdata = df, re_form = ~0))$est

  ## Missing one of the required slope covariates -> graceful NULL + dropped warning.
  no_z <- df[, setdiff(names(df), "z"), drop = FALSE]
  expect_warning(
    est_no_z <- suppressMessages(predict(fit, newdata = no_z))$est,
    class = "gllvmTMB_predict_newdata_re_dropped"
  )
  expect_equal(est_no_z, fixed_only, tolerance = 1e-12)

  ## Partial coordinates (only one of east_km / north_km) -> graceful NULL + dropped warning.
  partial_xy <- df[1:6, , drop = FALSE]
  partial_xy$east_km <- 0.5
  expect_warning(
    est_partial_xy <- suppressMessages(predict(fit, newdata = partial_xy))$est,
    class = "gllvmTMB_predict_newdata_re_dropped"
  )
  expect_equal(est_partial_xy, fixed_only[1:6], tolerance = 1e-12)

  ## Non-finite coordinate -> graceful NULL + dropped warning.
  na_xy <- df[1:6, , drop = FALSE]
  na_xy$east_km <- c(NA_real_, rep(0.5, 5L))
  na_xy$north_km <- rep(0.5, 6L)
  expect_warning(
    est_na_xy <- suppressMessages(predict(fit, newdata = na_xy))$est,
    class = "gllvmTMB_predict_newdata_re_dropped"
  )
  expect_equal(est_na_xy, fixed_only[1:6], tolerance = 1e-12)

  ## On spatial_coef(1 + x | trait): missing covariate or missing both trait and coordinates.
  coef_fit <- .spatial_col_1138_fit("coef")$fit
  coef_fixed <- suppressMessages(
    predict(coef_fit, newdata = coef_fit$data, re_form = ~0)
  )$est

  coef_no_x <- coef_fit$data[, setdiff(names(coef_fit$data), "x"), drop = FALSE]
  expect_warning(
    est_coef_no_x <- suppressMessages(predict(coef_fit, newdata = coef_no_x))$est,
    class = "gllvmTMB_predict_newdata_re_dropped"
  )
  expect_equal(est_coef_no_x, coef_fixed, tolerance = 1e-12)

  coef_no_loc <- data.frame(
    unit = factor("u1", levels = levels(coef_fit$data$unit)),
    x = 0.5
  )
  coef_fixed_1 <- suppressMessages(
    predict(coef_fit, newdata = coef_no_loc, re_form = ~0)
  )$est
  expect_warning(
    est_coef_no_loc <- suppressMessages(predict(coef_fit, newdata = coef_no_loc))$est,
    class = "gllvmTMB_predict_newdata_re_dropped"
  )
  expect_equal(est_coef_no_loc, coef_fixed_1, tolerance = 1e-12)
})
