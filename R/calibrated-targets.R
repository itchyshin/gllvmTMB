# Natural coordinates are stacked as beta, transposed loadings and
# diagonal variances. This is also the coordinate order in Julia.
.target_matrix <- function(d, par) {
  rbind(par$beta, t(matrix(par$a, d$p, d$ranks[1L])), par$psi,
        t(matrix(par$b, d$p, d$ranks[2L])), par$phi)
}

.target_parameters <- function(d, W) {
  q <- ncol(d$x)
  m <- q + d$ranks[1L] + 1L
  n <- nrow(W)
  list(beta = W[seq_len(q), , drop = FALSE],
       a = t(W[(q + 1L):(m - 1L), , drop = FALSE]), psi = W[m, ],
       b = t(W[(m + 1L):(n - 1L), , drop = FALSE]), phi = W[n, ])
}

.target_value <- function(blocks, target, j, other) {
  P <- blocks$P
  if (target == "variance") return(P[j, j])
  if (target == "repeatability") {
    total <- P[j, j] + blocks$Q[j, j]
    return(if (total > 0) P[j, j] / total else NA_real_)
  }
  scale <- sqrt(P[j, j]) * sqrt(P[other, other])
  if (scale > 0) max(-1, min(1, P[j, other] / scale)) else NA_real_
}

.target_pack <- function(d, par, target, x, j, other) {
  blocks <- .quartet_blocks(d, par)
  par$a <- .quartet_orient(as.matrix(par$a), j)
  if (target == "correlation") {
    return(.correlation_pack(d, par, blocks$P, j, other, x))
  }
  par$a[j, ] <- c(atan2(sqrt(sum(par$a[j, ]^2)), sqrt(par$psi[j])),
                   rep(0, d$ranks[1L] - 1L))
  par$psi[j] <- 0
  if (target == "repeatability") {
    par$b <- .quartet_orient(as.matrix(par$b), j)
    par$b[j, ] <- c(atan2(sqrt(sum(par$b[j, ]^2)), sqrt(par$phi[j])),
                     rep(0, d$ranks[2L] - 1L))
    par$phi[j] <- 0
    floor <- if (x == 1) 0 else d$noise[j] / (1 - x)
    par$psi[j] <- sqrt(max(blocks$P[j, j] + blocks$Q[j, j] - floor, .01))
  }
  .target_matrix(d, par)
}

.target_map <- function(d, w, target, x, j, other) {
  if (target == "correlation") return(.correlation_map(d, w, j, other, x))
  W <- w
  p <- ncol(d$x) + 1L
  m <- p + d$ranks[1L]
  q <- m + 1L
  n <- nrow(w)
  A <- p:(m - 1L)
  B <- q:(n - 1L)
  st <- sin(w[p, j])
  ct <- cos(w[p, j])
  W[A, j] <- 0
  if (target == "variance") {
    r <- sqrt(x)
    W[p, j] <- r * st
    W[m, j] <- x * ct^2
    return(list(W = W, pullback = function(G) {
      H <- G
      H[A, j] <- 0
      H[p, j] <- r * ct * G[p, j] - 2 * x * st * ct * G[m, j]
      H[m, j] <- 0
      H
    }))
  }
  stopifnot(target == "repeatability")
  sq <- sin(w[q, j])
  cq <- cos(w[q, j])
  v <- w[m, j]
  floor <- if (x == 1) 0 else d$noise[j] / (1 - x)
  r <- sqrt(x * (floor + v^2))
  z <- sqrt(1 - x)
  W[p, j] <- r * st
  W[m, j] <- r^2 * ct^2
  W[B, j] <- 0
  W[q, j] <- z * v * sq
  W[n, j] <- (z * v * cq)^2
  list(W = W, pullback = function(G) {
    H <- G
    H[A, j] <- H[B, j] <- 0
    H[p, j] <- r * ct * G[p, j] - 2 * r^2 * st * ct * G[m, j]
    H[q, j] <- z * v * cq * G[q, j] - 2 * (z * v)^2 * sq * cq * G[n, j]
    dr <- if (r == 0) sqrt(x) else x * v / r
    H[m, j] <- dr * st * G[p, j] + 2 * x * v * ct^2 * G[m, j] +
      z * sq * G[q, j] + 2 * z^2 * v * cq^2 * G[n, j]
    H[n, j] <- 0
    H
  })
}

# The first loading axis supplies the requested covariance. The second
# axis, when available, shares the remaining variance with the diagonal.
.correlation_split <- function(x, theta) {
  s <- sin(theta)
  c <- cos(theta)
  if (x == 0) return(list(l = s, dl = c, u = 0, du = 0, v = 1, dv = 0))
  z <- sqrt((1 - x) * (1 + x))
  scale <- max(abs(x), abs(z * s))
  l <- scale * sqrt((x / scale)^2 + (z * s / scale)^2)
  dl <- (z * s / l) * z * c
  u <- x / l
  v <- z * s / l
  list(l = l, dl = dl, u = u, du = -u * dl / l, v = v, dv = z * c / l - v * dl / l)
}

.correlation_pack <- function(d, par, P, j, k, x) {
  rank <- d$ranks[1L]
  if (rank > 1L) {
    par$a[, -1L] <- .quartet_orient(par$a[, -1L, drop = FALSE], k)
  }
  z2 <- (1 - x) * (1 + x)
  share <- if (P[j, j] > 0) par$a[j, 1L]^2 / P[j, j] else .5
  theta <- if (z2 > 0) asin(sqrt(max(.01, min(.99, (share - x^2) / z2)))) else 0
  v <- .correlation_split(x, theta)$v
  sj <- sqrt(P[j, j])
  sk <- sqrt(P[k, k])
  omega <- if (rank > 1L && sk * abs(v) > 0) asin(max(-.95, min(.95, par$a[k, 2L] / (sk * v)))) else 0
  par$a[c(j, k), ] <- 0
  par$a[j, 1L] <- theta
  if (rank > 1L) par$a[k, 2L] <- omega
  par$psi[c(j, k)] <- pmax(c(sj, sk), .01)
  .target_matrix(d, par)
}

.correlation_map <- function(d, w, j, k, x) {
  W <- w
  p <- ncol(d$x) + 1L
  m <- p + d$ranks[1L]
  rank_two <- d$ranks[1L] > 1L
  s <- sin(w[p, j])
  cosine <- cos(w[p, j])
  a <- if (rank_two) sin(w[p + 1L, k]) else 0
  b <- if (rank_two) cos(w[p + 1L, k]) else 1
  sj <- w[m, j]
  sk <- w[m, k]
  z2 <- (1 - x) * (1 + x)
  split <- .correlation_split(x, w[p, j])
  W[p:(m - 1L), c(j, k)] <- 0
  W[p, j] <- sj * split$l
  W[m, j] <- sj^2 * z2 * cosine^2
  W[p, k] <- sk * split$u
  if (rank_two) W[p + 1L, k] <- sk * split$v * a
  W[m, k] <- (sk * split$v * b)^2
  list(W = W, pullback = function(G) {
    H <- G
    H[p:(m - 1L), c(j, k)] <- 0
    g2 <- if (rank_two) G[p + 1L, k] else 0
    H[p, j] <- sj * split$dl * G[p, j] - 2 * sj^2 * z2 * s * cosine * G[m, j] +
      sk * split$du * G[p, k] + sk * split$dv * a * g2 +
      2 * sk^2 * split$v * split$dv * b^2 * G[m, k]
    H[m, j] <- split$l * G[p, j] + 2 * sj * z2 * cosine^2 * G[m, j]
    H[m, k] <- split$u * G[p, k] + split$v * a * g2 + 2 * sk * split$v^2 * b^2 * G[m, k]
    if (rank_two) H[p + 1L, k] <- sk * split$v * b * g2 - 2 * (sk * split$v)^2 * a * b * G[m, k]
    H
  })
}

.target_best <- function(d, starts, target, x, j, other) {
  first <- .target_fit(d, starts, target, x, j, other)
  # Rank-one zero correlation can come from either focal loading being zero.
  if (target == "correlation" && x == 0 && d$ranks[1L] == 1L) {
    second <- .target_fit(d, starts, target, x, other, j)
    if (!is.null(second) && (is.null(first) || second$nll < first$nll)) return(second)
  }
  first
}

.target_fit <- function(d, starts, target, x, j, other) {
  M <- .target_matrix(d, starts[[1L]])
  lower <- matrix(-Inf, nrow(M), d$p)
  lower[c(ncol(d$x) + d$ranks[1L] + 1L, nrow(M)), ] <- 0
  evaluate <- function(theta) {
    map <- .target_map(d, matrix(theta, nrow(M)), target, x, j, other)
    value <- .quartet_eval(d, .target_parameters(d, map$W))
    if (is.finite(value$nll)) value$gradient <- map$pullback(.target_matrix(d, value$gradient))
    value
  }
  objective <- function(theta) evaluate(theta)$nll
  derivative <- function(theta) {
    val <- evaluate(theta)
    if (!is.finite(val$nll)) {
      stop(errorCondition("Singular covariance.", class = "quartet_singular"))
    }
    as.vector(val$gradient)
  }
  finite_objective <- function(theta) {
    value <- objective(theta)
    if (!is.finite(value)) stop(errorCondition("Singular covariance.", class = "quartet_singular"))
    value
  }
  best <- NULL
  for (solver in c("nlminb", "L-BFGS-B")) {
    if (!is.null(best)) break
    for (start in starts) {
      theta <- as.vector(.target_pack(d, start, target, x, j, other))
      fit <- if (solver == "nlminb") .quartet_primary(theta, objective, derivative, as.vector(lower)) else
        tryCatch(stats::optim(theta, finite_objective, derivative, method = solver,
                              lower = as.vector(lower),
                              control = list(maxit = 1000L, factr = 1, pgtol = 1e-8, lmm = 20L)),
                 quartet_singular = function(e) NULL)
      if (is.null(fit) || fit$convergence != 0L) next
      nll <- objective(fit$par)
      if (!is.finite(nll)) next
      g <- derivative(fit$par)
      g[fit$par == as.vector(lower) & g > 0] <- 0
      score <- max(abs(g))
      if (!is.finite(score) || score > 1e-5) next
      if (is.null(best) || nll < best$nll - 1e-11 ||
          (abs(nll - best$nll) <= 1e-11 && score < best$score)) {
        fit_map <- .target_map(d, matrix(fit$par, nrow(M)), target, x, j, other)
        par <- .target_parameters(d, fit_map$W)
        best <- c(list(nll = nll, parameters = par, score = score), .quartet_blocks(d, par))
      }
    }
  }
  best
}

.target_ordered <- function(Y, X, K, noise, j, ranks, grid, target, other) {
  d <- .quartet_design(Y, X, K, noise, j, ranks)
  starts <- .quartet_starts(d)
  free <- .quartet_fit(Y, X, K, noise, j, ranks = ranks)
  unavailable <- function(status) {
    list(status = status, free = free, fixed = vector("list", length(grid)),
         lr = rep(NA_real_, length(grid)), states = rep(status, length(grid)))
  }
  if (is.null(free$parameters)) return(unavailable("free_failed"))
  feasible <- !(target == "repeatability" & grid == 1 & noise[j] > 0)
  fixed <- vector("list", length(grid))
  for (attempt in seq_len(3L)) {
    for (i in which(feasible)) {
      old <- fixed[[i]]
      fit <- .target_best(d, c(starts, list(free$parameters), if (!is.null(old)) list(old$parameters)),
                          target, grid[i], j, other)
      if (!is.null(fit) && (is.null(old) || fit$nll < old$nll)) fixed[[i]] <- fit
    }
    better <- Filter(function(fit) !is.null(fit) && fit$nll < free$nll - 1e-8, fixed)
    if (!length(better)) {
      states <- ifelse(feasible, "fixed_failed", "infeasible")
      lr <- rep(NA_real_, length(grid))
      for (i in which(!vapply(fixed, is.null, logical(1)))) {
        if (is.finite(.target_value(fixed[[i]], target, j, other))) {
          states[i] <- "ok"
          lr[i] <- pmax(0, 2 * (fixed[[i]]$nll - free$nll))
        } else states[i] <- "undefined_constraint"
      }
      return(list(status = "ok", free = free, fixed = fixed, lr = lr, states = states))
    }
    if (attempt == 3L) break
    bound <- min(vapply(better, function(fit) fit$nll, numeric(1))) + 1e-8
    warm <- lapply(better, function(fit) fit$parameters)
    interior <- unlist(lapply(warm, function(par) lapply(c(1e-6, 1e-4, .01, .1), function(t) {
      Map(function(a, b) (1 - t) * a + t * b, par, free$parameters)
    })), recursive = FALSE)
    recovered <- .quartet_fit(Y, X, K, noise, j, ranks = ranks,
                              starts = c(list(free$parameters), warm, interior), rescue_bound = bound)
    if (!is.finite(recovered$nll) || recovered$nll > bound) return(unavailable("ordering_failed"))
    free <- recovered
  }
  unavailable("ordering_failed")
}

.target_panels <- function(K, X, obs, B, seed) {
  .gllvmTMB_local_seed(seed)
  spectrum <- eigen(K, symmetric = TRUE)
  if (any(spectrum$values < 0)) {
    K <- tcrossprod(sweep(spectrum$vectors, 2L, sqrt(pmax(0, spectrum$values)), "*"))
  }
  innovations <- matrix(stats::rnorm(nrow(K) * nrow(obs$free$P) * B), ncol = B)
  lapply(seq_along(obs$fixed), function(i) {
    if (obs$states[i] != "ok") return(innovations * NA_real_)
    fit <- obs$fixed[[i]]
    V <- kronecker(fit$P, K) + kronecker(fit$Q, diag(nrow(K)))
    factor <- tryCatch(chol(V), error = function(e) NULL)
    if (is.null(factor)) return(innovations * NA_real_)
    as.vector(X %*% fit$parameters$beta) + crossprod(factor, innovations)
  })
}

.calibrated_target <- function(Y, X, K, noise, j, ranks, target, other, grid, level, B, seed, draws) {
  lower <- if (target == "correlation") -1 else 0
  if (!is.numeric(grid) || !is.null(dim(grid)) || length(grid) < 2L ||
      any(!is.finite(grid)) || grid[1L] != lower || any(diff(grid) <= 0) ||
      (target != "variance" && utils::tail(grid, 1L) != 1)) {
    stop("Supply increasing finite candidates including the exact target boundaries. For variance, begin at zero.")
  }
  .quartet_budget(B, seed)
  if (target == "correlation" &&
      (!is.numeric(other) || length(other) != 1L || !is.finite(other) || other != floor(other) ||
       other < 1 || other > ncol(Y) || other == j)) stop("Supply a distinct second trait.")
  if (!is.null(draws) && (!is.list(draws) || length(draws) != length(grid) ||
      !all(vapply(draws, function(panel) is.matrix(panel) && is.numeric(panel) &&
        all(dim(panel) == c(length(Y), B)), logical(1))))) stop("Supply one response panel per candidate.")

  fit <- .target_ordered(Y, X, K, noise, j, ranks, grid, target, other)
  available <- !is.null(fit$free$parameters)
  estimate <- if (available && fit$status == "ok") .target_value(fit$free, target, j, other) else NA_real_
  fitted_total <- if (available) fit$free$P[j, j] else NA_real_
  output <- list(estimate = estimate, fitted_total = fitted_total, fit_status = fit$status,
                 grid_resolution = max(diff(grid)), experimental = TRUE, target = target,
                 upper_tail_unresolved = FALSE)
  if (fit$status != "ok" || !is.finite(estimate)) {
    return(c(list(status = if (fit$status == "ok") "undefined_target" else "unresolved_fit",
                  components = .calibrated_empty(), tests = NULL), output))
  }
  if (is.null(draws)) draws <- .target_panels(K, X, fit, B, seed)
  rows <- lapply(seq_along(grid), function(i) {
    if (fit$states[i] != "ok") {
      return(data.frame(candidate = grid[i], lr = NA_real_, status = "invalid", lower = NA_real_,
                        upper = NA_real_, fit_status = fit$states[i], failed = 0L, skipped = B))
    }
    values <- vapply(seq_len(B), function(k) {
      simulated <- matrix(draws[[i]][, k], nrow(Y), ncol(Y), dimnames = dimnames(Y))
      if (any(!is.finite(simulated)) || !.quartet_full_rank(qr.resid(qr(X), simulated))) {
        return(NA_real_)
      }
      .target_ordered(simulated, X, K, noise, j, ranks, grid[i], target, other)$lr
    }, numeric(1))
    failed <- sum(!is.finite(values))
    count <- sum(values >= fit$lr[i] - 1e-12, na.rm = TRUE)
    retain <- .quartet_retain(B, count, failed, level)
    data.frame(candidate = grid[i], lr = fit$lr[i], status = if (is.na(retain)) "unresolved" else
                 if (retain) "retain" else "reject", lower = (1 + count) / (B + 1),
               upper = (1 + count + failed) / (B + 1), fit_status = fit$states[i],
               failed = failed, skipped = 0L)
  })
  tests <- do.call(rbind, rows)
  keep <- ifelse(tests$status == "retain", TRUE,
                 ifelse(tests$status == "reject" | tests$fit_status == "infeasible", FALSE, NA))
  result <- .calibrated_components(grid, keep, check = FALSE)
  # A finite grid leaves larger candidates untested, even if its last
  # candidate was rejected. A disconnected set may reappear above it.
  output$upper_tail_unresolved <- target == "variance"
  if (output$upper_tail_unresolved) result$status <- "unresolved_upper_tail"
  c(result, list(tests = tests), output)
}
