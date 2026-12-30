## PROTOTYPE, not part of the package. Do observed-information standard errors
## work for nested AGHQ fits? Takes the saved sparse-data estimates, rebuilds
## each dataset from its seed, and compares standard errors with the spread of
## the estimates and with 95% interval coverage of the truth.
## Usage: se-prototype.R <folder> <cores> <cells, comma separated>
stopifnot(Sys.getenv("OMP_NUM_THREADS") == "1", Sys.getenv("OPENBLAS_NUM_THREADS") == "1")
here <- dirname(sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE)[1L]))
suppressMessages(library(gllvmTMB)); source(file.path(here, "cells.R"))
arg <- commandArgs(TRUE); folder <- file.path(here, arg[1L]); cores <- as.integer(arg[2L]); stopifnot(cores <= 28L)
use <- as.integer(strsplit(arg[3L], ",")[[1L]])
one <- function(file) {
  cell <- as.integer(substr(basename(file), 2, 3)); rep <- as.integer(substr(basename(file), 6, 8))
  z <- readRDS(file)[[2L]]; if (!identical(z[[1L]]$status, "ok") || !isTRUE(z[[1L]]$used)) return(NULL)
  x <- cells[cell, ]; t <- truth(cell); dat <- draw(cell, rep); p <- x$p; d <- x$d; n <- x$n
  low <- lower.tri(matrix(0, p, d)); slot <- rbind(cbind(seq_len(d), seq_len(d)), which(low, arr.ind = TRUE))
  X <- outer(as.integer(dat$trait), seq_len(p), `==`) + 0
  tmb <- list(n_sites = n, n_traits = p, site_id = as.integer(dat$site) - 1L, trait_id = as.integer(dat$trait) - 1L,
              y = dat$y, n_trials = dat$size, offset_vec = numeric(n * p), X_fix = X)
  th <- c(z$beta, z$L[slot], sqrt(z$u)); nm <- rep(c("b_fix", "theta_rr_B", "theta_diag_B"), c(p, nrow(slot), p))
  P <- gllvmTMB:::.aghq_nested_problem(tmb, nm, d, x$nodes, gllvmTMB:::.aghq_nested_kernel_for(if (x$family == q) 2L else 1L, 0L))
  same <- abs(-P$evaluate(th)$value - z[[1L]]$loglik)      # the rebuilt data must be the fitted data
  zero <- P$diagonal[z$u < 1e-4]; free <- setdiff(seq_along(th), zero); h <- 1e-3
  H <- vapply(free, function(i) { a <- c <- th; a[i] <- a[i] + h; c[i] <- c[i] - h
    ((P$evaluate(a, TRUE)$gradient - P$evaluate(c, TRUE)$gradient) / (2 * h))[free] }, numeric(length(free)))
  H <- (H + t(H)) / 2; ev <- eigen(H, symmetric = TRUE, only.values = TRUE)$values
  ## Quantities on the scale used for intervals: intercepts, log total variance, Fisher z.
  pairs <- which(lower.tri(diag(p)), arr.ind = TRUE)
  g <- function(th) { L <- matrix(0, p, d); L[slot] <- th[P$loading]; S <- tcrossprod(L) + diag(th[P$diagonal]^2)
    c(th[P$fixed], log(diag(S)), atanh(pmin(pmax(cov2cor(S)[pairs], -1 + 1e-12), 1 - 1e-12))) }
  S0 <- tcrossprod(t$L) + diag(t$sd^2); true <- c(t$beta, log(diag(S0)), atanh(cov2cor(S0)[pairs]))
  J <- vapply(free, function(i) { a <- c <- th; a[i] <- a[i] + 1e-5; c[i] <- c[i] - 1e-5; (g(a) - g(c)) / 2e-5 }, numeric(length(true)))
  se <- if (min(ev) > 1e-6 * max(ev)) sqrt(pmax(rowSums((J %*% solve(H)) * J), 0)) else rep(NA_real_, length(true))
  data.frame(cell = cell, rep = rep, converged = z[[1L]]$converged, zero = length(zero), same = same,
    what = rep(c("intercept", "log variance", "correlation (z)"), c(p, p, nrow(pairs))), index = seq_along(true),
    trait_zero = c(rep(z$u < 1e-4, 2L), (z$u[pairs[, 1L]] < 1e-4) | (z$u[pairs[, 2L]] < 1e-4)), est = g(th), se = se, true = true)
}
files <- list.files(file.path(folder, "rows"), full.names = TRUE)
files <- files[as.integer(substr(basename(files), 2, 3)) %in% use]
A <- do.call(rbind, parallel::mclapply(files, function(f) tryCatch(one(f), error = function(e) { cat(basename(f), conditionMessage(e), "\n"); NULL }),
                                       mc.cores = cores, mc.preschedule = FALSE))
stopifnot(max(A$same) < 1e-4)
write.csv(A, file.path(folder, "se.csv"), row.names = FALSE); options(width = 180, digits = 3)
A$cover <- abs(A$est - A$true) <= qnorm(.975) * A$se
S <- do.call(rbind, lapply(split(A, list(A$cell, A$what), drop = TRUE), function(v) {
  sp <- tapply(v$est, v$index, sd, na.rm = TRUE); ms <- tapply(v$se, v$index, median, na.rm = TRUE)
  byrep <- tapply(v$cover, v$rep, mean, na.rm = TRUE)
  data.frame(v[1L, c("cell", "what")], fits = length(unique(v$rep)), no_se = mean(is.na(v$se)), se_over_spread = median(ms / sp),
    coverage = mean(v$cover, na.rm = TRUE), mc_se = sd(byrep, na.rm = TRUE) / sqrt(sum(!is.na(byrep))),
    cover_zero = mean(v$cover[v$trait_zero], na.rm = TRUE), cover_free = mean(v$cover[!v$trait_zero], na.rm = TRUE)) }))
print(S, row.names = FALSE); write.csv(S, file.path(folder, "se-summary.csv"), row.names = FALSE)
