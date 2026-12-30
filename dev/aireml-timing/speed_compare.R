# Whole default fits (restarts and standard errors) with and without the exact Hessian.
# Usage: Rscript speed_compare.R LIBDIR TRAITS SEED
args <- commandArgs(TRUE); suppressMessages(library(gllvmTMB, lib.loc = args[1]))
p <- as.integer(args[2]); n <- 200L; set.seed(1000 * p + as.integer(args[3])); K <- 2L
y <- matrix(rnorm(K * p, 0, .5), p) %*% matrix(rnorm(K * n), K) + runif(p, .5, 1.5) * matrix(rnorm(p * n), p)
x <- matrix(rnorm(p * n), p); y <- y + .3 * x
d <- data.frame(y = c(y), x = c(x), trait = factor(rep(1:p, n)), unit = factor(rep(1:n, each = p)))
for (reml in c(TRUE, FALSE)) for (exact in c(FALSE, TRUE)) {
  t <- system.time(f <- suppressMessages(suppressWarnings(gllvmTMB(y ~ 0 + trait + x + latent(0 + trait | unit, d = 2),
    data = d, trait = "trait", unit = "unit", REML = reml, control = gllvmTMBcontrol(gaussian_hessian = exact)))))[["elapsed"]]
  cat("ROW", p, args[3], reml, exact, sprintf("%.2f %.7f %d", t, f$opt$objective, f$opt$convergence), format(f$opt$gaussian_hessian), isTRUE(f$sd_report$pdHess), "\n")
}
