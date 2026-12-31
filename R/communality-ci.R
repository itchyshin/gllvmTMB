## Wald (delta-method) and parametric-bootstrap confidence intervals for
## per-trait communality
##
##   c^2_t = (Lambda Lambda^T)_{tt} / Sigma_{tt}
##
## at one tier (B / unit, W / unit_obs, or phy). Profile-likelihood CIs are
## already provided by [profile_ci_communality()]; the helpers here add
## the two remaining methods so that the `confint(parm, method)` surface
## is programmatically complete (Phase B-INF Lane 1, A1).
##
## The Wald path is a delta-method on the non-linear scalar
##   g(theta) = c^2_t(theta)
## obtained by a numerical Jacobian of `tmb_obj$report()` -- the same
## pattern used by `.lambda_se_at_mle()` for per-entry Lambda SEs. To
## handle the (0, 1) support honestly we transform to logit-c^2 space,
## build the symmetric Wald there, then back-transform via plogis().
##
## The bootstrap path wraps `bootstrap_Sigma(what = "communality")` and
## returns the per-trait percentile bounds at the requested confidence
## level.

## Shared scalar and covariance contracts for the derived CI helpers.
.ci_guard_number <- function(x) {
  is.numeric(x) && !is.complex(x) && is.null(dim(x)) &&
    length(x) == 1L && is.finite(x)
}

.ci_guard_integer <- function(x, minimum = 1) {
  .ci_guard_number(x) && x >= minimum && x <= .Machine$integer.max &&
    x == trunc(x)
}

## A single value stored as a 1 x 1 matrix or a length-one array is a plain
## value. Dropping the dimensions keeps vector arithmetic free of warnings.
.drop_scalar_dim <- function(x) {
  ## `dim<-` also removes names, so only touch values that have a `dim`.
  if (is.atomic(x) && length(x) == 1L && !is.null(dim(x))) dim(x) <- NULL
  x
}

.ci_guard_level <- function(level) {
  if (!.ci_guard_number(level) || level <= 0 || level >= 1)
    cli::cli_abort(c(
      "{.arg level} must be a single number in (0, 1).",
      ">" = "Supply one finite confidence level, for example 0.95."
    ))
  invisible(NULL)
}

.ci_guard_seed <- function(seed) {
  if (!is.null(seed) && !.ci_guard_integer(seed, -.Machine$integer.max))
    cli::cli_abort(c(
      "{.arg seed} must be NULL or a single finite integer in the R integer range.",
      ">" = "Supply an integer seed such as 42L, or use NULL."
    ))
  invisible(NULL)
}

.ci_guard_covariance <- function(V, n) {
  is.matrix(V) && is.numeric(V) && !is.complex(V) && n > 0L &&
    nrow(V) == n && ncol(V) == n && all(is.finite(V)) &&
    all(diag(V) >= 0) &&
    isTRUE(isSymmetric(unname(V), tol = 1e-4))
}

.communality_guard_args <- function(tier, trait_idx) {
  if (!.ci_guard_integer(trait_idx, -.Machine$integer.max))
    cli::cli_abort(c(
      "{.arg trait_idx} must be a single integer.",
      ">" = "Supply one finite, whole, 1-based trait index."
    ))
  if (!is.character(tier) || !is.null(dim(tier)) || length(tier) != 1L ||
      is.na(tier) || !nzchar(trimws(tier)))
    cli::cli_abort(c(
      "{.arg tier} must be a single non-empty tier name.",
      ">" = "Choose unit, unit_obs, phy, B, or W."
    ))
  invisible(NULL)
}

#' Wald (delta-method) confidence interval for per-trait communality
#'
#' Computes `c^2_t = (Lambda Lambda^T)_{tt} / Sigma_{tt}` for the
#' requested tier and trait by reading `Lambda_<tier>` and
#' `sd_<tier>` from `tmb_obj$report()`, then propagates the asymptotic
#' covariance of the fixed parameters through a numerical Jacobian to
#' obtain an SE on the logit-c^2 scale. The symmetric Wald CI on logit-c^2
#' is back-transformed with `plogis()` so that the returned interval is
#' bounded in (0, 1).
#'
#' @param fit A multivariate `gllvmTMB()` fit with a `latent()` term at
#'   the requested tier.
#' @param tier `"unit"`, `"unit_obs"`, `"phy"`, or the legacy aliases
#'   `"B"` / `"W"`.
#' @param trait_idx Integer index of the trait (1-based).
#' @param level Confidence level. Default 0.95.
#'
#' @return Length-3 numeric vector with names `estimate`, `lower`,
#'   `upper`. Entries are NA when the fit cannot supply the required
#'   `sdreport` or Lambda/Psi report items, or when the trait's link
#'   residual is NA.
#'
#' @keywords internal
#' @noRd
.communality_wald_ci <- function(
  fit,
  tier,
  trait_idx,
  level = 0.95,
  link_residual = c("auto", "none")
) {
  if (!inherits(fit, "gllvmTMB_multi"))
    .gllvmTMB_abort_not_multi_fit(fit)
  level <- .drop_scalar_dim(level)
  .ci_guard_level(level)
  .communality_guard_args(tier, trait_idx)
  trait_idx <- as.integer(trait_idx)
  if (!missing(link_residual) && !is.null(link_residual) &&
      !identical(link_residual, c("auto", "none")) &&
      (!is.character(link_residual) || !is.null(dim(link_residual)) ||
       length(link_residual) != 1L || is.na(link_residual) ||
       is.na(pmatch(link_residual, c("auto", "none")))))
    cli::cli_abort(c(
      "{.arg link_residual} must be one of auto or none.",
      ">" = "Choose auto to include the link residual or none to omit it."
    ))
  link_residual <- match.arg(link_residual)

  tier_in <- tier
  tier <- .normalise_level(tier, arg_name = "tier")
  if (!tier %in% c("B", "W", "phy"))
    cli::cli_abort(c(
      "Communality is defined for tiers {.val unit}, {.val unit_obs}, or {.val phy}; got {.val {tier_in}}.",
      ">" = "Choose unit, unit_obs, or phy."
    ))

  rr_used <- switch(
    tier,
    B = isTRUE(fit$use$rr_B),
    W = isTRUE(fit$use$rr_W),
    phy = isTRUE(fit$use$phylo_rr)
  )
  diag_used <- switch(
    tier,
    B = isTRUE(fit$use$diag_B),
    W = isTRUE(fit$use$diag_W),
    phy = isTRUE(fit$use$phylo_diag)
  )
  if (!rr_used)
    cli::cli_abort(c(
      "Communality at tier {.val {tier_in}} requires a {.code latent()} term.",
      ">" = "Choose a fitted latent tier or refit with a latent term."
    ))
  if (!diag_used)
    cli::cli_abort(c(
      "Communality Wald CI at tier {.val {tier_in}} requires a diagonal Psi component (per-trait unique variance). Use the default {.fn latent} fit for ordinary tiers; for the phylogenetic tier, use the folded {.code phylo_latent(..., unique = TRUE)} contract.",
      ">" = "Refit with unique variance enabled at the requested tier."
    ))

  trait_names <- levels(fit$data[[fit$trait_col]])
  T_n <- length(trait_names)
  if (trait_idx < 1L || trait_idx > T_n)
    cli::cli_abort(c(
      "{.arg trait_idx} must be in 1:{T_n}; got {trait_idx}.",
      ">" = "Check the fitted trait factor levels and select an existing trait."
    ))

  ## #1379: all-non-finite covariance is an error; pdHess = FALSE a warning.
  .confint_require_sdreport(fit, "wald", caller = "extract_communality",
                            route = "bootstrap")
  if (is.null(fit$sd_report) || !inherits(fit$sd_report, "sdreport"))
    cli::cli_abort(c(
      "Fit does not carry a TMB {.code sdreport}.",
      ">" = "Refit so {.code fit$sd_report} is populated."
    ))
  .wald_warn_nonpd_hessian(fit, "communality")

  lam_name <- switch(
    tier,
    B = "Lambda_B",
    W = "Lambda_W",
    phy = "Lambda_phy"
  )
  sd_name <- switch(
    tier,
    B = "sd_B",
    W = "sd_W",
    phy = "sd_phy_diag"
  )
  rep0 <- fit$report
  if (!is.list(rep0) || is.null(rep0[[lam_name]]) || is.null(rep0[[sd_name]]))
    cli::cli_abort(c(
      "Fit report is missing {.code {lam_name}} or {.code {sd_name}}.",
      ">" = "Refit with both loadings and unique variances at this tier."
    ))

  ## Per-trait link-implicit residual variance added to the denominator
  ## (matches `extract_communality(link_residual = "auto")` and the
  ## bootstrap path). Treated as a constant in the delta method: for
  ## probit binary this is exactly 1; for families whose residual
  ## variance depends on parameters (e.g. lognormal-Poisson) we are
  ## ignoring the second-order contribution, consistent with how
  ## `bootstrap_Sigma()` summarises its draws.
  link_resid_vec <- if (tier == "phy" || identical(link_residual, "none")) {
    rep(0, T_n)
  } else {
    link_residual_per_trait(fit)
  }
  if (!is.numeric(link_resid_vec) || length(link_resid_vec) != T_n)
    return(c(estimate = NA_real_, lower = NA_real_, upper = NA_real_))
  link_resid_t <- unname(link_resid_vec[trait_idx])
  ## An unavailable residual is not zero: report NA, as the point estimate
  ## from `extract_communality()` does (#2134).
  if (!is.finite(link_resid_t) || link_resid_t < 0)
    return(c(estimate = NA_real_, lower = NA_real_, upper = NA_real_))

  ## Scalar communality at one trait given a report list.
  c2_from_report <- function(rep_x) {
    if (!is.list(rep_x)) return(NA_real_)
    Lam <- rep_x[[lam_name]]
    sdv <- rep_x[[sd_name]]
    if (!is.numeric(Lam) || (!is.null(dim(Lam)) && !is.matrix(Lam)) ||
        !is.numeric(sdv) || length(sdv) != T_n ||
        (!is.null(dim(sdv)) && (!is.matrix(sdv) || ncol(sdv) != 1L)))
      return(NA_real_)
    Lam <- as.matrix(Lam)
    if (nrow(Lam) != T_n || ncol(Lam) < 1L ||
        !all(is.finite(Lam[trait_idx, ])) || !is.finite(sdv[trait_idx]) ||
        sdv[trait_idx] < 0) return(NA_real_)
    sdv <- as.numeric(sdv)
    shared <- sum(Lam[trait_idx, ]^2)
    sigma2 <- sdv[trait_idx]^2
    total  <- shared + sigma2 + link_resid_t
    if (!is.finite(total) || total <= 0) return(NA_real_)
    shared / total
  }

  c2_hat <- unname(c2_from_report(rep0))
  if (!is.finite(c2_hat) || c2_hat <= 0 || c2_hat >= 1)
    return(c(estimate = c2_hat, lower = NA_real_, upper = NA_real_))

  ## Numerical Jacobian of c^2_t with respect to the FIXED parameters,
  ## via `tmb_obj$report()` evaluations -- mirrors `.lambda_se_at_mle()`.
  obj <- fit$tmb_obj
  par_best <- obj$env$last.par.best
  random_idx <- if (length(obj$env$random) > 0L)
    obj$env$random else integer(0)
  fixed_idx <- setdiff(seq_along(par_best), random_idx)
  n_fix <- length(fixed_idx)
  V_fixed <- fit$sd_report$cov.fixed
  if (n_fix == 0L || !is.numeric(par_best) || any(!is.finite(par_best)) ||
      !is.function(obj$report) || !.ci_guard_covariance(V_fixed, n_fix))
    return(c(estimate = c2_hat, lower = NA_real_, upper = NA_real_))

  eps <- 1e-6
  grad_c2 <- numeric(n_fix)
  for (p in seq_len(n_fix)) {
    par_plus <- par_best
    par_plus[fixed_idx[p]] <- par_plus[fixed_idx[p]] + eps
    rep_plus <- tryCatch(obj$report(par_plus), error = function(e) NULL)
    c2_plus <- c2_from_report(rep_plus)
    ## An undefined derivative is not evidence of zero uncertainty.
    if (!is.finite(c2_plus))
      return(c(estimate = c2_hat, lower = NA_real_, upper = NA_real_))
    grad_c2[p] <- (c2_plus - c2_hat) / eps
  }

  var_c2 <- as.numeric(t(grad_c2) %*% V_fixed %*% grad_c2)
  if (!is.finite(var_c2) || var_c2 < 0)
    return(c(estimate = c2_hat, lower = NA_real_, upper = NA_real_))
  se_c2 <- sqrt(var_c2)

  ## Transform to logit-c^2 to respect the (0, 1) support. The delta
  ## method on g(c^2) = log(c^2 / (1 - c^2)) gives
  ##   SE(g) = SE(c^2) / [c^2 (1 - c^2)].
  ## Symmetric Wald on g, back-transform via plogis().
  z <- stats::qnorm((1 - level) / 2, lower.tail = FALSE)
  g_hat <- stats::qlogis(c2_hat)
  jacobian_g <- 1 / (c2_hat * (1 - c2_hat))
  se_g <- se_c2 * jacobian_g
  if (!is.finite(se_g) || se_g <= 0)
    return(c(estimate = c2_hat, lower = NA_real_, upper = NA_real_))
  lo_g <- g_hat - z * se_g
  hi_g <- g_hat + z * se_g
  lo <- unname(stats::plogis(lo_g))
  hi <- unname(stats::plogis(hi_g))

  c(estimate = c2_hat, lower = lo, upper = hi)
}


#' Parametric-bootstrap confidence interval for per-trait communality
#'
#' Wraps [bootstrap_Sigma()] with `what = "communality"` and returns the
#' per-trait percentile bounds at the requested confidence level.
#'
#' @inheritParams .communality_wald_ci
#' @param nsim Integer; number of bootstrap replicates. Default 999.
#' @param seed Optional RNG seed for reproducibility.
#'
#' @return Length-3 numeric vector with names `estimate`, `lower`,
#'   `upper`.
#'
#' @keywords internal
#' @noRd
.communality_bootstrap_ci <- function(fit, tier, trait_idx,
                                      level = 0.95,
                                      nsim = 999L, seed = NULL) {
  if (!inherits(fit, "gllvmTMB_multi"))
    .gllvmTMB_abort_not_multi_fit(fit)
  level <- .drop_scalar_dim(level)
  .ci_guard_level(level)
  if (!.ci_guard_integer(nsim))
    cli::cli_abort(c(
      "{.arg nsim} must be a positive integer.",
      ">" = "Supply a whole bootstrap replicate count of at least 1 within the R integer range."
    ))
  .ci_guard_seed(seed)
  .communality_guard_args(tier, trait_idx)
  trait_idx <- as.integer(trait_idx)

  tier_in <- tier
  tier <- .normalise_level(tier, arg_name = "tier")
  if (!tier %in% c("B", "W", "phy"))
    cli::cli_abort(c(
      "Communality is defined for tiers {.val unit}, {.val unit_obs}, or {.val phy}; got {.val {tier_in}}.",
      ">" = "Choose unit, unit_obs, or phy."
    ))

  rr_used <- switch(
    tier,
    B = isTRUE(fit$use$rr_B),
    W = isTRUE(fit$use$rr_W),
    phy = isTRUE(fit$use$phylo_rr)
  )
  if (!rr_used)
    cli::cli_abort(c(
      "Communality at tier {.val {tier_in}} requires a {.code latent()} term.",
      ">" = "Choose a fitted latent tier or refit with a latent term."
    ))

  trait_names <- levels(fit$data[[fit$trait_col]])
  T_n <- length(trait_names)
  if (trait_idx < 1L || trait_idx > T_n)
    cli::cli_abort(c(
      "{.arg trait_idx} must be in 1:{T_n}; got {trait_idx}.",
      ">" = "Check the fitted trait factor levels and select an existing trait."
    ))

  boot <- suppressMessages(suppressWarnings(bootstrap_Sigma(
    fit,
    n_boot = as.integer(nsim),
    level  = .canonical_level_name(tier),
    what   = "communality",
    conf   = level,
    seed   = seed,
    progress = FALSE
  )))
  key <- paste0("communality_", tier)
  pe <- boot$point_est[[key]]
  lo <- boot$ci_lower[[key]]
  hi <- boot$ci_upper[[key]]
  if (!is.numeric(pe) || !is.numeric(lo) || !is.numeric(hi) ||
      any(c(length(pe), length(lo), length(hi)) < trait_idx))
    return(c(estimate = NA_real_, lower = NA_real_, upper = NA_real_))

  ans <- c(estimate = unname(pe[trait_idx]),
           lower = unname(lo[trait_idx]), upper = unname(hi[trait_idx]))
  if (!is.finite(ans[1L]) || ans[1L] < 0 || ans[1L] > 1)
    return(c(estimate = NA_real_, lower = NA_real_, upper = NA_real_))
  if (any(!is.finite(ans[2:3])) || ans[2L] < 0 || ans[3L] > 1 ||
      ans[2L] > ans[3L]) ans[2:3] <- NA_real_
  ans
}
