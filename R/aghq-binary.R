# Negative log likelihood and derivatives of the finite adaptive rule for
# complete Bernoulli-logit rows with two independent N(0,1) latent scores.
# base[i,j] excludes the latent contribution. The returned base and L
# derivatives use these same matrix coordinates, before any parameter maps.
# A supplied mode only initializes Newton's method at the current parameters.
.aghq_binary_eval <- function(Y, base, L, grid, mode = NULL) {
  n <- nrow(Y)
  p <- ncol(Y)
  nodes <- as.matrix(grid$nodes)
  q <- nrow(nodes)
  stopifnot(is.matrix(Y), n > 0L, p > 0L, all(Y %in% 0:1),
            is.matrix(base), identical(dim(base), dim(Y)), all(is.finite(base)),
            is.matrix(L), identical(dim(L), c(p, 2L)), all(is.finite(L)),
            q > 0L, ncol(nodes) == 2L, length(grid$logw) == q,
            all(is.finite(nodes)), all(is.finite(grid$logw)))
  if (!is.null(mode)) {
    stopifnot(is.matrix(mode), identical(dim(mode), c(n, 2L)),
              all(is.finite(mode)))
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
    return(list(value = value, base = dbase, L = dL, mode = modes))
  }

  sign_y <- 1 - 2 * Y
  softplus <- function(x) pmax(x, 0) + log1p(exp(-abs(x)))
  ll <- cbind(L[, 1]^2, L[, 1] * L[, 2], L[, 2]^2)
  # H = I + L' diag(w) L = R' R, R = [a b; 0 c].
  # Solve H v = g in parallel for the n independent latent pairs.
  solve_H <- function(g, a, b, c) {
    y1 <- g[, 1] / a
    v2 <- (g[, 2] - b * y1) / c^2
    cbind((y1 - b * v2) / a, v2)
  }
  m <- if (is.null(mode)) matrix(0, n, 2L) else mode
  for (iter in seq_len(80L)) {
    eta <- base + tcrossprod(m, L)
    r <- sign_y * stats::plogis(sign_y * eta)
    w <- stats::plogis(eta) * stats::plogis(-eta)
    h <- w %*% ll
    a <- sqrt(1 + h[, 1])
    b <- h[, 2] / a
    c <- sqrt(1 + h[, 3] - b^2)
    g <- m + r %*% L
    if (max(abs(g)) < 1e-11) break
    if (iter == 80L) stop("Latent mode did not converge")
    step <- solve_H(g, a, b, c)
    # Skip line searches inside the local quadratic region.
    dec <- rowSums(step * g)
    active <- which(dec > 1e-8)
    if (length(active)) {
      old <- rowSums(softplus(sign_y * eta)) + rowSums(m^2) / 2
      for (j in 0:40) {
        trial <- (m - step)[active, , drop = FALSE]
        e <- base[active, , drop = FALSE] + tcrossprod(trial, L)
        new <- rowSums(softplus(sign_y[active, , drop = FALSE] * e)) +
          rowSums(trial^2) / 2
        active <- active[new > old[active] - 1e-4 * dec[active] * 2^(-j)]
        if (!length(active)) break
        if (j == 40L) stop("Latent mode line search failed")
        step[active, ] <- step[active, ] / 2
      }
    }
    m <- m - step
  }

  # .gllvmTMB_aghq_grid() already includes the weight correction for
  # Lebesgue measure. Subtract the bivariate normal prior constant once.
  u <- nodes[, 1]
  v <- nodes[, 2]
  log_weights <- as.vector(grid$logw) - log(2 * pi)
  # Each node is a contiguous block of n rows. d = solve(R, (u,v)).
  d2 <- outer(1 / c, v)
  d1 <- (outer(rep(1, n), u) - b * d2) / a
  z <- cbind(as.vector(m[, 1] + d1), as.vector(m[, 2] + d2))
  idx <- rep(seq_len(n), q)
  sy <- sign_y[idx, , drop = FALSE]
  e <- base[idx, , drop = FALSE] + tcrossprod(z, L)
  log_term <- rep(log_weights, each = n) -
    rowSums(softplus(sy * e)) - rowSums(z^2) / 2
  dim(log_term) <- c(n, q)
  shift <- apply(log_term, 1, max)
  mass <- exp(log_term - shift)
  norm <- rowSums(mass)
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
  list(value = value, base = dbase, L = dL, mode = m)
}
