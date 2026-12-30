## Private helpers for per-entry uncertainty on the reduced-rank loading
## matrix Λ. Shared by:
##  * loading_ci()                 — public Wald CI on Λ
##  * suggest_lambda_constraint()  — data-driven constraint suggestion
##    (conventions "varimax_threshold" and "wald_retention")
##
## The maths is:
##   1. Delta-method Wald SE on the un-rotated Λ via a numerical
##      Jacobian of `tmb_obj$report()` (so works for any reported
##      quantity without a C++ template change).
##   2. Standardised-loading delta inference using
##      rho[t,k] = Lambda[t,k] / sqrt(Sigma_total[t,t]). The numerical
##      Jacobian is taken against the complete fixed-parameter vector, so
##      same-trait cross-axis covariance plus fitted Psi / link-residual
##      uncertainty enter the result.
##   3. Asymmetric Wald via Fisher-z transformation of rho, with bounds
##      returned on the standardised-loading scale.
##
## Profile loading intervals now live in loading_profile() /
## loading_ci(method = "profile"). Bootstrap retention remains a later
## extension.

#' Compute Λ̂ + cov(vec(Λ̂)) at the MLE via numerical delta method
#'
#' Returns the loading matrix at the MLE plus its asymptotic covariance
#' obtained by combining a numerical Jacobian
#' `J = ∂vec(Lambda)/∂fixed_parameters` with the TMB `sdreport`
#' covariance of fixed parameters.
#'
#' Does NOT gate on confirmatory-vs-exploratory: callers (especially
#' `loading_ci()`) are responsible for that. For exploratory fits the
#' returned SE is in the lower-triangular parameterisation — meaningful
#' only as a stepping stone to a varimax-rotated SE (see
#' `.lambda_se_after_rotation()`).
#'
#' @param fit A multivariate `gllvmTMB()` fit.
#' @param internal_level One of `"B"` or `"W"` (already normalised by
#'   the caller via `.normalise_level()`).
#'
#' @return A list with `Lambda` (the n_traits × d loading matrix),
#'   `cov_vec_lambda` (the (n_traits·d)² covariance of `vec(Lambda)`),
#'   and `se_lambda` (n_traits × d matrix of marginal SEs).
#'
#' @keywords internal
#' @noRd
.lambda_se_at_mle <- function(fit, internal_level) {

  out <- .loading_delta_at_mle(
    fit = fit,
    internal_level = internal_level,
    loading_scale = "raw"
  )
  list(
    Lambda = out$Lambda,
    cov_vec_lambda = out$cov_vec,
    se_lambda = out$se
  )
}


#' Compute loading estimates and their full delta covariance at the MLE
#'
#' For `loading_scale = "standardized"`, evaluates
#' `rho[t,k] = Lambda[t,k] / sqrt(Sigma_total[t,t])` at every numerical
#' fixed-parameter perturbation. This propagates covariance among axes and
#' uncertainty in fitted denominator components such as `Psi` and
#' parameter-dependent link residuals. An optional rotation matrix is treated
#' as fixed, matching the package's existing first-order rotated-SE contract.
#'
#' @param fit A multivariate `gllvmTMB()` fit.
#' @param internal_level Internal loading level (`"B"` or `"W"`).
#' @param loading_scale One of `"raw"` or `"standardized"`.
#' @param T_mat Optional fixed orthogonal rotation matrix.
#'
#' @return A list with `Lambda`, `cov_vec`, `se`, and `loading_scale`.
#'
#' @keywords internal
#' @noRd
.loading_delta_at_mle <- function(fit,
                                  internal_level,
                                  loading_scale = c("raw", "standardized"),
                                  T_mat = NULL) {

  loading_scale <- match.arg(loading_scale)

  if (is.null(fit$sd_report) || !inherits(fit$sd_report, "sdreport"))
    cli::cli_abort(c(
      "Fit does not carry a TMB {.code sdreport}.",
      ">" = "Refit so {.code fit$sd_report} is populated."
    ), call = rlang::caller_env())
  ## #1379: all-non-finite covariance is an error; pdHess = FALSE a warning.
  .confint_require_sdreport(fit, "wald", caller = "loading_ci")
  .wald_warn_nonpd_hessian(fit, "loading")

  lam_name <- paste0("Lambda_", internal_level)
  if (is.null(fit$report[[lam_name]]))
    cli::cli_abort(c(
      "Fit has no {.code {lam_name}} reported.",
      ">" = "Choose a level with a fitted latent loading matrix."
    ))
  Lambda_raw <- as.matrix(fit$report[[lam_name]])
  if (inherits(T_mat, "Matrix")) T_mat <- as.matrix(T_mat)
  .check_loading_delta_inputs(Lambda_raw, T_mat)

  evaluate_loading <- function(report, from_tape = FALSE) {
    value <- report[[lam_name]]
    Lambda <- if (!is.null(value)) as.matrix(value)
    if (!is.numeric(Lambda) || !identical(dim(Lambda), dim(Lambda_raw)) ||
        any(!is.finite(Lambda))) {
      cli::cli_abort(c(
        "The numerical loading report for {.code {lam_name}} is missing, non-finite or has changed dimensions.",
        ">" = "Check the TMB report and refit before computing loading uncertainty."
      ))
    }
    if (!is.null(T_mat)) Lambda <- Lambda %*% T_mat
    if (identical(loading_scale, "raw")) return(Lambda)

    fit_at_par <- fit
    fit_at_par$report <- report
    ## A tape report's eta omits the AGHQ modes; the stored report's does not.
    if (from_tape) fit_at_par$aghq$report_eta_includes_z_B <- FALSE
    .standardize_loadings_by_total_variance(
      fit_at_par,
      Lambda = Lambda,
      level = .canonical_level_name(internal_level)
    )
  }

  Lambda <- evaluate_loading(fit$report)

  obj      <- fit$tmb_obj
  par_best <- obj$env$last.par.best
  random_idx <- if (length(obj$env$random) > 0L)
    obj$env$random else integer(0)
  fixed_idx  <- setdiff(seq_along(par_best), random_idx)

  Lambda_vec <- as.numeric(Lambda)
  n_par <- length(fixed_idx)
  if (is.null(random_idx)) random_idx <- integer()
  if (!is.numeric(par_best) || !is.null(dim(par_best)) || any(!is.finite(par_best)) ||
      !is.function(obj$report) || !is.numeric(random_idx) || !is.null(dim(random_idx)) ||
      any(!is.finite(random_idx)) || any(random_idx != floor(random_idx)) ||
      any(random_idx < 1L | random_idx > length(par_best)) || anyDuplicated(random_idx)) {
    cli::cli_abort(c(
      "Loading uncertainty requires a valid TMB parameter vector and random-effect indices.",
      ">" = "Refit with the native TMB engine and retain the fitted TMB object."
    ))
  }
  V_fixed <- fit$sd_report$cov.fixed
  if (inherits(V_fixed, "Matrix")) V_fixed <- as.matrix(V_fixed)
  .check_loading_covariance(V_fixed, n_par)
  J <- matrix(0, length(Lambda_vec), n_par)
  eps <- 1e-6
  for (p in seq_len(n_par)) {
    par_plus <- par_best
    par_plus[fixed_idx[p]] <- par_plus[fixed_idx[p]] + eps
    rep_plus <- obj$report(par_plus)
    J[, p] <- (as.numeric(evaluate_loading(rep_plus, from_tape = TRUE)) - Lambda_vec) / eps
  }

  cov_lambda <- J %*% V_fixed %*% t(J)
  if (any(!is.finite(cov_lambda))) {
    cli::cli_abort(c(
      "The delta-method loading covariance is non-finite.",
      ">" = "Check parameter scaling and the fitted Hessian before computing intervals."
    ))
  }
  list(
    Lambda = Lambda,
    cov_vec = cov_lambda,
    se = matrix(
      sqrt(pmax(diag(cov_lambda), 0)),
      nrow = nrow(Lambda),
      ncol = ncol(Lambda)
    ),
    loading_scale = loading_scale
  )
}


.check_loading_delta_inputs <- function(Lambda, T_mat) {
  if (!is.matrix(Lambda) || !is.numeric(Lambda) || any(dim(Lambda) == 0L) ||
      any(!is.finite(Lambda))) {
    cli::cli_abort(c(
      "The loading matrix must be a non-empty finite numeric matrix.",
      ">" = "Supply a fitted trait-by-axis loading matrix."
    ))
  }
  if (!is.null(T_mat) && (!is.matrix(T_mat) || !is.numeric(T_mat) ||
      !identical(dim(T_mat), rep(ncol(Lambda), 2L)) || any(!is.finite(T_mat)))) {
    cli::cli_abort(c(
      "Rotation matrix dimension mismatch or non-finite entries.",
      ">" = "Pass a finite numeric square transform with one row and column per latent axis."
    ))
  }
}

.check_loading_covariance <- function(V, size) {
  if (!is.matrix(V) || !is.numeric(V) || !identical(dim(V), rep(size, 2L)) ||
      any(!is.finite(V))) {
    cli::cli_abort(c(
      "Loading uncertainty requires a finite numeric covariance matrix of dimension {size} by {size}.",
      ">" = "Check the covariance dimensions and refit if the Hessian is unavailable."
    ))
  }
}

#' Propagate cov(vec(Λ̂)) through a fixed rotation matrix
#'
#' If `Λ_rot = Λ %*% T` for an orthogonal rotation `T`, then
#' `vec(Λ_rot) = (Tᵀ ⊗ I) vec(Λ)` and
#' `cov(vec(Λ_rot)) = (Tᵀ ⊗ I) cov(vec(Λ)) (T ⊗ I)`.
#'
#' This treats `T` as deterministic — a first-order approximation
#' because varimax `T` is itself a function of `Λ̂`. The approximation
#' is good when factors are well-separated.
#'
#' @keywords internal
#' @noRd
.lambda_se_after_rotation <- function(Lambda, cov_vec_lambda, T_mat) {
  if (inherits(Lambda, "Matrix")) Lambda <- as.matrix(Lambda)
  if (inherits(T_mat, "Matrix")) T_mat <- as.matrix(T_mat)
  if (inherits(cov_vec_lambda, "Matrix")) cov_vec_lambda <- as.matrix(cov_vec_lambda)
  .check_loading_delta_inputs(Lambda, T_mat)
  if (is.null(T_mat)) {
    cli::cli_abort(c(
      "Rotation matrix dimension mismatch.",
      ">" = "Pass a square rotation matrix or an identity matrix for unrotated loadings."
    ))
  }
  n  <- nrow(Lambda)
  d  <- ncol(Lambda)
  .check_loading_covariance(cov_vec_lambda, length(Lambda))
  Lambda_rot <- Lambda %*% T_mat
  J_rot <- t(T_mat) %x% diag(n)            # (n·d) × (n·d)
  cov_rot <- J_rot %*% cov_vec_lambda %*% t(J_rot)
  list(
    Lambda    = Lambda_rot,
    cov_vec   = cov_rot,
    se_lambda = matrix(sqrt(pmax(diag(cov_rot), 0)), nrow = n, ncol = d)
  )
}


.check_loading_rho_se <- function(rho, se_rho) {
  if (!is.numeric(rho) || !is.numeric(se_rho) || length(rho) != length(se_rho) ||
      (!is.null(dim(rho)) && !is.null(dim(se_rho)) && !identical(dim(rho), dim(se_rho)))) {
    cli::cli_abort(c(
      "Standardised loading estimates and SEs must be numeric with matching lengths and compatible dimensions.",
      ">" = "Pass one standard error per loading in the same order."
    ))
  }
  if (any(!is.finite(rho)) || any(!is.finite(se_rho))) {
    cli::cli_abort(c(
      "Standardised loading estimates and SEs must be finite.",
      ">" = "Check the fitted loading estimates and their delta-method covariance."
    ))
  }
  if (any(se_rho < 0) || any(abs(rho) > 1 + sqrt(.Machine$double.eps))) {
    cli::cli_abort(c(
      "Standardised loadings must be in [-1, 1] and SEs must be non-negative.",
      ">" = "Check the standardization denominator and supply non-negative standard errors."
    ))
  }
}

#' Asymmetric Wald CI on a standardised loading via Fisher-z
#'
#' Pipeline: rho -> z = atanh(rho) -> symmetric Wald on z -> tanh. The
#' caller supplies SE(rho) from the complete joint delta method. The returned
#' bounds are therefore on the standardised-loading scale and lie in (-1, 1).
#'
#' Vectorised over entries.
#'
#' @param rho numeric vector of standardised-loading estimates.
#' @param se_rho numeric vector of delta-method SEs on the same scale.
#' @param conf_level confidence level (scalar in (0, 1)).
#'
#' @return list with `lower`, `upper`, `rho_hat`, `z_hat`, and `se_z`.
#'
#' @keywords internal
#' @noRd
.lambda_ci_asym <- function(rho, se_rho, conf_level = 0.95) {

  .check_loading_rho_se(rho, se_rho)
  if (!is.numeric(conf_level) || length(conf_level) != 1L || !is.null(dim(conf_level)) ||
      !is.finite(conf_level) || conf_level <= 0 || conf_level >= 1) {
    cli::cli_abort(c(
      "{.arg conf_level} must be a finite scalar strictly between 0 and 1.",
      ">" = "Set {.code conf_level = 0.95} for a 95% interval."
    ))
  }
  if (any(abs(rho[se_rho > 0]) >= 1 - sqrt(.Machine$double.eps)))
    cli::cli_abort(c(
      "Fisher-z loading intervals are unavailable at the boundary {.code |rho| = 1}.",
      ">" = "Use {.code method = \"wald\"} with {.code loading_scale = \"standardized\"} instead."
    ))

  fixed <- se_rho == 0
  rho_hat <- pmin(pmax(rho, -1 + .Machine$double.eps),
                  1 - .Machine$double.eps)
  z_hat   <- atanh(rho_hat)
  se_z    <- se_rho / pmax(1 - rho_hat^2, .Machine$double.eps)
  zcrit   <- stats::qnorm((1 - conf_level) / 2, lower.tail = FALSE)

  z_lo <- z_hat - zcrit * se_z
  z_hi <- z_hat + zcrit * se_z
  rho_lo <- tanh(z_lo)
  rho_hi <- tanh(z_hi)
  rho_lo[fixed] <- rho[fixed]
  rho_hi[fixed] <- rho[fixed]

  list(
    lower   = rho_lo, upper = rho_hi,
    rho_hat = rho_hat,   z_hat = z_hat, se_z = se_z
  )
}


#' Build eye-shaped polygon coordinates from the Gaussian sampling density
#'
#' For each row in `df`, generates `n` points around a lens-shaped polygon
#' centred at `(x_pos, estimate)`, with vertical extent `[lower, upper]`
#' and **horizontal width proportional to the Gaussian sampling density**
#' `exp(-((y - estimate) / se)^2 / 2)`. Peak width is `width_max` at the
#' estimate; at the 95% CI bound (≈ 1.96 SE) the width is about 14.6% of
#' peak, giving a visually clear lens taper that the earlier ellipse
#' shape (`sqrt(1 - rel^2)`) did not produce at typical panel aspect
#' ratios.
#'
#' This is the geometry of the Confidence Eye (a.k.a. "raindrop") plot:
#' the polygon's *shape* IS the sampling distribution of $\hat\Lambda$,
#' truncated to the CI bounds. The reader sees not just *where* the
#' estimate lies and *how wide* the interval is, but also that the
#' distribution is concentrated near the centre.
#'
#' Pinned entries (`se == 0`) emit no polygon — their hollow point is
#' drawn by the caller via `geom_point`.
#'
#' @param df Data frame with columns `estimate`, `se`, `lower`, `upper`.
#' @param x_pos Numeric vector, length `nrow(df)`. Where each polygon is
#'   centred on the horizontal axis.
#' @param width_max Maximum half-width at the estimate. Defaults to 0.7
#'   (i.e. 70% of one x-axis unit) — visible lens shape at typical
#'   panel densities (20 species per panel); raise/lower as needed for
#'   denser/sparser panels.
#' @param n Polygon vertex count per side. 60 gives a visually smooth
#'   eye without dominating the SVG size.
#'
#' @return A long data frame with columns `.id` (polygon group), `x`,
#'   `y`. Rows for pinned entries are absent.
#'
#' @keywords internal
#' @noRd
.eye_polygon_df <- function(df, x_pos, width_max = 0.7, n = 60L) {
  needed <- c("estimate", "se", "lower", "upper")
  if (!is.data.frame(df) || !all(needed %in% names(df)))
    cli::cli_abort(c(
      "{.code df} must have columns {.code {needed}}.",
      ">" = "Pass a data frame of loading estimates, SEs and interval bounds."
    ))
  if (!all(vapply(df[needed], function(x) {
    is.null(dim(x)) && (is.numeric(x) || (is.logical(x) && all(is.na(x))))
  }, logical(1)))) {
    cli::cli_abort(c(
      "Confidence-eye estimates, SEs and bounds must be numeric.",
      ">" = "Pass numeric columns and use {.code NA_real_} for missing values."
    ))
  }
  if (!is.numeric(x_pos) || !is.null(dim(x_pos)) || length(x_pos) != nrow(df) ||
      any(!is.finite(x_pos)))
    cli::cli_abort(c(
      "{.code x_pos} must have length {.code nrow(df)} and contain finite numeric positions.",
      ">" = "Pass one finite horizontal position per row."
    ))
  if (!is.numeric(width_max) || length(width_max) != 1L || !is.null(dim(width_max)) ||
      !is.finite(width_max) || width_max < 0 || !is.numeric(n) || length(n) != 1L ||
      !is.null(dim(n)) || !is.finite(n) || n < 2 || n != floor(n) || n > .Machine$integer.max) {
    cli::cli_abort(c(
      "Confidence-eye width must be finite and non-negative, and n must be an integer of at least two.",
      ">" = "Set {.code width_max = 0.7} and {.code n = 60L}."
    ))
  }

  out_list <- vector("list", nrow(df))
  for (i in seq_len(nrow(df))) {
    est <- df$estimate[i]; se <- df$se[i]
    lo  <- df$lower[i];    hi <- df$upper[i]
    xp  <- x_pos[i]
    ## Skip pinned or degenerate entries; their hollow point is handled
    ## by geom_point. We don't require `se` to be available -- the profile
    ## path doesn't compute a delta-method SE but still produces a usable
    ## CI -- so we derive an effective SE from the CI width when `se` is
    ## missing (Gaussian back-of-the-envelope: 95% half-width / 1.96).
    if (!is.finite(est) || !is.finite(lo) || !is.finite(hi) ||
        !is.finite(hi - lo) || is.infinite(se) ||
        (hi - lo) < .Machine$double.eps * 10)
      next
    se_eff <- if (is.na(se) || se <= 0) (hi - lo) / (2 * 1.96) else se
    y_seq <- seq(lo, hi, length.out = n)
    ## Gaussian density width (truncated to the CI). Peak = width_max at
    ## y = est; ~14.6% of peak at the 95% CI bound; sharp lens taper.
    w_at <- width_max * exp(-0.5 * ((y_seq - est) / se_eff)^2)
    out_list[[i]] <- data.frame(
      .id = i,
      x   = c(xp - w_at / 2, xp + rev(w_at) / 2),
      y   = c(y_seq,         rev(y_seq))
    )
  }
  out_list <- out_list[!vapply(out_list, is.null, logical(1))]
  if (length(out_list) == 0L)
    return(data.frame(.id = integer(0), x = numeric(0), y = numeric(0)))
  do.call(rbind, out_list)
}


#' Asymmetric Wald retention probability P(|rho_{i,k}| > threshold_rho)
#'
#' The retention question lives naturally on the standardised loading
#' scale (Comrey-Lee 0.30 / 0.40 / 0.50 thresholds are ρ-scale
#' conventions). On the z = atanh(ρ) scale the sampling distribution
#' is approximately Normal, so the probability is a closed-form pnorm
#' calculation.
#'
#' @param rho,se_rho see `.lambda_ci_asym()`.
#' @param threshold_rho threshold on the standardised loading scale
#'   (e.g. 0.30 for Comrey-Lee). Scalar.
#'
#' @return numeric vector of retention probabilities between 0 and 1.
#'
#' @keywords internal
#' @noRd
.salience_prob_asym <- function(rho, se_rho, threshold_rho) {
  .check_loading_rho_se(rho, se_rho)
  if (!is.numeric(threshold_rho) || length(threshold_rho) != 1L ||
      !is.null(dim(threshold_rho)) || !is.finite(threshold_rho) ||
      threshold_rho < 0 || threshold_rho > 1) {
    cli::cli_abort(c(
      "{.arg threshold_rho} must be a finite scalar in [0, 1].",
      ">" = "Supply a standardized loading threshold such as {.code 0.30}."
    ))
  }
  rho_hat <- pmin(pmax(rho, -1 + .Machine$double.eps),
                  1 - .Machine$double.eps)
  z_hat   <- atanh(rho_hat)
  se_z    <- se_rho / pmax(1 - rho_hat^2, .Machine$double.eps)
  z_c     <- atanh(threshold_rho)

  fixed <- se_rho == 0
  prob <- numeric(length(rho))
  prob[!fixed] <-
    stats::pnorm((z_c - z_hat[!fixed]) / se_z[!fixed], lower.tail = FALSE) +
        stats::pnorm((-z_c - z_hat[!fixed]) / se_z[!fixed])
  prob[fixed] <- as.numeric(abs(rho[fixed]) > threshold_rho)
  prob
}
