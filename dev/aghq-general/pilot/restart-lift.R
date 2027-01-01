## Diagnostic for gate G7, written after its result: are the worse restarts separate optima,
## or restarts stuck where an SD reached zero? REPORT ONLY; it does not change the gate.
## Compute: Totoro, 28 single-thread workers. Usage: restart-lift.R 0 <cores>
## With a third argument, all: gate G7E. Every one of the 450 datasets, and each random restart treated
## as the engine treats its own starts (one lift, only if an SD reached zero). Writes restart-all.csv.
## Laplace and nested AGHQ see the same datasets. Every attempt keeps its row.
stopifnot(Sys.getenv("OMP_NUM_THREADS") == "1", Sys.getenv("OPENBLAS_NUM_THREADS") == "1")
here <- dirname(sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE)[1L]))
suppressMessages(library(gllvmTMB))
arg <- commandArgs(TRUE); reps <- as.integer(arg[1L]); cores <- as.integer(arg[2L])
every <- identical(arg[3L], "all")
cells <- data.frame(family = c("poisson", "poisson", "binomial", "binomial", "poisson"),
                    d = c(1L, 2L, 1L, 2L, 2L), p = c(5L, 8L, 5L, 8L, 8L), n = c(100L, 100L, 100L, 100L, 300L))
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
  fit <- suppressWarnings(suppressMessages(gllvmTMB(f, dat, unit = "site", family = if (x$family == "poisson") poisson() else binomial(),
    control = gllvmTMBcontrol(aghq = 9L, aghq_ridge = Inf, se = FALSE))))
  th <- fit$opt$par
  P <- gllvmTMB:::.aghq_nested_problem(fit$tmb_data, names(th), d, 9L, gllvmTMB:::.aghq_nested_kernel_for(fit$tmb_data$family_id_vec, fit$tmb_data$link_id_vec))
  base <- th; base[P$diagonal] <- exp(base[P$diagonal]); go <- function(s) gllvmTMB:::.aghq_nested_optimise(P, s, 1e-6)
  do.call(rbind, lapply(1:3, function(i) { s <- base
    s[P$loading] <- rnorm(length(P$loading), 0, 0.6); s[P$diagonal] <- runif(length(P$diagonal), 0.1, 0.8)
    o <- go(s); zero <- sum(o$par[P$diagonal] < 1e-4); l <- o$par; l[P$diagonal] <- pmax(l[P$diagonal], 0.15)
    a <- if (every && zero == 0) o else go(l)
    data.frame(cell = cell, rep = rep, start = i, plain = o$value - fit$opt$objective, zero_sd = zero, fit_zero_sd = sum(base[P$diagonal] < 1e-4),
               lifted = min(o$value, a$value) - fit$opt$objective, starts_agree = fit$aghq$starts_agree %||% NA) }))
}
b <- read.csv(file.path(here, "fixed-engine", "restarts.csv")); v <- abs(as.matrix(b[c("alt1", "alt2", "alt3")])); if (!every) b <- b[rowSums(v > 1e-4) > 0, ]
A <- do.call(rbind, parallel::mclapply(seq_len(nrow(b)), function(i) one(b$cell[i], b$rep[i]), mc.cores = cores, mc.preschedule = FALSE))
write.csv(A, file.path(here, "fixed-engine", if (every) "restart-all.csv" else "restart-lift.csv"), row.names = FALSE)
cat("restarts", nrow(A), "worse by over 1e-4: plain", sum(A$plain > 1e-4), "after one lift", sum(A$lifted > 1e-4), "better", sum(A$lifted < -1e-4), "\n")
print(table(worse = A$plain > 1e-4, any_zero_sd = A$zero_sd > 0)); print(table(plain = A$plain > 1e-4, lifted = A$lifted > 1e-4))
