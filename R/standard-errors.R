## Lazy standard errors: fit fast with `gllvmTMBcontrol(se = FALSE)`, then
## compute the TMB `sdreport()` afterwards, on demand.
##
## The fit object already carries everything the calculation needs -- the TMB
## ADFun (`fit$tmb_obj`) and the optimiser result (`fit$opt`) -- so this is the
## same single production `sdreport()` call the fit would have made at
## R/fit-multi.R:6087, deferred rather than skipped.
##
## The internal-state replay below mirrors R/fit-multi.R:6058-6078, so the lazy
## call is the fit-time call. What it does and does not buy was MEASURED rather
## than assumed (2026-08-04), because the fit-time comment is easy to over-read:
##
##   * `TMB::sdreport()` reads `env$last.par.best`, not `env$last.par`.
##   * An ordinary extractor call -- `obj$fn()`, `obj$report()` -- moves
##     `last.par` but does NOT move `last.par.best`. So the realistic "another
##     extractor ran first" scenario does not perturb this calculation at all:
##     with the state deliberately moved that way, results are bit-identical
##     with the replay, without the replay, and without `par.fixed`.
##   * Directly overwriting `last.par.best` DOES change the answer (measured:
##     max |SE diff| 0.20), and the replay does NOT recover from it. Nothing in
##     this package writes that field except fit time, which writes the correct
##     value, so this is a pathological case rather than a live failure mode --
##     but the replay must not be described as a guard against it.
##
## The replay is therefore kept as cheap fidelity to the fit-time path, not as
## a correctness guarantee it does not provide.

#' Compute standard errors after fitting
#'
#' [gllvmTMB()] computes a TMB [TMB::sdreport()] at fitting time unless it is
#' told not to (`control = gllvmTMBcontrol(se = FALSE)`). Skipping it is
#' substantially faster, but it used to be a one-way door: the only way to get
#' standard errors afterwards was to fit the model again. `standard_errors()`
#' removes that door by computing the same `sdreport()` on demand from the
#' fitted object.
#'
#' Fits made with non-unit likelihood weights use a weighted objective rather
#' than an ordinary likelihood. `standard_errors()` refuses those fits because
#' the package does not yet provide sandwich-calibrated uncertainty for them;
#' point estimates remain available from the fitted model.
#'
#' @param fit A fitted multivariate model returned by [gllvmTMB()].
#'
#' @return The same fit, with its `sd_report` field populated (and
#'   `sdreport_error` cleared). Standard-error consumers such as
#'   [summary.gllvmTMB_multi()], [getLV()], [getREsd()], and
#'   `confint(method = "wald")` work on the returned object.
#'
#'   R semantics matter here: the fit is **returned**, not modified in place.
#'   Assign the result -- `fit <- standard_errors(fit)` -- or the standard
#'   errors are discarded.
#'
#'   If the fit already has an `sd_report`, it is returned unchanged; the
#'   calculation is not repeated.
#'
#' @section When this helps:
#' The saving is real but bounded: it is worth using when a workflow fits many
#' models and needs standard errors for only some of them (model selection,
#' simulation loops, a grid of candidate structures). For a single fit whose
#' summary you intend to read, the default `se = TRUE` is simpler and costs
#' nothing extra.
#'
#' @section Same-session only:
#' A TMB ADFun object holds external pointers into compiled memory. Those
#' pointers do not survive `saveRDS()` / `readRDS()` or a new R session, so
#' `standard_errors()` can only be called on a fit made in the *current*
#' session. This is a pre-existing property of every function in this package
#' that reuses `fit$tmb_obj` (profiling, bootstrapping, `getLV()`), not a new
#' restriction -- but this function names it with a clear error rather than
#' failing obscurely. If you need standard errors from a saved fit, refit it
#' with `se = TRUE`.
#'
#' @section What these standard errors are:
#' Exactly the ones the fit would have produced at fitting time -- the same
#' TMB `sdreport()` call, on the same converged parameter vector, to the bit.
#' Deferring the calculation does not change it, and does not change any
#' honesty caveat that already applies to Wald standard errors from this
#' package.
#'
#' With finite loading ridge, the calculation includes the Gaussian loading
#' prior precision at the fitted MAP point. These are local approximate
#' posterior standard deviations conditional on the chosen ridge scale,
#' model, and latent-axis orientation, not calibrated sampling standard errors.
#' The same interpretation applies to `fixed_effect_priors` and
#' `kernel_psi_sd_prior`: their prior curvature is included independently of
#' the loading penalty. For these fits use `vcov()` or `sd_report` to inspect
#' local covariance; ordinary interval helpers remain unavailable until their
#' sampling behavior is assessed.
#'
#' @seealso [gllvmTMBcontrol()] for the `se` argument that defers the
#'   calculation; [getREsd()] and [getLV()] for accessors that read the
#'   resulting `sd_report`.
#' @export
#' @examples
#' ## Simulate 40 sites, each visited twice. Four traits share one latent
#' ## site axis, and each trait also has its own site-level variation.
#' ## The repeat visits let the model separate that trait-specific site
#' ## variation from visit-to-visit noise.
#' set.seed(2)
#' n_site <- 40
#' dat <- data.frame(site = factor(rep(seq_len(n_site), each = 2)))
#' z <- rnorm(n_site)                # latent site scores
#' lambda <- c(0.9, 0.7, 0.6, -0.5)  # loadings on that axis
#' for (j in 1:4) {
#'   site_eff <- lambda[j] * z + rnorm(n_site, sd = 0.6)
#'   dat[[paste0("y", j)]] <- site_eff[dat$site] +
#'     rnorm(nrow(dat), sd = 0.5)
#' }
#'
#' ## Fit fast, decide later whether standard errors are needed.
#' fit <- gllvmTMB(
#'   traits(y1, y2, y3, y4) ~ 1 + latent(1 | site, d = 1, unique = TRUE),
#'   data = dat, family = gaussian(), unit = "site",
#'   control = gllvmTMBcontrol(se = FALSE)
#' )
#'
#' ## Assign the result: standard_errors() returns an updated copy of the
#' ## fit rather than changing `fit` in place.
#' fit <- standard_errors(fit)
#' ## The Std.Err column of the fixed effects is now filled in (it was NA
#' ## before standard_errors() ran).
#' summary(fit)
standard_errors <- function(fit) {
  if (missing(fit) || !inherits(fit, "gllvmTMB_multi") || !is.list(fit)) {
    cli::cli_abort(c(
      "{.arg fit} must be a {.cls gllvmTMB_multi} fit (as returned by {.fn gllvmTMB}).",
      ">" = "Pass the fitted model returned by {.fn gllvmTMB}."
    ), class = "gllvmTMB_standard_errors_bad_fit")
  }
  .gllvmTMB_mspl_assert_inference(fit, "standard_errors")

  .gllvmTMB_require_unweighted_inference(fit, "standard_errors()", prior_curvature = TRUE)

  ## Already computed at fitting time (or by an earlier call) -- nothing to do.
  if (!is.null(fit[["sd_report"]])) {
    return(fit)
  }

  obj <- fit[["tmb_obj"]]
  opt <- fit[["opt"]]
  par <- if (is.list(opt)) opt[["par"]] else NULL
  template <- if (is.list(obj)) obj[["par"]] else NULL
  ## Repeated parameter names are normal for TMB vector and matrix blocks.
  ## A zero-length fixed vector is valid only with a matching TMB template.
  if (!is.list(obj) || !is.numeric(par) || !is.null(dim(par)) ||
      any(!is.finite(par)) ||
      (!length(par) && is.null(template)) ||
      (!is.null(template) &&
       (!is.numeric(template) || !is.null(dim(template)) ||
        length(par) != length(template)))) {
    cli::cli_abort(c(
      "{.fn standard_errors} needs the fit's TMB object and optimiser result.",
      "x" = "This fit is missing {.field tmb_obj} or has an invalid or mismatched {.field opt$par} vector.",
      ">" = "Refit with {.code control = gllvmTMBcontrol(se = TRUE)} (the default)."
    ), class = "gllvmTMB_standard_errors_no_tmb_obj")
  }

  ## Re-establish the converged parameter vector before reporting. See the file
  ## header: `obj$env` is mutable and any intervening extractor may have moved
  ## `last.par` away from `opt$par`.
  forced <- tryCatch(
    {
      if (!is.function(obj[["fn"]]) || !is.environment(obj[["env"]])) {
        "The TMB objective or its environment is unavailable."
      } else {
        value <- obj$fn(par)
        last <- obj$env$last.par
        if (!is.numeric(value) || length(value) != 1L ||
            !is.null(dim(value)) || !is.finite(value)) {
          "The TMB objective did not return a finite scalar."
        } else if (!is.numeric(last) || !is.null(dim(last)) ||
                   length(last) < length(par) || any(!is.finite(last))) {
          "The TMB objective did not establish a valid parameter vector."
        } else {
          obj$env$last.par.best <- last
          TRUE
        }
      }
    },
    error = function(e) conditionMessage(e)
  )
  if (!isTRUE(forced)) {
    cli::cli_abort(c(
      "{.fn standard_errors} could not evaluate this fit's TMB object.",
      "x" = "TMB reported: {forced}",
      "i" = "The most common cause is a fit that was saved and reloaded: a TMB
             ADFun holds external pointers that do not survive {.fn saveRDS} or
             a new R session.",
      ">" = "Refit in this session, with {.code control = gllvmTMBcontrol(se = TRUE)}
             if you want standard errors computed up front."
    ), class = "gllvmTMB_standard_errors_dead_tmb_obj")
  }

  sd_rep <- tryCatch(
    .gllvmTMB_sdreport_loading_ridge(obj, par, fit$aghq$ridge_tau,
      exact_hessian = .gllvmTMB_fit_exact_hessian(fit),
      getJointPrecision = FALSE,
      getReportCovariance = !isTRUE(fit$integrated_gaussian_diag_B)),
    error = function(e) {
      cli::cli_abort(c(
        "{.fn standard_errors} failed inside {.fn TMB::sdreport}.",
        "x" = "TMB reported: {conditionMessage(e)}",
        "i" = "This is the same calculation {.fn gllvmTMB} runs at fitting time,
               so the fit itself would have recorded the same failure with
               {.code se = TRUE}.",
        ">" = "Inspect the TMB error and refit in this session before retrying."
      ), class = "gllvmTMB_standard_errors_sdreport_failed")
    }
  )

  fit$sd_report <- sd_rep
  fit$loading_ridge_curvature <- attr(sd_rep, "loading_ridge_curvature")
  fit$sdreport_error <- NULL
  ## #1573: `fit$fit_health` was cached at fit time, without the sdreport.
  ## Rebuild it so check_gllvmTMB() reports the Hessian and SEs the fit now has.
  ## Fields set by the fit pipeline after the build are carried over.
  old_health <- fit$fit_health
  fit$fit_health <- .gllvmTMB_build_fit_health(fit)
  keep <- setdiff(names(old_health), names(fit$fit_health))
  fit$fit_health[keep] <- old_health[keep]
  fit
}

## TRUE when `standard_errors(fit)` would refuse, so no message may send the
## user there (nested AGHQ, weighted objectives, MSPL).
## What to do instead, by cause; "" where no refit gives standard errors.
.gllvmTMB_no_standard_errors_advice <- function(fit) {
  if (isTRUE(fit$aghq$nested_poisson)) {
    " Refit with gllvmTMBcontrol(aghq = FALSE) for Laplace-based standard errors."
  } else if (isTRUE(fit$likelihood_weights$active)) {
    " Refit with unit likelihood weights for ordinary standard errors."
  } else {
    ""
  }
}

.gllvmTMB_standard_errors_refused <- function(fit) {
  inherits(tryCatch({
    .gllvmTMB_mspl_assert_inference(fit, "standard_errors")
    .gllvmTMB_require_unweighted_inference(fit, "standard_errors()",
                                           prior_curvature = TRUE)
    NULL
  }, error = function(e) e), "error")
}
