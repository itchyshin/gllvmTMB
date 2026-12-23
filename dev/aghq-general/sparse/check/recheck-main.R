# Independent recheck: rebuilds every error from the saved loadings and unique variances.
D <- path.expand("~/aghq-general-smoke/pkg2/dev/aghq-general/sparse"); source(file.path(D, "cells.R"))
csv <- read.csv(file.path(D, "main/sparse.csv")); worst <- 0; out <- NULL
for (cl in 1:16) {
  t <- truth(cl); S <- t$L %*% t(t$L); diag(S) <- diag(S) + t$sd^2; RS <- S / sqrt(outer(diag(S), diag(S)))
  M <- t(vapply(1:150, function(r) { z <- readRDS(sprintf("%s/main/rows/c%02d-r%03d.rds", D, cl, r))
    unlist(lapply(z, function(e) { H <- e$L %*% t(e$L); diag(H) <- diag(H) + e$u; R <- H / sqrt(outer(diag(H), diag(H)))
      c(mean(diag(H) / diag(S)) - 1, sqrt(mean((R - RS)[upper.tri(S)]^2))) })) }, numeric(4)))
  for (k in 1:2) { x <- csv[csv$cell == cl & csv$engine == c("laplace", "aghq")[k], ]; x <- x[order(x$rep), ]
    worst <- max(worst, abs(x$var_bias - M[, 2*k-1]), abs(x$cor_rmse - M[, 2*k])) }
  qq <- function(v) quantile(v, c(.05, .95))
  out <- rbind(out, data.frame(cell = cl, L_bias = mean(M[,1]), A_bias = mean(M[,3]), L_rmse = sqrt(mean(M[,1]^2)), A_rmse = sqrt(mean(M[,3]^2)),
    L_cor = sqrt(mean(M[,2]^2)), A_cor = sqrt(mean(M[,4]^2)), L_wins = mean(abs(M[,1]) < abs(M[,3])), A_hi = qq(M[,3])[2], A_max = max(M[,3]), L_max = max(M[,1]), empty = mean(vapply(1:20, function(r) mean(tapply(draw(cl, r)$y, draw(cl, r)$trait, max)==0), 0))))
}
cat("largest gap from the stored rows:", worst, "\n"); options(width = 200, digits = 3); print(out, row.names = FALSE)
b <- aggregate(cbind(shared_bias, unique_bias, sigma_rmse) ~ engine + cell, csv, mean); print(reshape(b, idvar = "cell", timevar = "engine", direction = "wide"), row.names = FALSE)
l <- csv[csv$engine=="laplace",]; g <- csv[csv$engine=="aghq",]; print(aggregate(cbind(l$cpu, g$cpu), list(cell=l$cell), median))
