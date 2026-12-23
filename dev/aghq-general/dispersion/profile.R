## Rank-one model, p traits, one row per site and trait:
##   eta_ij = beta_j + lambda_j z_i + sigma_j u_ij,  y_ij ~ family(eta_ij, disp_j)
## All 3p + p parameters free (beta, lambda, log sigma, log disp). Profile of the
## likelihood over log disp_1. Nested Gauss-Hermite (non-adaptive, fixed nodes);
## the final value is re-checked with more than double the nodes.
## usage: Rscript profile.R <family: gamma|nb2|gauss> <seed> [n] [p] [R]
Sys.setenv(OMP_NUM_THREADS = 1, OPENBLAS_NUM_THREADS = 1)
source("fisher.R")
a <- commandArgs(TRUE); fam <- a[1]; seed <- as.integer(a[2])
n <- if (length(a) > 2) as.integer(a[3]) else 300L
p <- if (length(a) > 3) as.integer(a[4]) else 5L
R <- if (length(a) > 4) as.integer(a[5]) else 1L     # replicate rows per cell sharing u
set.seed(seed)
lam0 <- c(0.6, 0.5, 0.4, 0.7, 0.5, 0.6)[1:p]; sig0 <- rep(0.5, p); disp0 <- rep(5, p)
if (fam == "gauss") disp0 <- rep(0.5, p)
T0 <- sqrt(lam0^2 + sig0^2); mean0 <- 5; beta0 <- log(mean0) - T0^2 / 2
z <- rnorm(n); U <- array(rnorm(n * p), c(n, p))
Y <- array(NA_real_, c(n, p, R))
for (j in 1:p) for (r in 1:R) {
  eta <- beta0[j] + lam0[j] * z + sig0[j] * U[, j]
  Y[, j, r] <- switch(fam, gamma = rgamma(n, disp0[j], rate = disp0[j] / exp(eta)),
    nb2 = rnbinom(n, size = disp0[j], mu = exp(eta)), gauss = rnorm(n, eta, disp0[j]))
}
## cell constants (do not depend on eta)
cc <- function(j, ph) {  # n x R constant part of log f
  y <- Y[, j, ]
  switch(fam, nb2 = lgamma(y + ph) - lgamma(ph) - lgamma(y + 1) + ph * log(ph),
    gamma = ph * log(ph) - lgamma(ph) + (ph - 1) * log(y), gauss = -0.5 * log(2 * pi) - log(ph) + 0 * y)
}
negll <- function(par, kz, ku, fixed = NULL) {   # par = beta, lambda, lsig, ldisp
  if (!is.null(fixed)) { par <- append(par, fixed$value, fixed$pos - 1) }
  beta <- par[1:p]; lam <- par[p + 1:p]; sg <- exp(par[2 * p + 1:p]); ph <- exp(par[3 * p + 1:p])
  rz <- gh(kz); ru <- gh(ku); tot <- numeric(n)
  lg <- matrix(0, n, kz)                       # sum over traits of log g_j(z node)
  for (j in 1:p) {
    base <- cc(j, ph[j]); G <- matrix(0, n, kz)
    for (m in 1:kz) {
      a0 <- beta[j] + lam[j] * rz$x[m]
      eta <- a0 + sg[j] * ru$x                 # ku
      L <- matrix(0, n, ku)
      for (r in 1:R) {
        y <- Y[, j, r]
        L <- L + switch(fam,
          nb2 = { lpm <- outer(rep(1, n), pmax(log(ph[j]), eta) + log1p(exp(-abs(log(ph[j]) - eta))))
                  ph[j] * (-lpm) + y %o% eta - y * lpm },
          gamma = -ph[j] * outer(rep(1, n), eta) - ph[j] * y %o% exp(-eta),
          gauss = -0.5 * (outer(y, eta, `-`) / ph[j])^2)
      }
      L <- L + rep(log(ru$w), each = n); top <- apply(L, 1, max)
      G[, m] <- top + log(rowSums(exp(L - top)))
    }
    lg <- lg + G + rowSums(matrix(base, n)) 
  }
  M <- lg + rep(log(rz$w), each = n); top <- apply(M, 1, max)
  -sum(top + log(rowSums(exp(M - top))))
}
## start: crude moments
st <- c(log(colMeans(Y[, , 1])) - 0.1, rep(0.4, p), rep(log(0.4), p), rep(log(if (fam == "gauss") 0.5 else 3), p))
lo <- c(rep(-Inf, p), rep(-3, p), rep(-6, p), rep(-4, p)); hi <- c(rep(Inf, p), rep(3, p), rep(log(3), p), rep(6, p))
KZ <- 11; KU <- 20
fit <- function(start, fixed = NULL) {
  if (!is.null(fixed)) { keep <- -fixed$pos; s <- start[keep]; l <- lo[keep]; h <- hi[keep] } else { s <- start; l <- lo; h <- hi }
  o <- optim(s, negll, kz = KZ, ku = KU, fixed = fixed, method = "L-BFGS-B", lower = l, upper = h,
             control = if (fam == 'gauss') list(maxit = 500, factr = 1e2) else list(maxit = 100, factr = 1e7))
  full <- if (is.null(fixed)) o$par else append(o$par, fixed$value, fixed$pos - 1)
  list(par = full, nll = o$value, conv = o$convergence, counts = o$counts[1])
}
t0 <- proc.time()[3]; f0 <- fit(st)
cat(sprintf("free fit: nll %.3f conv %d evals %d time %.0fs\n", f0$nll, f0$conv, f0$counts, proc.time()[3] - t0))
chk <- negll(f0$par, 40, 70)     # more than double the u nodes, 2.7x z nodes
cat(sprintf("refined-grid check: fit grid %.4f refined %.4f diff %.2e\n", f0$nll, chk, f0$nll - chk))
pos <- 3 * p + 1; grid <- log(if (fam == 'gauss') c(0.1, 0.25, 0.5, 1, 2) else c(2.5, 5, 10, 25, 1000))
rows <- list(); cur <- f0$par
for (g in grid[order(abs(grid - log(disp0[1])))]) {   # outward from the MLE, warm start from nearest
  t1 <- proc.time()[3]
  f <- fit(cur, list(pos = pos, value = g)); cur <- f$par
  rows[[length(rows) + 1]] <- data.frame(family = fam, seed = seed, n = n, p = p, R = R,
    disp1_fixed = exp(g), disp1_mle = exp(f0$par[pos]), disp1_true = disp0[1],
    nll = f$nll, nll_refined = negll(f$par, 30, 60), dev = NA_real_, sigma1 = exp(f$par[2 * p + 1]), sigma1_mle = exp(f0$par[2 * p + 1]),
    sigma1_true = sig0[1], lambda1 = f$par[p + 1], conv = f$conv, secs = round(proc.time()[3] - t1))
  write.csv(do.call(rbind, rows), sprintf("partial-%s-s%d-n%d-p%d-R%d.csv", fam, seed, n, p, R), row.names = FALSE)
  cat(sprintf("disp1 %.3g: nll %.3f sigma1 %.3f conv %d (%.0fs)\n", exp(g), f$nll, rows[[length(rows)]]$sigma1, f$conv, proc.time()[3] - t1))
}
## sigma free vs sigma = 0 (all traits): cost of dropping the unique effect
res <- do.call(rbind, rows)
best <- min(res$nll_refined); res$dev <- 2 * (res$nll_refined - best); res$dev_fitgrid <- 2 * (res$nll - min(res$nll))
res <- res[order(res$disp1_fixed), ]; rownames(res) <- NULL
res$nll_check_diff <- f0$nll - chk
write.csv(res, sprintf("profile-%s-s%d-n%d-p%d-R%d.csv", fam, seed, n, p, R), row.names = FALSE)
print(res[, c("disp1_fixed","disp1_mle","dev","sigma1","sigma1_mle","conv")], digits = 4)
