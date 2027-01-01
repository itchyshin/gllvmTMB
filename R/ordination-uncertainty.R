## Per-unit joint covariance of ordination scores (issue #1243, D-204 parity
## with GLLVM.jl's `ordination_uncertainty()`).
##
## `getLV(se = TRUE)` (R/output-methods.R) already exposes the MARGINAL
## standard error of every unit-level (or within-unit) latent score, read
## from `fit$sd_report$diag.cov.random` -- one number per (unit, axis) cell,
## already verified (`dev/getlv-score-se-RESULTS.md`) against an independent
## joint-precision-inversion route to machine precision. What it does not
## give is the CROSS-AXIS covariance within one unit's own score vector --
## the off-diagonal entries needed to draw an ellipse (rather than an
## axis-aligned error bar) around a site in a biplot. That needs the
## fit's joint (fixed + random) precision matrix
## (`TMB::sdreport(obj, getJointPrecision = TRUE)`) so fixed-effect
## estimation uncertainty is correctly propagated into the random-effect
## block, not just its own conditional-at-theta-hat curvature -- the same
## route already used for predictive score covariance elsewhere in the
## package (`R/methods-gllvmTMB.R`'s `.gllvmTMB_predict_missing_var_eta_joint`
## / `.gllvmTMB_predict_missing_sim`, and `.getLV_se()` itself, whose header
## comment notes the two routes agree to machine precision for the diagonal).
## `ordination_uncertainty()` is the natural generalisation of that existing
## machinery to the full per-unit covariance block, not a new statistical
## idea.
##
## The joint method propagates fixed-parameter uncertainty. The explicit
## aghq_conditional method in aghq-ordination.R instead conditions on those
## estimates and centres each covariance at the posterior mean.
##
## ROTATION / IDENTIFIABILITY. gllvmTMB's `latent()` unit- and
## within-unit-tier loading matrices (`Lambda_B` / `Lambda_W`) are packed by
## `gll_unpack_rr_loadings()` (`src/gllvmTMB.cpp`) into a matrix whose upper
## triangle is STRUCTURALLY zero -- not a free parameter at all, never
## estimated -- with a free-SIGNED diagonal (see
## `.gllvmTMB_rr_loading_theta_positions()`, `R/methods-gllvmTMB.R`, and the
## header comment of `R/rotate-loadings.R`: "Its diagonal is free-SIGNED (not
## pinned positive at fit time), so the raw loadings still carry sign /
## rotation indeterminacy"). This is the classical lower-triangular
## reduced-rank identifiability device (the same one `gllvm`'s own default
## uses): by the uniqueness of a QR-style decomposition, an orthogonal
## transform R that keeps a generic invertible lower-triangular matrix lower
## -triangular must itself be a diagonal signature matrix (entries in
## {-1, +1}) -- so the ONLY residual ambiguity left in `rotate = "none"`
## scores is a discrete per-axis SIGN FLIP, never a continuous rotation.
## `getLoadings()`'s "identified only up to rotation" advisory
## (R/output-methods.R) is using "rotation" loosely to name that same
## discrete sign group, consistent with the phrasing in `rotate-loadings.R`.
##
## Consequence for THIS function: a per-axis VARIANCE (the diagonal of the
## per-unit covariance block) is invariant to a sign flip of that axis, so
## `se` needs no caveat. A CROSS-AXIS covariance entry (site s, axis k1 vs
## k2) changes sign if axis k1 or k2's sign convention flips, but scores and
## covariance are read from the SAME converged fit under the SAME (fixed,
## if arbitrary) sign convention, so the returned covariance is exactly the
## one that belongs with the returned `scores` -- an ellipse drawn from
## `(scores[s, ], cov[, , s])` is correctly oriented for THIS fit's own
## biplot. What is NOT licensed: comparing the SIGN of a cross-axis
## covariance entry, or of an axis itself, across independent (re)fits --
## that sign is this fit's own arbitrary choice, exactly as in ordinary PCA
## or factor analysis. `rotate = "varimax"` / `"promax"` (`getLV()`,
## `rotate_loadings()`) apply a FURTHER linear transform after fitting whose
## effect on this covariance is not implemented (matching `getLV(se = TRUE)`,
## which already refuses `rotate != "none"` for the identical reason); this
## function therefore only ever reports uncertainty in the native
## (`rotate = "none"`) orientation.
##
## JOINT SCOPE. Mirrors `getLV(se = TRUE)`'s existing boundary, not a new one:
## native TMB Laplace fits only (`estimator = "ml"`, `integration = "laplace"`
## the default); `level = "unit"` fits with a predictor-informed score mean
## (`latent(..., lv = ~ x)`, `fit$use$lv_B`) are refused because the mean
## term's own uncertainty is not propagated (identical reasoning and refusal
## as `.getLV_se()`); `estimator = "mspl"` and likelihood-weighted fits are
## refused via the existing `.gllvmTMB_mspl_assert_inference()` /
## `.gllvmTMB_require_unweighted_inference()` gates; `engine = "julia"`
## bridge fits and `integration = "va"` fits are refused because neither
## carries the joint-precision object this route reads.

#' Per-unit covariance of ordination (latent) scores
#'
#' How precisely can you place each site on an ordination plot? The diagonal
#' of each site's covariance matrix describes uncertainty along each axis.
#' The off-diagonal entries tell you how the axes vary together.
#'
#' @section Choosing the calculation:
#' The default, `method = "joint"`, uses the joint precision of the fixed
#' and random effects from a Laplace fit. It propagates uncertainty in the
#' estimated loadings and other model parameters into the score covariance.
#' The scores and their standard deviations agree with [getLV()] with
#' `se = TRUE`.
#'
#' For adaptive Gauss-Hermite quadrature (AGHQ), use
#' `method = "aghq_conditional"` to ask how much the site's observations
#' tell you about its latent scores **with the fitted parameters held
#' fixed**. This returns the posterior mean and covariance of the scores
#' given the observed responses at that site. [getLV()] continues to return
#' the conditional modes, which can differ from these means. A loading
#' penalty affects the estimates held fixed here. Fits with fixed-effect
#' priors remain unsupported.
#'
#' This experimental calculation supports converged binomial logit or probit
#' AGHQ fits with unit weights and a single unit-level `latent()` intercept
#' term with `unique = FALSE` and one or two axes. Masked responses contribute
#' no information. A retained site with no observations has mean zero and
#' identity covariance. The calculation increases the number of nodes per
#' axis until successive means and covariance entries differ by less than
#' 1e-7 in absolute value. It stops with an error if this check fails by
#' 129 nodes per axis. This checks numerical stability at the fitted parameters only.
#'
#' @section Rotation / identifiability:
#' Scores are reported in gllvmTMB's native fitting orientation
#' (`rotate = "none"`) only. That orientation is pinned by a structural
#' lower-triangular constraint on the loading matrix, which fixes the axes
#' up to a per-axis SIGN FLIP (a discrete choice), not a continuous
#' rotation. Per-axis variance (`se`) is unaffected by that sign choice.
#' The cross-axis covariance in `cov` is the one that belongs with the
#' returned `scores` from THIS fit, so an ellipse built from them is
#' correctly oriented for this fit's own biplot -- but do not compare the
#' *sign* of a cross-axis entry, or of an axis, across independent (re)fits;
#' that sign is this fit's own arbitrary convention, exactly as in ordinary
#' PCA or factor analysis. Rotated scores (`getLV(..., rotate = "varimax")`
#' / `"promax"`) are not supported -- the covariance's transform under a
#' post-hoc rotation is not implemented, matching `getLV(se = TRUE)`'s
#' existing `rotate = "none"`-only restriction.
#'
#' @section Interpretation:
#' These standard deviations describe uncertainty in latent scores.
#' Neither method supplies confidence limits or predicts the variation
#' of future responses. Interval coverage remains unmeasured.
#'
#' @param fit A native TMB fit returned by [gllvmTMB()]. The joint method
#'   requires `gllvmTMBcontrol(se = TRUE)`. The conditional method also works
#'   with `se = FALSE`. Julia bridge, variational and MSPL fits are unsupported.
#' @param level `"unit"` (between-unit, `z_B`) or, for the joint method,
#'   `"unit_obs"` (within-unit, `z_W`). Deprecated aliases `"B"` and `"W"`
#'   are still accepted with a warning.
#' @param method `"joint"` for Laplace joint precision (default) or
#'   `"aghq_conditional"` for binomial AGHQ posterior moments at fixed
#'   parameter estimates.
#'
#' @return `NULL` if the fit has no `latent()` term at the requested level.
#'   Otherwise a list of class `"gllvmTMB_ordination_uncertainty"` with
#'   the following elements.
#'   \itemize{
#'     \item `scores` gives the n by K matrix of modes (joint) or posterior
#'       means (AGHQ conditional) in the native orientation.
#'     \item `se` gives the n by K matrix of score standard deviations.
#'     \item `cov` gives the K by K by n array of score covariances.
#'       For site `s`, `se[s, ]` contains the square roots of the diagonal
#'       entries of `cov[, , s]`.
#'     \item `level` gives the canonical level name.
#'     \item For AGHQ only, `method` identifies the conditional calculation
#'       and `nodes` gives the final number of nodes per axis for each site
#'       (zero for a site with no observations).
#'   }
#'   The joint method returns missing `se` and `cov` with a warning if the
#'   fitted Hessian is not positive definite.
#'
#' @seealso [getLV()] for scores by axis and [ordiplot()] for ellipses
#'   based on the default joint calculation.
#' @export
#' @examples
#' set.seed(1)
#' # Simulate six traits, each measured twice on 100 units (e.g. sites),
#' # driven by two latent axes plus trait-specific variation.
#' Lambda <- cbind(c(0.7, 1.0, 0.9, 0.0, 0.0, 0.0),
#'                 c(0.7, 0.0, 0.0, 1.0, 0.9, 0.8))
#' sim <- simulate_unit_trait(n_units = 100, n_obs_per_unit = 2,
#'                            n_traits = 6, Lambda_B = Lambda,
#'                            psi_B = 0.4, sigma2_eps = 0.3)
#' fit <- gllvmTMB(value ~ 0 + trait +
#'                   latent(0 + trait | unit, d = 2, unique = TRUE),
#'                 data = sim$data, trait = "trait", unit = "unit")
#'
#' # Score uncertainty for every unit on both latent axes.
#' u <- ordination_uncertainty(fit, level = "unit")
#' u
#' # Uncertainty (standard deviation) of each unit's score on each axis,
#' # for the first six units.
#' head(round(u$se, 3))
#' # Unit 1's 2 x 2 score covariance: the squares of those values on the
#' # diagonal; the off-diagonal term sets the tilt of its ellipse.
#' round(u$cov[, , 1], 4)
#' # These are the same numbers getLV(se = TRUE) gives, one axis at a time.
#' all.equal(u$se, getLV(fit, "unit", se = TRUE)$se)
#' # Ordination plot with an approximate 95% ellipse around every unit.
#' # Each unit is scored from only six traits, so its position is
#' # uncertain: the ellipses are wide and overlap.
#' ordiplot(fit, level = "unit", ellipse = TRUE)
#'
#' # Binomial AGHQ scores conditional on the fitted loadings and coefficients.
#' set.seed(9174)
#' unit <- factor(rep(seq_len(30), each = 3L))
#' trait <- factor(rep(c("a", "b", "c"), 30))
#' x <- rep(seq(-1, 1, length.out = 30), each = 3L)
#' eta <- c(-.5, .1, .3) + c(.2, -.3, .4) * x +
#'   c(.7, -.5, .3) * rep(rnorm(30), each = 3L)
#' dat <- data.frame(unit, trait, x, y = rbinom(90, 1, pnorm(eta)))
#' dat$y[c(2, 6, 24)] <- NA
#' binary <- gllvmTMB(
#'   y ~ 0 + trait + trait:x + latent(0 + trait | unit, d = 1, unique = FALSE),
#'   data = dat, trait = "trait", unit = "unit", family = binomial("probit"),
#'   missing = miss_control(response = "include"),
#'   control = gllvmTMBcontrol(aghq = 9L, loading_ridge = .75, se = FALSE,
#'     aghq_n_adapt = 30L, aghq_multistart = FALSE, svd_start = FALSE, n_init = 1L)
#' )
#' site <- ordination_uncertainty(binary, method = "aghq_conditional")
#' head(cbind(mode = getLV(binary)[, 1], mean = site$scores[, 1], sd = site$se[, 1]))
ordination_uncertainty <- function(fit, level = "unit", method = "joint") {
  if (!identical(method, "joint") && !identical(method, "aghq_conditional")) {
    cli::cli_abort(c(
      "Unknown score uncertainty method.",
      ">" = "Choose {.code method = \"joint\"} or {.code method = \"aghq_conditional\"}."
    ), class = "gllvmTMB_ordination_uncertainty_method")
  }
  level <- match.arg(level, c("unit", "unit_obs", "B", "W"))
  level <- .normalise_level(level, arg_name = "level")
  canonical_level <- .canonical_level_name(level)

  if (inherits(fit, "gllvmTMB_julia")) {
    cli::cli_abort(c(
      "{.fn ordination_uncertainty} is not available for {.code engine = \"julia\"} bridge fits.",
      "i" = "Bridge fits do not carry a native TMB {.fn sdreport} or joint precision matrix.",
      ">" = "Refit with {.code engine = \"tmb\"} (the default) to get score uncertainty."
    ), class = "gllvmTMB_ordination_uncertainty_julia_unsupported")
  }
  if (inherits(fit, "gllvmTMB_va")) {
    cli::cli_abort(c(
      "{.fn ordination_uncertainty} is not available for a variational ({.code integration = \"va\"}) fit.",
      "i" = "This route reads the joint precision of a Laplace-approximated marginal likelihood; a VA fit's own approximate posterior is a different, unvalidated object here.",
      ">" = "Use {.fn getLV} with {.code se = TRUE} for that fit's own per-unit variational posterior SD, or refit with {.code integration = \"laplace\"} (the default) for joint-precision score covariance."
    ), class = "gllvmTMB_ordination_uncertainty_va_unsupported")
  }
  if (!inherits(fit, "gllvmTMB_multi")) {
    cli::cli_abort(c(
      "{.arg fit} must be a {.cls gllvmTMB_multi} fit (as returned by {.fn gllvmTMB}).",
      ">" = "Pass a fit returned by {.fn gllvmTMB}."
    ), class = "gllvmTMB_ordination_uncertainty_bad_fit")
  }
  .temporal_assert_no_iid_inference(fit, "ordination_uncertainty")
  .gllvmTMB_mspl_assert_inference(fit, "ordination_uncertainty")
  .gllvmTMB_require_unweighted_inference(fit, "ordination_uncertainty")

  ord <- extract_ordination(fit, level = canonical_level)
  if (is.null(ord)) {
    return(NULL)
  }

  if (level == "B" && isTRUE(fit$use$lv_B)) {
    cli::cli_abort(c(
      "{.fn ordination_uncertainty} is not yet supported for predictor-informed {.code latent(..., lv = ~ x)} fits.",
      "i" = "The unit-level score mean depends on the fitted {.field alpha_lv_B} coefficients, whose uncertainty is not yet propagated into the score covariance.",
      ">" = "Use {.fn getLV} (point estimates only) or {.fn extract_lv_effects} for the mean-structure coefficients' own SE."
    ), class = "gllvmTMB_ordination_uncertainty_lv_predictor_unsupported")
  }

  if (method == "aghq_conditional") {
    return(.aghq_ordination(fit, ord, level))
  }
  if (isTRUE(fit$aghq$used)) {
    cli::cli_abort(c(
      "Joint score covariance is unavailable for an AGHQ fit.",
      "i" = "Quadrature integrates out the unit scores.",
      ">" = "For one- or two-axis binomial logit or probit fits with {.code unique = FALSE}, use {.code method = \"aghq_conditional\"} to hold fitted parameters fixed.",
      ">" = "For joint covariance, refit with {.code gllvmTMBcontrol(aghq = FALSE, laplace_auto_refit = FALSE)}."
    ), class = c("gllvmTMB_aghq_inference_unsupported",
                 "gllvmTMB_ordination_uncertainty_aghq_unsupported"))
  }
  sd_rep <- fit$sd_report
  if (is.null(sd_rep)) {
    cli::cli_abort(c(
      "{.fn ordination_uncertainty} requires the fit's TMB {.fn sdreport}.",
      "i" = "This fit has no {.field sd_report} ({.code gllvmTMBcontrol(se = FALSE)}, or {.fn sdreport} failed at fitting time).",
      ">" = "Refit with {.code control = gllvmTMBcontrol(se = TRUE)} (the default)."
    ), class = "gllvmTMB_ordination_uncertainty_no_sdreport")
  }

  d <- if (level == "B") fit$d_B else fit$d_W
  n <- if (level == "B") fit$n_sites else fit$n_site_species
  z_name <- if (level == "B") "z_B" else "z_W"
  valid_size <- function(x) {
    is.numeric(x) && length(x) == 1L && is.null(dim(x)) && is.finite(x) &&
      x >= 1 && x <= .Machine$integer.max && x == floor(x)
  }
  if (inherits(ord$scores, "Matrix")) ord$scores <- as.matrix(ord$scores)
  if (!valid_size(d) || !valid_size(n) || !is.matrix(ord$scores) ||
      !is.numeric(ord$scores) || !all(dim(ord$scores) == c(n, d)) ||
      any(!is.finite(ord$scores))) {
    cli::cli_abort(c(
      "The ordination scores do not match the fitted unit and latent-axis dimensions or contain non-finite values.",
      ">" = "Check {.fn extract_ordination} at the requested level and refit if necessary."
    ), class = "gllvmTMB_ordination_uncertainty_score_mismatch")
  }

  if (!isTRUE(sd_rep$pdHess)) {
    cli::cli_warn(c(
      "Fit's Hessian is not positive-definite at the optimum.",
      "i" = "Returning {.code NA} score covariance -- Wald inference is unavailable for this fit."
    ))
    se_mat <- matrix(NA_real_, nrow = n, ncol = d, dimnames = dimnames(ord$scores))
    cov_arr <- array(
      NA_real_, dim = c(d, d, n),
      dimnames = list(colnames(ord$scores), colnames(ord$scores), rownames(ord$scores))
    )
    return(structure(
      list(scores = ord$scores, se = se_mat, cov = cov_arr, level = canonical_level),
      class = "gllvmTMB_ordination_uncertainty"
    ))
  }

  ## One additional sdreport() call at the EXISTING optimum -- no
  ## re-optimisation, no refit -- to attach the joint precision block that
  ## the fit's production sdreport() (getJointPrecision = FALSE) does not
  ## carry. Same route as `.gllvmTMB_predict_missing_var_eta_joint()` /
  ## `.gllvmTMB_predict_missing_sim()` (R/methods-gllvmTMB.R).
  sdr_joint <- .gllvmTMB_sdreport_loading_ridge(
    fit$tmb_obj, fit$opt$par, fit$aghq$ridge_tau %||% Inf,
    getJointPrecision = TRUE
  )
  Q <- sdr_joint$jointPrecision
  if (is.null(Q)) {
    cli::cli_abort(c(
      "{.fn ordination_uncertainty} requires a joint precision matrix from {.fn sdreport}.",
      "i" = "{.fn TMB::sdreport} did not return a {.field jointPrecision} block for this fit.",
      ">" = "Refit and retry; this should not happen for a fit with a positive-definite Hessian."
    ), class = "gllvmTMB_ordination_uncertainty_joint_precision_unavailable")
  }

  if (length(dim(Q)) != 2L || nrow(Q) == 0L || nrow(Q) != ncol(Q)) {
    cli::cli_abort(c(
      "The joint precision matrix must be non-empty and square.",
      ">" = "Refit with the native TMB engine and check the joint precision report."
    ), class = "gllvmTMB_ordination_uncertainty_joint_precision_unavailable")
  }
  par_names <- rownames(Q)
  zpos <- which(par_names == z_name)
  if (length(zpos) != d * n) {
    cli::cli_abort(c(
      "Could not locate the {.field {z_name}} random-effect block in the joint precision matrix.",
      "i" = "Expected {d * n} entries (d = {d}, n = {n}); found {length(zpos)}.",
      ">" = "Refit and retry; this usually means the fit's {.field tmb_obj} is stale."
    ), class = "gllvmTMB_ordination_uncertainty_block_mismatch")
  }

  ## Sparse solve for exactly the z-block columns of Q^{-1} -- never a dense
  ## inverse of the full joint precision. `zpos` is a contiguous run (one
  ## PARAMETER_MATRIX declared once in the TMB template) ordered site-major,
  ## axis-fastest within each site (verified in `dev/getlv-score-se-RESULTS.md`
  ## from both the C++ declaration and the existing `matrix(nrow = d, ncol =
  ## n)` reshape convention `extract_ordination()` / `.getLV_se()` use), so
  ## column block ((s-1)*d+1):(s*d) of the extracted (d*n) x (d*n) matrix IS
  ## unit s's own d x d covariance -- no further permutation needed.
  n_par <- nrow(Q)
  W <- Matrix::sparseMatrix(
    i = zpos, j = seq_along(zpos), x = 1, dims = c(n_par, length(zpos))
  )
  V <- tryCatch(Matrix::solve(Q, W), error = function(e) {
    cli::cli_abort(c(
      "Could not solve the joint precision system for score covariance.",
      ">" = "Check convergence and model identifiability before retrying score uncertainty."
    ), class = "gllvmTMB_ordination_uncertainty_solve_failed", parent = e)
  })
  cov_block <- as.matrix(V[zpos, , drop = FALSE])
  if (any(!is.finite(cov_block))) {
    cli::cli_abort(c(
      "The joint precision solve returned non-finite score covariance.",
      ">" = "Check the fitted Hessian and refit before computing score uncertainty."
    ), class = "gllvmTMB_ordination_uncertainty_solve_failed")
  }

  se_mat <- matrix(NA_real_, nrow = n, ncol = d)
  cov_arr <- array(NA_real_, dim = c(d, d, n))
  for (s in seq_len(n)) {
    idx <- ((s - 1L) * d + 1L):(s * d)
    block <- cov_block[idx, idx, drop = FALSE]
    block <- (block + t(block)) / 2 ## symmetrise away sparse-solve rounding noise
    cov_arr[, , s] <- block
    se_mat[s, ] <- sqrt(pmax(diag(block), 0))
  }
  dimnames(se_mat) <- dimnames(ord$scores)
  dimnames(cov_arr) <- list(
    colnames(ord$scores), colnames(ord$scores), rownames(ord$scores)
  )

  structure(
    list(scores = ord$scores, se = se_mat, cov = cov_arr, level = canonical_level),
    class = "gllvmTMB_ordination_uncertainty"
  )
}

#' @export
print.gllvmTMB_ordination_uncertainty <- function(x, ...) {
  n <- nrow(x$scores)
  K <- ncol(x$scores)
  cat(sprintf(
    "<gllvmTMB ordination score uncertainty: level = \"%s\", %d units, %d axes>\n",
    x$level, n, K
  ))
  if (identical(x$method, "aghq_conditional")) {
    cat("AGHQ posterior means and covariance with fitted parameters held fixed.\n",
        "The SDs exclude parameter uncertainty. Interval coverage is unmeasured.\n",
        sep = "")
    return(invisible(x))
  }
  cat("Conditional (posterior) score covariance from the joint precision.\n",
      "This includes uncertainty in the fitted parameters. Interval coverage is unmeasured.\n",
      sep = "")
  cat("$scores, $se: n x K matrices. $cov: K x K x n array.\n")
  invisible(x)
}

## Build the (x, y) outline of a level-`conf` asymptotic-normal confidence
## ellipse for a 2-D mean `mu` and covariance `Sigma2`, via the standard
## eigendecomposition parametrisation. Used only by
## `ordiplot(..., ellipse = TRUE)`.
.gllvmTMB_ellipse_xy <- function(mu, Sigma2, conf = 0.95, n_points = 72L) {
  if (!is.numeric(mu) || !is.null(dim(mu)) || length(mu) != 2L || any(!is.finite(mu))) {
    cli::cli_abort(c(
      "Ellipse center {.arg mu} must contain two finite numeric coordinates.",
      ">" = "Pass the two selected ordination scores as a numeric vector."
    ))
  }
  if (inherits(Sigma2, "Matrix")) Sigma2 <- as.matrix(Sigma2)
  if (!is.matrix(Sigma2) || !is.numeric(Sigma2) ||
      !identical(dim(Sigma2), c(2L, 2L)) || any(!is.finite(Sigma2))) {
    cli::cli_abort(c(
      "Ellipse covariance {.arg Sigma2} must be a finite numeric 2 by 2 matrix.",
      ">" = "Pass the covariance block for the two selected score axes."
    ))
  }
  if (!is.numeric(conf) || length(conf) != 1L || !is.null(dim(conf)) ||
      !is.finite(conf) || conf <= 0 || conf >= 1) {
    cli::cli_abort(c(
      "Ellipse confidence {.arg conf} must be a finite scalar strictly between 0 and 1.",
      ">" = "Set {.code conf = 0.95} for a 95% ellipse."
    ))
  }
  if (!is.numeric(n_points) || length(n_points) != 1L || !is.null(dim(n_points)) ||
      !is.finite(n_points) || n_points < 4 || n_points != floor(n_points) ||
      n_points > .Machine$integer.max) {
    cli::cli_abort(c(
      "{.arg n_points} must be an integer of at least four for a closed ellipse.",
      ">" = "Set {.code n_points = 72L} for a smooth outline."
    ))
  }
  storage.mode(Sigma2) <- "double"
  tol <- sqrt(.Machine$double.eps) * max(abs(Sigma2))
  if (abs(Sigma2[1L, 2L] - Sigma2[2L, 1L]) > tol) {
    cli::cli_abort(c(
      "Ellipse covariance {.arg Sigma2} must be symmetric.",
      ">" = "Select the same two axes in the same order on both covariance margins."
    ))
  }
  ev <- eigen(Sigma2 / 2 + t(Sigma2) / 2, symmetric = TRUE)
  if (any(ev$values < -tol)) {
    cli::cli_abort(c(
      "Ellipse covariance {.arg Sigma2} must be positive semidefinite.",
      ">" = "Check the fitted Hessian and supply a valid score covariance block."
    ))
  }
  radius <- sqrt(pmax(ev$values, 0)) * sqrt(stats::qchisq(conf, df = 2))
  theta <- seq(0, 2 * pi, length.out = n_points)
  circle <- rbind(cos(theta), sin(theta))
  pts <- ev$vectors %*% (radius * circle)
  cbind(x = mu[1L] + pts[1L, ], y = mu[2L] + pts[2L, ])
}
