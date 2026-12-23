# One observation per site and trait. The unique normals separate conditional
# on the shared score, so the integration uses p*k^2 evaluations per site.
.aghq_poisson_unique_objective <- function(data, par, grid) {
  n <- data$n_sites
  p <- data$n_traits
  cell <- 1L + data$site_id + n * data$trait_id
  Y <- numeric(n * p)
  Y[cell] <- data$y
  fixed <- which(names(par) == "b_fix")
  loading <- which(names(par) == "theta_rr_B")
  diagonal <- which(names(par) == "theta_diag_B")
  normal_constant <- log(2 * pi) / 2
  log_factorial <- lgamma(Y + 1)
  nodes <- drop(grid$nodes)
  k <- length(nodes)
  # Standard-normal quadrature weights include the change of measure.
  log_sum <- function(values) {
    shift <- do.call(pmax, unname(values))
    shift + log(Reduce(`+`, lapply(values, function(value) exp(value - shift))))
  }
  function(par) {
    base <- numeric(n * p)
    base[cell] <- drop(data$X_fix %*% par[fixed]) + data$offset_vec
    lambda <- par[loading]
    sd <- exp(par[diagonal])
    if (any(!is.finite(c(base, lambda, sd)))) return(Inf)

    outer_density <- function(shared) {
      eta <- base + rep(lambda, each = n) * rep(shared, p)
      sigma <- rep(sd, each = n)
      # Solve v + sigma*exp(eta + sigma*v) = sigma*y. The
      # zero-Psi limit avoids solving a disappearing random effect.
      z <- numeric(length(Y))
      active <- sigma > 0
      if (any(active)) {
        # Start from an upper bound on the root, so Newton steps
        # decrease monotonically for this convex score equation.
        z[active] <- pmin(sigma[active] * Y[active],
          pmax(0, (log(pmax(Y[active], 1)) - eta[active]) / sigma[active]))
      }
      for (i in seq_len(60L)) {
        mean <- exp(eta + sigma * z)
        step <- (sigma * (Y - mean) - z) / (1 + sigma^2 * mean)
        if (any(!is.finite(step))) return(rep(-Inf, n))
        z <- z + step
        if (max(abs(step)) < 1e-9) break
      }
      if (max(abs(step)) >= 1e-9) return(rep(-Inf, n))
      scale <- 1 / sqrt(1 + sigma^2 * exp(eta + sigma * z))
      terms <- lapply(seq_len(k), function(j) {
        u <- z + scale * nodes[j]
        log_mean <- eta + sigma * u
        Y * log_mean - exp(log_mean) - log_factorial -
          u^2 / 2 - normal_constant + grid$logw[j]
      })
      col_total <- log_sum(terms) + log(scale)
      rowSums(matrix(col_total, n, p)) + stats::dnorm(shared, log = TRUE)
    }
    # Golden-section searches share the density evaluations across sites.
    lo <- rep(-12, n)
    hi <- rep(12, n)
    ratio <- (sqrt(5) - 1) / 2
    left_point <- hi - ratio * (hi - lo)
    right_point <- lo + ratio * (hi - lo)
    left_value <- outer_density(left_point)
    right_value <- outer_density(right_point)
    for (i in seq_len(38L)) {
      if (any(!is.finite(left_value) | !is.finite(right_value))) return(Inf)
      keep_left <- left_value >= right_value
      hi <- ifelse(keep_left, right_point, hi)
      lo <- ifelse(keep_left, lo, left_point)
      candidate <- ifelse(keep_left, hi - ratio * (hi - lo),
                          lo + ratio * (hi - lo))
      value <- outer_density(candidate)
      old_left_point <- left_point
      left_point <- ifelse(keep_left, candidate, right_point)
      right_point <- ifelse(keep_left, old_left_point, candidate)
      old_left <- left_value
      left_value <- ifelse(keep_left, value, right_value)
      right_value <- ifelse(keep_left, old_left, value)
    }
    mode <- (lo + hi) / 2
    step <- 0.002
    peak <- outer_density(mode)
    curvature <- (2 * peak - outer_density(mode + step) -
                    outer_density(mode - step)) / step^2
    if (any(!is.finite(curvature) | curvature <= 0 | abs(mode) > 11.9)) return(Inf)
    scale <- 1 / sqrt(curvature)
    terms <- lapply(seq_len(k), function(j) {
      outer_density(mode + scale * nodes[j]) + grid$logw[j]
    })
    ans <- -sum(log_sum(terms) + log(scale))
    if (is.finite(ans)) ans else Inf
  }
}

.aghq_poisson_unique_fit <- function(data, opt, k, control) {
  start <- opt$par
  diagonal <- which(names(start) == "theta_diag_B")
  loading <- which(names(start) == "theta_rr_B")
  ridge <- control$aghq_ridge %||% 2
  fn <- .aghq_poisson_unique_objective(data, start, .gllvmTMB_aghq_grid(1L, k))
  # Optimise SDs with a small positive floor for TMB's log-SD report.
  floor_sd <- 1e-6
  convert <- function(par) {
    par[diagonal] <- log(pmax(par[diagonal], floor_sd))
    par
  }
  criterion <- function(par) {
    value <- fn(convert(par))
    if (!is.finite(value)) return(1e100)
    value + if (is.finite(ridge)) sum(par[loading]^2) / (2 * ridge^2) else 0
  }
  warm <- start
  warm[diagonal] <- pmax(exp(warm[diagonal]), 0.03)
  starts <- list(warm)
  if (!identical(control$aghq_multistart, FALSE)) {
    alternate <- warm
    alternate[diagonal] <- 0.4
    alternate[loading] <- ifelse(warm[loading] < 0, -0.4, 0.4)
    starts[[2L]] <- alternate
  }
  lower <- rep(-Inf, length(start))
  lower[diagonal] <- floor_sd
  fits <- lapply(starts, function(init) tryCatch(
    .aghq_poisson_optim(init, criterion, lower),
    error = function(e) NULL
  ))
  scores <- vapply(fits, function(fit) {
    if (is.null(fit) || fit$convergence != 0L) Inf else fit$value
  }, numeric(1))
  if (all(!is.finite(scores)) || min(scores) >= 1e100) return(NULL)
  best <- which.min(scores)
  fit <- fits[[best]]
  opt$par <- convert(fit$par)
  opt$objective <- fn(opt$par)
  opt$convergence <- fit$convergence
  opt$message <- fit$message
  opt$evaluations <- fit$counts
  opt$iterations <- NULL
  opt$optimizer_used <- "L-BFGS-B"
  opt$pass_history <- NULL
  opt$passes_requested <- NULL
  opt$passes_accepted <- NULL
  list(opt = opt, fn = fn, info = list(
    used = TRUE, k = as.integer(k), route = "poisson_rank1",
    blocks = c("z_B", "s_B"),
    nested_poisson = TRUE, ridge_tau = ridge, penalised = is.finite(ridge),
    optimizer = "L-BFGS-B", converged = TRUE, n_starts = length(starts),
    start_used = best, par_shift = max(abs(opt$par - start)),
    reason = "nested quadrature for rank-one Poisson shared and unique effects",
    ## `converged` is TRUE by construction here: the route does not measure it.
    stop_reason = paste0(fit$message, " (converged is TRUE by construction, not measured)")))
}

.aghq_poisson_report_backend <- function(obj, fn, par) {
  force(fn)
  obj$fn(par)
  obj$fn <- fn
  obj$gr <- function(par) {
    gradient <- stats::numericDeriv(quote(fn(par)), "par",
                                    rho = environment(), central = TRUE)
    as.numeric(attr(gradient, "gradient"))
  }
  obj$he <- function(par) stats::optimHess(par, fn, obj$gr)
  obj
}

.aghq_poisson_optim <- function(init, criterion, lower) {
  stats::optim(init, criterion, method = "L-BFGS-B", lower = lower,
               control = list(factr = 1e5, pgtol = 1e-5, maxit = 200,
                              ndeps = rep(1e-5, length(init))))
}
