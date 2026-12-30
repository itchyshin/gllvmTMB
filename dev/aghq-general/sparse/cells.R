## Cells, truths and data for the sparse-data comparison (DESIGN.md).
b <- "binomial"; q <- "poisson"
cells <- data.frame(
  family = c(b, b, b, b, q, q, q, q, b, q, b, q, b, q, b, q),
  level  = c(2, 2, 4, 4, .3, .3, 1, 1, 2, .3, 2, .3, 20, 10, 2, .3),   # trials, or typical count
  scale  = c(1, 1.8, 1, 1.8, 1, 1.8, 1, 1.8, 1.8, 1.8, 1.8, 1.8, 1, 1, 1.8, 1.8),
  d = c(rep(1L, 8), 2L, 2L, rep(1L, 6)), p = c(rep(6L, 8), 8L, 8L, rep(6L, 4), 3L, 3L),
  n = c(rep(200L, 10), 800L, 800L, rep(200L, 4)))
truth <- function(cell) {
  x <- cells[cell, ]
  ## Cells 11 and 12 reuse the truth of cells 2 and 6, so only n differs.
  set.seed(7000L + c(1:10, 2L, 6L, 13:16)[cell])
  L <- matrix(runif(x$p * x$d, 0.35, 0.8), x$p, x$d)
  if (x$d == 2L) { L[, 2L] <- L[, 2L] * rep_len(c(1, -1), x$p); L[1L, 2L] <- 0 }
  list(beta = if (x$family == q) log(x$level) + runif(x$p, -0.3, 0.3) else runif(x$p, -0.8, 0.8),
       L = L * x$scale, sd = runif(x$p, 0.3, 0.6) * x$scale)
}
## Nodes per dimension: more where the timing run put 9 nodes near the limit.
cells$nodes <- c(9L, 9L, 9L, 9L, 9L, 15L, 9L, 15L, 9L, 11L, 9L, 15L, 9L, 9L, 9L, 9L)
## One dataset. The seed depends only on cell and replicate.
draw <- function(cell, rep) {
  x <- cells[cell, ]; t <- truth(cell); set.seed(200000L * cell + rep); m <- x$n * x$p
  eta <- rep(t$beta, each = x$n) + as.vector(tcrossprod(matrix(rnorm(x$n * x$d), x$n), t$L)) + rnorm(m) * rep(t$sd, each = x$n)
  dat <- data.frame(trait = factor(rep(sprintf("t%02d", seq_len(x$p)), each = x$n)), site = factor(rep(seq_len(x$n), x$p)))
  dat$size <- if (x$family == b) x$level else 1
  dat$y <- if (x$family == q) rpois(m, exp(eta)) else rbinom(m, x$level, plogis(eta))
  dat
}
