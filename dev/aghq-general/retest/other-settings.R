stopifnot(Sys.getenv("OMP_NUM_THREADS") == "1")
suppressMessages(library(gllvmTMB)); ns <- asNamespace("gllvmTMB")
a <- commandArgs(TRUE); s <- as.integer(a[1L]); rep <- as.integer(a[2L]); out <- a[3L]
spec <- list(
 `1`=list(n=40, p=5, d=2, fam="pois", trials=0, lsd=NA, sd=0.3),
 `2`=list(n=60, p=12, d=2, fam="pois", trials=0, lsd=NA, sd=0.3),
 `3`=list(n=100, p=8, d=2, fam="bin", trials=2, lsd=1.2, sd=0.3),
 `4`=list(n=300, p=8, d=2, fam="pois", trials=0, lsd=NA, sd=0.3),
 `5`=list(n=100, p=8, d=2, fam="bin", trials=5, lsd=NA, sd=0.3),
 `6`=list(n=100, p=8, d=1, fam="bin", trials=5, lsd=NA, sd=0.3),
 `7`=list(n=100, p=8, d=2, fam="pois", trials=0, lsd=NA, sd=0.3, rich=TRUE))[[as.character(s)]]
n <- spec$n; p <- spec$p; d <- spec$d; bin <- spec$fam == "bin"
set.seed(7770000L + 1000L * s + rep)
L <- if (!is.na(spec$lsd)) matrix(rnorm(p * d, 0, spec$lsd), p) else matrix(runif(p * d, 0.4, 0.9) * sample(c(-1, 1), p * d, TRUE), p)
if (d > 1) L[upper.tri(L)] <- 0
beta <- if (bin) runif(p, -0.8, 0.8) else if (isTRUE(spec$rich)) runif(p, 0.6, 1.6) else runif(p, -1.2, -0.2)
eta <- rep(beta, each = n) + as.vector(tcrossprod(matrix(rnorm(n * d), n), L)) + rnorm(n * p) * spec$sd
dat <- data.frame(trait = factor(rep(sprintf("t%02d", seq_len(p)), each = n)), site = factor(rep(seq_len(n), p)), size = spec$trials)
dat$y <- if (bin) rbinom(n * p, spec$trials, plogis(eta)) else rpois(n * p, exp(eta))
f <- if (bin) as.formula(sprintf("cbind(y, size - y) ~ 0 + trait + latent(0 + trait | site, d = %d)", d)) else as.formula(sprintf("y ~ 0 + trait + latent(0 + trait | site, d = %d)", d))
id <- sprintf("s%d-r%03d", s, rep)
row <- data.frame(id = id, setting = s, rep = rep, status = "ok", converged = NA, agree = NA, spread = NA, fit9 = NA, best_other = NA, gap = NA, miss = NA, n_ok_starts = NA, secs_fit = NA, secs_starts = NA, msg = "")
res <- tryCatch({
  t0 <- proc.time()[[3L]]
  fit <- suppressWarnings(suppressMessages(gllvmTMB(f, dat, unit = "site", family = if (bin) binomial() else poisson(),
    control = gllvmTMBcontrol(aghq = 9L, aghq_ridge = Inf, se = FALSE))))
  row$secs_fit <- proc.time()[[3L]] - t0
  if (!isTRUE(fit$aghq$used)) stop("aghq not used")
  row$converged <- isTRUE(fit$aghq$converged); row$agree <- as.character(fit$aghq$starts_agree); row$spread <- fit$aghq$start_spread
  par <- fit$opt$par; sl <- names(par) == "theta_diag_B"; par[sl] <- exp(par[sl])
  P <- ns$.aghq_nested_problem(fit$tmb_data, names(par), d, 9L, ns$.aghq_nested_kernel_for(fit$tmb_data$family_id_vec, fit$tmb_data$link_id_vec))
  row$fit9 <- P$evaluate(par)$value
  t1 <- proc.time()[[3L]]; set.seed(990000L + 1000L * s + rep); vals <- rep(NA_real_, 15L)
  for (i in 1:15) { st <- par; sc <- if (i <= 10) 0.6 else 1.2
    st[P$loading] <- rnorm(length(P$loading), 0, sc); st[P$diagonal] <- runif(length(P$diagonal), 0.1, 0.8)
    o <- tryCatch(ns$.aghq_nested_from_start(P, st, 1e-6), error = function(e) NULL); if (!is.null(o)) vals[i] <- o$value }
  row$secs_starts <- proc.time()[[3L]] - t1; row$n_ok_starts <- sum(is.finite(vals))
  if (any(is.finite(vals))) { row$best_other <- min(vals, na.rm = TRUE); row$gap <- row$fit9 - row$best_other; row$miss <- row$gap > 1e-4 }
}, error = function(e) { row$status <<- "error"; row$msg <<- substr(gsub("[,\n]", " ", conditionMessage(e)), 1, 150) })
write.csv(row, file.path(out, paste0(id, ".csv")), row.names = FALSE)
