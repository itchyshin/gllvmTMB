# Slices 1 and 2 of the plan: curvature for Sigma = L L' + diag(psi^2) + s2 I, REML and ML.
# The optimiser helper is replaced in this R session only; the package is not changed.
# Usage: Rscript trial2.R check | speed P | hard SEED0 NSEED
args <- commandArgs(TRUE)
suppressMessages(library(gllvmTMB, lib.loc = file.path(Sys.getenv("HOME"), "lanes/aireml-2172/lib")))
K <- 2L
make <- function(p, n, seed, psi = TRUE, sdL = .5) {
  set.seed(1000 * p + seed)
  L <- matrix(rnorm(K * p, 0, sdL), p); x <- matrix(rnorm(p * n), p)
  sde <- if (psi) runif(p, .5, 1.5) else rep(1, p)
  y <- L %*% matrix(rnorm(K * n), K) + 0.3 * x + sde * matrix(rnorm(p * n), p)
  tr <- sprintf("t%02d", 1:p); un <- sprintf("u%03d", 1:n)
  list(y = y, x = x, p = p, n = n,
       d = data.frame(y = c(y), x = c(x), trait = factor(rep(tr, n), tr), unit = factor(rep(un, each = p), un)))
}
fit <- function(z, reml, uniq) suppressMessages(suppressWarnings(
  if (uniq) gllvmTMB(y ~ 0 + trait + x + latent(0 + trait | unit, d = 2), data = z$d, trait = "trait", unit = "unit", REML = reml)
  else gllvmTMB(y ~ 0 + trait + x + latent(0 + trait | unit, d = 2, unique = FALSE), data = z$d, trait = "trait", unit = "unit", REML = reml)))
pack <- function(p) rbind(cbind(1:K, 1:K), do.call(rbind, lapply(1:K, function(k) if (k < p) cbind((k + 1):p, k))))

# Negative log-likelihood curvature at `v` (named as TMB's par). kind: aihalf, expected, observed.
curv2 <- function(v, z, reml, kind, s2fix) {
  nm <- names(v); p <- z$p; n <- z$n; q <- p + 1L; ix <- pack(p); a <- ix[, 1]; k <- ix[, 2]; r <- nrow(ix)
  L <- matrix(0, p, K); L[ix] <- v[nm == "theta_rr_B"]
  has_psi <- any(nm == "theta_diag_B"); has_s <- any(nm == "log_sigma_eps")
  psi2 <- if (has_psi) exp(2 * v[nm == "theta_diag_B"]) else rep(0, p)
  s2 <- if (has_s) exp(2 * v[nm == "log_sigma_eps"]) else s2fix
  D <- psi2 + s2; Li <- L / D
  S <- diag(1 / D, p) - Li %*% solve(diag(K) + crossprod(L, Li), t(Li))
  Sx <- S %*% z$x; sx <- rowSums(Sx); xx <- tcrossprod(Sx)
  M <- rbind(cbind(n * S, sx), c(sx, sum(z$x * Sx))); Mi <- chol2inv(chol(M))
  b <- if (reml) Mi %*% c(rowSums(S %*% z$y), sum(Sx * z$y)) else v[nm == "b_fix"]
  U <- S %*% (z$y - b[1:p] - b[q] * z$x); UU <- tcrossprod(U)
  # Diagonal parameters are written as columns of W: dSigma = diag(W[, j]).
  W <- cbind(if (has_psi) diag(2 * psi2, p), if (has_s) rep(2 * s2, p)); m <- ncol(W)
  Q <- S %*% L
  gram <- function(V) {
    B <- V %*% L; LVL <- crossprod(L, B); LSL <- crossprod(L, Q)
    Bbk <- B[a, , drop = FALSE][, k]; Qal <- Q[a, , drop = FALSE][, k]
    A <- t(Bbk) * Qal + LVL[k, k] * S[a, a] + V[a, a] * LSL[k, k] + Bbk * t(Qal)
    X <- crossprod(W, S[, a] * B[, k] + Q[, k] * V[, a])           # m x r
    rbind(cbind(A, t(X)), cbind(X, crossprod(W, (V * S) %*% W)))
  }
  H <- 0
  if (reml) { h1 <- S %*% Mi[1:p, q]
    H <- n * S %*% Mi[1:p, 1:p] %*% S + tcrossprod(h1, sx) + tcrossprod(sx, h1) + Mi[q, q] * xx }
  UL <- crossprod(U, L); us <- rowSums(U)
  C <- rbind(cbind(sweep(S[, a], 2, colSums(UL)[k], "*") + sweep(Q[, k], 2, us[a], "*"), S %*% (us * W)),
             c((Sx %*% UL + U %*% crossprod(Sx, L))[ix], crossprod(W, rowSums(Sx * U))))
  G <- 0.5 * (n * S - H - UU); TT <- matrix(0, r + m, r + m)
  TT[1:r, 1:r] <- 2 * G[a, a] * outer(k, k, "=="); j <- r + seq_len(m); TT[cbind(j, j)] <- 2 * crossprod(W, diag(G))
  AI <- if (kind != "expected") 0.5 * gram(UU) - (if (reml) 0.5 * crossprod(C, Mi %*% C) else 0)
  E <- if (kind != "aihalf") {
    E <- gram(0.5 * n * S - H)
    if (reml) {
      F <- sapply(seq_len(r + m), function(i) {
        if (i <= r) { u1 <- S[, a[i]]; u2 <- Q[, k[i]]; T1 <- n * (tcrossprod(u1, u2) + tcrossprod(u2, u1))
          w <- u1 * sum(L[, k[i]] * sx) + u2 * sx[a[i]]; e <- 2 * sum(L[, k[i]] * xx[, a[i]])
        } else { d <- W[, i - r]; T1 <- n * S %*% (d * S); w <- drop(S %*% (d * sx)); e <- sum(d * diag(xx)) }
        rbind(cbind(T1, w), c(w, e)) })
      E <- E + 0.5 * crossprod(F, apply(F, 2, function(f) Mi %*% matrix(f, q) %*% Mi))
    }; E }
  A <- switch(kind, aihalf = AI + 0.5 * TT, expected = E, observed = 2 * AI - E + TT)
  if (!reml) { X <- C * switch(kind, aihalf = 0.5, expected = 0, observed = 1); A <- rbind(cbind(M, X), cbind(t(X), A)) }
  # to TMB's order
  o <- c(if (!reml) which(nm == "b_fix"), which(nm == "theta_rr_B"), which(nm == "theta_diag_B"), which(nm == "log_sigma_eps"))
  stopifnot(length(o) == length(v)); out <- A; out[o, o] <- (A + t(A)) / 2; dimnames(out) <- NULL; out
}
old <- gllvmTMB:::.gllvmTMB_run_nlminb
state <- new.env()
swap <- function(kind, z, reml, s2fix) assignInNamespace(".gllvmTMB_run_nlminb", if (kind == "shipped") old else function(args) {
  nm <- names(args$start); args$hessian <- function(v) { names(v) <- nm; curv2(v, z, reml, kind, s2fix) }
  a <- old(args); state$it <- c(state$it, a$iterations); a }, "gllvmTMB")
fixed_s2 <- function(f) if ("log_sigma_eps" %in% names(f$opt$par)) NA else exp(2 * f$tmb_obj$env$parList()$log_sigma_eps[1])
kinds <- c("shipped", "aihalf", "expected", "observed")
combos <- expand.grid(reml = c(TRUE, FALSE), uniq = c(TRUE, FALSE))

if (args[1] == "check") for (i in 1:4) {
  z <- make(6L, 80L, 1); f <- fit(z, combos$reml[i], combos$uniq[i]); o <- f$tmb_obj; s2 <- fixed_s2(f)
  set.seed(1); th <- f$opt$par + rnorm(length(f$opt$par), 0, .05); e <- 1e-4
  Hn <- sapply(seq_along(th), function(j) { u <- l <- th; u[j] <- u[j] + e; l[j] <- l[j] - e; (o$gr(u) - o$gr(l)) / (2 * e) })
  Ho <- curv2(th, z, combos$reml[i], "observed", s2)
  cat(sprintf("CHECK reml=%s psi=%s names %s fixed s2 %.2e rel err %.1e; expected min eigen %.2e\n", combos$reml[i], combos$uniq[i],
    paste(names(table(names(th))), table(names(th)), collapse = " "), s2, norm(Hn - Ho) / norm(Hn),
    min(eigen(curv2(th, z, combos$reml[i], "expected", s2), TRUE, TRUE)$values)))
} else {
  hard <- args[1] == "hard"
  seeds <- if (hard) as.integer(args[2]) + seq_len(as.integer(args[3])) - 1L else 1:3
  p <- if (hard) 6L else as.integer(args[2]); n <- if (hard) 40L else 200L
  z <- make(p, n, 99); f <- fit(z, TRUE, TRUE); s2 <- fixed_s2(f)
  for (i in 1:4) for (s in seeds) { z <- make(p, n, s, sdL = if (hard && s %% 2) 1.5 else .5); re <- combos$reml[i]; un <- combos$uniq[i]
    for (w in kinds) { swap("shipped", z, re, NA); s2 <- NA
      if (un) { if (is.null(state$s2) || TRUE) { state$s2 <- tryCatch(fixed_s2(fit0), error = function(e) NA) } }
      if (w == "shipped") NULL
      swap(w, z, re, if (un) state$s2 else NA); state$it <- NULL
      t0 <- proc.time()[["elapsed"]]; f <- tryCatch(fit(z, re, un), error = function(e) NULL); t1 <- proc.time()[["elapsed"]] - t0
      if (w == "shipped") fit0 <- f
      if (is.null(f)) cat("ROW", p, s, re, un, w, "NA NA NA NA NA\n") else
      cat("ROW", p, s, re, un, w, sprintf("%.3f %.8f %d %.1e %s\n", t1, f$opt$objective, f$opt$convergence,
          max(abs(f$tmb_obj$gr(f$opt$par))), if (is.null(state$it)) f$opt$iterations else sum(state$it))) } }
}
cat("DONE\n")
