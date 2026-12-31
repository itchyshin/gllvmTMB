##' Construct explicit link-aware normal fixed-effect priors
##'
##' Builds a coefficient table for already standardized predictors. This helper
##' only constructs independent normal priors; it does not fit a model, rescale
##' data or establish calibrated intervals. The package default remains no prior.
##'
##' @param link Either `"logit"` or `"probit"`.
##' @param intercepts Character vector of exact model-matrix column names for
##'   intercepts, including item intercepts such as `"traita"` in `~ 0 + trait`.
##' @param slopes Character vector of exact model-matrix column names for slopes.
##'   The two groups must be distinct. No coefficient role is inferred from a name.
##' @param standardized Must be explicitly `TRUE`: continuous predictors have
##'   already been centered and scaled to SD 0.5; binary predictors use a declared
##'   zero/one coding. The helper does not inspect or change the data.
##' @param intercept_scale,slope_scale Positive scalar multipliers of the latent
##'   reference SD, separately for intercept and slope coefficients.
##' @param additional_variance Nonnegative scalar variance chosen before fitting.
##'   This is an explicit reference for additional random-effect variation, not
##'   an estimate from the data or a default GLLVM variance.
##' @return A data frame with `coefficient`, zero `mean`, and actual `sd` columns.
##'   Attributes record the link, residual reference variance, additional variance,
##'   multipliers and predictor convention. Inspect `sd` before fitting.
##' @details The returned SD is `scale * sqrt(v + additional_variance)`, where
##'   `v = pi^2 / 3` for logit and `v = 1` for probit. With unit multipliers and
##'   no additional variance these are approximately 1.814 and 1 respectively.
##'   These are latent-variance reference normals, not exact equivalent priors
##'   across links and not a guarantee of a flat prior on outcome probabilities
##'   in a GLLVM. A GLLVM item's additional variance depends on its loadings and
##'   other random effects; it is not automatically one or the latent rank.
##'
##'   This is not the original Gelman scaled Cauchy recommendation (intercept
##'   scale 10, slope scale 2.5), nor the full covariance transformation returned
##'   by `MCMCglmm::gelman.prior()` for the supplied design. That transformation
##'   can induce intercept-slope correlations. Arbitrary independent normal SDs,
##'   including the SD 10 comparison benchmark, can instead be supplied directly
##'   in a coefficient table; SD 10 is not a general recommendation.
##' @references Hadfield, J. MCMCglmm `gelman.prior` documentation and source:
##'   \url{https://github.com/jarrodhadfield/MCMCglmm/blob/master/R/gelman.prior.R}.
##' @examples
##' fixed_effect_priors("logit", intercepts = c("traita", "traitb"),
##'                     slopes = c("traita:x", "traitb:x"),
##'                     standardized = TRUE, intercept_scale = 2,
##'                     slope_scale = 1)
##' @export
fixed_effect_priors <- function(link, intercepts = character(), slopes = character(),
                                standardized = FALSE, intercept_scale = 1,
                                slope_scale = 1, additional_variance = 0) {
  ## Matrix or one-dimensional array forms of these arguments are accepted.
  plain <- function(x) {
    if (is.atomic(x) && !is.null(x)) dim(x) <- NULL
    x
  }
  ## As supplied: names become row names and the calibration record keeps the
  ## values, as before.
  given <- list(link = link, intercept_scale = intercept_scale,
                slope_scale = slope_scale)
  coefficients <- c(intercepts, slopes)
  link <- plain(link)
  standardized <- plain(standardized)
  intercepts <- plain(intercepts)
  slopes <- plain(slopes)
  intercept_scale <- plain(intercept_scale)
  slope_scale <- plain(slope_scale)
  if (!is.character(link) || !is.null(dim(link)) || length(link) != 1L || is.na(link) ||
      !link %in% c("logit", "probit")) {
    cli::cli_abort(c("{.arg link} must be 'logit' or 'probit'.",
                   ">" = "Choose {.code link = 'logit'} or {.code link = 'probit'}."))
  }
  if (!isTRUE(standardized) || !is.null(dim(standardized))) {
    cli::cli_abort(c("Confirm already standardized predictors with standardized = TRUE; no data rescaling is performed.",
                   ">" = "Standardize continuous predictors first, then set {.code standardized = TRUE}; this helper does not rescale data."))
  }
  valid_names <- function(x) is.character(x) && is.null(dim(x)) &&
    !anyNA(x) && all(nzchar(trimws(x)))
  if (!valid_names(intercepts) || !valid_names(slopes) ||
      !(length(intercepts) + length(slopes)) ||
      anyDuplicated(c(intercepts, slopes))) {
    cli::cli_abort(c("{.arg intercepts} and {.arg slopes} must contain distinct, nonempty coefficient names.",
                   ">" = "Supply distinct, nonempty coefficient names matching the fixed-effects model matrix."))
  }
  positive_scalar <- function(x) is.numeric(x) && is.null(dim(x)) &&
    length(x) == 1L && is.finite(x) && x > 0
  if (!positive_scalar(intercept_scale) || !positive_scalar(slope_scale)) {
    cli::cli_abort(c("Intercept and slope scales must be finite positive scalars.",
                   ">" = "Choose one finite positive number for each scale."))
  }
  if (!is.numeric(additional_variance) ||
      length(additional_variance) != 1L || !is.finite(additional_variance) ||
      additional_variance < 0) {
    cli::cli_abort(c("Additional variance must be a finite nonnegative scalar.",
                   ">" = "Choose one finite nonnegative number for {.arg additional_variance}."))
  }
  residual <- if (link == "logit") pi^2 / 3 else 1
  multiplier <- c(rep(intercept_scale, length(intercepts)),
                  rep(slope_scale, length(slopes)))
  out <- data.frame(coefficient = coefficients, mean = 0,
                    sd = multiplier * sqrt(residual + additional_variance))
  if (any(!is.finite(out$sd))) {
    cli::cli_abort(c("The chosen scales overflow the generated SD; use smaller finite scales.",
                   ">" = "Use smaller finite scales or a smaller additional variance."))
  }
  .gllvmTMB_resolve_fixed_priors(out, coefficients)
  attr(out, "calibration") <- list(
    convention = "latent_variance_reference_normal", link = given$link,
    residual_variance = residual, additional_variance = additional_variance,
    intercept_scale = given$intercept_scale, slope_scale = given$slope_scale,
    continuous_predictor_sd = .5, predictors_rescaled = FALSE
  )
  out
}

## Independent normal densities on named columns of the resolved fixed design.
## Constants are included. Inf explicitly disables a row, including its constant.
.gllvmTMB_fixed_prior_route <- function(priors, engine, estimator, REML, control) {
  if (is.null(priors)) return(invisible(NULL))
  if (!identical(engine, "tmb") || !identical(estimator, "ml") ||
      !isFALSE(REML) || !is.null(dim(REML)) ||
      (!is.null(control) && !is.list(control) && !is.environment(control)) ||
      !identical(control$integration %||% "laplace", "laplace")) {
    cli::cli_abort(c(
      "{.arg fixed_effect_priors} requires native TMB estimation with REML = FALSE.",
      "i" = "Julia, MSPL and variational integration are unsupported with these priors.",
      ">" = "Use engine = 'tmb', estimator = 'ml', REML = FALSE and integration = 'laplace'."
    ), class = "gllvmTMB_fixed_prior_unsupported")
  }
  invisible(NULL)
}

.gllvmTMB_fixed_prior_inference <- function(object, caller, prior_curvature = FALSE) {
  has_prior <- !is.null(object$fixed_effect_priors) ||
    !is.null(object$kernel_psi_sd_prior) ||
    !is.null(object$residual_sd_prior)
  if (has_prior && !isTRUE(prior_curvature)) {
    cli::cli_abort(c(
      "{.fn {caller}} is not validated for prior-penalized fits.",
      "i" = "Only point estimates and local approximate posterior covariance via vcov() or sd_report are currently supported.",
      ">" = "Inspect the MAP estimates and prior sensitivity; do not interpret inverse penalized curvature as calibrated sampling intervals."
    ), class = "gllvmTMB_fixed_prior_inference_unsupported")
  }
  invisible(NULL)
}

.gllvmTMB_resolve_fixed_priors <- function(priors, coefficient_names) {
  if (is.null(priors)) return(NULL)
  base_columns <- c("coefficient", "mean", "sd")
  table_columns <- c(base_columns, "distribution", "df")
  if (!is.data.frame(priors) || anyNA(names(priors)) ||
      anyDuplicated(names(priors)) ||
      !any(vapply(list(base_columns, table_columns), function(columns)
        length(priors) == length(columns) && setequal(names(priors), columns),
        logical(1)))) {
    cli::cli_abort(c("{.arg fixed_effect_priors} must be a data.frame with coefficient, mean, and sd columns.",
                   ">" = "Supply the legacy three columns or add distribution and df for the generalized table."))
  }
  if (!is.character(coefficient_names) || !is.null(dim(coefficient_names)) ||
      anyNA(coefficient_names) || any(!nzchar(trimws(coefficient_names)))) {
    cli::cli_abort(c(
      "Fixed-effects model-matrix column names must be nonmissing, nonempty character strings.",
      ">" = "Supply the expanded fixed-effects column names as a character vector."
    ))
  }
  ## A table without rows sets no prior, as NULL does.
  if (!nrow(priors)) return(NULL)
  if (any(!vapply(priors, function(x)
      length(dim(x)) <= 2L && NCOL(x) == 1L && length(x) == nrow(priors), logical(1)))) {
    cli::cli_abort(c(
      "The fixed-effect prior table must have one value per column per row.",
      ">" = "Supply a data.frame of vector columns, or use NULL for no priors."
    ))
  }
  if (!is.character(priors$coefficient) || anyNA(priors$coefficient) ||
      any(!nzchar(trimws(priors$coefficient))) ||
      anyDuplicated(priors$coefficient) ||
      any(!priors$coefficient %in% coefficient_names) ||
      any(priors$coefficient %in% coefficient_names[duplicated(coefficient_names)])) {
    cli::cli_abort(c("Each prior coefficient must name one distinct column of the fixed-effects model matrix.",
                   ">" = "Check the model-matrix column names and supply each coefficient at most once."))
  }
  if (!is.numeric(priors$mean) || any(!is.finite(priors$mean))) {
    cli::cli_abort(c("Prior mean values must be finite numbers.",
                   ">" = "Supply a finite numeric mean for each coefficient."))
  }
  if (!is.numeric(priors$sd) || anyNA(priors$sd) || any(priors$sd <= 0)) {
    cli::cli_abort(c("Prior sd values must be positive numbers; Inf disables a prior.",
                   ">" = "Supply positive numeric standard deviations, or {.code Inf} to disable a prior."))
  }
  precision <- 1 / priors$sd[is.finite(priors$sd)]^2
  if (any(!is.finite(precision) | precision <= 0)) {
    cli::cli_abort(c("Finite prior SDs must yield finite positive precision on this machine.",
                   ">" = "Choose finite standard deviations that are neither extremely small nor extremely large."))
  }
  if ("distribution" %in% names(priors)) {
    if (!is.character(priors$distribution) || anyNA(priors$distribution) ||
        any(!priors$distribution %in% c("normal", "student_t", "ridge"))) {
      cli::cli_abort(c(
        "Coefficient prior distribution must be normal, student_t, or ridge.",
        ">" = "Use one of {.code normal}, {.code student_t}, or {.code ridge} for each coefficient."
      ))
    }
    if (!is.numeric(priors$df) || length(priors$df) != nrow(priors) ||
        any(is.nan(priors$df)) ||
        any(priors$distribution == "student_t" & (!is.finite(priors$df) | priors$df <= 0)) ||
        any(priors$distribution != "student_t" & !is.na(priors$df))) {
      cli::cli_abort(c(
        "Student-t rows require positive finite df; other coefficient priors require missing df.",
        ">" = "Set {.field df} to a positive finite number for {.code student_t}, and leave it missing otherwise."
      ))
    }
    if (any(priors$distribution == "ridge" & priors$mean != 0)) {
      cli::cli_abort(c(
        "Coefficient ridge rows are zero-centered penalties.",
        ">" = "Use {.code normal} or {.code student_t} when a nonzero prior mean is required."
      ))
    }
  }
  priors$index <- match(priors$coefficient, coefficient_names)
  attr(priors, "n_coefficients") <- length(coefficient_names)
  priors
}

.gllvmTMB_fixed_prior_surface <- function(priors, data, family_id, link_id,
                                          Xcoef_fixed, known_V, lambda_constraint,
                                          is_dep_B = FALSE, n_missing_response = 0L,
                                          allow_kernel_psi = FALSE) {
  if (is.null(priors) || !any(is.finite(priors$sd))) return(invisible(NULL))
  flags <- c("use_temporal", "use_lv_B", "use_rr_W", "use_diag_W",
    "use_rr_B_slope", "use_diag_B_slope", "use_propto", "use_diag_species",
    "use_diag_cluster2", "use_equalto", "use_spde", "use_spatial_column_slope",
    "use_spde_slope", "use_spde_dep_slope", "use_spde_latent_slope",
    "use_phylo_rr", "use_phylo_diag", "use_phylo_slope", "use_phylo_column_slope",
    "use_phylo_latent_slope", "use_phylo_dep_slope",
    "use_re_int", "has_mi", "use_aghq")
  kernel_flags <- c("use_phylo_rr", "use_phylo_diag")
  unsupported_flags <- setdiff(flags, kernel_flags)
  flag_active <- function(nm) {
    x <- data[[nm]] %||% 0L
    !(is.numeric(x) || is.logical(x)) || !isTRUE(all(x == 0L))
  }
  kernel_allowed <- isTRUE(allow_kernel_psi) && is.null(dim(allow_kernel_psi))
  unsupported <- any(vapply(unsupported_flags, flag_active, logical(1))) ||
    (!kernel_allowed && any(vapply(kernel_flags, flag_active, logical(1))))
  pure_family <- is.numeric(family_id) && length(family_id) > 0L &&
    (isTRUE(all(family_id == 0L)) ||
      (isTRUE(all(family_id == 1L)) && is.numeric(link_id) &&
       length(link_id) %in% c(1L, length(family_id)) &&
       all(link_id %in% c(0L, 1L))))
  complete <- function(x) is.null(x) ||
    ((is.numeric(x) || is.logical(x)) && isTRUE(all(x == 1L)))
  if (!pure_family || unsupported || !isFALSE(is_dep_B) || !is.null(dim(is_dep_B)) ||
      !is.numeric(n_missing_response) || length(n_missing_response) != 1L ||
      !is.null(dim(n_missing_response)) || !isTRUE(n_missing_response == 0L) ||
      !is.null(Xcoef_fixed) || !is.null(known_V) ||
      any(vapply(lambda_constraint %||% list(), function(x) !is.null(x), logical(1))) ||
      !complete(data$weights_i) || !complete(data$is_y_observed)) {
    cli::cli_abort(c(
      "Fixed-effect priors currently support ordinary unit-tier latent/indep Gaussian or binomial logit/probit models only.",
      ">" = "Use complete observed responses, unit likelihood weights and unconstrained fixed coefficients; omit structured sources, extra grouping tiers and loading constraints."
    ), class = "gllvmTMB_fixed_prior_unsupported")
  }
  invisible(NULL)
}

.gllvmTMB_attach_fixed_priors <- function(obj, priors) {
  active <- if (is.null(priors)) logical() else is.finite(priors$sd)
  if (!any(active)) return(obj)
  if (!is.null(obj$fixed_effect_priors)) {
    cli::cli_abort(c("This objective already has fixed-effect priors attached.",
                   ">" = "Refit from a fresh objective instead of attaching the priors twice."))
  }
  n_coefficients <- attr(priors, "n_coefficients", exact = TRUE)
  priors <- priors[active, , drop = FALSE]
  beta <- which(names(obj$par) == "b_fix")
  index <- priors[["index", exact = TRUE]]
  if (!identical(length(beta), n_coefficients) ||
      !is.numeric(index) || !is.null(dim(index)) || length(index) != nrow(priors) ||
      any(!is.finite(index)) || any(index < 1L | index > length(beta)) ||
      any(index != floor(index)) || anyDuplicated(index)) {
    cli::cli_abort(c("Fixed-effect priors require an unmapped outer b_fix parameter vector.",
                   ">" = "Refit with supported fixed coefficients; if the error persists, report a reproducible example."))
  }
  idx <- beta[priors$index]
  mu <- priors$mean
  precision <- 1 / priors$sd^2
  distribution <- if ("distribution" %in% names(priors)) priors$distribution else
    rep("normal", nrow(priors))
  df <- if ("df" %in% names(priors)) priors$df else rep(NA_real_, nrow(priors))
  base_fn <- obj$fn
  base_gr <- obj$gr
  base_he <- obj$he
  penalty <- function(p) {
    beta <- p[idx]
    value <- numeric(length(beta))
    is_normal <- distribution == "normal"
    is_student_t <- distribution == "student_t"
    is_ridge <- distribution == "ridge"
    value[is_normal] <- -stats::dnorm(beta[is_normal], mu[is_normal],
      priors$sd[is_normal], log = TRUE)
    z <- (beta[is_student_t] - mu[is_student_t]) / priors$sd[is_student_t]
    value[is_student_t] <- -stats::dt(z, df = df[is_student_t], log = TRUE) +
      log(priors$sd[is_student_t])
    value[is_ridge] <- 0.5 * precision[is_ridge] * beta[is_ridge]^2
    sum(value)
  }
  obj$fn <- function(p = obj$par, ...) base_fn(p, ...) + penalty(p)
  obj$gr <- function(p = obj$par, ...) {
    g <- base_gr(p, ...)
    beta <- p[idx]
    prior_gradient <- (beta - mu) * precision
    is_student_t <- distribution == "student_t"
    z <- (beta[is_student_t] - mu[is_student_t]) / priors$sd[is_student_t]
    prior_gradient[is_student_t] <- (df[is_student_t] + 1) * z /
      (df[is_student_t] + z^2) / priors$sd[is_student_t]
    g[idx] <- g[idx] + prior_gradient
    g
  }
  if (is.function(base_he)) obj$he <- function(p = obj$par, ...) {
    H <- base_he(p, ...)
    beta <- p[idx]
    prior_hessian <- precision
    is_student_t <- distribution == "student_t"
    z <- (beta[is_student_t] - mu[is_student_t]) / priors$sd[is_student_t]
    prior_hessian[is_student_t] <- (df[is_student_t] + 1) *
      (df[is_student_t] - z^2) /
      (priors$sd[is_student_t]^2 * (df[is_student_t] + z^2)^2)
    H[cbind(idx, idx)] <- H[cbind(idx, idx)] + prior_hessian
    H
  }
  obj$fixed_effect_priors <- list(
    specification = priors, indices = idx, penalty = penalty,
    likelihood_fn = base_fn,
    likelihood_gr = base_gr,
    likelihood_he = base_he,
    interpretation = "local_approximate_posterior_curvature_at_map",
    calibrated_sampling_covariance = FALSE
  )
  obj
}
