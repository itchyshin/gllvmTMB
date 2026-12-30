test_that("structured zero-inflated NB2 keeps a size and zero logit per trait", {
  set.seed(121479)
  groups <- 1:24
  labels <- as.character(groups)
  index <- rep(groups, each = 6L)
  K <- 0.48^abs(outer(groups, groups, "-"))
  dimnames(K) <- list(labels, labels)
  draw <- function(root, loading, sd) {
    outer(drop(root %*% rnorm(length(groups))), loading) +
      sweep(root %*% matrix(rnorm(3L * length(groups)), length(groups)), 2L, sd, "*")
  }
  phy <- draw(t(chol(K)), c(0.34, -0.30, 0.26), c(0.23, 0.19, 0.22))
  tip <- draw(diag(length(groups)), c(0.34, 0.37, -0.28), c(0.24, 0.24, 0.24))
  mean <- exp(sweep((phy + tip)[index, , drop = FALSE], 2L, log(c(4.5, 6.5, 9)), "+"))
  count <- matrix(rnbinom(length(mean), size = rep(c(2.5, 5, 8), each = nrow(mean)), mu = mean), nrow(mean))
  zero <- matrix(runif(length(mean)), nrow(mean)) < rep(c(0.24, 0.36, 0.44), each = nrow(mean))
  count[zero] <- 0L
  data <- data.frame(group = factor(labels[index], levels = labels),
                     t1 = count[, 1L], t2 = count[, 2L], t3 = count[, 3L])
  model <- traits(t1, t2, t3) ~ 1 +
    phylo_latent(0 + trait | group, vcv = K, unique = TRUE) +
    latent(0 + trait | group, unique = TRUE)
  ranks <- list(phy = 0L, tip = 0L)
  control <- gllvmTMBcontrol(se = FALSE)
  select <- function(data, criterion = "bic", folds = NULL) suppressMessages(select_lv(
    model, data, unit = "group", cluster = "group", ranks = ranks,
    criterion = criterion, folds = folds, family = zi_nbinom2(), control = control
  ))
  result <- select(data)
  expect_true(result$complete, info = result$table$message)
  fit <- result$selected_fit
  expect_equal(result$table$nobs, length(count))
  expect_equal(result$table$npar, 15L)
  expect_equal(result$table$bic, -2 * result$table$loglik + log(length(count)) * 15)
  expect_equal(as.integer(fit$tmb_data$family_id_vec), rep.int(18L, length(count)))
  size <- fit$opt$par[names(fit$opt$par) == "log_phi_nbinom2"]
  expect_length(size, 3L)
  expect_equal(as.numeric(fit$report$phi_nbinom2), exp(unname(size)))
  expect_true(all(fit$report$zi > 0 & fit$report$zi < 1))
  shortcut <- suppressMessages(gllvmTMB(model, data, unit = "group", cluster = "group",
    family = zi_nbinom2(), control = control, rank_candidates = ranks, rank_criterion = "bic"))
  expect_identical(result$table, shortcut$select_lv$table)
  expect_identical(fit$opt$par, shortcut$opt$par)
  expect_error(select(transform(data, t1 = t1 + 1L)), "requires zeros and positive counts")
  missing <- data
  missing$t1[36L * (0:3) + 1L] <- NA_integer_
  missing$t3[36L * (0:3) + 2L] <- NA_integer_
  measured <- select(missing)
  expect_true(measured$complete, info = measured$table$message)
  expect_equal(measured$table$nobs, 424L)
  expect_equal(measured$table$npar, 15L)
  expect_equal(measured$table$bic, -2 * measured$table$loglik + log(424) * 15)
  expect_equal(measured$table$bic_sites, -2 * measured$table$loglik + log(24) * 15)
  measured_fit <- measured$selected_fit
  cells <- cbind(measured_fit$traits_meta$source_row, measured_fit$tmb_data$trait_id + 1L)
  expect_equal(as.numeric(measured_fit$tmb_data$y),
               as.numeric(as.matrix(missing[c("t1", "t2", "t3")])[cells]))
  expect_length(measured_fit$report$phi_nbinom2, 3L)
  expect_true(all(measured_fit$report$phi_nbinom2 > 1e-6 & measured_fit$report$phi_nbinom2 < 1e4))

  folds <- (index - 1L) %/% 6L + 1L
  training_fit <- NULL
  score_fold <- .lv_count_blocked_log_score
  local_mocked_bindings(.lv_count_blocked_log_score = function(result, responses, training,
                                                               groups, kernel, label, ...) {
    if (identical(training, folds != 1L)) {
      training_fit <<- list(parameters = result$fit$opt$par, nobs = result$nobs, npar = result$npar)
    }
    score_fold(result, responses, training, groups, kernel, label, ...)
  })
  blocked <- select(data, "blocked_cv", folds)
  first_fit <- training_fit
  expect_true(blocked$complete, info = paste(blocked$folds$message, collapse = "\n"))
  expect_equal(first_fit$nobs, sum(folds != 1L) * 3L)
  expect_equal(first_fit$npar, 15L)
  expect_true(all(is.finite(blocked$folds$log_score) & blocked$folds$log_score <= 0))
  changed <- data
  changed$t1[1L] <- changed$t1[1L] + 5L
  shifted <- select(changed, "blocked_cv", folds)
  expect_identical(training_fit, first_fit)
  expect_gt(abs(blocked$folds$log_score[1L] - shifted$folds$log_score[1L]), 1e-3)
  no_zero <- data
  no_zero$t1[folds != 1L] <- no_zero$t1[folds != 1L] + 1L
  failed <- select(no_zero, "blocked_cv", folds)
  expect_false(failed$complete)
  expect_null(failed$selected_fit)
  expect_match(failed$folds$message[1L], "requires.*zeros and positive counts")

  measured_blocked <- select(missing, "blocked_cv", folds)
  expect_true(measured_blocked$complete, info = paste(measured_blocked$folds$message, collapse = "\n"))
  expect_equal(training_fit$nobs, 318L)
  expect_equal(training_fit$npar, 15L)
  expect_equal(measured_blocked$folds$n_held, rep(106L, 4L))
  expect_equal(measured_blocked$folds$groups_train, rep(18L, 4L))
  expect_equal(measured_blocked$folds$groups_held, rep(6L, 4L))
  measured_shortcut <- suppressMessages(gllvmTMB(model, missing, unit = "group", cluster = "group",
    family = zi_nbinom2(), control = control, rank_candidates = ranks,
    rank_criterion = "blocked_cv", rank_folds = folds))
  expect_identical(measured_blocked$folds, measured_shortcut$select_lv$folds)
  expect_identical(measured_blocked$selected_fit$opt$par, measured_shortcut$opt$par)
  missing$t1[folds != 1L] <- missing$t1[folds != 1L] + 1L
  masked_failed <- select(missing, "blocked_cv", folds)
  expect_false(masked_failed$complete)
  expect_null(masked_failed$selected_fit)
  expect_match(masked_failed$folds$message[1L], "requires.*zeros and positive counts")

  expected <- list(traits = c("t1", "t2", "t3"), observed = rep(TRUE, length(count)))
  fit$opt$par[names(fit$opt$par) == "log_phi_nbinom2"][1L] <- log(1e5)
  fit$report$phi_nbinom2[1L] <- 1e5
  expect_match(.lv_zip_rank_diagnostic(fit, expected, result$table$loglik, nb2 = TRUE),
               "Poisson-limit diagnostic")
  fit$opt$par[names(fit$opt$par) == "log_phi_nbinom2"][1L] <- log(1e-7)
  fit$report$phi_nbinom2[1L] <- 1e-7
  expect_match(.lv_zip_rank_diagnostic(fit, expected, result$table$loglik, nb2 = TRUE),
               "heavy-tail boundary")
})

test_that("zero-inflated NB2 held score uses the signed observed curvature", {
  y <- c(0L, 1L, 3L, 0L, 4L, 0L, 2L, 3L, 0L)
  sd <- sqrt(c(0.24, 0.31))
  group <- rep(1:2, c(5L, 4L))
  covariance <- ((sd %o% sd) * matrix(c(1, 0.42, 0.42, 1), 2L))[group, group]
  mean <- rep(log(2.8), length(y))
  zero_logit <- rep(qlogis(0.29), length(y))
  sizes <- rep(4.3, length(y))
  training <- seq_len(5L)
  fixed <- .lv_zip_laplace(y[training], mean[training], covariance[training, training],
                          zero_logit[training], sizes[training])
  expect_equal(fixed, -8.811138139195, tolerance = 1e-9)
  expect_equal(.lv_zip_laplace(y, mean, covariance, zero_logit, sizes) - fixed,
               -6.17224707496265, tolerance = 1e-9)
})

test_that("zero-inflated NB2 rejects a positive held score even with negative joint log mass", {
  y <- c(0L, 4L, 0L)
  mean <- rep(1.960418316670234, 3L)
  groups <- c("training", "training", "held")
  training <- groups == "training"
  covariance <- matrix(c(0.24, 0.24, 0, 0.24, 0.24, 0, 0, 0, 5.127859831869854), 3L)
  loglik <- .lv_zip_laplace(y[training], mean[training], covariance[training, training],
                          c(0, 0), c(4.3, 4.3))
  joint <- .lv_zip_laplace(y, mean, covariance, rep(0, 3L), rep(4.3, 3L))
  expect_lt(joint, 0)
  expect_gt(joint - loglik, 0.39)
  local_mocked_bindings(.lv_blocked_group_distribution = function(...) {
    list(y = y, mean = mean, covariance = covariance, train_cells = training, trait = rep(1L, 3L))
  })
  fit <- list(data = data.frame(group = factor(groups[training]), trait = factor("t1")),
              unit_col = "group", trait_col = "trait", traits_meta = list(source_row = 1:2),
              tmb_data = list(site_id = c(0L, 0L), family_id_vec = c(18L, 18L), link_id_vec = c(0L, 0L)),
              opt = list(par = c(logit_zi = 0)), report = list(phi_nbinom2 = 4.3))
  expect_error(.lv_count_blocked_log_score(list(fit = fit, nobs = 2L, loglik = loglik),
    data.frame(t1 = y), training, groups, NULL, "Zero-inflated NB2"),
    "held-group log probability is nonfinite or positive")
})
