.validate_psi_bootstrap_level <- function(level) {
  if (
    !is.numeric(level) ||
      length(level) != 1L ||
      !is.finite(level) ||
      level <= 0 ||
      level >= 1
  ) {
    cli::cli_abort(c(
      "{.arg level} must be one finite number strictly between 0 and 1.",
      ">" = "Use {.code level = 0.95} for a 95% confidence interval."
    ))
  }
}

.psi_bootstrap_summary <- function(estimate, draws, level) {
  .validate_psi_bootstrap_level(level)
  valid <- vapply(
    draws,
    function(x) {
      is.numeric(x) &&
        identical(names(x), names(estimate)) &&
        all(is.finite(x)) &&
        all(x >= 0)
    },
    logical(1)
  )
  n <- sum(valid)
  bounds <- matrix(NA_real_, length(estimate), 2L)
  if (length(draws) >= 2L && all(valid)) {
    bounds <- t(apply(
      do.call(rbind, draws),
      2L,
      stats::quantile,
      probs = c((1 - level) / 2, (1 + level) / 2),
      names = FALSE,
      type = 7L
    ))
  }
  data.frame(
    estimate = unname(estimate),
    lower = bounds[, 1],
    upper = bounds[, 2],
    method = "bootstrap",
    n_requested = length(draws),
    n_admissible = n,
    n_failed = length(draws) - n
  )
}

.confint_named_kernel_psi_bootstrap <- function(object, level, nsim, seed) {
  .validate_psi_bootstrap_level(level)
  if (
    !is.numeric(nsim) ||
      length(nsim) != 1L ||
      !is.finite(nsim) ||
      nsim < 2 ||
      nsim > .Machine$integer.max ||
      nsim != floor(nsim)
  ) {
    cli::cli_abort(c(
      "The Psi bootstrap needs at least two draws.",
      ">" = "Supply a finite integer {.arg nsim} of at least two."
    ))
  }
  if (!is.null(seed) && (
    !is.numeric(seed) ||
      length(seed) != 1L ||
      !is.finite(seed) ||
      abs(seed) > .Machine$integer.max ||
      seed != floor(seed)
  )) {
    cli::cli_abort(c(
      "{.arg seed} must be NULL or one integer between -2147483647 and 2147483647.",
      ">" = "Use {.code seed = 42L} for reproducible draws or {.code seed = NULL}."
    ))
  }

  data <- object$tmb_data
  if (
    !identical(as.integer(data$use_exact_pair_marginal), 1L) ||
      !identical(as.numeric(data$exact_sigma_eps), 0) ||
      !identical(as.integer(data$exact_has_known_V), 0L) ||
      !isTRUE(object$opt$convergence == 0L) ||
      !isTRUE(length(data$exact_y) == data$n_kernel_levels * data$n_traits)
  ) {
    cli::cli_abort(
      c(
        "Named-kernel Psi bootstrap requires a converged complete-data exact-zero Gaussian fit.",
        ">" = "Use the point estimates from {.fn extract_Sigma} for other fits."
      ),
      class = "gllvmTMB_kernel_derived_interval_unsupported"
    )
  }
  kernels <- as.character(object$kernel_levels$name)
  units <- rownames(object$kernel_matrices[[1L]])
  traits <- levels(object$data[[object$trait_col]])
  rank <- as.integer(data$kernel_rank)
  unit_col <- utils::tail(make.unique(c(traits, ".unit")), 1L)
  matrices <- object$kernel_matrices
  if (length(rank) != 2L || anyNA(rank) || any(rank < 1L)) {
    cli::cli_abort(c(
      "The fit does not retain both kernel ranks.",
      ">" = "Refit the model before requesting bootstrap intervals."
    ))
  }

  extract <- function(fit) {
    by_tier <- lapply(kernels, function(k) {
      suppressMessages(extract_Sigma(fit, level = k, part = "unique")$s)
    })
    if (
      !all(vapply(by_tier, function(x) identical(names(x), traits), logical(1)))
    ) {
      cli::cli_abort(c(
        "Bootstrap Psi trait order differs from the parent.",
        ">" = "Refit with the traits in the same order as in the original model."
      ))
    }
    unlist(stats::setNames(by_tier, kernels))
  }
  estimate <- extract(object)
  response <- .gllvmTMB_simulate_exact_pair_nsim_from_fit(object, nsim, seed)
  control <- .bootstrap_refit_args(object, "confint")$control
  lhs <- as.call(c(list(as.name("traits")), lapply(traits, as.name)))
  tier <- function(i) {
    substitute(
      kernel_latent(
        unit,
        K = matrices[[i]],
        d = rank[[i]],
        name = kernels[[i]],
        unique = TRUE
      ),
      list(unit = as.name(unit_col), i = i)
    )
  }
  formula <- stats::as.formula(
    call("~", lhs, call("+", call("+", 1, tier(1L)), tier(2L))),
    env = environment()
  )
  coords <- cbind(data$exact_unit_id + 1L, data$exact_trait_id + 1L)
  draws <- lapply(seq_len(nsim), function(j) {
    tryCatch(
      {
        y <- matrix(
          NA_real_,
          length(units),
          length(traits),
          dimnames = list(NULL, traits)
        )
        y[coords] <- response[data$exact_eta_index + 1L, j]
        wide <- as.data.frame(y)
        wide[[unit_col]] <- factor(units, levels = units)
        fit <- gllvmTMB(
          formula,
          data = wide,
          family = stats::gaussian(),
          unit = unit_col,
          cluster = unit_col,
          known_sigma_eps = 0,
          control = control,
          silent = TRUE
        )
        td <- fit$tmb_data
        if (
          !isTRUE(fit$opt$convergence == 0) ||
            !is.finite(fit$opt$objective) ||
            !identical(as.integer(td$use_exact_pair_marginal), 1L) ||
            !identical(as.numeric(td$exact_sigma_eps), 0) ||
            !identical(as.character(fit$kernel_levels$name), kernels) ||
            !identical(fit$kernel_matrices, matrices) ||
            length(td$exact_y) != length(y) ||
            !identical(
              as.numeric(td$exact_y),
              y[cbind(td$exact_unit_id + 1L, td$exact_trait_id + 1L)]
            )
        ) {
          return(NULL)
        }
        par <- fit$opt$par
        gradient <- as.numeric(fit$tmb_obj$gr(par))
        psi <- which(names(par) == "psi_kernel_variance")
        if (
          length(psi) != length(estimate) ||
            any(par[psi] < 0) ||
            length(gradient) != length(par) ||
            any(!is.finite(gradient))
        ) {
          return(NULL)
        }
        boundary <- psi[par[psi] <= 1e-8]
        if (any(gradient[boundary] < -1e-8)) {
          return(NULL)
        }
        gradient[boundary[gradient[boundary] >= 0]] <- 0
        if (max(abs(gradient)) > 0.01) {
          return(NULL)
        }
        extract(fit)
      },
      error = function(e) NULL
    )
  })
  out <- .psi_bootstrap_summary(estimate, draws, level)
  out$kernel <- rep(kernels, each = length(traits))
  out$trait <- rep(traits, times = length(kernels))
  out[c("kernel", "trait", setdiff(names(out), c("kernel", "trait")))]
}
