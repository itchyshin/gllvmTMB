# Whole gllvmTMB REML fit, shipped search vs the same fit with the curvature given to nlminb().
# The package helper is replaced in this R session only; the package is not changed.
src <- readLines("r_timing.R"); i <- grep("^med <- ", src)
p0 <- commandArgs(TRUE)[1]; commandArgs <- function(...) c("x", p0, "3"); eval(parse(text = src[1:(i-1)]))
old <- gllvmTMB:::.gllvmTMB_run_nlminb; nh <- 0
new <- function(args) { r <- length(args$start) - 1L; io <- c(2:(r+1),1L); oi <- c(r+1L,1:r)
  args$hessian <- function(v) { nh <<- nh + 1; curv(v[io], z, "aihalf")[oi, oi] }; old(args) }
p <- as.integer(p0); z <- make(p, 1); invisible(fit(z, TRUE))
for (s in 1:3) { z <- make(p, s); res <- list()
  for (w in c("shipped","curvature")) { assignInNamespace(".gllvmTMB_run_nlminb", if (w == "shipped") old else new, "gllvmTMB")
    t <- numeric(2); nh <- 0; for (k in 1:2) t[k] <- system.time(f <- fit(z, TRUE))[["elapsed"]]
    res[[w]] <- c(min(t), f$opt$objective)
    cat(p, s, w, sprintf("%.2f s obj %.7f conv %d hess %d restarts %s\n", min(t), f$opt$objective, f$opt$convergence, nh/2, NROW(f$restart_history))) } }
