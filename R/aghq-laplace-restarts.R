## An automatic AGHQ refit starts by solving the same Laplace problem a
## second time (#2049). Keep restart results for this one public call only.
## The refit still constructs its own TMB object, re-evaluates candidates,
## selects the winning restart and runs the full quadrature optimisation.
.gllvmTMB_aghq_restart_runner <- function(run, cache, obj, control, d_B,
                                          estimator, engine) {
  force(run)
  if (is.null(cache) || !isTRUE(d_B == 3L) ||
      !identical(engine, "tmb") || !identical(estimator, "ml") ||
      !identical(control$optimizer, "nlminb") ||
      isTRUE(control$optimizer_diagnostics) || isTRUE(control$verbose) ||
      !identical(unique(names(obj$env$par)[obj$env$random]), "z_B") ||
      !all(obj$env$data$family_id_vec == 1L & obj$env$data$link_id_vec == 0L)) {
    return(run)
  }

  refit <- identical(control$aghq, 9L)
  if (!refit && !isFALSE(control$aghq)) return(run)
  control$aghq <- NULL
  input <- list(data = obj$env$data, parameters = obj$env$parameters,
                map = obj$env$map, random = obj$env$random,
                inner = obj$env$inner.control, control = control)
  if (refit) {
    if (!identical(cache$input, input)) return(run)
  } else {
    cache$input <- input
    cache$starts <- list()
  }

  ## TMB warms the conditional mode from last.par.best. Comparing only
  ## the fixed start can silently change the solution on a flat likelihood.
  ## Copy numeric state, never the tape or its external pointers.
  state <- function() {
    mget(c("last.par", "last.par.best", "last.par.ok", "last.par1",
           "last.par2", "value.best"), envir = obj$env, ifnotfound = list(NULL))
  }
  i <- 0L
  function(par_init, .ridge_tau = NULL) {
    i <<- i + 1L
    key <- as.character(i)
    before <- list(par = par_init, ridge = .ridge_tau, state = state())
    if (refit) {
      saved <- cache$starts[[key]]
      if (identical(before, saved$before)) {
        list2env(saved$after, envir = obj$env)
        return(saved$opt)
      }
    }
    opt <- run(par_init, .ridge_tau = .ridge_tau)
    if (!refit) {
      cache$starts[[key]] <- list(before = before, after = state(), opt = opt)
    }
    opt
  }
}
