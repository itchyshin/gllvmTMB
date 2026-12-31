## Parametric bootstrap CIs for predictor-informed latent-score trait effects
## B_lv = Lambda_B alpha^T. Simulate responses from the fitted model, refit with
## the same formula (preserving tree / mesh / REML), extract B_lv, and return
## percentile intervals. This is a separate simulation-and-refit route, not an
## automatic calibration layer: its coverage depends on the fitted generative
## model, successful refits, and enough Monte Carlo replicates.

#' Parametric bootstrap confidence intervals for predictor-informed latent effects
#'
#' Percentile bootstrap CIs for the trait-scale effects
#' \eqn{B_{lv} = \Lambda_B \alpha^\top} of a \code{latent(..., lv = ~ x)} term.
#' Each replicate simulates a response from the fitted model
#' (\code{simulate(fit)}), refits with the same formula (tree / mesh / REML
#' preserved), and extracts \eqn{B_{lv}}; the CI is the empirical percentile
#' interval across converged replicates.
#'
#' `r lifecycle::badge("experimental")`
#'
#' @section Interval calibration:
#' Software tests exercise this simulation-and-refit route, but broad empirical
#' interval coverage has not been established. Percentile bounds depend on a
#' credible fitted generative model, successful refits, and enough replicates to
#' estimate the requested tails. Treat small bootstrap runs as software checks,
#' not inferential evidence.
#'
#' @param fit A fitted \code{gllvmTMB} model with a predictor-informed latent term.
#' @param n_boot Number of bootstrap replicates (default 999).
#' @param conf Confidence level (default 0.95).
#' @param seed Optional integer seed for reproducible replicates.
#' @param n_cores Cores for parallel refits (requires \pkg{future.apply} when > 1).
#' @param progress Logical; print per-replicate progress in the sequential path.
#'
#' @return A data frame with one row per \eqn{B_{lv}} entry: \code{trait},
#'   \code{predictor}, \code{estimate}, \code{lower}, \code{upper}, \code{level},
#'   \code{method}, \code{n_boot} (converged replicates used).
#'
#' @keywords internal
#' @noRd
bootstrap_ci_lv_effects <- function(fit,
                                    n_boot = 999,
                                    conf = 0.95,
                                    seed = NULL,
                                    n_cores = 1,
                                    progress = FALSE) {
  if (!inherits(fit, "gllvmTMB_multi")) {
    .gllvmTMB_abort_not_multi_fit(fit)
  }
  if (!is.list(fit) || !is.list(fit$report)) {
    cli::cli_abort(c(
      "{.arg fit} must retain a fitted model report.",
      ">" = "Pass the original fitted multivariate model."
    ))
  }
  .temporal_assert_no_iid_inference(fit, "bootstrap_ci_lv_effects")
  .gllvmTMB_mspl_assert_inference(fit, "bootstrap_ci_lv_effects")
  B_hat <- fit$report[["B_lv_unit"]]
  if (is.null(B_hat)) {
    cli::cli_abort(c(
      "{.fn bootstrap_ci_lv_effects} needs a predictor-informed latent term.",
      ">" = "Fit with {.code latent(0 + trait | unit, d = K, lv = ~ x)}."
    ))
  }
  conf <- .drop_scalar_dim(conf)
  if (!is.numeric(conf) || !is.null(dim(conf)) || length(conf) != 1L || is.na(conf) ||
      !is.finite(conf) || conf <= 0 || conf >= 1) {
    cli::cli_abort(c(
      "{.arg conf} must be a single finite number between 0 and 1.",
      ">" = "Choose a confidence level strictly inside (0, 1)."
    ))
  }
  for (arg in c("n_boot", "n_cores")) {
    value <- if (arg == "n_boot") n_boot else n_cores
    if (!is.numeric(value) || !is.null(dim(value)) || length(value) != 1L ||
        !is.finite(value) || value < 1 || value > .Machine$integer.max ||
        value != floor(value)) {
      cli::cli_abort(c(
        "{.arg {arg}} must be a single positive integer.",
        ">" = "Supply a whole number between 1 and {(.Machine$integer.max)}."
      ))
    }
  }
  n_boot <- .bootstrap_validate_count(n_boot, "n_boot")
  n_cores <- .bootstrap_validate_count(n_cores, "n_cores")
  if (!is.null(seed) && (!is.numeric(seed) || !is.null(dim(seed)) ||
      length(seed) != 1L || !is.finite(seed) || abs(seed) > .Machine$integer.max ||
      seed != trunc(seed))) {
    cli::cli_abort(c(
      "{.arg seed} must be NULL or one finite integer.",
      ">" = "Use {.code seed = 42L} or leave it unset."
    ))
  }
  B_hat <- as.matrix(B_hat)
  if (!is.numeric(B_hat) || !length(B_hat) || any(!is.finite(B_hat))) {
    cli::cli_abort(c(
      "The fitted latent effects must be a nonempty finite numeric matrix.",
      ">" = "Check the fitted model's convergence and latent-effect report."
    ))
  }
  n_tr <- nrow(B_hat)
  n_pr <- ncol(B_hat)
  tr_names <- rownames(B_hat) %||% paste0("trait", seq_len(n_tr))
  pr_names <- colnames(B_hat) %||% paste0("lv", seq_len(n_pr))

  ## Refit arguments (mirror bootstrap_Sigma); preserve REML (detected as the
  ## mean fixed effects living in the Laplace-integrated block).
  response <- .bootstrap_response_setup(fit)
  formula <- response$formula
  trait <- fit$trait_col
  site <- fit$unit_col
  species <- fit$species_col
  family <- if (!is.null(fit$family_input)) fit$family_input else fit$family
  reml <- if (!is.null(fit$REML)) isTRUE(fit$REML) else tryCatch(
    "b_fix" %in% names(fit$tmb_obj$env$par[fit$tmb_obj$env$random]),
    error = function(e) FALSE
  )
  aux <- list(
    weights = response$weights,
    known_sigma_eps = fit$known_sigma_eps,
    missing = response$missing,
    phylo_vcv = fit$phylo_vcv,
    phylo_tree = fit$phylo_tree,
    mesh = fit$mesh,
    lambda_constraint = fit$lambda_constraint
  )
  aux <- aux[!vapply(aux, is.null, logical(1))]

  .gllvmTMB_local_seed(seed)
  ## Read after seeding, where it was first used before this check.
  if (!is.logical(progress) || !is.null(dim(progress)) ||
      length(progress) != 1L || is.na(progress)) {
    cli::cli_abort(c(
      "{.arg progress} must be TRUE or FALSE.",
      ">" = "Use {.code progress = FALSE} to suppress progress messages."
    ))
  }
  Y_sim <- .bootstrap_lv_simulate(fit, n_boot)
  if (!is.matrix(Y_sim) || !is.numeric(Y_sim) || ncol(Y_sim) != n_boot ||
      nrow(Y_sim) < 1L || (!is.null(nrow(fit$data)) && nrow(Y_sim) != nrow(fit$data))) {
    cli::cli_abort(c(
      "Internal: {.fn simulate} did not return an n x n_boot matrix.",
      ">" = "Check that simulation returns one numeric row per fitted data row and one column per replicate."
    ))
  }
  ## A replicate with bad values fails its own refit below and is dropped.
  if (!any(is.finite(Y_sim))) {
    cli::cli_abort(c(
      "Simulated responses must contain finite observations.",
      ">" = "Check the fitted response distribution and missing-data pattern before bootstrapping."
    ))
  }

  na_mat <- matrix(NA_real_, n_tr, n_pr)
  refit_one <- function(b) {
    dat <- .bootstrap_response_data(response, Y_sim[, b])
    call_args <- c(
      list(
        formula = formula, data = dat, trait = trait, site = site,
        species = species, family = family, REML = reml, silent = TRUE,
        ## Same discard as bootstrap_Sigma(): this replicate's own standard
        ## errors are never read. All that is taken from the refit is the REPORT
        ## quantity `B_lv_unit` (a few lines below), and the intervals are
        ## percentile CIs across the draws array -- no `confint`, `vcov`, or
        ## `sd_report` appears anywhere in this file. So a full TMB::sdreport()
        ## was being computed and thrown away on every one of `n_boot`
        ## replicates, at a measured 22-39% of Laplace wall-clock
        ## (docs/design/laplace-cost-profile.md).
        ##
        ## The caller's own fit keeps its sdreport(); only the throwaway refits
        ## skip it, so no reported SE or CI changes.
        ##
        ## This is NOT a blanket rule for refit loops. `coverage_study()` calls
        ## `stats::confint(refit, ...)` on every replicate and therefore genuinely
        ## NEEDS its per-replicate SEs; it was checked and deliberately left
        ## alone. Each refit path must be checked on its own evidence.
        control = .bootstrap_refit_control(fit)
      ),
      aux
    )
    out <- tryCatch(
      suppressMessages(suppressWarnings(do.call(gllvmTMB, call_args))),
      error = function(e) NULL
    )
    if (is.null(out) || !inherits(out, "gllvmTMB_multi") ||
          !isTRUE(out$opt$convergence == 0L)) {
      return(na_mat)
    }
    b_lv <- tryCatch(as.matrix(out$report[["B_lv_unit"]]), error = function(e) NULL)
    if (!is.matrix(b_lv) || !is.numeric(b_lv) ||
        !identical(dim(b_lv), c(n_tr, n_pr))) {
      return(na_mat)
    }
    b_lv
  }

  if (n_cores > 1L && requireNamespace("future.apply", quietly = TRUE) &&
        requireNamespace("future", quietly = TRUE)) {
    oplan <- future::plan(future::multisession, workers = n_cores)
    on.exit(future::plan(oplan), add = TRUE)
    draws <- future.apply::future_lapply(
      seq_len(n_boot), refit_one,
      future.seed = if (is.null(seed)) TRUE else seed,
      future.packages = "gllvmTMB"
    )
  } else {
    draws <- vector("list", n_boot)
    for (b in seq_len(n_boot)) {
      if (isTRUE(progress)) cli::cli_inform("  bootstrap rep {b}/{n_boot}")
      draws[[b]] <- refit_one(b)
    }
  }

  arr <- array(unlist(draws), dim = c(n_tr, n_pr, n_boot))
  a <- (1 - conf) / 2
  rows <- list()
  for (ti in seq_len(n_tr)) {
    for (pj in seq_len(n_pr)) {
      v <- arr[ti, pj, ]
      v <- v[is.finite(v)]
      q <- if (length(v) >= 2L) {
        stats::quantile(v, c(a, 1 - a), names = FALSE)
      } else {
        c(NA_real_, NA_real_)
      }
      rows[[length(rows) + 1L]] <- data.frame(
        trait = tr_names[ti],
        predictor = pr_names[pj],
        estimate = B_hat[ti, pj],
        lower = q[1L],
        upper = q[2L],
        level = conf,
        method = "bootstrap",
        n_boot = length(v),
        stringsAsFactors = FALSE
      )
    }
  }
  do.call(rbind, rows)
}

.bootstrap_lv_simulate <- function(fit, n_boot) {
  simulate(fit, nsim = n_boot)
}
