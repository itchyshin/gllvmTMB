## Joins the per-fit files into results.csv and estimates.csv. Args: input folder, output folder.
a <- commandArgs(TRUE)
for (kind in c("row", "est")) {
  files <- list.files(a[1L], paste0("[.]", kind, "[.]csv$"), full.names = TRUE)
  x <- do.call(rbind, lapply(files, read.csv))
  if (kind == "est") x[-1L] <- signif(x[-1L], 7)
  write.csv(x, file.path(a[2L], c(row = "results.csv", est = "estimates.csv")[[kind]]), row.names = FALSE)
}
