Sys.setenv(OPENBLAS_NUM_THREADS = "1")
source("common.R")
sci <- function(x) format(x, digits = 3, scientific = TRUE)
cat("==== SPIKE RUN", format(Sys.time()), "====\n")
d <- sim(40, 5); Y <- d$Y; p <- 5
par_true <- pack(d$beta, d$Lam, d$sd)
set.seed(2); par0 <- par_true + rnorm(length(par_true), 0, 0.03)
cat("n=40 p=5; mean(Y)=", mean(Y), " max(Y)=", max(Y), "\n")
cat("par0 (point near truth):", round(par0, 3), "\n\n")

cat("---- (a) value agreement at par0 ----\n")
u0 <- unpack(par0, p)
dir <- sum(direct(Y, u0$beta, u0$Lam, u0$sd))
cat("direct (GL reference) loglik:", format(dir, digits = 15), "\n")
Rn <- list(); modes <- list()
for (k in c(9, 15)) {
  r <- nested(Y, u0$beta, u0$Lam, u0$sd, k, k); Rn[[as.character(k)]] <- r$loglik; modes[[as.character(k)]] <- r$mode
  cat(sprintf("R nested ko=ki=%d: %s  (minus direct: %s)\n", k, format(r$loglik, digits = 15), sci(r$loglik - dir)))
}
for (k in c(9, 15)) {
  z0 <- modes[[as.character(k)]]
  ob <- mk(Y, k, k, 12, 12, z0, par0)
  v <- -ob$fn(par0)
  cat(sprintf("TMB ko=ki=%d (m_out=12,m_in=12, converged z0): %s  (minus R nested: %s, minus direct: %s)\n",
              k, format(v, digits = 15), sci(v - Rn[[as.character(k)]]), sci(v - dir)))
}

cat("\n---- (b) exact-gradient check at par0, ko=ki=9 ----\n")
z0 <- modes[["9"]]
ob <- mk(Y, 9, 9, 12, 12, z0, par0)
gT <- -as.numeric(ob$gr(par0))   # gradient of loglik
t_cd <- system.time(gC <- cdgrad(function(x) Rnested(x, Y, 9, 9), par0))
cat("central-difference (Richardson, h=1e-5) of R nested(): ", round(t_cd[3], 1), "s\n")
cat("gradient scale max|g_cd|:", sci(max(abs(gC))), " mean|g_cd|:", sci(mean(abs(gC))), "\n")
cat("TMB gr vs CD:  max abs diff =", sci(max(abs(gT - gC))), "\n")
u <- unpack(par0, p); rg <- nested(Y, u$beta, u$Lam, u$sd, 9, 9, grad = TRUE)$grad
gF <- c(rg$beta, rg$Lam[, 1], rg$Lam[-1, 2], rg$sd)
cat("cheap Fisher gradient vs CD: max abs diff =", sci(max(abs(gF - gC))), "\n")
cat("TMB gr vs cheap Fisher: max abs diff =", sci(max(abs(gT - gF))), "\n")
print(round(rbind(CD = gC, TMB = gT, Fisher = gF), 4))

cat("\n---- (c) dependence on warm start and step counts (ko=ki=9) ----\n")
zc <- modes[["9"]]; ref <- Rn[["9"]]
grid <- expand.grid(m_in = c(4, 8, 12), m_out = c(2, 4, 8, 12, 16))
res <- do.call(rbind, lapply(seq_len(nrow(grid)), function(r) {
  mo <- grid$m_out[r]; mi <- grid$m_in[r]
  o0 <- mk(Y, 9, 9, mo, mi, matrix(0, 40, 2), par0)
  o1 <- mk(Y, 9, 9, mo, mi, zc, par0)
  f0 <- -o0$fn(par0); f1 <- -o1$fn(par0)
  g0 <- -as.numeric(o0$gr(par0)); g1 <- -as.numeric(o1$gr(par0))
  data.frame(m_in = mi, m_out = mo, f_z0zero = f0, f_zconv = f1,
             dF_warm = abs(f0 - f1), dG_warm = max(abs(g0 - g1)),
             F_minus_Rnested = f1 - ref, gradTMB_minus_CD = max(abs(g1 - gC)))
}))
op <- options(width = 200); print(res, digits = 4); options(op)
cat("\nsmallest m_out per m_in with dF_warm < 1e-10:\n")
for (mi in c(4, 8, 12)) { s <- res[res$m_in == mi & res$dF_warm < 1e-10, ]
  cat(" m_in =", mi, ": ", if (nrow(s)) min(s$m_out) else "none up to 16", "\n") }
saveRDS(list(par0 = par0, modes = modes, gC = gC), "state.rds")

rss_mb <- function() as.numeric(system(paste("ps -o rss= -p", Sys.getpid()), intern = TRUE)) / 1024
tape_report <- function(label, n, ko, m_out, m_in, par_src, seed = 1) {
  dd <- if (n == 40) d else sim(n, 5, seed); YY <- dd$Y
  pr <- if (n == 40) par0 else pack(dd$beta, dd$Lam, dd$sd)
  uu <- unpack(pr, 5)
  zc_ <- nested(YY, uu$beta, uu$Lam, uu$sd, ko, ko)$mode
  t_mk <- system.time(ob <- mk(YY, ko, ko, m_out, m_in, zc_, pr))[3]
  t_f1 <- system.time(f1 <- ob$fn(pr))[3]            # first call (taping happens in MakeADFun; this is a forward sweep)
  t_f <- system.time(for (i in 1:3) ob$fn(pr))[3] / 3
  t_g <- system.time(for (i in 1:3) ob$gr(pr))[3] / 3
  t_rt <- system.time(ob$env$retape())[3]
  info <- .Call("InfoADFunObject", ob$env$ADFun$ptr, PACKAGE = "nested_pois2")
  cat(sprintf("%-28s n=%d ko=ki=%d m_out=%d m_in=%d | MakeADFun(tape) %.2fs | fn %.3fs | gr %.3fs | retape %.2fs | tape ops %d, tape mem %.1f MB (peak memory measured separately in mem-*.log)\n",
              label, n, ko, m_out, m_in, t_mk, t_f, t_g, t_rt, info$size_var, info$Memory / 2^20))
  invisible(ob)
}
cat("\n---- (d) tape size and time, n=40, p=5 ----\n")
for (cfg in list(c(9, 4, 4), c(9, 4, 8), c(9, 6, 8), c(9, 8, 8), c(15, 4, 8)))
  tape_report("d", 40, cfg[1], cfg[2], cfg[3])
cat("\n---- (d2) R reference cost at n=40 ko=ki=9 (value only, converges all modes) ----\n")
print(system.time(for (i in 1:3) nested(Y, u0$beta, u0$Lam, u0$sd, 9, 9)) / 3)

cat("\n---- (e) n=200, p=5, ko=ki=9 ----\n")
for (cfg in list(c(9, 4, 8), c(9, 6, 8)))
  tape_report("e", 200, cfg[1], cfg[2], cfg[3])
d200 <- sim(200, 5); u2 <- unpack(pack(d200$beta, d200$Lam, d200$sd), 5)
cat("R reference nested() n=200 ko=ki=9 value (s):\n")
print(system.time(for (i in 1:3) nested(d200$Y, u2$beta, u2$Lam, u2$sd, 9, 9)) / 3)

cat("\n---- (f) full fit, n=40, nlminb with TMB gradient, ko=ki=9, m_out=6, m_in=8 ----\n")
set.seed(3); parS <- par_true + rnorm(length(par_true), 0, 0.05)
uS <- unpack(parS, p); zS <- nested(Y, uS$beta, uS$Lam, uS$sd, 9, 9)$mode
ofit <- mk(Y, 9, 9, 6, 8, zS, parS)
lo <- c(rep(-Inf, 3 * p - 1), rep(1e-3, p))
tf <- system.time(fit <- nlminb(parS, ofit$fn, ofit$gr, lower = lo))
cat("nlminb: convergence", fit$convergence, "| iterations", fit$iterations, "| fn evals", fit$evaluations[["function"]],
    "| gr evals", fit$evaluations[["gradient"]], "| time", round(tf[3], 1), "s | message:", fit$message, "\n")
cat("final objective (neg loglik):", format(fit$objective, digits = 12), "\n")
cat("TMB gradient at solution, max abs:", sci(max(abs(ofit$gr(fit$par)))), "\n")
cat("start loglik was", format(-ofit$fn(parS), digits = 10), "\n")
gS <- cdgrad(function(x) Rnested(x, Y, 9, 9), fit$par)
cat("R nested() central-difference gradient at solution: max abs =", sci(max(abs(gS))), "\n")
cat("R nested() loglik at solution:", format(Rnested(fit$par, Y, 9, 9), digits = 12), "\n")
cat("solution:", round(fit$par, 3), "\n")
cat("truth:   ", round(par_true, 3), "\n")
