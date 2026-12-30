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
#'   site_eff <- lambda[j] * z + rnorm(n_site, sd = 0.6)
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
  nm <- object$X_fix_names %||% character(0)
  if (length(nm) == 0L) {
    return(stats::setNames(numeric(0), character(0)))
  }
  stats::setNames(as.numeric(.gllvmTMB_b_fix_values(object)), nm)
}

#' @rdname gllvmTMB_multi-vcov
#' @export
vcov.gllvmTMB_multi <- function(object, corr = FALSE, ...) {
  .gllvmTMB_mspl_assert_inference(object, "vcov")
  .gllvmTMB_require_unweighted_inference(object, "vcov", prior_curvature = TRUE)
  nm <- object$X_fix_names %||% character(0)
  if (length(nm) == 0L) {
    return(matrix(numeric(0), 0L, 0L))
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

  cv <- object$sd_report$cov.fixed
  out <- matrix(NA_real_, length(nm), length(nm), dimnames = list(nm, nm))
  if (!is.null(object$fixed_effect_priors) ||
      !is.null(object$kernel_psi_sd_prior)) {
    attr(out,"inference_status") <- "local_approximate_posterior_curvature"
  }
  if (is.null(cv) || length(cv) == 0L) {
    return(out)
  }

  ## `cov.fixed` covers the ESTIMATED parameters only, and its rows are named
  ## by parameter block. Coefficients held fixed via `Xcoef_fixed` never enter
  ## it, so the block can be shorter than `nm` -- align on the free ones rather
  ## than assuming a 1:1 correspondence.
  idx <- which(rownames(cv) == "b_fix")
  if (length(idx) == 0L) {
    return(out)
  }
  free <- .gllvmTMB_xcoef_status(object) != "fixed"

  if (length(idx) == sum(free)) {
    out[free, free] <- cv[idx, idx, drop = FALSE]
  } else if (length(idx) >= length(nm)) {
    keep <- idx[seq_along(nm)]
    out[] <- cv[keep, keep, drop = FALSE]
  }
  if (isTRUE(corr)) {
    ## Coefficients without a finite, positive variance (for example held
    ## fixed via `Xcoef_fixed`) are NA. Assigning in place keeps the names
    ## and `inference_status`.
    valid <- is.finite(diag(out)) & diag(out) > 0
    if (any(valid)) {
      out[valid, valid] <- stats::cov2cor(out[valid, valid, drop = FALSE])
    }
    out[!valid, ] <- NA_real_
    out[, !valid] <- NA_real_
  }
  out
}
