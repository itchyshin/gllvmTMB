# A malformed argument must fail before the plot tries to extract fitted data.
expect_plot_guard <- function(arg, value, hint, type = "ordination") {
  fit <- structure(list(), class = "gllvmTMB_multi")
  args <- c(list(x = fit, type = type), setNames(list(value), arg))
  err <- tryCatch(do.call(plot, args), error = identity)
  expect_s3_class(err, "rlang_error")
  expect_match(conditionMessage(err), arg, fixed = TRUE)
  expect_match(conditionMessage(err), hint, fixed = TRUE)
}

test_that("plot flags accept only single non-missing logical values", {
  skip_if_not_installed("ggplot2")
  for (arg in c("order_axes", "standardize_loadings")) {
    for (bad in list(NULL, NA, 1, 0, "TRUE", logical(), c(TRUE, FALSE), matrix(TRUE))) {
      expect_plot_guard(arg, bad, "Set ")
    }
  }
})

test_that("ordination rejects malformed axes before coercion or extraction", {
  skip_if_not_installed("ggplot2")
  for (bad in list(
    NULL, integer(), 1:4, c(1, 1), c(0, 2), c(-1, 2), c(1.5, 2),
    c(1, NA), c(1, NaN), c(Inf, 2), c(1, -Inf), c("1", "2"),
    c(TRUE, FALSE), list(1, 2), matrix(1:2)
  )) {
    expect_plot_guard("axes", bad, "choose another set")
  }
  expect_plot_guard("axes", c(1, 1), "choose another set", "loadings")
})

test_that("plot levels and anchors require non-missing character vectors", {
  skip_if_not_installed("ggplot2")
  for (bad in list(
    1, TRUE, NA, NA_character_, character(), "", c("unit", NA),
    factor("unit"), list("unit"), matrix("unit")
  )) {
    expect_plot_guard("level", bad, "or omit")
    expect_plot_guard("anchor_traits", bad, "Supply names")
  }
  expect_plot_guard("level", c("unit", "unit_obs"), "separately")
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
