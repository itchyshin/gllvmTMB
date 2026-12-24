# Prepare response replacement in MODEL-row order (the order simulate() uses).
# Keep a two-column response as a matrix column rather than trying to invert
# arbitrary expressions such as cbind(s, n - s), or changing their RHS inputs.
.bootstrap_response_setup <- function(
  fit,
  formula = .reconstruct_multi_formula(fit)
) {
  data <- fit$data
  lhs <- fit$formula[[2L]]
  raw <- eval(lhs, data, environment(fit$formula))
  paired <- is.matrix(raw) && ncol(raw) == 2L
  name <- if (is.symbol(lhs) && !paired) {
    as.character(lhs)
  } else {
    utils::tail(make.unique(c(names(data), ".bootstrap_response")), 1L)
  }
  formula[[2L]] <- as.name(name)
  td <- fit$tmb_data
  binomial <- td$family_id_vec %in% c(1L, 8L, 19L)
  # family_id_vec is the engine's per-row vector, never trait-level family.
  if (!length(binomial)) {
    binomial <- rep(FALSE, nrow(data))
  }
  # censored_poisson (fid 21): column 2 is a 0/1 right-censoring indicator,
  # not a binomial failure count. The stored limit is 0 on originally
  # uncensored rows and C >= 1 on originally censored rows (#2177).
  censored_poisson <- td$family_id_vec == 21L
  if (!length(censored_poisson)) {
    censored_poisson <- rep(FALSE, nrow(data))
  }
  cens_limit <- td$cens_limit
  if (is.null(cens_limit) || length(cens_limit) != nrow(data)) {
    cens_limit <- rep(0, nrow(data))
  }
  observed <- td$is_y_observed
  if (is.null(observed)) {
    observed <- rep(1L, nrow(data))
  }
  weights <- NULL
  trial_weights <- td$family_id_vec %in% c(1L, 8L)
  if (!paired && any(trial_weights)) {
    weights <- td$weights_i %||% rep(1, nrow(data))
    weights[trial_weights] <- td$n_trials[trial_weights]
  } else if (isTRUE(fit$likelihood_weights$active)) {
    weights <- td$weights_i
  }
  # Unit weights carry no trial-count or likelihood information. Omit them
  # rather than changing an unweighted call's contract (isdm_sources() refuses
  # every explicit weights argument, including an all-unit vector).
  if (!is.null(weights) && all(weights == 1)) {
    weights <- NULL
  }
  list(
    data = data,
    formula = formula,
    name = name,
    paired = paired,
    second = if (paired) raw[, 2L] else NULL,
    binomial = binomial,
    censored_poisson = censored_poisson,
    cens_limit = as.numeric(cens_limit),
    trials = td$n_trials,
    observed = observed,
    weights = weights,
    missing = if (any(observed == 0L)) {
      miss_control(response = "include")
    } else {
      NULL
    }
  )
}

.bootstrap_response_data <- function(response, y) {
  data <- response$data
  if (length(y) != nrow(data)) {
    cli::cli_abort(
      "Simulated response length differs from the fitted model row count."
    )
  }
  y <- as.numeric(y)
  if (isTRUE(response$paired) && any(response$censored_poisson)) {
    y <- .bootstrap_reapply_censored_poisson(response, y)
  }
  y[response$observed == 0L] <- NA_real_
  if (response$paired) {
    second <- response$second
    b <- response$binomial
    second[b] <- response$trials[b] - y[b]
    cp <- response$censored_poisson
    if (any(cp)) {
      second[cp] <- .bootstrap_censored_poisson_indicator(response, y)[cp]
    }
    second[response$observed == 0L] <- NA_real_
    data[[response$name]] <- cbind(y, second)
  } else {
    data[[response$name]] <- y
  }
  data
}

# Re-apply each originally censored row's stored limit to a simulated count.
# simulate() already caps those rows; this keeps the refit response on the
# same support if a caller supplies an uncapped draw. Originally uncensored
# rows have no stored limit (cens_limit = 0) and stay uncensored.
.bootstrap_reapply_censored_poisson <- function(response, y) {
  cp <- response$censored_poisson
  C <- response$cens_limit
  limited <- cp & is.finite(C) & C >= 1
  y[limited] <- pmin(y[limited], C[limited])
  y
}

# A previously censored row is censored again only when the new count still
# reaches that row's limit. A draw below the limit, including zero, is an
# ordinary uncensored count (#2177).
.bootstrap_censored_poisson_indicator <- function(response, y) {
  C <- response$cens_limit
  as.numeric(is.finite(C) & C >= 1 & is.finite(y) & y >= C)
}
