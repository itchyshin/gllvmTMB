## One-call user-facing diagnostic for a fitted gllvmTMB model.
## Wraps sanity_multi(), checks rotation identifiability, reports the
## key biological summaries, and prints actionable hints for any WARN
## or FAIL signal. Designed to be the first call a user makes after
## fitting.

## Conservative stationarity tolerance. The objective-scaled gradient remains a
## descriptive diagnostic, but it cannot by itself certify convergence because
## its value changes with arbitrary additive/replicate scaling of the objective.
## `converged` therefore requires the optimiser's success code, a finite objective,
## and a small unscaled maximum gradient. Hessian health remains a separate
## inference diagnostic rather than part of this point-stationarity flag.
.gllvmTMB_converged_gtol <- 1e-2

## Relative (unit-free) gradient tolerance behind `fit_health$convergence_status`
## (adopted converged rule, 18 Nov 2026). The test is
##   max_i |g_i| * max(|par_i|, 1) / max(|objective|, 1) < tol,
## so it is unchanged by rescaling a parameter (g_i * par_i is invariant) and is
## relative to the size of the objective, unlike the absolute 1e-2 gate above
## (kept only for the warm-restart bookkeeping in R/fit-multi.R). A loading that
## has run to 500 with a raw gradient of 0.004 scores about 3e-2, far above it.
.gllvmTMB_converged_rel_gtol <- 1e-4

## Relative gradient described above; NA when it cannot be computed.
.gllvmTMB_relative_gradient <- function(grad, par, obj_val) {
  grad <- as.numeric(grad)
  par <- as.numeric(par)
  if (length(grad) == 0L || length(grad) != length(par) ||
      !is.finite(obj_val) || any(!is.finite(grad))) {
    return(NA_real_)
  }
  max(abs(grad) * pmax(abs(par), 1)) / max(abs(obj_val), 1)
}

## Limits the optimiser ran under, one value per element of `opt$par`. The exact
## two-kernel Gaussian route keeps every Psi variance at or above zero
## (`bound_exact_psi()` in R/fit-multi.R); `optArgs$lower` and `optArgs$upper`
## are the user's own limits. A limit that cannot be read is taken as absent.
.gllvmTMB_optimizer_bounds <- function(object) {
  par <- object$opt$par
  n <- length(par)
  expand <- function(bound, default) {
    if (is.null(bound) || !is.numeric(bound)) return(rep(default, n))
    if (length(bound) == 1L) bound <- rep(bound, n)
    if (length(bound) != n || anyNA(bound)) rep(default, n) else as.numeric(bound)
  }
  opt_args <- object$control$optArgs
  lower <- expand(opt_args$lower, -Inf)
  upper <- expand(opt_args$upper, Inf)
  if (identical(as.integer(object$tmb_data$use_exact_pair_marginal), 1L)) {
    psi <- grep("^psi_kernel_variance", names(par))
    lower[psi] <- pmax(lower[psi], 0)
  }
  list(lower = lower, upper = upper)
}

## Projected gradient for a box-constrained minimum. A parameter that sits
## exactly on a limit, with the objective rising into the allowed region
## (gradient > 0 on a lower limit, < 0 on an upper limit), satisfies the
## first-order condition, so its component is set to zero and its index is
## returned in `active`. Every other component is unchanged: a parameter on a
## limit whose gradient points into the allowed region, and any parameter off
## its limit, still counts in full. `par` is compared with the limit exactly,
## because nlminb and L-BFGS-B place a bounded parameter on the limit itself.
.gllvmTMB_project_gradient <- function(grad, par, lower, upper) {
  grad <- as.numeric(grad)
  par <- as.numeric(par)
  n <- length(grad)
  if (n == 0L || length(par) != n || length(lower) != n ||
      length(upper) != n || any(!is.finite(grad)) || any(!is.finite(par))) {
    return(list(gradient = grad, active = integer(0)))
  }
  active <- (par <= lower & grad > 0) | (par >= upper & grad < 0)
  grad[active] <- 0
  list(gradient = grad, active = which(active))
}

## Gradient that fit health judges: the gradient of the objective the fit
## optimised (#1092), projected onto the optimiser's limits. Errors are left to
## the caller.
.gllvmTMB_health_gradient <- function(object) {
  grad <- .gllvmTMB_penalised_gradient(
    object$tmb_obj, object$opt$par, object$aghq$ridge_tau %||% Inf
  )
  bounds <- .gllvmTMB_optimizer_bounds(object)
  .gllvmTMB_project_gradient(grad, object$opt$par, bounds$lower, bounds$upper)
}

## `boundary_params` rows for parameters held on an optimiser limit. A Psi
## variance of the exact two-kernel route is reported under the name its
## near-zero flag already uses, so it is listed once.
.gllvmTMB_active_bound_params <- function(par_names) {
  par_names <- unique(as.character(par_names))
  if (!length(par_names)) return(NULL)
  psi <- grepl("^psi_kernel_variance", par_names)
  out <- data.frame(
    name = ifelse(psi, "sd_kernel_diag", par_names),
    kind = ifelse(psi, "sd", "other"),
    stringsAsFactors = FALSE
  )
  out[!duplicated(out), , drop = FALSE]
}

## One row per boundary parameter: `name` (the component) and `kind`
## (sd, loading, runaway_loading, dispersion, single_level or other). The existing
## `boundary_flags` strings are folded in, so a Heywood case (a unique SD
## collapsed to zero, a Gamma shape at its ceiling, a loading run away) is a kind
## of boundary and not a separate status. A flag from another source (for
## example #1397's ordinal-cutpoint flag) lands under kind "other".
.gllvmTMB_boundary_params <- function(flags, extra = NULL) {
  flags <- as.character(flags %||% character(0))
  kind <- rep("other", length(flags))
  name <- sub("^(near_zero_|boundary_)", "", flags)
  kind[grepl("^near_zero_(sd|psi)", flags)] <- "sd"
  kind[grepl("^near_zero_.*_loading$", flags)] <- "loading"
  kind[grepl("^boundary_(phi|df|sigma)", flags)] <- "dispersion"
  out <- data.frame(name = name, kind = kind, stringsAsFactors = FALSE)
  if (!is.null(extra) && nrow(extra) > 0L) {
    out <- rbind(out, extra)
  }
  out[!duplicated(out), , drop = FALSE]
}

# These coordinates preserve the optimizer's map, including a shared tau.
.gllvmTMB_spatial_scale_coordinates <- function(par) {
  par[names(par) %in% c("log_kappa_spde", "log_tau_spde")]
}

.gllvmTMB_spatial_no_field_plateau <- function(object) {
  start <- object$spatial_scale_start
  if (length(start) < 2L || .gllvmTMB_has_penalty(object)) return(FALSE)
  final <- .gllvmTMB_spatial_scale_coordinates(object$opt$par)
  if (!identical(names(start), names(final)) ||
      !isTRUE(all(abs(final - start) <= 1e-4))) return(FALSE)

  data <- object$tmb_data
  observed <- data$is_y_observed == 1L
  if (!any(observed)) return(FALSE)
  mean <- as.vector(data$X_fix %*% .gllvmTMB_b_fix_values(object)) +
    .gllvmTMB_offset_vec(object)
  sigma <- object$report$sigma_eps[1L]
  if (!isTRUE(is.finite(sigma) && sigma > 0)) return(FALSE)
  iid_loglik <- sum(stats::dnorm(data$y[observed], mean[observed], sigma, log = TRUE))
  difference <- abs(-object$spatial_scale_objective - iid_loglik)
  isTRUE(is.finite(difference) && difference <= 1e-3)
}

## First match wins: not_converged > boundary > degenerate > converged. Boundary
## is tested before the Hessian so a boundary fit never reads `degenerate`.
## `se_nonfinite` is TRUE when standard errors exist but some are NA/NaN/Inf;
## no standard errors at all (`se = FALSE`) is not a failure.
.gllvmTMB_convergence_status <- function(
  optimizer_converged, obj_val, premature_termination, relative_gradient,
  n_boundary, pd_hessian, se_nonfinite
) {
  gradient_ok <- isTRUE(relative_gradient < .gllvmTMB_converged_rel_gtol)
  if (!isTRUE(optimizer_converged) || !is.finite(obj_val) ||
      isTRUE(premature_termination) || !gradient_ok) {
    return("not_converged")
  }
  if (n_boundary > 0L) {
    return("boundary")
  }
  ## `abs()`: a negative objective (positive log-likelihood) is ordinary for
  ## continuous data; only a value that underflowed to zero is degenerate (#1914).
  if (isFALSE(pd_hessian) || isTRUE(se_nonfinite) ||
      abs(obj_val) <= .Machine$double.xmin) {
    return("degenerate")
  }
  "converged"
}

## A prior-table row is resolved into the existing native prior fields before
## fitting. Keep detection centralized so convergence and reporting inspect
## the same penalized objective for fixed, Psi, residual-SD, and loading rows.
.gllvmTMB_has_penalty <- function(object) {
  ridge_tau <- object$aghq$ridge_tau %||% Inf
  !is.null(object$fixed_effect_priors) ||
    !is.null(object$kernel_psi_sd_prior) ||
    !is.null(object$residual_sd_prior) ||
    length(object$prior_table_resolved %||% list()) > 0L ||
    isTRUE(object$aghq$penalised) ||
    (is.numeric(ridge_tau) && length(ridge_tau) == 1L &&
       is.finite(ridge_tau) && ridge_tau > 0)
}

.gllvmTMB_unpenalised_curvature <- function(
  obj, par, penalised_pd_hessian, max_parameters = 1000L
) {
  prior <- obj$fixed_effect_priors %||% obj$kernel_psi_sd_prior %||%
    obj$residual_sd_prior
  fn <- prior$likelihood_fn %||% obj$fn
  gr <- prior$likelihood_gr %||% obj$gr
  he <- prior$likelihood_he
  n <- length(par)
  unavailable <- function(reason) list(
    pd_hessian_unpenalised = NA,
    prior_held_params = NA_character_,
    available = FALSE,
    reason = reason
  )
  if (!is.function(fn) || !is.function(gr)) {
    return(unavailable("unpenalised objective or gradient unavailable"))
  }
  if (n > max_parameters) {
    return(unavailable(paste0(
      "parameter dimension exceeds the curvature limit (", max_parameters, ")"
    )))
  }
  H <- tryCatch(
    if (is.function(he)) he(par) else stats::optimHess(par, fn = fn, gr = gr),
    error = function(e) NULL
  )
  if (!is.matrix(H) || !identical(dim(H), c(n, n)) || any(!is.finite(H))) {
    return(unavailable("unpenalised Hessian could not be evaluated"))
  }
  eig <- tryCatch(eigen((H + t(H)) / 2, symmetric = TRUE), error = function(e) NULL)
  if (is.null(eig) || any(!is.finite(eig$values))) {
    return(unavailable("unpenalised Hessian eigendecomposition failed"))
  }
  cutoff <- sqrt(.Machine$double.eps) * max(1, max(abs(eig$values)))
  weak <- which(eig$values <= cutoff)
  held <- character()
  if (length(weak) && isTRUE(penalised_pd_hessian)) {
    null_basis <- eig$vectors[, weak, drop = FALSE]
    max_loading <- apply(abs(null_basis), 2L, max)
    affected <- vapply(seq_len(n), function(i) {
      any(abs(null_basis[i, ]) >= 0.2 * max_loading)
    }, logical(1))
    parameter_names <- names(par)
    if (is.null(parameter_names)) parameter_names <- paste0("par[", seq_len(n), "]")
    held <- unique(parameter_names[affected])
  }
  list(
    pd_hessian_unpenalised = !length(weak),
    prior_held_params = held,
    available = TRUE,
    method = if (is.function(he)) "stored_unpenalised_hessian" else
      "finite_difference_of_unpenalised_gradient",
    reason = if (length(weak))
      "unpenalised Hessian has a zero or negative-curvature direction" else NULL
  )
}

## Copy the issue-named convergence fields onto the fit object. `fit_health`
## remains the full diagnostic record; these top-level fields are what the
## 18 Nov 2026 rule asked every fit to report.
.gllvmTMB_sync_convergence_fields <- function(fit) {
  health <- fit$fit_health
  if (is.null(health)) return(fit)
  fit$convergence_status <- health$convergence_status
  fit$converged <- health$converged
  fit$boundary_params <- health$boundary_params
  fit$pd_hessian <- health$pd_hessian
  fit$max_gradient <- health$max_gradient
  fit
}

.gllvmTMB_record_fit_convergence <- function(fit) {
  penalised <- .gllvmTMB_has_penalty(fit)
  components <- fit$objective_components %||% list()
  objective_nll <- components$optimization_nll
  if (is.null(objective_nll) || length(objective_nll) != 1L ||
      !is.finite(objective_nll)) {
    objective_nll <- fit$opt$objective %||% NA_real_
  }
  likelihood_nll <- components$likelihood_nll
  if (is.null(likelihood_nll) || length(likelihood_nll) != 1L ||
      !is.finite(likelihood_nll)) {
    likelihood_nll <- if (penalised) NA_real_ else fit$opt$objective %||% NA_real_
  }
  prior_parts <- c(components$fixed_effect_prior_nll,
                   components$kernel_psi_sd_prior_nll,
                   components$residual_sd_prior_nll,
                   components$ridge_penalty)
  decomposed <- length(prior_parts) > 0L &&
    all(vapply(prior_parts, function(x) length(x) == 1L && is.finite(x), logical(1)))
  prior_nll <- if (!penalised) 0 else if (decomposed) sum(prior_parts) else NA_real_
  fit$fit_health <- .gllvmTMB_build_fit_health(fit)
  fit <- .gllvmTMB_sync_convergence_fields(fit)
  if (penalised) {
    fit$penalised <- TRUE
    fit$objective <- -as.numeric(objective_nll)[1L]
    fit$logLik <- -as.numeric(likelihood_nll)[1L]
    fit$log_prior <- -as.numeric(prior_nll)[1L]
    fit$se_type <- "penalised"
    fit$fit_health$penalised <- TRUE
    curvature <- .gllvmTMB_unpenalised_curvature(
      fit$tmb_obj, fit$opt$par, fit$fit_health$pd_hessian
    )
    fit$pd_hessian_unpenalised <- curvature$pd_hessian_unpenalised
    fit$prior_held_params <- curvature$prior_held_params
    fit$fit_health$pd_hessian_unpenalised <- curvature$pd_hessian_unpenalised
    fit$fit_health$prior_held_params <- curvature$prior_held_params
    fit$unpenalised_curvature_method <- curvature$method %||% NA_character_
  }
  fit
}

## TMB may report `pdHess = TRUE` while every fixed-effect variance in
## `cov.fixed` is non-finite (weakly identified / degenerate curvature at an
## otherwise converged optimum; #1903). Downstream Wald machinery treats that
## pattern as non-PD (see `.confint_require_sdreport()`); fit health and
## sanity diagnostics must agree.
.gllvmTMB_pd_hessian <- function(object) {
  if (is.null(object$sd_report)) {
    return(NA)
  }
  if (is.null(object$sd_report$pdHess)) {
    return(NA)
  }
  if (!isTRUE(object$sd_report$pdHess)) {
    return(FALSE)
  }
  ## As in `.confint_require_sdreport()`, only a covariance that is present
  ## and entirely non-finite overrides `pdHess = TRUE`.
  cv <- tryCatch(object$sd_report$cov.fixed, error = function(e) NULL)
  if (is.null(cv) || length(cv) == 0L) {
    return(TRUE)
  }
  any(is.finite(diag(as.matrix(cv))))
}

.gllvmTMB_build_fit_health <- function(object) {
  if (!inherits(object, "gllvmTMB_multi")) {
    .gllvmTMB_abort_not_multi_fit(object)
  }

  ## #1092: judge the objective the fit actually optimised. On a ridged fit
  ## the raw `tmb_obj$gr()` is missing the R-level loading penalty, so it sits
  ## at |lambda|/tau^2 (>> gtol) at a perfectly converged MAP optimum, and
  ## every downstream reader of `max_gradient` -- the `converged` conjunction
  ## below first -- misread ridged fits until routed through the penalised
  ## accessor. The raw gradient stays reachable via `tmb_obj$gr()`;
  ## `gradient_is_penalised` in the list below discloses which objective this
  ## number describes.
  ##
  ## The gradient is also projected onto the optimiser's limits: a variance held
  ## exactly at its lower limit of zero has a positive gradient at a valid
  ## optimum, and counting it made such a fit read "not_converged".
  projected <- tryCatch(
    .gllvmTMB_health_gradient(object),
    error = function(e) {
      list(gradient = NA_real_, active = integer(0))
    }
  )
  grad <- projected$gradient
  active_bounds <- names(object$opt$par)[projected$active] %||% character(0)
  se <- if (!is.null(object$sd_report)) {
    tryCatch(
      .gllvmTMB_b_fix_se(object),
      error = function(e) NA_real_
    )
  } else {
    NA_real_
  }
  max_se <- if (length(se) == 0L || all(is.na(se))) {
    NA_real_
  } else {
    max(se, na.rm = TRUE)
  }
  restart_history <- object$restart_history %||% data.frame()
  ## `restart_history` records the Laplace warm start. Its restart number is
  ## not the AGHQ start, which is in `fit$aghq$start_used`.
  aghq_fit <- isTRUE(object$aghq$used)
  selected_restart <- if (aghq_fit) {
    NA_integer_
  } else if (
    nrow(restart_history) > 0L &&
      "selected" %in% names(restart_history) &&
      any(restart_history$selected)
  ) {
    restart_history$restart[which(restart_history$selected)[1L]]
  } else {
    NA_integer_
  }

  ## Separate descriptive stationarity signals from the conservative conjunction.
  max_grad_val <- if (length(grad) == 0L || all(is.na(grad))) {
    NA_real_
  } else {
    max(abs(grad), na.rm = TRUE)
  }
  components <- object$objective_components %||% list()
  obj_val <- components$optimization_nll
  if (is.null(obj_val) || length(obj_val) != 1L || !is.finite(obj_val)) {
    obj_val <- object$opt$objective %||% NA_real_
  }
  scaled_gradient <- if (!is.finite(max_grad_val) || !is.finite(obj_val)) {
    NA_real_
  } else {
    max_grad_val / (1 + abs(obj_val))
  }
  stationary_by_scaled_gradient <- isTRUE(
    scaled_gradient < .gllvmTMB_converged_gtol
  )
  stationary_by_gradient <- isTRUE(max_grad_val < .gllvmTMB_converged_gtol)
  optimizer_converged <- isTRUE(identical(object$opt$convergence, 0L))
  ## #1167: an SPDE fit can exit nlminb with code 0 after ONE iteration at an
  ## objective of ~1e21 with every spatial parameter still at its start. No
  ## genuine fit takes <= 2 iterations to an absurd or non-finite objective,
  ## so flag it and refuse to call it converged. Healthy fits are untouched.
  n_iter <- suppressWarnings(as.numeric(object$opt$iterations %||% NA_real_))
  optimizer_objective <- object$opt$objective %||% obj_val
  premature_termination <- length(n_iter) == 1L && is.finite(n_iter) &&
    n_iter <= 2 && (
      length(optimizer_objective) != 1L ||
        !is.numeric(optimizer_objective) ||
        !is.finite(optimizer_objective) ||
        abs(optimizer_objective) > 1e12
    )
  ## Converged rule (18 Nov 2026): `converged` is TRUE only for an interior
  ## optimum with usable standard errors; see `convergence_status` below.
  relative_gradient <- .gllvmTMB_relative_gradient(
    grad, object$opt$par, obj_val
  )
  boundary_flags <- .gllvmTMB_boundary_flags(object)
  runaway <- tryCatch(
    .gllvmTMB_binomial_prevalence_loading_row(object),
    error = function(e) NULL
  )
  extra <- if (!is.null(runaway) &&
               identical(as.character(runaway$status), "WARN")) {
    data.frame(name = "loading", kind = "runaway_loading",
               stringsAsFactors = FALSE)
  } else {
    NULL
  }
  ## These go to `boundary_params` only. `boundary_flags` also decides whether
  ## the automatic warm restart runs, so adding them there would change estimates.
  extra <- rbind(
    extra,
    .gllvmTMB_active_bound_params(active_bounds),
    .gllvmTMB_dispersion_ceiling_params(object),
    .gllvmTMB_single_level_params(object),
    .gllvmTMB_slope_correlation_params(object),
    .gllvmTMB_sigma_eps_boundary_params(object),
    .gllvmTMB_zi_boundary_params(object),
    .gllvmTMB_temporal_boundary_params(object),
    .gllvmTMB_heywood_uniqueness_params(object)
  )
  boundary_params <- .gllvmTMB_boundary_params(boundary_flags, extra)
  pd_hessian <- .gllvmTMB_pd_hessian(object)
  spatial_no_field_plateau <- .gllvmTMB_spatial_no_field_plateau(object)
  convergence_status <- .gllvmTMB_convergence_status(
    optimizer_converged && !spatial_no_field_plateau, obj_val,
    premature_termination, relative_gradient,
    nrow(boundary_params), pd_hessian,
    !is.null(object$sd_report) && length(se) > 0L && any(!is.finite(se))
  )
  converged <- identical(convergence_status, "converged")

  health <- list(
    optimizer = if (aghq_fit) {
      object$aghq$optimizer %||% NA_character_
    } else if (nrow(restart_history) > 0L) {
      restart_history$optimizer[which.max(restart_history$selected)]
    } else {
      NA_character_
    },
    convergence = object$opt$convergence %||% NA_integer_,
    message = object$opt$message %||% "",
    objective = obj_val,
    max_gradient = max_grad_val,
    gradient_is_penalised = .gllvmTMB_has_penalty(object),
    scaled_gradient = scaled_gradient,
    stationary_by_scaled_gradient = stationary_by_scaled_gradient,
    stationary_by_relative_gradient = isTRUE(
      relative_gradient < .gllvmTMB_converged_rel_gtol
    ),
    stationary_by_gradient = stationary_by_gradient,
    optimizer_converged = optimizer_converged,
    relative_gradient = relative_gradient,
    converged = converged,
    convergence_status = convergence_status,
    boundary_params = boundary_params,
    active_bounds = active_bounds,
    premature_termination = premature_termination,
    spatial_no_field_plateau = spatial_no_field_plateau,
    pd_hessian = pd_hessian,
    sdreport_ok = !is.null(object$sd_report),
    sdreport_error = object$sdreport_error %||% NA_character_,
    max_fixed_se = max_se,
    boundary_flags = boundary_flags,
    start_provenance = object$start_provenance %||% list(),
    selected_restart = selected_restart
  )
  if (.gllvmTMB_has_penalty(object)) health$penalised <- TRUE
  health
}

## A variance component can be fully collapsed and still clear an absolute
## standard-deviation threshold: `sd_thresh = 1e-4` on the sd scale demands a
## variance below 1e-8, so a boundary-pinned component with sd 6.8e-4 (variance
## 4.7e-7) passes while its siblings sit near 1. `psi` is estimated on the log
## scale, so `psi -> 0` is an interior point of the transformed space and
## `pdHess` stays positive definite there too -- neither existing signal can see
## a Heywood case. The relative test below is the isSingular-style signal this
## function's contract promises: a component orders of magnitude below its
## siblings is collapsed regardless of its absolute size.
##
## It needs at least two components to have something to compare against; a
## lone component is still covered only by the absolute threshold.
.gllvmTMB_relative_collapse <- function(val, rel_thresh) {
  val <- abs(val[is.finite(val)])
  if (length(val) < 2L) {
    return(FALSE)
  }
  max_val <- max(val)
  if (!is.finite(max_val) || max_val <= 0) {
    return(FALSE)
  }
  min(val) / max_val < rel_thresh
}

## `sd_B` (unit level) and `sd_W` (per-row / OLRE tier) are both REPORTed
## for every trait, including ones R/fit-multi.R's auto-skip gates pin to
## `log(1e-6)` and map off: `sd_B` for single-trial Bernoulli and
## multinomial fid-16 contrasts (`skip_psi_b_t`, `diag_B_skip`,
## src/gllvmTMB.cpp:1586), and `sd_W` for single-trial Bernoulli, ordinal
## probit (fid 14), and multinomial fid-16 contrasts (`skip_olre_t`,
## `diag_W_skip`, src/gllvmTMB.cpp:1646) -- the identical mapped-off
## mechanism one tier over. Those pinned entries are plumbing residue, not
## a fitted quantity, and their 1e-6 value fires an absolute near-zero
## threshold unconditionally. Every raw reader of either quantity that
## screens for near-zero must drop the mapped-off entries the same way, or
## a default auto-skip fit and its explicit `latent(..., unique = FALSE)` /
## row-level-diagonal mirror disagree on boundary diagnostics for a model
## that is otherwise identical.
##
## Complete mask inventory (grep "_skip" across R/fit-multi.R and
## src/gllvmTMB.cpp): `diag_B_skip` and `diag_W_skip` are the only two
## per-trait skip masks the engine carries; there is no third. Both are
## guaranteed length `n_traits` by a C++ hard error whenever their
## component is actually REPORTed (`use_diag_B` / `use_diag_W`
## respectively; src/gllvmTMB.cpp:1576-1577 and :1637-1638), so the
## length-equality guard below is defensive, not load-bearing -- but it is
## kept for both entries rather than assumed.
.gllvmTMB_estimable_component_masks <- c(
  sd_B = "diag_B_skip",
  sd_W = "diag_W_skip"
)

.gllvmTMB_estimable_components <- function(object, name) {
  val <- object$report[[name]]
  if (is.null(val)) {
    return(NULL)
  }
  val <- as.numeric(val)
  mask_name <- unname(.gllvmTMB_estimable_component_masks[name])
  if (!is.na(mask_name)) {
    skip <- object$tmb_data[[mask_name]]
    if (!is.null(skip) && length(skip) == length(val)) {
      val <- val[skip != 1L]
    }
  }
  ## `sd_kernel_diag` (src/gllvmTMB.cpp:1760-1861) does not fit the mask
  ## table above: it is an `n_traits x n_kernel_tiers` matrix, not a
  ## per-trait vector, and its companion `kernel_has_diag` uses the
  ## OPPOSITE polarity from `diag_B_skip` / `diag_W_skip` -- `1` means the
  ## tier's diag IS estimated (keep), not that it is mapped off (skip). As
  ## of this writing the R-level multi-kernel grammar hard-blocks a fitted
  ## kernel-tier Psi (`kernel_has_diag` is unconditionally 0 for every
  ## tier; R/fit-multi.R:3456-3462, cli_abort at :3375-3381), so whenever
  ## `sd_kernel_diag` is REPORTed at all it is currently an all-zero
  ## placeholder -- screening it unfiltered would fire on every
  ## 2+-named-kernel fit (issue #1119). Filter to the (currently empty) set
  ## of tiers that actually carry a fitted diag, so the screen stays inert
  ## today and starts working the day the R-level block above is lifted.
  if (identical(name, "sd_kernel_diag")) {
    has_diag <- object$tmb_data[["kernel_has_diag"]]
    if (!is.null(has_diag) && length(has_diag) > 0L &&
        length(val) %% length(has_diag) == 0L) {
      keep <- rep(has_diag == 1L, each = length(val) / length(has_diag))
      val <- val[keep]
    }
  }
  val
}

.gllvmTMB_pinned_diag <- function(object, level, k) {
  ## TRUE where Lambda[i, i] was fixed by `lambda_constraint`: a pinned entry
  ## is the user's choice, not a boundary estimate (#1585).
  M <- object$lambda_constraint[[level]]
  out <- rep(FALSE, k)
  if (is.matrix(M)) {
    idx <- seq_len(min(k, nrow(M), ncol(M)))
    out[idx] <- !is.na(diag(M[idx, idx, drop = FALSE]))
  }
  out
}

.gllvmTMB_boundary_flags <- function(
  object,
  loading_thresh = 1e-3,
  sd_thresh = 1e-4,
  sd_rel_thresh = 1e-3,
  phi_gamma_ceiling_thresh = 1e8,
  ordinal_log_increment_floor = log(sd_thresh)
) {
  flags <- character(0)
  rep <- object$report
  if (isTRUE(object$use$rr_B) && !is.null(rep$Lambda_B)) {
    diag_B <- diag(rep$Lambda_B[
      seq_len(object$d_B),
      seq_len(object$d_B),
      drop = FALSE
    ])
    free_B <- !.gllvmTMB_pinned_diag(object, "B", length(diag_B))
    if (any(abs(diag_B)[free_B] < loading_thresh)) {
      flags <- c(flags, "near_zero_B_loading")
    }
  }
  if (isTRUE(object$use$rr_W) && !is.null(rep$Lambda_W)) {
    diag_W <- diag(rep$Lambda_W[
      seq_len(object$d_W),
      seq_len(object$d_W),
      drop = FALSE
    ])
    free_W <- !.gllvmTMB_pinned_diag(object, "W", length(diag_W))
    if (any(abs(diag_W)[free_W] < loading_thresh)) {
      flags <- c(flags, "near_zero_W_loading")
    }
  }
  for (nm in intersect(
    c(
      "sd_B",
      "sd_W",
      "sd_phy_diag",
      ## `sd_spde_unique` is the spatial `*_unique()` Psi companion
      ## (src/gllvmTMB.cpp:2150); `sd_kernel_diag` is its multi-kernel
      ## analogue (src/gllvmTMB.cpp:1861). Neither was in this list before
      ## issue #1119 -- a collapsed spatial or kernel Psi went unflagged.
      ## (The bare literals `"sd_phy"` and `"sd_spde"` that used to sit here
      ## never matched a REPORTed name -- src/gllvmTMB.cpp REPORTs
      ## `sd_phy_diag` and `sd_spde_unique`, not those -- so they are
      ## removed rather than corrected onto a real name that already has
      ## its own entry above/below.)
      "sd_spde_unique",
      "sd_kernel_diag",
      ## Augmented random-slope variances (the dep/indep/`||` slope engines and
      ## the spatial slope). These are the cells most prone to a boundary
      ## (singular) fit -- weakly-identified per-trait intercept/slope variances,
      ## esp. `||` and spatial slopes -- so surfacing a near-zero flag here is
      ## the isSingular-style signal for a weakly-identified random-slope fit.
      "sd_b",
      "sd_spde_b"
    ),
    names(rep)
  )) {
    val <- .gllvmTMB_estimable_components(object, nm)
    val <- val[is.finite(val)]
    if (length(val) > 0L &&
        (any(val < sd_thresh) ||
           .gllvmTMB_relative_collapse(val, sd_rel_thresh))) {
      flags <- c(flags, paste0("near_zero_", nm))
    }
  }
  ## Gamma shape at infinity (#1377): a trait whose residual CV has collapsed
  ## to zero (a Heywood-type boundary for the Gamma family) is a boundary fit
  ## just like a collapsed variance component, and was previously unflagged.
  if (.gllvmTMB_gamma_shape_at_ceiling(object, phi_gamma_ceiling_thresh)) {
    flags <- c(flags, "boundary_phi_gamma")
  }
  ## Collapsed ordinal cutpoint increment (#1397): two adjacent cutpoints
  ## coincide (an unobserved intermediate category). The Hessian still
  ## reports PD with a huge SE, so this is a point-estimate rule only (no SE
  ## criterion, by decision).
  ##
  ## Threshold: an increment is delta = exp(eta), the gap between adjacent
  ## cutpoints on the latent scale, whose residual scale is fixed (1 for
  ## probit, pi/sqrt(3) for logit). A gap is therefore a latent-scale
  ## standard-deviation-like quantity, and the collapse cut-off is the same
  ## `sd_thresh` used for the variance components above: delta < sd_thresh,
  ## i.e. eta < log(sd_thresh) (about -9.2 at the default 1e-4). The earlier
  ## fixed -15 (delta ~ 3e-7) had no such derivation and was stricter than
  ## sd_thresh by two orders of magnitude.
  ##
  ## Two parameter blocks hold log-increments: `ordinal_log_increments` (main
  ## ordinal_probit/ordinal_logit path; every entry is a log-increment) and
  ## `theta_ord` (mi() cumulative-logit path; entry 1 is the free base
  ## cutpoint c_1, NOT an increment, so only entries 2.. are screened).
  par_nm <- names(object$opt$par)
  ord_inc <- as.numeric(object$opt$par[par_nm == "ordinal_log_increments"])
  theta_ord <- as.numeric(object$opt$par[par_nm == "theta_ord"])
  if (length(theta_ord) > 1L) {
    ord_inc <- c(ord_inc, theta_ord[-1L])
  }
  if (length(ord_inc) > 0L &&
      any(is.finite(ord_inc) & ord_inc < ordinal_log_increment_floor)) {
    flags <- c(flags, "boundary_ordinal_cutpoint")
  }
  unique(flags)
}

## Per-trait Gamma shape (fid 4: shape = phi_gamma; fid 13 positive part:
## shape = 1 / phi_gamma_delta^2) for the traits that actually use it.
## Returns a named numeric vector (possibly empty).
.gllvmTMB_gamma_shapes <- function(object) {
  rep <- object$report
  fid <- as.integer(object$tmb_data$family_id_vec %||% integer(0L))
  tid <- as.integer(object$tmb_data$trait_id %||% integer(0L))
  if (!length(fid) || length(tid) != length(fid)) return(numeric(0L))
  out <- numeric(0L)
  tn <- .gllvmTMB_trait_names(object)
  pick <- function(vals, traits, transform) {
    vals <- as.numeric(vals %||% numeric(0L))
    traits <- traits[traits + 1L <= length(vals)]
    if (!length(traits)) return(numeric(0L))
    stats::setNames(transform(vals[traits + 1L]),
                    vapply(traits + 1L, function(t) .gllvmTMB_trait_label(tn, t),
                           character(1)))
  }
  out <- c(out, pick(rep$phi_gamma, sort(unique(tid[fid == 4L])), identity))
  out <- c(out, pick(rep$phi_gamma_delta, sort(unique(tid[fid == 13L])),
                     function(p) 1 / p^2))
  out
}

## Traits whose estimated dispersion or Student df sits at its numerical
## ceiling (#1914), one `boundary_params` row each. Thresholds are the
## check_gllvmTMB() defaults; the Gamma shape is covered by
## `.gllvmTMB_boundary_flags()`.
##
## `floor` is the lower limit, set only where a dispersion of zero is the
## simpler model. That is `nbinom1()` alone: Var(y) = mu * (1 + phi), so
## phi -> 0 is Poisson (#1831). For every other family here the simpler model
## is the ceiling (NB2, truncated NB2 and beta-binomial phi -> Inf, Student
## df -> Inf).
.gllvmTMB_dispersion_ceiling_params <- function(object) {
  specs <- list(
    list(fid = c(5L, 18L), report = "phi_nbinom2", thresh = 1e4),
    list(fid = 11L, report = "phi_truncnb2", thresh = 1e4),
    list(fid = 15L, report = "phi_nbinom1", thresh = 1e4, floor = 1e-3),
    list(fid = 9L, report = "df_student", thresh = 1e3),
    list(fid = 8L, report = "phi_betabinom", thresh = 1e4)
  )
  fid <- as.integer(object$tmb_data$family_id_vec %||% integer(0L))
  tid <- as.integer(object$tmb_data$trait_id %||% integer(0L))
  if (!length(fid) || length(tid) != length(fid)) return(NULL)
  trait_names <- .gllvmTMB_trait_names(object)
  ## `student(df = )` fixes df at the user's value: not a boundary estimate.
  df_map <- object$tmb_obj$env$map$log_df_student
  out <- character(0)
  for (sp in specs) {
    vals <- as.numeric(object$report[[sp$report]] %||% numeric(0L))
    traits <- sort(unique(tid[fid %in% sp$fid])) + 1L
    traits <- traits[traits <= length(vals)]
    if (identical(sp$report, "df_student") && !is.null(df_map)) {
      traits <- traits[!is.na(df_map[traits])]
    }
    traits <- traits[
      !is.finite(vals[traits]) | vals[traits] >= sp$thresh |
        vals[traits] <= (sp$floor %||% -Inf)
    ]
    for (t in traits) {
      out <- c(out, paste0(sp$report, "_", .gllvmTMB_trait_label(trait_names, t)))
    }
  }
  if (!length(out)) return(NULL)
  data.frame(name = out, kind = "dispersion", stringsAsFactors = FALSE)
}

## A unit-level latent term with one unit has no between-unit variation to
## estimate, whatever value its loadings took (#1908).
.gllvmTMB_single_level_params <- function(object) {
  if (!isTRUE(object$use$rr_B) || !isTRUE(object$n_sites == 1L)) return(NULL)
  data.frame(name = "unit", kind = "single_level", stringsAsFactors = FALSE)
}

## Residual scale at its lower limit. `check_gllvmTMB()` already WARNs on
## this (`boundary_sigma_eps`); the same cut-off feeds `boundary_params` so
## the converged rule sees a dispersion at its limit. Mapped-off residual
## scales are plumbing, not estimates.
.gllvmTMB_sigma_eps_boundary_params <- function(object, sigma_eps_thresh = 1e-4) {
  if (isTRUE(.gllvmTMB_sigma_eps_mapped_off(object))) return(NULL)
  sigma_eps <- as.numeric(object$report$sigma_eps %||% numeric(0L))
  if (!length(sigma_eps)) return(NULL)
  hit <- which(is.finite(sigma_eps) & sigma_eps < sigma_eps_thresh)
  if (!length(hit)) return(NULL)
  scale_names <- if (length(sigma_eps) >= 2L) {
    c("gaussian", "lognormal")
  } else {
    "continuous"
  }
  name <- if (length(sigma_eps) == 1L) {
    "sigma_eps"
  } else if (length(sigma_eps) == 2L) {
    paste0("sigma_eps_", scale_names[hit])
  } else {
    paste0("sigma_eps_", hit)
  }
  data.frame(name = name, kind = "dispersion", stringsAsFactors = FALSE)
}

## Zero-inflation probability at 0 or 1. Same cut-offs as the
## `boundary_zi_<trait>` rows in `check_gllvmTMB()`.
.gllvmTMB_zi_boundary_params <- function(object, zi_low = 0.01, zi_high = 0.95) {
  zi_report <- as.numeric(object$report$zi %||% numeric(0L))
  fid_zi <- as.integer(object$tmb_data$family_id_vec %||% integer(0L))
  tid_zi <- as.integer(object$tmb_data$trait_id %||% integer(0L))
  if (!length(fid_zi) || length(tid_zi) != length(fid_zi) || !length(zi_report)) {
    return(NULL)
  }
  zi_traits <- sort(unique(tid_zi[fid_zi %in% c(17L, 18L, 19L, 23L)]))
  zi_traits <- zi_traits[zi_traits + 1L <= length(zi_report)]
  if (!length(zi_traits)) return(NULL)
  trait_names <- .gllvmTMB_trait_names(object)
  out <- character(0)
  for (t in zi_traits) {
    zi_t <- zi_report[t + 1L]
    if (!is.finite(zi_t) || zi_t < zi_low || zi_t > zi_high) {
      out <- c(out, paste0("zi_", .gllvmTMB_trait_label(trait_names, t + 1L)))
    }
  }
  if (!length(out)) return(NULL)
  data.frame(name = out, kind = "other", stringsAsFactors = FALSE)
}

## AR1 correlation at -1 or 1, and a temporal unique SD near 0. OU reports
## `phi_temporal` too, but the fitted correlation there is the rate, so only
## AR1 uses the correlation cut-off. These rows stay out of `boundary_flags`
## so the warm restart is unchanged.
.gllvmTMB_temporal_boundary_params <- function(
  object, cor_thresh = 0.995, sd_thresh = 1e-4
) {
  if (!identical(object$temporal$structure, "ar1") &&
      is.null(object$report$temporal_sd)) {
    return(NULL)
  }
  out <- character(0)
  kind <- character(0)
  if (identical(object$temporal$structure, "ar1")) {
    phi <- as.numeric(object$report$phi_temporal %||% numeric(0L))
    if (any(is.finite(phi) & abs(phi) > cor_thresh)) {
      out <- c(out, "phi_temporal")
      kind <- c(kind, "other")
    }
  }
  temporal_sd <- as.numeric(object$report$temporal_sd %||% numeric(0L))
  temporal_sd <- temporal_sd[is.finite(temporal_sd)]
  if (length(temporal_sd) > 0L && any(temporal_sd < sd_thresh)) {
    out <- c(out, "temporal_sd")
    kind <- c(kind, "sd")
  }
  if (!length(out)) return(NULL)
  data.frame(name = out, kind = kind, stringsAsFactors = FALSE)
}

## Slope correlation at -1 or 1 (#1831): `cor_b*` are the phylogenetic and
## animal slope engines, `cor_spde_*` the spatial ones. Vectors hold one
## intercept-slope correlation; matrices hold every pair of coefficients, with
## zeros where the model fixes them. The cut-off is the one the Julia twin uses
## (`corr_tol`).
.gllvmTMB_slope_correlation_params <- function(object, cor_thresh = 0.995) {
  rep <- object$report
  out <- character(0)
  for (nm in intersect(
    c("cor_b", "cor_b_mat", "cor_spde_b", "cor_spde_field"), names(rep)
  )) {
    rho <- rep[[nm]]
    if (is.matrix(rho)) {
      rho <- rho[upper.tri(rho)]
    }
    if (any(is.finite(rho) & abs(rho) > cor_thresh)) {
      out <- c(out, nm)
    }
  }
  if (!length(out)) return(NULL)
  data.frame(name = out, kind = "other", stringsAsFactors = FALSE)
}

## Gaussian latent Heywood / near-zero uniqueness screen (Refs #2289).
## Evaluates each eligible rank-deficient latent tier ("unit" / "unit_obs") on
## Gaussian traits (family_id == 0L). A trait is flagged when its uniqueness
## share psi_j / (lambda_j'lambda_j + psi_j + sigma_eps^2) < uniqueness_thresh
## (or sigma_eps^2 / (lambda_j'lambda_j + sigma_eps^2) when unique = FALSE).
.gllvmTMB_heywood_uniqueness_tiers <- function(
  object,
  uniqueness_thresh = 1e-3
) {
  rep <- object$report
  if (is.null(rep)) return(list())
  fids <- as.integer(object$tmb_data$family_id_vec %||% integer(0L))
  tids <- as.integer(object$tmb_data$trait_id %||% integer(0L))
  if (!length(fids) || length(tids) != length(fids)) return(list())
  trait_names <- .gllvmTMB_trait_names(object)
  use <- object$use %||% list()

  tiers <- list(
    list(
      code = "B",
      level = "unit",
      rr = isTRUE(use$rr_B),
      dep = isTRUE(use$dep_B),
      diag = isTRUE(use$diag_B),
      lam_name = "Lambda_B",
      sd_name = "sd_B",
      skip_name = "diag_B_skip"
    ),
    list(
      code = "W",
      level = "unit_obs",
      rr = isTRUE(use$rr_W),
      dep = isTRUE(use$dep_W),
      diag = isTRUE(use$diag_W),
      lam_name = "Lambda_W",
      sd_name = "sd_W",
      skip_name = "diag_W_skip"
    )
  )

  out <- list()
  for (sp in tiers) {
    if (!sp$rr || sp$dep) next
    Lam <- rep[[sp$lam_name]]
    if (is.null(Lam)) next
    Lam <- as.matrix(Lam)
    n_tr <- nrow(Lam)
    if (n_tr < 2L || ncol(Lam) < 1L || ncol(Lam) >= n_tr) next

    gauss_idx <- integer(0L)
    for (t in seq_len(n_tr)) {
      fams_t <- unique(fids[tids == (t - 1L)])
      if (length(fams_t) == 1L && identical(fams_t, 0L)) {
        gauss_idx <- c(gauss_idx, t)
      }
    }
    if (!length(gauss_idx)) next

    eps_below_tier <- identical(sp$code, "B") &&
      (isTRUE(use$rr_W) || isTRUE(use$diag_W))
    eps_var <- NA_real_
    if (!eps_below_tier) {
      known_eps <- object$known_sigma_eps
      has_known_eps <- is.numeric(known_eps) &&
        length(known_eps) == 1L &&
        is.finite(known_eps) &&
        known_eps > 0
      if (!.gllvmTMB_sigma_eps_mapped_off(object) || has_known_eps) {
        sigma_eps <- as.numeric(rep$sigma_eps %||% numeric(0L))
        if (!length(sigma_eps)) {
          par <- object$opt$par %||% numeric(0L)
          idx <- which(names(par) == "log_sigma_eps")
          if (length(idx)) sigma_eps <- exp(unname(par[idx]))
        }
        if (!length(sigma_eps) && has_known_eps) {
          sigma_eps <- known_eps
        }
        if (length(sigma_eps) && is.finite(sigma_eps[[1L]]) &&
            sigma_eps[[1L]] >= 0) {
          eps_var <- sigma_eps[[1L]]^2
        }
      }
    }

    if (sp$diag) {
      sd_vec <- as.numeric(rep[[sp$sd_name]] %||% numeric(0L))
      if (length(sd_vec) < n_tr) next
      skip <- object$tmb_data[[sp$skip_name]]
      if (!is.null(skip) && length(skip) == n_tr) {
        gauss_idx <- gauss_idx[skip[gauss_idx] != 1L]
      }
      if (!length(gauss_idx)) next
      uniq_var <- sd_vec^2
      extra_eps <- if (is.finite(eps_var)) eps_var else 0
    } else {
      if (eps_below_tier || !is.finite(eps_var)) next
      uniq_var <- rep(eps_var, n_tr)
      extra_eps <- 0
    }

    shared_var <- rowSums(Lam^2)
    s <- shared_var[gauss_idx]
    u <- uniq_var[gauss_idx]
    tot <- s + u + extra_eps
    ok <- is.finite(s) & is.finite(u) & s > 0 & tot > 0
    if (!any(ok)) next
    gauss_idx <- gauss_idx[ok]
    s <- s[ok]
    u <- u[ok]
    tot <- tot[ok]
    uniqueness <- u / tot
    communality <- s / tot
    labels <- vapply(
      gauss_idx,
      function(t) .gllvmTMB_trait_label(trait_names, t),
      character(1L)
    )
    flagged <- uniqueness < uniqueness_thresh
    out[[length(out) + 1L]] <- list(
      level = sp$level,
      diag_used = sp$diag,
      traits = labels,
      communality = stats::setNames(communality, labels),
      uniqueness = stats::setNames(uniqueness, labels),
      flagged = stats::setNames(flagged, labels)
    )
  }
  out
}

.gllvmTMB_heywood_uniqueness_params <- function(
  object,
  uniqueness_thresh = 1e-3
) {
  tiers <- .gllvmTMB_heywood_uniqueness_tiers(
    object,
    uniqueness_thresh = uniqueness_thresh
  )
  out <- character(0L)
  for (tr in tiers) {
    bad <- tr$traits[tr$flagged]
    if (length(bad) > 0L) {
      out <- c(out, paste0("uniqueness_", tr$level, "_", bad))
    }
  }
  if (!length(out)) return(NULL)
  data.frame(
    name = out,
    kind = "heywood_uniqueness",
    stringsAsFactors = FALSE
  )
}

.gllvmTMB_gamma_shape_at_ceiling <- function(object, ceiling) {
  shapes <- tryCatch(.gllvmTMB_gamma_shapes(object), error = function(e) numeric(0L))
  length(shapes) > 0L && any(!is.finite(shapes) | shapes >= ceiling)
}

.gllvmTMB_check_row <- function(
  component,
  status,
  value = NA_character_,
  threshold = NA_character_,
  message = "",
  action = ""
) {
  data.frame(
    component = component,
    status = status,
    value = as.character(value),
    threshold = as.character(threshold),
    message = message,
    action = action,
    stringsAsFactors = FALSE
  )
}

.gllvmTMB_hessian_rank <- function(object, tol = 1e-8) {
  cov_fixed <- tryCatch(object$sd_report$cov.fixed, error = function(e) NULL)
  if (is.null(cov_fixed) || length(cov_fixed) == 0L) {
    return(list(rank = NA_integer_, dimension = NA_integer_))
  }
  cov_fixed <- as.matrix(cov_fixed)
  if (nrow(cov_fixed) == 0L || ncol(cov_fixed) == 0L) {
    return(list(rank = NA_integer_, dimension = NA_integer_))
  }
  dimension <- ncol(cov_fixed)
  # A converged fit can still yield a non-finite fixed-effect covariance
  # (e.g. NaN standard errors from a weakly identified sdreport). qr() aborts
  # on non-finite input ("NA/NaN/Inf in foreign function call"), so report an
  # undefined rank -- which the caller renders as a WARN row -- rather than
  # letting a diagnostic crash on an otherwise-usable fit.
  if (!all(is.finite(cov_fixed))) {
    return(list(rank = NA_integer_, dimension = dimension))
  }
  rank <- tryCatch(qr(cov_fixed, tol = tol)$rank, error = function(e) NA_integer_)
  list(rank = rank, dimension = dimension)
}

## One covariance term is a p x p matrix, so it holds at most p(p + 1)/2
## quantities, whatever else is in the model. A term with more free parameters
## than that has directions along which the likelihood does not change.
## Kernel, spatial, temporal and random-slope terms are not counted. Neither is
## a unit-level term with latent-score predictors, whose loadings also enter
## the mean.
.gllvmTMB_covariance_counts <- function(object) {
  free <- names(object$opt$par)
  count <- function(...) sum(free %in% c(...))
  p <- object$tmb_data$n_traits
  tiers <- list(
    if (!isTRUE(object$use$lv_B)) {
      list(term = "unit", loadings = "theta_rr_B", unique = "theta_diag_B")
    },
    list(term = "unit_obs", loadings = "theta_rr_W", unique = "theta_diag_W"),
    list(term = "phylo", loadings = "theta_rr_phy", unique = "log_sd_phy_diag")
  )
  out <- list()
  for (tier in tiers) {
    if (is.null(tier) || count(tier$loadings) == 0L) next
    n_par <- count(tier$loadings, tier$unique)
    residual <- identical(tier$term, "unit") &&
      .gllvmTMB_residual_in_unit_term(object)
    out[[length(out) + 1L]] <- list(
      term = tier$term,
      parameters = n_par + if (residual) count("log_sigma_eps") else 0L,
      limit = p * (p + 1) / 2,
      residual = residual
    )
  }
  out
}

## With one Gaussian row per trait and unit and equal weights, the residual
## variance only adds to the diagonal of the unit-level covariance.
.gllvmTMB_residual_in_unit_term <- function(object) {
  dat <- object$tmb_data
  weights <- dat$weights_i
  all(dat$family_id_vec == 0L) &&
    !isTRUE(object$use$equalto) &&
    (is.null(weights) || length(unique(as.numeric(weights))) <= 1L) &&
    !anyDuplicated(paste(dat$trait_id, dat$site_id))
}

.gllvmTMB_report_matrix <- function(object, name) {
  x <- object$report[[name]]
  if (is.null(x) || length(x) == 0L) {
    return(NULL)
  }
  x <- as.matrix(x)
  if (nrow(x) == 0L || ncol(x) == 0L) {
    return(NULL)
  }
  x
}

.gllvmTMB_latent_specs <- function(object) {
  specs <- list(
    list(level = "unit", advice = "B", lambda = "Lambda_B"),
    list(level = "unit_obs", advice = "W", lambda = "Lambda_W"),
    list(level = "phylo", advice = "phy", lambda = "Lambda_phy"),
    list(level = "spatial", advice = "spde", lambda = "Lambda_spde")
  )
  out <- list()
  for (spec in specs) {
    ## `phylo_dep()` reuses the Lambda_phy storage block for a constrained
    ## full-covariance factor. Its columns are not exchangeable latent axes,
    ## so rotation and weak-axis diagnostics do not apply.
    if (
      identical(spec$level, "phylo") &&
        isTRUE(object$use$phylo_dep)
    ) {
      next
    }
    L <- .gllvmTMB_report_matrix(object, spec$lambda)
    if (is.null(L)) {
      next
    }
    spec$matrix <- L
    out[[length(out) + 1L]] <- spec
  }
  out
}

.gllvmTMB_axis_summary <- function(L) {
  energy <- colSums(L^2)
  total <- sum(energy)
  axis_share <- if (is.finite(total) && total > 0) {
    energy / total
  } else {
    rep(NA_real_, ncol(L))
  }
  trait_energy <- rowSums(L^2)
  dominance <- rep(NA_real_, nrow(L))
  has_signal <- is.finite(trait_energy) & trait_energy > 0
  if (any(has_signal)) {
    dominance[has_signal] <-
      apply(L[has_signal, , drop = FALSE]^2, 1L, max) /
      trait_energy[has_signal]
  }
  list(
    axis_share = axis_share,
    min_axis_share = if (all(is.na(axis_share))) {
      NA_real_
    } else {
      min(axis_share, na.rm = TRUE)
    },
    median_trait_dominance = if (all(is.na(dominance))) {
      NA_real_
    } else {
      stats::median(dominance, na.rm = TRUE)
    }
  )
}

.gllvmTMB_fmt_num <- function(x, digits = 3L) {
  if (length(x) == 0L || all(is.na(x))) {
    return("NA")
  }
  paste(signif(x, digits), collapse = ",")
}

.gllvmTMB_trait_names <- function(object) {
  trait_id <- object$tmb_data$trait_id
  inferred_n_traits <- if (length(trait_id) > 0L && any(is.finite(trait_id))) {
    max(trait_id + 1L, na.rm = TRUE)
  } else {
    0L
  }
  n_traits <- object$n_traits %||% inferred_n_traits
  trait_col <- object$trait_col
  if (
    !is.null(trait_col) &&
      trait_col %in% names(object$data) &&
      is.factor(object$data[[trait_col]])
  ) {
    lv <- levels(object$data[[trait_col]])
    if (length(lv) >= n_traits) {
      return(lv[seq_len(n_traits)])
    }
  }
  paste0("trait_", seq_len(n_traits))
}

## `keep` restricts which traits define the typical loading size. Pooling that
## reference across families lets a large-scale gaussian trait set a binomial
## trait's yardstick -- inflating the denominator until a genuine runaway looks
## ordinary, or deflating it until an ordinary loading looks like a runaway.
## Callers screening one family pass that family's trait ids.
## NOTE: the merge loop below uses a local `keep`, so this argument must not
## share that name.
.gllvmTMB_max_loading_by_trait <- function(object, reference_traits = NULL) {
  trait_names <- .gllvmTMB_trait_names(object)
  out <- rep(NA_real_, length(trait_names))
  names(out) <- trait_names

  for (spec in .gllvmTMB_latent_specs(object)) {
    L <- abs(spec$matrix)
    if (nrow(L) == 0L || ncol(L) == 0L) {
      next
    }
    vals <- apply(L, 1L, max, na.rm = TRUE)
    vals[!is.finite(vals)] <- NA_real_
    if (!is.null(rownames(L)) && any(rownames(L) %in% trait_names)) {
      hit <- match(rownames(L), trait_names)
      keep <- !is.na(hit)
      old <- out[hit[keep]]
      new <- vals[keep]
      replace <- is.finite(new) & (!is.finite(old) | new > old)
      old[replace] <- new[replace]
      out[hit[keep]] <- old
    } else {
      n <- min(length(out), length(vals))
      old <- out[seq_len(n)]
      new <- vals[seq_len(n)]
      replace <- is.finite(new) & (!is.finite(old) | new > old)
      old[replace] <- new[replace]
      out[seq_len(n)] <- old
    }
  }

  reference <- if (is.null(reference_traits)) {
    out
  } else {
    out[intersect(as.integer(reference_traits), seq_along(out))]
  }
  finite <- reference[is.finite(reference) & reference > 0]
  typical <- if (length(finite) > 0L) {
    stats::median(finite, na.rm = TRUE)
  } else {
    NA_real_
  }
  spread <- if (length(finite) > 1L) {
    stats::mad(finite, constant = 1, na.rm = TRUE)
  } else {
    NA_real_
  }
  denom_candidates <- c(typical, spread)
  denom_candidates <- denom_candidates[
    is.finite(denom_candidates) & denom_candidates > 0
  ]
  denom <- if (length(denom_candidates) > 0L) {
    max(denom_candidates)
  } else {
    NA_real_
  }

  ## The ABSOLUTE criterion is justified only where the latent scores are
  ## standard normal by identification, which makes a loading the trait's latent
  ## SD in link units. That holds for the unit tiers. It does NOT hold for the
  ## SPDE tier, whose loadings multiply basis coefficients carrying their own
  ## sqrt(4*pi)*kappa normalisation -- measured at 6.5e6 against 66 on the unit
  ## tier in the same fit. Pooling that into an absolute link-scale threshold
  ## would flag a spatial fit on the strength of a parameterisation, so the
  ## absolute column is reported separately from the pooled maximum.
  unit_levels <- c("unit", "unit_obs")
  out_unit <- rep(NA_real_, length(trait_names))
  names(out_unit) <- trait_names
  for (spec in .gllvmTMB_latent_specs(object)) {
    if (!spec$level %in% unit_levels) {
      next
    }
    L <- abs(spec$matrix)
    if (nrow(L) == 0L || ncol(L) == 0L) {
      next
    }
    vals <- apply(L, 1L, max, na.rm = TRUE)
    vals[!is.finite(vals)] <- NA_real_
    if (!is.null(rownames(L)) && any(rownames(L) %in% trait_names)) {
      hit <- match(rownames(L), trait_names)
      k <- !is.na(hit)
      old <- out_unit[hit[k]]
      new <- vals[k]
      rep_i <- is.finite(new) & (!is.finite(old) | new > old)
      old[rep_i] <- new[rep_i]
      out_unit[hit[k]] <- old
    } else {
      nn <- min(length(out_unit), length(vals))
      old <- out_unit[seq_len(nn)]
      new <- vals[seq_len(nn)]
      rep_i <- is.finite(new) & (!is.finite(old) | new > old)
      old[rep_i] <- new[rep_i]
      out_unit[seq_len(nn)] <- old
    }
  }

  data.frame(
    trait_id = seq_along(trait_names),
    trait = trait_names,
    max_loading = unname(out),
    max_loading_unit = unname(out_unit),
    relative_loading = if (is.finite(denom)) unname(out) / denom else NA_real_,
    stringsAsFactors = FALSE
  )
}

## ---- shared scaffolding for the family-specific detector rows ----
##
## These three helpers are the genuinely reusable pieces behind the binomial
## prevalence/loading row and the multinomial contrast-degeneracy row below:
## a `tmb_data` presence/field guard, a trait-id -> label lookup, and a
## report-matrix-row -> trait-id matcher that mirrors the rowname-or-
## positional convention `.gllvmTMB_max_loading_by_trait()` already uses.
## Extracting them keeps the binomial row's own logic (prevalence,
## saturation, the relative/runaway/absolute loading arms) untouched -- the
## refactor is required to be byte-identical in behaviour, verified by the
## existing binomial/runaway-warning test suites before and after.

## Returns `object$tmb_data` unchanged if every name in `required` is
## present, else `NULL`. This is the "presence" half of a detector row's
## guard; row-specific length/consistency checks (e.g. binomial's
## `length(family_id) != n`) stay in the calling row, since those checks
## are not shared across families.
.gllvmTMB_tmb_data_or_null <- function(object, required) {
  tmb <- object$tmb_data
  if (is.null(tmb) || !all(required %in% names(tmb))) {
    return(NULL)
  }
  tmb
}

## The trait-id -> label lookup every per-trait/per-contrast row uses:
## the fitted trait name where one is registered, else a positional
## `trait_<id>` fallback.
.gllvmTMB_trait_label <- function(trait_names, id) {
  if (id <= length(trait_names)) {
    trait_names[[id]]
  } else {
    paste0("trait_", id)
  }
}

## Matches each entry of `ids` (1-based trait ids) to a row index in the
## report matrix `L`. Mirrors `.gllvmTMB_max_loading_by_trait()`'s own
## matching rule: prefer `rownames(L)` against the fitted trait labels
## when any are present, else fall back to positional alignment (row i of
## `L` is trait i, for i <= nrow(L)). Returns an integer vector the same
## length as `ids`, `NA` where a trait has no row in `L`.
.gllvmTMB_match_rows_by_trait <- function(L, trait_names, ids) {
  if (!is.null(rownames(L)) && any(rownames(L) %in% trait_names)) {
    return(match(trait_names[ids], rownames(L)))
  }
  out <- rep(NA_integer_, length(ids))
  in_range <- ids <= nrow(L)
  out[in_range] <- ids[in_range]
  out
}

.gllvmTMB_binomial_prevalence_loading_row <- function(
  object,
  prevalence_thresh = 0.9,
  saturation_prob_thresh = 0.99,
  saturation_share_thresh = 0.5,
  loading_relative_thresh = 8,
  loading_runaway_thresh = 25,
  loading_absolute_thresh = 8
) {
  required <- c("y", "family_id_vec", "link_id_vec", "trait_id")
  tmb <- .gllvmTMB_tmb_data_or_null(object, required)
  if (is.null(tmb)) {
    return(NULL)
  }

  y <- as.numeric(tmb$y)
  n <- length(y)
  family_id <- as.integer(tmb$family_id_vec)
  link_id <- as.integer(tmb$link_id_vec)
  trait_id <- as.integer(tmb$trait_id) + 1L
  if (
    length(family_id) != n ||
      length(link_id) != n ||
      length(trait_id) != n
  ) {
    return(NULL)
  }

  observed <- tmb$is_y_observed %||% rep(1L, n)
  observed <- as.integer(observed) == 1L
  trials <- as.numeric(tmb$n_trials %||% rep(1, n))
  binomial_rows <- family_id == 1L &
    observed &
    is.finite(y) &
    is.finite(trials) &
    trials > 0
  if (!any(binomial_rows)) {
    return(NULL)
  }

  modes_unavailable <- FALSE
  eta <- if (isTRUE(object$aghq$used)) {
    tryCatch(.aghq_conditional_training_eta(object), error = function(e) {
      if (!inherits(e, "gllvmTMB_aghq_modes_unavailable")) stop(e)
      modes_unavailable <<- TRUE
      rep(NA_real_, n)
    })
  } else {
    as.numeric(object$report$eta %||% rep(NA_real_, n))
  }
  fitted_prob <- rep(NA_real_, n)
  if (length(eta) == n) {
    fitted_prob[binomial_rows] <- .apply_linkinv_per_row(
      eta[binomial_rows], family_id[binomial_rows], link_id[binomial_rows]
    )
  }

  trait_names <- .gllvmTMB_trait_names(object)
  ids <- sort(unique(trait_id[binomial_rows]))
  rows <- vector("list", length(ids))
  for (i in seq_along(ids)) {
    id <- ids[[i]]
    idx <- binomial_rows & trait_id == id
    prob_i <- fitted_prob[idx]
    prob_i <- prob_i[is.finite(prob_i)]
    rows[[i]] <- data.frame(
      trait_id = id,
      trait = .gllvmTMB_trait_label(trait_names, id),
      n = sum(idx),
      prevalence = sum(y[idx], na.rm = TRUE) / sum(trials[idx], na.rm = TRUE),
      saturation_share = if (length(prob_i) > 0L) {
        mean(
          prob_i >= saturation_prob_thresh |
            prob_i <= (1 - saturation_prob_thresh)
        )
      } else {
        NA_real_
      },
      stringsAsFactors = FALSE
    )
  }
  tab <- do.call(rbind, rows)
  loadings <- .gllvmTMB_max_loading_by_trait(object, reference_traits = ids)
  tab <- merge(tab, loadings, by = c("trait_id", "trait"), all.x = TRUE)

  tab$extreme_prevalence <- is.finite(tab$prevalence) &
    (tab$prevalence >= prevalence_thresh |
      tab$prevalence <= (1 - prevalence_thresh))
  tab$dominant_loading <- is.finite(tab$relative_loading) &
    tab$relative_loading >= loading_relative_thresh
  tab$saturated_fit <- is.finite(tab$saturation_share) &
    tab$saturation_share >= saturation_share_thresh
  ## A loading this far above the other traits' is an improper solution
  ## whatever the marginal prevalence does. Quasi-complete separation is a
  ## property of the fitted linear predictor, so it runs a loading away at
  ## ordinary prevalence -- which the extreme-prevalence conjunct below cannot
  ## see. `dominant_loading` stays gated on prevalence because at 8x it is a
  ## hint that needs corroboration; `runaway_loading` does not, because a
  ## healthy fit does not reach it.
  tab$runaway_loading <- is.finite(tab$relative_loading) &
    tab$relative_loading >= loading_runaway_thresh
  ## A ratio is blind to a loading matrix inflated as a whole: under
  ## Lambda -> c * Lambda every per-trait maximum scales by c, the denominator
  ## scales by c, and the ratio does not move. The link scale supplies the
  ## missing absolute reference here -- the latent scores are standard normal by
  ## identification, so a binomial loading IS the trait's latent SD in link
  ## units, and a value this large means a fitted probability indistinguishable
  ## from 0 or 1 across an ordinary swing of the axis.
  ## judged on the unit tiers only -- see the note in
  ## `.gllvmTMB_max_loading_by_trait()`; a structured tier's loadings are not on
  ## the link scale this threshold is defined against.
  tab$extreme_magnitude <- is.finite(tab$max_loading_unit) &
    tab$max_loading_unit >= loading_absolute_thresh
  tab$flag <- (tab$extreme_prevalence &
    (tab$dominant_loading | tab$saturated_fit)) |
    tab$runaway_loading |
    tab$extreme_magnitude

  score <- abs(tab$prevalence - 0.5)
  score[!is.finite(score)] <- -Inf
  score <- score +
    ifelse(tab$flag, 10, 0) +
    ifelse(tab$dominant_loading, 2, 0) +
    ifelse(tab$saturated_fit, 1, 0)
  best <- tab[which.max(score), , drop = FALSE]
  status <- if (any(tab$flag)) "WARN" else if (modes_unavailable) "INFO" else "PASS"
  ## The wording follows the trait actually being reported. A near-constant
  ## trait is usually the CAUSE of the separation, so where prevalence explains
  ## the loading the near-constant advice is the more actionable one; the
  ## runaway wording is for the case prevalence cannot explain.
  runaway_hit <- (isTRUE(best$runaway_loading) ||
    isTRUE(best$extreme_magnitude)) &&
    !isTRUE(best$extreme_prevalence)
  msg <- if (modes_unavailable && !identical(status, "WARN")) {
    "saturation not evaluated: AGHQ latent modes are unavailable"
  } else if (!identical(status, "WARN")) {
    "binomial trait prevalence/loading/saturation screen"
  } else if (runaway_hit) {
    "trait loading has run away from the rest (an improper solution, or Heywood case); quasi-complete separation produces this at ordinary prevalence"
  } else {
    "near-constant binomial trait with dominant loading or saturated fitted probabilities"
  }

  if (modes_unavailable && identical(status, "WARN")) {
    msg <- paste0(msg, "; saturation not evaluated: AGHQ latent modes are unavailable")
  }

  out <- .gllvmTMB_check_row(
    "binomial_prevalence_loading",
    status,
    paste0(
      best$trait,
      " prevalence=",
      .gllvmTMB_fmt_num(best$prevalence),
      "; max_loading=",
      .gllvmTMB_fmt_num(best$max_loading),
      "; relative_loading=",
      .gllvmTMB_fmt_num(best$relative_loading),
      "; saturated_fit=",
      .gllvmTMB_fmt_num(best$saturation_share)
    ),
    paste0(
      "prevalence >= ",
      prevalence_thresh,
      " or <= ",
      .gllvmTMB_fmt_num(1 - prevalence_thresh),
      "; fitted p >= ",
      saturation_prob_thresh,
      " or <= ",
      .gllvmTMB_fmt_num(1 - saturation_prob_thresh),
      "; loading >= ",
      loading_relative_thresh,
      "x typical with extreme prevalence, >= ",
      loading_runaway_thresh,
      "x typical on its own, or >= ",
      loading_absolute_thresh,
      " on the link scale"
    ),
    msg,
    if (identical(status, "INFO")) {
      "refit the model to evaluate fitted-probability saturation"
    } else if (!identical(status, "WARN")) {
      "none"
    } else if (runaway_hit) {
      "treat the fit as unusable rather than interpreting it: this is quasi-complete separation, which lowering the rank does not resolve; for ordinary between-unit latent loadings, try gllvmTMBcontrol(loading_ridge = 0.25) (0.25 to 0.5; larger tau shrinks less) to shrink runaway loadings, or gllvmTMBcontrol(integration = 'va') for latent(..., unique = FALSE) fits with at least 100 units and d <= 2 -- either makes the result a penalised (MAP) or variational estimate, so logLik(), AIC() and BIC() no longer apply to it"
    } else {
      "check the near-constant binary indicator; for ordinary between-unit latent loadings, compare a regularised refit with gllvmTMBcontrol(loading_ridge = 2); this is a Normal(0, 2^2) loading prior, with smaller scales giving stronger shrinkage. Lowering rank will not resolve quasi-separation by itself"
    }
  )
  ## Which path fired, so the weak-axis row can give matching advice: a
  ## runaway trait need not be near-constant, and telling the reader to
  ## re-code a trait sitting at prevalence 0.6 sends them the wrong way.
  attr(out, "runaway_loading") <- runaway_hit
  out
}

## The absolute domain diameter reachable from a fitted spatial fit's stored
## mesh, in the coordinate units `xy_cols` was fit in. `.gllvm_new_mesh()`
## (R/mesh.R) stores the raw fitting coordinates as `mesh$loc_xy`, an n x 2
## matrix -- this reads them directly rather than through fmesher, so it works
## whether or not fmesher is available at diagnose time. Returns `NA_real_`
## when the coordinates are not reachable (e.g. a hand-built fixture with no
## `mesh` element), which callers treat as "fall back to the absolute range
## threshold".
.gllvmTMB_spatial_domain_diameter <- function(object) {
  loc <- object$mesh$loc_xy
  if (is.null(loc) || !is.matrix(loc) || ncol(loc) < 2L || nrow(loc) < 2L) {
    return(NA_real_)
  }
  span <- apply(
    loc[, 1:2, drop = FALSE], 2L,
    function(x) diff(range(x, na.rm = TRUE))
  )
  if (!all(is.finite(span))) {
    return(NA_real_)
  }
  sqrt(sum(span^2))
}

#' Multinomial K-1 contrast pseudo-trait degeneracy screen
#'
#' `multinomial()` (family_id 16) is fitted as K-1 baseline-category
#' contrast pseudo-traits per categorical response
#' (`expand_multinomial_response()`, named `"<base>:<category>"`). Three
#' failure mechanisms are specific to that expansion and invisible to the
#' generic weak-axis/near-zero-psi rows, which screen every trait's loadings
#' pooled together rather than a single categorical response's own K-1
#' contrasts against each other:
#'   The variance-collapse screen (`contrast_variance_collapse`) flags one
#'   contrast whose loading energy
#'     (`rowSums(Lambda^2)`) collapses to ~0, absolutely or relative to its
#'     sibling contrasts.
#'   The contrast-rail screen (`contrast_rail`) flags two contrasts of the
#'   same response that load almost
#'     perfectly on the same axis (`|rho| ~ 1` in the implied contrast-level
#'     covariance), a rank collapse that only shows up when the tier carries
#'     `d >= 2` -- at `d = 1` every healthy fit reaches `rho = +-1` by row
#'     proportionality, so `d = 1` is exempt by construction.
#'   The spatial-range screen (`spatial_range_collapse`) flags a fitted spatial
#'   practical range that
#'     (`sqrt(8) / kappa`) collapses relative to the coordinate domain the
#'     multinomial response was fit over.
#' Lambda matrices are read directly from `object$report` rather than
#' through `.gllvmTMB_latent_specs()`, which deliberately skips `Lambda_phy`
#' under `use$phylo_dep` -- irrelevant here, since the implied covariance
#' `Lambda %*% t(Lambda)` is rotation-invariant, and a `phylo_dep` rail is
#' precisely a failure this row must be able to see.
#'
#' @param object A fit returned by [gllvmTMB()].
#' @param multinomial_collapse_floor Absolute floor on a contrast's fitted
#'   loading energy (`rowSums(Lambda^2)`), at or below which it is a
#'   collapsed contrast. Default `1e-10`, the campaign code's own guard;
#'   labeled evidence: 7/20 `phylo_indep` seeds at or below `1e-9`, every one
#'   reporting `convergence = 0` and a positive-definite Hessian.
#'   **Calibrated** (2026-08-17): sensitivity **6/7** on the labeled
#'   `phylo_indep` collapse seeds (the miss sat at 1.79e-10, just above the
#'   floor; the threshold was NOT loosened to capture it), and **7/7** on a
#'   fully out-of-sample replicated diagonal-V cell with 0/13 firings on
#'   that cell's healthy fits. A genuinely zero variance component fires
#'   this arm by design -- at the fit level a true zero and a collapse are
#'   indistinguishable, which is what the row's action text addresses.
#' @param multinomial_collapse_rel_thresh Threshold on the ratio of the
#'   smallest to the largest fitted contrast loading energy within one
#'   response's K-1 contrasts, below which the smallest is flagged as
#'   collapsed relative to its siblings. Default `Inf`
#'   (disarmed): the K-1 contrasts of one multinomial response are
#'   `pi^2/6`-correlated siblings through their shared baseline category,
#'   not the independent siblings `psi_rel_thresh` (0.01) was calibrated on,
#'   so this arm is provisional pending the S3 calibration campaign.
#' @param multinomial_rail_thresh Threshold on the largest absolute
#'   off-diagonal correlation of the implied contrast-level covariance
#'   (`Lambda %*% t(Lambda)`) within one response's contrasts, at or above
#'   which two contrasts are reported as rail-correlated. Only
#'   evaluated at tiers with rank `d >= 2` (see Details). Default `0.99`,
#'   **calibrated** (2026-08-17, 128 refits of labeled cells): sensitivity
#'   **8/8** on the labeled `phylo_dep` rail seeds, plus 4/4 on individually
#'   railed fits sitting inside a cell whose AGGREGATE gate passed --
#'   verified by refitting (rho = +-1.00000 on all four; non-firing controls
#'   0.490 and -0.145). Specificity: zero false positives on 40 informative
#'   healthy fits, which bounds the false-positive rate at roughly 7.5% by
#'   the rule of three -- a real improvement on the binomial screen's
#'   measured 25%, but NOT a verified zero. The `d >= 2` gate is
#'   load-bearing, not defensive: at rank 1 every pair of contrast rows is
#'   proportional, so `|rho| = 1` exactly on healthy fits; suppression
#'   confirmed out-of-sample at 0/20 on a healthy `d = 1` cell.
#' @param multinomial_range_collapse_thresh Threshold on the fitted spatial
#'   practical range (`sqrt(8) / kappa`) relative to the coordinate-domain
#'   diameter (the ratio, when the fit's mesh coordinates are reachable via
#'   `object$mesh$loc_xy`), or on the practical range itself in absolute
#'   coordinate units (the fallback, when they are not), at or below which
#'   the spatial field is reported as collapsed. Default `0.02`;
#'   labeled evidence: collapsed ratios 7e-5 to 3.4e-4. This arm measured
#'   **0/3** in the first calibration pass for a scope reason rather than a
#'   threshold one -- it gated on `Lambda_spde`, which the engine reports
#'   only on the low-rank `spatial_latent()`/`spatial_dep()` route, so
#'   `spatial_indep()` fits (the labeled collapse cell) were invisible to
#'   it. Both routes are now covered, and the re-measurement gives
#'   sensitivity **3/3** on those labeled seeds with **0/11** false positives
#'   on the same cell's healthy fits (2026-08-17, 20 refits, row now emitted
#'   for 20/20 rather than 0/20).
#' @return A one-row data frame in the [check_gllvmTMB()] row shape, or
#'   `NULL` when the fit has no multinomial (fid 16) contrast pseudo-traits.
#' @keywords internal
#' @noRd
.gllvmTMB_multinomial_degeneracy_row <- function(
  object,
  multinomial_collapse_floor = 1e-10,
  multinomial_collapse_rel_thresh = Inf,
  multinomial_rail_thresh = 0.99,
  multinomial_range_collapse_thresh = 0.02
) {
  required <- c("trait_id", "multinom_K_per_trait")
  tmb <- .gllvmTMB_tmb_data_or_null(object, required)
  if (is.null(tmb)) {
    return(NULL)
  }

  mnK <- as.integer(tmb$multinom_K_per_trait)
  is_mn <- is.finite(mnK) & mnK > 0L
  if (!any(is_mn)) {
    return(NULL)
  }

  trait_names <- .gllvmTMB_trait_names(object)
  ids <- which(is_mn)
  labels <- vapply(
    seq_along(mnK), function(id) .gllvmTMB_trait_label(trait_names, id), character(1)
  )
  ## Group the K-1 contrast pseudo-traits of one response into a block.
  mn <- .multinomial_blocks(labels, tmb, object$multinomial_meta$categories)
  block <- mn$base[match(mn$block, mn$block)][ids]

  ## Tiers read DIRECTLY from the report -- see roxygen Details above for why
  ## `.gllvmTMB_latent_specs()` is not used here.
  tiers <- c(
    unit = "Lambda_B",
    unit_obs = "Lambda_W",
    phylo = "Lambda_phy",
    spatial = "Lambda_spde"
  )

  cells <- list()
  for (level in names(tiers)) {
    L <- .gllvmTMB_report_matrix(object, tiers[[level]])
    if (is.null(L)) {
      next
    }
    row_idx <- .gllvmTMB_match_rows_by_trait(L, trait_names, ids)
    for (b in unique(block)) {
      b_row <- row_idx[block == b]
      keep <- !is.na(b_row)
      ## The K-1 >= 2 contrasts of one response can be a genuine M1/M2
      ## sibling set even with only 2 rows present in this tier; a lone row
      ## still gets an M1 floor test but no M2 rail test (handled below via
      ## d_eligible).
      if (sum(keep) < 1L) {
        next
      }
      Lb <- L[b_row[keep], , drop = FALSE]
      d <- ncol(Lb)
      contrast_var <- rowSums(Lb^2)
      finite_var <- contrast_var[is.finite(contrast_var)]
      min_var <- if (length(finite_var) > 0L) min(finite_var) else NA_real_
      floor_hit <- is.finite(min_var) && min_var <= multinomial_collapse_floor
      ## Disarmed by construction when the threshold is non-finite (the
      ## `Inf` default): `.gllvmTMB_relative_collapse()`'s own `<` test would
      ## otherwise fire on every finite ratio.
      sibling_hit <- is.finite(multinomial_collapse_rel_thresh) &&
        .gllvmTMB_relative_collapse(contrast_var, multinomial_collapse_rel_thresh)
      m1 <- isTRUE(floor_hit || sibling_hit)

      ## HARD PRECONDITION: at d = 1 every healthy fit has rho = +-1 exactly
      ## by row proportionality (a single shared loading column), so M2 is
      ## evaluated only where the tier's rank is >= 2.
      m2 <- FALSE
      max_rho <- NA_real_
      if (d >= 2L && sum(keep) >= 2L) {
        V <- Lb %*% t(Lb)
        dg <- diag(V)
        ok <- is.finite(dg) & dg > 0
        if (sum(ok) >= 2L) {
          Vok <- V[ok, ok, drop = FALSE]
          dgok <- diag(Vok)
          R <- Vok / sqrt(outer(dgok, dgok))
          diag(R) <- NA_real_
          if (any(is.finite(R))) {
            max_rho <- max(abs(R), na.rm = TRUE)
            m2 <- isTRUE(max_rho >= multinomial_rail_thresh)
          }
        }
      }

      cells[[length(cells) + 1L]] <- data.frame(
        block = b, tier = level, d = d, n_contrasts = sum(keep),
        min_contrast_var = min_var, m1 = m1,
        max_rail_rho = max_rho, m2 = m2,
        stringsAsFactors = FALSE
      )
    }
  }
  tab <- if (length(cells) > 0L) do.call(rbind, cells) else NULL

  ## M3: spatial practical range vs the coordinate domain, once per response
  ## block that actually loads on the spatial tier -- SPDE loadings stay OUT
  ## of every absolute-loading statistic elsewhere in this file (the
  ## 6.5e6-vs-66 unit-tier hazard), but a practical range compared against a
  ## coordinate-scale diameter is itself in coordinate units, not link units,
  ## so that hazard does not apply to M3.
  ## Two mutually exclusive engine routes reach the spatial tier, and M3 must
  ## see BOTH. `Lambda_spde` is REPORTed only when `spde_lv_k > 0`
  ## (src/gllvmTMB.cpp, the low-rank spatial_latent()/spatial_dep() route);
  ## spatial_indep() runs the per-trait diagonal route, which has no loading
  ## matrix at all and reports `log_tau_spde` instead. Gating M3 on
  ## `Lambda_spde` therefore made it structurally blind to exactly the fits it
  ## was built for (measured 0/3 on the labeled spatial_indep collapse cell,
  ## dev/multinomial-structured/pass-criteria-detector-mn.md). On the diagonal
  ## route the C++ loops over every trait unconditionally, so every trait
  ## carries a field and participation needs no per-trait test.
  m3_cells <- list()
  if (isTRUE(object$use$spde)) {
    L_spde <- .gllvmTMB_report_matrix(object, "Lambda_spde")
    kappa <- tryCatch(.gllvm_spatial_kappa(object), error = function(e) NULL)
    kappa_ok <- is.numeric(kappa) && length(kappa) == 1L &&
      is.finite(kappa) && kappa > 0
    if (kappa_ok) {
      practical_range <- sqrt(8) / as.numeric(kappa)
      diameter <- .gllvmTMB_spatial_domain_diameter(object)
      m3_row <- function(b, route) {
        if (is.finite(diameter) && diameter > 0) {
          value <- practical_range / diameter
          metric <- "range_over_diameter"
        } else {
          value <- practical_range
          metric <- "range_absolute"
        }
        data.frame(
          block = b, metric = metric, value = value,
          m3 = is.finite(value) && value < multinomial_range_collapse_thresh,
          route = route, stringsAsFactors = FALSE
        )
      }
      if (!is.null(L_spde)) {
        row_idx <- .gllvmTMB_match_rows_by_trait(L_spde, trait_names, ids)
        for (b in unique(block)) {
          b_row <- row_idx[block == b]
          keep <- !is.na(b_row)
          if (sum(keep) < 1L) {
            next
          }
          Lb <- L_spde[b_row[keep], , drop = FALSE]
          loads_spatial <- any(is.finite(Lb) & Lb != 0)
          if (!loads_spatial) {
            next
          }
          m3_cells[[length(m3_cells) + 1L]] <- m3_row(b, "low_rank")
        }
      } else {
        log_tau_spde <- object$report$log_tau_spde
        if (is.numeric(log_tau_spde) && length(log_tau_spde) > 0L &&
            any(is.finite(log_tau_spde))) {
          for (b in unique(block)) {
            m3_cells[[length(m3_cells) + 1L]] <- m3_row(b, "diagonal")
          }
        }
      }
    }
  }
  m3_tab <- if (length(m3_cells) > 0L) do.call(rbind, m3_cells) else NULL

  if (is.null(tab) && is.null(m3_tab)) {
    return(NULL)
  }

  any_m1 <- !is.null(tab) && any(tab$m1)
  any_m2 <- !is.null(tab) && any(tab$m2)
  any_m3 <- !is.null(m3_tab) && any(m3_tab$m3)
  status <- if (any_m1 || any_m2 || any_m3) "WARN" else "PASS"
  arms <- c(
    if (any_m1) "variance collapse" else NULL,
    if (any_m2) "contrast rail" else NULL,
    if (any_m3) "spatial range collapse" else NULL
  )

  ## The worst cell drives the reported value/message, mirroring the
  ## binomial row's "worst trait" convention. M1+M2 share `tab`; M3 lives in
  ## its own table because it is keyed by block only, not block x tier.
  worst_line <- character(0)
  if (!is.null(tab)) {
    hit <- tab[tab$m1 | tab$m2, , drop = FALSE]
    src <- if (nrow(hit) > 0L) hit[1L, , drop = FALSE] else tab[1L, , drop = FALSE]
    worst_line <- c(worst_line, paste0(
      src$block, "@", src$tier, ": d=", src$d,
      "; min_contrast_var=", .gllvmTMB_fmt_num(src$min_contrast_var),
      "; max_rail_rho=", .gllvmTMB_fmt_num(src$max_rail_rho)
    ))
  }
  if (!is.null(m3_tab)) {
    hit3 <- m3_tab[m3_tab$m3, , drop = FALSE]
    src3 <- if (nrow(hit3) > 0L) hit3[1L, , drop = FALSE] else m3_tab[1L, , drop = FALSE]
    worst_line <- c(worst_line, paste0(
      src3$block, "@spatial: ", src3$metric, "=",
      .gllvmTMB_fmt_num(src3$value)
    ))
  }

  msg <- if (identical(status, "PASS")) {
    "multinomial K-1 contrast pseudo-trait degeneracy screen"
  } else {
    paste0(
      "multinomial contrast degeneracy detected (arms: ",
      paste(arms, collapse = ","), ")"
    )
  }
  action <- if (identical(status, "PASS")) {
    "none"
  } else {
    parts <- character(0)
    if (any_m1) {
      ## House wording (shared with the near-zero-psi row): a true-zero
      ## variance fit fires M1 by design, so the action must not assert
      ## pathology outright.
      parts <- c(
        parts,
        "check whether the component is intentionally mapped off, boundary-pinned, or genuinely collapsed"
      )
    }
    if (any_m2) {
      parts <- c(
        parts,
        "a rail (|rho| near 1) between two contrasts of the same response suggests the fitted rank is not supported by these K-1 contrasts; compare a lower rank or re-check baseline-category coding"
      )
    }
    if (any_m3) {
      parts <- c(
        parts,
        "the spatial practical range is small relative to the coordinate domain; check mesh resolution and whether the spatial term is identified for this response"
      )
    }
    paste(parts, collapse = "; ")
  }

  .gllvmTMB_check_row(
    "multinomial_contrast_degeneracy",
    status,
    paste(worst_line, collapse = "; "),
    paste0(
      "variance <= ", multinomial_collapse_floor,
      " (absolute) or sibling ratio < ", multinomial_collapse_rel_thresh,
      " (relative); rail |rho| >= ", multinomial_rail_thresh,
      " at tier rank d >= 2; spatial range/domain (or absolute range) < ",
      multinomial_range_collapse_thresh
    ),
    msg,
    action
  )
}

## Per-trait fitted cutpoint span (`max(tau) - min(tau)` over the free
## cutpoints `tau_2 .. tau_{K-1}`; `tau_1 = 0` is fixed by the Hadfield
## convention and is not itself a free parameter) for the O2-variant
## calibration statistic in `.gllvmTMB_ordinal_degeneracy_row()`. Mirrors the
## `n_ordinal_cuts_per_trait` / `ordinal_offset_per_trait` packing that
## `extract_cutpoints()` (`R/extract-cutpoints.R`) already uses. Returns a
## named numeric vector (names = trait_id as character), `NA` for any trait
## with fewer than one free cutpoint (`K = 2`, no free cutpoint under the
## Hadfield convention) or where the packing metadata is unreachable (e.g. a
## hand-built fixture without it) -- fails closed rather than dividing by
## zero; callers must not treat a `0`-length span as "no spread", only as
## "undefined".
.gllvmTMB_ordinal_cutpoint_span_by_trait <- function(object, ids) {
  out <- rep(NA_real_, length(ids))
  names(out) <- as.character(ids)
  tmb <- object$tmb_data
  n_cuts_pt <- tmb$n_ordinal_cuts_per_trait
  off_pt <- tmb$ordinal_offset_per_trait
  taus <- object$report$ordinal_cutpoints
  if (is.null(n_cuts_pt) || is.null(off_pt) || is.null(taus)) {
    return(out)
  }
  n_cuts_pt <- as.integer(n_cuts_pt)
  off_pt <- as.integer(off_pt)
  taus <- as.numeric(taus)
  for (id in ids) {
    if (id > length(n_cuts_pt) || id > length(off_pt)) {
      next
    }
    nk <- n_cuts_pt[id]
    if (!is.finite(nk) || nk < 1L) {
      next
    }
    base <- off_pt[id]
    idx <- base + seq_len(nk)
    if (any(idx > length(taus))) {
      next
    }
    tk <- taus[idx]
    if (length(tk) > 0L && all(is.finite(tk))) {
      out[[as.character(id)]] <- max(tk) - min(tk)
    }
  }
  out
}

#' Ordinal-probit loading degeneracy screen
#'
#' `ordinal_probit()` does not include the automatic Psi component, so a
#' pure-ordinal fit has no `report$sd_B` and the `near_zero_psi_*` checks
#' in [check_gllvmTMB()] are unavailable. These two loading arms are
#' available when a user supplies finite thresholds; both are disarmed by
#' default because the completed calibration did not identify a threshold
#' that met its targets. They address the earlier detector-coverage gap
#' (`ordinal_probit` had zero detector coverage, 239/239 fits unflagged,
#' where the binomial screen caught 272/272).
#'
#' A mechanism probe completed on 2026-08-17 measured the cause of 24 degenerate ordinal
#' fits over a 60-fit grid and found **category-level separation, not link
#' saturation**: `gll_log_pnorm_diff`'s cutpoint-underflow condition (both
#' bracketing cutpoints more than 8.2924 from `eta` on the same side) never
#' fired on any observed row of any degenerate fit (flat-row share exactly
#' 0/24 fits), while dichotomising every degenerate fit's response to binary
#' at the middle cutpoint and refitting as `binomial(link = "probit")` fired
#' the package's EXISTING `binomial_prevalence_loading` detector on 24/24
#' refits. **A flat-fit/saturation arm therefore has no empirical basis in
#' this probe and is deliberately not built here.** This row is instead
#' modeled directly on `.gllvmTMB_binomial_prevalence_loading_row()`'s
#' loading arms, because the probe found the pathology concentrated in a
#' single trait's loading column (worked example: one trait's loading 44.2
#' against a true `max|Lambda| = 4.79` while sibling traits stayed near
#' truth) -- the same per-trait quasi-separation geometry, not a
#' cutpoint-arithmetic artifact.
#'
#' Two arms, both loading-only. Unlike the binomial row there is no
#' prevalence/saturation conjunct: an ordinal trait has no single Bernoulli
#' "prevalence" to test against, and the probe found no evidence that an
#' extreme-category-prevalence conjunct would add sensitivity here; if the
#' detector-S2 calibration campaign shows otherwise, one can be added later.
#'   - **O1 (`runaway_loading`)**: `relative_loading` (a trait's largest
#'     loading divided by the typical loading among the OTHER ordinal
#'     traits, via `.gllvmTMB_max_loading_by_trait(object, reference_traits =
#'     <ordinal trait ids>)` -- the family-scoped denominator, so a
#'     gaussian/binomial partner trait can neither mask nor manufacture an
#'     ordinal runaway) at or above `ordinal_loading_runaway_thresh`.
#'   - **O2 (`extreme_magnitude`)**: `max_loading_unit` (unit tiers ONLY --
#'     never the SPDE tier; see `.gllvmTMB_max_loading_by_trait()`'s own
#'     comment on the `sqrt(4*pi)*kappa` normalisation hazard, measured at
#'     6.5e6 against 66 on the unit tier of the same fit) at or above
#'     `ordinal_loading_absolute_thresh`. This is scale-free for
#'     `ordinal_probit` by the same argument that justifies binomial's
#'     absolute arm: the probit-liability residual variance is EXACTLY 1
#'     under the probit threshold convention (`sigma_d^2 = 1` is fixed,
#'     with no free scale parameter), so a loading is the trait's latent SD
#'     in liability units.
#'
#' `ordinal_loading_absolute_thresh` (O2) defaults to 30 (#897);
#' `ordinal_loading_runaway_thresh` (O1) stays disarmed at `Inf`. The
#' pre-registered 315-fit calibration scored false positives by DESIGN ARM, so
#' a fit from the `healthy` arm that itself ran away counted as a false alarm,
#' and found no threshold meeting its targets. Scored per fit instead, against
#' that fit's own `rel_frob > 10` truth, the same recorded fits and two further
#' sets give (O2, `max_loading_unit`; sensitivity = degenerate fits flagged,
#' false positive = fits with `rel_frob <= 10` flagged):
#'
#' | threshold | 315-fit set | 380-fit set | 240 fresh-seed fits |
#' |---|---|---|---|
#' | 20 | 91% / 12% | 94% / 8.3% | 97.5% / 0.8% |
#' | 30 | 67% / 4.2% | 78% / 4.4% | 81% / 0% |
#' | 40 | 60% / 0% | 63% / 2.9% | 63% / 0% |
#'
#' (sensitivity / false positive). The false positives at 30 and above are
#' the `transport` design, whose true loadings are themselves heterogeneous
#' and large, and a `sigma_lambda = 8` design; the fresh-seed set (probit
#' `sigma_lambda` 0.7 and 3, n = 100, seeds 3001-3120, run on Totoro
#' 2026-10-04 after the threshold was chosen from the first two sets) has none.
#' 30 is a loading standard deviation of 30 against a residual standard
#' deviation of 1 (communality above 0.998). It is a screen that misses
#' roughly a quarter of degenerate fits, not the 90% sensitivity the
#' pre-registration asked for; see the `ordinal_loading_absolute_thresh`
#' parameter for what it does not catch.
#'
#' A third statistic is computed and reported for follow-up calibration but
#' is **NOT** wired into `flag` or `status`: `cutpoint_span`
#' (a trait's fitted cutpoint span, `max(tau) - min(tau)` over its free
#' cutpoints `tau_2 .. tau_{K-1}`, via
#' `.gllvmTMB_ordinal_cutpoint_span_by_trait()`) and the derived
#' `loading_over_span` (`max_loading_unit / cutpoint_span`). Whether this
#' variant adds sensitivity beyond O1/O2, and whether the span itself is
#' confounded with the degeneracy label it would be screening for (a
#' precondition follow-up calibration must report before this variant
#' could ever ship), is exactly what follow-up calibration would assess.
#' `K = 2` traits
#' (no free cutpoint under the Hadfield `tau_1 = 0` convention) return `NA`
#' for `cutpoint_span` rather than dividing by zero, and `loading_over_span`
#' is `NA` wherever `cutpoint_span` is `NA` or non-positive.
#'
#' @param object A fit returned by [gllvmTMB()].
#' @param ordinal_loading_runaway_thresh Threshold on an ordinal trait's
#'   loading magnitude relative to the typical loading among the fit's OTHER
#'   ordinal traits (O1; family-scoped denominator, so a gaussian or binomial
#'   partner can neither mask nor manufacture an ordinal runaway). Default
#'   `Inf` — **DISARMED**, and deliberately so: see
#'   `ordinal_loading_absolute_thresh` for the calibration that could not
#'   find a defensible armed value.
#' @param ordinal_loading_absolute_thresh Threshold on an ordinal trait's
#'   largest unit-tier loading in liability units (O2). Unit tiers only —
#'   never the SPDE tier, whose loadings carry a different normalisation.
#'   Scale-free by construction: the probit-liability residual variance is
#'   exactly 1, so an ordinal loading IS the trait's latent SD in liability
#'   units. Default `30` (#897); `Inf` disables the arm.
#'
#'   A pre-registered 315-fit calibration (2026-08-17; four arms — degenerate,
#'   healthy, transport, mixed) could not find a threshold meeting its frozen
#'   targets (sensitivity >= 90% on the degenerate arm AND zero false
#'   positives across the healthy, transport and mixed arms combined) and the
#'   arms shipped disarmed. Measured under that rule: at a threshold of 6,
#'   sensitivity 100% but **39.2% false positives**; at 40, 80.5% and 11.0%;
#'   the first zero-FP point sat at 250, where sensitivity was 0%. That rule
#'   scored a design arm, not a fit, so a `healthy`-arm fit that itself ran
#'   away (`max_loading_unit` up to 216.9) counted as a false positive. The
#'   per-fit scoring in the roxygen block above is what the default of 30 rests
#'   on.
#'
#'   What the default does NOT catch: a degenerate fit whose largest unit-tier
#'   loading is below 30 (for example `rel_frob` 26.6 at `max_loading_unit`
#'   22.3 in the recorded fixture), a single over-large loading that is
#'   moderate in size, and anything on a structured tier (the absolute arm
#'   reads the unit tiers only). Convergence and `pdHess` do not help here:
#'   every one of the 240 fresh-seed fits, flagged or not, reported
#'   `convergence = 0`.
#'
#'   Two findings from that campaign are worth stating. First, borrowing
#'   binomial's own threshold of 6 would have shipped a screen with a ~39%
#'   false-alarm rate, similar to the problem previously observed for
#'   binomial (25%). Ordinal thresholds therefore need ordinal evidence rather
#'   than an inherited threshold.
#'   Second, the false alarms concentrate in designs with heterogeneous
#'   per-trait loading scales: an absolute liability-scale threshold cannot
#'   transport across them, because a legitimately large loading on a
#'   wide-cutpoint trait is indistinguishable from a runaway.
#'
#'   The row reports its statistics for every `ordinal_probit()` fit; set
#'   `ordinal_loading_absolute_thresh = Inf` to turn the absolute arm off.
#' @return A one-row data frame in the [check_gllvmTMB()] row shape, or
#'   `NULL` when the fit has no `ordinal_probit()` (family_id 14) trait.
#' @keywords internal
.gllvmTMB_ordinal_degeneracy_row <- function(
  object,
  ordinal_loading_runaway_thresh = Inf,
  ordinal_loading_absolute_thresh = 30
) {
  required <- c("family_id_vec", "trait_id")
  tmb <- .gllvmTMB_tmb_data_or_null(object, required)
  if (is.null(tmb)) {
    return(NULL)
  }

  family_id <- as.integer(tmb$family_id_vec)
  trait_id <- as.integer(tmb$trait_id) + 1L
  if (length(trait_id) != length(family_id)) {
    return(NULL)
  }
  ordinal_rows <- family_id == 14L
  if (!any(ordinal_rows)) {
    return(NULL)
  }

  ids <- sort(unique(trait_id[ordinal_rows]))
  trait_names <- .gllvmTMB_trait_names(object)
  loadings <- .gllvmTMB_max_loading_by_trait(object, reference_traits = ids)
  tab <- loadings[loadings$trait_id %in% ids, , drop = FALSE]
  if (nrow(tab) == 0L) {
    return(NULL)
  }

  span <- .gllvmTMB_ordinal_cutpoint_span_by_trait(object, ids)
  tab$cutpoint_span <- unname(span[as.character(tab$trait_id)])
  tab$loading_over_span <- ifelse(
    is.finite(tab$max_loading_unit) & is.finite(tab$cutpoint_span) &
      tab$cutpoint_span > 0,
    tab$max_loading_unit / tab$cutpoint_span,
    NA_real_
  )

  ## Same standalone-arm shape as binomial's `runaway_loading` /
  ## `extreme_magnitude` (no prevalence gate) -- see roxygen for why there is
  ## no ordinal analogue of `dominant_loading`.
  tab$runaway_loading <- is.finite(tab$relative_loading) &
    tab$relative_loading >= ordinal_loading_runaway_thresh
  tab$extreme_magnitude <- is.finite(tab$max_loading_unit) &
    tab$max_loading_unit >= ordinal_loading_absolute_thresh
  tab$flag <- tab$runaway_loading | tab$extreme_magnitude

  score <- ifelse(is.finite(tab$relative_loading), tab$relative_loading, -Inf) +
    ifelse(tab$flag, 1000, 0)
  best <- tab[which.max(score), , drop = FALSE]
  any_o1 <- any(tab$runaway_loading)
  any_o2 <- any(tab$extreme_magnitude)
  status <- if (any_o1 || any_o2) "WARN" else "PASS"
  arms <- c(if (any_o1) "O1" else NULL, if (any_o2) "O2" else NULL)

  msg <- if (!identical(status, "WARN")) {
    "ordinal-probit trait loading screen (O1 relative / O2 absolute liability-scale magnitude)"
  } else {
    paste0(
      "ordinal trait loading has run away from the rest (quasi-complete ",
      "category-level separation; arms: ",
      paste(arms, collapse = ","), ")"
    )
  }
  action <- if (!identical(status, "WARN")) {
    "none"
  } else {
    "treat the fit as unusable rather than interpreting it: a loading this large on a probit liability scale (residual SD 1) is the signature of category-level separation; try gllvmTMBcontrol(loading_ridge = 0.25) (0.25 to 0.5; larger tau shrinks less) to shrink runaway loadings, or gllvmTMBcontrol(integration = 'va') for latent(..., unique = FALSE) fits with at least 100 units and d <= 2 -- either makes the result a penalised (MAP) or variational estimate, so logLik(), AIC() and BIC() no longer apply to it"
  }

  .gllvmTMB_check_row(
    "ordinal_liability_loading",
    status,
    paste0(
      best$trait,
      " max_loading=", .gllvmTMB_fmt_num(best$max_loading),
      "; relative_loading=", .gllvmTMB_fmt_num(best$relative_loading),
      "; max_loading_unit=", .gllvmTMB_fmt_num(best$max_loading_unit),
      "; cutpoint_span=", .gllvmTMB_fmt_num(best$cutpoint_span)
    ),
    paste0(
      "relative_loading >= ", ordinal_loading_runaway_thresh,
      " (O1) or max_loading_unit >= ", ordinal_loading_absolute_thresh,
      " on the link scale (O2); the O1 default is Inf (disabled) and the O2 default is 30, a screen that misses roughly a quarter of degenerate fits"
    ),
    msg,
    action
  )
}

.gllvmTMB_sigma_eps_mapped_off <- function(object) {
  map <- object$tmb_obj$env$map
  if (is.null(map) || !"log_sigma_eps" %in% names(map)) {
    return(FALSE)
  }
  all(is.na(as.vector(map$log_sigma_eps)))
}

#' Check convergence, Hessian, gradients, and interval readiness
#'
#' Run `check_gllvmTMB()` right after fitting, before interpreting
#' confidence intervals or covariance summaries. It returns a stable
#' table of optimiser, gradient, Hessian, `sdreport()`, restart,
#' boundary, latent-identifiability, and binomial prevalence/loading
#' diagnostics. It is the machine-readable companion to
#' [gllvmTMB_diagnose()]: use this in simulations, tests, and reports
#' where parsing printed messages would be brittle.
#'
#' Scope: optimisation and inference-risk signals for fitted
#' models, including latent-axis rotation, weak-axis, near-zero
#' `psi`, residual-scale boundary flags, a binomial
#' near-constant/loading/saturation screen, and the intentional
#' `gllvmTMBcontrol(se = FALSE)` point-estimate path. The table
#' does not calibrate interval coverage, prove formal separation,
#' or prove the selected latent rank by itself. Target-explicit
#' known-DGP simulations will decide when broader interval or
#' rank-selection claims can move beyond diagnostic status.
#'
#' The `covariance_parameters_*` rows count the free parameters of a
#' `latent()`, `dep()` or phylogenetic term. A covariance matrix for `p` traits
#' has only `p(p + 1)/2` distinct entries, so a term with more parameters than
#' that cannot be determined by any amount of data. For example, four traits
#' with `latent(d = 2)` have 11 parameters for 10 entries. The covariance
#' itself can still be estimated, but its split into loadings and unique
#' variances cannot. A pass does not show that the model is well estimated.
#' Kernel, spatial, temporal and random-slope terms are not counted.
#'
#' For a Gaussian fit whose only random effect is one
#' `spatial_indep()` field, the `spatial_no_field_plateau` row
#' is `"FAIL"` when the range and field scales never left their starting
#' values and the field did not change the likelihood. The fit then has
#' `convergence_status = "not_converged"`. Rescale the response to a standard
#' deviation near 1 and refit before reading those estimates. If the rescaled
#' fit still reports no field, the data may contain no detectable field.
#' The row is not computed for other families or links, REML or adaptive
#' Gauss-Hermite fits, weighted or penalised fits, or models with more than
#' one spatial term or any other random effect.
#'
#' For an `ordinal_probit()` or `ordinal_logit()` trait whose response is a
#' factor with unused top levels, an `ordinal_unused_top_level_<trait>` row is
#' `"WARN"`. The fit has fewer categories than the factor declares and
#' estimates nothing for the unused levels, which no fitted parameter can
#' show. In wide [traits()] data, `droplevels()` on the trait's own column
#' removes them. In long data it does so only if no other trait uses them;
#' otherwise supply integer codes 1 to K or keep the data as they are. The row
#' is not available for integer-coded responses, which do
#' not say how many categories were intended.
#'
#' A `WARN` row, including `pdHess = FALSE`, means that Wald standard
#' errors or curvature-based inference need more care; it is not by
#' itself proof that the fitted mean, likelihood, or rotation-invariant
#' covariance summaries are unusable.
#'
#' @param object A fit returned by [gllvmTMB()].
#' @param gradient_thresh Maximum allowed absolute gradient component.
#'   Default 0.01.
#' @param se_thresh Threshold above which a fixed-effect standard error
#'   is flagged as weakly identified. Default 100.
#' @param weak_axis_thresh Minimum acceptable share of shared loading
#'   energy for a fitted latent axis. Default 0.05.
#' @param psi_thresh Threshold below which a fitted per-trait `psi`
#'   standard deviation is flagged as near zero. Default 0.0001.
#' @param psi_rel_thresh Threshold on the ratio of the smallest to the
#'   largest fitted per-trait `psi` standard deviation, below which the
#'   smallest is flagged as collapsed relative to its siblings. This
#'   catches boundary-pinned (Heywood) components whose absolute standard
#'   deviation still clears `psi_thresh`: `psi` is estimated on the log
#'   scale, so a component at the boundary is an interior point of the
#'   transformed space and `pdHess` stays positive definite there.
#'   Needs at least two components. Default 0.01, raised from 0.001 on
#'   measured evidence: across 360 gaussian and Poisson fits with a
#'   deliberately over-specified latent rank, 58% drove a unique standard
#'   deviation below a tenth of its true value while reporting
#'   `convergence = 0` (208 of 209) and `pdHess = TRUE` (190 of 209). At
#'   0.001 the row reported 73.7% of those; at 0.01 it reports 96.2%. The
#'   false-positive rate is zero at both, measured on 151 healthy fits and
#'   again on 359 healthy fits whose *true* unique variances differ by up
#'   to a factor of 1000 — the case that decides transport, since a small
#'   ratio is then correct rather than pathological. Looser thresholds do
#'   not transport: 0.1 reaches full sensitivity but flags 19% of those
#'   healthy heterogeneous fits.
#' @param sigma_eps_thresh Threshold below which an estimated residual
#'   `sigma_eps` is flagged as near boundary. Default 0.0001.
#' @param cross_loading_thresh Minimum median trait dominance on a
#'   single latent axis before a multi-axis loading matrix is treated as
#'   block-structured enough for direct interpretation. Default 0.6.
#' @param binary_prevalence_thresh Prevalence at or beyond which a
#'   binomial trait is treated as near-constant. Default 0.9.
#' @param binary_saturation_prob_thresh Response-scale fitted probability
#'   threshold for saturation in binomial traits. Default 0.99.
#' @param binary_saturation_share_thresh Minimum share of saturated
#'   fitted probabilities before a binomial trait is flagged. Default
#'   0.5.
#' @param loading_relative_thresh Threshold for the largest trait loading
#'   relative to the typical fitted loading size. At this level the
#'   loading is only reported alongside an extreme prevalence, because a
#'   sparse but genuine loading structure reaches it on healthy fits.
#'   Default 8.
#' @param loading_runaway_thresh Threshold for the largest trait loading,
#'   relative to the typical fitted loading size, at which the loading is
#'   reported on its own without requiring an extreme prevalence. This
#'   catches an improper solution (Heywood case) from quasi-complete
#'   separation, which runs a loading away while the trait's marginal
#'   prevalence stays unremarkable. Default 25, calibrated on 6,824
#'   simulated **single-family binomial** fits: no healthy fit reached it
#'   (the largest was 12.1), while it reported 96.3% of fits whose
#'   implied covariance was wrong by a factor of five or more. Two limits
#'   on that calibration are worth knowing. It has not been measured on
#'   mixed-family fits, and it would not transport to another family on
#'   its own, because a sparse but genuine loading structure pushes the
#'   ratio much higher there. The typical loading size is therefore taken
#'   over the binomial traits alone, so that a trait from another family
#'   cannot set the scale this threshold is judged against.
#' @param loading_absolute_thresh Threshold on the largest trait loading
#'   itself, on the link scale, at which it is reported regardless of the
#'   other traits. A ratio cannot see a loading matrix inflated as a
#'   whole, because scaling every loading leaves every ratio unchanged;
#'   this supplies the absolute reference the ratio lacks. It is
#'   meaningful because the latent scores are standard normal by
#'   identification, so a binomial loading is the trait's latent standard
#'   deviation in link units: a value of this size already implies a
#'   fitted probability indistinguishable from 0 or 1 across an ordinary
#'   swing of the axis. Default 8, raised from 6 after the
#'   earlier calibration pool (3,944 simulated binomial fits, no healthy
#'   fit above 3.99) turned out to be unrepresentative: its true loading
#'   scale never reached the regime where this arm misfires. A second pool
#'   built specifically to cross `sigma_lambda in c(0.7, 3.0)` (928 healthy
#'   / 272 degenerate binomial-probit fits) -- 3.0 chosen to probe the
#'   `aghq_ridge` ridge-failure regime, not argued for realism --
#'   measured this arm as the SOLE source of every false positive found
#'   (232/928 at threshold 6, all attributable to this arm alone). Raising
#'   the threshold to 8 lowers the false-positive rate on that pool from
#'   0.2500 to 0.1552 while sensitivity on its degenerate fits falls only
#'   from 1.0000 to 0.9963 (one additional missed fit out of 272). This is
#'   an interim improvement, not a fix. The arm is regime/effect-size
#'   dependent, not response-scale dependent (probit fixes the residual
#'   variance at 1, so there is no free response scale here for a
#'   `tau * sd(y)`-style rescale to absorb): false-positive rate 3.85% at
#'   a mild true loading scale of `sigma_lambda = 0.7` versus 49.08% at
#'   `sigma_lambda = 3.0`, so no fixed constant is correct across loading
#'   scales, and this default should not be read as calibrated against
#'   that regime. `aghq_ridge = 2` reduces but does not remove the problem
#'   (46.0% -> 13.5% false positives at `sigma_lambda = 3.0`). Being a
#'   link-scale quantity it does not transport to families whose response
#'   scale is arbitrary, which is why this row is binomial-only. This gate
#'   applies to every link (`family_id == 1L`), but the calibration above
#'   is probit-only. No logit evidence exists in the calibration pool, so
#'   this false-positive rate should not be transported to logit fits.
#' @param multinomial_collapse_floor Absolute floor on a `multinomial()`
#'   contrast's fitted loading energy
#'   (`rowSums(Lambda^2)`), at or below which it is a collapsed contrast.
#'   Default `1e-10`. Evidence is limited to the tested model designs:
#'   7/20 simulated `phylo_indep()` fits had loading energy at
#'   or below `1e-9`, every one reporting `convergence = 0` and a
#'   positive-definite Hessian. Check whether a flagged component was
#'   intentionally fixed at zero or whether its variance has collapsed.
#' @param multinomial_collapse_rel_thresh Threshold on the ratio of the
#'   smallest to the largest fitted contrast loading energy within one
#'   `multinomial()` response's K-1 contrasts, below which the smallest is
#'   flagged as collapsed relative to the others. Default `Inf` (disabled).
#'   These contrasts share a baseline category and have `pi^2/6` error
#'   covariance, so the threshold for independent components
#'   (`psi_rel_thresh`) cannot be assumed to apply. A reliable relative
#'   cutoff has not been established; inspect the contrast variances before
#'   choosing a finite threshold for your model.
#' @param multinomial_rail_thresh Threshold on the largest absolute
#'   off-diagonal correlation of the implied contrast-level covariance
#'   within one `multinomial()` response's contrasts, at or above which two
#'   contrasts are flagged as nearly perfectly correlated. Only evaluated at tiers with
#'   rank `d >= 2` -- at `d = 1` every healthy fit reaches `|rho| = 1`
#'   exactly by row proportionality. Default `0.99`; 8/20 simulated fits
#'   in the tested design reached or exceeded it. Performance in other
#'   designs may differ. If flagged, compare a lower rank and check the
#'   baseline-category coding.
#' @param multinomial_range_collapse_thresh Threshold on the fitted spatial
#'   practical range (`sqrt(8) / kappa`) relative to the coordinate-domain
#'   diameter (when the fit's mesh coordinates are reachable), or on the
#'   practical range itself in absolute coordinate units (the fallback when
#'   they are not), below which a `multinomial()` response's spatial
#'   field is reported as collapsed. Default `0.02`; collapsed ratios in
#'   the tested design ranged from 7e-5 to 3.4e-4. Performance in other
#'   designs may differ. Check mesh resolution and whether the data support
#'   estimating a spatial range for this response.
#' @param ordinal_loading_runaway_thresh Threshold on an `ordinal_probit()`
#'   trait's largest loading relative to the typical loading among
#'   the other ordinal traits, at or above which the loading is reported on
#'   its own. Default `Inf` (disabled): the tested loading thresholds could
#'   not reliably distinguish poorly identified fits from healthy fits.
#'   Inspect the reported loadings and category frequencies; a large loading
#'   alone is not evidence of a failed fit.
#' @param ordinal_loading_absolute_thresh Threshold on an `ordinal_probit()`
#'   trait's largest loading on the link (liability) scale, unit tiers only,
#'   at or above which it is reported regardless of the other traits.
#'   Meaningful because the probit-liability residual variance is exactly 1
#'   under the Wright/Falconer/Hadfield threshold convention, so a loading
#'   is the trait's latent standard deviation in liability units, mirroring
#'   `loading_absolute_thresh`'s binomial justification. Default `30`. At that
#'   value the screen flagged 0 of 122 fresh-seed fits whose covariance
#'   was recovered (within a relative Frobenius error of 10) and 81% of the
#'   degenerate ones, in a simulation with `n = 100`, four traits and two
#'   latent variables; it misses degenerate fits whose largest loading is
#'   below 30, and healthy fits with genuinely heterogeneous loading scales
#'   can exceed it. Use `Inf` to disable it.
#' @param phi_nbinom2_ceiling_thresh Numeric scalar. A negative-binomial dispersion
#'   estimate at or above this value is reported as a `boundary_phi_nbinom2_<trait>`
#'   warning: the trait has run to the Poisson limit (no overdispersion left to
#'   estimate), which usually means the data cannot separate dispersion from the
#'   zero-inflation or latent structure. Try a plain `poisson()` / `zi_poisson()` for
#'   that trait, or more sites.
#' @param phi_gamma_ceiling_thresh Numeric scalar. A Gamma (or `delta_gamma()`
#'   positive-part) shape estimate at or above this value is reported as a
#'   `boundary_phi_gamma_<trait>` warning: the trait's residual coefficient of
#'   variation has collapsed to about zero, a Heywood-type boundary.
#' @param phi_truncnb2_ceiling_thresh,phi_nbinom1_ceiling_thresh,phi_betabinom_ceiling_thresh
#'   Numeric scalars. A `truncated_nbinom2()`, `nbinom1()` or `betabinomial()`
#'   dispersion estimate at or above this value is reported as a
#'   `boundary_phi_truncnb2_<trait>`, `boundary_phi_nbinom1_<trait>` or
#'   `boundary_phi_betabinom_<trait>` warning. For the truncated NB2 and
#'   beta-binomial this is the Poisson / binomial limit, where the extra
#'   dispersion is no longer identified; for `nbinom1()` it is a degenerate
#'   heavy-tailed limit. The Poisson limit of `nbinom1()` is at the other end,
#'   a dispersion near zero; see `phi_nbinom1_floor_thresh`.
#' @param phi_nbinom1_floor_thresh Numeric scalar. An `nbinom1()` dispersion
#'   estimate at or below this value is reported as a
#'   `boundary_phi_nbinom1_<trait>` warning: the trait has run to the Poisson
#'   limit, because `Var(y) = mu * (1 + phi)` and `phi` near zero leaves no
#'   overdispersion beyond what any random effects in the model already carry.
#'   The data themselves can still be overdispersed. The standard error of
#'   `phi` is not usable there. Refitting that trait with `poisson()` and the
#'   same random effects gives essentially the same fit. Default `1e-3`, a variance
#'   within 0.1% of Poisson. In a simulation of 7200 trait fits without random
#'   effects (50, 200 or 1000 units; true `phi` of 0, 0.1, 0.5 or 2) no fit at
#'   or below `1e-3` gained more than 0.003 log-likelihood units over the
#'   Poisson fit, no trait with a true `phi` of 0.5 or more was flagged at 200
#'   or 1000 units, and every fit that gained nothing over Poisson was at or
#'   below `1e-3`. With a latent term the random effect can take up the
#'   overdispersion, so traits with a true `phi` of 0.5 to 2 are flagged fairly
#'   often (in the same study, at 200 units with
#'   `latent(d = 1, unique = FALSE)`, 28 of 60 fits of the high-mean trait at
#'   `phi` = 0.5). `nbinom1()` is the only family whose simpler model sits at a
#'   dispersion of zero; for the others it is the ceiling. The same value sets
#'   `fit$fit_health$convergence_status` to `"boundary"` at fit time.
#' @param df_student_ceiling_thresh Numeric scalar. A `student()` degrees-of-freedom
#'   estimate at or above this value is reported as a
#'   `boundary_df_student_<trait>` warning: the trait has run to the Gaussian
#'   limit, so the heavy tails are not identified. Use `gaussian()` for that
#'   trait, or fix `df`.
#' @param laplace_accuracy Logical. If `TRUE` (default), and the fit's only
#'   random effects are the `latent()` scores with `d <= 3`, the marginal
#'   log-likelihood is re-evaluated at the fitted parameters by adaptive
#'   Gauss-Hermite quadrature and compared with the Laplace value
#'   (`laplace_accuracy` row). Skipped for all-Gaussian fits, where Laplace is
#'   exact, and reported as `INFO` (not evaluated) when rows x nodes exceeds
#'   2e7. Set to `FALSE` to skip the extra evaluation entirely.
#' @param laplace_accuracy_thresh Numeric scalar. The `laplace_accuracy` row
#'   warns when the Laplace logLik exceeds the quadrature logLik by more than
#'   this many log-likelihood units (an optimistic Laplace approximation, which
#'   biases logLik / AIC / likelihood-ratio comparisons toward that fit).
#' @return A data frame with columns `component`, `status`, `value`,
#'   `threshold`, `message`, and `action`. Status values are `"PASS"`,
#'   `"WARN"`, `"FAIL"`, or `"INFO"` (informational rows on MSPL and other
#'   routes where a check does not apply to the fitted estimator).
#' @export
#' @examples
#' set.seed(1)
#' # Eight traits on 100 units, each unit measured twice. Odd-numbered
#' # traits share one latent axis, even-numbered traits share the other.
#' # Repeat measurements let the model separate each trait's own
#' # unit-level variance (Psi) from measurement noise.
#' Lambda <- cbind(c(0.9, 0, 0.8, 0, 0.7, 0, 0.6, 0),
#'                 c(0, 0.9, 0, 0.8, 0, 0.7, 0, 0.6))
#' sim <- simulate_unit_trait(n_units = 100, n_obs_per_unit = 2,
#'                            n_traits = 8, Lambda_B = Lambda,
#'                            psi_B = 0.3, sigma2_eps = 0.3)
#' fit <- gllvmTMB(
#'   value ~ 0 + trait + latent(0 + trait | unit, d = 2, unique = TRUE),
#'   data = sim$data, trait = "trait", unit = "unit"
#' )
#'
#' # One row per check. The status column is PASS, WARN, FAIL or INFO.
#' chk <- check_gllvmTMB(fit)
#' chk[, c("component", "status", "value")]
#' table(chk$status)
#'
#' # Read the rows that did not pass, with the suggested action. With two
#' # latent axes the loadings are defined only up to a rotation, so a WARN
#' # on rotation_convention is expected here: interpret Sigma and the trait
#' # correlations, or rotate the loadings before comparing axes.
#' chk[chk$status != "PASS", c("component", "status", "message", "action")]
check_gllvmTMB <- function(
  object,
  gradient_thresh = 1e-2,
  se_thresh = 100,
  weak_axis_thresh = 0.05,
  psi_thresh = 1e-4,
  psi_rel_thresh = 1e-2,
  sigma_eps_thresh = 1e-4,
  cross_loading_thresh = 0.6,
  binary_prevalence_thresh = 0.9,
  binary_saturation_prob_thresh = 0.99,
  binary_saturation_share_thresh = 0.5,
  loading_relative_thresh = 8,
  loading_runaway_thresh = 25,
  loading_absolute_thresh = 8,
  multinomial_collapse_floor = 1e-10,
  multinomial_collapse_rel_thresh = Inf,
  multinomial_rail_thresh = 0.99,
  multinomial_range_collapse_thresh = 0.02,
  ordinal_loading_runaway_thresh = Inf,
  ordinal_loading_absolute_thresh = 30,
  ## R4 (2026-09-02 review): a per-trait NB2 dispersion (fid 5 nbinom2 OR
  ## fid 18 zi_nbinom2, which REUSES the same log_phi_nbinom2 vector) can
  ## run to the Poisson boundary (phi -> Inf) while reporting
  ## convergence = 0, a PD Hessian, and max_gradient well under threshold
  ## -- a small-sample identifiability collapse with NO existing detector
  ## (found on the zi_nbinom2 recovery DGP: phi_hat = 2.66e6 against a
  ## true phi = 6, zero non-PASS rows before this fix). Design 48's own
  ## STARTING-value clamp treats [0.01, 100] as the sane range (R/fit-
  ## multi.R's `.clamp_log_phi()`); two orders of magnitude beyond its
  ## upper bound is unambiguously a runaway, not a plausible large but
  ## real dispersion, hence 1e4.
  phi_nbinom2_ceiling_thresh = 1e4,
  phi_gamma_ceiling_thresh = 1e8,
  phi_truncnb2_ceiling_thresh = 1e4,
  phi_nbinom1_ceiling_thresh = 1e4,
  phi_nbinom1_floor_thresh = 1e-3,
  df_student_ceiling_thresh = 1e3,
  phi_betabinom_ceiling_thresh = 1e4,
  laplace_accuracy = TRUE,
  laplace_accuracy_thresh = 2
) {
  if (inherits(object, "gllvmTMB_julia")) {
    ## #1329: a Julia bridge fit IS returned by gllvmTMB(), but it carries no
    ## TMB objective, gradient, Hessian or sdreport, which every check here
    ## reads. Say so instead of claiming the fit is not a gllvmTMB() fit.
    cli::cli_abort(c(
      "{.fn check_gllvmTMB} is not available for {.code engine = \"julia\"} fits.",
      "i" = "Its checks read the TMB gradient, Hessian and standard errors, which a Julia bridge fit does not carry.",
      ">" = "Use {.code summary(fit)} for the Julia convergence flag and log-likelihood, and {.code residuals(fit, type = \"simulation_rank\")} for residual checks.",
      ">" = "Refit with {.code engine = \"tmb\"} to run {.fn check_gllvmTMB}."
    ), class = "gllvmTMB_julia_gate")
  }
  if (!inherits(object, "gllvmTMB_multi")) {
    .gllvmTMB_abort_not_multi_fit(object)
  }
  is_mspl <- .gllvmTMB_is_mspl(object)
  health <- object$fit_health %||% .gllvmTMB_build_fit_health(object)
  hessian_rank <- .gllvmTMB_hessian_rank(object)
  ## An AGHQ route that measured its own convergence is judged on that record;
  ## the Laplace-style rows below would read the wrong objective.
  aghq_record <- if (is_mspl) NULL else .aghq_measured_record(object)
  rows <- list(
    if (is.null(aghq_record)) .gllvmTMB_check_row(
      "optimizer_convergence",
      if (isTRUE(health$convergence == 0L)) "PASS" else "FAIL",
      health$convergence,
      "0",
      if (isTRUE(health$convergence == 0L)) {
        "optimizer reported convergence"
      } else {
        health$message %||% "optimizer did not report clean convergence"
      },
      "try multiple starts, stronger starts, rescaling, or an alternative optimizer"
    ) else .gllvmTMB_check_row(
      "optimizer_convergence",
      if (aghq_record$converged) "PASS" else "FAIL",
      health$convergence,
      "0",
      paste0("AGHQ record: ", aghq_record$stop_reason),
      "raise aghq, add traits or sites, lower the rank, or refit with gllvmTMBcontrol(aghq = FALSE)"
    ),
    if (is.null(aghq_record)) .gllvmTMB_check_row(
      "convergence_status",
      if (identical(health$convergence_status, "converged")) "PASS" else "WARN",
      health$convergence_status %||% NA_character_,
      "converged",
      "first match of not_converged, boundary, degenerate; a warning, not an error",
      "see fit$fit_health$boundary_params and the gradient, Hessian and boundary rows"
    ) else {
      ## AGHQ keeps its own optimiser verdict. A boundary or degenerate
      ## Hessian on that same fit is still reported: those checks are not
      ## part of the AGHQ stop reason.
      aghq_status <- if (!isTRUE(aghq_record$converged)) {
        "not_converged"
      } else if (health$convergence_status %in% c("boundary", "degenerate")) {
        health$convergence_status
      } else {
        "converged"
      }
      .gllvmTMB_check_row(
        "convergence_status",
        if (identical(aghq_status, "converged")) "PASS" else "WARN",
        aghq_status,
        "converged",
        "AGHQ stop reason, then boundary and Hessian status from fit_health",
        "see fit$aghq$stop_reason and fit$fit_health$boundary_params"
      )
    },
    .gllvmTMB_check_row(
      "max_gradient",
      if (
        is.finite(health$max_gradient) &&
          health$max_gradient < gradient_thresh
      ) {
        "PASS"
      } else {
        "WARN"
      },
      signif(health$max_gradient, 4),
      gradient_thresh,
      "largest absolute gradient component at the selected optimum",
      "tighten optimization, rescale predictors, or inspect weak components"
    ),
    .gllvmTMB_check_row(
      "sdreport",
      if (is_mspl) "INFO" else if (isTRUE(health$sdreport_ok)) "PASS" else "WARN",
      if (is_mspl) "withheld" else isTRUE(health$sdreport_ok),
      if (is_mspl) "not applicable" else TRUE,
      if (is_mspl) {
        "sdreport is deliberately withheld for the MSPL point-estimation surface"
      } else if (isTRUE(health$sdreport_ok)) {
        "sdreport available"
      } else {
        health$sdreport_error %||% "sdreport unavailable"
      },
      if (is_mspl) {
        "MSPL is point-only; inspect its stationarity and penalty provenance without requesting intervals"
      } else {
        "use point summaries cautiously and prefer profile/bootstrap intervals"
      }
    ),
    .gllvmTMB_check_row(
      "pd_hessian",
      if (is_mspl) "INFO" else if (isTRUE(health$pd_hessian)) "PASS" else "WARN",
      if (is_mspl) "withheld" else health$pd_hessian,
      if (is_mspl) "not applicable" else TRUE,
      if (is_mspl) {
        "curvature-based inference is outside the MSPL point-estimation contract"
      } else {
        "positive-definite Hessian for curvature-based inference"
      },
      if (is_mspl) {
        "check gradients, boundary behaviour, latent rank, and starts; MSPL curvature inference is withheld"
      } else {
        "check gradients, boundary variances, rank, starts, and profile/bootstrap targets"
      }
    ),
    .gllvmTMB_check_row(
      "hessian_rank",
      if (is_mspl) {
        "INFO"
      } else if (
        is.finite(hessian_rank$rank) &&
          is.finite(hessian_rank$dimension) &&
          hessian_rank$rank == hessian_rank$dimension
      ) {
        "PASS"
      } else {
        "WARN"
      },
      if (is_mspl) "withheld" else paste0(hessian_rank$rank, "/", hessian_rank$dimension),
      if (is_mspl) "not applicable" else "full rank",
      if (is_mspl) {
        "fixed-parameter covariance rank is not computed for an MSPL point estimate"
      } else {
        "rank of the fixed-parameter covariance matrix from sdreport"
      },
      if (is_mspl) {
        "use the retained latent-rank and stationarity diagnostics"
      } else {
        "treat rank loss as a Hessian/identifiability warning"
      }
    ),
    .gllvmTMB_check_row(
      "max_fixed_se",
      if (is_mspl) {
        "INFO"
      } else if (
        is.finite(health$max_fixed_se) &&
          health$max_fixed_se < se_thresh
      ) {
        "PASS"
      } else {
        "WARN"
      },
      if (is_mspl) "withheld" else signif(health$max_fixed_se, 4),
      if (is_mspl) "not applicable" else se_thresh,
      if (is_mspl) {
        "fixed-effect standard errors are outside the MSPL point-estimation contract"
      } else {
        "largest fixed-effect standard error"
      },
      if (is_mspl) {
        "inspect fixed-design separation, gradients, and point-estimate sensitivity"
      } else {
        "check collinearity, scaling, or weakly identified fixed effects"
      }
    )
  )

  for (tier in if (is_mspl) list() else .gllvmTMB_covariance_counts(object)) {
    too_many <- tier$parameters > tier$limit
    rows <- c(rows, list(.gllvmTMB_check_row(
      paste0("covariance_parameters_", tier$term),
      if (too_many) "WARN" else "PASS",
      tier$parameters,
      paste0("<= ", tier$limit),
      paste0(
        "free parameters of this covariance term",
        if (tier$residual) " and the residual variance", ", against the ",
        "number of distinct entries in its trait-by-trait covariance matrix",
        if (too_many) {
          "; different values of these parameters fit the data equally well"
        }
      ),
      if (!too_many) {
        "none needed; this count alone does not show that every parameter is well estimated"
      } else if (tier$residual) {
        "do not interpret the loadings, unique variances or residual variance separately; lower d, use unique = FALSE, or measure units more than once"
      } else {
        "do not interpret the loadings or unique variances separately; lower d, use unique = FALSE, or add traits"
      }
    )))
  }

  if (isTRUE(health$premature_termination)) {
    rows <- c(rows, list(.gllvmTMB_check_row(
      "premature_termination",
      "FAIL",
      signif(health$objective, 4),
      "> 2 iterations at a finite, plausible objective",
      "optimizer stopped after <= 2 iterations at a non-finite or astronomically large objective; the reported convergence code is not trustworthy",
      "treat the fit as failed; rescale the response/offset or try different starts"
    )))
  }

  if (isTRUE(health$spatial_no_field_plateau)) {
    rows <- c(rows, list(.gllvmTMB_check_row(
      "spatial_no_field_plateau",
      "FAIL",
      message = "The spatial scales stayed near their optimizer starts and the likelihood matches the fixed-effects-only reference.",
      action = "Rescale the Gaussian response to a standard deviation near 1 and refit before interpreting the range and field scales. If the result does not change, the data may contain no detectable spatial field."
    )))
  }

  ## #1330: recorded for zero-inflated fits only (see
  ## `.gllvmTMB_min_random_curvature()`); absent elsewhere, so no row.
  curv <- health$min_random_curvature %||% NA_real_
  if (length(curv) == 1L && is.finite(curv)) {
    curv_tol <- .gllvmTMB_zi_degenerate_curvature_tol
    rows <- c(rows, list(.gllvmTMB_check_row(
      "laplace_curvature",
      if (curv < curv_tol) "FAIL" else "PASS",
      signif(curv, 4),
      paste0(">= ", curv_tol),
      if (curv < curv_tol) {
        "a unit's latent-score curvature has collapsed; the Laplace log-likelihood is degenerate here, so the fit is an artefact of the approximation"
      } else {
        "smallest curvature of a unit's latent scores at the fit"
      },
      "treat the fit as failed; try a smaller d, the non-inflated count family, or fewer zero-inflated traits"
    )))
  }

  restart_history <- object$restart_history %||% data.frame()
  rows <- c(
    rows,
    list(
      .gllvmTMB_check_row(
        "restart_history",
        if (nrow(restart_history) > 0L) "PASS" else "WARN",
        nrow(restart_history),
        ">= 1",
        "number of optimizer starts recorded on the fit",
        "refit with current gllvmTMB if provenance is missing"
      ),
      if (isTRUE(object$aghq$used)) .gllvmTMB_check_row(
        "aghq_start",
        if (is.finite(object$aghq$start_used %||% NA_real_) &&
            isTRUE(object$aghq[["starts_agree"]] %||% TRUE)) "PASS" else "INFO",
        object$aghq$start_used %||% NA_integer_,
        "finite start id",
        paste0(sprintf("AGHQ start with the best final objective, of %s run",
                       object$aghq$n_starts %||% NA_integer_),
               .aghq_starts_note(object$aghq)),
        "restart_history above is the Laplace warm start, not the AGHQ start"
      ) else .gllvmTMB_check_row(
        "selected_restart",
        if (is.finite(health$selected_restart)) "PASS" else "WARN",
        health$selected_restart,
        "finite restart id",
        "restart selected by minimum objective",
        "inspect restart_history for competing likelihood basins"
      )
    )
  )

  flags <- health$boundary_flags %||% character(0)
  ## The cached fit-time flag uses the default Gamma ceiling; re-judge it at
  ## the caller's `phi_gamma_ceiling_thresh`.
  flags <- setdiff(flags, "boundary_phi_gamma")
  if (.gllvmTMB_gamma_shape_at_ceiling(object, phi_gamma_ceiling_thresh)) {
    flags <- c(flags, "boundary_phi_gamma")
  }
  ## Not in `boundary_flags`, which also decides the warm restart (#1831).
  slope_cor <- .gllvmTMB_slope_correlation_params(object)$name
  if (length(slope_cor) > 0L) {
    flags <- c(flags, paste0("boundary_", slope_cor))
  }
  heywood_tiers <- .gllvmTMB_heywood_uniqueness_tiers(object)
  for (tr in heywood_tiers) {
    bad <- tr$traits[tr$flagged]
    if (length(bad) > 0L) {
      flags <- c(flags, paste0("heywood_uniqueness_", tr$level, "_", bad))
    }
  }
  if (length(flags) == 0L) {
    rows <- c(
      rows,
      list(.gllvmTMB_check_row(
        "boundary_flags",
        "PASS",
        "none",
        "none",
        "no simple boundary flags detected",
        if (is_mspl) {
          "MSPL has no simple boundary flag; still inspect stationarity and latent-rank diagnostics"
        } else {
          "still inspect profile/bootstrap output for target-specific weakness"
        }
      ))
    )
  } else {
    for (flag in flags) {
      rows <- c(
        rows,
        list(.gllvmTMB_check_row(
          "boundary_flags",
          "WARN",
          flag,
          "none",
          "near-boundary loading or variance component detected",
          if (is.null(.aghq_measured_record(object))) {
            "consider lower rank, simpler covariance, or stronger starts"
          } else {
            "consider lower rank or simpler covariance"
          }
        ))
      )
    }
  }

  latent_specs <- .gllvmTMB_latent_specs(object)
  binomial_row <- .gllvmTMB_binomial_prevalence_loading_row(
    object,
    prevalence_thresh = binary_prevalence_thresh,
    saturation_prob_thresh = binary_saturation_prob_thresh,
    saturation_share_thresh = binary_saturation_share_thresh,
    loading_relative_thresh = loading_relative_thresh,
    loading_runaway_thresh = loading_runaway_thresh,
    loading_absolute_thresh = loading_absolute_thresh
  )
  binomial_warn <- !is.null(binomial_row) &&
    identical(binomial_row$status[[1L]], "WARN")
  binomial_runaway <- binomial_warn &&
    isTRUE(attr(binomial_row, "runaway_loading"))
  multinomial_row <- .gllvmTMB_multinomial_degeneracy_row(
    object,
    multinomial_collapse_floor = multinomial_collapse_floor,
    multinomial_collapse_rel_thresh = multinomial_collapse_rel_thresh,
    multinomial_rail_thresh = multinomial_rail_thresh,
    multinomial_range_collapse_thresh = multinomial_range_collapse_thresh
  )
  ordinal_row <- .gllvmTMB_ordinal_degeneracy_row(
    object,
    ordinal_loading_runaway_thresh = ordinal_loading_runaway_thresh,
    ordinal_loading_absolute_thresh = ordinal_loading_absolute_thresh
  )
  if (length(latent_specs) == 0L) {
    rows <- c(
      rows,
      list(.gllvmTMB_check_row(
        "rotation_convention",
        "PASS",
        "none",
        "none",
        "no fitted latent loading matrix detected",
        "no loading rotation diagnostic needed"
      ))
    )
  } else {
    rotation <- object$needs_rotation_advice %||% list()
    for (spec in latent_specs) {
      needs_rotation <- isTRUE(rotation[[spec$advice]])
      rows <- c(
        rows,
        list(.gllvmTMB_check_row(
          paste0("rotation_convention_", spec$level),
          if (needs_rotation) "WARN" else "PASS",
          if (needs_rotation) {
            "rotation_ambiguous"
          } else {
            "as_fit_lower_triangular"
          },
          "rotation-invariant Sigma for covariance interpretation",
          paste0(
            spec$lambda,
            if (needs_rotation) {
              " is identified up to rotation/sign convention"
            } else {
              " has an as-fit identification convention"
            }
          ),
          "use Sigma/correlations/communality for invariant summaries; rotate or constrain loadings before comparing axes"
        ))
      )

      ax <- .gllvmTMB_axis_summary(spec$matrix)
      rows <- c(
        rows,
        list(.gllvmTMB_check_row(
          paste0("weak_axis_", spec$level),
          if (
            is.finite(ax$min_axis_share) &&
              ax$min_axis_share >= weak_axis_thresh
          ) {
            "PASS"
          } else {
            "WARN"
          },
          paste0(
            "min=",
            .gllvmTMB_fmt_num(ax$min_axis_share),
            "; shares=",
            .gllvmTMB_fmt_num(ax$axis_share)
          ),
          weak_axis_thresh,
          paste0(spec$lambda, " column share of shared loading energy"),
          if (isTRUE(binomial_runaway)) {
            "if driven by a runaway trait loading, treat the fit as an improper solution rather than re-ranking it; otherwise compare lower ranks and use known-DGP simulations to evaluate the selection rule"
          } else if (isTRUE(binomial_warn)) {
            "if driven by a high-loading near-constant binary trait, check indicator coding; for ordinary between-unit latent loadings, compare a regularised refit with gllvmTMBcontrol(loading_ridge = 2); otherwise compare lower ranks and use known-DGP simulations to evaluate the selection rule"
          } else {
            "compare lower ranks, inspect fit stability, and avoid over-interpreting weak axes"
          }
        ))
      )

      if (ncol(spec$matrix) > 1L) {
        rows <- c(
          rows,
          list(.gllvmTMB_check_row(
            paste0("cross_loading_structure_", spec$level),
            if (
              is.finite(ax$median_trait_dominance) &&
                ax$median_trait_dominance >= cross_loading_thresh
            ) {
              "PASS"
            } else {
              "WARN"
            },
            .gllvmTMB_fmt_num(ax$median_trait_dominance),
            cross_loading_thresh,
            "median trait share carried by its dominant latent axis",
            "use varimax/promax rotation for interpretation if loadings are spread across axes"
          ))
        )
      }
    }
  }
  if (!is.null(binomial_row)) {
    rows <- c(rows, list(binomial_row))
  }
  if (!is.null(multinomial_row)) {
    rows <- c(rows, list(multinomial_row))
  }
  if (!is.null(ordinal_row)) {
    rows <- c(rows, list(ordinal_row))
  }
  ## Unused top level of a factor response (refs #1397). The fit has fewer
  ## categories than the response declares; no fitted parameter shows it, so
  ## the row reads what the fit recorded at fit time.
  unused_top <- object$ordinal_unused_top
  if (is.data.frame(unused_top)) {
    for (i in seq_len(nrow(unused_top))) {
      rows <- c(rows, list(.gllvmTMB_check_row(
        paste0("ordinal_unused_top_level_", unused_top$trait[[i]]),
        "WARN",
        paste0("unused: ", unused_top$unused[[i]], "; fitted K = ", unused_top$K[[i]]),
        "every level observed",
        "the response factor has top levels with no observations for this trait, so the fit has fewer categories than the factor declares and estimates nothing for them",
        "remove the unused levels with droplevels() on the trait's own column (wide data) or, if no other trait uses them, on the response (long data); otherwise supply integer codes 1 to K, or keep the data as they are; report that the top category was not observed; ignore this row if the trait has fewer categories by design"
      )))
    }
  }

  psi_specs <- c(
    unit = "sd_B",
    unit_obs = "sd_W",
    phylo = "sd_phy_diag",
    ## `"sd_spde"` was never a REPORTed name (src/gllvmTMB.cpp REPORTs
    ## `sd_spde_unique`, not `sd_spde`), so this row's `nm %in%
    ## names(object$report)` guard below always failed and produced zero
    ## `near_zero_psi_spatial` rows on every spatial fixture -- issue #1119.
    spatial = "sd_spde_unique"
  )
  for (level in names(psi_specs)) {
    nm <- psi_specs[[level]]
    if (!nm %in% names(object$report)) {
      next
    }
    ## `.gllvmTMB_estimable_components()` drops the mapped-off `sd_B` / `sd_W`
    ## placeholders (see its own comment above) before the finite filter, the
    ## minimum, and the sibling set passed to `.gllvmTMB_relative_collapse()`,
    ## so a deliberately-suppressed Psi does not read as a collapsed one.
    ## This screen and `.gllvmTMB_boundary_flags()` below share that FILTER
    ## on the same reported quantity, not the verdict: this loop's
    ## `psi_rel_thresh` (default 1e-2) and boundary_flags's `sd_rel_thresh`
    ## (default 1e-3) are deliberately different thresholds, so the same
    ## fit can PASS one screen and WARN the other.
    val <- .gllvmTMB_estimable_components(object, nm)
    val <- val[is.finite(val)]
    if (length(val) == 0L) {
      next
    }
    min_val <- min(abs(val))
    ## Absolute OR relative: a component orders of magnitude below its siblings
    ## is collapsed even when its absolute sd clears `psi_thresh`. See
    ## `.gllvmTMB_relative_collapse()` for why the absolute test alone cannot
    ## detect a Heywood case.
    relative_collapse <- .gllvmTMB_relative_collapse(val, psi_rel_thresh)
    passes <- is.finite(min_val) && min_val >= psi_thresh && !relative_collapse
    rows <- c(
      rows,
      list(.gllvmTMB_check_row(
        paste0("near_zero_psi_", level),
        if (passes) "PASS" else "WARN",
        .gllvmTMB_fmt_num(min_val, digits = 4L),
        paste0(psi_thresh, " absolute / ", psi_rel_thresh, " relative"),
        paste0(
          nm, " minimum fitted per-trait psi standard deviation",
          if (relative_collapse) {
            paste0(
              "; collapsed relative to the largest (ratio ",
              .gllvmTMB_fmt_num(min_val / max(abs(val)), digits = 4L),
              ")"
            )
          } else {
            ""
          }
        ),
        "check whether the trait-specific component is intentionally mapped off, boundary-pinned, or redundant"
      ))
    )
  }

  ## Gaussian latent Heywood / near-zero uniqueness rows (Refs #2289).
  for (tr in heywood_tiers) {
    bad <- tr$traits[tr$flagged]
    min_u <- min(tr$uniqueness)
    max_c2 <- max(tr$communality)
    if (length(bad) > 0L) {
      rows <- c(
        rows,
        list(.gllvmTMB_check_row(
          paste0("heywood_uniqueness_", tr$level),
          "WARN",
          sprintf("%s (%s)", .gllvmTMB_fmt_num(min_u, digits = 4L),
                  paste(bad, collapse = ", ")),
          ">= 0.001 (communality <= 0.999)",
          sprintf(
            paste0(
              "Heywood / near-zero uniqueness at %s level for Gaussian trait(s): %s ",
              "(min uniqueness = %s, max communality = %.5f); the latent factor ",
              "absorbs nearly all variance of those trait(s)"
            ),
            tr$level,
            paste(bad, collapse = ", "),
            .gllvmTMB_fmt_num(min_u, digits = 4L),
            max_c2
          ),
          "standardise or transform mixed-scale traits, refit with latent(..., unique = TRUE) for per-trait uniqueness, or reduce latent rank d"
        ))
      )
    } else {
      rows <- c(
        rows,
        list(.gllvmTMB_check_row(
          paste0("heywood_uniqueness_", tr$level),
          "PASS",
          .gllvmTMB_fmt_num(min_u, digits = 4L),
          ">= 0.001 (communality <= 0.999)",
          sprintf(
            "minimum Gaussian latent uniqueness at %s level (no Heywood boundary detected)",
            tr$level
          ),
          "none"
        ))
      )
    }
  }

  sigma_eps <- as.numeric(object$report$sigma_eps %||% numeric(0L))
  sigma_eps <- sigma_eps[is.finite(sigma_eps)]
  if (length(sigma_eps) > 0L) {
    mapped_off <- .gllvmTMB_sigma_eps_mapped_off(object)
    scale_names <- if (length(sigma_eps) >= 2L) {
      c("gaussian", "lognormal")
    } else "continuous"
    for (j in seq_along(sigma_eps)) {
      check_id <- if (length(sigma_eps) >= 2L) {
        paste0("boundary_sigma_eps_", scale_names[[j]])
      } else {
        "boundary_sigma_eps"
      }
      rows <- c(
        rows,
        list(.gllvmTMB_check_row(
          check_id,
          if (isTRUE(mapped_off) || sigma_eps[[j]] >= sigma_eps_thresh) {
            "PASS"
          } else {
            "WARN"
          },
          .gllvmTMB_fmt_num(sigma_eps[[j]], digits = 4L),
          sigma_eps_thresh,
          if (isTRUE(mapped_off)) {
            "sigma_eps is mapped off by the fitted model/family path"
          } else {
            paste0("estimated ", scale_names[[j]], " residual scale")
          },
          "if estimated near zero, check row-level unique terms or residual-scale identifiability"
        ))
      )
    }
  }

  ## Zero-inflated families (fid 17/18/19, Arc D): a boundary-pinned
  ## structural-zero probability means the mixture has effectively
  ## collapsed to its ordinary (zi -> 0) or all-structural (zi -> 1) limit,
  ## which is worth flagging the same way other boundary parameters are.
  zi_report <- as.numeric(object$report$zi %||% numeric(0L))
  fid_zi <- as.integer(object$tmb_data$family_id_vec %||% integer(0L))
  tid_zi <- as.integer(object$tmb_data$trait_id %||% integer(0L))
  zi_traits <- if (length(fid_zi) && length(tid_zi) == length(fid_zi)) {
    sort(unique(tid_zi[fid_zi %in% c(17L, 18L, 19L, 23L)]))
  } else {
    integer(0L)
  }
  if (length(zi_traits) > 0L && length(zi_report) >= max(zi_traits) + 1L) {
    trait_names_zi <- .gllvmTMB_trait_names(object)
    for (t in zi_traits) {
      zi_t <- zi_report[t + 1L]
      status_zi <- if (!is.finite(zi_t)) {
        "WARN"
      } else if (zi_t < 0.01 || zi_t > 0.95) {
        "WARN"
      } else {
        "PASS"
      }
      rows <- c(
        rows,
        list(.gllvmTMB_check_row(
          paste0("boundary_zi_", .gllvmTMB_trait_label(trait_names_zi, t + 1L)),
          status_zi,
          .gllvmTMB_fmt_num(zi_t, digits = 4L),
          "0.01 / 0.95",
          if (!is.finite(zi_t)) {
            "zi (structural-zero probability) is not finite"
          } else if (zi_t < 0.01) {
            "zi has collapsed toward 0: the fit is indistinguishable from the underlying family without the extra-zero component"
          } else if (zi_t > 0.95) {
            "zi has run toward 1: almost every observation is being explained as a structural zero"
          } else {
            "zi (structural-zero probability) is within the interior of (0, 1)"
          },
          "if pinned at a boundary, consider the plain (non-zi) family, or check for a data-entry issue producing excess zeros"
        ))
      )
    }
  }

  ## NB2 dispersion boundary (fid 5 nbinom2 and fid 18 zi_nbinom2 share
  ## log_phi_nbinom2, R4 above): flag any trait whose ESTIMATED phi (not
  ## masked off, i.e. the trait actually uses one of those two families)
  ## sits at or above the numerical ceiling.
  phi_nbinom2_report <- as.numeric(object$report$phi_nbinom2 %||% numeric(0L))
  fid_phi <- as.integer(object$tmb_data$family_id_vec %||% integer(0L))
  tid_phi <- as.integer(object$tmb_data$trait_id %||% integer(0L))
  phi_nbinom2_traits <- if (length(fid_phi) && length(tid_phi) == length(fid_phi)) {
    sort(unique(tid_phi[fid_phi %in% c(5L, 18L)]))
  } else {
    integer(0L)
  }
  if (length(phi_nbinom2_traits) > 0L &&
      length(phi_nbinom2_report) >= max(phi_nbinom2_traits) + 1L) {
    trait_names_phi <- .gllvmTMB_trait_names(object)
    for (t in phi_nbinom2_traits) {
      phi_t <- phi_nbinom2_report[t + 1L]
      status_phi <- if (!is.finite(phi_t) || phi_t >= phi_nbinom2_ceiling_thresh) {
        "WARN"
      } else {
        "PASS"
      }
      rows <- c(
        rows,
        list(.gllvmTMB_check_row(
          paste0("boundary_phi_nbinom2_", .gllvmTMB_trait_label(trait_names_phi, t + 1L)),
          status_phi,
          .gllvmTMB_fmt_num(phi_t, digits = 4L),
          phi_nbinom2_ceiling_thresh,
          if (!is.finite(phi_t)) {
            "NB2 dispersion (phi) is not finite"
          } else if (phi_t >= phi_nbinom2_ceiling_thresh) {
            "phi has run to the numerical ceiling: the fit is indistinguishable from the Poisson limit (phi -> Inf) for this trait"
          } else {
            "NB2 dispersion (phi) is within the sane range"
          },
          "if phi is at the ceiling, the NB2 overdispersion is not identified for this trait at this sample size; consider poisson()/zi_poisson() instead, or more data"
        ))
      )
    }
  }

  ## Gamma shape boundary (#1377): fid 4 Gamma and the fid 13 delta_gamma
  ## positive part. A shape at the ceiling is a trait whose residual CV has
  ## collapsed (a Gamma Heywood case); before the stable density it was also
  ## where floating-point cancellation turned the logLik into +1e16.
  gamma_shapes <- tryCatch(.gllvmTMB_gamma_shapes(object), error = function(e) numeric(0L))
  for (nm in names(gamma_shapes)) {
    k_t <- gamma_shapes[[nm]]
    at_ceiling <- !is.finite(k_t) || k_t >= phi_gamma_ceiling_thresh
    rows <- c(rows, list(.gllvmTMB_check_row(
      paste0("boundary_phi_gamma_", nm),
      if (at_ceiling) "WARN" else "PASS",
      .gllvmTMB_fmt_num(k_t, digits = 4L),
      phi_gamma_ceiling_thresh,
      if (at_ceiling) {
        "Gamma shape has run to the boundary: this trait's residual coefficient of variation is ~0 (a Heywood-type case), so its dispersion is not identified"
      } else {
        "Gamma shape is within the sane range"
      },
      "compare with n_init restarts; if the shape stays at the ceiling, the latent factor is absorbing this trait completely -- consider lognormal(), fewer latent dimensions, or more data"
    )))
  }

  ## Dispersion / df ceilings for the four families that had no row (#1486):
  ## truncated_nbinom2 phi (fid 11), nbinom1 phi (fid 15), Student df (fid 9)
  ## and beta-binomial phi (fid 8). The #1479 kernels are finite at the
  ## Poisson / normal / binomial limits, so a fit can now converge with the
  ## parameter at its ceiling and every other row printing PASS.
  fid_ceil <- as.integer(object$tmb_data$family_id_vec %||% integer(0L))
  tid_ceil <- as.integer(object$tmb_data$trait_id %||% integer(0L))
  ceil_specs <- list(
    list(
      fid = 11L, report = "phi_truncnb2", prefix = "boundary_phi_truncnb2_",
      thresh = phi_truncnb2_ceiling_thresh,
      what = "truncated NB2 dispersion (phi)",
      limit = "the zero-truncated Poisson limit (phi -> Inf)",
      action = "if phi is at the ceiling, the overdispersion is not identified for this trait at this sample size; consider truncated_poisson() instead, or more data"
    ),
    list(
      fid = 15L, report = "phi_nbinom1", prefix = "boundary_phi_nbinom1_",
      thresh = phi_nbinom1_ceiling_thresh,
      floor = phi_nbinom1_floor_thresh,
      what = "NB1 dispersion (phi)",
      limit = "a degenerate heavy-tailed limit (NB size mu / phi -> 0)",
      floor_limit = "the Poisson limit (phi -> 0)",
      action = "if phi is at the ceiling, the NB1 variance Var(y) = mu * (1 + phi) is not identified for this trait; consider nbinom2(), or check for outliers and a misspecified mean",
      floor_action = "phi is at zero: this trait shows no overdispersion beyond what any random effects in the model already carry; refitting it with poisson() and the same random effects gives essentially the same fit; do not read the standard error of phi"
    ),
    list(
      fid = 9L, report = "df_student", prefix = "boundary_df_student_",
      thresh = df_student_ceiling_thresh,
      what = "Student-t degrees of freedom (df)",
      limit = "the Gaussian limit (df -> Inf)",
      action = "if df is at the ceiling, the tails are not heavier than Gaussian for this trait; consider gaussian(), or fix df with student(df = )"
    ),
    list(
      fid = 8L, report = "phi_betabinom", prefix = "boundary_phi_betabinom_",
      thresh = phi_betabinom_ceiling_thresh,
      what = "beta-binomial precision (phi)",
      limit = "the binomial limit (phi -> Inf)",
      action = "if phi is at the ceiling, the extra-binomial variation is not identified for this trait at this sample size; consider binomial(), or more data"
    )
  )
  if (length(fid_ceil) && length(tid_ceil) == length(fid_ceil)) {
    trait_names_ceil <- .gllvmTMB_trait_names(object)
    for (sp in ceil_specs) {
      vals <- as.numeric(object$report[[sp$report]] %||% numeric(0L))
      traits <- sort(unique(tid_ceil[fid_ceil == sp$fid]))
      if (!length(traits) || length(vals) < max(traits) + 1L) next
      for (t in traits) {
        v_t <- vals[t + 1L]
        at_ceiling <- !is.finite(v_t) || v_t >= sp$thresh
        ## Lower limit, only where the spec has one (nbinom1: phi -> 0 is
        ## Poisson).
        at_floor <- !at_ceiling && !is.null(sp$floor) && v_t <= sp$floor
        rows <- c(rows, list(.gllvmTMB_check_row(
          paste0(sp$prefix, .gllvmTMB_trait_label(trait_names_ceil, t + 1L)),
          if (at_ceiling || at_floor) "WARN" else "PASS",
          .gllvmTMB_fmt_num(v_t, digits = 4L),
          if (at_floor) sp$floor else sp$thresh,
          if (!is.finite(v_t)) {
            paste(sp$what, "is not finite")
          } else if (at_ceiling) {
            paste0(sp$what, " has run to the numerical ceiling: the fit is indistinguishable from ",
                   sp$limit, " for this trait")
          } else if (at_floor) {
            paste0(sp$what, " has run to zero: the fit is indistinguishable from ",
                   sp$floor_limit, " for this trait")
          } else {
            paste(sp$what, "is within the sane range")
          },
          if (at_floor) sp$floor_action else sp$action
        )))
      }
    }
  }

  ## boundary_flags summary (#1351): the row above reads the cached fit-time
  ## flags, which do not include the per-trait dispersion ceilings judged at
  ## the caller's thresholds. When it still says PASS "none" but a
  ## boundary_phi_* row WARNs, the table contradicts itself; derive the summary
  ## from those rows. Check layer only: fit_health and restart acceptance are
  ## untouched.
  phi_idx <- which(vapply(
    rows,
    function(r) startsWith(r$component[[1L]], "boundary_phi_") &&
      identical(r$status[[1L]], "WARN"),
    logical(1L)
  ))
  bf_idx <- which(vapply(
    rows,
    function(r) identical(r$component[[1L]], "boundary_flags") &&
      identical(r$status[[1L]], "PASS"),
    logical(1L)
  ))
  if (length(phi_idx) > 0L && length(bf_idx) > 0L) {
    rows[[bf_idx[[1L]]]] <- .gllvmTMB_check_row(
      "boundary_flags",
      "WARN",
      paste(vapply(rows[phi_idx], function(r) r$component[[1L]], character(1L)),
            collapse = ", "),
      "none",
      "a dispersion parameter has run to its numerical limit (see the boundary_phi_* rows)",
      "see the boundary_phi_* rows for the per-trait action; the dispersion is not identified for those traits at this sample size"
    )
  }

  ## Laplace accuracy (#1389): the fitted logLik is a Laplace approximation;
  ## evaluate the marginal likelihood by adaptive Gauss-Hermite quadrature at
  ## the SAME parameters and warn when Laplace is optimistic.
  if (isTRUE(laplace_accuracy) && !is_mspl) {
    la <- tryCatch(.gllvmTMB_laplace_accuracy(object), error = function(e) NULL)
    if (is.list(la) && isTRUE(la$too_large)) {
      rows <- c(rows, list(.gllvmTMB_check_row(
        "laplace_accuracy", "INFO", NA_character_, laplace_accuracy_thresh,
        paste0("not evaluated: ", la$reason),
        "for a direct check, refit a subsample or compare with gllvmTMBcontrol(aghq = 9)"
      )))
    } else if (is.list(la) && isTRUE(la$evaluated)) {
      bad <- la$optimism > laplace_accuracy_thresh
      rows <- c(rows, list(.gllvmTMB_check_row(
        "laplace_accuracy",
        if (bad) "WARN" else "PASS",
        sprintf("%.3f", la$optimism),
        laplace_accuracy_thresh,
        sprintf(
          "%s: Laplace logLik %.3f vs adaptive Gauss-Hermite logLik %.3f (k = %d per axis) at the fitted parameters",
          if (bad) {
            "Laplace logLik is ABOVE the marginal likelihood it approximates; logLik/AIC/LRT comparisons with this fit are unreliable and the optimum is likely a Laplace artifact"
          } else {
            "Laplace logLik is not optimistic"
          },
          la$loglik_laplace, la$loglik_quadrature, la$k
        ),
        "refit with gllvmTMBcontrol(aghq = 9) (AGHQ optimises the accurate objective), compare against a logit link or fewer latent dimensions, or check for a quasi-separated item with a very large loading"
      )))
    }
  }

  ## An AGHQ route with no standard errors: the Hessian rows do not apply.
  if (!is_mspl && isTRUE(object$aghq$nested_poisson) && is.null(object$sd_report)) {
    no_se <- c("sdreport", "pd_hessian", "hessian_rank", "max_fixed_se")
    rows <- lapply(rows, function(row) {
      if (row$component %in% no_se) {
        row$status <- "INFO"
        row$value <- "withheld"
        row$threshold <- "not applicable"
        row$message <- "this AGHQ route has no standard errors; the estimates remain usable"
        row$action <- "refit with gllvmTMBcontrol(aghq = FALSE) for Laplace-based inference"
      }
      row
    })
  }
  unique_zero <- if (isTRUE(object$aghq$used)) .aghq_unique_sd_at_zero(object)
  if (!is.null(unique_zero)) {
    rows <- c(rows, list(.gllvmTMB_check_row(
      "aghq_unique_sd_at_zero",
      "INFO",
      sprintf("%d of %d", unique_zero[["zero"]], unique_zero[["total"]]),
      "none",
      "unique SDs estimated at zero (the shared factors carry all of that trait's variation)",
      if (unique_zero[["zero"]] > 0L) {
        "a zero unique SD is a boundary estimate, not a failed fit"
      } else {
        "no unique SD is at zero"
      }
    )))
  }

  out <- do.call(rbind, rows)
  rownames(out) <- NULL
  out
}

## TRUE when extract_Sigma()'s default adds a non-zero or NA per-trait link
## residual.
.gllvmTMB_diag_has_link_residual <- function(object) {
  lr <- tryCatch(link_residual_per_trait(object), error = function(e) NULL)
  .has_link_residual(lr)
}

#' Diagnose a fitted model and suggest next actions
#'
#' This is the human-readable diagnostic to call right after
#' `fit <- gllvmTMB(...)`. It combines the quick numerical screen
#' ([sanity_multi()]), the rotation identifiability advisory, and key
#' biological summaries (correlation diagonals, ICCs, communalities)
#' into a single report with explicit next-step hints for any `WARN`
#' signal. Use [check_gllvmTMB()] when you need the same fit-health
#' checks as a stable table for scripts or reports.
#'
#' Scope: first-line convergence, Hessian, standard-error,
#' restart, and rotation diagnostics. It reports risks and
#' summaries but does not replace profile, bootstrap, or
#' simulation calibration. Target-explicit validation will
#' decide which interval warnings can be promoted to broader
#' guarantees.
#'
#' @param object A fit returned by [gllvmTMB()].
#' @param gradient_thresh,se_thresh Forwarded to [sanity_multi()].
#' @param big_corr_thresh Threshold above which a `Sigma_B` correlation
#'   off-diagonal is flagged as worth highlighting. Default 0.5.
#' @param verbose If `TRUE` (default), prints the report. Always
#'   returns the structured list invisibly.
#' @return Invisibly a list with components: `sanity` (the
#'   [sanity_multi()] flags), `rotation` (rotation-advisory list),
#'   `Sigma_B`, `Sigma_W`, `ICC_site`, `communality_B`, `communality_W`,
#'   and `hints` (character vector of suggested actions).
#' @export
#' @seealso [check_gllvmTMB()], [sanity_multi()],
#'   [suggest_lambda_constraint()],
#'   [extract_Sigma()], [extract_communality()],
#'   [compare_dep_vs_two_psi()] / [compare_indep_vs_two_psi()] for
#'   identifiability cross-checks on the paired phylogenetic fit.
#' @examples
#' set.seed(1)
#' # Eight traits on 100 units, each unit measured twice. Odd-numbered
#' # traits share one latent axis, even-numbered traits share the other.
#' Lambda <- cbind(c(0.9, 0, 0.8, 0, 0.7, 0, 0.6, 0),
#'                 c(0, 0.9, 0, 0.8, 0, 0.7, 0, 0.6))
#' sim <- simulate_unit_trait(n_units = 100, n_obs_per_unit = 2,
#'                            n_traits = 8, Lambda_B = Lambda,
#'                            psi_B = 0.3, sigma2_eps = 0.3)
#' fit <- gllvmTMB(
#'   value ~ 0 + trait + latent(0 + trait | unit, d = 2, unique = TRUE),
#'   data = sim$data, trait = "trait", unit = "unit"
#' )
#'
#' # The printed report has four parts: optimiser checks, rotation,
#' # biological summaries (variances, strong trait correlations and
#' # communalities) and suggested next steps.
#' dx <- gllvmTMB_diagnose(fit)
#'
#' # The same results come back invisibly as a list, for use in scripts.
#' names(dx)
#' dx$hints
#' round(dx$Sigma_B$R_B, 2)
#' dx$communality_B
#'
#' # verbose = FALSE skips the printed report; the numbers behind the
#' # optimiser checks are in $sanity.
#' quiet <- gllvmTMB_diagnose(fit, verbose = FALSE)
#' str(quiet$sanity)
gllvmTMB_diagnose <- function(
  object,
  gradient_thresh = 1e-2,
  se_thresh = 100,
  big_corr_thresh = 0.5,
  verbose = TRUE
) {
  if (!inherits(object, "gllvmTMB_multi")) {
    .gllvmTMB_abort_not_multi_fit(object)
  }
  is_mspl <- .gllvmTMB_is_mspl(object)

  ## ---- Pillar 1: sanity flags --------------------------------------
  if (verbose) {
    cli::cli_h2("1. Optimiser & numerical sanity")
  }
  san <- if (verbose) {
    sanity_multi(
      object,
      gradient_thresh = gradient_thresh,
      se_thresh = se_thresh
    )
  } else {
    ## Capture the print output so silent calls don't pollute stdout
    suppressWarnings(utils::capture.output({
      flags <- sanity_multi(
        object,
        gradient_thresh = gradient_thresh,
        se_thresh = se_thresh
      )
    }))
    flags
  }

  ## ---- Pillar 2: rotation identifiability --------------------------
  rot <- object$needs_rotation_advice %||%
    list(B = FALSE, W = FALSE, phy = FALSE)
  if (verbose) {
    cli::cli_h2("2. Rotational identifiability")
    if (any(unlist(rot, use.names = FALSE))) {
      for (lvl in names(rot)) {
        if (isTRUE(rot[[lvl]])) {
          d_lvl <- object[[paste0("d_", lvl)]]
          cli::cli_inform(c(
            "!" = "{.code Lambda_{lvl}} (rank d = {d_lvl}) is identified only up to rotation."
          ))
        }
      }
    } else {
      cli::cli_inform(c(
        "v" = "No latent / phylo_latent term with rotational ambiguity."
      ))
    }
  }

  ## ---- Pillar 3: biological summaries ------------------------------
  ## Same scale as the communalities and the extract_Sigma() defaults: the
  ## per-trait link residual is included on non-Gaussian fits (#1586). The
  ## advisory message that says so is shown once per call in the verbose report
  ## (deduplicated like summary(); Refs #2289).
  legacy_payload <- function(level) {
    out <- extract_Sigma(object, level = level)
    if (is.null(out)) {
      return(NULL)
    }
    suffix <- if (identical(level, "unit")) "B" else "W"
    stats::setNames(
      list(out$Sigma, out$R),
      c(paste0("Sigma_", suffix), paste0("R_", suffix))
    )
  }
  pillar3_eval <- function() {
    list(
      out_Sigma_B = tryCatch(legacy_payload("unit"), error = function(e) NULL),
      out_Sigma_W = tryCatch(legacy_payload("unit_obs"), error = function(e) NULL),
      ICC_site = tryCatch(extract_ICC_site(object), error = function(e) NULL),
      comm_B = tryCatch(extract_communality(object, "unit"), error = function(e) NULL),
      comm_W = tryCatch(extract_communality(object, "unit_obs"), error = function(e) NULL)
    )
  }
  p3 <- NULL
  if (verbose) {
    .summary_unique_messages({
      p3 <- pillar3_eval()
    })
  } else {
    suppressMessages({
      p3 <- pillar3_eval()
    })
  }
  out_Sigma_B <- p3$out_Sigma_B
  out_Sigma_W <- p3$out_Sigma_W
  ICC_site <- p3$ICC_site
  comm_B <- p3$comm_B
  comm_W <- p3$comm_W

  if (verbose) {
    cli::cli_h2("3. Biological summaries")
    if (!is.null(out_Sigma_B)) {
      cat("\n  Sigma_B (between-unit covariance) diagonal and correlations")
      cat(if (.gllvmTMB_diag_has_link_residual(object)) {
        " (link residual included, as in extract_Sigma()):\n  "
      } else {
        ":\n  "
      })
      cat(paste(round(diag(out_Sigma_B$Sigma_B), 3), collapse = "  "), "\n")
      ## Surface large correlations
      R <- out_Sigma_B$R_B
      big <- which(abs(R) > big_corr_thresh & lower.tri(R), arr.ind = TRUE)
      if (nrow(big) > 0) {
        nm <- rownames(R) %||% paste0("trait", seq_len(nrow(R)))
        n_show <- min(nrow(big), 8L)
        cat(sprintf(
          "  %d trait pair(s) with |corr| > %.2f%s:\n",
          nrow(big),
          big_corr_thresh,
          if (n_show < nrow(big)) {
            sprintf(" (showing %d of %d)", n_show, nrow(big))
          } else {
            ""
          }
        ))
        for (i in seq_len(n_show)) {
          cat(sprintf(
            "    %s ~ %s : %+.2f\n",
            nm[big[i, 1]],
            nm[big[i, 2]],
            R[big[i, 1], big[i, 2]]
          ))
        }
      }
    }
    if (!is.null(out_Sigma_W)) {
      cat("\n  Sigma_W (within-unit covariance) diagonal:\n  ")
      cat(paste(round(diag(out_Sigma_W$Sigma_W), 3), collapse = "  "), "\n")
    }
    if (!is.null(ICC_site)) {
      cat("\n  Per-trait site-level ICC:\n  ")
      cat(paste(round(ICC_site, 3), collapse = "  "), "\n")
    }
    if (!is.null(comm_B)) {
      cat("\n  Global communalities:\n  ")
      cat(paste(round(comm_B, 3), collapse = "  "), "\n")
    }
    if (!is.null(comm_W)) {
      cat("\n  Local communalities:\n  ")
      cat(paste(round(comm_W, 3), collapse = "  "), "\n")
    }
  }

  ## ---- Pillar 4: actionable hints ----------------------------------
  hints <- character(0)
  binomial_screen <- .gllvmTMB_binomial_prevalence_loading_row(object)
  if (!is.null(binomial_screen) && binomial_screen$status[[1L]] %in% c("WARN", "INFO")) {
    hints <- c(hints, paste(binomial_screen$message[[1L]],
                           binomial_screen$action[[1L]]))
  }
  aghq_rec <- san$aghq_record
  if (!is.null(aghq_rec) && !isTRUE(san$converged)) {
    hints <- c(
      hints,
      paste0(
        "AGHQ did not converge: ", aghq_rec$stop_reason, ". ",
        "More starts will not help; raise `aghq`, add traits or sites, lower ",
        "the rank, or refit with `gllvmTMBcontrol(aghq = FALSE)`."
      )
    )
  } else if (is.null(aghq_rec) && !isTRUE(san$converged)) {
    hints <- c(
      hints,
      paste(
        "Optimiser did NOT converge.",
        sprintf("Try `gllvmTMBcontrol(n_init = %d, optimizer = \"optim\",",
                .gllvmTMB_more_starts(object$restart_history)),
        "optArgs = list(method = \"BFGS\"))`, more starts with modest",
        "jitter, or `start_method = list(method = \"indep\")`",
        "for simpler-model warm starts."
      )
    )
  }
  if (!is_mspl && is.null(aghq_rec) && !isTRUE(object$likelihood_weights$active) &&
      isTRUE(object$use$rr_B) && !isTRUE(object$aghq$penalised) &&
      any(object$tmb_data$family_id_vec == 1L) &&
      (!isTRUE(san$converged) || identical(san$pd_hessian, FALSE))) {
    hints <- c(hints, paste(
      "For an unstable binomial latent fit, compare an explicit regularised refit with",
      "`gllvmTMBcontrol(loading_ridge = 2)`: free loadings have a Normal(0, 2^2) prior.",
      "Smaller scales shrink more. This changes ML to MAP; inspect convergence and",
      "posterior SDs and compare prior scales before interpretation."
    ))
  }
  if (!is.null(aghq_rec) && !is.null(san$unique_sd_at_zero) &&
      san$unique_sd_at_zero[["zero"]] > 0L) {
    hints <- c(
      hints,
      sprintf(
        "%d of %d unique SDs are at zero: the shared factors carry all of those traits' variation. This is a boundary estimate, not a failed fit.",
        san$unique_sd_at_zero[["zero"]], san$unique_sd_at_zero[["total"]]
      )
    )
  }
  if (is.null(aghq_rec) && isTRUE(san$max_gradient >= gradient_thresh)) {
    hints <- c(
      hints,
      paste(
        sprintf(
          "Max |gradient| = %.3g exceeds %.1e.",
          san$max_gradient,
          gradient_thresh
        ),
        "Optimum may not be tight; try multiple starts via",
        sprintf("`gllvmTMBcontrol(n_init = %d)` or rescale predictors.",
                .gllvmTMB_more_starts(object$restart_history))
      )
    )
  }
  if (!isTRUE(san$pd_hessian) && !(!is.null(aghq_rec) && is.na(san$pd_hessian))) {
    hints <- c(
      hints,
      if (is_mspl) {
        paste(
          "MSPL is a point-only estimator, so Hessian-based inference is",
          "withheld. Inspect `check_gllvmTMB(fit)`, gradients, penalty",
          "provenance, boundary behaviour, and redundant latent dimensions;",
          "do not substitute profile or bootstrap intervals in this release."
        )
      } else {
        paste(
          "Hessian is not positive-definite. Treat this as an inference",
          "and identifiability warning rather than automatic point-estimate",
          "failure. Inspect `check_gllvmTMB(fit)`, gradients, boundary",
          "variances, redundant latent dimensions, and prefer profile or",
          "bootstrap intervals for interpretable Sigma targets."
        )
      }
    )
  }
  if (!is.na(san$max_se) && san$max_se >= se_thresh) {
    hints <- c(
      hints,
      paste(
        sprintf("Largest fixed-effect SE = %.3g.", san$max_se),
        "A coefficient is barely identified -- check for collinearity or",
        "for a fixed effect that is absorbed by a random-effect group."
      )
    )
  }
  if (any(unlist(rot, use.names = FALSE))) {
    hints <- c(
      hints,
      paste(
        "Lambda is identified only up to rotation. For a unique loading",
        "matrix, see `suggest_lambda_constraint()`. For interpretation,",
        "use `getLoadings(fit, rotate = \"varimax\")`. The implied Sigma",
        "matrices are rotation-invariant and need no constraint."
      )
    )
  }

  chk <- check_gllvmTMB(
    object,
    gradient_thresh = gradient_thresh,
    se_thresh = se_thresh
  )
  chk_warn <- chk[
    chk$status == "WARN" &
      (chk$component == "boundary_flags" |
        grepl("^near_zero_psi_", chk$component) |
        grepl("^heywood_uniqueness_", chk$component)),
    ,
    drop = FALSE
  ]
  ## The AGHQ hint above already covers unique SDs at zero.
  if (!is.null(aghq_rec) && !is.null(san$unique_sd_at_zero) &&
      san$unique_sd_at_zero[["zero"]] > 0L) {
    chk_warn <- chk_warn[!(chk_warn$value == "near_zero_sd_B" |
                             chk_warn$component == "near_zero_psi_unit"), , drop = FALSE]
  }
  if (nrow(chk_warn) > 0L) {
    for (i in seq_len(nrow(chk_warn))) {
      row <- chk_warn[i, , drop = FALSE]
      detail <- if (identical(row$component[[1L]], "boundary_flags")) {
        paste0(" (", row$value[[1L]], ")")
      } else {
        ""
      }
      hints <- c(
        hints,
        paste0(row$message[[1L]], detail, " ", row$action[[1L]])
      )
    }
  }

  if (verbose) {
    cli::cli_h2("4. Suggested next steps")
    if (length(hints) == 0) {
      cli::cli_inform(c("v" = "Nothing flagged. Fit looks healthy."))
    } else {
      for (h in hints) {
        cli::cli_inform(c("*" = .gllvmTMB_cli_escape(h)))
      }
    }
  }

  invisible(list(
    sanity = san,
    rotation = rot,
    Sigma_B = out_Sigma_B,
    Sigma_W = out_Sigma_W,
    ICC_site = ICC_site,
    communality_B = comm_B,
    communality_W = comm_W,
    hints = hints
  ))
}

## #1329: shared gate message for functions that need a native TMB fit.
## A Julia bridge fit IS returned by gllvmTMB(), so it gets an explanation and
## a next step instead of "Provide a fit returned by gllvmTMB()".
.gllvmTMB_abort_not_multi_fit <- function(object, call = rlang::caller_env()) {
  if (inherits(object, "gllvmTMB_julia")) {
    caller <- sys.call(-1L)
    fn <- if (is.null(caller)) "This function" else {
      paste0("{.fn ", gsub("[{}]", "", deparse(caller[[1L]])[1L]), "}")
    }
    cli::cli_abort(c(
      paste(fn, "is not available for {.code engine = \"julia\"} fits."),
      "i" = "It needs the native TMB objective, which a Julia bridge fit does not carry.",
      ">" = "Refit with {.code engine = \"tmb\"} to use it."
    ), class = "gllvmTMB_julia_gate", call = call)
  }
  cli::cli_abort(c(
    "Provide a fit returned by {.fn gllvmTMB}.",
    ">" = "Fit the model first, e.g. {.code fit <- gllvmTMB(...)}, then pass {.code fit}."
  ), call = call)
}
