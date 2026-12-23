## One step for one dataset. Usage: one.R <setting> <replicate> <fit-current|fit-wide|restart> <folder>
stopifnot(Sys.getenv("OMP_NUM_THREADS") == "1", Sys.getenv("OPENBLAS_NUM_THREADS") == "1")
suppressMessages(library(gllvmTMB)); ns <- asNamespace("gllvmTMB")
a <- commandArgs(TRUE); setting <- as.integer(a[1L]); rep <- as.integer(a[2L]); step <- a[3L]; out <- a[4L]
file <- function(s) file.path(out, sprintf("s%d-r%03d-%s.rds", setting, rep, s))
binomial_data <- setting > 3L; true_sd <- c(0, 0.1, 0.5)[(setting - 1L) %% 3L + 1L]; p <- 8L; n <- 100L; d <- 2L
## The same loadings and intercepts in the three settings of a family.
set.seed(8100L + binomial_data); L <- matrix(runif(p * d, 0.4, 0.9), p); L[, 2L] <- L[, 2L] * rep_len(c(1, -1), p); L[1L, 2L] <- 0
beta <- if (binomial_data) runif(p, -0.8, 0.8) else runif(p, -1.8, -1.2)
set.seed(810000L + 1000L * setting + rep)
eta <- rep(beta, each = n) + as.vector(tcrossprod(matrix(rnorm(n * d), n), L)) + rnorm(n * p) * true_sd
dat <- data.frame(trait = factor(rep(sprintf("t%02d", seq_len(p)), each = n)), site = factor(rep(seq_len(n), p)), size = 2)
dat$y <- if (binomial_data) rbinom(n * p, 2, plogis(eta)) else rpois(n * p, exp(eta))
widen <- function() {   # the tested change: one number in one function
  f <- ns$.aghq_nested_fit; b <- deparse(f, width.cutoff = 500L); hit <- grep("if (any(fit$par[diagonal] < 1e-04))", b, fixed = TRUE)
  stopifnot(length(hit) == 1L); b[hit] <- sub("1e-04", "0.01", b[hit], fixed = TRUE)
  g <- eval(parse(text = b)); environment(g) <- ns; utils::assignInNamespace(".aghq_nested_fit", g, ns = "gllvmTMB") }
if (step != "restart") {
  if (step == "fit-wide") widen()
  f <- if (binomial_data) cbind(y, size - y) ~ 0 + trait + latent(0 + trait | site, d = 2) else y ~ 0 + trait + latent(0 + trait | site, d = 2)
  t0 <- proc.time()[[3L]]
  fit <- suppressWarnings(suppressMessages(gllvmTMB(f, dat, unit = "site", family = if (binomial_data) binomial() else poisson(),
    control = gllvmTMBcontrol(aghq = 9L, aghq_ridge = Inf, se = FALSE))))
  secs <- proc.time()[[3L]] - t0; stopifnot(isTRUE(fit$aghq$used))
  par <- fit$opt$par; s <- names(par) == "theta_diag_B"; par[s] <- exp(par[s])
  value <- function(k) ns$.aghq_nested_problem(fit$tmb_data, names(par), d, k, ns$.aghq_nested_kernel_for(fit$tmb_data$family_id_vec, fit$tmb_data$link_id_vec))$evaluate(par)$value
  saveRDS(list(par = par, value9 = value(9L), value15 = value(15L), converged = isTRUE(fit$aghq$converged), agree = fit$aghq$starts_agree,
               spread = fit$aghq$start_spread, seconds = secs, data = if (step == "fit-current") fit$tmb_data), file(step))
} else {
  fit <- readRDS(file("fit-current")); par <- fit$par
  P <- ns$.aghq_nested_problem(fit$data, names(par), d, 9L, ns$.aghq_nested_kernel_for(fit$data$family_id_vec, fit$data$link_id_vec))
  go <- function(s) ns$.aghq_nested_optimise(P, s, 1e-6); u <- P$diagonal
  set.seed(910000L + 1000L * setting + rep)
  saveRDS(do.call(rbind, lapply(1:3, function(i) {
    s <- par; s[P$loading] <- rnorm(length(P$loading), 0, 0.6); s[u] <- runif(p, 0.1, 0.8)
    o <- go(s); if (is.null(o)) return(data.frame(start = i, plain = NA, current = NA, wide = NA, smallest = NA))
    l <- o$par; l[u] <- pmax(l[u], 0.15); m <- min(o$par[u]); b <- if (m < 0.01) go(l); b <- if (is.null(b)) o$value else min(o$value, b$value)
    data.frame(start = i, plain = o$value, current = if (m < 1e-4) b else o$value, wide = b,
               smallest = paste(signif(sort(o$par[u])[1:3], 3), collapse = " ")) })), file(step))
  ## Direct test: start with one SD placed just above zero and everything else at the fit.
  pick <- utils::head(u[par[u] > 0.05], 3L)
  saveRDS(do.call(rbind, lapply(pick, function(j) do.call(rbind, lapply(c(2e-4, 1e-3, 5e-3, 0.02), function(v) {
    s <- par; s[j] <- v; o <- go(s); if (is.null(o)) return(data.frame(sd = j, from = v, plain = NA, end = NA, current = NA, wide = NA))
    m <- min(o$par[u]); l <- o$par; l[u] <- pmax(l[u], 0.15); b <- if (m < 0.01) go(l); b <- if (is.null(b)) o$value else min(o$value, b$value)
    data.frame(sd = j, from = v, plain = o$value, end = o$par[j], current = if (m < 1e-4) b else o$value, wide = b) })))), file("stuck"))
}
