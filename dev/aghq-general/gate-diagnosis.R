## Why did K2 fire? At each panel's nested optimum, refine each integral on its
## own terms. The one whose value moves is the one that was inaccurate.
here <- dirname(sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE)[1L]))
source(file.path(here, "rank2-poisson-functions.R")); source(file.path(here, "tiny-fits-functions.R"))
L <- parallel::mclapply(1:20, function(id) tryCatch({
  d <- sim_panel(100L + id, 40L, 5L)
  F <- lapply(starts(d$Y, id), function(s) run_lbfgs(s, function(x) nested_fn(x, d$Y, 9L), function(x) nested_gr(x, d$Y, 9L), 5L, 1e4))
  th <- F[[which.min(vapply(F, `[[`, 1, "value"))]]$par
  v <- c(vapply(c(9L, 15L, 25L), function(k) nested_fn(th, d$Y, k), 1),
         direct_vg(th, direct_setup(d$Y))$value,
         direct_vg(th, direct_setup(d$Y, 141L, 201L))$value,
         direct_vg(th, direct_setup(d$Y, 241L, 401L))$value)
  r <- data.frame(id = id, max_count = max(d$Y), min_sd = min(th[15:19]), n9 = v[1] - v[3], n15 = v[2] - v[3],
             ref71 = v[4] - v[6], ref141 = v[5] - v[6], nested25_minus_ref241 = v[3] - v[6])
  saveRDS(r, file.path(here, sprintf("diag-%02d.rds", id))); r
}, error = function(e) data.frame(id = id, max_count = NA, min_sd = NA, n9 = NA, n15 = NA, ref71 = NA, ref141 = NA, nested25_minus_ref241 = NA)), mc.cores = 10L, mc.preschedule = FALSE)
write.csv(do.call(rbind, L), file.path(here, "gate-diagnosis.csv"), row.names = FALSE)
