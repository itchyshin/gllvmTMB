# Arguments are checked only where a plot uses them.
w21a_stub <- function(d) {
  traits <- paste0("T", 1:3)
  structure(list(
    data = data.frame(trait = factor(rep(traits, each = 3)), unit = factor(rep(1:3, 3))),
    trait_col = "trait", unit_col = "unit", n_sites = 3L,
    use = list(rr_B = TRUE, rr_W = FALSE), d_B = d, d_W = 0L,
    report = list(Lambda_B = matrix(seq_len(3 * d) / 10, 3, d, dimnames = list(traits, NULL))),
    tmb_obj = list(env = list(last.par.best = setNames(seq_len(3 * d), rep("z_B", 3 * d))))
  ), class = "gllvmTMB_multi")
}

w21a_plot <- function(d, ...) plot(w21a_stub(d), type = "ordination", ...)

w21a_data <- function(d, ...) attr(w21a_plot(d, ...), "gllvmTMB_data")

test_that("NA or empty anchor_traits entries request automatic anchoring", {
  skip_if_not_installed("ggplot2")
  for (anchors in list(c(NA, "T2"), c("", "T2"), c(NA_character_, NA), character())) {
    expect_s3_class(w21a_plot(2L, anchor_traits = anchors), "ggplot")
  }
})

test_that("arguments a plot type does not use are ignored", {
  skip_if_not_installed("ggplot2")
  drawn <- function(...) "drawn"
  testthat::local_mocked_bindings(
    .plot_correlation_gtmb = drawn,
    .plot_correlation_ellipse_gtmb = drawn,
    .plot_loadings_gtmb = drawn,
    .plot_integration_gtmb = drawn,
    .plot_communality_gtmb = drawn,
    .plot_variance_gtmb = drawn
  )
  unused <- list(
    list(axes = NULL), list(axes = 1:4), list(anchor_traits = character()),
    list(anchor_traits = 1), list(order_axes = NULL), list(order_axes = NA),
    list(standardize_loadings = NA)
  )
  types <- c(
    "correlation", "correlation_ellipse", "loadings",
    "integration", "communality", "variance"
  )
  for (type in types) {
    args <- unused
    if (type != "loadings") {
      args <- c(args, list(list(level = NA), list(level = factor("unit"))))
    }
    for (arg in args) {
      expect_identical(
        do.call(plot, c(list(x = w21a_stub(2L), type = type), arg)),
        "drawn"
      )
    }
  }
})

test_that("a rank-1 ordination ignores axes", {
  skip_if_not_installed("ggplot2")
  for (axes in list(NULL, c(1, 1), 1:4, c(0, 2))) {
    expect_s3_class(w21a_plot(1L, axes = axes), "ggplot")
  }
})

test_that("ordination coerces axes with as.integer()", {
  skip_if_not_installed("ggplot2")
  default <- w21a_data(2L, rotation = "none")
  for (axes in list(c("1", "2"), c(1.5, 2), matrix(1:2))) {
    expect_equal(w21a_data(2L, rotation = "none", axes = axes), default)
  }
})

test_that("only standardize_loadings = TRUE standardizes", {
  skip_if_not_installed("ggplot2")
  for (flag in list(NA, NULL, 1, "TRUE")) {
    dat <- w21a_data(2L, standardize_loadings = flag)
    expect_identical(dat$rotation$loading_scale, "raw")
  }
})

test_that("order_axes and anchor_traits are ignored when rotation = \"none\"", {
  skip_if_not_installed("ggplot2")
  for (flag in list(NULL, NA)) {
    expect_s3_class(w21a_plot(2L, rotation = "none", order_axes = flag), "ggplot")
  }
  expect_s3_class(w21a_plot(2L, rotation = "none", anchor_traits = 1), "ggplot")
})

test_that("arguments a rank-2 ordination uses are still checked", {
  skip_if_not_installed("ggplot2")
  for (axes in list(NULL, 1:4, c(1, 1), c(0, 2), c(1, NA), c(1, 3))) {
    expect_error(w21a_plot(2L, axes = axes), "axes", class = "rlang_error")
  }
  expect_error(w21a_plot(2L, order_axes = NA), "order_axes", class = "rlang_error")
  expect_error(w21a_plot(2L, anchor_traits = 1), "anchor_traits", class = "rlang_error")
  expect_error(w21a_plot(2L, level = c("unit", "unit_obs")), "separately")
})

test_that("valid ordination preserves axis order and equivalent levels", {
  skip_if_not_installed("ggplot2")
  traits <- paste0("T", 1:3)
  fit <- structure(list(
    data = data.frame(trait = factor(rep(traits, each = 3)), unit = factor(rep(1:3, 3))),
    trait_col = "trait", unit_col = "unit", n_sites = 3L,
    use = list(rr_B = TRUE, rr_W = FALSE), d_B = 2L, d_W = 0L,
    report = list(Lambda_B = matrix(1:6 / 10, 3, dimnames = list(traits, NULL))),
    tmb_obj = list(env = list(last.par.best = setNames(1:6, rep("z_B", 6))))
  ), class = "gllvmTMB_multi")
  p <- plot(fit, type = "ordination", rotation = "none")
  q <- suppressWarnings(plot(
    fit, type = "ordination", rotation = "none", axes = c(2, 1),
    order_axes = FALSE, standardize_loadings = FALSE,
    level = c("unit", "B"), anchor_traits = traits[1:2]
  ))
  expect_s3_class(q, "ggplot")
  expect_equal(attr(q, "gllvmTMB_meta")$level, "unit")
  original <- attr(p, "gllvmTMB_data")$scores
  reversed <- attr(q, "gllvmTMB_data")$scores
  expect_equal(reversed$x, original$y)
  expect_equal(reversed$y, original$x)
  expect_error(plot(fit, type = "ordination", rotation = "none", axes = c(1, 3)),
               "Choose two or three distinct axes")
  expect_s3_class(plot(fit, type = "loadings", level = NULL), "ggplot")
})

test_that("every plot abort includes a next-step bullet", {
  root <- .gapclose_repo_root()
  skip_if(is.null(root), "repo files not available (installed copy)")
  exprs <- parse(file.path(root, "R", "plot-gllvmTMB.R"))
  check_calls <- function(expr) {
    if (!is.call(expr)) return()
    if (identical(expr[[1]], quote(cli::cli_abort)) || identical(expr[[1]], quote(stop))) {
      expect_true(">" %in% names(expr[[2]]))
    }
    for (i in seq_along(expr)[-1L]) check_calls(expr[[i]])
  }
  for (expr in exprs) check_calls(expr)
})

test_that("a rank-1 ordination accepts axes = 1; higher ranks need two or three", {
  skip_if_not_installed("ggplot2")
  traits <- paste0("T", 1:3)
  stub <- function(d) structure(list(
    data = data.frame(trait = factor(rep(traits, each = 3)), unit = factor(rep(1:3, 3))),
    trait_col = "trait", unit_col = "unit", n_sites = 3L,
    use = list(rr_B = TRUE, rr_W = FALSE), d_B = d, d_W = 0L,
    report = list(Lambda_B = matrix(seq_len(3 * d) / 10, 3, d, dimnames = list(traits, NULL))),
    tmb_obj = list(env = list(last.par.best = setNames(seq_len(3 * d), rep("z_B", 3 * d))))
  ), class = "gllvmTMB_multi")
  expect_s3_class(plot(stub(1L), type = "ordination", axes = 1), "ggplot")
  expect_s3_class(plot(stub(1L), type = "ordination", axes = 1L), "ggplot")
  expect_error(plot(stub(2L), type = "ordination", rotation = "none", axes = 1),
               "two or three axis numbers")
})

test_that("ordination accepts explicit length-3 axes for 3D pair-grid plots", {
  skip_if_not_installed("ggplot2")
  traits <- paste0("T", 1:4)
  fit3 <- structure(list(
    data = data.frame(trait = factor(rep(traits, each = 4)), unit = factor(rep(1:4, 4))),
    trait_col = "trait", unit_col = "unit", n_sites = 4L,
    use = list(rr_B = TRUE, rr_W = FALSE), d_B = 3L, d_W = 0L,
    report = list(Lambda_B = matrix(seq_len(12) / 10, 4, 3, dimnames = list(traits, NULL))),
    tmb_obj = list(env = list(last.par.best = setNames(seq_len(12), rep("z_B", 12))))
  ), class = "gllvmTMB_multi")
  p3 <- plot(fit3, type = "ordination", rotation = "none", axes = c(1, 2, 3))
  p3_reordered <- plot(fit3, type = "ordination", rotation = "none", axes = c(3, 1, 2))
  expect_s3_class(p3, "ggplot")
  expect_s3_class(p3_reordered, "ggplot")
  expect_equal(length(unique(attr(p3, "gllvmTMB_data")$scores$pair)), 3L)
  expect_equal(length(unique(attr(p3_reordered, "gllvmTMB_data")$scores$pair)), 3L)
  expect_error(
    plot(fit3, type = "ordination", rotation = "none", axes = c(1, 2, 4)),
    "Choose two or three distinct axes"
  )
})
