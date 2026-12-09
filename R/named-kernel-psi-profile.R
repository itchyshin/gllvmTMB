# Search away from the fitted value, refining the first bracket found.
.psi_profile_limit <- function(
  estimate,
  direction,
  evaluate,
  cutoff,
  budget = 12L
) {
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
    if (!is.finite(lr)) {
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
  if (!identical(as.integer(object$tmb_data$use_exact_pair_marginal), 1L)) {
    cli::cli_abort(
      c(
        "Named-kernel Psi profiling requires an exact paired Gaussian fit.",
        ">" = "Fit the model with two named kernel tiers and direct Psi variances."
      ),
      class = "gllvmTMB_kernel_derived_interval_unsupported"
    )
  }
  kernels <- as.character(object$kernel_levels$name)
  traits <- levels(object$data[[object$trait_col]])
  recorded <- as.character(object$tmb_data$trait_names)
  if (!length(traits)) {
    traits <- recorded
  }
  valid_names <- function(x) {
    length(x) && !anyNA(x) && all(nzchar(x)) && !anyDuplicated(x)
  }
  if (
    length(kernels) != 2L ||
      !valid_names(kernels) ||
      !valid_names(traits) ||
      (length(recorded) && !identical(traits, recorded)) ||
      !is.character(kernel) ||
      length(kernel) != 1L ||
      !kernel %in% kernels ||
      !is.character(trait) ||
      length(trait) != 1L ||
      !trait %in% traits
  ) {
    cli::cli_abort(c(
      "The Psi profile needs one valid kernel and trait from the fitted model.",
      ">" = "Supply one fitted kernel name and one fitted trait name."
    ))
  }

  par <- object$opt$par
  obj <- object$tmb_obj
  psi <- which(names(par) == "psi_kernel_variance")
  if (
    length(psi) != length(traits) * length(kernels) ||
      !identical(names(par), names(obj$par)) ||
      !is.function(obj$fn) ||
      !is.function(obj$gr) ||
      !isTRUE(object$opt$convergence == 0) ||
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
    if (length(g) != length(p) || any(!is.finite(g))) {
      return(FALSE)
    }
    boundary <- intersect(indices, psi[p[psi] <= 1e-8])
    if (any(g[boundary] < -1e-8)) {
      return(FALSE)
    }
    g[boundary] <- 0
    max(abs(g[indices])) <= 0.01
  }
  reference <- obj$fn(par)
  if (
    !is.finite(reference) ||
      !isTRUE(abs(reference - object$opt$objective) <= 1e-6) ||
      !stationary(par, as.numeric(obj$gr(par)), seq_along(par))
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
      result <- stats::nlminb(
        start[free],
        function(x) obj$fn(expand(x)),
        function(x) as.numeric(obj$gr(expand(x)))[free],
        lower = lower[free],
        control = list(iter.max = 300L, eval.max = 360L)
      )
      endpoint <- expand(result$par)
      objective <- obj$fn(endpoint)
      lr <- 2 * (objective - reference)
      if (
        !isTRUE(
          result$convergence == 0 &&
            all(endpoint[psi] >= 0) &&
            is.finite(lr) &&
            lr >= -1e-5 &&
            objective <= initial + 1e-6 &&
            abs(objective - result$objective) <= 1e-6 &&
            stationary(endpoint, as.numeric(obj$gr(endpoint)), free)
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
