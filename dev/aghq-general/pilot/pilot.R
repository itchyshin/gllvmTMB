## Recovery pilot. REPORT ONLY: no pass mark, too few replicates for a claim.
## Compute: Totoro, 28 single-thread workers. Usage: pilot.R <reps> <cores> [<first replicate> <folder> <cells, comma separated>]
## Laplace and nested AGHQ see the same datasets. Every attempt keeps its row.
stopifnot(Sys.getenv("OMP_NUM_THREADS") == "1", Sys.getenv("OPENBLAS_NUM_THREADS") == "1")
here <- dirname(sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE)[1L]))
suppressMessages(library(gllvmTMB))
arg <- commandArgs(TRUE); reps <- as.integer(arg[1L]); cores <- as.integer(arg[2L])
first <- if (length(arg) > 2L) as.integer(arg[3L]) else 1L
if (length(arg) > 3L) { here <- file.path(here, arg[4L]); dir.create(here, showWarnings = FALSE) }
cells <- data.frame(family = c("poisson", "poisson", "binomial", "binomial", "poisson"),
                    d = c(1L, 2L, 1L, 2L, 2L), p = c(5L, 8L, 5L, 8L, 8L), n = c(100L, 100L, 100L, 100L, 300L))
dir.create(file.path(here, "rows"), showWarnings = FALSE)
truth <- function(cell) {                          # fixed across replicates
  set.seed(4000L + cell); x <- cells[cell, ]
  L <- matrix(runif(x$p * x$d, 0.35, 0.8), x$p, x$d)
  if (x$d == 2L) { L[, 2L] <- L[, 2L] * rep_len(c(1, -1), x$p); L[1L, 2L] <- 0 }
  list(beta = if (x$family == "poisson") runif(x$p, 0.3, 1.5) else runif(x$p, -0.8, 0.8),
       L = L, sd = runif(x$p, 0.3, 0.6))
}
one <- function(cell, rep) {
  x <- cells[cell, ]; t <- truth(cell); set.seed(100000L * cell + rep)
  eta <- rep(t$beta, each = x$n) + as.vector(tcrossprod(matrix(rnorm(x$n * x$d), x$n), t$L)) +
    rnorm(x$n * x$p) * rep(t$sd, each = x$n)
  dat <- data.frame(trait = factor(rep(sprintf("t%02d", seq_len(x$p)), each = x$n)),
                    site = factor(rep(seq_len(x$n), x$p)), size = 10)
  dat$y <- if (x$family == "poisson") rpois(length(eta), exp(eta)) else rbinom(length(eta), 10, plogis(eta))
  d <- x$d
  f <- if (x$family == "poisson") y ~ 0 + trait + latent(0 + trait | site, d = d) else
    cbind(y, size - y) ~ 0 + trait + latent(0 + trait | site, d = d)
  S <- tcrossprod(t$L) + diag(t$sd^2)
  row <- function(engine, control) {
    t0 <- proc.time()[[3L]]
    fit <- tryCatch(suppressWarnings(suppressMessages(gllvmTMB(f, dat, unit = "site",
      family = if (x$family == "poisson") poisson() else binomial(), control = control))), error = identity)
    r <- data.frame(cell = cell, family = x$family, d = x$d, p = x$p, n = x$n, rep = rep, engine = engine,
                    seconds = proc.time()[[3L]] - t0, status = "error", converged = NA, used = NA, boundary = NA,
                    loglik = NA, grad = NA, multimodal = NA, missed = NA, alt1 = NA, alt2 = NA, alt3 = NA,
                    var_bias = NA, shared_bias = NA, unique_bias = NA, cor_rmse = NA, sigma_rmse = NA, max_loading = NA)
    if (inherits(fit, "error")) { r$status <- substr(conditionMessage(fit), 1, 80); return(r) }
    th <- fit$opt$par; L <- fit$report$Lambda_B; u <- exp(2 * th[names(th) == "theta_diag_B"]); H <- tcrossprod(L) + diag(u)
    r$status <- "ok"; r$used <- isTRUE(fit$aghq$used)
    r$converged <- if (r$used) isTRUE(fit$aghq$converged) else fit$opt$convergence == 0L
    r$boundary <- sum(u < 1e-4); r$loglik <- as.numeric(logLik(fit))
    r$var_bias <- mean(diag(H) / diag(S)) - 1
    r$shared_bias <- mean(rowSums(L^2) - rowSums(t$L^2)); r$unique_bias <- mean(u - t$sd^2)
    r$cor_rmse <- sqrt(mean((cov2cor(H) - cov2cor(S))[lower.tri(S)]^2)); r$sigma_rmse <- sqrt(mean((H - S)^2))
    r$max_loading <- max(abs(L))
    if (isTRUE(fit$aghq$nested_general)) {
      r$grad <- fit$aghq$grad_max; r$multimodal <- isFALSE(fit$aghq$starts_agree)
      ## Outside starts the fit never saw: does any find a better optimum?
      K <- gllvmTMB:::.aghq_nested_kernel_for(fit$tmb_data$family_id_vec, fit$tmb_data$link_id_vec)
      P <- gllvmTMB:::.aghq_nested_problem(fit$tmb_data, names(th), d, 9L, K)
      base <- th; base[P$diagonal] <- exp(base[P$diagonal])
      v <- vapply(1:3, function(i) { s <- base
        s[P$loading] <- rnorm(length(P$loading), 0, 0.6); s[P$diagonal] <- runif(length(P$diagonal), 0.1, 0.8)
        o <- gllvmTMB:::.aghq_nested_optimise(P, s, 1e-6); if (is.null(o)) NA_real_ else o$value }, 1)
      ## Positive: the restart ended worse than the fit; negative: better; NA: it failed.
      r[c("alt1", "alt2", "alt3")] <- v - fit$opt$objective
      r$missed <- if (all(is.na(v))) NA_real_ else max(0, fit$opt$objective - min(v, na.rm = TRUE))
    }
    r
  }
  z <- rbind(row("laplace", gllvmTMBcontrol(aghq = FALSE, se = FALSE)),
             row("nested", gllvmTMBcontrol(aghq = 9L, aghq_ridge = Inf, se = FALSE)))
  saveRDS(z, file.path(here, "rows", sprintf("c%d-r%03d.rds", cell, rep))); z
}
jobs <- expand.grid(cell = seq_len(nrow(cells)), rep = first - 1L + seq_len(reps))
if (length(arg) > 4L) jobs <- jobs[jobs$cell %in% as.integer(strsplit(arg[5L], ",")[[1L]]), ]
invisible(parallel::mclapply(seq_len(nrow(jobs)), function(i) tryCatch(one(jobs$cell[i], jobs$rep[i]),
  error = function(e) cat("job", i, conditionMessage(e), "\n")), mc.cores = cores, mc.preschedule = FALSE))
A <- do.call(rbind, lapply(list.files(file.path(here, "rows"), full.names = TRUE), readRDS))
write.csv(A, file.path(here, "pilot.csv"), row.names = FALSE)
N <- A[A$engine == "nested" & A$used %in% TRUE, ]
write.csv(data.frame(cell = N$cell, rep = N$rep, spread = N$missed, multimodal = N$multimodal,
                     alt1 = N$alt1, alt2 = N$alt2, alt3 = N$alt3),
          file.path(here, "restarts.csv"), row.names = FALSE)
