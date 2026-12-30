# Negative log likelihood and derivatives of the finite adaptive rule for
# binomial-logit rows with two independent N(0,1) latent scores.
# base[i,j] excludes the latent contribution. The returned base and L
# derivatives use these same matrix coordinates, before any parameter maps.
# A supplied mode only initializes Newton's method at the current parameters.
# Without trials the original complete Bernoulli contract applies. A masked
# cell has zero successes and zero trials. For a single site, targets requests
# the joint score and probability moments of specified masked cells.
.aghq_binary_eval <- function(Y, base, L, grid, mode = NULL, trials = NULL,
                              targets = NULL) {
  numeric_matrix <- function(x) {
    is.matrix(x) && is.numeric(x) && !is.factor(x) &&
      typeof(x) %in% c("integer", "double")
  }
  grouped <- !is.null(trials)
  valid <- is.matrix(Y) && !is.factor(Y) && (is.logical(Y) || numeric_matrix(Y)) &&
    nrow(Y) > 0L && ncol(Y) > 0L
  if (grouped) {
    if (!valid || !numeric_matrix(trials) || !identical(dim(trials), dim(Y)) ||
        any(!is.finite(Y) | !is.finite(trials)) ||
        any(Y < 0 | Y != floor(Y) | Y > trials | trials != floor(trials) |
            trials > 2^53)) {
      cli::cli_abort(c(
        "Invalid binomial successes or trials.",
        ">" = "Supply matching matrices of whole counts with 0 <= Y <= trials <= 2^53. Use two zeros for a masked cell."
      ))
    }
  } else if (!valid || !all(Y %in% 0:1)) {
    cli::cli_abort(c(
      "Invalid binary response matrix {.arg Y}.",
      "x" = "The response must be a nonempty matrix containing only 0 and 1, without missing values.",
      ">" = "Supply a complete numeric or logical site-by-trait matrix."
    ))
  }
  n <- nrow(Y)
  p <- ncol(Y)
  if (!is.null(targets) &&
      (!grouped || n != 1L || p < 2L || !is.numeric(targets) || !is.null(dim(targets)) ||
       !length(targets) || anyDuplicated(targets) ||
       !all(targets %in% seq_len(p)) || any(trials[targets] != 0))) {
    cli::cli_abort(c(
      "Invalid binomial prediction targets.",
      ">" = "Pass one site and distinct column indices for cells with zero observed trials."
    ))
  }
  if (!numeric_matrix(base) || !identical(dim(base), dim(Y)) ||
      !all(is.finite(base))) {
    cli::cli_abort(c(
      "Invalid binary linear predictor {.arg base}.",
      "x" = "The predictor must be a finite numeric matrix with the same dimensions as Y.",
      ">" = "Supply one finite linear predictor for every response, excluding the latent contribution."
    ))
  }
  if (!numeric_matrix(L) || !identical(dim(L), c(p, 2L)) ||
      !all(is.finite(L))) {
    cli::cli_abort(c(
      "Invalid binary loading matrix {.arg L}.",
      "x" = "The loading matrix must have {p} rows, two columns and finite numeric entries.",
      ">" = "Supply one row per trait and one column per latent score."
    ))
  }
  if (!is.list(grid) || is.data.frame(grid) ||
      is.null(grid[["nodes"]]) || is.null(grid[["logw"]])) {
    cli::cli_abort(c(
      "Invalid binary quadrature {.arg grid}.",
      "x" = "The grid must contain nodes and logw components.",
      ">" = "Build a two-dimensional rule with {.code .gllvmTMB_aghq_grid(2L, k)}."
    ))
  }
  raw_nodes <- grid[["nodes"]]
  nodes <- if (length(dim(raw_nodes)) != 2L ||
               nrow(raw_nodes) < 1L || ncol(raw_nodes) != 2L) {
    NULL
  } else if (is.data.frame(raw_nodes) &&
               all(vapply(raw_nodes, function(x) {
                 is.numeric(x) && !is.factor(x) && is.null(dim(x))
               }, logical(1)))) {
    as.matrix(raw_nodes)
  } else if (is.matrix(raw_nodes)) {
    raw_nodes
  } else if (inherits(raw_nodes, "Matrix") && length(dim(raw_nodes)) == 2L) {
    as.matrix(raw_nodes)
  } else {
    NULL
  }
  if (!numeric_matrix(nodes) || nrow(nodes) < 1L || ncol(nodes) != 2L ||
      !all(is.finite(nodes))) {
    cli::cli_abort(c(
      "Invalid binary quadrature nodes.",
      "x" = "The nodes must form a nonempty finite numeric matrix with two columns.",
      ">" = "Supply one row per quadrature point and one column per latent score."
    ))
  }
  q <- nrow(nodes)
  logw <- grid[["logw"]]
  if (!is.numeric(logw) || is.factor(logw) ||
      !typeof(logw) %in% c("integer", "double") ||
      (!is.null(dim(logw)) && !(is.matrix(logw) && 1L %in% dim(logw))) ||
      length(logw) != q || !all(is.finite(logw))) {
    cli::cli_abort(c(
      "Invalid binary quadrature logw.",
      "x" = "The grid must contain exactly {q} finite numeric log weights.",
      ">" = "Supply one log weight per node as a vector or a single-row or single-column matrix."
    ))
  }
  if (!is.null(mode) && (!numeric_matrix(mode) ||
      !identical(dim(mode), c(n, 2L)) || !all(is.finite(mode)))) {
    cli::cli_abort(c(
      "Invalid initial latent {.arg mode}.",
      "x" = "The initial mode must be a finite numeric matrix with {n} rows and two columns.",
      ">" = "Supply one latent pair per site or use {.code mode = NULL} to start from zero."
    ))
  }
  numerical_failure <- function(detail) {
    cli::cli_abort(c(
      "Binary AGHQ evaluation failed.",
      "x" = "{detail}",
      ">" = "Check the scale of the predictors, loadings and quadrature nodes, and retry with {.code mode = NULL}."
    ))
  }
  if (!is.null(targets)) {
    # A point rule, duplicate axis or mis-scaled weights can give spurious
    # certainty even when every likelihood evaluation is finite.
    prior <- exp(as.vector(logw) - log(2 * pi) - rowSums(nodes^2) / 2)
    if (q < 4L || !is.finite(sum(prior)) || abs(sum(prior) - 1) > 1e-8 ||
        max(abs(crossprod(prior, nodes))) > 1e-8 ||
        max(abs(crossprod(nodes, prior * nodes) - diag(2L))) > 1e-8) {
      cli::cli_abort(c(
        "The prediction grid does not reproduce the standard-normal score prior.",
        ">" = "Build a two-dimensional normal rule with at least two nodes per axis."
      ))
    }
  }

  # Limit the size of each expanded node-by-trait matrix. Rows integrate
  # independently, so only the objective and loading gradient need summing.
  block <- max(1L, floor(1e6 / p / q))
  if (n > block) {
    value <- 0
    dbase <- base
    dL <- 0 * L
    modes <- matrix(0, n, 2L)
    for (start in seq.int(1L, n, by = block)) {
      rows <- seq.int(start, min(start + block - 1L, n))
      block_mode <- if (!is.null(mode)) mode[rows, , drop = FALSE]
      part <- .aghq_binary_eval(Y[rows, , drop = FALSE],
                                base[rows, , drop = FALSE], L, grid, block_mode,
                                if (grouped) trials[rows, , drop = FALSE])
      value <- value + part$value
      dbase[rows, ] <- part$base
      dL <- dL + part$L
      modes[rows, ] <- part$mode
    }
    if (!is.finite(value) || any(!is.finite(dL))) {
      numerical_failure("The accumulated objective or loading gradient is not finite.")
    }
    return(list(value = value, base = dbase, L = dL, mode = modes))
  }

  sign_y <- if (!grouped) 1 - 2 * Y
  failures <- if (grouped) trials - Y
  softplus <- function(x) pmax(x, 0) + log1p(exp(-abs(x)))
  loss <- function(e, rows) {
    if (!grouped) return(softplus(sign_y[rows, , drop = FALSE] * e))
    # Evaluate the smaller tail. dbinom retains the normalising constant
    # even when log(choose(n, y)) and the kernel have almost equal magnitude.
    y <- Y[rows, , drop = FALSE]
    total <- trials[rows, , drop = FALSE]
    positive <- e > 0
    y[positive] <- total[positive] - y[positive]
    prob <- stats::plogis(-abs(e))
    nll <- -stats::dbinom(y, total, prob, log = TRUE)
    tiny <- prob < .Machine$double.xmin
    if (any(tiny)) {
      nll[tiny] <- y[tiny] * abs(e[tiny]) - lchoose(total[tiny], y[tiny]) +
        total[tiny] * log1p(exp(-abs(e[tiny])))
    }
    nll
  }
  residual <- function(e, rows) {
    if (!grouped) {
      s <- sign_y[rows, , drop = FALSE]
      return(s * stats::plogis(s * e))
    }
    failures[rows, , drop = FALSE] * stats::plogis(e) -
      Y[rows, , drop = FALSE] * stats::plogis(-e)
  }
  # Use double arithmetic for products of integer loadings.
  ll <- cbind(L[, 1]^2, as.numeric(L[, 1]) * L[, 2], L[, 2]^2)
  if (any(!is.finite(ll))) {
    numerical_failure("The loading products overflowed while computing latent curvature.")
  }
  # H = I + L' diag(w) L = R' R, R = [a b; 0 c].
  # Solve H v = g in parallel for the n independent latent pairs.
  solve_H <- function(g, a, b, c) {
    y1 <- g[, 1] / a
    v2 <- (g[, 2] - b * y1) / c^2
    cbind((y1 - b * v2) / a, v2)
  }
  m <- if (is.null(mode)) matrix(0, n, 2L) else mode
  if (is.integer(m)) storage.mode(m) <- "double"
  for (iter in seq_len(80L)) {
    eta <- base + tcrossprod(m, L)
    if (any(!is.finite(eta))) {
      numerical_failure("The latent linear predictor is not finite.")
    }
    r <- residual(eta, seq_len(n))
    w <- stats::plogis(eta) * stats::plogis(-eta)
    if (grouped) w <- trials * w
    h <- w %*% ll
    a <- sqrt(1 + h[, 1])
    b <- h[, 2] / a
    c2 <- 1 + h[, 3] - b^2
    # For almost parallel columns the Schur complement can lose even
    # the unit prior. Use the squared norm after projection in [I; sqrt(W)L].
    small <- which(is.finite(c2) & c2 < 1e-6 * (1 + h[, 3]))
    if (length(small)) {
      slope <- b[small] / a[small]
      rem <- outer(rep(1, length(small)), L[, 2]) - outer(slope, L[, 1])
      # One residual correction retains the prior's influence when the
      # exact slope differs from its rounded value by less than one ulp.
      correction <- (as.vector((w[small, , drop = FALSE] * rem) %*% L[, 1]) -
                       slope) / a[small]^2
      rem <- rem - outer(correction, L[, 1])
      c2[small] <- 1 + slope^2 + rowSums(w[small, , drop = FALSE] * rem^2)
    }
    if (any(!is.finite(a)) || any(!is.finite(b)) ||
        any(!is.finite(c2) | c2 <= 0)) {
      numerical_failure("The latent Hessian has a non-finite or non-positive Cholesky pivot.")
    }
    c <- sqrt(c2)
    g <- m + r %*% L
    if (any(!is.finite(g))) {
      numerical_failure("The latent mode gradient is not finite.")
    }
    if (max(abs(g)) < 1e-11) break
    if (iter == 80L) {
      cli::cli_abort(c(
        "Latent mode did not converge.",
        "x" = "Newton's method reached its iteration limit.",
        ">" = "Retry with {.code mode = NULL} and check the scale of the predictors and loadings."
      ))
    }
    step <- solve_H(g, a, b, c)
    # Skip line searches inside the local quadratic region.
    dec <- rowSums(step * g)
    if (any(!is.finite(step)) || any(!is.finite(dec))) {
      numerical_failure("The latent Newton step or decrement is not finite.")
    }
    # A steep mode can lie between adjacent doubles. Require both a
    # negligible change in the objective and a step at machine precision.
    if (all(abs(step) <= 4 * .Machine$double.eps * (1 + abs(m))) &&
        all(abs(dec) < .Machine$double.eps)) break
    active <- which(dec > 1e-8)
    if (length(active)) {
      old <- loss(eta, seq_len(n))
      if (any(!is.finite(old[active, , drop = FALSE]))) {
        numerical_failure("The latent mode line-search objective is not finite.")
      }
      for (j in 0:40) {
        trial <- (m - step)[active, , drop = FALSE]
        e <- base[active, , drop = FALSE] + tcrossprod(trial, L)
        change <- rowSums(loss(e, active) - old[active, , drop = FALSE]) +
          rowSums(trial^2 - m[active, , drop = FALSE]^2) / 2
        active <- active[!is.finite(change) |
                         change > -1e-4 * dec[active] * 2^(-j)]
        if (!length(active)) break
        if (j == 40L) {
          cli::cli_abort(c(
            "Latent mode line search failed.",
            "x" = "Backtracking could not find a finite, sufficiently decreasing Newton step.",
            ">" = "Retry with {.code mode = NULL} and check for extreme predictors or loadings."
          ))
        }
        step[active, ] <- step[active, ] / 2
      }
    }
    m <- m - step
  }

  # .gllvmTMB_aghq_grid() already includes the weight correction for
  # Lebesgue measure. Subtract the bivariate normal prior constant once.
  u <- nodes[, 1]
  v <- nodes[, 2]
  log_weights <- as.vector(logw) - log(2 * pi)
  # Each node is a contiguous block of n rows. d = solve(R, (u,v)).
  d2 <- outer(1 / c, v)
  d1 <- (outer(rep(1, n), u) - b * d2) / a
  z <- cbind(as.vector(m[, 1] + d1), as.vector(m[, 2] + d2))
  idx <- rep(seq_len(n), q)
  e <- base[idx, , drop = FALSE] + tcrossprod(z, L)
  if (any(!is.finite(z)) || any(!is.finite(e))) {
    numerical_failure("The adaptive nodes or their linear predictors are not finite.")
  }
  # Remove each cell's baseline before summing across traits. A large
  # constant loss otherwise erases the differences between node weights.
  baseline <- loss(eta, seq_len(n))
  log_term <- rep(log_weights, each = n) -
    rowSums(loss(e, idx) - baseline[idx, , drop = FALSE]) - rowSums(z^2) / 2
  dim(log_term) <- c(n, q)
  shift <- apply(log_term, 1, max)
  if (any(!is.finite(shift))) {
    numerical_failure("At least one site has no finite quadrature mass.")
  }
  mass <- exp(log_term - shift)
  norm <- rowSums(mass)
  if (any(!is.finite(norm) | norm <= 0)) {
    numerical_failure("The quadrature normalisation is not finite and positive.")
  }
  value <- sum(rowSums(baseline) + log(a) + log(c) - shift - log(norm))
  prob <- as.vector(mass / norm)

  # Direct contributions at frozen z. Reverse through the node map
  # and +log(det(R)) before differentiating the Cholesky factor.
  node_residual <- residual(e, idx)
  reverse <- function(de, dz, jacobian) {
    dz <- dz + de %*% L
    dz1 <- matrix(dz[, 1], n)
    dz2 <- matrix(dz[, 2], n)
    da <- (jacobian - rowSums(dz1 * d1)) / a
    db <- -rowSums(dz1 * d2) / a
    dc <- (jacobian - rowSums((dz2 - b / a * dz1) * d2)) / c
    # Differentiate c^2 = 1 + slope^2 + sum(w * v^2), where
    # v = L2 - slope * L1. Its slope derivative vanishes at slope = b/a.
    # This avoids cancellation in both dH/dw and dH/dL for parallel axes.
    slope <- b / a
    v <- outer(rep(1, n), L[, 2]) - outer(slope, L[, 1])
    if (length(small)) v[small, ] <- rem
    dw <- (outer(da / a, ll[, 1]) + outer(db / a, L[, 1]) *
             sweep(v, 2L, L[, 2], "+") + dc / c * v^2) / 2
    d_eta <- dw * w * (1 - 2 * stats::plogis(eta))
    dm <- cbind(rowSums(dz1), rowSums(dz2)) + d_eta %*% L
    # Implicit mode equation m + L' r = 0 gives dm/dtheta = -H^-1 g_theta.
    adj <- solve_H(dm, a, b, c)
    corr <- d_eta - w * tcrossprod(adj, L)
    dbase <- rowsum(de, idx, reorder = FALSE) + corr
    dimnames(dbase) <- dimnames(base)
    curv <- crossprod(w, cbind(da / a, db / a)) * L[, 1] +
      crossprod(w * v, cbind(db / a - slope * dc / c, dc / c))
    dL <- crossprod(de, z) + crossprod(corr, m) - crossprod(r, adj) +
      curv
    dimnames(dL) <- dimnames(L)
    if (!is.finite(value) || any(!is.finite(dbase)) || any(!is.finite(dL))) {
      numerical_failure("The quadrature objective or its derivatives are not finite.")
    }
    list(base = dbase, L = dL)
  }
  if (!is.null(targets)) {
    return(.aghq_rank2_site_moments(z, e, prob, node_residual, targets, reverse))
  }
  grad <- reverse(prob * node_residual, prob * z, 1)
  list(value = value, base = grad$base, L = grad$L, mode = m)
}
