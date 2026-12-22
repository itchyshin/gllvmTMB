## Applies the rule in DESIGN.md. Usage: summarise.R <output folder> <planned replicates>
here <- dirname(sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE)[1L]))
options(width = 230, digits = 3); arg <- commandArgs(TRUE); planned <- as.integer(arg[2L])
a <- read.csv(file.path(here, arg[1L], "sparse.csv"))
se <- function(v) if (length(v) > 1L) sd(v) / sqrt(length(v)) else NA_real_
better <- function(mine, other, se_bias, se_cor) c(
  variance = abs(other$mean) > .1 && abs(other$mean) - abs(mine$mean) >= .05 &&
    abs(other$median) - abs(mine$median) >= .05 && abs(other$mean - mine$mean) > 2 * se_bias,
  correlation = mine$cor <= .9 * other$cor && other$cor - mine$cor >= .01 && abs(mine$cor2 - other$cor2) > 2 * se_cor)
R <- do.call(rbind, lapply(split(a, a$cell), function(x) {
  L <- x[x$engine == "laplace", ]; N <- x[x$engine == "aghq", ]; L <- L[order(L$rep), ]; N <- N[order(N$rep), ]
  stopifnot(identical(L$rep, N$rep), !anyDuplicated(L$rep), nrow(L) <= planned)
  ok <- L$status == "ok" & N$status == "ok" & N$used %in% TRUE; l <- L[ok, ]; g <- N[ok, ]
  s <- function(v) list(mean = mean(v$var_bias), median = median(v$var_bias), cor = sqrt(mean(v$cor_rmse^2)), cor2 = mean(v$cor_rmse^2))
  sl <- s(l); sg <- s(g); sb <- se(g$var_bias - l$var_bias); sc <- se(g$cor_rmse^2 - l$cor_rmse^2)
  nodes <- if (sum(ok)) mean(!(abs(g$node_change) <= .01) | is.na(g$node_change)) else NA
  verdict <- if (sum(ok) < .95 * planned || sum(ok) < 2L) "not decided: failures" else if (nodes > .05) "9 nodes not enough" else {
    A <- better(sg, sl, sb, sc); P <- better(sl, sg, sb, sc)
    v <- c(if (any(A)) paste("AGHQ better:", paste(names(A)[A], collapse = " and ")), if (any(P)) paste("Laplace better:", paste(names(P)[P], collapse = " and ")))
    if (length(v)) paste(v, collapse = "; ") else "no material difference" }
  data.frame(x[1L, c("cell", "family", "level", "scale", "d", "p", "n")], planned = planned, both = sum(ok),
    fell_back = sum(N$status == "ok" & !(N$used %in% TRUE)), lap_bad = sum(!(L$converged %in% TRUE)), aghq_bad = sum(!(N$converged %in% TRUE)),
    lap_zero = mean(L$boundary > 0, na.rm = TRUE), aghq_zero = mean(N$boundary > 0, na.rm = TRUE),
    lap_run = sum(L$max_loading > 10, na.rm = TRUE), aghq_run = sum(N$max_loading > 10, na.rm = TRUE),
    lap_mean = sl$mean, aghq_mean = sg$mean, mc_se = sb, lap_med = sl$median, aghq_med = sg$median,
    lap_cor = sl$cor, aghq_cor = sg$cor, node_fail = nodes, cpu_ratio = median(g$cpu) / median(l$cpu), verdict = verdict)
}))
print(R[, 1:16], row.names = FALSE); print(R[, c(1, 17:26)], row.names = FALSE)
write.csv(R, file.path(here, arg[1L], "summary.csv"), row.names = FALSE)
