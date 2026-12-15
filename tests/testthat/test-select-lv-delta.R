test_that("shared-predictor Delta ranks preserve the covariance and response dimensions", {
  set.seed(2941601L)
  groups <- 24L
  index <- rep(seq_len(groups), each = 6L)
  labels <- sprintf("g%02d", seq_len(groups))
  K <- 0.76^abs(outer(seq_len(groups), seq_len(groups), "-"))
  dimnames(K) <- list(labels, labels)
  draw_source <- function(root, loading, sd) {
    scores <- drop(root %*% rnorm(groups))
    diagonal <- root %*% matrix(rnorm(groups * 3L), groups, 3L)
    tcrossprod(scores, loading) + sweep(diagonal, 2L, sd, "*")
  }
  phy <- draw_source(t(chol(K)), c(0.64, -0.44, 0.52), c(0.23, 0.39, 0.34))
  tip <- draw_source(diag(groups), c(0.36, 0.46, -0.31), c(0.29, 0.24, 0.40))
  eta <- sweep((phy + tip)[index, , drop = FALSE], 2L, c(-0.10, 0.23, 0.37), "+")
  present <- matrix(runif(length(eta)), nrow(eta), 3L) < plogis(eta)
  response <- matrix(rlnorm(length(eta), as.vector(eta), rep(c(0.46, 0.58, 0.72), each = nrow(eta))),
                     nrow(eta), 3L)
  response[!present] <- 0
  data <- data.frame(group = factor(labels[index], levels = labels),
                     t1 = response[, 1L], t2 = response[, 2L], t3 = response[, 3L])
  model <- traits(t1, t2, t3) ~ 1 +
    phylo_latent(0 + trait | group, vcv = K, d = 1L, unique = TRUE) +
    latent(0 + trait | group, d = 1L, unique = TRUE)
  ranks <- list(phy = 0:1, tip = 0:1)
  control <- gllvmTMBcontrol(se = FALSE)
  compare <- function(data, family = delta_lognormal(), ranks = list(phy = 0:1, tip = 0:1),
                      criterion = "bic", folds = NULL) {
    suppressMessages(select_lv(model, data, ranks = ranks, criterion = criterion, folds = folds,
                               unit = "group", cluster = "group", family = family, control = control))
  }

  result <- compare(data)
  grid <- result$table
  expect_true(result$complete, info = paste(grid$message, collapse = "\n"))
  expect_equal(grid$npar, c(12L, 15L, 15L, 18L))
  expect_equal(grid$nobs, rep(length(response), 4L))
  expect_equal(grid$bic, -2 * grid$loglik + log(length(response)) * grid$npar)
  expect_equal(grid$bic_sites, -2 * grid$loglik + log(groups) * grid$npar)
  fit <- result$selected_fit
  expect_equal(fit$tmb_data$family_id_vec, rep(12L, length(response)))
  expect_length(fit$report$sigma_lognormal_delta, 3L)
  expect_length(fit$opt$par[names(fit$opt$par) == "theta_diag_B"], 3L)
  cells <- cbind(fit$traits_meta$source_row, fit$tmb_data$trait_id + 1L)
  expect_equal(as.numeric(fit$tmb_data$y), as.numeric(response[cells]))

  fixed <- compare(data, ranks = list(phy = 0:1))
  expect_equal(fixed$table$npar, c(15L, 18L))
  expect_equal(fixed$table$loglik, grid$loglik[grid$tip == 1L], tolerance = 1e-9)
  shortcut <- suppressMessages(gllvmTMB(model, data, unit = "group", cluster = "group",
    family = delta_lognormal(), control = control, rank_candidates = ranks, rank_criterion = "bic"))
  expect_identical(shortcut$select_lv$table, grid)
  expect_identical(shortcut$opt$par, fit$opt$par)

  invalid <- data
  invalid$t1[1L] <- NA_real_
  expect_error(compare(invalid), "complete nonnegative responses")
  expect_error(compare(transform(data, t1 = as.numeric(t1 > 0))), "two distinct positive amounts")
  expect_error(compare(data, delta_gamma(link1 = "probit")), "standard shared predictor")
  folds <- (index - 1L) %% 4L + 1L
  ranks_zero <- list(phy = 0L, tip = 0L)
  cv <- function(data) compare(data, ranks = ranks_zero, criterion = "blocked_cv", folds = folds)
  training_fit <- NULL
  score_fold <- .lv_delta_blocked_log_score
  local_mocked_bindings(.lv_delta_blocked_log_score = function(result, responses, training,
                                                              groups, kernel, gamma) {
    if (identical(training, folds != 1L)) {
      fit <- result$fit
      training_fit <<- list(par = fit$opt$par, y = fit$tmb_data$y, likelihood = result$loglik)
    }
    score_fold(result, responses, training, groups, kernel, gamma)
  })
  blocked <- cv(data)
  first <- training_fit
  expect_true(blocked$complete, info = paste(blocked$folds$message, collapse = "\n"))
  expect_length(first$y, 324L)
  expect_equal(nobs(blocked$selected_fit), 432L)

  changed <- data
  first_held <- which(folds == 1L)[1L]
  changed$t1[first_held] <- changed$t1[first_held] + 0.47
  perturbed <- cv(changed)
  expect_identical(training_fit, first)
  expect_gt(abs(perturbed$folds$log_score[1L] - blocked$folds$log_score[1L]), 1e-3)

  invalid <- data
  invalid$t1[folds != 1L & invalid$t1 > 0] <- 1
  failed <- cv(invalid)
  expect_false(failed$complete)
  expect_null(failed$selected_fit)
  expect_match(failed$folds$message[1L], "two distinct positive amounts")
  expect_error(compare(data, ranks = ranks_zero, criterion = "blocked_cv",
                       folds = replace(folds, 1L, 2L)), "same fold")

  # Cross-fold correlation can disappear completely in each training subset.
  group_fold <- seq_len(groups) %% 2L + 1L
  K[,] <- diag(groups) + 0.03 * outer(group_fold, group_fold, "!=")
  confounded <- compare(data, ranks = ranks_zero, criterion = "blocked_cv", folds = group_fold[index])
  expect_false(confounded$complete)
  expect_null(confounded$selected_fit)
  expect_true(all(grepl("distinct phylogenetic and ordinary group kernels", confounded$folds$message)))
})

test_that("delta held scores accept a finite positive density and use observed Gamma curvature", {
  mean <- rep(log(0.08), 2L)
  covariance <- matrix(0.45 * 0.06^2, 2L, 2L)
  diag(covariance) <- 0.06^2 + 0.04^2
  for (gamma in c(FALSE, TRUE)) {
    dispersion <- if (gamma) 0.14 else 0.12
    training <- .lv_delta_predictive_loglik(0.09, mean[1L], covariance[1L, 1L, drop = FALSE],
                                           dispersion, 1L, gamma)
    score <- function(held) {
      .lv_delta_predictive_loglik(c(0.09, held), mean, covariance, rep(dispersion, 2L), 1:2, gamma) -
        training
    }
    expect_lt(score(0), 0)
    expect_equal(score(0.08), if (gamma) 0.86102199359 else 0.97952144577, tolerance = 1e-9)
  }
})
