# Negative log likelihood and derivatives of the finite adaptive rule for
# complete Bernoulli-logit rows with two independent N(0,1) latent scores.
# base[i,j] excludes the latent contribution. The returned base and L
# derivatives use these same matrix coordinates, before any parameter maps.
# A supplied mode only initializes Newton's method at the current parameters.
.aghq_binary_eval <- function(Y, base, L, grid, mode = NULL) {
  numeric_matrix <- function(x) {
    is.matrix(x) && is.numeric(x) && !is.factor(x) &&
      typeof(x) %in% c("integer", "double")
  }
  if (!is.matrix(Y) || is.factor(Y) ||
      !(is.logical(Y) || numeric_matrix(Y)) ||
      nrow(Y) < 1L || ncol(Y) < 1L || !all(Y %in% 0:1)) {
    cli::cli_abort(c(
      "Invalid binary response matrix {.arg Y}.",
      "x" = "The response must be a nonempty matrix containing only 0 and 1, without missing values.",
      ">" = "Supply a complete numeric or logical site-by-trait matrix."
    ))
  }
  n <- nrow(Y)
  p <- ncol(Y)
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
                                base[rows, , drop = FALSE], L, grid, block_mode)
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

  sign_y <- 1 - 2 * Y
  softplus <- function(x) pmax(x, 0) + log1p(exp(-abs(x)))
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
    r <- sign_y * stats::plogis(sign_y * eta)
    w <- stats::plogis(eta) * stats::plogis(-eta)
    h <- w %*% ll
    a <- sqrt(1 + h[, 1])
    b <- h[, 2] / a
    c2 <- 1 + h[, 3] - b^2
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
    active <- which(dec > 1e-8)
    if (length(active)) {
      old <- rowSums(softplus(sign_y * eta)) + rowSums(m^2) / 2
      if (any(!is.finite(old[active]))) {
        numerical_failure("The latent mode line-search objective is not finite.")
      }
      for (j in 0:40) {
        trial <- (m - step)[active, , drop = FALSE]
        e <- base[active, , drop = FALSE] + tcrossprod(trial, L)
        new <- rowSums(softplus(sign_y[active, , drop = FALSE] * e)) +
          rowSums(trial^2) / 2
        active <- active[!is.finite(new) |
                         new > old[active] - 1e-4 * dec[active] * 2^(-j)]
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
  sy <- sign_y[idx, , drop = FALSE]
  e <- base[idx, , drop = FALSE] + tcrossprod(z, L)
  if (any(!is.finite(z)) || any(!is.finite(e))) {
    numerical_failure("The adaptive nodes or their linear predictors are not finite.")
  }
  log_term <- rep(log_weights, each = n) -
    rowSums(softplus(sy * e)) - rowSums(z^2) / 2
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
  value <- sum(log(a) + log(c) - shift - log(norm))
  prob <- as.vector(mass / norm)

  # Direct contributions at frozen z. Reverse through the node map
  # and +log(det(R)) before differentiating the Cholesky factor.
  de <- prob * sy * stats::plogis(sy * e)
  dz <- prob * z + de %*% L
  dz1 <- matrix(dz[, 1], n)
  dz2 <- matrix(dz[, 2], n)
  da <- (1 - rowSums(dz1 * d1)) / a
  db <- -rowSums(dz1 * d2) / a
  dc <- (1 - rowSums((dz2 - b / a * dz1) * d2)) / c
  dh22 <- dc / (2 * c)
  dh12 <- (db - 2 * b * dh22) / a  # one shared off-diagonal
  dh11 <- (da - b * dh12) / (2 * a)
  dh <- cbind(dh11, dh12, dh22)

  # H depends on L explicitly and via the logistic curvature at m.
  d_eta <- tcrossprod(dh, ll) * w * (1 - 2 * stats::plogis(eta))
  dm <- cbind(rowSums(dz1), rowSums(dz2)) + d_eta %*% L
  # Implicit mode equation m + L' r = 0 gives dm/dtheta = -H^-1 g_theta.
  adj <- solve_H(dm, a, b, c)
  corr <- d_eta - w * tcrossprod(adj, L)
  dbase <- rowsum(de, idx, reorder = FALSE) + corr
  dimnames(dbase) <- dimnames(base)
  curv <- crossprod(w, dh)
  dL <- crossprod(de, z) + crossprod(corr, m) - crossprod(r, adj) +
    cbind(2 * curv[, 1] * L[, 1] + curv[, 2] * L[, 2],
          2 * curv[, 3] * L[, 2] + curv[, 2] * L[, 1])
  dimnames(dL) <- dimnames(L)
  if (!is.finite(value) || any(!is.finite(dbase)) || any(!is.finite(dL))) {
    numerical_failure("The quadrature objective or its derivatives are not finite.")
  }
  list(value = value, base = dbase, L = dL, mode = m)
}
