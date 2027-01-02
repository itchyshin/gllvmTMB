## Confidence Eye plot for per-species loadings with uncertainty bands.
## Closest published precedent is the site-score uncertainty plot in
## Hoegh & Roberts 2020 (doi:10.1002/ece3.5752), which targets *site*
## scores not species loadings. Their UncertainOrd package is the
## closest neighbour. For species loadings specifically I am not aware
## of an ecology-side precedent — this plot fills the gap.
##
## The Confidence Eye contract (from the project's figure-quality
## doctrine):
##   * pale CI region (geom_rect / geom_linerange with thick alpha)
##   * hollow point estimate (geom_point, shape = 21, fill = "white")
##   * sort options so unreliable entries are visually grouped
##
## ggplot2 is the only viz dependency; no patchwork / cowplot /
## gridExtra needed because we use facet_wrap.

# Shared by the loading plots. Keep match.arg()'s partial matching and
# default-choice behaviour, but give malformed arguments an actionable error.
.gtmb_loading_plot_choice <- function(value, choices, arg) {
  value <- .drop_scalar_dim(value)
  if (is.null(value) || identical(value, choices)) {
    return(choices[[1L]])
  }
  if (
    is.character(value) && is.null(dim(value)) && length(value) == 1L &&
      !is.na(value) && nzchar(value)
  ) {
    matched <- pmatch(value, choices)
    if (!is.na(matched)) {
      return(choices[[matched]])
    }
  }
  cli::cli_abort(c(
    "{.arg {arg}} must be one of {.val {choices}}.",
    ">" = "Pass one supported value for {.arg {arg}}, such as {.val {choices[[1L]]}}."
  ))
}

.gtmb_loading_plot_fit <- function(fit, arg) {
  if (
    !inherits(fit, "gllvmTMB_multi") || !is.list(fit) ||
      is.data.frame(fit) ||
      (!is.null(fit[["report"]]) &&
         (!is.list(fit[["report"]]) || is.data.frame(fit[["report"]])))
  ) {
    cli::cli_abort(c(
      "{.arg {arg}} must be a fitted {.cls gllvmTMB_multi} model or a loading data frame.",
      ">" = "Pass the complete fit returned by {.fn gllvmTMB} or its extracted loading table."
    ))
  }
}

.gtmb_loading_plot_labels <- function(x, n) {
  is.null(dim(x)) && length(x) == n &&
    is.atomic(x) && !anyNA(x)
}

# A one-column matrix column holds one value per row, like a vector.
.gtmb_flatten_columns <- function(df, columns) {
  for (column in intersect(columns, names(df))) {
    values <- df[[column]]
    if (is.atomic(values) && !is.null(dim(values)) && NCOL(values) == 1L) {
      df[[column]] <- as.vector(values)
    }
  }
  df
}

.gtmb_validate_eye_data <- function(df) {
  needed <- c(
    "trait", "axis", "estimate", "se", "lower", "upper", "pinned",
    "loading_scale"
  )
  if (!is.data.frame(df) || !all(needed %in% names(df))) {
    cli::cli_abort(c(
      "Data-frame input must have columns {.code {needed}} (output of {.fn loading_ci}).",
      ">" = "Pass the complete data frame returned by {.fn loading_ci}."
    ))
  }
  df <- .gtmb_flatten_columns(df, needed)
  if (nrow(df) == 0L) {
    cli::cli_abort(c(
      "No loading interval rows to plot.",
      ">" = "Pass a non-empty loading table from {.fn loading_ci}."
    ))
  }
  if (
    anyDuplicated(names(df)) ||
      !.gtmb_loading_plot_labels(df$trait, nrow(df)) ||
      !.gtmb_loading_plot_labels(df$axis, nrow(df))
  ) {
    cli::cli_abort(c(
      "Loading intervals must have unique column names and non-missing trait and axis labels.",
      ">" = "Supply one non-empty trait and axis label per loading row."
    ))
  }
  # 0/1 flags select rows by position unless they are made logical.
  if (is.numeric(df$pinned) && all(df$pinned %in% c(0, 1))) {
    df$pinned <- df$pinned == 1
  }
  if (
    !is.logical(df$pinned) || !is.null(dim(df$pinned)) ||
      length(df$pinned) != nrow(df) || anyNA(df$pinned)
  ) {
    cli::cli_abort(c(
      "The {.code pinned} column must be TRUE/FALSE or 0/1 in every row.",
      ">" = "Use the flags returned by {.fn loading_ci} or {.fn flag_unreliable_loadings}."
    ))
  }
  if (
    !is.numeric(df$estimate) || !is.null(dim(df$estimate)) ||
      length(df$estimate) != nrow(df) || any(!is.finite(df$estimate))
  ) {
    cli::cli_abort(c(
      "Loading estimates must be finite numeric values.",
      ">" = "Pass a loading table with a finite estimate for every plotted row."
    ))
  }

  # Unavailable Wald intervals (including an all-NA column inferred as
  # logical by data.frame()) are valid: the plot then shows points only.
  # A row with a bound that is not finite is drawn as a point without an eye.
  for (column in c("se", "lower", "upper")) {
    values <- df[[column]]
    if (
      !is.null(dim(values)) || length(values) != nrow(df) ||
        !(is.numeric(values) || (is.logical(values) && all(is.na(values))))
    ) {
      cli::cli_abort(c(
        "Loading {.code {column}} values must be numeric or NA.",
        ">" = "Use NA for unavailable uncertainty and numbers for reported intervals."
      ))
    }
  }
  if (
    any(df$se < 0, na.rm = TRUE) ||
      any(is.finite(df$lower) & is.finite(df$upper) & df$lower > df$upper)
  ) {
    cli::cli_abort(c(
      "Loading standard errors must be non-negative and lower bounds cannot exceed upper bounds.",
      ">" = "Check the standard errors and interval endpoints returned by {.fn loading_ci}."
    ))
  }
  if (
    !(is.character(df$loading_scale) || is.factor(df$loading_scale)) ||
      !is.null(dim(df$loading_scale)) || length(df$loading_scale) != nrow(df)
  ) {
    cli::cli_abort(c(
      "Loading intervals must carry one unambiguous {.code loading_scale}.",
      ">" = "Supply a loading table with one recorded scale, either {.val raw} or {.val standardized}."
    ))
  }
  invisible(df)
}

#' Confidence Eye plot for per-species loading uncertainty
#'
#' A bar-and-whisker visualisation of raw or standardised loadings with
#' point estimates and Wald (or other-method) confidence intervals from
#' [loading_ci()]. Default rendering uses the "Confidence Eye" contract:
#' a pale CI region (`geom_linerange`) and a hollow point estimate
#' (`geom_point`, shape = 21, fill white) so the visual weight rests on
#' the uncertainty rather than the point.
#'
#' The closest published precedent for an uncertainty-aware per-species
#' loading display in JSDM is the site-score uncertainty plot of Hoegh
#' & Roberts (2020, doi:10.1002/ece3.5752), but that targets site
#' scores rather than species loadings. To my knowledge no equivalent
#' plot of per-species Lambda uncertainty exists in the ML/TMB JSDM
#' lineage (gllvm, sjSDM, ecoCopula).
#'
#' @param fit A multivariate `gllvmTMB()` fit, OR a data frame already
#'   produced by [loading_ci()] / [flag_unreliable_loadings()].
#' @param level,method,conf_level,loading_scale Forwarded to [loading_ci()] when
#'   `fit` is a fit object. Ignored when `fit` is already a
#'   `loading_ci()` data frame, except that an explicitly supplied
#'   `loading_scale` must match the frame's recorded scale. The y-axis label
#'   reports the displayed scale.
#' @param null_region Optional length-2 numeric drawn as a shaded
#'   "biologically negligible" band so the reader can tell at a glance
#'   which CIs sit outside it. If supplied, also colours points by
#'   reliability via [flag_unreliable_loadings()]. Default `NULL`
#'   (no band drawn).
#' @param sort_by Character, one of `"trait_order"` (the order of the
#'   `trait` factor, the default) or `"magnitude"`. Note `"magnitude"`
#'   applies a single **global** trait ordering keyed by each trait's
#'   largest absolute loading across axes; the shared discrete x-axis
#'   cannot reorder traits within individual facets.
#' @param ylim Optional length-2 numeric vector clipping the y-axis
#'   via `coord_cartesian()`. Useful when one degenerate loading
#'   estimate would otherwise blow out the scale and crush the rest.
#'   Default `NULL` (no clipping).
#'
#' @return A `ggplot` object.
#'
#' @seealso [loading_ci()], [flag_unreliable_loadings()].
#'
#' @examples
#' set.seed(1)
#' # Eight traits measured twice on each of 100 units (e.g. sites).
#' # Odd-numbered traits respond to one latent gradient and even-numbered
#' # traits to another; trait_7 responds only weakly.
#' Lambda <- cbind(c(0.9, 0, 0.7, 0, 0.6, 0, 0.15, 0),
#'                 c(0, 0.9, 0, 0.8, 0, 0.6, 0, 0.5))
#' sim <- simulate_unit_trait(n_units = 100, n_obs_per_unit = 2,
#'                            n_traits = 8, Lambda_B = Lambda,
#'                            psi_B = 0.5, sigma2_eps = 0.3)
#' # Confirmatory fit: odd traits load only on axis 1, even traits only on
#' # axis 2 (see ?loading_ci).
#' M <- confirmatory_lambda(species = levels(sim$data$trait),
#'                          group = rep(c("A", "B"), times = 4), d = 2,
#'                          loads_on = list(A = 1, B = 2),
#'                          anchors = c(NA, NA))
#' fit <- gllvmTMB(value ~ 0 + trait +
#'                   latent(0 + trait | unit, d = 2, unique = TRUE),
#'                 data = sim$data, trait = "trait", unit = "unit",
#'                 lambda_constraint = list(unit = M))
#'
#' if (requireNamespace("ggplot2", quietly = TRUE)) {
#'   # One panel per latent axis. Each hollow point is an estimated loading
#'   # and the shaded "eye" around it is its 95% interval; grey points are
#'   # loadings fixed at zero. The grey band marks negligible loadings
#'   # (-0.1 to 0.1): red eyes reach into it, green eyes stay clear of it.
#'   print(plot_loadings_confidence_eye(fit, level = "unit",
#'                                      null_region = c(-0.1, 0.1)))
#'
#'   # The plot also takes a loading_ci() table: here the standardized
#'   # loadings, with traits ordered by their largest loading.
#'   ci_std <- loading_ci(fit, loading_scale = "standardized")
#'   print(plot_loadings_confidence_eye(ci_std, sort_by = "magnitude"))
#' }
#'
#' @export
plot_loadings_confidence_eye <- function(fit,
                                         level       = "unit",
                                         method      = "wald",
                                         conf_level  = 0.95,
                                         null_region = NULL,
                                         sort_by     = c("trait_order", "magnitude"),
                                         ylim        = NULL,
                                         loading_scale = NULL) {

  if (!requireNamespace("ggplot2", quietly = TRUE)) {
    cli::cli_abort(c(
      "{.pkg ggplot2} is required for {.fn plot_loadings_confidence_eye}.",
      ">" = "Run {.code install.packages(\"ggplot2\")} and try again."
    ))
  }

  if (missing(fit)) {
    cli::cli_abort(c(
      "{.arg fit} is required.",
      ">" = "Pass a fitted model or the data frame returned by {.fn loading_ci}."
    ))
  }
  sort_by <- .gtmb_loading_plot_choice(
    sort_by, c("trait_order", "magnitude"), "sort_by"
  )
  if (!is.null(loading_scale)) {
    loading_scale <- .gtmb_loading_plot_choice(
      loading_scale, c("raw", "standardized"), "loading_scale"
    )
  }
  conf_level <- .drop_scalar_dim(conf_level)
  # For a loading table, `conf_level` is only quoted in the `null_region` subtitle.
  if (
    (!is.data.frame(fit) || !is.null(null_region)) &&
      (!is.numeric(conf_level) || !is.null(dim(conf_level)) ||
         length(conf_level) != 1L || !is.finite(conf_level) ||
         conf_level <= 0 || conf_level >= 1)
  ) {
    cli::cli_abort(c(
      "{.arg conf_level} must be one finite number strictly between 0 and 1.",
      ">" = "Pass {.code conf_level = 0.95} for 95% confidence intervals."
    ))
  }
  if (is.numeric(null_region)) null_region <- as.vector(null_region)
  if (!is.null(null_region) &&
      (!is.numeric(null_region) || length(null_region) != 2L || any(!is.finite(null_region)) ||
       null_region[[1L]] > null_region[[2L]])) {
    cli::cli_abort(c(
      "{.arg null_region} must be a length-2 finite numeric vector, e.g. {.code c(-0.1, 0.1)}.",
      ">" = "Pass the lower endpoint first, or use {.code null_region = NULL} to omit the band."
    ))
  }
  # An NA limit is taken from the data by ggplot2.
  if (is.atomic(ylim) && !is.null(ylim)) ylim <- as.vector(ylim)
  if (!is.null(ylim) &&
      (!(is.numeric(ylim) || (is.logical(ylim) && all(is.na(ylim)))) ||
       length(ylim) != 2L || isTRUE(ylim[[1L]] >= ylim[[2L]]))) {
    cli::cli_abort(c(
      "{.arg ylim} must be two numeric limits in increasing order; NA leaves one to the data.",
      ">" = "Pass {.code ylim = c(-1, 1)} or leave {.arg ylim} as NULL."
    ))
  }

  if (is.data.frame(fit)) {
    df <- fit
  } else {
    .gtmb_loading_plot_fit(fit, "fit")
    # level names a covariance component; conf_level is the probability.
    # Leave defaults, supported aliases and method-specific checks to loading_ci().
    for (arg in c("level", "method")) {
      value <- if (arg == "level") level else method
      if (is.null(value)) {
        next
      }
      if (
        !is.character(value) || !is.null(dim(value)) ||
          length(value) != 1L || is.na(value) || !nzchar(trimws(value))
      ) {
        cli::cli_abort(c(
          "{.arg {arg}} must be one non-missing character value.",
          ">" = "Pass a covariance level and method supported by {.fn loading_ci}, such as {.code level = \"unit\"} and {.code method = \"wald\"}."
        ))
      }
    }
    df <- if (!is.null(null_region)) {
      flag_unreliable_loadings(fit, null_region = null_region,
                               level = level, method = method,
                               conf_level = conf_level,
                               loading_scale = loading_scale)
    } else {
      loading_ci(
        fit,
        level = level,
        method = method,
        conf_level = conf_level,
        loading_scale = loading_scale
      )
    }
  }

  df <- .gtmb_validate_eye_data(df)
  scale_values <- unique(as.character(df$loading_scale))
  scale_values <- scale_values[!is.na(scale_values)]
  if (is.data.frame(fit) && !is.null(loading_scale) &&
      (length(scale_values) != 1L || !identical(loading_scale, scale_values))) {
    cli::cli_abort(c(
      "{.arg loading_scale} must match the scale recorded in the data frame.",
      ">" = "Omit {.arg loading_scale} or pass the scale recorded by {.fn loading_ci}."
    ))
  }
  if (length(scale_values) != 1L ||
      !scale_values %in% c("raw", "standardized")) {
    cli::cli_abort(c(
      "Loading intervals must carry one unambiguous {.code loading_scale}.",
      ">" = "Pass intervals recorded on one scale, either {.val raw} or {.val standardized}."
    ))
  }
  displayed_scale <- scale_values[[1L]]

  ## When we received a data frame as input but null_region is specified,
  ## annotate reliability post-hoc.
  if (!is.null(null_region) && !"unreliable" %in% names(df))
    df <- flag_unreliable_loadings(df, null_region = null_region)

  ## ---- CI-availability gate: refuse to draw eyes when no bounds ----
  ## The fallback ("Hessian non-PD; CIs unavailable. Hollow points only.")
  ## must trigger ONLY when no usable CI is in the input — not whenever
  ## the underlying fit was non-PD. The profile path (`loading_ci(method
  ## = "profile")`) bypasses the pdHess gate and produces valid CIs even
  ## on a non-PD fit, but still labels them `pd_hessian = FALSE` to
  ## reflect the fit's status faithfully. Gating on `pd_hessian` alone
  ## therefore mis-classifies profile CIs as unavailable. Drive the
  ## decision from the data instead: if any non-pinned row has a finite
  ## (lower, upper) pair, draw eyes.
  free_rows <- !df$pinned
  has_any_ci <- any(
    is.finite(df$lower[free_rows]) & is.finite(df$upper[free_rows])
  )
  pd_failure <- !has_any_ci

  ## Sorting per facet
  if (sort_by == "magnitude") {
    df <- df[order(df$axis, -abs(df$estimate)), ]
    df$trait <- factor(df$trait,
                       levels = unique(df$trait[order(-abs(df$estimate))]))
  }

  ## Colour: pinned (grey), CI overlaps null (red), CI excludes null
  ## (green), or "estimated" (blue) when no null_region was supplied.
  ##
  ## NOTE: the earlier draft used `isTRUE(df$unreliable)` /
  ## `is.null(df$unreliable)` inside the ifelse chain — both are
  ## scalar-only checks; on a vector `isTRUE(...)` is always FALSE and
  ## the whole chain fell through to "CI excludes null" so everything
  ## non-pinned rendered the same green colour. Vectorised replacement:
  has_unreliable <- "unreliable" %in% names(df) &&
                    !is.null(df$unreliable) &&
                    length(df$unreliable) == nrow(df)
  rel <- rep("estimated", nrow(df))
  if (has_unreliable) {
    rel[df$unreliable %in% TRUE]  <- "CI overlaps null"
    rel[df$unreliable %in% FALSE] <- "CI excludes null"
  }
  rel[df$pinned] <- "pinned"     # pinned wins last so NA unreliable on
                                 # pinned rows is classified correctly
  df$.reliability <- factor(
    rel,
    levels = c("pinned", "CI overlaps null", "CI excludes null", "estimated")
  )

  fill_pal <- c(
    "pinned"           = "grey50",
    "CI overlaps null" = "#d6604d",
    "CI excludes null" = "#1b7837",
    "estimated"        = "#377eb8"
  )

  ## ---- Eye polygons (lens shapes), grouped by axis facet ----
  ## Skip entirely when the fit's Hessian was non-PD; the CIs are NA
  ## and any polygon would be a fabrication.
  ## A data-frame input may carry a character `trait` (data.frame defaults to
  ## stringsAsFactors = FALSE); coerce to a factor so as.integer() gives real
  ## x-positions and the axis gets labels (#600).
  if (!is.factor(df$trait)) df$trait <- factor(df$trait)
  df$.x_pos <- as.integer(df$trait)
  eye_df <- NULL
  if (!pd_failure) {
    ## Build the polygon coordinates inside each axis facet separately so
    ## the x_pos integer encoding is panel-local (matches ggplot's
    ## facet-wise discrete x scale).
    eye_list <- lapply(split(df, df$axis, drop = TRUE), function(d_axis) {
      poly <- .eye_polygon_df(d_axis, x_pos = d_axis$.x_pos, width_max = 0.70)
      if (nrow(poly) == 0L) return(NULL)
      ## Attach reliability + axis labels to each polygon row so colour
      ## and facet aesthetics resolve.
      poly$.reliability <- d_axis$.reliability[poly$.id]
      poly$axis         <- d_axis$axis[poly$.id]
      poly$.gid         <- paste(as.character(poly$axis), poly$.id, sep = ".")
      poly
    })
    eye_df <- do.call(rbind, eye_list[!vapply(eye_list, is.null, logical(1))])
  }

  g <- ggplot2::ggplot(df, ggplot2::aes(x = .data$.x_pos, y = .data$estimate))

  if (!is.null(null_region))
    ## Single-row data so exactly ONE band is drawn; inheriting `df` drew one
    ## rectangle per row and stacked alpha to near-opaque (#601).
    g <- g + ggplot2::geom_rect(
      data = data.frame(.x = 1),
      xmin = -Inf, xmax = Inf,
      ymin = null_region[1], ymax = null_region[2],
      fill = "grey85", alpha = 0.25, colour = NA,
      inherit.aes = FALSE
    )

  g <- g + ggplot2::geom_hline(yintercept = 0, linewidth = 0.3,
                               colour = "grey40")

  ## Eyes only when we have a PD Hessian
  if (!is.null(eye_df) && nrow(eye_df) > 0L)
    g <- g + ggplot2::geom_polygon(
      data = eye_df,
      mapping = ggplot2::aes(x = .data$x, y = .data$y,
                             group = .data$.gid,
                             fill  = .data$.reliability),
      colour = NA, alpha = 0.35, inherit.aes = FALSE
    )

  g <- g +
    ggplot2::geom_point(
      ggplot2::aes(colour = .data$.reliability),
      shape = 21, fill = "white", size = 2, stroke = 0.9
    ) +
    ## Show the legend via colour (geom_point) so it remains visible
    ## even when no polygons are drawn (pd_failure case). Drop the
    ## fill legend (geom_polygon) to avoid duplicate keys.
    ggplot2::scale_fill_manual(values = fill_pal, name = NULL,
                               drop = FALSE, guide = "none") +
    ggplot2::scale_colour_manual(values = fill_pal, name = NULL,
                                 drop = FALSE) +
    ggplot2::scale_x_continuous(
      breaks = seq_len(nlevels(df$trait)),
      labels = levels(df$trait)
    ) +
    ggplot2::facet_wrap(~ .data$axis, scales = "free_x") +
    (if (!is.null(ylim) && length(ylim) == 2L)
       ggplot2::coord_cartesian(ylim = ylim)
     else ggplot2::coord_cartesian()) +
    ggplot2::theme_minimal() +
    ggplot2::theme(
      axis.text.x      = ggplot2::element_text(angle = 60, hjust = 1, size = 7),
      panel.grid.minor = ggplot2::element_blank()
    ) +
    ggplot2::labs(
      x = NULL,
      y = if (identical(displayed_scale, "standardized")) {
        expression(hat(rho))
      } else {
        expression(hat(Lambda))
      },
      title = if (identical(displayed_scale, "standardized")) {
        "Standardized loading estimates with confidence eyes"
      } else {
        "Raw loading estimates with confidence eyes"
      },
      subtitle = if (pd_failure)
        "Hessian non-PD; CIs unavailable (`?loading_ci`). Hollow points only."
      else if (!is.null(null_region))
        sprintf("Eye: pale lens = %.0f%% CI; hollow point = estimate. Band (%.2f, %.2f) = biologically negligible.",
                100 * conf_level, null_region[1], null_region[2])
      else NULL
    )

  g
}
