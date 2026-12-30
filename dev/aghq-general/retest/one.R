## One fit. Usage: one.R <setting 1-6> <replicate> <old|new> <folder>   The library path picks the engine.
stopifnot(Sys.getenv("OMP_NUM_THREADS") == "1", Sys.getenv("OPENBLAS_NUM_THREADS") == "1")
suppressMessages(library(gllvmTMB)); ns <- asNamespace("gllvmTMB")
a <- commandArgs(TRUE); setting <- as.integer(a[1L]); rep <- as.integer(a[2L]); out <- a[4L]
## The engine must be the one named.
stopifnot(exists(".aghq_nested_random_starts", envir = ns, inherits = FALSE) == (a[3L] == "new"))
binomial_data <- setting > 3L; true_sd <- c(0, 0.1, 0.5)[(setting - 1L) %% 3L + 1L]; p <- 8L; n <- 100L; d <- 2L
## Every dataset draws its own loadings, intercepts and responses.
set.seed(5200000L + 1000L * setting + rep)
L <- matrix(runif(p * d, 0.4, 0.9), p); L[, 2L] <- L[, 2L] * sample(rep_len(c(1, -1), p)); L[1L, 2L] <- 0
beta <- if (binomial_data) runif(p, -0.8, 0.8) else runif(p, -1.8, -1.2)
eta <- rep(beta, each = n) + as.vector(tcrossprod(matrix(rnorm(n * d), n), L)) + rnorm(n * p) * true_sd
dat <- data.frame(trait = factor(rep(sprintf("t%02d", seq_len(p)), each = n)), site = factor(rep(seq_len(n), p)), size = 2)
dat$y <- if (binomial_data) rbinom(n * p, 2, plogis(eta)) else rpois(n * p, exp(eta))
id <- sprintf("s%d-r%03d", setting, rep)
if (a[3L] == "new") write.table(matrix(dat$y, n), file.path(out, paste0(id, ".y.csv")), sep = ",", row.names = FALSE, col.names = FALSE)
f <- if (binomial_data) cbind(y, size - y) ~ 0 + trait + latent(0 + trait | site, d = 2) else y ~ 0 + trait + latent(0 + trait | site, d = 2)
t0 <- proc.time()[[3L]]
fit <- suppressWarnings(suppressMessages(gllvmTMB(f, dat, unit = "site", family = if (binomial_data) binomial() else poisson(),
  control = gllvmTMBcontrol(aghq = 9L, aghq_ridge = Inf, se = FALSE))))
secs <- proc.time()[[3L]] - t0; stopifnot(isTRUE(fit$aghq$used), identical(fit$aghq$route, "nested"))
par <- fit$opt$par; s <- names(par) == "theta_diag_B"; par[s] <- exp(par[s])
value <- function(k) ns$.aghq_nested_problem(fit$tmb_data, names(par), d, k, ns$.aghq_nested_kernel_for(fit$tmb_data$family_id_vec, fit$tmb_data$link_id_vec))$evaluate(par)$value
writeLines(sprintf("%.17g", unname(par)), file.path(out, sprintf("%s.%s.par.txt", id, a[3L])))
row <- data.frame(id = id, engine = a[3L], value9 = value(9L), value15 = value(15L), converged = isTRUE(fit$aghq$converged),
  agree = fit$aghq$starts_agree, spread = fit$aghq$start_spread, n_starts = fit$aghq$n_starts, start_used = fit$aghq$start_used, seconds = secs)
for (v in c("value9", "value15", "spread")) row[[v]] <- sprintf("%.17g", row[[v]])
write.csv(row, file.path(out, sprintf("%s.%s.csv", id, a[3L])), row.names = FALSE, quote = FALSE)
