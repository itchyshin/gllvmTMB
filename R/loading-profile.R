## Profile-likelihood machinery for individual entries of the loading
## matrix Lambda. Self-contained worker + tidy data.frame return so
## the result can be fed both into `loading_ci(method = "profile")`
## (which inverts the LR curve to get CIs) and into the `plot()`
## S3 method (which visualises the U-shape).
##
## Design borrows drmTMB's `R/profile.R` pattern (specifically
## `drm_profile_curve()` + `plot.profile.drmTMB()`):
##   * Curve data is a long data.frame with one row per (entry, grid
##     point), columns: trait, axis, profile_value, objective,
##     delta_deviance, estimate, ...
##   * The data.frame inherits class `profile_loadings` so dispatch to
##     `plot()` picks up the LR-curve drawing.
##   * Inverting the curve to CI bounds uses bracket-then-bisect via
##     `stats::uniroot()` on the deviance threshold; if the bracket
##     doesn't span the chisq crit value, the bound is reported NA.
##
## Stage 1 of the multi-stage profile-CI framework. Stages 2-3 will
## unify this with `confint.gllvmTMB_multi()` and extend to ICC /
## variance partitions. See `~/.claude/memory/MEMORY.md` "Profile-CI
## unified framework" task group for the staged plan.

#' Profile-likelihood curve(s) for entries of the loading matrix
#'
#' For each requested entry `(i, k)` of `Lambda_<level>`, refit the
#' model with that entry pinned to a grid of values and return the
#' resulting log-likelihood curve. The output is a long data.frame
#' with class `profile_loadings`; pass it to [plot()] to visualise the
#' classic LR U-shape, or to [loading_ci()] (via `method = "profile"`)
#' to invert the curve and get CIs that do NOT depend on the fit's
#' Hessian being positive-definite.
#'
#' Each refit is the fitted model with one loading held fixed: it keeps the
#' fit's grouping columns (`unit`, `unit_obs`, `cluster`), family, `REML`
#' setting and `control`, so the curve is on the same objective as the fit.
#' For a ridged fit (`gllvmTMBcontrol(loading_ridge = )`) that objective is
#' the penalised one the fit optimised, with the penalty on the held loading
#' added back; the curve then bottoms out at the fitted loading, but it is a
#' penalised (MAP) curve and not a plain likelihood-ratio curve. A refit that
#' fails is reported with a warning giving how many failed and the first error.
#'
#' This is **expensive**: each entry requires `n_grid` partial refits,
#' so a 20-species 2-factor fit at default `n_grid = 11` is ~440 fits.
#' For binary probit at the scale of this article's fixture, expect
#' minutes. Use `entries` to restrict to a subset when iterating.
#'
#' @param fit A confirmatory `gllvmTMB()` multi-trait fit.
#' @param level Which loading matrix: `"unit"` (default) or
#'   `"unit_obs"`. Legacy `"B"`/`"W"` accepted with deprecation.
#' @param entries Optional matrix or data.frame of `(i, k)` index
#'   pairs specifying which Lambda entries to profile. Default `NULL`
#'   profiles every entry that is NOT pinned (i.e. every free entry
#'   the data informs), so pinned entries are skipped. An explicit
#'   selector that names a pinned or engine-fixed entry is an error.
#' @param n_grid Integer; number of grid points per entry. Default 11.
#' @param grid_extent Numeric; total grid width as a multiple of a
#'   robust scale estimate of the loading (default 6 — i.e. estimate
#'   ± 3 scale units on each side). At pdHess-OK fits the scale is
#'   the Wald SE; otherwise a heuristic based on `|Lambda|/2 + 0.5`.
#' @param conf_level Confidence level for the eventual CI inversion;
#'   stored on the output for downstream consumers.
#'
#' @return A data.frame of class `profile_loadings` with columns:
#'   `trait`, `axis`, `i`, `k`, `profile_value`, `objective`
#'   (the negative log-likelihood evaluated at that value),
#'   `delta_deviance` (= 2 * (objective - reference), where the reference is
#'   the fitted model's objective, or the lowest grid objective if a refit
#'   beats it),
#'   `estimate`, `conf_level`. Pinned entries do not appear in the
#'   output.
#'
#' @seealso [loading_ci()] for the inverted-CI version,
#'   [plot.profile_loadings()] for the U-shape visualisation.
#'
#' @examples
#' set.seed(9)
#' # Four traits measured twice on each of 100 units (e.g. sites).
#' # Traits 1-3 respond to one latent gradient; trait_4 does not.
#' sim <- simulate_unit_trait(n_units = 100, n_obs_per_unit = 2,
#'                            n_traits = 4,
#'                            Lambda_B = matrix(c(0.9, 0.7, 0.5, 0)),
#'                            sigma2_eps = 0.3)
#' # One latent axis, loadings only (unique = FALSE): in these data the
#' # gradient is the only source of unit-to-unit differences. The
#' # confirmatory hypothesis fixes trait_4's loading at zero.
#' M <- matrix(c(NA, NA, NA, 0), ncol = 1)
#' fit <- gllvmTMB(value ~ 0 + trait +
#'                   latent(0 + trait | unit, d = 1, unique = FALSE),
#'                 data = sim$data, trait = "trait", unit = "unit",
#'                 lambda_constraint = list(unit = M))
#'
#' # Profile trait_2's loading (row 2, column 1 of the loading matrix):
#' # the model is refitted with that loading held at each of 7 values.
#' pf <- loading_profile(fit, level = "unit", entries = cbind(2, 1),
#'                       n_grid = 7)
#' pf[, c("trait", "profile_value", "delta_deviance")]
#'
#' # Values whose delta_deviance stays below qchisq(0.95, 1) = 3.84 form
#' # the 95% profile interval. Compare with the Wald interval:
#' loading_ci(fit)[2, c("trait", "estimate", "lower", "upper")]
#'
#' if (requireNamespace("ggplot2", quietly = TRUE)) {
#'   # The dip of the curve is the estimate; the dashed lines mark where it
#'   # crosses the dotted 3.84 line, i.e. the 95% profile interval.
#'   plot(pf)
#' }
#'
#' @export
loading_profile <- function(fit,
                            level       = "unit",
                            entries     = NULL,
                            n_grid      = 11L,
                            grid_extent = 6,
                            conf_level  = 0.95) {

  if (!inherits(fit, "gllvmTMB_multi") || !is.list(fit))
    cli::cli_abort(c(
      "{.code fit} must be a multi-trait {.fun gllvmTMB} fit.",
      ">" = "Use a fitted multivariate gllvmTMB model."
    ))
  .temporal_assert_no_iid_inference(fit, "loading_profile")
  .gllvmTMB_mspl_assert_inference(fit, "loading_profile")
  .gllvmTMB_require_unweighted_inference(fit, "loading_profile")
  level <- .loading_choice(level, c("unit", "unit_obs", "B", "W"), "level")
  .loading_check_conf_level(conf_level)
  .loading_check_count(n_grid, "n_grid", minimum = 3L)
  if (!.loading_finite_scalar(grid_extent) || grid_extent <= 0)
    cli::cli_abort(c(
      "{.arg grid_extent} must be a single finite positive number.",
      ">" = "Use a positive grid width such as {.code grid_extent = 6}."
    ))
  internal_level <- .normalise_level(level, arg_name = "level")
  lam_name <- paste0("Lambda_", internal_level)
  inputs <- .loading_fit_matrix(fit, internal_level, "profile")
  Lambda <- inputs[["Lambda"]]
  n_traits <- nrow(Lambda)
  K        <- ncol(Lambda)
  M_user <- inputs[["M"]]

  ## Trait/axis names (same fallback chain as loading_ci)
  labels <- .loading_labels(fit, Lambda, M_user)
  axis_names <- labels[["axis"]]
  trait_names <- labels[["trait"]]

  ## Identify pinned entries (those have nothing to profile)
  is_pinned <- if (is.null(M_user))
    matrix(FALSE, n_traits, K) else !is.na(M_user)

  ## Engine pins the strict-upper-triangle of the first d rows
  for (i in seq_len(min(n_traits, K)))
    for (j in seq_len(K))
      if (j > i) is_pinned[i, j] <- TRUE

  ## Resolve which entries to profile
  if (is.null(entries)) {
    free_idx <- which(!is_pinned, arr.ind = TRUE)
  } else {
    if ((!is.matrix(entries) && !is.data.frame(entries)) || ncol(entries) != 2L)
      cli::cli_abort(c(
        "{.arg entries} must be a 2-column matrix or data.frame of (i, k).",
        ">" = "Use one row per loading, with trait index first and axis index second."
      ))
    if (is.data.frame(entries) && !all(vapply(entries, function(v)
        is.numeric(v) && is.null(dim(v)), logical(1))))
      cli::cli_abort(c(
        "{.arg entries} must contain finite integer indices.",
        ">" = "Use two numeric columns of one-based trait and axis indices."
      ))
    free_idx <- as.matrix(entries)
    if (!is.numeric(free_idx) || any(!is.finite(free_idx)) ||
        any(free_idx != floor(free_idx)) || any(free_idx < 1) ||
        any(free_idx[, 1L] > n_traits) || any(free_idx[, 2L] > K))
      cli::cli_abort(c(
        "{.arg entries} must contain finite integer indices within the loading dimensions.",
        ">" = "Use trait indices from 1 to {n_traits} and axis indices from 1 to {K}."
      ))
    storage.mode(free_idx) <- "integer"
    ## An explicit selector must name a free loading. Refitting a pinned or
    ## engine-fixed entry would replace its constraint with each grid value
    ## and profile a different model.
    hit <- is_pinned[free_idx]
    if (any(hit)) {
      bad <- paste0("(", free_idx[hit, 1L], ", ", free_idx[hit, 2L], ")")
      cli::cli_abort(c(
        "{.arg entries} selects {length(bad)} fixed loading{?s}: {bad}.",
        "i" = "Fixed loadings (pinned by {.code lambda_constraint} or the engine's upper-triangle zeros) have nothing to profile.",
        ">" = "Drop those rows from {.arg entries}, or leave {.arg entries} as {.code NULL} to profile every free loading."
      ), class = "gllvmTMB_loading_profile_fixed_entry")
    }
  }
  if (nrow(free_idx) == 0L)
    cli::cli_abort(c(
      "No free entries to profile.",
      ">" = "Select at least one free loading or check the fitted constraints."
    ))

  ## Per-entry scale for grid: Wald SE if available, else heuristic
  ## proportional to |estimate|. The heuristic is generous (so the
  ## grid usually brackets the LR crit on both sides).
  pd_ok <- .loading_pd_ok(fit)
  if (pd_ok) {
    .loading_check_vcov(fit)
    se_info  <- .lambda_se_at_mle(fit, internal_level)
    se_mat   <- se_info[["se_lambda"]]
    if (!is.matrix(se_mat) || !is.numeric(se_mat) ||
        !identical(dim(se_mat), dim(Lambda)))
      cli::cli_abort(c(
        "Profile loading standard errors must match the loading dimensions.",
        ">" = "Check the loading Jacobian and fixed-parameter covariance."
      ))
    ## An unavailable or zero SE cannot define a nondegenerate grid.
    bad_scale <- !is.finite(se_mat) | se_mat <= 0
    se_mat[bad_scale] <- abs(Lambda[bad_scale]) / 2 + 0.5
  } else {
    se_mat <- abs(Lambda) / 2 + 0.5
  }
  half_width <- grid_extent / 2 * se_mat[free_idx]
  centres <- Lambda[free_idx]
  if (any(!is.finite(half_width)) || any(half_width <= 0) ||
      any(!is.finite(centres - half_width)) || any(!is.finite(centres + half_width)) ||
      any(centres - half_width >= centres) || any(centres + half_width <= centres))
    cli::cli_abort(c(
      "Profile grid endpoints must be finite and distinct and strictly bracket the estimate.",
      ">" = "Choose a representable grid_extent and check the loading scale."
    ))

  full_formula <- .reconstruct_multi_formula(fit)
  arg_canon <- if (internal_level == "B") "unit" else "unit_obs"

  ## Every refit is the fitted model with one loading held fixed, so it takes
  ## the same arguments bootstrap_Sigma() refits with: grouping columns
  ## (unit_obs, cluster), family, REML, control (incl. loading_ridge), phylo
  ## correlation and SPDE mesh (#594, #1584, #1393). Only lambda_constraint
  ## changes per grid point.
  refit_args <- .bootstrap_refit_args(fit, "loading_profile")

  ## A ridged fit minimises the likelihood plus 0.5 * sum(theta^2) / tau^2 over
  ## its FREE ordinary loadings. The held loading is not free in a refit, so
  ## its share of the penalty is added back to put every grid point on the
  ## objective the fit itself optimised.
  ridge_tau <- fit$aghq$ridge_tau %||% Inf
  ridged <- isTRUE(fit$aghq$penalised) ||
    (is.numeric(ridge_tau) && length(ridge_tau) == 1L &&
       is.finite(ridge_tau) && ridge_tau > 0)
  ridge_on_held <- ridged && internal_level == "B" &&
    .gllvmTMB_loading_ridge_applies(ridge_tau, names(fit$opt$par))

  ## Refit failures: how many and the first reason, reset for each entry.
  failed <- new.env(parent = emptyenv())
  failed$n <- 0L
  failed$first <- NULL
  note_failure <- function(reason) {
    failed$n <- failed$n + 1L
    if (is.null(failed$first)) failed$first <- reason
    NA_real_
  }

  ## One worker: refit with one entry pinned at value c, return the objective.
  obj_at <- function(i, k, c) {
    M_test <- matrix(NA_real_, n_traits, K)
    if (!is.null(M_user)) {                # preserve other user pins
      M_test <- M_user
      M_test[i, k] <- c
    } else {
      M_test[i, k] <- c
    }
    lc_test <- stats::setNames(list(M_test), arg_canon)
    ## Preserve pins at the OTHER tier so its loadings are not re-estimated up
    ## to an unidentified rotation (#613). fit$lambda_constraint is keyed by the
    ## internal B/W name; translate to the public unit/unit_obs key.
    other_internal <- if (internal_level == "B") "W" else "B"
    if (!is.null(fit[["lambda_constraint"]][[other_internal]])) {
      other_canon <- if (other_internal == "B") "unit" else "unit_obs"
      lc_test[[other_canon]] <- fit[["lambda_constraint"]][[other_internal]]
    }
    call_args <- c(list(formula = full_formula, data = fit[["data"]]), refit_args)
    call_args$lambda_constraint <- lc_test
    ## The rebuilt formula uses the rr()/diag() keywords; the notices about
    ## them are about syntax the caller did not write. The fit being profiled
    ## has already warned about exact copies of rows.
    fit_test <- tryCatch(
      .gllvmTMB_no_copy_warning(suppressMessages(do.call(gllvmTMB, call_args))),
      error = function(e) e
    )
    if (inherits(fit_test, "error"))
      return(note_failure(.bootstrap_failure_reason(fit_test)))
    convergence <- fit_test[["opt"]][["convergence"]]
    if (!.loading_finite_scalar(convergence) || convergence != 0L)
      return(note_failure(paste0("the optimiser did not converge (code ",
                                 paste(convergence, collapse = ", "), ")")))
    if (ridged) {
      nll <- fit_test[["objective_components"]][["optimization_nll"]]
      if (!.loading_finite_scalar(nll))
        return(note_failure("the penalised objective was not available"))
      if (ridge_on_held) nll <- nll + 0.5 * c^2 / ridge_tau^2
    } else {
      nll <- tryCatch(-as.numeric(stats::logLik(fit_test)),
                      error = function(e) NA_real_)
    }
    if (!.loading_finite_scalar(nll))
      return(note_failure("the refit objective was not finite"))
    nll
  }

  ## The fitted model's own objective, on the same scale the worker returns:
  ## the penalised optimisation NLL for a ridged fit, else -logLik.
  fit_obj <- tryCatch({
    v <- if (ridged) fit[["objective_components"]][["optimization_nll"]]
         else -as.numeric(stats::logLik(fit))
    if (.loading_finite_scalar(v)) as.numeric(v) else NA_real_
  }, error = function(e) NA_real_)

  ## Build curve for each entry
  out_list <- vector("list", nrow(free_idx))
  for (r in seq_len(nrow(free_idx))) {
    ## unname(): a named scalar makes data.frame() warn about row names.
    i <- unname(free_idx[r, 1L]); k <- unname(free_idx[r, 2L])
    est <- Lambda[i, k]
    sc  <- se_mat[i, k]
    grid_lo <- est - grid_extent / 2 * sc
    grid_hi <- est + grid_extent / 2 * sc
    pv  <- seq(grid_lo, grid_hi, length.out = n_grid)
    failed$n <- 0L; failed$first <- NULL
    obj <- vapply(pv, function(c) obj_at(i, k, c), numeric(1))
    if (failed$n > 0L) {
      cli::cli_warn(c(
        "{failed$n} of {n_grid} profile refit{?s} failed for {.val {trait_names[i]}} / {.val {axis_names[k]}}.",
        "i" = "First failure: {failed$first}",
        "i" = if (all(is.na(obj)))
          "No grid point has a finite objective, so this curve is all {.code NA}."
      ))
    }
    obj_min <- if (all(is.na(obj))) NA_real_ else min(obj, na.rm = TRUE)
    ## Measure the curve from the fitted objective, not from the lowest
    ## sampled grid point: a grid that skips the estimate (e.g. an even
    ## n_grid) would otherwise shift every deviance down. If a refit beats
    ## the fit's own objective, fall back to that lower value so deviances
    ## stay non-negative.
    obj_ref <- if (is.finite(fit_obj)) min(fit_obj, obj_min, na.rm = TRUE) else obj_min
    out_list[[r]] <- data.frame(
      trait          = trait_names[i],
      axis           = axis_names[k],
      i              = i,
      k              = k,
      profile_value  = pv,
      objective      = obj,
      delta_deviance = 2 * (obj - obj_ref),
      estimate       = est,
      conf_level     = conf_level,
      stringsAsFactors = FALSE
    )
  }
  out <- do.call(rbind, out_list)
  out$trait <- factor(out$trait, levels = trait_names)
  out$axis  <- factor(out$axis,  levels = axis_names)
  class(out) <- c("profile_loadings", class(out))
  attr(out, "lam_name")   <- lam_name
  attr(out, "n_grid")     <- n_grid
  attr(out, "conf_level") <- conf_level
  out
}


#' Invert a `profile_loadings` curve to CI bounds
#'
#' Per-entry, find the parameter values where the delta-deviance
#' crosses the chisq critical value `qchisq(conf_level, df = 1)`.
#' Uses linear interpolation between the two grid points straddling
#' the threshold; if no grid point on a side exceeds the threshold,
#' the bound is `NA` (grid too narrow — re-call with larger
#' `grid_extent`).
#'
#' @param x A `profile_loadings` data.frame from `loading_profile()`.
#'
#' @return A data.frame with columns `trait`, `axis`, `estimate`,
#'   `lower`, `upper`, `ci_status` (= `"profile"` on success or
#'   `"interval_unavailable"` if the grid didn't bracket).
#'
#' @keywords internal
#' @noRd
.invert_profile_loadings <- function(x) {
  conf_level <- .loading_profile_level(x)
  cutoff <- stats::qchisq(conf_level, df = 1L)

  ## Per-entry interpolation
  key <- paste(x$i, x$k, sep = ":")
  splits <- split(x, key)
  out <- lapply(splits, function(d) {
    d <- d[order(d$profile_value), ]
    est <- d$estimate[1L]                # original Lambda value
    pv  <- d$profile_value
    dv  <- d$delta_deviance
    ## Use the PROFILE MINIMUM as the reference point for splitting
    ## the curve into left/right halves. Critical detail: the original
    ## fit's Lambda estimate is the maximum of the JOINT likelihood; on
    ## the per-entry profile (where nuisance parameters re-optimize),
    ## the minimum can lie elsewhere. Splitting at the original estimate
    ## then produces wrong bounds (e.g. lower > estimate). Splitting at
    ## the profile minimum gives the correct CI.
    objective <- d[["objective"]]
    available <- is.finite(objective) & is.finite(dv)
    objective[!available] <- NA_real_
    dv[!available] <- NA_real_
    min_idx <- which.min(objective)
    if (length(min_idx) == 0L || !is.finite(objective[min_idx]))
      return(data.frame(
        trait = d$trait[1L], axis = d$axis[1L],
        i = d$i[1L], k = d$k[1L],
        estimate = est, lower = NA_real_, upper = NA_real_,
        ci_status = "interval_unavailable_no_minimum",
        stringsAsFactors = FALSE
      ))
    profile_mle <- pv[min_idx]
    left  <- which(pv < profile_mle & is.finite(dv) & dv > cutoff)
    right <- which(pv > profile_mle & is.finite(dv) & dv > cutoff)
    lower <- if (length(left) > 0L) {
      ## Interpolate between the rightmost left-out point and its successor
      lo <- max(left)
      if (lo + 1L > length(pv)) NA_real_ else {
        x0 <- pv[lo]; x1 <- pv[lo + 1L]
        y0 <- dv[lo]; y1 <- dv[lo + 1L]
        ## Interpolate only across a true crossing: the inner point must
        ## sit at or below the cutoff, else the grid is too coarse here.
        if (!is.finite(y0) || !is.finite(y1) || y1 - y0 == 0 || y1 > cutoff)
          NA_real_
        else x0 + (cutoff - y0) * (x1 - x0) / (y1 - y0)
      }
    } else NA_real_
    upper <- if (length(right) > 0L) {
      hi <- min(right)
      if (hi - 1L < 1L) NA_real_ else {
        x0 <- pv[hi - 1L]; x1 <- pv[hi]
        y0 <- dv[hi - 1L]; y1 <- dv[hi]
        if (!is.finite(y0) || !is.finite(y1) || y1 - y0 == 0 || y0 > cutoff)
          NA_real_
        else x0 + (cutoff - y0) * (x1 - x0) / (y1 - y0)
      }
    } else NA_real_
    data.frame(
      trait     = d$trait[1L],
      axis      = d$axis[1L],
      i         = d$i[1L],
      k         = d$k[1L],
      estimate  = est,
      lower     = lower,
      upper     = upper,
      ci_status = if (is.finite(lower) && is.finite(upper)) "profile"
                  else "interval_unavailable",
      stringsAsFactors = FALSE
    )
  })
  do.call(rbind, out)
}

## Both inversion and plotting require a single confidence level and a
## well-formed grid. Failed refits are represented by missing objectives.
.loading_profile_level <- function(x) {
  if (!inherits(x, "profile_loadings") || !is.data.frame(x))
    cli::cli_abort(c(
      "{.code x} must be a {.cls profile_loadings} object.",
      ">" = "Use the result of loading_profile()."
    ))
  required <- c("trait", "axis", "i", "k", "profile_value", "objective",
                "delta_deviance", "estimate")
  if (!nrow(x) || !all(required %in% names(x)) || anyDuplicated(names(x)))
    cli::cli_abort(c(
      "A nonempty loading profile with all required columns is required.",
      ">" = "Use the complete profile_loadings table returned by loading_profile()."
    ))
  level_col <- x[["conf_level"]]
  conf_level <- attr(x, "conf_level", exact = TRUE)
  if (is.null(conf_level) && !is.null(level_col) && is.null(dim(level_col)))
    conf_level <- unique(level_col)
  .loading_check_conf_level(conf_level)
  if (!is.null(level_col) && (!is.numeric(level_col) || !is.null(dim(level_col)) ||
      any(!is.finite(level_col)) || any(level_col != conf_level)))
    cli::cli_abort(c(
      "Profile conf_level values must agree with the stored confidence level.",
      ">" = "Use a profile computed at one confidence level."
    ))
  numeric_cols <- c("i", "k", "profile_value", "objective", "delta_deviance", "estimate")
  if (!all(vapply(x[numeric_cols], function(v) is.numeric(v) && is.null(dim(v)), logical(1))) ||
      any(!is.finite(x[["profile_value"]])) || any(!is.finite(x[["estimate"]])) ||
      any(!is.finite(x[["i"]])) || any(!is.finite(x[["k"]])) ||
      any(x[["i"]] < 1 | x[["i"]] != floor(x[["i"]])) ||
      any(x[["k"]] < 1 | x[["k"]] != floor(x[["k"]])) ||
      anyNA(x[["trait"]]) || anyNA(x[["axis"]]))
    cli::cli_abort(c(
      "Profile columns must contain numeric curves, finite estimates and grid values, and positive integer indices.",
      ">" = "Check the profile table and retain the original one-based loading indices."
    ))
  conf_level
}


#' Plot a profile_loadings object (LR U-shape per entry)
#'
#' S3 method dispatched from `plot()`. Draws the delta-deviance curve
#' per entry, the chisq cutoff as a dotted horizontal line, the MLE
#' as a grey vertical line, and (optionally) the inverted CI bounds
#' as dashed verticals.
#'
#' Design borrowed from drmTMB's `plot.profile.drmTMB()`.
#'
#' @param x A `profile_loadings` data.frame from `loading_profile()`.
#' @param interval Logical; draw inverted CI bounds (default `TRUE`).
#' @param ... Reserved for future options.
#'
#' @return A `ggplot` object.
#'
#' @export
plot.profile_loadings <- function(x, interval = TRUE, ...) {
  if (!is.logical(interval) || length(interval) != 1L ||
      !is.null(dim(interval)) || is.na(interval))
    cli::cli_abort(c(
      "{.arg interval} must be a single nonmissing logical value.",
      ">" = "Use TRUE to draw bounds or FALSE to omit them."
    ))
  conf_level <- .loading_profile_level(x)
  if (!requireNamespace("ggplot2", quietly = TRUE))
    cli::cli_abort(c(
      "{.pkg ggplot2} is required for {.fn plot.profile_loadings}.",
      ">" = "Install ggplot2 before plotting a loading profile."
    ))
  cutoff <- stats::qchisq(conf_level, df = 1L)
  estimates <- unique(x[, c("trait", "axis", "i", "k", "estimate"), drop = FALSE])
  estimates$.facet <- paste(estimates$trait, estimates$axis, sep = " | ")
  x$.facet <- paste(x$trait, x$axis, sep = " | ")

  g <- ggplot2::ggplot(x, ggplot2::aes(x = .data$profile_value,
                                       y = .data$delta_deviance)) +
    ggplot2::geom_hline(yintercept = cutoff, linetype = "dotted",
                        colour = "grey55", linewidth = 0.35) +
    ggplot2::geom_vline(
      data = estimates,
      mapping = ggplot2::aes(xintercept = .data$estimate),
      inherit.aes = FALSE,
      linewidth = 0.35, colour = "grey30"
    )

  if (isTRUE(interval)) {
    bounds <- .invert_profile_loadings(x)
    bounds$.facet <- paste(bounds$trait, bounds$axis, sep = " | ")
    keep <- is.finite(bounds$lower) | is.finite(bounds$upper)
    if (any(keep))
      g <- g +
        ggplot2::geom_vline(
          data = bounds[keep & is.finite(bounds$lower), , drop = FALSE],
          mapping = ggplot2::aes(xintercept = .data$lower),
          inherit.aes = FALSE,
          linetype = "dashed", linewidth = 0.3, colour = "grey45"
        ) +
        ggplot2::geom_vline(
          data = bounds[keep & is.finite(bounds$upper), , drop = FALSE],
          mapping = ggplot2::aes(xintercept = .data$upper),
          inherit.aes = FALSE,
          linetype = "dashed", linewidth = 0.3, colour = "grey45"
        )
  }

  g <- g +
    ggplot2::geom_line(linewidth = 0.8, colour = "#0072B2", na.rm = TRUE) +
    ggplot2::geom_point(size = 1.8, shape = 21, fill = "white",
                        colour = "#0072B2", stroke = 0.6, na.rm = TRUE) +
    ggplot2::facet_wrap(~ .data$.facet, scales = "free_x") +
    ggplot2::theme_minimal() +
    ggplot2::theme(strip.text = ggplot2::element_text(size = 7),
                   panel.grid.minor = ggplot2::element_blank()) +
    ggplot2::labs(
      x = expression(Lambda[i*k]),
      y = expression(Delta * "deviance"),
      title = "Profile-likelihood curves for Lambda entries",
      subtitle = sprintf(
        "Dotted: chisq cutoff at %.2f for level %.2f. Solid grey: MLE. Dashed grey: inverted CI bounds.",
        cutoff, conf_level)
    )
  g
}


## `%||%` is defined once at package scope in R/fit-multi.R (#699 removed the
## duplicate definition that used to live here).
