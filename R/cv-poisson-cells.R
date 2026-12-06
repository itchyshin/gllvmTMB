# Summarize conditional plug-in held-out scores from the native CV driver.
# For Poisson, its RMSE is on the response count scale, so its square is
# directly comparable to GLLVModels.jl's fold MSE.
.gllvm_cv_poisson_cells <- function(fit, n_folds = 5L, seed = NULL) {
  if (!inherits(fit, "gllvmTMB_multi")) {
    cli::cli_abort(c(
      "{.arg fit} must be a {.cls gllvmTMB_multi} fit.",
      ">" = "Pass a fitted multi-trait Poisson model."
    ))
  }
  if (!identical(unique(fit$tmb_data$family_id_vec), 2L)) {
    cli::cli_abort(c(
      "Cell-fold score summaries currently require a Poisson fit.",
      ">" = "Use these summaries with a model whose traits all have Poisson responses."
    ))
  }
  if (!is.numeric(n_folds) || length(n_folds) != 1L || !is.finite(n_folds) ||
        n_folds < 2L || n_folds != floor(n_folds)) {
    cli::cli_abort(c(
      "{.arg n_folds} must be an integer of at least 2.",
      ">" = "Set {.arg n_folds} to a whole number of at least 2."
    ))
  }
  cv <- .cv_run(fit, fit$data, response_col = NULL, n_folds = n_folds,
                seed = seed, baselines = FALSE)
  folds <- cv$per_fold
  usable <- which(folds$status == "ok" & folds$n_heldout == folds$n_scored &
                    folds$n_scored > 0 & is.finite(folds$RMSE) &
                    !is.na(folds$LogScore))
  cv$fold_logliks <- cv$fold_mses <- rep(NA_real_, nrow(folds))
  cv$fold_logliks[usable] <- folds$LogScore[usable]
  cv$fold_mses[usable] <- folds$RMSE[usable]^2
  # Preserve the original fold diagnostics and withhold pooled values if any
  # fold is unusable. Weight unequal folds by the number of held-out cells.
  cv$loglik <- sum(cv$fold_logliks)
  cv$mse <- if (length(usable) == nrow(folds)) {
    stats::weighted.mean(cv$fold_mses, folds$n_scored)
  } else {
    NA_real_
  }
  cv
}
