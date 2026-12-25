## Phase 1b validation milestone 2026-05-15 (item 2 of 3):
## gllvmTMB_check_consistency(fit, n_sim) -- thin wrapper around
## TMB::checkConsistency() that simulates from the fitted model
## and tests whether the approximate marginal score is centred. A
## non-centred score is a sign that the Laplace approximation is
## unreliable for that fit (the random-effects posterior is far
## from Gaussian, or the data don't constrain the random effects
## well).
##
## TMB report recommendation 2026-05-15:
##   "`TMB::checkConsistency(fit$tmb_obj, n = 100)` -- simulates
##    from the fitted model and checks whether the approximate
##    marginal score is centred. A non-centred score is a sign
##    that the Laplace approximation is unreliable for that fit.
##    Use it during development; it's slower than sanity_multi()
##    but gives a complementary signal."
##
## Companion to:
##   - sanity_multi()        -- structural / convergence checks
##   - gllvmTMB_diagnose()   -- holistic fit health summary
##   - check_auto_residual() -- mixed-family / ordinal-probit
##                              safeguard
##   - check_identifiability()-- Procrustes-based loadings check
##   - confint_inspect()     -- visual profile-curve verification

#' Run an advanced Laplace-consistency check
#'
#' `gllvmTMB_check_consistency()` is an advanced validation helper for
#' the Laplace approximation, not a first-use diagnostic. Start with
#' [check_gllvmTMB()] or [gllvmTMB_diagnose()]. Use this function when
#' a fit looks numerically acceptable but you need a direct check of
#' whether the approximate marginal score is centred.
#'
#' It simulates `n_sim` datasets from the fitted model under the joint
#' parameter vector at the MLE, then tests whether the approximate
#' marginal score function is centred at zero across the simulations.
#' This needs the TMB template to simulate new responses (a `SIMULATE`
#' block). The `gllvmTMB` template does not have one yet (#1582), so
#' every "simulated" dataset would be the observed data and every score
#' vector identical. The function detects this and stops with a
#' "simulation not available" error rather than report a verdict it
#' cannot compute. A
#' non-centred score is a sign that the Laplace approximation is
#' **unreliable** for this fit -- typically because the random-effects
#' posterior is far from Gaussian (saturated binomial / Beta, sparse
#' counts, weakly identified random effects) or the data don't constrain
#' the random effects well.
#'
#' Scope: local Laplace-consistency diagnostics for a fitted
#' model. This is a diagnostic signal rather than a substitute for
#' bootstrap, profile, or external Bayesian calibration. Broader
#' calibration evidence is not yet available.
#'
#' This is a complementary signal to [sanity_multi()] (which checks
#' Hessian definiteness, gradient magnitude, convergence flags) and
#' to a target-explicit known-DGP study of rank-selection behaviour. Slower
#' than the first-line checks -- `n_sim` likelihood evaluations -- but the only diagnostic
#' that targets the **Laplace approximation itself** rather than
#' the optimisation outcome or the parameter identification.
#'
#' A large marginal-score p-value is an absence of evidence against
#' centring in this finite simulation; it is not a certificate that the
#' Laplace approximation is accurate. If the result is small
#' (`p_value <= 0.05`) or the flagged-parameter list is large, consider:
#'
#' * Refitting with a richer random-effects structure (so the
#'   conditional posterior is more Gaussian).
#' * Switching to a parametric bootstrap CI (which does not
#'   depend on the Laplace approximation being a good fit).
#' * Validating against `tmbstan::tmbstan(fit$tmb_obj)` (the
#'   audit's recommended Bayesian-comparison path).
#'
#' @param fit A fit returned by [gllvmTMB()].
#' @param n_sim Integer number of simulate-evaluate replicates.
#'   Default `100L`. Must be larger than the number of fixed parameters
#'   of the fit (`length(fit$tmb_obj$par)`): the covariance of the
#'   score vector from `n_sim` replicates has rank at most `n_sim - 1`,
#'   so a smaller `n_sim` cannot be inverted. The function stops with an
#'   error naming the parameter count otherwise. `n_sim` is checked only
#'   when the template can simulate, so at present every fit gives the
#'   "simulation not available" error first. Cost is roughly
#'   `n_sim` joint likelihood evaluations; budget 5-30 seconds on a
#'   Tier-1 fixture and proportionally longer for larger fits.
#' @param seed Optional non-negative integer seed for the simulation RNG.
#'   NULL (default) draws a random seed.
#' @param estimate Logical. When `TRUE`, also refits the model on
#'   each simulated dataset (passed to `TMB::checkConsistency()`). The
#'   refits are kept in `$raw`; TMB's deviance test of them is
#'   `summary(cc$raw)$estimate$deviance.p.value`. The wrapper does not
#'   report it separately. Default `FALSE` (much faster).
#'
#' @return An object of class `gllvmTMB_check_consistency` with
#'   components:
#'   \describe{
#'     \item{`$marginal_p_value`}{Joint chi-squared p-value across
#'       all marginal-score components. `NA` if TMB's information
#'       matrix could not be inverted (often the case on tiny
#'       fixtures).}
#'     \item{`$marginal_bias`}{Named numeric vector: estimated bias of
#'       each parameter, from TMB's
#'       `-solve(var(score)) %*% mean(score)`. It is in each
#'       parameter's own units, not a z-score, so the fixed
#'       `|bias| > 0.5` flag threshold is a heuristic that depends on
#'       the parameter's scale.}
#'     \item{`$joint_p_value`}{p-value of TMB's joint-score test. This
#'       test checks that the simulation itself is correct; it uses the
#'       joint gradient and so needs simulated random effects as well as
#'       simulated data. `NA` when the template does not simulate the
#'       random effects. It does not depend on `estimate`.}
#'     \item{`$flagged_parameters`}{Character names of parameters
#'       whose marginal bias exceeds `|bias| > 0.5` (a heuristic;
#'       finite-`n_sim` noise can produce small spurious biases,
#'       but |0.5| is generally beyond noise for `n_sim = 100`).}
#'     \item{`$n_sim`}{The `n_sim` actually run.}
#'     \item{`$threshold`}{The marginal-bias threshold used.}
#'     \item{`$diagnostics`}{Character vector of one or more of:
#'       `"no_centring_warning"` (the finite simulation did not detect
#'       non-centring; this is not an accuracy certificate),
#'       `"marginal_score_non_centred"`,
#'       `"joint_score_non_centred"`,
#'       `"information_matrix_singular"` (TMB couldn't invert it;
#'       interpret with caution), `"marginal_p_value_unavailable"`
#'       (TMB returned NA without a captured warning; any other error
#'       from TMB's `summary()` is listed in `$warnings`).}
#'     \item{`$raw`}{The full `TMB::checkConsistency()` return value
#'       in case the user wants the per-replicate gradient matrix.}
#'     \item{`$call`}{`match.call()` of the invocation.}
#'   }
#'
#' @seealso [sanity_multi()] (structural / convergence checks),
#'   [check_auto_residual()] (mixed-family safeguard),
#'   [gllvmTMB_diagnose()] (holistic fit summary),
#'   [TMB::checkConsistency()] (the underlying TMB call).
#'
#' @examples
#' set.seed(1)
#' # Counts of four species at 100 sites, driven by one shared latent axis.
#' # The check matters most for non-Gaussian responses like these, where
#' # the Laplace approximation is not exact.
#' n_sites <- 100
#' z <- rnorm(n_sites)
#' loadings <- c(0.8, 0.6, 0.5, 0.3)
#' dat <- expand.grid(site = factor(seq_len(n_sites)),
#'                    trait = factor(paste0("sp", 1:4)))
#' mu <- exp(z[as.integer(dat$site)] * loadings[as.integer(dat$trait)])
#' dat$count <- rpois(nrow(dat), mu)
#' fit <- gllvmTMB(
#'   count ~ 0 + trait + latent(0 + trait | site, d = 1, unique = FALSE),
#'   data = dat, family = poisson(), trait = "trait", unit = "site"
#' )
#'
#' # The template cannot yet simulate new responses (#1582), so the check
#' # stops with a "simulation not available" error, whatever n_sim is.
#' # Once simulation is available, `cc$diagnostics` gives the overall
#' # verdict and `cc$flagged_parameters` the parameters whose estimated
#' # bias exceeds the threshold.
#' tryCatch(
#'   gllvmTMB_check_consistency(fit, n_sim = 50, seed = 1),
#'   error = function(e) cat(conditionMessage(e), "\n")
#' )
#'
#' @export
gllvmTMB_check_consistency <- function(
  fit,
  n_sim = 100L,
  seed = NULL,
  estimate = FALSE
) {
  if (missing(fit)) {
    .gllvmTMB_cc_invalid("A fitted gllvmTMB model is required.")
  }
  if (!inherits(fit, "gllvmTMB_multi")) {
    .gllvmTMB_abort_not_multi_fit(fit)
  }
  if (!.gllvmTMB_cc_record(fit)) {
    .gllvmTMB_cc_invalid("The fitted model has invalid storage.")
  }
  .gllvmTMB_mspl_assert_inference(fit, "gllvmTMB_check_consistency")
  if (!is.null(seed) && !.gllvmTMB_cc_count(seed, 0L)) {
    cli::cli_abort(c(
      "{.arg seed} must be NULL or a single finite non-negative integer.",
      ">" = "Pass {.code seed = NULL} or an integer seed such as {.code seed = 1L}."
    ))
  }
  if (!is.logical(estimate) || length(estimate) != 1L ||
      !is.null(dim(estimate)) || is.na(estimate)) {
    cli::cli_abort(c(
      "{.arg estimate} must be a single non-missing logical value.",
      ">" = "Pass {.code estimate = FALSE} for a score-only check or {.code estimate = TRUE} to refit."
    ))
  }
  .gllvmTMB_local_seed(seed)

  ## A template without a SIMULATE block returns the observed data from
  ## simulate(), so every replicate would re-score the same y (#1582).
  ## Checked before n_sim: no n_sim value can help such a fit.
  if (!.gllvmTMB_cc_simulation_available(fit)) {
    .gllvmTMB_cc_abort_no_simulation()
  }

  ## The simulation probe is the availability gate. Validate n_sim before
  ## requiring backend storage: callers can supply an available simulation
  ## adapter without a complete TMB object. Use any available parameter
  ## count for the hint, but never pass an invalid object to the backend.
  obj <- fit[["tmb_obj"]]
  par <- if (.gllvmTMB_cc_record(obj)) obj[["par"]] else NULL
  n_par <- length(par)
  if (!.gllvmTMB_cc_count(n_sim, 2L)) {
    ## Validate before coercion: as.integer() silently truncates fractions.
    n_hint <- max(100, n_par + 1)
    cli::cli_abort(c(
      "{.arg n_sim} must be an integer >= 2.",
      ">" = "Pass an integer replicate count larger than the number of fixed parameters in this fit ({n_par}), for example {.code n_sim = {n_hint}L}."
    ))
  }
  if (!.gllvmTMB_cc_record(obj)) {
    .gllvmTMB_cc_abort_no_simulation()
  }
  if (!.gllvmTMB_cc_numeric(par) || !is.null(dim(par)) ||
      !length(par) || !all(is.finite(par))) {
    .gllvmTMB_cc_invalid("The TMB fixed parameter vector must be non-empty, numeric and finite.")
  }
  ## The score covariance from n_sim replicates has rank at most
  ## n_sim - 1, so it can only be inverted when n_sim exceeds the number of
  ## fixed parameters (TMB's own check, `nsim < npar`, is one short).
  n_sim <- as.integer(n_sim)
  if (n_sim <= n_par) {
    cli::cli_abort(
      c(
        "{.arg n_sim} = {n_sim} is too small for this fit, which has {n_par} fixed parameters.",
        ">" = "Use {.arg n_sim} of at least {n_par + 1}; more replicates give a steadier test."
      ),
      class = "gllvmTMB_check_consistency_n_sim_too_small"
    )
  }

  ## TMB::checkConsistency emits a `Failed to invert information
  ## matrix` warning on tiny fixtures (small n, weakly identified
  ## random effects). The warning is often fired during summary()
  ## rather than during the call itself; capture both.
  raw <- NULL
  smry <- NULL
  cap <- character(0)
  withCallingHandlers(
    {
      raw <- .gllvmTMB_cc_raw(obj, n_sim, isTRUE(estimate))
      ## Reject corrupt gradients before summary() can recycle them or
      ## turn a failed numerical evaluation into a centring verdict.
      .gllvmTMB_cc_validate_scores(raw)
      ## A summary() error is reported in $warnings, not hidden: it is not
      ## necessarily a singular matrix.
      smry <- tryCatch(
        .gllvmTMB_cc_summary(raw),
        error = function(e) {
          cap <<- c(cap, paste0("summary() failed: ", conditionMessage(e)))
          NULL
        }
      )
    },
    warning = function(w) {
      cap <<- c(cap, conditionMessage(w))
      invokeRestart("muffleWarning")
    }
  )

  ## TMB may omit p-values or bias when the information matrix is
  ## singular. Distinguish unavailable values from invalid numeric output.
  marginal <- .gllvmTMB_cc_section(smry, "marginal")
  joint <- .gllvmTMB_cc_section(smry, "joint")
  marginal_p <- .gllvmTMB_cc_p_value(marginal[["p.value"]], "marginal")
  joint_p <- .gllvmTMB_cc_p_value(joint[["p.value"]], "joint")
  marginal_b <- marginal[["bias"]]
  if (is.null(marginal_b) || !length(marginal_b)) {
    marginal_b <- numeric(0L)
  } else {
    ## Some TMB versions return a one-column matrix from solve().
    if (is.matrix(marginal_b) && ncol(marginal_b) == 1L) {
      marginal_b <- stats::setNames(as.vector(marginal_b), rownames(marginal_b))
    }
    if (is.logical(marginal_b) && all(is.na(marginal_b))) {
      marginal_b <- stats::setNames(rep(NA_real_, length(marginal_b)), names(marginal_b))
    }
    if (!.gllvmTMB_cc_numeric(marginal_b) || !is.null(dim(marginal_b)) ||
        any(is.infinite(marginal_b)) || any(is.nan(marginal_b))) {
      .gllvmTMB_cc_invalid("The marginal score bias contains invalid or non-finite values.")
    }
    if (anyNA(marginal_b) && !is.na(marginal_p) &&
        !any(grepl("invert information matrix", cap))) {
      .gllvmTMB_cc_invalid("The marginal score bias contains missing values despite an available p-value.")
    }
  }

  threshold <- 0.5
  flagged <- character(0L)
  hits <- which(is.finite(marginal_b) & abs(marginal_b) > threshold)
  if (length(hits)) {
    labels <- names(marginal_b)
    if (is.null(labels)) labels <- rep.int("", length(marginal_b))
    unnamed <- is.na(labels) | !nzchar(labels)
    if (length(par) == length(labels) && !is.null(names(par))) {
      labels[unnamed] <- names(par)[unnamed]
    }
    unnamed <- is.na(labels) | !nzchar(labels)
    labels[unnamed] <- paste0("parameter[", which(unnamed), "]")
    flagged <- unname(labels[hits])
  }

  flags <- character(0L)
  if (any(grepl("invert information matrix", cap))) {
    flags <- c(flags, "information_matrix_singular")
  }
  if (!is.na(marginal_p) && marginal_p <= 0.05) {
    flags <- c(flags, "marginal_score_non_centred")
  }
  if (!is.na(joint_p) && joint_p <= 0.05) {
    flags <- c(flags, "joint_score_non_centred")
  }
  if (length(flagged) > 0L && !"marginal_score_non_centred" %in% flags) {
    flags <- c(flags, "marginal_score_non_centred")
  }
  ## When the marginal p-value is NA AND no other flag fires, the test
  ## is inconclusive, rather than evidence of score centring.
  if (is.na(marginal_p) && length(flags) == 0L) {
    flags <- "marginal_p_value_unavailable"
  }
  if (length(flags) == 0L) {
    flags <- "no_centring_warning"
  }

  out <- list(
    marginal_p_value = marginal_p,
    marginal_bias = marginal_b,
    joint_p_value = joint_p,
    flagged_parameters = flagged,
    n_sim = n_sim,
    threshold = threshold,
    diagnostics = flags,
    raw = raw,
    warnings = cap,
    call = match.call()
  )
  class(out) <- "gllvmTMB_check_consistency"
  out
}

.gllvmTMB_cc_record <- function(x) {
  is.environment(x) || (is.list(x) && !is.data.frame(x) && is.null(dim(x)))
}

.gllvmTMB_cc_numeric <- function(x) {
  (is.integer(x) || is.double(x)) && !is.object(x)
}

.gllvmTMB_cc_count <- function(x, minimum) {
  .gllvmTMB_cc_numeric(x) && is.null(dim(x)) && length(x) == 1L &&
    is.finite(x) && x >= minimum && x <= .Machine$integer.max &&
    x == trunc(x)
}

.gllvmTMB_cc_invalid <- function(reason) {
  cli::cli_abort(
    c(
      "Cannot run the consistency check: {reason}",
      ">" = "Inspect the fitted TMB object and its numerical diagnostics with {.fn gllvmTMB_diagnose}, then refit before retrying."
    ),
    class = "gllvmTMB_check_consistency_invalid_state"
  )
}

## The TMB::checkConsistency() call, isolated so tests can supply synthetic
## replicates (the template has no SIMULATE block, #1582).
.gllvmTMB_cc_raw <- function(obj, n, estimate) {
  TMB::checkConsistency(obj, n = n, estimate = estimate)
}

.gllvmTMB_cc_summary <- function(raw) {
  summary(raw)
}

.gllvmTMB_cc_validate_scores <- function(raw) {
  if (!is.list(raw) || is.data.frame(raw) || !is.null(dim(raw)) ||
      !length(raw)) {
    .gllvmTMB_cc_invalid("TMB returned no usable score replicates.")
  }
  gradients <- lapply(raw, function(r) {
    if (!.gllvmTMB_cc_record(r)) {
      .gllvmTMB_cc_invalid("TMB returned a malformed score replicate.")
    }
    r[["gradient"]]
  })
  ## Some summary-only adapters do not expose per-replicate gradients.
  ## Retain their summary path, but never accept a partially missing set.
  if (all(vapply(gradients, is.null, logical(1L)))) {
    return(invisible(NULL))
  }
  sizes <- lengths(gradients)
  if (any(sizes == 0L) || length(unique(sizes)) != 1L) {
    .gllvmTMB_cc_invalid("The score gradients are missing or have inconsistent lengths.")
  }
  valid <- vapply(gradients, function(g) {
    .gllvmTMB_cc_numeric(g) && (is.null(dim(g)) ||
      (is.matrix(g) && (nrow(g) == 1L || ncol(g) == 1L))) &&
      all(is.finite(g))
  }, logical(1L))
  if (!all(valid)) {
    .gllvmTMB_cc_invalid("The score gradients must be numeric and finite.")
  }
  ## Compare directly rather than computing SD: finite, very large scores
  ## can overflow a variance calculation, and tiny differences can underflow.
  if (length(gradients) > 1L) {
    first <- as.vector(gradients[[1L]])
    same <- vapply(gradients[-1L], function(g) {
      all(as.vector(g) == first)
    }, logical(1L))
    if (all(same)) {
      .gllvmTMB_cc_abort_no_simulation()
    }
  }
  invisible(NULL)
}

.gllvmTMB_cc_section <- function(smry, name) {
  if (is.null(smry)) return(list())
  if (!.gllvmTMB_cc_record(smry)) {
    .gllvmTMB_cc_invalid("TMB returned a malformed consistency summary.")
  }
  section <- smry[[name]]
  if (is.null(section)) return(list())
  if (!.gllvmTMB_cc_record(section)) {
    .gllvmTMB_cc_invalid(paste0("TMB returned a malformed ", name, " score summary."))
  }
  section
}

.gllvmTMB_cc_valid_p <- function(x) {
  is.null(dim(x)) && length(x) == 1L &&
    ((is.logical(x) && is.na(x)) ||
      (.gllvmTMB_cc_numeric(x) && !is.nan(x) &&
        (is.na(x) || (is.finite(x) && x >= 0 && x <= 1))))
}

.gllvmTMB_cc_p_value <- function(x, name) {
  if (is.null(x) || !length(x)) return(NA_real_)
  ## A scalar quadratic form can retain its 1-by-1 matrix dimensions in
  ## a TMB summary. Normalize that representation, not arbitrary arrays.
  if (is.matrix(x) && length(x) == 1L &&
      (.gllvmTMB_cc_numeric(x) || is.logical(x))) {
    x <- as.vector(x)
  }
  if (!.gllvmTMB_cc_valid_p(x)) {
    .gllvmTMB_cc_invalid(paste0(
      "The ", name, " score p-value must be a single probability or NA."
    ))
  }
  if (is.na(x)) NA_real_ else x
}

## TRUE when the fitted template's simulate() returns new responses; FALSE
## when it hands back the observed data (no SIMULATE block) or cannot run.
.gllvmTMB_cc_simulation_available <- function(fit) {
  tryCatch({
    if (!.gllvmTMB_cc_record(fit)) return(FALSE)
    td <- fit[["tmb_data"]]
    obj <- fit[["tmb_obj"]]
    if (!.gllvmTMB_cc_record(td) || !.gllvmTMB_cc_record(obj)) return(FALSE)
    simulate <- obj[["simulate"]]
    observed <- td[["y"]]
    if (!is.function(simulate) || !.gllvmTMB_cc_numeric(observed) ||
        !length(observed) || !all(is.finite(observed))) return(FALSE)
    sim <- simulate(complete = TRUE)
    if (!.gllvmTMB_cc_record(sim)) return(FALSE)
    y <- sim[["y"]]
    if (!.gllvmTMB_cc_numeric(y) || length(y) != length(observed) ||
        !identical(dim(y), dim(observed)) || !all(is.finite(y))) return(FALSE)
    ## Names and integer-versus-double storage are not new observations.
    any(as.vector(y) != as.vector(observed))
  }, error = function(e) FALSE)
}

.gllvmTMB_cc_abort_no_simulation <- function(call = rlang::caller_env()) {
  cli::cli_abort(
    c(
      "The consistency check cannot run: simulation not available for this template.",
      "x" = "{.fn TMB::checkConsistency} needs the template to simulate new responses, but the {.pkg gllvmTMB} template has no {.code SIMULATE} block: every replicate would re-score the observed data and the score covariance is exactly zero.",
      "i" = "This is a limitation of the tool, not a property of your data (#1582).",
      ">" = "Use {.fn gllvmTMB_diagnose} to check convergence and the gradient of this fit instead."
    ),
    class = "gllvmTMB_check_consistency_simulation_unavailable",
    call = call
  )
}

.gllvmTMB_cc_validate_print <- function(x) {
  ## Only fields needed for the main display are required. Older and
  ## summary-only objects may omit the optional marginal-bias section.
  required <- c(
    "n_sim", "marginal_p_value", "joint_p_value", "diagnostics",
    "flagged_parameters", "threshold"
  )
  valid <- inherits(x, "gllvmTMB_check_consistency") && is.list(x) &&
    !is.data.frame(x) && is.null(dim(x)) && !anyDuplicated(names(x)) &&
    all(required %in% names(x))
  if (valid) {
    diagnostics <- x[["diagnostics"]]
    flagged <- x[["flagged_parameters"]]
    threshold <- x[["threshold"]]
    bias <- x[["marginal_bias", exact = TRUE]]
    valid <- .gllvmTMB_cc_count(x[["n_sim"]], 2L) &&
      .gllvmTMB_cc_valid_p(x[["marginal_p_value"]]) &&
      .gllvmTMB_cc_valid_p(x[["joint_p_value"]]) &&
      is.character(diagnostics) && is.null(dim(diagnostics)) &&
      length(diagnostics) > 0L && !anyNA(diagnostics) &&
      all(nzchar(diagnostics)) &&
      is.character(flagged) && is.null(dim(flagged)) &&
      !anyNA(flagged) && all(nzchar(flagged)) &&
      .gllvmTMB_cc_numeric(threshold) && is.null(dim(threshold)) &&
      length(threshold) == 1L && is.finite(threshold) && threshold >= 0 &&
      (is.null(bias) || (.gllvmTMB_cc_numeric(bias) && is.null(dim(bias)) &&
        !any(is.infinite(bias)) && !any(is.nan(bias))))
  }
  if (!valid) {
    cli::cli_abort(
      c(
        "Malformed {.cls gllvmTMB_check_consistency} object: missing or invalid diagnostic fields.",
        ">" = "Print the unmodified result returned by {.fn gllvmTMB_check_consistency}."
      ),
      class = "gllvmTMB_check_consistency_invalid_print"
    )
  }
  invisible(NULL)
}

#' @export
#' @keywords internal
print.gllvmTMB_check_consistency <- function(x, ...) {
  .gllvmTMB_cc_validate_print(x)
  cli::cli_h1("gllvmTMB Laplace-consistency check")
  cli::cli_bullets(c(
    "*" = "n_sim: {x$n_sim}",
    "*" = "Marginal-score p-value: {if (!is.na(x$marginal_p_value)) signif(x$marginal_p_value, 3) else if ('information_matrix_singular' %in% x$diagnostics) 'NA (information matrix singular)' else 'NA (unavailable; see $warnings)'}",
    "*" = "Joint-score p-value:    {if (is.na(x$joint_p_value)) 'NA (needs simulated random effects)' else signif(x$joint_p_value, 3)}"
  ))
  if (identical(x$diagnostics, "no_centring_warning")) {
    cli::cli_alert_info(
      "This finite simulation did not detect score non-centring. It does not certify Laplace accuracy or interval calibration."
    )
  } else {
    cli::cli_alert_warning(
      "Diagnostics: {.val {x$diagnostics}}"
    )
    if (length(x$flagged_parameters) > 0L) {
      cli::cli_text(
        "Parameters with {.field |bias| > {x$threshold}}: {.val {x$flagged_parameters}}"
      )
    }
    if ("information_matrix_singular" %in% x$diagnostics) {
      cli::cli_text(
        "The information matrix could not be inverted. This is common on tiny / weakly-identified fixtures; interpret the marginal p-value with caution and consider increasing {.arg n_sim} or fitting on a richer dataset."
      )
    }
  }
  bias <- x[["marginal_bias", exact = TRUE]]
  if (length(bias) > 0L) {
    cli::cli_h2("Marginal bias per parameter")
    print(round(bias, 4L))
  }
  invisible(x)
}
