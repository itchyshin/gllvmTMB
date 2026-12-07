## Writes data-cl-gamma.csv and data-cl-beta.csv for
## test-gllvmjl-parity-communality-link.R (long format: site, trait, y).
## p = 5 traits, n = 150 sites, one latent axis. Same recipe and seeds as the
## GLLVModels.jl parity scorecard's `gamma` (seed 142) and `beta` (seed 141)
## tables (docs/dev-log/parity-scorecard/sim_data.R, GLLVModels.jl #1649):
##   eta_ij = b_j + Lambda_j z_i, b = seq(-0.3, 0.4, length = 5) (+ 0.5 for
##   Gamma), Lambda = seq(0.8, 0.3, length = 5), z_i ~ N(0, 1);
##   Gamma: shape 2 + 0.5 j, mean exp(eta); Beta: mean plogis(eta),
##   precision 8 + j, clamped to [1e-4, 1 - 1e-4].
## Run from this directory: Rscript gen-data-communality-link.R
gen_cl <- function(fam, seed, b0 = 0) {
  set.seed(seed)
  p <- 5L; n <- 150L
  L <- seq(0.8, 0.3, length.out = p)
  b <- seq(-0.3, 0.4, length.out = p) + b0
  z <- rnorm(n)
  rnorm(n); rnorm(n) # covariates drawn by the scorecard recipe (unused here)
  eta <- matrix(rep(b, each = n), n, p) + outer(z, L)
  Y <- matrix(NA_real_, n, p)
  for (j in seq_len(p)) {
    e <- eta[, j]
    Y[, j] <- switch(fam,
      gamma = rgamma(n, shape = 2 + 0.5 * j, rate = (2 + 0.5 * j) / exp(e)),
      beta = {
        mu <- plogis(e); ph <- 8 + j
        pmin(pmax(rbeta(n, mu * ph, (1 - mu) * ph), 1e-4), 1 - 1e-4)
      }
    )
  }
  data.frame(
    site = rep(seq_len(n), each = p),
    trait = rep(paste0("t", seq_len(p)), times = n),
    y = signif(as.vector(t(Y)), 10)
  )
}
write.csv(gen_cl("gamma", 142, b0 = 0.5), "data-cl-gamma.csv", row.names = FALSE)
write.csv(gen_cl("beta", 141), "data-cl-beta.csv", row.names = FALSE)
