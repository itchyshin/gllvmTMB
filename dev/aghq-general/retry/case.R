## Report only: the dataset where restarts beat the fit. Usage: case.R <fit-current.rds>   (from the repository root)
suppressMessages(devtools::load_all(".", quiet = TRUE)); options(digits = 4, width = 130); a <- readRDS(commandArgs(TRUE)[1L]); par <- a$par; p <- 8L; d <- 2L
P <- .aghq_nested_problem(a$data, names(par), d, 9L, .aghq_nested_kernel_for(a$data$family_id_vec, a$data$link_id_vec)); u <- P$diagonal
Q <- .aghq_nested_problem(a$data, names(par), d, 15L, .aghq_nested_kernel_for(a$data$family_id_vec, a$data$link_id_vec))
S <- function(t) { L <- matrix(0, p, d); L[P$slot] <- t[P$loading]; tcrossprod(L) + diag(t[u]^2) }
lift <- function(s) { o <- .aghq_nested_optimise(P, s, 1e-6); l <- o$par; l[u] <- pmax(l[u], 0.15); b <- .aghq_nested_optimise(P, l, 1e-6); if (b$value < o$value) b else o }
cat("fit", a$value9, "agree", a$agree, "spread", a$spread, "\n"); set.seed(1); best <- NULL
for (i in 1:8) { s <- par; s[P$loading] <- rnorm(length(P$loading), 0, 0.6); s[u] <- runif(p, 0.1, 0.8); o <- lift(s); cat("random start", i, "worse by", o$value - a$value9, "\n"); if (is.null(best) || o$value < best$value) best <- o }
cat("best against the fit at 15 nodes", Q$evaluate(best$par)$value - Q$evaluate(par)$value, "\n")
true_like <- .aghq_nested_starts(P, par, TRUE); cat("the engine's fixed starts, taken from the fit:", vapply(true_like, function(s) lift(s)$value - a$value9, 1), "\n")
cat("unique SDs\n"); print(rbind(fit = par[u], best = best$par[u]), digits = 3); cat("variances\n"); print(rbind(fit = diag(S(par)), best = diag(S(best$par))), digits = 3)
C1 <- cov2cor(S(par)); C2 <- cov2cor(S(best$par)); cat("largest change: covariance", max(abs(S(par) - S(best$par))), "correlation", max(abs(C1 - C2)), "\n")
g <- .aghq_nested_certify(P, par, 1e-6); cat("fit slope", g$grad_max, "drop", g$boundary_drop, "\n")
