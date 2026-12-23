## Controls and an independent Monte Carlo check of fisher.R.
## (a) MC check: Gamma and NB2, one obs per cell, score covariance from simulated
##     data vs the exact information in fisher.R.
## (b) POSITIVE control: Gamma with R = 10 replicate rows per cell sharing the
##     same normal effect u (separation known to be easy: within-cell spread
##     gives the shape, between-cell spread gives T).
## (c) NEGATIVE control: Gaussian identity, one obs per cell. Only T^2 + tau^2
##     reaches the likelihood, so (T, log tau) cannot be separated: info singular.
Sys.setenv(OMP_NUM_THREADS = 1, OPENBLAS_NUM_THREADS = 1)
source("fisher.R")
set.seed(20261221)
rule <- gh(80)
rsim <- function(fam, n, R, beta, T, disp) {
  u <- rnorm(n); mu <- exp(beta + T * u)
  sapply(seq_len(R), function(r) switch(fam,
    gamma = rgamma(n, shape = disp, rate = disp / mu),
    nb2 = rnbinom(n, size = disp, mu = mu),
    gauss = rnorm(n, beta + T * u, disp)))
}
## log marginal of a cell with R replicate rows sharing u; Y is n x R
logfR <- function(fam, Y, th, rule) {
  beta <- th[1]; T <- th[2]; disp <- exp(th[3])
  ker <- switch(fam, nb2 = aghq_kernels$nbinom2_log, gamma = aghq_kernels$gamma_log)
  M <- sapply(seq_along(rule$x), function(m) {
    eta <- beta + T * rule$x[m]
    s <- 0
    for (r in seq_len(ncol(Y))) s <- s + switch(fam,
      gauss = dnorm(Y[, r], eta, disp, log = TRUE),
      ker$ll(Y[, r], rep(eta, nrow(Y)), list(phi = disp)))
    s + log(rule$w[m]) })
  top <- apply(M, 1, max); top + log(rowSums(exp(M - top)))
}
mcinfo <- function(fam, R, beta, T, disp, n = 30000) {
  Y <- rsim(fam, n, R, beta, T, disp); th <- c(beta, T, log(disp))
  S <- sapply(1:3, function(i) { h <- 1e-4; e <- replace(numeric(3), i, h)
    (logfR(fam, Y, th + e, rule) - logfR(fam, Y, th - e, rule)) / (2 * h) })
  I <- crossprod(S) / n; V <- solve(I)
  c(corr = V[2, 3] / sqrt(V[2, 2] * V[3, 3]), infl_T = sqrt(V[2, 2] * I[2, 2]),
    se_T_300 = sqrt(V[2, 2] / 300), se_ld_300 = sqrt(V[3, 3] / 300),
    cond = kappa(cov2cor(I), exact = TRUE))
}
out <- list()
## (a) MC vs exact, T = 0.5, mean 5, disp 5
for (fam in c("gamma", "nb2")) {
  T <- 0.5; m <- 5; d <- 5
  ex <- summ(fam, m, T, d)
  mc <- mcinfo(fam, 1, log(m) - T^2 / 2, T, d)
  out[[length(out) + 1]] <- data.frame(check = paste0("MC_vs_exact_", fam), R = 1,
    corr = mc["corr"], corr_exact = ex$corr_T_logdisp, se_T_300 = mc["se_T_300"],
    se_T_300_exact = ex$se_T_300, se_ld_300 = mc["se_ld_300"], se_ld_300_exact = ex$se_ld_300,
    cond = mc["cond"])
}
## (b) positive control: gamma, 10 replicates per cell
for (R in c(1, 3, 10)) {
  T <- 0.5; d <- 5; mc <- mcinfo("gamma", R, log(5) - T^2 / 2, T, d)
  out[[length(out) + 1]] <- data.frame(check = "positive_gamma_replicates", R = R,
    corr = mc["corr"], corr_exact = NA, se_T_300 = mc["se_T_300"], se_T_300_exact = NA,
    se_ld_300 = mc["se_ld_300"], se_ld_300_exact = NA, cond = mc["cond"])
}
## (c) negative control: Gaussian one obs per cell, T = 0.5, tau = 0.5 (analytic info is singular)
mc <- mcinfo("gauss", 1, 1, 0.5, 0.5, n = 20000)
out[[length(out) + 1]] <- data.frame(check = "negative_gaussian_T_vs_tau", R = 1,
  corr = mc["corr"], corr_exact = NA, se_T_300 = mc["se_T_300"], se_T_300_exact = NA,
  se_ld_300 = mc["se_ld_300"], se_ld_300_exact = NA, cond = mc["cond"])
res <- do.call(rbind, out); rownames(res) <- NULL
num <- vapply(res, is.numeric, TRUE); res[num] <- lapply(res[num], signif, 4)
write.csv(res, "controls.csv", row.names = FALSE); options(width = 200); print(res)
