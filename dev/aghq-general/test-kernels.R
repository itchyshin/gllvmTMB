args <- commandArgs(FALSE)
here <- dirname(normalizePath(sub("^--file=", "", args[grep("^--file=", args)][1])))
source(file.path(here, "kernels.R"))

eta_g <- seq(-12, 12, by = 1.5)
phis <- c(0.3, 1, 5, 50)
grid_for <- function(nm, eta) {
  if (nm == "poisson_log") return(expand.grid(eta = eta, y = c(0, 1, 3, 17, 60)))
  if (grepl("^binomial", nm)) {
    g <- do.call(rbind, lapply(c(1, 10, 40), function(n)
      expand.grid(eta = eta, size = n, y = unique(c(0, 1, floor(n / 2), n)))))
    return(g)
  }
  if (nm == "nbinom2_log") return(expand.grid(eta = eta, y = c(0, 1, 3, 17, 60), phi = phis))
  if (nm == "gamma_log") return(expand.grid(eta = eta, y = c(0.01, 1, 25), phi = phis))
}
aux_of <- function(g) { a <- list(); if (!is.null(g$size)) a$size <- g$size; if (!is.null(g$phi)) a$phi <- g$phi; a }

pass <- TRUE; rows <- list()
for (nm in names(aghq_kernels)) {
  k <- aghq_kernels[[nm]]
  g <- grid_for(nm, eta_g)
  r <- aghq_kernel_check(k, g$y, g$eta, aux_of(g))
  e <- setNames(r$errors$value, r$errors$quantity)
  # tails: finiteness only
  gt <- grid_for(nm, c(-30, 30))
  fin <- all(is.finite(k$ll(gt$y, gt$eta, aux_of(gt)))) &&
         all(is.finite(k$d1(gt$y, gt$eta, aux_of(gt)))) &&
         all(is.finite(k$d2(gt$y, gt$eta, aux_of(gt))))
  if (!is.null(k$daux)) fin <- fin && all(is.finite(k$daux(gt$y, gt$eta, aux_of(gt))))
  # closed form (|a-b|/max(1,|b|) <= 1e-10).  Binomial: R's dbinom takes only p,
  # so 1-p loses precision in the tails; restricted to the range given below.
  er <- switch(nm,
    binomial_cloglog = c(-6, 1), binomial_logit = c(-3, 3), binomial_probit = c(-3, 3),
    eta_g)
  gc <- grid_for(nm, seq(er[1], er[2], length.out = 9)); ac <- aux_of(gc)
  mu <- exp(gc$eta)
  ref <- switch(nm,
    poisson_log = dpois(gc$y, mu, log = TRUE),
    binomial_logit = dbinom(gc$y, gc$size, plogis(gc$eta), log = TRUE),
    binomial_probit = dbinom(gc$y, gc$size, pnorm(gc$eta), log = TRUE),
    binomial_cloglog = dbinom(gc$y, gc$size, -expm1(-mu), log = TRUE),
    nbinom2_log = dnbinom(gc$y, size = gc$phi, mu = mu, log = TRUE),
    gamma_log = dgamma(gc$y, shape = gc$phi, rate = gc$phi / mu, log = TRUE))
  cf <- max(.rel(k$ll(gc$y, gc$eta, ac), ref))
  ok <- r$ok && fin && cf <= 1e-10
  pass <- pass && ok
  rows[[nm]] <- data.frame(kernel = nm, d1 = e["d1_vs_ll"], d2 = e["d2_vs_d1"],
    daux = if (is.na(e["daux_vs_ll"])) NA else e["daux_vs_ll"], max_d2 = e["max_d2"],
    closed_form = cf, tails_finite = fin, ok = ok, row.names = NULL)
}
# binomial symmetry at the tails: ll(y, n, eta) == ll(n-y, n, -eta) (logit, probit)
for (nm in c("binomial_logit", "binomial_probit")) {
  k <- aghq_kernels[[nm]]; g <- grid_for(nm, c(-30, -12, 12, 30)); a <- aux_of(g)
  s <- max(.rel(k$ll(g$y, g$eta, a), k$ll(g$size - g$y, -g$eta, a)))
  cat(sprintf("%s tail symmetry max err %.2e\n", nm, s))
  if (!(s <= 1e-10)) pass <- FALSE
}

out <- do.call(rbind, rows)
op <- options(width = 160, digits = 3, scipen = 0); print(out); options(op)

# Negative controls
gp <- grid_for("poisson_log", eta_g)
bad_p <- aghq_kernels$poisson_log; bad_p$d1 <- function(y, eta, aux) y + exp(eta)
rp <- aghq_kernel_check(bad_p, gp$y, gp$eta, list())
gb <- grid_for("binomial_logit", eta_g)
bad_b <- aghq_kernels$binomial_logit
bad_b$d2 <- function(y, eta, aux) -aux$size * plogis(eta)   # missing (1-p)
rb <- aghq_kernel_check(bad_b, gb$y, gb$eta, aux_of(gb))
cat("negative control, broken poisson d1: ok =", rp$ok, "\n")
cat("negative control, broken binomial d2: ok =", rb$ok, "\n")
if (rp$ok || rb$ok) pass <- FALSE

if (pass) { cat("KERNELS PASS\n") } else { cat("KERNELS FAIL\n"); quit(status = 1) }
