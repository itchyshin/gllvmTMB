## Report-only summaries for the three-factor run, written before its results were
## read. The verdict comes from summarise.R alone. Usage: rank3-extra.R <folder>
## First rebuilds the errors from the saved loadings with separate code.
here <- dirname(sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE)[1L]))
D <- file.path(here, commandArgs(TRUE)[1L]); source(file.path(here, "cells-rank3.R")); options(width = 200, digits = 3)
a <- read.csv(file.path(D, "sparse.csv")); worst <- 0
for (f in list.files(file.path(D, "rows"), full.names = TRUE)) for (z in readRDS(f)) if (!is.null(z$L)) {
  r <- z[[1L]]; t <- truth(r$cell); S <- t$L %*% t(t$L); diag(S) <- diag(S) + t$sd^2; H <- z$L %*% t(z$L); diag(H) <- diag(H) + z$u
  R <- H / sqrt(outer(diag(H), diag(H))) - S / sqrt(outer(diag(S), diag(S)))
  s <- a[a$cell == r$cell & a$rep == r$rep & a$engine == r$engine, ]; stopifnot(nrow(s) == 1L)
  worst <- max(worst, abs(s$var_bias - (mean(diag(H) / diag(S)) - 1)), abs(s$cor_rmse - sqrt(mean(R[upper.tri(R)]^2))), abs(s$sigma_rmse - sqrt(mean((H - S)^2))))
}
cat("largest gap from the stored rows", worst, "\n")
l <- a[a$engine == "laplace", ]; g <- a[a$engine == "aghq", ]; g <- g[match(paste(l$cell, l$rep), paste(g$cell, g$rep)), ]
print(do.call(rbind, lapply(split(seq_len(nrow(l)), l$cell), function(i) { d <- g$sigma_rmse[i] - l$sigma_rmse[i]; ok <- !is.na(d)
  data.frame(cell = l$cell[i][1L], pairs = sum(ok), lap_cov = mean(l$sigma_rmse[i][ok]), aghq_cov = mean(g$sigma_rmse[i][ok]), diff = mean(d[ok]), se = sd(d[ok]) / sqrt(sum(ok)),
    lap_shared = mean(l$shared_bias[i][ok]), aghq_shared = mean(g$shared_bias[i][ok]), lap_unique = mean(l$unique_bias[i][ok]), aghq_unique = mean(g$unique_bias[i][ok]),
    lap_zero = mean(l$boundary[i][ok] > 0), aghq_zero = mean(g$boundary[i][ok] > 0), max_node = max(abs(g$node_change[i]), na.rm = TRUE),
    aghq_minutes = median(g$cpu[i]) / 60, lap_seconds = median(l$cpu[i])) })), row.names = FALSE)
