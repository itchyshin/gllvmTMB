## Hard starts for every dataset fitted by run.sh. Usage: hard.R <folder> <cores>   Totoro only.
stopifnot(Sys.getenv("OMP_NUM_THREADS") == "1", Sys.getenv("OPENBLAS_NUM_THREADS") == "1")
suppressMessages(library(gllvmTMB)); ns <- asNamespace("gllvmTMB"); a <- commandArgs(TRUE)
one <- function(f) {
  fit <- readRDS(f); par <- fit$par; id <- sub("-fit-current.rds", "", basename(f), fixed = TRUE)
  P <- ns$.aghq_nested_problem(fit$data, names(par), 2L, 9L, ns$.aghq_nested_kernel_for(fit$data$family_id_vec, fit$data$link_id_vec)); u <- P$diagonal
  set.seed(700000L + 1000L * as.integer(substr(id, 2, 2)) + as.integer(substr(id, 5, 7)))
  do.call(rbind, lapply(rep(c(2e-4, 1e-3, 5e-3), 2L), function(v) {
    s <- par; s[P$loading] <- rnorm(length(P$loading), 0, 0.6); s[u] <- runif(length(u), 0.1, 0.8); s[sample(u, 1L)] <- v
    o <- ns$.aghq_nested_optimise(P, s, 1e-6)
    if (is.null(o)) return(data.frame(id = id, from = v, smallest = NA, plain = NA, lifted = NA))
    l <- o$par; l[u] <- pmax(l[u], 0.15); b <- ns$.aghq_nested_optimise(P, l, 1e-6)
    data.frame(id = id, from = v, smallest = min(o$par[u]), plain = o$value - fit$value9, lifted = if (is.null(b)) NA else b$value - fit$value9)
  }))
}
files <- list.files(a[1L], "-fit-current.rds$", full.names = TRUE)
z <- parallel::mclapply(files, function(f) tryCatch(one(f), error = function(e) { cat("FAILED", f, conditionMessage(e), "\n"); NULL }),
                        mc.cores = as.integer(a[2L]), mc.preschedule = FALSE)
write.csv(do.call(rbind, z), file.path(a[1L], "hard.csv"), row.names = FALSE); cat("datasets", length(files), "HARD DONE\n")
