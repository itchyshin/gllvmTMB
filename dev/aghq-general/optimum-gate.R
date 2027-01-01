## Gate G4B: do the packaged engine's FITS reach the optimum for binomial ranks
## 1 to 3 and Poisson rank 3? (G4 and G4P cover Poisson rank 2 only.)
## The reference shares no code with the engine: a fixed trapezoid grid over the
## shared scores and over each unique effect, with its own exact gradient,
## maximised by nlminb from the truth and from the engine's estimate.
## Bound fixed before running, as in G4: |log-likelihood gap| <= 1e-3 on at least
## 18 of 20 panels of every case, with AGHQ used in all.
## Also reported: how far the reference log-likelihood at the engine's estimate
## lies below the reference optimum.
## First run (optimum-gate-first-run.csv): binomial inside the bound, Poisson rank
## 3 outside it on 20 of 20. There the two integrals differed at the SAME
## parameters by up to 0.70, so Poisson rank 3 is repeated here with a finer
## reference grid and the bound unchanged. The error of the reference is now
## measured on a still finer grid at both optima (grid_est, grid_ref).
## A second attempt, with the plain grid at half the spacing, cut that difference
## to under 0.001 on most panels but not on those with large counts; hence
## reference_fine below.
## Usage: optimum-gate.R <cores> [<panels> <cases, comma separated>]
stopifnot(Sys.getenv("OMP_NUM_THREADS") == "1", Sys.getenv("OPENBLAS_NUM_THREADS") == "1")
here <- dirname(sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE)[1L]))
suppressMessages(library(gllvmTMB)); arg <- commandArgs(TRUE); cores <- as.integer(arg[1L]); stopifnot(cores <= 28L)
panels <- if (length(arg) > 1L) as.integer(arg[2L]) else 20L
cases <- data.frame(family = c("binomial", "binomial", "binomial", "poisson"), d = c(1L, 2L, 3L, 3L), p = c(4L, 5L, 6L, 6L), m = 4L)
use <- if (length(arg) > 2L) as.integer(strsplit(arg[3L], ",")[[1L]]) else 1:4
n <- 40L
ax <- function(lim, h) { x <- seq(-lim, lim, by = h); list(x = x, w = dnorm(x) * h) }
reference <- function(Y, family, d, m, hz = c(.25, .4, .5)[d], hv = if (d == 3L) .5 else .25) {
  p <- ncol(Y); z1 <- ax(6.5, hz); v <- ax(7, hv)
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
## Finer reference for Poisson. The integral over the unique effect depends on the
## scores only through one linear predictor, so it is tabulated once per trait and
## count on a fine line (steps of 0.02, inner step 0.04) and read off by cubic
## spline. That leaves room for a dense grid over the shared scores.
reference_fine <- function(Y, d, hz) {
  p <- ncol(Y); z1 <- ax(6.5, hz); v <- ax(7, .04); one <- log(z1$w)
  Z <- as.matrix(expand.grid(rep(list(z1$x), d))); lw <- rowSums(as.matrix(expand.grid(rep(list(one), d))))
  keep <- rowSums(Z^2) < 41; Z <- Z[keep, , drop = FALSE]; lw <- lw[keep]; low <- which(outer(1:p, 1:d, ">="), arr.ind = TRUE)
  U <- lapply(1:p, function(j) sort(unique(Y[, j]))); At <- lapply(1:p, function(j) match(Y[, j], U[[j]])); last <- NULL
  both <- function(th, slope = TRUE) {
    if (identical(last$th, th) && (last$slope || !slope)) return(last)
    b <- th[1:p]; L <- matrix(0, p, d); L[low] <- th[p + seq_len(nrow(low))]; s <- th[p + nrow(low) + 1:p]
    S <- matrix(lw, length(lw), nrow(Y)); D <- vector("list", p)
    for (j in 1:p) { e <- b[j] + drop(Z %*% L[j, ]); g <- seq(min(e) - .1, max(e) + .1, by = .02)
      E <- outer(g, s[j] * v$x, `+`); X <- exp(E); lv <- rep(log(v$w), each = length(g)); D[[j]] <- vector("list", length(U[[j]]))
      for (i in seq_along(U[[j]])) { y <- U[[j]][i]; q <- y * E - X - lgamma(y + 1) + lv; top <- apply(q, 1L, max); r <- exp(q - top); tot <- rowSums(r)
        S[, At[[j]] == i] <- S[, At[[j]] == i] + splinefun(g, top + log(tot))(e)
        if (slope) { r <- r * (y - X) / tot; D[[j]][[i]] <- cbind(splinefun(g, rowSums(r))(e), splinefun(g, drop(r %*% v$x))(e)) } } }
    top <- apply(S, 2, max); P <- exp(sweep(S, 2, top)); tot <- colSums(P); gr <- NULL
    if (slope) { gb <- gs <- numeric(p); gl <- matrix(0, p, d)
      for (j in 1:p) for (i in seq_along(U[[j]])) { k <- which(At[[j]] == i); w <- drop(P[, k, drop = FALSE] %*% (1 / tot[k])); wb <- w * D[[j]][[i]][, 1L]
        gb[j] <- gb[j] + sum(wb); gs[j] <- gs[j] + sum(w * D[[j]][[i]][, 2L]); gl[j, ] <- gl[j, ] + drop(crossprod(Z, wb)) }
      gr <- -c(gb, gl[low], gs) }
    last <<- list(th = th, slope = slope, value = -sum(top + log(tot)), gradient = gr); last
  }
  list(f = function(th) both(th)$value, g = function(th) both(th)$gradient, value = function(th) both(th, FALSE)$value, low = low)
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
  t1 <- proc.time()[[3L]]; th <- fit$opt$par; fine <- d == 3L && x$family == "poisson"
  R <- if (fine) reference_fine(Y, d, .16) else reference(Y, x$family, d, x$m)
  est <- unname(c(th[names(th) == "b_fix"], fit$report$Lambda_B[R$low], exp(th[names(th) == "theta_diag_B"])))
  cat("case", case, "id", id, "fitted; same parameters: engine minus reference", as.numeric(logLik(fit)) + R$f(est), "\n")
  lower <- c(rep(-Inf, p + nrow(R$low)), rep(0, p)); go <- function(s) nlminb(s, R$f, R$g, lower = lower, control = list(eval.max = 600, iter.max = 400))
  o <- list(go(c(b, L[R$low], s)), go(replace(est, seq(length(est) - p + 1L, length(est)), pmax(tail(est, p), .15)))); best <- min(o[[1L]]$objective, o[[2L]]$objective)
  top <- o[[which.min(c(o[[1L]]$objective, o[[2L]]$objective))]]$par
  R$value <- if (fine) R$value else R$f; finer <- if (fine) reference_fine(Y, d, .1) else if (d == 3L) reference(Y, x$family, d, x$m, .3, .25) else reference(Y, x$family, d, x$m, c(.125, .2)[d], .125)
  fv <- if (fine) finer$value else finer$f
  r <- data.frame(case = case, family = x$family, d = d, id = id, used = isTRUE(fit$aghq$used), converged = isTRUE(fit$aghq$converged),
    zero = sum(tail(est, p) < 1e-4), ll = as.numeric(logLik(fit)), ref = -best, gap = as.numeric(logLik(fit)) + best, short = R$f(est) - best,
    from_truth = o[[1L]]$objective - best, node_change = fit$aghq$node_change, grid_est = R$f(est) - fv(est), grid_ref = best - fv(top), fit_s = t1 - t0, ref_s = proc.time()[[3L]] - t1)
  cat(paste(names(r), format(r, digits = 4), collapse = " "), "\n"); r
}
J <- expand.grid(id = seq_len(panels), case = use)
A <- do.call(rbind, parallel::mclapply(seq_len(nrow(J)), function(i) tryCatch(one(J$case[i], J$id[i]), error = function(e) { cat(J$case[i], J$id[i], conditionMessage(e), "\n"); NULL }),
  mc.cores = cores, mc.preschedule = FALSE))
write.csv(A, file.path(here, if (panels == 20L && length(use) == 4L) "optimum-gate.csv" else sprintf("optimum-gate-%d-%s.csv", panels, paste(use, collapse = ""))), row.names = FALSE); options(width = 200, digits = 3); print(A, row.names = FALSE)
