## Slice B (Arc 0 AGHQ engine): make a fit's downstream surfaces TELL THE
## TRUTH about which integration engine produced it.
##
## `fit$aghq` (set by R/fit-multi.R, Stage 1a onward) is
##   list(used, k, blocks, optimizer, reason, passes, mode_shift)
## with `used = FALSE` for the ordinary Laplace fit (the default) and, on a
## fit that predates AGHQ entirely, `fit$aghq` is simply absent (NULL).
## Every helper below treats NULL and `used = FALSE` identically: "Laplace".

## The fields every `fit$aghq` carries, on every route and on the Laplace fit.
## A route may add its own fields after these. `converged` is NA where the
## route does not measure it; `ridge_tau` is Inf when there is no ridge.
## Double brackets throughout: `$` would partly match `k` to `kernel`.
.aghq_core_info <- function(info) {
  info <- info %||% list()
  used <- isTRUE(info[["used"]])
  core <- list(
    used = used,
    k = info[["k"]] %||% NA_integer_,
    route = info[["route"]] %||% if (used) "template" else "none",
    blocks = info[["blocks"]] %||% character(0),
    ridge_tau = info[["ridge_tau"]] %||% Inf,
    penalised = isTRUE(info[["penalised"]]),
    optimizer = info[["optimizer"]] %||% NA_character_,
    converged = info[["converged"]] %||% NA,
    stop_reason = info[["stop_reason"]] %||% NA_character_,
    reason = info[["reason"]] %||% NA_character_,
    n_starts = info[["n_starts"]] %||% NA_integer_,
    start_used = info[["start_used"]] %||% NA_integer_
  )
  c(core, info[setdiff(names(info), names(core))])
}

## The route of a stored AGHQ fit, also for a fit saved before `route` existed.
.aghq_route <- function(fit) {
  info <- fit$aghq
  if (is.null(info) || !isTRUE(info[["used"]])) return("none")
  route <- info[["route"]]
  if (!is.null(route)) return(route)
  if (isTRUE(info[["nested_general"]])) "nested"
  else if (isTRUE(info[["nested_poisson"]])) "poisson_rank1"
  else "template"
}

## A convergence record the route itself measured, or NULL. The rank-one
## Poisson route sets `converged` to TRUE by construction, so it has none.
.aghq_measured_record <- function(fit) {
  info <- fit$aghq
  if (!isTRUE(info[["used"]]) || identical(.aghq_route(fit), "poisson_rank1")) {
    return(NULL)
  }
  converged <- info[["converged"]]
  if (length(converged) != 1L || is.na(converged)) return(NULL)
  list(converged = isTRUE(converged),
       stop_reason = as.character(info[["stop_reason"]] %||% NA_character_)[1L])
}

## What the starts of a nested fit say about each other; "" on other routes.
.aghq_starts_note <- function(info) {
  if (!"starts_agree" %in% names(info)) return("")
  agree <- info[["starts_agree"]]
  if (isTRUE(agree)) {
    "; all reached the same objective, which does not rule out another optimum"
  } else if (isFALSE(agree)) {
    sprintf("; at least one stopped %.2g worse in log-likelihood, and the best was kept",
            info[["start_spread"]] %||% NA_real_)
  } else {
    "; whether other starts agree is not known (one start ran, or some failed)"
  }
}

## How many unique SDs sit at zero, out of how many; NULL without unique SDs.
.aghq_unique_sd_at_zero <- function(fit) {
  par <- fit$opt$par
  index <- which(names(par) == "theta_diag_B")
  if (!length(index)) return(NULL)
  n_zero <- fit$aghq[["n_boundary"]] %||% sum(exp(par[index]) < 1e-4)
  c(zero = as.integer(n_zero), total = length(index))
}

## A short human-readable label for the engine that produced `fit`. Used by
## print.gllvmTMB_multi(), summary.gllvmTMB_multi() (both in
## R/methods-gllvmTMB.R), anova() and attached to the logLik() object so
## AIC()/BIC() can detect a cross-engine comparison. It names the route
## (what the quadrature covers) and the loading ridge when there is one.
.aghq_engine_label <- function(fit) {
  info <- fit$aghq
  if (is.null(info) || !isTRUE(info$used)) {
    return("Laplace")
  }
  k <- info[["k"]]
  what <- if (.aghq_route(fit) %in% c("nested", "poisson_rank1")) {
    "free unique variances"
  } else {
    "loadings only"
  }
  tau <- info[["ridge_tau"]]
  ridge <- if (is.numeric(tau) && length(tau) == 1L && is.finite(tau) && tau > 0) {
    sprintf(", ridge tau = %s", format(tau))
  } else {
    ""
  }
  if (!is.null(k) && !is.na(k)) {
    sprintf("AGHQ (k = %d, %s%s)", as.integer(k), what, ridge)
  } else {
    sprintf("AGHQ (%s%s)", what, ridge)
  }
}

## Warn ONCE when an AIC()/BIC() call mixes fits from different engines.
## `objs` is the full list of arguments passed to AIC()/BIC() (`object`
## plus `...`); non-gllvmTMB_multi objects (e.g. comparing against a glmmTMB
## fit) are silently skipped -- this only fires on a genuine engine clash
## among gllvmTMB_multi fits.
.aghq_check_engine_consistency <- function(objs) {
  is_fit <- vapply(objs, inherits, logical(1L), what = "gllvmTMB_multi")
  if (sum(is_fit) < 2L) {
    return(invisible(NULL))
  }
  labels <- vapply(objs[is_fit], .aghq_engine_label, character(1L))
  if (length(unique(labels)) > 1L) {
    cli::cli_warn(c(
      "Comparing fits produced by different integration engines: {paste(unique(labels), collapse = ', ')}.",
      "i" = "A log-likelihood computed under AGHQ quadrature is not on the same scale as one computed under the Laplace approximation.",
      ">" = "AIC/BIC differences across engines are not meaningful; refit every model being compared with the same {.arg aghq} control setting."
    ), .frequency = "once", .frequency_id = "gllvmTMB-aghq-cross-engine-aic")
  }
  invisible(NULL)
}

## Warn whenever AIC()/BIC() is taken on a PENALISED (ridged) fit.
##
## With a loading ridge the optimiser minimises F + 0.5*||lambda||^2/tau^2, so the
## reported parameters are a MAP point while `opt$objective` -- and hence
## `logLik()` -- is the UNPENALISED objective evaluated there. AIC = -2*logLik +
## 2*df therefore combines a likelihood that is NOT at its maximum with a
## parameter count that does NOT describe the effective flexibility of a
## penalised fit. Neither half is what AIC assumes.
##
## This is a DISCLOSURE, not a correction: no penalised-AIC variant is
## substituted, because the honest replacement (an effective-df criterion) has
## not been derived or validated here. The user is told the quantity is not AIC
## rather than being handed a differently-wrong number silently.
.aghq_check_penalised <- function(objs, fn_label = "AIC") {
  is_fit <- vapply(objs, inherits, logical(1L), what = "gllvmTMB_multi")
  if (!any(is_fit)) {
    return(invisible(NULL))
  }
  if (any(vapply(objs[is_fit], .gllvmTMB_is_mspl, logical(1L)))) {
    cli::cli_abort(c(
      "{fn_label}() is not defined for an {.code estimator = \"mspl\"} fit.",
      "i" = "The stored log-likelihood is evaluated at a softly penalised point, not at its own maximum, and an effective degrees-of-freedom correction has not been derived.",
      ">" = "Use the same estimator's prespecified point-estimation and predictive validation metrics instead."
    ), class = "gllvmTMB_mspl_model_comparison_unsupported")
  }
  pen <- vapply(objs[is_fit], function(f) {
    .gllvmTMB_has_penalty(f)
  }, logical(1L))
  if (!any(pen)) {
    return(invisible(NULL))
  }
  cli::cli_warn(c(
    "{fn_label}() on a penalised fit: ordinary likelihood-based interpretation is unsupported.",
    "i" = "A loading ridge or prior changes the optimization criterion, so reported estimates are penalised (MAP) points. {.fn logLik} remains the unpenalised log-likelihood at that point, not at its maximum.",
    "i" = "The parameter count also overstates a penalised fit's effective flexibility, so both halves of {fn_label} = -2*logLik + k*df are violated.",
    ">" = "For likelihood-based comparison refit every model with loading_ridge = Inf, fixed_effect_priors = NULL, and kernel_psi_sd_prior = NULL."
  ))
  invisible(NULL)
}

.gllvmTMB_check_weighted_objective <- function(objs, fn_label) {
  is_fit <- vapply(objs, inherits, logical(1L), what = "gllvmTMB_multi")
  weighted <- vapply(objs[is_fit], function(f) {
    isTRUE(f$likelihood_weights$active)
  }, logical(1L))
  if (any(weighted)) {
    cli::cli_abort(c(
      "{fn_label}() is undefined for a non-unit weighted objective.",
      "i" = "Ordinary information criteria require a maximized likelihood; this fit uses a weighted estimating criterion.",
      ">" = "Refit with unit likelihood weights before likelihood-based model comparison."
    ), class = "gllvmTMB_weighted_objective_no_information_criterion")
  }
  invisible(NULL)
}

## Under AGHQ (Stage 1a), the between-unit (z_B) latent block is REMOVED
## from the base `eta` that the template REPORTs -- src/gllvmTMB.cpp's
## eta-assembly loop guards the z_B contribution with
## `use_rr_B == 1 && use_aghq == 0` and adds it only per quadrature node,
## never back into the reported `eta`. The z_B PARAMETER itself is mapped
## off under AGHQ (not a random effect, and absent from `last.par.best`
## entirely). VERIFIED on a 12-site q = 1 binomial fixture (this slice's
## report has the full transcript): `report$eta` for the AGHQ fit collapsed
## to 2 distinct values (one per trait, i.e. fixed-effects-only) where the
## Laplace fit on the same data had 8; `last.par.best[names(.) == "z_B"]`
## was length 0 for the AGHQ fit vs. 12 real values for Laplace; and
## `getLV()` on the AGHQ fit silently returned all-NA rather than erroring.
##
## Historical gap: any consumer reading `report$eta` for a training-row value, or z_B via
## `last.par.best` / `sd_report$par.random`, therefore silently DROPS the
## between-unit latent contribution under AGHQ rather than merely computing
## it on a different scale -- unlike the Wald-SE / bootstrap-variance
## differences elsewhere in this file, which are expected and correct.
## The unconditional `simulate()` path (the default) is not affected: it
## rebuilds eta from `X_fix %*% b_fix` and freshly redrawn z ~ N(0, I) via
## `.simulate_eta_unconditional()`, never reading `report$eta` or z_B, so it
## is deliberately not warned here.
##
## This is scoped to `object$aghq$used`, which (per the AGHQ gate) is only
## ever TRUE for the single-block `rr_B`-only fits this gap applies to, so
## no further structural check is needed.
##
## `predict()` and conditional `simulate()` reconstruct the training-row
## predictor from the final stored modes. After fitting, `gllvmTMB_multi_fit()`
## rewrites the stored `fit$report$eta` onto that same conditional scale so
## in-sample `predict()`, residuals, and other `report$eta` consumers agree
## (#1925). A raw `obj$report()` on the AGHQ tape is still base-only.
# Recover the conditional modes at the final AGHQ parameter estimate.  The
# final quadrature tape stores them as units by axes; some newer fit objects
# also carry the transposed form explicitly for ordination extractors.
.aghq_conditional_modes <- function(object) {
  mode <- object$tmb_obj$env$data$aghq_mode
  if (is.null(mode) && !is.null(object$aghq$z_B_mode)) {
    mode <- t(object$aghq$z_B_mode)
  }
  valid <- is.matrix(mode) && identical(dim(mode), c(object$n_sites, object$d_B)) &&
    is.numeric(mode) && all(is.finite(mode))
  if (!valid) {
    cli::cli_abort(c(
      "Conditional predictions are unavailable because this AGHQ fit does not retain valid latent modes.",
      ">" = "Refit the model, or use {.code re_form = ~0} for fixed-effects-only predictions."
    ), class = "gllvmTMB_aghq_modes_unavailable")
  }
  mode
}

.aghq_conditional_training_eta <- function(object) {
  eta <- as.numeric(object$report$eta)
  if (!isTRUE(object$aghq$used) || isTRUE(object$aghq$nested_poisson)) return(eta)
  mode <- .aghq_conditional_modes(object)
  if (isTRUE(object$aghq$report_eta_includes_z_B)) return(eta)
  site <- object$tmb_data$site_id + 1L
  trait <- object$tmb_data$trait_id + 1L
  loadings <- object$report$Lambda_B
  if (length(site) != length(eta) || length(trait) != length(eta) ||
      !is.matrix(loadings) || ncol(loadings) != ncol(mode) ||
      anyNA(site) || anyNA(trait) || any(site < 1L | site > nrow(mode)) ||
      any(trait < 1L | trait > nrow(loadings))) {
    cli::cli_abort(c("AGHQ conditional predictions have incompatible row or loading dimensions.",
                     ">" = "Refit the model, or use {.code re_form = ~0} for fixed-effects-only predictions."),
                   class = "gllvmTMB_aghq_modes_unavailable")
  }
  eta + rowSums(loadings[trait, , drop = FALSE] * mode[site, , drop = FALSE])
}

## Align stored `report$eta` with the training-row conditional predictor that
## `predict()` and `.aghq_conditional_training_eta()` use (#1925). Idempotent.
## A report taken from the tape again, for example at perturbed parameters, is
## base-only: reset `aghq$report_eta_includes_z_B` when storing one. The nested
## Poisson route already reports the full predictor. Invalid modes must not
## lose a finished fit, so they leave the base-only predictor with a warning.
.aghq_sync_report_training_eta <- function(fit) {
  if (!isTRUE(fit$aghq$used) || isTRUE(fit$aghq$nested_poisson) ||
      isTRUE(fit$aghq$report_eta_includes_z_B)) {
    return(fit)
  }
  eta <- tryCatch(
    .aghq_conditional_training_eta(fit),
    gllvmTMB_aghq_modes_unavailable = function(e) NULL
  )
  if (is.null(eta)) {
    cli::cli_warn(c(
      "This AGHQ fit has no valid latent modes, so {.code fit$report$eta} omits the between-unit latent contribution.",
      ">" = "Refit the model, or use {.code predict(fit, re_form = ~0)} for fixed-effects-only predictions."
    ), class = "gllvmTMB_aghq_report_eta_base_only")
    return(fit)
  }
  fit$report$eta <- eta
  fit$aghq$report_eta_includes_z_B <- TRUE
  fit
}

.aghq_warn_re_gap <- function(object, fn_label) {
  if (!isTRUE(object$aghq$used) || isTRUE(object$aghq$nested_poisson)) {
    return(invisible(NULL))
  }
  cli::cli_warn(c(
    "{fn_label} on an AGHQ-fitted model does not currently include the between-unit ({.code z_B}) latent contribution.",
    "i" = "Under AGHQ, {.code z_B} is quadrature-internal and is not written back to {.code report$eta} or {.code last.par.best}; the result is fixed-effects-only, not per-unit.",
    ">" = "Refit with {.code aghq = FALSE} (Laplace) if you need per-unit predictions or conditional simulation."
  ), .frequency = "once", .frequency_id = paste0("gllvmTMB-aghq-re-gap-", fn_label))
  invisible(NULL)
}

## S3 overrides for the base generics. These intentionally do their own
## engine-consistency check and then hand off to `NextMethod()` (which
## resolves to `stats:::AIC.default` / `stats:::BIC.default`, since
## gllvmTMB_multi has no other class in its chain) for the actual
## computation -- so the returned data.frame, its row names, and the
## single-object numeric-vector return path are byte-identical to the
## pre-existing (undecorated) behaviour.
##
## EXPORT NOTE (revised, Arc O5 / issue #1242): the AGHQ arc-0 slice that
## created these functions worked under a scope fence ("Do NOT edit
## NAMESPACE. Do NOT export anything") and wired S3 dispatch at runtime via
## `registerS3method()` in `.onLoad()` instead of a roxygen `@export` tag,
## specifically to stay inside that fence. That fence does not apply to this
## later slice, `devtools::document()` flags the missing `@export` as a NOTE
## (no .Rd is generated for an S3 method that is exported this way, and
## `select_lv()` and `anova.gllvmTMB_multi()` need the SAME dispatch
## mechanism these functions already use, documented consistently), and a
## plain `@export` tag is what every other stats-generic S3 method in this
## package already uses (`logLik.gllvmTMB_multi`, `nobs.gllvmTMB_multi`,
## `coef.gllvmTMB_multi`, ...) -- see R/methods-gllvmTMB.R. Adding it here
## makes `AIC.gllvmTMB_multi` / `BIC.gllvmTMB_multi` / `anova.gllvmTMB_multi`
## consistent with the rest of the package and lets roxygen2 generate the
## `S3method(AIC, gllvmTMB_multi)` / `S3method(BIC, gllvmTMB_multi)` /
## `S3method(anova, gllvmTMB_multi)` NAMESPACE lines itself -- the exact
## registration the manual `.onLoad()` block below used to do by hand. The
## manual `.onLoad()` is therefore removed as redundant, not left in place
## as a defensive duplicate: a NAMESPACE `S3method()` entry is registered by
## R's own package-loading machinery before any `.onLoad()` hook runs, so a
## second, hand-written `registerS3method()` call would only re-register the
## identical entry.
##
## The underlying technical finding from the original comment (kept here
## because it explains WHY `@export` -- not just "any exported name" --
## is required) stays true: `AIC`/`BIC`/`anova` are generics owned by
## `stats`, not `gllvmTMB`, and `UseMethod()` inside them resolves against
## the S3 method REGISTRATION table, not a plain search-path name lookup.
## An unregistered `AIC.gllvmTMB_multi` -- however visible on the search
## path -- is never entered when calling `AIC(fit)`. Both `registerS3method()`
## and a NAMESPACE `S3method()` line solve this the same way; the latter is
## the idiomatic, roxygen2-maintained mechanism and is what CRAN expects.

## REML log-likelihoods are only comparable between REML fits that share the
## same fixed effects, so `AIC()` / `BIC()` warn when a REML fit is tabulated
## with an ML fit, or with a REML fit whose fixed effects differ. `anova()`
## refuses REML outright (see `.gllvmTMB_anova_global_check()`); the
## information criteria warn instead, as `drmTMB` does, because a lone REML
## fit and REML fits with identical fixed effects remain legitimate to rank.
.gllvmTMB_check_reml_comparability <- function(objs, fn_label = "AIC") {
  objs <- objs[vapply(objs, inherits, logical(1L), what = "gllvmTMB_multi")]
  if (length(objs) < 2L) {
    return(invisible(NULL))
  }
  is_reml <- vapply(objs, function(f) isTRUE(f$REML), logical(1L))
  if (!any(is_reml)) {
    return(invisible(NULL))
  }
  if (!all(is_reml)) {
    cli::cli_warn(c(
      "{fn_label}() is comparing {.code REML = TRUE} and ML fits; the values are not comparable.",
      "i" = "A REML likelihood is a likelihood of residual contrasts, so it cannot be ranked against an ML likelihood.",
      ">" = "Refit every model with {.code REML = FALSE} (the default) before comparing with {fn_label}()."
    ), class = "gllvmTMB_ic_reml_not_comparable")
    return(invisible(NULL))
  }
  fixed_sets <- lapply(objs, function(f) sort(as.character(f$X_fix_names %||% character(0))))
  if (length(unique(fixed_sets)) > 1L) {
    cli::cli_warn(c(
      "{fn_label}() is comparing {.code REML = TRUE} fits with different fixed effects; the values are not comparable.",
      "i" = "REML likelihoods are comparable only between models with identical fixed-effect structure.",
      ">" = "Refit every model with {.code REML = FALSE} (the default) to compare models with different fixed effects."
    ), class = "gllvmTMB_ic_reml_not_comparable")
  }
  invisible(NULL)
}

## Catch holes before list(...) forces a missing argument. Keep names and
## leave the original promises intact for NextMethod() and its row labels.
## `.fn_label` follows `...` so a model the user names `f` or `fn` is not
## partial-matched to it.
.gllvmTMB_comparison_objects <- function(object, ..., .fn_label) {
  dots <- as.list(substitute(list(...)))[-1L]
  if (missing(object) || any(vapply(dots, rlang::is_missing, logical(1L)))) {
    cli::cli_abort(c(
      "{(.fn_label)}() received an empty model argument.",
      ">" = "Supply a fitted model in each position and remove any trailing comma."
    ))
  }
  c(list(object), list(...))
}

.gllvmTMB_check_ic <- function(objs, fn_label) {
  ## Other fitted model classes can participate via stats::logLik().
  valid <- vapply(objs, function(x) {
    if (inherits(x, "gllvmTMB_multi")) return(is.list(x) && length(x) > 0L)
    ## Ask logLik() itself: an S4 model can inherit an S3 method (lme4's
    ## lmerMod uses logLik.merMod), which a lookup on class(x) misses.
    tryCatch({
      stats::logLik(x)
      TRUE
    }, error = function(e) FALSE)
  }, logical(1L))
  if (!length(objs) || !inherits(objs[[1L]], "gllvmTMB_multi") || !all(valid)) {
    cli::cli_abort(c(
      "{fn_label}() needs a {.cls gllvmTMB_multi} fit followed by fitted models with a {.fn logLik} method.",
      ">" = "Pass fitted models individually and remove any unsupported options."
    ))
  }
  .gllvmTMB_check_weighted_objective(objs, fn_label)
  .aghq_check_engine_consistency(objs)
  .aghq_check_penalised(objs, fn_label)
  .gllvmTMB_check_reml_comparability(objs, fn_label)
}

#' @rdname gllvmTMB_multi-methods
#' @param k Penalty per parameter for [AIC()]; default `2` (ordinary AIC).
#' @export
AIC.gllvmTMB_multi <- function(object, ..., k = 2) {
  if (!is.numeric(k) || length(k) != 1L || !is.null(dim(k)) ||
      !is.finite(k) || k < 0) {
    cli::cli_abort(c(
      "{.arg k} must be a single finite non-negative numeric value.",
      ">" = "Use {.code k = 2} for ordinary AIC."
    ))
  }
  objs <- .gllvmTMB_comparison_objects(object, ..., .fn_label = "AIC")
  .gllvmTMB_check_ic(objs, "AIC")
  NextMethod()
}

#' @rdname gllvmTMB_multi-methods
#' @export
BIC.gllvmTMB_multi <- function(object, ...) {
  objs <- .gllvmTMB_comparison_objects(object, ..., .fn_label = "BIC")
  .gllvmTMB_check_ic(objs, "BIC")
  out <- NextMethod()
  ## `stats::BIC()` takes n from the `nobs` attribute of logLik(), which counts
  ## every observed response. The BIC penalty counts only the rows that enter
  ## the likelihood with positive weight (#1905), so a fit where the two counts
  ## differ has its value moved from log(nobs) to log(that count). Where they
  ## agree the value from `stats::BIC()` is returned untouched.
  for (i in seq_along(objs)) {
    fit <- objs[[i]]
    if (!inherits(fit, "gllvmTMB_multi")) next
    n_bic <- .gllvmTMB_bic_n(fit)
    n_all <- stats::nobs(fit)
    if (isTRUE(n_bic == n_all)) next
    df <- attr(suppressWarnings(stats::logLik(fit)), "df")
    shift <- df * (log(n_bic) - log(n_all))
    if (is.data.frame(out)) {
      out$BIC[i] <- out$BIC[i] + shift
    } else {
      out <- out + shift
    }
  }
  out
}

## ---------------------------------------------------------------------
## anova.gllvmTMB_multi() -- Arc O5 (issue #1242, vault D-210)
## ---------------------------------------------------------------------
##
## Extends the pre-existing MSPL refusal with a full nested-model
## likelihood-ratio table. Two, and only two, kinds of transition between
## adjacent (by increasing parameter count) models are classified and
## tested:
##
##  * a FIXED-EFFECT (interior) step: the between-unit latent rank `d_B`,
##    the active covstruct routes (`$use`), and the family/link are
##    identical, and the smaller model's fixed-effect columns are a strict
##    subset of the larger's. This is an ordinary regular (non-boundary)
##    nested comparison; plain Wilks chi-square applies.
##  * a RANK (boundary) step of exactly ONE new latent dimension: fixed
##    effects, covstruct routes, and family/link are identical, and `d_B`
##    increases by exactly 1. The newly added loading column has
##    `p - d_prev` free parameters (the package's own lower-triangular `rr()`
##    identifiability convention, `src/gllvmTMB.cpp`'s
##    `gll_unpack_rr_loadings()`: `n_rows * rank - rank * (rank - 1) / 2` free
##    entries total, so one added column contributes exactly `p - d_prev`).
##    Under the null that column is 0, the chi-bar-square mixture
##    (`chibar2_pvalue()`, R/chibar.R) is used, WITH AN EXPLICIT CAVEAT: the
##    Self-Liang (1987) mixture assumes the boundary components are
##    mutually independent scalar variances with regular Fisher information
##    elsewhere. A newly added loading column is not literally a set of
##    independent scalar variances -- it is a VECTOR of loadings whose
##    direction is unidentified when the column is exactly 0 (the associated
##    latent score drops out of the likelihood entirely at that point, a
##    Davies (1977, 1987)-type nuisance-parameter-unidentified-under-the-null
##    complication on top of the ordinary boundary complication, closer to
##    the "testing the number of factors" / reduced-rank testing literature
##    than to a set of independent random-effect variances). No closed-form
##    correction for that additional complication is implemented here.
##    `chibar2_pvalue()` is used as a documented, testable APPROXIMATION
##    (matching GLLVM.jl's `select_lv`/`chibar2_pvalue` treatment of
##    K-selection, which makes the same simplification); its empirical size
##    is measured directly by simulation in
##    `tests/testthat/test-select-lv-anova.R` and the result -- whatever it
##    is -- is reported, not asserted, in `dev/gapclose/arcD/O5-report.md`.
##
## Anything else (more than one new latent dimension in a single step, a
## change to covstruct routes, family, or link, or a fixed-effect AND rank
## change in the same step) is a COMPOUND change this implementation does
## not classify, and the whole `anova()` call refuses with a named reason
## rather than guessing which test applies.

## Build a comparison signature: everything that must be IDENTICAL across
## every fit being compared, for `anova()` to be defined at all (data,
## estimator, engine, weighting, family). Returns a list; `anova()` checks
## element-wise equality across all fits and aborts naming the first
## mismatch.
.gllvmTMB_anova_global_check <- function(objs) {
  ## The MSPL refusal predates this arc (it is the ONE check the original
  ## anova.gllvmTMB_multi() body already had) and is checked first,
  ## independent of argument count or of every argument being a
  ## gllvmTMB_multi fit -- test-mspl-api.R calls `anova(fit)` with a SINGLE
  ## MSPL fit and expects this exact class, so it must fire before the
  ## "needs at least two fits" / "all arguments must be fits" checks below.
  is_fit <- vapply(objs, function(f) {
    inherits(f, "gllvmTMB_multi") && is.list(f) && length(f) > 0L
  }, logical(1L))
  if (any(is_fit) && any(vapply(objs[is_fit], .gllvmTMB_is_mspl, logical(1L)))) {
    cli::cli_abort(c(
      "{.fn anova} and likelihood-ratio tests are not defined for LA-MSPL fits.",
      "i" = "LA-MSPL is a softly penalised point estimator, not a maximised ordinary likelihood.",
      ">" = "Refit every model with {.code estimator = \"ml\"} before comparing likelihoods."
    ), class = "gllvmTMB_mspl_model_comparison_unsupported")
  }
  if (length(objs) < 2L) {
    cli::cli_abort(
      c(
        "{.fn anova} needs at least two {.cls gllvmTMB_multi} fits to compare.",
        ">" = "Pass the fits you want compared, e.g. {.code anova(fit_d1, fit_d2)}, or use {.fn select_lv} to fit and compare a range of latent ranks in one call."
      ),
      class = "gllvmTMB_anova_not_comparable"
    )
  }
  if (!all(is_fit)) {
    cli::cli_abort(c(
      "{.fn anova} for {.cls gllvmTMB_multi} fits compares only {.cls gllvmTMB_multi} objects.",
      "i" = "{sum(!is_fit)} of {length(objs)} argument(s) are not gllvmTMB fits.",
      ">" = "Pass only objects returned by {.fn gllvmTMB}."
    ), class = "gllvmTMB_anova_not_comparable")
  }
  .gllvmTMB_check_weighted_objective(objs, "anova")

  estimators <- vapply(objs, function(f) toupper(f$estimator %||% NA_character_), character(1L))
  if (anyNA(estimators) || any(estimators != "ML") ||
      any(vapply(objs, function(f) isTRUE(f$REML), logical(1L)))) {
    cli::cli_abort(c(
      "{.fn anova} likelihood-ratio comparison requires ordinary ML fits.",
      "i" = "REML likelihoods are not comparable across differing fixed-effect or random-effect structures, and {.fn anova} does not attempt to verify that restriction under REML.",
      ">" = "Refit every model with {.code REML = FALSE} (the default) before comparing with {.fn anova}."
    ), class = "gllvmTMB_anova_not_comparable")
  }

  engines <- vapply(objs, .aghq_engine_label, character(1L))
  if (length(unique(engines)) > 1L) {
    cli::cli_abort(c(
      "{.fn anova} requires every fit to use the same integration engine.",
      "i" = "Engines being compared: {paste(unique(engines), collapse = ', ')}.",
      ">" = "Refit every model with the same {.arg aghq} control setting before comparing."
    ), class = "gllvmTMB_anova_not_comparable")
  }

  pen <- vapply(objs, function(f) {
    .gllvmTMB_has_penalty(f)
  }, logical(1L))
  if (any(pen)) {
    cli::cli_abort(c(
      "{.fn anova} is not defined when any compared fit used a prior or penalty.",
      "i" = "The reported unpenalised log-likelihood is evaluated at a penalised (MAP) point, not at its own maximum.",
      ">" = "Refit every model without loading ridges or priors before a likelihood-ratio comparison."
    ), class = "gllvmTMB_anova_not_comparable")
  }

  nobs_v <- vapply(objs, stats::nobs, numeric(1L))
  if (length(unique(nobs_v)) > 1L) {
    cli::cli_abort(c(
      "{.fn anova} requires every fit to use the same data.",
      "i" = "Likelihood-contributing observation counts differ: {paste(nobs_v, collapse = ', ')}.",
      ">" = "Refit every model on identical data before comparing with {.fn anova}."
    ), class = "gllvmTMB_anova_not_comparable")
  }
  y_ref <- objs[[1L]]$tmb_data$y
  same_y <- vapply(objs[-1L], function(f) isTRUE(all.equal(f$tmb_data$y, y_ref)), logical(1L))
  if (!all(same_y)) {
    cli::cli_abort(c(
      "{.fn anova} requires every fit to use the same response data.",
      ">" = "Refit every model on identical data before comparing with {.fn anova}."
    ), class = "gllvmTMB_anova_not_comparable")
  }
  fam_ref <- objs[[1L]]$tmb_data$family_id_vec
  same_fam <- vapply(objs[-1L], function(f) identical(f$tmb_data$family_id_vec, fam_ref), logical(1L))
  if (!all(same_fam)) {
    cli::cli_abort(c(
      "{.fn anova} requires every fit to use the same family/link for every trait.",
      ">" = "Compare models that differ only in fixed effects or latent rank, not in family."
    ), class = "gllvmTMB_anova_not_comparable")
  }
  invisible(NULL)
}

## The formula as the user wrote it, for anova()'s `formula` column. A rank
## given as a variable (`d = K`) or chosen by `d = "auto"` is shown by its value,
## because fits that differ only in rank would otherwise look the same (#2011).
## An object spliced into the formula, such as a whole matrix, is shown as `...`.
.gllvmTMB_formula_text <- function(formula, auto_d = NULL) {
  env <- environment(formula)
  show <- function(e) {
    if (!is.call(e)) {
      plain <- is.name(e) || is.null(e) ||
        (is.atomic(e) && length(e) == 1L && !is.object(e))
      return(if (plain) e else quote(...))
    }
    ## An inline function is shown as written; its argument list is not a call.
    if (identical(e[[1L]], quote(`function`))) return(e)
    arg_names <- names(e) %||% rep("", length(e))
    for (i in seq_along(e)[-1L]) {
      ## An empty argument, as in x[, 1], has nothing to show.
      if (identical(e[[i]], quote(expr = ))) next
      if (identical(arg_names[[i]], "d")) {
        d <- tryCatch(eval(e[[i]], envir = env), error = function(err) NULL)
        if (identical(d, "auto")) d <- auto_d
        if (is.numeric(d) && length(d) == 1L) e[[i]] <- as.numeric(d)
      }
      e[i] <- list(show(e[[i]]))
    }
    e
  }
  tryCatch(
    paste(trimws(deparse(show(formula), width.cutoff = 500L)), collapse = " "),
    error = function(err) NULL
  )
}

## `fit$formula` holds the fixed effects only. It is the fallback for a fit
## without the user's formula, such as one saved by an earlier version.
.gllvmTMB_anova_formula_display <- function(fit) {
  fit$user_formula_text %||% paste(deparse(fit$formula), collapse = " ")
}

## Classify one adjacent pair (already ordered by ascending npar) as an
## interior fixed-effect step, a single-dimension rank step, or a compound
## step this implementation refuses. Returns a list describing the step;
## does not itself compute a p-value.
.gllvmTMB_anova_classify_step <- function(prev, curr) {
  same_use <- identical(prev$use, curr$use)
  same_xfix <- identical(prev$X_fix_names, curr$X_fix_names)
  xfix_nested <- all(prev$X_fix_names %in% curr$X_fix_names)
  d_prev <- as.integer(prev$d_B %||% NA_integer_)
  d_curr <- as.integer(curr$d_B %||% NA_integer_)
  same_d <- isTRUE(identical(d_prev, d_curr))
  rank_step <- !is.na(d_prev) && !is.na(d_curr) && (d_curr - d_prev) >= 1L

  # Xcoef_fixed pins structural zeros without removing design columns.
  # Only a strict release of pins on an otherwise identical model is nested.
  pinned <- prev$Xcoef_fixed$terms
  retained <- curr$Xcoef_fixed$terms
  if (!same_xfix && (length(pinned) || length(retained))) return(list(kind = "compound"))
  if (same_xfix && !setequal(pinned, retained)) {
    if (!all(retained %in% pinned)) return(list(kind = "not_nested"))
    left <- prev$tmb_map
    right <- curr$tmb_map
    left$b_fix <- right$b_fix <- NULL
    if (same_use && same_d && identical(prev$tmb_data, curr$tmb_data) &&
        is.null(prev$lambda_constraint) && is.null(curr$lambda_constraint) &&
        !length(prev$control$optArgs) && !length(curr$control$optArgs) &&
        identical(left, right) && !is.null(prev$tmb_data$X_fix) &&
        length(curr$opt$par) - length(prev$opt$par) == length(pinned) - length(retained)) {
      return(list(kind = "released"))
    }
    return(list(kind = "compound"))
  }
  if (!xfix_nested) {
    return(list(kind = "not_nested"))
  }
  if (same_use && same_d && !same_xfix) {
    return(list(kind = "fixed"))
  }
  if (same_use && same_xfix && rank_step) {
    return(list(kind = "rank", delta_d = d_curr - d_prev, p_traits = curr$n_traits, d_prev = d_prev))
  }
  list(kind = "compound")
}

#' Likelihood-ratio comparison of nested `gllvmTMB` fits
#'
#' @description
#' Sequential nested likelihood-ratio comparison of two or more ordinary
#' (ML, unpenalised, non-MSPL) `gllvmTMB` fits, sorted by increasing free
#' parameter count. Each adjacent pair is classified as either an
#' **interior fixed-effect step** (plain Wilks chi-square applies) or a
#' **rank (boundary) step of exactly one new latent dimension** (the
#' Self-Liang chi-bar-square mixture is used, as an explicitly documented
#' approximation -- see Details). Anything else -- more than one new latent
#' dimension in a step, a change to covstruct routes/family, or a fixed-effect
#' change combined with a rank change in the same step -- is refused with a
#' named reason rather than guessed at.
#'
#' @param object,... Two or more fits from [gllvmTMB()].
#' @param test One of `"chibar"` (default: chi-bar-square for rank steps,
#'   plain chi-square for interior fixed-effect steps), `"chisq"` (plain
#'   chi-square everywhere -- **conservative** (its p-value is too large,
#'   understating the evidence) at a rank/boundary step, and flagged as such
#'   in the returned table's notes), or `"none"` (report the table with no
#'   p-values).
#'
#' @details
#' # Comparability (refused outright)
#' `anova()` aborts, naming the reason, if the fits: are not all
#' `gllvmTMB_multi` objects; include an LA-MSPL fit; include a `REML = TRUE`
#' fit; use different integration engines (Laplace vs AGHQ) or a loading
#' ridge; were fit to different data (row count, or the response itself), or
#' different families/links; or are not fixed-effect-nested when ordered by
#' parameter count. It also refuses (per-step, in the returned table's
#' `test`/`note` columns rather than aborting the whole call) any adjacent
#' pair that changes more than the latent rank `d` by more than one
#' dimension, or that changes both the fixed effects and the rank in the
#' same step -- compare those in separate steps instead.
#'
#' # Releasing a fixed zero
#' A reduced model can set a slope to zero with `Xcoef_fixed`. Fit the
#' larger model with the same design, data, rank and integration settings,
#' releasing only the fixed zeros of interest. This comparison requires
#' default optimiser arguments and unconstrained loadings. Check that the
#' larger model attains at least the reduced log likelihood. A failed fit,
#' boundary flag or non-positive-definite Hessian can prevent calculation
#' of the chi-square p-value. Inspect the note and compare alternative starts.
#'
#' # The rank-step chi-bar-square is an approximation
#' The Self & Liang (1987) chi-bar-square mixture ([chibar2_pvalue()]) is
#' derived for `q` INDEPENDENT scalar boundary variance components with
#' regular Fisher information elsewhere. A newly added latent-loading column
#' is `p - d` free parameters (this package's `rr()` lower-triangular
#' identifiability convention), but they are not literally independent
#' scalar variances: at the null (the new column exactly 0) the associated
#' latent score itself becomes unidentified, which is closer to the
#' "testing the number of factors" / reduced-rank-testing literature (known
#' to have non-standard LRT asymptotics in general) than to Self & Liang's
#' setting. `anova()` uses the chi-bar-square mixture as an approximation and
#' labels every rank-step p-value with this caveat in the table's notes rather
#' than presenting it as an exact result. Treat this result as a model-selection
#' aid, not as a generally calibrated hypothesis test.
#'
#' @return A `data.frame` of class `c("anova.gllvmTMB_multi", "data.frame")`
#'   with columns `model`, `formula` (the formula given to [gllvmTMB()], with
#'   a rank `d` shown as a number; fixed effects only for a fit saved by an
#'   earlier version), `d` (latent rank, `NA` if not
#'   applicable), `npar`, `logLik`, `deviance`, `df` (parameter-count
#'   change from the previous row), `LRT`, `test` (method actually used, or
#'   `"refused"`), and `p.value`. An attribute `"note"` carries a per-row
#'   explanation (recommended alternative when refused; the approximation
#'   caveat for chi-bar rows).
#'
#' @seealso [chibar2_pvalue()], [select_lv()]
#' @export
anova.gllvmTMB_multi <- function(object, ..., test = c("chibar", "chisq", "none")) {
  choices <- c("chibar", "chisq", "none")
  ## As match.arg() does: NULL or the full default vector means the default.
  if (missing(test) || is.null(test) || identical(test, choices)) {
    test <- choices[[1L]]
  }
  if (!is.character(test) || length(test) != 1L || !is.null(dim(test)) ||
      is.na(test) || is.na(pmatch(test, choices))) {
    cli::cli_abort(c(
      "{.arg test} must be a single character string identifying a supported test.",
      ">" = 'Choose {.code test = "chibar"}, {.code "chisq"} or {.code "none"}.'
    ))
  }
  test <- match.arg(test, choices)
  objs <- .gllvmTMB_comparison_objects(object, ..., .fn_label = "anova")
  .gllvmTMB_anova_global_check(objs)

  ll_list <- lapply(objs, stats::logLik)
  npar_v <- vapply(ll_list, attr, numeric(1L), which = "df")
  if (anyDuplicated(npar_v)) {
    cli::cli_abort(
      c(
        "Two or more fits have the same number of free parameters ({unique(npar_v[duplicated(npar_v)])}); {.fn anova} cannot order them for a sequential comparison.",
        ">" = "Compare fits that differ in free parameters -- e.g. a different {.arg d} in {.fn latent} -- or drop the duplicate from the call. Equally sized models are not nested, so a sequential likelihood-ratio test does not apply to them."
      ),
      class = "gllvmTMB_anova_not_comparable"
    )
  }
  ord <- order(npar_v)
  objs <- objs[ord]
  ll_list <- ll_list[ord]
  npar_v <- npar_v[ord]

  n_rows <- length(objs)
  loglik_v <- vapply(ll_list, as.numeric, numeric(1L))
  d_B_v <- vapply(objs, function(f) {
    v <- f$d_B
    if (is.null(v)) NA_integer_ else as.integer(v)
  }, integer(1L))
  deviance_v <- -2 * loglik_v
  df_diff <- c(NA_real_, diff(npar_v))
  lrt_v <- c(NA_real_, -diff(deviance_v))
  method_v <- rep(NA_character_, n_rows)
  pvalue_v <- rep(NA_real_, n_rows)
  note_v <- rep(NA_character_, n_rows)

  for (i in seq_len(n_rows)[-1L]) {
    step <- .gllvmTMB_anova_classify_step(objs[[i - 1L]], objs[[i]])
    if (identical(step$kind, "not_nested")) {
      cli::cli_abort(c(
        "{.fn anova} requires nested fixed-effect structures.",
        "i" = "Model {i - 1}'s fixed effects are not a subset of model {i}'s.",
        ">" = "Compare only fits whose fixed-effect formulas nest."
      ), class = "gllvmTMB_anova_not_comparable")
    } else if (identical(step$kind, "released")) {
      pair <- objs[c(i - 1L, i)]
      reliable <- vapply(pair, function(f) {
        if (isTRUE(f$aghq$used)) isTRUE(f$aghq$converged) else isTRUE(f$opt$convergence == 0)
      }, logical(1))
      boundary <- vapply(pair, function(f) {
        isFALSE(f$sd_report$pdHess) || isFALSE(f$fit_health$pd_hessian) ||
          NROW(f$fit_health$boundary_params) > 0L
      }, logical(1))
      if (!all(reliable) || !is.finite(lrt_v[i]) || lrt_v[i] < 0) {
        method_v[i] <- "refused"
        note_v[i] <- "Check convergence and refit from alternative starts. The larger model must attain at least the reduced likelihood."
      } else if (test == "none") {
        method_v[i] <- "none"
      } else if (any(boundary)) {
        method_v[i] <- "refused"
        note_v[i] <- "A boundary estimate or a non-positive-definite Hessian makes the chi-square reference unreliable. Inspect fit_health before interpreting this statistic."
      } else {
        method_v[i] <- "chisq"
        pvalue_v[i] <- stats::pchisq(lrt_v[i], df_diff[i], lower.tail = FALSE)
        note_v[i] <- "Released fixed-effect zeros. The asymptotic chi-square reference requires regular estimates. Check loading warnings."
      }
    } else if (identical(step$kind, "compound")) {
      method_v[i] <- "refused"
      note_v[i] <- paste(
        "Models differ by more than a single latent-rank step or a clean nested",
        "fixed-effect change; this implementation does not classify the boundary",
        "geometry of a compound change. Compare in two separate steps (fixed",
        "effects, then rank, or vice versa), or use select_lv() for a",
        "criterion-based choice of rank."
      )
    } else if (identical(step$kind, "fixed")) {
      if (test == "none") {
        method_v[i] <- "none"
      } else {
        pvalue_v[i] <- stats::pchisq(lrt_v[i], df = df_diff[i], lower.tail = FALSE)
        method_v[i] <- "chisq"
        note_v[i] <- "Interior (regular) fixed-effect comparison; ordinary Wilks chi-square applies."
      }
    } else if (identical(step$kind, "rank")) {
      if (step$delta_d != 1L) {
        method_v[i] <- "refused"
        note_v[i] <- sprintf(
          paste(
            "delta d = %d spans more than one new latent dimension in a single",
            "step; chi-bar-square weights are not established here for compound",
            "rank changes (the boundary components are not shown independent).",
            "Compare one added dimension at a time, or use select_lv() for a",
            "criterion-based choice across many d."
          ),
          step$delta_d
        )
      } else {
        q <- step$p_traits - step$d_prev
        if (test == "none") {
          method_v[i] <- "none"
        } else if (test == "chisq") {
          pvalue_v[i] <- stats::pchisq(lrt_v[i], df = df_diff[i], lower.tail = FALSE)
          method_v[i] <- "chisq (requested)"
          note_v[i] <- paste(
            "User-requested plain chi-square at a boundary (rank) comparison:",
            "this p-value is too LARGE (the naive test is conservative, i.e.",
            "understates the evidence) because it ignores the positive",
            "probability mass the null places exactly at the boundary of the",
            "parameter space. Prefer test = \"chibar\", which is smaller and",
            "correctly sized for q independent boundary components."
          )
        } else {
          pvalue_v[i] <- chibar2_pvalue(lrt_v[i], q)
          method_v[i] <- sprintf("chibar (q=%d)", q)
          note_v[i] <- paste(
            "Self-Liang chi-bar-square mixture with q =", q,
            "independent boundary components (Self & Liang 1987). Independence",
            "of these q new loading parameters is a documented APPROXIMATION for",
            "gllvmTMB's rank/dimension test, not a proven fact for this",
            "parameterisation -- see ?anova.gllvmTMB_multi and",
            "dev/gapclose/arcD/O5-report.md for the measured empirical size."
          )
        }
      }
    }
  }

  out <- data.frame(
    model = paste0("Model ", seq_len(n_rows)),
    formula = vapply(objs, .gllvmTMB_anova_formula_display, character(1L)),
    d = d_B_v,
    npar = npar_v,
    logLik = loglik_v,
    deviance = deviance_v,
    df = df_diff,
    LRT = lrt_v,
    test = method_v,
    p.value = pvalue_v,
    stringsAsFactors = FALSE,
    row.names = NULL
  )
  attr(out, "note") <- note_v
  class(out) <- c("anova.gllvmTMB_multi", "data.frame")
  out
}

#' @rdname anova.gllvmTMB_multi
#' @param x An `"anova.gllvmTMB_multi"` object.
#' @param digits Number of significant digits printed in the comparison table.
#' @export
print.anova.gllvmTMB_multi <- function(x, digits = 4, ...) {
  full_cols <- c(
    "model", "d", "npar", "logLik", "deviance", "df", "LRT", "test", "p.value"
  )
  ## A full table prints its standard columns (not `formula`). A table that
  ## has lost some of them prints whatever the user kept.
  show <- as.data.frame(x)
  if (all(full_cols %in% names(show))) show <- show[, full_cols, drop = FALSE]
  ## Format before printing the title, so that unusable `digits` print nothing.
  ## The data frame printer decides which values are usable.
  table_lines <- tryCatch(
    utils::capture.output(print(show, row.names = FALSE, digits = digits)),
    error = function(e) {
      cli::cli_abort(c(
        "{.arg digits} must be {.code NULL} or give 1 to 22 significant digits.",
        ">" = "Use {.code digits = 4} for the default precision."
      ), parent = e)
    }
  )
  cat("Likelihood-ratio comparison of gllvmTMB fits\n\n")
  cat(table_lines, sep = "\n")
  notes <- attr(x, "note")
  ## Selecting columns drops the "note" attribute, and with it the caveats.
  if (is.null(notes) && "p.value" %in% names(show) && any(!is.na(show$p.value))) {
    cat("\n", paste(strwrap(paste(
      "Row notes, including any approximation caveat on these p-values, were",
      "dropped when columns were selected. Print the full anova() table to see",
      "them."
    )), collapse = "\n"), "\n", sep = "")
  }
  has_notes <- !is.na(notes)
  if (any(has_notes)) {
    cat("\nNotes:\n")
    for (i in which(has_notes)) {
      cat(strwrap(sprintf("Model %d: %s", i, notes[i]), exdent = 2, prefix = "  ", initial = "  "), sep = "\n")
    }
  }
  invisible(x)
}
