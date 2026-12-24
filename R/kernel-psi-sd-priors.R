.gllvmTMB_kernel_psi_prior_vector <- function(x, n) {
  is.atomic(x) && is.null(dim(x)) && length(x) == n
}

.gllvmTMB_kernel_psi_prior_names <- function(x) {
  is.character(x) && is.null(dim(x)) && length(x) > 0L &&
    !anyNA(x) && all(nzchar(trimws(x))) && !anyDuplicated(x)
}

.gllvmTMB_kernel_psi_prior_density <- function(priors) {
  n <- nrow(priors)
  valid <- function(x) {
    .gllvmTMB_kernel_psi_prior_vector(x, n) && is.numeric(x) &&
      all(is.finite(x))
  }
  if ("scale" %in% names(priors)) {
    scale <- priors[["scale"]]
    if (!valid(scale) || any(scale <= 0) ||
        any(!is.finite(1 / scale^2)) || any(1 / scale^2 <= 0)) {
      cli::cli_abort(c(
        "Kernel Psi prior scales must be finite positive values with finite precision.",
        ">" = "Use response-scale values that are neither extremely small nor extremely large."
      ), class = "gllvmTMB_kernel_psi_prior_invalid")
    }
    return(FALSE)
  }
  shape <- priors[["shape"]]
  rate <- priors[["rate"]]
  if (!valid(shape) || !valid(rate) || any(shape <= 1) || any(rate <= 0)) {
    cli::cli_abort(c(
      "Kernel Psi Gamma priors require finite shape greater than one and finite positive rate.",
      ">" = "Specify the rate in inverse response units; the target is an SD, not a variance or log-SD."
    ), class = "gllvmTMB_kernel_psi_prior_invalid")
  }
  TRUE
}

.gllvmTMB_resolve_kernel_psi_sd_prior <- function(
    priors, kernel_names, kernel_has_psi, trait_names, multi_kernel) {
  if (is.null(priors)) return(NULL)
  schema <- is.data.frame(priors) && !anyNA(names(priors)) &&
    !anyDuplicated(names(priors)) && length(names(priors)) == ncol(priors)
  half_normal <- schema &&
    identical(sort(names(priors)), sort(c("kernel", "trait", "scale")))
  gamma <- schema &&
    identical(sort(names(priors)), sort(c("kernel", "trait", "shape", "rate")))
  if (!half_normal && !gamma) {
    cli::cli_abort(c(
      "{.arg kernel_psi_sd_prior} must have kernel, trait, and either scale or shape and rate columns.",
      "i" = "Use scale for a half-normal density, or shape and rate for a Gamma density on the natural Psi SD. Do not combine the two schemas.",
      ">" = "Use one row per named-kernel and trait pair to regularise."
    ), class = "gllvmTMB_kernel_psi_prior_invalid")
  }
  if (!nrow(priors) || !is.character(priors$kernel) ||
      !is.character(priors$trait) ||
      !.gllvmTMB_kernel_psi_prior_vector(priors$kernel, nrow(priors)) ||
      !.gllvmTMB_kernel_psi_prior_vector(priors$trait, nrow(priors)) ||
      anyNA(priors$kernel) || anyNA(priors$trait) ||
      any(nzchar(priors$kernel) & !nzchar(trimws(priors$kernel))) ||
      any(!nzchar(trimws(priors$trait)))) {
    cli::cli_abort(c(
      "Kernel Psi prior targets must be distinct, non-empty kernel and trait names.",
      ">" = "Supply each named-kernel and trait pair at most once."
    ), class = "gllvmTMB_kernel_psi_prior_invalid")
  }
  .gllvmTMB_kernel_psi_prior_density(priors)
  if (!length(kernel_names)) {
    cli::cli_abort(c(
      "{.arg kernel_psi_sd_prior} requires at least one named kernel term.",
      ">" = "Add kernel_latent(..., name = ...) to the formula or omit this prior."
    ), class = "gllvmTMB_kernel_psi_prior_target_unknown")
  }
  if (!.gllvmTMB_kernel_psi_prior_names(kernel_names) ||
      !.gllvmTMB_kernel_psi_prior_names(trait_names) ||
      !.gllvmTMB_kernel_psi_prior_vector(kernel_has_psi, length(kernel_names)) ||
      !(is.logical(kernel_has_psi) || is.numeric(kernel_has_psi)) ||
      anyNA(kernel_has_psi) || !all(kernel_has_psi %in% c(0L, 1L)) ||
      !is.logical(multi_kernel) || length(multi_kernel) != 1L ||
      !is.null(dim(multi_kernel)) || is.na(multi_kernel) ||
      (!multi_kernel && length(kernel_names) > 1L)) {
    cli::cli_abort(c(
      "Internal kernel Psi prior registry is inconsistent.",
      ">" = "Please report this error with the formula and prior table you supplied."
    ),
                   class = "gllvmTMB_kernel_psi_prior_internal")
  }
  ## The registry is positional. Normalize accepted double/logical flags
  ## before computing cumulative offsets for the active Psi blocks.
  kernel_has_psi <- as.integer(kernel_has_psi)
  missing_kernel <- !nzchar(priors$kernel)
  if (any(missing_kernel)) {
    if (length(kernel_names) != 1L) {
      cli::cli_abort(c(
        "A unique-variance prior row omits `kernel`, but the model has multiple named kernels.",
        ">" = "Name the target kernel explicitly."
      ), class = "gllvmTMB_kernel_psi_prior_target_unknown")
    }
    priors$kernel[missing_kernel] <- kernel_names[[1L]]
  }
  if (anyDuplicated(data.frame(kernel = priors$kernel, trait = priors$trait,
                               stringsAsFactors = FALSE))) {
    cli::cli_abort(c(
      "Kernel Psi prior targets must be distinct after resolving omitted single-kernel selectors.",
      ">" = "Remove duplicate kernel/trait rows or change the target names."
    ), class = "gllvmTMB_kernel_psi_prior_invalid")
  }
  kernel_index <- match(priors$kernel, kernel_names)
  trait_index <- match(priors$trait, trait_names)
  if (anyNA(kernel_index) || anyNA(trait_index)) {
    cli::cli_abort(c(
      "A kernel Psi prior names an unknown kernel or trait.",
      "i" = "Kernel names must match the formula's kernel_latent(name = ...) terms; trait names must match the fitted trait levels.",
      ">" = "Inspect the formula and trait column, then correct the prior table."
    ), class = "gllvmTMB_kernel_psi_prior_target_unknown")
  }
  if (any(kernel_has_psi[kernel_index] != 1L)) {
    cli::cli_abort(c(
      "A kernel Psi prior target has no fitted trait-specific Psi component.",
      "i" = "Each targeted kernel must use kernel_latent(..., unique = TRUE).",
      ">" = "Add the Psi companion to that kernel or remove its prior row."
    ), class = "gllvmTMB_kernel_psi_prior_without_psi")
  }
  prior_parameter_index <- if (isTRUE(multi_kernel)) {
    offsets <- c(0, cumsum(kernel_has_psi))
    index <- offsets[kernel_index] * length(trait_names) + trait_index
    if (any(!is.finite(index)) || any(index > .Machine$integer.max)) {
      cli::cli_abort(c(
        "Internal kernel Psi prior parameter indices exceed the supported range.",
        ">" = "Reduce the number of kernel or trait levels and refit."
      ), class = "gllvmTMB_kernel_psi_prior_internal")
    }
    as.integer(index)
  } else {
    trait_index
  }
  priors$kernel_index <- kernel_index
  priors$trait_index <- trait_index
  priors$parameter_name <- if (isTRUE(multi_kernel)) {
    "log_sd_kernel_diag"
  } else {
    "log_sd_phy_diag"
  }
  priors$parameter_index <- prior_parameter_index
  priors
}

.gllvmTMB_kernel_psi_sd_prior_route <- function(priors, engine, estimator,
                                                 REML, control) {
  if (is.null(priors)) return(invisible(NULL))
  flag <- function(x) {
    is.logical(x) && length(x) == 1L && is.null(dim(x)) && !is.na(x)
  }
  if (!identical(engine, "tmb") || !identical(estimator, "ml") ||
      !flag(REML) || REML ||
      !(is.null(control) || is.list(control) || is.environment(control)) ||
      !identical(control[["integration"]] %||% "laplace", "laplace") ||
      (!is.null(control[["aghq"]]) &&
       (!flag(control[["aghq"]]) || control[["aghq"]])) ||
      (!is.null(control[["aghq_ridge_explicit"]]) &&
       !flag(control[["aghq_ridge_explicit"]]))) {
    cli::cli_abort(c(
      "{.arg kernel_psi_sd_prior} currently requires native TMB ML Laplace estimation with REML = FALSE.",
      "i" = "Julia, MSPL, REML, AGHQ, and variational fits do not yet support this prior.",
      ">" = "Use engine = 'tmb', estimator = 'ml', REML = FALSE, and integration = 'laplace'."
    ), class = "gllvmTMB_kernel_psi_prior_unsupported")
  }
  if (!is.null(control[["loading_ridge"]]) ||
      (isTRUE(control[["aghq_ridge_explicit"]]) &&
       is.numeric(control[["aghq_ridge"]]) &&
       any(is.finite(control[["aghq_ridge"]])))) {
    cli::cli_abort(c(
      "{.arg kernel_psi_sd_prior} cannot be combined with a loading ridge.",
      "i" = "Fixed-effect priors may be combined; loading-ridge composition remains unsupported.",
      ">" = "Disable the loading ridge or fit it as a separate sensitivity analysis."
    ), class = "gllvmTMB_kernel_psi_prior_penalty_conflict")
  }
  invisible(NULL)
}

.gllvmTMB_attach_kernel_psi_sd_prior <- function(obj, priors) {
  if (is.null(priors)) return(obj)
  required <- c("kernel", "trait", "parameter_name", "parameter_index")
  if (!is.data.frame(priors) || !nrow(priors) || anyNA(names(priors)) ||
      anyDuplicated(names(priors)) || !all(required %in% names(priors)) ||
      !is.character(priors$parameter_name) ||
      !.gllvmTMB_kernel_psi_prior_vector(priors$parameter_name, nrow(priors)) ||
      anyNA(priors$parameter_name) ||
      !all(priors$parameter_name %in% c("log_sd_kernel_diag", "log_sd_phy_diag")) ||
      length(unique(priors$parameter_name)) != 1L ||
      !is.character(priors$kernel) || !is.character(priors$trait) ||
      !.gllvmTMB_kernel_psi_prior_vector(priors$kernel, nrow(priors)) ||
      !.gllvmTMB_kernel_psi_prior_vector(priors$trait, nrow(priors)) ||
      anyNA(priors$kernel) || anyNA(priors$trait) ||
      any(!nzchar(trimws(priors$kernel))) || any(!nzchar(trimws(priors$trait)))) {
    cli::cli_abort(c(
      "Kernel Psi prior targets do not share one parameter block.",
      ">" = "Please report this error with the formula and prior table you supplied."
    ),
                   class = "gllvmTMB_kernel_psi_prior_internal")
  }
  block_name <- priors$parameter_name[[1L]]
  density_fields <- intersect(c("scale", "shape", "rate"), names(priors))
  if (!(identical(density_fields, "scale") ||
        identical(density_fields, c("shape", "rate")))) {
    cli::cli_abort(c(
      "Kernel Psi prior targets must share one complete density specification.",
      ">" = "Use scale alone or supply both shape and rate."
    ), class = "gllvmTMB_kernel_psi_prior_invalid")
  }
  gamma <- .gllvmTMB_kernel_psi_prior_density(priors)
  block <- which(names(obj$par) == block_name)
  index <- priors$parameter_index
  if (!length(block) || !is.numeric(index) ||
      !.gllvmTMB_kernel_psi_prior_vector(index, nrow(priors)) ||
      any(!is.finite(index)) || any(index < 1 | index > length(block)) ||
      any(index != floor(index)) || anyDuplicated(index)) {
    cli::cli_abort(c(
      "The fitted objective does not contain the requested kernel Psi SD parameters.",
      ">" = "Refit with a named kernel that has kernel_latent(..., unique = TRUE)."
    ), class = "gllvmTMB_kernel_psi_prior_parameter_missing")
  }
  idx <- block[index]
  scale <- priors[["scale"]]
  shape <- priors[["shape"]]
  rate <- priors[["rate"]]
  base_fn <- obj$fn
  base_gr <- obj$gr
  base_he <- obj$he
  penalty <- function(p) {
    if (gamma) {
      ## Normalized density with respect to ds, evaluated at s = exp(eta).
      ## This natural-scale penalized/MAP criterion has no d s / d eta
      ## Jacobian. Using eta directly also avoids log(exp(eta)) underflow.
      return(sum(rate * exp(p[idx]) - (shape - 1) * p[idx] -
                   shape * log(rate) + lgamma(shape)))
    }
    sigma <- exp(p[idx])
    -sum(stats::dnorm(sigma, mean = 0, sd = scale, log = TRUE) + log(2))
  }
  obj$fn <- function(p = obj$par, ...) base_fn(p, ...) + penalty(p)
  obj$gr <- function(p = obj$par, ...) {
    g <- base_gr(p, ...)
    sigma <- exp(p[idx])
    g[idx] <- g[idx] + if (gamma) {
      rate * sigma - (shape - 1)
    } else (sigma / scale)^2
    g
  }
  if (is.function(base_he)) obj$he <- function(p = obj$par, ...) {
    H <- base_he(p, ...)
    sigma <- exp(p[idx])
    H[cbind(idx, idx)] <- H[cbind(idx, idx)] + if (gamma) {
      rate * sigma
    } else 2 * (sigma / scale)^2
    H
  }
  obj$kernel_psi_sd_prior <- list(
    specification = priors,
    indices = idx,
    target_names = paste(priors$kernel, priors$trait, sep = ":"),
    penalty = penalty,
    likelihood_fn = base_fn,
    likelihood_gr = base_gr,
    ## TMB exposes an he() closure that throws on Laplace random-effect
    ## models. Leave it absent there so diagnostics difference the marginal
    ## likelihood gradient rather than mistake joint curvature for marginal.
    likelihood_he = if (length(obj$env$random) == 0L) base_he else NULL,
    target_class = "unique_variance",
    measure = "natural_sd",
    density = if (gamma) "gamma" else "half_normal",
    jacobian = FALSE,
    criterion = "natural_scale_penalized_map",
    interpretation = if (gamma) "natural_scale_penalized_criterion_curvature" else
      "local_approximate_posterior_curvature_at_map",
    calibrated_sampling_covariance = FALSE
  )
  obj
}
