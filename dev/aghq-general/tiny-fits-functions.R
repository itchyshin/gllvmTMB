## Fitting helpers for the tiny-panel gate. Sourced after
## rank2-poisson-functions.R. Base R only; not package code.
## theta = beta (p), column 1 (p), column 2 rows 2..p (p - 1), sd (p).

unpack <- function(th, p) {
  list(beta = th[seq_len(p)],
       Lam = cbind(th[p + seq_len(p)], c(0, th[2 * p + seq_len(p - 1L)])),
       sd = th[3 * p - 1L + seq_len(p)])
}
pack_grad <- function(g) c(g$beta, g$Lam[, 1L], g$Lam[-1L, 2L], g$sd)

sim_panel <- function(seed, n, p, rank_one = FALSE, zero_sd = FALSE) {
  set.seed(seed)
  beta <- log(3) + runif(p, -0.7, 0.7)
  Lam <- cbind(runif(p, 0.3, 0.9), runif(p, 0.3, 0.8) * sample(c(-1, 1), p, TRUE))
  Lam[1L, 2L] <- 0
  if (rank_one) Lam[, 2L] <- 0
  sd <- if (zero_sd) numeric(p) else runif(p, 0.2, 0.7)
  eta <- rep(beta, each = n) + matrix(rnorm(2L * n), n) %*% t(Lam) +
    matrix(rnorm(n * p), n) * rep(sd, each = n)
  list(Y = matrix(rpois(n * p, exp(eta)), n), beta = beta, Lam = Lam, sd = sd)
}

## Start 1 is a log-scale factor start; 2 to 4 perturb it.
starts <- function(Y, seed, m = 4L) {
  p <- ncol(Y)
  L <- log(Y + 0.5)
  s <- svd(scale(L, scale = FALSE) / sqrt(nrow(Y) - 1), nu = 0L, nv = 2L)
  A <- s$v %*% diag(s$d[1:2]) * 0.8
  a <- atan2(A[1L, 2L], A[1L, 1L])                    # rotate so A[1, 2] = 0
  A <- A %*% matrix(c(cos(a), sin(a), -sin(a), cos(a)), 2L)
  base <- c(colMeans(L), A[, 1L], A[-1L, 2L], rep(0.4, p))
  set.seed(7000L + seed)
  lapply(seq_len(m), function(i) {
    if (i == 1L) return(base)
    th <- base + c(rnorm(p, 0, 0.1), rnorm(2L * p - 1L, 0, 0.35), rnorm(p, 0, 0.1))
    th[3L * p - 1L + seq_len(p)] <- pmax(th[3L * p - 1L + seq_len(p)], 0.1)
    th
  })
}

BAD <- 1e8
## ---- the candidate engine: nested rule, moment gradient ---------------------
nested_fn <- function(th, Y, k) {
  q <- unpack(th, ncol(Y))
  v <- tryCatch(-nested(Y, q$beta, q$Lam, q$sd, k, k)$loglik, error = function(e) BAD)
  if (is.finite(v)) v else BAD
}
nested_gr <- function(th, Y, k) {
  q <- unpack(th, ncol(Y))
  g <- tryCatch(-pack_grad(nested(Y, q$beta, q$Lam, q$sd, k, k, grad = TRUE)$grad),
                error = function(e) numeric(length(th)))
  g[!is.finite(g)] <- 0
  g
}
## Central differences of the re-adapted objective. The objective is even in
## each sd, so stepping an sd below zero is evaluated at its absolute value.
cd_grad <- function(th, f, h = 1e-4) {
  is_sd <- seq_along(th) > length(th) - (length(th) + 1L) / 4L
  vapply(seq_along(th), function(i) {
    up <- dn <- th
    up[i] <- th[i] + h; dn[i] <- th[i] - h
    if (is_sd[i]) dn[i] <- abs(dn[i])
    (f(up) - f(dn)) / (2 * h)
  }, numeric(1L))
}
## Largest gradient over free coordinates; at an sd on the boundary the
## derivative is zero by symmetry, so use the one-sided drop at sd = 0.02.
certificate <- function(th, f, p, edge = 1e-4) {
  g <- cd_grad(th, f)
  s <- 3L * p - 1L + seq_len(p)
  at0 <- s[th[s] < edge]
  drop <- if (length(at0)) max(vapply(at0, function(i) {
    x <- th; x[i] <- 0.02; f(th) - f(x)
  }, numeric(1L))) else 0
  free <- setdiff(seq_along(th), at0)
  list(grad_max = max(abs(g[free])), boundary_drop = drop, n_boundary = length(at0))
}
lower_of <- function(p) c(rep(-Inf, 3L * p - 1L), rep(0, p))

run_lbfgs <- function(th, f, g, p, factr, pgtol = 0, maxit = 500L) {
  optim(th, f, g, method = "L-BFGS-B", lower = lower_of(p),
        control = list(maxit = maxit, factr = factr, pgtol = pgtol))
}
## An sd that reaches zero has zero derivative and cannot leave; lift it once
## and keep the better result.
with_lift <- function(o, refit, p) {
  s <- 3L * p - 1L + seq_len(p)
  if (any(o$par[s] < 1e-4)) {
    th <- o$par; th[s] <- pmax(th[s], 0.15)
    o2 <- refit(th)
    if (o2$value < o$value) o <- o2
  }
  o
}
fit_nested <- function(th, Y, k) {
  p <- ncol(Y)
  f <- function(x) nested_fn(x, Y, k)
  g <- function(x) nested_gr(x, Y, k)
  t0 <- proc.time()[[3L]]
  one <- function(x) run_lbfgs(x, f, g, p, factr = 1e4)
  o <- with_lift(one(th), one, p)
  cheap <- certificate(o$par, f, p)
  t1 <- proc.time()[[3L]]
  pol <- run_lbfgs(o$par, f, function(x) cd_grad(x, f), p, factr = 10, maxit = 100L)
  if (pol$value > o$value) pol <- o
  c(list(par = pol$par, value = pol$value, code = pol$convergence,
         value_cheap = o$value, grad_cheap = cheap$grad_max,
         t_cheap = t1 - t0, t_polish = proc.time()[[3L]] - t1),
    certificate(pol$par, f, p))
}

## ---- the outside judge: fixed Gauss-Legendre grid, exact gradient ----------
## No adaptation and no moving nodes, so the gradient below is the exact
## derivative of the finite rule.
direct_setup <- function(Y, no = 71L, ni = 101L, B = 6.5, Bu = 7) {
  go <- gl(no, -B, B); gi <- gl(ni, -Bu, Bu)
  ix <- as.matrix(expand.grid(seq_len(no), seq_len(no)))
  Z <- matrix(go$x[ix], ncol = 2L)
  lw <- rowSums(matrix(log(go$w[ix]), ncol = 2L)) + rowSums(dnorm(Z, log = TRUE))
  keep <- rowSums(Z^2) < B^2
  list(Z = Z[keep, ], lw = lw[keep], u = gi$x,
       liw = log(gi$w) + dnorm(gi$x, log = TRUE), Y = Y,
       uy = lapply(seq_len(ncol(Y)), function(j) sort(unique(Y[, j]))))
}
direct_vg <- function(th, S) {
  p <- ncol(S$Y); n <- nrow(S$Y); K <- nrow(S$Z)
  q <- unpack(th, p)
  T0 <- matrix(rep(S$lw, each = n), n, K)
  D1 <- DU <- vector("list", p)
  for (j in seq_len(p)) {
    LM <- outer(q$beta[j] + drop(S$Z %*% q$Lam[j, ]), q$sd[j] * S$u, `+`)
    MU <- exp(LM)
    base <- sweep(-MU, 2L, S$liw, `+`)
    uy <- S$uy[[j]]
    G <- d1 <- du <- matrix(0, length(uy), K)
    for (a in seq_along(uy)) {
      M <- uy[a] * LM + base
      mx <- M[cbind(seq_len(K), max.col(M, ties.method = "first"))]
      P <- exp(M - mx); s <- rowSums(P)
      G[a, ] <- mx + log(s) - lgamma(uy[a] + 1)
      d1[a, ] <- uy[a] - rowSums(P * MU) / s
      du[a, ] <- drop((P * (uy[a] - MU)) %*% S$u) / s
    }
    m <- match(S$Y[, j], uy)
    T0 <- T0 + G[m, , drop = FALSE]
    D1[[j]] <- d1[m, , drop = FALSE]; DU[[j]] <- du[m, , drop = FALSE]
  }
  site <- lse_rows(T0)
  om <- exp(T0 - site)
  g <- list(beta = numeric(p), Lam = matrix(0, p, 2L), sd = numeric(p))
  for (j in seq_len(p)) {
    w <- colSums(om * D1[[j]])
    g$beta[j] <- sum(w); g$Lam[j, ] <- drop(w %*% S$Z)
    g$sd[j] <- sum(om * DU[[j]])
  }
  list(value = -sum(site), grad = -pack_grad(g))
}
fit_direct <- function(th, S) {
  p <- ncol(S$Y); cache <- new.env()
  ev <- function(x) {
    if (!identical(x, cache$x)) { cache$x <- x; cache$r <- direct_vg(x, S) }
    cache$r
  }
  fn <- function(x) { v <- ev(x)$value; if (is.finite(v)) v else BAD }
  gr <- function(x) { g <- ev(x)$grad; g[!is.finite(g)] <- 0; g }
  one <- function(x) run_lbfgs(x, fn, gr, p, factr = 10)
  o <- with_lift(one(th), one, p)
  s <- 3L * p - 1L + seq_len(p)
  free <- setdiff(seq_along(th), s[o$par[s] < 1e-4])
  list(par = o$par, value = o$value, code = o$convergence,
       grad_max = max(abs(gr(o$par)[free])))
}
sigma_of <- function(th, p) { q <- unpack(th, p); tcrossprod(q$Lam) + diag(q$sd^2) }
