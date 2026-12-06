# Conditional node means and posterior second moments with the root removed.
.gllvm_relaxed_clock_moments <- function(y, incidence, leaf_rows, edge_var,
                                         sigma2_eps) {
  weights <- 1 / edge_var
  if (any(!is.finite(weights) | weights <= 0)) {
    cli::cli_abort(c(
      "Branch variances must give finite, positive precision weights.",
      ">" = "Check the branch-length units and avoid scales that overflow or underflow the branch precision."
    ))
  }
  precision <- tcrossprod(sweep(incidence, 2L, sqrt(weights), "*"))
  diag(precision)[leaf_rows] <- diag(precision)[leaf_rows] + 1 / sigma2_eps
  chol_precision <- chol(precision)
  rhs <- matrix(0, nrow(incidence), ncol(y))
  rhs[leaf_rows, ] <- y / sigma2_eps
  node_means <- backsolve(chol_precision, forwardsolve(t(chol_precision), rhs))
  covariance <- chol2inv(chol_precision)
  edge_means <- crossprod(incidence, node_means)
  edge_var_cond <- colSums(incidence * (covariance %*% incidence))
  edge_ss <- rowSums(edge_means^2) + ncol(y) * edge_var_cond
  residual_ss <- sum((y - node_means[leaf_rows, , drop = FALSE])^2) +
    ncol(y) * sum(diag(covariance)[leaf_rows])
  list(edge_ss = edge_ss, residual_ss = residual_ss, node_means = node_means)
}

# Maximize each strictly concave conditional objective in log-rate coordinates.
.gllvm_relaxed_clock_modes <- function(edge_ss, n_rep, lengths, mu, tau2) {
  a <- edge_ss / (2 * lengths)
  rho <- pmin(pmax(ifelse(a > 0, log(2 * a / n_rep), mu), mu - 50), mu + 50)
  for (e in seq_along(a)) {
    for (i in seq_len(100L)) {
      data_curvature <- a[[e]] * exp(-rho[[e]])
      score <- -n_rep / 2 + data_curvature - (rho[[e]] - mu) / tau2
      step <- score / (-data_curvature - 1 / tau2)
      if (!is.finite(step)) break
      rho[[e]] <- rho[[e]] - step
      if (abs(step) < 1e-12) break
    }
    if (!is.finite(step) || abs(step) >= 1e-12) {
      cli::cli_abort(c(
        "Could not solve the conditional log-rate mode for edge {e}.",
        ">" = "Check the trait scale and branch length for this edge before re-fitting."
      ))
    }
  }
  list(logrates = rho, curvature = a * exp(-rho) + 1 / tau2)
}

# Replicated Brownian-motion rate shrinkage, with the root state fixed at zero.
# The dense conditional solve is intended for small trees.
.gllvm_fit_relaxed_clock <- function(tree, y, fixed_tau2 = NULL,
                                     fixed_sigma2_eps = NULL, max_iter = 200L,
                                     tol = 1e-7, tau2_floor = 1e-4) {
  info <- .gllvm_validate_phylo_tree(tree, require_ultrametric = FALSE)
  if (any(tree$edge.length <= 0) || any(table(tree$edge[, 1L]) != 2L)) {
    cli::cli_abort("Supply a rooted bifurcating tree with positive branch lengths.")
  }
  if (!is.matrix(y) || !is.numeric(y) || nrow(y) != info$n_tip || ncol(y) < 1L ||
        any(!is.finite(y))) {
    cli::cli_abort("Supply a finite matrix with one row per tip and at least one replicate in {.arg y}.")
  }
  if (!is.null(rownames(y)) && !identical(rownames(y), info$tip_label)) {
    cli::cli_abort(c(
      "Rows of {.arg y} must follow the order of {.field tree$tip.label}.",
      ">" = "Reorder the response matrix by the tree's tip labels."
    ))
  }
  positive <- list(tol, tau2_floor, max_iter, fixed_tau2, fixed_sigma2_eps)
  if (!all(vapply(Filter(Negate(is.null), positive), function(x) {
    is.numeric(x) && length(x) == 1L && is.finite(x) && x > 0
  }, logical(1))) || is.null(tol) || is.null(tau2_floor) || is.null(max_iter)) {
    cli::cli_abort(c(
      "Iteration limits, tolerance, variance floors and pinned variances must be positive finite scalars.",
      ">" = "Pass positive finite values for the iteration controls and any pinned variances."
    ))
  }
  if (max_iter != floor(max_iter)) {
    cli::cli_abort(c(
      "{.arg max_iter} must be an integer.",
      ">" = "Set {.arg max_iter} to a positive whole number."
    ))
  }

  lengths <- tree$edge.length
  n_edges <- length(lengths)
  n_nodes <- info$n_tip + info$n_node
  keep <- setdiff(seq_len(n_nodes), info$root)
  leaf_rows <- match(seq_len(info$n_tip), keep)
  incidence <- matrix(0, n_nodes, n_edges)
  incidence[cbind(tree$edge[, 1L], seq_len(n_edges))] <- -1
  incidence[cbind(tree$edge[, 2L], seq_len(n_edges))] <- 1
  incidence <- incidence[keep, , drop = FALSE]
  n_rep <- ncol(y)
  scale <- mean(y^2)
  if (!is.finite(scale)) {
    cli::cli_abort(c(
      "The mean squared response must be finite.",
      ">" = "Rescale the response so squaring it stays within the finite numeric range."
    ))
  }
  leaf_var <- mean((y - rowMeans(y))^2)
  sigma2_eps <- if (is.null(fixed_sigma2_eps)) max(0.1 * leaf_var, 1e-3) else fixed_sigma2_eps
  mean_depth <- mean(info$node_depth[seq_len(info$n_tip)])
  mu <- log(max((leaf_var - sigma2_eps) / max(mean_depth, .Machine$double.eps), 1e-3))
  rates <- rep(exp(mu), n_edges)
  tau2 <- if (is.null(fixed_tau2)) 0.5 else fixed_tau2
  noise_floor <- if (scale > 0) 1e-8 * scale else 1e-8
  tau2_boundary <- sigma_eps_boundary <- increment_ok <- FALSE
  objective_trace <- numeric(max_iter)

  for (iteration in seq_len(max_iter)) {
    moments <- .gllvm_relaxed_clock_moments(y, incidence, leaf_rows,
                                            rates * lengths, sigma2_eps)
    modes <- .gllvm_relaxed_clock_modes(moments$edge_ss, n_rep, lengths, mu, tau2)
    rho <- modes$logrates
    rates <- exp(rho)
    mu <- mean(rho)
    if (is.null(fixed_tau2)) {
      mle <- log(pmax(moments$edge_ss / (n_rep * lengths), 1e-300))
      data_curvature <- pmax(modes$curvature - 1 / tau2, 1e-8)
      tau2_raw <- stats::var(mle) - mean(1 / data_curvature)
      tau2 <- max(tau2_raw, tau2_floor)
      tau2_boundary <- tau2_raw <= tau2_floor
    }
    if (is.null(fixed_sigma2_eps)) {
      noise_raw <- moments$residual_ss / length(y)
      sigma2_eps <- max(noise_raw, noise_floor)
      sigma_eps_boundary <- noise_raw <= noise_floor
    }
    edge_var <- rates * lengths
    objective <- -sum(n_rep * log(edge_var) + moments$edge_ss / edge_var) / 2 -
      sum(log(2 * pi * tau2) + (rho - mu)^2 / tau2) / 2 -
      (length(y) * log(sigma2_eps) + moments$residual_ss / sigma2_eps) / 2
    if (!is.finite(objective)) {
      cli::cli_abort(c(
        "The relaxed-clock objective became non-finite at iteration {iteration}.",
        ">" = "Check the response and branch-length scales before re-fitting."
      ))
    }
    objective_trace[[iteration]] <- objective
    if (iteration > 1L) {
      previous <- objective_trace[[iteration - 1L]]
      if (abs(objective - previous) < tol * (abs(previous) + tol)) {
        increment_ok <- TRUE
        break
      }
    }
  }

  node_means <- matrix(0, n_nodes, n_rep)
  node_means[keep, ] <- moments$node_means
  # A flat zero-data trace cannot establish a finite interior rate scale.
  converged <- increment_ok && scale > 0 && !tau2_boundary && !sigma_eps_boundary
  list(rates = rates, logrates = rho, mean_log_rate = mu, tau2 = tau2,
       sigma2_eps = sigma2_eps, iterations = iteration, converged = converged,
       objective_trace = objective_trace[seq_len(iteration)], node_means = node_means,
       tau2_boundary = tau2_boundary, sigma_eps_boundary = sigma_eps_boundary,
       edge = tree$edge)
}
