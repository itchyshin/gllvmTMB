# Run from the package root with the confirmation CSV as the sole argument.
path <- commandArgs(trailingOnly = TRUE)
stopifnot(length(path) == 1L)
x <- read.csv(path)
scenarios <- c("no_extra", "separable", "weak_separation")
stopifnot(setequal(unique(x$scenario), scenarios))
for (scenario in scenarios) {
  cell <- x[x$scenario == scenario, ]
  stopifnot(identical(sort(cell$replicate), 7:156), !anyNA(cell$ok))
  usable <- cell[cell$ok, ]
  cat(sprintf("\n%s: %d/%d usable\n", scenario, nrow(usable), nrow(cell)))
  stopifnot(nrow(usable) > 1L)
  if (scenario != "weak_separation") stopifnot(mean(cell$ok) >= 0.95)
  for (quantity in c("p0", "p1", "pi", "mean")) {
    error <- usable[[paste0("estimate_", quantity)]] -
      usable[[paste0("true_", quantity)]]
    stopifnot(all(is.finite(error)))
    error_mean <- mean(error)
    error_sd <- sd(error)
    half <- qt(0.975, df = length(error) - 1) * error_sd / sqrt(length(error))
    cat(sprintf("  %-4s bias % .4f  95%% MC interval [% .4f, % .4f]  SD %.4f\n",
                quantity, error_mean, error_mean - half, error_mean + half, error_sd))
    if (scenario != "weak_separation") stopifnot(abs(error_mean) + half <= 0.05)
  }
}
cat("\nZITAB_RECOVERY_GATE_PASS\n")
