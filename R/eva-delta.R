## Per-observation EVA approximation error, Delta_i (issue #938).
##
## Holding the fitted variational distribution fixed, compare the univariate
## Gaussian quadrature expectation of the log density with its second-order
## Taylor surrogate. This is a diagnostic, not an optimisation procedure.
##
## Audit scope: the supplied caller section was empty, and the existing
## test files were not supplied. Repository-wide caller and test
## compatibility therefore remains unverified.

.eva_delta_abort <- function(message, guidance) {
  cli::cli_abort(c("{message}", ">" = "{guidance}"))
}

.eva_delta_vector <- function(x) {
  is.numeric(x) && !is.complex(x) && is.null(dim(x)) &&
    length(x) > 0L && all(is.finite(x))
}

.eva_delta_scalar <- function(x) {
  .eva_delta_vector(x) && length(x) == 1L
}

.eva_delta_family <- function(family, gaussian_sd) {
  if (!.eva_delta_scalar(family) || !family %in% c(0L, 1L, 2L)) {
    .eva_delta_abort(
      "family must be 0 (Gaussian), 1 (binomial-logit) or 2 (Poisson-log).",
      "Supply one numeric family code from the EVA template."
    )
  }
  if (family == 0L &&
      (!.eva_delta_scalar(gaussian_sd) || gaussian_sd <= 0)) {
    .eva_delta_abort(
      "gaussian_sd must be a finite positive numeric scalar.",
      "Supply the known Gaussian standard deviation."
    )
  }
  invisible(TRUE)
}

.eva_delta_order <- function(H) {
  if (!.eva_delta_scalar(H) || H < 1 || H > .Machine$integer.max ||
      H != floor(H) || H %% 2 != 1) {
    .eva_delta_abort(
      "H must be a positive odd integer scalar.",
      "Choose a supported odd Gauss-Hermite quadrature order such as 21L."
    )
  }
  invisible(TRUE)
}

.eva_delta_trials <- function(n_trials, n, family) {
  if (family != 1L && is.null(n_trials)) return(invisible(TRUE))
  if (!.eva_delta_vector(n_trials) || length(n_trials) != n) {
    .eva_delta_abort(
      "n_trials must be a finite numeric vector with one entry per observation.",
      "Supply a trial count for each observation without implicit recycling."
    )
  }
  if (family == 1L &&
      any(n_trials < 0 | n_trials != floor(n_trials))) {
    .eva_delta_abort(
      "Binomial n_trials must contain non-negative integers.",
      "Supply the observed number of trials for each binomial response."
    )
  }
  invisible(TRUE)
}

.eva_delta_response <- function(y, n_trials, family) {
  if (!.eva_delta_vector(y)) {
    .eva_delta_abort(
      "y must be a non-empty finite numeric vector.",
      "Supply the observed responses without missing or infinite values."
    )
  }
  .eva_delta_trials(n_trials, length(y), family)
  if (family != 0L && any(y < 0 | y != floor(y))) {
    .eva_delta_abort(
      "Count responses in y must be non-negative integers.",
      "Supply observed binomial successes or Poisson counts."
    )
  }
  if (family == 1L && any(y > n_trials)) {
    .eva_delta_abort(
      "Binomial responses in y cannot exceed n_trials.",
      "Check that each success count is at most its corresponding trial count."
    )
  }
  invisible(TRUE)
}

.eva_delta_inputs <- function(y, n_trials, mu, v, family, gaussian_sd) {
  .eva_delta_family(family, gaussian_sd)
  n <- length(y)
  trials_required <- family == 1L || !is.null(n_trials)
  if ((trials_required && length(n_trials) != n) ||
      length(mu) != n || length(v) != n) {
    .eva_delta_abort(
      "y, n_trials, mu and v must have equal length.",
      "Provide one response, trial count, mean and variance per observation."
    )
  }
  if (!.eva_delta_vector(mu) || !.eva_delta_vector(v) || any(v < 0)) {
    .eva_delta_abort(
      "mu must be finite and v finite and non-negative.",
      "Supply non-empty numeric predictor means and non-negative variances."
    )
  }
  .eva_delta_response(y, n_trials, family)
  invisible(TRUE)
}

.eva_delta_finite <- function(x, quantity) {
  if (any(!is.finite(x))) {
    .eva_delta_abort(
      sprintf("Non-finite %s in the EVA delta diagnostic.", quantity),
      "Check predictor magnitudes, variances, response counts and Gaussian scale."
    )
  }
  x
}

## Full log density over an n_obs x H matrix of linear predictors.
## family: 0 Gaussian, 1 binomial-logit, 2 Poisson-log.
.eva_delta_log_density <- function(y, n_trials, eta, family, gaussian_sd) {
  .eva_delta_family(family, gaussian_sd)
  .eva_delta_response(y, n_trials, family)
  if (!is.matrix(eta) || !is.numeric(eta) || is.complex(eta) ||
      nrow(eta) != length(y) || ncol(eta) < 1L ||
      any(!is.finite(eta))) {
    .eva_delta_abort(
      "eta must be a finite numeric matrix with one row per observation and at least one column.",
      "Construct an observation-by-quadrature-node matrix of linear predictors."
    )
  }

  out <- if (family == 0L) {
    stats::dnorm(y, mean = eta, sd = gaussian_sd, log = TRUE)
  } else if (family == 1L) {
    ## Avoid cancellation and Inf - Inf for large positive logits.
    successes <- as.numeric(y)
    failures <- as.numeric(n_trials) - successes
    lchoose(n_trials, y) -
      successes * .eva_softplus_R(-eta) -
      failures * .eva_softplus_R(eta)
  } else {
    as.numeric(y) * eta - exp(eta) - lgamma(as.numeric(y) + 1)
  }

  ## Distribution helpers can drop dimensions when H = 1, particularly
  ## when a vector argument has the same length as the predictor matrix.
  if (length(out) != length(eta)) {
    .eva_delta_abort(
      "The log-density calculation returned an incompatible number of values.",
      "Check the response lengths and observation-by-node predictor matrix."
    )
  }
  if (!identical(dim(out), dim(eta))) {
    dim(out) <- dim(eta)
    dimnames(out) <- dimnames(eta)
  }
  .eva_delta_finite(out, "log density")
}

## Second derivative of the log density at eta = mu.
.eva_delta_curvature <- function(n_trials, mu, family, gaussian_sd) {
  .eva_delta_family(family, gaussian_sd)
  if (!.eva_delta_vector(mu)) {
    .eva_delta_abort(
      "mu must be a non-empty finite numeric vector.",
      "Supply one finite linear-predictor mean per observation."
    )
  }
  .eva_delta_trials(n_trials, length(mu), family)
  out <- if (family == 0L) {
    rep(-1 / gaussian_sd^2, length(mu))
  } else if (family == 1L) {
    p <- stats::plogis(mu)
    -as.numeric(n_trials) * p * stats::plogis(-mu)
  } else {
    -exp(mu)
  }
  .eva_delta_finite(out, "curvature")
}

.eva_delta_surrogate <- function(y, n_trials, mu, v, family, gaussian_sd = 1) {
  .eva_delta_inputs(y, n_trials, mu, v, family, gaussian_sd)
  out <- drop(.eva_delta_log_density(
    y, n_trials, matrix(mu, ncol = 1L), family, gaussian_sd
  )) + 0.5 * v * .eva_delta_curvature(n_trials, mu, family, gaussian_sd)
  .eva_delta_finite(out, "Taylor surrogate")
}

## Delta_i = E_GH[log p(y | eta)] - surrogate, eta ~ N(mu, v).
.eva_delta_i <- function(y, n_trials, mu, v, family, gaussian_sd = 1, H = 21L) {
  .eva_delta_inputs(y, n_trials, mu, v, family, gaussian_sd)
  .eva_delta_order(H)
  rule <- tryCatch(
    .va_r3_gh_rule(as.integer(H)),
    error = function(e) {
      .eva_delta_abort(
        sprintf("Could not construct the Gauss-Hermite rule: %s",
                conditionMessage(e)),
        "Choose a supported odd quadrature order such as 21L."
      )
    }
  )
  if (!is.list(rule) || is.data.frame(rule) || !is.null(dim(rule)) ||
      !.eva_delta_vector(rule[["nodes"]]) ||
      !.eva_delta_vector(rule[["weights"]]) ||
      length(rule[["nodes"]]) != H || length(rule[["weights"]]) != H ||
      any(rule[["weights"]] < 0) || !any(rule[["weights"]] > 0)) {
    .eva_delta_abort(
      "The Gauss-Hermite rule returned invalid nodes or weights.",
      "Use a supported quadrature order and check the quadrature rule implementation."
    )
  }
  nodes <- rule[["nodes"]]
  weights <- rule[["weights"]]
  weight_sum <- sum(weights)
  if (!is.finite(weight_sum) ||
      !isTRUE(all.equal(as.numeric(weight_sum), sqrt(pi),
                        tolerance = 1e-8))) {
    .eva_delta_abort(
      "The Gauss-Hermite weights do not sum to sqrt(pi).",
      "Use the unnormalised Gauss-Hermite rule expected by the EVA diagnostic."
    )
  }

  scale <- sqrt(2 * v)
  overflow <- !is.finite(scale)
  if (any(overflow)) {
    scale[overflow] <- sqrt(v[overflow]) * sqrt(2)
  }
  eta <- mu + scale %o% nodes
  ell <- .eva_delta_log_density(y, n_trials, eta, family, gaussian_sd)
  expected <- drop(ell %*% weights) / sqrt(pi)
  out <- unname(expected - .eva_delta_surrogate(
    y, n_trials, mu, v, family, gaussian_sd
  ))
  .eva_delta_finite(out, "per-observation delta")
}

## Concentration diagnostics use absolute errors. The total remains signed.
.eva_delta_summary <- function(delta, probs = c(0.5, 0.9, 0.95, 0.99, 1)) {
  if (!.eva_delta_vector(delta)) {
    .eva_delta_abort(
      "delta must be a non-empty finite numeric vector.",
      "Supply the per-observation output of .eva_delta_i()."
    )
  }
  if (!.eva_delta_vector(probs) || any(probs < 0 | probs > 1)) {
    .eva_delta_abort(
      "probs must be a non-empty finite numeric vector in [0, 1].",
      "Choose quantile probabilities between zero and one, inclusive."
    )
  }
  a <- abs(delta)
  total_abs <- sum(a)
  if (!is.finite(total_abs)) {
    .eva_delta_abort(
      "The total absolute delta is non-finite.",
      "Check the per-observation errors for extreme values before summarising."
    )
  }
  ord <- order(a, decreasing = TRUE)
  k10 <- ceiling(0.1 * length(a))
  cum <- cumsum(as.numeric(a[ord]))
  list(
    n = length(delta),
    total = sum(delta),
    max_abs = max(a),
    which_max = which.max(a),
    quantiles = stats::quantile(a, probs = probs, names = TRUE),
    top_decile_share = if (total_abs > 0) sum(a[ord][seq_len(k10)]) / total_abs else NA_real_,
    n_for_half = if (total_abs > 0) {
      which(cum >= 0.5 * total_abs * (1 - 1e-12))[1L]
    } else NA_integer_
  )
}

## Extract the fitted predictor moments and the objective's original data.
## TMB stores its objective environment as an environment; lightweight
## diagnostic fixtures may use an equivalent list.
.eva_delta_from_fit <- function(fit, H = 21L) {
  if (!is.list(fit) || is.data.frame(fit) || !is.null(dim(fit))) {
    .eva_delta_abort(
      "fit must be an EVA fit list.",
      "Supply the complete result of .eva_fit()."
    )
  }
  rep <- fit[["report"]]
  if (!is.list(rep) || is.data.frame(rep) || !is.null(dim(rep)) ||
      is.null(rep[["mu_by_obs"]]) || is.null(rep[["v_by_obs"]])) {
    .eva_delta_abort(
      "fit has no usable report (mu_by_obs / v_by_obs); the EVA fit did not return one.",
      "Refit EVA and retain its per-observation predictor means and variances."
    )
  }
  .eva_delta_order(H)
  status <- fit[["status"]]
  if (is.null(status) ||
      ((is.character(status) || is.logical(status)) &&
       is.null(dim(status)) && length(status) == 1L && is.na(status))) {
    status <- "unknown"
  } else if (!is.character(status) || !is.null(dim(status)) ||
             length(status) != 1L || !nzchar(trimws(status))) {
    .eva_delta_abort(
      "fit$status must be a non-empty character scalar when supplied.",
      "Use the original EVA fit status rather than a convergence vector."
    )
  }
  status <- unname(status)

  objective <- fit[["objective"]]
  if (!is.list(objective) || is.data.frame(objective) ||
      !is.null(dim(objective))) {
    .eva_delta_abort(
      "fit$objective must be an EVA objective list.",
      "Retain the objective returned by .eva_fit() together with its data."
    )
  }
  env <- objective[["env"]]
  if (!(is.environment(env) ||
        (is.list(env) && !is.data.frame(env) && is.null(dim(env))))) {
    .eva_delta_abort(
      "fit$objective$env must be an environment or list.",
      "Supply the original objective environment containing the EVA data."
    )
  }
  d <- env[["data"]]
  if (!is.list(d) || is.data.frame(d) || !is.null(dim(d))) {
    .eva_delta_abort(
      "fit$objective$env$data must be an EVA data list.",
      "Retain the original responses, trial counts, family and observation indices."
    )
  }
  required <- c("y", "family", "unit_id", "trait_id")
  absent <- required[vapply(required, function(nm) is.null(d[[nm]]), logical(1))]
  if (length(absent)) {
    .eva_delta_abort(
      sprintf("EVA objective data are missing: %s.", paste(absent, collapse = ", ")),
      "Restore the required fields from the data supplied to the EVA objective."
    )
  }

  family <- d[["family"]]
  gaussian_sd <- d[["gaussian_sd"]]
  trials <- d[["n_trials"]]
  .eva_delta_family(family, gaussian_sd)
  family <- as.integer(family)
  if (family == 1L && is.null(trials)) {
    .eva_delta_abort(
      "EVA objective data are missing: n_trials.",
      "Restore the binomial trial counts supplied to the EVA objective."
    )
  }
  if (family != 0L && is.null(gaussian_sd)) gaussian_sd <- 1

  moment <- function(x, name) {
    if (!is.numeric(x) || is.complex(x) || !length(x) ||
        any(!is.finite(x)) ||
        (!is.null(dim(x)) && sum(dim(x) > 1L) > 1L)) {
      .eva_delta_abort(
        sprintf("fit$report$%s must contain finite numeric observation values.", name),
        "Use the original per-observation predictor moments from the EVA report."
      )
    }
    as.numeric(x)
  }
  mu <- moment(rep[["mu_by_obs"]], "mu_by_obs")
  v <- moment(rep[["v_by_obs"]], "v_by_obs")
  .eva_delta_inputs(d[["y"]], trials, mu, v, family, gaussian_sd)

  for (nm in c("unit_id", "trait_id")) {
    ix <- d[[nm]]
    if (!.eva_delta_vector(ix) || length(ix) != length(mu) ||
        any(ix < 0 | ix != floor(ix) | ix > .Machine$integer.max)) {
      .eva_delta_abort(
        sprintf("%s must contain one non-negative integer index per observation.", nm),
        "Supply the observation indices used to build the EVA objective."
      )
    }
  }

  if (!identical(status, "healthy")) {
    warning("The EVA fit is not healthy (status '", status,
            "'); Delta_i describes a point that is not a verified optimum.",
            call. = FALSE)
  }
  delta <- .eva_delta_i(d[["y"]], trials, mu, v, family = family,
                        gaussian_sd = gaussian_sd, H = H)
  data <- data.frame(
    obs = seq_along(delta),
    unit_id = as.integer(d[["unit_id"]]),
    trait_id = as.integer(d[["trait_id"]]),
    mu = mu,
    v = v,
    surrogate = .eva_delta_surrogate(d[["y"]], trials, mu, v, family,
                                     gaussian_sd),
    delta = delta
  )
  list(data = data, summary = .eva_delta_summary(delta), H = as.integer(H))
}
