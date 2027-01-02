## Stage 5/8 helpers: biological summaries from fits returned by
## gllvmTMB(). These compute the manuscript's Sigma_B, Sigma_W, ICCs,
## communalities, and ordination scores from $report and $opt$par.

#' Between-site covariance matrix Sigma_B (soft-deprecated compatibility wrapper)
#'
#' Returns the implied between-unit trait covariance
#' \eqn{\Sigma_B = \Lambda_B \Lambda_B^\top + \boldsymbol\Psi_B} and its correlation
#' matrix. This is a thin wrapper around the unified
#' [extract_Sigma()] function: equivalent to
#' `extract_Sigma(fit, level = "unit", part = "total")` but with the
#' historical `Sigma_B` / `R_B` field names.
#'
#' Prefer [extract_Sigma()] for new code; that interface lets you ask
#' for the rr-only `"shared"` component or the diag-only `"unique"`
#' component, exposes the binomial-link implicit-residual option, and
#' will be the entry point for 3+ rr tiers when the engine adds them.
#'
#' @section Lifecycle:
#' Soft-deprecated in 0.7.0. Existing calls continue to return the historical
#' `Sigma_B` / `R_B` names, but new code should use
#' `extract_Sigma(fit, level = "unit")`.
#'
#' @param fit A fit returned by [gllvmTMB()].
#' @return A list with `Sigma_B` (T x T covariance), `R_B` (correlation),
#'   or `NULL` if no rr/diag term is present at the between-unit tier.
#' @seealso [extract_Sigma()] — the canonical unified API; pass
#'   `level = "unit"` for the same matrix.
#' @keywords internal
#' @export
extract_Sigma_B <- function(fit) {
  lifecycle::deprecate_soft(
    "0.7.0",
    "extract_Sigma_B()",
    "extract_Sigma(level = \"unit\")"
  )
  .extract_Sigma_legacy_payload(fit, level = "unit")
}

## `link_residual = "none"` keeps extract_Sigma_B() / extract_Sigma_W(),
## summary() and tidy()'s sd_global / sd_local on the latent scale.
## getResidualCov() / getResidualCor() ask for "auto" (#1980).
.extractor_check_fit <- function(fit) {
  if (!is.list(fit) || !inherits(fit, c("gllvmTMB_multi", "gllvmTMB_julia", "gllvmTMB_va"))) {
    cli::cli_abort(c(
      "{.arg fit} must be a fitted gllvmTMB model.",
      ">" = "Pass the object returned by {.fun gllvmTMB}."
    ))
  }
  invisible(NULL)
}

.extractor_choice <- function(x, choices, arg) {
  if (is.null(x) || identical(x, choices)) {
    return(choices[[1L]])
  }
  if (is.character(x) && is.null(dim(x)) && length(x) == 1L && !is.na(x)) {
    index <- pmatch(x, choices)
    if (!is.na(index)) {
      return(choices[[index]])
    }
  }
  cli::cli_abort(c(
    "{.arg {arg}} must be one of {.val {choices}}.",
    ">" = "Supply a single supported value for {.arg {arg}}."
  ))
}

.extractor_matrix <- function(x) {
  if (inherits(x, "Matrix")) as.matrix(x) else x
}

.extractor_check_sigma <- function(out, allow_na = FALSE) {
  sigma <- if (is.list(out)) .extractor_matrix(out[["Sigma"]]) else NULL
  if (!is.matrix(sigma) || !is.numeric(sigma) || nrow(sigma) < 1L ||
      nrow(sigma) != ncol(sigma) || any(is.infinite(sigma)) ||
      any(is.nan(sigma)) || (!allow_na && anyNA(sigma)) ||
      any(diag(sigma) < 0, na.rm = TRUE)) {
    cli::cli_abort(c(
      "The extracted {.field Sigma} must be a non-empty square numeric covariance matrix with finite, non-negative variances.",
      ">" = "Check the fitted variance components and refit the model if the covariance report is incomplete."
    ))
  }
  invisible(NULL)
}

.extract_Sigma_legacy_payload <- function(fit, level, link_residual = "none") {
  .extractor_check_fit(fit)
  level <- .extractor_choice(level, c("unit", "unit_obs"), "level")
  link_residual <- .extractor_choice(link_residual, c("auto", "none"), "link_residual")
  out <- extract_Sigma(fit, level = level, part = "total", link_residual = link_residual)
  if (is.null(out)) {
    return(NULL)
  }
  .extractor_check_sigma(out, allow_na = identical(link_residual, "auto"))
  correlation <- .extractor_matrix(out[["R"]])
  if (!is.matrix(correlation) || !is.numeric(correlation) ||
      !identical(dim(correlation), dim(out[["Sigma"]])) || any(is.infinite(correlation))) {
    cli::cli_abort(c(
      "The extracted {.field R} must be a numeric correlation matrix matching {.field Sigma}.",
      ">" = "Use a fit with a complete covariance and correlation report."
    ))
  }
  suffix <- if (identical(level, "unit")) "B" else "W"
  stats::setNames(list(out$Sigma, out$R), c(paste0("Sigma_", suffix), paste0("R_", suffix)))
}

#' Within-site covariance matrix Sigma_W (soft-deprecated compatibility wrapper)
#'
#' Returns \eqn{\Sigma_W = \Lambda_W \Lambda_W^\top + \boldsymbol\Psi_W} and the
#' correlation. Thin wrapper around [extract_Sigma()] with
#' `level = "unit_obs"`. Prefer the unified interface for new code.
#'
#' @section Lifecycle:
#' Soft-deprecated in 0.7.0. Existing calls continue to return the historical
#' `Sigma_W` / `R_W` names, but new code should use
#' `extract_Sigma(fit, level = "unit_obs")`.
#'
#' @inheritParams extract_Sigma_B
#' @return A list with `Sigma_W` and `R_W`, or `NULL`.
#' @seealso [extract_Sigma()] — the canonical unified API; pass
#'   `level = "unit_obs"` for the same matrix.
#' @keywords internal
#' @export
extract_Sigma_W <- function(fit) {
  lifecycle::deprecate_soft(
    "0.7.0",
    "extract_Sigma_W()",
    "extract_Sigma(level = \"unit_obs\")"
  )
  .extract_Sigma_legacy_payload(fit, level = "unit_obs")
}

#' Site / individual-level ICC per trait
#'
#' \deqn{\mathrm{ICC}_t \;=\; \frac{(\boldsymbol\Sigma_B)_{tt}}{(\boldsymbol\Sigma_B)_{tt} + (\boldsymbol\Sigma_W)_{tt}}.}
#'
#' Calls [extract_Sigma()] internally for both levels with `part = "total"`,
#' so the diagonal of each \eqn{\boldsymbol\Sigma} includes the
#' \eqn{\boldsymbol\Psi} component when it is present. Ordinary `latent()`
#' includes \eqn{\boldsymbol\Psi} by default; if either level uses
#' `latent(..., unique = FALSE)`, the corresponding advisory message
#' fires and the ICC is computed against the no-Psi diagonal.
#'
#' For non-Gaussian fits the per-trait link-implicit residual is included
#' in the within-unit variance by default when `link_residual = "auto"`
#' (see [extract_Sigma()]); set
#' `link_residual = "none"` for the latent/Psi-implied scale only.
#'
#' For Gaussian (and lognormal) traits the observation residual
#' \eqn{\sigma^2_\varepsilon} is added to the within-unit variance whenever the
#' fit estimates it, which happens when a `unit_obs` record has replicate rows.
#' This holds for either `link_residual` value, because
#' \eqn{\sigma^2_\varepsilon} is a fitted variance, not a link residual. When
#' the engine fixes \eqn{\sigma_\varepsilon} (one row per record), nothing is
#' added.
#'
#' @inheritParams extract_Sigma_B
#' @param link_residual For non-Gaussian fits: `"auto"` (default) adds each
#'   trait's family/link implicit residual to \eqn{(\boldsymbol\Sigma_W)_{tt}};
#'   `"none"` omits those additions. The estimated Gaussian observation
#'   residual is added under both values.
#' @return Numeric vector indexed by trait, or `NULL` if either Sigma_B or
#'   Sigma_W is unavailable.
#' @seealso [extract_proportions()] for the canonical per-trait variance
#'   decomposition (B / W / phy / link-residual shares); [extract_Sigma()]
#'   for the unified covariance API; [extract_communality()].
#' @keywords internal
#' @export
extract_ICC_site <- function(fit, link_residual = c("auto", "none")) {
  .extractor_check_fit(fit)
  link_residual <- if (missing(link_residual)) "auto" else
    .extractor_choice(link_residual, c("auto", "none"), "link_residual")
  ## Implicit residual contributes to within-unit variance only (W tier),
  ## not to between-unit variance (B tier).
  B <- extract_Sigma(
    fit,
    level = "unit",
    part = "total",
    link_residual = "none"
  )
  W <- extract_Sigma(
    fit,
    level = "unit_obs",
    part = "total",
    link_residual = link_residual
  )
  if (is.null(B) || is.null(W)) {
    return(NULL)
  }
  .extractor_check_sigma(B)
  .extractor_check_sigma(W, allow_na = identical(link_residual, "auto"))
  trait_names <- .icc_trait_names(fit)
  if (!identical(dim(B$Sigma), dim(W$Sigma)) || nrow(B$Sigma) != length(trait_names)) {
    cli::cli_abort(c(
      "Between-unit and within-unit covariance dimensions must match the fitted traits.",
      ">" = "Use both covariance tiers from the same fitted model with its original trait data."
    ))
  }
  vB <- diag(.extractor_matrix(B$Sigma))
  residual <- .icc_observation_residual(fit)
  if (!is.numeric(residual) || !is.null(dim(residual)) ||
      length(residual) != length(vB) || any(!is.finite(residual)) || any(residual < 0)) {
    cli::cli_abort(c(
      "The observation residual must contain one finite, non-negative variance per trait.",
      ">" = "Check the fitted observation residuals and refit with the original trait data."
    ))
  }
  vW <- diag(.extractor_matrix(W$Sigma)) + residual
  icc <- .safe_icc_ratio(vB, vW)
  names(icc) <- trait_names
  icc
}

## Observation residual sigma_eps^2 of Gaussian / lognormal traits for the
## within-unit variance of the ICC and repeatability (#1569). It is added only
## when the fit estimates sigma_eps (replicate rows inside a unit_obs record).
## When the engine fixes sigma_eps near zero (one row per record) nothing is
## added. `sigma_eps` overrides the fitted value (the Wald path passes
## `report(par)$sigma_eps`). Zero for non-Gaussian traits.
.icc_trait_names <- function(fit) {
  trait <- if (is.list(fit)) fit[["trait_col"]] else NULL
  if (!is.character(trait) || length(trait) != 1L || !is.null(dim(trait)) ||
      is.na(trait) || !nzchar(trimws(trait)) || !is.list(fit[["data"]]) ||
      !trait %in% names(fit[["data"]]) || !is.factor(fit[["data"]][[trait]]) ||
      !length(levels(fit[["data"]][[trait]]))) {
    cli::cli_abort(c(
      "The fit must identify a factor trait column with at least one level.",
      ">" = "Use the original fitted object with its {.field trait_col} and {.field data} intact."
    ))
  }
  levels(fit[["data"]][[trait]])
}

.icc_observation_residual <- function(fit, sigma_eps = NULL) {
  trait_names <- .icc_trait_names(fit)
  if (.gllvmTMB_sigma_eps_mapped_off(fit)) {
    return(stats::setNames(numeric(length(trait_names)), trait_names))
  }
  if (!is.null(sigma_eps) && (!is.numeric(sigma_eps) || !length(sigma_eps) ||
      any(!is.finite(sigma_eps)) || any(sigma_eps < 0))) {
    cli::cli_abort(c(
      "{.arg sigma_eps} must contain finite, non-negative observation standard deviations.",
      ">" = "Pass the fitted observation standard deviations or leave {.arg sigma_eps} as NULL."
    ))
  }
  .variance_share_residual_per_trait(fit, sigma_eps = sigma_eps)
}

## Observation residual sigma_eps^2 for Gaussian / lognormal traits when a
## latent() tier has no per-trait diagonal Psi (unique = FALSE). Refs #2289.
.communality_observation_residual <- function(fit, level) {
  trait_names <- levels(fit$data[[fit$trait_col]])
  zero <- stats::setNames(numeric(length(trait_names)), trait_names)
  if (!level %in% c("B", "W")) {
    return(zero)
  }
  diag_used <- if (identical(level, "B")) {
    isTRUE(fit$use$diag_B)
  } else {
    isTRUE(fit$use$diag_W)
  }
  dep_used <- if (identical(level, "B")) {
    isTRUE(fit$use$dep_B)
  } else {
    isTRUE(fit$use$dep_W)
  }
  if (diag_used || dep_used) {
    return(zero)
  }
  ## When a within-unit W tier is present, sigma_eps sits below W rather than
  ## acting as the between-unit B residual.
  if (identical(level, "B") &&
      (isTRUE(fit$use$rr_W) || isTRUE(fit$use$diag_W))) {
    return(zero)
  }
  known_eps <- fit$known_sigma_eps
  has_known_eps <- is.numeric(known_eps) &&
    length(known_eps) == 1L &&
    is.finite(known_eps) &&
    known_eps > 0
  if (.gllvmTMB_sigma_eps_mapped_off(fit) && !has_known_eps) {
    return(zero)
  }
  sigma_override <- if (has_known_eps && is.null(fit$report$sigma_eps)) {
    known_eps
  } else {
    NULL
  }
  .variance_share_residual_per_trait(fit, sigma_eps = sigma_override)
}

.safe_icc_ratio <- function(vB, vW) {
  if (!is.numeric(vB) || !is.numeric(vW) || !is.null(dim(vB)) ||
      !is.null(dim(vW)) || length(vB) != length(vW) ||
      any(vB < 0, na.rm = TRUE) || any(vW < 0, na.rm = TRUE)) {
    cli::cli_abort(c(
      "{.arg vB} and {.arg vW} must be equal-length numeric vectors of non-negative variances.",
      ">" = "Supply aligned between-unit and within-unit variance vectors, one entry per trait."
    ))
  }
  denom <- vB + vW
  out <- rep(NA_real_, length(denom))
  ok <- is.finite(denom) & denom > 0
  out[ok] <- vB[ok] / denom[ok]
  out
}

#' Communality of each trait
#'
#' \deqn{c_t^2 \;=\; \frac{(\boldsymbol\Lambda \boldsymbol\Lambda^{\!\top})_{tt}}{(\boldsymbol\Lambda \boldsymbol\Lambda^{\!\top})_{tt} + \psi_{tt}}.}
#'
#' The proportion of trait \eqn{t}'s variance that is *shared* with the
#' other traits via the latent factors. Bounded between 0 and 1. Calls
#' [extract_Sigma()] internally for the chosen level, so the diagonal
#' uses the full \eqn{\boldsymbol\Sigma = \boldsymbol\Lambda \boldsymbol\Lambda^{\!\top} + \boldsymbol\Psi}
#' decomposition. Ordinary `latent()` includes \eqn{\boldsymbol\Psi}
#' by default.
#'
#' ## Caveat: communality with no-Psi fits
#'
#' If the fit uses `latent(..., unique = FALSE)` at the requested
#' level, then \eqn{\boldsymbol\Psi = \mathbf 0}. For Gaussian and
#' lognormal traits (when no lower within-unit tier sits below `"unit"`
#' and `sigma_eps` is not mapped off), `extract_communality()` adds the
#' shared observation residual `sigma_eps^2` to the denominator so
#' `c_t^2 = lambda_t^2 / (lambda_t^2 + sigma_eps^2)` remains meaningful
#' rather than collapsing to `1`. For other families without a link
#' residual (or when `sigma_eps` is mapped off), `c_t^2 = 1` for every
#' trait and the [extract_Sigma()] advisory message flags that the tier
#' is latent-only. Use ordinary `latent()` with the default
#' `unique = TRUE` for per-trait uniqueness.
#'
#' For non-Gaussian fits the per-trait link-implicit residual (e.g.
#' \eqn{\pi^2/3} for binomial logit, \eqn{\log(1 + 1/\hat\mu)} for Poisson
#' log) is added to the denominator by default when `link_residual = "auto"`;
#' pass `link_residual = "none"` to suppress (see [extract_Sigma()]).
#'
#' @param fit A fit returned by [gllvmTMB()]. A [bootstrap_Sigma()] result is
#'   also accepted when it contains `communality` summaries; in that case the
#'   function reuses the stored point estimates and percentile bounds rather
#'   than refitting.
#' @param level `"unit"` (between-unit), `"unit_obs"` (within-unit), or
#'   `"phy"` (phylogenetic tier). Legacy aliases `"B"` and `"W"` are accepted
#'   with a deprecation warning.
#' @param link_residual For non-Gaussian fits: `"auto"` (default) adds each
#'   trait's family/link implicit residual to the denominator; `"none"`
#'   returns communalities on the fitted model covariance scale without
#'   link-residual additions. With `"auto"`, a trait with no single link
#'   residual, as in [isdm_sources()] fits, gets `NA`.
#' @param ci Logical. When `TRUE`, returns a tidy data frame with
#'   confidence-interval columns; when `FALSE` (the default), returns a
#'   plain named numeric vector for backward compatibility.
#' @param conf_level Confidence level when `ci = TRUE`. Default 0.95.
#' @param method One of `"wald"` (default), `"bootstrap"`, or `"profile"`.
#'   Only used when `ci = TRUE`. The nonlinear penalty-profile prototype is
#'   currently withheld from the public release; requesting `"profile"` stops
#'   with an explanation. Bootstrap is a slower simulation-and-refit option and
#'   is not automatically coverage-calibrated.
#' @param nsim Number of bootstrap replicates when `method = "bootstrap"`.
#'   Default 500.
#' @param seed Optional RNG seed for the bootstrap.
#' @return When `ci = FALSE`: a numeric vector indexed by trait.
#'   When `ci = TRUE`: a data frame with columns `trait`, `tier`, `c2`,
#'   `lower`, `upper`, `method`. For a `bootstrap_Sigma` input, the interval
#'   columns are copied from the bootstrap object.
#' @seealso [extract_Sigma()]; [extract_ICC_site()];
#'   [extract_correlations()]; [extract_repeatability()];
#'   [confint.gllvmTMB_multi()].
#' @examples
#' ## Simulate 6 traits recorded on a few species at each of 80 sites.
#' ## Between sites, the traits share one latent axis (the loadings in
#' ## Lambda_B) and each trait also has its own unique variance (psi_B).
#' ## sigma2_eps is the variance of the remaining noise in each
#' ## observation. beta = 0 turns off the simulator's environmental
#' ## effects, which this model does not include.
#' set.seed(2)
#' Lambda_B <- matrix(c(0.9, 0.7, 0.5, -0.6, 0.4, 0.8), ncol = 1)
#' sim <- simulate_site_trait(
#'   n_sites = 80, n_species = 10, n_traits = 6,
#'   mean_species_per_site = 3,
#'   beta = matrix(0, 6, 2),
#'   Lambda_B = Lambda_B,
#'   psi_B = rep(0.3, 6),
#'   sigma2_eps = 0.3
#' )
#' ## One latent axis between sites. unique = TRUE also estimates each
#' ## trait's unique variance; without it every communality would be 1.
#' fit <- gllvmTMB(
#'   value ~ 0 + trait +
#'     latent(0 + trait | site, d = 1, unique = TRUE),
#'   data  = sim$data,
#'   trait = "trait",
#'   unit  = "site"
#' )
#' ## Communality of each trait between sites: the share of its
#' ## between-site variance that comes from the shared latent axis
#' extract_communality(fit, level = "unit")
#' ## The true values used to simulate the data, for comparison
#' shared <- rowSums(Lambda_B^2)
#' round(shared / (shared + 0.3), 2)
#' ## Wald intervals, built on the logit scale so they stay between 0
#' ## and 1. They are approximate and are not guaranteed to reach their
#' ## nominal coverage, especially with few units.
#' extract_communality(fit, level = "unit", ci = TRUE, method = "wald")
#' \donttest{
#' ## Bootstrap intervals: bootstrap_Sigma() refits the model to data
#' ## simulated from the fit. A small n_boot keeps the run time down and
#' ## makes bootstrap_Sigma() warn that so few resamples give noisy
#' ## bounds; real analyses need several hundred (the default is 999).
#' ## These percentile intervals are not guaranteed to reach their
#' ## nominal coverage either.
#' boot <- bootstrap_Sigma(fit, n_boot = 50, level = "unit",
#'                         what = "communality", progress = FALSE)
#' extract_communality(boot, level = "unit", ci = TRUE)
#' }
#' @export
extract_communality <- function(
  fit,
  level = c("unit", "unit_obs", "phy", "B", "W"),
  link_residual = c("auto", "none"),
  ci = FALSE,
  conf_level = 0.95,
  method = c("wald", "bootstrap", "profile"),
  nsim = 500L,
  seed = NULL
) {
  level <- if (missing(level)) "unit" else
    .extractor_choice(level, c("unit", "unit_obs", "phy", "B", "W"), "level")
  level <- .normalise_level(level, arg_name = "level")
  link_residual <- if (missing(link_residual)) "auto" else
    .extractor_choice(link_residual, c("auto", "none"), "link_residual")
  method <- if (missing(method)) "wald" else
    .extractor_choice(method, c("wald", "bootstrap", "profile"), "method")
  if (inherits(fit, "bootstrap_Sigma")) {
    return(.communality_from_bootstrap(fit, level = level, ci = isTRUE(ci)))
  }
  if (!inherits(fit, "gllvmTMB_multi")) {
    cli::cli_abort(c(
      "Provide a fit returned by {.fun gllvmTMB} or a {.cls bootstrap_Sigma} object.",
      ">" = "Pass a multivariate fit or the result of {.fn bootstrap_Sigma} with communality summaries."
    ))
  }
  if (isTRUE(ci)) {
    .gllvmTMB_mspl_assert_inference(fit, "extract_communality(ci = TRUE)")
    .gllvmTMB_require_unweighted_inference(fit, "extract_communality(ci = TRUE)")
  }
  rr_used <- switch(
    level,
    B = isTRUE(fit$use$rr_B),
    W = isTRUE(fit$use$rr_W),
    phy = isTRUE(fit$use$phylo_rr),
    FALSE
  )
  if (!rr_used) {
    return(NULL)
  }
  ## Pull shared (LL^T) and total (LL^T + Psi [+ link residual]) via extract_Sigma.
  ## We've already done the boundary normalisation here, so set
  ## `.skip_warn = TRUE` to prevent extract_Sigma from re-warning on the
  ## same legacy alias.
  shared <- suppressMessages(
    extract_Sigma(
      fit,
      level = level,
      part = "shared",
      link_residual = "none",
      .skip_warn = TRUE
    )
  )
  total <- extract_Sigma(
    fit,
    level = level,
    part = "total",
    link_residual = link_residual,
    .skip_warn = TRUE
  )
  if (is.null(shared) || is.null(total)) {
    return(NULL)
  }
  trait_names <- levels(fit$data[[fit$trait_col]])
  obs_resid <- .communality_observation_residual(fit, level = level)
  denom <- diag(total$Sigma) + unname(obs_resid[trait_names])
  out_pe <- diag(shared$Sigma) / denom
  names(out_pe) <- trait_names

  if (!isTRUE(ci)) {
    return(out_pe)
  }

  ## CI path. The former nonlinear penalty-profile route could accept loose
  ## constraints and unconverged refits, so it is not a public release route.
  if (method == "profile") {
    cli::cli_abort(c(
      "Nonlinear profile intervals for communality are not currently available.",
      "i" = "The penalty-based constrained-refit prototype has been withdrawn pending an exact constraint solver and calibration evidence.",
      ">" = "Use {.code ci = FALSE} for point estimates, or request {.code method = \"wald\"} or {.code method = \"bootstrap\"} and report their limitations."
    ), class = "gllvmTMB_nonlinear_profile_withdrawn")
  }
  if (method == "wald") {
    rows <- lapply(seq_along(trait_names), function(t) {
      ci_t <- .communality_wald_ci(
        fit,
        tier = .canonical_level_name(level),
        trait_idx = t,
        level = conf_level,
        link_residual = link_residual
      )
      data.frame(
        trait = trait_names[t],
        tier = .canonical_level_name(level),
        c2 = unname(ci_t["estimate"]),
        lower = unname(ci_t["lower"]),
        upper = unname(ci_t["upper"]),
        method = "wald",
        stringsAsFactors = FALSE
      )
    })
    return(do.call(rbind, rows))
  }
  ## bootstrap
  boot <- .with_bootstrap_count_arg("nsim", suppressMessages(bootstrap_Sigma(
    fit,
    n_boot = as.integer(nsim),
    level = .canonical_level_name(level),
    what = "communality",
    conf = conf_level,
    link_residual = link_residual,
    seed = seed,
    progress = FALSE
  )))
  key <- paste0("communality_", level)
  pe <- boot$point_est[[key]]
  lo <- boot$ci_lower[[key]]
  hi <- boot$ci_upper[[key]]
  if (is.null(pe)) {
    return(data.frame(
      trait = trait_names,
      tier = .canonical_level_name(level),
      c2 = out_pe,
      lower = NA_real_,
      upper = NA_real_,
      method = "bootstrap",
      stringsAsFactors = FALSE
    ))
  }
  data.frame(
    trait = trait_names,
    tier = .canonical_level_name(level),
    c2 = as.numeric(pe),
    lower = as.numeric(lo),
    upper = as.numeric(hi),
    method = "bootstrap",
    stringsAsFactors = FALSE
  )
}

.communality_bootstrap_levels <- function(boot) {
  sub(
    "^communality_",
    "",
    grep("^communality_", names(boot$point_est), value = TRUE)
  )
}

.communality_bootstrap_bound <- function(x, trait_names, field) {
  if (is.null(x)) {
    return(rep(NA_real_, length(trait_names)))
  }
  out <- as.numeric(x)
  nm <- names(x)
  if (!is.null(nm)) {
    out <- out[match(trait_names, nm)]
  }
  if (length(out) != length(trait_names)) {
    cli::cli_abort(c(
      "Bootstrap communality {.field {field}} does not match the point-estimate length.",
      ">" = "Regenerate the bootstrap summaries using the same traits as the point estimates."
    ))
  }
  out
}

.communality_from_bootstrap <- function(boot, level, ci) {
  available <- .communality_bootstrap_levels(boot)
  if (length(available) == 0L) {
    cli::cli_abort(c(
      "No communality bootstrap summaries are available.",
      ">" = "Call {.fun bootstrap_Sigma} with {.code what = \"communality\"}."
    ))
  }
  if (!level %in% available) {
    available_levels <- vapply(
      available,
      .canonical_level_name,
      character(1L),
      USE.NAMES = FALSE
    )
    cli::cli_abort(c(
      "The requested communality level is not present in the bootstrap object.",
      "i" = "Available: {.val {available_levels}}.",
      ">" = "Choose an available level or rerun {.fn bootstrap_Sigma} for the requested level."
    ))
  }

  key <- paste0("communality_", level)
  pe <- boot$point_est[[key]]
  if (is.null(pe)) {
    cli::cli_abort(c(
      "Bootstrap communality point estimates are missing.",
      ">" = "Rerun {.fn bootstrap_Sigma} with {.code what = \"communality\"}."
    ))
  }
  trait_names <- names(pe)
  if (is.null(trait_names)) {
    trait_names <- paste0("trait_", seq_along(pe))
  }
  out <- as.numeric(pe)
  names(out) <- trait_names
  if (!isTRUE(ci)) {
    return(out)
  }

  lower <- .communality_bootstrap_bound(
    boot$ci_lower[[key]],
    trait_names = trait_names,
    field = "ci_lower"
  )
  upper <- .communality_bootstrap_bound(
    boot$ci_upper[[key]],
    trait_names = trait_names,
    field = "ci_upper"
  )
  tbl <- data.frame(
    trait = trait_names,
    tier = .canonical_level_name(level),
    c2 = unname(out),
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

#' Extract ordination scores and loadings from a fitted multivariate model
#'
#' @param fit A fitted multivariate model returned by [gllvmTMB()]. Admitted
#'   `engine = "julia"` bridge fits expose raw unit-tier loadings and scores.
#'   Gaussian bridge fits with `latent(..., lv = ~ x)` also expose retained
#'   `"mean"` and `"innovation"` score components. Within-unit,
#'   structured-tier, and rotated ordinations remain gated for Julia bridge
#'   extractors. A `gllvmTMB_va` (`integration = "va"`) fit exposes
#'   `level = "unit"` loadings and scores only, with generic `trait`/`unit`
#'   row and column names synthesised (a variational fit carries no stored
#'   data or column names); `level = "unit_obs"` returns `NULL` because the
#'   variational route fits no within-unit tier.
#' @param level `"unit"` (between-unit) or `"unit_obs"` (within-unit).
#'   Deprecated aliases `"B"` and `"W"` are still accepted with a warning.
#' @param component Score component to return. `"total"` returns the latent
#'   score entering the linear predictor. `"innovation"` returns the zero-mean
#'   latent innovation. `"mean"` returns the predictor-informed score mean and
#'   is non-zero only for `latent(..., lv = ~ x)` fits. Temporal ordination
#'   supports `"total"` only; other component requests raise an error.
#' @return A list with `scores` (units or within-unit observations in rows,
#'   latent axes in columns), `loadings` (traits in rows, axes in columns), and
#'   `row_id` (the row identifiers of `scores`). The temporal branch also
#'   returns `row_index` (the pair table behind the rows of `scores`) and
#'   `temporal_sign` (the sign convention applied to the axes). A fit whose
#'   only latent term is [spatial_latent()] has no unit scores, so this stops
#'   with an error that points to `extract_Sigma(fit, level = "spatial")`.
#'
#' @examples
#' ## Simulate 6 traits recorded on a few species at each of 80 sites.
#' ## Between sites, the traits vary along two latent axes (the loadings
#' ## in Lambda_B): traits 1-2 load mainly on the first, traits 4-5 on
#' ## the second, and traits 3 and 6 on both. Each trait also has its
#' ## own unique variance (psi_B), and sigma2_eps is the variance of the
#' ## remaining noise in each observation. beta = 0 turns off the
#' ## simulator's environmental effects, which this model does not
#' ## include.
#' set.seed(5)
#' Lambda_B <- cbind(c(0.9, 0.7, 0.5, 0.0, 0.0, 0.3),
#'                   c(0.0, 0.3, 0.5, 0.9, 0.7, -0.4))
#' sim <- simulate_site_trait(
#'   n_sites = 80, n_species = 10, n_traits = 6,
#'   mean_species_per_site = 3,
#'   beta = matrix(0, 6, 2),
#'   Lambda_B = Lambda_B,
#'   psi_B = rep(0.3, 6),
#'   sigma2_eps = 0.3
#' )
#' ## Two latent axes between sites, plus a unique variance for each
#' ## trait (unique = TRUE)
#' fit <- gllvmTMB(
#'   value ~ 0 + trait +
#'     latent(0 + trait | site, d = 2, unique = TRUE),
#'   data  = sim$data,
#'   trait = "trait",
#'   unit  = "site"
#' )
#' ## level = "unit" asks for the between-site ordination
#' ord <- extract_ordination(fit, level = "unit")
#' ## Site scores: each site's predicted position on the two latent
#' ## axes (one row per site, one column per axis)
#' dim(ord$scores)
#' head(ord$scores)
#' ## Trait loadings: how strongly each trait follows each axis. A site
#' ## with a high LV1 score tends to have high values of the traits with
#' ## positive LV1 loadings. Rotating the axes (or flipping the sign of
#' ## one) fits the data equally well; gllvmTMB fixes trait_1's loading
#' ## on LV2 at zero, which settles the rotation but not the signs.
#' ord$loadings
#'
#' @export
extract_ordination <- function(
  fit,
  level = "unit",
  component = c("total", "innovation", "mean")
) {
  level <- .extractor_choice(level, c("unit", "unit_obs", "B", "W"), "level")
  component <- if (missing(component)) "total" else
    .extractor_choice(component, c("total", "innovation", "mean"), "component")
  .extractor_check_fit(fit)
  level <- .normalise_level(level, arg_name = "level")
  if (inherits(fit, "gllvmTMB_julia")) {
    return(.gllvm_julia_extract_ordination(
      fit = fit,
      level = .canonical_level_name(level),
      component = component
    ))
  }
  if (inherits(fit, "gllvmTMB_va")) {
    return(.va_extract_ordination(
      fit = fit,
      level = .canonical_level_name(level),
      component = component
    ))
  }
  .abort_spatial_latent_only_ordination(fit)
  obj <- fit$tmb_obj
  par <- obj$env$last.par.best
  trait_names <- levels(fit$data[[fit$trait_col]])
  if (level == "B") {
    ## A temporal source has its own state axis.  It must be extracted before
    ## consulting the ordinary B-tier flags: temporal states are deliberately
    ## neither `unit` nor `unit_obs` scores.  Only the rank-one latent cell is
    ## an ordination; indep/dep expose their covariance through
    ## `extract_temporal()` rather than presenting an arbitrary factorisation
    ## as fitted LV scores.
    if (isTRUE(fit$temporal$active) && !isTRUE(fit$use$rr_B)) {
      if (!identical(fit$temporal$mode, "latent") || fit$temporal$d < 1L) {
        return(NULL)
      }
      if (!identical(component, "total")) {
        cli::cli_abort(c(
          "Temporal ordination does not support {.code component = {.val {component}}}.",
          "i" = "Only the reconstructed total temporal states are available through this extractor.",
          ">" = "Use {.code component = \"total\"} for temporal ordination."
        ), class = "gllvmTMB_ordination_temporal_component_unsupported")
      }
      ## TMB optimises independent innovations for numerical stability.  The
      ## public scores are the reconstructed persisted states, which carry
      ## the AR1/OU covariance promised by the temporal source contract.
      z_temporal <- as.matrix(fit$report$z_temporal_state)
      Lambda <- as.matrix(fit$report$Lambda_temporal)
      rownames(Lambda) <- trait_names
      colnames(Lambda) <- paste0("LV", seq_len(ncol(Lambda)))
      temporal_sign <- .temporal_report_sign(Lambda)
      Lambda <- Lambda * temporal_sign$multiplier
      scores <- t(z_temporal) * temporal_sign$multiplier
      colnames(scores) <- paste0("LV", seq_len(ncol(scores)))
      row_index <- fit$temporal$pair_table
      rownames(scores) <- row_index$pair_id
      return(list(
        scores = scores,
        loadings = Lambda,
        row_id = row_index$pair_id,
        row_index = row_index,
        temporal_sign = temporal_sign
      ))
    }
    if (!fit$use$rr_B) {
      return(NULL)
    }
    z_B <- .ordination_score_matrix(par, "z_B", fit$d_B, fit$n_sites,
                                    fallback = fit$aghq$z_B_mode)
    Lambda <- fit$report$Lambda_B
    rownames(Lambda) <- trait_names
    colnames(Lambda) <- paste0("LV", seq_len(ncol(Lambda)))
    site_names <- levels(fit$data[[fit$unit_col]])
    innovation <- t(z_B)
    mean_scores <- if (isTRUE(fit$use$lv_B)) {
      fit$report$U_lv_mean_B
    } else {
      matrix(0, nrow = nrow(innovation), ncol = ncol(innovation))
    }
    scores <- switch(
      component,
      total = innovation + mean_scores,
      innovation = innovation,
      mean = mean_scores
    )
    rownames(scores) <- site_names
    colnames(scores) <- paste0("LV", seq_len(ncol(scores)))
    row_index <- site_names
    out <- list(
      scores = scores,
      loadings = Lambda,
      row_id = site_names
    )
    out
  } else {
    if (!fit$use$rr_W) {
      return(NULL)
    }
    z_W <- .ordination_score_matrix(par, "z_W", fit$d_W, fit$n_site_species)
    Lambda <- fit$report$Lambda_W
    rownames(Lambda) <- trait_names
    colnames(Lambda) <- paste0("LV", seq_len(ncol(Lambda)))
    obs_col <- if (!is.null(fit$unit_obs_col)) {
      fit$unit_obs_col
    } else {
      "site_species"
    }
    ss_names <- levels(fit$data[[obs_col]])
    innovation <- t(z_W)
    mean_scores <- matrix(0, nrow = nrow(innovation), ncol = ncol(innovation))
    scores <- switch(
      component,
      total = innovation,
      innovation = innovation,
      mean = mean_scores
    )
    rownames(scores) <- ss_names
    colnames(scores) <- paste0("LV", seq_len(ncol(scores)))
    list(
      scores = scores,
      loadings = Lambda,
      row_id = ss_names
    )
  }
}

## Score uncertainty reads the covariance of the random score block, and an
## AGHQ fit has none (quadrature integrates it out). Point scores still work.
.abort_aghq_score_uncertainty <- function(fit, what, class) {
  if (!isTRUE(fit$aghq$used)) {
    return(invisible(NULL))
  }
  cli::cli_abort(c(
    paste0(what, " is not available on an AGHQ fit."),
    "i" = "Quadrature integrates the unit scores out, so the fit has no joint covariance for them. The point scores from {.fn getLV} and {.fn extract_ordination} are conditional modes.",
    ">" = "Refit with {.code gllvmTMBcontrol(aghq = FALSE)} (or {.code laplace_auto_refit = FALSE}) for score uncertainty."
  ), class = c("gllvmTMB_aghq_inference_unsupported", class))
}

## A `spatial_latent()`-only fit has shared axes, but they are fields on the
## mesh, not a score for each unit. Refuse instead of returning NULL (#1976).
## `spatial_dep()` sets `use$spatial_latent` too and is not an ordination.
.abort_spatial_latent_only_ordination <- function(fit) {
  slope <- isTRUE(fit$use$spde_latent_slope)
  spatial <- slope ||
    (isTRUE(fit$use$spatial_latent) && !isTRUE(fit$use$spatial_dep))
  other_latent <- c("rr_B", "rr_W", "rr_B_slope", "phylo_rr",
                    "phylo_latent_slope", "kernel")
  if (!spatial || isTRUE(fit$temporal$active) ||
      any(vapply(fit$use[other_latent], isTRUE, logical(1L)))) {
    return(invisible(NULL))
  }
  level <- if (slope) "spde_slope" else "spatial"
  report <- if (slope) "Lambda_spde_slope" else "Lambda_spde"
  cli::cli_abort(c(
    "This fit has only {.fn spatial_latent} axes, so it has no unit ordination scores to return.",
    "i" = "The {.fn spatial_latent} axes are spatial fields on the mesh. Unit scores come from an ordinary {.fn latent} term.",
    ">" = "Use {.code extract_Sigma(fit, level = \"{level}\")} for the cross-trait spatial covariance. The spatial loadings are in {.code fit$report${report}}."
  ), class = "gllvmTMB_ordination_spatial_latent_only")
}

## `fallback` is the AGHQ route's stored conditional modes (d x n): that tape
## maps the score block off, so `par` carries none of it.
.ordination_score_matrix <- function(par, block, d, n, fallback = NULL) {
  values <- par[which(names(par) == block)]
  if (!length(values) && is.numeric(fallback) && length(fallback) == d * n) {
    values <- as.numeric(fallback)
  }
  if (!is.numeric(par) || length(values) != d * n) {
    cli::cli_abort(c(
      "The retained {.field {block}} score block does not match the fitted ordination dimensions.",
      "i" = "Expected {d * n} entries (d = {d}, n = {n}); found {length(values)}.",
      ">" = "Use a fit with its complete retained TMB parameter vector, or refit in this session."
    ), class = "gllvmTMB_ordination_score_block_mismatch")
  }
  matrix(values, nrow = d, ncol = n)
}

#' Predictor effects on latent-score means
#'
#' For a predictor-informed ordinary latent fit, `latent(..., lv = ~ x)` uses
#' the unit-level score model
#' \deqn{\mathbf u_s = \mathbf z_s + \mathbf X_s \boldsymbol\alpha,}
#' where the innovation \eqn{\mathbf z_s} keeps the usual standard-normal prior.
#' `extract_lv_effects()` reports either the raw axis-scale
#' \eqn{\boldsymbol\alpha} coefficients or the induced trait-scale contribution
#' \eqn{\mathbf B_{\mathrm{lv}} = \boldsymbol\Lambda \boldsymbol\alpha^\top}.
#' Factor predictor names follow the fitted model-matrix contrasts. With
#' default treatment contrasts, each coefficient compares its level with
#' the reference level; trait effects report that same contrast on the link
#' scale. Use [stats::relevel()] before fitting to choose the reference.
#'
#' The axis-scale table is the default because it matches the usual constrained
#' latent-variable / ordination coefficient. It is conditional on the fitted
#' loading constraint and axis orientation: like the loadings themselves
#' (`extract_loadings()`), \eqn{\boldsymbol\alpha} is identified only up to
#' the same orthogonal (or oblique) rotation, so raw axis-scale coefficients
#' from two fits -- even of the same model on the same data -- need not sit
#' on a common axis and are not directly comparable without alignment. This
#' is intrinsic to latent-variable identifiability, not a defect. For
#' **cross-fit comparison**, prefer `type = "trait_effect"`, the
#' rotation-invariant induced slope surface on the trait linear-predictor
#' scale, described next.
#'
#' If the axis-scale representation is specifically required and cross-fit
#' alignment matters, apply the same rotation used for the loadings: the
#' mean latent score is \eqn{\mathbf X_s \boldsymbol\alpha}, so it rotates
#' exactly as the scores in [rotate_loadings()] do -- \eqn{\boldsymbol\alpha
#' \mathbf T} for the rotation matrix `T` returned by
#' `rotate_loadings(fit, level, method)$T` (verified to reconstruct the
#' rotated mean score to machine precision). There is no separate exported
#' helper that performs this composition; it must be assembled from
#' `rotate_loadings()`'s `T` and the `estimate` column here.
#'
#' Loading-ridge fits with verified penalised curvature report local approximate
#' posterior SDs in `std.error` and normal-approximation credible bounds in
#' `lower` and `upper`, conditional on the loading prior scale, fitted model,
#' and axis parameterisation. These are not calibrated sampling standard
#' errors or confidence intervals. Trait-effect SDs include loading-coefficient
#' covariance through TMB's delta method. Older stored ridge fits without
#' matched curvature provenance retain point estimates but withhold uncertainty
#' (`loading_ridge_point_only_no_lv_se`); refit to obtain corrected SDs.
#'
#' For unpenalised native TMB fits, `std.error` is populated from a positive-definite
#' `sdreport()` when available. Axis-effect SEs come from the fixed-parameter
#' block for `alpha_lv_B`; trait-effect SEs come from TMB's delta-method
#' `ADREPORT(B_lv_unit)` output. `lower` and `upper` are Wald intervals using
#' `conf.level`. Broad repeated-sampling coverage has not been established, so
#' finite bounds remain experimental rather than nominally calibrated. For Gaussian,
#' Poisson, NB2, Gamma, Beta, and binomial logit/probit/cloglog
#' `engine = "julia"` bridge fits, `ci_method = "none"` exposes point estimates
#' only (`std.error`, `lower`, and `upper` are `NA`). When the bridge supplies a
#' retained delta-method uncertainty data, `extract_lv_effects()` surfaces
#' finite `std.error`, `lower`, and `upper`. Those Julia bridge values are not
#' coverage-calibrated intervals.
#'
#' @param fit A fit returned by [gllvmTMB()].
#' @param level Currently `"unit"` only. Legacy alias `"B"` is accepted.
#' @param type `"axis_effect"` returns raw \eqn{\boldsymbol\alpha}
#'   coefficients on the latent-axis scale. `"trait_effect"` returns
#'   \eqn{\mathbf B_{\mathrm{lv}}} on the trait linear-predictor scale.
#' @param conf.level Confidence level for the interval (Wald, or the
#'   confidence level passed to the profile / bootstrap CI).
#' @param method Interval method. `"wald"` is the only current public route.
#'   The nonlinear profile and predictor-effect bootstrap prototypes are
#'   withheld until constrained-fit diagnostics, failed-refit accounting, and
#'   repeated-sampling coverage evidence are available.
#' @param ... Reserved for future interval routes; currently unused.
#'
#' @return A data frame. For `type = "axis_effect"`, columns are `level`,
#'   `axis`, `predictor`, `estimate`, `std.error`, `lower`, `upper`,
#'   `rotation_status` and `uncertainty_status`. For
#'   `type = "trait_effect"`, columns are `level`, `trait`, `predictor`,
#'   `estimate`, `std.error`, `lower`, `upper`, and `uncertainty_status`.
#'   The `uncertainty_status` field states why standard errors are unavailable
#'   (for example, skipped `sdreport()`, a non-positive-definite Hessian, or
#'   non-finite standard errors) or labels finite Wald bounds as not yet
#'   coverage-calibrated.
#'
#' @seealso [extract_ordination()]
#'
#' @export
extract_lv_effects <- function(
  fit,
  level = "unit",
  type = c("axis_effect", "trait_effect"),
  conf.level = 0.95,
  method = c("wald", "profile", "bootstrap"),
  ...
) {
  type <- if (missing(type)) "axis_effect" else
    .extractor_choice(type, c("axis_effect", "trait_effect"), "type")
  method <- if (missing(method)) "wald" else
    .extractor_choice(method, c("wald", "profile", "bootstrap"), "method")
  conf.level <- .lv_effects_conf_level(conf.level)
  level <- .extractor_choice(level, c("unit", "unit_obs", "B", "W"), "level")
  level <- .normalise_level(level, arg_name = "level")

  if (inherits(fit, "gllvmTMB_julia")) {
    return(.gllvm_julia_extract_lv_effects(
      fit = fit,
      level = .canonical_level_name(level),
      type = type,
      conf.level = conf.level
    ))
  }
  if (!inherits(fit, "gllvmTMB_multi")) {
    .gllvmTMB_abort_not_multi_fit(fit)
  }
  .gllvmTMB_mspl_assert_inference(fit, "extract_lv_effects")
  .gllvmTMB_require_unweighted_inference(fit, "extract_lv_effects")
  if (!identical(level, "B")) {
    cli::cli_abort(c(
      "{.fn extract_lv_effects} currently supports only {.code level = \"unit\"}.",
      "i" = "Within-unit, cluster, phylogenetic, spatial, and kernel score predictors remain planned rows.",
      ">" = "Request {.code level = \"unit\"} for a supported predictor-informed fit."
    ))
  }
  if (!isTRUE(fit$use$lv_B)) {
    cli::cli_abort(c(
      "{.fn extract_lv_effects} requires a predictor-informed latent fit.",
      ">" = "Fit an admitted ordinary unit-tier model with {.code latent(..., lv = ~ x)}."
    ))
  }
  if (!identical(method, "wald")) {
    cli::cli_abort(c(
      "{.code method = {.val {method}}} is not currently available for predictor-informed latent effects.",
      "i" = "The profile and bootstrap prototypes have been withdrawn from the public release because their constrained-fit and failed-refit diagnostics are incomplete.",
      ">" = "Use {.code method = \"wald\"} only as an experimental delta-method summary, and do not treat it as coverage-calibrated."
    ), class = "gllvmTMB_lv_interval_withdrawn")
  }

  trait_names <- levels(fit$data[[fit$trait_col]])
  predictor_names <- fit$lv$X_lv_B_names %||% colnames(fit$lv$X_lv_B)
  if (is.null(predictor_names) || length(predictor_names) == 0L) {
    predictor_names <- paste0("x", seq_len(ncol(fit$lv$X_lv_B)))
  }
  if (identical(type, "trait_effect")) {
    B_lv <- .extractor_matrix(fit$report$B_lv_unit)
    if (is.null(B_lv)) {
      cli::cli_abort(c(
        "The fit does not contain the reported {.field B_lv_unit} matrix.",
        ">" = "Refit the predictor-informed model to regenerate the trait-effect report."
      ))
    }
    if (
      !is.numeric(B_lv) ||
        !identical(dim(B_lv), c(length(trait_names), length(predictor_names)))
    ) {
      cli::cli_abort(c(
        "The reported {.field B_lv_unit} dimensions do not match traits and {.arg lv} predictors.",
        ">" = "Use the original fit with its numeric trait-effect matrix and predictor metadata intact."
      ))
    }
    out <- expand.grid(
      trait = trait_names,
      predictor = predictor_names,
      KEEP.OUT.ATTRS = FALSE,
      stringsAsFactors = FALSE
    )
    se_info <- .lv_trait_effect_se(fit, length(B_lv))
    interval <- .lv_effects_wald_interval(
      estimate = as.numeric(B_lv),
      std.error = se_info$std.error,
      conf.level = conf.level
    )
    data.frame(
      level = "unit",
      trait = out$trait,
      predictor = out$predictor,
      estimate = as.numeric(B_lv),
      std.error = se_info$std.error,
      lower = interval$lower,
      upper = interval$upper,
      uncertainty_status = se_info$status,
      stringsAsFactors = FALSE
    )
  } else {
    alpha_lv <- .extractor_matrix(fit$report$alpha_lv_B)
    if (is.null(alpha_lv)) {
      cli::cli_abort(c(
        "The fit does not contain the reported {.field alpha_lv_B} matrix.",
        ">" = "Refit the predictor-informed model to regenerate the axis-effect report."
      ))
    }
    if (!is.matrix(alpha_lv) || !is.numeric(alpha_lv) ||
        nrow(alpha_lv) != length(predictor_names) || ncol(alpha_lv) < 1L) {
      cli::cli_abort(c(
        "The reported {.field alpha_lv_B} dimensions do not match {.arg lv} predictors and latent axes.",
        ">" = "Use the original fit with its numeric axis-effect matrix and predictor metadata intact."
      ))
    }
    axes <- paste0("LV", seq_len(ncol(alpha_lv)))
    out <- expand.grid(
      predictor = predictor_names,
      axis = axes,
      KEEP.OUT.ATTRS = FALSE,
      stringsAsFactors = FALSE
    )
    se_info <- .lv_axis_effect_se(fit, length(alpha_lv))
    interval <- .lv_effects_wald_interval(
      estimate = as.numeric(alpha_lv),
      std.error = se_info$std.error,
      conf.level = conf.level
    )
    data.frame(
      level = "unit",
      axis = out$axis,
      predictor = out$predictor,
      estimate = as.numeric(alpha_lv),
      std.error = se_info$std.error,
      lower = interval$lower,
      upper = interval$upper,
      rotation_status = "axis_scale_rotation_dependent",
      uncertainty_status = se_info$status,
      stringsAsFactors = FALSE
    )
  }
}

.lv_trait_effect_se <- function(fit, n_effects) {
  .lv_sdreport_effect_se(
    fit = fit,
    n_effects = n_effects,
    row_name = "B_lv_unit",
    component = "report"
  )
}

.lv_axis_effect_se <- function(fit, n_effects) {
  .lv_sdreport_effect_se(
    fit = fit,
    n_effects = n_effects,
    row_name = "alpha_lv_B",
    component = "fixed"
  )
}

.lv_loading_ridge_curvature_matches <- function(fit) {
  curvature <- attr(fit$sd_report, "loading_ridge_curvature")
  is.list(curvature) &&
    identical(curvature$objective, "likelihood_plus_gaussian_loading_prior") &&
    identical(curvature$interpretation, "local_approximate_posterior_curvature_at_map") &&
    identical(curvature$ridge_tau, fit$aghq$ridge_tau) &&
    identical(curvature$parameter_names, names(fit$opt$par)) &&
    identical(curvature$parameter_vector, fit$opt$par)
}

.lv_sdreport_effect_se <- function(fit, n_effects, row_name, component) {
  empty <- function(status) {
    list(std.error = rep(NA_real_, n_effects), status = status)
  }

  ridge <- isTRUE(fit$aghq$penalised)
  if (ridge && !.lv_loading_ridge_curvature_matches(fit)) {
    return(empty("loading_ridge_point_only_no_lv_se"))
  }

  if (is.null(fit$sd_report)) {
    sdreport_error <- fit$sdreport_error %||% ""
    status <- if (grepl("skipped", sdreport_error, ignore.case = TRUE)) {
      "sdreport_skipped_no_lv_se"
    } else if (isTRUE(nzchar(sdreport_error))) {
      "sdreport_error_no_lv_se"
    } else {
      "sdreport_skipped_no_lv_se"
    }
    return(empty(status))
  }
  if (!isTRUE(fit$sd_report$pdHess)) {
    return(empty(if (ridge) "loading_ridge_non_pd_posterior_hessian_no_lv_se" else
      "sdreport_non_pd_hessian_no_lv_se"))
  }

  table <- tryCatch(
    summary(fit$sd_report, component),
    error = function(e) NULL
  )
  if (is.null(table) || !("Std. Error" %in% colnames(table))) {
    return(empty("sdreport_missing_lv_se"))
  }

  rows <- which(rownames(table) == row_name)
  if (length(rows) != n_effects) {
    return(empty("sdreport_mismatched_lv_se"))
  }

  se <- as.numeric(table[rows, "Std. Error"])
  if (anyNA(se) || any(!is.finite(se))) {
    return(empty("sdreport_nonfinite_lv_se"))
  }

  list(
    std.error = se,
    status = if (ridge) "loading_ridge_posterior_sd_no_sampling_ci_validation" else
      "wald_sdreport_no_ci_validation"
  )
}

.lv_effects_conf_level <- function(conf.level) {
  if (
    !is.numeric(conf.level) ||
      length(conf.level) != 1L ||
      is.na(conf.level) ||
      conf.level <= 0 ||
      conf.level >= 1
  ) {
    cli::cli_abort(c(
      "{.arg conf.level} must be a single number between 0 and 1.",
      ">" = "Pass a confidence level such as {.code conf.level = 0.95}."
    ))
  }
  as.numeric(conf.level)
}

.lv_effects_wald_interval <- function(estimate, std.error, conf.level) {
  lower <- rep(NA_real_, length(estimate))
  upper <- rep(NA_real_, length(estimate))
  finite <- is.finite(estimate) & is.finite(std.error)
  if (any(finite)) {
    z <- stats::qnorm((1 + conf.level) / 2)
    lower[finite] <- estimate[finite] - z * std.error[finite]
    upper[finite] <- estimate[finite] + z * std.error[finite]
  }
  list(lower = lower, upper = upper)
}
