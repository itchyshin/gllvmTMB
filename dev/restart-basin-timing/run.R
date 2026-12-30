## Time the ordinary restart set against the extra second-term starts.
## Usage:
##   OPENBLAS_NUM_THREADS=1 OMP_NUM_THREADS=1 \
##     Rscript --vanilla dev/restart-basin-timing/run.R 4
##
## T must be 4, 10 or 20. The script writes CSV rows
## T,seed,old_sec,new_sec,old_nll,new_nll,n_starts_old,n_starts_new
## to stdout. Totoro runs the full table; do not commit large result files.

args <- commandArgs(trailingOnly = TRUE)
if (length(args) != 1L) {
  stop("Usage: Rscript --vanilla dev/restart-basin-timing/run.R T, where T is 4, 10 or 20")
}
T <- as.integer(args[[1L]])
if (!T %in% c(4L, 10L, 20L)) {
  stop("T must be 4, 10 or 20")
}

Sys.setenv(OPENBLAS_NUM_THREADS = "1", OMP_NUM_THREADS = "1")
suppressPackageStartupMessages({
  if (requireNamespace("pkgload", quietly = TRUE) && file.exists("DESCRIPTION")) {
    pkgload::load_all(".", quiet = TRUE)
  } else {
    library(gllvmTMB)
  }
})
TMB::openmp(1)

simulate_gated <- function(n_traits, seed, n_sp = 30L, n_rep = 5L) {
  set.seed(seed)
  A <- ape::vcv(ape::rcoal(n_sp), corr = TRUE)
  C <- t(chol(A))
  dd <- expand.grid(trait = seq_len(n_traits), rep = seq_len(n_rep), sp = seq_len(n_sp))
  obs <- (dd$sp - 1L) * n_rep + dd$rep
  N <- n_sp * n_rep
  lam <- seq(0.8, -0.4, length.out = n_traits)
  P <- C %*% stats::rnorm(n_sp) %*% t(lam) +
    C %*% matrix(stats::rnorm(n_sp * n_traits, sd = 0.4), n_sp)
  E <- stats::rnorm(N) %*% t(lam / 2) +
    matrix(stats::rnorm(N * n_traits, sd = 0.5), N)
  dd$value <- P[cbind(dd$sp, dd$trait)] + E[cbind(obs, dd$trait)]
  dd$species <- factor(rownames(A)[dd$sp], levels = rownames(A))
  dd$trait <- factor(paste0("t", dd$trait))
  dd$obs <- factor(obs)
  rownames(A) <- colnames(A) <- levels(dd$species)
  list(data = dd, A = A)
}

fit_once <- function(fx, second_term_starts) {
  start <- proc.time()[["elapsed"]]
  fit <- suppressMessages(suppressWarnings(gllvmTMB(
    value ~ 0 + trait + phylo_latent(species, d = 1, vcv = fx$A) +
      latent(0 + trait | obs, d = 1),
    data = fx$data, trait = "trait", unit = "obs", cluster = "species",
    silent = TRUE,
    control = gllvmTMBcontrol(
      se = FALSE, n_init = 3L, second_term_starts = second_term_starts
    )
  )))
  list(
    sec = proc.time()[["elapsed"]] - start,
    nll = fit$opt$objective,
    n_starts = nrow(fit$restart_history)
  )
}

cat("T,seed,old_sec,new_sec,old_nll,new_nll,n_starts_old,n_starts_new\n")
for (seed in 1:3) {
  fx <- simulate_gated(T, seed)
  old <- fit_once(fx, FALSE)
  new <- fit_once(fx, TRUE)
  cat(sprintf(
    "%d,%d,%.3f,%.3f,%.6f,%.6f,%d,%d\n",
    T, seed, old$sec, new$sec, old$nll, new$nll, old$n_starts, new$n_starts
  ))
}
