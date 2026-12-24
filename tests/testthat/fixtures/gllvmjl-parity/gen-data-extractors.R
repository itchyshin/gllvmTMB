## Writes data-twolevel-gaussian.csv, the response table for the extractor
## parity test (test-gllvmjl-parity-extractors.R). NOT run by the test suite;
## provenance only. Run from this directory: Rscript gen-data-extractors.R
##
## Two-level Gaussian: p = 4 traits, 50 units x 4 replicate observations.
## y = beta + Lambda_B z_unit + u_B + Lambda_W z_obs + u_W, rank 1 at both
## tiers plus a trait-specific diagonal at both tiers. Long format with the
## columns unit, obs (one id per unit x replicate), trait, y; 10 significant
## digits so both engines read the same bytes.
set.seed(20261206)
p <- 4; n_unit <- 50; n_rep <- 4
beta <- c(0.5, -0.2, 0.3, 0.0)
LB <- c(0.9, -0.6, 0.7, 0.5); sB <- c(0.5, 0.4, 0.6, 0.3)
LW <- c(0.5, 0.4, -0.3, 0.6); sW <- c(0.5, 0.6, 0.4, 0.5)
rows <- vector("list", n_unit * n_rep); k <- 0L
for (u in seq_len(n_unit)) {
  eb <- LB * rnorm(1) + sB * rnorm(p)
  for (r in seq_len(n_rep)) {
    k <- k + 1L
    y <- beta + eb + LW * rnorm(1) + sW * rnorm(p)
    rows[[k]] <- data.frame(unit = u, obs = k, trait = paste0("t", seq_len(p)),
                            y = signif(y, 10))
  }
}
write.csv(do.call(rbind, rows), "data-twolevel-gaussian.csv", row.names = FALSE)
