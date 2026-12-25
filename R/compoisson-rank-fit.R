.compoisson_rank_check_ranks <- function(ranks) {
  if (!.compoisson_rank_numeric(ranks) || length(ranks) != 2L ||
      any(!is.finite(ranks)) || !all(ranks %in% 0:1)) {
    cli::cli_abort(c(
      "This COM-Poisson fitting route supports ranks zero and one for two sources.",
      ">" = "Use rank 0 or 1 for each of the two named kernels."
    ))
  }
  invisible(TRUE)
}

.compoisson_rank_check_data <- function(data) {
  fields <- c("compoisson_rank_objective", "observed_count", "count_sum",
              "log_factorial_sum", "support_log_factorial", "group_index",
              "trait_index", "left_root", "right_root")
  if (!is.list(data) || is.data.frame(data) || !is.null(dim(data)) ||
      !all(fields %in% names(data)) || anyDuplicated(names(data)) ||
      !.compoisson_rank_scalar(data[["compoisson_rank_objective"]]) ||
      data[["compoisson_rank_objective"]] != 1) {
    cli::cli_abort(c(
      "The COM-Poisson data must be a complete native rank objective list.",
      ">" = "Rebuild the objective data with {.fn .compoisson_rank_data} from counts, indices, and kernels."
    ))
  }
  n <- length(data$observed_count)
  if (!n || !.compoisson_rank_integer(data$observed_count, 1, Inf) ||
      !.compoisson_rank_integer(data$count_sum, 0, Inf) ||
      !.compoisson_rank_numeric(data$log_factorial_sum) ||
      any(!is.finite(data$log_factorial_sum)) || any(data$log_factorial_sum < 0) ||
      length(data$count_sum) != n || length(data$log_factorial_sum) != n ||
      !is.finite(sum(data$observed_count))) {
    cli::cli_abort(c(
      "The COM-Poisson cell statistics must be equally long finite nonnegative vectors with positive observation counts.",
      ">" = "Recompute the integer observation counts, count sums, and log factorial sums from measured responses."
    ))
  }
  if (!.compoisson_rank_integer(data$group_index, 0, .Machine$integer.max - 1) ||
      !.compoisson_rank_integer(data$trait_index, 0, .Machine$integer.max - 1) ||
      length(data$group_index) != n || length(data$trait_index) != n ||
      max(data$trait_index) != length(unique(data$trait_index)) - 1L ||
      max(data$group_index) != length(unique(data$group_index)) - 1L) {
    cli::cli_abort(c(
      "The COM-Poisson group and trait indices must be consecutive zero-based integers, one per cell.",
      ">" = "Rebuild the native data after subsetting so both index vectors start at zero without gaps."
    ))
  }
  groups <- max(data$group_index) + 1L
  for (root in list(data$left_root, data$right_root)) {
    if (!is.matrix(root) || !is.numeric(root) ||
        !typeof(root) %in% c("integer", "double") ||
        nrow(root) != groups || ncol(root) != groups ||
        any(!is.finite(root)) || any(diag(root) <= 0)) {
      cli::cli_abort(c(
        "Each COM-Poisson kernel root must be a finite square matrix with a positive diagonal covering the represented groups.",
        ">" = "Rebuild both Cholesky roots from positive definite kernels using the represented group order."
      ))
    }
  }
  .compoisson_rank_support(data$support_log_factorial)
  invisible(TRUE)
}

.compoisson_rank_parameters <- function(parameters) {
  if (!.compoisson_rank_numeric(parameters) || !length(parameters) ||
      is.null(names(parameters)) || anyNA(names(parameters)) ||
      any(!nzchar(names(parameters))) ||
      sum(names(parameters) == "log_exponent") != 1L) {
    cli::cli_abort(c(
      "COM-Poisson parameters must be a named numeric vector with exactly one log_exponent.",
      ">" = "Start with the tape's parameter vector and preserve its names and ordering."
    ))
  }
  exponent <- exp(parameters[names(parameters) == "log_exponent"])
  if (length(exponent) != 1L || !is.finite(exponent) || exponent <= 0) {
    cli::cli_abort(c(
      "COM-Poisson exponent is outside the finite positive domain.",
      ">" = "Choose a finite log_exponent whose exponential is finite and strictly positive."
    ))
  }
  if (any(!is.finite(parameters))) {
    cli::cli_abort(c(
      "COM-Poisson parameters must all be finite.",
      ">" = "Replace missing or infinite parameter values with finite starting estimates."
    ))
  }
  exponent
}

.compoisson_rank_tape <- function(data, ranks, exponent = 1, scale = 1,
                                 right_loading_sign = 1) {
  .compoisson_rank_check_ranks(ranks)
  if (!.compoisson_rank_scalar(exponent) || exponent <= 0) {
    cli::cli_abort(c(
      "The initial COM-Poisson exponent must be a finite positive number.",
      ">" = "Supply a single strictly positive starting exponent, such as {.code 1}."
    ))
  }
  if (!.compoisson_rank_scalar(scale) || scale <= 0) {
    cli::cli_abort(c(
      "The COM-Poisson starting scale must be a finite positive number.",
      ">" = "Supply a single strictly positive variance scale, such as {.code 1}."
    ))
  }
  if (!.compoisson_rank_numeric(right_loading_sign) || !length(right_loading_sign) ||
      any(!is.finite(right_loading_sign)) || !all(right_loading_sign %in% c(-1, 1))) {
    cli::cli_abort(c(
      "The right_loading_sign vector must contain only positive or negative one.",
      ">" = "Use {.code 1}, {.code -1}, or a nonempty repeating vector of these signs."
    ))
  }
  .compoisson_rank_check_data(data)
  traits <- max(data$trait_index) + 1L
  totals <- rowsum(cbind(y = data$count_sum, n = data$observed_count), data$trait_index)
  totals <- totals[as.character(seq_len(traits) - 1L), , drop = FALSE]
  if (any(!is.finite(totals)) || any(totals[, "y"] <= 0)) {
    cli::cli_abort(c(
      "A training fit needs a positive measured count for each trait.",
      ">" = "Check that each training split retains at least one positive observation per trait."
    ))
  }
  initial_loading <- sqrt(scale) * rep_len(c(0.36, -0.24, 0.31), traits)
  right_loading <- initial_loading * rep_len(right_loading_sign, traits)
  parameters <- list(
    intercept = log((totals[, "y"] + 0.5) / (totals[, "n"] + 0.5)),
    log_exponent = log(exponent),
    sd_left = rep(0.55 * sqrt(scale), traits),
    sd_right = rep(0.55 * sqrt(scale), traits),
    loading_left = matrix(rep(initial_loading, ranks[1L]), nrow = traits, ncol = ranks[1L]),
    loading_right = matrix(rep(right_loading, ranks[2L]), nrow = traits, ncol = ranks[2L]),
    latent_left = matrix(0, ncol(data$left_root), traits + ranks[1L]),
    latent_right = matrix(0, ncol(data$right_root), traits + ranks[2L])
  )
  TMB::MakeADFun(data, parameters, random = c("latent_left", "latent_right"),
                 DLL = "gllvmTMB", silent = TRUE)
}

.compoisson_rank_evaluate <- function(tape, parameters, data) {
  if (!is.list(tape) || is.data.frame(tape) ||
      !is.function(tape[["fn"]]) || !is.function(tape[["report"]])) {
    cli::cli_abort(c(
      "The COM-Poisson tape must provide callable fn and report functions.",
      ">" = "Create a fresh objective tape with {.fn .compoisson_rank_tape} before evaluating parameters."
    ))
  }
  exponent <- .compoisson_rank_parameters(parameters)
  if (!is.null(tape[["par"]]) &&
      (!.compoisson_rank_numeric(tape[["par"]]) ||
       length(tape[["par"]]) != length(parameters) ||
       !identical(names(tape[["par"]]), names(parameters)))) {
    cli::cli_abort(c(
      "The COM-Poisson parameters do not match the tape parameter order or length.",
      ">" = "Use the parameter names and ordering from this tape's original parameter vector."
    ))
  }
  if (!is.list(data) || is.data.frame(data) ||
      !"support_log_factorial" %in% names(data)) {
    cli::cli_abort(c(
      "COM-Poisson evaluation needs data containing support_log_factorial.",
      ">" = "Pass the objective data used to construct the tape, including its partition support."
    ))
  }
  .compoisson_rank_support(data$support_log_factorial)
  value <- tape$fn(parameters)
  if (!is.numeric(value) || length(value) != 1L || !is.finite(value)) {
    cli::cli_abort(c(
      "COM-Poisson reported mode fails the finite partition check.",
      ">" = "Check the starting parameters and verify that the objective returns one finite loss."
    ))
  }
  loss <- as.numeric(value)
  tail <- .compoisson_rank_tail(tape$report(), exponent, data$support_log_factorial)
  if (!is.finite(tail) || tail > 1e-11) {
    cli::cli_abort(c(
      "COM-Poisson reported mode fails the finite partition check.",
      ">" = "Check the fitted rates and dispersion, and increase the partition support if necessary."
    ))
  }
  list(loss = loss, tail = tail)
}

.compoisson_rank_fit_start <- function(data, ranks, exponent, scale, right_loading_sign = 1) {
  tape <- .compoisson_rank_tape(data, ranks, exponent, scale, right_loading_sign)
  if (!is.list(tape) || !is.function(tape[["fn"]]) ||
      !is.function(tape[["gr"]]) || !is.function(tape[["report"]])) {
    cli::cli_abort(c(
      "The COM-Poisson optimizer needs a tape with objective, gradient, and report functions.",
      ">" = "Rebuild the native tape and verify that the package's compiled objective is available."
    ))
  }
  .compoisson_rank_parameters(tape$par)
  sd <- names(tape$par) %in% c("sd_left", "sd_right")
  lower <- ifelse(sd, 0, -Inf)
  initial <- tape$par
  initial[sd] <- initial[sd]^2
  messages <- character()
  memo <- new.env(parent = emptyenv())

  pack <- function(theta) {
    if (!.compoisson_rank_numeric(theta) || length(theta) != length(initial) ||
        any(!is.finite(theta))) {
      cli::cli_abort(c(
        "The COM-Poisson optimizer supplied an invalid parameter vector.",
        ">" = "Check the initial parameter dimensions and use finite starting values."
      ))
    }
    if (any(theta[sd] < 0)) {
      cli::cli_abort(c(
        "A source variance is negative.",
        ">" = "Use nonnegative source variances and retain the optimizer's lower bounds."
      ))
    }
    theta[sd] <- sqrt(theta[sd])
    theta
  }
  objective <- function(theta) {
    if (identical(theta, memo$theta)) return(memo$loss)
    attempt <- tryCatch(.compoisson_rank_evaluate(tape, pack(theta), data),
                        error = function(condition) {
                          messages <<- c(messages, conditionMessage(condition))
                          list(loss = Inf, tail = Inf)
                        })
    memo$theta <- theta
    memo$loss <- attempt$loss
    attempt$loss
  }
  native_gradient <- function(packed) {
    value <- tape$gr(packed)
    if (!is.numeric(value) || length(value) != length(packed)) {
      cli::cli_abort(c(
        "The native COM-Poisson gradient has an invalid type or length.",
        ">" = "Rebuild the tape and check that the gradient matches the fixed parameter vector."
      ))
    }
    as.vector(value)
  }
  gradient <- function(theta, check_boundary = FALSE, inward = TRUE) {
    if (!is.finite(objective(theta))) {
      cli::cli_abort(c(
        "Outer gradient requested outside the checked domain.",
        ">" = "Return to a finite objective value with a verified partition bound."
      ))
    }
    packed <- pack(theta)
    loss_score <- native_gradient(packed)
    positive <- sd & theta > 0
    loss_score[positive] <- loss_score[positive] / (2 * packed[positive])
    difference <- 0
    if (inward) {
      for (j in which(sd & theta == 0)) {
        steps <- if (check_boundary) c(1e-4, 5e-5, 2.5e-5) else c(1e-4, 5e-5)
        slopes <- vapply(steps, function(step) {
          probe <- packed
          probe[j] <- sqrt(step)
          .compoisson_rank_evaluate(tape, probe, data)
          native_gradient(probe)[j] / (2 * probe[j])
        }, numeric(1L))
        loss_score[j] <- 2 * slopes[2L] - slopes[1L]
        if (check_boundary) {
          tight <- 2 * slopes[3L] - slopes[2L]
          difference <- max(difference, abs(loss_score[j] - tight))
          loss_score[j] <- tight
        }
      }
    }
    if (any(!is.finite(loss_score)) || !is.finite(difference)) {
      cli::cli_abort(c(
        "The native COM-Poisson gradient is nonfinite.",
        ">" = "Check the dispersion, variance starting values, and partition support before retrying."
      ))
    }
    attr(loss_score, "boundary_difference") <- difference
    loss_score
  }
  solver <- tryCatch(
    withCallingHandlers(stats::nlminb(initial, objective, gradient, lower = lower,
      control = list(eval.max = 200L, iter.max = 120L, rel.tol = 1e-13, x.tol = 1e-12)),
      warning = function(condition) {
        messages <<- c(messages, conditionMessage(condition))
        invokeRestart("muffleWarning")
      }),
    error = identity
  )
  failed <- inherits(solver, "error")
  raw <- list(parameters = if (failed) initial else setNames(solver$par, names(initial)),
              code = if (failed) NA_integer_ else solver$convergence,
              message = if (failed) conditionMessage(solver) else solver$message,
              loglik = if (failed) NA_real_ else -solver$objective)
  theta <- raw$parameters
  active <- sd & theta == 0
  check <- tryCatch({
    if (failed) {
      cli::cli_abort(c(
        "The native optimizer did not return an endpoint.",
        ">" = "Inspect the optimizer message and rejected evaluations for this starting point."
      ))
    }
    active <- sd & theta <= 1e-6 & gradient(theta) >= 0
    theta[active] <- 0
    theta[sd & theta == 0 & !active] <- 1e-6
    free <- which(!active)
    hessian <- function(point) {
      stencil <- vapply(free, function(j) {
        delta <- 1e-4 * max(1, abs(point[j]))
        if (sd[j]) delta <- min(delta, point[j] / 4)
        upper <- lower <- point
        upper[j] <- upper[j] + delta
        lower[j] <- lower[j] - delta
        (gradient(upper, inward = FALSE)[free] -
           gradient(lower, inward = FALSE)[free]) / (2 * delta)
      }, numeric(length(free)))
      if (any(!is.finite(stencil)) || max(abs(stencil - t(stencil))) > 1e-4) {
        cli::cli_abort(c(
          "The free information stencil is asymmetric.",
          ">" = "Inspect the free parameter estimates and check the stability of nearby gradient evaluations."
        ))
      }
      (stencil + t(stencil)) / 2
    }
    for (iteration in seq_len(5L)) {
      score <- gradient(theta, inward = FALSE)[free]
      if (max(abs(score)) < 1e-7) break
      point <- objective(theta)
      factor <- chol(hessian(theta))
      step <- backsolve(factor, forwardsolve(t(factor), score))
      accepted <- FALSE
      for (halving in 0:18) {
        proposal <- theta
        proposal[free] <- theta[free] - step / 2^halving
        if (all(proposal[sd & !active] > 0) &&
            objective(proposal) <= point + 64 * .Machine$double.eps * abs(point)) {
          theta <- proposal
          accepted <- TRUE
          break
        }
      }
      if (!accepted) {
        cli::cli_abort(c(
          "Free-face refinement did not improve the checked objective.",
          ">" = "Inspect the fitted variances and compare the diagnostics from the other starting points."
        ))
      }
    }
    score <- gradient(theta, check_boundary = TRUE)
    information <- min(eigen(hessian(theta), symmetric = TRUE, only.values = TRUE)$values)
    if (max(abs(score[free])) > 1e-5 || any(score[active] < -1e-5) ||
        attr(score, "boundary_difference") > 1e-5 || information <= 0 ||
        any(theta[sd & !active] < 1e-8)) {
      cli::cli_abort(c(
        "COM-Poisson free score, variance boundary or information check failed.",
        ">" = "Inspect the boundary diagnostics and compare the other starts or a simpler rank configuration."
      ))
    }
    packed <- pack(theta)
    endpoint <- .compoisson_rank_evaluate(tape, packed, data)
    list(loglik = -endpoint$loss, tail = endpoint$tail, score = -as.vector(score),
         information = information, active = active, packed = packed, parameters = theta,
         converged = TRUE, diagnostic = NULL)
  }, error = function(condition) {
    list(loglik = NA_real_, parameters = theta, active = active, converged = FALSE,
         diagnostic = conditionMessage(condition))
  })
  c(check, list(initial = initial, raw = raw, refusals = messages))
}

.compoisson_rank_fit <- function(data, ranks) {
  .compoisson_rank_check_ranks(ranks)
  attempts <- list(.compoisson_rank_fit_start(data, ranks, 0.85, 1),
                   .compoisson_rank_fit_start(data, ranks, 1.35, 0.6))
  if (all(ranks == 1L)) {
    # Give the two loading axes a different initial orientation as well.
    attempts[[3L]] <- .compoisson_rank_fit_start(data, ranks, 1.1, 0.8,
                                                right_loading_sign = c(1, -1))
  }
  scores <- vapply(attempts, function(attempt) attempt$loglik, numeric(1L))
  eligible <- which(is.finite(scores))
  if (!length(eligible)) {
    reasons <- vapply(attempts, function(attempt) attempt$diagnostic, character(1L))
    details <- sprintf("Start %d (%s)", seq_along(attempts), reasons)
    return(list(converged = FALSE, loglik = NA_real_, fit = NULL, attempts = attempts,
                diagnostic = paste("No native COM-Poisson training start qualified.",
                                   paste(details, collapse = " "))))
  }
  chosen <- eligible[which.max(scores[eligible])]
  endpoint <- attempts[[chosen]]
  fit <- list(ranks = ranks, parameters = endpoint$parameters, packed = endpoint$packed,
              active = endpoint$active, information = endpoint$information,
              loglik = endpoint$loglik, tail = endpoint$tail, nobs = sum(data$observed_count))
  list(converged = TRUE, loglik = fit$loglik, nobs = fit$nobs,
       npar = length(fit$parameters), fit = fit, chosen = chosen, attempts = attempts)
}

.compoisson_rank_held_score <- function(fit, full_data) {
  if (!is.list(fit) || is.data.frame(fit) || !is.null(dim(fit)) ||
      !all(c("ranks", "packed", "nobs", "loglik") %in% names(fit)) ||
      !.compoisson_rank_scalar(fit[["loglik"]]) ||
      !.compoisson_rank_scalar(fit[["nobs"]]) ||
      fit[["nobs"]] < 1 || fit[["nobs"]] != floor(fit[["nobs"]])) {
    cli::cli_abort(c(
      "Held-block scoring needs a complete COM-Poisson training fit with finite loglik and positive integer nobs.",
      ">" = "Pass a converged training fit containing its ranks, packed parameters, likelihood, and observation count."
    ))
  }
  .compoisson_rank_check_ranks(fit$ranks)
  .compoisson_rank_parameters(fit$packed)
  .compoisson_rank_check_data(full_data)
  n_held <- sum(full_data$observed_count) - fit$nobs
  if (!is.finite(n_held) || n_held <= 0) {
    cli::cli_abort(c(
      "The COM-Poisson fit did not produce a valid held-block score.",
      ">" = "Check that the full data include measured observations beyond the training split."
    ))
  }
  tape <- .compoisson_rank_tape(full_data, fit$ranks)
  if (!identical(names(tape$par), names(fit$packed))) {
    cli::cli_abort(c(
      "The COM-Poisson training and scoring parameter orders differ.",
      ">" = "Report this error with the model formula, kernel names, and fold assignment."
    ))
  }
  joint <- .compoisson_rank_evaluate(tape, fit$packed, full_data)
  held <- -joint$loss - fit$loglik
  if (!is.finite(held) || held > 0) {
    cli::cli_abort(c(
      "The COM-Poisson fit did not produce a valid held-block score.",
      ">" = "Check that the held groups contain observed counts. If they do, report the failing fold and model."
    ))
  }
  list(log_score = held, n_train = fit$nobs, n_held = n_held, tail = joint$tail)
}
