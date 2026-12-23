## Three factors, old against new engine, no rule. Usage: rank3.R <poisson|binomial> <old|new> <folder>
suppressMessages(library(gllvmTMB)); ns <- asNamespace("gllvmTMB"); a <- commandArgs(TRUE)
stopifnot(exists(".aghq_nested_random_starts", envir = ns, inherits = FALSE) == (a[2L] == "new"))
bin <- a[1L] == "binomial"; set.seed(5290000L + bin); p <- 8L; n <- 100L
L <- matrix(runif(p * 3, 0.4, 0.9) * sample(c(-1, 1), p * 3, TRUE), p); L[upper.tri(L)] <- 0
eta <- rep(if (bin) runif(p, -0.8, 0.8) else runif(p, -0.5, 0.5), each = n) + as.vector(tcrossprod(matrix(rnorm(n * 3), n), L)) + rnorm(n * p) * 0.4
dat <- data.frame(trait = factor(rep(sprintf("t%02d", seq_len(p)), each = n)), site = factor(rep(seq_len(n), p)), size = 5)
dat$y <- if (bin) rbinom(n * p, 5, plogis(eta)) else rpois(n * p, exp(eta))
f <- if (bin) cbind(y, size - y) ~ 0 + trait + latent(0 + trait | site, d = 3) else y ~ 0 + trait + latent(0 + trait | site, d = 3)
t0 <- proc.time()[[3L]]
fit <- suppressWarnings(suppressMessages(gllvmTMB(f, dat, unit = "site", family = if (bin) binomial() else poisson(), control = gllvmTMBcontrol(aghq = 9L, aghq_ridge = Inf, se = FALSE))))
out <- data.frame(family = a[1L], engine = a[2L], route = fit$aghq$route, objective = sprintf("%.10f", fit$opt$objective), converged = fit$aghq$converged, agree = fit$aghq$starts_agree,
  spread = fit$aghq$start_spread, n_starts = fit$aghq$n_starts, seconds = proc.time()[[3L]] - t0)
write.csv(out, file.path(a[3L], sprintf("rank3-%s-%s.csv", a[1L], a[2L])), row.names = FALSE); print(out); cat("RANK3 DONE\n")
