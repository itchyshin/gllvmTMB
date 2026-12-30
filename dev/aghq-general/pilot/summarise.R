## Pilot summary, written before the full results were read. REPORT ONLY.
## Attempts are the denominator for failures. Bias and error use datasets where
## BOTH engines returned a fit (paired), whether or not they converged; the
## converged-only version is printed beside it so selection is visible.
here <- dirname(sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE)[1L]))
options(width = 200, digits = 3)
a <- read.csv(file.path(here, "pilot.csv"))
key <- paste(a$cell, a$rep)
paired <- names(which(tapply(a$status == "ok", key, all) & table(key) == 2L))
converged <- names(which(tapply(a$status == "ok" & a$converged %in% TRUE, key, all) & table(key) == 2L))
cat("Attempts\n")
print(do.call(rbind, lapply(split(a, list(a$cell, a$engine), drop = TRUE), function(x) data.frame(
  x[1L, c("cell", "family", "d", "p", "n", "engine")], attempts = nrow(x), errors = sum(x$status != "ok"),
  not_converged = sum(!(x$converged %in% TRUE) & x$status == "ok"), used_quadrature = sum(x$used %in% TRUE),
  any_zero_sd = mean(x$boundary > 0, na.rm = TRUE), better_start_found = sum(x$missed > 1e-4, na.rm = TRUE),
  start_checked = sum(!is.na(x$missed)), median_s = median(x$seconds), max_s = max(x$seconds)))), row.names = FALSE)
se <- function(v) sd(v) / sqrt(length(v))
for (set in c("paired", "converged")) {
  b <- a[key %in% get(set), ]; b <- b[order(b$cell, b$rep, b$engine), ]
  L <- b[b$engine == "laplace", ]; N <- b[b$engine == "nested", ]
  stopifnot(identical(L$cell, N$cell), identical(L$rep, N$rep))
  cat("\nPaired comparison,", set, "(mean, Monte Carlo SE of the paired difference in brackets)\n")
  for (m in c("var_bias", "shared_bias", "unique_bias", "cor_rmse", "sigma_rmse"))
    for (c in unique(L$cell)) { i <- L$cell == c; D <- N[[m]][i] - L[[m]][i]
      cat(sprintf("%-12s cell %d  n %3d  laplace %7.4f  nested %7.4f  difference %8.4f (%.4f)\n",
                  m, c, sum(i), mean(L[[m]][i]), mean(N[[m]][i]), mean(D), se(D))) }
}
