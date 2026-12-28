# Prepare response replacement in MODEL-row order (the order simulate() uses).
# Keep a two-column response as a matrix column rather than trying to invert
# arbitrary expressions such as cbind(s, n - s), or changing their RHS inputs.
.bootstrap_response_setup <- function(
  fit,
  formula = .reconstruct_multi_formula(fit),
  allow_censored = FALSE,
  call = rlang::caller_env()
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
  observed <- td$is_y_observed
  if (is.null(observed)) {
    observed <- rep(1L, nrow(data))
  }
  # Refs #2177: uncensored rows do not record a censoring limit on the fitted
  # object, so simulated counts cannot be re-censored and reusing the original
  # censoring indicator biases refits upward or aborts on zero draws.
  if (!isTRUE(allow_censored)) {
    cens_rows <- !is.na(td$family_id_vec) & td$family_id_vec == 21L
    if (length(cens_rows) == nrow(data) && any(cens_rows)) {
      obs <- !is.na(observed) & observed != 0L
      cens_limit <- td$cens_limit
      has_right_censored <- if (
        !is.null(cens_limit) && length(cens_limit) == nrow(data)
      ) {
        any(cens_rows & obs & is.finite(cens_limit) & cens_limit > 0)
      } else if (paired) {
        any(cens_rows & obs & !is.na(raw[, 2L]) & raw[, 2L] != 0)
      } else {
        FALSE
      }
      if (has_right_censored) {
        cli::cli_abort(
          c(
            "Parametric bootstrap refits are not supported for {.fn censored_poisson} fits with right-censored rows.",
            "x" = paste0(
              "Uncensored rows do not record a censoring limit on the fitted object, ",
              "and reusing the original censoring indicator on simulated counts ",
              "would misclassify uncensored draws or fail on zero counts."
            ),
            ">" = paste0(
              "Use Wald or profile intervals (e.g. {.fn confint} or {.fn profile_ci_total_variance}), ",
              "or point estimates from {.fn extract_Sigma}."
            )
          ),
          class = c(
            "gllvmTMB_bootstrap_censored_poisson_unsupported",
            "gllvmTMB_bootstrap_refit_unsupported"
          ),
          call = call
        )
      }
    }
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
  y[response$observed == 0L] <- NA_real_
  if (response$paired) {
    second <- response$second
    b <- response$binomial
    second[b] <- response$trials[b] - y[b]
    second[response$observed == 0L] <- NA_real_
    data[[response$name]] <- cbind(y, second)
  } else {
    data[[response$name]] <- y
  }
  data
}
