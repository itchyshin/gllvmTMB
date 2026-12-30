## Three-factor settings, numbered 17 to 19 after cells.R; see DESIGN-RANK3.md.
b <- "binomial"; q <- "poisson"
cells <- data.frame(family = c(b, q, b), level = c(2, .3, 20), scale = c(1.8, 1.8, 1), d = 3L, p = 8L, n = 200L, nodes = 9L)
truth <- function(cell) {
  x <- cells[cell, ]; set.seed(7016L + cell)
  L <- matrix(runif(x$p * 3L, 0.35, 0.8), x$p) * cbind(1, rep_len(c(1, -1), x$p), rep_len(c(1, 1, -1, -1), x$p))
  L[upper.tri(L)] <- 0
  list(beta = if (x$family == q) log(x$level) + runif(x$p, -0.3, 0.3) else runif(x$p, -0.8, 0.8),
       L = L * x$scale, sd = runif(x$p, 0.3, 0.6) * x$scale)
}
draw <- function(cell, rep) {
  x <- cells[cell, ]; t <- truth(cell); set.seed(200000L * (cell + 16L) + rep); m <- x$n * x$p
  eta <- rep(t$beta, each = x$n) + as.vector(tcrossprod(matrix(rnorm(x$n * 3L), x$n), t$L)) + rnorm(m) * rep(t$sd, each = x$n)
  dat <- data.frame(trait = factor(rep(sprintf("t%02d", seq_len(x$p)), each = x$n)), site = factor(rep(seq_len(x$n), x$p)))
  dat$size <- if (x$family == b) x$level else 1
  dat$y <- if (x$family == q) rpois(m, exp(eta)) else rbinom(m, x$level, plogis(eta))
  dat
}
