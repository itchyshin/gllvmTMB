# Synthetic plotting contracts: no model fitting, compilation or MCMC.
.plot_guard_spatial_fit <- function(kappa = 2) {
  structure(
    list(
      use = list(spde = TRUE),
      family = list(delta = FALSE),
      report = list(kappa = kappa),
      mesh = list(xy_cols = c("east", "north"))
    ),
    class = "gllvmTMB_multi"
  )
}

.plot_guard_eye_rows <- function() {
  data.frame(
    trait = c("body", "wing", "body", "wing"),
    axis = c("LV1", "LV1", "LV2", "LV2"),
    estimate = c(0.4, -0.8, 0, 0.2),
    se = c(0.1, 0.1, NA_real_, 0.05),
    lower = c(0.2, -1, NA_real_, 0.1),
    upper = c(0.6, -0.6, NA_real_, 0.3),
    pinned = c(FALSE, FALSE, TRUE, FALSE),
    loading_scale = "raw",
    stringsAsFactors = FALSE
  )
}

.plot_guard_rotated_rows <- function() {
  loading <- c(0.7, -0.1, 0.2, -0.9)
  data.frame(
    level = "unit",
    trait = rep(c("body", "wing"), 2),
    axis = rep(c("LV1", "LV2"), each = 2),
    loading = loading,
    abs_loading = abs(loading),
    axis_share = rep(c(0.6, 0.4), each = 2),
    rotation = "varimax",
    order_axes = TRUE,
    sign_anchor = "auto",
    anchor_trait = rep(c("body", "wing"), each = 2),
    loading_scale = "standardized",
    stringsAsFactors = FALSE
  )
}

# Check both the diagnostic and the actionable continuation. cli renders
# the ">" bullet differently across terminals, so assert its text.
.expect_plot_guard <- function(expr, diagnostic, guidance) {
  error <- tryCatch(force(expr), error = identity)
  expect_true(inherits(error, "error"))
  if (!inherits(error, "error")) {
    return(invisible(NULL))
  }
  message <- gsub("[[:space:]]+", " ", conditionMessage(error))
  expect_match(message, diagnostic)
  expect_match(message, guidance)
  invisible(error)
}

test_that("isotropic geometry retains its fitted range and axes", {
  fit <- .plot_guard_spatial_fit()
  dat <- gllvmTMB::plot_anisotropy(fit, return_data = TRUE)
  expect_s3_class(dat, "data.frame")
  expect_equal(nrow(dat), 361L)
  expect_equal(dat$x^2 + dat$y^2, rep(2, 361L), tolerance = 1e-12)
  expect_equal(dat$range, rep(sqrt(8) / 2, 361L))
  expect_equal(dat$theta[c(1L, 361L)], c(0, 2 * pi))
  expect_identical(unique(dat$axis_x), "east")
  expect_identical(unique(dat$axis_y), "north")
  expect_identical(unique(dat$model_assumption), "isotropic (H = I)")
  expect_false(any(dat$anisotropy_estimated))

  fit$report$H <- diag(2)
  expect_equal(gllvmTMB:::.gllvm_spatial_range_geometry(fit), dat)
  fit$report <- list(kappa_s = 2)
  expect_equal(gllvmTMB:::.gllvm_spatial_range_geometry(fit), dat)

  for (flag in c("spde", "spde_slope", "spde_latent_slope")) {
    fit$use <- stats::setNames(list(TRUE), flag)
    expect_equal(gllvmTMB::plot_anisotropy(fit, TRUE), dat)
  }
})

test_that("spatial geometry accepts environment-backed fit components", {
  fit <- .plot_guard_spatial_fit()
  fit$report$H <- diag(c(2, 0.5))
  expected <- gllvmTMB::plot_anisotropy(fit, TRUE)

  fit$report <- list2env(fit$report, parent = emptyenv())
  fit$use <- list2env(fit$use, parent = emptyenv())
  fit$family <- list2env(fit$family, parent = emptyenv())
  expect_equal(gllvmTMB:::.gllvm_spatial_kappa(fit), 2)
  expect_equal(gllvmTMB::plot_anisotropy(fit, TRUE), expected)

  fit$family$delta <- TRUE
  .expect_plot_guard(
    gllvmTMB::plot_anisotropy(fit, TRUE),
    "delta spatial models", "non-delta family"
  )
})

test_that("malformed optional mesh labels safely use Cartesian defaults", {
  fit <- .plot_guard_spatial_fit()
  for (mesh in list(
    NULL, 1, "mesh", list(), list(xy_cols = c("x", NA_character_)),
    list(xy_cols = c(" ", "north")), list(xy_cols = 1:2),
    list(xy_cols = matrix(c("east", "north"))),
    list(xy_cols = character())
  )) {
    fit$mesh <- mesh
    dat <- gllvmTMB::plot_anisotropy(fit, TRUE)
    expect_identical(unique(dat$axis_x), "x")
    expect_identical(unique(dat$axis_y), "y")
  }
})

test_that("anisotropy argument errors retain their next-step messages", {
  fit <- .plot_guard_spatial_fit()
  for (value in list(NULL, NA, logical(), c(TRUE, FALSE), 1, "yes",
                     matrix(TRUE), list(TRUE))) {
    .expect_plot_guard(
      gllvmTMB::plot_anisotropy(fit, return_data = value),
      "return_data", "return_data = TRUE"
    )
  }
  for (value in list(NULL, NA, NA_real_, NaN, Inf, -Inf, 0, -1, 2, 1.5,
                     numeric(), c(1, 1), TRUE, "1", list(1), matrix(1))) {
    .expect_plot_guard(
      gllvmTMB::plot_anisotropy2(fit, model = value),
      "must be 1", "Leave .*model.* out"
    )
  }
  .expect_plot_guard(
    gllvmTMB::plot_anisotropy(return_data = TRUE),
    "gllvmTMB_multi", "Fit a model with a spatial term"
  )
  for (object in list(NULL, 1, list(), data.frame(x = 1),
                      structure(1, class = "gllvmTMB_multi"))) {
    .expect_plot_guard(
      gllvmTMB::plot_anisotropy(object, TRUE),
      "gllvmTMB_multi", "Fit a model with a spatial term"
    )
  }
})

test_that("spatial scope checks precede report extraction", {
  fit <- .plot_guard_spatial_fit()
  fit$report <- NULL
  for (use in list(NULL, FALSE, "spde", list(), list(spde = NA),
                   list(spde = logical()), list(spde = c(TRUE, FALSE)))) {
    fit$use <- use
    .expect_plot_guard(
      gllvmTMB::plot_anisotropy(fit, TRUE),
      "does not contain a fitted", "Refit with a spatial term"
    )
  }
  fit$use <- list(spde = TRUE, spatiotemporal = TRUE)
  .expect_plot_guard(
    gllvmTMB::plot_anisotropy2(fit),
    "spatiotemporal models", "purely spatial field"
  )
  fit$family <- list(list(delta = FALSE), list(delta = TRUE))
  .expect_plot_guard(
    gllvmTMB::plot_anisotropy(fit, TRUE),
    "delta spatial models", "non-delta family"
  )
  fit$family <- list(delta = TRUE)
  .expect_plot_guard(
    gllvmTMB::plot_anisotropy2(fit),
    "delta spatial models", "non-delta family"
  )
})

test_that("delta detection tolerates absent, atomic and mixed family entries", {
  delta <- gllvmTMB:::.gllvm_fit_uses_delta
  expect_false(delta())
  for (object in list(NULL, 1, "fit", list(), list(family = "gaussian"),
                      list(family = 1), list(family = list(delta = NA)),
                      list(family = list(delta = c(TRUE, FALSE))),
                      list(family = list("poisson", list(delta = FALSE))))) {
    expect_false(delta(object))
  }
  expect_true(delta(list(family = list(delta = TRUE))))
  expect_true(delta(list(family = list("poisson", list(delta = TRUE)))))

  family <- list2env(list(delta = TRUE), parent = emptyenv())
  expect_true(delta(list(family = family)))
  expect_true(delta(list(family = list("poisson", family))))
  family$delta <- FALSE
  expect_false(delta(list(family = family)))
  expect_false(delta(list(family = list("poisson", family))))
})

test_that("spatial kappa rejects invalid reports without partial matching", {
  get_kappa <- gllvmTMB:::.gllvm_spatial_kappa
  .expect_plot_guard(get_kappa(), "finite positive spatial kappa",
                     "gllvmTMB_diagnose")
  for (object in list(NULL, 1, list(), list(report = 1),
                      list(report = data.frame(kappa = 2)),
                      list(report = list(kappa_other = 2)))) {
    .expect_plot_guard(get_kappa(object), "finite positive spatial kappa",
                       "gllvmTMB_diagnose")
  }

  for (bad in list(NULL, numeric(), c(1, 2), NA_real_, NA, NaN, Inf, -Inf,
                   0, -1, "2", TRUE, list(2), factor("2"))) {
    fit <- .plot_guard_spatial_fit(bad)
    .expect_plot_guard(
      gllvmTMB::plot_anisotropy(fit, TRUE),
      "finite positive spatial kappa", "gllvmTMB_diagnose"
    )
    fit$report <- list(kappa_s = bad)
    .expect_plot_guard(
      get_kappa(fit), "finite positive spatial kappa", "gllvmTMB_diagnose"
    )
  }
  fit <- .plot_guard_spatial_fit()
  fit$report <- list(kappa = NA_real_, kappa_s = 2)
  .expect_plot_guard(get_kappa(fit), "finite positive spatial kappa",
                     "gllvmTMB_diagnose")
  fit$report <- list(kappa = 3, kappa_s = 2)
  expect_equal(get_kappa(fit), 3)
})

test_that("retained TMB parameters are used only for unavailable reports", {
  make_fit <- function(parameters) {
    force(parameters)
    fit <- .plot_guard_spatial_fit()
    fit$use <- list(spde_latent_slope = TRUE)
    fit$report <- NULL
    fit$opt <- list(par = 0)
    fit$tmb_obj <- list(env = list(parList = function(par) parameters))
    fit
  }
  fit <- make_fit(list(log_kappa_spde = log(4)))
  expect_equal(gllvmTMB:::.gllvm_spatial_kappa(fit), 4)
  expect_equal(unique(gllvmTMB::plot_anisotropy(fit, TRUE)$range),
               sqrt(8) / 4)
  fit$report <- list()
  expect_equal(gllvmTMB:::.gllvm_spatial_kappa(fit), 4)
  fit$report <- list(kappa = 3)
  expect_equal(gllvmTMB:::.gllvm_spatial_kappa(fit), 3)

  for (parameters in list(NULL, "bad", 1, list(), list(log_kappa_spde = "2"),
                          list(log_kappa_spde = NA_real_),
                          list(log_kappa_spde = Inf),
                          list(log_kappa_spde = numeric()),
                          list(log_kappa_spde = 1:2),
                          list(log_kappa_spde = 1000),
                          list(log_kappa_spde = -1000))) {
    .expect_plot_guard(
      gllvmTMB:::.gllvm_spatial_kappa(make_fit(parameters)),
      "finite positive spatial kappa", "gllvmTMB_diagnose"
    )
  }
})

test_that("spatial geometry rejects invalid H and overflowing ranges", {
  fit <- .plot_guard_spatial_fit()
  for (H in list(
    1, c(1, 1), numeric(), list(1, 2), diag(3), matrix(1, 2, 3),
    matrix("1", 2, 2), matrix(NA_real_, 2, 2), diag(c(1, Inf)),
    diag(c(1, NaN)), matrix(c(1, 0, 1, 1), 2),
    matrix(1, 2, 2), diag(c(1, 0)), diag(c(-1, -1)),
    matrix(c(1, 2, 2, 1), 2)
  )) {
    fit$report$H <- H
    .expect_plot_guard(
      gllvmTMB:::.gllvm_spatial_range_geometry(fit),
      "positive-definite", "gllvmTMB_diagnose"
    )
  }

  tiny <- .Machine$double.xmin / 4
  expect_true(tiny > 0)
  .expect_plot_guard(
    gllvmTMB::plot_anisotropy(.plot_guard_spatial_fit(tiny), TRUE),
    "finite positive practical range", "gllvmTMB_diagnose"
  )
  dat <- gllvmTMB::plot_anisotropy(
    .plot_guard_spatial_fit(.Machine$double.xmax), TRUE
  )
  expect_true(all(is.finite(dat$x)))
  expect_true(all(dat$range > 0))
})

test_that("base anisotropy plot preserves the invisible return contract", {
  path <- tempfile(fileext = ".pdf")
  grDevices::pdf(path)
  on.exit({
    grDevices::dev.off()
    unlink(path)
  }, add = TRUE)
  fit <- .plot_guard_spatial_fit()
  result <- withVisible(gllvmTMB::plot_anisotropy2(fit, model = 1))
  expect_false(result$visible)
  expect_named(result$value, c("data", "range", "kappa", "H",
                               "anisotropy_estimated"))
  expect_equal(result$value$data, gllvmTMB::plot_anisotropy(fit, TRUE))
  expect_equal(result$value$H, diag(2L))
  expect_false(result$value$anisotropy_estimated)
})

test_that("ggplot anisotropy plot retains range data", {
  skip_if_not_installed("ggplot2")
  fit <- .plot_guard_spatial_fit()
  p <- gllvmTMB::plot_anisotropy(fit)
  expect_true(inherits(p, "ggplot"))
  expect_equal(p$data, gllvmTMB::plot_anisotropy(fit, TRUE))
})

test_that("confidence eye preserves data-frame input and magnitude ordering", {
  skip_if_not_installed("ggplot2")
  eye <- gllvmTMB::plot_loadings_confidence_eye
  rows <- .plot_guard_eye_rows()
  p <- eye(rows, sort_by = "mag", loading_scale = "raw", ylim = c(-1, 1))
  expect_true(inherits(p, "ggplot"))
  expect_identical(levels(p$data$trait), c("wing", "body"))
  expect_equal(sum(p$data$.reliability == "pinned"), 1L)
  expect_true(any(vapply(p$layers, function(layer) {
    inherits(layer$geom, "GeomPolygon")
  }, logical(1))))

  rows$trait <- factor(rows$trait, levels = c("wing", "body"))
  rows$axis <- factor(rows$axis, levels = c("LV1", "LV2", "unused"))
  rows$loading_scale <- factor(rep("standardized", nrow(rows)))
  rows$unreliable <- c(TRUE, FALSE, NA, FALSE)
  p <- eye(rows, null_region = c(-0.1, 0.1), conf_level = 0.9)
  expect_identical(levels(p$data$trait), c("wing", "body"))
  expect_identical(
    as.character(p$data$.reliability),
    c("CI overlaps null", "CI excludes null", "pinned", "CI excludes null")
  )
  expect_match(p$labels$subtitle, "90%")
  expect_match(p$labels$title, "Standardized")
})

test_that("confidence eye retains unavailable and zero-width CI fallbacks", {
  skip_if_not_installed("ggplot2")
  eye <- gllvmTMB::plot_loadings_confidence_eye
  rows <- .plot_guard_eye_rows()
  rows$se <- rows$lower <- rows$upper <- NA
  p <- eye(rows)
  expect_match(p$labels$subtitle, "Hollow points only")
  expect_false(any(vapply(p$layers, function(layer) {
    inherits(layer$geom, "GeomPolygon")
  }, logical(1))))

  rows <- .plot_guard_eye_rows()
  rows$pinned <- TRUE
  p <- eye(rows)
  expect_true(all(p$data$.reliability == "pinned"))
  expect_match(p$labels$subtitle, "Hollow points only")

  rows <- .plot_guard_eye_rows()
  rows$pd_hessian <- FALSE
  rows$lower[1L] <- rows$upper[1L] <- rows$estimate[1L]
  rows$se[1L] <- 0
  p <- eye(rows)
  expect_null(p$labels$subtitle)
  expect_true(inherits(p, "ggplot"))
})

test_that("confidence eye rejects malformed fits before extraction", {
  skip_if_not_installed("ggplot2")
  eye <- gllvmTMB::plot_loadings_confidence_eye
  .expect_plot_guard(eye(), "fit", "Pass a fitted model")
  for (fit in list(
    NULL, 1, list(), "fit", structure(1, class = "gllvmTMB_multi"),
    structure(list(report = 1), class = "gllvmTMB_multi"),
    structure(list(report = data.frame(x = 1)), class = "gllvmTMB_multi")
  )) {
    .expect_plot_guard(eye(fit), "gllvmTMB_multi", "Pass the complete fit")
  }

  fit <- .plot_guard_spatial_fit()
  for (bad in list(NA_character_, character(), 1, "", " ",
                   c("unit", "unit_obs"), matrix("unit"))) {
    .expect_plot_guard(eye(fit, level = bad), "level", "covariance level")
    .expect_plot_guard(eye(fit, method = bad), "method", "covariance level")
  }
})

test_that("confidence eye delegates missing loadings and defaults to loading_ci", {
  skip_if_not_installed("ggplot2")
  eye <- gllvmTMB::plot_loadings_confidence_eye
  for (fit in list(
    structure(list(), class = "gllvmTMB_multi"),
    structure(list(report = NULL), class = "gllvmTMB_multi"),
    structure(list(report = list()), class = "gllvmTMB_multi"),
    .plot_guard_spatial_fit()
  )) {
    .expect_plot_guard(eye(fit), "Lambda_B", "Refit with a")
    .expect_plot_guard(eye(fit, level = NULL), "Lambda_B", "Refit with a")
    .expect_plot_guard(eye(fit, method = NULL), "Lambda_B", "Refit with a")
  }
})

test_that("loading plot choices preserve match.arg-style defaults", {
  choice <- gllvmTMB:::.gtmb_loading_plot_choice
  choices <- c("dominant", "abs_loading", "trait")
  expect_identical(choice(NULL, choices, "sort"), "dominant")
  expect_identical(choice(choices, choices, "sort"), "dominant")
  expect_identical(choice("abs", choices, "sort"), "abs_loading")
  .expect_plot_guard(
    choice(c("trait", "dominant"), choices, "sort"),
    "sort", "Pass one supported"
  )
})

test_that("confidence eye validates scalar probabilities and plot choices", {
  skip_if_not_installed("ggplot2")
  eye <- gllvmTMB::plot_loadings_confidence_eye
  rows <- .plot_guard_eye_rows()
  for (bad in list(NULL, NA_real_, NaN, Inf, -Inf, numeric(), 0, 1,
                   -0.1, 1.1, c(0.9, 0.95), "0.95", TRUE, matrix(0.95))) {
    .expect_plot_guard(eye(rows, conf_level = bad), "conf_level",
                       "conf_level = 0.95")
  }
  expect_equal(eye(rows, sort_by = NULL)$data, eye(rows)$data)
  for (bad in list(NA_character_, character(), "", 1, "wrong",
                   c("magnitude", "trait_order"), matrix("magnitude"))) {
    .expect_plot_guard(eye(rows, sort_by = bad), "sort_by",
                       "Pass one supported value")
  }
  for (bad in list(NA_character_, character(), "", 1, "wrong",
                   c("standardized", "raw"), matrix("raw"))) {
    .expect_plot_guard(eye(rows, loading_scale = bad), "loading_scale",
                       "Pass one supported value")
  }
  .expect_plot_guard(
    eye(rows, loading_scale = "standardized"),
    "must match the scale", "Omit"
  )
})

test_that("confidence eye rejects malformed limits and null regions", {
  skip_if_not_installed("ggplot2")
  eye <- gllvmTMB::plot_loadings_confidence_eye
  rows <- .plot_guard_eye_rows()
  for (bad in list(numeric(), 1, c(1, 0), c(0, NA), c(-Inf, 1),
                   c(0, NaN), c(0, 1, 2), c("0", "1"), matrix(c(0, 1)))) {
    .expect_plot_guard(eye(rows, null_region = bad), "null_region",
                       "lower endpoint first")
    .expect_plot_guard(eye(rows, ylim = bad), "ylim", "ylim = c")
  }
  .expect_plot_guard(eye(rows, ylim = c(1, 1)), "ylim", "ylim = c")
})

test_that("confidence eye diagnoses absent, empty and malformed table columns", {
  validate <- gllvmTMB:::.gtmb_validate_eye_data
  rows <- .plot_guard_eye_rows()
  expect_identical(validate(rows), rows)
  .expect_plot_guard(validate(NULL), "must have columns", "complete data frame")
  for (column in names(rows)) {
    bad <- rows
    bad[[column]] <- NULL
    .expect_plot_guard(validate(bad), "must have columns", "complete data frame")
  }
  .expect_plot_guard(validate(rows[0, ]), "No loading interval rows",
                     "non-empty loading table")
  bad <- cbind(rows, rows["axis"])
  names(bad)[ncol(bad)] <- "axis"
  .expect_plot_guard(validate(bad), "unique column names", "trait and axis")

  for (column in c("trait", "axis")) {
    for (value in list(NA_character_, "", " ", Inf, list(1, 2, 3, 4),
                       matrix(letters[1:4]))) {
      bad <- rows
      bad[[column]] <- value
      .expect_plot_guard(validate(bad), "trait and axis labels",
                         "trait and axis label")
    }
  }
  for (value in list(NA, 1, "TRUE", matrix(rep(TRUE, 4)))) {
    bad <- rows
    bad$pinned <- value
    .expect_plot_guard(validate(bad), "logical vectors", "Use the flags")
  }
  for (value in list(1, "yes", matrix(rep(FALSE, 4)))) {
    bad <- rows
    bad$unreliable <- value
    .expect_plot_guard(validate(bad), "logical vectors", "Use the flags")
  }
})

test_that("confidence eye guards non-finite estimates and invalid uncertainty", {
  validate <- gllvmTMB:::.gtmb_validate_eye_data
  rows <- .plot_guard_eye_rows()
  for (value in list(NA_real_, NA, NaN, Inf, -Inf, "0.5",
                     c(NA_real_, 1, 2, 3), matrix(1:4))) {
    bad <- rows
    bad$estimate <- value
    .expect_plot_guard(validate(bad), "finite numeric", "finite estimate")
  }
  for (column in c("se", "lower", "upper")) {
    for (value in list(Inf, -Inf, NaN, "0", TRUE, matrix(1:4))) {
      bad <- rows
      bad[[column]] <- value
      .expect_plot_guard(validate(bad), "finite numeric", "Use NA")
    }
  }
  bad <- rows
  bad$se[1L] <- -0.1
  .expect_plot_guard(validate(bad), "non-negative", "interval endpoints")
  bad <- rows
  bad$lower[1L] <- 2
  .expect_plot_guard(validate(bad), "lower bounds", "interval endpoints")
  bad <- rows
  bad$loading_scale <- 1
  .expect_plot_guard(validate(bad), "unambiguous", "one recorded scale")
})

test_that("confidence eye rejects ambiguous recorded scales with guidance", {
  skip_if_not_installed("ggplot2")
  rows <- .plot_guard_eye_rows()
  for (value in list("other", NA_character_,
                     c("raw", "standardized", "raw", "raw"))) {
    bad <- rows
    bad$loading_scale <- value
    .expect_plot_guard(
      gllvmTMB::plot_loadings_confidence_eye(bad),
      "unambiguous", "one scale"
    )
  }
})

test_that("rotated caption and rotation status preserve orientation metadata", {
  caption <- gllvmTMB:::.gtmb_rotated_loading_caption
  status <- gllvmTMB:::.gtmb_rotated_loadings_rotation_status
  rows <- .plot_guard_rotated_rows()
  expect_match(caption(rows), "varimax")
  expect_match(caption(rows), "ordered by shared variance")
  expect_match(caption(rows), "standardized")
  expect_identical(status(rows), "varimax_ordered_sign_anchored")

  rows$rotation <- "promax"
  rows$order_axes <- FALSE
  rows$sign_anchor <- "none"
  expect_identical(status(rows), "promax_raw_order_unanchored")
  expect_match(caption(rows), "not sign-anchored")

  rows$rotation <- "none"
  expect_identical(status(rows), "rotation_ambiguous_loadings")
  expect_match(caption(rows), "Raw loading orientation")

  rows$rotation <- rows$sign_anchor <- rows$loading_scale <- NA
  rows$order_axes <- NA
  expect_identical(status(rows), "rotation_ambiguous_loadings")
  expect_match(caption(rows), "unknown")
})

test_that("rotated metadata helpers reject malformed and missing columns", {
  caption <- gllvmTMB:::.gtmb_rotated_loading_caption
  status <- gllvmTMB:::.gtmb_rotated_loadings_rotation_status
  rows <- .plot_guard_rotated_rows()
  for (fn in list(caption, status)) {
    for (bad in list(NULL, 1, list(), matrix(1))) {
      .expect_plot_guard(fn(bad), "data frame", "extract_rotated_loadings_table")
    }
    .expect_plot_guard(fn(rows[0, ]), "No rotated loading rows", "non-empty")
    for (column in c("rotation", "order_axes", "sign_anchor")) {
      bad <- rows
      bad[[column]] <- NULL
      .expect_plot_guard(fn(bad), "missing required columns", "complete output")
    }
    for (column in c("rotation", "sign_anchor")) {
      for (value in list("invalid", "", 1, TRUE, list(1, 2, 3, 4))) {
        bad <- rows
        bad[[column]] <- value
        .expect_plot_guard(fn(bad), "Invalid rotated loading",
                           "extract_rotated_loadings_table")
      }
    }
    bad <- rows
    bad$order_axes <- "TRUE"
    .expect_plot_guard(fn(bad), "order_axes", "TRUE or FALSE")
    bad <- rows
    bad$rotation <- matrix(rep("varimax", 4))
    .expect_plot_guard(fn(bad), "one value per row", "flat loading table")
  }
  bad <- rows
  bad$loading_scale <- NULL
  .expect_plot_guard(caption(bad), "missing required columns", "complete output")
  bad <- rows
  bad$loading_scale <- "unknown-scale"
  .expect_plot_guard(caption(bad), "loading_scale", "Use values")
  bad <- cbind(rows, rows["rotation"])
  names(bad)[ncol(bad)] <- "rotation"
  .expect_plot_guard(caption(bad), "unique column names", "Remove duplicate")
})

test_that("rotated ordering preserves ties, incoming order and partial choices", {
  order_traits <- gllvmTMB:::.gtmb_rotated_loadings_trait_order
  rows <- .plot_guard_rotated_rows()
  expect_identical(order_traits(rows, "dominant"), c("body", "wing"))
  expect_identical(order_traits(rows, "abs_loading"), c("wing", "body"))
  expect_identical(order_traits(rows, "abs"), c("wing", "body"))
  expect_identical(order_traits(rows, "trait"), c("body", "wing"))
  expect_identical(order_traits(rows["trait"], "trait"), c("body", "wing"))
  expect_identical(order_traits(rows, NULL), order_traits(rows, "dominant"))

  rows$loading <- rows$abs_loading <- 0
  expect_identical(order_traits(rows, "dominant"), c("body", "wing"))
  expect_identical(order_traits(rows[1L, ], "abs_loading"), "body")

  for (bad in list("bad", NA_character_, character(), 2, "",
                   c("trait", "dominant"), matrix("trait"))) {
    .expect_plot_guard(order_traits(rows, bad), "sort", "Pass one supported")
  }
  for (sort in c("trait", "dominant", "abs_loading")) {
    .expect_plot_guard(order_traits(rows[0, ], sort),
                       "No rotated loading rows", "non-empty")
    bad <- rows
    bad$trait[1L] <- NA_character_
    .expect_plot_guard(order_traits(bad, sort), "trait", "Supply")
  }
  bad <- rows
  bad$axis <- NULL
  .expect_plot_guard(order_traits(bad, "dominant"), "missing required columns",
                     "complete output")
})

test_that("rotated ordering retains traits with incomplete loading values", {
  order_traits <- gllvmTMB:::.gtmb_rotated_loadings_trait_order
  rows <- .plot_guard_rotated_rows()

  # An unusable maximum must not outrank a finite loading on another axis.
  for (column in c("loading", "abs_loading")) {
    for (value in list(NA_real_, NaN, Inf, -Inf)) {
      incomplete <- rows
      incomplete[[column]][4L] <- value
      expect_identical(order_traits(incomplete, "abs_loading"),
                       c("body", "wing"))
      expect_identical(order_traits(incomplete, "dominant"),
                       c("body", "wing"))
    }
  }

  # A trait without any usable pair is retained rather than dropped.
  incomplete <- rows
  incomplete$loading[incomplete$trait == "wing"] <- NA_real_
  for (sort in c("dominant", "abs_loading")) {
    ordered <- order_traits(incomplete, sort)
    expect_length(ordered, 2L)
    expect_setequal(ordered, c("body", "wing"))
  }

  # All-missing logical columns can arise from incomplete R tables.
  rows$loading <- rows$abs_loading <- NA
  for (sort in c("dominant", "abs_loading")) {
    ordered <- order_traits(rows, sort)
    expect_length(ordered, 2L)
    expect_setequal(ordered, c("body", "wing"))
  }
})

test_that("rotated preparation preserves labels and handles missing axis shares", {
  prepare <- gllvmTMB:::.gtmb_prepare_rotated_loadings_plot_data
  rows <- .plot_guard_rotated_rows()
  dat <- prepare(rows, "dominant", 2L)
  expect_identical(levels(dat$.trait_label), c("wing", "body"))
  expect_identical(levels(dat$.axis_label), c("LV1 (60%)", "LV2 (40%)"))
  expect_identical(dat$.label, formatC(rows$loading, digits = 2L, format = "f"))
  expect_equal(dat$abs_loading, abs(rows$loading))

  rows$axis_share <- NA
  rows$anchor_trait <- NA
  rows$axis <- factor(rows$axis)
  rows$trait <- factor(rows$trait)
  rows$rotation <- factor(rows$rotation)
  dat <- prepare(rows, "trait", 0)
  expect_identical(levels(dat$.axis_label), c("LV1", "LV2"))
  expect_identical(dat$.label, formatC(rows$loading, digits = 0L, format = "f"))

  rows$level <- rep(c("unit", "unit_obs"), each = 2)
  dat <- prepare(rows, "abs_loading", 1)
  expect_equal(length(unique(dat$.level_label)), 2L)
  expect_identical(levels(dat$.axis_label), c("LV1", "LV2"))
})

test_that("rotated preparation validates rows, dimensions and numeric values", {
  prepare <- gllvmTMB:::.gtmb_prepare_rotated_loadings_plot_data
  order_traits <- gllvmTMB:::.gtmb_rotated_loadings_trait_order
  rows <- .plot_guard_rotated_rows()
  .expect_plot_guard(prepare(NULL, "trait", 2), "data frame",
                     "extract_rotated_loadings_table")
  .expect_plot_guard(prepare(rows[0, ], "trait", 2), "No rotated loading rows",
                     "non-empty")
  for (column in names(rows)) {
    bad <- rows
    bad[[column]] <- NULL
    expect_error(prepare(bad, "dominant", 2), column)
  }
  for (column in c("trait", "axis", "level")) {
    for (value in list(NA_character_, "", " ", Inf, list(1, 2, 3, 4))) {
      bad <- rows
      bad[[column]] <- value
      .expect_plot_guard(prepare(bad, "dominant", 2), "labels", "Supply")
    }
  }
  for (column in c("loading", "abs_loading")) {
    # Plot preparation requires finite values even when ordering does not.
    for (value in list(NA_real_, NA, Inf, -Inf, NaN,
                       c(0, 1, NA_real_, 1))) {
      incomplete <- rows
      incomplete[[column]] <- value
      .expect_plot_guard(prepare(incomplete, "trait", 2), "finite numeric",
                         "Check the extracted")
      for (sort in c("dominant", "abs_loading")) {
        ordered <- order_traits(incomplete, sort)
        expect_length(ordered, 2L)
        expect_setequal(ordered, c("body", "wing"))
      }
    }
    for (value in list("1", TRUE, FALSE, c(TRUE, NA, FALSE, NA))) {
      bad <- rows
      bad[[column]] <- value
      .expect_plot_guard(prepare(bad, "trait", 2), "finite numeric",
                         "Check the extracted")
      .expect_plot_guard(order_traits(bad, "dominant"), "finite numeric",
                         "Check the extracted")
    }
  }
  bad <- rows
  bad$abs_loading[1L] <- -1
  .expect_plot_guard(prepare(bad, "dominant", 2), "non-negative",
                     "Check the extracted")
  .expect_plot_guard(order_traits(bad, "dominant"), "non-negative",
                     "Check the extracted")
  bad <- rows
  bad$loading <- matrix(1:4)
  .expect_plot_guard(prepare(bad, "trait", 2), "one value per row",
                     "flat loading table")
  for (value in list(NaN, Inf, -Inf, -0.1, 1.1, "0.5", TRUE)) {
    bad <- rows
    bad$axis_share <- value
    .expect_plot_guard(prepare(bad, "trait", 2), "axis_share",
                       "shares between 0 and 1")
  }
  bad <- rows
  bad$anchor_trait <- 1
  .expect_plot_guard(prepare(bad, "trait", 2), "anchor_trait",
                     "character anchor labels")
})

test_that("rotated labels reject invalid precision before formatC", {
  prepare <- gllvmTMB:::.gtmb_prepare_rotated_loadings_plot_data
  rows <- .plot_guard_rotated_rows()
  for (bad in list(NULL, numeric(), NA, NaN, Inf, -Inf, -1, 0.5, 325,
                   1e20, c(1, 2), "2", matrix(2), TRUE)) {
    .expect_plot_guard(prepare(rows, "dominant", bad),
                       "non-negative integer", "integer from 0 to 324")
  }
  expect_identical(gllvmTMB:::.gtmb_rotated_plot_digits(0), 0L)
  expect_identical(gllvmTMB:::.gtmb_rotated_plot_digits(324), 324L)
})

test_that("rotated public plots preserve metadata and zero-loading support", {
  skip_if_not_installed("ggplot2")
  plot_rows <- gllvmTMB::plot_rotated_loadings
  rows <- .plot_guard_rotated_rows()
  p <- plot_rows(rows, sort = "abs", digits = 1, show_values = TRUE)
  expect_true(inherits(p, "ggplot"))
  expect_false(is.null(attr(p, "gllvmTMB_meta")))
  dat <- attr(p, "gllvmTMB_data")
  expect_s3_class(dat, "data.frame")
  expect_equal(dat$loading, rows$loading)
  expect_identical(dat$.label, formatC(rows$loading, digits = 1, format = "f"))
  expect_true(any(vapply(p$layers, function(layer) {
    inherits(layer$geom, "GeomText")
  }, logical(1))))

  rows$loading <- rows$abs_loading <- 0
  rows$axis_share <- NA_real_
  p <- plot_rows(rows, show_values = FALSE)
  expect_true(inherits(p, "ggplot"))
  expect_false(any(vapply(p$layers, function(layer) {
    inherits(layer$geom, "GeomText")
  }, logical(1))))
  expect_no_error(ggplot2::ggplot_build(p))
})

test_that("rotated public plot validates choices, switches and scale limits", {
  skip_if_not_installed("ggplot2")
  plot_rows <- gllvmTMB::plot_rotated_loadings
  rows <- .plot_guard_rotated_rows()
  .expect_plot_guard(plot_rows(), "must be a fit", "Pass a fitted model")
  for (bad in list(NULL, 1, "fit", list())) {
    .expect_plot_guard(plot_rows(bad), "must be a fit", "Pass a fitted model")
  }
  default_data <- attr(plot_rows(rows), "gllvmTMB_data")
  for (arg in c("method", "sign_anchor", "loading_scale", "sort", "facet")) {
    args <- c(list(x = rows), stats::setNames(list(NULL), arg))
    p <- do.call(plot_rows, args)
    expect_true(inherits(p, "ggplot"))
    expect_equal(attr(p, "gllvmTMB_data"), default_data)

    for (bad in list("", NA_character_, character(), "wrong", 1,
                     c("a", "b"), matrix("none"))) {
      args <- c(list(x = rows), stats::setNames(list(bad), arg))
      .expect_plot_guard(do.call(plot_rows, args), arg, "Pass one supported")
    }
  }
  for (bad in list(NA, logical(), 1, "TRUE", c(TRUE, FALSE), matrix(TRUE))) {
    .expect_plot_guard(plot_rows(rows, show_values = bad), "show_values",
                       "automatic selection")
  }
  for (bad in list(NA_real_, 1.5, -1, Inf, 325, numeric(), "2")) {
    .expect_plot_guard(plot_rows(rows, digits = bad), "non-negative integer",
                       "integer from 0 to 324")
  }
  for (bad in list(numeric(), 1, c(1, 1), c(1, 0), c(0, Inf), c(NA, 1),
                   c(0, NaN), c(0, 1, 2), c("0", "1"), matrix(c(0, 1)))) {
    .expect_plot_guard(plot_rows(rows, limits = bad), "finite numeric vector",
                       "increasing limits")
  }
})

test_that("rotated fit-only guards run before model extraction", {
  skip_if_not_installed("ggplot2")
  plot_rows <- gllvmTMB::plot_rotated_loadings
  for (fit in list(
    structure(1, class = "gllvmTMB_multi"),
    structure(list(report = "bad"), class = "gllvmTMB_multi"),
    structure(list(report = data.frame(x = 1)), class = "gllvmTMB_multi")
  )) {
    .expect_plot_guard(plot_rows(fit), "gllvmTMB_multi", "complete fit")
  }

  # Missing or empty reports are left to extraction. A malformed level
  # should therefore reach the argument guard rather than the fit guard.
  for (fit in list(
    structure(list(), class = "gllvmTMB_multi"),
    structure(list(report = NULL), class = "gllvmTMB_multi"),
    structure(list(report = list()), class = "gllvmTMB_multi")
  )) {
    .expect_plot_guard(plot_rows(fit, level = ""), "covariance level",
                       "unit_obs")
  }

  fit <- .plot_guard_spatial_fit()
  for (bad in list(NA_character_, 1, "", " ", character(),
                   c("unit", "unit_obs"), matrix("unit"))) {
    .expect_plot_guard(plot_rows(fit, level = bad), "covariance level",
                       "unit_obs")
  }
  .expect_plot_guard(plot_rows(fit, level = NULL, order_axes = NA),
                     "order_axes", "order_axes = TRUE")
  for (bad in list(NULL, NA, logical(), 1, "TRUE", c(TRUE, FALSE),
                   matrix(TRUE))) {
    .expect_plot_guard(plot_rows(fit, order_axes = bad), "order_axes",
                       "order_axes = TRUE")
  }
  for (bad in list(1, character(), logical(), "", " ", TRUE, FALSE,
                   c(NA, TRUE), list("body"), matrix("body"), matrix(NA))) {
    .expect_plot_guard(plot_rows(fit, anchor_traits = bad), "anchor_traits",
                       "automatic anchors")
  }
})

test_that("rotated fit guards accept missing logical anchor placeholders", {
  skip_if_not_installed("ggplot2")
  plot_rows <- gllvmTMB::plot_rotated_loadings
  fit <- .plot_guard_spatial_fit()

  # The synthetic fit has no loadings. Logical NA placeholders must reach
  # the same extraction path as their character equivalents.
  for (anchors in list(NA, c(NA, NA))) {
    expected <- tryCatch(
      plot_rows(fit, anchor_traits = as.character(anchors)),
      error = identity
    )
    actual <- tryCatch(
      plot_rows(fit, anchor_traits = anchors),
      error = identity
    )
    expect_true(inherits(expected, "error"))
    expect_true(inherits(actual, "error"))
    if (inherits(expected, "error") && inherits(actual, "error")) {
      expect_identical(conditionMessage(actual), conditionMessage(expected))
      expect_false(grepl("automatic anchors", conditionMessage(actual),
                         fixed = TRUE))
    }
  }
})
