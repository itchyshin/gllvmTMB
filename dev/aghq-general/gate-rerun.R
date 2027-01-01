## K2 again with an adequate reference grid (201 by 301; the first run used
## 71 by 101). Same panels, thresholds and counts as fixed in LOOP/GOAL.md.
## The fine-grid optimiser starts from the coarse-grid optimum, which never
## saw the nested rule, and from the nested optimum; the better one is kept.
here <- dirname(sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE)[1L]))
source(file.path(here, "rank2-poisson-functions.R")); source(file.path(here, "tiny-fits-functions.R"))
stopifnot(Sys.getenv("OMP_NUM_THREADS") == "1", Sys.getenv("OPENBLAS_NUM_THREADS") == "1")
dir.create(file.path(here, "rerun"), showWarnings = FALSE)
best <- function(L) L[[which.min(vapply(L, `[[`, 1, "value"))]]
invisible(parallel::mclapply(1:20, function(id) {
  r <- tryCatch({
    d <- sim_panel(100L + id, 40L, 5L); st <- starts(d$Y, id)
    N <- best(lapply(st, fit_nested, Y = d$Y, k = 9L))
    C <- best(lapply(st, fit_direct, S = direct_setup(d$Y)))
    S <- direct_setup(d$Y, 201L, 301L)
    R1 <- fit_direct(C$par, S); R2 <- fit_direct(N$par, S); R <- best(list(R1, R2))
    data.frame(id = id, ll_nested = -N$value, ll_ref = -R$value, gap = R$value - N$value,
               ref_from_coarse = R1$value - R$value, ref_from_nested = R2$value - R$value,
               grad_max = N$grad_max, grad_ref = R$grad_max, boundary_drop = N$boundary_drop,
               n_boundary = N$n_boundary, sigma_diff = max(abs(sigma_of(N$par, 5L) - sigma_of(R$par, 5L))), msg = "")
  }, error = function(e) data.frame(id = id, ll_nested = NA, ll_ref = NA, gap = NA, ref_from_coarse = NA, ref_from_nested = NA,
      grad_max = NA, grad_ref = NA, boundary_drop = NA, n_boundary = NA, sigma_diff = NA, msg = conditionMessage(e)))
  saveRDS(r, file.path(here, "rerun", sprintf("rerun-%02d.rds", id)))
}, mc.cores = 20L, mc.preschedule = FALSE))
L <- lapply(list.files(file.path(here, "rerun"), full.names = TRUE), readRDS)
write.csv(do.call(rbind, L), file.path(here, "gate-rerun.csv"), row.names = FALSE)
