#' Plot the isotropic spatial range from a gllvmTMB model
#'
#' @description
#' `gllvmTMB` currently fits isotropic SPDE/GMRF spatial fields. Consequently,
#' these helpers draw a circle whose radius is the fitted practical range,
#' `sqrt(8) / kappa`. Equal axes describe the model assumption (`H = I`); they
#' are not evidence that anisotropy was estimated.
#' Scope: the fitted isotropic-range display is covered by focused tests; the
#' broader spatial-family evidence remains partial; directional anisotropy,
#' delta/spatiotemporal fields, and new likelihoods are rejected from this
#' plotting contract.
#'
#' @param object A fitted `gllvmTMB_multi` model containing an intercept-only or
#'   random-slope spatial field.
#' @param return_data If `TRUE`, return the range geometry instead of a plot.
#' @param model Retained for compatibility. Only `model = 1` is supported
#'   because gllvmTMB has one shared spatial range parameter.
#'
#' @return `plot_anisotropy()` returns a `ggplot2` object, or a data frame when
#'   `return_data = TRUE`. `plot_anisotropy2()` draws the same geometry with
#'   base graphics and invisibly returns a list containing `data`, `range`,
#'   `kappa`, `H = diag(2)`, and `anisotropy_estimated = FALSE`.
#'
#' @section Scope:
#' These functions do not estimate or diagnose directional anisotropy. Delta
#' and spatiotemporal spatial models are not supported by this plotting
#' contract and fail explicitly.
#'
#' @export
plot_anisotropy <- function(object, return_data = FALSE) {
  if (
    !is.logical(return_data) || !is.null(dim(return_data)) ||
      length(return_data) != 1L || is.na(return_data)
  ) {
    cli::cli_abort(c(
      "{.arg return_data} must be one non-missing logical value.",
      ">" = "Pass {.code return_data = TRUE} for the range geometry as a data frame, or {.code FALSE} to draw the plot."
    ))
  }

  range_data <- .gllvm_spatial_range_geometry(object)
  if (return_data) {
    return(range_data)
  }
  if (!requireNamespace("ggplot2", quietly = TRUE)) {
    cli::cli_abort(c(
      "Install {.pkg ggplot2} to use {.fn plot_anisotropy}.",
      ">" = "Run {.code install.packages(\"ggplot2\")}, or use {.fn plot_anisotropy2} (base graphics) or {.code return_data = TRUE}."
    ))
  }

  ggplot2::ggplot(range_data, ggplot2::aes(x = .data$x, y = .data$y)) +
    ggplot2::geom_path(linewidth = 0.8, colour = "#0072B2") +
    ggplot2::geom_hline(yintercept = 0, linewidth = 0.25, colour = "grey70") +
    ggplot2::geom_vline(xintercept = 0, linewidth = 0.25, colour = "grey70") +
    ggplot2::coord_equal() +
    ggplot2::labs(
      title = "Isotropic spatial range",
      subtitle = "Equal axes reflect the fitted H = I model assumption; anisotropy is not estimated",
      x = range_data$axis_x[[1L]],
      y = range_data$axis_y[[1L]],
      caption = sprintf(
        "Practical range = sqrt(8) / kappa = %.4g",
        range_data$range[[1L]]
      )
    ) +
    ggplot2::theme_minimal()
}

#' @rdname plot_anisotropy
#' @export
plot_anisotropy2 <- function(object, model = 1L) {
  if (
    !is.numeric(model) || !is.null(dim(model)) || length(model) != 1L ||
      !is.finite(model) || model != 1
  ) {
    cli::cli_abort(c(
      "{.arg model} must be 1; gllvmTMB fits one shared spatial range parameter.",
      ">" = "Leave {.arg model} out or pass {.code model = 1}."
    ))
  }
  range_data <- .gllvm_spatial_range_geometry(object)
  graphics::plot(
    range_data$x,
    range_data$y,
    type = "l",
    asp = 1,
    xlab = range_data$axis_x[[1L]],
    ylab = range_data$axis_y[[1L]],
    main = "Isotropic spatial range"
  )
  graphics::abline(h = 0, v = 0, col = "grey70", lty = 3)
  invisible(list(
    data = range_data,
    range = range_data$range[[1L]],
    kappa = range_data$kappa[[1L]],
    H = diag(2L),
    anisotropy_estimated = FALSE
  ))
}

.gllvm_spatial_range_geometry <- function(object) {
  if (
    missing(object) || !inherits(object, "gllvmTMB_multi") ||
      !is.list(object) || is.data.frame(object)
  ) {
    cli::cli_abort(c(
      "{.arg object} must be a fitted {.cls gllvmTMB_multi} model.",
      ">" = "Fit a model with a spatial term using {.fn gllvmTMB} and pass the object it returns."
    ))
  }
  if (.gllvm_fit_uses_delta(object)) {
    cli::cli_abort(c(
      "Isotropic-range plotting is not supported for delta spatial models.",
      ">" = "Refit the spatial model with a non-delta family to plot its range."
    ))
  }
  use <- object[["use"]]
  if (!(is.list(use) || is.environment(use)) || is.data.frame(use)) {
    use <- list()
  }
  if (isTRUE(use[["spatiotemporal"]])) {
    cli::cli_abort(c(
      "Isotropic-range plotting is not supported for spatiotemporal models.",
      ">" = "Refit with a purely spatial field (no spatiotemporal term) to plot its range."
    ))
  }

  spatial_flags <- c(
    isTRUE(use[["spde"]]),
    isTRUE(use[["spde_slope"]]),
    isTRUE(use[["spde_latent_slope"]])
  )
  if (!any(spatial_flags)) {
    cli::cli_abort(c(
      "{.arg object} does not contain a fitted gllvmTMB spatial field.",
      ">" = "Refit with a spatial term in the {.fn gllvmTMB} formula, such as {.fn spatial_unique}."
    ))
  }

  kappa <- .gllvm_spatial_kappa(object)
  report <- object[["report"]]
  H <- if (is.list(report) || is.environment(report)) report[["H"]] else NULL
  if (!is.null(H)) {
    if (
      !is.matrix(H) || !is.numeric(H) ||
        !identical(dim(H), c(2L, 2L)) || any(!is.finite(H)) ||
        !isSymmetric(unname(H)) ||
        is.null(tryCatch(chol(H), error = function(error) NULL))
    ) {
      cli::cli_abort(c(
        "The fitted spatial matrix {.arg H} must be a finite, symmetric, positive-definite 2 by 2 matrix.",
        ">" = "Check the spatial fit with {.fn gllvmTMB_diagnose} and refit before plotting."
      ))
    }
  }

  range <- sqrt(8) / as.numeric(kappa)
  if (!is.finite(range) || range <= 0) {
    cli::cli_abort(c(
      "The fitted spatial kappa does not yield a finite positive practical range.",
      ">" = "Check the spatial scale and convergence with {.fn gllvmTMB_diagnose}, then refit."
    ))
  }
  theta <- seq(0, 2 * pi, length.out = 361L)
  mesh <- object[["mesh"]]
  axes <- if (is.list(mesh) || is.environment(mesh)) mesh[["xy_cols"]] else NULL
  if (
    !is.character(axes) || !is.null(dim(axes)) || length(axes) != 2L ||
      anyNA(axes) || any(!nzchar(trimws(axes)))
  ) {
    axes <- c("x", "y")
  }
  data.frame(
    x = range * cos(theta),
    y = range * sin(theta),
    theta = theta,
    range = range,
    kappa = as.numeric(kappa),
    axis_x = axes[[1L]],
    axis_y = axes[[2L]],
    anisotropy_estimated = FALSE,
    model_assumption = "isotropic (H = I)",
    stringsAsFactors = FALSE
  )
}

.gllvm_spatial_kappa <- function(object) {
  invalid_kappa <- function() {
    cli::cli_abort(c(
      "The fitted model does not contain one finite positive spatial kappa estimate.",
      ">" = "Check that the fit converged with {.fn gllvmTMB_diagnose}, and refit if it did not."
    ))
  }
  if (missing(object) || !is.list(object) || is.data.frame(object)) {
    invalid_kappa()
  }

  report <- object[["report"]]
  if (!is.null(report) &&
      (!(is.list(report) || is.environment(report)) || is.data.frame(report))) {
    invalid_kappa()
  }
  kappa <- report[["kappa"]]
  if (is.null(kappa)) {
    kappa <- report[["kappa_s"]]
  }

  # The reduced-rank spatial random-slope route estimates the same shared
  # log_kappa_spde parameter but does not currently duplicate it in REPORT().
  # Read the fitted parameter through TMB's retained parList contract rather
  # than changing the likelihood or inventing an anisotropy parameter.
  if (is.null(kappa)) {
    parameter_list <- tryCatch(
      object$tmb_obj$env$parList(object$opt$par),
      error = function(error) NULL
    )
    if (is.list(parameter_list)) {
      log_kappa <- parameter_list[["log_kappa_spde"]]
      if (
        is.numeric(log_kappa) && length(log_kappa) == 1L &&
          is.finite(log_kappa)
      ) {
        kappa <- exp(log_kappa)
      }
    }
  }
  if (
    !is.numeric(kappa) || length(kappa) != 1L ||
      !is.finite(kappa) || kappa <= 0
  ) {
    invalid_kappa()
  }
  kappa
}

.gllvm_fit_uses_delta <- function(object) {
  if (missing(object) || !is.list(object)) {
    return(FALSE)
  }
  family <- object[["family"]]
  if (is.environment(family)) {
    return(isTRUE(family[["delta"]]))
  }
  if (!is.list(family)) {
    return(FALSE)
  }
  if (isTRUE(family[["delta"]])) {
    return(TRUE)
  }
  any(vapply(
    family,
    function(entry) {
      (is.list(entry) || is.environment(entry)) && isTRUE(entry[["delta"]])
    },
    logical(1)
  ))
}
