# Exact-Hessian search against the ordinary search on small, hard datasets.
# Usage: Rscript hard_compare.R PKGDIR FIRST_SEED N_SEEDS
args <- commandArgs(TRUE)
suppressMessages(pkgload::load_all(args[1], quiet = TRUE, compile = FALSE))
one <- function(d, K, reml, uniq, exact, n_init) {
  form <- if (uniq) y ~ 0 + trait + x + latent(0 + trait | unit, d = K)
          else y ~ 0 + trait + x + latent(0 + trait | unit, d = K, unique = FALSE)
  t0 <- proc.time()[["elapsed"]]
  f <- tryCatch(suppressMessages(suppressWarnings(gllvmTMB(form, data = d, trait = "trait", unit = "unit", REML = reml,
    control = gllvmTMBcontrol(se = FALSE, gaussian_hessian = exact, n_init = n_init)))), error = function(e) NULL)
  s <- proc.time()[["elapsed"]] - t0
  if (is.null(f)) return(sprintf("NA NA NA %.2f NA", s))
  sprintf("%.7f %d %.1e %.2f %s", f$opt$objective, f$opt$convergence, max(abs(f$tmb_obj$gr(f$opt$par))), s, f$opt$gaussian_hessian %||% "off")
}
for (s in as.integer(args[2]) + seq_len(as.integer(args[3])) - 1L) {
  set.seed(s)
  p <- sample(4:8, 1); n <- sample(c(15, 25, 40, 60), 1); K <- sample(1:2, 1); sdL <- sample(c(.3, .8, 2), 1)
  L <- matrix(rnorm(K * p, 0, sdL), p); x <- matrix(rnorm(p * n), p)
  y <- L %*% matrix(rnorm(K * n), K) + .3 * x + runif(p, .1, 1.5) * matrix(rnorm(p * n), p)
  d <- data.frame(y = c(y), x = c(x), trait = factor(rep(1:p, n)), unit = factor(rep(1:n, each = p)))
  for (reml in c(TRUE, FALSE)) for (uniq in c(TRUE, FALSE)) {
    if (!uniq && s %% 3) next
    cat("ROW", s, p, n, K, sdL, reml, uniq, "|", one(d, K, reml, uniq, FALSE, 3L), "|", one(d, K, reml, uniq, TRUE, 3L), "|",
        if (uniq) one(d, K, reml, uniq, TRUE, 15L) else "NA", "\n")
  }
}
cat("DONE\n")
