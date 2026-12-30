## Shared functions for the rank-two Poisson nested AGHQ design notes
## (dev/aghq-general/). Base R only; sourced by smoke-rank2-poisson.R and
## tiny-fits-rank2-poisson.R. Nothing here is package code.

## ---- quadrature rules ------------------------------------------------------
## Gauss-Hermite on the standard-normal scale. logw carries the adaptive
## exp(u^2) correction and the sqrt(2) Jacobian, the same convention as
## .aghq_grid() in R/aghq-control.R:
##   integral h(x) dx ~= s * sum_m exp(logw_m) * h(mode + s * z_m).
gh <- function(k) {
  i <- seq_len(k - 1L)
  J <- matrix(0, k, k)
  J[cbind(i, i + 1L)] <- J[cbind(i + 1L, i)] <- sqrt(i / 2)
  e <- eigen(J, symmetric = TRUE)
  o <- order(e$values)
  u <- e$values[o]
  list(z = sqrt(2) * u, logw = log(sqrt(pi) * e$vectors[1L, o]^2) + u^2 + log(2) / 2)
}
## Gauss-Legendre on [a, b]; used only by the independent reference.
gl <- function(k, a, b) {
  i <- seq_len(k - 1L)
  J <- matrix(0, k, k)
  J[cbind(i, i + 1L)] <- J[cbind(i + 1L, i)] <- i / sqrt(4 * i^2 - 1)
  e <- eigen(J, symmetric = TRUE)
  list(x = (a + b) / 2 + (b - a) / 2 * e$values, w = (b - a) / 2 * 2 * e$vectors[1L, ]^2)
}
lse_rows <- function(M) {
  mx <- M[cbind(seq_len(nrow(M)), max.col(M, ties.method = "first"))]
  mx + log(rowSums(exp(M - mx)))
}

## ---- inner integral: log g(eta; y, sigma) ---------------------------------
## g = integral Pois(y | exp(eta + sigma u)) phi(u) du, one adaptive rule per
## element. With moments = TRUE also returns the posterior quantities the
## outer Newton step and the Fisher-identity gradient need.
inner <- function(eta, y, sigma, rule, moments = FALSE) {
  N <- length(eta)
  v <- ifelse(sigma > 0,
              pmin(sigma * y, pmax(0, (log(pmax(y, 1)) - eta) / sigma)), 0)
  for (it in seq_len(100L)) {
    mu <- exp(eta + sigma * v)
    step <- (sigma * (y - mu) - v) / (1 + sigma^2 * mu)
    v <- v + step
    if (max(abs(step)) < 1e-11) break
  }
  stopifnot(max(abs(step)) < 1e-8)
  s <- 1 / sqrt(1 + sigma^2 * exp(eta + sigma * v))
  U <- v + outer(s, rule$z)
  LM <- eta + sigma * U
  Tm <- y * LM - exp(LM) - lgamma(y + 1) - U^2 / 2 - log(2 * pi) / 2 +
    rep(rule$logw, each = N)
  mx <- Tm[cbind(seq_len(N), max.col(Tm, ties.method = "first"))]
  P <- exp(Tm - mx)
  S <- rowSums(P)
  logg <- mx + log(S) + log(s)
  if (!moments) return(logg)
  P <- P / S
  MU <- exp(LM)
  em <- rowSums(P * MU)
  list(logg = logg, d1 = y - em,                 # d log g / d eta
       w = em - (rowSums(P * MU^2) - em^2),      # -d2 log g / d eta2
       du = rowSums(P * (y - MU) * U))           # d log g / d sigma
}

## ---- nested rule: outer adaptive tensor rule over the q shared scores ------
nested <- function(Y, beta, Lam, sd, ko, ki, grad = FALSE) {
  n <- nrow(Y); p <- ncol(Y); q <- ncol(Lam)
  ri <- gh(ki); ro <- gh(ko)
  idx <- as.matrix(expand.grid(rep(list(seq_len(ko)), q)))
  Zs <- matrix(ro$z[idx], ncol = q)
  lw <- rowSums(matrix(ro$logw[idx], ncol = q))
  K <- nrow(Zs)
  A <- matrix(beta, n, p, byrow = TRUE)
  yv <- as.vector(Y); sv <- rep(sd, each = n)
  value <- function(M) {
    r <- inner(as.vector(A + M %*% t(Lam)), yv, sv, ri, TRUE)
    r$f <- rowSums(matrix(r$logg, n, p)) - rowSums(M^2) / 2
    r
  }
  ## Damped Newton for each site's mode. The integrand is log-concave in z,
  ## so H = I + Lam' diag(w) Lam is positive definite with w >= 0.
  M <- matrix(0, n, q)
  r <- value(M)
  min_w <- Inf; iters <- 0L
  for (it in seq_len(100L)) {
    iters <- it
    D1 <- matrix(r$d1, n, p); W <- matrix(r$w, n, p)
    min_w <- min(min_w, W)
    W <- pmax(W, 0)
    G <- D1 %*% Lam - M
    if (max(abs(G)) < 1e-9) break
    step <- G
    for (i in seq_len(n)) {
      step[i, ] <- solve(diag(q) + crossprod(Lam * W[i, ], Lam), G[i, ])
    }
    slope <- rowSums(step * G)
    frac <- rep(1, n)
    for (h in 0:30) {
      r_new <- value(M + frac * step)
      bad <- r_new$f < r$f + 1e-4 * frac * slope - 1e-12
      if (!any(bad)) break
      frac[bad] <- frac[bad] / 2
    }
    ## At low inner order the rule's value and its moment-based gradient
    ## disagree slightly, so a site can stall short of G = 0. The mode only
    ## centres the outer nodes; stop there and report the residual.
    frac[bad] <- 0
    if (max(abs(frac * step)) < 1e-8) break
    M <- M + frac * step
    r <- value(M)
  }
  W <- pmax(matrix(r$w, n, p), 0)
  Zarr <- array(0, c(n, K, q))
  logdet <- numeric(n)
  for (i in seq_len(n)) {
    R <- chol(diag(q) + crossprod(Lam * W[i, ], Lam))
    logdet[i] <- -sum(log(diag(R)))
    Zarr[i, , ] <- rep(M[i, ], each = K) + Zs %*% t(backsolve(R, diag(q)))
  }
  ZZ <- matrix(Zarr, n * K, q)
  rows <- rep(seq_len(n), K)
  Eta <- A[rows, , drop = FALSE] + ZZ %*% t(Lam)
  rr <- inner(as.vector(Eta), as.vector(Y[rows, , drop = FALSE]),
              rep(sd, each = n * K), ri, grad)
  logg <- if (grad) rr$logg else rr
  Tm <- matrix(rowSums(matrix(logg, n * K, p)) - rowSums(ZZ^2) / 2 -
                 q * log(2 * pi) / 2, n, K) + rep(lw, each = n)
  site <- lse_rows(Tm) + logdet
  out <- list(loglik = sum(site), site = site, min_w = min_w, newton = iters,
              mode = M, mode_resid = max(abs(G)))
  if (grad) {
    ## Fisher identity: the score of the marginal likelihood is the posterior
    ## mean of the complete-data score. Evaluated with the same nodes; it is
    ## NOT the exact derivative of the finite rule (the nodes move).
    om <- as.vector(exp(Tm - lse_rows(Tm)))
    D1 <- matrix(rr$d1, n * K, p) * om
    out$grad <- list(beta = colSums(D1), Lam = crossprod(D1, ZZ),
                     sd = colSums(matrix(rr$du, n * K, p) * om))
  }
  out
}

## ---- independent reference: fixed Gauss-Legendre over z and u --------------
direct <- function(Y, beta, Lam, sd, no = 121L, ni = 201L, B = 8, Bu = 10) {
  q <- ncol(Lam); p <- ncol(Y)
  go <- gl(no, -B, B); gi <- gl(ni, -Bu, Bu)
  idx <- as.matrix(expand.grid(rep(list(seq_len(no)), q)))
  Z <- matrix(go$x[idx], ncol = q)
  lw <- rowSums(matrix(log(go$w[idx]), ncol = q)) +
    rowSums(stats::dnorm(Z, log = TRUE))
  liw <- log(gi$w) + stats::dnorm(gi$x, log = TRUE)
  Eta0 <- Z %*% t(Lam)
  vapply(seq_len(nrow(Y)), function(i) {
    tot <- lw
    for (j in seq_len(p)) {
      eta <- beta[j] + Eta0[, j]
      tot <- tot + if (sd[j] == 0) {
        stats::dpois(Y[i, j], exp(eta), log = TRUE)
      } else {
        LM <- outer(eta, sd[j] * gi$x, `+`)
        lse_rows(Y[i, j] * LM - exp(LM) - lgamma(Y[i, j] + 1) +
                   rep(liw, each = length(eta)))
      }
    }
    mx <- max(tot)
    mx + log(sum(exp(tot - mx)))
  }, numeric(1L))
}

