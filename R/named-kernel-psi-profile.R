.psi_profile_scalar <- function(x) {
  !missing(x) && is.numeric(x) && length(x) == 1L &&
    is.null(dim(x)) && is.finite(x)
}

# Search away from the fitted value, refining the first bracket found.
.psi_profile_limit <- function(
  estimate,
  direction,
  evaluate,
  cutoff,
  budget = 12L
) {
  if (!.psi_profile_scalar(estimate) || estimate < 0) {
    cli::cli_abort(c(
      "{.arg estimate} must be a single finite non-negative number.",
      ">" = "Supply the fitted direct Psi variance."
    ))
  }
  if (!.psi_profile_scalar(direction) || !direction %in% c(-1, 1)) {
    cli::cli_abort(c(
      "{.arg direction} must be either -1 or 1.",
      ">" = "Use {.code -1} for the lower limit or {.code 1} for the upper limit."
    ))
  }
  if (missing(evaluate) || !is.function(evaluate)) {
    cli::cli_abort(c(
      "{.arg evaluate} must be a function.",
      ">" = "Supply a function returning one likelihood-ratio value per candidate variance."
    ))
  }
  if (!.psi_profile_scalar(cutoff) || cutoff <= 0) {
    cli::cli_abort(c(
      "{.arg cutoff} must be a single finite positive number.",
      ">" = "Supply a positive likelihood-ratio threshold."
    ))
  }
  if (!.psi_profile_scalar(budget) || budget < 0 || budget != floor(budget) ||
      budget >= .Machine$integer.max) {
    cli::cli_abort(c(
      "{.arg budget} must be a single finite non-negative integer below the integer limit.",
      ">" = "Set the maximum number of evaluations to a value such as {.code budget = 12L}."
    ))
  }
  estimate <- unname(estimate)
  direction <- unname(direction)
  inside <- c(value = estimate, lr = 0)
  outside <- NULL
  unresolved <- list(value = NA_real_, status = "unresolved")
  for (iteration in seq_len(budget + 1L)) {
    if (is.null(outside)) {
      if (direction < 0 && inside[["value"]] == 0) {
        return(list(value = 0, status = "zero_boundary"))
      }
      step <- max(0.01, abs(inside[["value"]] - estimate))
      value <- max(0, estimate + direction * 2 * step)
    } else {
      best <- if (
        abs(inside[["lr"]] - cutoff) < abs(outside[["lr"]] - cutoff)
      ) {
        inside
      } else {
        outside
      }
      width <- abs(outside[["value"]] - inside[["value"]])
      if (
        abs(best[["lr"]] - cutoff) <= 0.02 &&
          width <= max(1e-5, 0.01 * best[["value"]])
      ) {
        return(list(value = best[["value"]], status = "crossing"))
      }
      fraction <- (cutoff - inside[["lr"]]) / (outside[["lr"]] - inside[["lr"]])
      value <- inside[["value"]] +
        max(0.2, min(0.8, fraction)) *
          (outside[["value"]] - inside[["value"]])
    }
    if (iteration > budget || !is.finite(value)) {
      return(unresolved)
    }
    lr <- evaluate(value)
    if (!.psi_profile_scalar(lr)) {
      return(list(value = NA_real_, status = "optimizer_failure"))
    }
    point <- c(value = value, lr = unname(lr))
    if (lr >= cutoff) outside <- point else inside <- point
  }
  unresolved
}

.confint_named_kernel_psi_profile <- function(
  object,
  level,
  kernel = NULL,
  trait = NULL
) {
  level <- .drop_scalar_dim(level)
  if (!.psi_profile_scalar(level) || level <= 0 || level >= 1) {
    cli::cli_abort(c(
      "{.arg level} must be a single finite number strictly between 0 and 1.",
      ">" = "Pass a value such as {.code level = 0.95}."
    ))
  }
  tmb_data <- if (!missing(object) && is.list(object)) object[["tmb_data"]]
  exact <- if (is.list(tmb_data)) tmb_data[["use_exact_pair_marginal"]]
  if (!(identical(exact, TRUE) || (.psi_profile_scalar(exact) && exact == 1))) {
    cli::cli_abort(
      c(
        "Named-kernel Psi profiling requires an exact paired Gaussian fit.",
        ">" = "Fit the model with two named kernel tiers and direct Psi variances."
      ),
      class = "gllvmTMB_kernel_derived_interval_unsupported"
    )
  }
  kernel_levels <- object[["kernel_levels"]]
  kernel_names <- if (is.list(kernel_levels)) kernel_levels[["name"]]
  as_names <- function(x) {
    if ((!is.character(x) && !is.factor(x)) || !is.null(dim(x))) return(NULL)
    as.character(x)
  }
  kernels <- as_names(kernel_names)
  data <- object[["data"]]
  trait_col <- object[["trait_col"]]
  traits <- NULL
  if (is.list(data) && length(trait_col) == 1L && is.null(dim(trait_col)) &&
      ((is.character(trait_col) && !is.na(trait_col) && trait_col %in% names(data)) ||
       (.psi_profile_scalar(trait_col) && trait_col == floor(trait_col) &&
        trait_col >= 1 && trait_col <= length(data)))) {
    traits <- levels(data[[trait_col]])
  }
  recorded <- as_names(tmb_data[["trait_names"]])
  if (!length(traits)) {
    traits <- recorded
  }
  valid_names <- function(x) {
    is.character(x) && length(x) && !anyNA(x) && all(nzchar(trimws(x))) && !anyDuplicated(x)
  }
  if (
    length(kernels) != 2L ||
      !valid_names(kernels) ||
      !valid_names(traits) ||
      (!is.null(tmb_data[["trait_names"]]) && is.null(recorded)) ||
      (length(recorded) && !identical(traits, recorded)) ||
      !is.character(kernel) ||
      length(kernel) != 1L || !is.null(dim(kernel)) || is.na(kernel) ||
      !kernel %in% kernels ||
      !is.character(trait) ||
      length(trait) != 1L || !is.null(dim(trait)) || is.na(trait) ||
      !trait %in% traits
  ) {
    cli::cli_abort(c(
      "The Psi profile needs one valid kernel and trait from the fitted model.",
      ">" = "Supply one fitted kernel name and one fitted trait name."
    ))
  }

  opt <- object[["opt"]]
  par <- if (is.list(opt)) opt[["par"]]
  obj <- object[["tmb_obj"]]
  psi <- which(names(par) == "psi_kernel_variance")
  if (
    !is.numeric(par) || !is.null(dim(par)) || anyNA(names(par)) ||
      length(psi) != length(traits) * length(kernels) ||
      (!is.list(obj) && !is.environment(obj)) ||
      !is.numeric(obj$par) || !is.null(dim(obj$par)) ||
      !identical(names(par), names(obj$par)) ||
      !is.function(obj$fn) ||
      !is.function(obj$gr) ||
      !.psi_profile_scalar(opt[["convergence"]]) || opt[["convergence"]] != 0 ||
      any(!is.finite(par)) ||
      any(par[psi] < 0)
  ) {
    cli::cli_abort(c(
      "The fitted objective or ordered direct Psi block is unavailable.",
      ">" = "Refit the exact paired Gaussian model and inspect its convergence."
    ))
  }
  index <- psi[
    (match(kernel, kernels) - 1L) * length(traits) + match(trait, traits)
  ]
  free <- setdiff(seq_along(par), index)
  lower <- rep(-Inf, length(par))
  lower[psi] <- 0

  stationary <- function(p, g, indices) {
    if (!is.numeric(g) || length(g) != length(p) || any(!is.finite(g))) {
      return(FALSE)
    }
    boundary <- intersect(indices, psi[p[psi] <= 1e-8])
    if (any(g[boundary] < -1e-8)) {
      return(FALSE)
    }
    g[boundary] <- 0
    max(abs(g[indices])) <= 0.01
  }
  reference <- tryCatch(obj$fn(par), error = function(e) NULL)
  gradient <- tryCatch(obj$gr(par), error = function(e) NULL)
  if (
    !.psi_profile_scalar(reference) ||
      !.psi_profile_scalar(opt[["objective"]]) ||
      !isTRUE(abs(reference - opt[["objective"]]) <= 1e-6) ||
      !stationary(par, gradient, seq_along(par))
  ) {
    cli::cli_abort(c(
      "The fitted point fails the objective or projected-gradient check.",
      ">" = "Inspect the fit diagnostics and resolve convergence before profiling."
    ))
  }

  search <- function(direction) {
    starts <- list(par)
    evaluate <- function(value) {
      distance <- vapply(starts, function(p) abs(p[index] - value), numeric(1L))
      start <- starts[[which.min(distance)]]
      start[index] <- value
      expand <- function(x) {
        p <- start
        p[free] <- x
        p
      }
      initial <- obj$fn(start)
      if (!.psi_profile_scalar(initial)) return(NA_real_)
      result <- stats::nlminb(
        start[free],
        function(x) obj$fn(expand(x)),
        function(x) as.numeric(obj$gr(expand(x)))[free],
        lower = lower[free],
        control = list(iter.max = 300L, eval.max = 360L)
      )
      endpoint <- expand(result$par)
      objective <- obj$fn(endpoint)
      if (!.psi_profile_scalar(objective)) return(NA_real_)
      lr <- 2 * (objective - reference)
      if (
        !isTRUE(
          result$convergence == 0 &&
            all(endpoint[psi] >= 0) &&
            is.finite(lr) &&
            lr >= -1e-5 &&
            objective <= initial + 1e-6 &&
            abs(objective - result$objective) <= 1e-6 &&
            stationary(endpoint, obj$gr(endpoint), free)
        )
      ) {
        return(NA_real_)
      }
      starts[[length(starts) + 1L]] <<- endpoint
      lr
    }
    .psi_profile_limit(
      unname(par[index]),
      direction,
      function(value) tryCatch(evaluate(value), error = function(e) NA_real_),
      stats::qchisq(level, df = 1)
    )
  }

  lo <- search(-1)
  hi <- search(1)
  data.frame(
    kernel = kernel,
    trait = trait,
    estimate = unname(par[index]),
    lower = lo$value,
    upper = hi$value,
    method = "profile",
    lower_status = lo$status,
    upper_status = hi$status
  )
}
