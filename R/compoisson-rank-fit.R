.compoisson_rank_tape <- function(data, ranks, exponent = 1, scale = 1,
                                 right_loading_sign = 1) {
  traits <- max(data$trait_index) + 1L
  if (length(ranks) != 2L || !all(ranks %in% 0:1)) {
    cli::cli_abort(c(
      "This COM-Poisson fitting route supports ranks zero and one for two sources.",
      ">" = "Use rank 0 or 1 for each of the two named kernels."
    ))
  }
  totals <- rowsum(cbind(y = data$count_sum, n = data$observed_count), data$trait_index)
  totals <- totals[as.character(seq_len(traits) - 1L), , drop = FALSE]
  if (anyNA(totals) || any(totals[, "y"] <= 0)) {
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
  exponent <- exp(parameters[names(parameters) == "log_exponent"])
  if (length(exponent) != 1L || !is.finite(exponent) || exponent <= 0) {
    stop("COM-Poisson exponent is outside the finite positive domain.", call. = FALSE)
  }
  loss <- as.numeric(tape$fn(parameters))
  tail <- .compoisson_rank_tail(tape$report(), exponent, data$support_log_factorial)
  if (!is.finite(loss) || !is.finite(tail) || tail > 1e-11) {
    stop("COM-Poisson reported mode fails the finite partition check.", call. = FALSE)
  }
  list(loss = loss, tail = tail)
}

.compoisson_rank_fit_start <- function(data, ranks, exponent, scale, right_loading_sign = 1) {
  tape <- .compoisson_rank_tape(data, ranks, exponent, scale, right_loading_sign)
  sd <- names(tape$par) %in% c("sd_left", "sd_right")
  lower <- ifelse(sd, 0, -Inf)
  initial <- tape$par
  initial[sd] <- initial[sd]^2
  messages <- character()
  memo <- new.env(parent = emptyenv())

  pack <- function(theta) {
    if (any(theta[sd] < 0)) stop("A source variance is negative.", call. = FALSE)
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
  gradient <- function(theta, check_boundary = FALSE, inward = TRUE) {
    if (!is.finite(objective(theta))) stop("Outer gradient requested outside the checked domain.")
    packed <- pack(theta)
    loss_score <- as.vector(tape$gr(packed))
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
          as.vector(tape$gr(probe))[j] / (2 * probe[j])
        }, numeric(1L))
        loss_score[j] <- 2 * slopes[2L] - slopes[1L]
        if (check_boundary) {
          tight <- 2 * slopes[3L] - slopes[2L]
          difference <- max(difference, abs(loss_score[j] - tight))
          loss_score[j] <- tight
        }
      }
    }
    if (any(!is.finite(loss_score))) stop("The native COM-Poisson gradient is nonfinite.")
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
    if (failed) stop("The native optimizer did not return an endpoint.")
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
      if (max(abs(stencil - t(stencil))) > 1e-4) stop("The free information stencil is asymmetric.")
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
      if (!accepted) stop("Free-face refinement did not improve the checked objective.")
    }
    score <- gradient(theta, check_boundary = TRUE)
    information <- min(eigen(hessian(theta), symmetric = TRUE, only.values = TRUE)$values)
    if (max(abs(score[free])) > 1e-5 || any(score[active] < -1e-5) ||
        attr(score, "boundary_difference") > 1e-5 || information <= 0 ||
        any(theta[sd & !active] < 1e-8)) {
      stop("COM-Poisson free score, variance boundary or information check failed.")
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
  tape <- .compoisson_rank_tape(full_data, fit$ranks)
  if (!identical(names(tape$par), names(fit$packed))) {
    cli::cli_abort(c(
      "The COM-Poisson training and scoring parameter orders differ.",
      ">" = "Report this error with the model formula, kernel names, and fold assignment."
    ))
  }
  n_held <- sum(full_data$observed_count) - fit$nobs
  joint <- .compoisson_rank_evaluate(tape, fit$packed, full_data)
  held <- -joint$loss - fit$loglik
  if (n_held <= 0 || !is.finite(held) || held > 0) {
    cli::cli_abort(c(
      "The COM-Poisson fit did not produce a valid held-block score.",
      ">" = "Check that the held groups contain observed counts. If they do, report the failing fold and model."
    ))
  }
  list(log_score = held, n_train = fit$nobs, n_held = n_held, tail = joint$tail)
}
