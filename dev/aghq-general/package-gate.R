## Gate G4 again, through the installed package instead of the prototype: the
## same 20 panels, fitted by gllvmTMB(aghq = k), against the saved independent
## optimum (gate-rerun.csv, direct integration on a 201 by 301 grid).
## Bound fixed before running, as in G4: |gap| <= 1e-3 on at least 18 of 20.
here <- dirname(sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE)[1L]))
stopifnot(Sys.getenv("OMP_NUM_THREADS") == "1", Sys.getenv("OPENBLAS_NUM_THREADS") == "1")
suppressMessages(library(gllvmTMB)); source(file.path(here, "tiny-fits-functions.R"))
ref <- read.csv(file.path(here, "gate-rerun.csv"))
one <- function(id, k) {
  Y <- sim_panel(100L + id, 40L, 5L)$Y
  dat <- data.frame(y = as.vector(Y), site = factor(rep(1:40, 5)), trait = factor(rep(sprintf("t%d", 1:5), each = 40)))
  fit <- tryCatch(suppressWarnings(suppressMessages(gllvmTMB(y ~ 0 + trait + latent(0 + trait | site, d = 2), dat,
    unit = "site", family = poisson(), control = gllvmTMBcontrol(aghq = k, aghq_ridge = Inf, se = FALSE)))), error = identity)
  if (inherits(fit, "error")) return(data.frame(id = id, k = k, used = NA, converged = NA, ll = NA, gap = NA, grad = NA, msg = conditionMessage(fit)))
  ll <- as.numeric(logLik(fit))
  data.frame(id = id, k = k, used = isTRUE(fit$aghq$used), converged = isTRUE(fit$aghq$converged), ll = ll,
             gap = ll - ref$ll_ref[ref$id == id], grad = fit$aghq$grad_max %||% NA, msg = "")
}
`%||%` <- function(a, b) if (is.null(a)) b else a
J <- expand.grid(id = 1:20, k = c(9L, 15L))
A <- do.call(rbind, parallel::mclapply(seq_len(nrow(J)), function(i) one(J$id[i], J$k[i]), mc.cores = as.integer(commandArgs(TRUE)[1L]), mc.preschedule = FALSE))
write.csv(A, file.path(here, "package-gate.csv"), row.names = FALSE); print(A, digits = 4)
