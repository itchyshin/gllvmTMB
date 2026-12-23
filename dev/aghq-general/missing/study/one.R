## One fit. Args: sites, dataset, arm, search (0/1), output folder.
stopifnot(Sys.getenv("OMP_NUM_THREADS") == "1")
suppressMessages(library(gllvmTMB)); ns <- asNamespace("gllvmTMB")
a <- commandArgs(TRUE); n <- as.integer(a[1L]); rep <- as.integer(a[2L]); arm <- a[3L]; search <- a[4L] == "1"; out <- a[5L]
p <- 8L; d <- 2L; set.seed(8800000L + 1000L * (n / 100L) + rep)
beta <- c(0.8, runif(p - 1L, -1, 0.8)); L <- matrix(runif(p * d, 0.3, 0.9) * sample(c(-1, 1), p * d, TRUE), p); L[1L, 2L] <- 0
sd <- runif(p, 0.2, 0.6)
Y <- matrix(rpois(n * p, exp(rep(beta, each = n) + tcrossprod(matrix(rnorm(n * d), n), L) + matrix(rnorm(n * p), n) * rep(sd, each = n))), n)
U <- matrix(runif(n * p), n)   # the same uniforms in every arm
gone <- switch(arm, full = U < 0, r10 = U < 0.1, r30 = U < 0.3,
  dep = U < cbind(-1, matrix(ifelse(Y[, 1L] <= median(Y[, 1L]), 0.1, 0.8), n, p - 1L)),
  block = outer(seq_len(n) <= n / 2, 1:p %in% 7:8) == 1 | outer(seq_len(n) > n / 2, 1:p %in% 1:2) == 1,
  unseen = U < ifelse(Y == 0, 0.15, 0.5))
dat <- data.frame(y = as.vector(Y), trait = factor(rep(sprintf("t%d", 1:p), each = n)), site = factor(rep(seq_len(n), p)))[!as.vector(gone), ]
id <- sprintf("n%d-r%03d-%s", n, rep, arm); S <- tcrossprod(L) + diag(sd^2)
shared <- crossprod(!gone); row <- data.frame(id = id, n = n, rep = rep, arm = arm, status = "ok", converged = NA, agree = NA, spread = NA, nll = NA,
  err = NA, err_lap = NA, min_shared = min(shared[upper.tri(shared)]), min_nonzero = min(colSums(!gone & Y > 0)), missing = mean(gone), secs = NA, node_change = NA,
  best = NA, gap = NA, n_ok = NA, secs_search = NA, caution = FALSE, msg = "")
est <- NULL
grab <- function(fit) { q <- fit$opt$par; s <- exp(unname(q[names(q) == "theta_diag_B"])); list(b = unname(q[names(q) == "b_fix"]), S = unname(tcrossprod(fit$report$Lambda_B)) + diag(s^2)) }
f <- y ~ 0 + trait + latent(0 + trait | site, d = 2)
tryCatch({
  setTimeLimit(elapsed = 3600)
  t0 <- proc.time()[[3L]]
  fit <- withCallingHandlers(suppressMessages(gllvmTMB(f, dat, unit = "site", family = poisson(), control = gllvmTMBcontrol(aghq = 9L, aghq_ridge = Inf, se = FALSE))),
    warning = function(w) { if (inherits(w, "gllvmTMB_aghq_sparse_pairs")) row$caution <<- TRUE; invokeRestart("muffleWarning") })
  row$secs <- proc.time()[[3L]] - t0
  if (!isTRUE(fit$aghq$used)) stop(paste("refused:", fit$aghq$reason))
  stopifnot(fit$aghq$n_cells_missing == sum(gone))
  row$converged <- isTRUE(fit$aghq$converged); row$agree <- as.character(fit$aghq$starts_agree); row$spread <- fit$aghq$start_spread
  row$nll <- fit$opt$objective; row$node_change <- fit$aghq$node_change
  g <- grab(fit); row$err <- sqrt(sum((g$S - S)^2))
  setTimeLimit(elapsed = Inf)
  lap <- tryCatch(grab(suppressWarnings(suppressMessages(gllvmTMB(f, dat, unit = "site", family = poisson(), control = gllvmTMBcontrol(se = FALSE))))), error = function(e) NULL)
  if (!is.null(lap)) row$err_lap <- sqrt(sum((lap$S - S)^2))
  est <- data.frame(id = id, trait = 1:p, beta = beta, var = diag(S), b = g$b, v = diag(g$S), b_lap = if (is.null(lap)) NA else lap$b, v_lap = if (is.null(lap)) NA else diag(lap$S))
  if (search) {
    par <- fit$opt$par; dg <- names(par) == "theta_diag_B"; par[dg] <- exp(par[dg])
    P <- ns$.aghq_nested_problem(fit$tmb_data, names(par), d, 9L, ns$.aghq_nested_kernel_for(2L, 0L))
    here <- P$evaluate(par)$value; t1 <- proc.time()[[3L]]; set.seed(660000L + rep); v <- rep(NA_real_, 20L)
    for (i in 1:20) { st <- par; st[P$loading] <- rnorm(length(P$loading), 0, if (i <= 14) 0.6 else 1.2); st[P$diagonal] <- runif(p, 0.1, 0.8)
      o <- tryCatch(ns$.aghq_nested_from_start(P, st, 1e-6), error = function(e) NULL); if (!is.null(o)) v[i] <- o$value }
    row$secs_search <- proc.time()[[3L]] - t1; row$n_ok <- sum(is.finite(v)); row$best <- min(v, na.rm = TRUE); row$gap <- here - row$best
  }
}, error = function(e) { row$status <<- "error"; row$msg <<- substr(gsub("[,\n\"]", " ", conditionMessage(e)), 1, 200) })
if (!is.null(est)) write.csv(est, file.path(out, paste0(id, ".est.csv")), row.names = FALSE)
write.csv(row, file.path(out, paste0(id, ".row.csv")), row.names = FALSE)
