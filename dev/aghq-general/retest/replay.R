## The case that led to the change: s6-r027 of the retry study, refitted. Usage: replay.R <old fit.rds> <new fit.rds> <folder>
a <- commandArgs(TRUE); o <- readRDS(a[1L]); n <- readRDS(a[2L]); d <- n$data; Y <- matrix(0, d$n_sites, d$n_traits)
Y[cbind(d$site_id + 1, d$trait_id + 1)] <- d$y; stopifnot(identical(as.numeric(o$data$y), as.numeric(d$y)))
write.table(Y, file.path(a[3L], "s6-r001.y.csv"), sep = ",", row.names = FALSE, col.names = FALSE)
writeLines(sprintf("%.17g", unname(n$par)), file.path(a[3L], "s6-r001.new.par.txt"))
write.csv(data.frame(engine = c("old", "new"), value9 = c(o$value9, n$value9), value15 = c(o$value15, n$value15), converged = c(o$converged, n$converged),
  agree = c(o$agree, n$agree), spread = c(o$spread, n$spread), seconds = c(o$seconds, n$seconds)), file.path(a[3L], "replay.csv"), row.names = FALSE)
