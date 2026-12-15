test_that("structured zero-inflated binomial keeps every success and trial count", {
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
  p <- plogis(sweep((phy + tip)[index, , drop = FALSE], 2L, qlogis(c(0.32, 0.50, 0.63)), "+"))
  trials <- 12L + outer(seq_along(index), 1:3, "+") %% 4L
  count <- matrix(rbinom(length(p), size = trials, prob = p), nrow(p))
  zero <- matrix(runif(length(p)), nrow(p)) < rep(c(0.24, 0.36, 0.44), each = nrow(p))
  count[zero] <- 0L
  trials[1L, 1L] <- 1L
  count[1L, 1L] <- 0L
  data <- data.frame(group = factor(labels[index], levels = labels),
                     s1 = count[, 1L], n1 = trials[, 1L],
                     s2 = count[, 2L], n2 = trials[, 2L],
                     s3 = count[, 3L], n3 = trials[, 3L])
  model <- traits(t1 = cbind(s1, n1 - s1), t2 = cbind(s2, n2 - s2),
                  t3 = cbind(s3, n3 - s3)) ~ 1 +
    phylo_latent(0 + trait | group, vcv = K, unique = TRUE) +
    latent(0 + trait | group, unique = TRUE)
  ranks <- list(phy = 0L, tip = 0L)
  control <- gllvmTMBcontrol(se = FALSE)
  select <- function(data, criterion = "bic", folds = NULL) {
    set.seed(121479)
    suppressMessages(select_lv(
      model, data, unit = "group", cluster = "group", ranks = ranks, criterion = criterion,
      folds = folds, family = zi_binomial(), control = control
    ))
  }
  score <- select(data)
  expect_true(score$complete, info = score$table$message)
  fit <- score$selected_fit
  expect_equal(score$table$nobs, length(count))
  expect_equal(score$table$npar, 12L)
  expect_equal(score$table$bic, -2 * score$table$loglik + log(length(count)) * 12)
  expect_equal(as.integer(fit$tmb_data$family_id_vec), rep.int(19L, length(count)))
  trait <- match(levels(fit$data[[fit$trait_col]])[fit$tmb_data$trait_id + 1L], paste0("t", 1:3))
  cells <- cbind(fit$traits_meta$source_row, trait)
  expect_equal(as.numeric(fit$tmb_data$y), as.numeric(count[cells]))
  expect_equal(as.numeric(fit$tmb_data$n_trials), as.numeric(trials[cells]))
  shortcut <- suppressMessages(gllvmTMB(model, data, unit = "group", cluster = "group",
    family = zi_binomial(), rank_candidates = ranks, rank_criterion = "bic", control = control))
  expect_identical(shortcut$select_lv$table, score$table)
  expect_identical(shortcut$opt$par, fit$opt$par)

  failed <- transform(data, s2 = as.integer(s2 > 0), n2 = 1L)
  expect_error(select(failed), "two or more trials per trait")
  missing <- data
  missing$n2[1L] <- NA_integer_
  expect_error(select(missing), "requires complete successes and failures")

  folds <- (index - 1L) %/% 6L + 1L
  training_fit <- NULL
  score_fold <- .lv_count_blocked_log_score
  local_mocked_bindings(.lv_count_blocked_log_score = function(result, responses, training,
                                                              groups, kernel, label, ...) {
    if (identical(training, folds != 1L)) {
      fit <- result$fit
      training_fit <<- list(par = fit$opt$par, y = fit$tmb_data$y, trials = fit$tmb_data$n_trials,
                             loglik = result$loglik, nobs = result$nobs)
    }
    score_fold(result, responses, training, groups, kernel, label, ...)
  })
  blocked <- select(data, "blocked_cv", folds)
  first <- training_fit
  expect_true(blocked$complete, info = paste(blocked$folds$message, collapse = "\n"))
  expect_equal(first$nobs, 324L)
  expect_true(all(is.finite(blocked$folds$log_score) & blocked$folds$log_score < 0))
  expect_equal(nobs(blocked$selected_fit), length(count))

  changed <- data
  changed$n2[1L] <- changed$n2[1L] + 6L
  shifted <- select(changed, "blocked_cv", folds)
  expect_identical(training_fit, first)
  expect_gt(abs(blocked$folds$log_score[1L] - shifted$folds$log_score[1L]), 1e-3)

  set.seed(121479)
  shortcut <- suppressMessages(gllvmTMB(model, data, unit = "group", cluster = "group",
    family = zi_binomial(), rank_candidates = ranks, rank_criterion = "blocked_cv",
    rank_folds = folds, control = control))
  expect_identical(shortcut$select_lv$folds, blocked$folds)
  expect_identical(shortcut$opt$par, blocked$selected_fit$opt$par)

  invalid <- data
  invalid$n2[folds != 1L] <- 1L
  invalid$s2[folds != 1L] <- as.integer(invalid$s2[folds != 1L] > 0L)
  failed <- select(invalid, "blocked_cv", folds)
  expect_false(failed$complete)
  expect_null(failed$selected_fit)
  expect_match(failed$folds$message[1L], "two or more trials per trait")
  set.seed(121479)
  no_fit <- tryCatch(suppressMessages(gllvmTMB(model, invalid, unit = "group", cluster = "group",
    family = zi_binomial(), rank_candidates = ranks, rank_criterion = "blocked_cv",
    rank_folds = folds, control = control)), gllvmTMB_rank_selection_no_fit = identity)
  expect_s3_class(no_fit, "gllvmTMB_rank_selection_no_fit")
  expect_identical(no_fit$rank_selection$folds, failed$folds)
})

test_that("zero-inflated binomial checks only provably independent blocks", {
  counts <- c(0L, 4L)
  trials <- c(12L, 15L)
  beta <- -0.77471988177546347
  variance <- 3.9335369928719941
  eta <- vapply(seq_along(counts), function(i) {
    optimize(function(eta) {
      .lv_zib_terms(counts[i], trials[i], eta, 0)$logmass - (eta - beta)^2 / (2 * variance)
    }, c(-7, 7), maximum = TRUE, tol = 1e-12)$maximum
  }, numeric(1L))
  terms <- .lv_zib_terms(counts, trials, eta, c(0, 0))
  component_scores <- vapply(1:2, function(i) {
    .lv_zib_block_mass(lapply(terms, "[", i), eta[i] - beta, i, matrix(variance))
  }, numeric(1L))
  expect_equal(component_scores[1L], 0.385924541054208, tolerance = 1e-6)
  expect_equal(sum(component_scores), -3.06201255472301, tolerance = 1e-6)

  groups <- factor(c("a", "b"))
  kernel <- diag(2L)
  dimnames(kernel) <- list(levels(groups), levels(groups))
  fit <- list(tmb_data = list(site_id = 0:1, species_id = 0:1, trait_id = c(0L, 0L),
                             Ainv_phy_rr = diag(2L), X_fix = matrix(1, 2L, 1L),
                             y = counts, n_trials = trials),
              data = data.frame(group = groups, trait = factor(c("t1", "t1"))),
              species_col = "group", unit_col = "group", trait_col = "trait",
              use = list(phylo_indep = TRUE, indep_B = TRUE),
              opt = list(par = c(b_fix = beta, logit_zi = 0)), report = list(eta = eta))
  local_mocked_bindings(extract_Sigma = function(..., level) {
    list(Sigma = matrix(if (level == "phy") variance else 0, dimnames = list("t1", "t1")))
  })
  expect_match(.lv_zib_block_diagnostic(fit, kernel, sum(component_scores)),
               "independent block Laplace log mass is positive")
  expect_error(.lv_zib_predictive_loglik(counts, rep(beta, 2L), diag(variance, 2L),
                                       trials, c(0, 0), 1:2, 1:2),
               "independent block Laplace log mass is positive")
  kernel[1L, 2L] <- kernel[2L, 1L] <- 1e-14
  expect_null(.lv_zib_block_diagnostic(fit, kernel, sum(component_scores)))
  expect_lt(.lv_zib_predictive_loglik(counts, rep(beta, 2L), variance * kernel,
                                    trials, c(0, 0), 1:2, c(1L, 1L)), 0)
})
