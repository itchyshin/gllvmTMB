## Standalone numerical smoke test for the rank-two Poisson nested AGHQ design
## (dev/aghq-general/02-rank-two-poisson-design.md). Base R only. It fits
## nothing and changes no package code. It evaluates the proposed nested rule
## at FIXED parameters on tiny panels and compares it with an independent
## fixed-grid Gauss-Legendre integral over the original normal variables.
##
## Usage: Rscript --vanilla dev/aghq-general/smoke-rank2-poisson.R [repo-root]
## The optional repo root enables the cross-check against the shipped
## rank-one objective in R/aghq-poisson-unique.R (read only).

args <- commandArgs(trailingOnly = TRUE)
repo <- if (length(args)) args[1L] else "."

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

## ---- fixtures --------------------------------------------------------------
set.seed(20261221)
p <- 5L
beta <- c(0.8, 0.3, 1.2, 0.5, 1.0)
Lam <- cbind(c(0.6, -0.4, 0.5, 0.3, -0.5), c(0, 0.5, -0.3, 0.4, 0.2))
sdv <- c(0.3, 0.5, 0.2, 0.4, 0.6)
sim <- function(n, Lam, sdv) {
  eta <- matrix(beta, n, p, byrow = TRUE) +
    matrix(rnorm(n * ncol(Lam)), n) %*% t(Lam) +
    matrix(rnorm(n * p), n) * rep(sdv, each = n)
  matrix(rpois(n * p, exp(eta)), n)
}
Y <- sim(6L, Lam, sdv)
Y[1L, ] <- 0L                         # an all-zero site
Y[2L, 3L] <- 60L                      # one large count
cat("Tiny panel (6 sites x 5 traits):\n"); print(Y)

report <- function(label, x) cat(sprintf("%-58s %s\n", label, x))
fmt <- function(x) formatC(x, format = "e", digits = 2)

cat("\n== 1. Independent reference is itself converged ==\n")
ref <- direct(Y, beta, Lam, sdv)
ref_fine <- direct(Y[1:2, , drop = FALSE], beta, Lam, sdv, no = 161L, ni = 301L,
                   B = 9, Bu = 11)
report("max |ref(121,201) - ref(161,301)| on sites 1-2", fmt(max(abs(ref[1:2] - ref_fine))))

cat("\n== 2. Rank two, free unique variances: nested rule vs reference ==\n")
for (k in c(3L, 5L, 7L, 9L, 11L, 15L, 21L)) {
  a <- nested(Y, beta, Lam, sdv, k, k)
  report(sprintf("k_outer = k_inner = %2d: max site |diff|, panel diff, mode resid", k),
         paste(fmt(max(abs(a$site - ref))), fmt(a$loglik - sum(ref)), fmt(a$mode_resid)))
}
a <- nested(Y, beta, Lam, sdv, 9L, 15L)
report("k_outer = 9, k_inner = 15: panel diff", fmt(a$loglik - sum(ref)))
a <- nested(Y, beta, Lam, sdv, 15L, 9L)
report("k_outer = 15, k_inner = 9: panel diff", fmt(a$loglik - sum(ref)))
report("smallest inner curvature weight seen (should be >= 0)", fmt(a$min_w))

cat("\n== 3. Zero-uniqueness limit (all unique SDs zero) ==\n")
ref0 <- direct(Y, beta, Lam, rep(0, p))
a <- nested(Y, beta, Lam, rep(0, p), 15L, 15L)
report("k = 15: panel diff vs loadings-only reference", fmt(a$loglik - sum(ref0)))
mixed <- c(0.3, 0, 0.2, 0, 0.6)
a <- nested(Y, beta, Lam, mixed, 15L, 15L)
report("k = 15: panel diff with two unique SDs at zero",
       fmt(a$loglik - sum(direct(Y, beta, Lam, mixed))))

cat("\n== 4. Rank-one limit (second loading column zero) ==\n")
Lam1 <- cbind(Lam[, 1L], 0)
ref1 <- direct(Y, beta, Lam[, 1L, drop = FALSE], sdv, no = 201L)
a2 <- nested(Y, beta, Lam1, sdv, 15L, 15L)
a1 <- nested(Y, beta, Lam[, 1L, drop = FALSE], sdv, 15L, 15L)
report("rank-two rule with zero column vs 1-D reference", fmt(a2$loglik - sum(ref1)))
report("rank-one rule vs 1-D reference", fmt(a1$loglik - sum(ref1)))
shipped <- file.path(repo, "R", c("aghq-control.R", "aghq-poisson-unique.R"))
if (all(file.exists(shipped))) {
  env <- new.env()
  for (f in shipped) sys.source(f, envir = env)
  n <- nrow(Y)
  dat <- list(n_sites = n, n_traits = p, site_id = rep(seq_len(n) - 1L, p),
              trait_id = rep(seq_len(p) - 1L, each = n), y = as.vector(Y),
              X_fix = diag(p)[rep(seq_len(p), each = n), ], offset_vec = rep(0, n * p))
  par <- c(beta, Lam[, 1L], log(sdv))
  names(par) <- rep(c("b_fix", "theta_rr_B", "theta_diag_B"), each = p)
  fn <- env$.aghq_poisson_unique_objective(dat, par, env$.aghq_grid(1L, 15L))
  report("shipped rank-one objective vs 1-D reference", fmt(-fn(par) - sum(ref1)))
} else {
  report("shipped rank-one objective", "skipped (repo root not found)")
}

cat("\n== 5. Rotation and sign of the loadings ==\n")
th <- 0.7
Q <- matrix(c(cos(th), sin(th), -sin(th), cos(th)), 2L)
for (k in c(5L, 9L, 15L)) {
  b0 <- nested(Y, beta, Lam, sdv, k, k)$loglik
  report(sprintf("k = %2d: rotated minus unrotated, sign-flipped minus unrotated", k),
         paste(fmt(nested(Y, beta, Lam %*% Q, sdv, k, k)$loglik - b0),
               fmt(nested(Y, beta, Lam %*% diag(c(1, -1)), sdv, k, k)$loglik - b0)))
}

cat("\n== 6. Fisher-identity gradient vs central differences of the rule ==\n")
theta <- c(beta, as.vector(Lam), sdv)
f <- function(th, k) nested(Y, th[1:p], matrix(th[p + seq_len(2L * p)], p),
                            th[3L * p + seq_len(p)], k, k)$loglik
for (k in c(5L, 9L, 15L)) {
  g <- nested(Y, beta, Lam, sdv, k, k, grad = TRUE)$grad
  ga <- c(g$beta, as.vector(g$Lam), g$sd)
  gn <- vapply(seq_along(theta), function(j) {
    e <- replace(numeric(length(theta)), j, 1e-5)
    (f(theta + e, k) - f(theta - e, k)) / 2e-5
  }, numeric(1L))
  report(sprintf("k = %2d: max |identity - numeric|, max |numeric|", k),
         paste(fmt(max(abs(ga - gn))), fmt(max(abs(gn)))))
}

cat("\n== 7. Cost of one evaluation, 200 sites x 5 traits ==\n")
Yb <- sim(200L, Lam, sdv)
for (k in c(5L, 9L, 15L)) {
  t0 <- system.time(b <- nested(Yb, beta, Lam, sdv, k, k))[["elapsed"]]
  t1 <- system.time(nested(Yb, beta, Lam, sdv, k, k, grad = TRUE))[["elapsed"]]
  report(sprintf("k = %2d: seconds (value), seconds (value + gradient), Newton its", k),
         sprintf("%.2f %.2f %d", t0, t1, b$newton))
}
t0 <- system.time(nested(Yb, beta, Lam[, 1L, drop = FALSE], sdv, 15L, 15L))[["elapsed"]]
report("rank-one rule, k = 15: seconds (value)", sprintf("%.2f", t0))
cat("\n"); print(sessionInfo()$R.version$version.string)
