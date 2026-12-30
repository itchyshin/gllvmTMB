## Expected Fisher information for (beta, T, log dispersion) of ONE cell
## y | eta ~ family(eta, disp), eta = beta + T u, u ~ N(0,1), one obs per cell.
## T is the TOTAL normal SD (loadings part + unique part). Exact sums/integrals,
## Gauss-Hermite in u, scores by central differences of log f. Run twice with
## doubled nodes and grid; the refined result is the one reported.
Sys.setenv(OMP_NUM_THREADS = 1, OPENBLAS_NUM_THREADS = 1)
source("../kernels.R")
gh <- function(k) { # probabilists' Gauss-Hermite nodes via Golub-Welsch
  J <- diag(sqrt(seq_len(k - 1)), k, k)[-1, ]; M <- matrix(0, k, k)
  M[cbind(1:(k-1), 2:k)] <- sqrt(1:(k-1)); M <- M + t(M)
  e <- eigen(M, symmetric = TRUE); list(x = e$values, w = e$vectors[1, ]^2)
}
logf <- function(fam, y, beta, T, ldisp, rule) {  # log marginal pmf/density, y vector
  eta <- beta + T * rule$x; phi <- exp(ldisp)
  ker <- switch(fam, nb2 = aghq_kernels$nbinom2_log, gamma = aghq_kernels$gamma_log)
  M <- vapply(seq_along(eta), function(m)
    ker$ll(y, rep(eta[m], length(y)), list(phi = phi)), numeric(length(y))) +
    rep(log(rule$w), each = length(y))
  M <- matrix(M, length(y)); top <- apply(M, 1, max)
  top + log(rowSums(exp(M - top)))
}
info <- function(fam, mean_y, T, disp, knodes = 80, ny = 4000) {
  rule <- gh(knodes)
  beta <- log(mean_y) - T^2 / 2; th <- c(beta, T, log(disp))
  if (fam == "nb2") {   # exact sum over y
    ymax <- ceiling(mean_y * 4 + 12 * sqrt(mean_y + mean_y^2 * (exp(T^2) * (1 + 1 / disp)) ) + 50)
    y <- 0:ymax; wy <- rep(1, length(y))
  } else {              # integrate over t = log y, dy = y dt
    mu <- mean_y; sdlog <- sqrt(T^2 + trigamma(disp))
    t <- seq(log(mu) - 12 * sdlog - 2, log(mu) + 8 * sdlog + 2, length.out = ny)
    y <- exp(t); wy <- y * (t[2] - t[1])
  }
  f <- function(th) logf(fam, y, th[1], th[2], th[3], rule)
  l0 <- f(th); p <- exp(l0) * wy
  S <- sapply(1:3, function(i) { h <- 1e-4 * max(1, abs(th[i])); e <- replace(numeric(3), i, h)
    (f(th + e) - f(th - e)) / (2 * h) })
  I <- crossprod(S, S * p)
  list(I = I, mass = sum(p))
}
summ <- function(fam, mean_y, T, disp) {
  a <- info(fam, mean_y, T, disp, 80, 4000); b <- info(fam, mean_y, T, disp, 160, 8000)
  I <- b$I; V <- solve(I); cr <- V[2, 3] / sqrt(V[2, 2] * V[3, 3])
  se <- function(n) sqrt(diag(V) / n)
  data.frame(family = fam, mean = mean_y, T = T, disp = disp,
    mass = b$mass, relchg = max(abs(a$I - b$I) / abs(b$I)),
    corr_T_logdisp = cr, infl_T = sqrt(V[2, 2] * I[2, 2]),   # SE(T) / SE(T | disp known)
    se_T_100 = se(100)[2], se_T_300 = se(300)[2], se_T_1000 = se(1000)[2],
    se_ld_100 = se(100)[3], se_ld_300 = se(300)[3], se_ld_1000 = se(1000)[3],
    cond_num = kappa(cov2cor(I), exact = TRUE))
}
if (sys.nframe() == 0) {
  g <- expand.grid(fam = c("nb2", "gamma"), mean_y = c(1, 5, 20), T = c(0.3, 0.7),
                   disp = c(1, 5, 20), stringsAsFactors = FALSE)
  res <- do.call(rbind, lapply(seq_len(nrow(g)), function(i)
    with(g[i, ], summ(fam, mean_y, T, disp))))
  num <- vapply(res, is.numeric, TRUE); res[num] <- lapply(res[num], signif, 4)
  write.csv(res, "fisher-main.csv", row.names = FALSE)
  print(res[, c("family","mean","T","disp","mass","relchg","corr_T_logdisp","infl_T","se_T_300","se_ld_300")])
}
