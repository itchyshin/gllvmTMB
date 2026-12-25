## `vcov()` and `coef()` for multi-trait fits.
##
## Added 2026-08-04. The `@return` block of `gllvmTMB()` had claimed for some
## time that "S3 methods such as tidy(), predict(), vcov(), logLik() etc.
## dispatch on gllvmTMB". An audit of every generic it named found `vcov()` and
## `coef()` were registered ONLY for the variational `gllvmTMB_va` class, where
## they deliberately refuse -- so on an ordinary multi-trait fit both raised R's
## "no applicable method". The documentation was corrected first, and these two
## methods make the original promise true.
##
## Both read what the fit already carries; neither computes anything new.

#' Fixed-effect estimates and covariance for a multi-trait fit
#'
#' `coef()` returns the fixed-effect point estimates; `vcov()` returns their
#' covariance matrix, taken from the fit's TMB `sdreport()`.
#'
#' @param object A fitted multivariate model returned by [gllvmTMB()].
#' @param corr If `TRUE`, return the correlation matrix of the fixed-effect
#'   estimates ([stats::cov2cor()]) with the same names; if `FALSE` (default),
#'   return the Wald covariance matrix.
#' @param ... Ignored, present for S3 consistency.
#'
#' @return
#' `coef()`: a named numeric vector, one entry per fixed-effect term
#' (`object$X_fix_names`).
#'
#' `vcov()`: a square numeric matrix with those same names on both margins.
#' Rows and columns for coefficients held fixed via `Xcoef_fixed` are `NA` --
#' a fixed parameter was not estimated, so it has no sampling covariance.
#' With `corr = TRUE` the entries are correlations and those rows stay `NA`.
#' When the Hessian is not positive-definite (`pdHess = FALSE`) every entry is
#' `NA`, with a warning, because the computed covariance is not reliable.
#'
#' @section Point estimates need no standard errors:
#' `coef()` works on any fit, including one made with
#' `gllvmTMBcontrol(se = FALSE)` -- point estimates are this package's supported
#' claim and do not depend on `sdreport()`. `vcov()` does depend on it, and
#' raises the same typed errors [confint()] does when it is missing
#' (`gllvmTMB_confint_no_sdreport`) or non-finite
#' (`gllvmTMB_confint_nonfinite_se`), naming `standard_errors()` as the remedy
#' in the first case. The conditions are shared deliberately: a caller that
#' handles one should handle the other.
#'
#' @section What this covariance is:
#' The fixed-effect block of the single TMB `sdreport()` the fit already
#' carries -- a Wald covariance, with exactly the caveats any Wald quantity
#' from this package carries. It is not a resampled or profiled quantity, and
#' no interval built from it has certified coverage. `vcov()` refuses a fit
#' with non-unit likelihood weights: that fit targets a weighted estimating
#' objective and has no certified sandwich covariance.
#' With a finite loading ridge, fixed-effect normal priors, or a named-kernel
#' Psi SD prior, this is local approximate posterior covariance at the MAP
#' point, conditional on the chosen penalty or prior. Prior-penalized fits
#' record that interpretation in the `inference_status` attribute. Sampling
#' coverage is not certified; ordinary interval helpers refuse prior-penalized
#' fits.
#'
#' @seealso [standard_errors()] to compute the `sdreport()` after fitting;
#'   [confint()] for intervals; [summary()] for a coefficient table.
#' @name gllvmTMB_multi-vcov
#' @examples
#' ## Simulate 40 sites, each visited twice. Four traits share one latent
#' ## site axis, each trait also has its own site-level variation, and
#' ## three of them respond to temperature.
#' set.seed(2)
#' n_site <- 40
#' dat <- data.frame(
#'   site = factor(rep(seq_len(n_site), each = 2)),
#'   temp = rnorm(2 * n_site)
#' )
#' z <- rnorm(n_site)                # latent site scores
#' lambda <- c(0.9, 0.7, 0.6, -0.5)  # loadings on that axis
#' slope <- c(0.5, 0, -0.3, 0.2)     # true temperature effects
#' for (j in 1:4) {
#'   site_eff <- lambda[j] * z + rnorm(n_site, sd = 0.5)
#'   dat[[paste0("y", j)]] <- slope[j] * dat$temp +
#'     site_eff[dat$site] + rnorm(nrow(dat), sd = 0.5)
#' }
#'
#' fit <- gllvmTMB(
#'   traits(y1, y2, y3, y4) ~ 1 + temp +
#'     latent(1 | site, d = 1, unique = TRUE),
#'   data = dat, family = gaussian(), unit = "site"
#' )
#'
#' ## coef(): the fixed effects only -- an intercept and a temperature
#' ## slope for each trait. Loadings and variances are not included.
#' coef(fit)
#'
#' ## vcov(): the covariance of those estimates. It is read from the
#' ## standard-error step (TMB's sdreport()) that gllvmTMB() runs by
#' ## default. A fit made with gllvmTMBcontrol(se = FALSE) skips that
#' ## step: coef() still works there, but vcov() stops until you run
#' ## fit <- standard_errors(fit).
#' V <- vcov(fit)
#' ## The intercepts of different traits covary, because the traits share
#' ## site effects; the temperature slopes barely covary.
#' round(V, 3)
#'
#' ## The square roots of the diagonal are the Wald standard errors shown
#' ## by summary(fit). Intervals built from them are approximate; their
#' ## coverage is not certified.
#' sqrt(diag(V))
NULL

#' @rdname gllvmTMB_multi-vcov
#' @export
coef.gllvmTMB_multi <- function(object, ...) {
  nm <- .multi_checked_fix_names(object)
  if (length(nm) == 0L) {
    return(stats::setNames(numeric(0), character(0)))
  }
  ## Use the existing extractor: it knows about mapped parameters and fits
  ## made without an sdreport. Never require a covariance for point estimates.
  values <- tryCatch(
    .gllvmTMB_b_fix_values(object),
    error = function(e) {
      cli::cli_abort(c(
        "Cannot extract fixed-effect parameters from object.",
        "x" = "The fitted parameter components are missing or corrupted.",
        ">" = "Use the original gllvmTMB_multi fit or refit the model."
      ), parent = e)
    }
  )
  if (!is.numeric(values) || !is.null(dim(values)) ||
      length(values) != length(nm) || any(!is.finite(values))) {
    cli::cli_abort(c(
      "Invalid fixed-effect parameters in object.",
      "x" = "Expected {length(nm)} finite numeric coefficient values matching X_fix_names.",
      ">" = "Check the fitted parameter vector and refit the model if it is incomplete."
    ))
  }
  stats::setNames(as.numeric(values), nm)
}

#' @rdname gllvmTMB_multi-vcov
#' @export
vcov.gllvmTMB_multi <- function(object, corr = FALSE, ...) {
  nm <- .multi_checked_fix_names(object)
  if (!is.logical(corr) || !is.null(dim(corr)) || length(corr) != 1L ||
      is.na(corr)) {
    cli::cli_abort(c(
      "corr must be a single non-missing logical value.",
      "x" = "Only a scalar TRUE or FALSE selects a covariance or correlation matrix.",
      ">" = "Use corr = FALSE for covariances or corr = TRUE for correlations."
    ))
  }
  .gllvmTMB_mspl_assert_inference(object, "vcov")
  .gllvmTMB_require_unweighted_inference(object, "vcov", prior_curvature = TRUE)
  if (length(nm) == 0L) {
    return(matrix(numeric(0), 0L, 0L))
  }

  ## Do not let malformed report containers trigger an opaque `$` error in
  ## the shared Wald gate. A genuinely absent report still goes through that
  ## gate, retaining the package's shared no-sdreport condition and remedy.
  sdr <- object[["sd_report"]]
  if (!is.null(sdr) && (!is.list(sdr) || is.data.frame(sdr) ||
      !is.null(attr(sdr, "dim", exact = TRUE)))) {
    cli::cli_abort(c(
      "Invalid sd_report in object.",
      "x" = "The standard-error report is not a valid report container.",
      ">" = "Recompute standard errors with standard_errors() or refit the model."
    ), class = "gllvmTMB_confint_no_sdreport")
  }
  if (!is.null(sdr)) {
    par_fixed <- sdr[["par.fixed"]]
    if (!is.null(par_fixed) && (!is.numeric(par_fixed) ||
        !is.null(dim(par_fixed)) || any(!is.finite(par_fixed)))) {
      cli::cli_abort(c(
        "Invalid par.fixed in sd_report.",
        "x" = "The estimated parameter vector must be numeric, finite and one-dimensional.",
        ">" = "Recompute standard errors with standard_errors() or refit the model."
      ), class = "gllvmTMB_confint_nonfinite_se")
    }
    cv <- sdr[["cov.fixed"]]
    if (inherits(cv, "Matrix")) {
      cv <- as.matrix(cv)
      ## The shared Wald gate must see the same base matrix we extract.
      sdr[["cov.fixed"]] <- cv
      object[["sd_report"]] <- sdr
    }
    if (!is.null(cv) && (!is.matrix(cv) || !is.numeric(cv) ||
        nrow(cv) != ncol(cv))) {
      cli::cli_abort(c(
        "Invalid cov.fixed in sd_report.",
        "x" = "The estimated-parameter covariance must be a square numeric matrix.",
        ">" = "Recompute standard errors with standard_errors() or refit the model."
      ), class = "gllvmTMB_confint_nonfinite_se")
    }
  }

  ## Same gate and condition classes as confint()'s Wald path. vcov() has
  ## no method argument, so do not offer method = "profile" (#1580).
  .confint_require_sdreport(object, method = "wald", caller = "vcov",
                            route = NULL)

  if (!is.null(wald_bad <- .gllvmTMB_wald_unusable_reason(object))) {
    out <- matrix(NA_real_, length(nm), length(nm), dimnames = list(nm, nm))
    attr(out, "inference_status") <- wald_bad
    .fixef_warn_nonpd_hessian()
    return(out)
  }

  out <- matrix(NA_real_, length(nm), length(nm), dimnames = list(nm, nm))
  if (!is.null(object[["fixed_effect_priors"]]) ||
      !is.null(object[["kernel_psi_sd_prior"]])) {
    attr(out, "inference_status") <- "local_approximate_posterior_curvature"
  }
  ## The shared gate normally rejects a missing report. Keep a defensive
  ## fallback for alternate report implementations and incomplete objects.
  if (is.null(sdr)) {
    cli::cli_abort(c(
      "vcov() requires an sd_report.",
      "x" = "The fitted object has no standard-error report.",
      ">" = "Run standard_errors() on the fit before calling vcov()."
    ), class = "gllvmTMB_confint_no_sdreport")
  }
  status <- tryCatch(
    .gllvmTMB_xcoef_status(object),
    error = function(e) {
      cli::cli_abort(c(
        "Cannot determine fixed-effect parameter status in object.",
        "x" = "The coefficient mapping is missing or corrupted.",
        ">" = "Use an intact fitted object with its original Xcoef_fixed mapping."
      ), parent = e)
    }
  )
  if ((!is.character(status) && !is.factor(status)) ||
      !is.null(dim(status)) || length(status) != length(nm) || anyNA(status)) {
    cli::cli_abort(c(
      "Invalid fixed-effect parameter status in object.",
      "x" = "The coefficient mapping does not match X_fix_names.",
      ">" = "Restore the original coefficient mapping or refit the model."
    ))
  }
  free <- status != "fixed"
  if (!any(free)) {
    return(out)
  }
  if (is.null(cv) || length(cv) == 0L) {
    cli::cli_abort(c(
      "Missing cov.fixed in sd_report.",
      "x" = "No covariance matrix is available for the estimated fixed effects.",
      ">" = "Recompute standard errors with standard_errors() or refit the model."
    ), class = "gllvmTMB_confint_nonfinite_se")
  }
  if (!is.null(par_fixed) && length(par_fixed) != nrow(cv)) {
    cli::cli_abort(c(
      "Inconsistent par.fixed and cov.fixed in sd_report.",
      "x" = "The parameter count does not match the covariance dimensions.",
      ">" = "Recompute standard errors from the original fitted object."
    ), class = "gllvmTMB_confint_nonfinite_se")
  }

  ## `cov.fixed` covers the ESTIMATED parameters only, and its rows are named
  ## by parameter block. Coefficients held fixed via `Xcoef_fixed` never enter
  ## it, so the block can be shorter than `nm` -- align on the free ones rather
  ## than assuming a 1:1 correspondence.
  rn <- rownames(cv)
  cn <- colnames(cv)
  if (is.null(rn) || anyNA(rn) || any(!nzchar(trimws(rn))) ||
      (!is.null(cn) && !identical(unname(rn), unname(cn)))) {
    cli::cli_abort(c(
      "Invalid cov.fixed parameter names in sd_report.",
      "x" = "The covariance rows must identify parameter blocks and match the columns.",
      ">" = "Restore the original covariance dimnames or recompute standard errors."
    ), class = "gllvmTMB_confint_nonfinite_se")
  }
  idx <- which(rn == "b_fix")
  if (length(idx) == sum(free)) {
    keep <- idx
  } else if (length(idx) == length(nm)) {
    ## Some report layouts contain the full block, including mapped terms.
    keep <- idx[free]
  } else {
    cli::cli_abort(c(
      "Invalid b_fix block in cov.fixed.",
      "x" = "Found {length(idx)} covariance rows for {sum(free)} estimated fixed effects.",
      ">" = "Check the parameter mapping and recompute standard errors from the original fit."
    ), class = "gllvmTMB_confint_nonfinite_se")
  }
  block <- cv[keep, keep, drop = FALSE]
  ## Do not turn missing or non-finite covariance entries into infinite
  ## correlations. The shared Wald gate remains authoritative for unusable SEs.
  if (!isTRUE(corr) && any(!is.finite(block))) {
    cli::cli_abort(c(
      "Non-finite fixed-effect covariance in cov.fixed.",
      "x" = "The estimated covariance block contains missing or infinite entries.",
      ">" = "Check model convergence and recompute standard errors before requesting vcov()."
    ), class = "gllvmTMB_confint_nonfinite_se")
  }
  ## Allow numerical roundoff, but never return a materially asymmetric
  ## covariance. In correlation mode paired non-finite cells become NA.
  upper <- upper.tri(block)
  a <- block[upper]
  b <- t(block)[upper]
  finite <- is.finite(a) & is.finite(b)
  if (any(is.finite(a) != is.finite(b)) ||
      any(abs(a[finite] - b[finite]) > sqrt(.Machine$double.eps) *
          pmax(abs(a[finite]), abs(b[finite]), .Machine$double.xmin))) {
    cli::cli_abort(c(
      "Asymmetric fixed-effect covariance in cov.fixed.",
      "x" = "Opposite entries of the estimated covariance block disagree.",
      ">" = "Recompute standard errors from the original fitted object."
    ), class = "gllvmTMB_confint_nonfinite_se")
  }
  block[upper] <- b
  out[free, free] <- block
  if (isTRUE(corr)) {
    ## Coefficients without a finite, positive variance (for example held
    ## fixed via `Xcoef_fixed`) are NA. Assigning in place keeps the names
    ## and `inference_status`.
    valid <- is.finite(diag(out)) & diag(out) > 0
    if (any(valid)) {
      sub <- out[valid, valid, drop = FALSE]
      sub[!is.finite(sub)] <- NA_real_
      sub <- stats::cov2cor(sub)
      sub[!is.finite(sub)] <- NA_real_
      upper <- upper.tri(sub)
      sub[upper] <- t(sub)[upper]
      out[valid, valid] <- sub
    }
    out[!valid, ] <- NA_real_
    out[, !valid] <- NA_real_
  }
  out
}

.multi_checked_fix_names <- function(object) {
  if (!inherits(object, "gllvmTMB_multi") || !is.list(object) ||
      is.data.frame(object) || !is.null(attr(object, "dim", exact = TRUE))) {
    cli::cli_abort(c(
      "object must be a fitted gllvmTMB_multi object.",
      "x" = "The supplied object does not have the expected fitted-model structure.",
      ">" = "Pass the intact multivariate fit returned by gllvmTMB()."
    ))
  }
  ## NULL is the historical representation for a fit without fixed effects.
  ## Exact indexing avoids accidentally matching similarly named components.
  nm <- object[["X_fix_names"]] %||% character(0)
  if (!is.character(nm) || !is.null(dim(nm)) || anyNA(nm) ||
      any(!nzchar(trimws(nm)))) {
    cli::cli_abort(c(
      "Invalid X_fix_names in object.",
      "x" = "Fixed-effect names must be a character vector of non-missing, non-empty labels.",
      ">" = "Restore the original coefficient names or refit the model."
    ))
  }
  nm
}
