## Wald (delta-method) confidence intervals on random-slope standard
## deviations, read off `sdreport()` ADREPORT()ed quantities.
##
## SLICE 1 (2026-08-18): the ordinary augmented-diagonal latent()/unique()
## route only (`theta_diag_B_slope`, `src/gllvmTMB.cpp:1606`, a genuine
## univariate log-SD parameter). `exp(theta +/- z * se(theta))` on the raw
## parameter and its `cov.fixed` SE is an exact transformed Wald interval --
## no Jacobian, no hand-indexing.
##
## SLICE 2 (2026-08-19): extends coverage to the two routes slice 1
## deliberately refused (register row CI-15) -- the phylogenetic Cholesky
## augmented-slope route (`theta_dep_chol`, `fit$use$phylo_dep_slope`) and
## the loadings-only augmented random-slope route (`theta_rr_B_slope` with
## no diagonal companion). Both need a MULTIVARIATE delta method: the
## marginal slope variance is a quadratic form in several packed parameters
## (e.g. `Var(slope_t) = L21_t^2 + exp(diag_slope_t)^2` for the phylo
## Cholesky block), not a single log-SD. The robust way to run that delta
## method is `ADREPORT()` inside the C++ template
## (`src/gllvmTMB.cpp`: `sd_b` in the `theta_dep_chol` branch,
## `sd_rr_B_slope` alongside `Sigma_B_slope`, `sd_B_slope_total` alongside
## `Sigma_B_unique_slope`) so `sdreport()` differentiates the exact packed
## expression and this file only reads the named result out of
## `summary(fit$sd_report, "report")` -- never re-deriving positions by
## hand-indexing `cov.fixed` against a copied packing convention. That
## hand-indexing failure mode is not hypothetical: a first attempt at the
## phylo route indexed `theta_dep_chol` entries 2/5/8 instead of the
## correct 2/4/6 and exponentiated a raw off-diagonal entry as if it were a
## log-SD (`dev/slope-interval-feasibility-RESULTS.md`).
##
## When BOTH `theta_diag_B_slope` and `theta_rr_B_slope` are present (the
## default combination for `latent(...)`, which folds in the diagonal Psi
## companion by default), `estimate` for the diagonal route remains the
## per-trait UNIQUE (Psi) component of slope variance only (unchanged from
## slice 1) -- but `total_sd` now ALSO carries an interval
## (`total_lower`/`total_upper`), read from the C++-side
## `sd_B_slope_total = sqrt(diag(Sigma_B_slope) + diag(Sigma_B_unique_slope))`
## ADREPORT, which differentiates through BOTH parameter blocks jointly (an
## R-side sum of two independently-computed SEs could not do this
## correctly, because it would ignore any correlation between
## `theta_rr_B_slope` and `theta_diag_B_slope` in the Hessian).
##
## Reference: `dev/fable-extractor-recommendation.md` (Fable planning
## lens, 2026-08-18), `dev/slope-interval-feasibility-RESULTS.md` (the
## measured facts it rests on) and `dev/S6-slope-sd-ci-review.md` (the
## adversarial review that shaped slice 1 and named the ADREPORT route for
## slice 2) -- all carried in this branch's `dev/` directory so the
## citations below stay resolvable from `main`. Register rows CI-14
## (`partial`, all routes as of slice 2) / CI-15 (unblocked by slice 2;
## see the register for the updated status) in
## `docs/design/35-validation-debt-register.md`.

## ---- Internal helpers shared by every route ------------------------------

#' @noRd
.slope_ci_adreport_lookup <- function(fit, name, n_expected) {
  if (is.null(fit$sd_report) || !inherits(fit$sd_report, "sdreport"))
    return(list(ok = FALSE, reason = "no_sdreport"))
  tab <- tryCatch(summary(fit$sd_report, "report"), error = function(e) NULL)
  if (!(is.matrix(tab) || is.data.frame(tab)) ||
      !all(c("Estimate", "Std. Error") %in% colnames(tab)) ||
      anyDuplicated(colnames(tab)) || !is.numeric(tab[, "Estimate"]) ||
      !is.numeric(tab[, "Std. Error"]))
    return(list(ok = FALSE, reason = "no_report_summary"))
  if (!.ci_guard_integer(n_expected) || !is.character(name) ||
      length(name) != 1L || is.na(name) || !nzchar(name))
    return(list(ok = FALSE, reason = "length_mismatch"))
  rows <- which(rownames(tab) == name)
  if (length(rows) != n_expected)
    return(list(ok = FALSE, reason = "length_mismatch"))
  list(
    ok = TRUE,
    estimate = as.numeric(tab[rows, "Estimate"]),
    se       = as.numeric(tab[rows, "Std. Error"])
  )
}

#' @noRd
.slope_ci_natural_to_log <- function(estimate, se) {
  .slope_ci_guard_pair(estimate, se)
  good <- is.finite(estimate) & estimate > 0
  theta <- se_theta <- rep(NA_real_, length(estimate))
  names(theta) <- names(se_theta) <- names(estimate)
  theta[good] <- log(estimate[good])
  usable <- good & is.finite(se) & se >= 0
  se_theta[usable] <- se[usable] / estimate[usable]
  se_theta[!is.finite(se_theta)] <- NA_real_
  list(theta = theta, se_theta = se_theta)
}

.slope_ci_guard_pair <- function(x, y) {
  if (!is.numeric(x) || !is.numeric(y) || !is.null(dim(x)) ||
      !is.null(dim(y)) || !length(x) || length(x) != length(y))
    cli::cli_abort(c(
      "Slope estimates and standard errors must be non-empty numeric vectors of equal length.",
      ">" = "Supply one standard error for each slope estimate without recycling."
    ))
  invisible(NULL)
}

.slope_ci_guard_scale <- function(scale) {
  if (!is.character(scale) || !is.null(dim(scale)) || length(scale) != 1L ||
      is.na(scale) || is.na(pmatch(scale, c("sd", "variance"))))
    cli::cli_abort(c(
      "{.arg scale} must be one of sd or variance.",
      ">" = "Choose sd for standard deviations or variance for squared standard deviations."
    ))
  match.arg(scale, c("sd", "variance"))
}

.slope_ci_guard_traits <- function(fit) {
  traits <- levels(fit$data[[fit$trait_col]])
  if (!length(traits) || anyNA(traits) || any(!nzchar(traits)))
    cli::cli_abort(c(
      "The fitted trait factor has no usable trait levels.",
      ">" = "Refit with a non-empty trait factor before requesting slope intervals."
    ))
  traits
}

#' @noRd
.slope_ci_rows <- function(theta, se_theta, pd_ok, level, scale) {
  .slope_ci_guard_pair(theta, se_theta)
  level <- .drop_scalar_dim(level)
  .ci_guard_level(level)
  scale <- .slope_ci_guard_scale(scale)
  if (!is.logical(pd_ok) || !is.null(dim(pd_ok)) || length(pd_ok) != 1L || is.na(pd_ok))
    cli::cli_abort(c(
      "{.arg pd_ok} must be a single non-missing logical value.",
      ">" = "Supply TRUE only for a positive-definite Hessian, otherwise FALSE."
    ))
  n <- length(theta)
  sd_hat <- exp(theta)
  sd_hat[!is.finite(sd_hat) | sd_hat <= 0] <- NA_real_

  se_blowup <- is.finite(se_theta) & se_theta > 10
  near_zero_relative <- rep(FALSE, n)
  if (n > 1L) {
    for (t in seq_len(n)) {
      others_max <- suppressWarnings(max(sd_hat[-t], na.rm = TRUE))
      if (is.finite(others_max) && others_max > 0 && is.finite(sd_hat[t]))
        near_zero_relative[t] <- (sd_hat[t] / others_max) <= 0.01
    }
  }

  if (!pd_ok) {
    status <- rep("no_pd_hessian", n)
  } else {
    status <- ifelse(
      !is.finite(theta) | !is.finite(sd_hat) | !is.finite(se_theta) |
        se_theta <= 0, "se_nonfinite",
      ifelse(se_blowup, "se_blowup",
      ifelse(near_zero_relative, "near_zero_relative", "ok"))
    )
  }

  z <- stats::qnorm((1 - level) / 2, lower.tail = FALSE)
  estimate <- if (identical(scale, "variance")) sd_hat^2 else sd_hat
  invalid_estimate <- !is.finite(estimate) | estimate <= 0
  estimate[invalid_estimate] <- NA_real_
  if (pd_ok) status[invalid_estimate] <- "se_nonfinite"

  lower <- rep(NA_real_, n)
  upper <- rep(NA_real_, n)
  ok_rows <- status == "ok"
  if (any(ok_rows)) {
    lo_log <- theta[ok_rows] - z * se_theta[ok_rows]
    hi_log <- theta[ok_rows] + z * se_theta[ok_rows]
    if (identical(scale, "variance")) {
      lower[ok_rows] <- exp(2 * lo_log)
      upper[ok_rows] <- exp(2 * hi_log)
    } else {
      lower[ok_rows] <- exp(lo_log)
      upper[ok_rows] <- exp(hi_log)
    }
    invalid_bounds <- ok_rows & (!is.finite(lower) | !is.finite(upper) |
      lower <= 0 | upper <= 0 | lower > upper)
    lower[invalid_bounds] <- upper[invalid_bounds] <- NA_real_
    status[invalid_bounds] <- "se_nonfinite"
  }

  list(estimate = estimate, lower = lower, upper = upper, status = status)
}

#' @noRd
.slope_ci_emit_guard_warnings <- function(status, pd_ok, n) {
  if (!pd_ok) {
    cli::cli_warn(c(
      "Fit's Hessian is not positive-definite at the optimum.",
      "i" = "Returning point estimates only; {.code lower} / {.code upper} are NA for every slope -- Wald inference is unavailable for this fit."
    ))
    return(invisible())
  }
  n_nonfinite <- sum(status == "se_nonfinite")
  if (n_nonfinite > 0L)
    cli::cli_warn(c(
      "{.code se_theta} is non-finite for {n_nonfinite} of {n} slope(s), or the estimate, standard error, or transformed bounds are unusable.",
      "i" = "Returning point estimates only for those rows; {.code lower} / {.code upper} are NA."
    ))
  n_blowup <- sum(status == "se_blowup")
  if (n_blowup > 0L)
    cli::cli_warn(c(
      "{.code se_theta} exceeds 10 on the log scale for {n_blowup} of {n} slope(s) -- essentially information-free.",
      "i" = "Returning point estimates only for those rows; {.code lower} / {.code upper} are NA."
    ))
  n_near_zero <- sum(status == "near_zero_relative")
  if (n_near_zero > 0L)
    cli::cli_warn(c(
      "{n_near_zero} of {n} slope(s) have an SD at most 1% of this fit's largest slope SD -- a likely boundary/Heywood collapse.",
      "i" = "Returning point estimates only for those rows; {.code lower} / {.code upper} are NA."
    ))
  invisible()
}

## ---- Route: phylogenetic Cholesky augmented slope (theta_dep_chol) ------
## `phylo_dep(1 + x1 + ... + xs | species)` / `phylo_indep(1 + x | species)`.
## Sigma_b_dep = Lb Lb' is a FULL (1+s)*T x (1+s)*T unstructured covariance
## over interleaved (intercept, slope_1, ..., slope_s) x trait coordinates
## (`src/gllvmTMB.cpp` ~1909-1944; stride = 1 + s per trait,
## `R/fit-multi.R:4008-4014`). `sd_b(j) = sqrt(Sigma_b_dep(j,j))` is already
## `REPORT()`ed and, as of slice 2, `ADREPORT()`ed, so the marginal slope
## SD's delta-method SE comes directly from `sdreport()`.
#' @noRd
.slope_sd_ci_phylo_dep <- function(fit, level, scale, pd_ok) {
  trait_names <- .slope_ci_guard_traits(fit)
  n_traits <- length(trait_names)
  slope_cols <- fit$use$phylo_dep_slope_cols
  n_phy_slope <- length(slope_cols)
  if (n_phy_slope < 1L)
    cli::cli_abort(c(
      "Internal: {.code fit$use$phylo_dep_slope} is TRUE but {.code phylo_dep_slope_cols} is empty.",
      ">" = "Refit with at least one named phylogenetic slope covariate."
    ))
  if (!is.character(slope_cols) || !is.null(dim(slope_cols)) ||
      anyNA(slope_cols) || any(!nzchar(trimws(slope_cols))) || anyDuplicated(slope_cols))
    cli::cli_abort(c(
      "Invalid phylogenetic slope covariate names.",
      ">" = "Refit with distinct, non-empty slope covariate names."
    ))
  stride <- 1L + n_phy_slope
  C <- stride * n_traits

  report_sd_b <- fit$report[["sd_b"]]
  if (!is.numeric(report_sd_b) || length(report_sd_b) != C)
    cli::cli_abort(c(
      "Internal: {.code fit$report$sd_b} has length {length(report_sd_b)}; expected {C} (= (1 + n_slope) * n_traits) for the phylo_dep/indep slope route.",
      ">" = "Refit to recover the numeric interleaved intercept and slope report."
    ))
  report_sd_b <- as.numeric(report_sd_b)

  adr <- .slope_ci_adreport_lookup(fit, "sd_b", C)
  if (!isTRUE(adr$ok))
    cli::cli_abort(c(
      "Internal: ADREPORTed {.code sd_b} is unavailable or has an unexpected length ({.code {adr$reason}}).",
      "i" = "This should never happen for a fit whose {.code sd_report} is present with {.code fit$use$phylo_dep_slope} TRUE.",
      ">" = "Refit with the current package and standard errors enabled."
    ))
  ## Cross-check: the ADREPORT point estimate must equal the already-
  ## REPORT()ed report$sd_b (same forward computation) -- this is the test
  ## shape that would have caught the 2/5/8-vs-2/4/6 packing bug on day one.
  if (!isTRUE(all.equal(adr$estimate, report_sd_b, tolerance = 1e-6)))
    cli::cli_abort(c(
      "Internal: ADREPORTed {.code sd_b} does not match {.code fit$report$sd_b}; packing mismatch between ADREPORT and REPORT of the same quantity.",
      ">" = "Refit and verify the interleaved intercept and slope packing."
    ))

  trait_idx <- rep(seq_len(n_traits), each = n_phy_slope)
  slope_j <- rep(seq_len(n_phy_slope), times = n_traits)
  full_pos <- (trait_idx - 1L) * stride + 1L + slope_j
  term <- slope_cols[slope_j]

  log_se <- .slope_ci_natural_to_log(adr$estimate[full_pos], adr$se[full_pos])
  rows <- .slope_ci_rows(log_se$theta, log_se$se_theta, pd_ok, level, scale)
  .slope_ci_emit_guard_warnings(rows$status, pd_ok, length(full_pos))

  out <- data.frame(
    trait           = factor(trait_names[trait_idx], levels = trait_names),
    term            = term,
    estimate        = rows$estimate,
    lower           = rows$lower,
    upper           = rows$upper,
    component       = "total",
    total_sd        = exp(log_se$theta), # SD scale whatever `scale` is
    total_lower     = rows$lower,
    total_upper     = rows$upper,
    total_status    = rows$status,
    theta           = log_se$theta,
    se_theta        = log_se$se_theta,
    method          = "wald_log_scale_adreport",
    interval_status = "wald_uncalibrated",
    status          = rows$status,
    scale           = scale,
    stringsAsFactors = FALSE
  )
  attr(out, "calibrated") <- FALSE
  attr(out, "level") <- level
  attr(out, "rr_B_slope_present") <- FALSE
  class(out) <- c("gllvmTMB_slope_ci", class(out))
  out
}

## ---- Route: loadings-only augmented random slope (theta_rr_B_slope,
## no diagonal companion) --------------------------------------------------
## E.g. `latent(0 + trait + (0 + trait):x | unit, d = K, unique = FALSE)`.
## Sigma_B_slope = Lambda_B_slope Lambda_B_slope' over the same 2*n_traits
## interleaved (intercept, slope) x trait coordinates as the diagonal route
## (`src/gllvmTMB.cpp` ~1555-1591). `sd_rr_B_slope(j) = sqrt(Sigma_B_slope(j,j))`
## is a quadratic form in several `theta_rr_B_slope` loading entries, so its
## SE needs the same ADREPORT delta method as the phylo route above.
#' @noRd
.slope_sd_ci_loadings_only <- function(fit, level, scale, pd_ok) {
  trait_names <- .slope_ci_guard_traits(fit)
  n_traits <- length(trait_names)
  n_lhs <- 2L * n_traits

  report_val <- fit$report[["sd_rr_B_slope"]]
  if (!is.numeric(report_val) || length(report_val) != n_lhs)
    cli::cli_abort(c(
      "Internal: {.code fit$report$sd_rr_B_slope} has length {length(report_val)}; expected {n_lhs} (= 2 * n_traits) for the loadings-only augmented slope route.",
      ">" = "Refit to recover the numeric interleaved intercept and slope report."
    ))
  report_val <- as.numeric(report_val)

  adr <- .slope_ci_adreport_lookup(fit, "sd_rr_B_slope", n_lhs)
  if (!isTRUE(adr$ok))
    cli::cli_abort(c(
      "Internal: ADREPORTed {.code sd_rr_B_slope} is unavailable or has an unexpected length ({.code {adr$reason}}).",
      "i" = "This should never happen for a fit whose {.code sd_report} is present with {.code fit$use$rr_B_slope} TRUE and no diagonal companion.",
      ">" = "Refit with the current package and standard errors enabled."
    ))
  if (!isTRUE(all.equal(adr$estimate, report_val, tolerance = 1e-6)))
    cli::cli_abort(c(
      "Internal: ADREPORTed {.code sd_rr_B_slope} does not match {.code fit$report$sd_rr_B_slope}; packing mismatch between ADREPORT and REPORT of the same quantity.",
      ">" = "Refit and verify the interleaved intercept and slope packing."
    ))

  slope_pos <- seq(2L, n_lhs, by = 2L)
  slope_col <- fit$use$rr_B_slope_col %||% fit$use$diag_B_slope_col
  if (!is.character(slope_col) || !is.null(dim(slope_col)) ||
      length(slope_col) != 1L || is.na(slope_col) || !nzchar(trimws(slope_col)))
    cli::cli_abort(c(
      "Could not determine the slope covariate name ({.code fit$use$rr_B_slope_col} / {.code diag_B_slope_col} are both missing).",
      ">" = "Refit with one named slope covariate."
    ))

  log_se <- .slope_ci_natural_to_log(adr$estimate[slope_pos], adr$se[slope_pos])
  rows <- .slope_ci_rows(log_se$theta, log_se$se_theta, pd_ok, level, scale)
  .slope_ci_emit_guard_warnings(rows$status, pd_ok, n_traits)

  out <- data.frame(
    trait           = factor(trait_names, levels = trait_names),
    term            = slope_col,
    estimate        = rows$estimate,
    lower           = rows$lower,
    upper           = rows$upper,
    component       = "total",
    total_sd        = exp(log_se$theta), # SD scale whatever `scale` is
    total_lower     = rows$lower,
    total_upper     = rows$upper,
    total_status    = rows$status,
    theta           = log_se$theta,
    se_theta        = log_se$se_theta,
    method          = "wald_log_scale_adreport",
    interval_status = "wald_uncalibrated",
    status          = rows$status,
    scale           = scale,
    stringsAsFactors = FALSE
  )
  attr(out, "calibrated") <- FALSE
  attr(out, "level") <- level
  attr(out, "rr_B_slope_present") <- TRUE
  class(out) <- c("gllvmTMB_slope_ci", class(out))
  out
}

#' Wald confidence intervals on augmented random-slope standard deviations
#'
#' Per-trait confidence intervals on the standard deviation of an augmented
#' random-slope term. All intervals are delta-method Wald intervals built on
#' the log-SD scale so the bounds stay positive by construction. Three
#' underlying routes are covered, dispatched automatically from the fit's
#' structure:
#' \itemize{
#'   \item The ordinary augmented **diagonal** (Psi) route
#'     (`theta_diag_B_slope`, from `latent(0 + trait + (0 + trait):x |
#'     unit, d = K)` or `unique(...)`). `theta_diag_B_slope` is a genuine
#'     univariate log-SD (`sd = exp(theta)`), so the interval is read
#'     directly off `sdreport()`'s `cov.fixed` -- no Jacobian.
#'   \item The **phylogenetic Cholesky** augmented-slope route
#'     (`theta_dep_chol`, from `phylo_dep(1 + x1 + ... + xs | species)` /
#'     `phylo_indep(1 + x | species)`). The marginal slope SD is a
#'     nonlinear function of several packed Cholesky entries (
#'     `Var(slope_t) = L21_t^2 + exp(diag_slope_t)^2` for a single slope),
#'     so its standard error comes from an `ADREPORT()`ed quantity in the
#'     C++ template (`sd_b`), letting `sdreport()` run the multivariate
#'     delta method against the authoritative packing.
#'   \item The **loadings-only** augmented random-slope route
#'     (`theta_rr_B_slope` with no diagonal companion, e.g.
#'     `latent(..., unique = FALSE)`). The marginal slope variance is a
#'     quadratic form in several loading entries
#'     (`Lambda_B_slope \%*\% t(Lambda_B_slope)`), again handled via an
#'     `ADREPORT()`ed quantity (`sd_rr_B_slope`).
#' }
#'
#' @section Scope boundary -- what this interval IS and IS NOT:
#' Every interval returned by this function is a **transformed Wald
#' interval read off `sdreport()`**, the same inferential instrument as
#' [loading_ci()] and [confint_inspect()]: it uses the asymptotic normal
#' approximation and propagates it through a monotone log/exp transform.
#' It is **not a calibrated coverage statement** -- no repeated-sampling
#' coverage campaign has been run for any of these estimands, and
#' `interval_status = "wald_uncalibrated"` marks every row as such. The
#' calculation is tested; its repeated-sampling coverage is not.
#'
#' When the fit's random-slope term carries BOTH a diagonal Psi companion
#' and a shared loadings component (`theta_rr_B_slope`, the default
#' alongside `theta_diag_B_slope` for ordinary `latent()`), `estimate` for
#' that route is the per-trait UNIQUE (Psi) component of slope variance
#' only -- it excludes the shared loadings contribution to the marginal
#' slope variance, and can understate the total marginal slope SD
#' substantially (measured up to ~45% in a recovery simulation). This
#' restriction travels with the **data**, not only the print method: the
#' `component` column reads `"unique_psi"` in that case (`"total"`
#' otherwise -- including for the phylogenetic and loadings-only routes,
#' where the reported quantity already IS the total marginal slope SD).
#' `total_sd` always reports the total marginal slope SD as a point
#' estimate. `total_lower` / `total_upper` report a genuine interval on
#' that total wherever the C++ template `ADREPORT()`s the combined
#' expression directly (both routes as of this version); `total_status`
#' names the same kill-switch statuses as `status` when that support is
#' present, or `"unavailable"` when it is not (e.g. a fit refit under an
#' older package version whose ADREPORT does not yet exist). A
#' `cli::cli_warn()` fires on the call itself whenever the shared loadings
#' block is present alongside the diagonal route, not only when the result
#' is printed.
#'
#' @param fit A multi-trait `gllvmTMB()` fit with at least one augmented
#'   random-slope structure covered above.
#' @param level Confidence level. Defaults to 0.95.
#' @param scale `"sd"` (default) returns the standard deviation scale;
#'   `"variance"` returns the variance scale (`estimate^2`, bounds
#'   `exp(2 * (theta +/- z * se(theta)))`). Both scales are computed from
#'   the identical `theta` / `se_theta`, so they agree by construction.
#'   `total_sd` is always reported on the SD scale regardless of `scale`;
#'   `total_lower` / `total_upper` follow `scale` like `lower` / `upper`.
#'
#' @return A data frame of class `gllvmTMB_slope_ci`, one row per slope SD
#'   (trait x slope term), with columns:
#'   \describe{
#'     \item{`trait`}{Trait factor level.}
#'     \item{`term`}{The slope covariate name.}
#'     \item{`estimate`, `lower`, `upper`}{On the requested `scale`. `lower`
#'       / `upper` are `NA` whenever `status != "ok"`.}
#'     \item{`component`}{`"unique_psi"` when the diagonal route's fit also
#'       carries a shared loadings block, so `estimate` is only part of the
#'       marginal slope SD; `"total"` otherwise, meaning `estimate` already
#'       is the total marginal slope SD.}
#'     \item{`total_sd`}{Point estimate of the TOTAL marginal slope SD, on
#'       the SD scale regardless of `scale`. Equal to `estimate` when
#'       `component == "total"` and `scale = "sd"`.}
#'     \item{`total_lower`, `total_upper`}{Interval on `total_sd`, on the
#'       requested `scale`. `NA` whenever `total_status != "ok"` or the
#'       supporting ADREPORT is unavailable.}
#'     \item{`total_status`}{Kill-switch status for the `total_sd`
#'       interval; see below. `"unavailable"` when no supporting ADREPORT
#'       exists (only possible for the diagonal route on a stale cached
#'       fit).}
#'     \item{`theta`, `se_theta`}{The log-SD estimate and its standard
#'       error, for auditability. For the diagonal route these are the raw
#'       fixed-effect parameter and its `cov.fixed` SE (unchanged from
#'       slice 1); for the phylogenetic and loadings-only routes these are
#'       derived from an ADREPORTed natural-scale quantity via the delta
#'       method `se(log(X)) = se(X) / X`.}
#'     \item{`method`}{`"wald_log_scale"` for the diagonal route (direct
#'       parameter read), `"wald_log_scale_adreport"` for the phylogenetic
#'       and loadings-only routes (ADREPORT delta method).}
#'     \item{`interval_status`}{Always `"wald_uncalibrated"`.}
#'     \item{`status`}{`"ok"`, `"no_pd_hessian"`, `"se_nonfinite"`,
#'       `"se_blowup"`, or `"near_zero_relative"` -- see Kill-switch guard
#'       below.}
#'     \item{`scale`}{The requested scale, `"sd"` or `"variance"`.}
#'   }
#'   The returned object also carries a hard-coded attribute
#'   `calibrated = FALSE` (never an argument; only a future coverage
#'   certificate can flip this in the source), and the requested `level`.
#'
#' @section Kill-switch guard -- point estimates always, intervals never from a fit that cannot support one:
#' Applied identically to every route. `lower`/`upper` (and, where
#' supported, `total_lower`/`total_upper`) are set to `NA` (with `status`
#' explaining why and a `cli::cli_warn()`) whenever any of:
#' \itemize{
#'   \item `fit$sd_report$pdHess` is `FALSE` (`status = "no_pd_hessian"`,
#'     applies to every row);
#'   \item the log-SD estimate or its standard error is non-finite,
#'     the standard error is non-positive, or the transformed estimate or
#'     bounds cannot be represented as finite positive numbers
#'     (`status = "se_nonfinite"`) -- for the ADREPORT-based routes this
#'     also covers a non-positive natural-scale estimate, which cannot be
#'     logged;
#'   \item `se_theta > 10` on the log scale -- essentially information-free
#'     (an SE of 10 on the log scale means the interval would span
#'     \eqn{e^{40}}); `status = "se_blowup"`;
#'   \item `sd_hat` is at most 1% of the largest `sd_hat` among this fit's
#'     OTHER slope coordinates on the SAME route (only evaluated when there
#'     is more than one to compare against); `status = "near_zero_relative"`,
#'     mirroring the package's relative-to-siblings convention for a
#'     collapsed variance component (`psi_rel_thresh` / `near_zero_psi_*`).
#' }
#' The point estimate (`estimate`, `theta`) is always returned. A
#' non-positive-definite Hessian disqualifies standard errors, but not
#' point estimates.
#'
#' @seealso [loading_ci()] for the equivalent interval on Lambda entries;
#'   [extract_Sigma()] with `level = "unit_slope"` or `level = "phy"` for
#'   the full augmented covariance (point estimates only).
#'
#' @examples
#' set.seed(1)
#' # Two traits (t1, t2) measured on five occasions for each of 60
#' # individuals. An environmental covariate x is recorded once per
#' # occasion and applies to both traits.
#' n_ind <- 60
#' dat <- expand.grid(occasion = 1:5, individual = factor(1:n_ind),
#'                    trait = factor(c("t1", "t2")))
#' dat$x <- rep(rnorm(5 * n_ind), times = 2)
#'
#' # Each individual has its own intercept and its own slope on x for each
#' # trait, in the order (t1 intercept, t1 slope, t2 intercept, t2 slope).
#' # Two latent axes generate them: the first shifts both intercepts, the
#' # second shifts both slopes. The true slope SDs are 0.5 and 0.4.
#' Lambda <- cbind(c(0.8, 0, 0.6, 0), c(0, 0.5, 0, 0.4))
#' coefs <- matrix(rnorm(2 * n_ind), n_ind) %*% t(Lambda)
#' ind <- as.integer(dat$individual)
#' tr <- as.integer(dat$trait)
#' dat$value <- c(0.2, -0.1)[tr] + c(0.3, -0.2)[tr] * dat$x +
#'   coefs[cbind(ind, 2 * tr - 1)] + coefs[cbind(ind, 2 * tr)] * dat$x +
#'   rnorm(nrow(dat), sd = 0.3)
#'
#' # Random intercepts and slopes for both traits. Their covariance is
#' # built from two latent axes; unique = FALSE adds no extra per-trait
#' # variance on top of the axes.
#' fit <- gllvmTMB(
#'   value ~ 0 + trait + (0 + trait):x +
#'     latent(0 + trait + (0 + trait):x | individual, d = 2,
#'            unique = FALSE),
#'   data = dat, trait = "trait", unit = "individual"
#' )
#'
#' # 95% Wald intervals for how much individuals differ in their slopes,
#' # one row per trait, on the standard-deviation scale.
#' ci <- slope_sd_ci(fit)
#' ci[, c("trait", "term", "estimate", "lower", "upper")]
#'
#' # The same quantity as 90% intervals on the variance scale.
#' ci_var <- slope_sd_ci(fit, level = 0.90, scale = "variance")
#' ci_var[, c("trait", "term", "estimate", "lower", "upper")]
#'
#' @export
slope_sd_ci <- function(fit, level = 0.95, scale = c("sd", "variance")) {

  if (!inherits(fit, "gllvmTMB_multi"))
    cli::cli_abort(c(
      "{.arg fit} must be a multi-trait {.fun gllvmTMB} fit.",
      ">" = "Supply a fitted multi-trait model with an augmented random slope."
    ))
  .gllvmTMB_mspl_assert_inference(fit, "slope_sd_ci")
  .gllvmTMB_require_unweighted_inference(fit, "slope_sd_ci")

  level <- .drop_scalar_dim(level)
  .ci_guard_level(level)
  scale <- if (missing(scale) || is.null(scale) ||
               identical(scale, c("sd", "variance"))) "sd" else .slope_ci_guard_scale(scale)

  ## This route has a predictor-basis covariance but no interval contract yet;
  ## redirect before asking for an irrelevant sdreport payload.
  if (isTRUE(fit$use$phylo_column_slope)) {
    cli::cli_abort(c(
      "{.fun slope_sd_ci} does not yet provide intervals for slope-only response-column covariance.",
      "i" = "Use {.code extract_Sigma(fit, level = \"column_slope\")} for the Gaussian point-estimate predictor covariance.",
      ">" = "Interval support for this parameterisation is deferred until a dedicated ADREPORT recovery slice."
    ))
  }

  if (is.null(fit$sd_report) || !inherits(fit$sd_report, "sdreport"))
    cli::cli_abort(c(
      "Fit does not carry a TMB {.code sdreport}.",
      ">" = "Refit so {.code fit$sd_report} is populated (default {.code se = TRUE})."
    ))
  pd_ok <- isTRUE(fit$sd_report$pdHess)

  ## ---- Route dispatch ---------------------------------------------------
  if (isTRUE(fit$use$phylo_dep_slope))
    return(.slope_sd_ci_phylo_dep(fit, level, scale, pd_ok))

  if (!isTRUE(fit$use$diag_B_slope)) {
    if (isTRUE(fit$use$rr_B_slope))
      return(.slope_sd_ci_loadings_only(fit, level, scale, pd_ok))
    cli::cli_abort(c(
      "Fit has no augmented random-slope structure ({.code theta_diag_B_slope}, {.code theta_rr_B_slope}, or {.code theta_dep_chol}) to summarise.",
      ">" = "Refit with a {.fn latent} term of the form {.code (0 + trait + (0 + trait):x | unit, d = K)}, or a {.fn phylo_dep} / {.fn phylo_indep} random-regression term."
    ))
  }

  ## ---- Ordinary augmented diagonal (Psi) route -------------------------
  trait_names <- .slope_ci_guard_traits(fit)
  n_traits <- length(trait_names)

  par_names <- names(fit$opt$par)
  ix_diag <- which(par_names == "theta_diag_B_slope")
  if (!is.numeric(fit$opt$par) || !is.null(dim(fit$opt$par)) ||
      length(ix_diag) != 2L * n_traits)
    cli::cli_abort(c(
      "Unexpected {.code theta_diag_B_slope} length.",
      "x" = "Found {length(ix_diag)} entries; expected {2L * n_traits} (2 per trait: intercept, slope).",
      ">" = "Refit to recover the named, interleaved numeric fixed-parameter vector."
    ))

  slope_col <- fit$use$diag_B_slope_col %||% fit$use$rr_B_slope_col
  if (!is.character(slope_col) || !is.null(dim(slope_col)) ||
      length(slope_col) != 1L || is.na(slope_col) || !nzchar(trimws(slope_col)))
    cli::cli_abort(c(
      "Could not determine the slope covariate name ({.code fit$use$diag_B_slope_col} / {.code rr_B_slope_col} are both missing).",
      ">" = "Refit with one named slope covariate."
    ))

  ## `theta_diag_B_slope` interleaves (intercept, slope) per trait
  ## (`R/fit-multi.R` ~4116-4121: `base = 2 * trait_id`, intercept at
  ## `base + 1`, slope at `base + 2`), matching `extract_Sigma()`'s
  ## `aug_names` ordering. Keep the slope entries only (even positions).
  slope_pos <- seq(2L, 2L * n_traits, by = 2L)
  ix_slope <- ix_diag[slope_pos]

  ## `cov.fixed`'s rows/columns are ordered identically to `fit$opt$par`
  ## (both come from the same `sdreport()` call against the same fixed
  ## vector) -- assert it rather than assume it, so a future engine change
  ## (e.g. a `map`/profile route with a different fixed-parameter order)
  ## fails loudly here instead of silently misindexing.
  V <- fit$sd_report$cov.fixed
  cov_names <- rownames(V)
  if (!is.null(cov_names) && !identical(cov_names, par_names))
    cli::cli_abort(c(
      "{.code fit$sd_report$cov.fixed} row names do not match {.code names(fit$opt$par)}; cannot align {.code theta_diag_B_slope} positions safely.",
      ">" = "Refit to restore the fixed-parameter covariance ordering."
    ))
  if (!is.null(colnames(V)) && !identical(colnames(V), par_names))
    cli::cli_abort(c(
      "{.code fit$sd_report$cov.fixed} column names do not match {.code names(fit$opt$par)}; cannot align slope positions safely.",
      ">" = "Refit to restore the fixed-parameter covariance ordering."
    ))
  if (!is.null(V) && (!is.matrix(V) || !is.numeric(V) ||
      nrow(V) != length(par_names) || ncol(V) != length(par_names) ||
      !isTRUE(isSymmetric(unname(V), tol = 1e-4))))
    cli::cli_abort(c(
      "{.code fit$sd_report$cov.fixed} must be a symmetric numeric matrix matching the fixed parameters.",
      ">" = "Refit with a correctly dimensioned and aligned covariance matrix."
    ))

  theta <- as.numeric(fit$opt$par[ix_slope])
  se_theta <- rep(NA_real_, length(ix_slope))
  if (!is.null(V)) {
    variances <- diag(V)[ix_slope]
    usable <- is.finite(variances) & variances > 0
    se_theta[usable] <- sqrt(variances[usable])
  }

  rows <- .slope_ci_rows(theta, se_theta, pd_ok, level, scale)
  .slope_ci_emit_guard_warnings(rows$status, pd_ok, n_traits)

  ## ---- Total marginal slope SD: point estimate (as slice 1), now with
  ## an interval wherever the C++ ADREPORT of the combined expression
  ## supports it (sd_B_slope_total, additive over this slice). ----------
  rr_present <- isTRUE(fit$use$rr_B_slope)
  psi_sd <- exp(theta) # SD scale whatever `scale` is; `rows$estimate` follows it
  psi_sd[!is.finite(psi_sd) | psi_sd <= 0] <- NA_real_
  total_sd <- psi_sd
  total_lower <- rows$lower
  total_upper <- rows$upper
  total_status <- rows$status

  if (rr_present) {
    n_lhs <- 2L * n_traits
    report_tot <- fit$report[["sd_B_slope_total"]]
    if (is.null(report_tot)) {
      ## Stale cached fit predating this slice's C++ change, or the
      ## legacy `fit$report$Sigma_B_slope`-only path. Fall back to the
      ## slice-1 point-estimate-only formula; no interval is available.
      Sigma_B_slope <- fit$report$Sigma_B_slope
      if (is.null(Sigma_B_slope)) {
        cli::cli_warn(c(
          "Fit has {.code use$rr_B_slope = TRUE} but no {.code report$Sigma_B_slope}.",
          "i" = "{.code total_sd} cannot be computed; reporting the unique (Psi) component only."
        ))
        shared_var_slope <- rep(0, n_traits)
      } else {
        if (!.ci_guard_covariance(Sigma_B_slope, n_lhs))
          cli::cli_abort(c(
            "Invalid {.code Sigma_B_slope} covariance for the augmented slope report.",
            ">" = "Refit to obtain a finite symmetric covariance with two coordinates per trait."
          ))
        shared_var_slope <- as.numeric(diag(Sigma_B_slope))[slope_pos]
      }
      total_sd <- sqrt(shared_var_slope + psi_sd^2)
      total_sd[!is.finite(total_sd)] <- NA_real_
      total_lower <- rep(NA_real_, n_traits)
      total_upper <- rep(NA_real_, n_traits)
      total_status <- rep("unavailable", n_traits)
    } else {
      if (!is.numeric(report_tot) || length(report_tot) != n_lhs)
        cli::cli_abort(c(
          "Internal: {.code fit$report$sd_B_slope_total} has length {length(report_tot)}; expected {n_lhs} (= 2 * n_traits).",
          ">" = "Refit to recover the numeric total-SD report with two coordinates per trait."
        ))
      report_tot <- as.numeric(report_tot)
      adr_tot <- .slope_ci_adreport_lookup(fit, "sd_B_slope_total", n_lhs)
      if (!isTRUE(adr_tot$ok)) {
        total_sd <- report_tot[slope_pos]
        total_lower <- rep(NA_real_, n_traits)
        total_upper <- rep(NA_real_, n_traits)
        total_status <- rep("unavailable", n_traits)
      } else {
        if (!isTRUE(all.equal(adr_tot$estimate, report_tot, tolerance = 1e-6)))
          cli::cli_abort(c(
            "Internal: ADREPORTed {.code sd_B_slope_total} does not match {.code fit$report$sd_B_slope_total}; packing mismatch between ADREPORT and REPORT of the same quantity.",
            ">" = "Refit and verify the interleaved total-SD packing."
          ))
        log_se_tot <- .slope_ci_natural_to_log(
          adr_tot$estimate[slope_pos], adr_tot$se[slope_pos]
        )
        rows_tot <- .slope_ci_rows(log_se_tot$theta, log_se_tot$se_theta, pd_ok, level, scale)
        total_sd <- report_tot[slope_pos]
        total_lower <- rows_tot$lower
        total_upper <- rows_tot$upper
        total_status <- rows_tot$status
      }
    }
  }

  total_sd[!is.finite(total_sd) | total_sd < 0] <- NA_real_
  component <- if (rr_present) "unique_psi" else "total"

  if (rr_present)
    cli::cli_warn(c(
      "This fit also has a shared random-slope loadings component ({.code theta_rr_B_slope}).",
      "i" = "{.code estimate} is the per-trait UNIQUE (Psi) component of slope variance only; see the {.code component} / {.code total_sd} / {.code total_lower} / {.code total_upper} columns and {.code ?slope_sd_ci}."
    ))

  out <- data.frame(
    trait           = factor(trait_names, levels = trait_names),
    term            = slope_col,
    estimate        = rows$estimate,
    lower           = rows$lower,
    upper           = rows$upper,
    component       = component,
    total_sd        = total_sd,
    total_lower     = total_lower,
    total_upper     = total_upper,
    total_status    = total_status,
    theta           = theta,
    se_theta        = se_theta,
    method          = "wald_log_scale",
    interval_status = "wald_uncalibrated",
    status          = rows$status,
    scale           = scale,
    stringsAsFactors = FALSE
  )
  attr(out, "calibrated") <- FALSE
  attr(out, "level") <- level
  attr(out, "rr_B_slope_present") <- rr_present
  class(out) <- c("gllvmTMB_slope_ci", class(out))
  out
}

#' @export
print.gllvmTMB_slope_ci <- function(x, ...) {
  on_variance <- identical(unique(x$scale), "variance")
  cat(
    if (on_variance) {
      paste("Wald (log-scale) intervals on augmented random-slope",
            "variances (`total_sd` stays on the SD scale). These are",
            "recovery-only, UNCALIBRATED intervals --", sep = "\n")
    } else {
      paste("Wald (log-SD-scale) intervals on augmented random-slope standard",
            "deviations. These are recovery-only, UNCALIBRATED intervals --",
            sep = "\n")
    },
    "repeated-sampling coverage has not been measured for this estimand,",
    "for any family. Consult the package's current limitations for",
    "the applicable validation boundary.",
    sep = "\n"
  )
  if (any(x$component == "unique_psi")) {
    cat(
      "This fit also has a shared random-slope loadings component",
      "(theta_rr_B_slope); `estimate` is the per-trait UNIQUE (Psi)",
      "diagonal component of slope variance only -- see the `component`",
      "and `total_sd` / `total_lower` / `total_upper` columns for the",
      "total marginal slope SD.",
      sep = "\n"
    )
  }
  cat("\n")
  print.data.frame(x, ...)
  invisible(x)
}
