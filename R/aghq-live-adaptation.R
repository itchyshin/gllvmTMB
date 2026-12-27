## Score backtracking trials and recovery probes on the same DATA_UPDATE
## tape (#2049). Make it lazily and keep it local to one adaptation start.
.gllvmTMB_aghq_probes <- function(obj_try, obj_lap, tmb_params, map_aghq,
                                  fixed_prior_spec, kernel_psi_sd_prior_spec,
                                  residual_sd_prior, d_B, n_sites, ridge_tau) {
  live <- NULL
  get_live <- function() {
    if (is.null(live)) {
      live <<- .gllvmTMB_aghq_live_value(
        obj_try, obj_lap, tmb_params, map_aghq, fixed_prior_spec,
        kernel_psi_sd_prior_spec, residual_sd_prior, d_B, n_sites, ridge_tau
      )
    }
    live
  }

  ## An accepted step will supply gradients to the optimiser. Leave those
  ## on the constant-data tape, whose order of summation can differ from a
  ## live tape. Only rejected trials can bypass it.
  binary3 <- d_B == 3L && all(obj_try$env$data$family_id_vec == 1L &
                                obj_try$env$data$link_id_vec == 0L)
  rejected <- function(a, p, limit, backtracking) {
    if (!binary3 || (!backtracking && is.null(live))) return(NULL)
    probe <- get_live()$obj
    if (!isTRUE(probe$env$data$aghq_live_adapt == 1L)) return(NULL)
    .gllvmTMB_aghq_update_nodes(probe, a)
    value <- .gllvmTMB_aghq_honest_value(probe, p, ridge_tau)
    if (is.finite(value) && value > limit) {
      return(list(obj = probe, value = value))
    }
    NULL
  }
  release <- function() {
    ## The fallback borrows obj_try, which still has to serve report().
    if (binary3 && !is.null(live) && !identical(live$obj$env, obj_try$env)) {
      TMB::FreeADFun(live$obj)
    }
  }
  list(rejected = rejected, recovery = get_live, release = release)
}

.gllvmTMB_aghq_update_nodes <- function(obj, a) {
  obj$env$data$aghq_mode <- a$mode
  obj$env$data$aghq_Lt <- a$Lt
  obj$env$data$aghq_logdet <- as.numeric(a$logdet)
}

## The rank-three tape can take gigabytes. R's garbage collector cannot
## see that allocation. Release the old tape just before replacing it.
.gllvmTMB_aghq_retape <- function(obj, a) {
  .gllvmTMB_aghq_update_nodes(obj, a)
  if (isTRUE(obj$env$data$aghq_d == 3L)) TMB::FreeADFun(obj)
  obj$retape()
}

## A failed live recording need not turn each finite-difference probe into
## a retape. The existing surrogate also has a double evaluator, which
## reads the current data directly and has exactly the same parameter map.
## Use its raw value here so the caller can attach the priors once.
.gllvmTMB_aghq_record_probe <- function(obj_try, parameters, map) {
  live <- lapply(obj_try$env$data, identity)
  live$aghq_live_adapt <- 1L
  obj <- tryCatch(
    TMB::MakeADFun(data = live, parameters = parameters, map = map,
                   random = NULL, DLL = obj_try$env$DLL, silent = TRUE),
    error = function(e) {
      .gllvmTMB_aghq_tape_trace$live_error <- conditionMessage(e)
      NULL
    }
  )
  if (!is.null(obj)) {
    .gllvmTMB_aghq_tape_trace$live_builds <-
      .gllvmTMB_aghq_tape_trace$live_builds + 1L
    .gllvmTMB_aghq_tape_trace$live_error <- NULL
    return(obj)
  }
  ## The double evaluator shares the data environment. Recovery always
  ## restores the centre with sync() before taking an AD gradient.
  list(par = obj_try$par, env = obj_try$env,
       fn = function(p) obj_try$env$f(p, order = 0, type = "double"))
}

## Each probe needs all n_sites diagonal blocks of the sparse Hessian.
## Read their entries in one sparse lookup, in column-major order within
## each site. The result has d^2 rows, never a dense (n_sites * d)^2.
.gllvmTMB_aghq_hessian_blocks <- function(H, d, n_sites) {
  coords <- matrix(seq_len(d * n_sites), nrow = d)
  rows <- as.vector(coords[rep(seq_len(d), d), , drop = FALSE])
  cols <- rep(seq_len(d * n_sites), each = d)
  matrix(H[cbind(rows, cols)], ncol = n_sites)
}
