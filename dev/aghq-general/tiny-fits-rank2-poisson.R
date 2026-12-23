## Tiny-panel gate for the general AGHQ plan (gates G1, G4 to G7; rules K1, K2,
## K5, K7). Usage: Rscript --vanilla tiny-fits-rank2-poisson.R <mode> <cores>
## mode = pilot (one panel, timed) | fixtures | gate | timing
here <- dirname(sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE)[1L]))
source(file.path(here, "rank2-poisson-functions.R"))
source(file.path(here, "tiny-fits-functions.R"))
arg <- commandArgs(TRUE); mode <- arg[1L]; cores <- as.integer(arg[2L])
out <- function(x, f) write.csv(x, file.path(here, f), row.names = FALSE)
safe <- function(expr) tryCatch(expr, error = function(e) list(error = conditionMessage(e)))

one_panel <- function(id, n = 40L, p = 5L, k = 9L, ...) {
  d <- sim_panel(100L + id, n, p, ...)
  st <- starts(d$Y, id); S <- direct_setup(d$Y)
  N <- lapply(st, function(s) safe(fit_nested(s, d$Y, k)))
  t0 <- proc.time()[[3L]]
  D <- lapply(st, function(s) safe(fit_direct(s, S)))
  t_dir <- proc.time()[[3L]] - t0
  val <- function(L) vapply(L, function(x) if (is.null(x$value)) NA_real_ else x$value, 1)
  vn <- val(N); vd <- val(D)
  if (all(is.na(vn)) || all(is.na(vd)))
    return(data.frame(id = id, status = "error", msg = paste(unlist(c(lapply(N, `[[`, "error"), lapply(D, `[[`, "error"))), collapse = " | ")))
  b <- N[[which.min(vn)]]; r <- D[[which.min(vd)]]
  ## fixed parameters: judge the nested optimum on the reference integral
  at_ref <- direct_vg(b$par, S)$value
  ## node order: refit at 11 and 15 from the 9-node optimum
  up <- vapply(c(11L, 15L), function(m) {
    o <- safe(run_lbfgs(b$par, function(x) nested_fn(x, d$Y, m),
                        function(x) nested_gr(x, d$Y, m), p, factr = 1e4))
    if (is.null(o$value)) NA_real_ else o$value }, 1)
  Sn <- sigma_of(b$par, p); Sd <- sigma_of(r$par, p)
  data.frame(id = id, status = "ok", ll_nested = -b$value, ll_direct = -r$value,
             gap = r$value - b$value, quad_err = at_ref - b$value,
             grad_cheap = b$grad_cheap, grad_max = b$grad_max,
             boundary_drop = b$boundary_drop, n_boundary = b$n_boundary,
             grad_direct = r$grad_max, n_boundary_direct = sum(tail(r$par, p) < 1e-4),
             polish_gain = b$value_cheap - b$value,
             ll11 = -up[1L], ll15 = -up[2L],
             start_spread_nested = max(vn, na.rm = TRUE) - min(vn, na.rm = TRUE),
             start_spread_direct = max(vd, na.rm = TRUE) - min(vd, na.rm = TRUE),
             starts_failed = sum(is.na(vn)), sigma_diff = max(abs(Sn - Sd)),
             max_loading = max(abs(unpack(b$par, p)$Lam)),
             t_cheap = b$t_cheap, t_polish = b$t_polish, t_direct4 = t_dir)
}
rb <- function(L) { nm <- unique(unlist(lapply(L, names)))
  do.call(rbind, lapply(L, function(x) { x[setdiff(nm, names(x))] <- NA; x[nm] })) }

if (mode == "pilot") {
  d <- sim_panel(101L, 40L, 5L); S <- direct_setup(d$Y); th <- starts(d$Y, 1L)[[1L]]
  v <- direct_vg(th, S); e <- cd_grad(th, function(x) direct_vg(x, S)$value, 1e-5)
  cat("reference gradient error", max(abs(v$grad - e)), "\n")
  S2 <- direct_setup(d$Y, 101L, 151L, 8, 9)
  cat("reference grid change", direct_vg(th, S2)$value - v$value, "\n")
  cat("direct eval s", system.time(direct_vg(th, S))[[3L]], "\n")
  cat("nested value+grad s", system.time({nested_fn(th, d$Y, 9L); nested_gr(th, d$Y, 9L)})[[3L]], "\n")
  tt <- system.time(b <- fit_nested(th, d$Y, 9L))[[3L]]
  cat("one nested fit s", tt, "ll", -b$value, "grad cheap", b$grad_cheap, "after polish", b$grad_max, "\n")
  tt <- system.time(r <- fit_direct(th, S))[[3L]]
  cat("one direct fit s", tt, "ll", -r$value, "grad", r$grad_max, "\n")
} else if (mode == "fixtures") {
  L <- parallel::mclapply(1:20, function(id) {
    d <- sim_panel(500L + id, 6L, 5L)
    if (id %% 4L == 0L) d$sd[sample(5L, 2L)] <- 0
    d$Y[1L, ] <- 0
    ref <- sum(direct(d$Y, d$beta, d$Lam, d$sd))
    v <- vapply(c(9L, 11L, 15L), function(k) nested(d$Y, d$beta, d$Lam, d$sd, k, k)$loglik, 1) - ref
    data.frame(id = id, k9 = v[1L], k11 = v[2L], k15 = v[3L])
  }, mc.cores = cores)
  out(do.call(rbind, L), "tiny-fixtures.csv")
} else if (mode == "gate") {
  L <- parallel::mclapply(1:20, function(id) {
    r <- safe(one_panel(id))
    ## Saved as each panel ends, so one slow panel cannot hold back the rest.
    dir.create(file.path(here, "panels"), showWarnings = FALSE)
    saveRDS(r, file.path(here, "panels", sprintf("panel-%02d.rds", id)))
    r
  }, mc.cores = cores, mc.preschedule = FALSE)
  L <- lapply(seq_along(L), function(i) if (is.data.frame(L[[i]])) L[[i]] else
    data.frame(id = i, status = "error", msg = paste(unlist(L[[i]]), collapse = " ")))
  out(rb(L), "tiny-fits-results.csv")
} else if (mode == "timing") {
  L <- parallel::mclapply(1:10, function(id) {
    d <- sim_panel(900L + id, 200L, 5L)
    f <- safe(fit_nested(starts(d$Y, id)[[1L]], d$Y, 9L))
    if (is.null(f$value)) return(data.frame(id = id, status = "error"))
    data.frame(id = id, status = "ok", t_cheap = f$t_cheap, t_polish = f$t_polish,
               grad_cheap = f$grad_cheap, grad_max = f$grad_max, n_boundary = f$n_boundary)
  }, mc.cores = cores, mc.preschedule = FALSE)
  out(rb(L), "tiny-timing.csv")
}
