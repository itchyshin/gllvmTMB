## Interval coverage for correlations by how many of the pair's two unique SDs are at zero, and by size.
## Usage: Rscript --vanilla dev/aghq-general/sparse/check/se-zeros.R   (reads main/se.csv; see SE-RESULTS.md for where it is)
here <- dirname(sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE)[1L]))
a <- read.csv(file.path(here, "../main/se.csv")); k <- paste(a$cell, a$rep); a$hit <- abs(a$est - a$true) <= qnorm(.975) * a$se
z <- split(a[a$what == "intercept", ], k[a$what == "intercept"])
r <- do.call(rbind, lapply(split(a[a$what == "correlation (z)", ], k[a$what == "correlation (z)"]), function(v) {
  t0 <- z[[paste(v$cell[1L], v$rep[1L])]]; t0 <- t0$trait_zero[order(t0$index)]; p <- length(t0)
  w <- which(lower.tri(diag(p)), arr.ind = TRUE)[v$index - 2L * p, , drop = FALSE]; v$n0 <- t0[w[, 1L]] + t0[w[, 2L]]
  stopifnot(identical(v$n0 > 0, v$trait_zero)); v }))
r$rank <- c(rep(1L, 8), 2L, 2L, rep(1L, 6))[r$cell]; r$size <- cut(abs(tanh(r$est)), c(-1, .5, .8, .99, 1), c("to 0.5", "to 0.8", "to 0.99", "beyond 0.99"))
show <- function(by) { s <- aggregate(r$hit, r[by], function(v) c(n = length(v), coverage = 100 * mean(v))); print(do.call(data.frame, s), digits = 3, row.names = FALSE) }
cat("by zero SDs in the pair\n"); show("n0"); cat("with rank\n"); show(c("n0", "rank")); cat("cells 1 and 5\n"); r0 <- r; r <- r[r$cell %in% c(1, 5), ]; show(c("n0", "cell")); r <- r0
cat("by estimated size\n"); show("size"); cat("by estimated size, no zero SD\n"); r <- r[r$n0 == 0, ]; show("size")
