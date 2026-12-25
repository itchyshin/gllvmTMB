## Laplace-accuracy audit for check_gllvmTMB() (#1389).
##
## A converged Laplace fit can sit where the Laplace objective is optimistic:
## on psychTools::ability a probit d = 2 fit with one spike item reported a
## logLik 67 units ABOVE the exact marginal logLik at the same parameters,
## with every convergence and Hessian check passing. No fit-side statistic
## (gradient, Hessian, loading size) can see that, because the approximation
## error lives in the objective itself. The only direct test is to evaluate
## the marginal likelihood more accurately at the fitted parameters and
## compare.
##
## This reuses the AGHQ engine's own pieces: `.gllvmTMB_aghq_adapt()` takes
## the conditional modes and site Hessians from the fitted Laplace object,
## and the template's `use_aghq = 1` path integrates each site's z_B block on
## an adapted tensor Gauss-Hermite grid. At k = 1 that grid IS the Laplace
## rule, so the gap measured here is exactly the Laplace error (up to the
## quadrature error at k nodes). Nothing is re-optimised: the audit evaluates
## one objective at one parameter vector.
##
## Scope mirrors the AGHQ Stage-1a fence: z_B must be the only random block
## (ordinary `latent(..., unique = FALSE)`, or a `latent()` whose Psi was
## mapped off by the identifiability gate), no multinomial / zero-inflated /
## censored rows, and d_B <= 3. Unsupported or incomplete fit state returns
## the usual unevaluated result; invalid explicit audit controls are errors.

.gllvmTMB_laplace_accuracy_k <- function(d) {
  if (!.gllvmTMB_guard_count(d) || d > 3L) {
    cli::cli_abort(c(
      "Invalid Laplace audit rank {.arg d}: expected a single integer from 1 to 3.",
      ">" = "Supply a supported latent rank of 1, 2 or 3."
    ), call = NULL)
  }
  c(15L, 9L, 5L)[[as.integer(d)]]
}

.gllvmTMB_laplace_accuracy <- function(object, k = NULL, max_work = 2e7) {
  skip <- function(reason, too_large = FALSE) {
    list(evaluated = FALSE, reason = reason, too_large = too_large)
  }
  ## Check caller controls independently of fit eligibility, before any
  ## coercion, indexing, exponentiation or modification of the TMB state.
  if (!is.null(k) && !.gllvmTMB_guard_count(k)) {
    cli::cli_abort(c(
      "Invalid Laplace audit {.arg k}: expected a single finite positive integer.",
      ">" = "Supply a whole number of nodes within the integer range, or NULL for the rank-specific default."
    ), call = NULL)
  }
  if (!.gllvmTMB_guard_number(max_work) || max_work < 0) {
    cli::cli_abort(c(
      "Invalid Laplace audit {.arg max_work}: expected a single finite non-negative number.",
      ">" = "Supply a finite row-node evaluation budget, for example {.code max_work = 2e7}."
    ), call = NULL)
  }
  ## A zero budget is a valid way to disable all otherwise eligible work.
  is_record <- function(x) {
    is.list(x) && !is.data.frame(x) && is.null(dim(x))
  }
  is_numeric_vector <- function(x) {
    typeof(x) %in% c("integer", "double") && !is.object(x) &&
      is.null(dim(x)) && length(x) > 0L && all(is.finite(x))
  }
  valid_switch <- function(x) {
    is.null(x) || .gllvmTMB_provenance_flag(x) ||
      (.gllvmTMB_guard_count(x, minimum = 0L) && x <= 1L)
  }
  if (!is_record(object)) return(skip("invalid fitted object"))
  obj <- object[["tmb_obj"]]
  if (!is_record(obj)) return(skip("no TMB object on the fit"))
  env <- obj[["env"]]
  if (!is.environment(env) && !is_record(env)) {
    return(skip("no TMB object on the fit"))
  }
  aghq <- object[["aghq"]]
  if (!is.null(aghq) && !is_record(aghq)) {
    return(skip("invalid AGHQ metadata on the fit"))
  }
  used <- aghq[["used"]]
  if (!is.null(used) && !.gllvmTMB_provenance_flag(used)) {
    return(skip("invalid AGHQ usage flag on the fit"))
  }
  if (isTRUE(used)) {
    return(skip("fit already integrated by AGHQ"))
  }
  route <- object[["integration"]]
  if (!is.null(route) &&
      (!.gllvmTMB_provenance_string(route) ||
       !route %in% c("laplace", "va", "aghq"))) {
    return(skip("invalid integration on the fit"))
  }
  if (inherits(object, "gllvmTMB_va") || identical(unname(route), "va")) {
    return(skip("fit integrated by VA, not Laplace"))
  }
  if (is.null(used) && identical(unname(route), "aghq")) {
    return(skip("fit already integrated by AGHQ"))
  }
  mspl <- tryCatch(.gllvmTMB_is_mspl(object), error = function(e) NA)
  if (!.gllvmTMB_provenance_flag(mspl)) {
    return(skip("invalid estimator metadata on the fit"))
  }
  if (isTRUE(mspl)) return(skip("MSPL estimator"))
  use <- object[["use"]]
  d_B <- object[["d_B"]]
  if (!is_record(use) || !isTRUE(use[["rr_B"]]) ||
      !.gllvmTMB_guard_count(d_B) || d_B > 3L) {
    return(skip("no B-tier latent block with d <= 3"))
  }
  d_B <- as.integer(d_B)
  ridx <- env[["random"]]
  full_names <- names(env[["last.par"]])
  ## Missing names and out-of-range indices must not make all(logical(0))
  ## pass, nor propagate NA into an if condition. Never index with negatives.
  if (!is_numeric_vector(ridx) || any(ridx < 1) ||
      any(ridx != floor(ridx)) || any(ridx > length(full_names)) ||
      anyDuplicated(ridx) || !all(full_names[ridx] %in% "z_B")) {
    return(skip("random effects other than the latent scores"))
  }
  ## Rebuild from the inputs the fit stored (obj$env$data is TMB's processed
  ## copy and is not a valid MakeADFun input).
  data <- object[["tmb_data"]] %||% env[["data"]]
  if (!is_record(data)) return(skip("missing or invalid TMB data"))
  fid <- data[["family_id_vec"]]
  if (!is_numeric_vector(fid) || any(fid < 0) ||
      any(fid > .Machine$integer.max) || any(fid != floor(fid)) ||
      any(fid %in% c(16L, 17L, 18L, 19L, 21L, 22L, 23L))) {
    return(skip("family not supported by the quadrature engine"))
  }
  if (all(fid == 0L)) {
    return(skip("all-Gaussian fit: the Laplace marginal is exact"))
  }
  ## Fixed-effect priors wrap obj$fn, but the quadrature tape rebuilt below
  ## contains the likelihood only. Compare like with like: the prior changes
  ## the fitted point, not the likelihood approximation being audited.
  laplace_likelihood_fn <- obj[["fn"]]
  priors <- obj[["fixed_effect_priors"]]
  if (!is.null(priors) || !is.null(object[["fixed_effect_priors"]])) {
    laplace_likelihood_fn <- if (is_record(priors)) priors[["likelihood_fn"]] else NULL
    if (!is.function(laplace_likelihood_fn)) {
      return(skip("unpenalised likelihood unavailable for fixed-effect-prior fit"))
    }
  }
  lv <- data[["use_lv_B"]]
  mi <- data[["has_mi"]]
  use_aghq <- data[["use_aghq"]]
  if (!valid_switch(lv) || !valid_switch(mi) ||
      !valid_switch(use_aghq) || is.null(use_aghq) ||
      isTRUE(lv == 1L) || isTRUE(mi == 1L)) {
    return(skip("model class not supported by the quadrature engine"))
  }
  n_sites <- data[["n_sites"]]
  if (!.gllvmTMB_guard_count(n_sites)) {
    return(skip("invalid number of sites on the fit"))
  }
  n_sites <- as.integer(n_sites)
  opt <- object[["opt"]]
  par <- if (is_record(opt)) opt[["par"]] else NULL
  if (!is_numeric_vector(par)) return(skip("non-finite parameters"))
  k <- as.integer(k %||% .gllvmTMB_laplace_accuracy_k(d_B))
  ## Cost is one likelihood evaluation per (row, node): cap it so the audit
  ## stays a few seconds (about 2 s at 1.9e6 on a 23k-row d = 2 fit).
  ## Use double arithmetic throughout. Even with a very large caller budget,
  ## the tensor grid must fit the integer dimensions used by the TMB bridge.
  nodes <- as.double(k)^d_B
  work <- as.double(length(fid)) * nodes
  if (!is.finite(work) || work > max_work) {
    return(skip(sprintf(
      "problem too large for the audit (%.3g row-node evaluations > %.3g)",
      work, max_work), too_large = TRUE))
  }
  if (!is.finite(nodes) || nodes > .Machine$integer.max ||
      nodes * as.double(d_B) > .Machine$integer.max ||
      as.double(n_sites) * d_B > .Machine$integer.max) {
    return(skip("problem too large for the audit (quadrature dimension overflow)",
                too_large = TRUE))
  }
  if (!is.function(laplace_likelihood_fn)) {
    return(skip("Laplace likelihood function unavailable on the fit"))
  }
  if (!is.environment(env)) return(skip("invalid TMB environment on the fit"))
  if (environmentIsLocked(env) &&
      (!exists("last.par", envir = env, inherits = FALSE) ||
       !exists("last.par.best", envir = env, inherits = FALSE))) {
    return(skip("TMB inner state cannot be restored"))
  }
  state_names <- c("last.par", "last.par.best")
  present <- vapply(state_names, exists, logical(1), envir = env, inherits = FALSE)
  if (any(vapply(state_names[present], function(nm) {
    bindingIsLocked(nm, env) || bindingIsActive(nm, env)
  }, logical(1)))) {
    return(skip("TMB inner state cannot be restored"))
  }

  ## The adaptation and the Laplace evaluation below move the fitted object's
  ## inner state (last.par / last.par.best, which seed the next inner
  ## optimisation). Put it back however this function exits, preserving the
  ## distinction between an absent binding and one explicitly set to NULL.
  last_par <- env[["last.par"]]
  last_par_best <- env[["last.par.best"]]
  on.exit({
    env$last.par <- last_par
    if (present[["last.par.best"]]) {
      env$last.par.best <- last_par_best
    } else if (exists("last.par.best", envir = env, inherits = FALSE)) {
      rm(list = "last.par.best", envir = env)
    }
  }, add = TRUE)

  res <- tryCatch({
    ad <- .gllvmTMB_aghq_adapt(obj, par, d_B, n_sites)
    nll_laplace <- laplace_likelihood_fn(par)
    if (!.gllvmTMB_guard_number(nll_laplace)) {
      return(skip("non-finite objective"))
    }
    nll_laplace <- as.numeric(nll_laplace)
    grid <- .gllvmTMB_aghq_grid(d_B, k)
    data_q <- data
    data_q$use_aghq    <- 1L
    data_q$aghq_d      <- d_B
    data_q$aghq_nodes  <- grid$nodes
    data_q$aghq_logw   <- as.numeric(grid$logw)
    data_q$aghq_mode   <- ad$mode
    data_q$aghq_Lt     <- ad$Lt
    data_q$aghq_logdet <- as.numeric(ad$logdet)
    map_q <- object[["tmb_map"]] %||% list()
    pars_q <- object[["tmb_params"]] %||% env[["parameters"]]
    if (!is_record(map_q) || !is_record(pars_q) ||
        is.null(pars_q[["z_B"]])) {
      return(skip("invalid quadrature parameter or map state"))
    }
    map_q$z_B <- factor(rep(NA_integer_, length(pars_q$z_B)))
    ## type = "Fun": a plain double evaluation. Taping the quadrature for
    ## derivatives would cost ~100x more and nothing here differentiates.
    obj_q <- TMB::MakeADFun(data = data_q, parameters = pars_q, map = map_q,
                            random = NULL, DLL = "gllvmTMB", silent = TRUE,
                            type = "Fun")
    ## A "Fun" object carries no $par, so check alignment by counting the
    ## free coordinates the map leaves, block by block, in template order.
    n_free <- vapply(names(pars_q), function(nm) {
      m <- map_q[[nm]]
      if (is.null(m)) length(pars_q[[nm]]) else length(unique(stats::na.omit(as.integer(m))))
    }, numeric(1))
    expected <- rep(names(pars_q), n_free)
    if (!identical(expected, names(par))) {
      stop("quadrature parameter vector does not align with the fit")
    }
    nll_q <- obj_q$env$f(par, order = 0, type = "double")
    if (!.gllvmTMB_guard_number(nll_q)) return(skip("non-finite objective"))
    list(nll_laplace = nll_laplace, nll_quadrature = as.numeric(nll_q))
  }, error = function(e) e)
  if (inherits(res, "error")) {
    return(skip(paste0("quadrature failed: ", conditionMessage(res))))
  }
  optimism <- res$nll_quadrature - res$nll_laplace
  if (!is.finite(optimism)) return(skip("non-finite objective"))
  list(
    evaluated = TRUE, k = k, d = d_B,
    loglik_laplace = -res$nll_laplace,
    loglik_quadrature = -res$nll_quadrature,
    ## Positive = Laplace reports a HIGHER logLik than the integral it
    ## approximates (optimistic). That direction is what makes logLik / AIC /
    ## LRT comparisons favour the wrong model.
    optimism = optimism
  )
}
