## Applies the rule in DESIGN.md. Usage: summarise.R <output folder>
here <- dirname(sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE)[1L]))
options(width = 220, digits = 3)
a <- read.csv(file.path(here, commandArgs(TRUE)[1L], "sparse.csv")); se <- function(v) sd(v) / sqrt(length(v))
R <- do.call(rbind, lapply(split(a, a$cell), function(x) {
  L <- x[x$engine == "laplace", ]; N <- x[x$engine == "aghq", ]; L <- L[order(L$rep), ]; N <- N[order(N$rep), ]
  stopifnot(identical(L$rep, N$rep)); ok <- L$status == "ok" & N$status == "ok" & N$used %in% TRUE; l <- L[ok, ]; g <- N[ok, ]
  vb <- c(mean(l$var_bias), mean(g$var_bias)); md <- c(median(l$var_bias), median(g$var_bias))
  D <- g$var_bias - l$var_bias; rl <- sqrt(mean(l$cor_rmse^2)); rg <- sqrt(mean(g$cor_rmse^2)); D2 <- g$cor_rmse^2 - l$cor_rmse^2
  bias_better <- abs(vb[1]) > .1 && abs(vb[1]) - abs(vb[2]) >= .05 && abs(md[1]) - abs(md[2]) >= .05 && abs(mean(D)) > 2 * se(D)
  cor_better <- rg <= .9 * rl && abs(mean(D2)) > 2 * se(D2)
  nodes <- mean(!(abs(g$node_change) <= .01))
  data.frame(x[1L, c("cell", "family", "level", "scale", "d", "n")], attempts = nrow(L), paired = sum(ok),
    lap_bad = sum(!(L$converged %in% TRUE)), aghq_bad = sum(!(N$converged %in% TRUE)),
    lap_zero = mean(L$boundary > 0, na.rm = TRUE), aghq_zero = mean(N$boundary > 0, na.rm = TRUE),
    lap_run = sum(L$max_loading > 10, na.rm = TRUE), aghq_run = sum(N$max_loading > 10, na.rm = TRUE),
    lap_mean = vb[1], aghq_mean = vb[2], mc_se = se(D), lap_med = md[1], aghq_med = md[2], lap_cor = rl, aghq_cor = rg,
    node_fail = nodes, cpu_ratio = median(g$cpu) / median(l$cpu),
    verdict = if (nodes > .05) "9 nodes not enough" else if (bias_better || cor_better)
      paste("AGHQ better:", paste(c("variance", "correlation")[c(bias_better, cor_better)], collapse = " and ")) else "no material difference")
}))
print(R, row.names = FALSE); write.csv(R, file.path(here, commandArgs(TRUE)[1L], "summary.csv"), row.names = FALSE)
