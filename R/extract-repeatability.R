## Per-trait repeatability with confidence intervals.
## extract_repeatability() is the canonical user-facing function
## for the per-trait repeatability/ICC R_t = v_B,t / (v_B,t + v_W,t),
## with Wald (default) and bootstrap confidence intervals. The former profile
## token is accepted only to fail loudly with a typed withdrawal.
##
## Conceptual prior: McCune/Nakagawa coxme_icc_ci() in
## https://github.com/kelseybmccune/Time-to-Event_Repeatability/blob/main/R/rptRsurv.R

#' Per-trait repeatability with confidence intervals
#'
#' Returns the per-trait repeatability
#' \deqn{R_t = v_{B,t} / (v_{B,t} + v_{W,t}),}
#' where
#' \deqn{v_{B,t} = [\Lambda_B\Lambda_B^\top]_{tt} + \sigma^2_{B,t}}
#' and
#' \deqn{v_{W,t} = [\Lambda_W\Lambda_W^\top]_{tt} + \sigma^2_{W,t} + \sigma^2_{d,t} + \sigma^2_{\varepsilon,t}.}
#' The first two terms include the shared latent and diagonal companion variance
#' at the unit and observation tiers; \eqn{\sigma^2_{d,t}} is the
#' family-specific link residual used for non-Gaussian traits, and
#' \eqn{\sigma^2_{\varepsilon,t}} is the Gaussian (or lognormal) observation
#' residual. The observation residual is added only when the fit estimates it,
#' which happens when a `unit_obs` record has replicate rows; with one row per
#' record the engine fixes it near zero and nothing is added. The Wald,
#' bootstrap and stored-bootstrap paths all use this definition. The function is
#' intended for a fit returned by [gllvmTMB()] with the relevant ordinary unit
#' and observation-level components.
#' Also known as the intraclass correlation coefficient (ICC) at the unit
#' level.
#'
#' @section Latent versus liability scale:
#' The denominator \eqn{v_{W,t}} includes \eqn{\sigma^2_{d,t}} from the
#' family/link. For binomial, ordinal and multinomial traits the repeatability is
#' therefore on the **liability scale** of de Villemereuil, Schielzeth, Nakagawa
#' and Morrissey (2016, Eq. 24). For Poisson, negative binomial, Gamma, Tweedie
#' and Beta traits \eqn{\sigma^2_{d,t}} is a distribution-specific variance
#' approximation, not a liability-scale variance. The
#' **latent scale** (their Eq. 4) excludes that link-implicit variance; for trait covariances on that scale use
#' [extract_Sigma()] with `link_residual = "none"`.
#'
#' @section Interval calibration:
#' The point estimates are the supported claim. The Wald and bootstrap interval
#' methods here are provided for exploration: their empirical coverage is not
#' certified for this estimand, so treat intervals as exploratory rather than
#' coverage-calibrated. See `NEWS.md` for the current coverage status.
#'
#' @param fit A fit returned by \code{\link{gllvmTMB}}. A
#'   \code{bootstrap_Sigma} object is also accepted when it contains an
#'   \code{ICC_site} summary; in that case the function reuses the stored
#'   point estimates and percentile bounds rather than refitting.
#' @param level Confidence level. Default 0.95.
#' @param method One of \code{"wald"} (default), \code{"profile"}, or
#'   \code{"bootstrap"}. \code{"profile"} is accepted only for backwards
#'   compatibility and aborts because a defensible profile interval for
#'   canonical full-covariance repeatability is not available.
#' @param nsim Number of bootstrap replicates when
#'   \code{method = "bootstrap"}. Default 500.
#' @param seed Optional RNG seed for the bootstrap.
#' @return A data frame with columns \code{trait}, \code{R} (point
#'   estimate), \code{lower}, \code{upper}, \code{method}.
#'
#' @section Method choice:
#' \itemize{
#'   \item \code{"wald"} (default): Gaussian-approximation CI via the delta method
#'     on \code{log(v_B) - log(v_W)}, transformed with \code{plogis()}.
#'   \item \code{"profile"}: withdrawn. It aborts rather than silently
#'     substituting a different interval method or estimand.
#'   \item \code{"bootstrap"}: parametric bootstrap via \code{bootstrap_Sigma()}.
#' }
#'
#' @seealso \code{\link{extract_communality}},
#'   \code{\link{extract_correlations}},
#'   \code{\link{extract_phylo_signal}},
#'   \code{\link{confint.gllvmTMB_multi}}.
#'
#' @section References:
#' Nakagawa, S. & Schielzeth, H. (2010) Repeatability for Gaussian and
#' non-Gaussian data: a practical guide for biologists. \emph{Biological
#' Reviews} \strong{85}, 935-956. \doi{10.1111/j.1469-185X.2010.00141.x}
#'
#' @export
#' @examples
#' ## Simulate 4 traits recorded on a few species at each of 50 sites.
#' ## Every trait varies between sites (the "unit" tier) and between the
#' ## species records within a site (the "unit_obs" tier). A zero beta
#' ## matrix turns off the simulator's environmental effects, which this
#' ## model does not include.
#' set.seed(3)
#' sim <- simulate_site_trait(
#'   n_sites = 50, n_species = 10, n_traits = 4,
#'   mean_species_per_site = 3,
#'   beta = matrix(0, 4, 2),
#'   Lambda_B = matrix(c(0.8, 0.6, -0.5, 0.4), 4, 1),
#'   psi_B = rep(0.3, 4),
#'   Lambda_W = matrix(c(0.5, -0.4, 0.4, 0.3), 4, 1),
#'   sigma2_eps = 0.3
#' )
#' ## One latent factor plus trait-specific variances at each tier. Each
#' ## species record has one value per trait, so the within-site
#' ## trait-specific variances also absorb the measurement noise
#' ## (gllvmTMB prints a note saying so).
#' fit <- gllvmTMB(
#'   value ~ 0 + trait +
#'     latent(0 + trait | site, d = 1, unique = TRUE) +
#'     latent(0 + trait | site_species, d = 1, unique = TRUE),
#'   data     = sim$data,
#'   trait    = "trait",
#'   unit     = "site",
#'   unit_obs = "site_species"
#' )
#' ## Repeatability of each trait: the share of its variance that lies
#' ## between sites, R = between-site / (between-site + within-site),
#' ## where each variance adds up the shared (latent) and trait-specific
#' ## parts of its tier. The Wald interval is built on the log ratio of
#' ## the two variances, so it stays between 0 and 1; it is not
#' ## guaranteed to cover the true value 95% of the time.
#' extract_repeatability(fit)
#' ## The repeatabilities used to simulate the data, for comparison.
#' ## With only 50 sites the estimates above are noisy.
#' tr <- sim$truth
#' v_between <- tr$Lambda_B[, 1]^2 + tr$psi_B
#' v_within <- tr$Lambda_W[, 1]^2 + tr$sigma2_eps
#' round(v_between / (v_between + v_within), 2)
#' \donttest{
#' ## Bootstrap intervals: bootstrap_Sigma() refits the model to 50 data
#' ## sets simulated from the fit, so this part takes tens of seconds.
#' ## A small n_boot keeps the run time down and makes bootstrap_Sigma()
#' ## warn that so few resamples give noisy bounds; real analyses need
#' ## several hundred (the default is 999). These percentile intervals
#' ## are not guaranteed to reach their nominal coverage either.
#' boot <- bootstrap_Sigma(fit, n_boot = 50, level = c("unit", "unit_obs"),
#'                         what = "ICC", progress = FALSE)
#' ## Read the stored bootstrap intervals (no refitting). To do both steps
#' ## in one call, use method = "bootstrap" with nsim and seed instead:
#' ## extract_repeatability(fit, method = "bootstrap", nsim = 50, seed = 1)
#' extract_repeatability(boot)
#' }
extract_repeatability <- function(
  fit,
  level = 0.95,
  method = c("wald", "profile", "bootstrap"),
  nsim = 500L,
  seed = NULL
) {
  method <- match.arg(method)
  .temporal_assert_no_iid_inference(fit, "extract_repeatability")
  if (.gllvmTMB_is_mspl(fit)) {
    .gllvmTMB_mspl_assert_inference(fit, "extract_repeatability")
  }
  if (method == "profile") {
    cli::cli_abort(c(
      "A profile interval for canonical full-covariance repeatability is not currently available.",
      "i" = "The former profile token estimated only a diagonal-companion ratio and omitted shared latent variance.",
      ">" = "Request {.code method = \"wald\"} or {.code method = \"bootstrap\"}, and report the method's limitations."
    ), class = "gllvmTMB_repeatability_profile_withdrawn")
  }
  if (inherits(fit, "bootstrap_Sigma")) {
    return(.repeatability_from_bootstrap(fit))
  }
  if (!inherits(fit, "gllvmTMB_multi")) {
    cli::cli_abort(c(
      "Invalid repeatability input.",
      ">" = "Provide a fit returned by {.fun gllvmTMB} or a {.cls bootstrap_Sigma} object."
    ))
  }
  level <- .drop_scalar_dim(level)
  if (method == "bootstrap") nsim <- .drop_scalar_dim(nsim)
  if (!is.numeric(level) || length(level) != 1L || !is.null(dim(level)) ||
      !is.finite(level) || level <= 0 || level >= 1) {
    cli::cli_abort(c(
      "Repeatability confidence {.arg level} must be strictly between 0 and 1.",
      ">" = "Pass one finite numeric confidence level, for example {.code level = 0.95}."
    ))
  }
  if (method == "bootstrap" &&
      (!is.numeric(nsim) || length(nsim) != 1L || !is.null(dim(nsim)) ||
       !is.finite(nsim) || nsim < 1 || nsim > .Machine$integer.max ||
       nsim != trunc(nsim))) {
    cli::cli_abort(c(
      "Bootstrap {.arg nsim} must be a positive whole number within the integer range.",
      ">" = "Pass a positive integer replicate count, for example {.code nsim = 500L}."
    ))
  }
  .gllvmTMB_mspl_assert_inference(fit, "extract_repeatability")
  .gllvmTMB_require_unweighted_inference(fit, "extract_repeatability")
  trait_names <- levels(fit$data[[fit$trait_col]])
  T <- length(trait_names)
  if (!T || anyNA(trait_names) || anyDuplicated(trait_names)) {
    cli::cli_abort(c(
      "Repeatability requires identifiable trait levels.",
      ">" = "Supply the original fit with its factor-valued trait column."
    ))
  }

  if (method == "wald") {
    ## Wald CI for FULL-Sigma R = vB[t] / (vB[t] + vW[t]), where
    ##   vB[t] = (Lambda_B Lambda_B^T)[t,t] + sd_B[t]^2
    ##   vW[t] = (Lambda_W Lambda_W^T)[t,t] + sd_W[t]^2 + sigma2_d[t]
    ##           + sigma_eps[t]^2 (estimated Gaussian/lognormal residual only)
    ## (Bell 2009; Nakagawa & Schielzeth 2010 latent-scale formula).
    ## sigma2_d[t] is the per-trait distribution-specific / observation-
    ## level latent-scale residual (0 for Gaussian, pi^2/3 for
    ## binomial-logit, log(1 + 1/mu_t) for Poisson, etc.) — see
    ## link_residual_per_trait() in R/extract-sigma.R. Added in M1.6;
    ## pre-fix code omitted this term, biasing repeatability upward
    ## (toward 1) on non-Gaussian fits.
    ## Delta method on the log-odds: log_v[t] = log(vB[t]) - log(vW[t]),
    ## R[t] = plogis(log_v[t]). SE(log_v) computed via numerical
    ## Jacobian of log_v wrt the fixed parameters, times the joint
    ## fixed-parameter covariance from sd_report.
    ## #1379: same gate as confint(method = "wald"), run first -- a missing
    ## sd_report or an all-non-finite covariance (non-PD Hessian) is a classed
    ## error that names the bootstrap, not a NaN interval.
    .confint_require_sdreport(fit, "wald", caller = "extract_repeatability",
                              route = "bootstrap")
    cov_fix <- fit$sd_report$cov.fixed
    if (is.null(cov_fix)) {
      cli::cli_abort(c(
        "Wald repeatability requires {.code sd_report$cov.fixed}, and this fit's {.field sd_report} has none.",
        ">" = "Compute standard errors or request {.code method = \"bootstrap\"}."
      ), class = "gllvmTMB_repeatability_no_cov_fixed")
    }
    ## A finite covariance from a non-PD Hessian is not a trustworthy
    ## curvature estimate either; say so rather than return a clean-looking CI.
    if (isFALSE(fit$sd_report$pdHess)) {
      cli::cli_warn(
        c(
          "The Hessian is not positive-definite ({.code pdHess = FALSE}); the Wald repeatability intervals are not reliable.",
          "i" = "Diagnose with {.run gllvmTMB_diagnose(fit)}, or use a bootstrap interval ({.code method = \"bootstrap\"})."
        ),
        class = "gllvmTMB_repeatability_nonpd_hessian"
      )
    }
    par_full_at_mle <- fit$tmb_obj$env$last.par.best
    random_idx <- fit$tmb_obj$env$random
    fix_idx <- if (length(random_idx) > 0L) {
      setdiff(seq_along(par_full_at_mle), random_idx)
    } else {
      seq_along(par_full_at_mle)
    }
    par_fix_at_mle <- par_full_at_mle[fix_idx]
    if (inherits(cov_fix, "Matrix")) cov_fix <- as.matrix(cov_fix)
    ## Missing or non-finite entries are allowed: the estimates do not depend on
    ## the covariance, and the affected bounds come out as NaN or NA.
    if (!is.matrix(cov_fix) || !(is.numeric(cov_fix) || all(is.na(cov_fix))) ||
        any(dim(cov_fix) != length(fix_idx))) {
      cli::cli_abort(c(
        "Wald repeatability requires a covariance matrix that matches the fixed parameters.",
        ">" = "Recompute standard errors for this fit or request {.code method = \"bootstrap\"}."
      ))
    }

    ## M1.6 fix (2026-05-17): add the per-trait link-residual variance
    ## to vW so the latent-scale repeatability is correctly defined for
    ## non-Gaussian / mixed-family fits. For Gaussian traits the link
    ## residual is 0 and the formula reduces to the previous behaviour
    ## exactly. The link residual is evaluated once at the MLE and
    ## treated as a constant w.r.t. theta_fix in the delta-method
    ## Jacobian — exact for binomial / probit / cloglog (link-defined
    ## constants); first-order approximation for Poisson / NB / Gamma
    ## where sigma2_d depends on fitted mu / phi. Improving Jacobian
    ## accuracy on those families is M3 inference-completeness work.
    sigma2_d <- unname(link_residual_per_trait(fit))
    ## #1569: the estimated Gaussian/lognormal observation residual also
    ## belongs in vW. It depends on theta_fix through report(par)$sigma_eps,
    ## so it is rebuilt inside log_v_function() for the delta-method Jacobian.

    log_v_function <- function(theta_fix) {
      par_full <- par_full_at_mle
      par_full[fix_idx] <- theta_fix
      rep <- fit$tmb_obj$report(par_full)
      Lambda_B <- if (is.null(rep$Lambda_B)) matrix(0, T, 0) else rep$Lambda_B
      Lambda_W <- if (is.null(rep$Lambda_W)) matrix(0, T, 0) else rep$Lambda_W
      sd_B <- if (is.null(rep$sd_B)) rep(0, T) else rep$sd_B
      sd_W <- if (is.null(rep$sd_W)) rep(0, T) else rep$sd_W
      obs <- unname(.icc_observation_residual(fit, sigma_eps = rep$sigma_eps))
      if (inherits(Lambda_B, "Matrix")) Lambda_B <- as.matrix(Lambda_B)
      if (inherits(Lambda_W, "Matrix")) Lambda_W <- as.matrix(Lambda_W)
      if (!is.matrix(Lambda_B) || !is.numeric(Lambda_B) || nrow(Lambda_B) != T ||
          !is.matrix(Lambda_W) || !is.numeric(Lambda_W) || nrow(Lambda_W) != T ||
          !all(vapply(list(sd_B, sd_W, sigma2_d, obs), function(x) {
            is.numeric(x) && length(x) == T &&
              (is.null(dim(x)) || (is.matrix(x) && any(dim(x) == 1L))) &&
              all(is.finite(x))
          }, logical(1L)))) {
        cli::cli_abort(c(
          "Wald repeatability variance components do not match the fitted traits.",
          ">" = "Supply an intact model with finite variance components for every trait."
        ))
      }
      vB <- diag(Lambda_B %*% t(Lambda_B)) + as.numeric(sd_B)^2
      vW <- diag(Lambda_W %*% t(Lambda_W)) + as.numeric(sd_W)^2 +
        as.numeric(sigma2_d) + as.numeric(obs)
      if (any(!is.finite(vB)) || any(!is.finite(vW)) ||
          any(vB <= 0) || any(vW <= 0)) {
        cli::cli_abort(c(
          "Wald repeatability needs vB > 0 and vW > 0, both finite.",
          ">" = "Refit with ordinary {.fn latent} or standalone {.fn indep} at each tier."
        ))
      }
      log(vB) - log(vW)
    }

    ## Inline forward-difference Jacobian (T x length(fix_idx))
    log_v_at_mle <- log_v_function(par_fix_at_mle)
    n_par <- length(par_fix_at_mle)
    eps <- 1e-6
    J <- matrix(0, T, n_par)
    for (j in seq_len(n_par)) {
      tp <- par_fix_at_mle
      tp[j] <- tp[j] + eps
      J[, j] <- (log_v_function(tp) - log_v_at_mle) / eps
    }
    var_log_v <- diag(J %*% cov_fix %*% t(J))
    se <- sqrt(pmax(var_log_v, 0))

    z <- stats::qnorm((1 - level) / 2, lower.tail = FALSE)
    R_hat <- stats::plogis(log_v_at_mle)
    lo <- stats::plogis(log_v_at_mle - z * se)
    hi <- stats::plogis(log_v_at_mle + z * se)

    return(data.frame(
      trait = trait_names,
      R = unname(R_hat),
      lower = unname(lo),
      upper = unname(hi),
      method = "wald",
      stringsAsFactors = FALSE,
      row.names = NULL
    ))
  }

  ## bootstrap
  boot <- .with_bootstrap_count_arg("nsim", suppressMessages(bootstrap_Sigma(
    fit,
    n_boot = as.integer(nsim),
    level = c("unit", "unit_obs"),
    what = "ICC",
    conf = level,
    seed = seed,
    progress = FALSE
  )))
  if (!is.list(boot) || !is.list(boot[["point_est"]]) ||
      is.null(boot[["point_est"]][["ICC_site"]])) {
    cli::cli_abort(c(
      "ICC bootstrap failed; need both B and W tiers in the fit.",
      ">" = "Fit both unit and unit_obs components before requesting bootstrap repeatability."
    ))
  }
  .repeatability_from_bootstrap(boot, fit_traits = trait_names)
}

.repeatability_bootstrap_bound <- function(x, trait_names, field) {
  if (is.null(x)) {
    return(rep(NA_real_, length(trait_names)))
  }
  if (is.matrix(x) && identical(dim(x), c(1L, 1L)) && is.numeric(x)) {
    x <- as.numeric(x)
  }
  if (!is.numeric(x) || !is.null(dim(x)) || any(is.infinite(x))) {
    cli::cli_abort(c(
      "Bootstrap repeatability {.field {field}} must be numeric, with only finite, NA or NaN values.",
      ">" = "Supply a numeric vector of percentile bounds, using NA for unavailable intervals."
    ), class = "gllvmTMB_invalid_bootstrap_Sigma")
  }
  ## Match by name first: a named bound may carry traits beyond the estimates.
  nm <- names(x)
  if (!is.null(nm)) {
    idx <- match(trait_names, nm)
    if (anyNA(nm) || any(!nzchar(nm)) || anyDuplicated(nm) || anyNA(idx)) {
      cli::cli_abort(c(
        "Bootstrap repeatability {.field {field}} names do not cover every point-estimate trait uniquely.",
        ">" = "Supply each point-estimate trait name exactly once."
      ), class = "gllvmTMB_invalid_bootstrap_Sigma")
    }
    x <- x[idx]
  }
  if (length(x) != length(trait_names)) {
    cli::cli_abort(c(
      "Bootstrap repeatability {.field {field}} does not match the point-estimate length.",
      ">" = "Supply exactly one bound per point-estimate trait."
    ), class = "gllvmTMB_invalid_bootstrap_Sigma")
  }
  as.numeric(x)
}

.repeatability_from_bootstrap <- function(boot, fit_traits = NULL) {
  if (!is.list(boot)) {
    cli::cli_abort(c(
      "Malformed {.cls bootstrap_Sigma} object.",
      ">" = "Supply the original list containing the stored bootstrap summaries."
    ), class = "gllvmTMB_invalid_bootstrap_Sigma")
  }
  point_est <- boot[["point_est"]]
  pe <- if (is.list(point_est)) point_est[["ICC_site"]] else NULL
  if (is.null(pe)) {
    cli::cli_abort(c(
      "No repeatability / ICC bootstrap summary is available.",
      ">" = "Call {.fun bootstrap_Sigma} with {.code what = \"ICC\"} and both {.code level = c(\"unit\", \"unit_obs\")}."
    ), class = "gllvmTMB_invalid_bootstrap_Sigma")
  }
  if (is.matrix(pe) && identical(dim(pe), c(1L, 1L)) && is.numeric(pe)) {
    pe <- as.numeric(pe)
  }
  ## A fit's own bootstrap may leave one trait without a repeatability; keep
  ## that NA beside the others. A stored object must be complete.
  if (!is.numeric(pe) || !is.null(dim(pe)) || length(pe) == 0L ||
      (is.null(fit_traits) && any(!is.finite(pe))) || any(is.infinite(pe)) ||
      any(pe < 0 | pe > 1, na.rm = TRUE)) {
    cli::cli_abort(c(
      "Malformed {.cls bootstrap_Sigma} repeatability summary.",
      ">" = "Supply {.code point_est$ICC_site} as a non-empty finite numeric vector of repeatabilities between 0 and 1."
    ), class = "gllvmTMB_invalid_bootstrap_Sigma")
  }
  trait_names <- names(pe)
  if (is.null(trait_names)) {
    trait_names <- fit_traits %||% paste0("trait_", seq_along(pe))
  }
  if (length(trait_names) != length(pe) || anyNA(trait_names) ||
      any(!nzchar(trait_names)) || anyDuplicated(trait_names) ||
      (!is.null(fit_traits) && !setequal(trait_names, fit_traits))) {
    cli::cli_abort(c(
      "Bootstrap repeatability point-estimate trait names are missing, duplicated, or inconsistent.",
      ">" = "Supply one point estimate per trait with unique, non-empty names matching the fitted traits."
    ), class = "gllvmTMB_invalid_bootstrap_Sigma")
  }
  ci_lower <- boot[["ci_lower"]]
  ci_upper <- boot[["ci_upper"]]
  if ((!is.null(ci_lower) && !is.list(ci_lower)) ||
      (!is.null(ci_upper) && !is.list(ci_upper))) {
    cli::cli_abort(c(
      "Malformed bootstrap repeatability confidence-bound containers.",
      ">" = "Supply ci_lower and ci_upper as lists containing ICC_site bounds, or omit unavailable bounds."
    ), class = "gllvmTMB_invalid_bootstrap_Sigma")
  }
  lower <- .repeatability_bootstrap_bound(
    ci_lower[["ICC_site"]],
    trait_names = trait_names,
    field = "ci_lower"
  )
  upper <- .repeatability_bootstrap_bound(
    ci_upper[["ICC_site"]],
    trait_names = trait_names,
    field = "ci_upper"
  )
  if (any(lower > upper, na.rm = TRUE)) {
    cli::cli_abort(c(
      "Bootstrap repeatability lower bounds exceed upper bounds.",
      ">" = "Check the trait alignment and supply ordered confidence bounds."
    ), class = "gllvmTMB_invalid_bootstrap_Sigma")
  }
  if (!is.null(fit_traits)) {
    idx <- match(fit_traits, trait_names)
    return(data.frame(
      trait = fit_traits,
      R = as.numeric(pe[idx]),
      lower = lower[idx],
      upper = upper[idx],
      method = "bootstrap",
      stringsAsFactors = FALSE
    ))
  }
  tbl <- data.frame(
    trait = trait_names,
    R = unname(as.numeric(pe)),
    lower = lower,
    upper = upper,
    method = "bootstrap",
    stringsAsFactors = FALSE
  )
  attr(tbl, "notes") <- sprintf(
    "Bootstrap percentile intervals from bootstrap_Sigma(); n_boot = %s, n_failed = %s, conf = %s.",
    boot$n_boot,
    boot$n_failed,
    boot$conf
  )
  attr(tbl, "bootstrap") <- list(
    conf = boot$conf,
    n_boot = boot$n_boot,
    n_failed = boot$n_failed,
    ci_method = boot$ci_method,
    link_residual = boot$link_residual
  )
  tbl
}
