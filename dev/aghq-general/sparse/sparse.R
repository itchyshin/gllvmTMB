## Sparse-data comparison; see DESIGN.md. Totoro, at most 28 single-thread workers.
## Usage: sparse.R <reps> <cores> <output folder> [<cells file>]
stopifnot(Sys.getenv("OMP_NUM_THREADS") == "1", Sys.getenv("OPENBLAS_NUM_THREADS") == "1")
here <- dirname(sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE)[1L]))
suppressMessages(library(gllvmTMB))
a <- commandArgs(TRUE); reps <- as.integer(a[1L]); cores <- as.integer(a[2L]); stopifnot(cores <= 28L)
out <- file.path(here, a[3L]); dir.create(file.path(out, "rows"), recursive = TRUE, showWarnings = FALSE)
source(file.path(here, if (is.na(a[4L])) "cells.R" else a[4L]))
one <- function(cell, rep) {
  x <- cells[cell, ]; t <- truth(cell); dat <- draw(cell, rep)
  d <- x$d; fam <- if (x$family == q) poisson() else binomial()
  f <- if (x$family == q) y ~ 0 + trait + latent(0 + trait | site, d = d) else cbind(y, size - y) ~ 0 + trait + latent(0 + trait | site, d = d)
  S <- tcrossprod(t$L) + diag(t$sd^2)
  row <- function(engine, control) {
    t0 <- proc.time()
    fit <- tryCatch(suppressWarnings(suppressMessages(gllvmTMB(f, dat, unit = "site", family = fam, control = control))), error = identity)
    r <- data.frame(cell = cell, rep = rep, engine = engine, cpu = sum((proc.time() - t0)[1:2]), status = "error",
      used = NA, converged = NA, boundary = NA, max_loading = NA, loglik = NA, node_change = NA, var_bias = NA,
      shared_bias = NA, unique_bias = NA, cor_rmse = NA, sigma_rmse = NA, reason = "")
    if (inherits(fit, "error")) { r$reason <- substr(conditionMessage(fit), 1, 120); return(list(r)) }
    th <- fit$opt$par; L <- fit$report$Lambda_B; u <- exp(2 * th[names(th) == "theta_diag_B"]); H <- tcrossprod(L) + diag(u)
    r$status <- "ok"; r$used <- isTRUE(fit$aghq$used); r$reason <- substr(paste0(fit$aghq$reason, ""), 1, 120)[1L]
    r$converged <- if (r$used) isTRUE(fit$aghq$converged) else fit$opt$convergence == 0L
    r$boundary <- sum(u < 1e-4); r$max_loading <- max(abs(L)); r$loglik <- as.numeric(logLik(fit))
    r$var_bias <- mean(diag(H) / diag(S)) - 1
    r$shared_bias <- mean(rowSums(L^2) - rowSums(t$L^2)); r$unique_bias <- mean(u - t$sd^2)
    r$cor_rmse <- sqrt(mean((cov2cor(H) - cov2cor(S))[lower.tri(S)]^2)); r$sigma_rmse <- sqrt(mean((H - S)^2))
    if (r$used) r$node_change <- tryCatch({
      K <- gllvmTMB:::.aghq_nested_kernel_for(fit$tmb_data$family_id_vec, fit$tmb_data$link_id_vec)
      P <- gllvmTMB:::.aghq_nested_problem(fit$tmb_data, names(th), d, x$nodes + 6L, K)
      e <- th; e[P$diagonal] <- exp(e[P$diagonal]); -P$evaluate(e)$value - r$loglik }, error = function(e) NA_real_)
    list(r, L = L, u = unname(u), beta = unname(th[names(th) == "b_fix"]))
  }
  z <- list(row("laplace", gllvmTMBcontrol(aghq = FALSE, se = FALSE)),
            row("aghq", gllvmTMBcontrol(aghq = x$nodes, aghq_ridge = Inf, se = FALSE)))
  saveRDS(z, file.path(out, "rows", sprintf("c%02d-r%03d.rds", cell, rep)))
}
jobs <- expand.grid(cell = seq_len(nrow(cells)), rep = seq_len(reps))
jobs <- jobs[!file.exists(file.path(out, "rows", sprintf("c%02d-r%03d.rds", jobs$cell, jobs$rep))), ]
invisible(parallel::mclapply(seq_len(nrow(jobs)), function(i) tryCatch(one(jobs$cell[i], jobs$rep[i]),
  error = function(e) cat("job", i, conditionMessage(e), "\n")), mc.cores = cores, mc.preschedule = FALSE))
A <- do.call(rbind, lapply(list.files(file.path(out, "rows"), full.names = TRUE), function(f) do.call(rbind, lapply(readRDS(f), `[[`, 1L))))
write.csv(cbind(cells[A$cell, ], A), file.path(out, "sparse.csv"), row.names = FALSE)
cat("expected", 2L * nrow(cells) * reps, "rows, have", nrow(A), "\n")
