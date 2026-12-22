## Gate G4B: do the packaged engine's FITS reach the optimum for binomial ranks
## 1 to 3 and Poisson rank 3? (G4 and G4P cover Poisson rank 2 only.)
## The reference shares no code with the engine: a fixed trapezoid grid over the
## shared scores and over each unique effect, with its own exact gradient,
## maximised by nlminb from the truth and from the engine's estimate.
## Bound fixed before running, as in G4: |log-likelihood gap| <= 1e-3 on at least
## 18 of 20 panels of every case, with AGHQ used in all.
## Also reported: how far the reference log-likelihood at the engine's estimate
## lies below the reference optimum.
## Usage: optimum-gate.R <cores> [<panels> <cases, comma separated>]
stopifnot(Sys.getenv("OMP_NUM_THREADS") == "1", Sys.getenv("OPENBLAS_NUM_THREADS") == "1")
here <- dirname(sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE)[1L]))
suppressMessages(library(gllvmTMB)); arg <- commandArgs(TRUE); cores <- as.integer(arg[1L]); stopifnot(cores <= 28L)
panels <- if (length(arg) > 1L) as.integer(arg[2L]) else 20L
cases <- data.frame(family = c("binomial", "binomial", "binomial", "poisson"), d = c(1L, 2L, 3L, 3L), p = c(4L, 5L, 6L, 6L), m = 4L)
use <- if (length(arg) > 2L) as.integer(strsplit(arg[3L], ",")[[1L]]) else 1:4
n <- 40L
ax <- function(lim, h) { x <- seq(-lim, lim, by = h); list(x = x, w = dnorm(x) * h) }
reference <- function(Y, family, d, m) {
  p <- ncol(Y); z1 <- ax(6.5, c(.25, .4, .5)[d]); v <- ax(7, if (d == 3L) .5 else .25)
  Z <- as.matrix(expand.grid(rep(list(z1$x), d))); lw <- rowSums(log(as.matrix(expand.grid(rep(list(z1$w), d)))))
  keep <- lw > -26; Z <- Z[keep, , drop = FALSE]; lw <- lw[keep]; G <- nrow(Z); low <- which(outer(1:p, 1:d, ">="), arr.ind = TRUE)
  V <- matrix(v$x, G, length(v$x), byrow = TRUE); lv <- matrix(log(v$w), G, length(v$x), byrow = TRUE)
  ll <- if (family == "poisson") function(y, e) y * e - exp(e) - lgamma(y + 1) else function(y, e) lchoose(m, y) + y * e - m * log1p(exp(e))
  d1 <- if (family == "poisson") function(y, e) y - exp(e) else function(y, e) y - m * plogis(e)
  last <- NULL
  both <- function(th) {
    if (identical(last$th, th)) return(last)
    b <- th[1:p]; L <- matrix(0, p, d); L[low] <- th[p + seq_len(nrow(low))]; s <- th[p + nrow(low) + 1:p]
    S <- matrix(lw, G, nrow(Y)); gb <- gs <- vector("list", p)
    for (j in 1:p) { e <- b[j] + drop(Z %*% L[j, ]) + s[j] * V; u <- sort(unique(Y[, j])); at <- match(Y[, j], u)
      F <- gb[[j]] <- gs[[j]] <- matrix(0, G, length(u))
      for (i in seq_along(u)) { q <- ll(u[i], e) + lv; top <- do.call(pmax, as.data.frame(q)); r <- exp(q - top); tot <- rowSums(r)
        F[, i] <- top + log(tot); g <- d1(u[i], e); gb[[j]][, i] <- rowSums(r * g) / tot; gs[[j]][, i] <- rowSums(r * g * V) / tot }
      S <- S + F[, at]; gb[[j]] <- gb[[j]][, at]; gs[[j]] <- gs[[j]][, at] }
    top <- apply(S, 2, max); P <- exp(sweep(S, 2, top)); tot <- colSums(P); P <- sweep(P, 2, tot, "/")
    gr <- c(vapply(1:p, function(j) sum(P * gb[[j]]), 0), vapply(seq_len(nrow(low)), function(i) sum(P * gb[[low[i, 1]]] * Z[, low[i, 2]]), 0),
            vapply(1:p, function(j) sum(P * gs[[j]]), 0))
    last <<- list(th = th, value = -sum(top + log(tot)), gradient = -gr); last
  }
  list(f = function(th) both(th)$value, g = function(th) both(th)$gradient, low = low)
}
one <- function(case, id) {
  x <- cases[case, ]; d <- x$d; p <- x$p; set.seed(500000L + 1000L * case + id)
  L <- matrix(runif(p * d, .4, .9), p, d) * rep(c(1, -1, 1), length.out = p)^(col(diag(p))[, seq_len(d), drop = FALSE] - 1); L[upper.tri(L)] <- 0
  b <- if (x$family == "poisson") runif(p, 0, 1) else runif(p, -.8, .8); s <- runif(p, .3, .8)
  E <- rep(b, each = n) + tcrossprod(matrix(rnorm(n * d), n), L) + matrix(rnorm(n * p), n) * rep(s, each = n)
  Y <- matrix(if (x$family == "poisson") rpois(n * p, exp(E)) else rbinom(n * p, x$m, plogis(E)), n)
  dat <- data.frame(y = as.vector(Y), size = x$m, site = factor(rep(1:n, p)), trait = factor(rep(sprintf("t%d", 1:p), each = n)))
  f <- if (x$family == "poisson") y ~ 0 + trait + latent(0 + trait | site, d = d) else cbind(y, size - y) ~ 0 + trait + latent(0 + trait | site, d = d)
  t0 <- proc.time()[[3L]]
  fit <- suppressWarnings(suppressMessages(gllvmTMB(f, dat, unit = "site", family = if (x$family == "poisson") poisson() else binomial(),
    control = gllvmTMBcontrol(aghq = 9L, aghq_ridge = Inf, se = FALSE))))
  t1 <- proc.time()[[3L]]; th <- fit$opt$par; R <- reference(Y, x$family, d, x$m)
  est <- unname(c(th[names(th) == "b_fix"], fit$report$Lambda_B[R$low], exp(th[names(th) == "theta_diag_B"])))
  lower <- c(rep(-Inf, p + nrow(R$low)), rep(0, p)); go <- function(s) nlminb(s, R$f, R$g, lower = lower, control = list(eval.max = 600, iter.max = 400))
  o <- list(go(c(b, L[R$low], s)), go(replace(est, seq(length(est) - p + 1L, length(est)), pmax(tail(est, p), .15)))); best <- min(o[[1L]]$objective, o[[2L]]$objective)
  r <- data.frame(case = case, family = x$family, d = d, id = id, used = isTRUE(fit$aghq$used), converged = isTRUE(fit$aghq$converged),
    zero = sum(tail(est, p) < 1e-4), ll = as.numeric(logLik(fit)), ref = -best, gap = as.numeric(logLik(fit)) + best, short = R$f(est) - best,
    from_truth = o[[1L]]$objective - best, node_change = fit$aghq$node_change, fit_s = t1 - t0, ref_s = proc.time()[[3L]] - t1)
  cat(paste(names(r), format(r, digits = 4), collapse = " "), "\n"); r
}
J <- expand.grid(id = seq_len(panels), case = use)
A <- do.call(rbind, parallel::mclapply(seq_len(nrow(J)), function(i) tryCatch(one(J$case[i], J$id[i]), error = function(e) { cat(J$case[i], J$id[i], conditionMessage(e), "\n"); NULL }),
  mc.cores = cores, mc.preschedule = FALSE))
write.csv(A, file.path(here, if (panels == 20L) "optimum-gate.csv" else "optimum-gate-smoke.csv"), row.names = FALSE); options(width = 200, digits = 3); print(A, row.names = FALSE)
