## Per-entry confidence intervals on raw or standardised reduced-rank loadings
## from a confirmatory gllvmTMB() fit. The maths is the delta method on
## a numerical Jacobian J = ∂vec(Λ)/∂theta for raw loadings, or
## J = ∂vec(rho)/∂theta for standardised loadings. The covariance is
## the complete fit$sd_report$cov.fixed matrix, so uncertainty in every fixed
## parameter that enters the reported estimand can propagate into the result.
## The CI is symmetric Wald on the requested scale, or Fisher-z Wald for
## standardised loadings.
##
## Why "confirmatory-only" in v1: a per-entry CI on an unconstrained
## exploratory fit is a property of the rotation convention, not the
## biology. See Mansolf & Reise 2016 (doi:10.1080/00273171.2016.1146564
## / PMID 26776711) for the standard psychometric treatment and
## ter Braak & van der Veen 2025 (doi:10.1007/s10651-025-00696-0) for
## the JSDM-side cautionary tale on overstated GLLVM confidence.
##
## Validated machinery already in the repo we reuse:
##  * fit$sd_report (TMB sdreport) — fit$sd_report$cov.fixed gives the
##    covariance of the fixed parameters at convergence.
##  * fit$tmb_obj$report(par) — recomputes the reported quantities
##    (including Lambda_B / Lambda_W) at an arbitrary parameter vector,
##    so the numerical Jacobian is cheap (no refit).
##  * .normalise_level() handles "unit" / "unit_obs" canonical names
##    plus the "B" / "W" legacy aliases.

## Shared guards for the Wald, profile and bootstrap loading paths.
.loading_finite_scalar <- function(x) {
  is.numeric(x) && is.null(dim(x)) && length(x) == 1L && is.finite(x)
}

.loading_check_conf_level <- function(conf_level) {
  if (!.loading_finite_scalar(conf_level) || conf_level <= 0 || conf_level >= 1)
    cli::cli_abort(c(
      "{.code conf_level} must be a single number in (0, 1).",
      ">" = "Use a finite scalar such as {.code conf_level = 0.95}."
    ))
  invisible(conf_level)
}

.loading_check_count <- function(x, arg, minimum = 1L) {
  if (!.loading_finite_scalar(x) || x < minimum ||
      x > .Machine$integer.max || x != floor(x)) {
    if (identical(arg, "nsim"))
      cli::cli_abort(c(
        "{.code nsim} must be a single positive integer.",
        ">" = "Use a whole number between 1 and {.val {(.Machine$integer.max)}}."
      ))
    cli::cli_abort(c(
      "{.arg {arg}} must be a single integer of at least {minimum}.",
      ">" = "Use a whole number between {minimum} and {.val {(.Machine$integer.max)}}."
    ))
  }
  as.integer(x)
}

.loading_choice <- function(x, choices, arg) {
  ## match.arg accepts NULL and the complete choices vector when defaults
  ## are forwarded. Retain that contract as well as partial matching.
  if (is.null(x) || identical(x, choices)) return(choices[[1L]])
  if (is.character(x) && is.null(dim(x)) && length(x) == 1L &&
      !is.na(x) && nzchar(x)) {
    value <- tryCatch(match.arg(x, choices), error = function(e) NULL)
    if (!is.null(value)) return(value)
  }
  cli::cli_abort(c(
    "{.arg {arg}} must be one of {.val {choices}}.",
    ">" = "Use a single unambiguous choice, or leave the argument at its default."
  ))
}

.loading_valid_matrix <- function(x) {
  is.matrix(x) && is.numeric(x) && all(dim(x) > 0L) && all(is.finite(x))
}

.loading_fit_matrix <- function(fit, internal_level, action) {
  lam_name <- paste0("Lambda_", internal_level)
  report <- fit[["report"]]
  Lambda <- if (is.list(report)) report[[lam_name]] else NULL
  if (is.null(Lambda))
    cli::cli_abort(c(
      "Fit has no {.code {lam_name}} to {action}.",
      ">" = "Refit with a {.fn latent} term at the requested level."
    ))
  if (!.loading_valid_matrix(Lambda))
    cli::cli_abort(c(
      "{.code {lam_name}} must be a nonempty finite numeric matrix.",
      ">" = "Check the fitted loading report and refit before computing intervals."
    ))
  constraints <- fit[["lambda_constraint"]]
  if (!is.null(constraints) && !is.list(constraints))
    cli::cli_abort(c(
      "{.code lambda_constraint} must be a list of loading matrices.",
      ">" = "Refit with a constraint list keyed by loading level."
    ))
  M <- constraints[[internal_level]]
  if (!is.null(M) && (!is.matrix(M) ||
      !(is.numeric(M) || (is.logical(M) && all(is.na(M)))) ||
      !identical(dim(M), dim(Lambda)) || any(is.nan(M)) ||
      any(!is.na(M) & !is.finite(M))))
    cli::cli_abort(c(
      "{.code lambda_constraint} must match the dimensions of {.code {lam_name}} and contain only finite pins or NA.",
      ">" = "Use a numeric constraint matrix with NA for every free loading."
    ))
  list(Lambda = Lambda, M = M)
}

.loading_labels <- function(fit, Lambda, M) {
  axis <- colnames(Lambda)
  if (is.null(axis)) axis <- paste0("LV", seq_len(ncol(Lambda)))
  trait <- rownames(Lambda)
  if (is.null(trait)) trait <- rownames(M)
  col <- fit[["trait_col"]]
  dat <- fit[["data"]]
  if (is.null(trait) && is.character(col) && length(col) == 1L &&
      !is.na(col) && is.list(dat) && !is.null(dat[[col]]))
    trait <- levels(dat[[col]])
  if (is.null(trait)) trait <- paste0("trait_", seq_len(nrow(Lambda)))
  if (length(trait) != nrow(Lambda) || length(axis) != ncol(Lambda) ||
      anyNA(trait) || anyNA(axis) || anyDuplicated(trait) || anyDuplicated(axis))
    cli::cli_abort(c(
      "Loading trait and axis labels must be unique, nonmissing and match the loading dimensions.",
      ">" = "Check the loading dimnames, constraint row names and fitted trait levels."
    ))
  list(trait = trait, axis = axis)
}

.loading_pd_ok <- function(fit) {
  sd <- fit[["sd_report"]]
  is.list(sd) && isTRUE(sd[["pdHess"]])
}

.loading_check_vcov <- function(fit) {
  sd <- fit[["sd_report"]]
  V <- if (is.list(sd)) sd[["cov.fixed"]] else NULL
  par <- if (is.list(sd)) sd[["par.fixed"]] else NULL
  if (!.loading_valid_matrix(V) || nrow(V) != ncol(V) ||
      (!is.null(par) && (length(par) != nrow(V) || !is.numeric(par) ||
                         !is.null(dim(par)) || any(!is.finite(par)))) ||
      !isSymmetric(unname(V), tol = sqrt(.Machine$double.eps)) ||
      any(diag(V) < 0))
    cli::cli_abort(c(
      "{.code sd_report$cov.fixed} must be a finite symmetric square covariance matrix matching the fixed parameters.",
      ">" = "Check the fixed estimates and recompute the fit's sdreport before Wald inference."
    ))
  invisible(V)
}

#' Confidence intervals on individual entries of the loading matrix
#'
#' Return per-entry CIs on either the raw reduced-rank loading matrix
#' `Lambda_<level>` or the standardised loading
#' `rho[t,k] = Lambda[t,k] / sqrt(Sigma_total[t,t])` of a confirmatory
#' `gllvmTMB()` fit. A numerical Jacobian of the complete requested loading
#' vector is combined with the TMB `sdreport()` covariance. On the
#' standardised scale this includes covariance among axes and uncertainty in
#' fitted denominator components such as `Psi`.
#'
#' Per-entry CIs are **only well-defined for confirmatory fits** — i.e.
#' fits supplied with a `lambda_constraint` that fixes enough entries
#' to pin the rotation. Exploratory fits leave Lambda identified only
#' up to a `d x d` orthogonal rotation, so the SE on any single
#' `Lambda[i, k]` depends on the rotation convention and is not a
#' biological quantity. This function therefore errors on exploratory
#' fits and points the user at [confirmatory_lambda()] /
#' [suggest_lambda_constraint()], or at [extract_communality()] /
#' [extract_Sigma()] for rotation-invariant summaries.
#'
#' @section Interval calibration:
#' Standardized symmetric joint-delta Wald intervals have an exact empirical
#' certificate only for the structurally free strict-lower targets in native
#' Laplace, pinned, unrotated, lower-triangular ordinary Gaussian unit-tier
#' three-trait cells `(n_units=150,d=2)`, `(n_units=400,d=1)`, and
#' `(n_units=400,d=2)`, at `conf_level = 0.95`. The `(n_units=150,d=1)` cell
#' failed its lower-band gate. This is one frozen DGP: trait intercepts
#' `(-0.20, 0.10, 0.25)`, unique standard deviations
#' `(0.70, 0.80, 0.90)`, and loading vector `(0.80, 0.45, -0.35)` for `d=1`,
#' with the second column `(0, 0.70, 0.40)` added for `d=2`. Coverage is
#' conditional on eligible fits (optimizer convergence, converged fit health,
#' an available `sdreport()`, and a positive-definite Hessian); availability
#' was 98.82%, 93.38%, and 96.18% in the three certified cells, respectively.
#' The certificate does not extend to another loading, unique-variance, or
#' intercept regime. Pinned diagnostic rows, Fisher-z Wald
#' (`method = "wald_asym"`), arbitrary confirmatory constraints, raw-loading
#' intervals, profiles, bootstraps, other rotations, and every neighbouring
#' family, tier, rank, sample size, or confidence level remain exploratory.
#' The worked example below is binomial-probit and is outside the certified
#' cells. See `NEWS.md` for the current coverage status.
#'
#' @param fit A multivariate `gllvmTMB()` fit object.
#' @param level Which loading matrix to summarise: `"unit"` (default)
#'   or `"unit_obs"`. Legacy aliases `"B"` / `"W"` are accepted with a
#'   one-shot deprecation warning.
#' @param method CI method:
#'   \describe{
#'     \item{`"wald"` (default)}{Symmetric Wald via the joint delta method
#'       on the requested `loading_scale`.}
#'     \item{`"wald_asym"`}{Asymmetric Wald via the Fisher-z transformation
#'       on \eqn{\rho_{tk} = \Lambda_{tk}/\sqrt{\Sigma_{total,tt}}}.
#'       This method is available only with
#'       `loading_scale = "standardized"`; its bounds stay in `(-1, 1)`.
#'       It captures bounded-support asymmetry but not higher-order
#'       log-likelihood curvature.}
#'     \item{`"profile"`}{Profile-likelihood inversion through
#'       [loading_profile()]. This refits across a grid for each free
#'       loading entry and can be used when Wald inference is blocked by a
#'       non-positive-definite Hessian. The current profile target is raw
#'       `Lambda`, so `loading_scale = "standardized"` is refused.}
#'   }
#' @param sigma_d2 Deprecated compatibility argument; ignored. Standardised
#'   inference now derives each denominator from model-implied total variance
#'   via [extract_Sigma()] instead of accepting one scalar residual variance.
#' @param loading_scale `NULL`, `"raw"`, or `"standardized"`. `NULL` uses
#'   `"raw"` for `"wald"` / `"profile"` and `"standardized"` for
#'   `"wald_asym"`. Estimates, SEs, bounds, and downstream null regions are
#'   always on this recorded scale.
#' @param conf_level Confidence level. Defaults to 0.95.
#'
#' @return A data frame (one row per Lambda entry) with columns
#'   `trait`, `axis`, `estimate`, `se`, `lower`, `upper`, `method`,
#'   `loading_scale`, and `pinned`. `pinned = TRUE` records that the raw
#'   loading was fixed by `lambda_constraint`. Its raw SE is zero, but its
#'   standardised SE can be nonzero because total variance can still vary.
#'
#' @seealso [flag_unreliable_loadings()] for a decision-aid summary;
#'   [confirmatory_lambda()] to build a confirmatory constraint matrix;
#'   [extract_communality()] for rotation-invariant alternatives.
#'
#' @examples
#' set.seed(1)
#' # Presence (1) or absence (0) of eight species at 200 sites. Odd-numbered
#' # species respond to one latent environmental gradient and even-numbered
#' # species to another; sp7 responds only weakly.
#' n_sites <- 200
#' Lambda <- cbind(c(1.0, 0, 0.8, 0, 0.7, 0, 0.2, 0),
#'                 c(0, 1.0, 0, 0.9, 0, 0.7, 0, 0.6))
#' scores <- matrix(rnorm(2 * n_sites), n_sites, 2)
#' dat <- expand.grid(site = factor(seq_len(n_sites)),
#'                    trait = factor(paste0("sp", 1:8)))
#' liability <- rowSums(scores[dat$site, ] * Lambda[dat$trait, ])
#' dat$present <- rbinom(nrow(dat), 1, pnorm(liability))
#'
#' # Confirmatory hypothesis: group A (odd species) loads only on axis 1 and
#' # group B (even species) only on axis 2. These fixed zeros pin down the
#' # axes (up to sign); anchors = NA leaves all other loadings free.
#' M <- confirmatory_lambda(species = levels(dat$trait),
#'                          group = rep(c("A", "B"), times = 4), d = 2,
#'                          loads_on = list(A = 1, B = 2),
#'                          anchors = c(NA, NA))
#' M
#' # One 0/1 record per species and site cannot separate extra
#' # species-specific variation from coin-flip noise, so the latent term
#' # carries loadings only (unique = FALSE).
#' fit <- gllvmTMB(present ~ 0 + trait +
#'                   latent(0 + trait | site, d = 2, unique = FALSE),
#'                 data = dat, family = binomial(link = "probit"),
#'                 trait = "trait", unit = "site",
#'                 lambda_constraint = list(unit = M))
#'
#' # 95% Wald intervals for every loading, on the probit (liability) scale.
#' # Fixed entries (pinned = TRUE) have zero width; the interval for sp7's
#' # weak loading is wide relative to its size.
#' ci <- loading_ci(fit)
#' ci[, c("trait", "axis", "estimate", "se", "lower", "upper", "pinned")]
#'
#' # Standardized loadings divide each loading by the species' total
#' # latent-scale standard deviation (shared part plus the probit residual
#' # of 1), so they read as the correlation between the species' liability
#' # and the axis.
#' ci_std <- loading_ci(fit, loading_scale = "standardized")
#' ci_std[!ci_std$pinned, c("trait", "axis", "estimate", "lower", "upper")]
#'
#' # Symmetric intervals can spill past +/-1 on this scale; "wald_asym"
#' # builds them on Fisher's z scale, so they stay inside (-1, 1).
#' ci_asym <- loading_ci(fit, method = "wald_asym")
#' ci_asym[!ci_asym$pinned, c("trait", "axis", "estimate", "lower", "upper")]
#'
#' @export
loading_ci <- function(fit,
                       level      = "unit",
                       method     = c("wald", "wald_asym", "profile"),
                       conf_level = 0.95,
                       sigma_d2   = 1,
                       loading_scale = NULL) {

  if (!inherits(fit, "gllvmTMB_multi") || !is.list(fit))
    cli::cli_abort(c(
      "{.code fit} must be a multi-trait {.fun gllvmTMB} fit.",
      ">" = "Use a fitted multivariate gllvmTMB model."
    ))
  .temporal_assert_no_iid_inference(fit, "loading_ci")
  .gllvmTMB_mspl_assert_inference(fit, "loading_ci")
  .gllvmTMB_require_unweighted_inference(fit, "loading_ci")

  if (!missing(sigma_d2)) {
    lifecycle::deprecate_warn(
      when = "0.6.0",
      what = "loading_ci(sigma_d2)",
      details = c(
        i = paste0(
          "Standardisation now uses each trait's model-implied total ",
          "variance from `extract_Sigma()`; `sigma_d2` is ignored."
        )
      ),
      id = "gllvmTMB-loading-ci-sigma-d2"
    )
  }

  level <- .loading_choice(level, c("unit", "unit_obs", "B", "W"), "level")
  method <- .loading_choice(method, c("wald", "wald_asym", "profile"), "method")
  if (is.null(loading_scale)) {
    loading_scale <- if (identical(method, "wald_asym")) {
      "standardized"
    } else {
      "raw"
    }
  } else {
    loading_scale <- .loading_choice(loading_scale, c("raw", "standardized"), "loading_scale")
  }
  if (identical(method, "wald_asym") && identical(loading_scale, "raw"))
    cli::cli_abort(c(
      "{.code method = \"wald_asym\"} is defined on the standardised-loading scale.",
      ">" = "Use {.code loading_scale = \"standardized\"}, or use {.code method = \"wald\"} for raw Lambda intervals."
    ))
  if (identical(method, "profile") && identical(loading_scale, "standardized"))
    cli::cli_abort(c(
      "Standardised profile intervals are not implemented.",
      ">" = "The current profile targets raw {.code Lambda}; use {.code loading_scale = \"raw\"}, or a standardised Wald method."
    ))

  .loading_check_conf_level(conf_level)

  internal_level <- .normalise_level(level, arg_name = "level")
  inputs <- .loading_fit_matrix(fit, internal_level, "summarise")
  Lambda <- inputs[["Lambda"]]

  ## ---- Identifiability gate ----
  M <- inputs[["M"]]
  if (is.null(M) || sum(!is.na(M)) == 0L)
    cli::cli_abort(c(
      "Per-entry Wald CIs on {.code Lambda} are well-defined only for confirmatory fits.",
      i = "This fit has no {.code lambda_constraint} pins at level {.val {level}}; {.code Lambda} is identified only up to rotation.",
      ">" = "Build a constraint with {.fn confirmatory_lambda} or {.fn suggest_lambda_constraint} and refit.",
      i = "For rotation-invariant alternatives see {.fn extract_communality} with {.code ci = TRUE} or {.fn extract_Sigma}."
    ))

  pd_ok <- .loading_pd_ok(fit)

  ## ---- Trait / axis / estimate / pinned (always available) ----
  n_traits <- nrow(Lambda)
  d        <- ncol(Lambda)
  labels <- .loading_labels(fit, Lambda, M)
  axis_names <- labels[["axis"]]
  trait_names <- labels[["trait"]]

  Lambda_out <- if (identical(loading_scale, "standardized")) {
    .standardize_loadings_by_total_variance(fit, Lambda, level)
  } else {
    Lambda
  }
  if (!.loading_valid_matrix(Lambda_out) || !identical(dim(Lambda_out), dim(Lambda)))
    cli::cli_abort(c(
      "Loading estimates must be finite and match the reported loading dimensions.",
      ">" = "Check that every model-implied total variance is finite and strictly positive."
    ))
  est    <- as.numeric(Lambda_out)
  pinned <- as.logical(!is.na(M))

  ## ---- Profile path bypasses the pdHess gate (LRT doesn't need the
  ## Hessian; only Wald paths do). Build the curve via loading_profile()
  ## and invert it to CI bounds.
  if (method == "profile") {
    prof <- loading_profile(fit, level = level, n_grid = 11L,
                            grid_extent = 6, conf_level = conf_level)
    bounds <- .invert_profile_loadings(prof)
    ## Build full long-format output (one row per Lambda entry, pinned
    ## included). Bounds for pinned entries collapse to the point.
    out <- data.frame(
      trait      = factor(rep(trait_names, times = d), levels = trait_names),
      axis       = factor(rep(axis_names,  each = n_traits), levels = axis_names),
      estimate   = est,
      se         = NA_real_,
      lower      = est,
      upper      = est,
      method     = "profile",
      loading_scale = loading_scale,
      pinned     = pinned,
      pd_hessian = pd_ok,
      ci_status  = ifelse(pinned, "pinned", "interval_unavailable"),
      stringsAsFactors = FALSE
    )
    ## Merge profile bounds in by (i, k)
    out$.row_id <- seq_len(nrow(out))
    out_mat_idx <- arrayInd(out$.row_id, c(n_traits, d))
    for (b in seq_len(nrow(bounds))) {
      hit <- which(out_mat_idx[, 1] == bounds$i[b] &
                   out_mat_idx[, 2] == bounds$k[b])
      if (length(hit) == 1L) {
        out$lower[hit]     <- bounds$lower[b]
        out$upper[hit]     <- bounds$upper[b]
        out$ci_status[hit] <- bounds$ci_status[b]
      }
    }
    out$.row_id <- NULL
    return(out)
  }

  ## ---- pd_hessian gate (Wald paths only): refuse to invent Wald
  ## numbers from a non-PD Hessian. Returns estimates + pinned + NA CIs
  ## + status columns so downstream pipelines stay graceful.
  if (!pd_ok) {
    cli::cli_warn(c(
      "Fit's Hessian is not positive-definite at the optimum.",
      i = "Returning estimates only; {.code se} / {.code lower} / {.code upper} are NA -- Wald inference is unavailable for this fit.",
      i = "Consider refitting with a less aggressive {.code lambda_constraint} (e.g. fewer pins) or using {.code loading_ci(method = \"profile\")}."
    ), class = "gllvmTMB_wald_nonpd_hessian")
    return(data.frame(
      trait      = factor(rep(trait_names, times = d), levels = trait_names),
      axis       = factor(rep(axis_names,  each = n_traits), levels = axis_names),
      estimate   = est,
      se         = NA_real_,
      lower      = NA_real_,
      upper      = NA_real_,
      method     = method,
      loading_scale = loading_scale,
      pinned     = pinned,
      pd_hessian = FALSE,
      ci_status  = "not_available_non_positive_definite_hessian",
      stringsAsFactors = FALSE
    ))
  }

  ## ---- Delta-method SE on the requested loading scale ----
  .loading_check_vcov(fit)
  delta_info <- .loading_delta_at_mle(
    fit = fit,
    internal_level = internal_level,
    loading_scale = loading_scale
  )
  delta_est <- delta_info[["Lambda"]]
  delta_se <- delta_info[["se"]]
  if (!is.numeric(delta_est) || !is.numeric(delta_se) ||
      length(delta_est) != length(Lambda) || length(delta_se) != length(Lambda) ||
      (!is.null(dim(delta_est)) && !identical(dim(delta_est), dim(Lambda))) ||
      (!is.null(dim(delta_se)) && !identical(dim(delta_se), dim(Lambda))) ||
      any(!is.finite(delta_est)) || any(!is.finite(delta_se)) || any(delta_se < 0))
    cli::cli_abort(c(
      "Loading delta-method estimates and standard errors must be finite, correctly sized and have nonnegative standard errors.",
      ">" = "Check the covariance, loading Jacobian and total variances before requesting Wald intervals."
    ))
  est <- as.numeric(delta_est)
  se_lambda <- as.numeric(delta_se)
  ## A raw pinned loading is fixed exactly. A standardised loading can still
  ## vary through other axes, Psi, or a parameter-dependent link residual;
  ## retain `pinned = TRUE` as provenance without forcing its derived SE to 0.
  if (identical(loading_scale, "raw")) se_lambda[pinned] <- 0

  ## ---- CI bounds: symmetric Wald, or asymmetric via Fisher-z ----
  z <- stats::qnorm(0.5 + conf_level / 2)
  ## Avoid rounding the upper probability to exactly one near the boundary.
  if (!is.finite(z)) z <- stats::qnorm((1 - conf_level) / 2, lower.tail = FALSE)
  if (method == "wald") {
    lower <- est - z * se_lambda
    upper <- est + z * se_lambda
  } else {  # "wald_asym"
    asym <- .lambda_ci_asym(rho = est, se_rho = se_lambda,
                            conf_level = conf_level)
    lower <- asym$lower
    upper <- asym$upper
  }
  if (length(lower) != length(est) || length(upper) != length(est) ||
      any(!is.finite(lower)) || any(!is.finite(upper)) || any(lower > upper))
    cli::cli_abort(c(
      "Wald loading bounds must be finite and ordered.",
      ">" = "Check the loading scale, standard errors and confidence level."
    ))

  data.frame(
    trait      = factor(rep(trait_names, times = d), levels = trait_names),
    axis       = factor(rep(axis_names,  each = n_traits), levels = axis_names),
    estimate   = est,
    se         = se_lambda,
    lower      = lower,
    upper      = upper,
    method     = method,
    loading_scale = loading_scale,
    pinned     = pinned,
    pd_hessian = TRUE,
    ci_status  = "ok",
    stringsAsFactors = FALSE
  )
}


#' Flag loadings whose CI overlaps a "biologically negligible" region
#'
#' A simple decision aid in the spirit of Zientek & Thompson (2007,
#' doi:10.3758/BF03193163): given per-entry CIs on Lambda, flag the
#' entries whose `conf_level` confidence interval **does not exclude**
#' a user-supplied "null region" — a band around zero considered
#' biologically negligible on the interval's recorded `loading_scale`.
#' Loadings flagged as `unreliable = TRUE`
#' are the ones for which the data do not provide evidence that the
#' species responds non-trivially to the axis.
#'
#' Pinned entries (set explicitly by `lambda_constraint`) are reported
#' with `unreliable = NA` because no inference is being made about them.
#'
#' @param fit A multivariate `gllvmTMB()` fit, or a data frame already
#'   produced by [loading_ci()].
#' @param null_region Length-2 numeric, sorted ascending. The
#'   "negligible" band. Defaults to `c(-0.1, 0.1)`.
#' @param level,method,conf_level,loading_scale Forwarded to [loading_ci()] when
#'   `fit` is a fit object. Ignored when `fit` is already a
#'   `loading_ci()` data frame, except that an explicitly supplied
#'   `loading_scale` must match the frame's scale.
#'
#' @return The `loading_ci()` data frame with one extra logical column
#'   `unreliable`: `TRUE` if the CI overlaps `null_region`, `FALSE` if
#'   it lies entirely outside, `NA` for pinned entries.
#'
#' @seealso [loading_ci()].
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
#' # A loading is flagged unreliable when its 95% interval reaches into
#' # the band of negligible values, here -0.1 to 0.1. Fixed (pinned)
#' # entries get NA because nothing is inferred about them.
#' fl <- flag_unreliable_loadings(fit, level = "unit",
#'                                null_region = c(-0.1, 0.1))
#' fl[, c("trait", "axis", "estimate", "lower", "upper", "unreliable")]
#'
#' # The same check on a table from loading_ci(), here on the standardized
#' # (correlation) scale, treating values between -0.2 and 0.2 as
#' # negligible.
#' ci_std <- loading_ci(fit, loading_scale = "standardized")
#' fl_std <- flag_unreliable_loadings(ci_std, null_region = c(-0.2, 0.2))
#' fl_std[!fl_std$pinned, c("trait", "axis", "estimate", "unreliable")]
#'
#' @export
flag_unreliable_loadings <- function(fit,
                                     null_region = c(-0.1, 0.1),
                                     level       = "unit",
                                     method      = "wald",
                                     conf_level  = 0.95,
                                     loading_scale = NULL) {

  if (!is.numeric(null_region) || !is.null(dim(null_region)) ||
      length(null_region) != 2L || any(!is.finite(null_region)) ||
      null_region[1] >= null_region[2])
    cli::cli_abort(c(
      "{.code null_region} must be a length-2 numeric vector with {.code null_region[1] < null_region[2]}.",
      ">" = "Use two finite increasing endpoints, for example {.code c(-0.1, 0.1)}."
    ))

  if (is.data.frame(fit)) {
    needed <- c("estimate", "lower", "upper", "pinned", "loading_scale")
    if (!all(needed %in% names(fit)) || anyDuplicated(names(fit)[names(fit) %in% needed]))
      cli::cli_abort(c(
        "Data-frame input must have columns {.code {needed}} (output of {.fn loading_ci}).",
        ">" = "Use the unmodified loading_ci result with one copy of each required column."
      ))
    df <- fit
    scale_col <- df[["loading_scale"]]
    observed_scale <- if ((is.character(scale_col) || is.factor(scale_col)) &&
                          is.null(dim(scale_col))) unique(as.character(scale_col)) else NULL
    if (length(observed_scale) != 1L || anyNA(observed_scale) ||
        !observed_scale %in% c("raw", "standardized"))
      cli::cli_abort(c(
        "Data-frame input must contain one unambiguous {.code loading_scale}: {.val raw} or {.val standardized}.",
        ">" = "Use a nonempty table with a single nonmissing loading scale."
      ))
    numeric_cols <- c("estimate", "lower", "upper")
    if (!all(vapply(numeric_cols, function(nm) {
        v <- df[[nm]]
        is.numeric(v) && is.null(dim(v)) && !any(is.nan(v) | is.infinite(v))
      }, logical(1))) ||
        anyNA(df[["estimate"]]) || !is.logical(df[["pinned"]]) ||
        !is.null(dim(df[["pinned"]])) || anyNA(df[["pinned"]]) ||
        any(df[["lower"]] > df[["upper"]], na.rm = TRUE))
      cli::cli_abort(c(
        "Loading intervals require finite numeric estimates, ordered numeric bounds and nonmissing logical pinned flags.",
        ">" = "Use loading_ci output; unavailable bounds may be NA, but not NaN or infinite."
      ))
    if (!is.null(loading_scale)) {
      loading_scale <- .loading_choice(loading_scale, c("raw", "standardized"), "loading_scale")
      if (!identical(loading_scale, observed_scale))
        cli::cli_abort(c(
          "{.arg loading_scale} does not match the data-frame scale.",
          x = "Requested {.val {loading_scale}} but the intervals are {.val {observed_scale}}.",
          ">" = "Use the scale recorded in the interval table."
        ))
    }
  } else {
    df <- loading_ci(
      fit,
      level = level,
      method = method,
      conf_level = conf_level,
      loading_scale = loading_scale
    )
  }

  ## A CI [lo, hi] overlaps the null region [a, b] iff hi >= a and lo <= b.
  overlaps <- (df$upper >= null_region[1]) & (df$lower <= null_region[2])
  df$unreliable <- overlaps
  df$unreliable[df$pinned] <- NA      # pinned entries: no inference made
  df$null_region_lo <- null_region[1]
  df$null_region_hi <- null_region[2]
  df
}
