## Issue 1831: where to put the lower limit of the nbinom1() dispersion.
##
## nbinom1() has Var(y) = mu * (1 + phi), so phi -> 0 is the Poisson limit.
## This script fits nbinom1() to Poisson data (phi = 0) and to overdispersed
## NB1 data, and tabulates how many trait fits each candidate cut-off flags.
## Three traits with means exp(-0.5), exp(1) and exp(3); no random effects
## (200 fits per cell), plus a block with latent(0 + trait | unit, d = 1)
## (60 fits per cell). 2640 fits, 7920 trait fits.
##
## Run on Totoro, 23 December 2026, 8 processes, 9.4 minutes:
##   Rscript --vanilla dev/1831-nb1-poisson-limit-threshold.R
##
## Result (7200 trait fits without random effects). "False flag" is a flagged
## trait whose likelihood-ratio statistic against Poisson exceeds 0.01; "missed"
## is an unflagged trait whose statistic is below 1e-4.
##
##   cut-off  flagged  false flags  missed  flagged, latent block (of 720)
##   1e-06      1396        0         72        211
##   1e-05      1431        0         37        219
##   1e-04      1463        0          7        222
##   1e-03      1486        0          0        222
##   1e-02      1578       34          0        229
##
## At 1e-3 the largest likelihood-ratio statistic among flagged traits was
## 0.0024. Flags at 1e-3 by true phi (no random effects, 600 trait fits each):
##   n = 50:   phi 0: 375, 0.1: 261, 0.5: 34, 2: 1
##   n = 200:  phi 0: 345, 0.1: 121, 0.5: 0,  2: 0
##   n = 1000: phi 0: 337, 0.1: 12,  0.5: 0,  2: 0
## The flags at phi = 0.1 and at n = 50 are fits whose dispersion truly
## collapsed (no gain over Poisson), not interior estimates.
## With a latent term the random effect can take up the overdispersion, so
## traits with a true dispersion of 0.5 to 2 are flagged fairly often: in the
## latent block (200 units) 28 of 60 fits of the high-mean trait at phi = 0.5,
## and 35 of 360 trait fits with phi of 0.5 or 2.
## Chosen cut-off: 1e-3 (check_gllvmTMB(phi_nbinom1_floor_thresh = )).

suppressPackageStartupMessages({library(gllvmTMB); library(parallel)})
one <- function(i, n, phi, latent) {
  set.seed(100000 * which(c(0, 0.1, 0.5, 2) == phi) + 1000 * match(n, c(50, 200, 1000)) + i + 5e6 * latent)
  tr <- c("a", "b", "c"); b <- c(-0.5, 1, 3)
  d <- expand.grid(unit = factor(seq_len(n)), trait = factor(tr))
  eta <- b[as.integer(d$trait)]
  if (latent) eta <- eta + c(0.5, 0.4, 0.3)[as.integer(d$trait)] * rnorm(n)[as.integer(d$unit)]
  mu <- exp(eta)
  d$value <- if (phi == 0) rpois(nrow(d), mu) else rnbinom(nrow(d), mu = mu, size = mu / phi)
  f <- if (latent) value ~ 0 + trait + latent(0 + trait | unit, d = 1, unique = FALSE) else value ~ 0 + trait
  fit <- tryCatch(suppressWarnings(suppressMessages(
    gllvmTMB(f, data = d, unit = "unit", trait = "trait", family = nbinom1()))), error = function(e) NULL)
  if (is.null(fit)) return(NULL)
  ph <- as.numeric(fit$report$phi_nbinom1)
  se <- tryCatch(summary(fit$sd_report, "fixed"), error = function(e) NULL)
  se_log <- if (is.null(se)) rep(NA, 3) else se[rownames(se) == "log_phi_nbinom1", 2]
  ## per-trait likelihood-ratio statistic against Poisson (no random effects only)
  lr <- rep(NA_real_, 3)
  if (!latent) for (t in 1:3) {
    y <- d$value[as.integer(d$trait) == t]; m <- exp(fit$opt$par[t])
    lr[t] <- 2 * (sum(dnbinom(y, mu = m, size = m / ph[t], log = TRUE)) - sum(dpois(y, mean(y), log = TRUE)))
  }
  data.frame(rep = i, n = n, phi_true = phi, latent = latent, trait = tr, phi_hat = ph,
             se_log_phi = se_log, lr_vs_poisson = lr,
             status = fit$fit_health$convergence_status, pd = isTRUE(fit$fit_health$pd_hessian),
             opt_conv = fit$opt$convergence)
}
grid <- rbind(expand.grid(n = c(50, 200, 1000), phi = c(0, 0.1, 0.5, 2), latent = FALSE, reps = 200),
              expand.grid(n = 200, phi = c(0, 0.1, 0.5, 2), latent = TRUE, reps = 60))
jobs <- do.call(rbind, lapply(seq_len(nrow(grid)), function(g) data.frame(i = seq_len(grid$reps[g]), n = grid$n[g], phi = grid$phi[g], latent = grid$latent[g])))
t0 <- Sys.time()
res <- mclapply(seq_len(nrow(jobs)), function(j) one(jobs$i[j], jobs$n[j], jobs$phi[j], jobs$latent[j]), mc.cores = 8, mc.preschedule = FALSE)
out <- do.call(rbind, res[!vapply(res, function(x) is.null(x) || inherits(x, "try-error"), logical(1))])
out_file <- file.path(tempdir(), "nb1-poisson-limit.rds"); saveRDS(out, out_file)
cat("fits:", nrow(out) / 3, "of", nrow(jobs), " minutes:", round(as.numeric(difftime(Sys.time(), t0, units = "mins")), 1), "\n")

## ---- Tabulate -------------------------------------------------------------
f <- out[!out$latent, ]; l <- out[out$latent, ]
print(do.call(rbind, lapply(c(1e-6, 1e-5, 1e-4, 1e-3, 1e-2), function(thr) data.frame(
  cutoff = thr,
  flagged = sum(f$phi_hat <= thr),
  false_flags = sum(f$phi_hat <= thr & f$lr_vs_poisson > 0.01),
  missed = sum(f$phi_hat > thr & f$lr_vs_poisson < 1e-4),
  flagged_latent = sum(l$phi_hat <= thr)))), row.names = FALSE)
cat("largest LR among traits at or below 1e-3:", max(f$lr_vs_poisson[f$phi_hat <= 1e-3]), "\n")
print(stats::xtabs(I(phi_hat <= 1e-3) ~ n + phi_true, data = f))
