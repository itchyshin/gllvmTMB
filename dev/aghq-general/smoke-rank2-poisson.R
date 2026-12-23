## Standalone numerical smoke test for the rank-two Poisson nested AGHQ design
## (dev/aghq-general/02-rank-two-poisson-design.md). Base R only. It fits
## nothing and changes no package code. It evaluates the proposed nested rule
## at FIXED parameters on tiny panels and compares it with an independent
## fixed-grid Gauss-Legendre integral over the original normal variables.
##
## Usage: Rscript --vanilla dev/aghq-general/smoke-rank2-poisson.R [repo-root]
## The optional repo root enables the cross-check against the shipped
## rank-one objective in R/aghq-poisson-unique.R (read only).

args <- commandArgs(trailingOnly = TRUE)
repo <- if (length(args)) args[1L] else "."

here <- dirname(sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE)[1L]))
source(file.path(here, "rank2-poisson-functions.R"))

## ---- fixtures --------------------------------------------------------------
set.seed(20261221)
p <- 5L
beta <- c(0.8, 0.3, 1.2, 0.5, 1.0)
Lam <- cbind(c(0.6, -0.4, 0.5, 0.3, -0.5), c(0, 0.5, -0.3, 0.4, 0.2))
sdv <- c(0.3, 0.5, 0.2, 0.4, 0.6)
sim <- function(n, Lam, sdv) {
  eta <- matrix(beta, n, p, byrow = TRUE) +
    matrix(rnorm(n * ncol(Lam)), n) %*% t(Lam) +
    matrix(rnorm(n * p), n) * rep(sdv, each = n)
  matrix(rpois(n * p, exp(eta)), n)
}
Y <- sim(6L, Lam, sdv)
Y[1L, ] <- 0L                         # an all-zero site
Y[2L, 3L] <- 60L                      # one large count
cat("Tiny panel (6 sites x 5 traits):\n"); print(Y)

report <- function(label, x) cat(sprintf("%-58s %s\n", label, x))
fmt <- function(x) formatC(x, format = "e", digits = 2)

cat("\n== 1. Independent reference is itself converged ==\n")
ref <- direct(Y, beta, Lam, sdv)
ref_fine <- direct(Y[1:2, , drop = FALSE], beta, Lam, sdv, no = 161L, ni = 301L,
                   B = 9, Bu = 11)
report("max |ref(121,201) - ref(161,301)| on sites 1-2", fmt(max(abs(ref[1:2] - ref_fine))))

cat("\n== 2. Rank two, free unique variances: nested rule vs reference ==\n")
for (k in c(3L, 5L, 7L, 9L, 11L, 15L, 21L)) {
  a <- nested(Y, beta, Lam, sdv, k, k)
  report(sprintf("k_outer = k_inner = %2d: max site |diff|, panel diff, mode resid", k),
         paste(fmt(max(abs(a$site - ref))), fmt(a$loglik - sum(ref)), fmt(a$mode_resid)))
}
a <- nested(Y, beta, Lam, sdv, 9L, 15L)
report("k_outer = 9, k_inner = 15: panel diff", fmt(a$loglik - sum(ref)))
a <- nested(Y, beta, Lam, sdv, 15L, 9L)
report("k_outer = 15, k_inner = 9: panel diff", fmt(a$loglik - sum(ref)))
report("smallest inner curvature weight seen (should be >= 0)", fmt(a$min_w))

cat("\n== 3. Zero-uniqueness limit (all unique SDs zero) ==\n")
ref0 <- direct(Y, beta, Lam, rep(0, p))
a <- nested(Y, beta, Lam, rep(0, p), 15L, 15L)
report("k = 15: panel diff vs loadings-only reference", fmt(a$loglik - sum(ref0)))
mixed <- c(0.3, 0, 0.2, 0, 0.6)
a <- nested(Y, beta, Lam, mixed, 15L, 15L)
report("k = 15: panel diff with two unique SDs at zero",
       fmt(a$loglik - sum(direct(Y, beta, Lam, mixed))))

cat("\n== 4. Rank-one limit (second loading column zero) ==\n")
Lam1 <- cbind(Lam[, 1L], 0)
ref1 <- direct(Y, beta, Lam[, 1L, drop = FALSE], sdv, no = 201L)
a2 <- nested(Y, beta, Lam1, sdv, 15L, 15L)
a1 <- nested(Y, beta, Lam[, 1L, drop = FALSE], sdv, 15L, 15L)
report("rank-two rule with zero column vs 1-D reference", fmt(a2$loglik - sum(ref1)))
report("rank-one rule vs 1-D reference", fmt(a1$loglik - sum(ref1)))
shipped <- file.path(repo, "R", c("aghq-control.R", "aghq-poisson-unique.R"))
if (all(file.exists(shipped))) {
  env <- new.env()
  for (f in shipped) sys.source(f, envir = env)
  n <- nrow(Y)
  dat <- list(n_sites = n, n_traits = p, site_id = rep(seq_len(n) - 1L, p),
              trait_id = rep(seq_len(p) - 1L, each = n), y = as.vector(Y),
              X_fix = diag(p)[rep(seq_len(p), each = n), ], offset_vec = rep(0, n * p))
  par <- c(beta, Lam[, 1L], log(sdv))
  names(par) <- rep(c("b_fix", "theta_rr_B", "theta_diag_B"), each = p)
  fn <- env$.aghq_poisson_unique_objective(dat, par, env$.aghq_grid(1L, 15L))
  report("shipped rank-one objective vs 1-D reference", fmt(-fn(par) - sum(ref1)))
} else {
  report("shipped rank-one objective", "skipped (repo root not found)")
}

cat("\n== 5. Rotation and sign of the loadings ==\n")
th <- 0.7
Q <- matrix(c(cos(th), sin(th), -sin(th), cos(th)), 2L)
for (k in c(5L, 9L, 15L)) {
  b0 <- nested(Y, beta, Lam, sdv, k, k)$loglik
  report(sprintf("k = %2d: rotated minus unrotated, sign-flipped minus unrotated", k),
         paste(fmt(nested(Y, beta, Lam %*% Q, sdv, k, k)$loglik - b0),
               fmt(nested(Y, beta, Lam %*% diag(c(1, -1)), sdv, k, k)$loglik - b0)))
}

cat("\n== 6. Fisher-identity gradient vs central differences of the rule ==\n")
theta <- c(beta, as.vector(Lam), sdv)
f <- function(th, k) nested(Y, th[1:p], matrix(th[p + seq_len(2L * p)], p),
                            th[3L * p + seq_len(p)], k, k)$loglik
for (k in c(5L, 9L, 15L)) {
  g <- nested(Y, beta, Lam, sdv, k, k, grad = TRUE)$grad
  ga <- c(g$beta, as.vector(g$Lam), g$sd)
  gn <- vapply(seq_along(theta), function(j) {
    e <- replace(numeric(length(theta)), j, 1e-5)
    (f(theta + e, k) - f(theta - e, k)) / 2e-5
  }, numeric(1L))
  report(sprintf("k = %2d: max |identity - numeric|, max |numeric|", k),
         paste(fmt(max(abs(ga - gn))), fmt(max(abs(gn)))))
}

cat("\n== 7. Cost of one evaluation, 200 sites x 5 traits ==\n")
Yb <- sim(200L, Lam, sdv)
for (k in c(5L, 9L, 15L)) {
  t0 <- system.time(b <- nested(Yb, beta, Lam, sdv, k, k))[["elapsed"]]
  t1 <- system.time(nested(Yb, beta, Lam, sdv, k, k, grad = TRUE))[["elapsed"]]
  report(sprintf("k = %2d: seconds (value), seconds (value + gradient), Newton its", k),
         sprintf("%.2f %.2f %d", t0, t1, b$newton))
}
t0 <- system.time(nested(Yb, beta, Lam[, 1L, drop = FALSE], sdv, 15L, 15L))[["elapsed"]]
report("rank-one rule, k = 15: seconds (value)", sprintf("%.2f", t0))
cat("\n"); print(sessionInfo()$R.version$version.string)
