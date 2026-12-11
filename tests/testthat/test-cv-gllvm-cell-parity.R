test_that("Poisson cell-fold metrics match Julia with the same held-out cells", {
  withr::local_rng_version("4.2.0")
  Y <- rbind(c(1, 0, 3, 1, 2, 4, 0, 2, 5, 1, 2),
             c(5, 2, 4, 8, 4, 2, 6, 5, 4, 6, 3))
  long <- expand.grid(trait = factor(c("A", "B")), unit = factor(seq_len(ncol(Y))))
  long$y <- as.vector(Y)
  fit <- gllvmTMB(y ~ 0 + trait, data = long, trait = "trait", unit = "unit",
                  family = poisson())
  expect_equal(fit$opt$convergence, 0L)
  folds <- list(c(1L, 3L, 4L, 7L, 14L, 17L, 18L, 20L),
                c(2L, 6L, 9L, 13L, 15L, 16L, 21L),
                c(5L, 8L, 10L, 11L, 12L, 19L, 22L))
  expect_identical(.cv_make_folds(fit, n_folds = 3L, seed = 1206L), folds)
  out <- withCallingHandlers(
    .gllvm_cv_poisson_cells(fit, n_folds = 3L, seed = 1206L),
    warning = function(w) {
      if (startsWith(conditionMessage(w), "Unused optional grouping argument(s)")) {
        invokeRestart("muffleWarning")
      }
    }
  )
  expect_equal(out$per_fold$status, rep("ok", 3L))
  expect_equal(out$per_fold$n_scored, c(8L, 7L, 7L))
  expect_equal(out$per_fold$n_heldout, out$per_fold$n_scored)

  # Totoro Julia 1.12.7, GLLVModels.jl dc132ec95c90a1172dda90e2f7ba25c885698898.
  # cv_gllvm(Y; K=0, k_folds=3, family=Poisson(), rng=fixed_fold_rng)
  jl_ll <- c(-15.8940636245324, -11.29337518588514, -14.67699063643426)
  jl_mse <- c(3.2525510153462767, 0.7964190439802113, 4.155020059700251)
  expect_lt(max(abs(out$fold_logliks - jl_ll)), 2e-6)
  expect_lt(max(abs(out$fold_mses - jl_mse)), 2e-6)
  expect_lt(abs(out$loglik - (-41.8644294468518)), 2e-6)
  expect_lt(abs(out$mse - 2.758203720387884), 2e-6)

  # The Poisson intercept has a closed-form estimate on each training fold.
  exact_mse <- vapply(folds, function(held) {
    lambda <- tapply(long$y[-held], long$trait[-held], mean)
    mean((long$y[held] - lambda[as.character(long$trait[held])])^2)
  }, numeric(1))
  expect_lt(max(abs(out$fold_mses - exact_mse)), 2e-6)
  expect_error(.gllvm_cv_poisson_cells(fit, n_folds = 1L), "integer of at least 2")
})

test_that("an unusable fold remains in the denominator and blocks overall scores", {
  per_fold <- data.frame(status = c("ok", "degenerate"), n_heldout = c(8L, 7L),
                         n_scored = c(8L, 0L), RMSE = c(2, NA),
                         LogScore = c(-16, NA))
  local_mocked_bindings(.cv_run = function(...) list(per_fold = per_fold))
  fit <- structure(list(tmb_data = list(family_id_vec = 2L)), class = "gllvmTMB_multi")
  out <- .gllvm_cv_poisson_cells(fit, n_folds = 2L)
  expect_identical(out$per_fold, per_fold)
  expect_equal(out$fold_mses, c(4, NA_real_))
  expect_equal(out$fold_logliks, c(-16, NA_real_))
  expect_true(is.na(out$mse))
  expect_true(is.na(out$loglik))
})
