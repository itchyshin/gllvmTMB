# R timing check for GLLVModels.jl issue 2172 (no package change).
# Question: does handing nlminb() a good curvature matrix cut optimiser time by a third
# at 20 and 40 traits, matrix cost included? Exact Gaussian REML, Lambda Lambda' + s2 I.
# Usage: Rscript r_timing.R out.csv "5,10,20,40" nseeds
args <- commandArgs(TRUE); out <- args[1]
ps <- as.integer(strsplit(args[2], ",")[[1]]); ns <- as.integer(args[3])
library(gllvmTMB, lib.loc = file.path(Sys.getenv("HOME"), "lanes/aireml-2172/lib"))
n <- 200L; K <- 2L

make <- function(p, seed) {
  set.seed(1000 * p + seed)
  L <- matrix(rnorm(K * p, 0, .5), p); x <- matrix(rnorm(p * n), p)
  y <- L %*% matrix(rnorm(K * n), K) + 0.3 * x + rnorm(p * n)
  tr <- sprintf("t%02d", 1:p); un <- sprintf("u%03d", 1:n)
  list(y = y, x = x, p = p,
       d = data.frame(y = c(y), x = c(x), trait = factor(rep(tr, n), tr),
                      unit = factor(rep(un, each = p), un)))
}
fit <- function(z, reml, ...) suppressMessages(suppressWarnings(
  gllvmTMB(y ~ 0 + trait + x + latent(0 + trait | unit, d = 2, unique = FALSE),
           data = z$d, trait = "trait", unit = "unit", REML = reml, ...)))

# packed loadings: K diagonals, then the strict lower triangle by column
pack <- function(p) {
  low <- do.call(rbind, lapply(1:K, function(k) if (k < p) cbind((k + 1):p, k)))
  rbind(cbind(1:K, 1:K), low)
}
gram <- function(V, S, L, s2, ix) {
  B <- V %*% L; Q <- S %*% L; a <- ix[, 1]; k <- ix[, 2]
  LVL <- crossprod(L, B); LSL <- crossprod(L, Q)
  Bbk <- B[a, , drop = FALSE][, k]; Qal <- Q[a, , drop = FALSE][, k]
  A <- t(Bbk) * Qal + LVL[k, k] * S[a, a] + V[a, a] * LSL[k, k] + Bbk * t(Qal)
  h <- 2 * s2 * ((S %*% B)[ix] + (V %*% Q)[ix])
  rbind(cbind(A, h), c(h, 4 * s2^2 * sum(V * S)))
}
# Curvature of the negative restricted log-likelihood; intercept per trait + shared slope.
curv <- function(par, z, kind) {
  p <- z$p; ix <- pack(p); r <- nrow(ix); q <- p + 1L
  L <- matrix(0, p, K); L[ix] <- par[1:r]; s2 <- exp(2 * par[r + 1])
  S <- diag(1 / s2, p) - L %*% solve(diag(K) + crossprod(L) / s2, t(L)) / s2^2
  Sx <- S %*% z$x
  m12 <- rowSums(Sx); M <- rbind(cbind(n * S, m12), c(m12, sum(z$x * Sx)))
  Mi <- chol2inv(chol(M))
  b <- Mi %*% c(rowSums(S %*% z$y), sum(Sx * z$y))
  U <- S %*% (z$y - b[1:p] - b[q] * z$x); UU <- tcrossprod(U)
  # H = sum_i P_i Minv P_i', P_i = [S, Sx_i]
  h1 <- S %*% Mi[1:p, q] ; sx <- rowSums(Sx)
  H <- n * S %*% Mi[1:p, 1:p] %*% S + tcrossprod(h1, sx) + tcrossprod(sx, h1) +
    Mi[q, q] * tcrossprod(Sx)
  if (kind == "expected") {
    E <- gram(0.5 * n * S - H, S, L, s2, ix)
    # vec(M_i) for the q x q derivative of M; blocks use S L and the x cross-products
    Q <- S %*% L; xx <- tcrossprod(Sx); a <- ix[, 1]; k <- ix[, 2]
    F <- matrix(0, q * q, r + 1)
    for (i in 1:r) {
      D <- matrix(0, q, q); sa <- S[, a[i]]; qk <- Q[, k[i]]
      D[1:p, 1:p] <- n * (tcrossprod(sa, qk) + tcrossprod(qk, sa))
      v <- sa * sum(L[, k[i]] * sx) + qk * sx[a[i]]
      D[1:p, q] <- v; D[q, 1:p] <- v; D[q, q] <- 2 * sum(L[, k[i]] * xx[, a[i]])
      F[, i] <- D
    }
    D <- matrix(0, q, q); SS <- S %*% S; v <- drop(S %*% sx)
    D[1:p, 1:p] <- n * SS; D[1:p, q] <- v; D[q, 1:p] <- v; D[q, q] <- sum(diag(xx))
    F[, r + 1] <- 2 * s2 * D
    MF <- apply(F, 2, function(f) Mi %*% matrix(f, q) %*% Mi)
    E <- E + 0.5 * crossprod(F, MF)
    return((E + t(E)) / 2)
  }
  # c_i = sum_s P_s' (Sigma_i u_s)
  UL <- crossprod(U, L); xL <- crossprod(Sx, L); usum <- rowSums(U); a <- ix[, 1]; k <- ix[, 2]
  C <- matrix(0, q, r + 1); Q <- S %*% L; ULs <- colSums(UL)
  C[1:p, 1:r] <- sweep(S[, a], 2, ULs[k], "*") + sweep(Q[, k], 2, usum[a], "*")
  C[q, 1:r] <- (Sx %*% UL + U %*% xL)[ix]
  C[, r + 1] <- 2 * s2 * c(S %*% usum, sum(Sx * U))
  A <- 0.5 * gram(UU, S, L, s2, ix) - 0.5 * crossprod(C, Mi %*% C)
  G <- 0.5 * (n * S - H - UU)
  TT <- matrix(0, r + 1, r + 1); TT[1:r, 1:r] <- 2 * G[a, a] * outer(k, k, "==")
  TT[r + 1, r + 1] <- 4 * s2 * sum(diag(G))
  if (kind == "all") return(list(ai = A, T = TT))
  A <- A + 0.5 * TT; (A + t(A)) / 2
}

med <- function(f, k = 3) median(replicate(k, system.time(f())[["elapsed"]]))
rows <- list(); add <- function(...) {
  rows[[length(rows) + 1]] <<- data.frame(...); write.csv(do.call(rbind, rows), out, row.names = FALSE) }

for (p in ps) for (s in seq_len(ns)) {
  z <- make(p, s); fr <- NULL
  if (p == ps[1] && s == 1) invisible(fit(z, TRUE))          # warm up
  for (reml in c(FALSE, TRUE)) {
    t1 <- system.time(f <- fit(z, reml))[["elapsed"]]
    o <- f$tmb_obj; se <- system.time(TMB::sdreport(o, par.fixed = f$opt$par))[["elapsed"]]
    add(p = p, seed = s, what = if (reml) "whole fit REML" else "whole fit ML", sec = t1,
        it = f$opt$iterations, fn = NA, gr = NA, obj = f$opt$objective, conv = f$opt$convergence, se_sec = se)
    if (reml) fr <- f
  }
  o <- fr$tmb_obj; r <- nrow(pack(p)); nm <- names(o$par)
  ## TMB stores log_sigma_eps first, then theta_rr_B; the formulas use loadings first.
  stopifnot(length(o$par) == r + 1L, nm[1] == "log_sigma_eps", all(nm[-1] == "theta_rr_B"))
  io <- c(2:(r + 1), 1L); oi <- c(r + 1L, 1:r)
  cv <- function(v, kind) curv(v[io], z, kind)[oi, oi]
  # start: the package's own starting vector for this model
  st <- o$par
  if (s == 1 && p <= 10) {                                   # is the formula right for this TMB object?
    th <- fr$opt$par + 0.05; e <- 1e-4
    Hn <- sapply(seq_along(th), function(j) { u <- th; l <- th; u[j] <- u[j] + e; l[j] <- l[j] - e
      (o$gr(u) - o$gr(l)) / (2 * e) })
    a <- lapply(curv(th[io], z, "all"), function(m) m[oi, oi]); ex <- cv(th, "expected")
    cat(sprintf("p=%d identity check, relative error %.1e\n", p, norm(Hn - (2 * a$ai - ex + a$T)) / norm(Hn)))
  }
  cnt <- c(fn = 0, gr = 0, he = 0); the <- 0
  fn <- function(v) { cnt["fn"] <<- cnt["fn"] + 1; o$fn(v) }
  gr <- function(v) { cnt["gr"] <<- cnt["gr"] + 1; o$gr(v) }
  ctl <- list(eval.max = 4000, iter.max = 2000)
  for (kind in c("gradient only", "aihalf", "expected")) {
    he <- if (kind == "gradient only") NULL else function(v) {
      cnt["he"] <<- cnt["he"] + 1; t0 <- proc.time()[["elapsed"]]; h <- cv(v, kind)
      the <<- the + proc.time()[["elapsed"]] - t0; h }   # not system.time(): it runs gc() each call
    run <- function() { cnt[] <<- 0; the <<- 0; ans <<- nlminb(st, fn, gr, he, control = ctl) }
    ans <- NULL; sec <- med(run)
    add(p = p, seed = s, what = paste("nlminb", kind), sec = sec, it = ans$iterations, fn = cnt[["fn"]],
        gr = cnt[["gr"]], obj = ans$objective, conv = ans$convergence, se_sec = the)
  }
  cat("done p", p, "seed", s, "\n")
}
cat("RTIMING_DONE\n")
